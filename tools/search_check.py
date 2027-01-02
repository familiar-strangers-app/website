# The search page (new-look 111 part 2, `Searchres`): a chip and a heading for each kind in the drawn order, one filter sheet for all of
# them, rows as drawn with the matched words marked, a whole @handle looked up beside the search, what shows before you type and when
# nothing's found, and the last searches kept for one person. Late answers belong to the words they were asked with, a read that
# fails is never "nothing found", and the page works with the database from before part 1.
# Usage: python3 tools/search_check.py [390|1280]     FS_SHOTS=<folder> puts the pictures there.
from chrome import CHROME, BASE, wait_until
from playwright.sync_api import sync_playwright
from urllib.parse import unquote
import json, os, sys
stub = open('tools/stub-supabase.js', encoding='utf-8').read()
WORDS = {l: json.load(open(f'docs/app/i18n/{l}.json', encoding='utf-8')) for l in ('en', 'ja', 'es-419')}
SHOTS = os.environ.get('FS_SHOTS', '/tmp/k')
os.makedirs(SHOTS, exist_ok=True)
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
NOW = '2026-12-28T00:00:00Z'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'roles': 'Connector', 'about': {}, 'locale': 'en', 'auto_accept': False, 'interests': []}
KINDS = ['people', 'notes', 'businesses', 'events', 'wires', 'boards', 'help']
EV = '00000000-0000-4000-8000-0000000000e%d'
WIRE = '00000000-0000-4000-8000-0000000000f1'
def answer(cities=(), near=(), counts=None, found=None, total=0, **res):
    n = {k: len(res.get(k, [])) for k in KINDS}
    c = {**n, **(counts or {})}
    return {'counts': c, 'found': {**c, **(found or {})}, 'total': total, 'cities': list(cities), 'near': list(near), 'facets': None, 'results': {k: res.get(k, []) for k in KINDS}}
def before(a):   # the same answer from the database before part 1
    a = json.loads(json.dumps(a)); [a.pop(k) for k in ('found', 'cities', 'near')]; a['counts'].pop('wires'); a['results'].pop('wires', None); return a
def person(i, name, **more): return {'kind': 'member', 'id': i, 'handle': i, 'title': name, 'sub': '', 'connected': False, 'following': False, 'blocked': False, 'met': None, 'last_talk': None, **more}
def event(i, title, at, venue, rsvp=None, **more): return {'kind': 'event', 'id': EV % i, 'title': title, 'translations': {}, 'at': at, 'timezone': 'Pacific/Auckland', 'venue': venue, 'city': 'Auckland', 'host': 'Box Brats', 'sub': f'Box Brats · {venue} · Auckland', 'rsvp': rsvp, 'hosting': False, **more}
BEN = person('benortiz', 'Ben Ortiz', roles='Venue booker', company='The Wine Cellar', city='Auckland', sub='The Wine Cellar · Venue booker · Auckland', connected=True)
TED = person('tedbern', 'Ted Bern', roles='Booker', city='Auckland', sub='Booker · Auckland', met='The Wine Cellar')
WINE = answer(cities=['Auckland', 'Wellington'], people=[BEN, TED],
    notes=[{'id': 'n1', 'body': '**Wine** Cellar’s free most Tuesdays. Ask about March.', 'happened_on': '2026-12-12', 'links': [{'kind': 'member', 'id': 'benortiz', 'name': 'Ben Ortiz'}]},
           {'id': 'n2', 'body': 'Good room. Wine list better than the PA.', 'happened_on': '2026-12-22', 'links': [{'kind': 'event', 'id': EV % 3, 'name': 'White shirt Xmas party'}]}],
    businesses=[{'id': 'b1', 'name': 'The Wine Cellar', 'handle': 'winecellar', 'city': 'Auckland', 'logo_path': None, 'following': True, 'team': False}],
    events=[event(1, 'Autumn mixer', '2027-03-18T05:00:00Z', 'The Wine Cellar'), event(2, 'Low-key Thursdays', '2027-01-07T06:00:00Z', 'The Wine Cellar', 'going')],
    wires=[{'id': WIRE, 'title': 'Wine Cellar winter season', 'sender': 'The Wine Cellar', 'published_at': '2026-11-02T03:00:00Z'}],
    boards=[{'id': 'bp1', 'title': 'Anyone played the Wine Cellar lately?', 'kind': 'discussion', 'board': 'Box Brats AKL Board', 'board_id': 'bo1', 'author': 'Ana Ruiz', 'created_at': '2026-12-01T00:00:00Z', 'replies': 3, 'answered': False, 'snippet': 'x'}])
NIGHTS = [event(1, 'Vinyl night', '2027-01-09T07:00:00Z', 'The Back Room', 'going'), event(2, 'Songwriters’ night', '2027-01-23T05:00:00Z', 'The Wine Cellar'), event(3, 'Open mic night', '2027-02-12T06:00:00Z', 'The Wine Cellar'),
          event(4, 'Night market', '2027-03-20T04:00:00Z', 'Box Brats'), event(5, 'Label night', '2027-04-09T07:00:00Z', 'Whammy Bar')] + [event(6 + i if i < 4 else 9, f'Late night {i + 1}', '2027-05-0%dT07:00:00Z' % (i + 1), 'Whammy Bar') for i in range(5)]
