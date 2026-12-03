# Venue/address finder on a new event, and finding members by email or business
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','about':{},'locale':'en','interests':[]}
fs = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Familiar Strangers','handle':'familiarstrangers','parent_id':None,'links':[]}
venue = {'id':'00000000-0000-4000-8000-0000000000b9','name':'The Wine Cellar','handle':'winecellar','is_venue':True,'address':'183 Karangahape Road','city':'Auckland','lat':-36.858,'lng':174.758}
sam = {'id':'00000000-0000-4000-8000-000000000002','handle':'sam','first_name':'Sam','last_name':'Rivera','company':'KCRW','roles':'Radio','city':'LA'}
photon = {'features':[{'geometry':{'coordinates':[174.76,-36.85]},'properties':{'name':'Whammy Bar','osm_key':'amenity','housenumber':'183','street':'Karangahape Road','postcode':'1010','city':'Auckland','country':'New Zealand'}}]}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'businesses':[fs, venue],'business_members':[{'business_id':fs['id'],'profile_id':'u1','role':'admin'}],'events':[],'connections':[],'contact_notes':[],'offline_contacts':[],'met_at':[]},
  'rpc':{'am_i_admin':True,'business_follower_count':0,'contact_emails':[],'find_member':[dict(sam, matched='email')]}}
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    ctx = b.new_context(viewport={'width':390,'height':900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('https://photon.komoot.io/**', lambda r: r.fulfill(status=200, content_type='application/json', body=json.dumps(photon)))
    pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto('http://localhost:8791/app/#/b/familiarstrangers/new-event'); pg.wait_for_timeout(900)
    pg.locator('.place input[type=search]').fill('whammy'); pg.wait_for_timeout(900)
    opts = pg.locator('.place-results .mention-opt').all_inner_texts()
    print('results:', len(opts))
    pg.locator('.place-results .mention-opt').last.click(); pg.wait_for_timeout(200)
    vals = pg.evaluate("[...document.querySelectorAll('form input')].map(i=>i.value).filter(Boolean).slice(0,8)")
    print('filled:', [v for v in vals if 'Karangahape' in v or v in ('Whammy Bar','Auckland')])
    pg.locator('main form input[required]').first.fill('Test night')
    pg.locator('form button.btn', has_text='Post the event').last.click() if pg.locator('form button.btn', has_text='Post the event').count() else pg.locator('main form button[type=submit], main form button.btn').last.click()
    pg.wait_for_timeout(900)
    ins = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'events' and w['op'] == 'insert']
    print('event saved with map point:', bool(ins and ins[0].get('lat') is not None))
    pg.goto('http://localhost:8791/app/#/contacts'); pg.wait_for_timeout(900)
    pg.locator('main form.search input').fill('sam@kcrw.com'); pg.locator('main form.search button').click(); pg.wait_for_timeout(500)
    print('found:', pg.locator('.found li').count())
    print('errors:', errs)
    b.close()
