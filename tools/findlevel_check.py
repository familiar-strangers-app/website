# Who can find you (ticket 32; new-look 104 part 2): the three choices and the email switch.
#  - Settings has "Who can find you": the three choices, and under them the "Find me by email" switch (new-look 104). Each
#    change saves at once, and only what changed. With Nobody picked the switch shows off and can't be pressed; another
#    choice shows it as it stood. A save that fails puts it back and says so under it.
#  - The profile page no longer has the old "List me in the directory" switch.
#  - First-time setup asks the same control, on the middle choice with the switch off, and what's picked is saved with the
#    profile.
#  - A member whose row can't be read (not listed, not connected) opens as name and picture only: no error, no
#    "doesn't exist". Their name shows on an event's guest list and a business's team.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {},
      'locale': 'en', 'interests': [], 'searchable': False, 'find_level': 'exact', 'find_by_handle': True, 'find_by_email': False,
      'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
EVE = '00000000-0000-4000-8000-0000000000e1'
EV = '00000000-0000-4000-8000-0000000000f1'
def mock(profiles=None, **kw):
    m = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
         'tables': {'profiles': [dict(me)] if profiles is None else profiles, 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
                    'work_emails': [], 'businesses': [], 'business_members': []},
         'rpc': {'am_i_admin': False, 'am_i_approved': True, 'my_signup': None, 'my_card_token': 't'},
         'names': [{'id': EVE, 'first_name': 'Eve', 'last_name': 'Quill', 'avatar_path': None}]}
    m.update(kw)
    return m
errs = []
W = {k: json.load(open(f'docs/app/i18n/{k}.json')) for k in ('en', 'ja', 'es-419')}
NOT_SAVED = 'That didn’t save. Check your connection and try again.'
WORDS = {k: [w['profile.find_anyone'] + '\n' + w['profile.find_anyone_hint'], w['profile.find_handle'], w['profile.find_nobody'] + '\n' + w['profile.find_nobody_hint'],
             w['profile.find_email'] + '\n' + w['profile.find_email_hint']] for k, w in W.items()}
WORDS['en'] = ['Anyone on the app\nBy your name, where you work or what you do.', 'Only people with my handle',   # the middle one's line comes with new-look 105 part 5
               'Nobody. I’ll reach out myself\nYou don’t come up in search at all. People can still scan your code in person, and you both say yes.',
               'Find me by email\nPeople who already have your email can find you here. It never shows them your email. Off if you pick the Nobody option just above.']
