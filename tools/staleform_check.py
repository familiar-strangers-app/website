# Hidden events 10: the event and series edit forms, saved after someone else changed the row.
#  - each form: the save is refused, one line and Reload show by the Save button, everything typed stays, the row keeps the
#    other person's change, leaving still asks; Save again: still refused, still one line; Reload: no question, the other
#    person's value, and the next save goes through
#  - an ordinary save, on a row with no rev yet and on one that has it: saved once, naming the rev the form opened with
#  - while a save is out, pictures included, nothing in the form can be changed or pressed: every control disabled, place
#    results that arrive meanwhile included. After a refusal or a failure all of it is back, the typing kept; one press is
#    one write. End the series and Save lock each other. A press stopped by a check in the form locks nothing
#  - End, then Save, on a form that's behind: still refused
#  - a night that's gone (a series edit removes nights nobody answered): the line, and after Reload the page for an event
#    that isn't there; a Reload that can't load: what the screen shows for that, never the old form
#  - a save that fails for another reason isn't called someone else's change, and can be pressed again
#  - an organizer's form opened before an admin hid the event: the line too
#  - cancelling an event sends no rev and is never refused; the stub counts changes as the database does
# FS_TEST_PORT=<port> python3 tools/staleform_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import base64, json, os, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = os.environ.get('SHOTS')   # a folder for pictures of the line, or none
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ, EV, SER = U(90), U(10), U(30)
stub = open('tools/stub-supabase.js').read()
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)
person = lambda i, h, f: {'id': i, 'handle': h, 'first_name': f, 'last_name': 'Test', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
def mock(rev=None, role='admin', **ev):
    shared = {'business_id': BIZ, 'host_id': 'u9', 'title': 'Supper', 'description': None, 'timezone': 'UTC', 'venue': 'Back room', 'city': 'Auckland', 'address': None, 'visibility': 'members',
              'email_guests': None, 'poster_path': None, 'lat': None, 'lng': None, 'links': [], 'partners': [], 'look': {}, 'poster_line': None, 'rev': rev}
    e = dict(shared, id=EV, series_id=None, detached=False, translations={}, starts_at='2027-01-20T08:00:00+00:00', ends_at='2027-01-20T10:00:00+00:00', cancelled=False, capacity=None)
    e.update(ev)
    s = dict(shared, id=SER, starts_on='2026-12-03', start_time='08:00:00', duration_minutes=120, every_weeks=1, ends_on=None)
    T = {'profiles': [person('u1', 'tim', 'Tim'), person('u9', 'hana', 'Hana')], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'city': 'Auckland', 'parent_id': None, 'logo_path': None}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': role}], 'events': [e], 'event_series': [s],
         'event_organizers': [] if role == 'admin' else [{'event_id': EV, 'profile_id': 'u1'}], 'event_invites': [], 'rsvps': [], 'series_regulars': [], 'guest_invites': [],
         'connections': [], 'business_follows': [], 'my_log_events': [], 'met_at': [], 'offline_contacts': [], 'lists': [], 'list_members': []}
    return {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}}, 'tables': T,
            'rpc': {'am_i_admin': False, 'am_i_approved': True, 'can_i_manage_event': True, 'events_together': [], 'event_insights': None, 'event_invite_people': [],
                    'event_invite_stats': {'invited': 0}, 'my_lists': [], 'series_regular_count': 4}}
