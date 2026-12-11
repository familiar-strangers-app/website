# Ticket 12: joining a business's team needs a yes.
#  - the Team screen: "Invite to the team" sends an invite with the proposed role through team_invite, never a direct
#    insert; the person isn't on the team until they answer; the invite shows as "Waiting for <name> to answer" with
#    Withdraw invite; someone who can't be invited, or is already invited, gets a plain line and nothing changes
#  - Remove goes through team_remove, never a direct delete
#  - Updates: the invite reads "<business> invited you to join its team as <role>", with Accept and Decline while it
#    waits; Accept puts you on the team; Decline leaves everything as it was; an answered or withdrawn invite has no
#    buttons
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
         'connections': [], 'offline_contacts': [], 'work_emails': [], 'groups': [], 'group_members': []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T, 'teamInvites': invites or [], 'teamRefuse': [OTTO['id']], 'notes': notes or [],
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'business_follower_count': 0, 'business_boards': [],
                    'business_wire_summary': None, 'my_boards': {'mine': [], 'other': []}}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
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
    btn = main.locator('button', has_text='Invite to the team')
    check('the Team screen has "Invite to the team"', btn.count() == 1, main.inner_text()[:300])
    btn.click(); pg.wait_for_timeout(300)
    form = main.locator('form.teaminvite')
    check('the form asks who and their role', form.is_visible() and 'who to invite' in form.inner_text().lower() and 'their role' in form.inner_text().lower(), form.inner_text() if form.count() else '')
    form.locator('input').nth(0).fill('@lee'); form.locator('input').nth(1).fill('Booker')
    form.locator('button.btn').dblclick(); pg.wait_for_timeout(1500)
    sent = rpcs(pg, 'team_invite')
    check('it sends one invite with the proposed role', len(sent) == 1 and sent[0] == {'p_business': BIZ, 'p_profile': LEE['id'], 'p_title': 'Booker'}, sent)
    check('never a direct insert on the team table', not writes(pg, 'business_members', 'insert'), writes(pg, 'business_members', 'insert'))
    check('Lee is not on the team until he answers', not any(m['profile_id'] == LEE['id'] for m in state(pg, 'tables.business_members')))
    check('it says the invite went', "Invite sent to Lee Park" in flashed(pg), flashed(pg))
    wl = main.locator('.teamwaiting li')
    check('the invite shows as waiting, with Withdraw invite', wl.count() == 1 and 'Waiting for Lee Park to answer' in wl.inner_text() and 'Booker' in wl.inner_text()
          and wl.locator('button', has_text='Withdraw invite').count() == 1, wl.all_inner_texts())
    check('no sideways scroll', nowide(pg))
    # someone who took themselves out: a plain line, nothing waiting
    main.locator('button', has_text='Invite to the team').click(); pg.wait_for_timeout(300)
    form = main.locator('form.teaminvite')
    form.locator('input').nth(0).fill('@otto'); form.locator('button.btn').click(); pg.wait_for_timeout(1200)
    check("someone who can't be invited: a plain line", "can't invite Otto Vance" in flashed(pg) and main.locator('.teamwaiting li').count() == 1, flashed(pg))
    # Lee again: already waiting
    form.locator('input').nth(0).fill('@lee'); form.locator('button.btn').click(); pg.wait_for_timeout(1200)
    check('inviting again: "already waiting"', 'already waiting' in flashed(pg) and len(state(pg, 'teamInvites')) == 1, flashed(pg))
    # Withdraw
    main.locator('.teamwaiting button', has_text='Withdraw invite').click(); pg.wait_for_timeout(1200)
    check('Withdraw invite: kept as withdrawn, no longer waiting', state(pg, 'teamInvites')[0]['answer'] == 'withdrawn' and main.locator('.teamwaiting li').count() == 0,
          state(pg, 'teamInvites'))
    # Remove goes through team_remove
    main.locator('li.person', has_text='Sam Rivera').locator('button', has_text='Remove').click(); pg.wait_for_timeout(500)
    pg.locator('.removeteam button.btn.danger, dialog.removeteam button.danger, .removeteam button:has-text("Remove")').last.click(); pg.wait_for_timeout(1200)
    check('Remove goes through team_remove, never a direct delete', rpcs(pg, 'team_remove') == [{'p_business': BIZ, 'p_profile': SAM['id']}]
          and not writes(pg, 'business_members', 'delete'), [rpcs(pg, 'team_remove'), writes(pg, 'business_members', 'delete')])
    ctx.close()

    # 2. The member answers in Updates
    def note(i, inv, title=None, seen=False):
        return {'id': i, 'kind': 'team_invite', 'created_at': '2026-12-11T09:00:00Z', 'seen': seen, 'business_id': BIZ, 'business': 'Northside Records',
                'business_handle': 'northside', 'actor': 'Ada Lane', 'detail': {'invite': inv, 'title': title}}
    inv = [{'id': 'ti-1', 'business_id': BIZ, 'profile_id': 'u1', 'title': 'Booker', 'answer': None, 'created_at': '2026-12-11T09:00:00Z'},
           {'id': 'ti-2', 'business_id': BIZ, 'profile_id': 'u1', 'title': None, 'answer': 'withdrawn', 'created_at': '2026-12-10T09:00:00Z'}]
    ctx, pg = open_page(b, mock(role=None, invites=inv, notes=[note(1, 'ti-1', 'Booker'), note(2, 'ti-2', None, True)]), '#/notes')
    items = pg.locator('main .notelist li')
    first, second = items.nth(0), items.nth(1)
    check('the invite reads plainly, with the role', 'Northside Records invited you to join its team as Booker' in first.inner_text(), first.inner_text())
    check('an invite without a role reads plainly too', 'Northside Records invited you to join its team' in second.inner_text(), second.inner_text())
    check('Accept and Decline while it waits; none on a withdrawn one', first.locator('button', has_text='Accept').count() == 1 and first.locator('button', has_text='Decline').count() == 1
          and second.locator('button').count() == 0, [first.inner_text(), second.inner_text()])
    check('not on the team before answering', not any(m['profile_id'] == 'u1' for m in state(pg, 'tables.business_members')))
    first.locator('button', has_text='Accept').click(); pg.wait_for_timeout(1000)
    check('Accept: on the team, as team, with the role', any(m['profile_id'] == 'u1' and m['role'] == 'team' and m['title'] == 'Booker' for m in state(pg, 'tables.business_members'))
          and rpcs(pg, 'team_invite_answer') == [{'p_invite': 'ti-1', 'p_accept': True}], state(pg, 'tables.business_members'))
    check('it says so, and the buttons go', "You're on the team at Northside Records" in first.inner_text() and first.locator('button').count() == 0, first.inner_text())
    check('no sideways scroll in Updates', nowide(pg))
    ctx.close()

    ctx, pg = open_page(b, mock(role=None, invites=[dict(inv[0])], notes=[note(1, 'ti-1', 'Booker')]), '#/notes')
    first = pg.locator('main .notelist li').nth(0)
    first.locator('button', has_text='Decline').click(); pg.wait_for_timeout(1000)
    check('Decline: kept as declined, not on the team', state(pg, 'teamInvites')[0]['answer'] == 'declined'
          and not any(m['profile_id'] == 'u1' for m in state(pg, 'tables.business_members')) and 'Nothing changed' in first.inner_text(), first.inner_text())
    ctx.close()
    b.close()

check('no browser pop-ups', not popups, popups)
if errs:
    print('\n'.join(errs)); sys.exit(1)
print(f'TEAM INVITE CHECK ok ({W})')
