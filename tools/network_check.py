# Contacts › Web and the business network page are hidden for now (dec-design 01): their addresses, and the old #/network,
# land on Contacts › People and the business page. Introductions (from a member page, that person fixed), event RSVP chart.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, datetime
stub = open('tools/stub-supabase.js').read()
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
iso = lambda d: d.strftime('%Y-%m-%dT%H:%M:%SZ')
U = lambda n: '00000000-0000-4000-8000-00000000000' + str(n)
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','about':{},'locale':'en','interests':[]}
sam = {'id':U(2),'handle':'sam','first_name':'Sam','last_name':'Rivera','city':'Wellington'}
ana = {'id':U(3),'handle':'ana','first_name':'Ana','last_name':'Ko','city':'Auckland'}
lee = {'id':U(4),'handle':'lee','first_name':'Lee','last_name':'Park','city':'Sydney'}
fs = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Familiar Strangers','handle':'familiarstrangers','parent_id':None,'links':[]}
e1 = {'id':'e1','host_id':'u1','business_id':fs['id'],'title':'Drinks','starts_at':iso(now + datetime.timedelta(days=2)),'timezone':'Pacific/Auckland','venue':'Bar','city':'Auckland','translations':{}}
conns = [{'requester':'u1','addressee':U(2),'status':'accepted'},{'requester':U(3),'addressee':'u1','status':'accepted'}]
intros = [{'id':'i1','introducer':'u1','person_a':U(2),'person_b':U(3),'note':'Both run nights','created_at':iso(now)},
          {'id':'i2','introducer':U(2),'person_a':'u1','person_b':U(4),'note':None,'created_at':iso(now)}]
net = {'me':'u1','people':[me,sam,ana,lee],'contacts':[U(2),U(3)],'events':[{'id':'e1','title':'Drinks','on':now.strftime('%Y-%m-%d'),'log':False}],
       'met':[{'person':U(2),'event':'e1'}],'intros':[{'id':'i1','by':'u1','a':U(2),'b':U(3),'on':now.strftime('%Y-%m-%d'),'note':'Both run nights'},{'id':'i2','by':U(2),'a':'u1','b':U(4),'on':now.strftime('%Y-%m-%d'),'note':None}]}
bnet = {'people':[dict(me,team=True),dict(sam,team=False)],'events':[{'id':'e1','title':'Drinks','on':'2026-12-05'}],'came':[{'event':'e1','person':U(2)}],'faced':[],'intros':[]}
ins = {'rsvps':[{'at':iso(now - datetime.timedelta(days=3)),'status':'going'},{'at':iso(now - datetime.timedelta(days=2)),'status':'maybe'},{'at':iso(now - datetime.timedelta(days=1)),'status':'going'}],'checked_in':0,'cities':[{'city':'Auckland','n':2}]}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me,sam,ana,lee],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],'businesses':[fs],'business_members':[{'business_id':fs['id'],'profile_id':'u1','role':'admin'}],'business_follows':[],
  'events':[e1],'rsvps':[],'event_organizers':[],'my_log_events':[],'connections':conns,'contact_notes':[],'offline_contacts':[],'met_at':[],'introductions':intros,'person_follows':[]},
  'rpc':{'am_i_admin':True,'business_follower_count':0,'contact_emails':[],'my_network':net,'business_network':bnet,'business_follower_cities':[{'city':'Auckland','n':5},{'city':'Tokyo','n':1}],
         'event_insights':ins,'can_i_manage_event':True,'introduce':'i3','events_together':[],'member_work':[]}}
