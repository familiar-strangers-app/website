# Step 7b: the lock in front of Admin, and the office account. Uses ui_check's mock.
#  - on the admin list without the code: Admin asks for it; a wrong code says so; the right one opens Admin
#  - nobody enrolled yet: the set-up shows the QR and the key to print, and confirms with a code
#  - 30 minutes idle: it asks again
#  - a member who isn't admin: no Admin in the menu, and #/admin goes to their profile
#  - the office account: only Admin in the menu, other pages go to Admin, and it can switch to a member profile
# python3 tools/adminlock_check.py [width]
from chrome import CHROME
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def open_page(b, mock, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + ';' + init)
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto('http://localhost:8791/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(600)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
admin_page = lambda pg: pg.locator('a[href="#/admin/stats"]').count() == 1
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. On the list, no code yet: Admin is locked
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = True; m['adm'] = {'unlocked': False}; m['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m, '#/admin')
    check('locked: asks for the code', pg.locator('#lock-code').count() == 1 and not admin_page(pg))
    check('locked: no admin data asked for', rpcs(pg, 'admin_signups') == [] and rpcs(pg, 'admin_signups_page') == [])
    check('locked: Admin still in the menu', pg.locator('#side a[href="#/admin"]').count() == 1)
    pg.fill('#lock-code', '000000'); pg.click('#lock-form button[type=submit]'); pg.wait_for_timeout(400)
    check('wrong code: says so, stays locked', pg.locator('[role=alert]:not([hidden])').count() == 1 and not admin_page(pg))
    pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]'); pg.wait_for_timeout(800)
    check('right code: Admin opens', admin_page(pg), pg.inner_text('main')[:200])
    check('right code: verified with the enrolled authenticator', any(a and a.get('factorId') == 'f1' for a in rpcs(pg, 'mfa:verify')))
    check('locked: fits the screen', nowide(pg))
    check('locked: no page errors', not pe, pe)
    ctx.close()

    # 2. Nobody enrolled: the set-up, with the key to print
    m2 = copy.deepcopy(m); m2['mfa'] = {'verified': False}
    ctx, pg, pe = open_page(b, m2, '#/admin')
    check('set-up: QR and key shown', pg.locator('.lock-qr').count() == 1 and 'JBSWY3DPEHPK3PXP' in pg.inner_text('.lock-secret'))
    check('set-up: says to print it and keep it offline', pg.locator('.lock-setup button:has-text("Print")').count() == 1)
    check('set-up: enrolled a new authenticator', len(rpcs(pg, 'mfa:enroll')) == 1)
    pg.fill('#lock-code', '123456'); pg.click('#lock-form button[type=submit]'); pg.wait_for_timeout(800)
    check('set-up: confirming opens Admin', admin_page(pg))
    check('set-up: verified the new authenticator', any(a and a.get('factorId') == 'f-new' for a in rpcs(pg, 'mfa:verify')))
    check('set-up: fits the screen', nowide(pg))
    ctx.close()

    # 3. Code entered, but 31 minutes ago and Admin not used since: asks again
    m3 = copy.deepcopy(base); m3['rpc']['am_i_admin'] = True; m3['mfa'] = {'ageSec': 31 * 60}; m3['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m3, '#/admin')
    check('idle: asks again after 30 minutes', pg.locator('#lock-code').count() == 1 and not admin_page(pg))
    ctx.close()
    # ...but a fresh code opens straight away
    m3b = copy.deepcopy(base); m3b['rpc']['am_i_admin'] = True; m3b['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m3b, '#/admin')
    check('fresh code: Admin opens without asking', admin_page(pg) and pg.locator('#lock-code').count() == 0)
    ctx.close()

    # 4. A member who isn't admin
    m4 = copy.deepcopy(base); m4['rpc']['am_i_admin'] = False
    ctx, pg, pe = open_page(b, m4, '#/admin')
    check('member: no Admin in the menu', pg.locator('#side a[href="#/admin"]').count() == 0)
    check('member: #/admin goes to the profile', 'admin' not in pg.evaluate('location.hash'))
    check('member: no switch line', pg.locator('#switch-account').count() == 0)
    ctx.close()

    # 5. The office account
    m5 = copy.deepcopy(base); m5['rpc']['am_i_admin'] = True; m5['adm'] = {'backoffice': True, 'staff': True}; m5['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m5, '#/contacts')
    check('office: other pages go to Admin', pg.evaluate('location.hash') == '#/admin' and admin_page(pg))
    side = pg.locator('#side')
    check('office: menu is Admin only', side.locator('a[href="#/contacts"]').count() == 0 and side.locator('a[href="#/settings"]').count() == 0
          and side.locator('a[href="#/admin"]').count() == 1)
    check('office: switch to my profile', side.locator('#switch-account').count() == 1 and 'profile' in side.locator('#switch-account').inner_text().lower())
    check('office: fits the screen', nowide(pg))
    check('office: no page errors', not pe, pe)
    ctx.close()

    # 6. A staff-level member or a staff admin on their own account: no hint of the office account on a fresh device...
    m6 = copy.deepcopy(base); m6['rpc']['am_i_admin'] = False; m6['adm'] = {'staff': True}
    ctx, pg, pe = open_page(b, m6, '#/profile')
    check('staff level: no switch line on a fresh device', pg.locator('#switch-account').count() == 0)
    ctx.close()
    m6b = copy.deepcopy(base); m6b['rpc']['am_i_admin'] = True; m6b['adm'] = {'listed': True, 'kind': 'staff'}; m6b['rpc']['admin_signups'] = []
    ctx, pg, pe = open_page(b, m6b, '#/profile')
    check('staff admin: Admin in the menu, no switch line', pg.locator('#side a[href="#/admin"]').count() == 1 and pg.locator('#switch-account').count() == 0)
    ctx.close()
    # ...but once the office account has signed in on this device, its profile can switch back to it
    ctx, pg, pe = open_page(b, m6, '#/profile',
        "localStorage.setItem('fs_other_session', JSON.stringify({kind: 'office', access_token: 'a', refresh_token: 'r'}));")
    check('after the office signed in here: switch to the office account', pg.locator('#switch-account').count() == 1 and 'office' in pg.locator('#switch-account').inner_text().lower())
    ctx.close()
    b.close()
print('errors:', errs)
