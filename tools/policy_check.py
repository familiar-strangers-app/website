# Each page says where scripts may come from (review-fixes 37). Every HTML page under docs/ carries a content security
# policy in a meta tag; this opens them against the fake database and checks:
#  (a) every page opens with its policy and reports no violation: the card, business, event, claim and email pages,
#      the app signed out and signed in (its map and tiles, pictures from the database's storage, the place search, a
#      picture made in the browser), the home, join, terms, privacy and /tim/ pages, and the /go/ short links
#  (b) what a policy is for: an inline script, a script from another site and a javascript: link are each blocked and
#      reported, on the card page and in the app; the captcha host is allowed on the app's sign-in page only, and the
#      place search only in the app
#  (c) the shared catch in tools/chrome.py really fails a test: a small test that sets off a violation and then prints
#      "errors: []" ends on an errors: line naming it, with exit code 1
# Nothing reaches an outside service: every address that isn't the local server is answered here (or refused by the
# page's policy before any request is made).
# Usage: python3 tools/policy_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE, csp_expected
from playwright.sync_api import sync_playwright
import base64, json, os, re, subprocess, sys, tempfile
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
QR = ('export default {toCanvas(c,u,o){const w=(o&&o.width)||100;c.width=w;c.height=w;const x=c.getContext("2d");'
      'x.fillStyle="#00ff00";x.fillRect(0,0,w,w);return Promise.resolve()}}')
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+P+/HgAFhAJ/wlseKgAAAABJRU5ErkJggg==')
PROD, STAGING = 'https://wbxeqxogzdcguwahoqnp.supabase.co', 'https://qdybanmddwohqfnthvzb.supabase.co'
PHOTON, TILES, CF = 'https://photon.komoot.io', 'https://basemaps.cartocdn.com', 'https://challenges.cloudflare.com'
OTHER = 'https://example.invalid'
CODE = '00000000-0000-4000-8000-00000000c0de'
EID = '00000000-0000-4000-8000-0000000000e1'
BIZ = '00000000-0000-4000-8000-0000000000b1'
PIC = f'b/{BIZ}/logo.png'                       # a picture in the database's storage (media.js mediaUrl)
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en',
      'interests': [], 'avatar_path': f'p/{"0" * 8}-0000-4000-8000-000000000001/a.webp'}
biz = {'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'parent_id': None, 'links': [], 'logo_path': PIC}
ev = {'id': EID, 'host_id': 'u1', 'business_id': BIZ, 'title': 'Northside showcase #12', 'starts_at': '2099-01-01T02:00:00Z',
      'timezone': 'America/Mexico_City', 'venue': 'Foro Norte', 'city': 'Mexico City', 'links': [], 'translations': {}, 'partners': [],
      'visibility': 'members', 'cancelled': False, 'lat': 19.43, 'lng': -99.13}
APP = {'session': {'user': {'id': 'u1'}},
       'tables': {'profiles': [me], 'profile_private': [], 'businesses': [biz], 'business_members': [], 'events': [ev], 'rsvps': [],
                  'event_organizers': [], 'event_series': [], 'series_regulars': [], 'my_log_events': [], 'met_at': [], 'connections': []},
       'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't', 'can_i_manage_event': True, 'events_together': [],
               'my_cards': [{'kind': 'personal', 'face_id': None, 'token': 't', 'handle': 'timbern'}]}}
OUT = {'session': None, 'tables': {}, 'rpc': {}}
CARD = {'session': None, 'tables': {}, 'rpc': {'public_card': {'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'channels': {},
        'avatar_path': me['avatar_path'], 'face': {'name': 'Northside Records', 'logo_path': PIC}}}}
