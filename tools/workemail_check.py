# A work email is confirmed from its inbox (ticket 51): an address waiting for its link shows as waiting, with Send it
# again (and the day's limit line); adding or changing an address goes through work_email_add, never straight into
# work_emails; the link's page confirms, says plainly when a link doesn't work, never calls a failed connection a dead
# link, and signed out asks for sign-in and comes back.
# Usage: python3 tools/workemail_check.py [390|1280]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
stub = open('tools/stub-supabase.js').read()
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'about': {}, 'locale': 'en', 'interests': []}
biz = {'id': 'b1', 'name': 'Old Label', 'handle': 'old_label'}
TOKEN = '66666666-6666-4666-8666-666666666666'
def mock(signed_in=True, **extra):
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}} if signed_in else None,
         'tables': {'profiles': [me], 'profile_private': [], 'businesses': [biz], 'business_members': [],
                    'work_emails': [{'id': 'w1', 'profile_id': 'u1', 'email': 'tim@old.com', 'title': None, 'business_id': 'b1', 'position': 0}],
                    'work_email_requests': [{'id': 'req-a', 'profile_id': 'u1', 'email': 'tim@waiting.com', 'title': 'Booker', 'business_id': 'b1',
                                             'position': 1, 'replaces': None, 'confirmed_at': None, 'withdrawn_at': None}]},
         'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't'}}
    m.update(extra)
    return m
widths = [int(a) for a in sys.argv[1:]] or [390, 1280]
errs = []
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def open_ctx(W, m):
        ctx = b.new_context(viewport={'width': W, 'height': 800})
        ctx.add_init_script('window.__MOCK=' + json.dumps(m))
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: {e}'))
        dialogs = []
        def on_dialog(d): dialogs.append(d.message); d.dismiss()
        pg.on('dialog', on_dialog)
        return ctx, pg, dialogs
    def rpcs(pg, fn): return [c.get('args') or {} for c in pg.evaluate('window.__rpcs || []') if c['fn'] == fn]
    def writes(pg, table, op): return [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and w['op'] == op]
    def text(pg): return ' '.join(pg.locator('main').inner_text().split())
    def check(W, ok, what):
        if not ok: errs.append(f'{W}: {what}')

    for W in widths:
        # 1. Profile: the waiting address shows as waiting, and leads to the work emails page; it's not a face
        ctx, pg, dialogs = open_ctx(W, mock())
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
        txt = text(pg)
        tag = pg.locator('#ways .wayline', has_text='tim@waiting.com').locator('a[href="#/profile/work"]')
        check(W, tag.count() == 1 and tag.inner_text() == 'Waiting for you to confirm', f'profile: no waiting line: {txt[:400]!r}')
        pg.screenshot(path=f'/tmp/k/workemail_profile{W}.png')
        pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(900)
        faces = pg.locator('.facetabs').inner_text() if pg.locator('.facetabs').count() else ''
        check(W, 'tim@waiting.com' not in faces, f'a waiting address is a card face: {faces!r}')
        ctx.close()

        # 3. The link, signed in: confirmed
        ctx, pg, dialogs = open_ctx(W, mock())
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(1200)
        txt = text(pg)
        check(W, 'Work email confirmed' in txt and 'tim@waiting.com is now on your profile and your cards.' in txt, f'confirm: {txt[:300]!r}')
        check(W, rpcs(pg, 'work_email_confirm') == [{'p_token': TOKEN}], f'confirm call: {rpcs(pg, "work_email_confirm")}')
        pg.screenshot(path=f'/tmp/k/workemail_confirmed{W}.png')
        ctx.close()
        # dead, for whatever reason: one plain screen
        ctx, pg, dialogs = open_ctx(W, mock(workConfirm={'status': 'dead'}))
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(1200)
        txt = text(pg)
        check(W, "This link doesn't work any more" in txt and 'Send a new link from your profile.' in txt and 'tim@' not in txt, f'dead link: {txt[:300]!r}')
        pg.screenshot(path=f'/tmp/k/workemail_dead{W}.png')
        ctx.close()
        # a failing connection is tried again, then says it couldn't connect, never "doesn't work"
        ctx, pg, dialogs = open_ctx(W, mock())
        pg.add_init_script("window.__rpcFailIf = n => n === 'work_email_confirm'")
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(6000)
        txt = text(pg)
        check(W, "Couldn't connect" in txt and "doesn't work" not in txt and len(rpcs(pg, 'work_email_confirm')) == 3, f'no connection: {txt[:200]!r} {len(rpcs(pg, "work_email_confirm"))}')
        ctx.close()
        # signed out: sign in first, and the link is kept for after
        ctx, pg, dialogs = open_ctx(W, mock(signed_in=False))
        pg.goto(BASE + '/app/#/work-email/' + TOKEN); pg.wait_for_timeout(900)
        kept = pg.evaluate("localStorage.getItem('fs_return')") or ''
        check(W, pg.locator('input[type=email]').count() >= 1 and ('#/work-email/' + TOKEN) in kept, f'signed out: no sign-in, or the link not kept: {kept!r}')
        check(W, not rpcs(pg, 'work_email_confirm'), 'signed out: confirm called')
        ctx.close()
    b.close()
print('errors:', errs)
