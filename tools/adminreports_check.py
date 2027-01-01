# New-look 58 part 3: App admin → Reports, #/admin/reports, the app owner's account only. Uses ui_check's mock; the reports
# are the stub's S.reports. Its other half, adminholds_check.py, has what goes wrong with a hold, closing an account, a hold kept
# after its account was deleted, and the other two languages; adminreports_page.py is what both use.
#  - the list as drawn: All on first, the three filters with their counts, the columns at 1280 and the rows at 390, "No reports."
#  - one report over the list: what's drawn and nothing in place of what isn't built; New goes once it has been opened;
#    each press asks once; Mark as done changes the row, the filters and the menu's number, and says when it didn't work
#  - the number of open reports in the menu: none at 0, none when it couldn't be read, none while the lock is up
#  - slow, stalled, failed and refused calls; a report that has gone; more than a page of them
#  - on hold (new-look 58 part 4): the pop-up, the held box, off hold, the filter and the pill; doubled presses; the email about it
#  - the reply to whoever sent it (new-look 58 part 4): as drawn, once however often it's pressed, no answer, refused, late
#  - words typed in either box are never lost without asking
#  - keyboard and focus; the idle lock over an open report; a staff admin has no line, no page and sends no call
# python3 tools/adminreports_check.py [width]     SHOTS=<folder> keeps a picture of each state
# One file until 1 Jan 2027, when it took 4 min 24 s at 390 and 4 min 40 s at 1280 on the Mac. Since, on the Mac the same day:
# this one 2 min 5 s and 2 min 18 s, adminholds_check.py 2 min 24 s at each size.
from chrome import CHROME
from fake_audio import FAKE, PLAYED
from playwright.sync_api import sync_playwright
from datetime import timedelta
from adminreports_page import *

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
    held_words = lambda pg: pg.evaluate("Object.values(window.__MOCK.holds || {}).map(x => x.message)")
    for BOX, begin, FIELD, CALL, told_ in (('reply', write, 'reply-message', 'admin_report_reply', kept), ('hold', write_hold, 'hold-message', 'admin_hold_put', held_words)):
        LEAVE = 'You have changes you haven\'t saved. Leave without saving?'
        stays = lambda pg: pg.locator(ASK).count() == 1 and pg.input_value('#' + FIELD) == 'Half a message'
        for what, act in (('Escape', lambda: pg.keyboard.press('Escape')), ('Cancel', lambda: pg.locator(ASK + ' .ghost').click()), ('another page', lambda: go(pg, '#/admin/jobs')), ('Back', lambda: pg.evaluate('history.back()')),
                          *([] if PHONE else [('a line in the menu', lambda: pg.locator('#side a[href="#/admin/jobs"]').click())])):
            ctx, pg, pe = open_page(b, mock(), '#/admin/jobs', wait=None); go(pg, '#/admin/reports'); pg.wait_for_selector(LIST + ' [data-id]'); opened(pg, 'r1'); begin(pg, 'Half a message'); answer['yes'] = False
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
            answer['yes'] = True; act(); pg.wait_for_timeout(300)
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

    # 11. Long, unbroken words (the other two languages are in adminholds_check.py)
    long = rep('r9', 'K' * 60 + ' Marlow', 'A' * 60, 'unsafe', now, note='first line\n' + 'x' * 1900, about_line='D' * 80)
    ctx, pg, pe = open_page(b, mock([long]))
    check('long: the list fits', nowide(pg)); opened(pg, 'r9')
    box = pg.evaluate("(d => [d.scrollWidth <= d.clientWidth + 1, d.getBoundingClientRect().bottom <= innerHeight])(document.querySelector('dialog.reportdlg'))")
    check('long: the box fits and scrolls', box == [True, True], box); done(pg).scroll_into_view_if_needed(); at = done(pg).bounding_box(); check('long: Mark as done can be reached', at['y'] >= 0 and at['y'] + at['height'] <= pg.viewport_size['height'], at); shot(pg, 'long')
    closes(pg, 'long', pe, ctx)

    # 12. On hold (new-look 58 part 4): the press that gets through, and what the box says. The rest is in adminholds_check.py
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
    b.close()
print('errors:', errs)