PUB = {'session': None, 'tables': {}, 'rpc': {'public_event': {
    'id': EID, 'title': 'Northside showcase #12', 'translations': {}, 'starts_at': '2099-01-01T02:00:00Z', 'ends_at': None,
    'timezone': 'America/Mexico_City', 'venue': 'Foro Norte', 'city': 'Mexico City', 'address': None, 'description': 'Three new acts.',
    'members_only': False, 'cancelled': False, 'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None, 'look': {},
    'poster_line': None, 'host': {'name': 'Northside Records', 'handle': 'northside', 'logo_path': PIC, 'business': True},
    'house': False, 'signed_in': False, 'my_rsvp': None}}}
BPAGE = {'session': None, 'tables': {}, 'rpc': {'public_business': {'id': BIZ, 'name': 'Northside Records', 'handle': 'northside',
         'logo_path': PIC, 'links': [], 'about': 'A record shop.', 'card_code': CODE}}}

errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:300]))
    if not ok: errs.append(name)

# Every page under docs/ the site serves, with a mock and something the page shows once it has started
PAGES = [
    ('app/card.html?h=leo&k=' + CODE, CARD, 'Leo Park'),
    ('app/business.html?h=northside', BPAGE, ''),
    ('app/event.html?id=' + EID, PUB, 'Northside showcase #12'),
    ('app/claim.html?s=' + EID + '&k=' + CODE, OUT, ''),
    ('app/email.html?stop=' + CODE, OUT, ''),
    ('app/', OUT, ''),
    ('app/#/settings', APP, ''),
    ('app/#/events/map', APP, ''),
    ('app/#/card', APP, ''),
    ('index.html', None, 'Familiar Strangers'),
    ('join.html?k=' + CODE, None, 'Join the list'),
    ('terms.html', None, ''),
    ('privacy.html', None, ''),
    ('tim/', None, 'I help music companies'),
]
PAGES += [('go/' + d + '/', None, 'Join the list') for d in sorted(os.listdir('docs/go')) if os.path.isfile(f'docs/go/{d}/index.html')]

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    def open_ctx(mock):
        """A context where every outside address is answered here; st lists what was asked of each."""
        c = b.new_context(viewport={'width': size, 'height': 900})
        if mock is not None: c.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
        st = {'out': []}
        def outside(r):
            u = r.request.url; st['out'].append(u)
            if u.startswith(TILES) or '/storage/v1/object/public/' in u: return r.fulfill(status=200, content_type='image/png', body=PNG)
            if u.startswith(CF): return r.fulfill(status=200, content_type='application/javascript', body='window.__cf = 1;')
            if u.startswith(OTHER): return r.fulfill(status=200, content_type='application/javascript', body='window.__other = 1;')
            if u.startswith(PROD) or u.startswith(STAGING) or u.startswith(PHOTON):
                return r.fulfill(status=200, content_type='application/json', body='{"features":[]}' if u.startswith(PHOTON) else '[]')
            r.abort()
        c.route(lambda u: not u.startswith(BASE), outside)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=QR))
        pg = c.new_page(); st['pageerror'] = []; pg.on('pageerror', lambda e: st['pageerror'].append(str(e))); pg.on('dialog', lambda d: d.accept())
        st['csp'] = csp_expected(pg)
        return c, pg, st
    meta = lambda pg: pg.evaluate("(document.querySelector('meta[http-equiv=\"Content-Security-Policy\"]') || {}).content || ''")

    # (a) every page opens, carries its policy, and reports nothing
    for path, mock, want in PAGES:
        c, pg, st = open_ctx(mock)
        pg.goto(f'{BASE}/{path}'); pg.wait_for_timeout(1500 if 'map' in path else 1000)
        if path.startswith('go/'): pg.wait_for_timeout(500)
        body = pg.locator('body').inner_text()
        check(f'(a) {path}: has its policy', "script-src 'self'" in meta(pg), meta(pg)[:80])
        check(f'(a) {path}: opens' + (f' and shows "{want}"' if want else ''), (want in body) and not st['pageerror'] and pg.locator('p.boot').count() == 0,
              (st['pageerror'], body[:160]))
        check(f'(a) {path}: no violation', not st['csp'], st['csp'])
        if path.startswith('go/'):
            d = re.search(r'data-source="([^"]+)"', open(f'docs/{path}index.html').read()).group(1)
            pg.goto(f'{BASE}/{path}?utm_source=x'); pg.wait_for_timeout(800)
            check(f'(a) {path}: sends the visitor on to the join page with its source, the query kept',
                  pg.url.endswith(f'/join.html?src={d}&utm_source=x'), pg.url)
        if path == 'app/#/events/map':
            check('(a) app map: the map is drawn with its tiles', pg.locator('.bigmap.leaflet-container').count() == 1
                  and any(u.startswith(TILES) for u in st['out']), st['out'][:5])
        if path.startswith('app/card') or path.startswith('app/business') or path.startswith('app/event'):
            check(f'(a) {path}: its picture comes from the database\'s storage', any('/storage/v1/object/public/media/' in u for u in st['out']), st['out'])
        if path == 'app/business.html?h=northside':   # the card page has none since new-look 120
            check('(a) business page: its QR is drawn', pg.evaluate("(() => { const c = document.querySelector('.pubqr canvas'); return !!c && c.width > 0; })()"))
        c.close()

    # (a) the addresses a page may reach, tried from the page itself: what each page lists works, the rest is refused
    TRY = r"""async ([kind, u]) => {
      if (kind === 'fetch') { try { await fetch(u); return 'ok'; } catch (e) { return 'refused'; } }
      if (kind === 'img') return await new Promise(ok => { const i = new Image(); i.onload = () => ok('ok'); i.onerror = () => ok('refused'); i.src = u; });
      if (kind === 'blob') { const c = document.createElement('canvas'); c.width = c.height = 4;
        const bl = await new Promise(r => c.toBlob(r, 'image/png')); return await new Promise(ok => { const i = new Image(); i.onload = () => ok('ok'); i.onerror = () => ok('refused'); i.src = URL.createObjectURL(bl); }); }
      if (kind === 'script') return await new Promise(ok => { const s = document.createElement('script'); s.src = u; s.onload = () => ok('ok'); s.onerror = () => ok('refused'); document.head.append(s); });
    }"""
    def tries(path, mock, cases):
        c, pg, st = open_ctx(mock)
        pg.goto(f'{BASE}/{path}'); pg.wait_for_timeout(1000)
        for kind, u, want in cases:
            n = len(st['csp'])
            got = pg.evaluate(TRY, [kind, u]); pg.wait_for_timeout(100)
            reported = len(st['csp']) > n
            check(f'(a) {path}: {kind} {u[:60]} is {want}', got == want and reported == (want == 'refused'), (got, st['csp'][n:]))
        c.close()
    db = lambda host: [('fetch', host + '/rest/v1/profiles', 'ok'), ('img', host + '/storage/v1/object/public/media/' + PIC, 'ok')]
    tries('app/#/settings', APP, db(PROD) + db(STAGING) + [('fetch', PHOTON + '/api/?q=x', 'ok'), ('img', TILES + '/rastertiles/light_all/1/1/1.png', 'ok'),
          ('blob', '', 'ok'), ('img', 'data:image/png;base64,' + base64.b64encode(PNG).decode(), 'ok'),
          ('fetch', OTHER + '/x', 'refused'), ('img', OTHER + '/x.png', 'refused'), ('fetch', 'https://evil.supabase.co/rest/v1/x', 'refused')])
    tries('app/card.html?h=leo&k=' + CODE, CARD, db(PROD) + db(STAGING) + [('fetch', PHOTON + '/api/?q=x', 'refused'),
          ('img', TILES + '/rastertiles/light_all/1/1/1.png', 'refused'), ('blob', '', 'refused'), ('script', CF + '/turnstile/v0/api.js', 'refused')])
    tries('app/event.html?id=' + EID, PUB, db(PROD) + [('fetch', PHOTON + '/api/?q=x', 'refused'), ('fetch', OTHER + '/x', 'refused')])
    tries('app/', OUT, [('script', CF + '/turnstile/v0/api.js?render=explicit', 'ok'), ('script', OTHER + '/x.js', 'refused')])
    tries('join.html', None, [('fetch', PROD + '/rest/v1/signups', 'ok'), ('fetch', STAGING + '/rest/v1/signups', 'ok'), ('fetch', OTHER + '/x', 'refused'),
          ('img', PROD + '/storage/v1/object/public/media/' + PIC, 'refused')])
    tries('index.html', None, [('fetch', PROD + '/rest/v1/signups', 'refused'), ('img', OTHER + '/x.png', 'refused')])

    # (b) an inline script, a script from another site and a javascript: link are each blocked and reported
    INLINE = "() => { const s = document.createElement('script'); s.textContent = 'window.__inline = 1'; document.body.append(s); return !!window.__inline; }"
    LINK = "() => { const a = document.createElement('a'); a.href = 'javascript:window.__jslink=1'; a.id = 'jsl'; a.textContent = 'x'; document.body.append(a); }"
    for path, mock in (('app/card.html?h=leo&k=' + CODE, CARD), ('app/#/settings', APP), ('app/', OUT), ('join.html', None), ('tim/', None)):
        c, pg, st = open_ctx(mock)
        pg.goto(f'{BASE}/{path}'); pg.wait_for_timeout(1000)
        n = len(st['csp'])
        ran = pg.evaluate(INLINE); pg.wait_for_timeout(150)
        check(f'(b) {path}: an inline script is blocked and reported', not ran and len(st['csp']) > n, (ran, st['csp']))
        n = len(st['csp'])
        got = pg.evaluate(TRY, ['script', OTHER + '/x.js']); pg.wait_for_timeout(150)
        check(f'(b) {path}: a script from another site is blocked and reported', got == 'refused' and not pg.evaluate('!!window.__other')
              and len(st['csp']) > n and not any(u.startswith(OTHER) for u in st['out']), (got, st['csp'][n:], st['out']))
        n = len(st['csp'])
        pg.evaluate(LINK); pg.locator('#jsl').click(); pg.wait_for_timeout(300)
        check(f'(b) {path}: a javascript: link is blocked and reported', not pg.evaluate('!!window.__jslink') and len(st['csp']) > n, st['csp'][n:])
        c.close()
    b.close()

