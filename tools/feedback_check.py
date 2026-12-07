# Feedback: members send it from Settings and see "Your feedback"; a one-time notice once Tim reads it; Tim's inbox.
from chrome import CHROME
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[],'pass_on':False,'deleting_at':None}
mine = [{'id':'f1','body':'A dark version for late nights','created_at':'2026-12-04T01:00:00Z','read_at':None},
        {'id':'f2','body':'Export my contacts please','created_at':'2026-12-03T01:00:00Z','read_at':'2026-12-04T00:00:00Z','about':'Export contacts','others':8,'replied_at':None},
        {'id':'f3','body':'Calendar sync please','created_at':'2026-11-20T01:00:00Z','read_at':'2026-11-21T00:00:00Z','about':None,'others':0,'replied_at':'2026-11-21T00:00:00Z'}]
inbox = {'unread': 1, 'tags': [{'id':'t1','name':'Export contacts','kind':'feature','members':9},{'id':'t2','name':'Dark mode','kind':'feature','members':2},{'id':'t3','name':'Bug','kind':'subject','members':5}],
         'items': [{'id':'f9','body':'Would love to export my contacts\nfor our mailing list.','page':'contacts','locale':'en','source':'app','status':'open','read_at':None,'replied_at':None,'created_at':'2026-12-03T01:00:00Z',
                    'email':'leo@example.com','member':{'id':'u2','handle':'leo','first_name':'Leo','last_name':'Park','roles':'Music director','company':'Radio Sur'},'tags':[{'id':'t1','name':'Export contacts','kind':'feature'}]}]}
