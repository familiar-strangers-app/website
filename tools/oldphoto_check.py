# A profile picture that is removed or replaced is really gone (review-fixes 69).
#  - replaced, and removed: the old file is taken out of storage after the save, once; a save that leaves the picture
#    alone doesn't send it and removes nothing; a save that fails removes nothing
#  - storage failing, answering an empty list with the file still there, and never answering: three tries, the save
#    stands, the profile says the old photo is still there, and Try again removes it; a photo the profile names
#    again is left alone, and the app says that and not that it's removed
#  - storage stalling: Save waits 2 seconds, not for the three tries; the note comes when it's known, and what is being typed stays
#  - an answer that got lost: the next empty list is looked up at the photo's address and counts as removed
#  - another tab changed the picture meanwhile: the one there now goes too
#  - an admin's "Remove their photo": the same, with the button still there to try again, which doesn't clear the profile twice
#  - a picture that won't load shows as none: the initials (profile, web of people), "No picture" in the form
#  - files left in a member's own folder from before go when they open Edit profile, in the background and without a word;
#    a file stays when it's the one the profile names, under an hour old by the server's time, unreadable, or in doubt
# Usage: python3 tools/oldphoto_check.py [390|1280]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import base64, datetime, json, os, sys, time
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = os.environ.get('FS_SHOTS')   # a folder: each state's picture is saved there
stub = open('tools/stub-supabase.js').read()
EN = json.load(open('docs/app/i18n/en.json'))
PNG = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+P+/HgAFhAJ/wlseKgAAAABJRU5ErkJggg==')
ME, ANA = '00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000a2'
OLD, OTHER, HERS = f'u/{ME}/old.webp', f'u/{ME}/othertab.webp', f'u/{ANA}/hers.webp'
def mock(admin):
    base = {'about': {}, 'locale': 'en', 'interests': [], 'deleting_at': None, 'card_photo': False}
    return {'session': {'user': {'id': ME, 'email': 'tim@example.com'}},
            'tables': {'profiles': [dict(base, id=ME, handle='timbern', first_name='Tim', last_name='Bern', avatar_path=OLD),
                                    dict(base, id=ANA, handle='ana', first_name='Ana', last_name='Ruiz', avatar_path=HERS)],
                       'profile_private': [], 'businesses': [], 'business_members': [], 'work_emails': [], 'connections': [], 'contact_notes': []},
            'rpc': {'am_i_admin': admin, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't'}}
