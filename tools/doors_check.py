# Join links carry their door (ticket 45). A signed-out visitor who opens a card, a share, an event, a News wire claim
# page or a business page (the page, or #/b/<handle> in the app) and then joins by any route sends that door with the
# join form: the page adds it to the browser's door list (fs_doors) as its own Join link would, once. A signed-in
# member notes nothing. On "already on the list" the form sends the doors to signup_repeat_doors (tried again on a
# failure), the words stay the same, and the list is cleared once it's answered; a normal sign-up clears it too.
# Against the stub; the POSTs to Supabase are caught, never sent.
# Usage: python3 tools/doors_check.py [width]  (needs the local server on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
from datetime import datetime, timedelta, timezone
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
CODE = '00000000-0000-4000-8000-00000000c0de'
EID = '00000000-0000-4000-8000-0000000000e1'
GID = '00000000-0000-4000-8000-0000000000a9'
SND = '00000000-0000-4000-8000-0000000005e0'
PRM = '00000000-0000-4000-8000-0000000000b1'
WCODE = 'a' * 64
CARD = {'handle': 'ana', 'first_name': 'Ana', 'last_name': 'Ruiz', 'channels': {}, 'member': False}
EVENT = {'id': EID, 'title': 'Northside showcase', 'translations': {}, 'starts_at': '2030-12-18T02:00:00Z', 'ends_at': None,
         'timezone': 'UTC', 'venue': 'Foro', 'city': 'Lima', 'address': None, 'description': '', 'members_only': False, 'cancelled': False,
         'rsvp_open': True, 'over': False, 'poster_path': None, 'cover_path': None, 'look': {}, 'host': {'name': 'Bob'}, 'house': False,
         'signed_in': False, 'my_rsvp': None}
BIZ = {'id': 'b1', 'name': 'Koze Music', 'handle': 'koze', 'city': 'Lima', 'links': [], 'followers': 3}
PREVIEW = {'name': 'Venue', 'domain': 'example.test', 'address': 'news@example.test', 'claimed': False,
           'promos': [{'id': PRM, 'title': 'Friday', 'published_at': '2026-12-01T00:00:00Z'}]}
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail if not ok else '')
    if not ok: fails.append(name)

