# Review-fixes 67: an Admin screen left open for 30 minutes asks for the code before any action on it reaches the
# database. Uses ui_check's mock.
#  - every action of admin.js, wire_admin.js and areports.js that calls the database, one by one: idle, a press shows the lock once,
#    sends nothing, and says no error; the code brings the same screen back without replaying the press; pressed again, it works
#  - the lock itself can't load (no connection yet): "Couldn't connect" with Try again in place of the Admin screen, never
#    the old screen with a dead button; Try again brings the lock
#  - used 29 minutes ago: a press goes through with no lock, and counts as use
#  - neither file can reach the database any other way (they don't import the client or the helpers that hold it)
# The route's own lock, and Admin -> Private events' Open and way back, are in adminlock_check.py.
# python3 tools/adminidle_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, re, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(name)

for f in ('admin.js', 'wire_admin.js', 'areports.js'):
    code = open('docs/app/' + f).read()
    names = {n.strip().split(' ')[0] for part in re.findall(r"import \{([^}]*)\} from '\./(?:lib|boards)\.js", code) for n in part.split(',')}
    check(f + ': takes its database calls from app.js, behind the idle check', not names & {'sb', 'rpc'} and 'createClient' not in code, names)

P1 = '11111111-1111-4111-8111-111111111111'
when = '2026-12-06T03:00:00Z'
def su(i, first, **kw):
    return dict({'id': i, 'first_name': first, 'last_name': 'Ruiz', 'email': first.lower() + '@x.test', 'city': 'Berlin', 'roles': None, 'company': None,
                 'heard_about': None, 'created_at': when, 'approved': False, 'came_via': 'website'}, **kw)
def promo(i, title): return {'id': i, 'title': title, 'summary': None, 'published_at': when, 'audience': 'open', 'business': None, 'sender_name': 'Koen', 'cover': None,
                             'my_reaction': None, 'newcomer': False, 'into_it': 3, 'unclaimed': False}
def item(state=None): return {'id': 'w1', 'received_at': when, 'subject': 'Night Bus', 'from_address': 'a@x.test', 'from_name': 'A', 'to': [], 'status': 'parsed', 'pen': 'unknown',
        'pen_state': 'waiting', 'checks': {'result': 'pass'}, 'sender': {'id': 's1', 'address': 'a@x.test', 'status': 'unknown', 'sends': 1, 'first_seen_at': when},
        'can': {} if state else {'reject': True, 'approve': True, 'remember': True}, 'promo': {'id': P1, 'state': state, 'audience': 'open'} if state else None,
        'parsed': {'title': 'Night Bus', 'blocks': []}, 'images': [], 'duplicates': [], 'has_raw': True}
m = copy.deepcopy(base); R = m['rpc']; R['am_i_admin'] = True
m['adm'] = {'kind': 'super'}   # the Stats download is the super admin's only
R['admin_signups'] = [su('s1', 'Ana'), su('s2', 'Ben'), su('s5', 'Eve', approved=True, has_card=False, decided_by='Tim Bern', decided_at=when)] + [su('x%d' % i, 'Zed') for i in range(60)]
R['admin_email_blocks'] = [{'key': 'k1', 'email': 'a***@x.test', 'reason': 'spam', 'status': 'blocked', 'created_at': when}]
R['admin_feedback'] = {'unread': 1, 'tags': [{'id': 't1', 'name': 'Export', 'kind': 'feature', 'members': 9}, {'id': 't2', 'name': 'Dark', 'kind': 'feature', 'members': 2}],
    'items': [{'id': 'f9', 'body': 'Hello', 'page': 'contacts', 'locale': 'en', 'source': 'app', 'status': 'open', 'read_at': None, 'replied_at': None, 'created_at': when, 'email': 'leo@example.com',
               'member': {'id': 'u2', 'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park'}, 'tags': [{'id': 't1', 'name': 'Export', 'kind': 'feature'}]}]}
