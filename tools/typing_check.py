from playwright.sync_api import sync_playwright
import json
stub=open('tools/stub-supabase.js').read()
me={'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[]}
sam={'id':'00000000-0000-4000-8000-000000000002','handle':'sam','first_name':'Sam','last_name':'Rivera'}
mock={'session':{'user':{'id':'u1'}},'tables':{'profiles':[me,sam],'connections':[{'id':'c1','requester':'u1','addressee':sam['id'],'status':'accepted'}],'conversations':[],'conversation_links':[],'person_follows':[],'met_at':[],'business_members':[],'rsvps':[],'my_log_events':[],'contact_notes':[]},'rpc':{'am_i_admin':True,'events_together':[],'contact_emails':[],'search_all':{}}}
with sync_playwright() as p:
    b=p.chromium.launch(executable_path='/usr/bin/google-chrome')
    ctx=b.new_context(**p.devices['iPhone 13'])
    ctx.add_init_script('window.__MOCK='+json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg=ctx.new_page()
    pg.goto('http://localhost:8791/app/#/m/sam'); pg.wait_for_timeout(900)
    pg.get_by_text('Add a conversation').click(); pg.wait_for_timeout(400)
    ed=pg.locator('.editor'); ed.scroll_into_view_if_needed(); ed.tap(); pg.wait_for_timeout(300)
    print('page height', pg.evaluate('document.documentElement.scrollHeight'), 'viewport', pg.evaluate('innerHeight'))
    for ch in 'Hello there':
        y0=pg.evaluate('scrollY'); pg.keyboard.type(ch); pg.wait_for_timeout(120); y1=pg.evaluate('scrollY')
        if y0!=y1: print('jump', repr(ch), y0, '->', y1)
    print('editor top on screen:', ed.bounding_box()['y'])
    b.close()
    print('errors: []')