COUNTS = {'people': 2, 'notes': 2, 'businesses': 1, 'events': 14, 'wires': 1, 'boards': 1, 'help': 0}
NIGHT = answer(cities=['Auckland', 'Lima'], counts=COUNTS, found={'events': 10}, total=10, events=NIGHTS[:5])
NIGHT_ALL = answer(cities=['Auckland', 'Lima'], counts={'events': 10}, people=[BEN], events=NIGHTS[:3])
NONE = answer(near=['wine', 'time'])
JO = {'id': 'p9', 'handle': 'jomarsh', 'first_name': 'Jo', 'last_name': 'Marsh', 'aka': None, 'avatar_path': None, 'company': None, 'roles': None, 'city': None, 'matched': 'handle'}
ARROW = "l => l.every(s => { const c = getComputedStyle(s); return c.backgroundImage.includes('svg') && parseFloat(c.paddingRight) >= 20; })"
# the words picked fit beside the arrow
FITS = "l => l.filter(s => { const c = getComputedStyle(s), x = document.createElement('canvas').getContext('2d'); x.font = c.font; return x.measureText(s.selectedOptions[0].text).width > s.clientWidth - parseFloat(c.paddingLeft) - parseFloat(c.paddingRight); }).map(s => s.selectedOptions[0].text)"
NOBODY = 'Nobody comes up for “{q}” Check the spelling. If it’s right, they might not be on the app, or they’ve chosen not to come up in search. We can’t say which.'
LIMIT = 'That’s a lot of emails for one day. Try again tomorrow, or use their handle.'
errs = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def check(name, ok, info=''):
        print(('ok   ' if ok else 'FAIL ') + f'{W} {name}')
        if not ok: errs.append(f'{W} {name}' + (' :: ' + str(info)[:400] if info != '' else ''))
    def start(rpc, hsh, lang='en', init='', last=None, tables=None, seen='.searchpage'):
        m = {'session': {'user': {'id': 'u1', 'email': 'tim@post.example'}}, 'tables': {'profiles': [dict(me, locale=lang)], 'profile_private': [], **(tables or {})}, 'rpc': rpc}
        ctx = b.new_context(viewport={'width': W, 'height': 844}, timezone_id='Pacific/Auckland')
        ctx.clock.set_fixed_time(NOW)
        keep = f'if (!sessionStorage.getItem("set")) {{ sessionStorage.setItem("set", 1); localStorage.setItem("fs_recent_searches", {json.dumps(json.dumps(last))}); }}' if last is not None else ''
        ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.__dbTiming={tries:2,pauseMs:20,limitMs:4000};localStorage.setItem("fs_locale",' + json.dumps(lang) + ');' + keep + init)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W} page error: {e}'))
        pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(seen, timeout=8000); pg.wait_for_timeout(300)
        return ctx, pg
    def asks(pg, fn='search_v2'): return [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    def answers(pg, a, fn='search_v2'): pg.evaluate('([f, a]) => { window.__MOCK.rpc[f] = a; }', [fn, a])
    def chips(pg): return [' '.join(x.split()) for x in pg.locator('.searchkinds .fchip').all_inner_texts()]
    def heads(pg): return pg.locator('.results h2').evaluate_all('l => l.map(x => x.textContent)')
    def rows(pg): return pg.locator('.results .hitrow').evaluate_all(r"l => l.map(r => [...r.children].filter(c => !c.matches('.avatar, .logo')).map(c => c.innerText).join(' ').split(/\s+/).filter(Boolean).join(' '))")
    def text(pg, sel='.searchpage'): return ' '.join(pg.locator(sel).inner_text().split())
    def line(pg): return pg.locator('.searchline .hint').inner_text()
    def said(pg): return pg.locator('.searchpage > [role=status]').evaluate_all('l => l.map(x => x.textContent)')   # read out as it changes
    def chip(pg, name): return pg.locator('.searchkinds .fchip', has_text=name)
    def kept(pg): return json.loads(pg.evaluate("localStorage.getItem('fs_recent_searches')") or 'null')
    def type_(pg, words): pg.locator('.searchpage input[type=search]').fill(words); pg.wait_for_timeout(500)
    def shot(pg, name):
        if not pg.evaluate('document.documentElement.scrollWidth <= innerWidth'): errs.append(f'{W} {name}: wider than the screen')
        pg.screenshot(path=f'{SHOTS}/Searchres-{name}-{W}.png', full_page=True)
    def option(pg, name, v): pg.locator(f'.filtersheet select[name={name}]').select_option(v); pg.wait_for_timeout(300)

    for W in widths:
        # 1. Everything: the drawn screen
        c, pg = start({'search_v2': WINE}, '#/search/wine')
        check('the chips, with their numbers, in the drawn order', chips(pg) == ['All 9', 'People 2', 'Notes 2', 'Businesses 1', 'Events 2', 'Wires 1', 'Boards 1'], chips(pg))
        check('the headings, in the drawn order, and none for Help with nothing in it', heads(pg) == ['People', 'Your notes', 'Businesses', 'Events', 'Wires', 'Boards'], heads(pg))
        check('the count line', line(pg) == '9 results for “wine”', line(pg))
        check('and it’s read out, once', said(pg) == ['9 results for “wine”'] and pg.locator('.searchpage [role=status]').count() == 1, said(pg))
        want = ['Ben Ortiz Venue booker · The Wine Cellar Open', 'Ted Bern Met at The Wine Cellar Open', 'Ben Ortiz · 12 Dec “Wine Cellar’s free most Tuesdays. Ask about March.” Open',
                'White shirt Xmas party · 22 Dec “Good room. Wine list better than the PA.” Open', 'The Wine Cellar Auckland Open', 'MAR 18 Autumn mixer Thu 18 Mar 2027 · 6pm · The Wine Cellar',
                'JAN 7 Going Low-key Thursdays Thu 7 Jan 2027 · 7pm · The Wine Cellar', 'Wine Cellar winter season The Wine Cellar · 2 Nov', 'Anyone played the Wine Cellar lately? Box Brats AKL Board · 3 replies']
        got = [x.replace('Mar 18', 'MAR 18').replace('Jan 7', 'JAN 7') for x in rows(pg)]
        check('each row as drawn', got == want, got)
        check('the matched words are marked, in every row', pg.locator('.results .hitrow').evaluate_all("l => l.every(r => r.querySelector('mark'))") and set(pg.locator('.results mark').all_inner_texts()) == {'Wine'})
        hrefs = pg.locator('.results a').evaluate_all("l => l.map(a => a.getAttribute('href'))")
        check('each row opens its page, an event the one its link opens', hrefs == ['#/m/benortiz', '#/m/tedbern', '#/m/benortiz/notes/n1', '#/event/' + EV % 3, '#/b/winecellar', '#/event/' + EV % 1, '#/event/' + EV % 2, f'#/wire/p/{WIRE}/search', '#/post/bp1'], hrefs)
        check('one ask, with the words alone; nobody is looked up by handle', asks(pg) == [{'q': 'wine', 'p_kind': 'all', 'p_filters': {}, 'p_sort': None, 'off': 0, 'lim': 5}] and not asks(pg, 'find_member'), asks(pg))
        shot(pg, 'all')
        check('a business with no logo: two letters on light grey', pg.locator('.results .logo').evaluate("e => [e.textContent, getComputedStyle(e).backgroundColor]") == ['TW', 'rgb(243, 243, 243)'])
        # 2. The sheet: four picks for every heading, taken as they're made
        btn = pg.locator('.searchline .btn')
        check('Filter, closed', btn.inner_text().strip() == 'Filter' and btn.get_attribute('aria-expanded') == 'false' and not pg.locator('.filtersheet').is_visible())
        btn.click(); pg.wait_for_timeout(100)
        opts = pg.locator('.filtersheet select').evaluate_all("l => l.map(s => [...s.options].map(o => o.text))")
        check('the four picks, with the drawn choices', opts == [['Best match', 'Latest first', 'Name A–Z'], ['Anywhere', 'Auckland', 'Wellington'], ['Any time', 'This month', 'Past'], ['Anyone', 'Connected', 'Not on the app']], opts)
        labels = [x.lower() for x in pg.locator('.filtersheet .f > span:first-child').all_inner_texts()]
        check('and their names', labels == ['sort', 'city', 'when', 'how you’re linked'], labels)
        check('Clear is plain and Done is pink', [pg.locator('.filtersheet .btn', has_text=x).evaluate("e => getComputedStyle(e).backgroundColor") for x in ('Clear', 'Done')] == ['rgb(255, 255, 255)', 'rgb(249, 168, 212)'])
        shot(pg, 'filter')
        check('each pick has its arrow, with room for it', pg.locator('.filtersheet select').evaluate_all(ARROW), pg.locator('.filtersheet select').evaluate_all(ARROW)); pg.locator('.filtersheet select').first.focus()
        check('with the keyboard on it too', pg.locator('.filtersheet select').evaluate_all(ARROW))
        option(pg, 'city', 'Auckland'); option(pg, 'when', 'month'); option(pg, 'linked', 'contact'); option(pg, 'sort', 'name')
        a = asks(pg)[-1]
        check('picks go with every heading showing', a['p_kind'] == 'all' and a['p_filters'] == {'city': 'Auckland', 'when': 'month', 'linked': 'contact'} and a['p_sort'] == 'name', a)
        check('the sheet stays open and the address holds them', pg.locator('.filtersheet').is_visible() and '"city":"Auckland"' in unquote(pg.url) and '"s":"name"' in unquote(pg.url), pg.url)
        pg.locator('.filtersheet .btn', has_text='Done').click(); pg.wait_for_timeout(100)
        check('Done closes it, back on Filter, which counts the filters and not the sort', not pg.locator('.filtersheet').is_visible() and btn.inner_text().strip() == 'Filter · 3' and btn.evaluate('e => e === document.activeElement'), btn.inner_text())
        check('each pick is a chip', pg.locator('.picks .fchip').all_inner_texts() == ['Auckland', 'This month', 'Connected', 'Name A–Z'], pg.locator('.picks .fchip').all_inner_texts())
        pg.get_by_role('button', name='Take off This month').click(); pg.wait_for_timeout(300)
        check('its × takes it off', asks(pg)[-1]['p_filters'] == {'city': 'Auckland', 'linked': 'contact'} and btn.inner_text().strip() == 'Filter · 2', asks(pg)[-1])
        btn.click(); pg.locator('.filtersheet .btn', has_text='Clear').click(); pg.wait_for_timeout(300)
        check('Clear takes them all off', asks(pg)[-1]['p_filters'] == {} and asks(pg)[-1]['p_sort'] is None and pg.locator('.picks .fchip').count() == 0 and unquote(pg.url).endswith('#/search/wine'), (asks(pg)[-1], pg.url))
        option(pg, 'sort', 'latest'); pg.locator('.filtersheet .btn', has_text='Done').click(); pg.wait_for_timeout(100); shot(pg, 'sorted')
        check('a sort alone: its chip, and no number on Filter', btn.inner_text().strip() == 'Filter' and pg.locator('.picks .fchip').all_inner_texts() == ['Latest first'], (btn.inner_text(), pg.locator('.picks .fchip').all_inner_texts()))
        check('no chip is bold, the picked one too', set(pg.locator('.fchip').evaluate_all('l => l.map(x => getComputedStyle(x).fontWeight)')) == {'400'}, pg.locator('.fchip').evaluate_all('l => l.map(x => getComputedStyle(x).fontWeight)')); c.close()

        # 3. One kind picked, with a filter on; Show more
        f = json.dumps({'f': {'city': 'Auckland'}}).replace(' ', '')
        c, pg = start({'search_v2': NIGHT}, '#/search/night/events/' + f)
        check('the chips say what the filter leaves, without those it can’t be asked of', chips(pg) == ['All 13', 'People 2', 'Businesses 1', 'Events 10'], chips(pg))
        CITY = 'Notes, wires and boards don’t have a city, so they’re left out.'
        out = pg.locator('.searchout'); check('one grey line under the picked filter says which', out.inner_text() == CITY and out.evaluate('e => e.previousElementSibling.matches(".picks") && e.matches(".hint") && e.getBoundingClientRect().top - e.previousElementSibling.getBoundingClientRect().bottom >= 8') and said(pg) == ['10 results for “night” ' + CITY], (out.inner_text(), said(pg)))
        check('the picked chip, the count line, and the filter', chip(pg, 'Events').get_attribute('aria-pressed') == 'true' and line(pg) == '10 results for “night”' and text(pg, '.searchline').endswith('Filter · 1') and pg.locator('.picks .fchip').all_inner_texts() == ['Auckland'], text(pg, '.searchline'))
        check('five rows, then Show more', len(rows(pg)) == 5 and heads(pg) == ['Events'] and pg.locator('.more').inner_text() == 'Show more', rows(pg))
        shot(pg, 'one'); pg.locator('.searchline .btn').click(); pg.wait_for_timeout(100); shot(pg, 'one-filter'); pg.locator('.filtersheet .btn', has_text='Done').click()
        answers(pg, answer(counts=COUNTS, found={'events': 10}, total=10, events=NIGHTS[5:]))
        pg.locator('.more').click(); pg.wait_for_timeout(300)
        check('Show more adds the next ones and goes', len(rows(pg)) == 10 and pg.locator('.more').count() == 0 and asks(pg)[-1]['off'] == 5 and asks(pg)[-1]['lim'] == 20, (len(rows(pg)), asks(pg)[-1]))
        check('and the focus is on the first new one', pg.evaluate("[...document.querySelectorAll('.hitrow')].indexOf(document.activeElement)") == 5)
        # nothing left by the filter, though the words found something
        answers(pg, answer(cities=['Lima'], counts=COUNTS, found={k: 0 for k in KINDS}))
        chip(pg, 'All').click(); pg.wait_for_timeout(300)
        check('a filter that leaves nothing is read out', said(pg) == ['Nothing here with that filter on. ' + CITY], said(pg))
        check('a filter that leaves nothing says so, with Clear', 'Nothing here with that filter on.' in text(pg) and 'Nothing for' not in text(pg) and pg.locator('.searchempty .btn').inner_text() == 'Clear', text(pg))
        check('and no chips: only the filter, what’s picked and the line', chips(pg) == [] and text(pg, '.searchline').endswith('Filter · 1') and pg.locator('.picks .fchip').all_inner_texts() == ['Auckland'] and pg.locator('.searchpage .btn:visible', has_text='Clear').count() == 1, text(pg))
        check('the keyboard is still on the page, not at its top', pg.evaluate("document.activeElement !== document.body"))
        shot(pg, 'filtered-out')
        pg.locator('.searchline .btn').click(); pg.wait_for_timeout(100); check('with the filters open, their Clear is the only one', pg.locator('.searchpage .btn:visible', has_text='Clear').count() == 1 and pg.locator('.filtersheet .btn', has_text='Clear').is_visible()); shot(pg, 'filtered-out-open'); pg.locator('.filtersheet .btn', has_text='Done').click()
        answers(pg, NIGHT_ALL); pg.locator('.searchempty .btn').click(); pg.wait_for_timeout(300)
        check('no filter, no line', not out.is_visible())
        for picks, left, heads_, want_ in (({'city': 'Auckland'}, {'notes': 2}, ['People', 'Events'], 'Notes don’t have a city, so they’re left out.'), ({'linked': 'contact'}, {'notes': 2, 'events': 3}, ['People'], 'Notes and events can’t be filtered this way, so they’re left out.'), ({'when': 'past'}, {'people': 1}, ['Events'], 'People can’t be filtered this way, so they’re left out.'), ({'when': 'month'}, {'notes': 2}, ['Events'], '')):
            c2, p2 = start({'search_v2': answer(cities=['Auckland'], counts={**{'people': 0}, **left, 'events': left.get('events', 3)}, people=[BEN], events=NIGHTS[:3])}, '#/search/night/all/' + json.dumps({'f': picks}).replace(' ', ''))
            check(f'{picks}: only what it can’t be asked of is named', (p2.locator('.searchout').inner_text() if p2.locator('.searchout').is_visible() else '') == want_, p2.locator('.searchpage').inner_text())
            check(f'{picks}: and has no heading, and no chip', heads(p2) == heads_ and not [y for y in chips(p2) for x in left if want_ and x in want_.lower().split(' can’t')[0].split(' don’t')[0] and y.lower().startswith(x)], (chips(p2), heads(p2))); c2.close()
        # 4. More than fit under a heading
        check('a heading with more says how many', pg.locator('.sechead .btn').all_inner_texts() == ['See all 10 events'], pg.locator('.sechead .btn').all_inner_texts())
        shot(pg, 'more')
        answers(pg, answer(counts={'events': 10, 'people': 1}, total=10, events=NIGHTS[:5]))
        pg.locator('.sechead .btn').click(); pg.wait_for_timeout(300)
        check('it opens that kind', asks(pg)[-1]['p_kind'] == 'events' and pg.url.endswith('#/search/night/events') and len(rows(pg)) == 5 and pg.evaluate("document.activeElement.dataset.kind") == 'events', pg.url)
        answers(pg, answer(counts={'events': 10, 'people': 0, 'notes': 1})); type_(pg, 'nights'); chip(pg, 'Notes').click(); pg.wait_for_timeout(300)
        answers(pg, answer(counts={'events': 10, 'notes': 0})); type_(pg, 'nightss')
        check('a kind with nothing has no chip, the picked one too', chips(pg) == ['All 10', 'Events 10'], chips(pg))
        check('nothing of the picked kind: a way to the rest', line(pg) == '0 results for “nightss”' and pg.locator('.searchempty .btn').inner_text() == 'See all 10 results' and 'Nothing' not in text(pg), text(pg))
        c.close()

        # 5. Before you type, and the last searches
        c, pg = start({'search_v2': WINE}, '#/search', last={'by': 'u1', 'list': ['wine cellar', 'sync supervisor', 'Ted Bern']})
        check('before you type, as drawn', text(pg).lower() == 'search people, your notes, businesses, events, wires, boards and help. your last searches clear wine cellar sync supervisor ted bern', text(pg))
        check('nothing is asked, and no chips or filter show', not asks(pg) and not chips(pg) and not pg.locator('.searchline').is_visible())
        check('the box says Search', pg.locator('.searchpage input').get_attribute('placeholder') == 'Search')
        shot(pg, 'start')
        pg.get_by_role('button', name='Take sync supervisor off').click(); pg.wait_for_timeout(100)
        check('× takes one off', kept(pg) == {'by': 'u1', 'list': ['wine cellar', 'Ted Bern']} and pg.locator('.lastrow').count() == 2, kept(pg))
        pg.locator('.lastrow a', has_text='Ted Bern').click(); pg.wait_for_timeout(300)
        check('a last search is searched again, and is the newest', asks(pg)[-1]['q'] == 'Ted Bern' and pg.url.endswith('#/search/Ted%20Bern') and kept(pg)['list'] == ['Ted Bern', 'wine cellar'], (pg.url, kept(pg)))
        for typed_, keeps in (('ana@post.example', False), ('ana@', False), ('jo ana@post', False), ('＠ana＠post.example', False), ('x', False), ('021 555 0100', False), ('+64 (21) 555-0100', False), ('021.555.0100', False), ('０２１５５５０１００', False), ('5550100', False), ('\u202a+64 21 555 0100\u202c', False), ('021–555–0100', False), ('021\u2011555\u20110100', False), ('021/555/0100', False), ('tel:+64215550100', False), ('sms:0215550100', False), ('０９０ー１２３４ー５６７８', False), ('021·555·0100', False), ('021, 555, 0100', False), ('[021] 555_0100 ext 5', False), ('Ana 021 555 0100', False), ('AC/DC 2026', True), ('24 hours of 2026 in 12 rooms', True), ('555 010', True), ('2026', True), ('Studio 54', True), ('Studio 5550100', False), ('@jomarsh', True), ('night market', True)):
            type_(pg, typed_); pg.keyboard.press('Enter'); pg.wait_for_timeout(200)
            check(f'{typed_}: ' + ('kept' if keeps else 'not kept'), (typed_ in kept(pg)['list']) == keeps, kept(pg))
        type_(pg, ''); pg.locator('.searchpage .sechead .btn').click(); pg.wait_for_timeout(100)
        check('Clear clears them', kept(pg) is None and pg.locator('.lastrow, .searchpage .sechead').count() == 0, kept(pg)); shot(pg, 'start-none'); c.close()
        for who, last in (('another member’s', {'by': 'u7', 'list': ['wine cellar']}), ('ones with no name on them', ['wine cellar']), ('ones that make no sense', {'by': 'u1', 'list': 'wine cellar'})):
            c, pg = start({'search_v2': WINE}, '#/search', last=last)
            check(f'{who}: never shown, and gone', 'wine cellar' not in text(pg) and kept(pg) is None, (text(pg), kept(pg))); c.close()
        # signing out by the menu, or from another page; another member in the same tab. (Not you?: wiresender_check. The account deleted: settings_check)
        c, pg = start({'search_v2': WINE}, '#/search', last={'by': 'u1', 'list': ['wine cellar']})
        if W < 900: pg.locator('.mbar button').first.click(); pg.wait_for_timeout(300)
        had = kept(pg); pg.locator('#side').get_by_role('button', name='Sign out', exact=True).click(); pg.wait_for_timeout(300)
        check('the menu’s Sign out clears them', had and kept(pg) is None, (had, kept(pg))); c.close()
        c, pg = start({'search_v2': WINE}, '#/search/wine', last={'by': 'u1', 'list': ['wine cellar']})
        pg.evaluate("window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null)"); pg.wait_for_timeout(400)
        check('signed out: the last searches go, and the words leave the address', kept(pg) is None and 'wine' not in pg.url and 'wine' not in (pg.evaluate("localStorage.getItem('fs_return')") or ''), (kept(pg), pg.url)); c.close()
        c, pg = start({'search_v2': WINE}, '#/search/lee@longwhite.example', init='window.__MOCK.session = null;', seen='input[type=email]')
        check('opened signed out: the words aren’t kept for whoever signs in next', 'longwhite' not in pg.url and (json.loads(pg.evaluate("localStorage.getItem('fs_return')") or '{}')).get('to') == '#/search', (pg.url, pg.evaluate("localStorage.getItem('fs_return')"))); c.close()
        c, pg = start({'search_v2': WINE}, '#/search/wine', last={'by': 'u1', 'list': ['wine cellar']})
        pg.evaluate("window.__MOCK.session = {user: {id: 'u9', email: 'ann@post.example'}}; window.__authCb('SIGNED_IN', window.__MOCK.session)"); pg.wait_for_timeout(400)
        left = [x for x in pg.locator('input[type=search]').evaluate_all('l => l.map(x => x.value)') if x]
        check('nor does any search box, the menu’s too, still hold the words', left == [], left)
        check('another member in the same tab sees none of it', 'wine' not in text(pg).replace('wires', '').lower() and 'wine' not in pg.url and kept(pg) is None, (text(pg), pg.url, kept(pg)))
        type_(pg, 'night'); check('and can search', asks(pg)[-1]['q'] == 'night' and len(rows(pg)) == 9, text(pg)); c.close()

        c, pg = start({'search_v2': WINE}, '#/search/wine', last={'by': 'u1', 'list': ['wine cellar']}, init="if (sessionStorage.getItem('gone')) window.__MOCK.session = null;")
        pg.evaluate("sessionStorage.setItem('gone', 1)"); pg.reload(); pg.wait_for_timeout(900)
        check('a sign-in that ran out clears them too', kept(pg) is None and pg.locator('.searchpage').count() == 0, kept(pg)); c.close()

        # Words nobody here typed or pressed aren't theirs: a link, or the page the last person's sign-in ran out on
        c, pg = start({'search_v2': WINE}, '#/search/wine')
        pg.locator('.searchpage h1').click(); pg.wait_for_timeout(100); chip(pg, 'People').click(); pg.wait_for_timeout(200); pg.locator('.searchline .btn').click(); pg.wait_for_timeout(200); pg.locator('.searchpage input[type=search]').focus(); pg.locator('.searchpage h1').click(); pg.wait_for_timeout(100)
        check('words from the address aren’t kept by looking at them', len(rows(pg)) and kept(pg) is None, kept(pg))
        pg.locator('.searchpage input[type=search]').press('Enter'); pg.wait_for_timeout(200)
        check('until they’re searched for', (kept(pg) or {}).get('list') == ['wine'], kept(pg)); c.close()
        c, pg = start({'search_v2': WINE}, '#/search/wine')
        pg.locator('.searchpage input[type=search]').press('End'); pg.keyboard.type('s'); pg.locator('.searchpage h1').click(); pg.wait_for_timeout(100)
        check('or changed', (kept(pg) or {}).get('list') == ['wines'], kept(pg)); c.close()
        if W >= 900:   # a phone’s menu has no search box
            c, pg = start({'search_v2': WINE}, '#/search')
            pg.locator('.side-search input').fill('night market'); pg.locator('.side-search input').press('Enter'); pg.wait_for_timeout(500)
            check('a search from the menu is theirs', pg.url.endswith('#/search/night%20market') and (kept(pg) or {}).get('list') == ['night market'], (pg.url, kept(pg))); c.close()

        # 6. Nothing found
        c, pg = start({'search_v2': answer(near=['wine', 'Wime', 'time'])}, '#/search/wime')
        check('nothing found, as drawn, without the word that was typed', text(pg, '.results') == 'Nothing for “wime” yet. Did you mean: wine time Looking for a person? Not everyone comes up in search. Try all of their handle, or all of their email.', text(pg, '.results'))
        check('nothing found is read out', said(pg) == ['Nothing for “wime” yet.'], said(pg))
        check('no chips and no filter', not chips(pg) and not pg.locator('.searchline').is_visible())
        shot(pg, 'none')
        answers(pg, WINE); pg.locator('.searchnone .fchip', has_text='wine').click(); pg.wait_for_timeout(300)
        check('a near spelling searches for it', pg.url.endswith('#/search/wine') and pg.locator('.searchpage input').input_value() == 'wine' and len(rows(pg)) == 9, pg.url); c.close()

        # 7. A whole @handle
        MARK = answer()
        c, pg = start({'search_v2': MARK, 'find_member': [JO]}, '#/search/@jomarsh')
        check('a whole @handle finds a member nobody finds by name: name, handle and picture only', rows(pg) == ['Jo Marsh @jomarsh Open'] and pg.locator('.results .avatar').count() == 1 and chips(pg) == ['All 1', 'People 1'] and line(pg) == '1 result for “@jomarsh”', (rows(pg), chips(pg), line(pg)))
        check('the row opens their page', pg.locator('.results a').get_attribute('href') == '#/m/jomarsh' and asks(pg, 'find_member') == [{'q': '@jomarsh'}], asks(pg, 'find_member'))
        shot(pg, 'handle')
        answers(pg, answer(cities=['Lima'], counts=dict.fromkeys(KINDS, 0))); pg.locator('.searchline .btn').click(); option(pg, 'linked', 'contact')
        check('a filter that can’t be answered for them leaves them out', rows(pg) == [] and 'Nothing here with that filter on.' in text(pg), text(pg)); c.close()
        c, pg = start({'search_v2': MARK, 'find_member': [dict(JO, matched='business'), dict(JO, handle='jomarsh2')]}, '#/search/@jomarsh')
        check('only its handle row counts', 'Nothing for “@jomarsh” yet.' in text(pg) and 'Jo Marsh' not in text(pg), text(pg)); c.close()
        c, pg = start({'search_v2': answer(people=[person('jomarsh', 'Jo Marsh', id='p9', roles='Music supervisor')]), 'find_member': [dict(JO, roles='Music supervisor')]}, '#/search/@jomarsh')
        check('someone the search found too is there once', len(rows(pg)) == 1 and chips(pg) == ['All 1', 'People 1'], (rows(pg), chips(pg))); c.close()
        c, pg = start({'search_v2': WINE, 'find_member': [JO]}, '#/search/jo@post.example')
        for q in ('ana@post.example', '@ana@post.example', '@post.example', '@jomarsh wine', 'jomarsh', '@', '@j', '＠jo＠post.example'): type_(pg, q)
        check('nothing but one whole @handle is looked up, an address least of all', not asks(pg, 'find_member'), asks(pg, 'find_member'))
        for q in ('koa@post.example', '+64 21 555 0100'):   # your own contact, by something on their card
            answers(pg, answer(people=[{'kind': 'offline', 'id': 'o1', 'title': 'Koa Reid', 'sub': 'Studio', 'company': 'Studio', 'roles': None, 'city': None}])); type_(pg, q)
            check(f'{q}: searched as typed, and who it finds is an ordinary row', asks(pg)[-1]['q'] == q and rows(pg) == ['Koa Reid Studio Open'] and not asks(pg, 'find_member'), (asks(pg)[-1], rows(pg)))
        answers(pg, answer()); type_(pg, 'ana@post.example')
        pg.wait_for_timeout(900)
        check('an address nobody comes up for: the drawn page, and never sent as a handle', text(pg, '.results') == NOBODY.replace('{q}', 'ana@post.example') and not asks(pg, 'find_member'), text(pg))
        type_(pg, '＠jomarsh'); check('full-width letters are the same handle', asks(pg, 'find_member') == [{'q': '@jomarsh'}], asks(pg, 'find_member')); c.close()
        FAIL = "window.__rpcFailIf = n => n === 'find_member';"
        c, pg = start({'search_v2': MARK, 'find_member': [JO]}, '#/search/@jomarsh', init=FAIL)
        check('a lookup that fails never says nobody, in the same box as any other failure', text(pg, '.results .searchbox') == 'Couldn’t look up @jomarsh It’s probably your connection. Try again' and pg.locator('.searchbox strong').inner_text() == 'Couldn’t look up @jomarsh' and 'Nothing for' not in text(pg), text(pg)); shot(pg, 'handle-failed')
        FOCUS = "document.querySelector('.results').contains(document.activeElement)"
        pg.locator('.results .btn').press('Enter'); pg.wait_for_timeout(300)
        check('Try again, failing again: the keyboard stays with the results', 'Couldn’t look up' in text(pg) and pg.evaluate(FOCUS), pg.evaluate('document.activeElement.tagName'))
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.results .btn').press('Enter'); pg.wait_for_timeout(300)
        check('and when it works', pg.evaluate(FOCUS), pg.evaluate('document.activeElement.tagName'))
        check('and can be tried again', rows(pg) == ['Jo Marsh @jomarsh Open'], rows(pg)); c.close()
        c, pg = start({'search_v2': WINE, 'find_member': [JO]}, '#/search/@jomarsh', init=FAIL)
        check('what the search found stays', len(rows(pg)) == 9 and 'Couldn’t look up' in text(pg), text(pg)); c.close()

        # 7b. A whole email address: asked for once they stop typing it or press Enter, twice over (the first call only counts it)
        LEE = {'lee@longwhite.example': {'state': 'found', 'person': {'id': 'p7', 'handle': 'leeward', 'name': 'Lee Ward', 'avatar_path': None}}, 'over@post.example': {'state': 'limit'}}
        def mail(hsh='#/search', init='', lang='en', rpc=None, **more): return start({'search_v2': answer(), 'find_member': [JO], **(rpc or {})}, hsh, lang, init='window.__MOCK.byEmail = ' + json.dumps(LEE) + ';' + init, **more)
        def enter(pg, words): pg.locator('.searchpage input[type=search]').fill(words); pg.locator('.searchpage input[type=search]').press('Enter'); pg.wait_for_timeout(300)
        def mails(pg): return [a['p_email'] for a in asks(pg, 'member_by_email')]
        LEEMAIL = 'lee@longwhite.example'
        c, pg = mail('#/search/' + LEEMAIL)
        check('a whole address finds them, as drawn: heading, name, handle and picture; no chips, number or Open', text(pg, '.results') == 'PEOPLE LW Lee Ward @leeward' and heads(pg) == ['People'] and not chips(pg) and not pg.locator('.searchline').is_visible() and not pg.locator('.results mark').count(), (text(pg), chips(pg)))
        check('the row opens their page, and it’s read out', pg.locator('.results a').get_attribute('href') == '#/m/leeward' and said(pg) == [f'1 person for “{LEEMAIL}”'], (said(pg), pg.locator('.results').inner_html()))
        check('two calls, with the address alone', asks(pg, 'member_by_email') == [{'p_email': LEEMAIL}] * 2 and not asks(pg, 'find_member'), asks(pg, 'member_by_email')); shot(pg, 'email')
        enter(pg, LEEMAIL); enter(pg, '  LEE＠longwhite.example '); check('never twice for the same one while the page is open', mails(pg) == [LEEMAIL] * 2 and rows(pg) == ['Lee Ward @leeward'], mails(pg))
        enter(pg, 'sam@post.example'); check('nobody, as drawn', text(pg, '.results') == NOBODY.replace('{q}', 'sam@post.example') and said(pg) == ['Nobody comes up for “sam@post.example”'] and len(mails(pg)) == 4, (text(pg), mails(pg))); shot(pg, 'email-nobody')
        enter(pg, 'over@post.example'); check('the day’s limit', text(pg, '.results') == LIMIT and said(pg) == [LIMIT], (text(pg), said(pg))); shot(pg, 'email-limit')
        enter(pg, 'lee@longwhite.example'); enter(pg, 'over@post.example'); check('what came before is still known, without asking', len(mails(pg)) == 6 and text(pg, '.results') == LIMIT, mails(pg))
        check('no address is kept in the last searches', kept(pg) is None, kept(pg)); c.close()
        # typing
        c, pg = mail(); box = pg.locator('.searchpage input[type=search]')
        # typed inside the page, on its own clock: a slow machine can't make a pause of it
        box.evaluate("async (i, parts) => { for (const v of parts) { i.value = v; i.dispatchEvent(new Event('input')); await new Promise(r => setTimeout(r, 400)); } window.__before = [(window.__rpcs || []).filter(r => r.fn === 'member_by_email').length, document.querySelector('.results').innerText]; }", ['lee', 'lee@', 'lee@longwhite', 'lee@longwhite.ex', 'lee@longwhite.exampl', LEEMAIL])
        check('nothing is asked while they type, not for an address that’s whole so far either', pg.evaluate('window.__before') == [0, 'Loading…'], pg.evaluate('window.__before'))
        pg.wait_for_timeout(1500); check('once they stop, the whole one is', mails(pg) == [LEEMAIL] * 2 and rows(pg) == ['Lee Ward @leeward'], (mails(pg), text(pg)))
        box.evaluate("i => { i.value = 'sam@post.example'; i.dispatchEvent(new Event('input')); }"); box.press('Enter'); pg.wait_for_timeout(1200); check('Enter asks at once, and the pause asks nothing more', mails(pg)[2:] == ['sam@post.example'] * 2, mails(pg))
        type_(pg, 'lee@longwhite.example wine'); pg.wait_for_timeout(900); check('an address with something beside it isn’t one', len(mails(pg)) == 4, mails(pg)); c.close()
        # failing
        c, pg = mail('#/search/' + LEEMAIL, init="window.__rpcFailIf = n => n === 'member_by_email';")
        check('a call that fails never says nobody', text(pg, '.results') == f'Couldn’t look up {LEEMAIL} It’s probably your connection. Try again', text(pg)); shot(pg, 'email-failed')
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.results .btn').press('Enter'); pg.wait_for_timeout(300)
        check('Try again takes both calls, and the keyboard stays', rows(pg) == ['Lee Ward @leeward'] and pg.evaluate("document.querySelector('.results').contains(document.activeElement)"), text(pg)); c.close()
        c, pg = mail('#/search/' + LEEMAIL, init="window.__rpcFailIf = n => n === 'member_by_email' && window.__rpcs.filter(r => r.fn === n).length > 1;")
        check('the second call failing is a failure', 'Couldn’t look up' in text(pg) and 'Nobody' not in text(pg), text(pg)); c.close()
        for what, a in (('again', {'state': 'again'}), ('something unknown', {'state': 'later'}), ('nothing', None), ('found, and nobody in it', {'state': 'found'})):
            c, pg = mail('#/search/' + LEEMAIL, init="Object.defineProperty(window.__MOCK.rpc, 'member_by_email', { value: " + json.dumps(a) + ' });' if a else "window.__MOCK.byEmail = {}; window.__MOCK.byEmail['" + LEEMAIL + "'] = { state: null };")
            check(f'a second answer of {what}: a failure, never nobody', 'Couldn’t look up' in text(pg) and 'Nobody' not in text(pg) and len(mails(pg)) == (2 if what in ('again', 'nothing') else 1), (text(pg), mails(pg)))
            if what == 'again': pg.locator('.results .btn').click(); pg.wait_for_timeout(300); check('and Try again asks the same way', len(mails(pg)) == 4 and 'Couldn’t look up' in text(pg), mails(pg))
            c.close()
        c, pg = mail('#/search/' + LEEMAIL, init="window.__rpcError = { member_by_email: { code: 'PGRST202', message: 'Could not find the function', status: 404 } };")
        check('a database from before the call: the ordinary page', f'Nothing for “{LEEMAIL}” yet.' in text(pg) and 'Looking for a person?' in text(pg), text(pg)); c.close()
        # beside what the search found
        KOA = answer(people=[{'kind': 'offline', 'id': 'o1', 'title': 'Koa Reid', 'sub': 'Studio', 'company': 'Studio', 'roles': None, 'city': None}])
        c, pg = mail('#/search/' + LEEMAIL, rpc={'search_v2': KOA}); check('beside your own contact: both, with the chips', rows(pg) == ['Lee Ward @leeward', 'Koa Reid Studio Open'] and chips(pg) == ['All 2', 'People 2'], (rows(pg), chips(pg)))
        enter(pg, 'over@post.example'); check('at the limit, what the search found stays', text(pg, '.results').startswith(LIMIT) and rows(pg) == ['Koa Reid Studio Open'], text(pg))
        enter(pg, 'sam@post.example'); check('found by the search, and nobody by the address: no word of it', rows(pg) == ['Koa Reid Studio Open'] and 'Nobody' not in text(pg), text(pg)); c.close()
        c, pg = mail('#/search/' + LEEMAIL, rpc={'search_v2': answer(people=[person('leeward', 'Lee Ward', id='p7', connected=True, roles='Driver')])}); check('someone the search found too is there once', len(rows(pg)) == 1 and 'Driver' in rows(pg)[0], rows(pg)); c.close()
        # late
        c, pg = mail(init='window.__hold = { member_by_email: true };'); enter(pg, LEEMAIL); check('still being looked up: not "nobody" yet', text(pg, '.results') == 'Loading…', text(pg)); enter(pg, LEEMAIL); check('Enter again while it’s out asks nothing more', len(mails(pg)) == 1, mails(pg))
        type_(pg, 'wime'); pg.evaluate("window.__release('member_by_email')"); pg.wait_for_timeout(300); check('a late one changes nothing', 'Lee Ward' not in text(pg) and 'Nothing for “wime” yet.' in text(pg), text(pg))
        enter(pg, LEEMAIL); check('and is there when they go back to it', rows(pg) == ['Lee Ward @leeward'] and len(mails(pg)) == 2, (rows(pg), mails(pg))); c.close()

        # 8. A read that fails, and answers that come late
        c, pg = start({'search_v2': WINE}, '#/search/wine', init="window.__rpcFailIf = n => n === 'search_v2';")
        wait_until(pg, "!!document.querySelector('.searchbox')")
        check('a failed read says so, never "nothing"', text(pg, '.results') == 'Couldn’t load this It’s probably your connection. Nothing’s been lost. Try again', text(pg)); shot(pg, 'failed')
        pg.locator('.searchbox .btn').press('Enter'); pg.wait_for_timeout(500)
        check('Try again there, failing again: the keyboard stays with the results', 'Couldn’t load this' in text(pg) and pg.evaluate("document.querySelector('.results').contains(document.activeElement)"), pg.evaluate('document.activeElement.tagName'))
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.searchbox .btn').press('Enter'); pg.wait_for_timeout(300)
        check('Try again reads it, and the keyboard is still there', len(rows(pg)) == 9 and pg.evaluate("document.querySelector('.results').contains(document.activeElement)"), (text(pg), pg.evaluate('document.activeElement.tagName'))); c.close()
        c, pg = start({'search_v2': None}, '#/search/wine')
        check('no answer at all is a failure too', 'Couldn’t load this' in text(pg) and 'Nothing for' not in text(pg), text(pg)); c.close()
        c, pg = start({'search_v2': NIGHT}, '#/search/night/events')
        pg.evaluate("window.__rpcFailIf = n => n === 'search_v2'"); pg.locator('.more').click(); wait_until(pg, "!!document.querySelector('.searchbox')")
        check('Show more that fails keeps the rows', len(rows(pg)) == 5 and 'Couldn’t load this' in text(pg), text(pg)); shot(pg, 'more-failed')
        pg.locator('.searchbox .btn').press('Enter'); pg.wait_for_timeout(500)
        check('Try again there, failing again: the keyboard stays with the results', 'Couldn’t load this' in text(pg) and pg.evaluate("document.querySelector('.results').contains(document.activeElement)"), pg.evaluate('document.activeElement.tagName'))
        check('the box it says so in is pale pink', pg.locator('.searchbox').evaluate('e => getComputedStyle(e).backgroundColor') == 'rgb(253, 242, 248)'); c.close()
        c, pg = start({'search_v2': WINE}, '#/search', init='window.__hold = { search_v2: true };')
        type_(pg, 'wine'); check('while it loads', text(pg, '.results') == 'Loading…', text(pg)); shot(pg, 'loading')
        answers(pg, NONE); pg.evaluate('window.__hold = {}'); type_(pg, 'wime')
        pg.evaluate("window.__release('search_v2')"); pg.wait_for_timeout(300)
        check('a late answer for the words before changes nothing', 'Nothing for “wime” yet.' in text(pg) and not rows(pg), text(pg)); c.close()
        c, pg = start({'search_v2': MARK, 'find_member': [JO]}, '#/search', init='window.__hold = { find_member: true };')
        type_(pg, '@jomarsh'); check('the handle still being looked up: not "nothing" yet', text(pg, '.results') == 'Loading…', text(pg))
        type_(pg, 'wime'); pg.evaluate("window.__release('find_member')"); pg.wait_for_timeout(300)
        check('nor does a late lookup', 'Jo Marsh' not in text(pg) and 'Nothing for “wime” yet.' in text(pg), text(pg)); c.close()

        # 9. Old addresses
        old = json.dumps({'f': {'met_at': 'e1', 'tag': 'sync', 'linked': 'following', 'when': 'week', 'talked': 'month', 'city': 'Auckland'}, 's': 'last_talked'}).replace(' ', '')
        c, pg = start({'search_v2': WINE}, '#/search/wine/people/' + old); a = asks(pg)[-1]
        check('an old address opens, and filters that went are dropped', a['p_kind'] == 'people' and a['p_filters'] == {'city': 'Auckland'} and a['p_sort'] is None and len(rows(pg)) == 2, a); c.close()
        for h_ in ('wine/people/nonsense', 'wine/people/null', 'wine/people/%5B1%5D', 'wine/people/{"f":7,"s":{}}', 'wine/nothing', '50%', 'wine/people/{"f":{"city":{"a":1},"when":["month"]}}'):
            c, pg = start({'search_v2': WINE}, '#/search/' + h_); check(f'the address {h_} opens', len(rows(pg)) >= 2 and asks(pg)[-1]['p_filters'] == {}, (text(pg), asks(pg))); c.close()
        c, pg = start({'search_v2': answer(counts={'notes': 2}, total=2, notes=WINE['results']['notes'])}, '#/search//notes')
        check('a kind with no words lists it all', asks(pg)[-1]['q'] == '' and asks(pg)[-1]['p_kind'] == 'notes' and len(rows(pg)) == 2 and line(pg) == '2 notes' and chips(pg)[:3] == ['All', 'People', 'Notes'], (chips(pg), line(pg))); shot(pg, 'browse'); c.close()
        # a filter stays as the words are cleared: what it can't be asked of has no chip then either, and the line still says so
        c, pg = start({'search_v2': NIGHT}, '#/search/night/events/' + f); type_(pg, '')
        check('the words cleared, a city still on: no chip for what’s left out, and the line', asks(pg)[-1]['q'] == '' and chips(pg) == ['All', 'People', 'Businesses', 'Events'] and pg.locator('.searchout').inner_text() == CITY and heads(pg) == ['Events'], (chips(pg), heads(pg), text(pg))); shot(pg, 'browse-city')
        pg.get_by_role('button', name='Take off Auckland').click(); pg.wait_for_timeout(300)
        check('the city off: their chips are back, and the line goes', chips(pg)[:7] == ['All', 'People', 'Notes', 'Businesses', 'Events', 'Wires', 'Boards'] and not pg.locator('.searchout').is_visible(), chips(pg)); c.close()
        # in Spanish and Japanese: one kind left out, and three
        for lang, one, three, other in (('es-419', 'No aparecen porque no tienen ciudad: notas.', 'No aparecen porque no tienen ciudad: notas, wires y tableros.', 'Este filtro no se aplica a esto, así que no aparece: notas y eventos.'),
                                        ('ja', 'メモには都市がないため、表示していません。', 'メモ、ワイヤー、ボードには都市がないため、表示していません。', 'メモ、イベントはこの絞り込みに対応していないため、表示していません。')):
            for left, picks, want_ in (({'notes': 2}, {'city': 'Auckland'}, one), ({'notes': 2, 'wires': 1, 'boards': 1}, {'city': 'Auckland'}, three), ({'notes': 2, 'events': 3}, {'linked': 'contact'}, other)):
                c, pg = start({'search_v2': answer(cities=['Auckland'], counts={'people': 1, **left}, people=[BEN])}, '#/search/night/all/' + json.dumps({'f': picks}).replace(' ', ''), lang)
                check(f'{lang}: the left-out line, {len(left)} kinds', pg.locator('.searchout').inner_text() == want_, pg.locator('.searchout').inner_text()); c.close()

        # 10. The database from before part 1
        c, pg = start({'search_v2': before(WINE)}, '#/search/wine')
        check('before part 1: rows and numbers, and no wires', chips(pg) == ['All 8', 'People 2', 'Notes 2', 'Businesses 1', 'Events 2', 'Boards 1'] and len(rows(pg)) == 8, chips(pg))
        check('before part 1: no filter with every kind showing', not pg.locator('.searchline .btn').is_visible())
        x = before(NIGHT); x['facets'] = {'cities': ['Auckland', 'Lima']}; answers(pg, x); chip(pg, 'Events').click(); pg.wait_for_timeout(300); pg.locator('.searchline .btn').click(); option(pg, 'city', 'Lima')
        check('before part 1: a picked kind filters, and says how many', asks(pg)[-1]['p_filters'] == {'city': 'Lima'} and line(pg) == '10 results for “wine”' and pg.locator('.more').count() == 1, (asks(pg)[-1], line(pg)))
        answers(pg, before(NONE)); type_(pg, 'wime'); check('before part 1: nothing found', 'Nothing for “wime” yet.' in text(pg) and 'Did you mean' not in text(pg), text(pg)); c.close()

        NOWIRES = "Object.defineProperty(window, '__rpcError', { value: { get search_v2() { const a = window.__rpcs[window.__rpcs.length - 1].args; return a.p_kind === 'wires' ? { code: 'P0001', message: 'unknown kind', status: 400 } : undefined; } } });"
        c, pg = start({'search_v2': before(WINE)}, '#/search/wine/wires', init=NOWIRES); pg.wait_for_timeout(300)
        check('before part 1: an address for Wires shows everything', [a['p_kind'] for a in asks(pg)] == ['wires', 'all'] and len(rows(pg)) == 8 and pg.url.endswith('#/search/wine'), (asks(pg), text(pg))); c.close()

        # 11. Rows at the edges: a note with no page to open, someone blocked, an event you logged, one long gone, Help
        odd = answer(people=[person('sam', 'Sam Ito', sub='', blocked=True), {'kind': 'offline', 'id': 'o1', 'title': 'Koa Reid', 'sub': 'Studio', 'company': 'Studio', 'roles': None, 'city': None}],
                     notes=[{'id': 'n1', 'body': 'Good talk', 'happened_on': '2026-12-01', 'links': [{'kind': 'event', 'id': EV % 1, 'name': None}]}],
                     events=[{'kind': 'log', 'id': 'l1', 'title': 'Studio talk', 'translations': None, 'at': '2026-12-01T00:00:00Z', 'timezone': None, 'venue': 'Koa’s', 'city': None, 'sub': 'Koa’s', 'rsvp': None, 'hosting': False},
                             event(2, 'Old talk', '2024-05-02T07:00:00Z', None, 'not_going'), event(3, 'Our talk', '2027-01-20T07:00:00Z', 'Whammy Bar', 'going', hosting=True, timezone='Not/AZone')],
                     help=[{'slug': 'talks', 'title': 'Talking to people', 'section': 'meeting', 'locale': 'en'}])
        c, pg = start({'search_v2': odd}, '#/search/talk'); r = rows(pg)
        check('someone you blocked: Blocked, and Open', r[0] == 'Blocked Sam Ito @sam Open', r[0])
        check('someone not on the app opens your page for them', pg.locator('.results a').nth(1).get_attribute('href') == '#/person/o1' and r[1] == 'Koa Reid Studio Open', r[1])
        check('a note with nothing you can open has no Open', r[2] == '1 Dec “Good talk”', r[2])
        check('something you logged: its day, no time', 'Only you see this Studio talk Tue · Koa’s' in r[3] and ' 1 ' in r[3] + ' ', r[3])
        check('an event from another year says which', 'Can’t make it Old talk Thu 2 May 2024 · 7pm · Auckland' in r[4], r[4])
        check('one you run', 'Hosting Our talk' in r[5] and 'Whammy Bar' in r[5], r[5])
        check('Help is last, under its own heading', heads(pg)[-1] == 'Help' and r[-1] == 'Talking to people' and pg.locator('.results a').last.get_attribute('href') == '#/help/talks', (heads(pg), r[-1])); shot(pg, 'edges'); c.close()

        # 12. Japanese and Spanish, at phone size
        if W == 390:
            for lang in ('ja', 'es-419'):
                w = WORDS[lang]
                for name, rpc, h_, last in (('all', WINE, 'wine', None), ('one', NIGHT, 'night/events/' + f, None), ('none', NONE, 'wime', None), ('more', NIGHT_ALL, 'night', None), ('start', WINE, '', {'by': 'u1', 'list': ['wine cellar', 'sync supervisor', 'Ted Bern']}), ('filter', WINE, 'wine/all/' + f, None), ('filtered-out', answer(counts=COUNTS, found=dict.fromkeys(KINDS, 0)), 'night/all/' + f, None), ('handle', MARK, '@jomarsh', None), ('failed', None, 'wine', None)):
                    c, pg = start({'search_v2': rpc, 'find_member': [JO]}, '#/search/' + h_, lang, last=last)
                    if name == 'filter': pg.locator('.searchline .btn').click(); pg.wait_for_timeout(100); cut = pg.locator('.filtersheet select').evaluate_all(FITS); check(f'{lang}: nothing in the sheet is cut off', cut == [], cut)
                    x = pg.inner_text('.searchpage'); check(f'{lang} {name}: no words left out', 'search.' not in x and '{' not in x and 'null' not in x and 'undefined' not in x, x)
                    if name == 'one': check(f'{lang}: the count line', line(pg) == w['search.for'].replace('{what}', w['search.count'].replace('{count}', '10')).replace('{q}', 'night'), line(pg))
                    shot(pg, f'{name}-{lang}'); c.close()
                for name, q in (('email', LEEMAIL), ('email-nobody', 'sam@post.example'), ('email-limit', 'over@post.example')):
                    c, pg = mail('#/search/' + q, lang=lang); x = text(pg)
                    check(f'{lang} {name}: its own words', {'email': 'Lee Ward', 'email-nobody': w['search.nobody'].replace('{q}', q) + ' ' + w['search.nobody_body'], 'email-limit': w['search.email_limit']}[name] in x and 'search.' not in x, x); shot(pg, f'{name}-{lang}'); c.close()
print('errors:', errs)
