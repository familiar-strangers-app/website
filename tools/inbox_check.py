# The inbox (new-look 106 part 2, #/notes): a member's messages in Priority, Everything and Done, each kind's line and address,
# read and unread, Done and Put back, the filter, the opened message, more than a page, and every read and save that fails.
# Usage: python3 tools/inbox_check.py [390|1280]    FS_SHOTS=<folder> also saves a picture of every state there
from chrome import CHROME, BASE, wait_until
from playwright.sync_api import sync_playwright
from datetime import datetime, timedelta, timezone
import json, os, sys
stub = open('tools/stub-supabase.js', encoding='utf-8').read()
WORDS = {l: json.load(open(f'docs/app/i18n/{l}.json', encoding='utf-8')) for l in ('en', 'ja', 'es-419')}
SHOTS = os.environ.get('FS_SHOTS', '')
if SHOTS: os.makedirs(SHOTS, exist_ok=True)
ago = lambda **k: (datetime.now(timezone.utc) - timedelta(**k)).isoformat()   # counted as each page starts, so 'now' is now
who = lambda name, handle: {'former': False, 'name': name, 'handle': handle, 'avatar_path': None}
ANA, TED, LEO, KOA = who('Ana Ruiz', 'ana'), who('Ted Bern', 'ted'), who('Leo Park', 'leo'), who('Koa Vale', 'koa')
BB = {'id': 'z1', 'name': 'Box Brats', 'handle': 'boxbrats', 'logo_path': None}
LC = {'id': 'z2', 'name': 'Loud Cousins', 'handle': 'loudcousins', 'logo_path': None}
AKL, SYNC = {'id': 'bd1', 'name': 'AKL Board'}, {'id': 'bd2', 'name': 'Sync questions'}
PLACE = {'team_invite': 'priority other', 'board_request': 'priority boards', 'board_report': 'priority boards', 'board_reply': 'priority boards', 'board_approved': 'priority boards', 'wire_cover_due': 'priority wires',
         'business_claim': 'priority wires', 'board_mention': 'everything mentions', 'business_mention': 'everything mentions', 'board_invite': 'everything boards', 'board_answer': 'everything boards', 'holiday_over': 'everything other'}
def msg(id, kind, at, read=False, **k):
    place, type_ = PLACE.get(kind, 'everything other').split()
    return {'id': id, 'kind': kind, 'type': type_, 'place': place, 'created_at': at, 'read': read, 'done': False, 'gone': False, 'count': 1, 'others': 0, 'from': None, 'business': None, 'event': None,
            'board': None, 'post': None, 'reply_id': None, 'points': None, 'detail': {}, **k}
def all_kinds():
    return [msg(20, 'team_invite', ago(seconds=5), **{'from': ANA}, business=BB, points={'kind': 'team_invite', 'id': 'ti1'}, detail={'invite': 'ti1', 'title': 'Booker'}),
            msg(19, 'board_mention', ago(minutes=10, seconds=5), **{'from': ANA}, board=AKL, post={'id': 'p1', 'title': 'The next party'}, reply_id='r1'),
            msg(18, 'board_reply', ago(hours=3, minutes=2), **{'from': TED}, board=AKL, post={'id': 'p1', 'title': 'The next party'}, count=5, others=2),
            msg(17, 'board_invite', ago(hours=4, minutes=2), **{'from': ANA}, board=SYNC, points={'kind': 'board_invite', 'id': 'bi1'}),
            msg(16, 'board_request', ago(hours=5, minutes=2), **{'from': KOA}, board=AKL),
            msg(15, 'board_report', ago(hours=6, minutes=2), **{'from': LEO}, board=AKL, post={'id': 'p2', 'title': 'Rooms'}),
            msg(14, 'business_mention', ago(hours=7, minutes=2), **{'from': ANA}, business=BB, board=AKL),
            msg(13, 'business_claim', ago(hours=8, minutes=2), **{'from': ANA}, business=BB),
            msg(12, 'board_answer', ago(days=1, minutes=2), True, **{'from': {'former': True}}, board=SYNC, post={'id': 'p3', 'title': '200-cap room'}),
            msg(11, 'board_approved', ago(days=2, minutes=2), True, board=SYNC),
            msg(10, 'holiday_over', ago(days=3, minutes=2), True, business=LC, detail={'events': 3, 'promos': 1}),
            msg(9, 'wire_cover_due', ago(days=20), True)]
