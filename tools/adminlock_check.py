# Step 7b: the lock in front of Admin, and the office account. Uses ui_check's mock.
#  - on the admin list without the code: Admin asks for it; a wrong code says so; the right one opens Admin
#  - nobody enrolled yet: the set-up shows the QR and the key to print, and confirms with a code
#  - 30 minutes idle: it asks again
#  - a member who isn't admin: no Admin in the menu, and #/admin goes to their profile
#  - the office account: only Admin in the menu, other pages go to Admin, and it can switch to a member profile
#  - Admin -> Private events (hidden events 12), the office account only: a list with no titles; Open shows one event to
#    read, one call per press, with no address, link token or anonymous name; its own lines for an event that is gone or
#    isn't private; a refusal, a failed call. Every event date carries its year, in the three languages (review-fixes 66). A staff admin sees none of it and neither function is called
# python3 tools/adminlock_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def open_page(b, mock, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(600)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
# the join list itself, inside main: App admin's menu is drawn round the lock too, so nothing in the menu says it's open
admin_page = lambda pg: pg.locator('main .dt[data-table="admin_joins"]').count() == 1
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. On the list, no code yet: Admin is locked
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = True; m['adm'] = {'unlocked': False}; m['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m, '#/admin')
    check('locked: asks for the code', pg.locator('#lock-code').count() == 1 and not admin_page(pg))
    check('locked: no admin data asked for', rpcs(pg, 'admin_signups') == [] and rpcs(pg, 'admin_signups_page') == [])
    check('locked: Admin still in the menu', pg.locator('#side a[href="#/admin"]').count() == 1 and pg.locator('#side a[href="#/admin/stats"]').count() == 1)
    pg.fill('#lock-code', '000000'); pg.click('#lock-form button[type=submit]'); pg.wait_for_timeout(400)
    check('wrong code: says so, stays locked', pg.locator('[role=alert]:not([hidden])').count() == 1 and not admin_page(pg))
    pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]'); pg.wait_for_timeout(800)
    check('right code: Admin opens', admin_page(pg), pg.inner_text('main')[:200])
    check('right code: verified with the enrolled authenticator', any(a and a.get('factorId') == 'f1' for a in rpcs(pg, 'mfa:verify')))
    check('locked: fits the screen', nowide(pg))
    check('locked: no page errors', not pe, pe)
    ctx.close()

    # 2. Nobody enrolled: the set-up, with the key to print
    m2 = copy.deepcopy(m); m2['mfa'] = {'verified': False}
    ctx, pg, pe = open_page(b, m2, '#/admin')
    check('set-up: QR and key shown', pg.locator('.lock-qr').count() == 1 and 'JBSWY3DPEHPK3PXP' in pg.inner_text('.lock-secret'))
    check('set-up: says to print it and keep it offline', pg.locator('.lock-setup button:has-text("Print")').count() == 1)
    check('set-up: enrolled a new authenticator', len(rpcs(pg, 'mfa:enroll')) == 1)
    pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]'); pg.wait_for_timeout(800)
    check('set-up: confirming opens Admin', admin_page(pg))
    check('set-up: verified the new authenticator', any(a and a.get('factorId') == 'f-new' for a in rpcs(pg, 'mfa:verify')))
    check('set-up: fits the screen', nowide(pg))
    ctx.close()

    # 3. Code entered, but 31 minutes ago and Admin not used since: asks again
    m3 = copy.deepcopy(base); m3['rpc']['am_i_admin'] = True; m3['mfa'] = {'ageSec': 31 * 60}; m3['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m3, '#/admin')
    check('idle: asks again after 30 minutes', pg.locator('#lock-code').count() == 1 and not admin_page(pg))
    ctx.close()
    # ...but a fresh code opens straight away
    m3b = copy.deepcopy(base); m3b['rpc']['am_i_admin'] = True; m3b['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m3b, '#/admin')
    check('fresh code: Admin opens without asking', admin_page(pg) and pg.locator('#lock-code').count() == 0)
    ctx.close()

    # 4. A member who isn't admin
    m4 = copy.deepcopy(base); m4['rpc']['am_i_admin'] = False
    ctx, pg, pe = open_page(b, m4, '#/admin')
    check('member: no Admin in the menu', pg.locator('#side a[href="#/admin"]').count() == 0)
    check('member: #/admin goes to the profile', 'admin' not in pg.evaluate('location.hash'))
    check('member: no switch line', pg.locator('#switch-account').count() == 0)
    ctx.close()

    # 5. The office account
    m5 = copy.deepcopy(base); m5['rpc']['am_i_admin'] = True; m5['adm'] = {'backoffice': True, 'staff': True}; m5['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m5, '#/contacts')
    check('office: other pages go to Admin', pg.evaluate('location.hash') == '#/admin' and admin_page(pg))
    side = pg.locator('#side')
    check('office: menu is Admin only', side.locator('a[href="#/contacts"]').count() == 0 and side.locator('a[href="#/settings"]').count() == 0
          and side.locator('a[href="#/admin"]').count() == 1)
    check('office: switch to my profile', side.locator('#switch-account').count() == 1 and 'profile' in side.locator('#switch-account').inner_text().lower())
    check('office: fits the screen', nowide(pg))
    check('office: no page errors', not pe, pe)
    ctx.close()

    # 6. A staff-level member or a staff admin on their own account: no hint of the office account on a fresh device...
    m6 = copy.deepcopy(base); m6['rpc']['am_i_admin'] = False; m6['adm'] = {'staff': True}
    ctx, pg, pe = open_page(b, m6, '#/profile')
    check('staff level: no switch line on a fresh device', pg.locator('#switch-account').count() == 0)
    ctx.close()
    m6b = copy.deepcopy(base); m6b['rpc']['am_i_admin'] = True; m6b['adm'] = {'listed': True, 'kind': 'staff'}; m6b['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m6b, '#/profile')
    check('staff admin: Admin in the menu, no switch line', pg.locator('#side a[href="#/admin"]').count() == 1 and pg.locator('#switch-account').count() == 0)
    ctx.close()
    # ...but once the office account has signed in on this device, its profile can switch back to it
    ctx, pg, pe = open_page(b, m6, '#/profile',
        "localStorage.setItem('fs_other_session', JSON.stringify({kind: 'office', access_token: 'a', refresh_token: 'r'}));")
    check('after the office signed in here: switch to App admin', pg.locator('#switch-account').count() == 1 and pg.locator('#switch-account').inner_text().strip() == 'Switch to App admin', pg.locator('#switch-account').all_inner_texts())
    ctx.close()

    # 7. Admin -> Private events (hidden events 12)
    m7 = copy.deepcopy(m5); T = m7['tables']
    T['businesses'] = T.get('businesses', []) + [{'id': 'bp', 'handle': 'sakura', 'name': 'Sakura Records'}]
    T['profiles'] = T.get('profiles', []) + [{'id': 'p' + str(i), 'handle': 'p' + str(i), 'first_name': f, 'last_name': l, 'email': 'member%d@secret.example' % i}
        for i, (f, l) in enumerate([('Aiko', 'Mori'), ('Kenji', 'Abe'), ('Nadia', 'Quiet'), ('Rosa', 'Vega')])]
    ev = {'timezone': 'Asia/Tokyo', 'city': 'Tokyo', 'venue': 'Bar Nine', 'address': '9 Side Street', 'business_id': 'bp', 'host_id': 'p0', 'translations': None}
    T['events'] = [
        dict(ev, id='h1', title='Label dinner', description='Bring a record.', starts_at='2027-01-15T10:00:00Z', ends_at='2027-01-15T13:00:00Z', visibility='hidden', email_guests=True, series_id='s1', cancelled=False),
        dict(ev, id='h2', title='Old secret night', description=None, starts_at='2026-11-02T10:00:00Z', ends_at=None, visibility='hidden', email_guests=False, series_id=None, cancelled=True),
        dict(ev, id='o1', title='Open night', description=None, starts_at='2027-02-01T10:00:00Z', ends_at=None, visibility='members', email_guests=None, series_id=None, cancelled=False)]
    T['event_organizers'] = [{'event_id': 'h1', 'profile_id': 'p3'}]
    T['event_invites'] = [{'event_id': 'h1', 'profile_id': 'p1'}, {'event_id': 'h1', 'profile_id': 'p3'}]
    T['rsvps'] = [{'event_id': 'h1', 'profile_id': 'p1', 'status': 'going', 'visibility': 'public'}, {'event_id': 'h1', 'profile_id': 'p2', 'status': 'maybe', 'visibility': 'anonymous'}]
    T['guest_invites'] = [{'id': 'g1', 'event_id': 'h1', 'guest_name': 'Ben Guest', 'guest_email': 'ben@secret.example', 'token': 'tok-secret-1', 'rsvp': 'not_going'},
                          # a name that is itself an address is never shown (the function nulls it)
                          {'id': 'g2', 'event_id': 'h1', 'guest_name': 'cara@typed.example', 'guest_email': 'cara@typed.example', 'token': 'tok-secret-2', 'rsvp': None}]
    calls = lambda pg: [a.get('p_event') for a in rpcs(pg, 'admin_event_open')]
    audit = lambda pg: [(x['action'], x['args']) for x in pg.evaluate('window.__adminAudit || []')]
    LIST, VIEW = 'main .aprivate', 'main .aprivate-event'
    openb = lambda pg, i: pg.locator(LIST + ' li[data-id="' + i + '"] button')
    alert = lambda pg, i: pg.locator(LIST + ' li[data-id="' + i + '"] [role=alert]')
    ctx, pg, pe = open_page(b, m7, '#/admin')
    check('private: no call before the screen is opened', rpcs(pg, 'admin_hidden_events') == [])
    pg.locator('.mbar button.menu').click() if W < 900 else None; pg.wait_for_timeout(300); pg.click('#side a[href="#/admin/private"]'); pg.wait_for_selector(LIST + ' li'); txt = pg.inner_text(LIST)
    check('private: the list, newest date first', pg.locator(LIST + ' li').evaluate_all('l => l.map(x => x.dataset.id)') == ['h1', 'h2'], txt)
    check('private: business, date and Open, and the line that opening is recorded', all(x in txt for x in ('Sakura Records', '15 Jan', 'Cancelled', 'Opening one is recorded in the admin log.')) or all(x in txt for x in ('Sakura Records', 'Jan 15', 'Cancelled', 'Opening one is recorded in the admin log.')), txt)
    check('private: no title or place in the list', not any(x in txt for x in ('Label dinner', 'Old secret night', 'Open night', 'Bar Nine', 'Tokyo')), txt)
    check('private: the list opens nothing', calls(pg) == [] and audit(pg) == [])
    check('private: the list fits the screen', nowide(pg))
    openb(pg, 'h1').evaluate('x => { x.click(); x.click(); }'); pg.wait_for_selector(VIEW); txt = pg.inner_text(VIEW)
    check('private: one call and one log row for a press, a double tap too', calls(pg) == ['h1'] and audit(pg) == [('event_open', {'event': 'h1'})], (calls(pg), audit(pg)))
    check('private: the event', all(x in txt for x in ('Label dinner', 'Bring a record.', 'Bar Nine', '9 Side Street', 'Tokyo', 'Sakura Records', 'Repeats', 'Only people invited', 'Invited people, including by email link')), txt)
    check('private: its date in its own timezone', '7:00' in txt and '10:00' in txt, txt)
    check('private: who runs it', 'Aiko Mori, Rosa Vega' in txt, txt)
    check('private: when it was opened, and read only', "It's in the admin log." in txt and 'Read only.' in txt, txt)
    rows = lambda k: [' '.join(x.split()) for x in pg.locator(VIEW + ' [data-part="' + k + '"] li').all_inner_texts()]
    check('private: people and their answers, an anonymous one unnamed', rows('people') == ['Kenji Abe Going', 'Rosa Vega No reply', '— Maybe'], rows('people'))
    check('private: email guests and their answers', rows('guests') == ["Ben Guest Can't make it", '— No reply'], rows('guests'))
    html = pg.inner_html('main')
    check('private: no address, link token or anonymous name on the page', not any(x in html for x in ('secret.example', 'typed.example', 'tok-secret', 'Nadia', 'Quiet')) and '@' not in txt, txt)
    check('private: nothing to press but the way back', pg.locator('main button, main input, main select, main textarea, main form').count() == 0
          and pg.locator('main a').evaluate_all("l => l.map(a => a.getAttribute('href'))") == ['#/admin/private'], html)
    check('private: "hidden" is never said', 'hidden' not in txt.lower(), txt)
    check('private: not kept in the address or the browser', pg.evaluate('location.hash') == '#/admin/private' and 'Label dinner' not in pg.evaluate('JSON.stringify([{...localStorage}, {...sessionStorage}])'))
    check('private: the event fits the screen', nowide(pg))
    pg.click(VIEW + ' .backlink'); pg.wait_for_selector(LIST + ' li')
    check('private: back to the list', pg.locator(VIEW).count() == 0 and calls(pg) == ['h1'])
    openb(pg, 'h1').click(); pg.wait_for_selector(VIEW)
    check('private: another look is another call and another log row', calls(pg) == ['h1', 'h1'] and len(audit(pg)) == 2)
    pg.click(VIEW + ' .backlink'); pg.wait_for_selector(LIST + ' li')
    pg.evaluate("window.__MOCK.tables.events.find(e => e.id === 'h2').visibility = 'members'"); openb(pg, 'h2').click(); pg.wait_for_timeout(300)
    check('private: an event that is no longer private', alert(pg, 'h2').inner_text() == "That event isn't private. Open it the ordinary way.")
    pg.evaluate("window.__MOCK.tables.events = window.__MOCK.tables.events.filter(e => e.id !== 'h2')"); openb(pg, 'h2').click(); pg.wait_for_timeout(300)
    check('private: an event that is gone', alert(pg, 'h2').inner_text() == 'That event is gone.')
    n = len(calls(pg)); pg.evaluate("window.__rpcFailIf = f => f === 'admin_event_open'"); openb(pg, 'h1').click(); pg.wait_for_timeout(1600)
    check('private: a failed open says so and is not tried again by itself', 'Something went wrong' in alert(pg, 'h1').inner_text() and len(calls(pg)) == n + 1)
    pg.evaluate('window.__rpcFailIf = null'); pg.evaluate('window.__MOCK.adm.unlocked = false'); openb(pg, 'h1').click(); pg.wait_for_timeout(300)
    check('private: a refused open says so', alert(pg, 'h1').inner_text() == 'Only admins can see this.')
    check('private: none of those is in the log', len(audit(pg)) == 2)
    pg.evaluate('window.__MOCK.adm.unlocked = true'); openb(pg, 'h1').click(); pg.wait_for_selector(VIEW)
    check('private: the list still works after them', len(audit(pg)) == 3)
    check('private: the people heading', pg.locator(VIEW + ' [data-part="people"] h2').text_content() == 'People')
    # 30 minutes idle with the list or an event on screen: Open and the way back ask for the code, and nothing is opened
    idle = "window.__MOCK.mfa = {ageSec: 31 * 60}; sessionStorage.removeItem('%s')" % 'fs_admin_seen'
    pg.evaluate(idle); pg.click(VIEW + ' .backlink'); pg.wait_for_selector('#lock-code')
    check('private: idle, the way back asks for the code', pg.locator(VIEW).count() == 0 and pg.locator(LIST).count() == 0)
    pg.evaluate("window.__MOCK.mfa = {ageSec: 0}"); pg.reload(); pg.wait_for_selector(LIST + ' li'); n = len(calls(pg))
    pg.evaluate(idle); openb(pg, 'h1').click(); pg.wait_for_selector('#lock-code')
    check('private: idle, Open asks for the code and opens nothing', len(calls(pg)) == n and pg.locator(VIEW).count() == 0)
    check('private: no page errors', not pe, pe)
    ctx.close()
    ctx, pg, pe = open_page(b, m7, '#/admin/private', "window.__rpcFailIf = f => f === 'admin_hidden_events';")
    pg.wait_for_selector(LIST + ' [role=alert]')
    check('private: a list that will not load says so', 'Something went wrong' in pg.inner_text(LIST))
    pg.evaluate('window.__rpcFailIf = null'); pg.click(LIST + ' [role=alert] button'); pg.wait_for_selector(LIST + ' li')
    check('private: Try again loads it', pg.locator(LIST + ' li').count() == 2)
    ctx.close()
    # the year on every event date, the list's and the opened event's, an end on another day too (review-fixes 66)
    for lang in ('en', 'ja', 'es-419'):
        m7y = copy.deepcopy(m7)
        for x in m7y['tables']['profiles']: x['locale'] = lang
        m7y['tables']['events'][0]['ends_at'] = '2027-01-16T13:00:00Z'
        ctx, pg, pe = open_page(b, m7y, '#/admin/private'); pg.wait_for_selector(LIST + ' li')
        date = lambda iso: pg.evaluate("""([l, d]) => new Intl.DateTimeFormat(l, { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric',
            hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Tokyo' }).format(new Date(d))""", [lang, iso])
        got = [pg.locator(LIST + ' li[data-id="' + i + '"] .ajobs-head > .hint').text_content() for i in ('h1', 'h2')]
        check('private: the list shows the year: ' + lang, got == [date('2027-01-15T10:00:00Z'), date('2026-11-02T10:00:00Z')] and '2027' in got[0] and '2026' in got[1], got)
        check('private: the list with years fits the screen: ' + lang, nowide(pg))
        openb(pg, 'h1').click(); pg.wait_for_selector(VIEW); got = pg.locator(VIEW + ' .when').text_content()
        check('private: the opened event shows the year on both dates: ' + lang, got == date('2027-01-15T10:00:00Z') + ' – ' + date('2027-01-16T13:00:00Z') and got.count('2027') == 2, got)
        check('private: the opened event with years fits the screen: ' + lang, nowide(pg) and not pe, pe)
        ctx.close()
    m7n = copy.deepcopy(m7); m7n['tables']['events'] = []
    ctx, pg, pe = open_page(b, m7n, '#/admin/private')
    check('private: none', 'No private events.' in pg.inner_text(LIST)); ctx.close()
    for who, adm in (('a staff admin', {'listed': True, 'kind': 'staff'}), ('a super admin who is not the office', {'listed': True, 'kind': 'super'})):
        m8 = copy.deepcopy(m7); m8['adm'] = adm
        ctx, pg, pe = open_page(b, m8, '#/admin')
        check('private: not shown to ' + who, admin_page(pg) and pg.locator('a[href="#/admin/private"]').count() == 0)
        pg.evaluate("location.hash = '#/admin/private'"); pg.wait_for_timeout(700)
        check('private: its address takes them to Admin: ' + who, pg.evaluate('location.hash') == '#/admin' and pg.locator(LIST).count() == 0)
        check('private: neither function called for ' + who, rpcs(pg, 'admin_hidden_events') == [] and calls(pg) == [])
        ctx.close()
    b.close()
print('errors:', errs)
