# Ticket 12: a business's Business contacts list, #/b/<handle>/contacts.
#  - reached from the dashboard's Business contacts tile and from the menu, for admins and the rest of the team
#  - the shared table: name (opening the member's page), role, city, How they're linked, lists, email only when the
#    row carries one, and how many notes; a person linked several ways shows each
#  - chips for each kind of link with their counts, and search, city, role and list, all sent to the database together;
#    sorting and paging go through it too
#  - Add to a list offers only this business's lists (or a new one it owns); people who can't be added are skipped
#    and the message says how many, never who or why; Invite to an event (its events only) and Invite to a board
#  - ticket 13: "Added by" carries the date; admins (only) can take people off the list, one or in bulk, after an app
#    dialog that says what it does; someone still linked as a follower or guest is said to be, never "removed"; a failed
#    removal says so and Try again doesn't redo who's already off; nothing on the list can be edited
#  - someone outside the team (or refused by the database) goes to the public page; a failed load says so with Try
#    again, never an empty list; the empty state only after a load that worked
#  - ticket 19: "Stopped emails" on the row, its chip and filter; Invite only where it would work; how many will be
#    skipped said before sending and after; never a holiday
#  - new-look 114 part 1: someone on the team who isn't an admin reads one count of who stopped, on a chip with nothing to
#    press; no mark on a row says who stopped or left; everyone ticked is sent, and the message says how many couldn't be;
#    the email of someone not on the app only on a row they added
# FS_TEST_PORT=<port> python3 tools/bizcontacts_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ, B2 = U(90), U(91)
G1, G2, G3 = U(51), U(52), U(53)
E1, E2 = U(80), U(81)
BOARD, BBOARD = U(70), U(71)   # a personal board you moderate, and one of Northside's
OLA, MIA = U(61), U(62)
future = '2027-01-14T07:00:00Z'
SAM = {'id': U(2), 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Rivera', 'city': 'LA', 'roles': 'Radio'}
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
LAST = {'id': E2, 'title': 'Listening night', 'translations': None, 'starts_at': '2026-11-20T07:00:00Z', 'timezone': 'Pacific/Auckland'}
def row(i, kind, name, links, city=None, roles=None, email=None, notes=0, left=False, can_add=True, handle=None):
    first, _, last = name.partition(' ')
    return {'id': i, 'kind': kind, 'handle': handle if kind == 'member' else None, 'first_name': first if kind == 'member' else None, 'last_name': last if kind == 'member' else None,
            'name': name, 'aka': None, 'roles': roles, 'city': city, 'avatar_path': None, 'business': None, 'business_handle': None,
            'email': email, 'email_hidden': email is None, 'since': '2026-10-01T00:00:00Z', 'links': links, 'notes': notes, 'left': left, 'can_add': can_add}
ADDED_BY_SAM = {'type': 'added', 'by_id': SAM['id'], 'by_name': 'Sam Rivera', 'at': '2026-11-01T00:00:00Z', 'via_list': {'id': G2, 'name': 'Northside VIPs'}}
PEOPLE = [
    row('p1', 'member', 'Jo Marsh', [{'type': 'follower', 'since': '2026-09-01T00:00:00Z'}, {'type': 'guest', 'events': 2, 'last_event': LAST}],
        city='Auckland', roles='Music supervisor', email='jo@example.com', notes=2, handle='jo'),
    # Lee's switch is off and Lee doesn't follow: the stub's list_add refuses Lee, as the real list_pool does
    dict(row('p2', 'member', 'Lee Park', [{'type': 'guest', 'events': 1, 'last_event': LAST}], city='Wellington', roles='DJ', can_add=False, handle='lee'), _switch_off=True),
    row('p3', 'member', 'Rua Tane', [ADDED_BY_SAM], city='Auckland', roles='Promoter', handle='rua'),
    row('p4', 'member', 'Kai Moana', [dict(ADDED_BY_SAM, by_id=None, by_name=None)], city='Auckland', roles='DJ', left=True, can_add=False, handle='kai'),
    row(OLA, 'not_on_app', 'Ola Ruiz', [ADDED_BY_SAM, {'type': 'not_on_app'}], roles='Host', email='ola@example.com', can_add=False),
    row(MIA, 'not_on_app', 'Mia Stone', [{'type': 'guest', 'events': 0, 'last_event': None}, {'type': 'not_on_app'}], can_add=False)]
NAMES = ['Jo Marsh', 'Kai Moana', 'Lee Park', 'Mia Stone', 'Ola Ruiz', 'Rua Tane']
def biz(i, name, handle): return {'id': i, 'name': name, 'handle': handle, 'city': 'Auckland', 'logo_path': None, 'parent_id': None, 'links': [], 'description': 'We put out records.'}
def mock(role='admin', people=True, boards=True, lang='en'):
    members = ([{'business_id': BIZ, 'profile_id': 'u1', 'role': role}] if role else []) + [{'business_id': BIZ, 'profile_id': SAM['id'], 'role': 'team'},
               {'business_id': B2, 'profile_id': 'u1', 'role': 'admin'}]
    profs = [dict(me, locale=lang), SAM] + [{'id': r['id'], 'handle': r['handle'], 'first_name': r['first_name'], 'last_name': r['last_name'], 'city': r['city'], 'roles': r['roles'], 'avatar_path': None}
                                             for r in PEOPLE if r['kind'] == 'member']
    T = {'profiles': profs, 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [biz(BIZ, 'Northside Records', 'northside'), biz(B2, 'Apple Club', 'appleclub')], 'business_members': members, 'business_follows': [],
         'events': [{'id': E1, 'host_id': SAM['id'], 'business_id': BIZ, 'title': 'Spring showcase', 'starts_at': future, 'timezone': 'Pacific/Auckland',
                     'translations': {}, 'cancelled': False, 'series_id': None, 'venue': 'The Bar', 'city': 'Auckland', 'poster_path': None},
                    {'id': U(82), 'host_id': 'u1', 'business_id': None, 'title': 'Sync night', 'starts_at': future, 'timezone': 'Pacific/Auckland',
                     'translations': {}, 'cancelled': False, 'series_id': None, 'venue': None, 'city': 'Auckland', 'poster_path': None}],
         'rsvps': [], 'event_organizers': [], 'connections': [], 'offline_contacts': [], 'work_emails': [],
         'lists': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars'},
                    {'id': G2, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs'},
                    {'id': G3, 'owner': None, 'business_id': B2, 'name': 'Apple regulars'}],
         'list_members': [{'list_id': G2, 'profile_id': 'p3', 'offline_id': None}]}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T, 'bizContacts': {BIZ: copy.deepcopy(PEOPLE) if people else []},
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'business_follower_count': 12,
                    'business_boards': [{'id': BBOARD, 'name': 'Northside sessions', 'description': None, 'members': 3, 'member': True, 'tags': []}],
                    'business_wire_summary': None, 'invite_to_event': 2, 'board_invite': 1,
                    'my_boards': {'mine': [{'id': BOARD, 'name': 'Sync briefs', 'role': 'moderator'}] + ([{'id': BBOARD, 'name': 'Northside sessions', 'role': 'moderator'}] if boards else []), 'other': []},
                    'business_inbox_page': {'counts': {'open': 0, 'done': 0, 'all': 0}, 'total': 0, 'kinds': {}, 'rows': []},
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh, init='', lang='en', wait='main section'):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale=lang)
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(wait, timeout=8000); pg.wait_for_timeout(1000)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
last = lambda pg: (rpcs(pg, 'business_contacts_table') or [None])[-1]
hsh = lambda pg: pg.evaluate('location.hash')
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
TBL = '.dt[data-table^="bizcontacts"]'
names = lambda pg: pg.locator(f'{TBL} [data-id] .ct-who strong').all_text_contents()
rowtext = lambda pg, i: ' '.join(pg.locator(f'{TBL} [data-id="{i}"]').inner_text().split())
dlg = lambda pg: pg.locator('dialog.appdialog[open]')
bulkbtn = lambda pg, key: pg.locator(f'.dt-bar [data-bulk="{key}"]')
lastflash = lambda pg: (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
def tick(pg, i): pg.locator(f'{TBL} [data-id="{i}"] input.dt-tick').check(); pg.wait_for_timeout(100)
def chip(pg, key): pg.locator(f'{TBL} .dt-chip[data-status="{key}"]').click(); pg.wait_for_timeout(500)
def menu(pg):
    if PHONE: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(350)
def menu_close(pg):
    if PHONE: pg.evaluate("document.body.classList.remove('drawer')"); pg.wait_for_timeout(300)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. From the dashboard to the list, as an admin
    ctx, pg = open_page(b, mock(), '#/b/northside/manage')
    t = pg.locator('main .dash [data-section="contacts"]')
    check('the dashboard has a Business contacts tile', t.count() == 1 and 'Business contacts' in t.text_content(), pg.locator('main .dash').inner_text()[:300])
    check('the tile asks the database for nothing', not rpcs(pg, 'business_contacts_table'))
    t.locator('a[href="#/b/northside/contacts"]').click(); pg.wait_for_timeout(1200)
    check('it opens the list', hsh(pg) == '#/b/northside/contacts' and pg.locator('main h1').inner_text() == 'Business contacts', [hsh(pg), pg.locator('main h1').all_inner_texts()])
    check('a way back to the dashboard', pg.locator('main a.backlink[href="#/b/northside/manage"]').count() == 1)
    check('says who is here and that only the team sees it', 'Everyone Northside Records has a link to' in pg.locator('main').inner_text() and 'Only your team sees these contacts.' in pg.locator('main').inner_text())
    check('one call, with the business and the first page', last(pg) == {'p_business': BIZ, 'p_q': None, 'p_filters': {}, 'p_sort': 'name', 'p_dir': 'asc', 'p_limit': 50, 'p_offset': 0}, last(pg))
    check('everyone on the list, A to Z', names(pg) == NAMES, names(pg))
    r = rowtext(pg, 'p1')
    check('a follower who is also a guest shows both', 'Follower' in r and 'Event guest at 2 events, latest Listening night' in r, r)
    check('a guest at one event names it', 'Event guest at Listening night' in rowtext(pg, 'p2'), rowtext(pg, 'p2'))
    check('added by a teammate names them', 'Added by Sam Rivera' in rowtext(pg, 'p3'), rowtext(pg, 'p3'))
    r = rowtext(pg, 'p4')
    check('added by someone who has gone: a former member', 'Added by a former member' in r, r)
    check('someone who took themselves out is marked, quietly', 'Took themselves out' in r and pg.locator(f'{TBL} [data-id="p4"] .bizc-left').count() == 1, r)
    # someone on hold (new-look 58 part 4): their initials, never the photo, and the rest of the row as it was
    mh = mock(); mh['heldMembers'] = ['p1']
    for r_ in mh['bizContacts'][BIZ]:
        if r_['id'] in ('p1', 'p2'): r_['avatar_path'] = f"u/{U(7)}/{r_['id']}.jpg"
    c2, p2 = open_page(b, mh, '#/b/northside/contacts')
    pic = lambda i: p2.locator(f'{TBL} [data-id="{i}"] .avatar')
    asked = p2.evaluate("performance.getEntriesByType('resource').map(x => x.name).filter(x => x.includes('/media/'))")
    check('on hold: initials, and the photo isn’t asked for', pic('p1').locator('img').count() == 0 and len(pic('p1').inner_text()) in (1, 2) and not any('p1.jpg' in x for x in asked) and any('p2.jpg' in x for x in asked), [pic('p1').inner_html(), asked])
    check('on hold: the row says nothing else', rowtext(p2, 'p1') == rowtext(pg, 'p1'), [rowtext(p2, 'p1'), rowtext(pg, 'p1')])
    c2.close()
    check('nobody else is marked', pg.locator(f'{TBL} .bizc-left').count() == 1)
    r = rowtext(pg, OLA)
    check('not on the app, added by a teammate: both', 'Added by Sam Rivera' in r and 'Not on the app' in r, r)
    r = rowtext(pg, MIA)
    check('a guest known only through an invite that has gone: just "Event guest"', 'Event guest' in r and 'Not on the app' in r and 'Event guest at' not in r, r)
    check('a member opens their page', pg.locator(f'{TBL} [data-id="p1"] a[href="#/m/jo"]').count() == 1)
    check('someone not on the app opens nobody\'s private page', pg.locator(f'{TBL} [data-id="{OLA}"] a[href^="#/person/"]').count() == 0)
    main = pg.locator('main').inner_text()
    if PHONE:
        check('phone: a row that carries an email shows it', pg.locator(f'{TBL} [data-id="p1"] .bizc-phone a[href="mailto:jo@example.com"]').count() == 1
              and pg.locator(f'{TBL} [data-id="{OLA}"] .bizc-phone a[href="mailto:ola@example.com"]').count() == 1 and pg.locator(f'{TBL} a[href^="mailto:"]').count() == 2, main[:400])
        pill = pg.locator(f'{TBL} [data-id="p3"] .bizc-phone a.pill[href="#/contacts/list/{G2}"]')
        check('phone: their lists as pills', pill.count() == 1 and pill.inner_text() == 'Northside VIPs' and pg.locator(f'{TBL} .bizc-phone a.pill').count() == 1)
    else:
        heads = [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator(f'{TBL} .dt-table thead th:not(.dt-actcol)').all_text_contents() if x.strip()]
        check('columns', heads == ['Name', 'Role', 'City', 'How they’re linked', 'Lists', 'Email', 'Notes'], heads)
        check('emails only where the row carries one', 'jo@example.com' in rowtext(pg, 'p1') and 'ola@example.com' in rowtext(pg, OLA)
              and pg.locator(f'{TBL} a[href^="mailto:"]').count() == 2, main[:400])
        check('notes: how many', pg.locator(f'{TBL} [data-id="p1"] .bizc-notes').inner_text() == '2' and pg.locator(f'{TBL} [data-id="p3"] .bizc-notes').inner_text() == '0')
        pill = pg.locator(f'{TBL} [data-id="p3"] a.pill[href="#/contacts/list/{G2}"]')
        check('a list pill opens the list', pill.count() == 1 and pill.inner_text() == 'Northside VIPs')
    check('no email is ever looked up', not rpcs(pg, 'contact_emails'))
    chips = {k: ' '.join(pg.locator(f'{TBL} .dt-chip[data-status="{k}"]').inner_text().split()) for k in ('all', 'follower', 'guest', 'added', 'not_on_app')}
    check('chips for each kind, with counts', chips == {'all': 'All 6', 'follower': 'Followers 1', 'guest': 'Event guests 3', 'added': 'Added by a teammate 3', 'not_on_app': 'Not on the app 2'}, chips)
    check('fits the screen', nowide(pg))
    menu(pg)
    sub = pg.locator('#side a[aria-current="page"]')
    check('the business\'s menu shows Contacts, lit', sub.count() == 1 and sub.get_attribute('href') == '#/b/northside/contacts' and sub.inner_text().strip() == 'Contacts', pg.locator('#side').inner_text())
    menu_close(pg)
    pg.screenshot(path=f'/tmp/k/bizcontacts_{W}.png', full_page=True)
    ctx.close()

    # 2. Filters, search, sort and paging all go to the database, combined
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    chip(pg, 'follower')
    check('Followers: sent as the link filter', last(pg)['p_filters'] == {'link': 'follower'} and names(pg) == ['Jo Marsh'], [last(pg), names(pg)])
    chip(pg, 'all')
    pg.locator(f'{TBL} [data-filter="city"]').click(); pg.wait_for_timeout(200)
    pg.locator(f'{TBL} .dt-menu:visible .dt-menuitem', has_text='Auckland').click(); pg.wait_for_timeout(500)
    check('city: sent', last(pg)['p_filters'] == {'city': 'Auckland'}, last(pg))
    chip(pg, 'added')
    check('city and a kind together', last(pg)['p_filters'] == {'city': 'Auckland', 'link': 'added'} and names(pg) == ['Kai Moana', 'Rua Tane'], [last(pg), names(pg)])
    pg.locator(f'{TBL} [data-filter="role"]').click(); pg.wait_for_timeout(200)
    pg.locator(f'{TBL} .dt-menu:visible .dt-menuitem', has_text='Promoter').click(); pg.wait_for_timeout(500)
    pg.locator(f'{TBL} .dt-search').fill('rua'); pg.wait_for_timeout(800)
    a = last(pg)
    check('role and search join in', a['p_filters'] == {'city': 'Auckland', 'link': 'added', 'role': 'Promoter'} and a['p_q'] == 'rua' and names(pg) == ['Rua Tane'], [a, names(pg)])
    pg.locator(f'{TBL} [data-filter="list"]').click(); pg.wait_for_timeout(200)
    opts = [x.strip() for x in pg.locator(f'{TBL} .dt-menu:visible .dt-menuitem').all_inner_texts()]
    check('list filter: only this business\'s lists', opts == ['Any', 'Northside VIPs'], opts)
    pg.locator(f'{TBL} .dt-menu:visible .dt-menuitem', has_text='Northside VIPs').click(); pg.wait_for_timeout(500)
    check('list: sent too', last(pg)['p_filters'].get('list') == G2 and names(pg) == ['Rua Tane'], last(pg))
    pg.locator(f'{TBL} .dt-search').fill('zzz'); pg.wait_for_timeout(800)
    check('nobody matches: says so, not the empty list', 'Nobody here matches.' in pg.locator('main').inner_text() and 'Nobody here yet' not in pg.locator('main').inner_text())
    ctx.close()
    # the filters' choices come from who the search found
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    pg.locator(f'{TBL} .dt-search').fill('lee'); pg.wait_for_timeout(800)
    menu_opts = lambda key: (pg.locator(f'{TBL} [data-filter="{key}"]').click(), pg.wait_for_timeout(200),
                             [x.strip() for x in pg.locator(f'{TBL} .dt-menu:visible .dt-menuitem').all_inner_texts()])[-1]
    check('search narrows the city choices', menu_opts('city') == ['Any', 'Wellington'], menu_opts('city'))
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    check('and the role choices', menu_opts('role') == ['Any', 'DJ'])
    pg.keyboard.press('Escape')
    ctx.close()
    # a filter change that fails: says so with Try again, and the chips still work
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    pg.evaluate("window.__rpcFailIf = n => n === 'business_contacts_table'")
    chip(pg, 'follower'); pg.wait_for_timeout(1800)
    main = pg.locator('main').inner_text()
    check('a failed filter change says so with Try again', 'Business contacts couldn’t be loaded.' in main and pg.locator('main .bizcfailed button', has_text='Try again').count() == 1
          and 'Nobody here' not in main and pg.locator(f'{TBL} .dt-chip.on[data-status="follower"]').count() == 1, main[:300])
    pg.evaluate('window.__rpcFailIf = null')
    chip(pg, 'guest')
    check('the chips still work after it', last(pg)['p_filters'] == {'link': 'guest'} and names(pg) == ['Jo Marsh', 'Lee Park', 'Mia Stone'] and pg.locator('main .bizcfailed').count() == 0, names(pg))
    pg.evaluate("window.__rpcFailIf = n => n === 'business_contacts_table'")
    chip(pg, 'all'); pg.wait_for_timeout(1800)
    pg.evaluate('window.__rpcFailIf = null')
    pg.locator('main .bizcfailed button', has_text='Try again').click(); pg.wait_for_timeout(800)
    check('and so does Try again', names(pg) == NAMES, names(pg))
    ctx.close()
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    if PHONE:
        pg.locator(f'{TBL} .dt-phonesort select').select_option('notes:desc'); pg.wait_for_timeout(500)
        check('sort by notes: sent to the database', last(pg)['p_sort'] == 'notes' and last(pg)['p_dir'] == 'desc' and names(pg)[0] == 'Jo Marsh', last(pg))
    else:
        pg.locator(f'{TBL} .dt-sort[data-sort="city"]').click(); pg.wait_for_timeout(500)
        check('sort by city: sent to the database', last(pg)['p_sort'] == 'city' and last(pg)['p_dir'] == 'asc' and names(pg)[:4] == ['Jo Marsh', 'Kai Moana', 'Rua Tane', 'Lee Park'], [last(pg), names(pg)])
    ctx.close()
    big = mock()
    big['bizContacts'][BIZ] += [row(f'q{i:02d}', 'member', f'Pat{i:02d} Lee', [{'type': 'follower', 'since': '2026-09-01T00:00:00Z'}], city='Auckland', handle=f'pat{i:02d}') for i in range(60)]
    ctx, pg = open_page(b, big, '#/b/northside/contacts')
    check('a page of 50', len(names(pg)) == 50 and '50 of 66' in pg.locator(f'{TBL} .dt-more').inner_text(), [len(names(pg)), pg.locator(f'{TBL} .dt-more').inner_text()])
    pg.locator(f'{TBL} .dt-more button').click(); pg.wait_for_timeout(600)
    check('More asks for the next page', last(pg)['p_offset'] == 50 and len(names(pg)) == 66, last(pg))
    ctx.close()

    # 3. Add to a list: only this business's lists; who can't be added is skipped, and the message says how many
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    tick(pg, 'p1'); tick(pg, 'p2'); tick(pg, OLA); tick(pg, 'p3')
    check('the bar offers Add to a list, Invite to an event and Invite to a board', bulkbtn(pg, 'list').count() == 1 and bulkbtn(pg, 'invite').count() == 1 and bulkbtn(pg, 'board').count() == 1,
          pg.locator('.dt-bar').inner_text())
    bulkbtn(pg, 'list').click(); pg.wait_for_timeout(700)
    opts = [' '.join(x.split()) for x in dlg(pg).locator('.owneropt').all_inner_texts()]
    check('only this business\'s lists, and New list', opts == ['Northside VIPs Northside Records', 'New list…'], opts)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(400)
    check('Escape adds nobody, keeps the selection, focus back', not rpcs(pg, 'list_add') and '4 selected' in pg.locator('.dt-bar').inner_text()
          and pg.evaluate("document.activeElement && document.activeElement.dataset.bulk") == 'list')
    bulkbtn(pg, 'list').click(); pg.wait_for_timeout(700)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('only who can be added and isn\'t in it yet is sent (Rua is already in it)', rpcs(pg, 'list_add') == [{'p_list': G2, 'p_ids': ['p1']}], rpcs(pg, 'list_add'))
    check('the message says who was already in it apart, and counts the rest without who or why',
          lastflash(pg) == 'Added 1 to Northside VIPs. 1 was already in it. 2 couldn’t be added.', lastflash(pg))
    if not PHONE:
        check('the list loads again and shows the list', pg.locator(f'{TBL} [data-id="p1"] a.pill', has_text='Northside VIPs').count() == 1)
    check('selection cleared', pg.locator('.dt-bar:visible').count() == 0)
    ctx.close()

    # 3a. Everyone ticked is already in it: nothing sent, said so; the database adds nobody: "Added 0" and how many
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    tick(pg, 'p3')
    bulkbtn(pg, 'list').click(); pg.wait_for_timeout(700)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('all already in it: nothing sent, said so', not rpcs(pg, 'list_add') and lastflash(pg) == 'They’re all already in Northside VIPs.', lastflash(pg))
    tick(pg, 'p1'); tick(pg, 'p4')
    pg.evaluate("window.__MOCK.rpc.list_add = 0")
    bulkbtn(pg, 'list').click(); pg.wait_for_timeout(700)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('added 0: says they couldn\'t be added, never why', rpcs(pg, 'list_add') == [{'p_list': G2, 'p_ids': ['p1']}] and lastflash(pg) == 'Added 0 to Northside VIPs. 2 couldn’t be added.', lastflash(pg))
    ctx.close()

    # 3b. A new list from the picker belongs to this business: no owner step
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    tick(pg, 'p3')
    bulkbtn(pg, 'list').click(); pg.wait_for_timeout(700)
    dlg(pg).locator('.owneropt', has_text='New list').click()
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(500)
    d = dlg(pg)
    check('New list: a name, saying whose it will be', d.count() == 1 and 'It will belong to Northside Records' in d.inner_text() and d.locator('.ng-owners:visible').count() == 0
          and d.locator('button[type=submit]').inner_text() == 'Make list', d.inner_text() if d.count() else '')
    d.locator('input[type=text]').fill('Spring list'); d.locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    sv = rpcs(pg, 'list_save')
    check('made for the business', sv == [{'p_id': None, 'p_name': 'Spring list', 'p_business': BIZ}], sv)
    ga = rpcs(pg, 'list_add')
    check('and they go in it', len(ga) == 1 and ga[0]['p_ids'] == ['p3'] and ga[0]['p_list'] not in (G1, G2, G3), ga)
    check('says so', lastflash(pg) == 'Added 1 to Spring list.', lastflash(pg))
    ctx.close()

    # 3c. Nobody who can be added or invited: says so, sends nothing
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    tick(pg, 'p4'); tick(pg, MIA)
    bulkbtn(pg, 'list').click(); pg.wait_for_timeout(500)
    check('none can be added: says so, no dialog, nothing sent', dlg(pg).count() == 0 and not rpcs(pg, 'list_add')
          and lastflash(pg) == 'None of them can be added: they’ve asked not to be, or aren’t on the app.' and '2 selected' in pg.locator('.dt-bar').inner_text(), lastflash(pg))
    # ticket 19: nobody ticked can be invited, so Invite isn't offered at all
    for key in ('invite', 'board'):
        check(f'{key}: none can be invited, so it isn\'t offered', bulkbtn(pg, key).count() == 0 and '2 selected' in pg.locator('.dt-bar').inner_text(), pg.locator('.dt-bar').inner_text())
    ctx.close()

    # 4. Invite to an event (this business's events) and to a board
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    tick(pg, 'p1'); tick(pg, 'p2'); tick(pg, OLA)
    check('invites count members only', 'Invite to an event' in bulkbtn(pg, 'invite').inner_text())
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(500)
    opts = [x.split(' · ')[0] for x in dlg(pg).locator('option').all_inner_texts()]
    check('only this business\'s upcoming events', opts == ['Spring showcase'], opts)
    check('says before sending how many will be skipped', dlg(pg).locator('.skipahead').inner_text().strip() == '1 isn’t on the app, and can’t be invited from here yet.',
          dlg(pg).inner_text())
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('members invited by id', len(inv) == 1 and inv[0]['p_event'] == E1 and inv[0]['p_list'] is None and inv[0]['p_ids'] == ['p1', 'p2'], inv)
    check('says how many couldn\'t be invited', lastflash(pg) == 'Invited 2. 1 isn’t on the app, and can’t be invited from here yet.', lastflash(pg))
    tick(pg, 'p1'); tick(pg, 'p4')
    bulkbtn(pg, 'board').click(); pg.wait_for_timeout(500)
    check('Invite to a board: only this business\'s boards you moderate, never your own personal one', [x.strip() for x in dlg(pg).locator('.owneropt').all_inner_texts()] == ['Northside sessions'],
          dlg(pg).locator('.owneropt').all_inner_texts())
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    check('board invite by id, without who took themselves out', rpcs(pg, 'board_invite_people') == [{'p_board': BBOARD, 'p_ids': ['p1'], 'p_list': None, 'p_as_moderator': False}], rpcs(pg, 'board_invite_people'))
    check('and says how many couldn\'t be', lastflash(pg) == 'Invited 1. 1 couldn’t be invited right now.', lastflash(pg))
    ctx.close()

    # 4b. Tickets 17 and 19: "Stopped emails". Rua stopped Northside's emails, Lee isn't invitable (the list says so,
    #     never why). The mark, the chip with its count, the filter sent to the database; Invite only where it would
    #     work; before sending, how many will be skipped and why (stopped apart); after, the database's own reasons too.
    m = mock()
    for r in m['bizContacts'][BIZ]:
        r['stopped'] = r['id'] == 'p3'
        r['invitable'] = r['id'] == 'p1'
    m['rpc']['invite_people_to_event'] = {'invited': 1, 'guests': 0, 'total': 1, 'already': 0, 'skipped': {'not_linked': 0, 'stopped': 0, 'unavailable': 0, 'daily_limit': 0}}
    ctx, pg = open_page(b, m, '#/b/northside/contacts')
    rua = pg.locator('[data-id="p3"]')
    check('Stopped emails: marked on their row, and only theirs', rua.locator('.bizc-stopped').inner_text().strip() == 'Stopped emails'
          and pg.locator('.bizc-stopped').count() == 1, pg.locator('.bizc-stopped').count())
    chip = pg.locator('.dt-chip[data-status="stopped"]')
    check('a Stopped emails chip with its count', ' '.join(chip.inner_text().split()) == 'Stopped emails 1', chip.inner_text() if chip.count() else '')
    chip.click(); pg.wait_for_timeout(600)
    last = rpcs(pg, 'business_contacts_table')[-1]
    check('the chip asks the database for people who stopped', last['p_filters'] == {'stopped': True}, last)
    check('and lists only them', names(pg) == ['Rua Tane'], names(pg))
    body = pg.locator('main').inner_text().lower()
    check('nothing on the screen mentions a holiday', 'holiday' not in body)
    pg.locator('.dt-chip[data-status="all"]').click(); pg.wait_for_timeout(600)
    tick(pg, 'p3')
    check('someone who stopped: no Invite to an event or a board', bulkbtn(pg, 'invite').count() == 0 and bulkbtn(pg, 'board').count() == 0 and bulkbtn(pg, 'list').count() == 1,
          pg.locator('.dt-bar').inner_text())
    tick(pg, 'p2')
    check('nor for someone the list says can\'t be invited', bulkbtn(pg, 'invite').count() == 0, pg.locator('.dt-bar').inner_text())
    tick(pg, 'p1')
    check('with someone who can: Invite is offered', bulkbtn(pg, 'invite').count() == 1 and bulkbtn(pg, 'board').count() == 1)
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(500)
    ahead = dlg(pg).locator('.skipahead').inner_text().strip() if dlg(pg).locator('.skipahead').count() else ''
    check('before sending: how many will be skipped, stopped apart from the rest', ahead ==
          '1 of the people you picked won’t be invited: they’ve stopped emails from Northside Records. 1 of the people you picked can’t be invited, so they’ll be skipped.', ahead)
    check('no holiday in the dialog either', 'holiday' not in dlg(pg).inner_text().lower())
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('only who can be invited is sent', len(inv) == 1 and inv[0]['p_ids'] == ['p1'], inv)
    check('after: invited, and who was skipped and why, never who', lastflash(pg) ==
          'Invited 1. 1 skipped: they’ve stopped emails from Northside Records. 1 couldn’t be invited right now.', lastflash(pg))
    # the database skips some too: its counts and the list's add up, one line per reason. Jo (the one sent) turns out
    # to have stopped too, so nobody new is invited
    m2 = copy.deepcopy(m)
    m2['rpc']['invite_people_to_event'] = {'invited': 0, 'guests': 0, 'total': 0, 'already': 0, 'skipped': {'not_linked': 0, 'stopped': 1, 'unavailable': 0, 'daily_limit': 0}}
    m2['rpc']['board_invite_people'] = {'invited': 0, 'already': 0, 'skipped': {'not_linked': 0, 'stopped': 1, 'unavailable': 0}}
    ctx.close()
    ctx, pg = open_page(b, m2, '#/b/northside/contacts')
    tick(pg, 'p1'); tick(pg, 'p3')
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(500)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    check('the database\'s reasons added to the list\'s', lastflash(pg) ==
          'Nobody new was invited. 2 skipped: they’ve stopped emails from Northside Records.', lastflash(pg))
    tick(pg, 'p1'); tick(pg, 'p3')
    bulkbtn(pg, 'board').click(); pg.wait_for_timeout(500)
    check('the board dialog says it before sending too', 'won’t be invited: they’ve stopped emails from Northside Records.' in dlg(pg).inner_text(), dlg(pg).inner_text())
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    check('and the board message after', lastflash(pg) == 'Nobody new was invited. 2 skipped: they’ve stopped emails from Northside Records.', lastflash(pg))
    check('no browser pop-ups', popups == [], popups)
    ctx.close()
    # 4c. The database from before "Stopped emails" (S.oldDb): no mark, the chip shows nobody rather than everyone,
    #     Invite is offered as before and falls back to the old function with today's line
    mo = copy.deepcopy(m); mo['oldDb'] = True; mo['rpc'].pop('invite_people_to_event', None); mo['rpc']['invite_to_event'] = 1
    ctx, pg = open_page(b, mo, '#/b/northside/contacts')
    check('old database: the list loads, no Stopped emails mark', len(names(pg)) >= 3 and pg.locator('.bizc-stopped').count() == 0, names(pg))
    pg.locator('.dt-chip[data-status="stopped"]').click(); pg.wait_for_timeout(600)
    check('old database: the Stopped emails chip shows nobody, never the whole list', names(pg) == [], names(pg))
    pg.locator('.dt-chip[data-status="all"]').click(); pg.wait_for_timeout(600)
    tick(pg, 'p1')
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(500)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('old database: Invite falls back to the old function', len(rpcs(pg, 'invite_to_event')) == 1 and lastflash(pg).startswith('Invited 1.'), [rpcs(pg, 'invite_to_event'), lastflash(pg)])
    ctx.close()
    ctx, pg = open_page(b, mock(boards=False), '#/b/northside/contacts')
    pg.wait_for_timeout(500); tick(pg, 'p1')
    check('only a personal board you moderate, none of this business\'s: no Invite to a board', bulkbtn(pg, 'board').count() == 0 and bulkbtn(pg, 'list').count() == 1, pg.locator('.dt-bar').inner_text())
    ctx.close()
    # its boards couldn't be checked: offered, and the dialog says so and checks again
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts', "window.__rpcFailIf = n => n === 'business_boards' && !window.__ok;")
    pg.wait_for_timeout(1800); tick(pg, 'p1')
    check('boards couldn\'t be checked: Invite to a board is offered', bulkbtn(pg, 'board').count() == 1, pg.locator('.dt-bar').inner_text())
    bulkbtn(pg, 'board').click(); pg.wait_for_timeout(2200)
    txt = dlg(pg).inner_text() if dlg(pg).count() else ''
    check('and the dialog says they couldn\'t be loaded, not "none"', 'Your boards couldn’t be loaded.' in txt and 'don’t moderate' not in txt and dlg(pg).locator('.owneropt').count() == 0, txt)
    pg.evaluate('window.__ok = true')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    check('checking again finds only this business\'s board', [x.strip() for x in dlg(pg).locator('.owneropt').all_inner_texts()] == ['Northside sessions'] and not rpcs(pg, 'board_invite'),
          dlg(pg).locator('.owneropt').all_inner_texts())
    ctx.close()

    # 5. A team member who isn't an admin uses it too
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/manage')
    check('team: the tile is there', pg.locator('main .dash [data-section="contacts"]').count() == 1)
    menu(pg)
    sub = pg.locator('#side').evaluate("n => [...n.querySelectorAll('a')].map(a => a.getAttribute('href'))")
    check('team: in the menu', '#/b/northside/contacts' in sub, sub)
    menu_close(pg)
    ctx.close()
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/contacts')
    check('team: the list opens', hsh(pg) == '#/b/northside/contacts' and names(pg) == NAMES, [hsh(pg), names(pg)])
    ctx.close()

    # 5b. What the team isn't told (new-look 114 part 1). Rua and Ola (not on the app) stopped its emails and Kai took himself out; Una is
    #     someone the caller added, who isn't on the app and has stopped too; one row was imported by Sam with no name
    def team(role='team'):
        m = mock(role=role); P = m['bizContacts'][BIZ]
        for r in P:
            r['stopped'] = r['id'] in ('p3', OLA); r['invitable'] = r['id'] == 'p1'
        m['tables']['event_organizers'] = [{'event_id': E1, 'profile_id': 'u1'}]   # someone who isn't an admin invites to an event they organize
        off = {'type': 'not_on_app'}
        P += [dict(row(U(63), 'not_on_app', 'Una Vale', [dict(ADDED_BY_SAM, by_id='u1', by_name='Tim Bern'), off], email='una@example.com', can_add=False), stopped=True, invitable=False),
              dict(row(U(64), 'not_on_app', 'noname@example.com', [dict(ADDED_BY_SAM, how='import'), off], email='noname@example.com', can_add=False), stopped=False, invitable=False)]
        m['rpc']['invite_people_to_event'] = {'invited': 1, 'guests': 0, 'total': 1, 'already': 0, 'skipped': {'not_linked': 0, 'stopped': 0, 'unavailable': 3, 'daily_limit': 0}}
        return m
    ctx, pg = open_page(b, team('admin'), '#/b/northside/contacts')
    check('admin: the marks and every email', pg.locator('.bizc-stopped').count() == 3 and pg.locator('.bizc-left').count() == 1 and pg.locator(f'{TBL} a[href^="mailto:"]').count() == 4,
          [pg.locator('.bizc-stopped').count(), pg.locator('.bizc-left').count(), pg.locator(f'{TBL} a[href^="mailto:"]').count()])
    check('admin: the Stopped emails chip is a button, counting everyone', ' '.join(pg.locator('button.dt-chip[data-status="stopped"]').inner_text().split()) == 'Stopped emails 3')
    pg.screenshot(path=f'/tmp/k/bizcontacts_admin_{W}.png', full_page=True)
    pg.locator('button.dt-chip[data-status="stopped"]').click(); pg.wait_for_timeout(600)
    # they stop being an admin while the page's choice is kept: back to everyone, never an empty list with nothing lit
    pg.evaluate("window.__MOCK.tables.business_members.find(m => m.profile_id === 'u1' && m.business_id === '%s').role = 'team'" % BIZ)
    pg.evaluate("location.hash = '#/b/northside'"); pg.wait_for_timeout(1200)
    pg.evaluate("location.hash = '#/b/northside/contacts'"); pg.wait_for_timeout(1500)
    check('no longer an admin: everyone shows, the chosen chip is let go', pg.locator('span.dt-chip.still[data-status="stopped"]').count() == 1 and len(names(pg)) == 8
          and pg.locator('.dt-chip.on').get_attribute('data-status') == 'all', [names(pg), pg.locator('.dt-chips').inner_text()])
    ctx.close()
    ctx, pg = open_page(b, team(), '#/b/northside/contacts')
    check('team: no row says who stopped or who left', pg.locator('.bizc-stopped, .bizc-left').count() == 0 and 'Took themselves out' not in pg.locator('main').inner_text())
    still = pg.locator('.dt-chip[data-status="stopped"]')
    check('team: how many members stopped, as words', still.count() == 1 and ' '.join(still.inner_text().split()) == 'Stopped emails 1' and still.evaluate('n => n.tagName') == 'SPAN'
          and still.get_attribute('aria-pressed') is None and still.get_attribute('tabindex') is None and still.get_attribute('role') is None, still.evaluate('n => n.outerHTML'))
    n0 = len(rpcs(pg, 'business_contacts_table')); still.click(); pg.wait_for_timeout(500)
    check('team: it opens nothing', len(rpcs(pg, 'business_contacts_table')) == n0 and len(names(pg)) == 8, names(pg))
    mails = pg.locator(f'{TBL} a[href^="mailto:"]').evaluate_all("ns => ns.map(n => n.getAttribute('href')).sort()")
    check('team: an email off the app only on a row they added', mails == ['mailto:jo@example.com', 'mailto:una@example.com'], mails)
    check('team: a row with no name to show is a dash, never its address', '—' in names(pg) and 'noname@' not in pg.content() and 'null' not in pg.locator(TBL).inner_text(), names(pg))
    labels = pg.locator(f'{TBL} [data-id="{U(64)}"] [aria-label]').evaluate_all("ns => ns.map(n => n.getAttribute('aria-label'))")
    check('team: nor does a label say null', bool(labels) and not any('null' in x or 'undefined' in x for x in labels), labels)
    pg.locator(f'{TBL} .dt-search').fill('ola@example.com'); pg.wait_for_timeout(800)
    check('team: searching an address they may not read finds nobody', names(pg) == [], names(pg))
    pg.locator(f'{TBL} .dt-search').fill('rua'); pg.wait_for_timeout(800)
    check('team: the count is the business\'s, whatever is searched', names(pg) == ['Rua Tane'] and ' '.join(still.inner_text().split()) == 'Stopped emails 1', still.inner_text())
    pg.locator(f'{TBL} .dt-search').fill(''); pg.wait_for_timeout(800)
    check('team: fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/bizcontacts_team_{W}.png', full_page=True)
    # every member ticked is sent; the database says how many it left out, and the page gives no reason
    tick(pg, 'p3')
    check('team: Invite and Add to a list are offered for anyone on the app', all(bulkbtn(pg, k).count() == 1 for k in ('invite', 'board', 'list')), pg.locator('.dt-bar').inner_text())
    for i in ('p1', 'p2', 'p4', OLA): tick(pg, i)
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(500)
    ahead = dlg(pg).locator('.skipahead').inner_text().strip() if dlg(pg).locator('.skipahead').count() else ''
    check('team: before sending, only who isn\'t on the app', ahead == '1 isn’t on the app, and can’t be invited from here yet.', ahead)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('team: everyone ticked on the app is sent', len(inv) == 1 and sorted(inv[0]['p_ids']) == ['p1', 'p2', 'p3', 'p4'], inv)
    check('team: after, how many couldn\'t be, with no reason', '3 couldn’t be invited right now.' in lastflash(pg) and 'stopped' not in lastflash(pg), lastflash(pg))
    for i in ('p1', 'p2', 'p4'): tick(pg, i)
    bulkbtn(pg, 'list').click(); pg.wait_for_timeout(700)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    ga = rpcs(pg, 'list_add')
    check('team: everyone ticked is sent to the list too', len(ga) == 1 and sorted(ga[0]['p_ids']) == ['p1', 'p2', 'p4'], ga)
    check('team: and how many couldn\'t be added', lastflash(pg) == 'Added 1 to Northside VIPs. 2 couldn’t be added.', lastflash(pg))
    ctx.close()

    # 6. Outside the team: the public page
    ctx, pg = open_page(b, mock(role=None), '#/b/northside/contacts')
    check('outside the team: sent to the public page', hsh(pg) == '#/b/northside' and not rpcs(pg, 'business_contacts_table') and pg.locator(TBL).count() == 0, hsh(pg))
    ctx.close()
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts', 'window.__bizcRefuse = true;')
    pg.wait_for_timeout(800)
    check('refused by the database: sent to the public page, asked once', hsh(pg) == '#/b/northside' and len(rpcs(pg, 'business_contacts_table')) == 1
          and 'Nobody here yet' not in pg.locator('main').inner_text(), [hsh(pg), rpcs(pg, 'business_contacts_table')])
    ctx.close()

    # 7. A failed load says so with Try again; the empty state only after a load that worked
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts', "window.__rpcFailIf = n => n === 'business_contacts_table';")
    pg.wait_for_timeout(2200)
    main = pg.locator('main').inner_text()
    check('failed: says so with Try again, never "nobody here"', 'Business contacts couldn’t be loaded.' in main and pg.locator('main .bizcfailed button', has_text='Try again').count() == 1
          and 'Nobody here' not in main and hsh(pg) == '#/b/northside/contacts', main[:300])
    pg.evaluate('window.__rpcFailIf = null'); pg.locator('main .bizcfailed button', has_text='Try again').click(); pg.wait_for_timeout(900)
    check('Try again loads them', names(pg) == NAMES and pg.locator('main .bizcfailed').count() == 0, names(pg))
    ctx.close()
    ctx, pg = open_page(b, mock(people=False), '#/b/northside/contacts')
    main = pg.locator('main').inner_text()
    check('empty: says who will show up here', 'Nobody here yet. Followers, guests at your events and people your team adds will show up here.' in main, main[:300])
    ctx.close()

    # 9. Ticket 13: who added them and when; taking people off the list (admins only); nothing can be edited
    rmbtn = lambda pg, i: pg.locator(f'{TBL} [data-id="{i}"] button.bizc-remove')
    # Jo (a follower and guest) is in one of its lists too, so taking them off does something
    jo_in_list = mock(); jo_in_list['tables']['list_members'] += [{'list_id': G2, 'profile_id': 'p1', 'offline_id': None}, {'list_id': G2, 'profile_id': 'p2', 'offline_id': None}]
    ctx, pg = open_page(b, jo_in_list, '#/b/northside/contacts')
    r = rowtext(pg, 'p3')
    day = pg.evaluate("new Intl.DateTimeFormat('en', { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date('2026-11-01T00:00:00Z'))")
    check('"Added by" with the date', 'Added by Sam Rivera · ' + day in r, [r, day])
    check('a former member: the date too', 'Added by a former member · ' + day in rowtext(pg, 'p4'), rowtext(pg, 'p4'))
    check('admin: Take off the list where it does something (added by a teammate, or in its lists)', all(rmbtn(pg, i).count() == 1 for i in ('p1', 'p3', 'p4', OLA))
          and 'Remove from contacts' in rmbtn(pg, 'p3').inner_text())
    check('not where it would do nothing (only a follower or guest, in none of its lists)', rmbtn(pg, MIA).count() == 0)
    check('nothing on the list can be edited', pg.locator(f'{TBL} button, {TBL} a').filter(has_text='Edit').count() == 0
          and pg.locator(f'{TBL} [contenteditable], {TBL} tbody input:not(.dt-tick), {TBL} .dt-prow input:not(.dt-tick)').count() == 0)
    # one person: the dialog names them and says what it does; Cancel sends nothing and gives focus back
    rmbtn(pg, 'p3').focus(); rmbtn(pg, 'p3').click(); pg.wait_for_timeout(300)
    d = dlg(pg); txt = ' '.join(d.inner_text().split()) if d.count() else ''
    check('an app dialog names them', d.count() == 1 and 'remove rua tane from contacts?' in txt.lower(), txt)
    check('and says what it does', 'They come out of Northside Records’s contacts and off its lists.' in txt and 'still shows for that' in txt
          and 'Nothing is deleted from anyone’s own contacts.' in txt, txt)
    d.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel: nothing sent, focus back', not rpcs(pg, 'business_contact_remove') and pg.evaluate("document.activeElement && document.activeElement.classList.contains('bizc-remove')"))
    rmbtn(pg, 'p3').click(); pg.wait_for_timeout(300)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape: nothing sent', not rpcs(pg, 'business_contact_remove') and dlg(pg).count() == 0)
    n0 = len(rpcs(pg, 'business_contacts_table'))
    rmbtn(pg, 'p3').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('confirmed: one call, with the row\'s id', rpcs(pg, 'business_contact_remove') == [{'p_business': BIZ, 'p_person': 'p3'}], rpcs(pg, 'business_contact_remove'))
    check('says so', lastflash(pg) == 'Removed Rua Tane from contacts.', lastflash(pg))
    check('the list loads again: they\'re gone, and out of its list', len(rpcs(pg, 'business_contacts_table')) > n0 and 'Rua Tane' not in names(pg)
          and pg.evaluate("window.__MOCK.tables.list_members.filter(m => m.profile_id === 'p3').length") == 0, names(pg))
    # a follower and guest: still on the list, said plainly
    rmbtn(pg, 'p1').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('only a follower or guest: says they\'re still on the list', lastflash(pg) == 'Jo Marsh is still in contacts through another link.' and 'Jo Marsh' in names(pg), lastflash(pg))
    ctx.close()
    # several at once, from the bar; a failure part way says so, and Try again does only who's left
    ctx, pg = open_page(b, jo_in_list, '#/b/northside/contacts', "window.__rpcFailIf = (n, a) => n === 'business_contact_remove' && a.p_person === '%s' && !window.__ok;" % OLA)
    tick(pg, 'p3'); tick(pg, OLA); tick(pg, 'p1'); tick(pg, MIA)
    check('the bar offers Take off the list', bulkbtn(pg, 'remove').count() == 1 and 'Remove from contacts' in bulkbtn(pg, 'remove').inner_text(), pg.locator('.dt-bar').inner_text())
    bulkbtn(pg, 'remove').click(); pg.wait_for_timeout(300)
    txt = ' '.join(dlg(pg).inner_text().split()) if dlg(pg).count() else ''
    check('the dialog counts only who it does something for', 'remove 3 people from contacts?' in txt.lower() and 'off its lists' in txt, txt)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(2000)
    txt = ' '.join(dlg(pg).inner_text().split()) if dlg(pg).count() else ''
    check('a failure: the dialog stays and says so', dlg(pg).count() == 1 and 'Couldn’t remove everyone from contacts. Try again.' in txt, txt)
    pg.evaluate('window.__ok = true')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1200)
    calls = [a['p_person'] for a in rpcs(pg, 'business_contact_remove')]
    check('Try again: only who wasn\'t done yet', calls == ['p3', OLA, OLA, 'p1'] and dlg(pg).count() == 0, calls)
    check('says how many came off and how many are still linked', lastflash(pg) == 'Removed 2 from contacts. 1 is still in contacts through another link.', lastflash(pg))
    check('the list loads again', 'Rua Tane' not in names(pg) and 'Ola Ruiz' not in names(pg) and 'Jo Marsh' in names(pg) and pg.locator('.dt-bar:visible').count() == 0, names(pg))
    ctx.close()
    # nobody came off: no "Took 0" line
    ctx, pg = open_page(b, jo_in_list, '#/b/northside/contacts')
    tick(pg, 'p1'); tick(pg, 'p2')
    bulkbtn(pg, 'remove').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('all still linked: says only that', lastflash(pg) == '2 are still in contacts through another link.', lastflash(pg))
    ctx.close()
    # a team member who isn't an admin never sees it
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/contacts')
    tick(pg, 'p3')
    check('team: no Take off the list, on rows or in the bar', pg.locator(f'{TBL} .bizc-remove').count() == 0 and bulkbtn(pg, 'remove').count() == 0 and bulkbtn(pg, 'list').count() == 1)
    ctx.close()

    # 8. Japanese
    ctx, pg = open_page(b, mock(lang='ja'), '#/b/northside/contacts', lang='ja')
    main = pg.locator('main').inner_text()
    check('Japanese wording', pg.locator('main h1').inner_text() == 'ビジネスの連絡先' and 'フォロワー' in main and 'Sam Riveraが追加' in main, main[:300])
    ctx.close()

    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
