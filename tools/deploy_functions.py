"""Deploys one edge function from the repo's files to staging or production, from Tim's Mac, so a function's source
never passes through an agent (ticket 60, 16 Dec 2026).

  python3 tools/deploy_functions.py --list --staging|--production
      each deployed function's name, version, sign-in check (verify_jwt) and last update. Reads only.
  python3 tools/deploy_functions.py <function> --staging|--production --dry-run
      what a deploy would send: function, target, commit, sign-in check, and each file by name and md5. Sends nothing.
  python3 tools/deploy_functions.py --diff <function> --staging|--production
      fetches the deployed source and says, by file name and md5 only, whether it differs from the commit's. Exits 0
      when it compared (same or different), 1 when it couldn't.
  python3 tools/deploy_functions.py <function> --staging|--production [--record <path>]
      deploys it, then prints one line (function, target, commit, the version deployed, sign-in check) and appends
      that line to <path> when --record is given. Never the source.

The files deployed are the commit's (`git archive HEAD supabase/functions`, unpacked in a temporary folder), never the
working tree's. The deploy runs the Supabase command-line tool at one pinned version through npx, with --use-api (the
bundle is made by Supabase, no Docker) and --remote=<ref>. The sign-in check setting is never changed by a deploy: the
script reads the function's current verify_jwt from the target first and deploys with the same value, and refuses
if it can't read it (a function not yet on the target included; that first deploy is done by hand).

It refuses: a function not in FUNCTIONS (`_shared` is never one); both or neither of --staging and --production; a
tree with changed tracked files, or untracked files under supabase/functions/ (for both targets); and for production,
anything but a `main` that equals `origin/main` after a fetch. Staging takes any clean commit, so a branch can be tried
there before it's merged. The two project refs are fixed below; no option takes another address.

The token is a Supabase access token, scoped to this project (Edge Functions read and write; Projects and
Development branches read). It lives in the Mac's Keychain, item `fs-supabase-token`, and nowhere else. Store it once
with
  security add-generic-password -a "$USER" -s fs-supabase-token -w
which asks for the value without showing it. FS_SUPABASE_TOKEN is read first, for an automated runner; never typed
into a shell. The token is never printed, logged, written to a file or put on a command line: the tool gets it as
SUPABASE_ACCESS_TOKEN in an environment built from a short list (CLI_ENV) and nothing else, and everything printed
is scrubbed of it. The API calls ignore proxy variables and refuse a redirect, so the token goes to api.supabase.com
only.
"""
import hashlib, json, os, re, shutil, socket, subprocess, sys, tarfile, tempfile, time
import urllib.error, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

STAGING = 'qdybanmddwohqfnthvzb'       # the Supabase branch `staging`
PRODUCTION = 'wbxeqxogzdcguwahoqnp'
TARGETS = {'--staging': ('staging', STAGING), '--production': ('production', PRODUCTION)}
API = 'https://api.supabase.com'
CLI = 'supabase@3.6.0'                 # one exact version; never `latest` or a range
FUNCTIONS = ('account-delete', 'email-stop', 'emails', 'ops-check', 'reminders', 'resend-webhook', 'welcome',
             'wire-admin', 'wire-images', 'wire-inbound', 'wire-process')
TOKEN_SERVICE = 'fs-supabase-token'
TOKEN_ENV = 'FS_SUPABASE_TOKEN'
TRIES = 3
TIMEOUT = 60
NO_TOKEN = ('No Supabase access token. Store it once with: security add-generic-password -a "$USER" -s fs-supabase-token -w'
            ' (it asks for the token without showing it).')


class Failed(Exception):
    """A plain one-line reason to stop."""


class Retry(Exception):
    """A try that may work if made again."""


def read_token(env=None, run=subprocess.run):
    """The token (see the docstring at the top), else from the Keychain; None if neither has it. Never prints it."""
    env = os.environ if env is None else env
    t = (env.get(TOKEN_ENV) or '').strip()
    if t:
        return t
    try:
        r = run(['security', 'find-generic-password', '-s', TOKEN_SERVICE, '-w'], capture_output=True, text=True)
    except (FileNotFoundError, OSError):
        return None
    t = (r.stdout or '').strip() if r.returncode == 0 else ''
    return t or None


class Scrubbed:
    """Where the script prints: every line goes through the token scrub, whatever an answer put in it."""
    def __init__(self, out):
        self.out, self.token = out, None

    def write(self, text):
        text = str(text)
        if self.token:
            text = text.replace(self.token, '[token hidden]')
        return self.out.write(text)

    def flush(self):
        getattr(self.out, 'flush', lambda: None)()


