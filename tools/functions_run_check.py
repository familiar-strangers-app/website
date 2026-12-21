"""tools/functions_run.py with no network, no Keychain and no real key: a fake client stands in for staging. Mode 1:
every row of the table of real answers passes; each kind of failure (a gateway refusal where the config says the
sign-in check is off, a function answering where the gateway should refuse, a wrong status or body, a redirect) is
FAILED with its status and at most 120 characters; a connection failure is retried and said to be no answer; the key
goes only to the two keyed calls, to staging, and is never in what it prints. Modes 2 and 3: the printed SQL names
the five calls, reads the cron secret inside the database, holds no secret and no statement that raises Supabase's
prompt, and the off-production text it looks for is send.ts's. Ends 'errors: []'."""
import io, json, os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import functions_run as fr

errors = []
def want(cond, what):
    if not cond: errors.append(what)

KEY = 'sb_secret_TESTONLY_not_a_real_key_7f3a9c'
BASE = 'https://qdybanmddwohqfnthvzb.supabase.co/functions/v1/'
GATEWAY = json.dumps({'code': 'UNAUTHORIZED_NO_AUTH_HEADER', 'message': 'Missing authorization header'})

# The real answers the lead read on staging, 22 Dec (no key, no secret), and the two keyed answers read from the source.
REAL = {
    ('POST', 'emails', False): (401, 'no'), ('POST', 'reminders', False): (401, 'no'),
    ('POST', 'wire-images', False): (401, 'no'), ('POST', 'wire-process', False): (401, 'no'),
    ('POST', 'account-delete', False): (401, '{"error":"not signed in"}'),
    ('GET', 'email-stop?t=x', False): (404, 'Not found'),
    ('GET', 'resend-webhook', False): (200, '{"secret_set":false}'), ('GET', 'wire-inbound', False): (200, '{"secret_set":false}'),
    ('POST', 'ops-check', False): (503, '{"error":"not set up"}'),
    ('POST', 'welcome', False): (401, GATEWAY), ('POST', 'wire-admin', False): (401, GATEWAY),
    ('POST', 'welcome', True): (403, '{"error":"not allowed"}'), ('POST', 'wire-admin', True): (400, '{"error":"bad id"}'),
}


class Fake:
    """Answers from REAL, with changes; `none` maps a call to how many tries get no answer (None: every try)."""
    def __init__(self, change=None, none=None, redirect=()):
        self.answers, self.none, self.redirect, self.calls = dict(REAL), dict(none or {}), redirect, []
        self.answers.update(change or {})
    def __call__(self, method, url, headers, body):
        self.calls.append((method, url, dict(headers), body))
        want(url.startswith(BASE), f'every call goes to staging: {url}')
        fn = url[len(BASE):]
        keyed = 'Authorization' in headers
        k = (method, fn, keyed)
        if fn in self.redirect:
            raise fr.Failed('refused: staging answered with a redirect (HTTP 302); the key is never sent on')
        if k in self.none:
            left = self.none[k]
            if left is None or left > 0:
                if left: self.none[k] = left - 1
                raise fr.NoAnswer('no answer (ConnectionResetError)')
        if k not in self.answers:
            return 404, '{"code":"NOT_FOUND","message":"Requested function was not found"}'
        return self.answers[k]


def run(argv=('--staging',), fake=None, key=KEY, config=None):
    out = io.StringIO()
    fake = fake or Fake()
    sleeps = []
    code = fr.main(list(argv), out=out, _key_reader=lambda: key, _send=fake, _sleep=sleeps.append, _config=config)
    return code, out.getvalue(), fake, sleeps


def line(text, fn):
    m = re.search(rf'^{re.escape(fn)} .*$', text, re.M)
    return m.group(0) if m else ''


# ---------- mode 1: every row of the table passes ----------
code, text, fake, sleeps = run()
want(code == 0, f'every real answer passes: {text}')
want(text.strip().splitlines()[-1] == 'FUNCTIONS (from the Mac) ok=11 failed=none', f'the last line: {text}')
want(all(line(text, fn).startswith(f'{fn} ok') for fn in fr.FUNCTIONS), f'one ok line per function: {text}')
want(len(fake.calls) == 13 and not sleeps, f'eleven calls plus the two keyed ones, no retry: {len(fake.calls)}')
keyed = [(m, u) for m, u, h, b in fake.calls if KEY in json.dumps(h)]
want(sorted(u[len(BASE):] for _, u in keyed) == ['welcome', 'wire-admin'], f'the key goes only to the two keyed calls: {keyed}')
want(all(h.get('Authorization') == 'Bearer ' + KEY and h.get('apikey') == KEY for m, u, h, b in fake.calls if KEY in json.dumps(h)),
     'the keyed calls carry it as Authorization: Bearer and apikey')
