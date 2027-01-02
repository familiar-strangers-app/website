# New-look 105 part 4: your own lists (docs/app/mylists.js). The Lists tab of Contacts, and a list's own page.
#  - the tab shows your lists and never a business's; how many people, and on a computer when each last changed
#  - New list makes yours, with no question about whose; an empty tab says so with one button
#  - a list's page as drawn: two buttons, the count line, search, columns, "Showing 50 of 61.", Show more
#  - taking people out: ticks stay while you search, and it doesn't ask again; a failed save keeps the ticks
#  - deleting asks first, in the app's own pop-up; the button that opens it is plain
#  - inviting to an event or a board: everyone it can reach starts ticked, and the whole list goes as the list
#  - a read that fails never looks like no lists or an empty list; a save with no answer is looked up
# FS_TEST_PORT=<port> python3 tools/mylists_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
ID = lambda s: '00000000-0000-4000-8000-0000000000' + s
BIZ, G1, G2, G3, G4, EV, BOARD, O1, O2 = (ID(x) for x in ('b1', 'c1', 'c2', 'c3', 'c4', 'e1', 'd1', 'f1', 'f2'))
LISTS, ONE = '#/contacts/lists', '#/contacts/list/' + G1
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def person(i, first, last, roles, city, company=None):
    return {'id': i, 'handle': first.lower() + i, 'first_name': first, 'last_name': last, 'roles': roles, 'city': city, 'company': company, 'avatar_path': None, 'deleting_at': None}
