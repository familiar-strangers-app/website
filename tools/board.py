"""Reads the status board and posts to it, from any session (working-notes 23).

  python3 tools/board.py <board file> since --state <file> [--width <n> | --full]
      every entry added or edited since the last run with this state file, then rewrites the state file. A first run
      (no state file, or one that isn't this tool's) prints only how many entries it recorded.
  python3 tools/board.py <board file> read --section <name> --head <n> [--width <n> | --full]
      the first n entries of one section: its exact name, or a start of it that fits one heading only.
  python3 tools/board.py <board file> post --section <name>  < text
      puts the text on standard input directly under that heading, as its first entry. The name is exact here. The
      text starts with `- ` and its other lines are indented.
  python3 tools/board.py <board file> replace --section <name> --post <words>  < text
      the text takes the place of your own post: the one post in the section whose heading (its bold start, or its first
      line) has those words, as "new-look 104 part 1". None or several is refused; add words from the heading, such as
      its date. A post recording a "Tim's yes" or a "Tim's decision" is never replaced. A post with a STAGING IS HELD or
      STAGING IS FREE line is replaced only by a text that has one too; when that line changes, the post moves to the top
      of the section, or a newer line above it would be read instead. Otherwise it stays where it is.
`post` and `replace` refuse a text over LIMIT characters.

The board is a markdown file: a section is a `## ` heading, an entry is a `- ` line at the left edge and the indented
lines under it. Its path is always given; there is no default, and none belongs in this repo, which is public. The state
file holds one sha256 per entry and none of the board's words, and is refused inside the repo.
Entries print as `[section] text`, cut to 300 characters. Exits 2, with one line on stderr, when it did nothing.
"""
import argparse, collections, hashlib, os, re, sys, tempfile

from deploy_functions import Failed, replace_file, write_record      # importing it runs nothing

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WIDTH = 300
LIMIT = 1200
TIMS = re.compile(r"\*\*(?:[^*]*[:.] )?Tim['’]s (?:yes|decisions?|answers?)\b", re.I)      # a record, not a mention
STAGING = re.compile(r'STAGING IS (?:FREE|HELD(?: by [^.*;(\n]+)?)')
FENCE = re.compile(r' {0,3}(`{3,}(?=[^`]*$)|~{3,})')
HASHES = re.compile(r'(?:[0-9a-f]{64}\n)*')


class Refused(Exception):
    """A plain one-line reason to stop."""


def code_lines(lines):
    """The numbers of the lines in fenced code blocks, where a heading doesn't count. A fence indented under an entry is
    left out: the entry, and the fence with it, ends at the next line at the left edge, closed or not."""
    out, fence, in_entry = set(), None, False
    for i, ln in enumerate(lines):
        ln = ln.rstrip('\r\n')
        if fence:
            out.add(i)
            mark = ln.strip()
            if len(mark) >= len(fence) and not mark.strip(fence[0]) and re.match(r' {0,3}\S', ln):
                fence = None
            continue
        m = FENCE.match(ln)
        if m and not (in_entry and ln[0] == ' '):
            fence, in_entry = m[1], False
            out.add(i)
        elif ln[:1].strip():
            in_entry = ln.startswith('- ')
    return out


def places(text):
    """(the headings' names, [(number of the entry's heading or None, the entry's text, its first line's number)]), in
    the board's order. A `- ` line in a code block still counts as an entry, so nothing added goes unsaid."""
    lines = [ln[:-1] if ln.endswith('\r') else ln for ln in text.split('\n')]
    code, names, entries, entry = code_lines(lines), [], [], None
    for i, ln in enumerate(lines):
        if ln.startswith('## ') and i not in code:
            names.append(ln[3:].strip())
            entry = None
        elif ln.startswith('- '):
            entry = [ln]
            entries.append((len(names) - 1 if names else None, entry, i))
        elif entry and (not ln.strip() or ln[0] in ' \t'):
            entry.append(ln)
        else:
            entry = None
    for _, e, _ in entries:
        while not e[-1].strip():
            e.pop()
    return names, [(at, '\n'.join(e), i) for at, e, i in entries]


def parse(text):
    """places, without the line numbers"""
    names, entries = places(text)
    return names, [(at, e) for at, e, _ in entries]


def read_board(path):
    if not os.path.isfile(path):
        raise Refused(f'{path} is not a file')
    with open(path, encoding='utf-8', newline='') as f:
        return parse(f.read())


