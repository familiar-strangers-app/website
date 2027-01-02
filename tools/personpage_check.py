# A person's page (new-look 105 part 2): About and Notes, connected and not.
#  - each section full, with nothing in it (not there), and with its read failing (says so in its place, Try again mends it)
#  - not connected: no contact details are asked for; asking, a sent request, a request to you, saved, a name only
#  - someone whose details aren't available: nothing the two share is asked for or shown
#  - the Ext ID: added, changed, cleared, not sent when nothing changed, a save that fails; someone not on the app
#  - what's typed in one tab is there after the other; a note being typed stays through Ask to connect
#  - Save to phone holds every email, and gives no file when they can't be read
#  - the addresses that open Notes, a new note and Introduce; the way back to a search
#  - a database without the new calls; signing out while a part loads
# Usage: python3 tools/personpage_check.py [390|1280]      (FS_SHOTS=<folder> also takes pictures)
from chrome import CHROME, BASE, wait_until
from playwright.sync_api import sync_playwright
import copy, datetime, json, os, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
T = {l: json.load(open(f'docs/app/i18n/{l}.json')) for l in ('en', 'ja', 'es-419')}
uid = lambda n: f'00000000-0000-4000-8000-0000000000{n:02x}'
ME, TED, JO, SAM, FRIEDA, MAYA, NIA, OLI = [uid(n) for n in (0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80)]
NOW = datetime.datetime.now(datetime.timezone.utc)
ago = lambda d: (NOW - datetime.timedelta(days=d)).isoformat()
MON = 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split()
def short(iso):
    d = datetime.datetime.fromisoformat(iso).astimezone()
    return f'{d.day} {MON[d.month-1]}' + ('' if d.year == datetime.datetime.now().year else f' {d.year}')
who = lambda id, handle, first, last, **k: {'id': id, 'handle': handle, 'first_name': first, 'last_name': last, 'aka': None, 'city': None, 'roles': None, 'company': None, 'linkedin': None, 'avatar_path': None, 'locale': 'en', **k}
PEOPLE = [who(ME, 'tim', 'Tim', 'Park', city='Auckland', deleting_at=None), who(TED, 'ted', 'Ted', 'Bell', roles='Booker', company='Loud Cousins', city='Auckland'),
          who(JO, 'jomarsh', 'Jo', 'Marsh', roles='Music supervisor', company='Loop Sync', city='Los Angeles'), who(SAM, 'samito', 'Sam', 'Ito', roles='Sound engineer', city='Auckland'),
          who(FRIEDA, 'frieda', 'Frieda', 'Lane', roles='Producer', city='Tokyo'), who(MAYA, 'maya', 'Maya', 'Moss')]
card = lambda id: {k: v for k, v in next(p for p in PEOPLE if p['id'] == id).items() if k in ('id', 'handle', 'first_name', 'last_name', 'aka', 'avatar_path', 'roles', 'city')}
def conn(other, status='accepted', mine=True, at=ago(40), **k):
    return {'id': 'c-' + other[-2:], 'requester': ME if mine else other, 'addressee': other if mine else ME, 'status': status, 'source': 'app', 'created_at': at,
            'accepted_at': ago(30) if status == 'accepted' else None, 'message': None, 'face_id': None, 'face_owner': None, **k}
NOTES = [{'id': 'n1', 'owner': ME, 'body': 'Books the big room. Open to a March date.', 'happened_on': '2026-12-19', 'created_at': ago(12)}, {'id': 'n2', 'owner': ME, 'body': 'Likes small rooms.', 'happened_on': '2026-11-03', 'created_at': ago(50)}]
going = lambda e, p, v='public': {'event_id': e, 'profile_id': p, 'status': 'going', 'visibility': v}
def full(**tables):
    return {'session': {'user': {'id': ME, 'email': 'tim@example.com'}},
      'tables': {'profiles': copy.deepcopy(PEOPLE), 'profile_private': [{'id': ME, 'channels': {}, 'card_shows': {}}], 'work_emails': [], 'work_email_requests': [], 'connections': [conn(TED), conn(FRIEDA)],
        'saved_contacts': [], 'business_members': [], 'businesses': [],
        'contact_notes': [{'owner': ME, 'contact': TED, 'how_met': 'At the pier', 'ext_id': '0417'}], 'contact_tags': [{'owner': ME, 'contact': TED, 'tag': 'booker'}, {'owner': ME, 'contact': TED, 'tag': 'venues'}],
        'introductions': [{'id': 'i1', 'introducer': FRIEDA, 'person_a': ME, 'person_b': TED, 'created_at': ago(31)}, {'id': 'i2', 'introducer': ME, 'person_a': TED, 'person_b': MAYA, 'created_at': ago(5)}],
        'first_links': [], 'met_at': [{'member_id': TED, 'event_id': 'e1', 'log_event_id': None}],
        'events': [{'id': i, 'title': n, 'starts_at': ago(d), 'visibility': 'public'} for i, n, d in (('e1', 'Record fair', 60), ('e2', 'White shirt party', -9), ('e3', 'Quiet night', -10), ('e4', 'Last month', 33))],
        # Jo is going to e3 too, with no name on its guest list; e4 is over
        'rsvps': [going(e, ME, 'private') for e in ('e2', 'e3', 'e4')] + [going('e2', JO), going('e4', JO), going('e3', JO, 'host')],
        'lists': [{'id': 'l1', 'name': 'Venues and bookers', 'business_id': None, 'owner': ME}, {'id': 'l2', 'name': 'Team list', 'business_id': 'b9', 'owner': None}],
        'list_members': [{'list_id': 'l1', 'profile_id': TED}, {'list_id': 'l2', 'profile_id': TED}],
        'conversations': copy.deepcopy(NOTES), 'conversation_links': [{'conversation_id': 'n1', 'kind': 'member', 'target': TED, 'pinned_at': ago(2)}, {'conversation_id': 'n2', 'kind': 'member', 'target': TED, 'pinned_at': None}],
        'offline_contacts': [{'id': OLI, 'name': 'Olga Reed', 'company': None, 'roles': None, 'email': None, 'notes': None, 'links': [], 'ext_id': '88'}], **tables},
      'rpc': {'am_i_admin': False, 'am_i_approved': True, 'pass_on_card': None,
        'member_work': [{'id': 'w1', 'business_id': 'b1', 'name': 'Loud Cousins', 'handle': 'loudcousins', 'logo_path': None, 'title': 'Booker'}, {'id': 'w2', 'business_id': 'b2', 'name': 'Pier Radio', 'handle': 'pierradio', 'logo_path': None, 'title': 'Host'}],
        'other_roles_of': [{'role': 'r1', 'name': 'Tour manager', 'names': {'en': 'Tour manager', 'ja': 'ツアーマネージャー', 'es-419': 'Tour manager'}}, {'role': None, 'name': 'promoter', 'names': None}],
        'contact_emails': [{'id': TED, 'email': 'ted@post.example', 'work_email': None, 'channels': {'instagram': 'tedbooks', 'whatsapp': 'tedbell'},
                            'work_emails': [{'id': 'w1', 'email': 'ted@loud.example', 'title': 'Booker', 'business': 'Loud Cousins', 'handle': 'loudcousins'}, {'id': 'w2', 'email': 'ted@pier.example', 'title': 'Host', 'business': 'Pier Radio', 'handle': 'pierradio'}]}],
        'my_contact_dates': [{'id': TED, 'birth_day': 3, 'birth_month': 3}], 'boards_together': [{'id': 'bd1', 'slug': 'sync', 'name': 'SYNC'}],
        'common_connections': {'count': 2, 'people': [card(FRIEDA), card(MAYA)]}, 'events_together': [{'id': 'e1', 'title': 'Record fair', 'starts_at': ago(60)}]}}
