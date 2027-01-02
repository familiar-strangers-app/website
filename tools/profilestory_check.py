# "What's your story?" on your profile (new-look 82b): two answers, for someone introducing you.
#  - closed: one line under the heading, last on the page but the foot line, the same whether or not anything is written; not on the page for your name
#  - it opens in place: no boxes and no Save until the read has answered; a failed read offers Try again and never boxes
#  - "50 left" down to "0 left" under a box, nothing before; placeholders; ticks start off
#  - Save sends the id and only what was changed, an empty box as null, then closes (nothing changed: nothing is sent), so
#    what another device saved while it was open stays; a failed save keeps what was
#    typed; Cancel drops it; leaving with something typed asks first
#  - another member signing in in the same tab never sees the last one's answers
#  - the old answers (about, interests, hosting, sharing) are on no screen and in no profiles read or write
# Usage: python3 tools/profilestory_check.py [390|1280]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import copy, glob, json, re, sys
stub = open('tools/stub-supabase.js').read()
EN = json.load(open('docs/app/i18n/en.json'))
OLD = ('about', 'interests', 'host_interest', 'share_interest')
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'roles': 'Biz builder', 'company': 'Box Brats', 'locale': 'en',
      'linkedin': 'https://linkedin.com/in/timbern', 'about': {'good_at': 'OLDANSWER', 'gig': 'OLDGIG'}, 'interests': ['sync'], 'host_interest': 'yes', 'share_interest': 'paid'}
ana = {'id': 'u2', 'handle': 'ana', 'first_name': 'Ana', 'last_name': '', 'locale': 'en'}
STORY = {'id': 'u1', 'good_at': 'Finding the song', 'how_got_good': 'Years of it', 'good_at_show': True, 'how_got_good_show': False}
errs = []
def check(W, ok, what, info=''):
    if not ok: errs.append(f'{W}: {what}' + (f' :: {str(info)[:300]}' if info != '' else ''))

# Nothing under docs/ reads or writes the four in profiles. The stub ignores a select's columns, so the files are read.
for f in sorted(glob.glob('docs/app/*.js')) + ['docs/join.js']:
    for n, line in enumerate(open(f, encoding='utf-8'), 1):
        if re.search(r'host_interest|share_interest|\binterests\b', line): errs.append(f'{f}:{n}: names an old answer: {line.strip()[:120]}')
        # a string (a word's key) is not a read, nor is a feedback notice's own .about (n, f), nor whom a report is about on the Reports page
        other = r'n|f|r|d|row' if f.endswith('/areports.js') else 'n|f'
        if re.search(r'\.about\b', re.sub(rf"'[^']*'|\b(?:{other})\.about\b", '', line)): errs.append(f'{f}:{n}: reads .about: {line.strip()[:120]}')
        if re.search(r"from\('profiles'\)", line) and re.search(r'\babout\b', line): errs.append(f'{f}:{n}: about in a profiles call')
cols = re.search(r"const PROFILE_COLS = '([^']+)'", open('docs/app/app.js', encoding='utf-8').read()).group(1).split(',')
check('files', not set(cols) & set(OLD), 'PROFILE_COLS names an old answer', cols)

widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_page(W, story=None, profile=True, first='', path='#/profile', signup=None):
        ctx = b.new_context(viewport={'width': W, 'height': 844})
        mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
                'tables': {'profiles': [copy.deepcopy(me), ana] if profile else [ana], 'profile_private': [], 'work_emails': [], 'businesses': [], 'business_members': [],
                           'profile_story': copy.deepcopy(story or [])},
                'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': signup, 'my_card_token': 't'}}
        ctx.add_init_script('window.__MOCK = window.__MOCK || ' + json.dumps(mock) + '; window.__dbTiming = { tries: 3, limitMs: 20000, pauseMs: 60 };' + first)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        pg.asked = []
        def on_dialog(d): pg.asked.append(d.message); d.dismiss()
        pg.on('dialog', on_dialog)
        pg.goto(BASE + '/app/' + path); pg.wait_for_timeout(800)
        return ctx, pg
    line = lambda pg: pg.locator('.storyopen')
    panel = lambda pg: pg.locator('.storybox')
    boxes = lambda pg: pg.locator('.storybox textarea')
    save = lambda pg: pg.locator('.storybox button[type=submit]')
    def press(pg): line(pg).click(); pg.wait_for_timeout(400)
    def sent(pg, table='profile_story', op=None): return [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and op in (None, w['op'])]
    def shut(pg): return line(pg).count() == 1 and panel(pg).count() == 0

    for W in widths:
        # closed: the same with nothing written and with answers saved; the page around it
        looks = []
        for story in ([], [STORY]):
            ctx, pg = open_page(W, story)
            looks.append(pg.locator('.story').evaluate('e => e.outerHTML'))
            check(W, shut(pg) and line(pg).inner_text().strip() == 'Useful info for making introductions', 'the closed line')
            check(W, 'profile_story' not in pg.evaluate('window.__fromCalls'), 'the answers were read before the section opened')
            if story: break
            ctx.close()
        check(W, looks[0] == looks[1], 'closed looks different once something is written', looks)
        heads = [x.strip() for x in pg.locator('main h2').all_text_contents()]
        check(W, heads[-1] == 'What’s your story?' and 'Ways to reach me' in heads, 'the headings', heads)
        o = pg.evaluate("""() => { const y = e => e.getBoundingClientRect(), s = document.querySelector('.story'), l = y(document.querySelector('.storyopen')), c = y(s);
          return { last: s.nextElementSibling.matches('.mypage-foot') && s.nextElementSibling === s.parentElement.lastElementChild, full: Math.abs(l.width - c.width) < 1, tall: l.height, gap: l.top - y(s.querySelector('h2')).bottom, size: getComputedStyle(document.querySelector('.storyopen')).fontSize }; }""")
        check(W, o['last'] and o['full'] and o['tall'] >= 40, 'the closed line is not last but the foot line, full width and tall enough', o)
        check(W, [round(o['gap']), o['size'], round(o['tall'])] == ([10, '13px', 60] if W < 900 else [16, '14px', 40]), 'the closed line is not as drawn', o)
        text = pg.locator('main').inner_text()
        for gone in ('OLDANSWER', 'OLDGIG', 'Sync pitching', 'hosting an event', 'share your knowledge', 'Add what you do'):
            check(W, gone.lower() not in text.lower(), f'the profile still shows {gone}')
        check(W, all(x in text for x in ('Biz builder', 'Box Brats', 'Auckland')), 'role, company or city left the page')

        # what's saved shows; Cancel drops what was typed; opening again shows what is saved
        press(pg)
        check(W, [boxes(pg).nth(i).input_value() for i in (0, 1)] == ['Finding the song', 'Years of it'], 'the saved answers do not show')
        check(W, [x.is_checked() for x in pg.locator('.storybox input[type=checkbox]').all()] == [True, False], 'the saved ticks do not show')
        boxes(pg).first.fill('Something else')
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(300)
        check(W, len(pg.asked) == 1 and pg.url.endswith('#/profile') and boxes(pg).first.input_value() == 'Something else', 'leaving with something typed does not ask', pg.asked)
        panel(pg).get_by_text('Cancel', exact=True).click(); pg.wait_for_timeout(200)
        check(W, shut(pg) and sent(pg) == [], 'Cancel')
        check(W, pg.evaluate("document.activeElement.classList.contains('storyopen')"), 'focus does not go back to the closed line')
        press(pg)
        check(W, boxes(pg).first.input_value() == 'Finding the song', 'opening again after Cancel shows what was typed')
        # an emptied box is sent as null
        boxes(pg).first.fill(''); save(pg).click(); pg.wait_for_timeout(300)
        check(W, sent(pg) == [{'id': 'u1', 'good_at': None}], 'an emptied box', sent(pg))
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(300)
        check(W, len(pg.asked) == 1 and pg.url.endswith('#/contacts'), 'leaving after a save asks', pg.asked)
        ctx.close()

        # changed on another device while it's open: only what was changed here is sent, so theirs stays; nothing changed, nothing sent
        ctx, pg = open_page(W, [STORY]); press(pg)
        pg.evaluate("Object.assign(window.__MOCK.tables.profile_story[0], { how_got_good: 'From the other device', good_at_show: false })")
        boxes(pg).first.fill('Hearing it early'); save(pg).click(); pg.wait_for_timeout(300)
        now = pg.evaluate('window.__MOCK.tables.profile_story[0]')
        check(W, [now[k] for k in ('good_at', 'how_got_good', 'good_at_show', 'how_got_good_show')] == ['Hearing it early', 'From the other device', False, False], 'a save here put back what another device changed', now)
        press(pg); n = len(sent(pg)); save(pg).click(); pg.wait_for_timeout(300)
        check(W, shut(pg) and len(sent(pg)) == n, 'a save with nothing changed sent something', sent(pg)[n:])
        press(pg); boxes(pg).nth(1).fill('x'); boxes(pg).nth(1).fill('From the other device'); pg.locator('.storybox input[type=checkbox]').nth(1).check(); save(pg).click(); pg.wait_for_timeout(300)
        check(W, sent(pg)[n:] == [{'id': 'u1', 'how_got_good_show': True}], 'a tick alone', sent(pg)[n:])
        ctx.close()

        # the read held back: no boxes and no Save until it answers; then empty boxes
        ctx, pg = open_page(W, first="window.__hold = { profile_story: true };")
        press(pg)
        check(W, line(pg).count() == 0 and panel(pg).count() == 1 and pg.locator('.story h2').inner_text().lower() == 'what’s your story?', 'it does not open in place, under its heading')
        check(W, boxes(pg).count() == 0 and save(pg).count() == 0, 'boxes or Save while the read is held')
        pg.evaluate("window.__release('profile_story')"); pg.wait_for_timeout(300)
        check(W, boxes(pg).count() == 2 and save(pg).is_enabled(), 'no boxes once the read answered')
        body = panel(pg).inner_text()
        at = [body.find(EN['story.' + k]) for k in ('lead_bold', 'lead', 'good_at', 'how_got_good', 'later', 'later_text', 'optional')] + [body.find('Cancel'), body.rfind('Save')]
        check(W, -1 not in at and at == sorted(at), 'the order in the panel', at)
        check(W, [x.get_attribute('placeholder') for x in boxes(pg).all()] == ['Say it how a friend would', 'The short version'] and all(x.input_value() == '' for x in boxes(pg).all()), 'placeholders in empty boxes')
        check(W, [x.is_checked() for x in pg.locator('.storybox input[type=checkbox]').all()] == [False, False], 'a tick starts on')
        check(W, pg.get_by_label('What are you really good at?').count() == 1 and pg.get_by_label('How did you get good at it?').count() == 1, 'a box has no name')
        check(W, pg.locator('.storybox .count').count() == 0, "today's n / max counter shows")
        check(W, pg.evaluate('document.documentElement.scrollWidth <= innerWidth'), 'the page scrolls sideways')
        d = panel(pg).evaluate("e => [getComputedStyle(e).lineHeight, ...[...e.querySelectorAll('.btns .btn')].flatMap(x => [getComputedStyle(x).fontSize, x.getBoundingClientRect().height])]")
        check(W, d == (['20.3px', '14px', 42, '14px', 42] if W >= 900 else ['20.3px', '13px', 40, '13px', 40]), 'the panel is not as drawn: line height, Cancel, Save', d)
        # the counter
        left = pg.locator('.storyleft').first
        for n, want in ((249, ''), (250, '50 left'), (282, '18 left'), (299, '1 left'), (300, '0 left')):
            boxes(pg).first.fill('x' * n)
            check(W, left.text_content() == want, f'the counter at {n} characters', left.text_content())
        boxes(pg).first.press('End'); boxes(pg).first.press_sequentially('y')
        check(W, len(boxes(pg).first.input_value()) == 300 and left.text_content() == '0 left', 'a 301st character went in')
        c = left.evaluate("e => { const s = getComputedStyle(e); return [s.color, s.textAlign, e.getAttribute('aria-live')]; }")
        check(W, c == ['rgb(85, 85, 85)', 'right', 'polite'], 'the counter is not grey, on the right and polite', c)
        check(W, pg.locator('.storyleft').nth(1).text_content() == '', 'the other box shows a counter')
        # Save, held: nothing can be pressed twice; then exactly what is sent, and it closes
        boxes(pg).first.fill('Hearing a rough cut'); pg.locator('.storybox input[type=checkbox]').first.check()
        pg.evaluate("window.__hold = { 'save profile_story': true }")
        save(pg).click(); pg.wait_for_timeout(200)
        check(W, save(pg).is_disabled() and boxes(pg).first.is_disabled(), 'Save can be pressed again while it runs')
        pg.evaluate("window.__release('save profile_story')"); pg.wait_for_timeout(300)
        check(W, sent(pg) == [{'id': 'u1', 'good_at': 'Hearing a rough cut', 'good_at_show': True}], 'what Save sends', sent(pg))
        check(W, shut(pg) and pg.locator('.flash').inner_text() == 'Saved', 'a save does not close the panel and say so')
        check(W, pg.evaluate("!JSON.stringify({ ...localStorage, ...sessionStorage }).includes('Hearing')"), 'an answer is kept in the browser')
        # a failed save keeps the panel and what was typed; the next one sends what is there then
        press(pg)
        boxes(pg).nth(1).fill('First try'); pg.evaluate('window.__upsertFail = { profile_story: 1 }')
        save(pg).click(); pg.wait_for_timeout(300)
        check(W, boxes(pg).count() == 2 and boxes(pg).nth(1).input_value() == 'First try' and save(pg).is_enabled(), 'a failed save lost the panel or the words')
        check(W, pg.locator('.storybox [role=alert]:visible').all_inner_texts() == [EN['common.error']], 'a failed save says nothing in the section')
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(200)
        check(W, len(pg.asked) == 1 and pg.url.endswith('#/profile'), 'leaving after a failed save does not ask', pg.asked)
        boxes(pg).nth(1).fill('Second try'); save(pg).click(); pg.wait_for_timeout(300)
        check(W, shut(pg) and sent(pg)[-1]['how_got_good'] == 'Second try', 'the save after a failed one', sent(pg))
        ctx.close()

        # a failed read: retried, then Try again and no boxes; trying again loads. One blip is never seen
        ctx, pg = open_page(W, [STORY])
        pg.evaluate('window.__readFail = { profile_story: true }')
        press(pg); pg.wait_for_timeout(500)
        check(W, pg.evaluate("window.__fromCalls.filter(t => t === 'profile_story').length") == 3, 'a failed read is not tried again by itself')
        check(W, "Couldn't connect" in panel(pg).inner_text() and boxes(pg).count() == 0 and save(pg).count() == 0, 'a failed read', panel(pg).inner_text())
        pg.evaluate('window.__readFail = { profile_story: 1 }')
        panel(pg).get_by_text('Try again').click(); pg.wait_for_timeout(500)
        check(W, boxes(pg).count() == 2 and boxes(pg).first.input_value() == 'Finding the song', 'Try again does not load the answers')
        check(W, sent(pg) == [], 'something was saved', sent(pg))
        ctx.close()

        # another member signs in in this tab: with the panel open, and with a read still on its way
        to_ana = "() => { const S = window.__MOCK; %s S.session = { user: { id: 'u2', email: 'ana@example.com' } }; window.__authCb('SIGNED_IN', S.session); }"
        for how in ('', "window.__authCb('SIGNED_OUT', null);"):
            for held in (False, True):
                ctx, pg = open_page(W, [STORY], first="window.__hold = { profile_story: 1 };" if held else '')
                press(pg)
                if not held: check(W, boxes(pg).first.input_value() == 'Finding the song', "Tim's own answers, before the switch")
                pg.evaluate(to_ana % how); pg.wait_for_timeout(600)
                if held: pg.evaluate("window.__release('profile_story')"); pg.wait_for_timeout(400)
                shown = lambda: pg.evaluate("document.body.innerText + [...document.querySelectorAll('textarea')].map(t => t.value).join()")
                check(W, 'Finding the song' not in shown(), f'another member sees the answers (held {held}, signed out first {bool(how)})')
                if line(pg).count(): press(pg); check(W, 'Finding the song' not in shown(), f'another member opens the last one\'s answers (held {held}, {bool(how)})')
                if how: check(W, boxes(pg).count() == 2 and boxes(pg).first.input_value() == '', 'the member now signed in has no empty boxes of their own')
                else: check(W, boxes(pg).count() == 0 and save(pg).count() == 0, "boxes on the last member's page")
                ctx.close()

        # the name and photo page: no story section, no old questions; its save sends none of the four
        ctx, pg = open_page(W, path='#/profile/name')
        text = pg.locator('main').inner_text().lower()
        check(W, pg.locator('.story').count() == 0 and 'your story' not in text, 'the story is on the edit form')
        check(W, pg.locator('main form textarea').count() == 0 and pg.locator('main form input[type=radio]').count() == 0, 'old questions on the edit form')
        pg.locator('input[name=city]').fill('Tokyo'); pg.keyboard.press('Escape'); pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(600)
        ups = sent(pg, 'profiles', 'update')
        check(W, len(ups) == 1 and ups[0]['city'] == 'Tokyo' and not set(ups[0]) & set(OLD), 'what a profile save sends', ups)
        ctx.close()
        # first-time setup: still filled from the join form, and the insert sends none of the four
        ctx, pg = open_page(W, profile=False, path='#/', signup={'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'city_id': 'city-Auckland', 'roles': 'Producer, and mixing and mastering for independent artists around the Pacific', 'company': 'Box Brats',
                                                             'linkedin': 'https://linkedin.com/in/timbern', 'interests': ['sync'], 'host_interest': 'yes', 'share_interest': 'paid'})
        check(W, [pg.locator(f'input[name={k}]').input_value() for k in ('first_name', 'city', 'roles', 'company', 'handle')] == ['Tim', 'Auckland, New Zealand', 'Producer, and mixing and mastering for independent artists around the Pacific', 'Box Brats', 'timbern'], 'first time: not filled from the join form')
        check(W, pg.locator('main form textarea').count() == 0 and 'your story' not in pg.locator('main').inner_text().lower(), 'first time: asks for a story')
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(600)
        ins = sent(pg, 'profiles', 'insert')
        check(W, len(ins) == 1 and ins[0]['first_name'] == 'Tim' and not set(ins[0]) & set(OLD), 'what first-time setup sends', ins)
        ctx.close()
    b.close()
print('errors:', errs)
