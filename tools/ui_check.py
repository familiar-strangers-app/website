from playwright.sync_api import sync_playwright
import json,sys
stub_sb=open('tools/stub-supabase.js').read()
me={'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','roles':'Connector','about':{},'locale':'en','auto_accept':False,'interests':[]}
sam={'id':'00000000-0000-4000-8000-000000000002','handle':'sam','first_name':'Sam','last_name':'Rivera','city':'LA','roles':'Radio','company':'KCRW'}
biz={'id':'00000000-0000-4000-8000-0000000000b1','name':'DISCO','handle':'disco','city':None,'parent_id':None,'links':[],'description':'Music catalogue platform.'}
series={'id':'s1','business_id':biz['id'],'host_id':'u1','title':'Thursday club','timezone':'Pacific/Auckland','start_time':'22:00:00','duration_minutes':240,'every_weeks':1,'starts_on':'2026-12-10','ends_on':None,'links':[],'visibility':'members'}
ev={'id':'00000000-0000-4000-8000-0000000000e1','host_id':'u1','business_id':biz['id'],'title':'Thursday club','description':'Weekly.','starts_at':'2026-12-10T09:00:00Z','ends_at':'2026-12-10T13:00:00Z','timezone':'Pacific/Auckland','venue':'The Bar','address':'1 Queen St','city':'Auckland','links':[],'translations':{},'visibility':'members','series_id':'s1','cancelled':False}
conv={'id':'c1','owner':'u1','happened_on':'2026-11-20','event_id':None,'log_event_id':None,'body':'Talked about **modular synths** with @[DISCO](b:'+biz['id']+') and - his label\n- tour plans','created_at':'2026-11-20'}
mock={'session':{'user':{'id':'u1'}},'tables':{'profiles':[me,sam],'profile_private':[],'businesses':[biz],'business_members':[{'business_id':biz['id'],'profile_id':'u1','role':'admin'}],'business_follows':[{'business_id':biz['id'],'profile_id':'u1','event_invites':True,'news':False,'jobs':True,'creative':False}],
 'events':[ev],'event_series':[series],'series_regulars':[],'rsvps':[{'event_id':ev['id'],'profile_id':'u1','status':'going','visibility':'public'}],'event_organizers':[],
 'connections':[{'id':'c1','requester':'u1','addressee':sam['id'],'status':'accepted'}],'contact_notes':[],'offline_contacts':[],'my_log_events':[],'met_at':[],
 'person_follows':[{'follower':'u1','followed':sam['id']}],'conversations':[conv],'conversation_links':[{'conversation_id':'c1','kind':'member','target':sam['id']}]},
 'rpc':{'am_i_admin':True,'can_i_manage_event':True,'business_follower_count':3,'events_together':[],'contact_emails':[{'id':sam['id'],'email':'sam@example.com'}],'series_regular_count':4,
   'search_all':{'people':[{'kind':'member','id':sam['id'],'handle':'sam','title':'Sam Rivera','sub':'KCRW · Radio','met':'Thursday club','last_talk':'2026-11-20','connected':True}],'conversations':[{'id':'c1','body':conv['body'],'happened_on':'2026-11-20','links':[{'kind':'member','id':sam['id']}]}],'events':[{'kind':'event','id':ev['id'],'title':'Thursday club','sub':'DISCO · The Bar','at':ev['starts_at']}],'businesses':[{'id':biz['id'],'name':'DISCO','handle':'disco','city':None}]},
   'my_following':{'businesses':[{'id':biz['id'],'name':'DISCO','handle':'disco','city':'Auckland','event_invites':True,'news':False,'jobs':True,'creative':False,'last_at':'2026-11-20T00:00:00Z','last_what':'event','last_label':'Thursday club','last_ref':ev['id']}],
     'people':[{'id':sam['id'],'handle':'sam','first_name':'Sam','last_name':'Rivera','company':'KCRW','roles':'Radio','city':'LA','follows_you':True,'last_at':'2026-11-20','last_what':'conversation'}]}}}
W=int(sys.argv[1]) if len(sys.argv)>1 else 390
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome')
    ctx=b.new_context(viewport={'width':W,'height':900})
    ctx.add_init_script('window.__MOCK='+json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub_sb))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg=ctx.new_page(); errs=[]; pg.on('pageerror',lambda e: errs.append(str(e)))
    pg.on('dialog', lambda d: d.accept())
    for hsh in ['#/profile/edit','#/profile','#/card','#/b/disco/card','#/event/'+ev['id']+'/card','#/m/sam','#/following','#/search/modular','#/event/'+ev['id'],'#/series/s1','#/b/disco','#/b/disco/new-event','#/contacts','#/events']:
        pg.goto('http://localhost:8791/app/'+hsh); pg.wait_for_timeout(900)
        h1=pg.locator('main h1').first.inner_text() if pg.locator('main h1').count() else '-'
        on=pg.locator('.nav-item.on').inner_text() if pg.locator('.nav-item.on').count() else ''
        print(hsh,'|',h1,'|',on.strip())
        pg.screenshot(path=f'/tmp/k/w{W}_'+hsh.replace('#/','').replace('/','_')[:30]+'.png', full_page=True)
    # the menu: close button only in the phone drawer; search box leaves room for its icon
    if W >= 900:
        if pg.locator('.side-close').is_visible(): errs.append('menu close button shows on desktop')
        if pg.evaluate("parseFloat(getComputedStyle(document.querySelector('.side-search input')).paddingLeft)") < 28: errs.append('menu search icon sits on the text')
    # write a conversation with a mention on Sam's page
    pg.goto('http://localhost:8791/app/#/m/sam'); pg.wait_for_timeout(800)
    pg.get_by_text('Add a note').click(); pg.wait_for_timeout(300)
    ed=pg.locator('.editor'); ed.click()
    pg.keyboard.type('Chatted with @DIS'); pg.wait_for_timeout(500)
    print('popup:', pg.locator('.mentions').is_visible(), pg.locator('.mention-opt').all_inner_texts())
    pg.locator('.mention-opt').first.click(); pg.wait_for_timeout(100)
    pg.keyboard.type('about sync. ')
    pg.locator('.tool[title="Bold"]').click(); pg.keyboard.type('big idea'); pg.locator('.tool[title="Bold"]').click()
    pg.screenshot(path=f'/tmp/k/w{W}_editor.png', full_page=True)
    pg.locator('.convform button.btn', has_text='Save').click(); pg.wait_for_timeout(600)
    print(json.dumps([w for w in pg.evaluate('window.__writes') if w['table'].startswith('conv')], indent=0)[:900])
    if W<900:
        pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
        pg.screenshot(path='/tmp/k/w390_drawer.png')
    print('errors:', errs)
    b.close()
