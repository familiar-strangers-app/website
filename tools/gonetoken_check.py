# A device still holding a deleted member's sign-in (ticket 27): the database's request gate refuses every call with
# 42501 "this account was deleted" until the token runs out. The app, the card page and the event page forget the
# sign-in on this device and carry on as a stranger: the app shows its sign-in screen, the card and event links open.
# The admin and business screens, whose token dies after they open, land signed out too, never on "admins only".
# Usage: python3 tools/gonetoken_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
CODE = '00000000-0000-4000-8000-00000000c0de'
EID = '00000000-0000-4000-8000-0000000000e1'
SESSION = {'user': {'id': 'u-gone', 'email': 'gone@example.test'}}
CARD = {'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'channels': {}, 'member': False}
EVENT = {'id': EID, 'title': 'Northside showcase #12', 'translations': {}, 'starts_at': '2026-12-18T02:00:00Z', 'ends_at': '2026-12-18T07:00:00Z',
         'timezone': 'America/Mexico_City', 'venue': 'Foro Norte', 'city': 'Mexico City', 'address': None, 'description': 'Three new acts.',
         'members_only': False, 'cancelled': False, 'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None, 'look': {},
         'poster_line': '', 'host': {'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'business': True},
         'house': False, 'signed_in': False, 'member': False, 'my_rsvp': None}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:300]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def page_for():
        m = {'session': SESSION, 'gone': True,
             'tables': {'profiles': [{'id': 'u-gone', 'handle': 'gone_one', 'first_name': 'Gone', 'last_name': 'One'}], 'profile_private': []},
             'rpc': {'public_card': CARD, 'public_event': EVENT, 'am_i_approved': True}}
        c = b.new_context(viewport={'width': size, 'height': 900})
        # the stored sign-in, as supabase-js keeps it; once it's forgotten, a reload has no session
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';try{if(!sessionStorage.getItem("seeded")){localStorage.setItem("sb-test-auth-token","{}");sessionStorage.setItem("seeded","1")}'
                          'if(!localStorage.getItem("sb-test-auth-token"))window.__MOCK.session=null}catch(e){}')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page()
        pe = []
        pg.on('pageerror', lambda e: pe.append(str(e)))
        return c, pg, pe

    # the app: no error, no blank screen, the sign-in screen
    c, pg, pe = page_for()
    pg.goto(f'{BASE}/app/'); pg.wait_for_timeout(1500)
    body = pg.locator('body').inner_text()
    flashed = ' '.join(pg.evaluate("[...document.querySelectorAll('p.flash')].map(e => e.textContent)"))
    check('app: the sign-in screen shows', pg.locator('input[type=email]').count() >= 1, body[:200])
    check('app: no error shown', 'went wrong' not in (flashed + body).lower() and not pe, (flashed, pe))
    check('app: the stored sign-in is forgotten', pg.evaluate("localStorage.getItem('sb-test-auth-token')") is None)
    c.close()

    # the card page: the card opens as for a stranger, with the join line
    c, pg, pe = page_for()
    # wait past every retry (0.8 + 1.6 + 2.4 s), so a page that only retried would have shown "couldn't load" by now
    pg.goto(f'{BASE}/app/card.html?h=leo&k={CODE}'); pg.wait_for_timeout(6000)
    txt = pg.locator('main').inner_text() if pg.locator('main').count() else pg.locator('body').inner_text()
    check('card: the card shows', 'Leo Park' in txt, txt[:200])
    check('card: as to a stranger (sign in, or join)', 'Sign in to connect' in txt and 'Join Familiar Strangers' in txt, txt[:300])
    check('card: no "couldn\'t load"', "couldn" not in txt.lower() and not pe, (txt[:200], pe))
    calls = [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'open_card']
    # signed in, the app is asked first (new-look 120), and it's its own first read that's refused; the card is then opened once, as a stranger
    check('card: opened once, as a stranger, on the public page', len(calls) == 1 and '/app/card.html' in pg.url and pg.evaluate("localStorage.getItem('sb-test-auth-token')") is None, (len(calls), pg.url))
    check('card: the stored sign-in is forgotten', pg.evaluate("localStorage.getItem('sb-test-auth-token')") is None)
    c.close()

    # the event page: the event shows as to a stranger
    c, pg, pe = page_for()
    pg.goto(f'{BASE}/app/event.html?id={EID}'); pg.wait_for_timeout(6000)
    txt = pg.locator('body').inner_text()
    check('event: the event shows', 'Northside showcase #12' in txt, txt[:200])
    check('event: no "couldn\'t load"', "couldn" not in txt.lower() and not pe, (txt[:200], pe))
    check('event: stays on the public page', 'event.html' in pg.url, pg.url)
    calls = [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'public_event']
    check('event: one refused call, then one as a stranger', len(calls) == 2, len(calls))
    check('event: the stored sign-in is forgotten', pg.evaluate("localStorage.getItem('sb-test-auth-token')") is None)
    c.close()
    # an admin screen, when the token dies after the app opened: the app loaded as a member, then
    # the screen's own call is refused by the gate with 42501. Those screens read a 42501 as "admins only", so the
    # refusal must be caught before them (onGoneRefusal, lib.js): the stored sign-in goes and the app lands signed out
    src = open('tools/ui_check.py').read().split('W=int')[0]
    ns = {}; exec(src, ns); base = ns['mock']
    def gone_page(hsh, fn):
        m = json.loads(json.dumps(base)); m['rpc']['am_i_admin'] = True; m['requestFlags'] = {'rules': {}, 'members': []}
        c = b.new_context(viewport={'width': size, 'height': 900})
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';try{if(!sessionStorage.getItem("seeded")){localStorage.setItem("sb-test-auth-token","{}");sessionStorage.setItem("seeded","1")}'
                          'if(!localStorage.getItem("sb-test-auth-token"))window.__MOCK.session=null}catch(e){}'
                          'window.__goneFor=n=>n===' + json.dumps(fn) + ';')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
        pg.goto(f'{BASE}/app/{hsh}'); pg.wait_for_timeout(3000)
        return c, pg, pe
    for name, hsh, fn, words in [('admin screen', '#/admin/flags', 'admin_request_flags', 'Only admins can see this')]:
        c, pg, pe = gone_page(hsh, fn)
        body = pg.locator('body').inner_text()
        check(f'{name}: lands signed out (the sign-in screen)', pg.locator('input[type=email]').count() >= 1, body[:200])
        check(f'{name}: never says admins only', words not in body and not pe, (body[:200], pe))
        check(f'{name}: the stored sign-in is forgotten', pg.evaluate("localStorage.getItem('sb-test-auth-token')") is None)
        c.close()
    # the business network screen is hidden for now (dec-design 01): its address lands on the business page and never
    # asks for the network, so it never says admins only
    c, pg, pe = gone_page('#/b/disco/network', 'business_network')
    body = pg.locator('body').inner_text()
    check('business network address: lands on the business page', pg.evaluate('location.hash') == '#/b/disco', pg.evaluate('location.hash'))
    check('business network address: never asks for the network or says admins only',
          not [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'business_network'] and "Only this business's admins" not in body and not pe, (body[:200], pe))
    c.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
