# Tim's stats: only admins; tiles and panels from admin_stats; period and city filters; CSV; fits phone and laptop.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, datetime
size = int(sys.argv[1]) if len(sys.argv) > 1 else 1280
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[],'pass_on':False,'deleting_at':None}
stats = {'tiles':{'members':210,'active':142,'new_members':18,'new_invited':11,'connections':96,'by_scan':70,'events':12,'event_businesses':10,'rsvps':660,'checked_in':480},
  'after':{'active':142,'share':54,'rsvp':34,'contact':30,'conversation':21,'follow':17,'help':13,'nothing':26},
  'weeks':[{'week':'2026-11-30','scan':14,'request':4,'intro':2},{'week':'2026-12-07','scan':22,'request':5,'intro':3}],
  'shares':[{'method':'show','shares':140,'opened':121,'connected':70,'joined':2},{'method':'copy','shares':60,'opened':34,'connected':9,'joined':3}],
  'opens':155,
  'events':[{'id':'e1','title':'Sync drinks Auckland','starts_at':'2026-12-03T07:00:00Z','timezone':'Pacific/Auckland','business':'Familiar Strangers','rsvps':70,'checked_in':52,'connections':30}],
  'members_by_month':[{'month':f'2026-{m:02d}-01T00:00:00+00:00','total':t} for m,t in zip(range(1,13),[5,8,12,20,30,40,62,95,130,150,172,210])],
  'help':[{'slug':'your-card','title':'Your card','readers':64,'anon_reads':5,'reads':70,'not_helpful':3,'helpful':20,'did_after':26,'did_without':17,'not_readers':78}],
  'missed':[{'q':'invoice','n':3},{'q':'export contacts','n':1}],
  'feedback':{'unread':4,'bugs':2,'top':[{'id':'t1','name':'Export contacts','members':9},{'id':'t2','name':'Calendar sync','members':4}]},
  'cities':['Auckland','Mexico City','Los Angeles']}
def mock(admin=True, lang='en'):
    return {'session':{'user':{'id':'u1','email':'tim@example.com'}},'tables':{'profiles':[dict(me, locale=lang)],'profile_private':[],'work_emails':[],'businesses':[],'business_members':[]},
            'rpc':{'am_i_admin':admin,'my_signup':None,'admin_stats':stats,'admin_signups':[]}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, lang='en'):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang, accept_downloads=True)
        c.add_init_script('window.__MOCK=' + json.dumps(m))
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    c, pg = ctx_for(mock(admin=False))
    pg.goto(BASE + '/app/#/admin/stats'); pg.wait_for_timeout(900)
    check('members are sent away from stats', not rpcs(pg, 'admin_stats') and '#/profile' in pg.url)
    c.close()
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/admin'); pg.wait_for_timeout(900)
    if pg.locator('.mbar button.menu').is_visible(): pg.locator('.mbar button.menu').click(); pg.wait_for_timeout(300)
    pg.locator('#side a[href="#/admin/stats"]').click(); pg.wait_for_timeout(1000)
    txt = pg.locator('main').inner_text()
    first = datetime.date.today().replace(day=1).isoformat()
    check('opens from Admin with this month', rpcs(pg, 'admin_stats')[0] == {'p_from': first, 'p_to': datetime.date.today().isoformat(), 'p_city': None}, rpcs(pg, 'admin_stats'))
    check('tiles show the totals', all(x in txt for x in ('142', 'of 210 members (68%)', '11 came through an invite', '70 by card scan', 'from 660 RSVPs')), txt[:400])
    check('after signing in, as shares of active members', 'Shared their card' in txt and '38%' in txt and 'Nothing else' in txt)
    check('connections by week, stacked by kind', pg.locator('.swk .wcol').count() == 2 and pg.locator('.swk .wseg.scan').count() == 2)
    check('what shares led to', 'Show view QR' in txt and '58%' in txt and 'Copy link' in txt, txt)
    check('events table', 'Sync drinks Auckland' in txt and '74%' in txt)
    check('members line has a point per month', pg.locator('svg.sline circle').count() == 12)
    check('help: read then did, against not reading', '41%' in txt and '22%' in txt and '(+5)' in txt)
    check('help searches with no results', '"invoice"' in txt and '×3' in txt)
    check('feedback panel links to the inbox', 'Export contacts' in txt and pg.locator('main a[href="#/admin/feedback"]').count() >= 1)
    check('nothing names a member', 'Tim Bern' not in pg.locator('section.stats').inner_text())
    pg.screenshot(path=f'/tmp/k/stats_{size}.png', full_page=True)
    with pg.expect_download() as dl:
        pg.get_by_role('button', name='Download CSV').click()
    path = dl.value.path(); csv = open(path).read()
    check('CSV has the numbers', '"tiles","active","142"' in csv and '"shares","show","140","121","70","2"' in csv, csv[:200])
    pg.locator('.stats select').nth(0).select_option('year'); pg.wait_for_timeout(700)
    check('period: last 12 months', rpcs(pg, 'admin_stats')[-1]['p_from'].endswith('-01') and rpcs(pg, 'admin_stats')[-1]['p_from'] < first)
    pg.locator('.stats select').nth(1).select_option('Auckland'); pg.wait_for_timeout(700)
    check('city filter', rpcs(pg, 'admin_stats')[-1]['p_city'] == 'Auckland' and pg.locator('.stats select').nth(0).input_value() == 'year')
    check('fits the screen', not pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1'))
    c.close()
    c, pg = ctx_for(mock(lang='ja'), 'ja')
    pg.goto(BASE + '/app/#/admin/stats'); pg.wait_for_timeout(1000)
    txt = pg.locator('main').inner_text()
    check('stats in Japanese', '統計' in txt and 'アクティブなメンバー' in txt and 'stats.' not in txt)
    c.close()
    b.close()
print('errors:', errs)
