# The route table (ticket 10): every address the app knows opens the same screen it always did, redirects included,
# and an address it doesn't know says so. Uses ui_check's mock.
#  - Each app file is served with a line added at the top of every `function ...View(...)`, so the test sees which
#    screen ran and with what. An address passes when the first screen drawn after it opens, and where the browser
#    ends up, match the table below (written down from the old chain of address checks, before the table replaced it).
#  - An unknown address shows "That page doesn't exist" with a way to your profile, and no profile underneath.
#  - The admin screens are a file of their own (admin.js): a member who isn't an admin never asks for it, an admin
#    only once Admin opens.
# python3 tools/routes_check.py [width]     (--record prints what the app does now, in the table's shape)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy, re
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
args = [a for a in sys.argv[1:] if not a.startswith('--')]
W = int(args[0]) if args else 1280
RECORD = '--record' in sys.argv
stub = open('tools/stub-supabase.js').read()
EV = '00000000-0000-4000-8000-0000000000e1'
BIZ = '00000000-0000-4000-8000-0000000000b1'
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok or not info else ' :: ' + str(info)[:300]))
    if not ok: errs.append(name)

# Signed in as an admin with the code entered (ui_check's mock). Address -> [where the browser ends up, first screen].
# A screen is [name, its arguments]; None means nothing drawn by a ...View function (a redirect away from the app).
SIGNED_IN = {
    '': ['', ['profileReadView', None]],   # the app opens on your profile, not the open card (Tim, 18 Dec)
    '#/': ['#/', ['profileReadView', None]],
    '#/card': ['#/card', ['cardView']],
    '#/profile': ['#/profile', ['profileReadView', None]],
    '#/profile/edit': ['#/profile', ['profileReadView', None]],   # the long form's old address (new-look 04)
    '#/profile/name': ['#/profile/name', ['profileNameView']],
    '#/profile/work': ['#/profile/work', ['profileWorkView']],
    '#/profile/roles': ['#/profile/roles', ['profileRolesView']],
    '#/profile/cities': ['#/profile/cities', ['profileCitiesView', False]],
    '#/profile/cities/add': ['#/profile/cities/add', ['profileCitiesView', True]],
    '#/profile/birthday': ['#/profile/birthday', ['profileReadView', 'birthday']],
    '#/notes': ['#/notes', ['inboxView', None]],
    '#/notes/18': ['#/notes/18', ['inboxView', '18']],   # one message, opened
    '#/contacts': ['#/contacts', ['contactsView', None]],
    '#/contacts/on_app': ['#/contacts/on_app', ['contactsView', 'on_app']],
    '#/contacts/everyone': ['#/contacts/everyone', ['contactsView', 'everyone']],
    # Lists (18 Dec): the list addresses, and every old address of theirs lands on its list address
    '#/contacts/list/g1': ['#/contacts/list/g1', ['listPageView', 'g1']],
    '#/contacts/lists': ['#/contacts/lists', ['listsTableView']],
    '#/contacts/lists/of/' + BIZ: ['#/contacts/lists/of/' + BIZ, ['listsTableView', False, BIZ]],
    '#/contacts/group/g1': ['#/contacts/list/g1', ['listPageView', 'g1']],
    '#/contacts/group/g1?from=x': ['#/contacts/list/g1?from=x', ['listPageView', 'g1?from=x']],
    '#/contacts/groups': ['#/contacts/lists', ['listsTableView']],
    '#/contacts/groups/of/' + BIZ: ['#/contacts/lists/of/' + BIZ, ['listsTableView', False, BIZ]],
    '#/contacts/groups/of': ['#/contacts/lists/of', ['listsTableView', False, None]],
    '#/contacts/groups/me': ['#/contacts/lists', ['listsTableView']],
    '#/contacts/groups/me/g1': ['#/contacts/list/g1', ['listPageView', 'g1']],
    '#/contacts/businesses': ['#/contacts/businesses', ['businessesView', None]],
    '#/contacts/businesses/following': ['#/contacts/businesses/following', ['businessesView', 'following']],
    # the Web view is hidden for now (dec-design 01): its addresses, and the old #/network, open People
    '#/contacts/web': ['#/contacts', ['contactsView', None]],
    '#/contacts/web/city': ['#/contacts', ['contactsView', None]],
    '#/contacts/dates': ['#/contacts/dates', ['contactDatesView', None]],
    '#/groups': ['#/contacts/lists', ['listsTableView']],
    '#/groups/me': ['#/contacts/lists', ['listsTableView']],
    '#/groups/me/g1': ['#/contacts/list/g1', ['listPageView', 'g1']],
    '#/businesses': ['#/contacts/businesses', ['businessesView', None]],
    '#/businesses/yours': ['#/contacts/businesses/yours', ['businessesView', 'yours']],
    '#/boards': ['#/boards', ['boardsView']],
    '#/boards/new': ['#/boards/new', ['boardFormView', None]],
    '#/boards/library': ['#/boards/library', ['boardLibraryView']],
    '#/boards/bd1': ['#/boards/bd1', ['boardView', 'bd1', None]],
    '#/boards/bd1/mod': ['#/boards/bd1', ['boardModView', 'bd1']],
    '#/boards/bd1/edit': ['#/boards/bd1', ['boardFormView', 'bd1']],
    '#/boards/bd1/members': ['#/boards/bd1', ['boardMembersView', 'bd1']],
    '#/boards/bd1/new': ['#/boards/bd1', ['boardNewPostView', 'bd1']],
    '#/boards/bd1/p1': ['#/boards/bd1/p1', ['boardView', 'bd1', 'p1']],
    '#/post/p1': ['#/post/p1', ['boardPostView', 'p1', None]],
    '#/post/p1/r1': ['#/post/p1/r1', ['boardPostView', 'p1', 'r1']],
    '#/wire': ['#/wire', ['wireIssueView', None]],
    '#/wire/week/2026-12-07': ['#/wire/week/2026-12-07', ['wireIssueView', '2026-12-07']],
    '#/wire/everything': ['#/wire/everything', ['wireFeedView', None]],
    '#/wire/everything/x': ['#/wire/everything/x', ['wireFeedView', 'x']],
    '#/wire/b/disco': ['#/wire/b/disco', ['wireBusinessView', 'disco', None]],
    '#/wire/b/disco/x': ['#/wire/b/disco/x', ['wireBusinessView', 'disco', 'x']],
    '#/wire/p/a/b/c': ['#/wire', ['wirePromoView', 'a', 'b', 'c']],
    '#/wire/claim/a/b': ['#/wire', ['wireClaimView', 'a', 'b']],
    '#/wire/edit/a/b': ['#/wire', ['wireEditView', 'a', 'b']],
    '#/m/sam': ['#/m/sam', ['memberView', 'sam', None, None, None]],
    '#/m/sam/notes': ['#/m/sam/notes', ['memberView', 'sam', None, None, 'notes']],
    '#/m/sam/note': ['#/m/sam/note', ['memberView', 'sam', None, None, 'note']],
    '#/m/sam/introduce': ['#/m/sam/introduce', ['memberView', 'sam', None, None, 'introduce']],
    '#/m/sam/card': ['#/m/sam/card', ['passCardView', 'sam']],
    '#/m/sam/common': ['#/m/sam/common', ['commonView', 'sam']],
    '#/following': ['#/contacts/on_app', ['contactsView', 'on_app']],
    '#/following/businesses': ['#/contacts/businesses/following', ['businessesView', 'following']],
    '#/network': ['#/contacts', ['contactsView', None]],
    '#/search': ['#/search', ['searchView', None, None, None]],
    '#/search/modular': ['#/search/modular', ['searchView', 'modular', None, None]],
    '#/search/modular/people/x': ['#/search/modular/people/x', ['searchView', 'modular', 'people', 'x']],
    '#/series/s1': ['#/series/s1', ['seriesView', 's1']],
    '#/events': ['#/events', ['eventsView']],
    '#/events/calendar': ['#/events/calendar', ['eventsCalendarView', None]],
    '#/events/calendar/2026-12': ['#/events/calendar/2026-12', ['eventsCalendarView', '2026-12']],
    '#/events/map': ['#/events/map', ['eventsMapView']],
    '#/events/by/disco': ['#/events/by/disco', ['eventsByView', 'disco']],
    '#/events/by': ['#/events/by', ['eventsView']],
    '#/event/' + EV: ['#/event/' + EV, ['eventView', EV, None]],
    '#/event/' + EV + '/card': ['#/event/' + EV + '/card', ['eventView', EV, 'card']],
    '#/event/e1': ['#/event/e1', ['eventView', 'e1', None]],
    '#/log/l1': ['#/log/l1', ['logView', 'l1']],
    '#/person/o1': ['#/person/o1', ['personView', 'o1']],
    '#/b/disco': ['#/b/disco', ['businessView', 'disco', None]],
    '#/b/disco/manage': ['#/b/disco/manage', ['businessView', 'disco', 'manage']],
    '#/b/disco/network': ['#/b/disco', ['businessView', 'disco', None]],   # hidden for now (dec-design 01): the business page
    '#/b/disco/card': ['#/b/disco/card', ['businessView', 'disco', 'card']],
    '#/b/disco/contacts': ['#/b/disco/contacts', ['businessView', 'disco', 'contacts']],
    '#/admin': ['#/admin', ['adminView', None]],
    '#/admin/waiting': ['#/admin/waiting', ['adminView', 'waiting']],
    '#/admin/declined': ['#/admin/declined', ['adminView', 'declined']],
    '#/admin/stats': ['#/admin/stats', ['statsView']],
    '#/admin/feedback': ['#/admin/feedback', ['feedbackInboxView']],
    '#/admin/roles': ['#/admin/roles', ['adminRolesView']],
    '#/admin/blocked': ['#/admin/blocked', ['adminBlockedView']],
    '#/admin/flags': ['#/admin/flags', ['adminFlagsView']],
    '#/admin/wire': ['#/admin/wire', ['wirePenView', None, None]],
    '#/admin/wire/forward': ['#/admin/wire/forward', ['wirePenView', 'forward', None]],
    '#/admin/wire/unknown/a%20b': ['#/admin/wire/unknown/a%20b', ['wirePenView', 'unknown', 'a b']],
    '#/admin/wire/item/x': ['#/admin/wire/item/x', ['wireItemView', 'x']],
    '#/admin/wire/claims': ['#/admin/wire/claims', ['wireClaimsView', None]],
    '#/admin/wire/claims/x': ['#/admin/wire/claims/x', ['wireClaimsView', 'x']],
    '#/admin/wire/cover': ['#/admin/wire/cover', ['wireCoverView', None]],
    '#/admin/wire/cover/x': ['#/admin/wire/cover/x', ['wireCoverView', 'x']],
    '#/admin/wire/covers': ['#/admin/wire/covers', ['wireCoversPastView']],
    '#/admin/wire/tastemakers': ['#/admin/wire/tastemakers', ['tasteMakersView', None, None]],
    '#/admin/wire/tastemakers/a/b': ['#/admin/wire/tastemakers/a/b', ['tasteMakersView', 'a', 'b']],
    '#/feedback': ['#/feedback', ['yourFeedbackView']],
    '#/settings': ['#/settings', ['settingsView']],
    '#/settings/feedback': ['#/settings/feedback', ['yourFeedbackView']],
    '#/settings/emails': ['#/settings/emails', ['settingsView']],
    '#/help': ['#/help', ['helpHomeView']],
    '#/help/getting-started': ['#/help/getting-started', ['helpArticleView', 'getting-started', None]],
    '#/help/getting-started/x': ['#/help/getting-started/x', ['helpArticleView', 'getting-started', 'x']],
    '#/help/icons': ['#/help/icons', ['iconsView']],
}
# Signed out
SIGNED_OUT = {
    '': ['', ['signInView', None]],
    '#/help': ['#/help', ['helpHomeView']],
    '#/help/getting-started': ['#/help/getting-started', ['helpArticleView', 'getting-started', None]],
    '#/help/getting-started/x': ['#/help/getting-started/x', ['helpArticleView', 'getting-started', 'x']],
    '#/help/icons': ['#/help/icons', ['iconsView']],
    '#/event/' + EV: ['event.html?id=' + EV, None],
    '#/event/e1': ['#/event/e1', ['signInView', None]],
    '#/profile': ['#/profile', ['signInView', None]],
    '#/admin': ['#/admin', ['signInView', None]],
    '#/nonsense': ['#/nonsense', ['signInView', None]],
}
# The office account: Admin and Help only; anywhere else goes to Admin
OFFICE = {
    '#/admin': ['#/admin', ['adminView', None]],
    '#/admin/stats': ['#/admin/stats', ['statsView']],
    '#/admin/private': ['#/admin/private', ['adminPrivateView']],
    '#/admin/reports': ['#/admin/reports', ['reportsView']],
    '#/admin/wire': ['#/admin/wire', ['wirePenView', None, None]],
    '#/help': ['#/help', ['helpHomeView']],
    '#/profile': ['#/admin', ['adminView', None]],
    '#/contacts': ['#/admin', ['adminView', None]],
    '#/nonsense': ['#/admin', ['adminView', None]],
}
# On the admin list, code not entered: every Admin address asks for it first
LOCKED = {
    '#/admin': ['#/admin', ['lockView', 'function', 'function']],
    '#/admin/stats': ['#/admin/stats', ['lockView', 'function', 'function']],
    '#/admin/wire/claims': ['#/admin/wire/claims', ['lockView', 'function', 'function']],
    '#/profile': ['#/profile', ['profileReadView', None]],
}
# Signed in, approved, no profile yet: the first-time profile form wherever you go
NO_PROFILE = {
    '#/profile': ['#/profile', ['profileView']],
    '#/admin': ['#/admin', ['profileView']],
    '#/nonsense': ['#/nonsense', ['profileView']],
}
# Signed in, not approved yet: the waiting screen
WAITING = {
    '#/profile': ['#/profile', ['waitingView']],
    '#/events': ['#/events', ['waitingView']],
}
# A member who isn't an admin
MEMBER = {
    '#/admin': ['#/profile', ['profileReadView', None]],
    '#/admin/stats': ['#/profile', ['profileReadView', None]],
    '#/admin/feedback': ['#/profile', ['profileReadView', None]],
    '#/admin/wire': ['#/profile', ['profileReadView', None]],
    '#/profile': ['#/profile', ['profileReadView', None]],
}

