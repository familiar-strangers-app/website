# New-look 64: the signed-in frame. The phone's header, and the three menus (a member's, a business's, App admin's), for a
# member, a team member who isn't an admin, a staff admin and the app owner's account. Checks:
#  - each menu's items and their order, and what each person must not see
#  - one black item, the right one, with aria-current; none lights twice
#  - the header's middle in each of the three places, and the open menu's top
#  - the menus ask the database for nothing: the inbox isn't counted, and App admin's menu is drawn round the lock
# Run against ui_check's stub: python3 tools/frame_check.py [390|1280]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W < 900
SHOTS = os.environ.get('FS_SHOTS')   # a folder for pictures of each menu; none by default
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-%012d' % n
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)

NAMES = [('Northside Records', 'northside'), ('Apple Club', 'appleclub'), ('Blue Room', 'blueroom'), ('Coda Nights', 'coda'), ('Delta Sound', 'delta')]
BIZ, OTHER = U(1), U(50)
STAFF = {'listed': True, 'unlocked': True, 'staff': True, 'backoffice': False, 'kind': 'staff'}
STATS = {'tiles': {k: 0 for k in ('active', 'members', 'new_members', 'new_invited', 'connections', 'by_scan', 'events', 'event_businesses', 'checked_in', 'rsvps')}}
OWNER = {'listed': True, 'unlocked': True, 'staff': True, 'backoffice': True, 'kind': 'super'}
def mock(role=None, count=1, adm=None, logo=None, notes=0, name=None):
    """role: mine in each of the first `count` businesses; None: in no business."""
    me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
          'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
    biz = lambda i, n, hd: {'id': i, 'name': n, 'handle': hd, 'city': 'Auckland', 'logo_path': None, 'parent_id': None, 'links': [], 'description': 'Records.'}
    mine = [biz(U(i + 1), n, hd) for i, (n, hd) in enumerate(NAMES[:count])] if role else []
    if mine: mine[0]['logo_path'] = logo; mine[0]['name'] = name or mine[0]['name']
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'adm': adm or {},
            'notes': [{'id': n + 1, 'kind': 'board_approved', 'created_at': f'2026-12-0{n + 1}T09:00:00+00:00', 'seen': False, 'board_id': 'bd1', 'board': 'Sync rights'} for n in range(notes)],
            'tables': {'profiles': [me], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'businesses': mine + [biz(OTHER, 'Radio Sur', 'radiosur')],
                       'business_members': [{'business_id': b['id'], 'profile_id': 'u1', 'role': role} for b in mine], 'business_follows': [], 'events': [], 'rsvps': [],
                       'event_organizers': [], 'connections': [], 'offline_contacts': [], 'work_emails': [], 'lists': [], 'list_members': []},
            'rpc': {'am_i_admin': bool(adm),  'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'business_follower_count': 1, 'business_boards': [],
                    'business_wire_summary': None, 'my_boards': {'mine': [], 'others': [], 'invites': []}, 'wire_sender_stats': {'totals': {}, 'rows': [], 'total': 0}, 'my_feedback': [], 'admin_stats': STATS, 'business_contacts_table': {'counts': {}, 'total': 0, 'rows': []}, 'admin_signups': [], 'admin_wire_counts': {}, 'admin_wire_pen': [],
                    'business_inbox_page': {'counts': {'open': 2, 'done': 0, 'all': 2}, 'total': 0, 'kinds': {}, 'rows': []},
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
def open_page(b, m, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('**/storage/v1/object/public/media/**', lambda r: r.fulfill(status=200, content_type='image/svg+xml', body='<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><rect width="20" height="20"/></svg>'))
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(700)
    return ctx, pg
def go(pg, hsh): pg.evaluate('h => { location.hash = h; }', hsh); pg.wait_for_timeout(800)
rpcs = lambda pg, fn: [r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
hsh = lambda pg: pg.evaluate('location.hash')
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
def menu(pg, shot=None):
    if PHONE: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(350)
    if SHOTS and shot: pg.screenshot(path=f'{SHOTS}/{shot}_{W}.png')
def menu_close(pg):
    if PHONE: pg.locator('#side .side-close').click(); pg.wait_for_timeout(300)
# The whole menu, top to bottom, as a person reads it: "# People" a heading, "[Search]" the box, "---" the line
READ = """() => { const out = [], seen = e => e.getClientRects().length > 0, own = e => [...e.querySelectorAll('span,strong')].filter(s => !s.matches('.logo,.navcount,.navdot')).map(s => s.textContent).join('') || e.textContent;
  const walk = n => { for (const e of n.children) { if (!seen(e) || e.matches('.side-top, .speaker')) continue;   // the speaker beside "Back to …": sounds_check.py
    if (e.matches('.navgroup')) out.push('# ' + e.textContent);
    else if (e.matches('form.side-search')) out.push('[' + e.querySelector('input').placeholder + ']');
    else if (e.matches('select')) out.push('<' + e.selectedOptions[0].textContent + '>');
    else if (e.matches('.navbiz-plus')) out.push('+');
    else if (e.matches('.side-label, .side-biz')) out.push('= ' + own(e));
    else if (e.matches('a, button')) out.push(own(e).trim());
    else { if (e.matches('.side-foot')) out.push('---'); walk(e); } } };
  walk(document.querySelector('#side')); return out; }"""
read = lambda pg: pg.evaluate(READ)
hrefs = lambda pg: pg.evaluate("[...document.querySelectorAll('#side a.nav-item')].map(a => a.getAttribute('href'))")
black = lambda pg: pg.evaluate("[...document.querySelectorAll('#side .on, #side [aria-current]')].map(a => a.getAttribute('href') + '|' + a.classList.contains('on') + '|' + a.getAttribute('aria-current'))")
lit = lambda pg, to: black(pg) == [to + '|true|page']
FIND = ['[Search everything]'] if not PHONE else []
END = ['<English>', 'Sign out', 'Terms', 'Privacy']
YOU = ['# You', 'Profile and card']
REST = ['Inbox', '# Network', 'Contacts', 'Businesses', '# What’s on', 'Events', 'Boards', 'News wire', '---', 'Help', 'Send us a message', 'Settings']
curly = lambda xs: [x.replace("'", '’') for x in xs]
is_menu = lambda pg, want: curly(read(pg)) == curly(want)
def middle(pg):
    return pg.evaluate("(() => { const a = document.querySelector('.mbar').children[1]; return [a.textContent.trim(), a.getAttribute('href'), a.className]; })()")
searchbtn = lambda pg: pg.locator('.mbar a[href="#/search"]').count()
def top_says(pg, who):
    """With the menu open on a phone: the close button, Familiar Strangers and the speaker, on top of whatever page is behind"""
    if not PHONE: return
    top = pg.evaluate("""(() => { const at = (x, y) => document.elementFromPoint(x, y), t = document.querySelector('#side .side-top');
      return [[...t.children].map(e => e.getAttribute('aria-label') || e.textContent), !!at(34, 30).closest('.side-close'), !!at(innerWidth / 2, 30).closest('#side .dymo'), !!at(document.querySelector('#side .side-top .speaker').getBoundingClientRect().x + 20, 30).closest('.speaker')]; })()""")
    check(who + ': the open menu starts with Close, Familiar Strangers and the speaker', top == [['Close', 'Familiar Strangers', 'Turn sound on'], True, True, True], top)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # ---- a member ----
    ctx, pg = open_page(b, mock(notes=3), '#/profile')
    if PHONE:
        check('member: the header says Familiar Strangers and opens the profile', middle(pg)[:2] == ['Familiar Strangers', '#/profile'], middle(pg))
        check('member: a search button in the header', searchbtn(pg) == 1)
    menu(pg, 'member')
    check('member, no business: the menu, in order', is_menu(pg, FIND + YOU + ['Add a business'] + REST + END), read(pg))
    check('member: the count beside Inbox', pg.locator('#side a[href="#/notes"] .navcount').all_inner_texts() == ['3'])
    check('member: no App admin, no switch, no "+"', pg.locator('#side a[href^="#/admin"], #side #switch-account, #side .navbiz-plus').count() == 0)
    check('member: Profile and card is black', lit(pg, '#/profile'), black(pg))
    top_says(pg, 'member')
    if PHONE:
        check('member: the open menu fills the phone', pg.evaluate("document.querySelector('#side').getBoundingClientRect().width") == W)
        check('member: no second search box in the open menu', not pg.locator('#side .side-search').is_visible())
    menu_close(pg)
    # what is black: one item each
    for at, want in (('#/contacts', '#/contacts'), ('#/contacts/lists', '#/contacts'), ('#/contacts/businesses', '#/contacts/businesses'), ('#/contacts/businesses/following', '#/contacts/businesses'),
                     ('#/b/radiosur', '#/contacts/businesses'), ('#/events', '#/events'), ('#/boards', '#/boards'), ('#/wire', '#/wire'), ('#/notes', '#/notes'), ('#/help', '#/help'),
                     ('#/feedback', '#/feedback'), ('#/settings', '#/settings')):
        go(pg, at); check(f'member: {at} lights {want}, and nothing else', lit(pg, want), black(pg))
    if PHONE: go(pg, '#/events'); check('member: the dot on the menu button, with something unread', pg.locator('.mbar .menu .navdot').count() == 1)
    go(pg, '#/feedback'); check('Send us a message is also its page’s heading', pg.locator('main h1').inner_text() == 'Send us a message')
    ctx.close()

    # ---- a member with businesses ----
    ctx, pg = open_page(b, mock('admin'), '#/profile')
    menu(pg)
    check('one business: by name, with the "+", no "Add a business" line', is_menu(pg, FIND + YOU + ['Northside Records', '+'] + REST + END), read(pg))
    row = pg.locator('#side .navbiz-item')
    check('one business: no logo, so its initials in a square', row.locator('.logo').inner_text() == 'NR' and row.locator('.logo').evaluate("e => [getComputedStyle(e).borderRadius, e.offsetWidth === e.offsetHeight]") == ['0px', True])
    row.click(); pg.wait_for_timeout(900)
    check('one business: opens its dashboard', hsh(pg) == '#/b/northside/manage', hsh(pg))
    ctx.close()
    ctx, pg = open_page(b, mock('admin', logo='l/' + U(7) + '/logo.png'), '#/profile')
    check('a business with a logo shows it', pg.locator('#side .navbiz-item .logo img').count() == 1); ctx.close()
    ctx, pg = open_page(b, mock('admin', count=5), '#/profile')
    menu(pg)
    check('five businesses: three, "2 more" and the "+"', read(pg)[len(FIND):len(FIND) + 8] == YOU + ['Apple Club', 'Blue Room', 'Coda Nights', '2 more', '+', 'Inbox'], read(pg))
    pg.locator('.navbiz-more').click(); pg.wait_for_timeout(200)
    check('unfolded: all five and "Show fewer"', read(pg)[len(FIND) + 2:len(FIND) + 9] == ['Apple Club', 'Blue Room', 'Coda Nights', 'Delta Sound', 'Northside Records', 'Show fewer', '+'], read(pg))
    ctx.close()
    ctx, pg = open_page(b, mock('admin'), '#/b/northside/manage', init='window.__tableFail = { business_members: true };')
    pg.wait_for_timeout(1800); menu(pg)
    check('the lookup failed: your own menu, says so, Try again', any("load your businesses" in x for x in pg.locator('#side .navbiz-failed').all_inner_texts()) and pg.locator('#side .navbiz-item, #side .navbiz-add').count() == 0, read(pg))
    pg.evaluate('window.__tableFail = {}'); pg.locator('#side .navbiz-failed button').click(); pg.wait_for_timeout(900)
    check('Try again on a business’s page: its menu takes over, with the focus in it', read(pg)[:2] == ['Back to Tim Bern', '= Northside Records'] and pg.evaluate("!!document.activeElement.closest('#side')"), read(pg))
    if PHONE: check('and the header follows', middle(pg)[1] == '#/b/northside/manage', middle(pg))
    ctx.close()
    # a slow lookup: what was typed in search meanwhile stays
    if not PHONE:
        ctx, pg = open_page(b, mock('admin'), '#/events/by/northside', init='window.__hold = { business_members: 1 };')
        check('lookup still out: your own menu meanwhile', pg.locator('#side .side-biz').count() == 0 and pg.locator('#side .navbiz a').count() == 0, read(pg))
        pg.locator('.side-search input').fill('wine')
        pg.evaluate("window.__release('business_members')"); pg.wait_for_timeout(700)
        check('it answers: the business’s menu, with what was typed and the focus kept', pg.locator('#side .side-biz').count() == 1 and pg.locator('.side-search input').input_value() == 'wine'
              and pg.evaluate("document.activeElement.matches('.side-search input')"), read(pg))
        ctx.close()

    # ---- a business's menu ----
    ADMIN = ['Back to Tim Bern', '= Northside Records'] + FIND + ['Our page', 'Team', 'Contacts', 'Inbox', '# What we run', 'Events', 'Wires', '---', 'Help', 'Lists', 'Edit page']
    TEAM = [x for x in ADMIN if x not in ('Team', 'Inbox', 'Edit page')]
    for role, want in (('admin', ADMIN), ('team', TEAM)):
        ctx, pg = open_page(b, mock(role), '#/b/northside/contacts')
        if PHONE:
            check(f'business, {role}: the header has its logo and name, and opens its page', middle(pg)[:2] == ['NRNorthside Records', '#/b/northside/manage'], middle(pg))
            check(f'business, {role}: a search button in the header', searchbtn(pg) == 1)
        menu(pg, 'business_' + role)
        check(f'business, {role}: the menu, in order', is_menu(pg, want), read(pg))
        check(f'business, {role}: no Sign out, language, "+", switch or other business', pg.locator('#side select, #side .side-meta, #side .navbiz, #side .legal').count() == 0)
        check(f'business, {role}: no counts', pg.locator('#side .navcount').count() == 0)
        check(f'business, {role}: the menu never asks for the inbox', not rpcs(pg, 'business_inbox_page'))
        top_says(pg, f'business, {role}')
        check(f'business, {role}: Back to opens your profile', pg.locator('#side .side-back').get_attribute('href') == '#/profile')
        check(f'business, {role}: fits the screen', nowide(pg))
        ctx.close()
    ctx, pg = open_page(b, mock('admin'), '#/b/northside/manage')
    for at, want in (('manage', 'manage'), ('team', 'team'), ('contacts', 'contacts'), ('inbox', 'inbox'), ('promos', 'promos'), ('stats', 'promos'), ('edit', 'edit')):
        go(pg, '#/b/northside/' + at); check(f'business: {at} lights {want}, and nothing else', lit(pg, '#/b/northside/' + want), black(pg))
    go(pg, '#/b/northside/new-event'); check('business: a new event lights Events', lit(pg, '#/events/by/northside'), black(pg))
    go(pg, '#/events/by/northside'); check('business: its events light Events', lit(pg, '#/events/by/northside'), black(pg))
    go(pg, '#/contacts/lists/of/' + BIZ); check('business: its lists light Lists', lit(pg, '#/contacts/lists/of/' + BIZ), black(pg))
    go(pg, '#/b/northside/stats'); go(pg, '#/b/northside/promos')
    check('business: the News wire stats page is still a link on Wires', pg.locator('main a[href="#/b/northside/stats"]').count() >= 1)
    # everywhere else it's your own menu
    for at, want in (('#/b/northside', '#/contacts/businesses'), ('#/help', '#/help'), ('#/profile', '#/profile')):
        go(pg, at); check(f'{at}: your own menu, {want} black', pg.locator('#side .side-biz').count() == 0 and lit(pg, want), black(pg))
        if PHONE: check(f'{at}: the header says Familiar Strangers', middle(pg)[0] == 'Familiar Strangers', middle(pg))
    ctx.close()
    LONG = 'Northsiderecordsandfriendsandneighboursandeveryoneelse'
    ctx, pg = open_page(b, mock('admin', name=LONG), '#/b/northside/manage')
    menu(pg)
    check('a long business name wraps in its menu and header', nowide(pg) and pg.evaluate("[...document.querySelectorAll('#side, .side-biz, .mbar-biz, .mbar')].every(n => n.scrollWidth <= n.clientWidth + 1)"))
    ctx.close()
    if not PHONE:
        ctx, pg = open_page(b, mock('admin'), '#/b/northside/manage')
        pg.locator('#side .side-search input').fill('wine'); pg.keyboard.press('Enter'); pg.wait_for_timeout(900)
        check('business: search from its menu searches everything, back in your own menu', hsh(pg).startswith('#/search/wine') and pg.locator('#side .side-biz').count() == 0 and pg.locator('.side-search input').input_value() == 'wine', hsh(pg))
        ctx.close()

    # ---- a staff admin ----
    PEOPLE = ['# People', 'Join requests', 'Directory requests', 'Member roles', 'Blocked addresses']
    APP = ['# News wire', 'Holding pen', 'Claims', 'This week’s cover', 'Taste makers', '# The app', 'Support', 'Stats', 'Jobs and emails', '---', 'Help']
    ctx, pg = open_page(b, mock(adm=STAFF), '#/profile')
    menu(pg, 'staff_own')
    check('staff admin: App admin under Settings in their own menu', is_menu(pg, FIND + YOU + ['Add a business'] + REST + ['App admin'] + END), read(pg))
    menu_close(pg)
    go(pg, '#/admin')
    if PHONE:
        check('staff admin: the header says App admin, black, opening App admin', middle(pg) == ['App admin', '#/admin', 'mbar-label'] and pg.locator('.mbar-label').evaluate("e => getComputedStyle(e).backgroundColor") == 'rgb(17, 17, 17)', middle(pg))
        check('staff admin: no search button in App admin', searchbtn(pg) == 0)
        m = pg.locator('.mbar-label').bounding_box(); check('staff admin: the label stays in the middle', abs(m['x'] + m['width'] / 2 - W / 2) < 2, m)
    menu(pg, 'staff_admin')
    check('staff admin: the App admin menu, in order, no Private events, no search, no Sign out', is_menu(pg, ['Back to Tim Bern', '= App admin'] + PEOPLE + APP), read(pg))
    check('staff admin: no counts, and the row of buttons is gone', pg.locator('#side .navcount').count() == 0 and pg.locator('main .adminnav').count() == 0)
    top_says(pg, 'staff admin')
    menu_close(pg)
    BLACK = (('', ''), ('/approved', ''), ('/flags', '/flags'), ('/roles', '/roles'), ('/blocked', '/blocked'), ('/feedback', '/feedback'), ('/stats', '/stats'), ('/jobs', '/jobs'), ('/wire', '/wire'),
             ('/wire/forward', '/wire'), ('/wire/item/' + U(9), '/wire'), ('/wire/claims', '/wire/claims'), ('/wire/cover', '/wire/cover'), ('/wire/covers', '/wire/cover'), ('/wire/tastemakers', '/wire/tastemakers'))
    for at, want in BLACK:
        go(pg, '#/admin' + at); check(f'App admin: #/admin{at} lights #/admin{want}, and nothing else', lit(pg, '#/admin' + want), black(pg))
    go(pg, '#/admin/feedback'); check('Support is also its page’s heading', pg.locator('main h1').inner_text() == 'Support')
    ctx.close()

    # the lock: the menu is drawn round it, asks for nothing, and each item opens the lock
    for what, mfa in (('the lock', {}), ('the set-up', {'verified': False})):
        m = mock(adm=dict(STAFF, unlocked=False)); m['mfa'] = mfa
        ctx, pg = open_page(b, m, '#/profile')
        pg.wait_for_timeout(500)
        asked = "[(window.__rpcs || []).map(r => r.fn).filter(f => !f.startsWith('mfa:')), (window.__fromCalls || []).length]"
        before = pg.evaluate(asked)
        go(pg, '#/admin'); pg.wait_for_selector('#lock-code')
        menu(pg, 'locked')
        check(f'{what}: the App admin menu is drawn round it', is_menu(pg, ['Back to Tim Bern', '= App admin'] + PEOPLE + APP), read(pg))
        pg.locator('#side a[href="#/admin/stats"]').click(); pg.wait_for_timeout(700)
        check(f'{what}: an item opens it again, lit', pg.locator('#lock-code').count() == 1 and lit(pg, '#/admin/stats'), black(pg))
        check(f'{what}: drawing the menu sent no database request', pg.evaluate(asked) == before, [before, pg.evaluate(asked)])
        ctx.close()

    # ---- the app owner's account ----
    ctx, pg = open_page(b, mock(adm=OWNER), '#/profile')
    check('app owner: any other page goes to App admin', hsh(pg) == '#/admin', hsh(pg))
    if PHONE: check('app owner: the header says App admin and never opens a profile', middle(pg)[:2] == ['App admin', '#/admin'] and searchbtn(pg) == 0, middle(pg))
    menu(pg, 'owner')
    OWN = ['= App admin'] + PEOPLE + ['Private events'] + APP[:APP.index('Support') + 1] + ['Reports'] + APP[APP.index('Stats'):] + ['<English>', 'Switch to my profile', 'Sign out', 'Terms', 'Privacy']
    check('app owner: the App admin menu, in order, with no Back to and its own end', is_menu(pg, OWN), read(pg))
    check('app owner: no link to a profile or to search', pg.locator('#side a[href="#/profile"], .mbar a[href="#/profile"], .side-search, a[href="#/search"]').count() == 0)
    top_says(pg, 'app owner')
    menu_close(pg)
    go(pg, '#/admin/private'); check('app owner: Private events is black on its page', lit(pg, '#/admin/private'), black(pg))
    go(pg, '#/help'); check('app owner: Help keeps this menu', is_menu(pg, OWN) if not PHONE else pg.locator('#side .side-label').count() == 1, read(pg)); check('app owner: Help is black there', lit(pg, '#/help'), black(pg))
    ctx.close()

    # ---- the account switch: only where the app owner's account has signed in too ----
    OTHER_IN = "localStorage.setItem('fs_other_session', JSON.stringify({kind: 'office', access_token: 'a', refresh_token: 'r'}));"
    ctx, pg = open_page(b, mock(), '#/profile', init=OTHER_IN)
    menu(pg)
    check('the switch sits above Sign out', read(pg)[-5:] == ['<English>', 'Switch to App admin', 'Sign out', 'Terms', 'Privacy'], read(pg)[-6:])
    ctx.close()
    ctx, pg = open_page(b, mock('admin', adm=STAFF), '#/b/northside/manage', init=OTHER_IN)
    check('the switch is in no business menu', pg.locator('#switch-account').count() == 0)
    go(pg, '#/admin'); check('nor in a staff admin’s App admin menu', pg.locator('#switch-account').count() == 0)
    ctx.close()

    # ---- the other two languages fit, and never say "office" ----
    for lang, office in (('ja', '事務局'), ('es-419', 'oficina')):
        m = mock('admin', adm=STAFF); m['tables']['profiles'][0]['locale'] = lang
        ctx, pg = open_page(b, m, '#/profile', init=OTHER_IN)
        for at in ('#/profile', '#/b/northside/manage', '#/admin'):
            go(pg, at); menu(pg, lang + '_' + at.split('/')[1])
            t = pg.locator('#side').inner_text()
            check(f'{lang}: {at} fits, in its words', nowide(pg) and pg.evaluate("(e => e.scrollWidth <= e.clientWidth + 1)(document.querySelector('#side'))") and office not in t.lower() and 'nav.' not in t, t[:200])
            menu_close(pg)
        ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
