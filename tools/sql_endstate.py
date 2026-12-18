"""Shared reading for the end-state checks (policy_uid_check.py, fk_index_check.py, table_grants_check.py): the
migration files in run order, and every statement in them that runs, including the ones inside DO blocks and function
bodies. No database, no network.

  statements(text) yields (line, statement, where) for one file, in order. where is 'top' for a statement of the file
  itself, 'do' for one inside a DO block, 'function' for one inside a function body (counted as if it ran: a guard
  written as a function or DO block still makes its policy, index or grant), and 'loop' for the one loop shape read
  below. A statement built at run time (execute format(...), or a string glued together) can't be read: it comes back
  as where='not read', with the text of the execute, so each check can list the ones that touch what it checks.
  An execute of one fixed string ('...' or $x$...$x$) is read like any other statement.

The one loop read: a DO block that runs the same grant or revoke on every table of a schema,
    for t in select ... from pg_class c where c.relnamespace = '<schema>'::regnamespace ... loop
      execute format('revoke <privileges> on <schema>.%I from <roles>', t.relname);
comes back as "revoke <privileges> on all tables in schema <schema> from <roles>" (where='loop').
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, date_migrations

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
MIG = os.path.join(ROOT, 'supabase', 'migrations')

DOLLAR = re.compile(r'\$([A-Za-z_]\w*)?\$')
START = re.compile(r'(?:^|\b(?:begin|then|else|loop)\b)\s*((?:create|alter|drop|grant|revoke)\b[\s\S]*)$', re.I)
EXECUTE = re.compile(r'\bexecute\s+([\s\S]*)$', re.I)
LOOP = re.compile(r"\bfor\s+(\w+)\s+in\s+select\b[\s\S]*?\bfrom\s+pg_class\b[\s\S]*?\brelnamespace\s*=\s*'(\w+)'::regnamespace"
                  r"[\s\S]*?\bloop\s+execute\s+format\(\s*'((?:grant|revoke)\s[^']*?\bon\s+(?:table\s+)?\w+\.%I\s[^']*)'\s*,\s*\1\.relname\s*\)",
                  re.I)


def migration_files(folder=MIG):
    """[(file name, text)] in run order."""
    names = [f for f in os.listdir(folder) if f.endswith('.sql')]
    by_short = {date_migrations.short_name(f): f for f in names}
    return [(by_short[s], open(os.path.join(folder, by_short[s]), encoding='utf-8').read())
            for s in date_migrations.ordered(names)]


def blank_strings(text):
    """text with string literals blanked to '' (so a word inside a string can't match)."""
    return re.sub(r"'(?:[^']|'')*'", "''", text)


def first_body(stmt):
    """(offset, body) of the first dollar-quoted piece in a statement, or (None, None)."""
    m = DOLLAR.search(stmt)
    if not m:
        return None, None
    end = stmt.find(m.group(0), m.end())
    end = len(stmt) if end < 0 else end
    return m.end(), stmt[m.end():end]


def literal(expr):
    """The text of a fixed string ('...' or $x$...$x$) that is the whole expression, else None."""
    e = expr.strip()
    m = re.fullmatch(r"'((?:[^']|'')*)'", e, re.S)
    if m:
        return m.group(1).replace("''", "'")
    m = re.fullmatch(r'(\$([A-Za-z_]\w*)?\$)([\s\S]*)\1', e)
    return m.group(3) if m else None


def inner(body, line0, where):
    """Statements inside a DO block or function body."""
    for line, piece in sqlscan.split_statements(body):
        at = line0 + line - 1
        lm = LOOP.search(piece)
        if lm and where == 'do':
            sql = lm.group(3).replace(f'{lm.group(2)}.%I', '', 1)
            sql = re.sub(r'\bon\s+(?:table\s+)?(?=(?:from|to)\b)', f'on all tables in schema {lm.group(2)} ', sql, flags=re.I)
            yield at, sql, 'loop'
            continue
        em = EXECUTE.search(piece)
        if em:
            lit = literal(em.group(1))
            if lit is not None:
                for _, s in sqlscan.split_statements(lit):
                    yield at, s, where
            else:
                yield at, em.group(1), 'not read'
            continue
        sm = START.search(piece)
        if sm:
            yield at + piece[:sm.start(1)].count('\n'), sm.group(1), where


def statements(text):
    for line, stmt in sqlscan.split_statements(text):
        low = stmt.lstrip().lower()
        if re.match(r'do\b', low):
            off, body = first_body(stmt)
            if body is not None:
                yield from inner(body, line + stmt[:off].count('\n'), 'do')
            continue
        if re.match(r'create\s+(or\s+replace\s+)?(function|procedure)\b', low):
            off, body = first_body(stmt)
            if body is not None:
                yield from inner(body, line + stmt[:off].count('\n'), 'function')
            continue
        yield line, stmt, 'top'


def flat(stmt):
    """One line, single spaces, string literals kept."""
    return re.sub(r'\s+', ' ', stmt).strip()


if __name__ == '__main__':
    for path in sys.argv[1:]:
        for line, stmt, where in statements(open(path, encoding='utf-8').read()):
            print(f'{path}:{line}\t{where}\t{flat(stmt)[:120]}')
