# Tickets 15 and 16: browse the directory; requests with a message and the daily limit.
#  - People has a switch, My contacts | Everyone findable. Everyone findable is the directory (directory_table): only
#    members with "findable" on, browsable without typing, searchable, filtered by role and city, in pages; it never
#    falls back to the old member search and never shows an email
#  - Each row offers Connect and Save, or shows where you stand (saved, request sent, wants to connect with Accept,
#    connected). Connect opens an app dialog with an optional message (200 characters, counter, hint below) and sends
#    connect_request(member, message, 'directory'); Save sends contact_save with source 'directory'
#  - Requests waiting for you show the sender's message (my_requests)
#  - The daily limit: how many are left once it's 5 or fewer; the 21st request gets a plain explanation, there and on
#    every other Connect button (connect_request too since ticket 43), never the generic error
#  - The profile switch says it lists you in the directory
# FS_TEST_PORT=<port> python3 tools/directory_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, re
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
RESETS = '2026-12-11T09:30:00Z'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'auto_accept': False, 'deleting_at': None, 'avatar_path': None, 'email': 'tim@example.com'}
def person(n, first, last, city, roles, findable=True, **kw):
    return dict({'id': U(n), 'handle': first.lower(), 'first_name': first, 'last_name': last, 'city': city, 'roles': roles, 'about': {}, 'interests': [],
                 'deleting_at': None, 'searchable': findable, 'email': first.lower() + '@example.com', 'card_photo': True, 'avatar_path': None}, **kw)
