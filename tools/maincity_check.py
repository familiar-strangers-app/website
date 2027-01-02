# The main city (new-look 65c): the section on the profile, the cities page (#/profile/cities), and the picker on the page for
# your name and on the first-time form. A pick sends the city and its link together; letters that aren't a pick say so; an
# empty box is fine; a city that was only ever typed stays as typed; and a list that can't be read never stops the first-time form.
# Usage: python3 tools/maincity_check.py [390|1280]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, sys
stub = open('tools/stub-supabase.js', encoding='utf-8').read()
EN = json.load(open('docs/app/i18n/en.json', encoding='utf-8'))
SHOTS = os.environ.get('FS_SHOTS', '/tmp/k')
os.makedirs(SHOTS, exist_ok=True)
ME = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Biz builder', 'company': 'Box Brats', 'about': {}, 'interests': [], 'locale': 'en', 'city': 'Auckland'}
AKL, WLG = 'city-Auckland', 'city-Wellington'
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
errs = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def check(ok, what, got=''):
        if not ok: errs.append(f'{W}: {what}' + (f': {got}' if got != '' else ''))
    def start(path='profile', signup=None, before='', **me):
        """One window. me: what's different about the member; new=True: nobody's profile yet."""
        new = me.pop('new', False)
        mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
                'tables': {'profiles': [] if new else [{**ME, **me}], 'profile_private': [], 'businesses': [], 'business_members': [], 'work_emails': []},
                'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': signup, 'my_card_token': 't'}}
        ctx = b.new_context(viewport={'width': W, 'height': 844 if W < 900 else 900})
        ctx.add_init_script('window.__dbTiming = { limitMs: 700, pauseMs: 5 }; window.__MOCK=' + json.dumps(mock) + ';' + before)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}')); pg.on('dialog', lambda d: (pg_dialogs.append(d.message), d.accept()))
        pg.goto(BASE + '/app/#/' + path); pg.wait_for_timeout(900)
        return ctx, pg
    pg_dialogs = []
    def sent(pg, op='update'): return [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles' and w['op'] == op]
    def text(l): return ' '.join(l.inner_text().split())
    def shot(pg, name): pg.screenshot(path=f'{SHOTS}/{name}-{W}.png', full_page=True)
    def names(pg): return pg.locator('.cityopt:visible strong').all_inner_texts()
    def row(pg): return pg.evaluate("(({ city, city_id, country_code }) => ({ city, city_id, country_code }))(window.__MOCK.tables.profiles.find(x => x.id === 'u1'))")
    def save(pg, wait=700): pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(wait)
    def box(pg): return pg.locator('main input[name=city]')
    def BOLD(pg): return pg.locator('.citypick .fielderr').evaluate('e => [getComputedStyle(e).fontWeight, getComputedStyle(e).fontSize]')
    ALL = ['Adelaide', 'Auckland', 'Bogotá', 'Buenos Aires', 'Hong Kong', 'Lima', 'London', 'Los Angeles', 'Melbourne', 'Mexico City', 'New York City', 'Osaka', 'São Paulo', 'Seoul', 'Singapore', 'Tokyo', 'Washington DC', 'Wellington']

    OTHERS = f" {EN['cities.other_heading']} {EN['cities.other_add']} {EN['cities.other_hint']}"   # none of those: othercities_check.py
    for W in widths:
        # 1. the section on the profile, and the cities page: opening the list, narrowing it, picking
        ctx, pg = start(); sec = pg.locator('#cities')
        check(text(sec) == 'CITIES Change Auckland, New Zealand · ' + EN['cities.main_line'] + OTHERS, 'the section', text(sec))
        shot(pg, 'Profile-main'); btn = sec.get_by_role('button', name=EN['cities.change_label']); check(btn.count() == 1, 'Change has its name'); btn.click(); pg.wait_for_timeout(600)
        check(pg.url.endswith('#/profile/cities') and pg.locator('main h1').inner_text() == 'Cities', 'Change opens the cities page', pg.url)
        check(pg.locator('main .backlink').get_attribute('href') == '#/profile', 'the way back')
        check(text(pg.locator('.maincity')) == 'Auckland, New Zealand Change' and not names(pg), 'the page, closed', text(pg.locator('.maincity')))
        shot(pg, 'Cityfind-closed'); pg.locator('.maincity button').click(); pg.wait_for_timeout(200)
        check(names(pg) == ALL, 'our main cities only, A to Z', names(pg)); check(box(pg).evaluate('e => e === document.activeElement'), 'the box has the focus')
        check(text(pg.locator('.cityopt', has_text='Auckland')) == 'Auckland New Zealand' and text(pg.locator('.cityopt', has_text='Singapore')) == 'Singapore' and text(pg.locator('.cityopt', has_text='Hong Kong')) == 'Hong Kong', 'each with its country')
        shot(pg, 'Cityfind-open')
        for typed, want in [('sao', ['São Paulo']), ('BOGOTA', ['Bogotá']), ('los', ['Los Angeles']), ('new', ['New York City', 'Auckland', 'Wellington']), ('japan', ['Osaka', 'Tokyo']), ('washington d.c.', ['Washington DC']), ('auckland, new z', ['Auckland'])]:
            box(pg).fill(typed); check(names(pg) == want, f'typing "{typed}"', names(pg))
        box(pg).fill('nap'); check(names(pg) == ALL and text(pg.locator('.citynote')) == EN['cities.not_ours'] + ' ' + EN['cities.not_ours_add'], 'not one of ours', text(pg.locator('.citynote'))); shot(pg, 'Cityfind-notours')
        pg.keyboard.press('Enter'); check(not sent(pg), 'Enter on nothing saves nothing')
        pg.get_by_role('button', name=EN['cities.close_list']).click(); check(text(pg.locator('.maincity')) == 'Auckland, New Zealand Change' and not sent(pg), 'the X closes it and saves nothing')
        pg.locator('.maincity button').click(); box(pg).fill('welling'); pg.locator('.cityopt').click(); pg.wait_for_timeout(400)
        check(sent(pg) == [{'city': 'Wellington', 'city_id': WLG}], 'a pick saves at once, both together', sent(pg))
        check(text(pg.locator('.maincity')) == 'Wellington, New Zealand Change' and pg.locator('.flash', has_text='Saved').count() == 1, 'and shows', text(pg.locator('.maincity')))
        check(pg.locator('.maincity button').evaluate('e => e === document.activeElement'), 'the focus is on Change')
        pg.locator('.maincity button').click(); box(pg).fill('o'); pg.keyboard.press('ArrowDown'); pg.keyboard.press('Enter'); pg.wait_for_timeout(400)
        check(row(pg) == {'city': 'Osaka', 'city_id': 'city-Osaka', 'country_code': 'JP'}, 'by the keyboard', row(pg))
        pg.locator('main .backlink').click(); pg.wait_for_timeout(500); check('Osaka, Japan' in text(pg.locator('#cities')) and text(pg.locator('.mypage-city')) == 'Osaka', 'and on the profile'); ctx.close()

        # 2. no main city; and one that was only ever typed
        ctx, pg = start(city=None); sec = pg.locator('#cities')
        check(text(sec) == 'CITIES Add No main city yet' + OTHERS, 'with none', text(sec)); shot(pg, 'Profile-none')
        sec.get_by_role('button', name=EN['cities.add_label']).click(); pg.wait_for_timeout(600); check(names(pg) == ALL, 'Add opens the list'); shot(pg, 'Cityfind-none')
        pg.get_by_role('button', name=EN['cities.close_list']).click(); check(text(pg.locator('.maincity')) == 'No main city yet Add', 'closed again', text(pg.locator('.maincity'))); ctx.close()
        # one to take off: a plain button under the list, which saves at once. None without one, and none for words typed: those have an X
        ctx, pg = start('profile/cities'); pg.locator('.maincity button').click(); off = pg.get_by_role('button', name=EN['cities.take_off'], exact=True)
        check(off.count() == 1 and off.bounding_box()['y'] >= pg.locator('.citypanel').bounding_box()['y'] + pg.locator('.citypanel').bounding_box()['height'], 'Take it off is under the list'); shot(pg, 'Cityfind-takeoff')
        pg.evaluate('window.__refuse = { profiles: true }'); off.click(); pg.wait_for_timeout(700); check(text(pg.locator('.notsaved')) == EN['settings.not_saved'] and row(pg)['city'] == 'Auckland', 'it didn’t save'); pg.evaluate('window.__refuse = null')
        n = len(sent(pg)); off.click(); pg.wait_for_timeout(400); check(sent(pg)[n:] == [{'city': None, 'city_id': None}] and text(pg.locator('.maincity')) == 'No main city yet Add' and pg.locator('.flash', has_text='Saved').count() == 1, 'taken off', [sent(pg)[n:], text(pg.locator('.maincity'))])
        pg.locator('.maincity button').click(); check(not off.count(), 'with none there’s nothing to take off'); ctx.close()
        ctx, pg = start(city='Napier'); sec = pg.locator('#cities')
        check(text(sec) == 'CITIES Change Napier · ' + EN['cities.not_ours_pick'] + OTHERS, 'one that was typed', text(sec)); shot(pg, 'Profile-typed')
        pg.goto(BASE + '/app/#/profile/cities'); pg.wait_for_timeout(600)
        check(names(pg) == ALL and box(pg).input_value() == '' and text(pg.locator('.citywas')) == 'Napier ' + EN['cities.not_ours_pick'], 'its words beside the open list', text(pg.locator('.citywas'))); shot(pg, 'Cityfind-typed')
        check(not pg.get_by_role('button', name=EN['cities.take_off'], exact=True).count(), 'typed words have an X instead'); pg.get_by_role('button', name='Remove Napier').click(); pg.wait_for_timeout(400)
        check(sent(pg) == [{'city': None, 'city_id': None}] and text(pg.locator('.maincity')) == 'No main city yet Add', 'and its X takes them off at once', sent(pg)); ctx.close()

        # 3. a save that fails, one that loses its answer, a list or a row that can't be read
        ctx, pg = start('profile/cities'); pg.locator('.maincity button').click(); pg.evaluate('window.__refuse = { profiles: true }')
        pg.locator('.cityopt', has_text='Wellington').click(); pg.wait_for_timeout(700)
        check(pg.evaluate("(() => { const [b, s, l] = ['.citybox', '.notsaved', '.citypanel'].map(k => document.querySelector(k).getBoundingClientRect()); return b.bottom <= s.top && s.bottom <= l.top })()"), 'what went wrong is between the box and the list')
        check(text(pg.locator('.notsaved')) == EN['settings.not_saved'] and names(pg) == ALL and not pg.locator('.flash', has_text='Saved').count(), 'a failed save says so and stays open'); shot(pg, 'Cityfind-notsaved')
        pg.evaluate("window.__refuse = null; Object.assign(window.__MOCK.tables.profiles[0], { city: 'Lima', city_id: 'city-Lima', country_code: 'PE' })")   # another device, meanwhile
        pg.get_by_role('button', name=EN['cities.close_list']).click(); pg.wait_for_timeout(500); check(text(pg.locator('.maincity')) == 'Lima, Peru Change', 'closing after it reads what is there', text(pg.locator('.maincity')))
        pg.locator('.maincity button').click(); pg.evaluate('window.__tableHang = { profiles: 1 }'); n = len(sent(pg)); pg.locator('.cityopt', has_text='Tokyo').click(); pg.wait_for_timeout(1400)
        check(sent(pg)[n:] == [{'city': 'Tokyo', 'city_id': 'city-Tokyo'}] * 2 and row(pg)['city'] == 'Tokyo' and text(pg.locator('.maincity')) == 'Tokyo, Japan Change', 'one that never answers is sent again', sent(pg)[n:]); ctx.close()
        for what, how in [('the list', "{ cities: true }"), ('the row', "{ profiles: true }")]:
            ctx, pg = start(); pg.evaluate(f"window.__readFail = {how}; location.hash = '#/profile/cities'"); pg.wait_for_timeout(700)
            check(pg.locator('main h1').inner_text() == EN['app.load_failed'] and not names(pg), f'{what} can’t be read'); pg.evaluate('window.__readFail = null')
            pg.get_by_role('button', name=EN['common.try_again']).click(); pg.wait_for_timeout(500); check(pg.locator('main h1').inner_text() == 'Cities', f'{what}: Try again'); ctx.close()
        # another member signs in while a save is out, and between two tries: nothing more is sent, said or kept here
        OUT = "window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"
        IN = "window.__MOCK.session = { user: { id: 'u2', email: 'nell@example.com' } }; window.__authCb('SIGNED_IN', window.__MOCK.session);"
        for how, js in [('signed in', IN), ('signed out, then in', OUT + IN)]:
            for when, slow in [('while it is out', 'window.__hold = { profiles: 1 }'), ('between two tries', 'window.__tableHang = { profiles: 1 }')]:
                ctx, pg = start('profile/cities'); pg.evaluate("window.__MOCK.tables.profiles.push({ id: 'u2', handle: 'nell', first_name: 'Nell', last_name: '', about: {}, locale: 'en', city: 'Lima', city_id: 'city-Lima', country_code: 'PE' })")
                pg.locator('.maincity button').click(); pg.evaluate(slow); pg.locator('.cityopt', has_text='Tokyo').click(); pg.wait_for_timeout(100); pg.evaluate(js); pg.wait_for_timeout(500)
                pg.evaluate("window.__release('profiles')"); pg.wait_for_timeout(900)
                check(len(sent(pg)) == 1 and not pg.locator('.flash').count() and 'Tokyo, Japan' not in text(pg.locator('main')), f'another member {how} {when}', [sent(pg), text(pg.locator('main'))[:150]])
                check(pg.evaluate("window.__MOCK.tables.profiles.find(x => x.id === 'u2').city") == 'Lima', f'another member {how} {when}: their city'); ctx.close()

        # 4. the page for your name
        ctx, pg = start('profile/name'); f = pg.locator('main .f', has=pg.locator('input[name=city]'))
        check(box(pg).input_value() == 'Auckland, New Zealand' and text(f.locator('> span').first).upper() == 'CITY (OPTIONAL)' and EN['cities.closest'] in text(f), 'the City box', text(f)); check(not names(pg), 'its list is shut'); shot(pg, 'Profilename')
        save(pg); check(not sent(pg), 'nothing changed, nothing sent', sent(pg)); pg.goto(BASE + '/app/#/profile/name'); pg.wait_for_timeout(600)
        top = lambda: pg.locator('main form button[type=submit]').last.evaluate('e => e.getBoundingClientRect().top + scrollY'); was = top(); box(pg).click(); check(names(pg) == ALL, 'pressed, the whole list')
        lay = pg.evaluate("(() => { const p = document.querySelector('.citypanel'), r = document.querySelector('.cityopt'); return [getComputedStyle(p).position, p.clientHeight / r.offsetHeight, p.scrollHeight > p.clientHeight]; })()")
        check(lay[0] == 'static' and 4 < lay[1] < 6 and lay[2] and top() > was + 200, 'it opens in place, about five rows, and the buttons go down', [lay, top() - was]); shot(pg, 'Profilename-list')
        pg.locator('input[name=aka]').click(); check(names(pg) == ALL, 'pressing elsewhere leaves it, so nothing moves under a finger'); pg.get_by_role('button', name=EN['cities.close_list']).click(); check(not names(pg) and box(pg).input_value() == 'Auckland, New Zealand', 'the X closes it, and nothing else')
        box(pg).click(); pg.keyboard.press('Tab'); check(not names(pg), 'and so does going on with the keyboard'); box(pg).click(); pg.keyboard.type('Auck'); check(names(pg) == ['Auckland'], 'typing narrows it', names(pg)); shot(pg, 'Profilename-typing')
        save(pg, 300); check(pg.url.endswith('/name') and not sent(pg), 'typed and not picked: it stays open')
        if pg.locator('.citypick .citypanel:visible').count(): check(False, 'the list covers what is wrong')
        err = f.locator('.fielderr'); check(text(err) == EN['cities.pick_one'] and box(pg).get_attribute('aria-invalid') == 'true' and box(pg).evaluate('e => e === document.activeElement'), 'and says so', text(err)); shot(pg, 'Profilename-notpicked')
        box(pg).fill('napier'); check(text(pg.locator('.citynote')) == EN['cities.not_ours_pick'] and names(pg) == ALL and text(err) == '', 'not one of ours'); shot(pg, 'Profilename-notours')
        pg.locator('.cityopt', has_text='São Paulo').click(); check(box(pg).input_value() == 'São Paulo, Brazil' and not names(pg), 'a pick goes in the box', box(pg).input_value())
        pg.locator('input[name=aka]').fill('T'); save(pg); check(sent(pg)[-1] == {'aka': 'T', 'city': 'São Paulo', 'city_id': 'city-São Paulo'}, 'it saves with the form', sent(pg)); check('São Paulo, Brazil' in text(pg.locator('#cities')), 'and shows on the profile')
        for how in ('typed whole', 'cleared'):
            pg.goto(BASE + '/app/#/profile/name'); pg.wait_for_timeout(600)
            if how == 'typed whole': box(pg).fill('mexico city'); pg.keyboard.press('Escape')
            else: box(pg).fill(''); pg.keyboard.press('Escape')
            n = len(sent(pg)); save(pg); want = [{'city': 'Mexico City', 'city_id': 'city-Mexico City'}] if how == 'typed whole' else [{'city': None, 'city_id': None}]
            check(sent(pg)[n:] == want and pg.url.endswith('#/profile'), how, sent(pg)[n:])
        ctx.close()
        # a city that was only ever typed: kept unless another is picked or it's taken away
        ctx, pg = start('profile/name', city='Napier')
        check(box(pg).input_value() == '' and text(pg.locator('.citywas')) == 'Napier ' + EN['cities.not_ours_pick'], 'typed words beside an empty box', text(pg.locator('.citywas'))); shot(pg, 'Profilename-typed')
        box(pg).fill('Auck'); check(pg.evaluate("document.querySelector('.citypanel').getBoundingClientRect().top - document.querySelector('.citybox').getBoundingClientRect().bottom") <= 0, 'the list is against the box'); save(pg, 300)
        check(BOLD(pg) == ['700', '13px'] and pg.evaluate("(() => { const [b, e, w] = ['.citybox', '.citypick .fielderr', '.citywas'].map(k => document.querySelector(k).getBoundingClientRect()); return b.bottom <= e.top && e.top - b.bottom < 10 && e.bottom <= w.top })()"), 'the error is bold, and straight under its box'); shot(pg, 'Profilename-typed-notpicked')
        box(pg).fill('')
        pg.locator('input[name=aka]').fill('T'); save(pg); check(sent(pg) == [{'aka': 'T'}] and row(pg)['city'] == 'Napier', 'saving without a pick keeps them', sent(pg))
        pg.goto(BASE + '/app/#/profile/name'); pg.wait_for_timeout(600); pg.get_by_role('button', name='Remove Napier').click(); check(not pg.locator('.citytag').count(), 'taken away'); save(pg); check(sent(pg)[-1] == {'city': None, 'city_id': None}, 'and saved', sent(pg)); ctx.close()
        # the list can't be read: free typing, no error, and the database links a main city's name
        ctx, pg = start('profile/name', before='window.__tableFail = { cities: true };'); box(pg).fill('lima'); check(not pg.locator('.citypanel:visible').count(), 'no list to show'); save(pg)
        check(sent(pg) == [{'city': 'lima', 'city_id': None}] and 'lima, Peru' in text(pg.locator('#cities')), 'typed, with no list', [sent(pg), text(pg.locator('#cities'))]); ctx.close()

        # a city that was linked stays linked, list or no list, unless something else is picked, typed or cleared
        FAIL, SLOW = 'window.__tableFail = { cities: true };', 'window.__dbTiming.limitMs = 9000; window.__hold = { cities: 1 };'
        LINKED = {'city': 'Auckland', 'city_id': AKL}
        for how, before in [('failed', FAIL), ('still loading', SLOW)]:
            for old, city, words, want in [('Auckland', 'NZ', 'Auckland, New Zealand', []), ('Auckland', 'NZ', 'auckland, new zealand', []), ('Auckland', 'NZ', 'London, Canada', [{'city': 'London, Canada', 'city_id': None}] if how == 'failed' else None), ('Lima', 'PE', 'Lima, Peru', []),
                                           ('Auckland', 'NZ', 'Wellington, New Zealand', [{'city': 'Wellington, New Zealand', 'city_id': None}] if how == 'failed' else [{'city': 'Wellington', 'city_id': WLG}]), ('Auckland', 'NZ', '', [{'city': None, 'city_id': None}])]:
                ctx, pg = start('profile/name', before=before, city=old); box(pg).fill(words + 'x'); box(pg).fill(words); pg.keyboard.press('Escape')
                save(pg, 300)
                if how != 'failed': pg.evaluate("window.__release('cities')"); pg.wait_for_timeout(500)
                if want is None: check(not sent(pg) and text(pg.locator('.citypick .fielderr')) == EN['cities.pick_one'], f'the list {how}: "{words}" isn’t a pick', sent(pg))
                else: check(sent(pg) == want and pg.url.endswith('#/profile'), f'the list {how}: {old}, then "{words}"', sent(pg))
                check(row(pg)['city_id'] == {'': None, 'London, Canada': None if want else AKL}.get(words, None if words[0:1] == 'W' and how == 'failed' else want[0]['city_id'] if want else 'city-' + old), f'the list {how}: the link after "{words}"', row(pg)); ctx.close()
        ctx, pg = start('profile/name'); box(pg).fill('London, Canada'); pg.keyboard.press('Escape'); save(pg, 400); check(not sent(pg) and row(pg)['city_id'] == AKL and text(pg.locator('.citypick .fielderr')) == EN['cities.pick_one'], '"London, Canada" with the list: not a pick', sent(pg)); ctx.close()
        for before in ('', FAIL, SLOW):   # one that was typed long ago stays whole
            ctx, pg = start('profile/name', city='London, Canada', before=before); check(text(pg.locator('.citytag')) == 'London, Canada', 'typed long ago, shown whole'); pg.locator('input[name=aka]').fill('T'); save(pg, 400)
            check(sent(pg) == [{'aka': 'T'}] and row(pg)['city'] == 'London, Canada', 'and kept', sent(pg)); ctx.close()
        # Cancel while Save waits for the list: it goes back, and nothing is saved when the list comes
        ctx, pg = start('profile/name', before=SLOW); pg.locator('input[name=aka]').fill('T'); box(pg).fill('Auck'); pg.keyboard.press('Escape'); save(pg, 200); pg.locator('main form .btn.ghost', has_text='Cancel').click(timeout=3000); pg.wait_for_timeout(300)
        check(pg.url.endswith('#/profile'), 'Cancel while Save waits', pg.url); pg.evaluate("window.__release('cities')"); pg.wait_for_timeout(500); check(not sent(pg) and not pg.locator('.flash').count(), 'nothing is saved after it', sent(pg)); ctx.close()
        ctx, pg = start('profile/name', before=SLOW); box(pg).fill('Auck'); save(pg, 300); check(not sent(pg) and pg.locator('main form').count() == 1, 'letters wait for the list', sent(pg))
        pg.evaluate("window.__release('cities')"); pg.wait_for_timeout(400); check(not sent(pg) and text(pg.locator('.citypick .fielderr')) == EN['cities.pick_one'] and row(pg)['city_id'] == AKL, 'and aren’t a pick when it comes', sent(pg))
        if box(pg).count(): box(pg).fill('Lima'); pg.keyboard.press('Escape'); save(pg); check(sent(pg) == [{'city': 'Lima', 'city_id': 'city-Lima'}], 'then it saves', sent(pg))
        ctx.close()
        ctx, pg = start('profile/name', before='window.__tableHang = { cities: true };'); box(pg).fill('Napier, New Zealand'); save(pg, 200); check(not sent(pg), 'it waits'); pg.wait_for_timeout(2600)
        check(sent(pg) == [{'city': 'Napier, New Zealand', 'city_id': None}], 'a list that never comes: saved as for a failed one, as it was typed', sent(pg)); ctx.close()
        ctx, pg = start('profile/name', before=SLOW); pg.locator('input[name=aka]').fill('T'); save(pg, 400); check(sent(pg) == [{'aka': 'T'}], 'a city not touched waits for nothing', sent(pg)); ctx.close()
        # another member signs in while a save is out, and it comes back with no row: nothing is said to them
        for js in (IN, OUT + IN):
            ctx, pg = start('profile/name'); pg.evaluate("window.__MOCK.tables.profiles.push({ id: 'u2', handle: 'nell', first_name: 'Nell', last_name: '', about: {}, locale: 'en' })"); pg.locator('input[name=aka]').fill('T')
            pg.evaluate("window.__hold = { profiles: 1 }; window.__MOCK.tables.profiles.shift()"); save(pg, 100); pg.evaluate(js); pg.wait_for_timeout(400); pg.evaluate("window.__release('profiles')"); pg.wait_for_timeout(500)
            check(EN['common.error'] not in text(pg.locator('body')) and not pg.locator('.flash').count(), 'a save by someone who has gone is said to whoever is here now'); ctx.close()

        # 5. the first-time form
        su = {'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'city_id': AKL}
        def first(signup, before=''):
            c, g = start('', signup=signup, before=before, new=True); g.locator('main input[name=handle]').fill('timbern'); return c, g
        ctx, pg = first(su); check(box(pg).input_value() == 'Auckland, New Zealand', 'filled in from the join form', box(pg).input_value()); shot(pg, 'Firsttime'); save(pg, 1200)
        got = sent(pg, 'insert'); check(len(got) == 1 and (got[0]['city'], got[0]['city_id']) == ('Auckland', AKL) and 'country_code' not in got[0], 'saved with its link', got); ctx.close()
        for what, signup, act, want in [('typed on the join form', {'first_name': 'Tim', 'city': 'Napier', 'city_id': None}, None, ('Napier', None)), ('left empty', {'first_name': 'Tim'}, None, (None, None)),
                                        ('picked', {'first_name': 'Tim'}, 'Tokyo', ('Tokyo', 'city-Tokyo'))]:
            ctx, pg = first(signup)
            if act: box(pg).fill(act[:3]); pg.locator('.cityopt').click()
            save(pg, 1200); got = sent(pg, 'insert'); check(len(got) == 1 and (got[0]['city'], got[0]['city_id']) == want, what, got); ctx.close()
        ctx, pg = first({'first_name': 'Tim'}); box(pg).fill('Auck'); save(pg, 300); check(not sent(pg, 'insert') and text(pg.locator('.fielderr:not(:empty)')) == EN['cities.pick_one'], 'typed and not picked, first time'); check(BOLD(pg) == ['700', '13px'], 'bold there too'); shot(pg, 'Firsttime-notpicked'); ctx.close()
        # the list comes late: the country goes in only while the box is as it was filled
        for act, want in [(None, 'Auckland, New Zealand'), ('typed', 'Wel'), ('cleared', '')]:
            ctx, pg = first(su, 'window.__dbTiming.limitMs = 9000; window.__hold = { cities: 1 };'); check(box(pg).input_value() == 'Auckland', 'before the list', box(pg).input_value())
            if act: box(pg).fill('Wel' if act == 'typed' else '')
            pg.evaluate("window.__release('cities')"); pg.wait_for_timeout(400); check(box(pg).input_value() == want, f'the list comes late, {act}', box(pg).input_value()); ctx.close()
        for what, before in [('fails', 'window.__tableFail = { cities: true };'), ('never answers', 'window.__tableHang = { cities: true };')]:
            ctx, pg = first({'first_name': 'Tim'}, before); box(pg).fill('Napi'); save(pg, 1200); got = sent(pg, 'insert')
            check(len(got) == 1 and (got[0]['city'], got[0]['city_id']) == ('Napi', None) and pg.locator('a', has_text='See my card').count() == 1, f'the list {what}: the form still saves', got); ctx.close()

        for how, before in [('failed', FAIL), ('still loading', SLOW)]:   # it never waits, and loses no link
            for signup, words, want in [(su, 'Auckland', ('Auckland', AKL)), (su, 'Wellington, New Zealand', ('Wellington, New Zealand', None)), (su, 'London, Canada', ('London, Canada', None)),
                                        ({'first_name': 'Tim', 'city': 'Napier, New Zealand', 'city_id': None}, None, ('Napier, New Zealand', None))]:
                ctx, pg = first(signup, before)
                if words: box(pg).fill(words + 'x'); box(pg).fill(words); pg.keyboard.press('Escape')
                save(pg, 1200); got = sent(pg, 'insert'); check(len(got) == 1 and (got[0]['city'], got[0]['city_id']) == want, f'first time, the list {how}: "{words}"', got); ctx.close()

        # "London, Canada" is nobody's London: from the sign-up it's saved whole, and typed before my_signup answers it's as typed
        for how, before in [('loaded', ''), ('failed', FAIL), ('still loading', SLOW)]:
            for city_id in (None, 'city-London'):
                told = {'first_name': 'Tim', 'city': 'London', 'city_id': city_id} if city_id else {'first_name': 'Tim', 'city': 'London, Canada', 'city_id': None}
                if not city_id:
                    ctx, pg = first(told, before); check(text(pg.locator('.citytag')) == 'London, Canada', f'the list {how}: the sign-up’s city, whole', text(pg.locator('.citypick'))); save(pg, 1200)
                    got = sent(pg, 'insert'); check(len(got) == 1 and (got[0]['city'], got[0]['city_id']) == ('London, Canada', None), f'the list {how}: "London, Canada" from the sign-up', got); ctx.close()
                ctx, pg = first(told, before + 'window.__hold = Object.assign(window.__hold || {}, { my_signup: 1 });'); box(pg).fill('London, Canada'); pg.keyboard.press('Escape')
                pg.evaluate("window.__release('my_signup')"); pg.wait_for_timeout(400); check(box(pg).input_value() == 'London, Canada', 'the sign-up came after: what was typed stays', box(pg).input_value()); save(pg, 1200); got = sent(pg, 'insert')
                if how == 'loaded': check(not got and text(pg.locator('.citypick .fielderr')) == EN['cities.pick_one'], 'typed, with the list: not a pick', got)
                else: check(len(got) == 1 and (got[0]['city'], got[0]['city_id']) == ('London, Canada', None), f'the list {how}: "London, Canada" typed before the sign-up came', got)
                ctx.close()

        # 6. the other languages, and a browser that can't name countries
        for lang, line in [('ja', 'Auckland, ニュージーランド'), ('es-419', 'Auckland, Nueva Zelanda')]:
            ctx, pg = start(locale=lang); check(line in text(pg.locator('#cities')), lang, text(pg.locator('#cities'))); shot(pg, f'Profile-{lang}')
            pg.goto(BASE + '/app/#/profile/cities'); pg.wait_for_timeout(500); pg.locator('.maincity button').click(); shot(pg, f'Cityfind-{lang}')
            check(pg.evaluate('document.documentElement.scrollWidth <= innerWidth'), f'{lang}: too wide'); ctx.close()
        ctx, pg = start('profile/cities', before='delete Intl.DisplayNames;'); pg.locator('.maincity button').click(); check(text(pg.locator('.cityopt', has_text='Auckland')) == 'Auckland' and names(pg) == ALL, 'no country names: the city alone'); ctx.close()
    b.close()
print('errors:', errs)
