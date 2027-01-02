# Sounds and the speaker (new-look 104 part 3), against a pretend audio player that writes down what it's asked to play:
#  - Settings has "Sounds": the switch, and three kinds each with "Hear it". The speaker is at the top of every menu, and is
#    the same setting: either one moves the other, and what's stored is the member's own, read again when the app opens.
#  - Off to start with. On: turning it on, a Save and a Done that worked each play one. A save that failed, a switch,
#    moving about, and a Save in another pop-up play nothing. Each kind plays a different one each time.
#  - "Hear it" plays its own kind with sound on or off. Motion turned off changes nothing: it is about movement, not sound.
#  - A browser with no audio, or that refuses it or never answers: silent, no errors, and saves go through.
#  - Nothing is made before the first press. Signed out, on hold and on a card's or event's own page: no speaker.
#  - Every sound is drawn by the browser's own audio, and isn't silence.
# python3 tools/sounds_check.py [width]     SHOTS=<folder> keeps a picture of each state
from chrome import CHROME, BASE
from datetime import datetime, timedelta
from fake_audio import FAKE, ON
from playwright.sync_api import sync_playwright
import json, os, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = size < 900
stub = open('tools/stub-supabase.js').read()
SHOTS = os.environ.get('SHOTS')
W = {k: json.load(open(f'docs/app/i18n/{k}.json')) for k in ('en', 'ja', 'es-419')}
NOT_SAVED = W['en']['settings.not_saved']
BIZ = '00000000-0000-4000-8000-0000000000b1'
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {},
      'locale': 'en', 'interests': [], 'searchable': False, 'find_level': 'exact', 'find_by_handle': True, 'find_by_email': False,
      'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def mock(tables=None, rpc=None, **kw):
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
         'tables': {'profiles': [dict(me)], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}], 'work_emails': [],
                    'businesses': [{'id': BIZ, 'handle': 'koze', 'name': 'Koze Music', 'links': []}],
                    'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': 'admin'}], **(tables or {})},
         'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't', **(rpc or {})}}
    m.update(kw)
    return m
