"""tools/staging_send.py, no real host and no Keychain: a fake staging server on a free local port stands in for
PostgREST, and a stand-in replaces the Keychain read. Cases: a good load; a piece stored wrongly (reported, exit 1);
401, 500 and a timeout (retried, then one plain line); a name already loaded (refused before anything is sent); no
key; a ref other than staging's, or a test address that isn't this machine, refused; the key never in what it
prints; the helper SQL made from sql_send's setup text, closed to members, never running what it stores, and
repeated word for word in the staging seed. Ends 'errors: []'."""
import hashlib, io, json, os, socket, sys, tempfile, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import sql_send
import staging_send

errors = []
def want(cond, what):
    if not cond: errors.append(what)

KEY = 'sb_secret_TESTONLY_not_a_real_key_7f3a9c'
BUSY = {8791, 8793, 8875}          # the screen tests' and other tools' ports


class Fake:
    """What the fake server holds and how it misbehaves."""
    def __init__(self):
        self.rows = {}               # (name, n) -> body
        self.calls = []              # (function, args) in order
        self.mode = None             # None, 'corrupt', '401', '500', 'slow', 'echo'
        self.fail_left = 0           # for '500' / 'slow': how many calls misbehave before it answers properly
        self.redirect = None         # (status, address) to answer every call with a redirect
        self.fail_in = None          # zz_scratch_parse: a body holding this text does not parse (besides '-- SLIP')


def make_server(fake):
    class H(BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def send(self, code, obj):
            body = json.dumps(obj).encode()
            self.send_response(code); self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body)
        def do_GET(self):
            fake.calls.append(('GET ' + self.path, dict(self.headers)))
            return self.send(404, {'message': 'no GET here'})
        def do_POST(self):
            fn = self.path.rsplit('/', 1)[-1]
            args = json.loads(self.rfile.read(int(self.headers.get('Content-Length', 0))) or b'{}')
            fake.calls.append((fn, args))
            if fake.redirect:
                self.send_response(fake.redirect[0]); self.send_header('Location', fake.redirect[1])
                self.send_header('Content-Length', '0'); self.end_headers(); return
            if self.path.startswith('/rest/v1/rpc/') is False:
                return self.send(404, {'message': 'not an rpc'})
            if self.headers.get('apikey') != KEY or self.headers.get('Authorization') != 'Bearer ' + KEY:
                return self.send(401, {'message': 'bad key ' + str(self.headers.get('apikey'))})
            if fake.mode == '401':
                # a careless server that repeats the key it was given
                return self.send(401, {'message': 'Invalid API key: ' + self.headers.get('apikey'), 'hint': self.headers.get('Authorization')})
            if fake.mode == '500' and fake.fail_left:
                fake.fail_left -= 1
                return self.send(500, {'message': 'upstream broke, key was ' + self.headers.get('apikey')})
            if fake.mode == 'slow' and fake.fail_left:
                fake.fail_left -= 1
                time.sleep(1.0)
                return self.send(200, None)
            if fn == 'zz_scratch_put':
                k = (args['p_name'], args['p_n'])
                if k in fake.rows:
                    return self.send(400, {'code': 'P0001', 'message': f'zz_scratch_put: {k[0]} piece {k[1]} is already loaded'})
                body = args['p_body']
                if fake.mode == 'corrupt' and k[1] == 2:
                    body = body[:-1] + ('x' if body[-1:] != 'x' else 'y')
                fake.rows[k] = body
                return self.send(200, len(args['p_body']))
            if fn == 'zz_scratch_check':
                out = []
                for nm in sorted(set(args['p_names'])):
                    ps = sorted((n, b) for (m, n), b in fake.rows.items() if m == nm)
                    if ps:
                        text = ''.join(b for _, b in ps)
                        out.append({'block': nm, 'pieces': len(ps), 'chars': len(text),
                                    'md5sum': KEY if fake.mode == 'echo_differs' else hashlib.md5(text.encode('utf-8')).hexdigest()})
                if fake.mode == 'echo_loaded':
                    out.append({'block': 'zz_' + KEY, 'pieces': 1, 'chars': 1, 'md5sum': KEY})
                return self.send(200, out)
            if fn == 'zz_scratch_parse':
                if fake.mode == 'old_helper':
                    # PostgREST's answer for a function staging doesn't have
                    return self.send(404, {'code': 'PGRST202', 'message': 'Could not find the function public.zz_scratch_parse(p_body) in the schema cache'})
                body = args['p_body']
                # a body that starts with '-- SLIP' doesn't parse; the outer block only holds it as a string, so it does
                if body.lstrip().startswith('-- SLIP') or (fake.fail_in and fake.fail_in in body):
                    return self.send(200, 'syntax error at or near "SLIP"')
                return self.send(200, None)
            return self.send(404, {'message': 'no such function'})
    return H


