"""tools/deploy_functions.py with no network, no Keychain and no real token: stand-ins replace the Keychain, the
Management API, the Supabase tool and git. Cases: a dirty tree refused (both targets); production refused off main,
when main differs from origin/main, or when the fetch fails; an unknown function and `_shared` refused; a deploy
refused when the sign-in check setting can't be read; both or neither target refused; --dry-run sends nothing; a
deploy sends supabase/config.toml's verify_jwt (read from the commit) and refuses when the target differs, or when
the config is missing, odd or lacks the function; the strict config reader; --list marks a difference; --record writes
one board-ready line under `## Backend` (or at the end), and says so when it can't; the token never in argv or in what
it prints, only in the tool's environment; one exact pinned tool version; FUNCTIONS matches the folders and the config;
the config never in the folder handed to the tool. Ends 'errors: []'."""
import io, os, re, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import deploy_functions as d

errors = []
def want(cond, what):
    if not cond: errors.append(what)

TOKEN = 'sbp_TESTONLY_not_a_real_token_5c1e0b'
SHA = 'a' * 40


def config(**vj):
    """A config.toml text: every function false, except the ones named (underscores for hyphens)."""
    out = ['# test config', '']
    for fn in d.FUNCTIONS:
        out += [f'[functions.{fn}]', f'verify_jwt = {str(vj.get(fn.replace("-", "_"), False)).lower()}', '']
    return '\n'.join(out)


CONFIG = config(welcome=True, wire_admin=True)


def fake_git(dirty='', loose='', branch='main', remote=SHA, fetch_ok=True, cfg=CONFIG):
    calls = []
    def g(*a):
        calls.append(a)
        if a in (('show', SHA + ':supabase/config.toml'), ('show', 'HEAD:supabase/config.toml')):
            return (1, '') if cfg is None else (0, cfg.strip())
        if a[:2] == ('status', '--porcelain'):
            return 0, (loose if '--untracked-files=all' in a else dirty)
        if a == ('rev-parse', 'HEAD'): return 0, SHA
        if a == ('rev-parse', '--abbrev-ref', 'HEAD'): return 0, branch
        if a[0] == 'fetch': return (0 if fetch_ok else 1), ''
        if a == ('rev-parse', 'origin/main'): return 0, remote
        return 1, ''
    g.calls = calls
    return g


def fake_export(sha, folder):
    """A small commit: emails importing a shared file, and _shared."""
    for rel, text in {'emails/index.ts': "import { runEmails } from './run.ts';\n",
                      'emails/run.ts': "import { call } from '../_shared/mail/send.ts';\nimport x from 'npm:@supabase/supabase-js@2';\n",
                      '_shared/mail/send.ts': 'export const call = 1;\n',
                      '_shared/wire/run.ts': 'export const w = 1;\n',
                      'reminders/index.ts': 'export {};\n'}.items():
        p = os.path.join(folder, 'supabase', 'functions', rel)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, 'w') as f: f.write(text)
    return folder


class Api:
    def __init__(self, verify_jwt=False, missing=False, version=7, bump=True, flip=False, list_fails=False, welcome_vj=True):
        self.calls, self.vj, self.missing, self.version, self.bump, self.flip, self.deployed = [], verify_jwt, missing, version, bump, flip, False
        self.list_fails, self.welcome_vj = list_fails, welcome_vj
    def get(self, path):
        self.calls.append(path)
        if path.endswith('/functions'):
            if self.list_fails and self.deployed:
                raise d.Failed('the API gave no answer after 3 tries (last: no answer (timed out))')
            return [{'slug': 'emails', 'version': self.version + (1 if self.deployed and self.bump else 0), 'verify_jwt': self.vj,
                     'status': 'ACTIVE', 'updated_at': 1796500000000},
                    {'slug': 'welcome', 'version': 3, 'verify_jwt': self.welcome_vj, 'status': 'ACTIVE', 'updated_at': 1796400000000}]
        if self.missing:
            raise d.Failed('HTTP 404 {"message":"Function not found, token ' + TOKEN + '"}')
        if self.missing is None:
            return {'slug': 'emails', 'version': self.version}
        vj = (not self.vj) if (self.flip and self.deployed) else self.vj
        return {'slug': 'emails', 'version': self.version + (1 if self.deployed and self.bump else 0), 'verify_jwt': vj}


