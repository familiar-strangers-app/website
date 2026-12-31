# A scan asks, and both people say yes (new-look 120): the card a link or a scanned code opens, in every state, signed in
# (inside the app's frame) and signed out; pressing Connect, and what's said when it doesn't send; the kept card; which
# share tag each button carries; your sent request (Cancel request, asked for first); the requests waiting for you
# (Accept, Not now, one that has gone, one answered on another device); the wait and the day's limit at every Connect
# button (the event page's is in guestlink_check.py); and the words that say it.
# Usage: python3 tools/scanask_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
# Also: the card opens just after a release, with a start-up read that never answers or an app file that's lost, and a kept
# card never takes over an address the person opened.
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
            try:
                if pg.evaluate(js): return True
            except Exception as e:   # the page is moving on: ask the next one
                if 'navigation' not in str(e): raise
            pg.wait_for_timeout(100)
        return False
    # where the focus is, in words: the element's tag and text ('BODY' alone when it was lost)
    at = lambda pg: pg.evaluate("(e => e === document.body ? 'BODY' : e.tagName + ' ' + (e.innerText || '').replace(/\\s+/g, ' ').trim())(document.activeElement)")
    def lands(pg, name, want, no=None):
        ok = until_true(pg, "document.activeElement !== document.body", 3000); f = at(pg)
        check(name, ok and want in f and not (no and no in f), f)
    HINT = 'Sam gets asked too. You’ll both see what the other shares.'

    # ---------- the card's states ----------
    c, pg = opened(mock(), LINK + '&t=' + TAG)
    m = text(pg)
    check('signed in: the card opens inside the app', re.search(r'/app/\?v=\d+#/scan/', pg.url) and pg.locator('.side:visible, .topbar:visible, .phonebar:visible, nav:visible').count() > 0, pg.url)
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
    pad = pg.locator('.saybox').evaluate("e => { const s = getComputedStyle(e); return [s.paddingTop, s.paddingBottom, s.paddingLeft]; }")
    check('the Sent box: 16px all round, as drawn', pad == ['16px'] * 3, pad)
    shot(pg, 'Scanwait'); fits(pg, 'sent'); c.close()

    c, pg = opened(mock(conns=[conn()]))
    check('opened again while it waits: Sent, and nothing is asked', 'We’ve asked Sam.' in text(pg) and not calls(pg, 'ask_by_card')); c.close()

    # scanned on their phone while an earlier request is out (Scanwait_phoneagain): ask again, whatever they did with it
    SCANNED = LINK + '&t=' + TAG
    then = ago(days=11)
    AGAIN = f'You asked on {short(then)}. You’ve just scanned the code on Sam’s phone, so you can ask again.'
    seen = []
    for what, put_off in (('never answered', []), ('Not now', ['c-' + SAM])):
        c, pg = opened(mock(conns=[conn(at=then)], notNows=put_off, screen=True), SCANNED); m = text(pg)
        check(what + ': you’ve already asked, when, and a button to ask again', 'You’ve already asked Sam' in m and AGAIN in m and btn(pg, 'Ask Sam again').count() == 1 and btn(pg, 'Save to my phone').count() == 1 and pg.locator('.connect').count() == 0, m)
        check(what + ': the badge, no details, and nobody asked by opening', pg.locator('.badge.asked').count() == 1 and 'sam@post.example' not in m and not calls(pg, 'ask_by_card'), m)
        seen.append(pg.locator('.scancard').inner_html())
        if not put_off: shot(pg, 'Scanwait_phoneagain'); fits(pg, 'ask again')
        btn(pg, 'Ask Sam again').click(); until_true(pg, "document.querySelector('.scancard').innerText.includes('We’ve asked')"); m = text(pg)
        check(what + ': pressed, Sent as the first time, asked once with the tag', m.count('Sent') == 1 and 'already asked' not in m and btn(pg, 'Ask Sam again').count() == 0 and [a['args']['p_tag'] for a in calls(pg, 'ask_by_card')] == [TAG], m)
        check(what + ': the words that answer have the focus', pg.evaluate("document.activeElement.getAttribute('role')") == 'status')
        if not put_off: shot(pg, 'Scanwait_phoneagain_sent')
        c.close()
    check('never answered and Not now look and read the same', seen[0] == seen[1], seen)
    c, pg = opened(mock(conns=[conn(at=then)], screen=True), LINK)
    check('a link that isn’t the code on their phone: Sent, no button', 'We’ve asked Sam.' in text(pg) and btn(pg, 'Ask Sam again').count() == 0); c.close()
    # the same card opened again in this tab is the scan just used; another tab is a new scan
    c, pg = opened(mock(conns=[conn(at=then)], screen=True), SCANNED)
    btn(pg, 'Ask Sam again').click(); until_true(pg, "document.querySelector('.scancard').innerText.includes('We’ve asked')")
    pg.reload(); pg.wait_for_selector('.scancard'); pg.wait_for_timeout(250)
    check('reloaded after asking: Sent', 'We’ve asked Sam.' in text(pg) and btn(pg, 'Ask Sam again').count() == 0, text(pg))
    pg2 = c.new_page(); pg2.goto(SCANNED); pg2.wait_for_selector('.scancard'); pg2.wait_for_timeout(250)
    check('scanned again, in a new tab: the button', btn(pg2, 'Ask Sam again').count() == 1, text(pg2)); c.close()
    c, pg = opened(mock(conns=[conn(at=then)], screen=True), SCANNED, init="Object.defineProperty(window, 'sessionStorage', { get() { throw new Error('blocked'); } });")
    check('a tab that keeps nothing: the card opens', btn(pg, 'Ask Sam again').count() == 1, text(pg))
    btn(pg, 'Ask Sam again').click(); pg.wait_for_timeout(600)
    check('and the press works', 'We’ve asked Sam.' in text(pg) and len(calls(pg, 'ask_by_card')) == 1, text(pg)); c.close()
    # it doesn’t send
    c, pg = opened(mock(conns=[conn(at=then)], screen=True), SCANNED, init="window.__rpcFailIf = n => n === 'ask_by_card';")
    btn(pg, 'Ask Sam again').click(); pg.wait_for_selector('.cardsay', timeout=20000); m = text(pg)
    check('ask again, it didn’t send: says so, and the button stays', 'That didn’t send. It’s probably your connection. Try once more.' in m and 'We’ve asked' not in m and btn(pg, 'Ask Sam again').count() == 1 and pg.locator('.cardsay.red[role=alert]').count() == 1, m)
    shot(pg, 'Scanwait_phoneagain_failed'); fits(pg, 'ask again, failed')
    pg.evaluate("window.__rpcFailIf = n => n === 'ask_by_card' || n === 'card_state'"); btn(pg, 'Ask Sam again').click(); until_true(pg, "(document.querySelector('.cardsay') || {}).innerText?.includes('know if')", 20000); m = text(pg)
    check('ask again, no word at all: it isn’t known', 'We don’t know if that sent. It’s probably your connection. Try once more.' in m and 'didn’t send' not in m, m); shot(pg, 'Scanwait_phoneagain_unsure')
    pg.evaluate('window.__rpcFailIf = null'); btn(pg, 'Ask Sam again').click(); pg.wait_for_timeout(600)
    check('pressed once more when it’s back: Sent', 'We’ve asked Sam.' in text(pg), text(pg)); c.close()
    c, pg = opened(mock(conns=[conn(at=then)], screen=True), SCANNED, init="window.__rpcFailIf = n => { if (n === 'ask_by_card') window.__MOCK.tables.connections[0].created_at = new Date().toISOString(); return n === 'ask_by_card'; };")
    btn(pg, 'Ask Sam again').click(); until_true(pg, "document.querySelector('.scancard').innerText.includes('We’ve asked')", 20000)
    check('ask again, no answer, but it had landed: Sent', 'didn’t send' not in text(pg)); c.close()
    c, pg = opened(mock(conns=[conn(at=then)], screen=True), SCANNED)
    pg.evaluate("window.__MOCK.tables.connections[0].status = 'accepted'"); btn(pg, 'Ask Sam again').click(); pg.wait_for_timeout(600)
    check('they said yes meanwhile: connected', 'You’re already connected' in text(pg), text(pg)); c.close()

    c, pg = opened(mock(session=False, profile=False)); m = text(pg)
    check('signed out: the card, under the public header', '/app/card.html' in pg.url and 'Sam Ito' in m and pg.locator('header select, .pubtop').count() > 0, pg.url)
    check('signed out: sign in, join, save, and the line', all(x in m for x in ['Sign in to connect', 'Join Familiar Strangers', 'Save to my phone', 'Sign in or join, and you’ll come back to Sam’s card.']), m)
    check('signed out: nothing that needs a member is asked', not calls(pg, 'card_state') and not calls(pg, 'ask_by_card'))
    check('signed out: the Join link names the card', link(pg, 'Join Familiar Strangers').get_attribute('href') == f'../join.html?i=samito&k={CODE}')
    shot(pg, 'Scancard_phoneout'); fits(pg, 'signed out')
    btn(pg, 'Sign in to connect').click(); pg.wait_for_url(re.compile(r'/app/\?v=\d+$')); pg.wait_for_timeout(500)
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
    # the stand-in database follows private.shown_on_screen(): this card's own code, shown since its last new code
    def screened(share, card, face=False):
        m = mock(waits={SAM: until}); m['tables']['card_shares'] = [{'tag': TAG, 'sharer_id': SAM, 'method': 'show', 'card_id': 'k1', **share}]
        m['tables']['cards'] = [{'id': 'k1', 'profile_id': SAM, 'kind': 'personal', 'work_email_id': None, 'code_changed_at': None, **card}]
        fid = '00000000-0000-4000-8000-0000000000f1'
        if face: m['tables']['work_emails'] = [{'id': fid, 'profile_id': SAM, 'email': 'sam@night.example'}]
        c, pg = opened(m, LINK + ('&f=' + fid if face else '') + '&t=' + TAG); n = pg.locator('.connect').count(); c.close(); return n == 1
    W1 = {'kind': 'work', 'work_email_id': '00000000-0000-4000-8000-0000000000f1'}
    got = [screened({'created_at': ago(hours=1)}, {'code_changed_at': ago(hours=2)}), screened({'created_at': ago(hours=3)}, {'code_changed_at': ago(hours=2)}),
           screened({'created_at': ago(hours=1)}, W1), screened({'created_at': ago(hours=1)}, W1, True), screened({'created_at': ago(hours=1)}, {}, True), screened({'created_at': ago(hours=1), 'method': 'copy'}, {})]
    check('in person: a tag newer than the card’s code, of the same card, shown on screen', got == [True, False, False, True, False, False], got)

    c, pg = opened(mock(card=None), wait='main'); pg.wait_for_timeout(600)
    check('a card that’s gone says so', "This card doesn't work any more" in text(pg), text(pg)); c.close()
    c, pg = opened(mock(), f'{BASE}/app/card.html?h=samito&k=nope', wait='main'); pg.wait_for_timeout(600)
    check('a link with no real code says so', "This card doesn't work any more" in text(pg), text(pg)); c.close()
    c, pg = opened(mock(), LINK)
    pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(600)
    check('leaving the card for the app works', '#/contacts' in pg.url and pg.locator('.scancard').count() == 0); c.close()

    # ---------- a business with no page (new-look 103 part 5; Shared_phonenopage) ----------
    # Its name is under what they do, bold, with no logo and no link; their city is on the next line on a phone, and
    # beside the name on a computer (Shared_desktop). A personal card
    # with a company looks the same, and so does every state that shows the person
    TYPED = {**CARD, 'face': None, 'company': 'Harbour Sounds', 'roles': 'Head of sync', 'email': None, 'work_email': 'sam@harbour.example'}
    OWN = {**TYPED, 'work_email': None, 'email': 'sam@post.example'}
    LONG = 'The Harbour Sounds and Waterfront Recordings Collective of Aotearoa New Zealand and the Pacific, Wellington office no. 2'
    lines = lambda pg: pg.evaluate("[...document.querySelectorAll('.cardhead p')].flatMap(e => e.innerText.split('\\n')).map(x => x.trim()).filter(Boolean)")
    WIDE = size >= 600
    placed = lambda *top: [*top, 'Harbour Sounds · Auckland'] if WIDE else [*top, 'Harbour Sounds', 'Auckland']
    out = dict(session=False, profile=False)
    def nopage(pg, name, want=placed('@samito', 'Head of sync')):
        m = text(pg); check(name + ': what they do, the name, and the city where it belongs', lines(pg) == want, lines(pg))
        check(name + ': said once, not a link, no logo, nothing else about it', m.count('Harbour Sounds') == 1 and 'works with' not in m.lower() and pg.locator('.scancard a', has_text='Harbour Sounds').count() == 0 and pg.locator('.scancard .logo').count() == 0, m)
    looks = {}
    for kind, card in (('work', TYPED), ('personal', OWN)):
        for who, kw in (('signed out', out), ('a member', {})):
            c, pg = opened(mock(card=card, **kw)); nopage(pg, f'{kind} card, {who}'); fits(pg, f'{kind} card, {who}')
            looks[kind, who] = pg.locator('.cardhead').inner_html(); shot(pg, 'Shared_nopage_' + kind + ('_out' if kw else '_member'))
            if who == 'signed out':
                st = pg.evaluate("""(() => { const at = q => { const e = document.querySelector('.cardhead ' + q); if (!e) return { w: '', c: '', f: 0, top: 0, bottom: 0, left: 0, right: 0 }; const s = getComputedStyle(e), r = e.getBoundingClientRect(); return { w: s.fontWeight, c: s.color, f: parseFloat(s.fontSize), top: r.top, bottom: r.bottom, left: r.left, right: r.right }; };
                  return { handle: at('.handle'), role: at('.cardrole'), name: at('.cardbiz b'), city: at('.cardcity') }; })()""")
                r, n, y = st['role'], st['name'], st['city']; gap = lambda a, z: round(z['top'] - a['bottom'])
                check(f'{kind} card: what they do is black, plain, and the name’s size; the name is bold', r['c'] == n['c'] == st['handle']['c'] and r['f'] == n['f'] and [r['w'], n['w']] == ['400', '700'], st)
                check(f'{kind} card: the city is grey and plain, ' + ('the name’s size and beside it' if WIDE else 'small and under it'), y['c'] != n['c'] and y['w'] == '400' and
                      (y['f'] == n['f'] and abs(y['top'] - n['top']) < 2 and y['left'] > n['right'] if WIDE else y['f'] < n['f'] and y['top'] >= n['bottom'] and y['left'] == n['left']), st)
                lead = pg.evaluate("[...document.querySelectorAll('.cardhead .cardrole, .cardhead .cardbiz, .cardhead .cardcity')].map(e => getComputedStyle(e).marginTop)")
                check(f'{kind} card: 6px between the lines, as drawn', lead == (['6px', '6px', '0px'] if WIDE else ['6px'] * 3), lead)
            c.close()
    check('a work card with no page and a personal card with a company look the same, signed in or out', len(set(looks.values())) == 1, looks)
    then = ago(days=11)
    for name, kw, tag, says in (('asked', {'conns': [conn()]}, '', 'We’ve asked Sam.'), ('asked, scanned again', {'conns': [conn(at=then)], 'screen': True}, '&t=' + TAG, 'You’ve already asked Sam'),
                          ('they asked you', {'conns': [conn(mine=False)]}, '', 'Connect with Sam'), ('connected', {'conns': [conn(status='accepted', at=then, accepted_at=then)]}, '', 'You’re already connected'),
                          ('waiting', {'waits': {SAM: ahead(days=30)}}, '', 'You can’t ask Sam again'), ('blocked', {'blocks': [{'member': SAM, 'blocked_at': then}]}, '', 'You’ve blocked Sam'),
                          ('no profile yet', {'profile': False}, '', 'Want to connect with Sam?'), ('on hold themselves', {'card': {**TYPED, 'on_hold': True}}, '', 'Harbour Sounds')):
        c, pg = opened(mock(**{'card': TYPED, **kw}), LINK + tag); nopage(pg, name); check(name + ': the state is there', says in text(pg), text(pg))
        shot(pg, 'Shared_nopage_' + re.sub(r'\W+', '-', name)); c.close()
    c, pg = opened(mock(card={**TYPED, 'handle': 'tim'}), LINK.replace('samito', 'tim')); nopage(pg, 'their own card', placed('@tim', 'Head of sync')); c.close()
    c, pg = opened(mock(card=TYPED)); btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox'); nopage(pg, 'just asked'); c.close()
    c, pg = opened(mock(card=TYPED, conns=[conn(mine=False)])); btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardyes'); nopage(pg, 'just connected'); shot(pg, 'Shared_nopage_done'); c.close()
    for name, cut, want in (('no city', ['city'], ['@samito', 'Head of sync', 'Harbour Sounds']), ('no role', ['roles'], placed('@samito')), ('neither', ['city', 'roles'], ['@samito', 'Harbour Sounds'])):
        c, pg = opened(mock(card={**TYPED, **{k: None for k in cut}}, **out)); nopage(pg, name, want); check(name + ': a dot only between the name and a city, on a computer', text(pg, '.cardhead').count('·') == (1 if WIDE and 'city' not in cut else 0)); shot(pg, 'Shared_nopage_' + name.replace(' ', '-')); c.close()
    c, pg = opened(mock(card={**TYPED, 'work_email': None, 'channels': {}}, **out)); nopage(pg, 'no ways to reach them'); shot(pg, 'Shared_nopage_nocontact'); c.close()
    if WIDE:
        c, pg = opened(mock(card=TYPED, **out)); beside = []
        for w in (599, 600): pg.set_viewport_size({'width': w, 'height': 900}); beside.append('Harbour Sounds · Auckland' in lines(pg))
        check('the city moves beside the name at the width the page changes', beside == [False, True], beside); c.close()
    for name, whole in (('a long name', LONG), ('one long word', 'W' * 120)):
        c, pg = opened(mock(card={**TYPED, 'company': whole}, **out)); fits(pg, name)
        box = pg.locator('.cardhead p', has_text=whole).evaluate("e => ({ cut: e.scrollWidth > e.clientWidth || e.scrollHeight > e.clientHeight, lines: e.getClientRects()[0].height / parseFloat(getComputedStyle(e).lineHeight), over: getComputedStyle(e).textOverflow, city: e.querySelector('.cardcity') ? Math.round(e.querySelector('.cardcity').getClientRects()[0].top - [...e.querySelector('b').getClientRects()].pop().bottom) : 99, in: e.getBoundingClientRect().right <= document.querySelector('.scancard').getBoundingClientRect().right })")
        check(name + ' wraps and is never cut', not box['cut'] and box['lines'] > 1.5 and box['over'] == 'clip' and box['in'], box); check(name + ': the city follows it', box['city'] < 12 and lines(pg)[-1].endswith('Auckland'), (box, lines(pg))); shot(pg, 'Shared_nopage_' + name.replace(' ', '-')); c.close()
    c, pg = opened(mock(card={**TYPED, 'company': None, 'work_email': None}, **out))
    check('no business at all: what they do and their city on one line, as before', lines(pg) == ['@samito', 'Head of sync · Auckland'] and 'works with' not in text(pg).lower(), text(pg)); c.close()
    for who, kw, to in (('signed out', out, 'business.html?h=nightshift'), ('a member', {}, '#/b/nightshift')):
        c, pg = opened(mock(card={**CARD, 'company': 'Night Shift'}, **kw)); m = text(pg)   # as the database sends it: the page's name in both
        check(f'a business with a page, {who}: as before', lines(pg) == ['@samito', 'Sound engineer · Auckland'] and 'works with' in m.lower() and m.count('Night Shift') == 1 and link(pg, 'Night Shift').get_attribute('href') == to, m)
        shot(pg, 'Shared_page' + ('_out' if kw else '_member')); c.close()
    for name, url in (('with a tag', LINK + '&t=' + TAG), ('a handle that has changed', LINK.replace('samito', 'oldname')), ('a removed work email', LINK + '&f=00000000-0000-4000-8000-0000000000f9')):
        c, pg = opened(mock(card=OWN, **out), url); nopage(pg, 'the link ' + name); c.close()

    # ---------- the press ----------
    back = ago(days=1)
    c, pg = opened(mock(conns=[conn(mine=False, at=back)])); m = text(pg)
    check('someone who asked you: the ordinary card', 'Connect with Sam' in m and HINT in m, m)
    btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardyes'); m = text(pg)
    check('pressing it connects you both', 'You and Sam are connected' in m and 'Email' in m.replace('EMAIL', 'Email') and 'sam@post.example' in m, m)
    check('how you met: they scanned yours', f'Sam scanned your code · {short(back)}' in m, m)
    shot(pg, 'Scandone'); fits(pg, 'done')
    # the two buttons open their page: Notes with a new note, and the introduce box; what's typed stays there whichever is pressed
    check('Add a note and Introduce open their page', [link(pg, n).get_attribute('href') for n in ('Add a note', 'Introduce')] == ['#/m/samito/note', '#/m/samito/introduce'])
    link(pg, 'Add a note').click(); pg.wait_for_selector('.pnotes .convform'); check('Add a note opens an empty note for them', pg.locator('.pnotes .convform:visible').count() == 1 and 'Sam Ito' in text(pg)); shot(pg, 'Scandone_note')
    ed = pg.locator('.convform :is([contenteditable=true],textarea):visible').first; ed.click(); pg.keyboard.type('Met at the pier')
    btn(pg, 'Introduce').first.click(); pg.wait_for_selector('.pintro form'); pg.locator('.pintro textarea').fill('You both play bass')
    btn(pg, 'Introduce').first.click(); btn(pg, 'Introduce').first.click(); pg.wait_for_timeout(300)
    check('typed words of an introduction stay', pg.locator('.pintro textarea:visible').input_value() == 'You both play bass')
    check('and the note is still there after Introduce', ed.is_visible() and 'Met at the pier' in ed.inner_text(), at(pg))
    pg.locator('.convform').get_by_role('button', name='Save', exact=True).click(); pg.wait_for_timeout(700)
    check('the note saves', 'Met at the pier' in text(pg, '.pnotes .conv'), text(pg, '.pnotes'))
    btn(pg, 'Add a note').click(); pg.wait_for_timeout(500)
    check('once saved, Add a note opens an empty one', pg.locator('.pnotes .convform:visible').count() == 1 and 'pier' not in pg.locator('.pnotes .convform').inner_text(), text(pg, '.pnotes'))
    pg.evaluate("location.hash = '#/m/samito/introduce'"); pg.wait_for_selector('.pintro form')
    check('Introduce opens the introduce box, open', pg.locator('.pintro form:visible').count() == 1 and 'ntroduc' in text(pg, '.pintro'), text(pg)); shot(pg, 'Scandone_introduce'); c.close()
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
    check('two answers crossed: once more, then “try again”, not called a connection problem', len(calls(pg, 'ask_by_card')) == 2 and 'Something went wrong. Try again in a moment.' in text(pg) and 'probably your connection' not in text(pg), text(pg)); c.close()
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
    pg.evaluate("window.__rpcFailIf = n => n === 'card_state' || n === 'ask_by_card'"); btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.cardsay', timeout=20000); m = text(pg)
    check('no word at all after a press: says it isn’t known, never that it didn’t send', 'We don’t know if that sent. It’s probably your connection. Press Connect with Sam again.' in m and 'didn’t send' not in m, m); shot(pg, 'Scancard_unsure')
    pg.evaluate("window.__rpcFailIf = n => n === 'card_state'")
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
    check('there, the two buttons open their page in the app', link(pg, 'Add a note').get_attribute('href') == './#/m/samito/note' and link(pg, 'Introduce').get_attribute('href') == './#/m/samito/introduce'); c.close()
    c, pg = opened(mock(session=False, profile=False), f'{BASE}/app/#/scan/samito/{CODE}/-/{TAG}')
    check('the app’s own address, signed out: the public card page', '/app/card.html' in pg.url and btn(pg, 'Sign in to connect').count() == 1 and TAG in pg.url, pg.url); c.close()
    c, pg = opened(mock(adm={'backoffice': True, 'staff': True}))
    check('the office account: the card and Save, no Connect', 'Sam Ito' in text(pg) and btn(pg, 'Save to my phone').count() == 1 and pg.locator('.connect').count() == 0, text(pg)); c.close()
    m = mock(); m['tables']['profiles'][0]['deleting_at'] = ago(days=1); c, pg = opened(m)
    check('a hidden account: the card opens, no Connect', 'Sam Ito' in text(pg) and pg.locator('.connect').count() == 0, text(pg)); c.close()

    # a browser that still holds the app page of the release before (it knows no card address): the link never lands on it
    OLD = '<!doctype html><title>old</title><main class="old">That page doesn’t exist</main>'
    def stale(m, url, act=None):
        c, pg = page_for(m); c.route(re.compile(r'/app/(index\.html)?$'), lambda r: r.fulfill(status=200, content_type='text/html; charset=utf-8', body=OLD)); pg.goto(url); pg.wait_for_timeout(1500)
        if act: act(pg)
        return c, pg
    c, pg = stale(mock(), LINK)
    check('just after a release: the card still opens in the new app', pg.locator('.old').count() == 0 and pg.locator('.scancard .connect').count() == 1 and re.search(r'/app/\?v=\d+#/scan/', pg.url), pg.url); c.close()
    c, pg = stale(mock(session=False), LINK, lambda pg: (btn(pg, 'Sign in to connect').click(), pg.wait_for_timeout(1500)))
    check('just after a release: Sign in too', pg.locator('.old').count() == 0 and pg.locator('input[type=email]').count() == 1, pg.url); c.close()
    # one read that never answers, or one of the app's files that never comes: the card opens all the same
    drawn = lambda pg: pg.locator('.scancard .connect').count() == 1 and 'Sam Ito' in text(pg)
    for f in ('admin_status', 'feedback_notices', 'work_emails', 'work_email_requests', 'my_businesses', 'my_notification_count'):
        c, pg = page_for(mock(), "window.__rpcHang = {%s: true}; window.__tableHang = {%s: true};" % (f, f)); pg.goto(LINK)
        ok = until_true(pg, "!!document.querySelector('.scancard .connect')", 4000)
        check(f'{f} never answers: the card isn’t held up', ok and '/app/?v=' in pg.url, (pg.url, text(pg, 'body')[:120])); c.close()
    def lost(name, init='', route=None, held=()):
        c, pg = page_for(mock(), init); hops = []; pg.on('framenavigated', lambda fr: hops.append(fr.url))
        if route: c.route(re.compile(route[0]), route[1])
        pg.goto(LINK); until_true(pg, "!!document.querySelector('.scancard .connect')", 15000)
        check(name + ': the card page draws the card', drawn(pg) and '/app/card.html' in pg.url and 'stay=1' in pg.url, (pg.url, text(pg, 'body')[:120]))
        n = len(hops); pg.wait_for_timeout(9000); check(name + ': and stays there', len(hops) == n and n <= 4 and drawn(pg), hops)
        btn(pg, 'Connect with Sam').click(); pg.wait_for_selector('.saybox'); check(name + ': Connect works', 'We’ve asked Sam.' in text(pg))
        for r in held:   # answered at last, or the test's browser complains about it
            try: r.abort()
            except Exception: pass
        c.close()
    for f in ('boards', 'poster', 'wire'): lost(f + '.js is lost', route=(r'/app/%s\.js' % f, lambda r: r.abort()))
    held = []; lost('app.js never comes', route=(r'/app/app\.js', lambda r: held.append(r)), held=held)
    lost('who they are never answers', init="window.__tableHang = {profiles: true}; try { Object.defineProperty(window, 'sessionStorage', {get() { throw new Error('off'); }}); } catch (e) {}")
    c, pg = opened(mock()); pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(800)
    check('from the card on to the app: the rest is there', 'Contacts' in text(pg), text(pg)[:120]); c.close()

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
    # the newest thing they opened wins; the other is kept for the next time the app opens with no address of its own
    EV = '00000000-0000-4000-8000-0000000000e1'; TO = '#/event/' + EV
    back = lambda pg: (json.loads(pg.evaluate("localStorage.getItem('fs_return') || 'null'") or 'null') or {}).get('to')
    def way(ago_s, extra='', to=TO): return "if (!sessionStorage.getItem('w')) { sessionStorage.setItem('w', '1'); localStorage.setItem('fs_return', JSON.stringify({to: '%s', at: Date.now() - %d})); } %s" % (to, ago_s * 1000, extra)
    def both(m, url, card_s, init, wait=1500):
        c, pg = page_for(m, "if (!sessionStorage.getItem('s')) { sessionStorage.setItem('s', '1'); localStorage.setItem('fs_pending_card', JSON.stringify(Object.assign(%s, {at: Date.now() - %d}))); } %s" % (json.dumps(REC), card_s * 1000, init))
        pg.goto(BASE + url); pg.wait_for_timeout(wait); return c, pg
    for to in (TO, '#/contacts', '#/m/leepark', '#/notes'):
        c, pg = both(mock(), '/app/' + to, 60, '')
        check(f'a kept card, and {to[:9]} opened: it stays there', pg.evaluate('location.hash') == to and (kept(pg) or {}).get('k') == CODE and pg.locator('.scancard').count() == 0, (pg.url, kept(pg)))
        if to == '#/contacts':
            pg.goto(BASE + '/app/?again'); pg.wait_for_timeout(1500); check('the next open with no address of its own: the kept card', '#/scan/' in pg.url and kept(pg) is None, pg.url)
        c.close()
    c, pg = both(mock(), '/app/' + TO, 60, "window.__rpcFailIf = f => f === 'open_card';"); check('a kept card that can’t load, and an event opened: the event', pg.evaluate('location.hash') == TO and (kept(pg) or {}).get('k') == CODE, pg.url); c.close()
    c, pg = both(mock(), '/app/', 600, way(60)); check('signing in from an event, a card kept before it: the event, the card still kept', pg.evaluate('location.hash') == TO and (kept(pg) or {}).get('k') == CODE and back(pg) is None, (pg.url, back(pg))); c.close()
    c, pg = both(mock(), '/app/', 60, way(600)); check('a card opened after the event: the card, the way back to the event still kept', '#/scan/' in pg.url and back(pg) == TO, (pg.url, back(pg))); c.close()
    for name, m, init in (('has gone', mock(card=None), ''), ('can’t load', mock(), "window.__rpcFailIf = f => f === 'open_card';"), ('is their own', mock(card={**CARD, 'handle': 'samito'}), "window.__MOCK.rpc.card_state = {state: 'own_card'};")):
        c, pg = both(m, '/app/', 60, way(600, init), 4500); check(f'a kept card that {name} never deletes the way back', back(pg) == TO, (pg.url, back(pg))); c.close()
    c, pg = both(mock(session=False), '/app/#/contacts', 60, ''); pg.evaluate("window.__MOCK.session = {user: {id: 'u1', email: 'tim@post.example'}}; window.__authCb('SIGNED_IN', window.__MOCK.session)"); pg.wait_for_timeout(1500)
    check('signing in at an address of its own: it stays', pg.evaluate('location.hash') == '#/contacts' and (kept(pg) or {}).get('k') == CODE and back(pg) is None, (pg.url, back(pg))); c.close()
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
    check('“Scan to connect. You both say yes.”', 'Scan to connect. You both say yes.' in text(pg, '.showmode')); shot(pg, 'Scancode')
    written = pg.locator('.linkbox .url').inner_text()
    check('the link written under it carries another tag', tagof(written) != seen, written)
    pg.locator('.linkbox .copy').click(); pg.wait_for_timeout(150)
    copied = pg.evaluate('window.__copied[0]')
    check('Copy copies the link that’s written, as a copy', copied.split('://')[1] == written and shares().get('copy') == tagof(written), (copied, shares()))
    pg.locator('.acts .act', has_text='Send').click(); pg.wait_for_timeout(150)
    check('Send has its own', shares().get('send') == tagof(pg.evaluate('window.__shared')) and shares()['send'] not in (seen, shares()['copy']), shares())
    pg.locator('.acts .act', has_text='Save').click(); pg.wait_for_timeout(300)
    check('Save QR has its own', shares().get('save_qr') == tagof(pg.evaluate('window.__qr')) and shares()['save_qr'] != seen, shares())
    pg.locator('.acts .act', has_text='Print').click(); pg.wait_for_timeout(300)
    check('Print has its own, on the paper', pg.evaluate('window.__printed') == 1 and shares().get('print') == tagof(pg.locator('.qr.forprint').get_attribute('data-url')) and shares()['print'] != seen, shares())
    check('the code on screen never changed', pg.locator('.qr.onscreen').get_attribute('data-url') == screen and pg.locator('.qr.onscreen').is_visible() and not pg.locator('.qr.forprint').is_visible())
    check('its tag is nowhere else', pg.evaluate("t => [...document.querySelectorAll('body *')].filter(e => !e.matches('script') && e.outerHTML.includes(t) && !e.children.length && !e.matches('.qr.onscreen')).length", seen) == 0 and seen not in text(pg, 'body'))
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
    check('your request: Sent, and when', 'Sent' in m and f'You asked to connect on {short(sent)}.' in m, m)
    check('how it started', 'how you might know each other' in m.lower() and 'how it started' in m.lower() and f'You scanned Sam’s code · {short(sent)}' in m, m)
    check('your request’s badge', pg.locator('.badged .badge.asked').count() == 1)
    check('what’s to come', 'Contact details will show once you’re connected.' in m, m)
    check('no Ask to connect while it’s out', btn(pg, 'Ask to connect').count() == 0); shot(pg, 'Scansent'); fits(pg, 'your request')
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]'); d = text(pg, 'dialog[open]')
    from_ = re.search(r'again until (\d+ \w+)\.', d)
    check('Cancel request asks first, with the date', 'Cancel your request?' in d and from_ and 'If you meet before then, you can still scan the code on Sam’s phone. Sam isn’t told you cancelled.' in d, d)
    check('nothing sent yet', not calls(pg, 'connection_take_back')); shot(pg, 'Scansent_phonecancel')
    btn(pg, 'Keep it').click(); pg.wait_for_timeout(200)
    check('Keep it keeps it', pg.locator('dialog[open]').count() == 0 and not calls(pg, 'connection_take_back') and btn(pg, 'Cancel request').count() == 1)
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]'); pg.locator('dialog[open]').get_by_role('button', name='Cancel request').click(); pg.wait_for_timeout(900)
    check('taken back, never removed', len(calls(pg, 'connection_take_back')) == 1 and not calls(pg, 'connection_remove'))
    lands(pg, 'after Cancel request: the focus is on Ask to connect, in its place', 'BUTTON Ask to connect')
    btn(pg, 'Ask to connect').click(); pg.wait_for_selector('.askbox.white'); d = text(pg, '.askbox')
    check('Ask to connect in the wait: from when, in the button’s place, never “requested”', from_ and f'You can’t ask Sam again until {from_[1]}' in d and 'You cancelled your last request.' in d and 'Request sent' not in text(pg) and btn(pg, 'Ask to connect').count() == 0 and pg.locator('dialog[open]').count() == 0, d)
    check('Save to contacts stays, and no pink badge', pg.locator('.savecontact').count() == 1 and pg.locator('.badge.link').count() == 0); lands(pg, 'the box has the focus', 'You can’t ask Sam'); shot(pg, 'Scancard_phonewait_onpage'); fits(pg, 'the wait, on a page'); c.close()
    c, pg = member('samito', mock(conns=[conn(at=sent)]))
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]')
    pg.evaluate("const c = window.__MOCK.tables.connections[0]; c.status = 'accepted'; c.accepted_at = new Date().toISOString();")
    pg.locator('dialog[open]').get_by_role('button', name='Cancel request').click(); pg.wait_for_selector('.askbox:has-text("already said yes")', timeout=8000); m = text(pg)
    check('they’d already said yes: says so', 'Sam already said yes' in m and 'So you’re connected. If you’d rather not be, you can disconnect. Sam isn’t told.' in m, m)
    lands(pg, 'the box takes the focus, so it’s read out', 'DIV Sam already said yes')
    today = short(datetime.datetime.now(datetime.timezone.utc).isoformat())
    check('since when, and how it started', f'connected since {today}'.lower() in m.lower() and f'You scanned Sam’s code · {short(sent)}' in m and 'how you know' in m.lower(), m)
    check('the pink badge on the picture', pg.locator('.badged .badge.link').count() == 1)
    shot(pg, 'Scansent_phonetoolate'); fits(pg, 'too late')
    pg.locator('.askbox').get_by_role('button', name='Disconnect').click(); pg.wait_for_selector('dialog[open]')
    check('Disconnect asks first, as it does', pg.locator('dialog[open]').count() == 1); pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    btn(pg, 'Stay connected').click(); check('Stay connected closes it', pg.locator('.askbox').count() == 0 and not calls(pg, 'connection_remove'))
    lands(pg, 'after Stay connected: the focus is on “Connected”', 'DIV Connected since'); c.close()
    # an ask that didn't come from a scan says nothing about how it started, and no heading stands over nothing
    c, pg = member('samito', mock(conns=[conn(at=sent, source='app')])); m = text(pg)
    check('not from a scan: no “How you might know each other”', 'might know' not in m.lower() and 'how it started' not in m.lower() and 'Contact details will show once you’re connected.' in m, m); c.close()
    c, pg = member('samito', mock(conns=[conn(status='accepted', at=sent, accepted_at=sent, source='app')])); m = text(pg)
    check('connected, not from a scan: since when, and nothing about how it started', f'connected since {short(sent)}'.lower() in m.lower() and 'how it started' not in m.lower() and 'scanned' not in m and pg.locator('.phead .badge.link').count() == 1, m); c.close()
    c, pg = member('samito', mock(conns=[conn(mine=False, status='accepted', at=sent, accepted_at=ago(days=1))])); m = text(pg)
    check('connected by their scan: said from your side', f'connected since {short(ago(days=1))}'.lower() in m.lower() and f'Sam scanned your code · {short(sent)}' in m, m); c.close()
    # Connect: the box takes the button's place; a note being typed is still there
    c, pg = member('samito', mock()); pg.locator('#tab-notes').click(); btn(pg, 'Add a note').click(); pg.locator('.convform [contenteditable=true]').first.click(); pg.keyboard.type('Plays bass')
    pg.locator('#tab-about').click(); btn(pg, 'Ask to connect').click(); pg.wait_for_selector('.askbox'); lands(pg, 'after Ask to connect: the focus is on the Sent box', 'DIV Sent'); pg.locator('#tab-notes').click()
    check('a note being typed is still there after Ask to connect', 'Plays bass' in text(pg, 'main .convform'), text(pg, 'main .convs')); c.close()
    # nothing is shared until both say yes, so neither card is called shared while a request waits
    FACE = '00000000-0000-4000-8000-0000000000f1'
    def worked(status):
        x = mock(conns=[conn(at=sent, status=status, accepted_at=sent if status == 'accepted' else None, face_id=FACE, face_owner=SAM)])
        x['rpc']['member_work'] = [{'id': FACE, 'name': 'Night Shift', 'handle': 'nightshift', 'business_id': 'b1', 'title': 'Sound'}]
        c, pg = member('samito', x); m = text(pg).lower(); c.close(); return m
    w, y = worked('pending'), worked('accepted')
    check('a request from a work card: how it started names it, nothing is “shared”', 'you scanned sam’s night shift card' in w and 'they shared' not in w and 'you shared' not in w, w)
    check('once connected: what they shared', 'they shared' in y and 'you scanned sam’s night shift card' in y, y)
    # links that look like buttons are centred when they wrap, as buttons are
    c, pg = opened(mock(session=False, profile=False))
    al = pg.evaluate("[...document.querySelectorAll('a.btn')].filter(e => e.getClientRects().length).map(e => getComputedStyle(e).textAlign)")
    check('buttons that are links are centred', al and set(al) == {'center'}, al); c.close()
    c, pg = member('samito', mock(conns=[conn(at=sent)]), "window.__rpcFailIf = n => n === 'connection_take_back';")
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]'); pg.locator('dialog[open]').get_by_role('button', name='Cancel request').click(); pg.wait_for_timeout(6000)
    check('a cancel that can’t get through: still asking, and says so', pg.locator('dialog[open]').count() == 1 and len(calls(pg, 'connection_take_back')) == 3 and 'Something went wrong. Try again in a moment.' in pg.locator('dialog[open] [role=alert]').inner_text()
          and btn(pg, 'Cancel request').last.is_enabled(), text(pg, 'dialog[open]')); shot(pg, 'cancel_failed'); c.close()

    # ---------- requests waiting for you ----------
    def contacts(m, init=''):
        c, pg = page_for(m, init); pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1500); return c, pg
    ask = lambda: conn(LEE, mine=False, at=ago(days=1))
    c, pg = contacts(mock(conns=[ask()])); row = pg.locator('.reqrow'); m = row.inner_text() if row.count() else text(pg)
    check('a request: Accept, Not now, and what each does', all(x in m for x in ['Lee Park', 'Accept', 'Not now', 'You’ll both see what the other shares.', 'Lee isn’t told if you press Not now.']), m)
    shot(pg, 'Nconnect'); fits(pg, 'requests')
    btn(pg, 'Not now').click(); pg.wait_for_timeout(700)
    check('Not now takes it off the list', pg.locator('.reqrow').count() == 0 and len(calls(pg, 'connection_decline')) == 1 and not calls(pg, 'connection_remove'))
    check('and the table no longer says they want to connect', 'Wants to connect' not in text(pg), text(pg))
    lands(pg, 'after Not now, none left: the focus is on the next thing', 'BUTTON')
    pg.evaluate("location.hash = '#/m/leepark'"); pg.wait_for_timeout(900)
    check('after Not now: Ask to connect on their page, not Accept', btn(pg, 'Ask to connect').count() == 1 and btn(pg, 'Accept').count() == 0, text(pg))
    pg.evaluate("location.hash = '#/scan/leepark/%s'" % CODE); pg.wait_for_selector('.scancard .connect')
    pg.evaluate("location.hash = '#/m/leepark'"); pg.wait_for_selector('main .card.pinned h1'); pg.wait_for_timeout(600); btn(pg, 'Ask to connect').click(); pg.wait_for_timeout(1200)
    check('and pressing Connect connects', pg.evaluate("window.__MOCK.tables.connections[0].status") == 'accepted' and 'Connected' in text(pg), text(pg)[:300]); c.close()
    c, pg = contacts(mock(conns=[ask()])); btn(pg, 'Accept').first.click(); pg.wait_for_timeout(700)
    check('Accept accepts', len(calls(pg, 'connection_accept')) == 1 and pg.locator('.reqrow').count() == 0); c.close()
    c, pg = contacts(mock(conns=[ask()])); pg.evaluate("window.__MOCK.tables.connections = []"); 
    check('before: the table says they want to connect', 'Wants to connect' in text(pg, '.dt'), text(pg, '.dt'))
    btn(pg, 'Accept').first.click(); pg.wait_for_selector('.saybox.grey', timeout=8000); pg.wait_for_timeout(500); m = pg.locator('.reqrow').inner_text()
    check('and the table is read again, with the box still there', 'Wants to connect' not in text(pg, '.dt') and pg.locator('.saybox.grey').count() == 1, text(pg, '.dt'))
    check('the box has the focus', at(pg).startswith('DIV This request is no longer available'), at(pg))
    check('a request that has gone says so', 'This request is no longer available' in m and 'You can ask Lee to connect instead.' in m and btn(pg, 'Accept').count() == 0, m); shot(pg, 'Nconnect_phonegone'); fits(pg, 'gone')
    btn(pg, 'Ask to connect').click(); pg.wait_for_timeout(700); m = pg.locator('.reqrow').inner_text()
    check('Ask to connect asks them', 'We’ve asked Lee. You’re connected as soon as Lee accepts.' in m and len(calls(pg, 'connect_request')) == 1, m); shot(pg, 'Nconnect_phonegone_sent'); c.close()
    c, pg = contacts(mock(conns=[ask()]), "window.__rpcFailIf = n => n === 'connection_accept';"); btn(pg, 'Accept').first.click(); pg.wait_for_timeout(6000)
    check('an Accept that can’t get through: the request stays', pg.locator('.reqrow').count() == 1 and btn(pg, 'Accept').first.is_enabled()); c.close()
    c, pg = contacts(mock(conns=[conn(SAM, mine=False, at=ago(days=2)), ask()])); first = pg.locator('.reqrow').first.locator('strong').inner_text(); other = 'Lee Park' if 'Sam' in first else 'Sam Ito'
    btn(pg, 'Not now').first.click(); pg.wait_for_timeout(700)
    lands(pg, 'after Not now, one left: the focus is on the next request', other)
    btn(pg, 'Accept').first.click(); pg.wait_for_timeout(700)
    lands(pg, 'after Accept, none left: the focus is on the next thing', 'BUTTON'); c.close()
    # answered on another device first: they're connected, and that's what it says
    NEW = "window.__MOCK.tables.connections = [{id: 'c-new', requester: 'u3', addressee: 'u1', status: '%s', source: 'app', created_at: new Date().toISOString(), accepted_at: %s}]"
    DONE, ASKED = NEW % ('accepted', 'new Date().toISOString()'), NEW % ('pending', 'null')
    c, pg = contacts(mock(conns=[ask()])); pg.evaluate(DONE); btn(pg, 'Accept').first.click(); pg.wait_for_timeout(900)
    check('Accept, connected on another device: says so, never “no longer available”', "You're now connected with Lee." in text(pg, 'body') and 'no longer available' not in text(pg, 'body') and pg.locator('.reqrow').count() == 0, text(pg, 'body')); c.close()
    c, pg = contacts(mock(conns=[ask()])); pg.evaluate(ASKED); btn(pg, 'Accept').first.click(); pg.wait_for_timeout(900)
    check('Accept, they’ve asked again since: accepted', pg.evaluate("window.__MOCK.tables.connections[0].status") == 'accepted' and 'no longer available' not in text(pg, 'body')); c.close()
    c, pg = contacts(mock(conns=[ask()])); pg.evaluate("window.__MOCK.tables.connections = []; window.__tableFail = {connections: true}; window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 100 };"); btn(pg, 'Accept').first.click(); pg.wait_for_timeout(2500)
    check('Accept, and how you stand can’t be read: an error, never “no longer available”', 'no longer available' not in text(pg, 'body') and btn(pg, 'Accept').first.is_enabled(), text(pg, 'body')); c.close()
    for tag, now in (('the same connection', "const x = window.__MOCK.tables.connections[0]; x.status = 'accepted'; x.accepted_at = new Date().toISOString();"), ('a new one', DONE)):
        c, pg = page_for(mock(conns=[ask()])); pg.goto(BASE + '/app/#/contacts/everyone'); pg.wait_for_timeout(1500); pg.evaluate(now)
        pg.locator('.dt').get_by_role('button', name='Accept').click(); pg.wait_for_timeout(900); b_ = text(pg, 'body')
        check(f'the directory, accepted on another device ({tag}): says they’re connected', "You're now connected with Lee." in b_ and 'no longer available' not in b_.lower() and pg.locator('dialog[open]').count() == 0 and pg.locator('.dt .dirstate[data-state=connected]').count() == 1, b_); c.close()
    c, pg = member('leepark', mock(conns=[ask()])); pg.evaluate(DONE); btn(pg, 'Accept').click(); pg.wait_for_timeout(1200)
    check('their page, accepted on another device: Connected', pg.locator('.linked').count() == 1 and 'Connected since' in text(pg) and pg.locator('dialog[open]').count() == 0, text(pg)); c.close()
    # everywhere else that lists people
    c, pg = page_for(mock(conns=[ask()], notNows=['c-u3'])); pg.goto(BASE + '/app/#/contacts/everyone'); pg.wait_for_timeout(1500)
    check('the directory: no Accept after Not now', btn(pg, 'Accept').count() == 0 and 'Lee Park' in text(pg), text(pg)[:400]); c.close()
    c, pg = page_for(mock(conns=[ask()])); pg.goto(BASE + '/app/#/contacts/everyone'); pg.wait_for_timeout(1500)
    check('the directory: Accept for a live request', btn(pg, 'Accept').count() >= 1, text(pg)[:400])
    if btn(pg, 'Accept').count():
        btn(pg, 'Accept').last.click(); pg.wait_for_timeout(900)
        check('the directory: Accept accepts it', len(calls(pg, 'connection_accept')) == 1 and not calls(pg, 'connect_request'))
        lands(pg, 'the directory: the focus is on what the row says now', 'Connected')
    c.close()
    c, pg = page_for(mock(conns=[ask()])); pg.goto(BASE + '/app/#/contacts/everyone'); pg.wait_for_timeout(1500); before = pg.locator('.dt .dirstate[data-state=request_received]').count()
    pg.evaluate("window.__MOCK.tables.connections = []"); pg.locator('.reqrow').get_by_role('button', name='Accept').click(); pg.wait_for_selector('.saybox.grey', timeout=8000); pg.wait_for_timeout(500)
    check('the directory, a request that has gone: the box stays and the list is read again', before == 1 and pg.locator('.dt .dirstate[data-state=request_received]').count() == 0 and pg.locator('.saybox.grey').count() == 1, before); c.close()
    c, pg = member('leepark', mock(conns=[ask()], asks={'c-u3': {'message': 'We met at the pier'}})); m = text(pg)
    check('their page: Accept, with their message', btn(pg, 'Accept').count() == 1 and 'We met at the pier' in m, m)
    pg.evaluate("window.__MOCK.tables.connections = []"); btn(pg, 'Accept').click(); pg.wait_for_selector('dialog[open]')
    check('their page: a request that has gone', 'this request is no longer available' in text(pg, 'dialog[open]').lower()); c.close()
    # the limit at a plain Connect button
    c, pg = member('samito', mock(requests={'used': 20, 'resets_at': ahead(hours=5)})); btn(pg, 'Ask to connect').click(); pg.wait_for_selector('dialog[open]')
    check('the limit at Ask to connect: said, and not “requested”', LIMIT in text(pg, 'dialog[open]') and 'Request sent' not in text(pg)); shot(pg, 'limit_dialog'); c.close()

    # the wait and the limit at every other Connect button: said, the button stays, nothing says it was sent
    BUSY = {'the wait': ({'waits': {SAM: until}}, [f'You can’t ask Sam again until {long(until)}', 'You cancelled your last request.']),
            'the limit': ({'requests': {'used': 20, 'resets_at': ahead(hours=5)}}, [LIMIT])}
    SENT = re.compile(r'request sent|we’ve asked|you.re now connected', re.I)
    for what, (more, words) in BUSY.items():
        def said(name, pg, box, button):
            d = text(pg, 'dialog[open]'); rest = text(pg, 'main')
            if what == 'the wait': check(f'{what}, {name}: one button, Done', pg.locator('dialog[open] .btn').all_inner_texts() == ['Done'])
            if what == 'the wait' and name == 'the directory': shot(pg, 'wait_dialog')
            check(f'{what}, {name}: said in full', all(w.lower() in d.lower() for w in words), d)
            check(f'{what}, {name}: not called sent, and Connect stays', len(calls(pg, 'connect_request')) == 1 and not SENT.search(d) and not SENT.search(pg.locator(box).inner_text()) and pg.locator(box).locator(button).count() == 1 and pg.evaluate('window.__MOCK.tables.connections.length') == 0, (d, rest[:300]))
        c, pg = member('samito', mock(**more)); btn(pg, 'Ask to connect').click(); pg.wait_for_timeout(700)
        if what == 'the limit': said('their page', pg, '.pask .actions', 'button:has-text("Ask to connect")')   # the wait there is a box: above
        c.close()
        c, pg = page_for(mock(**more)); pg.goto(BASE + '/app/#/contacts/everyone'); pg.wait_for_timeout(1500)
        pg.locator('.dt [data-id=u2] [data-act=connect]').click(); pg.wait_for_selector('dialog[open]'); pg.locator('dialog[open] button[type=submit]').click(); pg.wait_for_timeout(500)
        said('the directory', pg, '.dt [data-id=u2]', '[data-act=connect]'); c.close()
        c, pg = contacts(mock(rpc={'find_member': [{'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}]}, **more)); pg.locator('.dt-searchwrap input').fill('sam'); pg.wait_for_selector('.found button:text-is("Connect")', timeout=8000)
        pg.locator('.found button:text-is("Connect")').click(); pg.wait_for_timeout(700); said('contacts search', pg, '.found', 'button:text-is("Connect")'); c.close()
        x = mock(**more); x['tables']['introductions'] = [{'id': 'i1', 'introducer': LEE, 'person_a': ME, 'person_b': SAM, 'note': None}]
        c, pg = contacts(x); pg.locator('li:has-text("introduced you to") button:text-is("Connect")').click(); pg.wait_for_timeout(700)
        if what == 'the limit': said('an introduction', pg, 'li:has-text("introduced you to")', 'button:text-is("Connect")')
        else: check('the wait, an introduction: the box, in the button’s place', all(w in text(pg, '.introacts') for w in words) and pg.locator('.introacts button,dialog[open]').count() == 0, text(pg, '.introacts'))
        c.close()

    # ---------- an answer is an answer, and the focus stays with the person ----------
    # the database answered the press, but where they stand can't be read: what it said is said, never "we don't know"
    NOSTATE, QUICK = "window.__rpcFailIf = n => n === 'card_state';", "window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 100 };"
    for name, m, extra, want in [
            ('already connected', mock(conns=[conn(status='accepted', accepted_at=ago(days=1))]), '', 'You’re already connected'),
            ('your own card', mock(rpc={'ask_by_card': {'state': 'own_card'}}), '', 'This is your card'),
            ('two presses crossed twice', mock(), "window.__rpcError = {ask_by_card: {code: '40001', message: 'crossed'}};", 'Something went wrong')]:
        c, pg = opened(m, init=QUICK + NOSTATE + extra, wait='.scancard .connect'); btn(pg, 'Connect with Sam').click(); pg.wait_for_timeout(1800); m = text(pg)
        check(f'{name}, where they stand unread: said as it is', want in m and 'know if that sent' not in m and 'undefined' not in m and 'Invalid' not in m, m)
        lands(pg, f'{name}, where they stand unread: the focus is on it', 'BUTTON Connect with Sam' if 'crossed' in name else want); c.close()
    # each press's answer is held back while the person goes on to a field; the field keeps the focus and what's typed
    INTRO = {'intros_for_me': [{'id': 'i1', 'by': {'id': LEE, 'first_name': 'Lee', 'last_name': 'Park'}, 'other': {'id': SAM, 'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito'}, 'note': None}]}
    FIELD, value = '.dt-searchwrap input', lambda pg, sel: pg.locator(sel).first.evaluate("e => (e === document.activeElement || e.contains(document.activeElement) ? 'in ' : 'out ') + (e.value === undefined ? e.innerText.trim() : e.value)")
    asks2 = lambda: [conn(SAM, mine=False, at=ago(days=2)), ask()]
    def slow(name, m, url, wait, press, fn, field=FIELD):
        c, pg = opened(m, BASE + '/app/' + url, wait=wait); pg.wait_for_timeout(500); pg.evaluate(f"window.__hold = {{{fn}: true}}")
        pg.locator(press).first.click(); pg.locator(field).first.click(); pg.keyboard.type('le')
        went = pg.evaluate(f"window.__release('{fn}')"); pg.wait_for_timeout(900); pg.keyboard.type('e'); v = value(pg, field)
        check(f'{name}, answered while typing: the field keeps the focus', went == 1 and v == 'in lee', (went, v, at(pg))); c.close()
    slow('Not now', mock(conns=asks2()), '#/contacts', '.reqrow', 'button:text-is("Not now")', 'connection_decline')
    slow('Accept, the last one', mock(conns=[ask()]), '#/contacts', '.reqrow', 'button:text-is("Accept")', 'connection_accept')
    slow('an introduction’s Connect', mock(rpc=INTRO), '#/contacts', 'main .result', 'button:text-is("Connect")', 'connect_request')
    slow('the directory’s Save', mock(), '#/contacts/everyone', '.dt [data-act=save]', '.dt [data-act=save]', 'contact_save')
    if size > 700: slow('the card’s Connect', mock(), f'#/scan/samito/{CODE}/-/-', '.scancard .connect', '.scancard .connect', 'ask_by_card', 'input[placeholder="Search everything"]')
    NOTE = '.convform [contenteditable=true]'
    c, pg = member('samito', mock()); pg.locator('#tab-notes').click(); btn(pg, 'Add a note').click(); pg.locator(NOTE).click(); pg.keyboard.type('Plays')
    pg.evaluate("window.__hold = {connect_request: true}"); pg.locator('#tab-about').click(); btn(pg, 'Ask to connect').click(); pg.locator('#tab-notes').click(); pg.locator(NOTE).click(); pg.keyboard.press('End'); pg.keyboard.type(' ba')
    pg.evaluate("window.__release('connect_request')"); pg.wait_for_selector('.askbox', state='attached'); pg.wait_for_timeout(400); pg.keyboard.type('ss')
    check('a person’s page, Ask to connect answered while writing a note: the writing goes on', value(pg, NOTE) == 'in Plays bass', value(pg, NOTE)); c.close()
    c, pg = member('samito', mock(conns=[conn(status='accepted', at=sent, accepted_at=sent)]), "window.__hold = {conversation_links: 1};"); pg.wait_for_timeout(700)
    btn(pg, 'Introduce').first.click(); pg.wait_for_selector('.pintro textarea'); pg.locator('.pintro textarea').click(); pg.keyboard.type('You both')
    went = pg.evaluate("window.__release('conversation_links')"); pg.wait_for_timeout(700); pg.keyboard.type(' play'); v = value(pg, '.pintro textarea')
    check('notes that are slow to load don’t take over from Introduce', went == 1 and v == 'in You both play' and pg.locator('.pintro textarea').is_visible(), (went, v)); c.close()

    # Ask to connect lands, but the page can't be read again: the note comes back with Try again
    c, pg = member('samito', mock(), QUICK); pg.locator('#tab-notes').click(); btn(pg, 'Add a note').click(); pg.locator(NOTE).click(); pg.keyboard.type('Plays bass')
    pg.evaluate("window.__rpcFailIf = n => n === 'my_requests'"); pg.locator('#tab-about').click(); btn(pg, 'Ask to connect').click(); pg.wait_for_selector('main [role=alert] button', timeout=9000)
    btn(pg, 'Try again').click(); pg.wait_for_timeout(1500); check('it fails again: Try again again', btn(pg, 'Try again').count() == 1, text(pg))
    pg.evaluate("window.__rpcFailIf = null"); btn(pg, 'Try again').click(); pg.wait_for_selector('.askbox', state='attached', timeout=9000); pg.wait_for_timeout(300); pg.locator('#tab-notes').click()
    check('the page couldn’t be read after Connect: a note being typed survives Try again', pg.locator(NOTE).count() == 1 and 'Plays bass' in text(pg, 'main .convform'), text(pg)); c.close()

    # pressed twice while it's on its way: one call, and one pop-up at most
    until9 = {SAM: ahead(days=9)}
    for name, m, url, wait, label, fn, pops in [
            ('a person’s page, Ask to connect', mock(), '#/m/samito', 'main .actions .btn', 'Ask to connect', 'connect_request', 0),
            ('a person’s page, Ask to connect in the wait', mock(waits=until9), '#/m/samito', 'main .actions .btn', 'Ask to connect', 'connect_request', 0),
            ('a person’s page, Accept', mock(conns=[ask()]), '#/m/leepark', '.askbox .btn', 'Accept', 'connection_accept', 0),
            ('an introduction, Connect', mock(rpc=INTRO), '#/contacts', 'main .result', 'Connect', 'connect_request', 0),
            ('an introduction, Connect in the wait', mock(rpc=INTRO, waits=until9), '#/contacts', 'main .result', 'Connect', 'connect_request', 0)]:
        c, pg = opened(m, BASE + '/app/' + url, wait=wait); pg.wait_for_timeout(500); pg.evaluate(f"window.__hold = {{{fn}: true}}")
        x = btn(pg, label).first; x.click(); x.click(); pg.wait_for_timeout(150); pg.evaluate(f"window.__release('{fn}')"); pg.wait_for_timeout(1200)
        n = (len(calls(pg, fn)), pg.locator('dialog[open]').count()); check(f'{name}, pressed twice: one call', n == (1, pops), n); c.close()
    # it couldn't be sent: the button that was pressed keeps the focus
    for name, url, wait, press, fn, want in [
            ('Not now', '#/contacts', '.reqrow', '.reqrow button:text-is("Not now")', 'connection_decline', 'BUTTON Not now'),
            ('the directory’s Accept', '#/contacts/everyone', '.dt [data-act=accept]', '.dt [data-act=accept]', 'connection_accept', 'BUTTON Accept')]:
        c, pg = opened(mock(conns=[ask()]), BASE + '/app/' + url, init=QUICK + f"window.__rpcFailIf = n => n === '{fn}';", wait=wait); pg.wait_for_timeout(500)
        pg.locator(press).first.click(); pg.wait_for_selector('.flash', timeout=6000); pg.wait_for_timeout(200); lands(pg, f'{name} that failed keeps the focus', want); c.close()
    # a request that has run out holds nobody: Ask to connect asks afresh
    c, pg = member('samito', mock(conns=[conn(at=ago(days=400))])); btn(pg, 'Ask to connect').click(); pg.wait_for_timeout(900); k = pg.evaluate("window.__MOCK.tables.connections.map(x => x.created_at)")
    check('a request that ran out: Ask to connect sends a new one', len(k) == 1 and k[0] > ago(days=1) and pg.locator('.askbox').count() == 1, k); c.close()

    # ---------- the words ----------
    # Spanish names no one's gender; Japanese signs in with ログイン; what the other person isn't told is said as elsewhere
    mine = lambda f: {k: v for k, v in json.load(open(f'docs/app/i18n/{f}.json')).items() if k.startswith(('scan.', 'ask.'))}
    es, ja = mine('es-419'), mine('ja')
    check('es: no gendered word for a person', not [k for k, v in es.items() if re.search(r'conectad(as?|os)\b|\b(est|qued)\w* conectado\b|\b(solo|invitad[oa]|él|ella|ellos|ellas)\b', v, re.I)], [v for v in es.values() if re.search('conectad', v)])
    check('ja: the usual word for signing in, and for not being told', not [k for k, v in ja.items() if 'サインイン' in v or '知らされ' in v])
    for f in ('en', 'ja', 'es-419'):
        s = json.load(open(f'docs/app/i18n/{f}.json'))
        gone = [k for k in ('public.add', 'public.added', 'public.add_retry', 'public.signin_to_add', 'public.profile_to_add', 'public.own_card', 'public.scan_here', 'public.scan_laptop') if k in s]
        check(f'{f}: none of the words that said a scan connects at once', not gone, gone)
    en = json.load(open('docs/app/i18n/en.json'))
    check('es: “connected now” names no one’s gender', not re.search(r'conectad[oa]', json.load(open('docs/app/i18n/es-419.json'))['dir.connected_now']))
    check('en: the heading says each other', en['sec.how_known'] == 'How you know each other')
    said = [k for k, v in en.items() if isinstance(v, str) and re.search(r'scan', v, re.I) and re.search(r'connects? you|swaps?|at once|instantly', v, re.I)]
    check('en: nothing says a scan connects', not said, said)
    b.close()
print('errors:', errs)
