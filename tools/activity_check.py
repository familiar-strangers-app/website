# The activity log: visits and actions go to log_activity in batches; member pages never name the member; strangers aren't logged.
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[],'pass_on':False,'deleting_at':None}
leo = {'id':'00000000-0000-4000-8000-0000000000c2','handle':'leo','first_name':'Leo','last_name':'Park'}
ev = {'id':'00000000-0000-4000-8000-0000000000e1','title':'Listening night','starts_at':'2027-01-10T07:00:00Z','timezone':'Pacific/Auckland','host_id':'u9','visibility':'members','links':[],'partners':[]}
mock = {'session':{'user':{'id':'u1','email':'tim@example.com'}},'tables':{'profiles':[me, leo],'profile_private':[],'work_emails':[],'businesses':[],'business_members':[],
        'connections':[{'id':'k1','requester':'u1','addressee':leo['id'],'status':'accepted'}],'events':[ev],'rsvps':[]},
        'rpc':{'am_i_admin':False,'my_signup':None,'contact_emails':[],'events_together':[],'member_work':[],'can_i_manage_event':False}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    def ctx_for(m):
        c = b.new_context(viewport={'width':390,'height':900})
        c.add_init_script('window.__MOCK=' + json.dumps(m))
        c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(c,u){window.__qr=u}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        return c, pg
    logged = lambda pg: [i for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'log_activity' for i in r['args']['p_items']]
    c, pg = ctx_for(mock)
    pg.goto('http://localhost:8791/app/#/profile'); pg.wait_for_timeout(900)
    pg.goto('http://localhost:8791/app/#/m/leo'); pg.wait_for_timeout(900)
    pg.goto('http://localhost:8791/app/#/card'); pg.wait_for_timeout(900)
    pg.goto('http://localhost:8791/app/#/event/' + ev['id']); pg.wait_for_timeout(900)
    check('nothing sent straight away (batched)', not logged(pg))
    pg.evaluate("Object.defineProperty(document, 'visibilityState', {value: 'hidden', configurable: true}); document.dispatchEvent(new Event('visibilitychange'))")
    pg.wait_for_timeout(500)
    items = logged(pg); kinds = [i['kind'] for i in items]
    calls = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'log_activity']
    check('sent when the app is put away', len(calls) == 1 and calls[0]['p_visit'] and calls[0]['p_device'] == 'phone', calls[:1])
    check('visit opens once, then the pages', kinds[0] == 'open' and kinds.count('open') == 1 and kinds.count('view') >= 4, kinds)
    check('showing the card is logged with which card', any(i['kind'] == 'share_show' and i['target'] == 'personal' for i in items), items)
    check('event page names the event', any(i['kind'] == 'view' and i['target'] == ev['id'] for i in items))
    check('member page never names the member', not any(leo['id'] in json.dumps(i) or 'leo' == i.get('target') for i in items), items)
    vid = calls[0]['p_visit']
    pg.goto('http://localhost:8791/app/#/contacts'); pg.wait_for_timeout(600)
    pg.evaluate("document.dispatchEvent(new Event('visibilitychange'))"); pg.wait_for_timeout(400)
    calls = [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'log_activity']
    check('same visit while the app stays open', len(calls) == 2 and calls[1]['p_visit'] == vid and calls[1]['p_items'][0]['kind'] == 'view', calls[-1:])
    c.close()
    # signed out: nothing is logged
    c, pg = ctx_for(dict(mock, session=None))
    pg.goto('http://localhost:8791/app/'); pg.wait_for_timeout(900)
    pg.evaluate("Object.defineProperty(document, 'visibilityState', {value: 'hidden', configurable: true}); document.dispatchEvent(new Event('visibilitychange'))"); pg.wait_for_timeout(300)
    check('signed-out visitors are not logged', not logged(pg))
    c.close()
    b.close()
print('errors:', errs)
