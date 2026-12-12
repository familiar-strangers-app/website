# The waiting-list form (/join.html): the short version (7 Dec 2026). What it asks, what it sends, the thank-you.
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

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def run(query, email, status=201, body='', linkedin='instagram.com/sam'):
        ctx = b.new_context(viewport={'width': W, 'height': 900}); pg = ctx.new_page(); sent = []; errs = []
        pg.on('pageerror', lambda e: errs.append(str(e)))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        ctx.route('**/config.js', lambda r: r.fulfill(status=200, content_type='application/javascript',
            body='window.FS_CONFIG={SUPABASE_URL:"https://stub.supabase.co",SUPABASE_ANON_KEY:"sb_publishable_test"};'))
        def post(r):
            sent.append(json.loads(r.request.post_data)); r.fulfill(status=status, content_type='application/json', body=body)
        ctx.route('https://stub.supabase.co/rest/v1/signups', post)
        pg.goto(BASE + 'join.html' + query); pg.wait_for_timeout(400)
        f = pg.locator('#join-form')
        f.locator('[name=first_name]').fill('Sam'); f.locator('[name=last_name]').fill('Rivera')
        f.locator('[name=email]').fill(email); f.locator('[name=city_choice]').select_option('Auckland')
        if linkedin: f.locator('[name=linkedin]').fill(linkedin)
        f.locator('[name=consent]').check(); f.locator('#submit').click(); pg.wait_for_timeout(500)
        return ctx, pg, sent, errs

    # 1. What the form asks
    ctx, pg, sent, errs = run('', 'Sam@Example.com')
    for name in ('company', 'heard_about', 'roles'):
        check(f'no {name} field', pg.locator(f'#join-form [name={name}]').count() == 0)
    check('LinkedIn is optional and says any link will do', pg.locator('label:has([name=linkedin])').inner_text().startswith('Your LinkedIn')
          and 'Or a website or social link, so I know who you are.' in pg.locator('label:has([name=linkedin])').inner_text()
          and pg.locator('[name=linkedin][required]').count() == 0)
    check('button and heading still say Join the list', pg.locator('#submit').inner_text().startswith('Join the list') and pg.locator('#panel .tag').inner_text() == 'Join the list')
    check('track.js still loaded', pg.locator('script[src="track.js"]').count() == 1)
    # 2. A plain sign-up: sends nothing for the removed fields, any link accepted
    s = sent[0] if sent else {}
    check('sent once', len(sent) == 1, sent)
    check('no roles or company sent', 'roles' not in s and 'company' not in s, s)
    check('no invite: invited_by and heard_about empty', s.get('invited_by') is None and s.get('heard_about') is None, s)
    check('a link with no scheme is saved with https://', s.get('linkedin') == 'https://instagram.com/sam', s)
    check('email lower-cased', s.get('email') == 'sam@example.com', s)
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
    b.close()
print('errors:', fails)
