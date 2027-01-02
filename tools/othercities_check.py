# Other cities (new-look 103 part 1): the tags on the profile and on the cities page (#/profile/cities, and /add with the search
# open), and the search for any city or town. Main cities show at once and the rest follow, each place once; only the words typed
# are sent; a pick and a remove save at once and end as the member last asked; nobody but the member sees any of it.
# The map service is never called: a stand-in here answers for it.
# Usage: python3 tools/othercities_check.py [390|1280]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
from urllib.parse import urlsplit, parse_qsl
import json, os, sys
stub = open('tools/stub-supabase.js', encoding='utf-8').read()
WORDS = {l: json.load(open(f'docs/app/i18n/{l}.json', encoding='utf-8')) for l in ('en', 'ja', 'es-419')}
EN = WORDS['en']
SHOTS = os.environ.get('FS_SHOTS', '/tmp/k')
os.makedirs(SHOTS, exist_ok=True)
ME = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Biz builder', 'company': 'Box Brats', 'about': {}, 'interests': [], 'locale': 'en', 'city': 'Auckland', 'find_level': 'anyone'}
NELL = {'id': 'u2', 'handle': 'nell', 'first_name': 'Nell', 'last_name': 'Ito', 'about': {}, 'interests': [], 'locale': 'en', 'city': 'Lima', 'find_level': 'anyone'}
def city(name, code, region=None, main=True, id=None): return {'id': id or 'city-' + name, 'name': name, 'region': region, 'country_code': code, 'main': main or None, 'osm_type': 'R', 'osm_id': None}
CITIES = [city('Auckland', 'NZ', 'Auckland'), city('Hannover', 'DE', 'Lower Saxony'), city('Hong Kong', 'HK', 'Hong Kong'), city('Lima', 'PE', 'Department of Lima'), city('Melbourne', 'AU', 'Victoria'), city('New York City', 'US', 'New York'),
          city('Osaka', 'JP', 'Osaka Prefecture'), city('Portland', 'US', 'Oregon'), city('Tokyo', 'JP'), city('Washington DC', 'US', 'District of Columbia'), city('Wellington', 'NZ', 'Wellington'),
          city('Springfield', 'US', 'Ohio', False, 'sp-oh'), city('Springfield', 'US', 'Texas', False, 'sp-tx'), city('Hamilton', 'CA', 'Ontario', False, 'ham-on')]
ids = iter(range(5000, 9999))
def place(name, code, region=None, kind='city', **more):
    p = {'osm_type': 'R', 'osm_id': next(ids), 'osm_key': 'place', 'osm_value': kind, 'type': 'city', 'countrycode': code, 'name': name, 'country': 'as the map says it', **more}
    if region: p['state'] = region
    return {'type': 'Feature', 'geometry': {'type': 'Point', 'coordinates': [1, 2]}, 'properties': p}
