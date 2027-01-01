# Blocking a person (new-look 58 part 2): Block in the menu on a person's page, connected or not; the question, and what
# is said after; the page of someone you've blocked, Unblock and Undo; the card, for the one who blocked and for the one
# who can't connect; an introduction to someone you've blocked; People you've blocked, from Contacts and from Settings;
# and every Connect and Add to contacts button's answer for both sides. For each, what's said when it can't be read or sent.
# Usage: python3 tools/block_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
# FS_SHOTS=<folder> also saves each state's picture there, named after its drawing.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, re, sys, datetime
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
CODE = '00000000-0000-4000-8000-00000000c0de'
ME, SAM, LEE = 'u1', '00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-0000000000a3'
NOW = datetime.datetime.now(datetime.timezone.utc)
def ago(**d): return (NOW - datetime.timedelta(**d)).isoformat()
MON = 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split()
def short(iso): d = datetime.datetime.fromisoformat(iso).astimezone(); return f'{d.day} {MON[d.month-1]}' + ('' if d.year == datetime.date.today().year else f' {d.year}')
SINCE = ago(days=9)
LINK = f'{BASE}/app/card.html?h=samito&k={CODE}'
CARD = {'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito', 'roles': 'Sound engineer', 'city': 'Auckland', 'member': True}
QUICK = 'window.__dbTiming={pauseMs:5,limitMs:1500};'
def fails(fn): return QUICK + f"window.__rpcFailIf = n => n === '{fn}' && !window.__mend;"
def mock(**kw):
    people = [{'id': ME, 'handle': 'tim', 'first_name': 'Tim', 'last_name': 'B', 'code': 't'},
              {'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito', 'roles': 'Sound engineer', 'company': 'Night Shift', 'city': 'Auckland', 'searchable': True},
              {'id': LEE, 'handle': 'leepark', 'first_name': 'Lee', 'last_name': 'Park', 'roles': 'Producer', 'city': 'Busan', 'searchable': True}]
    m = {'session': {'user': {'id': ME, 'email': 'tim@post.example'}},
         'tables': {'profiles': people, 'profile_private': [{'id': ME}], 'businesses': [], 'business_members': [], 'work_emails': [], 'connections': kw.pop('conns', [])},
         'rpc': {'public_card': CARD, 'am_i_approved': True, 'am_i_admin': False, 'my_signup': None, 'my_card_token': 't', 'my_intros': []}}
    m['tables'].update(kw.pop('tables', {})); m['rpc'].update(kw.pop('rpc', {})); m.update(kw); return m
def conn(who=SAM, mine=True, status='pending', source='scan', at=None):
    return {'id': 'c-' + who, 'requester': ME if mine else who, 'addressee': who if mine else ME, 'status': status, 'source': source, 'created_at': at or ago(days=2), **({'accepted_at': at or ago(days=2)} if status == 'accepted' else {})}
