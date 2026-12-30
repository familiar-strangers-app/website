# A card or event link opens when the sign-in kept in this browser has run out and can't be renewed (CLAUDE.md rule 1):
# the renewal hangs, or the server answers 503. Every call of the signed-in client waits for that renewal, so the page
# reads the link with a client that has no sign-in, leaves the kept one alone, and doesn't move when the renewal is
# answered later; a press then does what it does for the person as they stand.
# This one runs the real supabase-js from docs/app/vendor, since the stand-in's getSession answers at once. Every call to
# anywhere but this machine is answered here, in answer() below; nothing leaves it.
# Usage: python3 tools/signinwait_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, re, sys, time
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
CODE, EV, G = '00000000-0000-4000-8000-00000000c0de', '00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000a1'
CARD = {'handle': 'samito', 'first_name': 'Sam', 'last_name': 'Ito', 'channels': {}, 'member': True}
EVENT = {'id': EV, 'title': 'Low-key Thursdays', 'starts_at': '2099-02-03T08:00:00+00:00', 'timezone': 'Pacific/Auckland', 'city': 'Auckland', 'venue': 'Box', 'host': {'name': 'Lee Park'}, 'member': False, 'signed_in': False}
GUEST = {'event_id': EV, 'first_name': 'Kim', 'from_name': 'Lee Park', 'message': None, 'rsvp': None, 'can_rsvp': True, 'address': None, 'description': None}
KEY = 'sb-' + re.search(r"SUPABASE_URL: 'https://(\w+)\.", open('docs/config.js').read())[1] + '-auth-token'
OLD, NEW = 'old.user.token', 'new.user.token'
USER = {'id': '00000000-0000-4000-8000-000000000001', 'email': 'tim@post.example'}
def sign_in(token, left): return {'access_token': token, 'refresh_token': 'r-' + token, 'token_type': 'bearer', 'expires_in': 3600, 'expires_at': int(time.time()) + left, 'user': USER}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:500]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    class Page:
        # renewal: 'hangs' (until renew()), '503', or 'ok'
        def __init__(s, path, renewal, card=CARD):
            s.renewal, s.card, s.waiting, s.calls = renewal, card, [], []
            s.c = b.new_context(viewport={'width': size, 'height': 900})
            s.c.add_init_script(f"if (!localStorage.getItem('{KEY}')) localStorage.setItem('{KEY}', {json.dumps(json.dumps(sign_in(OLD, -600)))})")
            s.c.route('**/*', s.answer); s.pg = s.c.new_page(); s.pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
            s.pg.goto(BASE + path, wait_until='commit')
        def give(s, r, body, status=200):
            r.fulfill(status=status, headers={'access-control-allow-origin': '*', 'access-control-allow-headers': '*'}, content_type='application/json', body=json.dumps(body))
        def answer(s, r):
            u = r.request.url
            if u.startswith((BASE + '/', 'data:', 'blob:')): return r.continue_()
            if r.request.method == 'OPTIONS': return s.give(r, {})
            if '/auth/v1/token' in u:
                if s.renewal == 'hangs': return s.waiting.append(r)
                return s.give(r, {}, 503) if s.renewal == '503' else s.give(r, sign_in(NEW, 3600))
            m = re.search(r'/rest/v1/(?:rpc/)?(\w+)', u)
            if not m: return s.give(r, {})
            fn = m[1]; s.calls.append((fn, r.request.headers.get('authorization', '')))
            s.give(r, {'open_card': s.card, 'card_state': {'state': 'none'}, 'ask_by_card': {'state': 'sent'}, 'public_event': EVENT, 'guest_invite_view': GUEST,
                       'guest_rsvp': {**GUEST, 'ok': True, 'rsvp': 'going', 'address': '1 Queen St'}}.get(fn, []))
        def renew(s):
            s.renewal = 'ok'
            for r in s.waiting: s.give(r, sign_in(NEW, 3600))
            s.waiting = []
        def sent(s, fn): return [a for f, a in s.calls if f == fn]
        def text(s): return s.pg.locator('body').inner_text()
        def sees(s, sel, secs=13):
            t = time.time()
            try: s.pg.wait_for_selector(sel, timeout=secs * 1000); return time.time() - t
            except Exception: return None
        def close(s):
            for r in s.waiting:
                try: r.abort()
                except Exception: pass
            s.c.close()
    LINK, IN = f'/app/card.html?h=samito&k={CODE}', 'button:has-text("Sign in to connect")'
    asked_as = lambda calls, token: bool(calls) and all((token in a) for a in calls)
    stranger = lambda calls: bool(calls) and not any(OLD in a or NEW in a for a in calls)

    for how in ('hangs', '503'):
        x = Page(LINK, how); took = x.sees(IN)
        check(f'the renewal {how}: the card opens, as for a stranger', took is not None and 'Sam Ito' in x.text() and stranger(x.sent('open_card')), (took, x.sent('open_card'), x.text()[:200]))
        check(f'the renewal {how}: the sign-in kept here is left alone', OLD in (x.pg.evaluate(f"localStorage.getItem('{KEY}')") or ''))
        if took is not None:
            x.pg.locator(IN).click(); x.pg.wait_for_url(re.compile(r'/app/\?v=\d+$'), timeout=6000)
            check(f'the renewal {how}, a press while still not known: the card is kept, on to sign in', json.loads(x.pg.evaluate("localStorage.getItem('fs_pending_card')") or '{}').get('k') == CODE)
        x.close()

    # answered later: nothing moves; then a press
    x = Page(LINK, 'hangs'); x.sees(IN); x.pg.evaluate("window.__same = document.querySelector('.scancard')"); x.renew(); x.pg.wait_for_timeout(1500)
    check('answered later: the page stays as it was drawn', x.pg.evaluate("window.__same === document.querySelector('.scancard')") and 'card.html' in x.pg.url and not x.sent('ask_by_card'), x.pg.url)
    x.pg.locator(IN).click(); said = x.sees('.saybox', 8)
    check('then a press asks, as the person signed in, once', said is not None and 'We’ve asked Sam.' in x.text() and len(x.sent('ask_by_card')) == 1 and asked_as(x.sent('ask_by_card'), NEW), (x.sent('ask_by_card'), x.text()[:300])); x.close()
    x = Page(LINK, 'hangs', {**CARD, 'member': False}); x.sees(IN); x.renew(); x.pg.wait_for_timeout(500); x.pg.locator(IN).click(); said = x.sees('button:has-text("Add my name")', 8)
    check('with no profile yet, the press says to add a name first, and asks nobody', said is not None and not x.sent('ask_by_card'), x.text()[:300]); x.close()
    x = Page(LINK, 'ok'); x.pg.wait_for_url(re.compile('#/scan/'), timeout=9000)
    check('renewed in time: the card opens inside the app, as before', '#/scan/samito/' in x.pg.url); x.close()

    # the event links, and the app's own addresses
    for how in ('hangs', '503'):
        x = Page(f'/app/event.html?id={EV}', how); took = x.sees('.evtitle')
        check(f'the renewal {how}: the event link opens the event', took is not None and stranger(x.sent('public_event')), (took, x.text()[:200])); x.close()
    x = Page(f'/app/event.html?id={EV}&g={G}', 'hangs'); took = x.sees('.guestrsvp button')
    if took is not None: x.pg.locator('.guestrsvp button[data-rsvp="going"]').click(); took = x.sees('.guestsaved', 6)
    check('an invite’s link: the answer is saved', took is not None and '1 Queen St' in x.text() and stranger(x.sent('guest_rsvp')), (x.sent('guest_rsvp'), x.text()[:300])); x.close()
    for how in ('hangs', '503'):
        x = Page(f'/app/#/event/{EV}', how); took = x.sees('.evtitle', 16)
        check(f'the renewal {how}: the app’s event link opens the event', took is not None and 'event.html' in x.pg.url, (x.pg.url, x.text()[:200])); x.close()
    x = Page(f'/app/#/scan/samito/{CODE}/-/-', 'hangs'); took = x.sees(IN, 16)
    check('the app’s card address: the card opens', took is not None and 'card.html' in x.pg.url, (x.pg.url, x.text()[:200])); x.close()
    b.close()
print('errors:', errs)
