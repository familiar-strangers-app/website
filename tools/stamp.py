"""Give every app file a version tag so phones and browsers fetch the new copy
after each push instead of a stale one. Run before every commit."""
import re, glob, time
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
