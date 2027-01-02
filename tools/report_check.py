# Reporting a person (new-look 58 part 3): Report in the menu on a person's page, wherever Block is; the form, as it
# starts and as it's sent; the thanks, with Block offered unless they're blocked already; and Report offered after a
# block. A send that's slow, fails, is refused or is pressed twice: one report, nothing typed is lost, and the form can
# always be left. Nothing on the page changes, and nothing is counted in Stats.
# Usage: python3 tools/report_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
# FS_SHOTS=<folder> also saves each state's picture there, named after its drawing.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
from fake_audio import FAKE, ON, PLAYED
import json, os, sys, time
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
ME, SAM, KIT = 'u1', '00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-0000000000a4'
QUICK = 'window.__dbTiming={pauseMs:5,limitMs:1500};'
STALL = 'window.__dbTiming={pauseMs:5,limitMs:500,tries:2};'
BLOCK = {'member': SAM, 'blocked_at': '2026-12-12T00:00:00Z'}
CONN = {'id': 'c1', 'requester': ME, 'addressee': SAM, 'status': 'accepted', 'source': 'app', 'created_at': '2026-11-03T00:00:00Z', 'accepted_at': '2026-11-03T00:00:00Z'}
def mock(conns=(), **kw):
    people = [{'id': ME, 'handle': 'tim', 'first_name': 'Tim', 'last_name': 'B', 'code': 't'},
              {'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito', 'roles': 'Sound engineer', 'city': 'Auckland', 'searchable': True}]
    return {'session': {'user': {'id': ME, 'email': 'tim@post.example'}},
            'tables': {'profiles': people, 'profile_private': [{'id': ME}], 'businesses': [], 'business_members': [], 'work_emails': [], 'connections': list(conns)},
            'names': [{'id': KIT, 'first_name': 'Kit', 'last_name': 'Marlow'}],
            'rpc': {'am_i_approved': True, 'am_i_admin': False, 'my_signup': None, 'my_card_token': 't', 'my_intros': []}, **kw}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:600]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def member(m, who='samito', init=''):
        c = b.new_context(viewport={'width': size, 'height': 900})
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.goto(BASE + '/app/#/m/' + who); pg.wait_for_selector('main .sheetmenu', timeout=15000); pg.wait_for_timeout(300)
        return c, pg
    DLG = 'dialog[open]'
    text = lambda pg, sel='main': pg.locator(sel).first.inner_text() if pg.locator(sel).count() else ''
    calls = lambda pg, fn='member_report': [r['args'] for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == fn]
    reports = lambda pg: pg.evaluate('window.__MOCK.reports || []')
    btn = lambda pg, name: pg.locator(DLG).get_by_role('button', name=name, exact=True)
    pink = lambda pg: [x.strip() for x in pg.locator(DLG + ' .btn.pink:visible').all_inner_texts()]
    def says(pg, name, *want, sel=DLG, no=(), ms=6000):
        end = time.time() + ms / 1000
        while True:
            now = text(pg, sel); ok = all(w in now for w in want) and not any(w in now for w in no)
            if ok or time.time() > end: break
            pg.wait_for_timeout(80)
        check(name, ok, now)
    def shot(pg, name):
        if SHOTS: pg.wait_for_timeout(200); pg.screenshot(path=f'{SHOTS}/{name}_{size}.png')
        w = pg.evaluate('document.documentElement.scrollWidth'); check(name + ': nothing runs off the side', w <= size, w)
    def menu(pg): pg.locator('main .sheetmenu > summary').last.click(); pg.wait_for_timeout(150)
    def items(pg): return [[y for y in x.split('\n') if y.strip()] for x in pg.locator('main .sheetmenu[open] [role=menuitem]').all_inner_texts()]
    def form(pg, who='Sam'):
        menu(pg); pg.locator('main .sheetmenu[open] button', has_text='Report ' + who).click(); pg.wait_for_selector(DLG + ' textarea')
    closed = lambda pg: pg.locator(DLG).count() == 0
    UNSENT = 'That didn’t work. Your report hasn’t gone yet. Check your connection and try again.'
    UNSURE = 'We don’t know if that worked. It’s probably your connection. Try once more.'
    LEFT = 'We don’t know if your report about Sam sent. You can send it again from “…” on their page.'
    RED = 'rgb(185, 28, 28)'
    LEFT_SENT = 'Your report’s gone to Familiar Strangers.'
    LEFT_UNSENT = 'Your report about Sam didn’t send. Try again from “…” on their page.'
    THANKS = 'Familiar Strangers has your report, and may get in touch if we need to know more.'
    ALSO = 'You can block Sam as well, so they can’t connect with you.'

    # ---------- the menu, the form, the thanks ----------
    c, pg = member(mock([CONN], sounds={ME: ON})); pg.evaluate(FAKE); before = text(pg); menu(pg)
    got = items(pg); check('the menu ends with Report, under Block, with its hint', [x[0] for x in got][-2:] == ['Block Sam', 'Report Sam'] and got[-1][1:] == ['Tell Familiar Strangers about a problem'], got)
    shot(pg, 'Personmenu'); pg.locator('main .sheetmenu[open] button', has_text='Report Sam').click(); pg.wait_for_selector(DLG + ' textarea')
    says(pg, 'the form', 'Report Sam', 'This goes to Familiar Strangers. Sam isn’t told.', 'If someone’s in danger, call your local emergency number first.')
    check('the four reasons, in the order drawn', pg.locator(DLG + ' .radiorow').all_inner_texts() == ['Messages or invites I don’t want', 'Rude, threatening or unsafe', 'Pretending to be someone else', 'Something else'])
    check('the first is picked', pg.locator(DLG + ' input:checked').evaluate_all('l => l.map(x => x.value)') == ['unwanted'])
    check('the reasons and the box have names', pg.locator(DLG + ' .reasons[role][aria-label="What’s wrong?"]').count() == 1 and pg.locator(DLG).get_by_role('textbox', name='What happened?').get_attribute('placeholder') == 'Where it was, and when, if you remember')
    check('Send is pink, Cancel is plain and first', pink(pg) == ['Send'] and [x.strip() for x in pg.locator(DLG + ' .btn').all_inner_texts()] == ['Cancel', 'Send'])
    check('the focus is on the picked reason', pg.evaluate("document.activeElement.value") == 'unwanted'); shot(pg, 'Reporting')
    pg.keyboard.press('Enter'); pg.wait_for_timeout(200); check('Enter on a reason sends nothing', not calls(pg) and not closed(pg))
    pg.keyboard.press('ArrowDown'); check('the arrows pick', pg.locator(DLG + ' input:checked').get_attribute('value') == 'unsafe')
    pg.keyboard.press('Tab'); check('Tab goes on to the box', pg.evaluate('document.activeElement.tagName') == 'TEXTAREA')
    pg.keyboard.type('  At Night Shift, on Friday  '); shot(pg, 'Reporting_filled')
    for _ in range(9): pg.keyboard.press('Tab')
    check('Tab stays in the form', pg.evaluate(f"document.activeElement === document.body || document.querySelector('{DLG}').contains(document.activeElement)"))
    pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').evaluate('e => { e.click(); e.click(); }'); pg.wait_for_timeout(150)
    check('while it goes: said on the button, and the words can’t change', btn(pg, 'Send').get_attribute('aria-busy') == 'true' and pg.locator('.reportform').evaluate('e => e.inert')); pg.evaluate("window.__release('member_report')")
    says(pg, 'the thanks', 'Thanks for telling us', THANKS, ALSO, no=['What happened?'])
    k = calls(pg); check('pressed twice: one call, as picked and typed', len(k) == 1 and {x: k[0][x] for x in ('p_member', 'p_reason', 'p_note')} == {'p_member': SAM, 'p_reason': 'unsafe', 'p_note': 'At Night Shift, on Friday'} and len(k[0]['p_id']) == 36, k)
    check('Block Sam is plain, Done is pink', pink(pg) == ['Done'] and [x.strip() for x in pg.locator(DLG + ' .btn').all_inner_texts()] == ['Block Sam', 'Done']); shot(pg, 'Reporting_thanks')
    btn(pg, 'Done').click(); pg.wait_for_timeout(300); check('Done is silent, with sound on', pg.evaluate(PLAYED) == 0, pg.evaluate(PLAYED))
    check('Done: back on their page, as it was', closed(pg) and pg.url.endswith('#/m/samito') and text(pg) == before, text(pg))
    check('and on the menu', pg.evaluate("document.activeElement.matches('main .sheetmenu > summary')"))
    pg.evaluate("document.dispatchEvent(new Event('visibilitychange'))")
    check('nothing about it is counted or written anywhere else', 'report' not in json.dumps(pg.evaluate("[window.__writes || [], (window.__rpcs || []).filter(r => r.fn !== 'member_report')]")).lower())
    form(pg); check('opened again: a new, empty form', pg.locator(DLG + ' textarea').input_value() == '' and pg.locator(DLG + ' input:checked').get_attribute('value') == 'unwanted')
    btn(pg, 'Send').click(); says(pg, 'no note is fine', 'Thanks for telling us'); k = calls(pg); check('another report, with its own id', len(reports(pg)) == 2 and k[0]['p_id'] != k[1]['p_id'] and k[1]['p_note'] == '', k); c.close()

    # left before Send: nothing goes
    c, pg = member(mock())
    for how in ('Escape', 'Cancel', 'Close'):
        form(pg); pg.keyboard.press('Escape') if how == 'Escape' else btn(pg, how).click(); pg.wait_for_timeout(250)
        check(f'{how}: closed, nothing sent, back on the menu', closed(pg) and not calls(pg) and pg.locator('.flash').count() == 0 and pg.evaluate("document.activeElement.matches('main .sheetmenu > summary')"))
    c.close()

    # ---------- with a block, both ways ----------
    c, pg = member(mock([CONN])); form(pg); btn(pg, 'Send').click(); says(pg, 'not connected or connected, Block is offered', ALSO); btn(pg, 'Block Sam').click()
    says(pg, 'Block Sam opens the block question', 'Block Sam?', 'You’ll be disconnected.', no=['Thanks']); check('and blocks nobody by itself', not calls(pg, 'member_block'))
    btn(pg, 'Block Sam').click(); says(pg, 'after the block, Report is offered', 'You’ve blocked Sam', 'Change your mind any time in')
    check('Report Sam too is plain, Done is pink', pink(pg) == ['Done'] and [x.strip() for x in pg.locator(DLG + ' .btn').all_inner_texts()] == ['Report Sam too', 'Done']); shot(pg, 'Blocking_done')
    btn(pg, 'Report Sam too').click(); pg.wait_for_selector(DLG + ' textarea'); says(pg, 'it opens the form', 'Report Sam', 'What happened?'.upper()); btn(pg, 'Send').click()
    says(pg, 'blocked already: the thanks don’t offer it', 'Thanks for telling us', THANKS, no=['block', 'Block']); check('only Done', [x.strip() for x in pg.locator(DLG + ' .btn').all_inner_texts()] == ['Done']); shot(pg, 'Reporting_thanks-blocked')
    pg.wait_for_timeout(500); btn(pg, 'Done').click(); pg.wait_for_timeout(300); check('Done: their page, with the block', closed(pg) and 'You’ve blocked Sam' in text(pg), text(pg)); c.close()
    c, pg = member(mock(blocks=[BLOCK])); menu(pg); check('someone you’ve blocked can be reported', [x[0] for x in items(pg)][-2:] == ['Unblock Sam', 'Report Sam'], items(pg)); shot(pg, 'Personmenu_blocked')
    pg.keyboard.press('Escape'); pg.reload(); pg.wait_for_selector('main .sheetmenu'); form(pg); btn(pg, 'Send').click(); says(pg, 'and blocking isn’t offered', 'Thanks for telling us', no=['block', 'Block']); c.close()
    c, pg = member(mock(), who=KIT); menu(pg); check('a page that shows only a name has it too', [x[0] for x in items(pg)] == ['Change the Ext ID', 'Block Kit', 'Report Kit'], items(pg)); shot(pg, 'Personmenu_nameonly')
    pg.keyboard.press('Escape'); pg.reload(); pg.wait_for_selector('main .sheetmenu'); form(pg, 'Kit'); btn(pg, 'Send').click(); says(pg, 'and sends it', 'Thanks for telling us'); check('about them', calls(pg)[-1]['p_member'] == KIT); c.close()

    # ---------- a send that doesn't go ----------
    NOTE = 'It started on Friday.\nThen again on Sunday.'
    def typed(pg): pg.locator(DLG + ' input[value=pretending]').check(); pg.locator(DLG + ' textarea').fill(NOTE)
    def kept(pg, name): check(name + ': the reason and every word are still there', pg.locator(DLG + ' input:checked').get_attribute('value') == 'pretending' and pg.locator(DLG + ' textarea').input_value() == NOTE and not pg.locator('.reportform').evaluate('e => e.inert'))
    REFUSED = "window.__rpcError={member_report:%s};"
    for name, init, words in (('no answer', QUICK + "window.__rpcFailIf=n=>n==='member_report';", UNSURE),
                              ('refused', REFUSED % "{code:'P0002',message:'no such member',status:400}", UNSENT),
                              ('the database doesn’t have it yet', REFUSED % "{code:'PGRST202',message:'Could not find the function public.member_report',status:404}", UNSENT)):
        c, pg = member(mock(), init=init); form(pg); typed(pg); btn(pg, 'Send').click()
        says(pg, name + ': says so, and stays', words, 'Report Sam', no=['Thanks']); kept(pg, name)
        check(name + ': beside the button, read out, and nothing in passing', pg.locator(DLG + ' form > [role=alert]:not([hidden]) + .btns').count() == 1 and pg.locator('.flash').count() == 0)
        check(name + ': in red', pg.locator(DLG + ' form > [role=alert]').evaluate('e => getComputedStyle(e).color') == RED)
        check(name + ': the focus stays on Send', pg.evaluate('document.activeElement.textContent') == 'Send'); shot(pg, 'Reporting_' + ('unsure' if words == UNSURE else 'failed'))
        pg.evaluate('window.__rpcFailIf=null;window.__rpcError=null'); btn(pg, 'Send').click(); says(pg, name + ': Send again', 'Thanks for telling us')
        check(name + ': every try is the same report', len({x['p_id'] for x in calls(pg)}) == 1 and len(calls(pg)) > 1 and [(r['reason'], r['note']) for r in reports(pg)] == [('pretending', NOTE)], calls(pg)); c.close()
    c, pg = member(mock(), init=REFUSED % "{code:'P0002',message:'no such member',status:400}"); form(pg); typed(pg); btn(pg, 'Send').click(); says(pg, 'after a failure', UNSENT)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300); check('it can be left, with nothing more said', closed(pg) and pg.locator('.flash').count() == 0); c.close()
    # an answer that got lost: the report is there once
    c, pg = member(mock(), init=STALL); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:1}'); btn(pg, 'Send').click(); says(pg, 'the first answer was lost: tried again by itself', 'Thanks for telling us')
    check('and it’s one report', len(calls(pg)) == 2 and len(reports(pg)) == 1, calls(pg)); c.close()
    # a call that never answers has an end, and can be left before it
    c, pg = member(mock(), init=STALL); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').click(); says(pg, 'no answer ever: the wait has an end', UNSURE); kept(pg, 'no answer ever'); c.close()
    for how in ('Escape', 'Cancel', 'Close'):
        c, pg = member(mock()); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').click(); pg.wait_for_timeout(120)
        pg.keyboard.press('Escape') if how == 'Escape' else btn(pg, how).click(); pg.wait_for_timeout(200); check(f'left while it’s on its way, {how}', closed(pg) and pg.locator('.flash').count() == 0)
        pg.evaluate("window.__release('member_report')"); says(pg, 'it had gone: said in passing', LEFT_SENT, sel='.flash'); check('and no pop-up opens', closed(pg))
        if how == 'Escape': shot(pg, 'Reporting_left-sent')
        c.close()
    c, pg = member(mock(), init=STALL); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').click(); pg.wait_for_timeout(100); pg.keyboard.press('Escape')
    says(pg, 'left, and no answer came: that isn’t known, in passing', LEFT, sel='.flash', no=['Try once more', THANKS]); shot(pg, 'Reporting_left-unsure'); c.close()
    c, pg = member(mock(), init=REFUSED % "{code:'P0002',message:'no such member',status:400}"); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').click(); pg.wait_for_timeout(100); pg.keyboard.press('Escape'); pg.wait_for_timeout(200); pg.evaluate("window.__release('member_report')")
    says(pg, 'left, and it didn’t send: in passing, and where to try again', LEFT_UNSENT, sel='.flash', no=[UNSENT]); check('that one is red', pg.locator('.flash').evaluate('e => getComputedStyle(e).backgroundColor') == RED); shot(pg, 'Reporting_left-failed'); c.close()
    # changed since the last try: a new report, or the new words would be lost under the first one's id
    for name, change, want in (('the note', lambda pg: pg.locator(DLG + ' textarea').fill('Again today'), ('pretending', 'Again today')), ('the reason', lambda pg: pg.locator(DLG + ' input[value=unsafe]').check(), ('unsafe', NOTE)),
                               ('only a space at the end', lambda pg: pg.locator(DLG + ' textarea').fill(NOTE + ' '), None)):
        c, pg = member(mock(), init=STALL); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').click(); says(pg, 'the first try landed, and nobody knows', UNSURE)
        change(pg); pg.evaluate("window.__release('member_report')"); btn(pg, 'Send').click(); says(pg, name + ' changed, sent again', 'Thanks for telling us')
        check(name + (' changed: a new id, and the new words are kept' if want else ': the same report'), [(r['reason'], r['note']) for r in reports(pg)] == [('pretending', NOTE)] + ([want] if want else []) and len({x['p_id'] for x in calls(pg)}) == (2 if want else 1), (reports(pg), calls(pg))); c.close()
    # the box stops where the database does
    c, pg = member(mock()); form(pg); box = pg.locator(DLG + ' textarea'); box.fill('x' * 1999); box.press('End'); pg.keyboard.type('yz'); check('the box stops at 2,000', box.input_value() == 'x' * 1999 + 'y', len(box.input_value()))
    btn(pg, 'Send').click(); says(pg, 'and that fits', 'Thanks for telling us'); c.close()

    # ---------- the member who opened it goes ----------
    # signed out from another tab, or another member in their place: it closes, the words go, nothing more is sent or said
    OUT = "window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"
    IN = "window.__MOCK.session = {user: {id: 'u9', email: 'ann@post.example'}}; window.__authCb('SIGNED_IN', window.__MOCK.session);"
    LEAVES = (('signed out in another tab', OUT), ('another member signed in', IN), ('signed out, then another member signed in', OUT + IN))
    gone = lambda pg: closed(pg) and pg.evaluate("[...document.querySelectorAll('textarea')].every(x => !x.value.includes('Friday'))") and pg.locator('.flash').count() == 0
    for how, js in LEAVES:
        c, pg = member(mock([CONN])); form(pg); typed(pg); pg.evaluate(js); pg.wait_for_timeout(500); check(how + ': the form and its words go', gone(pg) and not calls(pg), text(pg, DLG)); c.close()
        c, pg = member(mock([CONN]), init="window.__dbTiming={pauseMs:700,limitMs:1500};window.__rpcFailIf=n=>n==='member_report';"); form(pg); typed(pg); btn(pg, 'Send').click(); pg.wait_for_timeout(100); pg.evaluate(js + 'window.__rpcFailIf=null;'); pg.wait_for_timeout(1500)
        check(how + ' between two tries: not tried again, and nothing said', gone(pg) and len(calls(pg)) == 1 and not reports(pg), (len(calls(pg)), reports(pg), text(pg, '.flash'), text(pg, DLG))); c.close()
        c, pg = member(mock([CONN])); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').click(); pg.wait_for_timeout(120); pg.evaluate(js); pg.wait_for_timeout(300); pg.evaluate("window.__release('member_report')"); pg.wait_for_timeout(400)
        check(how + ' while it’s on its way: closed, and nothing said', gone(pg) and len(calls(pg)) == 1, (text(pg, '.flash'), text(pg, DLG))); c.close()
        c, pg = member(mock([CONN])); form(pg); typed(pg); pg.evaluate('window.__hold={member_report:true}'); btn(pg, 'Send').click(); pg.wait_for_timeout(120); pg.keyboard.press('Escape'); pg.wait_for_timeout(200); pg.evaluate(js); pg.evaluate("window.__release('member_report')"); pg.wait_for_timeout(400)
        check(how + ', and it was left before: nothing said', gone(pg), text(pg, '.flash')); c.close()
        c, pg = member(mock([CONN])); form(pg); btn(pg, 'Send').click(); says(pg, 'the thanks', 'Thanks for telling us'); pg.evaluate(js); pg.wait_for_timeout(500); check(how + ': the thanks go', gone(pg), text(pg, DLG)); c.close()
    c, pg = member(mock([CONN])); form(pg); typed(pg); pg.evaluate("window.__authCb('TOKEN_REFRESHED', window.__MOCK.session); window.__authCb('SIGNED_IN', window.__MOCK.session)"); pg.wait_for_timeout(400); check('the same member’s sign-in renewed: the form stays', not closed(pg)); kept(pg, 'renewed'); c.close()

    # ---------- a double tap on Report ----------
    def twice(pg, x, y, ms=100): pg.mouse.click(x, y); pg.wait_for_timeout(ms); pg.mouse.click(x, y); pg.wait_for_timeout(500)
    for tall in (667, 780, 844, 900) if size == 390 else (900,):
        for across in (.3, .5, .75, .85, .95):
            c, pg = member(mock([CONN])); pg.set_viewport_size({'width': size, 'height': tall}); menu(pg); box = pg.locator('main .sheetmenu[open] button', has_text='Report Sam').bounding_box()
            twice(pg, box['x'] + box['width'] * across, box['y'] + box['height'] / 2); check(f'a double tap {across} across, {tall} high: the form is open and nothing went', not calls(pg) and 'Report Sam' in text(pg, DLG), (calls(pg), text(pg, DLG)))
            if across == .95 and btn(pg, 'Send').count(): btn(pg, 'Send').click(); says(pg, 'and Send works after', 'Thanks for telling us')
            c.close()
    c, pg = member(mock([CONN])); menu(pg); pg.locator('main .sheetmenu[open] button', has_text='Report Sam').press('Enter'); btn(pg, 'Send').press('Enter'); says(pg, 'the keyboard works at once', 'Thanks for telling us', ms=400); c.close()
    c, pg = member(mock([CONN])); menu(pg); pg.evaluate("[...document.querySelectorAll('main .sheetmenu [role=menuitem]')].pop().click(); document.querySelector('dialog[open] [type=submit]').click()"); says(pg, 'and so does a screen reader’s press', 'Thanks for telling us', ms=1000); c.close()

    # ---------- the words, in all three ----------
    lang = {f: {k: v for k, v in json.load(open(f'docs/app/i18n/{f}.json')).items() if k.startswith('report.')} for f in ('en', 'ja', 'es-419')}
    check('the same lines in each language', len({tuple(sorted(x)) for x in lang.values()}) == 1 and len(lang['en']) > 15)
    b.close()
print('errors:', errs)
