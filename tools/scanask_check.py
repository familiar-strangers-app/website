# A scan asks, and both people say yes (new-look 120): the card a link or a scanned code opens, in every state, signed in
# (inside the app's frame) and signed out; pressing Connect, and what's said when it doesn't send; the kept card; which
# share tag each button carries; your sent request (Cancel request, asked for first); the requests waiting for you
# (Accept, Not now, one that has gone); the wait and the day's limit at every Connect button; and the words that say it.
# Usage: python3 tools/scanask_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
# FS_SHOTS=<folder> also saves each state's picture there, named after its drawing.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, re, sys, datetime
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
CODE = '00000000-0000-4000-8000-00000000c0de'
TAG = 'abc12345xy'
ME, SAM, LEE, KIM = 'u1', 'u2', 'u3', 'u4'
NOW = datetime.datetime.now(datetime.timezone.utc)
def ago(**d): return (NOW - datetime.timedelta(**d)).isoformat()
def ahead(**d): return (NOW + datetime.timedelta(**d)).isoformat()
MON = 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split()
MONTH = 'January February March April May June July August September October November December'.split()
def local(iso): return datetime.datetime.fromisoformat(iso).astimezone()
def short(iso): d = local(iso); return f'{d.day} {MON[d.month-1]}' + ('' if d.year == datetime.date.today().year else f' {d.year}')
def long(iso): d = local(iso); return f'{d.day} {MONTH[d.month-1]}'
LINK = f'{BASE}/app/card.html?h=samito&k={CODE}'
CARD = {'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito', 'roles': 'Sound engineer', 'city': 'Auckland', 'email': 'sam@post.example',
        'channels': {'instagram': 'samito.sound'}, 'face': {'id': '00000000-0000-4000-8000-0000000000f1', 'name': 'Night Shift', 'handle': 'nightshift'}, 'member': True}
def mock(session=True, profile=True, **kw):
    people = [{'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito', 'roles': 'Sound engineer', 'city': 'Auckland', 'searchable': True, 'email': 'sam@post.example'},
              {'id': LEE, 'handle': 'leepark', 'first_name': 'Lee', 'last_name': 'Park', 'roles': 'Producer', 'city': 'Busan', 'searchable': True}]
    if profile: people.insert(0, {'id': ME, 'handle': 'tim', 'first_name': 'Tim', 'last_name': 'B', 'code': 't'})
    m = {'session': {'user': {'id': ME, 'email': 'tim@post.example'}} if session else None,
         'tables': {'profiles': people, 'profile_private': [{'id': ME}] if profile else [], 'businesses': [], 'business_members': [], 'work_emails': [], 'connections': kw.pop('conns', [])},
         'rpc': {'public_card': kw.pop('card', CARD), 'am_i_approved': True, 'am_i_admin': False, 'my_signup': None, 'my_card_token': 't', 'my_intros': []}}
    if kw.pop('screen', False): m['tables']['card_shares'] = [{'tag': TAG, 'sharer_id': SAM, 'method': 'show'}]
    m['rpc'].update(kw.pop('rpc', {})); m.update(kw); return m