fails = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    for w in (390, 1280):
        ctx = b.new_context(viewport={'width':w,'height':900})
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        for u in ('https://fonts.googleapis.com/**','https://basemaps.cartocdn.com/**','https://photon.komoot.io/**'): ctx.route(u, lambda r: r.abort())
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
        hs = lambda: pg.evaluate('location.hash')
        # dec-design 01: the Web view is hidden for now (Tim, 21 Dec). Its addresses, and the old #/network, open Contacts › People.
        for at in ('#/network', '#/contacts/web', '#/contacts/web/event'):
            pg.goto(BASE + '/app/' + at); pg.wait_for_function("() => location.hash === '#/contacts'"); pg.wait_for_selector('main nav.seg.views'); pg.wait_for_timeout(300)
            views = pg.locator('main nav.seg.views a').evaluate_all('xs => xs.map(x => x.getAttribute("href"))')
            print(w, at, 'lands on:', hs(), '| web drawn:', pg.locator('svg.web').count(), '| views:', views)
            if hs() != '#/contacts' or pg.locator('svg.web').count() or any('/web' in (v or '') for v in views): fails.append('web hidden: ' + at)
        pg.screenshot(path=f'/tmp/k/net_{w}.png', full_page=True)
        # an introduction starts from a member page, and that person is fixed
        pg.goto(BASE + '/app/#/m/sam'); pg.wait_for_selector('main :text("you introduced them to")')
        pg.locator('main button', has_text='Introduce').first.click()
        ip = pg.locator('.newpanel', has=pg.locator('select'))
        fixed = ip.locator('.fixedperson')
        print(w, 'introduce: selects:', ip.locator('select').count(), '| fixed person:', fixed.inner_text() if fixed.count() else None)
        if ip.locator('select').count() != 1 or fixed.count() != 1 or 'Sam Rivera' not in fixed.inner_text(): fails.append('intro: first person fixed')
        ip.locator('select').select_option(U(3))
        ip.locator('textarea').fill('Meet!'); ip.locator('form button').click(); pg.wait_for_function("(window.__rpcs || []).some(r => r.fn === 'introduce')")
        calls = [c.get('args') for c in pg.evaluate('window.__rpcs || []') if c.get('fn') == 'introduce']
        print(w, 'introduce rpc:', calls)
        if calls != [{'p_a': U(2), 'p_b': U(3), 'p_note': 'Meet!'}]: fails.append('intro: sent for the fixed person')
        pg.goto(BASE + '/app/#/m/sam'); pg.wait_for_selector('main :text("you introduced them to")')
        txt = pg.locator('main').inner_text()
        print(w, 'member page intro lines:', 'you introduced them to Ana Ko' in txt, 'they introduced you to Lee Park' in txt)
        if 'you introduced them to Ana Ko' not in txt: fails.append('member intro')
        pg.goto(BASE + '/app/#/contacts'); pg.wait_for_selector('main :text("introduced you to")')
        txt = pg.locator('main').inner_text()
        print(w, 'contacts intros for you:', 'Introductions for you' in txt, 'Sam Rivera introduced you to' in txt)
        if 'Sam Rivera introduced you to' not in txt: fails.append('contacts intros')
        # dec-design 01: the business network page is hidden. No link on the dashboard's Team tile or the Team page, and its
        # address opens the business page.
        pg.goto(BASE + '/app/#/b/familiarstrangers/manage'); pg.wait_for_selector('main .dash [data-section="team"]')
        print(w, 'business Network button on the dashboard:', pg.locator('a[href="#/b/familiarstrangers/network"]').count())
        if pg.locator('a[href="#/b/familiarstrangers/network"]').count(): fails.append('biz net: dashboard link')
        pg.goto(BASE + '/app/#/b/familiarstrangers/team'); pg.wait_for_selector('main .headrow'); pg.wait_for_timeout(300)
        print(w, 'business Network link on the Team page:', pg.locator('a[href="#/b/familiarstrangers/network"]').count())
        if pg.locator('a[href="#/b/familiarstrangers/network"]').count(): fails.append('biz net: team page link')
        pg.goto(BASE + '/app/#/b/familiarstrangers/network'); pg.wait_for_function("() => location.hash === '#/b/familiarstrangers'"); pg.wait_for_selector('main h1'); pg.wait_for_timeout(300)
        print(w, 'business network address lands on:', hs(), '| web drawn:', pg.locator('svg.web').count(), '| asked for business_network:', [c for c in pg.evaluate('window.__rpcs || []') if c.get('fn') == 'business_network'] != [])
        if hs() != '#/b/familiarstrangers' or pg.locator('svg.web').count() or 'Familiar Strangers' not in pg.locator('main h1').first.inner_text(): fails.append('biz net: lands on the business page')
        if [c for c in pg.evaluate('window.__rpcs || []') if c.get('fn') in ('business_network', 'business_follower_cities')]: fails.append('biz net: never asked for')
        pg.goto(BASE + '/app/#/event/e1'); pg.wait_for_selector('svg.rsvpchart')
        print(w, 'rsvp chart:', pg.locator('svg.rsvpchart').count(), '|', pg.locator('.insights').inner_text()[:120].replace('\n',' / ') if pg.locator('.insights').count() else '')
        if pg.locator('svg.rsvpchart').count() != 1: fails.append('chart')
        pg.screenshot(path=f'/tmp/k/ins_{w}.png', full_page=True)
        # the crowded web (40 contacts, no names overlapping) was drawn in the Web view, hidden for now (dec-design 01):
        # its address, with a crowd of contacts, opens Contacts › People.
        crowd = [{'id':'00000000-0000-4000-8000-0000000c%04d' % i,'handle':'p%d' % i,'first_name':'Person%02d' % i,'last_name':'Longsurname-%d' % i,'city':'Auckland'} for i in range(40)]
        rows = [{'kind':'connected','id':c['id'],'handle':c['handle'],'name':c['first_name'] + ' ' + c['last_name'],'city':c['city'],'met':[],'lists':[]} for c in crowd]
        ctab = {'counts':{'all':40,'connected':40,'on_app':0,'not_on_app':0},'total':40,'rows':rows,'facets':{'cities':[],'lists':[]}}
        pg.evaluate('n => { window.__MOCK.rpc.my_contacts_table = n; }', ctab)
        pg.goto(BASE + '/app/#/contacts/web/city'); pg.wait_for_function("() => location.hash === '#/contacts'"); pg.wait_for_timeout(600)
        print(w, 'crowded web address lands on:', hs(), '| web drawn:', pg.locator('svg.web').count())
        if hs() != '#/contacts' or pg.locator('svg.web').count(): fails.append('web hidden: crowded')
        print(w, 'errors:', errs); fails += errs
        ctx.close()
print('FAIL' if fails else 'PASS', fails)
