"""Reads the migration files without a database: splits them into statements and notes what each one makes,
drops or renames. Used by baseline_static_check.py (and handy on its own: python3 tools/sqlscan.py <file.sql>).

It understands the shapes our migrations use, not all of SQL. Anything inside a DO block or a function body is
left alone (it only runs when called), so a guard written as a DO block counts as guarded. The exception: a DO block
that moves functions under an "if to_regprocedure(...) is null" check is read for its renames, which count as guarded.
"""
import re, sys

IDENT = r'(?:"[^"]+"|[A-Za-z_][\w$]*)'
QNAME = rf'(?:{IDENT}\s*\.\s*)?{IDENT}'


INDEX_TABLE = {}   # index name -> its table, filled in as create index statements are read


def split_statements(text):
    """[(line, statement)] with comments removed; dollar-quoted bodies kept whole."""
    out, buf, i, n, line, start = [], [], 0, len(text), 1, None
    while i < n:
        c = text[i]
        if c == '-' and text.startswith('--', i):
            j = text.find('\n', i)
            i = n if j < 0 else j
            continue
        if c == '/' and text.startswith('/*', i):
            j = text.find('*/', i + 2)
            seg = text[i:(n if j < 0 else j + 2)]
            line += seg.count('\n')
            i = n if j < 0 else j + 2
            continue
        if start is None and not c.isspace():
            start = line
        if c == '"':   # a quoted name, which may hold an apostrophe ("see introductions you're part of")
            j = text.find('"', i + 1)
            j = n - 1 if j < 0 else j
            buf.append(text[i:j + 1])
            i = j + 1
            continue
        if c == "'":
            j = i + 1
            while j < n:
                if text[j] == "'" and text.startswith("''", j):
                    j += 2
                    continue
                if text[j] == "'":
                    break
                j += 1
            seg = text[i:j + 1]
            buf.append(seg)
            line += seg.count('\n')
            i = j + 1
            continue
        if c == '$':
            m = re.match(r'\$([A-Za-z_]\w*)?\$', text[i:])
            if m:
                tag = m.group(0)
                j = text.find(tag, i + len(tag))
                j = n if j < 0 else j + len(tag)
                seg = text[i:j]
                buf.append(seg)
                line += seg.count('\n')
                i = j
                continue
        if c == ';':
            s = ''.join(buf).strip()
            if s:
                out.append((start, s))
            buf, start = [], None
            i += 1
            continue
        if c == '\n':
            line += 1
        buf.append(c)
        i += 1
    s = ''.join(buf).strip()
    if s:
        out.append((start, s))
    return out


def unquote(name):
    name = name.strip()
    return name[1:-1] if name.startswith('"') and name.endswith('"') else name.lower()


def qualify(name, default='public'):
    parts = [unquote(p) for p in re.findall(IDENT, name)]
    return '.'.join(parts) if len(parts) > 1 else f'{default}.{parts[0]}'


def strip_bodies(stmt):
    """The statement with dollar-quoted bodies and string literals blanked, for pattern matching."""
    s = re.sub(r'\$([A-Za-z_]\w*|)\$.*?\$\1\$', '$$', stmt, flags=re.S)
    return s


def top_level_split(body):
    parts, depth, buf, q = [], 0, [], False
    for ch in body:
        if ch == "'":
            q = not q
        if not q:
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
            elif ch == ',' and depth == 0:
                parts.append(''.join(buf).strip())
                buf = []
                continue
        buf.append(ch)
    if ''.join(buf).strip():
        parts.append(''.join(buf).strip())
    return parts


def paren_body(s, start):
    """Text inside the parenthesis that opens at or after start."""
    i = s.index('(', start)
    depth = 0
    for j in range(i, len(s)):
        if s[j] == '(':
            depth += 1
        elif s[j] == ')':
            depth -= 1
            if depth == 0:
                return s[i + 1:j]
    return s[i + 1:]


TABLE_CONSTRAINT_WORDS = ('constraint', 'primary', 'unique', 'check', 'foreign', 'exclude', 'like')


