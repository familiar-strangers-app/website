# Two things the repo's own files must never hold (working-notes 28). No browser, no server.
#  1. A conflict marker: a line of a tracked file that starts with seven < or seven > and then a space.
#     A line of seven = is left alone (it underlines a heading), and so are the seven with no space after them.
#  2. Playwright's own wait for a function, in any file under tools/ but chrome.py. It works its words out inside the
#     page, which the app's content security policy blocks once the page is slow, so such a test passes on the Mac and
#     fails on GitHub. Use wait_until in tools/chrome.py, whose note says why.
# It reads the files git tracks, as they are on disk, in the repo it sits in, from whatever folder it is run. First it
# tries itself on a throwaway repo. Neither fault is written out in this file, so it doesn't refuse itself.
# Usage: python3 tools/repo_rules_check.py     The last line is `errors: []` when clean, else each file and line.
import os, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OURS, THEIRS = b'<' * 7 + b' ', b'>' * 7 + b' '
WAIT = b'wait_for_' + b'function'
# a git hook sets GIT_DIR and the like, which would point git at another repo than the folder named
ENV = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}

def git(root, *args):
    return subprocess.run(['git', '-C', root] + list(args), env=ENV, stdout=subprocess.PIPE, check=True).stdout

def problems(root):
    """['<file>:<line>: <what>', ...] for the files git tracks in root."""
    names = [n for n in git(root, 'ls-files', '-z').split(b'\0') if n]
    if not names: return ['git lists no files in ' + root]
    out = []
    for name in names:
        path = os.path.join(os.fsencode(root), name)
        if os.path.islink(path) or not os.path.isfile(path): continue   # deleted here but not committed yet, or no file of ours
        with open(path, 'rb') as f: lines = f.read().split(b'\n')
        waits = name.startswith(b'tools/') and name != b'tools/chrome.py'
        for n, line in enumerate(lines, 1):
            at = '%s:%d: ' % (os.fsdecode(name), n)
            if line.startswith((OURS, THEIRS)): out.append(at + 'a conflict marker')
            if waits and WAIT in line: out.append(at + WAIT.decode() + ', which the content security policy blocks; use wait_until in tools/chrome.py')
    return out

errors = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errors.append(name)

# each fault is refused, with its file and line, and what is allowed passes
CASES = [  # (what, file, text, the line it is refused on or None)
    ('a < marker', 'docs/a.txt', b'one\n' + OURS + b'HEAD\ntwo\n', 2),
    ('a > marker', 'b.md', b'one\ntwo\n' + THEIRS + b'branch\n', 3),
    ('the wait, in a tool', 'tools/x_check.py', b'pg.' + WAIT + b'("1")\n', 1),
    ('the wait, in a folder under tools', 'tools/more/x.py', b'\npg.' + WAIT + b'("1")\n', 2),
    ('the wait in tools/chrome.py', 'tools/chrome.py', b'# not ' + WAIT + b'\n', None),
    ('the wait outside tools', 'notes.md', b'not ' + WAIT + b'\n', None),
    ('a line of seven =', 'c.md', b'Title\n' + b'=' * 7 + b'\n' + b'=' * 7 + b' \n', None),
    ('seven < or > with no space after', 'd.txt', b'<' * 7 + b'\n' + b'<' * 8 + b' x\n' + b'>' * 7 + b'x\n', None),
    ('a marker not at the start of its line', 'e.txt', b' ' + OURS + b'HEAD\n', None),
]
with tempfile.TemporaryDirectory(prefix='fs-repo-rules-') as tmp:
    for i, (what, name, text, line) in enumerate(CASES):
        root = os.path.join(tmp, str(i)); path = os.path.join(root, name)
        os.makedirs(os.path.dirname(path))
        with open(path, 'wb') as f: f.write(text)
        with open(os.path.join(root, 'untracked.txt'), 'wb') as f: f.write(OURS + b'HEAD\n')
        git(root, 'init', '-q'); git(root, 'add', '--', name)
        got = problems(root)
        if line: check('refused: ' + what, len(got) == 1 and got[0].startswith('%s:%d: ' % (name, line)), got)
        else: check('allowed: ' + what, got == [], got)

found = problems(ROOT)
for f in found: print('FAIL ' + f)
print('errors: %s' % (errors + found))
sys.exit(1 if errors + found else 0)
