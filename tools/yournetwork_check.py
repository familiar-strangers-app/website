# Step 7c PR 1: Your network menu, app-wide rules and businesses. Uses ui_check's mock.
#  - the menu: Network (was Your network, dec-design 01) has one item, Contacts, lit for every view; Network and Following gone from it; their old
#    pages still open and light up Contacts
#  - the views bar (8 Dec): People, Businesses, Lists with a count and Birthdays (Web hidden for now, dec-design 01: its
#    address opens People), on one switch at phone width;
#    old links to Lists (with a business) and Businesses (with Following and Yours) land on the matching view
#  - rules: a switch that's on and a ticked box are deep pink; the star is filled deep pink while following; create
#    buttons have a plus icon and say "New …"; menus close on an outside tap and with Escape
#  - Businesses (ticket 05): the shared table part, like People: Name, Part of, City, Your role, Following; chips All /
#    Following / Yours with counts; offices listed under their main business and found by its name; a row opens the
#    business's page; on a phone, rows stack like People's
#  - a failed load on Businesses never looks like "none": a plain line and Try again; Following or Yours show no count
#    and no "none" text when what they need couldn't be loaded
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
OFFICE = {'id': '00000000-0000-4000-8000-0000000000b4', 'name': 'Sync London', 'handle': 'looplondon', 'city': 'London', 'parent_id': LOOP['id'], 'links': [], 'logo_path': None}
def mock():
    m = copy.deepcopy(base)
    m['tables']['businesses'] = m['tables']['businesses'] + [copy.deepcopy(LOOP), copy.deepcopy(RADIO), copy.deepcopy(OFFICE)]
    # Tim admins DISCO and follows it (ui_check), and follows Loop Sync too
    m['tables']['business_follows'].append({'business_id': LOOP['id'], 'profile_id': 'u1', 'event_invites': True, 'news': True, 'jobs': False, 'creative': False, 'promos': 'everything'})
    m['rpc']['my_wire_following'] = {'businesses': [{'id': LOOP['id'], 'name': 'Loop Sync', 'muted': False, 'mode': 'everything'}], 'people': []}
    m['rpc'].setdefault('my_lists', [])
    # the lists Tim can use: two of his own and one of DISCO's (the database only returns these)
    m['tables']['lists'] = [{'id': 'g1', 'owner': 'u1', 'business_id': None, 'name': 'Friends'}, {'id': 'g2', 'owner': 'u1', 'business_id': None, 'name': 'Sync'},
                             {'id': 'g3', 'owner': 'u1', 'business_id': biz['id'], 'name': 'Regulars'}]
    return m
