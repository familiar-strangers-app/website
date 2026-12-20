"""Stores built SQL blocks on staging, from Tim's Mac, without the text passing through an agent (ticket 54, 15 Dec 2026).

  python3 tools/staging_send.py <name>=<file> [<name>=<file> ...]   store each file under its name, check and parse it
  python3 tools/staging_send.py --suite [--only a,b] [--max-kb N]   build the whole rolled-back suite and store it
  python3 tools/staging_send.py --helper-sql                        print the helper SQL (supabase/seed/staging_helper.sql)

Each file goes into staging's scratch table zz_scratch.blocks in pieces, through the helper function
public.zz_scratch_put, over HTTPS. Then the script asks public.zz_scratch_check for each name's pieces, characters and
md5 and compares them with the file's. It prints one line per name (name, pieces, chars, md5, `ok` or what differs).
Then, for each name whose md5 matched, it finds every `do <dollar tag> … <same tag>` block in the file, at any depth
(the outer one and each one inside it), and has Postgres parse each body through public.zz_scratch_parse, without
running it: one more line per name (`parses: N do blocks`, `does not parse: do block N of M: <Postgres's message>`, or
`not parsed: no do block in it`), and once a line saying parsing sees syntax only, so "parses" is not "will run". A
last line names the commit the files were built from (`dirty` if tracked files have changes). Never the SQL, never the
key. --suite also prints, per block except one that doesn't parse, the `sql_send.py run` call to send with execute_sql.
It exits non-zero when a block differs or doesn't parse, or when staging's helper is older than the parse function.

The helper stores text and has Postgres parse it; it still never runs it. Running stays with
`python3 tools/sql_send.py run <name>` through execute_sql. Loads are inserts only: a name already on staging is
refused before anything is sent, and a block that arrived wrong, or doesn't parse, stays stored; the fixed file is
loaded again under a new name, never deleted (20 Dec, working-notes 06).

Staging only: the project ref is fixed below and there is no option for another address. Production keeps the
md5-checked loads through sql_send.py and Tim's yes.

The key (staging's secret key, which acts as service_role) lives in the Mac's Keychain, item `fs-staging-key`, and
nowhere else. Store it once with
  security add-generic-password -s fs-staging-key -a familiar-strangers -w
which asks for the value without showing it. FS_STAGING_KEY is read first, for an automated runner; never typed into
a shell. The key is never printed, logged or written to a file. A redirect is refused, so the key goes to staging only.
"""
import glob, hashlib, ipaddress, json, os, re, shutil, socket, subprocess, sys, tempfile, time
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
PUT, CHECK, PARSE = 'zz_scratch_put', 'zz_scratch_check', 'zz_scratch_parse'
SYNTAX_ONLY = ('Parsing sees syntax only: a missing table or a wrong column shows only when a block runs,'
               ' so "parses" is not "will run".')
OLD_HELPER = ('staging has no zz_scratch_parse yet (its helper is older), so nothing was parsed; the blocks above are'
              ' stored. Run supabase/seed/staging_helper.sql on staging, then load again under a new name.')


class Failed(Exception):
    """A plain one-line reason to stop."""


class NotFound(Failed):
    """HTTP 404: staging has no such function (PostgREST's answer for a function it doesn't know)."""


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
            raise (NotFound if e.code == 404 else Failed)(line)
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
                raise type(e)(f'staging: {fn} failed: {e}')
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


_ID = 'A-Za-z_\x80-\U0010ffff'
WORD = re.compile(f'[{_ID}][{_ID}0-9$]*')
DOLLAR = re.compile(f'\\$(?:[{_ID}][{_ID}0-9]*)?\\$')


def _past_string(s, i, backslash):
    """The index just past the quoted string opening at s[i] ('…' with '' inside; E'…' also takes \\ escapes)."""
    j, n = i + 1, len(s)
    while j < n:
        if backslash and s[j] == '\\':
            j += 2
        elif s[j] == "'":
            if s[j + 1:j + 2] != "'":
                return j + 1
            j += 2
        else:
            j += 1
    return n


def do_blocks(text):
    """The body of every `do <dollar tag> … <same tag>` in the text, in order, at any depth: the outer block, then
    each one found by reading a dollar-quoted string again (the builders run each test as
    `execute $x_name$ do $t_name$ … $t_name$ $x_name$`). Comments, quoted strings and identifiers are skipped, so a
    `do` there is no block; a dollar string after anything but the word `do` isn't one, though it is read for blocks
    inside it."""
    found = []

    def scan(s):
        i, n, prev = 0, len(s), None
        while i < n:
            c = s[i]
            if c.isspace():
                i += 1
            elif s.startswith('--', i):
                j = s.find('\n', i)
                i = n if j < 0 else j + 1
            elif s.startswith('/*', i):
                depth, i = 1, i + 2
                while i < n and depth:
                    if s.startswith('/*', i):
                        depth, i = depth + 1, i + 2
                    elif s.startswith('*/', i):
                        depth, i = depth - 1, i + 2
                    else:
                        i += 1
            elif WORD.match(s, i):
                m = WORD.match(s, i)
                if m.group(0) in ('e', 'E') and s[m.end():m.end() + 1] == "'":
                    i, prev = _past_string(s, m.end(), True), None
                else:
                    i, prev = m.end(), m.group(0).lower()
            elif c == "'":
                i, prev = _past_string(s, i, False), None
            elif c == '"':
                j = i + 1
                while j < n and not (s[j] == '"' and s[j + 1:j + 2] != '"'):
                    j += 2 if s[j] == '"' else 1
                i, prev = j + 1, None
            elif c == '$' and DOLLAR.match(s, i):
                tag = DOLLAR.match(s, i).group(0)
                start = i + len(tag)
                end = s.find(tag, start)
                if end < 0:                   # never closed: not a dollar string
                    i, prev = i + 1, None
                    continue
                if prev == 'do':
                    found.append(s[start:end])
                scan(s[start:end])
                i, prev = end + len(tag), None
            else:
                i, prev = i + 1, None

    scan(text)
    return found


