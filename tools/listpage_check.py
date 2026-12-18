# Ticket 07: a list's own page. Replaces the old Lists page's tests (lists_check.py and lists7c_check.py kept
# their other parts).
#  - a list opens from the Lists table and from a list pill in the People table; old addresses land sensibly
#  - its name, its owner and its people, in the same table as Contacts: all three kinds, how invites reach each
#  - a business list shows everyone in it, including people who aren't your contacts
#  - Rename and Delete are app dialogs; Delete says the people stay in your contacts and goes back to Lists
#  - tick people: Take out, Invite to an event (the whole list, or some), Invite to a board you moderate
#  - an invite button is left out when there's nothing to invite to
#  - the old page's "Lists for…" picker, "Everyone you can add" and its search and filters are gone
#  - a failed load says so, with Try again, never "nobody in this list"; never a browser pop-up
# FS_TEST_PORT=<port> python3 tools/listpage_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
# Until 04 six functions take their list as p_group / p_groups, so the app tries p_list / p_lists first and sends the
# same call again with the old name (lib.js rpcList): the pair counts as the one call it made
def sent_once(calls):   # 04: remove
    old = {'p_group': 'p_list', 'p_groups': 'p_lists'}   # 04: remove
    return [c for i, c in enumerate(calls) if not (i and c and any(k in c for k in old) and calls[i - 1] == {old.get(k, k): v for k, v in c.items()})]   # 04: remove
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
BIZ = '00000000-0000-4000-8000-0000000000b1'
G1, G2, G3 = '00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c2', '00000000-0000-4000-8000-0000000000c3'
EV = '00000000-0000-4000-8000-0000000000e1'
BOARD = '00000000-0000-4000-8000-0000000000d1'
O1, O2 = '00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000f2'
future = '2027-01-20T08:00:00+00:00'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def person(i, first, last, roles, city):
    return {'id': i, 'handle': first.lower(), 'first_name': first, 'last_name': last, 'roles': roles, 'city': city, 'avatar_path': None, 'deleting_at': None}
