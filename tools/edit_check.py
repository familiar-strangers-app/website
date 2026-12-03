# Edit screens: save bar appears on change, stays at the top, and leaving asks first
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[]}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[],'businesses':[],'business_members':[]},'rpc':{'am_i_admin':True,'my_signup':None,'my_card_token':'t'}}
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    for W in (390, 1280):
        ctx = b.new_context(viewport={'width':W,'height':800})
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
        ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        dialogs = []
        def on_dialog(d): dialogs.append(d.message); d.dismiss()
        pg.on('dialog', on_dialog)
        pg.goto('http://localhost:8791/app/#/profile/edit'); pg.wait_for_timeout(900)
        before = pg.locator('.savebar').is_visible()
        pg.locator('main input[type=text], main input:not([type])').first.fill('Timothy'); pg.wait_for_timeout(100)
        pg.mouse.wheel(0, 6000); pg.wait_for_timeout(300)
        box = pg.locator('.savebar').bounding_box()
        if W < 900: pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
        pg.locator('.nav-item', has_text='Contacts').click(); pg.wait_for_timeout(400)
        stayed = pg.url.endswith('#/profile/edit')
        pg.screenshot(path=f'/tmp/k/edit{W}.png')
        # save for real and make sure nothing sends a column members can't change
        if W >= 900:
            pg.locator('.savebar .btn', has_text='Save').click(); pg.wait_for_timeout(800)
            if pg.evaluate('window.__badUpdate || null'): errs.append('update sends id on ' + pg.evaluate('window.__badUpdate'))
        print(W, 'bar hidden before:', not before, '| bar near top after scroll:', box and box['y'] < 90, '| asked before leaving:', bool(dialogs), '| stayed:', stayed)
        print('errors:', errs)
        ctx.close()
    b.close()
