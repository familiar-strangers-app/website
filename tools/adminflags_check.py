# Ticket 20: Admin → Directory requests, #/admin/flags (admin_request_flags in 20261209153442_directory_no_spam.sql). Uses ui_check's mock.
#  - Admin lists flagged members with the numbers behind each flag (days at the limit, sent in 7 days, the last
#    requests: settled, ignored, declined, accepted), and the rules from the answer in a line above
#  - counts only: a message never shows, even if one came back by mistake
#  - chips with counts (All, Daily limit, Mostly ignored or declined), search and sort, all on the one answer (it's
#    asked for once: every call is logged in the admin audit)
#  - only admins: a member never sees the entry and #/admin/flags sends them away without asking the database; an
#    admin the database refuses sees "Only admins can see this"; a failed load says so with Try again, never "nobody"
#  - the wording is in all three languages (words_check), shown in Japanese here
# python3 tools/adminflags_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
RULES = {'daily_limit': 20, 'limit_days': 2, 'window_days': 7, 'last': 20, 'min': 6, 'ignored_after_days': 7}
def member(i, first, last, handle, flags, limit_days, sent, considered, ignored, declined, accepted, **kw):
    r = {'id': i, 'handle': handle, 'first_name': first, 'last_name': last, 'name': f'{first} {last}', 'flags': flags, 'limit_days': limit_days, 'sent_7d': sent,
         'last_requests': {'considered': considered, 'ignored': ignored, 'declined': declined, 'accepted': accepted}}
    r.update(kw); return r
FLAGS = {'rules': RULES, 'members': [
    member('m1', 'Ana', 'Ruiz', 'anaruiz', ['daily_limit'], 3, 58, 20, 4, 1, 15),
    # a stray message field: the screen must never show it
    member('m2', 'Ben', 'Okafor', 'benok', ['ignored_or_declined'], 0, 9, 12, 6, 2, 4, message='SECRET hello from Ben'),
    member('m3', 'Cy', 'Park', 'cypark', ['daily_limit', 'ignored_or_declined'], 2, 44, 18, 9, 3, 6)]}
def mock(flags=FLAGS, admin=True, lang='en', **adm):
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = admin; m['requestFlags'] = copy.deepcopy(flags)
    if lang != 'en':
        for p in m['tables'].get('profiles', []): p['locale'] = lang
    if adm: m['adm'] = adm
    return m
