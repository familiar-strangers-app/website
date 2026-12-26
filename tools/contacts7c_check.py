# Step 7c PR 2: Contacts as a table, the Web view, and Save to contacts. Uses ui_check's mock plus three more people.
#  - kinds and counts: Sam connected, Ana saved (on the app), Lee asked to connect (on the app), Olga not on the app
#  - the table: default columns, kind dots, email rules, sort, search, filters, columns menu (kept on the server:
#    show, hide, move, resize, reset), ticks and the black bar (Add to a list, Invite to an event; connected only)
#  - phone: no columns menu, kind and city on the right, no sideways scrolling
#  - the Web view is hidden for now (dec-design 01): its addresses and #/network open People; #/following opens On the app;
#    introductions start from a member page, that person fixed
#  - a member page: Save to contacts / In your contacts / Remove from contacts; saving from search
# python3 tools/contacts7c_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy, re
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']; sam = ns['sam']; ev = ns['ev']
# the shared event has a fixed date; "Invite to an event" only offers events still to come, so move it ahead of today
import datetime
_soon = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=30)
for _e in [ev] + [e for e in base.get('tables', {}).get('events', []) if e.get('id') == ev['id']]:
    _e['starts_at'] = _soon.strftime('%Y-%m-%dT09:00:00Z'); _e['ends_at'] = _soon.strftime('%Y-%m-%dT13:00:00Z')
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
ANA = {'id': U(31), 'handle': 'ana', 'first_name': 'Ana', 'last_name': 'Ko', 'city': 'Bonn', 'roles': 'Agent', 'email': 'ana@example.com'}
LEE = {'id': U(32), 'handle': 'lee', 'first_name': 'Lee', 'last_name': 'Park', 'city': 'Sydney', 'roles': 'Producer', 'email': 'lee@example.com'}
XAN = {'id': U(33), 'handle': 'xan', 'first_name': 'Xan', 'last_name': 'Moro', 'city': 'Rome', 'roles': 'Writer'}
OLGA = {'id': U(41), 'owner': 'u1', 'name': 'Olga Petrova', 'company': 'Radio Sur', 'roles': 'Host', 'email': 'olga@example.com', 'created_at': '2026-11-01T00:00:00Z'}
GRP = {'id': U(51), 'owner': 'u1', 'name': 'Friends', 'business_id': None}
def mock(prefs=None):
    m = copy.deepcopy(base)
    T = m['tables']
    T['profiles'][1].update({'email': 'sam@example.com', 'business': 'KCRW'})
    T['profiles'] += [copy.deepcopy(ANA), copy.deepcopy(LEE), copy.deepcopy(XAN)]
    T['connections'].append({'id': 'c2', 'requester': LEE['id'], 'addressee': 'u1', 'status': 'pending', 'created_at': '2026-12-01T00:00:00Z'})
    T['connections'][0]['accepted_at'] = '2026-10-01T00:00:00Z'
    T['saved_contacts'] = [{'owner': 'u1', 'member': ANA['id'], 'source': 'follow', 'created_at': '2026-11-15T00:00:00Z', 'removed_at': None}]
    T['offline_contacts'] = [copy.deepcopy(OLGA)]
    T['profile_private'] = [{'id': sam['id'], 'channels': {'whatsapp': '+1 310 555 0100'}, 'card_shows': {}}, {'id': ANA['id'], 'channels': {}, 'card_shows': {'email': False}}]
    T['lists'] = [copy.deepcopy(GRP)]
    T['list_members'] = [{'list_id': GRP['id'], 'profile_id': sam['id']}]
    T['met_at'] = [{'owner': 'u1', 'member_id': sam['id'], 'event_id': ev['id']}]
    m['rpc']['my_lists'] = [{'id': GRP['id'], 'name': 'Friends'}]
    m['rpc']['invite_to_event'] = 1
    m['rpc']['list_add'] = 1
    m['rpc']['intros_for_me'] = []
    m['rpc']['find_member'] = [XAN]
    m['rpc']['my_network'] = {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}
    for k in ('my_following',): m['rpc'].pop(k, None)
    if prefs is not None: m['prefs'] = prefs
    return m
