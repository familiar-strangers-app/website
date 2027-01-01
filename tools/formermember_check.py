# A former member (ticket 27): someone who deleted their account. Where a line of history needs a name it says
# "a former member", with no link; their "going" still counts, without a name; and someone hidden for 30 days (who may
# come back) never shows as a former member. Seen on an event page: the host deleted their account, and of three
# guests who went, one deleted and one is hidden. Then where a former member turns up elsewhere: a business's inbox (an
# item from them, a mention of them in someone's post, who marked it done), Notes for you (a note they set off), a
# board post that mentioned them (@[~]), and the admin lists (by their gone_ handle). Ticket 28: their upcoming events
# are cancelled, and stay in the events of the people who RSVPed.
# Usage: python3 tools/formermember_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
ana = {'id': 'u2', 'handle': 'ana', 'first_name': 'Ana', 'last_name': 'Ruiz'}
GONE, HID = '00000000-0000-4000-8000-00000000901e', '00000000-0000-4000-8000-0000000000d1'
ev = {'id': '00000000-0000-4000-8000-0000000000e7', 'host_id': GONE, 'business_id': None, 'title': 'Listening night', 'starts_at': '2026-11-20T08:00:00Z',
      'timezone': 'Pacific/Auckland', 'venue': 'Bar', 'city': 'Auckland', 'links': [], 'translations': {}, 'partners': [], 'visibility': 'members', 'cancelled': False}
