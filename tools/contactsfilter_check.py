# new-look 105 part 1: the Contacts page (People) and its filter, as drawn (Contacts, Contactsfilter).
#  - three tabs; the marks on the pictures; the chips; the columns; nobody yet
#  - the filter: a sheet on a phone, a panel beside the list on a computer; several picks under a heading; what's picked at
#    the top and as chips over the list; counts; Clear, Done, the cross, Escape, the dark part; where the focus goes
#  - what stands above the list: requests and introductions waiting for you, and one that couldn't be read
#  - a list that can't be read never looks like an empty one; the last pick wins; one member's picks aren't the next one's
#  - the search (Contacts_phonesearch, _desktopsearch, _phonesearchnone, 1 Jan): how many, why each came up, Clear, what's picked set
#    aside while something's typed, nobody found and on to the whole app's search
# FS_TEST_PORT=<port> python3 tools/contactsfilter_check.py [width] [folder for pictures] [language]
from chrome import CHROME, BASE, wait_until
from playwright.sync_api import sync_playwright
import json, sys, datetime
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = sys.argv[2] if len(sys.argv) > 2 else None
LANG = sys.argv[3] if len(sys.argv) > 3 else 'en'
PHONE, SHEET = W <= 700, W < 900
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
ago = lambda **k: (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(**k)).strftime('%Y-%m-%dT%H:%M:%SZ')
def person(n, first, last, city, roles): return {'id': U(n), 'handle': first.lower(), 'first_name': first, 'last_name': last, 'city': city, 'roles': roles, 'about': {}, 'interests': [], 'deleting_at': None}
me = dict(person(1, 'Tim', 'Bern', 'Auckland', 'Connector'), id='u1', handle='timbern', locale=LANG, searchable=True, card_photo=False, pass_on=False, avatar_path=None)
ANA, FRI, JO, LEO, TED, MAR, KIRI = (person(31, 'Ana', 'Ruiz', 'Auckland', 'A&R'), person(32, 'Frieda', 'Bern', 'New Orleans', 'Creative executive'), person(33, 'Jo', 'Marsh', 'Los Angeles', 'Music supervisor'),
    person(34, 'Leo', 'Park', 'Buenos Aires', 'Music director'), person(35, 'Ted', 'Bern', 'Auckland', 'Booker'), person(36, 'Marvis', 'Meng', 'Auckland', None), person(37, 'Kiri', 'Matene', 'Wellington', 'Festival programmer'))
BEN = {'id': U(41), 'owner': 'u1', 'name': 'Ben Ortiz', 'company': 'The Wine Cellar', 'roles': 'Venue booker', 'email': 'ben@example.com', 'notes': 'Wants the kick mic back by March.', 'created_at': '2026-11-01T00:00:00Z'}
L1, L2, EV = U(61), U(62), U(71)
def mock(**more):
    con = lambda i, p: {'id': 'c%d' % i, 'requester': 'u1', 'addressee': p['id'], 'status': 'accepted', 'accepted_at': '2026-10-01T00:00:00Z'}
    T = {'profiles': [dict(p) for p in (me, ANA, FRI, JO, LEO, TED, MAR, KIRI)], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'connections': [con(1, ANA), con(2, FRI), con(3, LEO), con(4, TED), {'id': 'c5', 'requester': MAR['id'], 'addressee': 'u1', 'status': 'pending', 'created_at': ago(days=1, hours=2)}],
         'saved_contacts': [{'owner': 'u1', 'member': JO['id'], 'source': 'search', 'created_at': '2026-11-15T00:00:00Z', 'removed_at': None}],
         'offline_contacts': [dict(BEN)], 'businesses': [], 'business_members': [], 'event_organizers': [], 'met_at': [],
         'events': [{'id': EV, 'host_id': 'u1', 'title': 'Tim night', 'starts_at': ago(days=5), 'timezone': 'Pacific/Auckland', 'city': 'Auckland'}],
         'rsvps': [{'event_id': EV, 'profile_id': TED['id'], 'status': 'going', 'visibility': 'public'}],
         'lists': [{'id': L1, 'owner': 'u1', 'business_id': None, 'name': 'Sync supervisors'}, {'id': L2, 'owner': 'u1', 'business_id': None, 'name': 'Venues and bookers'}],
         'list_members': [{'list_id': L1, 'profile_id': ANA['id']}, {'list_id': L2, 'profile_id': TED['id']}]}
    T['list_members'].append({'list_id': L2, 'offline_id': BEN['id']})
    T['profiles'][1]['email'] = 'ana@northside.example'
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
         'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': []}}
    m['rpc'].update(more); return m
def nobody(**more):
    m = mock(**more)
    for k in ('connections', 'saved_contacts', 'offline_contacts', 'lists', 'list_members', 'events', 'rsvps'): m['tables'][k] = []
    return m
