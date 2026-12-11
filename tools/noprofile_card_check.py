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
    check('no profile: the card is kept for later, with its share tag', pend == {'h': 'leo', 'k': CODE, 'f': None, 't': 'abc12345xy'}, pend)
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

    # a database from before 'member': the old button, as before
    c, pg = ctx_for(mock(card()))
    pg.goto(URL); pg.wait_for_timeout(1200)
    check('older database: the old add button', pg.locator('button', has_text='Add to my Familiar Strangers').count() == 1)
    c.close()
    b.close()
print('errors:', errs)