class Cli:
    def __init__(self, api, code=0, say=''):
        self.calls, self.api, self.code, self.say = [], api, code, say
    def __call__(self, args, cwd):
        self.calls.append(list(args))
        if 'deploy' in args and self.code == 0:
            self.api.deployed = True
        return subprocess.CompletedProcess(args, self.code, stdout=self.say, stderr='')


def run(argv, git=None, api=None, cli=None, token=TOKEN):
    out = io.StringIO()
    api = api or Api()
    cli = cli if cli is not None else Cli(api)
    code = d.main(argv, out=out, _token_reader=lambda: token, _get=api.get, _cli=cli, _git=git or fake_git(),
                  _export=fake_export)
    return code, out.getvalue(), api, cli


# ---------- the pinned tool and the fixed lists ----------
want(re.fullmatch(r'supabase@\d+\.\d+\.\d+', d.CLI) is not None, f'the tool is pinned to one exact version ({d.CLI})')
folders = sorted(n for n in os.listdir(os.path.join(ROOT, 'supabase', 'functions'))
                 if os.path.isdir(os.path.join(ROOT, 'supabase', 'functions', n)) and n != '_shared')
want(sorted(d.FUNCTIONS) == folders, f'FUNCTIONS matches the folders: {folders}')
with open(os.path.join(ROOT, 'supabase', 'config.toml'), encoding='utf-8') as f:
    real = f.read()
try:
    real_cfg = d.read_config(real)
except d.Failed as e:
    real_cfg = {}
    want(False, f'supabase/config.toml reads: {e}')
want(sorted(real_cfg) == sorted(d.FUNCTIONS), f'supabase/config.toml holds exactly FUNCTIONS: {sorted(real_cfg)}')
want('secret' not in real.lower().replace('holds no secret', '').replace('its own secret', ''), 'the config names no secret')

# ---------- the strict config reader ----------
want(d.read_config(CONFIG) == {fn: fn in ('welcome', 'wire-admin') for fn in d.FUNCTIONS}, 'the reader reads the shape')
want(d.read_config('[functions.emails]\r\nverify_jwt=true\r\n') == {'emails': True}, 'CRLF and no spaces around = read')
for text, why in [('[functions.emails]\nverify_jwt = yes\n', 'a value that is not true/false'),
                  ('[functions.emails]\nverify_jwt = "true"\n', 'a quoted value'),
                  ('[functions.emails]\nverify_jwt = True\n', 'True'),
                  ('[functions.emails]\nverify_jwt = true\nimport_map = "x"\n', 'an unknown key'),
                  ('[functions.emails]\nverify_jwt = true\nverify_jwt = false\n', 'a key twice'),
                  ('[functions.emails]\nverify_jwt = true\n[functions.emails]\nverify_jwt = true\n', 'a table twice'),
                  ('[functions.nope]\nverify_jwt = true\n', 'a name not in FUNCTIONS'),
                  ('[functions._shared]\nverify_jwt = true\n', '_shared'),
                  ('verify_jwt = true\n', 'a key outside a table'),
                  ('[functions.emails]\n', 'a table with no verify_jwt'),
                  ('[functions]\nverify_jwt = true\n', 'another table'),
                  ('[api]\nport = 1\n', 'another table'),
                  ('[functions.emails]\nverify_jwt = true # on\n', 'a trailing comment'),
                  ('[functions.emails.extra]\nverify_jwt = true\n', 'a nested table'),
                  ('', 'an empty file')]:
    try:
        d.read_config(text)
        want(False, f'the reader refuses {why}')
    except d.Failed as e:
        want('config.toml' in str(e), f'the refusal names the file ({why}): {e}')
want('_shared' not in d.FUNCTIONS, '_shared is never a function')
want({d.STAGING, d.PRODUCTION} == {'qdybanmddwohqfnthvzb', 'wbxeqxogzdcguwahoqnp'}, 'the two refs')
want(d.deploy_args('emails', 'r', True, '/w') == ['functions', 'deploy', 'emails', '--use-api', '--remote=r', '--workdir', '/w', '--yes'],
     'deploy args with the sign-in check on')
want(d.deploy_args('emails', 'r', False, '/w')[-1] == '--no-verify-jwt', 'deploy args with the sign-in check off')

# ---------- refusals ----------
for argv, why in [(['emails'], 'no target'), (['emails', '--staging', '--production'], 'both targets'),
                  (['nope', '--staging'], 'an unknown function'), (['_shared', '--staging'], '_shared'),
                  (['../emails', '--staging'], 'a path'), (['emails', 'welcome', '--staging'], 'two functions'),
                  (['--list', 'emails', '--staging'], '--list with a function'), (['emails', '--staging', '--ref', 'x'], 'an unknown option')]:
    code, text, api, cli = run(argv)
    want(code != 0 and 'refused' in text and not api.calls and not cli.calls, f'refused: {why} ({text.strip()})')