order = [(u[len(BASE):], 'Authorization' in h) for m, u, h, b in fake.calls if u.endswith(('welcome', 'wire-admin'))]
want(order == [('welcome', False), ('welcome', True), ('wire-admin', False), ('wire-admin', True)], f'no key first, then the key: {order}')
want(KEY not in text, 'the key is never printed')
methods = {u[len(BASE):]: m for m, u, h, b in fake.calls}
want(methods['email-stop?t=x'] == 'GET' and methods['resend-webhook'] == 'GET' and methods['wire-inbound'] == 'GET'
     and methods['emails'] == 'POST' and methods['ops-check'] == 'POST', f'each call\'s method: {methods}')
want(all('x-cron-secret' not in {k.lower() for k in h} for m, u, h, b in fake.calls), 'no cron secret is sent from the Mac')

# the other accepted answers
code, text, *_ = run(fake=Fake({('POST', 'ops-check', False): (401, '{"error":"no"}'),
                                ('GET', 'resend-webhook', False): (200, '{"secret_set":true}')}))
want(code == 0 and 'failed=none' in text, f'ops-check with its secret set (401 no) and secret_set true pass: {text}')

# ---------- each kind of failure ----------
def fails(change, fn, *bits, why):
    code, text, fake, sleeps = run(fake=Fake(change))
    ln = line(text, fn)
    want(code == 1 and ln.startswith(f'{fn} FAILED') and all(b in ln for b in bits)
         and text.strip().splitlines()[-1] == f'FUNCTIONS (from the Mac) ok=10 failed={fn}', f'{why}: {text}')
    return ln, sleeps

ln, sleeps = fails({('POST', 'emails', False): (401, GATEWAY)}, 'emails', 'HTTP 401', 'gateway',
                   why='a gateway refusal where the config says the sign-in check is off')
want(len(sleeps) == fr.TRIES - 1, f'a failing answer is tried {fr.TRIES} times before it counts: {sleeps}')
fails({('POST', 'welcome', False): (403, '{"error":"not allowed"}')}, 'welcome', 'HTTP 403', 'without a token',
      why='the function answered where the gateway should refuse (the sign-in check is off)')
fails({('POST', 'wire-admin', True): (401, '{"code":"UNAUTHORIZED_INVALID_JWT_FORMAT","message":"Invalid JWT"}')}, 'wire-admin',
      'HTTP 401', 'with the key', why='the gateway refused the key')
fails({('GET', 'resend-webhook', False): (500, 'boom ' * 60)}, 'resend-webhook', 'HTTP 500', why='a wrong status')
fails({('POST', 'account-delete', False): (401, '{"error":"no"}')}, 'account-delete', 'HTTP 401', why='a wrong body')
fails({('GET', 'wire-inbound', False): (200, '{"secret_set":"yes"}')}, 'wire-inbound', 'HTTP 200', why='secret_set not a boolean')
fails({('GET', 'email-stop?t=x', False): (404, '{"code":"NOT_FOUND","message":"Requested function was not found"}')}, 'email-stop',
      'HTTP 404', why='a function that is not deployed')
ln, _ = fails({('GET', 'resend-webhook', False): (500, 'x' * 500)}, 'resend-webhook', why='a long body')
want(len(ln.split('HTTP 500 ', 1)[-1]) <= 120, f'at most 120 characters of the body: {ln}')
ln, _ = fails({('POST', 'wire-admin', True): (500, 'echo ' + KEY + ' and more')}, 'wire-admin', '[key hidden]', why='a body holding the key')
code, text, *_ = run(fake=Fake({('POST', 'wire-admin', True): (500, 'x' * 100 + KEY)}))
want(KEY not in text and KEY[:20] not in text, f'the key is scrubbed before the body is cut: {line(text, "wire-admin")}')
code, text, *_ = run(fake=Fake(redirect=('ops-check',)))
want(code == 1 and line(text, 'ops-check').startswith('ops-check FAILED') and 'redirect' in line(text, 'ops-check'), f'a redirect fails: {text}')

