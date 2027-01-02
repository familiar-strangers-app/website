# The public event page (/app/event.html?id=), the redirects into and out of it, and the Look section of the event form.
# Usage: python3 tools/eventpage_check.py   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE as ROOT
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
qr = 'export default {toCanvas(c,u,o){c.width=o.width;c.height=o.width;window.__qr=u;const x=c.getContext("2d");x.fillRect(0,0,20,20);return Promise.resolve()}}'
EID = '00000000-0000-4000-8000-0000000000e1'
BASE = ROOT + '/app/'
def pub(**over):
    e = {'id': EID, 'title': 'Northside showcase #12', 'translations': {}, 'starts_at': '2026-12-18T02:00:00Z', 'ends_at': '2026-12-18T07:00:00Z',
         'timezone': 'America/Mexico_City', 'venue': 'Foro Norte', 'city': 'Mexico City', 'address': None, 'description': 'Three new acts, then DJs.',
         'members_only': False, 'cancelled': False, 'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None,
         'look': {}, 'poster_line': 'Bring someone you would like us to meet.',
         'host': {'name': 'Northside Records', 'handle': 'northside', 'logo_path': None, 'business': True}, 'house': False, 'signed_in': False, 'my_rsvp': None}
    e.update(over); return e
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail if not ok else '')
    if not ok: fails.append(name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(w, mock, rpc_fail=0, init=''):
        ctx = b.new_context(viewport={'width': w, 'height': 900}, accept_downloads=True)
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + (f';window.__rpcFail={rpc_fail};' if rpc_fail else '') + (';' + init if init else ''))
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=qr))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        ctx.route('**/storage/v1/object/public/media/**', lambda r: r.fulfill(status=200, content_type='image/jpeg',
            headers={'Access-Control-Allow-Origin': '*'}, body=open('/tmp/k/' + ('wide.jpg' if 'wide' in r.request.url else 'poster.jpg'), 'rb').read()))
        return ctx
    def open_page(w, ev, url=None, session=None, rpc_fail=0, extra=None, init=''):
        mock = {'session': session, 'tables': {}, 'rpc': {'public_event': ev}}
        if extra: mock.update(extra)
        ctx = ctx_for(w, mock, rpc_fail, init); pg = ctx.new_page(); errs = []
        pg.on('pageerror', lambda e: errs.append(str(e)))
        pg.goto(url or BASE + 'event.html?id=' + EID); pg.wait_for_timeout(1500)
        return ctx, pg, errs

    for w in (390, 1280):
        # a public event, seen by a stranger, no poster: the host template
        ctx, pg, errs = open_page(w, pub())
        txt = pg.locator('main').inner_text()
        check(f'{w}: title, invited, host', 'Northside showcase #12' in txt and 'you’re invited to' in txt.lower() and 'Run by Northside Records' in txt, txt[:200])
        check(f'{w}: area only, with the RSVP note', 'Foro Norte, Mexico City' in txt and 'The address shows once you RSVP.' in txt)
        check(f'{w}: description shown on a public event', 'Three new acts' in txt)
        check(f'{w}: host links to the business page', pg.locator('.evhost a[href="business.html?h=northside"]').count() == 1)
        check(f'{w}: join link carries the event, so the sign-up records it', pg.locator('a[href^="../join.html?e="]').count() == 1)
        check(f'{w}: template drawn', pg.locator('.evlook.template canvas').count() == 1)
        px = pg.evaluate("(() => { const c = document.querySelector('.evlook canvas'); const d = c.getContext('2d').getImageData(Math.round(c.width*0.03), Math.round(c.height*0.5), 1, 1).data; return [d[0], d[1], d[2]]; })()")
        check(f'{w}: host template is white by default', px == [255, 255, 255], str(px))
        grey = pg.evaluate("(() => { const c = document.querySelector('.evlook canvas'), d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data; let n = 0; for (let i = 0; i < d.length; i += 4) n += d[i] === 243 && d[i + 1] === 243 && d[i + 2] === 243; return n / (c.width * c.height); })()")
        check(f'{w}: no logo: its letters on light grey', grey > .005, grey)
        pg.screenshot(path=f'/tmp/k/eventpage_{w}.png', full_page=True)
        # Add to my calendar: an .ics file, no street address
        with pg.expect_download() as dl:
            pg.locator('.evbtns .btn.ghost').click()
        ics = open(dl.value.path(), newline='').read()
        check(f'{w}: calendar file', ics.startswith('BEGIN:VCALENDAR') and 'DTSTART:20261218T020000Z' in ics and 'SUMMARY:Northside showcase #12' in ics, ics[:300])
        check(f'{w}: calendar has the area, not an address', 'LOCATION:Foro Norte\\, Mexico City' in ics and 'event.html?id=' + EID in ics.replace('\r\n ', ''))
        # Sign in to RSVP remembers where they were going
        pg.locator('.evbtns .btn:not(.ghost)').click(); pg.wait_for_timeout(1200)
        ret = pg.evaluate("localStorage.getItem('fs_return')") or ''
        check(f'{w}: sign in remembers the event', ('#/event/' + EID) in ret and pg.url.endswith('/app/'), ret + ' ' + pg.url)
        check(f'{w}: no page errors', not errs, str(errs))
        ctx.close()

        # our own event: pink template
        ctx, pg, errs = open_page(w, pub(house=True, host={'name': 'Familiar Strangers', 'handle': 'familiar_strangers', 'logo_path': None, 'business': True}))
        px = pg.evaluate("(() => { const c = document.querySelector('.evlook canvas'); const d = c.getContext('2d').getImageData(Math.round(c.width*0.03), Math.round(c.height*0.5), 1, 1).data; return [d[0], d[1], d[2]]; })()")
        check(f'{w}: our events are pink', px == [249, 168, 212], str(px))
        pg.screenshot(path=f'/tmp/k/eventpage_house_{w}.png', full_page=True)
        ctx.close()
        ctx, pg, errs = open_page(w, pub(house=True, look={'bg': 'black'}))
        px = pg.evaluate("(() => { const c = document.querySelector('.evlook canvas'); const d = c.getContext('2d').getImageData(Math.round(c.width*0.03), Math.round(c.height*0.5), 1, 1).data; return [d[0], d[1], d[2]]; })()")
        check(f'{w}: ours can be black', px == [17, 17, 17], str(px)); ctx.close()
        # a host's own colour: text turns white on a dark colour
        ctx, pg, errs = open_page(w, pub(look={'bg': '#2563eb', 'hi': 'white', 'logo': False}))
        px = pg.evaluate("(() => { const c = document.querySelector('.evlook canvas'); const d = c.getContext('2d').getImageData(Math.round(c.width*0.03), Math.round(c.height*0.5), 1, 1).data; return [d[0], d[1], d[2]]; })()")
        check(f'{w}: host colour used', px == [37, 99, 235], str(px))
        pg.screenshot(path=f'/tmp/k/eventpage_colour_{w}.png'); ctx.close()

        # posters: the layout follows the shape unless the host chose one
        ctx, pg, errs = open_page(w, pub(poster_path='e/' + EID + '/poster.jpg'))
        check(f'{w}: 3:4 poster goes beside', pg.locator('.evpub').get_attribute('data-layout') == 'beside', pg.locator('.evpub').get_attribute('data-layout'))
        pg.screenshot(path=f'/tmp/k/eventpage_beside_{w}.png', full_page=True); ctx.close()
        ctx, pg, errs = open_page(w, pub(poster_path='e/' + EID + '/wide.jpg'))
        check(f'{w}: wide poster goes full width', pg.locator('.evpub').get_attribute('data-layout') == 'full'); ctx.close()
        ctx, pg, errs = open_page(w, pub(poster_path='e/' + EID + '/wide.jpg', look={'layout': 'band'}))
        check(f'{w}: chosen layout wins', pg.locator('.evpub').get_attribute('data-layout') == 'band'); ctx.close()

        # members-only, seen by a stranger: the short version
        ctx, pg, errs = open_page(w, pub(members_only=True, description=None))
        txt = pg.locator('main').inner_text()
        check(f'{w}: members-only says so', 'This event is for members. Sign in to see the details.' in txt)
        check(f'{w}: members-only has sign in, no calendar', pg.locator('.evbtns .btn').count() == 1)
        check(f'{w}: members-only, no errors', not errs, str(errs)); ctx.close()

        # cancelled and finished events
        ctx, pg, errs = open_page(w, pub(cancelled=True))
        txt = pg.locator('main').inner_text()
        check(f'{w}: cancelled says so, no RSVP', 'This event has been cancelled.' in txt and pg.locator('.evbtns').count() == 0); ctx.close()
        ctx, pg, errs = open_page(w, pub(over=True))
        check(f'{w}: finished says so', 'This event has finished.' in pg.locator('main').inner_text() and pg.locator('.evbtns').count() == 0); ctx.close()

        # a removed event, and a slow connection
        ctx, pg, errs = open_page(w, None)
        check(f'{w}: removed event says so', 'This event has been removed.' in pg.locator('main').inner_text()); ctx.close()
        ctx, pg, errs = open_page(w, pub(), rpc_fail=2); pg.wait_for_timeout(2500)
        check(f'{w}: retries through two failures', 'Northside showcase #12' in pg.locator('main').inner_text()); ctx.close()
        ctx, pg, errs = open_page(w, pub(), rpc_fail=3); pg.wait_for_timeout(4000)
        txt = pg.locator('main').inner_text()
        check(f'{w}: a dead connection is not a removed event', "We couldn't load this event" in txt and 'removed' not in txt, txt)
        pg.locator('button.btn').click(); pg.wait_for_timeout(1500)
        check(f'{w}: try again loads it', 'Northside showcase #12' in pg.locator('main').inner_text()); ctx.close()

        # ---- a hidden event (hidden events 03): the stub answers public_event with only { private, host, signed_in } ----
        HID = pub(visibility='hidden', description='Secret supper, upstairs.')
        EVENTISH = ('Northside showcase', 'Foro Norte', 'Mexico City', 'Secret supper', 'Three new acts', 'Bring someone', 'Add to my calendar', 'RSVP', 'Join Familiar Strangers')
        def private_page(pg, tag, button):
            txt = pg.locator('main').inner_text()
            check(f'{w}: {tag}: private heading and host', 'This is a private event' in txt and 'Run by Northside Records' in txt, txt[:300])
            check(f'{w}: {tag}: host links to the business page', pg.locator('main a[href="business.html?h=northside"]').count() == 1)
            check(f'{w}: {tag}: nothing of the event', not any(x in txt for x in EVENTISH) and pg.locator('main canvas, main img, .evlook, .evbtns, .joinline, a[href^="../join.html"]').count() == 0, txt)
            check(f'{w}: {tag}: ' + ('one Sign in button' if button else 'no button'), pg.locator('main button').count() == (1 if button else 0)
                  and (not button or pg.locator('main button', has_text='Sign in').count() == 1), pg.locator('main button').all_inner_texts())
            check(f'{w}: {tag}: tab title', pg.title() == 'This is a private event · Familiar Strangers', pg.title())
            check(f'{w}: {tag}: stays on the event page', ('/app/event.html?id=' + EID) in pg.url and '#' not in pg.url, pg.url)
        ctx, pg, errs = open_page(w, HID)
        private_page(pg, 'hidden, signed out', True)
        sent = [r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'public_event']
        check(f'{w}: hidden: one public_event read', len(sent) == 1, str(sent))
        pg.screenshot(path=f'/tmp/k/eventpage_private_{w}.png', full_page=True)
        pg.locator('main button').click(); pg.wait_for_timeout(1200)
        ret = pg.evaluate("localStorage.getItem('fs_return')") or ''
        check(f'{w}: hidden: sign in remembers the event', ('"#/event/' + EID + '"') in ret and pg.url.endswith('/app/'), ret + ' ' + pg.url)
        check(f'{w}: hidden: no page errors', not errs, str(errs)); ctx.close()
        # signed in and not a reader: a member, and someone with no profile yet. Same page, no button, no redirect.
        for who, profs in (('member', [{'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': []}]), ('no profile', [])):
            ctx, pg, errs = open_page(w, dict(HID, signed_in=True, member=(who == 'member')), session={'user': {'id': 'u1'}},
                                      extra={'tables': {'profiles': profs, 'profile_private': []}})
            pg.wait_for_timeout(800)
            private_page(pg, f'hidden, signed in {who}', False)
            check(f'{w}: hidden, signed in {who}: no page errors', not errs, str(errs)); ctx.close()
        # a dead connection is never the private page; Try again loads afresh
        ctx, pg, errs = open_page(w, HID, rpc_fail=3); pg.wait_for_timeout(4000)
        txt = pg.locator('main').inner_text()
        check(f'{w}: hidden: a dead connection is not private', "We couldn't load this event" in txt and 'private' not in txt, txt)
        pg.locator('button.btn').click(); pg.wait_for_timeout(1500)
        check(f'{w}: hidden: try again loads the private page', 'This is a private event' in pg.locator('main').inner_text()); ctx.close()
        # a guest link: the guest's own invite carries the event
        TOK = '00000000-0000-4000-8000-0000000000a7'
        view = {'event_id': EID, 'first_name': 'Sam', 'from_name': 'Bob', 'message': None, 'can_rsvp': True, 'rsvp': None, 'address': None}
        gx = {'tables': {}, 'rpc': {'public_event': HID, 'guest_invite_view': view, 'invite_clicked': None,
              'guest_rsvp': dict(view, rsvp='going', address='1 Queen Street', ok=True)}}
        gurl = BASE + 'event.html?id=' + EID + '&g=' + TOK
        ctx, pg, errs = open_page(w, HID, url=gurl, extra=gx)
        txt = pg.locator('main').inner_text()
        check(f'{w}: hidden guest: the event, with the greeting', 'Northside showcase #12' in txt and 'Hi Sam, Bob invited you.' in txt and 'Secret supper' in txt
              and 'private' not in txt, txt[:300])
        check(f'{w}: hidden guest: three answers, area only', pg.locator('.guestrsvp button').count() == 3 and 'Foro Norte, Mexico City' in txt and '1 Queen Street' not in txt)
        check(f'{w}: hidden guest: tab title is the event', pg.title() == 'Northside showcase #12 · Familiar Strangers', pg.title())
        pg.locator('.guestrsvp button[data-rsvp="going"]').click(); pg.wait_for_timeout(700)
        txt = pg.locator('main').inner_text()
        check(f'{w}: hidden guest: the answer saves and redraws', '1 Queen Street' in txt and 'Northside showcase #12' in txt
              and pg.locator('.guestrsvp button[data-rsvp="going"][aria-pressed="true"]').count() == 1, txt[:400])
        pg.screenshot(path=f'/tmp/k/eventpage_private_guest_{w}.png', full_page=True)
        check(f'{w}: hidden guest: no page errors', not errs, str(errs)); ctx.close()
        # a token for another event: the private page
        ctx, pg, errs = open_page(w, HID, url=gurl, extra=dict(gx, rpc=dict(gx['rpc'], guest_invite_view=dict(view, event_id='00000000-0000-4000-8000-0000000000e9'))))
        private_page(pg, 'hidden, wrong guest link', True); ctx.close()
        # the guest read fails after public_event said private: couldn't load, never private; Try again loads afresh
        ctx, pg, errs = open_page(w, HID, url=gurl, extra=gx, init="window.__rpcFailIf = n => n === 'guest_invite_view'"); pg.wait_for_timeout(3000)
        txt = pg.locator('main').inner_text()
        check(f'{w}: hidden guest: a failed guest read is not private', "We couldn't load this event" in txt and 'private' not in txt, txt)
        pg.evaluate('window.__rpcFailIf = null'); pg.locator('button.btn').click(); pg.wait_for_timeout(1500)
        check(f'{w}: hidden guest: try again shows the event', 'Hi Sam, Bob invited you.' in pg.locator('main').inner_text()); ctx.close()

        # other languages
        ctx, pg, errs = open_page(w, pub())
        pg.select_option('select.lang', 'ja'); pg.wait_for_timeout(800)
        check(f'{w}: Japanese', 'カレンダーに追加' in pg.locator('main').inner_text())
        pg.select_option('select.lang', 'es-419'); pg.wait_for_timeout(800)
        check(f'{w}: Spanish', 'Agregar a mi calendario' in pg.locator('main').inner_text()); ctx.close()

    # a reader of a hidden event, signed in as a member: the full answer, straight into the app (hidden events 03)
    ctx, pg, errs = open_page(390, pub(visibility='hidden', signed_in=True, member=True), session={'user': {'id': 'u1'}},
                              extra={'reader': True, 'tables': {'profiles': [{'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': []}], 'profile_private': []}})
    check('hidden, a reader: straight to the app event', pg.url.endswith('/app/#/event/' + EID), pg.url); ctx.close()
    # in the app, a member who isn't a reader: no events row, public_event tells private from removed from failed
    me1 = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
    for w in (390, 1280):
        for case in ('private', 'removed', 'failed'):
            mock = {'session': {'user': {'id': 'u1'}}, 'tables': {'profiles': [me1], 'profile_private': [], 'events': []},
                    'rpc': {'am_i_admin': False, 'am_i_approved': True, 'public_event': pub(visibility='hidden', signed_in=True, member=True) if case != 'removed' else None}}
            ctx = ctx_for(w, mock, init="window.__rpcFailIf = n => n === 'public_event'" if case == 'failed' else '')
            pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e)))
            pg.goto(BASE + '#/event/' + EID); pg.wait_for_timeout(1500 if case != 'failed' else 3500)
            txt = pg.locator('main').inner_text()
            if case == 'private':
                check(f'app {w}: not a reader: the private page', 'This is a private event' in txt and 'Hosted by Northside Records' in txt
                      and pg.locator('main a[href="#/b/northside"]').count() == 1 and pg.locator('.evpriv button').count() == 0
                      and not any(x in txt for x in ('Northside showcase', 'Foro Norte', "isn't here anymore")), txt[:300])
                pg.screenshot(path=f'/tmp/k/app_event_private_{w}.png', full_page=True)
            elif case == 'removed':
                check(f'app {w}: no row and no event: gone, as before', "This event isn't here anymore" in txt and 'private' not in txt, txt[:300])
            else:
                check(f'app {w}: public_event failing: load failed, not private', "Couldn't load this event" in txt and 'private' not in txt and "isn't here anymore" not in txt, txt[:300])
                pg.evaluate('window.__rpcFailIf = null'); pg.locator('main button', has_text='Try again').click(); pg.wait_for_timeout(1500)
                check(f'app {w}: try again shows the private page', 'This is a private event' in pg.locator('main').inner_text())
            check(f'app {w} {case}: no page errors', not errs, str(errs)); ctx.close()

    # a member: straight into the app
    ctx, pg, errs = open_page(390, pub(signed_in=True, member=True), session={'user': {'id': 'u1'}}, extra={'tables': {'profiles': [{'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': []}], 'profile_private': []}})
    check('members go straight to the app event', pg.url.endswith('/app/#/event/' + EID), pg.url); ctx.close()
    # a database from before 'member' (no member field): nobody is sent on, so there's no bounce whichever goes live
    # first. Counted: the page loads once and stays (a bounce would load event.html again and again).
    for who, profs in (('member', [{'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': []}]), ('no profile', [])):
        for url in (None, BASE + '#/event/' + EID):
            ctx, pg, errs = open_page(390, pub(signed_in=True), url=url, session={'user': {'id': 'u1'}},
                                      extra={'tables': {'profiles': profs, 'profile_private': []}, 'rpc': {'public_event': pub(signed_in=True), 'am_i_approved': True}})
            loads = []
            pg.on('framenavigated', lambda f: loads.append(f.url) if f == pg.main_frame else None)
            pg.wait_for_timeout(3000)
            where = 'event.html' if url is None else 'old #/event link'
            if who == 'member' and url:   # a member on the old in-app link: the app's own event page, as before
                check(f'older database, {who}, {where}: stays in the app', pg.url.endswith('/app/#/event/' + EID) and not loads, (pg.url, loads))
            else:
                check(f'older database, {who}, {where}: the public page, no bounce', pg.url.endswith('/app/event.html?id=' + EID) and not loads
                      and 'Northside showcase #12' in pg.locator('main').inner_text(), (pg.url, loads))
            ctx.close()
    # signed in with no profile yet (between the welcome email and saving a profile): the public page stays, and a
    # members-only event shows them the short version, like a stranger
    for w in (390, 1280):
        ctx, pg, errs = open_page(w, pub(signed_in=True, member=False, members_only=True, description=None), session={'user': {'id': 'u9'}}, extra={'tables': {'profiles': []}})
        pg.wait_for_timeout(800)
        txt = pg.locator('main').inner_text() if pg.locator('main').count() else ''
        check(f'{w}: no profile: the event page stays', pg.url.endswith('/app/event.html?id=' + EID) and 'Northside showcase #12' in txt, pg.url)
        check(f'{w}: no profile: members-only shows the short version', pg.locator('.evbtns .btn.ghost').count() == 0 and 'Foro Norte, Mexico City' in txt, txt[:200])
        check(f'{w}: no profile: no page errors', not errs, str(errs)); ctx.close()
    # the old in-app link, opened signed in with no profile: the public page, not the profile form
    ctx, pg, errs = open_page(390, pub(signed_in=True, member=False), url=BASE + '#/event/' + EID, session={'user': {'id': 'u9'}},
                              extra={'tables': {'profiles': [], 'profile_private': []}, 'rpc': {'public_event': pub(signed_in=True, member=False), 'am_i_approved': True}})
    pg.wait_for_timeout(800)
    check('no profile: old #/event link opens the public page', pg.url.endswith('/app/event.html?id=' + EID) and 'Northside showcase #12' in pg.locator('main').inner_text(), pg.url); ctx.close()
    # an old in-app link opened while signed out goes to the public page
    ctx, pg, errs = open_page(390, pub(), url=BASE + '#/event/' + EID)
    check('old #/event link opens the public page', pg.url.endswith('/app/event.html?id=' + EID) and 'Northside showcase #12' in pg.locator('main').inner_text(), pg.url); ctx.close()
    # the business page's next event links to the public page
    biz = {'id': 'b1', 'name': 'Northside Records', 'handle': 'northside', 'followers': 3, 'links': [], 'next_event': {'id': EID, 'title': 'Northside showcase #12', 'starts_at': '2026-12-18T02:00:00Z', 'timezone': 'America/Mexico_City'}}
    ctx, pg, errs = open_page(390, pub(), url=BASE + 'business.html?h=northside', extra={'rpc': {'public_business': biz}})
    check('business page links to the public event page', pg.locator('a[href="event.html?id=' + EID + '"]').count() == 1); ctx.close()

    # the Look section in the event form
    me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
    for house in (False, True):
        bz = {'id': '00000000-0000-4000-8000-0000000000b1', 'name': 'Familiar Strangers' if house else 'Northside Records', 'handle': 'fs' if house else 'northside', 'parent_id': None, 'links': [], 'is_house': house, 'logo_path': None}
        ev = {'id': EID, 'host_id': 'u1', 'business_id': bz['id'], 'title': 'Northside showcase #12', 'starts_at': '2026-12-18T02:00:00Z', 'timezone': 'America/Mexico_City',
              'venue': 'Foro Norte', 'city': 'Mexico City', 'links': [], 'translations': {}, 'partners': [], 'visibility': 'public', 'cancelled': False, 'look': {}, 'poster_line': None}
        mock = {'session': {'user': {'id': 'u1'}}, 'tables': {'profiles': [me], 'profile_private': [], 'businesses': [bz], 'business_members': [], 'events': [ev], 'rsvps': [], 'event_organizers': [],
                'event_series': [], 'series_regulars': [], 'my_log_events': [], 'met_at': [], 'connections': []}, 'rpc': {'am_i_admin': False, 'can_i_manage_event': True, 'events_together': []}}
        ctx = ctx_for(390, mock); pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
        pg.goto(BASE + '#/event/' + EID); pg.wait_for_timeout(1500)
        tag = 'ours' if house else 'host'
        check(f'form {tag}: event page shows the Look', pg.locator('main .card .evlook').count() == 1)
        pg.goto(BASE + '#/event/' + EID + '/edit'); pg.wait_for_timeout(1500)
        box = pg.locator('.lookbox')
        check(f'form {tag}: Look section', box.count() == 1 and 'look' in box.inner_text().lower())
        check(f'form {tag}: no poster hides the layout', not pg.locator('.lookbox select').first.is_visible())
        check(f'form {tag}: preview drawn', pg.locator('.lookprev canvas').count() == 1)
        if house:
            check('form ours: pink or black only', 'our poster' in box.inner_text().lower() and 'background' not in box.inner_text().lower())
        else:
            check('form host: background, highlight, logo', all(x in box.inner_text().lower() for x in ('background', 'highlight', 'show your logo')))
            check('form host: colour hidden until chosen', not pg.locator('.lookbox input[type=color]').is_visible())
            pg.locator('.lookbox .row select').first.select_option('colour'); pg.wait_for_timeout(300)
            check('form host: colour shows when chosen', pg.locator('.lookbox input[type=color]').is_visible())
        pg.locator('.lookbox input[maxlength="120"]').fill('Bring a friend.'); pg.wait_for_timeout(400)
        pg.locator('.lookbox').screenshot(path=f'/tmp/k/lookform_{tag}_box.png')
        # a 3:4 poster: the layout appears and follows the shape
        pg.locator('.imgfield input[type=file]').first.set_input_files('/tmp/k/poster.jpg'); pg.wait_for_timeout(1500)
        lay = pg.locator('.lookbox select').first
        check(f'form {tag}: poster shows the layout, from its shape', lay.is_visible() and lay.input_value() == 'beside', lay.input_value())
        check(f'form {tag}: poster hides the template choices', not pg.locator('.lookprev').is_visible())
        pg.locator('form button.btn').last.click(); pg.wait_for_timeout(1500)
        writes = pg.evaluate("window.__writes") or []
        upd = [x['r'] for x in writes if x['table'] == 'events' and x['op'] == 'update' and 'look' in x['r']]
        want = {'bg': 'pink'} if house else {'bg': 'colour', 'hi': 'black', 'logo': True}
        got = upd[0]['look'] if upd else None
        ok = bool(upd) and upd[0]['poster_line'] == 'Bring a friend.' and 'layout' not in got and (got == want if house else (got['bg'].startswith('#') and got['hi'] == 'black' and got['logo'] is True))
        check(f'form {tag}: saves the Look and poster line', ok, json.dumps(upd))
        check(f'form {tag}: no page errors', not errs, str(errs))
        pg.screenshot(path=f'/tmp/k/lookform_{tag}.png', full_page=True)
        ctx.close()
    # the series form has the same Look section, and saves it on the series (every night copies it). Series are run by
    # their business's admins (tickets 14 and 15), so the host here is one.
    bz = {'id': '00000000-0000-4000-8000-0000000000b1', 'name': 'Northside Records', 'handle': 'northside', 'parent_id': None, 'links': [], 'is_house': False, 'logo_path': None}
    sr = {'id': 's1', 'host_id': 'u1', 'business_id': bz['id'], 'title': 'Thursday sessions', 'description': None, 'starts_on': '2026-12-17', 'start_time': '19:00:00', 'duration_minutes': 180,
          'every_weeks': 1, 'ends_on': None, 'venue': 'Foro Norte', 'address': None, 'city': 'Mexico City', 'links': [], 'visibility': 'public', 'timezone': 'America/Mexico_City',
          'partners': [], 'poster_path': None, 'look': {'bg': 'black', 'hi': 'white', 'logo': False}, 'poster_line': 'Every Thursday.'}
    mock = {'session': {'user': {'id': 'u1'}}, 'tables': {'profiles': [me], 'profile_private': [], 'businesses': [bz], 'business_members': [{'business_id': bz['id'], 'profile_id': 'u1', 'role': 'admin'}], 'event_series': [sr]}, 'rpc': {'am_i_admin': False, 'series_regular_count': 4}}
    ctx = ctx_for(390, mock); pg = ctx.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '#/series/s1'); pg.wait_for_timeout(1500)
    check('series form: Look section with the saved choices', pg.locator('.lookbox').count() == 1 and pg.locator('.lookbox .row select').first.input_value() == 'black'
          and pg.locator('.lookbox input[maxlength="120"]').input_value() == 'Every Thursday.')
    pg.locator('.lookbox input[type=checkbox]').check()
    pg.locator('.lookbox').locator('xpath=ancestor::form').locator('button.btn:not([type])').click(); pg.wait_for_timeout(1500)
    upd = [x['r'] for x in (pg.evaluate('window.__writes') or []) if x['table'] == 'event_series' and x['op'] == 'update' and 'look' in x['r']]
    check('series form: saves the Look', bool(upd) and upd[0].get('look') == {'bg': 'black', 'hi': 'white', 'logo': True} and upd[0].get('poster_line') == 'Every Thursday.', json.dumps(upd))
    check('series form: no page errors', not errs, str(errs)); ctx.close()
    b.close()
print('PASS' if not fails else 'FAIL', fails)