def empty(m):   # nothing to show in any section
    m['tables'].update(contact_notes=[], contact_tags=[], introductions=[], met_at=[], rsvps=[], list_members=[], conversations=[], conversation_links=[])
    m['rpc'].update(member_work=[], other_roles_of=[], my_contact_dates=[], boards_together=[], common_connections={'count': 0, 'people': []}, events_together=[])
    m['rpc']['contact_emails'][0].update(email=None, channels={}, work_emails=[])
    return m
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:700]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def opened(m, path='#/m/ted', init='', lang='en', ready='main h1'):
        for x in m['tables']['profiles']:
            if x['id'] == ME: x['locale'] = lang
        c = b.new_context(viewport={'width': W, 'height': 844}, accept_downloads=True)
        c.add_init_script('window.__MOCK = window.__MOCK || ' + json.dumps(m) + '; window.__dbTiming = { tries: 2, limitMs: 20000, pauseMs: 40 };' + f"localStorage.setItem('fs_lang', '{lang}');" + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.set_default_timeout(9000); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.on('dialog', lambda d: (errs.append('a browser pop-up: ' + d.message), d.accept()))
        pg.goto(BASE + '/app/' + path); pg.wait_for_selector(ready); pg.wait_for_timeout(500)
        return c, pg
    text = lambda pg, sel='main': pg.locator(sel).first.inner_text()
    def shot(pg, name):
        if SHOTS: pg.screenshot(path=f'{SHOTS}/{name}-{W}.png', full_page=True)
    calls = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    writes = lambda pg, table: [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == table]
    btn = lambda pg, name, scope='main': pg.locator(scope).get_by_role('button', name=name, exact=True)
    def tab(pg, name): pg.locator('.persontabs [role=tab]', has_text=name).click(); pg.wait_for_timeout(150)
    def sections(pg):   # each heading that shows, with its rows: { heading: [[label, words], …] }
        return pg.evaluate("""() => { const flat = s => s.replace(/\\s+/g, ' ').trim();
          return Object.fromEntries([...document.querySelectorAll('main .psec')].filter(s => s.getClientRects().length).map(s => [s.querySelector('h2').textContent,
            [...s.querySelectorAll('.detail')].map(d => { const l = d.querySelector('.label'), all = flat(d.innerText); return l ? [l.textContent, all.slice(flat(l.innerText).length).trim()] : ['', all]; })])); }""")
    def fits(pg, what): n = pg.evaluate('document.documentElement.scrollWidth'); check(what + ': nothing sticks out', n <= W, n)
    css = lambda pg, sel, prop: pg.locator(sel).first.evaluate('(x, p) => getComputedStyle(x)[p]', prop)
    boxed = lambda pg: css(pg, '.personpage, .awayperson', 'borderTopWidth') != '0px'
    top = lambda pg, sel: pg.locator(sel).first.bounding_box()['y']
    def menu(pg): pg.locator('main .sheetmenu > summary').click(); pg.wait_for_timeout(200)
    KNOW, MIGHT = 'How you know each other', 'How you might know each other'

    # ---------- connected, everything there ----------
    c, pg = opened(full()); s, m = sections(pg), text(pg)
    check('the head: role and where, other roles on one line, another place they work, the city', all(x in m for x in ('Ted Bell', 'Booker at Loud Cousins', 'Also tour manager, promoter', 'Host at Pier Radio', 'Auckland')), m)
    check('where they work opens its page', pg.locator('.phead a[href="#/b/loudcousins"]').count() == 1 and pg.locator('.phead a[href="#/b/pierradio"]').count() == 1)
    check('the sections, in order', list(s) == ['Birthday', 'Ways to reach Ted', 'Your records', KNOW, 'On your lists'], list(s))
    check('birthday', '3 March' in m, m)
    check('every email is labelled, then the channels', s.get('Ways to reach Ted') == [['Personal email', 'ted@post.example'], ['Work email · Loud Cousins', 'ted@loud.example'], ['Work email · Pier Radio', 'ted@pier.example'], ['Instagram', 'tedbooks'], ['WhatsApp', 'tedbell']], s)
    check('the Ext ID, and that only you see it', s.get('Your records') == [['Ext ID', '0417 Their number in your other system. Only you see it.']], s)
    check('no box round a phone’s page, one on a computer', boxed(pg) == (W >= 900))
    check('the Ext ID’s hint: small, with a space under the number', css(pg, '.extwhat', 'fontSize') == '12px' and css(pg, '.extwhat', 'marginTop') == '4px')
    check('“at” is grey, and the role isn’t', css(pg, '.prole .hint', 'color') == css(pg, '.pcity', 'color') != css(pg, '.prole', 'color') and text(pg, '.prole .hint').strip() == 'at', text(pg, '.prole'))
    k = s.get(KNOW, [])
    check('how you know each other', k[:-1] == [['', f'Connected since {short(ago(30))}'], ['Met through', f'Frieda Lane introduced you · {short(ago(31))}'], ['How you met', 'At the pier Edit'], ['Events together', 'Record fair'], ['Met at', 'Record fair'],
      ['Boards', 'SYNC'], ['Introductions', 'You introduced them to Maya Moss']] and k[-1][0] == 'People you both know' and k[-1][1].endswith('2'), k)
    check('who introduced you, the board and the people you both know each open', all(pg.locator(x).count() == 1 for x in ('.psec a[href="#/m/frieda"]', 'a[href="#/boards/sync"]', 'a.common[href="#/m/ted/common"]')))
    check('your own list, never a team’s', 'Venues and bookers' in text(pg, '.plists') and 'Team list' not in m and pg.locator('.plists a[href="#/contacts/list/l1"]').count() == 1, text(pg, '.plists'))
    check('the two buttons, and no more', pg.locator('.phead .actions :is(a,button):visible').all_inner_texts() == ['Introduce', 'Save to phone'], pg.locator('.phead .actions').inner_text())
    check('the tabs, with how many notes', [' '.join(x.split()) for x in pg.locator('.persontabs [role=tab]').all_inner_texts()] == ['About', 'Notes 2'], pg.locator('.persontabs [role=tab]').all_inner_texts())
    check('notes are on their own tab', 'big room' not in m); fits(pg, 'connected'); shot(pg, 'Contact')
    cols = pg.evaluate("[...document.querySelectorAll('.ptwo > div')].map(d => d.getBoundingClientRect().left)")
    check('one column on a phone, two on a computer', cols[0] == cols[1] if W < 900 else cols[1] > cols[0] + 200, cols)
    tab(pg, 'Notes'); m = text(pg).replace('BOOKER', 'booker').replace('VENUES', 'venues')
    check('the Notes tab: tags and notes, the main one first', all(x in m for x in ('booker', 'venues', 'big room', 'small rooms')) and m.index('big room') < m.index('small rooms') and 'ted@post' not in m, m); fits(pg, 'notes'); shot(pg, 'Contactnotes')
    # nothing typed goes when the tab changes
    btn(pg, 'Tag').click(); pg.locator('.ctags input').fill('drums')
    btn(pg, 'Add a note').click(); pg.locator('.convform [contenteditable=true]').first.click(); pg.keyboard.type('Plays bass')
    tab(pg, 'About'); btn(pg, 'Edit').click(); pg.locator('.phow input').fill('On the ferry'); tab(pg, 'Notes')
    check('a note and a tag being typed are there after the other tab', 'Plays bass' in text(pg, '.convform') and pg.locator('.ctags input').input_value() == 'drums')
    pg.locator('.convform').get_by_role('button', name='Save', exact=True).click(); pg.wait_for_timeout(500)
    check('a saved note counts', 'Plays bass' in text(pg, '.convs') and '3' in text(pg, '#tab-notes'), text(pg, '#tab-notes'))
    tab(pg, 'About'); check('and so is how you met', pg.locator('.phow input').input_value() == 'On the ferry')
    pg.locator('.phow').get_by_role('button', name='Save', exact=True).click(); pg.wait_for_timeout(300)
    check('how you met is saved, and nothing else is sent with it', writes(pg, 'contact_notes') == [{'owner': ME, 'contact': TED, 'how_met': 'On the ferry'}] and 'On the ferry' in text(pg, '.phow'), writes(pg, 'contact_notes'))
    pg.locator('#tab-about').focus(); pg.keyboard.press('ArrowRight'); check('the arrow keys change tabs', pg.locator('.pnotes').is_visible() and pg.evaluate('document.activeElement.id') == 'tab-notes'); c.close()

    # ---------- nothing in any section ----------
    c, pg = opened(empty(full())); s = sections(pg)
    check('nothing to show: no heading over nothing', list(s) == [KNOW, 'On your lists'], s)
    check('only since when you’ve been connected, and your words to add', s.get(KNOW) == [['', f'Connected since {short(ago(30))}'], ['How you met', 'Not added yet. Add']], s)
    check('no failure is claimed', pg.locator('.partfailed').count() == 0 and text(pg, '#tab-notes').strip() == 'Notes'); shot(pg, 'Contact_empty'); c.close()

    # ---------- each read failing says so in its own place, and Try again mends it ----------
    RPC = lambda *f: 'window.__rpcFailIf = n => !window.__mend && %s.includes(n);' % json.dumps(f)
    TABLE = lambda *f: 'window.__tableFail = %s;' % json.dumps({x: True for x in f})
    mend = lambda pg: pg.evaluate('window.__mend = true; window.__tableFail = {}')
    CASES = [('birthday', RPC('my_contact_dates'), 'Birthday', None, '3 March'), ('emails', RPC('contact_emails'), 'Ways to reach Ted', None, 'ted@pier.example'), ('Ext ID', TABLE('contact_notes'), 'Your records', None, '0417'),
      ('boards', RPC('boards_together'), KNOW, 'Boards', 'SYNC'), ('events together', RPC('events_together'), KNOW, 'Events together', 'Record fair'), ('people you both know', RPC('common_connections'), KNOW, 'People you both know', '2'),
      ('introductions', TABLE('introductions'), KNOW, 'Met through', 'Frieda Lane'), ('where you met', TABLE('met_at'), KNOW, 'Met at', 'Record fair'), ('how it started', TABLE('first_links'), KNOW, None, 'Connected since'), ('lists', TABLE('list_members'), 'On your lists', None, 'Venues and bookers')]
    for what, init, heading, label, then in CASES:
        c, pg = opened(full(), init=init); place = pg.locator('main .psec', has=pg.locator('h2', has_text=heading)); said = place.locator('.partfailed')
        check(f'{what}: says it couldn’t load, under its own heading', said.count() == 1 and 'Couldn’t load this' in said.inner_text() and 'It’s probably your connection. Nothing’s been lost.' in said.inner_text(), text(pg))
        check(f'{what}: straight under the heading, never inside a row, and the only one', place.locator('.sechead + .partfailed').count() == 1 and place.locator('.partfailed').count() == 1 and pg.locator('.detail .partfailed').count() == 0 and pg.locator('.partfailed').count() == (2 if what == 'Ext ID' else 1))   # how you met comes with the Ext ID, and has its own heading
        check(f'{what}: the rest is there', 'Ted Bell' in text(pg) and pg.locator('.psec:visible').count() == 5, pg.locator('.psec:visible').count())
        mend(pg); said.get_by_role('button', name='Try again').click(); pg.wait_for_timeout(300)
        check(f'{what}: Try again shows it', then in place.inner_text() and said.count() == 0, place.inner_text())
        check(f'{what}: the focus stays in its place', pg.evaluate("h => { const s = document.activeElement.closest('.psec'); return !!s && s.querySelector('h2').textContent === h; }", heading), pg.evaluate('document.activeElement.outerHTML')[:200]); c.close()
    for what, init in (('where they work', RPC('member_work')), ('other roles', RPC('other_roles_of'))):
        c, pg = opened(full(), init=init); head = pg.locator('.phead')
        check(f'{what}: the main role stays, and the box is under the tabs, never among the lines under the name', 'Booker at Loud Cousins' in head.inner_text() and head.locator('.partfailed').count() == 0 and pg.locator('.pabout > .partfailed:first-child').count() == 1 and pg.locator('.partfailed').count() == 1 and pg.locator('.psec:visible').count() == 5, text(pg))
        if what == 'other roles': shot(pg, 'Contact_failed-head')
        mend(pg); btn(pg, 'Try again').click(); pg.wait_for_timeout(300); check(f'{what}: Try again', 'Also tour manager' in head.inner_text() and 'Pier Radio' in head.inner_text() and pg.locator('.partfailed').count() == 0 and pg.evaluate('document.activeElement !== document.body'), head.inner_text()); c.close()
    # two things under one heading: one box, and it reads both again
    c, pg = opened(full(), init=RPC('boards_together', 'common_connections')); place = pg.locator('main .psec', has=pg.locator('h2', has_text=KNOW))
    check('two things under one heading: one box', place.locator('.partfailed').count() == 1 and 'Record fair' in place.inner_text(), place.inner_text()); shot(pg, 'Contact_failed-some')
    btn(pg, 'Try again').click(); pg.wait_for_timeout(400); check('Try again that fails: one box still, read out, with the focus on it', pg.locator('.partfailed').count() == 1 and pg.locator('.partfailed[role=alert]').count() == 1 and pg.evaluate("!!document.activeElement.closest('.partfailed')"), pg.evaluate('document.activeElement.outerHTML')[:200])
    mend(pg); btn(pg, 'Try again').click(); pg.wait_for_timeout(400); check('and Try again brings both', 'SYNC' in place.inner_text() and place.locator('a.common').count() == 1 and pg.locator('.partfailed').count() == 0, place.inner_text()); c.close()
    c, pg = opened(full(), init=RPC('my_contact_dates', 'contact_emails', 'boards_together', 'events_together', 'common_connections', 'member_work', 'other_roles_of', 'pass_on_card') + TABLE('contact_notes', 'introductions', 'met_at', 'list_members', 'first_links', 'contact_tags', 'conversation_links'))
    check('all of them at once: the person, and one box under the tabs with no headings', 'Ted Bell' in text(pg) and pg.locator('.phead .avatar').count() == 1 and pg.locator('.partfailed:visible').count() == 1 and pg.locator('.pabout > .partfailed:first-child').is_visible() and pg.locator('.pabout h2:visible').count() == 0, text(pg)); check('Pass on doesn’t show when what they allow can’t be read', pg.locator('.phead .actions :is(a,button):visible').all_inner_texts() == ['Introduce', 'Save to phone'], text(pg, '.phead')); fits(pg, 'failed'); shot(pg, 'Contact_failed')
    tab(pg, 'Notes'); check('notes and tags that couldn’t load never look like none, and say so in one box', pg.locator('.pnotes .partfailed').count() == 1 and 'No notes yet' not in text(pg, '.pnotes') and text(pg, '#tab-notes').strip() == 'Notes', text(pg)); shot(pg, 'Contactnotes_failed')
    mend(pg); pg.locator('.notelist .partfailed button').click(); pg.wait_for_timeout(400); check('Try again brings the notes, their number and the tags', 'big room' in text(pg, '.convs') and '2' in text(pg, '#tab-notes') and pg.locator('.notetag').count() == 2 and pg.locator('.pnotes .partfailed').count() == 0, text(pg))
    tab(pg, 'About'); btn(pg, 'Try again').click(); pg.wait_for_timeout(500); check('and the one on About brings every heading', list(sections(pg)) == ['Birthday', 'Ways to reach Ted', 'Your records', KNOW, 'On your lists'] and pg.locator('.partfailed').count() == 0 and 'Also tour manager' in text(pg, '.phead'), sections(pg)); c.close()
    c, pg = opened(full(), '#/m/ted/notes', init=TABLE('contact_tags')); check('only the tags fail: the notes are there, with one box', 'big room' in text(pg, '.convs') and pg.locator('.pnotes .partfailed').count() == 1 and pg.locator('.detail .partfailed').count() == 0, text(pg)); shot(pg, 'Contactnotes_failed-tags')
    mend(pg); btn(pg, 'Try again', '.pnotes').click(); pg.wait_for_timeout(300); check('and Try again brings them', pg.locator('.notetag').count() == 2 and pg.locator('.partfailed').count() == 0, text(pg)); c.close()
    # a slow one says it's loading, in its place, and doesn't hold up the rest
    c, pg = opened(full(), init='window.__hold = { boards_together: true };'); wait_until(pg, "!!document.querySelector('.personpage')"); s = pg.locator('.psec', has=pg.locator('h2', has_text=KNOW))
    check('a slow read: the rest is there, and it says Loading', 'ted@post.example' in text(pg) and 'Loading…' in s.inner_text(), text(pg)); pg.evaluate("window.__release('boards_together')"); pg.wait_for_timeout(300)
    check('and then it’s there', 'SYNC' in s.inner_text() and 'Loading…' not in s.inner_text(), s.inner_text()); c.close()

    # ---------- how it started, from the pair's first link ----------
    def started(link=None, **k):
        c, pg = opened(full(introductions=[], connections=[conn(TED, **k)], first_links=[link] if link else [])); r = sections(pg)[KNOW][0][1]; c.close(); return r
    first = lambda **k: {'member_a': ME, 'member_b': TED, 'requester': ME, 'source': 'scan', 'event_id': None, 'face_id': None, 'face_owner': None, 'connection_id': 'c-20', 'created_at': ago(30), 'carried_over': False, **k}
    r = started(source='scan'); check('you scanned theirs', r == f'Connected since {short(ago(30))} You scanned Ted’s code · {short(ago(40))}', r)
    r = started(first(), source='app'); check('a scan’s own day, not the day it was accepted', r.endswith(f'You scanned Ted’s code · {short(ago(40))}'), r)
    r = started(first(connection_id='c-old', created_at=ago(200), requester=TED)); check('disconnected and connected again since: how it first started', r.endswith(f'Ted scanned your code · {short(ago(200))}'), r)
    r = started(first(face_id='w2', face_owner=TED), source='scan', face_id='w2', face_owner=TED); check('a work card is named', 'You scanned Ted’s Pier Radio card' in r, r)

    # ---------- the Ext ID ----------
    dlg = lambda pg: pg.locator('dialog.extdlg')
    def ext_open(pg): menu(pg); pg.locator('main .sheetmenu [role=menuitem]').first.click(); pg.wait_for_timeout(250)
    def ext_save(pg): dlg(pg).get_by_role('button', name='Save', exact=True).click(); pg.wait_for_timeout(300)
    def ext(pg, words): ext_open(pg); dlg(pg).locator('input').fill(words); ext_save(pg)
    c, pg = opened(full()); menu(pg); rows = [x.split('\n') for x in pg.locator('main .sheetmenu [role=menuitem]').all_inner_texts()]
    check('the menu: the Ext ID first', rows[0] == ['Change the Ext ID', 'Only you see it'] and [r[0] for r in rows[1:]] == ['Disconnect', 'Block Ted', 'Report Ted'], rows); shot(pg, 'Personmenu'); pg.keyboard.press('Escape')
    pg.evaluate("window.__MOCK.tables.contact_notes[0].ext_id = '0500'"); ext_open(pg)
    check('it opens with what’s saved now, not what the page had', dlg(pg).locator('input').input_value() == '0500'); shot(pg, 'Personmenu_extid'); ext_save(pg)
    check('nothing changed: nothing sent', writes(pg, 'contact_notes') == [] and pg.locator('dialog[open]').count() == 0)
    ext(pg, '  0600 '); check('a change is trimmed and sent on its own', writes(pg, 'contact_notes') == [{'owner': ME, 'contact': TED, 'ext_id': '0600'}] and sections(pg)['Your records'][0][1].startswith('0600'), writes(pg, 'contact_notes'))
    ext(pg, '\t07\t00\t'); check('tabs go before it’s saved', writes(pg, 'contact_notes')[-1]['ext_id'] == '07 00', writes(pg, 'contact_notes'))
    check('and what else you wrote stays', pg.evaluate('window.__MOCK.tables.contact_notes[0].how_met') == 'At the pier')
    ext(pg, ''); check('cleared: the section goes', writes(pg, 'contact_notes')[-1]['ext_id'] is None and 'Your records' not in sections(pg), sections(pg))
    ext_open(pg); check('a hundred characters at most', dlg(pg).locator('input').get_attribute('maxlength') == '100'); pg.evaluate('window.__upsertFail = { contact_notes: true }'); dlg(pg).locator('input').fill('7'); ext_save(pg); pg.wait_for_timeout(300)
    check('a save that fails: it stays open, with what you typed', dlg(pg).locator('input').input_value() == '7' and 'Something went wrong' in dlg(pg).inner_text()); c.close()
    c, pg = opened(full(), '#/m/jomarsh'); ext(pg, 'A1'); check('someone you aren’t connected to can have one', writes(pg, 'contact_notes') == [{'owner': ME, 'contact': JO, 'ext_id': 'A1'}] and 'Your records' in sections(pg), sections(pg)); c.close()
    c, pg = opened(full(), init=TABLE('contact_notes')); ext_open(pg); pg.wait_for_timeout(200)
    check('one that can’t be read can’t be saved over', dlg(pg).locator('input').is_disabled() and 'Nothing’s been lost.' in dlg(pg).inner_text()); ext_save(pg); check('nothing is sent', writes(pg, 'contact_notes') == [])
    mend(pg); dlg(pg).get_by_role('button', name='Try again').click(); pg.wait_for_timeout(300); check('Try again there reads it', dlg(pg).locator('input').input_value() == '0417'); c.close()
    c, pg = opened(full(), '#/person/' + OLI); box = pg.locator('main form label', has_text='Ext ID').locator('input'); check('someone not on the app has one too', box.input_value() == '88'); shot(pg, 'Offline_extid')
    box.fill('89'); btn(pg, 'Save').first.click(); pg.wait_for_timeout(300); check('and it saves', writes(pg, 'offline_contacts')[-1].get('ext_id') == '89', writes(pg, 'offline_contacts')); c.close()
    for what, at in (('deleted since', '00000000-0000-4000-8000-0000000000ee'), ('no id', 'nobody')):
        c, pg = opened(full(), '#/person/' + at); check(f'a link to someone not on the app, {what}: says so, with the way back', 'That page doesn’t exist'.replace('’', "'") in text(pg).replace('’', "'") and pg.locator('main a.backlink[href="#/contacts"]').count() == 1 and pg.locator('main form').count() == 0, text(pg)); c.close()
    c, pg = opened(full(), '#/person/' + OLI, init='window.__tableFail = { offline_contacts: true };'); check('one that can’t be read: couldn’t connect, never gone', "Couldn" in text(pg) and btn(pg, 'Try again').count() == 1, text(pg)); pg.evaluate('window.__tableFail = {}'); btn(pg, 'Try again').click(); pg.wait_for_timeout(500); check('and Try again opens it', pg.locator('main form label', has_text='Ext ID').count() == 1, text(pg)); c.close()
    c, pg = opened(full(), '#/person/' + OLI); btn(pg, 'Save').first.click(); pg.wait_for_timeout(300); check('not touched: not sent', 'ext_id' not in writes(pg, 'offline_contacts')[-1], writes(pg, 'offline_contacts')); c.close()

    # ---------- a form being filled in outlives a reload of its section ----------
    body, typed = '.convform [contenteditable=true]', lambda pg: pg.locator(body).inner_text().strip() if pg.locator(body).count() == 1 else None
    for path in ('#/m/ted/notes', '#/m/ted/note'):
        c, pg = opened(full(), path, init=TABLE('conversation_links'))
        if path.endswith('notes'): btn(pg, 'Add a note').click()
        pg.locator(body).click(); pg.keyboard.type('Plays bass'); pg.evaluate("window.__form = document.querySelector('.convform')")
        btn(pg, 'Try again', 'main .convs').click(); pg.wait_for_timeout(500); check(f'{path}: Try again that fails keeps the note being typed', typed(pg) == 'Plays bass' and pg.locator('.convs .partfailed').count() == 1, text(pg))
        if typed(pg) is None: c.close(); continue
        pg.locator(body).click(); pg.keyboard.press('End'); mend(pg); pg.evaluate("document.querySelector('.convs .partfailed button').click()"); pg.wait_for_timeout(500); pg.keyboard.type(' well')
        check(f'{path}: and one that works: the same form, its words and the cursor, with the notes', typed(pg) == 'Plays bass well' and pg.evaluate("window.__form === document.querySelector('.convform')") and 'big room' in text(pg, '.convs') and btn(pg, 'Add a note').count() == 0, text(pg))
        btn(pg, 'Save', '.convform').click(); pg.wait_for_timeout(500); check(f'{path}: saved once, and the form goes', [w['body'] for w in writes(pg, 'conversations')] == ['Plays bass well'] and pg.locator('.convform').count() == 0 and btn(pg, 'Add a note').count() == 1, text(pg)); c.close()
    c, pg = opened(full(), '#/m/ted/note'); pg.locator(body).click(); pg.keyboard.type('Plays bass'); more = lambda i, name: (pg.locator('.conv .moremenu > summary').nth(i).click(), pg.wait_for_timeout(200), pg.locator('.moremenu[open] .menu-pop button', has_text=name).click(), pg.wait_for_timeout(600))
    more(1, 'Pin this note'); check('another note pinned: the one being typed stays', typed(pg) == 'Plays bass' and len(calls(pg, 'note_pin')) == 1, text(pg))
    if typed(pg) is None: btn(pg, 'Add a note').click(); pg.wait_for_timeout(300)
    more(0, 'Edit'); forms = pg.locator('.convform'); forms.nth(1).locator('[contenteditable=true]').click(); pg.keyboard.press('End'); pg.keyboard.type(' Ask again')
    forms.nth(0).get_by_role('button', name='Cancel').click(); pg.wait_for_timeout(600); pg.locator('dialog.notelost .btn.danger').click(); pg.wait_for_timeout(500); check('one form cancelled: a note being changed stays, in its place', forms.count() == 1 and 'Ask again' in (typed(pg) or '') and btn(pg, 'Add a note').count() == 1 and pg.locator('.conv').count() == 1, text(pg)); c.close()
    c, pg = opened(full()); btn(pg, 'Edit').click(); pg.locator('.phow input').fill('On the ferry'); btn(pg, 'Introduce').first.click(); pg.wait_for_selector('.pintro form'); pg.locator('.pintro select').select_option(FRIEDA); btn(pg, 'Introduce', '.pintro').click(); pg.wait_for_timeout(700)
    check('introduced: the panel closes, and how you met, being typed, stays', len(calls(pg, 'introduce')) == 1 and pg.locator('.pintro form').count() == 0 and pg.locator('.phow input').count() == 1 and pg.locator('.phow input').input_value() == 'On the ferry', text(pg)); c.close()

    # ---------- a handle is looked up as it's written ----------
    x = full(); x['tables']['profiles'].insert(1, who(uid(0x91), 'axb', 'Axel', 'Byrne')); x['tables']['profiles'].append(who(uid(0x92), 'a_b', 'Abe', 'Brook'))
    for at, name in (('a_b', 'Abe Brook'), ('A_B', 'Abe Brook'), ('axb', 'Axel Byrne')): c, pg = opened(x, '#/m/' + at); check(f'/m/{at} opens {name}', text(pg, 'main h1') == name, text(pg)); c.close()
    for at in ('ax%25', 'ax*', 'ax%5C', 'j_marsh'):
        for end in ('', '/common', '/card'): c, pg = opened(x, '#/m/ted'); pg.evaluate("h => { location.hash = h; }", '#/m/' + at + end); pg.wait_for_timeout(900); check(f'/m/{at}{end} is nobody', T['en']['member.not_found'] in text(pg, 'body') and 'Axel' not in text(pg, 'body') and 'Jo Marsh' not in text(pg, 'body'), text(pg, 'body')); c.close()

    # ---------- nobody is said not to exist until a read says so ----------
    for end in ('', '/common', '/card'):
        for what, init in (('the profile', TABLE('profiles')), ('whether they’re available', RPC('member_away'))):
            m = full(); m['tables']['profiles'] = [q for q in m['tables']['profiles'] if what == 'the profile' or q['id'] != TED]; c, pg = opened(full(), '#/m/jomarsh'); pg.evaluate("([m, i]) => { window.__MOCK.tables.profiles.splice(0, 99, ...m); (0, eval)(i); }", [m['tables']['profiles'], init])
            pg.evaluate("h => { location.hash = h; }", '#/m/ted' + end); pg.wait_for_timeout(1200); check(f'/m/ted{end}, {what} can’t be read: Try again, and never that they don’t exist', T['en']['member.not_found'] not in text(pg, 'body') and btn(pg, 'Try again', 'body').count() == 1, text(pg, 'body')); c.close()

    # ---------- the buttons ----------
    c, pg = opened(full())
    with pg.expect_download() as d: btn(pg, 'Save to phone').click()
    v = open(d.value.path()).read(); check('Save to phone: every email and channel the page shows, and nothing only you see', all(x in v for x in ('ted@post.example', 'ted@loud.example', 'ted@pier.example', 'tedbooks', 'tedbell')) and '0417' not in v, v)
    btn(pg, 'Introduce').first.click(); pg.wait_for_timeout(300); check('Introduce opens the panel, with them in it', pg.locator('.pintro form').is_visible() and 'Ted Bell' in text(pg, '.pintro'))
    pg.locator('.pintro textarea').fill('You both play bass'); shot(pg, 'Contact_introduce'); btn(pg, 'Introduce').first.click(); btn(pg, 'Introduce').first.click(); pg.wait_for_timeout(200); check('closed and opened: what was typed is there', pg.locator('.pintro textarea').input_value() == 'You both play bass'); c.close()
    c, pg = opened(full(), init=RPC('contact_emails')); files = []; pg.on('download', lambda d: files.append(d)); btn(pg, 'Save to phone').click(); pg.wait_for_selector('.flash'); pg.wait_for_timeout(200)
    check('emails that can’t be read: no file with them missing', not files and 'Couldn’t load this.' in text(pg, '.flash')); c.close()
    c, pg = opened(full()); btn(pg, 'Add to a list').click(); pg.wait_for_selector('dialog[open]'); check('Add to a list opens your lists', 'Which list?' in text(pg, 'dialog[open]') and 'Venues and bookers' in text(pg, 'dialog[open]')); pg.keyboard.press('Escape'); c.close()

    # ---------- not connected ----------
    c, pg = opened(full(), '#/m/jomarsh'); s, m = sections(pg), text(pg); k = s.get(MIGHT, [])
    check('not connected: Ask to connect, and what comes later', btn(pg, 'Ask to connect').count() == 1 and 'Contact details will show once you’re connected.' in m, m)
    check('no contact details are asked for or shown', not calls(pg, 'contact_emails') and not calls(pg, 'my_contact_dates') and btn(pg, 'Save to phone').count() == 0 and btn(pg, 'Introduce').count() == 0 and 'Ways to reach' not in str(s))
    check('how you might know each other: an event only where their name is on the guest list, and still to come', [x[0] for x in k] == ['', 'People you both know', 'Boards', 'Events'] and k[0][1] == 'On the app, not connected yet' and k[3][1] == 'Both going to White shirt party', k)
    check('their mark isn’t the pink one', pg.locator('.phead .badge.asked').count() == 1 and pg.locator('.badge.link').count() == 0); fits(pg, 'not connected'); shot(pg, 'Notconnected')
    tab(pg, 'Notes'); btn(pg, 'Add a note').click(); pg.locator('.convform [contenteditable=true]').first.click(); pg.keyboard.type('Plays bass'); tab(pg, 'About')
    btn(pg, 'Ask to connect').click(); pg.wait_for_selector('.askbox'); pg.wait_for_timeout(300); m = text(pg)
    check('asked: Sent, when, and Cancel request, in the button’s place', all(x in m for x in ('Sent', 'You asked to connect on', 'Cancel request', 'You’re both on SYNC')) and btn(pg, 'Ask to connect').count() == 0 and pg.evaluate("document.activeElement.matches('.askbox')"), m); shot(pg, 'Scansent')
    tab(pg, 'Notes'); check('and a note being typed is still there', 'Plays bass' in text(pg, '.convform')); c.close()
    c, pg = opened(empty(full()), '#/m/jomarsh'); s = sections(pg); check('nothing in common: only where you stand', s == {MIGHT: [['', 'On the app, not connected yet']]}, s); shot(pg, 'Notconnected_empty'); c.close()
    c, pg = opened(full(), '#/m/jomarsh', init=TABLE('rsvps')); check('events you’re both going to can’t be read: says so', pg.locator('.partfailed').count() == 1 and pg.locator('.psec', has=pg.locator('h2', has_text=MIGHT)).locator('.sechead + .partfailed').count() == 1, sections(pg)); c.close()
    c, pg = opened(full(), '#/m/jomarsh', init=RPC('boards_together', 'common_connections', 'other_roles_of') + TABLE('rsvps', 'introductions')); check('one under the tabs for what’s under the name, one under the heading, and Ask to connect is still there', pg.locator('.partfailed:visible').count() == 2 and pg.locator('.pabout > .partfailed').count() == 1 and btn(pg, 'Ask to connect').count() == 1, text(pg)); shot(pg, 'Notconnected_failed'); c.close()
    x = full(); x['rpc']['common_connections'] = {'count': 1, 'people': [card(FRIEDA)]}; c, pg = opened(x, '#/m/jomarsh'); check('one person you both know: their picture and name', 'Frieda Lane' in text(pg, 'a.common') and pg.locator('a.common .avatar').count() == 1, text(pg, 'a.common'))
    pg.locator('a.common').click(); pg.wait_for_timeout(300); check('and the list opens', 'Frieda Lane' in text(pg) and '/m/jomarsh/common' in pg.url); c.close()
    saved = lambda id: [{'owner': ME, 'member': id, 'removed_at': None}]
    c, pg = opened(full(saved_contacts=saved(JO)), '#/m/jomarsh'); check('saved: said, and Ask to connect stays', 'In your contacts' in text(pg) and btn(pg, 'Ask to connect').count() == 1 and pg.locator('.savecontact').count() == 0); shot(pg, 'Notconnected_saved'); c.close()
    # they asked you
    asked = lambda: full(connections=[conn(SAM, 'pending', mine=False, at=ago(1), message='From the pier show')])
    c, pg = opened(asked(), '#/m/samito'); m = text(pg); check('they asked you: their words, Accept, Not now, and what each does', all(x in m for x in ('Connect with Sam?', 'From the pier show', 'Accept', 'Not now', 'You’ll both see what the other shares.', 'Sam isn’t told if you press Not now.')) and btn(pg, 'Ask to connect').count() == 0, m); fits(pg, 'asked you'); shot(pg, 'Notconnected_askedyou')
    btn(pg, 'Not now').click(); pg.wait_for_timeout(700); check('Not now: the page as it is for anyone', len(calls(pg, 'connection_decline')) == 1 and btn(pg, 'Ask to connect').count() == 1 and btn(pg, 'Accept').count() == 0, text(pg)); c.close()
    c, pg = opened(asked(), '#/m/samito'); btn(pg, 'Accept').click(); pg.wait_for_timeout(700); check('Accept: connected, with the focus on it', 'Connected since' in text(pg) and pg.evaluate("document.activeElement.matches('.linked')"), text(pg)); c.close()
    # how it started, when it was a scan of your code
    x = asked(); x['tables']['connections'][-1]['source'] = 'scan'; c, pg = opened(x, '#/m/samito')
    check('they scanned your code: how it started, over the answers', ' '.join(text(pg, '.askbox .detail').split()).lower() == f'how it started sam scanned your code · {short(ago(1))}'.lower() and top(pg, '.askbox .detail') < top(pg, '.askbox .btns'), text(pg, '.askbox')); shot(pg, 'Notconnected_askedyou-scan'); c.close()
    # they'd said yes before you cancelled
    x = full(connections=[conn(SAM, 'pending', at=ago(1))]); c, pg = opened(x, '#/m/samito'); check('while it’s out: no box round a phone’s page', boxed(pg) == (W >= 900))
    pg.evaluate("Object.assign(window.__MOCK.tables.connections.find(c => c.addressee === '%s'), { status: 'accepted', accepted_at: new Date().toISOString() })" % SAM)
    btn(pg, 'Cancel request').click(); pg.wait_for_selector('dialog[open]'); btn(pg, 'Cancel request', 'dialog[open]').click(); pg.wait_for_selector('.pabout > .pask .askbox')
    check('a late yes: a clear gap under the box', pg.evaluate("() => { const h = [...document.querySelectorAll('.pabout .psec h2')].find(x => x.getClientRects().length); return h.getBoundingClientRect().top - document.querySelector('.pabout > .pask').getBoundingClientRect().bottom; }") >= 26, text(pg)); shot(pg, 'Scansent_toolate'); c.close()
    # only a name
    def named(**k):
        x = full(contact_notes=[{'owner': ME, 'contact': NIA, 'how_met': 'At the fair', 'ext_id': '9'}], saved_contacts=saved(NIA), **k); x['rpc']['member_names'] = [{'id': NIA, 'first_name': 'Nia', 'last_name': 'Vale', 'avatar_path': None}]; return x
    c, pg = opened(named(), '#/m/' + NIA); s = sections(pg); check('a name only: the same page, with what’s yours', 'Nia Vale' in text(pg) and s['Your records'][0][1].startswith('9') and ['How you met', 'At the fair'] in s[MIGHT] and 'SYNC' in str(s) and btn(pg, 'Ask to connect').count() == 1, s); shot(pg, 'Notconnected_nameonly'); c.close()

    # ---------- someone whose details aren't available ----------
    SHARED = ('boards_together', 'common_connections', 'events_together', 'other_roles_of', 'contact_emails')
    none_shared = lambda pg: not [f for f in SHARED if calls(pg, f)] and not any(x in text(pg) for x in ('SYNC', 'both know', 'Record fair', 'White shirt'))
    for what, x in (('connected', full(met_at=[])), ('saved', full(met_at=[], connections=[], saved_contacts=saved(TED)))):
        x['heldMembers'] = [TED]; c, pg = opened(x, '#/m/' + TED); m = text(pg)
        check(f'{what}, details not available: the name, your notes and your records', all(w in m for w in ('Ted Bell', 'Ted’s details aren’t available right now.', 'Your notes are still here.', 'big room', '0417')), m)
        check(f'{what}: nothing the two of you share is asked for or shown', none_shared(pg), m); fits(pg, 'not available'); check(f'{what}, details not available: no box round a phone’s page either', boxed(pg) == (W >= 900)); shot(pg, 'Contact_notavailable' + ('' if what == 'connected' else '-saved')); c.close()
    x = full(met_at=[], connections=[]); x['heldMembers'] = [TED]; x['blocks'] = [{'member': TED, 'blocked_at': ago(3)}]; c, pg = opened(x, '#/m/' + TED)
    check('one you’ve blocked, the same', 'You’ve blocked Ted' in text(pg) and none_shared(pg) and boxed(pg) == (W >= 900), (calls(pg, 'boards_together'), text(pg))); shot(pg, 'Blocked_notavailable'); c.close()
    x = full(connections=[]); x['blocks'] = [{'member': JO, 'blocked_at': ago(3)}]; c, pg = opened(x, '#/m/jomarsh'); check('one you’ve blocked: no box round a phone’s page either', 'You’ve blocked Jo' in text(pg) and boxed(pg) == (W >= 900), text(pg)); check('and of what you share, only the boards', 'SYNC' in text(pg) and 'both know' not in text(pg).lower() and 'White shirt' not in text(pg) and not calls(pg, 'common_connections'), text(pg)); shot(pg, 'Blocked'); c.close()
    c, pg = opened(named(), '#/m/' + NIA, init=RPC('member_away')); check('whether they’re available can’t be read: that’s said, and nothing shared is shown', pg.locator('.partfailed').count() == 1 and none_shared(pg), text(pg))
    mend(pg); pg.locator('.partfailed button').click(); pg.wait_for_timeout(600); check('Try again: the page', 'SYNC' in text(pg), text(pg)); c.close()
    x = full(); x['heldMembers'] = [TED]; c, pg = opened(x, '#/m/' + TED + '/common'); check('nor by the address of the people you both know', 'Frieda' not in text(pg) and 'aren’t available' in text(pg), text(pg)); c.close()
    # to the one who's blocked, the page is what it was
    x = full(); x['blockedBy'] = [JO]; c, pg = opened(x, '#/m/jomarsh'); a = text(pg); c.close(); c, pg = opened(full(), '#/m/jomarsh'); check('someone who has blocked you: the page is the same', a == text(pg), a); c.close()

    # ---------- every box the page can be: none of them framed on a phone ----------
    FORMER = uid(0x90)
    def held(**k): x = full(met_at=[], **k); x['heldMembers'] = [TED]; return x
    def gone(): x = full(); x['tables']['former_contacts'] = [{'owner': ME, 'member': FORMER, 'name': 'Rae Finch'}]; x['rpc']['former_members'] = [FORMER]; return x
    def blocked(m, who): m['blocks'] = [{'member': who, 'blocked_at': ago(3)}]; return m
    outer = lambda pg: pg.evaluate("[...document.querySelectorAll('main section')].filter(x => !x.parentElement.closest('section')).map(x => [x.className, getComputedStyle(x).borderTopWidth, getComputedStyle(x).borderLeftWidth])")
    for what, x, path, init, sel in (
        ('connected', full(), '#/m/ted', '', '.personpage'), ('not connected', full(), '#/m/jomarsh', '', '.personpage'), ('saved', full(saved_contacts=saved(JO)), '#/m/jomarsh', '', '.personpage'),
        ('you asked them', full(connections=[conn(SAM, 'pending', at=ago(1))]), '#/m/samito', '', '.personpage'), ('they asked you', asked(), '#/m/samito', '', '.personpage'),
        ('a name only', named(), '#/m/' + NIA, '', '.personpage.nameonly'), ('a name only, and whether they’re available can’t be read', named(), '#/m/' + NIA, RPC('member_away'), '.personpage.nameonly'),
        ('blocked', blocked(full(connections=[]), JO), '#/m/jomarsh', '', '.personpage'), ('blocked and not available', blocked(held(connections=[]), TED), '#/m/' + TED, '', '.personpage.nameonly'),
        ('connected and not available', held(), '#/m/' + TED, '', '.awayperson'), ('saved and not available', held(connections=[], saved_contacts=saved(TED)), '#/m/' + TED, '', '.awayperson'),
        ('they asked you and aren’t available', held(connections=[conn(TED, 'pending', mine=False)], conversations=[], conversation_links=[]), '#/m/' + TED, '', '.awayask'),
        ('not available, and nothing to do with you', held(connections=[], contact_notes=[], contact_tags=[], introductions=[], list_members=[], conversations=[], conversation_links=[]), '#/m/' + TED, '', '.holdcard'),
        ('no longer on the app', gone(), '#/m/' + FORMER, '', '.keptcontact'), ('nobody by that name', full(), '#/m/nobody', '', '.card'), ('it can’t be read', full(), '#/m/ted', TABLE('connections'), '[role=alert]')):
        c, pg = opened(x, path, init=init, ready='main section'); o = outer(pg)
        check(f'{what}: the page it should be', pg.locator('main section' + sel).count() == 1 and len(o) == 1, (o, text(pg)[:200]))
        check(f'{what}: ' + ('no frame on a phone' if W < 900 else 'framed on a computer'), all((n != '0px') == (W >= 900) for y in o for n in y[1:]), o); fits(pg, what); shot(pg, 'Frame_' + sel.strip('.[]').replace('.', '-').replace('=', '-') + '_' + str(len(what))); c.close()

    # ---------- addresses ----------
    c, pg = opened(full(), '#/m/ted/notes'); check('the address of the Notes tab', pg.locator('.pnotes').is_visible() and pg.locator('.convform').count() == 0); c.close()
    c, pg = opened(full(), '#/m/ted/note'); check('and with a new note open', pg.locator('.pnotes .convform').is_visible() and 'convform' in pg.evaluate("(document.activeElement.closest('form') || {}).className || ''")); shot(pg, 'Contactnotes_new'); c.close()
    c, pg = opened(full(), '#/m/ted/introduce'); check('and Introduce', pg.locator('.pintro form').is_visible()); c.close()
    c, pg = opened(full(), '#/m/ted/anything'); check('anything else is the page', 'Ted Bell' in text(pg) and pg.locator('.pabout').is_visible()); c.close()
    c, pg = opened(full(), '#/m/' + TED); check('by id, and the way back is to Contacts', 'Ted Bell' in text(pg) and text(pg, '.backlink') == 'Contacts'); c.close()
    c, pg = opened(full(), '#/search/ted'); pg.evaluate("location.hash = '#/m/ted'"); pg.wait_for_timeout(500); check('from a search, back to it', text(pg, '.backlink') == 'Search' and pg.locator('.backlink').get_attribute('href') == '#/search/ted', pg.locator('.backlink').get_attribute('href')); c.close()

    # words typed on the search page are its address too: back to them, and never for the next member on this page
    back = lambda pg: pg.locator('.backlink').get_attribute('href') if pg.locator('.backlink').count() else None
    c, pg = opened(full(), '#/search'); pg.locator('.searchpage input[type=search]').fill('ted'); pg.wait_for_timeout(700); pg.evaluate("location.hash = '#/m/ted'"); pg.wait_for_selector('.personpage'); pg.wait_for_timeout(500)
    check('words typed, then a person: back to those words', back(pg) == '#/search/ted', back(pg)); c.close()
    c, pg = opened(full(), '#/search/ted'); pg.evaluate("location.hash = '#/m/ted'"); pg.wait_for_selector('.personpage'); pg.wait_for_timeout(500); had = back(pg)
    pg.evaluate("window.__samePage = 1; window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null)"); pg.wait_for_timeout(400)
    pg.evaluate("w => { window.__MOCK.session = { user: { id: w, email: 'jo@example.com' } }; window.__authCb('SIGNED_IN', window.__MOCK.session); }", JO); pg.wait_for_timeout(1500)
    if pg.evaluate("location.hash") != '#/m/ted': pg.evaluate("location.hash = '#/m/ted'"); pg.wait_for_timeout(1200)
    check('the next member on this page: the way back holds no words of the last one', had == '#/search/ted' and pg.evaluate('window.__samePage') == 1 and back(pg) == '#/contacts', [had, back(pg), pg.url, text(pg)[:200]]); c.close()

    # ---------- the database without the new calls, and signing out ----------
    MISSING = "window.__rpcError = Object.fromEntries(['boards_together', 'other_roles_of'].map(f => [f, { code: 'PGRST202', message: 'Could not find the function', status: 404 }]));"
    c, pg = opened(full(contact_notes=[{'owner': ME, 'contact': TED, 'how_met': 'At the pier'}]), init=MISSING); check('a database without them: the page, and nothing claims to have failed', pg.locator('.partfailed').count() == 0 and 'Booker at Loud Cousins' in text(pg) and 'Boards' not in str(sections(pg)), text(pg)); c.close()
    c, pg = opened(full(), init='window.__hold = { contact_emails: true };'); wait_until(pg, "!!document.querySelector('.personpage')")
    pg.evaluate("window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null)"); pg.wait_for_timeout(200); pg.evaluate("window.__release('contact_emails')"); pg.wait_for_timeout(300); check('signed out while a part was loading: nothing of theirs is drawn', 'ted@post.example' not in text(pg, 'body')); c.close()

    # ---------- the other languages ----------
    for lang in ('ja', 'es-419'):
        for name, path in (('Contact', '#/m/ted'), ('Notconnected', '#/m/jomarsh')):
            c, pg = opened(full(), path, lang=lang); fits(pg, f'{lang} {name}'); check(f'{lang} {name}: its own words', T[lang]['person.about'] in text(pg) and 'People you both know' not in text(pg), text(pg)); shot(pg, f'{name}-{lang}')
            if name == 'Contact': menu(pg); shot(pg, f'Personmenu-{lang}'); pg.keyboard.press('Escape'); tab(pg, T[lang]['notes.heading']); shot(pg, f'Contactnotes-{lang}')
            c.close()
        c, pg = opened(asked(), '#/m/samito', lang=lang); fits(pg, f'{lang} asked you'); shot(pg, f'Notconnected_askedyou-{lang}'); c.close()
        c, pg = opened(full(connections=[conn(SAM, 'pending', at=ago(3), source='scan')]), '#/m/samito', lang=lang); fits(pg, f'{lang} sent'); shot(pg, f'Scansent-{lang}'); c.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