# (c) the catch in tools/chrome.py fails a test that sets off a violation, even one that says errors: [] at the end; and
# a test that sets off none ends as it always did
SMALL = r"""import sys; sys.path.insert(0, 'tools')
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME); pg = b.new_context().new_page()
    pg.goto(BASE + '/terms.html'); pg.wait_for_timeout(300)
    if %r: pg.evaluate("() => { const s = document.createElement('script'); s.textContent = '1'; document.body.append(s); }")
    pg.wait_for_timeout(300); b.close()
print('errors: []')
"""
with tempfile.TemporaryDirectory() as d:
    for bad in (True, False):
        f = os.path.join(d, 'small_check.py'); open(f, 'w').write(SMALL % bad)
        r = subprocess.run([sys.executable, f], capture_output=True, text=True, timeout=120)
        last = (r.stdout.strip().splitlines() or [''])[-1]
        if bad:
            check('(c) a test that sets off a violation fails: its last line names it, and it exits 1',
                  last.startswith("errors: ['content security policy") and r.returncode == 1 and 'script-src' in r.stdout, (r.returncode, r.stdout[-400:], r.stderr[-300:]))
        else:
            check('(c) a test that sets off none passes as before', last == 'errors: []' and r.returncode == 0, (r.returncode, r.stdout[-300:], r.stderr[-300:]))
print('errors:', errs)
