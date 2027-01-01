"""The index at the top of supabase/app.md: one line per table, saying which heading and entry describe it, so a reader
opens only the tables a ticket names (working-notes 34). No browser, no network, no database.

  python3 tools/app_md_index_check.py            fails if the index is not what the files give today
  python3 tools/app_md_index_check.py --write    makes it again; nothing else in the file changes

The tables are the ones the migration files leave: made, and not dropped or renamed away since. A table's place is the entry of app.md that says
most about it: an entry is a line starting `- ` at the left edge with the lines under it, or a heading's own lines. An
entry that starts with the table's name wins; then one with a line under it that does; then the one that names it most
often. A table no entry names is listed last, as not described. Ends 'errors: []'."""
import glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOC = os.path.join(ROOT, 'supabase', 'app.md')
START, END = '<!-- index: made by tools/app_md_index_check.py --write -->', '<!-- index ends -->'
HOW = ('## Index of tables\n'
       'One line per table: the heading it is under, then the first words of its entry. Find an entry with '
       '`grep -n` on those words and read to the next line that starts `- ` or `## `; don\'t read the file whole. '
       'A table in the `private` schema is written `private.<name>`.\n')


def tables():
    """The tables the migration files leave: made, and not dropped or renamed away by a later file."""
    out = set()
    full = lambda schema, name: name if schema in (None, 'public') else schema + '.' + name
    for f in sorted(glob.glob(os.path.join(ROOT, 'supabase', 'migrations', '*.sql'))):
        sql = re.sub(r'--[^\n]*', '', open(f, encoding='utf-8').read())
        for m in re.finditer(r'\b(create table|drop table|alter table)\s+(?:if (?:not )?exists\s+)?(?:only\s+)?(?:(public|private)\.)?([a-z_0-9]+)(?:\s+rename to\s+([a-z_0-9]+))?', sql, re.I):
            verb, schema, name, to = m.group(1).lower(), m.group(2), m.group(3), m.group(4)
            if verb == 'create table' and schema:
                out.add(full(schema, name))
            elif verb == 'drop table' or to:
                out.discard(full(schema, name))
                if to:
                    out.add(full(schema, to))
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
    """[(heading, first words or None, text)]"""
    out, head, cur = [], None, None
    for l in text.split('\n'):
        if l.startswith('#'):
            head = l.lstrip('# ').strip()
            cur = [head, None, '']
            out.append(cur)
        elif l.startswith('- '):
            words = re.sub(r'[*`]', '', l[2:])
            words = re.split(r'(?<=[a-z)])[:.] | \(', words)[0][:60].strip()
            cur = [head, words, l + '\n']
            out.append(cur)
        elif cur:
            cur[2] += l + '\n'
    return out


def place(table, ents):
    bare = table.split('.')[-1]
    names = [table] if '.' in table else [table, 'public.' + table]
    alt = '(?:' + '|'.join(map(re.escape, names)) + ')'
    plain = '.' in table or '_' in table                    # a name no sentence uses as a word
    best, score = None, 0
    for head, words, text in ents:
        first = text.split('\n')[0]
        s = 1000 if re.match(r'- (?:\*\*)?`?' + alt + r'`?[: ,(+]', first) else 0
        s += 500 * len(re.findall(r'(?:^\s*- (?:\*\*)?|[.;] )`?' + alt + r'`?(?::| \()', text, re.M))
        s += 3 * len(re.findall(r'`' + alt + r'(?:\.[a-z_]+)?`', text))
        if plain:
            s += 2 * len(re.findall(r'(?<![\w.`])' + alt + r'(?![\w(`])', text))
        if '.' in table:
            s += len(re.findall(r'`' + re.escape(bare) + r'`', text))
        if s > score:
            best, score = (head, words), s
    return best


def index(text):
    ents = entries(body(text))
    lines, missing = [], []
    for t in tables():
        p = place(t, ents)
        if p:
            lines.append(f'- `{t}`: {p[0]}' + (f', "{p[1]}"' if p[1] else ''))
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
