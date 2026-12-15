"""Stores built SQL blocks on staging, from Tim's Mac, without the text passing through an agent (ticket 54, 15 Dec 2026).

  python3 tools/staging_send.py <name>=<file> [<name>=<file> ...]   store each file under its name, then check it
  python3 tools/staging_send.py --suite [--only a,b] [--max-kb N]   build the whole rolled-back suite and store it
  python3 tools/staging_send.py --helper-sql                        print the helper SQL (supabase/seed/staging_helper.sql)

Each file goes into staging's scratch table zz_scratch.blocks in pieces, through the helper function
public.zz_scratch_put, over HTTPS. Then the script asks public.zz_scratch_check for each name's pieces, characters and
md5 and compares them with the file's. It prints one line per name (name, pieces, chars, md5, `ok` or what differs)
and a last line naming the commit the files were built from (`dirty` if tracked files have changes). Never the SQL,
never the key. --suite also prints, per block, the `sql_send.py run` call to send with execute_sql.

The helper only stores text; it can't run it. Running stays with `python3 tools/sql_send.py run <name>` through
execute_sql. Loads are inserts only: a name already on staging is refused before anything is sent, and a block that
arrived wrong is loaded again under a new name, never deleted.

Staging only: the project ref is fixed below and there is no option for another address. Production keeps the
md5-checked loads through sql_send.py and Tim's yes.

The key (staging's secret key, which acts as service_role) lives in the Mac's Keychain, item `fs-staging-key`, and
nowhere else. Store it once with
  security add-generic-password -s fs-staging-key -a familiar-strangers -w
which asks for the value without showing it. FS_STAGING_KEY is read first, for an automated runner; never typed into
a shell. The key is never printed, logged or written to a file. A redirect is refused, so the key goes to staging only.
"""
import glob, hashlib, ipaddress, json, os, shutil, socket, subprocess, sys, tempfile, time
import urllib.error, urllib.parse, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import sql_send

REF = 'qdybanmddwohqfnthvzb'          # staging; nothing else is accepted
KEY_SERVICE = 'fs-staging-key'
KEY_ENV = 'FS_STAGING_KEY'
SIZE = sql_send.SIZE                  # characters per piece, as sql_send uses
TRIES = 3                             # tries per call before giving up
TIMEOUT = 60                          # seconds per try
NO_KEY = ('No staging key. Store it once with: security add-generic-password -s fs-staging-key -a familiar-strangers -w'
          ' (it asks for the key without showing it).')
PUT, CHECK = 'zz_scratch_put', 'zz_scratch_check'


class Failed(Exception):
    """A plain one-line reason to stop."""


class Retry(Exception):
    """A try that may work if made again (no answer, or the server broke)."""


def rpc_url(fn, ref=REF, base=None):
    """The address of one helper function on staging. Any other project is refused; `base` is for the local check
    only and must be this machine."""
    if ref != REF:
        raise Failed(f'refused: {ref} is not the staging project ({REF}); this script talks to staging only')
    if base is None:
        return f'https://{REF}.supabase.co/rest/v1/rpc/{fn}'
    u = urllib.parse.urlsplit(base)
    try:
        local = u.scheme == 'http' and ipaddress.ip_address(u.hostname or '').is_loopback
    except ValueError:
        local = False
    if not local or u.path not in ('', '/'):
        raise Failed('refused: a test address must be http on this machine')
    return f'{base.rstrip("/")}/rest/v1/rpc/{fn}'


def read_key(env=None, run=subprocess.run):
    """The key (see the docstring at the top), else from the Keychain; None if neither has it. Never prints it."""
    env = os.environ if env is None else env
    k = (env.get(KEY_ENV) or '').strip()
    if k:
        return k
    try:
        r = run(['security', 'find-generic-password', '-s', KEY_SERVICE, '-w'], capture_output=True, text=True)
    except (FileNotFoundError, OSError):
        return None
    k = (r.stdout or '').strip() if r.returncode == 0 else ''
    return k or None