# ---------- a connection failure: retried, and said to be no answer ----------
code, text, fake, sleeps = run(fake=Fake(none={('POST', 'reminders', False): 2}))
want(code == 0 and line(text, 'reminders').startswith('reminders ok') and len(sleeps) == 2, f'two lost tries, then an answer: ok ({text})')
code, text, fake, sleeps = run(fake=Fake(none={('POST', 'reminders', False): None}))
ln = line(text, 'reminders')
want(code == 1 and 'NO ANSWER' in ln and 'not a verdict on the function' in ln and 'ConnectionResetError' in ln, f'no answer at all: {ln}')
want(sum(1 for m, u, h, b in fake.calls if u.endswith('/reminders')) == fr.TRIES, 'tried TRIES times')
want(text.strip().splitlines()[-1] == 'FUNCTIONS (from the Mac) ok=10 failed=none no_answer=reminders', f'the last line names it apart: {text}')

# ---------- no key, options, the config ----------
code, text, fake, _ = run(key=None)
want(code == 1 and 'security add-generic-password' in text and not fake.calls, f'no key: a plain line, nothing sent: {text}')
for argv, why in ([[], 'no option'], [['--production'], 'production'], [['--staging', '--production'], 'both'],
                  [['--staging', '--url', 'https://example.com'], 'an address'], [['--staging', '--ref', 'wbxeqxogzdcguwahoqnp'], 'a ref'],
                  [['--staging', 'emails'], 'a function name'], [['--staging', '--read'], '--read with nothing'],
                  [['--staging', '--sql', '--read', '{}'], '--sql with --read']):
    code, text, fake, _ = run(argv)
    want(code != 0 and not fake.calls, f'refused: {why} ({text.strip()[:200]})')
cfg = open(os.path.join(ROOT, 'supabase', 'config.toml'), encoding='utf-8').read()
code, text, fake, _ = run(config=cfg.replace('[functions.wire-admin]\nverify_jwt = true', '[functions.wire-admin]\nverify_jwt = false'))
want(code == 1 and not fake.calls and 'wire-admin' in text and 'config' in text, f'a config that differs from the table is refused: {text}')
code, text, fake, _ = run(config='[functions.emails]\nverify_jwt = maybe\n')
want(code == 1 and not fake.calls and 'config.toml' in text, f'an odd config is refused: {text}')
want(fr.REF == 'qdybanmddwohqfnthvzb' and fr.BASE == BASE, 'staging\'s ref is fixed')
try:
    fr.send('POST', 'https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/emails', {}, '{}')
    want(False, 'send refuses any other address')
except fr.Failed as e:
    want('staging' in str(e), 'send refuses any other address')
import importlib.util, urllib.request
saved = dict(os.environ)
try:
    os.environ.update({'HTTPS_PROXY': 'http://proxy.evil.invalid:8080', 'https_proxy': 'http://proxy.evil.invalid:8080'})
    spec = importlib.util.spec_from_file_location('functions_run_fresh', fr.__file__)
    fresh = importlib.util.module_from_spec(spec); spec.loader.exec_module(fresh)
finally:
    os.environ.clear(); os.environ.update(saved)
want(not [h.proxies for h in fresh.OPENER.handlers if isinstance(h, urllib.request.ProxyHandler) and h.proxies],
     'the opener, made with proxy variables set, ignores them')
want(any(h.__class__.__name__ == 'NoRedirect' for h in fr.OPENER.handlers), 'the opener refuses redirects')

# ---------- mode 2: the SQL that calls the five with the cron secret ----------
def outside_strings(sql):
    """The SQL with every '…' literal emptied, so words in strings don't count."""
    return re.sub(r"'(?:[^']|'')*'", "''", sql)

PROMPT = re.compile(r'\b(drop|delete|truncate|alter|update)\b', re.I)
code, sql, fake, _ = run(['--staging', '--sql'])
want(code == 0 and not fake.calls, '--sql calls nothing')
bare = outside_strings(sql)
for fn, how in (('emails', 'http_post'), ('reminders', 'http_post'), ('account-delete', 'http_post'),
                ('wire-process?selftest', 'http_get'), ('wire-images?selftest', 'http_get')):
    want(re.search(rf"net\.{how}\(\s*url\s*:=\s*c\.base\s*\|\|\s*'/functions/v1/{re.escape(fn)}'", sql), f'--sql calls {fn} with {how}')
