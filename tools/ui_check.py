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
    # a business page is a static profile: no event list, a link out to its events, and how you're linked
    pg.goto('http://localhost:8791/app/#/b/disco'); pg.wait_for_timeout(900)
    bt = pg.locator('main').inner_text()
    if 'Thursday club' in bt: errs.append('business page still lists events')
    if 'You follow them' not in bt or "You're an admin here" not in bt: errs.append('how you are linked missing: ' + bt[-200:])
    if pg.locator('main a[href="#/b/disco/new-event"]').count(): errs.append('business page still has its own Post an event')
    if pg.locator('main a[href="#/events/by/disco"]').count() != 1: errs.append('no link to the business events')
    pg.goto('http://localhost:8791/app/#/events/by/disco'); pg.wait_for_timeout(900)
    et = pg.locator('main').inner_text()
    if 'Events from DISCO' not in et or ('Thursday club' not in et and 'past event' not in et): errs.append('events from a business: ' + et[:160])
    # adding a non-member with a note: the note becomes their first dated note, pinned as the main one
    pg.goto('http://localhost:8791/app/#/person/new'); pg.wait_for_timeout(800)
    pg.locator('label.f', has_text='Name').locator('input').fill('Ria Moana')
    pg.locator('main textarea').fill('Runs the Loop sessions')
    pg.locator('main form button.btn:not(.small)', has_text='Save').click(); pg.wait_for_timeout(900)
    w = pg.evaluate('window.__writes || []')
    oc = [x['r'] for x in w if x['table'] == 'offline_contacts' and x['op'] == 'insert']
    cv = [x['r'] for x in w if x['table'] == 'conversations' and x['op'] == 'insert']
    lk = [x['r'] for x in w if x['table'] == 'conversation_links' and x['op'] == 'insert']
    pn = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'note_pin']
    if not oc or 'notes' in oc[0]: errs.append('new contact still saves the old notes box: %r' % oc)
    if not (cv and cv[-1]['body'] == 'Runs the Loop sessions' and lk and lk[-1]['kind'] == 'offline' and pn and pn[-1]['p_on'] is True):
        errs.append('first note not saved as a pinned note: %r %r %r' % (cv, lk, pn))
    if pg.locator('main .conv.pinnednote').count() != 1: errs.append('new contact page has no pinned note')
    if pg.locator('label.f', has_text='Note').count(): errs.append('edit page still has the old notes box')
    pg.goto('http://localhost:8791/app/#/m/sam'); pg.wait_for_timeout(800)
    # the old single notes box is gone; every note is dated, and one can be pinned as the main note
    if pg.locator('main textarea[aria-label="Note"]').count(): errs.append('old notes box still on the contact page')
    older = pg.locator('.conv', has_text='modular synths')
    older.locator('.moremenu > summary').click(); pg.wait_for_timeout(150)
    older.locator('[role=menuitem]', has_text='Pin as the main note').click(); pg.wait_for_timeout(700)
    pins = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'note_pin' and r['args']['p_kind'] == 'member']
    if pins != [{'p_conversation':'c1','p_kind':'member','p_target':sam['id'],'p_on':True}]: errs.append('pin call: %r' % pins)
    top = pg.locator('.conv').first
    if 'pinnednote' not in (top.get_attribute('class') or '') or 'main note' not in top.inner_text().lower() or 'modular synths' not in top.inner_text():
        errs.append('pinned note not on top: ' + top.inner_text()[:80])
    if pg.locator('.conv.pinnednote').count() != 1: errs.append('more than one pinned note')
    if W<900:
        pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
        pg.screenshot(path='/tmp/k/w390_drawer.png')
    print('errors:', errs)
    b.close()
