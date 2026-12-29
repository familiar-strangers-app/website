# Nothing a page needs in order to start comes from an outside service (review-fixes 18): with esm.sh, unpkg.com and
# Google Fonts blocked, the card page, the event page and the app open and show their content, and none of them even
# tries those hosts. The QR library (docs/app/vendor/qrcode-*.js) isn't fetched when the app starts, only when a QR is
# drawn; a QR load that fails once and then works still draws the QR; and a poster made while the QR load is slow
# waits for it and has its QR (finding 16 of the links review: it used to be made without one).
# Usage: python3 tools/ownsite_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import io, json, sys, time
from PIL import Image
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
OUTSIDE = ('esm.sh', 'unpkg.com', 'fonts.googleapis.com', 'fonts.gstatic.com')
# The fake QR library fills the whole QR with pure green, so a drawn QR can be found in any picture
QR = ('export default {toCanvas(c,u,o){const w=(o&&o.width)||100;c.width=w;c.height=w;const x=c.getContext("2d");'
      'x.fillStyle="#00ff00";x.fillRect(0,0,w,w);(window.__qrs=window.__qrs||[]).push(u);return Promise.resolve()}}')
CODE = '00000000-0000-4000-8000-00000000c0de'
EID = '00000000-0000-4000-8000-0000000000e1'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
biz = {'id': '00000000-0000-4000-8000-0000000000b1', 'name': 'Northside Records', 'handle': 'northside', 'parent_id': None, 'links': []}
ev = {'id': EID, 'host_id': 'u1', 'business_id': biz['id'], 'title': 'Northside showcase #12', 'starts_at': '2026-12-18T02:00:00Z',
      'timezone': 'America/Mexico_City', 'venue': 'Foro Norte', 'city': 'Mexico City', 'links': [], 'translations': {}, 'partners': [],
      'visibility': 'members', 'cancelled': False}
APP = {'session': {'user': {'id': 'u1'}},
       'tables': {'profiles': [me], 'profile_private': [], 'businesses': [biz], 'business_members': [], 'events': [ev], 'rsvps': [],
                  'event_organizers': [], 'event_series': [], 'series_regulars': [], 'my_log_events': [], 'met_at': [], 'connections': []},
       'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't', 'can_i_manage_event': True, 'events_together': [],
               'my_cards': [{'kind': 'personal', 'face_id': None, 'token': 't', 'handle': 'timbern'}]}}