want(sql.count('net.http_') == 5, '--sql makes exactly five calls')
want("vault.decrypted_secrets" in sql and "'cron_secret'" in sql and 'private.project_url()' in sql, '--sql reads the secret and the address inside the database')
want('call_edge' not in sql, '--sql does not go through private.call_edge')
want(not PROMPT.search(bare), f'--sql holds no word that raises the prompt as a statement: {PROMPT.findall(bare)}')
want(not re.search(r'\bdo\s*\$', bare, re.I), '--sql has no do block')
want(KEY not in sql and 'sb_secret' not in sql and 'whsec' not in sql and 'eyJ' not in sql, '--sql holds no secret')
want(bare.count('(') == bare.count(')') and sql.count("'") % 2 == 0 and bare.strip().endswith(';') and bare.count(';') == 1,
     '--sql is one statement with balanced brackets and quotes')
want("'https://qdybanmddwohqfnthvzb.supabase.co'" in sql and 'is_production' in sql, '--sql runs on staging only')
want(re.search(r'\bselect\b', bare, re.I) and 'x-cron-secret' in sql, '--sql is a select that sends the secret header')

# ---------- mode 3: reading the answers ----------
IDS = {'emails': 101, 'reminders': 102, 'account-delete': 103, 'wire-process': 104, 'wire-images': 105}
code, sql, fake, _ = run(['--staging', '--read', json.dumps(IDS)])
want(code == 0 and not fake.calls, '--read calls nothing')
bare = outside_strings(sql)
want(all(re.search(rf"\('{re.escape(fn)}',\s*{i}\)", sql) for fn, i in IDS.items()), f'--read names each id: {sql[:400]}')
want('net._http_response' in sql and "'waiting'" in sql and "'FUNCTIONS (cron) ok='" in sql, '--read reads the answers and has the last line')
send_ts = open(os.path.join(ROOT, 'supabase', 'functions', '_shared', 'mail', 'send.ts'), encoding='utf-8').read()
m = re.search(r'''export const sendingTo = \(allowAll: boolean\) => \(allowAll \? 'everyone' : "([^"]+)"\);''', send_ts)
want(m and m.group(1) == fr.OFF_PRODUCTION, f'functions_run.py\'s off-production text is send.ts\'s: {m and m.group(1)!r}')
want(m and ('"sending_to":"' + m.group(1) + '"').replace("'", "''") in sql, '--read looks for that text in the answer')
uses = re.findall(r'.{0,12}\bcontent\b', bare)
want(uses and all(u.endswith('coalesce(h.content') for u in uses) and not re.search(r'\bh\.\*|\*\s*from', bare),
     f'--read reads a body only inside a test, never returns one: {uses}')
want(not PROMPT.search(bare) and not re.search(r'\bdo\s*\$', bare, re.I), '--read holds no prompt word and no do block')
want(bare.count('(') == bare.count(')') and sql.count("'") % 2 == 0 and bare.count(';') == 1, '--read is one balanced statement')
for bad, why in (('{"emails": 1}', 'a name missing'), (json.dumps({**IDS, 'welcome': 6}), 'an extra name'),
                 (json.dumps({**IDS, 'emails': 'x'}), 'an id that is not a number'), (json.dumps({**IDS, 'emails': True}), 'true as an id'),
                 ('not json', 'not JSON'), (json.dumps({**IDS, 'emails': "1); select 1; --"}), 'text as an id')):
    code, text, fake, _ = run(['--staging', '--read', bad])
    want(code != 0 and 'select' not in text.lower().replace('select 1', ''), f'--read refuses {why}: {text[:200]}')
code, sql, fake, _ = run(['--staging', '--read', json.dumps([{'requests': IDS}])])
want(code == 0 and "('emails', 101)" in sql, '--read also takes the result row as execute_sql gives it')
code, sql, fake, _ = run(['--staging', '--read', json.dumps({'refused': 'production'})])
want(code != 0, '--read refuses the refused answer')

print('errors:', errors)
sys.exit(1 if errors else 0)