def count(n):
    return f'{n} entry' if n == 1 else f'{n} entries'


def show(entries, o):
    """entries: [(section name, text)]"""
    for name, text in entries:
        text = ' '.join(text.splitlines())
        if not o.full and len(text) > o.width:
            text = text[:o.width] + '…'
        print(f'[{name}] {text}')
    print(count(len(entries)), 'printed')


def state_path(path, board):
    """The state file's real path, or Refused: in the repo, the board itself, a folder, or in a folder that isn't there."""
    path = os.path.realpath(path)
    up = path
    while up != os.path.dirname(up):          # by the folder itself, not its spelling: the Mac's disk ignores case
        up = os.path.dirname(up)
        if os.path.exists(up) and os.path.samefile(up, ROOT):
            raise Refused('refused: the state file must be outside the repo')
    if not os.path.isdir(os.path.dirname(path)):
        raise Refused(f'no such folder for the state file: {os.path.dirname(path)}')
    if os.path.isdir(path):
        raise Refused(f'refused: the state file is a folder: {path}')
    if os.path.exists(path) and os.path.samefile(path, board):
        raise Refused('refused: the state file is the board itself')
    return path


def read_state(path):
    """How many times each hash is in the file; None when it isn't this tool's."""
    try:
        with open(path, encoding='ascii', newline='') as f:
            text = f.read()
    except UnicodeError:
        return None
    return collections.Counter(text.split()) if HASHES.fullmatch(text) else None


def write_state(path, hashes):
    fd, tmp = tempfile.mkstemp(prefix='.' + os.path.basename(path) + '.', suffix='.tmp', dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, 'w', encoding='ascii', newline='') as f:
            f.write(''.join(h + '\n' for h in hashes))
        os.replace(tmp, path)
    except BaseException:
        os.remove(tmp)
        raise


def since(o):
    names, entries = read_board(o.board)
    path = state_path(o.state, o.board)
    entries = [('no section' if at is None else names[at], text) for at, text in entries]
    hashes = [hashlib.sha256(f'{name}\n{text}'.encode('utf-8')).hexdigest() for name, text in entries]
    there = os.path.exists(path)
    seen = read_state(path) if there else None
    if seen is None:
        write_state(path, hashes)
        print('first look' + (' (the state file could not be read as this tool\'s)' if there else '')
              + f': {count(len(entries))} recorded')
        return
    new = []
    for entry, h in zip(entries, hashes):     # counted, so a second copy of an entry is new too
        if seen[h]:
            seen[h] -= 1
        else:
            new.append(entry)
    show(new, o)
    sys.stdout.flush()                        # printed first: what couldn't be printed isn't recorded as seen
    write_state(path, hashes)


def read(o):
    names, entries = read_board(o.board)
    at = ([i for i, n in enumerate(names) if n == o.section]
          or [i for i, n in enumerate(names) if n.startswith(o.section)])
    if len(at) != 1:
        raise Refused(f'{"more than one" if at else "no"} section fits {o.section!r}; the headings are: {", ".join(names)}')
    show([(names[i], text) for i, text in entries if i == at[0]][:o.head], o)


def not_headings(lines):
    """For write_record, whose lines also end at characters such as U+2028: the numbers of the lines in a code block or
    that don't start a line of the file."""
    return code_lines(lines) | {i for i in range(1, len(lines)) if not lines[i - 1].endswith('\n')}


def new_text(o):
    """The post on standard input, or Refused."""
    if not os.path.isfile(o.board):
        raise Refused(f'{o.board} is not a file')
    try:
        text = sys.stdin.buffer.read().decode('utf-8')
    except UnicodeError:
        raise Refused('refused: the text is not UTF-8')
    lines = text.replace('\r\n', '\n').replace('\r', '\n').rstrip('\n').split('\n')
    if lines == ['']:
        raise Refused('refused: no text on standard input')
    if not lines[0].startswith('- '):
        raise Refused('refused: the text must start with "- "')
    if not all(ln[:1] in (' ', '\t') for ln in lines[1:]):
        raise Refused('refused: every line after the first must be indented')
    text = '\n'.join(lines)
    if len(text) > LIMIT:
        raise Refused(f'refused: the post is {len(text)} characters and the most is {LIMIT}; put the detail in the '
                      'ticket, the changelog or a file, and point to it')
    return text


