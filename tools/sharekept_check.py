# A share that failed to save is saved later (review-fixes 21).
#  - Every share goes on a list in the browser (localStorage fs_unsaved_shares) before its first try, and comes off
#    once the database has it. The link is there at once either way.
#  - The next open with a connection, signed in, saves the member's own kept shares in the background; a share
#    already saved (the tag is unique: 23505) isn't saved twice; one the database refuses for good comes off;
#    one that still can't reach the database stays; another member's entries stay untouched.
#  - Opening the app never waits on it.
# The fake database's rows live in localStorage '__mock' between opens (a reload starts the stub afresh), and
# localStorage '__pre' holds what to break on the next open.
# Usage: python3 tools/sharekept_check.py   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, re
stub = open('tools/stub-supabase.js').read()
KEY = 'fs_unsaved_shares'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en',
      'interests': [], 'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
leo = {'id': '00000000-0000-4000-8000-0000000000c2', 'handle': 'leo', 'first_name': 'Leo', 'last_name': 'Park', 'roles': 'Producer', 'city': 'Tokyo', 'avatar_path': None}
LEOCODE = '00000000-0000-4000-8000-00000000c0de'
MOCK = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
        'tables': {'profiles': [me, leo], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'work_emails': [], 'businesses': [],
                   'business_members': [], 'connections': [{'id': 'k1', 'requester': 'u1', 'addressee': leo['id'], 'status': 'accepted'}]},
        'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'contact_emails': [], 'events_together': [], 'member_work': [],
                'common_connections': {'count': 0, 'people': []}, 'pass_on_card': {'card_id': 'card-leo', 'code': LEOCODE, 'handle': 'leo'}}}
INIT = ("try { window.__MOCK = JSON.parse(localStorage.getItem('__mock') || 'null') || %s; } catch (e) { window.__MOCK = %s; }"
        "window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 100 };"
        "try { (0, eval)(localStorage.getItem('__pre') || ''); } catch (e) {}") % (json.dumps(MOCK), json.dumps(MOCK))
