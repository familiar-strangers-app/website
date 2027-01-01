# New-look 58 part 4: App admin → Reports, an account on hold. The other half of adminreports_check.py, which has the list, a
# report, the reply and putting somebody on hold; adminreports_page.py is what both use.
#  - a hold that's slow, failed, refused or put on elsewhere: what was typed stays; a database without holds shows none of it
#  - closing an account on hold (new-look 58 part 4): the name typed, once however often it's pressed, the refusal with one, two and
#    three businesses, no answer (saved or not), refused, closed or taken off hold elsewhere
#  - a hold kept after its account was deleted, and an account that joined with that email: the rows, the pop-ups, taking them
#    off; the months are the setting's; with neither, nothing on the page changes
#  - the list, a report, the reply, the hold and the rest in Japanese and Spanish
# python3 tools/adminholds_check.py [width]     SHOTS=<folder> keeps a picture of each state
# Cut from adminreports_check.py on 1 Jan 2027, which took 4 min 24 s at 390 and 4 min 40 s at 1280 on the Mac. Since, on the
# Mac the same day: this one 2 min 24 s at each size, adminreports_check.py 2 min 5 s and 2 min 18 s.
from chrome import CHROME
from playwright.sync_api import sync_playwright
from datetime import timedelta
import copy, json
from adminreports_page import *

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 11. The other two languages: the list, a report and the reply
    for lang, title, button in (('ja', '報告', '対応済みにする'), ('es-419', 'Reportes', 'Marcar como hecho')):
        ctx, pg, pe = open_page(b, mock(lang=lang))
        check(lang + ': the list, in its words', words(pg, 'main h1') == title and nowide(pg) and 'reports.' not in words(pg, 'main'), words(pg, 'main')); shot(pg, 'list-' + lang)
        opened(pg, 'r1'); text = words(pg, DLG)
        check(lang + ': the report, in its words', button in text and 'reports.' not in text and '{' not in text, text); shot(pg, lang)
        write(pg, ''); text = words(pg, ASK)
        check(lang + ': the reply, in its words', 'Ana' in text and 'Kit' in text and 'reports.' not in text and '{' not in text and nowide(pg), text); shot(pg, 'reply-' + lang)
        closes(pg, lang, pe, ctx)

    # 12. On hold (new-look 58 part 4), after the press that gets through (adminreports_check.py)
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
