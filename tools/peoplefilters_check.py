# Ticket 09: People filters by role and by events attended, and Last invited on the Lists table.
#  - People has Role and Events attended filters beside City and List, and they combine (each one asks the database
#    with all the chosen filters together)
#  - Role lists every role among your contacts: profile roles split at commas, a business link's role, your own
#    contacts' roles
#  - Events attended lists the events by name and date; picking one shows who went (as far as you could already see)
#  - Lists: a Last invited column with the date, or a dash if the list was never invited; it sorts
# FS_TEST_PORT=<port> python3 tools/peoplefilters_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, re
from datetime import datetime, timedelta, timezone
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ = U(90)
G1, G2, G3 = U(61), U(62), U(63)
EV1, EV2, EV3 = U(71), U(72), U(73)
ago = lambda d: (datetime.now(timezone.utc) - timedelta(days=d)).strftime('%Y-%m-%dT%H:%M:%SZ')
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def person(n, first, last, city, roles): return {'id': U(n), 'handle': first.lower(), 'first_name': first, 'last_name': last, 'city': city, 'roles': roles, 'about': {}, 'interests': [], 'deleting_at': None}
BEA, CAL, DEE, EVE = person(31, 'Bea', 'Ruiz', 'Lima', 'A&R, Sync'), person(32, 'Cal', 'Ng', 'Bonn', 'Producer'), person(33, 'Dee', 'Moss', 'Lima', 'DJ'), person(34, 'Eve', 'Lund', 'Lima', 'Sync')
OLGA = {'id': U(41), 'owner': 'u1', 'name': 'Olga Petrova', 'company': 'Radio Sur', 'roles': 'Sync; Host', 'email': 'olga@example.com', 'created_at': '2026-11-01T00:00:00Z'}
def mock():
    T = {'profiles': [dict(me), BEA, CAL, DEE, EVE], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'business_groups': True}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'parent_id': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'team'}],
         'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': BEA['id'], 'status': 'accepted', 'accepted_at': '2026-10-01T00:00:00Z'},
                         {'id': 'c2', 'requester': DEE['id'], 'addressee': 'u1', 'status': 'accepted', 'accepted_at': '2026-10-02T00:00:00Z'}],
         'saved_contacts': [{'owner': 'u1', 'member': CAL['id'], 'source': 'member_page', 'created_at': '2026-11-15T00:00:00Z', 'removed_at': None}],
         'work_emails': [{'id': U(81), 'profile_id': CAL['id'], 'business_id': BIZ, 'title': 'sync', 'position': 0}],
         'offline_contacts': [dict(OLGA)],
         # EV1 past, Tim went: Bea public, Dee anonymous (hidden), Eve public (not Tim's contact). EV2 past, Tim hosts: Dee anonymous.
         # EV3 still to come: Bea going.
         'events': [{'id': EV1, 'host_id': 'u9', 'title': 'Lima showcase', 'starts_at': ago(10), 'timezone': 'America/Lima', 'city': 'Lima'},
                    {'id': EV2, 'host_id': 'u1', 'title': 'Tim night', 'starts_at': ago(5), 'timezone': 'Pacific/Auckland', 'city': 'Auckland'},
                    {'id': EV3, 'host_id': 'u9', 'title': 'Coming soon', 'starts_at': ago(-5), 'timezone': 'Pacific/Auckland', 'city': 'Auckland'}],
         'rsvps': [{'event_id': EV1, 'profile_id': 'u1', 'status': 'going', 'visibility': 'public'}, {'event_id': EV1, 'profile_id': BEA['id'], 'status': 'going', 'visibility': 'public'},
                   {'event_id': EV1, 'profile_id': DEE['id'], 'status': 'going', 'visibility': 'anonymous'}, {'event_id': EV1, 'profile_id': EVE['id'], 'status': 'going', 'visibility': 'public'},
                   {'event_id': EV2, 'profile_id': DEE['id'], 'status': 'going', 'visibility': 'anonymous'}, {'event_id': EV3, 'profile_id': BEA['id'], 'status': 'going', 'visibility': 'public'}],
         'met_at': [{'owner': 'u1', 'offline_id': OLGA['id'], 'event_id': EV1}],
         'event_organizers': [],
         'lists': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars', 'count': 2, 'last_invited': '2026-11-20T10:00:00Z'},
                    {'id': G2, 'owner': 'u1', 'business_id': None, 'name': 'Anna and friends', 'count': 1, 'last_invited': None},
                    {'id': G3, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs', 'count': 40, 'last_invited': '2026-12-03T09:00:00Z'}],
         'list_members': [{'list_id': G1, 'profile_id': BEA['id']}, {'list_id': G1, 'profile_id': DEE['id']}]}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [],
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
popups = []
def open_page(b, m, hsh):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
last = lambda pg, fn: (rpcs(pg, fn) or [None])[-1]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
names = lambda pg: sorted(x.strip() for x in pg.locator('.dt[data-table="contacts"] .ct-who strong').all_inner_texts())
chip = lambda pg, key: pg.locator(f'.dt-filter[data-filter="{key}"]')
menu = lambda pg: [' '.join(x.split()) for x in pg.locator('.dt-menu:visible .dt-menuitem').all_inner_texts()]
def pick(pg, key, label):
    chip(pg, key).click(); pg.wait_for_timeout(150)
    pg.locator('.dt-menu:visible .dt-menuitem', has_text=label).first.click(); pg.wait_for_timeout(500)