INTRO = [{'id': U(81), 'note': 'You both book festivals.', 'by': {k: FRI[k] for k in ('id', 'handle', 'first_name', 'last_name')}, 'other': dict({k: KIRI[k] for k in ('id', 'handle', 'first_name', 'last_name')}, avatar_path=None)}]
def open_page(b, m, hsh='#/contacts', extra=''):
    ctx = b.new_context(viewport={'width': W, 'height': 844 if PHONE else 832}, locale=LANG)
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + extra)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror: ' + str(e)))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('.contacts7c', timeout=20000); pg.wait_for_timeout(900)
    return ctx, pg
def shot(pg, state, full=False):
    if SHOTS: pg.wait_for_timeout(200); pg.screenshot(path=f'{SHOTS}/contacts-{state}-{W}{"" if LANG == "en" else "-" + LANG}.png', full_page=full)
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
asked = lambda pg: (rpcs(pg, 'my_contacts_table') or [{}])[-1].get('p_filters')
clean = lambda x: ' '.join(x.split())
texts = lambda pg, sel: [clean(x) for x in pg.locator(sel).all_inner_texts()]
names = lambda pg: texts(pg, '.dt[data-table="contacts"] .ct-who strong')
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
focus = lambda pg: pg.evaluate("(e => (e.dataset.pick || e.dataset.status || e.className || e.id || e.tagName) + '')(document.activeElement)")
tick = lambda pg, key: (pg.locator(f'.pickbox [data-pick="{key}"]').click(), pg.wait_for_timeout(500))
opened = lambda pg: (pg.click('.dt-pickbtn'), pg.wait_for_selector('dialog.pickbox[open]'))
hash_ = lambda pg: pg.evaluate('location.hash')
at = lambda sel: pg.locator(sel).first.bounding_box()['y']
typed = lambda pg, q: (pg.fill('.dt-search', q), pg.wait_for_timeout(800))
whys = lambda pg: texts(pg, '.dt[data-table="contacts"] .why')
part = lambda pg, i: texts(pg, f'.pickbox .pickpart:nth-of-type({i}) .pickrow')

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    if LANG != 'en':   # pictures only: the words are i18n's own checks'
        ctx, pg = open_page(b, mock(intros_for_me=INTRO), '#/contacts'); shot(pg, 'waiting', True); check('fits the screen', nowide(pg))
        for q, state in (('venues', 'search'), ('kick', 'searchnote'), ('kiko', 'searchnone')): typed(pg, q); shot(pg, state); check(f'fits the screen ({state})', nowide(pg))
        typed(pg, '')
        opened(pg); shot(pg, 'filter'); tick(pg, 'kind|connected'); tick(pg, 'city|auckland'); shot(pg, 'filterpicked'); check('fits the screen (filter)', nowide(pg))
        pg.keyboard.press('Escape'); shot(pg, 'picked', True); ctx.close()
        ctx, pg = open_page(b, nobody()); shot(pg, 'nobody'); ctx.close()
        ctx, pg = open_page(b, mock(), extra='window.__rpcFailIf=f=>["my_contacts_table","my_requests"].includes(f);'); wait_until(pg, "document.querySelector('.dt-body .couldnt')", 30000); shot(pg, 'failed'); ctx.close()
        b.close(); print('errors:', errs); sys.exit(1 if errs else 0)

    # 1. The page
    ctx, pg = open_page(b, mock())
    check('three tabs, no counts', texts(pg, '.ctabs .segbtn') == ['People', 'Businesses', 'Lists'], texts(pg, '.ctabs .segbtn'))
    check('no chip is bold, the picked one too', set(pg.locator('.dt-chip').evaluate_all('l => l.map(x => getComputedStyle(x).fontWeight)')) == {'400'})
    check('chips: All 7, Connected 4, Filter; All is on', texts(pg, '.dt-chips:not(.dt-picks) .dt-chip') == ['All 7', 'Connected 4', 'Filter'] and texts(pg, '.dt-chip.on') == ['All 7'], texts(pg, '.dt-chip'))
    check('everyone A to Z', names(pg) == ['Ana Ruiz', 'Ben Ortiz', 'Frieda Bern', 'Jo Marsh', 'Leo Park', 'Marvis Meng', 'Ted Bern'], names(pg))
    mark = lambda n: pg.locator(f'.dt [data-id="{n}"] .badged')
    check('marks: a pink link, a white open one, a dashed ring', mark(ANA['id']).locator('.badge.link').count() == 1 and mark(JO['id']).locator('.badge.onapp').count() == 1 and mark(BEN['id']).locator('.badge').count() == 0
          and pg.evaluate("e => getComputedStyle(e).borderTopStyle", mark(BEN['id']).locator('.avatar').element_handle()) == 'dashed')
    check('and in words', [clean(mark(x['id']).locator('.sr').text_content()) for x in (ANA, JO, BEN)] == ['Connected', 'On the app, not connected', 'Not on the app'])
    if PHONE:
        check('phone: role and city under the name, a dash for no role, the role alone with no city',
              [clean(pg.locator(f'.dt [data-id="{x["id"]}"] .sub').inner_text()) for x in (ANA, MAR, BEN)] == ['A&R · Auckland', '– · Auckland', 'Venue booker'])
        check('phone: no Columns button', not pg.locator('.dt-colsbtn').is_visible())
    else:
        heads = lambda: [x.strip(' ↕↑↓\n') for x in pg.locator('.dt-table thead th:visible:not(.dt-tickcol)').all_text_contents()]
        check('columns: Name, Role, Business, City, Lists', heads() == ['Name', 'Role', 'Business', 'City', 'Lists'], heads())
        pg.click('.dt-colsbtn'); pg.wait_for_timeout(200)
        check('Columns: a line says Name stays, and Name isn’t a choice', 'Name always stays' in pg.locator('.dt-colsdrop').inner_text() and pg.locator('.dt-colitem[data-col="name"]').count() == 0)
        menu = pg.locator('.dt-colsdrop'); css = lambda sel, k: pg.locator(sel).first.evaluate('(e, k) => getComputedStyle(e)[k]', k)
        check('Columns: switches, a black shadow, and its button stays white', menu.locator('.switchrow .sw').count() == menu.locator('input').count() and css('.dt-colsdrop', 'boxShadow') == 'rgb(17, 17, 17) 6px 6px 0px 0px' and css('.dt-colsbtn', 'backgroundColor') == 'rgb(255, 255, 255)', [css('.dt-colsdrop', 'boxShadow'), css('.dt-colsbtn', 'backgroundColor')])
        pg.mouse.move(5, 5); quiet = css('.dt-colsdrop .dt-up', 'opacity'); pg.locator('.dt-colitem').nth(1).hover()
        check('moving a column shows only with the pointer or the focus on its row', quiet == '0' and pg.locator('.dt-colitem').nth(1).locator('.dt-up').evaluate('e => getComputedStyle(e).opacity') == '1', quiet); pg.mouse.move(5, 5)
        shot(pg, 'columns'); pg.keyboard.press('Escape')
        check('Escape closes the menu, and its button says so', pg.locator('.dt-colsbtn').get_attribute('aria-expanded') == 'false' and not pg.locator('.dt-colsdrop').is_visible())
    check('fits the screen', nowide(pg)); shot(pg, 'waitingone', True)

    # 2. Waiting for you
    box = pg.locator('.waitbox')
    check('Waiting for you · 1: who, their city and how long ago', 'waiting for you · 1' in box.inner_text().lower() and clean(box.locator('.waitsay').inner_text()) == 'Marvis Meng wants to connect' and 'Auckland · 1d' in box.inner_text(), box.inner_text())
    box.locator('button', has_text='Accept').click(); wait_until(pg, "document.querySelector('.waitbox').hidden", 8000)
    pg.wait_for_timeout(500)
    check('Accept is sent once, the box goes and the counts follow', len(rpcs(pg, 'connection_accept')) == 1 and texts(pg, '.dt-chip')[1] == 'Connected 5', [rpcs(pg, 'connection_accept'), texts(pg, '.dt-chip')])
    check('the focus goes on to the list', pg.evaluate("!!document.activeElement.closest('.contacts7c')"), focus(pg))
    shot(pg, 'list', True); ctx.close()
    ctx, pg = open_page(b, mock(intros_for_me=INTRO)); box = pg.locator('.waitbox')
    check('a request and an introduction: 2, with the note', 'waiting for you · 2' in box.inner_text().lower() and clean(box.locator('.introrow .waitsay').inner_text()) == 'Frieda Bern introduced you to Kiri Matene' and 'You both book festivals.' in box.inner_text(), box.inner_text())
    shot(pg, 'waiting', True)
    box.locator('.introrow button', has_text='Connect').click(); pg.wait_for_timeout(900)
    dlg = pg.locator('dialog[open] button.btn:not(.ghost)')
    if dlg.count(): dlg.first.click(); pg.wait_for_timeout(700)
    check('Connect: the row says so and isn’t counted any more', 'waiting for you · 1' in box.inner_text().lower() and box.locator('.introrow button', has_text='Connect').count() == 0, box.inner_text())
    ctx.close()

    # 3. The filter
    ctx, pg = open_page(b, mock()); opened(pg)
    check('Filter opens a sheet on a phone, a panel on a computer', pg.evaluate("document.querySelector('.pickbox').matches(':modal')") == SHEET)
    r = pg.locator('.pickbox').bounding_box(); vw, vh = pg.viewport_size['width'], pg.viewport_size['height']
    check('along the bottom, or down the right side', (r['x'] == 0 and abs(r['y'] + r['height'] - vh) < 2 and r['y'] >= 59) if SHEET else (r['width'] == 380 and abs(r['x'] + 380 - vw) < 2 and r['height'] == vh), r)
    if W >= 1100: check('the page makes room for it', pg.locator('.card').bounding_box()['x'] + pg.locator('.card').bounding_box()['width'] <= r['x'], pg.locator('.card').bounding_box())
    if not PHONE: check('beside it: Name, Role, City', heads() == ['Name', 'Role', 'City'] and not pg.locator('.dt-colsbtn').is_visible(), heads())
    lbls = lambda: [x.lower() for x in texts(pg, '.pickbox .pickpart .lbl')]
    check('headings', lbls() == ['how they’re linked', 'city', 'role', 'list', 'events attended'], lbls())
    check('linked, with counts', part(pg, 1) == ['Connected 4', 'On the app 2', 'Not on the app 1'], part(pg, 1))
    check('cities A to Z', part(pg, 2) == ['Auckland 3', 'Buenos Aires 1', 'Los Angeles 1', 'New Orleans 1'], part(pg, 2))
    check('the blocked link', pg.locator('.pickbox a[href="#/contacts/blocked"]').count() == 1 and 'People you’ve blocked' in pg.locator('.pickbox').inner_text())
    check('nothing picked: no Clear', not pg.locator('.pickend .link').is_visible()); shot(pg, 'filter')
    tick(pg, 'kind|connected')
    check('a pick works at once: the list, the chip and the address', asked(pg) == {'kind': ['connected'], 'choices': True} and len(names(pg)) == 4 and texts(pg, '.dt-chip.on') == ['Connected 4'] and hash_(pg) == '#/contacts/connected', [asked(pg), hash_(pg), texts(pg, '.dt-chip.on')])
    check('it moves to the top, and the focus stays where it was', lbls()[0] == 'picked · 1' and part(pg, 1) == ['Connected 4'] and part(pg, 2) == ['On the app 2', 'Not on the app 1'] and focus(pg) == 'kind|on_app', [lbls(), focus(pg)])
    tick(pg, 'city|auckland')
    check('two picks: Filter · 2, and 2 of 7', 'Filter · 2' in texts(pg, '.dt-chip.on') and texts(pg, '.dt-picks')[0].endswith('2 of 7') and texts(pg, '.dt-picks .pick') == ['Connected', 'Auckland'] and names(pg) == ['Ana Ruiz', 'Ted Bern'], [texts(pg, '.dt-chip'), texts(pg, '.dt-picks'), names(pg)])
    check('more than a kind isn’t put in the address', hash_(pg) == '#/contacts', hash_(pg)); shot(pg, 'filterpicked')
    tick(pg, 'city|new orleans')
    check('two cities widen', asked(pg)['city'] == ['Auckland', 'New Orleans'] and names(pg) == ['Ana Ruiz', 'Frieda Bern', 'Ted Bern'], [asked(pg), names(pg)])
    tick(pg, 'on|city|new orleans')
    check('and one can be dropped at the top', names(pg) == ['Ana Ruiz', 'Ted Bern'] and focus(pg) == 'on|city|auckland', [names(pg), focus(pg)])
    pg.locator('.pickend .btn').click(); pg.wait_for_timeout(300)
    check('Done closes it, keeps the picks, and the focus is on Filter', pg.locator('dialog.pickbox[open]').count() == 0 and len(texts(pg, '.pick')) == 2 and 'dt-pickbtn' in pg.evaluate('document.activeElement.className'), focus(pg)); shot(pg, 'picked', True)
    pg.locator('.pick', has_text='Connected').click(); pg.wait_for_timeout(500)
    check('a chip drops its pick', asked(pg) == {'city': ['Auckland'], 'choices': True} and texts(pg, '.pick') == ['Auckland'] and focus(pg).startswith('chip'), [asked(pg), focus(pg)])
    for way in ('cross', 'Escape') + (('dark',) if SHEET else ()):
        opened(pg)
        if way == 'cross': pg.locator('.picktop .iconbtn').click()
        elif way == 'Escape': pg.keyboard.press('Escape')
        else: pg.mouse.click(100, 20)
        pg.wait_for_timeout(200); check(f'{way} closes it', pg.locator('dialog.pickbox[open]').count() == 0 and hash_(pg) == '#/contacts')
    opened(pg); pg.locator('.pickend .link').click(); pg.wait_for_timeout(500)
    check('Clear drops them all and the box stays', asked(pg) == {'choices': True} and len(names(pg)) == 7 and pg.locator('dialog.pickbox[open]').count() == 1 and not pg.locator('.dt-picks').is_visible(), asked(pg))
    tick(pg, f'list|{L2}'); tick(pg, f'attended|{EV}')
    check('a list and an event', names(pg) == ['Ted Bern'] and asked(pg) == {'list': [L2], 'attended': [EV], 'choices': True}, asked(pg))
    check('fits the screen (filter)', nowide(pg))
    # the page opened again: what was picked is still there; an address with a kind is that kind alone
    pg.evaluate("location.hash='#/contacts/lists'"); pg.wait_for_selector('.mylists .listrows, .mylists .ct-nobody'); pg.evaluate("location.hash='#/contacts'"); pg.wait_for_selector('.contacts7c'); pg.wait_for_timeout(700)
    check('back on the page, the picks are kept', texts(pg, '.pick')[0] == 'Venues and bookers' and names(pg) == ['Ted Bern'], texts(pg, '.pick'))
    pg.evaluate("location.hash='#/contacts/not_on_app'"); pg.wait_for_timeout(1200)
    check('an address with a kind is that kind alone', names(pg) == ['Ben Ortiz'] and texts(pg, '.pick') == ['Not on the app'], [names(pg), texts(pg, '.pick')])
    pg.evaluate("location.hash='#/contacts'"); pg.wait_for_timeout(1200)
    check('and #/contacts is everyone again', len(names(pg)) == 7, names(pg))
    # picks stay in the page: nothing for whoever signs in here next
    opened(pg); tick(pg, 'city|new orleans'); pg.keyboard.press('Escape')
    kept = pg.evaluate("JSON.stringify([localStorage, sessionStorage, location.hash]).toLowerCase().includes('orleans')")
    check('what’s picked isn’t written on the device or in the address', not kept)
    ctx.close()

    # 3b. The search
    ctx, pg = open_page(b, mock()); last = lambda: rpcs(pg, 'my_contacts_table')[-1]; chips = lambda: pg.locator('.dt-pickbtn').is_visible()
    check('the search is under the tabs and what waits for you, over the chips', at('.ctabs') < at('.waitbox') < at('.dt-searchwrap') < at('.dt-pickbtn') and pg.locator('.dt-search').get_attribute('placeholder') == 'Search your contacts')
    check('the switch to everyone findable is between the tabs and the rest', at('.ctabs') < at('.peoplescope') < at('.waitbox') and texts(pg, '.peoplescope .segbtn') == ['My contacts', 'Everyone findable'])
    typed(pg, 'venues')
    check('a list’s name: everyone on it, and how many', names(pg) == ['Ben Ortiz', 'Ted Bern'] and clean(pg.locator('.dt-found b').inner_text()) == '2 people for “venues”', [names(pg), texts(pg, '.dt-found')])
    check('the chips and Filter step aside', not chips() and not pg.locator('.dt-picks').is_visible())
    check('and so does what waits for you', not pg.locator('.waitbox').is_visible())
    check('why: the list, unless the Lists column says it', whys(pg) == (['On your list: Venues and bookers'] * 2 if PHONE else []), whys(pg)); shot(pg, 'search')
    if not PHONE:
        pg.click('.dt-colsbtn'); pg.locator('.dt-colitem', has_text='Lists').locator('input').click(); pg.keyboard.press('Escape')
        check('with the Lists column hidden, the row says it', whys(pg) == ['On your list: Venues and bookers'] * 2, whys(pg))
        pg.click('.dt-colsbtn'); pg.locator('.dt-colitem', has_text='Lists').locator('input').click(); pg.keyboard.press('Escape')
    for q, who, want in (('ana@north', 'Ana Ruiz', ['Email: ana@northside.example']), ('kick mic', 'Ben Ortiz', ['In your note: Wants the kick mic back by March.']), ('ana auckland', 'Ana Ruiz', []), ('ana ruiz', 'Ana Ruiz', [])):
        typed(pg, q); check(f'{q}: 1 person, {want or "nothing to say"}', names(pg) == [who] and whys(pg) == want and clean(pg.locator('.dt-found b').inner_text()) == f'1 person for “{q}”', [names(pg), whys(pg), texts(pg, '.dt-found')])
        if q != 'ana ruiz': shot(pg, 'search' + q.split('@')[0].replace(' ', ''))
    pg.locator('.dt-found .btn').click(); pg.wait_for_timeout(500)
    check('Clear: what waits for you is back', pg.locator('.waitbox').is_visible() and 'Marvis Meng' in pg.locator('.waitbox').inner_text())
    check('Clear: everyone, the chips, and the focus in the box', len(names(pg)) == 7 and chips() and not pg.locator('.dt-found').is_visible() and pg.input_value('.dt-search') == '' and focus(pg) == 'dt-search', [names(pg), focus(pg)])
    for q in ('ana@example.com', '+64 21 555 010'):
        typed(pg, q); check(f'the search passes on what was typed: {q}', last()['p_q'] == q, last())
    typed(pg, ''); opened(pg); tick(pg, 'kind|connected'); tick(pg, 'city|auckland')
    if SHEET: pg.keyboard.press('Escape')
    typed(pg, 'venues')
    check('what’s picked is set aside while something’s typed', last()['p_filters'] == {'choices': True} and names(pg) == ['Ben Ortiz', 'Ted Bern'] and not pg.locator('.dt-picks').is_visible() and pg.locator('dialog.pickbox[open]').count() == 0 and focus(pg) == 'dt-search', [last(), names(pg), focus(pg)])
    pg.evaluate("location.hash='#/contacts/lists'"); pg.wait_for_selector('.mylists .listrows, .mylists .ct-nobody'); pg.evaluate("location.hash='#/contacts'"); pg.wait_for_selector('.contacts7c'); pg.wait_for_timeout(900)
    check('back on the page, the words are kept', pg.input_value('.dt-search') == 'venues' and pg.locator('.dt-found').is_visible() and not chips() and not pg.locator('.waitbox').is_visible())
    pg.locator('.dt-found .btn').click(); pg.wait_for_timeout(600)
    check('and is back after Clear', texts(pg, '.pick') == ['Connected', 'Auckland'] and names(pg) == ['Ana Ruiz', 'Ted Bern'] and texts(pg, '.dt-picks')[0].endswith('2 of 7'), [texts(pg, '.dt-picks'), names(pg)])
    typed(pg, 'kiko'); none = pg.locator('.ct-nonefound')
    check('nobody found: the words, and no table, chips or Columns', 'Nobody in your contacts for “kiko”' in none.inner_text() and 'You can search by anything you can see about someone' in none.inner_text() and not chips()
          and not pg.locator('.dt-found').is_visible() and not pg.locator('.dt-colsbtn').is_visible() and pg.locator('.ct-nobody,.dt-empty').count() == 0, pg.locator('.dt').inner_text())
    check('fits the screen (search)', nowide(pg)); shot(pg, 'searchnone')
    none.get_by_role('button', name='Clear').click(); pg.wait_for_timeout(500); check('its Clear works too', len(texts(pg, '.pick')) == 2 and focus(pg) == 'dt-search')
    typed(pg, 'ki/ko & co'); none.get_by_role('link', name='Search the whole app').click(); pg.wait_for_timeout(900)
    check('Search the whole app: the menu’s search, with the same words', hash_(pg).startswith('#/search/') and pg.input_value('main input[type=search]') == 'ki/ko & co', hash_(pg)); ctx.close()
    ctx, pg = open_page(b, mock(my_contact_dates=[{'id': LEO['id'], 'birth_day': 12, 'birth_month': 3}])); typed(pg, '12 march')
    check('found by a birthday: the row says it', names(pg) == ['Leo Park'] and whys(pg) == ['Birthday: 12 March'], [names(pg), whys(pg)]); ctx.close()
    linked = mock(); linked['tables']['offline_contacts'][0]['links'] = [{'label': 'Zulu page', 'url': 'https://www.instagram.com/benbooks'}, {'label': '', 'url': 'https://cellarbeats.example/live'}, {'label': '', 'url': 'https://soundcloud.com/benplays'}, {'label': '', 'url': 'https://instagram.com.fake.example/benfake'}]
    ctx, pg = open_page(b, linked)
    for q, want in (('benbooks', 'Zulu page: instagram.com/benbooks'), ('benplays', 'SoundCloud: soundcloud.com/benplays'), ('cellarbeats', 'Website: cellarbeats.example/live'), ('benfake', 'Website: instagram.com.fake.example/benfake'), ('zulu', 'Zulu page: instagram.com/benbooks')):
        typed(pg, q); check(f'found by a link: which one it is ({q})', names(pg) == ['Ben Ortiz'] and whys(pg) == [want], [names(pg), whys(pg)])
        if q == 'benbooks': shot(pg, 'searchlink')
    why = pg.locator('.dt[data-table="contacts"] .why')
    check('a link can break after each /, and is never cut short', why.locator('wbr').count() == 1 and why.evaluate("e => [e, ...e.querySelectorAll('*')].every(x => getComputedStyle(x).textOverflow !== 'ellipsis' && getComputedStyle(x).whiteSpace !== 'nowrap')"), why.inner_html())
    ctx.close()
    ctx, pg = open_page(b, dict(linked), extra="window.__readFail = { offline_contacts: 9 };"); typed(pg, 'zulu')
    check('the link couldn’t be read: the line has what matched', names(pg) == ['Ben Ortiz'] and whys(pg) == ['Link: Zulu page'], [names(pg), whys(pg)]); ctx.close()
    chat = mock(); chat['tables']['profile_private'].append({'id': TED['id'], 'channels': {'whatsapp': 'ted.books'}, 'card_shows': {}}); ctx, pg = open_page(b, chat); typed(pg, 'ted.books')
    check('found by a WhatsApp username: it says WhatsApp', names(pg) == ['Ted Bern'] and whys(pg) == ['WhatsApp: ted.books'], [names(pg), whys(pg)]); shot(pg, 'searchwhatsapp'); ctx.close()
    ctx, pg = open_page(b, dict(mock(), noFoundText=True)); typed(pg, 'kick mic')
    check('without the words that matched, no line', names(pg) == ['Ben Ortiz'] and whys(pg) == [], whys(pg))
    pg.evaluate("location.hash='#/contacts/connected'"); pg.wait_for_timeout(1200)
    check('an address with a kind isn’t held back by words typed before', pg.input_value('.dt-search') == '' and len(names(pg)) == 4, names(pg)); ctx.close()

    # 4. The last pick wins, whichever answers last: each pick's answer is held back less than the one before it
    ctx, pg = open_page(b, mock())
    opened(pg)
    pg.evaluate("""async () => { for (const [k, ms] of [['kind|connected', 1500], ['city|auckland', 900], ['role|booker', 50]]) {
        window.__rpcSlow = { my_contacts_table: ms }; document.querySelector(`.pickbox [data-pick="${k}"]`).click(); await new Promise(r => setTimeout(r, 60)); } }""")
    won = lambda: names(pg) == ['Ted Bern'] and len(texts(pg, '.pick')) == 3 and texts(pg, '.dt-picks')[0].endswith('1 of 7')
    pg.wait_for_timeout(300); check('three quick picks: all three count, and the list is theirs', won(), [names(pg), texts(pg, '.dt-picks')])
    pg.wait_for_timeout(2000); check('and still is once the earlier ones have answered', won() and pg.locator('.couldnt').count() == 0, [names(pg), texts(pg, '.dt-picks')])
    ctx.close()

    # 4b. What one member picked and typed isn't there for the next to sign in on this page
    ctx, pg = open_page(b, mock())
    into = lambda who: (pg.evaluate("w => { const S = window.__MOCK; S.session = null; window.__authCb('SIGNED_OUT', null); S.session = { user: { id: w, email: w + '@example.com' } }; window.__authCb('SIGNED_IN', S.session); location.hash = '#/home'; }", who),
                        pg.wait_for_timeout(900), pg.evaluate("location.hash = '#/contacts'"), wait_until(pg, "document.querySelector('.contacts7c .dt')"), pg.wait_for_timeout(900))
    pg.evaluate("window.__samePage = 1"); opened(pg); tick(pg, 'city|auckland'); pg.keyboard.press('Escape'); typed(pg, 'booker')
    into(ANA['id']); last = (rpcs(pg, 'my_contacts_table') or [{}])[-1]
    check('the next member starts with nothing picked or typed', pg.evaluate('window.__samePage') == 1 and pg.input_value('.dt-search') == '' and texts(pg, '.pick') == [] and not last['p_q'] and last['p_filters'] == {'choices': True} and names(pg) == ['Tim Bern'], [last, names(pg), pg.input_value('.dt-search')])
    into('u1'); check('and the first finds theirs again', pg.input_value('.dt-search') == 'booker', pg.input_value('.dt-search')); ctx.close()

    # 4c. Nobody who isn't shown can be acted on: people ticked, then the list goes
    FAIL = "window.__rpcFailIf = f => f === 'my_contacts_table'"
    unbarred = lambda: not pg.locator('.dt-bar').is_visible() and pg.locator('.dt-bar button').count() == 0
    for how, go in (('a pick', lambda: pg.locator('.dt-chip[data-status="connected"]').click()), ('a search', lambda: pg.fill('.dt-search', 'bern')), ('a sort', lambda: pg.locator('.dt-phonesort select').select_option('city:asc') if PHONE else pg.click('.dt-sort[data-sort="city"]'))):
        ctx, pg = open_page(b, mock())
        for n in (ANA, TED): pg.locator(f'.dt [data-id="{n["id"]}"] .dt-tick').check()
        check(f'two ticked: the bar ({how})', '2 selected' in pg.locator('.dt-bar').inner_text())
        pg.evaluate(FAIL); go(); wait_until(pg, "document.querySelector('.dt-body .couldnt')", 30000)
        check(f'{how} that couldn’t be read: nobody is selected, and the bar has gone', unbarred(), pg.locator('.dt-bar').inner_text())
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.dt-body .couldnt button').click(); wait_until(pg, "document.querySelector('.dt [data-id]')")
        check(f'nor once Try again has read them ({how})', unbarred() and pg.locator('.dt-tick:checked').count() == 0); ctx.close()
    ctx, pg = open_page(b, mock())
    for n in (ANA, TED): pg.locator(f'.dt [data-id="{n["id"]}"] .dt-tick').check()
    pg.evaluate("window.__rpcSlow = { my_contacts_table: 2500 }"); pg.locator('.dt-chip[data-status="connected"]').click(); pg.wait_for_timeout(200)
    check('a pick unticks everyone at once, before its answer', len(names(pg)) == 7 and unbarred() and pg.locator('.dt-tick:checked').count() == 0 and pg.locator('.dt .picked').count() == 0, pg.locator('.dt-bar').inner_text()); ctx.close()
    # what was done to them is over: the bar is gone at once, whether the list is then slow or can't be read
    for how, then in (('is slow', "window.__rpcSlow = { my_contacts_table: 4000 }"), ('can’t be read', FAIL)):
        ctx, pg = open_page(b, mock())
        for n in (ANA, TED): pg.locator(f'.dt [data-id="{n["id"]}"] .dt-tick').check()
        pg.locator('.dt-bar [data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
        pg.locator('dialog.picklist[open] .owneropt', has_text='Venues').first.click(); pg.evaluate(then); pg.click('dialog.picklist[open] button[type="submit"]')
        if then == FAIL: wait_until(pg, "document.querySelector('.dt-body .couldnt')", 30000)
        else: pg.wait_for_timeout(700)
        check(f'put on a list, and the list after it {how}: nobody is selected, and the bar has gone', unbarred() and len(rpcs(pg, 'list_add')) == 1, [pg.locator('.dt-bar').inner_text(), rpcs(pg, 'list_add')]); ctx.close()
    ctx, pg = open_page(b, mock())
    for n in (ANA, TED): pg.locator(f'.dt [data-id="{n["id"]}"] .dt-tick').check()
    typed(pg, 'ana'); check('a search keeps only the ticks of who it shows', '1 selected' in pg.locator('.dt-bar').inner_text(), pg.locator('.dt-bar').inner_text()); ctx.close()

    # 5. Nobody yet, and what couldn't be read
    ctx, pg = open_page(b, nobody())
    check('nobody yet: the words, and Add someone once', [clean(x) for x in pg.locator('.ct-nobody p').all_inner_texts()] == ['Nobody here yet.', 'People you connect with show up here. You can add people who aren’t on the app too.']
          and pg.locator('.ct-nobody a.btn[href="#/person/new"]').is_visible() and not pg.locator('.addone').is_visible() and not pg.locator('.dt-chips').first.is_visible() and not pg.locator('.dt-search').is_visible())
    gap = pg.locator('.ct-nobody p').first.bounding_box()['y'] - sum(pg.locator('.ctabs').bounding_box()[k] for k in ('y', 'height'))
    check('the words 22px under the tabs, and the switch under Add someone', abs(gap - 22) < 1 and pg.locator('.peoplescope:visible').count() == 1 and at('.ct-nobody .btn') < at('.ct-nobody .peoplescope'), gap)
    shot(pg, 'nobody'); ctx.close()
    ctx, pg = open_page(b, mock(), extra='window.__rpcFailIf=f=>["my_contacts_table","my_requests"].includes(f);')
    wait_until(pg, "document.querySelector('.dt-body .couldnt')", 30000)
    check('the list couldn’t be read: says so, never that it’s empty', 'Couldn’t load this' in pg.locator('.dt-body').inner_text() and pg.locator('.ct-nobody,.dt-empty').count() == 0 and texts(pg, '.dt-chip')[:2] == ['All', 'Connected'], pg.locator('.dt').inner_text())
    pg.set_viewport_size({'width': 1280 if PHONE else 390, 'height': 844}); pg.wait_for_timeout(300)
    check('nor once the screen has been turned', pg.locator('.dt-body .couldnt').count() == 1 and pg.locator('.ct-nobody').count() == 0, pg.locator('.dt-body').inner_text()); pg.set_viewport_size({'width': W, 'height': 844 if PHONE else 832}); pg.wait_for_timeout(300)
    check('and that nothing’s been lost, in the search page’s box', all('Nothing’s been lost.' in x for x in texts(pg, '.searchbox')) and pg.locator('.searchbox').count() == 2, texts(pg, '.searchbox'))
    check('nor could the requests: the box says so', 'Couldn’t load this' in pg.locator('.waitbox').inner_text()); shot(pg, 'failed')
    pg.evaluate('window.__rpcFailIf=null')
    pg.locator('.waitbox .couldnt button').click(); pg.locator('.dt-body .couldnt button').click(); pg.wait_for_timeout(1200)
    check('Try again reads them', len(names(pg)) == 7 and 'Marvis Meng' in pg.locator('.waitbox').inner_text() and pg.locator('.couldnt').count() == 0, names(pg))
    ctx.close()

    # 6. Birthdays was a tab: its addresses open People
    for old in ('#/contacts/dates', '#/contacts/dates/2027-01'):
        ctx, pg = open_page(b, mock(), old)
        check(f'{old} opens People', hash_(pg) == '#/contacts' and pg.locator('.ctabs .on').inner_text() == 'People', hash_(pg)); ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
