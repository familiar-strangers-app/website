# A LinkedIn value that isn't a web address never becomes a link on the public card page (personal and business
# faces), and h() refuses to set an address that would run code, wherever it's used.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
CODE = '00000000-0000-4000-8000-00000000c0de'
FACE = '00000000-0000-4000-8000-0000000000f1'
BAD = ['javascript:alert(1)', ' JaVaScRiPt:alert(1)', 'java\tscript:alert(1)', '\x01javascript:alert(1)',
       'data:text/html,<script>alert(1)</script>', 'VBScript:msgbox(1)', 'linkedin.com/in/leo']
def card(linkedin, face=False):
    c = {'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'channels': {}, 'linkedin': linkedin}
    if face: c['face'] = {'id': FACE, 'name': 'Koze Music', 'handle': 'koze', 'logo_path': None, 'description': None}
    return c
def mock(c):
    return {'session': None, 'tables': {}, 'rpc': {'public_card': c}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m):
        c = b.new_context(viewport={'width': size, 'height': 900})
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        return c, pg
    links = lambda pg: pg.evaluate("[...document.querySelectorAll('a')].map(a => a.getAttribute('href') || '')")
    risky = lambda hrefs: [x for x in hrefs if not x or (':' in x.split('/')[0] and not x.lower().startswith(('https:', 'http:', 'mailto:')))]

    for face in (False, True):
        kind = 'business' if face else 'personal'
        url = f'{BASE}/app/card.html?h=leo&k={CODE}' + (f'&f={FACE}' if face else '')
        for bad in BAD:
            c, pg = ctx_for(mock(card(bad, face)))
            pg.goto(url); pg.wait_for_timeout(900)
            txt = pg.locator('main').inner_text()
            hrefs = links(pg)
            check(f'{kind} card: {bad!r} is not a link', 'Leo Park' in txt and not any('script' in x.lower() or x.startswith('data:') or 'linkedin.com' in x for x in hrefs) and not risky(hrefs), hrefs)
            check(f'{kind} card: no LinkedIn link shown for {bad!r}', pg.locator('a', has_text='LinkedIn').count() == 0)
            c.close()
        c, pg = ctx_for(mock(card('https://www.linkedin.com/in/leo', face)))
        pg.goto(url); pg.wait_for_timeout(900)
        check(f'{kind} card: a web address is still a link', pg.locator('a[href="https://www.linkedin.com/in/leo"]', has_text='LinkedIn').count() == 1)
        vc = pg.evaluate("import('./lib.js').then(m => m.vcard({ handle: 'leo', first_name: 'Leo', linkedin: 'javascript:alert(1)' }))")
        check(f'{kind} card: saved contact leaves out a script address', 'javascript' not in vc.lower(), vc)
        if face: pg.screenshot(path=f'/tmp/k/cardlink_{size}.png', full_page=True)
        c.close()

    # Editing your profile: a non-web LinkedIn is refused with a plain line, before anything is saved
    me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': []}
    pm = {'session': {'user': {'id': 'u1'}}, 'tables': {'profiles': [me], 'profile_private': [], 'businesses': [], 'business_members': [], 'work_emails': []},
          'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't'}}
    # The box has no browser rule (new-look 79), so what isn't a whole web address gets our words under the box too
    en = json.load(open('docs/app/i18n/en.json'))
    for val, saved in (('mailto:tim@example.com', False), ('javascript:alert(1)', False), ('linkedin.com/in/tim', False), ('https://', False),
                       ('https://linkedin.com/in/tim b', False), ('https://www.linkedin.com/in/tim', True)):
        c, pg = ctx_for(pm)
        pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(1200)
        pg.locator('input[name=linkedin]').press_sequentially(val)
        pg.locator('form button[type=submit]').first.click(); pg.wait_for_timeout(900)
        ups = [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles']
        err = ' '.join(pg.evaluate("[...document.querySelectorAll('p.error, .fielderr')].map(e => e.textContent)"))
        if saved: check(f'profile: {val} saves', ups and 'web address' not in err, (ups, err))
        else:
            words = en['profile.linkedin_space' if ' ' in val else 'profile.linkedin_web']   # a space has its own words (new-look 87)
            under = pg.evaluate("(document.querySelector('input[name=linkedin] + .fielderr') || {}).textContent || ''")
            check(f'profile: {val} refused with our words under the box, nothing saved', not ups and under == words, (ups, under, err))
        c.close()

    # A card that's put on hold while it's open, and one kept on the phone (new-look 58 part 4). Only the database's own
    # answer of no card is a dead card, and a kept card outlasts a hold
    nf = ' '.join(en['public.not_found'].split()); APPCARD = f'{BASE}/app/#/scan/leo/{CODE}'
    said = lambda pg: ' '.join(pg.locator('main').inner_text().split())
    cm = json.loads(json.dumps(pm)); cm['rpc']['public_card'] = card(None)
    cm['tables']['profiles'].append({'id': 'u2', 'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'about': {}, 'locale': 'en', 'interests': []})
    for name, then, want in (('no answer', "window.__rpcHang = { open_card: true };", en['public.load_failed']), ('refused', "window.__rpcError = { open_card: { code: 'P0001', message: 'no', status: 400 } };", en['public.load_failed']),
                             ('no card', "window.__MOCK.rpc.public_card = null; window.__MOCK.cardHeld = false; window.__MOCK.noCard = true;", nf), ('on hold', '', en['cardhold.title'])):
        c, pg = ctx_for(cm); c.add_init_script('window.__dbTiming = { tries: 2, limitMs: 400, pauseMs: 50 };')
        pg.goto(APPCARD); pg.locator('.scancard .connect').wait_for()
        pg.evaluate('window.__MOCK.cardHeld = true;' + then); pg.locator('.scancard .connect').click(); pg.locator('.scancard .connect').wait_for(state='detached'); pg.wait_for_timeout(200)
        check(f'card open, then Connect finds none, {name}: says what is known', want in said(pg) and (want == nf) == (nf in said(pg)), said(pg)); c.close()
    for who, m in (('a member', cm), ('no profile yet', dict(cm, tables=dict(cm['tables'], profiles=[])))):
        held = json.loads(json.dumps(m)); held['cardHeld'] = True
        c, pg = ctx_for(held); c.add_init_script("if (!sessionStorage.getItem('s')) { sessionStorage.setItem('s', '1'); localStorage.setItem('fs_pending_card', JSON.stringify({ h: 'leo', k: '%s', f: null, t: null, at: Date.now() })); }" % CODE)
        pg.goto(BASE + '/app/'); pg.locator('.holdcard').wait_for(); pg.wait_for_timeout(300)
        kept = json.loads(pg.evaluate("localStorage.getItem('fs_pending_card') || 'null'") or 'null')
        check(f'a kept card on hold, {who}: it stays kept', bool(kept) and kept['k'] == CODE, kept)
        pg.goto(BASE + '/app/'); pg.reload(); pg.wait_for_timeout(1200)   # the app opened again
        k2 = json.loads(pg.evaluate("localStorage.getItem('fs_pending_card') || 'null'") or 'null')
        check(f'a kept card on hold, {who}: the box only once, then the app as usual', pg.locator('.holdcard').count() == 0 and '/scan/' not in pg.evaluate('location.hash') and pg.locator('main h1').count() > 0, said(pg)[:200])
        check(f'a kept card on hold, {who}: still kept, and it runs out when it would have', bool(k2) and bool(kept) and k2['at'] == kept['at'], [kept, k2])
        if who == 'a member':
            c.add_init_script('window.__MOCK.cardHeld = false;'); pg.goto(BASE + '/app/#/events'); pg.reload(); pg.wait_for_timeout(1000)
            check('off hold, opened at an address: they stay there', pg.evaluate('location.hash') == '#/events', pg.evaluate('location.hash'))
            pg.goto(BASE + '/app/card.html'); pg.goto(BASE + '/app/'); pg.locator('.scancard .connect').wait_for(timeout=5000); pg.wait_for_timeout(200)
            check('off hold, the app opened: the card is found again, and used up', 'Leo Park' in said(pg) and pg.evaluate("localStorage.getItem('fs_pending_card')") is None, said(pg)[:200])
        if who != 'a member': check('and it waits for their profile, theirs', bool(kept) and kept.get('by') == 'u1', kept)
        c.close()

    # h() on its own: unsafe addresses never land in a link or a frame; everything the app really uses still does
    # the picture address is the database's storage, which the card page's policy allows (review-fixes 37); answered here
    c, pg = ctx_for(mock(None))
    c.route('https://wbxeqxogzdcguwahoqnp.supabase.co/**', lambda r: r.abort())
    pg.goto(f'{BASE}/app/card.html'); pg.wait_for_timeout(600)
    res = pg.evaluate("""import('./lib.js').then(({ h }) => {
      const at = (tag, k, v) => h(tag, { [k]: v }).getAttribute(k);
      const bad = ['javascript:alert(1)', 'JAVASCRIPT:alert(1)', '  javascript:alert(1)', 'java\\nscript:alert(1)', 'java\\tscript:x', '\\u0000javascript:x',
        'jav\\rascript:x', 'vbscript:x', 'data:text/html,<b>x</b>', 'DATA:text/html;base64,PHNjcmlwdD4=', '\\u0010data:text/html,x'];
      const out = { leaked: [], blocked: [] };
      for (const v of bad) for (const [tag, k] of [['a', 'href'], ['area', 'href'], ['iframe', 'src'], ['form', 'action'], ['button', 'formaction'], ['embed', 'src'], ['object', 'data']])
        if (at(tag, k, v) != null) out.leaked.push(tag + ' ' + k + ' ' + JSON.stringify(v));
      for (const [tag, k, v] of [['a', 'href', 'https://x.example/a'], ['a', 'href', 'http://x.example'], ['a', 'href', 'mailto:a@b.example'], ['a', 'href', '#/m/leo'],
           ['a', 'href', '../join.html?i=leo'], ['a', 'href', './'], ['a', 'href', 'blob:https://x.example/1'], ['a', 'href', 'tel:+6421'],
           ['img', 'src', 'data:image/svg+xml;utf-8,<svg></svg>'], ['img', 'src', 'data:image/png;base64,iVBOR'], ['img', 'src', 'https://wbxeqxogzdcguwahoqnp.supabase.co/storage/v1/object/public/media/a.png'],
           ['a', 'title', 'javascript: is just words here'], ['img', 'alt', 'data: words']])
        if (at(tag, k, v) !== v) out.blocked.push(tag + ' ' + k + ' ' + v);
      if (h('iframe', { srcdoc: '<script>alert(1)</script>' }).hasAttribute('srcdoc')) out.leaked.push('iframe srcdoc');
      if (h('a', { href: 'data:image/png;base64,iVBOR' }).hasAttribute('href')) out.leaked.push('a href data:image');
      if (h('img', { src: 'javascript:alert(1)' }).getAttribute('src') != null) out.leaked.push('img src javascript');
      return out;
    })""")
    check('h() refuses every unsafe address', not res['leaked'], res['leaked'])
    check('h() keeps every address the app uses', not res['blocked'], res['blocked'])
    c.close()
    b.close()
print('errors:', errs)
