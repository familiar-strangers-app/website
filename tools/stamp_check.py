# Version tags (ticket 10): stamp.py tags files loaded later with import('./x.js') as well as the ones loaded at the
# start, so a phone never runs a stale admin.js after a release. No browser needed.
#  - every app file the app loads from its own folder, either way, carries a tag
#  - stamping a copy of docs/app gives import('./admin.js') the new tag, the same one app.js's other imports get
# python3 tools/stamp_check.py     The last line is `errors: []` when all is well.
import glob, os, re, shutil, subprocess, sys, tempfile, time
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
errors = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok or not info else ' :: ' + str(info)[:300]))
    if not ok: errors.append(name)

STATIC = re.compile(r"from '\./([\w-]+)\.js(\?v=\w+)?'")
LAZY = re.compile(r"import\(\s*'\./([\w-]+)\.js(\?v=\w+)?'\s*\)")
untagged = []
for f in sorted(glob.glob('docs/app/*.js')):
    src = open(f, encoding='utf-8').read()
    untagged += ['%s: %s.js' % (os.path.basename(f), m.group(1)) for r in (STATIC, LAZY) for m in r.finditer(src) if not m.group(2)]
    untagged += ['%s: %s' % (os.path.basename(f), m.group(0)) for m in re.finditer(r"import\(\s*[`\"]\./[^)]*\)", src)]   # only plain '...' is stamped
check('every app file loaded from docs/app carries a version tag', not untagged, untagged)

app = open('docs/app/app.js', encoding='utf-8').read()
lazy = LAZY.findall(app)
check('app.js loads admin.js later, with import()', any(name == 'admin' for name, _ in lazy), lazy)
check('admin.js is not loaded at the start', not re.search(r"from '\./admin\.js", app))

tmp = tempfile.mkdtemp()
try:
    shutil.copytree('docs/app', os.path.join(tmp, 'docs/app'))
    old = dict(LAZY.findall(app)).get('admin', '')
    time.sleep(1.1)   # the tag is the time to the second
    out = subprocess.run([sys.executable, os.path.abspath('tools/stamp.py')], cwd=tmp, capture_output=True, text=True)
    m = re.search(r'stamped (\w+)', out.stdout)
    check('stamp.py runs', out.returncode == 0 and m, out.stderr or out.stdout)
    new = m.group(1) if m else None
    app2 = open(os.path.join(tmp, 'docs/app/app.js'), encoding='utf-8').read()
    got = dict(LAZY.findall(app2)).get('admin')
    check('admin.js gets the new tag', got == '?v=' + str(new) and got != old, 'was %s, now %s, stamp %s' % (old, got, new))
    static = {tag for _, tag in STATIC.findall(app2)}
    check('the same tag as the files loaded at the start', static == {got}, static)
    admin2 = open(os.path.join(tmp, 'docs/app/admin.js'), encoding='utf-8').read()
    check('admin.js\'s own imports get it too', {tag for _, tag in STATIC.findall(admin2)} == {got})
finally:
    shutil.rmtree(tmp, ignore_errors=True)

print('errors: ' + ('[]' if not errors else str(errors)))