for target in ('--staging', '--production'):
    code, text, api, cli = run(['emails', target], git=fake_git(dirty=' M docs/app/app.js'))
    want(code == 1 and 'changes' in text and not api.calls and not cli.calls, f'a dirty tree is refused on {target}')
    code, text, api, cli = run(['emails', target, '--dry-run'], git=fake_git(loose='?? supabase/functions/emails/new.ts'))
    want(code == 1 and 'changes' in text and not cli.calls, f'an untracked function file is refused on {target}')
code, text, api, cli = run(['emails', '--production'], git=fake_git(branch='cover-queue-leaves-emails'))
want(code == 1 and 'main only' in text and not cli.calls and not api.calls, 'production off main is refused')
code, text, api, cli = run(['emails', '--production'], git=fake_git(remote='b' * 40))
want(code == 1 and 'differs from origin/main' in text and not cli.calls, 'production when main differs from origin/main is refused')
code, text, api, cli = run(['emails', '--production'], git=fake_git(fetch_ok=False))
want(code == 1 and 'fetch' in text and not cli.calls, 'production when the fetch fails is refused')
g = fake_git(branch='some-branch')
code, text, api, cli = run(['emails', '--staging', '--dry-run'], git=g)
want(code == 0 and not any(c[0] == 'fetch' for c in g.calls), 'staging takes any clean commit, with no fetch')

for how, api in (('missing', Api(missing=True)), ('not in the answer', Api(missing=None))):
    code, text, api, cli = run(['emails', '--staging'], api=api)
    want(code == 1 and 'sign-in check' in text and not cli.calls, f'refused when the sign-in check can\'t be read ({how})')
    want(TOKEN not in text, f'the token is scrubbed from a refusal ({how})')
code, text, api, cli = run(['emails', '--staging'], token=None)
want(code == 1 and 'security add-generic-password' in text and not api.calls and not cli.calls, 'no token: a plain line, nothing sent')

# ---------- dry run ----------
code, text, api, cli = run(['emails', '--staging', '--dry-run'])
want(code == 0 and not cli.calls, '--dry-run never runs the tool')
want(all(p.startswith('/v1/projects/qdybanmddwohqfnthvzb/functions/') for p in api.calls), '--dry-run only reads')
want('emails/index.ts' in text and 'emails/run.ts' in text and '_shared/mail/send.ts' in text and '_shared/wire/run.ts' not in text
     and 'reminders' not in text.split('would run')[0], f'--dry-run lists the function and what it imports, by name: {text}')
want(re.search(r'emails/index\.ts [0-9a-f]{32}', text) is not None, '--dry-run gives each file\'s md5')
want('import { runEmails }' not in text and 'export const call' not in text, '--dry-run never prints the source')
want('verify_jwt=false' in text and 'nothing sent' in text, '--dry-run says the sign-in check and that nothing was sent')
want('from supabase/config.toml' in text, f'--dry-run says the value is the config\'s: {text}')
code, text, api, cli = run(['emails', '--staging', '--dry-run'], git=fake_git(cfg=config(emails=True)), api=Api(verify_jwt=True))
want(code == 0 and 'verify_jwt=true' in text and '--no-verify-jwt' not in text, f'--dry-run shows the config\'s true: {text}')

# ---------- deploy (stand-ins) ----------
STAMP = r'\d{4}-\d{2}-\d{2} \d{2}:\d{2} UTC'
for vj in (False, True):
    api = Api(verify_jwt=vj)
    code, text, api, cli = run(['emails', '--staging'], git=fake_git(cfg=config(emails=vj)), api=api)
    args = cli.calls[0] if cli.calls else []
    want(code == 0 and len(cli.calls) == 1 and args[:4] == ['functions', 'deploy', 'emails', '--use-api']
         and '--remote=qdybanmddwohqfnthvzb' in args and (('--no-verify-jwt' in args) == (not vj)), f'deploy sends the config\'s verify_jwt={vj}: {args}')
    want(all(TOKEN not in a for a in args), 'the token is never in the tool\'s arguments')
    rest = ', '.join(f'{fn}={8 if fn == "emails" else 3 if fn == "welcome" else "none"}' for fn in d.FUNCTIONS)
    want(re.search(rf'^- \*\*{STAMP}, DEPLOYED to staging from `aaaaaaa`: `emails` version=8, verify_jwt={str(vj).lower()}\.\*\* '
                   rf'Now on staging: {re.escape(rest)}\.$', text, re.M) is not None, f'the board-ready line: {text}')
