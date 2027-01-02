# Ticket 12: joining a business's team needs a yes.
#  - the Team screen: "Invite to the team" sends an invite with the proposed role through team_invite, never a direct
#    insert; the person isn't on the team until they answer; the invite shows as "Waiting for <name> to answer" with
#    Withdraw invite; someone who can't be invited, or is already invited, gets a plain line and nothing changes
#  - Remove goes through team_remove, never a direct delete
#  - the inbox: an invite reads "<business> asked you to join its team as <role>" and opens there with Accept and Decline while
#    it waits (my_team_invites says), and is reachable even when its message is older than the first page; Accept puts you
#    on the team; Decline leaves everything as it was
#  - review: the daily cap has its own plain line; a failed read of the waiting invites (Team screen) or of my invites
#    (the inbox) says so with Try again, which works; "Leave the team" on the dashboard asks first, goes through
#    team_leave and goes to the public page; its last admin gets a plain line and stays
# FS_TEST_PORT=<port> python3 tools/teaminvite_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ = U(90)
SAM = {'id': U(2), 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Rivera', 'city': 'LA', 'roles': 'Radio'}
LEE = {'id': U(3), 'handle': 'lee', 'first_name': 'Lee', 'last_name': 'Park', 'city': 'LA', 'roles': 'Writer'}
OTTO = {'id': U(4), 'handle': 'otto', 'first_name': 'Otto', 'last_name': 'Vance', 'city': 'LA', 'roles': 'Writer'}
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
BZ = {'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'city': 'Auckland', 'logo_path': None, 'parent_id': None, 'links': [], 'description': 'We put out records.'}
def mock(role='admin', invites=None, notes=None):
    members = ([{'business_id': BIZ, 'profile_id': 'u1', 'role': role}] if role else []) + [{'business_id': BIZ, 'profile_id': SAM['id'], 'role': 'team', 'title': 'A&R'}]
    T = {'profiles': [me, SAM, LEE, OTTO], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [BZ], 'business_members': members, 'business_follows': [], 'events': [], 'rsvps': [], 'event_organizers': [],
         'connections': [], 'offline_contacts': [], 'work_emails': [], 'lists': [], 'list_members': []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T, 'teamInvites': invites or [], 'teamRefuse': [OTTO['id']], 'notes': notes or [],
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'business_follower_count': 0, 'business_boards': [],
                    'business_wire_summary': None, 'my_boards': {'mine': [], 'other': []}}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
writes = lambda pg, table, op: [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and w['op'] == op]
state = lambda pg, k: pg.evaluate(f'window.__MOCK.{k}')
flashed = lambda pg: pg.evaluate("[...document.querySelectorAll('.flash, #flash, [role=status]')].map(e => e.innerText).join(' | ')")
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The admin invites: no direct insert, not on the team, waiting with Withdraw
    ctx, pg = open_page(b, mock(), '#/b/northside/team')
    main = pg.locator('main')
    btn = main.locator('button', has_text='Add to the team')
    check('the Team screen has "Add to the team"', btn.count() == 1, main.inner_text()[:300])
    btn.click(); pg.wait_for_timeout(300)
    form = main.locator('form.teaminvite')
    check('the form asks who and their role', form.is_visible() and 'who to add' in form.inner_text().lower() and 'their role' in form.inner_text().lower(), form.inner_text() if form.count() else '')
    form.locator('input').nth(0).fill('@lee'); form.locator('input').nth(1).fill('Booker')
    form.locator('button.btn').dblclick(); pg.wait_for_timeout(1500)
    sent = rpcs(pg, 'team_invite')
    check('it sends one invite with the proposed role', len(sent) == 1 and sent[0] == {'p_business': BIZ, 'p_profile': LEE['id'], 'p_title': 'Booker'}, sent)
    check('never a direct insert on the team table', not writes(pg, 'business_members', 'insert'), writes(pg, 'business_members', 'insert'))
    check('Lee is not on the team until he answers', not any(m['profile_id'] == LEE['id'] for m in state(pg, 'tables.business_members')))
    check('it says the invite went', "Request sent to Lee Park" in flashed(pg), flashed(pg))
    wl = main.locator('.teamwaiting li')
    check('the invite shows as waiting, with Withdraw invite', wl.count() == 1 and 'Waiting for Lee Park to answer' in wl.inner_text() and 'Booker' in wl.inner_text()
          and wl.locator('button', has_text='Withdraw request').count() == 1, wl.all_inner_texts())
    check('no sideways scroll', nowide(pg))
    # someone who took themselves out: a plain line, nothing waiting
    main.locator('button', has_text='Add to the team').click(); pg.wait_for_timeout(300)
    form = main.locator('form.teaminvite')
    form.locator('input').nth(0).fill('@otto'); form.locator('button.btn').click(); pg.wait_for_timeout(1200)
    check("someone who can't be invited: a plain line", "can't add Otto Vance" in flashed(pg) and main.locator('.teamwaiting li').count() == 1, flashed(pg))
    # Lee again: already waiting
    form.locator('input').nth(0).fill('@lee'); form.locator('button.btn').click(); pg.wait_for_timeout(1200)
    check('inviting again: "already waiting"', 'already waiting' in flashed(pg) and len(state(pg, 'teamInvites')) == 1, flashed(pg))
    # Withdraw
    main.locator('.teamwaiting button', has_text='Withdraw request').click(); pg.wait_for_timeout(1200)
    check('Withdraw invite: kept as withdrawn, no longer waiting', state(pg, 'teamInvites')[0]['answer'] == 'withdrawn' and main.locator('.teamwaiting li').count() == 0,
          state(pg, 'teamInvites'))
    # Remove goes through team_remove
    main.locator('li.person', has_text='Sam Rivera').locator('button', has_text='Remove').click(); pg.wait_for_timeout(500)
    pg.locator('.removeteam button.btn.danger, dialog.removeteam button.danger, .removeteam button:has-text("Remove")').last.click(); pg.wait_for_timeout(1200)
    check('Remove goes through team_remove, never a direct delete', rpcs(pg, 'team_remove') == [{'p_business': BIZ, 'p_profile': SAM['id']}]
          and not writes(pg, 'business_members', 'delete'), [rpcs(pg, 'team_remove'), writes(pg, 'business_members', 'delete')])
    ctx.close()

    # 1b. The daily cap: its own plain line, nothing waiting
    m = mock(); m['teamDailyLimit'] = True
    ctx, pg = open_page(b, m, '#/b/northside/team')
    main = pg.locator('main')
    main.locator('button', has_text='Add to the team').click(); pg.wait_for_timeout(300)
    form = main.locator('form.teaminvite')
    form.locator('input').nth(0).fill('@lee'); form.locator('button.btn').click(); pg.wait_for_timeout(1200)
    check('the daily cap: its own plain line', "That's 20 team requests today" in flashed(pg) and not state(pg, 'teamInvites'), flashed(pg))
    ctx.close()

    # 1c. The waiting invites can't be read: an error with Try again, never an empty list
    waiting = [{'id': 'ti-9', 'business_id': BIZ, 'profile_id': LEE['id'], 'title': None, 'answer': None, 'created_at': '2026-12-11T09:00:00Z'}]
    ctx, pg = open_page(b, mock(invites=waiting), '#/b/northside/team', init="window.__rpcFailIf = n => n === 'team_invites_waiting';")
    pg.wait_for_timeout(1800)
    main = pg.locator('main')
    fl = main.locator('.teamwaitingfailed')
    check("the Team screen says it couldn't load the waiting invites, with Try again", fl.count() == 1 and "Couldn't load the requests still waiting" in fl.inner_text()
          and fl.get_attribute('role') == 'alert' and fl.locator('button', has_text='Try again').count() == 1, main.inner_text()[:400])
    pg.evaluate('window.__rpcFailIf = null'); fl.locator('button', has_text='Try again').click(); pg.wait_for_timeout(1000)
    check('Try again shows them', main.locator('.teamwaitingfailed').count() == 0 and 'Waiting for Lee Park to answer' in main.locator('.teamwaiting').inner_text(),
          main.inner_text()[:400])
    ctx.close()

    # 2. The member answers in the inbox: the message opens there, with Accept and Decline while the invite waits
    def note(i, inv, title=None, seen=False, at='2026-12-11T09:00:00Z'):
        return {'id': i, 'kind': 'team_invite', 'created_at': at, 'seen': seen, 'business_id': BIZ, 'business': 'Northside Records',
                'business_handle': 'northside', 'actor': 'Ada Lane', 'detail': {'invite': inv, 'title': title}}
    inv = [{'id': 'ti-1', 'business_id': BIZ, 'profile_id': 'u1', 'title': 'Booker', 'answer': None, 'created_at': '2026-12-11T09:00:00Z'},
           {'id': 'ti-2', 'business_id': BIZ, 'profile_id': 'u1', 'title': None, 'answer': 'withdrawn', 'created_at': '2026-12-10T09:00:00Z'}]
    row = lambda pg, i: pg.locator(f'.msg[data-id="{i}"]')
    pane = lambda pg: pg.locator('.msgpane')
    ctx, pg = open_page(b, mock(role=None, invites=inv, notes=[note(1, 'ti-1', 'Booker'), note(2, 'ti-2', None, True)]), '#/notes')
    check('both messages are listed, and read plainly with and without a role', 'Northside Records asked you to join its team as Booker' in row(pg, 1).inner_text()
          and row(pg, 2).locator('.msgline > span').first.inner_text() == 'Northside Records asked you to join its team', pg.locator('main').inner_text()[:400])
    check('only the one that waits has a button', row(pg, 1).locator('.msgact').all_inner_texts() == ['See it'] and row(pg, 2).locator('.msgact').count() == 0, pg.locator('main').inner_text()[:400])
    row(pg, 2).locator('.msgline').click(); pg.wait_for_timeout(300)
    check('the other one, opened: no Accept, and it says why', pane(pg).locator('button', has_text='Accept').count() == 0 and 'This request is no longer open.' in pane(pg).inner_text(), pane(pg).inner_text())
    if W < 900: pane(pg).locator('.backlink').click(); pg.wait_for_timeout(200)
    row(pg, 1).locator('.msgact').click(); pg.wait_for_timeout(300)
    check('Accept and Decline on the waiting invite', pane(pg).locator('button', has_text='Accept').count() == 1 and pane(pg).locator('button', has_text='Decline').count() == 1, pane(pg).inner_text())
    check('not on the team before answering', not any(m['profile_id'] == 'u1' for m in state(pg, 'tables.business_members')))
    pane(pg).locator('button', has_text='Accept').click(); pg.wait_for_timeout(1000)
    check('Accept: on the team, as team, with the role', any(m['profile_id'] == 'u1' and m['role'] == 'team' and m['title'] == 'Booker' for m in state(pg, 'tables.business_members'))
          and rpcs(pg, 'team_invite_answer') == [{'p_invite': 'ti-1', 'p_accept': True}], state(pg, 'tables.business_members'))
    check('it says so, and the buttons go', "You're on the team at Northside Records" in pane(pg).inner_text() and pane(pg).locator('button', has_text='Accept').count() == 0
          and pane(pg).locator('button', has_text='Decline').count() == 0, pane(pg).inner_text())
    check('no sideways scroll in the inbox', nowide(pg))
    ctx.close()

    # an invite whose message is older than the first page is at the top all the same
    newer = [dict(note(100 + n, 'x'), kind='board_approved', board_id='bd1', board='Sync rights', created_at=f'2026-12-20T09:{n:02d}:00Z') for n in range(40)]
    ctx, pg = open_page(b, mock(role=None, invites=[dict(inv[0])], notes=newer + [note(1, 'ti-1', 'Booker')]), '#/notes')
    check('an invite older than the first page is listed, first', pg.locator('.msg').count() == 31 and pg.locator('.msg').first.get_attribute('data-id') == '1' and row(pg, 1).locator('.msgact').count() == 1,
          pg.locator('main').inner_text()[:300])
    row(pg, 1).locator('.msgact').click(); pg.wait_for_timeout(300); pane(pg).locator('button', has_text='Decline').click(); pg.wait_for_timeout(1000)
    check('Decline: kept as declined, not on the team', state(pg, 'teamInvites')[0]['answer'] == 'declined'
          and not any(m['profile_id'] == 'u1' for m in state(pg, 'tables.business_members')) and 'Nothing changed' in pane(pg).inner_text(), pane(pg).inner_text())
    ctx.close()

    # my invites can't be read: an error with Try again, never silently no buttons
    ctx, pg = open_page(b, mock(role=None, invites=[dict(inv[0])], notes=[note(1, 'ti-1', 'Booker')]), '#/notes', init="window.__rpcFailIf = n => n === 'my_team_invites';")
    pg.wait_for_timeout(1800)
    fl = pg.locator('main .msgnote [role=alert]')
    check("the inbox says it couldn't check the invites, with Try again", fl.count() == 1 and fl.locator('strong').inner_text() == 'Couldn’t check which invites are still open'
          and fl.locator('button', has_text='Try again').count() == 1, pg.locator('main').inner_text()[:300])
    check('the messages still show', 'asked you to join its team as Booker' in row(pg, 1).inner_text())
    pg.evaluate('window.__rpcFailIf = null'); fl.locator('button', has_text='Try again').click(); pg.wait_for_timeout(1000)
    check('Try again shows the invite’s button', fl.count() == 0 and row(pg, 1).locator('.msgact').count() == 1, pg.locator('main').inner_text()[:300])
    ctx.close()

    # 3. Leave the team, from the dashboard: asks first, goes through team_leave, then the public page
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/manage')
    lb = pg.locator('main button.teamleave')
    check('the dashboard has "Leave the team"', lb.count() == 1 and lb.inner_text().strip().lower() == 'leave the team', pg.locator('main').inner_text()[:300])
    lb.click(); pg.wait_for_timeout(400)
    dlg = pg.locator('dialog.leaveteam')
    check('it asks first', dlg.count() == 1 and 'leave the team at northside records?' in dlg.inner_text().lower() and not rpcs(pg, 'team_leave'), dlg.inner_text() if dlg.count() else '')
    dlg.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel changes nothing', not rpcs(pg, 'team_leave') and any(m['profile_id'] == 'u1' for m in state(pg, 'tables.business_members')))
    lb.click(); pg.wait_for_timeout(400)
    pg.locator('dialog.leaveteam button.danger').click(); pg.wait_for_timeout(1500)
    check('Leave: through team_leave, off the team, never a direct delete', rpcs(pg, 'team_leave') == [{'p_business': BIZ}]
          and not any(m['profile_id'] == 'u1' for m in state(pg, 'tables.business_members')) and not writes(pg, 'business_members', 'delete'), rpcs(pg, 'team_leave'))
    check('it says so and goes to the public page', 'You left the team at Northside Records' in flashed(pg) and pg.evaluate('location.hash') == '#/b/northside',
          [flashed(pg), pg.evaluate('location.hash')])
    ctx.close()

    # the last admin: a plain line, the dialog stays, still on the team
    ctx, pg = open_page(b, mock(role='admin'), '#/b/northside/manage')
    pg.locator('main button.teamleave').click(); pg.wait_for_timeout(400)
    pg.locator('dialog.leaveteam button.danger').click(); pg.wait_for_timeout(1000)
    dlg = pg.locator('dialog.leaveteam')
    check("the last admin is told to make someone else admin first", dlg.count() == 1 and "You're its only admin" in dlg.inner_text()
          and any(m['profile_id'] == 'u1' and m['role'] == 'admin' for m in state(pg, 'tables.business_members')), dlg.inner_text() if dlg.count() else '')
    check('no sideways scroll on the dashboard', nowide(pg))
    ctx.close()
    b.close()

check('no browser pop-ups', not popups, popups)
print('errors:', errs)
if errs: sys.exit(1)
