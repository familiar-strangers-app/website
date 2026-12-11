"""Give every app file a version tag so phones and browsers fetch the new copy
after each push instead of a stale one. Run before every commit."""
import re, glob, time
v = time.strftime('%Y%m%d%H%M%S')
for f in glob.glob('docs/app/*.js'):
    s = open(f).read()
    s = re.sub(r"from '\./([\w-]+)\.js(\?v=\w+)?'", rf"from './\1.js?v={v}'", s)
    s = re.sub(r"import\('\./([\w-]+)\.js(\?v=\w+)?'\)", rf"import('./\1.js?v={v}')", s)   # files loaded later (admin.js)
    s = re.sub(r"\$\{code\}\.json(\?v=\w+)?", f"${{code}}.json?v={v}", s)
    open(f, 'w').write(s)
for f in glob.glob('docs/app/*.html'):
    s = open(f).read()
    s = re.sub(r'(href|src)="((?:\.\./)?[\w-]+\.(?:css|js))(\?v=\w+)?"', rf'\1="\2?v={v}"', s)
    open(f, 'w').write(s)
print('stamped', v)
