# Step 7b PR 2: Admin → Join requests on the shared table part (table.js). Uses ui_check's mock.
#  - status chips with counts, Waiting first; the old routes (#/admin/approved …) open on their chip
#  - search, sortable headings (a sort select on a phone), Came through and City filters; all asked of the database
#  - Table columns: hiding one sticks after a reload, for this person on this device
#  - tick boxes and the black bar: Approve 2 calls admin_signup_decide once and sends both welcome emails
#  - row Decline, Undo on an approved row, "Joined as @x" (no Undo) once they have a card, who decided and when
#  - HELD on a card link that brought too many sign-ups in a week; how each person came in
#  - the side panel (a sheet on a phone) with the details; menus close on an outside tap and on Escape
#  - no sideways scrolling; a staff admin sees the same list
# python3 tools/admintables_check.py [width]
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
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def su(i, first, last, **kw):
    r = {'id': i, 'first_name': first, 'last_name': last, 'email': first.lower() + '@x.test', 'city': 'Berlin', 'roles': 'Music supervisor',
         'company': 'Northside', 'heard_about': 'A friend', 'created_at': '2026-12-0%dT10:00:00Z' % (int(i[-1]) + 1), 'approved': False, 'came_via': 'website'}
    r.update(kw); return r
SIGNUPS = [
    su('s1', 'Ana', 'Ruiz', city='Lisbon'),
    su('s2', 'Ben', 'Okafor', came_via='card', brought_by={'name': 'Sam Rivera', 'handle': 'sam'}, held=True, card_week=23),
    # s3 came through a hidden event this admin can't read: the database gives no event, and the row says Private
    su('s3', 'Cy', 'Park', approved=True, has_card=True, handle='cypark', decided_by='Tim Bern', decided_at='2026-12-06T09:00:00Z',
       came_via='event_invite', brought_by={'name': 'Sam Rivera', 'handle': 'sam'}, event=None),
    su('s4', 'Di', 'Lund', declined_at='2026-12-06T09:30:00Z', decided_by='Tim Bern', decided_at='2026-12-06T09:30:00Z'),
    su('s5', 'Eve', 'Moss', approved=True, has_card=False, decided_by='Tim Bern', decided_at='2026-12-06T08:00:00Z', welcome_sent_at='2026-12-06T08:00:01Z',
       came_via='event', event={'id': 'e9', 'title': 'Launch night'}),
]
def mock(**adm):
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = True; m['rpc']['admin_signups'] = copy.deepcopy(SIGNUPS)
    m['fn'] = {'welcome': {'ok': True}}
    if adm: m['adm'] = adm
    return m
