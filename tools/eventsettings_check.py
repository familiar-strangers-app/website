# Hidden events 04: the event form's two settings, the event page's label, and an invite to an event in the app only.
#  - "Who can see it": Anyone, All members, Only people invited; a new event starts on All members, an existing one shows
#    its own. "Only people invited" brings up "Who can be invited"; what each pair saves (email_guests null unless hidden)
#  - Repeats: the series saves with the visibility and email_guests chosen, "Only people invited" included (hidden events 05)
#  - opening a hidden event up: a warning for the level chosen; Cancel saves nothing and keeps the form, OK saves
#  - the warning read for longer than the 8 seconds the form allows a save: no "unsaved changes" after confirming
#  - an event with no business isn't offered "Only people invited"; a night of an open series saves hidden and detached
#  - closing: how many keep seeing it. In the app only: how many email guests keep their link. Counts that can't be read
#    say so and don't block Save
#  - "Only people invited" on the event page for those who run it, never for a guest
#  - an organizer who isn't an admin of the business (hidden events 09): a hidden event's two settings as text, an open
#    one's choice without "Only people invited", what each saves; a role that can't be read; the stub refuses the rest
#  - after an invite: who was left out and why, from both invite screens; an answer without the new keys reads as before
# FS_TEST_PORT=<port> python3 tools/eventsettings_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ, EV, LIST = U(90), U(10), U(20)
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)
person = lambda i, h, f: {'id': i, 'handle': h, 'first_name': f, 'last_name': 'Test', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
def mock(vis='members', email=None, rsvps=0, guests=0, manage=True, rpc=None):
    ev = {'id': EV, 'host_id': 'u9', 'business_id': BIZ, 'series_id': None, 'title': 'Supper', 'translations': {}, 'starts_at': '2027-01-20T08:00:00+00:00',
          'ends_at': '2027-01-20T10:00:00+00:00', 'timezone': 'UTC', 'venue': 'Back room', 'city': 'Auckland', 'address': None, 'description': None,
          'visibility': vis, 'email_guests': email, 'cancelled': False, 'poster_path': None, 'lat': None, 'lng': None, 'links': [], 'partners': []}
    T = {'profiles': [person('u1', 'tim', 'Tim'), person('u9', 'hana', 'Hana')] + [person(f'g{i}', f'g{i}', 'Guest') for i in range(3)],
         'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'city': 'Auckland', 'parent_id': None, 'logo_path': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'admin'}] if manage else [],
         'events': [ev], 'event_organizers': [], 'event_series': [], 'event_invites': [] if manage else [{'event_id': EV, 'profile_id': 'u1'}],
         'rsvps': [{'event_id': EV, 'profile_id': f'g{i}', 'status': ('going', 'maybe')[i % 2], 'visibility': 'public'} for i in range(rsvps)]
                  + [{'event_id': EV, 'profile_id': 'u9', 'status': 'not_going', 'visibility': 'public'}],
         'guest_invites': [{'id': f'gi{i}', 'event_id': EV, 'rsvp': None} for i in range(guests)],
         'connections': [], 'business_follows': [], 'my_log_events': [], 'met_at': [], 'offline_contacts': [], 'lists': [], 'list_members': []}
    r = {'am_i_admin': False, 'am_i_approved': True, 'can_i_manage_event': manage, 'events_together': [], 'event_insights': None, 'event_invite_people': [],
         'event_invite_stats': {'invited': 0}, 'my_lists': [{'id': LIST, 'name': 'Regulars', 'business_id': BIZ, 'count': 4}]}
    r.update(rpc or {})
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T, 'rpc': r}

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
        pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(900)
        return ctx, pg
    fld = lambda pg, label: pg.locator('main form label.f').filter(has=pg.locator('span:first-child', has_text=label))
    see = lambda pg: fld(pg, 'Who can see it').locator('select')
    who = lambda pg: fld(pg, 'Who can be invited')
    notes = lambda pg: ' '.join(pg.locator('.seenotes').inner_text().split())
    writes = lambda pg, op=None: [w for w in pg.evaluate('window.__writes || []') if w['table'] in ('events', 'event_series', 'rsvps') and op in (None, w['op'])]
    counted = lambda pg: len([r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'event_visibility_counts'])
    dlg = lambda pg: pg.locator('dialog.openupdlg[open]')
    nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
    def save(pg): pg.locator('main form > button.btn').click(); pg.wait_for_timeout(700)
    NEW, EDIT = '#/b/northside/new-event', f'#/event/{EV}/edit'

    # 1. A new event: the choices, the default, the second choice coming and going
    ctx, pg = open_at(mock(), NEW)
    opts = see(pg).locator('option')
    check('three choices, in order', opts.all_inner_texts() == ['Anyone', 'All members', 'Only people invited']
          and opts.evaluate_all('l => l.map(o => o.value)') == ['public', 'members', 'hidden'], opts.all_inner_texts())
    check('a new event starts on All members, with no second choice', see(pg).input_value() == 'members' and who(pg).is_hidden())
    see(pg).select_option('hidden')
    check('Only people invited: the second choice shows, on the email link', who(pg).is_visible() and who(pg).locator('option').all_inner_texts()
          == ['Invited people, including by email link', 'In the app only'] and who(pg).locator('select').input_value() == 'yes', who(pg).inner_text())
    check('a new event: no counts asked for, nothing said', counted(pg) == 0 and notes(pg) == '', notes(pg))
    check('no wider than the screen', nowide(pg))
    see(pg).select_option('public'); check('Anyone: the second choice goes', who(pg).is_hidden())
    ctx.close()

    # 2. What a new event saves for each pair
    for vis, email, want in (('public', None, None), ('members', None, None), ('hidden', 'yes', True), ('hidden', 'no', False)):
        ctx, pg = open_at(mock(), NEW)
        fld(pg, 'Title').locator('input').first.fill('Dinner'); see(pg).select_option('hidden'); who(pg).locator('select').select_option(email or 'no')
        see(pg).select_option(vis); save(pg)
        w = writes(pg, 'insert')
        check(f'new, {vis}/{email}: saves email_guests {want}', len(w) == 1 and w[0]['table'] == 'events' and w[0]['r']['visibility'] == vis
              and 'email_guests' in w[0]['r'] and w[0]['r']['email_guests'] is want, w)
        ctx.close()

    # 3. Repeats (hidden events 05): any choice repeats, and the series takes both settings
    for vis, email, want in (('members', None, None), ('public', None, None), ('hidden', 'yes', True), ('hidden', 'no', False)):
        ctx, pg = open_at(mock(), NEW)
        fld(pg, 'Title').locator('input').first.fill('Weekly'); fld(pg, 'Repeats').locator('select').select_option('1'); see(pg).select_option(vis)
        if email: who(pg).locator('select').select_option(email)
        check(f'Repeats, {vis}/{email}: nothing refused, fits', pg.locator('main form p.error:visible').filter(has_text='repeat').count() == 0 and nowide(pg))
        save(pg); w = writes(pg)
        check(f'Repeats, {vis}/{email}: one series saved, email_guests {want}', len(w) == 1 and w[0]['table'] == 'event_series' and w[0]['op'] == 'insert' and w[0]['r']['every_weeks'] == 1
              and w[0]['r']['visibility'] == vis and w[0]['r'].get('email_guests', 'missing') is want and pg.evaluate('location.hash') != NEW, w)
        ctx.close()

    # 4. An existing event shows its own setting, and keeps it
    for vis, email, second, want in (('public', None, None, None), ('members', None, None, None), ('hidden', None, 'yes', True), ('hidden', True, 'yes', True), ('hidden', False, 'no', False)):
        ctx, pg = open_at(mock(vis, email), EDIT)
        check(f'edit, stored {vis}/{email}: shown as it is', see(pg).input_value() == vis and (who(pg).is_hidden() if second is None else who(pg).is_visible() and who(pg).locator('select').input_value() == second))
        save(pg); w = writes(pg)
        check(f'edit, stored {vis}/{email}: saved as it was, no warning', dlg(pg).count() == 0 and len(w) == 1 and w[0]['op'] == 'update' and w[0]['r']['visibility'] == vis and w[0]['r'].get('email_guests', 'missing') is want, w)
        ctx.close()

    # 5. Opening up
    for to, words in (('members', 'All members will be able to see this event'), ('public', 'Anyone will be able to see this event')):
        ctx, pg = open_at(mock('hidden', False), EDIT)
        fld(pg, 'Title').locator('input').first.fill('New name'); see(pg).select_option(to); save(pg)
        txt = ' '.join(dlg(pg).inner_text().split()) if dlg(pg).count() else ''
        check(f'opening up to {to}: the warning', words + " and who's going. Nobody is told, and nobody's answer changes." in txt and 'Open it up' in txt, txt)
        check(f'opening up to {to}: nothing saved yet, fits', writes(pg) == [] and nowide(pg), writes(pg))
        dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
        check(f'opening up to {to}: Cancel saves nothing and keeps the form', dlg(pg).count() == 0 and writes(pg) == [] and see(pg).input_value() == to
              and fld(pg, 'Title').locator('input').first.input_value() == 'New name' and pg.evaluate('location.hash') == EDIT, writes(pg))
        check(f'opening up to {to}: leaving still asks after Cancel', pg.evaluate("(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()"))
        save(pg); dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(900)
        w = writes(pg)
        check(f'opening up to {to}: OK saves once, no answer touched', len(w) == 1 and w[0]['table'] == 'events' and w[0]['r']['visibility'] == to and w[0]['r']['email_guests'] is None
              and w[0]['r']['title'] == 'New name' and pg.evaluate('location.hash') == '#/event/' + EV, w)
        ctx.close()

    # 5b. The warning read for 9 seconds, then confirmed: it saves and moves on with no pop-up (a pop-up is an error here,
    # whatever it says).
    held = lambda pg: pg.evaluate("window.__release('events')")
    leaving = "(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()"
    ctx, pg = open_at(mock('hidden', None), EDIT)
    see(pg).select_option('members'); save(pg); pg.wait_for_timeout(9000)
    pg.evaluate('window.__hold = { events: true }')
    dlg(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(500)
    check('a warning read for 9 seconds: confirming counts as saving from then', not pg.evaluate(leaving))
    held(pg); pg.wait_for_timeout(1200)
    check('a warning read for 9 seconds: saved, on the event, no pop-up', len(writes(pg)) == 1 and pg.evaluate('location.hash') == '#/event/' + EV and 'Supper' in pg.locator('main').inner_text(), pg.evaluate('location.hash'))
    ctx.close()

    # 5c. No business; one night of an open series
    m = mock(); m['tables']['events'][0]['business_id'] = None
    ctx, pg = open_at(m, EDIT)
    check('no business: Only people invited is not offered', see(pg).locator('option').all_inner_texts() == ['Anyone', 'All members'] and see(pg).input_value() == 'members'); ctx.close()
    m = mock(); m['tables']['events'][0].update(series_id='ser1', detached=False)
    m['tables']['event_series'] = [{'id': 'ser1', 'business_id': BIZ, 'title': 'Supper', 'every_weeks': 1, 'start_time': '08:00:00', 'timezone': 'UTC', 'visibility': 'members'}]
    ctx, pg = open_at(m, EDIT)
    see(pg).select_option('hidden'); save(pg); pg.wait_for_timeout(600); w = writes(pg)
    check('a night of an open series: saved hidden and detached', len(w) == 1 and w[0]['r']['visibility'] == 'hidden' and w[0]['r'].get('detached') is True
          and pg.evaluate('location.hash') == '#/event/' + EV and 'Only people invited' in pg.locator('main').inner_text(), w); ctx.close()

    # 6. Closing, and in the app only
    for n, words in ((3, '3 people going or maybe will keep seeing it.'), (1, '1 person going or maybe will keep seeing it.'), (0, '')):
        ctx, pg = open_at(mock('members', None, rsvps=n), EDIT)
        check(f'closing, {n}: nothing said before it is chosen', notes(pg) == '', notes(pg))
        see(pg).select_option('hidden'); check(f'closing, {n}: the count', notes(pg) == words, notes(pg))
        see(pg).select_option('members'); see(pg).select_option('hidden'); check(f'closing, {n}: counts read once', counted(pg) == 1, counted(pg))
        save(pg); w = writes(pg)
        check(f'closing, {n}: saves without asking', dlg(pg).count() == 0 and len(w) == 1 and w[0]['r']['visibility'] == 'hidden' and w[0]['r']['email_guests'] is True, w)
        ctx.close()
    for n, words in ((2, '2 people invited by email keep their link. No new email invites can be sent.'), (1, '1 person invited by email keeps their link. No new email invites can be sent.'), (0, '')):
        ctx, pg = open_at(mock('hidden', None, rsvps=2, guests=n), EDIT)
        check(f'in the app only, {n}: nothing said before it is chosen', notes(pg) == '', notes(pg))
        who(pg).locator('select').select_option('no'); check(f'in the app only, {n}: who keeps their link', notes(pg) == words and nowide(pg), notes(pg))
        save(pg); w = writes(pg); check(f'in the app only, {n}: saves', len(w) == 1 and w[0]['r']['email_guests'] is False, w); ctx.close()
    ctx, pg = open_at(mock('members', None, rsvps=1, guests=2), EDIT)
    see(pg).select_option('hidden'); who(pg).locator('select').select_option('no')
    check('closing to the app only: both lines', notes(pg) == '1 person going or maybe will keep seeing it. 2 people invited by email keep their link. No new email invites can be sent.', notes(pg)); ctx.close()
    ctx, pg = open_at(mock('hidden', False, guests=2), EDIT)
    check('already in the app only: nothing to say, nothing asked', notes(pg) == '' and counted(pg) == 0, notes(pg)); ctx.close()

    # 7. Counts that can't be read, or are slow
    ctx, pg = open_at(mock('members', None, rsvps=2), EDIT, "window.__rpcFailIf = n => n === 'event_visibility_counts';")
    check('counts fail: tried three times', counted(pg) == 3, counted(pg))
    see(pg).select_option('hidden'); check("counts fail: says so, never as none", notes(pg) == "Couldn't check", notes(pg))
    save(pg); check('counts fail: Save still works', len(writes(pg)) == 1 and writes(pg)[0]['r']['visibility'] == 'hidden', writes(pg)); ctx.close()
    ctx, pg = open_at(mock('members', None, rsvps=2), EDIT, "window.__rpcFailIf = n => n === 'event_visibility_counts' && !window.__once && (window.__once = true);")
    see(pg).select_option('hidden'); check('one failed read: the next try gives the count', notes(pg).startswith('2 people') and counted(pg) == 2, notes(pg)); ctx.close()
    ctx, pg = open_at(mock('members', None, rsvps=2), EDIT, "window.__hold = { event_visibility_counts: true };")
    see(pg).select_option('hidden'); check('still reading: says so', notes(pg) == 'Loading…', notes(pg))
    pg.evaluate("window.__release('event_visibility_counts')"); pg.wait_for_timeout(200); check('then the count', notes(pg).startswith('2 people'), notes(pg)); ctx.close()

    # 8. The event page
    for vis, manage, shown in (('hidden', True, True), ('hidden', False, False), ('members', True, False)):
        ctx, pg = open_at(mock(vis, manage=manage), '#/event/' + EV)
        x = pg.locator('main').inner_text()
        check(f'event page, {vis}, {"runs it" if manage else "guest"}: ' + ('the label' if shown else 'no label'), 'Supper' in x and ('Only people invited' in x) == shown, x[:300]); ctx.close()

    # 8b. An organizer who isn't an admin (hidden events 09)
    ONLY = 'Only an admin of the business can change this.'
    def organizer(vis, email=None, **k):
        m = mock(vis, email, **k); m['tables']['business_members'][0]['role'] = 'team'; m['tables']['event_organizers'] = [{'event_id': EV, 'profile_id': 'u1'}]; return m
    plain = lambda pg: [' '.join(x.split()) for x in pg.locator('main form div:has(> .seenotes) > div.f').all_inner_texts()]
    retitle = lambda pg: (fld(pg, 'Title').locator('input').first.fill('New name'), save(pg))
    def saved(pg, has, hasnt):   # one update with the title, the fields in `has` as given, and none of `hasnt`; back on the event
        w = writes(pg); r = w[0]['r'] if len(w) == 1 and w[0]['op'] == 'update' else {}
        return r.get('title') == 'New name' and all(k in r and r[k] == v for k, v in has.items()) and not any(k in r for k in hasnt) \
            and pg.locator('dialog[open]').count() == 0 and pg.evaluate('location.hash') == '#/event/' + EV and 'New name' in pg.locator('main').inner_text()
    def astext(pg, words):
        x = pg.locator('main form').inner_text()
        return see(pg).count() == 0 and who(pg).count() == 0 and [s.lower() for s in plain(pg)] == ['who can see it only people invited', 'who can be invited ' + words.lower()] and x.count(ONLY) == 1
    for email, words in ((None, 'Invited people, including by email link'), (True, 'Invited people, including by email link'), (False, 'In the app only')):
        ctx, pg = open_at(organizer('hidden', email, rsvps=2, guests=2), EDIT)
        check(f'organizer, hidden/{email}: both settings as text, and the line', astext(pg, words) and nowide(pg), plain(pg))
        check(f'organizer, hidden/{email}: no counts asked for, nothing said', counted(pg) == 0 and notes(pg) == '', notes(pg))
        retitle(pg); check(f'organizer, hidden/{email}: a title edit saves, with neither setting', saved(pg, {}, ['visibility', 'email_guests']), writes(pg)); ctx.close()
    for vis, to in (('members', 'members'), ('members', 'public'), ('public', 'public')):
        ctx, pg = open_at(organizer(vis), EDIT)
        check(f'organizer, {vis}: the choice without Only people invited', see(pg).locator('option').all_inner_texts() == ['Anyone', 'All members'] and see(pg).input_value() == vis
              and who(pg).is_hidden() and ONLY not in pg.locator('main form').inner_text() and nowide(pg), see(pg).inner_text())
        see(pg).select_option(to); retitle(pg)
        check(f'organizer, {vis} to {to}: saves it, and no email_guests', saved(pg, {'visibility': to}, ['email_guests']), writes(pg)); ctx.close()
    for vis in ('hidden', 'members'):
        ctx, pg = open_at(mock(vis), EDIT)
        check(f'admin, {vis}: both choices as before', see(pg).locator('option').count() == 3 and who(pg).locator('select').count() == 1 and plain(pg) == [] and ONLY not in pg.locator('main form').inner_text(), plain(pg)); ctx.close()
    # the form never waits long for the role: timed from the tap, with the app's real limits, against the same event with no
    # business (no role to read). The role is asked for while the page's other reads are still out
    TIMED = """async ([to, fault]) => { Object.assign(window, fault); const t = performance.now(); location.hash = to;
      while (!document.querySelector('main form[data-guard]') && performance.now() - t < 30000) await new Promise(r => setTimeout(r, 20)); return Math.round(performance.now() - t); }"""
    def timed(fault, biz=True):
        m = mock('hidden' if biz else 'members')
        if not biz: m['tables']['events'][0]['business_id'] = None
        ctx, pg = open_at(m, '#/events', 'delete window.__dbTiming;'); ms = pg.evaluate(TIMED, [EDIT, fault]); text = see(pg).count() == 0; ctx.close(); return ms, text
    for how, fault, more in (('answers', {}, 500), ('fails', {'__readFail': {'business_members': True}}, 500), ('never answers', {'__tableHang': {'business_members': True}}, None)):
        base, (ms, text) = timed(fault, False)[0], timed(fault); most = 4500 if more is None else base + more
        print(f'     {W}: the role read {how}: the form opens in {ms} ms, {base} ms with no role to read')
        check(f'the role read {how}: the form opens in time, {"as text" if fault else "with the choice"}', ms <= most and text == bool(fault), (ms, most, text))
    ctx, pg = open_at(mock('hidden'), '#/events')
    n = pg.evaluate("""async to => { window.__hold = { can_i_manage_event: true }; window.__fromCalls = []; location.hash = to; await new Promise(r => setTimeout(r, 500));
      const n = window.__fromCalls.filter(t => t === 'business_members').length; window.__release('can_i_manage_event'); return n; }""", EDIT)
    check('the role is asked for beside the other reads', n == 1, n); ctx.close()
    # an admin whose role can't be read (the call fails, or never answers): the organizer's form, which opens and saves
    for how, init in (('fails', "window.__readFail = { business_members: true };"), ('never answers', "window.__tableHang = { business_members: true };")):
        ctx, pg = open_at(mock('hidden'), EDIT, init); pg.wait_for_selector('main form', timeout=8000)
        check(f'the role read {how}: the settings as text', astext(pg, 'Invited people, including by email link'), plain(pg))
        pg.evaluate('window.__readFail = window.__tableHang = null')   # the event page after it reads the team too
        retitle(pg); check(f'the role read {how}: the form still saves', saved(pg, {}, ['visibility', 'email_guests']), writes(pg)); ctx.close()
    # the stub answers as the database does
    SEND = """async ([id, sets]) => { const c = (await import('/app/vendor/supabase-js-2.49.4.js')).createClient(), out = [];
      for (const r of sets) { const { error } = await c.from('events').update(r).eq('id', id); out.push(error ? error.code + ' ' + error.message : null); } return out; }"""
    NO = '42501 only an admin changes who sees a hidden event'
    ctx, pg = open_at(organizer('hidden'), '#/events')
    r = pg.evaluate(SEND, [EV, [{'visibility': 'members'}, {'visibility': 'public', 'email_guests': None}, {'email_guests': False}, {'email_guests': True, 'visibility': 'hidden', 'title': 'Same'}]])
    check('stub, organizer, hidden: opening it and the email link refused, unchanged values pass', r == [NO, NO, NO, None], r); ctx.close()
    ctx, pg = open_at(organizer('members'), '#/events')
    r = pg.evaluate(SEND, [EV, [{'visibility': 'hidden'}, {'visibility': 'public'}, {'visibility': 'members'}]])
    check('stub, organizer, open: hiding it refused, the open choices pass', r == [NO, None, None], r); ctx.close()
    ctx, pg = open_at(mock('hidden'), '#/events')
    r = pg.evaluate(SEND, [EV, [{'email_guests': False}, {'visibility': 'members', 'email_guests': None}, {'visibility': 'hidden'}]])
    check('stub, admin: every change passes', r == [None, None, None], r); ctx.close()
    # leaving a team, or being removed, in the stub: the ticks on its hidden series go, unless invited to a night
    for fn, uid, role in (('team_leave', 'u1', 'team'), ('team_remove', 'g1', 'admin')):
        m = mock(); T = m['tables']; T['business_members'] = [{'business_id': BIZ, 'profile_id': 'u1', 'role': role}, {'business_id': BIZ, 'profile_id': 'g1', 'role': 'team'}]
        T['event_series'] = [{'id': i, 'business_id': z, 'title': i, 'visibility': v} for i, z, v in (('hid', BIZ, 'hidden'), ('inv', BIZ, 'hidden'), ('open', BIZ, 'members'), ('other', 'b2', 'hidden'))]
        T['events'].append(dict(T['events'][0], id=U(11), series_id='inv', visibility='hidden')); T['event_invites'] = [{'event_id': U(11), 'profile_id': uid}]
        T['series_regulars'] = [{'series_id': s, 'profile_id': p_} for s in ('hid', 'inv', 'open', 'other') for p_ in (uid, 'u9')]
        ctx, pg = open_at(m, '#/events')
        r = pg.evaluate("""async ([fn, a, uid]) => { const c = (await import('/app/vendor/supabase-js-2.49.4.js')).createClient(); await c.rpc(fn, a);
          const l = (await c.from('series_regulars').select('*')).data; return [uid, 'u9'].map(u => l.filter(x => x.profile_id === u).map(x => x.series_id)); }""", [fn, {'p_business': BIZ, 'p_profile': uid}, uid])
        check(f'stub, {fn}: the tick on the hidden series goes, the rest stay', r == [['inv', 'open', 'other'], ['hid', 'inv', 'open', 'other']], r); ctx.close()

    # 9. An invite to an event in the app only
    LONG = [f'Person Number{i} with-a-long-address{i}@example.com' for i in range(50)]
    ans = lambda n, names, inv=2: {'invited': inv, 'guests': 0, 'total': inv, 'already': 0, 'skipped': {'not_linked': 0, 'stopped': 0, 'unavailable': 0, 'daily_limit': 0, 'app_only': n}, 'left_out': names}
    old = ans(0, []); del old['left_out']; del old['skipped']['app_only']
    R = "left out: they're not on the app, and this event is in the app only."
    for label, a, want in (('two', ans(2, ['Ana Ruiz', 'kai@example.com']), f'Invited 2. 2 {R} Left out: Ana Ruiz, kai@example.com.'), ('one, nobody invited', ans(1, ['Ana Ruiz'], 0), f'Nobody new was invited. 1 {R} Left out: Ana Ruiz.'),
                           ('none', ans(0, []), 'Invited 2.'), ('an answer without the new keys', old, 'Invited 2.'), ('sixty, fifty named', ans(60, LONG), f'Invited 2. 60 {R} Left out: ' + ', '.join(LONG) + ' and 10 more.')):
        ctx, pg = open_at(mock('hidden', False, rpc={'invite_people_to_event': a}), '#/event/' + EV)
        pg.locator('.hostinvites select').select_option(LIST); pg.wait_for_timeout(300)
        pg.locator('.hostinvites button', has_text='Send invites').click(); pg.wait_for_timeout(900)
        fl = pg.locator('p.flash').last
        check(f'event page invite, {label}', fl.inner_text().strip() == want, fl.inner_text())
        box = fl.bounding_box(); check(f'event page invite, {label}: on the screen', box['y'] >= 0 and box['x'] >= 0 and box['x'] + box['width'] <= W and nowide(pg), box)
        if label == 'two': pg.wait_for_timeout(3500); check('names stay longer than an ordinary message', pg.locator('p.flash').count() == 1)
        ctx.close()
    # hidden events 11: a contact whose address is a member's who can be found by email is invited as that member, in the app only
    # or not; one who can't be found by email is left out like anyone not on the app, and nobody is told why
    for label, email, found, want in (('found', False, {'find_level': 'anyone', 'find_by_email': True}, f'Invited 1. 1 {R} Left out: Ana Ruiz.'), ('found by the email switch', False, {'find_level': None, 'find_by_email': True}, f'Invited 1. 1 {R} Left out: Ana Ruiz.'),
                                      ('email switch off', False, {'find_level': 'exact', 'find_by_email': False}, f'Nobody new was invited. 2 {R} Left out: Ana Ruiz, Leo.'),
                                      ('anyone, switch off', False, {'find_level': 'anyone', 'find_by_email': False}, f'Nobody new was invited. 2 {R} Left out: Ana Ruiz, Leo.'),
                                      ('nobody', False, {'find_level': 'nobody', 'find_by_email': True}, f'Nobody new was invited. 2 {R} Left out: Ana Ruiz, Leo.'), ('found, by email link too', None, {'find_level': 'anyone', 'find_by_email': True}, 'Invited 1.')):
        m = mock('hidden', email); T = m['tables']; T['profiles'][2].update(found); T['work_emails'] = [{'profile_id': 'g0', 'email': 'leo@work.example'}]
        T['offline_contacts'] = [{'id': 'oc1', 'owner': 'u1', 'name': 'Leo', 'email': 'Leo@work.example', 'links': []}, {'id': 'oc2', 'owner': 'u1', 'name': 'Ana Ruiz', 'email': 'ana@example.com', 'links': []}]
        T['list_members'] = [{'list_id': LIST, 'profile_id': None, 'offline_id': o} for o in ('oc1', 'oc2')]
        ctx, pg = open_at(m, '#/event/' + EV)
        pg.locator('.hostinvites select').select_option(LIST); pg.wait_for_timeout(300)
        pg.locator('.hostinvites button', has_text='Send invites').click(); pg.wait_for_timeout(900)
        fl = pg.locator('p.flash').last.inner_text().strip(); check(f"a contact with a member's address, {label}", fl == want, fl)
        ctx.close()
    # the dialog on a list's page
    m = mock('hidden', False, rpc={'invite_people_to_event': ans(1, ['Ana Ruiz'])})
    m['tables']['lists'] = [{'id': LIST, 'name': 'Regulars', 'business_id': BIZ, 'owner': None}]; m['tables']['list_members'] = [{'list_id': LIST, 'profile_id': 'g1', 'offline_id': None}]
    ctx, pg = open_at(m, '#/contacts/list/' + LIST)
    pg.wait_for_timeout(600)
    pg.locator('.dt[data-table="list"] input.dt-tick').first.check(timeout=5000); pg.wait_for_timeout(300)
    pg.locator('.dt-bar [data-bulk="invite"]').click(timeout=5000); pg.wait_for_timeout(500)
    d = pg.locator('dialog.inviteev[open]'); d.locator('button[type=submit]').click(); pg.wait_for_timeout(900)
    fl = pg.locator('p.flash').last.inner_text().strip() if pg.locator('p.flash').count() else ''
    check("a list's invite dialog: who was left out", fl == f'Invited 2. 1 {R} Left out: Ana Ruiz.', fl)
    ctx.close()
    b.close()
print('errors:', errs)