def open_page(b, m, hsh, init='', wait='.dt [data-id], .dt-empty, .dt [role=alert]'):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pops = []; pg.on('dialog', lambda d: (pops.append(d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000)
    if wait: pg.wait_for_selector(wait, timeout=5000)
    pg.wait_for_timeout(400)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
ids = lambda pg: pg.evaluate("[...document.querySelectorAll('.dt [data-id]')].map(e => e.dataset.id)")
chip = lambda pg, k: pg.locator(f'.dt-chip[data-status="{k}"]')
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
rowtext = lambda pg, i: ' '.join(pg.locator(f'.dt [data-id="{i}"]').inner_text().split())

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. An admin opens it from the App admin menu
    ctx, pg, pe = open_page(b, mock(), '#/admin')
    nav = pg.locator('#side .side-nav a[href="#/admin/flags"]')
    if W < 900: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(300)
    check('Admin has a Directory requests entry', nav.count() == 1 and nav.inner_text().strip() == 'Directory requests', pg.locator('#side .side-nav').all_inner_texts())
    nav.click(); pg.wait_for_selector('.dt [data-id]', timeout=5000); pg.wait_for_timeout(300)
    check('it opens the list', pg.evaluate('location.hash') == '#/admin/flags' and pg.locator('main h1').inner_text() == 'Directory requests', pg.locator('main h1').all_inner_texts())
    check('the entry is marked as the current one', pg.locator('#side a[href="#/admin/flags"][aria-current="page"]').count() == 1)
    check('asked the database once, with nothing', rpcs(pg, 'admin_request_flags') == [None] or rpcs(pg, 'admin_request_flags') == [{}], rpcs(pg, 'admin_request_flags'))
    rules = ' '.join(pg.locator('main .aflags-rules').inner_text().split())
    check('the rules from the answer in a line above', 'daily limit of 20 requests on 2 or more days in the last 7' in rules and 'last 20 settled' in rules and 'at least 6 settled' in rules
          and 'after 7 days counts as ignored' in rules, rules)
    check('every flagged member, most days at the limit first', ids(pg) == ['m1', 'm3', 'm2'], ids(pg))
    chips = [' '.join(chip(pg, k).inner_text().split()) for k in ('all', 'daily_limit', 'ignored_or_declined')]
    check('chips with counts', chips == ['All 3', 'Daily limit 2', 'Mostly ignored or declined 2'], chips)
    r = rowtext(pg, 'm3')
    check('both flags show on someone flagged for both', pg.locator('.dt [data-id="m3"] .aflag').count() == 2 and 'Daily limit' in r and 'Mostly ignored or declined' in r, r)
    if PHONE:
        check('phone: the numbers behind the flag', 'At the limit on 2 days · 44 sent in 7 days' in r and '18 settled: 9 ignored, 3 declined, 6 accepted' in r, r)
    else:
        heads = [x.replace('↕', '').replace('↑', '').replace('↓', '').strip() for x in pg.locator('.dt-table thead th').all_text_contents() if x.strip()]
        check('desktop: the columns', heads == ['Name', 'Flagged for', 'Days at the limit', 'Sent in 7 days', 'Last requests'], heads)
        cells = [c.strip() for c in pg.locator('.dt tr[data-id="m1"] td').all_inner_texts()]
        check('desktop: the numbers behind the flag', cells[2:] == ['3', '58', '20 settled: 4 ignored, 1 declined, 15 accepted'], cells)
    main = pg.locator('main').inner_text()
    check('counts only: no message ever shows', 'SECRET' not in main and 'hello from Ben' not in main)
    check('no sideways scrolling', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))

    # 2. Chips, search and sort, on the one answer
    chip(pg, 'ignored_or_declined').click(); pg.wait_for_timeout(300)
    check('a chip narrows the list', ids(pg) == ['m3', 'm2'], ids(pg))
    chip(pg, 'all').click(); pg.wait_for_timeout(300)
    pg.fill('.dt-search', 'okafor'); pg.wait_for_timeout(700)
    check('search by name', ids(pg) == ['m2'], ids(pg))
    pg.fill('.dt-search', ''); pg.wait_for_timeout(700)
    if PHONE: pg.select_option('.dt-phonesort select', 'name:asc')
    else: pg.click('.dt-sort[data-sort="name"]')
    pg.wait_for_timeout(300)
    check('sort by name', ids(pg) == ['m1', 'm2', 'm3'], ids(pg))
    check('still asked the database only once', len(rpcs(pg, 'admin_request_flags')) == 1, len(rpcs(pg, 'admin_request_flags')))
    # the side panel (a sheet on a phone) says the same numbers
    pg.locator('.dt [data-id="m2"] .dt-open').first.click(); pg.wait_for_timeout(300)
    pan = ' '.join(pg.locator('.dt-panel').text_content().split())
    check('the panel shows the numbers and no message', 'Sent in 7 days9' in pan and '12 settled: 6 ignored, 2 declined, 4 accepted' in pan and 'SECRET' not in pan, pan)
    check('the panel opens their page', pg.locator('.dt-panel a[href="#/m/benok"]').count() == 1)
    check('no page errors', not pe, pe); ctx.close()

    # 3. Nobody flagged
    ctx, pg, pe = open_page(b, mock({'rules': RULES, 'members': []}), '#/admin/flags')
    check('nobody flagged says so', 'Nobody is flagged right now.' in pg.locator('main').inner_text())
    check('the rules still show', 'daily limit of 20' in pg.locator('main .aflags-rules').inner_text())
    ctx.close()

    # 4. A failed load says so with Try again, never "nobody"; Try again asks again
    ctx, pg, pe = open_page(b, mock(), '#/admin/flags', init='window.__rpcFailIf = n => n === "admin_request_flags" && !window.__ok;')
    main = pg.locator('main').inner_text()
    check('a failed load says so', 'Directory requests couldn’t be loaded.' in main and 'Nobody is flagged' not in main, main[:300])
    check('it tried twice before giving up', len(rpcs(pg, 'admin_request_flags')) == 2, len(rpcs(pg, 'admin_request_flags')))
    pg.evaluate('window.__ok = true'); pg.locator('main .dt button', has_text='Try again').click(); pg.wait_for_timeout(600)
    check('Try again loads it', ids(pg) == ['m1', 'm3', 'm2'], ids(pg))
    ctx.close()

    # 4b. The database from before the directory (S.oldDb): says it couldn't load, never "nobody"
    m = mock(); m['oldDb'] = True
    ctx, pg, pe = open_page(b, m, '#/admin/flags')
    main = pg.locator('main').inner_text()
    check('old database: says it couldn\'t load, never nobody', 'Directory requests couldn’t be loaded.' in main and 'Nobody is flagged' not in main, main[:300])
    check('old database: no page errors', not pe, pe)
    ctx.close()

    # 5. Only admins can call it: the database's refusal (42501) shows as that, with no Try again
    ctx, pg, pe = open_page(b, mock(), '#/admin/flags', init='window.__MOCK.rpc.admin_request_flags = {__error: {code: "42501", message: "permission denied"}};')
    main = pg.locator('main').inner_text()
    check('a refusal says only admins can see it', 'Only admins can see this.' in main and pg.locator('main .dt button', has_text='Try again').count() == 0, main[:300])
    check('a refusal is asked once, not retried', len(rpcs(pg, 'admin_request_flags')) == 1)
    ctx.close()

    # 6. A member (not an admin) never sees the entry, and the route sends them away without asking the database
    ctx, pg, pe = open_page(b, mock(admin=False), '#/admin/flags', wait=None)
    pg.wait_for_timeout(800)
    check('a member is sent away from #/admin/flags', pg.evaluate('location.hash') == '#/profile', pg.evaluate('location.hash'))
    check('nothing asked of the database', not rpcs(pg, 'admin_request_flags'))
    check('no Directory requests entry anywhere', pg.locator('a[href="#/admin/flags"]').count() == 0)
    ctx.close()
    # and the stub's function itself refuses a member, as the database does (private.is_admin)
    ctx, pg, pe = open_page(b, mock(admin=False), '#/profile', wait=None)
    pg.wait_for_timeout(500)
    res = pg.evaluate("import('./vendor/supabase-js-2.49.4.js').then(m => m.createClient().rpc('admin_request_flags')).then(r => r.error && r.error.code)")
    check('a member calling it is refused with 42501', res == '42501', res)
    ctx.close()

    # 7. In Japanese
    ctx, pg, pe = open_page(b, mock(lang='ja'), '#/admin/flags')
    check('Japanese heading and chips', pg.locator('main h1').inner_text() == 'ディレクトリのリクエスト' and '1日の上限' in chip(pg, 'daily_limit').inner_text(), pg.locator('main h1').all_inner_texts())
    ctx.close()
    b.close()

print('PASS' if not errs else 'FAIL', errs)
