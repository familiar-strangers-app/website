# Plans, part 1 (new-look 81): the plan an FS app owner gave someone by hand. Uses ui_check's mock.
#  - Admin -> Member roles: the plan shows only where one was set by hand and hasn't ended; Change on
#    every row but a former member's and the office account's; a list whose plans can't be read still stands
#  - Change: what the pop-up says, the calls it makes and with what, only for what changed; the row then shows the new line
#  - Settings: "Your plan" for a member with one, and the page exactly as it was for one without, or when my_plan fails
# That both writes wait behind the 30-minute idle check is in adminidle_check.py.
# python3 tools/plans_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import copy, json, re, sys
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(name)
person = lambda i, name, **kw: dict({'id': i, 'handle': i, 'name': name, 'roles': None, 'city': 'Lima', 'avatar_path': None, 'member_roles': []}, **kw)
PEOPLE = [person('p1', 'Ana Ruiz'), person('p2', 'Ben Cole'), person('p3', 'Cat Dunn'), person('p4', 'Dan Eyre'), person('p5', 'Familiar Strangers'),
          person('p6', ''), person('p7', 'Eve Fox')]
def plan(i, key, **kw):
    return dict({'profile_id': i, 'plan': key, 'how': 'comp' if key else None, 'from': '2026-12-01T00:00:00Z', 'until': None,
                 'extra_businesses': 0, 'extra_team_places': 0, 'set_at': '2026-12-01T00:00:00Z', 'set_by': None}, **kw)
PLANS = [plan('p1', 'tier1', until='2099-03-05T12:00:00Z', extra_businesses=1, extra_team_places=2), plan('p3', 'tier3'),
         plan('p4', 'tier2', until='2026-01-05T12:00:00Z'), plan('p7', 'team'), plan('p7', None)]

