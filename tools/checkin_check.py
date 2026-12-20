# The host's door list (review-fixes 23): checking a guest in changes that guest's row and the "checked in" count only.
# The event isn't loaded again, the host stays where they were in the list, and the requests one check-in makes are
# counted and printed (the pull request quotes them). A failed check-in says so and leaves the row as it was.
# Also an Events case for the scroll position: changing your RSVP redraws the event page where you were.
# Usage: python3 tools/checkin_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, datetime
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
qr = 'export default {toCanvas(c,u,o){return Promise.resolve()}}'
EID = '00000000-0000-4000-8000-0000000000e1'
soon = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=7)
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
G = lambda n: '00000000-0000-4000-8000-0000000001%02d' % n
guests = [{'id': G(n), 'handle': 'guest%02d' % n, 'first_name': 'Guest', 'last_name': '%02d' % n, 'city': 'Auckland'} for n in range(1, 61)]
ev = {'id': EID, 'host_id': 'u1', 'business_id': None, 'title': 'Door night', 'description': 'A long list at the door.', 'starts_at': soon.strftime('%Y-%m-%dT09:00:00Z'),
      'ends_at': soon.strftime('%Y-%m-%dT13:00:00Z'), 'timezone': 'Pacific/Auckland', 'venue': 'The Bar', 'address': None, 'city': 'Auckland', 'links': [], 'translations': {},
      'visibility': 'members', 'series_id': None, 'cancelled': False, 'partners': [], 'look': {}, 'poster_line': None, 'poster_path': None}
mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
        'tables': {'profiles': [me] + guests, 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'events': [ev], 'event_organizers': [], 'businesses': [],
                   'business_members': [], 'event_series': [], 'series_regulars': [], 'met_at': [], 'connections': [], 'offline_contacts': [], 'my_log_events': [],
                   'rsvps': [{'event_id': EID, 'profile_id': g['id'], 'status': 'going', 'visibility': 'public', 'checked_in_at': None} for g in guests]},
        'rpc': {'am_i_admin': False, 'my_signup': None, 'can_i_manage_event': True, 'event_insights': {'rsvps': [], 'checked_in': 0, 'cities': []},
                'events_together': [], 'my_contact_tag_names': []}}
errors = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(detail)[:300]))
    if not ok: errors.append(f'{W}: ' + name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width': W, 'height': 700})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
    # both addresses of each library, so this passes before and after the libraries were saved into the repo
    for pat in ('https://esm.sh/@supabase/**', '**/vendor/supabase-js-*.js'):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    for pat in ('https://esm.sh/qrcode**', '**/vendor/qrcode-*.js'):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=qr))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []
    pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/#/event/' + EID); pg.wait_for_timeout(1800)
    rows = pg.locator('.door li.person')
    check('the door list shows every guest', rows.count() == 60, rows.count())
    count_line = lambda: pg.locator('.insights p.hint', has_text='checked in at the door').inner_text() if pg.locator('.insights p.hint', has_text='checked in at the door').count() else ''
    check('the count starts at none', count_line().startswith('0 '), count_line())

    # guest 30 of 60: put the row in the middle of the screen, then check them in
    row = rows.nth(29)
    row.evaluate("el => el.scrollIntoView({ block: 'center' })"); pg.wait_for_timeout(300)
    y0 = pg.evaluate('window.scrollY')
    check('the list is long enough to scroll', y0 > 300, y0)
    f0, r0 = pg.evaluate('(window.__fromCalls || []).length'), pg.evaluate('(window.__rpcs || []).length')
    n0 = f0 + r0
    ev0 = pg.evaluate("(window.__fromCalls || []).filter(x => x === 'events').length")
    pg.evaluate("document.querySelector('main').dataset.mark = 'kept'")   # gone if the screen is drawn again
    # a real connection takes a moment: a screen drawn again shows "Loading…" in between, and the page jumps
    pg.evaluate('window.__rpcSlow = { can_i_manage_event: 400 }')
    row.locator('button', has_text='Check in').click(); pg.wait_for_timeout(1200)
    pg.evaluate('window.__rpcSlow = null'); pg.wait_for_timeout(300)
    froms = pg.evaluate('window.__fromCalls || []')
    rpcs = pg.evaluate('(window.__rpcs || []).map(r => r.fn)')
    n1 = len(froms) + len(rpcs)
    print(f'requests per check-in: {n1 - n0} (tables: {froms[f0:]}, functions: {rpcs[r0:]})')
    calls = [r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'check_in']
    check('check_in is called for that guest', calls == [{'fn': 'check_in', 'args': {'p_event': EID, 'p_profile': G(30)}}], calls)
    check('the row now says In, with no button', row.locator('.pill', has_text='In').count() == 1 and row.locator('button').count() == 0, row.inner_html())
    check('the row is drawn as a full reload draws it', row.evaluate("el => [...el.children].map(c => c.tagName + '.' + c.className).join(' ')") == 'A. SPAN.pill',
          row.evaluate("el => el.outerHTML"))
    check('the other rows are untouched', rows.nth(28).locator('button', has_text='Check in').count() == 1 and rows.nth(30).locator('button', has_text='Check in').count() == 1)
    check('the count says one', count_line().startswith('1 '), count_line())
    y1 = pg.evaluate('window.scrollY')
    check('the host stays where they were', abs(y1 - y0) <= 1, (y0, y1))
    check("the event isn't loaded again", pg.evaluate("(window.__fromCalls || []).filter(x => x === 'events').length") == ev0
          and pg.evaluate("document.querySelector('main') && document.querySelector('main').dataset.mark") == 'kept')
    check('one request for one check-in', n1 - n0 == 1, (n1 - n0, froms[-6:], rpcs[-6:]))

    # a failed check-in: the error is said, the row stays as it was and can be tried again
    pg.evaluate("window.__rpcError = { check_in: { code: 'XX000', message: 'boom', status: 500 } }")
    row2 = rows.nth(31)
    row2.locator('button', has_text='Check in').click(); pg.wait_for_timeout(800)
    check('a failed check-in says so', pg.locator('.flash.bad').count() >= 1)
    check('a failed check-in leaves the row as it was', row2.locator('button', has_text='Check in').count() == 1
          and row2.locator('button', has_text='Check in').is_enabled() and row2.locator('.pill').count() == 0, row2.inner_html())
    check('a failed check-in leaves the count', count_line().startswith('1 '), count_line())
    pg.evaluate('window.__rpcError = null')

    # Events: changing your RSVP keeps your place on the page
    pg.evaluate('window.scrollTo(0, 250)'); pg.wait_for_timeout(200)
    y2 = pg.evaluate('window.scrollY')
    pg.evaluate('window.__rpcSlow = { can_i_manage_event: 400 }')
    pg.evaluate("document.querySelectorAll('.rsvp-seg [role=radio]')[1].click()"); pg.wait_for_timeout(2500)
    pg.evaluate('window.__rpcSlow = null'); pg.wait_for_timeout(300)
    check('the RSVP is saved', pg.locator('.rsvp-seg [role=radio][aria-checked=true]').inner_text().strip() == 'Maybe',
          pg.locator('.rsvp-seg').inner_text() if pg.locator('.rsvp-seg').count() else '')
    y3 = pg.evaluate('window.scrollY')
    check('an RSVP change keeps the scroll position', y2 > 100 and abs(y3 - y2) <= 1, (y2, y3))
    check('no page errors', not pe, pe)
    ctx.close(); b.close()
print('errors:', errors)
