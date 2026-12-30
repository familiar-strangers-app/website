# Tickets 16 and 17: Admin → Jobs and emails, #/admin/jobs (admin_jobs(), contract: Part 3 of the tickets' design). Uses ui_check's mock.
#  - one read-only screen: each scheduled job's latest answer (fine, or its problem in the database's words) and the
#    problems of the last 30 days; the emails that didn't send (kind, tries, last try, reason, never who); the failed
#    deletions (step, when, reason). Each part says when it's empty. No button on it changes anything
#  - kinds, jobs and steps in words; an unknown one shows its raw name
#  - only admins: a member never sees the entry and the route sends them away without asking the database; an admin the
#    database refuses (42501) sees "Only admins can see this."; a failed call is tried once more, then the usual error
#    with Try again, never a blank page; a database without admin_jobs() shows the same error and the other screens work
#  - the entry is in Admin's row of buttons and the route opens straight from its link; nothing scrolls sideways
# python3 tools/adminjobs_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
EMPTY = {'jobs': [], 'problems': [], 'stuck': [], 'deletions': []}
LONG = 'x' * 200
ODD = {'jobs': [{'job': 'mystery-job', 'called_at': '2026-12-14T09:00:00Z', 'answered_at': None, 'ok': False, 'problem': 'no answer ' + LONG}],
       'problems': [{'job': 'mystery-job', 'problem': LONG, 'first_at': '2026-12-14T09:00:00Z', 'last_at': '2026-12-14T09:00:00Z', 'times': 1}],
       'stuck': [{'kind': 'carrier_pigeon', 'tries': 5, 'last_try_at': '2026-12-14T09:00:00Z', 'reason': LONG}],
       'deletions': [{'step': 'moon', 'failed_at': '2026-12-14T09:00:00Z', 'error': LONG}]}
def mock(jobs=None, admin=True, lang='en'):
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = admin
    if jobs is not None: m['adminJobs'] = copy.deepcopy(jobs)
    if lang != 'en':
        for p in m['tables'].get('profiles', []): p['locale'] = lang
    return m
WAIT = 'main .ajobs-part, main .ajobs-failed'
def open_page(b, m, hsh, init='', wait=WAIT):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000)
    if wait: pg.wait_for_selector(wait, timeout=6000)
    pg.wait_for_timeout(400)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
