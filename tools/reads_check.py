# One way to read (ticket 09, docs/app/db.js): the card page, the event page and the member page read through it.
#  - A request that never answers is given up after the time limit, tried again, and then shown as a failure with
#    Try again: never as a dead link, a removed event, or "That member doesn't exist".
#  - A blip that recovers on the second try shows the page.
#  - An answered "no row" still says the card doesn't work / the event was removed / the member doesn't exist.
#  - A refusal (the database said no) comes back at once, without retrying.
#  - The event page opened from an invite email doesn't wait on the click record.
# The numbers are shortened from the page (window.__dbTiming), so no test waits 24 seconds.
# Usage: python3 tools/reads_check.py   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
en = json.load(open('docs/app/i18n/en.json'))
FAST = 'window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 100 };'
CODE = '00000000-0000-4000-8000-00000000c0de'
EID = '00000000-0000-4000-8000-0000000000e1'
INV = '00000000-0000-4000-8000-0000000000a1'
GID = '00000000-0000-4000-8000-0000000000a2'
SAMID = '00000000-0000-4000-8000-0000000000b2'
CARD = {'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'channels': {}}
EV = {'id': EID, 'title': 'Northside showcase', 'translations': {}, 'starts_at': '2030-12-18T02:00:00Z', 'ends_at': None, 'timezone': 'UTC',
      'venue': 'Foro Norte', 'city': 'Mexico City', 'address': None, 'description': 'Three acts.', 'members_only': False, 'cancelled': False,
      'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None, 'look': {}, 'poster_line': None,
      'host': {'name': 'Northside', 'handle': 'northside', 'logo_path': None, 'business': True}, 'house': False, 'signed_in': False, 'my_rsvp': None}
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': [], 'avatar_path': None}
sam = {'id': SAMID, 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Lee', 'roles': 'Producer', 'city': 'Auckland', 'avatar_path': None}
def member_mock(profiles):
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
            'tables': {'profiles': profiles, 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'work_emails': [], 'businesses': [], 'business_members': []},
            'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't'}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, init=''):
        c = b.new_context(viewport={'width': 390, 'height': 900}, locale='en')
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + FAST + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        return c, pg
    calls = lambda pg, fn: sum(1 for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn)
    main = lambda pg: pg.locator('main').inner_text() if pg.locator('main').count() else ''
    def again(pg, ms):
        btn = pg.locator('main button', has_text=en['common.try_again'])
        if btn.count(): btn.first.click(); pg.wait_for_timeout(ms)

    # ---- the card page ----
    url = f'{BASE}/app/card.html?h=leo&k={CODE}'
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_card': CARD}}, "window.__rpcHang = { open_card: true };")
    pg.goto(url); pg.wait_for_timeout(500)
    check('card: still loading while the first try is held', 'Leo Park' not in main(pg) and 'link is fine' not in main(pg), main(pg)[:80])
    pg.wait_for_timeout(2500)
    t = main(pg)
    check('card: never answers: three tries, each aborted', calls(pg, 'open_card') == 3 and pg.evaluate('window.__aborts || 0') >= 3, (calls(pg, 'open_card'), pg.evaluate('window.__aborts || 0')))
    check('card: never answers: says the link is fine, with Try again', en['public.load_failed'] in t and "doesn't work" not in t and pg.locator('main button', has_text=en['common.try_again']).count() == 1, t[:120])
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_card': CARD}}, "window.__rpcHang = { open_card: 1 };")
    pg.goto(url); pg.wait_for_timeout(2000)
    check('card: a stalled first try recovers on the second', 'Leo Park' in main(pg) and calls(pg, 'open_card') == 2, (main(pg)[:80], calls(pg, 'open_card')))
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_card': CARD}}, "window.__rpcFail = 1;")
    pg.goto(url); pg.wait_for_timeout(2000)
    check('card: a failed first try recovers on the second', 'Leo Park' in main(pg) and calls(pg, 'open_card') == 2, (main(pg)[:80], calls(pg, 'open_card')))
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {}})
    pg.goto(url); pg.wait_for_timeout(1500)
    check('card: an answered "no card" still says the card doesn\'t work', en['public.not_found'] in main(pg) and calls(pg, 'open_card') == 1, main(pg)[:120])
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'open_card': {'__error': {'code': 'PGRST202', 'message': 'Could not find the function public.open_card'}}}})
    pg.goto(url); pg.wait_for_timeout(1500)
    check('card: a refusal is not retried, and is not a dead link', calls(pg, 'open_card') == 1 and en['public.load_failed'] in main(pg), (calls(pg, 'open_card'), main(pg)[:120]))
    c.close()

    # ---- the event page ----
    eurl = f'{BASE}/app/event.html?id={EID}'
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_event': EV}}, "window.__rpcHang = { public_event: true };")
    pg.goto(eurl); pg.wait_for_timeout(3000)
    t = main(pg)
    check('event: never answers: three tries, then "couldn\'t load" with Try again', calls(pg, 'public_event') == 3 and en['evpage.load_failed'] in t
          and en['evpage.removed'] not in t and pg.locator('main button', has_text=en['common.try_again']).count() == 1, (calls(pg, 'public_event'), t[:120]))
    pg.evaluate('window.__rpcHang = {}'); again(pg, 1200)
    check('event: Try again loads it once the connection is back', 'Northside showcase' in main(pg), main(pg)[:120])
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_event': EV}}, "window.__rpcHang = { public_event: 1 };")
    pg.goto(eurl); pg.wait_for_timeout(2000)
    check('event: a stalled first try recovers on the second', 'Northside showcase' in main(pg) and calls(pg, 'public_event') == 2, (main(pg)[:80], calls(pg, 'public_event')))
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {}})
    pg.goto(eurl); pg.wait_for_timeout(1500)
    check('event: an answered "no event" still says removed', en['evpage.removed'] in main(pg) and calls(pg, 'public_event') == 1, main(pg)[:120])
    c.close()
    # a hidden event (hidden events 03): a guest link whose invite read never answers is "couldn't load", never private
    HID = dict(EV, visibility='hidden')
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_event': HID, 'guest_invite_view': {'event_id': EID, 'first_name': 'Sam', 'from_name': 'Bob', 'can_rsvp': True}}},
                    "window.__rpcHang = { guest_invite_view: true };")
    pg.goto(eurl + '&g=' + GID); pg.wait_for_timeout(3000)
    t = main(pg)
    check('hidden event, guest link: the invite never answers: three tries, then "couldn\'t load", not private', calls(pg, 'guest_invite_view') == 3
          and en['evpage.load_failed'] in t and en['evpage.private'] not in t, (calls(pg, 'guest_invite_view'), t[:120]))
    pg.evaluate('window.__rpcHang = {}'); again(pg, 1200)
    check('hidden event, guest link: Try again shows the guest the event', 'Northside showcase' in main(pg), main(pg)[:120])
    c.close()
    # in the app, no events row: the private answer is asked through the same retrying read
    m = member_mock([dict(me)]); m['tables']['events'] = []; m['rpc']['public_event'] = HID
    c, pg = ctx_for(m, "window.__rpcHang = { public_event: true };")
    pg.goto(f'{BASE}/app/#/event/{EID}'); pg.wait_for_timeout(3000)
    t = main(pg)
    check('app event, no row: public_event never answers: three tries, then load failed', calls(pg, 'public_event') == 3 and en['events.load_failed'] in t
          and en['evpage.private'] not in t and en['events.gone'] not in t, (calls(pg, 'public_event'), t[:120]))
    pg.evaluate('window.__rpcHang = {}'); again(pg, 1200)
    check('app event, no row: Try again shows the private page', en['evpage.private'] in main(pg), main(pg)[:120])
    c.close()
    # from an invite email: the click record never answers, and the page still loads at once
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_event': EV}}, "window.__rpcHang = { invite_clicked: true };")
    pg.goto(eurl + '&i=' + INV); pg.wait_for_timeout(1000)
    check('event: an invite link loads without waiting on the click record', 'Northside showcase' in main(pg) and calls(pg, 'invite_clicked') == 1, (main(pg)[:80], calls(pg, 'invite_clicked')))
    c.close()
    guest = {'event_id': EID, 'first_name': 'Ana', 'from_name': 'Tim', 'message': None, 'rsvp': None, 'can_rsvp': True, 'address': None, 'description': None}
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_event': EV, 'guest_invite_view': guest}}, "window.__rpcHang = { invite_clicked: true };")
    pg.goto(eurl + '&g=' + GID); pg.wait_for_timeout(1000)
    check('event: a guest link loads without waiting on the click record', 'Ana' in main(pg) and pg.locator('[data-rsvp=going]').count() == 1 and calls(pg, 'invite_clicked') == 1, main(pg)[:120])
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'public_event': EV, 'guest_invite_view': guest}}, "window.__rpcHang = { guest_invite_view: true };")
    pg.goto(eurl + '&g=' + GID); pg.wait_for_timeout(3000)
    check('event: a guest view that never answers still shows the public page', 'Northside showcase' in main(pg) and calls(pg, 'guest_invite_view') == 3, (main(pg)[:80], calls(pg, 'guest_invite_view')))
    c.close()

    # ---- the member page (the app is loaded first; then reads of profiles stall) ----
    def member(profiles, init_after, path='#/m/sam', wait=2500):
        c, pg = ctx_for(member_mock(profiles))
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(1500)
        pg.evaluate(init_after)
        pg.evaluate(f"location.hash = '{path}'"); pg.wait_for_timeout(wait)
        return c, pg
    c, pg = member([dict(me), dict(sam)], "window.__tableHang = { profiles: true }")
    t = main(pg)
    check('member: never answers: "Couldn\'t connect" with Try again, not "doesn\'t exist"', en['app.load_failed'] in t and en['member.not_found'] not in t
          and pg.locator('main button', has_text=en['common.try_again']).count() == 1 and pg.evaluate('window.__aborts || 0') >= 3, t[:120])
    pg.evaluate('window.__tableHang = {}'); again(pg, 1500)
    check('member: Try again shows the member once the connection is back', 'Sam Lee' in main(pg), main(pg)[:120])
    c.close()
    c, pg = member([dict(me), dict(sam)], "window.__tableHang = { profiles: 1 }")
    check('member: a stalled first try recovers on the second', 'Sam Lee' in main(pg), main(pg)[:120])
    c.close()
    c, pg = member([dict(me)], "0")
    t = main(pg)
    check('member: an answered "no such member" still says doesn\'t exist', en['member.not_found'] in t and en['app.load_failed'] not in t, t[:120])
    c.close()
    # by id, not readable: the names lookup never answers. Not "doesn't exist" either.
    c, pg = member([dict(me)], "window.__rpcHang = { member_names: true }", path='#/m/' + SAMID, wait=4000)
    t = main(pg)
    check('member: a names lookup that never answers is a failure, not "doesn\'t exist"', en['app.load_failed'] in t and en['member.not_found'] not in t, t[:120])
    c.close()
    c, pg = member([dict(me)], "window.__rpcHang = { find_member: true }", wait=4000)
    t = main(pg)
    check('member: a handle lookup that never answers is a failure, not "doesn\'t exist"', en['app.load_failed'] in t and en['member.not_found'] not in t, t[:120])
    c.close()

    # the numbers live in one place, and a page that doesn't shorten them gets the real ones
    c = b.new_context(); pg = c.new_page()
    c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.add_init_script('window.__MOCK=' + json.dumps({'session': None, 'tables': {}, 'rpc': {}}))
    pg.goto(url); pg.wait_for_timeout(500)
    tm = pg.evaluate("import('./db.js').then(m => m.timing)")
    check('db.js: three tries, 8 seconds each, 700 ms pause', tm == {'tries': 3, 'limitMs': 8000, 'pauseMs': 700}, tm)
    c.close()
    b.close()
print('errors:', errs)
