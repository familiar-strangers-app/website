"""Checks staging's alpha seed and reset without a database (review-fixes 25). Runs from any folder.

  python3 tools/seed_check.py

  1. supabase/seed/staging_alpha.sql and staging_reset.sql are exactly what `python3 tools/seed_build.py --write`
     makes (the steps SQL can't do are copied from tools/rollback_tests/test_member.sql at each build, so a change
     there shows here until the seed is built again).
  2. Every table the migrations leave in public and private (read by replaying the files, as fk_index_check.py does,
     plus the renames done at run time that tools/seed_build.py lists) is on exactly one of the reset's two lists, and
     each listed table is one the migrations make. Its own cases run first.
  3. Guards: the alpha seed and the reset each ask private.is_production() before anything else; the reset asks it
     in the function that truncates and deletes, before both; the first seed's guard is private.is_production()
     alone; none of the seed files is under supabase/migrations/.
The last line is "errors: []" on a pass.
"""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import seed_build, sql_endstate, fk_index_check

errors = []


def want(cond, what):
    if not cond:
        errors.append(what)


def list_faults(tables, emptied, kept):
    """Plain sentences for each table on neither list, on both, or listed twice, and each listed name that isn't a table."""
    out = []
    e, k = set(emptied), set(kept)
    for t in sorted(tables):
        if t not in e and t not in k:
            out.append(f'{t} is on neither list in tools/seed_build.py (EMPTIED or KEPT)')
        elif t in e and t in k:
            out.append(f'{t} is on both lists in tools/seed_build.py')
    for t in sorted((e | k) - set(tables)):
        out.append(f'{t} is listed in tools/seed_build.py but no migration leaves such a table')
    for name, lst in (('EMPTIED', emptied), ('KEPT', kept)):
        for t in sorted({x for x in lst if lst.count(x) > 1}):
            out.append(f'{t} is on {name} twice')
    return out


def migration_tables():
    model = fk_index_check.replay(sql_endstate.migration_files())
    tables = {t for t in model.tables if t.split('.')[0] in ('public', 'private')}
    fn, start = seed_build.RUNTIME_RENAMES
    path = os.path.join(ROOT, 'supabase', 'migrations', fn)
    text = open(path, encoding='utf-8').read() if os.path.exists(path) else ''
    block = text.split(start, 1)[1].split(' loop', 1)[0] if start in text else ''
    pairs = re.findall(r"\('(\w+)', '(\w+)'\)", block)
    want(len(pairs) >= 5, f'RUNTIME_RENAMES: no renames found in {fn} after {start!r}; read it again')
    for old, new in pairs:
        if 'public.' + old in tables:
            tables.discard('public.' + old)
            tables.add('public.' + new)
    return tables


# ---- cases for the list check ----
CASES = [
    ('every table on one list', {'public.a', 'public.b'}, ['public.a'], ['public.b'], 0),
    ('a table on neither list', {'public.a', 'public.b'}, ['public.a'], [], 1),
    ('a table on both lists', {'public.a'}, ['public.a'], ['public.a'], 1),
    ('a listed table no migration makes', {'public.a'}, ['public.a', 'public.gone'], [], 1),
    ('a table listed twice', {'public.a'}, ['public.a', 'public.a'], [], 1),
]
for name, tables, e, k, n in CASES:
    got = list_faults(tables, e, k)
    want(len(got) == n, f'case "{name}": expected {n} fault(s), got {got}')

# ---- 1. the files equal the builder's output ----
try:
    built = {seed_build.ALPHA_PATH: seed_build.alpha_sql(), seed_build.RESET_PATH: seed_build.reset_sql()}
except seed_build.BuildError as e:
    built = {}
    errors.append(f'the builder stops: {e}')
for path, text in built.items():
    rel = os.path.relpath(path, ROOT)
    want(os.path.exists(path) and open(path, encoding='utf-8', newline='').read() == text,
         f'{rel} is not what `python3 tools/seed_build.py --write` makes: run it')
# the copied steps really are test_member.sql's, word for word
tm = open(seed_build.TEST_MEMBER, encoding='utf-8').read()
if built:
    for key, piece in seed_build.test_member_steps().items():
        want(piece in tm and piece in built[seed_build.ALPHA_PATH], f'the alpha seed does not hold test_member.sql\'s {key} word for word')
# the domain is set in one place
want(seed_build.DOMAIN == 'example.test' or not seed_build.DOMAIN.endswith('.'), 'DOMAIN looks wrong')
if built:
    alpha = built[seed_build.ALPHA_PATH]
    want(alpha.count("'" + seed_build.DOMAIN + "'") == 1, 'the alpha seed names its domain in more than one place')
    # each member's insert into a table under row rules happens as a member, never straight as the owner: the
    # inserts the owner makes itself are the copied steps (auth.users) and none other
    owner_inserts = re.findall(r'insert into (auth\.users|private\.[a-z_]+)', alpha)
    want(owner_inserts == ['auth.users'], f'the alpha seed writes straight into {owner_inserts}, beyond the welcome step')

# ---- 2. the lists ----
tables = migration_tables()
want(len(tables) > 100, f'only {len(tables)} tables read from the migrations: the reading broke')
for f in list_faults(tables, seed_build.EMPTIED, seed_build.KEPT):
    errors.append(f)

# ---- 3. guards ----
if built:
    reset = built[seed_build.RESET_PATH]
    body = reset.split('$fn$', 2)[1] if reset.count('$fn$') == 2 else ''
    g = body.find('if private.is_production() then')
    want(g >= 0 and g < body.find('truncate') and g < body.find('delete from auth.users'),
         'the reset does not ask private.is_production() before it truncates and deletes, in the same function')
    first_do = alpha.split('do $alpha$', 1)[1] if 'do $alpha$' in alpha else ''
    want(first_do.find('if private.is_production() then') >= 0 and
         first_do.find('if private.is_production() then') < first_do.find('alpha_join('),
         'the alpha seed does not ask private.is_production() before it makes anyone')
first = open(seed_build.FIRST_PATH, encoding='utf-8').read()
seed_block = first.split('do $seed$', 1)[1].split('end $seed$;', 1)[0] if 'do $seed$' in first else ''
want(re.search(r"begin\s+if private\.is_production\(\) then\s+raise exception", seed_block) is not None,
     'supabase/seed/staging.sql: its guard is not private.is_production() alone, first')
want('auth.users where email' not in seed_block, 'supabase/seed/staging.sql: its guard still reads the accounts')
mig = os.path.join(ROOT, 'supabase', 'migrations')
for fn in os.listdir(mig):
    text = open(os.path.join(mig, fn), encoding='utf-8').read()
    want('zz_staging_reset' not in text and 'alpha_join' not in text, f'supabase/migrations/{fn} holds the staging reset or seed')

print(f'{len(CASES)} cases; {len(tables)} tables from the migrations; {len(seed_build.EMPTIED)} emptied, {len(seed_build.KEPT)} kept')
for e in errors:
    print('  ' + e)
print('errors:', errors)
sys.exit(1 if errors else 0)
