# Profile editing (ticket 01): adding a business mid-edit keeps you on the edit screen with what
# you'd typed, and the "unsaved changes" warning only shows when something really is unsaved.
# What's wrong with a box (new-look 76): the words show under that box, which takes the focus, on the edit form and
# the first-time form, and go when the form is sent again.
# Usage: python3 tools/profile_edit_check.py [390|1280]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[]}
biz = {'id':'b1','name':'Old Label','handle':'old_label'}
nell = {'id':'u2','handle':'nell','first_name':'Nell','last_name':'','about':{},'locale':'en','interests':[]}
W_EN = json.load(open('docs/app/i18n/en.json'))
# LinkedIn addresses that aren't whole web addresses (new-look 79)
BAD_LINKS = [('with no https://', 'linkedin.com/in/x'), ('that is only https://', 'https://')]
# a space inside gets its own words, and wins over the ones above (new-look 87)
SPACED = [('with a space in it', 'https://linkedin.com/in/a b'), ('with a tab in it', 'https://linkedin.com/in/a\tb'),
          ('with a space and no https://', 'linkedin.com/in/a b'), ('with a space, that is not a web page', 'mailto:a b')]
def mock(profile):
    return {'session':{'user':{'id':'u1'}},
            'tables':{'profiles':[me, nell] if profile else [nell],'profile_private':[],'businesses':[biz],'business_members':[],
                      'work_emails':[{'id':'w1','profile_id':'u1','email':'tim@old.com','title':None,'business_id':'b1','position':0}] if profile else []},
            'rpc':{'am_i_admin':False,'am_i_approved':True,'my_signup':None,'my_card_token':'t'}}
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
errs = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_ctx(W, profile):
        ctx = b.new_context(viewport={'width':W,'height':800})
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock(profile)) + "; window.__sent = 0; addEventListener('submit', () => { window.__sent++; }, true)")
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        pg.clock.install()   # so the test can jump past the save bar's timers
        dialogs = []
        def on_dialog(d): dialogs.append(d.message); d.dismiss()
        pg.on('dialog', on_dialog)
        return ctx, pg, dialogs
    def writes(pg, table, op): return [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and w['op'] == op]
    # a new work email goes through work_email_add (ticket 51), in the shape the old inserts were checked in
    def added(pg): return [{'email': c['args'].get('p_email'), 'business_id': c['args'].get('p_business')}
                           for c in pg.evaluate('window.__rpcs || []') if c['fn'] == 'work_email_add']
    def check(W, ok, what):
        if not ok: errs.append(f'{W}: {what}')

    # '' when these words, and no others, are right under this box in red, the box outlined and focused, both in sight
    # (not under the save bar), a screen reader told, and the form has no line for errors at its foot
    def under(pg, name, words):
        return pg.evaluate("""([name, words]) => { const i = document.querySelector('main form input[name=' + name + ']'), no = [];
          if (!i) return 'the form is gone';
          const box = i.closest('.at') || i, e = box.nextElementSibling, red = 'rgb(185, 28, 28)', form = i.form;
          if (form.querySelector(':scope > p.error')) no.push('a foot line: ' + form.querySelector(':scope > p.error').textContent);
          if (document.activeElement !== i) no.push('focus');
          const said = [...form.querySelectorAll('.fielderr')].map(x => x.textContent).filter(Boolean);
          if (said.length !== 1 || said[0] !== words) no.push('words in the form: ' + JSON.stringify(said));
          if (!e || !e.matches('.fielderr')) return no.concat('nothing under the box').join(', ');
          if (e.textContent !== words) no.push('words: ' + e.textContent);
          const a = box.getBoundingClientRect(), b = e.getBoundingClientRect();
          if (b.top < a.bottom - 1 || b.top > a.bottom + 12) no.push('place');
          if (getComputedStyle(e).color !== red) no.push('colour');
          if (i.getAttribute('aria-invalid') !== 'true' || form.querySelectorAll('[aria-invalid]').length !== 1) no.push('aria-invalid');
          if (!(i.getAttribute('aria-describedby') || '').split(' ').includes(e.id)) no.push('aria-describedby');
          const seen = (r, el) => { const at = document.elementFromPoint(r.left + r.width / 2, r.top + r.height / 2); return !!at && (el.contains(at) || at.contains(el) && !!at.closest('form')); };
          if (!seen(a, box) || !seen(b, e)) no.push('out of sight');
          return no.join(', '); }""", [name, words])
    def wrong(W, pg, what, name, value, words):
        """Type this, send the form: these words show under that box. The handle box has no browser rule of its own
        (it went on 27 Dec), so our words are what a member sees there."""
        box = pg.locator(f'main form input[name={name}]')
        box.fill('')
        box.fill(value) if '\t' in value else box.press_sequentially(value)   # typed, a tab would leave the box
        n, sent = len(writes(pg, 'profile_private', 'upsert')), pg.evaluate('window.__sent')
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(500)
        # words left from the try before are not an answer to this one: the form itself must have been sent
        check(W, pg.evaluate('window.__sent') == sent + 1, f"{what}: the browser's own rule stopped the form")
        said = under(pg, name, words)
        check(W, said == '', f'{what}: {said}')
        check(W, box.count() == 1 and box.input_value() == value, f'{what}: what was typed is gone')
        check(W, len(writes(pg, 'profile_private', 'upsert')) == n, f'{what}: the save went on')
    def wrong_link(W, pg, what, value, key='profile.linkedin_web'):
        """The same for the LinkedIn box, which has no browser rule either (new-look 79); the profile isn't written at all."""
        sent = lambda: [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles']
        n = len(sent())
        wrong(W, pg, what, 'linkedin', value, W_EN[key])
        check(W, len(sent()) == n, f'{what}: the profile was written: {sent()[n:]}')

    for W in widths:
        # 1. Adding a business mid-edit: stay on the edit screen, keep what was typed
        ctx, pg, dialogs = open_ctx(W, True)
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        pg.locator('main a[href="#/profile/edit"]').first.click(); pg.wait_for_timeout(900)
        check(W, not pg.locator('.savebar').is_visible(), 'save bar showed before anything changed')
        pg.locator('input[name=city]').fill('Tokyo')
        pg.locator('button', has_text='Add a work email').click(); pg.wait_for_timeout(200)
        row = pg.locator('.workrow').nth(1)
        row.locator('input[type=email]').fill('tim@acme.com')
        row.locator('input[list]').fill('Acme Records')
        row.locator('input[list]').press('Tab'); pg.wait_for_timeout(200)
        offer = row.locator('.bizoffer')
        check(W, offer.is_visible(), 'no offer to make the new business page')
        check(W, 'Acme Records' in (offer.inner_text() if offer.count() else ''), 'offer does not name the business')
        if offer.count(): offer.locator('button').click()
        pg.wait_for_timeout(600)
        made = writes(pg, 'businesses', 'insert')
        check(W, len(made) == 1 and made[0].get('name') == 'Acme Records' and made[0].get('created_by') == 'u1', f'business not made right: {made}')
        check(W, pg.url.endswith('#/profile/edit'), f'left the edit screen: {pg.url}')
        check(W, pg.locator('input[name=city]').input_value() == 'Tokyo', 'city typed before adding the business was lost')
        check(W, row.locator('input[type=email]').input_value() == 'tim@acme.com', 'work email typed before adding the business was lost')
        check(W, row.locator('input[list]').input_value() == 'Acme Records', 'business name lost')
        check(W, not offer.is_visible(), 'offer still showing after the page was made')
        check(W, pg.locator('.savebar').is_visible(), 'save bar hid although the profile is still unsaved')
        check(W, not dialogs, f'browser pop-up used: {dialogs}')
        # the profile is saved only now, linked to the new business, without asking again
        pg.locator('.savebar .btn', has_text='Save').click(); pg.wait_for_timeout(900)
        bid = pg.evaluate("(window.__MOCK.tables.businesses.find(b => b.name === 'Acme Records') || {}).id")
        we = added(pg)
        check(W, any(w.get('email') == 'tim@acme.com' and w.get('business_id') == bid for w in we), f'work email not linked to the new business: {we}')
        check(W, len(writes(pg, 'businesses', 'insert')) == 1, 'business made twice')
        check(W, pg.url.endswith('#/profile'), f'save did not go to the profile: {pg.url}')
        check(W, not dialogs, f'warning or pop-up on saving: {dialogs}')
        # 2. From the saved profile, nothing changed: opening Edit or a business shows no warning,
        # however long the save took
        pg.clock.fast_forward(10000); pg.wait_for_timeout(200)
        pg.locator('main a[href="#/profile/edit"]').first.click(); pg.wait_for_timeout(900)
        check(W, pg.url.endswith('#/profile/edit'), 'Edit did not open')
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        pg.locator('main a[href="#/b/old_label"]').first.click(); pg.wait_for_timeout(900)
        check(W, '#/b/old_label' in pg.url, 'business did not open')
        check(W, not dialogs, f'warning with nothing changed: {dialogs}')
        # 3. The warning still shows when a field has changed and you try to leave
        pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(900)
        pg.locator('input[name=city]').fill('Osaka')
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(400)
        check(W, len(dialogs) == 1 and 'Leave without saving' in dialogs[0], f'no warning when leaving a changed form: {dialogs}')
        check(W, pg.url.endswith('#/profile/edit'), 'left the changed form after saying stay')
        ctx.close()

        # 5. Save pressed while "Make the page" is still waiting on the database: one business, not two
        ctx, pg, dialogs = open_ctx(W, True)
        pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(900)
        pg.evaluate("window.__slow = { businesses: 3000 }")
        pg.locator('button', has_text='Add a work email').click(); pg.wait_for_timeout(200)
        row = pg.locator('.workrow').nth(1)
        row.locator('input[type=email]').fill('tim@slow.com')
        row.locator('input[list]').fill('Slow Records'); row.locator('input[list]').press('Tab'); pg.wait_for_timeout(200)
        row.locator('.bizoffer button').click(); pg.wait_for_timeout(100)
        pg.locator('.savebar .btn', has_text='Save').click(); pg.wait_for_timeout(200)
        pg.clock.run_for(4000); pg.wait_for_timeout(900)
        made = writes(pg, 'businesses', 'insert')
        check(W, len(made) == 1, f'slow make then Save: {len(made)} businesses inserted, want 1')
        bid = pg.evaluate("(window.__MOCK.tables.businesses.find(b => b.name === 'Slow Records') || {}).id")
        we = added(pg)
        check(W, any(w.get('email') == 'tim@slow.com' and w.get('business_id') == bid for w in we), f'slow make then Save: work email not linked: {we}')
        check(W, not dialogs, f'slow make then Save: pop-up shown: {dialogs}')
        ctx.close()

        # 6. Change the name after the offer shows, then click "Make the page" straight away: the click
        # still counts, and makes the page under the new name
        ctx, pg, dialogs = open_ctx(W, True)
        pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(900)
        pg.locator('button', has_text='Add a work email').click(); pg.wait_for_timeout(200)
        row = pg.locator('.workrow').nth(1)
        row.locator('input[list]').fill('Acme'); row.locator('input[list]').press('Tab'); pg.wait_for_timeout(200)
        row.locator('input[list]').fill('Acme Two')
        row.locator('.bizoffer button').click(); pg.wait_for_timeout(600)
        made = writes(pg, 'businesses', 'insert')
        check(W, [m.get('name') for m in made] == ['Acme Two'], f'click after renaming: inserted {[m.get("name") for m in made]}, want [Acme Two]')
        check(W, not row.locator('.bizoffer').is_visible(), 'click after renaming: offer still showing')
        ctx.close()

        # 7. Save with a business name nobody made a page for: an app dialog asks, saying what counts as a business;
        # Cancel saves without one; OK makes it, and it's in the menu at once
        for answer in ('Cancel', 'Make the page'):
            ctx, pg, dialogs = open_ctx(W, True)
            pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(900)
            pg.locator('button', has_text='Add a work email').click(); pg.wait_for_timeout(200)
            row = pg.locator('.workrow').nth(1)
            row.locator('input[type=email]').fill('tim@night.com')
            row.locator('input[list]').fill('Night Shift')
            pg.locator('.savebar .btn', has_text='Save').click(); pg.wait_for_timeout(500)
            d = pg.locator('dialog.bizmakedlg[open]')
            txt = ' '.join(d.inner_text().split()) if d.count() else ''
            check(W, 'There\'s no business page called "Night Shift" yet.' in txt and 'A business is anything you do under a name' in txt,
                  f'save with a new business name: no app dialog with what counts: {txt!r}')
            if d.count(): d.locator('button', has_text=answer).click()
            pg.wait_for_timeout(900)
            made = writes(pg, 'businesses', 'insert')
            we = [w for w in added(pg) if w.get('email') == 'tim@night.com']
            if answer == 'Cancel':
                check(W, not made and len(we) == 1 and we[0].get('business_id') is None, f'Cancel: {made} {we}')
            else:
                bid = pg.evaluate("(window.__MOCK.tables.businesses.find(b => b.name === 'Night Shift') || {}).id")
                check(W, len(made) == 1 and len(we) == 1 and we[0].get('business_id') == bid, f'OK: {made} {we}')
                if W <= 700: pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(400)
                nav = pg.locator('#side .navbiz').inner_text() if pg.locator('#side .navbiz').count() else ''
                check(W, 'Night Shift' in nav, f'the new business is not in the menu at once: {nav!r}')
            check(W, not dialogs, f'save with a new business name: browser pop-up: {dialogs}')
            ctx.close()

        # 8. What's wrong shows under its box (new-look 76): each of the four, the last one's words gone as the form is sent
        # again, then a save that works. The handle box has no browser rule of its own (Tim, 27 Dec), so ours is what shows.
        ctx, pg, dialogs = open_ctx(W, True)
        pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(900)
        wrong(W, pg, 'edit, a handle with other characters', 'handle', 'tim bern!', W_EN['profile.handle_invalid'])
        pg.screenshot(path=f'/tmp/k/profile_wrong_handle{W}.png')
        pg.locator('input[name=handle]').fill('timbern')
        for k, name in (('instagram', 'ch_instagram'), ('telegram', 'ch_telegram')):   # under its box, without the channel's name
            wrong(W, pg, f'edit, a phone number for {k}', name, '+81 90 1234 5678', W_EN['profile.phone_rejected'])
            if k == 'telegram': pg.screenshot(path=f'/tmp/k/profile_wrong_phone{W}.png')
            pg.locator(f'input[name={name}]').fill('')
        wrong_link(W, pg, 'edit, a LinkedIn address that is not a web page', 'mailto:tim@old.com')
        for what, value in BAD_LINKS: wrong_link(W, pg, f'edit, a LinkedIn address {what}', value)
        for what, value in SPACED: wrong_link(W, pg, f'edit, a LinkedIn address {what}', value, 'profile.linkedin_space')
        pg.screenshot(path=f'/tmp/k/profile_wrong_linkedin{W}.png')
        # a whole address saves and the words go; back to the form for the rest
        link = pg.locator('input[name=linkedin]')
        check(W, link.get_attribute('inputmode') == 'url', "the LinkedIn box doesn't ask for the web-address keyboard")
        link.fill(''); link.press_sequentially('https://www.linkedin.com/in/x')
        pg.evaluate("window.__form = document.querySelector('main form')")   # kept, to read once the page has moved on
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(900)
        check(W, [w.get('linkedin') for w in writes(pg, 'profiles', 'update')] == ['https://www.linkedin.com/in/x'], f"edit, a good LinkedIn address: saved {writes(pg, 'profiles', 'update')}")
        check(W, pg.url.endswith('#/profile'), f'edit, a good LinkedIn address: the save did not go through: {pg.url}')
        left = pg.evaluate("[...window.__form.querySelectorAll('.fielderr')].map(e => e.textContent).filter(Boolean).concat([...window.__form.querySelectorAll('[aria-invalid]')].map(e => e.name))")
        check(W, left == [], f'edit, a good LinkedIn address: still marked wrong: {left}')
        pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(900)
        wrong(W, pg, "edit, someone else's handle", 'handle', 'Nell', W_EN['profile.handle_taken'])
        wrong(W, pg, "edit, someone else's handle, sent again", 'handle', 'Nell', W_EN['profile.handle_taken'])
        pg.locator('input[name=handle]').fill('timbern2')
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(900)
        check(W, pg.url.endswith('#/profile'), f'edit, all put right: the save did not go through: {pg.url}')
        check(W, not dialogs, f'edit, what is wrong: pop-up: {dialogs}')
        ctx.close()
        # the first-time form is the same one, drawn without the menu
        ctx, pg, dialogs = open_ctx(W, False)
        pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(900)
        pg.locator('input[name=first_name]').fill('Tim')
        wrong(W, pg, 'first time, a handle with other characters', 'handle', 'tim bern!', W_EN['profile.handle_invalid'])
        pg.locator('input[name=handle]').fill('timbern')
        for what, value in BAD_LINKS: wrong_link(W, pg, f'first time, a LinkedIn address {what}', value)
        for what, value in SPACED: wrong_link(W, pg, f'first time, a LinkedIn address {what}', value, 'profile.linkedin_space')
        pg.locator('input[name=linkedin]').fill('')
        wrong(W, pg, "first time, someone else's handle", 'handle', 'nell', W_EN['profile.handle_taken'])
        pg.screenshot(path=f'/tmp/k/profile_wrong_first{W}.png')
        pg.locator('input[name=handle]').fill('timbern')
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(900)
        check(W, pg.locator('a', has_text='See my card').count() == 1, 'first time, put right: setup did not finish')
        ctx.close()

        # 4. First-time setup: after saving, the "you're set" screen and the profile don't warn
        ctx, pg, dialogs = open_ctx(W, False)
        pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(900)
        pg.locator('input[name=first_name]').fill('Tim')
        pg.locator('input[name=handle]').fill('timbern')
        pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(900)
        check(W, pg.locator('a', has_text='See my card').count() == 1, 'setup did not finish')
        pg.clock.fast_forward(10000); pg.wait_for_timeout(200)
        pg.locator('a', has_text='See my card').click(); pg.wait_for_timeout(900)
        pg.locator('main a[href="#/profile/edit"]').first.click(); pg.wait_for_timeout(900)
        check(W, pg.url.endswith('#/profile/edit'), 'Edit did not open after setup')
        check(W, not dialogs, f'warning after setup with nothing changed: {dialogs}')
        pg.screenshot(path=f'/tmp/k/profile_edit{W}.png')
        ctx.close()
    b.close()
print('errors:', errs)
