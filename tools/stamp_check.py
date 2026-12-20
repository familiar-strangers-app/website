# Version tags (ticket 10): stamp.py tags files loaded later with import('./x.js') as well as the ones loaded at the
# start, so a phone never runs a stale admin.js after a release, and it keeps the release's STAMP in step. No browser.
#  - every app file the app loads from its own folder, any way, carries a tag; an import() stamp.py can't tag fails here
#  - each file loaded later imports release.js first (the guard against running beside another release's files)
#  - stamping a copy of docs/app gives import('./admin.js') the new tag, the same one the other imports and STAMP get,
#    in every spelling: spaces inside the brackets, double quotes, an old tag or none
# python3 tools/stamp_check.py     The last line is `errors: []` when all is well.
import glob, os, re, shutil, subprocess, sys, tempfile, time
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
errors = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok or not info else ' :: ' + str(info)[:300]))
    if not ok: errors.append(name)

STATIC = re.compile(r"(?:\bfrom |^import )'\./([\w-]+)\.js(\?v=\w+)?'", re.M)
LAZY = re.compile(r"import\s*\(\s*(['\"])\./([\w-]+)\.js(\?v=\w+)?\1\s*\)")
ANY_LAZY = re.compile(r"\bimport\s*\(")
# stamped, another site's file, or a library saved in vendor/, whose version is in its file name (review-fixes 18;
# the QR loader in lib.js adds ?try=n on a retry, so only the start of the address has to be written out)
FINE_LAZY = re.compile(r"import\s*\(\s*(?:(['\"])\./[\w-]+\.js\?v=\w+\1\s*\)|'https://[^']+'\s*\)|'\./vendor/[\w.-]+/?[\w.-]*\.js')")
def problems(src, name):
    src = re.sub(r'(^|\s)//.*$', r'\1', src, flags=re.M)   # comments may mention import()
    out = ['%s: %s.js has no tag' % (name, m.group(1)) for m in STATIC.finditer(src) if not m.group(2)]
    out += ['%s: %s.js has no tag' % (name, m.group(2)) for m in LAZY.finditer(src) if not m.group(3)]
    out += ['%s: %s' % (name, src[m.start():m.start() + 60].split('\n')[0]) for m in ANY_LAZY.finditer(src) if not FINE_LAZY.match(src, m.start())]
    return out
bad = []
for f in sorted(glob.glob('docs/app/*.js')): bad += problems(open(f, encoding='utf-8').read(), os.path.basename(f))
check('every app file loaded from docs/app carries a version tag, in a form stamp.py can tag', not bad, bad)
check('the check itself catches an import() stamp.py can\'t tag', problems("import('./a.js' + x); import(`./b.js`); import(url)", 't') != [])

app = open('docs/app/app.js', encoding='utf-8').read()
lazy = [m.group(2) for m in LAZY.finditer(app)]
check('app.js loads admin.js and wire_admin.js later, with import()', {'admin', 'wire_admin'} <= set(lazy), lazy)
check('neither is loaded at the start', not re.search(r"from '\./(admin|wire_admin)\.js", app))
for name in lazy:
    first = STATIC.search(open('docs/app/%s.js' % name, encoding='utf-8').read())
    check('%s.js imports release.js before anything else' % name, bool(first) and first.group(1) == 'release', first and first.group(0))
check('app.js and release.js carry the same STAMP', re.findall(r"const STAMP = '(\w+)'", app) == re.findall(r"const STAMP = '(\w+)'", open('docs/app/release.js').read()) != [])

