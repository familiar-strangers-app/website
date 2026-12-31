# Show a contact's card (pass-on), connections in common, the public business page, and "X introduced you".
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, re, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[],'pass_on':False,'deleting_at':None}
leo = {'id':'00000000-0000-4000-8000-0000000000c2','handle':'leo','first_name':'Leo','last_name':'Park','roles':'Producer','city':'Tokyo','avatar_path':None}
cy = {'id':'c3','handle':'cy','first_name':'Cy','last_name':'Ng','roles':'DJ','city':'Osaka','avatar_path':None}
koze = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Koze Music','handle':'koze','city':'Auckland','logo_path':None,'parent_id':None}
LEOCODE = '00000000-0000-4000-8000-00000000c0de'
def mock(rpc=None, session=True, lang='en'):
    m = {'session':{'user':{'id':'u1','email':'tim@example.com'}} if session else None,
         'tables':{'profiles':[dict(me, locale=lang), leo, cy],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],'work_emails':[],'businesses':[koze],'business_members':[],
                   'connections':[{'id':'k1','requester':'u1','addressee':leo['id'],'status':'accepted'}]},
         'rpc':{'am_i_admin':False,'my_signup':None,'contact_emails':[],'events_together':[],'member_work':[],
                'common_connections':{'count':3,'people':[cy, dict(cy, id='c4', handle='ana', first_name='Ana'), dict(cy, id='c5', handle='bo', first_name='Bo')]},
                'pass_on_card':{'card_id':'card-leo','code':LEOCODE,'handle':'leo'}}}
    m['rpc'].update(rpc or {})
    return m
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, lang='en', pre=''):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + pre)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(c,u){window.__qr=u}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    tag_of = lambda u: (re.search(r'[?&]t=([a-z0-9]+)', u or '') or [None, None])[1]

    # contact page: connections in common and the pass-on button
    c, pg = ctx_for(mock())
    c.grant_permissions(['clipboard-read', 'clipboard-write'])
    pg.goto(BASE + '/app/#/m/leo'); pg.wait_for_timeout(1300)
    txt = pg.locator('main').inner_text()
    check('contact shows the people you both know, and how many', 'people you both know\n' in txt.lower() and pg.locator('a.common').inner_text().strip().endswith('3') and pg.locator('.common .faces .avatar').count() == 3, txt[:200])
    check('contact shows Pass on, linking to Leo\'s card', pg.locator('a[href="#/m/leo/card"]', has_text='Pass on').count() == 1)
    pg.screenshot(path=f'/tmp/k/contact_{size}.png', full_page=True)
    pg.locator('a.common').click(); pg.wait_for_timeout(900)
    txt = pg.locator('main').inner_text()
    check('common list opens with everyone', all(n in txt for n in ('Cy Ng', 'Ana Ng', 'Bo Ng')) and rpcs(pg, 'common_connections')[-1].get('p_lim') == 500, txt[:150])
    # show Leo's card
    pg.goto(BASE + '/app/#/m/leo/card'); pg.wait_for_timeout(1200)
    qr = pg.evaluate('window.__qr') or ''
    txt = pg.locator('.showmode').inner_text()   # a pop-up on a computer (new-look 04)
    check('passed-on QR uses Leo\'s code with a tag', 'k=' + LEOCODE in qr and 'h=leo' in qr and tag_of(qr), qr)
    shares = rpcs(pg, 'record_share')
    check('recorded as a pass-on show', any(s['p_method'] == 'pass_show' and s['p_card'] == 'card-leo' and s['p_tag'] == tag_of(qr) for s in shares), shares)
    check('says Tim introduced them', 'It shows Tim introduced you' in txt and 'lets contacts pass this card on' in txt, txt[:300])
    check('only Send and Copy link, no Save QR or Print', 'Save QR' not in txt and 'Print' not in txt and 'Send' in txt and 'Copy link' in txt)
    check('screen stays on while showing', pg.evaluate("document.body.classList.contains('showing')"))
    pg.locator('.linkbox .copy').click(); pg.wait_for_timeout(300)
    copied = pg.evaluate('navigator.clipboard.readText()')
    check('copied link gets its own pass tag', any(s['p_method'] == 'pass_copy' and s['p_tag'] == tag_of(copied) for s in rpcs(pg, 'record_share')) and tag_of(copied) != tag_of(qr))
    check('no new code made for Leo', not rpcs(pg, 'new_card_codes') and not rpcs(pg, 'new_card_token'))
    pg.screenshot(path=f'/tmp/k/passcard_{size}.png', full_page=True)
    c.close()

    # Leo doesn't allow pass-on, and nothing in common
    c, pg = ctx_for(mock(rpc={'pass_on_card': None, 'common_connections': {'count': 0, 'people': []}}))
    pg.goto(BASE + '/app/#/m/leo'); pg.wait_for_timeout(1200)
    txt = pg.locator('main').inner_text()
    check('no pass-on button when Leo hasn\'t allowed it', pg.locator('main', has_text='Pass on').count() == 0 and 'both know' not in txt.lower())
    pg.goto(BASE + '/app/#/m/leo/card'); pg.wait_for_timeout(900)
    check('going to the address anyway explains, no QR', "can't be passed on" in pg.locator('dialog.showdlg' if int(size) >= 900 else 'main').inner_text() and pg.locator('.showcard, .qr').count() == 0)   # a pop-up over the page on a computer
    c.close()

    # card page: someone passed it on
    c, pg = ctx_for(mock(session=False, rpc={'public_card': {'handle':'leo','first_name':'Leo','last_name':'Park','channels':{},'via':{'first_name':'Tim','last_name':'Bern','handle':'timbern'}}}))
    pg.goto(f'{BASE}/app/card.html?h=leo&k={LEOCODE}&t=abc12345xy'); pg.wait_for_timeout(1300)
    check('card page shows who introduced you', 'Tim Bern introduced you' in pg.locator('main').inner_text())
    c.close()

    # public business page
    bp = {'id':koze['id'],'name':'Koze Music','handle':'koze','city':'Auckland','logo_path':None,'description':'Sync and publishing.','links':[{'url':'https://koze.example','label':'Website'}],
          'parent':None,'followers':212,'next_event':{'id':'e1','title':'Listening night','starts_at':'2027-01-10T07:00:00Z','timezone':'Pacific/Auckland','venue':'The Studio','city':'Auckland'}}
    c, pg = ctx_for(mock(session=False, rpc={'public_business': bp}))
    pg.goto(BASE + '/app/business.html?h=koze'); pg.wait_for_timeout(1300)
    txt = pg.locator('main').inner_text()
    check('business page opens without signing in', all(x in txt for x in ('Koze Music', '212 followers', 'Sync and publishing', 'Listening night', 'Sign in to follow')), txt[:300])
    check('business page QR points at itself', 'business.html?h=koze' in (pg.evaluate('window.__qr') or ''))
    check('join link for non-members', pg.locator('a[href*="join.html"]').count() == 1)
    pg.screenshot(path=f'/tmp/k/bizpage_{size}.png', full_page=True)
    pg.get_by_role('button', name='Sign in to follow').click(); pg.wait_for_timeout(800)
    ret = pg.evaluate("localStorage.getItem('fs_return')")
    check('sign in to follow comes back to the business', ret and '#/b/koze' in ret and pg.url.endswith('/app/'), (ret, pg.url))
    c.close()
    c, pg = ctx_for(mock(rpc={'public_business': bp}))
    pg.goto(BASE + '/app/business.html?h=koze'); pg.wait_for_timeout(1200)
    check('signed in: open in the app', pg.locator('a[href="./#/b/koze"]').count() == 1)
    c.close()
    c, pg = ctx_for(mock(session=False, rpc={'public_business': bp}), pre='window.__rpcFail = 2;')
    pg.goto(BASE + '/app/business.html?h=koze'); pg.wait_for_timeout(4500)
    check('business page loads after two failed tries', 'Koze Music' in pg.locator('main').inner_text())
    c.close()
    c, pg = ctx_for(mock(session=False), pre='window.__rpcFail = 9;')
    pg.goto(BASE + '/app/business.html?h=koze'); pg.wait_for_timeout(6000)
    t = pg.locator('main').inner_text()
    check('no connection: says the link is fine', 'link is fine' in t, t[:100])
    c.close()
    c, pg = ctx_for(mock(session=False, rpc={'public_business': None}))
    pg.goto(BASE + '/app/business.html?h=nobody'); pg.wait_for_timeout(1200)
    check('unknown business says not found', len(pg.locator('main').inner_text()) > 5 and 'Koze' not in pg.locator('main').inner_text())
    c.close()
    for lang, word in (('ja', 'ログインしてフォロー'), ('es-419', 'Inicia sesión para seguir')):
        c, pg = ctx_for(mock(session=False, rpc={'public_business': bp}, lang=lang), lang)
        pg.goto(BASE + '/app/business.html?h=koze'); pg.wait_for_timeout(1200)
        txt = pg.locator('main').inner_text()
        check(f'business page in {lang}', word in txt and 'bizpage.' not in txt, txt[:120])
        check(f'business page fits in {lang}', not pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1'))
        c.close()

    # ticket 19: a business keeps its old handles, so an old link or printed QR opens the same business
    c, pg = ctx_for(mock(rpc={'public_business': bp}))
    pg.goto(BASE + '/app/business.html?h=kozeold'); pg.wait_for_timeout(1200)
    check('old handle: public page opens the same business', 'Koze Music' in pg.locator('main').inner_text() and pg.locator('a[href="./#/b/koze"]').count() == 1)
    c.close()
    c, pg = ctx_for(mock(rpc={'public_business': bp}))
    pg.goto(BASE + '/app/#/b/kozeold'); pg.wait_for_timeout(1800)
    check('old handle in the app moves to the current one', pg.evaluate('location.hash') == '#/b/koze' and 'Koze Music' in pg.locator('main').inner_text(), (pg.evaluate('location.hash'), pg.locator('main').inner_text()[:120]))
    c.close()
    c, pg = ctx_for(mock(rpc={'public_business': bp}))
    pg.goto(BASE + '/app/#/events/by/kozeold'); pg.wait_for_timeout(1800)
    check('old handle: events by a business move too', pg.evaluate('location.hash') == '#/events/by/koze', pg.evaluate('location.hash'))
    c.close()
    c, pg = ctx_for(mock(rpc={'public_business': None}))
    pg.goto(BASE + '/app/#/b/nobody'); pg.wait_for_timeout(1500)
    t = pg.locator('main').inner_text()
    check('unknown handle in the app says not found', "doesn't exist" in t and pg.evaluate('location.hash') == '#/b/nobody', t[:100])
    c.close()
    c, pg = ctx_for(mock(rpc={'public_business': bp}), pre='window.__rpcFail = 9;')
    pg.goto(BASE + '/app/#/b/kozeold'); pg.wait_for_timeout(5000)
    t = pg.locator('main').inner_text()
    check('old handle, no connection: never says the business doesn\'t exist', "doesn't exist" not in t and 'link is fine' in t and pg.locator('main button', has_text='Try again').count() >= 1, t[:120])
    c.close()
    # the edit form never offers the handle (members can't change it)
    m = mock(); m['tables']['business_members'] = [{'business_id': koze['id'], 'profile_id': 'u1', 'role': 'admin'}]
    c, pg = ctx_for(m)
    pg.goto(BASE + '/app/#/b/koze/edit'); pg.wait_for_timeout(1500)
    vals = pg.evaluate("[...document.querySelectorAll('main input')].map(i => i.value)")
    check('business edit form has no handle field', pg.locator('main form').count() >= 1 and 'koze' not in vals, vals)
    c.close()

    # business show view QR now opens the public page
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/b/koze/card'); pg.wait_for_timeout(1300)
    q = pg.evaluate('window.__qr') or ''
    check('business QR opens the public page', q.endswith('/app/business.html?h=koze'), q)
    c.close()
    b.close()
print('errors:', errs)