def blocked(who=SAM, at=SINCE): return {'member': who, 'blocked_at': at}
INTRO = {'id': 'i1', 'other': {'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}, 'by': {'id': LEE, 'first_name': 'Lee', 'last_name': 'Park'}, 'note': 'You two should talk.'}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:600]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def opened(m, url, wait, init=''):
        c = b.new_context(viewport={'width': size, 'height': 900})
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.goto(url if url.startswith('http') else BASE + '/app/' + url)
        try: pg.wait_for_selector(wait, timeout=15000)
        except Exception: errs.append('never opened: ' + url); print('FAIL never opened', pg.url, pg.locator('body').inner_text()[:300])
        pg.wait_for_timeout(350); return c, pg
    card = lambda m, init='': opened(m, LINK, '.scancard', init)
    member = lambda m, who='samito', init='': opened(m, '#/m/' + who, 'main .card.pinned', init)
    text = lambda pg, sel='main': pg.locator(sel).first.inner_text() if pg.locator(sel).count() else ''
    calls = lambda pg, fn: [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == fn]
    btn = lambda pg, name: pg.get_by_role('button', name=name, exact=True)
    link = lambda pg, name: pg.get_by_role('link', name=name, exact=True)
    at = lambda pg: pg.evaluate("(e => e === document.body ? 'BODY' : e.tagName + ' ' + (e.innerText || '').replace(/\\s+/g, ' ').trim())(document.activeElement)")
    def until(pg, js, ms=6000):
        for _ in range(ms // 100):
            if pg.evaluate(js): return True
            pg.wait_for_timeout(100)
        return False
    def says(pg, name, *want, sel='main', no=()):
        ok = until(pg, f"(() => {{ const m = (document.querySelector({json.dumps(sel)}) || {{}}).innerText || ''; return {json.dumps(list(want))}.every(w => m.includes(w)) && !{json.dumps(list(no))}.some(w => m.includes(w)); }})()")
        check(name, ok, text(pg, sel))
    def shot(pg, name):
        if SHOTS: pg.wait_for_timeout(200); pg.screenshot(path=f'{SHOTS}/{name}_{size}.png', full_page=pg.locator('dialog[open]').count() == 0)
        w = pg.evaluate('document.documentElement.scrollWidth'); check(name + ': nothing runs off the side', w <= size, w)
    def menu(pg): pg.locator('main .sheetmenu > summary').last.click(); pg.wait_for_timeout(200)
    def agree(pg): pg.wait_for_timeout(500); pg.locator('dialog[open]').get_by_role('button', name='Block Sam', exact=True).click()   # on a computer it's where the menu's line was, and a double tap there does nothing
    def item(pg, label): return pg.locator('main .sheetmenu[open] button', has_text=label)
    def lands(pg, name, want): pg.wait_for_timeout(250); check(name, want in at(pg), at(pg))
    def intro(init='', **kw):   # an introduction, read before you blocked them on another device: Connect is there, and the press says so
        c, pg = opened(mock(rpc={'intros_for_me': [INTRO]}, **kw), '#/contacts', '.introacts', init)
        pg.evaluate(f"window.__MOCK.blocks = [{{member:'{SAM}',blocked_at:'{SINCE}'}}]"); return c, pg
    BLOCKED = 'You’ve blocked Sam'; BUSY = 'Sam isn’t available to connect.'
    NEVER = ('Sent', 'Requested', 'Request sent', 'Saved')

    ONE = 'Loud Cousins isn’t blocked, just Sam. It can still invite you to events. Sam’s name might be on the invite, but not their note. To stop the invites, use “Remove me” in Settings.'
    # ---------- Block, in the menu: connected ----------
    work = {'work_emails': [{'id': 'w1', 'profile_id': SAM, 'business_id': 'b1', 'email': 's@biz.example'}], 'businesses': [{'id': 'b1', 'name': 'Loud Cousins', 'handle': 'loud'}]}
    wrpc = {'member_work': [{'id': 'w1', 'business_id': 'b1', 'name': 'Loud Cousins', 'handle': 'loud'}]}
    joined = lambda **k: mock(conns=[conn(status='accepted')], tables=work, rpc=wrpc, **k)
    c, pg = member(joined(shared=[{'kind': 'board', 'name': 'SYNC'}, {'kind': 'team', 'name': 'Loud Cousins'}])); menu(pg)
    says(pg, 'the menu has Block, and what it does', 'Block Sam', 'Sam can’t connect with you', sel='main .sheetmenu[open]')
    order = [t.split('\n')[0] for t in pg.locator('main .sheetmenu[open] button').all_inner_texts()]
    check('Block comes after Disconnect', 'Block Sam' in order and any('Disconnect' in x for x in order[:order.index('Block Sam')]), order)
    shot(pg, 'Personmenu')
    item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
    says(pg, 'the question', 'Block Sam?', 'You’ll be disconnected. Sam isn’t told.', 'Sam can’t connect with you, add you to their own lists, introduce you or invite you to a board. If Sam tries to connect, it says you aren’t available.',
         'You’re both on the SYNC board. You’ll still see each other there.', 'You’re both on the Loud Cousins team. You’ll still see each other there.', 'Loud Cousins isn’t blocked, just Sam. It can still invite you to events. Sam’s name might be on the invite, but not their note. To stop the invites, use “Remove me” in Settings.', sel='dialog[open]')
    lines = [x.split('.')[0] for x in pg.locator('dialog[open] .say li:visible').all_inner_texts()]
    check('in the order drawn', [x[:16] for x in lines] == ['You’ll be discon', 'Sam can’t connec', 'You’re both on t', 'You’re both on t', 'Loud Cousins isn'], lines)
    check('the place’s name is bold', pg.locator('dialog[open] .say strong').all_inner_texts() == ['SYNC', 'Loud Cousins'])
    check('it asks about the right person', [r['args'] for r in calls(pg, 'block_question')] == [{'p_member': SAM}], calls(pg, 'block_question'))
    check('the question has the focus', pg.evaluate("document.querySelector('dialog[open]').contains(document.activeElement)"), at(pg))
    shot(pg, 'Blocking_ask')
    for _ in range(8): pg.keyboard.press('Tab')
    check('Tab stays in the question', pg.evaluate("document.activeElement === document.body || document.querySelector('dialog[open]').contains(document.activeElement)"), at(pg))
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape closes it and blocks nobody', pg.locator('dialog[open]').count() == 0 and not calls(pg, 'member_block'))
    check('Escape gives the focus back to the menu', pg.evaluate("document.activeElement.matches('main .sheetmenu > summary')"), at(pg))
    menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
    pg.evaluate('window.__hold={member_block:true}')
    yes = pg.locator('dialog[open]').get_by_role('button', name='Block Sam', exact=True)
    yes.evaluate('e => { e.click(); e.click(); }'); pg.wait_for_timeout(200); pg.evaluate("window.__release('member_block')")
    says(pg, 'after it: what happened, as drawn', BLOCKED, 'Change your mind any time in Contacts › Filter › People you’ve blocked.', sel='dialog[open]', no=['You’re both on'])
    check('pressed twice: one call', len(calls(pg, 'member_block')) == 1, calls(pg, 'member_block'))
    check('it asks for the right person', calls(pg, 'member_block')[0]['args'] == {'p_member': SAM})
    shot(pg, 'Blocking_done')
    pg.locator('dialog[open]').get_by_role('link', name=re.compile('People you’ve blocked')).click(); pg.wait_for_selector('.blockslist')
    says(pg, 'the link opens the list, with Sam in it', 'People you’ve blocked', 'Sam Ito', 'Blocked ' + short(NOW.isoformat()))
    check('no dialog is left open', pg.locator('dialog[open]').count() == 0)
    back = pg.locator('main .backlink'); check('Back is to Sam, whose page it was', back.inner_text().strip() == 'Sam Ito', back.inner_text()); shot(pg, 'Blockedlist_fromperson')
    back.click(); says(pg, 'and goes there', BLOCKED, 'Since'); c.close()
    c, pg = opened(mock(blocks=[blocked()]), '#/contacts/blocked/' + SAM, 'main .card', fails('my_blocks')); back = pg.locator('main .backlink')
    check('the list can’t be read: Back all the same', back.inner_text().strip() == 'Back' and back.get_attribute('href') == '#/m/' + SAM, back.inner_text()); c.close()
    c, pg = member(mock()); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
    says(pg, 'not connected: no word of disconnecting, no business', 'Sam isn’t told.', sel='dialog[open]', no=['disconnected', 'Remove me', 'You’re both on'])
    agree(pg)
    says(pg, 'nothing shared: the same after it', BLOCKED, 'Change your mind', sel='dialog[open]', no=['You’re both on'])
    pg.wait_for_timeout(500); btn(pg, 'Done').click(); check('Done opens Contacts', until(pg, "location.hash === '#/contacts'"), pg.url); c.close()
    # the places can't be read, or are slow: the question is there without them, and blocks all the same
    SYNC = [{'kind': 'board', 'name': 'SYNC'}]
    for init, name in ((fails('block_question'), 'the places can’t be read'), ('window.__hold={block_question:true};', 'the places are slow')):
        c, pg = member(joined(shared=SYNC), init=init); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
        says(pg, name + ': the question without them', 'Block Sam?', 'Sam can’t connect with you', 'Loud Cousins isn’t blocked', sel='dialog[open]', no=['You’re both on', 'Something'])
        if 'slow' in name:
            check('nothing has come yet', len(calls(pg, 'block_question')) == 1); pg.evaluate("window.__release('block_question')")
            says(pg, 'they go in when they come', 'You’re both on the SYNC board.', sel='dialog[open]')
            pg.keyboard.press('Escape'); pg.wait_for_timeout(300); pg.evaluate('window.__hold={block_question:true}'); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
        agree(pg)
        says(pg, name + ': blocked', BLOCKED, 'Change your mind', sel='dialog[open]')
        if 'slow' in name:
            pg.evaluate("window.__release('block_question')"); pg.wait_for_timeout(300); check('one that comes too late changes nothing', 'You’re both on' not in text(pg, 'dialog[open]') and BLOCKED in text(pg, 'dialog[open]'))
        c.close()
    c, pg = member(mock(), init=fails('member_block')); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
    agree(pg); pg.wait_for_selector('dialog[open] [role=alert]:not([hidden])', timeout=9000)
    check('a block that didn’t go through says so, and keeps the question', 'Block Sam?' in text(pg, 'dialog[open]') and BLOCKED not in text(pg, 'dialog[open]'), text(pg, 'dialog[open]'))
    pg.evaluate('window.__mend=true'); agree(pg)
    says(pg, 'pressed again: blocked', BLOCKED, sel='dialog[open]'); c.close()

    # the businesses they work with, as the database gives them: two by name, more without, none at all
    biz = lambda *n: {'shared': [], 'businesses': [{'id': 'b' + str(i), 'name': x, 'handle': 'h' + str(i)} for i, x in enumerate(n)]}
    REST = ' They can still invite you to events. Sam’s name might be on the invite, but not their note. To stop the invites, use “Remove me” in Settings.'
    for q, want, no in ((biz('Loud Cousins', 'Night Shift'), 'Loud Cousins and Night Shift aren’t blocked, just Sam.' + REST, 'The businesses'), (biz('A', 'B', 'C'), 'The businesses Sam works with aren’t blocked, just Sam.' + REST, 'Loud Cousins'), (biz(), 'introduce you', 'blocked, just'), (biz('Loud Cousins'), ONE, 'aren’t blocked')):
        c, pg = member(mock(conns=[conn(status='accepted')], tables=work, rpc={**wrpc, 'block_question': q})); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
        says(pg, f"{len(q['businesses'])} businesses", want, sel='dialog[open]', no=[no]); shot(pg, f"Blocking_{len(q['businesses'])}businesses"); c.close()

    # ---------- a call that never answers: the pop-ups can always be left ----------
    STALL = "window.__dbTiming={pauseMs:5,limitMs:700,tries:2};"
    c, pg = member(mock(conns=[conn(status='accepted')]), init=STALL); pg.evaluate("window.__hold={member_block:true}"); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
    agree(pg); pg.wait_for_timeout(150); pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    check('the question can be left while it waits: Escape', pg.locator('dialog[open]').count() == 0); pg.evaluate("window.__release('member_block')")
    says(pg, 'it had gone through: their page says so', BLOCKED, 'Since'); check('and nothing opens over it', pg.locator('dialog[open]').count() == 0); c.close()
    c, pg = member(mock(conns=[conn(status='accepted')]), init=STALL); pg.evaluate("window.__hold={member_block:true}"); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]')
    agree(pg); says(pg, 'and a wait has an end: no answer came, but it had gone through', BLOCKED, 'Change your mind', sel='dialog[open]'); c.close()
    for how in ('Escape', 'Cancel'):
        c, pg = intro(STALL)
        pg.evaluate("window.__hold={member_unblock:true}"); pg.locator('.introacts .btn').click(); pg.wait_for_selector('dialog[open]'); btn(pg, 'Unblock and connect').click(); pg.wait_for_timeout(100)
        pg.keyboard.press('Escape') if how == 'Escape' else pg.locator('dialog[open]').get_by_role('button', name='Cancel', exact=True).click()
        pg.wait_for_timeout(200); check(f'Unblock and connect can be left while it waits: {how}', pg.locator('dialog[open]').count() == 0)
        pg.evaluate("window.__release('member_unblock')"); pg.wait_for_timeout(600); check('and no request goes after that', len(calls(pg, 'connect_request')) == 1, calls(pg, 'connect_request')); c.close()
    # and what became of the unblock is said in passing, then the page is as things are
    FOUND = {'find_member': [{'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}]}
    def search(pg): pg.locator('.dt-searchwrap input').fill('samito'); pg.wait_for_selector('.found .btn')
    def found(pg, name): return pg.locator('.found').get_by_role('button', name=name, exact=True)
    def meanwhile(pg): pg.evaluate(f"window.__MOCK.blocks = [{{member:'{SAM}',blocked_at:'{SINCE}'}}]")
    def fromsearch(): c, pg = opened(mock(rpc=FOUND), '#/contacts', '.dt', STALL); search(pg); meanwhile(pg); return c, pg, lambda: found(pg, 'Connect')
    def frompage(): c, pg = member(mock(), init=STALL); meanwhile(pg); return c, pg, lambda: btn(pg, 'Ask to connect')
    def fromintro(): c, pg = intro(STALL); return c, pg, lambda: pg.locator('.introacts .btn')
    def fromdir():
        c, pg = opened(mock(), '#/contacts/everyone', '.dt [data-act=connect]', STALL); meanwhile(pg)
        def go(): pg.locator(f'.dt [data-id="{SAM}"] [data-act=connect]').click(); pg.wait_for_selector('dialog[open]'); return pg.locator('dialog[open] button[type=submit]')
        return c, pg, go
    LEFT = 'We don’t know if that worked. It’s probably your connection.'
    for where, start, sel in (('their page', frompage, 'main'), ('an introduction', fromintro, '.introacts'), ('Contacts’ search', fromsearch, '.found'), ('the directory', fromdir, f'.dt [data-id="{SAM}"]')):
        for how in ('it had gone through', 'nobody knows, and it hadn’t', 'it hadn’t'):
            c, pg, press = start(); press().click(); pg.wait_for_selector('dialog[open] h2:text-is("You’ve blocked Sam")'); pg.evaluate("window.__hold={member_unblock:true}")
            if 'hadn' in how: pg.evaluate("window.__rpcFailIf = n => n === 'member_unblock' || (n === 'my_blocks' && window.__deaf); window.__deaf = " + str('nobody' in how).lower())
            if where == 'their page': pg.wait_for_timeout(500)   # on a computer Cancel is where their page's button was, and a double tap there does nothing
            btn(pg, 'Unblock and connect').click(); pg.wait_for_timeout(60); pg.locator('dialog[open]').get_by_role('button', name='Cancel', exact=True).click(); pg.wait_for_timeout(60)
            if 'hadn' not in how: pg.evaluate("window.__release('member_unblock')")
            else: pg.evaluate("window.__hold = {}")
            name = f'{where}, Unblock and connect cancelled on its way, {how}'
            if how == 'it hadn’t': pg.wait_for_timeout(2200); check(name + ': nothing said', pg.locator('.flash').count() == 0, pg.locator('.flash').all_inner_texts())
            elif 'nobody' in how:
                got = until(pg, f"[...document.querySelectorAll('.flash')].some(f => f.innerText === {json.dumps(LEFT)})"); pg.evaluate('window.__deaf = false'); check(name + ': says that', got)
                if where == 'their page' and btn(pg, 'Try again').count(): btn(pg, 'Try again').click()
                if where == 'their page': says(pg, 'the page shows the block, once it can look', BLOCKED)
                if where == 'the directory': check('browsing leaves out someone blocked, once it can look', until(pg, f"!document.querySelector({json.dumps(sel)})"))
            else:
                check(name + ': says so', until(pg, "[...document.querySelectorAll('.flash')].some(f => f.innerText === 'Sam’s unblocked.')"), pg.locator('.flash').all_inner_texts())
                says(pg, 'and Connect is there', 'Ask to connect' if where == 'their page' else 'Connect', sel=sel, no=[BLOCKED]); check('no request went', not [r for r in calls(pg, 'connect_request')][1:]);
                if where == 'their page': shot(pg, 'Unblockconnect_left')
            c.close()
    c, pg = intro(STALL)
    pg.locator('.introacts .btn').click(); pg.wait_for_selector('dialog[open]'); pg.evaluate("window.__hold={connect_request:true}"); btn(pg, 'Unblock and connect').click()
    says(pg, 'the request’s answer never comes, and it had landed: sent', 'Request sent', sel='.introacts'); check('and the pop-up has closed', pg.locator('dialog[open]').count() == 0); c.close()

    # ---------- the page of someone you've blocked ----------
    c, pg = member(mock(blocks=[blocked()]))
    says(pg, 'their page says so', BLOCKED, f'Since {short(SINCE)}. Sam can’t connect with you, and isn’t told.', 'Contact details show once you’re connected.')
    check('no Ask to connect, no Save to contacts', btn(pg, 'Ask to connect').count() == 0 and pg.locator('.savecontact').count() == 0)
    shot(pg, 'Notconnected_blocked'); menu(pg); says(pg, 'the menu has Unblock in Block’s place', 'Unblock Sam', 'Sam isn’t told', sel='main .sheetmenu[open]', no=['Block Sam'])
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    btn(pg, 'Unblock').click()
    says(pg, 'Unblock', 'Unblocked', 'You aren’t connected, and Sam isn’t told.', 'Ask to connect', 'Undo', no=[BLOCKED])
    lands(pg, 'the answer has the focus', 'Unblocked'); shot(pg, 'Notconnected_unblocked')
    btn(pg, 'Undo').click(); says(pg, 'Undo blocks again', BLOCKED, 'Unblock')
    check('without asking', pg.locator('dialog[open]').count() == 0 and len(calls(pg, 'member_block')) == 1)
    btn(pg, 'Unblock').click(); btn(pg, 'Ask to connect').click(); pg.wait_for_selector('.askbox .btn'); pg.wait_for_timeout(300)
    check('Ask to connect sends a request', len(calls(pg, 'connect_request')) == 1 and 'You asked to connect on' in text(pg), text(pg)); c.close()
    c, pg = member(mock(blocks=[blocked()]), init=fails('member_unblock')); btn(pg, 'Unblock').click(); pg.wait_for_selector('.blockbox .notdone', timeout=9000)
    check('an unblock that didn’t go through: still blocked', BLOCKED in text(pg) and 'Unblocked' not in text(pg), text(pg)); lands(pg, 'and the button keeps the focus', 'Unblock'); c.close()
    c, pg = member(mock(blocks=[blocked()]), init=fails('member_unblock')); menu(pg); item(pg, 'Unblock Sam').click(); pg.wait_for_selector('.blockbox .notdone', timeout=9000); pg.wait_for_timeout(200)
    check('the menu’s Unblock that didn’t go through: the menu’s button has the focus', pg.evaluate("document.activeElement.matches('main .sheetmenu > summary')"), at(pg)); c.close()
    c, pg = member(mock(blocks=[blocked()]), init=fails('my_blocks'))
    says(pg, 'blocks that can’t be read: couldn’t connect, and no guess', 'Try again', no=[BLOCKED, 'isn’t available'])
    pg.evaluate('window.__mend=true'); btn(pg, 'Try again').click(); says(pg, 'Try again', BLOCKED); c.close()
    c, pg = member(mock(blocks=[blocked()], tables={'profiles': [{'id': ME, 'handle': 'tim', 'first_name': 'Tim', 'last_name': 'B'}]}, names=[{'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}]), who=SAM)
    says(pg, 'a page with only their name says so too', 'Sam Ito', BLOCKED, 'Unblock', 'Contact details show once you’re connected.'); shot(pg, 'Notconnected_blocked-nameonly'); check('and offers no Ask to connect', btn(pg, 'Ask to connect').count() == 0); c.close()
    # the other side sees what a disconnect leaves
    c, pg = member(mock(blockedBy=[SAM]))
    check('to the one who’s blocked: Ask to connect, as ever', btn(pg, 'Ask to connect').count() == 1 and 'block' not in text(pg).lower(), text(pg))
    btn(pg, 'Ask to connect').click(); says(pg, 'pressed: not available', BUSY, no=NEVER); check('Ask to connect has gone', btn(pg, 'Ask to connect').count() == 0)
    lands(pg, 'and that has the focus', BUSY); shot(pg, 'Unavailable_page'); c.close()
    c, pg = member(mock(blockedBy=[SAM])); pg.locator('.savecontact').click(); pg.wait_for_selector('.flash')
    check('Add to contacts: not available, never saved', 'Sam isn’t available.' in text(pg, '.flash') and pg.locator('.savecontact').count() == 1, text(pg, '.flash')); c.close()
    c, pg = member(mock(), init=fails('connect_request')); btn(pg, 'Ask to connect').click(); pg.wait_for_selector('.flash, dialog[open]', timeout=9000)
    check('a request that didn’t send never says unavailable', 'available' not in text(pg, 'body') and BLOCKED not in text(pg, 'body'), text(pg, 'body')[-300:]); c.close()

    # ---------- the card ----------
    c, pg = card(mock(blocks=[blocked()]))
    says(pg, 'the card of someone you’ve blocked', 'Sam Ito', BLOCKED, 'Unblock Sam if you want to connect. Sam gets asked too, and isn’t told about the block.', 'Unblock and connect', 'Save to my phone')
    check('no Connect beside it', pg.locator('.connect').count() == 0); shot(pg, 'Scancard_blocked')
    btn(pg, 'Unblock and connect').evaluate('e => { e.click(); e.click(); }')
    says(pg, 'unblocked and asked', 'Sent', 'Sam’s unblocked, and we’ve asked Sam to connect. You’re connected as soon as Sam accepts.', 'Save to my phone', no=[BLOCKED])
    check('pressed twice: unblocked once, asked once', len(calls(pg, 'member_unblock')) == 1 and len(calls(pg, 'ask_by_card')) == 1)
    lands(pg, 'the answer has the focus', 'Sent'); shot(pg, 'Scancard_blocked-after'); c.close()
    # two people of one name, both blocked: the card's is unblocked, by id, and the list of blocks isn't read for it
    twin = '00000000-0000-4000-8000-0000000000a4'
    c, pg = card(mock(blocks=[blocked(twin), blocked()], names=[{'id': twin, 'handle': 'samtwo', 'first_name': 'Sam', 'last_name': 'Ito'}])); btn(pg, 'Unblock and connect').click()
    says(pg, 'two blocked people with one name: unblocked and asked', 'Sam’s unblocked, and we’ve asked')
    check('only the one whose card it is', [r['args'] for r in calls(pg, 'member_unblock')] == [{'p_member': SAM}] and not calls(pg, 'my_blocks'), calls(pg, 'member_unblock')); c.close()
    # Connect was the press that said so, which doesn't say whom: that's read when the button is pressed
    c, pg = card(mock(blocks=[blocked()]), fails('card_state')); pg.locator('.connect').click(); btn(pg, 'Unblock and connect').click()
    says(pg, 'whom can’t be read: still blocked, and says so', BLOCKED, 'That didn’t send. It’s probably your connection. Press Unblock and connect again.', no=['unblocked'])
    check('nobody was unblocked or asked again', not calls(pg, 'member_unblock') and len(calls(pg, 'ask_by_card')) == 1); lands(pg, 'and the button keeps the focus', 'Unblock and connect')
    pg.evaluate('window.__mend=true'); btn(pg, 'Unblock and connect').click(); says(pg, 'pressed again: unblocked and asked', 'Sam’s unblocked, and we’ve asked')
    check('the right person', [r['args'] for r in calls(pg, 'member_unblock')] == [{'p_member': SAM}]); c.close()
    for fn, name in (('member_unblock', 'the unblock doesn’t go through'),):
        c, pg = card(mock(blocks=[blocked()]), fails(fn)); btn(pg, 'Unblock and connect').click()
        says(pg, name + ': still blocked, and says it didn’t send', BLOCKED, 'That didn’t send. It’s probably your connection. Press Unblock and connect again.', no=['unblocked'])
        check(name + ': nobody was asked', not calls(pg, 'ask_by_card')); lands(pg, name + ': the button keeps the focus', 'Unblock and connect')
        pg.evaluate('window.__mend=true'); btn(pg, 'Unblock and connect').click(); says(pg, name + ', pressed again: asked', 'Sam’s unblocked, and we’ve asked'); c.close()
    c, pg = card(mock(blocks=[blocked()]), fails('ask_by_card')); btn(pg, 'Unblock and connect').click()
    says(pg, 'unblocked, but the request didn’t send: each is said', 'Sam’s unblocked.', 'Connect with Sam', 'That didn’t send. It’s probably your connection. Press Connect with Sam again.', no=[BLOCKED, 'Sent', 'available', 'we’ve asked'])
    check('in a white box, not red', pg.locator('.scancard .saybox.white[role=alert]').count() == 1 and pg.locator('.cardsay.red').count() == 0); shot(pg, 'Scancard_unblocked-notsent')
    pg.evaluate('window.__mend=true'); pg.locator('.connect').click(); says(pg, 'Connect then sends it', 'We’ve asked Sam.'); c.close()
    c, pg = card(mock(blocks=[blocked()], blockedBy=[SAM])); btn(pg, 'Unblock and connect').click()
    says(pg, 'each blocked the other: unblocked, and not available', 'Sam’s unblocked.', BUSY, 'Save to my phone', no=['Sent', BLOCKED]); shot(pg, 'Scancard_both'); c.close()
    c, pg = card(mock(blocks=[blocked()], conns=[conn(mine=False)])); btn(pg, 'Unblock and connect').click()
    says(pg, 'they’d asked first: connected', 'Sam', no=[BLOCKED, 'Sent']); check('connected in the database', until(pg, "window.__MOCK.tables.connections[0].status === 'accepted'")); c.close()
    c, pg = card(mock(blockedBy=[SAM]))
    check('to the one who’s blocked the card is Connect, and says nothing', pg.locator('.connect').count() == 1 and 'available' not in text(pg), text(pg))
    pg.locator('.connect').click(); says(pg, 'pressed: not available, and Save stays', 'Sam Ito', BUSY, 'Save to my phone', no=NEVER)
    lands(pg, 'and it has the focus', BUSY); shot(pg, 'Scancard_unavailable'); c.close()
    c, pg = card(mock(blockedBy=[SAM], conns=[conn()])); says(pg, 'their request that’s still out reads as it did', 'We’ve asked Sam.', no=['available']); c.close()
    c, pg = card(mock(blocks=[blocked()]), fails('card_state'))
    check('where they stand can’t be read: the card is there, with Connect', 'Sam Ito' in text(pg) and pg.locator('.connect').count() == 1 and BLOCKED not in text(pg), text(pg))
    pg.locator('.connect').click(); says(pg, 'and the press sorts it out', BLOCKED, 'Unblock and connect', no=['Sent']); lands(pg, 'with the focus', BLOCKED); c.close()
    c, pg = card(mock(blockedBy=[SAM]), fails('ask_by_card')); pg.locator('.connect').click(); pg.wait_for_selector('.cardsay', timeout=9000)
    check('a press that didn’t send never says unavailable', 'available' not in text(pg) and 'block' not in text(pg).lower(), text(pg)); c.close()

    # ---------- an introduction ----------
    c, pg = opened(mock(rpc={'intros_for_me': [INTRO]}, blocks=[blocked()]), '#/contacts', '.introacts')
    says(pg, 'an introduction to someone you’ve blocked keeps its words, and adds the line only you see', 'Lee Park introduced you to', 'Sam Ito', 'You two should talk.', BLOCKED, 'Only you see this. Lee and Sam aren’t told.', 'Unblock Sam')
    row = pg.locator('.introacts'); check('no Connect until you unblock', row.get_by_role('button', name='Connect', exact=True).count() == 0)
    shot(pg, 'Nintro_blocked'); btn(pg, 'Unblock Sam').click()
    says(pg, 'unblocked: Undo, and Connect', 'Unblocked', 'You aren’t connected, and Sam isn’t told.', 'Undo', 'Connect', sel='.introacts'); shot(pg, 'Nintro_blocked-after')
    btn(pg, 'Undo').click(); says(pg, 'Undo', BLOCKED, sel='.introacts', no=['Connect']); btn(pg, 'Unblock Sam').click(); pg.wait_for_timeout(300)
    row.get_by_role('button', name='Connect', exact=True).click(); says(pg, 'Connect asks', 'Request sent', sel='.introacts', no=['Undo']); c.close()
    c, pg = opened(mock(rpc={'intros_for_me': [INTRO]}, blocks=[blocked()]), '#/contacts', '.introacts', fails('member_unblock')); btn(pg, 'Unblock Sam').click(); pg.wait_for_selector('.introacts .notdone', timeout=9000)
    check('an unblock there that didn’t go through', BLOCKED in text(pg, '.introacts')); c.close()
    c, pg = intro(QUICK)
    pg.locator('.introacts').get_by_role('button', name='Connect', exact=True).click(); pg.wait_for_selector('dialog[open]')
    says(pg, 'blocked on another device meanwhile: the press asks to unblock', BLOCKED, 'Unblock and connect', sel='dialog[open]'); shot(pg, 'dialog_unblock')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300); check('Escape: nothing sent, Connect stays', len(calls(pg, 'connect_request')) == 1 and not calls(pg, 'member_unblock') and 'Connect' in text(pg, '.introacts'))
    pg.locator('.introacts .btn').last.click(); pg.wait_for_selector('dialog[open]'); btn(pg, 'Unblock and connect').click(); says(pg, 'pressed: unblocked and asked', 'Request sent', sel='.introacts'); c.close()
    c, pg = opened(mock(rpc={'intros_for_me': [INTRO]}, blockedBy=[SAM]), '#/contacts', '.introacts')
    check('to the one who’s blocked an introduction is as it was', 'block' not in text(pg, '.introacts').lower()); pg.locator('.introacts .btn').click(); says(pg, 'pressed there: not available', BUSY, sel='.introacts', no=['Requested']); c.close()
    # your own request was waiting when you blocked: blocking took it back, so the usual wait holds after an unblock
    DATE = lambda iso: (lambda d: f'{d.day} ' + 'January February March April May June July August September October November December'.split()[d.month-1])(datetime.datetime.fromisoformat(iso).astimezone())
    AGAIN = (NOW + datetime.timedelta(days=30)).isoformat(); WAIT = [f'You can’t ask Sam again until {DATE(AGAIN)}', 'Blocking Sam cancelled your last request. If you’re with Sam, you can scan the code on Sam’s phone.']
    c, pg = card(mock(blocks=[blocked()], waits={SAM: AGAIN}, waitsByBlock=[SAM])); btn(pg, 'Unblock and connect').click()
    says(pg, 'the card, with the wait: unblocked, and from when', 'Sam’s unblocked.', *WAIT, 'Save to my phone', no=['Sent', 'we’ve asked', BLOCKED]); check('no Connect', pg.locator('.connect').count() == 0)
    lands(pg, 'the wait has the focus', 'You can’t ask Sam'); shot(pg, 'Scancard_blocked-wait'); c.close()
    c, pg = opened(mock(blocks=[blocked()], waits={SAM: AGAIN}, tables={'card_shares': [{'tag': 'abc12345xy', 'sharer_id': SAM, 'method': 'show'}]}), LINK + '&t=abc12345xy', '.scancard'); btn(pg, 'Unblock and connect').click()
    says(pg, 'in person the wait doesn’t hold: asked', 'Sam’s unblocked, and we’ve asked Sam to connect.'); c.close()
    c, pg = intro(QUICK, waits={SAM: AGAIN}, waitsByBlock=[SAM])
    pg.locator('.introacts .btn').click(); pg.wait_for_selector('dialog[open]'); btn(pg, 'Unblock and connect').click()
    says(pg, 'an introduction, with the wait: the box, where the button was', 'Sam’s unblocked.', *WAIT, sel='.introacts', no=['Sent', BLOCKED, 'Connect']); check('no pop-up', pg.locator('dialog[open]').count() == 0); lands(pg, 'it has the focus', 'You can’t ask Sam'); shot(pg, 'Nintro_wait'); c.close()
    c, pg = opened(mock(rpc=FOUND, waits={SAM: AGAIN}, waitsByBlock=[SAM]), '#/contacts', '.dt', QUICK); search(pg); meanwhile(pg); found(pg, 'Connect').click(); pg.wait_for_selector('dialog[open]'); btn(pg, 'Unblock and connect').click()
    says(pg, 'in a list the pop-up stays, with the wait', 'Sam’s unblocked.', *WAIT, sel='dialog[open]', no=['Sent', BLOCKED]); check('one button, Done', pg.locator('dialog[open] .btn:visible').all_inner_texts() == ['Done']); shot(pg, 'dialog_wait'); c.close()
    # not available, in Contacts' search: Save, which could only say no, goes
    c, pg = opened(mock(rpc=FOUND, blockedBy=[SAM]), '#/contacts', '.dt', QUICK); search(pg); check('Contacts’ search offers both', pg.locator('.found .btn').all_inner_texts() == ['Connect', 'Save to contacts'], pg.locator('.found .btn').all_inner_texts())
    found(pg, 'Connect').click(); says(pg, 'not available', BUSY, sel='.found', no=['Save to contacts']); check('and no button', pg.locator('.found .btn').count() == 0); shot(pg, 'Contacts_search-unavailable'); c.close()
    c, pg = member(mock(conns=[conn()])); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]'); agree(pg)
    says(pg, 'blocked with your request waiting', BLOCKED, sel='dialog[open]'); check('the request was taken back', pg.evaluate('window.__MOCK.tables.connections.length') == 0)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300); btn(pg, 'Unblock').click(); btn(pg, 'Ask to connect').click(); pg.wait_for_selector('.askbox.white')
    check('then Ask to connect says from when, never sent', 'You can’t ask Sam again until' in text(pg, '.askbox') and WAIT[1] in text(pg, '.askbox') and 'You asked to connect' not in text(pg), text(pg)); lands(pg, 'and it has the focus', 'You can’t ask Sam'); c.close()
    # blocked on another device meanwhile: Connect on their page, unblocked there, and the wait takes the button's place
    c, pg = member(mock(waits={SAM: AGAIN}, waitsByBlock=[SAM])); meanwhile(pg); btn(pg, 'Ask to connect').click(); pg.wait_for_selector('dialog[open]'); btn(pg, 'Unblock and connect').click()
    says(pg, 'their page, after Unblock and connect: the box, where the button was', 'Sam’s unblocked.', *WAIT); check('no pop-up, no Ask to connect, no Close or Done', pg.locator('dialog[open]').count() == 0 and not {'Ask to connect', 'Close', 'Done'} & {x.strip() for x in pg.locator('main .btn').all_inner_texts()}, pg.locator('main .btn').all_inner_texts()); shot(pg, 'Scancard_wait-onpage'); c.close()
    # the pop-up says each part
    for extra, init, want in ((dict(blockedBy=[SAM]), '', BUSY), ({}, "window.__rpcFailIf=(n,a)=>n==='connect_request'&&!window.__MOCK.blocks.length;" + QUICK, 'That didn’t send. It’s probably your connection. Press Connect with Sam again.')):
        c, pg = opened(mock(rpc={'intros_for_me': [INTRO]}, blocks=[blocked()], **extra), '#/contacts', '.introacts', 'window.__late=1;' + init)
        pg.evaluate("window.__MOCK.blocks.length = 0"); btn(pg, 'Unblock Sam').click(); pg.wait_for_timeout(500)
        pg.evaluate(f"window.__MOCK.blocks = [{{member:'{SAM}',blocked_at:'{SINCE}'}}]")
        pg.locator('.introacts').get_by_role('button', name='Connect', exact=True).click(); pg.wait_for_selector('dialog[open]'); btn(pg, 'Unblock and connect').click()
        says(pg, 'the pop-up: unblocked, and what became of the request: ' + want, 'Unblocked', want, sel='dialog[open]', no=[BLOCKED, 'Unblock and connect', 'Unblock Sam if']); shot(pg, 'dialog_unblocked' + ('_unavailable' if extra else '_notsent'))
        if extra:
            check('nothing more to press but Done', [x for x in pg.locator('dialog[open] .btn:visible').all_inner_texts()] == ['Done']); btn(pg, 'Done').click(); says(pg, 'closed: the introduction says it too', BUSY, sel='.introacts')
        else:
            pg.evaluate('window.__rpcFailIf=null'); pg.locator('dialog[open]').get_by_role('button', name='Connect with Sam', exact=True).click(); says(pg, 'its Connect sends it, and unblocks nobody again', 'Request sent', sel='.introacts'); check('unblocked once', len(calls(pg, 'member_unblock')) == 2, calls(pg, 'member_unblock'))
        c.close()

    # ---------- People you've blocked ----------
    LEE_AT = ago(days=2)
    c, pg = opened(mock(blocks=[blocked(), blocked(LEE, LEE_AT)]), '#/contacts/blocked', '.blockslist li')
    says(pg, 'the list', 'People you’ve blocked', 'They can’t connect with you, and they aren’t told. Unblocking doesn’t connect you again.', 'Sam Ito', 'Sound engineer · Night Shift', 'Blocked ' + short(SINCE))
    check('newest first', 'Lee Park' in pg.locator('.blockslist li').first.inner_text()); shot(pg, 'Blockedlist')
    r = pg.locator('.blockslist li', has_text='Sam Ito'); r.get_by_role('button').evaluate('e => { e.focus(); e.click(); e.click(); }')
    says(pg, 'Unblock, in its row', 'Unblocked. You aren’t connected, and Sam isn’t told.', 'Undo', 'Lee Park'); check('pressed twice: one call', len(calls(pg, 'member_unblock')) == 1)
    lands(pg, 'the button keeps the focus', 'Undo'); shot(pg, 'Blockedlist_unblocked')
    r.get_by_role('button').click(); says(pg, 'Undo, in its row', 'Blocked ' + short(NOW.isoformat()), no=['Unblocked.']); c.close()
    c, pg = opened(mock(), '#/contacts/blocked', '.blockslist'); says(pg, 'nobody blocked', 'You haven’t blocked anyone. If you ever need to, open their page, press the three dots and pick Block.', no=['They can’t']); shot(pg, 'Blockedlist_none'); c.close()
    c, pg = opened(mock(blocks=[blocked()]), '#/contacts/blocked', 'main .card', fails('my_blocks'))
    says(pg, 'a list that can’t be read never says it’s empty', 'Try again', no=['haven’t blocked']); pg.evaluate('window.__mend=true'); btn(pg, 'Try again').click(); says(pg, 'Try again there', 'Sam Ito'); c.close()
    c, pg = opened(mock(blocks=[blocked()]), '#/contacts/blocked', '.blockslist li', fails('member_unblock')); pg.locator('.blockslist li button').click(); pg.wait_for_selector('.blockslist li .notdone', timeout=9000)
    check('an unblock in the list that didn’t go through', 'Unblocked' not in text(pg) and btn(pg, 'Unblock · Sam Ito').count() == 1, text(pg)); c.close()
    c, pg = opened(mock(blocks=[blocked()]), '#/settings', '.settings .setlink'); l = pg.locator('.setlink'); check('Settings: a row to the list', l.inner_text().strip() == 'People you’ve blocked' and l.get_attribute('href') == '#/contacts/blocked/settings')
    shot(pg, 'Settings'); l.click(); pg.wait_for_selector('.blockslist'); back = pg.locator('main .backlink'); check('Back says Settings', back.inner_text().strip() == 'Settings', back.inner_text()); shot(pg, 'Blockedlist_fromsettings')
    pg.reload(); pg.wait_for_selector('.blockslist'); back.click(); check('and goes there', until(pg, "location.hash === '#/settings'"), pg.url); c.close()
    c, pg = opened(mock(blocks=[blocked()]), '#/contacts/blocked/settings', 'main .card', fails('my_blocks')); check('Settings on the page that couldn’t load too', pg.locator('main .backlink').inner_text().strip() == 'Settings')
    pg.evaluate('window.__mend=true'); btn(pg, 'Try again').click(); pg.wait_for_selector('.blockslist'); check('and after Try again', pg.locator('main .backlink').inner_text().strip() == 'Settings'); c.close()
    c, pg = opened(mock(conns=[conn(status='accepted')], blocks=[blocked(LEE)]), '#/contacts', '.dt'); link(pg, 'People you’ve blocked').click(); pg.wait_for_selector('.blockslist'); back = pg.locator('main .backlink')
    check('from Contacts, Back says Contacts', back.inner_text().strip() == 'Contacts'); back.click(); check('and goes there', until(pg, "location.hash === '#/contacts'"), pg.url); c.close()

    # ---------- a block, an unblock or an undo that got no answer: whom you block now says which it was ----------
    OFF = QUICK + "window.__rpcFailIf = n => (window.__off || []).includes(n) || (n === window.__lost && (window.__MOCK.blocks = n === 'member_block' ? [{member:'%s',blocked_at:new Date().toISOString()}] : [], true));" % SAM
    LINES = {'block': 'That didn’t work. Sam isn’t blocked yet. Check your connection and try again.', 'unblock': 'That didn’t work. Sam’s still blocked. Check your connection and try again.',
             'undo': 'That didn’t work. Sam’s still unblocked. Check your connection and try again.', 'unsure': 'We don’t know if that worked. It’s probably your connection. Try once more.'}
    listed = lambda bl=True: opened(mock(blocks=[blocked()]), '#/contacts/blocked', '.blockslist li', OFF)
    introd = lambda: opened(mock(rpc={'intros_for_me': [INTRO]}, blocks=[blocked()]), '#/contacts', '.introacts', OFF)
    page_ = lambda: member(mock(blocks=[blocked()]), init=OFF)
    rowbtn = lambda pg: pg.locator('.blockslist li button')
    def viamenu(pg): menu(pg); item(pg, 'Unblock Sam').click()
    # where, how it opens, the press before (for Undo), the press, what's there while still as it was, and once it's done
    PLACES = [('the page', 'unblock', page_, None, lambda pg: btn(pg, 'Unblock').click(), BLOCKED, 'Unblocked'), ('the menu', 'unblock', page_, None, viamenu, BLOCKED, 'Unblocked'),
              ('the page', 'undo', page_, lambda pg: btn(pg, 'Unblock').click(), lambda pg: btn(pg, 'Undo').click(), 'Unblocked', BLOCKED),
              ('the list', 'unblock', listed, None, lambda pg: rowbtn(pg).click(), 'Blocked ', 'Unblocked.'), ('the list', 'undo', listed, lambda pg: rowbtn(pg).click(), lambda pg: rowbtn(pg).click(), 'Unblocked.', 'Blocked '),
              ('an introduction', 'unblock', introd, None, lambda pg: btn(pg, 'Unblock Sam').click(), BLOCKED, 'Unblocked'), ('an introduction', 'undo', introd, lambda pg: btn(pg, 'Unblock Sam').click(), lambda pg: btn(pg, 'Undo').click(), 'Unblocked', BLOCKED)]
    for where, what, opens, first, press, still, after in PLACES:
        fn = 'member_unblock' if what == 'unblock' else 'member_block'
        for how in ('no', 'unsure', 'lost') + (('refused',) if where == 'the page' else ()):
            c, pg = opens()
            if first: first(pg); until(pg, f"document.querySelector('main').innerText.includes({json.dumps(still)})")
            pg.evaluate({'no': f"window.__off = ['{fn}']", 'unsure': f"window.__off = ['{fn}', 'my_blocks']", 'refused': f"window.__rpcError = {{ {fn}: {{ code: 'P0001', message: 'no', status: 400 }} }}", 'lost': f"window.__lost = '{fn}'"}[how])
            press(pg)
            if how == 'lost': says(pg, f'{where}, {what}: no answer, but it had landed', after); check('and nothing says it failed', pg.locator('.flash.bad,.notdone').count() == 0)
            else:
                want = LINES['unsure' if how == 'unsure' else what]; got = until(pg, f"[...document.querySelectorAll('.notdone')].some(f => f.innerText === {json.dumps(want)})")
                check(f'{where}, {what}, {how}: says so beside the button, not in passing', got and still in text(pg) and 'Something went' not in text(pg, 'body') and pg.locator('.flash').count() == 0 and pg.locator('.blockslist li .notdone' if where == 'the list' else '.introacts .notdone' if 'intro' in where else '.blockbox .notdone').count() == 1, (pg.locator('.flash,.notdone').all_inner_texts(), text(pg)[:200]))
                if how != 'refused': shot(pg, f"{'Undo' if what == 'undo' else 'Unblock'}_{where.split()[-1]}_{how}")
                pg.evaluate("window.__off = []; window.__rpcError = {}"); press(pg); says(pg, 'pressed again, it works', after); check('and the line has gone', pg.locator('.notdone').count() == 0)
            c.close()
    for how in ('no', 'unsure', 'refused', 'lost'):   # Block itself, in its pop-up
        c, pg = member(mock(), init=OFF); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]'); pg.wait_for_timeout(500); yes = pg.locator('dialog[open]').get_by_role('button', name='Block Sam', exact=True)
        pg.evaluate({'no': "window.__off = ['member_block']", 'unsure': "window.__off = ['member_block', 'my_blocks']", 'refused': "window.__rpcError = { member_block: { code: 'P0001', message: 'no', status: 400 } }", 'lost': "window.__lost = 'member_block'"}[how]); yes.click()
        if how == 'lost': says(pg, 'Block: no answer, but it had landed', BLOCKED, sel='dialog[open]', no=['didn’t work'])
        else:
            says(pg, f'Block, {how}: says so in the pop-up', 'Block Sam?', LINES['unsure' if how == 'unsure' else 'block'], sel='dialog[open]', no=['Something went']); shot(pg, 'Block_' + how)
            pg.evaluate("window.__off = []; window.__rpcError = {}"); yes.click(); says(pg, 'pressed again: blocked', BLOCKED, sel='dialog[open]')
        c.close()
    # Unblock and connect, on the card and in the pop-up: its own line, the fourth when it can't be told, and on it goes when it had landed
    CONN = 'That didn’t send. It’s probably your connection. Press Unblock and connect again.'
    for where in ('the card', 'the pop-up'):
        for how, js, want in (('no', "window.__off = ['member_unblock']", CONN), ('unsure', "window.__off = ['member_unblock', 'my_blocks']", LINES['unsure']), ('lost', "window.__lost = 'member_unblock'", None)):
            if where == 'the card': c, pg = card(mock(blocks=[blocked()]), OFF); sel = 'main'
            else: c, pg = intro(OFF); pg.locator('.introacts .btn').click(); pg.wait_for_selector('dialog[open]'); sel = 'dialog[open]'
            pg.evaluate(js); btn(pg, 'Unblock and connect').click()
            if how == 'lost': says(pg, where + ': the unblock had landed, so the request goes', 'Sam’s unblocked, and we’ve asked' if where == 'the card' else 'Request sent')
            else:
                says(pg, f'{where}, {how}: says so', BLOCKED, want, sel=sel, no=['Sam’s unblocked']); shot(pg, f"Unblockconnect_{where.split()[-1]}_{how}")
                check('and nobody was asked', len(calls(pg, 'ask_by_card')) + max(0, len(calls(pg, 'connect_request')) - 1) == 0)
            c.close()

    # ---------- Contacts ----------
    c, pg = opened(mock(conns=[conn(mine=False)], notNows=['c-' + SAM], blocks=[blocked()], tables={'saved_contacts': [{'owner': ME, 'member': m, 'created_at': SINCE} for m in (SAM, LEE)]}), '#/contacts', '.dt')
    says(pg, 'Contacts: Lee, not Sam', 'Lee Park', no=['Sam Ito']); chips = text(pg, '.dt-chips')
    check('the numbers leave Sam out', '1' in chips and '2' not in chips, chips); check('the filters end with People you’ve blocked', link(pg, 'People you’ve blocked').get_attribute('href') == '#/contacts/blocked' and chips.strip().endswith('People you’ve blocked'), chips)
    check('the table is read once, as it is', len(calls(pg, 'my_contacts_table')) == 1, len(calls(pg, 'my_contacts_table')))
    shot(pg, 'Contactsfilter'); c.close()
    # someone you've blocked, found by typing their name: "Blocked", and Open in place of Connect
    c, pg = opened(mock(blocks=[blocked()]), '#/contacts/everyone', '.dt [data-id]'); chips = text(pg, '.dt-chips')
    check('browsing: Lee, not Sam, and no number or line says so', 'Lee Park' in text(pg, '.dt') and 'Sam' not in text(pg) and 'lock' not in text(pg) and '2' not in chips, (chips, text(pg)))
    pg.locator('.dt input[type=search]').first.fill('sam'); until(pg, "[...document.querySelectorAll('.dt [data-id]')].length === 1 && document.querySelector('.dt [data-id]').innerText.includes('Sam')")
    acts = pg.locator('.dt [data-id]').first; check('the directory’s search: Blocked and Open, no Connect, no Add to contacts', 'Blocked' in acts.inner_text() and acts.get_by_role('link', name='Open', exact=True).get_attribute('href') == '#/m/samito' and acts.locator('[data-act]').count() == 0, acts.inner_text())
    shot(pg, 'directory_blocked'); acts.get_by_role('link', name='Open', exact=True).click(); says(pg, 'Open goes to their page, with Unblock', BLOCKED, 'Unblock'); c.close()
    c, pg = opened(mock(blocks=[blocked()], rpc={'find_member': [{'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}, {'id': LEE, 'handle': 'leepark', 'first_name': 'Lee', 'last_name': 'Park'}]}), '#/contacts', '.dt')
    pg.locator('.dt input[type=search]').first.fill('samito'); pg.wait_for_selector('main li.result'); r1 = pg.locator('main li.result', has_text='Sam Ito'); r2 = pg.locator('main li.result', has_text='Lee Park')
    check('Contacts’ search: Blocked and Open for Sam, Connect for Lee', 'Blocked' in r1.inner_text() and r1.get_by_role('link', name='Open', exact=True).count() == 1 and r1.locator('button').count() == 0 and 'Blocked' not in r2.inner_text() and r2.locator('button').count() == 2, (r1.inner_text(), r2.inner_text())); shot(pg, 'contacts_search_blocked'); c.close()
    # your blocks can't be read: Contacts opens, and pressing anyone there goes to the page that checks, never to a Connect
    for how, init in (('no answer', fails('my_blocks')), ('a refusal', QUICK + "window.__rpcError = { my_blocks: { code: '42501', message: 'no', status: 403 } };")):
        c, pg = opened(mock(blocks=[blocked()], rpc={'intros_for_me': [INTRO], 'find_member': [{'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}]}, tables={'saved_contacts': [{'owner': ME, 'member': LEE, 'created_at': SINCE}]}), '#/contacts', '.dt', init)
        row = pg.locator('.introacts'); check(how + ': an introduction has Open, no Connect', row.locator('button').count() == 0 and row.get_by_role('link', name='Open', exact=True).get_attribute('href') == '#/m/samito', row.inner_text())
        pg.locator('.dt input[type=search]').first.fill('samito'); f = pg.locator('.found li.result'); f.wait_for()
        check(how + ': so has someone found by name', f.locator('button').count() == 0 and f.get_by_role('link', name='Open', exact=True).count() == 1 and 'Blocked' not in f.inner_text(), f.inner_text()); shot(pg, 'Contacts_blocksunread')
        f.get_by_role('link', name='Open', exact=True).click(); says(pg, how + ': their page doesn’t open without knowing', 'Try again', no=['Connect', BLOCKED]); c.close()
    # a database that doesn't have these calls yet: nobody's blocked, and every page opens as it did
    NOFN = QUICK + "window.__rpcError = Object.fromEntries(['my_blocks', 'member_block', 'member_unblock', 'block_question'].map(f => [f, { code: 'PGRST202', message: 'Could not find the function public.' + f + ' in the schema cache', status: 404 }]));"
    SAMFOUND = {'intros_for_me': [INTRO], 'find_member': [{'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}, {'id': LEE, 'handle': 'leepark', 'first_name': 'Lee', 'last_name': 'Park'}]}
    c, pg = member(mock(), init=NOFN); says(pg, 'no such calls: a person’s page opens', 'Sam Ito', no=['Couldn’t connect', 'Try again', BLOCKED]); check('no such calls: with Ask to connect', btn(pg, 'Ask to connect').count() == 1, text(pg)[:200])
    if pg.locator('main .sheetmenu').count():
        menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]'); agree(pg)
        says(pg, 'no such calls: Block says it didn’t happen', LINES['block'], sel='dialog[open]', no=[BLOCKED])
    c.close()
    c, pg = opened(mock(rpc=SAMFOUND), '#/contacts', '.dt', NOFN); check('no such calls: an introduction has Connect', until(pg, "!!document.querySelector('.introacts button')"), text(pg, '.introacts'))
    pg.locator('.dt input[type=search]').first.fill('samito'); check('no such calls: so has someone found', until(pg, "document.querySelectorAll('.found li button').length === 4"), text(pg, '.found')); c.close()
    c, pg = opened(mock(), '#/contacts/blocked', '.blockslist', NOFN); says(pg, 'no such calls: the list is empty', 'You haven’t blocked anyone.'); c.close()

    # your blocks are slow: only a person's own page waits for them. Until they're in, a row leads to that page
    HANG = "window.__rpcHang = { my_blocks: true };"   # with the app's own time limits
    c, pg = opened(mock(rpc=SAMFOUND), '#/contacts', '.boot, main', HANG)
    check('never answers: Contacts is there soon', until(pg, "!!document.querySelector('.dt') && !!document.querySelector('.introacts')", 4000), text(pg)[:200])
    if pg.locator('.dt').count():
        pg.locator('.dt input[type=search]').first.fill('samito'); check('never answers: so are the people found', until(pg, "document.querySelectorAll('.found li.result').length === 2", 4000), text(pg, '.found'))
        check('never answers: each row leads to their page, with no Connect', pg.locator('.introacts, .found').locator('button').count() == 0 and [a.get_attribute('href') for a in pg.locator('.introacts, .found').get_by_role('link', name='Open', exact=True).all()] == ['#/m/samito', '#/m/samito', '#/m/leepark'], text(pg, '.found'))
        shot(pg, 'Contacts_blocksslow')
    c.close()
    c, pg = opened(mock(), '#/contacts/everyone', '.boot, main', HANG); check('never answers: Everyone findable is there soon', until(pg, "!!document.querySelector('.dt [data-id]')", 4000), text(pg)[:200]); c.close()
    # they come in after the list is drawn: nothing in it changes, so no button turns into another under a finger
    HELD = "window.__hold = { my_blocks: true };"
    c, pg = opened(mock(rpc=SAMFOUND, blocks=[blocked()]), '#/contacts', '.boot, main', HELD); until(pg, "!!document.querySelector('.introacts')", 4000)
    pg.locator('.dt input[type=search]').first.fill('sam'); until(pg, "document.querySelectorAll('.found li.result').length === 2", 4000)
    was = pg.inner_html('main'); pg.evaluate("window.__release('my_blocks')"); pg.wait_for_timeout(500)
    check('they come in late: nothing moves or changes', pg.inner_html('main') == was, text(pg, '.found')); c.close()
    # a little slower than the rest: waited for, so no row shows Open first
    SEEN = "window.__seen = []; (function f() { const e = document.querySelector('.introacts'), x = e && e.innerText.trim(); if (x && x !== __seen[__seen.length - 1]) __seen.push(x); requestAnimationFrame(f); })();"
    c, pg = opened(mock(rpc=SAMFOUND), '#/contacts', '.dt', SEEN + "window.__rpcSlow = { my_blocks: 400 };"); until(pg, "__seen.length > 0", 4000); pg.wait_for_timeout(300)
    check('a little slow: Connect from the start', pg.evaluate('__seen') == ['Connect'], pg.evaluate('__seen')); c.close()
    P2 = lambda i, n, h, bl: {'kind': 'member', 'id': i, 'title': n, 'handle': h, 'sub': '@' + h, 'blocked': bl}
    c, pg = opened(mock(blocks=[blocked()], rpc={'search_v2': {'counts': {'people': 2}, 'results': {'people': [P2(SAM, 'Sam Ito', 'samito', True), P2(LEE, 'Lee Park', 'leepark', False)]}}}), '#/search/a', 'main .hitrow')
    r1 = pg.locator('main .hitrow', has_text='Sam Ito'); r2 = pg.locator('main .hitrow', has_text='Lee Park')
    check('the app’s search: Blocked for Sam only, Open for both', 'Blocked' in r1.inner_text() and r1.get_by_role('link', name='Open', exact=True).count() == 1 and 'Blocked' not in r2.inner_text() and r2.get_by_role('link', name='Open', exact=True).count() == 1, (r1.inner_text(), r2.inner_text())); shot(pg, 'search_blocked'); c.close()
    # the directory
    drow = lambda: {'rows': [{'id': SAM, 'handle': 'samito', 'name': 'Sam Ito', 'first_name': 'Sam', 'last_name': 'Ito', 'relation': 'none', 'contact': False}], 'total': 1, 'counts': {'all': 1}}
    for m, want in ((mock(rpc={'directory': drow(), 'directory_table': drow()}, blockedBy=[SAM]), BUSY), (mock(rpc={'directory': drow(), 'directory_table': drow()}, blocks=[blocked()]), BLOCKED)):
        c, pg = opened(m, '#/contacts/everyone', '.dt [data-act=connect]'); pg.locator('.dt [data-act=connect]').first.click(); pg.wait_for_selector('dialog[open]')
        pg.locator('dialog[open] textarea').first.fill('Hello there'); pg.locator('dialog[open] .btn:not(.ghost)').first.click(); says(pg, 'the directory’s Connect: ' + want, want, sel='dialog[open]')
        if want == BLOCKED:
            btn(pg, 'Unblock and connect').click(); pg.wait_for_timeout(700); a = calls(pg, 'connect_request'); check('the message goes with it', len(a) == 2 and a[1]['args']['p_message'] == 'Hello there', a)
        c.close()

    # ---------- the member who opened a pop-up goes: it closes, nothing more is sent or said ----------
    OUT = "window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"
    IN = "window.__MOCK.session = {user: {id: 'u9', email: 'ann@post.example'}}; window.__authCb('SIGNED_IN', window.__MOCK.session);"
    LEAVES = (('signed out in another tab', OUT), ('another member signed in', IN), ('signed out, then another member signed in', OUT + IN))
    quiet = lambda pg: pg.locator('dialog[open], .flash').count() == 0
    for how, js in LEAVES:
        c, pg = member(mock()); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_selector('dialog[open]'); pg.evaluate(js); pg.wait_for_timeout(400); check(how + ': the question goes', quiet(pg) and not calls(pg, 'member_block'), text(pg, 'dialog[open]')); c.close()
        c, pg = member(mock(), init="window.__dbTiming={pauseMs:700,limitMs:1500};window.__rpcFailIf=n=>n==='member_block';"); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_timeout(600); btn(pg, 'Block Sam').click(); pg.wait_for_timeout(100); pg.evaluate(js + 'window.__rpcFailIf=null;'); pg.wait_for_timeout(1500)
        check(how + ' between two tries: not tried again, and nothing said', quiet(pg) and len(calls(pg, 'member_block')) == 1 and not pg.evaluate('(window.__MOCK.blocks || []).length'), (len(calls(pg, 'member_block')), text(pg, 'dialog[open]'))); c.close()
        c, pg = member(mock()); menu(pg); item(pg, 'Block Sam').click(); pg.wait_for_timeout(600); btn(pg, 'Block Sam').click(); says(pg, 'blocked', BLOCKED, sel='dialog[open]'); pg.evaluate(js); pg.wait_for_timeout(400); check(how + ': what’s said after a block goes', quiet(pg), text(pg, 'dialog[open]')); c.close()
        c, pg = intro(); pg.locator('.introacts button').first.click(); says(pg, 'the unblock question', BLOCKED, sel='dialog[open]'); pg.wait_for_timeout(600); n = len(calls(pg, 'connect_request')); pg.evaluate('window.__hold = { member_unblock: true }'); btn(pg, 'Unblock and connect').click(); pg.wait_for_timeout(150)
        pg.evaluate(js); pg.wait_for_timeout(200); pg.evaluate("window.__release('member_unblock')"); pg.wait_for_timeout(500); check(how + ' while an unblock is on its way: closed, no request goes, nothing said', quiet(pg) and len(calls(pg, 'connect_request')) == n, (text(pg, '.flash'), text(pg, 'dialog[open]'))); c.close()
    # whom you've blocked isn't in the way back that's kept for whoever signs in next
    c, pg = opened(mock(blocks=[blocked()]), '#/contacts/blocked/' + SAM, '.blockslist'); pg.evaluate(OUT); pg.wait_for_timeout(500); check('signed out on the list: their id isn’t kept', SAM not in pg.url and SAM not in (pg.evaluate("localStorage.getItem('fs_return')") or ''), (pg.url, pg.evaluate("localStorage.getItem('fs_return')"))); c.close()

    # ---------- a double tap on Block ----------
    for across in (.3, .4, .5, .6, .75, .95):
        c, pg = member(mock(conns=[conn(status='accepted')])); menu(pg); box = item(pg, 'Block Sam').bounding_box(); x, y = box['x'] + box['width'] * across, box['y'] + box['height'] / 2
        pg.mouse.click(x, y); pg.wait_for_timeout(120); pg.mouse.click(x, y); pg.wait_for_timeout(500); check(f'a double tap {across} across: the question is open and nobody’s blocked', not calls(pg, 'member_block') and 'Block Sam?' in text(pg, 'dialog[open]'), text(pg, 'dialog[open]')); c.close()
    c, pg = member(mock()); menu(pg); item(pg, 'Block Sam').press('Enter'); btn(pg, 'Block Sam').press('Enter'); says(pg, 'the keyboard works at once', BLOCKED, sel='dialog[open]'); c.close()

    # ---------- the words ----------
    W = {f: {k: v for k, v in json.load(open(f'docs/app/i18n/{f}.json')).items() if k.startswith('block.')} for f in ('en', 'ja', 'es-419')}
    check('the three languages have the same words', W['en'].keys() == W['ja'].keys() == W['es-419'].keys())
    check('no he or she', not [v for v in W['en'].values() if re.search(r'\b(he|she|him|her|his|hers)\b', v, re.I)] and not [v for v in W['ja'].values() if '彼' in v] and not [v for v in W['es-419'].values() if re.search(r'\b(él|ella|conectad[oa]s?|bloquead[oa]s?)\b', v, re.I)])
    b.close()
print('errors:', errs)
