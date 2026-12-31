# Edit screens: a form's save bar appears on change and stays at the top (a new event), a section open on the profile has no
# bar (new-look 04), and leaving either with something typed asks first
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[]}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[],'businesses':[{'id':'b1','name':'Disco','handle':'disco','status':'active'}],'business_members':[{'business_id':'b1','profile_id':'u1','role':'admin'}]},'rpc':{'am_i_admin':True,'my_signup':None,'my_card_token':'t'}}
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    errs = []
    for W in (390, 1280):
        ctx = b.new_context(viewport={'width':W,'height':800})
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        dialogs = []
        def on_dialog(d): dialogs.append(d.message); d.dismiss()
        def fresh():   # a page of its own: one with something typed on it asks before it reloads
            pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', on_dialog); return pg
        pg = fresh()
        pg.goto(BASE + '/app/#/b/disco/edit'); pg.wait_for_timeout(900)
        before = pg.locator('.savebar').is_visible()
        pg.locator('main input[type=text], main input:not([type])').first.fill('Timothy'); pg.wait_for_timeout(100)
        pg.mouse.wheel(0, 6000); pg.wait_for_timeout(300)
        box = pg.locator('.savebar').bounding_box()
        if W < 900: pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
        pg.locator('.nav-item', has_text='Contacts').click(); pg.wait_for_timeout(400)
        stayed = pg.url.endswith('#/b/disco/edit')
        pg.screenshot(path=f'/tmp/k/edit{W}.png')
        ok = [not before, bool(box and box['y'] < 90), len(dialogs) == 1, stayed]
        # save for real and make sure nothing sends a column members can't change
        if W >= 900:
            pg.locator('.savebar .btn', has_text='Save').click(); pg.wait_for_timeout(800)
        pg = fresh(); pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900); dialogs.clear()
        pg.locator('#ways-edit').click(); pg.wait_for_timeout(300)
        pg.get_by_role('button', name='Add a way to reach you').click(); pg.locator('input[name=signal]').fill('tim.1')
        ok.append(pg.locator('.savebar').count() == 0)
        if W < 900: pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
        pg.locator('.nav-item', has_text='Contacts').click(); pg.wait_for_timeout(400)
        ok.append(len(dialogs) == 1 and pg.url.endswith('#/profile') and pg.locator('input[name=signal]').input_value() == 'tim.1')
        if W >= 900:
            pg = fresh(); pg.goto(BASE + '/app/#/profile/name'); pg.wait_for_timeout(900)
            pg.locator('input[name=city]').fill('Lima'); pg.keyboard.press('Escape'); pg.locator('.editp button[type=submit]').click(); pg.wait_for_timeout(800)
            ok.append(any(w['table'] == 'profiles' and w['op'] == 'update' for w in pg.evaluate('window.__writes || []')))
            if pg.evaluate('window.__badUpdate || null'): errs.append('update sends id on ' + pg.evaluate('window.__badUpdate'))
        if not all(ok): errs.append(f'{W}: {ok}')
        print(W, 'bar hidden before:', not before, '| bar near top after scroll:', box and box['y'] < 90, '| asked before leaving:', bool(dialogs), '| stayed:', stayed)
        print('errors:', errs)
        ctx.close()
    b.close()
