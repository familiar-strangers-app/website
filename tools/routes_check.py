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
    '': ['', ['cardView']],
    '#/': ['#/', ['cardView']],
    '#/card': ['#/card', ['cardView']],
    '#/profile': ['#/profile', ['profileReadView']],
    '#/profile/edit': ['#/profile/edit', ['profileView', False]],
    '#/notes': ['#/notes', ['notesView']],
    '#/contacts': ['#/contacts', ['contactsView', None]],
    '#/contacts/on_app': ['#/contacts/on_app', ['contactsView', 'on_app']],
    '#/contacts/everyone': ['#/contacts/everyone', ['contactsView', 'everyone']],
    '#/contacts/group/g1': ['#/contacts/group/g1', ['groupPageView', 'g1']],
    '#/contacts/groups': ['#/contacts/groups', ['groupsTableView']],
    '#/contacts/groups/of/' + BIZ: ['#/contacts/groups/of/' + BIZ, ['groupsTableView', False, BIZ]],
    '#/contacts/groups/me': ['#/contacts/groups', ['groupsTableView']],
    '#/contacts/groups/me/g1': ['#/contacts/group/g1', ['groupPageView', 'g1']],
    '#/contacts/businesses': ['#/contacts/businesses', ['businessesView', None]],
    '#/contacts/businesses/following': ['#/contacts/businesses/following', ['businessesView', 'following']],
    '#/contacts/web': ['#/contacts/web', ['contactsWebView', None]],
    '#/contacts/web/city': ['#/contacts/web/city', ['contactsWebView', 'city']],
    '#/contacts/dates': ['#/contacts/dates', ['contactDatesView', None]],
    '#/groups': ['#/contacts/groups', ['groupsTableView']],
    '#/groups/me/g1': ['#/contacts/group/g1', ['groupPageView', 'g1']],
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
    '#/m/sam': ['#/m/sam', ['memberView', 'sam']],
    '#/m/sam/card': ['#/m/sam/card', ['passCardView', 'sam']],
    '#/m/sam/common': ['#/m/sam/common', ['commonView', 'sam']],
    '#/following': ['#/contacts/on_app', ['contactsView', 'on_app']],
    '#/following/businesses': ['#/contacts/businesses/following', ['businessesView', 'following']],
    '#/network': ['#/contacts/web', ['contactsWebView', None]],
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
    '#/b/disco/network': ['#/b/disco/network', ['businessNetworkView', 'disco']],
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
}
# Signed out
SIGNED_OUT = {
    '': ['', ['signInView', None]],
    '#/help': ['#/help', ['helpHomeView']],
    '#/help/getting-started': ['#/help/getting-started', ['helpArticleView', 'getting-started', None]],
    '#/help/getting-started/x': ['#/help/getting-started/x', ['helpArticleView', 'getting-started', 'x']],
    '#/event/' + EV: ['event.html?id=' + EV, None],
    '#/event/e1': ['#/event/e1', ['signInView', None]],
    '#/profile': ['#/profile', ['signInView', None]],
    '#/admin': ['#/admin', ['signInView', None]],
    '#/nonsense': ['#/nonsense', ['signInView', None]],
}
# A member who isn't an admin
MEMBER = {
    '#/admin': ['#/profile', ['profileReadView']],
    '#/admin/stats': ['#/profile', ['profileReadView']],
    '#/admin/feedback': ['#/profile', ['profileReadView']],
    '#/admin/wire': ['#/profile', ['profileReadView']],
    '#/profile': ['#/profile', ['profileReadView']],
}

# Screens that stumble on the mock's missing rows (a board library, a log entry, a person): their page errors are left out
THIN = {'#/boards/library', '#/log/l1', '#/person/o1'}

VIEW_FN = re.compile(r'^((?:export )?(?:async )?function (\w+View)\(([^)]*)\) \{)', re.M)
def instrument(route):
    resp = route.fetch(); body = resp.text()
    body = VIEW_FN.sub(lambda m: m.group(1) + " (window.__views = window.__views || []).push(['" + m.group(2) + "', ...Array.from(arguments)]);", body)
    route.fulfill(status=200, content_type='application/javascript', body=body, headers={'cache-control': 'no-store'})

def open_ctx(b, mock):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    for u in ('https://fonts.googleapis.com/**', 'https://unpkg.com/**', 'https://photon.komoot.io/**'): ctx.route(u, lambda r: r.abort())
    ctx.route(re.compile(r'/app/[\w-]+\.js(\?.*)?$'), instrument)
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e))); pg.on('dialog', lambda d: d.accept())
    reqs = []; pg.on('request', lambda r: reqs.append(r.url))
    return ctx, pg, pe, reqs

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
    run(b, admin, SIGNED_IN, 'admin')
    out = copy.deepcopy(base); out['session'] = None
    out['rpc']['public_event'] = {'id': EV, 'title': 'Thursday club', 'starts_at': '2030-01-01T07:00:00Z', 'timezone': 'Pacific/Auckland', 'venue': 'The Bar', 'city': 'Auckland',
        'members_only': True, 'cancelled': False, 'over': False, 'look': {}, 'host': {'name': 'DISCO', 'handle': 'disco', 'business': True}, 'house': False, 'signed_in': False}
    run(b, out, SIGNED_OUT, 'signed out')
    member = copy.deepcopy(base); member['rpc']['am_i_admin'] = False
    run(b, member, MEMBER, 'member')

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

        # The admin screens are their own file: never fetched by a member who isn't an admin, fetched by an admin once Admin opens
        admin_js = lambda reqs: [u for u in reqs if re.search(r'/app/admin\.js(\?|$)', u)]
        ctx, pg, pe, reqs = open_ctx(b, member)
        for hsh in ['#/profile', '#/contacts', '#/events', '#/admin', '#/admin/stats', '#/admin/feedback']:
            pg.goto(BASE + '/app/' + hsh); pg.wait_for_timeout(500)
        check('member: never asks for admin.js', admin_js(reqs) == [], admin_js(reqs))
        ctx.close()
        ctx, pg, pe, reqs = open_ctx(b, admin)
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(700)
        check('admin: admin.js not asked for before Admin opens', admin_js(reqs) == [], admin_js(reqs))
        pg.goto(BASE + '/app/#/admin'); pg.wait_for_timeout(900)
        got = admin_js(reqs)
        check('admin: admin.js asked for once Admin opens', len(got) == 1, got)
        check('admin: admin.js carries the same version tag as app.js', bool(got) and re.search(r'\?v=(\w+)', got[0]) and
              any(re.search(r'/app/app\.js\?v=' + re.search(r'\?v=(\w+)', got[0]).group(1) + '$', u) for u in reqs), got)
        check('admin: the join list is drawn', pg.locator('main a[href="#/admin/stats"]').count() == 1)
        pg.goto(BASE + '/app/#/admin/stats'); pg.wait_for_timeout(700)
        check('admin: stats drawn from admin.js', pg.locator('main .stiles').count() == 1)
        check('admin: no page errors', not pe, pe)
        ctx.close()
    b.close()

print('errors:', errs if errs else '[]')
