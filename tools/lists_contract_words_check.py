"""Checks, without a database, that a database built from the migration files alone gets past the word check in
lists_old_names_gone (the contract of lists-rename 04, part 3): every function in public and private, as the files
before it leave it, may hold only the "group" words that file knows (working-notes 11, 20 Dec 2026: a comment in
admin_stats.sql said "grouped", so a build from nothing stopped there though the live databases passed).

  python3 tools/lists_contract_words_check.py               the cases, then the files
  python3 tools/lists_contract_words_check.py --self-test   the cases only

The word list (allowed), the wrapper list (wrappers) and the pattern the contract reads words with are read from the
contract file itself, never copied here. Then every file before it, and the contract's own statements above its
word loop, are read in run order and each function's last
definition is kept: create [or replace] function, drop function, alter function ... rename to / set schema (inside DO
blocks too). A DO block that rewrites a function from pg_get_functiondef (execute replace(d, ...)) adds the whole
block's text to each function it names, so a word its replacement could bring in counts (that can only fail more,
never less). Then the contract's loop is run on that text as the file runs it: "group by" (that exact case) and
dup_group_id set aside, the group-named functions first (private before public), each wrapper taking its group
twin's rewritten body. A function made inside a DO block can't be read: it fails the run, so it can't hide.
Not modelled: the header pg_get_functiondef writes is approximated by the header as written (types may print
another way; the names, argument names and defaults are the same words), the contacts tables' filter-key count and
the argument-name check (the contract's other refusals), and functions an extension puts in public.
Runs its own cases first, then the files. The last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, date_migrations

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
MIG = os.path.join(ROOT, 'supabase', 'migrations')
CONTRACT = 'lists_old_names_gone'
QNAME = sqlscan.QNAME
LIT = re.compile(r"'((?:[^']|'')*)'")

CREATE = re.compile(rf'^create\s+(?:or\s+replace\s+)?function\s+({QNAME})\s*\(', re.I)
DROP = re.compile(r'^drop\s+function\s+(?:if\s+exists\s+)?([\s\S]*?)\s*(?:cascade|restrict)?\s*$', re.I)
MOVE = re.compile(rf'\balter\s+function\s+({QNAME})\s*(\([^)]*\))?\s+(rename\s+to|set\s+schema)\s+({sqlscan.IDENT})', re.I)
INNER_CREATE = re.compile(r'\bcreate\s+(?:or\s+replace\s+)?function\b', re.I)

ALIAS = {'int': 'integer', 'int4': 'integer', 'int8': 'bigint', 'int2': 'smallint', 'bool': 'boolean',
         'timestamptz': 'timestamp with time zone', 'timestamp': 'timestamp without time zone',
         'varchar': 'character varying', 'float8': 'double precision', 'float4': 'real', 'decimal': 'numeric',
         'timetz': 'time with time zone', 'time': 'time without time zone'}
MULTI = ('double precision', 'timestamp with time zone', 'timestamp without time zone', 'time with time zone',
         'time without time zone', 'character varying')


def unlit(s):
    return s.replace("''", "'")


def contract_lists(text):
    """(allowed words, wrapper names, word pattern) read from the contract file."""
    def arr(name):
        m = re.search(rf'\b{name}\s+constant\s+text\[\]\s*:=\s*array\[(.*?)\];', text, re.S)
        if not m:
            raise SystemExit(f'{CONTRACT}: no "{name} constant text[] := array[...]" found; this check must be updated')
        return [unlit(x) for x in LIT.findall(m.group(1))]
    m = re.search(r"regexp_matches\(nd,\s*'((?:[^']|'')*)',\s*'g'\)", text)
    if not m:
        raise SystemExit(f'{CONTRACT}: the regexp_matches(nd, ...) that reads the words was not found')
    return set(arr('allowed')), set(arr('wrappers')), re.compile(unlit(m.group(1)))


def norm_type(t):
    t = re.sub(r'\s+', ' ', t.replace('"', '')).strip().lower()
    arr = ''
    while t.endswith('[]'):
        arr += '[]'; t = t[:-2].strip()
    t = re.sub(r'\s*\(.*\)$', '', t)
    t = re.sub(r'^(public|pg_catalog)\.', '', t)
    return ALIAS.get(t, t) + arr


def arg_types(args):
    """The input argument types of an argument list, as a key: 'uuid,text,integer'."""
    out = []
    for a in sqlscan.top_level_split(args):
        a = re.split(r'\s+default\s+|\s*:?=\s*', a, maxsplit=1, flags=re.I)[0].strip()
        toks = a.split()
        if not toks:
            continue
        mode = 'in'
        if toks[0].lower() in ('in', 'out', 'inout', 'variadic'):
            mode = toks.pop(0).lower()
        if mode == 'out':
            continue
        rest = ' '.join(toks)
        bare = re.sub(r'(\[\])+$', '', re.sub(r'\s*\(.*\)', '', rest)).strip().lower()
        out.append(norm_type(rest if len(toks) == 1 or bare in MULTI else ' '.join(toks[1:])))
    return ','.join(out)


def key_of(qname, args):
    schema, name = sqlscan.qualify(qname).split('.', 1)
    return (schema, name, None if args is None else arg_types(args))


def find(state, k):
    """Keys in state matching k (a key with types None matches every overload of that name)."""
    if k[2] is not None:
        return [k] if k in state else []
    return [x for x in state if x[:2] == k[:2]]


def replay(files):
    """files: [(file name, text)] in run order, the contract's own excluded. Returns ({(schema, name, types): text},
    problems): each function's definition as the files leave it."""
    state, problems = {}, []
    for fn, text in files:
        for line, stmt in sqlscan.split_statements(text):
            low = stmt.lstrip()
            m = CREATE.match(low)
            if m:
                args = sqlscan.paren_body(low, m.end() - 1)
                k = key_of(m.group(1), args)
                state[k] = f'CREATE OR REPLACE FUNCTION {k[0]}.{k[1]}' + low[m.end() - 1:]
                continue
            m = DROP.match(low)
            if m:
                for part in sqlscan.top_level_split(m.group(1)):
                    pm = re.match(rf'\s*({QNAME})\s*(\(([\s\S]*)\))?\s*$', part)
                    if pm:
                        for x in find(state, key_of(pm.group(1), pm.group(3))):
                            del state[x]
                continue
            for mm in MOVE.finditer(stmt):
                old = key_of(mm.group(1), mm.group(2)[1:-1] if mm.group(2) else None)
                new_part = sqlscan.unquote(mm.group(4))
                for x in find(state, old):
                    nk = (x[0], new_part, x[2]) if mm.group(3).lower().startswith('rename') else (new_part, x[1], x[2])
                    body = state.pop(x)
                    state[nk] = re.sub(rf'^CREATE OR REPLACE FUNCTION {re.escape(x[0])}\.{re.escape(x[1])}',
                                       f'CREATE OR REPLACE FUNCTION {nk[0]}.{nk[1]}', body)
            if re.match(r'do\b', low, re.I):
                if 'pg_get_functiondef' in stmt and re.search(r'\bexecute\b', stmt, re.I):
                    named = []
                    for s in LIT.findall(stmt):
                        pm = re.match(rf'\s*({QNAME})\s*\((.*)\)\s*$', unlit(s), re.S)
                        if pm:
                            named += find(state, key_of(pm.group(1), pm.group(2)))
                    if not named:
                        problems.append(f'{fn}:{line}: a DO block rewrites a function this check cannot name')
                    # the code with its strings set apart, then each string's text as it would be executed
                    plain = '\n'.join([LIT.sub(' ', stmt)] + [unlit(s) for s in LIT.findall(stmt)])
                    for x in named:
                        state[x] += '\n-- rewritten by ' + fn + ':\n' + plain
                elif INNER_CREATE.search(stmt):
                    problems.append(f'{fn}:{line}: a DO block makes a function this check cannot read')
    return state, problems


