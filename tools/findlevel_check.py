# Who can find you (ticket 32): the three levels.
#  - Settings has "Who can find you": the three choices with Tim's wording, and under the middle one the two ticks,
#    usable only while the middle one is picked. Each change saves at once (find_level and the ticks, never the id).
#  - The profile page no longer has the old "List me in the directory" switch.
#  - First-time setup asks the same control, preselected to the middle level with handle ticked and email unticked,
#    and what's picked is saved with the profile.
#  - A member whose row can't be read (not listed, not connected) opens as name and picture only: no error, no
#    "doesn't exist". Their name shows on an event's guest list and a business's team.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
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

    # 1. Settings
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
    check('Settings has the heading', pg.locator('main h3', has_text='Who can find you').count() == 1)
    check('the three choices and the two ticks, in order, with Tim\'s wording',
          labels(pg) == ['Anyone on the app', 'Only people who know my handle or email', 'My exact @handle', 'My exact email',
                          'Nobody. I\'ll reach out myself\nYou don’t come up in search at all. People can still scan your code in person, and you both say yes.'], labels(pg))
    lvl = lambda: pg.evaluate("[...document.querySelectorAll('main .findctl input[name=find_level]')].filter(r => r.checked).map(r => r.value)")
    tick = lambda n: pg.locator(f'main .findctl input[name={n}]')
    check('the middle one is picked, handle ticked, email not', lvl() == ['exact'] and tick('find_by_handle').is_checked() and not tick('find_by_email').is_checked(), lvl())
    tick('find_by_email').check(); pg.wait_for_timeout(600)
    upd = writes(pg, 'update')
    check('ticking email saves it at once', upd and upd[-1] == {'find_level': 'exact', 'find_by_handle': True, 'find_by_email': True}, upd)
    pg.locator('main .findctl input[value=anyone]').check(); pg.wait_for_timeout(600)
    upd = writes(pg, 'update')
    check('Anyone on the app saves', upd and upd[-1].get('find_level') == 'anyone' and 'id' not in upd[-1] and 'searchable' not in upd[-1], upd)
    check('the ticks wait while another level is picked', tick('find_by_handle').is_disabled() and tick('find_by_email').is_disabled())
    pg.locator('main .findctl input[value=nobody]').check(); pg.wait_for_timeout(600)
    check('Nobody saves', writes(pg, 'update')[-1].get('find_level') == 'nobody', writes(pg, 'update'))
    pg.screenshot(path=f'/tmp/k/findlevel_settings{size}.png', full_page=True)
    c.close()
    # a save that fails puts the control back
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
    pg.evaluate('window.__tableFail = { profiles: true }')
    pg.locator('main .findctl input[value=anyone]').click(); pg.wait_for_timeout(800)
    check('a save that fails puts the control back', lvl() == ['exact'], lvl())
    c.close()

    # 2. the profile page: the old switch is gone
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(1000)
    check('the old findable switch is gone from the profile', 'List me in the directory' not in pg.locator('main').inner_text())
    c.close()

    # 3. first-time setup: the same control, preselected; the pick is saved with the profile
    c, pg = ctx_for(mock(profiles=[]))
    pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(1200)
    check('setup asks who can find you', pg.locator('main h2', has_text='Who can find you').count() == 1 and len(labels(pg)) == 5, labels(pg))
    check('setup starts on the middle level, handle ticked, email not', lvl() == ['exact'] and tick('find_by_handle').is_checked() and not tick('find_by_email').is_checked(), lvl())
    check('setup has no old findable tick', 'List me in the directory' not in pg.locator('main').inner_text())
    pg.locator('main .findctl input[value=nobody]').check()
    pg.locator('input[name=first_name]').fill('Tim'); pg.locator('input[name=handle]').fill('timbern')
    pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(1200)
    ins = writes(pg, 'insert')
    check('the pick is saved with the profile', ins and ins[0].get('find_level') == 'nobody' and ins[0].get('find_by_handle') is True
          and ins[0].get('find_by_email') is False and 'searchable' not in ins[0], ins)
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
