# Work emails and card faces: switch faces, QR link carries the face, add a work email with a new business
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[]}
koze = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Koze Music','handle':'koze','logo_path':None,'parent_id':None}
w1 = {'id':'00000000-0000-4000-8000-0000000000a1','profile_id':'u1','email':'tim@koze.com','title':'Partner','business_id':koze['id'],'position':0}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[{'id':'u1','channels':{},'card_shows':{'work_email':True}}],'work_emails':[w1],'businesses':[koze],'business_members':[]},
  'rpc':{'am_i_admin':True,'my_card_token':'00000000-0000-4000-8000-00000000000f','my_signup':None}}
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width':390,'height':900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(c,u){window.__qr=u}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(900)
    print('faces:', pg.locator('.face').all_inner_texts())
    pg.locator('.face', has_text='Koze').click(); pg.wait_for_timeout(500)
    qr = pg.evaluate('window.__qr') or ''
    print('qr has work card code:', 'k=00000000-0000-4000-8000-000000000100' in qr and '&t=' in qr, '| shows:', pg.locator('.showcard .mycard-id .hint').inner_text())
    if not ('k=00000000-0000-4000-8000-000000000100' in qr and '&t=' in qr): errs.append('work card QR missing its own code or tag: ' + qr)
    if pg.locator('.showcard .mycard-id .hint').inner_text() != 'Partner at Koze Music · Auckland': errs.append('work card line: ' + pg.locator('.showcard').inner_text())
    pg.screenshot(path='/tmp/k/f_card.png', full_page=True)
    pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(900)
    pg.get_by_text('Add a work email').click(); pg.wait_for_timeout(200)
    rows = pg.locator('.workrow'); last = rows.last
    last.locator('input[type=email]').fill('tim@familiarstrangers.org')
    last.locator('input[list]').fill('Brand New Co')
    pg.locator('form button[type=submit]').last.click(); pg.wait_for_timeout(1200)
    w = [x for x in pg.evaluate('window.__writes || []') if x['table'] in ('businesses', 'work_emails')]
    print('writes:', [(x['table'], x['op']) for x in w])
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    pg.screenshot(path='/tmp/k/f_profile.png', full_page=True)
    print('errors:', errs)
    b.close()