def mock(lists=True, extra=0, invites=True, lang='en'):
    on = lambda i, off=None, at='2026-12-14T02:00:00+00:00': {'list_id': G1, 'profile_id': i, 'offline_id': off, 'added_at': at}
    more = [person(f'q{i:02d}', 'Zed', f'Number{i:02d}', 'Fan', 'Auckland') for i in range(extra)]
    T = {'profiles': [dict(me, locale=lang), person('p1', 'Jo', 'Marsh', 'Music supervisor', 'Auckland', 'Loop Sync'), person('p2', 'Sam', 'Kim', 'Sync agent', 'Wellington')] + more,
         'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'business_lists': True}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'parent_id': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'admin'}],
         'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': 'p1', 'status': 'accepted'}], 'saved_contacts': [],
         'offline_contacts': [{'id': O1, 'owner': 'u1', 'name': 'Olga Ruiz', 'roles': 'Host', 'company': 'Bar Uno', 'email': 'olga@example.com'},
                              {'id': O2, 'owner': 'u1', 'name': 'Pia Lund', 'roles': None, 'company': None, 'email': None}],
         'events': [{'id': EV, 'host_id': 'u1', 'business_id': None, 'title': 'Sync night', 'translations': None, 'starts_at': '2099-01-20T08:00:00+00:00', 'ends_at': None,
                     'timezone': 'Pacific/Auckland', 'city': 'Auckland', 'cancelled': False, 'look': None}] if invites else [],
         'event_organizers': [], 'rsvps': [], 'contact_tags': [], 'list_optouts': [],
         'lists': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars', 'updated_at': '2026-11-02T02:00:00+00:00'},
                   {'id': G2, 'owner': 'u1', 'business_id': None, 'name': 'Anna and friends', 'updated_at': '2026-12-02T02:00:00+00:00'},
                   {'id': G3, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs', 'updated_at': '2026-12-02T02:00:00+00:00'}] if lists else [],
         'list_members': [on('p1'), on('p2', at='2026-12-01T02:00:00+00:00'), on(None, O1), on(None, O2)] + [on(x['id']) for x in more] if lists else []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'invite_to_event': 3, 'board_invite': 1,
                    'my_boards': {'mine': [{'id': BOARD, 'name': 'Sync briefs', 'role': 'moderator'}] if invites else []},
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
QUICK = 'window.__dbTiming = { tries: 2, limitMs: 600, pauseMs: 10 };'
def open_page(b, m, hsh, init='', lang='en'):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale=lang)
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + QUICK + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
flat = lambda s: ' '.join(s.split())
main = lambda pg: flat(pg.locator('main').inner_text())
lists = lambda pg: [flat(x) for x in pg.locator('.listrows tbody tr').all_inner_texts()]
names = lambda pg: pg.locator('.dt[data-table="list"] .l-person').all_text_contents()
dlg = lambda pg: pg.locator('dialog.appdialog[open]')
flash = lambda pg: (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
on = lambda pg, sel: pg.evaluate('s => !!document.activeElement && document.activeElement.matches(s)', sel)
def press(pg, sel, wait=400): pg.locator(sel).click(); pg.wait_for_timeout(wait)
# Design, 2 Jan (search and browse, part 4): every small button can be pressed in 44 by 44. What a press lands on is asked at the
# edges of that square around each button's middle; what's drawn smaller is named in the answer.
def small(pg, within='main'):
    return pg.evaluate('''within => { const bad = [];
      for (const b of document.querySelectorAll(within + ' :is(button,a.btn,a.backlink,summary)')) {
        if (!b.checkVisibility({ visibilityProperty: true }) || b.disabled || (within === 'main' && b.closest('.menu-pop,.dt-menu'))) continue;
        b.scrollIntoView({ block: 'center' }); const r = b.getBoundingClientRect(), x = r.x + r.width / 2, y = r.y + r.height / 2;
        const up = b.matches('.dt-colsbtn') ? 8 : b.matches('.dt-sort') ? -6 : 0;   // its room is above it, or under it
        for (const [dx, dy] of [[0, -21], [0, 21], [-21, 0], [21, 0]]) { const at = document.elementFromPoint(x + dx, y + dy - (dy ? up : 0));
          if (!at || at.closest('button,a,summary') !== b) bad.push([b.textContent.trim() || b.getAttribute('aria-label'), dx, dy]); }
      } return bad; }''', within)
high = lambda pg, sel: round(pg.locator(sel).bounding_box()['height'])
def find(pg, words): pg.locator('.dt-search').fill(words); pg.wait_for_timeout(600)
def tick(pg, i): pg.locator(f'.dt [data-id="{i}"] .dt-tick').check(); pg.wait_for_timeout(50)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # ---------- the Lists tab ----------
    ctx, pg = open_page(b, mock(), LISTS)
    rows = lists(pg)
    check('your own lists, A to Z, and never a business\'s', [r.split(' ')[0] for r in rows] == ['Anna', 'Showcase'], rows)
    check('every button on the tab can be pressed in 44 by 44', not small(pg), small(pg))
    check('says who sees them', 'Only you see your lists.' in main(pg))
    check('no search, no columns and no owner', pg.locator('main input').count() == 0 and 'Columns' not in main(pg) and 'Just me' not in main(pg))
    check('New list is the one button in the head', [flat(x) for x in pg.locator('.pagehead .actions > *').all_inner_texts()] == ['New list'])
    if PHONE:
        check('a phone says how many people, and no date', '4 people' in rows[1] and '0 people' in rows[0] and 'Dec' not in ' '.join(rows), rows)
    else:
        check('headings as drawn', [x.strip() for x in pg.locator('.listrows th').all_text_contents()] == ['Name', 'People', 'Last changed', 'Actions'])
        check('last changed: the name, or the newest person put on it', '2 Dec' in rows[0] and '14 Dec' in rows[1], rows)
    check('fits the screen', nowide(pg))
    press(pg, f'.listrows tr[data-id="{G1}"] summary')
    check('the … opens Rename and Delete', [flat(x) for x in pg.locator('.listrows details[open] .menu-pop [role=menuitem]').all_inner_texts()] == ['Rename', 'Delete this list…'])
    pop = pg.locator('.listrows details[open] .menu-pop'); at = pop.bounding_box()
    check('each with its icon; a sheet on a phone, a dropdown on a computer', pop.locator('[role=menuitem] svg').count() == 2
          and ((at['x'], at['width'], round(at['y'] + at['height'])) == (0, W, 900) and pop.locator('h2').inner_text() == 'Showcase regulars' if PHONE else at['width'] <= 240 and not pop.locator('h2').is_visible()), at)
    check('the sheet\'s buttons are big enough', not small(pg, '.listrows details[open] .menu-pop'), small(pg, '.listrows details[open] .menu-pop'))
    press(pg, '.listrows details[open] .menu-pop [role=menuitem] >> nth=0')
    said = flat(dlg(pg).locator('form').evaluate("f => [f.querySelector('h2').textContent, f.querySelector('.f > span').textContent, f.querySelector('.f .hint:not([hidden])').textContent, ...[...f.querySelectorAll('.btns button')].map(x => x.textContent)].join(' | ')"))
    check('the Rename box, as drawn', said == 'Rename the list | Name | Only you see the name. | Cancel | Save' and not small(pg, 'dialog[open]'), [said, small(pg, 'dialog[open]')])
    dlg(pg).locator('input').fill('Crew'); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(700)
    check('renamed in the list, and the focus is on its …', any(r.startswith('Crew') for r in lists(pg)) and on(pg, f'tr[data-id="{G1}"] summary'), lists(pg))
    press(pg, f'.listrows tr[data-id="{G1}"] summary'); press(pg, '.listrows details[open] .menu-pop [role=menuitem] >> nth=1')
    check('Delete asks first', flat(dlg(pg).inner_text()) == 'Delete Crew? Nobody leaves your contacts. Only the list goes. Delete the list Keep it', dlg(pg).inner_text())
    dlg(pg).locator('button', has_text='Delete the list').click(); pg.wait_for_timeout(700)
    check('it goes, and the focus is on New list', len(lists(pg)) == 1 and rpcs(pg, 'list_drop') == [{'p_id': G1}] and on(pg, '.ng-open'), lists(pg))
    press(pg, '.ng-open')
    said = flat(dlg(pg).locator('form').evaluate("f => [f.querySelector('h2').textContent, f.querySelector('.f > span').textContent, f.querySelector('.f .hint:not([hidden])').textContent, ...[...f.querySelectorAll('.btns button')].map(x => x.textContent)].join(' | ')"))
    check('the New list box, as drawn', said == 'New list | Name | Only you see the name. | Cancel | Make list', said)
    check('New list asks for a name and nothing about whose it is', dlg(pg).locator('input').count() == 1 and dlg(pg).locator('input[type=radio]').count() == 0)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(200)
    check('an empty name is caught', 'Give the list a name' in dlg(pg).inner_text() and not rpcs(pg, 'list_save')[1:])
    dlg(pg).locator('input').fill('Book club'); dlg(pg).locator('input').press('Enter'); pg.wait_for_timeout(700)
    check('made as yours, though you run a business', rpcs(pg, 'list_save')[-1] == {'p_id': None, 'p_name': 'Book club', 'p_business': None} and any(r.startswith('Book club') for r in lists(pg)), rpcs(pg, 'list_save'))
    ctx.close()

    ctx, pg = open_page(b, mock(lists=False), LISTS)
    check('none made: the drawn words, and one button', 'No lists yet. A list keeps people in your contacts organised. Make a list' in main(pg) and pg.locator('main .ng-open').count() == 1 and pg.locator('.pagehead button').count() == 0, main(pg))
    # the save lands but no answer comes: the list is found, and not made twice
    pg.evaluate("window.__rpcSlow = { list_save: 1500 }")
    press(pg, '.ng-open'); dlg(pg).locator('input').fill('Slow one'); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(3500)
    if dlg(pg).count(): dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1500)
    check('no answer to New list: it is never made twice', len(rpcs(pg, 'list_save')) == 1 and len(lists(pg)) == 1, [rpcs(pg, 'list_save'), lists(pg)])
    ctx.close()
    ctx, pg = open_page(b, mock(), LISTS, "window.__rpcFailIf = n => n === 'my_lists';")
    check('lists that can\'t be read: says so, never "No lists yet"', 'Couldn’t load this' in main(pg) and 'No lists yet' not in main(pg), main(pg))
    check('Try again can be pressed in 44 by 44', not small(pg), small(pg))
    pg.evaluate('window.__rpcFailIf = null'); press(pg, 'main [role=alert] button', 900)
    check('Try again reads them', len(lists(pg)) == 2)
    ctx.close()
    ctx, pg = open_page(b, mock(), LISTS, 'window.__tableFail = { list_members: true };')
    check('no dates to be had: the lists still show, and no date is made up', len(lists(pg)) == 2 and pg.locator('.l-changed').all_text_contents() == ['', ''], pg.locator('.l-changed').all_text_contents())
    ctx.close()
    for old in ('#/groups', '#/contacts/lists/of', '#/contacts/groups/me'):
        ctx, pg = open_page(b, mock(), old)
        check(f'{old} lands on the Lists tab', pg.evaluate('location.hash') == LISTS and len(lists(pg)) == 2, pg.evaluate('location.hash'))
        ctx.close()

    # ---------- one list ----------
    ctx, pg = open_page(b, mock(), ONE)
    check('the head: its name, Add people and Rename', pg.locator('main h1').inner_text() == 'Showcase regulars' and [flat(x) for x in pg.locator('.pagehead .actions > *').all_inner_texts()] == ['Add people', 'Rename'])
    check('the count line', pg.locator('.listcount').inner_text() == '4 people · only you see this list')
    pg.wait_for_selector('.g-event'); check('every button on a list\'s page can be pressed in 44 by 44', not small(pg), small(pg))
    check('the search is 16px on a phone, 14 on a computer', pg.locator('.dt-search').evaluate('e => getComputedStyle(e).fontSize') == ('16px' if PHONE else '14px'))
    check('a way back to Lists, and Contacts is lit', pg.locator(f'main a.backlink[href="{LISTS}"]').count() == 1 and pg.locator('.side-nav .nav-item.on[href="#/contacts"]').count() == 1)
    check('everyone on it, A to Z', names(pg) == ['Jo Marsh', 'Olga Ruiz', 'Pia Lund', 'Sam Kim'], names(pg))
    row = [flat(x) for x in pg.locator('.dt [data-id]').all_inner_texts()]
    if PHONE:
        check('a phone\'s row says what there is, in words', row[0] == 'Jo Marsh Role Music supervisor · Business Loop Sync · City Auckland · On the app Yes' and row[2] == 'Pia Lund On the app No', row)
        check('no Sort by on a phone', pg.locator('.dt-phonesort').count() == 0)
    else:
        check('the columns', [x.replace('↕', '').replace('↑', '').strip() for x in pg.locator('.dt-table th').all_text_contents()] == ['Name', 'Role', 'Business', 'City', 'On the app'])
        check('a row, with a dash for what there isn\'t', row[2] == 'Pia Lund – – – No' and row[0].endswith('Loop Sync Auckland Yes'), row)
        press(pg, '.dt-colsbtn'); pg.locator('.dt-colitem[data-col="city"] .switchrow').click(); pg.wait_for_timeout(200)
        gone = pg.locator('th.dt-c-city').count(); pg.locator('.dt-reset').click(); pg.wait_for_timeout(200)
        check('Columns hides one, and Reset brings it back', gone == 0 and pg.locator('th.dt-c-city').count() == 1 and 'Name always stays' in pg.locator('.dt-colsdrop').text_content())
        check('Reset can be pressed in 44 by 44', not small(pg, '.dt-colsend'), small(pg, '.dt-colsend'))
        pg.keyboard.press('Escape')
    check('each opens their page', pg.locator('.dt a[href="#/m/jop1"]').count() == 1 and pg.locator(f'.dt a[href="#/person/{O1}"]').count() == 1)
    check('no tick boxes until you ask', pg.locator('.dt-tick').count() == 0)
    check('an email address is never shown', '@example.com' not in main(pg))
    check('everyone shows: no "Showing" line', 'Showing' not in main(pg))
    find(pg, 'sync')
    check('searching says how many of them', names(pg) == ['Jo Marsh', 'Sam Kim'] and 'Showing 2 of 4.' in main(pg), main(pg))
    find(pg, 'zzz')
    check('nobody found says so', 'Nobody on this list matches.' in main(pg) and 'Nobody on this list yet' not in main(pg))
    check('Clear is 44 high', high(pg, '.listnone .btn') == 44, high(pg, '.listnone .btn'))
    press(pg, '.listnone .btn', 500)
    check('Clear brings them back', len(names(pg)) == 4)
    check('the button that opens the delete question is plain', not pg.locator('.g-delete.danger').count())
    check('fits the screen', nowide(pg))
    # taking people out
    press(pg, '.g-out')
    check('nobody ticked: the button waits', pg.locator('.g-go').is_disabled() and 'They stay in your contacts, and they’re not told.' in main(pg))
    tick(pg, 'p1'); check('the buttons while picking can be pressed in 44 by 44', not small(pg), small(pg)); find(pg, 'pia'); tick(pg, O2); find(pg, '')
    check('ticks stay while you search', pg.locator('.g-go').inner_text() == 'Take 2 people out' and pg.locator('[data-id="p1"] .dt-tick').is_checked() and pg.locator(f'[data-id="{O2}"] .dt-tick').is_checked(), pg.locator('.g-go').inner_text())
    check('fits the screen with ticks', nowide(pg))
    press(pg, '.g-cancel')
    check('Cancel takes nobody out, and the focus is back', not rpcs(pg, 'list_remove') and pg.locator('.dt-tick').count() == 0 and on(pg, '.g-out'))
    press(pg, '.g-out'); tick(pg, 'p1'); tick(pg, O2)
    pg.evaluate("window.__rpcFailIf = n => n === 'list_remove'"); press(pg, '.g-go', 1200)
    check('not saved: says so, and the ticks stay', 'That didn’t save.' in main(pg) and pg.locator('.g-go').inner_text() == 'Take 2 people out' and len(names(pg)) == 4, main(pg)[-300:])
    pg.evaluate('window.__rpcFailIf = null'); press(pg, '.g-go', 800)
    check('they go without being asked about again', dlg(pg).count() == 0 and sorted(rpcs(pg, 'list_remove')[-1]['p_ids']) == sorted(['p1', O2]) and names(pg) == ['Olga Ruiz', 'Sam Kim'], names(pg))
    check('the count follows, it says so, and the focus is back', pg.locator('.listcount').inner_text().startswith('2 people') and flash(pg) == 'Took 2 people out.' and on(pg, '.g-out'), flash(pg))
    press(pg, '.g-out'); tick(pg, 'p2'); tick(pg, O1); press(pg, '.g-go', 800)
    check('the last ones out: an empty list, with Add people', 'Nobody on this list yet.' in main(pg) and pg.locator('.g-add:visible').count() == 1 and pg.locator('.g-out').count() == 0 and pg.locator('.g-delete').count() == 1, main(pg))
    press(pg, '.g-add:visible', 700)
    check('Add people goes to People, and says how', pg.evaluate('location.hash') == '#/contacts' and 'Add to a list' in flash(pg), flash(pg))
    ctx.close()

    # rename and delete
    ctx, pg = open_page(b, mock(), ONE)
    press(pg, '.g-rename'); dlg(pg).locator('input').fill('Showcase crew'); pg.evaluate("window.__rpcFailIf = n => n === 'list_save'")
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('a name that didn\'t save says so and stays', 'That didn’t save.' in dlg(pg).inner_text() and dlg(pg).locator('input').input_value() == 'Showcase crew', dlg(pg).inner_text())
    pg.evaluate('window.__rpcFailIf = null'); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(600)
    check('then it does', pg.locator('main h1').inner_text() == 'Showcase crew' and rpcs(pg, 'list_save')[-1] == {'p_id': G1, 'p_name': 'Showcase crew', 'p_business': None})
    press(pg, '.g-delete'); check('the delete question\'s buttons too', not small(pg, 'dialog[open]'), small(pg, 'dialog[open]')); dlg(pg).locator('button', has_text='Keep it').click(); pg.wait_for_timeout(300)
    check('Keep it keeps it', not rpcs(pg, 'list_drop') and on(pg, '.g-delete'))
    press(pg, '.g-delete'); dlg(pg).locator('button', has_text='Delete the list').click(); pg.wait_for_timeout(1000)
    check('deleted, and back on Lists', pg.evaluate('location.hash') == LISTS and len(lists(pg)) == 1, lists(pg))
    ctx.close()

    # inviting
    ctx, pg = open_page(b, mock(), ONE)
    press(pg, '.g-event')
    check('an event: everyone it can reach is ticked, and who it can\'t says why', pg.locator('.g-go').inner_text() == 'Invite 3 people' and pg.locator(f'[data-id="{O2}"] input').count() == 0 and 'invites can’t reach them' in pg.locator(f'[data-id="{O2}"]').inner_text())
    press(pg, '.g-go'); title = dlg(pg).locator('h2').text_content(); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('the whole list goes as the list, so the invite records it', title == 'Invite Showcase regulars' and inv[0]['p_list'] == G1 and inv[0]['p_ids'] is None, [title, inv])
    press(pg, '.g-event'); pg.locator('[data-id="p1"] .dt-tick').uncheck(); press(pg, '.g-go'); pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('closing the pop-up keeps the ticks', pg.locator('.g-go').inner_text() == 'Invite 2 people')
    press(pg, '.g-go'); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'invite_people_to_event')
    check('some of them go by id', inv[1]['p_list'] is None and sorted(inv[1]['p_ids']) == sorted(['p2', O1]), inv)
    press(pg, '.g-board'); n = pg.locator('.g-go').inner_text(); press(pg, '.g-go'); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    check('a board: members only, as the list', n == 'Invite 2 people' and rpcs(pg, 'board_invite_people')[0]['p_list'] == G1, [n, rpcs(pg, 'board_invite_people')])
    ctx.close()
    ctx, pg = open_page(b, mock(invites=False), ONE)
    check('nothing to invite to: no invite buttons', pg.locator('.g-out').count() == 1 and pg.locator('.g-event,.g-board').count() == 0)
    ctx.close()
    ctx, pg = open_page(b, mock(), ONE, "window.__tableFail = { event_organizers: true };")
    press(pg, '.g-event'); press(pg, '.g-go')
    check('events that couldn\'t be checked: still offered, and the pop-up says so', "Couldn't check your events" in dlg(pg).inner_text(), dlg(pg).inner_text())
    ctx.close()

    # a long list
    ctx, pg = open_page(b, mock(extra=57), ONE)
    check('Show more is 44 high, as wide as its words', high(pg, '.dt-more button') == 44 and pg.locator('.dt-more button').bounding_box()['width'] < 120, pg.locator('.dt-more button').bounding_box())
    check('fifty at a time', len(names(pg)) == 50 and 'Showing 50 of 61.' in main(pg))
    press(pg, '.g-board'); n = pg.locator('.g-go').inner_text(); press(pg, '.dt-more button')
    check('the ones not shown yet are ticked too, and Show more shows them', n == 'Invite 59 people' and len(names(pg)) == 61 and pg.locator('.dt-tick:not(.dt-all):checked').count() == 59, n)
    ctx.close()

    # reads that fail, at each step
    for what, init in (('who is on it', 'window.__tableFail = { list_members: true };'), ('a name', "window.__rpcFailIf = n => n === 'member_names';")):
        m = mock()
        if what == 'a name': m['tables']['profiles'] = [x for x in m['tables']['profiles'] if x['id'] != 'p2']
        ctx, pg = open_page(b, m, ONE, init); pg.wait_for_timeout(1500)
        check(f'{what} can\'t be read: says so, never a shorter or an empty list', 'Couldn’t load this' in main(pg) and not names(pg) and 'Nobody' not in main(pg) and 'people ·' not in main(pg), main(pg))
        pg.evaluate('window.__tableFail = {}; window.__rpcFailIf = null'); press(pg, 'main [role=alert] button', 1000)
        check(f'{what}: Try again', 'Couldn’t load this' not in main(pg), main(pg))
        ctx.close()

    # another list doesn't open with the words typed in this one
    ctx, pg = open_page(b, mock(), ONE); find(pg, 'jo')
    pg.evaluate(f"location.hash = '#/contacts/list/{G2}'"); pg.wait_for_timeout(900)
    pg.evaluate(f"location.hash = '{ONE}'"); pg.wait_for_timeout(900)
    check('back on a list, its search is as it was left', names(pg) == ['Jo Marsh'] and pg.locator('.dt-search').input_value() == 'jo', names(pg))
    ctx.close()

    ctx, pg = open_page(b, mock(lang='ja'), ONE, lang='ja')
    check('Japanese', '4人 · このリストは自分だけに表示されます' in main(pg) and nowide(pg), main(pg)[:200])
    ctx.close()
    ctx, pg = open_page(b, mock(lang='es-419'), ONE, lang='es-419'); press(pg, '.g-event')
    check('Spanish fits', 'solo tú ves esta lista' in main(pg) and nowide(pg), main(pg)[:200])
    ctx.close()
    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
