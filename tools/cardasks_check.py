# The open card asks (new-look 120 part 2): while your own card is up, someone who has just scanned its code comes up over
# it. The checks for a new one (how often, one at a time, when they stop and start), which requests come up, Accept, Not
# now, closing without an answer, a request that goes or is answered on another device while it's up, several at once, an
# answer that never arrives, and what's behind the card once it closes.
# The page's clock is held and moved by hand (go), so no time is really waited.
# Usage: python3 tools/cardasks_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
# FS_SHOTS=<folder> also saves each state's picture there, named after its drawing.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import datetime, json, os, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
WIDE, SHOTS = W >= 900, os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
ME, LEE, KIM, ANA = 'u1', 'u3', 'u4', 'u5'
T0 = datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0)
ago = lambda **d: (T0 - datetime.timedelta(**d)).isoformat()
def ask(who=LEE, at=None, **kw): return dict({'id': 'c-' + who, 'requester': who, 'addressee': ME, 'status': 'pending', 'source': 'scan', 'created_at': at or ago(seconds=5)}, **kw)
def mock(conns=(), asks=None, **kw):
    people = [{'id': ME, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito', 'roles': 'Sound engineer', 'city': 'Auckland', 'locale': 'en', 'code': 't'},
              {'id': LEE, 'handle': 'leeward', 'first_name': 'Lee', 'last_name': 'Ward', 'roles': 'Booker', 'city': 'Wellington', 'searchable': True},
              {'id': KIM, 'handle': 'kim', 'first_name': 'Kim', 'last_name': 'Sato', 'find_level': 'nobody'},
              {'id': ANA, 'handle': 'ana', 'first_name': 'Ana', 'last_name': 'Ruiz', 'roles': 'A&R', 'city': 'Auckland'}]
    m = {'session': {'user': {'id': ME, 'email': 'sam@post.example'}},
         'tables': {'profiles': people, 'profile_private': [{'id': ME}], 'businesses': [{'id': 'b1', 'name': 'Box Brats', 'handle': 'boxbrats'}], 'business_members': [], 'work_emails': [], 'connections': list(conns), 'conversations': [], 'conversation_links': []},
         'asks': {c['id']: {'in_person': True} for c in conns} if asks is None else asks,
         'rpc': {'am_i_approved': True, 'am_i_admin': False, 'my_signup': None, 'my_intros': [], 'contact_emails': [{'id': LEE, 'email': 'lee@longwhite.example'}, {'id': ANA, 'email': 'ana@post.example'}]}}
    m.update(kw); return m
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:500]))
    if not ok: errs.append(name)