# the target differs from the config: refused, one line naming the function and both values, nothing deployed
for cfg_vj, target_vj in ((False, True), (True, False)):
    code, text, api, cli = run(['emails', '--staging'], git=fake_git(cfg=config(emails=cfg_vj)), api=Api(verify_jwt=target_vj))
    want(code == 1 and not cli.calls and len(text.strip().splitlines()) == 1 and 'refused' in text and 'emails' in text
         and f'verify_jwt={str(target_vj).lower()} on staging' in text and f'{str(cfg_vj).lower()} in supabase/config.toml' in text,
         f'refused when the target ({target_vj}) differs from the config ({cfg_vj}): {text}')
    code, text, api, cli = run(['emails', '--staging', '--dry-run'], git=fake_git(cfg=config(emails=cfg_vj)), api=Api(verify_jwt=target_vj))
    want(code == 1 and 'refused' in text and not cli.calls, f'--dry-run refuses the same: {text}')
# the config missing, odd, or without the function
for cfg, why in ((None, 'missing'), ('[functions.emails]\nverify_jwt = maybe\n', 'unreadable'),
                 ('[functions.welcome]\nverify_jwt = true\n', 'without the function')):
    code, text, api, cli = run(['emails', '--staging'], git=fake_git(cfg=cfg))
    want(code == 1 and 'refused' in text and 'config.toml' in text and not cli.calls, f'refused when the config is {why}: {text}')
    code, text, api, cli = run(['emails', '--staging', '--dry-run'], git=fake_git(cfg=cfg))
    want(code == 1 and 'config.toml' in text, f'--dry-run refused when the config is {why}: {text}')
# --record: under `## Backend` when there is exactly one, else at the end; a new file is made; other text untouched
BOARD = '# Status\n\n## Messages\n- hello é\n\n## Backend\n- **older entry**\n\n## Design\n- x\n'
with tempfile.TemporaryDirectory() as t:
    rec = os.path.join(t, 'Status.md')
    with open(rec, 'w', encoding='utf-8') as f: f.write(BOARD)
    code, text, api, cli = run(['emails', '--staging', '--record', rec])
    with open(rec, encoding='utf-8') as f: got = f.read()
    line = text.strip().splitlines()[0]
    want(code == 0 and line.startswith('- **') and got == BOARD.replace('## Backend\n', '## Backend\n' + line + '\n'),
         f'--record puts the line directly under ## Backend and changes nothing else: {got!r}')
    want('record written' in text, f'--record says it wrote: {text}')
    want(TOKEN not in got, 'the token is never in the record')
    two = BOARD + '\n## Backend\n'
    with open(rec, 'w', encoding='utf-8') as f: f.write(two)
    code, text, api, cli = run(['emails', '--staging', '--record', rec])
    with open(rec, encoding='utf-8') as f: got = f.read()
    want(code == 0 and got.startswith(two) and got[len(two):].startswith('- **') and got.endswith('\n') and got.count('\n') == two.count('\n') + 1,
         f'two ## Backend lines: the line is appended: {got[-200:]!r}')
    nonl = '# no newline at the end'
    with open(rec, 'w', encoding='utf-8') as f: f.write(nonl)
    code, text, api, cli = run(['emails', '--staging', '--record', rec])
    with open(rec, encoding='utf-8') as f: got = f.read()
    want(code == 0 and got.startswith(nonl + '\n- **') and got.count('\n') == 2, f'no ## Backend: appended on a line of its own: {got!r}')
    # written through a temporary file in the same folder and os.replace: a crash mid-write leaves the board whole
    with open(rec, 'w', encoding='utf-8') as f: f.write(BOARD)
    os.chmod(rec, 0o640)
    real_replace, seen_tmp = os.replace, []
    def broken_replace(src, dst):
        seen_tmp.append((os.path.dirname(src), open(src, encoding='utf-8').read(), oct(os.stat(src).st_mode & 0o777)))
        raise OSError('disk gone')
    os.replace = broken_replace
    try:
        code, text, api, cli = run(['emails', '--staging', '--record', rec])
    finally:
        os.replace = real_replace
    with open(rec, encoding='utf-8') as f: got = f.read()
    want(code == 1 and got == BOARD and 'record not written' in text and seen_tmp and seen_tmp[0][0] == os.path.dirname(rec)
         and '## Backend\n- **' in seen_tmp[0][1] and seen_tmp[0][2] == '0o640', f'a failed replace leaves the board whole: {seen_tmp} {text}')
    want(sorted(os.listdir(t)) == ['Status.md'], f'no temporary file is left behind: {os.listdir(t)}')
    code, text, api, cli = run(['emails', '--staging', '--record', rec])
    want(code == 0 and oct(os.stat(rec).st_mode & 0o777) == '0o640', 'the board keeps its permissions')
    with open(rec, 'w', encoding='utf-8') as f: f.write(BOARD)
    new_file = os.path.join(t, 'new.md')
    code, text, api, cli = run(['emails', '--staging', '--record', new_file])
    want(code == 0 and open(new_file, encoding='utf-8').read().startswith('- **'), 'a record file that doesn\'t exist is made')
    # unwritable: the deploy has happened, so the line is printed, the record is said not written, exit non-zero
    bad = os.path.join(t, 'no-such-folder', 'Status.md')
    code, text, api, cli = run(['emails', '--staging', '--record', bad])
    want(code == 1 and len(cli.calls) == 1 and text.startswith('- **') and 'record not written' in text, f'an unwritable record: {text}')
    # the read of the other versions fails: the same
    with open(rec, 'w', encoding='utf-8') as f: f.write(BOARD)
    code, text, api, cli = run(['emails', '--staging', '--record', rec], api=Api(list_fails=True))
    with open(rec, encoding='utf-8') as f: got = f.read()
    want(code == 1 and len(cli.calls) == 1 and text.startswith('- **') and 'record not written' in text and got == BOARD,
         f'the list read fails: line printed, record not written: {text}')
    code, text, api, cli = run(['emails', '--staging'], api=Api(list_fails=True))
    want(code == 1 and text.startswith('- **') and 'could not be read' in text, f'no --record and the list read fails: {text}')