# Screens that stumble on the mock's missing rows (a board library, a log entry, a person): their page errors are left out
THIN = {'#/boards/library', '#/log/l1', '#/person/o1'}

VIEW_FN = re.compile(r'^((?:export )?(?:async )?function (\w+View)\(([^)]*)\) \{)', re.M)
def transform(url, body):
    body = VIEW_FN.sub(lambda m: m.group(1) + " (window.__views = window.__views || []).push(['" + m.group(2) + "', ...Array.from(arguments, a => typeof a === 'function' ? 'function' : a)]);", body)
    if re.search(r'/app/lib\.js', url):   # one copy of lib.js per page, never two (a second would bring a second Supabase client)
        body = "window.__libRuns = (window.__libRuns || 0) + 1; if (window.__libRuns > 1) console.error('two copies of lib.js');\n" + body
    return body
def instrument(route, _request=None, change=None):
    resp = route.fetch(); body = transform(route.request.url, resp.text())
    if change: body = change(body)
    route.fulfill(status=200, content_type='application/javascript', body=body, headers={'cache-control': 'no-store'})

def open_ctx(b, mock):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    for u in ('https://fonts.googleapis.com/**', 'https://basemaps.cartocdn.com/**', 'https://photon.komoot.io/**'): ctx.route(u, lambda r: r.abort())
    ctx.route(re.compile(r'/app/[\w-]+\.js(\?.*)?$'), instrument)
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e))); pg.on('dialog', lambda d: d.accept())
    pg.on('console', lambda m: pe.append(m.text) if 'two copies' in m.text else None)
    reqs = []; pg.on('request', lambda r: reqs.append(r.url))
    return ctx, pg, pe, reqs

