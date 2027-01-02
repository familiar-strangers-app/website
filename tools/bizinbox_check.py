# Business pages and the business inbox (batch C). Uses ui_check's mock (Tim admins DISCO).
#  - the business page lists the business's public boards under "On the go"; admins get an Inbox link with a count on
#    the business's dashboard (ticket 10), not on the public page
#  - the inbox, a table since 7c PR 4 (business_inbox_page): Open / Done / All chips with counts, a row per item;
#    the side panel has the mention with who, which board and an excerpt, "not on this board" when you can't open it,
#    Add note; Done (row, panel or in bulk) calls the database; a done row shows who did it, with Reopen
#  - someone who isn't an admin is sent back to the business page
# python3 tools/bizinbox_check.py [width]
from chrome import CHROME, BASE
from fake_audio import FAKE, ON, PLAYED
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
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(700)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    m = copy.deepcopy(base)
    m['rpc']['business_boards'] = [{'id': 'bd2', 'name': 'DISCO sync desk', 'description': '', 'members': 12, 'member': False, 'tags': []}]
    pg1 = lambda rows, counts: {'counts': counts, 'total': len(rows), 'kinds': {'board_mention': len(rows)}, 'rows': rows}
    m['rpc']['business_inbox_page'] = pg1([item], {'open': 1, 'done': 0, 'all': 1})

    # the business page
    ctx, pg, pe = open_page(b, m, '#/b/disco')
    check('public board listed under On the go', pg.locator('main a[href="#/boards/bd2"]', has_text='DISCO sync desk').count() == 1)
    check('no Inbox on the public page', pg.locator('main a[href="#/b/disco/inbox"]').count() == 0)
    pg.screenshot(path=f'/tmp/k/bizboards_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(b, m, '#/b/disco/manage')
    inbox = pg.locator('main [data-section="inbox"]')
    check('admins see the Inbox with a count on the dashboard', inbox.locator('a[href="#/b/disco/inbox"]').count() == 1 and '1 new' in inbox.inner_text(), inbox.inner_text() if inbox.count() else '')
    errs.extend(pe); ctx.close()

    # the inbox, with sound on (new-look 104 part 3)
    m['sounds'] = {m['session']['user']['id']: ON}
    ctx, pg, pe = open_page(b, m, '#/b/disco/inbox'); pg.evaluate(FAKE)
    pg.wait_for_selector('.dt [data-id], .dt-empty', timeout=5000); pg.wait_for_timeout(300)
    txt = pg.locator('main').inner_text()
    check('asks the paged reader for open items, newest first', (rpcs(pg, 'business_inbox_page') or [{}])[-1] == {'p_business': biz['id'], 'p_status': 'open', 'p_kind': None, 'p_q': None,
          'p_sort': 'created_at', 'p_dir': 'desc', 'p_limit': 50, 'p_offset': 0}, rpcs(pg, 'business_inbox_page'))
    check('status chips with counts', pg.locator('.dt-chip[data-status="open"]').inner_text().replace('\n', ' ').strip() == 'Open 1' and pg.locator('.dt-chip[data-status="done"]').count() == 1
          and pg.locator('.dt-chip[data-status="all"]').count() == 1, pg.locator('.dt-chips').inner_text())
    row = pg.locator('.dt [data-id="i1"]')
    check('a row: who, what and which board', all(x in row.inner_text() for x in ['Ana Ruiz', 'Mention', 'Sync rights']), row.inner_text())
    check('kind filter offers what is there', pg.locator('.dt-filter[data-filter="kind"]').count() == 1)
    pg.screenshot(path=f'/tmp/k/inbox_{W}.png', full_page=True)
    row.locator('.dt-open').click(); pg.wait_for_timeout(300)
    pn = pg.locator('.dt-panel')
    ptxt = pn.inner_text()
    check('panel: who and which board', 'Ana Ruiz' in ptxt and 'Sync rights' in ptxt, ptxt[:200])
    check('panel: excerpt shown', pn.locator('.excerpt', has_text='Does @DISCO control Marea?').count() == 1)
    check('not on the board: says so, no thread link', 'not on this board' in ptxt and pn.locator('a[href^="#/post/"]').count() == 0)
    check('notes from other admins shown with their name', 'Sent them our rate card' in ptxt and 'Tim Bern' in ptxt)
    pn.locator('input').fill('Called them back'); pn.locator('button', has_text='Add note').click(); pg.wait_for_timeout(500)
    check('add note calls the database', rpcs(pg, 'business_inbox_note') == [{'p_item': 'i1', 'p_body': 'Called them back'}], rpcs(pg, 'business_inbox_note'))
    pg.locator('.dt-panel .btns button', has_text='Done').click(); pg.wait_for_timeout(500)
    check('mark done calls the database', rpcs(pg, 'business_inbox_handle') == [{'p_item': 'i1', 'p_on': True}], rpcs(pg, 'business_inbox_handle'))
    check('... and plays one', pg.evaluate(PLAYED) == 1, pg.evaluate(PLAYED))
    pg.locator('.dt-close').click(); pg.wait_for_timeout(200)
    pg.locator('.dt [data-id="i1"] .dt-tick').check(); pg.wait_for_timeout(200)
    check('bulk bar: Mark 1 done', pg.locator('.dt-bar [data-bulk="done"]').inner_text() == 'Mark 1 done', pg.locator('.dt-bar').inner_text())
    pg.locator('.dt-bar [data-bulk="done"]').click(); pg.wait_for_timeout(500)
    check('bulk Done calls the database', rpcs(pg, 'business_inbox_handle')[-1] == {'p_item': 'i1', 'p_on': True}, rpcs(pg, 'business_inbox_handle'))
    pg.locator('.dt-search').fill('marea'); pg.wait_for_timeout(700)
    check('search goes to the database', rpcs(pg, 'business_inbox_page')[-1].get('p_q') == 'marea', rpcs(pg, 'business_inbox_page')[-1])
    errs.extend(pe); ctx.close()
    # three in one press: one flourish for the lot, and none when it doesn't go through
    m3 = copy.deepcopy(m); m3['rpc']['business_inbox_page'] = pg1([dict(item, id='i%d' % i) for i in (1, 2, 3)], {'open': 3, 'done': 0, 'all': 3})
    for fails in (False, True):
        ctx, pg, pe = open_page(b, m3, '#/b/disco/inbox'); pg.evaluate(FAKE); pg.wait_for_selector('.dt [data-id="i3"]', timeout=5000)
        for i in (1, 2, 3): pg.locator('.dt [data-id="i%d"] .dt-tick' % i).check()
        if fails: pg.evaluate("window.__rpcFailIf = f => f === 'business_inbox_handle'")
        b3 = pg.locator('.dt-bar [data-bulk="done"]'); says3 = b3.inner_text(); b3.click(); pg.wait_for_timeout(900)
        check('“Mark 3 done”' + (' that fails: silent' if fails else ': three calls, one flourish'), says3 == 'Mark 3 done' and pg.evaluate(PLAYED) == (0 if fails else 1) and (fails or len(rpcs(pg, 'business_inbox_handle')) == 3), (says3, pg.evaluate(PLAYED), rpcs(pg, 'business_inbox_handle')))
        errs.extend(pe); ctx.close()

    # done, and on the board: the thread link, who did it, Reopen
    m2 = copy.deepcopy(m)
    m2['rpc']['business_inbox_page'] = pg1([dict(item, can_open=True, handled_at='2026-12-06T03:00:00Z', handled_by={'name': 'Tim Bern', 'handle': 'timbern'})], {'open': 0, 'done': 1, 'all': 1})
    ctx, pg, pe = open_page(b, m2, '#/b/disco/inbox')
    pg.wait_for_selector('.dt [data-id]', timeout=5000); pg.wait_for_timeout(300)
    row = pg.locator('.dt [data-id="i1"]')
    check('done row: Done, by who', 'Done' in row.inner_text() and 'by Tim Bern' in row.inner_text(), row.inner_text())
    check('done rows have no tick box', row.locator('input.dt-tick').count() == 0)
    row.locator('button', has_text='Reopen').click(); pg.wait_for_timeout(500)
    check('Reopen calls the database', rpcs(pg, 'business_inbox_handle') == [{'p_item': 'i1', 'p_on': False}], rpcs(pg, 'business_inbox_handle'))
    pg.locator('.dt [data-id="i1"] .dt-open').click(); pg.wait_for_timeout(300)
    check('thread link when you are on the board', pg.locator('.dt-panel a[href="#/post/po1"]').count() == 1)
    check('handled by name', 'Done by Tim Bern' in pg.locator('.dt-panel').inner_text())
    errs.extend(pe); ctx.close()

    # not an admin: back to the business page
    m3 = copy.deepcopy(m)
    m3['tables']['business_members'] = []
    ctx, pg, pe = open_page(b, m3, '#/b/disco/inbox')
    check('non-admins are sent to the business page', pg.url.endswith('#/b/disco') and not rpcs(pg, 'business_inbox_page'), pg.url)
    check('no Inbox link for non-admins', pg.locator('main a[href="#/b/disco/inbox"]').count() == 0)
    errs.extend(pe); ctx.close()
print('errors:', errs)
