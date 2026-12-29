# Tim's stats: only admins; tiles and panels from admin_stats; period and city filters; fits phone and laptop. The file is
# the super admin's only, made from admin_stats_file's answer; a staff admin, or one of unknown kind, has no button.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import csv, io, json, sys, datetime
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
# what the file is made from: every number differs from the page's, so a file made from the screen fails
filed = {'tiles':{'members':1210,'active':1142,'new_members':-3},
  'after':{'active':1142,'share':1054},
  'weeks':[{'week':'2026-12-07','scan':1022,'request':1005,'intro':1003}],
  'shares':[{'method':'show','shares':1140,'opened':1121,'connected':1070,'joined':1002}],
  'events':[{'title':'=HYPERLINK("http://x.test")','starts_at':'2026-12-03T07:00:00Z','timezone':'UTC','business':'@Zed','rsvps':1070,'checked_in':1052,'connections':1030},
    {'title':'Plain "quoted" night','starts_at':'2026-12-02T07:00:00Z','timezone':'UTC','business':None,'rsvps':1,'checked_in':0,'connections':0}],
  'members_by_month':[{'month':'2026-12-01T00:00:00+00:00','total':1210}],
  'help':[{'slug':'your-card','title':'Your card','readers':1064,'anon_reads':1005,'reads':1070,'not_helpful':1003,'helpful':1020,'did_after':1026,'did_without':1017,'not_readers':1078}],
  'missed':[{'q':q,'n':1003} for q in ('+invoice','-export','\ttab','\rreturn','\n=line','a=b')]}
want = [['section','item','value','value 2','value 3','value 4'],
  ['tiles','members','1210'],['tiles','active','1142'],['tiles','new_members','-3'],
  ['after signing in','active','1142'],['after signing in','share','1054'],
  ['connections by week','2026-12-07','1022','1005','1003'],
  ['shares','show','1140','1121','1070','1002'],
  ['events','\'=HYPERLINK("http://x.test")','1070','1052','1030',"'@Zed"],['events','Plain "quoted" night','1','0','0',''],
  ['members by month','2026-12-01T00:00:00+00:00','1210'],
  ['help','your-card','1064','1026','1003','1005']] + [['help searches with no results',q,'1003'] for q in ("'+invoice","'-export","'\ttab","'\rreturn","'\n=line",'a=b')]
def mock(admin=True, lang='en', kind='super'):
    return {'adm':{'kind':kind} if kind else {}, 'session':{'user':{'id':'u1','email':'tim@example.com'}},'tables':{'profiles':[dict(me, locale=lang)],'profile_private':[],'work_emails':[],'businesses':[],'business_members':[]},
            'rpc':{'am_i_admin':admin,'my_signup':None,'admin_stats':stats,'admin_stats_file':filed,'admin_signups':[]}}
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
    button = pg.get_by_role('button', name='Download CSV')
    today = datetime.date.today().isoformat()
    def press():   # the file's name and its rows
        with pg.expect_download() as dl: button.click()
        return dl.value.suggested_filename, list(csv.reader(io.StringIO(open(dl.value.path(), newline='').read())))
    check('opening the page asks for no file', button.count() == 1 and not rpcs(pg, 'admin_stats_file'))
    pg.evaluate("window.__rpcSlow = {admin_stats_file: 900}")
    with pg.expect_download() as dl:
        button.click(); check('the button is off while it works', button.is_disabled())
    pg.evaluate("window.__rpcSlow = {}")
    check('... and on again after', button.is_enabled())
    check('the call carries the page\'s dates and city', rpcs(pg, 'admin_stats_file') == [{'p_from': first, 'p_to': today, 'p_city': None}], rpcs(pg, 'admin_stats_file'))
    name, rows = press()
    check('the file holds the function\'s numbers, cells a spreadsheet would run made safe', rows == want, [x for x in zip(rows, want) if x[0] != x[1]] or len(rows))
    check('the file\'s name', name == f'familiar-strangers-stats-{first}-{today}.csv', name)
    files = []; pg.on('download', lambda d: files.append(d))
    pg.evaluate("window.__rpcFailIf = f => f === 'admin_stats_file'"); button.click(); pg.wait_for_timeout(700)
    check('a failed call: no file, a message, the page stays', not files and pg.locator('.flash.bad').count() == 1 and button.is_enabled()
          and '142' in pg.locator('section.stats').inner_text(), [len(files), pg.locator('.flash').count()])
    pg.evaluate("window.__rpcFailIf = null")
    check('... and the button works again', press()[1] == want)
    pg.locator('.stats select').nth(0).select_option('year'); pg.wait_for_timeout(700)
    check('period: last 12 months', rpcs(pg, 'admin_stats')[-1]['p_from'].endswith('-01') and rpcs(pg, 'admin_stats')[-1]['p_from'] < first)
    pg.locator('.stats select').nth(1).select_option('Auckland'); pg.wait_for_timeout(700)
    check('city filter', rpcs(pg, 'admin_stats')[-1]['p_city'] == 'Auckland' and pg.locator('.stats select').nth(0).input_value() == 'year')
    press()
    check('the file is for the period and city picked', rpcs(pg, 'admin_stats_file')[-1] == rpcs(pg, 'admin_stats')[-1] and rpcs(pg, 'admin_stats')[-1]['p_city'] == 'Auckland', rpcs(pg, 'admin_stats_file')[-1])
    check('fits the screen', not pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1'))
    c.close()
    for kind in ('staff', None):
        c, pg = ctx_for(mock(kind=kind))
        pg.goto(BASE + '/app/#/admin/stats'); pg.wait_for_timeout(1000)
        sec = pg.locator('section.stats')
        check(f'{kind or "unknown"} admin: the totals and no button', '142' in sec.inner_text() and 'of 210 members' in sec.inner_text()
              and pg.locator('.stats select').count() == 2 and sec.get_by_role('button').count() == 0 and 'CSV' not in sec.inner_text())
        if kind: pg.screenshot(path=f'/tmp/k/stats_staff_{size}.png', full_page=True)
        c.close()
    c, pg = ctx_for(mock(lang='ja'), 'ja')
    pg.goto(BASE + '/app/#/admin/stats'); pg.wait_for_timeout(1000)
    txt = pg.locator('main').inner_text()
    check('stats in Japanese', '統計' in txt and 'アクティブなメンバー' in txt and 'stats.' not in txt)
    c.close()
    b.close()
print('errors:', errs)