def redirect_refused(code):
    return Failed(f'refused: staging answered with a redirect (HTTP {code}); the key is never sent on')


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """Every redirect, of any status, to any host (this one included), is a plain failure: urllib's own handler
    would carry the apikey and Authorization headers to the new address."""
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise redirect_refused(code)

    def refuse(self, req, fp, code, msg, headers):
        raise redirect_refused(code)

    http_error_301 = http_error_302 = http_error_303 = http_error_307 = http_error_308 = refuse


OPENER = urllib.request.build_opener(NoRedirect)


class Scrubbed:
    """Where the script prints: every line goes through the key scrub, whatever the server's reply put in it."""
    def __init__(self, out):
        self.out, self.key = out, None

    def write(self, text):
        text = str(text)
        if self.key:
            text = text.replace(self.key, '[key hidden]')
        return self.out.write(text)

    def flush(self):
        getattr(self.out, 'flush', lambda: None)()


class Client:
    def __init__(self, key, ref=REF, base=None, timeout=TIMEOUT, sleep=time.sleep):
        self.key, self.ref, self.base, self.timeout, self.sleep = key, ref, base, timeout, sleep
        rpc_url(PUT, ref, base)                       # refuse a wrong ref or address before anything is sent

    def scrub(self, text):
        text = str(text)
        return text.replace(self.key, '[key hidden]') if self.key else text

    def once(self, fn, args):
        req = urllib.request.Request(rpc_url(fn, self.ref, self.base), data=json.dumps(args).encode('utf-8'), method='POST',
                                     headers={'apikey': self.key, 'Authorization': 'Bearer ' + self.key,
                                              'Content-Type': 'application/json', 'Accept': 'application/json'})
        try:
            with OPENER.open(req, timeout=self.timeout) as r:
                raw = r.read()
        except urllib.error.HTTPError as e:
            if 300 <= e.code < 400:
                raise redirect_refused(e.code)
            try:
                msg = json.loads(e.read() or b'{}').get('message', '')
            except (ValueError, AttributeError, OSError):
                msg = ''
            line = self.scrub(f'HTTP {e.code} {msg}'.strip())[:200]
            if e.code >= 500 or e.code == 429:
                raise Retry(line)
            raise Failed(line)
        except (socket.timeout, TimeoutError):
            raise Retry('no answer (timed out)')
        except urllib.error.URLError as e:
            if isinstance(e.reason, (socket.timeout, TimeoutError)):
                raise Retry('no answer (timed out)')
            raise Retry(self.scrub(f'no answer ({e.reason})')[:200])
        except (ConnectionError, OSError) as e:
            raise Retry(self.scrub(f'no answer ({e.__class__.__name__})'))
        try:
            return json.loads(raw or b'null')
        except ValueError:
            raise Retry('an answer that is not JSON')

    def call(self, fn, args, landed=None):
        """One call, tried up to TRIES times when there's no answer or the server broke. After such a try, an error
        containing `landed` means the earlier try did arrive, and counts as done (the md5 check decides)."""
        last = None
        for i in range(TRIES):
            if i:
                self.sleep(2 * i)
            try:
                return self.once(fn, args)
            except Retry as e:
                last = str(e)
            except Failed as e:
                if last is not None and landed and landed in str(e):
                    return None
                raise Failed(f'staging: {fn} failed: {e}')
        if last.startswith('no answer'):
            raise Failed(f'staging: {fn} gave no answer after {TRIES} tries ({last})')
        raise Failed(f'staging: {fn} gave no answer after {TRIES} tries (last: {last})')


def md5(text):
    return hashlib.md5(text.encode('utf-8')).hexdigest()


def commit():
    """The short commit the files come from, plus `dirty` when tracked files have changes."""
    def git(*a):
        return subprocess.run(['git', *a], cwd=ROOT, capture_output=True, text=True).stdout.strip()
    sha = git('rev-parse', '--short', 'HEAD') or 'unknown'
    return sha + (' dirty' if git('status', '--porcelain', '--untracked-files=no') else '')


