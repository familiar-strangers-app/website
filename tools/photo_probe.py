"""Tries the removal of a profile picture on staging's real Storage (review-fixes 69), once the migration
own_pictures_removed is applied there. The screen test (oldphoto_check.py) and the rolled-back test can't: a public
address and Storage's own answers exist only in the service.

  python3 tools/photo_probe.py --publishable <staging's sb_publishable_…> --yes

As the seed member (Ana) and the seed admin (Sam, who is another member here, with no code): uploads a picture, saves it on
Ana's profile, opens its address, replaces it as the profile form does, removes the old file and opens the address again; tries
to list and remove Ana's picture as Sam and as a stranger; then removes it, and puts Ana's profile back as it was.
It also tries what Edit profile does with files left from before: the folder is listed, and a file goes when the profile doesn't
name it and it's over an hour old. Storage sets a file's time itself, so nothing here can be made an hour old: the probe works
out the choice twice from the times Storage gave, as things are (nothing is chosen) and as they would be two hours on (the
leftover, not the picture in use), then removes what was chosen. The app has no such switch; its own hour is in
oldphoto_check.py. Only files the probe made are ever chosen.
Without --yes it says what it would do and sends nothing. Staging only: the project is fixed in staging_send.py.
Signs in with a link made by staging's secret key (from the Keychain, read as staging_send.py reads it); no email is sent,
and no key, link or token is printed. The admin with the code is not tried here: that needs an authenticator, so it is
covered by the rolled-back test, and by pressing "Remove their photo" on staging.
Last line: PHOTOS ok=N problems=none. A copy of the removed picture still handed out after 90 seconds is a
problem, with how long it had been. "STAGING LEFT CHANGED" says what the clean-up, three tries each, could not put back.
"""
import base64, datetime, json, os, sys, time, urllib.error, urllib.parse, urllib.request, uuid
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import staging_send as S

URL = f'https://{S.REF}.supabase.co'
ANA, SAM = 'seed-member@example.test', 'seed-admin@example.test'
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+P+/HgAFhAJ/wlseKgAAAABJRU5ErkJggg==')


WAIT = 90   # seconds to wait for kept copies of a removed picture to stop opening
NET = (urllib.error.URLError, TimeoutError, ConnectionError, OSError, S.Failed)


def again(step, tries=3, sleep=time.sleep):
    """True once step() answers true; a network error counts as a try, like an answer of false."""
    for i in range(tries):
        if i: sleep(3 * i)
        try:
            if step(): return True
        except NET as e:
            print(f'note  no answer while putting staging back ({e.__class__.__name__}), try {i + 1} of {tries}')
    return False


def stamp(text):
    """Storage's time as seconds; one that can't be read is as late as can be, so its file is never chosen"""
    try:
        return datetime.datetime.strptime(str(text)[:19] + '+0000', '%Y-%m-%dT%H:%M:%S%z').timestamp()
    except ValueError:
        return float('inf')


def send(method, path, key, token=None, body=None, kind='application/json', extra=None):
    """(status, headers, body as JSON where it is JSON)"""
    head = {'apikey': key, 'Content-Type': kind, **(extra or {})}
    if token:
        head['Authorization'] = 'Bearer ' + token
    data = body if isinstance(body, (bytes, type(None))) else json.dumps(body).encode()
    req = urllib.request.Request(URL + path, data=data, method=method, headers=head)
    try:
        with S.OPENER.open(req, timeout=30) as r:
            status, headers, raw = r.status, r.headers, r.read()
    except urllib.error.HTTPError as e:
        status, headers, raw = e.code, e.headers, e.read()
    try:
        return status, headers, json.loads(raw or b'null')
    except ValueError:
        return status, headers, None


def address(path, fresh=False):
    """The picture's public address, opened with no key. fresh: with something new on the end, so no kept copy answers."""
    url = f'{URL}/storage/v1/object/public/media/{path}' + (f'?check={uuid.uuid4()}' if fresh else '')
    try:
        with S.OPENER.open(urllib.request.Request(url), timeout=30) as r:
            return r.status, r.headers.get('cf-cache-status'), None
    except urllib.error.HTTPError as e:
        try:
            code = str(json.loads(e.read() or b'{}').get('statusCode'))
        except (ValueError, AttributeError):
            code = None
        return e.code, e.headers.get('cf-cache-status'), code


