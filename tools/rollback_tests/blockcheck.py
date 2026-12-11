"""Safety for rolled-back blocks: a bare RETURN in a test's checks would end the whole do-block normally, so its
final raise never runs and everything the test wrote is COMMITTED. returns(sql) finds every RETURN that is real code
(not in a comment, a quoted string or a dollar-quoted body such as a function the test creates), as line numbers.
refuse(sql, where) stops the build with a message naming the file and lines."""
import re

def code_only(sql):
    """sql with comments and quoted text blanked out (newlines kept, so line numbers still match)."""
    out, i, n = [], 0, len(sql)
    blank = lambda s: re.sub(r'[^\n]', ' ', s)
    while i < n:
        c = sql[i]
        if sql.startswith('--', i):
            j = sql.find('\n', i); j = n if j < 0 else j
            out.append(blank(sql[i:j])); i = j
        elif sql.startswith('/*', i):
            j = sql.find('*/', i + 2); j = n if j < 0 else j + 2
            out.append(blank(sql[i:j])); i = j
        elif c == "'":
            j = i + 1
            while j < n:
                if sql[j] == "'" and j + 1 < n and sql[j + 1] == "'": j += 2
                elif sql[j] == "'": break
                else: j += 1
            out.append(blank(sql[i:j + 1])); i = j + 1
        elif c == '$' and (m := re.match(r'\$([A-Za-z_][A-Za-z0-9_]*)?\$', sql[i:])) and not (i and (sql[i - 1].isalnum() or sql[i - 1] == '_')):
            tag = m.group(0)
            j = sql.find(tag, i + len(tag)); j = n if j < 0 else j + len(tag)
            out.append(blank(sql[i:j])); i = j
        else:
            out.append(c); i += 1
    return ''.join(out)

def returns(sql):
    code = code_only(sql)
    return [code.count('\n', 0, m.start()) + 1 for m in re.finditer(r'\breturn\b', code, re.I)]

def refuse(sql, where):
    lines = returns(sql)
    if lines:
        raise SystemExit(f'{where}: a RETURN on line {", ".join(map(str, lines))} would end the rolled-back block '
                         'without its raise, so what the test wrote would be kept. Use the checks\' own flow instead.')