ANA = person(31, 'Ana', 'Diaz', 'Lima', 'Sync, A&R')
BEA = person(32, 'Bea', 'Ruiz', 'Lima', 'DJ')              # connected
CAL = person(33, 'Cal', 'Ng', 'Bonn', 'Producer')          # saved
DEE = person(34, 'Dee', 'Moss', 'Lima', 'Sync')            # Tim asked her
RAE = person(35, 'Rae', 'Holt', 'Bonn', 'Manager')         # asked Tim, with a message
ZED = person(36, 'Zed', 'Quill', 'Lima', 'Sync', findable=False)   # switch off: never in the directory
GUS = person(37, 'Gus', 'Ford', 'Lima', 'Sync', findable=False, deleting_at=None)  # switch off, and connected to Tim
NOTE = 'Loved your set at the Lima showcase, would like to swap sync contacts.'
def mock(extra=0, requests=None):
    profiles = [dict(me), ANA, BEA, CAL, DEE, RAE, ZED, GUS] + [person(40 + i, 'Fill%02d' % i, 'Person', 'Quito', 'Writer') for i in range(extra)]
    T = {'profiles': profiles, 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'business_lists': True}],
         'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': BEA['id'], 'status': 'accepted', 'accepted_at': '2026-10-01T00:00:00Z', 'source': 'scan'},
                         {'id': 'c2', 'requester': 'u1', 'addressee': DEE['id'], 'status': 'pending', 'source': 'app', 'created_at': '2026-12-09T00:00:00Z'},
                         {'id': 'c3', 'requester': RAE['id'], 'addressee': 'u1', 'status': 'pending', 'source': 'directory', 'message': NOTE, 'created_at': '2026-12-09T10:00:00Z'},
                         {'id': 'c4', 'requester': 'u1', 'addressee': GUS['id'], 'status': 'accepted', 'accepted_at': '2026-10-01T00:00:00Z', 'source': 'scan'}],
         'saved_contacts': [{'owner': 'u1', 'member': CAL['id'], 'source': 'member_page', 'created_at': '2026-11-15T00:00:00Z', 'removed_at': None}],
         'businesses': [], 'business_members': [], 'lists': [], 'list_members': [], 'offline_contacts': [], 'events': [], 'rsvps': [], 'met_at': [],
         'introductions': [], 'work_emails': []}
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
         'rpc': {'am_i_admin': False, 'my_signup': None, 'my_contact_tag_names': [], 'contact_emails': [],
                 # the old search would find Zed: the directory must never ask it
                 'find_member': [ZED],
                 'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
    if requests is not None: m['requests'] = requests
    return m
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
popups = []
def open_page(b, m, hsh, sel='main section', init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(sel, timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
last = lambda pg, fn: (rpcs(pg, fn) or [None])[-1]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
DT = '.dt[data-table="directory"]'
names = lambda pg: sorted(x.strip() for x in pg.locator(DT + ' .ct-who strong').all_inner_texts())
row = lambda pg, p: pg.locator(f'{DT} [data-id="{p["id"]}"]')
chip = lambda pg, key: pg.locator(f'{DT} .dt-filter[data-filter="{key}"]')
menu = lambda pg: [' '.join(x.split()) for x in pg.locator('.dt-menu:visible .dt-menuitem').all_inner_texts()]
lastflash = lambda pg: (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
def pick(pg, key, label):
    chip(pg, key).click(); pg.wait_for_timeout(150)
    pg.locator('.dt-menu:visible .dt-menuitem', has_text=label).first.click(); pg.wait_for_timeout(500)
def to_directory(pg):
    pg.click('.peoplescope [data-scope="everyone"]'); pg.wait_for_selector(DT + ' [data-id]', timeout=5000); pg.wait_for_timeout(500)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. My contacts: the switch, and a request waiting with its message
    ctx, pg = open_page(b, mock(), '#/contacts')
    scope = [' '.join(x.split()) for x in pg.locator('.peoplescope .segbtn').all_inner_texts()]
    check('People has the switch: My contacts | Everyone findable', scope == ['My contacts', 'Everyone findable'], scope)
    check('My contacts is on by default', pg.locator('.peoplescope [data-scope="mine"]').get_attribute('aria-current') == 'page')
    check('requests come from my_requests', len(rpcs(pg, 'my_requests')) == 1, rpcs(pg, 'my_requests'))
    req = pg.locator('.reqrow')
    check('Rae\'s request shows, with her message', req.count() == 1 and 'Rae Holt' in req.inner_text() and NOTE in req.inner_text(), req.all_inner_texts())
    check('the views bar is unchanged', [' '.join(x.split()) for x in pg.locator('.seg.views .segbtn').all_inner_texts()][0] == 'People')
    req.locator('button', has_text='Accept').click(); pg.wait_for_timeout(700)
    w = [x for x in pg.evaluate('window.__writes || []') if x['table'] == 'connections']
    check('Accept goes through connection_accept for that request (ticket 43), no direct write', rpcs(pg, 'connection_accept') == [{'p_connection': 'c3'}] and not w, [rpcs(pg, 'connection_accept'), w])
    check('fits the screen (My contacts)', nowide(pg))
    ctx.close()

    # 2. Everyone findable: who's there, and who never is
    ctx, pg = open_page(b, mock(), '#/contacts')
    to_directory(pg)
    check('the address is #/contacts/everyone', pg.evaluate('location.hash') == '#/contacts/everyone', pg.evaluate('location.hash'))
    check('Everyone findable is on', pg.locator('.peoplescope [data-scope="everyone"]').get_attribute('aria-current') == 'page')
    check('browsable without typing: asked with no search', (last(pg, 'directory_table') or {}).get('p_q') is None, last(pg, 'directory_table'))
    check('only findable members, never yourself; Zed and Gus (switch off) never, even though Gus is connected',
          names(pg) == ['Ana Diaz', 'Bea Ruiz', 'Cal Ng', 'Dee Moss', 'Rae Holt'], names(pg))
    text = pg.locator('main').inner_text()
    check('no email anywhere', '@example.com' not in text and 'mailto:' not in pg.content(), re.findall(r'\S+@example\.com', text))
    if not PHONE:
        heads = [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator(DT + ' .dt-table thead th').all_text_contents()]
        check('columns: Name, Role, Business, City (no Email column)', heads[:4] == ['Name', 'Role', 'Business', 'City'] and 'Email' not in heads, heads)
        colmenu = pg.evaluate(f"[...document.querySelectorAll('{DT} .dt-colitem')].map(e => e.dataset.col)")
        check('Email can\'t be switched on either', 'email' not in colmenu, colmenu)
    check('no tick boxes: nothing to do in bulk here', pg.locator(DT + ' .dt-tick').count() == 0)
    # the states
    acts = lambda q: [' '.join(x.split()) for x in row(pg, q).locator('.dt-actions').all_inner_texts()]
    check('Ana: Connect and Save', row(pg, ANA).locator('[data-act="connect"]').count() == 1 and row(pg, ANA).locator('[data-act="save"]').count() == 1, acts(ANA))
    check('Bea: Connected, no buttons', 'Connected' in ' '.join(acts(BEA)) and row(pg, BEA).locator('.dt-actions button').count() == 0, acts(BEA))
    check('Cal: saved, with Connect', 'In your contacts' in ' '.join(acts(CAL)) and row(pg, CAL).locator('[data-act="connect"]').count() == 1 and row(pg, CAL).locator('[data-act="save"]').count() == 0, acts(CAL))
    check('Dee: Request sent, no buttons', 'Request sent' in ' '.join(acts(DEE)) and row(pg, DEE).locator('.dt-actions button').count() == 0, acts(DEE))
    check('Rae: wants to connect, with Accept', 'Wants to connect' in ' '.join(acts(RAE)) and row(pg, RAE).locator('[data-act="accept"]').count() == 1, acts(RAE))
    chips = pg.evaluate(f"[...document.querySelectorAll('{DT} .dt-chip:not(.dt-filter)')].map(e => e.dataset.status + e.textContent.replace(/\\D+/g, ':'))")
    check('state chips with counts', chips == ['all:5', 'none:1', 'saved:1', 'request_sent:1', 'request_received:1', 'connected:1'], chips)
    # search: the directory's own, never the old search (which would find Zed)
    pg.fill(DT + ' .dt-search', 'sync'); pg.wait_for_timeout(900)
    check('search asks directory_table', (last(pg, 'directory_table') or {}).get('p_q') == 'sync', last(pg, 'directory_table'))
    check('search: Ana and Dee, still never Zed', names(pg) == ['Ana Diaz', 'Dee Moss'], names(pg))
    check('never falls back to the old member search', rpcs(pg, 'find_member') == [] and 'Zed' not in pg.locator('main').inner_text(), rpcs(pg, 'find_member'))
    pg.fill(DT + ' .dt-search', ''); pg.wait_for_timeout(900)
    # filters from the facets
    chip(pg, 'role').click(); pg.wait_for_timeout(150)
    check('Role lists the roles found', menu(pg) == ['Any', 'A&R', 'DJ', 'Manager', 'Producer', 'Sync'], menu(pg))
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    pick(pg, 'role', 'Sync')
    check('Role goes to the database', last(pg, 'directory_table')['p_filters'] == {'role': 'Sync'}, last(pg, 'directory_table'))
    check('Role Sync: Ana, Dee', names(pg) == ['Ana Diaz', 'Dee Moss'], names(pg))
    chip(pg, 'city').click(); pg.wait_for_timeout(150)
    check('City lists the cities found', menu(pg) == ['Any', 'Bonn', 'Lima'], menu(pg))
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    pick(pg, 'city', 'Lima')
    check('Role and City together', last(pg, 'directory_table')['p_filters'] == {'role': 'Sync', 'city': 'Lima'}, last(pg, 'directory_table'))
    pg.click(f'{DT} .dt-chip[data-status="request_sent"]'); pg.wait_for_timeout(500)
    check('a state chip filters too', last(pg, 'directory_table')['p_filters'] == {'role': 'Sync', 'city': 'Lima', 'state': 'request_sent'} and names(pg) == ['Dee Moss'], [last(pg, 'directory_table'), names(pg)])
    pg.click(f'{DT} .dt-chip[data-status="all"]'); pg.wait_for_timeout(400)
    pick(pg, 'role', 'Any'); pick(pg, 'city', 'Any')
    check('back to everyone', len(names(pg)) == 5, names(pg))
    # Save, from the directory
    row(pg, ANA).locator('[data-act="save"]').click(); pg.wait_for_timeout(700)
    check('Save sends contact_save with source directory', last(pg, 'contact_save') == {'p_member': ANA['id'], 'p_source': 'directory', 'p_event': None}, last(pg, 'contact_save'))
    check('Ana now shows as saved', 'In your contacts' in ' '.join(acts(ANA)), acts(ANA))
    # Connect, with a message
    row(pg, ANA).locator('[data-act="connect"]').click(); pg.wait_for_timeout(300)
    dlg = pg.locator('dialog.connectdlg')
    check('Connect opens an app dialog', dlg.count() == 1 and 'ask ana diaz to connect' in dlg.inner_text().lower(), dlg.all_inner_texts())
    ta = dlg.locator('textarea')
    check('the message: up to 200 characters', ta.get_attribute('maxlength') == '200')
    order = pg.evaluate("(() => { const f = document.querySelector('dialog.connectdlg label.f'); return [...f.children].map(e => e.tagName.toLowerCase() + '.' + e.className); })()")
    check('counter and hint below the field', order[1].startswith('textarea') and any(x.startswith('span.count') for x in order[2:]) and order[-1].startswith('span.hint'), order)
    check('the hint says they\'ll see it', 'They\'ll see it with your request' in dlg.inner_text(), dlg.inner_text())
    check('no "left today" line while there are plenty', dlg.locator('.reqleft').count() == 0)
    ta.fill('Hi Ana, we met at the Lima showcase.')
    check('the counter counts', '36 / 200' in dlg.locator('.count').inner_text(), dlg.locator('.count').inner_text())
    dlg.locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    check('sent as connect_request with the message and source directory',
          last(pg, 'connect_request') == {'p_member': ANA['id'], 'p_message': 'Hi Ana, we met at the Lima showcase.', 'p_source': 'directory'}, last(pg, 'connect_request'))
    made = [c for c in pg.evaluate('window.__MOCK.tables.connections') if c['addressee'] == ANA['id']]
    check('recorded as from the directory', len(made) == 1 and made[0]['source'] == 'directory', made)
    check('the dialog closed and it says so', pg.locator('dialog.connectdlg').count() == 0 and lastflash(pg) == 'Request sent to Ana Diaz.', lastflash(pg))
    check('Ana now shows Request sent', 'Request sent' in ' '.join(acts(ANA)), acts(ANA))
    check('no direct insert into connections from the directory', not [x for x in pg.evaluate('window.__writes || []') if x['table'] == 'connections' and x['op'] == 'insert'])
    # Accept Rae from her row
    row(pg, RAE).locator('[data-act="accept"]').click(); pg.wait_for_timeout(700)
    check('Accept from the directory goes through connection_accept, for that request', rpcs(pg, 'connection_accept') == [{'p_connection': 'c3'}], rpcs(pg, 'connection_accept'))
    check('Rae now shows Connected', 'Connected' in ' '.join(acts(RAE)), acts(RAE))
    check('fits the screen (directory)', nowide(pg))
    ctx.close()

    # 3. In pages
    ctx, pg = open_page(b, mock(extra=60), '#/contacts/everyone', DT + ' [data-id]')
    shown = pg.locator(DT + ' [data-id]').count()
    check('one page of 50', shown == 50 and '50 of 65' in pg.locator(DT + ' .dt-more').inner_text(), [shown, pg.locator(DT + ' .dt-more').inner_text()])
    pg.locator(DT + ' .dt-more button').click(); pg.wait_for_timeout(600)
    check('More asks for the next page', last(pg, 'directory_table')['p_offset'] == 50 and pg.locator(DT + ' [data-id]').count() == 65, last(pg, 'directory_table'))
    ctx.close()

    # 4. The daily limit: getting low, then the 21st
    LIMIT = 'That’s 20 requests today, the most you can send. You can ask Ana tomorrow. Scanning the code on someone’s phone doesn’t count.'
    ctx, pg = open_page(b, mock(requests={'used': 16}), '#/contacts/everyone', DT + ' [data-id]')
    check('4 left: says so', pg.locator('.dirleft').is_visible() and pg.locator('.dirleft').inner_text() == '4 of your 20 requests left today.', pg.locator('.dirleft').all_inner_texts())
    row(pg, ANA).locator('[data-act="connect"]').click(); pg.wait_for_timeout(300)
    check('and in the Connect dialog', 'requests left today' in pg.locator('dialog.connectdlg .reqleft').inner_text())
    pg.locator('dialog.connectdlg button[type=submit]').click(); pg.wait_for_timeout(800)
    check('after one more: 3 left', pg.locator('.dirleft').inner_text() == '3 of your 20 requests left today.', pg.locator('.dirleft').inner_text())
    ctx.close()
    ctx, pg = open_page(b, mock(requests={'used': 10}), '#/contacts/everyone', DT + ' [data-id]')
    check('10 left: no line', not pg.locator('.dirleft').is_visible())
    ctx.close()
    ctx, pg = open_page(b, mock(requests={'used': 20, 'resets_at': RESETS}), '#/contacts/everyone', DT + ' [data-id]')
    check('none left: says when the next one frees up', '20 connection requests a day' in pg.locator('.dirleft').inner_text() and 'Dec' in pg.locator('.dirleft').inner_text(), pg.locator('.dirleft').all_inner_texts())
    row(pg, ANA).locator('[data-act="connect"]').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.connectdlg textarea').fill('Hello')
    pg.locator('dialog.connectdlg button[type=submit]').click(); pg.wait_for_timeout(800)
    lim = pg.locator('dialog.connectdlg .reqlimit:visible')
    check('the 21st: a plain explanation, with when', lim.count() == 1 and LIMIT in lim.inner_text() and not pg.locator('dialog.connectdlg .reqleft:visible').count(), pg.locator('dialog.connectdlg').all_inner_texts())
    check('not the generic error', 'Something went wrong' not in pg.locator('body').inner_text() and not pg.locator('p.flash.bad').count(), lastflash(pg))
    check('the dialog stays, with the message kept', pg.locator('dialog.connectdlg textarea').input_value() == 'Hello')
    check('nothing new recorded', not [c for c in pg.evaluate('window.__MOCK.tables.connections') if c['addressee'] == ANA['id']])
    check('fits the screen (limit)', nowide(pg))
    ctx.close()

    # 5. Every other Connect button: a member's page, an introduction and the old search turn FS429 into the same words
    m = mock(requests={'used': 20, 'resets_at': RESETS})
    ctx, pg = open_page(b, m, '#/m/ana')
    pg.locator('main button', has_text='Connect').first.click(); pg.wait_for_timeout(700)
    d = pg.locator('dialog.reqlimitdlg')
    check('member page: the plain explanation in an app dialog', d.count() == 1 and LIMIT in d.inner_text(), d.all_inner_texts())
    check('member page: not the generic error', not pg.locator('p.flash.bad').count(), lastflash(pg))
    ctx.close()
    m = mock(requests={'used': 20, 'resets_at': RESETS})
    m['tables']['introductions'] = [{'id': 'i1', 'introducer': BEA['id'], 'person_a': 'u1', 'person_b': ANA['id'], 'note': 'You two should talk'}]
    ctx, pg = open_page(b, m, '#/contacts')
    pg.locator('main .introrow', has_text='Ana Diaz').locator('button', has_text='Connect').click(); pg.wait_for_timeout(700)
    check('an introduction: the same explanation', pg.locator('dialog.reqlimitdlg').count() == 1 and not pg.locator('p.flash.bad').count(), pg.locator('dialog').all_inner_texts())
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    m2 = mock(requests={'used': 20, 'resets_at': RESETS}); m2['rpc']['find_member'] = [ANA]
    ctx.close()
    ctx, pg = open_page(b, m2, '#/contacts')
    pg.fill('.dt[data-table="contacts"] .dt-search', 'ana'); pg.wait_for_timeout(1200)
    pg.locator('.found button', has_text='Connect').first.click(); pg.wait_for_timeout(700)
    check('the old search\'s Connect: the same explanation', pg.locator('dialog.reqlimitdlg').count() == 1 and not pg.locator('p.flash.bad').count(), pg.locator('dialog').all_inner_texts())
    ctx.close()

    # 6. An older database without my_requests (PGRST202): today's list still shows (no message), nothing breaks
    m = mock(); m['rpc']['my_requests'] = {'__error': {'code': 'PGRST202', 'message': 'Could not find the function public.my_requests without parameters'}}
    ctx, pg = open_page(b, m, '#/contacts')
    check('without my_requests: Rae\'s request still shows, without a message', pg.locator('.reqrow').count() == 1 and 'Rae Holt' in pg.locator('.reqrow').inner_text()
          and NOTE not in pg.locator('.reqrow').inner_text(), pg.locator('.reqrow').all_inner_texts())
    check('without my_requests: asked once, no retry', len(rpcs(pg, 'my_requests')) == 1, rpcs(pg, 'my_requests'))
    ctx.close()
    # any other failure is tried again, then says so; it never falls back to the list without messages
    ctx, pg = open_page(b, mock(), '#/contacts', 'main', 'window.__rpcFailIf=(fn)=>fn==="my_requests";')
    pg.wait_for_timeout(1800)
    check('a failed my_requests is tried twice, then the box says so, with Try again', len(rpcs(pg, 'my_requests')) == 2 and pg.locator('.waitbox .couldnt button').count() == 1, [rpcs(pg, 'my_requests'), pg.locator('main').inner_text()[:300]])
    check('and no request list without messages is drawn', pg.locator('.reqrow').count() == 0)
    ctx.close()
    # the first failure only: the retry finds it
    ctx, pg = open_page(b, mock(), '#/contacts', 'main', 'window.__failsLeft=1;window.__rpcFailIf=(fn)=>fn==="my_requests"&&window.__failsLeft-->0;')
    pg.wait_for_timeout(1500)
    check('one failure, then the retry works: the message shows', NOTE in pg.locator('.reqrow').inner_text() and not pg.locator('p.flash.bad').count(), pg.locator('.reqrow').all_inner_texts())
    ctx.close()

    # 6a. The database from before the directory (S.oldDb): My contacts and its requests as today; Everyone findable
    #     says it isn't open yet (not a dropped connection), and never falls back to the old search
    m = mock(); m['oldDb'] = True
    ctx, pg = open_page(b, m, '#/contacts')
    check('old database: My contacts and Rae\'s request still show', pg.locator('.reqrow').count() == 1 and pg.locator('.dt[data-table="contacts"]').count() == 1,
          pg.locator('main').inner_text()[:300])
    pg.click('.peoplescope [data-scope="everyone"]'); pg.wait_for_timeout(2600)
    txt = pg.locator('main').inner_text()
    check('old database: the directory says it isn\'t open yet', "The directory isn't open yet." in txt and pg.locator(DT + ' button', has_text='Try again').count() == 1, txt[:400])
    check('old database: no flash error, no old search', not pg.locator('p.flash.bad').count() and rpcs(pg, 'find_member') == [], lastflash(pg))
    ctx.close()

    # 6b. The member page shows the message with Accept (as text)
    m = mock(); m['tables']['connections'][2]['message'] = '<b>hi</b> ' + NOTE
    ctx, pg = open_page(b, m, '#/m/rae')
    note = pg.locator('main .memberreq')
    check('member page: their message with the request', note.count() == 1 and NOTE in note.inner_text() and pg.locator('main button', has_text='Accept').count() == 1, pg.locator('main').inner_text()[:400])
    check('member page: the message is text, never markup', '<b>hi</b>' in note.inner_text() and pg.locator('main .memberreq b').count() == 0, note.inner_html())
    ctx.close()
    ctx, pg = open_page(b, mock(), '#/m/ana')
    check('member page: no message line without a request from them', pg.locator('main .memberreq').count() == 0 and rpcs(pg, 'my_requests') == [])
    ctx.close()

    # 6c. A slow directory load that lands after you've left leaves the page and the address alone
    ctx, pg = open_page(b, mock(), '#/contacts/everyone', '.peoplescope', 'window.__rpcSlow={directory_table:1500};')
    pg.click('.peoplescope [data-scope="mine"]'); pg.wait_for_selector('.dt[data-table="contacts"]', timeout=5000)
    pg.wait_for_timeout(2200)
    check('slow load: the address stays #/contacts', pg.evaluate('location.hash') == '#/contacts', pg.evaluate('location.hash'))
    check('slow load: My contacts stays on the page', pg.locator('.dt[data-table="contacts"]').count() == 1 and pg.locator(DT).count() == 0
          and pg.locator('.peoplescope [data-scope="mine"]').get_attribute('aria-current') == 'page')
    pg.click('.peoplescope [data-scope="everyone"]'); pg.wait_for_selector(DT + ' [data-id]', timeout=6000); pg.wait_for_timeout(300)
    check('slow load: the switch still works afterwards', pg.evaluate('location.hash') == '#/contacts/everyone' and len(names(pg)) == 5, [pg.evaluate('location.hash'), names(pg)])
    ctx.close()

    # 6d. Both of you asked: shown as their request (with Accept), as the database ranks it
    m = mock(); m['tables']['connections'].append({'id': 'c5', 'requester': 'u1', 'addressee': RAE['id'], 'status': 'pending', 'source': 'app'})
    ctx, pg = open_page(b, m, '#/contacts/everyone', DT + ' [data-id]')
    check('both asked: Wants to connect, with Accept', row(pg, RAE).locator('[data-act="accept"]').count() == 1 and 'Wants to connect' in row(pg, RAE).inner_text(), row(pg, RAE).inner_text())
    ctx.close()

    # 7. Being in the directory is chosen in Settings, under Who can find you (ticket 32), not by a switch on the profile
    ctx, pg = open_page(b, mock(), '#/profile')
    check('the old directory switch is gone from the profile', pg.locator('.switchrow', has_text='List me in the directory').count() == 0, pg.locator('.switchrow').all_inner_texts())
    ctx.close()
    ctx, pg = open_page(b, mock(), '#/settings', '.findctl')
    check('Settings offers Anyone on the app under Who can find you', pg.locator('.findctl label', has_text='Anyone on the app').count() == 1)
    ctx.close()

    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
