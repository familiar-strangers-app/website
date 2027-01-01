# Calendar, map and timeline views; birthday on the profile
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, datetime, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
iso = lambda d: d.strftime('%Y-%m-%dT%H:%M:%SZ')
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','about':{},'locale':'en','interests':[]}
fs = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Familiar Strangers','handle':'familiarstrangers','parent_id':None,'links':[]}
e1 = {'id':'e1','host_id':'u1','business_id':fs['id'],'title':'Drinks','starts_at':iso(now + datetime.timedelta(days=2)),'timezone':'Pacific/Auckland','venue':'Bar','city':'Auckland','lat':-36.85,'lng':174.76,'translations':{}}
e0 = {'id':'e0','host_id':'u1','business_id':fs['id'],'title':'Last month','starts_at':iso(now - datetime.timedelta(days=30)),'timezone':'Pacific/Auckland','venue':'Bar','city':'Auckland','translations':{}}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],'businesses':[fs],'business_members':[{'business_id':fs['id'],'profile_id':'u1','role':'admin'}],'business_follows':[],
  'events':[e1, e0],'rsvps':[{'event_id':'e0','profile_id':'u1','status':'going'}],'event_organizers':[],'my_log_events':[],'connections':[],'contact_notes':[],'offline_contacts':[],'met_at':[]},
  'rpc':{'am_i_admin':True,'business_follower_count':0,'contact_emails':[]}}
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width':size,'height':900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('https://basemaps.cartocdn.com/**', lambda r: r.abort())
    pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/#/events'); pg.wait_for_timeout(900)
    print('timeline items:', pg.locator('.timeline .tl-item').count(), '| marked as went:', pg.locator('.timeline .tl-item.mine').count())
    pg.goto(BASE + '/app/#/events/calendar'); pg.wait_for_timeout(900)
    print('calendar days:', pg.locator('.cal-cell:not(.empty)').count(), '| events on it:', pg.locator('.cal-ev').count())
    pg.screenshot(path='/tmp/k/v_cal.png', full_page=True)
    pg.goto(BASE + '/app/#/events/map'); pg.wait_for_timeout(900)
    print('map view:', pg.locator('.bigmap').count())
    def check(name, ok, detail=''):
        print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
        if not ok: errs.append(name)
    pg.goto(BASE + '/app/#/b/familiarstrangers'); pg.wait_for_timeout(900)
    print('business timeline:', pg.locator('.timeline .tl-item').count())
    pg.goto(BASE + '/app/#/profile/birthday'); pg.wait_for_timeout(900)
    pg.locator('input[name=birth_day]').fill('12'); pg.locator('select[name=birth_month]').select_option('3'); pg.locator('input[name=birth_year]').fill('1988')
    pg.locator('form button[type=submit]').last.click(); pg.wait_for_timeout(900)
    up = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'birthday_save'] + [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profile_private']
    check('saving a birthday sends the date and says nothing about the switch', up == [{'p_day': 12, 'p_month': 3, 'p_year': 1988}], up)
    print('errors:', errs)
    b.close()
