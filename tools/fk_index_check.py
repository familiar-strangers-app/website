"""Checks, without a database, that every foreign key the migration files leave behind has an index whose leading
columns are the key's columns (CLAUDE.md, rule 3: index every foreign key). Without one, deleting or changing a row
it points at reads the whole table.

  python3 tools/fk_index_check.py                  check supabase/migrations/
  python3 tools/fk_index_check.py <folder>         check the .sql files in another folder (a scratch copy)

Replays every file in run order (sql_endstate.py; statements inside DO blocks and function bodies count), keeping
each table's columns, foreign keys, primary key and unique constraints, and indexes: create table (inline
"references", "primary key" and "unique" on a column, and table constraints), alter table (add column, with "if not
exists" skipping a column that's there; add, drop and rename constraint; drop and rename column; rename to; "unique
using index"), create and drop index, alter index rename, and drop table (which also drops the foreign keys pointing at
it). At the end, each foreign key needs an index, primary key or unique constraint whose first columns are the key's
columns, in any order. A partial index counts only when its WHERE says no more than "<key column> is not null", which
every row the key points from meets. An index on an expression stops at the expression.
A statement built at run time (execute format(...)) that makes indexes or keys can't be read: it's listed under
"not read:" and doesn't fail the run.

KNOWN lists faults found in today's files, each to be fixed by its own ticket: they print as "known:" and don't fail,
and an entry that is no longer a fault fails, so the list can't go stale.
Runs its own cases first, then the files. The last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, sql_endstate

# 'schema.table (columns)': 'file that made the key'. Each has only partial indexes leading with the key, whose WHERE
# leaves rows out, so deleting a member or a board still reads the whole table.
KNOWN = {
    'public.board_bells (profile_id)': '20261205020518_roles_boards_2.sql',
    'public.board_favs (profile_id)': '20261205020518_roles_boards_2.sql',
    'public.board_invites (board_id)': '20261205013528_roles_boards.sql',
}

IDENT, QNAME = sqlscan.IDENT, sqlscan.QNAME
RELEVANT = re.compile(r'\b(index|foreign key|references|primary key|unique|constraint|create table|drop table)\b', re.I)
ORDER_WORDS = {'asc', 'desc', 'nulls', 'first', 'last'}


def flatten_parens(s):
    """s with the inside of every parenthesis emptied: 'check (a in (1))' -> 'check ()'."""
    out, depth = [], 0
    for ch in s:
        if ch == '(':
            if depth == 0:
                out.append('(')
            depth += 1
        elif ch == ')':
            depth -= 1
            if depth == 0:
                out.append(')')
        elif depth == 0:
            out.append(ch)
    return ''.join(out)


def col_list(text):
    return tuple(sqlscan.unquote(c.strip()) for c in sqlscan.top_level_split(text))


class Model:
    def __init__(self):
        self.tables = {}    # qname -> {'cols': set, 'fks': {name: fk}, 'keys': {name: cols}}
        self.indexes = {}   # schema.name -> {'table', 'cols', 'all', 'pred'}
        self.notes = []
        self.counts = {'foreign keys made': 0, 'indexes made': 0}

    def table(self, t):
        return self.tables.setdefault(t, {'cols': set(), 'fks': {}, 'keys': {}})

    # ---- pieces ----
    def column(self, t, item, fn, line):
        """One column definition: its name, and any key written on it."""
        name = sqlscan.unquote(re.match(IDENT, item).group(0))
        tab = self.table(t)
        tab['cols'].add(name)
        rest = flatten_parens(sql_endstate.blank_strings(item[len(re.match(IDENT, item).group(0)):]))
        base = t.split('.')[1]
        for m in re.finditer(rf'(?:\bconstraint ({IDENT}) )?\b(primary key|unique|references)\b(?:(?<=references) ?({QNAME}))?', rest, re.I):
            kind = m.group(2).lower()
            if kind == 'references':
                cname = sqlscan.unquote(m.group(1)) if m.group(1) else f'{base}_{name}_fkey'
                tab['fks'][cname] = {'cols': (name,), 'ref': sqlscan.qualify(m.group(3)), 'at': f'{fn}:{line}'}
                self.counts['foreign keys made'] += 1
            elif kind == 'primary key':
                tab['keys'][sqlscan.unquote(m.group(1)) if m.group(1) else f'{base}_pkey'] = (name,)
            else:
                tab['keys'][sqlscan.unquote(m.group(1)) if m.group(1) else f'{base}_{name}_key'] = (name,)

    def constraint(self, t, item, fn, line):
        """A table constraint ([constraint name] primary key / unique / foreign key ...). True if it was one."""
        m = re.match(rf'(?:constraint ({IDENT}) )?(primary key|unique(?: nulls (?:not )?distinct)?|foreign key|check|exclude)\b ?(.*)$',
                     item, re.I | re.S)
        if not m:
            return False
        tab = self.table(t)
        base = t.split('.')[1]
        kind, rest = m.group(2).lower(), m.group(3)
        given = sqlscan.unquote(m.group(1)) if m.group(1) else None
        if kind in ('check', 'exclude'):
            return True
        um = re.match(rf'using index ({IDENT})', rest, re.I)
        if um:
            idx = self.indexes.pop(t.split('.')[0] + '.' + sqlscan.unquote(um.group(1)), None)
            if idx:
                tab['keys'][given or sqlscan.unquote(um.group(1))] = idx['cols']
            return True
        cols = col_list(sqlscan.paren_body(rest, 0))
        if kind == 'foreign key':
            rm = re.search(rf'\breferences ({QNAME})', rest, re.I)
            tab['fks'][given or f'{base}_{"_".join(cols)}_fkey'] = {
                'cols': cols, 'ref': sqlscan.qualify(rm.group(1)) if rm else '?', 'at': f'{fn}:{line}'}
            self.counts['foreign keys made'] += 1
        elif kind == 'primary key':
            tab['keys'][given or f'{base}_pkey'] = cols
        else:
            tab['keys'][given or f'{base}_{"_".join(cols)}_key'] = cols
        return True

    def drop_column(self, t, col):
        tab = self.table(t)
        tab['cols'].discard(col)
        tab['fks'] = {k: v for k, v in tab['fks'].items() if col not in v['cols']}
        tab['keys'] = {k: v for k, v in tab['keys'].items() if col not in v}
        for k in [k for k, v in self.indexes.items() if v['table'] == t and col in v['all']]:
            self.indexes.pop(k)

    def rename_column(self, t, old, new):
        tab = self.table(t)
        sw = lambda cols: tuple(new if c == old else c for c in cols)
        tab['cols'] = {new if c == old else c for c in tab['cols']}
        for fk in tab['fks'].values():
            fk['cols'] = sw(fk['cols'])
        tab['keys'] = {k: sw(v) for k, v in tab['keys'].items()}
        for v in self.indexes.values():
            if v['table'] == t:
                v['cols'], v['all'] = sw(v['cols']), set(sw(v['all']))
                if v['pred']:
                    v['pred'] = re.sub(rf'(?<![\w$]){re.escape(old)}(?![\w$])', new, v['pred'])

    def drop_table(self, t):
        self.tables.pop(t, None)
        for k in [k for k, v in self.indexes.items() if v['table'] == t]:
            self.indexes.pop(k)
        for tab in self.tables.values():   # drop ... cascade takes the keys pointing at it too
            tab['fks'] = {k: v for k, v in tab['fks'].items() if v['ref'] != t}

    def rename_table(self, old, new):
        if old in self.tables:
            self.tables[new] = self.tables.pop(old)
        for v in self.indexes.values():
            if v['table'] == old:
                v['table'] = new
        for tab in self.tables.values():
            for fk in tab['fks'].values():
                if fk['ref'] == old:
                    fk['ref'] = new

    # ---- statements ----
    def statement(self, fn, line, stmt):
        s = sql_endstate.flat(stmt)
        m = re.match(rf'create (?:unlogged )?table (if not exists )?({QNAME}) ?\(', s, re.I)
        if m:
            t = sqlscan.qualify(m.group(2))
            if m.group(1) and t in self.tables:
                return
            self.tables.pop(t, None)
            self.table(t)
            for item in sqlscan.top_level_split(sqlscan.paren_body(s, m.end() - 1)):
                if re.match(r'like\b', item, re.I) or self.constraint(t, item, fn, line):
                    continue
                self.column(t, item, fn, line)
            return
        m = re.match(rf'alter table (?:if exists )?(?:only )?({QNAME}) (.*)$', s, re.I)
        if m:
            t = sqlscan.qualify(m.group(1))
            for c in sqlscan.top_level_split(m.group(2)):
                self.alter_clause(t, c.strip(), fn, line)
            return
        m = re.match(rf'create (unique )?index (?:concurrently )?(if not exists )?(?:({IDENT}) )?on (?:only )?({QNAME}) ?(?:using (\w+) ?)?\(',
                     s, re.I)
        if m:
            t = sqlscan.qualify(m.group(4))
            name = t.split('.')[0] + '.' + (sqlscan.unquote(m.group(3)) if m.group(3) else f'?{len(self.indexes)}')
            if m.group(2) and name in self.indexes:
                return
            body = sqlscan.paren_body(s, m.end() - 1)
            after = s[m.end() + len(body):]
            pm = re.search(r'\bwhere (.*)$', after, re.I)
            cols, alls, stop = [], set(), False
            for item in sqlscan.top_level_split(body):
                alls |= {sqlscan.unquote(w) for w in re.findall(IDENT, item)}
                toks = item.strip().split()
                if not stop and toks and re.fullmatch(IDENT, toks[0]) and '(' not in item and \
                        all(w.lower() in ORDER_WORDS or re.fullmatch(r'collate|\w+_ops|"[^"]*"', w, re.I) for w in toks[1:]):
                    cols.append(sqlscan.unquote(toks[0]))
                else:
                    stop = True
            self.indexes[name] = {'table': t, 'cols': tuple(cols), 'all': alls, 'pred': pm.group(1) if pm else None}
            self.counts['indexes made'] += 1
            return
        m = re.match(r'drop index (?:concurrently )?(?:if exists )?(.*?)(?: cascade| restrict)?$', s, re.I)
        if m:
            for name in m.group(1).split(','):
                self.indexes.pop(sqlscan.qualify(name.strip()), None)
            return
        m = re.match(rf'alter index (?:if exists )?({QNAME}) rename to ({IDENT})$', s, re.I)
        if m:
            old = sqlscan.qualify(m.group(1))
            new = old.split('.')[0] + '.' + sqlscan.unquote(m.group(2))
            if old in self.indexes:
                self.indexes[new] = self.indexes.pop(old)
            else:
                for tab in self.tables.values():
                    if old.split('.')[1] in tab['keys']:
                        tab['keys'][new.split('.')[1]] = tab['keys'].pop(old.split('.')[1])
            return
        m = re.match(r'drop table (?:if exists )?(.*?)(?: cascade| restrict)?$', s, re.I)
        if m:
            for t in m.group(1).split(','):
                self.drop_table(sqlscan.qualify(t.strip()))

    def alter_clause(self, t, c, fn, line):
        tab = self.table(t)
        am = re.match(rf'add (?:column )?(if not exists )?(?!constraint\b|primary\b|unique\b|foreign\b|check\b|exclude\b)({IDENT}.*)$',
                      c, re.I | re.S)
        if am:
            col = sqlscan.unquote(re.match(IDENT, am.group(2)).group(0))
            if am.group(1) and col in tab['cols']:
                return
            self.column(t, am.group(2), fn, line)
            return
        am = re.match(r'add (.*)$', c, re.I | re.S)
        if am:
            self.constraint(t, am.group(1), fn, line)
            return
        am = re.match(rf'drop constraint (?:if exists )?({IDENT})', c, re.I)
        if am:
            name = sqlscan.unquote(am.group(1))
            tab['fks'].pop(name, None)
            tab['keys'].pop(name, None)
            return
        am = re.match(rf'drop (?:column )?(?:if exists )?({IDENT})', c, re.I)
        if am:
            self.drop_column(t, sqlscan.unquote(am.group(1)))
            return
        am = re.match(rf'rename constraint ({IDENT}) to ({IDENT})', c, re.I)
        if am:
            old, new = sqlscan.unquote(am.group(1)), sqlscan.unquote(am.group(2))
            for d in (tab['fks'], tab['keys']):
                if old in d:
                    d[new] = d.pop(old)
            return
        am = re.match(rf'rename (?:column )?({IDENT}) to ({IDENT})', c, re.I)
        if am and am.group(1).lower() != 'to':
            self.rename_column(t, sqlscan.unquote(am.group(1)), sqlscan.unquote(am.group(2)))
            return
        am = re.match(rf'rename to ({IDENT})', c, re.I)
        if am:
            self.rename_table(t, t.split('.')[0] + '.' + sqlscan.unquote(am.group(1)))


def covers(cols, fk_cols, pred=None):
    n = len(fk_cols)
    if len(cols) < n or set(cols[:n]) != set(fk_cols):
        return False
    if pred:
        terms = re.split(r'\s+and\s+', re.sub(r'^\((.*)\)$', r'\1', pred.strip()), flags=re.I)
        return all(re.fullmatch(rf'\(?({IDENT}) is not null\)?', x.strip(), re.I)
                   and sqlscan.unquote(re.match(r'\(?(' + IDENT + ')', x.strip()).group(1)) in fk_cols for x in terms)
    return True


def replay(files):
    model = Model()
    for fn, text in files:
        for line, stmt, where in sql_endstate.statements(text):
            if where == 'not read':
                if RELEVANT.search(stmt):
                    model.notes.append(f'{fn}:{line}: {sql_endstate.flat(stmt)[:100]}')
                continue
            model.statement(fn, line, stmt)
    return model


def faults(model):
    """{'schema.table (cols)': 'file:line (constraint)'} for each foreign key with no index."""
    out = {}
    for t, tab in sorted(model.tables.items()):
        idx = [(v['cols'], v['pred']) for v in model.indexes.values() if v['table'] == t] + \
              [(cols, None) for cols in tab['keys'].values()]
        for name, fk in sorted(tab['fks'].items()):
            if not any(covers(cols, fk['cols'], pred) for cols, pred in idx):
                out[f'{t} ({", ".join(fk["cols"])})'] = f'{fk["at"]} ({name})'
    return out


# (name, [(file, text)], keys expected to fail)
CASES = [
    ('an inline reference with no index fails',
     [('1_a.sql', "create table public.t_x (id uuid primary key, owner uuid references public.p_x(id));")],
     {'public.t_x (owner)'}),
    ('a table foreign key with no index fails',
     [('1_a.sql', "create table public.t_x (id uuid primary key, a uuid, b int,\n"
                  "  constraint t_x_ab_fkey foreign key (a, b) references public.p_x(a, b));\n"
                  "create index t_x_a_idx on public.t_x (a);")], {'public.t_x (a, b)'}),
    ('alter table add constraint foreign key with no index fails',
     [('1_a.sql', "create table public.t_x (id uuid primary key, owner uuid);\n"
                  "alter table public.t_x add constraint t_x_owner_fkey foreign key (owner) references public.p_x(id);")],
     {'public.t_x (owner)'}),
    ('add column ... references with no index fails',
     [('1_a.sql', "create table public.t_x (id uuid primary key);\n"
                  "alter table public.t_x add column if not exists owner uuid references public.p_x(id) on delete cascade;")],
     {'public.t_x (owner)'}),
    ('an index in the same file passes',
     [('1_a.sql', "create table public.t_x (id uuid primary key, owner uuid references public.p_x(id));\n"
                  "create index if not exists t_x_owner_idx on public.t_x using btree (owner, created_at desc);")], set()),
    ('an index in a later file passes',
     [('1_a.sql', "create table public.t_x (id uuid primary key, owner uuid references public.p_x(id));"),
      ('2_b.sql', "create index if not exists t_x_owner_idx on public.t_x (owner);")], set()),
    ('a primary key or unique constraint leading with the key passes',
     [('1_a.sql', "create table public.t_x (a uuid references public.p_x(id), b uuid references public.q_x(id),\n"
                  "  primary key (a, c), constraint t_x_b unique (b));")], set()),
    ('an index whose leading columns are the key, in another order, passes',
     [('1_a.sql', "create table public.t_x (a uuid, b int, foreign key (a, b) references public.p_x(a, b));\n"
                  "create unique index t_x_ba on public.t_x (b, a, c);")], set()),
    ('an index with the key second fails',
     [('1_a.sql', "create table public.t_x (a uuid references public.p_x(id), b int);\n"
                  "create index t_x_ba on public.t_x (b, a);")], {'public.t_x (a)'}),
    ('an index on an expression of the key fails',
     [('1_a.sql', "create table public.t_x (a text references public.p_x(h));\n"
                  "create index t_x_la on public.t_x (lower(a));")], {'public.t_x (a)'}),
    ('a partial index on "key is not null" passes, any other partial index fails',
     [('1_a.sql', "create table public.t_x (a uuid references public.p_x(id), b uuid references public.p_x(id), k text);\n"
                  "create unique index t_x_a on public.t_x (a) where a is not null;\n"
                  "create unique index t_x_b on public.t_x (b) where k = 'personal';")], {'public.t_x (b)'}),
    ('an index dropped later fails',
     [('1_a.sql', "create table public.t_x (a uuid references public.p_x(id));\ncreate index t_x_a on public.t_x (a);"),
      ('2_b.sql', "drop index if exists public.t_x_a;")], {'public.t_x (a)'}),
    ('a key dropped later, or its column, or its table, passes',
     [('1_a.sql', "create table public.t_x (a uuid references public.p_x(id), b uuid references public.p_x(id));\n"
                  "create table public.u_x (a uuid references public.p_x(id));"),
      ('2_b.sql', "alter table public.t_x drop constraint if exists t_x_a_fkey;\n"
                  "alter table public.t_x drop column if exists b;\ndrop table if exists public.u_x;")], set()),
    ('a key in a DO block fails',
     [('1_a.sql', "create table private.t_x (id int);\n"
                  "do $$ begin\n  if not exists (select 1 from pg_attribute where attname = 'kind') then\n"
                  "    alter table private.t_x add column kind text references private.kinds (kind);\n  end if;\nend $$;")],
     {'private.t_x (kind)'}),
    ('a primary key or unique column that also references passes; a plain one fails',
     [('1_a.sql', "create table public.t_x (a uuid primary key references public.p_x(id),\n"
                  "  b uuid unique references public.p_x(id), c uuid not null references public.p_x(id));")],
     {'public.t_x (c)'}),
    ('a renamed column keeps its index',
     [('1_a.sql', "create table public.t_x (a uuid references public.p_x(id));\ncreate index t_x_a on public.t_x (a);"),
      ('2_b.sql', "alter table public.t_x rename column a to b;")], set()),
]


def run_cases():
    errs = []
    for name, files, want in CASES:
        got = set(faults(replay(files)))
        if got != want:
            errs.append(f'case "{name}": expected {sorted(want) or "none"}, got {sorted(got) or "none"}')
    return errs


def main(argv):
    errs = run_cases()
    print(f'{len(CASES) - len(errs)} of {len(CASES)} cases right')
    files = sql_endstate.migration_files(argv[0] if argv else sql_endstate.MIG)
    model = replay(files)
    found = faults(model)
    problems = []
    for key, where in found.items():
        if key in KNOWN:
            print(f'known: foreign key {key} has no index ({where}; listed, made by {KNOWN[key]})')
        else:
            problems.append(f'foreign key {key} has no index whose first columns are its columns: {where}')
    for key in sorted(set(KNOWN) - set(found)):
        problems.append(f'KNOWN lists foreign key {key}, which no longer lacks an index: take it off the list')
    for note in model.notes:
        print(f'not read: {note}')
    nfk = sum(len(t['fks']) for t in model.tables.values())
    print(f'{len(files)} files read, {model.counts["foreign keys made"]} foreign keys and {model.counts["indexes made"]} '
          f'indexes made; at the end {nfk} foreign keys, {len(model.indexes)} indexes')
    for e in errs + problems:
        print('  ' + e)
    if errs or problems:
        print(f'errors: [{len(errs)} cases wrong, {len(problems)} foreign key problems, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