tmp = tempfile.mkdtemp()
try:
    shutil.copytree('docs/app', os.path.join(tmp, 'docs/app'))
    spellings = "import('./a.js'); import( './b.js?v=1' ); import(\"./c.js\"); import ( \"./d.js?v=2\" );\nconst STAMP = '1';\n"
    open(os.path.join(tmp, 'docs/app/zz_spellings.js'), 'w').write(spellings)
    old = dict((m.group(2), m.group(3)) for m in LAZY.finditer(app)).get('admin', '')
    time.sleep(1.1)   # the tag is the time to the second
    out = subprocess.run([sys.executable, os.path.abspath('tools/stamp.py'), '--force'], cwd=tmp, capture_output=True, text=True)
    m = re.search(r'stamped (\w+)', out.stdout)
    check('stamp.py runs', out.returncode == 0 and m, out.stderr or out.stdout)
    new = '?v=' + (m.group(1) if m else '')
    read = lambda n: open(os.path.join(tmp, 'docs/app', n), encoding='utf-8').read()
    app2 = read('app.js')
    got = dict((m.group(2), m.group(3)) for m in LAZY.finditer(app2))
    check('admin.js and wire_admin.js get the new tag', got.get('admin') == new and got.get('wire_admin') == new and got.get('admin') != old, [old, got, new])
    check('the same tag as the files loaded at the start', {t for _, t in STATIC.findall(app2)} == {new}, {t for _, t in STATIC.findall(app2)})
    for n in ('admin.js', 'wire_admin.js'):
        check('%s\'s own imports, release.js included, get it too' % n, {t for _, t in STATIC.findall(read(n))} == {new})
    check('STAMP follows the tag in app.js and release.js', re.findall(r"const STAMP = '(\w+)'", app2 + read('release.js')) == [new[3:]] * 2)
    sp = read('zz_spellings.js')
    want = "import('./a.js%s'); import( './b.js%s' ); import(\"./c.js%s\"); import ( \"./d.js%s\" );\nconst STAMP = '%s';\n" % (new, new, new, new, new[3:])
    check('every spelling of import() is tagged', sp == want, sp)
finally:
    shutil.rmtree(tmp, ignore_errors=True)

# Working-notes 08: a branch that changes nothing under docs/ (against the merge-base with origin/main) doesn't stamp,
# so two open pull requests don't clash on version tags; --force stamps anyway, and "can't tell" stamps.
# Each case runs in a throwaway git repository of its own: a copy of docs/app, one commit, origin/main pointed at it,
# then a branch. Git gets its identity on the command line and no global or system config, so the GitHub runner and
# the Mac behave the same; GIT_DIR, GIT_WORK_TREE and GIT_INDEX_FILE are cleared from every call.
ENV = dict(os.environ)
for k in ('GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE'): ENV.pop(k, None)
ENV.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM='1')
GIT = ['git', '-c', 'user.name=stamp check', '-c', 'user.email=stamp-check@example.invalid', '-c', 'commit.gpgsign=false', '-c', 'init.defaultBranch=start',
       '-c', 'gc.auto=0', '-c', 'maintenance.auto=false']   # no background tidy-up after a commit: it could change .git between two snapshots
STAMP_PY = os.path.abspath('tools/stamp.py')
def git(repo, *a):
    r = subprocess.run(GIT + list(a), cwd=repo, env=ENV, capture_output=True, text=True)
    if r.returncode: raise RuntimeError('git %s: %s' % (' '.join(a), r.stderr.strip()))
    return r.stdout
def run_stamp(repo, *args, env=ENV):
    return subprocess.run([sys.executable, STAMP_PY] + list(args), cwd=repo, env=env, capture_output=True, text=True)
def snapshot(root):   # every file, .git included, byte for byte
    out = {}
    for d, _, fs in os.walk(root):
        for f in fs:
            p = os.path.join(d, f)
            with open(p, 'rb') as h: out[os.path.relpath(p, root)] = h.read()
    return out
def write(repo, rel, text):
    p = os.path.join(repo, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'a') as h: h.write(text)
COULDNT = "couldn't compare"
def not_stamped(name, repo, *args):
    before = snapshot(repo); r = run_stamp(repo, *args); after = snapshot(repo)
    differ = sorted(k for k in set(before) | set(after) if before.get(k) != after.get(k))   # named, so a failure says which file
    check(name + ': changes no file, says "not stamped:", exits 0',
          r.returncode == 0 and r.stdout.startswith('not stamped:') and not differ, [r.returncode, r.stdout, r.stderr, 'files that differ: %s' % differ])
def stamped(name, repo, *args, couldnt=False):
    app_before = open(os.path.join(repo, 'docs/app/app.js'), encoding='utf-8').read()
    # git mustn't find a repository above the temp folder, so the not-a-repository case means what it says
    r = run_stamp(repo, *args, env=dict(ENV, GIT_CEILING_DIRECTORIES=os.path.realpath(work)))
    app_after = open(os.path.join(repo, 'docs/app/app.js'), encoding='utf-8').read()
    said = COULDNT in r.stdout
    check(name + ': stamps' + (', and says it couldn\'t compare' if couldnt else ''),
          r.returncode == 0 and re.search(r'^stamped \w+$', r.stdout, re.M) and app_after != app_before and said == couldnt,
          [r.returncode, r.stdout, r.stderr])