def scrub(text, token):
    text = str(text)
    return text.replace(token, '[token hidden]') if token else text


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """Every redirect is a plain failure: urllib's own handler would carry the Authorization header on."""
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise Failed(f'refused: the API answered with a redirect (HTTP {code}); the token is never sent on')


# An empty ProxyHandler: proxy variables are ignored, so the token goes straight to api.supabase.com.
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)


def api_get(path, token, timeout=TIMEOUT, sleep=time.sleep):
    """GET one Management API path, tried up to TRIES times when there's no answer or the server broke."""
    if not path.startswith('/v1/projects/' + STAGING + '/') and not path.startswith('/v1/projects/' + PRODUCTION + '/'):
        raise Failed('refused: the API is asked about our two projects only')
    last = None
    for i in range(TRIES):
        if i:
            sleep(2 * i)
        req = urllib.request.Request(API + path, method='GET',
                                     headers={'Authorization': 'Bearer ' + token, 'Accept': 'application/json',
                                              'User-Agent': 'fs-deploy-functions'})
        try:
            with OPENER.open(req, timeout=timeout) as r:
                raw = r.read()
            return json.loads(raw or b'null')
        except urllib.error.HTTPError as e:
            if 300 <= e.code < 400:
                raise Failed(f'refused: the API answered with a redirect (HTTP {e.code}); the token is never sent on')
            try:
                body = (e.read() or b'').decode('utf-8', 'replace')
            except OSError:
                body = ''
            line = scrub(f'HTTP {e.code} {body}'.strip(), token)[:300]
            if e.code >= 500 or e.code == 429:
                last = line
                continue
            raise Failed(line)
        except (socket.timeout, TimeoutError):
            last = 'no answer (timed out)'
        except urllib.error.URLError as e:
            last = scrub(f'no answer ({e.reason})', token)[:200]
        except ValueError:
            last = 'an answer that is not JSON'
        except (ConnectionError, OSError) as e:
            last = f'no answer ({e.__class__.__name__})'
    raise Failed(f'the API gave no answer after {TRIES} tries (last: {last})')


def git(*a):
    r = subprocess.run(['git', *a], cwd=ROOT, capture_output=True, text=True)
    return r.returncode, r.stdout.strip()


def source_check(target, git=git):
    """The commit to deploy from, or Failed. Both targets: no changed tracked files, no untracked files under
    supabase/functions/. Production: on `main`, equal to `origin/main` after a fetch."""
    code, dirty = git('status', '--porcelain', '--untracked-files=no')
    if code != 0:
        raise Failed('refused: git status failed')
    code2, loose = git('status', '--porcelain', '--untracked-files=all', '--', 'supabase/functions')
    if dirty or loose or code2 != 0:
        raise Failed('refused: the tree has changes; commit or set them aside first')
    code, sha = git('rev-parse', 'HEAD')
    if code != 0 or not re.fullmatch(r'[0-9a-f]{40}', sha):
        raise Failed('refused: no commit to deploy from')
    if target == 'production':
        code, branch = git('rev-parse', '--abbrev-ref', 'HEAD')
        if branch != 'main':
            raise Failed(f'refused: production deploys from main only (this is {branch or "no branch"})')
        code, _ = git('fetch', '--quiet', 'origin', 'main')
        if code != 0:
            raise Failed('refused: could not fetch origin/main to compare')
        code, remote = git('rev-parse', 'origin/main')
        if code != 0 or remote != sha:
            raise Failed('refused: main differs from origin/main; pull (or push through a pull request) first')
    return sha


