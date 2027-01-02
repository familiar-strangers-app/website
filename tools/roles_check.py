# What you do (new-look 103 part 4b): #/profile/roles, and where a member's own roles show.
#  - the page: main, others, each business (on the team, then only a work email), "Not said yet", who has which section
#  - the box: what it finds, in any language, the words typed last, Save only with a pick, one they have already
#  - what each press sends, what the page shows after it, and what a save that fails leaves and says
#  - the profile's line and the row on "You", and that its Save sends no role
#  - a work email's role: from the list or typed, the line under it for each Business box, a page they're new at, two at once
#  - in Japanese and Spanish: the list's names, a typed one as typed, and the English name is what's kept
#  - another member signing in: nothing of the first one's is sent or shown
# Usage: python3 tools/roles_check.py [390|1280]      (FS_SHOTS=<folder> also takes pictures)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import copy, json, os, sys
stub = open('tools/stub-supabase.js').read()
SHOTS = os.environ.get('FS_SHOTS')
T = {l: json.load(open(f'docs/app/i18n/{l}.json')) for l in ('en', 'ja', 'es-419')}
ME = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'aka': 'Tim from DISCO', 'city': 'Auckland', 'roles': 'Biz builder', 'role_id': None, 'company': 'Box Brats',
      'locale': 'en', 'linkedin': None, 'find_level': 'exact', 'find_by_email': True, 'searchable': False, 'auto_accept': True, 'card_photo': True, 'pass_on': True}
