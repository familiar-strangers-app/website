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
FINE_LAZY = re.compile(r"import\s*\(\s*(?:(['\"])\./[\w-]+\.js\?v=\w+\1|'https://[^']+')\s*\)")   # stamped, or another site's file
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
    out = subprocess.run([sys.executable, os.path.abspath('tools/stamp.py')], cwd=tmp, capture_output=True, text=True)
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

print('errors: ' + ('[]' if not errors else str(errors)))
