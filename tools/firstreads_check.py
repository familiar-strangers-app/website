# First reads (ticket 38): the app's first read of your profile and your private details, and the language file, go
# through db.js (tried again, with a time limit). When one still fails:
#  - a full "Couldn't connect" screen with Try again, never "…", never the first-profile form, never a spinner;
#  - Try again reads again and carries on to the page you asked for;
#  - nothing can reach a profile save or a card switch, so no save writes private details that were never loaded;
#  - the language file failing (app, card page, event page) shows the same screen in the chosen language, from the
#    copies built into i18n.js.
# A blip on the first try just opens the app.
# A profile save leaves the birthday switch (Settings) as it was: it isn't sent.
# Usage: python3 tools/firstreads_check.py [width]   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, copy, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
W = {n: json.load(open('docs/app/i18n/%s.json' % n, encoding='utf-8')) for n in ('en', 'ja', 'es-419')}
en = W['en']
FAST = 'window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 100 };'
EID = '00000000-0000-4000-8000-0000000000e1'
CODE = '00000000-0000-4000-8000-00000000c0de'
ME = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'avatar_path': None, 'auto_accept': False, 'pass_on': True, 'card_photo': False}
PRIV = {'id': 'u1', 'channels': {'instagram': 'timig', 'signal': 'timsig'}, 'card_shows': {'email': True, 'work_email': False, 'channels': True},
        'birth_day': 5, 'birth_month': 6}
EV = {'id': EID, 'host_id': 'u1', 'business_id': None, 'title': 'Northside showcase', 'starts_at': '2030-12-18T02:00:00Z', 'timezone': 'UTC',
      'venue': 'Foro Norte', 'city': 'Mexico City', 'links': [], 'translations': {}, 'partners': [], 'visibility': 'public', 'cancelled': False,
      'look': {}, 'poster_line': None}
PUB_EV = {'id': EID, 'title': 'Northside showcase', 'translations': {}, 'starts_at': '2030-12-18T02:00:00Z', 'ends_at': None, 'timezone': 'UTC',
          'venue': 'Foro Norte', 'city': 'Mexico City', 'address': None, 'description': 'Three acts.', 'members_only': False, 'cancelled': False,
          'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None, 'look': {}, 'poster_line': None,
          'host': {'name': 'Northside', 'handle': 'northside', 'logo_path': None, 'business': True}, 'house': False, 'signed_in': False, 'my_rsvp': None}