def good_name(name):
    if not name or not all(c.isascii() and (c.isalnum() or c == '_') for c in name):
        raise Failed(f'{name!r}: a name is letters, digits and _ only')
    return name


def load(pairs, client, out):
    """Stores each (name, path) and checks it. Returns 0 if every name matches, 1 otherwise."""
    files = []
    for name, path in pairs:
        with open(path, encoding='utf-8', newline='') as f:
            text = f.read()
        files.append((name, text))
    names = [n for n, _ in files]
    already = client.call(CHECK, {'p_names': names}) or []
    if already:
        have = ', '.join(sorted(r['block'] for r in already))
        raise Failed(f'refused: {have} already loaded on staging; load again under a new name (loads are inserts only)')
    for name, text in files:
        for n, body in enumerate(sql_send.split(text, SIZE), 1):
            got = client.call(PUT, {'p_name': name, 'p_n': n, 'p_body': body}, landed='already loaded')
            if got is not None and got != len(body):
                raise Failed(f'staging: {PUT} stored {got} characters of {name} piece {n}, not {len(body)}')
    server = {r['block']: r for r in (client.call(CHECK, {'p_names': names}) or [])}
    bad = 0
    for name, text in files:
        mine = f'pieces={len(sql_send.split(text, SIZE))} chars={len(text)} md5={md5(text)}'
        s = server.get(name)
        theirs = s and f'pieces={s["pieces"]} chars={s["chars"]} md5={s["md5sum"]}'
        if theirs == mine:
            print(f'{name} {mine} ok', file=out)
        else:
            bad += 1
            print(f'{name} {mine} differs: server {theirs or "has nothing"}', file=out)
    print(f'built from commit {commit()}', file=out)
    return 1 if bad else 0


SUITE = os.path.join(HERE, 'rollback_tests', 'suite.py')


def suite_tests():
    r = subprocess.run([sys.executable, SUITE, '--list'], capture_output=True, text=True, cwd=ROOT)
    return [ln for ln in r.stdout.splitlines() if ln.strip()]


def suite_blocks(args, folder):
    """Runs suite.py into `folder` with the given --only / --max-kb; returns the block files in order."""
    keep, i = [], 0
    while i < len(args):
        if args[i] in ('--only', '--max-kb') and i + 1 < len(args):
            keep += args[i:i + 2]; i += 2
        else:
            raise Failed(f'--suite takes --only and --max-kb only, not {args[i]!r}')
    r = subprocess.run([sys.executable, SUITE, '--out', folder, *keep], capture_output=True, text=True, cwd=ROOT)
    if r.returncode != 0:
        raise Failed('suite.py stopped: ' + (r.stderr.strip().splitlines() or ['no message'])[-1][:200])
    return sorted(glob.glob(os.path.join(folder, 'block_*.sql')))