# The browser's own audio, drawn to a buffer instead of a speaker
REAL = """window.AudioContext = class extends OfflineAudioContext { constructor() { super(1, 44100 * 3, 44100); window.__ac = this; }
  get state() { return 'running'; } resume() { return Promise.resolve(); } suspend() { return Promise.resolve(); } draw() { return super.startRendering(); } };"""
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + f'{size}: ' + name + ('' if ok else '  ' + str(detail)[:600]))
    if not ok: errs.append(f'{size}: ' + name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, audio='ok', path='/app/#/settings', init=FAKE, still=False, store=None):
        c = b.new_context(viewport={'width': size, 'height': 900}, locale='en', reduced_motion='reduce' if still else 'no-preference')
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.__audio=' + json.dumps(audio) + ';' + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        pg.goto(BASE + path); pg.wait_for_timeout(1000)
        return c, pg
    def shot(pg, name, full=True):
        if SHOTS: pg.screenshot(path=f'{SHOTS}/{name}-{size}.png', full_page=full)
    played = lambda pg: pg.evaluate('window.__played')
    n = lambda pg: len(played(pg))
    saves = lambda pg: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'my_sounds_save']
    def menu(pg):
        if PHONE and not pg.evaluate("document.body.classList.contains('drawer')"): pg.locator('button.menu').first.click(); pg.wait_for_timeout(300)
    def shut(pg):
        if PHONE and pg.evaluate("document.body.classList.contains('drawer')"): pg.locator('#side .side-close').click(); pg.wait_for_timeout(300)
    speaker = lambda pg: pg.locator('#side .speaker:visible')
    name = lambda pg: (menu(pg), speaker(pg).get_attribute('aria-label'))[1]
    def press(pg): menu(pg); speaker(pg).click(); pg.wait_for_timeout(300)
    row = lambda pg: pg.locator('main .soundctl .switchrow')
    sw = lambda pg: row(pg).locator('input')
    kind = lambda pg: pg.evaluate("[...document.querySelectorAll('main .soundctl input[type=radio]')].filter(r => r.checked).map(r => r.value)")
    hearit = lambda pg, i: (shut(pg), pg.locator('main .soundkind .btn').nth(i).click(), pg.wait_for_timeout(200))
    go = lambda pg, to: (pg.evaluate("to => { location.hash = to; }", to), pg.wait_for_timeout(900))

    towns = iter(range(1000))
    def edit(pg):   # your name and photo, with something changed: its Save
        go(pg, '#/profile/name'); save = pg.locator('main form button[type=submit]:visible', has_text='Save').first
        save.wait_for(timeout=5000); pg.locator('main input[name=city]').fill(('Lima', 'Tokyo')[next(towns) % 2]); pg.keyboard.press('Escape'); return save

    # 1. the block in Settings, as drawn, and the speaker: off, Jazzy picked
    c, pg = ctx_for(mock())
    block = pg.locator('main .soundctl')
    check('Settings has Sounds, the switch and its line, and the three kinds with theirs',
          pg.locator('main h2', has_text='Sounds').count() == 1 and block.inner_text().split('\n') and
          [x for x in block.inner_text().split('\n') if x.strip()] == ['Play sounds', 'A bit of sonic colour when you press Done or Save. Same as the speaker control in the menu.', 'WHAT KIND',
           '80s', 'Sccchrreeeep Baaowww', 'Hear it', 'Jazzy', 'Beediddle-dibop doo bap', 'Hear it', 'Funky', 'Chika-waka-Chika-waka', 'Hear it'] or
          [x.lower() for x in block.inner_text().split('\n') if x.strip()][2] == 'what kind' and block.inner_text().count('Hear it') == 3, block.inner_text())
    check('off, with Jazzy picked', not sw(pg).is_checked() and kind(pg) == ['jazzy'], kind(pg))
    check('the buttons say which kind', [x.get_attribute('aria-label') for x in pg.locator('main .soundkind .btn').all()] == ['Hear 80s', 'Hear Jazzy', 'Hear Funky'])
    check('nothing is made before the first press', pg.evaluate('window.__made') == 0 and n(pg) == 0)
    check('it fits its column', pg.evaluate("document.documentElement.scrollWidth <= innerWidth && [...document.querySelectorAll('main .soundkind')].every(r => r.scrollWidth <= r.clientWidth + 1)"))
    shot(pg, 'settings-sounds-off')
    check('the speaker says what it does', name(pg) == 'Turn sound on' and speaker(pg).count() == 1 and speaker(pg).get_attribute('title') == 'Sound is off', name(pg))
    box = speaker(pg).bounding_box(); side = pg.locator('#side').bounding_box(); app = pg.locator('#side .side-top .dymo').bounding_box()
    check('... and is at the right of the app\'s name, at the drawn size', round(box['width']) == round(box['height']) == (40 if PHONE else 32) and box['x'] >= app['x'] + app['width'] and
          abs((box['y'] + box['height'] / 2) - (app['y'] + app['height'] / 2)) < 6 and box['x'] + box['width'] <= side['x'] + side['width'], (box, app, side))
    shot(pg, 'menu-sound-off', False)
    # Hear it, with sound off: its own kind, and a different one each time
    for i, k in enumerate(('80s', 'Jazzy', 'Funky')):
        at = n(pg); [hearit(pg, i) for _ in range(3)]
        got = [' '.join(x) for x in played(pg)[at:]]
        check(f'Hear it plays {k} once a press with sound off, and never the same twice running', len(got) == 3 and all(got) and got[0] != got[1] != got[2], got)
    check('... and changes nothing', not saves(pg) and not sw(pg).is_checked() and kind(pg) == ['jazzy'], saves(pg))
    # a save with sound off is silent
    at = n(pg); edit(pg).click(); pg.wait_for_timeout(900)
    check('a save with sound off plays nothing', n(pg) == at and pg.evaluate("(window.__writes || []).some(w => w.table === 'profiles')"), played(pg)[at:])

    # 2. on, from the speaker: one flourish, the switch follows, and it's kept
    go(pg, '#/settings'); at = n(pg); press(pg)
    check('the speaker turns sound on and plays one', name(pg) == 'Turn sound off' and n(pg) == at + 1 and saves(pg)[-1:] == [{'p_on': True, 'p_kind': None}], (name(pg), n(pg) - at, saves(pg)))
    check('... and the switch in Settings follows', sw(pg).is_checked())
    check('... drawn on, its waves pink', pg.evaluate("getComputedStyle(document.querySelector('#side .side-top .speaker .waves')).stroke") == 'rgb(190, 24, 93)')
    shot(pg, 'menu-sound-on', False)
    shut(pg); shot(pg, 'settings-sounds-on')
    at = n(pg); pg.locator('main .soundkind label.ch').nth(2).click(); pg.wait_for_timeout(400)
    check('picking a kind saves it and only it, and plays nothing by itself', kind(pg) == ['funky'] and saves(pg)[-1] == {'p_on': None, 'p_kind': 'funky'} and n(pg) == at, (saves(pg), n(pg) - at))
    pg.locator('main label.switchrow', has_text='Accept requests').click(); pg.wait_for_timeout(400)
    check('a switch that says Saved plays nothing', n(pg) == at and pg.locator('.flash', has_text='Saved').count() > 0, played(pg)[at:])
    # Save: one, of the picked kind, and different each time
    got = []
    for _ in range(2):
        at = n(pg); edit(pg).click(); pg.wait_for_timeout(900); got.append([' '.join(x) for x in played(pg)[at:]])
    check('a Save that worked plays one, funky, and the next plays the other', [len(x) for x in got] == [1, 1] and got[0] != got[1] and all('noise' in x[0] or 'sawtooth:7' in x[0] for x in got), got)
    at = n(pg); s = edit(pg); pg.evaluate('window.__tableFail = { profiles: 5 }'); s.click(); pg.wait_for_timeout(1500)
    check('a Save that failed plays nothing', n(pg) == at and pg.locator('main form .notsaved:visible').count() == 1, played(pg)[at:])
    pg.evaluate('window.__tableFail = {}'); s.click(); pg.wait_for_timeout(900)
    check('... and one once it works', n(pg) == at + 1, n(pg) - at)
    at = n(pg); go(pg, '#/events'); go(pg, '#/me'); go(pg, '#/settings')
    check('moving about plays nothing', n(pg) == at)
    # the change-email pop-up: Save there plays as it closes
    pg.locator('main button', has_text='Change').first.click() if pg.locator('dialog[open]').count() == 0 and pg.locator('main button', has_text='Change').count() else None
    pg.wait_for_timeout(300)
    if pg.locator('dialog.emaildlg[open]').count():
        at = n(pg); pg.locator('dialog.emaildlg input').fill('new@example.com'); pg.locator('dialog.emaildlg').get_by_role('button', name='Save', exact=True).click(); pg.wait_for_timeout(500)
        check('a Save in a pop-up plays one', n(pg) == at + 1, n(pg) - at)
        if pg.locator('dialog[open]').count(): pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    else: check('the change-email pop-up opened', False, pg.locator('main button').all_inner_texts())
    # off, from Settings
    go(pg, '#/settings'); at = n(pg); row(pg).click(); pg.wait_for_timeout(400)
    check('the switch turns it off, silently, and the speaker follows', not sw(pg).is_checked() and name(pg) == 'Turn sound on' and n(pg) == at and saves(pg)[-1] == {'p_on': False, 'p_kind': None}, (saves(pg), n(pg) - at))
    shut(pg); row(pg).click(); pg.wait_for_timeout(400)
    check('... and on again, with one', n(pg) == at + 1 and name(pg) == 'Turn sound off')
    c.close()

    # 3. Done and Save in pop-ups, and the forms with no message of their own (an inbox's Done, a report's Mark as done and a
    # business's note: their own tests, bizinbox_check, adminreports_check and biznotes_check)
    c, pg = ctx_for(mock(sounds={'u1': {'on': True, 'kind': '80s'}}), path='/app/#/events')
    check('what was stored is there when the app opens', name(pg) == 'Turn sound off'); shut(pg)
    dlg = """async o => { const url = performance.getEntriesByType('resource').map(r => r.name).find(n => /app\\/lib\\.js/.test(n)); const { appDialog, h } = await import(url);
      window.__dlg = appDialog({ title: 'x', body: h('p', { text: 'x' }), ok: o.ok, submit: o.say === undefined ? undefined : async () => o.say }); }"""
    for ok, say, want in (('Done', None, 1), ('Save', True, 1), ('Save', 'common.error', 0), ('Block', True, 0)):
        at = n(pg); pg.evaluate(dlg, {'ok': ok, **({} if say is None else {'say': say})}); pg.wait_for_timeout(200)
        pg.locator('dialog.appdialog').get_by_role('button', name=ok, exact=True).click(); pg.wait_for_timeout(400)
        check(f'a pop-up\'s {ok} ({say}) plays {want}', n(pg) == at + want, n(pg) - at)
        if pg.locator('dialog[open]').count(): pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    at = n(pg); pg.evaluate(dlg, {'ok': 'Done'}); pg.wait_for_timeout(200); pg.locator('dialog.appdialog').get_by_role('button', name='Cancel', exact=True).click(); pg.wait_for_timeout(300)
    check('Cancel plays nothing', n(pg) == at)
    # something you went to: its Save opens its page
    at = n(pg); pg.get_by_role('button', name='Add something you went to').click(); f = pg.locator('main .newpanel form:visible'); f.locator('input').first.fill('A night out')
    f.get_by_role('button', name='Save', exact=True).click(); pg.wait_for_timeout(700)
    check('Save on something you went to plays one', n(pg) == at + 1 and '#/log/' in pg.url, (n(pg) - at, pg.url))
    # a save that asks something in its own pop-up plays once, at the end
    at = n(pg)
    pg.evaluate("""() => { const f = document.createElement('form'); f.id = 'zz'; f.innerHTML = '<button type="button">Save</button><button type="button" aria-pressed="false">Save</button>'; document.querySelector('main').append(f); }""")
    pg.locator('#zz button').first.click(); pg.evaluate(dlg, {'ok': 'OK', 'say': True}); pg.wait_for_timeout(200)
    pg.locator('dialog.appdialog').get_by_role('button', name='OK', exact=True).click(); pg.wait_for_timeout(300); mid = n(pg)
    pg.evaluate("document.getElementById('zz').dispatchEvent(new Event('saved'))"); pg.wait_for_timeout(200)
    check('a save that asks something first plays once, when it has saved', mid == at and n(pg) == at + 1, (mid - at, n(pg) - at))
    pg.evaluate("document.getElementById('zz').dispatchEvent(new Event('saved'))"); pg.wait_for_timeout(200)
    check('... and a second word of it plays nothing', n(pg) == at + 1)
    pg.locator('#zz button').nth(1).click(); pg.evaluate("document.getElementById('zz').dispatchEvent(new Event('saved'))"); pg.wait_for_timeout(200)
    check('a bookmark called Save plays nothing', n(pg) == at + 1)
    c.close()

    # 4. a save that fails, a stalled one, and a double press
    for where in ('speaker', 'switch'):
        c, pg = ctx_for(mock())
        pg.evaluate("window.__rpcFailIf = name => name === 'my_sounds_save'")
        press(pg) if where == 'speaker' else (row(pg).click(), pg.wait_for_timeout(400))
        said = pg.locator('.notsaved:visible')
        check(f'{where}: a failed save leaves it off, says so there, and is silent', said.count() == 1 and said.inner_text() == NOT_SAVED and said.get_attribute('role') == 'alert' and not sw(pg).is_checked() and n(pg) == 0 and pg.locator('.flash.bad').count() == 0,
              (said.all_inner_texts(), n(pg)))
        shot(pg, f'{"menu" if where == "speaker" else "settings"}-sound-not-saved', where == 'switch')
        check(f'{where}: ... with the other the same', name(pg) == 'Turn sound on')
        pg.evaluate('window.__rpcFailIf = null'); press(pg) if where == 'speaker' else (shut(pg), row(pg).click(), pg.wait_for_timeout(400))
        check(f'{where}: ... and works the next time, the words gone', pg.locator('.notsaved').count() == 0 and sw(pg).is_checked() and n(pg) == 1, n(pg))
        c.close()
    c, pg = ctx_for(mock()); menu(pg); speaker(pg).dblclick(); pg.wait_for_timeout(500)
    check('two quick presses don\'t leave the speaker and the switch apart', sw(pg).is_checked() == (name(pg) == 'Turn sound off'), (saves(pg), name(pg)))
    c.close()
    # 4b. the answer comes after they've gone on: a save that failed is still said, by the ordinary message, once, and to
    # nobody but whoever pressed. Someone else signed in by then is told nothing, of a save that worked either
    ORDINARY = W['en']['common.error']
    ANA = {**me, 'id': 'u2', 'handle': 'ana', 'first_name': 'Ana'}
    TO_ANA = "() => { const S = window.__MOCK; S.session = { user: { id: 'u2', email: 'ana@example.com' } }; window.__authCb('SIGNED_IN', S.session); }"
    PRESS = {'speaker': lambda pg: (menu(pg), speaker(pg).click()), 'switch': lambda pg: row(pg).click(), 'kind': lambda pg: pg.locator('main .soundkind label.ch').nth(2).click()}
    flashes = lambda pg: pg.locator('.flash').all_inner_texts()
    def late(where, then, works):
        c, pg = ctx_for(mock(tables={'profiles': [dict(me), dict(ANA)]}))
        if not works: pg.evaluate('window.__MOCK.rpc.my_sounds_save = false')
        pg.evaluate('window.__rpcSlow = { my_sounds_save: 1500 }'); PRESS[where](pg); pg.wait_for_timeout(100); then(pg)
        pg.wait_for_timeout(2300); return c, pg
    for where in PRESS:
        c, pg = late(where, lambda pg: pg.evaluate("location.hash = '#/events'"), False)
        check(f'{where}: gone to another page, a failed save is said once', flashes(pg) == [ORDINARY] and pg.locator('.notsaved').count() == 0 and n(pg) == 0 and '#/events' in pg.url, (flashes(pg), pg.url)); c.close()
        for works in (False, True):
            c, pg = late(where, lambda pg: pg.evaluate(TO_ANA), works)
            check(f'{where}: someone else signed in meanwhile hears nothing of a save that {"worked" if works else "failed"}', flashes(pg) == [] and pg.locator('.notsaved').count() == 0 and n(pg) == 0 and name(pg) == 'Turn sound on', (flashes(pg), n(pg), name(pg))); c.close()
    if PHONE:
        c, pg = late('speaker', shut, False)
        check('speaker: the menu shut, a failed save is said on the page', flashes(pg) == [ORDINARY] and n(pg) == 0, flashes(pg)); c.close()

    # ... nor does a Save pressed by one member play for the next, whose sound is on
    c, pg = ctx_for(mock(tables={'profiles': [dict(me), dict(ANA)]}, sounds={'u1': ON, 'u2': ON}))
    pg.evaluate("() => { const f = document.createElement('form'); f.id = 'zz'; f.innerHTML = '<button type=\"button\">Save</button>'; document.body.append(f); }")
    pg.locator('#zz button').evaluate('b => b.click()'); pg.evaluate("window.__authCb('SIGNED_OUT', null)"); pg.evaluate(TO_ANA); pg.wait_for_timeout(1500); on = name(pg)
    pg.evaluate("document.getElementById('zz').dispatchEvent(new Event('saved'))"); pg.wait_for_timeout(300)
    check('a Save answered after someone else signed in is silent, with their sound on', on == 'Turn sound off' and n(pg) == 0, (on, n(pg))); c.close()

    # a failed or empty read: off, and the app works
    for what, extra in (('fails', "window.__rpcFailIf = name => name === 'my_sounds';"), ('says nothing', '')):
        m = mock(sounds={'u1': {'on': True, 'kind': '80s'}}, rpc={'my_sounds': []} if not extra else {})
        c, pg = ctx_for(m, init=extra + FAKE); pg.wait_for_timeout(200)
        at = n(pg); edit(pg).click(); pg.wait_for_timeout(900)
        check(f'the read {what}: off, no message, and a save works in silence', name(pg) == 'Turn sound on' and n(pg) == at == 0 and pg.locator('.flash.bad').count() == 0 and pg.evaluate("(window.__writes || []).some(w => w.table === 'profiles')"), name(pg))
        c.close()

    # 5. another member's setting isn't yours
    c, pg = ctx_for(mock(sounds={'someone-else': {'on': True, 'kind': 'funky'}}))
    check('someone else\'s is theirs', name(pg) == 'Turn sound on' and kind(pg) == ['jazzy'])
    check('nothing is kept in the browser', not pg.evaluate("Object.keys(localStorage).concat(Object.keys(sessionStorage)).filter(k => /sound/i.test(k))"))
    c.close()

    # 6. motion turned off is about movement: the sounds play all the same
    c, pg = ctx_for(mock(), still=True)
    press(pg); shut(pg); edit(pg).click(); pg.wait_for_timeout(900)
    check('with motion turned off, turning it on and a Save each play one', n(pg) == 2 and name(pg) == 'Turn sound off', played(pg))
    go(pg, '#/settings'); hearit(pg, 1)
    check('... and Hear it plays', n(pg) == 3); c.close()

    # 7. audio that isn't there, throws, refuses, stays asleep or never answers
    for audio in ('none', 'throws', 'refuses', 'stays', 'stalls'):
        c, pg = ctx_for(mock(), audio=audio)
        hearit(pg, 0); press(pg); on = name(pg); shut(pg); edit(pg).click(); pg.wait_for_timeout(900)
        check(f'audio {audio}: silent, the setting saves and so does the form', n(pg) == 0 and on == 'Turn sound off' and pg.evaluate("(window.__writes || []).some(w => w.table === 'profiles')") and pg.locator('.flash.bad').count() == 0, (on, n(pg)))
        c.close()

    # 8. in every menu: a business's and the app's admin's, one speaker each
    for who, path, m in (('a business', '/app/#/b/koze/manage', mock()), ('an admin', '/app/#/admin', mock(rpc={'am_i_admin': True}))):
        c, pg = ctx_for(m, path=path)
        check(f'{who}: one speaker, and it works', name(pg) == 'Turn sound on' and speaker(pg).count() == 1, speaker(pg).count())
        shot(pg, f'menu-{"business" if who == "a business" else "admin"}', False)
        sb, bb = speaker(pg).bounding_box(), pg.locator('#side').bounding_box()
        check(f'{who}: ... inside the menu, at its right', sb['x'] > bb['x'] + bb['width'] / 2 and sb['x'] + sb['width'] <= bb['x'] + bb['width'], (sb, bb))
        press(pg); check(f'{who}: ... on', name(pg) == 'Turn sound off' and n(pg) == 1); c.close()

    # 9. no speaker: signed out, on hold, and the pages outside the app
    for what, m, path in (('signed out', mock(session=None), '/app/'), ('on hold', mock(onHold=True), '/app/#/settings'), ('a card page', mock(session=None), '/app/card.html?h=timbern&k=00000000-0000-4000-8000-00000000c0de'),
                          ('an event page', mock(session=None), '/app/event.html?id=00000000-0000-4000-8000-0000000000f1')):
        c, pg = ctx_for(m, path=path); pg.mouse.click(5, 5); pg.wait_for_timeout(100)
        check(f'{what}: no speaker and no sound', pg.locator('.speaker').count() == 0 and pg.evaluate('window.__made') == 0 and pg.locator('body').inner_text().strip() != '')
        c.close()

    # 9b. the Save pinned at the top once a form has changes: one, on every form that has it, once that save has worked. A
    # form's own Create or Post stays silent
    DAY = (datetime.now() + timedelta(days=30)).strftime('%Y-%m-%d')
    BD, SER, EV = (f'00000000-0000-4000-8000-0000000000{x}' for x in ('d1', 'd2', 'd3'))
    BOARD = {'id': BD, 'name': 'Sync rights', 'description': '', 'visibility': 'public', 'rights_note': False, 'member': True, 'moderator': True, 'tags': [], 'members': 3, 'posts': [], 'business': None}
    OF = '00000000-0000-4000-8000-0000000000d4'
    forms = lambda: mock(sounds={'u1': ON}, tables={
        'events': [{'id': EV, 'host_id': 'u1', 'business_id': BIZ, 'title': 'Supper', 'translations': {}, 'starts_at': DAY + 'T08:00:00+00:00', 'ends_at': None, 'timezone': 'UTC', 'visibility': 'members', 'links': [], 'partners': [], 'cancelled': False, 'rev': 1}],
        'event_series': [{'id': SER, 'business_id': BIZ, 'host_id': 'u1', 'title': 'Weekly', 'starts_on': DAY, 'start_time': '08:00:00', 'duration_minutes': 120, 'every_weeks': 1, 'links': [], 'visibility': 'members', 'timezone': 'UTC', 'partners': [], 'look': {}, 'rev': 1}],
        'offline_contacts': [{'id': OF, 'name': 'Ray Cole', 'links': []}], 'event_organizers': [], 'event_invites': [], 'rsvps': [], 'series_regulars': [], 'conversations': [], 'conversation_links': []},
        rpc={'can_i_manage_event': True, 'board_view': BOARD, 'board_create': BD, 'board_update': True, 'board_post_create': 'p1', 'my_boards': {'mine': [], 'other': []}})
    src = open('tools/wireeditor_check.py').read(); wns = {}; exec(src.split('errs = []')[0] + src[src.index('def mk('):src.index('with sync_playwright')], wns)
    def promo():
        m = wns['mk'](); m['sounds'] = {m['session']['user']['id']: ON}; return m
    # what, address, its mock, its own button when it isn't a Save, and what makes its save fail
    TABLE, CALL = (lambda t: f"window.__refuse = {{ {t}: true }}"), (lambda f: f"window.__rpcFailIf = n => n === '{f}'")
    PINNED = [('a new board', '#/boards/new', forms, W['en']['boards.create'], CALL('board_create')), ('a board', f'#/boards/{BD}/edit', forms, None, CALL('board_update')),
              ('a new post', f'#/boards/{BD}/new', forms, W['en']['boards.post'], CALL('board_post_create')), ('a new event', '#/b/koze/new-event', forms, W['en']['events.create'], TABLE('events')),
              ('a new repeating event', '#/b/koze/new-event', forms, W['en']['events.create'], TABLE('event_series')), ('an event', f'#/event/{EV}/edit', forms, None, TABLE('events')),
              ('a series', f'#/series/{SER}', forms, None, TABLE('event_series')), ('a new contact', '#/person/new', forms, None, TABLE('offline_contacts')),
              ('a contact', f'#/person/{OF}', forms, None, TABLE('offline_contacts')), ('a business', '#/b/koze/edit', forms, None, TABLE('businesses')),
              ('a promo', '#/wire/edit/' + wns['P1'], promo, None, CALL('wire_promo_save'))]
    def filled(what, path, m):
        c, pg = ctx_for(m, path='/app/' + path); f = pg.locator('main form[data-guard]')
        if f.count() != 1: check(f'{what}: the form opened', False, pg.locator('main').inner_text()); return c, pg, None
        for x in f.locator('input:visible, textarea:visible').all():
            if x.get_attribute('required') is not None and not x.input_value(): x.fill(DAY + 'T19:00' if x.get_attribute('type') == 'datetime-local' else DAY if x.get_attribute('type') == 'date' else 'Something')
        if 'repeating' in what:
            f.locator('select').filter(has=pg.locator('option[value="1"]')).first.select_option('1')
        f.evaluate("f => f.dispatchEvent(new Event('input', { bubbles: true }))"); pg.wait_for_timeout(100)
        return c, pg, f
    for what, path, m, own, stops in PINNED:
        c, pg, f = filled(what, path, m())
        if f:
            bar = pg.locator('.savebar button', has_text='Save'); pg.evaluate(stops); bar.click(); pg.wait_for_selector('.flash.bad', timeout=15000); pg.wait_for_timeout(200)
            check(f'{what}: the pinned Save, failing, plays nothing', n(pg) == 0 and pg.locator('.flash.bad').count() > 0, (n(pg), pg.locator('.flash').all_inner_texts()))
            pg.evaluate('window.__refuse = {}; window.__rpcFailIf = null'); bar.click(); pg.wait_for_timeout(1200)
            check(f'{what}: the pinned Save plays one once it has saved', n(pg) == 1, (n(pg), pg.url, pg.locator('.flash').all_inner_texts()))
        c.close()
        if not own: continue
        c, pg, f = filled(what, path, m())
        if f:
            f.get_by_role('button', name=own, exact=True).last.click(); pg.wait_for_timeout(1200)
            check(f'{what}: its own {own} is silent, and saves', n(pg) == 0 and '#' in pg.url and path not in pg.url, (n(pg), pg.url))
        c.close()
    # a post that asks first about a business that isn't on the board: silent until it's sent
    m = forms(); m['rpc']['board_mention_check'] = [{'id': BIZ, 'name': 'Koze Music'}]
    c, pg, f = filled('a post with a warning', f'#/boards/{BD}/new', m)
    if f:
        f.locator('[contenteditable]').first.click(); pg.keyboard.type('Ask @Ko'); pg.wait_for_timeout(100); pg.evaluate("window.__MOCK.rpc.board_mention_search = { people: [], businesses: [{ id: '%s', name: 'Koze Music' }] }" % BIZ)
        pg.keyboard.type('z'); pg.wait_for_timeout(700); pg.keyboard.press('Enter'); pg.wait_for_timeout(200)
        bar = pg.locator('.savebar button', has_text='Save'); bar.click(); pg.wait_for_timeout(700)
        check('a post\'s warning plays nothing', n(pg) == 0 and pg.locator('.mentionwarn').count() == 1, (n(pg), pg.locator('main').inner_text()[:300]))
        bar.click(); pg.wait_for_timeout(900); check('... and one once it\'s posted', n(pg) == 1 and '#/post/' in pg.url, (n(pg), pg.url))
    c.close()

    # 9d. your profile's own sections and your work emails: one press is one flourish however many saves it makes, once the last
    # has worked. One that fails, halfway too, is silent; so is one answered after someone else has signed in, with their sound on
    WORK = {'id': 'w1', 'profile_id': 'u1', 'email': 'tim@koze.example', 'title': 'Booker', 'business_id': BIZ, 'business_typed': None, 'position': 0}
    ANA2 = {**me, 'id': 'u2', 'handle': 'ana', 'first_name': 'Ana', 'last_name': ''}
    mine = lambda: mock(sounds={'u1': ON, 'u2': ON}, tables={'profiles': [{**me, 'linkedin': 'https://linkedin.com/in/old'}, dict(ANA2)], 'work_emails': [dict(WORK)], 'work_email_requests': [], 'profile_story': [],
        'profile_private': [{'id': 'u1', 'channels': {'instagram': 'tb'}, 'card_shows': {'linkedin': False}}]})
    fill = lambda pg, sel, v: pg.locator(sel).fill(v)
    opened = lambda pg, sel: (pg.locator(sel).click(), pg.wait_for_timeout(500))
    def born(year): return lambda pg: (opened(pg, '#birthday-edit'), fill(pg, 'input[name=birth_day]', '3'), pg.locator('select[name=birth_month]').select_option('5'), fill(pg, 'input[name=birth_year]', str(year)))
    def linked(pg): opened(pg, '#ways-edit'); fill(pg, '#ways input[name=linkedin]', 'https://linkedin.com/in/new'); fill(pg, '#ways input[name=instagram]', 'newname'); pg.locator('#ways input[name=on_linkedin]').evaluate('b => b.checked || b.click()')
    def firm(pg): opened(pg, '#work-w1-edit'); fill(pg, 'main input[name=business]', 'Night Shift'); pg.locator('main .bizopt').last.click()
    def role(pg): opened(pg, '#work-w1-edit'); fill(pg, 'main input[name=role]', 'Head of sync')
    def address(pg): role(pg); pg.locator('.workmove button').click(); fill(pg, 'main input[name=work_email]', 'tim@night.example')
    STOP = lambda **k: 'Object.assign(window, %s)' % json.dumps(k)
    # what, address, what's changed, what makes it fail, how many saves it makes, and what holds it back
    OWN = [('ways, LinkedIn among them', '#/profile', linked, STOP(__refuse={'profiles': True}), 3, 'profiles'), ('ways', '#/profile', lambda pg: (opened(pg, '#ways-edit'), fill(pg, '#ways input[name=instagram]', 'other')), STOP(__upsertFail={'profile_private': True}), 1, 'profile_private'),
           ('your name', '#/profile/name', lambda pg: (pg.locator('main input[name=city]').fill('Osaka'), pg.keyboard.press('Escape')), STOP(__refuse={'profiles': True}), 1, 'profiles'), ('a birthday', '#/profile', born(1988), CALL('birthday_save'), 1, 'birthday_save'),
           ('a birthday under 18, asked about', '#/profile', born(datetime.now().year - 16), CALL('birthday_save'), 1, 'birthday_save'), ('the story', '#/profile', lambda pg: (opened(pg, '.storyopen'), fill(pg, 'textarea[name=good_at]', 'Hearing it')), STOP(__upsertFail={'profile_story': True}), 1, 'save profile_story'),
           ("a work email's business", '#/profile/work', firm, STOP(__refuse={'work_emails': True}), 1, 'work_emails'), ("a work email's role", '#/profile/work', role, CALL('role_business_set'), 1, 'role_business_set'),
           ("a work email's role and address", '#/profile/work', address, CALL('work_email_add'), 2, 'work_email_add')]
    COUNT = "(window.__writes || []).filter(w => ['profiles', 'profile_private', 'profile_story', 'work_emails'].includes(w.table)).length + (window.__rpcs || []).filter(r => ['birthday_save', 'work_email_add', 'role_business_set'].includes(r.fn)).length"
    for what, path, change, stops, many, hold in OWN:
        asks = 'under 18' in what
        def go_on(pg, ms=1100):
            pg.locator('main form').get_by_role('button', name='Save', exact=True).click(); pg.wait_for_timeout(600)   # longer than a double tap: the question can open right under Save (lib.js, DOUBLE_TAP)
            if asks: pg.locator('dialog.birthask .btn').last.click()
            pg.wait_for_timeout(ms)
        c, pg = ctx_for(mine(), path='/app/' + path); change(pg); pg.evaluate(stops); go_on(pg, 2500)
        check(f'{what}: a save that fails is silent, and says so', n(pg) == 0 and pg.locator('.notsaved:visible, dialog [role=alert]:visible').count() >= 1 and pg.locator('.flash').count() == 0, (n(pg), pg.locator('.flash').all_inner_texts()))
        if asks: pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
        pg.evaluate('window.__refuse = {}; window.__upsertFail = {}; window.__rpcFailIf = null'); was = pg.evaluate(COUNT); go_on(pg)
        did = pg.evaluate(COUNT) - was
        check(f'{what}: ... and one flourish once it has saved', n(pg) == 1 and did >= (1 if many > 1 else many) and pg.locator('.flash', has_text='Saved').count() == 1, (n(pg), did, pg.locator('main').inner_text()[:200])); c.close()
        if many > 1:
            c, pg = ctx_for(mine(), path='/app/' + path); change(pg); go_on(pg)
            check(f'{what}: {many} saves in one press, one flourish', pg.evaluate(COUNT) == many and n(pg) == 1, (pg.evaluate(COUNT), n(pg))); c.close()
        c, pg = ctx_for(mine(), path='/app/' + path); change(pg); pg.evaluate('k => { window.__hold = { [k]: true }; }', hold); go_on(pg, 200); held = (pg.evaluate('window.__heldSeen') or {}).get(hold, 0)
        pg.evaluate("k => { const l = window.__hold; window.__hold = {}; window.__authCb('SIGNED_OUT', null); }", hold); pg.evaluate(TO_ANA); pg.wait_for_timeout(1000); on = name(pg)
        pg.evaluate('k => window.__release(k)', hold); pg.wait_for_timeout(900)
        check(f'{what}: answered after someone else signed in, it is silent', held >= 1 and on == 'Turn sound off' and n(pg) == 0 and pg.locator('.flash').count() == 0, (held, on, n(pg), pg.locator('.flash').all_inner_texts())); c.close()

    # 9c. the rings: one look for every one in the app, a 2px black ring with a pink dot in the picked one
    c, pg = ctx_for(mock())
    ring = lambda sel: pg.evaluate("s => { const c = getComputedStyle(document.querySelector(s)); return [c.appearance, c.width, c.borderTopWidth]; }", sel)
    RING = ['none', '18px', '2px']
    check('the rings', ring('main .findctl input[type=radio]') == RING and ring('main .soundkind input') == RING, (ring('main .findctl input[type=radio]'), ring('main .soundkind input')))
    PLACES = ('label.ch', 'label.radiorow', 'label.coverpick', 'label.roleopt', 'dialog.setdlg label.setopt', 'dialog.newlist label.owneropt', 'dialog.pickone label.owneropt', 'dialog.plandlg label.radiorow', 'div.reportform label.radiorow', 'div.findctl label.ch', 'div.soundkind label')
    got = pg.evaluate("""places => places.map(x => { const box = document.createElement('div'); let at = box;
      for (const s of x.split(' ')) { const [tag, c] = s.split('.'), e = document.createElement(tag); if (c) e.className = c; if (tag === 'dialog') e.setAttribute('open', ''); at.append(e); at = e; }
      at.innerHTML = '<input type="radio" name="t" checked><input type="radio" name="t">'; document.querySelector('main').append(box);
      const look = [...at.children].map(r => { const s = getComputedStyle(r); return [s.appearance, s.width, s.height, s.borderTopWidth, s.borderTopColor, s.borderTopLeftRadius, s.backgroundImage === 'none' ? 'empty' : 'dot']; }); box.remove(); return [x, look]; })""", PLACES)
    LOOK = ['none', '18px', '18px', '2px', 'rgb(17, 17, 17)', '50%']
    check('wherever a ring is, it looks the same', all(l == [[*LOOK, 'dot'], [*LOOK, 'empty']] for _, l in got), [g for g in got if g[1] != [[*LOOK, 'dot'], [*LOOK, 'empty']]])
    c.close()

    # 10. the other languages
    for l in ('ja', 'es-419'):
        c, pg = ctx_for(mock(tables={'profiles': [{**me, 'locale': l}]})); txt = pg.locator('main .soundctl').inner_text()
        check(f'{l}: its own words, and it fits', all(W[l][k] in txt for k in ('settings.sounds_play', 'settings.sounds_hint', 'sounds.80s_like', 'sounds.hear_it')) and name(pg) == W[l]['sounds.turn_on'] and
              pg.evaluate("document.documentElement.scrollWidth <= innerWidth && [...document.querySelectorAll('main .soundkind')].every(r => r.scrollWidth <= r.clientWidth + 1)"), txt)
        shut(pg); shot(pg, f'settings-sounds-{l}'); c.close()

    # 11. each sound through the browser's own audio
    for i, (k, many) in enumerate((('80s', 2), ('Jazzy', 3), ('Funky', 2))):
        for nth in range(many):
            c, pg = ctx_for(mock(), init=REAL)
            [hearit(pg, i) for _ in range(nth + 1)]
            peak, long = pg.evaluate("async () => { const d = (await window.__ac.draw()).getChannelData(0); let m = 0, last = 0; for (let i = 0; i < d.length; i++) { const v = Math.abs(d[i]); if (v > m) m = v; if (v > 0.01) last = i; } return [m, last / 44100]; }")
            check(f'{k} {nth + 1} is a sound, not too loud, and short', 0.03 < peak <= 1 and 0.4 < long < 2.9, (peak, long)); print(f'     peak {peak:.2f}, {long:.2f} s')
            c.close()
    b.close()
print('errors:', errs)