CARD = {'session': None, 'tables': {}, 'rpc': {'public_card': {'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'channels': {}}}}
BPAGE = {'session': None, 'tables': {}, 'rpc': {'public_business': {'id': '00000000-0000-4000-8000-0000000000b1', 'name': 'Koze Music', 'handle': 'koze', 'links': [], 'followers': 2}}}
PUB = {'session': None, 'tables': {}, 'rpc': {'public_event': {
    'id': EID, 'title': 'Northside showcase #12', 'translations': {}, 'starts_at': '2026-12-18T02:00:00Z', 'ends_at': None,
    'timezone': 'America/Mexico_City', 'venue': 'Foro Norte', 'city': 'Mexico City', 'address': None, 'description': 'Three new acts.',
    'members_only': False, 'cancelled': False, 'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None, 'look': {},
    'poster_line': None, 'host': {'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'business': True},
    'house': False, 'signed_in': False, 'my_rsvp': None}}}

errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
GREEN = "(c => { if (!c || !c.width) return false; const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data; " \
        "for (let i = 0; i < d.length; i += 4) if (d[i] === 0 && d[i+1] === 255 && d[i+2] === 0) return true; return false; })"
def green_png(data):
    im = Image.open(io.BytesIO(data)).convert('RGB')
    return any(p == (0, 255, 0) for p in im.getdata())

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_ctx(mock, qr='ok'):
        """qr: 'ok', 'fail_once' (the first load is cut off, the next works), 'fail_draw' (the first three loads, every try
        of the first draw, are cut off), 'slow' (each load answers after 2.5 s) or 'real' (our own copy of the library)"""
        c = b.new_context(viewport={'width': size, 'height': 900}, accept_downloads=True)
        c.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
        st = {'outside': [], 'qr': 0, 'leaflet': []}
        def outside(r):
            st['outside'].append(r.request.url); r.abort()
        for host in OUTSIDE:
            c.route(f'https://{host}/**', outside)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        def qr_route(r):
            st['qr'] += 1
            if qr == 'real': return r.continue_()
            if (qr == 'fail_once' and st['qr'] == 1) or (qr == 'fail_draw' and st['qr'] <= 3): return r.abort()
            if qr == 'slow': time.sleep(2.5)
            r.fulfill(status=200, content_type='application/javascript', body=QR)
        c.route(lambda u: '/app/vendor/qrcode-' in u, qr_route)
        c.route('https://photon.komoot.io/**', lambda r: r.abort())
        c.route('https://basemaps.cartocdn.com/**', lambda r: r.abort())   # map tiles: not ours, and not needed to start
        c.on('request', lambda rq: st['leaflet'].append(rq.url.split('/app/')[-1]) if '/vendor/leaflet-' in rq.url else None)
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg, st
    def no_outside(name, st):
        check(f'{name}: nothing asked of esm.sh, unpkg.com or Google Fonts', not st['outside'], st['outside'])

    # the card page
    c, pg, st = open_ctx(CARD)
    pg.goto(f'{BASE}/app/card.html?h=leo&k={CODE}'); pg.wait_for_timeout(1500)
    check('card page: opens and shows the card', 'Leo Park' in pg.locator('body').inner_text(), pg.locator('body').inner_text()[:200])
    no_outside('card page', st); c.close()

    # a business's public page: its QR (the card page has none since new-look 120)
    c, pg, st = open_ctx(BPAGE)
    pg.goto(f'{BASE}/app/business.html?h=koze'); pg.wait_for_timeout(1500)
    check('business page: its QR is drawn', 'Koze Music' in pg.locator('body').inner_text() and pg.evaluate(GREEN + "(document.querySelector('.pubqr canvas'))"))
    no_outside('business page', st); c.close()

    # the business page, when the QR library's first load fails: the next try draws it
    c, pg, st = open_ctx(BPAGE, 'fail_once')
    pg.goto(f'{BASE}/app/business.html?h=koze'); pg.wait_for_timeout(4000)
    check('business page: a QR load that fails once still draws the QR', pg.evaluate(GREEN + "(document.querySelector('.pubqr canvas'))"), st)
    c.close()

    # the business page with our own copy of the QR library: a real QR, in its dark ink
    c, pg, st = open_ctx(BPAGE, 'real')
    pg.goto(f'{BASE}/app/business.html?h=koze'); pg.wait_for_timeout(1500)
    dark = pg.evaluate("(() => { const c = document.querySelector('.pubqr canvas'); if (!c || !c.width) return 0; const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data; "
                       "let n = 0; for (let i = 0; i < d.length; i += 4) if (d[i] === 17 && d[i+1] === 17 && d[i+2] === 17) n++; return n; })()")
    check('business page: our own copy of the QR library draws the QR', dark > 1000, dark)
    no_outside('business page, real QR', st); c.close()

    # the event page, its poster's QR included
    c, pg, st = open_ctx(PUB)
    pg.goto(f'{BASE}/app/event.html?id={EID}'); pg.wait_for_timeout(1500)
    check('event page: opens and shows the event', 'Northside showcase #12' in pg.locator('body').inner_text(), pg.locator('body').inner_text()[:200])
    check('event page: the poster has its QR', pg.evaluate(GREEN + "(document.querySelector('.evlook canvas'))"))
    no_outside('event page', st); c.close()

    # the event page while the QR library is slow: the poster waits for it
    c, pg, st = open_ctx(PUB, 'slow')
    pg.goto(f'{BASE}/app/event.html?id={EID}'); pg.wait_for_timeout(5000)
    check('event page, slow QR: the poster waits and has its QR', pg.evaluate(GREEN + "(document.querySelector('.evlook canvas'))"), st)
    c.close()

    # the app starts without the QR library, and fetches it when a QR is drawn
    c, pg, st = open_ctx(APP)
    pg.goto(f'{BASE}/app/#/settings'); pg.wait_for_timeout(1800)
    check('app: opens and shows its screens', pg.locator('p.boot').count() == 0 and pg.locator('main').count() > 0 and len(pg.locator('main').inner_text().strip()) > 20,
          pg.locator('body').inner_text()[:200])
    check('app: the QR library is not fetched when the app starts', st['qr'] == 0, st)
    pg.goto(f'{BASE}/app/#/card'); pg.wait_for_timeout(1500)
    check('app: the QR library is fetched when a QR is drawn', st['qr'] >= 1, st)
    check('app: the card QR is drawn', pg.evaluate(GREEN + "(document.querySelector('.showcard canvas.qr'))"))
    no_outside('app', st); c.close()

    # the app, a QR load that fails once and then works: the card QR is still drawn
    c, pg, st = open_ctx(APP, 'fail_once')
    pg.goto(f'{BASE}/app/#/card'); pg.wait_for_timeout(4000)
    check('app: a QR load that fails once still draws the card QR', pg.evaluate(GREEN + "(document.querySelector('.showcard canvas.qr'))"), st)
    c.close()

    # the app, when every try of the first draw fails: the failure isn't kept, and a later try draws the card QR
    c, pg, st = open_ctx(APP, 'fail_draw')
    pg.goto(f'{BASE}/app/#/card'); pg.wait_for_timeout(3500)
    check('app: while every load fails, no QR yet (the test cuts them off)', not pg.evaluate(GREEN + "(document.querySelector('.showcard canvas.qr'))"), st)
    pg.wait_for_timeout(6000)
    check('app: a failed load is not kept; a later try draws the card QR', pg.evaluate(GREEN + "(document.querySelector('.showcard canvas.qr'))") and st['qr'] >= 4, st)
    c.close()

    # the events map: Leaflet from our own site (pins are circle markers, so Leaflet's marker pictures aren't needed)
    mapmock = json.loads(json.dumps(APP))
    mapmock['tables']['events'] = [dict(ev, starts_at='2099-01-01T02:00:00Z', lat=19.43, lng=-99.13)]
    c, pg, st = open_ctx(mapmock)
    pg.goto(f'{BASE}/app/#/events/map'); pg.wait_for_timeout(2500)
    check('map: Leaflet and its style come from our own site', 'vendor/leaflet-1.9.4/leaflet.js' in st['leaflet'] and 'vendor/leaflet-1.9.4/leaflet.css' in st['leaflet'], st['leaflet'])
    check('map: the map and its pin are drawn', pg.locator('.bigmap.leaflet-container').count() == 1 and pg.locator('.bigmap path.leaflet-interactive').count() == 1,
          pg.locator('main').inner_text()[:200])
    check('map: the style applied (the map clips its tiles)', pg.evaluate("getComputedStyle(document.querySelector('.leaflet-container')).overflow") == 'hidden')
    no_outside('map', st); c.close()

    # a poster saved while the QR library is still on its way: it waits, and has its QR
    c, pg, st = open_ctx(APP, 'slow')
    pg.goto(f'{BASE}/app/#/event/{EID}/card'); pg.wait_for_timeout(300)
    with pg.expect_download(timeout=20000) as dl:
        pg.locator('.acts .act', has_text='Save image').click()
    data = open(dl.value.path(), 'rb').read()
    check('app, slow QR: the saved poster is a picture', data[:8] == b'\x89PNG\r\n\x1a\n', len(data))
    check('app, slow QR: the saved poster has its QR', data[:8] == b'\x89PNG\r\n\x1a\n' and green_png(data), st)
    no_outside('app, slow QR', st); c.close()
    b.close()
print('errors:', errs)