def free_port():
    while True:
        s = socket.socket(); s.bind(('127.0.0.1', 0)); p = s.getsockname()[1]; s.close()
        if p not in BUSY: return p


fake = Fake()
port = free_port()
server = ThreadingHTTPServer(('127.0.0.1', port), make_server(fake))
thread = threading.Thread(target=server.serve_forever, daemon=True); thread.start()
BASE = f'http://127.0.0.1:{port}'
other = Fake()                       # a second host a redirect points at: it must never hear from the script
oport = free_port()
oserver = ThreadingHTTPServer(('127.0.0.1', oport), make_server(other))
othread = threading.Thread(target=oserver.serve_forever, daemon=True); othread.start()
OTHER = f'http://127.0.0.1:{oport}'
sleeps = []


def run(argv, key=KEY, base=BASE, ref=staging_send.REF, timeout=5):
    out = io.StringIO()
    code = staging_send.main(argv, out=out, _base=base, _ref=ref, _key_reader=lambda: key, _timeout=timeout,
                             _sleep=sleeps.append)
    return code, out.getvalue()


def lines(s): return [ln for ln in s.splitlines() if ln.strip()]


with tempfile.TemporaryDirectory() as d:
    # a text longer than two pieces, with quotes, the quote tag sql_send refuses, non-ASCII, CRLF and no final newline
    text = "-- it's $zzc$ café 日本語\r\n" + "select 'x' as \"y\"; $wrap$ $$ \\ \n" * 2600 + 'end'
    want(len(text) > 2 * staging_send.SIZE, 'the sample is not longer than two pieces')
    a = os.path.join(d, 'a.sql'); open(a, 'w', encoding='utf-8', newline='').write(text)
    small = os.path.join(d, 'b.sql'); open(small, 'w', encoding='utf-8', newline='').write('select 1;')
    digest = hashlib.md5(text.encode('utf-8')).hexdigest()
    npieces = -(-len(text) // staging_send.SIZE)

    # 1. a good load: every piece stored under its name, checked, one line per name and one naming the commit
    code, out = run([f'zz_a=' + a, f'zz_b=' + small])
    ls = lines(out)
    want(code == 0, f'a good load did not exit 0: {code} {out[-300:]}')
    want(''.join(fake.rows[('zz_a', n)] for n in range(1, npieces + 1)) == text, 'the stored pieces do not join back to the file')
    want(len(ls) == 5 and ls[0] == f'zz_a pieces={npieces} chars={len(text)} md5={digest} ok', 'the line for zz_a is wrong: ' + (ls[:1] or [''])[0])
    want(len(ls) == 5 and ls[1].startswith('zz_b pieces=1 chars=9 ') and ls[1].endswith(' ok'), 'the line for zz_b is wrong')
    # neither file has a do block: stored as before, each says it was not parsed, and nothing was sent to parse
    want(ls[2:4] == ['zz_a not parsed: no do block in it', 'zz_b not parsed: no do block in it'], 'the not-parsed lines are wrong: ' + out)
    want(not any(c[0] == 'zz_scratch_parse' for c in fake.calls), 'a text with no do block was sent to parse')
    want('syntax only' not in out, 'the parsing note was printed though nothing was parsed')
    want(ls and ls[-1].startswith('built from commit ') and len(ls[-1].split()[3]) >= 7, 'the last line does not name the commit')
    want('select' not in out and 'café' not in out, 'the SQL text was printed')
    want(fake.calls[0] == ('zz_scratch_check', {'p_names': ['zz_a', 'zz_b']}), 'it did not ask what is loaded before sending')
    want(all(len(c[1].get('p_body', '')) <= staging_send.SIZE for c in fake.calls), 'a piece is over the size')

    # 2. a name already loaded is refused before anything is sent
    before = len(fake.calls)
    code, out = run(['zz_new=' + small, 'zz_a=' + small])
    want(code == 1 and 'zz_a' in out and 'already loaded' in out and 'new name' in out, 'a loaded name was not refused: ' + out)
    want([c[0] for c in fake.calls[before:]] == ['zz_scratch_check'], 'something was sent after a loaded name was found')
    want(('zz_new', 1) not in fake.rows, 'the other name was loaded anyway')
    # and the same name twice in one call
    code, out = run(['zz_twice=' + small, 'zz_twice=' + small])
    want(code == 2 and 'twice' in out, 'the same name twice was not refused')

    # 3. a piece the server stores wrongly: reported with both sides, exit 1
    fake.mode = 'corrupt'
    code, out = run(['zz_c=' + a])
    fake.mode = None
    ls = lines(out)
    want(code == 1, 'a wrong piece did not exit 1')
    want(ls and ls[0].startswith(f'zz_c pieces={npieces} chars={len(text)} md5={digest} ') and 'differs' in ls[0]
         and 'server' in ls[0], 'the wrong piece was not reported: ' + (ls[:1] or [''])[0])
    want(ls and ls[-1].startswith('built from commit '), 'no commit line after a mismatch')
    want(len(ls) == 2, 'a block whose md5 differs got a parse line: ' + out)

    # 4. 401: no retry, one plain line, and the key the server echoed is not printed
    fake.mode = '401'; before = len(fake.calls); sleeps.clear()
    code, out = run(['zz_d=' + small])
    fake.mode = None
    want(code == 1 and '401' in out and KEY not in out, '401 not reported plainly, or the key printed: ' + out)
    want(len(fake.calls) - before == 1 and not sleeps, 'a 401 was retried')

    # 5. 500 twice then fine: retried and loaded; 500 every time: gives up with one plain line, key not printed
    fake.mode = '500'; fake.fail_left = 2; sleeps.clear()
    code, out = run(['zz_e=' + small])
    want(code == 0 and lines(out)[0].endswith(' ok') and len(sleeps) == 2, 'two 500s then success did not load: ' + out)
    fake.fail_left = 99; sleeps.clear(); before = len(fake.calls)
    code, out = run(['zz_f=' + small])
    fake.mode = None; fake.fail_left = 0
    want(code == 1 and '500' in out and KEY not in out and len(lines(out)) == 1, 'repeated 500s not one plain line: ' + out)
    want(len(fake.calls) - before == staging_send.TRIES, f'500s were not tried {staging_send.TRIES} times')

    # 6. a timeout: retried, then one plain line; a put whose answer was lost but which landed is not loaded twice
    fake.mode = 'slow'; fake.fail_left = 99; before = len(fake.calls)
    code, out = run(['zz_g=' + small], timeout=0.3)
    want(code == 1 and 'no answer' in out and len(lines(out)) == 1, 'a timeout was not one plain line: ' + out)
    want(len(fake.calls) - before == staging_send.TRIES, 'a timeout was not retried')
    time.sleep(1.2)                  # let the slow handlers finish
    fake.mode = None; fake.fail_left = 0

    # the server stores the piece, the answer is lost, the retry hears "already loaded": that counts, md5 decides
    lost = {'done': False}
    orig_once = staging_send.Client.once
    def once(self, fn, args):
        if fn == 'zz_scratch_put' and not lost['done']:
            lost['done'] = True
            fake.rows[(args['p_name'], args['p_n'])] = args['p_body']
            raise staging_send.Retry('no answer (timed out)')
        return orig_once(self, fn, args)
    staging_send.Client.once = once
    try:
        code, out = run(['zz_h=' + small])
    finally:
        staging_send.Client.once = orig_once
    want(code == 0 and lines(out)[0].endswith(' ok'), 'a put that landed but lost its answer was not accepted: ' + out)

    # 7. no key: one plain line naming the command that stores it, nothing sent
    before = len(fake.calls)
    code, out = run(['zz_i=' + small], key=None)
    want(code == 1 and len(lines(out)) == 1 and 'security add-generic-password -s fs-staging-key -a familiar-strangers -w' in out,
         'no key did not give the one line: ' + out)
    want(len(fake.calls) == before, 'something was sent with no key')
    # the real reader: the environment first, the Keychain command only when it is unset (a stand-in, never `security`)
    asked = []
    def fake_run(cmd, **kw):
        asked.append(cmd)
        class R: returncode = 44; stdout = ''; stderr = 'The specified item could not be found in the keychain.'
        return R()
    want(staging_send.read_key(env={'FS_STAGING_KEY': KEY + '\n'}, run=fake_run) == KEY and not asked, 'the environment key was not used first')
    want(staging_send.read_key(env={}, run=fake_run) is None and asked == [['security', 'find-generic-password', '-s', 'fs-staging-key', '-w']],
         'the Keychain read is not the one command')
    def found(cmd, **kw):
        class R: returncode = 0; stdout = KEY + '\n'; stderr = ''
        return R()
    want(staging_send.read_key(env={}, run=found) == KEY, 'a key from the Keychain was not read')

    # 8. only staging: another ref is refused before anything is sent; a test address must be this machine
    before = len(fake.calls)
    code, out = run(['zz_j=' + small], ref='wbxeqxogzdcguwahoqnp')
    want(code == 1 and 'staging' in out and len(fake.calls) == before, 'another project ref was not refused: ' + out)
    want(staging_send.rpc_url('zz_scratch_check') == 'https://qdybanmddwohqfnthvzb.supabase.co/rest/v1/rpc/zz_scratch_check',
         'the real address is not staging')
    for bad in ('https://wbxeqxogzdcguwahoqnp.supabase.co', 'http://example.com:80', 'http://10.0.0.1:5432'):
        try:
            staging_send.rpc_url('zz_scratch_check', base=bad); want(False, f'{bad} was accepted as a test address')
        except staging_send.Failed:
            pass
    want('--base' not in open(staging_send.__file__).read() and '--ref' not in open(staging_send.__file__).read(),
         'there is a command-line option for another address')

    # 8b. a redirect of any status, to another host or to the same one, is a plain failure: no retry, nothing follows it
    for status, target in ((302, OTHER), (301, BASE), (303, OTHER), (307, OTHER), (308, BASE)):
        fake.redirect = (status, target + '/rest/v1/rpc/zz_scratch_check'); before = len(fake.calls); sleeps.clear()
        code, out = run(['zz_r=' + small])
        fake.redirect = None
        want(code == 1 and 'redirect' in out and str(status) in out and len(lines(out)) == 1 and KEY not in out,
             f'a {status} redirect was not one plain failure: ' + out)
        want(len(fake.calls) - before == 1 and not sleeps, f'a {status} redirect was followed or retried')
    want(other.calls == [], 'the host a redirect pointed at heard from the script (it carries the key)')

    # 8c. a 200 reply that echoes the key: every printed line goes through the scrub
    fake.mode = 'echo_loaded'
    code, out = run(['zz_k=' + small])
    want(code == 1 and 'already loaded' in out and KEY not in out, 'a block name echoing the key was printed: ' + out)
    fake.mode = 'echo_differs'
    code, out = run(['zz_l=' + small])
    fake.mode = None
    want(code == 1 and 'differs' in out and KEY not in out, 'a server md5 echoing the key was printed: ' + out)

    # 9. the key never printed, in any case above or in usage
    code, out = run([])
    want(code == 2 and KEY not in out, 'usage printed the key or did not exit 2')

    # 10. the suite mode: builds the blocks, loads each under a name with the commit, prints a run call per block
    code, out = run(['--suite', '--only', 'sql_send_sample_does_not_exist'])
    want(code != 0, 'the suite mode accepted an unknown test')
    some = staging_send.suite_tests()[:2]
    code, out = run(['--suite', '--only', ','.join(some), '--max-kb', '1'])
    ls = lines(out)
    runs = [ln for ln in ls if ln.startswith('python3 tools/sql_send.py run ')]
    want(code == 0 and len(runs) == 2, 'the suite mode did not print a run call per block: ' + out[-400:])
    want(all(ln.split()[-1].startswith('suite_') for ln in runs), 'the suite block names do not start suite_')
    want(any(ln.startswith('built from commit ') for ls_ in [ls] for ln in ls_), 'the suite mode does not name the commit')
    want(all(ln.split()[0] in [r.split()[-1] for r in runs] for ln in ls if ' md5=' in ln), 'a loaded name has no run call')
    want('do $suite$' not in out, 'the suite mode printed SQL')
    parsed_ls = [ln for ln in ls if ' parses: ' in ln]
    want(len(parsed_ls) == 2 and all(int(ln.split()[2]) >= 2 for ln in parsed_ls),
         'each suite block did not parse its outer block and the test inside it: ' + out[-400:])

    # 10b. --suite with a block that doesn't parse: no run call for it, the other's run call stays, exit 1
    fake.fail_in = f'-- ===== {some[1]}\n'           # only the second block's outer body holds its test's name line
    for k in [k for k in fake.rows if k[0].startswith('suite_')]:
        del fake.rows[k]                             # the suite's names carry the second: within one, they repeat
    code, out = run(['--suite', '--only', ','.join(some), '--max-kb', '1'])
    fake.fail_in = None
    ls = lines(out)
    runs = [ln for ln in ls if ln.startswith('python3 tools/sql_send.py run ')]
    badl = [ln for ln in ls if ' does not parse: ' in ln]
    want(code == 1 and len(runs) == 1 and len(badl) == 1, 'a suite block that does not parse kept its run call: ' + out[-600:])
    want(badl and runs and badl[0].split()[0] != runs[0].split()[-1], 'the run call left is the bad block\'s')
    want(badl and badl[0].split()[0].endswith('_02') and 'do block 1 of ' in badl[0], 'the bad suite block is not named: ' + out[-400:])

    # 12. a good do block: the md5 line exactly as before, then one line saying it parses, the note, the commit
    good_text = "do $wrap$\nbegin\n  raise exception 'TEST ok=1 problems=none';\nend $wrap$;\n"
    good = os.path.join(d, 'good.sql'); open(good, 'w', encoding='utf-8', newline='').write(good_text)
    before = len(fake.calls)
    code, out = run(['zz_good=' + good])
    ls = lines(out)
    want(code == 0, 'a good block did not exit 0: ' + out)
    want(ls[:1] == [f'zz_good pieces=1 chars={len(good_text)} md5={hashlib.md5(good_text.encode()).hexdigest()} ok'],
         'the md5 line of a good block changed form: ' + out)
    want(ls[1:2] == ['zz_good parses: 1 do block'], 'a good block did not say it parses: ' + out)
    want(len(ls) == 4 and 'syntax only' in ls[2] and 'missing table' in ls[2] and 'wrong column' in ls[2]
         and '"will run"' in ls[2], 'the note on what parsing cannot see is missing: ' + out)
    want(ls[-1].startswith('built from commit '), 'the commit line is not last')
    sent = [c[1] for c in fake.calls[before:] if c[0] == 'zz_scratch_parse']
    want(sent == [{'p_body': "\nbegin\n  raise exception 'TEST ok=1 problems=none';\nend "}], 'the body sent to parse is wrong: ' + repr(sent))
    want('raise exception' not in out, 'the SQL text was printed')

    # 13. nested blocks, as the builders make them: each do block sent on its own; one that doesn't parse is named
    # with the server's message, exit 1, the name stays stored, and the line says to load the fixed file anew
    inner_bad = "-- SLIP\ndeclare ok int := 0;\nbegin\n  if true then case ok when 0 then null; end; end if;\nend;"
    nested = ("do $wrap$\ndeclare res text;\nbegin\n  execute $member$ create function pg_temp.m() returns int language sql as $f$ select 1 $f$ $member$;\n"
              "  begin\n    execute $x_a$\ndo $t_a$\ndeclare n int;\nbegin\n  n := 1;\nend;\n$t_a$\n$x_a$;\n"
              "  exception when others then res := sqlerrm;\n  end;\n"
              "  begin\n    execute $x_b$\ndo $t_b$\n" + inner_bad + "\n$t_b$\n$x_b$;\n"
              "  exception when others then res := sqlerrm;\n  end;\n  raise exception '%', res;\nend $wrap$;")
    nb = os.path.join(d, 'nested.sql'); open(nb, 'w', encoding='utf-8', newline='').write(nested)
    before = len(fake.calls)
    code, out = run(['zz_okfirst=' + good, 'zz_nested=' + nb])
    ls = lines(out)
    calls = [c[0] for c in fake.calls[before:]]
    sent = [c[1]['p_body'] for c in fake.calls[before:] if c[0] == 'zz_scratch_parse']
    want(code == 1, 'a block that does not parse did not exit 1: ' + out)
    want(len(sent) == 4, f'not every do block was sent to parse (1 + 3 expected): {len(sent)}')
    want(any(ln.startswith('zz_nested pieces=') and ln.endswith(' ok') for ln in ls), 'the md5 line of the bad block is not ok')
    want('zz_okfirst parses: 1 do block' in ls, 'the good block beside a bad one did not parse')
    bad_ls = [ln for ln in ls if ln.startswith('zz_nested does not parse: ')]
    want(len(bad_ls) == 1 and 'do block 3 of 3' in bad_ls[0] and 'syntax error at or near "SLIP"' in bad_ls[0]
         and 'new name' in bad_ls[0] and 'stays stored' in bad_ls[0], 'the bad block line is wrong: ' + out)
    want(('zz_nested', 1) in fake.rows, 'the bad block was not kept stored')
    want('zz_scratch_parse' in calls and 'zz_scratch_put' not in calls[calls.index('zz_scratch_parse'):], 'a piece was stored after parsing began')
    last_check = max(i for i, c in enumerate(calls) if c == 'zz_scratch_check')
    want(all(i > last_check for i, c in enumerate(calls) if c == 'zz_scratch_parse'), 'a body was sent to parse before the md5 check')
    want(ls[-1].startswith('built from commit ') and any('syntax only' in ln for ln in ls), 'the note or the commit line is missing')

    # 14. a body is parsed only once its md5 matched: a do block stored wrongly is never sent to parse
    long_do = 'do $wrap$\nbegin\n' + '  perform 1;\n' * (staging_send.SIZE // 6) + 'end $wrap$;\n'
    ld = os.path.join(d, 'long_do.sql'); open(ld, 'w', encoding='utf-8', newline='').write(long_do)
    fake.mode = 'corrupt'; before = len(fake.calls)
    code, out = run(['zz_ld=' + ld])
    fake.mode = None
    want(code == 1 and 'differs' in out, 'a wrongly stored do block was not reported')
    want(not any(c[0] == 'zz_scratch_parse' for c in fake.calls[before:]), 'a body whose md5 differs was sent to parse')

    # 15. staging's helper is older (no zz_scratch_parse, PostgREST answers 404): one plain line naming the fix,
    # saying the blocks are stored, exit 1; no option skips parsing
    fake.mode = 'old_helper'
    code, out = run(['zz_old=' + good])
    fake.mode = None
    ls = lines(out)
    want(code == 1, 'an older helper did not exit 1')
    want(ls and ls[0].endswith(' ok'), 'the md5 line is missing with an older helper')
    olds = [ln for ln in ls if 'zz_scratch_parse' in ln]
    want(len(olds) == 1 and 'supabase/seed/staging_helper.sql' in olds[0] and 'stored' in olds[0] and KEY not in out,
         'the older-helper line is wrong: ' + out)
    src = open(staging_send.__file__).read()
    want('--no-parse' not in src and '--skip' not in src, 'there is an option to skip parsing')

    # 16. a plain migration (no do block): stored as before, not parsed, exit 0; `do` in a comment or a string is no block
    plain = "-- we do this once\ncreate table zz_t(a int);\ninsert into zz_t values (1);\nselect 'what to do';\n"
    pm = os.path.join(d, 'plain.sql'); open(pm, 'w', encoding='utf-8', newline='').write(plain)
    before = len(fake.calls)
    code, out = run(['zz_plain=' + pm])
    want(code == 0 and 'zz_plain not parsed: no do block in it' in out, 'a plain migration was not stored as before: ' + out)
    want(not any(c[0] == 'zz_scratch_parse' for c in fake.calls[before:]), 'a plain migration was sent to parse')

    # 17. settings: run from another folder, the result is the same; the key from the environment, unset, empty or set
    here = os.getcwd()
    os.chdir(d)
    try:
        code, out = run(['zz_elsewhere=' + good])
    finally:
        os.chdir(here)
    want(code == 0 and 'zz_elsewhere parses: 1 do block' in out, 'a run from another folder differs: ' + out)
    asked.clear()
    want(staging_send.read_key(env={'FS_STAGING_KEY': ''}, run=fake_run) is None and len(asked) == 1, 'an empty key setting did not fall back to the Keychain')
    asked.clear()
    want(staging_send.read_key(env={'FS_STAGING_KEY': KEY}, run=fake_run) == KEY and not asked, 'a set key was not used')
    import subprocess
    for env_key in (None, '', KEY):
        env = {k: v for k, v in os.environ.items() if k != 'FS_STAGING_KEY'}
        if env_key is not None: env['FS_STAGING_KEY'] = env_key
        r = subprocess.run([sys.executable, staging_send.__file__, '--helper-sql'], cwd=d, env=env, capture_output=True, text=True)
        want(r.returncode == 0 and r.stdout == staging_send.helper_sql(), f'--helper-sql from another folder differs (key {env_key is not None and bool(env_key)})')
        r = subprocess.run([sys.executable, staging_send.__file__, 'zz_x=' + os.path.join(d, 'missing.sql')], cwd=d, env=env, capture_output=True, text=True)
        want(r.returncode == 1 and 'no such file' in r.stdout and KEY not in r.stdout, 'a missing file was not refused before the key')

# 18. finding do blocks (Python, local): tags of any name, a tag-less $$, DO in capitals, do then a newline, `do` in a
# comment or a string with no dollar tag after it, a body holding other dollar strings, nesting at any depth
db = staging_send.do_blocks
want(db('do $a$ x $a$; do $bb_1$ y $bb_1$;') == [' x ', ' y '], 'tags of different names: ' + repr(db('do $a$ x $a$; do $bb_1$ y $bb_1$;')))
want(db('do $$ begin null; end $$;') == [' begin null; end '], 'a tag-less $$ was not found')
want(db('DO $T$ z $T$; Do $$ w $$') == [' z ', ' w '], 'DO in capitals was not found')
want(db('do\n  $t$ z $t$') == [' z '], 'do with a newline before the tag was not found')
want(db('do /* c */ $t$ z $t$') == [' z '], 'do with a comment before the tag was not found')
want(db("-- what to do\nselect 1;\n/* do */ $q$ not $q$;\nselect 'do';\nselect 'do' || $q$ no $q$;") == [], 'a do word in a comment or a string counted as a block')
want(db("-- do\n$q$ x $q$") == [], 'a do in a comment before a dollar string counted as a block')
want(db('undo $q$ x $q$; pseudo $$ y $$; x$do$ z $do$') == [], 'a word ending in do counted as a block')
want(db("select 'it''s do $$ x $$'; select E'\\' do $$ y $$';") == [], 'do inside a string counted as a block')
want(db("select 'it''s'; select \"a\"\"b\"; do $q$ y $q$;") == [' y '], 'a doubled quote ended a string or a name early')
body = " begin execute $f$ select 1 $f$; perform $$x$$; perform $1; end "
want(db('do $w$' + body + '$w$;') == [body], 'a body holding other dollar strings was cut or counted: ' + repr(db('do $w$' + body + '$w$;')))
deep = 'do $w$ begin execute $x_a$ do $t_a$ begin execute $y$ do $$ inner $$ $y$; end $t_a$ $x_a$; end $w$;'
got = db(deep)
want(len(got) == 3 and got[2] == ' inner ' and got[1].startswith(' begin execute $y$'), 'nested do blocks were not all found in order: ' + repr(got))
want(db('select 1;') == [] and db('') == [] and db('do $t$ no end') == [], 'a text with no closed do block was not empty')
built = staging_send.do_blocks(open(os.path.join(ROOT, 'tools', 'rollback_tests', 'test_member.sql')).read())
want(built == [], 'the test member file (dollar strings, no do block) counted a block')

# 11. the helper SQL: made from sql_send's setup text, staging only, closed to members, never runs what it stores
helper = staging_send.helper_sql()
path = os.path.join(ROOT, 'supabase', 'seed', 'staging_helper.sql')
want(os.path.exists(path) and open(path, encoding='utf-8').read() == helper,
     'supabase/seed/staging_helper.sql is not what `staging_send.py --helper-sql` makes')
for stmt in sql_send.setup_sql().splitlines():
    want(stmt.strip() in helper, 'the helper does not make the table with sql_send setup text: ' + stmt[:60])
low = helper.lower()
body_uses = [ln for ln in low.splitlines() if 'p_body' in ln]
# the one `execute` in the helper makes a throwaway function whose body is p_body as a quoted literal (%L): Postgres
# parses it there and never calls it; p_body is never given to execute as a statement
PROBE = ("    execute pg_catalog.format('create function pg_temp.zz_scratch_parse_probe() returns void language plpgsql as %l', p_body);")
execs = [ln for ln in low.splitlines() if 'execute' in ln and 'grant execute' not in ln and not ln.lstrip().startswith('--')]
want(execs == [PROBE], 'the helper executes something other than the parse probe: ' + repr(execs))
want([ln for ln in body_uses if 'execute' in ln] == [PROBE], 'the helper runs what it stores')
want('execute p_body' not in low and 'execute q' not in low and '%s' not in low and '%i' not in low, 'the helper runs what it stores')
want(' update ' not in low and 'delete' not in low and 'truncate' not in low and 'drop' not in low,
     'the helper updates, deletes or drops (not even in a comment: the rollback removes the parse function\'s probe)')
want(low.count('if private.is_production() then') >= 3, 'a helper function does not refuse production first')
# the file's own guard asks one question, as its functions do: staging may hold an account that is not a seed one
# (Tim's sign-in probe), and a guard that also read the accounts stopped the file there (working-notes 18)
guard = helper.split('do $guard$ begin\n', 1)[1].split('\nend $guard$;', 1)[0] if helper.count('do $guard$ begin\n') == 1 and '\nend $guard$;' in helper else ''
want(guard.startswith('  if private.is_production() then\n    raise exception ') and guard.endswith('\n  end if;'),
     'the helper file has no guard block that tests private.is_production() alone: ' + repr(guard[:120]))
want('auth.users' not in low, 'the helper reads the accounts (its guard asks private.is_production() only)')
want(helper.index('do $guard$ begin') < helper.index('create or replace function'), 'the helper\'s guard does not come before its functions')
for fn in ('public.zz_scratch_put(text, integer, text)', 'public.zz_scratch_check(text[])', 'public.zz_scratch_parse(text)'):
    want(f'revoke all on function {fn} from public, anon, authenticated;' in helper, f'{fn} is not closed to members')
    want(f'grant execute on function {fn} to service_role;' in helper, f'{fn} is not granted to service_role')
want(low.count('security definer set search_path = \'\'') == 3, 'a helper function is not a definer with an empty search path')
parse_fn = low.split('create or replace function public.zz_scratch_parse(p_body text) returns text')[-1].split('end $f$;')[0]
want('create or replace function public.zz_scratch_parse(p_body text) returns text' in low, 'the helper has no parse function')
want("security definer set search_path = '' set check_function_bodies = on as $f$" in parse_fn, 'the parse function does not set check_function_bodies on')
want(parse_fn.count('raise exception') >= 3 and 'exception when others then' in parse_fn and 'msg := sqlerrm;' in parse_fn
     and parse_fn.index('made := true;') < parse_fn.index("raise exception 'zz_scratch_parse: parsed") < parse_fn.index('exception when others then'),
     'the parse function does not always end its sub-block by raising, or does not return the message')
want('zz_scratch_parse_probe()' in parse_fn and 'select pg_temp' not in parse_fn and 'perform pg_temp' not in parse_fn,
     'the parse function calls the function it made')
want('supabase/migrations' not in helper or 'never' in low, 'the helper points at the migrations')
seed = open(os.path.join(ROOT, 'supabase', 'seed', 'staging.sql'), encoding='utf-8').read()
want(helper in seed, 'the staging seed does not repeat the helper word for word')
mig = os.path.join(ROOT, 'supabase', 'migrations')
want(not any('zz_scratch_put' in open(os.path.join(mig, f), encoding='utf-8').read() for f in os.listdir(mig) if f.endswith('.sql')),
     'the helper is in a migration (migrations reach production)')

server.shutdown(); server.server_close(); thread.join(5)
oserver.shutdown(); oserver.server_close(); othread.join(5)
for p_ in (port, oport):
    s = socket.socket()
    want(s.connect_ex(('127.0.0.1', p_)) != 0, f'the fake server port {p_} is still open')
    s.close()
print('errors:', errors)
sys.exit(1 if errors else 0)
