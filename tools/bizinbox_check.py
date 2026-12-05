# Business pages and the business inbox (batch C). Uses ui_check's mock (Tim admins DISCO).
#  - the business page lists the business's public boards under "On the go", and admins get an Inbox link with a count
#  - the inbox: a mention with who, which board and an excerpt; "not on this board" when you can't open it;
#    Mark handled and Add note call the database; the handled tab shows who handled it
#  - someone who isn't an admin is sent back to the business page
# python3 tools/bizinbox_check.py [width]
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']; biz = ns['biz']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
item = {'id': 'i1', 'kind': 'board_mention', 'created_at': '2026-12-06T01:00:00Z', 'excerpt': 'Does @DISCO control Marea?',
        'board_id': 'bd1', 'board': 'Sync rights', 'post_id': 'po1', 'reply_id': None, 'post': 'Who has Marea', 'can_open': False,
        'from': {'name': 'Ana Ruiz', 'handle': 'ana'}, 'handled_at': None, 'handled_by': None,
        'notes': [{'body': 'Sent them our rate card', 'created_at': '2026-12-06T02:00:00Z', 'by': 'Tim Bern', 'handle': 'timbern'}]}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def open_page(b, mock, hsh):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto('http://localhost:8791/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(700)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    m = copy.deepcopy(base)
    m['rpc']['business_boards'] = [{'id': 'bd2', 'name': 'DISCO sync desk', 'description': '', 'members': 12, 'member': False, 'tags': []}]
    m['rpc']['business_inbox'] = {'new': 1, 'handled': 0, 'items': [item]}

    # the business page
    ctx, pg, pe = open_page(b, m, '#/b/disco')
    check('public board listed under On the go', pg.locator('main a[href="#/boards/bd2"]', has_text='DISCO sync desk').count() == 1)
    check('admins see the Inbox with a count', pg.locator('main a[href="#/b/disco/inbox"]').count() == 1 and '1 new' in pg.locator('main a[href="#/b/disco/inbox"]').inner_text())
    pg.screenshot(path=f'/tmp/k/bizboards_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # the inbox
    ctx, pg, pe = open_page(b, m, '#/b/disco/inbox')
    txt = pg.locator('main').inner_text()
    check('mention shows who and which board', 'Ana Ruiz' in txt and 'Sync rights' in txt, txt[:200])
    check('excerpt shown', pg.locator('.excerpt', has_text='Does @DISCO control Marea?').count() == 1)
    check('not on the board: says so, no thread link', 'not on this board' in txt and pg.locator('main a[href^="#/post/"]').count() == 0)
    check('notes from other admins shown with their name', 'Sent them our rate card' in txt and 'Tim Bern' in txt)
    pg.screenshot(path=f'/tmp/k/inbox_{W}.png', full_page=True)
    pg.locator('.inboxitem input').fill('Called them back'); pg.locator('.inboxitem button', has_text='Add note').click(); pg.wait_for_timeout(500)
    check('add note calls the database', rpcs(pg, 'business_inbox_note') == [{'p_item': 'i1', 'p_body': 'Called them back'}], rpcs(pg, 'business_inbox_note'))
    pg.locator('.inboxitem button', has_text='Mark handled').click(); pg.wait_for_timeout(500)
    check('mark handled calls the database', rpcs(pg, 'business_inbox_handle') == [{'p_item': 'i1', 'p_on': True}], rpcs(pg, 'business_inbox_handle'))
    pg.screenshot(path=f'/tmp/k/inbox_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # handled, and on the board: the thread link and who handled it
    m2 = copy.deepcopy(m)
    m2['rpc']['business_inbox'] = {'new': 0, 'handled': 1, 'items': [dict(item, can_open=True, handled_at='2026-12-06T03:00:00Z', handled_by={'name': 'Tim Bern', 'handle': 'timbern'})]}
    ctx, pg, pe = open_page(b, m2, '#/b/disco/inbox')
    check('thread link when you are on the board', pg.locator('main a[href="#/post/po1"]').count() == 1)
    check('handled by name', 'Handled by Tim Bern' in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()

    # not an admin: back to the business page
    m3 = copy.deepcopy(m)
    m3['tables']['business_members'] = []
    ctx, pg, pe = open_page(b, m3, '#/b/disco/inbox')
    check('non-admins are sent to the business page', pg.url.endswith('#/b/disco') and not rpcs(pg, 'business_inbox'), pg.url)
    check('no Inbox link for non-admins', pg.locator('main a[href="#/b/disco/inbox"]').count() == 0)
    errs.extend(pe); ctx.close()
print('errors:', errs)