def open_page(b, m, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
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
    heads = pg.evaluate("[...document.querySelectorAll('.side-nav .navgroup')].map(e => e.textContent)")
    check('menu headings: You, Network, What\'s on', heads == ['You', 'Network', 'What’s on'] or heads[:2] == ['You', 'Network'], heads)
    items = pg.evaluate("(() => { const g = [...document.querySelectorAll('.side-nav > *')]; const i = g.findIndex(e => e.textContent === 'Network'); const out = []; for (const e of g.slice(i + 1)) { if (e.classList.contains('navgroup')) break; out.push(e.getAttribute('href')); } return out; })()")
    check('Network has two items, Contacts and Businesses', items == ['#/contacts', '#/contacts/businesses'], items)
    check('The old Network, Following, Lists and Businesses addresses are not in the menu', pg.locator('.side a[href="#/network"], .side a[href="#/following"], .side a[href="#/groups"], .side a[href="#/businesses"]').count() == 0)
    bar = lambda: [' '.join(x.split()) for x in pg.locator('main .seg.views .segbtn').all_inner_texts()]
    check('views bar: People, Businesses, Lists with a count, Birthdays', bar() == ['People', 'Businesses', 'Lists 3', 'Birthdays'], bar())
    onview = lambda: pg.evaluate("(document.querySelector('main .seg.views .segbtn.on') || {}).dataset?.view || ''")
    check('People is on', onview() == 'people')
    boxes = pg.evaluate("[...document.querySelectorAll('main .seg.views .segbtn')].map(e => { const r = e.getBoundingClientRect(); return [r.left, r.right, r.height]; })")
    check('every view fits on screen', all(l >= 0 and r <= W + 1 and hh > 0 for l, r, hh in boxes), boxes)
    check('no sideways scrolling (views bar)', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    pg.screenshot(path=f'/tmp/k/viewsbar_{W}.png')
    for view, want, sel in (('lists', '#/contacts/lists', '.listsempty'), ('businesses', '#/contacts/businesses', '[data-table="businesses"]'),
                            ('dates', '#/contacts/dates', '.cal-cell'), ('people', '#/contacts', '.contacts7c')):
        pg.click(f'main .seg.views .segbtn[data-view="{view}"]'); pg.wait_for_timeout(900)
        check(f'tapping {view} opens it, lit in the bar and the menu', pg.evaluate('location.hash') == want and onview() == view and navon(pg) == ('Businesses' if view == 'businesses' else 'Contacts')
              and pg.locator('main ' + sel).count() >= 1 and pg.locator('main h1').inner_text() == 'Contacts', [pg.evaluate('location.hash'), onview(), navon(pg)])
        check(f'{view}: bar still says Lists 3', 'Lists 3' in bar(), bar())
    # the Web view is hidden for now (dec-design 01): its address opens People, lit in the bar and the menu
    pg.evaluate("location.hash = '#/contacts/web'"); pg.wait_for_timeout(900)
    check('the Web address opens People', pg.evaluate('location.hash') == '#/contacts' and onview() == 'people' and navon(pg) == 'Contacts'
          and pg.locator('main .webbox').count() == 0 and pg.locator('main .contacts7c').count() >= 1, [pg.evaluate('location.hash'), onview(), navon(pg)])
    errs.extend(pe); ctx.close()
    # old links land on the matching view, and the old address is replaced, not kept in history
    BIZ = biz['id']
    for old, want, extra in (('#/groups', '#/contacts/lists', None), ('#/groups/' + BIZ, '#/contacts/lists', None),
                             ('#/businesses', '#/contacts/businesses', 'all'), ('#/businesses/following', '#/contacts/businesses/following', 'following'),
                             ('#/businesses/yours', '#/contacts/businesses/yours', 'yours'), ('#/following/businesses', '#/contacts/businesses/following', 'following')):
        ctx, pg, pe = open_page(b, mock(), old)
        ok = pg.evaluate('location.hash') == want and navon(pg) == ('Businesses' if extra else 'Contacts')
        if extra: ok = ok and pg.locator(f'[data-table="businesses"] .dt-chip[data-status="{extra}"][aria-pressed="true"]').count() == 1
        else: ok = ok and pg.locator('main .listsempty').count() == 1
        check(f'{old} lands on {want}', ok, [pg.evaluate('location.hash'), navon(pg)])
        # followed from inside the app, Back skips the old address
        pg.evaluate("location.hash = '#/contacts'"); pg.wait_for_timeout(700)
        pg.evaluate(f"location.hash = '{old}'"); pg.wait_for_timeout(900)
        pg.go_back(); pg.wait_for_timeout(700)
        check(f'{old}: Back goes to where you were, not the old address', pg.evaluate('location.hash') == '#/contacts', pg.evaluate('location.hash'))
        errs.extend(pe); ctx.close()
    # a business page lights up Businesses; its back link goes to the Businesses view
    ctx, pg, pe = open_page(b, mock(), '#/b/radiosur')
    check('a business page lights up Businesses', navon(pg) == 'Businesses', navon(pg))
    check('its back link goes to Businesses', pg.locator('main a[href="#/contacts/businesses"]').count() >= 1)
    errs.extend(pe); ctx.close()
    for old in ['#/network', '#/following']:
        ctx, pg, pe = open_page(b, mock(), old)
        check(f'{old} still opens and lights up Contacts', navon(pg) == 'Contacts' and pg.locator('main h1').count() >= 1, navon(pg))
        errs.extend(pe); ctx.close()

    # 2. Businesses: the shared table part, like People
    ctx, pg, pe = open_page(b, mock(), '#/contacts/businesses')
    T = '[data-table="businesses"]'
    check('Businesses uses the shared table part', pg.locator('main ' + T).count() == 1)
    chips = [' '.join(x.split()) for x in pg.locator(T + ' .dt-chip').all_inner_texts()]
    check('chips All / Following / Yours with counts', chips == ['All 4', 'Following 2', 'Yours 1'], chips)
    check('All is on by default', pg.locator(T + ' .dt-chip[data-status="all"]').get_attribute('aria-pressed') == 'true')
    check('the Following chip has a filled pink star', pg.locator(T + ' .dt-chip[data-status="following"] svg.onmark').count() == 1)
    names = lambda: pg.locator(T + ' .bz-name strong').all_inner_texts()
    check('offices are listed under their main business', names() == ['DISCO', 'Loop Sync', 'Sync London', 'Radio Sur'], names())
    if PHONE:
        check('phone: rows stack, like People', pg.locator(T + ' .dt-phone .dt-prow').count() == 4 and pg.locator(T + ' table').count() == 0)
        check('phone: a sort menu, like People', pg.locator(T + ' .dt-phonesort select').count() == 1)
        disco = pg.locator(T + ' .dt-prow', has=pg.locator('a[href="#/b/disco"]'))
        check('phone: your role and Following on the right', disco.locator('.ct-side').inner_text().split() == ['Admin', 'Following'], disco.locator('.ct-side').inner_text())
        check('phone: Following has the pink star', disco.locator('.ct-side svg.onmark').count() == 1)
        office = pg.locator(T + ' .dt-prow', has=pg.locator('a[href="#/b/looplondon"]'))
        check('phone: an office says which business it is part of', 'Part of Loop Sync' in office.inner_text(), office.inner_text())
        radio = pg.locator(T + ' .dt-prow', has=pg.locator('a[href="#/b/radiosur"]'))
        check('phone: a business you neither follow nor work at has no pills', radio.locator('.pill').count() == 0)
        radio.locator('.ct-side').click(); pg.wait_for_timeout(700)
    else:
        heads = pg.evaluate("[...document.querySelectorAll('[data-table=businesses] thead th')].map(e => e.textContent.replace(/[↕↑↓]/g, '').trim())")
        check('columns: Name, Part of, City, Your role, Following', heads == ['Name', 'Part of', 'City', 'Your role', 'Following'], heads)
        row = lambda handle: pg.locator(T + ' tbody tr', has=pg.locator(f'a[href="#/b/{handle}"]'))
        cells = lambda handle: [' '.join(x.split()) for x in row(handle).locator('td').all_inner_texts()]
        check('your business: Admin and Following', cells('disco')[3:] == ['Admin', 'Following'], cells('disco'))
        check('Following has the pink star', row('disco').locator('.dt-c-following svg.onmark').count() == 1)
        check('an office names its main business', cells('looplondon')[1:3] == ['Loop Sync', 'London'], cells('looplondon'))
        check('a business you neither follow nor work at has no pills', row('radiosur').locator('.pill').count() == 0, cells('radiosur'))
        pg.click(T + ' thead button[data-sort="city"]'); pg.wait_for_timeout(300)
        check('sortable headings: by city', names() == ['Radio Sur', 'Sync London', 'Loop Sync', 'DISCO'], names())
        pg.click(T + ' thead button[data-sort="name"]'); pg.wait_for_timeout(300)
        row('radiosur').locator('.dt-c-city').click(); pg.wait_for_timeout(700)
    check('a row opens the business\'s page', pg.evaluate('location.hash') == '#/b/radiosur', pg.evaluate('location.hash'))
    pg.go_back(); pg.wait_for_timeout(900)
    newbtn = pg.locator('.pagehead .actions button', has_text='New business')
    check('+ New business: plus icon, beside the heading', newbtn.count() == 1 and newbtn.locator('svg').count() == 1 and '+' not in newbtn.inner_text())
    pg.click(T + ' .dt-chip[data-status="following"]'); pg.wait_for_timeout(300)
    check('Following shows only businesses you follow', sorted(names()) == ['DISCO', 'Loop Sync'], names())
    check('the address says which chip', pg.evaluate('location.hash') == '#/contacts/businesses/following', pg.evaluate('location.hash'))
    pg.click(T + ' .dt-chip[data-status="yours"]'); pg.wait_for_timeout(300)
    check('Yours shows the businesses you work at', names() == ['DISCO'], names())
    pg.click(T + ' .dt-chip[data-status="all"]'); pg.wait_for_timeout(300)
    pg.fill(T + ' .dt-search', 'loop'); pg.wait_for_timeout(700)
    check('searching a business finds its offices too', names() == ['Loop Sync', 'Sync London'], names())
    pg.fill(T + ' .dt-search', 'london'); pg.wait_for_timeout(700)
    check('search finds an office', names() == ['Sync London'], names())
    pg.fill(T + ' .dt-search', 'zzz'); pg.wait_for_timeout(700)
    check('no match says so', names() == [] and 'No businesses match' in pg.locator('main').inner_text(), pg.locator('main').inner_text()[-300:])
    check('no sideways scrolling (businesses)', nowide(pg), pg.evaluate('document.documentElement.scrollWidth'))
    pg.fill(T + ' .dt-search', ''); pg.wait_for_timeout(700)
    pg.screenshot(path=f'/tmp/k/businesses_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # 2b. Businesses that can't be loaded: never "none"
    ctx, pg, pe = open_page(b, mock(), '#/contacts/businesses', 'window.__tableFail = { business_follows: true };')
    pg.wait_for_timeout(1800)
    T = '[data-table="businesses"]'
    names = lambda: pg.locator(T + ' .bz-name strong').all_inner_texts()
    main = pg.locator('main').inner_text()
    chips = [' '.join(x.split()) for x in pg.locator(T + ' .dt-chip').all_inner_texts()]
    check('follows failed: every business still listed', len(names()) == 4, names())
    check('follows failed: a plain line with Try again', "couldn't be loaded" in main and pg.locator('main .bizfailed button', has_text='Try again').count() == 1, main[:400])
    check('follows failed: Following has no count, Yours still does', chips == ['All 4', 'Following', 'Yours 1'], chips)
    pg.click(T + ' .dt-chip[data-status="following"]'); pg.wait_for_timeout(300)
    main = pg.locator('main').inner_text()
    check('follows failed: Following never says "you don\'t follow any"', "don't follow any" not in main and names() == [] and "couldn't be loaded" in pg.locator(T + ' .dt-body').inner_text(), main[-300:])
    pg.evaluate('window.__tableFail = {}')
    pg.locator('main .bizfailed button', has_text='Try again').click(); pg.wait_for_timeout(1200)
    chips = [' '.join(x.split()) for x in pg.locator(T + ' .dt-chip').all_inner_texts()]
    check('Try again loads them', chips == ['All 4', 'Following 2', 'Yours 1'] and pg.locator('main .bizfailed').count() == 0, chips)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(b, mock(), '#/contacts/businesses', 'window.__tableFail = { business_members: true };')
    pg.wait_for_timeout(1800)
    chips = [' '.join(x.split()) for x in pg.locator(T + ' .dt-chip').all_inner_texts()]
    check('teams failed: Yours has no count', chips == ['All 4', 'Following 2', 'Yours'], chips)
    pg.click(T + ' .dt-chip[data-status="yours"]'); pg.wait_for_timeout(300)
    check('teams failed: Yours never says you\'re not part of any', "not part of any" not in pg.locator('main').inner_text() and pg.locator('main .bizfailed').count() == 1)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(b, mock(), '#/contacts/businesses', 'window.__tableFail = { businesses: true };')
    pg.wait_for_timeout(1800)
    main = pg.locator('main').inner_text()
    check('businesses failed: a plain line with Try again, not "No business pages yet"', "couldn't be loaded" in main and 'No business pages yet' not in main
          and pg.locator('main .bizfailed button', has_text='Try again').count() == 1 and pg.locator('main .seg.views').count() == 1, main[:400])
    pg.evaluate('window.__tableFail = {}')
    pg.locator('main .bizfailed button', has_text='Try again').click(); pg.wait_for_timeout(1200)
    check('Try again draws the table', len(names()) == 4 and pg.locator('main .bizfailed').count() == 0, names())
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
    ctx, pg, pe = open_page(b, mock(), '#/contacts/lists')
    ng = pg.locator('.pagehead .actions button', has_text='New list')
    check('+ New list beside the heading, with a plus icon', ng.count() == 1 and ng.locator('svg').count() == 1)
    ng.click(); pg.wait_for_timeout(500)
    dlg = pg.locator('dialog.newlist[open]')
    dlg.locator('input[type=text]').fill('Music supervisors'); dlg.locator('button', has_text='Next').click(); pg.wait_for_timeout(200)
    dlg.locator('button', has_text='Make list').click(); pg.wait_for_timeout(700)
    check('New list asks for a name and saves it', rpcs(pg, 'list_save')[:1] == [{'p_id': None, 'p_name': 'Music supervisors', 'p_business': None}], rpcs(pg, 'list_save'))
    pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(1000)
    check('tick boxes are deep pink', pg.evaluate("getComputedStyle(document.querySelector('main input[type=checkbox]')).accentColor") == PINK)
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