def export_commit(sha, folder):
    """The commit's supabase/functions/ unpacked into `folder` (so folder/supabase/functions/...)."""
    os.makedirs(folder, exist_ok=True)
    tar = os.path.join(folder, 'functions.tar')
    r = subprocess.run(['git', 'archive', '--format=tar', '-o', tar, sha, 'supabase/functions'], cwd=ROOT,
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise Failed('git archive failed')
    with tarfile.open(tar) as t:
        for m in t.getmembers():
            if not (m.isfile() or m.isdir()) or m.name.startswith('/') or '..' in m.name.split('/'):
                raise Failed(f'refused: an odd entry in the archive ({m.name})')
        try:
            t.extractall(folder, filter='data')
        except TypeError:          # a Python without extraction filters (the checks above stand in)
            t.extractall(folder)
    os.remove(tar)
    return folder


IMPORT = re.compile(r'''(?:\bfrom\s*|\bimport\s*\(?\s*)['"](\.{1,2}/[^'"]+)['"]''')


def files_of(fn, base):
    """The function's own files plus every local file it imports, as paths relative to base/supabase/functions."""
    root = os.path.join(base, 'supabase', 'functions')
    seen, todo = set(), []
    for dirpath, _, names in os.walk(os.path.join(root, fn)):
        for n in names:
            todo.append(os.path.relpath(os.path.join(dirpath, n), root))
    while todo:
        rel = todo.pop()
        if rel in seen:
            continue
        seen.add(rel)
        path = os.path.join(root, rel)
        if not os.path.isfile(path):
            raise Failed(f'refused: {rel} is imported but not in the commit')
        if rel.endswith(('.ts', '.js', '.mjs', '.tsx')):
            with open(path, encoding='utf-8') as f:
                for m in IMPORT.finditer(f.read()):
                    nxt = os.path.normpath(os.path.join(os.path.dirname(rel), m.group(1)))
                    if nxt.startswith('..'):
                        raise Failed(f'refused: {rel} imports from outside supabase/functions')
                    todo.append(nxt)
    return sorted(seen)


def md5_file(path):
    with open(path, 'rb') as f:
        return hashlib.md5(f.read()).hexdigest()


# The tool's whole environment: these names from ours, plus the token. Nothing else is copied: the tool, npx and Node
# read variables that could send the token elsewhere or run another program with it (SUPABASE_*, npm_config_*,
# NODE_*, the *_PROXY ones).
CLI_ENV = ('PATH', 'HOME', 'TMPDIR', 'LANG', 'LC_ALL', 'USER')


def cli_env(token):
    env = {k: os.environ[k] for k in CLI_ENV if k in os.environ}
    env['SUPABASE_ACCESS_TOKEN'] = token
    return env


def run_cli(args, token, cwd):
    """The pinned tool through npx; the token only in its environment."""
    cmd = ['npx', '--yes', CLI, *args]
    try:
        return subprocess.run(cmd, cwd=cwd, env=cli_env(token), capture_output=True, text=True, timeout=600)
    except FileNotFoundError:
        raise Failed('npx not found (Node 22 is in ~/.local/bin on the Mac)')
    except subprocess.TimeoutExpired:
        raise Failed('the Supabase tool gave no answer in 10 minutes')


def deploy_args(fn, ref, verify_jwt, workdir):
    a = ['functions', 'deploy', fn, '--use-api', f'--remote={ref}', '--workdir', workdir, '--yes']
    if not verify_jwt:
        a.append('--no-verify-jwt')
    return a


def stamp(v):
    if isinstance(v, (int, float)):
        return time.strftime('%Y-%m-%d %H:%M:%SZ', time.gmtime(v / 1000 if v > 1e11 else v))
    return str(v)


def current(fn, ref, get):
    """The deployed function's details, or Failed when its sign-in check setting can't be read."""
    try:
        f = get(f'/v1/projects/{ref}/functions/{fn}')
    except Failed as e:
        raise Failed(f'refused: could not read {fn}\'s sign-in check setting on the target ({e})')
    if not isinstance(f, dict) or not isinstance(f.get('verify_jwt'), bool):
        raise Failed(f'refused: could not read {fn}\'s sign-in check setting on the target')
    return f


def tail(text, token, n=6):
    lines = [ln for ln in scrub(text or '', token).splitlines() if ln.strip()]
    return ' | '.join(lines[-n:])[:600]


USAGE = __doc__.split('\n\n')[1]


def parse(argv):
    o = {'list': False, 'diff': False, 'dry': False, 'record': None, 'fn': None, 'target': None}
    targets = [a for a in argv if a in TARGETS]
    if len(targets) != 1:
        raise Failed('refused: give exactly one of --staging and --production')
    o['target'], o['ref'] = TARGETS[targets[0]]
    rest, i = [], 0
    while i < len(argv):
        a = argv[i]
        if a in TARGETS:
            pass
        elif a == '--list':
            o['list'] = True
        elif a == '--diff':
            o['diff'] = True
        elif a == '--dry-run':
            o['dry'] = True
        elif a == '--record':
            if i + 1 >= len(argv):
                raise Failed('refused: --record needs a path')
            o['record'] = argv[i + 1]; i += 1
        elif a.startswith('-'):
            raise Failed(f'refused: unknown option {a}')
        else:
            rest.append(a)
        i += 1
    if o['list']:
        if rest or o['diff'] or o['dry'] or o['record']:
            raise Failed('refused: --list takes only a target')
        return o
    if len(rest) != 1:
        raise Failed('refused: name one function')
    if rest[0] not in FUNCTIONS:
        raise Failed(f'refused: {rest[0]!r} is not one of the functions ({", ".join(FUNCTIONS)})')
    o['fn'] = rest[0]
    if o['diff'] and (o['dry'] or o['record']):
        raise Failed('refused: --diff takes a function and a target only')
    return o


def main(argv, out=None, _token_reader=read_token, _get=None, _cli=None, _git=git, _export=export_commit):
    """The command. The underscored arguments are for tools/deploy_functions_check.py only (stand-ins for the
    Keychain, the API, the tool and git); the command line can't reach them."""
    out = Scrubbed(out or sys.stdout)
    if not argv or argv[0] in ('-h', '--help'):
        print(USAGE, file=out); return 2
    tmp = None
    try:
        o = parse(argv)
        fn, target, ref = o['fn'], o['target'], o['ref']
        sha = None
        if not o['list'] and not o['diff']:
            sha = source_check(target, _git)
        token = _token_reader()
        if not token:
            print(NO_TOKEN, file=out); return 1
        out.token = token
        get = _get or (lambda path: api_get(path, token))
        cli = _cli or (lambda args, cwd: run_cli(args, token, cwd))

        if o['list']:
            fs = get(f'/v1/projects/{ref}/functions')
            if not isinstance(fs, list):
                raise Failed('the API answered the list with something that is not a list')
            for f in sorted(fs, key=lambda f: str(f.get('slug', ''))):
                print(f'{f.get("slug")} version={f.get("version")} verify_jwt={str(f.get("verify_jwt")).lower()} '
                      f'status={f.get("status")} updated={stamp(f.get("updated_at"))}', file=out)
            print(f'{len(fs)} functions on {target}', file=out)
            return 0

        tmp = tempfile.mkdtemp(prefix='fs-deploy-')
        if o['diff']:
            code, sha = _git('rev-parse', 'HEAD')
            repo = _export(sha, os.path.join(tmp, 'repo'))
            mine = {rel: md5_file(os.path.join(repo, 'supabase', 'functions', rel)) for rel in files_of(fn, repo)}
            down = os.path.join(tmp, 'deployed')
            os.makedirs(os.path.join(down, 'supabase', 'functions'))
            r = cli(['functions', 'download', fn, '--use-api', f'--remote={ref}', '--workdir', down, '--yes'], down)
            if r.returncode != 0:
                raise Failed(f'could not fetch the deployed source: {tail((r.stdout or "") + (r.stderr or ""), token)}')
            theirs = {}
            droot = os.path.join(down, 'supabase', 'functions')
            for dirpath, _, names in os.walk(droot):
                for n in names:
                    p = os.path.join(dirpath, n)
                    theirs[os.path.relpath(p, droot)] = md5_file(p)
            same = 0
            for rel in sorted(set(mine) | set(theirs)):
                if rel in mine and rel in theirs:
                    if mine[rel] == theirs[rel]:
                        same += 1
                    else:
                        print(f'differs {rel} repo={mine[rel]} deployed={theirs[rel]}', file=out)
                elif rel in mine:
                    print(f'only in the repo {rel} {mine[rel]}', file=out)
                else:
                    print(f'only deployed {rel} {theirs[rel]}', file=out)
            verdict = 'the same' if same == len(mine) == len(theirs) else 'different'
            print(f'{fn} on {target} vs commit {sha[:7]}: {verdict} ({same} of {len(mine)} repo files match, '
                  f'{len(theirs)} deployed files)', file=out)
            return 0                  # a difference is an answer, not an error; a failure to compare exits 1

        before = current(fn, ref, get)
        vj = before['verify_jwt']
        repo = _export(sha, os.path.join(tmp, 'repo'))
        files = files_of(fn, repo)
        if o['dry']:
            print(f'dry run: {fn} to {target} ({ref}) from commit {sha[:7]}, verify_jwt={str(vj).lower()} '
                  f'(deployed version {before.get("version")})', file=out)
            for rel in files:
                print(f'  {rel} {md5_file(os.path.join(repo, "supabase", "functions", rel))}', file=out)
            print(f'would run: npx --yes {CLI} {" ".join(deploy_args(fn, "<ref>", vj, "<commit folder>"))}', file=out)
            print(f'{len(files)} files; nothing sent', file=out)
            return 0
        r = cli(deploy_args(fn, ref, vj, repo), repo)
        if r.returncode != 0:
            raise Failed(f'deploy failed: {tail((r.stdout or "") + (r.stderr or ""), token)}')
        after = current(fn, ref, get)
        line = (f'{fn} {target} {sha[:7]} version={after.get("version")} verify_jwt={str(after["verify_jwt"]).lower()} '
                f'at={time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}')
        if after['verify_jwt'] != vj:
            line += f' WARNING: verify_jwt was {str(vj).lower()} before'
        print(line, file=out)
        if o['record']:
            with open(o['record'], 'a', encoding='utf-8') as f:
                f.write(line + '\n')
        return 0 if after['verify_jwt'] == vj else 1
    except Failed as e:
        print(str(e), file=out); return 1
    finally:
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
