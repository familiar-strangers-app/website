"""tools/deploy_functions.py with no network, no Keychain and no real token: stand-ins replace the Keychain, the
Management API, the Supabase tool and git. Cases: a dirty tree refused (both targets); production refused off main,
when main differs from origin/main, or when the fetch fails; an unknown function and `_shared` refused; a deploy
refused when the sign-in check setting can't be read; both or neither target refused; --dry-run sends nothing; a
deploy keeps verify_jwt as it was and records one line; the token never in argv or in what it prints, only in the
tool's environment; one exact pinned tool version; FUNCTIONS matches the folders. Ends 'errors: []'."""
import io, os, re, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import deploy_functions as d

errors = []
def want(cond, what):
    if not cond: errors.append(what)

TOKEN = 'sbp_TESTONLY_not_a_real_token_5c1e0b'
SHA = 'a' * 40


def fake_git(dirty='', loose='', branch='main', remote=SHA, fetch_ok=True):
    calls = []
    def g(*a):
        calls.append(a)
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
    def __init__(self, verify_jwt=False, missing=False, version=7, bump=True, flip=False):
        self.calls, self.vj, self.missing, self.version, self.bump, self.flip, self.deployed = [], verify_jwt, missing, version, bump, flip, False
    def get(self, path):
        self.calls.append(path)
        if path.endswith('/functions'):
            return [{'slug': 'emails', 'version': self.version, 'verify_jwt': self.vj, 'status': 'ACTIVE', 'updated_at': 1796500000000},
                    {'slug': 'welcome', 'version': 3, 'verify_jwt': True, 'status': 'ACTIVE', 'updated_at': 1796400000000}]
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

# ---------- deploy (stand-ins) ----------
with tempfile.TemporaryDirectory() as t:
    rec = os.path.join(t, 'deploys.txt')
    for vj in (False, True):
        api = Api(verify_jwt=vj)
        code, text, api, cli = run(['emails', '--staging', '--record', rec], api=api)
        args = cli.calls[0] if cli.calls else []
        want(code == 0 and len(cli.calls) == 1 and args[:4] == ['functions', 'deploy', 'emails', '--use-api']
             and '--remote=qdybanmddwohqfnthvzb' in args and (('--no-verify-jwt' in args) == (not vj)), f'deploy keeps verify_jwt={vj}: {args}')
        want(re.search(rf'^emails staging aaaaaaa version=8 verify_jwt={str(vj).lower()} at=', text, re.M) is not None, f'the deploy line: {text}')
        want(all(TOKEN not in a for a in args), 'the token is never in the tool\'s arguments')
    with open(rec) as f:
        lines = f.read().splitlines()
    want(len(lines) == 2 and all(ln.startswith('emails staging aaaaaaa version=8') for ln in lines), f'--record appends one line per deploy: {lines}')
    want(TOKEN not in open(rec).read(), 'the token is never in the record')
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
code, text, api, cli = run(['--list', '--production'])
want(api.calls == ['/v1/projects/wbxeqxogzdcguwahoqnp/functions'], '--list --production asks production')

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

print('errors:', errors)
sys.exit(1 if errors else 0)
