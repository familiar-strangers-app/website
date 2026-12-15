"""Checks, without a database, that no migration file uses a table, view, function or type it makes itself above
the statement that makes it.

  python3 tools/use_before_create_check.py            check every file in supabase/migrations/
  python3 tools/use_before_create_check.py <file.sql> check one file as if it were the newest (handy for an old
                                                      version of a file, from git show)

Staging hides this: it already has the object from an earlier build, so the file runs there, and stops on
production or on a build from nothing. Only objects no earlier file made count (so a table an earlier file made,
declared again lower down with "create table if not exists", is fine).

What counts as a use, above the making statement: the object's name in any statement Postgres reads as it runs the
file, including inside a DO block (it runs in place), a function's header (argument and return types), and a
"language sql" function's body (checked when it's made). Not uses: comments, string literals, other dollar-quoted
text (a cron command, dynamic SQL), a plpgsql function body (read only when called), "drop ... if exists", and
anything in a DO block whose text names the object in a string (a to_regclass(...) or catalog check guards it).
Public objects count unqualified too (public.x or x); others only with their schema.
Runs its own cases first, then the files. Exits 1 with a list if anything fails; the last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, date_migrations

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
MIG = os.path.join(ROOT, 'supabase', 'migrations')


MAKES = ('table', 'view', 'function')
TYPE_RE = re.compile(rf'^create (?:type|domain) ({sqlscan.QNAME})', re.I)
# what a DO block makes inside itself (sqlscan leaves DO blocks alone)
DO_MAKES_RE = re.compile(rf'\bcreate (?:or replace )?(?:unlogged )?(?:table|view|function|type|domain) '
                         rf'(?:if not exists )?({sqlscan.QNAME})', re.I)
DOLLAR_RE = re.compile(r'\$([A-Za-z_]\w*)?\$')


def blank(text, keep_first_dollar=False):
    """text with comments, string literals and dollar-quoted text turned to spaces (newlines kept, so offsets hold).
    keep_first_dollar keeps the inside of the first dollar-quoted piece (a DO block's body), blanking within it."""
    out, i, n = [], 0, len(text)
    sp = lambda s: re.sub(r'[^\n]', ' ', s)
    while i < n:
        c = text[i]
        if text.startswith('--', i):
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(sp(text[i:j])); i = j; continue
        if text.startswith('/*', i):
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append(sp(text[i:j])); i = j; continue
        if c == '"':
            j = text.find('"', i + 1)
            j = n if j < 0 else j + 1
            out.append(text[i:j]); i = j; continue
        if c == "'":
            j = i + 1
            while j < n:
                if text.startswith("''", j):
                    j += 2; continue
                if text[j] == "'":
                    break
                j += 1
            j = min(j + 1, n)
            out.append(sp(text[i:j])); i = j; continue
        if c == '$':
            m = DOLLAR_RE.match(text, i)
            if m and not (i > 0 and (text[i - 1].isalnum() or text[i - 1] == '_')):
                tag = m.group(0)
                k = text.find(tag, m.end())
                k = n if k < 0 else k
                if keep_first_dollar:
                    keep_first_dollar = False
                    out.append(' ' * len(tag) + blank(text[m.end():k]) + ' ' * len(text[k:k + len(tag)]))
                else:
                    out.append(sp(text[i:k + len(tag)]))
                i = k + len(tag); continue
        out.append(c); i += 1
    return ''.join(out)


def strings_in(text):
    return re.findall(r"'((?:[^']|'')*)'", text)


def made_by_statement(stmt):
    """Names (schema.name) a statement makes: tables, views, functions, types, renamed-to names, and what a DO
    block makes inside itself."""
    names = set()
    for kind, name, _ in sqlscan.events(stmt):
        if kind in MAKES:
            names.add(name)
        elif kind in ('rename-table', 'rename-function'):
            names.add(name[1])
    low = re.sub(r'\s+', ' ', stmt).strip()
    m = TYPE_RE.match(low)
    if m:
        names.add(sqlscan.qualify(m.group(1)))
    if re.match(r'do\b', low, re.I):
        for m in DO_MAKES_RE.finditer(blank(stmt, keep_first_dollar=True)):
            names.add(sqlscan.qualify(m.group(1)))
    return names


def made_in(text):
    names = set()
    for _, stmt in sqlscan.split_statements(text):
        names |= made_by_statement(stmt)
    return names


def name_re(qname):
    schema, name = qname.split('.', 1)
    q = lambda s: rf'(?:"{re.escape(s)}"|{re.escape(s)})'
    parts = [rf'(?<![\w$."]){q(schema)}\s*\.\s*{q(name)}(?![\w$"])']
    if schema == 'public':
        # unqualified: only where a table or a function call stands, so a column of the same name doesn't count
        parts.append(rf'\b(?:from|join|into|update|table|references|on|only|view)\s+{q(name)}(?![\w$".])')
        parts.append(rf'(?<![\w$."]){q(name)}\s*\(')
    return re.compile('|'.join(parts), re.I)


def readable(stmt):
    """The parts of a statement Postgres reads as the file runs, with everything else blanked."""
    low = re.sub(r'\s+', ' ', stmt).strip().lower()
    if re.match(r'drop \w+(?: \w+)? if exists\b', low):
        return ''
    if re.match(r'do\b', low):
        return blank(stmt, keep_first_dollar=True)
    if re.match(r'create (or replace )?(function|procedure)\b', low):
        header = sqlscan.strip_bodies(stmt)
        if re.search(r"\blanguage\s+'?sql'?\b", header, re.I):
            # a sql-language body is checked when the function is made: keep it
            return blank(stmt, keep_first_dollar=True)
        return blank(stmt)
    return blank(stmt)


def uses(text, before):
    """[(line, name)] for each object this file makes, not made by an earlier file (before), that a statement above
    the one making it names."""
    stmts = sqlscan.split_statements(text)
    first = {}
    for idx, (_, stmt) in enumerate(stmts):
        for name in made_by_statement(stmt):
            if name not in before and name not in first:
                first[name] = idx
    found = []
    for name, at in sorted(first.items(), key=lambda x: x[1]):
        rx = name_re(name)
        bare = name.split('.', 1)[1]
        for line, stmt in stmts[:at]:
            body = readable(stmt)
            m = rx.search(body)
            if not m:
                continue
            if re.match(r'\s*do\b', stmt, re.I) and any(bare in s.lower() for s in strings_in(stmt)):
                continue   # the DO block checks for it by name first
            found.append((line + body[:m.start()].count('\n'), name))
    return found


def check_files():
    names = [f for f in os.listdir(MIG) if f.endswith('.sql')]
    by_short = {date_migrations.short_name(f): f for f in names}
    before, problems, n = set(), [], 0
    for short in date_migrations.ordered(names):
        fn = by_short[short]
        text = open(os.path.join(MIG, fn), encoding='utf-8').read()
        for line, name in uses(text, before):
            problems.append(f'{fn}:{line}: uses {name} above the statement that makes it (no earlier file makes it)')
        before |= made_in(text)
        n += 1
    return problems, n


def check_one(path):
    """One file, checked as if it were the newest: what every file in supabase/migrations/ makes counts as earlier,
    except what this file makes for the first time (its own name may be there too, so its own file is left out)."""
    text = open(path, encoding='utf-8').read()
    base = date_migrations.short_name(os.path.basename(path))
    before = set()
    for f in os.listdir(MIG):
        if f.endswith('.sql') and date_migrations.short_name(f) != base:
            before |= made_in(open(os.path.join(MIG, f), encoding='utf-8').read())
    return [f'{path}:{line}: uses {name} above the statement that makes it' for line, name in uses(text, before)], 1


# (name, earlier files' text, this file's text, expect a problem)
CASES = [
    ('a: insert above create table fails', '',
     "insert into private.jobs_x (id) values (1);\ncreate table if not exists private.jobs_x (id int);", True),
    ('a: update above create table fails', '',
     "update private.jobs_x set id = 2;\ncreate table if not exists private.jobs_x (id int);", True),
    ('a: select above create table fails', '',
     "select count(*) from private.jobs_x;\ncreate table if not exists private.jobs_x (id int);", True),
    ('a: unqualified public table above create fails', '',
     "insert into thing_x (id) values (1);\ncreate table if not exists public.thing_x (id int);", True),
    ('b: insert below create table passes', '',
     "create table if not exists private.jobs_x (id int);\ninsert into private.jobs_x (id) values (1);", False),
    ('c: DO block above create table fails', '',
     "do $$ begin\n  update private.jobs_x set id = 2;\nend $$;\ncreate table if not exists private.jobs_x (id int);", True),
    ('c: DO block with a guard on the table passes', '',
     "do $$ begin\n  if to_regclass('private.jobs_x') is not null then\n    update private.jobs_x set id = 2;\n"
     "  end if;\nend $$;\ncreate table if not exists private.jobs_x (id int);", False),
    ('d: plpgsql body naming a lower table passes', '',
     "create or replace function private.f_x() returns int language plpgsql as $$\nbegin\n"
     "  return (select count(*) from private.jobs_x);\nend $$;\ncreate table if not exists private.jobs_x (id int);", False),
    ('d: sql-language body naming a lower table fails', '',
     "create or replace function private.f_x() returns bigint language sql as $$\n"
     "  select count(*) from private.jobs_x\n$$;\ncreate table if not exists private.jobs_x (id int);", True),
    ('d: function returning a lower table\'s rows fails', '',
     "create or replace function private.f_x() returns setof private.jobs_x language plpgsql as $$\nbegin\n"
     "  return;\nend $$;\ncreate table if not exists private.jobs_x (id int);", True),
    ('e: table an earlier file made, declared again lower, passes',
     "create table if not exists private.jobs_x (id int);",
     "insert into private.jobs_x (id) values (1);\ncreate table if not exists private.jobs_x (id int);", False),
    ('comment, string and drop-if-exists above create pass', '',
     "-- private.jobs_x keeps the jobs\ncomment on schema private is 'see private.jobs_x';\n"
     "drop table if exists private.jobs_x;\ncreate table if not exists private.jobs_x (id int);", False),
    ('a cron command above create passes', '',
     "select cron.schedule('j', '* * * * *', $$select private.f_x()$$);\n"
     "create or replace function private.f_x() returns void language plpgsql as $$ begin end $$;", False),
    ('calling a function above its create fails', '',
     "select private.f_x();\n"
     "create or replace function private.f_x() returns void language plpgsql as $$ begin end $$;", True),
    ('grant on a view above its create fails', '',
     "grant select on private.v_x to authenticated;\ncreate or replace view private.v_x as select 1;", True),
    ('a type used above its create fails', '',
     "create table if not exists private.t_x (k private.kind_x);\ncreate type private.kind_x as enum ('a');", True),
    ('a column named like a new public table passes', '',
     "alter table public.profiles add column if not exists thing_x text;\n"
     "create table if not exists public.thing_x (id int);", False),
]


def run_cases():
    errs = []
    for name, earlier, text, want in CASES:
        got = uses(text, made_in(earlier) if earlier else set())
        if bool(got) != want:
            errs.append(f'case "{name}": expected {"a problem" if want else "no problem"}, got {got or "none"}')
    return errs


def main(argv):
    errs = run_cases()
    print(f'{len(CASES) - len(errs)} of {len(CASES)} cases right')
    problems, n = check_one(argv[0]) if argv else check_files()
    print(f'{n} files read')
    for e in errs + problems:
        print('  ' + e)
    if errs or problems:
        print(f'errors: [{len(errs)} cases wrong, {len(problems)} files with a use before create, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
