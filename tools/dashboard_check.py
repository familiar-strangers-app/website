# Ticket 10: My businesses in the menu, and the dashboard.
#  - no business: a normal, full-strength "+ Add a business" line under Profile; it opens the make-a-business form,
#    which says what counts as a business; making one goes to its dashboard
#  - with businesses: each by name under Profile, opening its dashboard, and a small "+"; more than 3 fold
#  - the lookup failing shows neither a list nor "+ Add a business": a plain line and Try again
#  - the dashboard: Events, Promos and stats, Lists, Business contacts, Inbox, Team, Edit page, each opening its
#    screen (Business contacts has its own test, bizcontacts_check.py); Lists opens the Lists table with only that
#    business's lists
#  - a team member who isn't an admin: no Inbox, Team or Edit page in the menu or on the dashboard; their direct links
#    land on the dashboard; someone outside the team is sent to the public page
#  - the public page has no tools, and shows Manage to admins and team only
#  - the profile editor's "make the page" says what counts as a business; never a browser pop-up
# FS_TEST_PORT=<port> python3 tools/dashboard_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ, B2, B3, B4, B5 = U(90), U(91), U(92), U(93), U(94)
G1, G2, G3 = U(51), U(52), U(53)
SAM = {'id': U(2), 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Rivera', 'city': 'LA', 'roles': 'Radio'}
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
WHAT = 'A business is anything you do under a name: a label, a band, a venue, a night, a project.'
def biz(i, name, handle): return {'id': i, 'name': name, 'handle': handle, 'city': 'Auckland', 'logo_path': None, 'parent_id': None, 'links': [], 'description': 'We put out records.'}
OFFICE = U(95)
def mock(role='admin', extra=0, offices=False, app_admin=False):
    bs = [biz(BIZ, 'Northside Records', 'northside')] + [biz(x, n, hd) for x, n, hd in [(B2, 'Apple Club', 'appleclub'), (B3, 'Blue Room', 'blueroom'), (B4, 'Coda Nights', 'coda'), (B5, 'Delta Sound', 'delta')][:extra]]
    office = [dict(biz(OFFICE, 'Northside Tokyo', 'northside_tokyo'), parent_id=BIZ, city='Tokyo')] if offices else []
    members = ([{'business_id': BIZ, 'profile_id': 'u1', 'role': role}] if role else []) + [{'business_id': BIZ, 'profile_id': SAM['id'], 'role': 'team', 'title': 'A&R'}] \
        + [{'business_id': x['id'], 'profile_id': 'u1', 'role': 'team'} for x in bs[1:]]
    T = {'profiles': [me, SAM], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': bs + office, 'business_members': members, 'business_follows': [],
         'events': [{'id': U(80), 'host_id': 'u1', 'business_id': BIZ, 'title': 'Listening night', 'starts_at': '2027-01-14T07:00:00Z', 'timezone': 'Pacific/Auckland',
                     'translations': {}, 'cancelled': False, 'series_id': None, 'venue': 'The Bar', 'city': 'Auckland', 'poster_path': None}],
         'rsvps': [], 'event_organizers': [], 'connections': [], 'offline_contacts': [], 'work_emails': [],
         'lists': [{'id': G1, 'owner': 'u1', 'business_id': None, 'name': 'Showcase regulars'},
                    {'id': G2, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs'},
                    {'id': G3, 'owner': None, 'business_id': B2, 'name': 'Apple regulars'}],
         'list_members': []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'admin_status': {'listed': True, 'unlocked': True, 'staff': True, 'backoffice': False} if app_admin else None, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'business_follower_count': 12, 'business_boards': [],
                    'business_wire_summary': None, 'my_boards': {'mine': [], 'other': []},
                    'business_inbox_page': {'counts': {'open': 2, 'done': 0, 'all': 2}, 'total': 0, 'kinds': {}, 'rows': []},
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh, init='', wait='main section'):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(wait, timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
hsh = lambda pg: pg.evaluate('location.hash')
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
bizmenu = lambda pg: pg.locator('#side').evaluate("n => [...n.querySelectorAll('a.nav-item')].map(a => a.getAttribute('href'))")   # a business's whole menu
bizname = lambda pg: pg.locator('#side .side-biz strong').all_inner_texts()
side = lambda pg: pg.locator('#side .side-nav')
def menu(pg):
    if PHONE: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(350)
def menu_close(pg):
    if PHONE: pg.evaluate("document.body.classList.remove('drawer')"); pg.wait_for_timeout(300)
bizlinks = lambda pg: [' '.join(x.split()) for x in side(pg).locator('.navbiz a.navbiz-item > span:not(.logo)').all_inner_texts()]
style = lambda loc: loc.evaluate("e => { const s = getComputedStyle(e); return [s.opacity, s.color, s.fontWeight, s.fontSize].join('|') }")
dash = lambda pg: pg.locator('main .dash')
tile = lambda pg, key: pg.locator(f'main .dash [data-section="{key}"]')

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. No business: a full-strength "+ Add a business" under Profile
    ctx, pg = open_page(b, mock(role=None), '#/profile')
    menu(pg)
    add = side(pg).locator('a.navbiz-add')
    check('no business: "+ Add a business" in the menu', add.count() == 1 and add.inner_text().strip() == 'Add a business' and add.is_visible(), side(pg).inner_text()[:200])
    other = side(pg).locator('a.nav-item[href="#/notes"]')
    check('full strength: looks like the other menu lines', add.count() == 1 and style(add) == style(other), [style(add) if add.count() else '', style(other)])
    order = side(pg).evaluate("n => [...n.querySelectorAll('a.nav-item')].map(a => a.getAttribute('href'))")
    check('it sits under Profile', order[:2] == ['#/profile', '#/contacts/businesses/new'], order)
    check('no small "+" and no business names', side(pg).locator('.navbiz-plus, a.navbiz-item').count() == 0)
    add.click(); pg.wait_for_timeout(1000)
    form = pg.locator('main .newpanel').first
    check('it opens the make-a-business form', form.is_visible() and form.locator('input').first.evaluate('e => e === document.activeElement'), hsh(pg))
    check('the form says what counts as a business', WHAT in form.inner_text(), form.inner_text()[:300])
    form.locator('input').nth(0).fill('The Midnight Band'); form.locator('input').nth(1).fill('midnightband')
    form.locator('button.btn').dblclick(); pg.wait_for_timeout(1500)
    made = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'businesses' and w['op'] == 'insert']
    check('making one saves it, once', len(made) == 1 and made[0].get('name') == 'The Midnight Band' and made[0].get('created_by') == 'u1', made)
    check('and goes to its dashboard', hsh(pg) == '#/b/midnightband/manage' and dash(pg).count() == 1, hsh(pg))
    menu(pg)
    check('its own menu took over', bizname(pg) == ['The Midnight Band'], bizname(pg))
    menu_close(pg); pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(900); menu(pg)
    check('the new business is in the menu without a reload', bizlinks(pg) == ['The Midnight Band'] and side(pg).locator('a.navbiz-add').count() == 0, bizlinks(pg))
    ctx.close()

    # 2. The lookup fails: neither a wrong list nor "+ Add a business"; a plain line and Try again
    ctx, pg = open_page(b, mock(), '#/profile', init='window.__tableFail = { business_members: true };')
    pg.wait_for_timeout(2000)
    menu(pg)
    check('failed lookup: no business list', side(pg).locator('a.navbiz-item, .navbiz-plus').count() == 0, side(pg).inner_text()[:300])
    check('failed lookup: no "+ Add a business"', side(pg).locator('a.navbiz-add').count() == 0)
    fl = side(pg).locator('.navbiz-failed')
    check('failed lookup: says so, with Try again', fl.count() == 1 and "couldn't" in fl.inner_text().lower() and fl.locator('button', has_text='Try again').is_visible(), fl.inner_text() if fl.count() else '')
    pg.evaluate('window.__tableFail = {}')
    fl.locator('button', has_text='Try again').click(); pg.wait_for_timeout(800)
    check('Try again shows your businesses', bizlinks(pg) == ['Northside Records'] and side(pg).locator('.navbiz-failed').count() == 0, bizlinks(pg))
    check('focus goes to what replaced Try again', pg.evaluate("!!document.activeElement.closest('#side .navbiz')"), pg.evaluate('document.activeElement.outerHTML.slice(0, 120)'))
    ctx.close()

    # 2b. The team read fails on a business's screens: a plain line and Try again, never sent away or Manage hidden on a guess
    for path in ('manage', '', 'team'):
        at = '#/b/northside' + ('/' + path if path else '')
        ctx, pg = open_page(b, mock(), at, init='window.__tableFail = { business_members: true };')
        pg.wait_for_timeout(1800)
        main = pg.locator('main')
        check(f'team read failed on {at or "the public page"}: stays put, says so, Try again', hsh(pg) == at and "couldn't check who's on" in main.inner_text().lower()
              and main.locator('button', has_text='Try again').count() == 1 and dash(pg).count() == 0, [hsh(pg), main.inner_text()[:200]])
        if path == 'manage':
            pg.evaluate('window.__tableFail = {}')
            main.locator('button', has_text='Try again').click(); pg.wait_for_timeout(1200)
            check('Try again opens the dashboard', hsh(pg) == at and dash(pg).count() == 1, hsh(pg))
        ctx.close()
    # the events read fails: the Events tile says nothing about how many are coming
    ctx, pg = open_page(b, mock(), '#/b/northside/manage', init='window.__tableFail = { events: true };')
    pg.wait_for_timeout(1800)
    ev = tile(pg, 'events').inner_text() if tile(pg, 'events').count() else ''
    check('events failed: the tile never says none (or how many)', ev and 'no events' not in ev.lower() and 'coming up' not in ev.lower(), ev)
    ctx.close()

    # 3. One business: by name under Profile, opening its dashboard, with a small "+"
    ctx, pg = open_page(b, mock(), '#/profile')
    menu(pg)
    check('your business by name in the menu', bizlinks(pg) == ['Northside Records'], bizlinks(pg))
    check('it opens its dashboard', side(pg).locator('a.navbiz-item[href="#/b/northside/manage"]').count() == 1)
    plus = side(pg).locator('.navbiz-plus')
    check('a small "+" to add another', plus.count() == 1 and plus.get_attribute('aria-label') == 'Add a business' and plus.get_attribute('href') == '#/contacts/businesses/new' and plus.is_visible())
    box = plus.bounding_box() or {}
    check('the "+" is at least 44 by 44 to tap', box.get('width', 0) >= 44 and box.get('height', 0) >= 44, box)
    check('no full "+ Add a business" line', side(pg).locator('a.navbiz-add').count() == 0)
    order = side(pg).evaluate("n => [...n.querySelectorAll('a.nav-item')].map(a => a.getAttribute('href'))")
    check('under Profile, before Updates', order[:3] == ['#/profile', '#/b/northside/manage', '#/notes'], order)
    ctx.close()

    # 4. Five businesses: three show, the rest fold
    ctx, pg = open_page(b, mock(extra=4), '#/profile')
    menu(pg)
    check('more than three: the first three, A to Z', bizlinks(pg) == ['Apple Club', 'Blue Room', 'Coda Nights'], bizlinks(pg))
    more = side(pg).locator('.navbiz-more')
    check('and "2 more"', more.count() == 1 and more.inner_text().strip() == '2 more' and more.get_attribute('aria-expanded') == 'false', more.inner_text() if more.count() else '')
    more.click(); pg.wait_for_timeout(200)
    check('unfolds to all five', bizlinks(pg) == ['Apple Club', 'Blue Room', 'Coda Nights', 'Delta Sound', 'Northside Records'], bizlinks(pg))
    check('then folds again', side(pg).locator('.navbiz-more').inner_text().strip() == 'Show fewer')
    ctx.close()
    # the business you're in has the menu to itself, even one that is folded away in yours
    ctx, pg = open_page(b, mock(extra=4), '#/b/northside/manage')
    menu(pg)
    check('the business you have open has its menu, though folded in yours', bizname(pg) == ['Northside Records'], bizname(pg))
    ctx.close()
    # it stays open on a screen reached from it: its events
    ctx, pg = open_page(b, mock(extra=4), '#/events/by/northside')
    menu(pg)
    check('its events keep the business open in the menu', bizname(pg) == ['Northside Records'] and side(pg).locator('a.nav-item.on[href="#/events/by/northside"]').count() == 1,
          bizmenu(pg))
    ctx.close()
    # a long unbroken name wraps inside the menu
    m = mock(); m['tables']['businesses'][0]['name'] = 'Northsiderecordsandfriendsandneighboursandeveryoneelse'
    ctx, pg = open_page(b, m, '#/profile')
    menu(pg)
    check('a long name wraps inside the menu', side(pg).evaluate("n => n.scrollWidth <= n.clientWidth + 1"), side(pg).evaluate("n => [n.scrollWidth, n.clientWidth]"))
    ctx.close()

    # 5. The dashboard, as an admin
    ctx, pg = open_page(b, mock(), '#/b/northside/manage')
    check('the dashboard opens with the business name', pg.locator('main h1').inner_text() == 'Northside Records' and dash(pg).count() == 1, pg.locator('main').inner_text()[:200])
    keys = dash(pg).evaluate("n => [...n.querySelectorAll('[data-section]')].map(e => e.getAttribute('data-section'))")
    check('admin: Events, Promos and stats, Lists, Business contacts, Inbox, Team, Edit page', keys == ['events', 'promos', 'lists', 'contacts', 'inbox', 'team', 'edit'], keys)
    heads = [x.strip() for x in dash(pg).locator('[data-section] h2').all_text_contents()]
    check('section headings', heads == ['Events', 'Promos and stats', 'Lists', 'Business contacts', 'Inbox', 'Team', 'Edit page'], heads)
    want = {'events': ['#/events/by/northside', '#/b/northside/new-event'], 'promos': ['#/b/northside/promos', '#/b/northside/stats'],
            'lists': [f'#/contacts/lists/of/{BIZ}'], 'contacts': ['#/b/northside/contacts'], 'inbox': ['#/b/northside/inbox'], 'team': ['#/b/northside/team'], 'edit': ['#/b/northside/edit']}
    for k, hrefs in want.items():
        got = tile(pg, k).evaluate("n => [...n.querySelectorAll('a')].map(a => a.getAttribute('href'))")
        check(f'{k}: links to the existing screens', all(x in got for x in hrefs), got)
    check('inbox shows how many are open', '2 new' in tile(pg, 'inbox').inner_text(), tile(pg, 'inbox').inner_text())
    check('a way to the public page', pg.locator('main a[href="#/b/northside"]').count() >= 1)
    check('fits the screen', nowide(pg))
    menu(pg)
    sub = bizmenu(pg)
    check('the menu shows its sections', sub == ['#/b/northside/manage', '#/b/northside/team', '#/b/northside/contacts', '#/b/northside/inbox', '#/events/by/northside', '#/b/northside/promos', '#/help', f'#/contacts/lists/of/{BIZ}', '#/b/northside/edit'], sub)
    check('its page is lit in the menu, not Contacts', side(pg).locator('a.nav-item.on[href="#/b/northside/manage"]').count() == 1 and side(pg).locator('a.nav-item.on[href="#/contacts"]').count() == 0)
    menu_close(pg)
    pg.screenshot(path=f'/tmp/k/dashboard_{W}.png', full_page=True)
    # Lists: the Lists table, only this business's lists
    tile(pg, 'lists').locator('a').first.click(); pg.wait_for_timeout(1200)
    names = pg.locator('.dt[data-table="lists"] [data-id] strong').all_inner_texts()
    check('Lists opens the Lists table with only its lists', hsh(pg) == f'#/contacts/lists/of/{BIZ}' and names == ['Northside VIPs'], [hsh(pg), names])
    check('says whose and offers all lists', 'Northside Records' in pg.locator('main .listsof').inner_text() and pg.locator('main .listsof a[href="#/contacts/lists"]').count() == 1)
    ctx.close()
    # Team: the team screen, with the admin tools that left the public page
    ctx, pg = open_page(b, mock(), '#/b/northside/manage')
    tile(pg, 'team').locator('a[href="#/b/northside/team"]').click(); pg.wait_for_timeout(1200)
    main = pg.locator('main').inner_text()
    check('Team opens the team screen', hsh(pg) == '#/b/northside/team' and 'Sam Rivera' in main and pg.locator('main button', has_text='Make admin').count() == 1, main[:300])
    check('invite to the team and add an office are here', pg.locator('main .headrow button', has_text='Add to the team').count() == 1 and pg.locator('main .headrow button', has_text='Add an office').count() == 1)
    check('back goes to the dashboard', pg.locator('main a.backlink[href="#/b/northside/manage"]').count() == 1)
    # Remove asks first, naming the person; Cancel keeps them
    pg.locator('main li.person', has_text='Sam Rivera').locator('button', has_text='Remove').click(); pg.wait_for_timeout(300)
    dl = pg.locator('dialog.appdialog[open]')
    check('Remove asks first, naming them', dl.count() == 1 and 'Sam Rivera' in dl.inner_text(), dl.inner_text() if dl.count() else '')
    dl.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)
    dels = lambda: rpcs(pg, 'team_remove')   # ticket 12: through team_remove, never a direct delete (teaminvite_check.py)
    check('Cancel keeps them', not dels() and pg.locator('main li.person', has_text='Sam Rivera').count() == 1)
    # a failed remove says so and keeps the dialog open
    pg.evaluate("window.__rpcFailIf = (fn) => { if (fn === 'team_remove') { window.__rpcFailIf = null; return true; } return false; }")
    pg.locator('main li.person', has_text='Sam Rivera').locator('button', has_text='Remove').click(); pg.wait_for_timeout(300)
    dl = pg.locator('dialog.appdialog[open]')
    dl.locator('button.danger').click(); pg.wait_for_timeout(400)
    check('a failed remove says so', dl.count() == 1 and dl.locator('[role=alert]').is_visible(), dl.inner_text() if dl.count() else '')
    dl.locator('button.danger').click(); pg.wait_for_timeout(800)
    check('then removes them', len(dels()) == 2 and not [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'business_members' and w['op'] == 'delete'] and pg.locator('dialog.appdialog[open]').count() == 0, dels())
    # An invite can't be sent twice (ticket 12: the team is joined by invite, teaminvite_check.py)
    pg.locator('main .headrow button', has_text='Add to the team').click(); pg.wait_for_timeout(200)
    pg.locator('main .newpanel').first.locator('input').first.fill('sam')
    pg.locator('main .newpanel').first.locator('button.btn').dblclick(); pg.wait_for_timeout(800)
    adds = rpcs(pg, 'team_invite')
    check('Invite to the team: one invite for a double tap', len(adds) == 1, adds)
    ctx.close()
    # Edit page: saving a new name goes to the dashboard and the menu shows it at once
    ctx, pg = open_page(b, mock(), '#/b/northside/edit', wait='main form')
    name = pg.locator('main form input[maxlength="120"]').first
    name.fill('Northside Music')
    pg.locator('main form > .btns button.btn', has_text='Save').click(); pg.wait_for_timeout(1500)
    menu(pg)
    check('saving the page goes to the dashboard', hsh(pg) == '#/b/northside/manage' and pg.locator('main h1').first.inner_text() == 'Northside Music', hsh(pg))
    check('the new name is in the menu without a reload', bizname(pg) == ['Northside Music'], bizname(pg))
    ctx.close()
    # Edit, Inbox, Promos and Stats screens open, with a way back to the dashboard
    for path, sel in (('edit', 'main form'), ('inbox', 'main .bizinbox')):
        ctx, pg = open_page(b, mock(), '#/b/northside/' + path)
        check(f'{path} still opens for an admin', hsh(pg) == '#/b/northside/' + path and pg.locator(sel).count() >= 1, hsh(pg))
        ctx.close()
    ctx, pg = open_page(b, mock(), '#/b/northside/inbox')
    check('inbox: back goes to the dashboard', pg.locator('main a.backlink[href="#/b/northside/manage"]').count() == 1)
    ctx.close()

    # 6. A team member who isn't an admin
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/manage')
    keys = dash(pg).evaluate("n => [...n.querySelectorAll('[data-section]')].map(e => e.getAttribute('data-section'))")
    check('team: Events, Promos and stats, Lists, Business contacts only', keys == ['events', 'promos', 'lists', 'contacts'], keys)
    main = pg.locator('main').inner_text()
    check('team: no Inbox, Team or Edit page doors', all(pg.locator(f'main a[href="#/b/northside/{x}"]').count() == 0 for x in ('inbox', 'team', 'edit', 'new-event')), main[:300])
    check('team: the inbox is never asked for', not rpcs(pg, 'business_inbox_page'))
    menu(pg)
    sub = bizmenu(pg)
    check('team: the menu shows only what they may use', sub == ['#/b/northside/manage', '#/b/northside/contacts', '#/events/by/northside', '#/b/northside/promos', '#/help', f'#/contacts/lists/of/{BIZ}'], sub)
    ctx.close()
    for path in ('inbox', 'team', 'edit'):
        ctx, pg = open_page(b, mock(role='team'), '#/b/northside/' + path)
        check(f'team: a direct link to {path} lands on the dashboard', hsh(pg) == '#/b/northside/manage' and dash(pg).count() == 1, hsh(pg))
        ctx.close()
    # someone outside the team
    ctx, pg = open_page(b, mock(role=None), '#/b/northside/manage')
    check('outside the team: the dashboard sends you to the public page', hsh(pg) == '#/b/northside' and dash(pg).count() == 0, hsh(pg))
    check('outside the team: no Manage', pg.locator('main a[href="#/b/northside/manage"]').count() == 0)
    ctx.close()
    ctx, pg = open_page(b, mock(role=None), '#/b/northside/team')
    check('outside the team: the team screen sends you to the public page', hsh(pg) == '#/b/northside', hsh(pg))
    ctx.close()
    ctx, pg = open_page(b, mock(role=None), f'#/contacts/lists/of/{BIZ}')
    pg.wait_for_timeout(500)
    names = pg.locator('.dt[data-table="lists"] [data-id] strong').all_inner_texts()
    check('outside the team: its lists address lands on your own lists', hsh(pg) == '#/contacts/lists' and 'Northside VIPs' not in names and pg.locator('main .listsof').count() == 0, [hsh(pg), names])
    ctx.close()
    # a Familiar Strangers admin outside the team keeps Promos and Stats on the public page
    ctx, pg = open_page(b, mock(role=None, app_admin=True), '#/b/northside')
    check('app admin outside the team: Promos and Stats on the public page', pg.locator('main a[href="#/b/northside/stats"]').count() == 1 and pg.locator('main a[href="#/b/northside/promos"]').count() == 1
          and pg.locator('main a[href="#/b/northside/manage"]').count() == 0)
    ctx.close()
    ctx, pg = open_page(b, mock(role=None), '#/b/northside')
    check('members outside the team: no Promos or Stats', pg.locator('main a[href="#/b/northside/stats"], main a[href="#/b/northside/promos"]').count() == 0)
    ctx.close()

    # 7. The public page: what a visitor sees, plus Manage for the team
    ctx, pg = open_page(b, mock(role=None, offices=True), '#/b/northside')
    main = pg.locator('main').inner_text()
    check('a visitor still sees its offices', pg.locator('main a[href="#/b/northside_tokyo"]').count() == 1 and '1 office' in main.lower(), main[:400])
    check('a visitor sees no Manage', pg.locator('main a[href="#/b/northside/manage"]').count() == 0)
    ctx.close()
    # dec-design 01: plurals read right at 1
    for n, want in ((1, '1 follower'), (2, '2 followers')):
        m = mock(role=None); m['rpc']['business_follower_count'] = n
        ctx, pg = open_page(b, m, '#/b/northside')
        line = pg.locator('main p.hint', has_text='@northside').first.inner_text()
        check(f'plurals: {want}', line.endswith(' · ' + want), line)
        ctx.close()
    for role in ('admin', 'team'):
        ctx, pg = open_page(b, mock(role=role), '#/b/northside')
        main = pg.locator('main').inner_text()
        mg = pg.locator('main a[href="#/b/northside/manage"]')
        check(f'{role}: Manage on the public page', mg.count() == 1 and mg.inner_text().strip() == 'Manage', main[:200])
        tools = [x for x in ('edit', 'inbox', 'promos', 'stats', 'network', 'new-event', 'team') if pg.locator(f'main a[href="#/b/northside/{x}"]').count()]
        check(f'{role}: no tools on the public page', not tools and pg.locator('main button', has_text='Make admin').count() == 0
              and pg.locator('main button', has_text='Add a person').count() == 0 and pg.locator('main button', has_text='Add an office').count() == 0, tools)
        check(f'{role}: what a visitor sees stays', all(x.lower() in main.lower() for x in ('We put out records.', 'Follow', 'Share', 'Sam Rivera', "How you're linked")), main[:400])
        check(f'{role}: the inbox is not asked for here', not rpcs(pg, 'business_inbox_page'))
        ctx.close()

    # 8. The profile editor's "make the page" says what counts as a business
    ctx, pg = open_page(b, mock(role=None), '#/profile/edit', wait='main form')
    pg.locator('button', has_text='Add a work email').click(); pg.wait_for_timeout(200)
    row = pg.locator('.workrow').last
    row.locator('input[type=email]').fill('tim@band.com'); row.locator('input[list]').fill('Night Shift'); row.locator('input[list]').press('Tab'); pg.wait_for_timeout(200)
    offer = row.locator('.bizoffer')
    check('profile: the offer says what counts as a business', offer.is_visible() and WHAT in offer.inner_text(), offer.inner_text() if offer.count() else '')
    ctx.close()

    check('never a browser pop-up', not popups, popups)
print('errors:', errs)
