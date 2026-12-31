# Upload pictures through the real croppers against test data
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','roles':'Connector','about':{},'locale':'en','auto_accept':False,'interests':[],'avatar_path':None}
bid = '00000000-0000-4000-8000-0000000000b1'; eid = '00000000-0000-4000-8000-0000000000e1'
pic = 'b/' + bid + '/x.png'
biz = {'id':bid,'name':'DISCO','handle':'disco','links':[],'logo_path':pic}
ev = {'id':eid,'host_id':'u1','business_id':bid,'title':'Launch night','description':'Come by.','starts_at':'2026-12-12T06:00:00Z','ends_at':'2026-12-12T09:00:00Z','timezone':'Pacific/Auckland','venue':'The Bar','city':'Auckland','links':[],'translations':{},'visibility':'members',
      'cover_path':'e/'+eid+'/c.jpg','poster_path':'e/'+eid+'/p.jpg','partners':[{'kind':'sponsor','name':'DISCO','handle':'disco','logo_path':pic},{'kind':'collaborator','name':'Some Label','url':'https://example.com','logo_path':None}]}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[],'businesses':[biz],'business_members':[{'business_id':bid,'profile_id':'u1','role':'admin'}],'business_follows':[],
  'events':[ev],'rsvps':[],'event_organizers':[],'connections':[],'contact_notes':[],'offline_contacts':[],'my_log_events':[],'met_at':[],'conversations':[],'conversation_links':[],'person_follows':[]},
  'rpc':{'am_i_admin':True,'can_i_manage_event':True,'business_follower_count':1,'my_card_token':'tok','my_signup':None}}
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width':W,'height':900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('**/storage/v1/object/public/media/**', lambda r: r.fulfill(path='/tmp/k/' + ('logo.png' if r.request.url.endswith('.png') else 'poster.jpg' if r.request.url.endswith('p.jpg') else 'wide.jpg')))
    pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
    # profile photo through the round cropper
    pg.goto(BASE + '/app/#/profile/name'); pg.wait_for_timeout(900)
    pg.locator('.imgfield input[type=file]').first.set_input_files('/tmp/k/wide.jpg'); pg.wait_for_timeout(700)
    print('cropper open:', pg.locator('.modal .crop-frame.round').is_visible())
    pg.locator('.zoomrow input').fill('0'); pg.wait_for_timeout(200)
    pg.screenshot(path=f'/tmp/k/m{W}_crop.png')
    pg.locator('.modal .btn', has_text='Use this').click(); pg.wait_for_timeout(500)
    pg.locator('form button[type=submit]').last.click(); pg.wait_for_timeout(800)
    if not [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles' and w['r'].get('avatar_path')]: errs.append('the photo was not saved')
    print('uploads:', [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'storage'])
    for hsh in ['#/event/' + eid, '#/event/' + eid + '/edit', '#/b/disco', '#/b/disco/edit', '#/profile', '#/events']:
        pg.goto(BASE + '/app/' + hsh); pg.wait_for_timeout(1000)
        pg.screenshot(path=f'/tmp/k/m{W}_' + hsh.replace('#/', '').replace('/', '_')[:60] + '.png', full_page=True)
        print(hsh, 'ok')
    # sponsor logo with a different shape, keeping its shape
    pg.goto(BASE + '/app/#/event/' + eid + '/edit'); pg.wait_for_timeout(900)
    pg.locator('.partner-row .imgfield input[type=file]').last.set_input_files('/tmp/k/logo.png'); pg.wait_for_timeout(600)
    pg.locator('form button.btn', has_text='Save').last.click(); pg.wait_for_timeout(900)
    print('uploads:', [w['r']['type'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'storage'])
    print('errors:', errs)
    b.close()
