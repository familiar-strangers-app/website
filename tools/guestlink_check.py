# Hidden events 11: a guest link to a hidden event is for the person it was sent to.
#  - a signed-in member who isn't a reader, on someone else's link: the private page, one line saying the invite was sent
#    to someone else, nothing of the event, no form, nothing offered. In all three languages, on the screen
#  - as before for everyone else: their own invite (sign-in address, a confirmed work address), a reader, someone signed
#    in with no profile, signed out, and the same link to an event that isn't hidden
#  - a failed read is "couldn't load", never this line; Try again asks afresh
#  - the browser changes hands: each load shows what that person gets, both ways
# Usage: python3 tools/guestlink_check.py 390   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)

EID, TOK = '00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000a7'
URL = f'{BASE}/app/event.html?id={EID}&g={TOK}'
DANA, LEE = 'dana@example.com', 'lee@example.com'
LINE = {l: json.load(open(f'docs/app/i18n/{l}.json'))['guest.not_yours'] for l in ('en', 'ja', 'es-419')}
EVENT = {'id': EID, 'title': 'Secret supper', 'translations': {}, 'starts_at': '2027-01-20T08:00:00Z', 'ends_at': '2027-01-20T10:00:00Z', 'timezone': 'UTC',
         'venue': 'Back room', 'city': 'Auckland', 'address': None, 'description': 'Upstairs.', 'members_only': True, 'cancelled': False, 'rsvp_open': True, 'over': False,
         'poster_path': None, 'cover_path': None, 'look': {}, 'poster_line': None, 'host': {'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'business': True},
         'house': False, 'signed_in': False, 'my_rsvp': None}
VIEW = {'event_id': EID, 'first_name': 'Dana', 'from_name': 'Mara', 'message': 'Do come.', 'can_rsvp': True, 'rsvp': None, 'address': None, 'description': 'Upstairs.'}
LEE_S = {'user': {'id': 'lee', 'email': LEE}}
def mock(session=LEE_S, vis='hidden', profile=True, **more):
    return dict({'session': session, 'guestEmail': DANA,
                 'tables': {'profiles': [{'id': 'lee', 'handle': 'lee', 'first_name': 'Lee', 'last_name': 'Test', 'about': {}, 'locale': 'en', 'interests': []}] if profile else [], 'work_emails': []},
                 'rpc': {'public_event': dict(EVENT, visibility=vis, signed_in=bool(session), member=bool(session) and profile), 'guest_invite_view': VIEW, 'invite_clicked': EID,
                         'guest_rsvp': dict(VIEW, rsvp='going', address='1 Queen St', ok=True)}}, **more)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_at(m, init='', lang='en', url=URL):
        ctx = b.new_context(viewport={'width': W, 'height': 900}, locale=lang, timezone_id='UTC')
        ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.__dbTiming={pauseMs:50};' + init)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror: {e}'))
        pg.goto(url); pg.wait_for_selector('main section', timeout=15000); pg.wait_for_timeout(500)
        return ctx, pg
    text = lambda pg: pg.locator('main').inner_text()
    def not_yours(pg, tag, line=LINE['en']):
        x = text(pg)
        check(f'{tag}: the private page with the line', pg.locator('.evpriv h1').count() == 1 and pg.locator('.evpriv .notyours').all_inner_texts() == [line] and 'Northside Records' in x, x)
        check(f'{tag}: nothing of the event or the guest', not any(s in x + pg.title() for s in ('Secret supper', 'Back room', 'Auckland', 'Upstairs', 'Dana', 'Mara', 'Do come')), x)
        check(f'{tag}: no form, nothing offered', pg.locator('main button, main form, .guestrsvp, .joinline, main canvas, main img, a[href*="join.html"], main a[href*="' + TOK + '"]').count() == 0
              and pg.locator('main a').count() == 1, pg.locator('main').inner_html())
        check(f'{tag}: stays here, on the screen', pg.url == URL and pg.evaluate('document.documentElement.scrollWidth') <= W + 1, pg.url)
    def as_guest(pg, tag):   # the guest page as it always was
        x = text(pg)
        check(f'{tag}: the guest page, greeting and three answers', 'Secret supper' in x and 'Hi Dana, Mara invited you.' in x and pg.locator('.guestrsvp button').count() == 3
              and pg.locator('.evpriv, .notyours').count() == 0 and pg.url == URL, x)

    # 1. someone else's link, in each language
    for lang in ('en', 'ja', 'es-419'):
        ctx, pg = open_at(mock(), lang=lang, init=f"localStorage.setItem('fs_locale', '{lang}');")
        if pg.locator('select.lang').input_value() != lang: pg.locator('select.lang').select_option(lang); pg.wait_for_timeout(400)
        not_yours(pg, f"someone else's link, {lang}", LINE[lang])
        pg.screenshot(path=f'/tmp/k/guestlink_{lang}_{W}.png'); ctx.close()
    # the stub refuses the answer too, as the database does
    ctx, pg = open_at(mock())
    r = pg.evaluate("""async t => { const c = (await import('/app/vendor/supabase-js-2.49.4.js')).createClient();
      return (await c.rpc('guest_rsvp', { p_token: t, p_status: 'going' })).data; }""", TOK)
    check('stub: guest_rsvp refused for the same caller', r == {'ok': False, 'why': 'not_found'}, r); ctx.close()

    # 2. everyone else, as before
    work = mock(); work['guestEmail'] = 'Lee@hiswork.com'; work['tables']['work_emails'] = [{'profile_id': 'lee', 'email': 'lee@hiswork.com'}]
    for tag, m in (('their own invite, sign-in address', mock(guestEmail=LEE)), ('their own invite, work address', work), ('a member who is a reader', mock(reader=True)),
                   ('signed in, no profile', mock(profile=False)), ('signed out', mock(session=None)), ('a member, an event that is not hidden', mock(vis='members')), ('signed out, not hidden', mock(session=None, vis='public'))):
        ctx, pg = open_at(m); as_guest(pg, tag)
        pg.locator('.guestrsvp button[data-rsvp="going"]').click(); pg.wait_for_timeout(500)
        check(f'{tag}: the answer saves', '1 Queen St' in text(pg) and pg.locator('.guestrsvp button[data-rsvp="going"][aria-pressed="true"]').count() == 1, text(pg)); ctx.close()
    ctx, pg = open_at(mock(), url=URL.split('&g=')[0])
    check('no guest link: the private page, without the line', pg.locator('.evpriv').count() == 1 and pg.locator('.notyours').count() == 0, text(pg)); ctx.close()

    # 3. a failed read: tried again, then "couldn't load", never the line
    for who, m in (("someone else's link", mock()), ('their own', mock(guestEmail=LEE))):
        ctx, pg = open_at(m, init="window.__rpcFailIf = n => n === 'guest_invite_view';")
        tries = len([r for r in pg.evaluate('window.__rpcs') if r['fn'] == 'guest_invite_view'])
        check(f'a failed read, {who}: tried again, then "couldn\'t load"', tries > 1 and "We couldn't load this event" in text(pg) and pg.locator('.evpriv, .notyours').count() == 0, (tries, text(pg)))
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('main button', has_text='Try again').click(); pg.wait_for_timeout(800)
        (not_yours if m['guestEmail'] == DANA else as_guest)(pg, f'try again, {who}'); ctx.close()

    # 4. the same tab changes hands: Lee, then signed out, then Dana (a member by now), then Lee again
    ctx, pg = open_at(mock(), init="""{ const who = sessionStorage.getItem('who');
      if (who === 'out') window.__MOCK.session = null;
      if (who === 'dana') { window.__MOCK.session = { user: { id: 'dana', email: 'dana@example.com' } }; window.__MOCK.tables.profiles.push({ id: 'dana', handle: 'dana', first_name: 'Dana' }); } }""")
    not_yours(pg, 'changes hands, Lee')
    for who, then in (('out', as_guest), ('dana', as_guest), ('lee', not_yours)):
        pg.evaluate("w => sessionStorage.setItem('who', w)", who); pg.reload(); pg.wait_for_selector('main section', timeout=15000); pg.wait_for_timeout(500)
        then(pg, f'changes hands, then {who}')
    ctx.close()
    b.close()
print('errors:', errs)
