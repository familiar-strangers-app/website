"""Safety for rolled-back blocks. A RETURN in a test's checks (or in the migration build.py puts in front of them)
would end a block normally, so its final raise never runs and what it wrote is COMMITTED; a COMMIT, ROLLBACK,
SAVEPOINT, RELEASE, START TRANSACTION or BEGIN; would end or split the transaction. The builders also run each test as
its own DO (where these fail or only end that DO), but they refuse them outright.

returns(sql) finds them in real code: not in a comment, a string ('…', E'…' with backslash escapes, U&'…'), a quoted
identifier ("…", U&"…") or a dollar-quoted body (a function or DO the test creates). It gives (line, word) pairs.
refuse(sql, where) stops the build with a message naming the file and lines."""
import re

IDENT = re.compile(r'[A-Za-z0-9_$]')

def code_only(sql):
    """sql with comments and quoted text blanked out (newlines kept, so line numbers still match)."""
    out, i, n = [], 0, len(sql)
    blank = lambda s: re.sub(r'[^\n]', ' ', s)
    prev_ident = lambda k: k > 0 and IDENT.match(sql[k - 1]) is not None
    def quoted(i, q, backslash):          # sql[i] is the opening quote; returns the index after the closing one
        j = i + 1
        while j < n:
            if backslash and sql[j] == '\\': j += 2
            elif sql[j] == q and j + 1 < n and sql[j + 1] == q: j += 2
            elif sql[j] == q: return j + 1
            else: j += 1
        return n
    while i < n:
        c = sql[i]
        if sql.startswith('--', i):
            j = sql.find('\n', i); j = n if j < 0 else j
        elif sql.startswith('/*', i):
            j, depth = i + 2, 1                # block comments nest in Postgres
            while j < n and depth:
                if sql.startswith('/*', j): depth += 1; j += 2
                elif sql.startswith('*/', j): depth -= 1; j += 2
                else: j += 1
        elif c in 'eE' and sql[i + 1:i + 2] == "'" and not prev_ident(i):
            j = quoted(i + 1, "'", True)
        elif c in 'uU' and sql[i + 1:i + 2] == '&' and sql[i + 2:i + 3] in ("'", '"') and not prev_ident(i):
            j = quoted(i + 2, sql[i + 2], False)
        elif c in ("'", '"'):
            j = quoted(i, c, False)
        elif c == '$' and not prev_ident(i) and (m := re.match(r'\$([A-Za-z_][A-Za-z0-9_]*)?\$', sql[i:])):
            tag = m.group(0)
            j = sql.find(tag, i + len(tag)); j = n if j < 0 else j + len(tag)
        else:
            out.append(c); i += 1
            continue
        out.append(blank(sql[i:j])); i = j
    return ''.join(out)

WORDS = re.compile(r'\b(return|commit|rollback|savepoint|release|start\s+transaction)\b|\bbegin\s*;', re.I)

def returns(sql):
    code = code_only(sql)
    return [(code.count('\n', 0, m.start()) + 1, re.sub(r'\s+', ' ', m.group(0)).lower()) for m in WORDS.finditer(code)]

def refuse(sql, where):
    found = returns(sql)
    if found:
        what = ', '.join(f'{w.upper()} on line {ln}' for ln, w in found)
        raise SystemExit(f'{where}: {what}. That would end the rolled-back block without its raise (and keep what '
                         'the test wrote) or end its transaction; take it out.')