def contract_run(state, allowed, wrappers, words):
    """The contract's part 3 on the replayed functions. Returns the problems it would raise (it stops at the first;
    every one is listed here)."""
    todo = [k for k, d in state.items() if k[0] in ('public', 'private')
            and re.search('group', re.sub('dup_group_id', '', re.sub(r'group\s+by', '', d, flags=re.I)), re.I)]
    todo.sort(key=lambda k: (not re.search('group', k[1]), k[0] == 'public', k[1], k[2] or ''))
    problems = []
    for k in todo:
        if k not in state:
            continue
        d = state[k]
        nd = re.sub(r'group(\s+by)', '\x01\\1', d).replace('dup_group_id', '\x02')
        if not re.search('group', nd, re.I):
            continue
        if k[1] in wrappers:
            problems.append(f'{k[0]}.{k[1]} still calls its group function, which is not there to take its body from')
            continue
        bad = sorted({w for w in words.findall(nd) if w not in allowed})
        if bad:
            problems.append(f'{k[0]}.{k[1]} holds words the contract does not know: {", ".join(bad)}')
            continue
        nd = nd.replace('group', 'list').replace('\x01', 'group').replace('\x02', 'dup_group_id')
        nk = (k[0], k[1].replace('group', 'list'), k[2])
        state[nk] = nd
    return problems


def check(files, contract_text):
    allowed, wrappers, words = contract_lists(contract_text)
    state, problems = replay(files)
    return problems + contract_run(state, allowed, wrappers, words), len(state)