CARD = {'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'channels': {}}
def mock(locale='en'):
    me = dict(ME, locale=locale)
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
            'tables': {'profiles': [me], 'profile_private': [copy.deepcopy(PRIV)], 'work_emails': [], 'businesses': [], 'business_members': [],
                       'events': [EV], 'rsvps': [], 'event_organizers': [], 'event_series': [], 'series_regulars': [], 'my_log_events': [],
                       'met_at': [], 'connections': []},
            'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't', 'can_i_manage_event': False,
                    'events_together': [], 'public_card': CARD, 'public_event': PUB_EV}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:300]))
    if not ok: errs.append(name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_page(path, init='', m=None, lang='en', words=None):
        """words: {'fail': set of language codes whose file fails} (changed by the test as it goes)"""
        c = b.new_context(viewport={'width': size, 'height': 900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m or mock()) + ';' + FAST + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        if words is not None:
            def lang_file(r):
                code = r.request.url.split('/i18n/')[1].split('.json')[0]
                words.setdefault('asked', []).append(code)
                if code in words['fail']: r.abort()
                else: r.continue_()
            c.route('**/i18n/*.json*', lang_file)
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.on('dialog', lambda d: d.dismiss())
        pg.goto(BASE + path); pg.wait_for_timeout(2500)
        return c, pg
    body = lambda pg: pg.locator('body').inner_text().strip()
    main = lambda pg: pg.locator('main').inner_text() if pg.locator('main').count() else ''
    writes = lambda pg: [w for w in pg.evaluate('window.__writes || []') if w['table'] in ('profile_private', 'profiles')]
    def screen(pg, w=en):
        t = main(pg)
        return w['app.load_failed'] in t and pg.locator('main button', has_text=w['common.try_again']).count() == 1
    def no_form(pg):
        return pg.locator('input[name=first_name]').count() == 0 and pg.locator('form').count() == 0 and pg.locator('.switch, input[type=checkbox]').count() == 0
    def again(pg, w=en, ms=2500):
        btn = pg.locator('main button', has_text=w['common.try_again'])
        if btn.count(): btn.first.click(); pg.wait_for_timeout(ms)

    # ---- 1. private details fail on every try ----
    c, pg = open_page('/app/#/profile', 'window.__tableFail = { profile_private: true };')
    check('private details fail: "Couldn\'t connect" with Try again', screen(pg), body(pg)[:200])
    check('private details fail: never "…", never a form or switch', body(pg) != '…' and no_form(pg), body(pg)[:200])
    # every way the app offers from here towards a profile save or a card switch
    for to in ('#/profile/edit', '#/profile/name', '#/profile/birthday', '#/profile', '#/card', '#/settings', '#/'):
        pg.evaluate(f"location.hash = '{to}'"); pg.wait_for_timeout(600)
        check(f'private details fail: {to} shows no form or switch', no_form(pg) and 'Tim Bern' not in main(pg), main(pg)[:200])
    again(pg)
    check('private details fail: Try again, still failing: the screen again', screen(pg) and no_form(pg), main(pg)[:200])
    sel = pg.locator('select.lang')
    if sel.count():
        sel.first.select_option('ja'); pg.wait_for_timeout(1500)
        check('private details fail: changing the language keeps the screen (no first-profile form)', screen(pg, W['ja']) and no_form(pg), main(pg)[:200])
    # a form submitted by hand, if any is there
    pg.evaluate("document.querySelectorAll('form').forEach(f => f.requestSubmit && f.requestSubmit())"); pg.wait_for_timeout(800)
    check('private details fail: no write to profiles or profile_private', writes(pg) == [], writes(pg))
    tables = pg.evaluate('window.__MOCK.tables')
    check('private details fail: channels, birthday and card switches unchanged', tables['profile_private'] == [PRIV] and len(tables['profiles']) == 1, tables['profile_private'])
    c.close()

    # ---- 2. private details fail on the first try only: the app opens ----
    c, pg = open_page('/app/#/profile', 'window.__tableFail = { profile_private: 1 };')
    t = main(pg)
    check('private details blip: the profile opens', 'Tim Bern' in t and 'timig' in t and en['app.load_failed'] not in t, t[:200])
    c.close()

    # ---- 3. the profile fails on every try, then answers ----
    c, pg = open_page('/app/#/profile', 'window.__tableFail = { profiles: true };')
    check('profile fails: the screen, not "…"', screen(pg) and body(pg) != '…', body(pg)[:200])
    check('profile fails: never the first-profile form', pg.locator('input[name=first_name]').count() == 0, main(pg)[:200])
    pg.evaluate('window.__tableFail = {}'); again(pg)
    t = main(pg)
    check('profile fails: Try again opens the app once it answers', 'Tim Bern' in t and en['app.load_failed'] not in t, t[:200])
    check('profile fails: no write to profiles or profile_private', writes(pg) == [], writes(pg))
    c.close()

    # ---- 4. each read held open for ever: the screen, not a spinner ----
    for table in ('profiles', 'profile_private'):
        c, pg = open_page('/app/#/profile', 'window.__tableHang = { %s: true };' % table)
        check(f'{table} never answers: the screen, not a spinner or "…"', screen(pg) and body(pg) != '…' and en['common.loading'] not in body(pg)
              and pg.evaluate('window.__aborts || 0') >= 3, body(pg)[:200])
        check(f'{table} never answers: no form', no_form(pg), main(pg)[:200])
        c.close()

    # ---- 5. a signed-in event link in the app ----
    c, pg = open_page('/app/#/event/' + EID, 'window.__tableFail = { profiles: 1 };')
    t = main(pg)
    check('event link, blip: the event shows after the retry', 'Northside showcase' in t and pg.url.endswith('#/event/' + EID), (pg.url, t[:200]))
    c.close()
    c, pg = open_page('/app/#/event/' + EID, 'window.__tableFail = { profiles: true };')
    check('event link, every try fails: the screen, not the profile form or "…"', screen(pg) and pg.locator('input[name=first_name]').count() == 0 and body(pg) != '…', body(pg)[:200])
    pg.evaluate('window.__tableFail = {}'); again(pg)
    check('event link: Try again carries on to the event', 'Northside showcase' in main(pg) and pg.url.endswith('#/event/' + EID), (pg.url, main(pg)[:200]))
    c.close()

    # ---- 7. after a save, reading the private details again fails: the last good copy stays, and nothing writes over
    # them until they've been read ----
    c, pg = open_page('/app/#/profile/name')
    pg.locator('input[name=city]').fill('Tokyo')
    pg.evaluate('window.__tableFail = { profile_private: true }')
    pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(2500)
    priv_writes = lambda: [w for w in writes(pg) if w['table'] == 'profile_private']
    check('saving your name writes nothing to the private details', priv_writes() == [], priv_writes())
    check('back on the profile, with the last good copy', pg.url.endswith('#/profile') and 'timig' in main(pg) and 'Tokyo' in main(pg), (pg.url, main(pg)[:200]))
    for sec in ('ways', 'birthday'):
        pg.locator(f'#{sec}-edit').click(); pg.wait_for_timeout(2000)
        check(f'{sec}, the private details can\'t be read: "Couldn\'t connect" in the section, no boxes and no Save', en['app.load_failed'] in pg.locator('.editp').inner_text()
              and pg.locator('.editp input, .editp select, .editp button[type=submit]').count() == 0, main(pg)[:300])
        pg.evaluate('window.__tableFail = {}'); pg.locator('.editp button', has_text=en['common.try_again']).click(); pg.wait_for_timeout(900)
        box = pg.locator('.editp input[name=%s]' % ('instagram' if sec == 'ways' else 'birth_day'))
        check(f'{sec}: once it answers, Try again opens it with the details', box.count() == 1 and box.input_value() == ('timig' if sec == 'ways' else '5'), main(pg)[:300])
        if sec == 'ways':   # opened, and the read before the save fails: nothing is written
            box.fill('other'); pg.evaluate('window.__tableFail = { profile_private: true }'); pg.locator('.editp button[type=submit]').click(); pg.wait_for_timeout(2500)
            check('ways: the read before the save fails: nothing written, what was typed stays', priv_writes() == [] and box.input_value() == 'other' and en['common.error'] in pg.locator('.editp').inner_text(), priv_writes())
            pg.locator('.editp button', has_text=en['common.cancel']).click(); pg.wait_for_timeout(200)
    c.close()

    # ---- 8. after a save, the re-read fails: the app keeps what was just saved, never the copy from before the save, so
    # the next save can't write the old one back (the stub hands out copies and upserts by id, as the database does;
    # __readFail fails the reads only, so the saves themselves go through) ----
    c, pg = open_page('/app/#/profile/name')
    pg.locator('input[name=city]').fill('Tokyo')
    pg.evaluate('window.__readFail = { profiles: true, profile_private: true }')
    pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(3500)
    t = main(pg)
    check('both re-reads fail after a save: the profile shows what was saved', pg.url.endswith('#/profile') and 'Tokyo' in t and 'Auckland' not in t and 'timig' in t, (pg.url, t[:300]))
    pg.locator('#you-edit').click(); pg.wait_for_timeout(600)
    pg.wait_for_timeout(1500)
    check('profile re-read still failing: no form over a copy that may be old', pg.locator('main form').count() == 0 and en['app.load_failed'] in main(pg), main(pg)[:200])
    pg.evaluate('window.__readFail = {}'); pg.locator('main button', has_text=en['common.try_again']).click(); pg.wait_for_timeout(900)
    check('it answers: the page has what was saved', pg.locator('input[name=city]').count() == 1 and pg.locator('input[name=city]').input_value() == 'Tokyo, Japan', main(pg)[:200])
    pg.locator('input[name=aka]').fill('Timmy'); pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(3500)
    prof = pg.evaluate('window.__MOCK.tables')['profiles'][0]
    check('second save: the city is still Tokyo in the database, and the new aka is there', prof.get('city') == 'Tokyo' and prof.get('aka') == 'Timmy', prof)
    check('second save: the page shows Tokyo', 'Tokyo' in main(pg) and 'Auckland' not in main(pg), main(pg)[:200])
    c.close()

    # ---- 9. a profile save doesn't touch the birthday switch, on, off or never set (new-look 104) ----
    for was in ({'birthday_shown': True}, {'birthday_shown': False}, {}):
        m = mock(); m['tables']['profile_private'] = [dict(copy.deepcopy(PRIV), **was)]
        c, pg = open_page('/app/#/profile/birthday', '', m)
        pg.locator('input[name=birth_day]').fill('12'); pg.locator('input[name=birth_year]').fill('1988')
        pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(2500)
        up = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'birthday_save'] + [w['r'] for w in writes(pg) if w['table'] == 'profile_private']
        row = pg.evaluate('window.__MOCK.tables.profile_private')[0]
        check(f'profile save, birthday switch {was.get("birthday_shown", "never set")}: not sent, and as it was', len(up) == 1 and sorted(up[0]) == ['p_day', 'p_month', 'p_year'] and row.get('channels') == PRIV['channels'] and row.get('card_shows') == PRIV['card_shows']
              and row.get('birth_day') == 12 and row.get('birthday_shown') == was.get('birthday_shown') and ('birthday_shown' in row) == bool(was), (up, row))
        pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(1500)
        sw = pg.locator('main label.switchrow', has_text=en['settings.birthday_shown']).locator('input')
        check(f'profile save, birthday switch {was.get("birthday_shown", "never set")}: Settings shows it so', sw.count() == 1 and sw.is_checked() == bool(was.get('birthday_shown')), sw.count())
        c.close()

    # ---- 6. the language file fails: in the chosen language, and Try again works ----
    opened = lambda pg, shows: all(x in main(pg) for x in shows.split())   # names go family first in Japanese
    pages = [('app', '/app/#/profile', 'Tim Bern'), ('card', f'/app/card.html?h=leo&k={CODE}', 'Leo Park'),
             ('event', f'/app/event.html?id={EID}', 'Northside showcase')]
    for name, path, shows in pages:
        for code, lang in (('ja', 'ja-JP'), ('en', 'en-US'), ('es-419', 'es-MX')):
            m = mock(code); m_session = m if name == 'app' else dict(m, session=None)
            words = {'fail': {code}}
            c, pg = open_page(path, '', m_session, lang, words)
            w = W[code]
            check(f'{name}, {code} file fails: the screen in {code}', screen(pg, w) and body(pg) != '…', body(pg)[:200])
            check(f'{name}, {code} file fails: tried three times', words['asked'].count(code) >= 3, words['asked'])
            check(f'{name}, {code} file fails: no raw keys', 'app.load_failed' not in body(pg) and 'common.try_again' not in body(pg)
                  and 'public.' not in body(pg) and 'evpage.' not in body(pg), body(pg)[:200])
            check(f'{name}, {code} file fails: not a dead link', en['public.not_found'] not in body(pg) and en['evpage.removed'] not in body(pg), body(pg)[:200])
            words['fail'] = set(); again(pg, w)
            check(f'{name}, {code} file fails: Try again opens the page', opened(pg, shows) and w['app.load_failed'] not in main(pg), main(pg)[:200])
            c.close()
            if code != 'ja': continue
            # English (always loaded first, as the fallback) failing shows the screen in the chosen language too
            words = {'fail': {'en'}}
            c, pg = open_page(path, '', m_session, lang, words)
            check(f'{name}, English file fails, ja chosen: the screen in ja', screen(pg, w), body(pg)[:200])
            words['fail'] = set(); again(pg, w)
            check(f'{name}, English file fails: Try again opens the page', opened(pg, shows), main(pg)[:200])
            c.close()
    b.close()
print('errors:', errs)
