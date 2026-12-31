# New-look 58 part 3: App admin → Reports, #/admin/reports, the app owner's account only. Uses ui_check's mock; the reports
# are the stub's S.reports.
#  - the list as drawn: All on first, the three filters with their counts, the columns at 1280 and the rows at 390, "No reports."
#  - one report over the list: what's drawn and nothing in place of what isn't built; New goes once it has been opened;
#    each press asks once; Mark as done changes the row, the filters and the menu's number, and says when it didn't work
#  - the number of open reports in the menu: none at 0, none when it couldn't be read, none while the lock is up
#  - slow, stalled, failed and refused calls; a report that has gone; more than a page of them
#  - on hold (new-look 58 part 4): the pop-up, the held box, off hold, the filter and the pill; slow, failed, refused and
#    doubled presses; a database without holds shows none of it
#  - a hold kept after its account was deleted, and an account that joined with that email: the rows, the pop-ups, taking them
#    off; the months are the setting's; with neither, nothing on the page changes
#  - the reply to whoever sent it (new-look 58 part 4): as drawn, once however often it's pressed, no answer, refused, late
#  - closing an account on hold (new-look 58 part 4): the name typed, once however often it's pressed, the refusal with one, two and
#    three businesses, no answer (saved or not), refused, closed or taken off hold elsewhere
#  - keyboard and focus; the idle lock over an open report; a staff admin has no line, no page and sends no call
# python3 tools/adminreports_check.py [width]     SHOTS=<folder> keeps a picture of each state
from chrome import CHROME, BASE
from fake_audio import FAKE, ON, PLAYED
from playwright.sync_api import sync_playwright
import json, os, sys, copy
from datetime import datetime, timedelta
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
asked, say = [], True
SIZE = 'phone' if PHONE else 'desktop'
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)
OWNER = {'listed': True, 'unlocked': True, 'staff': True, 'backoffice': True, 'kind': 'super'}
STAFF = {'listed': True, 'unlocked': True, 'staff': True, 'backoffice': False, 'kind': 'staff'}
now = datetime.now().replace(hour=9, minute=40, second=0, microsecond=0)
iso = lambda d: d.astimezone().isoformat()
def rep(i, about, frm, reason, at, **kw):
    return dict({'id': i, 'about': about, 'about_first': about.split(' ')[0], 'about_id': 'p-' + i, 'about_line': 'DJ · Auckland', 'avatar_path': None,
                 'from': frm, 'from_first': frm.split(' ')[0], 'reason': reason, 'note': None, 'sent_at': iso(at), 'opened': False, 'done': False, 'reported': 1, 'blocked_by': 0, 'can_reply': True}, **kw)
NOTE = 'Two rude replies to me on the SYNC board this week, after I’d asked Kit to stop.'
KIT = rep('r1', 'Kit Marlow', 'Ana Ruiz', 'unsafe', now, note=NOTE, reported=2, blocked_by=3)
MAX = rep('r2', 'Max Webb', 'Leo Park', 'pretending', now - timedelta(days=12), opened=True, done=True, about_line='Booker')
DEE = rep('r3', 'Dee Hart', 'Ray Cole', 'unwanted', now - timedelta(days=21), opened=True, done=True, about_line='', reported=4, blocked_by=1)
def mock(reports=(KIT, MAX, DEE), adm=OWNER, lang='en'):
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = True; m['adm'] = dict(adm); m['sounds'] = {m['session']['user']['id']: ON}; m['reports'] = copy.deepcopy(list(reports))
    for p in m['tables'].get('profiles', []): p['locale'] = lang
    return m