work = os.path.realpath(tempfile.mkdtemp())
try:
    base = os.path.join(work, 'base')
    shutil.copytree('docs/app', os.path.join(base, 'docs/app'))
    write(base, 'tools/x.txt', 'a tool\n')
    git(base, 'init', '-q')
    git(base, 'add', '.'); git(base, 'commit', '-qm', 'start')
    git(base, 'update-ref', 'refs/remotes/origin/main', 'HEAD')
    git(base, 'checkout', '-qb', 'task')
    n = [0]
    def fresh():
        n[0] += 1; repo = os.path.join(work, 'r%d' % n[0]); shutil.copytree(base, repo, symlinks=True); return repo

    not_stamped('no change at all', fresh())
    repo = fresh(); write(repo, 'tools/x.txt', 'more\n'); git(repo, 'commit', '-qam', 'tool only')
    not_stamped('a committed change outside docs/ only', repo)
    repo = fresh(); write(repo, 'tools/x.txt', 'more\n'); git(repo, 'commit', '-qam', 'tool only')
    stamped('--force on a branch with no change under docs/', repo, '--force')
    repo = fresh(); write(repo, 'docs/app/app.js', '// a change\n'); git(repo, 'commit', '-qam', 'app')
    stamped('a committed change under docs/app/', repo)
    repo = fresh(); write(repo, 'docs/other.txt', 'site\n'); git(repo, 'add', 'docs/other.txt'); git(repo, 'commit', '-qm', 'site')
    stamped('a committed change under docs/ outside app/', repo)
    repo = fresh(); write(repo, 'docs/app/app.js', '// unstaged\n')
    stamped('an unstaged change under docs/', repo)
    repo = fresh(); write(repo, 'docs/app/app.js', '// staged\n'); git(repo, 'add', 'docs/app/app.js')
    stamped('a staged change under docs/', repo)
    repo = fresh(); write(repo, 'docs/new.txt', 'new\n')
    stamped('an untracked file under docs/', repo)
    repo = fresh()
    git(repo, 'checkout', '-q', '--detach', 'refs/remotes/origin/main')
    write(repo, 'docs/app/app.js', '// on main\n'); git(repo, 'commit', '-qam', 'main moves on')
    git(repo, 'update-ref', 'refs/remotes/origin/main', 'HEAD'); git(repo, 'checkout', '-q', 'task')
    write(repo, 'tools/x.txt', 'more\n'); git(repo, 'commit', '-qam', 'tool only')
    not_stamped('origin/main moved on under docs/, the branch changes nothing there (merge-base)', repo)
    repo = fresh(); git(repo, 'update-ref', '-d', 'refs/remotes/origin/main')
    stamped('no origin/main ref', repo, couldnt=True)
    plain = os.path.join(work, 'plain'); shutil.copytree('docs/app', os.path.join(plain, 'docs/app'))
    stamped('not a git repository', plain, couldnt=True)
    repo = fresh(); write(repo, 'docs/app/app.js', '// would stamp\n')
    before = snapshot(repo); r = run_stamp(repo, '--frce')
    check('an unknown argument: usage line, exit 2, nothing changed', r.returncode == 2 and 'usage' in (r.stdout + r.stderr).lower() and snapshot(repo) == before, [r.returncode, r.stdout, r.stderr])
    repo = fresh(); write(repo, 'docs/keep.txt', 'changed\n'); git(repo, 'add', '.'); git(repo, 'commit', '-qm', 'docs change')
    for sub in ('tools', 'docs'):
        before = snapshot(repo); r = run_stamp(os.path.join(repo, sub))
        check('run from %s/, not the repo root: refuses, exit 2, nothing changed, no "not stamped"' % sub,
              r.returncode == 2 and 'repo root' in (r.stdout + r.stderr) and 'not stamped' not in r.stdout and snapshot(repo) == before, [r.returncode, r.stdout, r.stderr])
except RuntimeError as e:
    check('the throwaway git repositories could be built', False, e)
finally:
    shutil.rmtree(work, ignore_errors=True)

print('errors: ' + ('[]' if not errors else str(errors)))
