# The pages a link opens (new-look 70): the event page, a private event, a guest's invite, a business, stopped invites,
# choosing what you hear, claiming a wire and a shared card, each opened signed out. For every one: the shared header,
# its agreed words, nothing wider than the screen, square buttons that fit, and none of what waits for a later ticket.
# What the pages do (retries, dead links, what each press sends) is in their own checks: eventpage, guestlink,
# emailpage, wiresender, cardlink, step2 and doors.
# Usage: python3 tools/pubpages_check.py 390 [folder for pictures]   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, re, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = sys.argv[2] if len(sys.argv) > 2 else None
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:500]))
    if not ok: errs.append(f'{W}: ' + name)

ID, TOK, HEX = '00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-0000000000a7', 'a' * 64
COUSINS = {'name': 'Loud Cousins', 'handle': 'loudcousins', 'logo_path': None, 'business': True}
BRATS = {'name': 'Box Brats', 'handle': 'boxbrats', 'logo_path': None, 'business': True}
def event(**kw):
    return dict({'id': ID, 'title': 'Loud Cousins Boxing Day', 'translations': {}, 'starts_at': '2030-12-26T07:00:00Z', 'ends_at': '2030-12-26T12:00:00Z',
                 'timezone': 'Pacific/Auckland', 'venue': 'Whammy Bar', 'city': 'Auckland', 'address': None, 'description': 'Loud bands, cheap drinks, and everyone who stayed in town.',
                 'members_only': False, 'cancelled': False, 'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None, 'look': {'bg': 'black'}, 'poster_line': None,
                 'host': COUSINS, 'house': False, 'signed_in': False, 'member': False, 'my_rsvp': None}, **kw)
MIXER = event(title='Autumn mixer', starts_at='2030-03-18T05:00:00Z', ends_at='2030-03-18T09:00:00Z', venue='The Wine Cellar', description=None, host=BRATS)
VIEW = {'event_id': ID, 'first_name': 'Jo', 'from_name': 'Box Brats', 'message': 'Would love you there. Bring someone new.', 'can_rsvp': True, 'rsvp': None, 'address': None}
BIZ = {'id': 'b1', 'name': 'Loud Cousins', 'handle': 'loudcousins', 'city': 'Auckland', 'logo_path': None, 'description': 'Small nights, loud bands. We put on shows around Auckland.',
       'links': [{'label': 'Website', 'url': 'https://loudcousins.example'}, {'label': 'Instagram', 'url': 'https://instagram.com/loudcousins'}], 'parent': None, 'followers': 212,
       'next_event': {'id': ID, 'title': 'Loud Cousins Boxing Day', 'translations': {}, 'starts_at': '2030-12-26T07:00:00Z', 'timezone': 'Pacific/Auckland', 'venue': 'Whammy Bar', 'city': 'Auckland'}}
CARD = {'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Booker', 'city': 'Auckland', 'email': 'tim@example.com', 'channels': {}, 'avatar_path': f'a/{TOK}/me.jpg',
        'face': {'name': 'Box Brats', 'logo_path': None}}
CLAIM = {'id': TOK, 'name': 'Low Tide Tapes', 'domain': 'lowtide.example', 'address': 'press@lowtide.example', 'claimed': False,
         'promos': [{'id': ID, 'title': 'Slow Lantern: new single out Friday', 'published_at': '2026-12-28T03:00:00Z'}]}
STOP = {'email_stop': {'ok': True, 'sender': 'Box Brats', 'kind': 'invites'}, 'email_choice_set': {'ok': True, 'status': 'sent'}}
CHOICES = {'email_choices': {'ok': True, 'sender_kind': 'business', 'follows': True, 'sender': 'Box Brats', 'email': 'j•••@example.com', 'invites': False, 'news': True, 'all': True},
           'email_choice_set': {'ok': True, 'status': 'sent'}}
