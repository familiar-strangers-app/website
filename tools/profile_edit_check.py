# What's wrong with a box (new-look 76): the words show under that box, which takes the focus, on the page for your name, in
# "Ways to reach me" and on the first-time form, and go when the form is sent again. The first-time form saves and leads to
# the profile, and nothing warns when nothing has changed. The sections themselves: profilepage_check.py.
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
        # 2. From the profile, nothing changed: opening the page for your name, or a business, shows no warning
        ctx, pg, dialogs = open_ctx(W, True)
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        pg.locator('#you-edit').click(); pg.wait_for_timeout(900)
        check(W, pg.url.endswith('#/profile/name'), 'Edit did not open')
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        pg.locator('main a[href="#/b/old_label"]:visible').first.click(); pg.wait_for_timeout(900)
        check(W, '#/b/old_label' in pg.url, 'business did not open')
        check(W, not dialogs, f'warning with nothing changed: {dialogs}')
        ctx.close()

        # 8. What's wrong shows under its box (new-look 76): each of the four, the last one's words gone as the form is sent
        # again, then a save that works. The handle box has no browser rule of its own (Tim, 27 Dec), so ours is what shows.
        ctx, pg, dialogs = open_ctx(W, True)
        pg.goto(BASE + '/app/#/profile/name'); pg.wait_for_timeout(900)
        wrong(W, pg, 'your name, a handle with other characters', 'handle', 'tim bern!', W_EN['profile.handle_invalid'])
        pg.screenshot(path=f'/tmp/k/profile_wrong_handle{W}.png')
        wrong(W, pg, "your name, someone else's handle", 'handle', 'Nell', W_EN['profile.handle_taken'])
        wrong(W, pg, "your name, someone else's handle, sent again", 'handle', 'Nell', W_EN['profile.handle_taken'])
        pg.locator('input[name=handle]').fill('timbern2')
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(900)
        check(W, pg.url.endswith('#/profile') and '@timbern2' in pg.locator('main').inner_text(), f'your name, put right: the save did not go through: {pg.url}')
        # the ways to reach you: usernames, and a whole web address for LinkedIn
        pg.locator('#ways-edit').click(); pg.wait_for_timeout(300); pg.get_by_role('button', name=W_EN['profile.add_way']).click()
        for k in ('instagram', 'telegram'):   # under its box, without the channel's name
            wrong(W, pg, f'ways, a phone number for {k}', k, '+81 90 1234 5678', W_EN['profile.phone_rejected'])
            if k == 'telegram': pg.screenshot(path=f'/tmp/k/profile_wrong_phone{W}.png')
            pg.locator(f'input[name={k}]').fill('')
        wrong_link(W, pg, 'ways, a LinkedIn address that is not a web page', 'mailto:tim@old.com')
        for what, value in [('that is another page', 'example.com/in/x'), BAD_LINKS[1]]: wrong_link(W, pg, f'ways, a LinkedIn address {what}', value)
        for what, value in SPACED: wrong_link(W, pg, f'ways, a LinkedIn address {what}', value, 'profile.linkedin_space')
        pg.screenshot(path=f'/tmp/k/profile_wrong_linkedin{W}.png')
        link = pg.locator('input[name=linkedin]')
        check(W, link.get_attribute('inputmode') == 'url', "the LinkedIn box doesn't ask for the web-address keyboard")
        link.fill(''); link.press_sequentially('https://www.linkedin.com/in/x')
        pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(900)
        check(W, writes(pg, 'profiles', 'update')[-1] == {'linkedin': 'https://www.linkedin.com/in/x'} and pg.locator('.editp').count() == 0, f"ways, a good LinkedIn address: saved {writes(pg, 'profiles', 'update')}")
        check(W, not dialogs, f'what is wrong: pop-up: {dialogs}')
        ctx.close()
        # the first-time form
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
        pg.locator('#you-edit').click(); pg.wait_for_timeout(900)
        check(W, pg.url.endswith('#/profile/name'), 'Edit did not open after setup')
        check(W, not dialogs, f'warning after setup with nothing changed: {dialogs}')
        pg.screenshot(path=f'/tmp/k/profile_edit{W}.png')
        ctx.close()
    b.close()
print('errors:', errs)