def conn(who=SAM, mine=True, status='pending', source='scan', at=None, **kw):
    c = {'id': 'c-' + who, 'requester': ME if mine else who, 'addressee': who if mine else ME, 'status': status, 'source': source, 'created_at': at or ago(days=2)}
    c.update(kw); return c
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:600]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def page_for(m, init=''):
        c = b.new_context(viewport={'width': size, 'height': 900})
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(c,u){window.__qr=u;(window.__qrs=window.__qrs||[]).push(u);c.dataset.url=u}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg
    def opened(m, url=None, init='', wait='.scancard'):
        c, pg = page_for(m, init); pg.goto(url or LINK)
        try: pg.wait_for_selector(wait, timeout=15000)
        except Exception as e: errs.append('never opened: ' + str(url or LINK)); print('FAIL never opened', pg.url, pg.locator('body').inner_text()[:300])
        pg.wait_for_timeout(250); return c, pg
    text = lambda pg, sel='main': pg.locator(sel).first.inner_text() if pg.locator(sel).count() else ''
    calls = lambda pg, fn: [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == fn]
    btn = lambda pg, name: pg.get_by_role('button', name=name, exact=True)
    link = lambda pg, name: pg.get_by_role('link', name=name, exact=True)
    kept = lambda pg: json.loads(pg.evaluate("localStorage.getItem('fs_pending_card') || 'null'") or 'null')
    def shot(pg, name):
        if SHOTS: pg.wait_for_timeout(150); pg.screenshot(path=f'{SHOTS}/{name}_{size}.png', full_page=pg.locator('dialog[open]').count() == 0)
    def fits(pg, name):
        w = pg.evaluate('document.documentElement.scrollWidth'); check(name + ': nothing runs off the side', w <= size, w)
    def until_true(pg, js, ms=5000):
        for _ in range(ms // 100):
            if pg.evaluate(js): return True
            pg.wait_for_timeout(100)
        return False
    HINT = 'Sam gets asked too. You’ll both see what the other shares.'

    # ---------- the card's states ----------
    c, pg = opened(mock(), LINK + '&t=' + TAG)
    m = text(pg)
    check('signed in: the card opens inside the app', '/app/#/scan/' in pg.url and pg.locator('.side:visible, .topbar:visible, .phonebar:visible, nav:visible').count() > 0, pg.url)
    check('the card shows what it shows', all(x in m for x in ['Sam Ito', '@samito', 'Sound engineer · Auckland', 'Night Shift', 'sam@post.example', 'samito.sound']), m)
    check('Connect, Save and the line under them', btn(pg, 'Connect with Sam').count() == 1 and btn(pg, 'Save to my phone').count() == 1 and HINT in m, m)
    check('opening asks nobody', not calls(pg, 'ask_by_card') and not calls(pg, 'connect_by_card'))
    st = calls(pg, 'card_state')
    check('where they stand is asked with the link, its tag too', len(st) == 1 and st[0]['args'] == {'p_handle': 'samito', 'p_token': CODE, 'p_face': None, 'p_tag': TAG}, st)
    check('the open is counted once', len(calls(pg, 'open_card')) == 1, calls(pg, 'open_card'))
    check('the card page keeps the tag it was opened with to itself', TAG not in pg.locator('body').inner_html())
    shot(pg, 'Scancard'); fits(pg, 'card')
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox'); m = text(pg)
    check('a press asks: Sent, and what happens next', 'Sent' in m and 'We’ve asked Sam. You’re connected as soon as Sam accepts.' in m, m)
    a = calls(pg, 'ask_by_card')
    check('the press asks once, with the tag', len(a) == 1 and a[0]['args']['p_tag'] == TAG and a[0]['args']['p_token'] == CODE, a)
    check('once sent: Save, no Connect, no details', btn(pg, 'Save to my phone').count() == 1 and pg.locator('.connect').count() == 0 and 'sam@post.example' not in m, m)
    check('the words that answer the press have the focus', pg.evaluate("document.activeElement.getAttribute('role')") == 'status')
    shot(pg, 'Scanwait'); fits(pg, 'sent'); c.close()

    c, pg = opened(mock(conns=[conn()]))
    check('opened again while it waits: Sent, and nothing is asked', 'We’ve asked Sam.' in text(pg) and not calls(pg, 'ask_by_card')); c.close()

    c, pg = opened(mock(session=False, profile=False)); m = text(pg)
    check('signed out: the card, under the public header', '/app/card.html' in pg.url and 'Sam Ito' in m and pg.locator('header select, .pubtop').count() > 0, pg.url)
    check('signed out: sign in, join, save, and the line', all(x in m for x in ['Sign in to connect', 'Join Familiar Strangers', 'Save to my phone', 'Sign in or join, and you’ll come back to Sam’s card.']), m)
    check('signed out: nothing that needs a member is asked', not calls(pg, 'card_state') and not calls(pg, 'ask_by_card'))
    check('signed out: the Join link names the card', link(pg, 'Join Familiar Strangers').get_attribute('href') == f'../join.html?i=samito&k={CODE}')
    shot(pg, 'Scancard_phoneout'); fits(pg, 'signed out')
    btn(pg, 'Sign in to connect').click(); pg.wait_for_url('**/app/'); pg.wait_for_timeout(500)
    check('Sign in keeps the card', (kept(pg) or {}).get('k') == CODE and (kept(pg) or {}).get('by') is None, kept(pg)); c.close()
    c, pg = opened(mock(session=False, profile=False), LINK + '&t=' + TAG)
    check('Join carries the tag, as it did', link(pg, 'Join Familiar Strangers').get_attribute('href') == f'../join.html?i=samito&k={CODE}&t={TAG}')
    pg.evaluate("document.querySelector('a[href*=\"join.html\"]').addEventListener('click', e => e.preventDefault())")
    link(pg, 'Join Familiar Strangers').click()
    check('Join keeps the card too, with its tag', (kept(pg) or {}).get('t') == TAG, kept(pg)); c.close()

    c, pg = opened(mock(profile=False)); m = text(pg)
    check('no profile yet: the card, and what to do first', all(x in m for x in ['Sam Ito', 'Want to connect with Sam?', 'Add your name first, so Sam knows who’s asking. You’ll come back here.', 'Save to my phone']), m)
    check('no profile yet: no Connect', pg.locator('.connect').count() == 0)
    shot(pg, 'Scancard_phonenoprofile'); fits(pg, 'no profile')
    btn(pg, 'Add my name').click(); pg.wait_for_selector('form input[name=first_name]')
    check('Add my name opens the profile form and keeps the card for them', (kept(pg) or {}).get('by') == ME, kept(pg))
    pg.locator('form input[name=handle]').fill('tim_b'); pg.locator('form input[name=first_name]').fill('Tim')
    pg.locator('form button[type=submit]').first.click(); pg.wait_for_selector('.scancard .connect', timeout=8000)
    check('the profile saved: back on the card, nobody asked', '#/scan/samito/' in pg.url and not calls(pg, 'ask_by_card'), pg.url)
    check('the card has been shown: let go', kept(pg) is None, kept(pg)); c.close()

    since = ago(days=40)
    c, pg = opened(mock(conns=[conn(status='accepted', at=since, accepted_at=since)], asks={'c-u2': {'event': {'id': 'e1', 'title': 'Low-key Thursdays'}}})); m = text(pg)
    check('connected: since when and where', 'You’re already connected' in m and f'Since {short(since)}, at Low-key Thursdays.' in m, m)
    check('connected: their page, and Save, no Connect', link(pg, 'Open Sam’s page').get_attribute('href') == '#/m/samito' and pg.locator('.connect').count() == 0)
    shot(pg, 'Scancard_phoneconnected'); fits(pg, 'connected'); c.close()
    c, pg = opened(mock(conns=[conn(status='accepted', at=since, accepted_at=since)]))
    check('connected with no event: the date alone', f'Since {short(since)}.' in text(pg), text(pg)); c.close()

    c, pg = opened(mock(card={**CARD, 'handle': 'tim', 'first_name': 'Tim'}), LINK.replace('samito', 'tim')); m = text(pg)
    check('their own card says so', 'This is your card' in m and 'It’s what people see when they scan your code or open your link.' in m, m)
    check('their own card: show the code, choose what’s on it, nothing else', link(pg, 'Show my code').get_attribute('href') == '#/card' and link(pg, 'Choose what’s on it').get_attribute('href') == '#/profile' and pg.locator('.scancard button').count() == 0)
    shot(pg, 'Scancard_phoneown'); fits(pg, 'own card'); c.close()

    until = ahead(days=30)
    c, pg = opened(mock(waits={SAM: until})); m = text(pg)
    check('after a cancelled request: from when, and the way that still works', f'You can’t ask Sam again until {long(until)}' in m and 'You cancelled your last request. If you’re with Sam, you can scan the code on Sam’s phone.' in m, m)
    check('after a cancelled request: Save, no Connect', pg.locator('.connect').count() == 0 and btn(pg, 'Save to my phone').count() == 1)
    shot(pg, 'Scancard_phonewait'); fits(pg, 'wait'); c.close()
    c, pg = opened(mock(waits={SAM: until}, screen=True), LINK + '&t=' + TAG)
    check('the wait doesn’t hold for the code on their screen', pg.locator('.connect').count() == 1); c.close()

    c, pg = opened(mock(card=None), wait='main'); pg.wait_for_timeout(600)
    check('a card that’s gone says so', "This card doesn't work any more" in text(pg), text(pg)); c.close()
    c, pg = opened(mock(), f'{BASE}/app/card.html?h=samito&k=nope', wait='main'); pg.wait_for_timeout(600)
    check('a link with no real code says so', "This card doesn't work any more" in text(pg), text(pg)); c.close()
    c, pg = opened(mock(), LINK)
    pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(600)
    check('leaving the card for the app works', '#/contacts' in pg.url and pg.locator('.scancard').count() == 0); c.close()

    # ---------- the press ----------
    back = ago(days=1)
    c, pg = opened(mock(conns=[conn(mine=False, at=back)])); m = text(pg)
    check('someone who asked you: the ordinary card', 'Connect with Sam' in m and HINT in m, m)
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardyes'); m = text(pg)
    check('pressing it connects you both', 'You and Sam are connected' in m and 'Email' in m.replace('EMAIL', 'Email') and 'sam@post.example' in m, m)
    check('how you met: they scanned yours', f'Sam scanned your code · {short(back)}' in m, m)
    shot(pg, 'Scandone'); fits(pg, 'done')
    btn(pg, 'Add a note').click(); pg.wait_for_selector('.cardunder textarea, .cardunder form')
    check('Add a note opens the note box for them', pg.locator('.cardunder form').count() == 1); shot(pg, 'Scandone_note')
    btn(pg, 'Introduce').click(); until_true(pg, "/ntroduc/.test((document.querySelector('.cardunder') || {}).innerText || '')")
    check('Introduce opens the introduce box, open', pg.locator('.cardunder > *').first.is_visible() and 'ntroduc' in text(pg, '.cardunder'), text(pg, '.cardunder')); shot(pg, 'Scandone_introduce'); c.close()
    c, pg = opened(mock(conns=[conn(mine=False, at=back)], asks={'c-u2': {'card': {'kind': 'work', 'business': 'Box Brats'}, 'work_email': {'email': 'sam@night.example', 'business': 'Night Shift'}}}))
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardyes'); m = text(pg)
    check('a work card is named', f'Sam scanned your Box Brats card · {short(back)}' in m, m)
    check('a work email is under its business', 'work email · night shift' in m.lower() and 'sam@night.example' in m, m); c.close()

    # no answer: tried again, then where they stand is read before saying it didn't send
    c, pg = opened(mock(), init="window.__rpcFailIf = n => n === 'ask_by_card';")
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardsay', timeout=20000); m = text(pg)
    check('a press that can’t get through says so', 'That didn’t send. It’s probably your connection. Press Connect with Sam again.' in m and 'Sent' not in m.replace('That didn’t send', '') and HINT in m, m)
    check('it was tried three times, and read again after', len(calls(pg, 'ask_by_card')) == 3 and len(calls(pg, 'card_state')) == 2, [len(calls(pg, 'ask_by_card')), len(calls(pg, 'card_state'))])
    check('it’s said as an alert, in red', pg.locator('.cardsay.red[role=alert]').count() == 1)
    shot(pg, 'Scancard_phonefailed'); fits(pg, 'failed')
    pg.evaluate('window.__rpcFailIf = null'); btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox')
    check('pressed again once it’s back: sent', 'We’ve asked Sam.' in text(pg)); c.close()
    c, pg = opened(mock(), init="window.__rpcFailIf = (n, a) => { if (n === 'ask_by_card' && !window.__landed) { window.__landed = 1; const T = window.__MOCK.tables; T.connections.push({id:'cx',requester:'u1',addressee:'u2',status:'pending',source:'scan',created_at:new Date().toISOString()}); } return n === 'ask_by_card'; };")
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox', timeout=20000)
    check('no answer, but it had landed: Sent', 'We’ve asked Sam.' in text(pg) and 'didn’t send' not in text(pg)); c.close()
    c, pg = opened(mock(), init="window.__rpcError = {ask_by_card: {code: '40001', message: 'crossed'}};")
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardsay', timeout=20000)
    check('two answers crossed: once more, then the failed line', len(calls(pg, 'ask_by_card')) == 2 and 'That didn’t send.' in text(pg), len(calls(pg, 'ask_by_card'))); c.close()
    c, pg = opened(mock(), init="window.__rpcError = {ask_by_card: {code: '42501', message: 'not allowed'}};")
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardsay', timeout=20000)
    check('refused: asked once, and not called a connection problem', len(calls(pg, 'ask_by_card')) == 1 and 'probably your connection' not in text(pg)); c.close()
    c, pg = opened(mock(requests={'used': 20, 'resets_at': ahead(hours=5)}))
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardsay'); m = text(pg)
    LIMIT = 'That’s 20 requests today, the most you can send. You can ask Sam tomorrow. Scanning the code on someone’s phone doesn’t count.'
    check('the day’s limit is said, and nothing says sent', LIMIT in m and 'We’ve asked' not in m, m); shot(pg, 'Scancard_limit'); c.close()
    c, pg = opened(mock(requests={'used': 20}, screen=True), LINK + '&t=' + TAG)
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox')
    check('the code on their screen isn’t counted in the limit', 'We’ve asked Sam.' in text(pg)); c.close()

    # ---------- rule 1: the card always opens ----------
    c, pg = opened(mock(), init="window.__rpcFailIf = n => n === 'card_state';", wait='.scancard .connect')
    check('where they stand can’t be read: the card, with Connect', 'Sam Ito' in text(pg) and "doesn't work" not in text(pg))
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox', timeout=15000)
    check('and the press sorts it out', 'We’ve asked Sam.' in text(pg)); c.close()
    c, pg = opened(mock(), init="let n = 0; window.__rpcFailIf = f => f === 'open_card' && ++n < 3;", wait='.scancard .connect')
    check('a card that loads on the third try', 'Sam Ito' in text(pg)); c.close()
    c, pg = opened(mock(), init="window.__rpcFailIf = f => f === 'open_card';"); m = text(pg)
    check('a card that can’t load: the link is fine, Try again', 'The link is fine' in m and btn(pg, 'Try again').count() == 1 and "doesn't work any more" not in m, m)
    pg.evaluate('window.__rpcFailIf = null'); btn(pg, 'Try again').click(); pg.wait_for_selector('.scancard .connect')
    check('Try again opens it', 'Sam Ito' in text(pg)); c.close()

    c, pg = opened(mock(), init="window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 100 }; window.__tableFail = { profiles: true };")
    check('the app can’t load who they are: the card page draws the card, with Connect', '/app/card.html' in pg.url and 'Sam Ito' in text(pg) and btn(pg, 'Connect with Sam').count() == 1, (pg.url, text(pg)[:200]))
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox')
    check('and Connect works there', 'We’ve asked Sam.' in text(pg)); c.close()
    c, pg = opened(mock(conns=[conn(mine=False)]), init="window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 100 }; window.__tableFail = { profiles: true };")
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardyes')
    check('there, the two buttons open their page in the app', link(pg, 'Add a note').get_attribute('href') == './#/m/samito' and link(pg, 'Introduce').count() == 1); c.close()
    c, pg = opened(mock(session=False, profile=False), f'{BASE}/app/#/scan/samito/{CODE}/-/{TAG}')
    check('the app’s own address, signed out: the public card page', '/app/card.html' in pg.url and btn(pg, 'Sign in to connect').count() == 1 and TAG in pg.url, pg.url); c.close()
    c, pg = opened(mock(adm={'backoffice': True, 'staff': True}))
    check('the office account: the card and Save, no Connect', 'Sam Ito' in text(pg) and btn(pg, 'Save to my phone').count() == 1 and pg.locator('.connect').count() == 0, text(pg)); c.close()
    m = mock(); m['tables']['profiles'][0]['deleting_at'] = ago(days=1); c, pg = opened(m)
    check('a hidden account: the card opens, no Connect', 'Sam Ito' in text(pg) and pg.locator('.connect').count() == 0, text(pg)); c.close()

    # ---------- the kept card ----------
    def boot(m, rec, url='/app/', age=0, wait=1500):
        c, pg = page_for(m, "if (!sessionStorage.getItem('s')) { sessionStorage.setItem('s', '1'); const r = %s; if (r) { r.at = Date.now() - %d; localStorage.setItem('fs_pending_card', JSON.stringify(r)); } }" % (json.dumps(rec), age))
        pg.goto(BASE + url); pg.wait_for_timeout(wait); return c, pg
    REC = {'h': 'samito', 'k': CODE, 'f': None, 't': TAG}
    c, pg = boot(mock(), REC)
    check('signed in with a kept card: the card opens, tag and all, nobody asked', f'#/scan/samito/{CODE}/-/{TAG}' in pg.url and pg.locator('.scancard .connect').count() == 1 and not calls(pg, 'ask_by_card'), pg.url)
    check('shown to them: let go', kept(pg) is None, kept(pg))
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox')
    check('the press after sign-in carries the tag', calls(pg, 'ask_by_card')[0]['args']['p_tag'] == TAG); c.close()
    c, pg = boot(mock(), {'h': 'samito', 'k': CODE})
    check('today’s shape of a kept card is still read', '#/scan/samito/' in pg.url and pg.locator('.scancard .connect').count() == 1, pg.url); c.close()
    c, pg = boot(mock(), {**REC, 'by': 'someone-else'})
    check('a card someone else kept isn’t opened', '#/scan/' not in pg.url and kept(pg) is None, (pg.url, kept(pg))); c.close()
    c, pg = boot(mock(), REC, age=25 * 3600 * 1000)
    check('a kept card a day old isn’t opened', '#/scan/' not in pg.url, pg.url); c.close()
    c, pg = page_for(mock(), "localStorage.setItem('fs_pending_card', JSON.stringify(Object.assign(%s, {at: Date.now()}))); window.__rpcFailIf = f => f === 'open_card';" % json.dumps(REC))
    pg.goto(BASE + '/app/'); pg.wait_for_selector('.scancard', timeout=15000)
    check('a kept card that couldn’t load stays kept', (kept(pg) or {}).get('k') == CODE, kept(pg)); c.close()
    c, pg = boot(mock(profile=False), REC)
    check('no profile yet: the kept card opens and becomes theirs', '#/scan/' in pg.url and 'Want to connect with Sam?' in text(pg) and (kept(pg) or {}).get('by') == ME, (pg.url, kept(pg))); c.close()
    c, pg = page_for(mock(session=False), "localStorage.setItem('fs_pending_card', JSON.stringify(Object.assign(%s, {at: Date.now()})));" % json.dumps(REC))
    pg.goto(BASE + '/app/'); pg.wait_for_timeout(700)
    pg.evaluate("window.__MOCK.session = {user: {id: 'u1', email: 'tim@post.example'}}; window.__authCb('SIGNED_IN', window.__MOCK.session)")
    try: pg.wait_for_selector('.scancard .connect', timeout=8000)
    except Exception: pass
    check('signing in brings them back to the card, nobody asked', '#/scan/' in pg.url and pg.locator('.scancard .connect').count() == 1 and not calls(pg, 'ask_by_card'), pg.url); c.close()

    # ---------- which tag goes where ----------
    c, pg = page_for(mock(), "window.print = () => { window.__printed = (window.__printed || 0) + 1; }; window.__copied = []; Object.defineProperty(navigator, 'clipboard', {value: {writeText: async u => { window.__copied.push(u); }}}); navigator.share = async o => { window.__shared = o.url; };")
    pg.goto(BASE + '/app/#/card'); pg.wait_for_selector('.showcard .qr'); until_true(pg, "!!document.querySelector('.qr.onscreen').dataset.url")
    tagof = lambda u: re.search(r'[?&]t=([a-z0-9]+)', u or '')[1]
    shares = lambda: {r['args']['p_method']: r['args']['p_tag'] for r in calls(pg, 'record_share')}
    screen = pg.locator('.qr.onscreen').get_attribute('data-url'); seen = tagof(screen)
    check('the code on screen is a saved "show"', shares() == {'show': seen}, shares())
    check('“Scan to connect. You both say yes.”', 'Scan to connect. You both say yes.' in text(pg)); shot(pg, 'Scancode')
    written = pg.locator('.linkbox .url').inner_text()
    check('the link written under it carries another tag', tagof(written) != seen, written)
    pg.locator('.acts .act', has_text='Copy').click(); pg.wait_for_timeout(150)
    copied = pg.evaluate('window.__copied[0]')
    check('Copy copies the link that’s written, as a copy', copied == written and shares().get('copy') == tagof(written), (copied, shares()))
    pg.locator('.acts .act', has_text='Send').click(); pg.wait_for_timeout(150)
    check('Send has its own', shares().get('send') == tagof(pg.evaluate('window.__shared')) and shares()['send'] not in (seen, shares()['copy']), shares())
    pg.locator('.acts .act', has_text='Save').click(); pg.wait_for_timeout(300)
    check('Save QR has its own', shares().get('save_qr') == tagof(pg.evaluate('window.__qr')) and shares()['save_qr'] != seen, shares())
    pg.locator('.acts .act', has_text='Print').click(); pg.wait_for_timeout(300)
    check('Print has its own, on the paper', pg.evaluate('window.__printed') == 1 and shares().get('print') == tagof(pg.locator('.qr.forprint').get_attribute('data-url')) and shares()['print'] != seen, shares())
    check('the code on screen never changed', pg.locator('.qr.onscreen').get_attribute('data-url') == screen and pg.locator('.qr.onscreen').is_visible() and not pg.locator('.qr.forprint').is_visible())
    check('its tag is nowhere else', pg.evaluate("t => [...document.querySelectorAll('main *')].filter(e => e.outerHTML.includes(t) && !e.children.length && !e.matches('.qr.onscreen')).length", seen) == 0 and seen not in text(pg))
    pg.emulate_media(media='print')
    check('on paper: Print’s code, not the screen’s', not pg.locator('.qr.onscreen').is_visible() and pg.locator('.qr.forprint').is_visible()); c.close()
    # a new code made on another device while this app was open: the code drawn next has a tag of its own, saved
    c, pg = page_for(mock()); pg.goto(BASE + '/app/#/card'); pg.wait_for_selector('.qr.onscreen'); until_true(pg, "!!document.querySelector('.qr.onscreen').dataset.url")
    first = pg.locator('.qr.onscreen').get_attribute('data-url')
    pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(500)
    pg.evaluate("window.__MOCK.cards = JSON.parse(JSON.stringify(window.__MOCK.cards)).map(x => Object.assign(x, {code: '00000000-0000-4000-8000-0000000000ee', code_changed_at: new Date().toISOString()}))")
    pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(900)   # reads the cards again, as it does today
    pg.evaluate("location.hash = '#/card'"); pg.wait_for_selector('.qr.onscreen'); until_true(pg, "!!document.querySelector('.qr.onscreen').dataset.url")
    then = pg.locator('.qr.onscreen').get_attribute('data-url'); shows = [r['args']['p_tag'] for r in calls(pg, 'record_share') if r['args']['p_method'] == 'show']
    check('a new code is drawn with a new tag, and that tag is saved', '0000000000ee' in then and tagof(then) != tagof(first) and shows == [tagof(first), tagof(then)], (first, then, shows)); c.close()
    c, pg = page_for(mock(), "window.__rpcHang = {record_share: 1};"); pg.goto(BASE + '/app/#/card'); pg.wait_for_selector('.showcard .qr')
    drew = until_true(pg, "!!document.querySelector('.qr.onscreen').dataset.url")
    check('a share that’s slow to save: the code is drawn all the same', drew); c.close()

    # ---------- your sent request ----------
    sent = ago(days=3)
    def member(who, m, init=''):
        c, pg = page_for(m, init); pg.goto(f'{BASE}/app/#/m/{who}'); pg.wait_for_selector('main .card h1'); pg.wait_for_timeout(500); return c, pg
    c, pg = member('samito', mock(conns=[conn(at=sent)])); m = text(pg)
    again = calls(pg, 'my_requests') and pg.evaluate("window.__MOCK.waits || null")
    check('your request: Sent, and when', 'Sent' in m and f'You asked to connect on {short(sent)}.' in m, m)
    check('how it started', 'how you might know each other' in m.lower() and 'how it started' in m.lower() and f'You scanned Sam’s code · {short(sent)}' in m, m)
    check('what’s to come', 'Contact details will show once you’re connected.' in m, m)
    check('no Connect while it’s out', btn(pg, 'Connect').count() == 0); shot(pg, 'Scansent'); fits(pg, 'your request')
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]'); d = text(pg, 'dialog[open]')
    from_ = re.search(r'again until (\d+ \w+)\.', d)
    check('Cancel request asks first, with the date', 'Cancel your request?' in d and from_ and 'If you meet before then, you can still scan the code on Sam’s phone. Sam isn’t told you cancelled.' in d, d)
    check('nothing sent yet', not calls(pg, 'connection_take_back')); shot(pg, 'Scansent_phonecancel')
    btn(pg, 'Keep it').click(); pg.wait_for_timeout(200)
    check('Keep it keeps it', pg.locator('dialog[open]').count() == 0 and not calls(pg, 'connection_take_back') and btn(pg, 'Cancel request').count() == 1)
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]'); pg.locator('dialog[open]').get_by_role('button', name='Cancel request').click(); pg.wait_for_timeout(900)
    check('taken back, never removed', len(calls(pg, 'connection_take_back')) == 1 and not calls(pg, 'connection_remove'))
    btn(pg, 'Connect').click(); pg.wait_for_selector('dialog[open]'); d = text(pg, 'dialog[open]')
    check('Connect in the wait: from when, never “requested”', from_ and f'you can’t ask sam again until {from_[1]}'.lower() in d.lower() and 'Request sent' not in text(pg) and btn(pg, 'Connect').count() == 1, d); shot(pg, 'wait_dialog'); c.close()
    c, pg = member('samito', mock(conns=[conn(at=sent)]))
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]')
    pg.evaluate("const c = window.__MOCK.tables.connections[0]; c.status = 'accepted'; c.accepted_at = new Date().toISOString();")
    pg.locator('dialog[open]').get_by_role('button', name='Cancel request').click(); pg.wait_for_selector('.askbox[role=status]', timeout=8000); m = text(pg)
    check('they’d already said yes: says so', 'Sam already said yes' in m and 'So you’re connected. If you’d rather not be, you can disconnect. Sam isn’t told.' in m, m)
    shot(pg, 'Scansent_phonetoolate'); fits(pg, 'too late')
    pg.locator('.askbox').get_by_role('button', name='Disconnect').click(); pg.wait_for_selector('dialog[open]')
    check('Disconnect asks first, as it does', pg.locator('dialog[open]').count() == 1); pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    btn(pg, 'Stay connected').click(); check('Stay connected closes it', pg.locator('.askbox').count() == 0 and not calls(pg, 'connection_remove')); c.close()
    c, pg = member('samito', mock(conns=[conn(at=sent)]), "window.__rpcFailIf = n => n === 'connection_take_back';")
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]'); pg.locator('dialog[open]').get_by_role('button', name='Cancel request').click(); pg.wait_for_timeout(6000)
    check('a cancel that can’t get through: still asking, and says so', pg.locator('dialog[open]').count() == 1 and len(calls(pg, 'connection_take_back')) == 3, len(calls(pg, 'connection_take_back'))); shot(pg, 'cancel_failed'); c.close()

    # ---------- requests waiting for you ----------
    def contacts(m, init=''):
        c, pg = page_for(m, init); pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1500); return c, pg
    ask = lambda: conn(LEE, mine=False, at=ago(days=1))
    c, pg = contacts(mock(conns=[ask()])); row = pg.locator('.reqrow'); m = row.inner_text() if row.count() else text(pg)
    check('a request: Accept, Not now, and what each does', all(x in m for x in ['Lee Park', 'Accept', 'Not now', 'You’ll both see what the other shares.', 'Lee isn’t told if you press Not now.']), m)
    shot(pg, 'Nconnect'); fits(pg, 'requests')
    btn(pg, 'Not now').click(); pg.wait_for_timeout(700)
    check('Not now takes it off the list', pg.locator('.reqrow').count() == 0 and len(calls(pg, 'connection_decline')) == 1 and not calls(pg, 'connection_remove'))
    pg.evaluate("location.hash = '#/m/leepark'"); pg.wait_for_timeout(900)
    check('after Not now: Connect on their page, not Accept', btn(pg, 'Connect').count() == 1 and btn(pg, 'Accept').count() == 0, text(pg))
    pg.evaluate("location.hash = '#/scan/leepark/%s'" % CODE); pg.wait_for_selector('.scancard .connect')
    pg.evaluate("location.hash = '#/m/leepark'"); pg.wait_for_selector('main .card.pinned h1'); pg.wait_for_timeout(600); btn(pg, 'Connect').click(); pg.wait_for_timeout(1200)
    check('and pressing Connect connects', pg.evaluate("window.__MOCK.tables.connections[0].status") == 'accepted' and 'Connected' in text(pg), text(pg)[:300]); c.close()
    c, pg = contacts(mock(conns=[ask()])); btn(pg, 'Accept').first.click(); pg.wait_for_timeout(700)
    check('Accept accepts', len(calls(pg, 'connection_accept')) == 1 and pg.locator('.reqrow').count() == 0); c.close()
    c, pg = contacts(mock(conns=[ask()])); pg.evaluate("window.__MOCK.tables.connections = []"); btn(pg, 'Accept').first.click(); pg.wait_for_selector('.saybox.grey', timeout=8000); m = pg.locator('.reqrow').inner_text()
    check('a request that has gone says so', 'This request is no longer available' in m and 'You can ask Lee to connect instead.' in m and btn(pg, 'Accept').count() == 0, m); shot(pg, 'Nconnect_phonegone'); fits(pg, 'gone')
    btn(pg, 'Ask to connect').click(); pg.wait_for_timeout(700); m = pg.locator('.reqrow').inner_text()
    check('Ask to connect asks them', 'We’ve asked Lee. You’re connected as soon as Lee accepts.' in m and len(calls(pg, 'connect_request')) == 1, m); shot(pg, 'Nconnect_phonegone_sent'); c.close()
    c, pg = contacts(mock(conns=[ask()]), "window.__rpcFailIf = n => n === 'connection_accept';"); btn(pg, 'Accept').first.click(); pg.wait_for_timeout(6000)
    check('an Accept that can’t get through: the request stays', pg.locator('.reqrow').count() == 1 and btn(pg, 'Accept').first.is_enabled()); c.close()
    # everywhere else that lists people
    c, pg = page_for(mock(conns=[ask()], notNows=['c-u3'])); pg.goto(BASE + '/app/#/contacts/everyone'); pg.wait_for_timeout(1500)
    check('the directory: no Accept after Not now', btn(pg, 'Accept').count() == 0 and 'Lee Park' in text(pg), text(pg)[:400]); c.close()
    c, pg = page_for(mock(conns=[ask()])); pg.goto(BASE + '/app/#/contacts/everyone'); pg.wait_for_timeout(1500)
    check('the directory: Accept for a live request', btn(pg, 'Accept').count() >= 1, text(pg)[:400])
    if btn(pg, 'Accept').count():
        btn(pg, 'Accept').last.click(); pg.wait_for_timeout(900)
        check('the directory: Accept accepts it', len(calls(pg, 'connection_accept')) == 1 and not calls(pg, 'connect_request'))
    c.close()
    c, pg = member('leepark', mock(conns=[ask()], asks={'c-u3': {'message': 'We met at the pier'}})); m = text(pg)
    check('their page: Accept, with their message', btn(pg, 'Accept').count() == 1 and 'We met at the pier' in m, m)
    pg.evaluate("window.__MOCK.tables.connections = []"); btn(pg, 'Accept').click(); pg.wait_for_selector('dialog[open]')
    check('their page: a request that has gone', 'this request is no longer available' in text(pg, 'dialog[open]').lower()); c.close()
    # the limit at a plain Connect button
    c, pg = member('samito', mock(requests={'used': 20, 'resets_at': ahead(hours=5)})); btn(pg, 'Connect').click(); pg.wait_for_selector('dialog[open]')
    check('the limit at Connect: said, and not “requested”', LIMIT in text(pg, 'dialog[open]') and 'Request sent' not in text(pg)); shot(pg, 'limit_dialog'); c.close()

    # ---------- the words ----------
    for f in ('en', 'ja', 'es-419'):
        s = json.load(open(f'docs/app/i18n/{f}.json'))
        gone = [k for k in ('public.add', 'public.added', 'public.add_retry', 'public.signin_to_add', 'public.profile_to_add', 'public.own_card', 'public.scan_here', 'public.scan_laptop') if k in s]
        check(f'{f}: none of the words that said a scan connects at once', not gone, gone)
    en = json.load(open('docs/app/i18n/en.json'))
    said = [k for k, v in en.items() if isinstance(v, str) and re.search(r'scan', v, re.I) and re.search(r'connects? you|swaps?|at once|instantly', v, re.I)]
    check('en: nothing says a scan connects', not said, said)
    b.close()
print('errors:', errs)
