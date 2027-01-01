"""The index at the top of supabase/app.md: one line per table, saying which heading and entry describe it, so a reader
opens only the tables a ticket names (working-notes 34). No browser, no network, no database.

  python3 tools/app_md_index_check.py            fails if the index is not what the files give today
  python3 tools/app_md_index_check.py --write    makes it again; nothing else in the file changes

The tables are the ones the migration files leave: made, and not dropped or renamed away since. A table's place is the entry of app.md that says
most about it: an entry is a line starting `- ` at the left edge with the lines under it, or a heading's own lines. An
entry that starts with the table's name wins; then one with a line or a clause that starts with it and says what it
is; then, for a name no sentence uses as a word, the one that names it most often. A table no entry does that for is
listed last, as not described: a word like `activity` in backticks may be a column. Ends 'errors: []'."""
import glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOC = os.path.join(ROOT, 'supabase', 'app.md')
START, END = '<!-- index: made by tools/app_md_index_check.py --write -->', '<!-- index ends -->'
HOW = ('## Index of tables\n'
       'One line per table: the heading it is under, then the start of its entry, as the file has it. Find the entry '
       'with `grep -nF` on that start and read to the next line that starts `- ` or `## `; don\'t read the file '
       'whole. A table in the `private` schema is written `private.<name>`.\n')


def tables():
    """The tables the migration files leave: made, and not dropped or renamed away by a later file."""
    out = set()
    full = lambda schema, name: name if schema in (None, 'public') else schema + '.' + name
    name = r'(?:"?([a-z_0-9]+)"?\.)?"?([a-z_0-9]+)"?'
    for f in sorted(glob.glob(os.path.join(ROOT, 'supabase', 'migrations', '*.sql'))):
        sql = re.sub(r'--[^\n]*', '', open(f, encoding='utf-8').read())
        for m in re.finditer(r'\b(create\s+(?:unlogged\s+)?table|drop\s+table|alter\s+table)\s+(?:if\s+(?:not\s+)?exists\s+)?(?:only\s+)?(' + name + r'(?:\s*,\s*' + name + r')*)(?:\s+rename\s+to\s+"?([a-z_0-9]+)"?)?', sql, re.I):
            verb, to = ' '.join(m.group(1).lower().split()), m.group(7)
            each = [full(x.group(1), x.group(2)) for x in re.finditer(name, m.group(2))]
            if verb.startswith('create'):
                out.add(each[0])
            elif verb == 'drop table':
                out.difference_update(each)
            elif to:
                out.discard(each[0])
                out.add(full(each[0].split('.')[0] if '.' in each[0] else None, to))
        # a rename made in a loop: for x in … (values ('old', 'new'), …) v(o, n) … 'alter table public.%I rename to %I'
        if "alter table public.%I rename to %I" in sql:
            for block in re.findall(r"\(values (.*?)\) v\(o, n\)", sql, re.S):
                for old, new in re.findall(r"\('([a-z_0-9]+)', '([a-z_0-9]+)'\)", block):
                    if old in out:
                        out.discard(old)
                        out.add(new)
    return sorted(out)


def body(text):
    """app.md without its index."""
    if START in text and END in text:
        a, b = text.index(START), text.index(END) + len(END)
        return text[:a] + text[b:].lstrip('\n')
    return text


def entries(text):
    """[[heading, the entry's first line or None, its text]]"""
    out, head, cur = [], None, None
    for l in text.split('\n'):
        if l.startswith('#'):
            head = l.lstrip('# ').strip()
            cur = [head, None, '']
            out.append(cur)
        elif l.startswith('- '):
            cur = [head, l, l + '\n']
            out.append(cur)
        elif cur:
            cur[2] += l + '\n'
    return out


def start(line, text):
    """The shortest start of an entry's first line, cut at a space, that no other line of the file starts with."""
    lines = text.split('\n')
    for n in range(24, len(line) + 1):
        if n < len(line) and line[n] != ' ':
            continue
        if sum(l.startswith(line[:n]) for l in lines) == 1:
            return line[:n]
    return line


def place(table, ents):
    """(heading, first line) of the entry that describes the table, or None: one that only names it in passing doesn't count."""
    bare = table.split('.')[-1]
    names = [table] if '.' in table else [table, 'public.' + table]
    alt = '(?:' + '|'.join(map(re.escape, names)) + ')'
    plain = '.' in table or '_' in table                    # a name no sentence uses as a word
    best, score = None, 0
    for head, first, text in ents:
        s = 1000 if first and re.match(r'- (?:\*\*)?`?' + alt + r'`?[: ,(+]', first) else 0
        # a line or a clause that starts with the name and says what it is: "- name: …", "; name (…)", ", name adds …"
        s += 500 * len(re.findall(r'(?:^\s*- (?:\*\*)?|[.;,+] |^\s*)`?' + alt + r'`?(?::| \(| (?:adds|holds|keeps|is|has|records|lists|stores)\b)', text, re.M))
        if plain:
            s += 3 * len(re.findall(r'`' + alt + r'`', text)) + len(re.findall(r'`' + alt + r'\.[a-z_]+`', text))
            s += 2 * len(re.findall(r'(?<![\w.`])' + alt + r'(?![\w(`.])', text))
        if '.' in table:
            s += len(re.findall(r'`' + re.escape(bare) + r'`', text))
        if s > score:
            best, score = (head, first), s
    return best


def index(text):
    b = body(text)
    ents = entries(b)
    lines, missing = [], []
    for t in tables():
        p = place(t, ents)
        if p:
            lines.append(f'- `{t}`: {p[0]}' + (f' › {start(p[1], b)}' if p[1] else ''))
        else:
            missing.append(f'`{t}`')
    out = START + '\n' + HOW + '\n'.join(lines) + '\n'
    if missing:
        out += '- Made by a migration and not described below: ' + ', '.join(missing) + '.\n'
    return out + END


def with_index(text):
    b = body(text)
    top, rest = b.split('\n', 1) if b.startswith('>') else ('', b)
    return (top + '\n\n' if top else '') + index(text) + '\n\n' + rest.lstrip('\n')


if __name__ == '__main__':
    text = open(DOC, encoding='utf-8').read()
    errors = []
    if (text.count(START), text.count(END)) not in ((0, 0), (1, 1)):
        print('FAIL supabase/app.md has %d index start lines and %d end lines; there is one of each, or none. Take the broken index out by hand, then --write' % (text.count(START), text.count(END)))
        print('errors: [1]')
        sys.exit(1)
    if '--write' in sys.argv:
        new = with_index(text)
        if body(new) != body(text):
            errors.append('writing the index would change the rest of the file; nothing written')
        else:
            open(DOC, 'w', encoding='utf-8').write(new)
            text = new
    if START not in text or END not in text:
        errors.append('supabase/app.md has no index: python3 tools/app_md_index_check.py --write')
    elif text != with_index(text):
        errors.append('the index in supabase/app.md is not what the files give today (a new table, or an entry whose first words changed): python3 tools/app_md_index_check.py --write')
    for e in errors:
        print('FAIL', e)
    print('errors: ' + ('[]' if not errors else '[%d]' % len(errors)))
    sys.exit(1 if errors else 0)