LIST = 'main .reportlist'
DONE_LOADING = LIST + ' [data-id], ' + LIST + ' .reportnone, ' + LIST + ' [role=alert]'
FAST = 'window.__dbTiming = { tries: 2, limitMs: 500, pauseMs: 50 };'
def open_page(b, m, hsh='#/admin/reports', init='', wait=DONE_LOADING):
    global asked, say; asked, say = [], True   # what the browser asked, and the answer it gets
    ctx = b.new_context(viewport={'width': W, 'height': 844 if PHONE else 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.set_default_timeout(6000); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.on('dialog', lambda d: (asked.append(d.message), d.accept() if say else d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000)
    if wait: pg.wait_for_selector(wait)
    pg.wait_for_timeout(300)
    return ctx, pg, pe
def shot(pg, state, name='Adminreports'):
    if os.environ.get('SHOTS'): pg.wait_for_timeout(150); pg.screenshot(path=os.path.join(os.environ['SHOTS'], f'{name}_{SIZE}{"-" + state if state else ""}.png'))
def closes(pg, name, pe, ctx): check(name + ': no page errors', not pe, pe); ctx.close()
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
words = lambda pg, sel: ' '.join(pg.locator(sel).first.inner_text().split())
ids = lambda pg: pg.evaluate("[...document.querySelectorAll('main .reportlist [data-id]')].map(e => e.dataset.id)")
row = lambda pg, i: words(pg, f'{LIST} [data-id="{i}"]')
chips = lambda pg: pg.locator('main .dt-chip:visible').all_inner_texts()
on = lambda pg: pg.locator('main .dt-chip[aria-pressed=true]').all_inner_texts()
chip = lambda pg, k: pg.locator(f'main .dt-chip[data-status="{k}"]')
name = lambda pg, i: pg.locator(f'{LIST} [data-id="{i}"] .reportname')
number = lambda pg: pg.evaluate("[...document.querySelectorAll('#side a[href=\"#/admin/reports\"] .navcount')].map(e => e.textContent).join()")
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
focus = lambda pg: pg.evaluate("(e => e.dataset.status || e.dataset.sort || (e.closest('[data-id]') || {dataset: {}}).dataset.id || e.getAttribute('aria-label') || e.textContent)(document.activeElement)")
DLG = 'dialog.reportdlg'
def opened(pg, i, wait='.reportfrom'): name(pg, i).click(); pg.wait_for_selector(DLG + ' ' + wait)
done = lambda pg: pg.locator(DLG + ' button', has_text='Mark as done')
reply = lambda pg: pg.locator(DLG + ' .replyto')
ASK = 'dialog.holdask'
def write(pg, text):   # press Reply, and type
    reply(pg).click(); pg.wait_for_selector(ASK); pg.wait_for_timeout(550)
    if text: pg.fill('#reply-message', text)
def let_go(pg):   # Escape, and yes to throwing the words away
    pg.keyboard.press('Escape'); pg.locator('.appdialog .btn.danger').click(); pg.wait_for_selector(ASK, state='detached')
RED = 'rgb(185, 28, 28)'
colour = lambda pg, sel: pg.locator(sel).first.evaluate('e => getComputedStyle(e).color')
def line_above(pg, what):   # why there's no reply: a line of its own, over the buttons (on a phone those two wrap, as they're drawn)
    at = pg.evaluate("[...document.querySelectorAll('dialog.reportdlg .reportend > *')].map(e => [e.className, e.getBoundingClientRect()]).filter(([, r]) => r.height).map(([c, r]) => [c, Math.round(r.top), Math.round(r.bottom), Math.round(r.width)])")
    line, rest = [x for x in at if 'noreply' in x[0]], [x for x in at if 'noreply' not in x[0]]
    check(what + ': why there’s no reply is on its own line above the buttons', len(line) == 1 and len(rest) == 2 and all(x[1] >= line[0][2] for x in rest) and (PHONE or rest[0][1] == rest[1][1]), at)
send = lambda pg: pg.locator(ASK + ' .reportend .btn:not(.ghost)')
sent = lambda pg: [[a['p_report'], a['p_message']] for a in rpcs(pg, 'admin_report_reply')]
sends = lambda pg: len({a['p_id'] for a in rpcs(pg, 'admin_report_reply')})
kept = lambda pg, i='r1': pg.evaluate("i => (window.__MOCK.reports.find(r => r.id === i).replies || []).map(r => r.message)", i)
def go(pg, to): pg.evaluate('h => { location.hash = h; }', to); pg.wait_for_timeout(600)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The menu line and the list
    ctx, pg, pe = open_page(b, mock(), '#/admin', wait='.dt [data-id], .dt-empty')
    side = pg.locator('#side .side-nav a').evaluate_all("l => l.map(a => a.getAttribute('href'))")
    check('the line sits after Support', side.index('#/admin/reports') == side.index('#/admin/feedback') + 1, side)
    line = pg.locator('#side a[href="#/admin/reports"]')
    check('its name, icon and number', line.locator('span').first.text_content() == 'Reports' and line.locator('svg').count() == 1 and number(pg) == '1', line.inner_html())
    check('the number is said in words', line.locator('.navcount').get_attribute('aria-label') == '1 open')
    check('no report is read before the page opens', rpcs(pg, 'admin_reports_page') == [])
    if PHONE: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(300)
    shot(pg, '', 'Menuadminowner')
    line.click(); pg.wait_for_selector(LIST + ' [data-id]'); pg.wait_for_timeout(200)
    check('it opens Reports, lit', words(pg, 'main h1') == 'Reports' and line.get_attribute('aria-current') == 'page')
    check('the line under the title', 'When a member reports someone. Only you see these.' in words(pg, 'main'))
    check('the filters, with All on first', chips(pg) == ['Open 1', 'Done 2', 'All 3'] and on(pg) == ['All 3'], [chips(pg), on(pg)])
    check('asked once, for all of them, newest first', rpcs(pg, 'admin_reports_page') == [{'p_status': 'all', 'p_sort': 'sent_at', 'p_dir': 'desc', 'p_limit': 50, 'p_offset': 0}], rpcs(pg, 'admin_reports_page'))
    day = pg.evaluate("d => { d = new Date(d); return d.getDate() + ' ' + d.toLocaleString('en', { month: 'short' }) + (d.getFullYear() === new Date().getFullYear() ? '' : ' ' + d.getFullYear()); }", MAX['sent_at'])
    if PHONE:
        check('phone: rows, no table', pg.locator(LIST + ' li').count() == 3 and pg.locator(LIST + ' table').count() == 0)
        check('phone: an open one', row(pg, 'r1') == 'Kit Marlow Rude, threatening or unsafe From Ana Ruiz · Today Open New', row(pg, 'r1'))
        check('phone: a done one', row(pg, 'r2') == f'Max Webb Pretending to be someone else From Leo Park · {day} Done', row(pg, 'r2'))
    else:
        check('desktop: the columns', [x.lower() for x in pg.locator(LIST + ' th').all_inner_texts()] == ['about', 'what’s wrong', 'from', 'sent ↓', 'status'], pg.locator(LIST + ' th').all_inner_texts())
        check('desktop: an open one', row(pg, 'r1') == 'Kit Marlow Rude, threatening or unsafe Ana Ruiz Today Open New', row(pg, 'r1'))
        check('desktop: a done one', row(pg, 'r2') == f'Max Webb Pretending to be someone else Leo Park {day} Done', row(pg, 'r2'))
    check('newest first', ids(pg) == ['r1', 'r2', 'r3'], ids(pg))
    check('nothing sideways', nowide(pg)); shot(pg, 'list')
    size = lambda sel: pg.evaluate("s => { const r = document.querySelector(s).getBoundingClientRect(); return [Math.round(r.height), Math.round(r.top * 10) / 10, Math.round(r.bottom * 10) / 10]; }", sel)
    pill = pg.evaluate("[...document.querySelectorAll('main .reportmarks .pill, main .reportmarks .bdg')].slice(0, 2).map(e => [getComputedStyle(e).padding, Math.round(e.getBoundingClientRect().height)])")
    check('the filters and pills at their drawn sizes', size('main .dt-chip')[0] == 27 and pill == [['1px 9px', 18], ['0px 8px', 14]], [size('main .dt-chip'), pill])
    if PHONE:
        check('phone: 44px to press on a filter', pg.evaluate("(() => { const b = document.querySelector('main .dt-chip'), r = b.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2; return [-21.5, 21.5].every(d => document.elementFromPoint(x, y + d) === b); })()"))
    else:
        gap = [round(size(LIST + ' table')[1] - size('main .dt-chips')[2], 1), round(size('main .reports')[2] - size(LIST + ' table')[2], 1)]
        check('desktop: the room above and below the table, cells flush left', gap == [18, 34] and pg.evaluate("[...document.querySelectorAll('main .reportlist th, main .reportlist td')].every(e => getComputedStyle(e).paddingLeft === '0px')"), gap)
    check('no search and no table menu, as drawn', pg.locator('main input, main select, main .dt-colsbtn').count() == 0)
    # filters
    chip(pg, 'open').click(); pg.wait_for_timeout(250)
    check('Open shows the open ones', ids(pg) == ['r1'] and on(pg) == ['Open 1'] and rpcs(pg, 'admin_reports_page')[-1]['p_status'] == 'open', [ids(pg), on(pg)])
    check('the filter keeps the focus', focus(pg) == 'open', focus(pg)); shot(pg, 'open')
    chip(pg, 'done').click(); pg.wait_for_timeout(250); check('Done shows the done ones', ids(pg) == ['r2', 'r3'], ids(pg))
    if not PHONE:
        chip(pg, 'all').click(); pg.wait_for_timeout(250)
        pg.locator('main [data-sort=sent_at]').click(); pg.wait_for_timeout(250)
        check('Sent turns round', ids(pg) == ['r3', 'r2', 'r1'] and pg.locator('main th[aria-sort=ascending]').inner_text().lower() == 'sent ↑' and focus(pg) == 'sent_at', [ids(pg), focus(pg)])
        pg.locator('main [data-sort=about]').press('Enter'); pg.wait_for_timeout(250)
        check('another heading sorts by it', ids(pg) == ['r3', 'r1', 'r2'] and rpcs(pg, 'admin_reports_page')[-1]['p_sort'] == 'about', ids(pg))
    check('looking at the list opened nothing', rpcs(pg, 'admin_report_open') == [])
    go(pg, '#/admin/jobs'); go(pg, '#/admin/reports')
    check('coming back starts on All again', on(pg) == ['All 3'], on(pg))
    closes(pg, 'the list', pe, ctx)

    # 2. One report
    ctx, pg, pe = open_page(b, mock())
    opened(pg, 'r1'); text = words(pg, DLG)
    check('the report, as drawn', text.lower() == ('KM Kit Marlow DJ · Auckland What’s wrong Rude, threatening or unsafe “' + NOTE + '” From Ana Ruiz · today, 9:40am About Kit '
          'Reported twice · blocked by 3 people Neither of them is told when you mark it as done. Put Kit on hold Reply to Ana Mark as done').lower(), text)
    check('read out once it has loaded', pg.locator('main .sr-only[role=status]').count() == 1 and words(pg, 'main .sr-only[role=status]') == 'Report loaded.')
    check('nothing in place of what isn’t built', pg.locator(DLG + ' button').count() == 4 and pg.locator(DLG + ' a').count() == 0, pg.locator(DLG).inner_html())
    check('asked once', rpcs(pg, 'admin_report_open') == [{'p_id': 'r1'}])
    check('Close has the focus, and the box its name', focus(pg) == 'Close' and pg.get_by_role('dialog', name='Kit Marlow').count() == 1, focus(pg))
    check('New goes once it has been opened', 'New' not in row(pg, 'r1') and 'Open' in row(pg, 'r1'), row(pg, 'r1'))
    check('it fits the screen', pg.evaluate("(r => r.left >= 0 && r.right <= innerWidth && r.bottom <= innerHeight)(document.querySelector('dialog.reportdlg').getBoundingClientRect())") and nowide(pg)); shot(pg, '')
    check('opening it isn’t doing it', number(pg) == '1' and chips(pg)[0] == 'Open 1')
    check('nothing of it in the address or the browser', pg.evaluate('location.hash') == '#/admin/reports' and 'Kit' not in pg.evaluate('JSON.stringify([{...localStorage}, {...sessionStorage}])'))
    box = pg.evaluate("(r => [r.left, r.top, r.width])(document.querySelector('dialog.reportdlg').getBoundingClientRect())")
    check('where it’s drawn', box == ([16, 90, 358] if PHONE else [510, 70, 520]), box)
    pg.keyboard.press('Tab'); check('Tab goes to Put Kit on hold', focus(pg) == 'Put Kit on hold', focus(pg))
    pg.keyboard.press('Tab'); check('Tab goes to Reply', focus(pg) == 'Reply to Ana', focus(pg))
    pg.keyboard.press('Tab'); check('Tab goes to Mark as done', focus(pg) == 'Mark as done', focus(pg))
    over = pg.evaluate("[...document.querySelectorAll('#side a, .mbar button, main .dt-chip, main .reportname, main .dt-sort')].filter(e => { const r = e.getBoundingClientRect(), t = r.width && document.elementFromPoint(r.left + 4, r.top + r.height / 2); return t && (t === e || e.contains(t)); }).map(e => e.closest('#side') ? 'menu' : 'page')")
    check('the shading leaves only the menu clear', set(over) == (set() if PHONE else {'menu'}), over)
    seen = set()
    for _ in range(45):
        pg.keyboard.press('Tab')
        seen.add(pg.evaluate("(e => !e || e === document.body ? 'none' : e.closest('dialog') ? 'report' : e.closest('#side') ? 'menu' : 'behind')(document.activeElement)"))
    check('the keyboard never gets behind it', 'behind' not in seen and ('menu' in seen) == (not PHONE) and 'report' in seen, seen)
    pg.locator(DLG + ' .dlgx').focus()
    pg.keyboard.press('Escape'); pg.wait_for_timeout(150)
    check('Escape closes it, back on its row', pg.locator(DLG).count() == 0 and focus(pg) == 'r1', focus(pg))
    pg.keyboard.press('Enter'); pg.wait_for_selector(DLG + ' .reportfrom'); pg.locator(DLG + ' .dlgx').click(); pg.wait_for_timeout(150)
    check('Enter opens it, Close closes it, back on its row', pg.locator(DLG).count() == 0 and focus(pg) == 'r1', focus(pg))
    # done, from Open, where it leaves the list
    chip(pg, 'open').click(); pg.wait_for_timeout(250); opened(pg, 'r1'); reads = len(rpcs(pg, 'admin_reports_page'))
    pg.evaluate(FAKE); done(pg).evaluate('x => { x.click(); x.click(); }'); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(200)
    check('Mark as done: one call for a double press', rpcs(pg, 'admin_report_done') == [{'p_id': 'r1'}], rpcs(pg, 'admin_report_done'))
    check('Mark as done: plays one, with sound on', pg.evaluate(PLAYED) == 1, pg.evaluate(PLAYED))
    check('Mark as done: it leaves Open, and the counts follow', chips(pg) == ['Open 0', 'Done 3', 'All 3'] and words(pg, LIST) == 'No reports.', [chips(pg), words(pg, LIST)])
    check('Mark as done: the menu’s number goes', number(pg) == '', number(pg))
    check('Mark as done: the focus goes to the filter', focus(pg) == 'open', focus(pg))
    check('Mark as done: the list is read again, once', len(rpcs(pg, 'admin_reports_page')) == reads + 1)
    check('Mark as done: read out', words(pg, 'main .sr-only[role=status]') == 'Marked as done.', words(pg, 'main .sr-only[role=status]'))
    chip(pg, 'all').click(); pg.wait_for_timeout(250); check('it is Done under All', row(pg, 'r1').endswith('Done'), row(pg, 'r1'))
    # a done one
    opened(pg, 'r2'); text = words(pg, DLG)
    check('a done one: says Done, only the hold to press', text.endswith('Reported once · blocked by nobody Done Put Max on hold') and pg.locator(DLG + ' button').count() == 2, text); shot(pg, 'done')
    check('no note: no line for it, and an earlier day', pg.locator(DLG + ' .reportnote').count() == 0 and f'From Leo Park · {day}, 9:40am' in text, text)
    pg.keyboard.press('Escape'); opened(pg, 'r3'); text = words(pg, DLG)
    check('many reports, one block, no roles or city', 'Reported 4 times · blocked by 1 person' in text and pg.locator(DLG + ' .reportwho .hint').count() == 0, text); shot(pg, 'many')
    closes(pg, 'one report', pe, ctx)

    # 2b. The menu works beside an open report
    if not PHONE:
        ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1')
        pg.locator('#side a[href="#/admin/reports"]').click(); pg.wait_for_timeout(200)
        check('Reports in the menu closes the report', pg.locator('dialog, .reportscrim').count() == 0 and pg.locator('[inert]').count() == 0)
        opened(pg, 'r1'); pg.locator('#side a[href="#/admin/jobs"]').click(); pg.wait_for_timeout(500)
        check('another line leaves, and closes it', pg.evaluate('location.hash') == '#/admin/jobs' and pg.locator('dialog, .reportscrim, [inert]').count() == 0)
        closes(pg, 'the menu', pe, ctx)

    # 3. From All, the row stays; the number counts down
    ctx, pg, pe = open_page(b, mock([KIT, rep('r4', 'Ivy Stone', '', 'other', now - timedelta(hours=1)), MAX]))
    check('two open: the number', number(pg) == '2', number(pg))
    check('someone who has left, and Something else', 'a former member' in row(pg, 'r4') and 'Something else' in row(pg, 'r4'), row(pg, 'r4'))
    opened(pg, 'r1'); done(pg).click(); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(150)
    check('done from All: the row says so and has the focus', row(pg, 'r1').endswith('Done') and focus(pg) == 'r1' and number(pg) == '1', [row(pg, 'r1'), focus(pg), number(pg)])
    go(pg, '#/help'); check('the number stays on Help', number(pg) == '1', number(pg))
    closes(pg, 'from All', pe, ctx)
    # former members ('' from the database), and one marked done without being opened
    ctx, pg, pe = open_page(b, mock([rep('g1', 'Ivy Stone', '', 'other', now, from_first='', can_reply=False), rep('g2', '', 'Ana Ruiz', 'unsafe', now - timedelta(hours=1), about_first='', about_line=''),
                                     rep('g3', 'Dee Hart', 'Ray Cole', 'unwanted', now - timedelta(hours=2), done=True)]))
    check('a former member, in the list', 'a former member' in row(pg, 'g1') and row(pg, 'g2').startswith('a former member'), [row(pg, 'g1'), row(pg, 'g2')]); shot(pg, 'list-former')
    check('done without being opened isn’t New', row(pg, 'g3').endswith('Done') and 'New' in row(pg, 'g1'), row(pg, 'g3'))
    opened(pg, 'g1'); check('sent by a former member', 'From a former member · today' in words(pg, DLG), words(pg, DLG)); check('no reply to someone who has left, and why', reply(pg).count() == 0 and words(pg, DLG + ' .reportend') == 'They’ve left Familiar Strangers, so there’s nobody to reply to. Put Ivy on hold Mark as done', words(pg, DLG + ' .reportend')); shot(pg, 'former-from')
    line_above(pg, 'they have left'); pg.keyboard.press('Escape')
    opened(pg, 'g2'); text = words(pg, DLG)
    check('about a former member', 'a former member' in text and 'about a former member' in text.lower() and pg.get_by_role('dialog', name='a former member').count() == 1, text); shot(pg, 'former-about')
    closes(pg, 'former members', pe, ctx)

    # 4. None
    ctx, pg, pe = open_page(b, mock([]))
    check('none', words(pg, LIST) == 'No reports.' and chips(pg) == ['Open 0', 'Done 0', 'All 0'] and number(pg) == '', [words(pg, LIST), chips(pg)]); shot(pg, 'none')
    closes(pg, 'none', pe, ctx)

    # 5. More than a page
    ctx, pg, pe = open_page(b, mock([rep('n%02d' % i, 'Person %02d' % i, 'Ana Ruiz', 'other', now - timedelta(days=1, minutes=i)) for i in range(60)]))
    more = pg.locator(LIST + ' .dt-more')
    check('fifty at a time', len(ids(pg)) == 50 and words(pg, LIST + ' .dt-more') == '50 of 60 Show more', words(pg, LIST + ' .dt-more')); more.scroll_into_view_if_needed(); shot(pg, 'more')
    pg.evaluate("window.__rpcError = { admin_reports_page: { code: 'XX000', message: 'no', status: 400 } }"); more.locator('button').click(); pg.wait_for_timeout(300)
    check('more that didn’t load says so, and keeps the list', 'Couldn’t load the reports.' in more.inner_text() and len(ids(pg)) == 50, more.inner_text()); shot(pg, 'more-failed')
    pg.evaluate('window.__rpcError = null'); more.locator('button').click(); pg.wait_for_timeout(400)
    check('the rest, after them', len(set(ids(pg))) == 60 and more.count() == 0 and focus(pg) == 'n50', [len(ids(pg)), focus(pg)])
    closes(pg, 'more', pe, ctx)

    # 6. The list: slow, then stalled, failed, refused
    ctx, pg, pe = open_page(b, mock(), init='window.__hold = { admin_reports_page: true };', wait=LIST + ' [role=status]')
    check('slow: Loading, and never No reports', words(pg, LIST) == 'Loading…' and chips(pg) == ['Open', 'Done', 'All'], [words(pg, LIST), chips(pg)]); shot(pg, 'loading')
    chip(pg, 'done').click(); pg.wait_for_timeout(100); pg.evaluate("window.__release('admin_reports_page')"); pg.wait_for_timeout(300)
    check('slow: the filter pressed last wins', ids(pg) == ['r2', 'r3'] and on(pg) == ['Done 2'], [ids(pg), on(pg)])
    closes(pg, 'slow', pe, ctx)
    ctx, pg, pe = open_page(b, mock(), init=FAST + 'window.__rpcHang = { admin_reports_page: true, admin_reports_open_count: true };')
    check('stalled: it gives up, says so, with Try again', 'Couldn’t load the reports. It’s probably your connection.' in words(pg, LIST) and 'No reports' not in words(pg, 'main'), words(pg, LIST)); shot(pg, 'failed')
    pg.wait_for_timeout(800); check('a number that couldn’t be read isn’t there', number(pg) == '', number(pg))
    pg.evaluate('window.__rpcHang = null'); pg.locator(LIST + ' button').click(); pg.wait_for_selector(LIST + ' [data-id]'); pg.wait_for_timeout(150)
    check('Try again loads it, and the number with it', len(ids(pg)) == 3 and number(pg) == '1' and focus(pg) == 'all', [ids(pg), number(pg), focus(pg)])
    closes(pg, 'stalled', pe, ctx)
    ctx, pg, pe = open_page(b, mock(), init=FAST + "window.__rpcFailIf = f => f === 'admin_reports_open_count';")
    check('only the number failed: the list still gives it', number(pg) == '1' and len(ids(pg)) == 3, number(pg)); closes(pg, 'number failed', pe, ctx)
    ctx, pg, pe = open_page(b, mock(), init="window.__rpcError = { admin_reports_page: { code: 'P0001', message: 'admins only', status: 400 }, admin_reports_open_count: { code: '42501', message: 'no', status: 403 } };")
    check('refused: says so, asked once, nothing to press', words(pg, LIST) == 'Only admins can see this.' and len(rpcs(pg, 'admin_reports_page')) == 1 and number(pg) == '', words(pg, LIST)); shot(pg, 'refused')
    closes(pg, 'refused', pe, ctx)

    # 7. Opening one: slow, failed, refused, gone
    ctx, pg, pe = open_page(b, mock(), init=FAST)
    pg.evaluate('window.__hold = { admin_report_open: true }'); name(pg, 'r1').click(); pg.wait_for_selector(DLG)
    check('slow to open: the name, and Loading', 'Kit Marlow' in words(pg, DLG) and 'Loading…' in words(pg, DLG) and done(pg).count() == 0, words(pg, DLG)); shot(pg, 'opening')
    pg.wait_for_timeout(700)
    check('it gives up, says so, and wasn’t asked again', 'Couldn’t load this report. It’s probably your connection.' in words(pg, DLG) and len(rpcs(pg, 'admin_report_open')) == 1, words(pg, DLG)); shot(pg, 'openfailed')
    check('one that wasn’t opened is still New', 'New' in row(pg, 'r1'))
    pg.evaluate('window.__hold = null'); pg.locator(DLG + ' button', has_text='Try again').click(); pg.wait_for_selector(DLG + ' .reportfrom')
    check('Try again opens it, the focus still in the box', focus(pg) == 'Close' and done(pg).count() == 1, focus(pg)); pg.keyboard.press('Escape')
    pg.evaluate("window.__rpcError = { admin_report_open: { code: 'P0001', message: 'admins only', status: 400 } }"); name(pg, 'r1').click(); pg.wait_for_selector(DLG + ' [role=alert]')
    check('refused: says so', 'Only admins can see this.' in words(pg, DLG) and pg.locator(DLG + ' button').count() == 1, words(pg, DLG)); pg.keyboard.press('Escape')
    pg.evaluate("window.__rpcError = null; window.__MOCK.reports = window.__MOCK.reports.filter(r => r.id !== 'r1')"); name(pg, 'r1').click(); pg.wait_for_selector(DLG + ' [role=alert]')
    check('gone: says so', 'That report’s gone.' in words(pg, DLG), words(pg, DLG)); shot(pg, 'gone'); pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('gone: the list is read again', ids(pg) == ['r2', 'r3'] and number(pg) == '' and focus(pg) == 'all', [ids(pg), number(pg), focus(pg)])
    closes(pg, 'opening', pe, ctx)

    # 8. Mark as done: slow, failed, refused, closed meanwhile; done somewhere else already
    ctx, pg, pe = open_page(b, mock(), init=FAST)
    opened(pg, 'r1'); pg.evaluate("window.__rpcFailIf = f => f === 'admin_report_done'"); done(pg).click(); pg.wait_for_selector(DLG + ' .reportend [role=alert]:visible')
    said = 'Couldn’t mark the report about Kit Marlow as done. Check your connection and try again.'
    check('failed: says so beside the button', words(pg, DLG + ' .reportend') == said + ' Put Kit on hold Reply to Ana Mark as done', words(pg, DLG + ' .reportend')); check('failed: in red', colour(pg, DLG + ' .reportend .warn') == RED); shot(pg, 'donefailed')
    check('failed: never as done', 'Open' in row(pg, 'r1') and chips(pg)[0] == 'Open 1' and number(pg) == '1' and focus(pg) == 'Mark as done', [row(pg, 'r1'), focus(pg)])
    pg.evaluate("window.__rpcFailIf = null; window.__rpcError = { admin_report_done: { code: 'P0001', message: 'admins only', status: 400 } }"); done(pg).click(); pg.wait_for_timeout(200)
    check('refused: says so', 'Only admins can see this.' in words(pg, DLG + ' .reportend') and number(pg) == '1')
    pg.evaluate("window.__rpcError = null; window.__rpcHang = { admin_report_done: true }"); done(pg).click(); pg.wait_for_timeout(100)
    check('slow: busy, the old words gone', done(pg).get_attribute('aria-busy') == 'true' and not pg.locator(DLG + ' .reportend [role=alert]').is_visible())
    pg.keyboard.press('Escape'); pg.wait_for_selector('.flash')
    check('closed while it ran, and it failed: still said', words(pg, '.flash') == said and 'Open' in row(pg, 'r1'), words(pg, '.flash'))
    pg.evaluate('window.__rpcHang = { admin_report_done: 1 }'); opened(pg, 'r1'); done(pg).click(); pg.wait_for_selector(DLG, state='detached')
    check('a try with no answer is made again', row(pg, 'r1').endswith('Done') and number(pg) == '', row(pg, 'r1'))
    closes(pg, 'marking', pe, ctx)
    ctx, pg, pe = open_page(b, mock())
    pg.evaluate("window.__MOCK.reports.find(r => r.id === 'r1').done = true"); opened(pg, 'r1')
    check('done on another device: opening it says so everywhere', done(pg).count() == 0 and row(pg, 'r1').endswith('Done') and number(pg) == '' and chips(pg)[0] == 'Open 0', [row(pg, 'r1'), number(pg)])
    closes(pg, 'elsewhere', pe, ctx)

    # 8b. Answers that come late, or not at all: the list, its numbers and the menu are always one answer from the database
    n60 = [rep('n%02d' % i, 'Person %02d' % i, 'Ana Ruiz', 'other', now - timedelta(days=1, minutes=i), opened=True) for i in range(60)]
    more = lambda pg: pg.locator(LIST + ' .dt-more button')
    state = lambda pg: [chips(pg), number(pg)]
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); pg.evaluate('window.__hold = { admin_report_done: true }'); done(pg).click(); pg.wait_for_timeout(100); pg.keyboard.press('Escape')
    chip(pg, 'done').click(); pg.wait_for_timeout(250); pg.evaluate("window.__release('admin_report_done')"); pg.wait_for_timeout(400)
    check('late a: saved after another filter was pressed', state(pg) == [['Open 0', 'Done 3', 'All 3'], ''] and ids(pg) == ['r1', 'r2', 'r3'] and focus(pg) == 'done', [state(pg), ids(pg), focus(pg)]); closes(pg, 'late a', pe, ctx)
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); pg.evaluate('window.__rpcHang = { admin_report_done: 1 }'); done(pg).click(); pg.wait_for_timeout(50); pg.keyboard.press('Escape')
    chip(pg, 'done').click(); pg.wait_for_timeout(100); chip(pg, 'all').click(); pg.wait_for_timeout(1100)
    check('late b: saved by the second try, after the list was read', state(pg) == [['Open 0', 'Done 3', 'All 3'], ''] and row(pg, 'r1').endswith('Done'), [state(pg), row(pg, 'r1')]); closes(pg, 'late b', pe, ctx)
    ctx, pg, pe = open_page(b, mock(n60)); pg.evaluate('window.__hold = { admin_reports_page: true }'); more(pg).click(); pg.wait_for_timeout(50)
    opened(pg, 'n00'); done(pg).click(); pg.wait_for_selector(DLG, state='detached'); pg.evaluate("window.__hold = null; window.__release('admin_reports_page')"); pg.wait_for_timeout(400)
    check('late c: Show more on its way as one is marked done', state(pg) == [['Open 59', 'Done 1', 'All 60'], '59'] and row(pg, 'n00').endswith('Done') and len(ids(pg)) == 60, [state(pg), len(ids(pg))]); closes(pg, 'late c', pe, ctx)
    ctx, pg, pe = open_page(b, mock(n60), init=FAST); pg.evaluate('window.__rpcHang = { admin_reports_page: true }'); more(pg).click(); pg.wait_for_timeout(50)
    opened(pg, 'n00'); pg.keyboard.press('Escape'); pg.wait_for_timeout(1700)
    check('late d: Show more failed after one was opened: says so', pg.locator('.dt-more').count() and 'Couldn’t load the reports.' in words(pg, '.dt-more') and more(pg).get_attribute('aria-busy') is None and len(ids(pg)) == 50, words(pg, LIST)[-160:]); closes(pg, 'late d', pe, ctx)
    if not PHONE:
        ctx, pg, pe = open_page(b, mock(n60)); pg.locator('main [data-sort=status]').click(); pg.wait_for_timeout(200); pg.locator('main [data-sort=status]').click(); pg.wait_for_timeout(200)
        opened(pg, 'n00'); done(pg).click(); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(250); more(pg).click(); pg.wait_for_timeout(400)
        check('late e: every report shows after Show more', len(set(ids(pg))) == 60 and more(pg).count() == 0, [len(ids(pg)), words(pg, LIST)[-40:]]); closes(pg, 'late e', pe, ctx)
        # the same with one that was New: opening it moves it too
        ctx, pg, pe = open_page(b, mock([dict(x, opened=False) for x in n60])); pg.locator('main [data-sort=status]').click(); pg.wait_for_timeout(200); pg.locator('main [data-sort=status]').click(); pg.wait_for_timeout(200)
        opened(pg, 'n00'); pg.keyboard.press('Escape'); pg.wait_for_timeout(150); more(pg).click(); pg.wait_for_timeout(400)
        check('late e: and after one was opened', len(set(ids(pg))) == 60, len(ids(pg))); closes(pg, 'late e2', pe, ctx)
    # one sent while the list was up: Show more has it too
    ctx, pg, pe = open_page(b, mock(n60)); pg.evaluate("window.__MOCK.reports.push({ ...window.__MOCK.reports[0], id: 'zz', about: 'Zed', sent_at: new Date().toISOString() })"); more(pg).click(); pg.wait_for_timeout(400)
    check('one sent meanwhile is there after Show more', len(ids(pg)) == 61 and ids(pg)[0] == 'zz' and more(pg).count() == 0, len(ids(pg))); closes(pg, 'sent meanwhile', pe, ctx)
    # a save that lands on another pop-up, or another drawing of the page, than the one that asked. The stub saves as it is
    # asked, so a slow save is put back until its answer is let go
    saved = lambda pg, v: pg.evaluate("v => { window.__MOCK.reports.find(r => r.id === 'r1').done = v; }", v)
    reads = lambda pg: len(rpcs(pg, 'admin_reports_page'))
    shows_done = lambda pg: pg.locator(DLG).count() == 1 and done(pg).count() == 0 and words(pg, DLG).endswith('Done Put Kit on hold') and focus(pg) == 'Close'
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); pg.evaluate('window.__rpcHang = { admin_report_done: 1 }'); done(pg).click(); pg.wait_for_timeout(50); pg.keyboard.press('Escape'); pg.wait_for_timeout(50)
    opened(pg, 'r1'); done(pg).focus(); pg.wait_for_timeout(1000)
    check('late f: closed, opened again, saved by the second try: the pop-up says Done', shows_done(pg) and row(pg, 'r1').endswith('Done') and number(pg) == '', words(pg, DLG)[-40:]); shot(pg, 'saved-late')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100); check('late f: and closes as any other', pg.locator(DLG).count() == 0 and focus(pg) == 'r1', focus(pg)); closes(pg, 'late f', pe, ctx)
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); pg.evaluate('window.__hold = { admin_report_done: true }'); done(pg).click(); pg.wait_for_timeout(50); saved(pg, False); pg.keyboard.press('Escape')
    pg.wait_for_timeout(50); opened(pg, 'r1'); saved(pg, True); r0 = reads(pg); pg.evaluate("window.__release('admin_report_done')"); pg.wait_for_timeout(300)
    check('late g: the same with a slow save, the list read once', shows_done(pg) and state(pg) == [['Open 0', 'Done 3', 'All 3'], ''] and reads(pg) == r0 + 1, [words(pg, DLG)[-40:], state(pg), reads(pg) - r0]); closes(pg, 'late g', pe, ctx)
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); pg.evaluate('window.__hold = { admin_report_done: true }'); done(pg).click(); pg.wait_for_timeout(50); saved(pg, False)
    go(pg, '#/admin/jobs'); go(pg, '#/admin/reports'); opened(pg, 'r1'); saved(pg, True); pg.evaluate("window.__release('admin_report_done')"); pg.wait_for_timeout(400)
    check('late h: left and came back: the page and its pop-up have it', state(pg) == [['Open 0', 'Done 3', 'All 3'], ''] and row(pg, 'r1').endswith('Done') and shows_done(pg), [state(pg), row(pg, 'r1'), words(pg, DLG)[-40:]]); closes(pg, 'late h', pe, ctx)
    ctx, pg, pe = open_page(b, mock()); pg.evaluate('window.__hold = { admin_report_open: true }'); name(pg, 'r1').click(); pg.wait_for_timeout(50); pg.evaluate("window.__MOCK.reports.find(r => r.id === 'r1').opened = false")
    go(pg, '#/admin/jobs'); go(pg, '#/admin/reports'); pg.evaluate("window.__release('admin_report_open')"); pg.wait_for_timeout(300)
    check('late i: opened, left and came back: not New', 'New' not in row(pg, 'r1'), row(pg, 'r1')); closes(pg, 'late i', pe, ctx)
    for new in (False, True):
        ctx, pg, pe = open_page(b, mock([dict(x, opened=not new) for x in n60])); r0 = reads(pg); pg.evaluate('window.__hold = { admin_reports_page: true }'); more(pg).click(); pg.wait_for_timeout(50)
        opened(pg, 'n00'); pg.evaluate("window.__hold = null; window.__release('admin_reports_page')"); pg.wait_for_timeout(300)
        check('Show more on its way as one is opened: ' + ('New, read again' if new else 'not New, not read again'), reads(pg) - r0 == (2 if new else 1) and len(ids(pg)) == 60 and 'New' not in row(pg, 'n00'), [reads(pg) - r0, len(ids(pg))]); closes(pg, 'more and open', pe, ctx)
    # marked done, and the list can't be read again: no old number, no old list
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); pg.evaluate('window.__rpcHang = { admin_reports_page: true }'); done(pg).click(); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(100)
    check('while it’s read again: the row is Done, and no number', row(pg, 'r1').endswith('Done') and state(pg) == [['Open', 'Done', 'All'], ''] and focus(pg) == 'r1', [row(pg, 'r1'), state(pg)])
    pg.wait_for_selector(LIST + ' [role=alert]')
    check('it couldn’t be: says so, nothing old left, the focus on the filter', ids(pg) == [] and state(pg) == [['Open', 'Done', 'All'], ''] and focus(pg) == 'all', [ids(pg), state(pg), focus(pg)]); shot(pg, 'reread-failed')
    pg.evaluate('window.__rpcHang = null'); pg.locator(LIST + ' button').click(); pg.wait_for_selector(LIST + ' [data-id]'); check('Try again: the list and the numbers', state(pg) == [['Open 0', 'Done 3', 'All 3'], ''], state(pg)); closes(pg, 'not read again', pe, ctx)
    # more than the database gives at once
    ctx, pg, pe = open_page(b, mock([dict(n60[0], id='m%03d' % i, sent_at=iso(now - timedelta(minutes=i))) for i in range(260)]))
    for _ in range(5):
        more(pg).click(); pg.wait_for_timeout(400)
    check('more than 200', len(ids(pg)) == 260 and more(pg).count() == 0, len(ids(pg))); opened(pg, 'm255'); at = pg.evaluate('scrollY'); done(pg).click(); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(500)
    check('marked done far down: the same rows, the same place', len(ids(pg)) == 260 and focus(pg) == 'm255' and abs(pg.evaluate('scrollY') - at) < 60 and row(pg, 'm255').endswith('Done'), [len(ids(pg)), focus(pg), at, pg.evaluate('scrollY')]); closes(pg, 'over 200', pe, ctx)

    # 8c. The reply to whoever sent it
    THANKS = 'Thanks for telling us. We’ve looked into it.'
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); write(pg, ''); text = words(pg, ASK)
    check('reply: as drawn, less the inbox', text.lower() == ('Reply to Ana It stays in Reports. Other admins don’t see it. Message Sent to Ana by email, from “Familiar Strangers”. '
          'Don’t say what you’ve done about Kit’s account. Cancel Send').lower(), text)
    check('reply: named, the field has the focus and its line', pg.get_by_role('dialog', name='Reply to Ana').count() == 1 and pg.evaluate("document.activeElement.id + document.activeElement.getAttribute('aria-describedby')") == 'reply-messagereply-hint')
    box = pg.evaluate("(r => [r.left, r.top, r.width])(document.querySelector('dialog.holdask').getBoundingClientRect())")
    check('reply: where it’s drawn', box == ([16, 90, 358] if PHONE else [510, 90, 520]), box)
    check('reply: Send is faint until there’s a message', send(pg).get_attribute('aria-disabled') == 'true' and pg.evaluate("getComputedStyle(document.querySelector('dialog.holdask .btn[aria-disabled=true]')).opacity") == '0.45')
    send(pg).evaluate('x => x.click()'); pg.fill('#reply-message', '  \n '); send(pg).evaluate('x => x.click()'); check('reply: nothing to send, nothing sent', sent(pg) == []); shot(pg, 'reply-empty')
    seen = set()
    for _ in range(45):
        pg.keyboard.press('Tab'); seen.add(pg.evaluate("(e => !e || e === document.body ? 'none' : e.closest('.holdask') ? 'reply' : e.closest('dialog') ? 'report' : e.closest('#side') ? 'menu' : 'behind')(document.activeElement)"))
    check('reply: the keyboard stays off what’s behind', 'reply' in seen and not seen & {'report', 'behind'}, seen)
    pg.locator('#reply-message').focus(); pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    check('reply: Escape closes it only, back on its button', pg.locator(ASK).count() == 0 and pg.locator(DLG).count() == 1 and focus(pg) == 'Reply to Ana', focus(pg))
    write(pg, THANKS); shot(pg, 'reply'); check('reply: ready to send', send(pg).get_attribute('aria-disabled') == 'false' and nowide(pg))
    pg.evaluate('window.__hold = { admin_report_reply: true }'); send(pg).evaluate('x => { x.click(); x.click(); }'); pg.wait_for_timeout(100)
    pg.keyboard.press('Escape'); pg.locator(ASK + ' .ghost').evaluate('x => x.click()'); pg.wait_for_timeout(100)
    check('sending: it says so, and both buttons are pale', send(pg).inner_text() == 'Sending…' and pg.locator(ASK + ' .reportend .btn').evaluate_all("l => l.map(e => e.getAttribute('aria-disabled') + getComputedStyle(e).opacity)") == ['true0.45', 'true0.45'])
    check('sending: busy, once, and nothing closes it', send(pg).get_attribute('aria-busy') == 'true' and sent(pg) == [['r1', THANKS]] and pg.locator(ASK).count() == 1 and pg.evaluate("document.getElementById('reply-message').readOnly"), sent(pg)); shot(pg, 'reply-sending')
    pg.evaluate("window.__hold = null; window.__release('admin_report_reply')"); pg.wait_for_selector(ASK, state='detached'); pg.wait_for_timeout(100)
    check('kept: it’s on the report, with the focus, and on its way', words(pg, DLG + ' .reportreply').startswith('“' + THANKS + '” On its way to Ana · today, ') and 'blocked by 3 people YOUR REPLY “' in words(pg, DLG) and THANKS in focus(pg) and 'Sent to' not in words(pg, DLG) and kept(pg) == [THANKS] and asked == [], [words(pg, DLG), focus(pg), asked]); shot(pg, 'replied')
    check('kept: still open, and it can be replied to again', done(pg).count() == 1 and reply(pg).count() == 1 and 'Open' in row(pg, 'r1'))
    write(pg, THANKS); send(pg).click(); pg.wait_for_selector(ASK, state='detached')
    check('the same words written again are another reply', sends(pg) == 2 and kept(pg) == [THANKS, THANKS] and pg.locator(DLG + ' .reportreply').count() == 2, kept(pg))
    pg.keyboard.press('Escape'); pg.evaluate("window.__MOCK.reports[0].replies[0].email = 'sent'"); opened(pg, 'r1')
    check('opened again: what was sent, and when', pg.locator(DLG + ' .reportreply').count() == 2 and words(pg, DLG + ' .reportreply').startswith('“' + THANKS + '” Sent to Ana · today, ') and words(pg, DLG).count('Sent to') == 1 and words(pg, DLG).count('YOUR REPLIES') == 1 and 'YOUR REPLY' not in words(pg, DLG), words(pg, DLG)); shot(pg, 'replied-before')
    pg.keyboard.press('Escape'); pg.evaluate("window.__MOCK.reports[0].replies = [{ id: 'x', message: 'Hello', sent_at: new Date().toISOString(), email: 'not_sent' }]"); opened(pg, 'r1')
    check('one that didn’t arrive: said in red, the words stay, and it can be tried again', '“Hello” We couldn’t email Ana · today, ' in words(pg, DLG) and 'Sent to' not in words(pg, DLG) and colour(pg, DLG + ' .reportreply .warn') == RED and reply(pg).count() == 1, words(pg, DLG)); shot(pg, 'replied-not-sent')
    for state in ('waiting', 'null', "'what'"):   # and nothing that isn't 'sent' is
        pg.keyboard.press('Escape'); pg.evaluate("s => Object.assign(window.__MOCK.reports[0], { replies: [{ id: 'x', message: 'Hello', sent_at: new Date().toISOString(), email: s }] })", None if state == 'null' else state); opened(pg, 'r1')
        check('not said to be sent: ' + state, 'Hello' in words(pg, DLG) and 'Sent to' not in words(pg, DLG), words(pg, DLG))
    pg.keyboard.press('Escape'); pg.evaluate("Object.assign(window.__MOCK.reports[0], { can_reply: false, from: '', from_first: '', replies: [] })"); opened(pg, 'r1')
    check('Ana has deleted her account: the report stays, the reply and its button are gone', 'YOUR REPL' not in words(pg, DLG) and 'They’ve left Familiar Strangers' in words(pg, DLG) and done(pg).count() == 1 and reply(pg).count() == 0 and pg.locator(DLG + ' .reportreply').count() == 0 and 'Hello' not in words(pg, DLG), words(pg, DLG))
    shot(pg, 'reply-left')
    pg.keyboard.press('Escape'); pg.evaluate("Object.assign(window.__MOCK.reports[0], { can_reply: false, from: 'Ana Ruiz', from_first: 'Ana', replies: [{ id: 'x', message: 'Hello', sent_at: new Date().toISOString(), email: 'not_sent' }] })"); opened(pg, 'r1')
    check('Ana’s address doesn’t work: why, over the buttons', reply(pg).count() == 0 and words(pg, DLG + ' .reportend') == 'Ana’s email doesn’t work, so you can’t reply. Put Kit on hold Mark as done', words(pg, DLG + ' .reportend')); line_above(pg, 'no address'); shot(pg, 'reply-no-address')
    pg.keyboard.press('Escape'); pg.evaluate("window.__MOCK.reports[0].done = true"); opened(pg, 'r1')
    check('a report that’s done says nothing of it', pg.locator(DLG + ' .noreply').count() == 0 and 'can’t reply' not in words(pg, DLG) and 'YOUR REPLY' in words(pg, DLG), words(pg, DLG))
    closes(pg, 'reply', pe, ctx)
    # no answer, refused, gone, no address
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); write(pg, THANKS); pg.evaluate('window.__rpcHang = { admin_report_reply: true }'); send(pg).click(); pg.wait_for_selector(ASK + ' [role=alert]:visible')
    check('no answer: says so, and what was typed stays', 'We don’t know if that worked.' in words(pg, ASK) and pg.input_value('#reply-message') == THANKS and focus(pg) == 'Send' and sends(pg) == 1 and colour(pg, ASK + ' .warn') == RED and send(pg).get_attribute('aria-disabled') == 'false', words(pg, ASK)); shot(pg, 'reply-unsure')
    LOOK = 'We don’t know if that worked. Close this and look for your reply before you send it again.'
    pg.locator('#reply-message').press('End'); pg.keyboard.type('!'); check('no answer, then other words, which would be a second email: it says to look first', LOOK in words(pg, ASK) and 'Try once more' not in words(pg, ASK), words(pg, ASK)); shot(pg, 'reply-look')
    pg.keyboard.press('Backspace'); check('the same words again: it can be tried once more', 'Try once more.' in words(pg, ASK) and LOOK not in words(pg, ASK), words(pg, ASK)); n = len(rpcs(pg, 'admin_report_open'))
    let_go(pg); pg.wait_for_selector(DLG + ' .replyto'); check('closed after no answer: the report is read again, once', len(rpcs(pg, 'admin_report_open')) == n + 1, rpcs(pg, 'admin_report_open')); write(pg, THANKS); pg.evaluate('window.__rpcHang = null'); send(pg).click(); pg.wait_for_selector(ASK, state='detached')
    check('no answer, then sent again: one reply', sends(pg) == 1 and kept(pg) == [THANKS], [sends(pg), kept(pg)])
    # Try once more: every try landed, no answer came back until the last. One id, one reply, so one email (hold_emails_checks.sql, 3)
    pg.evaluate("window.__MOCK.reports[0].replies = []; window.__rpcs.length = 0; window.__hold = { admin_report_reply: true }"); write(pg, 'Only once')
    for _ in range(2): send(pg).click(); pg.wait_for_selector(ASK + ' [role=alert]:visible', timeout=60000)
    pg.evaluate("window.__hold = null; window.__release('admin_report_reply')"); send(pg).click(); pg.wait_for_selector(ASK, state='detached')
    check('Try once more, twice, when the first had landed: one id, one reply', sends(pg) == 1 and len(sent(pg)) > 2 and kept(pg) == ['Only once'] and words(pg, DLG).count('“Only once”') == 1, [sends(pg), len(sent(pg)), kept(pg)])
    for what, err, say in (('refused', "code: 'P0001', message: 'admins only'", 'Only admins can see this.'), ('the address stopped working', "code: '22023', message: 'no address'", 'We couldn’t email Ana. Your reply hasn’t gone.'), ('it broke', "code: 'XX000', message: 'no'", 'That didn’t work.')):
        write(pg, 'Hello'); pg.evaluate("window.__rpcError = { admin_report_reply: { " + err + ", status: 400 } }"); send(pg).click(); pg.wait_for_selector(ASK + ' [role=alert]:visible')
        check(what + ': says so, and keeps it', say in words(pg, ASK) and pg.input_value('#reply-message') == 'Hello' and colour(pg, ASK + ' .warn') == RED, words(pg, ASK)); shot(pg, 'reply-' + what.replace(' ', '-')); pg.evaluate('window.__rpcError = null'); let_go(pg)
    write(pg, 'Hello'); pg.evaluate("window.__MOCK.reports = window.__MOCK.reports.filter(r => r.id !== 'r1')"); send(pg).click(); pg.wait_for_selector(ASK + ' [role=alert]:visible'); pg.wait_for_timeout(200)
    check('gone meanwhile: says so, and the list is read again', 'That report’s gone.' in words(pg, ASK) and ids(pg) == ['r2', 'r3'], [words(pg, ASK), ids(pg)]); shot(pg, 'reply-gone')
    closes(pg, 'reply refused', pe, ctx)
    # late answers
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); pg.evaluate('window.__hold = { admin_report_done: true }'); done(pg).click(); write(pg, 'Hello'); pg.evaluate("window.__release('admin_report_done')"); pg.wait_for_timeout(300)
    check('marked done while it was being written: it stays, and can be sent', pg.locator(ASK).count() == 1 and pg.input_value('#reply-message') == 'Hello' and row(pg, 'r1').endswith('Done'), words(pg, 'main'))
    send(pg).click(); pg.wait_for_selector(ASK, state='detached'); check('and then it’s on the done report', '“Hello” On its way to Ana · today' in words(pg, DLG) and reply(pg).count() == 0 and done(pg).count() == 0, words(pg, DLG)); closes(pg, 'reply on done', pe, ctx)
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); write(pg, 'Hello'); pg.evaluate('window.__hold = { admin_report_reply: true }'); send(pg).click(); pg.wait_for_timeout(100)
    go(pg, '#/admin/jobs'); go(pg, '#/admin/reports'); opened(pg, 'r2'); pg.evaluate("window.__hold = null; window.__release('admin_report_reply')"); pg.wait_for_timeout(300)
    check('late: another report is open: nothing said on that one', 'Sent to' not in words(pg, DLG) and 'Hello' not in words(pg, DLG), words(pg, DLG)); closes(pg, 'reply late 1', pe, ctx)
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); write(pg, 'Hello'); pg.evaluate('window.__hold = { admin_report_reply: true }'); send(pg).click(); pg.wait_for_timeout(100)
    go(pg, '#/admin/jobs'); go(pg, '#/admin/reports'); opened(pg, 'r1'); pg.evaluate("window.__hold = null; window.__release('admin_report_reply')"); pg.wait_for_timeout(300)
    check('late: the same report opened again: there once', words(pg, DLG).count('“Hello”') == 1, words(pg, DLG)); closes(pg, 'reply late 2', pe, ctx)
    # typed words are never lost without asking, in either box over a report
    def write_hold(pg, text):   # press Put on hold, and type
        pg.locator(DLG + ' .puthold').click(); pg.wait_for_selector(ASK); pg.wait_for_timeout(550)
        if text: pg.fill('#hold-message', text)
    held_words = lambda pg: pg.evaluate("Object.values(window.__MOCK.holds || {}).map(x => x.message)")
    for BOX, begin, FIELD, CALL, told_ in (('reply', write, 'reply-message', 'admin_report_reply', kept), ('hold', write_hold, 'hold-message', 'admin_hold_put', held_words)):
        LEAVE = 'You have changes you haven\'t saved. Leave without saving?'
        stays = lambda pg: pg.locator(ASK).count() == 1 and pg.input_value('#' + FIELD) == 'Half a message'
        for what, act in (('Escape', lambda: pg.keyboard.press('Escape')), ('Cancel', lambda: pg.locator(ASK + ' .ghost').click()), ('another page', lambda: go(pg, '#/admin/jobs')), ('Back', lambda: pg.evaluate('history.back()')),
                          *([] if PHONE else [('a line in the menu', lambda: pg.locator('#side a[href="#/admin/jobs"]').click())])):
            ctx, pg, pe = open_page(b, mock(), '#/admin/jobs', wait=None); go(pg, '#/admin/reports'); pg.wait_for_selector(LIST + ' [data-id]'); opened(pg, 'r1'); begin(pg, 'Half a message'); say = False
            box = what in ('Escape', 'Cancel'); own = pg.locator('.appdialog')   # these two ask with the app's own pop-up, the others with the page's question
            act(); pg.wait_for_timeout(300)
            if box:
                check(BOX + ', ' + what + ': asks', own.count() == 1 and 'throw away this draft? you can’t get it back.' in words(pg, '.appdialog').lower() and own.locator('.btn').all_inner_texts() == ['Keep writing', 'Throw away this draft'] and focus(pg) == 'Keep writing' and stays(pg), words(pg, 'body')[-200:])
                if what == 'Escape': shot(pg, BOX + '-throw-away')
                over_, under = pg.locator('.appdialog').bounding_box(), pg.locator(ASK).bounding_box()   # over the box it's about; on a computer, inside its edges
                mid = lambda r: r['x'] + r['width'] / 2
                check(BOX + ', ' + what + ': it’s over the pop-up it’s about', abs(mid(over_) - mid(under)) <= 1 and under['y'] < over_['y'] < under['y'] + under['height'] and (PHONE or (over_['x'] > under['x'] and over_['y'] + over_['height'] <= under['y'] + under['height'])), [over_, under])
                pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
            check(BOX + ', ' + what + ': No keeps every word', asked == ([] if box else [LEAVE]) and own.count() == 0 and stays(pg) and pg.evaluate('location.hash') == '#/admin/reports' and (not box or pg.evaluate("document.activeElement.id") == FIELD), [asked, words(pg, 'main')[:80]])
            say = True; act(); pg.wait_for_timeout(300)
            if box: own.locator('.btn.danger').click()
            pg.wait_for_timeout(300); n = len(asked); check(BOX + ', ' + what + ': Yes leaves', n == (0 if box else 2) and pg.locator(ASK).count() == 0 and own.count() == 0, asked)
            if box: begin(pg, ''); check(BOX + ', ' + what + ': and the words are let go', pg.input_value('#' + FIELD) == ''); act(); pg.wait_for_timeout(200); check(BOX + ', ' + what + ': nothing typed, nothing asked', own.count() == 0 and pg.locator(ASK).count() == 0)
            go(pg, '#/help'); check(BOX + ', ' + what + ': nothing asked after', len(asked) == n, asked); closes(pg, BOX + ', ' + what, pe, ctx)
        ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); begin(pg, 'Half a message')
        pg.locator(DLG + ':not(.holdask) .dlgx').evaluate("e => { const r = e.getBoundingClientRect(), t = document.elementFromPoint(r.left + 9, r.top + 9); if (t) t.click(); }"); check(BOX + ', the report’s own Close is out of reach', stays(pg) and asked == [])
        check(BOX + ', a reload asks', pg.evaluate("(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()"))
        pg.evaluate('window.__rpcSlow = { ' + CALL + ': 900 }'); send(pg).click(); pg.wait_for_timeout(150); check(BOX + ', a reload while it’s being sent asks too', pg.evaluate("(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()"))
        pg.wait_for_selector(ASK, state='detached'); check(BOX + ', sent: a reload asks nothing', not pg.evaluate("(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()")); closes(pg, BOX + ', reload', pe, ctx)
        # the idle lock takes the page without asking: the words are there after it
        ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); begin(pg, 'Half a message'); pg.evaluate("window.__MOCK.mfa = { ageSec: 31 * 60 }; sessionStorage.setItem('fs_admin_seen', String(Date.now() - 31 * 60e3))")
        send(pg).click(); pg.wait_for_selector('#lock-code'); check(BOX + ', idle: nothing sent, nothing of it behind the lock', rpcs(pg, CALL) == [] and 'Half a' not in words(pg, 'body') and pg.locator(ASK).count() == 0)
        pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]'); pg.wait_for_selector(LIST + ' [data-id]');
        opened(pg, 'r1'); begin(pg, ''); check(BOX + ', idle: after the code, the words are still there', stays(pg), pg.input_value('#' + FIELD)); send(pg).click(); pg.wait_for_selector(ASK, state='detached'); check(BOX + ', idle: and go once', told_(pg) == ['Half a message'], told_(pg))
        go(pg, '#/help'); check(BOX + ', sent: nothing asked on leaving', asked == [], asked); closes(pg, BOX + ' and lock', pe, ctx)
    if not PHONE:
        ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); write(pg, 'Hello'); pg.locator('#side a[href="#/admin/reports"]').click(); pg.wait_for_timeout(200)
        check('Reports in the menu keeps what’s being written', pg.locator(ASK).count() == 1 and pg.input_value('#reply-message') == 'Hello'); closes(pg, 'reply and menu', pe, ctx)
    # a database from before replies
    ctx, pg, pe = open_page(b, mock([{k: v for k, v in KIT.items() if k != 'can_reply'}])); opened(pg, 'r1')
    check('no replies on this database: no button', reply(pg).count() == 0 and done(pg).count() == 1); closes(pg, 'before replies', pe, ctx)
    ctx, pg, pe = open_page(b, mock([dict(KIT, **{'from': 'A' * 70, 'from_first': 'A' * 70, 'about_first': 'K' * 60})])); opened(pg, 'r1'); write(pg, 'x' * 2100)
    check('reply: long names and 2,000 characters fit', nowide(pg) and len(pg.input_value('#reply-message')) == 2000 and pg.evaluate("(d => d.scrollWidth <= d.clientWidth + 1 && d.getBoundingClientRect().bottom <= innerHeight)(document.querySelector('dialog.holdask'))")); shot(pg, 'reply-long'); closes(pg, 'reply long', pe, ctx)

    # 9. Idle for 30 minutes with a report open: the lock, no report behind or over it, no number, and the code typed stays
    ctx, pg, pe = open_page(b, mock(), init=FAST)
    opened(pg, 'r1'); pg.evaluate("window.__MOCK.mfa = { ageSec: 31 * 60 }; sessionStorage.setItem('fs_admin_seen', String(Date.now() - 31 * 60e3))")
    done(pg).click(); pg.wait_for_selector('#lock-code'); pg.fill('#lock-code', '1234'); pg.wait_for_timeout(1500)
    check('idle: the lock, nothing sent, no error', rpcs(pg, 'admin_report_done') == [] and pg.locator(DLG).count() == 0 and pg.locator('.flash').count() == 0 and 'Kit' not in words(pg, 'main'))
    check('idle: what was typed stays', pg.input_value('#lock-code') == '1234', pg.input_value('#lock-code'))
    check('idle: no number while locked', number(pg) == '' and pg.locator('#side a[href="#/admin/reports"]').count() == 1, number(pg))
    pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]'); pg.wait_for_selector(LIST + ' [data-id]'); pg.wait_for_timeout(200)
    check('idle: after the code, the list and the number', ids(pg) == ['r1', 'r2', 'r3'] and number(pg) == '1', [ids(pg), number(pg)])
    opened(pg, 'r1'); pg.evaluate("location.hash = '#/admin/jobs'"); pg.wait_for_timeout(600)
    check('another page takes an open report with it', pg.locator('dialog').count() == 0)
    closes(pg, 'idle', pe, ctx)

    # 10. Anyone else
    for who, adm in (('a staff admin', STAFF), ('a super admin who is not the app owner’s account', dict(STAFF, kind='super'))):
        ctx, pg, pe = open_page(b, mock(adm=adm), '#/admin', wait='.dt [data-id], .dt-empty')
        check(who + ': no line', pg.locator('a[href="#/admin/reports"]').count() == 0)
        go(pg, '#/admin/reports')
        check(who + ': the address leads to Join requests', pg.evaluate('location.hash') == '#/admin' and words(pg, 'main h1') == 'Join requests', pg.evaluate('location.hash'))
        check(who + ': nothing asked', not any(rpcs(pg, f) for f in ('admin_reports_page', 'admin_report_open', 'admin_reports_open_count')))
        if adm is STAFF:   # the database's own answer
            got = pg.evaluate("import('./vendor/supabase-js-2.49.4.js').then(m => m.createClient().rpc('admin_reports_open_count')).then(r => [r.data, r.error])")
            check(who + ': the count is nothing, not an error', got == [None, None], got)
        closes(pg, who, pe, ctx)
    m = mock(adm={'listed': False, 'unlocked': False}); m['rpc']['am_i_admin'] = False
    ctx, pg, pe = open_page(b, m, wait=None); pg.wait_for_timeout(600)
    check('a member goes to their profile', pg.evaluate('location.hash') == '#/profile' and rpcs(pg, 'admin_reports_page') == []); closes(pg, 'a member', pe, ctx)

    # 11. Long, unbroken words, and the other two languages
    long = rep('r9', 'K' * 60 + ' Marlow', 'A' * 60, 'unsafe', now, note='first line\n' + 'x' * 1900, about_line='D' * 80)
    ctx, pg, pe = open_page(b, mock([long]))
    check('long: the list fits', nowide(pg)); opened(pg, 'r9')
    box = pg.evaluate("(d => [d.scrollWidth <= d.clientWidth + 1, d.getBoundingClientRect().bottom <= innerHeight])(document.querySelector('dialog.reportdlg'))")
    check('long: the box fits and scrolls', box == [True, True], box); done(pg).scroll_into_view_if_needed(); at = done(pg).bounding_box(); check('long: Mark as done can be reached', at['y'] >= 0 and at['y'] + at['height'] <= pg.viewport_size['height'], at); shot(pg, 'long')
    closes(pg, 'long', pe, ctx)
    for lang, title, press in (('ja', '報告', '対応済みにする'), ('es-419', 'Reportes', 'Marcar como hecho')):
        ctx, pg, pe = open_page(b, mock(lang=lang))
        check(lang + ': the list, in its words', words(pg, 'main h1') == title and nowide(pg) and 'reports.' not in words(pg, 'main'), words(pg, 'main')); shot(pg, 'list-' + lang)
        opened(pg, 'r1'); text = words(pg, DLG)
        check(lang + ': the report, in its words', press in text and 'reports.' not in text and '{' not in text, text); shot(pg, lang)
        write(pg, ''); text = words(pg, ASK)
        check(lang + ': the reply, in its words', 'Ana' in text and 'Kit' in text and 'reports.' not in text and '{' not in text and nowide(pg), text); shot(pg, 'reply-' + lang)
        closes(pg, lang, pe, ctx)

    # 12. On hold (new-look 58 part 4)
    PUT = 'dialog.holdask'
    ask = lambda pg, who='Kit': pg.locator(DLG + ' .puthold', has_text=f'Put {who} on hold').click()
    press = lambda pg, w, sel=PUT: pg.locator(sel + ' button', has_text=w)
    holds = lambda pg: rpcs(pg, 'admin_hold_put')
    HELD = lambda since='today', email='': f'Kit’s account is on hold Since {since}. Kit can sign in, but only sees that the account’s on hold. {email}Take it off hold Close the account'
    GOES, RED = 'We’re emailing Kit the reason. ', 'rgb(185, 28, 28)'
    colour = lambda pg, sel: pg.evaluate('s => getComputedStyle(document.querySelector(s)).color', sel)
    ctx, pg, pe = open_page(b, mock())
    check('nobody on hold: no filter for it', chips(pg) == ['Open 1', 'Done 2', 'All 3'], chips(pg))
    opened(pg, 'r1'); ask(pg); pg.wait_for_selector(PUT)
    check('Put on hold asks, as drawn', words(pg, PUT).lower() == ('Put Kit’s account on hold? Kit can’t use the app until you take the hold off. Kit’s out of search, and Kit’s card and page say they’re not available. Posts and connections stay. '
          'The other admins carry on running any business Kit runs. Message to Kit Sent by email, from “Familiar Strangers”. Don’t say who reported the account. We keep a copy with the hold. Cancel Put on hold').lower(), words(pg, PUT))
    box = pg.evaluate("(r => [r.left, r.top, r.width])(document.querySelector('dialog.holdask').getBoundingClientRect())")
    check('where it’s drawn', box == ([16, 90, 358] if PHONE else [380, 90, 520]) or (not PHONE and box[1:] == [90, 520]), box); shot(pg, 'hold')
    check('the report behind it can’t be reached', pg.evaluate("document.querySelector('dialog.reportdlg:not(.holdask)').inert") and pg.evaluate("document.activeElement.id") == 'hold-message')
    press(pg, 'Put on hold').click(force=True); pg.wait_for_timeout(150)
    check('no message: nothing is sent', holds(pg) == [] and press(pg, 'Put on hold').get_attribute('aria-disabled') == 'true')
    pg.locator('#hold-message').fill('   '); check('spaces aren’t a message', press(pg, 'Put on hold').get_attribute('aria-disabled') == 'true')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(150)
    check('Escape closes the question, not the report', pg.locator(PUT).count() == 0 and pg.locator(DLG).count() == 1 and 'Put Kit on hold' in focus(pg), focus(pg))
    ask(pg); press(pg, 'Cancel').click(); check('Cancel too, nothing sent', pg.locator(PUT).count() == 0 and holds(pg) == [])
    ask(pg); pg.locator('#hold-message').fill('  Two reports of rude replies. '); shot(pg, 'hold-typed'); press(pg, 'Put on hold').dblclick(); pg.wait_for_selector('.reporthold'); pg.wait_for_timeout(300)
    check('two quick presses send it once, with the report and the words', holds(pg) == [{'p_member': 'p-r1', 'p_report': 'r1', 'p_message': 'Two reports of rude replies.'}], holds(pg))
    check('and the second press does nothing to the report under it', rpcs(pg, 'admin_report_done') == [] and rpcs(pg, 'admin_hold_end') == [])
    check('the held box, as drawn: the email is on its way, not gone', words(pg, '.reporthold') == HELD(email=GOES) and pg.locator(PUT).count() == 0 and pg.locator(DLG + ' .puthold').count() == 0 and done(pg).count() == 1, words(pg, DLG)); shot(pg, 'held')
    check('the focus goes to it', 'on hold' in focus(pg), focus(pg))
    check('the row and the filters say so', row(pg, 'r1').endswith('Open On hold') and chips(pg) == ['Open 1', 'On hold 1', 'Done 2', 'All 3'], [row(pg, 'r1'), chips(pg)])
    pg.locator(DLG + ' [aria-label=Close]').click(); shot(pg, 'list-hold')
    chip(pg, 'hold').click(); pg.wait_for_timeout(250); check('the On hold filter', ids(pg) == ['r1'] and on(pg) == ['On hold 1'] and rpcs(pg, 'admin_reports_page')[-1]['p_status'] == 'hold', [ids(pg), on(pg)])
    opened(pg, 'r1', '.reporthold'); press(pg, 'Take it off hold', '.reporthold').dblclick(); pg.wait_for_selector('.reportsaid'); pg.wait_for_timeout(300)
    check('Take it off hold: one press, once, and says so', words(pg, '.reportsaid') == 'Kit’s account is off hold.' and rpcs(pg, 'admin_hold_end') == [{'p_member': 'p-r1'}] and pg.locator('.reporthold').count() == 0 and pg.locator(DLG + ' .puthold').count() == 1 and rpcs(pg, 'admin_report_done') == [], [words(pg, DLG), rpcs(pg, 'admin_hold_end'), rpcs(pg, 'admin_report_done')]); shot(pg, 'offhold')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    check('the filter in use stays, with nobody in it', on(pg) == ['On hold 0'] and ids(pg) == [], [chips(pg), ids(pg)]); shot(pg, 'list-hold-none')
    chip(pg, 'all').click(); pg.wait_for_timeout(250); check('and goes once it isn’t', chips(pg) == ['Open 1', 'Done 2', 'All 3'], chips(pg))
    closes(pg, 'on hold', pe, ctx)
    # an address that doesn't work, known as the press lands: on hold all the same, and it says both
    m = mock(); m['deadEmail'] = True
    ctx, pg, pe = open_page(b, m); opened(pg, 'r1'); ask(pg); pg.locator('#hold-message').fill('Why'); press(pg, 'Put on hold').click(); pg.wait_for_selector('.reporthold')
    check('it can’t be emailed: it’s on hold, and says so', pg.locator('.flash').count() == 0 and words(pg, '.reporthold') == HELD(email='Kit’s on hold, but we couldn’t email Kit. ') and len(holds(pg)) == 1, words(pg, 'body')[-400:]); shot(pg, 'held-press-not-emailed'); closes(pg, 'dead address', pe, ctx)
    # the businesses with no other admin, in place of the line about the others
    for alone, line in ((['Box Brats'], 'Kit’s the only admin of Box Brats, so nobody can run it while Kit’s on hold. Its page and events stay up.'), (['Box Brats', 'Koze Music'], 'Kit’s the only admin of Box Brats and Koze Music, so nobody can run them while Kit’s on hold. Their pages and events stay up.'),
            (['Box Brats', 'Koze Music', 'Loop Sync'], 'Kit’s the only admin of 3 businesses, so nobody can run them while Kit’s on hold. Their pages and events stay up.'), ([], 'The other admins carry on running any business Kit runs.')):
        for lang in ('en', 'ja', 'es-419') if alone else ('en',):
            ctx, pg, pe = open_page(b, mock([dict(KIT, only_admin=alone)], lang=lang)); opened(pg, 'r1'); pg.locator(DLG + ' .puthold').click(); pg.wait_for_selector(PUT); text = words(pg, PUT)
            check(f'the only admin of {len(alone)}, {lang}', ('Posts and connections stay. ' + line in text and ('other admins' in text) == (not alone)) if lang == 'en' else 'reports.' not in text and '{' not in text and (len(alone) > 2 or alone[0] in text), text)
            two = pg.evaluate("[...document.querySelectorAll('dialog.holdask .reportend .btn')].map(e => Math.round(e.getBoundingClientRect().top))")
            check(f'the only admin of {len(alone)}, {lang}: the two buttons side by side', len(set(two)) == 1 and nowide(pg), two); shot(pg, f'hold-only-admin-{len(alone)}' + ('' if lang == 'en' else '-' + lang)); closes(pg, 'only admin', pe, ctx)
    # fewer people than reports: how many it was
    for n, people, line in ((2, 1, 'Reported twice by 1 person'), (4, 2, 'Reported 4 times by 2 people'), (3, 1, 'Reported 3 times by 1 person'), (2, 2, 'Reported twice'), (4, 4, 'Reported 4 times'), (1, 1, 'Reported once'), (2, None, 'Reported twice')):
        ctx, pg, pe = open_page(b, mock([dict(KIT, reported=n, **({} if people is None else {'reporters': people}))])); opened(pg, 'r1')
        check(f'{n} reports from {people}', line + ' · blocked by 3 people' in words(pg, DLG), words(pg, DLG))
        if people and people < n: shot(pg, f'reported-{n}-by-{people}')
        closes(pg, line, pe, ctx)
    # what became of the email about the hold: said to have gone only when it has
    for state, gone in (('sent', True), ('waiting', False), ('not_sent', False), (None, False), ('what', False), ('-', False)):
        for lang, line in (('en', 'We’ve emailed Kit the reason.'), ('ja', '理由はKitさんにメールでお知らせしました。'), ('es-419', 'Le enviamos el motivo a Kit por correo.')):
            if lang != 'en' and state not in ('sent', 'waiting'): continue
            m = mock(lang=lang); m['holds'] = {'p-r1': dict({'started_at': iso(now), 'message': 'x', 'report': 'r1'}, **({} if state == '-' else {'email': state}))}
            ctx, pg, pe = open_page(b, m); opened(pg, 'r1', '.reporthold')
            check(f'the email is {state}, {lang}: it’s said only when it has gone', (line in words(pg, '.reporthold')) == gone and words(pg, '.reporthold').count(line) <= 1 and (lang != 'en' or words(pg, '.reporthold') == HELD(email={'sent': line + ' ', 'waiting': GOES, 'not_sent': 'We couldn’t email Kit. The hold’s still on. '}.get(state, ''))), words(pg, '.reporthold'))
            if state == 'not_sent': check('that it couldn’t be sent is red', colour(pg, '.reporthold .notemailed') == RED, colour(pg, '.reporthold .notemailed'))
            if state in ('sent', 'waiting', 'not_sent'): shot(pg, f'held-{state}' + ('' if lang == 'en' else '-' + lang))
            closes(pg, f'email {state} {lang}', pe, ctx)
    # an earlier day; a done report about somebody on hold
    m = mock(); m['holds'] = {'p-r2': {'started_at': iso(now - timedelta(days=3)), 'message': 'x', 'report': 'r2'}}
    ctx, pg, pe = open_page(b, m); opened(pg, 'r2', '.reporthold'); d3 = now - timedelta(days=3)
    check('a done one on hold, since an earlier day', f'Since {d3.day} {d3.strftime("%B")}' in words(pg, '.reporthold') and row(pg, 'r2').endswith('Done On hold'), words(pg, '.reporthold')); shot(pg, 'held-done')
    closes(pg, 'held earlier', pe, ctx)
    # presses that don't get through
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); ask(pg); pg.locator('#hold-message').fill('Why'); pg.evaluate('window.__rpcHang = { admin_hold_put: true }')
    press(pg, 'Put on hold').click(); pg.wait_for_timeout(100); pg.keyboard.press('Escape'); press(pg, 'Cancel').click(); check('nothing closes it while it’s being sent', pg.locator(PUT).count() == 1)
    pg.locator(PUT + ' [role=alert]:not([hidden])').wait_for()
    check('no answer: says so, the words are kept', 'We don’t know if Kit’s on hold.' in words(pg, PUT) and pg.locator('#hold-message').input_value() == 'Why', words(pg, PUT)); shot(pg, 'hold-noanswer')
    tops = pg.evaluate("(q => [q('.warn').bottom, ...[...document.querySelectorAll('dialog.holdask .reportend .btn')].map(e => e.getBoundingClientRect().top)])(s => document.querySelector('dialog.holdask .reportend ' + s).getBoundingClientRect())")
    check('its words are red, on their own line above the two buttons side by side', tops[1] == tops[2] and tops[0] <= tops[1] and colour(pg, 'dialog.holdask .warn') == RED, [tops, colour(pg, 'dialog.holdask .warn')])
    pg.evaluate('window.__rpcHang = null'); press(pg, 'Put on hold').click(); pg.wait_for_selector('.reporthold'); check('pressing again works', words(pg, '.reporthold') == HELD(email=GOES))
    pg.evaluate('window.__rpcHang = { admin_hold_end: true }'); press(pg, 'Take it off hold', '.reporthold').click(); pg.locator('.reporthold [role=alert]:not([hidden])').wait_for()
    check('no answer to taking it off: says so, still held', 'We don’t know if Kit’s off hold.' in words(pg, '.reporthold'), words(pg, '.reporthold')); shot(pg, 'held-noanswer')
    pg.evaluate("window.__MOCK.holds = {}"); press(pg, 'Take it off hold', '.reporthold').click(); pg.wait_for_selector('.reportsaid')
    check('no answer, but it had been saved: the list says so and the report follows', pg.locator('.reporthold').count() == 0 and not row(pg, 'r1').endswith('On hold'), words(pg, DLG)); closes(pg, 'no answer', pe, ctx)
    for what, err, reads in (('not this account', {'code': '22023', 'message': 'not this account'}, 'This account can’t be put on hold.'), ('admins only', {'code': 'P0001', 'message': 'admins only'}, None), ('no such member', {'code': 'P0002', 'message': 'no such member'}, None)):
        ctx, pg, pe = open_page(b, mock(), init='window.__rpcError = { admin_hold_put: ' + json.dumps(dict(err, status=400)) + ' };'); opened(pg, 'r1'); ask(pg); pg.locator('#hold-message').fill('Why')
        press(pg, 'Put on hold').click(); pg.wait_for_timeout(500); seen = ' '.join(pg.locator('body').inner_text().split())
        check(what + ': says so, asked once', len(holds(pg)) == 1 and (reads or {'admins only': 'Only admins can', 'no such member': 'gone'}[what]).lower() in seen.lower() and pg.locator('.reporthold').count() == 0, seen[-400:]); shot(pg, 'hold-refused-' + what.replace(' ', '')); closes(pg, what, pe, ctx)
    # a database without holds; the idle lock over the question
    m = mock(); m['noHolds'] = True
    ctx, pg, pe = open_page(b, m); opened(pg, 'r1')
    check('a database without holds: the page as it was', chips(pg) == ['Open 1', 'Done 2', 'All 3'] and pg.locator(DLG + ' button').count() == 3 and 'hold' not in words(pg, DLG).lower(), words(pg, DLG)); closes(pg, 'no holds', pe, ctx)
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); ask(pg); go(pg, '#/admin/jobs')
    check('leaving the page takes the question with it', pg.locator('dialog.reportdlg, .reportscrim').count() == 0); closes(pg, 'left', pe, ctx)
    # a late answer never closes the question
    asked_done = lambda pg: (pg.evaluate("window.__rpcSlow = { admin_report_done: 1200 }"), done(pg).click(), pg.wait_for_timeout(50))
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); asked_done(pg); ask(pg); pg.locator('#hold-message').fill('Half a message'); pg.wait_for_timeout(1700)
    check('Mark as done saved late: the question and its words stay, the report behind says Done', pg.locator(PUT).count() == 1 and pg.locator('#hold-message').input_value() == 'Half a message' and pg.locator(DLG + ' .reportstate').count() == 1 and row(pg, 'r1').endswith('Done'), words(pg, 'body')[-300:])
    if not PHONE:
        pg.locator('#side a[href="#/admin/reports"]').click(); pg.wait_for_timeout(200)
        check('Reports in the menu: typed words stay', pg.locator(PUT).count() == 1 and pg.locator('#hold-message').input_value() == 'Half a message')
        pg.locator('#hold-message').fill(''); pg.locator('#side a[href="#/admin/reports"]').click(); pg.wait_for_timeout(200)
        check('Reports in the menu: with nothing typed it closes them', pg.locator(PUT).count() == 0 and pg.locator(DLG).count() == 0)
    closes(pg, 'late done', pe, ctx)
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); asked_done(pg); ask(pg); pg.locator('#hold-message').fill('Half a message')
    pg.evaluate("window.__MOCK.holds = { 'p-r1': { started_at: new Date().toISOString(), message: 'x', report: 'r1' } }"); pg.wait_for_timeout(1800)
    check('put on hold elsewhere meanwhile: the words stay, it says so, and there’s nothing to send', pg.locator(PUT).count() == 1 and pg.locator('#hold-message').input_value() == 'Half a message' and 'Kit’s account is on hold' in words(pg, PUT) and press(pg, 'Put on hold').get_attribute('aria-disabled') == 'true', words(pg, 'body')[-400:])
    shot(pg, 'hold-elsewhere'); press(pg, 'Cancel').click(); check('held elsewhere: leaving the words asks', pg.locator('.appdialog').count() == 1 and pg.locator(PUT).count() == 1); pg.locator('.appdialog .btn.danger').click(); pg.wait_for_timeout(150); check('and the report behind it has the hold', pg.locator('.reporthold').count() == 1 and holds(pg) == [], words(pg, DLG)); closes(pg, 'held elsewhere', pe, ctx)
    # on hold elsewhere, and this list doesn't know: the press is answered, but these words weren't sent
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); ask(pg); pg.locator('#hold-message').fill('Half a message')
    pg.evaluate("window.__MOCK.holds = { 'p-r1': { started_at: new Date().toISOString(), message: 'x', report: 'r1', email: 'sent' } }"); press(pg, 'Put on hold').click(); pg.wait_for_timeout(500)
    check('on hold before this press: its words stay, and it says so', len(holds(pg)) == 1 and pg.locator(PUT).count() == 1 and pg.locator('#hold-message').input_value() == 'Half a message' and 'Kit’s account is on hold' in words(pg, PUT) and press(pg, 'Put on hold').get_attribute('aria-disabled') == 'true', words(pg, 'body')[-300:])
    check('and still asks before they go', pg.evaluate("(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()")); closes(pg, 'on hold before', pe, ctx)
    # no answer, and the list says it was saved: the box goes, and nothing is asked after
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); ask(pg); pg.locator('#hold-message').fill('Why'); pg.evaluate('window.__rpcHang = { admin_hold_put: true }')
    pg.evaluate("window.__MOCK.holds = { 'p-r1': { started_at: new Date().toISOString(), message: 'Why', report: 'r1', email: 'waiting' } }"); press(pg, 'Put on hold').click(); pg.wait_for_selector('.reporthold')
    check('no answer, but saved: the box goes', pg.locator(PUT).count() == 0 and words(pg, '.reporthold') == HELD(email=GOES), words(pg, DLG)); go(pg, '#/help'); check('and nothing is asked on leaving', asked == [], asked); closes(pg, 'saved, no answer', pe, ctx)
    # no answer, and somebody else's hold with other words: it isn't this press's
    for how in ('it never landed', 'heard of before the answer failed', 'a database that doesn’t give the message'):
        ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1')
        if 'before' in how: pg.evaluate("window.__rpcSlow = { admin_report_done: 300 }"); done(pg).click()
        ask(pg); pg.locator('#hold-message').fill('My own words'); pg.evaluate("window.__rpcHang = { admin_hold_put: true }; window.__MOCK.holds = { 'p-r1': { started_at: new Date().toISOString(), message: '" + ('' if 'database' in how else 'Other words') + "', report: 'r1', email: 'waiting' } }")
        press(pg, 'Put on hold').click(); pg.wait_for_timeout(2500)
        check('no answer, on hold elsewhere, ' + how + ': the words stay, and it says so', pg.locator(PUT).count() == 1 and pg.locator('#hold-message').input_value() == 'My own words' and words(pg, PUT + ' [role=alert]') == 'Kit’s account is on hold' and press(pg, 'Put on hold').get_attribute('aria-disabled') == 'true', words(pg, 'body')[-300:])
        if 'never' in how: shot(pg, 'hold-noanswer-elsewhere')
        press(pg, 'Cancel').click(); check(how + ': and leaving them asks', pg.locator('.appdialog').count() == 1); closes(pg, how, pe, ctx)
    # its own, heard of while it was still being tried: once no answer has come, the box goes
    ctx, pg, pe = open_page(b, mock(), init=FAST); opened(pg, 'r1'); pg.evaluate("window.__rpcSlow = { admin_report_done: 300 }"); done(pg).click(); ask(pg); pg.locator('#hold-message').fill('Why')
    pg.evaluate("window.__rpcHang = { admin_hold_put: true }; window.__MOCK.holds = { 'p-r1': { started_at: new Date().toISOString(), message: 'Why', report: 'r1', email: 'waiting' } }"); press(pg, 'Put on hold').click(); pg.wait_for_timeout(2500)
    check('its own, heard of before the answer failed: the box goes', pg.locator(PUT).count() == 0 and pg.locator('.reporthold').count() == 1, words(pg, 'body')[-300:]); closes(pg, 'own, heard first', pe, ctx)
    # the list hears of the hold while it's still being sent: its own answer closes the box
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); pg.evaluate("window.__rpcSlow = { admin_report_done: 500, admin_hold_put: 1500 }"); done(pg).click(); ask(pg); pg.locator('#hold-message').fill('Why'); press(pg, 'Put on hold').click(); pg.wait_for_timeout(2600)
    check('heard twice: the box is gone, the hold is there once', pg.locator(PUT).count() == 0 and pg.locator('.reporthold').count() == 1 and len(holds(pg)) == 1, words(pg, 'body')[-300:]); closes(pg, 'heard twice', pe, ctx)
    # the reply and the hold beside each other: neither takes the other's words
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); asked_done(pg); write(pg, 'Hello'); pg.evaluate("window.__MOCK.holds = { 'p-r1': { started_at: new Date().toISOString(), message: 'x', report: 'r1' } }"); pg.wait_for_timeout(1800)
    check('put on hold while a reply is written: the reply stays, the report has the hold', pg.locator('#reply-message').count() == 1 and pg.input_value('#reply-message') == 'Hello' and pg.locator('.reporthold').count() == 1, words(pg, 'body')[-300:]); closes(pg, 'reply and hold', pe, ctx)
    m = mock(); m['holds'] = {'p-r1': {'started_at': iso(now), 'message': 'x', 'report': 'r1'}}
    ctx, pg, pe = open_page(b, m); opened(pg, 'r1', '.reporthold'); pg.evaluate("window.__rpcSlow = { admin_hold_end: 1200 }"); press(pg, 'Take it off hold', '.reporthold').click(); write(pg, 'Hello'); pg.wait_for_timeout(1500)
    check('taken off hold while a reply is written: the reply stays', pg.locator('#reply-message').count() == 1 and pg.input_value('#reply-message') == 'Hello' and pg.locator('.reporthold').count() == 0, words(pg, 'body')[-300:]); closes(pg, 'reply and off hold', pe, ctx)
    # after the idle lock, the words of both boxes are still theirs
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); write(pg, 'To Ana'); pg.evaluate("window.__MOCK.mfa = { ageSec: 31 * 60 }; sessionStorage.setItem('fs_admin_seen', String(Date.now() - 31 * 60e3))"); send(pg).click(); pg.wait_for_selector('#lock-code')
    pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]'); pg.wait_for_selector(LIST + ' [data-id]'); opened(pg, 'r1'); write_hold(pg, '')
    check('a reply kept over the lock isn’t in the hold’s box', pg.input_value('#hold-message') == ''); pg.keyboard.press('Escape'); write(pg, ''); check('and is still in its own', pg.input_value('#reply-message') == 'To Ana', pg.input_value('#reply-message')); closes(pg, 'both and lock', pe, ctx)
    # a refusal the page has no words of its own for: it didn't work
    NO = 'That didn’t work. Try again in a moment.'
    ctx, pg, pe = open_page(b, mock(), init="window.__rpcError = { admin_hold_put: { code: 'P0001', message: 'no', status: 400 } };"); opened(pg, 'r1'); ask(pg); pg.locator('#hold-message').fill('Why'); press(pg, 'Put on hold').click(); pg.wait_for_timeout(500)
    check('refused, Put on hold: it didn’t work', NO in words(pg, PUT) and 'don’t know' not in words(pg, PUT), words(pg, PUT)); closes(pg, 'refused put', pe, ctx)
    m = mock(); m['holds'] = {'p-r1': {'started_at': iso(now), 'message': 'x', 'report': 'r1'}}
    ctx, pg, pe = open_page(b, m, init="window.__rpcError = { admin_hold_end: { code: 'P0001', message: 'no', status: 400 } };"); opened(pg, 'r1', '.reporthold'); press(pg, 'Take it off hold', '.reporthold').click(); pg.wait_for_timeout(500)
    check('refused, Take it off hold: it didn’t work', NO in words(pg, '.reporthold') and 'don’t know' not in words(pg, '.reporthold'), words(pg, '.reporthold')); closes(pg, 'refused end', pe, ctx)
    # deleting the account while on hold
    asked_on = now - timedelta(days=3); goes = asked_on + timedelta(days=30)
    m = mock([dict(KIT, deleting_at=iso(asked_on)), dict(MAX, deleting_at=iso(asked_on))]); m['holds'] = {'p-r1': {'started_at': iso(now), 'message': 'x', 'report': 'r1', 'email': 'sent'}}
    ctx, pg, pe = open_page(b, m); opened(pg, 'r1', '.reporthold')
    check('deleting: the day, as drawn', f'the reason. Kit’s deleting the account. It goes on {goes.day} {goes.strftime("%B %Y")}. Take it off hold' in words(pg, '.reporthold'), words(pg, '.reporthold')); shot(pg, 'deleting')
    pg.keyboard.press('Escape'); opened(pg, 'r2'); check('not on hold: nothing about it', 'deleting' not in words(pg, DLG), words(pg, DLG)); closes(pg, 'deleting', pe, ctx)
    for lang in ('ja', 'es-419'):
        ctx, pg, pe = open_page(b, mock(lang=lang)); opened(pg, 'r1'); pg.locator(DLG + ' .puthold').click(); t = words(pg, PUT)
        check(lang + ': the question in its words', 'reports.' not in t and '{' not in t and 'hold' not in t and nowide(pg), t); shot(pg, 'hold-' + lang)
        pg.locator('#hold-message').fill('x'); pg.locator(PUT + ' .reportend .btn').last.click(); pg.wait_for_selector('.reporthold'); shot(pg, 'held-' + lang); closes(pg, lang + ' hold', pe, ctx)
    # 13. Closing an account that is on hold, for good (new-look 58 part 4)
    HOLD1 = {'p-r1': {'started_at': iso(now), 'message': 'x', 'report': 'r1', 'email': 'sent'}}
    def held(lang='en', init='', **kw):
        m = mock([dict(KIT, **kw), MAX, DEE], lang=lang); m['holds'] = copy.deepcopy(HOLD1)
        c, g, e = open_page(b, m, init=init); opened(g, 'r1', '.reporthold'); return c, g, e
    closes_ = lambda pg: rpcs(pg, 'admin_account_close')
    way = lambda pg: pg.locator('.reporthold .closeacct')
    def ask_close(pg, typed=None):
        way(pg).click(); pg.wait_for_selector(PUT); pg.wait_for_timeout(550)
        if typed is not None: pg.fill('#close-name', typed)
    red = lambda pg: pg.locator(PUT + ' .reportend .btn').last
    dead = lambda l: l.get_attribute('aria-disabled')
    NO_MAIL = 'Kit’s account is closed, but we couldn’t email Kit. It’s in the admin log. OK'
    CLOSED = 'Kit’s account is closed We’re emailing Kit. It’s in the admin log. OK'
    UNSURE = 'We don’t know if that worked. Check your connection and try again.'
    ctx, pg, pe = open_page(b, mock()); opened(pg, 'r1'); check('not on hold: no way to close it', way(pg).count() == 0); closes(pg, 'close, not held', pe, ctx)
    ctx, pg, pe = held()
    check('on hold: Close the account beside Take it off hold, plain', words(pg, '.reporthold .btns') == 'Take it off hold Close the account' and colour(pg, '.reporthold .closeacct') != RED, words(pg, '.reporthold')); shot(pg, 'close-way')
    ask_close(pg)
    check('closing asks, as drawn', words(pg, PUT).lower() == ('Close Kit’s account for good? This can’t be undone. Kit gets told “Your account has been closed”. It’s the same as an account being deleted: Kit’s posts stay, as a former member’s. '
          'Type Kit Marlow to confirm If Kit helps run a business, its other admins carry on. Cancel Close the account').lower(), words(pg, PUT))
    check('the one that does it is red, and nothing is pink', colour(pg, PUT + ' .btn.danger') == RED and 'danger' in red(pg).get_attribute('class') and pg.locator(PUT + ' .btn:not(.ghost):not(.danger)').count() == 0)
    check('it starts in the box, named by its label', pg.evaluate("document.activeElement.id") == 'close-name' and pg.get_by_label('Type Kit Marlow to confirm').count() == 1 and nowide(pg)); shot(pg, 'close')
    for w in ('', '  ', 'Kit', 'KIT', 'Kit Marlo', 'KITMARLOW', 'Kít Marlow'):
        pg.fill('#close-name', w); red(pg).click(force=True)
        check(f'typed {w!r}: faded, and nothing is sent', dead(red(pg)) == 'true' and closes_(pg) == [])
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    check('leaving asks nothing, and is back on the button', pg.locator('.appdialog').count() == 0 and pg.locator(PUT).count() == 0 and pg.locator(DLG).count() == 1 and focus(pg) == 'Close the account', focus(pg))
    ask_close(pg); check('opened again, the box is empty', pg.input_value('#close-name') == ''); pg.fill('#close-name', ' Kit  Marlow\n'); check('spaces don’t matter', dead(red(pg)) == 'false')
    for w in ('KIT MARLOW', 'kit marlow', '  kIT   mARLOW '): pg.fill('#close-name', w); check(f'typed {w!r}: any capitals', dead(red(pg)) == 'false')
    shot(pg, 'close-typed')
    pg.evaluate("window.__rpcSlow = { admin_account_close: 700 }"); red(pg).dblclick(); pg.wait_for_timeout(100)
    check('while it’s sent: Sending…, both pale', red(pg).inner_text() == 'Sending…' and dead(red(pg)) == 'true' and dead(press(pg, 'Cancel')) == 'true', words(pg, PUT)); shot(pg, 'close-sending')
    pg.keyboard.press('Escape'); press(pg, 'Cancel').click(force=True); red(pg).click(force=True); check('nothing closes it meanwhile', pg.locator(PUT).count() == 1)
    pg.wait_for_selector('#closed-title'); pg.wait_for_timeout(200)
    check('closed, as drawn; pressed twice, sent once', words(pg, PUT) == CLOSED and len(closes_(pg)) == 1 and closes_(pg)[0]['p_member'] == 'p-r1' and focus(pg) == 'OK', [words(pg, PUT), closes_(pg)]); shot(pg, 'closed')
    check('closed: 150px from the top, as drawn', round(pg.locator(PUT).bounding_box()['y']) == 150, pg.locator(PUT).bounding_box())
    pg.wait_for_timeout(400); press(pg, 'OK').click(); pg.wait_for_timeout(200)
    check('OK closes the report, which went with the account', pg.locator('dialog').count() == 0 and ids(pg) == ['r2', 'r3'] and chips(pg) == ['Open 0', 'Done 2', 'All 2'] and number(pg) == '', [ids(pg), chips(pg), number(pg)])
    closes(pg, 'closing', pe, ctx)
    # the address is known not to work: closed all the same, and it says so
    for lang in ('en', 'ja', 'es-419'):
        ctx, pg, pe = held(lang); pg.evaluate("window.__MOCK.deadEmail = true"); ask_close(pg, 'KIT MARLOW'); red(pg).click(); pg.wait_for_selector('#closed-title'); text = words(pg, PUT)
        check(lang + ': closed, and it can’t be emailed', (text == NO_MAIL if lang == 'en' else 'reports.' not in text and '{' not in text and 'Kit' in text) and nowide(pg), text); shot(pg, 'closed-no-email' + ('' if lang == 'en' else '-' + lang)); pg.wait_for_timeout(550)
        pg.locator(PUT + ' .btn').click(); pg.wait_for_timeout(200); check(lang + ': OK closes the report', pg.locator('dialog').count() == 0 and ids(pg) == ['r2', 'r3'], ids(pg)); closes(pg, 'closed, no email, ' + lang, pe, ctx)
    ctx, pg, pe = held(init="window.__rpcSlow = { admin_account_close: 1500 };"); pg.evaluate("window.__MOCK.deadEmail = true"); ask_close(pg, 'Kit Marlow'); red(pg).click(); go(pg, '#/admin/jobs'); go(pg, '#/admin/reports'); pg.wait_for_selector('.flash')
    check('the page left and come back to: it says so there', words(pg, '.flash') == 'Kit’s account is closed, but we couldn’t email Kit.', words(pg, 'body')[-300:]); closes(pg, 'closed, no email, left', pe, ctx)
    # a phone's curly apostrophe
    ctx, pg, pe = held(about='Kit O\'Marlow'); ask_close(pg, 'Kit O’Marlow'); red(pg).click(); pg.wait_for_selector('#closed-title'); check('a curly apostrophe matches', True); closes(pg, 'apostrophe', pe, ctx)
    # nobody else to run their businesses: known when the report was read, or said by the answer
    for alone, title in ((['Box Brats'], 'Box Brats needs another admin first Kit’s the only one. The account can stay on hold until there’s another.'), (['Box Brats', 'Koze Music'], 'Box Brats and Koze Music need another admin first Kit’s the only admin of both. The account can stay on hold until there’s another.'),
            (['A', 'B', 'C'], '3 businesses need another admin first Kit’s the only admin of all of them. The account can stay on hold until each has another.')):
        want = title + ' OK'
        ctx, pg, pe = held(only_admin=alone); way(pg).click(); pg.wait_for_selector(PUT)
        check(f'the only admin of {len(alone)}: refused, before any typing', words(pg, PUT) == want and closes_(pg) == [] and nowide(pg), words(pg, PUT)); shot(pg, f'close-alone-{len(alone)}')
        pg.wait_for_timeout(550); press(pg, 'OK').click(); check('OK goes back to the report, still on hold', pg.locator(PUT).count() == 0 and pg.locator('.reporthold').count() == 1 and focus(pg) == 'Close the account', focus(pg)); closes(pg, 'alone', pe, ctx)
        ctx, pg, pe = held(only_admin=[]); ask_close(pg, 'Kit Marlow'); pg.evaluate('a => { window.__MOCK.reports[0].only_admin = a; }', alone); red(pg).click(); pg.wait_for_selector('#waits-title')
        check(f'the only admin of {len(alone)} since: refused by the answer', words(pg, PUT) == want and pg.locator('.reporthold').count() == 1, words(pg, PUT)); closes(pg, 'alone since', pe, ctx)
    for lang in ('ja', 'es-419'):
        for alone in (['Box Brats', 'Koze Music'], ['A', 'B', 'C']):
            ctx, pg, pe = held(lang, only_admin=alone); way(pg).click(); pg.wait_for_selector(PUT); text = words(pg, PUT)
            check(f'{lang}: the only admin of {len(alone)}', 'reports.' not in text and '{' not in text and 'Kit' in text and nowide(pg), text); shot(pg, f'close-alone-{len(alone)}-{lang}'); closes(pg, 'alone ' + lang, pe, ctx)
    # no answer. Not saved: it says it doesn't know, and pressing again works. Saved: the report has gone, so it's closed
    ctx, pg, pe = held(init=FAST); pg.evaluate("window.__rpcHang = { admin_account_close: true }"); ask_close(pg, 'Kit Marlow'); red(pg).click(); pg.locator(PUT + ' [role=alert]:not([hidden])').wait_for()
    check('no answer: it doesn’t know, in red, and the report was read again', words(pg, PUT + ' [role=alert]') == UNSURE and colour(pg, PUT + ' [role=alert]') == RED and len(rpcs(pg, 'admin_report_open')) == 2 and pg.input_value('#close-name') == 'Kit Marlow', words(pg, PUT)); shot(pg, 'close-noanswer')
    pg.evaluate('window.__rpcHang = null'); red(pg).click(); pg.wait_for_selector('#closed-title'); check('pressing again works', words(pg, PUT) == CLOSED); closes(pg, 'close, no answer', pe, ctx)
    ctx, pg, pe = held(init=FAST); ask_close(pg, 'Kit Marlow'); pg.evaluate("window.__rpcHang = { admin_account_close: true }; window.__MOCK.reports.shift(); window.__MOCK.holds = {}"); red(pg).click(); pg.wait_for_selector('#closed-title')
    check('no answer, but it had worked: closed', words(pg, PUT) == CLOSED and pg.locator('.flash').count() == 0, words(pg, PUT)); closes(pg, 'close, saved', pe, ctx)
    ctx, pg, pe = held(init=FAST); ask_close(pg, 'Kit Marlow'); pg.evaluate("window.__rpcHang = { admin_account_close: true, admin_report_open: true, admin_reports_page: true }"); red(pg).click(); pg.locator(PUT + ' [role=alert]:not([hidden])').wait_for()
    check('no answer to anything: it doesn’t know', words(pg, PUT + ' [role=alert]') == UNSURE and pg.locator(PUT).count() == 1, words(pg, PUT)); closes(pg, 'close, nothing', pe, ctx)
    # closed, or taken off hold, somewhere else
    ctx, pg, pe = held(); ask_close(pg, 'Kit Marlow'); pg.evaluate("window.__MOCK.accountsClosed = ['p-r1']; window.__MOCK.reports.shift(); window.__MOCK.holds = {}"); red(pg).click(); pg.wait_for_selector('#closed-title')
    check('closed already: says it’s closed', words(pg, PUT) == CLOSED); closes(pg, 'closed already', pe, ctx)
    OFF = 'Kit’s account is off hold.'
    for how, js in (('the answer', "window.__MOCK.holds = {}"), ('no answer', "window.__MOCK.holds = {}; window.__rpcHang = { admin_account_close: true }")):
        ctx, pg, pe = held(init=FAST); ask_close(pg, 'Kit Marlow'); pg.evaluate(js); red(pg).click(); pg.wait_for_selector('.reportsaid')
        check(f'off hold already, by {how}: the report says so, and it can’t be closed', words(pg, '.reportsaid') == OFF and pg.locator(PUT).count() == 0 and way(pg).count() == 0 and pg.locator(DLG).count() == 1, words(pg, DLG)); shot(pg, 'close-offhold'); closes(pg, 'off hold, ' + how, pe, ctx)
    # refused
    for what, err, reads in (('admins only', {'code': 'P0001', 'message': 'admins only'}, 'Only admins can see this.'), ('no such member', {'code': 'P0002', 'message': 'no such member'}, 'That report’s gone.'), ('wrong name', {'code': '22023', 'message': 'wrong name'}, NO)):
        ctx, pg, pe = held(init='window.__rpcError = { admin_account_close: ' + json.dumps(dict(err, status=400)) + ' };'); ask_close(pg, 'Kit Marlow'); red(pg).click(); pg.locator(PUT + ' [role=alert]:not([hidden])').wait_for()
        check('closing, ' + what + ': says so in red, asked once', words(pg, PUT + ' [role=alert]') == reads and colour(pg, PUT + ' [role=alert]') == RED and len(closes_(pg)) == 1, words(pg, PUT)); shot(pg, 'close-refused-' + what.replace(' ', '')); closes(pg, what, pe, ctx)
    # the page goes while it's sent: nothing is said over another page, and coming back shows the list as it is
    ctx, pg, pe = held(init="window.__rpcSlow = { admin_account_close: 900 };"); ask_close(pg, 'Kit Marlow'); red(pg).click(); go(pg, '#/admin/jobs'); pg.wait_for_timeout(700)
    check('another page meanwhile: nothing over it', pg.locator('dialog').count() == 0 and pg.locator('.flash').count() == 0); go(pg, '#/admin/reports'); pg.wait_for_selector(LIST + ' [data-id]'); check('and its reports have gone', ids(pg) == ['r2', 'r3'], ids(pg)); closes(pg, 'close and leave', pe, ctx)
    for lang in ('ja', 'es-419'):
        ctx, pg, pe = held(lang); way(pg).click(); pg.wait_for_selector(PUT); t = words(pg, PUT)
        check(lang + ': closing in its words', 'reports.' not in t and '{' not in t and 'kit marlow' in t.lower() and nowide(pg), t); shot(pg, 'close-' + lang); pg.wait_for_timeout(550)
        pg.fill('#close-name', 'Kit Marlow'); red(pg).click(); pg.wait_for_selector('#closed-title'); t = words(pg, PUT); check(lang + ': closed in its words', 'reports.' not in t and '{' not in t, t); shot(pg, 'closed-' + lang); closes(pg, lang + ' close', pe, ctx)
    # 14. A hold kept after its account was deleted, and an account that joined with that email (new-look 58 part 4)
    full = lambda d: f'{d.day} {d.strftime("%B %Y")}'
    short = lambda pg, d: pg.evaluate("d => { d = new Date(d); return d.getDate() + ' ' + d.toLocaleString('en', { month: 'short' }) + (d.getFullYear() === new Date().getFullYear() ? '' : ' ' + d.getFullYear()); }", iso(d))
    gone_, since, ends, came = now - timedelta(days=40), now - timedelta(days=70), now + timedelta(days=325), now - timedelta(days=5)
    WHY, MAIL = 'We’ve had more than one report about how you’ve replied to people. Write back and tell us your side.', 'kit@example.com'
    SENT = [{'reason': 'unsafe', 'note': NOTE, 'from': 'Ana Ruiz', 'from_id': 'a', 'sent_at': iso(since)}]
    both_ = dict(email=MAIL, hold_until=iso(ends), deleted_at=iso(gone_), why=WHY, reports=SENT)
    KEPT = dict(both_, kind='kept', id='k1', sent_at=iso(gone_), hold_since=iso(since))
    JOIN = dict(both_, kind='joined', id='j1', about='Kit Marlow', about_first='Kit', about_id='new-kit', sent_at=iso(came), hold_since=iso(came))
    def held(*rows, reports=(MAX, DEE), lang='en', **kw): m = mock(reports, lang=lang); m['kept'] = copy.deepcopy(list(rows)); m.update(kw); return m
    KEPT_OFF = 'The hold’s off, and everything we kept is deleted.'
    told = lambda pg: words(pg, '.flash') == KEPT_OFF
    TAKE = DLG + ':not(.holdask) .takeoff'
    def ask_off(pg): pg.locator(TAKE).click(); pg.wait_for_selector(PUT); pg.wait_for_timeout(550)
    yes = lambda pg: press(pg, 'Take it off')
    shut = lambda pg: pg.locator('dialog.reportdlg, .reportscrim, [inert]').count() == 0
    clean = lambda pg: MAIL not in pg.evaluate('location.href + JSON.stringify([{...localStorage}, {...sessionStorage}])') and MAIL not in ' '.join(said_)
    said_ = []
    def opens(m, init=''):
        said_.clear(); r = open_page(b, m, init=init); r[1].on('console', lambda c: said_.append(c.text)); return r
    REPORTED = f'What’s wrong Rude, threatening or unsafe “{NOTE}” From Ana Ruiz · '
    # the kept hold
    ctx, pg, pe = opens(held(KEPT))
    check('kept: the filters, and no number in the menu', chips(pg) == ['Open 0', 'On hold 1', 'Done 2', 'All 3'] and number(pg) == '', [chips(pg), number(pg)])
    want = f'{MAIL} Account deleted, hold kept Deleted {short(pg, gone_)} On hold' if PHONE else f'{MAIL} Account deleted, hold kept – {short(pg, gone_)} On hold'
    check('kept: its row, as drawn', row(pg, 'k1') == want and nowide(pg), row(pg, 'k1')); shot(pg, 'kept-list')
    opened(pg, 'k1', '.reporthold')
    want = f'{MAIL} Account deleted {full(gone_)} {REPORTED}{short(pg, since)} Why it was put on hold “{WHY}” Hold kept until {full(ends)} On hold since {full(since)}. If someone joins with this email before then, their account starts on hold. After that, all of this is deleted. Take the hold off'
    check('kept: opened, as drawn', words(pg, DLG).lower() == want.lower(), words(pg, DLG)); shot(pg, 'kept')
    check('kept: no picture, and only Close and the hold to press', pg.locator(DLG + ' .avatar').count() == 0 and pg.locator(DLG + ' button').count() == 2 and pg.locator(DLG + ' a').count() == 0)
    ask_off(pg); check('kept: it asks, as drawn', words(pg, PUT) == 'Take the hold off now? This deletes the email, the reason and the reports. It can’t be undone. Cancel Take it off', words(pg, PUT)); shot(pg, 'kept-off')
    box = pg.evaluate("(r => [r.top, r.width])(document.querySelector('dialog.holdask').getBoundingClientRect())")
    check('kept: where it’s drawn, red and nothing pink, the report out of reach', box == [150, 358 if PHONE else 520] and pg.locator(PUT + ' .btn.danger').count() == 1 and pg.locator(PUT + ' .btn:not(.ghost):not(.danger)').count() == 0 and pg.evaluate("document.querySelector('dialog.reportdlg:not(.holdask)').inert"), box)
    pg.keyboard.press('Escape'); check('kept: Escape leaves it', pg.locator(PUT).count() == 0 and pg.locator(DLG).count() == 1 and focus(pg) == 'Take the hold off', focus(pg))
    ask_off(pg); press(pg, 'Cancel').click(); check('kept: Cancel too, nothing asked for', pg.locator(PUT).count() == 0 and rpcs(pg, 'admin_kept_hold_end') == [])
    ask_off(pg); yes(pg).evaluate('x => { x.click(); x.click(); }'); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(300)
    check('kept: the page says it’s off and what was kept is deleted, once, not as something wrong', told(pg) and pg.locator('.flash').count() == 1 and pg.locator('.flash.bad').count() == 0 and pg.locator('.flash').get_attribute('role') == 'status' and nowide(pg), words(pg, 'body')[-200:]); shot(pg, 'kept-took-off')
    check('kept: taken off, once for two presses, and it’s gone', rpcs(pg, 'admin_kept_hold_end') == [{'p_kept': 'k1'}] and rpcs(pg, 'admin_hold_end') == [] and ids(pg) == ['r2', 'r3'] and shut(pg) and chips(pg) == ['Open 0', 'Done 2', 'All 2'] and focus(pg) == 'all', [ids(pg), chips(pg), focus(pg)])
    check('kept: the email is in no address, store or console', clean(pg), said_); closes(pg, 'kept', pe, ctx)
    ctx, pg, pe = opens(held(dict(KEPT, reports=[], why=None))); opened(pg, 'k1', '.reporthold'); t = words(pg, DLG)
    check('kept, nobody reported them and nothing was written', 'Nobody reported this account. Hold kept until' in t and 'Why it was' not in t and 'null' not in t, t); shot(pg, 'kept-nobody'); closes(pg, 'kept, nobody', pe, ctx)
    ctx, pg, pe = opens(held(dict(KEPT, reports=[]))); opened(pg, 'k1', '.reporthold')
    check('kept, nobody reported them, but a reason was written: it shows', f'nobody reported this account. why it was put on hold “{WHY.lower()}” hold kept until' in words(pg, DLG).lower(), words(pg, DLG)); shot(pg, 'kept-nobody-why'); closes(pg, 'kept, nobody, why', pe, ctx)
    # somebody joined with that email after the report was opened: the question is asked of the database again, and says so
    ctx, pg, pe = opens(held(KEPT)); opened(pg, 'k1', '.reporthold'); pg.evaluate("window.__MOCK.kept[0].joined = ['Kit Marlow']"); ask_off(pg)
    check('kept, joined meanwhile: the question says their account comes off hold too', words(pg, PUT) == 'Take the hold off now? This deletes the email, the reason and the reports. It can’t be undone. Kit Marlow’s new account comes off hold too. Cancel Take it off' and nowide(pg), words(pg, PUT)); shot(pg, 'kept-off-joined')
    yes(pg).click(); pg.wait_for_selector(DLG, state='detached'); check('kept, joined meanwhile: off, and said', told(pg)); closes(pg, 'kept, joined meanwhile', pe, ctx)
    ctx, pg, pe = opens(held(KEPT), init=FAST); opened(pg, 'k1', '.reporthold'); pg.evaluate('window.__rpcHang = { admin_report_open: true }'); pg.locator(TAKE).click(); pg.locator('.reporthold [role=alert]:not([hidden])').wait_for()
    check('kept, who joined can’t be read: it says so in red, and doesn’t ask', 'Couldn’t load this report.' in words(pg, '.reporthold') and colour(pg, '.reporthold [role=alert]') == RED and pg.locator(PUT).count() == 0, words(pg, '.reporthold')); shot(pg, 'kept-off-unread')
    pg.evaluate('window.__rpcHang = null'); ask_off(pg); check('and pressing again asks', pg.locator('.reporthold [role=alert]:not([hidden])').count() == 0); closes(pg, 'kept, not read', pe, ctx)
    ctx, pg, pe = opens(held(dict(KEPT, reports=SENT + [{'reason': 'other', 'note': None, 'from': '', 'from_id': None, 'sent_at': iso(since)}]))); opened(pg, 'k1', '.reporthold')
    check('kept, two reports, one from someone who has left', 'Something else From a former member' in words(pg, DLG) and pg.locator(DLG + ' .heldreport').count() == 2, words(pg, DLG)); shot(pg, 'kept-two'); closes(pg, 'kept, two', pe, ctx)
    # joined again
    ctx, pg, pe = opens(held(JOIN))
    check('joined: the filters, and the number in the menu', chips(pg) == ['Open 1', 'On hold 1', 'Done 2', 'All 3'] and number(pg) == '1', [chips(pg), number(pg)])
    want = f'Kit Marlow Joined again while on hold Joined {short(pg, came)} Open On hold New' if PHONE else f'Kit Marlow Joined again while on hold – {short(pg, came)} Open On hold New'
    check('joined: its row, as drawn', row(pg, 'j1') == want and MAIL not in words(pg, 'main'), row(pg, 'j1')); shot(pg, 'again-list')
    opened(pg, 'j1', '.reporthold')
    want = f'KM Kit Marlow {MAIL} {REPORTED}{short(pg, since)} Why it was put on hold “{WHY}” This account started on hold It uses the same email as an account that was on hold when it was deleted. It might not be the same person: the email is all we match. The hold ends on {full(ends)}, unless you take it off. Take it off hold Close the account Mark as done'
    check('joined: opened, as drawn, without what isn’t built', words(pg, DLG).lower() == want.lower() and pg.locator(DLG + ' button').count() == 4 and pg.locator(DLG + ' a').count() == 0, words(pg, DLG)); shot(pg, 'again')
    check('joined: no longer New', 'New' not in row(pg, 'j1'))
    ask_off(pg); check('joined: it asks, as drawn', words(pg, PUT) == 'Take Kit off hold? Kit can use the app straight away, and gets told. The old reports and the reason are deleted. That can’t be undone. Cancel Take it off', words(pg, PUT)); shot(pg, 'again-off'); press(pg, 'Cancel').click()
    done(pg).click(); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(200)
    check('joined: Mark as done leaves the hold on', rpcs(pg, 'admin_report_done') == [{'p_id': 'j1'}] and row(pg, 'j1').endswith('Done On hold') and number(pg) == '', row(pg, 'j1'))
    opened(pg, 'j1', '.reporthold'); check('joined, done: says so, with the hold still to take off', words(pg, DLG).endswith('Take it off hold Close the account Done') and done(pg).count() == 0, words(pg, DLG)); shot(pg, 'again-done')
    ask_off(pg); yes(pg).click(); pg.wait_for_selector(DLG, state='detached'); pg.wait_for_timeout(200)
    check('joined: taken off by the account, and its row goes', rpcs(pg, 'admin_hold_end') == [{'p_member': 'new-kit'}] and ids(pg) == ['r2', 'r3'] and shut(pg) and told(pg), [ids(pg), words(pg, 'body')[-200:]])
    check('joined: the email is in no address, store or console', clean(pg), said_); closes(pg, 'joined', pe, ctx)
    ctx, pg, pe = opens(held(dict(JOIN, deleting_at=iso(now)))); opened(pg, 'j1', '.reporthold')
    check('joined, deleting that account: the day, and no months', f'Kit’s deleting the account. It goes on {full(now + timedelta(days=30))}.' in words(pg, '.reporthold') and 'month' not in words(pg, DLG), words(pg, '.reporthold')); shot(pg, 'again-deleting'); closes(pg, 'joined, deleting', pe, ctx)
    # no answer, refused, late, and another tab
    for what, r0, fn in (('kept', KEPT, 'admin_kept_hold_end'), ('joined', JOIN, 'admin_hold_end')):
        lost = 'We don’t know if Kit’s off hold.' if what == 'joined' else 'We don’t know if that worked.'
        ctx, pg, pe = opens(held(r0), init=FAST); opened(pg, r0['id'], '.reporthold'); ask_off(pg); pg.evaluate('f => { window.__rpcHang = { [f]: true }; }', fn); yes(pg).click(); pg.wait_for_timeout(100)
        pg.keyboard.press('Escape'); press(pg, 'Cancel').click(); check(what + ': nothing closes it while it’s being asked for', pg.locator(PUT).count() == 1)
        pg.locator(PUT + ' [role=alert]:not([hidden])').wait_for(); pg.wait_for_timeout(300)
        check(what + ', no answer: says so, still there', lost in words(pg, PUT) and r0['id'] in ids(pg) and MAIL not in words(pg, PUT) and colour(pg, PUT + ' [role=alert]') == RED, words(pg, PUT)); shot(pg, what + '-noanswer')
        pg.evaluate('window.__rpcHang = null'); yes(pg).click(); pg.wait_for_selector(DLG, state='detached'); check(what + ', no answer: pressing again works', r0['id'] not in ids(pg)); closes(pg, what + ', no answer', pe, ctx)
        ctx, pg, pe = opens(held(r0), init=FAST); opened(pg, r0['id'], '.reporthold'); ask_off(pg); pg.evaluate('f => { window.__rpcHang = { [f]: true }; window.__MOCK.kept = []; }', fn); yes(pg).click(); pg.wait_for_selector(DLG, state='detached', timeout=8000)
        check(what + ', no answer but it had landed: it closes, the row gone, and says so', r0['id'] not in ids(pg) and shut(pg) and told(pg)); closes(pg, what + ', landed', pe, ctx)
        ctx, pg, pe = opens(held(r0), init="window.__rpcError = { %s: { code: 'P0001', message: 'no', status: 400 } };" % fn); opened(pg, r0['id'], '.reporthold'); ask_off(pg); yes(pg).click(); pg.wait_for_timeout(500)
        check(what + ', refused: it didn’t work', NO in words(pg, PUT) and 'don’t know' not in words(pg, PUT) and len(rpcs(pg, fn)) == 1 and clean(pg), words(pg, PUT)); shot(pg, what + '-refused'); closes(pg, what + ', refused', pe, ctx)
        ctx, pg, pe = opens(held(r0)); opened(pg, r0['id'], '.reporthold'); ask_off(pg); pg.evaluate('f => { window.__hold = { [f]: true }; }', fn); yes(pg).click(); pg.wait_for_timeout(100)
        go(pg, '#/admin/jobs'); pg.evaluate('k => { window.__MOCK.kept = [k]; }', r0); go(pg, '#/admin/reports'); opened(pg, r0['id'], '.reporthold'); pg.evaluate('f => { window.__MOCK.kept = []; window.__hold = null; window.__release(f); }', fn); pg.wait_for_timeout(400)
        check(what + ', late, on the page that is up: its report closes and the row goes', r0['id'] not in ids(pg) and shut(pg), ids(pg)); closes(pg, what + ', late', pe, ctx)
        ctx, pg, pe = opens(held(r0)); opened(pg, r0['id'], '.reporthold')
        if what == 'joined': pg.evaluate('window.__MOCK.kept = []'); ask_off(pg); pg.evaluate("window.__rpcError = { admin_hold_end: { code: 'P0002', message: 'no such member', status: 400 } }")
        else: ask_off(pg); pg.evaluate('window.__MOCK.kept = []')
        yes(pg).click(); pg.wait_for_timeout(500)
        check(what + ', taken off in another tab: no fault, and the row goes', r0['id'] not in ids(pg) and (shut(pg) if what == 'kept' else 'That report’s gone.' in words(pg, PUT)), words(pg, 'body')[-200:]); closes(pg, what + ', another tab', pe, ctx)
        ctx, pg, pe = opens(held(r0)); pg.evaluate('window.__MOCK.kept = []'); name(pg, r0['id']).click(); pg.wait_for_timeout(500)
        check(what + ', ended before it was opened: says it’s gone', 'That report’s gone.' in words(pg, DLG), words(pg, DLG)); closes(pg, what + ', ended', pe, ctx)
    ctx, pg, pe = opens(held(KEPT)); opened(pg, 'k1', '.reporthold'); pg.evaluate('window.__MOCK.kept = []'); pg.locator(TAKE).click(); pg.locator('.reporthold [role=alert]:not([hidden])').wait_for(); pg.wait_for_timeout(200)
    check('kept, gone before the question: says so, and the row goes', 'That report’s gone.' in words(pg, '.reporthold') and pg.locator(PUT).count() == 0 and 'k1' not in ids(pg), words(pg, '.reporthold')); closes(pg, 'kept, gone before', pe, ctx)
    # closing the account that joined again: the kept hold stays, with its own date
    def close_again(**kw):
        c, g, e = opens(held(JOIN), **kw); opened(g, 'j1', '.reporthold'); g.locator(DLG + ' .closeacct').click(); g.wait_for_selector(PUT); g.wait_for_timeout(550); g.fill('#close-name', 'Kit Marlow'); return c, g, e
    ctx, pg, pe = close_again(); press(pg, 'Close the account').click(); pg.wait_for_selector('#closed-title'); pg.wait_for_timeout(550)
    check('joined, closed: as any account is', words(pg, PUT) == CLOSED and [x['p_member'] for x in rpcs(pg, 'admin_account_close')] == ['new-kit'], words(pg, PUT)); press(pg, 'OK').click(); pg.wait_for_timeout(300)
    check('joined, closed: the kept hold is back in the list', 'kept-j1' in ids(pg) and 'j1' not in ids(pg) and pg.locator('dialog').count() == 0, ids(pg)); closes(pg, 'joined, closed', pe, ctx)
    ctx, pg, pe = close_again(init=FAST); pg.evaluate("window.__rpcHang = { admin_account_close: true }; window.__MOCK.kept = []"); press(pg, 'Close the account').click(); pg.locator(PUT + ' [role=alert]:not([hidden])').wait_for()
    check('joined, closing, no answer and its row gone: off hold or closed, so it doesn’t say which', words(pg, PUT + ' [role=alert]') == UNSURE, words(pg, PUT)); closes(pg, 'joined, closing unsure', pe, ctx)
    ctx, pg, pe = close_again(init="window.__rpcError = { admin_account_close: { code: '22023', message: 'not on hold', status: 400 } };"); pg.evaluate("window.__MOCK.kept = []"); press(pg, 'Close the account').click(); pg.wait_for_selector(DLG, state='detached')
    check('joined, closing, off hold already: says so, and the row goes', words(pg, '.flash') == 'Kit’s account is off hold.' and 'j1' not in ids(pg), words(pg, '.flash')); closes(pg, 'joined, closing, off', pe, ctx)
    ctx, pg, pe = opens(held(dict(JOIN, about=None, about_first=None)), init=FAST); opened(pg, 'j1', '.reporthold'); pg.evaluate('window.__rpcHang = { admin_report_done: true, admin_hold_end: true }'); done(pg).click(); pg.locator(DLG + ' [role=alert]:not([hidden])').wait_for()
    a1 = words(pg, DLG + ' .reportend [role=alert]'); ask_off(pg); yes(pg).click(); pg.locator(PUT + ' [role=alert]:not([hidden])').wait_for()
    check('joined, with no name: the email is in nothing that says what went wrong', '@' not in a1 + words(pg, PUT + ' [role=alert]') and clean(pg), a1); closes(pg, 'no name', pe, ctx)
    # an ordinary report about someone who joined again: taking the hold off deletes what was kept, so it asks too
    m = mock(); m['holds'] = {'p-r1': {'started_at': iso(came), 'message': None, 'report': None, 'until': iso(ends)}}
    ctx, pg, pe = opens(m, init=FAST); opened(pg, 'r1', '.reporthold'); check('a report about them: the box says when it ends', f'The hold ends on {full(ends)}' in words(pg, '.reporthold') and 'emailed' not in words(pg, '.reporthold'), words(pg, '.reporthold'))
    ask_off(pg); check('a report about them: it asks', rpcs(pg, 'admin_hold_end') == [] and 'Take Kit off hold?' in words(pg, PUT)); pg.evaluate('window.__rpcHang = { admin_hold_end: true }; window.__MOCK.holds = {}'); yes(pg).click(); pg.wait_for_selector('.reportsaid', timeout=8000)
    check('a report about them, no answer but landed: the question goes, the report stays and says so', words(pg, '.reportsaid') == KEPT_OFF and pg.locator(PUT).count() == 0 and pg.locator('.reporthold').count() == 0 and pg.locator(DLG).count() == 1, words(pg, DLG)); closes(pg, 'a report about them', pe, ctx)
    m['holds'] = {'p-r1': {'started_at': iso(came), 'message': None, 'report': None, 'until': iso(ends)}}
    ctx, pg, pe = opens(m); opened(pg, 'r1', '.reporthold'); ask_off(pg); yes(pg).click(); pg.wait_for_selector('.reportsaid')
    check('a report about them, taken off: says so', words(pg, '.reportsaid') == KEPT_OFF and pg.locator(PUT).count() == 0 and pg.locator(DLG + ' .puthold').count() == 1, words(pg, DLG)); closes(pg, 'a report about them, off', pe, ctx)
    # deleting while on hold: the months are the setting's, and there are none while it's off
    for months, tail in ((None, '.'), (12, ', and we keep the hold for 12 months.'), (6, ', and we keep the hold for 6 months.'), (1, ', and we keep the hold for 1 month.')):
        m = mock([dict(KIT, deleting_at=iso(now))]); m['holds'] = {'p-r1': {'started_at': iso(now), 'message': 'x', 'report': 'r1', 'email': 'sent'}}; m['keptMonths'] = months
        ctx, pg, pe = opens(m); opened(pg, 'r1', '.reporthold'); check(f'deleting, kept {months}: what the box says', f'It goes on {full(now + timedelta(days=30))}{tail} Take it off hold Close the account' in words(pg, '.reporthold'), words(pg, '.reporthold'))
        if months: shot(pg, f'deleting-kept{months}')
        closes(pg, f'deleting, kept {months}', pe, ctx)
    for lang in ('ja', 'es-419'):
        L = json.load(open(f'docs/app/i18n/{lang}.json'))
        for what, r0, key in (('kept', KEPT, 'reports.kept_ask_body'), ('again', JOIN, 'reports.joined_ask_body')):
            ctx, pg, pe = opens(held(r0, lang=lang), init=f"localStorage.setItem('fs_locale', '{lang}');"); shot(pg, f'{what}-list_{lang}'); t = words(pg, LIST); opened(pg, r0['id'], '.reporthold'); t += words(pg, DLG); shot(pg, f'{what}_{lang}')
            if what == 'kept': pg.evaluate("window.__MOCK.kept[0].joined = ['Kit Marlow']")
            ask_off(pg); shot(pg, f'{what}-off_{lang}')
            check(f'{lang}, {what}: its words, nothing sideways', words(pg, PUT + ' p') == L[key].replace('{name}', 'Kit') and (what == 'again' or L['reports.kept_joined'].replace('{name}', 'Kit Marlow') in words(pg, PUT)) and 'reports.' not in t and '{' not in t and nowide(pg), t); pg.locator(PUT + ' .btn.danger').click(); pg.wait_for_selector(DLG, state='detached'); check(f'{lang}, {what}: off, in its words', words(pg, '.flash') == L['reports.kept_off'], words(pg, '.flash')); closes(pg, lang, pe, ctx)
    b.close()
print('errors:', errs)
