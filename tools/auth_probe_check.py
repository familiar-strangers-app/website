"""tools/auth_probe.py with no network and no Keychain: every socket is closed off for the whole check, the Keychain
read and the sender are stand-ins. Cases: the dry run (five calls in order, the keys named and never shown, the emails
and the token shown, nothing read or sent); a project other than staging refused before anything else; no --yes stops
before the key is read; a secret key given as --publishable refused; a real run sends the five calls with the right
keys and prints one line each, with any key in an answer hidden. Ends 'errors: []'."""
import io, json, os, socket, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import auth_probe

errors = []
def want(cond, what):
    if not cond: errors.append(what)

# No network at all, whatever the tool does.
class NoNet(socket.socket):
    def connect(self, *a): raise AssertionError('a network call was made')
    def connect_ex(self, *a): raise AssertionError('a network call was made')
socket.socket = NoNet
socket.create_connection = lambda *a, **k: (_ for _ in ()).throw(AssertionError('a network call was made'))

SECRET = 'sb_secret_TESTONLY_not_a_real_key_31'
PUB = 'sb_publishable_TESTONLY_31'
M, S = 'member@example.test', 'stranger@example.test'
reads, sent = [], []
def key_reader():
    reads.append(1); return SECRET
def fake_send(url, key, body):
    sent.append((url, key, body))
    return 400, 'captcha_failed', 'captcha protection: request disallowed, key was ' + key

def run(*argv, send=fake_send):
    out = io.StringIO()
    code = auth_probe.main(list(argv), out=out, _key_reader=key_reader, _send=send)
    return code, out.getvalue()

# 1. The dry run
code, text = run('--member', M, '--stranger', S, '--publishable', PUB, '--dry-run')
lines = text.strip().splitlines()
cases = ['stranger-with-token', 'member-no-token', 'member-with-token', 'member-secret-no-token', 'verify-bad-code-no-token']
want(code == 0, f'dry run: exit {code}')
want([l.split()[0] for l in lines[:5]] == cases and lines[5:] == ['dry run: no call made'], f'dry run: the five calls in order: {lines}')
want(all(' POST ' in l for l in lines[:5]), 'dry run: each line names its method')
want([l.split()[2] for l in lines[:5]] == ['/auth/v1/otp'] * 4 + ['/auth/v1/verify'], 'dry run: the paths')
want([l.split()[3] for l in lines[:5]] == ['key=publishable'] * 3 + ['key=secret', 'key=publishable'], 'dry run: which key')
bodies = [json.loads(l.split(' body=', 1)[1]) for l in lines[:5]]
want([b['email'] for b in bodies] == [S, M, M, M, M], f'dry run: the emails shown: {bodies}')
toks = [(b.get('gotrue_meta_security') or {}).get('captcha_token') for b in bodies]
want(toks == [auth_probe.DUMMY_TOKEN, None, auth_probe.DUMMY_TOKEN, None, None], f'dry run: the dummy token where planned: {toks}')
want(all(b.get('create_user') is True for b in bodies[:4]), 'dry run: create_user true, as the app sends')
want(bodies[4] == {'email': M, 'token': auth_probe.WRONG_CODE, 'type': 'email'}, f'dry run: the verify body: {bodies[4]}')
want(PUB not in text and SECRET not in text, 'dry run: a key was printed')
want(not reads and not sent, 'dry run: the key was read or a call sent')
code, text = run('--member', M, '--stranger', S, '--token', 'tok-1', '--dry-run')
want(code == 0 and text.count('"captcha_token": "tok-1"') == 2, 'dry run: --token is used')

# 2. A project other than staging: refused before anything else, dry run or not
for extra in (['--dry-run'], ['--yes', '--publishable', PUB]):
    code, text = run('--member', M, '--stranger', S, '--ref', 'wbxeqxogzdcguwahoqnp', *extra)
    want(code == 1 and text.startswith('refused: wbxeqxogzdcguwahoqnp is not the staging project'), f'other ref {extra}: {code} {text!r}')
    want('POST' not in text, f'other ref {extra}: planned calls printed')
want(not reads and not sent, 'other ref: the key was read or a call sent')

# 3. No --yes: the warning, then stop, before the key is read
code, text = run('--member', M, '--stranger', S, '--publishable', PUB)
want(code == 2 and text.startswith(auth_probe.WARNING) and 'add --yes' in text, f'no --yes: {code} {text!r}')
want(not reads and not sent, 'no --yes: the key was read or a call sent')

# 4. A secret key passed as --publishable: refused, nothing sent
code, text = run('--member', M, '--stranger', S, '--publishable', 'sb_secret_oops', '--yes')
want(code == 1 and 'refused: --publishable' in text and 'sb_secret_oops' not in text, f'secret as publishable: {code} {text!r}')
want(not sent, 'secret as publishable: a call was sent')

# 5. A real run, with the sender stood in: five calls, the right keys, one line each, keys hidden in the answers
code, text = run('--member', M, '--stranger', S, '--publishable', PUB, '--yes')
lines = text.strip().splitlines()
want(code == 0, f'run: exit {code}')
want(lines[0] == auth_probe.WARNING and [l.split()[0] for l in lines[1:]] == cases, f'run: the warning, then five lines: {lines}')
want([k for _, k, _ in sent] == [PUB, PUB, PUB, SECRET, PUB], 'run: the keys used per call')
want([u for u, _, _ in sent] == ['https://qdybanmddwohqfnthvzb.supabase.co/auth/v1/otp'] * 4 + ['https://qdybanmddwohqfnthvzb.supabase.co/auth/v1/verify'], 'run: the addresses')
want(all(l.split()[1:3] == ['400', 'captcha_failed'] for l in lines[1:]), f'run: status and code per line: {lines}')
want(SECRET not in text and PUB not in text and text.count('[key hidden]') == 5, 'run: a key was printed')
want(len(reads) == 1, 'run: the key read once')

print('errors:', errors)
raise SystemExit(1 if errors else 0)
