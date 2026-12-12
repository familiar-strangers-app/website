# A former member (ticket 27): someone who deleted their account. Where a line of history needs a name it says
# "a former member", with no link; their "going" still counts, without a name; and someone hidden for 30 days (who may
# come back) never shows as a former member. Seen on an event page: the host deleted their account, and of three
# guests who went, one deleted and one is hidden.
# Usage: python3 tools/formermember_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
ana = {'id': 'u2', 'handle': 'ana', 'first_name': 'Ana', 'last_name': 'Ruiz'}
GONE, HID = '00000000-0000-4000-8000-00000000901e', '00000000-0000-4000-8000-0000000000d1'
ev = {'id': '00000000-0000-4000-8000-0000000000e7', 'host_id': GONE, 'business_id': None, 'title': 'Listening night', 'starts_at': '2026-11-20T08:00:00Z',
      'timezone': 'Pacific/Auckland', 'venue': 'Bar', 'city': 'Auckland', 'links': [], 'translations': {}, 'partners': [], 'visibility': 'members', 'cancelled': False}
# The read rule hides both the former member's row and the hidden member's: neither is in profiles. Only the
# former member comes back from former_members().
mock = {'session': {'user': {'id': 'u1'}},
        'tables': {'profiles': [me, ana], 'profile_private': [], 'businesses': [], 'business_members': [], 'events': [ev],
                   'rsvps': [{'event_id': ev['id'], 'profile_id': p, 'status': 'going', 'visibility': 'public'} for p in ('u2', GONE, HID)],
                   'event_organizers': [], 'event_series': [], 'series_regulars': [], 'my_log_events': [], 'connections': [], 'offline_contacts': [],
                   'met_at': [{'id': 'm1', 'owner': 'u1', 'member_id': GONE, 'offline_id': None, 'event_id': ev['id'], 'source': 'scan'}]},
        'rpc': {'am_i_admin': False, 'can_i_manage_event': False, 'events_together': [], 'former_members': [GONE]}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    c = b.new_context(viewport={'width': size, 'height': 900})
    c.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
    c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/#/event/' + ev['id']); pg.wait_for_timeout(1500)
    txt = pg.locator('main').inner_text()
    org = pg.locator('p.hint', has_text='Organizers').first.inner_text() if pg.locator('p.hint', has_text='Organizers').count() else ''
    check('the host who deleted shows as a former member', 'a former member' in org, org)
    went = pg.locator('h2', has_text='Who went').locator('xpath=following-sibling::p[1]')
    went_txt = went.inner_text() if went.count() else ''
    check('guests who went: the named guest, and the former member counted without a name', 'Ana Ruiz' in went_txt and 'a former member' not in went_txt and 'and 1 more' in went_txt, went_txt)
    check('someone hidden for 30 days is not called a former member', went_txt.count('—') == 1, went_txt)
    met = pg.locator('li.person', has_text='a former member')
    check('"met at" keeps the former member, by that name', met.count() == 1, txt[-400:])
    check('no link to a former member anywhere', pg.locator(f'a[href^="#/m/"]', has_text='a former member').count() == 0 and pg.locator('a[href="#/m/undefined"]').count() == 0)
    asked = [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'former_members']
    check('asked only about the people it could not read', asked and all(set(a['args']['p_ids']) <= {GONE, HID} for a in asked), asked)
    # boards: an emptied author (or none, from before) reads "a former member", with no link
    names = pg.evaluate("""async () => { const u = performance.getEntriesByType('resource').map(e => e.name).find(n => /\\/app\\/lib\\.js/.test(n));
      const lib = await import(u);
      return [lib.fullName({ first_name: '', last_name: '' }), lib.fullName({ id: 'x', former: true }), lib.isFormer({ name: '', handle: 'gone_ab' }),
              lib.isFormer({ first_name: 'Ana', last_name: '' }), lib.isFormer(undefined)]; }""")
    check('lib: an emptied profile is "a former member"; a real one is not', names == ['a former member', 'a former member', True, False, False], names)
    pg.screenshot(path=f'/tmp/k/formermember_{size}.png', full_page=True)
    c.close(); b.close()
print('PASS' if not errs else 'FAIL', errs)
sys.exit(1 if errs else 0)