def main(args):
    pub = args[args.index('--publishable') + 1] if '--publishable' in args[:-1] else ''
    if '--yes' not in args:
        print(__doc__); return 0
    if not pub.startswith('sb_publishable_'):
        raise S.Failed("--publishable takes staging's publishable key (sb_publishable_…)")
    secret = S.read_key()
    if not secret:
        raise S.Failed(S.NO_KEY)
    ok, problems = 0, []

    def check(name, good, said=''):
        nonlocal ok
        print(('ok    ' if good else 'FAIL  ') + name + ('' if good else f'  {str(said)[:200]}'))
        if good: ok += 1
        else: problems.append(name)

    def sign_in(email):
        st, _, d = send('POST', '/auth/v1/admin/generate_link', secret, secret, {'type': 'magiclink', 'email': email})
        if st != 200 or not (d or {}).get('hashed_token'):
            raise S.Failed(f'no sign-in link for {email} (HTTP {st})')
        st, _, d = send('POST', '/auth/v1/verify', pub, None, {'type': 'magiclink', 'token_hash': d['hashed_token']})
        if st != 200 or not (d or {}).get('access_token'):
            raise S.Failed(f'could not sign in as {email} (HTTP {st})')
        return d['access_token'], d['user']['id']

    ana, uid = sign_in(ANA)
    sam, _ = sign_in(SAM)
    st, _, rows = send('GET', f'/rest/v1/profiles?id=eq.{uid}&select=avatar_path', pub, ana)
    if st != 200 or not rows:
        raise S.Failed(f"Ana's profile could not be read (HTTP {st})")
    before, made = rows[0]['avatar_path'], []

    def upload():
        path = f'u/{uid}/{uuid.uuid4()}.png'
        made.append(path)   # before it's sent: an answer that got lost may still have left the file
        st, _, d = send('POST', f'/storage/v1/object/media/{path}', pub, ana, PNG, 'image/png', {'cache-control': 'max-age=31536000', 'x-upsert': 'false'})
        check('upload', st == 200, (st, d))
        return path
    def save(path):
        st, _, d = send('PATCH', f'/rest/v1/profiles?id=eq.{uid}', pub, ana, {'avatar_path': path})
        return st in (200, 204)
    remove = lambda token, path: send('DELETE', '/storage/v1/object/media', pub, token, {'prefixes': [path]})
    def listed(token):
        st, _, d = send('POST', '/storage/v1/object/list/media', pub, token, {'prefix': f'u/{uid}', 'limit': 100, 'offset': 0})
        return st, [f['name'] for f in d] if isinstance(d, list) else d
    leaf = lambda path: path.rsplit('/', 1)[1]

    try:
        one = upload()
        check('save it on the profile', save(one))
        first = [address(one) for _ in range(3)]   # as people who saw it: a copy may be kept on the way
        check('its address opens', all(a[0] == 200 for a in first), first)
        two = upload()
        check('replace it on the profile', save(two))

        st, _, d = remove(ana, one)
        check('remove the old one: Storage names the file it took', st == 200 and isinstance(d, list) and [f.get('name') for f in d] == [one], (st, d))
        a = address(one, fresh=True)
        check('its address is not found any more', a[0] == 404 or a[2] == '404', a)
        st, _, d = remove(ana, one)
        check('removed twice: an empty list, no error', st == 200 and d == [], (st, d))
        at = time.time()
        while True:
            a = address(one)
            if a[0] != 200 or time.time() - at > WAIT: break
            time.sleep(10)
        secs = int(time.time() - at)
        print(f'note  the old address, as people have it: HTTP {a[0]}, cache {a[1]}, {secs} s after the removal')
        check(f'the old address, as people have it, stops opening (looked for {secs} s)', a[0] == 404 or a[2] == '404', a)

        st, names = listed(ana)
        check('she lists her own folder', st == 200 and leaf(two) in names and leaf(one) not in names, (st, names))
        for who, token in (('another member', sam), ('a stranger', None)):
            st, names = listed(token)
            check(f'{who} lists none of it', st >= 400 or names == [], (st, names))
            st, _, d = remove(token, two)
            check(f'{who} removes none of it', st >= 400 or d == [], (st, d))
        a = address(two, fresh=True)
        check('the picture in use still opens', a[0] == 200, a)

        old = upload()   # a leftover: never saved on the profile
        st, _, d = send('POST', '/storage/v1/object/list/media', pub, ana, {'prefix': f'u/{uid}', 'limit': 100, 'offset': 0, 'sortBy': {'column': 'created_at', 'order': 'asc'}})
        when = {f"u/{uid}/{f['name']}": max(stamp(f.get('created_at')), stamp(f.get('updated_at'))) for f in d if f.get('id')} if st == 200 and isinstance(d, list) else {}
        check('the list gives each file a time', old in when and two in when and all(abs(when[p] - time.time()) < 1800 for p in (old, two)), (st, d))
        st, _, rows = send('GET', f'/rest/v1/profiles?id=eq.{uid}&select=avatar_path', pub, ana)
        named = rows[0]['avatar_path'] if st == 200 and rows else None
        chosen = lambda at: sorted(p for p in when if p in made and p != named and when[p] < at - 3600)
        check('as things are: under an hour old, nothing chosen', named == two and chosen(time.time()) == [], chosen(time.time()))
        go = chosen(time.time() + 7200)
        check('two hours on: the leftover, not the picture in use', go == [old], go)
        if go == [old]:
            st, _, d = remove(ana, old)
            check('the leftover goes', st == 200 and [f.get('name') for f in d or []] == [old] and address(old, fresh=True)[0] != 200, (st, d))
            check('the picture in use stays', address(two, fresh=True)[0] == 200)
    except NET as e:
        check('no answer from staging part way, so the rest was not tried', False, e.__class__.__name__)
    finally:
        def missing(path):
            a = address(path, fresh=True)
            return a[0] == 404 or a[2] == '404'
        def tidy(path):
            remove(ana, path)
            return missing(path)
        left = []
        if again(lambda: save(before)):
            left = [f'the file media/{p}' for p in made if not again(lambda: tidy(p))]
        else:   # her profile may still name one of them, so they stay
            left = [f"Ana's profile picture (it was {before or 'none'})"] + [f'the file media/{p}' for p in made]
        check('staging is as it was', not left, 'see the next line')
        if left:
            print('STAGING LEFT CHANGED: ' + '; '.join(left))
    print(f'PHOTOS ok={ok} problems={"; ".join(problems) or "none"}')
    return 1 if problems else 0


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except S.Failed as e:
        print(f'photo_probe: {e}', file=sys.stderr)
        sys.exit(1)