R['admin_member_roles'] = [{'id': 'u2', 'handle': 'ana', 'name': 'Ana Ruiz', 'roles': None, 'city': None, 'avatar_path': None, 'member_roles': []}]
m['memberPlans'] = [{'profile_id': 'u2', 'plan': 'tier1', 'how': 'comp', 'from': when, 'until': None, 'extra_businesses': 0, 'extra_team_places': 0, 'set_at': when, 'set_by': None}]
R['admin_stats'] = {'tiles': {k: 1 for k in ('active', 'members', 'new_members', 'new_invited', 'connections', 'by_scan', 'events', 'event_businesses', 'checked_in', 'rsvps')}, 'cities': ['Auckland']}
R['admin_stats_file'] = {'tiles': {'active': 1}}
R['admin_wire_counts'] = {'unknown': 1}; R['admin_wire_pen'] = []; R['admin_wire_item'] = item()
R['admin_wire_cover'] = {'week': '2026-12-07', 'current': None, 'next': None, 'auto_id': P1, 'candidates': [promo(P1, 'Night Bus')], 'results': [], 'weekly': {'on': True}}
R['admin_wire_covers_past'] = [{'week': '2026-11-%02d' % (i + 1), 'line': None, 'automatic': True, 'picked_by': None, 'promo': promo(P1, 'Winter')} for i in range(20)]
R['admin_taste_makers'] = {'total': 60, 'untagged': 60, 'taste_makers': 0, 'rows': [{'id': 'u2', 'handle': 'mika', 'name': 'Mika Sato', 'line': None, 'avatar_path': None, 'reach': 4,
                           'reacted': 2, 'into_it': 1, 'notes': 0, 'rate': 50, 'member_roles': [], 'top': []}]}
R['admin_wire_claims'] = {'items': [{'id': 'cl2', 'status': 'needs_admin', 'method': 'admin', 'created_at': when, 'note': None, 'business': {'id': 'b1', 'name': 'Northside', 'created_at': when, 'links': []},
                          'sender': {'address': 'n@x.test'}, 'claimant': {'id': 'x', 'name': 'Sam', 'handle': 'sam'}, 'promos': 2}]}
m['reports'] = [{'id': 'rp%d' % i, 'about': 'Kit Marlow', 'about_first': 'Kit', 'from': 'Ana Ruiz', 'reason': 'unsafe', 'note': None, 'sent_at': when, 'reported': 1, 'blocked_by': 0} for i in range(60)]
REPORTS = "window.__MOCK.adm = {backoffice: true, staff: true, kind: 'super'};"
m['fn'] = {'welcome': {'ok': True}, 'wire-admin': {'url': BASE + '/app/#/admin/wire/item/w1'}}

def open_page(b, hsh, rpc=None, init='', age=0):
    mk = copy.deepcopy(m); mk['rpc'].update(rpc or {}); mk['mfa'] = {'ageSec': age}
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mk) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(300)
    pg.evaluate("addEventListener('click', e => { if (e.target.closest('a[href^=\"mailto:\"]')) e.preventDefault(); })")
    return ctx, pg, pe
# what reached the database for Admin: its functions and the edge functions (admin_status is the lock's own question)
sent = lambda pg: [r['fn'] for r in pg.evaluate('window.__rpcs || []') if re.match(r'admin_(?!status$)|function:', r['fn'])]
IDLE = "window.__MOCK.mfa.ageSec = 31 * 60; sessionStorage.setItem('fs_admin_seen', String(Date.now() - 31 * 60e3))"
main = lambda pg, s: pg.locator('main ' + s)
btn = lambda name, scope='': lambda pg: main(pg, scope).get_by_role('button', name=name, exact=True).first.click()
def row(i): return lambda pg: main(pg, '.dt [data-id="%s"] .dt-open' % i).first.click()
def tick(i): return lambda pg: main(pg, '.dt [data-id="%s"] input.dt-tick' % i).first.check()
def typed(sel, text): return lambda pg: main(pg, sel).first.fill(text)
def pick(sel, v, n=0): return lambda pg: main(pg, sel).nth(n).select_option(v)
def tap(sel): return lambda pg: main(pg, sel).first.click()
def nav(to):   # an item of the App admin menu, behind the menu button on a phone
    def press(pg):
        if W < 900: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(300)
        pg.locator('#side a[href="%s"]' % to).click()
    return press
