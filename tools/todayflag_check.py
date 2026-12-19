# "Today: an event you're going to" on the Events tab (review-fixes 20).
#  - One flag per event the member RSVPed going or maybe to that starts today in the device's time zone (not the
#    event's own) and hasn't ended; no end time means it clears at the next local midnight.
#  - None for "can't go", a cancelled event, or after the end. An event they host still gets one.
#  - It shows whatever their email settings are, and reads no consent: no send_verdict / may_send call.
#  - Each flag is one link to the event: the words, then the title and start time.
# Times are built from "now" at run time, in the browser context's time zone.
# Usage: python3 tools/todayflag_check.py 390   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
WORDS = {'en': "Today: an event you're going to", 'ja': '今日：参加予定のイベント', 'es-419': 'Hoy: un evento al que vas'}
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': []}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(name)
iso = lambda d: d.astimezone(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
def eid(n): return '00000000-0000-4000-8000-%012d' % n
def ev(n, title, start, end=None, **kw):
    e = {'id': eid(n), 'host_id': 'u9', 'business_id': None, 'series_id': None, 'title': title, 'translations': {}, 'starts_at': iso(start),
         'ends_at': iso(end) if end else None, 'timezone': 'Europe/London', 'venue': 'Hall', 'city': 'London', 'cancelled': False, 'poster_path': None}
    e.update(kw); return e
def mock(events, rsvps, locale='en', prefs=None):
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
         'tables': {'profiles': [dict(me, locale=locale)], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'businesses': [],
                    'business_members': [], 'events': events, 'rsvps': [{'event_id': e, 'profile_id': 'u1', 'status': s} for e, s in rsvps],
                    'event_organizers': [], 'event_series': [], 'my_log_events': [], 'connections': []},
         'rpc': {'am_i_admin': False, 'am_i_approved': True, 'events_together': []}}
    if prefs: m['rpc']['my_email_prefs'] = prefs
    return m

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_events(m, tz='UTC'):
        ctx = b.new_context(viewport={'width': W, 'height': 900}, timezone_id=tz, locale='en')
        ctx.add_init_script('window.__MOCK=' + json.dumps(m))
        ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pe = []
        pg.on('pageerror', lambda e: pe.append(str(e)))
        pg.goto(BASE + '/app/#/events'); pg.wait_for_timeout(1500)
        return ctx, pg, pe
    def flags(pg, words=WORDS['en']):
        """(href, text) of each link that carries the flag's words."""
        return [(a['href'], a['text']) for a in pg.evaluate("w => [...document.querySelectorAll('main a')].filter(a => a.textContent.includes(w))"
                                                            ".map(a => ({ href: a.getAttribute('href'), text: a.textContent }))", words)]
    ids = lambda fl: sorted(h.split('/')[-1] for h, _ in fl)

    # 1. the main cases, in UTC
    tz = ZoneInfo('UTC'); now = datetime.now(tz).replace(second=0, microsecond=0)
    midnight = now.replace(hour=0, minute=0); tomorrow = midnight + timedelta(days=1)
    E = [ev(1, 'Going today', now, now + timedelta(hours=2)),
         ev(2, 'Maybe today', now, now + timedelta(hours=2)),
         ev(3, 'Cannot go today', now, now + timedelta(hours=2)),
         ev(4, 'Cancelled today', now, now + timedelta(hours=2), cancelled=True),
         ev(5, 'Ended today', midnight, max(midnight, now - timedelta(hours=1))),
         ev(6, 'No end today', now),
         ev(7, 'Hosted today', now, now + timedelta(hours=2), host_id='u1'),
         ev(8, 'Yesterday no end', midnight - timedelta(hours=1)),
         ev(9, 'Tomorrow', tomorrow + timedelta(minutes=5))]
    R = [(eid(1), 'going'), (eid(2), 'maybe'), (eid(3), 'not_going'), (eid(4), 'going'), (eid(5), 'going'), (eid(6), 'maybe'),
         (eid(7), 'going'), (eid(8), 'going'), (eid(9), 'going')]
    long_ago = now - timedelta(hours=13)
    if long_ago >= midnight:
        E.append(ev(10, 'Started 13 hours ago', long_ago, now + timedelta(hours=1))); R.append((eid(10), 'going'))
    else:
        print(f'note {W}: it is {now:%H:%M} UTC, too early in the day for an event that started 13 hours ago today; that case is skipped')
    ctx, pg, pe = open_events(mock(E, R))
    fl = flags(pg)
    want = sorted([eid(1), eid(2), eid(6), eid(7)] + ([eid(10)] if long_ago >= midnight else []))
    check('flags for going, maybe, no-end, hosted (and 13 hours ago) only', ids(fl) == want, fl)
    check('each flag is one link to its event', all(h == '#/event/' + h.split('/')[-1] for h, _ in fl) and len(fl) == len(set(h for h, _ in fl)), fl)
    one = next((t for h, t in fl if h.endswith(eid(1))), '')
    check('the flag reads the exact words, then the title and start time', one.strip().startswith(WORDS['en']) and 'Going today' in one
          and any(ch.isdigit() for ch in one.split('Going today')[-1]), one)
    first = pg.evaluate("w => { const a = [...document.querySelectorAll('main a')].find(a => a.textContent.includes(w)); const h2 = document.querySelector('main h2');"
                        " return !!(a && h2 && (a.compareDocumentPosition(h2) & Node.DOCUMENT_POSITION_FOLLOWING)); }", WORDS['en'])
    check('the flags sit above the lists', first)
    rpcs = [r.get('fn', '') for r in pg.evaluate('window.__rpcs || []')]
    check('no consent read on the way', not any(x in f for f in rpcs for x in ('send_verdict', 'may_send', 'consent')), rpcs)
    tap = pg.locator('main a', has_text=WORDS['en']).filter(has_text='Going today')
    if tap.count(): tap.first.click(); pg.wait_for_timeout(800)
    check('tapping the flag opens the event', pg.url.endswith('#/event/' + eid(1)), pg.url)
    check('no page errors', not pe, pe)
    ctx.close()

    # 2. the device's time zone decides "today", not the event's
    for zone in ('Asia/Tokyo', 'America/Los_Angeles'):
        tz = ZoneInfo(zone); now = datetime.now(tz).replace(second=0, microsecond=0)
        midnight = now.replace(hour=0, minute=0); tomorrow = midnight + timedelta(days=1)
        late = max(now, tomorrow - timedelta(minutes=5))
        E = [ev(21, 'Late tonight', late), ev(22, 'Just after midnight', tomorrow + timedelta(minutes=5))]
        ctx, pg, pe = open_events(mock(E, [(eid(21), 'going'), (eid(22), 'going')]), tz=zone)
        fl = flags(pg)
        check(f'{zone}: late today shows, just after midnight does not', ids(fl) == [eid(21)], fl)
        check(f'{zone}: no page errors', not pe, pe)
        ctx.close()

    # 3. all emails off and snooze on: the flag still shows
    tz = ZoneInfo('UTC'); now = datetime.now(tz).replace(second=0, microsecond=0)
    off = {'all': False, 'invites': False, 'news': False, 'snoozed_until': iso(now + timedelta(days=60)), 'senders': []}
    ctx, pg, pe = open_events(mock([ev(31, 'Quiet member', now, now + timedelta(hours=2))], [(eid(31), 'going')], prefs=off))
    check('emails off and snoozed: still flagged', ids(flags(pg)) == [eid(31)], flags(pg))
    ctx.close()

    # 4. Japanese and Spanish
    for lang in ('ja', 'es-419'):
        ctx, pg, pe = open_events(mock([ev(41, 'Lang event', now, now + timedelta(hours=2))], [(eid(41), 'going')], locale=lang))
        fl = flags(pg, WORDS[lang])
        check(f'{lang}: the flag in that language', ids(fl) == [eid(41)], pg.locator('main').inner_text()[:300])
        check(f'{lang}: no page errors', not pe, pe)
        ctx.close()
    b.close()
print('errors:', errs)   # the last line check.sh reads: errors: [] when clean
raise SystemExit(1 if errs else 0)