SHEET = 'dialog.asksheet[open]'
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def go(pg, ms):   # the page's clock, on by this much, a little at a time so answers can land between
        while ms > 0: pg.clock.run_for(min(ms, 500)); pg.wait_for_timeout(8); ms -= 500
    def opened(m, path='#/card', init=''):
        c = b.new_context(viewport={'width': W, 'height': 844 if W < 900 else 900}); pg = c.new_page()
        pg.clock.install(time=T0); pg.clock.pause_at(T0 + datetime.timedelta(seconds=1))
        pg.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        if not SHOTS: c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.goto(BASE + '/app/' + path)
        for _ in range(60):
            go(pg, 100)
            if pg.locator('.showcard .qr' if path == '#/card' else 'main .card, main .showcard, .showcard').count(): break
        go(pg, 1000); return c, pg
    text = lambda pg: pg.locator(SHEET).inner_text() if pg.locator(SHEET).count() else ''
    calls = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    checks = lambda pg: len([a for a in calls(pg, 'asks_for_me') if a.get('p_connection') is None])
    def press(pg, name, wait=600, ms=600): go(pg, wait); pg.locator(SHEET).get_by_role('button', name=name, exact=True).click(); go(pg, ms)
    def comes(pg, c, extra=None): pg.evaluate("([c, x]) => { const M = window.__MOCK; M.tables.connections.push(c); (M.asks = M.asks || {})[c.id] = x; }", [c, extra or {'in_person': True}])
    goes = lambda pg, cid: pg.evaluate("id => { const T = window.__MOCK.tables; T.connections = T.connections.filter(c => c.id !== id); }", cid)
    def vis(pg, state): pg.evaluate("s => { Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => s }); document.dispatchEvent(new Event('visibilitychange')); }", state)
    at = lambda pg: pg.evaluate("(e => e === document.body ? 'BODY' : e.tagName + ' ' + (e.className || '') + ' ' + (e.innerText || '').trim().slice(0, 40))(document.activeElement)")
    in_sheet = lambda pg: pg.evaluate(f"!!document.activeElement.closest('{SHEET}')")
    def shot(pg, name):
        if SHOTS: pg.wait_for_timeout(200); pg.screenshot(path=f'{SHOTS}/{name}-{W}.png')

    # ---------- a scan while the card is open ----------
    c, pg = opened(mock())
    check('nothing waiting: the card, and no sheet', pg.locator(SHEET).count() == 0 and checks(pg) >= 1)
    n = checks(pg); go(pg, 20000); d = checks(pg) - n
    check('a check every four seconds', d == 5, d)
    comes(pg, ask())
    go(pg, 4500); m = text(pg)
    check('the scan comes up, as drawn', all(x in m for x in ['Just scanned your code', 'Connect with Lee?', 'Lee Ward', '@leeward', 'Booker · Wellington', 'You’ll both see what the other shares.', 'Accept', 'Not now', 'Lee isn’t told if you press Not now.']), m)
    check('nothing on it that leads nowhere', 'comfortable' not in m)
    check('the focus is in the sheet, and not on a button', in_sheet(pg) and at(pg).startswith('H2'), at(pg))
    r = pg.locator(SHEET).bounding_box()
    check('a sheet along the bottom on a phone, a box in the middle on a computer', abs(r['x'] + r['width'] / 2 - W / 2) < 2 and (WIDE and r['width'] <= 520 or not WIDE and r['width'] == W and abs(r['y'] + r['height'] - 844) < 2), r)
    check('nothing runs off the side', pg.evaluate(f"(d => d.scrollWidth <= d.clientWidth)(document.querySelector('{SHEET}'))"))
    shot(pg, 'Scanask')
    c.close(); c, pg = opened(mock()); comes(pg, ask())
    for _ in range(80):
        if pg.locator(SHEET).count(): break
        go(pg, 100)
    pg.locator(SHEET).get_by_role('button', name='Accept', exact=True).click(); go(pg, 100)
    check('a finger already on its way down as it came up presses nothing', not calls(pg, 'connection_accept') and 'Connect with Lee?' in text(pg))
    c.close()
    c, pg = opened(mock(), init="window.__rpcSlow = { connection_accept: 1000 };"); comes(pg, ask()); go(pg, 5000)
    ac = pg.locator(SHEET).get_by_role('button', name='Accept', exact=True); ac.click(); ac.click(); go(pg, 2500); m = text(pg)
    check('Accept, pressed twice, accepts once', calls(pg, 'connection_accept') == [{'p_connection': 'c-u3'}], calls(pg, 'connection_accept'))
    check('Scanyes, as drawn', all(x in m for x in ['You and Lee are connected', 'Lee Ward', '@leeward', 'lee@longwhite.example', 'Lee scanned your code · ', 'Done', 'Add a note']) and 'Just scanned' not in m, m)
    shot(pg, 'Scanyes')
    comes(pg, ask(ANA)); go(pg, 5000)
    check('the next one waits while it shows', 'You and Lee are connected' in text(pg), text(pg))
    pg.locator(SHEET).get_by_role('button', name='Done', exact=True).dblclick(); go(pg, 300)
    check('Done: the next comes up, and the second half of a double press does nothing to it', 'Connect with Ana?' in text(pg) and not calls(pg, 'connection_decline'), text(pg))
    press(pg, 'Not now')
    check('Not now: that one alone, and back to the card', calls(pg, 'connection_decline') == [{'p_connection': 'c-u5'}] and pg.locator(SHEET).count() == 0, text(pg))
    go(pg, 9000); check('and it doesn’t come up again', pg.locator(SHEET).count() == 0)
    check('the focus is back on the card', not in_sheet(pg) and at(pg) != 'BODY', at(pg))
    pg.evaluate("t => { const M = window.__MOCK; M.notNows = []; M.tables.connections.find(c => c.id === 'c-u5').created_at = t; }", T0.isoformat()); go(pg, 5000)
    check('until they scan it again', 'Connect with Ana?' in text(pg), text(pg)); c.close()

    # ---------- which requests come up ----------
    c, pg = opened(mock([ask(ANA, ago(minutes=1)), ask(LEE, ago(minutes=2)), ask(KIM, ago(hours=2))]))
    check('two scans from a moment before the card opened: the oldest first', 'Connect with Lee?' in text(pg), text(pg))
    press(pg, 'Not now'); check('then the other', 'Connect with Ana?' in text(pg), text(pg))
    press(pg, 'Not now'); go(pg, 5000); check('one from hours ago isn’t “just scanned”: it waits on Contacts', pg.locator(SHEET).count() == 0, text(pg)); c.close()
    c, pg = opened(mock([ask(), ask(KIM, source='app')], asks={}))
    comes(pg, ask(ANA), {'in_person': False}); go(pg, 9000)
    check('an opened link, or a request from the app, isn’t said to be a scan', pg.locator(SHEET).count() == 0, text(pg)); c.close()
    c, pg = opened(mock()); comes(pg, ask(KIM), {'in_person': True, 'card': {'kind': 'work', 'business': 'Box Brats'}}); go(pg, 5000); m = text(pg)
    check('someone who shows a name and picture only: no handle, and no empty line', 'Kim Sato' in m and '@' not in m and pg.locator(SHEET + ' .cardhead p').count() == 1, m)
    press(pg, 'Accept'); m = text(pg)
    check('a work card is named, as plain words', 'Kim scanned your Box Brats card · ' in m and pg.locator(SHEET + ' .cardrows a').count() == 0, m)
    check('no email to show: no row for it', 'Email' not in m and 'EMAIL' not in m, m); shot(pg, 'Scanyes-work'); c.close()
    for path, what in [('#/b/boxbrats/card', 'a business’s card'), ('#/profile', 'your profile'), ('#/contacts', 'Contacts')]:
        c, pg = opened(mock([ask()]), path); n = checks(pg); go(pg, 13000)
        check(what + ': no checks and no sheet', checks(pg) == n and pg.locator(SHEET).count() == 0, checks(pg)); c.close()

    # ---------- closing without an answer ----------
    c, pg = opened(mock([ask()])); go(pg, 600); pg.keyboard.press('Escape'); go(pg, 9000)
    check('Escape closes it, answers nothing, and it doesn’t come back', pg.locator(SHEET).count() == 0 and not calls(pg, 'connection_decline') and not calls(pg, 'connection_accept') and pg.url.endswith('#/card') and pg.locator('.showcard').count() == 1, pg.url)
    pg.evaluate("location.hash = '#/contacts'"); go(pg, 2500)
    check('it’s still waiting on Contacts', pg.locator('.reqrow').count() == 1); c.close()

    # ---------- it goes, or is answered elsewhere, while it's up ----------
    c, pg = opened(mock([ask()])); goes(pg, 'c-u3'); go(pg, 5000); m = text(pg)
    check('taken back while it’s up: it says so, as drawn', 'Just scanned' not in m and all(x in m for x in ['This request is no longer available', 'Lee Ward', 'You can ask Lee to connect instead.', 'Ask to connect', 'Close']) and 'comfortable' not in m, m)
    shot(pg, 'Scanask-gone'); press(pg, 'Ask to connect'); m = text(pg)
    check('Ask to connect sends an ordinary request', [x.get('p_source') for x in calls(pg, 'connect_request')] == ['app'] and 'Sent' in m and 'We’ve asked Lee. You’re connected as soon as Lee accepts.' in m and 'Ask to connect' not in m and 'Just scanned' not in m, m)
    shot(pg, 'Scanask-gone-after'); press(pg, 'Close'); check('Close: the card', pg.locator(SHEET).count() == 0); c.close()
    for say, put in [('Lee isn’t available to connect.', {'blockedBy': [LEE]}), ('You can’t ask Lee again until ' + (lambda d: f'{d.day} {d:%b}' + ('' if d.year == T0.astimezone().year else f' {d.year}'))((T0 + datetime.timedelta(days=9)).astimezone()), {'waits': {LEE: (T0 + datetime.timedelta(days=9)).isoformat()}})]:
        c, pg = opened(mock([ask()], **put)); goes(pg, 'c-u3'); go(pg, 5000); press(pg, 'Ask to connect'); m = text(pg)
        check('asked, and it can’t go: “' + say.strip() + '”', say in m and 'Just scanned' not in m and 'Sent' not in m and 'Ask to connect' not in m and 'Close' in m, m); shot(pg, 'Scanask-gone-' + ('blocked' if 'blockedBy' in put else 'wait')); c.close()
    c, pg = opened(mock([ask()])); goes(pg, 'c-u3'); go(pg, 5000); pg.evaluate("window.__rpcError = { connect_request: { code: 'FS429', message: 'limit' } }"); press(pg, 'Ask to connect')
    check('the day’s limit is said, and nothing is said to be sent', '20 requests today' in pg.locator('dialog.reqlimitdlg').inner_text() and 'Sent' not in text(pg)); c.close()
    c, pg = opened(mock([ask()])); goes(pg, 'c-u3'); press(pg, 'Accept')
    check('taken back between the check and the press: the same words', 'This request is no longer available' in text(pg) and 'connected' not in text(pg), text(pg)); press(pg, 'Close'); c.close()
    c, pg = opened(mock([ask()])); goes(pg, 'c-u3'); press(pg, 'Not now'); check('Not now on one that has gone: the card, and no words', pg.locator(SHEET).count() == 0, text(pg)); c.close()
    c, pg = opened(mock([ask()])); goes(pg, 'c-u3'); comes(pg, ask(id='c-new', at=T0.isoformat())); go(pg, 5000)
    check('taken back and scanned again: still asking', 'Connect with Lee?' in text(pg), text(pg)); press(pg, 'Accept')
    check('and Accept answers the new one', calls(pg, 'connection_accept') == [{'p_connection': 'c-new'}] and 'You and Lee are connected' in text(pg), calls(pg, 'connection_accept')); c.close()
    c, pg = opened(mock([ask()])); pg.evaluate("window.__MOCK.tables.connections[0].status = 'accepted'"); go(pg, 5000)
    check('accepted on another device: you’re connected', 'You and Lee are connected' in text(pg) and not calls(pg, 'connection_accept'), text(pg)); c.close()
    c, pg = opened(mock([ask(), ask(ANA, ago(seconds=2))])); pg.evaluate("window.__MOCK.notNows = ['c-u3']"); go(pg, 5000)
    check('Not now on another device: on to the next, with nothing said', 'Connect with Ana?' in text(pg), text(pg)); c.close()

    # ---------- answers that don't arrive ----------
    c, pg = opened(mock([ask()])); pg.evaluate("window.__rpcHang = { connection_accept: true }"); press(pg, 'Accept', ms=10000)
    check('Accept with no answer yet: it says nothing, and stays down', 'Connect with Lee?' in text(pg) and pg.locator(SHEET + ' [aria-busy]').count() == 1)
    pg.keyboard.press('Escape'); go(pg, 25000); m = text(pg)
    check('none at all: it didn’t send, and can be pressed again', 'That didn’t send. It’s probably your connection. Try once more.' in m and pg.locator(SHEET + ' [aria-busy]').count() == 0, m); shot(pg, 'Scanask-notsent')
    check('the focus stays on the button', 'Accept' in at(pg), at(pg))
    pg.evaluate("window.__rpcHang = {}"); press(pg, 'Accept'); check('the next press accepts', 'You and Lee are connected' in text(pg), text(pg)); c.close()
    c, pg = opened(mock([ask()])); pg.evaluate("window.__rpcHang = { connection_accept: true }; setTimeout(() => { window.__MOCK.tables.connections[0].status = 'accepted'; }, 3000)"); press(pg, 'Accept', ms=30000)
    check('no answer, but it landed: connected', 'You and Lee are connected' in text(pg), text(pg)); c.close()
    c, pg = opened(mock([ask()])); pg.evaluate("window.__rpcHang = { connection_decline: true }"); press(pg, 'Not now', ms=35000)
    check('Not now that didn’t send says so', 'That didn’t send.' in text(pg), text(pg)); c.close()
    c, pg = opened(mock([ask()]), init="window.__rpcFailIf = n => n === 'contact_emails' && !window.__ok;"); press(pg, 'Accept', ms=4000)
    check('the email can’t load: it says so, with a way to try again', 'You and Lee are connected' in text(pg) and 'Couldn’t load this. It’s probably your connection.' in text(pg), text(pg)); shot(pg, 'Scanyes-noemail')
    pg.evaluate('window.__ok = true'); press(pg, 'Try again'); check('and then it’s there', 'lee@longwhite.example' in text(pg), text(pg)); c.close()

    # ---------- the checks themselves ----------
    c, pg = opened(mock()); pg.evaluate("window.__rpcHang = { asks_for_me: 1 }"); go(pg, 4000); n = checks(pg); go(pg, 6000)
    check('never a second check while one is unanswered', checks(pg) == n, (n, checks(pg)))
    go(pg, 12000); check('given up after eight seconds, and tried again', checks(pg) > n); c.close()
    c, pg = opened(mock(), init="window.__times = [];"); pg.evaluate("window.__rpcFailIf = (n, a) => n === 'asks_for_me' && !window.__up && window.__times.push(Date.now())"); go(pg, 130000)
    gaps = pg.evaluate("window.__times.slice(1).map((x, i) => Math.round((x - window.__times[i]) / 1000))")
    check('failures wait longer each time, up to half a minute, and say nothing', gaps[:4] == [8, 16, 30, 30] and pg.locator(SHEET).count() == 0 and pg.locator('.flash').count() == 0, gaps)
    pg.evaluate('window.__up = true'); comes(pg, ask()); go(pg, 31000); check('back again: the scan comes up', 'Connect with Lee?' in text(pg)); c.close()
    c, pg = opened(mock()); vis(pg, 'hidden'); n = checks(pg); go(pg, 60000); check('hidden: no checks', checks(pg) == n, checks(pg) - n)
    comes(pg, ask(at=(T0 + datetime.timedelta(seconds=40)).isoformat())); vis(pg, 'visible'); go(pg, 300); check('showing again: a check at once', checks(pg) == n + 1 and 'Connect with Lee?' in text(pg), checks(pg) - n); c.close()
    c, pg = opened(mock()); pg.evaluate("window.__MOCK.session = { user: { id: 'u5', email: 'ana@post.example' } }; window.__authCb('SIGNED_IN', window.__MOCK.session)"); go(pg, 100); n = checks(pg)
    comes(pg, dict(ask(), addressee=ANA)); go(pg, 13000); check('another member signed in here: no checks for them on the last one’s card', checks(pg) == n and pg.locator('dialog.asksheet').count() == 0, checks(pg) - n); c.close()
    m = mock(); m['tables']['work_emails'] = [{'id': 'w1', 'profile_id': ME, 'email': 'sam@boxbrats.example', 'business_id': 'b1', 'position': 0}]
    c, pg = opened(m); pg.locator('.facetabs .face').nth(1).click(); go(pg, 3000); n = checks(pg); go(pg, 12000); d = checks(pg) - n
    check('another of your cards picked: one set of checks, not two', d == 3, d); c.close()
    c, pg = opened(mock([ask()])); pg.evaluate("location.hash = '#/contacts'"); go(pg, 1500); n = checks(pg)
    check('leaving the card takes the sheet with it', pg.locator('dialog.asksheet').count() == 0 and pg.locator('.reqrow').count() == 1)
    go(pg, 13000); check('and the checks stop', checks(pg) == n, checks(pg) - n); c.close()
    c, pg = opened(mock([ask()])); pg.evaluate("window.__rpcSlow = { connection_accept: 2000 }"); press(pg, 'Accept', ms=100)
    pg.evaluate("window.__MOCK.session = null; window.__authCb && window.__authCb('SIGNED_OUT', null)"); go(pg, 1000); n = checks(pg); go(pg, 13000)
    check('signed out: no sheet, no checks, and nothing said', pg.locator('dialog.asksheet').count() == 0 and checks(pg) == n and pg.locator('.flash').count() == 0, (checks(pg) - n, pg.locator('dialog.asksheet').count())); c.close()

    # ---------- a note, sounds, and what's behind the card ----------
    c, pg = opened(mock([ask()])); press(pg, 'Accept'); press(pg, 'Add a note'); ed = pg.locator(SHEET + ' .editor')
    check('Add a note opens today’s note box in the sheet, with the focus in it', ed.count() == 1 and 'editor' in at(pg), at(pg)); shot(pg, 'Scanyes-note')
    check('while it’s open, Save is the only pink button, with no Done or Add a note above it', pg.locator(SHEET + ' .btn.pink:visible').all_inner_texts() == ['Save'] and pg.locator(SHEET + ' .askbtns:visible').count() == 0, text(pg))
    press(pg, 'Cancel'); check('Cancel brings them back', pg.locator(SHEET + ' .askbtns:visible').count() == 1); pg.locator(SHEET + ' .askbtns').get_by_role('button', name='Add a note', exact=True).click(); go(pg, 300)
    pg.keyboard.type('Met at the bar'); pg.keyboard.press('Escape'); go(pg, 300); lost = pg.locator('dialog.notelost')
    check('a note that’s been started isn’t lost to a press: it asks, with Keep writing first', lost.count() == 1 and 'Keep writing' in at(pg), at(pg)); shot(pg, 'Scanyes-note-ask')
    pg.keyboard.press('Enter'); go(pg, 300); [pg.wait_for_timeout(100) for _ in range(40) if lost.count()]   # a slow machine: wait for the question to close, up to 4 s more
    check('Keep writing keeps it', lost.count() == 0 and ed.inner_text().strip() == 'Met at the bar', text(pg))
    pg.keyboard.press('Escape'); go(pg, 300); lost.locator('.btn.danger').click()
    for _ in range(40):   # once the question's answer has landed. Failed once on GitHub with 300 ms (1 Jan), never again on the Mac: if it does, it says what was open
        go(pg, 200)
        if pg.locator('dialog[open].asksheet').count() == 0: break
    check('thrown away: the card', pg.locator('dialog[open].asksheet').count() == 0, pg.evaluate("[...document.querySelectorAll('dialog[open]')].map(x => x.className + ': ' + x.innerText.slice(0, 200))")); c.close()
    c, pg = opened(mock([ask()])); press(pg, 'Accept'); press(pg, 'Add a note'); pg.keyboard.type('Met at the bar'); pg.keyboard.press('Escape'); go(pg, 300); pg.evaluate("location.hash = '#/contacts'"); go(pg, 1500)
    check('leaving the card takes that question too', pg.locator('dialog[open]:not(.showdlg)').count() == 0); c.close()
    c, pg = opened(mock([ask()])); press(pg, 'Accept'); press(pg, 'Add a note'); pg.keyboard.type('Met at the bar'); pg.evaluate('window.__upsertFail = { conversation_links: true }'); press(pg, 'Save'); go(pg, 2500)
    half = pg.evaluate('(window.__MOCK.tables.conversations || []).length'); pg.evaluate('window.__upsertFail = {}'); pg.keyboard.press('Escape'); go(pg, 600); pg.locator('dialog.notelost .btn.danger').click(); go(pg, 1500)
    check('one half saved, then thrown away with the sheet: nothing is left behind', half == 1 and pg.evaluate('window.__MOCK.tables.conversations.length') == 0 and pg.locator(SHEET).count() == 0, half); c.close()
    c, pg = opened(mock([ask()])); press(pg, 'Accept'); press(pg, 'Add a note'); pg.keyboard.type('Met at the bar')
    press(pg, 'Save'); w = [x for x in pg.evaluate('window.__writes || []') if x['table'] in ('conversations', 'conversation_links')]
    check('it saves, about Lee, and says so in the sheet', len(w) >= 2 and LEE in json.dumps(w) and pg.locator(SHEET + ' .flash').count() == 1, w); c.close()
    c, pg = opened(mock([ask()])); pg.evaluate("window.__saved = 0; document.addEventListener('saved', () => window.__saved++, true)"); press(pg, 'Accept')
    check('Accept has no sound of its own', pg.evaluate('window.__saved') == 0); press(pg, 'Done'); check('Done says it has worked, once', pg.evaluate('window.__saved') == 1 and pg.locator(SHEET).count() == 0); c.close()
    if WIDE:
        c, pg = opened(mock([ask()]), '#/contacts'); check('Contacts has the request', pg.locator('.reqrow').count() == 1)
        pg.evaluate("location.hash = '#/card'"); go(pg, 2500); press(pg, 'Accept'); press(pg, 'Done'); pg.locator('.showtop a.iconbtn').click(); go(pg, 2500)
        check('closed after Accept: Contacts as it now is', pg.locator('.showdlg').count() == 0 and pg.url.endswith('#/contacts') and pg.locator('.reqrow').count() == 0 and pg.locator('main .contacts7c').count() == 1, pg.url)
        pg.evaluate("document.querySelector('main').dataset.same = '1'; location.hash = '#/card'"); go(pg, 2500); pg.locator('.showtop a.iconbtn').click(); go(pg, 1000)
        check('closed with nobody accepted: the page as it was', pg.evaluate("document.querySelector('main').dataset.same") == '1'); c.close()
        c, pg = opened(mock([ask()]), '#/contacts'); pg.evaluate("document.querySelector('main').append(document.createElement('textarea'))"); pg.locator('main > textarea').click(); pg.keyboard.type('half a note'); pg.evaluate("location.hash = '#/card'"); go(pg, 2500); press(pg, 'Accept'); press(pg, 'Done'); pg.locator('.showtop a.iconbtn').click(); go(pg, 1500)
        check('but never over something being typed', pg.locator('main > textarea').count() == 1); c.close()

    # ---------- a late answer belongs to the sheet it was pressed on ----------
    two = lambda: mock([ask(), ask(ANA, ago(seconds=2))])
    def closed_early(slow):   # Lee's has gone; Ask to connect, then Close before the answer: Ana's is up
        c, pg = opened(two(), init='window.__rpcSlow = ' + json.dumps(slow) + ';'); goes(pg, 'c-u3'); go(pg, 5000)
        press(pg, 'Ask to connect', ms=300); press(pg, 'Close', ms=300); return c, pg
    c, pg = closed_early({'connect_request': 4000}); before = text(pg); go(pg, 5000)
    check('asked, then closed before the answer: the next one stays up, and nothing is said about the last', 'Connect with Ana?' in before and 'Connect with Ana?' in text(pg) and 'Lee' not in text(pg) and pg.locator('.flash').count() == 0 and len(calls(pg, 'connect_request')) == 1, text(pg))
    press(pg, 'Accept'); check('and Accept is the next one’s own', 'You and Ana are connected' in text(pg), text(pg)); c.close()
    for fails, what in [({'code': 'XX', 'message': 'no'}, 'failing'), ({'code': 'FS429', 'message': 'limit'}, 'at the day’s limit')]:
        c, pg = closed_early({'connect_request': 4000, 'connection_accept': 7000}); pg.evaluate("e => { window.__rpcError = { connect_request: e }; }", fails)
        press(pg, 'Accept', ms=4500)
        check('the last one’s, ' + what + ', leaves the next one’s press down and says nothing', 'Connect with Ana?' in text(pg) and pg.locator(SHEET + ' [aria-busy]').count() == 1 and pg.locator('.flash').count() == 0 and pg.locator('dialog.reqlimitdlg').count() == 0, text(pg))
        pg.locator(SHEET).get_by_role('button', name='Not now', exact=True).click(); go(pg, 6000)
        check('so it’s answered once', not calls(pg, 'connection_decline') and 'You and Ana are connected' in text(pg), text(pg)); c.close()
    c, pg = opened(two(), init='window.__rpcSlow = { contact_emails: 4000 };'); press(pg, 'Accept'); press(pg, 'Done', ms=300); press(pg, 'Accept', ms=600)
    m = text(pg); go(pg, 2500); check('an email that comes late isn’t shown for the next person', 'You and Ana are connected' in m and 'lee@' not in text(pg), text(pg)); go(pg, 4000)
    check('whose own then comes', 'ana@post.example' in text(pg) and 'lee@' not in text(pg), text(pg)); c.close()

    # ---------- how old a scan is ----------
    c, pg = opened(mock(), init="window.__rpcFailIf = n => n === 'asks_for_me' && !!window.__down;"); pg.evaluate('window.__down = true'); go(pg, 40000); pg.clock.fast_forward(3 * 3600 * 1000); go(pg, 1000)
    comes(pg, ask(at=(T0 + datetime.timedelta(minutes=5)).isoformat())); pg.evaluate('window.__down = false'); go(pg, 31000)
    check('checks that failed for hours, then worked: an old scan isn’t “just scanned”', pg.locator(SHEET).count() == 0, text(pg)); c.close()
    answer = lambda pg, at: pg.evaluate("async at => { if (!window.__client?.global?.fetch) return; const was = window.fetch; window.fetch = async () => new Response('[]', { headers: { date: new Date(at).toUTCString() } }); await window.__client.global.fetch('/'); window.fetch = was; }", at.isoformat())
    for ahead, what in [(10, 'slow'), (-10, 'fast')]:
        real = T0 + datetime.timedelta(minutes=ahead)
        c, pg = opened(mock()); answer(pg, real); comes(pg, ask(at=(real - datetime.timedelta(seconds=5)).isoformat())); go(pg, 5000)
        check(f'a phone’s clock ten minutes {what}: a scan still comes up, by the time on the answers', 'Connect with Lee?' in text(pg), text(pg)); c.close()
        c, pg = opened(mock()); answer(pg, real); comes(pg, ask(at=(real - datetime.timedelta(minutes=8)).isoformat())); go(pg, 5000)
        check(f'and ten minutes {what}, an eight-minute-old one doesn’t', pg.locator(SHEET).count() == 0, text(pg)); c.close()
    c, pg = opened(mock([ask(at=(T0 + datetime.timedelta(minutes=10)).isoformat()), ask(ANA, (T0 + datetime.timedelta(minutes=3)).isoformat())]))
    check('no time on the answers, and a slow phone: the latest scan comes up, and one seven minutes older doesn’t', 'Connect with Lee?' in text(pg), text(pg)); press(pg, 'Not now'); check('(only that one)', pg.locator(SHEET).count() == 0, text(pg)); c.close()

    # ---------- a started note, and Escape again and again ----------
    c, pg = opened(mock([ask()])); press(pg, 'Accept'); press(pg, 'Add a note'); pg.keyboard.type('Met at the bar'); kept = []
    for _ in range(7): pg.keyboard.press('Escape'); go(pg, 300); kept.append(pg.locator(SHEET + ' .editor').count() and pg.locator(SHEET + ' .editor').inner_text().strip())
    check('Escape seven times: the note is still there', kept == ['Met at the bar'] * 7, kept)
    pg.evaluate(f"document.querySelector('{SHEET}').close()"); go(pg, 300)
    check('closed by the browser itself: it’s back, asking', pg.locator(SHEET + ' .editor').count() == 1 and pg.locator('dialog.notelost').count() == 1, text(pg)); c.close()

    # ---------- the page behind ----------
    if WIDE:
        shut = lambda pg: (pg.locator('.showtop a.iconbtn').click(), go(pg, 2500))
        def behind(how):   # Contacts, drawn before the scan
            c, pg = opened(mock([dict(ask(ANA), status='accepted', accepted_at=ago(days=3))]), '#/contacts'); had = pg.locator('.reqrow').count()
            pg.evaluate("location.hash = '#/card'"); go(pg, 2500); comes(pg, ask()); go(pg, 5000); how(pg); shut(pg); n = pg.locator('.reqrow').count(); c.close(); return had, n
        got = behind(lambda pg: (pg.keyboard.press('Escape'), go(pg, 600))); check('an ask closed with Escape: Contacts has it once the card closes', got == (0, 1), got)
        c, pg = opened(mock([ask()]), '#/contacts'); had = pg.locator('.reqrow').count(); pg.evaluate("location.hash = '#/card'"); go(pg, 2500); goes(pg, 'c-u3'); go(pg, 5000); said = 'no longer available' in text(pg); press(pg, 'Close'); shut(pg)
        check('one a check found gone: Contacts doesn’t have it once the card closes', had == 1 and said and pg.locator('.reqrow').count() == 0, (had, said, pg.locator('.reqrow').count())); c.close()
        ana = dict(ask(ANA), status='accepted', accepted_at=ago(days=3)); held = lambda pg: pg.evaluate("[...document.querySelectorAll('main input')].map(x => x.value)")
        for n, box in enumerate(['How you met', 'a tag']):
            for name in ['Accept', 'Not now']:
                c, pg = opened(mock([ask(), ana]), '#/m/ana'); go(pg, 2000)
                if n: pg.locator('#tab-notes').click(); pg.locator('.addtag').click()
                else: pg.locator('.phow button').click()
                go(pg, 400); pg.locator('main .ctags input' if n else 'main .phow input').click(); pg.keyboard.type('hello there'); go(pg, 300); pg.evaluate("location.hash = '#/card'"); go(pg, 2500)
                press(pg, name)
                if name == 'Accept': press(pg, 'Done')
                shut(pg); check(f'{box}, typed and not saved, is still there after {name}', 'hello there' in held(pg), held(pg)); c.close()
        c, pg = opened(mock([ask(), ana]), '#/m/ana'); go(pg, 2000); pg.locator('.phow button').click(); go(pg, 800); pg.locator('main .phow input').click(); pg.keyboard.type('x'); pg.keyboard.press('Backspace')
        pg.evaluate("document.querySelector('main').dataset.same = '1'; location.hash = '#/card'"); go(pg, 2500); press(pg, 'Not now'); shut(pg)
        check('a box put back to what it was holds nothing up: the page is read again', pg.evaluate("document.querySelector('main').dataset.same") is None); c.close()
        for where, box in [('Contacts’ own', 'main input[type=search]'), ('the menu’s', '.side-search input')]:
            c, pg = opened(mock([ask()]), '#/contacts'); pg.locator(box + ':visible').first.click(); pg.keyboard.type('Le'); go(pg, 800); had = pg.locator('.reqrow').count()
            pg.evaluate("location.hash = '#/card'"); go(pg, 2500); press(pg, 'Accept'); press(pg, 'Done'); shut(pg)
            check(f'words in {where} search hold nothing up: Contacts as it now is', had == 1 and pg.locator('.reqrow').count() == 0, (had, pg.locator('.reqrow').count())); c.close()
    b.close()
print('errors:', errs)
