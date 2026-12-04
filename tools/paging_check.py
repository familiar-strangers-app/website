# Contacts, Following and Events load in pages with "Show more"; Contacts has one box for your contacts and other members;
# Events search goes to the database. Phone size, English, plus Japanese for the button.
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
U = lambda i: '00000000-0000-4000-8000-%012d' % i
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'roles': 'Connector', 'about': {}, 'locale': 'en', 'auto_accept': False, 'interests': []}
names = ['Aroha', 'Ben', 'Chloe', 'Dmitri', 'Émile', 'Fern', 'Gus', 'Hana', 'Iris', 'Jack', 'Kenji', 'Lucía']
people = [dict(id=U(i), handle='p%d' % i, first_name=names[i % 12], last_name='Person %03d' % i, roles='DJ', city='Tokyo') for i in range(1, 121)]
conns = [{'id': 'c%d' % i, 'requester': 'u1', 'addressee': U(i), 'status': 'accepted'} for i in range(1, 121)]
offline = [{'id': 'o%d' % i, 'owner': 'u1', 'name': 'Zed Offline %02d' % i, 'company': 'Label'} for i in range(1, 31)]
stranger = dict(id=U(999), handle='newbie', first_name='Nova', last_name='Newbie', company='Koze', roles='Sync', city='LA')
events = [{'id': 'e%d' % i, 'host_id': U(1), 'title': 'Night %02d' % i, 'starts_at': '2027-01-%02dT09:00:00Z' % (1 + i % 28), 'timezone': 'Pacific/Auckland',
           'venue': 'Bar', 'city': 'Auckland', 'business_id': None, 'series_id': 's1' if i in (3, 4, 5) else None, 'cancelled': False, 'translations': {}} for i in range(1, 71)]
following = {'businesses': [], 'people': [dict(p, last_at=None) for p in people[:60]]}
found_events = [{'kind': 'event', 'id': 'e9', 'title': 'Night 09', 'at': '2027-01-10T09:00:00Z', 'timezone': 'Pacific/Auckland', 'venue': 'Bar', 'city': 'Auckland', 'business': 'Koze'},
                {'kind': 'log', 'id': 'l1', 'title': 'Old night', 'at': '2026-05-01T00:00:00Z', 'venue': 'Home'}]
mock = {'session': {'user': {'id': 'u1'}},
        'tables': {'profiles': [me] + people + [stranger], 'profile_private': [], 'connections': conns, 'offline_contacts': offline, 'events': events,
                   'rsvps': [], 'my_log_events': [], 'event_organizers': [], 'business_members': [], 'met_at': [], 'introductions': [], 'contact_notes': []},
        'rpc': {'my_following': following, 'find_member': [dict(stranger, matched='business'), dict(people[0], matched='business')], 'find_events': found_events}}
errs = []
def check(cond, msg):
    if not cond: errs.append(msg)
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    def open_page(hsh, lang='en'):
        ctx = b.new_context(viewport={'width': 390, 'height': 844})
        m = json.loads(json.dumps(mock)); m['tables']['profiles'][0]['locale'] = lang
        ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';localStorage.setItem("fs_locale",' + json.dumps(lang) + ')')
        ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
        pg.goto('http://localhost:8791/app/' + hsh); pg.wait_for_timeout(1000)
        return ctx, pg, pe
    more = lambda pg: pg.locator('button.more:visible')
    # Contacts
    ctx, pg, pe = open_page('#/contacts')
    cards = lambda: pg.locator('.contact-list .contact').count()
    n1 = cards(); count = pg.locator('main').inner_text()
    print('contacts first page:', n1, '| count line has 150:', '150 contacts' in count)
    check(n1 == 50, 'contacts first page %d' % n1); check('150 contacts' in count, 'contacts count')
    first_names = pg.locator('.contact-list .contact strong').all_inner_texts()[:3]
    print('first three A–Z:', first_names); check(first_names[0].startswith('Aroha'), 'A–Z order')
    more(pg).click(); pg.wait_for_timeout(500); n2 = cards()
    more(pg).click(); pg.wait_for_timeout(500); n3 = cards()
    print('after Show more:', n2, n3, '| button hidden at end:', more(pg).count() == 0)
    check(n2 == 100 and n3 == 150, 'contacts paging %d %d' % (n2, n3)); check(more(pg).count() == 0, 'contacts button stays')
    check(pg.locator('.contact-list .chip').count() == 30, 'non-member tags')
    ids = pg.evaluate("[...document.querySelectorAll('.contact-list .contact a')].map(a => a.getAttribute('href'))")
    check(len(ids) == len(set(ids)) == 150, 'contacts duplicates')
    pg.screenshot(path='/tmp/k/paging_contacts.png')
    pg.locator('main input[type=search]').fill('zed offline 1'); pg.wait_for_timeout(900)
    txt = pg.locator('main').inner_text()
    print('filter "zed offline 1":', cards(), 'cards |', 'found' in txt, '| other members shown:', 'other members' in txt.lower(), '| Nova:', 'Nova Newbie' in txt, '| connected Aroha not offered:', txt.count('Aroha Person 001') == 0)
    check(cards() == 12, 'filter count %d' % cards())  # zed + offline + 1: Offline 01, 10-19 and 21; check('other members' in txt.lower() and 'Nova Newbie' in txt, 'other members'); check('Aroha Person 001' not in txt, 'connected shown as other')
    pg.screenshot(path='/tmp/k/paging_contacts_search.png', full_page=True)
    errs.extend(pe); ctx.close()
    # Following
    ctx, pg, pe = open_page('#/following/people')
    rows = lambda: pg.locator('.followrow').count()
    f1 = rows(); more(pg).click(); pg.wait_for_timeout(500); f2 = rows()
    print('following people:', f1, f2, '| pill 60:', pg.locator('.count-pill').first.inner_text())
    check(f1 == 50 and f2 == 60, 'following paging %d %d' % (f1, f2)); check(more(pg).count() == 0, 'following button stays')
    errs.extend(pe); ctx.close()
    # Events
    ctx, pg, pe = open_page('#/events')
    evs = lambda: pg.locator('main .events .event').count()
    e1 = evs(); more(pg).click(); pg.wait_for_timeout(500); e2 = evs(); more(pg).click(); pg.wait_for_timeout(500); e3 = evs()
    print('events coming up:', e1, e2, e3, '(a 3-night series shows once)')
    check(e1 == 28 and e2 == 58 and e3 == 68, 'events paging %d %d %d' % (e1, e2, e3)); check(more(pg).count() == 0, 'events button stays')
    pg.locator('main input[type=search]').fill('night 09'); pg.wait_for_timeout(900)
    rpc = [c for c in pg.evaluate('window.__rpcs') if c['fn'] == 'find_events']
    shown = pg.locator('main .events:visible .event').count()
    print('find events rpc:', rpc[-1]['args'] if rpc else None, '| results shown:', shown, '| log link:', pg.locator('a[href="#/log/l1"]:visible').count())
    check(rpc and rpc[-1]['args']['q'] == 'night 09', 'find_events not called'); check(shown == 2, 'find results %d' % shown)
    pg.locator('main input[type=search]').fill(''); pg.wait_for_timeout(700)
    check(evs() >= 68, 'lists back after clearing')
    pg.screenshot(path='/tmp/k/paging_events.png')
    errs.extend(pe); ctx.close()
    # Japanese button text
    ctx, pg, pe = open_page('#/contacts', 'ja')
    print('ja button:', more(pg).inner_text()); check(more(pg).inner_text() == 'さらに表示', 'ja show more')
    errs.extend(pe); ctx.close()
print('errors:', errs)
