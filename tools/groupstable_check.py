# Ticket 06: the Groups view as a table, and the new-group dialog.
#  - no groups: "You haven't made any groups yet" beside a New group button
#  - the table: every group you can use, personal and business, with Name, Owner ("Just me" or the business), People
#    and Last invited (ticket 09; its dates are checked in peoplefilters_check.py)
#  - + New group beside + Add someone (People and Groups); an app dialog, never a browser pop-up
#  - no business: name only, never asked whose it is; a business: asked after naming, "Just me" first and chosen
#  - the new group shows in the table and the Groups count goes up straight away; the count is a count query and the
#    bar still works if it fails
#  - nothing offers to change a group's owner
#  - Escape or Cancel while a group is saving does nothing: it's made, and the table shows it
#  - Last invited: a dash when never invited; blank when the database doesn't say yet (before its update is live)
# FS_TEST_PORT=<port> python3 tools/groupstable_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy, re
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
BIZ = '00000000-0000-4000-8000-0000000000b1'
G1, G2, G3 = '00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c2', '00000000-0000-4000-8000-0000000000c3'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def mock(biz=True, groups=True, lang='en'):
    T = {'profiles': [dict(me, locale=lang)], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'business_groups': True}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'parent_id': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'team'}] if biz else [],
         'connections': [], 'events': [], 'event_organizers': [], 'rsvps': [], 'group_members': [],
         'groups': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars', 'count': 12},
                    {'id': G2, 'owner': 'u1', 'business_id': None, 'name': 'Anna and friends', 'count': 1}]
                   + ([{'id': G3, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs', 'count': 40}] if biz else []) if groups else []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [],
                    'group_candidates': {'items': [], 'more': False, 'next_name': None, 'next_id': None, 'total': 0},
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
popups = []
def open_page(b, m, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
bar = lambda pg: ' '.join(pg.locator('main .seg.views .segbtn[data-view="groups"]').inner_text().split())
rowtext = lambda pg: [' '.join(x.split()) for x in pg.locator('.dt[data-table="groups"] [data-id]').all_inner_texts()]
dlg = lambda pg: pg.locator('dialog.newgroup[open]')

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. No groups and no business: the empty view, then a group made by name alone
    ctx, pg = open_page(b, mock(biz=False, groups=False), '#/contacts/groups')
    main = pg.locator('main').inner_text()
    check('empty view says you haven\'t made any groups yet', "You haven't made any groups yet" in main, main[:300])
    empty = pg.locator('main .groupsempty')
    check('a New group button beside it', empty.locator('button', has_text='New group').count() == 1)
    check('no table while there are no groups', pg.locator('.dt[data-table="groups"]').count() == 0)
    check('bar says Groups 0', bar(pg) == 'Groups 0', bar(pg))
    check('the old "Groups for" picker is gone from the view', 'Groups for' not in main and pg.locator('main select').count() == 0)
    empty.locator('button', has_text='New group').click(); pg.wait_for_timeout(300)
    check('an app dialog opens, asking for a name', dlg(pg).count() == 1 and dlg(pg).locator('input[type=text]').count() == 1)
    check('no question about whose it is', 'Whose' not in dlg(pg).inner_text() and dlg(pg).locator('input[type=radio]:visible').count() == 0, dlg(pg).inner_text())
    dlg(pg).locator('button', has_text='Make group').click(); pg.wait_for_timeout(300)
    check('an empty name is caught in the dialog', dlg(pg).count() == 1 and 'Give the group a name' in dlg(pg).inner_text() and not rpcs(pg, 'group_save'))
    dlg(pg).locator('input[type=text]').fill('Book club')
    dlg(pg).locator('button', has_text='Make group').click(); pg.wait_for_timeout(900)
    check('saved as a personal group', rpcs(pg, 'group_save') == [{'p_id': None, 'p_name': 'Book club', 'p_business': None}], rpcs(pg, 'group_save'))
    check('dialog closed', pg.locator('dialog.newgroup').count() == 0)
    check('the new group is in the table, owned by Just me', any(r.startswith('Book club') and 'Just me' in r for r in rowtext(pg)), rowtext(pg))
    check('bar says Groups 1', bar(pg) == 'Groups 1', bar(pg))
    check('fits the screen', nowide(pg))
    ctx.close()

    # 2. A team member of a business: the table, then a business group
    ctx, pg = open_page(b, mock(), '#/contacts/groups')
    rows = rowtext(pg)
    check('every group you can use, A to Z', [r.split(' ')[0] for r in rows] == ['Anna', 'Northside', 'Showcase'], rows)
    check('owners: Just me and the business', 'Just me' in rows[0] and 'Northside Records' in rows[1] and 'Just me' in rows[2], rows)
    check('how many people', '1' in rows[0] and '40' in rows[1] and '12' in rows[2], rows)
    if W > 700:
        heads = [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator('.dt-table thead th').all_text_contents()]
        check('columns: Name, Owner, People, Last invited', heads == ['Name', 'Owner', 'People', 'Last invited'], heads)
    else:
        check('phone: a person count on each row', '12 people' in rows[2] and '1 person' in rows[0], rows)
    check('bar says Groups 3', bar(pg) == 'Groups 3', bar(pg))
    acts = [' '.join(x.split()) for x in pg.locator('.pagehead .actions > *').all_inner_texts()]
    check('+ Add someone and + New group in the head', acts == ['Add someone', 'New group'], acts)
    pg.locator('.dt-search').fill('north'); pg.wait_for_timeout(700)
    check('search finds a group by name', [r.split(' ')[0] for r in rowtext(pg)] == ['Northside'], rowtext(pg))
    pg.locator('.dt-search').fill(''); pg.wait_for_timeout(700)
    check('a group name opens the group', pg.locator(f'.dt[data-table="groups"] a[href="#/contacts/group/{G3}"]').count() == 1
          and pg.locator(f'.dt[data-table="groups"] a[href="#/contacts/group/{G1}"]').count() == 1)
    check('nothing offers to change an owner', pg.locator('main input[type=radio]').count() == 0 and pg.locator('main select').count() == pg.locator('main .dt-phonesort select').count())
    pg.locator('.pagehead button', has_text='New group').click(); pg.wait_for_timeout(300)
    check('step 1 is the name only', dlg(pg).locator('input[type=radio]:visible').count() == 0 and dlg(pg).locator('button', has_text='Next').count() == 1)
    dlg(pg).locator('input[type=text]').fill('Label friends')
    dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(300)
    radios = dlg(pg).locator('input[type=radio]')
    labels = [' '.join(x.split()) for x in dlg(pg).locator('label.owneropt').all_inner_texts()]
    check('then whose it is, Just me first', 'Whose group is it?' in dlg(pg).inner_text() and radios.count() == 2 and labels[0].startswith('Just me') and 'Northside Records' in labels[1], labels)
    check('Just me chosen at first', radios.nth(0).is_checked() and not radios.nth(1).is_checked())
    check('says the owner can\'t be changed later', "can't change" in dlg(pg).inner_text(), dlg(pg).inner_text())
    dlg(pg).locator('button', has_text='Back').click(); pg.wait_for_timeout(200)
    check('Back keeps the name', dlg(pg).locator('input[type=text]').input_value() == 'Label friends')
    dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(200)
    radios.nth(1).check()
    dlg(pg).locator('button', has_text='Make group').click(); pg.wait_for_timeout(900)
    check('saved for the business', rpcs(pg, 'group_save') == [{'p_id': None, 'p_name': 'Label friends', 'p_business': BIZ}], rpcs(pg, 'group_save'))
    rows = rowtext(pg)
    check('the new group shows with the business as owner', any(r.startswith('Label friends') and 'Northside Records' in r for r in rows), rows)
    check('bar says Groups 4', bar(pg) == 'Groups 4', bar(pg))
    check('fits the screen', nowide(pg))
    ctx.close()

    # 3. Cancel makes nothing; Escape too
    ctx, pg = open_page(b, mock(), '#/contacts/groups')
    pg.locator('.pagehead button', has_text='New group').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Nope')
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel closes without saving', pg.locator('dialog.newgroup').count() == 0 and not rpcs(pg, 'group_save'))
    check('after Cancel, focus is back on New group', pg.evaluate("document.activeElement && document.activeElement.classList.contains('ng-open') && !!document.activeElement.closest('.pagehead')"))
    pg.locator('.pagehead button', has_text='New group').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Nope')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape closes without saving', pg.locator('dialog.newgroup').count() == 0 and not rpcs(pg, 'group_save'))
    check('after Escape, focus is back on New group', pg.evaluate("document.activeElement && document.activeElement.classList.contains('ng-open') && !!document.activeElement.closest('.pagehead')"), pg.evaluate('document.activeElement && document.activeElement.outerHTML.slice(0, 80)'))
    pg.locator('.pagehead button', has_text='New group').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Yes'); dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(200)
    dlg(pg).locator('button', has_text='Make group').click(); pg.wait_for_timeout(900)
    check('after making one, focus is on New group', pg.evaluate("document.activeElement && document.activeElement.classList.contains('ng-open') && !!document.activeElement.closest('.pagehead')"))
    # Escape and Cancel while saving: ignored; the group is made and the table is drawn again with it
    pg.locator('.pagehead button', has_text='New group').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Slow ones'); dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(200)
    pg.evaluate('window.__rpcSlow = { group_save: 1500 }')
    dlg(pg).locator('button', has_text='Make group').click(); pg.wait_for_timeout(200)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100); pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(100)
    check('while saving, Escape and Cancel leave the dialog open', dlg(pg).count() == 1)
    pg.wait_for_timeout(2200)
    check('then it is made and shows in the table', pg.locator('dialog.newgroup').count() == 0 and any(r.startswith('Slow ones') for r in rowtext(pg)), rowtext(pg))
    ctx.close()

    # 4. From People: + New group beside + Add someone, and the count goes up without leaving
    ctx, pg = open_page(b, mock(biz=False), '#/contacts')
    acts = [' '.join(x.split()) for x in pg.locator('.pagehead .actions > *').all_inner_texts()]
    check('People: + Add someone and + New group', acts == ['Add someone', 'New group'], acts)
    check('People: bar says Groups 2', bar(pg) == 'Groups 2', bar(pg))
    pg.locator('.pagehead button', has_text='New group').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Radio people'); dlg(pg).locator('input[type=text]').press('Enter'); pg.wait_for_timeout(900)
    check('Enter makes it (no business, so no second step)', rpcs(pg, 'group_save') == [{'p_id': None, 'p_name': 'Radio people', 'p_business': None}], rpcs(pg, 'group_save'))
    check('still on People, bar says Groups 3', pg.evaluate('location.hash') == '#/contacts' and bar(pg) == 'Groups 3', [pg.evaluate('location.hash'), bar(pg)])
    ctx.close()

    # 5. The count is a count query; if it fails the bar still works
    ctx, pg = open_page(b, mock(), '#/contacts', 'window.__countFail = true;')
    check('count failed: bar still shows Groups, with no number', bar(pg) == 'Groups', bar(pg))
    pg.click('main .seg.views .segbtn[data-view="groups"]'); pg.wait_for_timeout(900)
    check('count failed: Groups still opens the table', pg.evaluate('location.hash') == '#/contacts/groups' and len(rowtext(pg)) == 3, rowtext(pg))
    ctx.close()

    # 6. The old group screen's address for a group lands on that group's page (ticket 07)
    ctx, pg = open_page(b, mock(), f'#/contacts/groups/me/{G1}')
    check('an old group address opens that group\'s page', pg.evaluate('location.hash') == f'#/contacts/group/{G1}' and pg.locator('main h1').inner_text() == 'Showcase regulars')
    ctx.close()

    # 7. One owner's groups fail to load: the others still show, with a line and Try again; never the empty state
    ctx, pg = open_page(b, mock(), '#/contacts/groups', "window.__rpcFailIf = (n, a) => n === 'my_groups' && a.p_business === '%s';" % BIZ)
    main = pg.locator('main').inner_text()
    check('partial failure: your own groups still show', [r.split(' ')[0] for r in rowtext(pg)] == ['Anna', 'Showcase'], rowtext(pg))
    check('partial failure: says some couldn\'t be loaded, with Try again', "Some of your groups couldn't be loaded." in main and pg.locator('main .groupsfailed button', has_text='Try again').count() == 1, main[:400])
    check('partial failure: never the empty state', pg.locator('main .groupsempty').count() == 0 and "haven't made" not in main)
    pg.evaluate('window.__rpcFailIf = null'); pg.locator('main .groupsfailed button', has_text='Try again').click(); pg.wait_for_timeout(900)
    check('Try again loads them all', len(rowtext(pg)) == 3 and pg.locator('main .groupsfailed').count() == 0, rowtext(pg))
    ctx.close()
    # every group load fails, for someone with no business: an error, not the empty state
    ctx, pg = open_page(b, mock(biz=False), '#/contacts/groups', "window.__rpcFailIf = n => n === 'my_groups';")
    main = pg.locator('main').inner_text()
    check('all failed: says they couldn\'t be loaded, not the empty state', "Your groups couldn't be loaded." in main and pg.locator('main .groupsempty').count() == 0, main[:400])
    ctx.close()

    # 8. The team lookup fails: your own groups still show, with a line and Try again, never the empty state; the
    #    dialog won't make a group it can't place
    ctx, pg = open_page(b, mock(), '#/contacts/groups', 'window.__tableFail = { business_members: true };')
    pg.wait_for_timeout(1500)
    main = pg.locator('main').inner_text()
    check('team lookup failed: your own groups, a line with Try again, not the empty state', "Some of your groups couldn't be loaded." in main and pg.locator('main .groupsfailed button', has_text='Try again').count() == 1
          and pg.locator('main .groupsempty').count() == 0 and [r.split(' ')[0] for r in rowtext(pg)] == ['Anna', 'Showcase'], main[:400])
    pg.locator('.pagehead button', has_text='New group').click(); pg.wait_for_timeout(2900)
    check('team lookup failed: the dialog says so', "Couldn't check which businesses" in dlg(pg).inner_text(), dlg(pg).inner_text())
    dlg(pg).locator('input[type=text]').fill('Maybe a business group')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(2900)
    check('team lookup failed: nothing is saved', not rpcs(pg, 'group_save') and dlg(pg).count() == 1 and "Couldn't check which businesses" in dlg(pg).inner_text())
    pg.evaluate('window.__tableFail = {}')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(600)
    check('once it loads, step 2 asks whose it is', 'Whose group is it?' in dlg(pg).inner_text() and dlg(pg).locator('input[type=radio]:visible').count() == 2 and not rpcs(pg, 'group_save'))
    ctx.close()

    # 8b. Last invited: a dash when the database says never; nothing when it doesn't say (its update not live yet)
    m = mock(biz=False)
    m['rpc']['my_groups'] = [{'id': G1, 'name': 'Showcase regulars', 'business_id': None, 'count': 12}]
    ctx, pg = open_page(b, m, '#/contacts/groups')
    if W > 700:
        cell = pg.locator('.dt-table tr[data-id] .dt-c-last').first.inner_text().strip()
        check('no last_invited field: the Last invited cell is blank, not a dash', cell == '', cell)
    check('no last_invited field: no "never" on the row', '—' not in ' '.join(rowtext(pg)), rowtext(pg))
    ctx.close()
    m['rpc']['my_groups'] = [{'id': G1, 'name': 'Showcase regulars', 'business_id': None, 'count': 12, 'last_invited': None}]
    ctx, pg = open_page(b, m, '#/contacts/groups')
    if W > 700:
        cell = pg.locator('.dt-table tr[data-id] .dt-c-last').first.inner_text().strip()
        check('never invited: a dash', cell == '—', cell)
    ctx.close()

    # 9. The old #/groups link lands on the table
    ctx, pg = open_page(b, mock(), '#/groups')
    check('#/groups lands on the Groups table', pg.evaluate('location.hash') == '#/contacts/groups' and len(rowtext(pg)) == 3, [pg.evaluate('location.hash'), rowtext(pg)])
    ctx.close()

    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
