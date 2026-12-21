"""The `welcome` function's decision off and on production (review-fixes 25), through tools/welcome_run_check.mjs:
a fake Auth, no Deno, no network, nothing sent. checks.txt runs Python, so this runs the Node check and passes its
lines through; the last line is the Node check's own `errors: [...]`, or one naming why it didn't run.
Usage, from anywhere: python3 tools/welcome_run_check.py"""
import os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
try:
    r = subprocess.run(['node', '--experimental-strip-types', '--no-warnings', os.path.join(HERE, 'welcome_run_check.mjs')],
                       capture_output=True, text=True, timeout=120)
except FileNotFoundError:
    print('errors: ["node not found"]'); sys.exit(1)
except subprocess.TimeoutExpired:
    print('errors: ["welcome_run_check.mjs gave no answer in 2 minutes"]'); sys.exit(1)
out = (r.stdout or '').rstrip('\n')
lines = out.split('\n') if out else []
for line in lines[:-1]:
    print(line)
last = lines[-1] if lines else ''
if r.stderr.strip():
    print(r.stderr.strip()[-1500:])
if last.startswith('errors: ') and (r.returncode == 0) == (last == 'errors: []'):
    print(last)
    sys.exit(r.returncode)
if last:
    print(last)
print('errors: ["welcome_run_check.mjs ended without a result line (exit %d)"]' % r.returncode)
sys.exit(1)