FAIL = "window.__rpcFailIf = n => n === 'record_share';"
HANG = "window.__rpcHang = { record_share: true };"
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
tag_of = lambda u: (re.search(r'[?&]t=([a-z0-9]+)', u or '') or [None, None])[1]
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx():
        c = b.new_context(viewport={'width': 390, 'height': 900}, locale='en')
        c.add_init_script(INIT)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(c,u){window.__qr=u;return Promise.resolve()}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        return c, pg
    kept = lambda pg: pg.evaluate(f"JSON.parse(localStorage.getItem('{KEY}') || '[]')")
    rows = lambda pg: pg.evaluate("(window.__MOCK.tables.card_shares || [])")
    calls = lambda pg: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'record_share']
    main = lambda pg: pg.locator('main').inner_text() if pg.locator('main').count() else ''
    def reopen(pg, pre='', path='#/profile', wait=1500, keep=None):
        """Close and reopen the app: the fake database keeps its rows; `pre` breaks something on the new open."""
        pg.evaluate("([pre, keep]) => { localStorage.setItem('__mock', JSON.stringify(window.__MOCK)); localStorage.setItem('__pre', pre);"
                    " if (keep) localStorage.setItem('%s', JSON.stringify(keep)); }" % KEY, [pre, keep])
        pg.goto(BASE + '/app/' + path); pg.reload(); pg.wait_for_timeout(wait)
    def first_open(pre, path='#/card', wait=1200):
        c, pg = ctx()
        pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(300)
        pg.evaluate("pre => localStorage.setItem('__pre', pre)", pre)
        pg.goto(BASE + '/app/' + path); pg.reload(); pg.wait_for_timeout(wait)
        return c, pg
    entry = lambda tag, **kw: dict({'card': 'card-p', 'method': 'show', 'tag': tag, 'who': 'u1', 'at': '2026-12-19T10:00:00Z'}, **kw)

    # 0. a share that saves at once leaves nothing on the list
    c, pg = first_open('')
    tag = tag_of(pg.evaluate('window.__qr') or '')
    check('saves at once: one row, list empty', [r['tag'] for r in rows(pg)] == [tag] and kept(pg) == [], (rows(pg), kept(pg)))
    c.close()

    # 1. the save fails on every try; the link is there at once; the reopen with a connection saves it once
    c, pg = first_open(FAIL)
    qr = pg.evaluate('window.__qr') or ''; tag = tag_of(qr)
    check('fails: the card link is there at once, with its tag', tag and 'k=' in qr, qr)
    pg.wait_for_timeout(2200)
    k = kept(pg)
    check('fails: two tries, as before', len([a for a in calls(pg) if a['p_tag'] == tag]) == 2, calls(pg))
    check('fails: the share is kept in the browser', len(k) == 1 and k[0].get('tag') == tag and k[0].get('card') == 'card-p' and k[0].get('method') == 'show'
          and k[0].get('who') == 'u1' and k[0].get('at'), k)
    check('fails: nothing saved yet', not rows(pg), rows(pg))
    reopen(pg)
    r = rows(pg)
    check('fails, reopened: exactly one share, right card, method and sharer', len(r) == 1 and r[0]['tag'] == tag and r[0]['card_id'] == 'card-p'
          and r[0]['method'] == 'show' and r[0]['sharer_id'] == 'u1', r)
    check('fails, reopened: the list is empty', kept(pg) == [], kept(pg))
    check('fails, reopened: the profile shows', 'Tim Bern' in main(pg), main(pg)[:80])
    c.close()

    # 2. the first open's save hangs for ever (the app closed mid-try)
    c, pg = first_open(HANG, wait=2300)   # the code waits up to 1.5 s for its share to save, then is drawn anyway (new-look 120)
    tag = tag_of(pg.evaluate('window.__qr') or '')
    check('hangs: the code is there all the same', bool(tag))
    check('hangs: kept before the try answers', [e['tag'] for e in kept(pg)] == [tag], kept(pg))
    reopen(pg)
    r = rows(pg)
    check('hangs, reopened: saved once, list empty', len(r) == 1 and r[0]['tag'] == tag and r[0]['method'] == 'show' and kept(pg) == [], (r, kept(pg)))
    c.close()

    # 3. a share that did save, left on the list on purpose: no second row, and the list clears
    c, pg = ctx()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    pg.evaluate("window.__MOCK.tables.card_shares = [{ id: 's0', tag: 'abcd1234', card_id: 'card-p', sharer_id: 'u1', method: 'copy' }]")
    reopen(pg, keep=[entry('abcd1234', method='copy')])
    check('already saved: sent once, answered 23505', len(calls(pg)) == 1, calls(pg))
    check('already saved: no second row, list cleared', len(rows(pg)) == 1 and kept(pg) == [], (rows(pg), kept(pg)))
    c.close()

    # 4. another member's kept share is not sent and stays; 5. one the database refuses for good comes off
    c, pg = ctx()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    other, notmine = entry('other0001', who='u2'), entry('notmine01', card='card-zzz')
    reopen(pg, keep=[other, notmine])
    check("another member's: not sent", not any(a['p_tag'] == 'other0001' for a in calls(pg)), calls(pg))
    check("another member's: stays, untouched", kept(pg) == [other], kept(pg))
    check('not your card: sent, no row, off the list', any(a['p_tag'] == 'notmine01' for a in calls(pg)) and not rows(pg), (calls(pg), rows(pg)))
    c.close()

    # 6. still no connection on the reopen: the entry stays; a later reopen saves it
    c, pg = first_open(FAIL)
    tag = tag_of(pg.evaluate('window.__qr') or ''); pg.wait_for_timeout(2200)
    reopen(pg, pre=FAIL, wait=2500)
    check('still failing: the entry stays', [e['tag'] for e in kept(pg)] == [tag] and not rows(pg), (kept(pg), rows(pg)))
    reopen(pg)
    check('a later reopen saves it', len(rows(pg)) == 1 and rows(pg)[0]['tag'] == tag and kept(pg) == [], (rows(pg), kept(pg)))
    c.close()

    # 6b. the first try fails, and before the retry another member signs in in the same tab: the retry isn't made as
    #     them, and the entry stays on the list for its own member (only the first try fails: a retry as them would save,
    #     or be refused as not their card)
    SWITCH = ("window.__rpcFailIf = n => { if (n !== 'record_share' || window.__switched) return false; { window.__switched = true;"
              " setTimeout(() => { window.__authCb('SIGNED_OUT', null); const S = window.__MOCK; S.session = { user: { id: 'u2', email: 'ana@example.com' } };"
              " window.__authCb('SIGNED_IN', S.session); }, 100); } return true; };")
    c, pg = first_open(SWITCH, wait=3000)
    tag = tag_of(pg.evaluate('window.__qr') or '')
    check('another member signs in before the retry: one try only', [a['p_tag'] for a in calls(pg)] == [tag], calls(pg))
    check('another member signs in before the retry: no row under them, the entry stays', not rows(pg)
          and [(e['tag'], e['who']) for e in kept(pg)] == [(tag, 'u1')], (rows(pg), kept(pg)))
    c.close()

    # 6b2. the same while a kept share is being sent on an open: the first answer fails and another member signs in
    #      before read()'s next try. No try is made as them; u1's entry stays and saves when u1 next opens.
    # (read()'s pause is a second here, so the switch, made once the app listens for sign-ins, lands before the next try)
    FLUSH_SWITCH = ("window.__dbTiming = { tries: 3, limitMs: 400, pauseMs: 1000 };"
                    "window.__rpcFailIf = n => { if (n !== 'record_share' || window.__switched) return false; window.__switched = true;"
                    " const go = () => { if (!window.__authCb) return setTimeout(go, 20); const S = window.__MOCK; window.__authCb('SIGNED_OUT', null);"
                    " S.tables.profiles.push({ id: 'u2', handle: 'ana', first_name: 'Ana', last_name: 'Ruiz', about: {}, locale: 'en', interests: [], deleting_at: null, avatar_path: null });"
                    " S.tables.profile_private.push({ id: 'u2', channels: {}, card_shows: {} });"
                    " S.session = { user: { id: 'u2', email: 'ana@example.com' } }; window.__authCb('SIGNED_IN', S.session); }; go(); return true; };")
    c, pg = ctx()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    reopen(pg, pre=FLUSH_SWITCH, keep=[entry('flush0001')], wait=4500)
    check('switch mid-send: one try only, no row under the other member', [a['p_tag'] for a in calls(pg)] == ['flush0001'] and not rows(pg), (calls(pg), rows(pg)))
    check("switch mid-send: u1's entry stays", [(e['tag'], e['who']) for e in kept(pg)] == [('flush0001', 'u1')], kept(pg))
    pg.evaluate("window.__MOCK.session = { user: { id: 'u1', email: 'tim@example.com' } }")
    reopen(pg)
    check('switch mid-send: saves as u1 on their next open', [(r['tag'], r['sharer_id']) for r in rows(pg)] == [('flush0001', 'u1')] and kept(pg) == [], (rows(pg), kept(pg)))
    c.close()

    # 6c. an expired sign-in (401, PGRST301) on reopen: the entry stays; a later reopen with the sign-in working saves it
    c, pg = ctx()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    reopen(pg, pre="window.__rpcError = { record_share: { code: 'PGRST301', message: 'JWT expired', status: 401 } };", keep=[entry('expired01')], wait=2000)
    check('expired sign-in: sent, the entry stays', any(a['p_tag'] == 'expired01' for a in calls(pg)) and [e['tag'] for e in kept(pg)] == ['expired01'] and not rows(pg),
          (calls(pg), kept(pg)))
    reopen(pg)
    check('expired sign-in: a later reopen saves it', [r['tag'] for r in rows(pg)] == ['expired01'] and kept(pg) == [], (rows(pg), kept(pg)))
    c.close()

    # 6d. a broken entry on the list (null, a string, half an entry) doesn't stop the rest being saved and cleared
    c, pg = ctx()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    reopen(pg, keep=[None, 'junk', {'tag': 'half0001'}, entry('whole001')])
    check('broken entries: the whole one is saved, the list is empty', [r['tag'] for r in rows(pg)] == ['whole001'] and kept(pg) == [], (rows(pg), kept(pg)))
    c.close()

    # 7. a pass-on share, kept and saved the same way
    c, pg = first_open(FAIL, path='#/m/leo/card')
    c.grant_permissions(['clipboard-read', 'clipboard-write'])
    tag = tag_of(pg.evaluate('window.__qr') or '')
    pg.locator('.acts .act', has_text='Copy link').click(); pg.wait_for_timeout(2200)
    copied = tag_of(pg.evaluate('navigator.clipboard.readText()'))
    k = {e['tag']: e for e in kept(pg)}
    check('pass-on: show and copy are both kept', tag in k and copied in k and k[tag]['method'] == 'pass_show' and k[copied]['method'] == 'pass_copy'
          and k[tag]['card'] == 'card-leo', k)
    reopen(pg)
    by = {r['tag']: r for r in rows(pg)}
    check('pass-on, reopened: both saved with their methods', len(by) == 2 and by.get(tag, {}).get('method') == 'pass_show'
          and by.get(copied, {}).get('method') == 'pass_copy' and by[tag]['card_id'] == 'card-leo' and kept(pg) == [], (by, kept(pg)))
    c.close()

    # 8. kept shares and a database that never answers record_share: the page still shows, the list stays
    c, pg = ctx()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    three = [entry('slow%04d' % i) for i in range(3)]
    reopen(pg, pre=HANG, keep=three, wait=1000)
    check('never answers: the page shows', 'Tim Bern' in main(pg) and pg.locator('.loadfail, .spinner').count() == 0, main(pg)[:80])
    pg.wait_for_timeout(2000)
    check('never answers: the list stays', [e['tag'] for e in kept(pg)] == [e['tag'] for e in three], kept(pg))
    c.close()

    # 9. at most 200 kept; the oldest go
    c, pg = ctx()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(800)
    many = [entry('old%05d' % i, who='u2') for i in range(200)]
    reopen(pg, pre=FAIL, keep=many, path='#/card', wait=1200)
    tag = tag_of(pg.evaluate('window.__qr') or '')
    k = kept(pg)
    check('200 at most: the newest is kept, the oldest went', len(k) == 200 and k[-1]['tag'] == tag and k[0]['tag'] == 'old00001', (len(k), k[0]['tag'] if k else None))
    c.close()

    # 10. no localStorage (private mode, full): sharing works as before
    c, pg = first_open("Storage.prototype.setItem = function () { throw new Error('QuotaExceededError'); };")
    qr = pg.evaluate('window.__qr') or ''
    pg.wait_for_timeout(300)
    check('no storage: the link is there and the share is sent', tag_of(qr) and any(a['p_tag'] == tag_of(qr) for a in calls(pg)) and len(rows(pg)) == 1, (qr, calls(pg)))
    c.close()
    b.close()
print('errors:', errs)   # the last line check.sh reads: errors: [] when clean
raise SystemExit(1 if errs else 0)