def parse(files, client, out):
    """Has Postgres parse every do block of each (name, text), never running it, and prints one line per name.
    Returns the names that don't parse. NotFound when staging's helper has no zz_scratch_parse."""
    bad, parsed = [], False
    for name, text in files:
        bodies = do_blocks(text)
        if not bodies:
            print(f'{name} not parsed: no do block in it', file=out)
            continue
        slips = []
        for i, body in enumerate(bodies, 1):
            msg = client.call(PARSE, {'p_body': body})
            parsed = True
            if msg is not None:
                slips.append((i, ' '.join(str(msg).split())[:300]))
        for i, msg in slips:
            print(f'{name} does not parse: do block {i} of {len(bodies)}: {msg} (it stays stored: fix the file and load it'
                  ' under a new name)', file=out)
        if slips:
            bad.append(name)
        else:
            print(f'{name} parses: {len(bodies)} do block{"" if len(bodies) == 1 else "s"}', file=out)
    if parsed:
        print(SYNTAX_ONLY, file=out)
    return bad


def load(pairs, client, out):
    """Stores each (name, path), checks it, and has each one whose md5 matched parsed. Returns (0 if every name
    matches and parses, 1 otherwise; the names that don't parse)."""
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
    bad, matched = 0, []
    for name, text in files:
        mine = f'pieces={len(sql_send.split(text, SIZE))} chars={len(text)} md5={md5(text)}'
        s = server.get(name)
        theirs = s and f'pieces={s["pieces"]} chars={s["chars"]} md5={s["md5sum"]}'
        if theirs == mine:
            print(f'{name} {mine} ok', file=out)
            matched.append((name, text))
        else:
            bad += 1
            print(f'{name} {mine} differs: server {theirs or "has nothing"}', file=out)
    try:
        refused = parse(matched, client, out)
    except NotFound:
        print(OLD_HELPER, file=out)
        refused, bad = [], bad + 1
    print(f'built from commit {commit()}', file=out)
    return (1 if bad or refused else 0), refused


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
    prs = 'public.zz_scratch_parse(text)'
    return f"""-- Staging only: the scratch loader's three functions (ticket 54, 15 Dec 2026; the parse, 20 Dec, working-notes 06).
-- Made by `python3 tools/staging_send.py --helper-sql`; tools/staging_send_check.py checks this file and the staging
-- seed hold that text word for word. Never in supabase/migrations/, which reach production.
-- zz_scratch_put stores one piece of text in zz_scratch.blocks (making the table with the text of
-- `sql_send.py setup` when it is missing) and refuses a piece that is already there. zz_scratch_check reports each
-- name's pieces, characters and md5. zz_scratch_parse has Postgres parse one do block's body: it makes a throwaway
-- plpgsql function with that body (Postgres checks its syntax as it is made, with check_function_bodies on), never
-- calls it, and always rolls it back; it returns null, or Postgres's message. So the helper stores text and has
-- Postgres parse it; it still never runs it: running stays with `sql_send.py run` through execute_sql. Only
-- service_role (staging's secret key) may call them. Safe to run again.
-- The guard asks one question, private.is_production(), as each function does. It no longer looks at the accounts:
-- staging may hold one that is not a seed account (a sign-in probe), and the file stopped there (working-notes 18).
do $guard$ begin
  if private.is_production() then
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

create or replace function public.zz_scratch_parse(p_body text) returns text
language plpgsql security definer set search_path = '' set check_function_bodies = on as $f$
declare
  made boolean := false;
  msg text;
begin
  if private.is_production() then
    raise exception 'zz_scratch_parse: this is production; the scratch loader is for staging only';
  end if;
  if p_body is null then
    raise exception 'zz_scratch_parse: a body has text';
  end if;
  -- the body goes in as a quoted literal (%L), never as a statement; the function made is never called, and the
  -- raise at the end of this sub-block rolls it back every time
  begin
    execute pg_catalog.format('create function pg_temp.zz_scratch_parse_probe() returns void language plpgsql as %L', p_body);
    made := true;
    raise exception 'zz_scratch_parse: parsed; rolled back';
  exception when others then
    if not made then
      msg := sqlerrm;
    end if;
  end;
  return msg;
end $f$;

revoke all on function {put} from public, anon, authenticated;
revoke all on function {chk} from public, anon, authenticated;
revoke all on function {prs} from public, anon, authenticated;
grant execute on function {put} to service_role;
grant execute on function {chk} to service_role;
grant execute on function {prs} to service_role;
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
        code, refused = load(pairs, client, out)
        if argv[0] == '--suite':
            for name, _ in pairs:
                if name not in refused:
                    print(f'python3 tools/sql_send.py run {name}', file=out)
        return code
    except Failed as e:
        print(str(e), file=out); return 1
    finally:
        if folder:
            shutil.rmtree(folder, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
