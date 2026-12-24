# Hidden events 05: the series form's two settings, and who a hidden series is there for.
#  - the form shows the series' own setting, hidden included, with "Who can be invited" only while that's chosen; what it
#    saves (email_guests null unless hidden); no counts asked for
#  - opening a hidden series up: the event form's warning, before any picture is uploaded or anything saved. Cancel does
#    neither, keeps the form and still asks before leaving; OK saves once
#  - the warning read for longer than the 8 seconds the form allows a save: no "unsaved changes" after confirming
#  - while the save's picture uploads the setting can't be changed (hidden events 10): what Save was pressed on is saved
#  - #/series/<id> for someone who can't read it, or can't edit it: one line, never its title; a failed read is an error
#  - an uninvited member on one opened night of a hidden series: the page, with no series box; a box still on screen when
#    the series becomes hidden: the tick is refused and goes back
#  - the stub answers who reads a series' row, and who can become a regular, as the database does
#  - "End the series" (review-fixes 65), before the first night and after it: the question fits, one call to series_end and
#    no save of the row, ended, moved on; someone who is no longer an admin is told so in the form
#  - "Until" before the first night, in this form and in the new event form when it repeats: one line, nothing sent or
#    uploaded, the form still usable
# FS_TEST_PORT=<port> python3 tools/seriesform_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import base64, datetime, json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ, SER, N1, N2, FORM = U(90), U(30), U(31), U(32), '#/series/' + U(30)
TITLE = 'Quiet Thursdays'
stub = open('tools/stub-supabase.js').read()
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)
person = lambda i, h, f: {'id': i, 'handle': h, 'first_name': f, 'last_name': 'Test', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
def night(i, day, vis, email=None, **kw):
    e = {'id': i, 'host_id': 'u9', 'business_id': BIZ, 'series_id': SER, 'detached': False, 'title': TITLE, 'translations': {}, 'starts_at': f'2027-01-{day}T08:00:00+00:00',
         'ends_at': f'2027-01-{day}T10:00:00+00:00', 'timezone': 'UTC', 'venue': 'Back room', 'city': 'Auckland', 'address': None, 'description': None,
         'visibility': vis, 'email_guests': email, 'cancelled': False, 'poster_path': None, 'lat': None, 'lng': None, 'links': [], 'partners': []}
    e.update(kw); return e
def mock(vis='hidden', email=None, role='admin', night1=None, **tables):
    T = {'profiles': [person('u1', 'tim', 'Tim'), person('u9', 'hana', 'Hana')], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'city': 'Auckland', 'parent_id': None, 'logo_path': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': role}] if role else [],
         'event_series': [{'id': SER, 'business_id': BIZ, 'host_id': 'u9', 'title': TITLE, 'description': None, 'starts_on': '2027-01-14', 'start_time': '08:00:00',
                           'duration_minutes': 120, 'every_weeks': 1, 'ends_on': None, 'venue': 'Back room', 'address': None, 'city': 'Auckland', 'links': [], 'visibility': vis,
                           'email_guests': email, 'timezone': 'UTC', 'partners': [], 'poster_path': None, 'look': {}, 'poster_line': None}],
         'events': [night(N1, 14, vis, email, **(night1 or {})), night(N2, 21, vis, email)], 'event_organizers': [], 'event_invites': [], 'rsvps': [], 'series_regulars': [],
         'guest_invites': [], 'connections': [], 'business_follows': [], 'my_log_events': [], 'met_at': [], 'offline_contacts': [], 'lists': [], 'list_members': []}
    T.update(tables)
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'am_i_approved': True, 'can_i_manage_event': role == 'admin', 'events_together': [], 'event_insights': None, 'event_invite_people': [],
                    'event_invite_stats': {'invited': 0}, 'my_lists': [], 'series_regular_count': 4}}

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_at(m, hsh, init=''):
        ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en', timezone_id='UTC')
        ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.__dbTiming={pauseMs:50};' + init)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
        pg.on('dialog', lambda d: (errs.append(f'{W}: a browser pop-up: ' + d.message), d.dismiss()))
        pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main', timeout=8000); pg.wait_for_timeout(900)
        return ctx, pg
    fld = lambda pg, label: pg.locator('main form label.f').filter(has=pg.locator('span:first-child', has_text=label))
    see = lambda pg: fld(pg, 'Who can see it').locator('select')
    who = lambda pg: fld(pg, 'Who can be invited')
    text = lambda pg: ' '.join(pg.locator('body').inner_text().split())
    writes = lambda pg: [w for w in pg.evaluate('window.__writes || []') if w['table'] in ('events', 'event_series', 'series_regulars')]
    uploads = lambda pg: len([w for w in pg.evaluate('window.__writes || []') if w['table'] == 'storage'])
    dlg = lambda pg: pg.locator('dialog.openupdlg[open]')
    nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
    def save(pg): pg.locator('main form > .btns button.btn:not([type])').click(); pg.wait_for_timeout(700)
    ASKS = "(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()"
    DONE = '#/b/northside'

    # 1. The stored setting shown, and saved as it was
    for vis, email, second, want in (('public', None, None, None), ('members', None, None, None), ('hidden', None, 'yes', True), ('hidden', True, 'yes', True), ('hidden', False, 'no', False)):
        ctx, pg = open_at(mock(vis, email), FORM)
        opts = see(pg).locator('option')
        check(f'stored {vis}/{email}: the three choices in the event form\'s order', opts.all_inner_texts() == ['Anyone', 'All members', 'Only people invited'], opts.all_inner_texts())
        check(f'stored {vis}/{email}: shown as it is, fits', see(pg).input_value() == vis and nowide(pg) and (who(pg).is_hidden() if second is None
              else who(pg).is_visible() and who(pg).locator('select').input_value() == second and who(pg).locator('option').all_inner_texts() == ['Invited people, including by email link', 'In the app only']))
        save(pg); w = writes(pg)
        check(f'stored {vis}/{email}: saved as it was, no warning', dlg(pg).count() == 0 and len(w) == 1 and w[0]['table'] == 'event_series' and w[0]['op'] == 'update'
              and w[0]['r']['visibility'] == vis and w[0]['r'].get('email_guests', 'missing') is want and pg.evaluate('location.hash') == DONE, w)
        check(f'stored {vis}/{email}: no counts asked for', not [r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'event_visibility_counts'])
        ctx.close()

    # 2. Changing it: the second choice, and closing
    ctx, pg = open_at(mock('hidden', None), FORM)
    who(pg).locator('select').select_option('no'); save(pg); w = writes(pg)
    check('in the app only: saved, no warning', dlg(pg).count() == 0 and len(w) == 1 and w[0]['r']['visibility'] == 'hidden' and w[0]['r']['email_guests'] is False, w); ctx.close()
    ctx, pg = open_at(mock('members'), FORM)
    see(pg).select_option('hidden'); check('closing: the second choice shows, on the email link', who(pg).is_visible() and who(pg).locator('select').input_value() == 'yes')
    see(pg).select_option('public'); check('back to Anyone: the second choice goes', who(pg).is_hidden())
    see(pg).select_option('hidden'); save(pg); w = writes(pg)
    check('closing: saved, no warning', dlg(pg).count() == 0 and len(w) == 1 and w[0]['r']['visibility'] == 'hidden' and w[0]['r']['email_guests'] is True, w); ctx.close()

    # 3. Opening up, with a new poster chosen: nothing is uploaded or saved before the answer
    for to, words in (('members', "All members will be able to see the events in this series"), ('public', "Anyone will be able to see the events in this series")):
        ctx, pg = open_at(mock('hidden', False), FORM)
        fld(pg, 'Title').locator('input').first.fill('New name')
        pg.locator('main form input[type=file]').first.set_input_files({'name': 'p.png', 'mimeType': 'image/png', 'buffer': PNG}); pg.wait_for_timeout(500)
        see(pg).select_option(to); save(pg)
        txt = ' '.join(dlg(pg).inner_text().split()) if dlg(pg).count() else ''
        check(f'opening up to {to}: the warning', 'who can see it' in txt.lower() and words + " and who's going. Nobody is told, and nobody's answer changes." in txt and 'Open it up' in txt, txt)
        check(f'opening up to {to}: nothing uploaded or saved yet, fits', writes(pg) == [] and uploads(pg) == 0 and nowide(pg), (writes(pg), uploads(pg)))
        dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(500)
        check(f'opening up to {to}: Cancel uploads and saves nothing, and keeps the form', dlg(pg).count() == 0 and writes(pg) == [] and uploads(pg) == 0 and see(pg).input_value() == to
              and fld(pg, 'Title').locator('input').first.input_value() == 'New name' and pg.evaluate('location.hash') == FORM, (writes(pg), uploads(pg)))
        check(f'opening up to {to}: leaving still asks after Cancel', pg.locator('.savebar').is_visible() and pg.evaluate(ASKS))
        save(pg); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(1200)
        w = writes(pg)
        check(f'opening up to {to}: OK saves once, picture and all', len(w) == 1 and w[0]['table'] == 'event_series' and w[0]['r']['visibility'] == to and w[0]['r'].get('email_guests', 'missing') is None
              and w[0]['r']['title'] == 'New name' and uploads(pg) == 1 and w[0]['r']['poster_path'] and pg.evaluate('location.hash') == DONE, (w, uploads(pg)))
        ctx.close()

    # 3b. The warning read for 9 seconds: confirming counts as saving from then
    ctx, pg = open_at(mock('hidden', None), FORM)
    see(pg).select_option('members'); save(pg); pg.wait_for_timeout(9000)
    pg.evaluate('window.__hold = { event_series: true }')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(500)
    check('a warning read for 9 seconds: confirming counts as saving from then', not pg.evaluate(ASKS))
    pg.evaluate("window.__release('event_series')"); pg.wait_for_timeout(1200)
    check('a warning read for 9 seconds: saved, no pop-up', len(writes(pg)) == 1 and pg.evaluate('location.hash') == DONE, pg.evaluate('location.hash')); ctx.close()

    # 3c. While the save's picture is still uploading the setting is locked (hidden events 10): what's saved is what Save
    # was pressed on, the setting the warning was decided on
    for frm, to in (('hidden', None), ('hidden', 'members')):
        label = f'during the upload, Save pressed on {to or frm}'
        ctx, pg = open_at(mock(frm, None), FORM)
        pg.locator('main form input[type=file]').first.set_input_files({'name': 'p.png', 'mimeType': 'image/png', 'buffer': PNG}); pg.wait_for_timeout(500)
        pg.evaluate('window.__hold = { storage: true }')
        if to: see(pg).select_option(to)
        save(pg)
        if to: dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(500)
        check(f'{label}: the upload is under way, nothing saved', dlg(pg).count() == 0 and uploads(pg) == 1 and writes(pg) == [], (uploads(pg), writes(pg)))
        check(f"{label}: the setting can't be changed", see(pg).is_disabled() and see(pg).input_value() == (to or frm))
        pg.evaluate("window.__release('storage')"); pg.wait_for_timeout(1200); w = writes(pg)
        check(f'{label}: saves {to or frm}', len(w) == 1 and w[0]['r']['visibility'] == (to or frm) and w[0]['r'].get('email_guests', 'missing') is (None if to else True), w)
        ctx.close()

    # 4. The link, for someone who can't edit it
    LINE = "Only the business's admins can edit this series."
    for label, m in (('hidden, not a reader', mock('hidden', role=None)), ('hidden, going to one night', mock('hidden', role=None, rsvps=[{'event_id': N1, 'profile_id': 'u1', 'status': 'going', 'visibility': 'public'}])),
                     ('hidden, on the team', mock('hidden', role='team')), ('hidden, a regular', mock('hidden', role=None, series_regulars=[{'series_id': SER, 'profile_id': 'u1'}])),
                     ('open, any member', mock('members', role=None)), ('removed', mock(event_series=[]))):
        ctx, pg = open_at(m, FORM); x = text(pg)
        check(f'series link, {label}: the one line, no title', LINE in x and TITLE not in x and 'Something went wrong' not in x and pg.locator('main form').count() == 0, x[:300]); ctx.close()
    ctx, pg = open_at(mock(), FORM, 'window.__readFail = { event_series: 1 };'); x = text(pg)
    check('series link, a failed read: an error, never "not yours"', 'Something went wrong' in x and LINE not in x, x[:300]); ctx.close()

    # 5. A night's page
    OPENED = {'visibility': 'members', 'detached': True}
    ctx, pg = open_at(mock('hidden', role=None, night1=OPENED), '#/event/' + N1); x = text(pg)
    check('one opened night of a hidden series, uninvited: the night, no series box, no series link', TITLE in x and pg.locator('.rsvp-seg button').count() == 3
          and pg.locator('.seriesbox').count() == 0 and pg.locator('a[href^="#/series/"]').count() == 0 and 'Something went wrong' not in x, x[:300]); ctx.close()
    ctx, pg = open_at(mock('hidden', role=None, event_invites=[{'event_id': N2, 'profile_id': 'u1'}]), '#/event/' + N1)
    box = pg.locator('.seriesbox input[type=checkbox]'); box.check(); pg.wait_for_timeout(500)
    check('invited to another night: the box is there, and the tick saves', box.is_checked() and len(writes(pg)) == 1 and "You're a regular now." in text(pg), writes(pg)); ctx.close()
    ctx, pg = open_at(mock('members', role=None, night1=OPENED), '#/event/' + N1)
    box = pg.locator('.seriesbox input[type=checkbox]')
    pg.evaluate("window.__MOCK.tables.event_series[0].visibility = 'hidden'")   # an admin closes the series while the page is open
    box.click(); pg.wait_for_timeout(500)
    check('the series was hidden meanwhile: the tick is refused and goes back', not box.is_checked() and 'Something went wrong' in text(pg)
          and pg.evaluate('window.__MOCK.tables.series_regulars.length') == 0, text(pg)[:300]); ctx.close()

    # 6. The stub: who reads the row, and who can become a regular
    PROBE = """async () => { const m = await import('/app/vendor/supabase-js-2.49.4.js'), c = m.createClient();
      const r = await c.from('event_series').select('*').eq('id', '%s'), i = await c.from('series_regulars').insert({ series_id: '%s', profile_id: 'u1' });
      return [r.data.length, i.error && i.error.code]; }""" % (SER, SER)
    mine = lambda **kw: dict({'event_id': N1, 'profile_id': 'u1'}, **kw)
    guest = {'guest_invites': [{'id': 'gi1', 'event_id': N1, 'rsvp': None}]}
    joined = [dict(person('u1', 'tim', 'Tim'), joined_signup='s1'), person('u9', 'hana', 'Hana')]
    for label, m, reads in (('admin', mock(), True), ('team', mock(role='team'), True), ('regular', mock(role=None, series_regulars=[{'series_id': SER, 'profile_id': 'u1'}]), True),
                            ('invited to a night', mock(role=None, event_invites=[mine()]), True),
                            ('joined through a guest invite', mock(role=None, profiles=joined, signups=[{'id': 's1', 'guest_invite_id': 'gi1'}], **guest), True),
                            ('a guest invite kept as a door', mock(role=None, signup_doors=[{'member_id': 'u1', 'guest_invite_id': 'gi1'}], **guest), True),
                            ("someone else's guest invite", mock(role=None, **guest), False),
                            ('going to a night', mock(role=None, rsvps=[mine(status='going', visibility='public')]), False),
                            ('organizing a night', mock(role=None, event_organizers=[mine()]), False), ('one opened night', mock(role=None, night1=OPENED), False),
                            ('no nights', mock(role=None, events=[]), False), ('uninvited', mock(role=None), False),
                            ('any member, a series not hidden, its nights hidden', mock('members', role=None, night1={'visibility': 'hidden', 'detached': True}), True)):
        ctx, pg = open_at(m, '#/settings'); got = pg.evaluate(PROBE)
        check(f'stub, {label}: ' + ('reads the series, can be a regular' if reads else 'no row, refused as a regular'), got == ([1, None] if reads else [0, '42501']), got); ctx.close()
    ctx, pg = open_at(mock(), '#/settings')
    got = pg.evaluate("""async () => { const m = await import('/app/vendor/supabase-js-2.49.4.js'), c = m.createClient();
      const r = await c.from('event_series').insert({ business_id: '%s', title: 'New', visibility: 'hidden', email_guests: false }).select('id').single();
      const s = await c.from('event_series').select('*').eq('id', r.data.id).single(); return [!!r.data.id, r.error, s.data.visibility, s.data.email_guests]; }""" % BIZ)
    check("stub, an admin's new hidden series: its id comes back, both settings kept", got == [True, None, 'hidden', False], got); ctx.close()

    # 7. End the series
    DAY = lambda n: (datetime.datetime.now(datetime.timezone.utc).date() + datetime.timedelta(days=n)).isoformat()   # the pages run in UTC
    def dated(first, **kw): m = mock('members'); m['tables']['event_series'][0].update(dict({'starts_on': first}, **kw)); return m
    YES = "window.__asked = []; window.confirm = m => { window.__asked.push(m); return true; };"
    ser = lambda pg: pg.evaluate('window.__MOCK.tables.event_series[0]')
    ends = lambda pg: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'series_end']
    end = lambda pg: (pg.locator('main form button', has_text='End the series').click(), pg.wait_for_timeout(700))
    err = lambda pg: pg.locator('main form > p.error[role=alert]')
    usable = lambda pg: pg.evaluate("(() => { const f = document.querySelector('main form[data-guard]'); return !!f && !f.inert && [...f.elements].every(e => !e.disabled); })()")
    BEFORE = 'End the series before it starts? Nights nobody has answered or been invited to will be removed. The rest stay, marked as cancelled.'
    AFTER = "End the series? Nights from tomorrow on that nobody has RSVP'd to will be removed."
    for label, first, words, last in (("hasn't started", DAY(30), BEFORE, DAY(30)), ('has started', DAY(-30), AFTER, DAY(0)), ('starts today', DAY(0), AFTER, DAY(0))):
        ctx, pg = open_at(dated(first), FORM, YES); end(pg); r = ser(pg)
        check(f'End, a series that {label}: the question fits', pg.evaluate('window.__asked') == [words], pg.evaluate('window.__asked'))
        check(f'End, a series that {label}: one call, no save of the row', ends(pg) == [{'p': SER}] and writes(pg) == [], (ends(pg), writes(pg)))
        check(f'End, a series that {label}: ended, Saved, moved on', bool(r.get('ended_at')) and r['ends_on'] == last and pg.locator('p.flash').all_inner_texts() == ['Saved']
              and pg.evaluate('location.hash') == DONE, (r.get('ended_at'), r['ends_on'], pg.locator('p.flash').all_inner_texts(), pg.evaluate('location.hash'))); ctx.close()
    ctx, pg = open_at(dated(DAY(30)), FORM, 'window.confirm = () => false;'); end(pg)
    check('End, answered no: nothing sent', ends(pg) == [] and writes(pg) == [] and ser(pg)['ends_on'] is None and usable(pg)); ctx.close()
    ctx, pg = open_at(dated(DAY(30)), FORM, YES)
    pg.evaluate("window.__MOCK.tables.business_members[0].role = 'team'"); end(pg)
    check("End, no longer an admin: the form says so, no general error", err(pg).inner_text() == LINE and pg.locator('p.flash').count() == 0 and usable(pg) and pg.evaluate('location.hash') == FORM
          and ser(pg)['ends_on'] is None and nowide(pg), text(pg)[-300:]); ctx.close()
    ctx, pg = open_at(dated(DAY(30)), FORM, YES)
    pg.evaluate("window.__rpcFailIf = n => n === 'series_end' && !window.__once && (window.__once = true)"); end(pg)
    check('End, the connection failed: the general error, the form usable', pg.locator('p.flash.bad').count() == 1 and err(pg).inner_text() == '' and usable(pg) and pg.evaluate('location.hash') == FORM)
    end(pg); check('End pressed again after that: ended', bool(ser(pg).get('ended_at')) and pg.evaluate('location.hash') == DONE); ctx.close()

    # 8. "Until" before the first night. With and without the field's own min: a browser that checks it never sends the
    # form's submit, one that doesn't leaves it to the form
    inview = lambda pg: (lambda x: bool(x) and x['y'] >= 0 and x['y'] + x['height'] <= 900)(err(pg).bounding_box())
    EARLY = "Until can't be before the first night."
    until = lambda pg: fld(pg, 'Until').locator('input')
    first = lambda pg: fld(pg, 'First night').locator('input')
    focused = lambda loc: loc.evaluate('e => e === document.activeElement')
    for how in ('min', 'no min'):
        n = f'Until before the first night, {how}: '
        ctx, pg = open_at(dated(DAY(30)), FORM)
        check(n + "Until's min is the first night", until(pg).get_attribute('min') == DAY(30), until(pg).get_attribute('min'))
        first(pg).fill(DAY(40)); check(n + 'and follows it', until(pg).get_attribute('min') == DAY(40), until(pg).get_attribute('min'))
        pg.locator('main form input[type=file]').first.set_input_files({'name': 'p.png', 'mimeType': 'image/png', 'buffer': PNG}); pg.wait_for_timeout(500)
        until(pg).fill(DAY(39))
        if how == 'no min': pg.evaluate("document.querySelectorAll('main form input[type=date]').forEach(e => e.removeAttribute('min'))")
        save(pg)
        check(n + 'the line, on the screen, and the focus on Until', err(pg).inner_text() == EARLY and inview(pg) and focused(until(pg)) and nowide(pg), (err(pg).inner_text(), text(pg)[-200:]))
        check(n + 'nothing uploaded or sent, no other error', writes(pg) == [] and uploads(pg) == 0 and pg.locator('p.flash').count() == 0, (writes(pg), uploads(pg)))
        check(n + 'the form is usable and leaving asks at once', usable(pg) and pg.evaluate(ASKS))
        pg.evaluate('window.scrollTo(0, 0)'); pg.locator('main .savebar button', has_text='Save').click(); pg.wait_for_timeout(500)
        check(n + 'Save in the bar at the top: the line again, on the screen', err(pg).inner_text() == EARLY and inview(pg) and writes(pg) == [] and usable(pg))
        until(pg).fill(DAY(40)); check(n + 'the line goes once Until is put right', err(pg).inner_text() == '')
        save(pg); w = writes(pg)
        check(n + 'then Save goes through', len(w) == 1 and w[0]['r']['ends_on'] == DAY(40) and w[0]['r']['starts_on'] == DAY(40) and pg.evaluate('location.hash') == DONE, w); ctx.close()
    ctx, pg = open_at(dated(DAY(30), ends_on=DAY(60)), FORM)
    first(pg).fill(DAY(61)); save(pg); check('the first night moved past Until: the line', err(pg).inner_text() == EARLY and writes(pg) == [], writes(pg))
    until(pg).fill(''); save(pg); check('Until cleared: saved with no end', len(writes(pg)) == 1 and writes(pg)[0]['r']['ends_on'] is None, writes(pg)); ctx.close()
    # the new event form, when it repeats
    NEW = '#/b/northside/new-event'
    def new_form():
        ctx, pg = open_at(mock('members', event_series=[], events=[]), NEW)
        fld(pg, 'Title').locator('input').first.fill('New nights'); fld(pg, 'Repeats').locator('select').select_option('1')
        pg.locator('main form input[type=datetime-local]').first.fill(DAY(30) + 'T19:00'); until(pg).fill(DAY(29)); return ctx, pg
    create = lambda pg: (pg.locator('main form > button.btn').click(), pg.wait_for_timeout(900))
    ctx, pg = new_form(); create(pg)
    check('a new series, Until before its first night: the line, nothing sent, usable', err(pg).inner_text() == EARLY and focused(until(pg)) and writes(pg) == [] and usable(pg) and pg.evaluate(ASKS), (text(pg)[-200:], writes(pg)))
    until(pg).fill(DAY(30)); create(pg); w = writes(pg)
    check('a new series, Until on its first night: made', len(w) == 1 and w[0]['table'] == 'event_series' and w[0]['r']['starts_on'] == w[0]['r']['ends_on'] == DAY(30), w); ctx.close()
    ctx, pg = new_form(); fld(pg, 'Repeats').locator('select').select_option('0'); create(pg); w = writes(pg)
    check("an event that doesn't repeat: a date left in Until doesn't stop it", len(w) == 1 and w[0]['table'] == 'events' and w[0]['op'] == 'insert', (w, text(pg)[-200:])); ctx.close()

    # 9. The stub refuses an end date before the first night, as the database does
    ctx, pg = open_at(dated(DAY(30)), '#/settings')
    got = pg.evaluate("""async ([id, biz, early]) => { const c = (await import('/app/vendor/supabase-js-2.49.4.js')).createClient(), code = r => r.error && r.error.code;
      const u = await c.from('event_series').update({ ends_on: early }).eq('id', id), i = await c.from('event_series').insert({ business_id: biz, title: 'X', starts_on: '2027-02-02', ends_on: '2027-02-01' }).select('id').single();
      return [code(u), window.__MOCK.tables.event_series[0].ends_on, code(i), window.__MOCK.tables.event_series.length]; }""", [SER, BIZ, DAY(29)])
    check('stub: an end date before the first night is refused, on a save and on a new series', got == ['23514', None, '23514', 1], got); ctx.close()
    b.close()
print('errors:', errs)
