# Per-card codes, share tags and the Settings page.
# Each share (show, copy, send, saved QR, print) gets its own tag; Settings makes new codes per card,
# moves privacy out of Edit profile, changes the sign-in email, and hides or deletes the account.
from playwright.sync_api import sync_playwright
import json, re, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[],
      'searchable':True,'card_photo':False,'pass_on':False,'deleting_at':None,'avatar_path':None}
koze = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Koze Music','handle':'koze','logo_path':None,'parent_id':None}
w1 = {'id':'00000000-0000-4000-8000-0000000000a1','profile_id':'u1','email':'tim@koze.com','title':'Partner','business_id':koze['id'],'position':0}
def mock(**kw):
    m = {'session':{'user':{'id':'u1','email':'tim@example.com'}},'tables':{'profiles':[dict(me, **kw.get('me', {}))],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],
         'work_emails':[w1],'businesses':[koze],'business_members':[]},'rpc':{'am_i_admin':False,'my_signup':None}}
    if 'session' in kw: m['session'] = kw['session']
    m['rpc'].update(kw.get('rpc', {}))
    return m
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
PERSONAL = '00000000-0000-4000-8000-00000000000f'
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    def ctx_for(m, lang='en'):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.print=()=>{window.__printed=(window.__printed||0)+1};')
        c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(c,u){window.__qr=u;(window.__qrs=window.__qrs||[]).push(u)}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    tag_of = lambda u: (re.search(r'[?&]t=([a-z0-9]+)', u or '') or [None, None])[1]

    # 1. show-my-card QR (moved off the profile): personal card's own code plus a tag, recorded as a show
    c, pg = ctx_for(mock())
    c.grant_permissions(['clipboard-read', 'clipboard-write'])
    pg.goto('http://localhost:8791/app/#/card'); pg.wait_for_timeout(1200)
    qr = pg.evaluate('window.__qr') or ''
    check('profile QR uses the personal card code with a tag', 'k=' + PERSONAL in qr and tag_of(qr) and 'f=' not in qr, qr)
    shares = rpcs(pg, 'record_share')
    check('profile QR share recorded', any(s['p_method'] == 'show' and s['p_tag'] == tag_of(qr) and s['p_card'] == 'card-p' for s in shares), shares)
    check('no old my_card_token call', not rpcs(pg, 'my_card_token'))
    check('personal email hidden on the card while switched off', 'tim@example.com' not in pg.locator('.showcard').inner_text())
    c.close()
    m2 = mock(); m2['tables']['profile_private'] = [{'id':'u1','channels':{},'card_shows':{'email': True}}]
    c, pg = ctx_for(m2)
    c.grant_permissions(['clipboard-read', 'clipboard-write'])
    pg.goto('http://localhost:8791/app/#/card'); pg.wait_for_timeout(1200)
    check('personal email shows on the card once switched on', 'tim@example.com' in pg.locator('.showcard').inner_text(), pg.locator('.showcard').inner_text())

    # 2. show view: fresh tag each open; copy, send, save QR and print each get their own
    pg.goto('http://localhost:8791/app/#/card'); pg.wait_for_timeout(1000)
    q1 = pg.evaluate('window.__qr'); t1 = tag_of(q1)
    pg.goto('http://localhost:8791/app/#/profile'); pg.wait_for_timeout(600)
    pg.goto('http://localhost:8791/app/#/card'); pg.wait_for_timeout(1000)
    t2 = tag_of(pg.evaluate('window.__qr'))
    check('show view gets a fresh tag each time it opens', t1 and t2 and t1 != t2, (t1, t2))
    pg.locator('.acts .act', has_text='Copy link').click(); pg.wait_for_timeout(400)
    copied = pg.evaluate('navigator.clipboard.readText()')
    pg.evaluate('navigator.share = undefined')
    pg.get_by_text('Save QR').click(); pg.wait_for_timeout(300)
    pg.locator('.acts .act').last.click(); pg.wait_for_timeout(300)
    by = {s['p_method']: s['p_tag'] for s in rpcs(pg, 'record_share')}
    check('copy link carries its own recorded tag', tag_of(copied) and by.get('copy') == tag_of(copied) and tag_of(copied) != t2, (copied, by))
    check('saved QR and print get their own tags', by.get('save_qr') and by.get('print') and len({by.get('save_qr'), by.get('print'), t2}) == 3, by)
    check('print ran', pg.evaluate('window.__printed') == 1)
    # work card: its own code, no face param
    pg.locator('.face', has_text='Koze').click(); pg.wait_for_timeout(700)
    qw = pg.evaluate('window.__qr')
    check('work card uses its own code', 'k=00000000-0000-4000-8000-000000000100' in qw and 'f=' not in qw, qw)
    pg.evaluate("localStorage.removeItem('fs_face')")
    c.close()

    # 3. edit profile: no new-code button, no privacy switches, and saving doesn't touch them
    c, pg = ctx_for(mock())
    pg.goto('http://localhost:8791/app/#/profile/edit'); pg.wait_for_timeout(1000)
    txt = pg.locator('main').inner_text()
    check('Make a new code is gone from Edit profile', 'Make a new code' not in txt)
    check('privacy switches moved out of Edit profile', 'Let other members find me' not in txt)
    pg.locator('form button[type=submit]').last.click(); pg.wait_for_timeout(1000)
    upd = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles' and w['op'] == 'update']
    check('profile save leaves privacy alone', upd and not any(k in upd[0] for k in ('searchable', 'card_photo', 'pass_on')), upd)
    c.close()

    # 4. settings
    c, pg = ctx_for(mock())
    pg.goto('http://localhost:8791/app/#/profile'); pg.wait_for_timeout(900)
    if size < 800: pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
    pg.locator('.side-foot a[href="#/settings"]').click(); pg.wait_for_timeout(1000)
    txt = pg.locator('main').inner_text()
    check('settings opens from the side menu', 'card links' in txt.lower() and 'tim@example.com' in pg.locator('main input[type=email]').input_value(), txt[:120])
    # privacy switches now live on the profile, under Who sees what
    pg.goto('http://localhost:8791/app/#/profile'); pg.wait_for_timeout(1000)
    pg.locator('label.switchrow', has_text='Contacts can pass my card on').click(); pg.wait_for_timeout(500)
    upd = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles' and w['op'] == 'update']
    check('pass-on switch saves on its own', upd == [{'pass_on': True}], upd)
    pg.goto('http://localhost:8791/app/#/settings'); pg.wait_for_timeout(1000)
    # card links: nothing picked, then just the work card
    pg.get_by_role('button', name='Make new codes').click(); pg.wait_for_timeout(200)
    check('asks to pick a card', 'Pick at least one card' in pg.locator('main').inner_text())
    pg.locator('label.ch', has_text='Koze Music').locator('input').check()
    pg.get_by_role('button', name='Make new codes').click(); pg.wait_for_timeout(200)
    box = pg.locator('.confirmbox').inner_text()
    check('confirm names the card and says the others keep working', 'Koze Music' in box and 'other cards keep working' in box and 'stop working' in box, box)
    check('nothing changed before confirming', not rpcs(pg, 'new_card_codes'))
    pg.screenshot(path=f'/tmp/k/settings_{size}.png', full_page=True)
    pg.get_by_role('button', name='Yes, make new codes').click(); pg.wait_for_timeout(600)
    check('new code only for the chosen card', rpcs(pg, 'new_card_codes') == [{'p_cards': ['card-w0']}], rpcs(pg, 'new_card_codes'))
    check('shows when the code was made', 'new code made' in pg.locator('main').inner_text())
    # all my cards
    pg.locator('input.allcards').check()
    check('All my cards ticks every card', pg.locator('label.ch.indent input:checked').count() == 2)
    # email change
    pg.locator('main input[type=email]').fill('tim@new.example')
    pg.get_by_role('button', name='Change email').click(); pg.wait_for_timeout(400)
    au = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'auth']
    check('email change asks Supabase to confirm', au == [{'email': 'tim@new.example'}] and 'confirmation link' in pg.locator('main').inner_text(), au)
    # delete: hide for 30 days is the default
    pg.get_by_role('button', name='Delete my account').click(); pg.wait_for_timeout(500)
    check('hide for 30 days is picked by default', pg.locator('input[name=how][value=hide]').is_checked())
    pg.locator('.confirmbox').get_by_role('button', name='Delete my account').click(); pg.wait_for_timeout(700)
    check('hiding sets the account aside', rpcs(pg, 'set_account_deleting') == [{'p_on': True}], rpcs(pg, 'set_account_deleting'))
    txt = pg.locator('main').inner_text()
    check('hidden screen shows the delete date', 'Your account is hidden' in txt and 'Keep my account' in txt, txt[:120])
    pg.screenshot(path=f'/tmp/k/deleting_{size}.png', full_page=True)
    pg.get_by_role('button', name='Keep my account').click(); pg.wait_for_timeout(800)
    check('keep brings the account back', rpcs(pg, 'set_account_deleting')[-1] == {'p_on': False} and 'Your account is hidden' not in pg.locator('main').inner_text())
    c.close()

    # 5. delete now
    c, pg = ctx_for(mock())
    pg.goto('http://localhost:8791/app/#/settings'); pg.wait_for_timeout(900)
    pg.get_by_role('button', name='Delete my account').click(); pg.wait_for_timeout(500)
    pg.locator('input[name=how][value=now]').check()
    pg.locator('.confirmbox').get_by_role('button', name='Delete my account').click(); pg.wait_for_timeout(700)
    check('delete now calls the delete function with confirm', rpcs(pg, 'function:account-delete') == [{'confirm': 'delete'}], rpcs(pg, 'function:account-delete'))
    c.close()

    # 6. signing in to a hidden account lands on the hidden screen, whatever the link
    c, pg = ctx_for(mock(me={'deleting_at': '2026-12-01T00:00:00Z'}))
    pg.goto('http://localhost:8791/app/#/contacts'); pg.wait_for_timeout(900)
    check('hidden account sees only the hidden screen', 'Your account is hidden' in pg.locator('main').inner_text())
    c.close()

    # 7. card page: opens with the tag; signing in to add keeps the tag
    c, pg = ctx_for(mock(session=None, rpc={'public_card': {'handle':'timbern','first_name':'Tim','last_name':'Bern','channels':{}}}))
    pg.goto(f'http://localhost:8791/app/card.html?h=timbern&k={PERSONAL}&t=abc12345xy'); pg.wait_for_timeout(1500)
    oc = rpcs(pg, 'open_card')
    check('card page opens with open_card and the tag', oc and oc[0]['p_tag'] == 'abc12345xy' and oc[0]['p_token'] == PERSONAL, oc)
    pg.get_by_role('button', name=re.compile('Sign in to add')).click(); pg.wait_for_timeout(500)
    pend = pg.evaluate("JSON.parse(localStorage.getItem('fs_pending_card') || 'null')") if 'card.html' in pg.url or True else None
    check('pending scan keeps the tag', pend and pend.get('t') == 'abc12345xy', pend)
    c.close()
    c, pg = ctx_for(mock(session=None, rpc={'public_card': {'handle':'timbern','first_name':'Tim','channels':{}}}))
    pg.goto(f'http://localhost:8791/app/card.html?h=timbern&k={PERSONAL}&t=BAD!'); pg.wait_for_timeout(1200)
    check('a bad tag is dropped, the card still opens', (rpcs(pg, 'open_card') or [{}])[0].get('p_tag') is None and 'Tim' in pg.locator('main').inner_text())
    c.close()
    c, pg = ctx_for(mock(me={'id':'u2','handle':'sam'}, session={'user':{'id':'u2'}}))
    pg.add_init_script("localStorage.setItem('fs_pending_card', JSON.stringify({h:'timbern',k:'%s',f:null,t:'abc12345xy'}))" % PERSONAL)
    pg.goto('http://localhost:8791/app/'); pg.wait_for_timeout(1500)
    cb = rpcs(pg, 'connect_by_card')
    check('connecting after sign-in passes the tag', cb and cb[0].get('p_tag') == 'abc12345xy', cb)
    c.close()

    # 8. Japanese and Spanish: settings renders with no missing words
    for lang, word in (('ja', '設定'), ('es-419', 'Ajustes')):
        c, pg = ctx_for(mock(me={'locale': lang}), lang)
        pg.goto('http://localhost:8791/app/#/settings'); pg.wait_for_timeout(1200)
        txt = pg.locator('main').inner_text()
        check(f'settings in {lang}', word in txt and 'settings.' not in txt, txt[:100])
        wide = pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')
        check(f'settings fits the screen in {lang}', not wide)
        pg.screenshot(path=f'/tmp/k/settings_{lang}_{size}.png', full_page=True)
        c.close()
    b.close()
print('errors:', errs)
