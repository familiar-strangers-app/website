# Screenshots of the main screens against the stub, for design review (not a test).
# python3 tools/tour.py [width] [outdir] [routes…]
from chrome import CHROME, BASE
import json, sys, os
from playwright.sync_api import sync_playwright
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
OUT = sys.argv[2] if len(sys.argv) > 2 else '/tmp/tour'
os.makedirs(OUT, exist_ok=True)
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); mock = ns['mock']
bsrc = open('tools/boards_check.py').read().split('errs = []')[0].replace('size = int(sys.argv[1]) if len(sys.argv) > 1 else 390', 'size = 390')
bns = {}; exec(bsrc, bns); bm = bns['mock'](mod=True)
for k, v in bm['rpc'].items(): mock['rpc'].setdefault(k, v)
mock['rpc']['my_contacts_page'] = {'items': [{'id': '00000000-0000-4000-8000-000000000002', 'kind': 'member', 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Rivera', 'company': 'KCRW', 'roles': 'Radio', 'city': 'LA', 'status': 'accepted'}], 'more': False, 'total': 1}
# Notes for the screenshots: the first one pinned as the main note, plus a newer one
mock['tables']['conversation_links'][0]['pinned_at'] = '2026-11-21T00:00:00Z'
mock['tables']['conversations'].append({'id': 'c2', 'owner': 'u1', 'happened_on': '2026-12-02', 'event_id': None, 'log_event_id': None, 'body': 'Coffee at Kokako. Wants an intro to the Loop team.', 'created_at': '2026-12-02'})
mock['tables']['conversation_links'].append({'conversation_id': 'c2', 'kind': 'member', 'target': '00000000-0000-4000-8000-000000000002'})
routes = sys.argv[3:] or ['profile', 'card', 'profile/name', 'profile/birthday', 'contacts', 'm/sam', 'contacts/lists', 'following', 'network', 'contacts/businesses', 'b/disco', 'events',
  'event/00000000-0000-4000-8000-0000000000e1', 'boards', 'boards/' + bns['BD'], 'post/' + bns['P1'], 'boards/' + bns['BD'] + '/new', 'boards/library', 'notes', 'search/modular', 'settings', 'admin']
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=bns['stub']))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('https://basemaps.cartocdn.com/**', lambda r: r.abort())
    pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append((pg.url.split('#')[-1], str(e), (e.stack or '')[:300]))); pg.on('dialog', lambda d: d.dismiss())
    for r in routes:
        pg.goto(BASE + '/app/#/' + r); pg.wait_for_timeout(1100)
        wide = pg.evaluate('document.documentElement.scrollWidth')
        name = r.replace('/', '_')[:40]
        pg.screenshot(path=f'{OUT}/{W}_{name}.png', full_page=True)
        print(r, '| width', wide)
    if W < 600:
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(400)
        pg.screenshot(path=f'{OUT}/{W}_menu.png')
    print('errors:', errs)
    b.close()