def check_files():
    names = [f for f in os.listdir(MIG) if f.endswith('.sql')]
    by_short = {date_migrations.short_name(f): f for f in names}
    order = date_migrations.ordered(names)
    if CONTRACT not in order:
        return [f'{CONTRACT}: not in supabase/migrations/'], 0, 0
    files = [(by_short[s], open(os.path.join(MIG, by_short[s]), encoding='utf-8').read())
             for s in order[:order.index(CONTRACT)]]
    contract = open(os.path.join(MIG, by_short[CONTRACT]), encoding='utf-8').read()
    # the contract's own statements above its word loop run first (they drop four functions)
    at = contract.find('do $fns$')
    if at < 0:
        return [f'{CONTRACT}: its "do $fns$" block was not found'], len(files), 0
    files.append((by_short[CONTRACT] + ' (above do $fns$)', contract[:at]))
    problems, n = check(files, contract)
    return problems, len(files), n


SAMPLE_CONTRACT = """
  allowed constant text[] := array['''group''', 'group_id', 'public.group_save', 'p_group', 'group'];
  wrappers constant text[] := array['list_save'];
  select string_agg(distinct w[1], ', ') into bad
    from regexp_matches(nd, '([A-Za-z_0-9.'']*[Gg][Rr][Oo][Uu][Pp][A-Za-z_0-9'']*)', 'g') w where not (w[1] = any (allowed));
"""
FN = 'create or replace function public.{n}({a}) returns int language plpgsql as $$\nbegin\n  {b}\nend $$;\n'

# (what, [file texts in order], problems expected)
CASES = [
    ('a comment saying "grouped" is refused', [FN.format(n='stats', a='', b="-- each kind, grouped by page\nreturn (select count(*) from t where group_id = 1);")], 1),
    ('group by and dup_group_id alone are never read', [FN.format(n='stats', a='', b='return (select count(*) from t group by k having max(dup_group_id) > 0);')], 0),
    ('upper-case GROUP BY beside a group word is refused, as the contract does', [FN.format(n='stats', a='', b='return (select count(*) from t where group_id = 1 GROUP BY k);')], 1),
    ('a later file replacing the body clears it', [FN.format(n='stats', a='', b='-- grouped\nreturn group_id;'), FN.format(n='stats', a='', b='return 1;')], 0),
    ('a dropped function is gone', [FN.format(n='stats', a='p int', b='-- grouped\nreturn group_id;'), 'drop function if exists public.stats(integer);'], 0),
    ('another overload is kept', [FN.format(n='stats', a='p int', b='-- grouped\nreturn group_id;'), 'drop function if exists public.stats(text);'], 1),
    ('a renamed function keeps its body', [FN.format(n='stats', a='', b='-- grouped\nreturn group_id;'),
                                          "do $$ begin if to_regprocedure('private.stats()') is null then\n  alter function public.stats() set schema private;\nend if; end $$;"], 1),
    ('a twin with an unknown word leaves its wrapper unreplaced', [FN.format(n='group_save', a='p_group uuid', b="return (select 1 from public.groups where id = p_group);"),
                                               FN.format(n='list_save', a='p_list uuid', b='return public.group_save(p_list);')], 2),
    ('a wrapper and its twin, the twin with known words only', [FN.format(n='group_save', a='p_group uuid', b="return (select 1 from t where group_id = p_group);"),
                                                               FN.format(n='list_save', a='p_list uuid', b='return public.group_save(p_list);')], 0),
    ('a wrapper with no group twin is refused', [FN.format(n='list_save', a='p_list uuid', b='return public.group_save(p_list);')], 1),
    ('a rewrite by pg_get_functiondef counts its new words', [FN.format(n='stats', a='', b='return 1;'),
        "do $p$ declare d text := pg_get_functiondef('public.stats()'::regprocedure);\nbegin\n  execute replace(d, 'return 1;', 'return grouping_x;');\nend $p$;"], 1),
    ('a function made inside a DO block fails the run', ["do $p$ begin execute 'create function public.x() returns int language sql as ''select 1'''; end $p$;"], 1),
]


def run_cases():
    errs = []
    for what, texts, want in CASES:
        got, _ = check([(f'case_{i}.sql', t) for i, t in enumerate(texts)], SAMPLE_CONTRACT)
        if len(got) != want:
            errs.append(f'case "{what}": {len(got)} problems, wanted {want}: {got}')
    return errs


def main(argv):
    errs = run_cases()
    print(f'{len(CASES) - len(errs)} of {len(CASES)} cases right')
    problems = []
    if '--self-test' not in argv:
        problems, nfiles, nfns = check_files()
        print(f'{nfiles} files read before {CONTRACT}, {nfns} functions as they leave them')
    for e in errs + problems:
        print('  ' + e)
    if errs or problems:
        print(f'errors: [{len(errs)} cases wrong, {len(problems)} problems, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
