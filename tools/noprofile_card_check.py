# A card link opened by someone signed in who hasn't saved a profile yet (between the welcome email and first-time
# setup): the card shows, "add" keeps the card for later instead of failing, and saving the profile connects them
# (with the card's code and share tag), on the welcome screen. A database from before 'member' keeps the old button.
# Usage: python3 tools/noprofile_card_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
CODE = '00000000-0000-4000-8000-00000000c0de'
URL = f'{BASE}/app/card.html?h=leo&k={CODE}&t=abc12345xy'
def card(**over):
    c = {'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'channels': {}}
    c.update(over); return c
def mock(c):
    return {'session': {'user': {'id': 'u9', 'email': 'nell@example.test'}}, 'tables': {'profiles': [], 'profile_private': [], 'businesses': [], 'business_members': [], 'work_emails': []},
            'rpc': {'public_card': c, 'am_i_approved': True, 'am_i_admin': False, 'my_signup': None, 'my_card_token': 't', 'connect_by_card': 'c1'}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m):
        c = b.new_context(viewport={'width': size, 'height': 900})
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
        c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg

    # no profile yet: the card shows, and the button says what comes next
    c, pg = ctx_for(mock(card(member=False)))
    pg.goto(URL); pg.wait_for_timeout(1200)
    txt = pg.locator('main').inner_text()
    btn = pg.locator('button', has_text='Finish your profile to add Leo')
    check('no profile: the card shows', 'Leo Park' in txt, txt[:120])
    check('no profile: the button says finish your profile', btn.count() == 1, txt[:300])
    btn.click(); pg.wait_for_timeout(1500)
    pend = json.loads(pg.evaluate("localStorage.getItem('fs_pending_card') || 'null'") or 'null')
    now_ms = pg.evaluate('Date.now()')
    check('no profile: the card is kept for later, with its share tag', pend and {k: pend.get(k) for k in 'hkft'} == {'h': 'leo', 'k': CODE, 'f': None, 't': 'abc12345xy'}, pend)
    check('no profile: the kept card says when, and for whom', pend and isinstance(pend.get('at'), (int, float)) and 0 <= now_ms - pend['at'] < 60000 and pend.get('by') == 'u9', pend)
    check('no profile: no connect tried from the card page', not [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'connect_by_card'])
    check('no profile: on to the app', pg.url.rstrip('/').endswith('/app') or pg.url.endswith('/app/'), pg.url)
    # the app shows first-time setup; saving the profile connects them to the kept card
    pg.wait_for_timeout(800)
    check('first-time setup shows', pg.locator('form input[name=handle]').count() == 1, pg.locator('main').inner_text()[:200] if pg.locator('main').count() else '')
    pg.locator('form input[name=handle]').fill('nell_z')
    pg.locator('form input[name=first_name]').fill('Nell')
    pg.locator('form button[type=submit]').first.click()
    try: pg.wait_for_selector('p.flash', timeout=5000)
    except Exception: pass
    flashed = ' '.join(pg.evaluate("[...document.querySelectorAll('p.flash')].map(e => e.textContent)"))
    calls = [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'connect_by_card']
    check('saving the profile connects to the kept card', len(calls) == 1 and calls[0]['args'] == {'p_handle': 'leo', 'p_token': CODE, 'p_face': None, 'p_tag': 'abc12345xy'}, calls)
    check('the kept card is used up', pg.evaluate("localStorage.getItem('fs_pending_card')") is None)
    body = pg.locator('main').inner_text()
    check('the welcome screen stays, and says connected', "You're connected." in flashed and 'Your card is ready' in body and not pg.url.endswith('#/contacts'), (pg.url, flashed, body[:200]))
    pg.screenshot(path=f'/tmp/k/noprofile_card_{size}.png', full_page=True)
    c.close()

    # The kept card lasts a day, only for whoever kept it (or whoever signs in next, if kept signed out), and goes on
    # sign-out. Opened as a member with a profile, so the app tries it at boot.
    def member_mock():
        m = mock(card()); m['tables']['profiles'] = [{'id': 'u9', 'handle': 'nell_z', 'first_name': 'Nell'}]
        m['tables']['profile_private'] = [{'id': 'u9'}]; return m
    HOUR = 3600 * 1000
    def kept_card(age_h=None, by=None, fail=0):
        c, pg = ctx_for(member_mock())
        rec = {'h': 'leo', 'k': CODE, 'f': None, 't': 'abc12345xy'}
        if by: rec['by'] = by
        stamp = '' if age_h is None else "r.at = Date.now() - %d;" % int(age_h * HOUR)
        pg.add_init_script("if (!sessionStorage.getItem('seeded')) { sessionStorage.setItem('seeded', '1'); const r = %s; %s localStorage.setItem('fs_pending_card', JSON.stringify(r)); } window.__rpcFailIf = %s;" % (json.dumps(rec), stamp, "n => n === 'connect_by_card'" if fail else 'null'))
        pg.goto(BASE + '/app/'); pg.wait_for_timeout(1500 if not fail else 4500)
        calls = [r for r in (pg.evaluate('window.__rpcs || []') or []) if r['fn'] == 'connect_by_card']
        left = json.loads(pg.evaluate("localStorage.getItem('fs_pending_card') || 'null'") or 'null')
        return c, pg, calls, left
    WANT = {'p_handle': 'leo', 'p_token': CODE, 'p_face': None, 'p_tag': 'abc12345xy'}
    c, pg, calls, left = kept_card(age_h=1)
    check('a fresh kept card connects, with its code and tag, and is used up', len(calls) == 1 and calls[0]['args'] == WANT and left is None, (calls, left))
    c.close()
    c, pg, calls, left = kept_card(age_h=25)
    check('a 25-hour-old kept card is never used, and is removed', not calls and left is None, (calls, left))
    c.close()
    c, pg, calls, left = kept_card(age_h=1, by='u7')
    check("a card kept by someone else signed in is never used, and is removed", not calls and left is None, (calls, left))
    c.close()
    c, pg, calls, left = kept_card(age_h=6 * 24, by='u9')
    check('a card kept by the same person, signed in, lasts a week: 6 days old connects', len(calls) == 1 and calls[0]['args'] == WANT and left is None, (calls, left))
    c.close()
    c, pg, calls, left = kept_card(age_h=8 * 24, by='u9')
    check('... and 8 days old is never used, and is removed', not calls and left is None, (calls, left))
    c.close()
    c, pg, calls, left = kept_card(age_h=-5)
    check('a kept card dated in the future (a wrong clock) still connects', len(calls) == 1 and left is None, (calls, left))
    c.close()
    c, pg, calls, left = kept_card(age_h=-5, fail=True)
    now_ms = pg.evaluate('Date.now()')
    check('... and if it can\'t yet, its time is moved to now', left is not None and 0 <= now_ms - left.get('at', 0) < 60000, (now_ms, left))
    c.close()
    c, pg, calls, left = kept_card()
    check('an old kept card with no time connects', len(calls) == 1 and calls[0]['args'] == WANT and left is None, (calls, left))
    c.close()
    c, pg, calls, left = kept_card(fail=True)
    check('an old kept card that can\'t connect yet is kept, now with the time it was first seen', left is not None and isinstance(left.get('at'), (int, float)) and len(calls) >= 2, (calls, left))
    first_at = left and left.get('at')
    pg.reload(); pg.wait_for_timeout(4500)
    left = json.loads(pg.evaluate("localStorage.getItem('fs_pending_card') || 'null'") or 'null')
    check('the first-seen time is not moved on the next open', left is not None and left.get('at') == first_at, (first_at, left))
    c.close()
    # the member's own Sign out removes any kept card; a sign-out the app didn't start (an expired session, another tab)
    # removes only one kept by a signed-in person, so a card kept signed out (scan-to-connect) is never lost to it
    SAVE = "localStorage.setItem('fs_pending_card', JSON.stringify({h:'leo',k:'%s',f:null,t:null,at:Date.now(),by:%s}))"
    LEFT = "localStorage.getItem('fs_pending_card')"
    c, pg, calls, left = kept_card(fail=True)
    pg.evaluate(SAVE % (CODE, 'null'))
    pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(1200)
    out = pg.locator('button', has_text='Sign out')   # the menu's, which may sit off screen at phone size
    check('the menu has sign out', out.count() >= 1)
    out.first.dispatch_event('click'); pg.wait_for_timeout(500)
    check('signing out removes a card kept signed out', pg.evaluate(LEFT) is None)
    c.close()
    c, pg, calls, left = kept_card(fail=True)
    pg.evaluate(SAVE % (CODE, "'u9'"))
    pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(1200)
    pg.locator('button', has_text='Sign out').first.dispatch_event('click'); pg.wait_for_timeout(500)
    check('signing out removes a card kept signed in', pg.evaluate(LEFT) is None)
    c.close()
    c, pg, calls, left = kept_card(fail=True)
    pg.evaluate(SAVE % (CODE, "'u9'"))
    pg.evaluate("window.__authCb('SIGNED_OUT', null)"); pg.wait_for_timeout(500)
    check("a sign-out the app didn't start removes a card kept signed in", pg.evaluate(LEFT) is None)
    c.close()
    c, pg, calls, left = kept_card(fail=True)
    pg.evaluate(SAVE % (CODE, 'null'))
    pg.evaluate("window.__authCb('SIGNED_OUT', null)"); pg.wait_for_timeout(500)
    check("a sign-out the app didn't start leaves a card kept signed out", pg.evaluate(LEFT) is not None)
    c.close()

    # a database from before 'member': the old button, as before
    c, pg = ctx_for(mock(card()))
    pg.goto(URL); pg.wait_for_timeout(1200)
    check('older database: the old add button', pg.locator('button', has_text='Add to my Familiar Strangers').count() == 1)
    c.close()
    b.close()
print('errors:', errs)
