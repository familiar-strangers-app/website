"""Checks, without a database, that the migration files leave anon and authenticated (or public, which reaches both)
holding no TRUNCATE, REFERENCES, TRIGGER or MAINTAIN on any table or view, no "grant all" on one, and no SELECT on the
whole of a table in COLUMNS_ONLY (CLAUDE.md,
rule 3: those four are never granted to anon or authenticated, and every grant names its columns).

  python3 tools/table_grants_check.py                  check supabase/migrations/
  python3 tools/table_grants_check.py <folder>         check the .sql files in another folder (a scratch copy)

Replays every file in run order (sql_endstate.py; statements inside DO blocks and function bodies count), keeping:
  * each table's and view's privileges per role: grant and revoke on named tables or on all tables in a schema
    (a column grant of REFERENCES counts as REFERENCES; revoke takes a privilege away, columns and all; "revoke grant
    option for" takes nothing), and drop or rename of the table;
  * where a "grant all" stands: it fails until a later "revoke all" from that role on that table, or the table goes;
  * the default privileges for tables made by postgres (alter default privileges [for role postgres] [in schema s]
    grant/revoke ... on tables), given to each table or view as it's made. They start as Supabase gives a new
    project: all privileges on tables in public to anon and authenticated, as a "grant all". The baseline takes them
    all away; 20261204214417_groups_2a_grants_message_source.sql takes the four away again.
At the end each of those fails, and so does a default that would still give one of the four to anon, authenticated
or public. A grant or revoke built at run time (execute format(...)) can't be read: it's listed under "not read:" and
doesn't fail the run. The one exception is the loop sql_endstate.py reads (the same revoke on every table of a
schema), read as "on all tables in schema".

KNOWN lists faults found in today's files, each to be fixed by its own ticket: they print as "known:" and don't fail,
and an entry that is no longer a fault fails, so the list can't go stale.
Runs its own cases first, then the files. The last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, sql_endstate

# 'what is held, as faults() names it': 'file that made it'
KNOWN = {}

IDENT, QNAME = sqlscan.IDENT, sqlscan.QNAME
PRIVS = ('select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger', 'maintain')
# Read by a list of columns: SELECT on the whole of one of these is a fault (cities_read_columns: no map id, no day added)
COLUMNS_ONLY = ('public.cities',)
BAD = ('truncate', 'references', 'trigger', 'maintain')
WATCHED = ('anon', 'authenticated', 'public')
OTHER_OBJECTS = re.compile(r'(?:all )?(?:functions?|procedures?|routines?|sequences?|schema|database|type|domain|'
                           r'foreign|language|large object|tablespace|parameter)\b', re.I)
RELEVANT = re.compile(r'\b(grant|revoke|default privileges)\b', re.I)
PLATFORM = 'Supabase\'s default for a new project'


def privileges(text):
    """(set of privileges, is 'all') from the list between grant/revoke and on."""
    t = text.strip().lower()
    if re.fullmatch(r'all(?: privileges)?(?: ?\(.*\))?', t, re.S):
        return set(PRIVS), True
    out = set()
    for p in sqlscan.top_level_split(t):
        name = p.split('(')[0].strip()
        if name in PRIVS:
            out.add(name)
    return out, False


def roles(text):
    text = re.sub(r'\b(with grant option|granted by .*|cascade|restrict)\s*$', '', text.strip(), flags=re.I)
    return {sqlscan.unquote(r.strip()) for r in text.split(',') if r.strip()}


class Model:
    def __init__(self):
        self.tables = set()
        self.held = {}      # (table, role) -> {privilege: 'file:line'}
        self.all = {}       # (table, role) -> 'file:line' of a grant all
        self.default = {'public': {r: {p: PLATFORM for p in PRIVS} for r in ('anon', 'authenticated')}}
        self.default_all = {('public', 'anon'): PLATFORM, ('public', 'authenticated'): PLATFORM}
        self.notes = []
        self.counts = {'grants': 0, 'revokes': 0, 'defaults': 0}

    def made(self, t):
        self.tables.add(t)
        schema = t.split('.')[0]
        for r, privs in list(self.default.get(schema, {}).items()) + list(self.default.get('*', {}).items()):
            for p, src in privs.items():
                self.held.setdefault((t, r), {})[p] = src
        for (s, r), src in self.default_all.items():
            if s in (schema, '*'):
                self.all[(t, r)] = src

    def gone(self, t):
        self.tables.discard(t)
        for d in (self.held, self.all):
            for k in [k for k in d if k[0] == t]:
                d.pop(k)

    def targets(self, objs):
        m = re.fullmatch(r'all tables in schema (.*)', objs.strip(), re.I)
        if m:
            schemas = {sqlscan.unquote(s.strip()) for s in m.group(1).split(',')}
            return [t for t in sorted(self.tables) if t.split('.')[0] in schemas]
        objs = re.sub(r'^table ', '', objs.strip(), flags=re.I)
        return [sqlscan.qualify(o.strip()) for o in objs.split(',') if o.strip()]

    def statement(self, fn, line, stmt):
        s = sql_endstate.flat(stmt)
        at = f'{fn}:{line}'
        m = re.match(rf'create (?:unlogged )?table (if not exists )?({QNAME})', s, re.I)
        if m:
            t = sqlscan.qualify(m.group(2))
            if not (m.group(1) and t in self.tables):
                self.gone(t)
                self.made(t)
            return
        m = re.match(rf'create (or replace )?(?:materialized )?view (?:if not exists )?({QNAME})', s, re.I)
        if m:
            t = sqlscan.qualify(m.group(2))
            if t not in self.tables:
                self.made(t)
            return
        m = re.match(r'drop (?:table|view|materialized view) (?:if exists )?(.*?)(?: cascade| restrict)?$', s, re.I)
        if m:
            for t in m.group(1).split(','):
                self.gone(sqlscan.qualify(t.strip()))
            return
        m = re.match(rf'alter (?:table|view) (?:if exists )?(?:only )?({QNAME}) rename to ({IDENT})$', s, re.I)
        if m:
            old = sqlscan.qualify(m.group(1))
            new = old.split('.')[0] + '.' + sqlscan.unquote(m.group(2))
            if old in self.tables:
                self.tables.discard(old)
                self.tables.add(new)
            for d in (self.held, self.all):
                for k in [k for k in d if k[0] == old]:
                    d[(new, k[1])] = d.pop(k)
            return
        m = re.match(r'alter default privileges (?:for (?:role|user) (\S+) )?(?:in schema (.+?) )?(grant|revoke) (.*)$', s, re.I)
        if m:
            self.counts['defaults'] += 1
            if m.group(1) and sqlscan.unquote(m.group(1).rstrip(',')) != 'postgres':
                return
            rest = m.group(4)
            dm = re.match(r'(grant option for )?(.*?) on tables (?:to|from) (.*)$', rest, re.I)
            if not dm or dm.group(1):
                return
            privs, is_all = privileges(dm.group(2))
            schemas = {sqlscan.unquote(x.strip()) for x in m.group(2).split(',')} if m.group(2) else {'*'}
            for sc in schemas:
                for r in roles(dm.group(3)):
                    cur = self.default.setdefault(sc, {}).setdefault(r, {})
                    if m.group(3).lower() == 'grant':
                        for p in privs:
                            cur[p] = at
                        if is_all:
                            self.default_all[(sc, r)] = at
                    else:
                        for p in privs:
                            cur.pop(p, None)
                        if is_all:
                            self.default_all.pop((sc, r), None)
            return
        m = re.match(r'grant (.*?) on (.*?) to (.*)$', s, re.I)
        if m and not OTHER_OBJECTS.match(m.group(2)):
            self.counts['grants'] += 1
            privs, is_all = privileges(m.group(1))
            if re.search(r'\(', m.group(1)) and not is_all:
                # a column grant: only REFERENCES matters here, and it counts as held
                privs = {p for p in privs if p in BAD}
            for t in self.targets(m.group(2)):
                self.tables.add(t)   # a table no file makes (storage.objects, say) still counts once granted on
                for r in roles(m.group(3)):
                    for p in privs:
                        self.held.setdefault((t, r), {})[p] = at
                    if is_all:
                        self.all[(t, r)] = at
            return
        m = re.match(r'revoke (grant option for )?(.*?) on (.*?) from (.*)$', s, re.I)
        if m and not OTHER_OBJECTS.match(m.group(3)):
            self.counts['revokes'] += 1
            if m.group(1):
                return
            privs, is_all = privileges(m.group(2))
            for t in self.targets(m.group(3)):
                for r in roles(m.group(4)):
                    cur = self.held.get((t, r), {})
                    for p in privs:
                        cur.pop(p, None)
                    if is_all:
                        self.all.pop((t, r), None)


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
    """{'what is held': 'where it came from'}"""
    out = {}
    for (t, r), privs in sorted(model.held.items()):
        if r not in WATCHED or t not in model.tables:
            continue
        for p in BAD:
            if p in privs:
                out[f'{r} holds {p.upper()} on {t}'] = privs[p]
        if t in COLUMNS_ONLY and 'select' in privs:
            out[f'{r} holds SELECT on the whole of {t}'] = privs['select']
    for (t, r), src in sorted(model.all.items()):
        if r in WATCHED and t in model.tables:
            out[f'grant all on {t} to {r}'] = src
    for sc, by_role in sorted(model.default.items()):
        for r, privs in sorted(by_role.items()):
            for p in BAD:
                if r in WATCHED and p in privs:
                    out[f'default privileges give {r} {p.upper()} on new tables in schema {sc}'] = privs[p]
    return out


GROUPS_2A = ("do $g$\ndeclare t record;\nbegin\n  for t in select c.relname from pg_class c\n"
             "           where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') loop\n"
             "    execute format('revoke truncate, references, trigger, maintain on public.%I from anon, authenticated', t.relname);\n"
             "  end loop;\nend $g$;\n"
             "alter default privileges for role postgres in schema public\n"
             "  revoke truncate, references, trigger, maintain on tables from anon, authenticated;")

# Most cases start where the baseline leaves the defaults (nothing for anon or authenticated); the ones whose files
# start with FRESH start from a new Supabase project.
SETTLED = ('0_settled.sql', "alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;")
FRESH = ('0_fresh.sql', '')

# (name, [(file, text)], faults expected)
CASES = [
    ('TRUNCATE to anon fails', [('1_a.sql', "create table private.t_x (id int);\ngrant truncate on private.t_x to anon;")],
     {'anon holds TRUNCATE on private.t_x'}),
    ('REFERENCES to authenticated fails, a column REFERENCES too',
     [('1_a.sql', "create table private.t_x (id int);\ncreate table private.u_x (id int);\n"
                  "grant select, references on table private.t_x to authenticated;\n"
                  "grant references (id) on private.u_x to authenticated;")],
     {'authenticated holds REFERENCES on private.t_x', 'authenticated holds REFERENCES on private.u_x'}),
    ('TRIGGER to public fails', [('1_a.sql', "create table private.t_x (id int);\ngrant trigger on private.t_x to public;")],
     {'public holds TRIGGER on private.t_x'}),
    ('MAINTAIN on all tables in a schema fails',
     [('1_a.sql', "create table private.t_x (id int);\ngrant maintain on all tables in schema private to anon, authenticated;")],
     {'anon holds MAINTAIN on private.t_x', 'authenticated holds MAINTAIN on private.t_x'}),
    ('grant all on a table fails',
     [('1_a.sql', "create table private.t_x (id int);\ngrant all on private.t_x to authenticated;")],
     {'grant all on private.t_x to authenticated', 'authenticated holds TRUNCATE on private.t_x',
      'authenticated holds REFERENCES on private.t_x', 'authenticated holds TRIGGER on private.t_x',
      'authenticated holds MAINTAIN on private.t_x'}),
    ('grant all privileges on all tables in a schema fails, then a revoke all passes',
     [('1_a.sql', "create table private.t_x (id int);\ngrant all privileges on all tables in schema private to anon;"),
      ('2_b.sql', "revoke all on private.t_x from anon;")], set()),
    ('a grant later revoked passes',
     [('1_a.sql', "create table private.t_x (id int);\ngrant select, truncate on private.t_x to anon;"),
      ('2_b.sql', "revoke truncate on private.t_x from anon;")], set()),
    ('a revoke of the four leaves a grant all standing',
     [('1_a.sql', "create table private.t_x (id int);\ngrant all on private.t_x to anon;"),
      ('2_b.sql', "revoke truncate, references, trigger, maintain on private.t_x from anon;")],
     {'grant all on private.t_x to anon'}),
    ('select and column grants pass; function grants are not tables',
     [('1_a.sql', "create table private.t_x (id int, a text);\ngrant select (id, a), update (a) on private.t_x to authenticated;\n"
                  "grant select on private.t_x to anon;\ngrant all on function private.f() to authenticated;")], set()),
    ('a table made before the default is changed gets Supabase\'s grant all',
     [FRESH, ('1_a.sql', "create table public.t_x (id int);")],
     {'grant all on public.t_x to anon', 'grant all on public.t_x to authenticated',
      'anon holds TRUNCATE on public.t_x', 'anon holds REFERENCES on public.t_x', 'anon holds TRIGGER on public.t_x',
      'anon holds MAINTAIN on public.t_x', 'authenticated holds TRUNCATE on public.t_x',
      'authenticated holds REFERENCES on public.t_x', 'authenticated holds TRIGGER on public.t_x',
      'authenticated holds MAINTAIN on public.t_x',
      'default privileges give anon TRUNCATE on new tables in schema public',
      'default privileges give anon REFERENCES on new tables in schema public',
      'default privileges give anon TRIGGER on new tables in schema public',
      'default privileges give anon MAINTAIN on new tables in schema public',
      'default privileges give authenticated TRUNCATE on new tables in schema public',
      'default privileges give authenticated REFERENCES on new tables in schema public',
      'default privileges give authenticated TRIGGER on new tables in schema public',
      'default privileges give authenticated MAINTAIN on new tables in schema public'}),
    ('the baseline\'s revoke all, then groups_2a, leave nothing',
     [FRESH, ('1_a.sql', "create table public.s_x (id int);\n"
                  "alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;\n"
                  "create table public.t_x (id int);\nrevoke all on public.s_x from anon, authenticated;\n"
                  "grant select, insert, update, delete on public.t_x to authenticated;"),
      ('2_b.sql', GROUPS_2A), ('3_c.sql', "create table public.u_x (id int);")], set()),
    ('groups_2a\'s loop and default take the four away from older tables',
     [FRESH, ('1_a.sql', "create table public.s_x (id int);\n"
                  "alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;\n"
                  "alter default privileges for role postgres in schema public grant select, insert, update, delete, truncate, "
                  "references, trigger, maintain on tables to anon, authenticated;\n"
                  "create table public.t_x (id int);\nrevoke all on public.s_x from anon, authenticated;"),
      ('2_b.sql', GROUPS_2A), ('3_c.sql', "create table public.u_x (id int);")], set()),
    ('a default that gives TRIGGER fails, and so does the table made after it',
     [('1_a.sql', "alter default privileges in schema private grant trigger on tables to authenticated;\n"
                  "create table private.t_x (id int);")],
     {'default privileges give authenticated TRIGGER on new tables in schema private',
      'authenticated holds TRIGGER on private.t_x'}),
    ('a grant in a DO block fails',
     [('1_a.sql', "create table private.t_x (id int);\n"
                  "do $$ begin\n  if to_regclass('private.t_x') is not null then\n"
                  "    grant truncate on private.t_x to authenticated;\n  end if;\nend $$;")],
     {'authenticated holds TRUNCATE on private.t_x'}),
    ('SELECT on a whole table that is read by columns fails, until it is a list of columns',
     [('1_a.sql', "create table public.cities (id int, a text);\ngrant select on public.cities to authenticated;\ngrant select (id) on public.cities to anon;")],
     {'authenticated holds SELECT on the whole of public.cities'}),
    ('... and passes once it is',
     [('1_a.sql', "create table public.cities (id int, a text);\ngrant select on public.cities to authenticated;"),
      ('2_b.sql', "revoke select on public.cities from authenticated;\ngrant select (id) on public.cities to authenticated;")], set()),
    ('a dropped table passes',
     [('1_a.sql', "create table private.t_x (id int);\ngrant truncate on private.t_x to anon;\ndrop table private.t_x;")],
     set()),
]


def run_cases():
    errs = []
    for name, files, want in CASES:
        got = set(faults(replay(files if files[0] == FRESH else [SETTLED] + files)))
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
            print(f'known: {key} ({where}; listed)')
        else:
            problems.append(f'{key}: {where}')
    for key in sorted(set(KNOWN) - set(found)):
        problems.append(f'KNOWN lists "{key}", which is no longer so: take it off the list')
    for note in model.notes:
        print(f'not read: {note}')
    c = model.counts
    print(f'{len(files)} files read, {c["grants"]} table grants, {c["revokes"]} table revokes and {c["defaults"]} default '
          f'privilege changes; {len(model.tables)} tables and views at the end')
    for e in errs + problems:
        print('  ' + e)
    if errs or problems:
        print(f'errors: [{len(errs)} cases wrong, {len(problems)} grant problems, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