LINE = lambda what: f"Someone changed this {what} while you had it open, so your changes weren't saved. Copy anything you want to keep, then reload to see the latest."
# what, table, id, the form's address, where a save lands
FORMS = [('event', 'events', EV, f'#/event/{EV}/edit', '#/event/' + EV), ('series', 'event_series', SER, '#/series/' + SER, '#/b/northside')]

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
    fld = lambda pg, label: pg.locator('main form label.f').filter(has=pg.locator('span:first-child', has_text=label)).locator('input, textarea, select').first
    SAVE = 'main form button.btn:not([type])'
    def save(pg): pg.locator(SAVE).click(); pg.wait_for_timeout(700)
    # Someone else's change: a client of its own, with no rev, so the row's count moves as the database moves it
    def elsewhere(pg, table, id_, sets):
        r = pg.evaluate("""async ([t, id, r]) => (await (await import('/app/vendor/supabase-js-2.49.4.js')).createClient().from(t).update(r).eq('id', id).select('id')).error""", [table, id_, sets])
        assert r is None, r
    row = lambda pg, table, id_: pg.evaluate('([t, id]) => window.__MOCK.tables[t].find(r => r.id === id) || null', [table, id_])
    sent = lambda pg, table: [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and w['op'] == 'update' and 'rev' in w['r']]
    line = lambda pg: pg.locator('main form p.error[role=alert]').filter(has=pg.locator('button'))
    said = lambda pg, what: line(pg).count() == 1 and line(pg).locator('span').inner_text() == LINE(what) and line(pg).locator('button').all_inner_texts() == ['Reload']
    asks = lambda pg: pg.evaluate("(() => { const e = new Event('beforeunload', { cancelable: true }); window.dispatchEvent(e); return e.defaultPrevented; })()")
    at = lambda pg: pg.evaluate('location.hash')
    main = lambda pg: ' '.join(pg.locator('main').inner_text().split())
    nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
    def onscreen(pg): bx = line(pg).bounding_box(); return bx and bx['y'] >= 0 and bx['y'] + bx['height'] <= 900

    for what, table, ID, form, done in FORMS:
        for rev in (None, 4):
            n = f'{what}, rev {rev}: '
            # an ordinary save, nobody else involved
            ctx, pg = open_at(mock(rev), form)
            check(n + 'nothing said before a save', line(pg).count() == 0)
            fld(pg, 'Title').fill('Mine'); save(pg); r = row(pg, table, ID); w = sent(pg, table)
            check(n + 'an ordinary save goes through, naming the rev it opened with', len(w) == 1 and w[0]['rev'] == rev and r['title'] == 'Mine' and r['rev'] == (rev or 0) + 1 and at(pg) == done, (w, r, at(pg)))
            ctx.close()
            # someone else's change in between
            ctx, pg = open_at(mock(rev), form)
            fld(pg, 'Title').fill('Mine'); fld(pg, "What's happening").fill('A long note'); fld(pg, 'Address').fill('12 Side St')
            elsewhere(pg, table, ID, {'title': 'Theirs', 'visibility': 'hidden'})
            typed = lambda: [fld(pg, x).input_value() for x in ('Title', "What's happening", 'Address')] == ['Mine', 'A long note', '12 Side St']
            theirs = lambda: (lambda r: r['title'] == 'Theirs' and r['visibility'] == 'hidden' and r['address'] is None and r['rev'] == (rev or 0) + 1)(row(pg, table, ID))
            save(pg)
            check(n + 'the line and Reload', said(pg, what) and pg.locator('p.flash').count() == 0, main(pg)[-400:])
            check(n + 'on the screen, no wider than it', onscreen(pg) and nowide(pg))
            if SHOTS and rev: pg.screenshot(path=f'{SHOTS}/stale-{what}-{W}.png')
            check(n + 'everything typed is still there, on the same form', typed() and at(pg) == form)
            check(n + "the row holds the other person's change", theirs(), row(pg, table, ID))
            check(n + 'leaving still asks', asks(pg))
            save(pg)
            check(n + 'Save again: refused again, one line, all still typed', said(pg, what) and typed() and theirs() and [x['rev'] for x in sent(pg, table)] == [rev, rev], sent(pg, table))
            pg.locator('main .savebar button', has_text='Save').click(); pg.wait_for_timeout(700)
            check(n + 'Save in the bar at the top: the line is brought into view', said(pg, what) and onscreen(pg))
            line(pg).locator('button').click(); pg.wait_for_timeout(900)
            check(n + "Reload: the other person's values, no line, nothing unsaved", at(pg) == form and fld(pg, 'Title').input_value() == 'Theirs' and fld(pg, 'Who can see it').input_value() == 'hidden'
                  and fld(pg, "What's happening").input_value() == '' and line(pg).count() == 0 and not asks(pg), main(pg)[:300])
            fld(pg, 'Address').fill('12 Side St'); save(pg); r = row(pg, table, ID)
            check(n + 'after Reload the save goes through, over nothing', at(pg) == done and r['title'] == 'Theirs' and r['visibility'] == 'hidden' and r['address'] == '12 Side St' and r['rev'] == (rev or 0) + 2, r)
            ctx.close()

        # The lock: Save goes out, and its answer is held back
        LIVE = "() => [...(document.querySelector('main form[data-guard]') || { elements: [] }).elements].filter(e => !e.disabled).map(e => e.outerHTML.slice(0, 80))"
        live = lambda pg: pg.evaluate(LIVE)
        inert = lambda pg: pg.evaluate("(document.querySelector('main form[data-guard]') || {}).inert === true")
        hold = lambda pg: pg.evaluate('t => { window.__hold = { [t]: 1 }; }', table)
        release = lambda pg: (pg.evaluate('t => window.__release(t)', table), pg.wait_for_timeout(600))
        ups = lambda pg: len([w for w in pg.evaluate('window.__writes || []') if w['table'] == table and w['op'] == 'update'])
        for how in ('saved', 'refused', 'failed'):
            ctx, pg = open_at(mock(2), form)
            fld(pg, 'Title').fill('Mine'); before = live(pg)
            if how == 'refused': elsewhere(pg, table, ID, {'title': 'Theirs'})
            if how == 'failed': pg.evaluate('t => { window.__tableFail = { [t]: 1 }; }', table)
            n = ups(pg); hold(pg); save(pg)
            check(f'{what}, {how}: locked while the save is out: the fields, Save in both places' + (', End' if what == 'series' else ''), len(before) > 20 and live(pg) == [] and inert(pg) and fld(pg, 'Title').is_disabled()
                  and pg.locator(SAVE).is_disabled() and pg.locator('main .savebar button:enabled').count() == 0 and (what == 'event' or pg.locator('main form button', has_text='End the series').is_disabled()), live(pg)[:3])
            pg.keyboard.press('Enter'); pg.wait_for_timeout(200)
            check(f'{what}, {how}: one press, one write, nothing said yet', ups(pg) == n + 1 and at(pg) == form and pg.locator('p.flash').count() == 0, (ups(pg), n))
            release(pg)
            if how == 'saved':
                check(f'{what}, saved: Saved said once, moved on', pg.locator('p.flash').all_inner_texts() == ['Saved'] and at(pg) == done and row(pg, table, ID)['title'] == 'Mine', at(pg))
            else:
                check(f'{what}, {how}: unlocked, all that was typed still there', [x for x in live(pg) if 'Reload' not in x] == before and not inert(pg) and fld(pg, 'Title').input_value() == 'Mine' and at(pg) == form
                      and (said(pg, what) if how == 'refused' else pg.locator('p.flash.bad').count() == 1 and line(pg).count() == 0), (len(live(pg)), len(before)))
                if at(pg) == form: save(pg)
                if how == 'refused': check(f'{what}, refused: a second Save is refused again', said(pg, what) and row(pg, table, ID)['title'] == 'Theirs' and [x['rev'] for x in sent(pg, table)] == [2, 2] and at(pg) == form, sent(pg, table))
                else: check(f'{what}, failed: a second Save goes through', row(pg, table, ID)['title'] == 'Mine' and at(pg) == done, at(pg))
            ctx.close()
        # a place looked up before Save, answered while it's out: its result can't be picked until the form is back
        ctx, pg = open_at(mock(2), form)
        pg.route('https://photon.komoot.io/**', lambda r: r.fulfill(status=200, content_type='application/json', headers={'access-control-allow-origin': '*'}, body=json.dumps({'features': [{'properties': {'name': 'The Shed', 'osm_key': 'amenity', 'street': 'Dock Rd', 'housenumber': '1', 'city': 'Auckland'}, 'geometry': {'coordinates': [174.7, -36.8]}}]})))
        fld(pg, 'Title').fill('Mine'); hold(pg); pg.evaluate("window.__hold.businesses = 1")
        pg.locator('main form .place input[type=search]').fill('The Shed'); pg.wait_for_timeout(500); save(pg)
        pg.evaluate("window.__release('businesses')"); pg.wait_for_timeout(400); opt = pg.locator('main form .place .mention-opt'); n = opt.count()
        if n and opt.first.is_visible(): bx = opt.first.bounding_box(); opt.first.scroll_into_view_if_needed(); bx = opt.first.bounding_box(); pg.mouse.click(bx['x'] + 5, bx['y'] + 5)
        check(f"{what}: a place result that arrives while it's out can't be picked", n == 1 and inert(pg) and fld(pg, 'Address').input_value() == '', n); ctx.close()
        # an upload that fails unlocks too
        ctx, pg = open_at(mock(2), form)
        fld(pg, 'Title').fill('Mine'); n = len(live(pg)); pg.evaluate("() => { crypto.randomUUID = () => { throw new Error('no upload'); }; }")
        pg.locator('main form .imgfield input[type=file]').first.set_input_files({'name': 'p.png', 'mimeType': 'image/png', 'buffer': PNG}); pg.wait_for_timeout(700); n = len(live(pg)); save(pg)
        check(f'{what}: an upload that throws leaves the form open, nothing written', len(live(pg)) == n and not inert(pg) and ups(pg) == 0 and pg.locator('p.flash.bad').count() == 1 and fld(pg, 'Title').input_value() == 'Mine', (len(live(pg)), n, ups(pg))); ctx.close()
        # stopped by a check in the form: nothing sent, nothing locked
        ctx, pg = open_at(mock(2), form)
        n = len(live(pg)); fld(pg, 'Title').fill(''); save(pg)
        check(f'{what}: an empty title stops Save and locks nothing', len(live(pg)) == n and not inert(pg) and ups(pg) == 0, (len(live(pg)), n))
        if what == 'event':
            fld(pg, 'Title').fill('Mine'); pg.locator('main form input[type=datetime-local]').nth(1).fill('2027-01-19T08:00'); save(pg)
            check('event: an end before the start stops Save and locks nothing', len(live(pg)) == n and not inert(pg) and ups(pg) == 0 and pg.locator('main form p.error:visible').filter(has_text='start').count() == 1, (len(live(pg)), n))
        ctx.close()

        # a save that fails for another reason
        ctx, pg = open_at(mock(2), form)
        fld(pg, 'Title').fill('Mine'); pg.evaluate('t => { window.__tableFail = { [t]: 1 }; }', table); save(pg)
        check(f'{what}: a failed connection is not called a change', line(pg).count() == 0 and pg.locator('p.flash.bad').count() == 1 and fld(pg, 'Title').input_value() == 'Mine' and row(pg, table, ID)['title'] == 'Supper', main(pg)[-300:])
        save(pg); check(f'{what}: and Save works after it', row(pg, table, ID)['title'] == 'Mine' and at(pg) == done, at(pg))
        ctx.close()

        # Reload when the connection is down: the old form is gone, whatever the screen shows
        ctx, pg = open_at(mock(2), form)
        fld(pg, 'Title').fill('Mine'); elsewhere(pg, table, ID, {'title': 'Theirs'}); save(pg)
        pg.evaluate('t => { window.__tableFail = { [t]: true }; }', table); line(pg).locator('button').click(); pg.wait_for_timeout(2200)
        ok = "The link is fine. It's probably your connection." in main(pg) if what == 'event' else pg.locator('p.flash.bad').count() == 1
        check(f'{what}: a Reload that fails shows what the screen shows for that, never the old form', ok and pg.locator('main form').count() == 0, main(pg)[:300])
        ctx.close()

    # End the series locks the form too, sends no rev, and lands as before
    STAY = "window.confirm = m => !/Leave without/.test(m);"
    end = lambda pg: (pg.locator('main form button', has_text='End the series').click(), pg.wait_for_timeout(500))
    ctx, pg = open_at(mock(2), FORMS[1][3], STAY)
    pg.evaluate('window.__hold = { series_end: 1 }'); end(pg)
    check('End: locked while it is out, Save and the fields', pg.locator(SAVE).is_disabled() and fld(pg, 'Title').is_disabled() and pg.evaluate("document.querySelector('main form[data-guard]').inert"))
    pg.evaluate("window.__release('series_end')"); pg.wait_for_timeout(500); r = row(pg, 'event_series', SER)
    calls = [x['args'] for x in pg.evaluate('window.__rpcs || []') if x['fn'] == 'series_end']
    check('End: series_end called once with the series alone, no save of the row, ended, moved on', calls == [{'p': SER}] and [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'event_series'] == []
          and r['ended_at'] and r['ends_on'] and at(pg) == FORMS[1][4], (calls, r.get('ended_at'), r['ends_on'], at(pg))); ctx.close()
    # Another admin ended the series and renamed it; End here changes nothing more. A Save after it is still behind theirs
    ctx, pg = open_at(mock(2), FORMS[1][3], STAY)
    fld(pg, 'Title').fill('Mine'); day = pg.evaluate("new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 10)")
    elsewhere(pg, 'event_series', SER, {'title': 'Theirs', 'ends_on': day}); end(pg)
    check('End on a form with changes: still there after choosing to stay', pg.locator('main form[data-guard]').count() == 1 and fld(pg, 'Title').is_enabled(), at(pg))
    if pg.locator('main form[data-guard]').count(): save(pg)
    r = row(pg, 'event_series', SER)
    check("End, then Save, after another admin's change: refused, theirs kept", r['title'] == 'Theirs' and r['ends_on'] == day and said(pg, 'series'), (r['title'], r['ends_on'], at(pg))); ctx.close()

    # A night a series edit removed while its form was open: the save finds no row, with no error
    ctx, pg = open_at(mock(None, series_id=SER), FORMS[0][3])
    fld(pg, 'Title').fill('Mine'); pg.evaluate('window.__MOCK.tables.events.length = 0'); save(pg)
    check("a night that's gone: the line, the typing kept", said(pg, 'event') and fld(pg, 'Title').input_value() == 'Mine' and at(pg) == FORMS[0][3], main(pg)[-300:])
    line(pg).locator('button').click(); pg.wait_for_timeout(900)
    check("a night that's gone: Reload says so", "This event isn't here anymore" in main(pg) and pg.locator('main form').count() == 0, main(pg)[:300]); ctx.close()

    # An organizer's form, opened while the event was open; an admin hides it. They're told it changed, not a bare error
    ctx, pg = open_at(mock(1, role='team'), FORMS[0][3])
    fld(pg, 'Title').fill('Mine')
    pg.evaluate("window.__MOCK.tables.events[0].visibility = 'hidden'; window.__MOCK.tables.events[0].rev = 2"); save(pg)
    check('an organizer, the event hidden meanwhile: the line', said(pg, 'event') and row(pg, 'events', EV)['visibility'] == 'hidden', main(pg)[-300:]); ctx.close()

    # Cancelling from a page that's behind: no rev sent, never refused
    ctx, pg = open_at(mock(1, series_id=SER), '#/event/' + EV)
    elsewhere(pg, 'events', EV, {'title': 'Theirs'})
    pg.evaluate("window.confirm = () => true"); pg.locator('main button', has_text='Cancel this night').first.click(); pg.wait_for_timeout(900); r = row(pg, 'events', EV)
    check('cancelling sends no rev, and goes through', r['cancelled'] is True and r['title'] == 'Theirs' and r['rev'] == 3 and sent(pg, 'events') == [], r); ctx.close()

    # The stub counts as the database does
    SEND = """async ([t, id, sets]) => { const c = (await import('/app/vendor/supabase-js-2.49.4.js')).createClient(), out = [];
      for (const r of sets) { const { error } = await c.from(t).update(r).eq('id', id); out.push([error ? error.code + ' ' + error.message : null, window.__MOCK.tables[t].find(x => x.id === id).rev]); } return out; }"""
    NO = 'FS409 changed since it was opened'
    for what, table, ID, form, done in FORMS:
        same = {'starts_at': '2027-01-20T08:00:00.000Z'} if table == 'events' else {'start_time': '08:00'}
        ctx, pg = open_at(mock(), '#/events')
        r = pg.evaluate(SEND, [table, ID, [{'title': 'Supper', 'rev': None}, same, {'host_id': 'u1'}, {'title': 'A', 'rev': None}, {'title': 'B', 'rev': None}, {'title': 'B'}, {'title': 'C', 'rev': 1}, {'title': 'C', 'rev': 2}, {'title': 'C', 'rev': 9}]])
        check(f'stub, {what}: no change and a new host don\'t count, a change does, an old rev is refused', r == [[None, None], [None, None], [None, None], [None, 1], [NO, 1], [None, 2], [NO, 2], [None, 3], [NO, 3]], r); ctx.close()
    b.close()
print('errors:', errs)