def post(o):
    text = new_text(o)
    try:
        write_record(os.path.realpath(o.board), text, '## ' + o.section, once=True, skip=not_headings)
    except Failed as e:
        raise Refused(str(e))
    print(f'[{o.section}] ' + ' '.join(text.splitlines())[:80])


def heading(entry):
    """What a post is found by: its bold start, or its first line when it doesn't start in bold."""
    first = entry.split('\n', 1)[0]
    m = re.match(r'- \*\*(.+?)\*\*', first)
    return m[1] if m else first[2:]


def replace(o):
    new = new_text(o)
    if not o.post.strip():
        raise Refused('refused: --post needs words from the post\'s heading')
    with open(o.board, encoding='utf-8', newline='') as f:
        text = f.read()
    names, entries = places(text)
    if names.count(o.section) != 1:
        raise Refused(f'refused: `## {o.section}` is there {names.count(o.section)} times, not once; nothing written')
    words = re.compile(r'(?<!\w)' + re.escape(o.post.strip()) + r'(?!\w)', re.I)
    fits = [(e, i) for at, e, i in entries if at == names.index(o.section) and words.search(heading(e))]
    own = [(e, i) for e, i in fits if not TIMS.search(e)]
    if len(own) != 1:
        kept = f'; {count(len(fits) - len(own))} with a yes or a decision of Tim\'s left alone' if len(fits) > len(own) else ''
        raise Refused(f'refused: {len(own)} posts in {o.section} have {o.post.strip()!r} in their heading, not one{kept}'
                      + ''.join(f' | {heading(e)[:70]}' for e, _ in own))
    old, first = own[0]
    was, now = set(STAGING.findall(old)), set(STAGING.findall(new))
    if was and not now:
        raise Refused(f'refused: that post says "{sorted(was)[0]}"; the new text must say who holds staging, or that it is free')
    lines = text.split('\n')
    end = '\r' if lines[first].endswith('\r') else ''
    after = first + old.count('\n') + 1
    last = after == len(lines)                # the board ends with this post and no newline
    fresh = [ln + end for ln in new.split('\n')]
    if was == now:
        if last:
            fresh[-1] = new.split('\n')[-1]
        lines[first:after] = fresh
    else:
        code = code_lines(lines)
        top = next(i for i, ln in enumerate(lines) if i not in code and ln.startswith('## ') and ln[3:].strip() == o.section) + 1
        lines[first:after] = [''] if last else []
        lines[top:top] = fresh
    replace_file(os.path.realpath(o.board), '\n'.join(lines))
    print(f'[{o.section}] replaced{"" if was == now else ", now first"}: ' + ' '.join(new.splitlines())[:80])


def number(text):
    n = int(text)
    if n < 1:
        raise ValueError
    return n


def arguments(argv):
    p = argparse.ArgumentParser(prog='board.py', allow_abbrev=False, description='Reads the status board and posts to it.')
    p.add_argument('board', metavar='<board file>')
    commands = p.add_subparsers(dest='command', required=True, metavar='since|read|post|replace')
    a = commands.add_parser('since', allow_abbrev=False)
    a.add_argument('--state', required=True, metavar='<file>')
    a.set_defaults(run=since)
    b = commands.add_parser('read', allow_abbrev=False)
    b.add_argument('--section', required=True, metavar='<name>')
    b.add_argument('--head', required=True, type=number, metavar='<n>')
    b.set_defaults(run=read)
    c = commands.add_parser('post', allow_abbrev=False)
    c.add_argument('--section', required=True, metavar='<name>')
    c.set_defaults(run=post)
    d = commands.add_parser('replace', allow_abbrev=False)
    d.add_argument('--section', required=True, metavar='<name>')
    d.add_argument('--post', required=True, metavar='<words>')
    d.set_defaults(run=replace)
    for c in (a, b):
        c.add_argument('--width', type=number, default=WIDTH, metavar='<n>')
        c.add_argument('--full', action='store_true')
    return p.parse_args(argv)


def main(argv):
    o = arguments(argv)
    sys.stdout.reconfigure(encoding='utf-8')
    try:
        o.run(o)
        sys.stdout.flush()
        return 0
    except Refused as e:
        print(e, file=sys.stderr)
    except BrokenPipeError:
        os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())   # or Python complains as it closes
        return 1
    except (OSError, UnicodeError) as e:
        print(f'could not read or write a file: {e}', file=sys.stderr)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
