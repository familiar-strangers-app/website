# Settings → Who you hear from, the sender sheet, and Admin → Blocked addresses (invite emails batch).
#  - by kind (Event invites, News), snooze everything, by sender, then "All Familiar Strangers emails"
#  - each sender row says what you get and how you're linked; it opens the sheet
#  - the sheet: switches by kind, snooze 1/3/6 months or a date ("Back on …"), Save only sends what changed; Stop following
#  - Admin → Blocked addresses: partly hidden addresses, why and when, Clear by key
#  - #/settings/emails lands on the section (the signed-out page links there)
# python3 tools/hearfrom_check.py [width]
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']; biz = ns['biz']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
P2 = '00000000-0000-4000-8000-0000000000ee'
prefs = {'all': True, 'invites': True, 'news': False, 'snoozed_until': None, 'senders': [
  {'sender_kind': 'business', 'sender_id': biz['id'], 'name': biz['name'], 'handle': biz['handle'], 'picture': None, 'follows': True,
   'since': '2026-09-03T00:00:00Z', 'invites': True, 'news': True, 'muted': False, 'snoozed_until': None, 'how': 'follow'},
  {'sender_kind': 'business', 'sender_id': 'b2', 'name': 'Loop Sync', 'handle': 'loopsync', 'picture': None, 'follows': False, 'since': None,
   'invites': False, 'news': None, 'muted': True, 'snoozed_until': None, 'how': 'event'},
  {'sender_kind': 'person', 'sender_id': P2, 'name': 'Sam Kim', 'handle': 'sam', 'picture': None, 'follows': False, 'since': None,
   'invites': False, 'news': None, 'muted': False, 'snoozed_until': '2027-03-01T00:00:00Z', 'how': 'contact'}]}
blocks = [{'key': 'k1', 'email': 'j••@oldlabel.com', 'reason': 'bounced', 'why': "address doesn't exist", 'created_at': '2026-12-03T00:00:00Z', 'muted': None},
          {'key': 'k2', 'email': 'm••@gmail.com', 'reason': 'complained', 'why': None, 'created_at': '2026-12-01T00:00:00Z', 'muted': 'Loop Sync'}]
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(name)

