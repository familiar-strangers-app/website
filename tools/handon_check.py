# Tickets 14 and 15: a business's admin hands an event on to another admin of the business, from the event page.
# Tim (u1) admins Northside Records with Ben (u2); Tia (u3) is on the team, not an admin; Hal (u9) hosted the night and
# has left. Tim sees "Hand over this event to another admin" listing the admins (not Tia), confirms in the app's dialog and
# the event's host becomes Ben. A series night says the series goes too. Someone who runs the event without being an
# admin (an organizer) doesn't get the control.
# Usage: FS_TEST_PORT=<port> python3 tools/handon_check.py [390|1280]
import json, sys
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
stub = open('tools/stub-supabase.js').read()
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
B = '00000000-0000-4000-8000-0000000000b1'
people = [{'id': i, 'handle': hd, 'first_name': f, 'last_name': 'Zz', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
          for i, hd, f in [('u1', 'timbern', 'Tim'), ('u2', 'ben', 'Ben'), ('u3', 'tia', 'Tia'), ('u9', 'hal', 'Hal')]]
biz = {'id': B, 'name': 'Northside Records', 'handle': 'northside', 'parent_id': None, 'links': []}
team = [{'business_id': B, 'profile_id': 'u1', 'role': 'admin'}, {'business_id': B, 'profile_id': 'u2', 'role': 'admin'},
        {'business_id': B, 'profile_id': 'u3', 'role': 'team'}]
def event(eid, series=None):
    return {'id': eid, 'host_id': 'u9', 'business_id': B, 'series_id': series, 'title': 'Northside showcase', 'starts_at': '2027-01-18T02:00:00Z',
            'timezone': 'Pacific/Auckland', 'venue': 'Foro Norte', 'city': 'Auckland', 'links': [], 'translations': {}, 'partners': [],
            'visibility': 'members', 'cancelled': False}
E1, E2, S1 = '00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000e2', '00000000-0000-4000-8000-0000000000a1'
series = {'id': S1, 'business_id': B, 'host_id': 'u9', 'title': 'Northside Thursdays', 'start_time': '19:00:00', 'duration_minutes': 180,
          'every_weeks': 1, 'starts_on': '2027-01-07', 'timezone': 'Pacific/Auckland', 'links': [], 'partners': [], 'look': {}}
def mock(uid):
    return {'session': {'user': {'id': uid}}, 'tables': {'profiles': people, 'profile_private': [], 'businesses': [biz], 'business_members': team,
            'events': [event(E1), event(E2, S1)], 'rsvps': [], 'event_organizers': [{'event_id': E1, 'profile_id': 'u3'}], 'event_series': [series],
            'series_regulars': [], 'my_log_events': [], 'met_at': [], 'connections': []},
            'rpc': {'am_i_admin': False, 'can_i_manage_event': True, 'events_together': [], 'event_insights': None}}
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail)
    if not ok: fails.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    for w in widths:
        ctx = b.new_context(viewport={'width': w, 'height': 900})
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock('u1')))
        ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        natives = []; pg.on('dialog', lambda d: (natives.append(d.message), d.dismiss()))
        pg.goto(BASE + '/app/#/event/' + E1); pg.wait_for_timeout(1200)
        form = pg.locator('form.handon')
        check(f'{w}: an admin gets the hand-on control', form.count() == 1 and 'Hand over this event to another admin' in form.text_content())
        opts = form.locator('option').all_inner_texts() if form.count() else []
        check(f'{w}: it lists the business\'s admins, not the team or the host', sorted(opts) == ['Ben Zz', 'Tim Zz'], str(opts))
        form.locator('select').select_option('u2'); form.locator('button', has_text='Hand over').click(); pg.wait_for_timeout(500)
        dlg = pg.locator('dialog.handondlg')
        check(f'{w}: the app\'s own dialog asks first, no browser pop-up', dlg.count() == 1 and not natives
              and 'Hand over this event to Ben Zz?' in dlg.text_content() and 'RSVPs, organizers' in dlg.text_content() and 'weekly series' not in dlg.text_content(), dlg.text_content() if dlg.count() else 'no dialog')
        pg.screenshot(path=f'/tmp/k/handon_dialog_{w}.png')
        dlg.locator('button[type=submit]').click(); pg.wait_for_timeout(1200)
        host = pg.evaluate(f"window.__MOCK.tables.events.find(e => e.id === '{E1}').host_id")
        check(f'{w}: Ben is the host now', host == 'u2', host)
        check(f'{w}: it says so', 'Handed over to Ben Zz' in pg.locator('body').inner_text())
        check(f'{w}: the list now offers Tim only', pg.locator('form.handon option').all_inner_texts() == ['Tim Zz'], str(pg.locator('form.handon option').all_inner_texts()))
        # a series night: the dialog says the series goes too; Cancel changes nothing
        pg.goto(BASE + '/app/#/event/' + E2); pg.wait_for_timeout(1200)
        pg.locator('form.handon button', has_text='Hand over').click(); pg.wait_for_timeout(500)
        dlg = pg.locator('dialog.handondlg')
        check(f'{w}: a series night says the series goes too', dlg.count() == 1 and 'weekly series' in dlg.text_content())
        dlg.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
        check(f'{w}: cancel leaves the host', pg.evaluate(f"window.__MOCK.tables.events.find(e => e.id === '{E2}').host_id") == 'u9')
        check(f'{w}: no page errors', not errs, str(errs))
        ctx.close()
        # an organizer who isn't an admin runs the event but can't hand it on
        ctx = b.new_context(viewport={'width': w, 'height': 900})
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock('u3')))
        ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.goto(BASE + '/app/#/event/' + E1); pg.wait_for_timeout(1200)
        check(f'{w}: an organizer who isn\'t an admin gets no hand-on', pg.locator('form.handon').count() == 0 and pg.locator('.hostbox').count() == 1)
        check(f'{w}: no page errors (organizer)', not errs, str(errs))
        ctx.close()
    b.close()
print('PASS' if not fails else 'FAIL', fails)
sys.exit(1 if fails else 0)
