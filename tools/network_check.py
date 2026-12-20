# Contacts › Web (was the Network page; #/network still lands there), introductions, business network and follower map, event RSVP chart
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
        pg.goto(BASE + '/app/#/network'); pg.wait_for_selector('svg.web .nd')
        n, ln, tl = pg.locator('svg.web .nd').count(), pg.locator('svg.web .ln').count(), pg.locator('.timeline .tl-item').count()
        # the web shows your contacts (Sam, Ana) around you; Lee only came up in an introduction, so he's in the trail, not a dot
        print(w, 'web nodes:', n, '| lines:', ln, '| intro trail:', tl, '| landed on:', pg.evaluate('location.hash'))
        if n != 3 or tl != 2 or pg.evaluate('location.hash') != '#/contacts/web': fails.append('network')
        pg.screenshot(path=f'/tmp/k/net_{w}.png', full_page=True)
        pg.locator('button', has_text='Introduce').first.click()
        sels = pg.locator('.newpanel select'); sels.nth(0).select_option(U(2)); sels.nth(1).select_option(U(3))
        pg.locator('.newpanel textarea').fill('Meet!'); pg.locator('.newpanel form button').click(); pg.wait_for_function("(window.__rpcs || []).some(r => r.fn === 'introduce')")
        calls = [c for c in pg.evaluate('window.__rpcs || []') if c.get('fn') == 'introduce'] if pg.evaluate('!!window.__rpcs') else None
        print(w, 'introduce rpc:', calls)
        pg.goto(BASE + '/app/#/m/sam'); pg.wait_for_selector('main :text("you introduced them to")')
        txt = pg.locator('main').inner_text()
        print(w, 'member page intro lines:', 'you introduced them to Ana Ko' in txt, 'they introduced you to Lee Park' in txt)
        if 'you introduced them to Ana Ko' not in txt: fails.append('member intro')
        pg.goto(BASE + '/app/#/contacts'); pg.wait_for_selector('main :text("introduced you to")')
        txt = pg.locator('main').inner_text()
        print(w, 'contacts intros for you:', 'Introductions for you' in txt, 'Sam Rivera introduced you to' in txt)
        if 'Sam Rivera introduced you to' not in txt: fails.append('contacts intros')
        # the business's Network is on its dashboard now (ticket 10), in the Team section
        pg.goto(BASE + '/app/#/b/familiarstrangers/manage'); pg.wait_for_selector('main .dash [data-section="team"] a[href="#/b/familiarstrangers/network"]')
        print(w, 'business Network button:', pg.locator('a[href="#/b/familiarstrangers/network"]').count())
        pg.goto(BASE + '/app/#/b/familiarstrangers/network'); pg.wait_for_selector('svg.web .nd')
        print(w, 'business web nodes:', pg.locator('svg.web .nd').count(), '| cities listed:', pg.locator('.citylist li').count())
        if pg.locator('svg.web .nd').count() != 4: fails.append('biz net')
        pg.screenshot(path=f'/tmp/k/bnet_{w}.png', full_page=True)
        # its way back is the dashboard; only a refusal says it's for admins, any other failure says so with Try again
        back = pg.locator('main a.backlink').evaluate_all('xs => xs.map(x => x.getAttribute("href"))')
        print(w, 'business network back link:', back)
        if back != ['#/b/familiarstrangers/manage']: fails.append('biz net back link')
        pg.evaluate("window.__rpcFailIf = n => n === 'business_network'")
        go = lambda hs: pg.evaluate('h => { location.hash = h; }', hs)
        go('#/b/familiarstrangers/manage'); pg.wait_for_selector('main .dash')
        go('#/b/familiarstrangers/network'); pg.wait_for_selector('main .bnetfailed', timeout=6000)
        txt = pg.locator('main').inner_text()
        print(w, 'business network failed:', txt.replace('\n', ' / ')[:160])
        if "This business’s network couldn’t be loaded." not in txt or 'admins' in txt or pg.locator('main .bnetfailed button', has_text='Try again').count() != 1: fails.append('biz net failed')
        if pg.locator('main a.backlink[href="#/b/familiarstrangers/manage"]').count() != 1: fails.append('biz net failed: back link')
        pg.evaluate('window.__rpcFailIf = null')
        pg.locator('main .bnetfailed button', has_text='Try again').click(); pg.wait_for_selector('svg.web .nd', timeout=6000)
        if pg.locator('svg.web .nd').count() != 4: fails.append('biz net try again')
        pg.evaluate("window.__rpcFailIf = n => n === 'business_follower_cities'")
        pg.locator('main a.backlink').click(); pg.wait_for_selector('main .dash')
        go('#/b/familiarstrangers/network'); pg.wait_for_selector('svg.web .nd'); pg.wait_for_timeout(300)
        txt = pg.locator('main').inner_text()
        if 'Where its followers are couldn’t be loaded.' not in txt or 'No followers with a city yet.' in txt: fails.append('biz net cities failed')
        pg.evaluate("window.__rpcFailIf = null; window.__MOCK.rpc.business_network = { __error: { code: '42501', message: 'not allowed' } }")
        pg.locator('main a.backlink').click(); pg.wait_for_selector('main .dash')
        go('#/b/familiarstrangers/network'); pg.wait_for_timeout(1200)
        txt = pg.locator('main').inner_text()
        print(w, 'business network refused:', txt.replace('\n', ' / ')[:160])
        if "Only this business's admins can see its network." not in txt or pg.locator('main .bnetfailed').count(): fails.append('biz net refused')
        pg.evaluate("window.__MOCK.rpc.business_network = %s" % json.dumps(bnet))
        pg.goto(BASE + '/app/#/event/e1'); pg.wait_for_selector('svg.rsvpchart')
        print(w, 'rsvp chart:', pg.locator('svg.rsvpchart').count(), '|', pg.locator('.insights').inner_text()[:120].replace('\n',' / ') if pg.locator('.insights').count() else '')
        if pg.locator('svg.rsvpchart').count() != 1: fails.append('chart')
        pg.screenshot(path=f'/tmp/k/ins_{w}.png', full_page=True)
        # a crowded web: 40 contacts with long names. No two names may overlap.
        crowd = [{'id':'00000000-0000-4000-8000-0000000c%04d' % i,'handle':'p%d' % i,'first_name':'Person%02d' % i,'last_name':'Longsurname-%d' % i,'city':'Auckland'} for i in range(40)]
        rows = [{'kind':'connected','id':c['id'],'handle':c['handle'],'name':c['first_name'] + ' ' + c['last_name'],'city':c['city'],'met':[],'lists':[]} for c in crowd]
        ctab = {'counts':{'all':40,'connected':40,'on_app':0,'not_on_app':0},'total':40,'rows':rows,'facets':{'cities':[],'lists':[]}}
        pg.evaluate('n => { window.__MOCK.rpc.my_contacts_table = n; }', ctab)
        pg.goto(BASE + '/app/#/contacts/web'); pg.wait_for_function('document.querySelectorAll("svg.web .nd").length > 40')
        over = pg.evaluate('''() => { const r = [...document.querySelectorAll('svg.web .nd')].map(g => { const b = g.querySelector('.lbl').getBBox(), m = g.transform.baseVal.consolidate().matrix; return {x: b.x + m.e, y: b.y + m.f, w: b.width, h: b.height}; });
          let n = 0; for (let i = 0; i < r.length; i++) for (let j = i + 1; j < r.length; j++) { const a = r[i], c = r[j];
            if (a.x < c.x + c.w - 1 && c.x < a.x + a.w - 1 && a.y < c.y + c.h - 1 && c.y < a.y + a.h - 1) n++; } return [r.length, n]; }''')
        print(w, 'crowded web: nodes, overlapping names:', over)
        if over[0] != 41 or over[1] != 0: fails.append('names overlap')
        pg.screenshot(path=f'/tmp/k/net_crowd_{w}.png')
        print(w, 'errors:', errs); fails += errs
        ctx.close()
print('FAIL' if fails else 'PASS', fails)
