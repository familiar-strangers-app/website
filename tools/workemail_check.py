# The work emails page, #/profile/work (new-look 04): a row for each address, adding, editing, removing, the business typed or
# picked, and the question about a page with the same name. A save sends only the address being changed, and only what
# changed; no business page is ever made here.
# A work email is confirmed from its inbox (ticket 51): an address waiting for its link shows as waiting, with Send it
# again (and the day's limit line); adding an address goes through work_email_add, never straight into work_emails; the link's page confirms, says plainly when a link doesn't work, never calls a failed connection a dead
# link, and signed out asks for sign-in and comes back.
# Usage: python3 tools/workemail_check.py [390|1280]
from chrome import CHROME, BASE, wait_until
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': [], 'city': 'Auckland'}
biz = {'id': 'b1', 'name': 'Old Label', 'handle': 'old_label'}
studios = {'id': 'b2', 'name': 'Harbour Sound Studios', 'handle': 'studios', 'city': 'Auckland'}
SENT = 'We’ve sent a link'
TOKEN = '66666666-6666-4666-8666-666666666666'
def mock(signed_in=True, **extra):
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}} if signed_in else None,
         'tables': {'profiles': [me], 'profile_private': [], 'businesses': [dict(biz), dict(studios)], 'business_members': [],
                    'work_emails': [{'id': 'w1', 'profile_id': 'u1', 'email': 'tim@old.com', 'title': 'Head of sync', 'business_id': 'b1', 'position': 0}],
                    'work_email_requests': [{'id': 'req-a', 'profile_id': 'u1', 'email': 'tim@waiting.com', 'title': 'Booker', 'business_id': 'b1',
                                             'position': 1, 'replaces': None, 'confirmed_at': None, 'withdrawn_at': None}]},
         'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't'}}
    m.update(extra)
    return m
