# Sounds and the speaker (new-look 104 part 3), against a pretend audio player that writes down what it's asked to play:
#  - Settings has "Sounds": the switch, and three kinds each with "Hear it". The speaker is at the top of every menu, and is
#    the same setting: either one moves the other, and what's stored is the member's own, read again when the app opens.
#  - Off to start with. On: turning it on, a Save and a Done that worked each play one. A save that failed, a switch,
#    moving about, and a Save in another pop-up play nothing. Each kind plays a different one each time.
#  - "Hear it" plays its own kind with sound on or off. With motion turned off nothing plays by itself; Hear it still does.
#  - A browser with no audio, or that refuses it or never answers: silent, no errors, and saves go through.
#  - Nothing is made before the first press. Signed out, on hold and on a card's or event's own page: no speaker.
#  - Every sound is drawn by the browser's own audio, and isn't silence.
# python3 tools/sounds_check.py [width]     SHOTS=<folder> keeps a picture of each state
from chrome import CHROME, BASE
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
# What it plays goes in __played: one entry a sound, its notes as "type:pitch". __audio is how the browser behaves.
FAKE = """(() => { window.__played = []; window.__made = 0; const mode = window.__audio || 'ok';
  if (mode === 'none') { delete window.AudioContext; delete window.webkitAudioContext; return; }
  const param = () => { const p = { value: 0, first: null }; for (const k of ['setValueAtTime', 'linearRampToValueAtTime', 'exponentialRampToValueAtTime', 'setTargetAtTime']) p[k] = v => { p.first = p.first ?? v; return p; }; return p; };
  const node = o => ({ connect() {}, ...o });
  window.AudioContext = window.webkitAudioContext = class {
    constructor() { window.__made++; window.__presses = window.__pressed; if (mode === 'throws') throw new Error('no audio'); this.state = 'suspended'; this.sampleRate = 8000; this.currentTime = 0; this.destination = { out: true }; }
    resume() { if (mode === 'refuses') return Promise.reject(new Error('refused')); if (mode === 'stalls') return new Promise(() => {}); if (mode === 'stays') return Promise.resolve(); this.state = 'running'; return Promise.resolve(); }
    suspend() { this.state = 'suspended'; return Promise.resolve(); }
    createGain() { return node({ gain: param(), connect(to) { if (to && to.out) window.__played.push([]); } }); }
    createOscillator() { const f = param(), n = node({ type: 'sine', frequency: f, start() { window.__played.at(-1).push(n.type + ':' + (f.first ?? f.value)); }, stop() {} }); return n; }
    createBiquadFilter() { return node({ frequency: param(), Q: param(), gain: param() }); }
    createDelay() { return node({ delayTime: param() }); }
    createBuffer(c, n) { return { getChannelData: () => new Float32Array(n) }; }
    createBufferSource() { return node({ start() { window.__played.at(-1).push('noise'); } }); }
  }; })();
  addEventListener('click', () => { window.__pressed = (window.__pressed || 0) + 1; }, true);"""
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

    def edit(pg):
        go(pg, '#/profile/edit'); save = pg.locator('main form button[type=submit]:visible', has_text='Save').first
        save.wait_for(timeout=5000); return save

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
    check('a Save that failed plays nothing', n(pg) == at and pg.locator('.flash.bad').count() == 1, played(pg)[at:])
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

    # 3. Done, from every place that says it: the pop-ups' own OK, and a report's or an inbox's "Mark as done"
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
    # a save that asks something in its own pop-up plays once, at the end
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

    # 6. motion turned off: nothing by itself, and Hear it still plays
    c, pg = ctx_for(mock(), still=True)
    press(pg); shut(pg); edit(pg).click(); pg.wait_for_timeout(900)
    check('with motion turned off, turning it on and a Save are silent', n(pg) == 0 and name(pg) == 'Turn sound off', played(pg))
    go(pg, '#/settings'); hearit(pg, 1)
    check('... and Hear it still plays', n(pg) == 1); c.close()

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