def mock(rpc=None, admin=False):
    m = {'session':{'user':{'id':'u1','email':'tim@example.com'}},'tables':{'profiles':[me],'profile_private':[],'work_emails':[],'businesses':[],'business_members':[]},
         'rpc':{'am_i_admin':admin,'my_signup':None,'my_feedback':mine,'feedback_notices':[],'admin_feedback':inbox,'admin_signups':[]}}
    m['rpc'].update(rpc or {}); return m
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, lang='en'):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m))
        c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    # send from the feedback page (menu → Send Tim feedback)
    c, pg = ctx_for(mock())
    pg.goto('http://localhost:8791/app/#/feedback'); pg.wait_for_timeout(1100)
    pg.locator('.fbform textarea').fill('  Group chat would be nice  ')
    pg.locator('.fbform button[type=submit]').click(); pg.wait_for_timeout(500)
    sent = rpcs(pg, 'send_feedback')
    check('feedback sent with the page and language', sent == [{'p_body':'Group chat would be nice','p_page':'menu','p_locale':'en'}], sent)
    txt = pg.locator('.fbform').inner_text()
    check('says sent, thanks, and promises nothing', 'Sent, thanks.' in txt and 'reply' not in txt.lower(), txt)
    check('box clears after sending', pg.locator('.fbform textarea').input_value() == '')
    # your feedback
    pg.goto('http://localhost:8791/app/#/settings/feedback'); pg.wait_for_timeout(900)
    txt = pg.locator('main').inner_text()
    items = pg.locator('.fbitem').all_inner_texts()
    check('unread feedback shows nothing about being read', 'Read by Tim' not in items[0], items[0])
    check('read feedback shows read, others and the feature', 'Read by Tim' in items[1] and '8 other members asked' in items[1] and 'Export contacts' in items[1], items[1])
    check('replied by email shows once read', 'replied by email' in items[2], items[2])
    pg.screenshot(path=f'/tmp/k/yourfeedback_{size}.png', full_page=True)
    c.close()
    # notice once read
    c, pg = ctx_for(mock(rpc={'feedback_notices':[{'id':'f2','about':'Export contacts'}]}))
    pg.goto('http://localhost:8791/app/#/contacts'); pg.wait_for_timeout(1100)
    check('notice shows on the next visit', 'Tim read your feedback about Export contacts' in pg.locator('main').inner_text())
    check('menu shows a dot', pg.locator('.navdot').count() >= 1)
    pg.locator('.fbnotice button').click(); pg.wait_for_timeout(300)
    check('dismissing marks it seen, once', len(rpcs(pg, 'feedback_notices_seen')) == 1 and pg.locator('.fbnotice').count() == 0 and pg.locator('.navdot').count() == 0)
    pg.goto('http://localhost:8791/app/#/events'); pg.wait_for_timeout(800)
    check('notice does not come back', pg.locator('.fbnotice').count() == 0)
    c.close()
    # members can't open the inbox
    c, pg = ctx_for(mock())
    pg.goto('http://localhost:8791/app/#/admin/feedback'); pg.wait_for_timeout(900)
    check('members are sent away from the inbox', not rpcs(pg, 'admin_feedback_page') and '#/profile' in pg.url)
    c.close()
    # Tim's inbox
    c, pg = ctx_for(mock(admin=True))
    pg.goto('http://localhost:8791/app/#/admin/feedback'); pg.wait_for_selector('.dt [data-id="f9"]', timeout=5000)
    txt = pg.locator('main').inner_text()
    check('inbox lists the message with who sent it', 'Leo Park' in txt and 'contacts' in txt and 'New' in txt and 'Would love to export' in txt, txt[:400])
    check('open first, with counts', pg.locator('.dt-chip.on').get_attribute('data-status') == 'open' and rpcs(pg, 'admin_feedback_page')[0]['p_status'] == 'open')
    pg.locator('.dt-filter[data-filter="tag"]').click(); pg.wait_for_timeout(200)
    menu = pg.locator('.dt-menu:visible').inner_text()
    check('most requested ranked by members', menu.index('Export contacts (9)') < menu.index('Dark mode (2)'), menu)
    pg.locator('.dt-menu:visible .dt-menuitem', has_text='Dark mode').click(); pg.wait_for_timeout(500)
    check('picking a tag filters', rpcs(pg, 'admin_feedback_page')[-1]['p_tag'] == 't2', rpcs(pg, 'admin_feedback_page')[-1])
    pg.locator('.dt-filter[data-filter="tag"]').click(); pg.locator('.dt-menu:visible .dt-menuitem').first.click(); pg.wait_for_timeout(500)
    pg.locator('.dt [data-id="f9"] .dt-open').first.click(); pg.wait_for_timeout(300)
    ptxt = pg.locator('.dt-panel').inner_text()
    check('side panel: who, where from, the message', 'Radio Sur' in ptxt and 'from the app, on contacts' in ptxt and 'mailing list' in ptxt, ptxt[:300])
    check('unread has the pink edge', pg.locator('.dt-panel .fbmsg.unread').count() == 1)
    href = pg.locator('.dt-panel .fbmsg a[href^="mailto:"]').get_attribute('href')
    check('reply opens mail to the member, quoting them', href.startswith('mailto:leo@example.com?subject=') and '%3E%20Would%20love' in href, href)
    pg.evaluate("document.querySelector('.dt-panel .fbmsg a[href^=\"mailto:\"]').addEventListener('click', e => e.preventDefault())")
    pg.locator('.dt-panel .fbmsg a[href^="mailto:"]').click(); pg.wait_for_timeout(300)
    check('replying is noted', {'p_id':'f9','p_replied':True} in rpcs(pg, 'admin_feedback_set'))
    pg.locator('.dt-panel').get_by_role('button', name='Mark as read').click(); pg.wait_for_timeout(500)
    check('mark as read', {'p_id':'f9','p_read':True} in rpcs(pg, 'admin_feedback_set'))
    pg.locator('.dt-panel .chip.add').click(); pg.locator('.dt-panel .addtag input').fill('Calendar sync'); pg.locator('.dt-panel .addtag select').select_option('feature')
    pg.locator('.dt-panel .addtag button').click(); pg.wait_for_timeout(400)
    check('adding a tag', {'p_id':'f9','p_name':'Calendar sync','p_kind':'feature'} in rpcs(pg, 'admin_feedback_tag'))
    pg.locator('.dt-panel .dt-close').click(); pg.wait_for_timeout(200)
    n = len(rpcs(pg, 'admin_feedback_set'))
    pg.locator('.dt [data-id="f9"] input.dt-tick').first.check(); pg.wait_for_timeout(200)
    check('ticking shows the black bar with Mark 1 as read', pg.locator('.dt-bar').is_visible() and '1 selected' in pg.locator('.dt-bar').inner_text() and pg.locator('.dt-bar [data-bulk="read"]').inner_text() == 'Mark 1 as read')
    pg.locator('.dt-bar [data-bulk="read"]').click(); pg.wait_for_timeout(500)
    check('bulk mark as read', rpcs(pg, 'admin_feedback_set')[n:] == [{'p_id':'f9','p_read':True}], rpcs(pg, 'admin_feedback_set')[n:])
    pg.screenshot(path=f'/tmp/k/inbox_{size}.png', full_page=True)
    wide = pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')
    check('inbox fits the screen', not wide)
    c.close()
    for lang, word in (('ja', 'Timにフィードバック'), ('es-419', 'Enviar comentarios a Tim')):
        c, pg = ctx_for(dict(mock(), tables=dict(mock()['tables'], profiles=[dict(me, locale=lang)])), lang)
        pg.goto('http://localhost:8791/app/#/feedback'); pg.wait_for_timeout(1100)
        txt = pg.locator('main').inner_text()
        check(f'feedback in {lang}', word.upper() in txt.upper() and 'feedback.' not in txt, txt[-200:])
        c.close()
    b.close()
print('errors:', errs)
