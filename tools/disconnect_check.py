# New-look 58 part 1: the "…" menu on a person's page, and disconnect.
#  - the menu (connected, saved, name only): a sheet along the bottom on a phone, a box under its button on a computer;
#    which rows each has; none where there is nothing to do (typed in, no longer on the app)
#  - disconnect: the app's own pop-up, what is sent, a failure keeps it open, the page after, someone you can't look up after
#  - Save to phone is a button
# python3 tools/disconnect_check.py [width]   FS_SHOTS=<folder> also saves a picture of each state
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
from fake_audio import FAKE, ON, PLAYED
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
                   'business_members': [], 'business_follows': [], 'conversations': [], 'conversation_links': [], 'lists': [], 'list_members': [],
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
# Block is in everyone's menu (new-look 58 part 2; Personmenu and Notconnected_phoneblocked)
BLOCK = lambda name: ['Block ' + name, name + ' can’t connect with you']
REPORT = lambda name: ['Report ' + name, 'Tell Familiar Strangers about a problem']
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

    # 1. a connection's menu, as drawn
    pg = open_page('#/m/ted')
    menu(pg); shot(pg, '1-menu-connected')
    check('connected: the Ext ID, Disconnect and its line, then Block and Report', rows(pg) == [['Change the Ext ID', 'Only you see it'], ['Disconnect', 'Ted isn’t told'], BLOCK('Ted'), REPORT('Ted')], rows(pg))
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

    # with sound on, the Done after a disconnect is silent
    quiet = open_page('#/m/ted', lambda m: m.update(sounds={'u1': ON})); quiet.evaluate(FAKE); menu(quiet); press(quiet, 'Disconnect', 300)
    quiet.locator(POP + ' .btns button', has_text='Disconnect').click(); quiet.wait_for_timeout(1500)
    quiet.locator(POP + ' .btns button', has_text='Done').click(); quiet.wait_for_timeout(500)
    check('Done after a disconnect is silent, with sound on', quiet.locator(POP).count() == 0 and quiet.evaluate(PLAYED) == 0, quiet.evaluate(PLAYED)); quiet.context.close()

    # 2. disconnect: Cancel does nothing; a failure keeps it open; then the page after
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
    pg.locator('#tab-notes').click(); notes = text(pg, 'main').lower(); pg.locator('#tab-about').click()
    check('the page after: saved, what you wrote, Ask to connect, no details', 'In your contacts' in main and 'At the record fair' in main and 'vinyl' in notes and pg.locator('main').get_by_role('button', name='Ask to connect', exact=True).count() >= 1 and '310 555' not in main, main)
    pg.locator('main').get_by_role('button', name='Ask to connect', exact=True).first.click(); pg.wait_for_timeout(700)
    check('asking again works straight away', rpcs(pg, 'connect_request') and rpcs(pg, 'connect_request')[-1]['p_member'] == TED, rpcs(pg, 'connect_request'))
    pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1200)
    check('still in Contacts', 'Ted Bern' in names(pg), names(pg))

    # 3. the connection on the page had already ended: say so only if you aren't connected again since
    for again in (True, False):
        pg = open_page('#/m/ted'); menu(pg); press(pg, 'Disconnect', 300)
        pg.evaluate("a => { const T = window.__MOCK.tables, c = T.connections.find(x => x.id === 'c1'); if (a) c.id = 'c7'; else T.connections = T.connections.filter(x => x !== c); }", again)
        pg.locator(POP + ' .btns button', has_text='Disconnect').click(); pg.wait_for_timeout(1500)
        if again: check('connected again since: the page loads again and claims nothing', pg.locator(POP).count() == 0 and 'Connected' in text(pg, 'main .linked') and pg.evaluate("window.__MOCK.tables.connections.some(c => c.id === 'c7')"), text(pg, 'main')[:200])
        else: check('already ended: said as usual', pg.locator(POP).count() == 1 and text(pg, POP + ' h2') == 'You’ve disconnected')

    # 4. saved, not connected; typed in; no longer on the app; name only
    pg = open_page('#/m/cy'); menu(pg); shot(pg, '1-menu-saved')
    check('saved: take out of contacts, then Block and Report', rows(pg) == [['Change the Ext ID', 'Only you see it'], ['Remove from contacts'], BLOCK('Cy'), REPORT('Cy')], rows(pg))
    if not PHONE:
        x = pg.locator(MENU + ' .menu-pop').bounding_box()['x']; check('the box starts inside the card', x >= pg.locator('main section').first.bounding_box()['x'], x)
    check('saved: no Save to phone', pg.locator('main .savephone').count() == 0)
    press(pg, 'Remove from'); menu(pg); check('saved: taken out, and only the Ext ID, Block and Report are left in the menu', rpcs(pg, 'contact_unsave') == [{'p_member': CY}] and rows(pg) == [['Change the Ext ID', 'Only you see it'], BLOCK('Cy'), REPORT('Cy')], rpcs(pg, 'contact_unsave'))
    pg = open_page('#/person/' + OLI); check('not on the app: no menu', 'Olga Petrova' in text(pg, 'main h1') and pg.locator(MENU).count() == 0 and nowide(pg))
    pg = open_page('#/m/' + GONE); check('no longer on the app: no menu', 'Zed Former' in text(pg, 'main h1') and pg.locator(MENU).count() == 0)
    pg = open_page('#/m/' + NIA); main = text(pg, 'main'); shot(pg, '8-page-name-only'); pg.locator('#tab-notes').click(); notes = text(pg, 'main').lower(); pg.locator('#tab-about').click()
    check('someone you can’t look up, in your contacts: name and what you wrote', all(x in main for x in ('Nia Vale', 'In your contacts', 'At the record fair', 'Listening night')) and 'vinyl' in notes and 'Lima' not in main, main)
    check('your words are under How you might know each other', main.upper().index('HOW YOU MIGHT KNOW') < main.index('At the record fair'), main)
    menu(pg); check('and the same menu', rows(pg) == [['Change the Ext ID', 'Only you see it'], ['Remove from contacts'], BLOCK('Nia'), REPORT('Nia')], rows(pg)); pg.keyboard.press('Escape')
    pg.locator('main .actions').get_by_role('button', name='Ask to connect', exact=True).click(); pg.wait_for_timeout(900)
    check('and Ask to connect', rpcs(pg, 'connect_request')[-1:] and rpcs(pg, 'connect_request')[-1]['p_member'] == NIA, rpcs(pg, 'connect_request'))
    pg = open_page('#/m/' + NIA, lambda m: m['tables'].update(saved_contacts=[]))
    menu(pg); check('not in your contacts: the name only, and only the Ext ID, Block and Report in the menu', 'Nia Vale' in text(pg, 'main') and 'record fair' not in text(pg, 'main') and rows(pg) == [['Change the Ext ID', 'Only you see it'], BLOCK('Nia'), REPORT('Nia')], rows(pg))

    # 5. the member who opened the pop-up goes: it closes, nothing more is sent or said
    OUT = "window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"
    IN = "window.__MOCK.session = {user: {id: 'u9', email: 'ann@post.example'}}; window.__authCb('SIGNED_IN', window.__MOCK.session);"
    LEAVES = (('signed out in another tab', OUT), ('another member signed in', IN), ('signed out, then another member signed in', OUT + IN))
    quiet = lambda pg: pg.locator('dialog[open], .flash').count() == 0
    for how, js in LEAVES:
        pg = open_page('#/m/ted'); menu(pg); press(pg, 'Disconnect', 600); pg.evaluate(js); pg.wait_for_timeout(400); check(how + ': the question goes', quiet(pg) and not rpcs(pg, 'connection_remove'))
        pg = open_page('#/m/ted'); menu(pg); press(pg, 'Disconnect', 600); pg.evaluate("window.__rpcFailIf = n => n === 'connection_remove'"); pg.locator(POP + ' .btns button', has_text='Disconnect').click(); pg.wait_for_timeout(150); pg.evaluate(js + 'window.__rpcFailIf = null;'); pg.wait_for_timeout(2600)
        check(how + ' between two tries: not tried again, and nothing said', quiet(pg) and len(rpcs(pg, 'connection_remove')) == 1 and pg.evaluate("window.__MOCK.tables.connections.some(c => c.id === 'c1')"), rpcs(pg, 'connection_remove'))
        pg = open_page('#/m/ted'); menu(pg); press(pg, 'Disconnect', 600); pg.locator(POP + ' .btns button', has_text='Disconnect').click(); pg.wait_for_timeout(700); check('disconnected', text(pg, POP + ' h2') == 'You’ve disconnected'); pg.evaluate(js); pg.wait_for_timeout(400); check(how + ': what’s said after goes', quiet(pg))

    # 6. a double tap on Disconnect opens the question, and that's all
    for across in (.3, .4, .5, .6, .75, .95):
        pg = open_page('#/m/ted'); menu(pg); box = pg.locator(MENU + ' [role=menuitem]', has_text='Disconnect').bounding_box(); x, y = box['x'] + box['width'] * across, box['y'] + box['height'] / 2
        pg.mouse.click(x, y); pg.wait_for_timeout(100); pg.mouse.click(x, y); pg.wait_for_timeout(500); check(f'a double tap {across} across: the question is open and nothing went', not rpcs(pg, 'connection_remove') and pg.locator(POP).count() == 1 and text(pg, POP + ' h2') == 'Disconnect from Ted?')
    # and where its first tap lands on the very place the question's button will be
    pg = open_page('#/m/ted'); menu(pg); press(pg, 'Disconnect', 300); box = pg.locator(POP + ' .btns button', has_text='Disconnect').bounding_box(); x, y = box['x'] + 20, box['y'] + 15; pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    pg.evaluate("addEventListener('click', e => { e.stopPropagation(); [...document.querySelectorAll('main .sheetmenu [role=menuitem]')].find(b => b.textContent.includes('Disconnect')).click(); }, { capture: true, once: true })"); pg.mouse.click(x, y); pg.wait_for_timeout(100); pg.mouse.click(x, y); pg.wait_for_timeout(450)
    check('a double tap where its button is: the question is open and nothing went', not rpcs(pg, 'connection_remove') and pg.locator(POP).count() == 1); pg.mouse.click(x, y); pg.wait_for_timeout(600); check('and a press there a moment later works', len(rpcs(pg, 'connection_remove')) == 1)
    pg = open_page('#/m/ted'); menu(pg); pg.locator(MENU + ' [role=menuitem]', has_text='Disconnect').press('Enter'); pg.locator(POP + ' .btns button', has_text='Disconnect').press('Enter'); pg.wait_for_timeout(700); check('the keyboard works at once', len(rpcs(pg, 'connection_remove')) == 1)

    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
