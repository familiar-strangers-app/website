# Your own profile and editing it in place (new-look 04 chunk A).
#  - closed: each way with its card mark (the per-way switch, else the older one), the birthday and who sees it, being found,
#    the foot link; one box, in two columns on a computer
#  - one section open at a time, the other buttons off; Cancel drops, leaving asks, focus goes back to the button
#  - LinkedIn and its switch: whichever save fails, the card shows no more than was asked; another device's change stays
#  - ways: what is sent, one switch per way and per work email, the empty boxes, the errors, a failure at either table, and
#    another tab's save kept
#  - birthday: all three boxes or none, a date that can't be, the question under 18, the lock
#  - the page "You": read again on opening, only what changed is sent, its errors, the photo's words
#  - each section is saved in turn and everything else is read back as it was
#  - the old address opens the profile; Settings opens at Privacy
# Usage: python3 tools/profilepage_check.py [390|1280]      (FS_SHOTS=<folder> also takes pictures)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import copy, datetime, json, os, sys
stub = open('tools/stub-supabase.js').read()
EN = json.load(open('docs/app/i18n/en.json'))
SHOTS = os.environ.get('FS_SHOTS')
ME = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'aka': 'Tim from DISCO', 'city': 'Auckland', 'roles': 'Biz builder', 'company': 'Box Brats',
      'locale': 'en', 'linkedin': 'https://linkedin.com/in/timbern', 'find_level': 'exact', 'find_by_email': True, 'searchable': False, 'auto_accept': True, 'card_photo': True, 'pass_on': True}
PRIV = {'id': 'u1', 'channels': {'instagram': 'icecreambuzzz', 'signal': 'timbern.83', 'whatsapp': 'timdbern'}, 'birth_day': 3, 'birth_month': 5, 'birthday_shown': True, 'business_lists': False,
        'card_shows': {'email': True, 'work_email': True, 'channels': True, 'whatsapp': False, 'later': 'kept'}}
