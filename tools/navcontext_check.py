# An old screen can't replace the one you asked for (review-fixes 39). Each navigation has its own context, and a screen
# whose data arrives after the member has moved on draws nothing: not the screen, not the menu, not the address.
#  - A screen is opened with one of its reads held back (the stub's window.__hold), then Events is opened and drawn; once
#    the held read is let go, Events is still there, under its own address and menu item. The same for a contact, a
#    board, a business page, an event page, Settings, an admin screen (a file loaded later), a screen reached through an
#    old address, and a screen that moves the address itself once its read answers.
#  - The same screen asked for twice (two contacts): the second one shows, even when the first answers last.
#  - A screen's own redraw after an action still works while you're on it; the leave guard still holds an edited form.
#  - A link opened signed out loads once after sign-in, not twice, and counts one view in Admin Stats; so does a return
#    address that's already showing, and no return address at all.
#  - A card kept to add later (scan-to-connect), finished at boot or at sign-in: Contacts once, one view; a kept card that
#    fails to connect leaves the address alone and the screen there is still drawn once.
# python3 tools/navcontext_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
en = json.load(open('docs/app/i18n/en.json'))
EV = '00000000-0000-4000-8000-0000000000e1'
LIST = '00000000-0000-4000-8000-0000000000a7'
leo = {'id': '00000000-0000-4000-8000-0000000000c2', 'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'city': 'Auckland'}
mock = copy.deepcopy(base)
mock['tables']['profiles'].append(leo)
mock['tables']['profile_private'] = [{'id': 'u1', 'channels': {}, 'card_shows': {}}]
mock['tables']['lists'] = [{'id': LIST, 'name': 'Friends', 'business_id': None, 'owner': 'u1'}]
mock['rpc'].update({'am_i_approved': True, 'member_work': [], 'my_signup': None,
    'admin_stats': {'tiles': {'active': 1, 'members': 2, 'new_members': 0, 'new_invited': 0, 'connections': 0, 'by_scan': 0, 'events': 0, 'event_businesses': 0, 'checked_in': 0, 'rsvps': 0}}})
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok or not info else ' :: ' + str(info)[:300]))
    if not ok: errs.append(name)

