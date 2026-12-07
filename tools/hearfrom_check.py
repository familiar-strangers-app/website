# Settings → Who you hear from, the sender sheet, and Admin → Blocked addresses (invite emails batch).
#  - by kind (Event invites, Announcements, Promos), snooze everything, by sender, then "All Familiar Strangers emails"
#  - each sender row says what you get and how you're linked; it opens the sheet
#  - the sheet: switches by kind, snooze 1/3/6 months or a date ("Back on …"), Save only sends what changed; Stop following
#  - Admin → Blocked addresses: partly hidden addresses, why and when, Clear by key
#  - #/settings/emails lands on the section (the signed-out page links there)
#  - W4: each kind says Email and app or App only; the Promos switch; News wire filters (types, genres, territories);
#    senders from the wire join the list; a business sheet's promos (Everything / Through my filters / Off) and who
#    sends from there; a person's sheet: wherever / only from one business / off, and their businesses muted one by one
# python3 tools/hearfrom_check.py [width]
from chrome import CHROME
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
    b = p.chromium.launch(**CHROME)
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
          and not hf.locator('label.switchrow', has_text='Announcements').first.locator('input').is_checked())
    check('sender rows say what and how', 'Invites, announcements · promos · you follow them' in txt and 'Muted' in txt and 'Invites off · promos · you came to their event' in txt
          and 'Snoozed till' in txt and 'a contact' in txt, txt)
    check('sign-in emails always come through', 'Sign-in emails always come through' in txt)
    pg.screenshot(path=f'/tmp/k/hearfrom_{W}.png', full_page=True)
    hf.locator('label.switchrow', has_text='Announcements').first.click(); pg.wait_for_timeout(400)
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
    sheet.locator('label.switchrow', has_text='Announcements').click()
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

    # W4: promos and filters, with what reaches you on the wire
    P3, B3 = '00000000-0000-4000-8000-0000000000a3', '00000000-0000-4000-8000-0000000000c3'
    halfmoon = {'id': B3, 'name': 'Halfmoon Records', 'handle': 'halfmoon', 'picture': None}
    m2 = copy.deepcopy(m)
    m2['rpc']['my_wire_following'] = {
      'businesses': [{'id': biz['id'], 'name': biz['name'], 'handle': biz['handle'], 'picture': None, 'follows': True, 'mode': 'filters', 'muted': False},
                     {**halfmoon, 'follows': False, 'mode': None, 'muted': True}],
      'people': [{'id': P3, 'name': 'Ana Ruiz', 'handle': 'ana', 'picture': None, 'follows': True, 'only_from': biz['id'], 'muted': False,
                  'businesses': [{'id': biz['id'], 'name': biz['name'], 'handle': biz['handle'], 'picture': None, 'follows': True, 'muted': False},
                                 {**halfmoon, 'follows': False, 'muted': True}]}]}
    m2['rpc']['wire_prefs_get'] = {'issue_on': True, 'types': ['label'], 'genres': ['folk'], 'territories': [],
      'choices': {'types': ['label', 'publisher', 'distributor', 'management', 'agency', 'promoter', 'studio', 'venue', 'media', 'music_supervisor', 'artist'],
                  'genres': ['folk', 'soul', 'jazz'], 'territories': ['NZ', 'AU']}}
    ctx, pg, pe = open_page(m2, '#/settings/emails')
    hf = pg.locator('#emails'); txt = hf.text_content()
    check('w4: intro, and each kind says where it reaches you', 'What reaches you, in the app and by email.' in txt
          and hf.locator('label.switchrow', has_text='Event invites').locator('.pill', has_text='Email and app').count() == 1
          and hf.locator('label.switchrow', has_text='Announcements').first.locator('.pill', has_text='Email and app').count() == 1
          and hf.locator('label.switchrow', has_text='Promos').locator('.pill', has_text='App only').count() == 1
          and hf.locator('label.switchrow', has_text='All Familiar Strangers emails').locator('.pill').count() == 0, txt[:400])
    check('w4: order is kinds, filters, senders', txt.index('Promos') < txt.index('News wire filters') < txt.index('By sender'), txt[:600])
    hf.locator('label.switchrow', has_text='Promos').click(); pg.wait_for_timeout(400)
    check('w4: the Promos switch saves at once', rpcs(pg, 'wire_prefs_set') == [{'p_issue_on': False, 'p_types': None, 'p_genres': None, 'p_territories': None, 'p_source': 'settings'}], rpcs(pg, 'wire_prefs_set'))
    check('w4: filters show what is picked', hf.get_by_role('button', name='Label', exact=True).get_attribute('aria-pressed') == 'true'
          and hf.get_by_role('button', name='Publisher', exact=True).get_attribute('aria-pressed') == 'false' and hf.locator('.wirefilters .chip.on', has_text='folk').count() == 1)
    hf.get_by_role('button', name='Publisher', exact=True).click(); pg.wait_for_timeout(400)
    hf.get_by_label('Add to Genres').select_option('soul'); pg.wait_for_timeout(400)
    hf.get_by_role('button', name='Remove the tag folk').click(); pg.wait_for_timeout(400)
    ws = rpcs(pg, 'wire_prefs_set')[1:]
    check('w4: each filter change saves only its group', [(x['p_types'], x['p_genres'], x['p_territories']) for x in ws]
          == [(['label', 'publisher'], None, None), (None, ['folk', 'soul'], None), (None, ['soul'], None)], ws)
    check('w4: wire senders join the list', hf.locator('.senderrow', has_text='Halfmoon Records').count() == 1
          and 'promos off' in hf.locator('.senderrow', has_text='Halfmoon Records').text_content()
          and 'promos only from DISCO' in hf.locator('.senderrow', has_text='Ana Ruiz').text_content()
          and 'promos through your filters' in hf.locator('.senderrow:has(strong:text-is("' + biz['name'] + '"))').text_content(), txt)
    pg.screenshot(path=f'/tmp/k/hearfrom_w4_{W}.png', full_page=True)
    check('w4: settings fits the screen', not wide(pg))
    # a business: promos mode and the people who send from it
    hf.locator('.senderrow:has(strong:text-is("' + biz['name'] + '"))').click(); pg.wait_for_timeout(300)
    sheet = pg.locator('.modal .sheet'); stxt = sheet.text_content()
    check('w4: business sheet has the promo choices', sheet.get_by_label('Through my filters').is_checked() and sheet.get_by_label('Everything they send').count() == 1
          and sheet.get_by_label('Off', exact=True).count() == 1 and 'People who send from here' in stxt and 'Ana Ruiz' in stxt, stxt)
    pg.screenshot(path=f'/tmp/k/hearsheet_w4_{W}.png')
    sheet.get_by_label('Off', exact=True).check(); sheet.get_by_role('button', name='Save').click(); pg.wait_for_timeout(600)
    check('w4: muting a business', rpcs(pg, 'wire_follow_set') == [{'p_sender_kind': 'business', 'p_sender_id': biz['id'], 'p_setting': 'off', 'p_business': None, 'p_source': 'sheet'}]
          and rpcs(pg, 'set_sender_email') == [], rpcs(pg, 'wire_follow_set'))
    # a person: where their promos come from, and their businesses
    pg.locator('.senderrow', has_text='Ana Ruiz').click(); pg.wait_for_timeout(300)
    sheet = pg.locator('.modal .sheet'); stxt = sheet.text_content()
    check('w4: person sheet: wherever, only from each business, off', 'Promos from Ana Ruiz' in stxt and sheet.get_by_label('Only from DISCO').is_checked()
          and sheet.get_by_label('Only from Halfmoon Records').count() == 1 and sheet.get_by_label('Wherever they send from').count() == 1
          and 'Their businesses' in stxt and 'are separate' in stxt, stxt)
    pg.screenshot(path=f'/tmp/k/hearperson_w4_{W}.png')
    sheet.get_by_role('button', name='Unmute Halfmoon Records on the News wire').click(); pg.wait_for_timeout(500)
    check('w4: a business of theirs unmutes on its own, at once', rpcs(pg, 'wire_follow_set')[-1] == {'p_sender_kind': 'business', 'p_sender_id': B3, 'p_setting': 'everything', 'p_business': None, 'p_source': 'sheet'}
          and sheet.get_by_role('button', name='Mute Halfmoon Records on the News wire').count() == 1)
    sheet.get_by_label('Wherever they send from').check(); sheet.get_by_role('button', name='Save').click(); pg.wait_for_timeout(600)
    check('w4: person scope back to wherever', rpcs(pg, 'wire_follow_set')[-1] == {'p_sender_kind': 'person', 'p_sender_id': P3, 'p_setting': 'everywhere', 'p_business': None, 'p_source': 'sheet'})
    check('w4: sheet fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()

    # Following: a plain list, each business opens the same sheet (with jobs and creative)
    ctx, pg, pe = open_page(m, '#/following')
    row = pg.locator('.senders .senderrow', has_text='DISCO')
    check('following: plain list, no table, no link inside the row', pg.locator('main table').count() == 0 and row.count() == 1 and row.locator('a').count() == 0, pg.locator('main').text_content()[:300])
    check('following: says what you hear', 'Event invites, Announcements' in row.text_content() and 'Went to Thursday club' in row.text_content(), row.text_content())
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
    pg.wait_for_selector('.dt [data-id="k1"]', timeout=5000)
    txt = pg.locator('main').text_content()
    check('blocked: partly hidden, why and when', 'j••@oldlabel.com' in txt and "Bounced: address doesn't exist" in txt and 'Marked as spam' in txt, txt)
    check('blocked: Blocked chip first, with its count', pg.locator('.dt-chip.on').get_attribute('data-status') == 'blocked' and '2' in pg.locator('.dt-chip.on').inner_text())
    pg.locator('.dt [data-id="k2"] .dt-open').first.click(); pg.wait_for_timeout(300)
    check('blocked: side panel says who they muted', 'also muted Loop Sync' in pg.locator('.dt-panel').text_content() or 'Loop Sync' in pg.locator('.dt-panel').text_content(), pg.locator('.dt-panel').text_content())
    pg.locator('.dt-panel .dt-close').click(); pg.wait_for_timeout(200)
    pg.screenshot(path=f'/tmp/k/blocked_{W}.png', full_page=True)
    clear = pg.locator('.dt [data-id="k1"]').get_by_role('button', name='Clear')
    check('blocked: Clear is a red outline, one at a time', 'danger' in (clear.get_attribute('class') or '') and pg.locator('.dt input.dt-tick').count() == 0)
    clear.click(); pg.wait_for_timeout(500)
    check('blocked: clear by key', rpcs(pg, 'admin_email_block_clear') == [{'p_key': 'k1'}])
    check('blocked fits the screen', not wide(pg))
    errs.extend(pe); ctx.close()
    ctx, pg, pe = open_page(m, '#/admin')
    check('admin links to blocked addresses', pg.locator('a[href="#/admin/blocked"]').count() == 1)
    errs.extend(pe); ctx.close()

print('errors:', json.dumps(errs))
sys.exit(1 if errs else 0)