# the page's clock set to 28 December 2026, for the date that shows no year
CLOCK = "{ const D = Date, off = D.parse('2026-12-28T00:00:00Z') - D.now(); window.Date = class extends D { constructor(...a) { if (a.length) super(...a); else super(D.now() + off); } static now() { return D.now() + off; } }; }"

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_page(hsh, plans=(), admin=True, init='', wait='main section'):
        m = copy.deepcopy(base); m['rpc']['am_i_admin'] = admin; m['rpc']['admin_member_roles'] = PEOPLE; m['memberPlans'] = list(plans)
        m['tables']['profiles'] = m['tables']['profiles'] + [{'id': 'p5', 'handle': 'p5', 'first_name': 'Familiar', 'last_name': 'Strangers', 'backoffice': True}]
        ctx = b.new_context(viewport={'width': W, 'height': 900}, timezone_id='Pacific/Auckland', locale='en')
        ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.__dbTiming={tries:2,limitMs:400,pauseMs:20};' + init)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.set_default_timeout(5000)
        pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(wait); pg.wait_for_timeout(500)
        return ctx, pg
    calls = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    tidy = lambda s: re.sub(r'\s+', ' ', s).strip()
    box = lambda pg, i: pg.locator('.planbox[data-id="%s"]' % i)
    words = lambda pg, i: tidy(box(pg, i).inner_text())

    # 1. the rows
    ctx, pg = open_page('#/admin/roles', PLANS)
    asked = calls(pg, 'admin_plans')
    check('one read of the plans, for the people on screen', len(asked) == 1 and asked[0] == {'p_profiles': ['p1', 'p2', 'p3', 'p4', 'p5', 'p7']}, asked)
    check('a plan with an end and extras', words(pg, 'p1') == 'Plan Connector · No cost Change It’s free until 6 March 2099. +1 business, +2 team places', words(pg, 'p1'))
    check('Instigator is named', words(pg, 'p3') == 'Plan Instigator · No cost Change', words(pg, 'p3'))
    for i, who in (('p2', 'nobody set one'), ('p4', 'it has ended'), ('p7', 'it was taken off')):
        check('no plan shown: ' + who, words(pg, i) == 'Plan Change', words(pg, i))
    check('no Change for the office account or a former member', pg.locator('.planbox button').count() == 5 and box(pg, 'p5').count() == 0)
    check('Change says whose', box(pg, 'p2').get_by_role('button', name='Change Ben Cole’s plan', exact=True).count() == 1)
    check('Change sits at the right edge, level with the plan', pg.locator('.planrow').evaluate_all(
        """rs => rs.length === 5 && rs.every(r => { const e = r.getBoundingClientRect(), p = r.children[0].getBoundingClientRect(), b = r.children[1].getBoundingClientRect();
              return Math.abs(b.right - e.right) < 1 && p.right <= b.left && p.top < b.bottom && b.top < p.bottom && parseFloat(getComputedStyle(r.parentNode).borderTopWidth) === 2; })"""))
    check('the line about plans is there once', pg.inner_text('main').count('Staff admins can change it, or give one at no cost. An end date is optional. It goes in the admin log.') == 1)
    check('nothing wider than the screen', pg.evaluate('document.documentElement.scrollWidth <= innerWidth'))

    # 2. the pop-up, for someone with no plan
    dlg = pg.locator('dialog.plandlg'); radios = dlg.locator('input[type=radio]'); on = lambda: dlg.locator('input[type=radio]:checked').input_value(); choose = lambda k: dlg.locator('input[type=radio][value="%s"]' % k).check(); free = dlg.locator('input[type=checkbox]'); date = dlg.locator('input[type=date]'); nums = dlg.locator('input[type=number]'); ok = dlg.locator('[type=submit]')
    box(pg, 'p2').locator('button').click()
    check('the heading', dlg.locator('h2').inner_text() == 'Change Ben’s plan', dlg.locator('h2').inner_text())
    check('the choices', radios.count() == 5 and dlg.locator('select').count() == 0 and dlg.locator('.radiorow').all_inner_texts() == ['Participator', 'Connector', 'Organizer', 'Instigator', 'Business'],
          dlg.locator('.radiorow').all_inner_texts())
    check('no plan: nothing is picked, and it opens on the first choice', dlg.locator('input[type=radio]:checked').count() == 0 and pg.evaluate("document.activeElement.matches('.plandlg input[type=radio][value=free]')"))
    check('no plan: nothing to take away', dlg.get_by_role('button', name='Take this plan away').count() == 0)
    btns = dlg.locator('.btns .btn')
    check('Cancel, then Change it, at the right and full height', btns.all_inner_texts() == ['Cancel', 'Change it'] and btns.evaluate_all(
        """bs => { const [a, b] = bs.map(x => x.getBoundingClientRect()), e = bs[0].parentNode.getBoundingClientRect();
              return a.right < b.left && a.top === b.top && Math.abs(b.right - e.right) < 1 && a.height >= 44 && b.height >= 44; }"""), btns.all_inner_texts())
    check('no plan: no end date, nothing to change yet', not date.is_visible() and ok.is_disabled() and not dlg.locator('.plansees').is_visible())
    choose('tier1')
    check('no tick box until charging starts', free.count() == 0 and 'At no cost' not in dlg.inner_text())
    text = tidy(dlg.inner_text())
    for line in ('Ben sees “Connector · No cost”. Nobody else does, apart from app admins', 'No end date', 'On top of what the plan covers.', 'It goes in the admin log.'):
        check('it says: ' + line, line in text, text)
    check('it doesn’t say what isn’t true yet', 'four weeks' not in text and 'inbox' not in text, text)
    check('the pop-up fits the screen', dlg.evaluate('d => { const r = d.getBoundingClientRect(); return r.left >= 0 && r.right <= innerWidth && d.scrollWidth <= d.clientWidth; }'))
    choose('tier3')
    check('Instigator is named', 'Ben sees “Instigator · No cost”.' in tidy(dlg.inner_text()), dlg.inner_text())
    choose('tier2'); date.fill('2020-01-01'); ok.click(); pg.wait_for_timeout(200)
    check('an end gone by is stopped in the pop-up', dlg.is_visible() and not calls(pg, 'admin_plan_set'))
    date.fill('2099-07-01'); ok.click(); dlg.wait_for(state='detached'); pg.wait_for_timeout(400)
    check('the plan is saved, through that day', calls(pg, 'admin_plan_set') == [{'p_profile': 'p2', 'p_plan': 'tier2', 'p_until': '2099-07-01T11:59:59.000Z'}], calls(pg, 'admin_plan_set'))
    check('the extras weren’t touched, so weren’t sent', not calls(pg, 'admin_plan_extra_set'))
    check('the row shows it', words(pg, 'p2') == 'Plan Organizer · No cost Change It’s free until 1 July 2099.', words(pg, 'p2'))
    check('Saved, and back on the row’s button', 'Saved' in pg.locator('.flash').first.inner_text() and pg.evaluate("document.activeElement.closest('.planbox')?.dataset.id") == 'p2')

    # extras alone; then a plan taken off, the extras staying
    box(pg, 'p1').locator('button').click()
    check('it opens on how things are', on() == 'tier1' and date.input_value() == '2099-03-06' and [nums.nth(0).input_value(), nums.nth(1).input_value()] == ['1', '2'] and ok.is_disabled())
    nums.nth(0).fill('101'); ok.click(); pg.wait_for_timeout(200)
    check('more than 100 extras is stopped in the pop-up', dlg.is_visible() and not calls(pg, 'admin_plan_extra_set'))
    nums.nth(0).fill('3'); ok.click(); dlg.wait_for(state='detached'); pg.wait_for_timeout(400)
    check('only the extras are sent', calls(pg, 'admin_plan_extra_set') == [{'p_profile': 'p1', 'p_businesses': 3, 'p_team_places': 2}] and len(calls(pg, 'admin_plan_set')) == 1, calls(pg, 'admin_plan_extra_set'))
    box(pg, 'p1').locator('button').click()
    away = dlg.get_by_role('button', name='Take this plan away', exact=True)
    check('Take this plan away is last, under Cancel and Change it, the full width', away.count() == 1 and dlg.evaluate(
        """d => { const a = d.querySelector('.planaway .btn').getBoundingClientRect(), b = d.querySelector('.btns').getBoundingClientRect(), f = d.querySelector('form').getBoundingClientRect(),
                   last = [...d.querySelectorAll('button')].pop();
               return a.top > b.bottom && a.height >= 44 && a.width > f.width * 0.8 && last === d.querySelector('.planaway .btn'); }"""))
    pg.evaluate("window.__rpcFailIf = f => f === 'admin_plan_set'"); away.click(); pg.wait_for_timeout(300)
    check('taking it away fails: said in the pop-up, which stays', dlg.locator('[role=alert]').is_visible() and away.is_enabled())
    pg.evaluate('window.__rpcFailIf = null'); away.click(); dlg.wait_for(state='detached'); pg.wait_for_timeout(400)
    check('taking a plan away: one press, no second question', calls(pg, 'admin_plan_set')[-1] == {'p_profile': 'p1', 'p_plan': None, 'p_until': None} and words(pg, 'p1') == 'Plan Change +3 businesses, +2 team places', words(pg, 'p1'))
    # a slow answer: the pop-up waits for it, so Cancel and Change it do nothing meanwhile
    pg.evaluate("window.__rpcSlow = {admin_plan_set: 700}")
    before = len(calls(pg, 'admin_plan_set'))
    box(pg, 'p2').locator('button').click(); choose('tier1'); away.click()
    dlg.get_by_role('button', name='Cancel').click(); ok.click(force=True); pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    check('while it is being taken away the pop-up stays', dlg.is_visible())
    dlg.wait_for(state='detached'); pg.wait_for_timeout(400); pg.evaluate('window.__rpcSlow = null')
    check('a slow take away: one call, the row follows, Saved', calls(pg, 'admin_plan_set')[before:] == [{'p_profile': 'p2', 'p_plan': None, 'p_until': None}]
          and words(pg, 'p2') == 'Plan Change' and 'Saved' in pg.locator('.flash').first.inner_text(), (calls(pg, 'admin_plan_set')[before:], words(pg, 'p2')))
    # both at once, the second failing: said in the pop-up, and the first isn't sent again
    pg.evaluate("window.__rpcFailIf = f => f === 'admin_plan_extra_set'")
    box(pg, 'p4').locator('button').click(); choose('team'); nums.nth(1).fill('1'); ok.click(); pg.wait_for_timeout(300)
    check('a save that fails is said in the pop-up', dlg.locator('[role=alert]').is_visible())
    pg.evaluate('window.__rpcFailIf = null'); ok.click(); dlg.wait_for(state='detached'); pg.wait_for_timeout(400)
    check('tried again, only what’s left is sent', len([c for c in calls(pg, 'admin_plan_set') if c['p_profile'] == 'p4']) == 1 and words(pg, 'p4') == 'Plan Business · No cost Change +1 team place', words(pg, 'p4'))
    n = len(calls(pg, 'admin_plan_set'))
    box(pg, 'p7').locator('button').click(); choose('free'); dlg.get_by_role('button', name='Cancel').click(); pg.wait_for_timeout(200)
    check('Cancel sends nothing', dlg.count() == 0 and len(calls(pg, 'admin_plan_set')) == n)
    ctx.close()

    # 3. the plans can't be read
    ctx, pg = open_page('#/admin/roles', PLANS, init="window.__rpcFailIf = f => f === 'admin_plans';")
    pg.wait_for_timeout(1500)
    check('no plans: every name and role still there, an error said, no Change', pg.locator('.roleslist > li').count() == len(PEOPLE) and pg.locator('.flash').count() >= 1
          and pg.locator('.planbox button').count() == 0 and pg.locator('.roleslist .chip').count() > 0)
    ctx.close()

    # 4. Settings
    uid = base['session']['user']['id']
    def settings(plans=(), init=''):
        ctx, pg = open_page('#/settings', plans, admin=False, init=init, wait='.settings .setrow')
        pg.wait_for_timeout(900)
        out = [tidy(x) for x in pg.locator('.settings .setrow').all_inner_texts()], pg.locator('#setplan').count(), pg.inner_text('.settings'), len(calls(pg, 'my_plan'))
        errors = pg.locator('.flash').count(); ctx.close()
        return out + (errors,)
    rows, n, plain, asked, flashes = settings()
    check('Settings: nothing for a member with no plan', n == 0 and asked == 1 and 'plan' not in plain.lower() and not flashes, plain[:200])
    for name, plans, first in (('a plan', [plan(uid, 'tier1')], 'Your plan Connector · No cost'),
                               ('a plan that ends', [plan(uid, 'tier2', until='2099-03-05T12:00:00Z')], 'Your plan Organizer · No cost It’s free until 6 March 2099.'),
                               ('Instigator', [plan(uid, 'tier3')], 'Your plan Instigator · No cost')):
        got, n, text, *_ = settings(plans)
        check('Settings: ' + name + ', first under Account', n == 1 and got[0].lower() == first.lower() and got[1:] == rows, got)
    got, *_ = settings([plan(uid, 'tier1', until='2026-12-30T12:00:00Z')], CLOCK)
    check('Settings: an end this year has no year', got[0].lower().endswith('it’s free until 31 december.'), got[0])
    for name, plans, init in (('someone else’s plan', [plan('p1', 'tier1')], ''), ('a plan that has ended', [plan(uid, 'tier1', until='2026-01-05T12:00:00Z')], ''),
                              ('a plan taken off', [plan(uid, 'tier1'), plan(uid, None)], ''),
                              ('my_plan fails', [plan(uid, 'tier1')], "window.__rpcFailIf = f => f === 'my_plan';"),
                              ('my_plan never answers', [plan(uid, 'tier1')], "window.__rpcHang = {my_plan: true};"),
                              ('no such function yet', [plan(uid, 'tier1')], "window.__rpcError = {my_plan: {code: 'PGRST202', message: 'Could not find the function'}};")):
        got, n, text, asked, flashes = settings(plans, init)
        check('Settings: ' + name + ', the page as it was', n == 0 and text == plain and asked >= 1 and not flashes, got)
    # an answer that comes after the page is drawn
    got, n, *_ = settings([plan(uid, 'tier1')], 'window.__rpcSlow = {my_plan: 300};')
    check('Settings: a slow answer still goes in first', n == 1 and got[1:] == rows, got)
    b.close()
print('errors:', errs)
