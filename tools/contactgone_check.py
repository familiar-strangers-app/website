# Ticket 29: your contact after they delete their account. They stay in your People list by the name you knew them by,
# marked "No longer on the app", with what you wrote (how you met, groups, where you met); nothing from their profile.
# Their row opens your own page for them, never a profile: the name, the mark, how you met, your tags, where you met and
# your notes, with no Connect, Save, Introduce, card or message. They can't be added to a group or invited from the list.
# In a group they stay, marked; on a business's list too, by the name the business knew them by.
# Usage: python3 tools/contactgone_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
GONE, ANA, GRP, BIZ, EV = '00000000-0000-4000-8000-00000000901e', U(2), U(51), U(90), U(80)
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'deleting_at': None, 'avatar_path': None}
ana = {'id': ANA, 'handle': 'ana', 'first_name': 'Ana', 'last_name': 'Ruiz', 'city': 'Lima'}
ev = {'id': EV, 'host_id': 'u1', 'business_id': None, 'title': 'Listening night', 'starts_at': '2026-11-20T08:00:00Z', 'timezone': 'Pacific/Auckland',
      'venue': 'Bar', 'city': 'Auckland', 'links': [], 'translations': {}, 'partners': [], 'visibility': 'members', 'cancelled': False}
gone_biz_row = {'id': GONE, 'kind': 'not_on_app', 'no_longer_on_app': True, 'handle': None, 'first_name': None, 'last_name': None, 'name': 'Zed Former',
                'aka': None, 'roles': None, 'city': None, 'avatar_path': None, 'business': None, 'business_handle': None, 'email': None, 'email_hidden': False,
                'since': '2026-10-01T00:00:00Z', 'links': [{'type': 'added', 'by_id': 'u1', 'by_name': 'Tim Bern', 'at': '2026-10-01T00:00:00Z'},
                                                           {'type': 'no_longer_on_app'}], 'notes': 1, 'left': False, 'can_add': False}
