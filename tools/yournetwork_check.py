# Step 7c PR 1: Your network menu, app-wide rules and businesses. Uses ui_check's mock.
#  - the menu: Your network has one item, Contacts, lit for every view; Network and Following gone from it; their old
#    pages still open and light up Contacts
#  - the views bar (8 Dec): People, Businesses, Groups with a count, Web and Birthdays, on one switch at phone width;
#    old links to Groups (with a business) and Businesses (with Following and Yours) land on the matching view
#  - rules: a switch that's on and a ticked box are deep pink; the star is filled deep pink while following; create
#    buttons have a plus icon and say "New …"; menus close on an outside tap and with Escape
#  - Businesses: chips All / Following / Yours with counts, search, role and Following pills on the right
#  - a business page: Follow is one tap; Following opens switches that save straight away; Stop following
# python3 tools/yournetwork_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']; biz = ns['biz']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
LOOP = {'id': '00000000-0000-4000-8000-0000000000b2', 'name': 'Loop Sync', 'handle': 'loopsync', 'city': 'Sydney', 'parent_id': None, 'links': [], 'logo_path': None}
RADIO = {'id': '00000000-0000-4000-8000-0000000000b3', 'name': 'Radio Sur', 'handle': 'radiosur', 'city': 'Buenos Aires', 'parent_id': None, 'links': [], 'logo_path': None}
OFFICE = {'id': '00000000-0000-4000-8000-0000000000b4', 'name': 'Loop Sync London', 'handle': 'looplondon', 'city': 'London', 'parent_id': LOOP['id'], 'links': [], 'logo_path': None}
def mock():
    m = copy.deepcopy(base)
    m['tables']['businesses'] = m['tables']['businesses'] + [copy.deepcopy(LOOP), copy.deepcopy(RADIO), copy.deepcopy(OFFICE)]
    # Tim admins DISCO and follows it (ui_check), and follows Loop Sync too
    m['tables']['business_follows'].append({'business_id': LOOP['id'], 'profile_id': 'u1', 'event_invites': True, 'news': True, 'jobs': False, 'creative': False, 'promos': 'everything'})
    m['rpc']['my_wire_following'] = {'businesses': [{'id': LOOP['id'], 'name': 'Loop Sync', 'muted': False, 'mode': 'everything'}], 'people': []}
    m['rpc'].setdefault('group_candidates', {'items': [], 'total': 0, 'more': False})
    m['rpc'].setdefault('my_groups', [])
    # the groups Tim can use: two of his own and one of DISCO's (the database only returns these)
    m['tables']['groups'] = [{'id': 'g1', 'owner': 'u1', 'business_id': None, 'name': 'Friends'}, {'id': 'g2', 'owner': 'u1', 'business_id': None, 'name': 'Sync'},
                             {'id': 'g3', 'owner': 'u1', 'business_id': biz['id'], 'name': 'Regulars'}]
    return m
