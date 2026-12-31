# Calendar, map and timeline views; contacts' dates, with nobody's birthday shown and with one; birthday on the profile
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
soon = now + datetime.timedelta(days=5)
dates = [{'id':'00000000-0000-4000-8000-000000000002','handle':'sam','first_name':'Sam','last_name':'Rivera','birth_day':soon.day,'birth_month':soon.month,'connected_on':'2024-01-01','first_met_on':(now + datetime.timedelta(days=10)).strftime('2023-%m-%d'),'first_met_where':'Thursday club'}]
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],'businesses':[fs],'business_members':[{'business_id':fs['id'],'profile_id':'u1','role':'admin'}],'business_follows':[],
  'events':[e1, e0],'rsvps':[{'event_id':'e0','profile_id':'u1','status':'going'}],'event_organizers':[],'my_log_events':[],'connections':[],'contact_notes':[],'offline_contacts':[],'met_at':[]},
  'rpc':{'am_i_admin':True,'business_follower_count':0,'my_contact_dates':dates,'contact_emails':[]}}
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
    pg.goto(BASE + '/app/#/contacts/dates'); pg.wait_for_timeout(900)
    print('coming up:', pg.locator('main ul.plain li').count())
    pg.screenshot(path='/tmp/k/v_dates.png', full_page=True)
    # contacts' dates by whose birthday is shown (new-look 104): my_contact_dates gives a line for every connection, its day
    # and month empty unless that person shows it. __MOCK is read as the page starts, so each case is a page of its own
    def dates_page(rows):
        c2 = b.new_context(viewport={'width':size,'height':900})
        c2.add_init_script('window.__MOCK=' + json.dumps(dict(mock, rpc=dict(mock['rpc'], my_contact_dates=rows))))
        c2.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c2.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c2.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        p2 = c2.new_page(); p2.on('pageerror', lambda e: errs.append(str(e)))
        p2.goto(BASE + '/app/#/contacts/dates/' + soon.strftime('%Y-%m')); p2.wait_for_timeout(900)
        got = {'coming': p2.locator('main ul.plain li').all_inner_texts(), 'cal': p2.locator('.cal-ev.bday').all_inner_texts(),
               'heading': p2.locator('main h2').count(), 'wide': p2.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')}
        c2.close(); return got
    def check(name, ok, detail=''):
        print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
        if not ok: errs.append(name)
    kim = dict(dates[0], id='00000000-0000-4000-8000-000000000003', handle='kim', first_name='Kim', last_name='Sato', birth_day=None, birth_month=None, first_met_on=None, first_met_where=None)
    none = dates_page([dict(dates[0], birth_day=None, birth_month=None), kim])
    check('dates, nobody shows a birthday: it opens, with the day you met and no birthday', none['heading'] >= 1 and not none['wide'] and none['cal'] == []
          and any('Sam' in x and 'Thursday club' in x for x in none['coming']) and not any('Birthday' in x for x in none['coming']), none)
    bare = dates_page([kim])
    check('dates, nothing coming up at all: it still opens', bare['heading'] >= 1 and bare['cal'] == [] and not any('Birthday' in x for x in bare['coming']), bare)
    one = dates_page([dates[0], kim])
    check('dates, one person shows theirs: their birthday and nobody else\'s', one['cal'] == ['Sam'] and [('Sam' in x) for x in one['coming'] if 'Birthday' in x] == [True], one)
    pg.goto(BASE + '/app/#/b/familiarstrangers'); pg.wait_for_timeout(900)
    print('business timeline:', pg.locator('.timeline .tl-item').count())
    pg.goto(BASE + '/app/#/profile/birthday'); pg.wait_for_timeout(900)
    pg.locator('input[name=birth_day]').fill('12'); pg.locator('select[name=birth_month]').select_option('3'); pg.locator('input[name=birth_year]').fill('1988')
    pg.locator('form button[type=submit]').last.click(); pg.wait_for_timeout(900)
    up = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'birthday_save'] + [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profile_private']
    check('saving a birthday sends the date and says nothing about the switch', up == [{'p_day': 12, 'p_month': 3, 'p_year': 1988}], up)
    print('errors:', errs)
    b.close()
