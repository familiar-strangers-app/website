"""tools/board.py, on a made-up board in a temporary folder: no vault, no browser, no network. Everything goes through the
command line, run from another folder. Usage, from anywhere: python3 tools/board_tool_check.py
  1. since: a first run only counts; the next prints what was added or edited between the two and nothing else, indented
     lines kept inside their entry; the state file holds hashes only; the states it can't use, and the paths it refuses
  2. read: the first entries of a section, by its exact name or a start of it; none or several, and a heading in a fence
  3. post: byte for byte under its heading, whatever the line endings; every refusal leaves the board as it was
  4. replace: one post, found by words in its heading; a yes or a decision of Tim's, and a staging line, are never replaced
Ends 'errors: []'."""
import os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(ROOT, 'tools', 'board.py')
errors = []

def want(cond, what):
    if not cond: errors.append(what)

BOARD = '''# Garden board

Standing words, not an entry.

## Messages
- **Tulips**: planted by the fence, café side.
  - red ones first
  - then yellow

  A paragraph still under tulips.
- Beans need string.

## Kitchen (soup owner)
A standing line.
- Leek soup on Monday.
- Same line twice.

## Kites
- Long tail: ''' + 'z' * 400 + '''

## Shed
```
## Fake heading
- a fenced line
```
- Rake is broken.
'''

def put(path, text):
    with open(path, 'wb') as f: f.write(text.encode('utf-8'))

def get(path):
    with open(path, 'rb') as f: return f.read()

