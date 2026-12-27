# The sign-in box (review-fixes 31): the captcha (Cloudflare Turnstile) and the words for an email that isn't a member's.
# Nothing reaches Cloudflare: the test answers the Turnstile script's address with a small fake window.turnstile, and sets
# the site key through the config.js route. The fake database's signInWithOtp records what it was sent (window.__otp) and
# has switches: window.__RL (rate limit), window.__noAccount (sign-ups refused), window.__captchaRequired (refuses a
# request with no captchaToken). verifyOtp records what it was sent in window.__verifies.
# Usage: python3 tools/signin_check.py [width]  (needs the local server on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
WORDS = {code: json.load(open(f'docs/app/i18n/{code}.json')) for code in ('en', 'ja', 'es-419')}
TS_LANG = {'en': 'en', 'ja': 'ja', 'es-419': 'es'}
KEY = '1x00000000000000000000AA'
CF = 'https://challenges.cloudflare.com/'
# The fake Turnstile. window.__tsMode: 'ok' (a token 50 ms after each render or reset), 'never' (no answer at all),
# 'error' (the widget reports an error). Each token is new: tok-<widget>-<n>.
FAKE_TS = r"""
(() => {
  const T = window.__ts = { renders: [], resets: [], removes: [] };
  let n = 0, k = 0; const live = {};
  const answer = id => { const o = live[id]; if (!o) return; const mode = window.__tsMode || 'ok';
    if (mode === 'ok') setTimeout(() => { if (live[id]) o.callback('tok-' + id + '-' + (++k)); }, 50);
    if (mode === 'error') setTimeout(() => { if (live[id] && o['error-callback']) o['error-callback']('110200'); }, 50); };
  window.turnstile = {
    render(el, o) { const id = 'w' + (++n); live[id] = o;
      T.renders.push({ id, sitekey: o.sitekey, language: o.language, size: o.size, theme: o.theme });
      const box = document.createElement('div'); box.className = 'fake-ts'; box.style.cssText = 'width:300px;height:65px;background:#eee';
      el.appendChild(box); answer(id); return id; },
    reset(id) { T.resets.push(id); answer(id); },
    remove(id) { T.removes.push(id); delete live[id]; },
    getResponse() { return undefined; }
  };
})();
"""
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail if not ok else '')
    if not ok: fails.append(name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_signin(key='', lang='en', mode='ok', block=False, flags=None):
        """The signed-out app on its sign-in screen. Returns (ctx, page, errors, cloudflare requests)."""
        c = b.new_context(viewport={'width': W, 'height': 900})
        init = {'session': None, 'tables': {}, 'rpc': {}}
        c.add_init_script('window.__MOCK=' + json.dumps(init) + ';window.__tsMode=' + json.dumps(mode) + ';'
                          + ''.join(f'window.{k}={json.dumps(v)};' for k, v in (flags or {}).items())
                          + 'try{localStorage.setItem("fs_locale",' + json.dumps(lang) + ')}catch(e){}')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        cfg = {'SUPABASE_URL': 'https://stub.supabase.co', 'SUPABASE_ANON_KEY': 'sb_publishable_test'}
        if key is not None: cfg['TURNSTILE_SITE_KEY'] = key
        c.route('**/config.js*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='window.FS_CONFIG=' + json.dumps(cfg) + ';'))
        cf = []
        c.on('request', lambda r: cf.append(r.url) if r.url.startswith(CF) else None)
        c.route(CF + '**', (lambda r: r.abort()) if block else (lambda r: r.fulfill(status=200, content_type='application/javascript', body=FAKE_TS)))
        pg = c.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.goto(BASE + '/app/'); pg.wait_for_timeout(800)
        return c, pg, errs, cf
    def send(pg, email='sam@example.com', wait=600):
        pg.locator('form.card input[type=email]').fill(email)
        pg.locator('form.card button[type=submit]').click(); pg.wait_for_timeout(wait)
    otp = lambda pg: pg.evaluate('window.__otp || []')
    verifies = lambda pg: pg.evaluate('window.__verifies || []')
    ts = lambda pg: pg.evaluate('window.__ts || null')
    # What's wrong shows under its box (fieldError in lib.js), never above the intro
    err_text = lambda pg: ' '.join(x for x in pg.locator('form.card .fielderr, form.card p.error').all_inner_texts() if x)
    EMAIL, CODE = 'form.card input[type=email]', 'form.card input[autocomplete=one-time-code]'
    def under(pg, sel, words):
        """These words are right under this box, in red, the box outlined, and a screen reader is told; '' means ok."""
        return pg.evaluate("""([sel, words]) => { const i = document.querySelector(sel), e = i && i.nextElementSibling, no = [];
          if (!e || !e.matches('.fielderr')) return 'nothing under the box';
          if (e.textContent !== words) no.push('words: ' + e.textContent);
          const a = i.getBoundingClientRect(), b = e.getBoundingClientRect(), c = getComputedStyle(i), red = 'rgb(185, 28, 28)';
          if (b.top < a.bottom - 1 || b.top > a.bottom + 12) no.push('place');
          if (getComputedStyle(e).color !== red) no.push('colour');
          if (c.outlineStyle !== 'solid' || c.outlineColor !== red) no.push('outline');
          if (i.getAttribute('aria-invalid') !== 'true') no.push('aria-invalid');
          if (!(i.getAttribute('aria-describedby') || '').split(' ').includes(e.id)) no.push('aria-describedby');
          if (e.getAttribute('role') !== 'alert') no.push('live region');
          const n = document.getElementById(i.getAttribute('aria-labelledby')); if (!n || n.textContent.includes(words)) no.push('name');
          return no.join(', '); }""", [sel, words])
    def clean(pg, sel):
        """Nothing wrong with this box: no words, no outline, nothing said."""
        return pg.evaluate("""sel => { const i = document.querySelector(sel); return !!i && !i.hasAttribute('aria-invalid') && !i.hasAttribute('aria-describedby')
          && getComputedStyle(i).outlineStyle === 'none' && ![...document.querySelectorAll('form.card .fielderr')].some(e => e.textContent); }""", sel)
    def tok(call): return ((call or {}).get('options') or {}).get('captchaToken')
    def fits(pg):
        """The widget sits inside the form, and nothing in the form runs past the card or the screen."""
        return pg.evaluate("""() => { const f = document.querySelector('form.card'), r = f.getBoundingClientRect();
          const out = [...f.querySelectorAll('*')].filter(e => { const q = e.getBoundingClientRect(); return q.width && (q.right > r.right + 1 || q.left < r.left - 1); });
          return { ok: !out.length && r.right <= innerWidth && document.documentElement.scrollWidth <= innerWidth, out: out.map(e => e.className || e.tagName).slice(0, 5) }; }""")

    # A. No key (unset, and an empty string): no widget, nothing from Cloudflare, sign-in as before.
    for label, key in (('unset', None), ('empty', ''), ('spaces', '  ')):
        c, pg, errs, cf = open_signin(key=key)
        check(f'A {label}: the sign-in screen shows', pg.locator('form.card input[type=email]').count() == 1, pg.locator('main').inner_text()[:80])
        check(f'A {label}: no widget', pg.locator('form.card .captcha').count() == 0)
        send(pg)
        check(f'A {label}: the request goes, with no token', len(otp(pg)) == 1 and 'captchaToken' not in (otp(pg)[0].get('options') or {}), otp(pg))
        check(f'A {label}: the code step shows', pg.locator('input[autocomplete=one-time-code]').count() == 1)
        check(f'A {label}: nothing asked of Cloudflare', not cf and not ts(pg), cf)
        check(f'A {label}: no page errors', not errs, errs); c.close()

    # B. Key set, in each language: the widget shows in the email step in that language, fits the form, its token goes,
    # and the next request carries a new one.
    for lang in ('en', 'ja', 'es-419'):
        c, pg, errs, cf = open_signin(key=KEY, lang=lang)
        r = (ts(pg) or {}).get('renders') or []
        check(f'B {lang}: the script is loaded once, rendered explicitly', len(cf) == 1 and 'render=explicit' in cf[0], cf)
        check(f'B {lang}: one widget, with the key and the language', len(r) == 1 and r[0]['sitekey'] == KEY and r[0]['language'] == TS_LANG[lang], r)
        check(f'B {lang}: the widget sits in the email step, before the button',
              pg.evaluate("(() => { const w = document.querySelector('form.card .captcha'), btn = document.querySelector('form.card button[type=submit]'); return !!w && !!w.querySelector('.fake-ts') && !!(w.compareDocumentPosition(btn) & Node.DOCUMENT_POSITION_FOLLOWING); })()"))
        f = fits(pg); check(f'B {lang}: the form keeps its layout at {W}', f['ok'], f)
        pg.screenshot(path=f'/tmp/k/signin_{W}_{lang}.png', full_page=True)
        send(pg)
        first = tok(otp(pg)[0]) if otp(pg) else None
        check(f'B {lang}: the request carries the token', bool(first) and first.startswith('tok-'), otp(pg))
        check(f'B {lang}: the code step shows', pg.locator('input[autocomplete=one-time-code]').count() == 1)
        # a second request: back to the email step, a fresh widget, a new token
        pg.locator('form.card button.link').click(); pg.wait_for_timeout(400)
        send(pg)
        second = tok(otp(pg)[1]) if len(otp(pg)) > 1 else None
        check(f'B {lang}: a second request carries a new token', bool(second) and second != first, otp(pg))
        check(f'B {lang}: no page errors', not errs, errs); c.close()

    # Changing the language on the sign-in screen: a fresh widget in the new language, the old one removed.
    c, pg, errs, cf = open_signin(key=KEY)
    pg.locator('select.lang').select_option('ja'); pg.wait_for_timeout(800)
    t = ts(pg) or {}; r = t.get('renders') or []
    check('language change: a fresh widget in the new language, the old one removed', len(r) == 2 and r[1]['language'] == 'ja'
          and t.get('removes') == [r[0]['id']] and pg.locator('form.card .captcha .fake-ts').count() == 1, t)
    check('language change: the script is not loaded again', len(cf) == 1, cf)
    check('language change: no page errors', not errs, errs); c.close()

    # C. The widget never answers: the request still goes after the wait (8 s), without a token. The script blocked: at once.
    c, pg, errs, cf = open_signin(key=KEY, mode='never')
    send(pg, wait=2000)
    check('C never: nothing sent while waiting for the widget', len(otp(pg)) == 0, otp(pg))
    check('C never: the button waits, disabled', pg.locator('form.card button[type=submit]').is_disabled())
    pg.wait_for_timeout(7000)
    check('C never: after the wait the request goes without a token', len(otp(pg)) == 1 and not tok(otp(pg)[0]), otp(pg))
    check('C never: the code step shows', pg.locator('input[autocomplete=one-time-code]').count() == 1)
    check('C never: no page errors', not errs, errs); c.close()
    c, pg, errs, cf = open_signin(key=KEY, block=True)
    check('C blocked: the form still shows', pg.locator('form.card input[type=email]').count() == 1)
    send(pg, wait=1000)
    check('C blocked: the request goes without a token, without waiting', len(otp(pg)) == 1 and not tok(otp(pg)[0]), otp(pg))
    check('C blocked: no page errors', not errs, errs); c.close()
    c, pg, errs, cf = open_signin(key=KEY, mode='error')
    send(pg, wait=1000)
    check('C error: the request goes without a token, without waiting', len(otp(pg)) == 1 and not tok(otp(pg)[0]), otp(pg))
    check('C error: no page errors', not errs, errs); c.close()

    # D. What the server says. Captcha refused: its words and a fresh widget, whose token gets through.
    for lang in ('en', 'ja', 'es-419'):
        c, pg, errs, cf = open_signin(key=KEY, lang=lang, mode='error', flags={'__captchaRequired': True})
        send(pg, wait=1000)
        check(f'D {lang} captcha: the captcha words', err_text(pg) == WORDS[lang]['signin.captcha_failed'], err_text(pg))
        check(f'D {lang} captcha: still on the email step, the email kept', pg.locator('form.card input[type=email]').input_value() == 'sam@example.com')
        check(f'D {lang} captcha: under the box, outlined and announced', under(pg, EMAIL, WORDS[lang]['signin.captcha_failed']) == '', under(pg, EMAIL, WORDS[lang]['signin.captcha_failed']))
        pg.evaluate("window.__tsMode = 'ok'")
        r = (ts(pg) or {}).get('renders') or []
        check(f'D {lang} captcha: a fresh widget', len(r) == 2 and pg.locator('form.card .captcha .fake-ts').count() == 1, r)
        pg.wait_for_timeout(300)  # (the fresh widget rendered while the mode was 'error'; a reset brings a token)
        pg.evaluate("turnstile.reset(window.__ts.renders.at(-1).id)"); pg.wait_for_timeout(300)
        pg.locator('form.card button[type=submit]').click(); pg.wait_for_timeout(600)
        check(f'D {lang} captcha: with a token it goes through', len(otp(pg)) == 2 and tok(otp(pg)[1]) and pg.locator('input[autocomplete=one-time-code]').count() == 1, otp(pg))
        check(f'D {lang} captcha: no page errors', not errs, errs); c.close()
        # no such member
        c, pg, errs, cf = open_signin(key='', lang=lang, flags={'__noAccount': True})
        send(pg)
        check(f'D {lang} no account: its own words', err_text(pg) == WORDS[lang]['signin.no_account'], err_text(pg))
        check(f'D {lang} no account: under the box, outlined and announced', under(pg, EMAIL, WORDS[lang]['signin.no_account']) == '', under(pg, EMAIL, WORDS[lang]['signin.no_account']))
        check(f'D {lang} no account: the email kept', pg.locator(EMAIL).input_value() == 'sam@example.com')
        pg.screenshot(path=f'/tmp/k/signin_wrong_{W}_{lang}.png', full_page=True)
        check(f'D {lang} no account: no general error', pg.locator('.flash.bad').count() == 0)
        check(f'D {lang} no account: the join link is still under the button', pg.locator('form.card a[href="../join.html"]').count() == 1)
        # the spelling is fixed and the email goes: "Use a different email" must not bring the old words back
        pg.evaluate('window.__noAccount = false'); send(pg)
        pg.locator('form.card button.link').click(); pg.wait_for_timeout(300)
        check(f'D {lang} no account: gone after a send that worked', err_text(pg) == '' and pg.locator('form.card input[type=email]').count() == 1, err_text(pg))
        check(f'D {lang} no account: the box is clean again, the email kept', clean(pg, EMAIL) and pg.locator(EMAIL).input_value() == 'sam@example.com')
        c.close()
    # rate limit keeps its words, and wins over both
    for label, flags, key in (('alone', {'__RL': True}, ''), ('over no account', {'__RL': True, '__noAccount': True}, ''),
                              ('over captcha', {'__RL': True, '__captchaRequired': True}, KEY)):
        c, pg, errs, cf = open_signin(key=key, mode='error' if key else 'ok', flags=flags)
        send(pg, wait=1000)
        check(f'D rate limit {label}: the too-many words', err_text(pg) == WORDS['en']['signin.too_many'], err_text(pg))
        c.close()

    # E. The look (new-look 03a): the shared signed-out header, the drawn words, and the centred box on both steps
    def look(pg):
        return pg.evaluate("""() => { const q = s => document.querySelector(s), r = e => e.getBoundingClientRect(), f = r(q('form.card')), btn = r(q('form.card button[type=submit]')), i = r(q('form.card .f input'));
          return { heads: document.querySelectorAll('header.pubtop').length, left: f.left, right: innerWidth - f.right, width: f.width, gap: f.top - r(q('header')).bottom,
                   btn: Math.abs(btn.width - i.width) < 1, wide: document.documentElement.scrollWidth > innerWidth }; }""")
    def looks_right(pg, tag):
        l = look(pg)
        check(f'{tag}: one header, the shared one, with no Sign out', l['heads'] == 1 and pg.locator('header').count() == 1 and pg.locator('header button').count() == 0, l)
        check(f'{tag}: the box is ' + ('560 wide, centred' if W >= 600 else 'the width of the phone, less its margins'),
              abs(l['left'] - l['right']) <= 1 and (l['width'] == 560 if W >= 600 else l['left'] == 16), l)
        check(f'{tag}: the button is as wide as the box above it, nothing too wide', l['btn'] and not l['wide'] and fits(pg)['ok'], (l, fits(pg)))
    for lang in ('en', 'ja', 'es-419'):
        w = WORDS[lang]
        c, pg, errs, cf = open_signin(lang=lang)
        form = lambda: pg.locator('form.card').inner_text()
        check(f'E {lang}: sign in, the words', pg.locator('form.card h1').inner_text() == w['signin.heading'] and all(w[k] in form() for k in ('signin.intro', 'signin.email', 'signin.button', 'signin.notmember', 'signin.join')), form())
        check(f'E {lang}: sign in keeps the help link, Terms and Privacy', pg.locator('form.card a[href="#/help/getting-started"], form.card a[href="../terms.html"], form.card a[href="../privacy.html"]').count() == 3)
        looks_right(pg, f'E {lang} sign in')
        send(pg)
        check(f'E {lang}: the code step, the words', pg.locator('form.card h1').inner_text() == w['signin.code_heading'] and all(w[k] in form() for k in ('signin.sent', 'signin.code_label', 'signin.code_button', 'signin.other_email')), form())
        looks_right(pg, f'E {lang} code')
        # a code that doesn't work (the fake database refuses them all)
        check(f'E {lang}: the code box starts clean', clean(pg, CODE))
        pg.locator(CODE).fill('482913'); pg.locator('form.card button[type=submit]').click(); pg.wait_for_timeout(400)
        check(f'E {lang}: a wrong code, under the box, outlined and announced', under(pg, CODE, w['signin.code_bad']) == '', under(pg, CODE, w['signin.code_bad']))
        check(f'E {lang}: a wrong code is kept as typed', pg.locator(CODE).input_value() == '482913')
        pg.screenshot(path=f'/tmp/k/signin_code_{W}_{lang}.png', full_page=True)
        pg.locator('form.card button.link').click(); pg.wait_for_timeout(300)
        check(f'E {lang}: "Use a different email": the email step, clean, the email kept', clean(pg, EMAIL) and pg.locator(EMAIL).input_value() == 'sam@example.com')
        check(f'E {lang}: no page errors', not errs, errs); c.close()

    # A code typed or pasted with spaces: the email sends it as one run, but some people type it as two halves
    c, pg, errs, cf = open_signin()
    send(pg)
    for typed in ('482 913', ' 482913 ', '482913'):
        n = len(verifies(pg))
        pg.locator(CODE).fill(typed); pg.locator('form.card button[type=submit]').click(); pg.wait_for_timeout(400)
        check(f'a code typed as {typed!r} is sent as 482913', verifies(pg)[n:] == [{'email': 'sam@example.com', 'token': '482913', 'type': 'email'}], verifies(pg)[n:])
    check('the code box still asks for a one-time code on a number pad', pg.locator(CODE).get_attribute('inputmode') == 'numeric' and pg.locator(CODE).get_attribute('maxlength') == '10')
    check('codes with spaces: no page errors', not errs, errs); c.close()

    # The header's language menu, on both steps. The code step is drawn again for the same email, and no second email goes.
    c, pg, errs, cf = open_signin()
    pg.locator('header.pubtop select.lang').select_option('es-419'); pg.wait_for_timeout(600)
    check('language menu, email step: the new language', pg.locator('form.card h1').inner_text() == WORDS['es-419']['signin.heading'] and pg.locator('select.lang').input_value() == 'es-419')
    send(pg)
    check('language menu, code step: it is there', pg.locator(CODE).count() == 1 and pg.locator('header.pubtop select.lang').count() == 1)
    pg.locator('header.pubtop select.lang').select_option('ja'); pg.wait_for_timeout(600)
    check('language menu, code step: the new language', pg.locator('form.card h1').inner_text() == WORDS['ja']['signin.code_heading'] and pg.locator(CODE).count() == 1 and pg.locator(EMAIL).count() == 0 and pg.locator('select.lang').input_value() == 'ja', pg.locator('main').inner_text())
    check('language menu, code step: no second email', len(otp(pg)) == 1, otp(pg))
    looks_right(pg, 'language menu, code step')
    kept = lambda pg: pg.evaluate("[JSON.stringify(localStorage), JSON.stringify(sessionStorage), document.cookie, location.href, JSON.stringify(history.state)].filter(x => x && /sam(@|%40)/.test(x))")
    check('language menu, code step: the email is kept nowhere but memory', kept(pg) == [], kept(pg))
    def enter(pg, code='482913'):
        if pg.locator(CODE).count(): pg.locator(CODE).fill(code); pg.locator('form.card button[type=submit]').click(); pg.wait_for_timeout(400)
    enter(pg)
    check('language menu, code step: a code entered after it is checked against the same email', verifies(pg) == [{'email': 'sam@example.com', 'token': '482913', 'type': 'email'}], verifies(pg))
    check('language menu, code step: a wrong code says so in the new language', pg.locator(CODE).count() == 1 and under(pg, CODE, WORDS['ja']['signin.code_bad']) == '', pg.locator('main').inner_text())
    if pg.locator('form.card button.link').count(): pg.locator('form.card button.link').click(); pg.wait_for_timeout(300)
    check('language menu, then "Use a different email": the email step, the email still in its box', pg.locator(EMAIL).count() == 1 and pg.locator(EMAIL).input_value() == 'sam@example.com')
    pg.locator('header.pubtop select.lang').select_option('en'); pg.wait_for_timeout(600)
    check('"Use a different email", then the language menu: still the email step', pg.locator('form.card h1').inner_text() == WORDS['en']['signin.heading'] and pg.locator(EMAIL).count() == 1)
    send(pg, 'kit@example.com')
    pg.locator('header.pubtop select.lang').select_option('ja'); pg.wait_for_timeout(600); enter(pg)
    check('a different email, then the language menu: the code is checked against the new one', [v['email'] for v in verifies(pg)][1:] == ['kit@example.com'] and len(otp(pg)) == 2, (verifies(pg), otp(pg)))
    check('language menu: no page errors', not errs, errs); c.close()

    # With the captcha on: the code step drawn again has no widget and asks for none
    c, pg, errs, cf = open_signin(key=KEY)
    send(pg); n = len(ts(pg)['renders'])
    pg.locator('header.pubtop select.lang').select_option('es-419'); pg.wait_for_timeout(800)
    check('language menu, code step, captcha on: the code step, no widget', pg.locator(CODE).count() == 1 and pg.locator('form.card .captcha').count() == 0 and len(ts(pg)['renders']) == n, ts(pg))
    check('language menu, code step, captcha on: no second email, no page errors', len(otp(pg)) == 1 and not errs, (otp(pg), errs)); c.close()

    # A finished sign-in forgets the email: after a sign-out, the next person at this browser starts at the email step
    c, pg, errs, cf = open_signin()
    send(pg)
    pg.locator('header.pubtop select.lang').select_option('ja'); pg.wait_for_timeout(600)
    check('finished sign-in: the code step was up after a language change', pg.locator(CODE).count() == 1)
    pg.evaluate("window.__MOCK.rpc.am_i_approved = false; window.__authCb('SIGNED_IN', { user: { id: 'u9', email: 'sam@example.com' } })"); pg.wait_for_timeout(800)
    check('finished sign-in: signed in', pg.locator('main h1').inner_text() == WORDS['ja']['waiting.heading'], pg.locator('body').inner_text()[:200])
    pg.evaluate("window.__authCb('SIGNED_OUT', null)"); pg.wait_for_timeout(800)
    check('finished sign-in, then a sign-out: the email step, empty', pg.locator(EMAIL).count() == 1 and pg.locator(EMAIL).input_value() == '' and pg.locator(CODE).count() == 0, pg.locator('main').inner_text())
    check('finished sign-in: no page errors', not errs, errs); c.close()

    # The words a page hands in (a link that has expired) stay above the intro: nothing is wrong with the box
    c, pg, errs, cf = open_signin()
    pg.evaluate("(w => { window.__fsNotice = w; location.hash = '#/contacts'; })(%s)" % json.dumps(WORDS['en']['signin.link_expired'])); pg.wait_for_timeout(600)
    check('a notice shows above the intro, the box clean', pg.locator('form.card h1 + p.error').all_inner_texts() == [WORDS['en']['signin.link_expired']] and clean(pg, EMAIL), pg.locator('main').inner_text())
    pg.evaluate('window.__noAccount = true'); send(pg)
    check('a refusal takes the notice away', err_text(pg) == WORDS['en']['signin.no_account'], err_text(pg))
    check('a notice: no page errors', not errs, errs); c.close()

    # fieldError() on its own, as other forms will use it: a box with a hint and a sign before it, and a box with no label
    c, pg, errs, cf = open_signin()
    r = pg.evaluate("""import([...document.scripts].map(s => s.src).find(s => /app\\.js/.test(s)).replace('app.js', 'lib.js')).then(({ h, field, fieldError }) => {
      const a = h('input', { value: 'kept' }), f = field('profile.handle', h('span', { class: 'at' }, '@', a), 'profile.handle_hint'), hint = f.querySelector('.hint').id, b = h('input');
      document.querySelector('main').append(f, h('div', { class: 'bare' }, b));
      const at = () => [a.getAttribute('aria-describedby'), a.getAttribute('aria-invalid'), f.querySelectorAll('.fielderr').length, a.value];
      fieldError(a); const never = at(); fieldError(a, 'One'); fieldError(a, 'Two'); const on = at(), e = f.querySelector('.fielderr');
      const place = e.previousElementSibling.className === 'at' && e.textContent === 'Two'; fieldError(a); const off = at(); fieldError(b, 'Three');
      return { hint, never, on, off, place, id: e.id, empty: e.textContent, bare: document.querySelector('.bare').innerHTML }; })""")
    check('fieldError: clearing a box that had nothing wrong does nothing', r['never'] == [r['hint'], None, 0, 'kept'], r)
    check('fieldError: one line, under what wraps the box, read before the hint', r['place'] and r['on'] == [r['id'] + ' ' + r['hint'], 'true', 1, 'kept'], r)
    check('fieldError: cleared, the hint stays', r['off'] == [r['hint'], None, 1, 'kept'] and r['empty'] == '', r)
    check('fieldError: works on a box with no label', 'Three' in r['bare'] and 'aria-invalid' in r['bare'], r)
    c.close()

    # Signed in with no profile yet: not approved, the waiting page; approved, the first-time form. Both under the same header, with Sign out.
    for ok in (False, True):
        c = b.new_context(viewport={'width': W, 'height': 900}); errs = []
        c.add_init_script('window.__MOCK=' + json.dumps({'session': {'user': {'id': 'u9', 'email': 'nell@example.test'}}, 'rpc': {'am_i_approved': ok, 'am_i_admin': False, 'my_signup': None},
                          'tables': {'profiles': [], 'profile_private': [], 'businesses': [], 'business_members': [], 'work_emails': []}}) + ';')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append(str(e))); pg.goto(BASE + '/app/'); pg.wait_for_timeout(1000)
        tag, h1 = ('first-time form', 'onboard.heading') if ok else ('waiting page', 'waiting.heading')
        check(f'{tag}: shows, under the shared header with Sign out', pg.locator('main h1').inner_text() == WORDS['en'][h1] and pg.locator('header.pubtop button').all_inner_texts() == ['Sign out'], pg.locator('body').inner_text()[:200])
        if ok: check(f'{tag}: the terms line and every box are there', pg.locator('main a[href="../terms.html"]').count() == 1 and pg.locator('form input[name=handle], form input[name=find_level]').count() == 4)
        check(f'{tag}: nothing too wide', pg.evaluate('document.documentElement.scrollWidth <= innerWidth'))
        pg.screenshot(path=f"/tmp/k/signin_{'first' if ok else 'waiting'}_{W}.png", full_page=True)
        check(f'{tag}: no page errors', not errs, errs); c.close()
    b.close()
print('errors:', fails)   # the last line check.sh reads: errors: [] when clean
raise SystemExit(1 if fails else 0)
