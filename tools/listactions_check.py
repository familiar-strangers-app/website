# Ticket 08: list and board actions on selected contacts (People).
#  - Add to a list opens an app dialog listing your personal and business lists with their owner, and New list
#  - choosing a business list says its whole team will see these people (names, and the email of anyone not on the
#    app; never phone numbers or your notes), before anything is sent (ticket 13)
#  - your contacts not on the app are sent too: they become the business's contacts but don't go in the list, and the
#    message counts them apart from who went in, and says how many couldn't be added without who or why
#  - New list goes on into the new-list dialog (name, then owner), then adds the people; the Lists count goes up
#  - after adding, the Lists column shows the list without reloading by hand
#  - cancelling keeps the selection and gives focus back; no browser pop-ups anywhere
#  - a failed load of your lists says so with Try again, never looks like "no lists"
#  - Invite to a board sits beside Invite to an event, only for members who moderate a board; it sends board invites
#  - Invite to an event only for members with an event to invite to (kept when that couldn't be checked)
#  - the table doesn't wait for those two lookups: the actions join the bar when they answer
#  - Escape or Cancel while a new list is saving does nothing: the list is made and the people go in
#  - ticket 17: invites say how many were invited, already invited and skipped, one line per reason, never who; someone
#    you've only saved still goes in a personal list, and a business list's refusal says the rule
# FS_TEST_PORT=<port> python3 tools/listactions_check.py [width]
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
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ = U(90)
G1, G3 = U(51), U(53)
BD = U(70)
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
SAM = {'id': U(2), 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Rivera', 'city': 'LA', 'roles': 'Radio'}
ANA = {'id': U(31), 'handle': 'ana', 'first_name': 'Ana', 'last_name': 'Ko', 'city': 'Bonn', 'roles': 'Agent'}
OLGA = {'id': U(41), 'owner': 'u1', 'name': 'Olga Petrova', 'company': 'Radio Sur', 'roles': 'Host', 'email': 'olga@example.com', 'created_at': '2026-11-01T00:00:00Z'}
EV = {'id': U(80), 'host_id': 'u1', 'business_id': None, 'title': 'Listening night', 'starts_at': '2027-01-14T07:00:00Z', 'timezone': 'Pacific/Auckland', 'translations': {}, 'cancelled': False}
TEAM = ('Everyone on the Northside Records team will see these people in its Business contacts: their names, and the email '
        'of anyone not on the app. Never phone numbers or your notes.')
lastflash = lambda pg: (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
def mock(biz=True, moderator=True, events=True):
    T = {'profiles': [me, SAM, ANA], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'parent_id': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'team'}] if biz else [],
         'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': SAM['id'], 'status': 'accepted', 'created_at': '2026-10-01T00:00:00Z', 'accepted_at': '2026-10-01T00:00:00Z'},
                         {'id': 'c2', 'requester': 'u1', 'addressee': ANA['id'], 'status': 'accepted', 'created_at': '2026-10-02T00:00:00Z', 'accepted_at': '2026-10-02T00:00:00Z'}],
         'offline_contacts': [OLGA], 'events': [EV] if events else [], 'event_organizers': [], 'rsvps': [], 'list_members': [],
         'lists': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars'}]
                   + ([{'id': G3, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs'}] if biz else [])}
    boards = [{'id': BD, 'slug': 'sync-abc', 'name': 'Sync rights', 'role': 'moderator', 'members': 4, 'visibility': 'private', 'tags': []}] if moderator else \
             [{'id': BD, 'slug': 'sync-abc', 'name': 'Sync rights', 'role': 'member', 'members': 4, 'visibility': 'private', 'tags': []}]
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'board_invite': 2,
                    'my_boards': {'mine': boards, 'other': []},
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
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main .dt [data-id]', timeout=8000); pg.wait_for_timeout(700)
    return ctx, pg
rpcs = lambda pg, fn: sent_once([r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn])
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
gcount = lambda pg: ' '.join(pg.locator('main .seg.views .segbtn[data-view="lists"]').inner_text().split())
pick = lambda pg: pg.locator('dialog.picklist[open]')
def tick(pg, pid):
    pg.locator('.dt [data-id="%s"] input.dt-tick' % pid).check(); pg.wait_for_timeout(150)
def lists_of(pg, pid):
    # the Lists column on a wide screen; on a phone (no column) what the table last loaded for that person
    if not PHONE: return [x.strip() for x in pg.locator('.dt-table tr[data-id="%s"] .dt-c-groups .pill' % pid).all_inner_texts()]   # the column's key stays groups (saved column choices)
    rows = pg.evaluate("(window.__rpcs||[]).filter(r => r.fn === 'my_contacts_table').length")
    return rows

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The list picker: personal and business lists with their owner, New list; the business line
    ctx, pg = open_page(b, mock(), '#/contacts')
    bar = pg.locator('.dt-bar')
    tick(pg, SAM['id'])
    btns = [x.strip() for x in bar.locator('.dt-barbtns button').all_inner_texts()]
    check('bar: Add to a list, Invite to an event, Invite to a board, in that order', btns[:3] == ['Add to a list', 'Invite to an event', 'Invite to a board'], btns)
    opener = bar.locator('[data-bulk="list"]')
    opener.focus(); opener.click()
    pg.wait_for_selector('dialog.picklist[open] .owneropt', timeout=4000)
    opts = [' '.join(x.split()) for x in pick(pg).locator('.owneropt').all_inner_texts()]
    check('picker lists personal and business lists with the owner, then New list',
          opts == ['Showcase regulars Just me', 'Northside VIPs Northside Records', 'New list…'], opts)
    check('picker is an app dialog, not a browser select', pick(pg).locator('select').count() == 0)
    team = pick(pg).locator('.pg-team')
    check('a personal list: no team line', not team.is_visible())
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click(); pg.wait_for_timeout(100)
    check('a business list: says the whole team will see them, and what they see',
          team.is_visible() and team.inner_text().strip() == TEAM, team.inner_text() if team.count() else '')
    check('no sideways scrolling with the picker open', nowide(pg))
    pg.screenshot(path=f'/tmp/k/listactions_pick_{W}.png')
    # Cancel keeps the selection and gives focus back
    pick(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel closes the picker and adds nobody', pick(pg).count() == 0 and rpcs(pg, 'list_add') == [])
    check('Cancel keeps the selection', bar.is_visible() and '1 selected' in bar.inner_text())
    check('focus goes back to Add to a list', pg.evaluate("document.activeElement && document.activeElement.dataset.bulk") == 'list')
    # Escape too
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape closes the picker, selection kept', pick(pg).count() == 0 and '1 selected' in bar.inner_text())

    # 2. Adding to a personal list: the Lists column shows it without a reload by hand
    n0 = len(rpcs(pg, 'my_contacts_table'))
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Showcase regulars').click()
    pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('adds the ticked people to the chosen list', rpcs(pg, 'list_add') == [{'p_list': G1, 'p_ids': [SAM['id']]}], rpcs(pg, 'list_add'))
    check('says it was added', 'Added 1 to Showcase regulars.' in pg.locator('body').inner_text())
    check('the table loads again by itself', len(rpcs(pg, 'my_contacts_table')) > n0)
    if not PHONE: check('Lists column shows the list straight away', lists_of(pg, SAM['id']) == ['Showcase regulars'], lists_of(pg, SAM['id']))
    check('selection cleared after adding', not bar.is_visible())

    # 3. Adding to a business list (the picker showed the team line); the Lists column shows it
    tick(pg, ANA['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click()
    pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('adds to the business list', rpcs(pg, 'list_add')[-1] == {'p_list': G3, 'p_ids': [ANA['id']]}, rpcs(pg, 'list_add'))
    check('says it was added', lastflash(pg) == 'Added 1 to Northside VIPs.', lastflash(pg))
    if not PHONE: check('Lists column shows the business list without a reload', lists_of(pg, ANA['id']) == ['Northside VIPs'], lists_of(pg, ANA['id']))
    # someone not on the app in the selection: sent too; they become the business's contact (name and email only), but
    # a business's list holds members, so only Sam goes in it, and the message counts them apart
    tick(pg, SAM['id']); tick(pg, OLGA['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click()
    check('the line is there before anything is sent', pick(pg).locator('.pg-team').inner_text().strip() == TEAM and len(rpcs(pg, 'list_add')) == 2)
    pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('not on the app: sent with the member, ids only', rpcs(pg, 'list_add')[-1] == {'p_list': G3, 'p_ids': [SAM['id'], OLGA['id']]}, rpcs(pg, 'list_add')[-1:])
    check('only the member goes into the business list', pg.evaluate("window.__MOCK.tables.list_members.filter(m => m.list_id === '%s').length" % G3) == 2
          and pg.evaluate("window.__MOCK.tables.list_members.some(m => m.offline_id)") is False)
    bc = pg.evaluate("(window.__MOCK.tables.business_contacts || []).filter(c => c.offline_id)")
    check('Olga is on the business\'s list with her name and email, nothing else of yours', len(bc) == 1 and bc[0]['name'] == 'Olga Petrova' and bc[0]['email'] == 'olga@example.com'
          and not any(k in bc[0] for k in ('notes', 'phone', 'company', 'roles')), bc)
    check('says how many went in, and how many not on the app are on its list', lastflash(pg) == 'Added 1 to Northside VIPs. 1 person not on the app is in Northside Records’s contacts.', lastflash(pg))
    # people the row already shows in that list aren't sent, and that's said apart from anything else
    k = len(rpcs(pg, 'list_add'))
    tick(pg, SAM['id']); tick(pg, ANA['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click()
    pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('all already in it: nothing sent, said so', len(rpcs(pg, 'list_add')) == k and lastflash(pg) == 'They’re all already in Northside VIPs.', lastflash(pg))
    tick(pg, SAM['id']); tick(pg, OLGA['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click()
    pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('one already in: only the other is sent', rpcs(pg, 'list_add')[-1] == {'p_list': G3, 'p_ids': [OLGA['id']]}, rpcs(pg, 'list_add')[-1:])
    check('and the message stays true when they were already on the list', lastflash(pg) == '1 was already in it. 1 person not on the app is in Northside Records’s contacts.'
          and len(pg.evaluate("(window.__MOCK.tables.business_contacts || []).filter(c => c.offline_id)")) == 1, lastflash(pg))
    if not PHONE: check('Olga shows no business list', lists_of(pg, OLGA['id']) == [], lists_of(pg, OLGA['id']))

    # 4. New list: name, then owner (ticket 06's dialog), then the people go in; the Lists count goes up
    c0 = gcount(pg)
    tick(pg, ANA['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='New list').click()
    check('New list: the button says Next', pick(pg).locator('button[type="submit"]').inner_text().strip() == 'Next')
    pick(pg).locator('button[type="submit"]').click()
    pg.wait_for_selector('dialog.newlist[open]', timeout=3000)
    check('the picker gives way to the new-list dialog', pick(pg).count() == 0)
    ng = pg.locator('dialog.newlist[open]')
    ng.locator('input[type="text"]').fill('Studio crew'); ng.locator('button[type="submit"]').click(); pg.wait_for_timeout(300)
    check('then asks whose it is, Just me first', ng.locator('.ng-owners').is_visible() and ng.locator('.owneropt').first.inner_text().startswith('Just me'))
    ng.locator('button[type="submit"]').click(); pg.wait_for_timeout(700)
    gs = rpcs(pg, 'list_save')
    check('makes the list', gs and gs[-1] == {'p_id': None, 'p_name': 'Studio crew', 'p_business': None}, gs)
    new_id = (pg.evaluate("(window.__MOCK.tables.lists || []).find(g => g.name === 'Studio crew') || {}") or {}).get('id')
    check('then adds the people to it', new_id and rpcs(pg, 'list_add')[-1] == {'p_list': new_id, 'p_ids': [ANA['id']]}, rpcs(pg, 'list_add'))
    check('Lists count goes up', c0 == 'Lists 2' and gcount(pg) == 'Lists 3', (c0, gcount(pg)))
    if not PHONE: check('Lists column shows the new list', 'Studio crew' in lists_of(pg, ANA['id']), lists_of(pg, ANA['id']))
    # New list for a business: before anyone goes in, a step says the team will see them
    def new_biz_list(name):
        bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
        pick(pg).locator('.owneropt', has_text='New list').click(); pick(pg).locator('button[type="submit"]').click()
        ng = pg.locator('dialog.newlist[open]'); ng.wait_for()
        ng.locator('input[type="text"]').fill(name); ng.locator('button[type="submit"]').click(); pg.wait_for_timeout(300)
        ng.locator('.owneropt', has_text='Northside Records').click(); ng.locator('button[type="submit"]').click()
        pg.wait_for_selector('dialog.teamsees[open]', timeout=3000)
        return pg.locator('dialog.teamsees[open]')
    k = len(rpcs(pg, 'list_add'))
    tick(pg, SAM['id'])
    ts = new_biz_list('Northside crew')
    check('a new business list: says the whole team will see them, before adding',
          TEAM in ' '.join(ts.inner_text().split()) and len(rpcs(pg, 'list_add')) == k, ts.inner_text())
    ts.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(400)
    check('cancel there: the list is made but empty, said plainly, selection kept',
          rpcs(pg, 'list_save')[-1]['p_name'] == 'Northside crew' and len(rpcs(pg, 'list_add')) == k
          and lastflash(pg) == 'Made Northside crew. Nobody was added to it.' and '1 selected' in bar.inner_text(), lastflash(pg))
    ts = new_biz_list('Northside crew 2')
    ts.locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    nid = (pg.evaluate("(window.__MOCK.tables.lists || []).find(g => g.name === 'Northside crew 2') || {}") or {}).get('id')
    check('Add there: the people go in', nid and rpcs(pg, 'list_add')[-1] == {'p_list': nid, 'p_ids': [SAM['id']]}, rpcs(pg, 'list_add')[-1:])
    # New list, then cancel the name: nobody added, selection kept
    k = len(rpcs(pg, 'list_add'))
    tick(pg, SAM['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='New list').click(); pick(pg).locator('button[type="submit"]').click()
    pg.wait_for_selector('dialog.newlist[open]'); pg.locator('dialog.newlist[open] button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('cancelling the new list adds nobody and keeps the selection', len(rpcs(pg, 'list_add')) == k and '1 selected' in bar.inner_text())
    # Escape and Cancel while the new list is saving: ignored, so the list is made and the people still go in
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='New list').click(); pick(pg).locator('button[type="submit"]').click()
    ng = pg.locator('dialog.newlist[open]'); ng.wait_for()
    ng.locator('input[type="text"]').fill('Slow crew'); ng.locator('button[type="submit"]').click(); pg.wait_for_timeout(300)
    pg.evaluate('window.__rpcSlow = { list_save: 1500 }')
    ng.locator('button[type="submit"]').click(); pg.wait_for_timeout(200)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100); pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    ng.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(100)
    check('while saving, Escape and Cancel leave the dialog open', pg.locator('dialog.newlist[open]').count() == 1)
    pg.wait_for_timeout(2000); pg.evaluate('window.__rpcSlow = null')
    sid = (pg.evaluate("(window.__MOCK.tables.lists || []).find(g => g.name === 'Slow crew') || {}") or {}).get('id')
    check('then the list is made and the people go in', sid and rpcs(pg, 'list_add')[-1] == {'p_list': sid, 'p_ids': [SAM['id']]} and pg.locator('dialog.newlist').count() == 0, rpcs(pg, 'list_add')[-1:])
    check('says they were added', lastflash(pg) == 'Added 1 to Slow crew.', lastflash(pg))

    # Invite to an event, cancelled: the selection stays and focus comes back
    tick(pg, SAM['id'])
    bar.locator('[data-bulk="invite"]').click(); pg.wait_for_selector('dialog.chooser[open] select')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('cancelling Invite to an event keeps the selection', rpcs(pg, 'invite_people_to_event') == [] and '1 selected' in bar.inner_text()
          and pg.evaluate("document.activeElement && document.activeElement.dataset.bulk") == 'invite')

    # 5. Invite to a board: pick the board, send; everyone invited has to accept
    bar.locator('[data-bulk="board"]').click(); pg.wait_for_selector('dialog.pickboard[open] .owneropt', timeout=4000)
    bd = pg.locator('dialog.pickboard[open]')
    check('board dialog lists the boards you moderate and says they have to accept',
          bd.locator('.owneropt').all_inner_texts()[0].strip().startswith('Sync rights') and 'join only if they accept' in bd.inner_text(), bd.inner_text())
    bd.locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('sends board invites to the ticked people', rpcs(pg, 'board_invite_people') == [{'p_board': BD, 'p_ids': [SAM['id']], 'p_list': None, 'p_as_moderator': False}], rpcs(pg, 'board_invite_people'))
    check('says how many were invited', 'Invited 2.' in pg.locator('body').inner_text())
    # people not on the app can't be invited to a board
    tick(pg, OLGA['id'])
    check('someone not on the app: no Invite to a board', bar.locator('[data-bulk="board"]').count() == 0 and bar.locator('[data-bulk="list"]').count() == 1)
    pg.locator('.dt-bar .dt-clear').click()
    check('no browser pop-ups', popups == [], popups)
    check('no sideways scrolling', nowide(pg))
    ctx.close()

    # 5b. A business list: someone the database refuses is counted, never named; a contact not on the app with
    #     neither name nor email isn't counted as on its list
    m = mock(); BLANK = dict(OLGA, id=U(42), name='  ', email=None, company=None, roles=None)
    m['tables']['offline_contacts'].append(BLANK); m['rpc']['list_add'] = 0
    ctx, pg = open_page(b, m, '#/contacts')
    bar = pg.locator('.dt-bar')
    tick(pg, SAM['id']); tick(pg, OLGA['id']); tick(pg, BLANK['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click()
    pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('refused: how many, not who or why; the nameless contact not counted', lastflash(pg) == 'Added 0 to Northside VIPs. 1 person not on the app is in Northside Records’s contacts. 1 couldn’t be added.', lastflash(pg))
    ctx.close()

    # 6. Not a moderator: no Invite to a board
    ctx, pg = open_page(b, mock(moderator=False), '#/contacts')
    tick(pg, SAM['id'])
    check('a member who moderates no board: no Invite to a board', pg.locator('.dt-bar [data-bulk="board"]').count() == 0 and pg.locator('.dt-bar [data-bulk="invite"]').count() == 1)
    ctx.close()

    # 6b. No events to invite to: no Invite to an event; if that couldn't be checked, it's offered
    ctx, pg = open_page(b, mock(events=False), '#/contacts')
    tick(pg, SAM['id'])
    btns = [x.strip() for x in pg.locator('.dt-bar .dt-barbtns button').all_inner_texts()]
    check('no events to invite to: no Invite to an event', btns[:2] == ['Add to a list', 'Invite to a board'] and pg.locator('.dt-bar [data-bulk="invite"]').count() == 0, btns)
    ctx.close()
    ctx, pg = open_page(b, mock(events=False), '#/contacts', 'window.__tableFail = { event_organizers: true };')
    tick(pg, SAM['id'])
    check('events couldn\'t be checked: Invite to an event is still offered', pg.locator('.dt-bar [data-bulk="invite"]').count() == 1)
    ctx.close()
    # 6c. People draws before the board and event lookups answer; the actions join the bar, in order, when they do
    ctx, pg = open_page(b, mock(), '#/contacts', 'window.__rpcSlow = { my_boards: 3000 };')
    tick(pg, SAM['id'])
    btns = [x.strip() for x in pg.locator('.dt-bar .dt-barbtns button').all_inner_texts()]
    check('the table is drawn before the board lookup answers', 'Invite to a board' not in btns and btns[:2] == ['Add to a list', 'Invite to an event'], btns)
    pg.locator('.dt-bar [data-bulk="list"]').focus()
    pg.wait_for_timeout(3000)
    btns = [x.strip() for x in pg.locator('.dt-bar .dt-barbtns button').all_inner_texts()]
    check('then Invite to a board joins, in its place', btns[:3] == ['Add to a list', 'Invite to an event', 'Invite to a board'], btns)
    check('the selection and focus stay', '1 selected' in pg.locator('.dt-bar').inner_text() and pg.evaluate("document.activeElement && document.activeElement.dataset.bulk") == 'list')
    ctx.close()

    # 7. Lists that can't be loaded: said so, with Try again; New list still offered
    ctx, pg = open_page(b, mock(), '#/contacts', "window.__rpcFailIf = (fn, a) => fn === 'my_lists' && !!a.p_business && !window.__ok;")
    tick(pg, SAM['id'])
    pg.locator('.dt-bar [data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt', timeout=6000)
    pg.wait_for_timeout(300)
    txt = pick(pg).inner_text()
    opts = [' '.join(x.split()) for x in pick(pg).locator('.owneropt').all_inner_texts()]
    check('a failed load says so, with Try again', "Some of your lists couldn't be loaded." in txt and pick(pg).locator('button', has_text='Try again').count() == 1, txt)
    check('what loaded is still listed, and New list', opts == ['Showcase regulars Just me', 'New list…'], opts)
    pg.evaluate('window.__ok = true')
    pick(pg).locator('button', has_text='Try again').click(); pg.wait_for_timeout(500)
    opts = [' '.join(x.split()) for x in pick(pg).locator('.owneropt').all_inner_texts()]
    check('Try again loads the rest', opts == ['Showcase regulars Just me', 'Northside VIPs Northside Records', 'New list…'] and "couldn't" not in pick(pg).inner_text(), opts)
    ctx.close()

    # 8. End to end: from People into a new business list, then on that business's Business contacts list, marked
    #    "Added by" you, with business notes
    ctx, pg = open_page(b, mock(), '#/contacts')
    bar = pg.locator('.dt-bar')
    tick(pg, SAM['id']); tick(pg, OLGA['id'])
    bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='New list').click(); pick(pg).locator('button[type="submit"]').click()
    ng = pg.locator('dialog.newlist[open]'); ng.wait_for()
    ng.locator('input[type="text"]').fill('Press list'); ng.locator('button[type="submit"]').click(); pg.wait_for_timeout(300)
    ng.locator('.owneropt', has_text='Northside Records').click(); ng.locator('button[type="submit"]').click()
    pg.wait_for_selector('dialog.teamsees[open]', timeout=3000)
    pg.locator('dialog.teamsees[open] button[type="submit"]').click(); pg.wait_for_timeout(700)
    check('e2e: both sent to the new business list', (rpcs(pg, 'list_add') or [{}])[-1].get('p_ids') == [SAM['id'], OLGA['id']], rpcs(pg, 'list_add'))
    pg.evaluate("location.hash = '#/b/northside/contacts'")
    pg.wait_for_selector('.dt[data-table^="bizcontacts"] [data-id]', timeout=6000); pg.wait_for_timeout(500)
    BT = '.dt[data-table^="bizcontacts"]'
    rows = pg.locator(f'{BT} [data-id]').evaluate_all("xs => xs.map(x => [x.getAttribute('data-id'), x.innerText.replace(/\\s+/g, ' ')])")
    byname = {('Sam' if 'Sam Rivera' in txt else 'Olga' if 'Olga Petrova' in txt else txt): (i, txt) for i, txt in rows}
    check('e2e: both are on its Business contacts list', set(byname) == {'Sam', 'Olga'}, rows)
    check('e2e: each marked Added by you', all('Added by Tim Bern' in v[1] for v in byname.values()), rows)
    check('e2e: Olga is marked not on the app, with the email you gave', 'Olga' in byname and 'Not on the app' in byname['Olga'][1]
          and (PHONE or 'olga@example.com' in byname['Olga'][1]), byname.get('Olga'))
    oid = byname.get('Olga', ('',))[0]
    notes_sel = f'{BT} [data-id="{oid}"] ' + ('.bizc-notesbtn' if PHONE else '.bizc-notes')
    count = lambda: pg.locator(notes_sel + (' .num' if PHONE else '')).inner_text().strip()
    check('e2e: no notes yet', count() == '0', count())
    pg.locator(notes_sel).click(); pg.wait_for_selector('dialog.biznotes[open]', timeout=4000); pg.wait_for_timeout(400)
    nd = pg.locator('dialog.biznotes[open]')
    nd.locator('textarea').fill('Met at the showcase; wants the press kit.')
    nd.locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    check('e2e: the note is saved about her', [a.get('p_person') for a in rpcs(pg, 'business_note_add')] == [oid] and 'wants the press kit' in nd.inner_text(), rpcs(pg, 'business_note_add'))
    nd.locator('button.bizn-close').click(); pg.wait_for_timeout(800)
    check('e2e: the count shows it', count() == '1', count())
    check('e2e: no browser pop-ups', popups == [], popups)
    ctx.close()

    # 9. Ticket 17: someone you've only saved (Kim). Invites say how many were invited, already invited and skipped,
    #    one line per reason, never who; a business's event says whose emails were stopped; the old database (no
    #    invite_people_to_event yet) still works with today's line. Kim still goes in a personal list; a business
    #    list refuses her in the database, and the message says the rule.
    KIM = {'id': U(32), 'handle': 'kim', 'first_name': 'Kim', 'last_name': 'Lo', 'city': 'Oslo', 'roles': 'Booker'}
    BEV = dict(EV, id=U(81), business_id=BIZ, title='Northside night', host_id='u1')
    def saved_mock(answer=None):
        m = mock(); m['tables']['profiles'].append(KIM); m['tables']['events'].append(BEV)
        m['tables']['saved_contacts'] = [{'owner': 'u1', 'member': KIM['id'], 'source': 'search', 'created_at': '2026-11-02T00:00:00Z', 'removed_at': None}]
        if answer: m['rpc']['invite_people_to_event'] = answer
        return m
    def invite_from_people(pg, ids, event_title):
        for i in ids: tick(pg, i)
        pg.locator('.dt-bar [data-bulk="invite"]').click(); pg.wait_for_selector('dialog.inviteev[open] select', timeout=4000)
        d = pg.locator('dialog.inviteev[open]')
        d.locator('select').select_option(label=[o for o in d.locator('option').all_inner_texts() if o.startswith(event_title)][0])
        d.locator('button[type="submit"]').click(); pg.wait_for_timeout(800)
    sk = lambda **k: dict({'not_linked': 0, 'stopped': 0, 'unavailable': 0, 'daily_limit': 0}, **k)
    ctx, pg = open_page(b, saved_mock({'invited': 1, 'guests': 0, 'total': 1, 'already': 1, 'skipped': sk(not_linked=1)}), '#/contacts')
    invite_from_people(pg, [SAM['id'], ANA['id'], KIM['id']], 'Listening night')
    check('saved-only: sent with the rest, the database decides', (rpcs(pg, 'invite_people_to_event') or [{}])[-1].get('p_ids') == [SAM['id'], ANA['id'], KIM['id']]
          or sorted((rpcs(pg, 'invite_people_to_event') or [{}])[-1].get('p_ids') or []) == sorted([SAM['id'], ANA['id'], KIM['id']]), rpcs(pg, 'invite_people_to_event'))
    check('a personal event: invited, already, and the saved-only line',
          lastflash(pg) == 'Invited 1. 1 was already invited. 1 skipped: you have no link with them yet. Connect with them first.', lastflash(pg))
    check('never names who was skipped', 'Kim' not in lastflash(pg))
    ctx.close()
    ctx, pg = open_page(b, saved_mock({'invited': 1, 'guests': 1, 'total': 2, 'already': 0, 'skipped': sk(not_linked=2, stopped=1, unavailable=1, daily_limit=3)}), '#/contacts')
    invite_from_people(pg, [SAM['id'], KIM['id']], 'Northside night')
    check('a business\'s event: one line per reason, with its name', lastflash(pg) ==
          'Invited 2. 2 skipped: you have no link with them yet. Connect with them first. '
          '1 skipped: they’ve stopped emails from Northside Records. 1 couldn’t be invited right now. '
          '3 people not on the app weren’t invited: that’s over today’s limit of 200 email invites.', lastflash(pg))
    check('never a holiday', 'holiday' not in lastflash(pg).lower())
    ctx.close()
    # the old database: the new function isn't there yet, the old one answers and today's line shows
    m = saved_mock(); m['rpc']['invite_to_event'] = 2
    ctx, pg = open_page(b, m, '#/contacts', 'window.__oldInvites = true;')
    invite_from_people(pg, [SAM['id']], 'Listening night')
    check('old database: falls back to the old function, nothing breaks', len(rpcs(pg, 'invite_to_event')) == 1
          and lastflash(pg) == 'Invited 2. Anyone already invited or who has RSVPed was skipped.', lastflash(pg))
    ctx.close()
    # the board dialog says the same
    m = saved_mock(); m['rpc']['board_invite_people'] = {'invited': 1, 'already': 2, 'skipped': {'not_linked': 1, 'stopped': 0, 'unavailable': 0}}
    ctx, pg = open_page(b, m, '#/contacts')
    tick(pg, SAM['id']); tick(pg, KIM['id'])
    pg.locator('.dt-bar [data-bulk="board"]').click(); pg.wait_for_selector('dialog.pickboard[open] .owneropt', timeout=4000)
    pg.locator('dialog.pickboard[open] button[type="submit"]').click(); pg.wait_for_timeout(700)
    check('a board: invited, already, and the saved-only line', lastflash(pg) == 'Invited 1. 2 were already in it or invited. 1 skipped: you have no link with them yet. Connect with them first.', lastflash(pg))
    # Kim still goes in a personal list
    tick(pg, KIM['id'])
    pg.locator('.dt-bar [data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Showcase regulars').click(); pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('saved-only: still goes in a personal list', rpcs(pg, 'list_add')[-1] == {'p_list': G1, 'p_ids': [KIM['id']]} and lastflash(pg) == 'Added 1 to Showcase regulars.', lastflash(pg))
    ctx.close()
    # a business list: the database refuses her (list_add answers 0), and the message says the rule, not who
    m = saved_mock(); m['rpc']['list_add'] = 0
    ctx, pg = open_page(b, m, '#/contacts')
    tick(pg, KIM['id'])
    pg.locator('.dt-bar [data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click(); pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('saved-only into a business list: refused, and the message says why in plain words', lastflash(pg) ==
          'Added 0 to Northside VIPs. 1 couldn’t be added. Anyone you’ve only saved can’t go on a list of Northside Records: connect first, or they need to follow it or come to one of its events.',
          lastflash(pg))
    # someone connected refused (their switch is off, say): no saved-only line, since nobody ticked is saved-only
    tick(pg, SAM['id'])
    pg.locator('.dt-bar [data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
    pick(pg).locator('.owneropt', has_text='Northside VIPs').click(); pick(pg).locator('button[type="submit"]').click(); pg.wait_for_timeout(600)
    check('a connected contact refused: no saved-only line', lastflash(pg) == 'Added 0 to Northside VIPs. 1 couldn’t be added.', lastflash(pg))
    check('no browser pop-ups', popups == [], popups)
    ctx.close()
    # ticked rows an action doesn't apply to are said, before sending and after, never named: someone not on the app
    # can't join a board; a contact not on the app with no email can't get an event invite
    m = saved_mock(); NOMAIL = dict(OLGA, id=U(43), name='Pat Gray', email=None); m['tables']['offline_contacts'].append(NOMAIL)
    m['rpc']['board_invite_people'] = {'invited': 1, 'already': 0, 'skipped': {'not_linked': 0, 'stopped': 0, 'unavailable': 0}}
    m['rpc']['invite_people_to_event'] = {'invited': 2, 'guests': 1, 'total': 2, 'already': 0, 'skipped': sk()}
    ctx, pg = open_page(b, m, '#/contacts')
    tick(pg, SAM['id']); tick(pg, OLGA['id'])
    pg.locator('.dt-bar [data-bulk="board"]').click(); pg.wait_for_selector('dialog.pickboard[open] .owneropt', timeout=4000)
    ahead = pg.locator('dialog.pickboard[open] .skipahead')
    check('board: says before sending who is left out, and why', ahead.count() == 1 and ahead.inner_text().strip() == '1 left out: someone not on the app can’t join a board.',
          ahead.inner_text() if ahead.count() else '')
    pg.locator('dialog.pickboard[open] button[type="submit"]').click(); pg.wait_for_timeout(700)
    check('board: only the member sent', rpcs(pg, 'board_invite_people')[-1]['p_ids'] == [SAM['id']], rpcs(pg, 'board_invite_people')[-1:])
    check('board: and after', lastflash(pg) == 'Invited 1. 1 left out: someone not on the app can’t join a board.', lastflash(pg))
    tick(pg, SAM['id']); tick(pg, OLGA['id']); tick(pg, NOMAIL['id'])
    pg.locator('.dt-bar [data-bulk="invite"]').click(); pg.wait_for_selector('dialog.inviteev[open] select', timeout=4000)
    ahead = pg.locator('dialog.inviteev[open] .skipahead')
    check('event: the contact with no email is said before sending', ahead.count() == 1 and ahead.inner_text().strip() == '1 left out: they’re not on the app and you have no email for them.',
          ahead.inner_text() if ahead.count() else '')
    pg.locator('dialog.inviteev[open] button[type="submit"]').click(); pg.wait_for_timeout(800)
    check('event: sent without them, and said after', NOMAIL['id'] not in (rpcs(pg, 'invite_people_to_event')[-1]['p_ids'] or [])
          and lastflash(pg) == 'Invited 2. 1 left out: they’re not on the app and you have no email for them.', lastflash(pg))
    ctx.close()
    # nobody new: says so instead of "Invited 0."
    ctx, pg = open_page(b, saved_mock({'invited': 0, 'guests': 0, 'total': 0, 'already': 1, 'skipped': sk()}), '#/contacts')
    invite_from_people(pg, [SAM['id']], 'Listening night')
    check('nobody new invited: said plainly', lastflash(pg) == 'Nobody new was invited. 1 was already invited.', lastflash(pg))
    ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