# The read rule hides the former member's profile: they are in connections, notes, tags, met_at and a group, not in profiles.
mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
        'tables': {'profiles': [me, ana], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'events': [ev], 'rsvps': [], 'event_organizers': [],
                   'event_series': [], 'series_regulars': [], 'my_log_events': [], 'offline_contacts': [], 'work_emails': [], 'saved_contacts': [],
                   'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'city': 'Auckland', 'logo_path': None, 'parent_id': None, 'links': []}],
                   'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'admin'}], 'business_follows': [],
                   'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': GONE, 'status': 'accepted', 'accepted_at': '2026-09-01T00:00:00Z'},
                                   {'id': 'c2', 'requester': 'u1', 'addressee': ANA, 'status': 'accepted', 'accepted_at': '2026-09-02T00:00:00Z'}],
                   'contact_notes': [{'owner': 'u1', 'contact': GONE, 'how_met': 'At the record fair', 'note': None}],
                   'contact_tags': [{'owner': 'u1', 'contact': GONE, 'tag': 'vinyl'}],
                   'met_at': [{'id': 'm1', 'owner': 'u1', 'member_id': GONE, 'offline_id': None, 'event_id': EV, 'log_event_id': None, 'source': 'scan'}],
                   'groups': [{'id': GRP, 'owner': 'u1', 'business_id': None, 'name': 'Diggers'}],
                   'group_members': [{'group_id': GRP, 'profile_id': GONE, 'offline_id': None}, {'group_id': GRP, 'profile_id': ANA, 'offline_id': None}],
                   'former_contacts': [{'id': 'f1', 'owner': 'u1', 'business_id': None, 'member': GONE, 'name': 'Zed Former'},
                                       {'id': 'f2', 'owner': None, 'business_id': BIZ, 'member': GONE, 'name': 'Zed Former'}],
                   'conversations': [], 'conversation_links': []},
        'bizContacts': {BIZ: [gone_biz_row]},
        'rpc': {'am_i_admin': False, 'can_i_manage_event': False, 'events_together': [], 'former_members': [GONE], 'my_signup': None, 'intros_for_me': [],
                'my_contact_tag_names': [], 'business_follower_count': 0, 'business_boards': [], 'business_wire_summary': None}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:600]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    c = b.new_context(viewport={'width': size, 'height': 900})
    c.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
    c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())

    # 1. the People list
    pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1800)
    row = pg.locator('tr, li, .row', has_text='Zed Former').last
    rtxt = row.inner_text() if row.count() else ''
    check('the list keeps them by the name you knew them by', row.count() > 0, pg.locator('main').inner_text()[:500])
    check('the row says "No longer on the app"', 'No longer on the app' in rtxt, rtxt)
    link = pg.locator(f'a[href="#/m/{GONE}"]', has_text='Zed Former')
    check('the name opens your own page for them (by id), not a profile', link.count() >= 1,
          pg.eval_on_selector_all('main a', 'as => as.map(a => a.getAttribute("href"))')[:20])
    check('no "Not on the app" for them (that is for people who never joined)', 'Not on the app' not in rtxt, rtxt)
    # ticks: nothing on the black bar applies to them (no group, invite or board), so they can't be ticked, or if
    # ticked, the bar offers none of those
    tick = pg.locator('tr:has-text("Zed Former") input.dt-tick, li:has-text("Zed Former") input.dt-tick')
    if tick.count():
        tick.first.check(); pg.wait_for_timeout(200)
        bar = pg.locator('.dt-bar')
        check('ticked, the bar offers no group, invite or board', all(bar.locator(f'[data-bulk="{k}"]').count() == 0 for k in ('group', 'invite', 'board')), bar.inner_text())
        tick.first.uncheck()
    else:
        check('they can\'t be ticked for a group, invite or board', True)
    # 1b. the contact web: their dot says they're no longer on the app, and the key says what the mark means
    pg.goto(BASE + '/app/#/contacts/web'); pg.wait_for_timeout(1800)
    wtxt = pg.locator('main').inner_text() + ' ' + ' '.join(pg.eval_on_selector_all('main svg text, main svg title', 'es => es.map(e => e.textContent || "")'))
    check('the web names them "no longer on the app", in the key too', 'Zed Former (No longer on the app)' in wtxt and pg.locator('.legend', has_text='No longer on the app').count() == 1, wtxt[:500])
    # 2. their page: yours only
    pg.goto(BASE + '/app/#/m/' + GONE); pg.wait_for_timeout(1500)
    main = pg.locator('main').inner_text()
    check('their page shows the name you knew them by and "No longer on the app"', 'Zed Former' in main and 'No longer on the app' in main, main[:400])
    check('how you met, your tag and where you met stay', 'At the record fair' in main and 'vinyl' in main and 'Listening night' in main, main[:600])
    check('not "not found"', 'not found' not in main.lower() and "can't find" not in main.lower(), main[:300])
    acts = pg.locator('main button, main a.btn').all_inner_texts()
    check('nothing that sends: no Connect, Save, Introduce, card or message', not any(w in ' '.join(acts) for w in ('Connect', 'Save contact', 'Introduce', 'card', 'Message', 'Invite')), acts)
    asked = [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] in ('connect_request', 'contact_save', 'introduce', 'contact_emails')]
    check('it asks nothing of theirs (no contact_emails, no connect)', not asked, asked)

    # 3. a group they were in
    pg.goto(BASE + '/app/#/contacts/group/' + GRP); pg.wait_for_timeout(1800)
    gtxt = pg.locator('main').inner_text()
    check('the group keeps them, marked, beside Ana', 'Zed Former' in gtxt and 'No longer on the app' in gtxt and 'Ana Ruiz' in gtxt, gtxt[:600])
    check('the group counts them', '2 people' in gtxt, gtxt[:300])

    # 4. a business's list
    pg.goto(BASE + '/app/#/b/northside/contacts'); pg.wait_for_timeout(1800)
    btxt = pg.locator('main').inner_text()
    check('a business keeps them by the name it knew, marked', 'Zed Former' in btxt and 'No longer on the app' in btxt, btxt[:600])
    check('no link from the business list to them', pg.locator('main a', has_text='Zed Former').count() == 0)
    b.close()
print('PASS []' if not errs else 'FAIL ' + json.dumps(errs))
sys.exit(1 if errs else 0)
