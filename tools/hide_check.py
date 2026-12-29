# New-look 58 part 1: hide someone in your contacts and bring them back, and disconnect.
#  - the "…" menu on a person's page (connected, saved, not on the app, no longer on the app, name only): a sheet along
#    the bottom on a phone, a box under its button on a computer; which rows each has
#  - hide: what is sent, the pop-up after with Undo and Done, tried again before giving up, nothing claimed when it fails
#  - Contacts: hidden people leave the list, the counts and the choices, and show with the Hidden choice; Birthdays too
#  - disconnect: the app's own pop-up, what is sent, a failure keeps it open, the page after, someone you can't look up after
#  - Save to phone is a button; a hidden person who asks to connect still waits at the top of Contacts
# python3 tools/hide_check.py [width]   FS_SHOTS=<folder> also saves a picture of each state
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE, SHOTS = W < 600, os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(info)[:500]))
    if not ok: errs.append(name)
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
TED, CY, NIA, GONE, OLI, EV = U(11), U(12), U(13), U(14), U(41), U(80)
person = lambda i, h, f, l, **k: {'id': i, 'handle': h, 'first_name': f, 'last_name': l, 'city': 'Lima', 'interests': [], 'deleting_at': None, 'avatar_path': None, **k}
def mock():
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
        'names': [{'id': NIA, 'first_name': 'Nia', 'last_name': 'Vale', 'avatar_path': None}],
        'tables': {'profiles': [person('u1', 'timbern', 'Tim', 'Zed', about={}, locale='en', searchable=True), person(TED, 'ted', 'Ted', 'Bern', roles='Booker', email='ted@example.com'),
                                person(CY, 'cy', 'Cy', 'Moro', roles='Writer')],
                   'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}, {'id': TED, 'channels': {'whatsapp': '+1 310 555 0100'}, 'card_shows': {'email': False}}],
                   'events': [{'id': EV, 'host_id': 'u1', 'title': 'Listening night', 'starts_at': '2026-11-20T08:00:00Z', 'timezone': 'Pacific/Auckland', 'city': 'Lima',
                               'links': [], 'translations': {}, 'partners': [], 'visibility': 'members', 'cancelled': False}],
                   'rsvps': [], 'event_organizers': [], 'event_series': [], 'series_regulars': [], 'my_log_events': [], 'work_emails': [], 'businesses': [],
                   'business_members': [], 'business_follows': [], 'conversations': [], 'conversation_links': [], 'lists': [], 'list_members': [], 'contact_records': [],
                   'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': TED, 'status': 'accepted', 'source': 'app', 'created_at': '2026-09-01T00:00:00Z', 'accepted_at': '2026-09-01T00:00:00Z'},
                                   {'id': 'c2', 'requester': 'u1', 'addressee': GONE, 'status': 'accepted', 'source': 'app', 'created_at': '2026-09-01T00:00:00Z', 'accepted_at': '2026-09-01T00:00:00Z'}],
                   'saved_contacts': [{'owner': 'u1', 'member': m, 'source': 'search', 'created_at': '2026-10-01T00:00:00Z', 'removed_at': None} for m in (CY, NIA)],
                   'offline_contacts': [{'id': OLI, 'owner': 'u1', 'name': 'Olga Petrova', 'company': 'Radio Sur', 'roles': '', 'email': '', 'notes': '', 'links': [], 'created_at': '2026-11-01T00:00:00Z'}],
                   'contact_notes': [{'owner': 'u1', 'contact': i, 'how_met': 'At the record fair', 'note': None} for i in (TED, NIA)],
                   'contact_tags': [{'owner': 'u1', 'contact': i, 'tag': 'vinyl'} for i in (TED, NIA)],
                   'met_at': [{'id': 'm1', 'owner': 'u1', 'member_id': NIA, 'offline_id': None, 'event_id': EV, 'log_event_id': None}],
                   'former_contacts': [{'id': 'f1', 'owner': 'u1', 'business_id': None, 'member': GONE, 'name': 'Zed Former'}]},
        'rpc': {'am_i_admin': False, 'can_i_manage_event': False, 'events_together': [], 'former_members': [GONE], 'my_signup': None, 'intros_for_me': [],
                'my_contact_tag_names': ['vinyl'], 'find_member': [], 'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
MENU, POP = 'main details.sheetmenu', 'dialog.persondlg'
# the line after hiding names the filter and its choice: they must be the words Contacts shows, in every language
for lang in ('en', 'ja', 'es-419'):
    d = json.load(open(f'docs/app/i18n/{lang}.json', encoding='utf-8'))
    want = [d['ct.f_linked'], d['ct.hidden_n'].replace('{count}', '').strip(), d['contacts.heading']]
    check(f'{lang}: the line after hiding uses the words on the filter', all(w in d[k] for w in want for k in ('member.hidden_connected', 'member.hidden_saved', 'member.hidden_off_app')), want)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    pages = []
    def open_page(hsh, change=None):
        m = mock()
        if change: change(m)
        c = b.new_context(viewport={'width': W, 'height': 844 if PHONE else 900}); pages.append(c)
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.on('dialog', lambda d: (errs.append('a browser pop-up: ' + d.message), d.accept()))
        pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main h1', timeout=8000); pg.wait_for_timeout(900)
        return pg
    def shot(pg, name):
        if SHOTS: pg.screenshot(path=os.path.join(SHOTS, f'{name}-{W}.png'))
    def rpcs(pg, fn): return [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    def rows(pg): return [[x.strip() for x in t.split('\n') if x.strip()] for t in pg.locator(MENU + ' [role=menuitem]').all_inner_texts()]
    def menu(pg): pg.locator(MENU + ' > summary').click(); pg.wait_for_timeout(250)
    def press(pg, text, wait=700): pg.locator(MENU + ' [role=menuitem]', has_text=text).click(); pg.wait_for_timeout(wait)
    text = lambda pg, sel: pg.locator(sel).inner_text()
    nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
    names = lambda pg: sorted(x.strip() for x in pg.locator('.dt .ct-who strong').all_inner_texts())
    hide_args = lambda m=None, o=None, on=True: {'p_member': m, 'p_offline': o, 'p_on': on}

    # 1. a connection's menu, as drawn
    pg = open_page('#/m/ted')
    menu(pg); shot(pg, '1-menu-connected')
    check('connected: the two rows and their lines', rows(pg) == [['Hide from my contacts'], ['Disconnect', 'Ted isn’t told']], rows(pg))
    box = pg.locator(MENU + ' .menu-pop').bounding_box()
    if PHONE: check('phone: along the bottom, full width, headed by the name', abs(box['y'] + box['height'] - 844) < 2 and box['width'] == W and 'Ted Bern' in text(pg, MENU + ' .menu-pop'), box)
    else: check('computer: a 340 box under its button, no heading', box['width'] == 340 and not pg.locator(MENU + ' .sheettop').is_visible(), box)
    check('nothing sticks out sideways', nowide(pg) and box['x'] >= 0 and box['x'] + box['width'] <= W, box)
    if PHONE: pg.locator(MENU + ' .sheettop button').click()
    else: pg.keyboard.press('Escape')
    pg.wait_for_timeout(200); check('it closes', pg.locator(MENU).get_attribute('open') is None)
    if PHONE:
        menu(pg); pg.mouse.click(150, 60); pg.wait_for_timeout(200); check('a tap on the dark part closes it', pg.locator(MENU).get_attribute('open') is None and '/m/ted' in pg.url)
    sp = pg.locator('main .actions .savephone')
    check('Save to phone is a button', sp.count() == 1 and sp.inner_text() == 'Save to phone')
    with pg.expect_download() as d: sp.click()
    check('Save to phone gives their card', d.value.suggested_filename.endswith('.vcf'), d.value.suggested_filename)

    # 2. hide: one failure is tried again; two and the menu says so and claims nothing
    pg.evaluate("window.__n = 0; window.__rpcFailIf = n => n === 'contact_hide' && ++window.__n < 9"); menu(pg); press(pg, 'Hide from', 5000)
    check('hide that never gets through: said in the open menu, nothing claimed', pg.locator(MENU + ' .warn').is_visible() and pg.locator(POP).count() == 0 and not pg.evaluate('window.__MOCK.tables.contact_records.length'), text(pg, 'main')[:200])
    check('it was tried again before giving up', pg.evaluate('window.__n') > 1)
    pg.evaluate("window.__n = 0; window.__rpcFailIf = n => n === 'contact_hide' && ++window.__n < 2"); press(pg, 'Hide from', 2500)
    check('hide sends the person and on', rpcs(pg, 'contact_hide')[-1] == hide_args(TED), rpcs(pg, 'contact_hide'))
    check('after hiding a connection, as drawn', text(pg, POP + ' h2') == 'Ted’s hidden' and 'You’re still connected, and Ted isn’t told. To find Ted again, pick Hidden under How they’re linked, in Contacts.' in text(pg, POP)
          and pg.locator(POP + ' .btns button').all_inner_texts() == ['Undo', 'Done'], text(pg, POP))
    shot(pg, '2-after-hiding')
    pg.evaluate("window.__n = 0; window.__rpcFailIf = n => n === 'contact_hide' && ++window.__n < 9"); pg.locator(POP + ' button', has_text='Undo').click(); pg.wait_for_timeout(5000)
    check('Undo that fails: the pop-up stays and says so', pg.locator(POP).count() == 1 and pg.locator(POP + ' .warn').is_visible())
    pg.evaluate('window.__rpcFailIf = null'); pg.locator(POP + ' button', has_text='Undo').click(); pg.wait_for_timeout(1500)
    check('Undo brings them back and opens the menu again', rpcs(pg, 'contact_hide')[-1] == hide_args(TED, on=False) and pg.locator(POP).count() == 0
          and pg.locator(MENU).get_attribute('open') is not None and rows(pg)[0][0] == 'Hide from my contacts', rows(pg))
    press(pg, 'Hide from'); pg.locator(POP + ' button', has_text='Done').click(); pg.wait_for_timeout(1500)

    # 3. Contacts: out of the list and counts, there with the Hidden choice
    check('Done opens Contacts without them', pg.evaluate('location.hash').startswith('#/contacts') and 'Ted Bern' not in names(pg) and 'Cy Moro' in names(pg), names(pg))
    check('the counts leave them out', pg.locator('.dt-chip').all_inner_texts()[:4] == ['All 3', 'Connected 0', 'On the app 1', 'Not on the app 2'], pg.locator('.dt-chip').all_inner_texts())
    pg.locator('.dt button', has_text='How they’re linked').first.click(); pg.wait_for_timeout(250); shot(pg, '4-hidden-choice')
    opt = pg.get_by_text('Hidden 1', exact=True).first
    check('the Hidden choice has its count', opt.is_visible())
    opt.click(); pg.wait_for_timeout(900); shot(pg, '5-hidden-result')
    check('picked: only hidden people', names(pg) == ['Ted Bern'], names(pg))
    check('picked: the counts above stay those of the whole list', pg.locator('.dt-chip').all_inner_texts()[:4] == ['All 3', 'Connected 0', 'On the app 1', 'Not on the app 2'], pg.locator('.dt-chip').all_inner_texts())
    pg.locator('.dt .ct-who a', has_text='Ted Bern').first.click(); pg.wait_for_timeout(1200)

    # 4. a hidden person's page still opens, and its menu brings them back
    check('their page still opens', 'Ted Bern' in text(pg, 'main h1'))
    menu(pg); shot(pg, '3-menu-hidden')
    check('hidden: the row brings them back', rows(pg)[0] == ['Show in my contacts', 'You’ve hidden Ted'], rows(pg))
    press(pg, 'Show in my'); check('brought back, and said', rpcs(pg, 'contact_hide')[-1] == hide_args(TED, on=False) and 'Ted’s back in your contacts.' in text(pg, 'body'))
    menu(pg); check('and the menu hides again', rows(pg)[0][0] == 'Hide from my contacts'); pg.keyboard.press('Escape')

    # 5. disconnect: Cancel does nothing; a failure keeps it open; then the page after
    menu(pg); press(pg, 'Disconnect', 300); pg.mouse.move(2, 2); pg.wait_for_timeout(200); shot(pg, '6-disconnect')
    dl, xb, hb = [pg.locator(POP + s).bounding_box() for s in ('', ' .dlgx', ' h2')]
    check('the pop-up sits as the menu does: a sheet on a phone, 120 down on a computer', abs(dl['y'] + dl['height'] - 844) < 2 and dl['width'] == W if PHONE else dl['y'] == 120, dl)
    check('its title is level with the X', xb['height'] == 40 and abs(xb['y'] + 20 - hb['y'] - hb['height'] / 2) < 1, (xb, hb))
    lines = ['Ted isn’t told.', 'You won’t see each other’s contact details any more.', 'You stay in each other’s contacts as not connected, and you keep your notes.', 'Either of you can ask to connect again.']
    check('the pop-up, as drawn', text(pg, POP + ' h2') == 'Disconnect from Ted?' and pg.locator(POP + ' .say li').all_inner_texts() == lines
          and pg.locator(POP + ' .btns button').all_inner_texts() == ['Cancel', 'Disconnect'], text(pg, POP))
    pg.locator(POP + ' button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel sends nothing', not rpcs(pg, 'connection_remove') and pg.locator(POP).count() == 0)
    menu(pg); press(pg, 'Disconnect', 300)
    pg.evaluate("window.__n = 0; window.__rpcFailIf = n => n === 'connection_remove' && ++window.__n < 9"); pg.locator(POP + ' .btns button', has_text='Disconnect').click(); pg.wait_for_timeout(5000)
    check('a disconnect that never gets through: tried again, still open, nothing claimed', pg.evaluate('window.__n') > 1 and text(pg, POP + ' h2') == 'Disconnect from Ted?' and pg.locator(POP + ' .warn').is_visible()
          and pg.evaluate("window.__MOCK.tables.connections.some(c => c.id === 'c1')"))
    pg.evaluate('window.__rpcFailIf = null'); pg.locator(POP + ' .btns button', has_text='Disconnect').click(); pg.wait_for_timeout(1500)
    check('disconnect sends the connection', rpcs(pg, 'connection_remove')[-1] == {'p_connection': 'c1'}, rpcs(pg, 'connection_remove'))
    check('after, as drawn', text(pg, POP + ' h2') == 'You’ve disconnected' and 'Ted’s still in your contacts, as not connected.' in text(pg, POP) and pg.locator(POP + ' .btns button').all_inner_texts() == ['Done'], text(pg, POP))
    shot(pg, '7-after-disconnect')
    pg.locator(POP + ' .dlgx').click(); pg.wait_for_timeout(300); main = text(pg, 'main')
    shot(pg, '8-page-after-disconnect')
    check('the page after: saved, what you wrote, Connect, no details', 'In your contacts' in main and 'At the record fair' in main and 'vinyl' in main and pg.locator('main button', has_text='Connect').count() >= 1 and '310 555' not in main, main)
    pg.locator('main button', has_text='Connect').first.click(); pg.wait_for_timeout(700)
    check('asking again works straight away', rpcs(pg, 'connect_request') and rpcs(pg, 'connect_request')[-1]['p_member'] == TED, rpcs(pg, 'connect_request'))
    pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1200)
    check('nobody hidden now: the choice is still there while it is picked', names(pg) == [], names(pg))
    pg.locator('.dt button', has_text='How they’re linked').first.click(); pg.wait_for_timeout(250); pg.get_by_text('Any', exact=True).locator('visible=true').first.click(); pg.wait_for_timeout(900)
    check('and gone once it is not', pg.locator('.dt button', has_text='How they’re linked').locator('visible=true').count() == 0)
    check('still in Contacts', 'Ted Bern' in names(pg), names(pg))

    # 5b. the connection on the page had already ended: say so only if you aren't connected again since
    for again in (True, False):
        pg = open_page('#/m/ted'); menu(pg); press(pg, 'Disconnect', 300)
        pg.evaluate("a => { const T = window.__MOCK.tables, c = T.connections.find(x => x.id === 'c1'); if (a) c.id = 'c7'; else T.connections = T.connections.filter(x => x !== c); }", again)
        pg.locator(POP + ' .btns button', has_text='Disconnect').click(); pg.wait_for_timeout(1500)
        if again: check('connected again since: the page loads again and claims nothing', pg.locator(POP).count() == 0 and 'Connected' in text(pg, 'main .status') and pg.evaluate("window.__MOCK.tables.connections.some(c => c.id === 'c7')"), text(pg, 'main')[:200])
        else: check('already ended: said as usual', pg.locator(POP).count() == 1 and text(pg, POP + ' h2') == 'You’ve disconnected')

    # 6. saved, not connected; typed in; no longer on the app; name only
    pg = open_page('#/m/cy'); menu(pg); shot(pg, '1-menu-saved')
    check('saved: hide, and take out of contacts', [r[0] for r in rows(pg)] == ['Hide from my contacts', 'Remove from contacts'], rows(pg))
    if not PHONE:
        x = pg.locator(MENU + ' .menu-pop').bounding_box()['x']; check('the box starts inside the card', x >= pg.locator('main section').first.bounding_box()['x'], x)
    check('saved: no Save to phone', pg.locator('main .savephone').count() == 0)
    press(pg, 'Hide from'); check('saved: the words after', 'Cy isn’t told. To find Cy again, pick Hidden under How they’re linked, in Contacts.' in text(pg, POP) and 'connected' not in text(pg, POP), text(pg, POP))
    pg = open_page('#/person/' + OLI); menu(pg); shot(pg, '1-menu-not-on-app')
    check('not on the app: one row, by their whole name', rows(pg) == [['Hide from my contacts']] and nowide(pg), rows(pg))
    press(pg, 'Hide from'); check('not on the app: sent and said', rpcs(pg, 'contact_hide') == [hide_args(o=OLI)] and text(pg, POP + ' h2') == 'Olga Petrova’s hidden' and 'To find Olga Petrova again, pick Hidden under How they’re linked, in Contacts.' in text(pg, POP) and 'told' not in text(pg, POP), text(pg, POP))
    pg.locator(POP + ' .dlgx').click(); pg.wait_for_timeout(900); menu(pg)
    check('X: the page again, with the row that brings them back', rows(pg)[0][0] == 'Show in my contacts', rows(pg))
    pg = open_page('#/m/' + GONE); menu(pg)
    check('no longer on the app: only hide', rows(pg) == [['Hide from my contacts']], rows(pg))
    press(pg, 'Hide from'); check('no longer on the app: sent', rpcs(pg, 'contact_hide') == [hide_args(GONE)] and 'told' not in text(pg, POP), text(pg, POP))
    pg = open_page('#/m/' + NIA); main = text(pg, 'main'); shot(pg, '8-page-name-only')
    check('someone you can’t look up, in your contacts: name and what you wrote', all(x in main for x in ('Nia Vale', 'In your contacts', 'At the record fair', 'vinyl', 'Listening night')) and 'Lima' not in main, main)
    check('your words are under Just for you', main.upper().index('JUST FOR YOU') < main.index('At the record fair'), main)
    menu(pg); check('and the same menu', [r[0] for r in rows(pg)] == ['Hide from my contacts', 'Remove from contacts'], rows(pg)); pg.keyboard.press('Escape')
    pg.locator('main .actions button', has_text='Connect').click(); pg.wait_for_timeout(900)
    check('and Connect', rpcs(pg, 'connect_request')[-1:] and rpcs(pg, 'connect_request')[-1]['p_member'] == NIA, rpcs(pg, 'connect_request'))
    pg = open_page('#/m/' + NIA, lambda m: m['tables'].update(saved_contacts=[]))
    check('not in your contacts: the name only, no menu', 'Nia Vale' in text(pg, 'main') and 'record fair' not in text(pg, 'main') and pg.locator(MENU).count() == 0)

    # 7. hidden and asking to connect: still waiting at the top of Contacts
    pg = open_page('#/contacts', lambda m: (m['tables']['connections'].append({'id': 'c9', 'requester': CY, 'addressee': 'u1', 'status': 'pending', 'source': 'app', 'created_at': '2026-12-01T00:00:00Z'}),
                                           m['tables']['contact_records'].append({'id': 'r1', 'owner': 'u1', 'member': CY, 'offline_id': None, 'hidden_at': '2026-12-02T00:00:00Z'})))
    check('a hidden person’s request still shows', pg.locator('.reqrow', has_text='Cy Moro').count() == 1 and 'Cy Moro' not in names(pg), names(pg))
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