# The read rule hides both the former member's row and the hidden member's: neither is in profiles. Only the
# former member comes back from former_members().
mock = {'session': {'user': {'id': 'u1'}},
        'tables': {'profiles': [me, ana], 'profile_private': [], 'businesses': [], 'business_members': [], 'events': [ev],
                   'rsvps': [{'event_id': ev['id'], 'profile_id': p, 'status': 'going', 'visibility': 'public'} for p in ('u2', GONE, HID)],
                   'event_organizers': [], 'event_series': [], 'series_regulars': [], 'my_log_events': [], 'connections': [], 'offline_contacts': [],
                   'met_at': [{'id': 'm1', 'owner': 'u1', 'member_id': GONE, 'offline_id': None, 'event_id': ev['id'], 'source': 'scan'}]},
        'rpc': {'am_i_admin': False, 'can_i_manage_event': False, 'events_together': [], 'former_members': [GONE]}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    c = b.new_context(viewport={'width': size, 'height': 900})
    c.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
    c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/#/event/' + ev['id']); pg.wait_for_timeout(1500)
    txt = pg.locator('main').inner_text()
    org = pg.locator('p.hint', has_text='Organizers').first.inner_text() if pg.locator('p.hint', has_text='Organizers').count() else ''
    check('the host who deleted shows as a former member', 'a former member' in org, org)
    went = pg.locator('h2', has_text='Who went').locator('xpath=following-sibling::p[1]')
    went_txt = went.inner_text() if went.count() else ''
    check('guests who went: the named guest, and the former member counted without a name', 'Ana Ruiz' in went_txt and 'a former member' not in went_txt and 'and 1 more' in went_txt, went_txt)
    check('someone hidden for 30 days is not called a former member', went_txt.count('—') == 1, went_txt)
    met = pg.locator('li.person', has_text='a former member')
    check('"met at" keeps the former member, by that name', met.count() == 1, txt[-400:])
    check('no link to a former member anywhere', pg.locator(f'a[href^="#/m/"]', has_text='a former member').count() == 0 and pg.locator('a[href="#/m/undefined"]').count() == 0)
    asked = [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'former_members']
    check('asked only about the people it could not read', asked and all(set(a['args']['p_ids']) <= {GONE, HID} for a in asked), asked)
    # boards: an emptied author (or none, from before) reads "a former member", with no link
    names = pg.evaluate("""async () => { const u = performance.getEntriesByType('resource').map(e => e.name).find(n => /\\/app\\/lib\\.js/.test(n));
      const lib = await import(u);
      return [lib.fullName({ first_name: '', last_name: '' }), lib.fullName({ id: 'x', former: true }), lib.isFormer({ name: '', handle: 'gone_ab' }),
              lib.isFormer({ first_name: 'Ana', last_name: '' }), lib.isFormer(undefined)]; }""")
    check('lib: an emptied profile is "a former member"; a real one is not', names == ['a former member', 'a former member', True, False, False], names)
    # notes and the helpers: a mention of a former member is text, not a link; the inbox's plain copy says so too
    M = '00000000-0000-4000-8000-0000000000aa'
    got = pg.evaluate("""async ([gone, zed]) => {
      const urls = performance.getEntriesByType('resource').map(e => e.name);
      const lib = await import(urls.find(n => /\\/app\\/lib\\.js/.test(n)));
      const notes = await import(urls.find(n => /\\/app\\/notes\\.js/.test(n)) || urls.find(n => /\\/app\\/lib\\.js/.test(n)).replace('lib.js', 'notes.js'));
      const div = document.createElement('div');
      div.append(...notes.renderNote('Ask @[~](m:' + gone + ') and @[Zed](m:' + zed + ') about **it**'));
      return [div.textContent, div.querySelectorAll('a[href^="#/m/"]').length, div.querySelector('a[href="#/m/' + zed + '"]') ? 1 : 0,
              notes.plainNote('Thanks @[~](m:' + gone + ')!'), lib.formerText('Ask @~ and @Zed about it'), lib.formerText('email@~x and @~~'),
              lib.goneHandle('gone_0123456789abcdef0123'), lib.goneHandle('gone_fan'), lib.isFormer({ name: 'Ana', handle: 'gone_0123456789abcdef0123' })]; }""", [GONE, M])
    check('a post that mentioned a former member: "@a former member", not a link; other mentions still link',
          got[0] == 'Ask @a former member and @Zed about it' and got[1] == 1 and got[2] == 1, got[:3])
    check('plain text and the inbox copy say "@a former member"', got[3] == 'Thanks @a former member!' and got[4] == 'Ask @a former member and @Zed about it'
          and got[5] == 'email@~x and @~~', got[3:6])
    check('a gone_ handle is a former member; a handle that only starts like one is not', got[6:9] == [True, False, True], got[6:9])
    pg.screenshot(path=f'/tmp/k/formermember_{size}.png', full_page=True)
    c.close()

    # ticket 28: the host deleted their account, so their upcoming events are cancelled. One I RSVPed to stays in my
    # events, marked cancelled, and its page says so; one I didn't RSVP to isn't listed at all.
    m3 = copy.deepcopy(mock)
    mine = dict(ev, id='00000000-0000-4000-8000-0000000000e8', title='Rooftop session', starts_at='2027-06-01T08:00:00Z', cancelled=True, series_id=None)
    other = dict(ev, id='00000000-0000-4000-8000-0000000000e9', title='Basement session', starts_at='2027-06-02T08:00:00Z', cancelled=True, series_id=None)
    m3['tables']['events'] = [ev, mine, other]
    m3['tables']['rsvps'] = m3['tables']['rsvps'] + [{'event_id': mine['id'], 'profile_id': 'u1', 'status': 'going', 'visibility': 'public'}]
    c = b.new_context(viewport={'width': size, 'height': 900})
    c.add_init_script('window.__MOCK=' + json.dumps(m3) + ';')
    c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/#/events'); pg.wait_for_timeout(1500)
    card = pg.locator('a.event', has_text='Rooftop session')
    check('a cancelled event I RSVPed to stays in my events, marked cancelled', card.count() == 1 and 'Cancelled' in card.first.inner_text(),
          pg.locator('main').inner_text()[:400])
    check('a cancelled event I didn\'t RSVP to isn\'t listed', pg.locator('a.event', has_text='Basement session').count() == 0)
    pg.goto(BASE + '/app/#/events/calendar/2027-06'); pg.wait_for_timeout(1500)
    day = pg.locator('ol.daylist li', has_text='Rooftop session')
    check('on my month calendar too, marked cancelled', day.count() == 1 and 'Cancelled' in day.first.inner_text()
          and pg.locator('a.cal-ev.cancelled').count() == 1, pg.locator('main').inner_text()[:400])
    check('the calendar doesn\'t show a cancelled event I didn\'t RSVP to', 'Basement session' not in pg.locator('main').inner_text())
    pg.goto(BASE + '/app/#/event/' + mine['id']); pg.wait_for_timeout(1500)
    txt = pg.locator('main').inner_text()
    check('its page says it\'s cancelled, with its title, and takes no RSVP', 'This event has been cancelled.' in txt and 'Rooftop session' in txt
          and pg.locator('.rsvp-seg').count() == 0, txt[:400])
    org = pg.locator('p.hint', has_text='Organizers').first.inner_text() if pg.locator('p.hint', has_text='Organizers').count() else ''
    check('its host shows as a former member', 'a former member' in org, org)
    pg.screenshot(path=f'/tmp/k/formermember_cancelled_{size}.png', full_page=True)
    c.close()

    # a business's inbox: an item from a former member, and one mentioning them in someone's post, marked done by them
    src = open('tools/ui_check.py').read().split('W=int')[0]
    ns = {}; exec(src, ns); m2 = copy.deepcopy(ns['mock'])
    gone = {'name': '', 'handle': 'gone_0123456789abcdef0123', 'roles': None, 'company': None, 'city': None}
    items = [{'id': 'i1', 'kind': 'board_mention', 'created_at': '2026-12-06T01:00:00Z', 'excerpt': 'Does @DISCO know?', 'board_id': 'bd1', 'board': 'Sync rights',
              'post_id': 'po1', 'reply_id': None, 'post': 'Who has Marea', 'can_open': False, 'from': gone, 'handled_at': None, 'handled_by': None, 'notes': []},
             {'id': 'i2', 'kind': 'board_mention', 'created_at': '2026-12-06T02:00:00Z', 'excerpt': 'Ask @~ and @DISCO about it', 'board_id': 'bd1', 'board': 'Sync rights',
              'post_id': 'po2', 'reply_id': None, 'post': 'Who has Vela', 'can_open': False, 'from': {'name': 'Ana Ruiz', 'handle': 'ana'},
              'handled_at': '2026-12-06T03:00:00Z', 'handled_by': {'name': ''}, 'notes': []}]
    m2['rpc']['business_inbox_page'] = {'counts': {'open': 1, 'done': 1, 'all': 2}, 'total': 2, 'kinds': {'board_mention': 2}, 'rows': items}
    m2['rpc']['my_notifications'] = [{'id': 7, 'kind': 'board_reply', 'created_at': '2026-12-06T04:00:00+00:00', 'seen': False, 'board_id': 'bd1', 'board': 'Sync rights',
                                      'post_id': 'po1', 'post': 'Who has Marea', 'reply_id': None, 'count': 1, 'others': 0, 'actor': '', 'actor_handle': 'gone_0123456789abcdef0123'}]
    c = b.new_context(viewport={'width': size, 'height': 900})
    c.add_init_script('window.__MOCK=' + json.dumps(m2) + ';')
    c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/#/b/disco/inbox'); pg.wait_for_selector('.dt [data-id], .dt-empty', timeout=8000); pg.wait_for_timeout(500)
    pg.locator('.dt-chip[data-status="all"]').click(); pg.wait_for_timeout(500)
    row1, row2 = pg.locator('.dt [data-id="i1"]'), pg.locator('.dt [data-id="i2"]')
    check('inbox row: from "a former member"', row1.count() == 1 and 'a former member' in row1.inner_text(), row1.inner_text() if row1.count() else '')
    row1.locator('.dt-open').click(); pg.wait_for_timeout(300)
    pn = pg.locator('.dt-panel')
    check('inbox panel: "a former member", no link to them', 'a former member' in pn.inner_text() and pn.locator('a[href^="#/m/gone_"]').count() == 0
          and pn.locator('a[href="#/m/"]').count() == 0, pn.inner_text()[:200])
    pg.locator('.dt-close').click(); pg.wait_for_timeout(200)
    row2.locator('.dt-open').click(); pg.wait_for_timeout(300)
    check('inbox panel: done by "a former member"', 'a former member' in pg.locator('.dt-panel').inner_text(), pg.locator('.dt-panel').inner_text()[:300])
    check('inbox panel: the copy of a post that mentioned them says "@a former member"',
          pg.locator('.dt-panel .excerpt', has_text='Ask @a former member and @DISCO about it').count() == 1, pg.locator('.dt-panel').inner_text()[:300])
    check('no link to a gone_ handle anywhere in the inbox', pg.locator('a[href^="#/m/gone_"]').count() == 0)
    pg.screenshot(path=f'/tmp/k/formermember_inbox_{size}.png', full_page=True)
    # The member's inbox: a message a former member set off
    pg.goto(BASE + '/app/#/notes'); pg.wait_for_timeout(1200)
    note = pg.locator('main li', has_text='Who has Marea')
    check('the inbox: "a former member", not "someone"', note.count() >= 1 and 'a former member' in note.first.inner_text() and 'Someone' not in note.first.inner_text(),
          note.first.inner_text() if note.count() else pg.locator('main').inner_text()[:300])
    c.close(); b.close()
print('PASS' if not errs else 'FAIL', errs)
sys.exit(1 if errs else 0)
