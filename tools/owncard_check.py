# Showing a card (new-look 04): yours, a business's, an event's and one passed on, in one look.
#  - The tabs with one work email, the list that folds away with two or more, what each is called, and the line on the card.
#  - The link and the code stay the card's own; every button has its own share; a load that fails can be tried again.
#  - On a computer the card is a pop-up over the page you're on, which is there again when it closes, scrolled as it was;
#    from its own address your profile is behind it. On a phone it's the whole screen.
# Usage: python3 tools/owncard_check.py <390|1280>     FS_SHOTS=<folder> keeps a picture of each state.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, re, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
WIDE, SHOTS = W >= 900, os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else ' :: ' + str(info)[:500]))
    if not ok: errs.append(name)
uid = lambda n: f'00000000-0000-4000-8000-0000000000{n}'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'aka': 'Tim from DISCO', 'roles': 'Biz builder', 'company': 'Elsewhere', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
leo = {'id': uid('c1'), 'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'roles': 'A&R', 'company': 'Northside', 'city': 'Seoul', 'pass_on': True}
box = {'id': uid('b1'), 'name': 'Box Brats', 'handle': 'boxbrats', 'logo_path': None, 'parent_id': None, 'city': 'Auckland', 'links': []}
koze = {'id': uid('b2'), 'name': 'Koze Music', 'handle': 'koze', 'logo_path': None, 'parent_id': None, 'links': []}
work = lambda n, email, title=None, biz=None, typed=None: {'id': uid(n), 'profile_id': 'u1', 'email': email, 'title': title, 'business_id': biz and biz['id'], 'business_typed': typed, 'position': int(n[1])}
ev = {'id': uid('e1'), 'host_id': 'u1', 'business_id': box['id'], 'title': 'Northside showcase #12', 'starts_at': '2099-12-18T02:00:00Z', 'timezone': 'Pacific/Auckland', 'venue': 'Foro Norte', 'city': 'Auckland', 'links': [], 'translations': {}, 'partners': [], 'visibility': 'members', 'cancelled': False}
A = work('a1', 'tim@boxbrats.co.nz', 'Biz builder', box); B = work('a2', 'bookings@boxbrats.co.nz', None, box)
C = work('a3', 'tim@harboursounds.co.nz', 'Head of sync', None, 'Harbour Sounds'); D = work('a4', 'tim@kozemusic.com', None, koze); E = work('a5', 'tim@nowhere.example')
def mock(works=(), bizs=(box, koze)):
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': {'profiles': [me, leo], 'profile_private': [{'id': 'u1', 'channels': {'instagram': 'tb'}, 'card_shows': {'email': True, 'work_email': True}}],
        'work_emails': list(works), 'businesses': list(bizs), 'business_members': [], 'business_follows': [], 'events': [ev], 'rsvps': [], 'event_organizers': [], 'event_series': [], 'series_regulars': [], 'my_log_events': [], 'met_at': [],
        'connections': [{'id': 'c1', 'requester': 'u1', 'addressee': leo['id'], 'status': 'accepted', 'created_at': '2026-12-01T00:00:00Z'}]},
        'rpc': {'am_i_admin': False, 'my_signup': None, 'can_i_manage_event': True, 'events_together': [], 'pass_on_card': {'card_id': 'card-leo', 'code': uid('99'), 'handle': 'leo'}}}
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_at(m, path, init=''):
        c = b.new_context(viewport={'width': W, 'height': 844 if W < 900 else 900}); c.grant_permissions(['clipboard-read', 'clipboard-write'])
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.print=()=>{window.__printed=(window.__printed||0)+1};' + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        if not SHOTS: c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.goto(BASE + '/app/' + path); pg.wait_for_timeout(900); return c, pg
    def shot(pg, name):
        if SHOTS: pg.wait_for_timeout(300); pg.screenshot(path=f'{SHOTS}/{name}-{W}.png')
    show = lambda pg: pg.locator('.showmode').inner_text()
    line = lambda pg: [x.strip() for e in pg.locator('.showcard .mycard-id .cardlines p').all() for x in e.inner_text().split('\n') if x.strip()]
    # as other people see it: what you do, the business on its own line, then your city (beside the business on a computer)
    as_seen = lambda role, biz, city='Auckland': ([role] if role else []) + ([f'{biz} · {city}'] if biz and WIDE else [biz, city] if biz else [city])
    shares = lambda pg: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'record_share']
    wrote = lambda pg: [x for x in pg.evaluate('window.__writes || []') if x['table'] in ('cards', 'work_emails', 'profile_private', 'profiles')]
    wide_open = lambda pg: pg.evaluate("() => { const d = document.querySelector('dialog.showdlg'); return !!d && d.matches(':modal'); }")
    fits = lambda pg: pg.evaluate("() => { const x = document.querySelector('dialog.showdlg') || document.documentElement; return x.scrollWidth <= x.clientWidth; }")

    # a button of the row whose icon or words come within 4px of its edge or of each other, or that has three lines
    tight = lambda pg: pg.evaluate("""() => [...document.querySelectorAll('.acts .act')].map(b => {
      const o = b.getBoundingClientRect(), i = b.firstChild.getBoundingClientRect(), w = b.lastChild.getBoundingClientRect();
      return [b.textContent, i.left - o.left, w.left - i.right, o.right - w.right, w.height]; }).filter(x => x[1] < 4 || x[2] < 4 || x[3] < 4 || x[4] > 32)""")
    whole = lambda pg: pg.evaluate("() => { const s = document.querySelector('.facetabs .face:first-child span'); return s.scrollWidth <= s.clientWidth; }")

    # ---- no work email: one card, no tabs ----
    c, pg = open_at(mock(), '#/card')
    check('one card: “My card”, no tabs and no list', pg.locator('.showname').inner_text() == 'My card' and pg.locator('.facetabs, .cardfaces').count() == 0)
    check('what you do, the company you typed and your city, and nothing else about you', line(pg) == as_seen('Biz builder', 'Elsewhere') and not any(x in show(pg) for x in ('aka', 'DISCO', 'tim@example.com', 'Personal card')), line(pg))
    check('the same lines as on the card other people see', pg.evaluate("async o => { const at = k => performance.getEntriesByType('resource').map(r => r.name).find(n => n.includes('/app/' + k)); const { cardLines } = await import(at('scan.js')); const d = document.createElement('div'); d.append(...cardLines(o.roles, o.company, o.city)); return d.innerHTML === document.querySelector('.showcard .cardlines').innerHTML; }", me))
    check('the drawn words under the code', 'Scan to connect. You both say yes.' in show(pg))
    check('a pop-up on a computer, the whole screen on a phone', wide_open(pg) == WIDE and pg.locator('.shell').count() == (1 if WIDE else 0))
    if WIDE: check('from its own address, your profile is behind it', pg.locator('main .mypage .profname').count() == 1 and pg.url.endswith('#/card'))
    check('the code is the size drawn', pg.evaluate("() => { const r = document.querySelector('.showcard .qr.onscreen').getBoundingClientRect(); return [r.width, r.height]; }") == ([260, 260] if WIDE else [230, 230]))
    check('one "show" share', [s['p_method'] for s in shares(pg)] == ['show'], shares(pg))
    url = pg.locator('.linkbox .url').inner_text()
    check('the link is written without https://', url.startswith('localhost') and '/app/card.html?h=timbern&k=' in url, url)
    pg.locator('.linkbox .copy').click(); pg.wait_for_timeout(300); copied = pg.evaluate('navigator.clipboard.readText()')
    check('Copy link copies the whole of it, and says so', copied == 'http://' + url and pg.locator('.linkbox .copy').inner_text() == 'Copied', (copied, url))
    pg.evaluate("() => { const r = document.createRange(), u = document.querySelector('.linkbox .url').firstChild; r.setStart(u, 3); r.setEnd(u, 12); getSelection().removeAllRanges(); getSelection().addRange(r); document.execCommand('copy'); }")
    check('copied by hand, it is the whole link too', pg.evaluate('navigator.clipboard.readText()') == copied)
    check('the three buttons, in order', pg.locator('.acts .act').all_inner_texts() == ['Send', 'Save QR', 'Print'], pg.locator('.acts').inner_text())
    pg.emulate_media(media='print')
    check('on paper: the card with its code, and nothing round it', pg.locator('.showcard .qr.forprint').is_visible() and not any(pg.locator(x).is_visible() for x in ('.showtop', '.linkbox', '.acts')) and not (WIDE and pg.locator('#app').is_visible()))
    pg.emulate_media(media='screen')
    pg.locator('.showtop a.iconbtn').click(); pg.wait_for_timeout(700)
    check('closed: your profile', pg.url.endswith('#/profile') and pg.locator('.showmode').count() == 0 and pg.locator('main .profname').count() == 1 and not pg.evaluate("document.body.classList.contains('showing')"), pg.url)
    c.close()

    # ---- one work email: two tabs ----
    c, pg = open_at(mock([A]), '#/card')
    check('one work email: two tabs, Personal first', pg.locator('.facetabs [role=tab]').all_inner_texts() == ['Personal', 'Box Brats'] and pg.locator('.showname').inner_text() == 'My card')
    shot(pg, 'Showcard-personal')
    pg.locator('.facetabs .face', has_text='Box Brats').click(); pg.wait_for_timeout(600)
    check('the work card: role at business · city', line(pg) == as_seen('Biz builder', 'Box Brats') and 'tim@boxbrats' not in show(pg), show(pg))
    code = pg.evaluate('window.__MOCK.cards.find(x => x.kind === "work").code')
    check('and its own link', 'k=' + code in pg.locator('.linkbox .url').inner_text())
    check('the focus stays on the tab', pg.evaluate("document.activeElement.textContent") == 'Box Brats')
    if WIDE: check('still one pop-up, the page behind untouched', pg.locator('dialog').count() == 1 and pg.locator('main .mypage').count() == 1)
    shot(pg, 'Showcard-work')
    n = len(shares(pg)); pg.locator('.facetabs .on').click(); pg.wait_for_timeout(300)
    check('pressing the tab that’s showing does nothing', len(shares(pg)) == n)
    c.close()
    long = 'The Harbour and Western Suburbs Recorded Sound Preservation Society of Aotearoa New Zealand'
    c, pg = open_at(mock([C]), '#/card', "localStorage.setItem('fs_face', '%s');" % C['id'])
    check('a business with no page: the name as typed, no link', pg.locator('.facetabs .on').inner_text() == 'Harbour Sounds' and line(pg) == as_seen('Head of sync', 'Harbour Sounds') and pg.locator('.showcard a').count() == 0, show(pg)); shot(pg, 'Showcard-nopage'); c.close()
    c, pg = open_at(mock([dict(C, business_typed=long)]), '#/card', "localStorage.setItem('fs_face', '%s');" % C['id'])
    check('a long name is cut short on the tab and whole on the card', pg.evaluate("() => { const s = document.querySelector('.facetabs .on span'); return s.scrollWidth > s.clientWidth; }") and whole(pg) and long in ' '.join(line(pg)) and fits(pg)); shot(pg, 'Showcard-longname'); c.close()
    c, pg = open_at(mock([E]), '#/card', "localStorage.setItem('fs_face', '%s');" % E['id'])
    check('no business at all: named by its address', pg.locator('.facetabs .on').inner_text() == 'tim@nowhere.example' and line(pg) == as_seen('Biz builder', None), show(pg)); c.close()
    for name, w, want in (('norole', D, as_seen(None, 'Koze Music')), ('norole-nobiz', E, ['Auckland'])):
        m = mock([w]); m['tables']['profiles'] = [dict(me, roles=None), leo]
        c, pg = open_at(m, '#/card', "localStorage.setItem('fs_face', '%s');" % w['id'])
        check(f'{name}: the line has what there is', line(pg) == want, line(pg)); shot(pg, 'Showcard-' + name); c.close()

    # ---- two or more: the list ----
    c, pg = open_at(mock([A, B]), '#/card')
    check('two at one business: the list, not tabs', pg.locator('.cardfaces').count() == 1 and pg.locator('.facetabs').count() == 0); c.close()
    c, pg = open_at(mock([A, B, C, D, E]), '#/card', "if (!localStorage.fs_face) localStorage.setItem('fs_face', '%s');" % A['id'])
    rows = [x.split('\n') for x in pg.locator('.facelist .face .cardname').all_inner_texts()]
    check('“My cards”, a row for each, the address only where the name isn’t enough', pg.locator('.showname').inner_text() == 'My cards'
          and rows == [['Personal'], ['Box Brats', 'tim@boxbrats.co.nz'], ['Box Brats', 'bookings@boxbrats.co.nz'], ['Harbour Sounds'], ['Koze Music'], ['tim@nowhere.example']], rows)
    check('an envelope where there’s no page, the initial where there’s no logo', pg.evaluate("() => [...document.querySelectorAll('.facelist .face')].map(f => f.querySelector('.avatar') ? 'person' : f.querySelector('.logo svg') ? 'envelope' : 'logo')") == ['person', 'logo', 'logo', 'envelope', 'logo', 'envelope'])
    check('the address is under the name', pg.evaluate("() => { const f = document.querySelector('.facelist .on'), n = f.querySelector('.nm').getBoundingClientRect(), a = f.querySelector('.hint').getBoundingClientRect(); return a.top >= n.bottom - 1 && a.left === n.left; }"))
    marks = lambda pg: pg.evaluate("() => [...document.querySelectorAll('.facelist .logo:not(.nopage)')].map(l => [l.textContent, getComputedStyle(l).backgroundColor])")
    check('no logo: two letters on light grey; the envelope is on white', marks(pg) == [['BB', 'rgb(243, 243, 243)']] * 2 + [['KM', 'rgb(243, 243, 243)']] and pg.evaluate("getComputedStyle(document.querySelector('.facelist .nopage')).backgroundColor") == 'rgb(255, 255, 255)', marks(pg))
    pick = pg.locator('.facepick')
    check('it starts open, with the card that’s showing picked', pick.get_attribute('aria-expanded') == 'true' and pick.inner_text() == 'Box Brats · tim@boxbrats.co.nz' and pg.locator('.facelist .on').count() == 1, pick.inner_text())
    shot(pg, 'Cardfour-open')
    pg.locator('.facelist .face', has_text='Harbour Sounds').click(); pg.wait_for_timeout(600)
    check('a pick folds it and shows that card', not pg.locator('.facelist').is_visible() and pg.locator('.facepick').inner_text() == 'Harbour Sounds' and line(pg) == as_seen('Head of sync', 'Harbour Sounds'), show(pg))
    check('the focus is on the line that opens it', pg.evaluate("document.activeElement.className") == 'facepick'); shot(pg, 'Cardfour-folded')
    n = len(shares(pg)); pg.locator('.facepick').click()
    check('it opens again, with no new share', pg.locator('.facelist').is_visible() and len(shares(pg)) == n); shot(pg, 'Cardfour-nopage')
    pg.locator('.facelist .on').click(); check('picking the same card only folds it', not pg.locator('.facelist').is_visible() and len(shares(pg)) == n)
    check('nothing is wider than the screen', fits(pg))
    check('showing cards writes nothing but shares', not wrote(pg), wrote(pg)); c.close()

    names = [dict(box, name=n, id=uid(f'd{i}')) for i, n in enumerate(('Loudspeaker', '音楽工房', '東京 サウンド'))]
    c, pg = open_at(mock([work(f'a{i + 1}', f'tim@b{i}.example', None, x) for i, x in enumerate(names)], names), '#/card')
    check('one word: one letter; Japanese the same, by its spaces', [m[0] for m in marks(pg)] == ['L', '音', '東サ'], marks(pg)); c.close()
    far = dict(A, email='international.bookings.and.partnerships@boxbrats.co.nz')
    c, pg = open_at(mock([far, B]), '#/card', "localStorage.setItem('fs_face', '%s');" % A['id']); pg.locator('.facepick').click()
    check('folded, a long address is there in full', far['email'] in pg.locator('.facepick').inner_text() and not pg.locator('.facelist').is_visible() and fits(pg)); shot(pg, 'Cardfour-folded-longaddress'); c.close()

    # ---- every row of buttons, and the tabs, in Japanese and Spanish ----
    for lang in ('ja', 'es-419'):
        m = mock([dict(C, business_typed=long)]); m['tables']['profiles'] = [dict(me, locale=lang), leo]
        for name, at in (('own', '#/card'), ('business', '#/b/boxbrats/card'), ('event', '#/event/' + ev['id'] + '/card'), ('passed-on', '#/m/leo/card')):
            c, pg = open_at(m, at)
            check(f'{lang}, {name}: in that language, room round each button’s words', pg.evaluate('document.documentElement.lang').startswith(lang[:2]) and pg.locator('.acts .act').count() >= 1 and not tight(pg) and fits(pg), tight(pg))
            if name == 'own': check(f'{lang}: the first tab keeps its whole word', whole(pg))
            shot(pg, f'Showcard-{name}-{lang}'); c.close()

    # ---- the card can't be read: Try again, where the card would be ----
    c, pg = open_at(mock([A]), '#/card', "let n = 6; window.__rpcFailIf = f => f === 'my_cards' && n-- > 0;"); pg.wait_for_timeout(9000)
    check('six failed reads: it says so, with a way to close', 'Couldn’t load your card. It’s probably your connection.' in show(pg) and pg.locator('.showtop a').count() == 1 and pg.locator('.showcard').count() == 0, show(pg)); shot(pg, 'Showcard-failed')
    pg.locator('.showmode button', has_text='Try again').click(); pg.wait_for_timeout(900)
    check('Try again shows the card', pg.locator('.showcard .qr.onscreen').count() == 1); c.close()

    # ---- business, event, passed on: the same look; over the page they were opened from ----
    for name, page, title, says, acts in (('business', '#/b/boxbrats', 'Share Box Brats', 'Scan to see Box Brats', 3), ('event', '#/event/' + ev['id'], 'Share this event', 'Scan to see the event', 3), ('passed-on', '#/m/leo', 'Leo’s card', 'It shows Tim introduced you', 1)):
        c, pg = open_at(mock([A]), page)
        pg.evaluate("() => { document.querySelector('main').style.minHeight = '3000px'; scrollTo(0, 120); }")
        pg.evaluate("window.__was = document.querySelector('main')")
        pg.locator('main a[href="%s/card"]' % page).first.evaluate('a => a.click()'); pg.wait_for_timeout(900)
        check(f'{name}: its card, with its title and its words', says in show(pg) and (not title or pg.locator('.showname').inner_text() == title) and pg.locator('.acts .act').count() == acts, show(pg))
        check(f'{name}: ' + ('over the page it was opened from, which is as it was' if WIDE else 'the whole screen'), wide_open(pg) == WIDE and pg.evaluate("document.querySelector('main') === window.__was && scrollY === 120") == WIDE)
        check(f'{name}: room round each button’s words', not tight(pg), tight(pg)); shot(pg, 'Showcard-' + name)
        if WIDE: pg.keyboard.press('Escape')
        else: pg.locator('.showtop a.iconbtn').click()
        pg.wait_for_timeout(900)
        check(f'{name}: closed, back on that page', pg.url.endswith(page) and pg.locator('.showmode').count() == 0 and pg.locator('main a[href="%s/card"]' % page).count() >= 1, pg.url)
        if WIDE: check(f'{name}: the button that opened it has the focus', pg.evaluate("document.activeElement.getAttribute('href')") == page + '/card')
        c.close()
        c, pg = open_at(mock([A]), page + '/card')
        check(f'{name}: opened from its own address', says in show(pg) and wide_open(pg) == WIDE and (not WIDE or pg.locator('main .mypage').count() == 1), show(pg))
        if name == 'business': check('business: no logo: two letters on light grey', pg.evaluate("(e => [e.textContent, getComputedStyle(e).backgroundColor])(document.querySelector('.showcard .logo'))") == ['BB', 'rgb(243, 243, 243)'])
        if name == 'passed-on': lines = pg.locator('.showcard .cardlines').locator('.cardrole, .cardbiz > b:first-child, .cardcity'); tops = lines.evaluate_all('l => l.map(x => Math.round(x.getBoundingClientRect().bottom))'); check('passed-on: the role, the business and the city, set as on your own card', lines.all_inner_texts() == ['A&R', 'Northside', 'Seoul'] and tops[1] - tops[0] >= 20 and (abs(tops[2] - tops[1]) < 4 if WIDE else tops[2] - tops[1] >= 20), (tops, pg.locator('.showcard').inner_text()))
        else: shot(pg, f'Showcard-{name}-ownaddress')
        pg.locator('.showtop a.iconbtn').click(); pg.wait_for_timeout(900)
        check(f'{name}: and closed', pg.url.endswith('#/profile' if WIDE else page) and pg.locator('.showmode').count() == 0, pg.url); c.close()

    if WIDE:
        # ---- your own card over another page, Back, and a page that opens instead ----
        c, pg = open_at(mock([A]), '#/contacts')
        pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(700)
        check('your card opens over Contacts', wide_open(pg) and pg.locator('main .mypage').count() == 0 and pg.locator('.showtop a').get_attribute('href') == '#/contacts')
        pg.go_back(); pg.wait_for_timeout(700)
        check('the browser’s Back closes it', pg.url.endswith('#/contacts') and pg.locator('dialog[open], .showmode').count() == 0, [pg.url, pg.evaluate("[...document.querySelectorAll('dialog')].map(d => d.className + (d.open ? ' open' : ''))")])
        pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(700); pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(900)
        check('another address takes it away', pg.locator('dialog').count() == 0 and not pg.evaluate("document.body.classList.contains('showing')"))
        pg.evaluate("location.hash = '#/b/nobody/card'"); pg.wait_for_timeout(900)
        check('an address with no card behind it says so in the pop-up, over the page it came from', pg.locator('dialog').count() == 1 and pg.locator('dialog .card.pinned').count() == 1 and pg.locator('.shell main').count() == 1); c.close()
        c, pg = open_at(mock([A]), '#/card')
        pg.evaluate("() => { window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null); }"); pg.wait_for_timeout(700)
        check('signed out: the card goes with everything else', pg.locator('dialog').count() == 0 and 'Tim Bern' not in pg.locator('body').inner_text()); c.close()
        c, pg = open_at(mock([A, B, C, D, E]), '#/card'); pg.set_viewport_size({'width': 1280, 'height': 500})
        check('taller than the window: the pop-up scrolls', pg.evaluate("() => { const d = document.querySelector('.showdlg'); return d.scrollHeight > d.clientHeight && d.getBoundingClientRect().bottom <= innerHeight; }")); c.close()
        # ---- the page beneath stays as it was: what's typed, its scroll, its focus, with nothing asked and nothing read ----
        asked = lambda pg, say: (lambda l: (pg.on('dialog', lambda d: (l.append(d.message), d.accept() if say[0] else d.dismiss())), l)[1])([])
        reads = lambda pg: pg.evaluate("[(window.__rpcs || []).map(r => r.fn).filter(f => !/track|activity/.test(f)).length, (window.__fromCalls || []).length]")
        same = lambda pg: pg.evaluate("document.querySelector('main') === window.__was")
        def mark_page(pg): pg.evaluate("window.__was = document.querySelector('main')")
        event = '#/event/' + ev['id']
        PAGES = (('the introduce box', '#/m/leo', '.pintro textarea', '#/m/leo/card', lambda pg: pg.locator('main button', has_text='Introduce').first.click()),
            ('the tag box', '#/m/leo/notes', 'main input[maxlength="40"]', '#/m/leo/card', lambda pg: pg.locator('.addtag').click()), ('the add-organizer box', event, 'main input[placeholder="@handle"]', event + '/card', None),
            ('feedback', '#/feedback', 'main textarea', '#/card', None), ('your name and photo', '#/profile/name', 'main input[name=aka]', '#/card', None),
            ('an open section of your profile', '#/profile', '#ways input[name=instagram]', '#/card', lambda pg: pg.locator('#ways-edit').click()))
        for name, page, box_sel, card, first in PAGES:
            for how in ('x', 'Escape', 'Back'):
                c, pg = open_at(mock([A]), page); said = asked(pg, [False]); pg.set_viewport_size({'width': 1280, 'height': 420})
                if first: first(pg)
                field = pg.locator(box_sel).first; field.click(); pg.keyboard.type('half typed'); pg.wait_for_timeout(500); mark_page(pg); typed = field.input_value()
                pg.evaluate("scrollTo(0, 500)"); y = pg.evaluate('scrollY'); at = pg.evaluate("window.__at = document.activeElement, document.activeElement.tagName")
                pg.evaluate('a => { location.hash = a; }', card); pg.wait_for_timeout(900)
                opened = wide_open(pg) and same(pg) and not said; n = reads(pg)
                if not wide_open(pg): check(f'{name}, closed with {how}: the card opens, asking nothing', False, said); c.close(); continue
                if how == 'x': pg.locator('.showtop a.iconbtn').click()
                elif how == 'Escape': pg.keyboard.press('Escape')
                else: pg.go_back()
                pg.wait_for_timeout(900)
                got = [opened, same(pg), field.input_value() if same(pg) else None, pg.evaluate('scrollY') == y, pg.evaluate('document.activeElement === window.__at'), reads(pg) == n, said, pg.url.endswith(page), pg.locator('dialog').count()]
                check(f'{name}, closed with {how}: the page is as it was', got == [True, True, typed, True, True, True, [], True, 0] and 'half typed' in typed, got); c.close()

        # ---- leaving still asks, from the card and after it ----
        c, pg = open_at(mock([A]), '#/profile/name'); say = [False]; said = asked(pg, say)
        field = pg.locator(PAGES[4][2]).first; field.click(); pg.keyboard.type('half typed'); pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(900)
        leave = lambda: (pg.evaluate("() => { const a = Object.assign(document.createElement('a'), { href: '#/events', textContent: 'x' }); document.querySelector('.showmode').append(a); a.click(); a.remove(); }"), pg.wait_for_timeout(900))
        leave(); check('a link in the card asks before the page beneath is left; No keeps both', len(said) == 1 and wide_open(pg) and pg.url.endswith('#/card') and 'half typed' in field.input_value() and pg.evaluate("document.body.classList.contains('showing')"), said)
        pg.keyboard.press('Escape'); pg.wait_for_timeout(700); check('then the card closes over the page, asking nothing', len(said) == 1 and 'half typed' in field.input_value())
        pg.evaluate("location.hash = '#/events'"); pg.wait_for_timeout(700); check('and the page itself still asks', len(said) == 2 and pg.url.endswith('#/profile/name'), said)
        pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(900); say[0] = True; leave()
        check('Yes leaves both', len(said) == 3 and pg.url.endswith('#/events') and pg.locator('dialog').count() == 0 and pg.locator('main input[name=aka]').count() == 0, said); c.close()

        # ---- what the page beneath was reading or doing still arrives, and its menu and address stay its own ----
        c, pg = open_at(mock([A]), '#/contacts', "window.__hold = { rsvps: true };"); pg.evaluate("a => { location.hash = a; }", event); pg.wait_for_timeout(600)
        pg.evaluate("a => { location.hash = a; }", '#/card'); pg.wait_for_timeout(900)
        check('a page still loading is under the card', wide_open(pg) and pg.locator('main h1', has_text='Northside').count() == 0)
        pg.evaluate("window.__release('rsvps')"); pg.wait_for_timeout(900)
        lit = lambda pg: pg.evaluate("[...document.querySelectorAll('#side .nav-item.on')].map(a => a.getAttribute('href'))")
        check('it arrives beneath the card, which stays', wide_open(pg) and pg.url.endswith('#/card') and pg.locator('main h1', has_text='Northside').count() >= 1 and lit(pg) == ['#/events'], lit(pg))
        pg.go_back(); pg.wait_for_timeout(700); check('and is there when it closes', pg.locator('main h1', has_text='Northside').count() >= 1 and pg.url.endswith(event) and lit(pg) == ['#/events'])
        pg.evaluate("window.__MOCK.tables.profiles.push({ id: 'zz', handle: 'zed', first_name: 'Zed', last_name: 'Ng' }); window.__hold = { event_organizers: true }"); mark_page(pg)
        pg.locator('main input[placeholder="@handle"]').fill('@zed'); pg.locator('main form.search button', has_text='Add').click(); pg.wait_for_timeout(500)
        pg.evaluate("a => { location.hash = a; }", event + '/card'); pg.wait_for_timeout(600); pg.evaluate("window.__release('event_organizers')"); pg.wait_for_timeout(1200)
        check('an action’s own redraw goes beneath the card too', wide_open(pg) and not same(pg) and pg.locator('main', has_text='Zed Ng').count() == 1); pg.keyboard.press('Escape'); pg.wait_for_timeout(700)
        check('and the page works once the card is closed', pg.locator('main', has_text='Zed Ng').count() == 1 and pg.url.endswith(event)); c.close()

        # ---- what was just saved on the page is on the card opened over it, with nothing read again when it closes ----
        c, pg = open_at(mock([A]), '#/profile/work', "localStorage.setItem('fs_face', '%s');" % A['id'])
        pg.locator('#work-%s-edit' % A['id']).click(); pg.wait_for_timeout(500)
        pg.locator('main input[name=role]').fill('Head of everything'); pg.locator('main input[name=business]').fill('Night Shift'); pg.locator('main .bizopt').last.click()
        pg.locator('main form button[type=submit]').click(); pg.wait_for_timeout(900)
        pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(900)
        check('a role and business saved on the page are on the card', wide_open(pg) and line(pg) == as_seen('Head of everything', 'Night Shift') and pg.locator('.facetabs .on').inner_text() == 'Night Shift', show(pg))
        pg.keyboard.press('Escape'); pg.wait_for_timeout(700)
        check('and on the page beneath', all(x in pg.locator('main .worklist').inner_text() for x in ('Night Shift', 'Head of everything')))
        pg.evaluate("location.hash = '#/profile/name'"); pg.wait_for_timeout(700); pg.locator('main input[name=first_name]').fill('Timothy'); pg.locator('main input[name=city]').fill('Seoul'); pg.keyboard.press('Escape'); pg.locator('main form button[type=submit]').click(); pg.wait_for_timeout(1200)
        pg.locator('main a[href="#/card"]').first.click(); pg.wait_for_timeout(900)
        check('so are a name and a city', wide_open(pg) and 'Timothy Bern' in show(pg) and line(pg)[-1].endswith('Seoul'), show(pg)); pg.keyboard.press('Escape'); pg.wait_for_timeout(700)
        check('the profile beneath says the same', all(x in pg.locator('main .mypage').text_content() for x in ('Timothy Bern', 'Seoul', 'Night Shift')), pg.locator('main').inner_text()[:600])
        pg.locator('#ways-edit').click(); pg.wait_for_timeout(600); pg.locator('#ways input[name=instagram]').fill('newname'); pg.locator('#ways input[name=on_email]').evaluate('b => b.click()'); mark_page(pg)
        pg.locator('#ways button[type=submit]').click(); pg.wait_for_timeout(900); ways = pg.locator('#ways').inner_text()
        pg.locator('main a[href="#/card"]').first.click(); pg.wait_for_timeout(900); check('a card opens over ways just saved', wide_open(pg) and same(pg) and 'Timothy Bern' in show(pg)); n = reads(pg); pg.keyboard.press('Escape'); pg.wait_for_timeout(700)
        check('and they still say what was saved once it closes, with nothing read', same(pg) and 'newname' in ways and 'Not on card' in ways and pg.locator('#ways').inner_text() == ways and reads(pg) == n, ways)
        pg.evaluate("location.hash = '#/profile/work'"); pg.wait_for_timeout(700); pg.locator('#work-%s-edit' % A['id']).click(); pg.wait_for_timeout(500); pg.locator('.workoff button').click(); pg.wait_for_timeout(300); pg.locator('dialog .btn', has_text='Remove').last.click(); pg.wait_for_timeout(900)
        pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(900)
        check('a work email removed has no card any more', wide_open(pg) and line(pg) == as_seen('Biz builder', 'Elsewhere', 'Seoul') and pg.locator('.facetabs').count() == 0, show(pg)); c.close()

        # ---- too narrow for a pop-up meanwhile: the page is drawn again, and asks first when there's something to lose ----
        c, pg = open_at(mock([A]), '#/contacts'); mark_page(pg); pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(700)
        pg.set_viewport_size({'width': 700, 'height': 900}); pg.wait_for_timeout(300); pg.locator('.showtop a.iconbtn').click(); pg.wait_for_timeout(900)
        check('narrower than 900 since: the page is drawn again', not same(pg) and pg.url.endswith('#/contacts') and pg.locator('dialog[open], .showmode').count() == 0 and pg.locator('main h1').count() >= 1, [same(pg), pg.url, pg.locator('main h1').count()]); c.close()

        c, pg = open_at(mock([A]), '#/profile/name'); said = asked(pg, [False]); field = pg.locator(PAGES[4][2]).first; field.click(); pg.keyboard.type('half typed')
        pg.evaluate("location.hash = '#/card'"); pg.wait_for_timeout(700); pg.set_viewport_size({'width': 700, 'height': 900}); pg.wait_for_timeout(300); pg.locator('.showtop a.iconbtn').click(); pg.wait_for_timeout(700)
        check('with words not saved it asks first; No keeps them', len(said) == 1 and wide_open(pg) and 'half typed' in field.input_value(), said); c.close()

        # ---- a card that can't be read, over a page: said in the pop-up, and the page beneath stays ----
        for name, page, init, words in (('passed-on', '#/m/leo', "window.__rpcFailIf = f => f === 'pass_on_card';", 'Back'), ('event', event, 'events', 'Try again'), ('business', '#/b/boxbrats', 'businesses', 'Try again')):
            c, pg = open_at(mock([A]), page); mark_page(pg); pg.evaluate(init if 'window' in init else "window.__readFail = { %s: true }" % init)
            pg.evaluate("a => { location.hash = a; }", page + '/card'); pg.wait_for_timeout(5500)
            check(f'{name}: a card that can’t be read says so in the pop-up', wide_open(pg) and same(pg) and words in show(pg), pg.locator('body').inner_text()[-300:])
            if words == 'Try again' and wide_open(pg):
                pg.evaluate("window.__readFail = {}"); pg.locator('.showmode button', has_text='Try again').click(); pg.wait_for_timeout(1200)
                check(f'{name}: Try again shows it, still over the page', wide_open(pg) and same(pg) and pg.locator('.showcard').count() == 1)
            pg.keyboard.press('Escape'); pg.wait_for_timeout(600); check(f'{name}: and the page is there', same(pg) and pg.locator('dialog').count() == 0); c.close()
        # ---- a card's address with no business there, over a page with something typed: said in the pop-up, nothing asked or lost ----
        for name, rpc, first, words in (('no such business', None, '', 'That business page doesn\'t exist'), ('one that couldn’t be looked up', None, "window.__rpcFailIf = f => f === 'public_business';", 'Try again'), ('one with a new handle', {'handle': 'boxbrats', 'name': 'Box Brats'}, '', 'Box Brats')):
            m = mock([A]); m['rpc']['public_business'] = rpc
            c, pg = open_at(m, '#/profile/name'); said = asked(pg, [False]); field = pg.locator(PAGES[4][2]).first; field.click(); pg.keyboard.type('half typed'); mark_page(pg); pg.evaluate(first or '0')
            pg.evaluate("location.hash = '#/b/nobody_here/card'"); pg.wait_for_timeout(5500 if first else 1500)
            check(f'{name}: the pop-up says so, over the page', wide_open(pg) and same(pg) and words in show(pg) and said == [], (said, pg.locator('body').inner_text()[-300:]))
            if first and wide_open(pg):
                pg.evaluate('window.__rpcFailIf = null'); pg.locator('.showmode button', has_text='Try again').click(); pg.wait_for_timeout(1500)
                check(f'{name}: Try again answers, still over the page', wide_open(pg) and same(pg) and 'That business page doesn\'t exist' in show(pg) and said == [], show(pg) if wide_open(pg) else '')
            if wide_open(pg): pg.keyboard.press('Escape'); pg.wait_for_timeout(600)
            check(f'{name}: and what was typed is there', same(pg) and pg.locator('dialog').count() == 0 and 'half typed' in pg.locator(PAGES[4][2]).first.input_value() and said == [], said); c.close()
        # ---- a print of an event's poster from the pop-up ----
        c, pg = open_at(mock([A]), '#/event/' + ev['id'] + '/card')
        pg.locator('.acts .act', has_text='Print poster').click(); [pg.wait_for_timeout(300) for _ in range(40) if not pg.evaluate('window.__printed')]; pg.emulate_media(media='print')
        check('Print poster prints the poster alone', pg.locator('.printposter').is_visible() and not pg.locator('.showcard').is_visible() and not pg.locator('#app').is_visible(), pg.evaluate("[...document.querySelectorAll('.printposter,.showcard,#app')].map(x => [x.className || x.id, getComputedStyle(x).display, x.getBoundingClientRect().height])")); c.close()
    b.close()
print('errors:', errs if errs else '[]')
