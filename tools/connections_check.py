# Ticket 43: connecting, accepting and removing go through the database's functions, never a direct write, and the
# Accept button sends no time of its own (the first link and the accepted time are the database's).
#  - A member's page: Connect sends connect_request(member, null, 'app'); Accept sends connection_accept(id); Remove
#    contact sends connection_remove(id)
#  - People: Accept on a waiting request, Connect on an introduction and on the old search all go the same way
#  - No insert, update or delete of connections from any of them
# FS_TEST_PORT=<port> python3 tools/connections_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'auto_accept': False, 'deleting_at': None, 'avatar_path': None, 'email': 'tim@example.com'}
def person(n, first, **kw):
    return dict({'id': U(n), 'handle': first.lower(), 'first_name': first, 'last_name': 'Zz', 'city': 'Lima', 'roles': 'DJ', 'about': {}, 'interests': [],
                 'deleting_at': None, 'searchable': True, 'card_photo': True, 'avatar_path': None}, **kw)
ANA, BEA, RAE, SAM = person(31, 'Ana'), person(32, 'Bea'), person(35, 'Rae'), person(36, 'Sam')
def mock():
    T = {'profiles': [dict(me), ANA, BEA, RAE, SAM], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'business_lists': True}],
         'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': BEA['id'], 'status': 'accepted', 'accepted_at': '2026-10-01T00:00:00Z', 'source': 'scan'},
                         {'id': 'c3', 'requester': RAE['id'], 'addressee': 'u1', 'status': 'pending', 'source': 'app', 'created_at': '2026-12-09T10:00:00Z'}],
         'saved_contacts': [], 'businesses': [], 'business_members': [], 'lists': [], 'list_members': [], 'offline_contacts': [], 'events': [], 'rsvps': [],
         'met_at': [], 'introductions': [{'id': 'i1', 'introducer': BEA['id'], 'person_a': 'u1', 'person_b': SAM['id'], 'note': 'Meet Sam'}],
         'work_emails': [], 'contact_notes': [], 'my_log_events': []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'my_contact_tag_names': [], 'contact_emails': [], 'events_together': [], 'member_work': [],
                    'find_member': [ANA], 'intros_for_me': [{'other': SAM, 'by': BEA, 'note': 'Meet Sam'}],
                    'common_connections': {'count': 0, 'people': []}, 'pass_on_card': None,
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh, sel='main section'):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(sel, timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
direct = lambda pg: [x for x in pg.evaluate('window.__writes || []') if x['table'] == 'connections']
conns = lambda pg: pg.evaluate('window.__MOCK.tables.connections')

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. a member's page: Ask to connect
    ctx, pg = open_page(b, mock(), '#/m/ana')
    pg.locator('main button', has_text='Ask to connect').first.click(); pg.wait_for_timeout(700)
    check('member page: Ask to connect sends connect_request', rpcs(pg, 'connect_request') == [{'p_member': ANA['id'], 'p_message': None, 'p_source': 'app'}], rpcs(pg, 'connect_request'))
    check('member page: the request is made, as from the app', any(c.get('addressee') == ANA['id'] and c.get('status') == 'pending' and c.get('source') == 'app' for c in conns(pg)), conns(pg))
    check('member page: shows the request as sent', 'You asked to connect on' in pg.locator('main').inner_text(), pg.locator('main').inner_text()[:300])
    check('member page: no direct write', not direct(pg), direct(pg))
    ctx.close()

    # 2. a member's page: Accept Rae's request, with no time from the phone
    ctx, pg = open_page(b, mock(), '#/m/rae')
    pg.locator('main button', has_text='Accept').first.click(); pg.wait_for_timeout(700)
    check('member page: Accept sends connection_accept with the request only', rpcs(pg, 'connection_accept') == [{'p_connection': 'c3'}], rpcs(pg, 'connection_accept'))
    check('member page: now connected', 'Connected' in pg.locator('main').inner_text() and [c['status'] for c in conns(pg) if c['id'] == 'c3'] == ['accepted'])
    check('member page: no direct write', not direct(pg), direct(pg))
    ctx.close()

    # 3. a member's page: Disconnect
    ctx, pg = open_page(b, mock(), '#/m/bea')
    pg.locator('main details.moremenu summary').first.click(); pg.wait_for_timeout(200)
    pg.locator('main .menu-pop button', has_text='Disconnect').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.persondlg .btns button', has_text='Disconnect').click(); pg.wait_for_timeout(700)
    check('member page: Disconnect sends connection_remove', rpcs(pg, 'connection_remove') == [{'p_connection': 'c1'}], rpcs(pg, 'connection_remove'))
    check('member page: the connection is gone', not [c for c in conns(pg) if c['id'] == 'c1'], conns(pg))
    check('member page: no direct write', not direct(pg), direct(pg))
    ctx.close()

    # 4. People: Accept a waiting request, Connect on an introduction, Connect on the old search
    ctx, pg = open_page(b, mock(), '#/contacts')
    pg.locator('.reqrow button', has_text='Accept').click(); pg.wait_for_timeout(700)
    check('People: Accept sends connection_accept', rpcs(pg, 'connection_accept') == [{'p_connection': 'c3'}], rpcs(pg, 'connection_accept'))
    pg.locator('main li.result', has_text='Sam Zz').locator('button', has_text='Connect').click(); pg.wait_for_timeout(700)
    check('an introduction: Connect sends connect_request', rpcs(pg, 'connect_request') == [{'p_member': SAM['id'], 'p_message': None, 'p_source': 'app'}], rpcs(pg, 'connect_request'))
    pg.fill('.dt[data-table="contacts"] .dt-search', 'ana'); pg.wait_for_timeout(1200)
    pg.locator('.found button', has_text='Connect').first.click(); pg.wait_for_timeout(700)
    check('the old search: Connect sends connect_request', (rpcs(pg, 'connect_request') or [None])[-1] == {'p_member': ANA['id'], 'p_message': None, 'p_source': 'app'}, rpcs(pg, 'connect_request'))
    check('People: no direct write', not direct(pg), direct(pg))
    ctx.close()
    b.close()

print('errors:', errs)   # check.sh reads this last line
sys.exit(1 if errs else 0)
