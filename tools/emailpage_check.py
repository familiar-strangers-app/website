import re
# The pages links in our emails open, signed out (/app/email.html): stop, choices, confirm, and a dead link.
#  - stop: says what stopped, in plain words; "Get their invites again" asks for a confirm email, never turns it on
#  - choices: that sender's switches and "All emails" only; off saves at once; on sends a confirm email and the
#    switch stays off until then
#  - confirm: says what's back on; an old link says so
#  - a failed connection offers "Try again", never "this link doesn't work"
#  - the invite email's tracked link records the click on the public event page
# python3 tools/emailpage_check.py [width]   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE as ROOT
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
BASE = ROOT + '/app/'
TOK = '33333333-3333-4333-8333-333333333333'
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_page(qs, rpc, rpc_fail=0):
        ctx = b.new_context(viewport={'width': W, 'height': 900})
        ctx.add_init_script('window.__MOCK=' + json.dumps({'session': None, 'tables': {}, 'rpc': rpc}) + (f';window.__rpcFail={rpc_fail};' if rpc_fail else ''))
        ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
        pg.goto(BASE + 'email.html' + qs); pg.wait_for_timeout(1200)
        return ctx, pg, pe
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    wide = lambda pg: pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')

    # 1. one click from "Stop invites from …"
    ctx, pg, pe = open_page('?stop=' + TOK, {'email_stop': {'ok': True, 'sender': 'Northside Records', 'kind': 'invites'},
                                            'email_choice_set': {'ok': True, 'status': 'sent'}})
    txt = pg.locator('main').inner_text()
    check('stop: says what changed', 'Done' in txt and "You won’t get invites from Northside Records." in txt and 'sign-in emails always come through' in txt, txt)
    check('stop: never says unsubscribed', 'unsubscri' not in txt.lower())
    check('stop: stopped through the database', rpcs(pg, 'email_stop') == [{'p_token': TOK}])
    check('stop: a member is pointed to a holiday in Settings, after the stop', pg.locator('a[href="./#/settings/emails"]', has_text='Only wanted a break? Sign in and take a holiday from them in Settings instead.').count() == 1
          and txt.index("You won’t get invites") < txt.index('Only wanted a break?'), txt)
    check('stop: link to the choices', pg.locator(f'a[href="email.html?t={TOK}"]', has_text='Choose who you hear from').count() == 1)
    pg.screenshot(path=f'/tmp/k/email_stop_{W}.png', full_page=True)
    pg.get_by_role('button', name='Get their invites again').click(); pg.wait_for_timeout(500)
    check('stop: "get again" asks for a confirm email', rpcs(pg, 'email_choice_set') == [{'p_token': TOK, 'p_what': 'invites', 'p_on': True}]
          and 'We’ve sent you an email to check it’s you' in pg.locator('main').inner_text())
    check('stop: fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()

    # batch 3 (ticket 19): the one-click stop still stops, and a blip on the way doesn't stop it stopping (it retries)
    ctx, pg, pe = open_page('?stop=' + TOK, {'email_stop': {'ok': True, 'sender': 'Northside Records', 'kind': 'invites'}}, rpc_fail=1)
    pg.wait_for_timeout(1500)
    check('stop: a failed first try is tried again, and stops', rpcs(pg, 'email_stop') == [{'p_token': TOK}, {'p_token': TOK}]
          and "You won’t get invites from Northside Records." in pg.locator('main').inner_text(), pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()
    # someone not on the app: one click stops that sender (or every email); nothing to undo or choose, no holiday
    ctx, pg, pe = open_page('?stop=' + TOK, {'email_stop': {'ok': True, 'guest': True, 'all': False, 'sender': 'Northside Records', 'kind': 'invites'}})
    txt = pg.locator('main').inner_text()
    check('guest stop: one click stops, and says so', rpcs(pg, 'email_stop') == [{'p_token': TOK}] and 'Northside Records' in txt and 'Done' in txt, txt)
    check('guest stop: the stop only (no holiday, no switching back from here)', 'holiday' not in txt.lower() and pg.get_by_role('button').count() == 0
          and pg.locator('.holidayinstead').count() == 0, txt)
    check('guest stop: fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()

    # ticket 35: the stop link in an event reminder turns reminders off, and points to Settings to turn them back on
    ctx, pg, pe = open_page('?stop=' + TOK, {'email_stop': {'ok': True, 'kind': 'reminders'}})
    txt = pg.locator('main').inner_text()
    check('reminder stop: one click stops reminders, and says so', rpcs(pg, 'email_stop') == [{'p_token': TOK}] and 'Done' in txt
          and 'You won’t get event reminders by email any more.' in txt and 'invites' not in txt.lower(), txt)
    check('reminder stop: back on is in Settings, nothing to choose here', pg.locator('a[href="./#/settings/emails"]', has_text='Changed your mind? Sign in and turn them back on in Settings.').count() == 1
          and pg.get_by_role('button').count() == 0 and pg.locator(f'a[href="email.html?t={TOK}"]').count() == 0, txt)
    check('reminder stop: fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()

    # 2. the choices for that sender, signed out
    choices = {'ok': True, 'sender_kind': 'business', 'follows': True, 'sender': 'Northside Records', 'email': 't••@example.com',
               'invites': True, 'news': False, 'all': True}
    ctx, pg, pe = open_page('?t=' + TOK, {'email_choices': choices, 'email_choice_set': {'ok': True, 'status': 'off'}})
    txt = pg.locator('main').text_content()
    check('choices: this sender and all emails only', 'From Northside Records' in txt and 'Event invites' in txt and 'Announcements' in txt
          and 'From Familiar Strangers' in txt and 'All emails' in txt and 'For t••@example.com' in txt, txt)
    check('choices: sign in to see everyone', pg.locator('a', has_text='To see everyone you hear from, sign in').count() == 1)
    pg.screenshot(path=f'/tmp/k/email_choices_{W}.png', full_page=True)
    pg.locator('label.switchrow', has_text='Event invites').click(); pg.wait_for_timeout(500)
    check('choices: off saves at once', rpcs(pg, 'email_choice_set')[-1] == {'p_token': TOK, 'p_what': 'invites', 'p_on': False}
          and not pg.locator('label.switchrow', has_text='Event invites').locator('input').is_checked())
    pg.evaluate("window.__MOCK.rpc.email_choice_set = {ok: true, status: 'sent'}")
    pg.locator('label.switchrow', has_text=re.compile(r'^\s*Announcements')).click(); pg.wait_for_timeout(500)
    check('choices: on sends a confirm email and stays off until then', rpcs(pg, 'email_choice_set')[-1] == {'p_token': TOK, 'p_what': 'news', 'p_on': True}
          and not pg.locator('label.switchrow', has_text=re.compile(r'^\s*Announcements')).locator('input').is_checked()
          and 'We’ve sent you an email' in pg.locator('main').inner_text())
    check('choices: fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()

    # a person (not a business) has invites only
    ctx, pg, pe = open_page('?t=' + TOK, {'email_choices': dict(choices, sender_kind='person', follows=False, sender='Ana Ruiz', news=None)})
    check('choices: a person has no news switch', pg.locator('label.switchrow', has_text=re.compile(r'^\s*Announcements')).count() == 0 and 'From Ana Ruiz' in pg.locator('main').text_content())
    errs.extend(pe); ctx.close()

    # 3. the confirm email's link
    ctx, pg, pe = open_page('?confirm=' + TOK, {'email_confirm': {'ok': True, 'what': 'invites', 'sender': 'Northside Records'}})
    check('confirm: says what is back on', 'Invites from Northside Records are back on.' in pg.locator('main').inner_text())
    pg.screenshot(path=f'/tmp/k/email_confirmed_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page('?confirm=' + TOK, {'email_confirm': {'ok': False}})
    check('confirm: an old link says so', 'run out or was already used' in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()

    # 4. dead links and failed connections
    ctx, pg, pe = open_page('', {})
    check('no token: this link doesn’t work', 'This link doesn’t work' in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page('?stop=' + TOK, {'email_stop': {'ok': False}})
    check('unknown token: this link doesn’t work', 'This link doesn’t work' in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page('?stop=' + TOK, {'email_stop': {'ok': True, 'sender': 'X'}}, rpc_fail=9)
    pg.wait_for_timeout(5000)
    txt = pg.locator('main').inner_text()
    check('no connection: try again, never "doesn’t work"', 'Couldn’t reach Familiar Strangers' in txt and 'doesn’t work' not in txt
          and pg.get_by_role('button', name='Try again').count() == 1, txt)
    errs.extend(pe); ctx.close()

    # 5. Japanese
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='ja-JP')
    ctx.add_init_script('window.__MOCK=' + json.dumps({'session': None, 'tables': {}, 'rpc': {'email_stop': {'ok': True, 'sender': 'Northside Records'}}}))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.goto(BASE + 'email.html?stop=' + TOK); pg.wait_for_timeout(1200)
    check('Japanese stop page', 'Northside Recordsからの招待は届かなくなりました。' in pg.locator('main').inner_text())
    ctx.close()

    # 6. the invite email's event link records the click, then shows the event
    EID = '00000000-0000-4000-8000-0000000000e1'
    ctx, pg, pe = open_page('', {})
    pg.goto(BASE + f'event.html?id={EID}&i={TOK}'); pg.wait_for_timeout(1200)
    check('event link from an invite records the click', rpcs(pg, 'invite_clicked') == [{'p_token': TOK}])
    ctx.close()

print('errors:', json.dumps(errs))
sys.exit(1 if errs else 0)