FOUND = {
    'welling': [place('Wellington', 'NZ', 'Wellington'), place('Wellingborough', 'GB', 'England', 'town'), place('Wellington', 'US', 'Colorado', 'town'), place('Wellington', 'GB', 'England', 'town'), place('Wellington', 'GB', 'England', 'town'), place('Wellington', 'AU', 'New South Wales', 'village')],
    'hamilton': [place('Hamilton', 'CA', 'Ontario'), place('Hamilton', 'GB', 'Scotland', 'town'), place('Hamilton', 'NZ', 'Waikato')],
    'portland': [place('Portland', 'US', 'Oregon'), place('Portland', 'US', 'Maine'), place('Portland', 'AU', 'Victoria', 'town')],
    'new york': [place('New York', 'US', 'New York')], 'washington': [place('Washington', 'US', 'District of Columbia'), place('Washington', 'US', 'Pennsylvania', 'town')],
    'hanover': [place('Hanover', 'DE', 'Lower Saxony'), place('Hanover', 'US', 'Pennsylvania', 'town')], 'hannover': [place('Hanover', 'DE', 'Lower Saxony')],
    'many': [place(f'Manyton {i}', 'US', 'Ohio') for i in range(60)],
    'hong kong': [place('Hong Kong', 'CN', 'Hong Kong')],
    '東京': [place('Tokyo', 'JP', kind='province')], '名古屋': [place('Nagoya', 'JP', 'Aichi Prefecture')], 'とうきょう': [],
    'san jose': [place('San José', 'US', 'California'), place('San José', 'US', 'New Mexico', 'village'), place('San José', 'CR', 'San José Province')],
    'napier': [place('Napier', 'NZ', "Hawke's Bay")], 'mel': [place('Melbourne', 'AU', 'Victoria'), place('Melton', 'AU', 'Victoria')],
    'odd': [place('Oddtown', 'usa'), place('', 'US'), place('Oddton', 'US', osm_id=0), place('Oddham', 'US', osm_type='X'), place('Oddway', 'US', osm_key='highway'), place('Odd' * 50, 'US'), {'type': 'Feature'}, place('Oddville', 'US', kind='suburb'), place('Odda', 'NO', kind='town')],
    'san cris': [place('San Cristóbal de las Casas', 'MX', 'Chiapas')],
}
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
errs = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def check(ok, what, got=''):
        if not ok: errs.append(f'{W}: {what}' + (f': {got}' if got != '' else ''))
    asked = []        # every request that went to the map service: (its address, its headers)
    how = {}          # what the stand-in does: { 'fail': n } answers 503 n times, { 'hang': n } never answers n times, { 'hold': words } keeps that answer back
    kept = []
    def photon(r):
        asked.append((r.request.url, r.request.headers)); q = dict(parse_qsl(urlsplit(r.request.url).query)).get('q', '')
        for k in ('fail', 'hang', 'wrong'):
            if how.get(k):
                how[k] -= 1
                if k == 'hang': return
                return r.fulfill(status=503 if k == 'fail' else 200, headers={'access-control-allow-origin': '*'}, body='busy')
        go = lambda: r.fulfill(status=200, content_type='application/json', headers={'access-control-allow-origin': '*'}, body=json.dumps({'type': 'FeatureCollection', 'features': FOUND.get(q.lower(), [])}))
        kept.append(go) if how.get('hold') == q else go()
    def start(path='profile/cities/add', others=('city-Tokyo',), before='', wait=700, slow=4000, **me):
        how.clear(); kept.clear(); asked.clear()
        mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'otherCities': {'u1': list(others), 'u2': ['city-Osaka']},
                'tables': {'profiles': [{**ME, **me}, dict(NELL)], 'cities': [dict(c) for c in CITIES], 'profile_private': [], 'businesses': [], 'business_members': [], 'work_emails': [], 'connections': []},
                'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_card_token': 't'}}
        ctx = b.new_context(viewport={'width': W, 'height': 844 if W < 900 else 900})
        ctx.add_init_script('window.__dbTiming = { limitMs: 500, pauseMs: 5 }; window.__lookTiming = { typingMs: 120, limitMs: ' + str(slow) + ', pauseMs: 5 }; window.__MOCK=' + json.dumps(mock) + ';' + before)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        ctx.route('https://photon.komoot.io/**', photon)
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        pg.goto(BASE + '/app/#/' + path); pg.wait_for_timeout(wait)
        return ctx, pg
    CALLS = ('other_city_add', 'other_city_add_searched', 'other_city_remove')
    def sent(pg): return [(c['fn'], c['args']) for c in pg.evaluate('window.__rpcs || []') if c['fn'] in CALLS]
    def text(l): return ' '.join(l.inner_text().split())
    def shot(pg, name): pg.screenshot(path=f'{SHOTS}/{name}-{W}.png', full_page=True)
    def tags(pg): return [' '.join(x.split()) for x in pg.locator('.citytags .citytag').all_inner_texts()]
    def stored(pg, who='u1'): return pg.evaluate(f"(window.__MOCK.otherCities || {{}}).{who}")
    def rows(pg): return [' | '.join(x.split('\n')) for x in pg.locator('.othercity .cityopt:visible').all_inner_texts()]
    def note(pg): l = pg.locator('.othercity .citynote:visible'); return text(l) if l.count() else ''
    def box(pg): return pg.locator('.othercity input')
    def add(pg): return pg.locator('main').get_by_role('button', name=EN['cities.other_add'], exact=True)
    def said(pg): l = pg.locator('.citytags ~ div > .notsaved:visible'); return text(l) if l.count() else ''
    def limit(pg): l = pg.locator('.citylimit:visible'); return text(l) if l.count() else ''
    def focused(l): return l.evaluate('e => e === document.activeElement')
    def off(pg, name): return pg.get_by_role('button', name=EN['cities.remove'].replace('{city}', name), exact=True)
    def find(pg, words, wait=380): box(pg).fill(words); pg.wait_for_timeout(wait); return rows(pg)
    def flashes(pg): return pg.locator('.flash', has_text='Saved').count()
    DOWN, NOTHING, LOOKING = (EN['cities.down'] + ' ' + EN['cities.down_text'], EN['cities.nothing'] + ' ' + EN['cities.nothing_text'], EN['cities.looking'])

    for W in widths:
        # 1. the profile: the tags, taking one off, and the button that opens the search on the cities page
        ctx, pg = start('profile', others=('city-Tokyo', 'city-Wellington')); sec = pg.locator('#cities')
        check(text(sec) == 'CITIES Change Auckland, New Zealand · ' + EN['cities.main_line'] + ' Other cities Tokyo, Japan Wellington, New Zealand Add a city ' + EN['cities.other_hint'], 'the section', text(sec))
        X = "() => { const i = document.querySelector('.citytag .cityx .icon').getBoundingClientRect(), b = document.querySelector('.citytag .cityx').getBoundingClientRect(); return [i.width, i.height, b.width] }"
        check(pg.evaluate(X) == [12, 12, 32], 'the X is drawn at 12', pg.evaluate(X))
        check('wires' not in text(sec), 'the line that isn’t true yet is left out'); shot(pg, 'Profile-others')
        off(pg, 'Tokyo, Japan').click(); check(tags(pg) == ['Wellington, New Zealand'], 'a tag goes at once', tags(pg)); check(focused(off(pg, 'Wellington, New Zealand')), 'the focus is on the next one')
        pg.wait_for_timeout(300); check(sent(pg) == [('other_city_remove', {'p_city': 'city-Tokyo'})] and stored(pg) == ['city-Wellington'] and flashes(pg) == 1, 'and is saved', sent(pg))
        check(focused(off(pg, 'Wellington, New Zealand')), 'and the focus stays there when the answer comes')
        off(pg, 'Wellington, New Zealand').click(); pg.wait_for_timeout(300); check(tags(pg) == [] and focused(add(pg)), 'the last one: the focus is on Add a city'); shot(pg, 'Profile-none-yet')
        add(pg).click(); pg.wait_for_timeout(700)
        check(pg.url.endswith('#/profile/cities/add') and pg.locator('main h1').inner_text() == 'Cities' and focused(box(pg)), 'Add a city opens the search, focused', pg.url); ctx.close()

        # 2. the cities page: closed, open, one letter, looking, and what a pick does
        ctx, pg = start('profile/cities'); other = pg.locator('.citysec').nth(1)
        check(text(other) == 'OTHER CITIES ' + EN['cities.other_hint'] + ' Tokyo, Japan Add a city' and not box(pg).count(), 'the page, closed', text(other)); check(pg.evaluate(X)[:2] == [16, 16], 'the X is drawn at 16 here', pg.evaluate(X)); shot(pg, 'Cityfind-others-closed')
        add(pg).click(); check(focused(box(pg)) and not add(pg).count() and not rows(pg) and not note(pg), 'open: the box alone'); check(box(pg).get_attribute('placeholder') == EN['cities.other_find'], 'its hint')
        find(pg, 'w'); check(not rows(pg) and not note(pg) and not asked, 'one letter shows and sends nothing', rows(pg))
        how['hold'] = 'mel'; find(pg, 'mel', 10); check(rows(pg) == ['Melbourne | Australia'] and note(pg) == LOOKING, 'main cities at once', [rows(pg), note(pg)])
        pg.keyboard.press('ArrowDown'); pg.wait_for_timeout(300); shot(pg, 'Cityfind-looking'); check(len(asked) == 1 and len(kept) == 1, 'asked once', len(asked)); kept.pop()(); pg.wait_for_timeout(150)
        check(rows(pg) == ['Melbourne | Australia', 'Melton | Victoria, Australia'] and not note(pg), 'the others follow', [rows(pg), note(pg)])
        check(pg.locator('.cityopt[aria-selected=true] strong').inner_text() == 'Melbourne', 'the row picked out stays picked out')
        check(find(pg, 'welling') == ['Wellington | New Zealand', 'Wellingborough | England, United Kingdom', 'Wellington | Colorado, United States', 'Wellington | England, United Kingdom'], 'each place once, no village', rows(pg)); shot(pg, 'Cityfind-found')
        pg.locator('.othercity .cityopt', has_text='Colorado').click(); pg.wait_for_timeout(400)
        want = FOUND['welling'][2]['properties']
        check(sent(pg) == [('other_city_add_searched', {'p_name': 'Wellington', 'p_region': 'Colorado', 'p_country': 'US', 'p_osm_type': 'R', 'p_osm_id': want['osm_id'], 'p_kind': 'town'})], 'one that was found, as the map has it', sent(pg))
        check(tags(pg) == ['Tokyo, Japan', 'Wellington, Colorado, United States'] and flashes(pg) == 1 and not box(pg).count() and focused(add(pg)), 'it’s a tag, and the search closes', tags(pg)); check(pg.locator('.citytag').last.inner_text().strip().startswith('Wellington, Colorado'), 'with its region'); shot(pg, 'Cityfind-added')
        add(pg).click(); find(pg, 'Lima'); pg.keyboard.press('ArrowDown'); pg.keyboard.press('Enter'); pg.wait_for_timeout(400)
        check(sent(pg)[-1] == ('other_city_add', {'p_city': 'city-Lima'}) and tags(pg)[-1] == 'Lima, Peru', 'a main one, by the keyboard', sent(pg)[-1])
        add(pg).click(); find(pg, 'tokyo'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(400); check(tags(pg) == ['Tokyo, Japan', 'Wellington, Colorado, United States', 'Lima, Peru'], 'one already there changes nothing', tags(pg))
        add(pg).click(); find(pg, 'lima'); pg.keyboard.press('Escape'); check(not box(pg).count() and focused(add(pg)), 'Escape closes it'); add(pg).click(); pg.locator('.othercity .cityx').click(); check(not box(pg).count() and focused(add(pg)) and len(sent(pg)) == 3, 'and so does the X'); ctx.close()

        # 3. what is sent to the map service: the words, and nothing that says who is asking
        ctx, pg = start(); ctx.add_cookies([{'name': 'x', 'value': 'y', 'url': 'https://photon.komoot.io'}]); find(pg, '  São   Paulo &q=x ')
        check([u for u, _ in asked] == ['https://photon.komoot.io/api/?lang=en&layer=city&q=S%C3%A3o%20Paulo%20%26q%3Dx'], 'the words typed', [u for u, _ in asked])
        check(all(not {'referer', 'cookie', 'authorization', 'apikey'} & set(hd) for _, hd in asked) and 'tim' not in json.dumps(asked).lower().replace('timing', ''), 'no page address, cookie or sign-in', asked)
        box(pg).press('Space'); pg.wait_for_timeout(200); check(len(asked) == 1, 'a space more asks nothing new'); ctx.close()

        # 4. several with one name, ours by another name, Japanese, and rows that won't do
        ctx, pg = start()
        for words, want in [('hamilton', ['Hamilton | Ontario, Canada', 'Hamilton | Scotland, United Kingdom', 'Hamilton | Waikato, New Zealand']),
                            ('portland', ['Portland | Oregon, United States', 'Portland | Maine, United States', 'Portland | Victoria, Australia']),
                            ('new york', ['New York City | United States']), ('washington', ['Washington DC | United States', 'Washington | Pennsylvania, United States']), ('hanover', ['Hannover | Germany', 'Hanover | Pennsylvania, United States']), ('hannover', ['Hannover | Germany']), ('hong kong', ['Hong Kong']),
                            ('東京', ['Tokyo | Japan']), ('名古屋', ['Nagoya | Aichi Prefecture, Japan']), ('san jose', ['San José | California, United States', 'San José | San José Province, Costa Rica']), ('odd', ['Odda | Norway'])]:
            check(find(pg, words) == want and not note(pg), f'“{words}”', [rows(pg), note(pg)])
            if words == 'hamilton': shot(pg, 'Cityfind-several')
        check(find(pg, 'many') == [f'Manyton {i} | Ohio, United States' for i in range(50)], 'fifty rows of an answer are read, no more', len(rows(pg)))
        for words in ('とうきょう', 'Napeir'): check(find(pg, words) == [] and note(pg) == NOTHING, f'“{words}”: nothing found', [rows(pg), note(pg)])
        shot(pg, 'Cityfind-nothing')
        # an answer for words that have gone from the box
        how['hold'] = 'hamilton'; find(pg, 'hamilton', 300); how['hold'] = None; find(pg, 'napier'); kept.pop()(); pg.wait_for_timeout(150); check(rows(pg) == ["Napier | Hawke's Bay, New Zealand"], 'a late answer is dropped', rows(pg))
        n = len(asked); box(pg).fill('na'); box(pg).fill('nap'); box(pg).fill('napi'); pg.wait_for_timeout(350); check(len(asked) == n + 1, 'one question for a run of letters', len(asked) - n); ctx.close()

        # 5. the map service can't be reached: main cities still work
        ctx, pg = start(slow=500)
        for what, does, tries in [('fails', {'fail': 2}, 2), ('never answers', {'hang': 2}, 2), ('answers something else', {'wrong': 2}, 2)]:
            box(pg).fill(''); asked.clear(); how.update(does); check(find(pg, 'napier', 1500) == [] and note(pg) == DOWN and len(asked) == tries, f'it {what}', [note(pg), len(asked)])
        shot(pg, 'Cityfind-down'); how['fail'] = 1; box(pg).fill(''); check(find(pg, 'napier') == ["Napier | Hawke's Bay, New Zealand"], 'one that fails once is asked again')
        how['fail'] = 2; check(find(pg, 'mel') == ['Melbourne | Australia'] and note(pg) == DOWN, 'main cities stand over the words', [rows(pg), note(pg)]); shot(pg, 'Cityfind-down-main')
        pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(400); check(tags(pg) == ['Tokyo, Japan', 'Melbourne, Australia'], 'and can be added', tags(pg)); ctx.close()

        # 6. regions on tags: on every city that isn't a main one, and on a main one where that country has another of the name
        ctx, pg = start('profile/cities', others=('sp-oh', 'ham-on', 'city-Portland')); check(tags(pg) == ['Springfield, Ohio, United States', 'Hamilton, Ontario, Canada', 'Portland, United States'], 'a region on all but the main ones', tags(pg))
        add(pg).click(); find(pg, 'portland'); pg.locator('.othercity .cityopt', has_text='Maine').click(); pg.wait_for_timeout(400)
        check(tags(pg) == ['Springfield, Ohio, United States', 'Hamilton, Ontario, Canada', 'Portland, Oregon, United States', 'Portland, Maine, United States'], 'a second of one name: both say which', tags(pg))
        reads = pg.evaluate("(window.__fromCalls || []).filter(x => x === 'cities').length"); check(reads <= 3, 'the cities list isn’t read each time', reads); ctx.close()
        ctx, pg = start('profile/cities', others=('ham-on', 'city-Portland'), before="window.__readFail = { cities: false };"); pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(400)
        pg.evaluate("window.__readFail = { cities: true }; location.hash = '#/profile/cities'"); pg.wait_for_timeout(500); check(tags(pg) == ['Hamilton, Ontario, Canada', 'Portland, United States'], 'when that can’t be asked, the same', tags(pg)); ctx.close()

        # 7. saves that fail: the list as it stood, and why
        ctx, pg = start(); FAILS = "window.__rpcFailIf = (n) => /^(other_city_|my_other)/.test(n)"; pg.evaluate(FAILS); find(pg, 'lima'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(500)
        check(tags(pg) == ['Tokyo, Japan'] and said(pg) == EN['settings.not_saved'] and box(pg).input_value() == 'lima' and focused(box(pg)) and not flashes(pg), 'an add that fails', [tags(pg), said(pg)]); shot(pg, 'Cityfind-others-notsaved')
        off(pg, 'Tokyo, Japan').click(); check(tags(pg) == [] and not said(pg), 'a remove that fails: gone at once'); pg.wait_for_timeout(500); check(tags(pg) == ['Tokyo, Japan'] and said(pg) == EN['settings.not_saved'], 'and back', [tags(pg), said(pg)])
        pg.evaluate("window.__rpcFailIf = null; window.__rpcError = { other_city_add: { code: '22023', message: 'no such city', status: 400 } }"); n = len(sent(pg)); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(300)
        check(len(sent(pg)) == n + 1 and tags(pg) == ['Tokyo, Japan'] and said(pg) == EN['settings.not_saved'], 'one that’s refused is sent once', len(sent(pg)) - n)
        pg.evaluate('window.__rpcError = null'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(300); check(tags(pg) == ['Tokyo, Japan', 'Lima, Peru'] and not said(pg), 'and then it works'); ctx.close()
        # no answer to an add or a remove: it's sent once, and the list, read with retries, says whether it was saved
        LOST, NEVER, LIST = '__hold', '__rpcHang', "window.__rpcFailIf = (n => { let left = 2; return f => f === n && left-- > 0; })('my_other_cities');"
        for words, fn, name in [('napier', 'other_city_add_searched', "Napier, Hawke's Bay, New Zealand"), ('lima', 'other_city_add', 'Lima, Peru')]:
            ctx, pg = start(); pg.evaluate(f"window.{LOST} = {{ {fn}: true }}; {LIST}"); find(pg, words); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(1200)
            check(tags(pg) == ['Tokyo, Japan', name] and not said(pg) and flashes(pg) == 1 and len(sent(pg)) == 1, f'{fn}: saved though no answer came', [tags(pg), said(pg), len(sent(pg))]); ctx.close()
            ctx, pg = start(); pg.evaluate(f"window.{NEVER} = {{ {fn}: 1 }}; {LIST}"); find(pg, words); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(1200)
            check(tags(pg) == ['Tokyo, Japan'] and len(stored(pg)) == 1 and said(pg) == EN['settings.not_saved'] and not flashes(pg) and len(sent(pg)) == 1, f'{fn}: no answer and not saved', [tags(pg), said(pg), len(sent(pg))])
            pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(300); check(tags(pg) == ['Tokyo, Japan', name] and not said(pg) and len(sent(pg)) == 2, f'{fn}: pressed again, it works', [tags(pg), said(pg)]); ctx.close()
            # another tab in the meantime: it takes the city off again, or adds one of its own
            for what, how_, js, want in [('taken off again', LOST, f"window.__MOCK.otherCities.u1 = ['city-Tokyo']", ['Tokyo, Japan']), ('not saved, and another added', NEVER, "window.__MOCK.otherCities.u1.push('city-Wellington')", ['Tokyo, Japan', 'Wellington, New Zealand'])]:
                ctx, pg = start(); pg.evaluate(f"window.{how_} = {{ {fn}: 1 }}"); find(pg, words); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(150); pg.evaluate(js); pg.wait_for_timeout(1000)
                check(tags(pg) == want and len(stored(pg)) == len(want) and said(pg) == EN['settings.not_saved'] and len(sent(pg)) == 1, f'{fn}, no answer, {what} in another tab', [tags(pg), stored(pg), said(pg), len(sent(pg))]); ctx.close()
        for how_, want, say in [(LOST, [], ''), (NEVER, ['Tokyo, Japan'], EN['settings.not_saved'])]:
            ctx, pg = start(); pg.evaluate(f"window.{how_} = {{ other_city_remove: 1 }}; {LIST}"); off(pg, 'Tokyo, Japan').click(); pg.wait_for_timeout(1200)
            check(tags(pg) == want and said(pg) == say and len(sent(pg)) == 1, f'a remove with no answer ({how_})', [tags(pg), said(pg), len(sent(pg))]); ctx.close()
        ctx, pg = start(); pg.evaluate("window.__hold = { other_city_add: 1 }; window.__rpcFailIf = n => n === 'my_other_cities'"); find(pg, 'lima'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(1200)
        check(tags(pg) == ['Tokyo, Japan'] and said(pg) == EN['settings.not_saved'] and len(sent(pg)) == 1, 'no answer, and the list can’t be read', [tags(pg), said(pg), len(sent(pg))])
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(300); check(tags(pg) == ['Tokyo, Japan', 'Lima, Peru'] and not said(pg), 'pressed again', tags(pg)); ctx.close()
        # the day's limit, and 200
        ctx, pg = start(before="window.__MOCK.cityAdds = { u1: 10 };"); find(pg, 'napier'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(300)
        check(limit(pg) == EN['cities.limit'] + ' ' + EN['cities.limit_text'] == 'You’ve added a few cities today. Pick the closest one for now, or try again tomorrow.' and not said(pg) and tags(pg) == ['Tokyo, Japan'] and box(pg).count() == 1, 'the day’s limit', limit(pg)); shot(pg, 'Cityfind-limit')
        look = pg.evaluate("(() => { const c = getComputedStyle(document.querySelector('.citylimit')), r = getComputedStyle(document.querySelector('.othercity .cityopt')); return [c.backgroundColor, c.color, r.backgroundColor]; })()")
        check(look == ['rgb(238, 238, 238)', 'rgb(17, 17, 17)', 'rgb(255, 255, 255)'], 'in the grey box, not red, and the row is white again', look)
        check(limit(pg) and pg.locator('.citylimit').bounding_box()['y'] > pg.locator('.othercity').bounding_box()['y'], 'under the box'); find(pg, 'lima'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(300); check(tags(pg)[-1] == 'Lima, Peru' and not said(pg) and not limit(pg), 'a main one still goes on')
        pg.evaluate("for (let i = 0; i < 198; i++) { window.__MOCK.tables.cities.push({ id: 'x' + i, name: 'Town ' + i, region: null, country_code: 'NZ', main: null }); window.__MOCK.otherCities.u1.push('x' + i); }"); add(pg).click(); find(pg, 'osaka'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(400)
        check(said(pg) == EN['cities.full'] and len(tags(pg)) == 200, 'two hundred', [said(pg), len(tags(pg))]); ctx.close()

        # 8. quick presses, and changes that overlap: they end as the member last asked
        ctx, pg = start('profile', others=('city-Tokyo', 'city-Lima', 'city-Osaka')); pg.evaluate("window.__hold = { other_city_remove: 1 }"); off(pg, 'Tokyo, Japan').click(); off(pg, 'Lima, Peru').click(); check(tags(pg) == ['Osaka, Japan'], 'two removed quickly', tags(pg))
        pg.wait_for_timeout(100); check(len(sent(pg)) == 1, 'one at a time', sent(pg)); pg.evaluate("window.__release('other_city_remove')"); pg.wait_for_timeout(300); check(tags(pg) == ['Osaka, Japan'] and stored(pg) == ['city-Osaka'], 'both gone', stored(pg)); ctx.close()
        ctx, pg = start(others=('city-Tokyo', 'city-Lima')); pg.evaluate("window.__rpcHang = { other_city_add: 1 }"); find(pg, 'lima'); row = pg.locator('.othercity .cityopt'); row.dblclick(force=True); pg.wait_for_timeout(60); check(len(sent(pg)) == 1, 'a second press on a row sends nothing', sent(pg))
        off(pg, 'Lima, Peru').click(); check(tags(pg) == ['Tokyo, Japan'], 'removed while its add is unanswered', tags(pg)); pg.wait_for_timeout(1000)
        check([f for f, _ in sent(pg)] == ['other_city_add', 'other_city_remove'] and stored(pg) == ['city-Tokyo'] and tags(pg) == ['Tokyo, Japan'], 'it stays off, and the add is sent once', sent(pg)); ctx.close()
        ctx, pg = start(others=('city-Tokyo',)); pg.evaluate("window.__hold = { other_city_remove: 1 }"); off(pg, 'Tokyo, Japan').click(); find(pg, 'tokyo'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(50); pg.evaluate("window.__release('other_city_remove')"); pg.wait_for_timeout(400)
        check(stored(pg) == ['city-Tokyo'] and tags(pg) == ['Tokyo, Japan'], 'taken off, then added again', [stored(pg), tags(pg)]); ctx.close()
        ctx, pg = start(others=()); pg.evaluate("window.__hold = { other_city_add: 1 }"); find(pg, 'lima'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(50); pg.locator('main .backlink').click(); pg.wait_for_timeout(100); pg.evaluate("window.__release('other_city_add')"); pg.wait_for_timeout(500)
        check(tags(pg) == ['Lima, Peru'] and pg.url.endswith('#/profile') and flashes(pg) == 1, 'left before the answer: it shows on the profile', tags(pg)); ctx.close()
        ctx, pg = start(others=()); pg.evaluate("window.__hold = { other_city_add: 1 }; window.__rpcError = { other_city_add: { code: '22023', message: 'no', status: 400 } }"); find(pg, 'lima'); pg.locator('.othercity .cityopt').click(); pg.wait_for_timeout(50); pg.locator('main .backlink').click(); pg.wait_for_timeout(100); pg.evaluate("window.__release('other_city_add')"); pg.wait_for_timeout(400)
        check(pg.locator('.flash', has_text=EN['settings.not_saved']).count() == 1, 'left before it failed: the bar says so'); ctx.close()

        # 8b. the main city and the others are never the same: it isn't found for the others, and one of them that becomes the main one leaves them
        ctx, pg = start(city_id='city-Auckland'); find(pg, 'auck'); check(rows(pg) == [] and EN['cities.nothing'] not in note(pg) and 'Auckland' in note(pg) and EN['cities.main_label'] in note(pg), 'the main city isn’t offered, and why', [rows(pg), note(pg)]); shot(pg, 'Cityfind-ismain')
        why = pg.locator('.othercity .citynote:visible'); check(why.evaluate('e => getComputedStyle(e).backgroundColor') == 'rgb(238, 238, 238)' and not why.locator('button, a, [role=option]').count(), 'it’s grey, and can’t be picked', why.evaluate('e => e.outerHTML'))
        check(find(pg, 'new zealand') == ['Wellington | New Zealand'], 'nor by its country', rows(pg)); ctx.close()
        ctx, pg = start('profile/cities', others=('city-Tokyo', 'city-Lima'), city_id='city-Auckland'); pg.locator('.maincity button').first.click(); pg.locator('.maincity .cityopt', has_text='Lima').click(); pg.wait_for_timeout(500)
        check(tags(pg) == ['Tokyo, Japan'] and stored(pg) == ['city-Tokyo'] and 'Lima, Peru' in text(pg.locator('.maincity')) and flashes(pg) == 1, 'made the main one: off the others', [tags(pg), stored(pg), flashes(pg)])
        n = len(sent(pg)); pg.locator('.maincity button').first.click(); pg.locator('.maincity .cityopt', has_text='Osaka').click(); pg.wait_for_timeout(500); check(len(sent(pg)) == n, 'one that wasn’t there: nothing to take off', sent(pg)); ctx.close()
        ctx, pg = start('profile/cities', others=('city-Tokyo', 'city-Lima'), city_id='city-Auckland'); pg.evaluate("window.__rpcFailIf = n => /^(other_city_|my_other)/.test(n)"); pg.locator('.maincity button').first.click(); pg.locator('.maincity .cityopt', has_text='Lima').click(); pg.wait_for_timeout(600)
        check('Lima, Peru' in text(pg.locator('.maincity')) and tags(pg) == ['Tokyo, Japan', 'Lima, Peru'] and said(pg) == EN['settings.not_saved'], 'it couldn’t be taken off: it’s there, and that’s said', [tags(pg), said(pg)]); ctx.close()
        ctx, pg = start('profile/name', others=('city-Tokyo', 'city-Lima'), city_id='city-Auckland'); pg.locator('input[name=city]').fill('lima'); pg.locator('.cityopt').click(); pg.locator('main form button[type=submit]').click(); pg.wait_for_timeout(900)
        check(tags(pg) == ['Tokyo, Japan'] and stored(pg) == ['city-Tokyo'], 'from the page for your name too', [tags(pg), stored(pg)]); ctx.close()

        # 9. somebody else signs in: nothing more is sent, and nothing of the one who left shows or is said
        OUT = "window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"
        IN = "window.__MOCK.session = { user: { id: 'u2', email: 'nell@example.com' } }; window.__authCb('SIGNED_IN', window.__MOCK.session);"
        for name, js in [('signed in', IN), ('signed out, then in', OUT + IN)]:
            for when, slow, act in [('an add is out', "window.__hold = { other_city_add: 1 }", 'add'), ('an add never got an answer', "window.__rpcHang = { other_city_add: 1 }", 'add'), ('two removes wait', "window.__hold = { other_city_remove: 1 }", 'off')]:
                ctx, pg = start(others=('city-Tokyo', 'city-Lima')); pg.evaluate(slow)
                if act == 'add': find(pg, 'melb'); pg.locator('.othercity .cityopt').click()
                else: off(pg, 'Tokyo, Japan').click(); off(pg, 'Lima, Peru').click()
                pg.wait_for_timeout(80); pg.evaluate(js); pg.wait_for_timeout(300); pg.evaluate("window.__release('other_city_add'); window.__release('other_city_remove')"); pg.wait_for_timeout(900)
                body = text(pg.locator('body')); check(len(sent(pg)) == 1 and stored(pg, 'u2') == ['city-Osaka'] and not pg.locator('.flash').count() and 'Melbourne, Australia' not in body, f'another member {name} while {when}', [sent(pg), stored(pg, 'u2'), body[-600:], pg.locator('.flash').count()])
                pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(500); check(tags(pg) == (['Osaka, Japan'] if js != IN else []) and pg.locator('.cityfail').count() == (js == IN), f'another member {name} while {when}: theirs', tags(pg)); ctx.close()
        ctx, pg = start(); box(pg).fill('napier'); pg.evaluate(OUT + IN); pg.wait_for_timeout(400); check(not asked, 'words typed by one who left aren’t looked up', asked); ctx.close()

        # 10. the list can't be read: the main city still shows and works, and Try again reads it
        for path in ('profile', 'profile/cities'):
            for what, js in [('fails', "window.__rpcFailIf = n => /other_cit/.test(n);"), ('never answers', "window.__rpcHang = { my_other_cities: true, other_city_remove: true };")]:
                ctx, pg = start(path, before=js, wait=2400); main = pg.locator('#cities' if path == 'profile' else '.maincity')
                check('Auckland, New Zealand' in text(main) and pg.locator('.cityfail').count() == 1 and text(pg.locator('.cityfail')) == EN['cities.others_failed'] + ' ' + EN['common.try_again'] and not add(pg).count() and not tags(pg), f'{path}: the list {what}, which isn’t the same as none', text(main))
                if path == 'profile': check(pg.locator('.cityfail button').evaluate('e => getComputedStyle(e).backgroundColor') == 'rgb(255, 255, 255)', 'its Try again is plain')
                if what == 'fails': shot(pg, path.replace('/', '-') + '-others-failed')
                if path != 'profile': pg.locator('.maincity button').click(); pg.locator('.maincity .cityopt', has_text='Wellington').click(); pg.wait_for_timeout(300); check('Wellington, New Zealand' in text(main), 'the main city can still be changed', text(main)); pg.wait_for_timeout(2400); check(not said(pg) and pg.locator('.cityfail').count() == 1, 'and nothing more is said of the others', said(pg))
                pg.evaluate('window.__rpcFailIf = null; window.__rpcHang = null'); pg.locator('.cityfail button').click(); pg.wait_for_timeout(400); check(tags(pg) == ['Tokyo, Japan'] and not pg.locator('.cityfail').count() and add(pg).count() == 1, f'{path}: Try again', tags(pg)); ctx.close()
        ctx, pg = start('profile', before="window.__rpcHang = { my_other_cities: true };", wait=0); pg.wait_for_selector('.citytags'); check(EN['common.loading'] in text(pg.locator('.citytags')) and not add(pg).count() and 'Auckland, New Zealand' in text(pg.locator('#cities')), 'nothing waits for the list'); ctx.close()
        # changed on another device: opening the page reads it again
        ctx, pg = start('profile'); pg.evaluate("window.__MOCK.otherCities.u1 = ['city-Lima']; location.hash = '#/profile/cities'"); pg.wait_for_timeout(500); check(tags(pg) == ['Lima, Peru'], 'read again as the page opens', tags(pg)); ctx.close()

        # 11. nobody else sees any of it: not on the card, not on the profile as others see it
        ctx, pg = start('card'); card = text(pg.locator('.showcard').last); check('Tokyo' not in card and 'timbern' in card, 'not on the card', card)
        pg.evaluate("location.hash = '#/m/nell'"); pg.wait_for_timeout(600); body = text(pg.locator('main')); check('Nell' in body and 'Osaka' not in body and EN['cities.other_heading'] not in body, 'not on another member’s page', body[:200])
        check(all(not c['args'] or 'u2' not in json.dumps(c['args']) for c in pg.evaluate('window.__rpcs') if 'other_cit' in c['fn']), 'and never asked for about anyone else'); ctx.close()

        # 12. long names wrap, and the other languages
        long = [city('San Cristóbal de las Casas', 'MX', 'Chiapas', False, 'l1'), city('Wellington', 'GB', 'Somerset', False, 'l2'), city('Wellington', 'GB', 'Shropshire', False, 'l3'), city('Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch', 'GB', 'Wales', False, 'l4')]
        for path in ('profile', 'profile/cities'):
            ctx, pg = start(path, others=('l1', 'l2', 'l4'), before='window.__MOCK.tables.cities.push(...' + json.dumps(long) + ');')
            check(tags(pg)[:2] == ['San Cristóbal de las Casas, Chiapas, Mexico', 'Wellington, Somerset, United Kingdom'], 'long names whole', tags(pg)); shot(pg, path.replace('/', '-') + '-long')
            check(pg.evaluate("document.documentElement.scrollWidth <= innerWidth && [...document.querySelectorAll('.citytag')].every(x => x.scrollWidth <= x.clientWidth + 1 && x.getBoundingClientRect().right <= x.parentElement.getBoundingClientRect().right + 1)"), f'{path}: a long name sticks out'); ctx.close()
        # only in Japanese, and only for words in hiragana: try the kanji
        for lang, words, want in [('ja', 'とうきょう', True), ('ja', 'Napeir', False), ('ja', 'ナゴヤシ', False), ('en', 'とうきょう', False)]:
            ctx, pg = start(locale=lang); find(pg, words); check((WORDS['ja']['cities.kanji'] in note(pg)) == want and WORDS[lang]['cities.nothing'] in note(pg), f'{lang} “{words}”: try it in kanji', note(pg)); shot(pg, 'Cityfind-kanji') if want else None; ctx.close()
        for lang, words in [('ja', 'メルボルン'), ('es-419', 'mel')]:
            ctx, pg = start('profile', locale=lang); check(WORDS[lang]['cities.other_heading'] in text(pg.locator('#cities')), lang); shot(pg, f'Profile-others-{lang}')
            pg.evaluate("location.hash = '#/profile/cities/add'"); pg.wait_for_timeout(500); find(pg, words); shot(pg, f'Cityfind-others-{lang}'); check(pg.evaluate('document.documentElement.scrollWidth <= innerWidth'), f'{lang}: too wide'); ctx.close()
    b.close()
print('errors:', errs)
