# Hidden events 06: the app's own screens with a hidden event in them, once as one of its readers and once not.
#  - The stub (tools/stub-supabase.js, readsEvent) answers "who can see" as private.can_see_event does: the invited,
#    anyone going or maybe, organizers, the business's admins and team, and on a series its regulars and anyone invited
#    to any night. Everyone else gets no row, no RSVPs, and the private page from public_event.
#  - Events list, calendar, map, the business page and its count, the business's events, the public business page's
#    next event, the dashboard's Events tile (admins and team alike), the event page, and a "met at" line: a reader sees
#    the hidden event like any other (no label), anyone else sees nothing of it, and no count gives it away.
#  - Share on a hidden event: only those who run it and its business's team; a guest gets no button, and the card's
#    own address shows them the event page. A role that can't be read withholds Share. Other events: as before.
#  - "Add to my calendar" only for someone who can see the event (app, public page, guest-invite page).
#  - A team member who wasn't invited can answer it; someone who can't see it can't, and the stub refuses with 42501.
# Usage: python3 tools/hiddenscreens_check.py 390   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
from datetime import datetime, timedelta, timezone
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(name)

iso = lambda d: d.astimezone(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
day = (datetime.now(timezone.utc) + timedelta(days=2)).replace(hour=10, minute=0, second=0, microsecond=0)
MONTH = day.strftime('%Y-%m')
def eid(n): return '00000000-0000-4000-8000-%012d' % n
EH, EM, EP, S1, S2 = eid(1), eid(2), eid(3), eid(4), eid(5)
SECRET, SERIES = 'Secret supper', 'Hidden weekly'
def ev(i, title, start, vis, biz='b1', **kw):
    e = {'id': i, 'host_id': 'u9', 'business_id': biz, 'series_id': None, 'title': title, 'translations': {}, 'starts_at': iso(start),
         'ends_at': iso(start + timedelta(hours=2)), 'timezone': 'UTC', 'venue': 'Back room', 'city': 'Auckland', 'address': '1 Queen St',
         'description': 'Dinner.', 'visibility': vis, 'cancelled': False, 'poster_path': None, 'lat': None, 'lng': None, 'links': [], 'partners': []}
    e.update(kw); return e
EVENTS = [ev(EH, SECRET, day, 'hidden', lat=-36.85, lng=174.76),
          ev(EM, 'Open night', day + timedelta(hours=2), 'members', lat=-36.86, lng=174.77),
          ev(EP, 'Public showcase', day + timedelta(hours=4), 'public', lat=-36.87, lng=174.78),
          ev(S1, SERIES, day + timedelta(days=1), 'hidden', biz='b2', series_id='ser1'),
          ev(S2, SERIES, day + timedelta(days=8), 'hidden', biz='b2', series_id='ser1')]
person = lambda i, h, f, l: {'id': i, 'handle': h, 'first_name': f, 'last_name': l, 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
PEOPLE = [person('u1', 'timbern', 'Tim', 'Bern'), person('u9', 'hana', 'Hana', 'Host'), person('u5', 'ana', 'Ana', 'Guest')]
# what each kind of member has, on top of the base data
ROLES = {
    'guest': {'event_invites': [{'event_id': EH, 'profile_id': 'u1'}]},
    'going': {'rsvps': [{'event_id': EH, 'profile_id': 'u1', 'status': 'going', 'visibility': 'public'}]},
    'other': {},
    'notgoing': {'rsvps': [{'event_id': EH, 'profile_id': 'u1', 'status': 'not_going', 'visibility': 'public'}]},
    'team': {'business_members': [{'business_id': 'b1', 'profile_id': 'u1', 'role': 'team'}]},
    'admin': {'business_members': [{'business_id': 'b1', 'profile_id': 'u1', 'role': 'admin'}], 'manage': True},
    'organizer': {'event_organizers': [{'event_id': EH, 'profile_id': 'u1', 'added_by': 'u9'}], 'manage': True},   # added by an admin of the business, so they hold their place (private.event_organizer_holds)
    'regular': {'series_regulars': [{'series_id': 'ser1', 'profile_id': 'u1'}]},
    'invited_s1': {'event_invites': [{'event_id': S1, 'profile_id': 'u1'}]},
}
def mock(role, signed_in=True, rpc=None):
    r = ROLES[role]
    t = {'profiles': PEOPLE, 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [{'id': 'b1', 'name': 'Northside Records', 'handle': 'northside', 'city': 'Auckland', 'parent_id': None, 'logo_path': None},
                        {'id': 'b2', 'name': 'Eastside Hall', 'handle': 'eastside', 'city': 'Auckland', 'parent_id': None, 'logo_path': None}],
         'business_members': [{'business_id': 'b1', 'profile_id': 'u9', 'role': 'admin'}, {'business_id': 'b2', 'profile_id': 'u9', 'role': 'admin'}] + r.get('business_members', []),
         'events': json.loads(json.dumps(EVENTS)),
         'rsvps': [{'event_id': EH, 'profile_id': 'u5', 'status': 'going', 'visibility': 'public'}] + r.get('rsvps', []),
         'event_organizers': r.get('event_organizers', []), 'event_invites': r.get('event_invites', []), 'series_regulars': r.get('series_regulars', []),
         'event_series': [{'id': 'ser1', 'business_id': 'b2', 'title': SERIES, 'every_weeks': 1, 'start_time': '10:00:00', 'timezone': 'UTC'}],
         'offline_contacts': [{'id': 'oc1', 'owner': 'u1', 'name': 'Kai Friend', 'links': []}],
         'met_at': [{'id': 'm1', 'owner': 'u1', 'offline_id': 'oc1', 'event_id': EH}],
         'my_log_events': [], 'connections': [], 'business_follows': []}
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}} if signed_in else None, 'tables': t,
         'rpc': {'am_i_admin': False, 'am_i_approved': True, 'events_together': [], 'can_i_manage_event': bool(r.get('manage'))}}
    m['rpc'].update(rpc or {})
    return m

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_at(m, path, init=''):
        ctx = b.new_context(viewport={'width': W, 'height': 900}, timezone_id='UTC', locale='en', accept_downloads=True)
        ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        ctx.route('https://basemaps.cartocdn.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pe = []
        pg.on('pageerror', lambda e: pe.append(str(e)))
        pg.goto(BASE + path); pg.wait_for_timeout(1800)
        return ctx, pg, pe
    text = lambda pg: pg.locator('body').inner_text()
    def no_label(pg):   # no "private" label for anyone who reads it, and no error screen
        x = text(pg).lower()
        return 'only people invited' not in x and 'private' not in x and 'something went wrong' not in x and "couldn't load" not in x

    # 1. Events list, calendar and map ---------------------------------------------------------------------------------
    for role, sees in (('guest', True), ('team', True), ('other', False), ('notgoing', False)):
        ctx, pg, pe = open_at(mock(role), '/app/#/events')
        x = text(pg)
        check(f'events list, {role}: the hidden event ' + ('in its place' if sees else 'nowhere'), (SECRET in x) == sees and 'Open night' in x, x[:400])
        if sees: check(f'events list, {role}: no label', no_label(pg), x[:400])
        check(f'events list, {role}: a hidden series of another business stays out', SERIES not in x, x[:400])
        check(f'events list, {role}: no page errors', not pe, pe); ctx.close()
    ctx, pg, pe = open_at(mock('regular'), '/app/#/events')
    check('events list, regular of a hidden series: its nights show', SERIES in text(pg) and SECRET not in text(pg), text(pg)[:400]); ctx.close()

    for role, sees in (('guest', True), ('other', False)):
        ctx, pg, pe = open_at(mock(role), '/app/#/events/calendar/' + MONTH)
        x = text(pg)
        n = pg.locator('a.cal-ev').count()
        check(f'calendar, {role}: the hidden event ' + ('on its day and in the list' if sees else 'nowhere'), (SECRET in x) == sees and 'Open night' in x, x[:400])
        check(f'calendar, {role}: as many marks as events it may see', n == (3 if sees else 2), n)
        check(f'calendar, {role}: no page errors', not pe, pe); ctx.close()

        ctx, pg, pe = open_at(mock(role), '/app/#/events/map')
        pg.wait_for_timeout(800)
        pins = pg.locator('.leaflet-overlay-pane .leaflet-interactive').count()
        check(f'map, {role}: ' + ('a pin for it too' if sees else 'no pin for it'), pins == (3 if sees else 2), pins)
        check(f'map, {role}: its title nowhere on the page', (SECRET in text(pg)) == False or sees, text(pg)[:300])
        check(f'map, {role}: no page errors', not pe, pe); ctx.close()

    # 2. The business page and its count, the business's events, the public page's next event -------------------------
    for role, sees in (('guest', True), ('other', False)):
        ctx, pg, pe = open_at(mock(role), '/app/#/b/northside')
        x = text(pg)
        check(f'business page, {role}: the count of upcoming events', ('3 events coming up' if sees else '2 events coming up') in x, x[:500])
        check(f'business page, {role}: no page errors', not pe, pe); ctx.close()
        ctx, pg, pe = open_at(mock(role), '/app/#/events/by/northside')
        x = text(pg)
        check(f"business's events, {role}: the hidden event " + ('listed' if sees else 'not listed'), (SECRET in x) == sees and 'Public showcase' in x, x[:400])
        ctx.close()
    for role, signed in (('guest', True), ('other', True), ('other', False)):
        ctx, pg, pe = open_at(mock(role, signed_in=signed), '/app/business.html?h=northside')
        x = text(pg)
        check(f'public business page, {role}{"" if signed else " signed out"}: the next public event, never the hidden one',
              'Public showcase' in x and SECRET not in x and 'Open night' not in x, x[:400])
        check(f'public business page, {role}: no page errors', not pe, pe); ctx.close()

    # 3. The dashboard's Events tile counts hidden events for admins and team alike; anyone else never gets it ----------
    for role in ('admin', 'team'):
        ctx, pg, pe = open_at(mock(role), '/app/#/b/northside/manage')
        tile = pg.locator('.dash-tile[data-section="events"]')
        check(f'dashboard, {role}: the Events tile counts the hidden event', tile.count() == 1 and '3 events coming up' in tile.inner_text(), text(pg)[:400])
        check(f'dashboard, {role}: no page errors', not pe, pe); ctx.close()
    ctx, pg, pe = open_at(mock('guest'), '/app/#/b/northside/manage')
    check('dashboard, guest (not on the team): no dashboard, the business page instead', pg.locator('.dash').count() == 0 and pg.url.endswith('#/b/northside'), pg.url)
    ctx.close()

    # 4. The event page -------------------------------------------------------------------------------------------------
    share = lambda pg: pg.locator('a[href^="#/event/"][href$="/card"]').count()   # not "Show at the door" (#/card)
    cal = lambda pg: pg.locator('button', has_text='Add to calendar').count()
    for role in ('guest', 'going', 'team', 'admin', 'organizer'):
        ctx, pg, pe = open_at(mock(role), '/app/#/event/' + EH)
        x = text(pg)
        check(f'event page, {role}: the event as any other (title, who is going, RSVP, show me)', SECRET in x and 'Ana Guest' in x
              and pg.locator('.rsvp-seg button').count() == 3 and 'Show my name on the guest list' in x and pg.locator('.evpriv').count() == 0, x[:500])
        check(f'event page, {role}: no label', no_label(pg), x[:500])
        check(f'event page, {role}: Add to calendar offered', cal(pg) == 1, cal(pg))
        runs = role in ('team', 'admin', 'organizer')
        check(f'event page, {role}: Share ' + ('offered' if runs else 'not offered'), share(pg) == (1 if runs else 0), share(pg))
        check(f'event page, {role}: no page errors', not pe, pe); ctx.close()
        ctx, pg, pe = open_at(mock(role), f'/app/#/event/{EH}/card')
        check(f'share card address, {role}: ' + ('the card' if runs else 'refused, the event page instead'),
              (pg.locator('.showcard').count() == 1) == runs and (runs or (SECRET in text(pg) and share(pg) == 0 and no_label(pg))), text(pg)[:300])
        check(f'share card address, {role}: no page errors', not pe, pe); ctx.close()

    # a team member whose role can't be read: no Share, the page as normal
    ctx, pg, pe = open_at(mock('team'), '/app/#/events')
    pg.evaluate("window.__readFail = { business_members: 99 }; location.hash = '#/event/" + EH + "'"); pg.wait_for_timeout(4000)
    check("event page, team whose role can't be read: Share withheld, the page as normal", share(pg) == 0 and SECRET in text(pg) and no_label(pg), text(pg)[:300])
    pg.evaluate("location.hash = '#/event/" + EH + "/card'"); pg.wait_for_timeout(4000)
    check("share card address, team whose role can't be read: the event page", pg.locator('.showcard').count() == 0 and SECRET in text(pg), text(pg)[:300])
    check("role can't be read: no page errors", not pe, pe); ctx.close()

    # events that aren't hidden: Share and the card as before, for anyone
    for e in (EM, EP):
        ctx, pg, pe = open_at(mock('other'), '/app/#/event/' + e)
        check(f'event page, other, not hidden ({e[-1]}): Share as before', share(pg) == 1 and cal(pg) == 1, share(pg)); ctx.close()
        ctx, pg, pe = open_at(mock('other'), f'/app/#/event/{e}/card')
        check(f'share card address, other, not hidden ({e[-1]}): the card as before', pg.locator('.showcard').count() == 1, text(pg)[:200]); ctx.close()

    # someone who can't see it: an old link, a withdrawn invite, a "not going" without an invite
    for role in ('other', 'notgoing'):
        for path in ('/app/#/event/' + EH, f'/app/#/event/{EH}/card'):
            ctx, pg, pe = open_at(mock(role), path)
            x = text(pg)
            check(f'{path.split("#")[1]}, {role}: the private page, nothing of the event', pg.locator('.evpriv').count() == 1 and 'This is a private event' in x
                  and 'Northside Records' in x and SECRET not in x and 'Back room' not in x and cal(pg) == 0 and share(pg) == 0
                  and pg.locator('.showcard').count() == 0 and 'Something went wrong' not in x, x[:300])
            check(f'{path.split("#")[1]}, {role}: no page errors', not pe, pe); ctx.close()

    # a hidden series: its regulars and anyone invited to any night read every night
    for role, sees in (('regular', True), ('invited_s1', True), ('other', False), ('guest', False)):
        ctx, pg, pe = open_at(mock(role), '/app/#/event/' + S2)
        x = text(pg)
        check(f'series night, {role}: ' + ('the night as any event' if sees else 'the private page'),
              ((SERIES in x and pg.locator('.evpriv').count() == 0) if sees else (pg.locator('.evpriv').count() == 1 and SERIES not in x)), x[:300])
        ctx.close()

    # a team member who wasn't invited answers it
    ctx, pg, pe = open_at(mock('team'), '/app/#/event/' + EH)
    pg.locator('.rsvp-seg button', has_text='Going').first.click(); pg.wait_for_timeout(2000)
    w = [x for x in pg.evaluate('window.__writes || []') if x.get('table') == 'rsvps']
    check('team member, not invited: the RSVP saves', any(x['op'] == 'insert' and x['r'].get('status') == 'going' for x in w) and 'Saved.' in text(pg)
          and "didn't save" not in text(pg), (w, text(pg)[:200]))
    check('team member, not invited: shown as going after', pg.locator('.rsvp-seg button[aria-checked="true"]', has_text='Going').count() == 1)
    check('team member RSVP: no page errors', not pe, pe); ctx.close()

    # 5. A "met at" line: shown to a reader, left out for anyone else -------------------------------------------------------
    for role, sees in (('guest', True), ('other', False)):
        ctx, pg, pe = open_at(mock(role), '/app/#/person/oc1')
        x = text(pg)
        check(f'met at, {role}: ' + ('the line with the event' if sees else 'the line left out'),
              (pg.locator(f'a[href="#/event/{EH}"]').count() == 1 and 'Met at' in x) if sees else (SECRET not in x and 'Met at' not in x and 'Kai Friend' in x), x[:300])
        check(f'met at, {role}: no page errors', not pe, pe); ctx.close()

    # 6. The public event page and the guest-invite page: Add to my calendar only for someone who sees it -----------------
    for signed in (False, True):
        ctx, pg, pe = open_at(mock('other', signed_in=signed), '/app/event.html?id=' + EH)
        x = text(pg)
        check(f'public page, not a reader{" (signed in)" if signed else ""}: the private page, no calendar',
              pg.locator('.evpriv').count() == 1 and SECRET not in x and 'Add to my calendar' not in x, x[:300])
        check(f'public page, not a reader: no page errors', not pe, pe); ctx.close()
    ctx, pg, pe = open_at(mock('guest'), '/app/event.html?id=' + EH)
    check('public page, a signed-in reader: into the app, where the calendar is offered', pg.url.endswith('#/event/' + EH) and cal(pg) == 1, pg.url)
    ctx.close()
    hidden_pub = {'id': EH, 'title': SECRET, 'translations': {}, 'starts_at': iso(day), 'ends_at': iso(day + timedelta(hours=2)), 'timezone': 'UTC',
                  'venue': 'Back room', 'city': 'Auckland', 'address': None, 'description': 'Dinner.', 'members_only': True, 'cancelled': False, 'rsvp_open': True,
                  'over': False, 'poster_path': None, 'cover_path': None, 'look': {}, 'poster_line': None, 'visibility': 'hidden',
                  'host': {'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'business': True}, 'house': False, 'signed_in': False, 'my_rsvp': None}
    G = '00000000-0000-4000-8000-0000000000a1'
    for match, sees in ((EH, True), (EP, False)):
        gv = {'event_id': match, 'first_name': 'Kai', 'from_name': 'Northside Records', 'message': None, 'rsvp': None, 'can_rsvp': True, 'address': None, 'description': 'Dinner.'}
        ctx, pg, pe = open_at(mock('other', signed_in=False, rpc={'public_event': hidden_pub, 'guest_invite_view': gv}), f'/app/event.html?id={EH}&g={G}')
        x = text(pg)
        check('guest-invite page, ' + ('their own invite: the event and Add to my calendar' if sees else 'an invite to another event: private, no calendar'),
              (SECRET in x and 'Add to my calendar' in x) if sees else (pg.locator('.evpriv').count() == 1 and 'Add to my calendar' not in x), x[:300])
        check('guest-invite page: no page errors', not pe, pe); ctx.close()

    # 7. The stub's table reads and its functions agree on who sees it; a write by someone who can't is refused -------------
    probe = """async () => {
      const m = await import('/app/vendor/supabase-js-2.49.4.js'), c = m.createClient();
      const ev = await c.from('events').select('*').eq('id', '%s');
      const rs = await c.from('rsvps').select('*').eq('event_id', '%s');
      const og = await c.from('event_organizers').select('*').eq('event_id', '%s');
      const pe = await c.rpc('public_event', { p_id: '%s' });
      const ins = await c.from('rsvps').insert({ event_id: '%s', profile_id: 'u1', status: 'going', visibility: 'public' });
      return { rows: ev.data.length, rsvps: rs.data.length, priv: !!(pe.data && pe.data.private), title: pe.data && pe.data.title, insErr: ins.error && ins.error.code };
    }""" % ((EH,) * 5)
    for role, sees in (('guest', True), ('team', True), ('other', False), ('notgoing', False)):
        ctx, pg, pe = open_at(mock(role), '/app/#/events')
        r = pg.evaluate(probe)
        ok = (r['rows'] == 1 and r['rsvps'] >= 1 and not r['priv'] and r['title'] == SECRET and r['insErr'] is None) if sees \
            else (r['rows'] == 0 and r['rsvps'] == 0 and r['priv'] and r['title'] is None and r['insErr'] == '42501')
        check(f'stub, {role}: table reads, public_event and an RSVP write agree', ok, r); ctx.close()
    ctx, pg, pe = open_at(mock('other', signed_in=False), '/app/event.html?id=' + EP)
    r = pg.evaluate(probe)
    check('stub, signed out: no hidden event', r['rows'] == 0 and r['priv'], r); ctx.close()
    b.close()
print('errors:', errs)   # the last line check.sh reads: errors: [] when clean
raise SystemExit(1 if errs else 0)