def open_page(b, m, hsh):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(hsh + ': ' + str(e)))
    pg.on('dialog', lambda d: d.accept('New crew') if d.type == 'prompt' else d.accept())
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(700)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
last = lambda pg, fn: (rpcs(pg, fn) or [None])[-1]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
names = lambda pg: [x.strip() for x in pg.locator('.dt .ct-who strong').all_inner_texts()]
heads = lambda pg: [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator('.dt-table thead th:not(.dt-tickcol)').all_text_contents()]
PICKED = 'rgb(251, 207, 232)'
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The table: kinds, counts, columns, email rules
    ctx, pg, pe = open_page(b, mock(), '#/contacts')
    chips = [' '.join(x.split()) for x in pg.locator('.dt-chips .dt-chip').all_inner_texts()]
    check('chips with counts: All 4, Connected 1, On the app 2, Not on the app 1', chips[:4] == ['All 4', 'Connected 1', 'On the app 2', 'Not on the app 1'], chips)
    check('rows A to Z, all three kinds', names(pg) == ['Ana Ko', 'Lee Park', 'Olga Petrova', 'Sam Rivera'], names(pg))
    bar = [' '.join(x.split()) for x in pg.locator('.seg.views .segbtn').all_inner_texts()]
    check('views bar: People, Businesses, Lists, Birthdays', [re.sub(r' \d+$', '', x) for x in bar] == ['People', 'Businesses', 'Lists', 'Birthdays'] and pg.locator('.seg.views .segbtn.on').inner_text().strip() == 'People', bar)
    check('Lee shows Wants to connect', 'Wants to connect' in pg.locator('.dt [data-id="%s"]' % LEE['id']).inner_text())
    if not PHONE:
        check('default columns', heads(pg) == ['Name', 'On the app', 'Role', 'Business', 'City', 'Email', 'Lists'], heads(pg))
        row = lambda pid: pg.locator('.dt-table tr[data-id="%s"]' % pid)
        check('kind dots: solid, open, dashed', row(sam['id']).locator('.kdot.solid').count() == 1 and row(ANA['id']).locator('.kdot.open').count() == 1 and row(OLGA['id']).locator('.kdot.dashed').count() == 1)
        check('connected email shows', row(sam['id']).locator('a[href="mailto:sam@example.com"]').count() == 1)
        check('saved member email: Shown once connected', 'Shown once connected' in row(ANA['id']).inner_text() and 'ana@example.com' not in row(ANA['id']).inner_text())
        check('your own contact shows the email you saved', 'olga@example.com' in row(OLGA['id']).inner_text())
        check('lists as pills', row(sam['id']).locator('.dt-c-groups .pill').all_inner_texts() == ['Friends'])   # the column's key stays groups (saved column choices)
        check('name links: members to their page, others to their record', row(sam['id']).locator('a[href="#/m/sam"]').count() == 1 and row(OLGA['id']).locator('a[href="#/person/%s"]' % OLGA['id']).count() == 1)
        # sort, search, filter (done by the database)
        pg.click('.dt-sort[data-sort="city"]'); pg.wait_for_timeout(300)
        a = last(pg, 'my_contacts_table')
        check('sorting asks the database', a['p_sort'] == 'city' and a['p_dir'] == 'asc', a)
        pg.click('.dt-sort[data-sort="city"]'); pg.wait_for_timeout(300)
        check('sort again: descending', last(pg, 'my_contacts_table')['p_dir'] == 'desc' and names(pg)[0] == 'Lee Park', names(pg))
        pg.click('.dt-filter[data-filter="list"]'); pg.locator(".dt-menu button:visible", has_text="Friends").click(); pg.wait_for_timeout(300)
        check('list filter', last(pg, 'my_contacts_table')['p_filters'] == {'list': GRP['id']} and names(pg) == ['Sam Rivera'], names(pg))
        pg.click('.dt-filter[data-filter="list"]'); pg.locator(".dt-menu button:visible", has_text="Any").click(); pg.wait_for_timeout(300)
        # columns menu: show Phone, move City up, reset; all saved on the server
        pg.click('.dt-colsbtn'); pg.wait_for_timeout(150)
        items = [x.strip() for x in pg.locator('.dt-colitem label').all_inner_texts()]
        check('columns menu lists every column but Name', items == ['On the app', 'Role', 'Business', 'City', 'Email', 'Lists', 'How you met', 'Phone', 'Date added'], items)
        pg.locator('.dt-colitem[data-col="phone"] input').check(); pg.wait_for_timeout(300)
        sp = last(pg, 'set_table_prefs')
        check('showing Phone saves to the server', sp and sp['p_table'] == 'contacts' and 'phone' not in sp['p_prefs']['hidden'] and 'Phone' in heads(pg), sp)
        check('phone number for a connected contact', '+1 310 555 0100' in row(sam['id']).inner_text())
        pg.locator('.dt-colitem[data-col="city"] .dt-up').click(); pg.wait_for_timeout(300)
        check('moving City up', heads(pg).index('City') == heads(pg).index('Role') + 1 and last(pg, 'set_table_prefs')['p_prefs']['order'][:4] == ['kind', 'role', 'city', 'business'], heads(pg))
        pg.locator('.dt-colitem[data-col="email"]').drag_to(pg.locator('.dt-colitem[data-col="kind"]')); pg.wait_for_timeout(300)
        check('dragging Email to the front of the list', heads(pg)[1] == 'Email', heads(pg))
        pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
        th = pg.locator('.dt-table th.dt-c-city, .dt-table th:has(.dt-sort[data-sort="city"])').first
        box = th.locator('.dt-resize').bounding_box(); w0 = th.bounding_box()['width']
        pg.mouse.move(box['x'] + 3, box['y'] + 5); pg.mouse.down(); pg.mouse.move(box['x'] + 83, box['y'] + 5, steps=4); pg.mouse.up(); pg.wait_for_timeout(300)
        wd = last(pg, 'set_table_prefs')['p_prefs']['widths'].get('city')
        check('dragging a heading edge widens the column and saves it', wd and wd >= w0 + 60, (w0, wd))
        pg.click('.dt-colsbtn'); pg.click('.dt-reset'); pg.wait_for_timeout(300)
        rp = last(pg, 'set_table_prefs')['p_prefs']
        check('Reset puts the columns back', heads(pg) == ['Name', 'On the app', 'Role', 'Business', 'City', 'Email', 'Lists'] and rp['order'] == [] and rp['widths'] == {}, heads(pg))
        pg.keyboard.press('Escape')
        # ticks and the black bar
        # 7c PR 3: lists take every kind, so every row can be ticked
        check('every kind of contact can be ticked', row(sam['id']).locator('input.dt-tick').count() == 1 and row(ANA['id']).locator('input.dt-tick').count() == 1)
        row(sam['id']).locator('input.dt-tick').check(); pg.wait_for_timeout(150)
        check('ticked row is the picked pink', pg.evaluate("getComputedStyle(document.querySelector('.dt-table tr.picked')).backgroundColor") == PICKED)
        bar = pg.locator('.dt-bar')
        check('black bar: 1 selected, Add to a list, Invite to an event', bar.is_visible() and '1 selected' in bar.inner_text() and bar.locator('[data-bulk="list"]').count() == 1 and bar.locator('[data-bulk="invite"]').count() == 1)
        # the list picker in full (business lists, New list, cancel, failed loads) is listactions_check.py
        bar.locator('[data-bulk="list"]').click(); pg.wait_for_selector('dialog.picklist[open] .owneropt')
        pg.locator('dialog.picklist[open] .owneropt', has_text='Friends').first.click(); pg.click('dialog.picklist[open] button[type="submit"]'); pg.wait_for_timeout(400)
        # Sam is already in Friends: nothing is sent, and it says so (the sending itself is listactions_check.py)
        check('Add to a list: someone already in it isn\'t sent again', not rpcs(pg, 'list_add')
              and 'They’re all already in Friends.' in ' '.join(pg.locator('p.flash').all_inner_texts()), [rpcs(pg, 'list_add'), pg.locator('p.flash').all_inner_texts()])
        row(sam['id']).locator('input.dt-tick').check(); pg.wait_for_timeout(150)
        bar.locator('[data-bulk="invite"]').click(); pg.wait_for_selector('dialog.chooser[open]')
        opts = pg.locator('dialog.chooser option').all_inner_texts()
        check('Invite lists your coming events', len(opts) == 1 and opts[0].startswith('Thursday club'), opts)
        pg.click('dialog.chooser button[type="submit"]'); pg.wait_for_timeout(400)
        check('Invite to an event sends the invites, with the message', last(pg, 'invite_people_to_event') == {'p_event': ev['id'], 'p_list': None, 'p_ids': [sam['id']], 'p_message': "I'd like to invite you to:"}, rpcs(pg, 'invite_people_to_event'))
    # chips and the address
    pg.click('.dt-chip[data-status="on_app"]'); pg.wait_for_timeout(300)
    check('On the app: saved and waiting members', sorted(names(pg)) == ['Ana Ko', 'Lee Park'] and pg.evaluate('location.hash') == '#/contacts/on_app', names(pg))
    pg.click('.dt-chip[data-status="all"]'); pg.wait_for_timeout(300)
    pg.fill('.dt-search', 'xa'); pg.wait_for_timeout(900)
    check('search asks the database', last(pg, 'my_contacts_table')['p_q'] == 'xa')
    check('other members show under your contacts, with Save to contacts', pg.locator('.found .result').count() == 1 and pg.locator('.found button', has_text='Save to contacts').count() == 1)
    pg.locator('.found button', has_text='Save to contacts').click(); pg.wait_for_timeout(400)
    check('saving from search records where', last(pg, 'contact_save') == {'p_member': XAN['id'], 'p_source': 'search', 'p_event': None}, rpcs(pg, 'contact_save'))
    pg.fill('.dt-search', ''); pg.wait_for_timeout(700)
    check('the saved member joins On the app', '2' != pg.locator('.dt-chip[data-status="on_app"] .num').inner_text().strip() and pg.locator('.dt-chip[data-status="on_app"] .num').inner_text().strip() == '3')
    if PHONE:
        check('phone: no columns menu', not pg.locator('.dt-colsbtn').is_visible())
        side = pg.locator('.dt-prow[data-id="%s"] .ct-side' % sam['id'])
        check('phone: kind and city on the right', side.count() == 1 and 'Connected' in side.inner_text() and 'LA' in side.inner_text(), side.inner_text() if side.count() else '')
        check('phone: role · business under the name', 'Radio · KCRW' in pg.locator('.dt-prow[data-id="%s"] .sub' % sam['id']).inner_text())
        rights = pg.evaluate("[...document.querySelectorAll('.dt-prow .ct-side')].map(e => Math.round(e.getBoundingClientRect().right))")
        check('phone: the right column lines up', len(set(rights)) == 1, rights)
    check('no sideways scrolling (contacts)', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    pg.screenshot(path=f'/tmp/k/contacts7c_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # 2. Column choices come back from the server
    if not PHONE:
        ctx, pg, pe = open_page(b, mock({'contacts': {'hidden': ['email'], 'order': ['city'], 'widths': {'city': 180}}}), '#/contacts')
        check('saved choices load: Email hidden, City first', heads(pg)[:2] == ['Name', 'City'] and 'Email' not in heads(pg), heads(pg))
        check('saved width loads', abs(pg.locator('.dt-table th:has(.dt-sort[data-sort="city"])').bounding_box()['width'] - 180) < 2)
        errs.extend(pe); ctx.close()

    # 3. The Web view is hidden for now (dec-design 01): its addresses, and the old #/network, open Contacts › People
    for old in ('#/network', '#/contacts/web', '#/contacts/web/event', '#/contacts/web/city'):
        ctx, pg, pe = open_page(b, mock(), old)
        pg.wait_for_selector('.seg.views .segbtn.on')
        check(f'{old} opens Contacts › People', pg.evaluate('location.hash') == '#/contacts' and pg.locator('.seg.views .segbtn.on').inner_text().strip() == 'People'
              and pg.locator('svg.web').count() == 0 and pg.locator('.seg.views a[href^="#/contacts/web"]').count() == 0, pg.evaluate('location.hash'))
        errs.extend(pe); ctx.close()
    # introductions start from a member page now, with that person fixed
    ctx, pg, pe = open_page(b, mock(), '#/m/sam')
    pg.locator('main button', has_text='Introduce').first.click(); pg.wait_for_timeout(300)
    ip = pg.locator('.newpanel', has=pg.locator('select'))
    check('member page: Introduce has Sam fixed and one person to pick', ip.locator('.fixedperson').count() == 1 and 'Sam' in ip.locator('.fixedperson').inner_text()
          and ip.locator('select').count() == 1 and ip.locator('select option[value="00000000-0000-4000-8000-000000000002"]').count() == 0, ip.inner_text() if ip.count() else '')
    check('member page: the hint asks for one person, not two', 'Pick who they should meet' in ip.inner_text() and 'Pick two' not in ip.inner_text(), ip.inner_text() if ip.count() else '')
    check('no sideways scrolling (introduce)', nowide(pg))
    errs.extend(pe); ctx.close()
    for old, want in (('#/following', '#/contacts/on_app'), ('#/following/people', '#/contacts/on_app')):
        ctx, pg, pe = open_page(b, mock(), old)
        check(f'{old} opens Contacts › On the app', pg.evaluate('location.hash') == want and pg.locator('.dt-chip[data-status="on_app"][aria-pressed="true"]').count() == 1, pg.evaluate('location.hash'))
        errs.extend(pe); ctx.close()

    # 4. Member pages: Save to contacts
    ctx, pg, pe = open_page(b, mock(), '#/m/xan')
    sv = pg.locator('main button.savecontact')
    check('someone new: Save to contacts (no Follow)', sv.count() == 1 and pg.locator('main button', has_text='Follow').count() == 0)
    sv.click(); pg.wait_for_timeout(500)
    check('Save to contacts records it', last(pg, 'contact_save') == {'p_member': XAN['id'], 'p_source': 'member_page', 'p_event': None})
    check('then: In your contacts', 'In your contacts' in pg.locator('main .status').inner_text() and pg.locator('main button.savecontact').count() == 0)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(b, mock(), '#/m/ana')
    check('a saved member: In your contacts', 'In your contacts' in pg.locator('main .status').inner_text())
    pg.locator('details.moremenu summary').first.click(); pg.wait_for_timeout(150)
    pg.locator('details.moremenu button', has_text='Remove from contacts').click(); pg.wait_for_timeout(500)
    check('Remove from contacts', last(pg, 'contact_unsave') == {'p_member': ANA['id']} and pg.locator('main button.savecontact').count() == 1)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(b, mock(), '#/m/sam')
    check('a connected member: no Save button, no Follows you', pg.locator('main button.savecontact').count() == 0 and 'Follows you' not in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()

    # 5. Deleting a contact who is a guest of an event (ticket 46: the guest list belongs to the event): it deletes like
    #    any contact, and the guest stays on both events' lists with the contact forgotten
    OLD = {'id': U(61), 'host_id': 'u1', 'title': 'Spring fair', 'starts_at': '2026-09-01T09:00:00Z', 'timezone': 'UTC', 'translations': {}}
    def guest_mock(events):
        m = mock(); m['tables']['events'].append(copy.deepcopy(OLD))
        m['tables']['guest_invites'] = [{'id': 'gi-' + e, 'event_id': e, 'offline_id': OLGA['id'], 'guest_name': 'Olga Petrova', 'rsvp': 'going'} for e in events]
        return m
    deletes = lambda pg: [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'offline_contacts' and w['op'] == 'delete']
    ctx, pg, pe = open_page(b, guest_mock([ev['id'], OLD['id']]), '#/person/' + OLGA['id'])
    pg.locator('main form button', has_text='Delete').click(); pg.wait_for_timeout(500)
    check('a guest: deletes like any contact', len(deletes(pg)) == 1 and pg.evaluate('location.hash').startswith('#/contacts')
          and pg.locator('p.flash.bad').count() == 0 and pg.locator('main [role=alert]').count() == 0, pg.evaluate('location.hash'))
    gis = pg.evaluate('window.__MOCK.tables.guest_invites')
    check('a guest: both invites stay, the contact forgotten', len(gis) == 2 and all(g['offline_id'] is None and g['rsvp'] == 'going' for g in gis), gis)
    errs.extend(pe); ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
