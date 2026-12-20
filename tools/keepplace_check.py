# Contacts keeps your place (review-fixes 23): accepting a request on People changes that request and the table only;
# the screen isn't drawn again and the window stays where it was. Uses contacts7c_check's people (Lee has asked to
# connect) plus forty contacts not on the app, so the page is long enough to scroll.
# Usage: python3 tools/keepplace_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
src = open('tools/contacts7c_check.py').read().split('def open_page')[0]
ns = {}; exec(src, ns); mock = ns['mock']; LEE = ns['LEE']; U = ns['U']
stub = open('tools/stub-supabase.js').read()
qr = 'export default {toCanvas(){return Promise.resolve()}}'
m = mock()
m['tables']['offline_contacts'] += [{'id': U(60 + n), 'owner': 'u1', 'name': 'Person %02d' % n, 'company': None, 'roles': 'Crew', 'email': None,
                                     'created_at': '2026-11-01T00:00:00Z'} for n in range(1, 41)]
errors = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(detail)[:300]))
    if not ok: errors.append(f'{W}: ' + name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width': W, 'height': 700})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
    # both addresses of each library, so this passes before and after the libraries were saved into the repo
    for pat in ('https://esm.sh/@supabase/**', '**/vendor/supabase-js-*.js'):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    for pat in ('https://esm.sh/qrcode**', '**/vendor/qrcode-*.js'):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=qr))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []
    pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1800)
    req = pg.locator('li.reqrow', has_text='Lee Park')
    check('Lee asks to connect', req.count() == 1)
    # the request a little way down the window, with the page scrolled
    req.evaluate("el => window.scrollTo(0, el.getBoundingClientRect().top + window.scrollY - 120)"); pg.wait_for_timeout(200)
    y0 = pg.evaluate('window.scrollY')
    check('the page is scrolled', y0 > 50, y0)
    asked = len([r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'my_requests'])
    pg.evaluate("document.querySelector('main').dataset.mark = 'kept'")   # gone if the screen is drawn again
    pg.evaluate('window.__rpcSlow = { my_requests: 400, intros_for_me: 400 }')   # a real connection takes a moment
    req.locator('button', has_text='Accept').click(); pg.wait_for_timeout(1200)
    pg.evaluate('window.__rpcSlow = null'); pg.wait_for_timeout(300)
    calls = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'connection_accept']
    check('the request is accepted', calls == [{'p_connection': 'c2'}], calls)
    check('the request is gone from the list', pg.locator('li.reqrow', has_text='Lee Park').count() == 0)
    lee = pg.locator('.dt [data-id="%s"]' % LEE['id'])
    check('the table shows Lee connected', lee.count() >= 1 and 'Connected' in lee.first.inner_text() and 'Wants to connect' not in lee.first.inner_text(),
          lee.first.inner_text() if lee.count() else pg.locator('.dt').inner_text()[:300])
    check("the screen isn't drawn again", pg.evaluate("document.querySelector('main') && document.querySelector('main').dataset.mark") == 'kept'
          and len([r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'my_requests']) == asked)
    y1 = pg.evaluate('window.scrollY')
    check('the window stays where it was', abs(y1 - y0) <= 1, (y0, y1))
    check('no page errors', not pe, pe)
    ctx.close()

    # A redraw after an action whose read fails (declining a board invite while my_boards keeps failing): never the old
    # screen frozen with its button disabled, but "Couldn't connect" with Try again; Try again and the next screen draw
    # as usual
    bm = json.loads(json.dumps(m))
    bm['rpc']['my_boards'] = {'mine': [], 'others': [], 'invites': [{'id': 'inv1', 'board_id': 'bd2', 'board': 'Briefs', 'as_moderator': False, 'from': 'Ana Ko'}],
                              'can_create': False, 'staff': False, 'digest': True}
    ctx = b.new_context(viewport={'width': W, 'height': 700})
    ctx.add_init_script('window.__MOCK=' + json.dumps(bm) + ';')
    for pat in ('https://esm.sh/@supabase/**', '**/vendor/supabase-js-*.js'):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    for pat in ('https://esm.sh/qrcode**', '**/vendor/qrcode-*.js'):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=qr))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []
    pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/#/boards'); pg.wait_for_timeout(1500)
    check('the invite is shown', pg.locator('button', has_text='No thanks').count() == 1)
    pg.evaluate("window.__rpcError = { my_boards: { code: 'XX000', message: 'network', status: 503 } }")
    pg.locator('button', has_text='No thanks').click(); pg.wait_for_timeout(3000)
    retry = pg.locator('main [role=alert] button', has_text='Try again')
    stuck = pg.locator('button[disabled]', has_text='No thanks').count()
    check('a failed redraw says so, with Try again', retry.count() == 1 and stuck == 0, (retry.count(), stuck, pg.locator('main').inner_text()[:200]))
    pg.evaluate('window.__rpcError = null')
    if retry.count(): retry.click(); pg.wait_for_timeout(1500)
    check('Try again draws the boards', pg.locator('main h1', has_text='Boards').count() == 1, pg.locator('main').inner_text()[:200])
    pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1500)
    check('the next screen draws as usual', pg.locator('main .contacts7c').count() == 1 and pg.locator('main', has_text='Loading').count() == 0, pg.locator('main').inner_text()[:200])
    check('no page errors after a failed redraw', not pe, pe)
    ctx.close(); b.close()
print('errors:', errors)
