# Ticket 06: a business's lists as a table (#/contacts/lists/of/<id>), and the new-list dialog. Your own lists are
# mylists_check.py's, since new-look 105 part 4.
#  - no lists: says the business has none yet, beside a New list button
#  - the table: that business's lists and no others, with Name, Owner ("Just me" or the business), People
#    and Last invited (ticket 09; its dates are checked in peoplefilters_check.py)
#  - + New list beside + Add someone; an app dialog, never a browser pop-up
#  - New list asks whose it is after naming, "Just me" first and chosen
#  - the new list shows in the table straight away
#  - nothing offers to change a list's owner
#  - Escape or Cancel while a list is saving does nothing: it's made, and the table shows it
#  - Last invited: a dash when never invited; blank when the database doesn't say yet (before its update is live)
# FS_TEST_PORT=<port> python3 tools/liststable_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy, re
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
BIZ = '00000000-0000-4000-8000-0000000000b1'
OF = '#/contacts/lists/of/' + BIZ
G1, G2, G3 = '00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c2', '00000000-0000-4000-8000-0000000000c3'
G4 = '00000000-0000-4000-8000-0000000000c4'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def mock(biz=True, lists=True, lang='en'):
    T = {'profiles': [dict(me, locale=lang)], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'business_lists': True}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'parent_id': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'team'}] if biz else [],
         'connections': [], 'events': [], 'event_organizers': [], 'rsvps': [], 'list_members': [],
         'lists': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars', 'count': 12},
                    {'id': G2, 'owner': 'u1', 'business_id': None, 'name': 'Anna and friends', 'count': 1}]
                   + ([{'id': G3, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs', 'count': 40}, {'id': G4, 'owner': None, 'business_id': BIZ, 'name': 'Door crew', 'count': 1}] if biz else []) if lists else []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [],
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
popups = []
def open_page(b, m, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
rowtext = lambda pg: [' '.join(x.split()) for x in pg.locator('.dt[data-table="lists"] [data-id]').all_inner_texts()]
dlg = lambda pg: pg.locator('dialog.newlist[open]')

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. A business with no lists yet
    ctx, pg = open_page(b, mock(lists=False), OF)
    main = pg.locator('main').inner_text()
    check('empty view says the business has no lists yet, with New list', 'Northside Records has no lists yet.' in main and pg.locator('main .listsempty button', has_text='New list').count() == 1, main[:300])
    check('no table while there are no lists', pg.locator('.dt[data-table="lists"]').count() == 0)
    check('a way to your own lists', pg.locator('main .listsof a[href="#/contacts/lists"]').inner_text() == 'See your lists')
    pg.locator('main .listsempty button').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(300)
    check('an empty name is caught in the dialog', dlg(pg).count() == 1 and 'Give the list a name' in dlg(pg).inner_text() and not rpcs(pg, 'list_save'))
    ctx.close()

    # 2. A team member of a business: the table, then a business list
    ctx, pg = open_page(b, mock(), OF)
    rows = rowtext(pg)
    check('that business\'s lists only, A to Z', [r.split(' ')[0] for r in rows] == ['Door', 'Northside'], rows)
    check('owner: the business', all('Northside Records' in r for r in rows), rows)
    check('how many people', '1' in rows[0] and '40' in rows[1], rows)
    if W > 700:
        heads = [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator('.dt-table thead th').all_text_contents()]
        check('columns: Name, Owner, People, Last invited', heads == ['Name', 'Owner', 'People', 'Last invited'], heads)
    else:
        check('phone: a person count on each row', '40 people' in rows[1] and '1 person' in rows[0], rows)
    acts = [' '.join(x.split()) for x in pg.locator('.pagehead .actions > *').all_inner_texts()]
    check('+ Add someone and + New list in the head', acts == ['Add someone', 'New list'], acts)
    pg.locator('.dt-search').fill('vips'); pg.wait_for_timeout(700)
    check('search finds a list by name', [r.split(' ')[0] for r in rowtext(pg)] == ['Northside'], rowtext(pg))
    pg.locator('.dt-search').fill(''); pg.wait_for_timeout(700)
    check('a list name opens the list', pg.locator(f'.dt[data-table="lists"] a[href="#/contacts/list/{G3}"]').count() == 1
          and pg.locator(f'.dt[data-table="lists"] a[href="#/contacts/list/{G4}"]').count() == 1)
    check('nothing offers to change an owner', pg.locator('main input[type=radio]').count() == 0 and pg.locator('main select').count() == pg.locator('main .dt-phonesort select').count())
    pg.locator('.pagehead button', has_text='New list').click(); pg.wait_for_timeout(300)
    check('step 1 is the name only', dlg(pg).locator('input[type=radio]:visible').count() == 0 and dlg(pg).locator('button', has_text='Next').count() == 1)
    dlg(pg).locator('input[type=text]').fill('Label friends')
    dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(300)
    radios = dlg(pg).locator('input[type=radio]')
    labels = [' '.join(x.split()) for x in dlg(pg).locator('label.owneropt').all_inner_texts()]
    check('then whose it is, Just me first', 'Whose list is it?' in dlg(pg).inner_text() and radios.count() == 2 and labels[0].startswith('Just me') and 'Northside Records' in labels[1], labels)
    check('Just me chosen at first', radios.nth(0).is_checked() and not radios.nth(1).is_checked())
    check('says the owner can\'t be changed later', "can't change" in dlg(pg).inner_text(), dlg(pg).inner_text())
    dlg(pg).locator('button', has_text='Back').click(); pg.wait_for_timeout(200)
    check('Back keeps the name', dlg(pg).locator('input[type=text]').input_value() == 'Label friends')
    dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(200)
    radios.nth(1).check()
    dlg(pg).locator('button', has_text='Make list').click(); pg.wait_for_timeout(900)
    check('saved for the business', rpcs(pg, 'list_save') == [{'p_id': None, 'p_name': 'Label friends', 'p_business': BIZ}], rpcs(pg, 'list_save'))
    rows = rowtext(pg)
    check('the new list shows with the business as owner', any(r.startswith('Label friends') and 'Northside Records' in r for r in rows), rows)
    check('fits the screen', nowide(pg))
    ctx.close()

    # 3. Cancel makes nothing; Escape too
    ctx, pg = open_page(b, mock(), OF)
    pg.locator('.pagehead button', has_text='New list').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Nope')
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel closes without saving', pg.locator('dialog.newlist').count() == 0 and not rpcs(pg, 'list_save'))
    check('after Cancel, focus is back on New list', pg.evaluate("document.activeElement && document.activeElement.classList.contains('ng-open') && !!document.activeElement.closest('.pagehead')"))
    pg.locator('.pagehead button', has_text='New list').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Nope')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape closes without saving', pg.locator('dialog.newlist').count() == 0 and not rpcs(pg, 'list_save'))
    check('after Escape, focus is back on New list', pg.evaluate("document.activeElement && document.activeElement.classList.contains('ng-open') && !!document.activeElement.closest('.pagehead')"), pg.evaluate('document.activeElement && document.activeElement.outerHTML.slice(0, 80)'))
    pg.locator('.pagehead button', has_text='New list').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Yes'); dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(200); dlg(pg).locator('input[type=radio]').nth(1).check()
    dlg(pg).locator('button', has_text='Make list').click(); pg.wait_for_timeout(900)
    check('after making one, focus is on New list', pg.evaluate("document.activeElement && document.activeElement.classList.contains('ng-open') && !!document.activeElement.closest('.pagehead')"))
    # Escape and Cancel while saving: ignored; the list is made and the table is drawn again with it
    pg.locator('.pagehead button', has_text='New list').click(); pg.wait_for_timeout(300)
    dlg(pg).locator('input[type=text]').fill('Slow ones'); dlg(pg).locator('button', has_text='Next').click(); pg.wait_for_timeout(200); dlg(pg).locator('input[type=radio]').nth(1).check()
    pg.evaluate('window.__rpcSlow = { list_save: 1500 }')
    dlg(pg).locator('button', has_text='Make list').click(); pg.wait_for_timeout(200)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100); pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(100)
    check('while saving, Escape and Cancel leave the dialog open', dlg(pg).count() == 1)
    pg.wait_for_timeout(2200)
    check('then it is made and shows in the table', pg.locator('dialog.newlist').count() == 0 and any(r.startswith('Slow ones') for r in rowtext(pg)), rowtext(pg))
    ctx.close()

    # 7. The lists fail to load: a line and Try again; never the empty state
    ctx, pg = open_page(b, mock(), OF, "window.__rpcFailIf = (n, a) => n === 'my_lists' && a.p_business === '%s';" % BIZ)
    main = pg.locator('main').inner_text()
    check('failure: says some couldn\'t be loaded, with Try again', "Some of your lists couldn't be loaded." in main and pg.locator('main .listsfailed button', has_text='Try again').count() == 1, main[:400])
    check('failure: never the empty state', pg.locator('main .listsempty').count() == 0 and 'no lists yet' not in main)
    pg.evaluate('window.__rpcFailIf = null'); pg.locator('main .listsfailed button', has_text='Try again').click(); pg.wait_for_timeout(900)
    check('Try again loads them all', len(rowtext(pg)) == 2 and pg.locator('main .listsfailed').count() == 0, rowtext(pg))
    ctx.close()
    # 8. The team lookup fails: a line and Try again, never the empty state; the
    #    dialog won't make a list it can't place
    ctx, pg = open_page(b, mock(), OF, 'window.__tableFail = { business_members: true };')
    pg.wait_for_timeout(1500)
    main = pg.locator('main').inner_text()
    check('team lookup failed: a line with Try again, not the empty state', "Some of your lists couldn't be loaded." in main and pg.locator('main .listsfailed button', has_text='Try again').count() == 1
          and pg.locator('main .listsempty').count() == 0, main[:400])
    pg.locator('.pagehead button', has_text='New list').click(); pg.wait_for_timeout(2900)
    check('team lookup failed: the dialog says so', "Couldn't check which businesses" in dlg(pg).inner_text(), dlg(pg).inner_text())
    dlg(pg).locator('input[type=text]').fill('Maybe a business list')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(2900)
    check('team lookup failed: nothing is saved', not rpcs(pg, 'list_save') and dlg(pg).count() == 1 and "Couldn't check which businesses" in dlg(pg).inner_text())
    pg.evaluate('window.__tableFail = {}')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(600)
    check('once it loads, step 2 asks whose it is', 'Whose list is it?' in dlg(pg).inner_text() and dlg(pg).locator('input[type=radio]:visible').count() == 2 and not rpcs(pg, 'list_save'))
    ctx.close()

    # 8b. Last invited: a dash when the database says never; nothing when it doesn't say (its update not live yet)
    m = mock()
    m['rpc']['my_lists'] = [{'id': G1, 'name': 'Showcase regulars', 'business_id': BIZ, 'count': 12}]
    ctx, pg = open_page(b, m, OF)
    if W > 700:
        cell = pg.locator('.dt-table tr[data-id] .dt-c-last').first.inner_text().strip()
        check('no last_invited field: the Last invited cell is blank, not a dash', cell == '', cell)
    check('no last_invited field: no "never" on the row', '—' not in ' '.join(rowtext(pg)), rowtext(pg))
    ctx.close()
    m['rpc']['my_lists'] = [{'id': G1, 'name': 'Showcase regulars', 'business_id': BIZ, 'count': 12, 'last_invited': None}]
    ctx, pg = open_page(b, m, OF)
    if W > 700:
        cell = pg.locator('.dt-table tr[data-id] .dt-c-last').first.inner_text().strip()
        check('never invited: a dash', cell == '—', cell)
    ctx.close()

    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