part = lambda pg, k: ' '.join(pg.locator(f'main [data-part="{k}"]').inner_text().split())
items = lambda pg, k: pg.locator(f'main .ajobs-part[data-part="{k}"] > ul > li').count()
day = lambda pg, iso: pg.evaluate("d => new Intl.DateTimeFormat('en', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }).format(new Date(d))", iso)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. An admin opens it from the App admin menu
    ctx, pg, pe = open_page(b, mock(), '#/admin', wait='.dt [data-id], .dt-empty')
    nav = pg.locator('#side .side-nav a[href="#/admin/jobs"]')
    if W < 900: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(300)
    check('Admin has a Jobs entry', nav.count() == 1 and nav.inner_text().strip() == 'Jobs and emails', pg.locator('#side .side-nav').all_inner_texts())
    nav.click(); pg.wait_for_selector(WAIT, timeout=6000); pg.wait_for_timeout(300)
    check('it opens the screen', pg.evaluate('location.hash') == '#/admin/jobs' and pg.locator('main h1').inner_text() == 'Jobs and emails', pg.locator('main h1').all_inner_texts())
    check('the entry is marked as the current one', pg.locator('#side a[href="#/admin/jobs"][aria-current="page"]').count() == 1)
    check('the line under the title', 'Read only. The live check emails you when something here goes wrong.' in pg.locator('main .ajobs').inner_text())
    check('asked the database once, with nothing', rpcs(pg, 'admin_jobs') in ([None], [{}]), rpcs(pg, 'admin_jobs'))
    # the jobs
    s = part(pg, 'scheduled')
    check('scheduled jobs: four, in words', items(pg, 'scheduled') == 4 and all(x in s for x in ('Emails', 'Event reminders', 'Account deletions', 'News wire')), s)
    check('a fine job says Fine', pg.locator('main [data-job="emails"] .st').inner_text() == 'Fine' and pg.locator('main [data-job="reminders"] .st').inner_text() == 'Fine')
    wp = ' '.join(pg.locator('main [data-job="wire-process"]').inner_text().split())
    check('a job with a problem says it in the database\'s words', 'Problem' in wp and 'wire: WIRE_FROM not set' in wp, wp)
    check('when it last answered', ('Last answered ' + day(pg, '2026-12-14T09:01:02Z')) in part(pg, 'scheduled'), s)
    pr = part(pg, 'problems')
    check('the problems of the last 30 days', pg.locator('main [data-part="problems"] li').count() == 3 and 'wire: WIRE_FROM not set' in pr and '5761×' in pr
          and ('First seen ' + day(pg, '2026-12-10T08:00:00Z')) in pr and 'timed out' in pr, pr)
    # the emails
    st = part(pg, 'stuck')
    check('emails that didn\'t send: kind, tries, last try, reason', items(pg, 'stuck') == 2 and 'Event invite' in st and 'News wire claim' in st
          and ('Tries: 5 · last tried ' + day(pg, '2026-12-13T22:10:00Z')) in st and '500 internal server error' in st, st)
    check('never who it was for', '@' not in st, st)
    for lang, name in (('en', 'About an account or a report'), ('ja', 'アカウントまたは報告について'), ('es-419', 'Sobre una cuenta o un reporte')):
        c2, p2, _ = open_page(b, mock(dict(EMPTY, stuck=[{'kind': 'account', 'tries': 5, 'last_try_at': '2026-12-14T09:00:00Z', 'reason': '500'}]), lang=lang), '#/admin/jobs')
        check('the emails about an account have a name: ' + lang, name in part(p2, 'stuck'), part(p2, 'stuck')); c2.close()
    # the deletions
    de = part(pg, 'deletions')
    check('deletions that failed: step, when, reason', items(pg, 'deletions') == 1 and 'Removing their pictures' in de and day(pg, '2026-12-14T03:00:19Z') in de and 'storage: timed out' in de, de)
    check('read only: no button on the screen', pg.locator('main .ajobs button, main .ajobs input, main .ajobs select').count() == 0)
    check('no sideways scrolling', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    check('no page errors', not pe, pe); ctx.close()

    # 2. Everything empty: each part says so
    ctx, pg, pe = open_page(b, mock(EMPTY), '#/admin/jobs')
    main = ' '.join(pg.locator('main').inner_text().split())
    check('empty: each part says so', all(x in main for x in ('No job has answered yet.', 'Every job answered fine.', 'No stuck emails.', 'No failed deletions.')), main[:400])
    check('empty: the headings still show', all(x.lower() in main.lower() for x in ('Scheduled jobs', 'Problems in the last 30 days', "Emails that didn't send", 'Deletions that failed')), main[:400])
    ctx.close()

    # 3. Unknown names show as they are; long unbroken texts don't push the page sideways
    ctx, pg, pe = open_page(b, mock(ODD), '#/admin/jobs')
    main = pg.locator('main').inner_text()
    check('unknown job, kind and step show their raw names', 'mystery-job' in main and 'carrier_pigeon' in main and 'moon' in main, main[:400])
    check('a job with no answer says so', 'No answer yet' in main)
    check('long texts: no sideways scrolling', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    check('odd answer: no page errors', not pe, pe); ctx.close()

    # 4. A failed call is tried once more, then the usual error with Try again; Try again asks again
    ctx, pg, pe = open_page(b, mock(), '#/admin/jobs', init='window.__rpcFailIf = n => n === "admin_jobs" && !window.__ok;')
    main = pg.locator('main').inner_text()
    check('a failed load shows the usual error, not a blank page', 'Something went wrong. Try again in a moment.' in main and 'Jobs and emails' in main and 'No stuck emails' not in main, main[:300])
    check('it tried twice before giving up', len(rpcs(pg, 'admin_jobs')) == 2, len(rpcs(pg, 'admin_jobs')))
    pg.evaluate('window.__ok = true'); pg.locator('main .ajobs button', has_text='Try again').click()
    pg.wait_for_selector('main .ajobs-part', timeout=6000); pg.wait_for_timeout(300)
    check('Try again loads it', items(pg, 'scheduled') == 4, part(pg, 'scheduled'))
    ctx.close()

    # 5. A database without admin_jobs() (the screen live before the migration): the usual error, asked once; the other screens still work
    ctx, pg, pe = open_page(b, mock(), '#/admin/jobs', init='window.__MOCK.rpc.admin_jobs = {__error: {code: "PGRST202", message: "Could not find the function public.admin_jobs in the schema cache"}};')
    main = pg.locator('main').inner_text()
    check('no admin_jobs(): the usual error', 'Something went wrong. Try again in a moment.' in main and pg.locator('main .ajobs button', has_text='Try again').count() == 1, main[:300])
    check('no admin_jobs(): asked once', len(rpcs(pg, 'admin_jobs')) == 1, len(rpcs(pg, 'admin_jobs')))
    check('no admin_jobs(): no page errors', not pe, pe)
    if W < 900: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(300)
    pg.locator('#side a[href="#/admin/flags"]').click(); pg.wait_for_selector('.dt [data-id], .dt-empty', timeout=6000)
    check('no admin_jobs(): Directory requests still opens', pg.locator('main h1').inner_text() == 'Directory requests')
    ctx.close()

    # 6. The database refuses (42501): only admins, no Try again, asked once
    ctx, pg, pe = open_page(b, mock(), '#/admin/jobs', init='window.__MOCK.rpc.admin_jobs = {__error: {code: "42501", message: "permission denied"}};')
    main = pg.locator('main').inner_text()
    check('a refusal says only admins can see it', 'Only admins can see this.' in main and pg.locator('main .ajobs button', has_text='Try again').count() == 0, main[:300])
    check('a refusal is asked once, not retried', len(rpcs(pg, 'admin_jobs')) == 1)
    ctx.close()

    # 7. A member (not an admin) never sees the entry, and the route sends them away without asking the database
    ctx, pg, pe = open_page(b, mock(admin=False), '#/admin/jobs', wait=None)
    pg.wait_for_timeout(800)
    check('a member is sent away from #/admin/jobs', pg.evaluate('location.hash') == '#/profile', pg.evaluate('location.hash'))
    check('nothing asked of the database', not rpcs(pg, 'admin_jobs'))
    check('no Jobs entry anywhere', pg.locator('a[href="#/admin/jobs"]').count() == 0)
    res = pg.evaluate("import('./vendor/supabase-js-2.49.4.js').then(m => m.createClient().rpc('admin_jobs')).then(r => r.error && r.error.code)")
    check('a member calling it is refused with 42501', res == '42501', res)
    ctx.close()

    # 8. In Japanese
    ctx, pg, pe = open_page(b, mock(lang='ja'), '#/admin/jobs')
    check('Japanese heading and parts', pg.locator('main h1').inner_text() == 'ジョブとメール' and '送れなかったメール' in pg.locator('main').inner_text(), pg.locator('main h1').all_inner_texts())
    check('Japanese: no sideways scrolling', nowide(pg))
    ctx.close()
    b.close()

print('PASS' if not errs else 'FAIL', errs)