MANY = lambda n, start=100, **k: [msg(start + n - i, 'board_reply', ago(days=1, minutes=i), True, **{'from': TED}, board=AKL, post={'id': 'p1', 'title': f'Post {i}'}, **k) for i in range(n)]
TEAM = {'id': 'ti1', 'business_id': 'z1', 'profile_id': 'u1', 'title': 'Booker', 'answer': None, 'created_at': ago(seconds=5)}
BOARD = {'id': 'bi1', 'board_id': 'bd2', 'board': 'Sync questions', 'as_moderator': False, 'from': 'Ana Ruiz'}
LINES = {   # kind: (label, place, line, address, its button)
    20: ('Team', 'Box Brats', 'Box Brats asked you to join its team as Booker', None, 'See it'),
    19: ('Mention', 'AKL Board', 'Ana Ruiz mentioned you in “The next party”', '#/post/p1/r1', 'Reply'),
    18: ('Reply', 'AKL Board', 'Ted Bern and 2 others replied to “The next party”', '#/post/p1', None),
    17: ('Board invite', None, 'Ana Ruiz invited you to Sync questions', '#/boards', 'Join'),
    16: ('Asking to join', 'AKL Board', 'Koa Vale asked to join AKL Board', '#/boards/bd1/mod', None),
    15: ('Report', 'AKL Board', 'Leo Park reported something on AKL Board', '#/post/p2', 'See it'),
    14: ('Mention', 'Box Brats', 'Ana Ruiz mentioned Box Brats on AKL Board', '#/b/boxbrats/inbox', 'Reply'),
    13: ('Claim', 'Box Brats', 'Ana Ruiz wants to claim a sending address for Box Brats', '#/b/boxbrats/inbox', 'See it'),
    12: ('The answer', 'Sync questions', 'a former member marked your reply as the answer to “200-cap room”', '#/post/p3', None),
    11: ('Board', 'Sync questions', 'You’re in Sync questions', '#/boards/bd2', None),
    10: ('Holiday over', None, 'Your holiday from Loud Cousins is over. While you were away: 3 events and 1 promo.', '#/b/loudcousins', 'View Loud Cousins'),
    9: ('News wire', None, 'Pick Monday’s cover for the News wire', '#/admin/wire/cover', 'Pick'),
}
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
errs = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def check(ok, what, got=''):
        if not ok: errs.append(f'{W}: {what}' + (f': {got}' if got != '' else '')); print('FAIL', errs[-1][:600])
    def start(inbox, path='notes', before='', wait=900, lang='en', team=(TEAM,), boards=(BOARD,), tab=None, limit=400, motion=None):
        person = lambda i, h, f, l: {'id': i, 'handle': h, 'first_name': f, 'last_name': l, 'roles': 'Booker', 'about': {}, 'interests': [], 'locale': lang, 'city': 'Auckland', 'find_level': 'anyone'}
        mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'inbox': inbox, 'teamInvites': [dict(x) for x in team],
                'tables': {'profiles': [person('u1', 'timbern', 'Tim', 'Bern'), person('u2', 'nell', 'Nell', 'Ito')], 'profile_private': [], 'businesses': [dict(BB, city='Auckland', links=[]), dict(LC, city='Sydney', links=[])], 'business_members': [], 'work_emails': [], 'connections': []},
                'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_card_token': 't', 'board_invite_answer': 'bd2', 'my_boards': {'mine': [], 'others': [], 'invites': [dict(x) for x in boards], 'can_create': False, 'staff': False, 'digest': True}}}
        ctx = b.new_context(viewport={'width': W, 'height': 844 if W < 900 else 900}, reduced_motion=motion)
        ctx.add_init_script('window.__dbTiming = { limitMs: ' + str(limit) + ', pauseMs: 5 }; if (!sessionStorage.getItem("m")) sessionStorage.setItem("m", 1); window.__MOCK=' + json.dumps(mock) + ';' + before)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        pg.goto(BASE + '/app/#/' + path); pg.wait_for_timeout(wait)
        if tab: go(pg, tab)
        return ctx, pg
    sent = lambda pg, fn: [c['args'] for c in pg.evaluate('window.__rpcs || []') if c['fn'] == fn]
    text = lambda l: ' '.join(l.inner_text().split())
    ids = lambda pg: [int(x) for x in pg.locator('.msg:visible').evaluate_all('l => l.map(x => x.dataset.id)')]
    row = lambda pg, i: pg.locator(f'.msg[data-id="{i}"]')
    def go(pg, tab):
        if pg.locator('.msgpane .backlink:visible').count(): pg.locator('.msgpane .backlink').click(); pg.wait_for_timeout(100)   # a phone's opened message is over the tabs
        pg.locator(f'.msgtabs [data-tab={tab}]').click(); pg.wait_for_timeout(350)
    def shot(pg, name):
        if pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1'): check(False, f'{name}: it fits the screen', pg.evaluate('document.documentElement.scrollWidth'))
        if SHOTS: pg.screenshot(path=f'{SHOTS}/{name}-{W}.png', full_page='filter' not in name)
    def number(pg):   # beside Inbox in the menu, on the tab, and the phone's dot say one thing
        menu = pg.locator('#side a[href="#/notes"] .navcount').all_text_contents(); n = int(menu[0]) if menu else 0
        tab = pg.locator('.msgbdg').evaluate_all('l => l.map(x => x.hidden ? 0 : +x.textContent)')
        dot = pg.locator('.mbar button.menu .navdot').count()
        return n if (not tab or tab == [n]) and dot == (1 if n else 0) and len(menu) < 2 else ('they differ', n, tab, dot)
    label = lambda pg, i: text(row(pg, i).locator('.msglabel'))
    button = lambda pg, i: row(pg, i).locator('.msgact').all_inner_texts()
    face = lambda l, prop: l.evaluate(f'e => getComputedStyle(e).{prop}')
    FAILED = ['Couldn’t load this', 'It’s probably your connection. Nothing’s been lost.', 'Try again']
    def failed(pg, where, first=FAILED[0]):   # Offline_phone's box
        x = pg.locator(f'{where} .searchbox[role=alert]')
        return x.count() == 1 and [y for y in x.inner_text().split('\n') if y.strip()] == [first] + FAILED[1:] and face(x, 'backgroundColor') == PALE and face(x, 'borderTopWidth') == '2px'
    RED = 'rgb(185, 28, 28)'
    PALE, GREY, WHITE = 'rgb(253, 242, 248)', 'rgb(238, 238, 238)', 'rgb(255, 255, 255)'
    for W in widths:
        PHONE = W < 900
        # ---- the menu, the tabs, and a row for each of today's twelve kinds ----
        ctx, pg = start(all_kinds())
        item = pg.locator('#side a[href="#/notes"]')
        check(item.locator('span').first.text_content() == 'Inbox' and item.locator('path').get_attribute('d') == 'M4 5h16v14H4zM4 13h5l1 2h4l1-2h5', 'the menu says Inbox, with its icon', item.inner_html())
        check(number(pg) == 5, 'the number is what is unread in Priority', number(pg))
        check(pg.locator('main h1').inner_text() == 'Inbox', 'the heading')
        check([text(x) for x in pg.locator('.msgtabs button').all()] == ['Priority 5', 'Everything', 'Done'] and pg.locator('.msgtabs [aria-pressed=true]').get_attribute('data-tab') == 'priority', 'three tabs, Priority first and the only one with a number', pg.locator('.msgtabs').inner_text())
        check(ids(pg) == [20, 18, 16, 15, 13, 11, 9], 'Priority: its messages, newest first', ids(pg))
        check(not sent(pg, 'inbox_read') and not sent(pg, 'my_notifications') and not sent(pg, 'my_notification_count') and not sent(pg, 'notifications_seen'), 'opening the page marks nothing, and asks the inbox alone', pg.evaluate('window.__rpcs.map(x => x.fn)'))
        shot(pg, 'inbox-priority')
        go(pg, 'everything')
        check(ids(pg) == list(range(20, 8, -1)), 'Everything: all of them', ids(pg))
        ages = {20: 'now', 19: '10 min', 18: '3h', 12: '1d', 10: '3d'}
        for i, (kind, place, line, to, act) in LINES.items():
            lab = label(pg, i); want = ' · '.join(x for x in (kind, place) if x) + ' · '
            check(lab.startswith(want) and (i not in ages or lab == want + ages[i]), f'{kind}: its label, where and how long ago', lab)
            check(row(pg, i).locator('.msgline > span').first.inner_text() == line, f'{kind}: its line', row(pg, i).locator('.msgline').inner_text())
            check(row(pg, i).locator('.msgline').get_attribute('href') == to, f'{kind}: the address it opens', row(pg, i).locator('.msgline').get_attribute('href'))
            check(button(pg, i) == ([act] if act else []), f'{kind}: its button', button(pg, i))
            check(row(pg, i).locator('.msgdone').inner_text().strip() == 'Done', f'{kind}: Done')
        check(row(pg, 14).locator('.msgbadge').inner_text() == 'BB' and row(pg, 11).locator('.msgsq').inner_text() == 'SQ' and row(pg, 19).locator('.avatar').inner_text() == 'AR', 'a person, a board, and a business’s badge on who mentioned it')
        check([face(row(pg, i), 'backgroundColor') for i in (19, 12)] == [GREY, WHITE] and [face(row(pg, i).locator('.msgline'), 'fontWeight') for i in (19, 12)] == ['700', '400'], 'unread is grey and bold, read is white')
        check([face(row(pg, i).locator('.avatar, .msgsq').first, 'backgroundColor') for i in (19, 12)] == [WHITE, 'rgb(243, 243, 243)'] and face(row(pg, 14).locator('.msgbadge'), 'backgroundColor') == ('rgb(255, 255, 255)' if 'new' in (row(pg, 14).get_attribute('class') or '').split() else 'rgb(243, 243, 243)'), 'no picture: light grey, and white where the row is grey', [face(x, 'backgroundColor') for x in pg.locator('.msg .avatar, .msg .logo').all()])
        dot = lambda i: row(pg, i).evaluate("e => getComputedStyle(e, '::after').content")
        check(dot(19) != 'none' and dot(12) == 'none' and 'unread' in row(pg, 19).locator('.sr').text_content(), 'only an unread one has the dot, and says so to a screen reader', [dot(19), dot(12)])
        check('red' not in pg.locator('.inbox').inner_html(), 'nothing red')
        shot(pg, 'inbox-everything'); ctx.close()

        # ---- pressing a row: that one is read, and it goes to its address ----
        ctx, pg = start(all_kinds())
        row(pg, 18).click(position={'x': 8, 'y': 8}); pg.wait_for_timeout(500)   # anywhere on the row
        check(pg.evaluate('location.hash') == '#/post/p1' and sent(pg, 'inbox_read') == [{'p_id': 18}], 'a press anywhere on the row opens its address and marks that one', [pg.url, sent(pg, 'inbox_read')])
        check(number(pg) == 4, 'the number falls by one', number(pg))
        pg.go_back(); pg.wait_for_timeout(700)
        check(number(pg) == 4 and face(row(pg, 18), 'backgroundColor') == WHITE, 'and it’s read when they come back', number(pg))
        go(pg, 'everything'); row(pg, 19).locator('.msgact').click(); pg.wait_for_timeout(500)
        check(pg.evaluate('location.hash') == '#/post/p1/r1' and sent(pg, 'inbox_read')[-1] == {'p_id': 19} and number(pg) == 4, 'its button goes there too, and one that isn’t in Priority leaves the number', [pg.url, number(pg)])
        pg.go_back(); pg.wait_for_timeout(700)
        check(pg.locator('.msgtabs [aria-pressed=true]').get_attribute('data-tab') == 'everything', 'back on the tab they were on'); ctx.close()
        ctx, pg = start(all_kinds(), before="window.__rpcFailIf = n => n === 'inbox_read';")
        row(pg, 18).locator('.msgline').evaluate("e => e.addEventListener('click', x => x.preventDefault())"); row(pg, 18).locator('.msgline').click(); pg.wait_for_timeout(500)
        check(len(sent(pg, 'inbox_read')) == 3 and number(pg) == 5 and face(row(pg, 18), 'backgroundColor') == GREY, 'a mark that never saves is tried three times, then it’s unread again', [len(sent(pg, 'inbox_read')), number(pg)]); ctx.close()

        # ---- Done, the Done tab, Put back ----
        ctx, pg = start(all_kinds())
        # what the Done button's sound goes by (sound.js): 'saved', fired round the button that was pressed, once it has saved
        pg.evaluate("() => { const b = document.querySelector('.msg[data-id=\"18\"] .msgdone'); window.__sang = 0; document.addEventListener('saved', e => { if (e.target.contains(b)) window.__sang++; }, true); }")
        pg.evaluate("window.__hold = { inbox_done: 1 }"); row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(60)
        check(18 not in ids(pg) and number(pg) == 4, 'Done: it goes at once, before the answer', [ids(pg), number(pg)])
        check(pg.evaluate("document.activeElement.closest('.msg') && document.activeElement.closest('.msg').dataset.id") == '16', 'the focus goes to the next one')
        pg.evaluate("window.__release('inbox_done')"); pg.wait_for_timeout(300)
        check(pg.evaluate('window.__sang') == 1, 'and the sound’s signal comes once it has saved', pg.evaluate('window.__sang'))
        check(sent(pg, 'inbox_done') == [{'p_id': 18, 'p_on': True}] and 18 not in ids(pg) and number(pg) == 4, 'saved, once', sent(pg, 'inbox_done'))
        go(pg, 'done')
        check(ids(pg) == [18] and row(pg, 18).locator('.msgdone').inner_text().strip() == 'Put back' and face(row(pg, 18), 'backgroundColor') == GREY, 'the Done tab has it, unread still, with Put back', ids(pg))
        shot(pg, 'inbox-done')
        row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(300)
        check(ids(pg) == [] and number(pg) == 5 and 'Nothing here yet. Things you mark done land here.' in text(pg.locator('.msgunder')) and pg.locator('.hky').is_visible(), 'put back: the tab is empty and says so, with the game, and the number is back', [number(pg), text(pg.locator('.msgunder'))])
        shot(pg, 'inbox-done-empty')
        go(pg, 'priority'); check(18 in ids(pg), 'and it’s in Priority again', ids(pg)); ctx.close()
        # it doesn't save
        ctx, pg = start(all_kinds()); pg.evaluate("window.__rpcFailIf = n => n === 'inbox_done'")
        row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(500)
        said = row(pg, 18).locator('[role=alert]')
        check(18 in ids(pg) and number(pg) == 5 and said.count() == 1 and said.inner_text() == WORDS['en']['inbox.done_failed'], 'Done that doesn’t save comes back and says so', [ids(pg), number(pg)])
        check(len(sent(pg, 'inbox_done')) == 1 and any(a.get('p_limit') == 1 and a['p_tab'] == 'done' for a in sent(pg, 'inbox_page')), 'sent once, then read back', sent(pg, 'inbox_page')[-1])
        shot(pg, 'inbox-done-failed'); ctx.close()
        # saved, but the answer was lost; then neither the answer nor the read came back
        ctx, pg = start(all_kinds()); pg.evaluate("window.__hold = { inbox_done: 1 }")
        row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(900)
        check(18 not in ids(pg) and number(pg) == 4 and len(sent(pg, 'inbox_done')) == 1, 'saved with its answer lost: read back, and it stays Done', [ids(pg), number(pg)]); ctx.close()
        ctx, pg = start(all_kinds()); pg.evaluate("window.__hold = { inbox_done: 1 }; window.__rpcFailIf = n => n === 'inbox_page'")
        row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(1000)
        check(18 in ids(pg) and row(pg, 18).locator('[role=alert]').count() == 1, 'nothing answers: it comes back')
        pg.evaluate("window.__rpcFailIf = null"); row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(500)
        check(18 not in ids(pg) and len(sent(pg, 'inbox_done')) == 1 and number(pg) == 4, 'pressed again: read first, and not sent a second time', [ids(pg), len(sent(pg, 'inbox_done')), number(pg)]); ctx.close()
        # a press still on its way when they change tab, or leave the page
        ctx, pg = start(all_kinds()); pg.evaluate("window.__hold = { inbox_done: 1 }")
        row(pg, 18).locator('.msgdone').click(); pg.locator('.msgtabs [data-tab=done]').click(); pg.wait_for_timeout(60)
        check('Loading' in text(pg.locator('.msgunder')), 'the next tab waits for it', text(pg.locator('.msgunder')))
        pg.evaluate("window.__release('inbox_done')"); pg.wait_for_timeout(300); check(ids(pg) == [18], 'and has it', ids(pg)); ctx.close()
        ctx, pg = start(all_kinds()); pg.evaluate("window.__rpcHang = { inbox_done: 1 }; window.__rpcFailIf = n => n === 'inbox_page'")
        row(pg, 18).locator('.msgdone').click(); pg.evaluate("location.hash = '#/help'"); pg.wait_for_timeout(1000)
        check(number(pg) == 5 and WORDS['en']['inbox.done_failed'] in text(pg.locator('body')), 'they had left: it’s said there, and the number is right', number(pg)); ctx.close()

        # ---- nothing left ----
        ctx, pg = start([msg(11, 'board_approved', ago(days=2), board=SYNC)], team=(), boards=())
        row(pg, 11).locator('.msgdone').click(); pg.wait_for_timeout(300)
        check('All done.' in text(pg.locator('.msgunder')) and pg.locator('.hky').is_visible() and number(pg) == 0 and pg.locator('#side a[href="#/notes"] .navcount').count() == 0, 'the last one Done: All done, with the game, and no number', text(pg.locator('.msgunder')))
        shot(pg, 'inbox-empty')
        check([face(pg.locator(x).first, 'strokeWidth') for x in ('.hky .hkw', '.hky .hkt')] == (['3.5px', '8px'] if PHONE else ['2px', '6px']), 'its lines are as thick as drawn', face(pg.locator('.hky .hkw').first, 'strokeWidth'))
        check(pg.locator('.hkp').evaluate('e => getComputedStyle(e).animationName') == 'hkp', 'the game moves'); go(pg, 'everything')
        check('All done.' in text(pg.locator('.msgunder')) and pg.locator('.hky').is_visible(), 'Everything the same'); ctx.close()
        ctx, pg = start([], motion='reduce')
        check(pg.locator('.hky').is_visible() and pg.locator('.hkp').evaluate("e => getComputedStyle(e).animationName === 'none' || parseFloat(getComputedStyle(e).animationDuration) < .01"), 'motion off: there, and still'); ctx.close()

        # ---- the filter ----
        ctx, pg = start(all_kinds()); go(pg, 'everything')
        funnel = pg.locator('.msghead .iconbtn'); funnel.click(); pg.wait_for_timeout(200)
        box = pg.locator('.msgsheet' if PHONE else '.msgfilter')
        check(box.is_visible() and text(box) == 'Filter TYPE Mentions 2 Events 0 Boards 6 Connections 0 Wires 2 Everything else 2 Clear Done', 'the filter: six types with what this tab has of each', text(box))
        check(funnel.get_attribute('aria-expanded') == 'true' and (PHONE or face(funnel, 'backgroundColor') == 'rgb(17, 17, 17)'), 'the button is black while it’s open')
        shot(pg, 'inbox-filter')
        box.locator('[data-type=mentions]').check(); pg.wait_for_timeout(350)
        check(sent(pg, 'inbox_page')[-1]['p_types'] == ['mentions'] and pg.locator('.msg').count() == 2 and box.is_visible(), 'a pick filters at once, and the filter stays open', sent(pg, 'inbox_page')[-1])
        box.locator('[data-type=wires]').check(); pg.wait_for_timeout(350); box.locator('.btn').click(); pg.wait_for_timeout(200)
        check(not box.is_visible() and funnel.evaluate('e => e === document.activeElement') and funnel.get_attribute('aria-expanded') == 'false', 'Done closes it, back on its button')
        check(text(pg.locator('.msgpicks')) == 'Mentions Wires Clear' and text(pg.locator('.msgtotal')) == '4 messages' and ids(pg) == [19, 14, 13, 9], 'the picks stay as chips with how many there are', [text(pg.locator('.msgchips')), ids(pg)])
        shot(pg, 'inbox-filtered')
        go(pg, 'priority'); check(ids(pg) == [13, 9] and pg.locator('.msgpick').count() == 2, 'on every tab', ids(pg))
        pg.locator('[aria-label="Take off Wires"]').click(); pg.wait_for_timeout(350)
        check(ids(pg) == [] and text(pg.locator('.msgunder')) == 'Nothing here with that filter on.' and pg.locator('.hky').count() == 0, 'one taken off, and nothing left: it says why, without the game', text(pg.locator('.msgunder')))
        check(pg.locator('.inbox .link:visible', has_text='Clear').count() == 1, 'and one Clear, the one beside the filter')
        shot(pg, 'inbox-filtered-empty')
        pg.locator('.msgchips .link').click(); pg.wait_for_timeout(350); check(len(ids(pg)) == 7 and not pg.locator('.msgchips').is_visible(), 'Clear: all of them again', ids(pg))
        funnel.click(); pg.wait_for_timeout(150)
        if PHONE: pg.keyboard.press('Escape'); pg.wait_for_timeout(150); check(not box.is_visible() and funnel.get_attribute('aria-expanded') == 'false', 'Escape closes the sheet')
        else: box.locator('.iconbtn').click(); check(not box.is_visible(), 'the cross closes the panel')
        ctx.close()

        # ---- a team invite opens in the inbox ----
        ctx, pg = start(all_kinds())
        closed = pg.locator('.msgtabs').bounding_box()['width']; row(pg, 20).locator('.msgact').click(); pg.wait_for_timeout(400)
        pane = pg.locator('.msgpane')
        check(pg.evaluate('location.hash') == ('#/notes/20' if PHONE else '#/notes') and sent(pg, 'inbox_read') == [{'p_id': 20}] and number(pg) == 4, 'See it opens it here and marks it read', number(pg))
        check(pane.locator('h2').inner_text() == 'Box Brats' and text(pane.locator('.msglabel')) == 'Team · now' and 'asked you to join its team as Booker' in text(pane), 'what it is, how long ago, and what they ask', text(pane))
        btns = [x.strip() for x in pane.locator('.btns .btn:visible').all_inner_texts()]
        check(btns == (['Accept', 'Decline'] if PHONE else ['Accept', 'Decline', 'Done']), 'its buttons, with Done among them on a computer', btns)
        check(pg.locator('.msglist').is_visible() == (not PHONE) and pane.locator('.msgback').is_visible() == PHONE, 'over the list on a phone, beside it on a computer')
        if PHONE: check([x.strip() for x in pane.locator('.msgback a, .msgback button').all_inner_texts()] == ['Inbox', 'Done'], 'the way back, and Done', pane.locator('.msgback').inner_text())
        else:
            seg = pg.locator('.msgtabs').bounding_box(); check(seg['width'] == closed and seg['width'] <= pg.locator('.msgcol').bounding_box()['width'] - 38, 'the tabs keep their own width beside it', [closed, seg])
            check(face(row(pg, 20), 'backgroundColor') == PALE and face(pane, 'backgroundColor') == PALE and row(pg, 20).get_attribute('aria-current') == 'true', 'the open row and its message are pale pink')
        shot(pg, 'inbox-open')
        if PHONE:
            pane.locator('.backlink').click(); pg.wait_for_timeout(200)
            check(pg.locator('.msglist').is_visible() and not pane.is_visible() and pg.evaluate("document.activeElement.closest('.msg').dataset.id") == '20', 'back on its row'); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(200)
        pane.locator('.msgdone:visible').click(); pg.wait_for_timeout(300)
        check(not pane.is_visible() and 20 not in ids(pg) and pg.locator('.msgbox').bounding_box()['width'] == pg.locator('.msglist').bounding_box()['width'] + 4, 'Done: it closes and the list has the whole width', ids(pg))
        go(pg, 'done'); check(label(pg, 20).endswith('· now · Not answered yet') and button(pg, 20) == ['See it'], 'in Done, still waiting, it says so', label(pg, 20)); shot(pg, 'inbox-done-waiting'); ctx.close()
        ctx, pg = start(all_kinds())
        row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(300); pane = pg.locator('.msgpane'); pane.locator('.withsax').first.click(); pg.wait_for_timeout(500)
        check(sent(pg, 'team_invite_answer') == [{'p_invite': 'ti1', 'p_accept': True}] and WORDS['en']['team.accepted'].replace('{business}', 'Box Brats') in text(pane) and pane.locator('button', has_text='Decline').count() == 0, 'Accept: once, and it says so in place of the buttons', text(pane))
        check(pane.locator('.msgdone:visible').is_enabled(), 'and Done can still be pressed')
        shot(pg, 'inbox-open-accepted')
        go(pg, 'everything'); check(20 not in ids(pg), 'answered, it’s Done', ids(pg)); go(pg, 'done')
        check(ids(pg) == [20] and button(pg, 20) == [] and 'Not answered' not in label(pg, 20), 'with no button')
        row(pg, 20).locator('.msgdone').click(); pg.wait_for_timeout(300); go(pg, 'priority')
        check(20 in ids(pg) and button(pg, 20) == [], 'put back after it was answered: no dead Accept', button(pg, 20))
        row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(300)
        check('This request is no longer open.' in text(pane) and pane.locator('button', has_text='Accept').count() == 0, 'nor when it’s opened', text(pane)); shot(pg, 'inbox-open-answered'); ctx.close()
        ctx, pg = start(all_kinds()); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(300); pg.evaluate("window.__rpcFailIf = n => n === 'team_invite_answer'")
        pane = pg.locator('.msgpane'); pane.locator('button', has_text='Decline').click(); pg.wait_for_timeout(500)
        check(len(sent(pg, 'team_invite_answer')) == 1 and pane.locator('[role=alert]:visible').inner_text() == WORDS['en']['settings.not_saved'] and pane.locator('button', has_text='Decline').is_enabled(), 'an answer that doesn’t save says so, sent once, to press again', text(pane)); shot(pg, 'inbox-open-failed')
        pg.evaluate("window.__rpcFailIf = null; window.__hold = { team_invite_answer: 1 }"); pane.locator('button', has_text='Decline').click(); pg.wait_for_timeout(900)
        check('You said no. Nothing changed.' in text(pane) and pg.evaluate("window.__MOCK.teamInvites[0].answer") == 'declined', 'saved with its answer lost: it finds out', text(pane)); ctx.close()

        # ---- the browser's Back, and a message's own address ----
        invite = lambda i, n: msg(i, 'team_invite', ago(days=2, minutes=n), **{'from': ANA}, business=BB, points={'kind': 'team_invite', 'id': 'gone'}, detail={'invite': 'gone'})
        opened = lambda pg: pg.locator('.msgpane').is_visible()
        far = MANY(65) + [invite(7, 1), invite(6, 2)] + MANY(5, 200)
        ctx, pg = start(far, path='help', team=(), boards=()); pg.evaluate("location.hash = '#/notes'"); pg.wait_for_timeout(500); go(pg, 'everything')
        pg.locator('.msghead .iconbtn').click(); box = pg.locator('.msgsheet' if PHONE else '.msgfilter')
        for x in ('boards', 'other'): box.locator(f'[data-type={x}]').check(); pg.wait_for_timeout(300)
        box.locator('.btn').click()
        for _ in range(2): pg.locator('.msgunder .more').click(); pg.wait_for_timeout(300)
        row(pg, 7).scroll_into_view_if_needed(); pg.evaluate('scrollBy(0, 60)'); pg.wait_for_timeout(100); y, n, asked = pg.evaluate('scrollY'), len(ids(pg)), len(sent(pg, 'inbox_page'))
        same = lambda: [pg.evaluate('location.hash'), len(ids(pg)), abs(pg.evaluate('scrollY') - y) < 2, pg.locator('.msgtabs .on').get_attribute('data-tab'), pg.locator('.msgpick').count(), len(sent(pg, 'inbox_page')), opened(pg)]
        place = ['#/notes', n, True, 'everything', 2, asked, False]
        if PHONE:
            row(pg, 7).locator('.msgline').click(); pg.wait_for_timeout(300); check(opened(pg) and pg.evaluate('[location.hash, scrollY]') == ['#/notes/7', 0], 'opened from far down, it has its own address', pg.url)
            pg.go_back(); pg.wait_for_timeout(400); check(same() == place and n > 60, 'Back: the list, at the same tab, filter and place, with nothing read again', [same(), place])
            pg.go_forward(); pg.wait_for_timeout(400); check(opened(pg) and pg.url.endswith('#/notes/7'), 'Forward: the message again', pg.url)
            pg.locator('.msgpane .backlink').click(); pg.wait_for_timeout(400); check(same() == place, '‹ Inbox does the same', same())
            row(pg, 6).locator('.msgline').click(); pg.wait_for_timeout(300); pg.locator('.msgpane .msgdone:visible').click(); pg.wait_for_timeout(400)
            check(6 not in ids(pg) and pg.evaluate('location.hash') == '#/notes' and abs(pg.evaluate('scrollY') - y) < 200, 'Done from the message: the list where it was', [pg.url, pg.evaluate('scrollY'), y])
            pg.locator('.msg[data-id="7"] .msgline').click(); pg.wait_for_timeout(300); pg.evaluate("location.hash = '#/help/x'"); pg.wait_for_timeout(500); pg.go_back(); pg.wait_for_timeout(700)
            check(opened(pg) and pg.url.endswith('#/notes/7'), 'Back from a page they went to from it: the message', pg.url)
            pg.go_back(); pg.wait_for_timeout(400); check(not opened(pg) and pg.url.endswith('#/notes') and len(ids(pg)) > 20, 'and Back again: the list', pg.url)
            pg.go_back(); pg.wait_for_timeout(500); check(pg.url.endswith('#/help'), 'then where they were before the inbox', pg.url)
        else:
            row(pg, 7).locator('.msgline').click(); pg.wait_for_timeout(300); check(opened(pg) and pg.url.endswith('#/notes'), 'beside the list, it’s no step in the history', pg.url)
            pg.go_back(); pg.wait_for_timeout(500); check(pg.url.endswith('#/help'), 'Back leaves the inbox', pg.url)
        ctx.close()
        ctx, pg = start(far, path='help', team=(), boards=()); pg.evaluate("location.hash = '#/notes/7'"); pg.wait_for_timeout(700)
        check(opened(pg) and sent(pg, 'inbox_read') == [{'p_id': 7}], 'a link straight to one that isn’t on the first page opens it', pg.url)
        pg.go_back(); pg.wait_for_timeout(500); check(pg.url.endswith('#/help'), 'Back: where they came from', pg.url)
        pg.evaluate("location.hash = '#/notes/7'"); pg.wait_for_timeout(700)
        if PHONE: pg.locator('.msgpane .backlink').click(); pg.wait_for_timeout(300); check(not opened(pg) and pg.url.endswith('#/notes') and len(ids(pg)) > 0, '‹ Inbox: the list', pg.url); pg.go_back(); pg.wait_for_timeout(500); check(pg.url.endswith('#/help'), 'and Back from there: where they came from', pg.url)
        ctx.close()
        ctx, pg = start([dict(x, done=x['id'] == 20) for x in all_kinds()], path='notes/20'); check(opened(pg) and pg.locator('.msgpane .msgdone:visible').inner_text().strip() == 'Put back', 'a link to one that’s Done: open, with Put back', text(pg.locator('main'))[:200]); ctx.close()
        ctx, pg = start(all_kinds(), path='help'); pg.evaluate("location.hash = '#/notes/19'"); pg.wait_for_timeout(900); check(pg.url.endswith('#/post/p1/r1') and sent(pg, 'inbox_read') == [{'p_id': 19}], 'a link to one that’s about a post: the post', pg.url)
        pg.go_back(); pg.wait_for_timeout(400); check(pg.url.endswith('#/help'), 'and Back: where they came from', pg.url); ctx.close()
        ctx, pg = start(all_kinds(), path='notes/999'); check(len(ids(pg)) == 7 and pg.url.endswith('#/notes') and not opened(pg), 'a link to one that isn’t there: the inbox', pg.url)
        check(text(pg.locator('.msgnote')) == 'This isn’t here any more It may have been taken down, or the link was copied wrong.', 'and it says why', text(pg.locator('.msgnote'))); shot(pg, 'inbox-lost'); go(pg, 'everything'); check(text(pg.locator('.msgnote')) == '', 'until they look at something else'); ctx.close()
        ctx, pg = start(all_kinds(), path='notes/20', before="window.__rpcFailIf = n => n === 'inbox_page';"); check(failed(pg, '.msgunder') and pg.url.endswith('#/notes/20'), 'a link that can’t load says so', text(pg.locator('main')))
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.msgunder .searchbox button').click(); pg.wait_for_timeout(400); check(opened(pg), 'and Try again opens it'); ctx.close()

        # ---- one that isn't on the first page is a message like any other ----
        late = lambda place='everything', done=False: dict(msg(20, 'team_invite', ago(days=3), business=BB, points={'kind': 'team_invite', 'id': 'ti1'}, detail={'invite': 'ti1', 'title': 'Booker'}), place=place, done=done)
        pane = lambda pg: pg.locator('.msgpane')
        answers = lambda pg: [x.strip() for x in pane(pg).locator('.btns .btn:not(.msgdone):visible').all_inner_texts()]
        for what, box in (('of Everything only', [late()]), ('past the first page', MANY(40) + [late('priority')]), ('in Done, past the first page', [dict(x, done=True) for x in MANY(40) + [late()]])):
            ctx, pg = start(box, path='notes/20', wait=1500)
            check(answers(pg) == ['Accept', 'Decline'] and 'Loading' not in text(pane(pg)), f'a link to an invite {what}: Accept and Decline', text(pane(pg)))
            if what == 'of Everything only': shot(pg, 'inbox-link-invite')
            dn = box[-1]['done']; pg.evaluate("window.__rpcFailIf = n => n === 'inbox_done'"); pane(pg).locator('.msgdone:visible').click(); pg.wait_for_timeout(700)
            check(row(pg, 20).locator('[role=alert]').all_inner_texts() == [WORDS['en']['inbox.back_failed' if dn else 'inbox.done_failed']] and 'All done' not in text(pg.locator('main')), f'{what}: Done or Put back that doesn’t save comes back and says so', text(pg.locator('main'))[:200])
            check(face(row(pg, 20).locator('[role=alert]'), 'color') == RED, f'{what}: in red, never the app’s pink', face(row(pg, 20).locator('[role=alert]'), 'color'))
            if dn is False and box[-1]['place'] == 'everything': shot(pg, 'inbox-done-failed')
            ctx.close()
        if PHONE:
            ctx, pg = start([late()] + MANY(3), tab='everything'); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(300); pg.reload(); pg.wait_for_timeout(1500)
            check(answers(pg) == ['Accept', 'Decline'], 'opened from Everything, and the page reloaded: the same', text(pane(pg))); ctx.close()
        ctx, pg = start([late()], path='notes/20', wait=1500, before="window.__rpcFailIf = n => n === 'my_team_invites';"); check(failed(pg, '.msgpane', WORDS['en']['inbox.invites_failed']), 'its own read failing says so', text(pane(pg)))
        pg.evaluate('window.__rpcFailIf = null'); pg.evaluate("document.querySelector('.msgpane .searchbox button')?.click()"); pg.wait_for_timeout(300); check(answers(pg) == ['Accept', 'Decline'], 'and Try again brings its buttons', text(pane(pg))); ctx.close()

        # ---- an answer that's still being saved ----
        ctx, pg = start(all_kinds(), tab='everything', limit=5000); pg.evaluate("window.__hold = { board_invite_answer: 1 }"); join = row(pg, 17).locator('.msgact')
        join.click(); pg.wait_for_timeout(40); row(pg, 12).locator('.msgdone').click(); pg.wait_for_timeout(80); check(join.is_disabled(), 'another row marked Done: Join still can’t be pressed twice')
        go(pg, 'priority'); go(pg, 'everything'); check(join.is_disabled(), 'nor after another tab'); ctx.close()
        ctx, pg = start(all_kinds(), limit=3000); pg.evaluate("window.__hold = { team_invite_answer: 1 }"); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(200)
        pane(pg).locator('button', has_text='Accept').click(); pg.wait_for_timeout(40)
        if PHONE: pg.go_back(); pg.wait_for_timeout(200); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(200)
        else: row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(100)
        check(pane(pg).locator('.btns .btn:not(.msgdone):disabled').count() == 2, 'opened again while Accept is saving: neither can be pressed', text(pane(pg)))
        pg.evaluate("window.__release('team_invite_answer')"); pg.wait_for_timeout(300); check(answers(pg) == [] and WORDS['en']['team.accepted'].replace('{business}', 'Box Brats') in text(pane(pg)) and len(sent(pg, 'team_invite_answer')) == 1, 'then it says what came of it', text(pane(pg))); ctx.close()
        two = all_kinds() + [msg(21, 'team_invite', ago(hours=1), business=LC, points={'kind': 'team_invite', 'id': 'ti2'}, detail={'invite': 'ti2'})]
        both = (TEAM, dict(TEAM, id='ti2', business_id='z2'))
        if not PHONE:
            ctx, pg = start(two, team=both); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(200); pane(pg).locator('button', has_text='Accept').click(); pg.wait_for_timeout(300); row(pg, 21).locator('.msgline').click(); pg.wait_for_timeout(200)
            check(20 not in ids(pg) and 21 in ids(pg), 'answered, then another opened straight after: the answered one leaves the list', ids(pg)); ctx.close()
            ctx, pg = start(two, team=both, limit=3000); pg.evaluate("window.__hold = { team_invite_answer: 1 }"); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(200); pane(pg).locator('button', has_text='Accept').click(); pg.wait_for_timeout(40)
            row(pg, 21).locator('.msgline').click(); pg.wait_for_timeout(100); pg.evaluate("window.__release('team_invite_answer')"); pg.wait_for_timeout(300)
            check(20 not in ids(pg) and answers(pg) == ['Accept', 'Decline'] and 'Loud Cousins' in text(pane(pg)) and 'Box Brats' not in text(pane(pg)), 'an answer that saves after another is opened leaves that one’s buttons alone', [ids(pg), text(pane(pg))]); ctx.close()

        # ---- a board invite joins from its row, with the boards page's own call ----
        ctx, pg = start(all_kinds()); go(pg, 'everything'); row(pg, 17).locator('.msgact').click(); pg.wait_for_timeout(500)
        check(sent(pg, 'board_invite_answer') == [{'p_invite': 'bi1', 'p_accept': True}] and pg.evaluate('location.hash') == '#/boards/bd2', 'Join: the same call, then the board', pg.url); ctx.close()
        ctx, pg = start(all_kinds(), boards=()); go(pg, 'everything'); check(button(pg, 17) == [], 'one answered already has no Join', button(pg, 17)); ctx.close()
        ctx, pg = start(all_kinds()); go(pg, 'everything'); pg.evaluate("window.__rpcFailIf = n => n === 'board_invite_answer'"); row(pg, 17).locator('.msgact').click(); pg.wait_for_timeout(500)
        check(row(pg, 17).locator('[role=alert]').inner_text() == WORDS['en']['settings.not_saved'] and button(pg, 17) == ['Join'] and len(sent(pg, 'board_invite_answer')) == 1, 'a Join that doesn’t save says so', text(row(pg, 17))); ctx.close()
        # what waits can't be read
        ctx, pg = start(all_kinds(), before="window.__rpcFailIf = n => n === 'my_team_invites';")
        check(failed(pg, '.msgnote', WORDS['en']['inbox.invites_failed']) and button(pg, 20) == [] and len(ids(pg)) == 7, 'the invites can’t be read: it says so, the messages still show, and none offers what may be gone', text(pg.locator('.msgnote')))
        shot(pg, 'inbox-invites-failed'); row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(200)
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.msgpane .searchbox button').click(); pg.wait_for_timeout(300)
        check(pg.locator('.msgpane button', has_text='Accept').count() == 1 and pg.locator('.msgnote > *').count() == 0, 'Try again in the message: Accept is there', text(pg.locator('.msgpane'))); ctx.close()

        # ---- more than a page, and invites further down than the first ----
        old = [msg(5, 'team_invite', ago(days=30), business=BB, points={'kind': 'team_invite', 'id': 'ti1'}, detail={'invite': 'ti1'}), msg(4, 'board_invite', ago(days=31), **{'from': ANA}, board=SYNC, points={'kind': 'board_invite', 'id': 'bi1'})]
        ctx, pg = start(MANY(65) + old, tab='everything')
        check(len(ids(pg)) == 32 and ids(pg)[:2] == [4, 5] and button(pg, 5) == ['See it'] and button(pg, 4) == ['Join'], 'invites that still wait are at the top, however old', ids(pg)[:4])
        more = pg.locator('.msgunder .more'); check(more.inner_text() == 'Show more', 'and there’s more'); shot(pg, 'inbox-more')
        nxt = lambda: [a for a in sent(pg, 'inbox_page') if a['p_before'] and a['p_types'] is None]
        more.click(); pg.wait_for_timeout(300); check(len(ids(pg)) == 62 and len(nxt()) == 1, 'Show more: the next thirty', len(ids(pg)))
        pg.evaluate("window.__rpcFailIf = n => n === 'inbox_page'"); more.click(); pg.wait_for_timeout(300)
        check(len(ids(pg)) == 62 and failed(pg, '.msgunder'), 'more that can’t be read: it says so, and what’s there stays', len(ids(pg))); shot(pg, 'inbox-more-failed')
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('.msgunder [role=alert] button').click(); pg.wait_for_timeout(300)
        check(len(ids(pg)) == 67 == len(set(ids(pg))) and more.count() == 0, 'Try again: the rest, each once', len(ids(pg))); ctx.close()
        ctx, pg = start(MANY(33) + [dict(x, done=True) for x in old]); check(len(ids(pg)) == 30, 'one they marked Done doesn’t come back to the top', len(ids(pg)))
        for i in range(30): pg.locator('.msg:visible .msgdone').first.click()
        pg.wait_for_timeout(600); check(len(ids(pg)) == 3, 'a page all Done: the next one comes by itself', len(ids(pg))); ctx.close()

        # ---- reads that fail, and the way back ----
        ctx, pg = start(all_kinds(), before="window.__rpcFailIf = n => /^inbox/.test(n);")
        check(pg.locator('main h1').inner_text() == 'Inbox' and pg.locator('.msgunder [role=alert]').inner_text().split('\n')[0] == FAILED[0] and failed(pg, '.msgunder') and 'All done' not in text(pg.locator('main')) and len(sent(pg, 'inbox_page')) == 3, 'a read that fails three times says so, never an empty inbox', text(pg.locator('main')))
        shot(pg, 'inbox-failed'); pg.evaluate('window.__rpcFailIf = null'); pg.locator('.msgunder [role=alert] button').click(); pg.wait_for_timeout(400)
        check(len(ids(pg)) == 7 and number(pg) == 5, 'Try again: the inbox', ids(pg)); ctx.close()
        ctx, pg = start(all_kinds(), before="window.__hold = { inbox_page: 1 };", wait=300, limit=4000); check('Loading' in text(pg.locator('main')), 'until it answers, it’s loading'); shot(pg, 'inbox-loading'); ctx.close()

        # ---- kinds this page doesn't know, former members, and one no longer there to answer ----
        odd = [msg(8, 'brand_new_kind', ago(minutes=3), **{'from': ANA}), msg(7, 'inbox_welcome', ago(minutes=4), place='priority'), msg(6, 'board_mention', ago(minutes=5)),
               msg(20, 'team_invite', ago(minutes=6), business=BB, gone=True, points={'kind': 'team_invite', 'id': 'ti1'}), msg(3, 'toString', ago(minutes=7)), msg(2, 'holiday_over', ago(minutes=8), detail=None)]
        ctx, pg = start(odd, tab='everything')
        check(ids(pg) == [8, 7, 6, 20, 3, 2] and row(pg, 8).locator('.msgline > span').first.inner_text() == 'There’s a message for you' and label(pg, 8) == 'Message · 3 min', 'a kind it doesn’t know is a plain row, and the list goes on', [ids(pg), label(pg, 8)])
        check(button(pg, 20) == [] and row(pg, 6).locator('.msgline').get_attribute('href') == '#/boards', 'one no longer open has no button; one with its board gone goes to the boards', button(pg, 20)); shot(pg, 'inbox-odd')
        row(pg, 8).locator('.msgline').click(); pg.wait_for_timeout(300)
        check(WORDS['en']['inbox.plain_body'] in text(pg.locator('.msgpane')) and sent(pg, 'inbox_read') == [{'p_id': 8}], 'opened, it says how to see it', text(pg.locator('.msgpane'))); shot(pg, 'inbox-open-plain')
        pg.mouse.move(0, 0); pg.wait_for_timeout(100)   # the click on the row can leave the mouse over the button, which shows its hover colour
        again = pg.locator('.msgpane button', has_text='Reload'); check(again.count() == 1 and face(again, 'backgroundColor') == 'rgb(249, 168, 212)' and text(pg.locator('.msgpane h2')) == 'There’s a message for you', 'with a pink Reload')
        if again.count():
            pg.evaluate("window.__here = true"); again.click(); pg.wait_for_timeout(1500)
            check(pg.evaluate("window.__here === undefined") and pg.evaluate('location.hash') == '#/notes/8', 'Reload reads the page again, at the same message', pg.url)
        ctx.close()

        # ---- the number: coming back to the tab, a late count, and another person on this browser ----
        ctx, pg = start(all_kinds(), path='help'); check(number(pg) == 5, 'on any page', number(pg))
        pg.evaluate("window.__MOCK.inbox.forEach(m => { if (m.id > 14) m.read = true; }); document.dispatchEvent(new Event('visibilitychange'))"); pg.wait_for_timeout(300)
        check(number(pg) == 1, 'coming back to the tab: read again', number(pg)); ctx.close()
        ctx, pg = start(all_kinds()); pg.evaluate("window.__hold = { inbox_count: 1 }; document.dispatchEvent(new Event('visibilitychange'))"); pg.wait_for_timeout(50)
        row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(100); pg.evaluate("window.__release('inbox_count')"); pg.wait_for_timeout(200)
        check(number(pg) == 4, 'a count asked for before a press doesn’t undo it', number(pg)); ctx.close()
        ctx, pg = start(all_kinds()); pg.evaluate("window.__hold = { inbox_done: 1 }"); row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(50)
        pg.evaluate("window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null)"); pg.wait_for_timeout(200)
        pg.evaluate("""() => { const M = window.__MOCK; M.inbox = [Object.assign({}, M.inbox[2], { id: 77, read: false, done: false })];
          M.session = { user: { id: 'u2', email: 'nell@example.com' } }; window.__authCb('SIGNED_IN', M.session); }""")
        pg.wait_for_timeout(900); pg.evaluate("window.__release('inbox_done')"); pg.wait_for_timeout(300)
        check(number(pg) == 1, 'another person signed in: their number, and nothing of the last one’s', number(pg)); ctx.close()

        # ---- a business's own inbox keeps its page ----
        ctx, pg = start(all_kinds(), path='b/boxbrats/inbox'); check(pg.locator('.inbox').count() == 0, 'a business’s inbox is its own page'); ctx.close()

        # ---- Japanese and Spanish ----
        for lang in ('ja', 'es-419'):
            w = WORDS[lang]; ctx, pg = start(all_kinds(), lang=lang, tab='everything'); lines = text(pg.locator('main'))
            check(pg.locator('main h1').inner_text() == w['inbox.heading'] and all(w[k] in lines for k in ('inbox.priority', 'inbox.k_board_request', 'inbox.k_holiday_over', 'common.done')) and 'inbox.' not in lines, f'{lang}: its words', lines[:300])
            shot(pg, f'inbox-everything-{lang}')
            row(pg, 20).locator('.msgline').click(); pg.wait_for_timeout(250); shot(pg, f'inbox-open-{lang}')
            if PHONE: pg.locator('.msgpane .backlink').click()
            pg.locator('.msghead .iconbtn').click(); pg.wait_for_timeout(200); shot(pg, f'inbox-filter-{lang}'); box = pg.locator('.msgsheet' if PHONE else '.msgfilter')
            box.locator('[data-type=events]').check(); pg.wait_for_timeout(300); box.locator('.btn').click(); pg.wait_for_timeout(200); shot(pg, f'inbox-filtered-empty-{lang}')
            pg.locator('.msgchips .link').click(); pg.wait_for_timeout(300); pg.evaluate("window.__rpcFailIf = n => n === 'inbox_done'"); row(pg, 18).locator('.msgdone').click(); pg.wait_for_timeout(400); shot(pg, f'inbox-done-failed-{lang}')
            pg.evaluate("window.__rpcFailIf = null"); go(pg, 'done'); shot(pg, f'inbox-done-empty-{lang}'); ctx.close()
            ctx, pg = start([], lang=lang); check(w['inbox.none'] in text(pg.locator('main')), f'{lang}: nothing left'); shot(pg, f'inbox-empty-{lang}'); ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