with tempfile.TemporaryDirectory() as T:
    T = os.path.realpath(T)
    board, state, away = os.path.join(T, 'Board.md'), os.path.join(T, 'seen.txt'), os.path.join(T, 'away')
    os.mkdir(away)

    def run(*args, stdin=''):
        """(exit code, stdout, stderr) of the tool, run from a folder that is neither the repo nor the board's."""
        data = stdin if isinstance(stdin, bytes) else stdin.encode('utf-8')
        r = subprocess.run([sys.executable, TOOL, *args], input=data, cwd=away, capture_output=True, timeout=60)
        return r.returncode, r.stdout.decode('utf-8'), r.stderr.decode('utf-8')

    def refused(r, what, *words):
        code, out, err = r
        want(code == 2 and out == '' and len(err.strip().splitlines()) == 1 and all(w in err for w in words),
             f'{what}: not refused in one line with exit 2: {r}')

    # ---------- 1. since ----------
    put(board, BOARD)
    code, out, err = run(board, 'since', '--state', state)
    want(code == 0 and err == '' and len(out.splitlines()) == 1 and 'first look' in out and '7 entries' in out,
         f'a first run prints only the count: {(code, out, err)}')
    held = get(state).decode()
    want(re.fullmatch(r'([0-9a-f]{64}\n){7}', held), f'the state file is one sha256 per entry and nothing else: {held!r}')
    code, out, err = run(board, 'since', '--state', state)
    want((code, out, err) == (0, '0 entries printed\n', ''), f'nothing changed, nothing printed: {(code, out, err)}')

    # one added, one edited in an indented line, one more copy of an entry that was already there
    now = BOARD.replace('## Kitchen (soup owner)\n', '## Kitchen (soup owner)\n- Bread is new.\n  with seeds\n')
    now = now.replace('under tulips.', 'under the tulips.').replace('- Same line twice.\n', '- Same line twice.\n' * 2)
    put(board, now)
    code, out, err = run(board, 'since', '--state', state)
    want(code == 0 and out.splitlines() == [
        '[Messages] - **Tulips**: planted by the fence, café side.   - red ones first   - then yellow    A paragraph still under the tulips.',
        '[Kitchen (soup owner)] - Bread is new.   with seeds',
        '[Kitchen (soup owner)] - Same line twice.',
        '3 entries printed'], f'the added, the edited and the second copy, and nothing else: {(code, out, err)}')
    want(run(board, 'since', '--state', state)[1] == '0 entries printed\n', 'the state file was rewritten')
    put(board, now.replace('\n', '\r\n'))
    want(run(board, 'since', '--state', state)[1] == '0 entries printed\n', 'other line endings are not an edit')
    # an edit after a line separator some editors paste is still an edit of that entry
    put(board, now.replace('Beans need', 'Beans\u2028need'))
    run(board, 'since', '--state', state)
    put(board, now.replace('Beans need', 'Beans\u2028want'))
    want(run(board, 'since', '--state', state)[1] == '[Messages] - Beans want string.\n1 entry printed\n', 'an edit after U+2028 shows')
    # an entry with no heading above it, and one inside a fence, are entries too: nothing added goes unsaid
    put(board, '- Loose one.\n' + now.replace('- a fenced line\n', '- a fenced line\n- another\n').replace('Beans need', 'Beans\u2028want'))
    want(run(board, 'since', '--state', state)[1].splitlines() == ['[no section] - Loose one.', '[Shed] - another', '2 entries printed'],
         'an entry above every heading and one in a fence are printed')
    # a board with no entry, then its first one
    put(board, '# Empty\n\n## Messages\n')
    os.remove(state)
    want('0 entries' in run(board, 'since', '--state', state)[1] and get(state) == b'', 'an empty board is recorded')
    put(board, '# Empty\n\n## Messages\n- First.\n')
    want(run(board, 'since', '--state', state)[1] == '[Messages] - First.\n1 entry printed\n', 'the first entry ever is printed')

    # the cut
    put(board, BOARD); os.remove(state); run(board, 'since', '--state', state)
    put(board, BOARD.replace('zzz\n', 'zzy\n'))
    want(run(board, 'since', '--state', state)[1].splitlines()[0] == '[Kites] - Long tail: ' + 'z' * 287 + '…', 'cut to 300 characters')
    put(board, BOARD)
    want(run(board, 'since', '--state', state, '--width', '9')[1].splitlines()[0] == '[Kites] - Long ta…', '--width')
    put(board, BOARD.replace('zzz\n', 'zzy\n'))
    want(run(board, 'since', '--state', state, '--full')[1].splitlines()[0] == '[Kites] - Long tail: ' + 'z' * 399 + 'y', '--full')

    # a reader that goes away before the end: not recorded as seen
    put(board, BOARD); os.remove(state); run(board, 'since', '--state', state)
    put(board, BOARD.replace('- Beans', '- Unread.\n- Beans'))
    before, (r_end, w_end) = get(state), os.pipe()
    os.close(r_end)
    r = subprocess.run([sys.executable, TOOL, board, 'since', '--state', state], stdout=w_end, stderr=subprocess.PIPE, cwd=away)
    os.close(w_end)
    want(r.returncode != 0 and r.stderr == b'' and get(state) == before, f'a closed pipe leaves the state as it was: {r}')

    # states it can't read, or won't use
    for bad in (b'not hashes\n', b'\xff\xfe', b'abc123\n', b'a' * 64):
        put(state, ''); open(state, 'wb').write(bad)
        code, out, err = run(board, 'since', '--state', state)
        want(code == 0 and len(out.splitlines()) == 1 and 'first look' in out and 'could not be read' in out and '8 entries' in out,
             f'{bad[:12]!r} is a first run, and says so: {(code, out, err)}')
        want(re.fullmatch(rb'([0-9a-f]{64}\n){8}', get(state)), f'{bad[:12]!r}: rewritten')
    held = get(board)
    refused(run(board, 'since', '--state', board), 'the board as its own state file')
    want(get(board) == held, 'the board is not written over')
    refused(run(board, 'since', '--state', os.path.join(T, 'nowhere', 's.txt')), 'the state file\'s folder missing')
    want(not os.path.exists(os.path.join(T, 'nowhere')), 'no folder made')
    refused(run(board, 'since', '--state', away), 'a folder as the state file')
    link = os.path.join(T, 'link'); os.symlink(ROOT, link)
    for p in (os.path.join(ROOT, 'zz_board_state.txt'), os.path.join(ROOT, 'tools', 'zz_board_state.txt'), os.path.join(link, 'zz_board_state.txt')):
        refused(run(board, 'since', '--state', p), 'a state file inside the repo', 'repo')
        want(not os.path.exists(p), f'{p}: nothing written')
    code, out, err = run(board, 'since')
    want(code == 2 and out == '' and '--state' in err, f'--state missing: {(code, out, err)}')
    want(not [f for f in os.listdir(T) if f.endswith('.tmp')], f'no temporary file left: {os.listdir(T)}')

    # the board's path
    for args in ((), ('since', '--state', state), (board,)):
        code, out, err = run(*args)
        want(code == 2 and out == '' and 'usage' in err, f'{args}: usage on stderr, exit 2: {(code, out, err)}')
    for p in (os.path.join(T, 'none.md'), away):
        refused(run(p, 'since', '--state', state), 'a board that is not a file', p)

    # ---------- 2. read ----------
    put(board, BOARD)
    tulips = '[Messages] - **Tulips**: planted by the fence, café side.   - red ones first   - then yellow    A paragraph still under tulips.'
    for args, lines in ((('Messages', '1'), [tulips, '1 entry printed']),
                        (('Messages', '9'), [tulips, '[Messages] - Beans need string.', '2 entries printed']),
                        (('Kitchen (soup owner)', '1'), ['[Kitchen (soup owner)] - Leek soup on Monday.', '1 entry printed']),
                        (('Kitchen', '1'), ['[Kitchen (soup owner)] - Leek soup on Monday.', '1 entry printed']),
                        (('Shed', '9'), ['[Shed] - a fenced line', '[Shed] - Rake is broken.', '2 entries printed'])):
        code, out, err = run(board, 'read', '--section', args[0], '--head', args[1])
        want((code, out.splitlines(), err) == (0, lines, ''), f'read {args}: {(code, out, err)}')
    read = lambda *a: run(board, 'read', '--section', *a)
    want(read('Kites', '--head', '1')[1].splitlines()[0] == '[Kites] - Long tail: ' + 'z' * 287 + '…', 'read cuts to 300 characters')
    want(read('Kites', '--head', '1', '--width', '6')[1].splitlines()[0] == '[Kites] - Long…', 'read --width')
    want(read('Kites', '--head', '1', '--full')[1].splitlines()[0] == '[Kites] - Long tail: ' + 'z' * 400, 'read --full')
    refused(read('Ki', '--head', '1'), 'a start of two headings', 'Messages', 'Kitchen (soup owner)', 'Kites', 'Shed')
    refused(read('Cellar', '--head', '1'), 'no such heading', 'Messages', 'Kitchen (soup owner)', 'Kites', 'Shed')
    refused(read('Fake heading', '--head', '1'), 'a heading in a code fence')
    put(board, BOARD + '\n## Kites and more\n- x\n')
    want(read('Kites', '--head', '1', '--width', '6')[1].startswith('[Kites] '), 'the exact name wins over a longer one that starts with it')
    put(board, BOARD + '\n## Kites\n- x\n')
    refused(read('Kites', '--head', '1'), 'a heading that is there twice')
    # what is and isn't a fence: one left open under an entry ends with the entry; inline code opens nothing
    put(board, '## A\n- x\n  ```\n  open\n## B\n```inline``` words\n## C\n~~~~\n```\n~~~\n## No\n~~~~\n## D\n- d\n')
    refused(read('?', '--head', '1'), 'the headings, fences aside', 'A, B, C, D')
    put(board, BOARD)
    for bad in (('--head', '0'), ('--head', 'x'), ()):
        code, out, err = read('Messages', *bad)
        want(code == 2 and out == '' and '--head' in err, f'read {bad}: {(code, out, err)}')
    want(run(os.path.join(T, 'none.md'), 'read', '--section', 'Messages', '--head', '1')[0] == 2, 'read: no such board')

    # ---------- 3. post ----------
    def post(text, section='Messages'):
        return run(board, 'post', '--section', section, stdin=text)
    H, K = b'## Messages\n', b'## Kitchen (soup owner)\n'
    old = BOARD.encode('utf-8')
    put(board, BOARD); os.chmod(board, 0o640)
    r = post('- **Café** news.\n\n\n')
    want(r == (0, '[Messages] - **Café** news.\n', ''), f'post says what it posted, and where: {r}')
    want(get(board) == old.replace(H, H + '- **Café** news.\n'.encode('utf-8')), 'the entry and one newline go in under the heading, and no other byte changes')
    want(os.stat(board).st_mode & 0o777 == 0o640, 'the board keeps its permissions')
    want(run(board, 'read', '--section', 'Messages', '--head', '1')[1].startswith('[Messages] - **Café** news.\n'), 'it reads back as the first entry')
    put(board, BOARD)
    r = post('- One\n  - two\n\tthree ' + 'y' * 90, 'Kitchen (soup owner)')
    want(r == (0, '[Kitchen (soup owner)] - One   - two \tthree ' + 'y' * 59 + '\n', ''), f'post prints the first 80 characters: {r}')
    want(get(board) == old.replace(K, K + b'- One\n  - two\n\tthree ' + b'y' * 90 + b'\n'), 'a text of several lines, above the section\'s standing line')
    crlf = old.replace(b'\n', b'\r\n')
    for text in ('- One\n  two\n', '- One\r\n  two\r\n'):
        open(board, 'wb').write(crlf)
        want(post(text)[0] == 0 and get(board) == crlf.replace(b'## Messages\r\n', b'## Messages\r\n- One\r\n  two\r\n'), f'{text!r} on a board with CRLF')
    odd = b'## Messages\n- a \t\r\nb\r\n\n\n## Z\xe2\x80\xa8no newline'
    open(board, 'wb').write(odd)
    want(post('- x')[0] == 0 and get(board) == odd.replace(H, H + b'- x\n'), 'mixed endings, trailing spaces and the last line stay as they are')
    link = os.path.join(T, 'Linked.md'); os.symlink(board, link); put(board, BOARD)
    want(run(link, 'post', '--section', 'Messages', stdin='- x')[0] == 0 and os.path.islink(link)
         and get(board) == old.replace(H, H + b'- x\n'), 'a link to the board is followed, not replaced')

    fenced = '```\n## Messages\n```\n'
    for name, text, section, start in (
            ('empty', '', 'Messages', BOARD), ('only newlines', '\n\n', 'Messages', BOARD),
            ('no "- " first', 'hello', 'Messages', BOARD), ('a dash and no space', '-x', 'Messages', BOARD),
            ('an indented start', '  - x', 'Messages', BOARD), ('a second entry', '- x\n- y', 'Messages', BOARD),
            ('a lone carriage return', '- x\ry', 'Messages', BOARD), ('a heading inside', '- x\n## Messages', 'Messages', BOARD), ('a blank line inside', '- x\n\n  y', 'Messages', BOARD),
            ('not UTF-8', b'- \xff', 'Messages', BOARD),
            ('no such heading', '- x', 'Cellar', BOARD), ('only the start of a heading', '- x', 'Kitchen', BOARD),
            ('another case', '- x', 'messages', BOARD), ('the heading twice', '- x', 'Messages', BOARD + '\n## Messages\n'),
            ('the heading only in a code fence', '- x', 'Messages', '# B\n' + fenced), ('an empty board', '- x', 'Messages', '')):
        put(board, start)
        refused(post(text, section), f'post, {name}')
        want(get(board) == start.encode('utf-8'), f'post, {name}: the board is untouched')
    put(board, fenced + BOARD)
    want(post('- x')[0] == 0 and get(board) == fenced.encode() + old.replace(H, H + b'- x\n'), 'a heading in a code fence is not counted, nor written under')
    gone = os.path.join(T, 'none.md')
    refused(run(gone, 'post', '--section', 'Messages', stdin='- x'), 'post, no such board', gone)
    want(not os.path.exists(gone), 'post makes no board')
    want(run(board, 'post', stdin='- x')[0] == 2, 'post without --section')
    put(board, BOARD)
    want(post('- ' + 'é' * 1198)[0] == 0, 'post, 1200 characters')
    put(board, BOARD)
    refused(post('- ' + 'é' * 1199), 'post, 1201 characters', '1201', '1200')
    want(get(board) == old, 'post, too long: the board is untouched')

    # ---------- 4. replace ----------
    def swap(text, words, section='Backend'):
        return run(board, 'replace', '--section', section, '--post', words, stdin=text)
    A = '- **2 May, garden 10 part 1: digging.** On it.\n  - more\n'
    B = '- **2 May, garden 10 part 12: STAGING IS HELD by garden 10 part 12.** Going.\n'
    C = '- **Tim’s yes (2 May, garden 10 part one): "Yes".** One action.\n'
    D = '- **1 May, shed 4: MERGED.** Done. **Tim\'s decision (1 May): "Paint it".**\n'
    E = '- **1 May, pond 7: built, waits for Tim\'s yes.** Garden 10 part 1 too.\n'
    F = '- Plain pond 9 post\n'
    HEAD = '# Board\n\n## Messages\n- **garden 10 part 1**: a message.\n\n## Backend\nStanding line.\n'
    TAIL = '\n## Design\n- **pond 7**: a drawing.\n'
    whole = HEAD + A + B + C + D + E + F + TAIL
    def swapped(what, r, *parts):
        want(r[0] == 0 and r[2] == '' and r[1].startswith('[Backend] replaced'), f'replace, {what}: {r}')
        want(get(board).decode('utf-8') == ''.join(parts), f'replace, {what}: {get(board).decode("utf-8")!r}')

    put(board, whole); os.chmod(board, 0o640)
    n = '- **3 May, garden 10 part 1: dug.**\n  - café\n  - two\n'
    swapped('in its place, no other byte changed, not part 12, not the yes', swap(n, 'garden 10 part 1'), HEAD, n, B, C, D, E, F, TAIL)
    want(os.stat(board).st_mode & 0o777 == 0o640, 'replace keeps the permissions')
    put(board, whole)
    swapped('the words in any case, a post with no bold', swap('- x', 'plain POND 9'), HEAD, A, B, C, D, E, '- x\n', TAIL)
    # a mention of a yes that is awaited is not a record of one
    put(board, whole)
    n = '- **3 May, pond 7: done.**\n'
    swapped('a post that only waits for a yes', swap(n, 'pond 7'), HEAD, A, B, C, D, n, F, TAIL)
    # line endings, and a post that ends the file
    put(board, whole.replace('\n', '\r\n'))
    swap('- **garden 10 part 1**\n  b\n', 'garden 10 part 1')
    want(get(board) == (HEAD + '- **garden 10 part 1**\n  b\n' + B + C + D + E + F + TAIL).replace('\n', '\r\n').encode(), 'replace on a board with CRLF')
    open(board, 'wb').write(b'## Backend\r\n- **a**: 1\r\n- **b**: 2\r\n  more')
    want(swap('- **b**: 3', 'b')[0] == 0 and get(board) == b'## Backend\r\n- **a**: 1\r\n- **b**: 3', f'replace, the last line, CRLF: {get(board)}')
    put(board, '## Backend\n- **a**: 1\n- **b**: 2')
    want(swap('- **b**: 3', 'b')[0] == 0 and get(board) == b'## Backend\n- **a**: 1\n- **b**: 3', f'replace, the last line: {get(board)}')
    link = os.path.join(T, 'Linked2.md'); os.symlink(board, link); put(board, whole)
    want(run(link, 'replace', '--section', 'Backend', '--post', 'garden 10 part 1', stdin='- x')[0] == 0 and os.path.islink(link), 'replace follows a link')

    for name, text, words, section, start in (
            ('no such post', '- x', 'garden 11', 'Backend', whole), ('words only in the body', '- x', 'On it', 'Backend', whole),
            ('a post in another section', '- x', 'garden 10 part 1', 'Design', whole),
            ('two that fit', '- x', 'garden 10', 'Backend', whole), ('no words', '- x', ' ', 'Backend', whole),
            ('a yes of Tim\'s', '- x', 'Tim’s yes', 'Backend', whole),
            ('a post with a decision of Tim\'s in its body', '- x', 'shed 4', 'Backend', whole),
            ('a post that says staging is held', '- x', 'garden 10 part 12', 'Backend', whole),
            ('a post that says staging is free', '- x', 'garden 10 part 12', 'Backend', whole.replace('STAGING IS HELD by garden 10 part 12', 'STAGING IS FREE')),
            ('a new text that says staging is free', '- x STAGING IS FREE', 'garden 10 part 1', 'Backend', whole), ('words that end inside a word', '- x', 'arden 10 part 1', 'Backend', whole), ('a staging line in the new text', '- x STAGING IS HELD by x', 'garden 10 part 1', 'Backend', whole),
            ('too long', '- ' + 'x' * 1199, 'garden 10 part 1', 'Backend', whole), ('no "- "', 'x', 'garden 10 part 1', 'Backend', whole),
            ('no text', '', 'garden 10 part 1', 'Backend', whole), ('no such section', '- x', 'garden 10 part 1', 'Cellar', whole),
            ('the section twice', '- x', 'garden 10 part 1', 'Backend', whole + '## Backend\n')):
        put(board, start)
        refused(swap(text, words, section), f'replace, {name}')
        want(get(board) == start.encode('utf-8'), f'replace, {name}: the board is untouched')
    for h in ('- **28 May, late: Tim\'s answers on ponds, garden 10 part 1.**\n', '- **→ Shed. Tim\'s decision, 2 May, garden 10 part 1:** x\n',
              '- **29 May, Tim’s yes: garden 10 part 1.**\n', '- **Shed → all (7 May, Tim\'s decision): garden 10 part 1.**\n',
              '- **Tim decided (13 May): garden 10 part 1.**\n', '- Tim\'s yes (3 May), garden 10 part 1\n',
              '- **garden 10 part 1: done.** x\n  - **Tim\'s decision:** y\n', '- **Tim answered (13 May): garden 10 part 1.**\n',
              '- **garden 10 part 1: done.** Tim\'s yes (3 May): "Yes"\n'):
        put(board, HEAD + h)
        refused(swap('- x', 'garden 10 part 1'), f'replace, {h[:40]}', 'Tim')
        want(get(board) == (HEAD + h).encode('utf-8'), f'replace, {h[:40]}: untouched')
    put(board, HEAD + '- **garden 10 part 1: mine.** **Tim\'s yes:** a\n- **shed 4: waits for garden 10 part 1.**\n')
    refused(swap('- x', 'garden 10 part 1'), 'replace, a post of Tim\'s counts as one that fits', '2 posts')
    refused(run(gone, 'replace', '--section', 'Backend', '--post', 'x', stdin='- x'), 'replace, no such board', gone)
    want(run(board, 'replace', '--section', 'Backend', stdin='- x')[0] == 2, 'replace without --post')
    want(not [f for f in os.listdir(T) if f.endswith('.tmp')], f'no temporary file left: {os.listdir(T)}')

print('errors:', errors)
sys.exit(1 if errors else 0)