JOIN = 'Not a member yet? Join Familiar Strangers '
# name: (address, the database's answers, the words on the page in order)
SCREENS = {
    'Pubevent': (f'event.html?id={ID}', {'public_event': event()},
                 ['You’re invited to', 'Loud Cousins Boxing Day', 'Thu 26 Dec, 8pm to 1am', 'Whammy Bar, Auckland', 'The address shows once you RSVP.', 'Run by Loud Cousins',
                  'Loud bands, cheap drinks', 'Sign in to RSVP', 'Add to my calendar', JOIN + 'to come along to nights like this.']),
    'Pubprivate': (f'event.html?id={ID}', {'public_event': {'private': True, 'host': BRATS, 'signed_in': False}},
                   ['This is a private event', 'Run by Box Brats. If you were invited, sign in to see it.', 'Sign in',
                    'Someone passed you the link? It was meant for them, so ask Box Brats to invite you.']),
    'Pubguest': (f'event.html?id={ID}&g={TOK}', {'public_event': MIXER, 'guest_invite_view': VIEW, 'invite_clicked': None},
                 ['Hi Jo, Box Brats invited you.', 'Would love you there. Bring someone new.', 'Autumn mixer', 'Mon 18 Mar, 6 to 10pm', 'The Wine Cellar, Auckland', 'Are you coming?',
                  'Going', 'Maybe', 'Can’t make it', 'You don’t need an account to answer.', 'Add to my calendar', JOIN + 'to come along to more of these.']),
    'Pubbiz': ('business.html?h=loudcousins', {'public_business': BIZ},
               ['Loud Cousins', '@loudcousins · Auckland · 212 followers', 'Small nights, loud bands.', 'Website · Instagram', 'Next event', 'Dec', '26', 'Loud Cousins Boxing Day',
                'Thu · 8pm · Whammy Bar', 'Sign in to follow', JOIN + 'to hear from them.', 'Hold this up so someone nearby can scan it and follow Loud Cousins too.']),
    'Pubstop': (f'email.html?stop={TOK}', STOP,
                ['You won’t get invites from Box Brats', 'You’ll still hear from everyone else, and sign-in emails always come through.', 'Get their invites again', 'Choose what you hear']),
    'Pubchoose': (f'email.html?t={TOK}', CHOICES,
                  ['Choose what you hear', 'For j•••@example.com', 'From Box Brats', 'Event invites', 'Announcements', 'Everything', 'All emails from Familiar Strangers',
                   'Off stops invites, announcements and reminders. Sign-in emails still come.', 'Turning something back on sends you an email first, to check it’s you.',
                   'Only want a break? Sign in and take a holiday from them instead.']),
    'Pubclaim': (f'claim.html?s={TOK}&k={HEX}', {'wire_claim_preview': CLAIM},
                 ['Is this you?', 'Low Tide Tapes · press@lowtide.example', 'We put your news on the Familiar Strangers wire. It’s marked unclaimed until you say it’s yours.', 'Your wire',
                  'Slow Lantern: new single out Friday', '28 Dec', 'Claim it and you’ll see who’s into it, choose who gets your next one, and send them yourself.', 'Sign in to claim',
                  'Create your profile', 'This isn’t us', 'The link in our email works for 30 days. Questions? support@familiarstrangers.org']),
    'Shared': (f'card.html?h=timbern&k={TOK}', {'open_card': CARD, 'public_card': CARD},
               ['Tim Bern', '@timbern', 'Booker', 'Auckland', 'Works with', 'Box Brats', 'tim@example.com', 'Sign in to connect', 'Join Familiar Strangers', 'Save to my phone', 'Sign in or join, and you’ll come back to Tim’s card.']),
}
# Waiting for a later ticket, so on none of these pages yet
HELD = ('RSVPs have closed', 'tell them why', 'Latest wire', 'Stop invites from', 'Connect with', 'into it ·', 'people are into it')