def helper_sql():
    """The helper functions for staging, as one file that can run twice. The scratch table is made with sql_send's
    own setup text, so the two can't drift."""
    setup = '\n'.join('    ' + ln for ln in sql_send.setup_sql().splitlines())
    put, chk = 'public.zz_scratch_put(text, integer, text)', 'public.zz_scratch_check(text[])'
    return f"""-- Staging only: the scratch loader's two functions (ticket 54, 15 Dec 2026). Made by
-- `python3 tools/staging_send.py --helper-sql`; tools/staging_send_check.py checks this file and the staging seed
-- hold that text word for word. Never in supabase/migrations/, which reach production.
-- zz_scratch_put stores one piece of text in zz_scratch.blocks (making the table with the text of
-- `sql_send.py setup` when it is missing) and refuses a piece that is already there. zz_scratch_check reports each
-- name's pieces, characters and md5. Neither runs the text: running stays with `sql_send.py run` through
-- execute_sql. Only service_role (staging's secret key) may call them. Safe to run again.
do $guard$ begin
  if private.is_production() or exists (select 1 from auth.users where email not like '%@example.test') then
    raise exception 'This is production. The scratch loader is for staging only.';
  end if;
end $guard$;

create or replace function public.zz_scratch_put(p_name text, p_n integer, p_body text) returns integer
language plpgsql security definer set search_path = '' as $f$
begin
  if private.is_production() then
    raise exception 'zz_scratch_put: this is production; the scratch loader is for staging only';
  end if;
  if p_name is null or p_name !~ '^[A-Za-z0-9_]+$' or p_n is null or p_n < 1 or p_body is null then
    raise exception 'zz_scratch_put: a name is letters, digits and _ only, pieces count from 1, and a piece has text';
  end if;
  if to_regclass('zz_scratch.blocks') is null then
{setup}
  end if;
  if exists (select 1 from zz_scratch.blocks b where b.name = p_name and b.n = p_n) then
    raise exception 'zz_scratch_put: % piece % is already loaded; load again under a new name', p_name, p_n;
  end if;
  insert into zz_scratch.blocks(name, n, body) values (p_name, p_n, p_body);
  return length(p_body);
end $f$;

create or replace function public.zz_scratch_check(p_names text[])
returns table(block text, pieces bigint, chars bigint, md5sum text)
language plpgsql stable security definer set search_path = '' as $f$
begin
  if private.is_production() then
    raise exception 'zz_scratch_check: this is production; the scratch loader is for staging only';
  end if;
  if to_regclass('zz_scratch.blocks') is null then
    return;
  end if;
  return query
    select b.name, count(*), sum(length(b.body))::bigint, pg_catalog.md5(string_agg(b.body, '' order by b.n))
    from zz_scratch.blocks b where b.name = any(p_names) group by b.name order by b.name;
end $f$;

revoke all on function {put} from public, anon, authenticated;
revoke all on function {chk} from public, anon, authenticated;
grant execute on function {put} to service_role;
grant execute on function {chk} to service_role;
notify pgrst, 'reload schema';
"""


USAGE = __doc__.split('\n\n')[1]


def main(argv, out=None, _base=None, _ref=REF, _key_reader=read_key, _timeout=TIMEOUT, _sleep=time.sleep):
    """The command. The underscored arguments are for tools/staging_send_check.py only (a local fake server, a
    stand-in for the Keychain); the command line can't reach them."""
    out = Scrubbed(out or sys.stdout)
    if argv[:1] == ['--helper-sql'] and len(argv) == 1:
        out.write(helper_sql()); return 0
    if not argv or argv[0] in ('-h', '--help'):
        print(USAGE, file=out); return 2
    folder = None
    try:
        client_args = dict(ref=_ref, base=_base, timeout=_timeout, sleep=_sleep)
        rpc_url(PUT, _ref, _base)
        if argv[0] == '--suite':
            folder = tempfile.mkdtemp(prefix='fs-staging-suite-')
            blocks = suite_blocks(argv[1:], folder)
            if not blocks:
                raise Failed('suite.py wrote no blocks')
            c = commit()
            tag = 'suite_' + c.split()[0] + ('_dirty' if ' dirty' in c else '') + '_' + time.strftime('%Y%m%d%H%M%S', time.gmtime())
            pairs = [(good_name(f'{tag}_{i:02d}'), p) for i, p in enumerate(blocks, 1)]
        else:
            pairs = []
            for a in argv:
                name, eq, path = a.partition('=')
                if not eq or not path:
                    print(USAGE, file=out); return 2
                pairs.append((good_name(name), path))
            names = [n for n, _ in pairs]
            twice = sorted({n for n in names if names.count(n) > 1})
            if twice:
                print(f'refused: {", ".join(twice)} named twice', file=out); return 2
            missing = [p for _, p in pairs if not os.path.isfile(p)]
            if missing:
                raise Failed(f'no such file: {missing[0]}')
        key = _key_reader()
        if not key:
            print(NO_KEY, file=out); return 1
        out.key = key
        client = Client(key, **client_args)
        code = load(pairs, client, out)
        if argv[0] == '--suite':
            for name, _ in pairs:
                print(f'python3 tools/sql_send.py run {name}', file=out)
        return code
    except Failed as e:
        print(str(e), file=out); return 1
    finally:
        if folder:
            shutil.rmtree(folder, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
