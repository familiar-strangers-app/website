# Calendar, map and timeline views; contacts' dates; birthday on the profile
from chrome import CHROME
from playwright.sync_api import sync_playwright
import json, datetime
stub = open('tools/stub-supabase.js').read()
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
iso = lambda d: d.strftime('%Y-%m-%dT%H:%M:%SZ')
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','about':{},'locale':'en','interests':[]}
fs = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Familiar Strangers','handle':'familiarstrangers','parent_id':None,'links':[]}
e1 = {'id':'e1','host_id':'u1','business_id':fs['id'],'title':'Drinks','starts_at':iso(now + datetime.timedelta(days=2)),'timezone':'Pacific/Auckland','venue':'Bar','city':'Auckland','lat':-36.85,'lng':174.76,'translations':{}}
e0 = {'id':'e0','host_id':'u1','business_id':fs['id'],'title':'Last month','starts_at':iso(now - datetime.timedelta(days=30)),'timezone':'Pacific/Auckland','venue':'Bar','city':'Auckland','translations':{}}
soon = now + datetime.timedelta(days=5)
dates = [{'id':'00000000-0000-4000-8000-000000000002','handle':'sam','first_name':'Sam','last_name':'Rivera','birth_day':soon.day,'birth_month':soon.month,'connected_on':'2024-01-01','first_met_on':(now + datetime.timedelta(days=10)).strftime('2023-%m-%d'),'first_met_where':'Thursday club'}]
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],'businesses':[fs],'business_members':[{'business_id':fs['id'],'profile_id':'u1','role':'admin'}],'business_follows':[],
  'events':[e1, e0],'rsvps':[{'event_id':'e0','profile_id':'u1','status':'going'}],'event_organizers':[],'my_log_events':[],'connections':[],'contact_notes':[],'offline_contacts':[],'met_at':[]},
  'rpc':{'am_i_admin':True,'business_follower_count':0,'my_contact_dates':dates,'contact_emails':[]}}
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width':390,'height':900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('https://unpkg.com/**', lambda r: r.abort())
    pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto('http://localhost:8791/app/#/events'); pg.wait_for_timeout(900)
    print('timeline items:', pg.locator('.timeline .tl-item').count(), '| marked as went:', pg.locator('.timeline .tl-item.mine').count())
    pg.goto('http://localhost:8791/app/#/events/calendar'); pg.wait_for_timeout(900)
    print('calendar days:', pg.locator('.cal-cell:not(.empty)').count(), '| events on it:', pg.locator('.cal-ev').count())
    pg.screenshot(path='/tmp/k/v_cal.png', full_page=True)
    pg.goto('http://localhost:8791/app/#/events/map'); pg.wait_for_timeout(900)
    print('map view:', pg.locator('.bigmap').count())
    pg.goto('http://localhost:8791/app/#/contacts/dates'); pg.wait_for_timeout(900)
    print('coming up:', pg.locator('main ul.plain li').count())
    pg.screenshot(path='/tmp/k/v_dates.png', full_page=True)
    pg.goto('http://localhost:8791/app/#/b/familiarstrangers'); pg.wait_for_timeout(900)
    print('business timeline:', pg.locator('.timeline .tl-item').count())
    pg.goto('http://localhost:8791/app/#/profile/edit'); pg.wait_for_timeout(900)
    pg.locator('select[aria-label="Day"]').select_option('12'); pg.locator('select[aria-label="Month"]').select_option('3')
    pg.locator('form button[type=submit]').last.click(); pg.wait_for_timeout(900)
    up = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profile_private']
    print('birthday saved:', bool(up and up[-1].get('birth_day') == 12 and up[-1].get('birth_month') == 3))
    print('errors:', errs)
    b.close()