with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    def open_page(m, hsh):
        ctx = b.new_context(viewport={'width': W, 'height': 900})
        ctx.add_init_script('window.__MOCK=' + json.dumps(m))
        ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
        pg.on('dialog', lambda d: d.accept())
        pg.goto('http://localhost:8791/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
        return ctx, pg, pe
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    wide = lambda pg: pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')
    m = copy.deepcopy(base); m['rpc']['my_email_prefs'] = prefs; m['rpc']['admin_email_blocks'] = blocks

    # 1. Settings → Who you hear from
    ctx, pg, pe = open_page(m, '#/settings/emails')
    hf = pg.locator('#emails')
    txt = hf.text_content() if hf.count() else ''
    check('section is there, in the drawn order', hf.count() == 1 and txt.index('By kind') < txt.index('Snooze everything') < txt.index('By sender') < txt.index('All Familiar Strangers emails'), txt[:300])
    check('lands on the section', pg.evaluate("Math.abs(document.getElementById('emails').getBoundingClientRect().top) < 400"))
    check('kinds show their state', hf.locator('label.switchrow', has_text='Event invites').locator('input').is_checked()
          and not hf.locator('label.switchrow', has_text='News').first.locator('input').is_checked())
    check('sender rows say what and how', 'Invites, news · you follow them' in txt and 'Muted' in txt and 'Invites off · you came to their event' in txt
          and 'Snoozed till' in txt and 'a contact' in txt, txt)
    check('sign-in emails always come through', 'Sign-in emails always come through' in txt)
    pg.screenshot(path=f'/tmp/k/hearfrom_{W}.png', full_page=True)
    hf.locator('label.switchrow', has_text='News').first.click(); pg.wait_for_timeout(400)
    check('a kind saves at once', rpcs(pg, 'set_email_kind') == [{'p_scope': 'news', 'p_on': True}])
    hf.locator('label.switchrow', has_text='All Familiar Strangers emails').click(); pg.wait_for_timeout(400)
    check('all emails off', rpcs(pg, 'set_email_kind')[-1] == {'p_scope': 'all', 'p_on': False})
    hf.get_by_role('button', name='Snooze…').click(); pg.wait_for_timeout(200)
    hf.get_by_role('button', name='3 months').click(); pg.wait_for_timeout(400)
    sn = rpcs(pg, 'set_email_snooze')
    check('snooze everything for 3 months', len(sn) == 1 and sn[0]['p_until'][:4] in ('2027',), sn)
    check('settings fits the screen', not wide(pg))

    # 2. the sender sheet
    hf.locator('.senderrow', has_text=biz['name']).click(); pg.wait_for_timeout(300)
    sheet = pg.locator('.modal .sheet')
    stxt = sheet.text_content() if sheet.count() else ''
    check('sheet opens with switches, snooze and stop following', sheet.count() == 1 and 'You follow them · linked since' in stxt and 'Snooze them' in stxt
          and sheet.locator('label.switchrow').count() == 4 and 'Job opportunities' in stxt and sheet.get_by_role('button', name='Stop following').count() == 1, stxt)
    sheet.get_by_role('button', name='1 month').click(); pg.wait_for_timeout(200)
    check('back on date, still following', 'You’ll keep following them in the app.' in sheet.text_content())
    pg.screenshot(path=f'/tmp/k/hearsheet_{W}.png')
    sheet.locator('label.switchrow', has_text='News').click()
    sheet.get_by_role('button', name='Save').click(); pg.wait_for_timeout(600)
    se = rpcs(pg, 'set_sender_email'); hf_ = rpcs(pg, 'set_hear_from')
    check('save sends only what changed', se == [{'p_sender_kind': 'business', 'p_sender_id': biz['id'], 'p_kind': 'news', 'p_on': False}]
          and len(hf_) == 1 and hf_[0]['p_kind'] == 'all' and hf_[0]['p_state'] == 'snoozed', [se, hf_])
    check('sheet closes after saving', pg.locator('.modal').count() == 0)
    # a snoozed person: end the snooze
    pg.locator('.senderrow', has_text='Sam Kim').click(); pg.wait_for_timeout(300)
    sheet = pg.locator('.modal .sheet')
    check('a person has no news switch or stop following', sheet.locator('label.switchrow').count() == 1 and sheet.get_by_role('button', name='Stop following').count() == 0)
    sheet.get_by_role('button', name='End snooze').click(); sheet.get_by_role('button', name='Save').click(); pg.wait_for_timeout(600)
    check('end a sender snooze', rpcs(pg, 'set_hear_from')[-1] == {'p_sender_kind': 'person', 'p_sender_id': P2, 'p_kind': 'all', 'p_state': None})
    errs.extend(pe); ctx.close()

    # Following: a plain list, each business opens the same sheet (with jobs and creative)
    ctx, pg, pe = open_page(m, '#/following')
    row = pg.locator('.senders .senderrow', has_text='DISCO')
    check('following: plain list, no table, no link inside the row', pg.locator('main table').count() == 0 and row.count() == 1 and row.locator('a').count() == 0, pg.locator('main').text_content()[:300])
    check('following: says what you hear', 'Event invites, News' in row.text_content() and 'Went to Thursday club' in row.text_content(), row.text_content())
    pg.screenshot(path=f'/tmp/k/following_{W}.png', full_page=True)
    row.click(); pg.wait_for_timeout(500)
    sheet = pg.locator('.modal .sheet')
    check('following: the sheet has jobs and creative', sheet.locator('label.switchrow', has_text='Job opportunities').locator('input').is_checked()
          and not sheet.locator('label.switchrow', has_text='Creative opportunities').locator('input').is_checked())
    sheet.locator('label.switchrow', has_text='Creative opportunities').click()
    sheet.get_by_role('button', name='Save').click(); pg.wait_for_timeout(700)
    w_ = [x for x in pg.evaluate('window.__writes || []') if x['table'] == 'business_follows' and x['op'] == 'update']
    check('following: jobs and creative save on the follow', w_ and w_[-1]['r'] == {'jobs': True, 'creative': True}, w_)
    check('following fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()

    # 3. Admin → Blocked addresses
    ctx, pg, pe = open_page(m, '#/admin/blocked')
    txt = pg.locator('main').text_content()
    check('blocked: partly hidden, why and when', 'j••@oldlabel.com' in txt and "Bounced: address doesn't exist" in txt and 'Marked as spam · also muted Loop Sync' in txt, txt)
    pg.screenshot(path=f'/tmp/k/blocked_{W}.png', full_page=True)
    pg.locator('.blockedlist li', has_text='j••@oldlabel.com').get_by_role('button', name='Clear').click(); pg.wait_for_timeout(500)
    check('blocked: clear by key', rpcs(pg, 'admin_email_block_clear') == [{'p_key': 'k1'}])
    check('blocked fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(m, '#/admin')
    check('admin links to blocked addresses', pg.locator('a[href="#/admin/blocked"]').count() == 1)
    errs.extend(pe); ctx.close()

print('errors:', json.dumps(errs))
sys.exit(1 if errs else 0)