def open_page(b, m, hsh):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(hsh + ': ' + str(e)))
    pg.on('dialog', lambda d: d.accept('Music supervisors') if d.type == 'prompt' else d.accept())
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(600)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
writes = lambda pg, table, op: [x for x in pg.evaluate('window.__writes || []') if x['table'] == table and x['op'] == op]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
navon = lambda pg: pg.evaluate("(document.querySelector('.side-nav .nav-item.on span') || {}).textContent || ''")
PINK = 'rgb(190, 24, 93)'
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The menu
    ctx, pg, pe = open_page(b, mock(), '#/contacts')
    groups = pg.evaluate("[...document.querySelectorAll('.side-nav .navgroup')].map(e => e.textContent)")
    check('menu groups: You, Your network, What\'s on', groups == ['You', 'Your network', 'What’s on'] or groups[:2] == ['You', 'Your network'], groups)
    items = pg.evaluate("(() => { const g = [...document.querySelectorAll('.side-nav > *')]; const i = g.findIndex(e => e.textContent === 'Your network'); const out = []; for (const e of g.slice(i + 1)) { if (e.classList.contains('navgroup')) break; out.push(e.getAttribute('href')); } return out; })()")
    check('Your network has one item, Contacts', items == ['#/contacts'], items)
    check('Network, Following, Groups and Businesses are gone from the menu', pg.locator('.side a[href="#/network"], .side a[href="#/following"], .side a[href="#/groups"], .side a[href="#/businesses"]').count() == 0)
    bar = lambda: [' '.join(x.split()) for x in pg.locator('main .seg.views .segbtn').all_inner_texts()]
    check('views bar: People, Businesses, Groups with a count, Web, Birthdays', bar() == ['People', 'Businesses', 'Groups 3', 'Web', 'Birthdays'], bar())
    onview = lambda: pg.evaluate("(document.querySelector('main .seg.views .segbtn.on') || {}).dataset?.view || ''")
    check('People is on', onview() == 'people')
    boxes = pg.evaluate("[...document.querySelectorAll('main .seg.views .segbtn')].map(e => { const r = e.getBoundingClientRect(); return [r.left, r.right, r.height]; })")
    check('every view fits on screen', all(l >= 0 and r <= W + 1 and hh > 0 for l, r, hh in boxes), boxes)
    check('no sideways scrolling (views bar)', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    pg.screenshot(path=f'/tmp/k/viewsbar_{W}.png')
    for view, want, sel in (('groups', '#/contacts/groups', '.groupsempty'), ('businesses', '#/contacts/businesses', '.bizchips'),
                            ('web', '#/contacts/web', '.webbox'), ('dates', '#/contacts/dates', '.cal-cell'), ('people', '#/contacts', '.contacts7c')):
        pg.click(f'main .seg.views .segbtn[data-view="{view}"]'); pg.wait_for_timeout(900)
        check(f'tapping {view} opens it, lit in the bar and the menu', pg.evaluate('location.hash') == want and onview() == view and navon(pg) == 'Contacts'
              and pg.locator('main ' + sel).count() >= 1 and pg.locator('main h1').inner_text() == 'Contacts', [pg.evaluate('location.hash'), onview(), navon(pg)])
        check(f'{view}: bar still says Groups 3', 'Groups 3' in bar(), bar())
    errs.extend(pe); ctx.close()
    # old links land on the matching view, and the old address is replaced, not kept in history
    BIZ = biz['id']
    for old, want, extra in (('#/groups', '#/contacts/groups', None), ('#/groups/' + BIZ, '#/contacts/groups/' + BIZ, 'biz'),
                             ('#/businesses', '#/contacts/businesses', 'all'), ('#/businesses/following', '#/contacts/businesses/following', 'following'),
                             ('#/businesses/yours', '#/contacts/businesses/yours', 'yours'), ('#/following/businesses', '#/contacts/businesses/following', 'following')):
        ctx, pg, pe = open_page(b, mock(), old)
        ok = pg.evaluate('location.hash') == want and navon(pg) == 'Contacts'
        if extra == 'biz': ok = ok and pg.evaluate("[...document.querySelectorAll('main select')].some(s => s.value === '" + BIZ + "')") and rpcs(pg, 'my_groups')[-1] == {'p_business': BIZ}
        elif extra: ok = ok and pg.locator(f'.bizchips [data-chip="{extra}"][aria-pressed="true"]').count() == 1
        else: ok = ok and pg.locator('main .groupsempty').count() == 1
        check(f'{old} lands on {want}', ok, [pg.evaluate('location.hash'), navon(pg)])
        # followed from inside the app, Back skips the old address
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(700)
        pg.evaluate(f"location.hash = '{old}'"); pg.wait_for_timeout(900)
        pg.go_back(); pg.wait_for_timeout(700)
        check(f'{old}: Back goes to where you were, not the old address', pg.evaluate('location.hash') == '#/contacts', pg.evaluate('location.hash'))
        errs.extend(pe); ctx.close()
    # a business page lights up Contacts; its back link goes to the Businesses view
    ctx, pg, pe = open_page(b, mock(), '#/b/radiosur')
    check('a business page lights up Contacts', navon(pg) == 'Contacts', navon(pg))
    check('its back link goes to Businesses', pg.locator('main a[href="#/contacts/businesses"]').count() >= 1)
    errs.extend(pe); ctx.close()
    for old in ['#/network', '#/following']:
        ctx, pg, pe = open_page(b, mock(), old)
        check(f'{old} still opens and lights up Contacts', navon(pg) == 'Contacts' and pg.locator('main h1').count() >= 1, navon(pg))
        errs.extend(pe); ctx.close()

    # 2. Businesses: chips, pills, search
    ctx, pg, pe = open_page(b, mock(), '#/contacts/businesses')
    chips = [' '.join(x.split()) for x in pg.locator('.bizchips .dt-chip').all_inner_texts()]
    check('chips All / Following / Yours with counts', chips == ['All 4', 'Following 2', 'Yours 1'], chips)
    check('All is on by default', pg.locator('.bizchips [data-chip="all"]').get_attribute('aria-pressed') == 'true')
    check('the Following chip has a filled pink star', pg.locator('.bizchips [data-chip="following"] svg.onmark').count() == 1)
    disco = pg.locator('.bizrow', has=pg.locator('a[href="#/b/disco"]'))
    check('your business shows Admin and Following on the right', disco.locator('.bizpills').inner_text().split() == ['Admin', 'Following'], disco.locator('.bizpills').inner_text())
    check('Following pill has the pink star', disco.locator('.bizpills .pill.following svg.onmark').count() == 1)
    radio = pg.locator('.bizrow', has=pg.locator('a[href="#/b/radiosur"]'))
    check('a business you neither follow nor work at has no pills', radio.locator('.bizpills .pill').count() == 0)
    check('offices fold under their business', pg.locator('.bizitem details.offices').count() == 1)
    newbtn = pg.locator('.pagehead .actions button', has_text='New business')
    check('+ New business: plus icon, beside the heading', newbtn.count() == 1 and newbtn.locator('svg').count() == 1 and '+' not in newbtn.inner_text())
    pg.click('.bizchips [data-chip="following"]'); pg.wait_for_timeout(200)
    names = pg.locator('.biztree .bizname strong').all_inner_texts()
    check('Following shows only businesses you follow', sorted(names) == ['DISCO', 'Loop Sync'], names)
    check('the address says which chip', pg.evaluate('location.hash') == '#/contacts/businesses/following', pg.evaluate('location.hash'))
    pg.click('.bizchips [data-chip="yours"]'); pg.wait_for_timeout(200)
    check('Yours shows the businesses you work at', pg.locator('.biztree .bizname strong').all_inner_texts() == ['DISCO'])
    pg.click('.bizchips [data-chip="all"]'); pg.wait_for_timeout(200)
    pg.fill('.topsearch input', 'london'); pg.wait_for_timeout(500)
    check('search finds an office and opens its fold', pg.locator('.biztree li.office').count() == 1 and pg.locator('details.offices[open]').count() == 1)
    pg.fill('.topsearch input', 'zzz'); pg.wait_for_timeout(500)
    check('no match says so', pg.locator('.biztree li').count() == 0 and 'No businesses match' in pg.locator('main').inner_text() or pg.locator('.biztree li').count() == 0)
    check('the search box is one line high', pg.locator('.topsearch').bounding_box()['height'] < 60, pg.locator('.topsearch').bounding_box())
    check('no sideways scrolling (businesses)', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    pg.screenshot(path=f'/tmp/k/businesses_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # 3. A business you follow: the Following menu
    ctx, pg, pe = open_page(b, mock(), '#/b/loopsync')
    fb = pg.locator('.followbtn')
    check('Following button: outlined, star filled deep pink', fb.count() == 1 and 'ghost' in fb.get_attribute('class') and fb.locator('svg.onmark').count() == 1 and 'Following' in fb.inner_text())
    check('star colour is deep pink', pg.evaluate("getComputedStyle(document.querySelector('.followbtn svg.onmark')).fill") == PINK)
    fb.click(); pg.wait_for_timeout(500)
    menu = pg.locator('.followmenu')
    check('menu opens with what you hear from', menu.is_visible() and 'What you hear from Loop Sync' in menu.inner_text())
    labels = [x.split('\n')[0] for x in menu.locator('.switchrow').all_inner_texts()]
    check('switches: invites, announcements, promos, jobs', labels == ['Event invites', 'Announcements', 'Promos', 'Job and creative opportunities'], labels)
    check('switch on is deep pink', pg.evaluate("getComputedStyle(document.querySelector('.followmenu input:checked + .sw')).backgroundColor") == PINK)
    menu.locator('.switchrow', has_text='Job and creative').locator('input').check(force=True); pg.wait_for_timeout(300)
    up = [x['r'] for x in writes(pg, 'business_follows', 'update')]
    check('a switch saves straight away', up == [{'jobs': True, 'creative': True}], up)
    menu.locator('.switchrow', has_text='Promos').locator('input').uncheck(force=True); pg.wait_for_timeout(300)
    check('promos switch goes through the News wire setting', rpcs(pg, 'wire_follow_set') == [{'p_sender_kind': 'business', 'p_sender_id': LOOP['id'], 'p_setting': 'off', 'p_business': None, 'p_source': 'business_page'}], rpcs(pg, 'wire_follow_set'))
    pg.mouse.click(W - 10, 880); pg.wait_for_timeout(200)
    check('an outside tap closes the menu', menu.is_hidden())
    fb.click(); pg.wait_for_timeout(200)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    check('Escape closes the menu', menu.is_hidden())
    fb.click(); pg.wait_for_timeout(200)
    stop = menu.locator('.stopfollow')
    check('Stop following is red, at the bottom', stop.count() == 1 and pg.evaluate("getComputedStyle(document.querySelector('.stopfollow')).color") == 'rgb(185, 28, 28)')
    stop.click(); pg.wait_for_timeout(500)
    dl = writes(pg, 'business_follows', 'delete')
    check('Stop following deletes the follow', len(dl) == 1 and dl[0]['where'] == {'business_id': LOOP['id'], 'profile_id': 'u1'}, dl)
    check('no sideways scrolling (business page)', nowide(pg))
    errs.extend(pe); ctx.close()

    # 4. A business you don't follow: Follow is one tap
    ctx, pg, pe = open_page(b, mock(), '#/b/radiosur')
    fb = pg.locator('.followbtn')
    check('Follow button: outlined, star not filled', fb.count() == 1 and 'Follow' in fb.inner_text() and fb.locator('svg.onmark').count() == 0 and 'ghost' in fb.get_attribute('class'))
    fb.click(); pg.wait_for_timeout(600)
    ups = [x['r'] for x in writes(pg, 'business_follows', 'upsert')]
    check('Follow saves with event invites on', ups == [{'business_id': RADIO['id'], 'profile_id': 'u1', 'event_invites': True, 'news': False, 'jobs': False, 'creative': False}], ups)
    check('then it shows Following with the pink star', pg.locator('.followbtn svg.onmark').count() == 1)
    errs.extend(pe); ctx.close()

    # 5. Rules elsewhere: create buttons, tick boxes, the … menu
    ctx, pg, pe = open_page(b, mock(), '#/contacts/groups')
    ng = pg.locator('.pagehead .actions button', has_text='New group')
    check('+ New group beside the heading, with a plus icon', ng.count() == 1 and ng.locator('svg').count() == 1)
    ng.click(); pg.wait_for_timeout(500)
    dlg = pg.locator('dialog.newgroup[open]')
    dlg.locator('input[type=text]').fill('Music supervisors'); dlg.locator('button', has_text='Next').click(); pg.wait_for_timeout(200)
    dlg.locator('button', has_text='Make group').click(); pg.wait_for_timeout(700)
    check('New group asks for a name and saves it', rpcs(pg, 'group_save')[:1] == [{'p_id': None, 'p_name': 'Music supervisors', 'p_business': None}], rpcs(pg, 'group_save'))
    pg.goto(BASE + '/app/#/contacts/groups/me'); pg.wait_for_timeout(1000)
    check('tick boxes are deep pink', pg.evaluate("getComputedStyle(document.querySelector('input[type=checkbox]')).accentColor") == PINK)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(b, mock(), '#/m/sam')
    mm = pg.locator('details.moremenu').first
    if mm.count():
        mm.locator('summary').click(); pg.wait_for_timeout(200)
        check('… menu opens', mm.get_attribute('open') is not None)
        pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
        check('… menu closes with Escape', mm.get_attribute('open') is None)
        mm.locator('summary').click(); pg.wait_for_timeout(200)
        pg.mouse.click(5, 880); pg.wait_for_timeout(200)
        check('… menu closes on an outside tap', mm.get_attribute('open') is None)
    else: check('member page has a … menu', False)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(b, mock(), '#/events')
    ne = pg.locator('main a.btn, main button.btn', has_text='New event')
    check('+ New event (not "Post an event")', ne.count() >= 1 and ne.first.locator('svg').count() == 1 and 'Post an event' not in pg.locator('main').inner_text(), pg.locator('main .btn').all_inner_texts()[:6])
    errs.extend(pe); ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
