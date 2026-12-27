# Ticket 11: "+ New event" for everyone, and the same for a new promo.
#  - Events always shows "+ New event". One business you may post for: straight to its form. Several: an app dialog
#    asks which (only those you may post for). None: "Events are run by a business. Add yours first", with one button
#    to the make-a-business form; once it's made you land on the event form for it, not its dashboard
#  - a team member who isn't an admin anywhere is told an admin posts events, with no detour to add a business
#  - if your businesses can't be checked, it says so with Try again; never "add yours first"
#  - the detour survives a reload; it's cleared once used, when you leave without making a business or close the
#    form, when it's stale, someone else's or malformed, so it never takes over a later, unrelated business. It
#    belongs to one tab: another tab neither clears nor uses it
#  - New promo on the News wire does the same (any team member may write a promo)
# FS_TEST_PORT=<port> python3 tools/newevent_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, time
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ, B2, B3 = U(90), U(91), U(92)
PROMO = U(70)
NONE_EVENT = 'Events are run by a business. Add yours first'
NONE_PROMO = 'Promos are sent by a business. Add yours first'
HANDLE_INVALID = json.load(open('docs/app/i18n/en.json'))['profile.handle_invalid']
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def biz(i, name, handle): return {'id': i, 'name': name, 'handle': handle, 'city': 'Auckland', 'logo_path': None, 'parent_id': None, 'links': [], 'description': ''}
ALL = [biz(BIZ, 'Northside Records', 'northside'), biz(B2, 'Apple Club', 'appleclub'), biz(B3, 'Blue Room', 'blueroom')]
def mock(roles=()):
    # roles: (business index, role) pairs for u1
    members = [{'business_id': ALL[i]['id'], 'profile_id': 'u1', 'role': r} for i, r in roles]
    T = {'profiles': [me], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'businesses': [dict(x) for x in ALL],
         'business_members': members, 'business_follows': [], 'events': [], 'rsvps': [], 'event_organizers': [], 'my_log_events': [],
         'connections': [], 'offline_contacts': [], 'work_emails': [], 'lists': [], 'list_members': []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'business_follower_count': 0, 'business_boards': [],
                    'business_wire_summary': None, 'my_boards': {'mine': [], 'other': []}, 'wire_issue': {'week': '2026-12-07', 'cover': None, 'items': []},
                    'wire_promo_new': PROMO, 'wire_promo_edit': None, 'wire_my_promos': []}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh, init='', wait='main section'):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(wait, timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
stub = open('tools/stub-supabase.js').read()
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
hsh = lambda pg: pg.evaluate('location.hash')
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
dlg = lambda pg: pg.locator('dialog.appdialog[open]')
detour = lambda pg: pg.evaluate("sessionStorage.getItem('fs_after_biz')")
focused_on = lambda pg, loc: loc.evaluate('e => e === document.activeElement')
new_event = lambda pg: pg.locator('main .pagehead button', has_text='New event')
new_promo = lambda pg: pg.locator('main .wire button', has_text='New promo')
def make_biz(pg, name, handle):
    form = pg.locator('main .newpanel').first
    form.locator('input').nth(0).fill(name); form.locator('input').nth(1).fill(handle)
    form.locator('button.btn').click(); pg.wait_for_timeout(1500)
def on_event_form(pg, handle, name):
    main = pg.locator('main')
    return hsh(pg) == f'#/b/{handle}/new-event' and main.locator('h1', has_text='New event').count() == 1 and name in main.inner_text()

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. No business: told why, taken to add one, and brought back to the event form, even after a reload
    ctx, pg = open_page(b, mock(), '#/events')
    btn = new_event(pg)
    check('no business: Events shows "+ New event"', btn.count() == 1 and btn.is_visible(), pg.locator('main').inner_text()[:200])
    check('the old "posted from business pages" line is gone', 'posted from business pages' not in pg.locator('main').inner_text())
    btn.click(); pg.wait_for_timeout(700)
    d = dlg(pg)
    check('an app dialog says events are run by a business', d.count() == 1 and NONE_EVENT in d.inner_text(), d.inner_text() if d.count() else '')
    check('its one button adds a business', d.locator('button[type=submit]').inner_text().strip() == 'Add a business', d.inner_text() if d.count() else '')
    check('the page is no wider than the screen', nowide(pg))
    d.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel: closed, focus back on "+ New event", nothing remembered', dlg(pg).count() == 0 and focused_on(pg, btn) and detour(pg) is None, detour(pg))
    btn.click(); pg.wait_for_timeout(700); pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape: closed, focus back on "+ New event"', dlg(pg).count() == 0 and focused_on(pg, btn))
    btn.click(); pg.wait_for_timeout(700)
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1000)
    form = pg.locator('main .newpanel').first
    check('Add a business opens the make-a-business form', hsh(pg).startswith('#/contacts/businesses') and form.is_visible(), hsh(pg))
    check('and remembers where to come back to', detour(pg) is not None and json.loads(detour(pg)).get('kind') == 'event', detour(pg))
    check('the form says what happens next', 'new event' in form.inner_text().lower(), form.inner_text()[:300])
    pg.evaluate("history.replaceState(null, '', '#/contacts/businesses')")
    pg.reload(); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(1000)
    form = pg.locator('main .newpanel').first
    check('after a reload (at #/contacts/businesses) the form is still open', form.is_visible() and detour(pg) is not None, hsh(pg))
    make_biz(pg, 'The Midnight Band', 'midnightband')
    check('making it lands on the event form for it, not the dashboard', on_event_form(pg, 'midnightband', 'The Midnight Band'), [hsh(pg), pg.locator('main').inner_text()[:200]])
    check('the detour is cleared once used', detour(pg) is None, detour(pg))
    # a later, unrelated business goes to its dashboard as usual
    pg.goto(BASE + '/app/#/contacts/businesses/new'); pg.wait_for_timeout(1200)
    make_biz(pg, 'Second Thing', 'secondthing')
    check('a later business goes to its dashboard', hsh(pg) == '#/b/secondthing/manage', hsh(pg))
    ctx.close()

    # A handle that won't do (new-look 79): the box has no browser rule, so the form says it in our words and makes nothing
    ctx, pg = open_page(b, mock(), '#/contacts/businesses/new')
    form = pg.locator('main .newpanel').first
    form.locator('input').nth(0).press_sequentially('Some Label')
    pg.evaluate("window.__sent = 0; addEventListener('submit', () => { window.__sent++; }, true)")
    for bad in ('a', 'bad handle!'):
        box = form.locator('input').nth(1); box.fill(''); box.press_sequentially(bad)
        sent = pg.evaluate('window.__sent')
        form.locator('button.btn').click(); pg.wait_for_timeout(600)
        # words left from the try before are not an answer to this one: the form itself must have been sent
        check(f'the business form is sent with the handle {bad!r} (no browser rule stops it)', pg.evaluate('window.__sent') == sent + 1, pg.evaluate('window.__sent'))
        said = form.locator('p.error').inner_text()
        check(f'the business form refuses the handle {bad!r} in our words', said == HANDLE_INVALID, said)
        made = [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'businesses']
        check(f'and makes no business for {bad!r}', not made and form.is_visible(), made)
    pg.screenshot(path=f'/tmp/k/newbiz_wrong_handle{W}.png')
    make_biz(pg, 'Some Label', 'some_label')
    check('put right, the business is made', hsh(pg) == '#/b/some_label/manage', hsh(pg))
    ctx.close()

    # 2. Leaving without making a business drops the detour; stale or someone else's detours are ignored
    ctx, pg = open_page(b, mock(), '#/events')
    new_event(pg).click(); pg.wait_for_timeout(700); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1000)
    pg.evaluate("location.hash = '#/events'"); pg.wait_for_timeout(1000)
    check('leaving the form drops the detour', detour(pg) is None, detour(pg))
    pg.evaluate("location.hash = '#/contacts/businesses/new'"); pg.wait_for_timeout(1000)
    make_biz(pg, 'Plain One', 'plainone')
    check('so making one later goes to its dashboard', hsh(pg) == '#/b/plainone/manage', hsh(pg))
    ctx.close()
    for label, rec in (('stale', {'kind': 'event', 'who': 'u1', 'at': int(time.time() * 1000) - 3 * 3600 * 1000}),
                       ('someone else\'s', {'kind': 'event', 'who': 'u9', 'at': int(time.time() * 1000)})):
        ctx, pg = open_page(b, mock(), '#/contacts/businesses/new', init="sessionStorage.setItem('fs_after_biz', " + json.dumps(json.dumps(rec)) + ');')
        make_biz(pg, 'Old Plan', 'oldplan')
        check(f'a {label} detour is ignored', hsh(pg) == '#/b/oldplan/manage', hsh(pg))
        ctx.close()
    n_err = len(errs)
    ctx, pg = open_page(b, mock(), '#/contacts/businesses/new', init="sessionStorage.setItem('fs_after_biz', '{not json');")
    make_biz(pg, 'Odd Plan', 'oddplan')
    check('a malformed detour is ignored, without an error', hsh(pg) == '#/b/oddplan/manage' and len(errs) == n_err and detour(pg) is None, [hsh(pg), errs[n_err:]])
    ctx.close()

    # Closing the form with the "New business" toggle drops the detour
    ctx, pg = open_page(b, mock(), '#/events')
    new_event(pg).click(); pg.wait_for_timeout(700); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1000)
    pg.locator('main .pagehead button', has_text='New business').click(); pg.wait_for_timeout(300)
    check('closing the form with the toggle drops the detour', pg.locator('main .newpanel').first.is_hidden() and detour(pg) is None, detour(pg))
    ctx.close()

    # The detour belongs to one tab: another tab's page changes neither clear nor use it
    ctx, pg = open_page(b, mock(), '#/events')
    new_event(pg).click(); pg.wait_for_timeout(700); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1000)
    pg2 = ctx.new_page(); pg2.on('pageerror', lambda e: errs.append(f'{W}: pageerror tab 2: ' + str(e)))
    pg2.goto(BASE + '/app/#/events'); pg2.wait_for_selector('main section', timeout=8000); pg2.wait_for_timeout(900)
    pg2.evaluate("location.hash = '#/profile'"); pg2.wait_for_timeout(800)
    pg2.evaluate("location.hash = '#/contacts/businesses/new'"); pg2.wait_for_timeout(1200)
    make_biz(pg2, 'Other Tab', 'othertab')
    check('another tab: its business goes to its dashboard', hsh(pg2) == '#/b/othertab/manage', hsh(pg2))
    check('another tab neither clears nor uses this tab\'s detour', detour(pg) is not None and json.loads(detour(pg)).get('kind') == 'event', detour(pg))
    make_biz(pg, 'This Tab', 'thistab')
    check('this tab still lands on the event form', on_event_form(pg, 'thistab', 'This Tab'), hsh(pg))
    ctx.close()

    # 3. One business you may post for: straight to its form
    ctx, pg = open_page(b, mock(roles=[(0, 'admin'), (1, 'team')]), '#/events')
    new_event(pg).click(); pg.wait_for_timeout(1200)
    check('one business you may post for: straight to its event form', on_event_form(pg, 'northside', 'Northside Records') and dlg(pg).count() == 0, hsh(pg))
    ctx.close()

    # 4. Several: an app dialog asks which, listing only those you may post for
    ctx, pg = open_page(b, mock(roles=[(0, 'admin'), (1, 'admin'), (2, 'team')]), '#/events')
    btn = new_event(pg); btn.click(); pg.wait_for_timeout(800)
    d = dlg(pg)
    names = [x.strip() for x in d.locator('label strong').all_inner_texts()] if d.count() else []
    check('several: an app dialog asks which business', d.count() == 1 and 'which business' in d.inner_text().lower(), d.inner_text() if d.count() else '')
    check('it lists only businesses you may post for', names == ['Apple Club', 'Northside Records'], names)
    check('the page is no wider than the screen', nowide(pg))
    d.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel: focus back on "+ New event"', dlg(pg).count() == 0 and focused_on(pg, btn) and hsh(pg) == '#/events')
    btn.click(); pg.wait_for_timeout(800)
    dlg(pg).locator('label', has_text='Northside Records').click(); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1200)
    check('choosing one opens its event form', on_event_form(pg, 'northside', 'Northside Records'), hsh(pg))
    ctx.close()

    # 5. On a team but admin of none: told an admin posts events, no detour to add a business
    ctx, pg = open_page(b, mock(roles=[(2, 'team')]), '#/events')
    btn = new_event(pg); btn.click(); pg.wait_for_timeout(800)
    d = dlg(pg); txt = d.inner_text() if d.count() else ''
    check('team member: told an admin of Blue Room posts its events', d.count() == 1 and 'admin' in txt.lower() and 'Blue Room' in txt, txt)
    check('team member: no "Add a business"', 'Add a business' not in txt and 'Add yours first' not in txt, txt)
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(300)
    check('team member: closing puts focus back, nothing remembered', dlg(pg).count() == 0 and focused_on(pg, btn) and detour(pg) is None and hsh(pg) == '#/events')
    btn.click(); pg.wait_for_timeout(800)
    check('team member: the dialog has one button, no Cancel', dlg(pg).count() == 1 and dlg(pg).locator('button').count() == 1, dlg(pg).inner_text() if dlg(pg).count() else '')
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('team member: Escape closes it and focus goes back', dlg(pg).count() == 0 and focused_on(pg, btn) and hsh(pg) == '#/events')
    ctx.close()

    # 6. Your businesses can't be checked: it says so with Try again, never "add yours first"
    ctx, pg = open_page(b, mock(roles=[(0, 'admin')]), '#/events')
    pg.evaluate('window.__tableFail = { business_members: true }')
    btn = new_event(pg); btn.click(); pg.wait_for_timeout(3200)
    d = dlg(pg); txt = d.inner_text() if d.count() else ''
    check("lookup failed: says it couldn't check, with Try again", d.count() == 1 and "couldn't check" in txt.lower() and d.locator('button[type=submit]').inner_text().strip() == 'Try again', txt)
    check('lookup failed: never says you have no business', 'Add yours first' not in txt and 'Add a business' not in txt, txt)
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(3200)
    check('Try again failing again keeps the dialog open and says so', dlg(pg).count() == 1 and "couldn't check" in dlg(pg).inner_text().lower())
    pg.evaluate('window.__tableFail = {}')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1500)
    check('Try again working goes on to the event form', on_event_form(pg, 'northside', 'Northside Records'), hsh(pg))
    ctx.close()

    # 7. New promo on the News wire: the same three cases
    ctx, pg = open_page(b, mock(), '#/wire')
    btn = new_promo(pg)
    check('the News wire has "+ New promo" for everyone', btn.count() == 1 and btn.is_visible(), pg.locator('main').inner_text()[:200])
    btn.click(); pg.wait_for_timeout(700)
    d = dlg(pg)
    check('no business: promos are sent by a business', d.count() == 1 and NONE_PROMO in d.inner_text(), d.inner_text() if d.count() else '')
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(1000)
    check('promo detour remembered', detour(pg) is not None and json.loads(detour(pg)).get('kind') == 'promo', detour(pg))
    form = pg.locator('main .newpanel').first
    check('the form says what happens next (promo)', 'promo' in form.inner_text().lower(), form.inner_text()[:300])
    pg.reload(); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(1000)
    make_biz(pg, 'Promo Co', 'promoco')
    made = [x for x in pg.evaluate('window.__MOCK.tables.businesses') if x['handle'] == 'promoco']
    check('making it starts a promo for it', len(made) == 1 and rpcs(pg, 'wire_promo_new') == [{'p_business': made[0]['id']}] and hsh(pg) == '#/wire/edit/' + PROMO, [hsh(pg), rpcs(pg, 'wire_promo_new')])
    check('the promo detour is cleared once used', detour(pg) is None)
    ctx.close()

    ctx, pg = open_page(b, mock(), '#/wire', init="window.__rpcFailIf = (fn) => fn === 'wire_promo_new';")
    new_promo(pg).click(); pg.wait_for_timeout(700); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1000)
    make_biz(pg, 'Promo Two', 'promotwo')
    pg.wait_for_timeout(2500)
    fl = pg.locator('.flash')
    check('promo draft fails: says so', fl.count() >= 1 and 'went wrong' in ' '.join(fl.all_inner_texts()).lower(), fl.all_inner_texts() if fl.count() else 'no flash')
    check('and lands on its Your promos page', hsh(pg) == '#/b/promotwo/promos' and detour(pg) is None, hsh(pg))
    ctx.close()

    ctx, pg = open_page(b, mock(roles=[(2, 'team')]), '#/wire')
    new_promo(pg).click(); pg.wait_for_timeout(1200)
    check('promo, one business (team is enough): straight to a new promo', rpcs(pg, 'wire_promo_new') == [{'p_business': B3}] and hsh(pg) == '#/wire/edit/' + PROMO and dlg(pg).count() == 0, hsh(pg))
    ctx.close()

    ctx, pg = open_page(b, mock(roles=[(0, 'admin'), (2, 'team')]), '#/wire')
    new_promo(pg).click(); pg.wait_for_timeout(800)
    d = dlg(pg)
    names = [x.strip() for x in d.locator('label strong').all_inner_texts()] if d.count() else []
    check('promo, several: asks which, team businesses included', d.count() == 1 and names == ['Blue Room', 'Northside Records'], names)
    d.locator('label', has_text='Blue Room').click(); d.locator('button[type=submit]').click(); pg.wait_for_timeout(1200)
    check('choosing one starts a promo for it', rpcs(pg, 'wire_promo_new') == [{'p_business': B3}] and hsh(pg) == '#/wire/edit/' + PROMO, rpcs(pg, 'wire_promo_new'))
    ctx.close()

    ctx, pg = open_page(b, mock(roles=[(0, 'admin')]), '#/wire', init='window.__tableFail = { business_members: true };')
    new_promo(pg).click(); pg.wait_for_timeout(3200)
    d = dlg(pg); txt = d.inner_text() if d.count() else ''
    check("promo, lookup failed: says it couldn't check", d.count() == 1 and "couldn't check" in txt.lower() and 'Add yours first' not in txt, txt)
    ctx.close()

    check('never a browser pop-up', not popups, popups)
print('errors:', errs)
