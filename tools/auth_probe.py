"""What staging's Auth really answers a sign-in email, with and without a captcha token (review-fixes 31, 20 Dec 2026).

  python3 tools/auth_probe.py --publishable <sb_publishable_…> --member <email> --stranger <email> [--token <t>] --yes
  python3 tools/auth_probe.py --member <email> --stranger <email> --dry-run

Five calls, in this order, each made once (never retried, since a call can send an email), one line each:
the case's name, the HTTP status, the error code and the message. Nothing else is printed: no key, no reply body.
  1. stranger-with-token      publishable key, /auth/v1/otp, the stranger, the token
  2. member-no-token          publishable key, /auth/v1/otp, the member, no token
  3. member-with-token        publishable key, /auth/v1/otp, the member, the token
  4. member-secret-no-token   secret key as apikey and bearer, /auth/v1/otp, the member, no token (the welcome
                              function's second path)
  5. verify-bad-code-no-token publishable key, /auth/v1/verify, the member, a wrong code, no token
The bodies are what the app's supabase-js sends: create_user true (the app's shouldCreateUser), and the token as
gotrue_meta_security.captcha_token. --token defaults to Cloudflare's published dummy token.

Calls 3 and 4 send the member a real sign-in email (and 1 and 2 may, if Auth lets them through), so the tool says so
first and makes no call without --yes. --dry-run prints the five planned calls (method, path, which key, the body with
the emails shown) and makes none; it needs no key.

Staging only: the project ref is fixed and any other is refused before anything else. The secret key is read from the
Mac's Keychain item `fs-staging-key` (FS_STAGING_KEY first, as tools/staging_send.py does), never printed; the
publishable key is public and comes with --publishable. A redirect is refused, so a key goes to staging only.
tools/auth_probe_check.py checks the dry run and the refusals, with no network.
"""
import argparse, json, os, socket, sys
import urllib.error, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import staging_send

REF = staging_send.REF                 # staging; nothing else is accepted
DUMMY_TOKEN = 'XXXX.DUMMY.TOKEN.XXXX'  # Cloudflare's published dummy token for test keys
WRONG_CODE = '000000'
TIMEOUT = 30
WARNING = ('This sends real sign-in emails on staging: calls 3 and 4 send one to the member, and 1 and 2 may send one '
           'if Auth lets them through.')


class Failed(Exception):
    """A plain one-line reason to stop."""


def plan(member, stranger, token):
    """The five calls: (case, path, which key, body)."""
    otp = lambda email, tok: dict({'email': email, 'data': {}, 'create_user': True},
                                  **({'gotrue_meta_security': {'captcha_token': tok}} if tok else {}))
    return [
        ('stranger-with-token', '/auth/v1/otp', 'publishable', otp(stranger, token)),
        ('member-no-token', '/auth/v1/otp', 'publishable', otp(member, None)),
        ('member-with-token', '/auth/v1/otp', 'publishable', otp(member, token)),
        ('member-secret-no-token', '/auth/v1/otp', 'secret', otp(member, None)),
        ('verify-bad-code-no-token', '/auth/v1/verify', 'publishable', {'email': member, 'token': WRONG_CODE, 'type': 'email'}),
    ]


def base_url(ref):
    if ref != REF:
        raise Failed(f'refused: {ref} is not the staging project ({REF}); this tool talks to staging only')
    return f'https://{REF}.supabase.co'


def scrub(text, keys):
    text = str(text)
    for k in keys:
        if k:
            text = text.replace(k, '[key hidden]')
    return text


def one_line(text):
    return ' '.join(str(text).split())[:300]


def send(url, key, body, timeout=TIMEOUT):
    """One POST. Returns (status, code, message) from GoTrue's answer; never raises for an HTTP error."""
    req = urllib.request.Request(url, data=json.dumps(body).encode('utf-8'), method='POST',
                                 headers={'apikey': key, 'Authorization': 'Bearer ' + key,
                                          'Content-Type': 'application/json', 'Accept': 'application/json'})
    try:
        with staging_send.OPENER.open(req, timeout=timeout) as r:
            return r.status, '-', '-'
    except staging_send.Failed as e:                 # a redirect: refused, the key isn't sent on
        return 'refused', '-', str(e)
    except urllib.error.HTTPError as e:
        if 300 <= e.code < 400:
            return 'refused', '-', 'a redirect; the key is never sent on'
        try:
            j = json.loads(e.read() or b'{}')
        except (ValueError, OSError):
            j = {}
        if not isinstance(j, dict):
            j = {}
        code = j.get('error_code') or j.get('error') or (j.get('code') if isinstance(j.get('code'), str) else None) or '-'
        msg = j.get('msg') or j.get('message') or j.get('error_description') or '-'
        return e.code, code, msg
    except (socket.timeout, TimeoutError):
        return 'no-answer', '-', 'timed out'
    except (urllib.error.URLError, OSError) as e:
        return 'no-answer', '-', getattr(e, 'reason', e.__class__.__name__)


def parse(argv):
    p = argparse.ArgumentParser(prog='auth_probe.py', add_help=True)
    p.add_argument('--member', required=True)
    p.add_argument('--stranger', required=True)
    p.add_argument('--publishable')
    p.add_argument('--token', default=DUMMY_TOKEN)
    p.add_argument('--ref', default=REF)
    p.add_argument('--yes', action='store_true')
    p.add_argument('--dry-run', action='store_true')
    return p.parse_args(argv)


def main(argv, out=None, _key_reader=staging_send.read_key, _send=send):
    """The command. The underscored arguments are for tools/auth_probe_check.py only."""
    out = out or sys.stdout
    try:
        a = parse(argv)
    except SystemExit as e:
        return e.code if isinstance(e.code, int) else 2
    try:
        base = base_url(a.ref)                       # a wrong project is refused before anything else
        calls = plan(a.member.strip(), a.stranger.strip(), a.token.strip())
        if a.dry_run:
            for case, path, which, body in calls:
                print(f'{case} POST {path} key={which} body={json.dumps(body, sort_keys=True)}', file=out)
            print('dry run: no call made', file=out)
            return 0
        print(WARNING, file=out)
        if not a.yes:
            print('stopped: add --yes to make the calls (or --dry-run to see them)', file=out)
            return 2
        pub = (a.publishable or '').strip()
        if not pub.startswith('sb_publishable_'):
            raise Failed('refused: --publishable takes staging\'s publishable key (sb_publishable_…), never a secret one')
        secret = _key_reader()
        if not secret:
            print(staging_send.NO_KEY, file=out); return 1
        keys = {'publishable': pub, 'secret': secret}
        for case, path, which, body in calls:
            status, code, msg = _send(base + path, keys[which], body)
            print(scrub(f'{case} {status} {one_line(code)} {one_line(msg)}', [secret, pub]), file=out)
        return 0
    except Failed as e:
        print(str(e), file=out); return 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