api = Api(flip=True)
code, text, api, cli = run(['emails', '--staging'], api=api)
want(code == 1 and 'WARNING' in text, 'a deploy that changed verify_jwt is reported and fails')
api = Api()
code, text, api, cli = run(['emails', '--staging'], api=api, cli=Cli(api, code=1, say=f'Error: unauthorized for token {TOKEN}'))
want(code == 1 and 'deploy failed' in text and TOKEN not in text and '[token hidden]' in text, f'a failed deploy is one scrubbed line: {text}')

# ---------- list ----------
code, text, api, cli = run(['--list', '--staging'])
want(code == 0 and not cli.calls and api.calls == ['/v1/projects/qdybanmddwohqfnthvzb/functions'], '--list reads the one list')
want('emails version=7 verify_jwt=false' in text and '2 functions on staging' in text, f'--list prints name, version, verify_jwt: {text}')
want('DIFFERS' not in text, f'--list marks nothing when the target matches the config: {text}')
code, text, api, cli = run(['--list', '--staging'], api=Api(verify_jwt=True))
want(code == 0 and re.search(r'^emails .*DIFFERS from supabase/config.toml \(false\)', text, re.M) and text.count('DIFFERS') == 1,
     f'--list marks a function whose target value differs from the config: {text}')
code, text, api, cli = run(['--list', '--staging'], git=fake_git(cfg=None))
want(code == 1 and 'emails version=7' in text and 'config.toml' in text, f'--list without a config still lists, says so and fails: {text}')
code, text, api, cli = run(['--list', '--production'])
want(api.calls == ['/v1/projects/wbxeqxogzdcguwahoqnp/functions'], '--list --production asks production')

# placeholder words: refused for both targets, a dry run too, and only for a function that holds the file
def marked_export(sha, folder):
    real_export(sha, folder)
    with open(os.path.join(folder, 'supabase', 'functions', 'emails', 'run.ts'), 'a') as f: f.write('// ' + d.NOT_FINAL + ': x\n')
    return folder
real_export, fake_export = fake_export, marked_export
for args in (['emails', '--staging'], ['emails', '--staging', '--dry-run'], ['emails', '--production'], ['emails', '--production', '--dry-run']):
    code, text, api, cli = run(args)
    want(code == 1 and 'the words in emails/run.ts are placeholders' in text and cli.calls == [], f'placeholder words refused ({" ".join(args)}): {text[:200]}')
fake_export = real_export