SAM = {**ME, 'id': 'u2', 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Ito', 'aka': None, 'roles': 'Drummer', 'company': None}
BIZ = [{'id': 'b1', 'name': 'Box Brats', 'handle': 'boxbrats', 'kind': 'company', 'status': 'active'}, {'id': 'b2', 'name': 'Northside Records', 'handle': 'northside', 'kind': 'company', 'status': 'active'},
       {'id': 'b3', 'name': 'Koze Music', 'handle': 'koze', 'kind': 'company', 'status': 'active', 'city': 'Osaka'}]
TEAM = [{'business_id': 'b1', 'profile_id': 'u1', 'role': 'admin', 'title': 'Biz builder', 'title_own': True}, {'business_id': 'b2', 'profile_id': 'u1', 'role': 'team', 'title': None}]
WORK = [{'id': 'w1', 'profile_id': 'u1', 'email': 'tim@boxbrats.co.nz', 'title': 'Biz builder', 'role_id': None, 'business_id': 'b1', 'business_typed': 'Box Brats', 'position': 0}]
KOZE = {'id': 'w2', 'profile_id': 'u1', 'email': 'tim@koze.jp', 'title': 'Booker', 'role_id': None, 'business_id': 'b3', 'business_typed': 'Koze Music', 'position': 1}
LOOSE = {'id': 'w3', 'profile_id': 'u1', 'email': 'tim@tiny.jp', 'title': 'Booker', 'role_id': None, 'business_id': None, 'business_typed': 'Tiny Label', 'position': 2}
SUPER = {'id': 'o1', 'role_id': 'ir13', 'words': None}   # Music supervisor
TOUR = {'id': 'o2', 'role_id': None, 'words': 'Tour manager'}
errs = []
def check(W, ok, what, info=''):
    if not ok: errs.append(f'{W}: {what}' + (f' :: {str(info)[:500]}' if info != '' else ''))
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_page(W, path='#/profile/roles', me=None, others=(SUPER,), team=TEAM, work=WORK, first='', lang='en'):
        ctx = b.new_context(viewport={'width': W, 'height': 844})
        mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'otherRoles': copy.deepcopy(list(others)),
                'tables': {'profiles': [{**copy.deepcopy(ME), 'locale': lang, **(me or {})}, copy.deepcopy(SAM)], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'work_emails': copy.deepcopy(work),
                           'work_email_requests': [], 'businesses': BIZ, 'business_members': copy.deepcopy(team), 'profile_story': []},
                'rpc': {'am_i_admin': False, 'am_i_approved': True}}
        ctx.add_init_script('window.__MOCK = window.__MOCK || ' + json.dumps(mock) + '; window.__dbTiming = { tries: 3, limitMs: 20000, pauseMs: 60 };' + f"localStorage.setItem('fs_lang', '{lang}');" + first)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        pg.goto(BASE + '/app/' + path); pg.wait_for_timeout(700)
        return ctx, pg
    wait = lambda pg, ms=300: pg.wait_for_timeout(ms)
    def shot(pg, W, name, full=True):
        if SHOTS: pg.screenshot(path=f'{SHOTS}/{name}-{W}.png', full_page=full)
    ROLE_CALLS = ('role_main_set', 'role_other_add', 'role_other_remove', 'role_other_to_main', 'role_business_set')
    def calls(pg): return [[c['fn'], {k: v for k, v in c['args'].items() if v is not None}] for c in pg.evaluate('window.__rpcs || []') if c['fn'] in ROLE_CALLS]
    def writes(pg, table): return [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table]
    def stored(pg, table): return pg.evaluate('t => window.__MOCK.tables[t]', table)
    main = lambda pg: pg.locator('main').inner_text()
    def page_of(pg):   # each heading with its rows and hints
        return pg.evaluate("""() => { const out = {}; let k = null; for (const e of document.querySelector('.rolepage .rolespot').children) {
          if (e.matches('.sechead')) out[k = e.innerText.toLowerCase()] = []; else if (k) out[k].push([...e.children].some(c => c.matches('.rolebiz')) ? [e.querySelector('.rolebiz > span:last-child').innerText, e.querySelector('.ends').innerText].join('\\n').split('\\n').map(x => x.trim()).filter(Boolean).join(' | ') : e.innerText.split('\\n').map(x => x.trim()).filter(Boolean).join(' | ')); } return out; }""")
    dlg = lambda pg: pg.locator('dialog.rolepick')
    opts = lambda pg: [x.split('\n')[0].strip() for x in dlg(pg).locator('.roleopt').all_inner_texts()]
    ok_btn = lambda pg: dlg(pg).locator('button[type=submit]')
    # a box opens under the finger: for half a second a press where the last one was does nothing (skipDoubleTap), so each waits 600
    def choose(pg, words, q=None):
        if q is not None: dlg(pg).locator('input[type=text]').fill(q)
        dlg(pg).locator('.roleopt', has_text=words).first.click()
    def ends(pg, W, what): check(W, pg.evaluate('document.documentElement.scrollWidth <= innerWidth'), what + ': wider than the screen')

    for W in widths:
        # ---- 1. the page as it stands
        ctx, pg = open_page(W); t = T['en']; got = page_of(pg); shot(pg, W, 'roles-page'); ends(pg, W, 'the page')
        check(W, got == {'main role': ['Biz builder | Change', t['myroles.main_hint']], 'other roles': ['Music supervisor | Make main', 'Add a role', t['myroles.others_hint']],
                         'at each business': ['Box Brats | Biz builder | Change', 'Northside Records | Not said yet | Add', t['myroles.at_hint']]}, 'the page', got)
        check(W, pg.locator('h1').inner_text() == 'What you do' and t['myroles.lead'] in main(pg), 'its heading and words', main(pg)[:200])
        sizes = pg.evaluate("[...document.querySelectorAll('.rolepage button')].map(b => Math.round(b.getBoundingClientRect().height))"); check(W, min(sizes) >= 44, 'the buttons are tall enough to press', sizes)
        check(W, pg.locator('#role-off-o1').get_attribute('aria-label') == 'Remove Music supervisor' and not writes(pg, 'profiles') and not calls(pg), 'opening it sends nothing')
        logo = pg.evaluate("(() => { const s = getComputedStyle(document.querySelector('.rolebiz .logo')); return [s.backgroundColor, s.fontSize, s.width]; })()"); check(W, logo == ['rgb(243, 243, 243)', '11px', '36px'], 'a business with no logo', logo)
        # ---- 2. the box
        pg.locator('#role-main').click(); wait(pg, 600); shot(pg, W, 'rolepick-open', False)
        check(W, dlg(pg).locator('h2').inner_text() == 'What do you mostly do?' and len(opts(pg)) == 6 and opts(pg)[0] == 'A&R' and '31 on the list. Start typing to find yours.' in dlg(pg).inner_text(), 'the box: six and the count', dlg(pg).inner_text())
        check(W, ok_btn(pg).get_attribute('aria-disabled') == 'true' and dlg(pg).locator('input:checked').count() == 0, 'nothing is picked to start with')
        ok_btn(pg).click(force=True); wait(pg); check(W, dlg(pg).count() == 1 and not calls(pg), 'Save with no pick does nothing')
        dlg(pg).locator('input[type=text]').fill('prod'); wait(pg, 100); shot(pg, W, 'rolepick-match', False)
        check(W, opts(pg) == ['Music producer', 'Video producer', 'Use “prod”'] and t['myroles.not_listed'] in dlg(pg).inner_text(), 'what is typed, last', opts(pg))
        choose(pg, 'Video producer'); check(W, ok_btn(pg).get_attribute('aria-disabled') == 'false', 'a pick turns Save on')
        dlg(pg).locator('input[type=text]').fill('photographer'); check(W, opts(pg) == ['Photographer'] and ok_btn(pg).get_attribute('aria-disabled') == 'true', 'the list’s own words: only that one, and typing drops the pick', opts(pg))
        dlg(pg).locator('input[type=text]').fill('fotografia'); check(W, opts(pg)[0] == 'Photographer', 'found by its Spanish name, without the accent', opts(pg))
        dlg(pg).locator('input[type=text]').fill('ラジオdj'); check(W, opts(pg) == ['Radio DJ'], 'found by its Japanese name', opts(pg))
        choose(pg, 'Use', '  Tour   manager '); shot(pg, W, 'rolepick-own', False)
        dlg(pg).get_by_text('Cancel', exact=True).click(); wait(pg)
        check(W, not calls(pg) and dlg(pg).count() == 0 and pg.evaluate('document.activeElement.id') == 'role-main', 'Cancel drops it, back to the button')
        # ---- 3. each press, and what shows after
        pg.locator('#role-main').click(); wait(pg, 600); choose(pg, 'Music producer', 'prod'); ok_btn(pg).click(); wait(pg)
        check(W, calls(pg) == [['role_main_set', {'p_role': 'ir12'}]] and 'Music producer' in page_of(pg)['main role'][0] and 'Saved' in pg.locator('body').inner_text() and dlg(pg).count() == 0, 'a new main role', [calls(pg), page_of(pg)])
        check(W, pg.evaluate('document.activeElement.id') == 'role-main', 'focus is back on the button', pg.evaluate('document.activeElement.id'))
        pg.locator('#role-more').click(); wait(pg, 600)
        check(W, dlg(pg).locator('h2').inner_text() == 'What else do you do?', 'the box for one more')
        dlg(pg).locator('input[type=text]').fill('music'); check(W, 'Music producer' not in opts(pg) and 'Music supervisor' not in opts(pg) and 'Music artist' in opts(pg), 'not the ones they have', opts(pg))
        dlg(pg).locator('input[type=text]').fill('music supervisor'); check(W, opts(pg) == [] and t['myroles.have_it'] in dlg(pg).inner_text(), 'one they have, typed', dlg(pg).inner_text())
        choose(pg, 'Use', 'Tour manager'); ok_btn(pg).click(); wait(pg)
        check(W, calls(pg)[-1] == ['role_other_add', {'p_words': 'Tour manager'}] and page_of(pg)['other roles'][:2] == ['Music supervisor | Make main', 'Tour manager | Make main'], 'one more, typed', page_of(pg))
        pg.locator('#role-up-o1').click(); wait(pg); shot(pg, W, 'roles-made-main')
        check(W, calls(pg)[-1] == ['role_other_to_main', {'p_id': 'o1'}] and 'Music supervisor' in page_of(pg)['main role'][0] and page_of(pg)['other roles'][0].startswith('Music producer'), 'Make main: the two change places', page_of(pg))
        check(W, pg.locator('#role-note').inner_text() == 'Music supervisor is your main role now.' and pg.evaluate('document.activeElement.id') == 'role-note', 'and it says so', main(pg)[:300])
        off = pg.locator('.rolerow', has_text='Tour manager').locator('.iconbtn'); off.click(); wait(pg)
        check(W, calls(pg)[-1][0] == 'role_other_remove' and 'Tour manager' not in main(pg) and pg.locator('dialog').count() == 0 and pg.locator('#role-note').count() == 0 and pg.evaluate('document.activeElement.id') == 'role-more', 'one off, at once', main(pg))
        pg.locator('#role-at-b2').click(); wait(pg, 600); check(W, dlg(pg).locator('h2').inner_text() == 'What do you do at Northside Records?', 'the box for a business'); shot(pg, W, 'rolepick-business', False)
        choose(pg, 'A&R'); ok_btn(pg).click(); wait(pg)
        check(W, calls(pg)[-1] == ['role_business_set', {'p_business': 'b2', 'p_role': 'ir1'}] and page_of(pg)['at each business'][1] == 'Northside Records | A&R | Change', 'the role at a business', page_of(pg))
        n = len(pg.evaluate('window.__fromCalls'))
        pg.locator('.backlink').click(); wait(pg, 500); shot(pg, W, 'profile-others')
        check(W, pg.locator('.mypage-role').inner_text() == 'Music supervisor · Box Brats' and pg.locator('.mypage-others').inner_text() == 'Also Music producer · Change roles', 'the profile has them without a reload', main(pg)[:300])
        check(W, not writes(pg, 'profiles') and not writes(pg, 'work_emails'), 'no role is saved as bare words', writes(pg, 'profiles'))
        pg.locator('#roles-change').click(); wait(pg, 500); check(W, pg.evaluate('location.hash') == '#/profile/roles', 'the link opens the page')
        ctx.close()

        # ---- 4. who sees which section
        ctx, pg = open_page(W, me={'roles': None}, others=(), team=[], work=[]); got = page_of(pg); shot(pg, W, 'roles-none')
        check(W, got == {'main role': ['Not said yet | Add', t['myroles.main_hint']]}, 'nothing said, at no business', got)
        pg.locator('#role-main').click(); wait(pg, 600); choose(pg, 'Developer'); ok_btn(pg).click(); wait(pg)
        check(W, list(page_of(pg)) == ['main role', 'other roles'], 'with a main one, others can be added', page_of(pg)); ctx.close()
        ctx, pg = open_page(W, work=WORK + [KOZE]); got = page_of(pg)['at each business']; shot(pg, W, 'roles-work-email')
        check(W, got == ['Box Brats | Biz builder | Change', 'Northside Records | Not said yet | Add', t['myroles.at_hint'], 'Koze Music | Booker | Change', t['myroles.at_card_hint']], 'a business with only a work email', got); ctx.close()
        ctx, pg = open_page(W, '#/profile', others=()); check(W, pg.locator('.mypage-others').inner_text() == '' and pg.locator('#roles-change').count() == 0 and pg.locator('.mypage-others').bounding_box() is None, 'no other roles: no line'); ctx.close()
        ctx, pg = open_page(W, '#/profile', others=(SUPER, TOUR)); check(W, 'Also Music supervisor and Tour manager' in main(pg), 'two others, as they’re written', pg.locator('.mypage-others').inner_text()); ctx.close()

        # ---- 5. what can't be read or saved
        ctx, pg = open_page(W, first="window.__rpcFailIf = n => n === 'my_roles' && !window.__ok;"); wait(pg, 500); shot(pg, W, 'roles-failed')
        check(W, pg.locator('main [role=alert]').inner_text().split('\n\n')[0].split('\n')[0] == 'Couldn’t load this' and 'It’s probably your connection. Nothing’s been lost.' in main(pg) and pg.locator('h1').inner_text() == 'What you do' and pg.locator('.rolerow').count() == 0 and pg.locator('.backlink').count() == 1, 'a page that can’t load says so', main(pg))
        pg.evaluate('window.__ok = true'); pg.locator('main [role=alert] button').click(); wait(pg, 500); check(W, pg.locator('.rolerow').count() == 4, 'Try again', main(pg))
        pg.evaluate("window.__rpcFailIf = n => /^role_/.test(n)"); pg.locator('#role-off-o1').click(); wait(pg, 700); shot(pg, W, 'roles-not-saved')
        check(W, 'Music supervisor' in main(pg) and pg.locator('.rolerow:has(#role-off-o1) + .notsaved').inner_text() == t['settings.not_saved'], 'one that didn’t come off is there, and says so', main(pg))
        pg.locator('#role-main').click(); wait(pg, 600); choose(pg, 'A&R'); ok_btn(pg).click(); wait(pg, 700); shot(pg, W, 'rolepick-not-saved', False)
        check(W, dlg(pg).locator('[role=alert]').inner_text() == t['settings.not_saved'] and dlg(pg).locator('input:checked').count() == 1, 'the box stays, with the pick', dlg(pg).inner_text())
        pg.evaluate("window.__rpcFailIf = null"); ok_btn(pg).click(); wait(pg); check(W, 'A&R' in page_of(pg)['main role'][0], 'and Save again works', page_of(pg)); ctx.close()
        ctx, pg = open_page(W, '#/profile', first="window.__rpcFailIf = n => n === 'my_roles' && !window.__ok;"); wait(pg, 500)
        check(W, pg.locator('.mypage-others').inner_text() == 'Couldn’t load your other roles. Try again', 'the profile’s line says it couldn’t load', main(pg)[:300]); shot(pg, W, 'profile-others-failed')
        pg.evaluate('window.__ok = true'); pg.locator('.mypage-others button').click(); wait(pg, 500); check(W, 'Also Music supervisor' in main(pg), 'and Try again there'); ctx.close()

        # ---- 6. "You": the drawn row, and Save sends no role
        ctx, pg = open_page(W, '#/profile/name'); shot(pg, W, 'name-role'); ends(pg, W, 'You')
        row = pg.locator('.namerole').inner_text().split('\n'); row = [x.strip() for x in row if x.strip()]
        check(W, [row[0].lower()] + row[1:] == ['what you do', 'Biz builder', 'Change', t['myroles.name_hint']] and pg.locator('input[name=roles]').count() == 0, 'the row on You', row)
        pg.evaluate("window.__MOCK.tables.profiles[0].roles = 'Changed elsewhere'"); pg.locator('input[name=city]').fill('Osaka'); pg.locator('.editp button[type=submit]').click(); wait(pg, 500)
        check(W, writes(pg, 'profiles') == [{'city': 'Osaka', 'city_id': 'city-Osaka'}] and stored(pg, 'profiles')[0]['roles'] == 'Changed elsewhere', 'its Save leaves the role alone', writes(pg, 'profiles'))
        pg.goto(BASE + '/app/#/profile/name'); wait(pg, 600); pg.locator('#name-role-go').click(); wait(pg, 500); check(W, pg.evaluate('location.hash') == '#/profile/roles', 'its button opens the page'); ctx.close()

        # ---- 7. a work email's role
        def form(pg, key): pg.locator(f'#work-{key}-edit').click(); wait(pg, 400)
        role = lambda pg: pg.locator('.editp input[name=role]'); biz = lambda pg: pg.locator('.editp input[name=business]'); under = lambda pg: pg.locator('.roleline').inner_text()
        def save(pg): pg.locator('.editp button[type=submit]').click(); wait(pg, 500)
        ctx, pg = open_page(W, '#/profile/work', work=WORK + [KOZE, LOOSE], team=[TEAM[0], {**TEAM[1], 'title': 'A&R', 'role_id': 'ir1', 'title_own': True}]); form(pg, 'w1'); shot(pg, W, 'work-role')
        check(W, role(pg).input_value() == 'Biz builder' and under(pg) == t['work.role_everywhere'].replace('{business}', 'Box Brats'), 'the line where they’re on the team', under(pg))
        role(pg).fill('superv'); wait(pg, 100); shot(pg, W, 'work-role-list'); ends(pg, W, 'the role list')
        check(W, pg.locator('.bizopt').all_inner_texts()[0].strip() == 'Music supervisor' and 'Use “superv”' in pg.locator('.bizopt').last.inner_text(), 'it picks the same way', pg.locator('.bizopt').all_inner_texts())
        pg.locator('.bizopt').first.click(); save(pg)
        check(W, calls(pg) == [['role_business_set', {'p_business': 'b1', 'p_role': 'ir13'}]] and not writes(pg, 'work_emails'), 'a pick goes as a pick', [calls(pg), writes(pg, 'work_emails')])
        check(W, 'Box Brats · Music supervisor' in main(pg) and stored(pg, 'business_members')[0]['role_id'] == 'ir13', 'and shows', main(pg))
        form(pg, 'w2'); check(W, under(pg) == t['work.role_card'], 'the line with only a work email', under(pg))
        biz(pg).fill('Northside'); wait(pg, 100); check(W, under(pg) == t['work.role_card'], 'a name with no page: the line for a card', under(pg)); pg.locator('.bizopt').first.click(); wait(pg, 100)
        check(W, role(pg).input_value() == 'A&R' and 'Northside Records' in under(pg), 'another page: the role they have there', [role(pg).input_value(), under(pg)])
        save(pg); check(W, writes(pg, 'work_emails') == [{'business_id': 'b2', 'business_typed': 'Northside Records'}] and calls(pg)[1:] == [['role_business_set', {'p_business': 'b2', 'p_role': 'ir1'}]] and stored(pg, 'work_emails')[1]['role_id'] == 'ir1' and 'Northside Records · A&R' in main(pg), 'moved, and it took that role', [writes(pg, 'work_emails'), main(pg)])
        form(pg, 'w3'); shot(pg, W, 'work-role-typed'); check(W, under(pg) == t['work.role_card'], 'the line for a typed business', under(pg))
        biz(pg).fill(''); wait(pg, 100); check(W, under(pg) == '', 'no business, no line', under(pg)); biz(pg).fill('Tiny Label')
        role(pg).fill('booking AGENT'); save(pg)
        check(W, writes(pg, 'work_emails')[-1] == {'title': 'Booking agent'} and len(calls(pg)) == 2, 'with no page: the list’s own words, on the row', writes(pg, 'work_emails')); 
        form(pg, 'w3'); biz(pg).fill('Koze'); wait(pg, 100); pg.locator('.bizopt').first.click(); role(pg).fill('Fixer'); save(pg)
        check(W, calls(pg)[2:] == [['role_business_set', {'p_business': 'b3', 'p_words': 'Fixer'}]] and writes(pg, 'work_emails')[-1] == {'business_id': 'b3', 'business_typed': 'Koze Music'} and stored(pg, 'work_emails')[2]['title'] == 'Fixer', 'a page and typed words together', [calls(pg), writes(pg, 'work_emails')[-1]])
        # the database gives up one of two saves at the same rows: sent once more
        before = len(calls(pg)); form(pg, 'w1')
        pg.evaluate("window.__n = 0; window.__rpcError = { get role_business_set() { return window.__n++ < 2 ? { code: '40P01', message: 'deadlock detected' } : undefined; } }")
        role(pg).fill('Fixer'); save(pg); check(W, len(calls(pg)) - before == 2 and stored(pg, 'work_emails')[0]['title'] == 'Fixer' and pg.locator('.editp').count() == 0, 'two at once: tried again', calls(pg)[before:])
        pg.evaluate("window.__rpcError = { role_business_set: { code: '42501', message: 'not at that business' } }"); before = len(calls(pg)); form(pg, 'w1'); role(pg).fill('Other'); save(pg)
        check(W, len(calls(pg)) - before == 1 and t['common.error'] in pg.locator('.editp').inner_text(), 'any other answer isn’t sent again', calls(pg)[before:]); ctx.close()
        # linking a page where they have a role keeps it, whether they set it or it came with an invite, unless another is typed with it
        live = lambda pg, biz: [(x.get('title'), x.get('role_id')) for t in ('work_emails', 'business_members') for x in stored(pg, t) if x['business_id'] == biz]
        north = lambda name, rid, own: [TEAM[0], {**TEAM[1], 'title': name, 'role_id': rid, **({} if own is None else {'title_own': own})}]
        def link(pg, how):
            if how == 'yes': pg.locator('.workask button').first.click(); wait(pg, 600); return
            form(pg, 'w3'); biz(pg).fill('Northside'); wait(pg, 100); pg.locator('.bizopt').first.click(); wait(pg, 100)
            if how != 'box': role(pg).fill(how)
            save(pg)
        for own in (None, False, True):
            for how in ('box', 'yes'):
                for name, rid in (('Director', None), ('Music supervisor', 'ir13')):
                    ctx, pg = open_page(W, '#/profile/work', team=north(name, rid, own), work=WORK + [{**LOOSE, 'business_typed': 'Northside Records'}]); link(pg, how)
                    check(W, live(pg, 'b2') == [(name, rid)] * 2 and f'Northside Records · {name}' in main(pg), f'linked ({how}, title_own {own}): the role there', [live(pg, 'b2'), main(pg)]); ctx.close()
            ctx, pg = open_page(W, '#/profile/work', team=north('Director', None, own), work=WORK + [{**LOOSE, 'business_typed': 'Northside Records'}]); link(pg, 'Booker')
            check(W, live(pg, 'b2') == [('Booker', None)] * 2, f'linked with another typed (title_own {own})', live(pg, 'b2')); ctx.close()
        for how in ('box', 'yes'):
            ctx, pg = open_page(W, '#/profile/work', work=WORK + [{**LOOSE, 'business_typed': 'Northside Records'}]); link(pg, how)
            check(W, live(pg, 'b2') == [('Booker', None)] * 2, f'linked ({how}), no role there: the email’s own goes with it', live(pg, 'b2')); ctx.close()
            # changed elsewhere since the page was opened; and the roles can't be read: nothing is saved
            ctx, pg = open_page(W, '#/profile/work', team=north('Director', None, False), work=WORK + [{**LOOSE, 'business_typed': 'Northside Records'}])
            if how == 'box': form(pg, 'w3'); biz(pg).fill('Northside'); wait(pg, 100); pg.locator('.bizopt').first.click(); wait(pg, 100)
            press = (lambda: save(pg)) if how == 'box' else (lambda: link(pg, 'yes'))
            pg.evaluate("window.__MOCK.tables.business_members[1].title = 'Head of A&R'; window.__rpcFailIf = n => n === 'my_roles'"); press(); wait(pg, 500)
            check(W, not writes(pg, 'work_emails') and pg.locator('.notsaved:visible').count() == 1, f'linked ({how}), roles not read: nothing is saved', writes(pg, 'work_emails'))
            pg.evaluate("window.__rpcFailIf = null")
            if pg.locator('.editp button[type=submit]' if how == 'box' else '.workask').count(): press(); wait(pg, 300)
            check(W, live(pg, 'b2') == [('Head of A&R', None)] * 2, f'linked ({how}): a role changed elsewhere stays', live(pg, 'b2')); ctx.close()

            # a list pick there: set as it is, then the link. The first fails: nothing is saved. Any after it fail: it's a pick all the same
            PICK = ('Music supervisor', 'ir13')
            for after in (0, 1):
                ctx, pg = open_page(W, '#/profile/work', team=north(*PICK, False), work=WORK + [{**LOOSE, 'business_typed': 'Northside Records'}])
                pg.evaluate("n => { window.__rpcFailIf = f => f === 'role_business_set' && n-- <= 0; }", after); link(pg, how); wait(pg, 400)
                check(W, live(pg, 'b2') == [PICK] * (1 + after) and pg.locator('.notsaved:visible').count() == 1 - after and len(writes(pg, 'work_emails')) == after, f'linked ({how}), {after} role saves work', [live(pg, 'b2'), writes(pg, 'work_emails')]); ctx.close()

        # a new address changes no role before it's confirmed. Where they have one, Add shows it and can't change it
        LINK = BASE + '/app/#/work-email/11111111-1111-4111-8111-111111111111'; at_biz = lambda pg, q: (biz(pg).fill(q), wait(pg, 100), pg.locator('.bizopt').first.click(), wait(pg, 100))
        combo = lambda pg: [role(pg).get_attribute(k) for k in ('role', 'aria-expanded')]
        def adding(q='Box', typed=None, fails=False, **k):
            ctx, pg = open_page(W, '#/profile/work', **k); pg.locator('#work-add-btn').click(); wait(pg, 400); before = live(pg, 'b1') + live(pg, 'b2')
            pg.locator('.editp input[name=work_email]').fill('tim@box.nz'); at_biz(pg, q)
            if typed: role(pg).fill(typed)
            if fails: pg.evaluate("window.__rpcFailIf = n => n === 'work_email_add'")
            save(pg); wait(pg, 300); check(W, not calls(pg) and not writes(pg, 'work_emails') and live(pg, 'b1') + live(pg, 'b2') == before, 'adding an address changed a role', [calls(pg), live(pg, 'b1')])
            return ctx, pg
        def set_there(pg, words):   # on the roles page
            pg.goto(BASE + '/app/#/profile/roles'); wait(pg, 600); pg.locator('#role-at-b1').click(); wait(pg, 600); choose(pg, 'Use', words); ok_btn(pg).click(); wait(pg)
        ctx, pg = open_page(W, '#/profile/work'); pg.locator('#work-add-btn').click(); wait(pg, 400); pg.locator('.editp input[name=work_email]').fill('tim@box.nz'); role(pg).fill('Fixer')
        at_biz(pg, 'Box'); check(W, role(pg).input_value() == 'Biz builder' and not role(pg).is_editable() and combo(pg) == [None, None] and role(pg).get_attribute('readonly') is not None and role(pg).is_enabled(), 'Add at a page with a role: shown, and can’t be changed', [role(pg).input_value(), combo(pg)])
        role(pg).focus(); pg.keyboard.type('superv'); wait(pg, 100); check(W, role(pg).input_value() == 'Biz builder' and not pg.locator('.bizopt').count(), 'typing there does nothing', role(pg).input_value()); shot(pg, W, 'work-add-role-there'); ends(pg, W, 'Add at a page with a role')
        at_biz(pg, 'Northside'); check(W, role(pg).input_value() == 'Fixer' and role(pg).is_editable() and combo(pg) == ['combobox', 'false'], 'another business opens it, with what they had typed', [role(pg).input_value(), combo(pg)])
        role(pg).fill('superv'); wait(pg, 100); pg.locator('.bizopt').first.click(); at_biz(pg, 'Box'); biz(pg).fill('Tiny'); wait(pg, 100); check(W, role(pg).input_value() == 'Music supervisor' and role(pg).is_editable(), 'a pick comes back too', role(pg).input_value())
        save(pg); check(W, [(r['title'], r['business_id']) for r in stored(pg, 'work_email_requests')] == [('Music supervisor', None)], 'and goes with the address', stored(pg, 'work_email_requests')); ctx.close()
        ctx, pg = adding(fails=True); check(W, not stored(pg, 'work_email_requests') and pg.locator('.editp .notsaved').is_visible(), 'a failed add'); ctx.close()
        ctx, pg = adding(); check(W, stored(pg, 'work_email_requests')[0]['title'] == 'Biz builder' and main(pg).count('Box Brats · Biz builder') == 2, 'the request has the words shown', main(pg))
        pg.locator('.workwait button', has_text='Undo').click(); wait(pg, 500); check(W, live(pg, 'b1') == [('Biz builder', None)] * 2 and not calls(pg), 'Undo', live(pg, 'b1')); ctx.close()
        # changed on the roles page before the link is pressed: the changed one stays, and the confirm page sets nothing
        ctx, pg = adding(); set_there(pg, 'Director'); n = len(calls(pg)); pg.goto(LINK); wait(pg, 900)
        check(W, live(pg, 'b1') == [('Director', None)] * 3 and len(calls(pg)) == n and 'Work email confirmed' in main(pg), 'confirmed: a role changed meanwhile stays', [live(pg, 'b1'), calls(pg)]); ctx.close()
        # none there when it was added, and one set since
        ctx, pg = adding(typed='Publicist', team=[{**TEAM[0], 'title': None}], work=[KOZE]); set_there(pg, 'Director'); n = len(calls(pg)); pg.goto(LINK); wait(pg, 900)
        check(W, live(pg, 'b1') == [('Director', None)] * 2 and len(calls(pg)) == n, 'confirmed: a role set since the address was added stays', [live(pg, 'b1'), calls(pg)]); ctx.close()
        for typed, rid in (('Publicist', 'ir16'), ('Fixer', None)):   # none there still: the one typed goes there, a list role as a pick
            ctx, pg = adding('Northside', typed); pg.goto(LINK); wait(pg, 900); check(W, live(pg, 'b2') == [(typed, rid)] * 2, f'confirmed, no role there: {typed}', live(pg, 'b2')); ctx.close()
        # an address that takes another's place: one changed since stays; with the old one gone by then, its role is kept
        for gone in (False, True):
            ctx, pg = open_page(W, '#/profile/work', work=WORK + [KOZE]); form(pg, 'w2'); pg.locator('.workmove button').click(); pg.locator('.editp input[name=work_email]').fill('tim@new.jp'); save(pg); wait(pg, 300)
            check(W, stored(pg, 'work_email_requests')[0]['title'] == 'Booker' and 'tim@new.jp\nKoze Music · Booker' in main(pg), 'a changed address', [stored(pg, 'work_email_requests'), main(pg)])
            pg.evaluate("gone => { const T = window.__MOCK.tables; if (gone) { T.work_emails.pop(); T.work_email_requests[0].replaces = null; } else T.work_emails[1].title = 'Director'; }", gone); pg.goto(LINK); wait(pg, 900)
            check(W, not calls(pg) and live(pg, 'b3') == [('Booker' if gone else 'Director', None)] and stored(pg, 'work_emails')[1]['email'] == 'tim@new.jp', f'a changed address, confirmed (the old one gone: {gone})', [calls(pg), live(pg, 'b3')]); ctx.close()

        # ---- 8. in their language
        for lang, sup, eng in (('ja', 'ミュージックスーパーバイザー', 'エンジニア'), ('es-419', 'Supervisión musical', 'ingenier')):
            t2 = T[lang]; ctx, pg = open_page(W, lang=lang, me={'roles': 'Music supervisor', 'role_id': 'ir13'}, others=(TOUR, {'id': 'o3', 'role_id': 'ir12', 'words': None})); shot(pg, W, f'roles-page-{lang}'); ends(pg, W, lang)
            check(W, sup in main(pg) and 'Tour manager' in main(pg) and 'Music supervisor' not in main(pg), f'{lang}: the list’s names, and a typed one as typed', main(pg))
            pg.locator('#role-main').click(); wait(pg, 600); shot(pg, W, f'rolepick-open-{lang}', False)
            fits = dlg(pg).locator('input[type=text]').evaluate("b => { const c = document.createElement('canvas').getContext('2d'), s = getComputedStyle(b); c.font = s.font; return [Math.ceil(c.measureText(b.placeholder).width), b.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight)]; }"); check(W, fits[0] <= fits[1], f'{lang}: the hint in the box is cut off', fits)
            dlg(pg).locator('input[type=text]').fill(eng); wait(pg, 300); shot(pg, W, f'rolepick-{lang}', False); check(W, len(opts(pg)) == 2, f'{lang}: found', opts(pg)); dlg(pg).locator('.roleopt').first.click(); ok_btn(pg).click(); wait(pg)
            check(W, calls(pg) == [['role_main_set', {'p_role': 'ir10'}]] and stored(pg, 'profiles')[0]['roles'] == 'Mix engineer', f'{lang}: the English name is kept', calls(pg))
            pg.goto(BASE + '/app/#/profile'); wait(pg, 600); shot(pg, W, f'profile-others-{lang}'); check(W, 'Mix engineer' not in main(pg) and 'Tour manager' in pg.locator('.mypage-others').inner_text(), f'{lang}: the profile', main(pg)[:300])
            ctx.close()
        ctx, pg = open_page(W, '#/card', lang='ja', work=[{**WORK[0], 'title': 'A&R', 'role_id': 'ir1'}, {**LOOSE, 'title': 'Web designer'}]); pg.goto(BASE + '/app/#/profile/work'); wait(pg, 700)
        check(W, 'Tiny Label · ウェブデザイナー' in main(pg), 'ja: a work email with no page', main(pg)); ctx.close()

        # ---- 9. another member signs in while a save is on its way
        ctx, pg = open_page(W); pg.evaluate("window.__hold = { role_other_to_main: true }"); pg.locator('#role-up-o1').click(); wait(pg, 100)
        pg.evaluate("window.__MOCK.session = { user: { id: 'u2', email: 'sam@example.com' } }; window.__MOCK.otherRoles = []; window.__authCb('SIGNED_OUT', null); window.__authCb('SIGNED_IN', window.__MOCK.session)"); wait(pg, 700)
        pg.evaluate("window.__release('role_other_to_main')"); wait(pg, 500)
        check(W, 'Music supervisor' not in pg.locator('body').inner_text() and pg.locator('#role-note').count() == 0, 'the first one’s answer isn’t used', main(pg)[:300])
        pg.goto(BASE + '/app/#/profile'); wait(pg, 600); check(W, 'Drummer' in main(pg) and 'Biz builder' not in main(pg), 'the second one’s own role', main(pg)[:300]); ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