# two addresses at one business, and nothing waiting
def two():
    m = mock(); m['tables']['work_email_requests'] = []
    m['tables']['work_emails'].append({'id': 'w2', 'profile_id': 'u1', 'email': 'bookings@old.com', 'title': 'Head of sync', 'business_id': 'b1', 'position': 1})
    return m
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
errs = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_ctx(W, m):
        ctx = b.new_context(viewport={'width': W, 'height': 800})
        ctx.add_init_script('window.__dbTiming = { limitMs: 900, pauseMs: 5 }; window.__MOCK=' + json.dumps(m))
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        dialogs = []
        def on_dialog(d): dialogs.append(d.message); d.dismiss()
        pg.on('dialog', on_dialog)
        return ctx, pg, dialogs
    def rpcs(pg, fn): return [c.get('args') or {} for c in pg.evaluate('window.__rpcs || []') if c['fn'] == fn]
    def writes(pg, table, op): return [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and w['op'] == op]
    def text(pg): return ' '.join(pg.locator('main').inner_text().split())
    def check(W, ok, what):
        if not ok: errs.append(f'{W}: {what}')

    def go(pg, again=None):
        if again: pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(500)
        pg.goto(BASE + '/app/#/profile/work'); pg.wait_for_timeout(900)
    def row(pg, address): return pg.locator('.worklist > div', has=pg.locator('.worktop b', has_text=address)).first
    def edit(pg, address): row(pg, address).locator('.worktop + button').click(); pg.wait_for_timeout(300)
    def save(pg): pg.locator('.worklist form button[type=submit]').click(); pg.wait_for_timeout(500)
    def shot(pg, W, name): pg.screenshot(path=f'/tmp/k/profilework-{name}-{W}.png')
    def nothing_else(W, pg, what, updates=0):
        made = [(w['table'], w['op']) for w in pg.evaluate('window.__writes || []') if w['table'] in ('businesses', 'business_members', 'work_emails', 'profiles', 'profile_private')]
        check(W, made == [('work_emails', 'update')] * updates and not pg.locator('dialog[open]').count(), f'{what}: also wrote {made}')
    # a business with no logo, as drawn: two letters on grey, in the rows and under the box; a logo and the envelope stay on white
    MARK = "l => { const s = getComputedStyle(l), i = l.querySelector('img'); return [i ? 'img' : l.querySelector('svg') ? 'svg' : l.textContent, s.backgroundColor, s.width, s.height, s.fontSize, s.color]; }"
    def mark(l): return l.evaluate(MARK)
    GREY = lambda two: [two, 'rgb(243, 243, 243)', '32px', '32px', '11px', 'rgb(17, 17, 17)']
    for W in widths:
        m = mock(); T = m['tables']; T['businesses'] += [{'id': 'b3', 'name': 'Harbour Lights', 'handle': 'lights', 'logo_path': 'b/00000000-0000-4000-8000-0000000000b3/x.png'}, {'id': 'b4', 'name': 'Harbour Lights Wellington', 'handle': 'lights_w', 'parent_id': 'b3'}]
        T['work_emails'] += [{'id': 'w3', 'profile_id': 'u1', 'email': 'tim@lights.com', 'title': None, 'business_id': 'b3', 'position': 1}, {'id': 'w4', 'profile_id': 'u1', 'email': 'tim@typed.com', 'title': None, 'business_id': None, 'business_typed': 'Nobody Yet', 'position': 2},
                             {'id': 'w5', 'profile_id': 'u1', 'email': 'tim@wellington.com', 'title': None, 'business_id': 'b4', 'position': 3}]
        ctx, pg, dialogs = open_ctx(W, m); go(pg)
        got = {a: mark(row(pg, a).locator('.logo')) for a in ('tim@old.com', 'tim@waiting.com', 'tim@lights.com', 'tim@typed.com', 'tim@wellington.com')}
        check(W, got['tim@old.com'] == got['tim@waiting.com'] == GREY('OL'), f'no logo, in a row: {got}')
        check(W, [got[a][:2] for a in ('tim@lights.com', 'tim@typed.com', 'tim@wellington.com')] == [[x, 'rgb(255, 255, 255)'] for x in ('img', 'svg', 'img')], f'a logo, an envelope, or the main business’s logo: {got}')
        shot(pg, W, 'nologo'); edit(pg, 'tim@old.com'); pg.locator('main input[name=business]').fill('Harbour Sound'); pg.wait_for_timeout(300)
        o = pg.locator('.bizopt', has_text='Harbour Sound Studios').locator('.logo')
        check(W, o.count() == 1 and mark(o) == GREY('HS') and mark(pg.locator('.bizopt .logo').last)[:2] == ['svg', 'rgb(255, 255, 255)'], f"no logo, under the box: {[mark(x) for x in pg.locator('.bizopt .logo').all()]}")
        shot(pg, W, 'nologo-typed'); ctx.close()

        # 0. Profile: the waiting address shows as waiting, and leads to the work emails page; it's not a face
        ctx, pg, dialogs = open_ctx(W, mock())
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        txt = text(pg)
        tag = pg.locator('#ways .wayline', has_text='tim@waiting.com').locator('a[href="#/profile/work"]')
        check(W, tag.count() == 1 and tag.inner_text() == 'Waiting for you to confirm', f'profile: no waiting line: {txt[:400]!r}')
        pg.screenshot(path=f'/tmp/k/workemail_profile{W}.png')
        pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(900)
        faces = pg.locator('.facetabs').inner_text() if pg.locator('.facetabs').count() else ''
        check(W, 'tim@waiting.com' not in faces, f'a waiting address is a card face: {faces!r}')
        ctx.close()

        # 1. The page: a row each, the words as drawn; a waiting one has its box, Send it again (and the day's limit) and Undo
        ctx, pg, dialogs = open_ctx(W, mock())
        go(pg)
        txt = text(pg)
        check(W, 'Work emails Add one for each work address. Each gets its own card. ' in txt, f'page: the heading and its line: {txt[:300]!r}')
        check(W, row(pg, 'tim@old.com').inner_text().split('\n')[-3:] == ['tim@old.com', 'Old Label · Head of sync', 'Edit'], f"page: the row: {row(pg, 'tim@old.com').inner_text()!r}")
        check(W, 'tim@waiting.com Old Label · Booker Waiting for you to confirm It’s waiting to be confirmed. Open the link we emailed on a device where you’re signed in. It gets its own card once it is. Send it again Undo + Add a work email' in txt, f'page: the waiting one: {txt!r}')
        check(W, pg.locator('.workitem:not(.editsec) button').count() == 0, 'page: a waiting address can be edited')
        shot(pg, W, 'wait')
        pg.locator('.workwait button', has_text='Send it again').click(); pg.wait_for_timeout(400)
        check(W, rpcs(pg, 'work_email_send') == [{'p_request': 'req-a'}], f'send again: {rpcs(pg, "work_email_send")}')
        check(W, 'Sent. Check that inbox for the link.' in text(pg), 'send again: no "sent" line')
        check(W, 'Check that inbox. We’ve sent a link to tim@waiting.com. It gets its own card once you press it. Open it on a device where you’re signed in.' in text(pg), 'send again: the box does not say a link went')
        shot(pg, W, 'waitsent')
        pg.reload(); pg.wait_for_timeout(900)
        check(W, SENT not in text(pg) and 'inbox' not in text(pg), f'after a reload it says a link was sent: {text(pg)!r}')
        pg.evaluate('window.__MOCK.workLimit = true')
        pg.locator('.workwait button', has_text='Send it again').click(); pg.wait_for_timeout(400)
        check(W, "That's enough emails for today. Try again tomorrow." in text(pg), 'send again over the limit: no limit line')
        check(W, SENT not in text(pg) and 'inbox' not in text(pg), 'send again over the limit: it says a link was sent')
        pg.evaluate("window.__rpcFailIf = n => n === 'work_email_withdraw'")
        pg.locator('.workwait button', has_text='Undo').click(); pg.wait_for_timeout(600)
        check(W, 'tim@waiting.com' in text(pg) and pg.locator('.workwait .notsaved').is_visible(), 'undo that failed: the row went, or nothing is said')
        pg.evaluate('window.__rpcFailIf = null')
        pg.locator('.workwait button', has_text='Undo').click(); pg.wait_for_timeout(600)
        check(W, 'tim@waiting.com' not in text(pg) and rpcs(pg, 'work_email_withdraw')[-1] == {'p_request': 'req-a'}, 'undo: the waiting address is still there')
        check(W, pg.evaluate('document.activeElement.id') == 'work-add-btn', 'undo: the focus is lost')
        ctx.close()

        # 2. Adding: a name that isn't listed is kept as typed, no page is made and nothing is asked; nothing already here is sent again
        ctx, pg, dialogs = open_ctx(W, mock())
        go(pg); pg.locator('#work-add-btn').click(); pg.wait_for_timeout(200)
        check(W, pg.locator('.workwait button:enabled, .worktop + button:enabled').count() == 0, 'adding: another button can still be pressed')
        check(W, pg.locator('#work-add label.f > span:first-child').all_inner_texts() == ['WORK EMAIL', 'BUSINESS (OPTIONAL)', 'YOUR ROLE THERE'], f"adding: labels {pg.locator('#work-add label.f > span:first-child').all_inner_texts()}")
        check(W, 'Not on the list? Type the name. It shows on your card just as you typed it.' in pg.locator('#work-add').inner_text(), 'adding: the line under the business')
        pg.locator('#work-add button[type=submit]').click(); pg.wait_for_timeout(200)
        check(W, pg.locator('#work-add .fielderr').all_inner_texts() == ['That email doesn’t look right.'] and pg.evaluate("document.activeElement.name") == 'work_email' and not rpcs(pg, 'work_email_add'), 'adding: no address was not stopped')
        pg.locator('input[name=work_email]').fill('Tim@HarbourSounds.co.nz')
        pg.locator('input[name=business]').press_sequentially('Harbour Sounds')
        opts = pg.locator('.bizopt').all_inner_texts()
        check(W, [o.split('\n') for o in opts][-2:] == [['HS', 'Harbour Sound Studios', 'Auckland'], ['Use “Harbour Sounds”', 'Just the name, as you typed it']], f'adding: the list {opts}')
        check(W, 'Not on the list?' not in pg.locator('#work-add').inner_text(), 'adding: the line shows with the list open')
        shot(pg, W, 'typed')
        pg.locator('input[name=role]').fill('Head of sync'); pg.wait_for_timeout(150)
        check(W, not pg.locator('.bizbox:has(input[name=business]) .bizmenu').is_visible(), 'adding: the list stays open once you leave the box')
        pg.locator('input[name=business]').fill('Harbour Sounds ')   # the list is open as the button is pressed
        pg.locator('#work-add button[type=submit]').click(); pg.wait_for_timeout(700)
        check(W, rpcs(pg, 'work_email_add') == [{'p_email': 'tim@harboursounds.co.nz', 'p_business': None, 'p_title': 'Head of sync', 'p_position': 2, 'p_replaces': None}], f'adding: {rpcs(pg, "work_email_add")}')
        check(W, rpcs(pg, 'work_email_name_set') == [{'p_request': 'req-1', 'p_name': 'Harbour Sounds'}], f'adding: the name {rpcs(pg, "work_email_name_set")}')
        nothing_else(W, pg, 'adding')
        check(W, 'tim@harboursounds.co.nz Harbour Sounds · Head of sync Waiting for you to confirm Check that inbox. We’ve sent a link to tim@harboursounds.co.nz.' in text(pg), f'adding: not shown as waiting: {text(pg)!r}')
        check(W, pg.evaluate('document.activeElement.id') == 'work-req-1-wait', 'adding: the focus is not on what happens next')
        # a listed business is linked only when its row is picked, by key or by press, and its name is kept as the typed one too
        pg.locator('#work-add-btn').click(); pg.wait_for_timeout(200)
        pg.locator('input[name=work_email]').fill('tim@studios.com')
        box = pg.locator('input[name=business]'); box.press_sequentially('harbour'); box.press('ArrowUp'); box.press('ArrowUp')
        at = pg.evaluate("document.getElementById(document.querySelector('input[name=business]').getAttribute('aria-activedescendant')).innerText")
        box.press('Enter')
        check(W, at.startswith('HS\nHarbour Sound Studios') and box.input_value() == 'Harbour Sound Studios' and box.get_attribute('aria-expanded') == 'false', f'picking by key: {at!r} {box.input_value()!r}')
        box.press('Escape'); pg.evaluate('window.__MOCK.workLimit = true')
        pg.locator('#work-add button[type=submit]').click(); pg.wait_for_timeout(700)
        check(W, rpcs(pg, 'work_email_add')[-1]['p_business'] == 'b2' and rpcs(pg, 'work_email_name_set')[-1]['p_name'] == 'Harbour Sound Studios', f'picking: {rpcs(pg, "work_email_add")[-1]} {rpcs(pg, "work_email_name_set")[-1]}')
        check(W, 'We’ve sent a link to tim@studios.com' not in text(pg) and "That's enough emails for today" in text(pg), 'over the limit: it says a link was sent')
        check(W, 'tim@studios.com Harbour Sound Studios Waiting for you to confirm It’s waiting to be confirmed.' in text(pg), f'over the limit: {text(pg)!r}')
        # the stub starts afresh on a reload, so the page is told what the database has by then
        left = pg.evaluate('window.__MOCK.tables.work_email_requests'); ctx.close()
        m = mock(); m['tables']['work_email_requests'] = left; ctx, pg, dialogs = open_ctx(W, m); go(pg)
        check(W, 'tim@studios.com' in text(pg) and SENT not in text(pg) and 'inbox' not in text(pg) and pg.locator('.workwait button:enabled', has_text='Send it again').count() == 3, f'over the limit, after a reload: {text(pg)!r}')
        ctx.close()

        # 3. Editing: only what changed is sent, for that address alone; the add box is away and the card's words are there
        ctx, pg, dialogs = open_ctx(W, two())
        go(pg); edit(pg, 'tim@old.com')
        check(W, not pg.locator('#work-add').is_visible() and row(pg, 'bookings@old.com').locator('button').is_disabled(), 'editing: something else can be opened')
        body = ' '.join(pg.locator('.worklist form').inner_text().split())
        check(W, body.startswith('tim@old.com Change the address BUSINESS (OPTIONAL)') and body.endswith('Your card’s link and code stay the same. Cancel Save Remove this email This card goes. Anyone with its link or code sees your personal card instead.'), f'editing: {body!r}')
        shot(pg, W, 'edit')
        save(pg); check(W, not writes(pg, 'work_emails', 'update') and not pg.locator('.worklist form').count(), f"nothing changed: {writes(pg, 'work_emails', 'update')}")
        # its role was changed on another page meanwhile: the form reads it as it is now
        pg.evaluate("window.__MOCK.tables.work_emails.forEach(w => { w.title = 'Director'; })")
        edit(pg, 'tim@old.com')
        check(W, pg.locator('input[name=role]').input_value() == 'Director', 'editing: an old role is shown')
        pg.locator('input[name=business]').fill('Old Labels'); pg.locator('.bizopt').last.click()
        save(pg)
        check(W, writes(pg, 'work_emails', 'update') == [{'business_id': None, 'business_typed': 'Old Labels'}], f"a new name: {writes(pg, 'work_emails', 'update')}")
        check(W, row(pg, 'tim@old.com').locator('.logo svg').count() == 1 and 'Old Labels · Director' in row(pg, 'tim@old.com').inner_text(), 'a new name: no envelope, or not the name')
        edit(pg, 'tim@old.com'); pg.locator('input[name=role]').fill(' Biz builder '); save(pg)
        check(W, writes(pg, 'work_emails', 'update')[1:] == [{'title': 'Biz builder'}], f"a new role: {writes(pg, 'work_emails', 'update')}")
        check(W, row(pg, 'bookings@old.com').inner_text().split('\n')[-2] == 'Old Label · Director', 'the other email at that business changed')
        nothing_else(W, pg, 'editing', updates=2)
        shot(pg, W, 'nopage')
        # a save that fails three times stays open with what was typed; leaving asks first. With a page linked the role goes by its own call
        edit(pg, 'bookings@old.com'); pg.locator('input[name=role]').fill('Bookings')
        pg.evaluate("window.__rpcFailIf = n => n === 'role_business_set'"); n = len(writes(pg, 'work_emails', 'update')); save(pg)
        check(W, pg.locator('input[name=role]').input_value() == 'Bookings' and pg.locator('.worklist form .notsaved').is_visible() and rpcs(pg, 'role_business_set') == [{'p_business': 'b1', 'p_words': 'Bookings'}] * 3 and len(writes(pg, 'work_emails', 'update')) == n, 'a save that failed: closed, silent or not tried again')
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(300)
        check(W, len(dialogs) == 1 and pg.url.endswith('#/profile/work'), f'leaving with something typed: {dialogs}')
        pg.evaluate("window.__rpcFailIf = null"); save(pg)
        check(W, 'Old Label · Bookings' in text(pg), 'saving again after a failure')
        ctx.close()

        # 3b. Changing an address: the card, its link and its code stay, and so does the old address until the new one is confirmed
        m = two(); m['tables']['work_emails'][0].update(business_id=None, business_typed='Old Label')
        ctx, pg, dialogs = open_ctx(W, m)
        go(pg); edit(pg, 'tim@old.com'); form = pg.locator('.worklist form')
        check(W, form.locator('input[name=work_email]').count() == 0, 'changing: the address is a box before it is asked for')
        form.locator('button', has_text='Change the address').click(); box = form.locator('input[name=work_email]')
        check(W, box.input_value() == 'tim@old.com' and pg.evaluate('document.activeElement.name') == 'work_email' and form.locator('button', has_text='Change the address').count() == 0, 'changing: the box is not ready to type in')
        words = ' '.join(form.inner_text().split())
        check(W, 'tim@old.com stays on your card until you confirm the new one.' in words and words.count('Your card’s link and code stay the same.') == 1, f'changing: the words {words!r}')
        shot(pg, W, 'change')
        save(pg); check(W, not rpcs(pg, 'work_email_add') and not form.count(), 'the same address: something was sent')
        def move(address, frm='tim@old.com'):
            edit(pg, frm); form.locator('button', has_text='Change the address').click(); box.fill(address)
        move('nonsense'); save(pg)
        check(W, form.locator('.fielderr').all_inner_texts() == ['That email doesn’t look right.'], 'a bad address was not stopped')
        box.fill('Bookings@old.com'); save(pg)
        check(W, form.locator('.fielderr').all_inner_texts() == ['That’s already one of your work emails.'] and not rpcs(pg, 'work_email_add'), 'an address that is on another card was not stopped')
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(300)
        check(W, len(dialogs) == 1 and pg.url.endswith('#/profile/work'), f'leaving with a new address typed: {dialogs}')
        # its role changes too: that saves now, for that row alone, and the address waits; no answer to the first press sends one email
        box.fill(' Tim@New-Old.com '); pg.locator('input[name=role]').fill('Director')
        pg.evaluate("window.__rpcFailIf = n => n === 'work_email_name_set'"); save(pg); pg.wait_for_timeout(300)
        check(W, form.locator('.notsaved').is_visible() and box.input_value().strip() == 'Tim@New-Old.com', 'a change that failed: closed or silent')
        pg.evaluate('window.__rpcFailIf = null'); save(pg); pg.wait_for_timeout(300)
        check(W, rpcs(pg, 'work_email_add') == [{'p_email': 'tim@new-old.com', 'p_business': None, 'p_title': 'Director', 'p_position': 0, 'p_replaces': 'w1'}], f"changing: {rpcs(pg, 'work_email_add')}")
        check(W, writes(pg, 'work_emails', 'update') == [{'title': 'Director'}], f"changing: also wrote {writes(pg, 'work_emails', 'update')}")
        nothing_else(W, pg, 'changing', updates=1)
        check(W, not writes(pg, 'work_emails', 'delete') and row(pg, 'bookings@old.com').inner_text().split('\n')[-2] == 'Old Label · Head of sync', 'changing: another email was touched')
        waiting = 'tim@new-old.com Old Label · Director Waiting for you to confirm '
        check(W, waiting + 'Check that inbox. We’ve sent a link to tim@new-old.com. It takes the place of tim@old.com once you press it. Your card’s link and code stay the same. Open it on a device where you’re signed in.' in text(pg)
              and row(pg, 'tim@old.com').inner_text().split('\n')[-3:] == ['tim@old.com', 'Old Label · Director', 'Edit'] and 'own card once' not in text(pg), f'changing: {text(pg)!r}')
        check(W, (pg.evaluate('document.activeElement.id') or '').endswith('-wait'), 'changing: the focus is not on what happens next')
        shot(pg, W, 'changewait')
        left = pg.evaluate('window.__MOCK.tables'); ctx.close()
        # found waiting, as one made before today is: what it does, and nothing about an email. Undo leaves the old address
        ctx, pg, dialogs = open_ctx(W, dict(mock(), tables=left)); go(pg)
        check(W, waiting + 'It’s waiting to be confirmed. Once it is, it takes the place of tim@old.com. Your card’s link and code stay the same. Send it again Undo' in text(pg) and SENT not in text(pg), f'a change found waiting: {text(pg)!r}')
        shot(pg, W, 'changefound')
        pg.evaluate("window.__rpcFailIf = n => n === 'work_email_add'"); form = pg.locator('.worklist form'); box = form.locator('input[name=work_email]')
        move('third@old.com', 'bookings@old.com'); pg.locator('input[name=role]').fill('Booker'); save(pg); pg.wait_for_timeout(900)
        form.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(400)
        check(W, 'bookings@old.com Old Label · Booker' in text(pg), f'the role saved but the address not, then Cancel: {text(pg)!r}')
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.workwait button', has_text='Undo').click(); pg.wait_for_timeout(500)
        check(W, 'tim@new-old.com' not in text(pg) and 'tim@old.com' in text(pg) and not writes(pg, 'work_emails', 'delete'), 'undo a change: the work email went too')
        ctx.close()
        # confirmed: the same row, so the same card, with the new address
        ctx, pg, dialogs = open_ctx(W, dict(mock(), tables=left)); pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(1000)
        pg.evaluate("location.hash = '#/profile/work'"); pg.wait_for_timeout(900)
        check(W, [(w['id'], w['email']) for w in pg.evaluate('window.__MOCK.tables.work_emails')][0] == ('w1', 'tim@new-old.com') and 'tim@old.com' not in text(pg) and not pg.locator('.workwait').count(), f'a change confirmed: {text(pg)!r}')
        ctx.close()
        # the work email it would replace is removed first: it gets its own card then, and says so
        ctx, pg, dialogs = open_ctx(W, dict(mock(), tables=left)); go(pg); edit(pg, 'tim@old.com')
        pg.evaluate("window.__MOCK.tables.work_email_requests.forEach(r => { r.replaces = null; })")
        pg.locator('button', has_text='Remove this email').click(); pg.locator('dialog[open] .danger').click(); pg.wait_for_timeout(700)
        check(W, waiting + 'It’s waiting to be confirmed. Open the link we emailed on a device where you’re signed in. It gets its own card once it is.' in text(pg), f'its old one removed: {text(pg)!r}')
        ctx.close()

        # 4. Removing: asked once, by name, the safe button first and only the last one red
        ctx, pg, dialogs = open_ctx(W, two())
        go(pg); edit(pg, 'tim@old.com'); pg.locator('input[name=role]').fill('half typed')
        pg.locator('button', has_text='Remove this email').click(); pg.wait_for_timeout(300)
        d = pg.locator('dialog[open]')
        check(W, ' '.join(d.inner_text().split()) == 'Remove this email? tim@old.com This card goes. Anyone with its link or code sees your personal card instead. If you add it again later, it gets a new link and a new code. Keep it Remove this email', f'removing: {d.inner_text()!r}')
        check(W, pg.evaluate("document.activeElement.textContent") == 'Keep it' and d.locator('.danger').all_inner_texts() == ['Remove this email'], 'removing: the focus, or which button is red')
        shot(pg, W, 'remove')
        d.locator('button', has_text='Keep it').click(); pg.wait_for_timeout(200)
        check(W, not writes(pg, 'work_emails', 'delete') and pg.locator('input[name=role]').input_value() == 'half typed', 'keeping it: gone, or what was typed is')
        pg.locator('button', has_text='Remove this email').click(); d.locator('.danger').click(); pg.wait_for_timeout(700)
        check(W, writes(pg, 'work_emails', 'delete') == [{'id': 'w1'}] and 'tim@old.com' not in text(pg) and 'bookings@old.com' in text(pg), f"removed: {writes(pg, 'work_emails', 'delete')} {text(pg)!r}")
        check(W, not dialogs, f'removing: browser pop-up {dialogs}')
        ctx.close()

        # 5. A page with the same name: asked under that row, one page at a time, the member's own city first
        m = mock(); m['tables']['work_email_requests'][0].update(business_id=None, business_typed='Harbour Sounds')
        m['tables']['work_emails'] = [{'id': 'w1', 'profile_id': 'u1', 'email': 'tim@harboursounds.co.nz', 'title': 'Head of sync', 'business_id': None, 'business_typed': 'harbour sounds', 'said_no_to': ['b9'], 'position': 0}]
        m['tables']['businesses'] += [{'id': 'b3', 'name': 'Harbour Sounds', 'handle': 'hs_lima', 'city': 'Lima'}, {'id': 'b4', 'name': 'Harbour Sounds ', 'handle': 'hs', 'city': 'Auckland'}, {'id': 'b9', 'name': 'Harbour Sounds', 'handle': 'hs9', 'city': 'Auckland'}]
        ctx, pg, dialogs = open_ctx(W, m)
        go(pg); ask = pg.locator('.workask')
        words = lambda: [' '.join(x.split()) for x in ask.all_inner_texts()]
        check(W, words() == ['There’s a page called Harbour Sounds Auckland. Is it where you work? Yes, link it No, it’s a different one'], f'same name: {words()}')
        shot(pg, W, 'link')
        ask.locator('button', has_text='No, it').click(); pg.wait_for_timeout(700)
        check(W, writes(pg, 'work_emails', 'update') == [{'said_no_to': ['b9', 'b4']}] and len(words()) == 1 and 'Lima' in words()[0], f"no: {writes(pg, 'work_emails', 'update')} {words()}")
        edit(pg, 'tim@harboursounds.co.nz'); check(W, not ask.is_visible(), 'editing: the question is still there')
        pg.locator('.worklist form button', has_text='Cancel').click(); pg.wait_for_timeout(200)
        pg.evaluate("window.__tableFail = { work_emails: true }"); ask.locator('button', has_text='Yes').click(); pg.wait_for_timeout(600)
        check(W, ask.locator('.notsaved').is_visible(), 'yes that failed: nothing said')
        pg.evaluate("window.__tableFail = {}"); ask.locator('button', has_text='Yes').click(); pg.wait_for_timeout(700)
        check(W, writes(pg, 'work_emails', 'update')[-1] == {'business_id': 'b3', 'business_typed': 'Harbour Sounds'} and not words(), f"yes: {writes(pg, 'work_emails', 'update')[-1]}")
        check(W, not writes(pg, 'business_members', 'insert') and row(pg, 'tim@harboursounds.co.nz').locator('.logo svg').count() == 0, 'yes: on the team, or no logo')
        go(pg, 'again'); check(W, not words(), 'asked again on the next visit')
        ctx.close()

        # 6. The connection: a load that failed is never "none"; an add whose answer was lost sends one email; a link opened
        # before the name was saved leaves the name on the work email itself; a name that failed is sent again without another email
        ctx, pg, dialogs = open_ctx(W, mock())
        pg.add_init_script("window.__tableFail = { work_emails: true }")
        go(pg)
        check(W, "Couldn’t" in text(pg).replace("'", '’') and pg.locator('#work-add').count() == 0, f'a load that failed: {text(pg)!r}')
        pg.evaluate("window.__tableFail = {}"); pg.locator('main button', has_text='Try again').click(); pg.wait_for_timeout(600)
        check(W, 'tim@old.com' in text(pg), 'try again: still nothing')
        def add(address, name):
            pg.locator('#work-add-btn').click(); pg.wait_for_timeout(200)
            pg.locator('input[name=work_email]').fill(address); pg.locator('input[name=business]').fill(name)
            pg.locator('#work-add button[type=submit]').click()
        pg.evaluate("window.__hold = { work_email_add: 1 }"); add('tim@lost.com', 'Lost'); pg.wait_for_timeout(2000)
        check(W, len(rpcs(pg, 'work_email_add')) == 1 and 'tim@lost.com Lost Waiting for you to confirm It’s waiting to be confirmed.' in text(pg) and SENT not in text(pg) and rpcs(pg, 'work_email_name_set')[-1]['p_name'] == 'Lost', f'a lost answer: {rpcs(pg, "work_email_add")}')
        pg.evaluate("window.__rpcFailIf = n => n === 'work_email_name_set'"); add('tim@half.com', 'Half'); pg.wait_for_timeout(700)
        check(W, pg.locator('#work-add .notsaved').is_visible() and pg.locator('input[name=business]').input_value() == 'Half', 'a name that failed: closed or silent')
        pg.evaluate("""window.__rpcFailIf = null; const T = window.__MOCK.tables, r = T.work_email_requests.find(x => x.email === 'tim@half.com');
          r.confirmed_at = 'now'; T.work_emails.push({ id: 'w-half', profile_id: 'u1', email: 'tim@half.com', title: null, business_id: null, business_typed: null, position: 3 })""")
        pg.locator('#work-add button[type=submit]').click(); pg.wait_for_timeout(900)
        check(W, len(rpcs(pg, 'work_email_add')) == 2 and writes(pg, 'work_emails', 'update') == [{'business_typed': 'Half'}], f"a name after the link was opened: {len(rpcs(pg, 'work_email_add'))} {writes(pg, 'work_emails', 'update')}")
        check(W, row(pg, 'tim@half.com').inner_text().split('\n')[-3:] == ['tim@half.com', 'Half', 'Edit'], 'a name after the link was opened: not shown')
        ctx.close()

        # 6b. When the address went but its name didn't, Cancel shows it waiting: added, and changed
        ctx, pg, dialogs = open_ctx(W, two()); go(pg); pg.evaluate("window.__rpcFailIf = n => n === 'work_email_name_set'")
        add('tim@half.com', 'Half'); pg.wait_for_timeout(700)
        pg.evaluate("window.__hold = { work_emails: true, work_email_requests: true }")   # said at once, not only when the page has read it again
        pg.locator('#work-add button', has_text='Cancel').click(); pg.wait_for_timeout(300)
        check(W, 'tim@half.com Waiting for you to confirm Check that inbox. We’ve sent a link to tim@half.com.' in text(pg), f'added, its name failed, then Cancel: {text(pg)!r}')
        pg.evaluate("window.__release('work_emails'); window.__release('work_email_requests')"); pg.wait_for_timeout(400)
        edit(pg, 'tim@old.com'); pg.locator('.workmove button').click(); pg.locator('input[name=work_email]').fill('tim@moved.com'); save(pg); pg.wait_for_timeout(300)
        check(W, pg.locator('.worklist form .notsaved').is_visible(), 'changed, its name failed: nothing said')
        pg.locator('.worklist form button', has_text='Cancel').click(); pg.wait_for_timeout(300)
        check(W, 'tim@moved.com Old Label · Head of sync Waiting for you to confirm' in text(pg) and 'It takes the place of tim@old.com' in text(pg), f'changed, its name failed, then Cancel: {text(pg)!r}')
        check(W, not dialogs, f'Cancel asked something: {dialogs}'); ctx.close()

        # 6c. An address that's already confirmed is refused, and nothing on it changes: known here, or confirmed since on another page
        ctx, pg, dialogs = open_ctx(W, two()); go(pg)
        def refused(what):
            check(W, pg.locator('#work-add .fielderr').all_inner_texts() == ['That’s already one of your work emails.'], f'{what}: not refused')
            made = [(w['table'], w['op']) for w in pg.evaluate('window.__writes || []') if w['table'].startswith('work_email')]
            check(W, not made and not rpcs(pg, 'work_email_name_set'), f'{what}: wrote {made}')
        add('Tim@Old.com', 'Typed Co'); pg.wait_for_timeout(500); refused('adding one already there')
        pg.evaluate("window.__MOCK.tables.work_emails.push({ id: 'w9', profile_id: 'u1', email: 'tim@else.com', title: 'Kept', business_id: 'b2', business_typed: null, position: 4 })")
        pg.locator('input[name=work_email]').fill('tim@else.com'); pg.locator('input[name=role]').fill('Other'); pg.locator('#work-add button[type=submit]').click(); pg.wait_for_timeout(500)
        refused('adding one confirmed on another page')
        pg.locator('#work-add button', has_text='Cancel').click(); pg.wait_for_timeout(500)
        check(W, 'tim@else.com Harbour Sound Studios · Kept' in text(pg), f'and Cancel shows it: {text(pg)!r}'); ctx.close()

        # 6d. The same business typed again is no change: the page stays linked. Picking "Just the name" is one
        ctx, pg, dialogs = open_ctx(W, two()); go(pg); edit(pg, 'tim@old.com')
        biz_box = pg.locator('input[name=business]'); biz_box.press('End'); biz_box.type('x'); biz_box.press('Backspace')
        pg.locator('input[name=role]').fill('Director'); save(pg)
        check(W, rpcs(pg, 'role_business_set') == [{'p_business': 'b1', 'p_words': 'Director'}] and not writes(pg, 'work_emails', 'update') and row(pg, 'tim@old.com').locator('.logo svg').count() == 0, f"a letter typed and taken away: {writes(pg, 'work_emails', 'update')}")
        edit(pg, 'tim@old.com'); biz_box.press('End'); biz_box.type('x'); biz_box.press('Backspace'); pg.locator('.bizopt').last.click(); save(pg)
        check(W, writes(pg, 'work_emails', 'update') == [{'business_id': None, 'business_typed': 'Old Label'}], f"just the name, picked: {writes(pg, 'work_emails', 'update')}"); ctx.close()

        # 6e. Another member signs in here while a save has no answer: nothing is sent as them, tried again, or said to them
        INTO = "window.__MOCK.session = { user: { id: 'u9', email: 'ann@post.example' } }; window.__authCb('SIGNED_IN', window.__MOCK.session);"
        OUT = "window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"
        def ready_add(pg):
            pg.locator('#work-add-btn').click(); pg.wait_for_timeout(200); pg.locator('input[name=work_email]').fill('tim@lost.com'); pg.locator('input[name=business]').fill('Lost')
        def ready_edit(pg): edit(pg, 'tim@old.com'); pg.locator('input[name=role]').fill('Boss'); pg.locator('.workmove button').click(); pg.locator('input[name=work_email]').fill('tim@moved.com')
        def ready_gone(pg): edit(pg, 'tim@old.com'); pg.locator('button', has_text='Remove this email').click(); pg.wait_for_timeout(300)
        submit = lambda pg: pg.locator('.worklist form button[type=submit]').click()
        button = lambda words: lambda pg: pg.locator('.worklist button', has_text=words).first.click()
        sent = lambda pg: [c['fn'] for c in pg.evaluate('window.__rpcs || []') if c['fn'].startswith(('work_email', 'role_'))] + [w['op'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'work_emails']
        for what, hold, ready, press, once in (
                ('adding', 'work_email_add', ready_add, submit, ['work_email_add']),
                ('the name of an added one', 'work_email_name_set', ready_add, submit, ['work_email_add', 'work_email_name_set']),
                ('changing a role and an address', 'role_business_set', ready_edit, submit, ['role_business_set']),
                ('removing', 'work_emails', ready_gone, lambda pg: pg.locator('dialog[open] .danger').click(), ['delete']),
                ('undo', 'work_email_withdraw', None, button('Undo'), ['work_email_withdraw']),
                ('send it again', 'work_email_send', None, button('Send it again'), ['work_email_send']),
                ('linking a page', 'work_emails', None, button('Yes, link it'), ['update']),
                ('saying no to a page', 'work_emails', None, button('No, it’s'), [])):
            for how, js in (('another member', INTO), ('signed out, then another member', OUT + INTO)):
                m = mock(); m['tables']['work_emails'][0].update(business_typed='Harbour Sound Studios')
                if ready is None: m['tables']['work_emails'][0].update(business_id=None)
                ctx, pg, dialogs = open_ctx(W, m); go(pg)
                if ready: ready(pg)
                pg.evaluate("n => { window.__hold = { [n]: true }; }", hold); press(pg); pg.wait_for_timeout(120)
                pg.evaluate(js + "window.__hold = {};"); pg.wait_for_timeout(1500)
                check(W, sent(pg) == once, f'{what}, {how}: sent {sent(pg)}')
                check(W, not pg.locator('.flash, dialog[open]').count() and not pg.locator('.notsaved:visible').count(), f'{what}, {how}: something was said')
                ctx.close()

        # 7. Nobody has one yet: the box to add the first is open. In Japanese and Spanish nothing runs off the side
        m = mock(); m['tables'].update(work_emails=[], work_email_requests=[])
        ctx, pg, dialogs = open_ctx(W, m); go(pg)
        check(W, pg.locator('input[name=work_email]').count() == 1, 'none yet: the box to add one is closed'); ctx.close()
        for lang in ('ja', 'es-419'):
            m = two(); m['tables']['profiles'] = [dict(me, locale=lang)]
            ctx, pg, dialogs = open_ctx(W, m); pg.add_init_script(f"localStorage.setItem('fs_lang', '{lang}')"); go(pg)
            pg.locator('.worktop + button').first.click(); pg.wait_for_timeout(300)
            pg.locator('.workmove button').click()
            check(W, pg.evaluate('document.documentElement.scrollWidth - innerWidth') <= 0, f'{lang}: runs off the side'); shot(pg, W, 'edit-' + lang)
            if lang != 'ja': check(W, 'negocio (opcional)' in text(pg).lower() and 'empresa (opcional)' not in text(pg).lower(), f'es-419: the Business box is not “Negocio (opcional)”: {text(pg)[:200]!r}')
            check(W, pg.locator('input[name=role]').first.get_attribute('maxlength') == '60', 'a role can be longer than 60')
            ctx.close()

        # 8. Another member's page: a business with no page is its name in plain words, with the role; no link and no logo
        m = mock(); m['tables']['profiles'] = [me, {'id': 'u2', 'handle': 'nell', 'first_name': 'Nell', 'last_name': 'Park', 'about': {}, 'interests': []}]
        m['rpc']['member_work'] = [{'id': 'f1', 'business_id': None, 'name': 'Harbour Sounds', 'handle': None, 'logo_path': None, 'title': 'Head of sync'}, {'id': 'f2', 'business_id': None, 'name': None, 'handle': None, 'logo_path': None, 'title': None}]
        ctx, pg, dialogs = open_ctx(W, m); pg.goto(BASE + '/app/#/m/nell'); pg.wait_for_timeout(1200)
        lines = pg.locator('.phead .prole')
        check(W, lines.count() == 1 and 'Harbour Sounds' in lines.inner_text() and 'Head of sync' in lines.inner_text() and lines.locator('a, .logo').count() == 0, f'another member: {lines.all_inner_texts()}')
        lines.first.scroll_into_view_if_needed(); shot(pg, W, 'member')
        ctx.close()

        # 9. The first-time form: the same box, no question and no page made
        m = mock(); m['tables'].update(profiles=[], work_emails=[], work_email_requests=[])
        ctx, pg, dialogs = open_ctx(W, m); pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(900)
        pg.locator('input[name=first_name]').fill('Tim'); pg.locator('input[name=handle]').fill('timbern')
        pg.locator('button', has_text='Add a work email').click()
        pg.locator('.workrow input[type=email]').fill('tim@night.com'); pg.locator('.workrow input[name=business]').press_sequentially('Night Shift')
        check(W, pg.locator('.bizopt').last.inner_text().split('\n')[0] == 'Use “Night Shift”', 'first time: no list'); shot(pg, W, 'first')
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(1000)
        check(W, [a['p_email'] for a in rpcs(pg, 'work_email_add')] == ['tim@night.com'] and rpcs(pg, 'work_email_name_set')[0]['p_name'] == 'Night Shift' and not writes(pg, 'businesses', 'insert')
              and not pg.locator('dialog[open]').count() and pg.locator('a', has_text='See my card').count() == 1, f'first time: {rpcs(pg, "work_email_add")} {text(pg)[:200]!r}')
        ctx.close()

        # 9b. Another member signs in while the first-time form is saving: nothing of the first one's is saved as them
        m = mock(); m['tables'].update(profiles=[], work_emails=[], work_email_requests=[])
        ctx, pg, dialogs = open_ctx(W, m); pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(900)
        pg.locator('input[name=first_name]').fill('Tim'); pg.locator('input[name=handle]').fill('timbern')
        pg.locator('button', has_text='Add a work email').click(); pg.locator('.workrow input[type=email]').fill('tim@night.com')
        pg.evaluate("window.__hold = { work_email_add: true }"); pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(300)
        pg.evaluate(INTO + "window.__hold = {};"); pg.wait_for_timeout(1500)
        check(W, len(rpcs(pg, 'work_email_add')) == 1 and not writes(pg, 'profile_private', 'upsert') and not pg.locator('.flash').count(), f"first time, another member: {rpcs(pg, 'work_email_add')} {writes(pg, 'profile_private', 'upsert')}")
        ctx.close()
        # and between two tries of a confirmation link: it isn't opened as them
        ctx, pg, dialogs = open_ctx(W, mock()); pg.add_init_script("window.__rpcFailIf = f => f === 'work_email_confirm'")
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); wait_until(pg, "(window.__rpcs || []).some(c => c.fn === 'work_email_confirm')")
        pg.evaluate(INTO); pg.wait_for_timeout(3000)
        check(W, len(rpcs(pg, 'work_email_confirm')) == 1, f"a link, another member: {len(rpcs(pg, 'work_email_confirm'))}")
        ctx.close()

        # 10. The link, signed in: confirmed
        ctx, pg, dialogs = open_ctx(W, mock())
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(1200)
        txt = text(pg)
        check(W, 'Work email confirmed' in txt and 'tim@waiting.com is now on your profile and your cards.' in txt, f'confirm: {txt[:300]!r}')
        check(W, rpcs(pg, 'work_email_confirm') == [{'p_token': TOKEN}], f'confirm call: {rpcs(pg, "work_email_confirm")}')
        pg.screenshot(path=f'/tmp/k/workemail_confirmed{W}.png')
        ctx.close()
        # dead, for whatever reason: one plain screen
        ctx, pg, dialogs = open_ctx(W, mock(workConfirm={'status': 'dead'}))
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(1200)
        txt = text(pg)
        check(W, "This link doesn't work any more" in txt and 'Send a new link from your profile.' in txt and 'tim@' not in txt, f'dead link: {txt[:300]!r}')
        pg.screenshot(path=f'/tmp/k/workemail_dead{W}.png')
        ctx.close()
        # a failing connection is tried again, then says it couldn't connect, never "doesn't work"
        ctx, pg, dialogs = open_ctx(W, mock())
        pg.add_init_script("window.__rpcFailIf = n => n === 'work_email_confirm'")
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(6000)
        txt = text(pg)
        check(W, "Couldn't connect" in txt and "doesn't work" not in txt and len(rpcs(pg, 'work_email_confirm')) == 3, f'no connection: {txt[:200]!r} {len(rpcs(pg, "work_email_confirm"))}')
        ctx.close()
        # signed out: sign in first, and the link is kept for after
        ctx, pg, dialogs = open_ctx(W, mock(signed_in=False))
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(900)
        kept = pg.evaluate("localStorage.getItem('fs_return')") or ''
        check(W, pg.locator('input[type=email]').count() >= 1 and ('#/work-email/' + TOKEN) in kept, f'signed out: no sign-in, or the link not kept: {kept!r}')
        check(W, not rpcs(pg, 'work_email_confirm'), 'signed out: confirm called')
        ctx.close()
    b.close()
print('errors:', errs)
