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
# FS_TEST_PORT=<port> python3 tools/seriesform_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import base64, json, sys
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
    b.close()
print('errors:', errs)