WORK = [{'id': 'w1', 'profile_id': 'u1', 'email': 'tim@boxbrats.co.nz', 'title': 'Biz builder', 'business_id': 'b1', 'business_typed': 'Box Brats', 'position': 0}]
STORY = {'id': 'u1', 'good_at': 'Finding the song', 'how_got_good': None, 'good_at_show': True, 'how_got_good_show': False}
BIZ = [{'id': 'b1', 'name': 'Box Brats', 'handle': 'boxbrats', 'kind': 'company', 'status': 'active'}]
errs = []
def check(W, ok, what, info=''):
    if not ok: errs.append(f'{W}: {what}' + (f' :: {str(info)[:500]}' if info != '' else ''))
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_page(W, path='#/profile', priv=PRIV, work=WORK, waiting=(), me=None, first='', height=844):
        ctx = b.new_context(viewport={'width': W, 'height': height})
        mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
                'tables': {'profiles': [{**copy.deepcopy(ME), **(me or {})}], 'profile_private': [copy.deepcopy(priv)] if priv else [], 'work_emails': copy.deepcopy(work),
                           'work_email_requests': copy.deepcopy(list(waiting)), 'businesses': BIZ, 'business_members': [], 'profile_story': [STORY]},
                'rpc': {'am_i_admin': False, 'am_i_approved': True}}
        ctx.add_init_script('window.__MOCK = window.__MOCK || ' + json.dumps(mock) + '; window.__dbTiming = { tries: 3, limitMs: 20000, pauseMs: 60 };' + first)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        pg.asked = []
        pg.on('dialog', lambda d: (pg.asked.append(d.message), d.dismiss()))
        pg.goto(BASE + '/app/' + path); pg.wait_for_timeout(700)
        return ctx, pg
    def shot(pg, W, name):
        if SHOTS: pg.screenshot(path=f'{SHOTS}/{name}-{W}.png', full_page=True)
    wait = lambda pg, ms=300: pg.wait_for_timeout(ms)
    def edit(pg, which): pg.locator(f'#{which}-edit').click(); wait(pg)
    def save(pg): pg.locator('.editp button[type=submit]').click(); wait(pg)
    def sent(pg, table, op=None): return [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and op in (None, w['op'])]
    def stored(pg, table): return pg.evaluate("t => window.__MOCK.tables[t]", table)
    def lines(pg): return [[x.strip() for x in l.inner_text().split('\n') if x.strip()] for l in pg.locator('#ways .wayline').all()]
    alert = lambda pg: [x.strip() for x in pg.locator('main [role=alert]:visible').all_inner_texts() if x.strip()]

    def panel(pg, what):   # on a computer the open section is as wide as its column, padded 16 and 20
        if pg.viewport_size['width'] < 900: return
        o = pg.evaluate("() => { const e = document.querySelector('.editp, .storybox'), p = e.getBoundingClientRect(), s = e.closest('section:not(.mypage), .story').getBoundingClientRect(), c = getComputedStyle(e); return [Math.round(p.left - s.left), Math.round(s.right - p.right), c.paddingTop, c.paddingLeft]; }")
        check(1280, o == [0, 0, '16px', '20px'], what + ': the open panel', o)
    red = lambda pg: pg.evaluate("() => [...document.querySelectorAll('.birth3 input, .birth3 select')].filter(b => b.getAttribute('aria-invalid') === 'true' && getComputedStyle(b).borderBottomColor === 'rgb(185, 28, 28)').map(b => b.name.replace('birth_', ''))")

    # the drawn sizes and gaps: the headings, the row of buttons in an open section, the waiting tag, and the photo on "You"
    WAITING = {'id': 'r9', 'profile_id': 'u1', 'email': 'tim@kozemusic.com', 'title': 'Booker', 'business_id': None, 'business_typed': 'Koze Music', 'position': 2, 'replaces': None, 'confirmed_at': None, 'withdrawn_at': None}
    HEADS = """() => [...document.querySelectorAll('.mypage .sechead, .mypage .story > h2')].map(e => { const c = getComputedStyle(e); return [e.matches('h2') ? 'story' : '', Math.round(e.getBoundingClientRect().height), c.marginTop, c.marginBottom, c.paddingBottom]; })"""
    ROW = """() => { const r = [...document.querySelectorAll('.editp .btns, .storybox .btns')].find(x => x.querySelector('button[type=submit]')), a = r.previousElementSibling;
      const b = [...r.querySelectorAll('.btn')].map(x => { const c = getComputedStyle(x); return [c.fontSize, c.paddingTop, c.paddingLeft]; }); return [getComputedStyle(r).marginTop, b]; }"""
    TAG = """s => [...document.querySelectorAll(s)].map(e => { const c = getComputedStyle(e); return [c.fontSize, c.textDecorationLine, Math.round(e.getBoundingClientRect().height), c.paddingLeft, c.color, e.scrollWidth <= e.clientWidth + 1, e.getBoundingClientRect().right <= document.documentElement.clientWidth]; })"""
    for W in widths:
        wide = W >= 900; BTN = ['14px', '10px', '16px'] if wide else ['13px', '9px', '14px']
        row = lambda pg, gap, what: (lambda got: check(W, got == [gap, [BTN, BTN]], f'{what}: the row of buttons', got))(pg.evaluate(ROW))
        for lang in ('en', 'es-419', 'ja'):
            ctx, pg = open_page(W, waiting=[WAITING], me={'locale': lang}, first=f"localStorage.setItem('fs_lang', '{lang}');")
            T = json.load(open(f'docs/app/i18n/{lang}.json')); body = lambda: pg.locator('main').inner_text()
            check(W, T['profile.way_work_email'].lower() in body().lower(), f'{lang}: the page is in it', body()[:200])
            if lang == 'en':
                got = pg.evaluate(HEADS); story = [x[1:] for x in got if x[0]]; rest = [x[1:] for x in got if not x[0]]
                check(W, len(story) == 1 and story[0][1:] == (['30px', '8px', '7px'] if wide else ['24px', '10px', '6px']) and (not wide or story[0][0] in [x[0] for x in rest]), 'the story heading, as the others', got)
            tag = pg.evaluate(TAG, '#ways .waittag'); check(W, len(tag) == 1 and tag[0][:2] == ['11px', 'none'] and tag[0][2] <= 22 and tag[0][3:] == ['9px', 'rgb(17, 17, 17)', True, True], f'{lang}: the waiting tag', tag)
            # a heading beside a button is never broken inside a word: with no room for both, the button goes under it
            SPLIT = """() => [...document.querySelectorAll('.mypage .sechead h2')].filter(e => e.getClientRects().length).flatMap(e => { const n = e.firstChild, s = n.textContent, bad = [];
              for (const m of s.matchAll(/\\S+/g)) { const r = document.createRange(); r.setStart(n, m.index); r.setEnd(n, m.index + m[0].length); if (new Set([...r.getClientRects()].map(x => Math.round(x.top))).size > 1) bad.push(m[0]); } return bad; })"""
            if lang != 'ja':
                check(W, pg.evaluate(SPLIT) == [], f'{lang}: a heading broken inside a word', pg.evaluate(SPLIT))
                real = pg.evaluate("document.querySelector('#birthday-h').textContent"); pg.evaluate("document.querySelector('#birthday-h').textContent = 'Donaudampfschifffahrtsgesellschaft'"); under = pg.evaluate("() => { const h = document.querySelector('#birthday-h').getBoundingClientRect(), b = document.querySelector('#birthday-edit').getBoundingClientRect(); return b.top >= h.bottom - 1; }")
                if wide: check(W, under and pg.evaluate(SPLIT) == [], f'{lang}: a heading with no room: the button is not under it', [under, pg.evaluate(SPLIT)])
                pg.evaluate("w => { document.querySelector('#birthday-h').textContent = w; }", real)
            shot(pg, W, f'waiting-{lang}'); edit(pg, 'ways')
            t2 = pg.evaluate(TAG, '.editp .waittag'); check(W, t2 == tag, f'{lang}: the waiting tag in open ways', t2)
            shot(pg, W, f'ways-{lang}'); row(pg, '18px' if wide else '28px', f'{lang}: ways')
            pg.locator('.editp .btns .btn').first.click(); wait(pg); edit(pg, 'birthday'); row(pg, '18px' if wide else '28px', f'{lang}: birthday')
            if lang == 'ja': check(W, '確認してください。年は' in pg.locator('.editp').inner_text(), 'ja: a space between two sentences', pg.locator('.editp').inner_text())
            pg.locator('.editp .btns .btn').first.click(); wait(pg); pg.locator('.storyopen').click(); wait(pg); row(pg, '20px', f'{lang}: the story')
            shot(pg, W, f'story-{lang}')
            if lang == 'ja': check(W, 'ためのものです。つながっている' in pg.locator('.storybox').inner_text(), 'ja: a space in the story', pg.locator('.storybox').inner_text()[:200])
            pg.locator('.storybox .btns .btn').first.click(); wait(pg)
            pg.goto(BASE + '/app/#/profile/name'); wait(pg, 700); row(pg, '18px', f'{lang}: You')
            got = pg.evaluate("""() => { const b = s => document.querySelector('.namephoto ' + s).getBoundingClientRect(), p = b('.imgprev'), c = b('.imgfield .btns .btn'), hs = [...document.querySelectorAll('.namephoto .imgfield > .hint')].map(x => x.getBoundingClientRect());
              return [Math.round((c.top + hs.at(-1).bottom) / 2 - (p.top + p.bottom) / 2), Math.round(hs[0].top - c.bottom), Math.round(c.left - p.right), hs.length, Math.round(hs[1].top - hs[0].bottom)]; }""")
            check(W, abs(got[0]) <= 1 and got[1:] == [8, 18 if wide else 12, 2, 4], f'{lang}: the words beside the photo', got); shot(pg, W, f'You-{lang}')
            ctx.close()
            ctx, pg = open_page(W, path='#/profile/name', me={'locale': lang, 'avatar_path': 'u/u1/a.jpg'}, first=f"localStorage.setItem('fs_lang', '{lang}');")
            two = [[e.inner_text(), e.bounding_box()] for e in pg.locator('.namephoto .btns .btn:visible').all()]
            check(W, [x for x, _ in two] == [T['profile.photo_change'], T['common.remove']] and abs(two[0][1]['y'] - two[1][1]['y']) < 1 and two[1][1]['x'] >= two[0][1]['x'] + two[0][1]['width'] + 8, f'{lang}: Remove is beside Change photo', two)
            shot(pg, W, f'You-photo-{lang}'); ctx.close()
        T = json.load(open('docs/app/i18n/ja.json'))
        check(W, not [k for k, v in T.items() if '仕事のメール' in v or '個人のカード' in v], 'ja: one word for a work email, and one for the personal card')
    for W in widths:
        wide = W >= 900
        # closed
        ctx, pg = open_page(W)
        heads = [x.strip() for x in pg.locator('main h2').all_text_contents()]
        check(W, heads == ['Cities', 'Birthday', 'Being found', 'Ways to reach me', 'What’s your story?'], 'the headings', heads)
        on, off = 'On card', 'Not on card'
        want = [['Personal email', 'tim@example.com', on], ['Work email · Box Brats', 'tim@boxbrats.co.nz', on] if wide else ['Work email', 'tim@boxbrats.co.nz', 'Box Brats', on],
                ['Instagram', 'icecreambuzzz', on], ['Signal', 'timbern.83', on], ['WhatsApp', 'timdbern', off], ['LinkedIn', 'linkedin.com/in/timbern', on]]
        got = lines(pg); check(W, [[x.lower() for x in r] for r in got] == [[x.lower() for x in r] for r in want], 'the ways', got)
        text = pg.locator('main').inner_text()
        for s in ('Biz builder · Box Brats', 'aka Tim from DISCO', '3 May', 'only your connections see it', EN['profile.card_note'], EN['profile.find_email_own'], 'The same as in Settings. Change it in either place.', 'Who sees what: Settings › Privacy'):
            check(W, s in text, 'not on the page: ' + s)
        for s in ('A photo helps people recognise you at events.', 'Your QR and link open full screen.', 'On your card, for people you connect with.', 'Changes save as you go.'): check(W, s not in text, 'still on the page: ' + s)
        o = pg.evaluate("""() => { const y = s => document.querySelector(s).getBoundingClientRect(), v = ['#birthday', '#found', '#ways', '#story'].map(s => y(s)), l = y('.storyopen>span'), g = y('.storyopen');
          return { x: v.map(r => Math.round(r.left)), y: v.map(r => Math.round(r.top)), side: document.documentElement.scrollWidth <= innerWidth, align: getComputedStyle(document.querySelector('.storyopen>span')).textAlign }; }""")
        check(W, o['side'] and o['align'] == 'center', 'sideways scroll, or the story line not centred', o)
        check(W, (o['x'][0] < o['x'][1] == o['x'][2] and o['y'][2] < o['y'][1] < o['y'][3]) if wide else o['y'] == sorted(o['y']), 'the order on the page', o)
        if wide: check(W, pg.locator('.waybiz-wide a').first.evaluate("e => [getComputedStyle(e).textTransform, getComputedStyle(e).letterSpacing === getComputedStyle(e.closest('.label')).letterSpacing]") == ['uppercase', True], 'the business is not in capitals like its label')
        shot(pg, W, 'Profile')
        # one at a time; the others off; Cancel; leaving
        edit(pg, 'ways')
        check(W, pg.locator('#you-edit').is_disabled() and pg.locator('#birthday-edit').is_disabled() and pg.locator('.storyopen').is_disabled(), 'another section can be opened')
        check(W, pg.locator('.editp').count() == 1 and pg.locator('.edittag').inner_text() == 'Editing' and pg.evaluate("document.activeElement.classList.contains('editp')"), 'the open section')
        shot(pg, W, 'Profileedit-ways')
        panel(pg, 'ways')
        o = pg.evaluate("""() => { const r = e => e.getBoundingClientRect(), p = r(document.querySelector('.editp')), l = document.querySelector('.editp .stay .label'), lr = r(l), rows = [...document.querySelectorAll('.wayrow')].filter(e => r(e).height).map(r);
          return { say: getComputedStyle(l).textTransform, colW: r(document.querySelector('.wayswitch')).width, mid: Math.abs(lr.left + lr.width / 2 - (r(document.querySelector('.wayswitch .sw')).left + 22)), gaps: rows.slice(1).map((x, i) => Math.round(x.top - rows[i].bottom)) }; }""")
        if wide: check(W, o['say'] == 'none' and o['colW'] == 72 and o['mid'] < 1 and set(o['gaps']) == {14}, '"On my card" over a 72px column of switches, rows 14px apart', o)
        check(W, EN['profile.reach_hint'] in pg.locator('.editp').inner_text() and pg.evaluate("() => { const a = [...document.querySelectorAll('.editp .hint')].find(e => e.textContent === " + json.dumps(EN['profile.reach_hint']) + "); return !!a && !!(a.compareDocumentPosition(document.querySelector('.editp input:not([type=checkbox])')) & 4); }"), 'usernames only, above the boxes')
        rows = [[x.strip() for x in r.inner_text().split('\n') if x.strip()] for r in pg.locator('.wayrow:visible').all()]
        check(W, [r[0].lower() for r in rows] == ['personal email', 'work email · box brats', 'instagram', 'signal', 'whatsapp', 'linkedin'], 'the open rows', rows)
        sw = lambda k: pg.locator(f'.editp input[name="on_{k}"]')
        check(W, [sw(k).is_checked() for k in ('email', 'work_w1', 'instagram', 'signal', 'whatsapp', 'linkedin')] == [True, True, True, True, False, True], 'the switches do not start as they are')
        check(W, pg.get_by_role('switch', name='Instagram on my card').count() == 1, 'a switch has no name')
        pg.evaluate("location.hash = '#/contacts'"); wait(pg)
        check(W, pg.asked == [] and pg.url.endswith('#/contacts'), 'leaving with nothing changed asks', pg.asked)
        pg.evaluate("location.hash = '#/profile'"); wait(pg, 500); edit(pg, 'ways')
        pg.locator('.editp input[name=signal]').fill('other.1')
        pg.evaluate("location.hash = '#/contacts'"); wait(pg)
        check(W, len(pg.asked) == 1 and pg.url.endswith('#/profile'), 'leaving with something typed does not ask', pg.asked)
        pg.locator('.editp').get_by_text('Cancel', exact=True).click(); wait(pg)
        check(W, sent(pg, 'profile_private') == [] and 'timbern.83' in pg.locator('#ways').inner_text() and pg.evaluate("document.activeElement.id") == 'ways-edit' and pg.locator('#birthday-edit').is_enabled(), 'Cancel')
        # the empty ones
        edit(pg, 'ways')
        add = pg.get_by_role('button', name='Add a way to reach you'); add.click(); wait(pg)
        check(W, pg.locator('.editp input[name=telegram]').is_visible() and not sw('telegram').is_checked() and pg.locator('.waywork').inner_text().strip().lower() == 'another work email' and add.get_attribute('aria-expanded') == 'true', 'Add a way')
        shot(pg, W, 'Profileedit-add')
        add.click(); wait(pg)
        check(W, not pg.locator('.editp input[name=telegram]').is_visible() and not pg.locator('.waywork').is_visible(), 'pressed again, the empty ones stay')
        # errors: a phone number, a space, half an address; nothing sent
        for k, v, key in (('signal', '+64 21 123 4567', 'profile.phone_rejected'), ('linkedin', 'https://linkedin.com/in/tim bern', 'profile.linkedin_space'), ('linkedin', 'example.com/in/timbern', 'profile.linkedin_web'), ('linkedin', 'timbern', 'profile.linkedin_web'), ('linkedin', 'notlinkedin.com/in/x', 'profile.linkedin_web')):
            was = pg.locator(f'.editp input[name={k}]').input_value()
            pg.locator(f'.editp input[name={k}]').fill(v); save(pg)
            check(W, alert(pg) == [EN[key]] and pg.evaluate('document.activeElement.name') == k and pg.locator(f'.editp input[name={k}]').input_value() == v, f'{k} {v}', alert(pg))
            if key == 'profile.linkedin_space': shot(pg, W, 'Profileedit-linkedin')
            pg.locator(f'.editp input[name={k}]').fill(was)
        check(W, sent(pg, 'profile_private') == [] and sent(pg, 'profiles') == [], 'something wrong was sent')
        # a failure at the second table keeps the section; another tab's save meanwhile is kept; Save sends both again
        pg.locator('.editp input[name=linkedin]').fill('https://linkedin.com/in/tb'); add.click(); pg.locator('.editp input[name=telegram]').fill('@timtele'); pg.locator('label.wayswitch:has(input[name=on_instagram])').click()
        pg.evaluate("window.__upsertFail = { profile_private: 1 }"); save(pg)
        failed = pg.locator('.editp').count() == 1 and alert(pg) == [EN['common.error']]
        check(W, failed and pg.locator('.editp input[name=telegram]').input_value() == '@timtele', 'a failure at the second table', [alert(pg), sent(pg, 'profile_private')])
        shot(pg, W, 'Profileedit-failed')
        pg.evaluate("""() => { const r = window.__MOCK.tables.profile_private[0]; r.channels = { ...r.channels, whatsapp: 'fromtab2' }; r.card_shows = { ...r.card_shows, signal: false }; }""")
        n = len(sent(pg, 'profiles')); check(W, n == 0, 'LinkedIn went before the private details'); save(pg)
        check(W, pg.locator('.editp').count() == 0 and pg.locator('.flash').last.inner_text() == 'Saved', 'the second Save', alert(pg))
        check(W, sent(pg, 'profiles')[-1] == {'linkedin': 'https://linkedin.com/in/tb'} and len(sent(pg, 'profiles')) == n + 1, 'the LinkedIn save', sent(pg, 'profiles'))
        last = sent(pg, 'profile_private')[-1]
        check(W, last == {'id': 'u1', 'channels': {'instagram': 'icecreambuzzz', 'signal': 'timbern.83', 'whatsapp': 'fromtab2', 'telegram': 'timtele'},
              'card_shows': {'email': True, 'work_email': False, 'channels': True, 'later': 'kept', 'instagram': False, 'signal': False, 'whatsapp': False, 'telegram': False, 'linkedin': True, 'work_emails': {'w1': True}}}, 'what Ways sends', last)
        check(W, ['Telegram', 'timtele', off] in [[x if x != 'TELEGRAM' else 'Telegram' for x in r] for r in lines(pg)], 'the closed list after a save', lines(pg))
        ctx.close()

        # LinkedIn and its switch are in two tables. Whichever save fails, the card never shows more than was asked: added
        # with its switch off, a hidden one replaced by one that shows, one added to show
        A, B = 'https://linkedin.com/in/a', 'https://linkedin.com/in/b'
        for what, had, shows, new, on in (('added, off', None, {}, B, False), ('added, on', None, {}, B, True), ('a hidden one replaced, on', A, {'linkedin': False}, B, True), ('a shown one replaced, off', A, {}, B, False)):
            for broken in ('private', 'profile', 'private again'):
                ctx, pg = open_page(W, me={'linkedin': had}, priv={**PRIV, 'card_shows': {'email': False, 'channels': True, **shows}})
                edit(pg, 'ways')
                if not had: pg.get_by_role('button', name='Add a way to reach you').click()
                pg.locator('.editp input[name=linkedin]').fill(new)
                if pg.locator('.editp input[name=on_linkedin]').is_checked() != on: pg.locator('label.wayswitch:has(input[name=on_linkedin])').click()
                wrote = "(t => (window.__writes || []).filter(w => w.table === t).length)"
                if broken == 'private': pg.evaluate("window.__upsertFail = { profile_private: true }")
                if broken == 'profile': pg.evaluate("Object.defineProperty(window, '__tableFail', { configurable: true, get: () => " + wrote + "('profiles') ? { profiles: true } : {} })")
                if broken == 'private again': pg.evaluate("Object.defineProperty(window, '__upsertFail', { configurable: true, get: () => " + wrote + "('profile_private') ? { profile_private: true } : {} })")
                save(pg); pg.wait_for_timeout(300)
                url, s = stored(pg, 'profiles')[0]['linkedin'], stored(pg, 'profile_private')[0]['card_shows']
                seen = url if url and s.get('linkedin') is not False else None
                check(W, seen in (None, new if on else None, had if shows.get('linkedin') is not False else None), f'LinkedIn {what}, the {broken} save fails: the card shows {seen}', [url, s])
                pg.evaluate("for (const k of ['__tableFail', '__upsertFail']) { delete window[k]; window[k] = {}; }")
                if pg.locator('.editp').count(): save(pg); pg.wait_for_timeout(300)
                url, s = stored(pg, 'profiles')[0]['linkedin'], stored(pg, 'profile_private')[0]['card_shows']
                check(W, url == new and s.get('linkedin') is on and pg.locator('.editp').count() == 0, f'LinkedIn {what}, the {broken} save failed, saved again', [url, s])
                ctx.close()
        # added or changed on another device since the app opened: the section shows what is stored, and only what's changed here changes
        ctx, pg = open_page(W, me={'linkedin': None}, priv={**PRIV, 'card_shows': {'channels': True}})
        pg.evaluate("a => { const T = window.__MOCK.tables; T.profiles[0].linkedin = a; T.profile_private[0].card_shows = { channels: true, linkedin: true }; }", A)
        edit(pg, 'ways')
        check(W, pg.locator('.editp input[name=linkedin]').input_value() == A.replace('https://', '') and pg.locator('.editp input[name=on_linkedin]').is_checked(), 'the section opens without the LinkedIn added on another device')
        pg.evaluate("a => { window.__MOCK.tables.profiles[0].linkedin = a; }", B)
        pg.locator('.editp input[name=signal]').fill('new.2'); save(pg)
        check(W, stored(pg, 'profile_private')[0]['card_shows'].get('linkedin') is True and stored(pg, 'profile_private')[0]['channels']['signal'] == 'new.2' and stored(pg, 'profiles')[0]['linkedin'] == B and sent(pg, 'profiles') == [], 'changing Signal alone', [stored(pg, 'profile_private')[0], sent(pg, 'profiles')])
        ctx.close()
        # LinkedIn that can't be read is not "none"
        ctx, pg = open_page(W); pg.evaluate("window.__readFail = { profiles: true }"); edit(pg, 'ways'); wait(pg, 500)
        check(W, pg.locator('.editp button[type=submit]').count() == 0 and "Couldn't connect" in pg.locator('.editp').inner_text(), 'the section opens without the profile')
        ctx.close()

        # LinkedIn with or without https:// and www.: the full address is stored. The one already there, typed short, is no change
        ctx, pg = open_page(W)
        for v, full in (('linkedin.com/in/timbern', None), ('linkedin.com/in/a', 'https://linkedin.com/in/a'), ('www.linkedin.com/in/b', 'https://www.linkedin.com/in/b'), ('https://www.linkedin.com/in/c', 'https://www.linkedin.com/in/c'), ('LinkedIn.com/in/d', 'https://LinkedIn.com/in/d')):
            edit(pg, 'ways'); n = len(sent(pg, 'profiles')); pg.locator('.editp input[name=linkedin]').fill(v); save(pg)
            check(W, sent(pg, 'profiles')[n:] == ([{'linkedin': full}] if full else []) and pg.locator('.editp').count() == 0, f'LinkedIn typed as {v}', [sent(pg, 'profiles')[n:], alert(pg)])
            if pg.locator('.editp').count(): pg.locator('.editp').get_by_text('Cancel', exact=True).click(); wait(pg)
        edit(pg, 'ways'); check(W, pg.locator('.editp input[name=linkedin]').input_value() == 'LinkedIn.com/in/d', 'LinkedIn is not shown without https://', pg.locator('.editp input[name=linkedin]').input_value())
        ctx.close()
        # an address that isn't at LinkedIn needs its https://, so it keeps it; opened and saved as it is, neither sends anything
        for had, shows in (('https://tim.example/about', 'https://tim.example/about'), ('http://linkedin.com/in/old', 'http://linkedin.com/in/old'), ('https://linkedin.com/in/timbern', 'linkedin.com/in/timbern')):
            ctx, pg = open_page(W, me={'linkedin': had}); edit(pg, 'ways'); got = pg.locator('.editp input[name=linkedin]').input_value(); save(pg)
            check(W, got == shows and sent(pg, 'profiles') == [] and pg.locator('.editp').count() == 0, f'LinkedIn saved as {had}: shown as {got}', sent(pg, 'profiles')); ctx.close()

        # two work emails, one waiting, a typed name; and none at all
        two = WORK + [{'id': 'w2', 'profile_id': 'u1', 'email': 'tim@harbour.nz', 'business_id': None, 'business_typed': 'Harbour Sounds', 'position': 1}]
        wt = [{'id': 'r1', 'profile_id': 'u1', 'email': 'new@koze.nz', 'business_id': None, 'business_typed': 'Koze', 'position': 2, 'confirmed_at': None, 'withdrawn_at': None, 'created_at': '2026-12-30'}]
        ctx, pg = open_page(W, work=two, waiting=wt)
        check(W, pg.locator('#ways .wayline', has_text='tim@harbour.nz').locator('a').count() == 0 and 'Harbour Sounds'.lower() in pg.locator('#ways').inner_text().lower(), 'a typed name is not plain words')
        check(W, pg.locator('#ways .wayline', has_text='new@koze.nz').locator('a.pill').get_attribute('href') == '#/profile/work' and pg.locator('#ways a.pill').inner_text() == 'Waiting for you to confirm', 'a waiting address')
        shot(pg, W, 'Profile-waiting')
        UNDER = """s => { const a = document.querySelector(s + ' .waittag'), b = a.closest(s), r = document.createRange(), v = b.querySelector('.wayval'); r.selectNodeContents(v.firstChild); const t = r.getBoundingClientRect(), g = a.getBoundingClientRect(); return [g.top >= t.bottom - 1, Math.abs(g.left - t.left) < 2, v.firstChild.textContent]; }"""
        check(W, pg.evaluate(UNDER, '#ways .wayline') == [True, True, 'new@koze.nz'], 'the waiting tag is not under the address', pg.evaluate(UNDER, '#ways .wayline'))
        edit(pg, 'ways'); check(W, pg.evaluate(UNDER, '.editp .wayrow') == [True, True, 'new@koze.nz'], 'the waiting tag is not under the address in the open section', pg.evaluate(UNDER, '.editp .wayrow'))
        check(W, pg.locator('.editp a:visible', has_text='Change your work emails').count() == 1 and pg.locator('.editp input[name^=on_work_]').count() == 2, 'a switch for each work email, one link')
        shot(pg, W, 'Profileedit-twowork')
        pg.locator('label.wayswitch:has(input[name=on_work_w2])').click(); save(pg)
        check(W, sent(pg, 'profile_private')[-1]['card_shows']['work_emails'] == {'w1': True, 'w2': False}, 'two work emails', sent(pg, 'profile_private'))
        # work emails that can't be read are not "none"
        pg.evaluate("window.__readFail = { work_emails: true }; window.__tableFail = { work_emails: true }"); edit(pg, 'ways'); wait(pg, 500)
        check(W, pg.locator('.editp button[type=submit]').count() == 0 and "Couldn't connect" in pg.locator('.editp').inner_text(), 'the section opens without the work emails')
        ctx.close()
        ctx, pg = open_page(W, work=[], priv=None)
        edit(pg, 'ways'); save(pg)
        s = sent(pg, 'profile_private')[-1]
        check(W, s['channels'] == {} and s['card_shows'] == {'email': False, 'work_email': False, 'work_emails': {}, 'instagram': False, 'signal': False, 'whatsapp': False, 'telegram': False, 'linkedin': True}, 'nothing filled in', s)
        # no birthday: the button says so. Day and month alone, by the columns
        check(W, pg.locator('#birthday-edit').inner_text() == 'Add your birthday', 'no birthday yet', pg.locator('#birthday-edit').inner_text())
        shot(pg, W, 'Profile-nobirthday')
        edit(pg, 'birthday')
        bd = lambda d, m, y: (pg.locator('input[name=birth_day]').fill(d), pg.locator('select[name=birth_month]').select_option(m), pg.locator('input[name=birth_year]').fill(y))
        year = datetime.datetime.now(datetime.timezone.utc).year
        panel(pg, 'birthday')
        o = pg.evaluate("() => { const b = document.querySelector('.birth3 select'), c = document.createElement('canvas').getContext('2d'), s = getComputedStyle(b); c.font = s.font; return [b.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight), c.measureText('septiembre').width]; }")
        check(W, o[0] >= o[1], 'the longest month is cut off', o)
        for v, marks in ((('29', '2', ''), ['year']), (('', '2', ''), ['day', 'year']), (('3', '', '1988'), ['month']), (('', '', '1988'), ['day', 'month']), (('29', '2', '2001'), ['day', 'month']), (('3', '5', '88'), ['year']),
                         (('31', '12', str(year + 1)), ['year']), (('x', '5', '1988'), ['day']), (('31', '2', '1988'), ['day', 'month'])):
            if not pg.locator('.editp').count(): edit(pg, 'birthday')   # it closed on the one before: that's said already
            bd(*v); save(pg)
            check(W, alert(pg) == [EN['profile.birthday_rest' if '' in v else 'profile.birthday_wrong']] and red(pg) == marks and pg.evaluate("document.activeElement.name.replace('birth_', '')") == marks[0], f'a date that cannot be: {v}', [alert(pg), red(pg)])
        shot(pg, W, 'Profileedit-birthdayerror')
        bd('45', '', '1988'); save(pg); check(W, alert(pg) == [EN['profile.birthday_wrong']] and red(pg) == ['day', 'month'], 'a number that cannot be, and an empty box: about the number', [alert(pg), red(pg)])
        bd('3', '', '1988'); save(pg); check(W, alert(pg) == ['Fill in the rest of the date, or clear it.'], 'half a date', alert(pg)); shot(pg, W, 'Profileedit-birthdayhalf')
        rpcs = lambda: [r for r in pg.evaluate('window.__rpcs || []') if 'birthday_save' in json.dumps(r)]
        check(W, rpcs() == [], 'a date that cannot be was sent', rpcs())
        check(W, sent(pg, 'profile_private')[1:] == [], 'half a date was saved', sent(pg, 'profile_private'))
        pg.locator('.editp').get_by_text('Cancel', exact=True).click(); wait(pg)
        # a day and month from before, with no year: filled in, Cancel keeps them, all three empty clears them
        pg.evaluate("Object.assign(window.__MOCK.tables.profile_private[0], { birth_day: 29, birth_month: 2 })"); edit(pg, 'birthday')
        check(W, [pg.locator(f'.birth3 [name=birth_{k}]').input_value() for k in ('day', 'month', 'year')] == ['29', '2', ''], 'the stored day and month are not filled in')
        pg.locator('.editp').get_by_text('Cancel', exact=True).click(); wait(pg)
        check(W, '29 February' in pg.locator('#birthday').inner_text() and 'only you see it' in pg.locator('#birthday').inner_text() and stored(pg, 'profile_private')[0]['birth_day'] == 29, 'Cancel lost the day and month')
        n = len(sent(pg, 'profile_private')); edit(pg, 'birthday'); bd('', '', ''); save(pg)
        check(W, sent(pg, 'profile_private')[n:] == [{'id': 'u1', 'birth_day': None, 'birth_month': None}] and pg.locator('#birthday-edit').inner_text() == 'Add your birthday', 'clearing the birthday', sent(pg, 'profile_private')[n:])
        # under 18: the question; Go back keeps what was typed; a failure keeps the question; yes saves, then the lock
        edit(pg, 'birthday'); shot(pg, W, 'Profileedit-birthday'); bd('1', '1', str(year - 16)); save(pg)
        d = pg.locator('dialog')
        check(W, d.count() == 1 and [x in d.inner_text() for x in ('Is this right?', f'1 January {year - 16}', 'That makes you 16', 'You can’t change it once it’s saved.')] == [True] * 4, 'the question', d.all_inner_texts())
        w = [round(x.bounding_box()['width']) for x in d.locator('.btns .btn').all()]
        check(W, len(w) == 2 and abs(w[0] - w[1]) <= 1, 'the two buttons are not equal', w)
        shot(pg, W, 'Birthday-under18')
        d.get_by_text('Go back').click(); wait(pg)
        check(W, rpcs() == [] and pg.locator('input[name=birth_year]').input_value() == str(year - 16), 'Go back')
        save(pg); pg.evaluate("let n = 1; window.__rpcFailIf = name => name === 'birthday_save' && n-- > 0"); d.get_by_text('Yes, save it').click(); wait(pg)
        if d.count(): check(W, EN['common.error'] in d.inner_text(), 'a failure behind the question', d.inner_text()); d.get_by_text('Yes, save it').click(); wait(pg)
        else: errs.append(f'{W}: the question closed on a failure')
        check(W, d.count() == 0 and pg.locator('.editp').count() == 0 and stored(pg, 'profile_private')[0].get('birth_year') == year - 16, 'the under 18 save')
        check(W, pg.locator('#birthday-edit').inner_text() == 'Open', 'the locked button')
        edit(pg, 'birthday')
        t = pg.locator('.editp').inner_text()
        check(W, pg.locator('.editp input, .editp select, .editp button[type=submit]').count() == 0 and f'1 January {year - 16}' in t and 'You can’t change your date of birth. Is it wrong? Send us a message.' in t and pg.locator('.editp a', has_text='Send us a message').get_attribute('href') == '#/feedback', 'the lock', t)
        shot(pg, W, 'Profileedit-birthdaylock')
        pg.locator('.editp').get_by_text('Close', exact=True).click(); wait(pg); check(W, pg.locator('.editp').count() == 0, 'Close')
        ctx.close()

        # the birthday cleared here, saved with its year in another tab meanwhile: it isn't cleared, so not "Saved" but the lock
        ctx, pg = open_page(W, path='#/profile/birthday')
        pg.locator('input[name=birth_day]').fill(''); pg.locator('select[name=birth_month]').select_option('')
        pg.evaluate("Object.assign(window.__MOCK.tables.profile_private[0], { birth_day: 4, birth_month: 6, birth_year: 1987 })"); save(pg)
        check(W, pg.locator('.flash', has_text='Saved').count() == 0 and pg.locator('.editp').count() == 1 and '4 June 1987' in pg.locator('.editp').inner_text(), 'clearing a birthday that was just locked', pg.locator('#birthday').inner_text())
        ctx.close()

        # over 18: no question. The year saved in another tab meanwhile: the lock shows
        ctx, pg = open_page(W, path='#/profile/birthday')
        check(W, pg.locator('.editp input[name=birth_day]').input_value() == '3' and pg.locator('select[name=birth_month]').input_value() == '5', '#/profile/birthday opens the section')
        pg.locator('input[name=birth_year]').fill('1988')
        pg.evaluate("Object.assign(window.__MOCK.tables.profile_private[0], { birth_day: 4, birth_month: 6, birth_year: 1987 })"); save(pg)
        check(W, pg.locator('dialog').count() == 0 and '4 June 1987' in pg.locator('.editp').inner_text(), 'saved in another tab first', pg.locator('main').inner_text()[:300])
        # another member signs in with a section open
        pg.evaluate("""() => { const S = window.__MOCK; S.session = { user: { id: 'u2', email: 'a@example.com' } }; window.__authCb('SIGNED_IN', S.session); }"""); wait(pg)
        check(W, pg.locator('.editp').count() == 0, 'the open section stays for another member')
        ctx.close()

        # each section saved in turn: only its own columns are sent, and everything else is as it was
        ctx, pg = open_page(W)
        before = {k: stored(pg, k)[0] for k in ('profiles', 'profile_private', 'profile_story', 'work_emails')}
        def same(what, table, but):
            now = {k: stored(pg, k)[0] for k in before}
            for k in before:
                diff = {c for c in set(now[k]) | set(before[k]) if now[k].get(c) != before[k].get(c)}
                extra = diff - (set(but) if k == table else set()) - {'updated_at'}
                check(W, not extra, f'saving {what} changed {k}', extra)
            before.update(now)
        edit(pg, 'ways'); pg.locator('.editp input[name=signal]').fill('new.1'); save(pg); same('ways', 'profile_private', ['channels', 'card_shows'])
        edit(pg, 'birthday'); pg.locator('input[name=birth_day]').fill('4'); pg.locator('input[name=birth_year]').fill('1988'); save(pg); same('birthday', 'profile_private', ['birth_day', 'birth_year'])
        pg.locator('.storyopen').click(); wait(pg); panel(pg, 'the story'); pg.locator('.storybox textarea').nth(1).fill('Years'); pg.locator('.storybox button[type=submit]').click(); wait(pg); same('the story', 'profile_story', ['how_got_good'])
        pg.locator('#found input[value=nobody]').check(); wait(pg); same('being found', 'profiles', ['find_level', 'searchable'])
        check(W, EN['profile.find_off'] in pg.locator('#found').inner_text() and EN['profile.find_email_own'] not in pg.locator('#found').inner_text(), 'the hint on Nobody')
        shot(pg, W, 'Profile-nobody')
        pg.locator('#you-edit').click(); wait(pg)
        check(W, pg.url.endswith('#/profile/name') and pg.locator('h1').inner_text() == 'You', 'the top Edit')
        shot(pg, W, 'Profilename')
        pg.locator('input[name=city]').fill(''); pg.locator('input[name=company]').fill('Koze'); save(pg); wait(pg, 400)
        check(W, sent(pg, 'profiles')[-1] == {'company': 'Koze', 'city': None, 'city_id': None}, 'what "You" sends', sent(pg, 'profiles')[-1])
        same('"You"', 'profiles', ['city', 'city_id', 'country_code', 'company']); check(W, pg.url.endswith('#/profile') and 'Biz builder · Koze' in pg.locator('main').inner_text(), 'back on the profile', pg.url)
        ctx.close()

        # "You" after another device changed some of it: what's stored is what shows, and only what's changed here is sent
        ctx, pg = open_page(W)
        pg.evaluate("Object.assign(window.__MOCK.tables.profiles[0], { handle: 'newhandle', roles: 'DJ', company: 'Koze' })")
        pg.locator('#you-edit').click(); wait(pg, 500)
        check(W, [pg.locator(f'input[name={k}]').input_value() for k in ('handle', 'company')] + [pg.locator('#name-role-is').inner_text()] == ['newhandle', 'Koze', 'DJ'], '"You" fills from an old copy')
        pg.evaluate("Object.assign(window.__MOCK.tables.profiles[0], { handle: 'newer', aka: 'T' })")
        pg.locator('input[name=city]').fill('Lima'); pg.keyboard.press('Escape'); save(pg); wait(pg, 400)
        p1 = stored(pg, 'profiles')[0]
        check(W, sent(pg, 'profiles') == [{'city': 'Lima', 'city_id': 'city-Lima'}] and [p1[k] for k in ('handle', 'aka', 'roles', 'company', 'city')] == ['newer', 'T', 'DJ', 'Koze', 'Lima'], 'changing the city alone', [sent(pg, 'profiles'), p1])
        n = len(sent(pg, 'profiles')); pg.locator('#you-edit').click(); wait(pg, 500); save(pg); wait(pg, 400)
        check(W, len(sent(pg, 'profiles')) == n and pg.url.endswith('#/profile'), 'Save with nothing changed', sent(pg, 'profiles')[n:])
        # it can't be read: no form over an old copy; Try again
        pg.evaluate("window.__readFail = { profiles: true }"); pg.locator('#you-edit').click(); wait(pg, 700)
        check(W, pg.locator('main form').count() == 0 and "Couldn't connect" in pg.locator('main').inner_text(), '"You" opens without the profile')
        pg.evaluate("window.__readFail = {}"); retry = pg.get_by_role('button', name='Try again')
        if retry.count(): retry.click(); wait(pg, 500)
        check(W, pg.locator('input[name=city]').count() == 1 and pg.locator('input[name=city]').input_value() == 'Lima, Peru', '"You", Try again')
        ctx.close()

        # "You": the handle's errors, a failed save, the photo's words, leaving
        ctx, pg = open_page(W, path='#/profile/name')
        pg.locator('input[name=handle]').fill('a b'); save(pg); check(W, alert(pg) == [EN['profile.handle_invalid']], 'a handle that will not do', alert(pg))
        hline = pg.locator('.f:has(input[name=handle]) > .hint'); check(W, not hline.is_visible(), 'the error does not take the place of the line under the handle'); shot(pg, W, 'You-handle-error')
        pg.locator('input[name=handle]').fill('timbern2')
        two = pg.locator('.namephoto .btns .btn:visible'); mine = pg.evaluate("window.__MOCK.tables.profiles[0].avatar_path || null")
        check(W, not mine and two.all_inner_texts() == ['Add a photo'], 'no photo: Add a photo, and no Remove', two.all_inner_texts())
        pg.evaluate("location.hash = '#/contacts'"); wait(pg); check(W, len(pg.asked) == 1 and pg.url.endswith('#/profile/name'), 'leaving "You" does not ask', pg.asked)
        f = pg.locator('.imgfield input[type=file]')
        f.set_input_files({'name': 'a.jpg', 'mimeType': 'image/jpeg', 'buffer': b'\0' * (25 * 1024 * 1024 + 1)}); wait(pg, 600)
        check(W, EN['media.too_big'] in pg.locator('.imgfield').inner_text(), 'a photo too big')
        f.set_input_files({'name': 'a.txt', 'mimeType': 'text/plain', 'buffer': b'hello'}); wait(pg, 600)
        check(W, EN['media.wrong_kind'] in pg.locator('.imgfield').inner_text(), 'not a photo')
        shot(pg, W, 'Profilename-photoerror')
        pg.locator('.editp').get_by_text('Cancel', exact=True).click(); wait(pg); check(W, len(pg.asked) == 1 and pg.url.endswith('#/profile'), 'Cancel on "You"', pg.asked)
        ctx.close()

        ctx, pg = open_page(W, path='#/profile/edit'); check(W, pg.url.endswith('#/profile') and pg.locator('#ways').count() == 1, 'the old address', pg.url)
        pg.locator('.mypage-foot a').click(); wait(pg, 700)
        y = pg.locator('#privacy').evaluate('e => e.getBoundingClientRect().top')
        check(W, pg.url.endswith('#/settings/privacy') and 0 <= y < 400, 'Settings at Privacy', y); shot(pg, W, 'Settings-privacy'); ctx.close()
    b.close()
print('errors:', errs)