def open_page(b, m, hsh, ctx=None):
    ctx = ctx or b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    dialogs = []; pg.on('dialog', lambda d: (dialogs.append(d.message), d.accept()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000)
    pg.wait_for_selector('.dt [data-id], .dt-empty', timeout=5000); pg.wait_for_timeout(300)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
last = lambda pg, fn: (rpcs(pg, fn) or [{}])[-1]
ids = lambda pg: pg.evaluate("[...document.querySelectorAll('.dt [data-id]')].map(e => e.dataset.id)")
chip = lambda pg, k: pg.locator(f'.dt-chip[data-status="{k}"]')
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The list opens on Waiting, with counts on every chip
    ctx, pg, pe = open_page(b, mock(), '#/admin')
    check('heading says Join requests', 'Join requests' in pg.locator('main h1').inner_text())
    first = rpcs(pg, 'admin_signups_page')[0] if rpcs(pg, 'admin_signups_page') else {}
    check('asks the database for one page of Waiting', first == {'p_status': 'waiting', 'p_q': None, 'p_via': None, 'p_city': None, 'p_sort': 'created_at', 'p_dir': 'desc', 'p_limit': 50, 'p_offset': 0}, first)
    check('Waiting is on by default', chip(pg, 'waiting').get_attribute('aria-pressed') == 'true')
    check('chips show counts', [chip(pg, k).inner_text().strip() for k in ['waiting', 'approved', 'declined', 'all']] == ['Waiting 2', 'Approved 2', 'Declined 1', 'All 5'],
          [chip(pg, k).inner_text() for k in ['waiting', 'approved', 'declined', 'all']])
    check('waiting rows, newest first', ids(pg) == ['s2', 's1'], ids(pg))
    ben = pg.locator('.dt [data-id="s2"]').inner_text()
    check('how they came in: card link and who brought them', 'Card link: Sam Rivera' in ben, ben)
    check('HELD shows on a busy card link', pg.locator('.dt [data-id="s2"] .tag.held').count() == 1)
    check('a cold sign-up says so', 'Website, cold' in pg.locator('.dt [data-id="s1"]').inner_text())
    if PHONE:
        check('phone: rows stack, no table', pg.locator('ul.dt-phone li.dt-prow').count() == 2 and pg.locator('table.dt-table').count() == 0)
        check('phone: no Table columns button', not pg.locator('.dt-colsbtn').is_visible())
        check('phone: each row has Approve and Decline', pg.locator('.dt-prow[data-id="s1"] .dt-actions button').all_inner_texts() == ['Approve', 'Decline'])
    else:
        heads = pg.locator('.dt-table thead th').all_inner_texts()
        check('desktop: the columns from the brief (Heard about us off until picked)', all(any(x.lower() in hh.lower() for hh in heads) for x in ['Name', 'Email', 'City', 'Role', 'Business', 'Came through', 'Signed up', 'Status']) and not any('heard' in hh.lower() for hh in heads), heads)
        check('desktop: row actions Approve and Decline', pg.locator('tr[data-id="s1"] .dt-actions button').all_inner_texts() == ['Approve', 'Decline'])
    check('no sideways scrolling', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))

    # 2. Search goes to the database
    pg.fill('.dt-search', 'ben'); pg.wait_for_timeout(700)
    check('search asks the database', last(pg, 'admin_signups_page').get('p_q') == 'ben', last(pg, 'admin_signups_page'))
    check('search narrows the list', ids(pg) == ['s2'], ids(pg))
    pg.fill('.dt-search', ''); pg.wait_for_timeout(700)

    # 3. Sorting
    if PHONE:
        pg.select_option('.dt-phonesort select', 'name:asc'); pg.wait_for_timeout(400)
    else:
        pg.click('.dt-sort[data-sort="name"]'); pg.wait_for_timeout(400)
        check('sorted heading is marked', pg.locator('th[aria-sort="ascending"] .dt-sort[data-sort="name"]').count() == 1)
    a = last(pg, 'admin_signups_page')
    check('sort by name asks the database', a.get('p_sort') == 'name' and a.get('p_dir') == 'asc', a)
    check('rows come back in that order', ids(pg) == ['s1', 's2'], ids(pg))

    # 4. Filters: Came through, with an outside tap closing the menu
    pg.click('.dt-filter[data-filter="via"]'); pg.wait_for_timeout(200)
    menu = pg.locator('.dt-filter[data-filter="via"] + .dt-menu')
    opts = menu.locator('.dt-menuitem').all_inner_texts()
    check('Came through lists the ways in', 'Card link' in opts and 'Any' in opts[0], opts)
    pg.mouse.click(5, 880); pg.wait_for_timeout(200)
    check('an outside tap closes the menu', menu.is_hidden())
    pg.click('.dt-filter[data-filter="via"]'); pg.wait_for_timeout(200)
    menu.locator('.dt-menuitem', has_text='Card link').click(); pg.wait_for_timeout(400)
    check('the filter asks the database', last(pg, 'admin_signups_page').get('p_via') == 'card', last(pg, 'admin_signups_page'))
    check('the filter chip says what it is set to', 'Card link' in pg.locator('.dt-filter[data-filter="via"]').inner_text() and ids(pg) == ['s2'], ids(pg))
    pg.click('.dt-filter[data-filter="via"]'); pg.wait_for_timeout(200)
    menu.locator('.dt-menuitem').first.click(); pg.wait_for_timeout(400)
    check('Any clears the filter', last(pg, 'admin_signups_page').get('p_via') is None and len(ids(pg)) == 2)

    # 5. Table columns: hide Email, it stays hidden after a reload; Escape closes the menu
    if not PHONE:
        pg.click('.dt-colsbtn'); pg.wait_for_timeout(200)
        cm = pg.locator('.dt-tools .dt-menu')
        check('Table columns opens', cm.is_visible())
        check('Name is always shown, so it isn\'t in the menu', 'Name' not in cm.inner_text())
        cm.locator('label', has_text='Email').locator('input').uncheck(); pg.wait_for_timeout(200)
        cm.locator('label', has_text='Heard about us').locator('input').check(); pg.wait_for_timeout(200)
        check('Heard about us can be turned on', 'HEARD ABOUT US' in pg.locator('.dt-table thead').inner_text().upper())
        check('Email column hidden', 'EMAIL' not in pg.locator('.dt-table thead').inner_text().upper())
        pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
        check('Escape closes the menu', cm.is_hidden())
        pg.reload(); pg.wait_for_selector('.dt [data-id]', timeout=5000); pg.wait_for_timeout(300)
        check('hidden column stays hidden after a reload', 'EMAIL' not in pg.locator('.dt-table thead').inner_text().upper() and pg.locator('.dt-table tbody tr').count() == 2)
        saved = pg.evaluate("Object.keys(localStorage).filter(k => k.startsWith('fs_cols:admin_joins:'))")
        check('saved for this person', len(saved) == 1 and saved[0] != 'fs_cols:admin_joins:', saved)

    # 6. Bulk: tick both, the black bar offers Approve 2 (pink) and Decline 2
    if PHONE:
        for i in ['s1', 's2']: pg.locator(f'.dt-prow[data-id="{i}"] .dt-tick').check()
    else:
        pg.locator('.dt-all').check()
    pg.wait_for_timeout(200)
    bar = pg.locator('.dt-bar')
    check('the bulk bar shows', bar.is_visible() and '2 selected' in bar.inner_text(), bar.inner_text() if bar.count() else '')
    check('bulk: Approve 2 is the main button', pg.locator('.dt-bar [data-bulk="approve"]').inner_text() == 'Approve 2' and 'ghost' not in (pg.locator('.dt-bar [data-bulk="approve"]').get_attribute('class') or ''))
    check('bulk: Decline 2 is there too', pg.locator('.dt-bar [data-bulk="decline"]').inner_text() == 'Decline 2')
    check('picked rows are marked', pg.locator('.dt [data-id].picked').count() == 2)
    pg.click('.dt-bar [data-bulk="approve"]'); pg.wait_for_timeout(600)
    d = rpcs(pg, 'admin_signup_decide')
    check('bulk approve: one call with both', d == [{'p_ids': ['s2', 's1'], 'p_decision': 'approve'}] or d == [{'p_ids': ['s1', 's2'], 'p_decision': 'approve'}], d)
    wl = sorted(x['signup_id'] for x in rpcs(pg, 'function:welcome'))
    check('bulk approve: a welcome email each', wl == ['s1', 's2'], wl)
    check('bulk approve: says so', 'Approved 2' in pg.locator('body').inner_text())
    check('the bar goes away', bar.is_hidden())
    errs.extend(pe); ctx.close()

    # 7. One row: Decline (nothing sent)
    ctx, pg, pe = open_page(b, mock(), '#/admin')
    sel = '.dt-prow[data-id="s1"]' if PHONE else 'tr[data-id="s1"]'
    pg.locator(sel + ' .dt-actions button', has_text='Decline').click(); pg.wait_for_timeout(500)
    check('row decline', rpcs(pg, 'admin_signup_decide') == [{'p_ids': ['s1'], 'p_decision': 'decline'}], rpcs(pg, 'admin_signup_decide'))
    check('declining sends no email', rpcs(pg, 'function:welcome') == [])

    # 8. The panel: everything about them, the decide hint, and it closes
    pg.locator(f'.dt [data-id="s2"] .dt-open').click(); pg.wait_for_timeout(300)
    panel = pg.locator('.dt-panel')
    ptxt = panel.inner_text()
    check('panel opens with their details', panel.is_visible() and 'ben okafor' in ptxt.lower() and 'ben@x.test' in ptxt and 'A friend' in ptxt and 'Card link: Sam Rivera' in ptxt, ptxt[:300])
    check('panel: Approve and Decline', panel.locator('.btns button').all_inner_texts()[:2] == ['Approve', 'Decline'])
    check('panel is a sheet on a phone, a side panel on desktop', ('sheet' in (panel.get_attribute('class') or '')) == PHONE)
    if not PHONE: check('the open row is marked', pg.locator('tr[data-id="s2"].open').count() == 1)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    check('Escape closes the panel', panel.is_hidden())
    pg.locator(f'.dt [data-id="s2"] .dt-open').click(); pg.wait_for_timeout(200)
    pg.click('.dt-panel .dt-close'); pg.wait_for_timeout(200)
    check('the close button closes it', panel.is_hidden())
    errs.extend(pe); ctx.close()

    # 9. Approved: the old route opens on its chip; who decided; Undo only until they've joined
    ctx, pg, pe = open_page(b, mock(), '#/admin/approved')
    check('old route #/admin/approved opens Approved', chip(pg, 'approved').get_attribute('aria-pressed') == 'true' and sorted(ids(pg)) == ['s3', 's5'], ids(pg))
    cy = pg.locator('.dt [data-id="s3"]').inner_text(); eve = pg.locator('.dt [data-id="s5"]').inner_text()
    check('a hidden event the admin can\'t read shows as Private, with who invited them', 'Sam Rivera invited them to Private' in cy and '?' not in cy, cy)
    check('an event the admin can read is named', 'Event: Launch night' in eve, eve)
    cy = pg.locator('.dt [data-id="s3"]').inner_text()
    check('joined: says so, no Undo', 'Joined as @cypark' in cy and pg.locator('.dt [data-id="s3"] .dt-actions button').count() == 0, cy)
    check('done rows show who decided', 'by Tim Bern' in pg.locator('.dt [data-id="s5"]').inner_text())
    check('no tick boxes on done rows', pg.locator('.dt [data-id="s5"] input.dt-tick').count() == 0)
    pg.locator('.dt [data-id="s5"] .dt-actions button', has_text='Undo').click(); pg.wait_for_timeout(500)
    check('Undo calls the database', rpcs(pg, 'admin_signup_decide') == [{'p_ids': ['s5'], 'p_decision': 'undo'}], rpcs(pg, 'admin_signup_decide'))
    pg.locator('.dt [data-id="s5"] .dt-open').click(); pg.wait_for_timeout(300)
    check('panel: Resend for an approved person without a card', pg.locator('.dt-panel button', has_text='Send welcome email again').count() == 1)
    pg.click('.dt-panel .dt-close'); pg.wait_for_timeout(200)
    chip(pg, 'declined').click(); pg.wait_for_timeout(400)
    check('Declined chip asks for declined', last(pg, 'admin_signups_page').get('p_status') == 'declined' and ids(pg) == ['s4'], ids(pg))
    check('a declined row can be undone', pg.locator('.dt [data-id="s4"] .dt-actions button', has_text='Undo').count() == 1)
    check('no sideways scrolling (done rows)', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    pg.screenshot(path=f'/tmp/k/admintables_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # 10. Nothing waiting: says so; a staff admin sees the same list
    m = mock(kind='staff'); m['rpc']['admin_signups'] = [s for s in m['rpc']['admin_signups'] if s['id'] in ('s3',)]
    ctx, pg, pe = open_page(b, m, '#/admin')
    check('empty Waiting says so', pg.locator('.dt-empty').count() == 1 and chip(pg, 'waiting').inner_text().strip() == 'Waiting 0', pg.locator('main').inner_text()[:300])
    check('staff admin: same chips', chip(pg, 'approved').inner_text().strip() == 'Approved 1')
    errs.extend(pe); ctx.close()

    # 11. A member who isn't admin never asks for the list
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = False; m['rpc']['admin_signups'] = copy.deepcopy(SIGNUPS)
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.goto(BASE + '/app/#/admin'); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(600)
    check('not admin: no join list asked for', rpcs(pg, 'admin_signups_page') == [] and pg.locator('.dt').count() == 0)
    ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