def mock(events=True, boards=True, lang='en'):
    T = {'profiles': [dict(me, locale=lang), person('p1', 'Jo', 'Marsh', 'Music supervisor', 'Auckland'), person('p2', 'Sam', 'Kim', 'Sync agent', 'Auckland'),
                      person('p4', 'Rua', 'Tane', 'Promoter', 'Wellington')],
         'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'business_groups': True}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'parent_id': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'team'}],
         'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': 'p1', 'status': 'accepted'}],
         'saved_contacts': [{'owner': 'u1', 'member': 'p2', 'source': 'search', 'created_at': '2026-11-01', 'removed_at': None}],
         'offline_contacts': [{'id': O1, 'owner': 'u1', 'name': 'Olga Ruiz', 'roles': 'Host', 'company': 'Bar Uno', 'email': 'olga@example.com'},
                              {'id': O2, 'owner': 'u1', 'name': 'Pia Lund', 'roles': 'DJ', 'company': None, 'email': None}],
         'events': [{'id': EV, 'host_id': 'u1', 'business_id': None, 'title': 'Sync night', 'translations': None, 'starts_at': future, 'ends_at': None,
                     'timezone': 'Pacific/Auckland', 'city': 'Auckland', 'cancelled': False, 'look': None}] if events else [],
         'event_organizers': [], 'rsvps': [], 'contact_tags': [], 'list_optouts': [],
         'lists': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars'},
                    {'id': G2, 'owner': 'u1', 'business_id': None, 'name': 'Empty one'},
                    {'id': G3, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs'}],
         # p4 is in the business list because a colleague added them: not Tim's contact
         'list_members': [{'list_id': G1, 'profile_id': 'p1', 'offline_id': None}, {'list_id': G1, 'profile_id': 'p2', 'offline_id': None},
                           {'list_id': G1, 'profile_id': None, 'offline_id': O1}, {'list_id': G1, 'profile_id': None, 'offline_id': O2},
                           {'list_id': G3, 'profile_id': 'p1', 'offline_id': None}, {'list_id': G3, 'profile_id': 'p4', 'offline_id': None}]}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'invite_to_event': 3, 'board_invite': 1,
                    'my_boards': {'mine': ([{'id': BOARD, 'name': 'Sync briefs', 'role': 'moderator'}] if boards else []) + [{'id': 'bx', 'name': 'Just reading', 'role': 'member'}]},
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh, init='', lang='en'):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale=lang)
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: sent_once([r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn])
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
rows = lambda pg: [' '.join(x.split()) for x in pg.locator('.dt[data-table="list"] [data-id]').all_inner_texts()]
names = lambda pg: pg.locator('.dt[data-table="list"] [data-id] .ct-who strong').all_text_contents()
dtitle = lambda pg: pg.locator('dialog.appdialog[open] h2').text_content()
ids = lambda pg: pg.evaluate("[...document.querySelectorAll('.dt[data-table=\"list\"] [data-id]')].map(e => e.getAttribute('data-id'))")
dlg = lambda pg: pg.locator('dialog.appdialog[open]')
def tick(pg, pid): pg.locator(f'.dt[data-table="list"] [data-id="{pid}"] input.dt-tick').check(); pg.wait_for_timeout(100)
bulkbtn = lambda pg, key: pg.locator(f'.dt-bar [data-bulk="{key}"]')
focused = lambda pg: pg.evaluate("(document.activeElement && (document.activeElement.className + '|' + document.activeElement.tagName)) || ''")

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. From the Lists table to a personal list's page
    ctx, pg = open_page(b, mock(), '#/contacts/lists')
    pg.locator(f'.dt[data-table="lists"] a[href="#/contacts/list/{G1}"]').click(); pg.wait_for_timeout(1000)
    check('a list in the Lists table opens its page', pg.evaluate('location.hash') == f'#/contacts/list/{G1}' and pg.locator('main h1').inner_text() == 'Showcase regulars',
          [pg.evaluate('location.hash'), pg.locator('main h1').inner_text()])
    main = pg.locator('main').inner_text()
    check('says whose it is and how many', 'Owner: Just me' in main and '4 people' in main, main[:300])
    check('Contacts is lit in the menu', pg.locator('.side-nav .nav-item.on[href="#/contacts"]').count() == 1)
    check('a way back to Lists', pg.locator('main a.backlink[href="#/contacts/lists"]').count() == 1)
    r = rows(pg)
    check('its people, A to Z, in the shared table', names(pg) == ['Jo Marsh', 'Olga Ruiz', 'Pia Lund', 'Sam Kim'], names(pg))
    check('all three kinds shown', 'Connected' in r[0] and 'Not on the app' in r[1] and 'On the app' in r[3], r)
    olga = pg.locator(f'.dt[data-table="list"] [data-id="{O1}"]')
    check('a contact not on the app opens their own page', olga.locator(f'a[href="#/person/{O1}"]').count() == 1)
    check('says invites reach them by email', 'Invites reach them by email.' in olga.inner_text(), olga.inner_text())
    pia = pg.locator(f'.dt[data-table="list"] [data-id="{O2}"]')
    check('no email: says invites can\'t reach them', 'invites can’t reach them' in pia.inner_text() and pia.locator('.invitehow.warn').count() == 1, pia.inner_text())
    check('an email address is never shown', '@example.com' not in main)
    check('a member opens their page', pg.locator('.dt[data-table="list"] a[href="#/m/jo"]').count() == 1)
    if not PHONE:
        heads = [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator('.dt-table thead th').all_text_contents() if x.strip()]
        check('columns: Name, Kind, Role, City', heads == ['Name', 'On the app', 'Role', 'City'], heads)
    check('the old picker, pool and filters are gone', 'Lists for' not in main and 'Everyone you can add' not in main
          and pg.locator('main .listside, main .listfilters, main .selrow, main .listlist').count() == 0, main[:300])
    pg.locator('.dt-search').fill('sync'); pg.wait_for_timeout(700)
    check('the table\'s own search finds people in the list', names(pg) == ['Sam Kim'], names(pg))
    pg.locator('.dt-search').fill(''); pg.wait_for_timeout(700)
    check('fits the screen', nowide(pg))
    ctx.close()

    # 2. A list pill in the People table opens the list
    ctx, pg = open_page(b, mock(), '#/contacts')
    if PHONE:
        check('(phone: the lists column is a desktop column)', True)
    else:
        pill = pg.locator(f'.dt[data-table="contacts"] a.pill[href="#/contacts/list/{G1}"]').first
        check('a list pill is a link to the list', pill.count() == 1 and pill.inner_text() == 'Showcase regulars')
        pill.click(); pg.wait_for_timeout(1000)
        check('the pill opens the list', pg.evaluate('location.hash') == f'#/contacts/list/{G1}' and pg.locator('main h1').inner_text() == 'Showcase regulars')
    ctx.close()

    # 3. A business list, by its old address: everyone in it, including someone who isn't your contact
    ctx, pg = open_page(b, mock(), f'#/contacts/groups/{BIZ}/{G3}')
    check('the old address lands on the list\'s page', pg.evaluate('location.hash') == f'#/contacts/list/{G3}', pg.evaluate('location.hash'))
    main = pg.locator('main').inner_text()
    check('owner is the business, shared with its team', 'Owner: Northside Records' in main and 'Shared with everyone on its team.' in main, main[:300])
    r = rows(pg)
    check('everyone in the business list, including a colleague\'s contact', names(pg) == ['Jo Marsh', 'Rua Tane'] and 'On the app' in r[1], r)
    check('read from the list itself, not your contacts', not rpcs(pg, 'my_contacts_table'))
    ctx.close()
    # older addresses: an owner alone lands on the Lists table; #/groups/<owner>/<group> on the list
    for old, want in ((f'#/contacts/groups/me', '#/contacts/lists'), (f'#/contacts/groups/{BIZ}', '#/contacts/lists'), (f'#/groups/me/{G1}', f'#/contacts/list/{G1}')):
        ctx, pg = open_page(b, mock(), old)
        ok = pg.evaluate('location.hash') == want and (pg.locator('.dt[data-table="lists"]').count() == 1 if want.endswith('lists') else pg.locator('main h1').inner_text() == 'Showcase regulars')
        check(f'{old} lands on {want}', ok, pg.evaluate('location.hash'))
        ctx.close()

    # 4. Rename: an app dialog with the name in it
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}')
    pg.locator('main .g-rename').click(); pg.wait_for_timeout(300)
    check('Rename opens an app dialog with the name', dlg(pg).count() == 1 and dlg(pg).locator('input[type=text]').input_value() == 'Showcase regulars')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape closes it without saving, focus back on Rename', dlg(pg).count() == 0 and not rpcs(pg, 'list_save') and 'g-rename' in focused(pg), focused(pg))
    pg.locator('main .g-rename').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('  ')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(300)
    check('an empty name is caught in the dialog', dlg(pg).count() == 1 and 'Give the list a name' in dlg(pg).inner_text() and not rpcs(pg, 'list_save'))
    dlg(pg).locator('input[type=text]').fill('Showcase crew')
    dlg(pg).locator('input[type=text]').press('Enter'); pg.wait_for_timeout(700)
    check('saved under the same owner', rpcs(pg, 'list_save') == [{'p_id': G1, 'p_name': 'Showcase crew', 'p_business': None}], rpcs(pg, 'list_save'))
    check('the new name shows, focus back on Rename', dlg(pg).count() == 0 and pg.locator('main h1').inner_text() == 'Showcase crew' and 'g-rename' in focused(pg), focused(pg))
    ctx.close()

    # 5. Delete: says the people stay; Cancel keeps it; OK goes back to Lists with the count down
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}')
    pg.locator('main .g-delete').click(); pg.wait_for_timeout(300)
    check('Delete opens an app dialog that says the people stay in your contacts', dlg(pg).count() == 1 and 'The people stay in your contacts' in dlg(pg).inner_text(), dlg(pg).inner_text() if dlg(pg).count() else '')
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel keeps the list, focus back on Delete', not rpcs(pg, 'list_drop') and pg.locator('main h1').inner_text() == 'Showcase regulars' and 'g-delete' in focused(pg), focused(pg))
    pg.locator('main .g-delete').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1200)
    check('deleted', rpcs(pg, 'list_drop') == [{'p_id': G1}], rpcs(pg, 'list_drop'))
    gt = [' '.join(x.split()) for x in pg.locator('.dt[data-table="lists"] [data-id]').all_inner_texts()]
    bar = ' '.join(pg.locator('main .seg.views .segbtn[data-view="lists"]').inner_text().split())
    check('back on the Lists table, without it, count down', pg.evaluate('location.hash') == '#/contacts/lists' and len(gt) == 2 and not any('Showcase' in x for x in gt) and bar == 'Lists 2', [gt, bar])
    ctx.close()

    # 5b. Deleting a business list says nobody leaves anyone's contacts
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G3}')
    pg.locator('main .g-delete').click(); pg.wait_for_timeout(300)
    check('business list delete: nobody is removed from anyone\'s contacts', "Nobody is removed from anyone's contacts; only the list goes." in dlg(pg).inner_text(), dlg(pg).inner_text())
    ctx.close()

    # 6. Take out: tick people, an app dialog, they leave the table
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}')
    check('no bulk bar until someone is ticked', pg.locator('.dt-bar:visible').count() == 0)
    tick(pg, 'p2'); tick(pg, O2)
    check('the bar offers Take out, Invite to an event and Invite to a board', bulkbtn(pg, 'takeout').count() == 1 and bulkbtn(pg, 'invite').count() == 1 and bulkbtn(pg, 'board').count() == 1,
          pg.locator('.dt-bar').inner_text())
    bulkbtn(pg, 'takeout').click(); pg.wait_for_timeout(300)
    check('Take out asks in an app dialog', dlg(pg).count() == 1 and dtitle(pg) == 'Take 2 people out of Showcase regulars?', dlg(pg).inner_text() if dlg(pg).count() else '')
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(500)
    check('Cancel takes nobody out, keeps the selection, focus back on Take out', not rpcs(pg, 'list_remove') and len(rows(pg)) == 4
          and '2 selected' in pg.locator('.dt-bar').inner_text() and pg.evaluate("document.activeElement && document.activeElement.dataset.bulk") == 'takeout')
    bulkbtn(pg, 'takeout').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    rm = rpcs(pg, 'list_remove')
    check('taken out together, by id', rm and rm[0]['p_list'] == G1 and sorted(rm[0]['p_ids']) == sorted(['p2', O2]), rm)
    check('they leave the table and the count', sorted(ids(pg)) == sorted(['p1', O1]) and '2 people' in pg.locator('main .g-owner').inner_text(), [ids(pg), pg.locator('main .g-owner').inner_text()])
    ctx.close()

    # 7. Invite to an event: some of the list by id, then the whole list as the list
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}')
    tick(pg, 'p1')
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(400)
    check('Invite to an event is an app dialog with your event and Tim\'s wording', dlg(pg).count() == 1 and dlg(pg).locator('option', has_text='Sync night').count() == 1
          and dlg(pg).locator('textarea').input_value() == "I'd like to invite you to:")
    dlg(pg).locator('textarea').fill("I'd like to invite you to: sync night")
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('some of the list: invited by id, with the message', inv == [{'p_event': EV, 'p_list': None, 'p_ids': ['p1'], 'p_message': "I'd like to invite you to: sync night"}], inv)
    pg.locator('.dt[data-table="list"] input.dt-all').check() if not PHONE else [tick(pg, x) for x in ('p1', 'p2', O1, O2)]
    pg.wait_for_timeout(200)
    label = bulkbtn(pg, 'invite').inner_text()
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(400)
    check('the whole list: the dialog names it', dtitle(pg) == 'Invite Showcase regulars', dlg(pg).inner_text()[:200])
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('the whole list: invited as the list, so the invite records it', len(inv) == 2 and inv[1]['p_list'] == G1 and inv[1]['p_ids'] is None, inv)
    check('fits the screen', nowide(pg))
    ctx.close()
    # ticket 17: a list with someone you've only saved in it: the message says how many were skipped and why
    m = mock(); m['rpc']['invite_people_to_event'] = {'invited': 2, 'guests': 0, 'total': 2, 'already': 0,
                                                      'skipped': {'not_linked': 1, 'stopped': 0, 'unavailable': 0, 'daily_limit': 0}}
    ctx, pg = open_page(b, m, f'#/contacts/list/{G1}')
    tick(pg, 'p1'); tick(pg, 'p2')
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(400)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    fl = (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
    check('a list\'s page: invited and the saved-only line, never who', fl == 'Invited 2. 1 skipped: you have no link with them yet. Connect with them first.', fl)
    ctx.close()

    # 8. Invite to a board you moderate: members only; they each have to accept
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}')
    tick(pg, 'p1'); tick(pg, O1)
    bulkbtn(pg, 'board').click(); pg.wait_for_timeout(400)
    d = dlg(pg)
    check('Invite to a board: an app dialog with boards you moderate only', d.count() == 1 and [x.strip() for x in d.locator('.owneropt').all_inner_texts()] == ['Sync briefs'], d.inner_text() if d.count() else '')
    check('says each has to accept', 'join only if they accept' in d.inner_text())
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    bi = rpcs(pg, 'board_invite_people')
    check('members only, by id', bi == [{'p_board': BOARD, 'p_ids': ['p1'], 'p_list': None, 'p_as_moderator': False}], bi)
    check('focus lands on the page, not lost', 'H1' in focused(pg) or 'dt' in focused(pg), focused(pg))
    ctx.close()

    # 8b. Cancelling Invite to a board keeps the selection
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}')
    tick(pg, 'p1'); bulkbtn(pg, 'board').click(); pg.wait_for_timeout(400)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(400)
    check('cancelling Invite to a board keeps the selection', not rpcs(pg, 'board_invite_people') and '1 selected' in pg.locator('.dt-bar').inner_text()
          and pg.evaluate("document.activeElement && document.activeElement.dataset.bulk") == 'board')
    ctx.close()

    # 8c. A list of 60: select all ticks everyone, so the whole list is invited as the list
    big = mock()
    big['tables']['profiles'] += [person(f'q{i:02d}', f'Pat{i:02d}', 'Lee', 'Fan', 'Auckland') for i in range(60)]
    big['tables']['list_members'] += [{'list_id': G2, 'profile_id': f'q{i:02d}', 'offline_id': None} for i in range(60)]
    ctx, pg = open_page(b, big, f'#/contacts/list/{G2}')
    check('all 60 shown at once', len(ids(pg)) == 60, len(ids(pg)))
    if PHONE:
        pg.evaluate("document.querySelectorAll('.dt[data-table=\"list\"] input.dt-tick').forEach(x => x.click())"); pg.wait_for_timeout(300)
    else:
        pg.locator('.dt[data-table="list"] input.dt-all').check(); pg.wait_for_timeout(300)
    check('60 selected', '60 selected' in pg.locator('.dt-bar').inner_text(), pg.locator('.dt-bar').inner_text())
    bulkbtn(pg, 'invite').click(); pg.wait_for_timeout(400)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('a list of 60: invited as the whole list', len(inv) == 1 and inv[0]['p_list'] == G2 and inv[0]['p_ids'] is None, inv)
    ctx.close()

    # 8c. Lists between 02 and 04 (lists-rename 03): the whole list invited to an event, then to a board. Today the
    # database takes p_group, so each goes with p_list, is refused as no such function, and goes again with p_group;
    # after 04 (S.after04) p_list goes through the first time. Either way it reaches the database once, the older
    # function is never asked, and the message is the same.
    for after04 in (False, True):
        m = mock(); m['after04'] = after04; tag = 'after 04' if after04 else 'today'
        raw = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
        for kind, fn, older, key, args, said in (
                ('invite', 'invite_people_to_event', 'invite_to_event', 'p_list', {'p_event': EV, 'p_ids': None, 'p_message': "I'd like to invite you to:"}, 'Invited 3.'),
                ('board', 'board_invite_people', 'board_invite', 'p_list', {'p_board': BOARD, 'p_ids': None, 'p_as_moderator': False}, 'Invited 1.')):
            ctx, pg = open_page(b, m, f'#/contacts/list/{G1}')
            pg.locator('.dt[data-table="list"] input.dt-all').check() if not PHONE else [tick(pg, x) for x in ('p1', 'p2', O1, O2)]
            pg.wait_for_timeout(200)
            bulkbtn(pg, kind).click(); pg.wait_for_timeout(400)
            dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
            want = [dict(args, p_list=G1)] + ([] if after04 else [dict(args, p_group=G1)])
            got = raw(pg, fn)
            check(f'{tag}: the whole list to {"a board" if kind == "board" else "an event"}: p_list first' + ('' if after04 else ', then p_group, once'),
                  [json.dumps(x, sort_keys=True) for x in got] == [json.dumps(x, sort_keys=True) for x in want] and got[0].get('p_list') == G1 and not raw(pg, older), [got, raw(pg, older)])
            fl = (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
            check(f'{tag}: the {"board" if kind == "board" else "event"} invite says the same', fl.startswith(said), fl)
            ctx.close()

    # 9. Nothing to invite to: the invite buttons are left out
    ctx, pg = open_page(b, mock(events=False, boards=False), f'#/contacts/list/{G1}')
    tick(pg, 'p1')
    check('no event and no board: only Take out', bulkbtn(pg, 'takeout').count() == 1 and bulkbtn(pg, 'invite').count() == 0 and bulkbtn(pg, 'board').count() == 0, pg.locator('.dt-bar').inner_text())
    ctx.close()

    # 10. An empty list, a list that's gone, and loads that fail
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G2}')
    main = pg.locator('main').inner_text()
    check('an empty list says so, and how to add people', 'Nobody on this list yet.' in main and 'Add to a list' in main and '0 people' in main, main[:300])
    ctx.close()
    ctx, pg = open_page(b, mock(), '#/contacts/list/00000000-0000-4000-8000-0000000000c9')
    check('a list that\'s gone says so, with a way to Lists', "isn't here any more" in pg.locator('main').inner_text() and pg.locator('main a[href="#/contacts/lists"]').count() >= 1)
    ctx.close()
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}', 'window.__tableFail = { list_members: true };')
    pg.wait_for_timeout(2000)
    main = pg.locator('main').inner_text()
    check('people failed to load: says so with Try again, never "nobody in this list"', "This list couldn't be loaded." in main and pg.locator('main .listsfailed button', has_text='Try again').count() == 1
          and 'Nobody on this list' not in main and pg.locator('main h1').inner_text() == 'Showcase regulars', main[:300])
    pg.evaluate('window.__tableFail = {}'); pg.locator('main .listsfailed button', has_text='Try again').click(); pg.wait_for_timeout(1200)
    check('Try again loads them', len(rows(pg)) == 4 and pg.locator('main .listsfailed').count() == 0, rows(pg))
    ctx.close()
    ctx, pg = open_page(b, mock(), f'#/contacts/list/{G1}', "window.__rpcFailIf = n => n === 'my_boards';")
    pg.wait_for_timeout(1800)
    tick(pg, 'p1')
    check('boards couldn\'t be checked: Invite to a board stays', bulkbtn(pg, 'board').count() == 1)
    bulkbtn(pg, 'board').click(); pg.wait_for_timeout(400)
    check('and its dialog says it couldn\'t check, not "no boards"', "Your boards couldn’t be loaded." in dlg(pg).inner_text() and dlg(pg).locator('.owneropt').count() == 0, dlg(pg).inner_text())
    pg.evaluate('window.__rpcFailIf = null')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(600)
    check('OK checks again and shows your boards', [x.strip() for x in dlg(pg).locator('.owneropt').all_inner_texts()] == ['Sync briefs'] and not rpcs(pg, 'board_invite_people'))
    ctx.close()

    # 11. Japanese
    ctx, pg = open_page(b, mock(lang='ja'), f'#/contacts/list/{G1}', lang='ja')
    main = pg.locator('main').inner_text()
    check('Japanese wording', '持ち主：自分だけ' in main and 'リスト' in pg.locator('main a.backlink').inner_text(), main[:200])
    ctx.close()

    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