HOUR = 3600
def token(at): return 'x.' + base64.urlsafe_b64encode(json.dumps({'iat': int(at)}).encode()).decode().rstrip('=') + '.x'
def file(name, hours, who=ME, **kw):
    """A file in storage, made this many hours before now"""
    return dict({'path': f'u/{who}/{name}', 'created_at': datetime.datetime.utcfromtimestamp(time.time() - hours * HOUR).isoformat() + 'Z'}, **kw)
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    state = {}
    def pictures(r):
        """The public address: the picture, or Storage's own 'not found' (HTTP 400 with statusCode 404 in the body)."""
        look = '?check=' in r.request.url
        if look: state['looks'] += 1
        if state['gone'] if look else state['broken']:
            return r.fulfill(status=400, content_type='application/json', body='{"statusCode":"404","error":"not_found","message":"Object not found"}')
        r.fulfill(status=200, content_type='image/png', body=PNG)
    def start(path, admin=False, gone=False, broken=False, limit=700, files=(), signed=None, before='', profile=True):
        """gone: what the photo's address answers when it is looked up; broken: no picture loads"""
        state.update(gone=gone, broken=broken, looks=0)
        ctx = b.new_context(viewport={'width': W, 'height': 900})
        m = mock(admin); m['files'] = list(files); m['session']['access_token'] = token(signed or time.time())
        if not profile: m['tables']['profiles'] = m['tables']['profiles'][1:]
        ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + before + '; window.__dbTiming = { limitMs: %d, pauseMs: 40 }' % limit)
        ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        ctx.route('**/storage/v1/object/public/media/**', pictures)
        pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
        pg.goto(BASE + '/app/#/' + path); pg.wait_for_timeout(900)
        return ctx, pg
    writes = lambda pg, table, op: [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table and w['op'] == op]
    removes = lambda pg: writes(pg, 'storage', 'remove')
    saved = lambda pg: writes(pg, 'profiles', 'update')
    note = lambda pg: pg.locator('.oldphoto')
    def choose(pg):
        pg.locator('.imgfield input[type=file]').first.set_input_files('/tmp/k/wide.jpg')
        pg.locator('.modal .btn', has_text=EN['media.use']).click(); pg.wait_for_timeout(300)
    def drop(pg): pg.locator('.imgfield .link', has_text=EN['common.remove']).first.click()
    def save(pg, ms=900): pg.locator('main form button[type=submit]').last.click(); pg.wait_for_timeout(ms)
    def edit(fail=None, change=drop, ms=900, **kw):
        ctx, pg = start('profile/edit', **kw)
        if fail: pg.evaluate(fail)
        change(pg); save(pg, ms)
        return ctx, pg
    gone_box = lambda pg: pg.locator('.oldphotogone', has_text=EN['profile.old_photo_gone'])
    def shot(pg, name):
        if SHOTS: pg.wait_for_timeout(150); pg.screenshot(path=f'{SHOTS}/{name}_{W}.png', full_page=True)
    def fits(pg, name): check(name + ': nothing runs off the side', pg.evaluate('document.documentElement.scrollWidth') <= W)
    flash = lambda pg, key: pg.locator('.flash', has_text=EN[key]).count() > 0

    ctx, pg = edit(change=choose)
    ops = [(w['table'], w['op']) for w in pg.evaluate('window.__writes') if w['table'] in ('storage', 'profiles')]
    check('replaced: upload, save, then the old file removed, once', ops == [('storage', 'upload'), ('profiles', 'update'), ('storage', 'remove')] and removes(pg) == [[OLD]], (ops, removes(pg)))
    check('replaced: the new picture is saved', saved(pg)[0].get('avatar_path', '').startswith(f'u/{ME}/') and saved(pg)[0]['avatar_path'] != OLD, saved(pg))
    check('replaced: back on the profile, nothing said', pg.url.endswith('#/profile') and note(pg).count() == 0, pg.url)
    ctx.close()

    ctx, pg = edit()
    check('removed: saved as none, the file removed', saved(pg)[0].get('avatar_path', 'missing') is None and removes(pg) == [[OLD]] and note(pg).count() == 0, (saved(pg), removes(pg)))
    ctx.close()

    ctx, pg = edit(change=lambda pg: pg.locator('input[name=city]').fill('Lima'))
    check('the picture left alone: not sent, nothing removed', len(saved(pg)) == 1 and 'avatar_path' not in saved(pg)[0] and removes(pg) == [], (saved(pg), removes(pg)))
    ctx.close()

    def taken(pg): drop(pg); pg.locator('input[name=handle]').fill('ana')
    ctx, pg = edit(change=taken)
    check('a save that fails: the old file stays', removes(pg) == [] and pg.url.endswith('/edit') and pg.evaluate('window.__MOCK.tables.profiles[0].avatar_path') == OLD, removes(pg))
    ctx.close()

    ctx, pg = edit('window.__upsertFail = { profile_private: 1 }')
    check('a later part of the save fails: the picture was saved, so its old file still goes', removes(pg) == [[OLD]] and pg.url.endswith('/edit'), (removes(pg), pg.url))
    ctx.close()

    for what, fail in (('storage fails', 'window.__removeFail = true'), ('storage takes nothing and says so with an empty list', 'window.__removeNone = true'),
                       ('storage never answers', "window.__hold = { 'storage remove': true }")):
        ctx, pg = edit(fail, ms=2800)
        check(what + ': three tries', removes(pg) == [[OLD]] * 3, removes(pg))
        check(what + ': the save stands and the profile says so', pg.url.endswith('#/profile') and note(pg).count() == 1 and all(EN['profile.' + k] in note(pg).inner_text() for k in ('old_photo_left', 'old_photo_body', 'old_photo_help'))
              and pg.evaluate('window.__MOCK.tables.profiles[0].avatar_path') is None, pg.url)
        check(what + ': it is inside the profile card, above the photo, and leads to Send us a message', pg.locator('.mycard > .photospot:first-child .oldphoto').count() == 1 and note(pg).locator('a[href="#/feedback"]').inner_text() == EN['nav.feedback'])
        shot(pg, 'Profile_phoneoldphoto'); fits(pg, what)
        again = note(pg).locator('button')
        check(what + ': the note is in sight', pg.evaluate("(() => { const r = document.querySelector('.oldphoto').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight; })()"))
        again.click(); pg.wait_for_timeout(2800)
        check(what + ': Try again, still failing, says so and stays', note(pg).locator('strong').inner_text() == EN['profile.old_photo_failed'] and EN['profile.old_photo_body'] in note(pg).inner_text() and pg.locator('.flash.bad').count() == 0 and again.is_enabled() and len(removes(pg)) == 6, removes(pg))
        shot(pg, 'Profile_phoneoldphoto_failed')
        state['gone'] = 'hold' in fail   # the slow tries took the file, only their answers never came
        pg.evaluate('window.__removeFail = window.__removeNone = false; window.__hold = {}')
        again.click(); pg.wait_for_timeout(500)
        check(what + ': Try again works, says it is gone, and the note goes', gone_box(pg).count() == 1 and note(pg).count() == 0 and pg.evaluate('window.__storageGone') == [OLD], removes(pg))
        check(what + ': and those words have the focus', pg.evaluate("document.activeElement.className").endswith('oldphotogone'))
        shot(pg, 'Profile_phoneoldphoto_gone')
        pg.evaluate("location.hash = '#/profile/edit'"); pg.wait_for_timeout(400); pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(400)
        check(what + ': said once', gone_box(pg).count() == 0 and note(pg).count() == 0)
        ctx.close()

    ctx, pg = edit("window.__hold = { 'storage remove': true }", ms=3200, gone=True)
    check('no answer to any try, and the photo is not at its address any more: nothing is claimed', note(pg).count() == 0 and gone_box(pg).count() == 0 and pg.locator('.flash.bad').count() == 0 and state['looks'] > 0, state); ctx.close()
    ctx, pg = start('profile/edit')
    ctx.route('**/storage/v1/object/public/media/**', lambda r: r.abort()); pg.evaluate('window.__removeFail = true'); drop(pg); save(pg, 1500)
    unsure = lambda pg: all(EN['profile.old_photo_' + k] in note(pg).inner_text() for k in ('unsure', 'unsure_body')) and EN['profile.old_photo_left'] not in note(pg).inner_text() and EN['profile.old_photo_body'] not in note(pg).inner_text()
    check('the address does not answer either: the note says it could not be checked', note(pg).count() == 1 and unsure(pg), note(pg).all_inner_texts()); shot(pg, 'Profile_phoneoldphoto_unsure'); fits(pg, 'not checked')
    note(pg).locator('button').click(); pg.wait_for_timeout(1500); check('Try again, still no answer: the same, and nothing is claimed', note(pg).count() == 1 and unsure(pg) and note(pg).locator('button').is_enabled(), note(pg).all_inner_texts())
    ctx.unroute('**/storage/v1/object/public/media/**'); ctx.route('**/storage/v1/object/public/media/**', pictures); note(pg).locator('button').click(); pg.wait_for_timeout(1500)
    check('Try again, and now it is seen still there: says that', note(pg).locator('strong').inner_text() == EN['profile.old_photo_failed'] and EN['profile.old_photo_body'] in note(pg).inner_text(), note(pg).all_inner_texts()); ctx.close()
    ctx, pg = start('profile/edit')
    ctx.route('**/storage/v1/object/public/media/**', lambda r: r.fulfill(status=503, body='busy')); pg.evaluate('window.__removeFail = true'); drop(pg); save(pg, 1500)
    check('a server in trouble at the address says nothing either way', note(pg).count() == 1 and unsure(pg), note(pg).all_inner_texts()); ctx.close()

    ctx, pg = edit("window.__hold = { 'storage remove': 1 }", ms=1800, gone=True)
    check('one slow answer: the next try removes it', len(removes(pg)) == 2 and note(pg).count() == 0 and pg.url.endswith('#/profile'), removes(pg))
    ctx.close()

    ctx, pg = edit('window.__removeLost = 1', gone=True)
    check('the answer got lost: looked up, and counted as gone', len(removes(pg)) == 2 and state['looks'] == 1 and note(pg).count() == 0, (removes(pg), state))
    ctx.close()

    ctx, pg = edit(f"window.__MOCK.tables.profiles[0].avatar_path = '{OTHER}'; window.__storageGone = ['{OLD}']", gone=True)
    check('another tab changed it first: the picture there now goes too', removes(pg) == [[OLD, OTHER]] and OTHER in pg.evaluate('window.__storageGone') and note(pg).count() == 0, removes(pg))
    ctx.close()

    ctx, pg = edit('window.__removeFail = true', ms=1200)
    n = len(removes(pg)); pg.evaluate(f"window.__removeFail = false; window.__MOCK.tables.profiles[0].avatar_path = '{OLD}'")
    note(pg).locator('button').click(); pg.wait_for_timeout(500)
    check('a picture the profile names again is left alone', len(removes(pg)) == n and note(pg).count() == 0, removes(pg))
    check('and it is not called removed', flash(pg, 'profile.old_photo_in_use') and gone_box(pg).count() == 0, pg.locator('.flash').all_inner_texts())
    ctx.close()

    # storage stalls: three tries of 1.5 s, over 4.5 s
    ctx, pg = edit("window.__hold = { 'storage remove': true }", ms=2700, limit=1500)
    check('storage stalls: on the profile 2 s after the save, with nothing claimed', pg.url.endswith('#/profile') and note(pg).count() == 0 and len(removes(pg)) < 3, (pg.url, removes(pg)))
    pg.locator('.story button').first.click(); pg.locator('textarea[name=good_at]').fill('Half a sent')
    pg.locator('textarea[name=good_at]').focus(); pg.set_viewport_size({'width': W, 'height': 420}); pg.evaluate('scrollTo(0, 9999)'); pg.wait_for_timeout(3500)
    check('storage stalls: then the note comes, and is said over the page to someone further down', note(pg).count() == 1 and flash(pg, 'profile.old_photo_left'), removes(pg))
    check('storage stalls: what was being typed is still there, and still has the focus', pg.locator('textarea[name=good_at]').input_value() == 'Half a sent' and pg.evaluate('document.activeElement.name') == 'good_at')
    ctx.close()
    ctx, pg = edit("window.__hold = { 'storage remove': true }", ms=2700, limit=1500); pg.wait_for_timeout(3500)
    check('storage stalls, the note in sight: only the note', note(pg).count() == 1 and pg.locator('.flash.bad').count() == 0); ctx.close()
    ctx, pg = edit("window.__hold = { 'storage remove': true }", ms=2700, limit=1500)
    pg.goto(BASE + '/app/#/m/ana'); pg.wait_for_timeout(3500)
    check('storage stalls, and they went elsewhere: nothing pops up there', pg.locator('.flash').count() == 0 and note(pg).count() == 0)
    pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(700)
    check('storage stalls: the note is there when they come back', note(pg).count() == 1)
    ctx.close()

    # the read of the picture there now never answers: the save goes on after 2 s, with the one this page knows
    ctx, pg = start('profile/edit')
    pg.evaluate("window.__hold = { profiles: 1 }"); drop(pg); save(pg, 2900)
    check('the read before the save stalls: saved all the same, the old file removed', removes(pg) == [[OLD]] and pg.url.endswith('#/profile'), (removes(pg), pg.url))
    ctx.close()

    clears = lambda pg: [c for c in pg.evaluate('window.__rpcs || []') if c['fn'] == 'admin_clear_photo']
    for what, fail in (('', None), ('storage fails', 'window.__removeFail = true'), ('an empty list', 'window.__removeNone = true'), ('no answer', "window.__hold = { 'storage remove': true }")):
        ctx, pg = start('m/ana', admin=True)
        if fail: pg.evaluate(fail)
        btn = pg.locator('main button.link', has_text=EN['admin.remove_photo'])
        pg.evaluate("document.querySelector('main .card').dataset.kept = '1'")
        btn.click(); pg.wait_for_timeout(2800 if fail else 900)
        check(f'admin, {what or "removed"}: the page is not drawn again, and shows the initials', pg.locator('main .card[data-kept]').count() == 1 and pg.locator('.who .avatar').inner_text() == 'AR')
        left, again = pg.locator('.nudge', has_text=EN['admin.photo_left']), pg.locator('main button.link', has_text=EN['common.try_again'])
        if not fail:
            check('admin: cleared, the file removed, said so, the button gone', len(clears(pg)) == 1 and removes(pg) == [[HERS]] and flash(pg, 'admin.photo_gone') and btn.count() + again.count() + left.count() == 0, removes(pg))
        else:
            check(f'admin, {what}: told beside the photo, not in passing too, and the button is still there', pg.locator('.flash').count() == 0 and left.count() == 1 and again.count() == 1 and len(removes(pg)) == 3, removes(pg))
            if 'hold' not in fail:
                again.click(); pg.wait_for_timeout(900)
                check(f'admin, {what}: Try again, still failing, says so in the same place', pg.locator('.flash').count() == 0 and pg.locator('.nudge').all_inner_texts() == [EN['admin.photo_failed']] and again.count() == 1, pg.locator('.nudge,.flash').all_inner_texts()); shot(pg, 'Admin_oldphoto_failed')
            shot(pg, 'Admin_oldphoto'); fits(pg, 'admin, ' + what)
            state['gone'] = 'hold' in fail
            pg.evaluate('window.__removeFail = window.__removeNone = false; window.__hold = {}')
            again.click(); pg.wait_for_timeout(900)
            check(f'admin, {what}: pressed again it goes, the profile not cleared twice', len(clears(pg)) == 1 and pg.evaluate('window.__storageGone') == [HERS] and left.count() + again.count() == 0, removes(pg))
        ctx.close()
    ctx, pg = start('m/ana', admin=True)
    ctx.route('**/storage/v1/object/public/media/**', lambda r: r.abort()); pg.evaluate('window.__removeFail = true')
    pg.locator('main button.link', has_text=EN['admin.remove_photo']).click(); pg.wait_for_timeout(1500)
    check('admin, the address does not answer: could not be checked, with Try again', pg.locator('.nudge', has_text=EN['admin.photo_unsure']).count() == 1 and pg.locator('.nudge', has_text=EN['admin.photo_left']).count() == 0
          and pg.locator('main button.link', has_text=EN['common.try_again']).count() == 1 and pg.locator('.flash').count() == 0, pg.locator('.nudge,.flash').all_inner_texts()); shot(pg, 'Admin_oldphoto_unsure'); fits(pg, 'admin, not checked'); ctx.close()
    ctx, pg = start('m/ana', admin=True)
    pg.evaluate('window.__removeFail = true')
    btn = pg.locator('main button.link', has_text=EN['admin.remove_photo']); btn.click(); pg.wait_for_timeout(900)
    n = len(removes(pg)); pg.evaluate(f"window.__removeFail = false; const T = window.__MOCK.tables; T.profiles = T.profiles.map(p => p.id === '{ANA}' ? {{ ...p, avatar_path: '{HERS}' }} : p)")   # a new row: the stub hands the page the old one itself
    pg.locator('main button.link', has_text=EN['common.try_again']).click(); pg.wait_for_timeout(600)
    check('admin: a photo the profile names again is left alone, said so, and can be removed again', len(removes(pg)) == n and flash(pg, 'admin.photo_in_use') and not flash(pg, 'admin.photo_gone') and btn.count() == 1, removes(pg))
    btn.click(); pg.wait_for_timeout(700)
    check('admin: and then it goes', len(clears(pg)) == 2 and pg.evaluate('window.__storageGone') == [HERS] and btn.count() == 0, removes(pg))
    ctx.close()
    ctx, pg = start('m/ana', admin=True)
    pg.evaluate("window.__rpcError = { admin_clear_photo: { code: 'P0001', message: 'not allowed', status: 400 } }")
    btn = pg.locator('main button.link', has_text=EN['admin.remove_photo']); btn.click(); pg.wait_for_timeout(600)
    check('admin: the profile not cleared, so the file is left alone and the button works again', removes(pg) == [] and btn.is_enabled() and flash(pg, 'common.error'), removes(pg))
    ctx.close()

    ctx, pg = start('profile', broken=True)
    check('a picture that is gone: the initials on the profile', pg.locator('.mycard .avatar').inner_text() == 'TB' and pg.locator('.mycard .avatar img').count() == 0)
    pg.goto(BASE + '/app/#/m/ana'); pg.wait_for_timeout(700)
    check('a picture that is gone: the initials on a member\'s page', pg.locator('.who .avatar').inner_text() == 'AR')
    pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(700)
    check('a picture that is gone: No picture in the form', pg.locator('.imgfield .imgprev').first.inner_text().strip() == EN['media.none'])
    web = pg.evaluate("""async path => { const { graph } = await import(document.querySelector('script[type=module][src*="app.js"]').src.replace('app.js', 'network.js'));
        const el = graph([{ id: 'a', label: 'Ana Ruiz', kind: 'person', href: '#', avatar_path: path }], [], {}); document.body.append(el);
        await new Promise(r => setTimeout(r, 600)); return [el.querySelectorAll('image').length, (el.querySelector('.ini') || {}).textContent]; }""", HERS)
    check('a picture that is gone: the initials in the web of people', web == [0, 'AR'], web)
    ctx.close()

    # ---- files left from before ----
    LEFT, LEFT2 = f'u/{ME}/left.webp', f'u/{ME}/left2.webp'
    current = file('old.webp', 50)   # what the profile names
    some = [current, file('left.webp', 40), file('left2.webp', 2), file('hers.webp', 40, who=ANA), {'path': f'b/{ME}/logo.webp', 'created_at': '2026-01-01T00:00:00Z'}]
    lists = lambda pg: pg.evaluate('window.__lists || []')
    quiet = lambda pg: pg.locator('.flash').count() == 0 and note(pg).count() == 0

    ctx, pg = start('profile/edit', files=some)
    check('left from before: gone when the form opens, in one go, and the current one stays', removes(pg) == [[LEFT, LEFT2]] and lists(pg) == [f'u/{ME}'], (removes(pg), lists(pg)))
    check('left from before: nothing said, no focus taken, no unsaved bar', quiet(pg) and pg.evaluate("document.activeElement.tagName") == 'BODY' and not pg.locator('.savebar').is_visible())
    ctx.close()

    ctx, pg = start('profile/edit', files=[current, file('new.webp', 0.5), file('left.webp', 3)])
    check('a file under an hour old stays', removes(pg) == [[LEFT]], removes(pg)); ctx.close()
    ctx, pg = start('profile/edit', files=[current, file('new.webp', 0)], before="const real = Date.now; Date.now = () => real() + 5 * 36e5")
    check('a device clock five hours fast changes nothing', removes(pg) == [], removes(pg)); ctx.close()
    ctx, pg = start('profile/edit', files=[current, file('left.webp', 1.5)], signed=time.time() - 0.9 * HOUR)
    check('an hour is counted from the sign-in\'s own time, so an older sign-in leaves more', removes(pg) == [], removes(pg)); ctx.close()
    ctx, pg = start('profile/edit', files=some, before="window.__MOCK.session.access_token = 'nonsense'")
    check('a sign-in whose time can\'t be read: nothing removed', removes(pg) == [], removes(pg)); ctx.close()
    odd = [current, file('left.webp', 40, created_at=None), file('left2.webp', 40, updated_at='soon'), file('a b.webp', 40), file('noend', 40), file('folder.x', 40, id=None),
           file('again.webp', 40, updated_at=file('x', 0.2)['created_at'])]
    ctx, pg = start('profile/edit', files=odd)
    check('a time or a name that can\'t be read, a folder, a file written over just now: left', removes(pg) == [] and lists(pg) == [f'u/{ME}'], removes(pg)); ctx.close()

    ctx, pg = start('profile/edit', files=some, before='window.__listFail = true')
    check('the list fails: nothing removed, nothing said', removes(pg) == [] and len(lists(pg)) == 3 and quiet(pg), (removes(pg), lists(pg))); ctx.close()
    # the profile answers the form's own reads, then not: changed while the list is held
    held = "window.__hold = { 'storage list': 1 }"
    for what, js in (('the profile can\'t be read', "window.__readFail = { profiles: true }"),
                     ('there is no profile row', "window.__MOCK.tables.profiles = []")):
        ctx, pg = start('profile/edit', files=some, before=held, limit=8000)
        n = len(removes(pg)); pg.evaluate(js); pg.evaluate("window.__release('storage list')"); pg.wait_for_timeout(700)
        check(what + ': nothing removed, nothing said', n == 0 and removes(pg) == [] and quiet(pg), removes(pg)); ctx.close()
    set_to = lambda path: "{ const T = window.__MOCK.tables; T.profiles = T.profiles.map(p => p.id === '%s' ? { ...p, avatar_path: '%s' } : p); }" % (ME, path)
    ctx, pg = start('profile/edit', files=some, before=held, limit=8000)
    pg.evaluate(set_to(LEFT)); pg.evaluate("window.__release('storage list')"); pg.wait_for_timeout(700)
    check('two tabs: a file another tab put on the profile after the form opened stays', removes(pg) == [[OLD, LEFT2]], removes(pg)); ctx.close()
    ctx, pg = start('profile/edit', files=some, before=held, limit=8000)
    pg.evaluate("window.__hold.profiles = 2; window.__release('storage list')"); pg.wait_for_timeout(300)   # the first of the two reads is waiting, its answer made already
    pg.evaluate(set_to(LEFT)); pg.evaluate("window.__release('profiles')"); pg.wait_for_timeout(700)
    check('two tabs: changed between the two reads, both files stay', removes(pg) == [[LEFT2]], removes(pg)); ctx.close()

    ctx, pg = start('profile/edit', files=some, before=held, limit=8000)
    pg.locator('input[name=city]').fill('Lima'); save(pg)
    check('a slow list: Save works meanwhile', len(saved(pg)) == 1 and pg.url.endswith('#/profile') and removes(pg) == [], pg.url)
    pg.evaluate("window.__release('storage list')"); pg.wait_for_timeout(500)
    check('a slow list: the files go when it answers, without a word', removes(pg) == [[LEFT, LEFT2]] and note(pg).count() == 0, removes(pg)); ctx.close()
    ctx, pg = start('profile/edit', files=some, before=held, limit=8000)
    pg.evaluate(f"window.__authCb('SIGNED_IN', {{ user: {{ id: '{ANA}' }} }})"); pg.evaluate("window.__release('storage list')"); pg.wait_for_timeout(900)
    check('somebody else signed in meanwhile: nothing removed', removes(pg) == [], removes(pg)); ctx.close()

    ctx, pg = start('profile/edit', files=some, before='window.__removeFail = 1')
    check('the removal fails: one try, nothing said', len(removes(pg)) == 1 and quiet(pg), removes(pg))
    pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(400); check('and no note on the profile', note(pg).count() == 0)
    pg.evaluate("location.hash = '#/profile/edit'"); pg.wait_for_timeout(600)
    check('the next time the form opens it goes', len(removes(pg)) == 2 and pg.evaluate('window.__storageGone') == [LEFT, LEFT2], removes(pg)); ctx.close()

    many = [current] + [file(f'm{i:03}.webp', 300 - i) for i in range(130)]
    ctx, pg = start('profile/edit', files=many)
    first = removes(pg); pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(400); pg.evaluate("location.hash = '#/profile/edit'"); pg.wait_for_timeout(600)
    check('more than one list holds: the rest go the next time', [len(r) for r in first] == [100] and [len(r) for r in removes(pg)] == [100, 30] and not any(OLD in r for r in removes(pg)), [len(r) for r in removes(pg)]); ctx.close()

    ctx, pg = start('profile/edit', files=some, profile=False)
    check('first set-up: nothing listed, nothing removed', pg.locator('form.newform').count() == 1 and lists(pg) == [] and removes(pg) == [], lists(pg)); ctx.close()
    ctx, pg = start('m/ana', admin=True, files=[file('hers-old.webp', 40, who=ANA)] + some)
    check("an admin on someone's page: nothing listed, nothing removed", lists(pg) == [] and removes(pg) == [], lists(pg))
    pg.goto(BASE + '/app/#/profile/edit'); pg.wait_for_timeout(800)
    check("an admin's own form: their own folder only", lists(pg) == [f'u/{ME}'] and removes(pg) == [[LEFT, LEFT2]], (lists(pg), removes(pg))); ctx.close()
    b.close()
print('errors:', errs)
