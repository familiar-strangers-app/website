# Search screen: accent-insensitive highlighting, and "close matches" when nothing exact is found. Phone size, en + ja.
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'roles': 'Connector', 'about': {}, 'locale': 'en', 'auto_accept': False, 'interests': []}
found = {'people': [{'kind': 'member', 'id': 'p1', 'handle': 'jose', 'title': 'José García', 'sub': 'Koze Music · DJ · Tokyo', 'connected': True}],
         'conversations': [{'id': 'c1', 'body': 'Talked with José about **sync**', 'happened_on': '2026-11-20', 'links': []}], 'events': [], 'businesses': []}
close = {'people': [], 'conversations': [], 'events': [], 'businesses': [],
         'close': {'people': [{'kind': 'member', 'id': 'p2', 'handle': 'zoe', 'title': 'Zoë García', 'sub': 'NTS · Radio', 'connected': False}],
                   'businesses': [{'id': 'b1', 'name': 'Koze Music', 'handle': 'koze', 'city': 'Auckland'}]}}
errs = []
def run(b, rpc, hsh, lang):
    m = {'session': {'user': {'id': 'u1'}}, 'tables': {'profiles': [dict(me, locale=lang)], 'profile_private': []}, 'rpc': {'search_all': rpc}}
    ctx = b.new_context(viewport={'width': 390, 'height': 844})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';localStorage.setItem("fs_locale",' + json.dumps(lang) + ')')
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto('http://localhost:8791/app/' + hsh); pg.wait_for_timeout(1200)
    return ctx, pg, pe
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    ctx, pg, pe = run(b, found, '#/search/jose', 'en')
    marks = pg.locator('.results mark').all_inner_texts()
    print('marks for "jose":', marks)
    if 'José' not in marks: errs.append('accented name not highlighted: %s' % marks)
    pg.screenshot(path='/tmp/k/search_found.png', full_page=True)
    errs += pe; ctx.close()
    for lang, heading in [('en', 'Close matches'), ('ja', '近い結果')]:
        ctx, pg, pe = run(b, close, '#/search/jsoe', lang)
        txt = pg.locator('main').inner_text()
        print(lang, 'close heading:', heading.lower() in txt.lower(), '| Zoë shown:', 'Zoë García' in txt, '| business:', 'Koze Music' in txt)
        if heading.lower() not in txt.lower() or 'Zoë García' not in txt or 'Koze Music' not in txt: errs.append(lang + ' close matches missing')
        if pg.locator('a[href="#/m/zoe"]').count() != 1: errs.append(lang + ' close match link missing')
        pg.screenshot(path=f'/tmp/k/search_close_{lang}.png', full_page=True)
        errs += pe; ctx.close()
print('errors:', errs)