# The fake database answers at the production address, since a page's policy (review-fixes 37) lets it reach only the
# real database hosts; every request to that address is answered or refused here, so none leaves the machine.
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(session=None, rpc=None, signup=201, repeat=(204,)):
        """A browser with the stub database; the join form's two POSTs caught. repeat: the answers, in turn, to the
        repeat call (the last one repeats)."""
        ctx = b.new_context(viewport={'width': W, 'height': 900})
        mock = {'session': session, 'tables': {}, 'rpc': rpc or {}}
        ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/**', lambda r: r.abort())
        ctx.route('**/config.js*', lambda r: r.fulfill(status=200, content_type='application/javascript',
            body='window.FS_CONFIG={SUPABASE_URL:"https://wbxeqxogzdcguwahoqnp.supabase.co",SUPABASE_ANON_KEY:"sb_publishable_test"};'))
        ctx.sent, ctx.repeats = [], []
        def post(r):
            ctx.sent.append(json.loads(r.request.post_data))
            body = json.dumps({'message': 'duplicate key value violates unique constraint "signups_email_unique"'}) if signup == 409 else ''
            r.fulfill(status=signup, content_type='application/json', body=body)
        def rep(r):
            ctx.repeats.append(json.loads(r.request.post_data))
            st = repeat[min(len(ctx.repeats), len(repeat)) - 1]
            r.fulfill(status=st, content_type='application/json', body='' if st < 300 else '{"message":"boom"}')
        ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/rest/v1/signups', post)
        ctx.route('https://wbxeqxogzdcguwahoqnp.supabase.co/rest/v1/rpc/signup_repeat_doors', rep)
        pg = ctx.new_page(); ctx.errs = []
        pg.on('pageerror', lambda e: ctx.errs.append(str(e)))
        return ctx, pg
    doors = lambda pg: pg.evaluate("JSON.parse(localStorage.getItem('fs_doors') || 'null')")
    strip = lambda ds: [{k: v for k, v in d.items() if k != 'at'} for d in (ds or [])]
    def fill_and_send(pg, email='sam@example.com', wait=700):
        f = pg.locator('#join-form')
        f.locator('[name=first_name]').fill('Sam'); f.locator('[name=last_name]').fill('Rivera')
        f.locator('[name=email]').fill(email); f.locator('[name=city_choice]').fill('Lima')
        f.locator('[name=consent]').check(); f.locator('#submit').click(); pg.wait_for_timeout(wait)
    def join_from_signin(pg):
        """On the app's sign-in page: its Join link, then the form"""
        pg.locator('a[href="../join.html"]').first.click(); pg.wait_for_timeout(500)
        check_url = pg.url.split('?')[0].endswith('/join.html')
        fill_and_send(pg)
        return check_url

    # the single credit: what the form sends through a page's own Join link (track.js on join.html), to compare with
    # the same page reached by another route (doors.js must do what track.js does)
    CREDIT = ('src_card_code', 'src_tag', 'src_event', 'src_invite', 'src_wire_sender', 'src_wire_promo', 'invite_code', 'invited_by')
    def own_join(url, rpc):
        ctx, pg = ctx_for(rpc=rpc)
        pg.goto(url); pg.wait_for_timeout(1200)
        pg.locator('a[href*="join.html?"]').first.click(); pg.wait_for_timeout(600)
        fill_and_send(pg)
        s = ctx.sent[0] if ctx.sent else {}
        ctx.close()
        return {k: s.get(k) for k in CREDIT}
    credit = lambda s: {k: s.get(k) for k in CREDIT}

    # 1. a card, then Sign in to connect, then the sign-in page's Join: the card goes with the form
    ctx, pg = ctx_for(rpc={'public_card': CARD})
    pg.goto(f'{BASE}/app/card.html?h=ana&k={CODE}'); pg.wait_for_timeout(900)
    check('card: noted on open', strip(doors(pg)) == [{'k': CODE, 'i': 'ana'}], doors(pg))
    pg.locator('button', has_text='Sign in to connect').first.click(); pg.wait_for_timeout(1200)
    on_join = join_from_signin(pg)
    s = ctx.sent[0] if ctx.sent else {}
    check('card: Sign in to connect, then Join, reaches the form', on_join and len(ctx.sent) == 1, pg.url)
    check('card: the form sends the card door', strip(s.get('src_doors')) == [{'k': CODE, 'i': 'ana'}], s.get('src_doors'))
    own = own_join(f'{BASE}/app/card.html?h=ana&k={CODE}', {'public_card': CARD})
    check('card: the single credit as through its own Join link', credit(s) == own and own['src_card_code'] == CODE, (credit(s), own))
    check('card: no page errors', not ctx.errs, ctx.errs); ctx.close()

    # 2. a share link the same way
    ctx, pg = ctx_for(rpc={'public_card': CARD})
    pg.goto(f'{BASE}/app/card.html?h=ana&k={CODE}&t=abcd1234'); pg.wait_for_timeout(900)
    pg.locator('button', has_text='Sign in to connect').first.click(); pg.wait_for_timeout(1200)
    join_from_signin(pg)
    s = ctx.sent[0] if ctx.sent else {}
    check('share: the form sends the share door', strip(s.get('src_doors')) == [{'k': CODE, 't': 'abcd1234', 'i': 'ana'}], s.get('src_doors'))
    own = own_join(f'{BASE}/app/card.html?h=ana&k={CODE}&t=abcd1234', {'public_card': CARD})
    check('share: the single credit as through its own Join link', credit(s) == own and own['src_tag'] == 'abcd1234', (credit(s), own))
    ctx.close()

    # 3. a card, then its own Join link: one row, not two
    ctx, pg = ctx_for(rpc={'public_card': CARD})
    pg.goto(f'{BASE}/app/card.html?h=ana&k={CODE}&t=abcd1234'); pg.wait_for_timeout(900)
    pg.locator('a[href*="join.html"]').first.click(); pg.wait_for_timeout(600)
    check('card then its own Join: one row', strip(doors(pg)) == [{'k': CODE, 't': 'abcd1234', 'i': 'ana'}], doors(pg))
    fill_and_send(pg)
    s = ctx.sent[0] if ctx.sent else {}
    check('card then its own Join: one door sent, the src_* columns as before', len(s.get('src_doors') or []) == 1
          and s.get('src_card_code') == CODE and s.get('src_tag') == 'abcd1234', s)
    check('cleared after a normal sign-up', doors(pg) is None and pg.evaluate("localStorage.getItem('fs_first_touch')") is None
          and pg.locator('#thanks').is_visible(), doors(pg))
    ctx.close()

    # 4. an event, then Sign in to RSVP, then Join; a guest link notes its invite too
    ctx, pg = ctx_for(rpc={'public_event': EVENT})
    pg.goto(f'{BASE}/app/event.html?id={EID}'); pg.wait_for_timeout(1200)
    check('event: noted on open', strip(doors(pg)) == [{'e': EID}], doors(pg))
    pg.locator('button', has_text='RSVP').first.click(); pg.wait_for_timeout(1200)
    join_from_signin(pg)
    s = ctx.sent[0] if ctx.sent else {}
    check('event: the form sends the event door', strip(s.get('src_doors')) == [{'e': EID}], s.get('src_doors')); ctx.close()
    own = own_join(f'{BASE}/app/event.html?id={EID}', {'public_event': EVENT})
    check('event: the single credit as through its own Join link', credit(s) == own and own['src_event'] == EID, (credit(s), own))
    ctx, pg = ctx_for(rpc={'public_event': EVENT, 'guest_invite_view': {'event_id': EID, 'first_name': 'Sam', 'from_name': 'Bob', 'can_rsvp': True}})
    pg.goto(f'{BASE}/app/event.html?id={EID}&g={GID}'); pg.wait_for_timeout(1200)
    href = pg.locator('a[href*="join.html"]').first.get_attribute('href')
    check('guest link: noted as its Join link carries it', strip(doors(pg)) == [{'e': EID, 'g': GID}] and f'g={GID}' in href, (doors(pg), href))
    ctx.close()

    # 5. the News wire claim page, then Sign in to claim, then Join
    ctx, pg = ctx_for(rpc={'wire_claim_preview': PREVIEW})
    pg.goto(f'{BASE}/app/claim.html?s={SND}&k={WCODE}'); pg.wait_for_timeout(1200)
    check('claim page: noted on open', strip(doors(pg)) == [{'ws': SND, 'wp': PRM}], doors(pg))
    pg.locator('button.btn').first.click(); pg.wait_for_timeout(1200)
    join_from_signin(pg)
    s = ctx.sent[0] if ctx.sent else {}
    check('claim page: the form sends the News wire door', strip(s.get('src_doors')) == [{'ws': SND, 'wp': PRM}], s.get('src_doors')); ctx.close()
    own = own_join(f'{BASE}/app/claim.html?s={SND}&k={WCODE}', {'wire_claim_preview': PREVIEW})
    check('claim page: the single credit as through Create your profile', credit(s) == own and own['src_wire_sender'] == SND, (credit(s), own))

    # 6. a business page: its own Join, and Sign in to follow then Join; the b door goes with the form
    ctx, pg = ctx_for(rpc={'public_business': BIZ})
    pg.goto(f'{BASE}/app/business.html?h=@koze'); pg.wait_for_timeout(1200)
    check('business page: noted on open, the handle as the link gave it', strip(doors(pg)) == [{'b': 'koze'}], doors(pg))
    pg.locator('a[href="../join.html"]').first.click(); pg.wait_for_timeout(600)
    fill_and_send(pg)
    s = ctx.sent[0] if ctx.sent else {}
    check('business page Join: the form sends the b door', strip(s.get('src_doors')) == [{'b': 'koze'}], s.get('src_doors'))
    check('business page Join: the single credit columns as before', s.get('src_card_code') is None and s.get('src_event') is None, s)
    ctx.close()
    ctx, pg = ctx_for(rpc={'public_business': BIZ})
    pg.goto(f'{BASE}/app/business.html?h=koze'); pg.wait_for_timeout(1200)
    pg.locator('button', has_text='follow').first.click(); pg.wait_for_timeout(1200)
    join_from_signin(pg)
    s = ctx.sent[0] if ctx.sent else {}
    check('business: Sign in to follow, then Join, sends the b door', strip(s.get('src_doors')) == [{'b': 'koze'}], s.get('src_doors'))
    check('business: no page errors', not ctx.errs, ctx.errs); ctx.close()

    # 7. #/b/<handle> in the app, signed out: noted, then the sign-in page
    ctx, pg = ctx_for()
    pg.goto(f'{BASE}/app/#/b/koze'); pg.wait_for_timeout(1200)
    check('#/b/<handle> signed out: noted', strip(doors(pg)) == [{'b': 'koze'}], doors(pg))
    check('#/b/<handle> signed out: the sign-in page as before', pg.locator('a[href="../join.html"]').count() >= 1)
    ctx.close()

    # 8. signed in: nothing noted (a card, an event, a business page, #/b/)
    me = {'id': 'u1', 'handle': 'tim', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': []}
    sess = {'user': {'id': 'u1'}}
    ctx, pg = ctx_for(session=sess, rpc={'public_card': dict(CARD, member=True), 'public_event': dict(EVENT, member=False, signed_in=True),
                                         'public_business': BIZ, 'am_i_approved': True})
    for url in (f'{BASE}/app/card.html?h=ana&k={CODE}', f'{BASE}/app/event.html?id={EID}', f'{BASE}/app/business.html?h=koze'):
        pg.goto(url); pg.wait_for_timeout(1000)
    check('signed in: nothing noted', doors(pg) is None, doors(pg)); ctx.close()

    # 9. already on the list: the repeat call with the email and the doors, tried again after a failure, the same
    #    words, the list cleared after
    WORDS = ('You’re already on the list.', 'That email is already signed up, so there’s nothing more to do. See you at the next event.')
    ctx, pg = ctx_for(rpc={'public_business': BIZ}, signup=409, repeat=(500, 204))
    pg.goto(f'{BASE}/app/business.html?h=koze'); pg.wait_for_timeout(1000)
    pg.goto(f'{BASE}/join.html'); pg.wait_for_timeout(400)
    fill_and_send(pg, 'Old@Example.com', wait=3000)
    r = ctx.repeats
    check('already: the repeat call is made with the email and the doors', len(r) >= 1 and r[0].get('p_email') == 'old@example.com'
          and strip(r[0].get('p_doors')) == [{'b': 'koze'}], r)
    check('already: tried again after a failure', len(r) == 2, r)
    check('already: the same words', (pg.locator('#thanks-title').inner_text(), pg.locator('#thanks-body').inner_text()) == WORDS)
    check('already: the list cleared once answered', doors(pg) is None and pg.evaluate("localStorage.getItem('fs_first_touch')") is None, doors(pg))
    check('already: no page errors', not ctx.errs, ctx.errs); ctx.close()
    ctx, pg = ctx_for(rpc={'public_business': BIZ}, signup=409, repeat=(500,))
    pg.goto(f'{BASE}/app/business.html?h=koze'); pg.wait_for_timeout(1000)
    pg.goto(f'{BASE}/join.html'); pg.wait_for_timeout(400)
    fill_and_send(pg, 'old@example.com', wait=5500)
    check('already, the repeat never works: three tries, the list kept, the same words', len(ctx.repeats) == 3 and strip(doors(pg)) == [{'b': 'koze'}]
          and pg.locator('#thanks-title').inner_text() == WORDS[0], (len(ctx.repeats), doors(pg)))
    ctx.close()
    ctx, pg = ctx_for(signup=409)
    pg.goto(f'{BASE}/join.html'); pg.wait_for_timeout(400)
    fill_and_send(pg, 'old@example.com')
    check('already, no doors: no repeat call, the same words', not ctx.repeats and pg.locator('#thanks-title').inner_text() == WORDS[0], ctx.repeats)
    ctx.close()

    # 10. A noted door lapses after 60 days (review-fixes 63; 60 since new-look 121 part 4): both records, fs_doors and fs_first_touch's who-fields. A
    #     record with no time, or a time in the future, is stamped with now; a door noted again starts a fresh 60 days.
    #     Seeded on the test origin, then the join form (track.js) or an app page (doors.js).
    WHO = ('src_card_code', 'src_tag', 'src_event', 'src_invite', 'invite_code', 'src_wire_sender', 'src_wire_promo', 'invited_by', 'heard_about')
    def ago(days):
        return (datetime.now(timezone.utc) - timedelta(days=days)).strftime('%Y-%m-%dT%H:%M:%S.%f')[:-3] + 'Z'
    def fresh(at):
        """A time within the last two minutes, as track.js writes it"""
        try: t = datetime.strptime(at, '%Y-%m-%dT%H:%M:%S.%fZ').replace(tzinfo=timezone.utc)
        except Exception: return False
        return abs((datetime.now(timezone.utc) - t).total_seconds()) < 120
    touch = lambda pg: pg.evaluate("JSON.parse(localStorage.getItem('fs_first_touch') || 'null')")
    def seeded(ds, ft, url, rpc=None, wait=500):
        """A browser holding these two records, then url opened"""
        ctx, pg = ctx_for(rpc=rpc)
        pg.goto(f'{BASE}/join.html'); pg.wait_for_timeout(300)
        pg.evaluate("([d, t]) => { localStorage.clear(); if (d) localStorage.setItem('fs_doors', JSON.stringify(d));"
                    " if (t) localStorage.setItem('fs_first_touch', JSON.stringify(t)); }", [ds, ft])
        pg.goto(url); pg.wait_for_timeout(wait)
        return ctx, pg
    FIRST = {'source': 'poster', 'landing': '/tim/?src=poster', 'referrer': 'https://example.test/', 'utm': {'utm_source': 'poster'}}
    FULL = dict(FIRST, card=CODE, tag='abcd1234', event=EID, guest_invite=GID, invite='ana', wire_sender=SND, wire_promo=PRM)

    # a door 61 days old, beside a first touch as old holding a card: nothing sent, nobody credited
    ctx, pg = seeded([{'k': CODE, 'at': ago(61)}], dict(FIRST, card=CODE, at=ago(61)), f'{BASE}/join.html')
    fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
    check('lapse: a door 61 days old is not sent', len(ctx.sent) == 1 and 'src_doors' not in s, s.get('src_doors'))
    check('lapse: its old first touch sends no card, so nobody is credited', s.get('src_card_code') is None, s.get('src_card_code'))
    ctx.close()

    # 59 days old: sent as before, card included
    ctx, pg = seeded([{'k': CODE, 'at': ago(59)}], dict(FIRST, card=CODE, at=ago(59)), f'{BASE}/join.html')
    fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
    check('lapse: a door 59 days old is sent, card included', strip(s.get('src_doors')) == [{'k': CODE}] and s.get('src_card_code') == CODE, s)
    ctx.close()

    # no time on either: stamped with now (kept in storage), and sent
    ctx, pg = seeded([{'k': CODE}], dict(FIRST, card=CODE), f'{BASE}/join.html')
    ds, ft = doors(pg), touch(pg)
    check('lapse: a door with no time is stamped', ds and len(ds) == 1 and fresh(ds[0].get('at')), ds)
    check('lapse: a first touch with no time is stamped', ft and fresh(ft.get('at')) and ft.get('card') == CODE, ft)
    fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
    check('lapse: both, stamped, are sent', strip(s.get('src_doors')) == [{'k': CODE}] and s.get('src_card_code') == CODE, s)
    ctx.close()

    # a lapsed list beside an old first touch holding every who-field: none sent, the first visit kept
    ctx, pg = seeded([{'k': CODE, 'at': ago(70)}, {'e': EID, 'g': GID, 'at': ago(65)}, {'ws': SND, 'wp': PRM, 'i': 'ana', 'at': ago(61)}],
                     dict(FULL, at=ago(61)), f'{BASE}/join.html')
    fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
    check('lapse: a lapsed list sends no doors', len(ctx.sent) == 1 and 'src_doors' not in s, s.get('src_doors'))
    check('lapse: the old first touch sends no who-field', all(s.get(k) is None for k in WHO), {k: s.get(k) for k in WHO})
    check('lapse: the first visit is still sent', s.get('first_source') == 'poster' and s.get('first_landing') == '/tim/?src=poster'
          and s.get('referrer') == 'https://example.test/' and s.get('utm') == {'utm_source': 'poster'}, s)
    ctx.close()

    # what every browser holds today: a first touch with no time, doors with theirs: sent in full
    today = [{'k': CODE, 't': 'abcd1234', 'at': ago(2)}, {'e': EID, 'g': GID, 'at': ago(1)}, {'ws': SND, 'wp': PRM, 'i': 'ana', 'at': ago(0.5)}]
    ctx, pg = seeded(today, dict(FULL), f'{BASE}/join.html')
    fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
    check("lapse: today's records are sent in full", s.get('src_doors') == today and s.get('src_card_code') == CODE and s.get('src_tag') == 'abcd1234'
          and s.get('src_event') == EID and s.get('src_invite') == GID and s.get('invite_code') == 'ana' and s.get('invited_by') == 'Invited by @ana'
          and s.get('src_wire_sender') == SND and s.get('src_wire_promo') == PRM and s.get('first_source') == 'poster', s)
    ctx.close()

    # a time in the future: counted from now (kept, stamped again)
    ctx, pg = seeded([{'k': CODE, 'at': ago(-5)}], dict(FIRST, card=CODE, at=ago(-5)), f'{BASE}/join.html')
    ds, ft = doors(pg), touch(pg)
    check('lapse: a future time is counted from now', ds and len(ds) == 1 and fresh(ds[0].get('at')) and ft and fresh(ft.get('at'))
          and ft.get('card') == CODE, (ds, ft))
    fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
    check('lapse: a future time, kept, is sent', strip(s.get('src_doors')) == [{'k': CODE}] and s.get('src_card_code') == CODE, s)
    ctx.close()

    # a door noted again starts a fresh 60 days: through track.js (the link reopened) ...
    ctx, pg = seeded([{'k': CODE, 'at': ago(59)}], dict(FIRST, card=CODE, at=ago(59)), f'{BASE}/join.html?k={CODE}')
    ds, ft = doors(pg), touch(pg)
    check('lapse: track.js, a door noted again gets a new time, one row', ds and strip(ds) == [{'k': CODE}] and fresh(ds[0].get('at')), ds)
    check('lapse: track.js, the link reopened gives the first touch a new time', ft and fresh(ft.get('at')), ft)
    ctx.close()
    # ... and through doors.js (a card page in the app)
    ctx, pg = seeded([{'k': CODE, 'i': 'ana', 'at': ago(59)}], None, f'{BASE}/app/card.html?h=ana&k={CODE}', rpc={'public_card': CARD}, wait=1000)
    ds = doors(pg)
    check('lapse: doors.js, a door noted again gets a new time, one row', ds and strip(ds) == [{'k': CODE, 'i': 'ana'}] and fresh(ds[0].get('at')), ds)
    ctx.close()

    # doors.js drops a 61-day-old row when a new door is noted (a business page) ...
    ctx, pg = seeded([{'b': 'old', 'at': ago(61)}], None, f'{BASE}/app/business.html?h=koze', rpc={'public_business': BIZ}, wait=1000)
    check('lapse: doors.js drops a 61-day-old row', strip(doors(pg)) == [{'b': 'koze'}], doors(pg))
    check('lapse: no page errors', not ctx.errs, ctx.errs); ctx.close()
    # ... and noteJoinLink clears an old first touch's who-fields before the card page fills its own
    ctx, pg = seeded(None, dict(FULL, card='00000000-0000-4000-8000-0000000000c1', invite='bob', at=ago(61)),
                     f'{BASE}/app/card.html?h=ana&k={CODE}', rpc={'public_card': CARD}, wait=1000)
    ft = touch(pg) or {}
    check('lapse: doors.js clears an old first touch, then this visit fills it', ft.get('card') == CODE and ft.get('invite') == 'ana'
          and ft.get('event') is None and ft.get('guest_invite') is None and ft.get('wire_sender') is None and ft.get('wire_promo') is None
          and ft.get('source') == 'poster' and ft.get('landing') == '/tim/?src=poster' and fresh(ft.get('at')), ft)
    ctx.close()

    # 11. The list is full at 20: the oldest door goes and the newest is kept, through track.js and through doors.js. The
    #     form sends the twenty, newest last (new-look 121 part 4).
    full = [{'b': f'biz{n}', 'at': ago(20 - n)} for n in range(20)]
    ctx, pg = seeded(full, None, f'{BASE}/join.html?k={CODE}')
    check('full: track.js drops the oldest and keeps the newest', strip(doors(pg)) == strip(full[1:]) + [{'k': CODE}], strip(doors(pg)))
    fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
    check('full: the form sends twenty, the newest among them', strip(s.get('src_doors')) == strip(full[1:]) + [{'k': CODE}], s.get('src_doors'))
    ctx.close()
    ctx, pg = seeded(full, None, f'{BASE}/app/card.html?h=ana&k={CODE}', rpc={'public_card': CARD}, wait=1000)
    check('full: doors.js drops the oldest and keeps the newest', strip(doors(pg)) == strip(full[1:]) + [{'k': CODE, 'i': 'ana'}], strip(doors(pg)))
    ctx.close()
    ctx, pg = seeded(full, None, f'{BASE}/app/business.html?h=biz19', rpc={'public_business': dict(BIZ, handle='biz19')}, wait=1000)
    check('full: the newest noted again drops nothing', strip(doors(pg)) == strip(full) and fresh((doors(pg) or [{}])[-1].get('at')), strip(doors(pg)))
    ctx.close()

    # 12. The single credit goes to the last card, event or invite link used, whichever kind came before it
    def last_used(first, then):
        """Two join links opened one after the other, then the form: what it sends for the single credit"""
        ctx, pg = ctx_for()
        pg.goto(f'{BASE}/join.html?{first}'); pg.wait_for_timeout(300)
        pg.goto(f'{BASE}/join.html?{then}'); pg.wait_for_timeout(300)
        fill_and_send(pg); s = ctx.sent[0] if ctx.sent else {}
        ctx.close()
        return {k: v for k, v in credit(s).items() if v}, len(s.get('src_doors') or [])
    K, E = f'k={CODE}&t=abcd1234&i=ana', f'e={EID}&g={GID}'
    ANA, BOB = {'invite_code': 'ana', 'invited_by': 'Invited by @ana'}, {'invite_code': 'bob', 'invited_by': 'Invited by @bob'}
    SENT_K = dict(ANA, src_card_code=CODE, src_tag='abcd1234')
    for name, first, then, want in (
            ('a card, then an invite', K, 'i=bob', BOB),
            ('an event invite, then an invite', E, 'i=bob', BOB),
            ('an invite, then another', 'i=ana', 'i=bob', BOB),
            ('an invite, then a card', 'i=bob', K, SENT_K),
            ('an event, then a card', E, K, SENT_K)):
        got = last_used(first, then)
        check(f'last used: {name}: the last gets the credit, both are sent as doors', got == (want, 2), got)
    # an invite with no name in it is no link: the card before it keeps the credit. A long one is cut to what the database takes
    for name, i in (('empty', 'i='), ('only an @', 'i=@'), ('only a space', 'i=%20')):
        got = last_used(K, i)
        check(f'last used: a card, then an invite, {name}: the card keeps the credit', got[0] == SENT_K, got)
    got = last_used(K, 'i=@' + 'b' * 70)
    check('last used: an invite is cut to 60 and has no @', got[0].get('invite_code') == 'b' * 60 and 'src_card_code' not in got[0], got)
    # a reload or Back isn't a link used
    ctx, pg = ctx_for()
    pg.goto(f'{BASE}/join.html?i=bob'); pg.wait_for_timeout(300)
    tab = ctx.new_page(); tab.goto(f'{BASE}/join.html?{K}'); tab.wait_for_timeout(300); tab.close()
    pg.reload(); pg.wait_for_timeout(300)
    ft = touch(pg) or {}
    check('last used: an invite page reloaded after a card: the card keeps the credit', ft.get('card') == CODE and ft.get('invite') == 'ana', ft)
    # ... but a page that never opened the first time is one, though the browser calls it a reload
    pg.evaluate("localStorage.setItem('fs_doors', JSON.stringify(JSON.parse(localStorage.getItem('fs_doors')).filter(d => d.i !== 'bob')))")
    pg.reload(); pg.wait_for_timeout(300); ft = touch(pg) or {}
    check('last used: an invite page that opens only on a reload gets the credit', ft.get('invite') == 'bob' and ft.get('card') is None, ft)
    pg.evaluate("localStorage.setItem('fs_doors', '{odd')"); pg.reload(); pg.wait_for_timeout(300)
    check('last used: a door list that can\'t be read stops nothing', (touch(pg) or {}).get('invite') == 'bob', touch(pg))
    pg.evaluate("localStorage.clear()"); pg.reload(); pg.wait_for_timeout(300)
    check('last used: reloaded with nothing noted, the invite is noted', (touch(pg) or {}).get('invite') == 'bob', touch(pg))
    ctx.close()
    # doors.js does the same with an invite on its own, though no page of the app sends one today
    ctx, pg = seeded(None, dict(FIRST, card=CODE, tag='abcd1234', invite='ana', at=ago(1)), f'{BASE}/app/business.html?h=koze', rpc={'public_business': BIZ}, wait=800)
    note = lambda q: pg.evaluate("async q => { const u = [...performance.getEntriesByType('resource')].map(r => r.name).find(n => n.includes('/doors.js'));"
                                 " (await import(u)).noteJoinLink('../join.html?' + q); }", q)
    note('i=@'); ft = touch(pg) or {}
    check('last used: doors.js, an invite with no name leaves the card', ft.get('card') == CODE and ft.get('invite') == 'ana', ft)
    note('i=bob'); ft = touch(pg) or {}
    check('last used: doors.js, an invite on its own takes the credit', ft.get('invite') == 'bob' and ft.get('card') is None and ft.get('tag') is None, ft)
    ctx.close()
    # the app's pages do the same: a card page opened after an invite link and an event
    ctx, pg = seeded(None, dict(FIRST, event=EID, guest_invite=GID, invite='bob', at=ago(1)), f'{BASE}/app/card.html?h=ana&k={CODE}',
                     rpc={'public_card': CARD}, wait=1000)
    ft = touch(pg) or {}
    check('last used: doors.js, a card after an invite and an event', ft.get('card') == CODE and ft.get('invite') == 'ana'
          and ft.get('event') is None and ft.get('guest_invite') is None and ft.get('source') == 'poster', ft)
    ctx.close()
    b.close()
print('errors:', fails)
