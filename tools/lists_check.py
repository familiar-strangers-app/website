# Businesses and events lists: "mine" first, then search that filters
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[]}
fs = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Familiar Strangers','handle':'familiarstrangers','city':None,'parent_id':None}
akl = {'id':'00000000-0000-4000-8000-0000000000b2','name':'Familiar Strangers Auckland','handle':'fs_auckland','city':'Auckland','parent_id':fs['id']}
other = {'id':'00000000-0000-4000-8000-0000000000b3','name':'DISCO','handle':'disco','city':'LA','parent_id':None}
ev1 = {'id':'e1','host_id':'u1','business_id':akl['id'],'title':'Auckland drinks','starts_at':'2026-12-20T06:00:00Z','timezone':'Pacific/Auckland','venue':'The Bar','city':'Auckland','translations':{}}
ev2 = {'id':'e2','host_id':'u9','business_id':other['id'],'title':'DISCO party','starts_at':'2026-12-21T06:00:00Z','timezone':'America/Los_Angeles','venue':'Echo','city':'LA','translations':{}}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[],'businesses':[fs,akl,other],
  'business_members':[{'business_id':fs['id'],'profile_id':'u1','role':'admin'},{'business_id':akl['id'],'profile_id':'u1','role':'admin'}],
  'events':[ev1,ev2],'rsvps':[{'event_id':'e2','profile_id':'u1','status':'going'}],'event_organizers':[],'my_log_events':[]},'rpc':{'am_i_admin':True}}
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    ctx = b.new_context(viewport={'width':390,'height':900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
    pg.goto('http://localhost:8791/app/#/businesses'); pg.wait_for_timeout(900)
    txt = pg.locator('main').inner_text()
    print('object text shown:', '[object' in txt)
    print('headings:', pg.locator('main h2').all_inner_texts())
    pg.locator('main input[type=search]').fill('disco'); pg.wait_for_timeout(200)
    print('visible after "disco":', [l for l in pg.locator('main ul.biztree').last.locator(':scope > li:visible').all_inner_texts()])
    pg.locator('main input[type=search]').fill('auck'); pg.wait_for_timeout(200)
    print('office found by search:', pg.locator('main ul.biztree').last.locator('li.office:visible').count() == 1)
    pg.screenshot(path='/tmp/k/l_biz.png', full_page=True)
    pg.goto('http://localhost:8791/app/#/events'); pg.wait_for_timeout(900)
    print('headings:', pg.locator('main h2').all_inner_texts())
    pg.screenshot(path='/tmp/k/l_ev.png', full_page=True)
    print('errors:', errs)
    b.close()
