# Event cards: the share icon on an event, the full-screen show view, and Save image making a real PNG
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','about':{},'locale':'en','interests':[]}
biz = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Northside Records','handle':'northside','parent_id':None,'links':[]}
ev = {'id':'00000000-0000-4000-8000-0000000000e1','host_id':'u1','business_id':biz['id'],'title':'Northside showcase #12','starts_at':'2026-12-18T02:00:00Z','timezone':'America/Mexico_City','venue':'Foro Norte','city':'Mexico City','links':[],'translations':{},'partners':[],'visibility':'members','cancelled':False}
mock = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[],'businesses':[biz],'business_members':[],'events':[ev],'rsvps':[],'event_organizers':[],'event_series':[],'series_regulars':[],'my_log_events':[],'met_at':[],'connections':[]},
  'rpc':{'am_i_admin':False,'can_i_manage_event':True,'events_together':[]}}
qr = 'export default {toCanvas(c,u,o){c.width=o.width;c.height=o.width;window.__qr=u;const x=c.getContext("2d");x.fillRect(0,0,20,20);return Promise.resolve()}}'
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail)
    if not ok: fails.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    for w in (390, 1280):
        ctx = b.new_context(viewport={'width':w,'height':900}, accept_downloads=True)
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=qr))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
        pg.goto(BASE + '/app/#/event/' + ev['id']); pg.wait_for_timeout(1000)
        share = pg.locator('a.btn[href$="/card"]')
        check(f'{w}: share icon on the event', share.count() == 1)
        share.first.click(); pg.wait_for_timeout(800)
        check(f'{w}: show view opens', pg.locator('.showmode .showcard').count() == 1 and 'Northside showcase' in pg.locator('.showcard').inner_text())
        tag = pg.locator('.showtop .showname')
        check(f'{w}: the event keeps its label, without "Screen stays on"', tag.count() == 1 and tag.text_content().strip() == 'Share this event'
              and 'Screen stays on' not in pg.locator('.showmode').text_content(), tag.text_content() if tag.count() else '')
        check(f'{w}: QR points at the public event page', (pg.evaluate('window.__qr') or '').endswith('/app/event.html?id=' + ev['id']), pg.evaluate('window.__qr'))
        pg.screenshot(path=f'/tmp/k/event_card_{w}.png', full_page=True)
        with pg.expect_download() as dl:
            pg.locator('.acts .act', has_text='Save image').click()
        path = dl.value.path(); data = open(path, 'rb').read()
        check(f'{w}: save image makes a PNG', data[:8] == b'\x89PNG\r\n\x1a\n' and len(data) > 2000, f'{len(data)} bytes')
        if w == 390: open('/tmp/k/event_image.png', 'wb').write(data)
        pg.locator('.showtop a.iconbtn').click(); pg.wait_for_timeout(600)
        check(f'{w}: close goes back to the event', pg.url.endswith('#/event/' + ev['id']) and pg.locator('.showmode').count() == 0)
        # new-look 04: your own card is called "My card", and says nothing about the screen
        pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(1000)
        check(f'{w}: your own card is “My card”', pg.locator('.showmode .showcard').count() == 1 and pg.locator('.showtop .showname').inner_text() == 'My card'
              and 'Screen stays on' not in pg.locator('.showmode').text_content() and 'Showing my card' not in pg.locator('.showmode').text_content(), pg.locator('.showtop').text_content() if pg.locator('.showtop').count() else '')
        check(f'{w}: no page errors', not errs, str(errs))
        ctx.close()
    b.close()
print('PASS' if not fails else 'FAIL', fails)
