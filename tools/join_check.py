# The waiting-list form (/join.html): the short version (7 Dec 2026), with two tick boxes (ticket 52, 13 Dec).
# What it asks, what it sends, the thank-you.
# The POST to Supabase is caught, never sent. Usage: python3 tools/join_check.py [width]  (needs the local server on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE as ROOT
from playwright.sync_api import sync_playwright
import json, os, sys
BASE = ROOT + '/'
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail if not ok else '')
    if not ok: fails.append(name)

# The fake database answers at the production address, since a page's policy (review-fixes 37) lets it reach only the
# real database hosts; every request to that address is answered or refused here, so none leaves the machine.
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def pick(pg, typed='auck', line='Auckland, New Zealand'):
        """Type in the city box, then click the line in the list"""
        pg.locator('[name=city_choice]').fill(typed); pg.locator('#city-list li', has_text=line).click()
    def run(query, email, status=201, body='', linkedin='instagram.com/sam', box1=True, box2=False):
        ctx = b.new_context(viewport={'width': W, 'height': 900}); pg = ctx.new_page(); sent = []; errs = []
        pg.on('pageerror', lambda e: errs.append(str(e)))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/**', lambda r: r.abort())
        ctx.route('**/config.js', lambda r: r.fulfill(status=200, content_type='application/javascript',
            body='window.FS_CONFIG={SUPABASE_URL:"https://wbxeqxogzdcguwahoqnp.supabase.co",SUPABASE_ANON_KEY:"sb_publishable_test"};'))
        def post(r):
            sent.append(json.loads(r.request.post_data)); r.fulfill(status=status, content_type='application/json', body=body)
        ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/rest/v1/signups', post)
        pg.goto(BASE + 'join.html' + query); pg.wait_for_timeout(400)
        f = pg.locator('#join-form')
        f.locator('[name=first_name]').fill('Sam'); f.locator('[name=last_name]').fill('Rivera')
        f.locator('[name=email]').fill(email); pick(pg)
        if linkedin: f.locator('[name=linkedin]').fill(linkedin)
        if box1: f.locator('[name=consent]').check()
        if box2: f.locator('[name=hear_from]').check()
        f.locator('#submit').click(); pg.wait_for_timeout(500)
        return ctx, pg, sent, errs

    # 1. What the form asks
    ctx, pg, sent, errs = run('', 'Sam@Example.com')
    for name in ('company', 'heard_about', 'roles'):
        check(f'no {name} field', pg.locator(f'#join-form [name={name}]').count() == 0)
    check('LinkedIn is optional and says any link will do', pg.locator('label:has([name=linkedin])').inner_text().startswith('Your LinkedIn')
          and 'Or a website or social link, so we know who you are.' in pg.locator('label:has([name=linkedin])').inner_text()
          and pg.locator('[name=linkedin][required]').count() == 0)
    check('button says Join the list, heading and intro as drawn', pg.locator('#submit').text_content() == 'Join the list'
          and pg.locator('#panel h1').text_content() == 'Don’t be a stranger.'
          and pg.locator('#panel .intro').text_content() == 'Invites to events near you, and occasional updates. It takes a minute.')
    check('track.js still loaded', pg.locator('script[src="track.js"]').count() == 1)
    # 2. A plain sign-up: sends nothing for the removed fields, any link accepted
    s = sent[0] if sent else {}
    check('sent once', len(sent) == 1, sent)
    check('no roles or company sent', 'roles' not in s and 'company' not in s, s)
    check('no invite: invited_by and heard_about empty', s.get('invited_by') is None and s.get('heard_about') is None, s)
    check('a link with no scheme is saved with https://', s.get('linkedin') == 'https://instagram.com/sam', s)
    check('the city picked is sent by its bare stored name', s.get('city') == 'Auckland', s)
    check('email lower-cased', s.get('email') == 'sam@example.com', s)
    # Rule 1: a sign-up from an older copy of the page still on someone's phone saves. The page sends exactly the fields
    # it sent before the new look (new-look 03a), less hosting, sharing and topics (new-look 82: the server takes a sign-up
    # without them): nothing new for the server to require, nothing else dropped. A field added
    # on purpose is added here, and the server must take a sign-up without it.
    SENT = {'first_name', 'last_name', 'email', 'city', 'linkedin', 'consent', 'consent_text',
            'hear_from', 'hear_from_text', 'invited_by', 'heard_about', 'invite_code', 'src_card_code', 'src_tag', 'src_event',
            'src_wire_sender', 'src_wire_promo', 'first_source', 'first_landing', 'referrer', 'utm', 'language'}
    check('sends the fields it always sent, no more and no fewer', set(s) == SENT, sorted(set(s) ^ SENT))
    for k in ('invite_code', 'src_card_code', 'src_tag', 'src_event', 'src_wire_sender', 'src_wire_promo', 'first_source', 'first_landing', 'referrer', 'utm', 'language'):
        check(f'attribution field {k} kept', k in s, s)
    check('thank-you wording', pg.locator('#thanks-title').inner_text() == "Thanks, I'm glad you're here."
          and pg.locator('#thanks-body').inner_text().startswith('Familiar Strangers has been bringing people in music together since 2010.')
          and pg.locator('#thanks').is_visible())
    check('no page errors', not errs, errs); ctx.close()

    # 3. From an invite link with UTMs, no link given
    ctx, pg, sent, errs = run('?i=@tim&utm_source=disco&utm_medium=email&utm_campaign=leaving', 'ana@example.com', linkedin='')
    s = sent[0] if sent else {}
    check('invite link fills invited_by and heard_about', s.get('invited_by') == 'Invited by @tim' and s.get('heard_about') == 'Invited by @tim', s)
    check('invite code sent', s.get('invite_code') in ('tim', '@tim'), s)
    check('UTMs sent', (s.get('utm') or {}).get('utm_campaign') == 'leaving', s)
    check('no link: linkedin empty', s.get('linkedin') is None, s)
    check('no page errors (invite)', not errs, errs); ctx.close()

    # 3b. Every door is kept (ticket 44): a card link, the same again, then an event link; both doors are sent, the
    # card first and not overwritten; the latest door still fills the src_* columns as before. No door: no list sent.
    K, E = '11111111-2222-4333-8444-555555555555', '66666666-7777-4888-8999-aaaaaaaaaaaa'
    ctx = b.new_context(viewport={'width': W, 'height': 900}); pg = ctx.new_page(); sent = []; errs = []
    pg.on('pageerror', lambda e: errs.append(str(e)))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/**', lambda r: r.abort())
    ctx.route('**/config.js', lambda r: r.fulfill(status=200, content_type='application/javascript',
        body='window.FS_CONFIG={SUPABASE_URL:"https://wbxeqxogzdcguwahoqnp.supabase.co",SUPABASE_ANON_KEY:"sb_publishable_test"};'))
    ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/rest/v1/signups', lambda r: (sent.append(json.loads(r.request.post_data)), r.fulfill(status=201)))
    pg.goto(BASE + f'join.html?i=@ana&k={K}&t=abcd1234'); pg.wait_for_timeout(200)
    pg.goto(BASE + f'join.html?i=@ana&k={K}&t=abcd1234'); pg.wait_for_timeout(200)
    pg.goto(BASE + f'join.html?e={E}'); pg.wait_for_timeout(300)
    f = pg.locator('#join-form')
    f.locator('[name=first_name]').fill('Sam'); f.locator('[name=last_name]').fill('Rivera')
    f.locator('[name=email]').fill('doors@example.com'); pick(pg)
    f.locator('[name=consent]').check(); f.locator('#submit').click(); pg.wait_for_timeout(500)
    s = sent[0] if sent else {}
    d = s.get('src_doors') or []
    check('two doors sent, the card first and not overwritten', len(d) == 2 and d[0].get('k') == K and d[0].get('t') == 'abcd1234'
          and d[0].get('i') == 'ana' and d[1].get('e') == E and 'k' not in d[1], d)
    check('each door has its time', all(isinstance(x.get('at'), str) and x['at'][:2] == '20' for x in d), d)
    check('the latest door still fills the src_* columns', s.get('src_event') == E and s.get('src_card_code') is None, s)
    check('no page errors (doors)', not errs, errs); ctx.close()
    ctx, pg, sent, errs = run('', 'nodoor@example.com')
    check('no door: no list sent', len(sent) == 1 and 'src_doors' not in sent[0], sent); ctx.close()

    # 3a. Two tick boxes (ticket 52): box 1 required (terms, privacy, keeping the details), box 2 optional and unticked
    BOX1 = 'I agree to the terms and privacy policy, and I’m happy for Familiar Strangers to keep these details. I can ask to be removed at any time.'
    BOX2 = 'Send me event invites, news and promotions from Familiar Strangers.'
    ctx = b.new_context(viewport={'width': W, 'height': 900}); pg = ctx.new_page()
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg.goto(BASE + 'join.html'); pg.wait_for_timeout(300)
    check('box 1: its words, required, unticked', pg.locator('#consent-text').inner_text() == BOX1
          and pg.locator('[name=consent][required]').count() == 1 and not pg.locator('[name=consent]').is_checked())
    check('box 1: terms and privacy policy link to their pages', pg.locator('#consent-text a', has_text='terms').get_attribute('href') == 'terms.html'
          and pg.locator('#consent-text a', has_text='privacy policy').get_attribute('href') == 'privacy.html')
    check('box 2: its words, optional, unticked to start', pg.locator('#hear-from-text').inner_text() == BOX2
          and pg.locator('[name=hear_from][required]').count() == 0 and not pg.locator('[name=hear_from]').is_checked())
    under = pg.locator('#join-form p', has_text='vetted by a human').inner_text()
    check('the line under the button keeps only the vetting', under == "Everyone on the list is vetted by a human before they're invited.", under)
    ctx.close()
    ctx, pg, sent, errs = run('', 'box1only@example.com')
    s = sent[0] if sent else {}
    check('only box 1 ticked: joins, and sends both answers and both wordings', len(sent) == 1 and s.get('consent') is True and s.get('consent_text') == BOX1
          and s.get('hear_from') is False and s.get('hear_from_text') == BOX2 and pg.locator('#thanks').is_visible(), s)
    check('no page errors (box 1 only)', not errs, errs); ctx.close()
    ctx, pg, sent, errs = run('', 'both@example.com', box2=True)
    s = sent[0] if sent else {}
    check('both boxes ticked: hear_from true, same wordings', len(sent) == 1 and s.get('hear_from') is True and s.get('hear_from_text') == BOX2
          and s.get('consent_text') == BOX1, s)
    ctx.close()
    ctx, pg, sent, errs = run('', 'nobox1@example.com', box1=False, box2=True)
    check('box 1 unticked: nothing sent, asked to tick it', not sent and pg.locator('#error').is_visible()
          and pg.locator('#error').inner_text() == 'Please tick the first box to agree to the terms.'
          and pg.evaluate("document.activeElement && document.activeElement.name") == 'consent', (sent, pg.locator('#error').inner_text()))
    ctx.close()

    # 3b. LinkedIn: web links kept as typed, anything else refused before sending
    ctx, pg, sent, errs = run('', 'web@example.com', linkedin='  HTTP://sam.example/x ')
    check('http:// link kept (trimmed)', (sent[0] if sent else {}).get('linkedin') == 'HTTP://sam.example/x', sent); ctx.close()
    for typed, saved in (('x.com:8080/a', 'https://x.com:8080/a'), ('localhost:3000', 'https://localhost:3000'), ('//sam.example/y', 'https://sam.example/y')):
        ctx, pg, sent, errs = run('', 'port@example.com', linkedin=typed)
        check(f'{typed} saved as {saved}', (sent[0] if sent else {}).get('linkedin') == saved, sent); ctx.close()
    # 293+ characters with no scheme would pass 300 once https:// is added: refused on the page, never sent
    ctx, pg, sent, errs = run('', 'long@example.com', linkedin='x.com/' + 'a' * 289)
    check('long bare link refused, nothing sent', not sent and pg.locator('#error').inner_text()
          == 'That link is too long. Please keep it to 300 characters, https:// included.', (len(sent), pg.locator('#error').inner_text()))
    check('long bare link: the link field has focus', pg.evaluate("document.activeElement && document.activeElement.name") == 'linkedin'); ctx.close()
    ctx, pg, sent, errs = run('', 'long2@example.com', linkedin='x.com/' + 'a' * 286)
    check('292-character bare link saved at 300', len((sent[0] if sent else {}).get('linkedin') or '') == 300, len(sent)); ctx.close()
    for bad in ('javascript:alert(1)', 'mailto:sam@example.com', 'data:text/html,x'):
        ctx, pg, sent, errs = run('', 'bad@example.com', linkedin=bad)
        check(f'{bad.split(":")[0]}: link refused, nothing sent', not sent and pg.locator('#error').is_visible()
              and pg.locator('#error').inner_text() == 'Use a web address for your LinkedIn, starting with https://', (sent, pg.locator('#error').inner_text()))
        check(f'{bad.split(":")[0]}: the link field has focus', pg.evaluate("document.activeElement && document.activeElement.name") == 'linkedin')
        ctx.close()

    # a space inside has its own words, whatever else is wrong with it (new-look 87); at the ends it's trimmed, as above
    SPACE = 'There’s a space in that address. Take it out and try again.'
    for bad in ('https://linkedin.com/in/sam rivera', 'linkedin.com/in/sam rivera', 'linkedin.com/in/sam\trivera', 'mailto:a b'):
        ctx, pg, sent, errs = run('', 'space@example.com', linkedin=bad)
        check(f'{bad!r}: a space, refused, nothing sent, what was typed stays', not sent and pg.locator('#error').is_visible() and pg.locator('#error').inner_text() == SPACE
              and pg.locator('[name=linkedin]').input_value() == bad, (sent, pg.locator('#error').inner_text()))
        check(f'{bad!r}: the link field has focus', pg.evaluate("document.activeElement && document.activeElement.name") == 'linkedin')
        ctx.close()

    # 4. Already on the list
    ctx, pg, sent, errs = run('', 'old@example.com', status=409, body=json.dumps({'message': 'duplicate key value violates unique constraint "signups_email_unique"'}))
    check('already on the list', pg.locator('#thanks-title').inner_text().startswith('You’re already on the list'))
    ctx.close()

    # 4b. Too many sign-ups this minute (the database's brake, join_form_flood_brake): a plain "try again", never thanks.
    # PostgREST answers PT429 as HTTP 429; an older one would say 400 with the same code, so both are covered.
    BUSY = 'Lots of people are joining right now. Please try again in a minute.'
    for st in (429, 400):
        ctx, pg, sent, errs = run('', 'busy@example.com', status=st, body=json.dumps({'code': 'PT429', 'message': 'signups_busy', 'details': None, 'hint': None}))
        check(f'busy ({st}): sent once', len(sent) == 1, sent)
        check(f'busy ({st}): the plain message', pg.locator('#error').is_visible() and pg.locator('#error').inner_text() == BUSY, pg.locator('#error').inner_text())
        check(f'busy ({st}): no thank-you, the form stays filled in', pg.locator('#thanks').is_hidden() and pg.locator('#panel').is_visible()
              and pg.locator('[name=email]').input_value() == 'busy@example.com')
        check(f'busy ({st}): the button works again', pg.locator('#submit').is_enabled() and pg.locator('#submit').inner_text().startswith('Join the list'))
        check(f'busy ({st}): no page errors', not errs, errs); ctx.close()
    # any other failure keeps its own message
    ctx, pg, sent, errs = run('', 'other@example.com', status=500, body=json.dumps({'message': 'boom'}))
    check('other failure: the general message', pg.locator('#error').inner_text() == 'Something went wrong sending the form. Please try again in a minute.')
    ctx.close()

    # 5. Missing a required field
    ctx = b.new_context(viewport={'width': W, 'height': 900}); pg = ctx.new_page(); sent = []
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('**/rest/v1/signups', lambda r: (sent.append(1), r.fulfill(status=201)))
    pg.goto(BASE + 'join.html'); pg.wait_for_timeout(300)
    pg.locator('[name=first_name]').fill('Sam'); pg.locator('#submit').click(); pg.wait_for_timeout(300)
    check('stops when a required field is empty', not sent and pg.locator('#error').is_visible()); ctx.close()

    # 6. The new look (new-look 03a): what's wrong shows under its box in red, the box outlined, what was typed kept, and
    # a screen reader is told; the boxes are square with a 2px black line, one pink button, nothing runs off the side
    RED = 'rgb(185, 28, 28)'
    ctx = b.new_context(viewport={'width': W, 'height': 900}); pg = ctx.new_page(); sent = []; errs = []
    pg.on('pageerror', lambda e: errs.append(str(e)))
    ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/**', lambda r: r.abort())
    ctx.route('**/config.js', lambda r: r.fulfill(status=200, content_type='application/javascript',
        body='window.FS_CONFIG={SUPABASE_URL:"https://wbxeqxogzdcguwahoqnp.supabase.co",SUPABASE_ANON_KEY:"sb_publishable_test"};'))
    ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/rest/v1/signups', lambda r: (sent.append(1), r.fulfill(status=500, content_type='application/json', body='{}')))
    pg.goto(BASE + 'join.html'); pg.wait_for_timeout(300)
    fits = lambda: pg.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
    css = lambda sel, prop: pg.locator(sel).evaluate('(el, p) => getComputedStyle(el)[p]', prop)
    check('look: nothing runs off the side', fits())
    check('look: the box has a 2px black line and square corners', (css('#panel', 'borderTopWidth'), css('#panel', 'borderTopColor'), css('#panel', 'borderTopLeftRadius')) == ('2px', 'rgb(17, 17, 17)', '0px'))
    check('look: one pink main button, as wide as the form', css('#submit', 'backgroundColor') == 'rgb(249, 168, 212)' and pg.locator('#panel .btn').count() == 1
          and abs(pg.locator('#submit').bounding_box()['width'] - pg.locator('#join-form').bounding_box()['width']) < 1)
    one, two = pg.locator('[name=first_name]').bounding_box(), pg.locator('[name=last_name]').bounding_box()
    check('look: the names are stacked on a phone, side by side on desktop', (one['y'] == two['y']) if W >= 600 else (one['y'] < two['y']), (one, two))
    box = pg.locator('#panel').bounding_box()
    check('look: the box is centred, 560 wide on desktop', abs(box['x'] * 2 + box['width'] - W) < 2 and box['width'] == min(560, W - 32), box)
    check('look: the page stays English, with no language picker', pg.locator('select').count() == 0)
    check('Already a member? Sign in, to the app', pg.locator('#panel p', has_text='Already a member?').inner_text() == 'Already a member? Sign in'
          and pg.locator('#panel a', has_text='Sign in').get_attribute('href') == 'app/')
    check('the footer keeps its links', [a.get_attribute('href') for a in pg.locator('footer a').all()]
          == ['mailto:send-it-to@familiarstrangers.org', 'mailto:hello@familiarstrangers.org', 'terms.html', 'privacy.html', 'app/'])

    invalid = lambda: pg.evaluate("[...document.querySelectorAll('#join-form [aria-invalid=true]')].map(e => e.name)")
    def wrong(what, name, msg, marked=None):
        """Press Join the list: msg is under the box called name, in red, and the marked boxes (that one, unless said) are outlined"""
        pg.locator('#submit').click(); pg.wait_for_timeout(500)
        el, err = pg.locator(f'[name={name}]'), pg.locator('#error')
        check(f'{what}: the words', err.is_visible() and err.inner_text() == msg, err.text_content())
        if not err.is_visible(): return
        e, r = pg.locator(f'.fld:has([name={name}])').bounding_box(), err.bounding_box()
        f = pg.locator(f'label:has([name={name}])').bounding_box()
        check(f'{what}: under its box', 0 <= r['y'] - (f['y'] + f['height']) <= 12 and r['x'] >= e['x'] - 1 and r['x'] + r['width'] <= e['x'] + e['width'] + 1, (f, r))
        check(f'{what}: in red, an alert', css('#error', 'color') == RED and err.get_attribute('role') == 'alert')
        check(f'{what}: outlined, and it points to the words', invalid() == (marked or [name]) and el.get_attribute('aria-describedby') == 'error'
              and RED in (css(f'[name={name}]', 'borderBottomColor') + css(f'[name={name}]', 'outlineColor')), invalid())
        check(f'{what}: it has the cursor', pg.evaluate('document.activeElement.name') == name)
        check(f'{what}: nothing runs off the side, nothing sent', fits() and not sent)
    STARS = 'Please fill in the fields marked with *.'
    wrong('all empty', 'first_name', STARS, ['first_name', 'last_name', 'email', 'city_choice'])
    pg.locator('[name=first_name]').fill('Sam')
    wrong('last name empty', 'last_name', STARS, ['last_name', 'email', 'city_choice'])
    pg.locator('[name=last_name]').fill('Rivera'); pg.locator('[name=email]').fill('sam@nowhere')
    CITY = 'Please choose the city you’re based in or closest to.'
    wrong('no city', 'city_choice', CITY)
    check('no city: the list stays shut, so the words can be read', pg.locator('#city-list').is_hidden())
    MISS = 'That’s not one of our main cities yet. Pick the closest one.'
    for typed in ('Raglan, New Zealand', 'auckl'):
        pg.locator('[name=city_choice]').fill(typed)
        wrong(f'a miss ({typed})', 'city_choice', MISS)
        check(f'a miss ({typed}): the list stays shut, what was typed stays', pg.locator('#city-list').is_hidden()
              and pg.locator('[name=city_choice]').input_value() == typed)
    pg.locator('[name=email]').fill('')
    wrong('a miss beside an empty box: only the empty one is marked', 'email', STARS)
    pg.locator('[name=email]').fill('sam@nowhere')
    pick(pg)
    wrong('email', 'email', 'That email address doesn’t look right.')
    pg.locator('[name=email]').fill('sam@example.com'); pg.locator('[name=linkedin]').fill('mailto:sam@example.com')
    wrong('link', 'linkedin', 'Use a web address for your LinkedIn, starting with https://')
    pg.locator('[name=linkedin]').fill('https://linkedin.com/in/sam rivera')
    wrong('link with a space', 'linkedin', SPACE)
    pg.locator('[name=linkedin]').fill('x.com/sam')
    wrong('box 1', 'consent', 'Please tick the first box to agree to the terms.')
    check('what was typed stays', [pg.locator(f'[name={n}]').input_value() for n in ('first_name', 'last_name', 'email', 'city_choice', 'linkedin')]
          == ['Sam', 'Rivera', 'sam@example.com', 'Auckland, New Zealand', 'x.com/sam'])
    pg.locator('[name=consent]').check(); pg.locator('#submit').click(); pg.wait_for_timeout(500)
    r, s = pg.locator('#error').bounding_box(), pg.locator('#submit').bounding_box()
    check('a failed send: no box is marked, the words are just above the button', len(sent) == 1 and not invalid() and r and 0 < s['y'] - (r['y'] + r['height']) <= 30, (r, s))
    check('no page errors (what is wrong)', not errs, errs); ctx.close()

    # 7. The city box (new-look 65b): the 125 main cities under it, A to Z, each with its country in the browser's own
    # language; typing narrows them; only a stored name is ever sent
    def form_page(path='join.html', init=None, html=None, **ctx_args):
        """The form with everything but the city filled in; send() presses the button and gives the city sent, or None"""
        ctx = b.new_context(viewport={'width': W, 'height': 900}, **ctx_args); pg = ctx.new_page(); sent = []; errs = []; asked = []
        pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('request', lambda r: asked.append((r.resource_type, r.url)))
        if init: ctx.add_init_script(init)
        ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/**', lambda r: r.abort())
        ctx.route('**/config.js', lambda r: r.fulfill(status=200, content_type='application/javascript',
            body='window.FS_CONFIG={SUPABASE_URL:"https://wbxeqxogzdcguwahoqnp.supabase.co",SUPABASE_ANON_KEY:"sb_publishable_test"};'))
        ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/rest/v1/signups', lambda r: (sent.append(json.loads(r.request.post_data)), r.fulfill(status=201)))
        if html: ctx.route('**/join.html', lambda r: r.fulfill(status=200, content_type='text/html; charset=utf-8', body=html))
        pg.goto(BASE + path); pg.wait_for_timeout(300)
        for n, v in (('first_name', 'Sam'), ('last_name', 'Rivera'), ('email', 'sam@example.com')): pg.locator(f'[name={n}]').fill(v)
        pg.locator('[name=consent]').check()
        def send():
            pg.locator('#submit').click(); pg.wait_for_timeout(400)
            return sent[-1].get('city') if sent else None
        return ctx, pg, sent, errs, asked, send
    shown = lambda pg: pg.locator('#city-list li:visible').all_inner_texts()
    active = lambda pg: pg.evaluate("(document.getElementById(document.querySelector('[name=city_choice]').getAttribute('aria-activedescendant')) || {}).textContent || null")

    ctx, pg, sent, errs, asked, send = form_page()
    box, lst = pg.locator('[name=city_choice]'), pg.locator('#city-list')
    check('city: the hint', 'Start typing, then pick it from the list.' in pg.locator('label:has([name=city_choice])').inner_text())
    check('city: a combobox over a listbox, shut to start', box.get_attribute('role') == 'combobox' and box.get_attribute('aria-controls') == 'city-list'
          and lst.get_attribute('role') == 'listbox' and pg.locator('#city-list [role=option]').count() == 125
          and box.get_attribute('aria-expanded') == 'false' and lst.is_hidden())
    box.click(); pg.wait_for_timeout(100); every = shown(pg)
    check('city: the empty box shows the whole list', len(every) == 125 and box.get_attribute('aria-expanded') == 'true', len(every))
    check('city: the list is under the box and no wider than the form', abs(lst.bounding_box()['y'] - box.bounding_box()['y'] - box.bounding_box()['height']) <= 4
          and abs(lst.bounding_box()['width'] - pg.locator('#join-form').bounding_box()['width']) < 1
          and pg.evaluate('document.documentElement.scrollWidth <= window.innerWidth'), (lst.bounding_box(), box.bounding_box()))
    check('city: a line has the country, Singapore and Hong Kong stand alone', all(x in every for x in ('Auckland, New Zealand', 'São Paulo, Brazil', 'Singapore', 'Hong Kong')), every)
    box.press_sequentially('zeal')
    check('city: typing narrows by country too', shown(pg) == ['Auckland, New Zealand', 'Wellington, New Zealand'], shown(pg))
    box.fill('sao'); check('city: accents and capitals are ignored', shown(pg) == ['Essaouira, Morocco', 'São Paulo, Brazil'], shown(pg))
    box.fill('zzz'); check('city: nothing fits, no list', lst.is_hidden() and box.get_attribute('aria-expanded') == 'false')
    # No data is asked for and no other script runs. Styles, fonts and the tab's icon don't count: which of those a
    # browser asks for differs between the Mac and GitHub.
    extra = [a for a in asked if a[0] in ('fetch', 'xhr', 'websocket', 'eventsource')
             or (a[0] == 'script' and a[1].split('?')[0].split('/')[-1] not in ('track.js', 'config.js', 'join.js'))
             or not a[1].startswith(BASE)]
    check('city: nothing is fetched for the list', not extra, extra)
    box.fill('zeal'); box.press('ArrowDown'); one = active(pg); box.press('ArrowDown'); two = active(pg); box.press('ArrowDown'); again = active(pg); box.press('ArrowUp')
    check('city: the arrows move, and go round', (one, two, again, active(pg)) == ('Auckland, New Zealand', 'Wellington, New Zealand', 'Auckland, New Zealand', 'Wellington, New Zealand'), (one, two, again, active(pg)))
    check('city: the line they are on is marked', pg.locator('#city-list [aria-selected=true]').all_inner_texts() == ['Wellington, New Zealand'])
    box.press('Escape')
    check('city: Escape shuts the list and keeps the words', lst.is_hidden() and active(pg) is None and box.input_value() == 'zeal')
    box.press('ArrowDown'); box.press('Enter'); pg.wait_for_timeout(200)
    check('city: Enter picks the line and does not send', box.input_value() == 'Auckland, New Zealand' and lst.is_hidden() and not sent and pg.locator('#error').is_hidden(), (box.input_value(), sent))
    box.press('Enter'); pg.wait_for_timeout(400)
    check('city: picked by keyboard, the bare name is sent', [s.get('city') for s in sent] == ['Auckland'], sent)
    check('no page errors (city)', not errs, errs); ctx.close()

    ctx, pg, sent, errs, asked, send = form_page()
    pg.locator('[name=city_choice]').click(); pg.locator('#panel h1').click()
    check('city: leaving the box shuts the list', pg.locator('#city-list').is_hidden())
    pick(pg, 'sao', 'São Paulo, Brazil')
    check('city: a click picks the line, and the cursor stays in the box', pg.locator('[name=city_choice]').input_value() == 'São Paulo, Brazil'
          and pg.locator('#city-list').is_hidden() and pg.evaluate('document.activeElement.name') == 'city_choice')
    got = send(); check('city: picked by click, the stored name is sent', got == 'São Paulo', got); ctx.close()
    for typed, want in (('sao paulo', 'São Paulo'), ('  AUCKLAND, new zealand ', 'Auckland'), ('hong kong', 'Hong Kong')):
        ctx, pg, sent, errs, asked, send = form_page()
        pg.locator('[name=city_choice]').fill(typed)
        got = send(); check(f'city: "{typed.strip()}" typed in full, not picked, sends {want}', got == want and len(sent) == 1, got); ctx.close()

    # the browser's own language; Hong Kong and Singapore stand alone whatever it calls them
    ctx, pg, sent, errs, asked, send = form_page(locale='es-MX')
    pg.locator('[name=city_choice]').click(); every = shown(pg)
    check('city: countries in the browser\'s language', all(x in every for x in ('Auckland, Nueva Zelanda', 'Singapore', 'Hong Kong')), every)
    pg.locator('[name=city_choice]').fill('nueva z'); pg.locator('#city-list li:visible').first.click()
    got = send(); check('city: in another language, the bare name is sent', got == 'Auckland', got); ctx.close()
    # a browser that can't name countries: missing, or throwing
    for how, init in (('missing', 'delete Intl.DisplayNames'), ('throwing', "Intl.DisplayNames = function () { throw new RangeError('no') }")):
        ctx, pg, sent, errs, asked, send = form_page(init=init)
        pg.locator('[name=city_choice]').click(); every = shown(pg)
        check(f'city: country names {how}, every city stands alone', len(every) == 125 and 'Auckland' in every and not [x for x in every if ',' in x], every)
        pick(pg, 'auck', 'Auckland')
        got = send(); check(f'city: country names {how}, the form sends', got == 'Auckland' and not errs, (got, errs)); ctx.close()

    # 8. Rule 1: today's join.js on the page from before 65b, which a phone can hold for some minutes (neither file has a
    # version tag). The city part of this page is swapped for that page's markup, its list cut to two, no region headings.
    page = open('docs/join.html', encoding='utf-8').read()
    start, end = page.index('<div class="fld city">'), page.index('<div class="fld"><label class="f"><b>Your LinkedIn')
    OLD = '''<div class="fld"><label class="f"><b>Which city are you based in, or closest to? *</b>
<span class="pick"><select name="city_choice" required>
<option value="">Choose a city</option>
<option>Auckland</option>
<option>Wellington</option>
<option value="other">Somewhere else</option>
</select></span>
</label></div>

<div class="fld" id="city-other-field" hidden><label class="f"><b>Where are you based? *</b><span class="hint">City and country.</span><input type="text" name="city_other" autocomplete="address-level2" maxlength="120"></label></div>

'''
    old_page = page[:start] + OLD + page[end:]
    ctx, pg, sent, errs, asked, send = form_page(html=old_page)
    got = send(); check('old page: no city, nothing sent, the words', got is None and pg.locator('#error').inner_text() == CITY, got)
    pg.locator('[name=city_choice]').select_option('Auckland')
    got = send(); check('old page: a city picked is sent', got == 'Auckland' and not errs, (got, errs)); ctx.close()
    ctx, pg, sent, errs, asked, send = form_page(html=old_page)
    pg.locator('[name=city_choice]').select_option('other')
    check('old page: Somewhere else shows its box, with the cursor', pg.locator('[name=city_other]').is_visible() and pg.evaluate('document.activeElement.name') == 'city_other')
    got = send(); check('old page: Somewhere else, not said where', got is None and pg.locator('#error').inner_text() == CITY, got)
    pg.locator('[name=city_other]').fill(' Raglan, New Zealand ')
    got = send(); check('old page: the city typed is sent', got == 'Raglan, New Zealand' and not errs, (got, errs)); ctx.close()
    b.close()
print('errors:', fails)