flat = lambda s: re.sub(r'\s+', ' ', s)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_page(path, rpc, lang='en', width=W):
        ctx = b.new_context(viewport={'width': width, 'height': 844 if width < 760 else 760}, locale=lang, timezone_id='Pacific/Auckland', device_scale_factor=1)
        ctx.add_init_script('window.__MOCK=' + json.dumps({'session': None, 'tables': {}, 'rpc': rpc}) + f";localStorage.setItem('fs_locale','{lang}')")
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/storage/v1/object/public/media/**', lambda r: r.fulfill(status=200, content_type='image/svg+xml',
            body='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 9 9"><path fill="#ddd" d="M0 0h9v9H0z"/><path fill="#777" d="M3 3.500a1.500 1.500 0 0 1 3 0a1.500 1.500 0 0 1-3 0M1.500 9a3 3 0 0 1 6 0z"/></svg>'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {path}: pageerror: {e}'))
        pg.goto(BASE + '/app/' + path); pg.wait_for_selector('main section', timeout=15000); pg.wait_for_timeout(1200)
        return ctx, pg
    text = lambda pg: flat(pg.locator('main').inner_text())
    fits = lambda pg: pg.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
    def in_order(txt, words):
        at, low = 0, txt.lower()   # labels are drawn in capitals
        for x in words:
            i = low.find(x.lower(), at)
            if i < 0: return x
            at = i + len(x)
        return None
    def shot(pg, name):
        if SHOTS: pg.screenshot(path=f'{SHOTS}/{name}_{"phone" if W < 760 else "desktop"}.png', full_page=True)
    def not_held(pg, tag):
        found = [x for x in HELD if x.lower() in text(pg).lower()]
        check(f'{tag}: nothing that waits for a later ticket', not found, found)

    for name, (path, rpc, words) in SCREENS.items():
        ctx, pg = open_page(path, rpc)
        head = pg.locator('header.pubtop')
        check(f'{name}: the shared header, logo and languages', head.count() == 1 and head.locator('a.dymo[href="../"]').inner_text().lower() == 'familiar strangers'
              and head.locator('select.lang option').all_inner_texts()[:3] == ['English', '日本語', 'Español'], pg.locator('header').all_inner_texts())
        txt = text(pg); lost = in_order(txt, words)
        check(f'{name}: the agreed words, in order', lost is None, f'missing or out of order: {lost!r} in {txt}')
        not_held(pg, name)
        check(f'{name}: fits the screen', fits(pg))
        cut = pg.evaluate("[...document.querySelectorAll('main .btn, main .segbtn')].filter(e => e.scrollWidth > e.clientWidth + 1).map(e => e.textContent)")
        check(f'{name}: no button cuts its words', not cut, cut)
        box = pg.locator('main > section').bounding_box()
        check(f'{name}: the box is centred', abs(box['x'] - (pg.evaluate('document.documentElement.clientWidth') - box['x'] - box['width'])) <= 1, box)
        dy = pg.evaluate("[...document.querySelectorAll('header.pubtop > *')].map(e => e.getBoundingClientRect()).map(r => r.top + r.height / 2)")
        check(f'{name}: the header is one line', max(dy) - min(dy) < 2, dy)
        if name == 'Shared': check('Shared: the photo is round', pg.locator('.cardhead .avatar img').evaluate('i => i.naturalWidth > 0 && getComputedStyle(i.parentNode).borderRadius') == '50%')
        if name == 'Shared':   # each on a line of its own, with nothing else on it
            rows = [(c, x.strip()) for c, x in pg.evaluate("[...document.querySelectorAll('.cardhead p:not(.name)')].map(e => [e.className, e.innerText])")]
            check('Shared: under the name, the handle, what they do, then the city', rows == [('handle', '@timbern'), ('cardrole', 'Booker'), ('cardcity', 'Auckland')], rows)
        shot(pg, name)
        ctx.close()
        for lang in ('ja', 'es-419'):   # longer words, and no raw keys
            ctx, pg = open_page(path, rpc, lang)
            txt = text(pg)
            check(f'{name}, {lang}: fits, and every word is there', fits(pg) and not re.search(r'\b(evpage|guest|bizpage|public|emailpage|claimpage)\.[a-z]', txt) and '{' not in txt
                  and lang == pg.locator('select.lang').input_value(), txt)
            ctx.close()

    # a guest's answers: what the box says, and the address only with going or maybe
    path, rpc, _ = SCREENS['Pubguest']
    for v, says, there in (('going', 'You’re going. Box Brats can see your answer.', True), ('maybe', 'Saved as maybe. Box Brats can see your answer.', True),
                           ('not_going', 'Saved. Box Brats can see you can’t make it.', False)):
        ctx, pg = open_page(path, dict(rpc, guest_rsvp=dict(VIEW, ok=True, rsvp=v, address='12 Example Street' if there else None)))
        seg = pg.locator('.guestrsvp .segbtn'); wide = [x['width'] for x in seg.evaluate_all('l => l.map(e => ({width: e.getBoundingClientRect().width}))')]
        check(f'guest, {v}: three answers across the width', len(wide) == 3 and sum(wide) >= pg.locator('.guestrsvp').bounding_box()['width'] - 1 and '12 Example Street' not in text(pg), wide)
        pg.locator(f'button[data-rsvp="{v}"]').click(); pg.wait_for_timeout(500)
        box = flat(pg.locator('.guestsaved').inner_text())
        check(f'guest, {v}: the saved line', says in box and ('The Wine Cellar, 12 Example Street, Auckland' in box) == there, box)
        check(f'guest, {v}: the pressed answer shows', pg.locator('.segbtn[aria-pressed="true"]').get_attribute('data-rsvp') == v and fits(pg))
        shot(pg, f'Pubguest_{v}'); not_held(pg, f'guest, {v}'); ctx.close()

    # stopped invites: turning them back on sends an email first, and "never mind" sends nothing
    path, rpc, words = SCREENS['Pubstop']
    asked = lambda pg: [r for r in pg.evaluate('window.__rpcs') if r['fn'] == 'email_choice_set']
    ctx, pg = open_page(path, rpc)
    pg.get_by_role('button', name='Get their invites again').click(); pg.wait_for_timeout(500)
    check('stopped, back on: check your email', in_order(text(pg), ['Check your email', 'We’ve sent you a link to make sure it’s you. Press it and Box Brats’ invites are back on.', 'Never mind, leave them off']) is None, text(pg))
    shot(pg, 'Pubstop_back')
    pg.get_by_role('button', name='Never mind, leave them off').click(); pg.wait_for_timeout(300)
    check('stopped, never mind: back where it was, and nothing more was sent', in_order(text(pg), words) is None and len(asked(pg)) == 1, (text(pg), asked(pg)))
    ctx.close()
    # an email already sent, or too many of them, keeps its own words
    for status, says in (('already_sent', 'already sent you that email'), ('too_many', 'Try again tomorrow')):
        ctx, pg = open_page(path, dict(rpc, email_choice_set={'ok': True, 'status': status}))
        pg.get_by_role('button', name='Get their invites again').click(); pg.wait_for_timeout(500)
        check(f'stopped, {status}: says so', says in text(pg) and 'Check your email' not in text(pg), text(pg)); ctx.close()
    ctx, pg = open_page(path, dict(rpc, email_stop=dict(STOP['email_stop'], sender='Jo Bell')))
    pg.get_by_role('button', name='Get their invites again').click(); pg.wait_for_timeout(500)
    check('stopped: a name without an s', 'Jo Bell’s invites are back on' in text(pg), text(pg)); ctx.close()

    # times: one half of the day said once, and an end days later named in full
    for ends, says in (('2030-12-26T09:30:00Z', 'Thu 26 Dec, 8 to 10:30pm'), ('2030-12-28T07:00:00Z', 'Thu 26 Dec, 8pm to Sat 28 Dec, 8pm'), (None, 'Thu 26 Dec, 8pm')):
        ctx, pg = open_page(f'event.html?id={ID}', {'public_event': event(ends_at=ends)})
        check(f'when: {says}', flat(pg.locator('.evwhen').inner_text()).strip() == says, pg.locator('.evwhen').inner_text()); ctx.close()
    # the claim page's plural, and an already claimed sender
    path, rpc, _ = SCREENS['Pubclaim']
    ctx, pg = open_page(path, {'wire_claim_preview': dict(CLAIM, promos=CLAIM['promos'] * 2)})
    check('claim: two wires', in_order(text(pg), ['Your wires', 'Claim them and you’ll see who’s into them']) is None, text(pg)); ctx.close()
    ctx, pg = open_page(path, {'wire_claim_preview': dict(CLAIM, claimed=True)})
    check('claim: already claimed offers no sign-in', 'already belongs to a business' in text(pg) and 'Sign in to claim' not in text(pg) and 'marked unclaimed' not in text(pg), text(pg)); ctx.close()
    b.close()
print('errors:', errs)