def planpop(pg): tap('.planbox button')(pg)   # a pop-up, so outside main
def changeit(pg): pg.locator('.plandlg [type=submit]').click()
def tidy(pg): main(pg, 'details.tidy summary').click()
def newtag(pg): main(pg, '.chip.add').click(); main(pg, '.addtag input').fill('Sync')
def allticks(pg): tick('s1')(pg); tick('s2')(pg)
fails = lambda fn: "window.__rpcFailIf = f => f === '%s';" % fn   # until the test clears it: the first load ends on Try again
DRAFT, LIVE = {'admin_wire_item': item('draft')}, {'admin_wire_item': item('published')}
# name, screen, what gets ready before the press, the press, the call it makes, the mock's changes, page setup
ACTIONS = [
    ('Approve', '#/admin', None, btn('Approve', '.dt [data-id="s1"]'), 'admin_signup_decide'),
    ('Decline', '#/admin', None, btn('Decline', '.dt [data-id="s1"]'), 'admin_signup_decide'),
    ('Undo', '#/admin/approved', None, btn('Undo', '.dt [data-id="s5"]'), 'admin_signup_decide'),
    ('Approve 2', '#/admin', allticks, tap('.dt-bar [data-bulk="approve"]'), 'admin_signup_decide'),
    ('Send the welcome again', '#/admin/approved', row('s5'), tap('.joinpanel .btns .btn.ghost'), 'function:welcome'),
    ('Join requests: search', '#/admin', None, typed('.dt-search', 'ana'), 'admin_signups_page'),
    ('Join requests: another chip', '#/admin', None, tap('.dt-chip[data-status="declined"]'), 'admin_signups_page'),
    ('Join requests: more', '#/admin', None, tap('.dt-more button'), 'admin_signups_page'),
    ('Clear a blocked address', '#/admin/blocked', row('k1'), tap('.dt-panel .btn.danger'), 'admin_email_block_clear'),
    ('Blocked: search', '#/admin/blocked', None, typed('.dt-search', 'a'), 'admin_email_blocks_page'),
    ('Directory requests: Try again', '#/admin/flags', None, btn('Try again'), 'admin_request_flags', {}, fails('admin_request_flags')),
    ('Jobs: Try again', '#/admin/jobs', None, btn('Try again'), 'admin_jobs', {}, fails('admin_jobs')),
    ('Private events: Try again', '#/admin/private', None, btn('Try again'), 'admin_hidden_events', {}, "window.__MOCK.adm = {backoffice: true, staff: true};" + fails('admin_hidden_events')),
    ('Reports: a filter', '#/admin/reports', None, tap('.dt-chip[data-status="open"]'), 'admin_reports_page', {}, REPORTS),
    ('Reports: more', '#/admin/reports', None, tap('.dt-more button'), 'admin_reports_page', {}, REPORTS),
    ('Reports: open one', '#/admin/reports', None, tap('.reportname'), 'admin_report_open', {}, REPORTS),
    ('Reports: Mark as done', '#/admin/reports', lambda pg: (tap('.reportname')(pg), main(pg, '.reportend').wait_for()), btn('Mark as done'), 'admin_report_done', {}, REPORTS),
    ('Stats: another period', '#/admin/stats', None, pick('.stats select', 'year'), 'admin_stats'),
    ('Stats: the download', '#/admin/stats', None, btn('Download CSV'), 'admin_stats_file'),
    ('Feedback: status', '#/admin/feedback', row('f9'), pick('.fbmsg .btns select', 'planned'), 'admin_feedback_set'),
    ('Feedback: mark as read', '#/admin/feedback', row('f9'), btn('Mark as read', '.dt-panel'), 'admin_feedback_set'),
    ('Feedback: mark 1 as read', '#/admin/feedback', tick('f9'), tap('.dt-bar [data-bulk="read"]'), 'admin_feedback_set'),
    ('Feedback: Reply', '#/admin/feedback', row('f9'), tap('.fbmsg a[href^="mailto:"]'), 'admin_feedback_set'),
    ('Feedback: add a tag', '#/admin/feedback', lambda pg: (row('f9')(pg), newtag(pg)), tap('.addtag button'), 'admin_feedback_tag'),
    ('Feedback: take a tag off', '#/admin/feedback', row('f9'), tap('.tagchips .x'), 'admin_feedback_tag'),
    ("Feedback: a tag's kind", '#/admin/feedback', tidy, pick('.tidyrow select', 'subject'), 'admin_feedback_tag_edit'),
    ('Feedback: merge tags', '#/admin/feedback', tidy, pick('.tidyrow select', 't2', 1), 'admin_feedback_tag_edit'),
    ('Feedback: search', '#/admin/feedback', None, typed('.dt-search', 'hello'), 'admin_feedback_page'),
    ('Member roles: search', '#/admin/roles', None, typed('input[type=search]', 'ana'), 'admin_member_roles'),
    ('Member roles: a role', '#/admin/roles', None, tap('.roleslist .chip'), 'admin_set_role'),
    ('Member roles: a plan', '#/admin/roles', lambda pg: (planpop(pg), pg.locator('.plandlg input[value=tier2]').check()), changeit, 'admin_plan_set'),
    ('Member roles: a plan taken away', '#/admin/roles', planpop, lambda pg: pg.locator('.plandlg .planaway .btn').click(), 'admin_plan_set'),
    ('Member roles: extra places', '#/admin/roles', lambda pg: (planpop(pg), pg.locator('.plandlg input[type=number]').nth(1).fill('3')), changeit, 'admin_plan_extra_set'),
    ('Holding pen: search', '#/admin/wire', None, typed('.dt-search', 'bus'), 'admin_wire_pen_page'),
    ('Holding pen: auto-publish', '#/admin/wire', None, tap('.wireauto input'), 'admin_wire_set_auto_publish'),
    ('Holding pen: weekly issue', '#/admin/wire', None, tap('#wire-weekly'), 'admin_wire_set_weekly'),
    ('Wire email: business search', '#/admin/wire/item/w1', None, typed('.wiredecide input[type=search]', 'north'), 'admin_wire_business_suggest'),
    ('Wire email: approve once', '#/admin/wire/item/w1', None, tap('.wiredecide .btn.ghost'), 'admin_wire_decide'),
    ('Wire email: publish', '#/admin/wire/item/w1', None, tap('.wirepromo .btn'), 'admin_wire_publish', DRAFT),
    ('Wire email: take down', '#/admin/wire/item/w1', None, tap('.wirepromo .btn'), 'admin_wire_take_down', LIVE),
    ('Wire email: the raw email', '#/admin/wire/item/w1', None, tap('.wireitem > .btns .btn'), 'function:wire-admin'),
    ('Claims: approve', '#/admin/wire/claims', row('cl2'), tap('.claimpanel .btns .btn'), 'admin_wire_claim_decide'),
    ('Claims: search', '#/admin/wire/claims', None, typed('.dt-search', 'north'), 'admin_wire_claims_page'),
    ('Cover: find another', '#/admin/wire/cover', lambda pg: (main(pg, '.coverfind summary').click(), typed('.coverfind input', 'night')(pg)), tap('.coverfind button'), 'admin_wire_cover'),
    ('Cover: set', '#/admin/wire/cover', None, tap('.coverform button[type=submit]'), 'admin_wire_cover_set'),
    ('Past covers: older', '#/admin/wire/covers', None, btn('Older'), 'admin_wire_covers_past'),
    ('Taste makers: more', '#/admin/wire/tastemakers', None, tap('.tastemakers > p .btn.small.ghost'), 'admin_taste_makers'),
    ('Taste makers: a role', '#/admin/wire/tastemakers', tap('.tmtable button.link'), tap('.tmdetail .chip'), 'admin_set_role'),
]
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    for name, hsh, ready, press, fn, *rest in ACTIONS:
        ctx = None
        try:
            ctx, pg, pe = open_page(b, hsh, *rest); pg.set_default_timeout(5000)
            retry = lambda: main(pg, '[role=alert] button').wait_for() if len(rest) > 1 and 'rpcFailIf' in rest[1] else None   # the load and its own second try have failed
            retry()
            if ready: ready(pg)
            pg.wait_for_timeout(200); before = sent(pg)
            pg.evaluate(IDLE); press(pg)
            try: pg.wait_for_selector('#lock-code', timeout=2500)
            except Exception: pass
            pg.wait_for_timeout(300)
            locked = pg.locator('#lock-code').count() == 1 and pg.locator('main section').count() == 1
            check(name + ': idle, the lock shows and nothing is sent', locked and sent(pg) == before, [locked, sent(pg)[len(before):]])
            check(name + ': idle, no error is said', pg.locator('.flash').count() == 0 and not pe, pe)
            if not locked: continue
            writes = before.count(fn) == 0   # a call the screen makes by itself when it opens is no replay
            pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]')
            pg.wait_for_selector('#lock-code', state='detached'); pg.wait_for_timeout(400)
            check(name + ': the code brings the screen back, the press not replayed', pg.evaluate('location.hash') == hsh and not (writes and sent(pg).count(fn)), sent(pg)[len(before):])
            retry()
            pg.evaluate('window.__rpcFailIf = null')
            if ready: ready(pg)
            pg.wait_for_timeout(200); n = sent(pg).count(fn)
            if name.endswith('another chip'): press = tap('.dt-chip[data-status="all"]')   # the screen remembers the chip chosen before the lock
            press(pg); pg.wait_for_timeout(600)
            check(name + ': pressed again, it works', sent(pg).count(fn) > n and pg.locator('#lock-code').count() == 0 and not pe, [sent(pg), pe])
        except Exception as e: check(name + ': ran', False, e)
        finally:
            if ctx: ctx.close()

    # idle, and the lock can't load: the screen for a load that failed, as often as it fails, then the lock
    EVENTS = [{'id': 'h1', 'title': 'Label dinner', 'starts_at': '2027-01-15T10:00:00Z', 'ends_at': None, 'timezone': 'Asia/Tokyo', 'visibility': 'hidden', 'cancelled': False}]
    OFFICE = "window.__MOCK.adm = {backoffice: true, staff: true}; window.__MOCK.tables.events = %s;" % json.dumps(EVENTS)
    chip = lambda k: tap('.dt-chip[data-status="%s"]' % k)
    for name, hsh, init, press, again, fn, times in (
            ('Private events: Open', '#/admin/private', OFFICE, tap('.aprivate li button'), tap('.aprivate li button'), 'admin_event_open', 1),
            ('Join requests: a chip', '#/admin', '', chip('declined'), chip('all'), 'admin_signups_page', 2),
            ('another Admin page', '#/admin', '', nav('#/admin/jobs'), nav('#/admin/stats'), 'admin_stats', 1)):
        ctx, pg, pe = open_page(b, hsh, init=init); pg.set_default_timeout(5000)
        try:
            before = sent(pg); pg.evaluate(IDLE); pg.evaluate('window.__MOCK.mfa.failFactors = %d' % times); press(pg)
            for n in range(times):
                pg.wait_for_timeout(500)
                card = pg.locator('main > section').count() == 1 and "Couldn't connect" in pg.inner_text('main').replace('\u2019', "'") and main(pg, '[role=alert] button').count() == 1
                check('no connection, %s: says so in place of the screen, nothing sent (%d)' % (name, n + 1), card and sent(pg) == before, [pg.inner_text('main')[:120], sent(pg)[len(before):]])
                if not card: break
                btn('Try again')(pg)
            if not card: continue
            pg.wait_for_selector('#lock-code'); check('no connection, %s: Try again shows the lock' % name, sent(pg) == before and pg.locator('main > section').count() == 1)
            pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]')
            pg.wait_for_selector('#lock-code', state='detached'); pg.wait_for_timeout(400)
            n = sent(pg).count(fn); again(pg); pg.wait_for_timeout(500)
            check('no connection, %s: after the code it works' % name, sent(pg).count(fn) == n + 1 and pg.locator('#lock-code').count() == 0 and not pe, [sent(pg), pe])
        except Exception as e: check('no connection, %s: ran' % name, False, e)
        finally: ctx.close()

    # used 29 minutes ago: nothing is asked, and the press counts as use
    AGO = "window.__MOCK.mfa.ageSec = 90 * 60; sessionStorage.setItem('fs_admin_seen', String(Date.now() - 29 * 60e3))"
    for name, hsh, press, fn in (('a write', '#/admin', btn('Approve', '.dt [data-id="s1"]'), 'admin_signup_decide'),
                                 ('a read', '#/admin', tap('.dt-chip[data-status="declined"]'), 'admin_signups_page'),
                                 ('a News wire write', '#/admin/wire', tap('.wireauto input'), 'admin_wire_set_auto_publish')):
        ctx, pg, pe = open_page(b, hsh); n = sent(pg).count(fn)
        pg.evaluate(AGO); press(pg); pg.wait_for_timeout(500)
        check('29 minutes: ' + name + ' goes through with no lock', sent(pg).count(fn) > n and pg.locator('#lock-code').count() == 0 and not pe, [sent(pg), pe])
        check('29 minutes: ' + name + ' counts as use', pg.evaluate("Date.now() - sessionStorage.getItem('fs_admin_seen') < 60e3"))
        ctx.close()
    b.close()
print('errors:', errs)
