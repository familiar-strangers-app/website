# Search screen (batch C): kind chips with counts, results grouped by kind with "All N", filters that work
# with no words, the address keeping the search, accent-insensitive highlighting, and close matches.
# Phone size, en + ja.  python3 tools/search_check.py
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'roles': 'Connector', 'about': {}, 'locale': 'en', 'auto_accept': False, 'interests': []}
jose = {'kind': 'member', 'id': 'p1', 'handle': 'jose', 'title': 'José García', 'sub': 'Koze Music · DJ · Tokyo', 'connected': True}
people4 = [jose] + [{'kind': 'member', 'id': 'p%d' % i, 'handle': 'j%d' % i, 'title': 'Jose %d' % i, 'sub': '', 'connected': False} for i in range(2, 5)]
found = {'counts': {'people': 4, 'businesses': 0, 'events': 0, 'boards': 1, 'notes': 1, 'help': 0}, 'total': 0,
         'results': {'people': people4[:3], 'businesses': [], 'events': [], 'help': [],
                     'boards': [{'id': 'bp1', 'title': 'Who has José’s stems?', 'kind': 'rights', 'board': 'Sync rights', 'author': 'Ana Ruiz', 'created_at': '2026-12-01T00:00:00Z', 'replies': 2, 'answered': True, 'snippet': 'Looking for the master'}],
                     'notes': [{'id': 'c1', 'body': 'Talked with José about **sync**', 'happened_on': '2026-11-20', 'links': [{'kind': 'member', 'id': 'p1', 'name': 'José García'}]}]}}
people_page = {'counts': found['counts'], 'total': 4, 'results': {'people': people4},
               'facets': {'cities': ['Auckland', 'Tokyo'], 'tags': ['sync'], 'met_at': [{'id': 'e1', 'title': 'Thursday club'}]}}
nothing = {'counts': {k: 0 for k in ['people', 'businesses', 'events', 'boards', 'notes', 'help']}, 'total': 0, 'results': {k: [] for k in ['people', 'businesses', 'events', 'boards', 'notes', 'help']}}
close = {'close': {'people': [{'kind': 'member', 'id': 'p2', 'handle': 'zoe', 'title': 'Zoë García', 'sub': 'NTS · Radio', 'connected': False}],
                   'businesses': [{'id': 'b1', 'name': 'Koze Music', 'handle': 'koze', 'city': 'Auckland'}]}}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def run(b, rpc, hsh, lang='en'):
    m = {'session': {'user': {'id': 'u1'}}, 'tables': {'profiles': [dict(me, locale=lang)], 'profile_private': []}, 'rpc': rpc}
    ctx = b.new_context(viewport={'width': 390, 'height': 844})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';localStorage.setItem("fs_locale",' + json.dumps(lang) + ')')
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto('http://localhost:8791/app/' + hsh); pg.wait_for_selector('.searchpage', timeout=8000); pg.wait_for_timeout(500)
    return ctx, pg, pe
calls = lambda pg: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'search_v2']
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')

    # 1. All: grouped by kind, counts on the chips, "All 4" when there are more than three
    ctx, pg, pe = run(b, {'search_v2': found}, '#/search/jose')
    marks = pg.locator('.results mark').all_inner_texts()
    check('accented name highlighted', 'José' in marks, marks)
    check('people chip shows its count', '4' in pg.locator('.searchkinds .fchip', has_text='People').inner_text())
    check('groups for people, boards and notes', pg.locator('.resultgroup').count() == 3, pg.locator('.resultgroup').count())
    check('a board post links to its thread', pg.locator('.results a[href="#/post/bp1"]').count() == 1)
    check('a note names who it is about, as a link', pg.locator('.results a', has_text='José García').count() >= 2)
    check('first call is All with the words', calls(pg) and calls(pg)[0]['q'] == 'jose' and calls(pg)[0]['p_kind'] == 'all', calls(pg))
    pg.screenshot(path='/tmp/k/search_all.png', full_page=True)
    errs += pe; ctx.close()

    # 2. Picking People: the list, Filters straight away, a filter sheet that says what you'll get
    ctx, pg, pe = run(b, {'search_v2': people_page}, '#/search/jose')
    pg.locator('.searchkinds .fchip', has_text='People').click(); pg.wait_for_timeout(500)
    check('people kind asked for', calls(pg)[-1]['p_kind'] == 'people', calls(pg)[-1])
    check('address keeps the kind', pg.url.endswith('#/search/jose/people'), pg.url)
    check('all four people listed', pg.locator('.results li').count() == 4)
    pg.locator('.searchtools button', has_text='Filters').click(); pg.wait_for_timeout(500)
    check('filter sheet opens with city and tags', pg.locator('.filtersheet select').count() >= 4 and 'Tokyo' in pg.locator('.filtersheet').inner_text())
    pg.locator('.filtersheet label.f', has_text='City').locator('select').select_option('Tokyo'); pg.wait_for_timeout(500)
    check('the button says what you will get', 'Show 4 people' in pg.locator('.filtersheet .btn').inner_text(), pg.locator('.filtersheet .btn').inner_text())
    pg.screenshot(path='/tmp/k/search_filters.png', full_page=True)
    pg.locator('.filtersheet .btn').click(); pg.wait_for_timeout(500)
    check('filter sent', calls(pg)[-1]['p_filters'] == {'city': 'Tokyo'}, calls(pg)[-1])
    check('chosen filter shows as a chip', pg.locator('.searchtools .removable', has_text='Tokyo').count() == 1)
    check('address keeps the filter', 'Tokyo' in pg.url, pg.url)
    pg.screenshot(path='/tmp/k/search_people.png', full_page=True)
    pg.locator('.searchtools .removable', has_text='Tokyo').click(); pg.wait_for_timeout(500)
    check('removing the chip drops the filter', calls(pg)[-1]['p_filters'] == {}, calls(pg)[-1])
    errs += pe; ctx.close()

    # 3. Browse with no words: a kind with filters from the address
    ctx, pg, pe = run(b, {'search_v2': people_page}, '#/search//people/' + json.dumps({'f': {'linked': 'contact'}}).replace(' ', ''))
    c = calls(pg)[-1] if calls(pg) else {}
    check('browse with no words, filter from the address', c.get('q') == '' and c.get('p_kind') == 'people' and c.get('p_filters') == {'linked': 'contact'}, c)
    errs += pe; ctx.close()

    # 4. All with no words: no call, recent searches shown
    ctx, pg, pe = run(b, {'search_v2': found}, '#/search/')
    pg.evaluate("localStorage.setItem('fs_recent_searches', JSON.stringify(['koze']))"); pg.reload(); pg.wait_for_selector('.searchpage'); pg.wait_for_timeout(400)
    check('no search for an empty All', not calls(pg))
    check('recent searches listed', pg.locator('ul.recent a', has_text='koze').count() == 1)
    errs += pe; ctx.close()

    # 5. Nothing found: close matches (typos), in English and Japanese
    for lang, heading in [('en', 'Close matches'), ('ja', '近い結果')]:
        ctx, pg, pe = run(b, {'search_v2': nothing, 'search_all': close}, '#/search/jsoe', lang)
        txt = pg.locator('main').inner_text()
        check(lang + ' close matches shown', heading.lower() in txt.lower() and 'Zoë García' in txt and 'Koze Music' in txt, txt[:200])
        check(lang + ' close match links', pg.locator('a[href="#/m/zoe"]').count() == 1)
        pg.screenshot(path=f'/tmp/k/search_close_{lang}.png', full_page=True)
        errs += pe; ctx.close()
print('errors:', errs)
