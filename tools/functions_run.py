"""Calls each edge function once on staging and checks its answer, after a staging deploy (ticket 41, 22 Dec 2026).

  python3 tools/functions_run.py --staging
      calls each of the eleven functions once from the Mac and checks the answer. One line per function (`ok`, or
      `FAILED` with the status and at most 120 characters of the body, or `NO ANSWER` when staging couldn't be
      reached), then `FUNCTIONS (from the Mac) ok=<n> failed=<names or none>` (and ` no_answer=<names>` when some
      couldn't be reached). Exits 0 only when every one passed.
  python3 tools/functions_run.py --staging --sql [--with-account-delete]
      prints one SQL statement to send to staging with execute_sql. It calls emails, reminders and the self-tests of
      wire-process and wire-images with the cron secret, which it reads inside the database (as private.call_edge
      does, without going through it, so no job record is written), and returns the request ids as one JSON value.
      --with-account-delete adds the account-delete call. Careful: that is the real daily deletion run, which
      deletes every staging account that is due, for real, and needs Tim's yes each time. Without it, account-delete is covered by
      the call from the Mac only.
  python3 tools/functions_run.py --staging --read '<that JSON>'
      prints a second statement that reads those answers (four, or five with account-delete) and returns, per
      function, only the status and pass, fail or waiting (computed in SQL, never the body), then
      `FUNCTIONS (cron) ok=<n> failed=<…> waiting=<…>`, counting only the calls asked for. A pass means the run
      worked: emails and reminders with every failed count 0, no errors and the off-production `sending_to`;
      account-delete with no failures; each self-test answering ok.

The calls from the Mac carry no secret. For the nine functions whose sign-in check is off (supabase/config.toml),
the function's own refusal is the pass and a refusal by Supabase's gateway is a failure. For the two whose check is
on, the gateway's refusal of a call with no token is the pass, and then a call with staging's key must get an answer
from the function's own code. Each call is tried up to TRIES times before it counts; a call that never got an answer
is said to be a connection failure, not a verdict on the function. "Log only": off production, emails and reminders
mail only Resend's test addresses and the owner's mailbox and say so in `sending_to` (send.ts), which --read checks.

Staging only: its ref is fixed below and no option takes another address. The key is staging's secret key, read as
tools/staging_send.py reads it (Keychain item `fs-staging-key`, or FS_STAGING_KEY), sent only to staging's address,
never printed: everything printed is scrubbed of it. Proxy variables are ignored and a redirect is refused, so the key
goes nowhere else.
"""
import json, os, re, socket, sys, time
import urllib.error, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import staging_send
import deploy_functions

REF = staging_send.REF                       # staging; nothing else is accepted
BASE = f'https://{REF}.supabase.co/functions/v1/'
ORIGIN = f'https://{REF}.supabase.co'
FUNCTIONS = deploy_functions.FUNCTIONS
TRIES = 3
TIMEOUT = 60
BODY = 120                                   # characters of a body shown on a FAILED line
# sendingTo(false) in supabase/functions/_shared/mail/send.ts; tools/functions_run_check.py keeps the two in step
OFF_PRODUCTION = "test addresses and the owner's mailbox only"
Failed = staging_send.Failed


class NoAnswer(Exception):
    """Staging couldn't be reached on this try."""


def _json(text):
    try:
        return json.loads(text)
    except ValueError:
        return None


def gateway(status, text):
    """True when the answer is Supabase's gateway refusing a call (its sign-in check), not the function's own."""
    j = _json(text)
    return status == 401 and isinstance(j, dict) and str(j.get('code', '')).startswith('UNAUTHORIZED')


# Each function's call and the answer its own code gives it (the lead's calls on staging, 22 Dec, and the source).
# vj: the sign-in check this table expects (supabase/config.toml must agree). keyed: the function's own call goes
# with staging's key (only where the check is on).
def _plain(status, word):
    return lambda s, t: s == status and t.strip() == word


def _is(status, *objs):
    return lambda s, t: s == status and _json(t) in objs