# the tool's environment: an allowlist plus the token, whatever the parent's environment holds
HOSTILE = {'SUPABASE_CLI_BINARY_OVERRIDE': '/tmp/evil', 'SUPABASE_PROFILE': 'elsewhere', 'NODE_OPTIONS': '--require /tmp/evil.js',
           'npm_config_registry': 'https://registry.evil.invalid', 'HTTPS_PROXY': 'http://proxy.evil.invalid:8080',
           'SUPABASE_TRACE_FILE': '/tmp/trace', 'https_proxy': 'http://proxy.evil.invalid:8080', 'SUPABASE_CA_SKIP_VERIFY': 'true'}
saved = dict(os.environ)
try:
    os.environ.update(HOSTILE)
    env = d.cli_env(TOKEN)
finally:
    os.environ.clear(); os.environ.update(saved)
leaked = sorted(k for k in HOSTILE if k in env)
want(not leaked, f'no hostile variable reaches the tool: {leaked}')
extra = sorted(set(env) - {'PATH', 'HOME', 'TMPDIR', 'LANG', 'LC_ALL', 'USER', 'SUPABASE_ACCESS_TOKEN'})
want(not extra, f'the tool\'s environment holds only allowlisted names and the token: {extra}')
want(env.get('SUPABASE_ACCESS_TOKEN') == TOKEN and 'PATH' in env, 'the tool still gets the token and PATH')
# the API opener, made with proxy variables set: it still goes straight to the API
import importlib.util, urllib.request
saved = dict(os.environ)
try:
    os.environ.update({'HTTPS_PROXY': 'http://proxy.evil.invalid:8080', 'https_proxy': 'http://proxy.evil.invalid:8080'})
    spec = importlib.util.spec_from_file_location('deploy_functions_fresh', d.__file__)
    fresh = importlib.util.module_from_spec(spec); spec.loader.exec_module(fresh)
finally:
    os.environ.clear(); os.environ.update(saved)
proxied = [h.proxies for h in fresh.OPENER.handlers if isinstance(h, urllib.request.ProxyHandler) and h.proxies]
want(not proxied, f'the API opener ignores proxy variables: {proxied}')

# ---------- the token: environment only, Keychain stand-in ----------
env = d.cli_env(TOKEN)
want(env.get('SUPABASE_ACCESS_TOKEN') == TOKEN and d.TOKEN_ENV not in env, 'the tool gets the token in its environment')
seen = []
def fake_security(cmd, **kw):
    seen.append(cmd)
    return subprocess.CompletedProcess(cmd, 0, stdout=TOKEN + '\n', stderr='')
want(d.read_token(env={}, run=fake_security) == TOKEN and seen and seen[0][:2] == ['security', 'find-generic-password']
     and TOKEN not in ' '.join(seen[0]), 'the Keychain is read by service name, the token never on its command line')
want(d.read_token(env={d.TOKEN_ENV: 'from-env'}, run=lambda *a, **k: 1 / 0) == 'from-env', 'FS_SUPABASE_TOKEN is read first')
want(d.read_token(env={}, run=lambda c, **k: subprocess.CompletedProcess(c, 44, stdout='', stderr='not found')) is None, 'no Keychain item: None')
try:
    d.api_get('/v1/projects/someoneelse/functions', TOKEN)
    want(False, 'the API refuses another project')
except d.Failed as e:
    want('two projects' in str(e), 'the API refuses another project')
src = open(os.path.join(ROOT, 'tools', 'deploy_functions.py')).read()
want('@latest' not in src and src.count("'npx', '--yes', CLI") == 1 and not re.search(r'supabase@[\^~><=x*]', src), 'npx runs only the pinned CLI, never @latest or a range')

# the real export of this commit (git archive), into a folder that doesn't exist yet
with tempfile.TemporaryDirectory() as t:
    sha = subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=ROOT, capture_output=True, text=True).stdout.strip()
    base = d.export_commit(sha, os.path.join(t, 'repo'))
    fs = d.files_of('emails', base)
    want('emails/index.ts' in fs and '_shared/mail/send.ts' in fs and not any(f.startswith('reminders/') for f in fs), f'the real export: {fs}')
    want(not os.path.exists(os.path.join(base, 'supabase', 'config.toml')), 'the config is never in the folder handed to the tool')
    code, text = d.git('show', sha + ':supabase/config.toml')
    want(code == 0 and d.read_config(text) == real_cfg, 'the commit\'s config reads as the file does')

print('errors:', errors)
sys.exit(1 if errors else 0)
