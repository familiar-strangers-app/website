# Ticket 53: someone you can't see in full (not connected, not on "Anyone on the app") comes back from the database with
# their name and picture only: no handle, role, company or city. Every screen that lists them still works and links to
# them by id. Contacts (a saved member and a request waiting for you, in the table and the requests list) and a board
# (a post's author, a reply's, the members page, a join request) with such a person.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
# the contacts table's people (from contacts7c_check.py) and the boards' (from boards_check.py), without running either
ns = {}; exec(open('tools/contacts7c_check.py').read().split('\ndef open_page')[0], ns)
cmock, ANA, LEE = ns['mock'], ns['ANA'], ns['LEE']
bs = {'__name__': 'boards'}; exec(open('tools/boards_check.py').read().split('\nerrs = []')[0].replace('size = int(sys.argv[1])', 'size = 390 # '), bs)
bmock, BD, P1 = bs['mock'], bs['BD'], bs['P1']
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
HID = '00000000-0000-4000-8000-0000000000e1'
hid = {'id': HID, 'handle': None, 'name': 'Hana Vos', 'roles': None, 'company': None, 'avatar_path': None}
def open_page(b, m, hsh):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror on {hsh}: {e}'))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
badlinks = lambda pg: pg.evaluate("[...document.querySelectorAll('main a[href]')].map(a => a.getAttribute('href')).filter(h => /\\/(null|undefined)$/.test(h))")
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. Contacts: Ana (saved) and Lee (asked to connect) chose not to be seen in full by Tim
    m = cmock()
    for pr in m['tables']['profiles']:
        if pr['id'] in (ANA['id'], LEE['id']): pr['find_level'] = 'exact'
    ctx, pg = open_page(b, m, '#/contacts')
    main = pg.locator('main').inner_text()
    check('both are listed by name', 'Ana Ko' in main and 'Lee Park' in main, main[:300])
    check('no role, city or handle of theirs on the page', not any(x in main for x in ('Agent', 'Bonn', 'Producer', 'Sydney', '@lee', '@ana')), main[:600])
    check('their names link to their page by id', pg.locator('main a[href="#/m/%s"]' % ANA['id']).count() >= 1 and pg.locator('main a[href="#/m/%s"]' % LEE['id']).count() >= 1)
    check('Lee\'s request can still be accepted', pg.locator('.reqrow', has_text='Lee Park').locator('button', has_text='Accept').count() == 1)
    check('no link ends in null', badlinks(pg) == [], badlinks(pg))
    check('page fits the screen', nowide(pg))
    ctx.close()

    # 2. A board: Hana wrote the post and a reply, is a member and asks to join; Tim moderates
    m = bmock()
    post = m['rpc']['board_post']; post['author'] = dict(hid); post['replies'][1]['author'] = dict(hid)
    m['rpc']['board_posts_page']['items'][0]['author'] = dict(hid)
    m['rpc']['board_members_list'].append({'profile_id': HID, 'handle': None, 'name': 'Hana Vos', 'roles': None, 'company': None, 'avatar_path': None, 'moderator': False})
    m['rpc']['board_requests_page']['rows'][0].update({'profile_id': HID, 'handle': None, 'name': 'Hana Vos', 'roles': None, 'company': None, 'city': None})
    href = 'a[href="#/m/%s"]' % HID
    # the board's list of posts and the moderator's list of requests show names without links, for everyone
    for hsh, what, linked in (('#/boards/' + BD, 'the board', False), ('#/post/' + P1, 'the thread', True), ('#/boards/' + BD + '/members', 'the members page', True),
                              ('#/boards/' + BD + '/mod', 'the moderator\'s page', False)):
        ctx, pg = open_page(b, m, hsh)
        main = pg.locator('main').inner_text()
        check(what + ': Hana by name' + (', linked by id' if linked else ''), 'Hana Vos' in main and (not linked or pg.locator('main ' + href).count() >= 1),
              (pg.locator('main ' + href).count(), main.replace(chr(10), ' / ')[:900]))
        check(what + ': no link ends in null', badlinks(pg) == [], badlinks(pg))
        check(what + ': fits the screen', nowide(pg))
        ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