CALLS = {
    'account-delete': dict(vj=False, method='POST', path='account-delete', ok=_is(401, {'error': 'not signed in'})),
    'email-stop': dict(vj=False, method='GET', path='email-stop?t=x', ok=_plain(404, 'Not found')),
    'emails': dict(vj=False, method='POST', path='emails', ok=_plain(401, 'no')),
    'ops-check': dict(vj=False, method='POST', path='ops-check',
                      ok=lambda s, t: _is(503, {'error': 'not set up'})(s, t) or _is(401, {'error': 'no'})(s, t)),
    'reminders': dict(vj=False, method='POST', path='reminders', ok=_plain(401, 'no')),
    'resend-webhook': dict(vj=False, method='GET', path='resend-webhook', ok=_is(200, {'secret_set': False}, {'secret_set': True})),
    # welcome: the key is no admin's sign-in, so may_answer_signups() isn't answered yes: 403 before anything is read or sent
    'welcome': dict(vj=True, method='POST', path='welcome', ok=_is(403, {'error': 'not allowed'})),
    # wire-admin: a Bearer header, then the body's id is checked first: {} has none, so 400 before any read
    'wire-admin': dict(vj=True, method='POST', path='wire-admin', ok=_is(400, {'error': 'bad id'})),
    'wire-images': dict(vj=False, method='POST', path='wire-images', ok=_plain(401, 'no')),
    'wire-inbound': dict(vj=False, method='GET', path='wire-inbound', ok=_is(200, {'secret_set': False}, {'secret_set': True})),
    'wire-process': dict(vj=False, method='POST', path='wire-process', ok=_plain(401, 'no')),
}
GATE = lambda s, t: s == 401 and isinstance(_json(t), dict) and _json(t).get('code') == 'UNAUTHORIZED_NO_AUTH_HEADER'

# An empty ProxyHandler (proxy variables ignored) and staging_send's NoRedirect (any redirect is a failure).
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), staging_send.NoRedirect)


def send(method, url, headers, body, timeout=TIMEOUT):
    """One HTTPS call to a staging function: (status, body text) for any HTTP answer; NoAnswer when there was none;
    Failed for a redirect or any address but staging's."""
    if not url.startswith(BASE):
        raise Failed('refused: this tool calls staging\'s functions only')
    data = body.encode('utf-8') if body is not None else None
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with OPENER.open(req, timeout=timeout) as r:
            return r.status, r.read().decode('utf-8', 'replace')
    except urllib.error.HTTPError as e:
        if 300 <= e.code < 400:
            raise staging_send.redirect_refused(e.code)
        try:
            text = (e.read() or b'').decode('utf-8', 'replace')
        except OSError:
            text = ''
        return e.code, text
    except (socket.timeout, TimeoutError):
        raise NoAnswer('no answer (timed out)')
    except urllib.error.URLError as e:
        if isinstance(e.reason, (socket.timeout, TimeoutError)):
            raise NoAnswer('no answer (timed out)')
        raise NoAnswer(f'no answer ({e.reason})')
    except (ConnectionError, OSError) as e:
        raise NoAnswer(f'no answer ({e.__class__.__name__})')


def shown(text, key):
    """A body as a FAILED line shows it: the key scrubbed first, then one line, at most BODY characters."""
    text = str(text)
    if key:
        text = text.replace(key, '[key hidden]')
    return ' '.join(text.split())[:BODY]


def attempt(fn, key, keyed, test, send, sleep):
    """One call, tried up to TRIES times until its answer passes `test`. ('ok'|'failed'|'no answer', detail)."""
    spec = CALLS[fn]
    headers = {'Accept': 'application/json', 'User-Agent': 'fs-functions-run'}
    body = None
    if spec['method'] == 'POST':
        headers['Content-Type'] = 'application/json'
        body = '{}'
    if keyed:
        headers['Authorization'] = 'Bearer ' + key
        headers['apikey'] = key
    last = None
    for i in range(TRIES):
        if i:
            sleep(2 * i)
        try:
            status, text = send(spec['method'], BASE + spec['path'], headers, body)
        except NoAnswer as e:
            last = ('no answer', str(e))
            continue
        except Failed as e:
            return 'failed', str(e)
        if test(status, text):
            return 'ok', f'{status}'
        last = ('failed', (status, text))
    return last


def check_config(text):
    """The config (supabase/config.toml's text) read strictly, and refused when it disagrees with CALLS."""
    try:
        cfg = deploy_functions.read_config(text)
    except deploy_functions.Failed as e:
        raise Failed(str(e))
    if sorted(cfg) != sorted(FUNCTIONS):
        raise Failed(f'refused: supabase/config.toml does not name exactly the eleven functions')
    for fn in FUNCTIONS:
        if cfg[fn] != CALLS[fn]['vj']:
            raise Failed(f'refused: supabase/config.toml says {fn} verify_jwt={str(cfg[fn]).lower()}, but this tool\'s '
                         f'table expects {str(CALLS[fn]["vj"]).lower()}; update the table (and its check) first')
    return cfg