SHOTS = os.environ.get('SHOTS')   # a folder for pictures
NOT_FOUND = json.load(open('docs/app/i18n/en.json'))['member.not_found']
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m):
        c = b.new_context(viewport={'width': size, 'height': 900}, locale='en')
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg
    writes = lambda pg, op: [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles' and w['op'] == op]
    labels = lambda pg: [x.strip() for x in pg.locator('main .findctl label').all_inner_texts()]

    shot = lambda name: SHOTS and pg.screenshot(path=f'{SHOTS}/settings-{name}-{size}.png', full_page=True)
    # 1. Settings
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
    check('Settings has the heading', pg.locator('main h3', has_text='Who can find you').count() == 1)
    check('the three choices, then the switch, each with its line, as drawn', labels(pg) == WORDS['en'], labels(pg))
    lvl = lambda: pg.evaluate("[...document.querySelectorAll('main .findctl input[name=find_level]')].filter(r => r.checked).map(r => r.value)")
    ring = lambda v: pg.evaluate("v => { const s = getComputedStyle(document.querySelector('main .findctl input[value=' + v + ']')); return [s.width, s.height, s.borderTopWidth, s.borderTopColor, s.backgroundImage.includes('gradient')]; }", v)
    check('the circles are as drawn: an ink ring, and a dot in the picked one', ring('exact') == ['18px', '18px', '2px', 'rgb(17, 17, 17)', True] and ring('nobody') == ['18px', '18px', '2px', 'rgb(17, 17, 17)', False], (ring('exact'), ring('nobody')))
    pick = lambda v: (pg.locator(f'main .findctl input[value={v}]').check(), pg.wait_for_timeout(500))
    sw = lambda: pg.locator('main .findctl label.switchrow input[role=switch]')
    flip = lambda: (pg.locator('main .findctl label.switchrow').click(), pg.wait_for_timeout(500))
    state = lambda: (lvl(), sw().is_checked(), sw().is_enabled())
    last = lambda: (writes(pg, 'update') or [None])[-1]
    note = lambda: pg.locator('main .notsaved')
    check('the middle one is picked, and the switch is off', state() == (['exact'], False, True), state())
    CHOICES = '[aria-label="Who can find you"]'
    check('the three choices are read out together under the heading, without the switch', pg.locator(f'main .findctl {CHOICES} input').count() == 3 and pg.locator('main .findctl').get_by_role('radio').count() == 3)
    flip()
    check('the switch saves at once, and only itself', last() == {'find_by_email': True} and state() == (['exact'], True, True), (writes(pg, 'update'), state()))
    pick('anyone')
    check('Anyone on the app saves, only itself, and the switch stays as it was', last() == {'find_level': 'anyone'} and state() == (['anyone'], True, True), (writes(pg, 'update'), state()))
    flip()
    check('the switch works on the first choice too', last() == {'find_by_email': False} and state() == (['anyone'], False, True), (writes(pg, 'update'), state()))
    flip(); pick('nobody')
    check('Nobody saves only itself; the switch shows off and can\'t be pressed', last() == {'find_level': 'nobody'} and state() == (['nobody'], False, False), (writes(pg, 'update'), state()))
    check('... and its line is the same one', labels(pg) == WORDS['en'], labels(pg))
    n = len(writes(pg, 'update')); pg.locator('main .findctl label.switchrow').click(force=True); pg.wait_for_timeout(300)
    check('... pressing it does nothing', len(writes(pg, 'update')) == n and state() == (['nobody'], False, False), state())
    shot('nobody')
    pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(700); pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(1000)
    check('... and so after coming back', state() == (['nobody'], False, False), state())
    pick('exact')
    check('another choice shows the switch as it stood', last() == {'find_level': 'exact'} and state() == (['exact'], True, True), (writes(pg, 'update'), state()))
    check('nothing here sends the old handle tick or the old search switch', not any(k in w for w in writes(pg, 'update') for k in ('find_by_handle', 'searchable', 'id')), writes(pg, 'update'))
    pg.wait_for_timeout(3600); shot('settings')
    # a save that fails: back as it was, the words under it, read out; and gone once the next one saves
    said = lambda box: note().count() == 1 and note().inner_text() == NOT_SAVED and note().get_attribute('role') == 'alert' and box.get_attribute('aria-describedby') == note().get_attribute('id')
    after = lambda sel: pg.locator(f'main .findctl {sel} + .notsaved').count() == 1
    pg.evaluate('window.__tableFail = { profiles: true }'); pick_no = lambda v: (pg.locator(f'main .findctl input[value={v}]').click(), pg.wait_for_timeout(500))
    pick_no('anyone')
    check('a choice that didn\'t save goes back, and says so under the choices', state() == (['exact'], True, True) and said(pg.locator('main .findctl input[value=anyone]')) and after(CHOICES), (state(), note().all_inner_texts()))
    check('... and nothing else says it', pg.locator('.flash.bad').count() == 0, pg.locator('.flash').all_inner_texts())
    shot('choice_failed')
    pick_no('nobody')
    check('... to Nobody too, and the switch is as it stood', state() == (['exact'], True, True) and note().count() == 1, state())
    flip()
    check('the switch goes back, and says so under it: the only such line on the page', state() == (['exact'], True, True) and after('label.switchrow') and note().count() == 1, (state(), note().count()))
    shot('switch_failed')
    pg.evaluate('window.__tableFail = null'); flip(); pick('anyone')
    check('the words go once it saves', note().count() == 0 and state() == (['anyone'], False, True), (state(), note().all_inner_texts()))
    # left before the answer comes, and the save failed: said on the page they're on, the ordinary way
    for what, press in (('a choice', lambda: pg.locator('main .findctl input[value=nobody]').click()), ('the switch', lambda: pg.locator('main .findctl label.switchrow').click())):
        pg.wait_for_timeout(3600)
        pg.evaluate('window.__hold = { profiles: 1 }; window.__tableFail = { profiles: 1 }'); press(); pg.wait_for_timeout(200)
        pg.evaluate("location.hash = '#/help'"); pg.wait_for_timeout(700)
        check(f'{what}, left before the answer: nothing said yet', pg.locator('main .findctl').count() == 0 and pg.locator('.flash').count() == 0, pg.locator('.flash').all_inner_texts())
        n = pg.evaluate("window.__release('profiles')"); pg.wait_for_timeout(400)
        check(f'{what}, left before the answer: a failed save is said there', n == 1 and pg.locator('.flash.bad').all_inner_texts() == [W['en']['common.error']], (n, pg.locator('.flash').all_inner_texts()))
        pg.evaluate("window.__tableFail = null; location.hash = '#/settings'"); pg.wait_for_timeout(1000)
        check(f'{what}, left before the answer: as it was when they come back', state() == (['anyone'], False, True) and note().count() == 0, state())
    # with the keyboard: the choice keeps the focus, saved or not
    pg.locator('main .findctl input[value=anyone]').focus(); pg.keyboard.press('ArrowDown'); pg.wait_for_timeout(500)
    check('with the keyboard, the focus stays on what was picked', pg.evaluate('document.activeElement.value') == 'exact' and lvl() == ['exact'], pg.evaluate('document.activeElement.outerHTML'))
    pg.locator('main .findctl label.switchrow input').focus(); pg.keyboard.press('Space'); pg.wait_for_timeout(500)
    check('... and on the switch', pg.evaluate('document.activeElement.name') == 'find_by_email' and sw().is_checked())
    check('fits the screen', not pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1'))
    c.close()
    # a member on the first choice, the switch off; and one whose row has no choice stored
    for row, want in (({'find_level': 'anyone', 'find_by_email': False}, (['anyone'], False, True)), ({'find_level': None, 'find_by_email': None}, (['exact'], False, True)),
                      ({'find_level': 'nobody', 'find_by_email': True}, (['nobody'], False, False))):
        c, pg = ctx_for(mock(profiles=[dict(me, **row)])); pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
        check(f'opens as stored: {row}', state() == want, state()); c.close()
    for lang in ('ja', 'es-419'):
        c, pg = ctx_for(mock(profiles=[dict(me, locale=lang)])); pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
        check(f'the words in {lang}', labels(pg) == WORDS[lang], labels(pg))
        check(f'fits the screen in {lang}', not pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')); c.close()

    # 2. the profile page: the old switch is gone
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(1000)
    check('the old findable switch is gone from the profile', 'List me in the directory' not in pg.locator('main').inner_text())
    c.close()

    # 3. first-time setup: the same control, preselected; the pick is saved with the profile
    c, pg = ctx_for(mock(profiles=[]))
    pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(1200)
    check('setup asks who can find you', pg.locator('main h2', has_text='Who can find you').count() == 1 and labels(pg) == WORDS['en'], labels(pg))
    check('setup starts on the middle choice, the switch off', state() == (['exact'], False, True), state())
    check('setup has no old findable tick', 'List me in the directory' not in pg.locator('main').inner_text())
    pg.locator('main .findctl label.switchrow').click(); pick('nobody')
    check('setup: Nobody shows the switch off; nothing is saved or said yet', state() == (['nobody'], False, False) and not pg.evaluate('(window.__writes || []).length') and pg.locator('.flash').count() == 0, state())
    if SHOTS: pg.screenshot(path=f'{SHOTS}/firsttime-nobody-{size}.png', full_page=True)
    pg.locator('input[name=first_name]').fill('Tim'); pg.locator('input[name=handle]').fill('timbern')
    pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(1200)
    ins = writes(pg, 'insert')
    check('the pick is saved with the profile', ins and ins[0].get('find_level') == 'nobody' and ins[0].get('find_by_email') is True
          and 'find_by_handle' not in ins[0] and 'searchable' not in ins[0], ins)
    pg.screenshot(path=f'/tmp/k/findlevel_setup{size}.png', full_page=True)
    c.close()

    # 4. someone whose row can't be read: name and picture only
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/m/' + EVE); pg.wait_for_timeout(1200)
    txt = pg.locator('main').inner_text()
    check('their page shows the name', pg.locator('main .nameonly h1', has_text='Eve Quill').count() == 1, txt)
    check('no error and no "not found"', NOT_FOUND not in txt and 'went wrong' not in txt.lower(), txt)
    pg.screenshot(path=f'/tmp/k/findlevel_member{size}.png', full_page=True)
    c.close()
    # ... and on an event's guest list (as its host) and a business's team
    ev = {'id': EV, 'title': 'Night', 'host_id': 'u1', 'starts_at': '2030-01-01T20:00:00Z', 'timezone': 'Pacific/Auckland', 'visibility': 'members',
          'venue': 'Bar', 'city': 'Lima', 'business_id': None, 'look': {}, 'links': [], 'partners': []}
    m = mock(); m['tables']['events'] = [ev]; m['tables']['rsvps'] = [{'event_id': EV, 'profile_id': EVE, 'status': 'going', 'visibility': 'public'}]
    m['rpc']['can_i_manage_event'] = True
    c, pg = ctx_for(m)
    pg.goto(BASE + '/app/#/event/' + EV); pg.wait_for_timeout(1500)
    check('the guest list names them', pg.locator('main a', has_text='Eve Quill').count() >= 1, pg.locator('main').inner_text()[:400])
    href = pg.locator('main a', has_text='Eve Quill').first.get_attribute('href') if pg.locator('main a', has_text='Eve Quill').count() else None
    check('their name links to their page by id', href == '#/m/' + EVE, href)
    c.close()
    b.close()
print('errors:', errs)