def open_ctx(b, m, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    for u in ('https://fonts.googleapis.com/**', 'https://basemaps.cartocdn.com/**', 'https://photon.komoot.io/**'): ctx.route(u, lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    return ctx, pg, pe

go = lambda pg, hsh, ms=900: (pg.evaluate('h => { location.hash = h; }', hsh), pg.wait_for_timeout(ms))
h1 = lambda pg: pg.locator('main h1').first.inner_text().strip() if pg.locator('main h1').count() else ''
mtext = lambda pg: pg.locator('main').inner_text() if pg.locator('main').count() else ''
menu_on = lambda pg: pg.evaluate("[...document.querySelectorAll('#side .side-nav .nav-item.on, #side .side-foot .nav-item.on')].map(a => a.getAttribute('href'))")
seen = lambda pg, key: (pg.evaluate('window.__heldSeen || {}') or {}).get(key, 0)
calls = lambda pg, fn: sum(1 for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn)
EVENTS = en['events.heading']

def events_stays(pg, label, held, stale_text):
    """Events is open and drawn while `held` is still held; then let it go: Events stays."""
    check(label + ': its read was asked for and held', seen(pg, held) >= 1, pg.evaluate('window.__heldSeen || {}'))
    go(pg, '#/events')
    check(label + ': Events drawn while the old screen waits', h1(pg) == EVENTS, h1(pg))
    pg.evaluate('k => window.__release(k)', held); pg.wait_for_timeout(1000)
    t = mtext(pg)
    check(label + ': once its data arrives, Events stays', h1(pg) == EVENTS and (not stale_text or stale_text not in t), [h1(pg), t[:120]])
    check(label + ': the address stays on Events', pg.evaluate('location.hash') == '#/events', pg.evaluate('location.hash'))
    check(label + ': the menu still lights Events', menu_on(pg) == ['#/events'], menu_on(pg))

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # ---- a slow screen, then Events ----
    CASES = [
        # label, address, what to hold, text only the old screen would show
        ('a contact', '#/m/sam', 'member_work', 'Sam Rivera'),
        ('a board', '#/boards/bd1', 'board_view', en['boards.not_found']),
        ('a business page', '#/b/disco', 'business_follower_count', '@disco'),
        ('an event page', '#/event/' + EV, 'can_i_manage_event', 'Weekly.'),
        ('Settings', '#/settings', 'my_cards', en['settings.heading']),
        ('an admin screen (admin.js)', '#/admin/stats', 'admin_stats', en['stats.heading']),
        ('an old address that redirects', '#/contacts/group/' + LIST, 'lists', 'Friends'),
    ]
    for label, hsh, held, stale in CASES:
        ctx, pg, pe = open_ctx(b, mock)
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        pg.evaluate('k => { window.__hold = { [k]: true }; }', held)
        go(pg, hsh, 700)
        events_stays(pg, label, held, stale)
        check(label + ': no page errors', not pe, pe)
        ctx.close()

    # a screen that moves the address itself once its read answers (a board you don't moderate: its edit form sends you to
    # the board): the address stays where the member went
    ctx, pg, pe = open_ctx(b, mock)
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
    pg.evaluate("window.__hold = { board_view: true }")
    go(pg, '#/boards/bd1/edit', 700)
    events_stays(pg, 'a screen that redirects once loaded', 'board_view', en['boards.not_found'])
    check('a screen that redirects once loaded: no page errors', not pe, pe)
    ctx.close()

    # ---- the same screen asked for twice: the second shows, even when the first answers last ----
    ctx, pg, pe = open_ctx(b, mock)
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
    pg.evaluate("window.__hold = { member_work: 1 }")   # only the first contact's read is held
    go(pg, '#/m/sam', 600)
    go(pg, '#/m/leo', 900)
    check('two contacts: the second drawn', h1(pg) == 'Leo Park', h1(pg))
    pg.evaluate("window.__release('member_work')"); pg.wait_for_timeout(1000)
    check('two contacts: the first, answering last, doesn\'t replace it', h1(pg) == 'Leo Park' and pg.evaluate('location.hash') == '#/m/leo', [h1(pg), pg.evaluate('location.hash')])
    check('two contacts: the menu lights Contacts', menu_on(pg) == ['#/contacts'], menu_on(pg))

    # ---- a screen's own redraw after an action, while you're on it ----
    n = calls(pg, 'member_work')
    btn = pg.locator('main button.savecontact')
    check('redraw: Save contact is there', btn.count() == 1)
    if btn.count(): btn.click(); pg.wait_for_timeout(1200)
    check('redraw: the contact page reloads itself after the save', calls(pg, 'contact_save') == 1 and calls(pg, 'member_work') == n + 1 and h1(pg) == 'Leo Park',
          [calls(pg, 'contact_save'), calls(pg, 'member_work') - n, h1(pg)])
    check('no page errors (two contacts, redraw)', not pe, pe)
    ctx.close()

    # ---- the leave guard still holds an edited form ----
    ctx, pg, pe = open_ctx(b, mock)
    pg.on('dialog', lambda d: d.dismiss())
    pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(1200)
    inp = pg.locator('main form input:not([type]), main form input[type=text]').first
    check('leave guard: the profile form is open', inp.count() == 1)
    if inp.count(): inp.fill(inp.input_value() + ' x'); pg.wait_for_timeout(200)
    go(pg, '#/events')
    check('leave guard: "leave without saving?" keeps you on the form', pg.evaluate('location.hash') == '#/profile/edit' and pg.locator('main form .savebar').count() == 1 and h1(pg) != EVENTS,
          [pg.evaluate('location.hash'), h1(pg)])
    check('leave guard: no page errors', not pe, pe)
    ctx.close()

    # ---- a link opened signed out: drawn once after sign-in, one view counted ----
    def views_of(pg, page_name):
        pg.evaluate("Object.defineProperty(document, 'visibilityState', {value: 'hidden', configurable: true}); document.dispatchEvent(new Event('visibilitychange'))")
        pg.wait_for_timeout(400)
        items = [i for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'log_activity' for i in r['args']['p_items']]
        return sum(1 for i in items if i['kind'] == 'view' and i['page'] == page_name)
    ret = lambda to: "localStorage.setItem('fs_return', JSON.stringify({to: '%s', at: Date.now()}));" % to
    # signed in by the email link: the app opens at its root with a return address kept from before
    for label, to, start, fn, page_name in (('a contact link', '#/m/sam', '#/', 'member_work', 'm'), ('an event link', '#/event/' + EV, '#/', 'can_i_manage_event', 'event'),
                                            ('a return address already showing', '#/m/sam', '#/m/sam', 'member_work', 'm')):
        ctx, pg, pe = open_ctx(b, mock, ret(to))
        pg.goto(BASE + '/app/' + start); pg.wait_for_timeout(1500)
        check('after sign-in, %s: lands there' % label, pg.evaluate('location.hash') == to, pg.evaluate('location.hash'))
        check('after sign-in, %s: drawn once' % label, calls(pg, fn) == 1, calls(pg, fn))
        check('after sign-in, %s: one view counted' % label, views_of(pg, page_name) == 1, views_of(pg, page_name))
        check('after sign-in, %s: no page errors' % label, not pe, pe)
        ctx.close()
    # no return address: drawn once
    ctx, pg, pe = open_ctx(b, mock)
    pg.goto(BASE + '/app/#/m/sam'); pg.wait_for_timeout(1500)
    check('no return address: drawn once', calls(pg, 'member_work') == 1, calls(pg, 'member_work'))
    check('no return address: one view counted', views_of(pg, 'm') == 1)
    ctx.close()
    # signed in with the code, on the sign-in screen: the return address opens, once
    for label, to, fn, page_name in (('a contact link', '#/m/sam', 'member_work', 'm'), ('an event link', '#/event/' + EV, 'can_i_manage_event', 'event')):
        out = copy.deepcopy(mock); out['session'] = None
        ctx, pg, pe = open_ctx(b, out, ret(to))
        pg.goto(BASE + '/app/'); pg.wait_for_timeout(1000)
        check('code sign-in, %s: the sign-in screen first' % label, pg.locator('main input[type=email]').count() == 1)
        pg.evaluate("window.__MOCK.session = {user: {id: 'u1', email: 'tim@example.com'}}; window.__authCb('SIGNED_IN', window.__MOCK.session)")
        pg.wait_for_timeout(1500)
        check('code sign-in, %s: lands there' % label, pg.evaluate('location.hash') == to, pg.evaluate('location.hash'))
        check('code sign-in, %s: drawn once' % label, calls(pg, fn) == 1, calls(pg, fn))
        check('code sign-in, %s: one view counted' % label, views_of(pg, page_name) == 1, views_of(pg, page_name))
        check('code sign-in, %s: no page errors' % label, not pe, pe)
        ctx.close()

    # ---- a card kept to add later (scan-to-connect): finished at boot or at sign-in, Contacts is drawn once ----
    keep = "localStorage.setItem('fs_pending_card', JSON.stringify({h: 'sam', k: '00000000-0000-4000-8000-000000000002', f: null, at: Date.now()}));"
    def scan_case(label, signed_in, fail, address=''):
        m = copy.deepcopy(mock)
        if not signed_in: m['session'] = None
        m.setdefault('rpc', {})['public_card'] = {'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Zz', 'channels': {}}
        init = keep + ("window.__rpcFailIf = n => n === 'open_card';" if fail else '')
        ctx, pg, pe = open_ctx(b, m, init)
        pg.goto(BASE + '/app/' + address); pg.wait_for_timeout(1500 if not signed_in else 4500)   # a failed load tries twice more
        if not signed_in:
            pg.evaluate("window.__MOCK.session = {user: {id: 'u1', email: 'tim@example.com'}}; window.__authCb('SIGNED_IN', window.__MOCK.session)")
            pg.wait_for_timeout(4500)
        tried = calls(pg, 'open_card')
        check(label + ': nobody is asked', calls(pg, 'ask_by_card') + calls(pg, 'connect_by_card') == 0)
        if address:   # an address the person opened is never taken over: the screen there is drawn once, and the card stays kept
            check(label + ': the address stays', tried == 0 and pg.evaluate('location.hash') == address, [tried, pg.evaluate('location.hash')])
            check(label + ': the profile is drawn', h1(pg) == 'Tim Bern', h1(pg))
            check(label + ': one view counted', views_of(pg, 'profile') == 1 and views_of(pg, 'scan') == 0, views_of(pg, 'profile'))
            check(label + ': the card is still kept', pg.evaluate("!!localStorage.getItem('fs_pending_card')"))
        else:
            check(label + ': the address moves to the card', pg.evaluate('location.hash').startswith('#/scan/sam/'), pg.evaluate('location.hash'))
            check(label + ': one view of the card counted, none of the profile', views_of(pg, 'scan') == 1 and views_of(pg, 'profile') == 0, [views_of(pg, 'scan'), views_of(pg, 'profile')])
            if fail:   # the card couldn't load: it says so, drawn once (one load, three tries)
                check(label + ': says the link is fine, after one load', tried == 3 and pg.locator('main button', has_text='Try again').count() == 1, tried)
            else:
                check(label + ': the card is drawn once', tried == 1 and calls(pg, 'card_state') == 1 and h1(pg) == 'Sam Zz', [tried, calls(pg, 'card_state'), h1(pg)])
        check(label + ': no page errors', not pe, pe)
        ctx.close()
    scan_case('kept card, at boot', True, False)
    scan_case('kept card, at sign-in', False, False)
    scan_case('kept card that fails to load, at boot', True, True)
    scan_case('kept card that fails to load, at sign-in', False, True)
    scan_case('kept card and an address, at boot', True, False, '#/profile')
    scan_case('kept card and an address, at sign-in', False, False, '#/profile')
    scan_case('kept card that fails to load and an address, at boot', True, True, '#/profile')
    scan_case('kept card that fails to load and an address, at sign-in', False, True, '#/profile')
    b.close()

print('errors:', errs if errs else '[]')
