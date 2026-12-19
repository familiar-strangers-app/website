"""Give every app file a version tag so phones and browsers fetch the new copy
after each push instead of a stale one. Run from the repo root before the push of a
branch that changes something under docs/: phones then fetch the new files.

A branch that changes nothing under docs/ has nothing new for phones to fetch, and a
stamp would only clash with every other open pull request that stamps (every app
file holds the tag). So it looks for commits since the merge-base of origin/main and HEAD, and
staged, unstaged or untracked changes, under docs/; when there are none, it
changes no file and says so. It never fetches and never touches the index or a ref.
When it can't compare (no git, no origin/main, no merge-base, a git error) it stamps,
since a missed stamp leaves phones on stale files.

python3 tools/stamp.py            stamp if something under docs/ differs
python3 tools/stamp.py --force    stamp anyway"""
import re, glob, os, time, subprocess, sys

USAGE = 'usage: python3 tools/stamp.py [--force]'
args = sys.argv[1:]
if args not in ([], ['--force']):
    print(USAGE, file=sys.stderr)
    sys.exit(2)
force = args == ['--force']
if not os.path.isdir('docs/app'):   # every path here is relative, so from anywhere else it would find nothing to stamp or compare
    print('run from the repo root: there is no docs/app in this folder', file=sys.stderr)
    sys.exit(2)

def git(*a):
    """A git command's output; raises with a short reason when it can't run or fails."""
    try:
        r = subprocess.run(['git', '--no-optional-locks'] + list(a), capture_output=True, text=True)
    except OSError as e:
        raise RuntimeError('git is not available (%s)' % e)
    if r.returncode:
        raise RuntimeError('git %s failed: %s' % (a[0], (r.stderr.strip().splitlines() or ['exit %d' % r.returncode])[-1]))
    return r.stdout

def docs_differ():
    """True or False when it can compare with origin/main; raises RuntimeError with the reason when it can't."""
    if git('rev-parse', '--is-inside-work-tree').strip() != 'true':
        raise RuntimeError('this is not a git work tree')
    try:
        main = git('rev-parse', '--verify', '--quiet', 'refs/remotes/origin/main^{commit}').strip()
    except RuntimeError:
        raise RuntimeError("there's no origin/main here")
    try:
        base = git('merge-base', main, 'HEAD').strip()
    except RuntimeError:
        raise RuntimeError('no merge-base with origin/main was found')
    if not base:
        raise RuntimeError('no merge-base with origin/main was found')
    # committed: the merge-base against HEAD, tree to tree. Staged, unstaged and untracked (not ignored): status, which
    # with --no-optional-locks leaves the index alone (a diff against the working tree would rewrite it when stale)
    committed = git('diff', '--name-only', base, 'HEAD', '--', 'docs/').strip()
    local = git('status', '--porcelain', '--untracked-files=all', '--', 'docs/').strip()
    return bool(committed or local)

note = None
if not force:
    try:
        if not docs_differ():
            print("not stamped: nothing under docs/ differs from origin/main, so phones have nothing new to fetch "
                  "(python3 tools/stamp.py --force stamps anyway)")
            sys.exit(0)
    except RuntimeError as e:
        note = "couldn't compare with origin/main (%s), so stamped to be safe" % e

v = time.strftime('%Y%m%d%H%M%S')
for f in glob.glob('docs/app/*.js'):
    s = open(f).read()
    s = re.sub(r"from '\./([\w-]+)\.js(\?v=\w+)?'", rf"from './\1.js?v={v}'", s)
    s = re.sub(r"^import '\./([\w-]+)\.js(\?v=\w+)?'", rf"import './\1.js?v={v}'", s, flags=re.M)   # import './release.js'
    # files loaded later: import('./admin.js'), with or without spaces, either quote
    s = re.sub(r"import(\s*)\((\s*)(['\"])\./([\w-]+)\.js(?:\?v=\w+)?\3(\s*)\)", rf"import\1(\2\3./\4.js?v={v}\3\5)", s)
    s = re.sub(r"const STAMP = '\w*'", f"const STAMP = '{v}'", s)   # the release's stamp (app.js, release.js)
    s = re.sub(r"\$\{code\}\.json(\?v=\w+)?", f"${{code}}.json?v={v}", s)
    open(f, 'w').write(s)
for f in glob.glob('docs/app/*.html'):
    s = open(f).read()
    s = re.sub(r'(href|src)="((?:\.\./)?[\w-]+\.(?:css|js))(\?v=\w+)?"', rf'\1="\2?v={v}"', s)
    open(f, 'w').write(s)
print('stamped', v)
if note:
    print(note)
