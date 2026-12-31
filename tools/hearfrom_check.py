# Settings, Emails, the sender sheet, and Admin → Blocked addresses (invite emails batch).
#  - Emails as drawn (new-look 05): Event invites, Announcements, Event reminders, Snooze everything, All Familiar Strangers
#    emails; under them the News wire filters and the senders. Snooze is a pop-up that saves only on Snooze
#  - under the heading, the address they go to; under Event invites, who they're from (new-look 87)
#  - each sender row says what you get and how you're linked; it opens the sheet
#  - the sheet: switches by kind, a holiday of 2 weeks, 1 or 3 months or a date ("Back on …"), Save only sends what changed; Stop following
#  - Admin → Blocked addresses: partly hidden addresses, why and when, Clear by key
#  - #/settings/emails lands on the section (the signed-out page links there)
#  - W4: no switch for My issue (new-look 88: it is on for everyone); News wire filters (types, genres, territories);
#    senders from the wire join the list; a business sheet's promos (Everything / Through my filters / Off) and who
#    sends from there; a person's sheet: wherever / only from one business / off, and their businesses muted one by one
# python3 tools/hearfrom_check.py [width]
from chrome import CHROME, BASE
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
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
        pg.on('dialog', lambda d: d.accept())
        pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
        return ctx, pg, pe
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    wide = lambda pg: pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')
    m = copy.deepcopy(base); m['rpc']['my_email_prefs'] = prefs; m['rpc']['admin_email_blocks'] = blocks
    m['session']['user']['email'] = 'me@example.com'   # dec-design 01: the line names the signed-in address (the mock session has none)

    # 1. Settings, Emails
    ctx, pg, pe = open_page(m, '#/settings/emails')
    hf = pg.locator('#emails')
    txt = hf.text_content() if hf.count() else ''
    at = [txt.find(x) for x in ('Emails', 'Event invites', 'Announcements', 'Event reminders', 'Snooze everything', 'All Familiar Strangers emails', 'By sender')]
    check('section is there, in the drawn order', hf.count() == 1 and -1 not in at and at == sorted(at), [at, txt[:300]])
    check('the signed-in address is on the page, under Account', 'me@example.com' in pg.locator('main .setrow').first.inner_text(), pg.locator('main .setrow').all_inner_texts())
    check('under the heading: where they go, and that the inbox carries on', hf.locator('h2 + .hearfrom > p.hint:first-child').all_inner_texts()
          == ['These go to me@example.com. Your inbox in the app carries on, whichever of these you turn off.'], txt[:300])
    under = lambda name: hf.locator('.switchrow', has_text=name).first.locator('.pill, .hint').all_inner_texts()
    check('one line under Event invites, none under Announcements or Snooze everything', [under(n) for n in ('Event invites', 'Announcements', 'Snooze everything')]
          == [['From people and businesses'], [], []], [under(n) for n in ('Event invites', 'Announcements', 'Snooze everything')])
    # the drawn line's other half, about an event you're going to, waits for new-look 118 part 3
    check('the line under all emails', under('All Familiar Strangers emails') == ['If you turn this off, you’ll still get sign-in emails.'], under('All Familiar Strangers emails'))
    check('lands on the section', pg.evaluate("Math.abs(document.getElementById('emails').getBoundingClientRect().top) < 400"))
    check('kinds show their state', hf.locator('label.switchrow', has_text='Event invites').locator('input').is_checked()
          and not hf.locator('label.switchrow', has_text='Announcements').first.locator('input').is_checked())
    check('sender rows say what and how', 'Invites, announcements · promos · you follow them' in txt and 'Muted' in txt and 'Invites off · promos · you came to their event' in txt
          and 'On holiday until' in txt and 'a contact' in txt, txt)
    pg.screenshot(path=f'/tmp/k/hearfrom_{W}.png', full_page=True)
    hf.locator('label.switchrow', has_text='Announcements').first.click(); pg.wait_for_timeout(400)
    check('a kind saves at once', rpcs(pg, 'set_email_kind') == [{'p_scope': 'news', 'p_on': True}])
    hf.locator('label.switchrow', has_text='All Familiar Strangers emails').click(); pg.wait_for_timeout(400)
    check('all emails off', rpcs(pg, 'set_email_kind')[-1] == {'p_scope': 'all', 'p_on': False})
    # snooze everything: a pop-up; nothing reaches the database until Snooze
    snz = lambda: rpcs(pg, 'set_email_snooze')
    d = pg.locator('dialog.snoozealldlg[open]')
    def open_snooze(): hf.get_by_role('button', name='Snooze…').click(); pg.wait_for_timeout(250)
    open_snooze()
    check('snooze: a pop-up over Settings, 1 week, 2 weeks, 1 month or a date', d.count() == 1 and [x.strip() for x in d.locator('.segbtn').all_text_contents()] == ['1 week', '2 weeks', '1 month']
          and d.locator('input[type=date]').count() == 1 and 'sign-in emails still come' in d.inner_text() and 'Senders aren’t told.' in d.inner_text(), d.all_inner_texts())
    pg.screenshot(path=f'/tmp/k/snoozeall_{W}.png')
    on = lambda: d.locator('.segbtn[aria-pressed=true]').all_text_contents()
    pg.get_by_role('button', name='1 month').click(); pg.wait_for_timeout(400)
    check('snooze: picking a length sends nothing', snz() == [], snz())
    d.locator('input[type=date]').fill('2031-05-06'); pg.wait_for_timeout(200)
    check('snooze: a date takes over from the lengths', on() == [], on())
    d.get_by_role('button', name='1 week').click(); pg.wait_for_timeout(200)
    check('snooze: a length takes over from the date', on() == ['1 week'] and d.locator('input[type=date]').input_value() == '', on())
    check('snooze: choosing saves nothing', snz() == [], snz())
    d.get_by_role('button', name='Cancel').click(); pg.wait_for_timeout(300)
    check('snooze: Cancel saves nothing', d.count() == 0 and snz() == [], snz())
    open_snooze(); pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('snooze: Escape saves nothing', d.count() == 0 and snz() == [], snz())
    open_snooze(); d.get_by_role('button', name='Close').click(); pg.wait_for_timeout(300)
    check('snooze: the x saves nothing', d.count() == 0 and snz() == [], snz())
    open_snooze(); d.locator('input[type=date]').fill('2020-01-01'); d.locator('button[type=submit]').click(); pg.wait_for_timeout(300)
    check('snooze: a past date is not sent', d.count() == 1 and snz() == [], snz())
    d.locator('input[type=date]').fill('2031-05-06')
    pg.evaluate('window.__rpcFail = 1'); d.locator('button[type=submit]').click(); pg.wait_for_timeout(400)
    check('snooze: a failed save says so in the pop-up, still open', d.count() == 1 and 'Something went wrong' in d.inner_text(), d.all_inner_texts())
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(500)
    # the browser's own 9am on that day, in the test machine's time zone
    want = pg.evaluate("new Date('2031-05-06T09:00:00').toISOString()")
    check('snooze: Snooze saves the date once', d.count() == 0 and snz()[-1:] == [{'p_until': want}] and len(snz()) == 2, snz())
    open_snooze(); d.get_by_role('button', name='1 week').click(); d.locator('button[type=submit]').click(); pg.wait_for_timeout(500)
    days = pg.evaluate("d => (new Date(d) - Date.now()) / 864e5", snz()[-1]['p_until'])
    check('snooze: 1 week is a week', 6.9 < days < 7.1, days)
    # ticket 35: event reminders, email only, on by default, saved at once like the other kinds
    rem = hf.locator('label.switchrow', has_text='Event reminders')
    check('reminders: a switch beside the other kinds, on', rem.count() == 1 and rem.locator('input').is_checked()
          and txt.index('Announcements') < txt.index('Event reminders') < txt.index('Snooze everything'), txt[:400])
    rem.click(); pg.wait_for_timeout(400)
    check('reminders: off saves at once', rpcs(pg, 'set_email_kind')[-1] == {'p_scope': 'reminders', 'p_on': False} and not rem.locator('input').is_checked())
    check('settings fits the screen', not wide(pg))

    # 2. the sender sheet
    hf.locator('.senderrow', has_text=biz['name']).click(); pg.wait_for_timeout(300)
    sheet = pg.locator('.modal .sheet')
    stxt = sheet.text_content() if sheet.count() else ''
    check('sheet opens with switches, holiday and stop following', sheet.count() == 1 and 'You follow them · linked since' in stxt and 'Take a holiday from DISCO' in stxt
          and sheet.locator('label.switchrow').count() == 4 and 'Job opportunities' in stxt and sheet.get_by_role('button', name='Stop following').count() == 1, stxt)
    # batch 3 (ticket 19): the snooze is a holiday, offered first (before the switches that stop kinds of email), 2 weeks to 3 months
    check('sheet: the holiday comes first, 2 weeks, 1 month, 3 months', stxt.index('Take a holiday from DISCO') < stxt.index('Event invites')
          and [x.strip() for x in sheet.locator('.snoozepick .segbtn').all_text_contents()] == ['2 weeks', '1 month', '3 months', 'Pick a date…'], stxt)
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
    check('a person on holiday: says until when', 'On holiday until' in sheet.text_content(), sheet.text_content())
    sheet.get_by_role('button', name='End holiday').click(); sheet.get_by_role('button', name='Save').click(); pg.wait_for_timeout(600)
    check('end a sender snooze', rpcs(pg, 'set_hear_from')[-1] == {'p_sender_kind': 'person', 'p_sender_id': P2, 'p_kind': 'all', 'p_state': None})
    errs.extend(pe); ctx.close()

    # a snooze running: the date, with End snooze beside it
    ms = copy.deepcopy(m); ms['rpc']['my_email_prefs'] = dict(prefs, snoozed_until='2031-05-06T00:00:00Z')
    ctx, pg, pe = open_page(ms, '#/settings/emails')
    row = pg.locator('#emails .switchrow', has_text='Snooze everything')
    check('a snooze running shows its date and End snooze', 'Snoozed till' in row.inner_text() and '2031' in row.inner_text() and row.get_by_role('button', name='Snooze…').count() == 0, row.inner_text())
    row.get_by_role('button', name='End snooze').click(); pg.wait_for_timeout(400)
    check('End snooze ends it', rpcs(pg, 'set_email_snooze') == [{'p_until': None}], rpcs(pg, 'set_email_snooze'))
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
    check('w4: no switch for My issue, and nothing in Settings calls anything app only', hf.locator('.switchrow', has_text='Promos').count() == 0
          and hf.locator('.switchrow', has_text='My issue').count() == 0 and 'App only' not in txt, txt[:400])
    check('w4: order is kinds, filters, senders', txt.index('All Familiar Strangers emails') < txt.index('News wire filters') < txt.index('By sender'), txt[:600])
    check('w4: the filters come straight after the kinds of email', hf.locator('label.switchrow:has-text("All Familiar Strangers emails") + .wirefilters').count() == 1)
    check('w4: opening Settings saves nothing', rpcs(pg, 'wire_prefs_set') == [], rpcs(pg, 'wire_prefs_set'))
    check('w4: filters show what is picked', hf.get_by_role('button', name='Label', exact=True).get_attribute('aria-pressed') == 'true'
          and hf.get_by_role('button', name='Publisher', exact=True).get_attribute('aria-pressed') == 'false' and hf.locator('.wirefilters .chip.on', has_text='folk').count() == 1)
    hf.get_by_role('button', name='Publisher', exact=True).click(); pg.wait_for_timeout(400)
    hf.get_by_label('Add to Genres').select_option('soul'); pg.wait_for_timeout(400)
    hf.get_by_role('button', name='Remove the tag folk').click(); pg.wait_for_timeout(400)
    ws = rpcs(pg, 'wire_prefs_set')
    # the database's function has no default for p_issue_on: a save without it finds no function (the stub wouldn't mind)
    check('w4: each filter save still sends p_issue_on, empty', len(ws) == 3 and all('p_issue_on' in x and x['p_issue_on'] is None for x in ws), ws)
    check('w4: each filter change saves only its group', [(x['p_types'], x['p_genres'], x['p_territories']) for x in ws]
          == [(['label', 'publisher'], None, None), (None, ['folk', 'soul'], None), (None, ['soul'], None)], ws)
    # one that didn't save: as it was, with the words under it
    pg.evaluate("window.__rpcFailIf = name => name === 'wire_prefs_set'")
    hf.get_by_role('button', name='Publisher', exact=True).click(); pg.wait_for_timeout(300); hf.get_by_label('Add to Genres').select_option('jazz'); pg.wait_for_timeout(300)
    check('w4: a filter that did not save stays as it was, and says so under it', hf.locator('.wirefilters .chips + .notsaved[role=alert]').all_inner_texts() == ['That didn’t save. Check your connection and try again.'] * 2
          and hf.get_by_role('button', name='Publisher', exact=True).get_attribute('aria-pressed') == 'true' and hf.get_by_label('Add to Genres').input_value() == '' and pg.locator('.flash.bad').count() == 0, hf.locator('.wirefilters').inner_text())
    pg.evaluate('window.__rpcFailIf = null'); hf.get_by_role('button', name='Publisher', exact=True).click(); pg.wait_for_timeout(300)
    check('w4: ... and the words go once it saves', hf.locator('.notsaved').count() == 1 and hf.get_by_role('button', name='Publisher', exact=True).get_attribute('aria-pressed') == 'false')
    # ... and one left before its answer comes is said on the page they're on
    pg.wait_for_timeout(3600)
    pg.evaluate("window.__hold = { wire_prefs_set: 1 }; window.__rpcFailIf = name => name === 'wire_prefs_set'")
    hf.get_by_role('button', name='Publisher', exact=True).click(); pg.wait_for_timeout(200); pg.evaluate("location.hash = '#/help'"); pg.wait_for_timeout(700)
    pg.evaluate("window.__release('wire_prefs_set')"); pg.wait_for_timeout(400)
    check('w4: a filter left before the answer: a failed save is said there', pg.locator('.flash.bad').count() == 1, pg.locator('.flash').all_inner_texts())
    pg.evaluate("window.__rpcFailIf = null; location.hash = '#/settings/emails'"); pg.wait_for_timeout(1200)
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

    # (The old Following page is gone (7c): a business's switches, jobs and creative included, are on its page; yournetwork_check covers them.)

    # What you missed (batch 3, ticket 19): Updates asks for every note (p_all), so the one 'holiday_over' note per ended
    # holiday shows, once, with only the kinds that happened, linking to the business; the menu count includes it, and
    # opening Updates marks it seen. Called without p_all the stub, like the database, leaves holiday notes out.
    mn = copy.deepcopy(m)
    hol = lambda i, name, handle, ev, pr: {'id': i, 'kind': 'holiday_over', 'created_at': '2026-12-09T09:00:00+00:00', 'seen': False, 'business_id': 'b' + str(i),
        'business': name, 'business_handle': handle, 'detail': {'events': ev, 'promos': pr, 'from': '2026-11-09T09:00:00Z', 'until': '2026-12-09T09:00:00Z'}}
    mn['notes'] = [hol(1, 'Northside Records', 'northside', 3, 2), hol(2, 'Loop Sync', 'loopsync', 0, 1), hol(3, 'Halfmoon Records', 'halfmoon', 1, 0),
                   {'id': 4, 'kind': 'board_invite', 'created_at': '2026-12-08T09:00:00+00:00', 'seen': True, 'board_id': 'bd1', 'board': 'Sync rights', 'actor': 'Ana Ruiz'}]
    ctx, pg, pe = open_page(mn, '#/notes')
    pg.wait_for_timeout(600)
    items = pg.locator('.notelist li')
    lines = [' '.join(x.split()) for x in items.all_text_contents()]
    check('missed: Updates asks for holiday notes too', (rpcs(pg, 'my_notifications') or [{}])[0].get('p_all') is True, rpcs(pg, 'my_notifications'))
    check('missed: each note shows once', items.count() == 4 and sum('Northside Records' in x for x in lines) == 1, lines)
    check('missed: both kinds', any('Your holiday from Northside Records is over. While you were away: 3 events and 2 promos.' in x for x in lines), lines)
    check('missed: zero of one kind left out, one says one', any('Your holiday from Loop Sync is over. While you were away: 1 promo.' in x for x in lines)
          and any('Your holiday from Halfmoon Records is over. While you were away: 1 event.' in x for x in lines), lines)
    check('missed: links to the business page', pg.locator('.notelist a[href="#/b/northside"]').count() == 1)
    check('missed: marks them seen with p_all', rpcs(pg, 'notifications_seen') == [{'p_all': True}], rpcs(pg, 'notifications_seen'))
    cnt = rpcs(pg, 'my_notification_count')
    check('missed: the menu count includes them', cnt and all(x == {'p_all': True} for x in cnt), cnt)
    pg.screenshot(path=f'/tmp/k/missed_{W}.png', full_page=True)
    check('missed: fits the screen', not wide(pg))
    pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(700); pg.evaluate("location.hash = '#/notes'"); pg.wait_for_timeout(900)
    check('missed: once seen, nothing new', pg.locator('.notelist li.unseen').count() == 0 and pg.locator('.notelist li').count() == 4)
    errs.extend(pe); ctx.close()

    # Between deploys: a database without p_all (PGRST202): Updates and the badge ask the old way and still work
    mo = copy.deepcopy(mn); mo['oldDb'] = True; mo['notes'][3]['seen'] = False
    ctx, pg, pe = open_page(mo, '#/notes')
    pg.wait_for_timeout(600)
    lines = [' '.join(x.split()) for x in pg.locator('.notelist li').all_text_contents()]
    check('old database: Updates falls back and lists the notes it has', lines == [x for x in lines if 'holiday' not in x] and len(lines) == 1
          and rpcs(pg, 'my_notifications')[-1] == {'lim': 60}, [lines, rpcs(pg, 'my_notifications')])
    cnt = [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'my_notification_count']
    check('old database: the badge asks again without p_all', cnt[:2] == [{'p_all': True}, None], cnt)
    seen = [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'notifications_seen']
    check('old database: marks seen the old way', seen == [None], seen)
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
