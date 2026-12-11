"""Checks, without a database, that the migration files can build production's shape from nothing.

  python3 tools/baseline_static_check.py            check the files against tools/baseline_names.txt
  python3 tools/baseline_static_check.py --refresh "<vault>/App/Code review/live-database"
                                                    rebuild tools/baseline_names.txt from production's saved
                                                    definitions (names only), then check

What it checks, replaying every file in run order (sqlscan.py reads what each statement makes, drops or renames):
 1. Every table, view, column, index, policy, trigger, function and scheduled job production had on 11 Dec 2026 (the
    names list) is made by a file and still there at the end, and the files from before then make nothing production
    lacked. Files after the snapshot (any file not in date_migrations.VERSIONS) may make new things and change old
    ones (replace a function, drop and re-make a rule or trigger, add columns, grants and indexes); nothing needs
    adding to the names list for them. They may not "create table" a snapshot table, and may not leave a snapshot
    object dropped unless the file says so on a line of its own: -- baseline: drops <kind> <schema.name>
    (kind as in the names list, e.g. -- baseline: drops function private.old_helper). Constraints are checked for the tables the baseline makes (where every
    constraint is named); the rest use names Postgres picks, which baseline_compare.py checks on a real build.
 2. Whatever the baseline makes, no later file from before the snapshot makes again (so the baseline holds only
    what no file had).
 3. The baseline refuses to run on a database that is already built: its first statement raises an error when
    public.profiles exists. (Run again there, it would put back older grants and functions.)
 4. Every other file can run twice: tables, indexes, columns and views carry if-not-exists or or-replace, a policy or
    trigger is dropped (if exists) earlier in the same file, a named constraint is dropped first, a function is
    "create or replace", a rename sits inside a DO block that checks first, and an insert of fixed rows has
    "on conflict" or "not exists". Data steps (an update, or an insert that copies rows) are listed as warnings:
    the check can't tell whether a second run would change data, so each is worth a look.
Exits 1 with a list if anything fails. Runs in well under a second; no network.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, date_migrations

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
MIG = os.path.join(ROOT, 'supabase', 'migrations')
NAMES = os.path.join(ROOT, 'tools', 'baseline_names.txt')
BASELINE = 'baseline'
KINDS = ('table', 'view', 'column', 'index', 'constraint', 'policy', 'trigger', 'function', 'job', 'extension')


def refresh(folder):
    """Names only, from the saved definitions: no expressions, bodies or row counts."""
    names = set()
    tables = open(os.path.join(folder, 'tables.md'), encoding='utf-8').read()
    current = None
    for line in tables.splitlines():
        m = re.match(r'## ((?:public|private)\.\w+)$', line)
        if m:
            current = m.group(1)
            names.add(('table', current))
            continue
        if line.startswith('## '):
            current = None
        if not current:
            continue
        if line.startswith('View.'):
            names.discard(('table', current))
            names.add(('view', current))
        m = re.match(r'\| `(\w+)` \|', line)
        if m and m.group(1) != 'column':
            names.add(('column', f'{current}.{m.group(1)}'))
        m = re.match(r'- (primary key|unique|foreign key|check) `(\w+)`', line)
        if m:
            names.add(('constraint', f'{current}.{m.group(2)}'))
        m = re.match(r'- index (?:U )?`(\w+)`', line)
        if m:
            names.add(('index', current.split('.')[0] + '.' + m.group(1)))
    pol = open(os.path.join(folder, 'policies.md'), encoding='utf-8').read()
    current = None
    for line in pol.splitlines():
        m = re.match(r'### ((?:public|storage)\.\w+)', line)
        current = m.group(1) if m else (None if line.startswith('### ') else current)
        m = re.match(r'- \*\*(.+?)\*\*:', line)
        if m and current:
            names.add(('policy', f'{current}.{m.group(1)}'))
    tj = open(os.path.join(folder, 'triggers-and-jobs.md'), encoding='utf-8').read()
    section = ''
    for line in tj.splitlines():
        if line.startswith('## '):
            section = line
        m = re.match(r'\| `((?:public|private)\.\w+)` \| `(\w+)` \|', line)
        if m and 'Triggers on our tables' in section:
            names.add(('trigger', f'{m.group(1)}.{m.group(2)}'))
        m = re.match(r'\| \d+ \| `([\w-]+)` \|', line)
        if m and 'Scheduled jobs' in section:
            names.add(('job', m.group(1)))
        m = re.match(r'- (\w[\w-]*) [\d.]+ \((\w+)\)', line)
        if m and 'Extensions' in section:
            names.add(('extension', m.group(1)))
    fi = open(os.path.join(folder, 'functions-index.md'), encoding='utf-8').read()
    for line in fi.splitlines():
        m = re.match(r'\| (public|private) \| `(\w+)\(', line)
        if m:
            names.add(('function', f'{m.group(1)}.{m.group(2)}'))
    with open(NAMES, 'w', encoding='utf-8') as f:
        f.write('# Names of what production has, from the saved definitions (live-database, 11 Dec 2026). Names only.\n')
        f.write('# Rebuild with: python3 tools/baseline_static_check.py --refresh "<vault>/App/Code review/live-database"\n')
        for kind, name in sorted(names):
            f.write(f'{kind}\t{name}\n')
    return names


def load_names():
    names = set()
    for line in open(NAMES, encoding='utf-8'):
        if line.startswith('#') or not line.strip():
            continue
        kind, name = line.rstrip('\n').split('\t')
        names.add((kind, name))
    return names


# Extensions Supabase installs in every new project; the files don't need to make them.
PLATFORM_EXTENSIONS = {'plpgsql', 'pg_stat_statements', 'pgcrypto', 'uuid-ossp', 'supabase_vault', 'pg_graphql'}
# Policies the pg_cron extension makes on its own tables.
PLATFORM_POLICIES = {'cron.job.cron_job_policy', 'cron.job_run_details.cron_job_run_details_policy'}


# Functions the baseline makes early, word for word as the named later file first makes them, because something
# before that file needs them (a rule, trigger or job in the baseline, or a grant production had before the file).
EARLY = {
    ('function', 'private.is_admin'): {'admin_lockdown_1'},
    ('function', 'private.fill_series'): {'event_look_public_page'},
    ('function', 'private.series_changed'): {'event_look_public_page'},
    ('function', 'private.dispatch_workflow'): {'project_url_setting'},
    ('function', 'public.search_all'): {'fulltext_search'},
    ('function', 'public.find_member'): {'fulltext_search', 'admin_lockdown_1'},
    ('function', 'public.public_card'): {'card_codes_and_shares'},
    ('function', 'public.open_card'): {'card_codes_and_shares', 'pass_on_common_business'},
    ('function', 'public.new_card_token'): {'card_codes_and_shares'},
    ('function', 'public.admin_set_approved'): {'admin_tables_7b'},
}


def files_in_order():
    names = [f for f in os.listdir(MIG) if f.endswith('.sql')]
    order = date_migrations.ordered(names)
    by_short = {date_migrations.short_name(f): f for f in names}
    return [(s, by_short[s]) for s in order]


def check(prod):
    problems = []
    state = {}            # (kind, name) -> short name of the file that made it
    made_by = {}          # (kind, name) -> [files]
    files = files_in_order()
    warnings = []
    marked_drops = set()
    snapshot_tables = {n for k, n in prod if k == 'table'}
    for short, fn in files:
        text = open(os.path.join(MIG, fn), encoding='utf-8').read()
        newer = short not in date_migrations.VERSIONS
        if newer:
            for k, n in re.findall(r'^--\s*baseline:\s*drops\s+(\w+)\s+(\S.*?)\s*$', text, re.M):
                marked_drops.add((k, n))
        if short == BASELINE:
            first = sqlscan.split_statements(text)[0][1].lower()
            if not (first.startswith('do ') and "to_regclass('public.profiles') is not null" in first
                    and 'raise exception' in first):
                problems.append(f'{fn}: the first statement must stop the baseline on a built database '
                                "(a DO block that raises when to_regclass('public.profiles') is not null)")
        seen_drops = set()
        for line, kind, name, guarded in sqlscan.scan(text):
            where = f'{fn}:{line}'
            if kind.startswith('drop-'):
                k = kind[5:]
                seen_drops.add((k, name))
                if k == 'table':
                    for key in [x for x in state if (x[0] in ('column', 'constraint', 'policy', 'trigger') and x[1].startswith(name + '.'))
                                or (x[0] == 'index' and sqlscan.INDEX_TABLE.get(x[1]) == name)]:
                        state.pop(key)
                if k == 'function':
                    state.pop(('function', name), None)
                else:
                    state.pop((k, name), None)
                continue
            if kind.startswith('rename-'):
                k = kind[7:]
                old, new = name
                if k == 'table':
                    for key in [x for x in list(state) if x[1].startswith(old + '.') or x[1] == old]:
                        state[(key[0], key[1].replace(old, new, 1))] = state.pop(key)
                else:
                    state[(k, new)] = state.pop((k, old), short)
                    made_by[(k, new)] = made_by.pop((k, old), [short])   # renaming isn't making
                if not guarded:
                    problems.append(f'{where}: rename of {old} is not inside a guarded DO block, so it can\'t run twice')
                continue
            if kind == 'data-step':
                warnings.append(f'{where}: data step on {name}{" (guarded)" if guarded else ""}: check a second run changes nothing')
                continue
            if kind in ('insert', 'update'):
                if not guarded:
                    problems.append(f'{where}: insert into {name} has no "on conflict" or "not exists", so it can\'t run twice')
                continue
            if kind in ('policy', 'trigger', 'constraint') and not guarded and (kind, name) not in seen_drops:
                problems.append(f'{where}: {kind} {name} is made without dropping it first (if exists), so it can\'t run twice')
            elif kind not in ('policy', 'trigger', 'constraint', 'job') and not guarded:
                problems.append(f'{where}: {kind} {name} has no if-not-exists or or-replace, so it can\'t run twice')
            if newer and kind == 'table' and name in snapshot_tables:
                problems.append(f'{where}: table {name} was already there on 11 Dec; change it with alter table instead')
            key = (kind, name)
            made_by.setdefault(key, []).append(short)
            state[key] = short
            if kind == 'table':
                pass
    # 2. the baseline holds only what no later file makes
    for key, who in sorted(made_by.items()):
        # files after the snapshot may change an early object again (they aren't in VERSIONS), so they don't count here
        if key in EARLY and {w for w in who if w == BASELINE or w in date_migrations.VERSIONS} <= {BASELINE} | EARLY[key]:
            continue
        again = sorted({w for w in who if w != BASELINE and w in date_migrations.VERSIONS})
        if who[0] == BASELINE and again:
            problems.append(f'{key[0]} {key[1]}: made by the baseline and again by {", ".join(again)}')
        elif BASELINE in who and who[0] != BASELINE:
            problems.append(f'{key[0]} {key[1]}: made by {who[0]} before the baseline')
    # 1. end state against production
    have = set(state)
    baseline_tables = {n for (k, n), f in state.items() if k == 'table' and made_by.get((k, n), [''])[0] == BASELINE}
    want = set()
    for kind, name in prod:
        if kind == 'extension' and name in PLATFORM_EXTENSIONS:
            continue
        if kind == 'policy' and name in PLATFORM_POLICIES:
            continue
        if kind == 'constraint' and name.rsplit('.', 1)[0] not in baseline_tables:
            continue
        if (kind, name) in marked_drops:
            if (kind, name) in state:
                problems.append(f'{kind} {name} is marked "baseline: drops" but is still there at the end')
            continue
        want.add((kind, name))
    got = {x for x in have if x[0] != 'constraint' or x[1].rsplit('.', 1)[0] in baseline_tables}
    # things made after the snapshot are new, not drift
    got = {x for x in got if x in want or made_by.get(x, [''])[-1] in date_migrations.VERSIONS}
    got = {x for x in got if not (x[0] == 'extension' and x[1] in PLATFORM_EXTENSIONS)}
    for kind, name in sorted(want - got):
        problems.append(f'missing: production has {kind} {name}, no file makes it')
    for kind, name in sorted(got - want):
        problems.append(f'extra: {kind} {name} is made by {state[(kind, name)]}, production has none')
    counts = {}
    for (k, n), f in state.items():
        if made_by.get((k, n), [''])[0] == BASELINE:
            counts[k] = counts.get(k, 0) + 1
    return problems, counts, len(files), warnings


def main(argv):
    if '--refresh' in argv:
        prod = refresh(argv[argv.index('--refresh') + 1])
    else:
        prod = load_names()
    problems, counts, nfiles, warnings = check(prod)
    for w in warnings:
        print('  warning: ' + w)
    plural = {'index': 'indexes', 'policy': 'policies'}
    made = ', '.join(f'{counts[k]} {plural.get(k, k + "s")}' for k in KINDS if k in counts)
    if problems:
        for p in problems:
            print('  ' + p)
        print(f'BASELINE STATIC CHECK: {len(problems)} problems ({nfiles} files; the baseline makes {made})')
        print(f'errors: [{len(problems)} problems, listed above]')   # check.sh reads this last line
        return 1
    print(f'BASELINE STATIC CHECK ok: {nfiles} files build every name production has; the baseline makes {made}; the baseline stops on a built database; every other file can run twice')
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