def events(stmt):
    """What one statement does, as a list of (kind, name, guarded) tuples.
    kind is one of: table, view, column, index, constraint, policy, trigger, function, job, extension, bucket,
    insert (fixed rows), data-step (an update, or an insert that copies rows: listed as a warning);
    prefixed with 'drop-' or 'rename-' for those actions. guarded says the statement is safe to run twice."""
    s = strip_bodies(stmt)
    low = re.sub(r'\s+', ' ', s).strip()
    ll = low.lower()
    ev = []
    if ll.startswith('do ') or ll.startswith('do$'):
        # Two things are read inside a DO block, and count as guarded: a function moved under an
        # "if to_regprocedure(...) is null" check, and columns added under an "if not exists (... pg_attribute ...)"
        # check (which is how a data step that must run only with its new column is written).
        if re.search(r'\bif not exists\s*\(\s*select 1 from pg_attribute\b', stmt, re.I):
            for m in re.finditer(r'alter table [^;]*? add column [^;]*', re.sub(r'--[^\n]*', '', stmt), re.I):
                ev += [(k, n, True) for k, n, _ in events(m.group(0))]
        if re.search(r'\bif to_regprocedure\(', stmt, re.I):
            for m in re.finditer(rf'alter function ({QNAME})\s*\([^)]*\) (rename to|set schema) ({IDENT})', stmt, re.I):
                old = qualify(m.group(1))
                new = old.split('.')[0] + '.' + unquote(m.group(3)) if m.group(2).lower() == 'rename to' \
                    else unquote(m.group(3)) + '.' + old.split('.')[1]
                ev.append(('rename-function', (old, new), True))
        return ev

    m = re.match(rf'create (?:unlogged )?table (if not exists )?({QNAME})\s*\(', low, re.I)
    if m:
        table = qualify(m.group(2))
        ev.append(('table', table, bool(m.group(1))))
        for item in top_level_split(paren_body(low, m.end() - 1)):
            first = item.split(' ', 1)[0].lower()
            cm = re.match(rf'constraint ({IDENT})', item, re.I)
            if cm:
                ev.append(('constraint', f'{table}.{unquote(cm.group(1))}', bool(m.group(1))))
                continue
            if first in TABLE_CONSTRAINT_WORDS:
                continue
            ev.append(('column', f'{table}.{unquote(item.split(" ", 1)[0])}', bool(m.group(1))))
            for cm in re.finditer(rf'\bconstraint ({IDENT})', item, re.I):
                ev.append(('constraint', f'{table}.{unquote(cm.group(1))}', bool(m.group(1))))
        return ev

    m = re.match(rf'create (or replace )?view ({QNAME})', low, re.I)
    if m:
        return [('view', qualify(m.group(2)), bool(m.group(1)))]

    m = re.match(rf'alter table (?:if exists )?(?:only )?({QNAME}) (.*)$', low, re.I)
    if m:
        table = qualify(m.group(1))
        rest = m.group(2)
        for clause in top_level_split(rest):
            c = clause.strip()
            am = re.match(rf'add column (if not exists )?({IDENT})', c, re.I) or \
                re.match(rf'add (if not exists )?(?!constraint\b)(?!column\b)({IDENT}) ', c, re.I)
            if am:
                col = unquote(am.group(2))
                ev.append(('column', f'{table}.{col}', bool(am.group(1))))
                # constraints written on the column get the names Postgres gives them
                base = f"{table}.{table.split('.')[1]}_{col}"
                for word, suffix in (('references', 'fkey'), ('check', 'check'), ('unique', 'key')):
                    if re.search(rf'\b{word}\b', c, re.I):
                        ev.append(('constraint', f'{base}_{suffix}', bool(am.group(1))))
                continue
            am = re.match(rf'add constraint ({IDENT})', c, re.I)
            if am:
                ev.append(('constraint', f'{table}.{unquote(am.group(1))}', False))
                continue
            am = re.match(rf'drop constraint (if exists )?({IDENT})', c, re.I)
            if am:
                ev.append(('drop-constraint', f'{table}.{unquote(am.group(2))}', bool(am.group(1))))
                continue
            am = re.match(rf'drop column (if exists )?({IDENT})', c, re.I)
            if am:
                ev.append(('drop-column', f'{table}.{unquote(am.group(2))}', bool(am.group(1))))
                continue
            am = re.match(rf'rename column ({IDENT}) to ({IDENT})', c, re.I)
            if am:
                ev.append(('rename-column', (f'{table}.{unquote(am.group(1))}', f'{table}.{unquote(am.group(2))}'), False))
                continue
            am = re.match(rf'rename to ({IDENT})', c, re.I)
            if am:
                ev.append(('rename-table', (table, table.split('.')[0] + '.' + unquote(am.group(1))), False))
        return ev

    m = re.match(rf'create (unique )?index (concurrently )?(if not exists )?({IDENT}) on (?:only )?({QNAME})', low, re.I)
    if m:
        table = qualify(m.group(5))
        name = table.split('.')[0] + '.' + unquote(m.group(4))
        INDEX_TABLE[name] = table
        return [('index', name, bool(m.group(3)))]
    m = re.match(rf'drop index (concurrently )?(if exists )?({QNAME})', low, re.I)
    if m:
        return [('drop-index', qualify(m.group(3)), bool(m.group(2)))]

    m = re.match(rf'create policy ({IDENT}) on ({QNAME})', low, re.I)
    if m:
        return [('policy', f'{qualify(m.group(2))}.{unquote(m.group(1))}', False)]
    m = re.match(rf'drop policy (if exists )?({IDENT}) on ({QNAME})', low, re.I)
    if m:
        return [('drop-policy', f'{qualify(m.group(3))}.{unquote(m.group(2))}', bool(m.group(1)))]

    m = re.match(rf'create (or replace )?(?:constraint )?trigger ({IDENT}) .*? on ({QNAME})', low, re.I)
    if m:
        return [('trigger', f'{qualify(m.group(3))}.{unquote(m.group(2))}', bool(m.group(1)))]
    m = re.match(rf'drop trigger (if exists )?({IDENT}) on ({QNAME})', low, re.I)
    if m:
        return [('drop-trigger', f'{qualify(m.group(3))}.{unquote(m.group(2))}', bool(m.group(1)))]

    m = re.match(rf'create (or replace )?function ({QNAME})\s*\(', low, re.I)
    if m:
        return [('function', qualify(m.group(2)), bool(m.group(1)))]
    m = re.match(rf'drop function (if exists )?(.*)$', low, re.I)
    if m:
        names = [qualify(re.match(QNAME, p.strip()).group(0)) for p in top_level_split(m.group(2))
                 if re.match(QNAME, p.strip()) and p.strip().lower() not in ('cascade', 'restrict')]
        return [('drop-function', n, bool(m.group(1))) for n in names]
    m = re.match(rf'alter function ({QNAME})\s*\([^)]*\) rename to ({IDENT})', low, re.I)
    if m:
        old = qualify(m.group(1))
        return [('rename-function', (old, old.split('.')[0] + '.' + unquote(m.group(2))), False)]
    m = re.match(rf'alter function ({QNAME})\s*\([^)]*\) set schema ({IDENT})', low, re.I)
    if m:
        old = qualify(m.group(1))
        return [('rename-function', (old, unquote(m.group(2)) + '.' + old.split('.')[1]), False)]

    m = re.match(rf'drop table (if exists )?(.*?)( cascade| restrict)?$', low, re.I)
    if m:
        return [('drop-table', qualify(p.strip()), bool(m.group(1))) for p in m.group(2).split(',')]
    m = re.match(rf'drop view (if exists )?({QNAME})', low, re.I)
    if m:
        return [('drop-view', qualify(m.group(2)), bool(m.group(1)))]
    m = re.match(rf'create extension (if not exists )?({IDENT})', low, re.I)
    if m:
        return [('extension', unquote(m.group(2)).lower(), bool(m.group(1)))]

    for jm in re.finditer(r"cron\.schedule\(\s*'([^']+)'", stmt):
        ev.append(('job', jm.group(1), True))
    for jm in re.finditer(r"cron\.unschedule\(\s*'([^']+)'", stmt):
        ev.append(('drop-job', jm.group(1), True))
    if ev:
        return ev

    m = re.match(r'insert into ([\w.]+)', low, re.I)
    if m:
        guarded = bool(re.search(r'\bon conflict\b|\bwhere not exists\b|\bnot exists\s*\(', ll))
        if re.search(r'\bselect\b', ll) and not re.match(r'insert into [\w.]+ \([^)]*\) select \* from \(values', ll):
            # copies rows from other tables: a second run may copy rows that arrived since, whatever the guard
            return [('data-step', qualify(m.group(1)), guarded)]
        return [('insert', qualify(m.group(1)), guarded)]
    m = re.match(r'update ([\w.]+) set', low, re.I)
    if m:
        return [('data-step', qualify(m.group(1)), False)]
    return ev


def scan(text):
    """[(line, kind, name, guarded)] for one file."""
    out = []
    for line, stmt in split_statements(text):
        for kind, name, guarded in events(stmt):
            out.append((line, kind, name, guarded))
    return out


if __name__ == '__main__':
    for path in sys.argv[1:]:
        for line, kind, name, guarded in scan(open(path).read()):
            print(f'{path}:{line}\t{kind}\t{name}\t{"guarded" if guarded else "-"}')