mtext = lambda pg: pg.inner_text('main')[:150] if pg.locator('main').count() else ''

def visit(pg, hsh):
    pg.goto('about:blank'); pg.goto(BASE + '/app/' + hsh); pg.wait_for_timeout(700)
    url = pg.url
    where = url.split('/app/', 1)[1] if '/app/' in url else url
    try: views = pg.evaluate('window.__views || []')
    except Exception: views = []
    first = views[0] if views else None
    if first: first = [first[0]] + [a for a in first[1:]]
    return [where, first]

def run(b, mock, table, label):
    ctx, pg, pe, _ = open_ctx(b, mock)
    got = {}
    for hsh, want in table.items():
        n = len(pe); got[hsh] = visit(pg, hsh)
        if hsh in THIN: del pe[n:]   # the mock has no row for these screens; not the router's business
        elif RECORD and len(pe) > n: print('page error at', hsh, pe[n:])
        if not RECORD: check(label + ' ' + (hsh or '(no address)'), got[hsh] == want, 'got %s, want %s' % (got[hsh], want))
    if RECORD: print(label, json.dumps(got, indent=1))
    check(label + ': no page errors', not pe, pe)
    ctx.close()

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    admin = copy.deepcopy(base)
    admin['rpc']['admin_stats'] = {'tiles': {'active': 1, 'members': 2, 'new_members': 0, 'new_invited': 0, 'connections': 0, 'by_scan': 0, 'events': 0, 'event_businesses': 0, 'checked_in': 0, 'rsvps': 0}}
    admin['inbox'] = [{'id': 18, 'kind': 'inbox_welcome', 'type': 'other', 'place': 'priority', 'created_at': '2026-12-30T00:00:00Z', 'read': True, 'done': False, 'gone': False, 'count': 1, 'others': 0, 'detail': {}}]   # '#/notes/18'
    run(b, admin, SIGNED_IN, 'admin')
    out = copy.deepcopy(base); out['session'] = None
    out['rpc']['public_event'] = {'id': EV, 'title': 'Thursday club', 'starts_at': '2030-01-01T07:00:00Z', 'timezone': 'Pacific/Auckland', 'venue': 'The Bar', 'city': 'Auckland',
        'members_only': True, 'cancelled': False, 'over': False, 'look': {}, 'host': {'name': 'DISCO', 'handle': 'disco', 'business': True}, 'house': False, 'signed_in': False}
    run(b, out, SIGNED_OUT, 'signed out')
    member = copy.deepcopy(base); member['rpc']['am_i_admin'] = False
    run(b, member, MEMBER, 'member')
    office = copy.deepcopy(admin); office['adm'] = {'backoffice': True, 'staff': True}
    run(b, office, OFFICE, 'office')
    locked = copy.deepcopy(admin); locked['adm'] = {'unlocked': False}
    run(b, locked, LOCKED, 'locked')
    noprof = copy.deepcopy(base); noprof['tables']['profiles'] = [x for x in noprof['tables']['profiles'] if x['id'] != 'u1']; noprof['rpc']['am_i_approved'] = True
    run(b, noprof, NO_PROFILE, 'no profile')
    waiting = copy.deepcopy(noprof); waiting['rpc']['am_i_approved'] = False
    run(b, waiting, WAITING, 'waiting')

    if not RECORD:
        # An address the app doesn't know says so, with a way to your profile; never the profile itself
        for hsh in ['#/nonsense', '#/profil', '#/m']:
            ctx, pg, pe, _ = open_ctx(b, copy.deepcopy(base))
            pg.goto(BASE + '/app/' + hsh); pg.wait_for_timeout(700)
            views = [v[0] for v in pg.evaluate('window.__views || []')]
            main = pg.inner_text('main') if pg.locator('main').count() else ''
            check('unknown %s: says the page doesn\'t exist' % hsh, "That page doesn't exist" in main, main[:120])
            check('unknown %s: a way to your profile' % hsh, pg.locator('main a[href="#/profile"]').count() == 1)
            check('unknown %s: not the profile' % hsh, 'profileReadView' not in views, views)
            check('unknown %s: no page errors' % hsh, not pe, pe)
            ctx.close()

        # The admin screens are files of their own (admin.js, wire_admin.js): never fetched by a member who isn't an admin,
        # fetched by an admin once Admin opens, with the same version tag as app.js
        later = lambda reqs, f: [u for u in reqs if re.search(r'/app/' + f + r'\.js(\?|$)', u)]
        ctx, pg, pe, reqs = open_ctx(b, member)
        for hsh in ['#/profile', '#/contacts', '#/events', '#/admin', '#/admin/stats', '#/admin/feedback', '#/admin/wire', '#/admin/roles']:
            pg.goto(BASE + '/app/' + hsh); pg.wait_for_timeout(500)
        for f in ('admin', 'wire_admin'): check('member: never asks for %s.js' % f, later(reqs, f) == [], later(reqs, f))
        ctx.close()
        tag_of_app = lambda reqs: next((re.search(r'\?v=(\w+)', u).group(1) for u in reqs if re.search(r'/app/app\.js\?v=', u)), None)
        ctx, pg, pe, reqs = open_ctx(b, admin)
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(700)
        for f in ('admin', 'wire_admin'): check('admin: %s.js not asked for before Admin opens' % f, later(reqs, f) == [], later(reqs, f))
        pg.evaluate('window.__stayed = 1')
        pg.goto(BASE + '/app/#/admin'); pg.wait_for_timeout(900)
        got = later(reqs, 'admin')
        check('admin: admin.js asked for once Admin opens', len(got) == 1, got)
        check('admin: admin.js carries the same version tag as app.js', bool(got) and got[0].endswith('?v=' + str(tag_of_app(reqs))), [got, tag_of_app(reqs)])
        check('admin: the join list is drawn', pg.locator('main .dt[data-table="admin_joins"]').count() == 1)
        check('admin: same release, no reload', pg.evaluate('window.__stayed') == 1)
        check('admin: wire_admin.js still not asked for', later(reqs, 'wire_admin') == [])
        pg.goto(BASE + '/app/#/admin/stats'); pg.wait_for_timeout(700)
        check('admin: stats drawn from admin.js', pg.locator('main .stiles').count() == 1)
        pg.goto(BASE + '/app/#/admin/roles'); pg.wait_for_timeout(700)
        check('admin: member roles drawn', pg.locator('main .roleslist').count() == 1)
        pg.goto(BASE + '/app/#/admin/wire'); pg.wait_for_timeout(900)
        got = later(reqs, 'wire_admin')
        check('admin: wire_admin.js asked for once the holding pen opens', len(got) == 1 and got[0].endswith('?v=' + str(tag_of_app(reqs))), got)
        check('admin: the holding pen is drawn', 'wirePenView' in [v[0] for v in pg.evaluate('window.__views')] and pg.locator('main .wirepen h1').count() == 1)
        check('admin: no page errors', not pe, pe)
        ctx.close()

        # A failed download: a screen that says so, with Try again, which loads it for real
        for f, hsh, drawn in (('admin', '#/admin', 'main .dt[data-table="admin_joins"]'), ('wire_admin', '#/admin/wire', 'main .wirepen h1')):
            ctx, pg, pe, reqs = open_ctx(b, admin)
            tries = {'n': 0}
            def flaky(route, _request=None, tries=tries):
                tries['n'] += 1
                if tries['n'] == 1: return route.abort()
                instrument(route)
            ctx.route(re.compile(r'/app/' + f + r'\.js(\?.*)?$'), flaky)
            pg.goto(BASE + '/app/' + hsh); pg.wait_for_timeout(1200)
            main = mtext(pg)
            check('%s.js fails: says it couldn\'t connect' % f, "Couldn't connect" in main, main[:150])
            btn = pg.locator('main button', has_text='Try again')
            check('%s.js fails: Try again' % f, btn.count() == 1)
            if btn.count():
                btn.click()
                try: pg.locator(drawn).first.wait_for(timeout=8000)   # as long as a slow machine needs; the check below says if it never came
                except Exception: pass
            check('%s.js fails: Try again loads it' % f, pg.locator(drawn).count() >= 1 and tries['n'] >= 2, [tries, mtext(pg)])
            check('%s.js fails: no page errors' % f, not pe, pe)
            ctx.close()

        # A tab left open across a release: the old app.js gets the newer admin.js (Pages ignores ?v=), whose imports carry
        # the newer tags. It must not run beside the old files (a second lib.js, a second Supabase client): the page reloads.
        NEW = '29991231235959'
        for f, hsh, drawn in (('admin', '#/admin', 'main .dt[data-table="admin_joins"]'), ('wire_admin', '#/admin/wire', 'main .wirepen h1')):
            ctx, pg, pe, reqs = open_ctx(b, admin)
            served = {'n': 0}
            def newer(route, _request=None, served=served):
                served['n'] += 1
                if served['n'] > 1: return instrument(route)   # after the reload the server is up to date (the test's app.js is old and new at once)
                instrument(route, change=lambda body: re.sub(r'\?v=\w+', '?v=' + NEW, body))
            ctx.route(re.compile(r'/app/[\w-]+\.js\?v=' + NEW + '$'), lambda r: instrument(r, change=lambda body: re.sub(r"const STAMP = '\w+'", "const STAMP = '%s'" % NEW, body)))
            ctx.route(re.compile(r'/app/' + f + r'\.js(\?.*)?$'), newer)
            pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(700)
            pg.evaluate('window.__stayed = 1')
            pg.goto(BASE + '/app/' + hsh); pg.wait_for_timeout(2000)
            try: pg.locator(drawn).first.wait_for(timeout=8000)   # it reloads first; the check below says if it never came
            except Exception: pass
            check('%s.js from a newer release: never runs beside the old files' % f, not any('two copies' in e for e in pe), pe)
            check('%s.js from a newer release: the page reloads' % f, pg.evaluate('window.__stayed') is None)
            check('%s.js from a newer release: then opens' % f, pg.locator(drawn).count() >= 1, mtext(pg))
            ctx.close()
    b.close()

print('errors:', errs if errs else '[]')