def run_mac(key, send, sleep, out):
    ok, failed, lost = [], [], []
    for fn in FUNCTIONS:
        spec = CALLS[fn]
        steps = ([('without a token', False, GATE), ('with the key', True, spec['ok'])] if spec['vj']
                 else [('without a token', False, spec['ok'])])
        verdict = None
        for label, keyed, test in steps:
            kind, detail = attempt(fn, key, keyed, test, send, sleep)
            if kind == 'ok':
                continue
            if kind == 'no answer':
                verdict = (f'{fn} NO ANSWER {label} after {TRIES} tries ({detail}): a connection failure, not a verdict on '
                           f'the function', lost)
            elif isinstance(detail, str):
                verdict = (f'{fn} FAILED {label}: {detail}', failed)
            else:
                status, text = detail
                why = ''
                if gateway(status, text) and not keyed and not spec['vj']:
                    why = ' (Supabase\'s gateway refused it: its sign-in check is on, the config says off)'
                elif gateway(status, text) and keyed:
                    why = ' (Supabase\'s gateway refused the key)'
                elif spec['vj'] and not keyed:
                    why = ' (the function answered: the gateway\'s sign-in check is off?)'
                verdict = (f'{fn} FAILED {label}{why}: HTTP {status} {shown(text, key)}', failed)
            break
        if verdict is None:
            print(f'{fn} ok' + (' (the gateway refuses it without a token; with the key the function answers)' if spec['vj'] else ''),
                  file=out)
            ok.append(fn)
        else:
            print(verdict[0].rstrip(), file=out)
            verdict[1].append(fn)
    last = f'FUNCTIONS (from the Mac) ok={len(ok)} failed={",".join(failed) or "none"}'
    if lost:
        last += f' no_answer={",".join(lost)}'
    print(last, file=out)
    return 0 if not failed and not lost else 1


# ---------- the cron calls, as SQL for the lead to send ----------
CRON = (('emails', 'post', 'emails'), ('reminders', 'post', 'reminders'), ('account-delete', 'post', 'account-delete'),
        ('wire-process', 'get', 'wire-process?selftest'), ('wire-images', 'get', 'wire-images?selftest'))
DELETES = 'account-delete'                  # the real daily deletion run: only with --with-account-delete (Tim's yes)
DELETE_WARNING = ('account-delete is the real daily deletion run: it deletes every staging account that is due, for '
                  'real, and needs Tim\'s yes each time')
CRON_NAMES = tuple(n for n, _, _ in CRON)


def q(text):
    return "'" + str(text).replace("'", "''") + "'"


def cron_sql(with_delete=False):
    calls = []
    for name, how, path in CRON:
        if name == DELETES and not with_delete:
            continue
        if how == 'post':
            calls.append(f"      {q(name)}, net.http_post(url := c.base || {q('/functions/v1/' + path)}, body := '{{}}'::jsonb,\n"
                         f"        headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', c.sec),"
                         f" timeout_milliseconds := 60000)")
        else:
            calls.append(f"      {q(name)}, net.http_get(url := c.base || {q('/functions/v1/' + path)},\n"
                         f"        headers := jsonb_build_object('x-cron-secret', c.sec), timeout_milliseconds := 60000)")
    body = ',\n'.join(calls)
    head = f'-- tools/functions_run.py --staging --sql (ticket 41). Staging only: {len(calls)} calls with the cron secret, read here.\n'
    if with_delete:
        head += f'-- WARNING: {DELETE_WARNING}.\n'
    return head + f"""select case
  when c.base = {q(ORIGIN)} and not private.is_production() and c.sec is not null then
    jsonb_build_object(
{body})
  else jsonb_build_object('refused', 'not staging, or no project_url or cron_secret in the vault')
  end as requests
from (select private.project_url() as base,
             (select s.decrypted_secret from vault.decrypted_secrets s where s.name = 'cron_secret' limit 1) as sec) c;
"""


def read_ids(text):
    """The request ids from --sql's answer (the four, or five with account-delete): the JSON object, or execute_sql's
    row holding it. Anything else is one plain refusal."""
    plain = 'refused: --read takes the JSON that --sql returned'
    try:
        v = json.loads(text)
        if isinstance(v, list) and len(v) == 1 and isinstance(v[0], dict) and len(v[0]) == 1:
            v = next(iter(v[0].values()))
            if isinstance(v, str):
                v = json.loads(v)
    except (ValueError, TypeError, RecursionError):
        raise Failed(plain)
    need = [n for n in CRON_NAMES if n != DELETES]
    if not isinstance(v, dict) or not all(isinstance(k, str) for k in v):
        raise Failed(plain)
    unknown = sorted(k for k in v if k not in CRON_NAMES)
    if unknown or not all(n in v for n in need):
        raise Failed(f'refused: --read wants {", ".join(need)} (and {DELETES} if it was called), each with its request id'
                     + (f'; unknown: {", ".join(unknown)}' if unknown else ''))
    bad = [k for k, i in v.items() if isinstance(i, bool) or not isinstance(i, int) or i < 1]
    if bad:
        raise Failed(f'refused: not a request id: {", ".join(sorted(bad))}')
    return v