rowtext = lambda pg: [' '.join(x.split()) for x in pg.locator('.dt[data-table="lists"] [data-id]').all_inner_texts()]

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. People: the four filters, in order
    ctx, pg = open_page(b, mock(), '#/contacts')
    check('everyone first: Bea, Cal, Dee, Olga (never Eve)', names(pg) == ['Bea Ruiz', 'Cal Ng', 'Dee Moss', 'Olga Petrova'], names(pg))
    keys = pg.evaluate("[...document.querySelectorAll('.dt-filter')].map(e => e.dataset.filter)")
    check('filters: City, List, Role, Events attended', keys == ['city', 'list', 'role', 'attended'], keys)
    labels = [' '.join(x.replace('▾', '').split()) for x in pg.locator('.dt-filter').all_inner_texts()]
    check('filter names', labels == ['City', 'List', 'Role', 'Events attended'], labels)

    # 2. Role: every role, split, any case, from the profile, a business link and your own contacts
    chip(pg, 'role').click(); pg.wait_for_timeout(150)
    check('Role lists each role once', menu(pg) == ['Any', 'A&R', 'DJ', 'Host', 'Producer', 'Sync'], menu(pg))
    pg.keyboard.press('Escape'); pg.locator('main h1').first.click(); pg.wait_for_timeout(100)
    pick(pg, 'role', 'Sync')
    check('Role asks the database', last(pg, 'my_contacts_table')['p_filters'] == {'role': 'Sync'}, last(pg, 'my_contacts_table'))
    check('Role Sync: Bea (profile), Cal (business link), Olga (your contact)', names(pg) == ['Bea Ruiz', 'Cal Ng', 'Olga Petrova'], names(pg))
    check('the chip shows what was picked', 'Role: Sync' in chip(pg, 'role').inner_text(), chip(pg, 'role').inner_text())

    # 3. Events attended combines with it
    chip(pg, 'attended').click(); pg.wait_for_timeout(150)
    opts = menu(pg)
    check('Events attended: past events you can see, newest first, with dates; never one still to come',
          len(opts) == 3 and opts[1].startswith('Tim night') and opts[2].startswith('Lima showcase') and not any('Coming soon' in o for o in opts), opts)
    pg.locator('.dt-menu:visible .dt-menuitem', has_text='Lima showcase').click(); pg.wait_for_timeout(500)
    check('both filters go to the database together', last(pg, 'my_contacts_table')['p_filters'] == {'role': 'Sync', 'attended': EV1}, last(pg, 'my_contacts_table'))
    check('Sync and at the Lima showcase: Bea and Olga', names(pg) == ['Bea Ruiz', 'Olga Petrova'], names(pg))
    pick(pg, 'city', 'Lima')
    check('and Lima too: Bea', names(pg) == ['Bea Ruiz'] and last(pg, 'my_contacts_table')['p_filters'] == {'role': 'Sync', 'attended': EV1, 'city': 'Lima'}, [names(pg), last(pg, 'my_contacts_table')])
    pick(pg, 'role', 'Any')
    pick(pg, 'city', 'Any')
    check('Role back to Any: everyone at the showcase you could see (Dee\'s RSVP was hidden)', names(pg) == ['Bea Ruiz', 'Olga Petrova'] and last(pg, 'my_contacts_table')['p_filters'] == {'attended': EV1}, names(pg))
    pick(pg, 'attended', 'Tim night')
    check('your own event: who went, hidden RSVPs too', names(pg) == ['Dee Moss'], names(pg))
    pick(pg, 'list', 'Showcase regulars')
    check('with a list', names(pg) == ['Dee Moss'] and last(pg, 'my_contacts_table')['p_filters'] == {'attended': EV2, 'list': G1, 'group': G1}, last(pg, 'my_contacts_table'))   # 04: remove 'group'
    pick(pg, 'role', 'Producer')
    main = pg.locator('main').inner_text()
    check('nobody matches: says so, and the filters stay to change', names(pg) == [] and chip(pg, 'role').count() == 1 and chip(pg, 'attended').count() == 1, main[:300])
    check('fits the screen (People)', nowide(pg))
    ctx.close()

    # 1b. Lists between 02 and 04 (lists-rename 03): today the database answers with rows' and facets' `groups` and reads
    # the filter as `list` or `group`; after 04 (S.after04) only `lists` and `list`. Either way the List filter offers
    # your lists, picks the same people, and each row shows its lists.
    for after04 in (False, True):
        tag = 'after 04' if after04 else 'today'
        m = mock(); m['after04'] = after04
        ctx, pg = open_page(b, m, '#/contacts')
        chip(pg, 'list').click(); pg.wait_for_timeout(150)
        check(f'{tag}: the List filter offers your lists', {'Anna and friends', 'Showcase regulars'} <= set(menu(pg)), menu(pg))
        pg.keyboard.press('Escape'); pg.locator('main h1').first.click(); pg.wait_for_timeout(100)
        pick(pg, 'list', 'Showcase regulars')
        check(f'{tag}: picking a list shows who is on it', names(pg) == ['Bea Ruiz', 'Dee Moss'] and last(pg, 'my_contacts_table')['p_filters'].get('list') == G1, [names(pg), last(pg, 'my_contacts_table')])
        if not PHONE:
            pills = pg.locator('.dt[data-table="contacts"] a.pill.listpill', has_text='Showcase regulars')
            check(f'{tag}: each row shows its lists', pills.count() == 2, pills.count())
        ctx.close()

    # 4. Lists: Last invited
    ctx, pg = open_page(b, mock(), '#/contacts/lists')
    rows = rowtext(pg)
    check('lists A to Z', [r.split(' ')[0] for r in rows] == ['Anna', 'Northside', 'Showcase'], rows)
    NOV20, DEC3 = r'(Nov 20, 2026|20 Nov 2026)', r'(Dec 3, 2026|3 Dec 2026)'
    check('Last invited: a date, or a dash if never', re.search(NOV20, rows[2]) and re.search(DEC3, rows[1]) and not re.search('Nov|Dec', rows[0]), rows)
    if not PHONE:
        heads = [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator('.dt-table thead th').all_text_contents()]
        check('columns: Name, Owner, People, Last invited', heads == ['Name', 'Owner', 'People', 'Last invited'], heads)
        cell = pg.locator(f'.dt-table tr[data-id="{G2}"] td').last.inner_text().strip()
        check('never invited: a dash', cell == '—', cell)
        pg.click('.dt-sort[data-sort="last"]'); pg.wait_for_timeout(300)
        first = [r.split(' ')[0] for r in rowtext(pg)]
        check('sorting by Last invited: most recent first, never last', first == ['Northside', 'Showcase', 'Anna'], first)
    else:
        check('phone: last invited under the name', re.search('Last invited ' + DEC3, rows[1]) and 'Last invited' not in rows[0], rows)
    check('fits the screen (Lists)', nowide(pg))
    ctx.close()

    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
