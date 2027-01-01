"""Prints one part of a ticket, so a build reads its part and not the whole ticket (working-notes 31).

  python3 tools/part.py <ticket file> <part>        as: python3 tools/part.py ".../issues/126-app-admin.md" 5
  python3 tools/part.py <ticket file>               the ticket's parts, one per line

It prints, in the ticket's own words and order:
  the title, and the Status, Screens and Drawings opened lines from the top of the ticket;
  under Blocked by, the entries that name this part (its own, and a part that waits on it) and the ones that name no part;
  under Parts, the lines before the first part (they hold for every part) and this part;
  under What has to be true, the boxes for every part and this part's boxes.
Then one line per section it did not print, with its line numbers, so a reader opens only the one the work touches.
Nothing is shortened and the ticket is not written. A part is named as the ticket names it: 5, 13a. "7a" where the
ticket has only a Part 7 prints Part 7. A ticket with no parts is refused in one line (exit 2): read it whole.

The ticket's path is always given: tickets live in the vault, and no path to it belongs in this repo, which is public.
"""
import re, sys

PART = r'\d{1,2}[a-z]?'
LIST = PART + r'(?:(?:, and |, | and | or | to )' + PART + r'(?![\w]))*'
IN_PARTS = re.compile(r'(?:### |\*\*|- \*\*|- )?(?:Part )?(' + PART + r')(?=[:. ])')
IN_BOXES = re.compile(r'(?:### |\*\*)?Part (' + PART + r')(?![\w])')
EVERY = re.compile(r'(?:### |\*\*)?Every part\b')
NAMES = re.compile(r'\b[Pp]arts? (' + LIST + r')')
OTHER_TICKET = re.compile(r'(?:\b\d{2,3}[a-z]?|\bticketing \d+)(?:\'s)? $')
TOP = ('Status:', '**Screens:**', '**Drawings opened:**')


def refuse(msg):
    print(msg, file=sys.stderr)
    sys.exit(2)


def number(p):
    return int(re.match(r'\d+', p).group())


def named(text):
    """The parts a line names as this ticket's: 'parts 3, 5 to 9 and 13b' -> {3, 5, 6, ..., 9, 13b}. 'new-look 104 part 4' is another ticket's."""
    out = set()
    for m in NAMES.finditer(text):
        if OTHER_TICKET.search(text[:m.start()]):
            continue
        bits = re.split(r'(, and |, | and | or | to )', m.group(1))
        for i in range(0, len(bits), 2):
            out.add(bits[i])
            if i >= 2 and bits[i - 1] == ' to ':
                out.update(str(n) for n in range(number(bits[i - 2]) + 1, number(bits[i])))
    return out


def names_part(text, part):
    got = named(text)
    return part in got or re.sub(r'[a-z]$', '', part) in got or any(re.sub(r'[a-z]$', '', g) == part for g in got)


class Ticket:
    def __init__(self, path):
        try:
            self.L = open(path, encoding='utf-8').read().split('\n')
        except OSError as e:
            refuse(f'{path}: cannot be read ({e.strerror})')
        L = self.L
        at = [i for i, l in enumerate(L) if l.startswith('## ')]
        self.sections = [(L[i][3:].strip(), i, at[n + 1] if n + 1 < len(at) else len(L)) for n, i in enumerate(at)]
        self.head_end = at[0] if at else len(L)
        self.build, self.build_all = self.split('Parts', IN_PARTS, strict=True)
        self.boxes, self.boxes_all = self.split('What has to be true', IN_BOXES)
        self.parts = list(self.build) + [p for p in self.boxes if p not in self.build]

    def section(self, name):
        return next(((a, b) for h, a, b in self.sections if h.startswith(name)), None)

    def split(self, name, pat, strict=False):
        """{part: [first line, line after its last]} and the section's lines that belong to no one part."""
        s = self.section(name)
        parts, common, cur = {}, [], None
        for i in range(s[0] + 1, s[1]) if s else []:
            l = self.L[i]
            m = pat.match(l)
            if m and strict and not (l.startswith(('**Part ', '### Part ', 'Part ')) or re.match(r'- \*\*' + PART + r'\. ', l)):
                m = None
            if m and m.group(1) not in parts:
                cur = m.group(1)
                parts[cur] = [i, i + 1]
            elif EVERY.match(l) or (cur and re.match(r'\*\*[A-Z]', l) and not l.startswith('**Part ')):
                cur = None
                common.append(i)
            elif cur:
                parts[cur][1] = i + 1
            else:
                common.append(i)
        return parts, common

    def find(self, part):
        if part in self.parts:
            return part
        whole = re.sub(r'[a-z]$', '', part)
        return whole if whole != part and whole in self.parts else None


def show(t, part):
    L, out, seen = t.L, [], set()

    def put(idx):
        idx = [i for i in idx if i not in seen]
        while idx and not L[idx[-1]].strip():
            idx.pop()
        while idx and not L[idx[0]].strip():
            idx.pop(0)
        if not idx:
            return
        if out:
            out.append('')
        out.extend(L[i] for i in idx)
        seen.update(idx)

    out.append(L[0])
    seen.add(0)
    i = 1
    while i < t.head_end:                                    # a top line, and the list under it
        if L[i].startswith(TOP):
            j = i + 1
            while j < t.head_end and (L[j].startswith(('- ', '  ')) and L[j].strip()):
                j += 1
            put(range(i, j))
            i = j
        else:
            i += 1
    start = next((i for i in range(t.head_end) if L[i].startswith('**Blocked by:**')), None)
    if start is not None:
        end = next((i for i in range(start + 1, t.head_end) if re.match(r'\*\*[A-Z]', L[i])), t.head_end)
        keep, on = [start], True
        for i in range(start + 1, end):
            l = L[i]
            if l.startswith('- ') or not l.startswith(' '):  # an entry; the lines indented under it go with it
                on = not l.strip() or names_part(l, part) or not named(l)
            elif names_part(l, part):
                on = True
            if on:
                keep.append(i)
        put(keep)
    s = t.section('Parts')
    if s:
        put([s[0]] + t.build_all + (list(range(*t.build[part])) if part in t.build else []))
    s = t.section('What has to be true')
    if s:
        put([s[0]] + t.boxes_all + (list(range(*t.boxes[part])) if part in t.boxes else []))
    left = []
    rest = [i for i in range(1, t.head_end) if i not in seen and L[i].strip()]
    if rest:
        left.append(f'- Above the first heading: lines {rest[0] + 1} to {rest[-1] + 1}, {len(rest)} not printed')
    for h, a, b in t.sections:
        rest = [i for i in range(a + 1, b) if i not in seen and L[i].strip()]
        if rest:
            left.append(f'- {h}: lines {rest[0] + 1} to {rest[-1] + 1}, {len(rest)} not printed')
    if left:
        out += ['', '## Not printed', 'Open a section by its lines only when the work touches it.'] + left
    return '\n'.join(out) + '\n'


def main(argv):
    if len(argv) not in (1, 2) or argv[0].startswith('-'):
        refuse('usage: python3 tools/part.py <ticket file> [<part>]')
    t = Ticket(argv[0])
    if not t.parts:
        refuse(f'{argv[0]}: not cut into parts (no part under "## Parts" or "## What has to be true"); read it whole')
    if len(argv) == 1:
        print('\n'.join(t.parts))
        return
    part = t.find(argv[1].lower())
    if not part:
        refuse(f'{argv[0]}: no part {argv[1]}. Its parts: {", ".join(t.parts)}')
    sys.stdout.write(show(t, part))


if __name__ == '__main__':
    main(sys.argv[1:])