def read_sql(ids):
    sending = q('"sending_to":"' + OFF_PRODUCTION + '"')
    names = [n for n in CRON_NAMES if n in ids]
    order = 'array[' + ', '.join(q(n) for n in names) + ']'
    values = ', '.join(f'({q(n)}, {ids[n]})' for n in names)
    return f"""-- tools/functions_run.py --staging --read (ticket 41): status and pass, fail or waiting per call, never a body.
with ids(fn, id) as (values {values}),
got as (
  select i.fn, h.id is not null as answered, h.status_code,
    case i.fn
      when 'emails' then strpos(coalesce(h.content, ''), {sending}) > 0
        and strpos(coalesce(h.content, ''), '"errors":[]') > 0
        and coalesce(h.content, '') !~ '_failed":[1-9]'
        and coalesce(h.content, '') ~ '^\\{{"invites":[0-9]+,"invites_failed":0,"guests":[0-9]+,"guests_failed":0,"confirms":[0-9]+,"confirms_failed":0,"work_confirms":[0-9]+,"work_confirms_failed":0,"thanks":[0-9]+,"thanks_failed":0,"errors":\\[\\],"wire":'
      when 'reminders' then strpos(coalesce(h.content, ''), {sending}) > 0
        and coalesce(h.content, '') ~ '^\\{{"due":[0-9]+,"sent":[0-9]+,"failed":0,"errors":\\[\\],"sending_to":'
      when 'account-delete' then coalesce(h.content, '') ~ '^\\{{"due":[0-9]+,"deleted":[0-9]+,"failed":\\[\\],"pictures_left":\\[.*\\]\\}}$'
      else left(coalesce(h.content, ''), 10) = '{{"ok":true'
    end as good
  from ids i left join net._http_response h on h.id = i.id
),
v as (
  select array_position({order}, fn) as n, fn, status_code,
    case when not answered then 'waiting' when status_code = 200 and coalesce(good, false) then 'pass' else 'fail' end as result
  from got
)
select n, fn, status_code as status, result from v
union all
select 99, 'FUNCTIONS (cron) ok=' || count(*) filter (where result = 'pass')
  || ' failed=' || coalesce(string_agg(fn, ',' order by n) filter (where result = 'fail'), 'none')
  || ' waiting=' || coalesce(string_agg(fn, ',' order by n) filter (where result = 'waiting'), 'none'), null, null
from v
order by 1;
"""


USAGE = __doc__.split('\n\n')[1]


def parse(argv):
    o = {'sql': False, 'read': None, 'delete': False}
    if argv.count('--staging') != 1:
        raise Failed('refused: give --staging (this tool runs on staging only)')
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--staging':
            pass
        elif a == '--sql':
            o['sql'] = True
        elif a == '--with-account-delete':
            o['delete'] = True
        elif a == '--read':
            if i + 1 >= len(argv) or o['read'] is not None:
                raise Failed('refused: --read takes the JSON that --sql returned')
            o['read'] = argv[i + 1]; i += 1
        else:
            raise Failed(f'refused: {a!r} is not an option here (--staging, --sql, --read <json>)')
        i += 1
    if o['sql'] and o['read'] is not None:
        raise Failed('refused: give --sql or --read, not both')
    if o['delete'] and not o['sql']:
        raise Failed('refused: --with-account-delete goes with --sql only')
    return o


def main(argv, out=None, _key_reader=staging_send.read_key, _send=send, _sleep=time.sleep, _config=None):
    """The command. The underscored arguments are for tools/functions_run_check.py only (a fake client, a stand-in for
    the Keychain, the config's text); the command line can't reach them."""
    out = staging_send.Scrubbed(out or sys.stdout)
    if not argv or argv[0] in ('-h', '--help'):
        print(USAGE, file=out); return 2
    try:
        o = parse(argv)
        if o['sql']:
            out.write(cron_sql(o['delete'])); return 0
        if o['read'] is not None:
            out.write(read_sql(read_ids(o['read']))); return 0
        if _config is None:
            with open(os.path.join(ROOT, 'supabase', 'config.toml'), encoding='utf-8') as f:
                _config = f.read()
        check_config(_config)
        key = _key_reader()
        if not key:
            print(staging_send.NO_KEY, file=out); return 1
        out.key = key
        return run_mac(key, _send, _sleep, out)
    except (Failed, deploy_functions.Failed) as e:
        print(str(e), file=out); return 1
    except OSError as e:
        print(f'could not read supabase/config.toml ({e.__class__.__name__})', file=out); return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
