# Ticket 14: business notes, from a row on Business contacts (#/b/<handle>/contacts).
#  - the notes count on a row opens that person's business notes (and a Notes row action, so 0 notes can get a first
#    one): an app dialog, newest first, each with its date, text and writer ("A former member" when the writer has gone)
#  - one line says who can read them: the business's team, never the person they're about
#  - add a note: text (counter), a date that defaults to today and can be set back, Save; the dialog stays open and the
#    row's count updates (the table's rows load again). Errors by SQLSTATE; anything else keeps the typed text
#  - someone who took themselves out: the notes there are, no add box, and why
#  - Delete only where the database says so (can_delete), after an app dialog
#  - a guest known only through an invite gets a new row id with their first note: nothing holds on to the old one
#  - a failed load says so with Try again, never "No notes yet"
#  - a date later than today is refused before sending, and the database's 'note date' answer says the same
#  - your own row never shows (you follow the business too), and asking for notes about yourself is refused
#  - a team member who can't manage its events never sees, or notes, a guest known only through an invite
#  - signed in as the person the notes are about: none of them anywhere they can reach, while their own notes show
#  - note text never goes in the URL, localStorage or tracking
# FS_TEST_PORT=<port> python3 tools/biznotes_check.py [width]
from chrome import CHROME, BASE
from fake_audio import FAKE, ON, PLAYED
from playwright.sync_api import sync_playwright
import json, sys, copy
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
stub = open('tools/stub-supabase.js').read()
U = lambda n: '00000000-0000-4000-8000-0000000000%02d' % n
BIZ = U(90)
G2 = U(52)
INV, NEWID, OLA = U(63), U(64), U(61)
SAM = {'id': U(2), 'handle': 'sam', 'first_name': 'Sam', 'last_name': 'Rivera', 'city': 'LA', 'roles': 'Radio'}
JO = {'id': 'p1', 'handle': 'jo', 'first_name': 'Jo', 'last_name': 'Marsh', 'city': 'Auckland', 'roles': 'Music supervisor', 'avatar_path': None}
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'roles': 'Connector', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
def row(i, kind, name, links, notes=0, left=False, handle=None, **extra):
    first, _, last = name.partition(' ')
    return dict({'id': i, 'kind': kind, 'handle': handle, 'first_name': first if kind == 'member' else None, 'last_name': last if kind == 'member' else None,
                 'name': name, 'aka': None, 'roles': None, 'city': 'Auckland', 'avatar_path': None, 'business': None, 'business_handle': None,
                 'email': None, 'email_hidden': True, 'since': '2026-10-01T00:00:00Z', 'links': links, 'notes': notes, 'left': left, 'can_add': kind == 'member' and not left}, **extra)
ADDED = {'type': 'added', 'by_id': SAM['id'], 'by_name': 'Sam Rivera', 'at': '2026-11-01T00:00:00Z', 'via_list': None}
PEOPLE = [
    row('p1', 'member', 'Jo Marsh', [{'type': 'follower', 'since': '2026-09-01T00:00:00Z'}], handle='jo'),
    row('p4', 'member', 'Kai Moana', [ADDED], left=True, handle='kai'),
    # a guest known only through Sam's invite: the row's id is Sam's contact id until the first note stores them
    row(INV, 'not_on_app', 'Mia Stone', [{'type': 'guest', 'events': 1, 'last_event': None}, {'type': 'not_on_app'}], _guest_id=NEWID),
    row(OLA, 'not_on_app', 'Ola Ruiz', [ADDED, {'type': 'not_on_app'}]),
    # you, a teammate who also follows the business: the database never gives you your own row
    row('u1', 'member', 'Tim Bern', [{'type': 'follower', 'since': '2026-09-01T00:00:00Z'}], handle='timbern')]
NOTES = [
    {'id': 'n1', 'person': 'p1', 'noted_on': '2026-11-20', 'body': 'Loves vinyl reissues', 'author_id': SAM['id'], 'created_at': '2026-11-20T01:00:00Z'},
    {'id': 'n2', 'person': 'p1', 'noted_on': '2026-10-02', 'body': 'Met at the showcase', 'author_id': 'gone', 'created_at': '2026-10-02T01:00:00Z'},
    {'id': 'n3', 'person': 'p1', 'noted_on': '2026-11-25', 'body': 'Wants the spring sampler\nand the B-sides', 'author_id': 'u1', 'created_at': '2026-11-25T01:00:00Z'}]
SECRET = 'Prefers calls after six'
def mock(role='admin', uid='u1'):
    T = {'profiles': [me, SAM, JO], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}}],
         'businesses': [{'id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'city': 'Auckland', 'logo_path': None, 'parent_id': None, 'links': [], 'description': ''}],
         'business_members': [{'business_id': BIZ, 'profile_id': 'u1', 'role': role}, {'business_id': BIZ, 'profile_id': SAM['id'], 'role': 'team'}],
         'business_follows': [], 'events': [], 'rsvps': [], 'event_organizers': [], 'connections': [], 'offline_contacts': [], 'work_emails': [],
         'lists': [{'id': G2, 'owner': None, 'business_id': BIZ, 'name': 'Northside VIPs'}], 'list_members': [],
         'conversations': [], 'conversation_links': []}
    return {'session': {'user': {'id': uid, 'email': uid + '@example.com'}}, 'tables': T, 'sounds': {uid: ON}, 'bizContacts': {BIZ: copy.deepcopy(PEOPLE)}, 'bizNotes': {BIZ: copy.deepcopy(NOTES)},
            'rpc': {'am_i_admin': False, 'my_signup': None, 'intros_for_me': [], 'my_contact_tag_names': [], 'business_follower_count': 1, 'business_boards': [],
                    'business_wire_summary': None, 'my_boards': {'mine': [], 'other': []},
                    'business_inbox_page': {'counts': {'open': 0, 'done': 0, 'all': 0}, 'total': 0, 'kinds': {}, 'rows': []},
                    'my_network': {'me': 'u1', 'people': [], 'contacts': [], 'events': [], 'met': [], 'intros': []}}}
errs, popups = [], []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:300]))
    if not ok: errs.append(f'{W}: ' + name)
def open_page(b, m, hsh, init='', wait='main .dt [data-id]'):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, locale='en')
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.on('pageerror', lambda e: errs.append(f'{W}: pageerror {hsh}: ' + str(e)))
    pg.on('dialog', lambda d: (popups.append(d.type + ': ' + d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector(wait, timeout=8000); pg.wait_for_timeout(900)
    return ctx, pg
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
TBL = '.dt[data-table^="bizcontacts"]'
nd = lambda pg: pg.locator('dialog.biznotes[open]')
text = lambda loc: ' '.join(loc.inner_text().split()) if loc.count() else ''
bodies = lambda pg: [x.strip() for x in nd(pg).locator('.bizn-body').all_inner_texts()]
lastflash = lambda pg: (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
def count_of(pg, i):
    # the count on the row: the Notes column on a wide screen, the Notes button on a phone
    loc = pg.locator(f'{TBL} [data-id="{i}"] ' + ('.bizc-notesbtn .num' if PHONE else '.bizc-notes'))
    return loc.inner_text().strip() if loc.count() else None
def open_notes(pg, i):
    pg.locator(f'{TBL} [data-id="{i}"] ' + ('.bizc-notesbtn' if PHONE else '.bizc-notes')).click()
    pg.wait_for_selector('dialog.biznotes[open]', timeout=4000); pg.wait_for_timeout(500)
# a call straight to the database, past the screens (the stub client, as the signed-in person); answers the SQLSTATE or 'ok'
def call(pg, fn, args):
    return pg.evaluate("async ([f, a]) => { const m = await import('./vendor/supabase-js-2.49.4.js'); const r = await m.createClient('x', 'y').rpc(f, a); return r.error ? r.error.code : 'ok'; }", [fn, args])
def save(pg, wait=700):
    nd(pg).locator('button[type=submit]').click(); pg.wait_for_timeout(wait)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. Opening a person's notes: newest first, date, text and writer; who can read them
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts'); pg.evaluate(FAKE)
    check('your own row never shows, nor counts', pg.locator(f'{TBL} [data-id="u1"]').count() == 0
          and ' '.join(pg.locator(f'{TBL} .dt-chip[data-status="all"]').inner_text().split()) == 'All 4', pg.locator(f'{TBL} .dt-chip[data-status="all"]').inner_text())
    check('the row shows how many notes', count_of(pg, 'p1') == '3' and count_of(pg, OLA) == '0', [count_of(pg, 'p1'), count_of(pg, OLA)])
    check('a Notes row action on every row, even with 0 notes', all(pg.locator(f'{TBL} [data-id="{i}"] .bizc-notesbtn').count() == 1 for i in ('p1', 'p4', INV, OLA)))
    opener = pg.locator(f'{TBL} [data-id="p1"] ' + ('.bizc-notesbtn' if PHONE else '.bizc-notes'))
    opener.focus(); open_notes(pg, 'p1')
    d = nd(pg)
    check('an app dialog about them', d.count() == 1 and 'notes about jo marsh' in text(d.locator('h2')).lower(), text(d))
    check('asks for their notes, once', rpcs(pg, 'business_notes_list') == [{'p_business': BIZ, 'p_person': 'p1'}], rpcs(pg, 'business_notes_list'))
    check('says who can read them', 'Only Northside Records’s team can read these. The person they’re about can’t.' in text(d), text(d))
    check('newest first', bodies(pg) == ['Wants the spring sampler\nand the B-sides', 'Loves vinyl reissues', 'Met at the showcase'], bodies(pg))
    heads = [' '.join(x.split()) for x in d.locator('.bizn-head').all_inner_texts()]
    day = lambda iso: pg.evaluate(f"new Intl.DateTimeFormat('en', {{ day: 'numeric', month: 'short', year: 'numeric' }}).format(new Date('{iso}T12:00:00'))")
    check('each with its date and writer', heads[0].startswith(day('2026-11-25') + ' · Tim Bern') and heads[1].startswith(day('2026-11-20') + ' · Sam Rivera')
          and heads[2].startswith(day('2026-10-02') + ' · A former member'), heads)
    check('an admin can delete any of them', d.locator('.bizn-del').count() == 3)
    ta, dt = d.locator('textarea'), d.locator('input[type=date]')
    today = pg.evaluate("(() => { const x = new Date(); return new Date(x.getTime() - x.getTimezoneOffset() * 60000).toISOString().slice(0, 10); })()")
    check('an add box: text, and a date that starts at today', ta.count() == 1 and ta.get_attribute('maxlength') == '2000' and dt.input_value() == today and dt.get_attribute('max') == today, dt.input_value() if dt.count() else '')
    check('Save', d.locator('button[type=submit]').inner_text().strip() == 'Save note')
    check('fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/biznotes_{W}.png')
    # nothing typed: says so, sends nothing
    save(pg, 300)
    check('empty: says so, nothing sent', 'Write something first.' in text(d) and not rpcs(pg, 'business_note_add'), text(d))
    # a note, dated back
    ta.fill('Asked about sync for the film');
    check('a counter', '29 / 2000' in text(d), text(d))
    dt.fill('2026-12-01')
    n0 = len(rpcs(pg, 'business_contacts_table'))
    save(pg)
    check('sent with the row\'s id and the date', rpcs(pg, 'business_note_add') == [{'p_business': BIZ, 'p_person': 'p1', 'p_body': 'Asked about sync for the film', 'p_noted_on': '2026-12-01'}], rpcs(pg, 'business_note_add'))
    check('... and plays one, with sound on; the empty one before it none', pg.evaluate(PLAYED) == 1, pg.evaluate(PLAYED))
    check('the dialog stays open with the note at the top, the box empty again', nd(pg).count() == 1 and bodies(pg)[0] == 'Asked about sync for the film' and len(bodies(pg)) == 4
          and ta.input_value() == '' and dt.input_value() == today, bodies(pg))
    check('the table\'s rows load again behind it', len(rpcs(pg, 'business_contacts_table')) > n0)
    # Close: focus back on the row, the count up to date
    d.locator('button.bizn-close').click(); pg.wait_for_timeout(500)
    check('Close shuts it', nd(pg).count() == 0)
    check('the row\'s count updated, without loading the page again', count_of(pg, 'p1') == '4' and pg.evaluate('performance.getEntriesByType("navigation").length') == 1, count_of(pg, 'p1'))
    check('focus back on that row\'s notes', pg.evaluate("(() => { const a = document.activeElement; return !!a && !!a.closest('[data-id=\"p1\"]') && /bizc-notes/.test(a.className); })()"))
    ctx.close()

    # 2. Saving fails: the message follows the database, the typed text stays
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    open_notes(pg, 'p1'); d = nd(pg)
    d.locator('textarea').fill(SECRET)
    for code, msg in (('P0002', 'They’re no longer in this business’s contacts.'), ('P0001', 'They’ve taken themselves out of this business, so no new notes.'),
                      ('22023', 'A note can be 1 to 2,000 characters.')):
        pg.evaluate("c => { window.__MOCK.rpc.business_note_add = { __error: { code: c, message: 'x' } }; }", code)
        save(pg, 500)
        check(f'{code}: says so, text kept', msg in text(d) and d.locator('textarea').input_value() == SECRET, text(d))
    k = len(rpcs(pg, 'business_note_add'))
    pg.evaluate("delete window.__MOCK.rpc.business_note_add")
    d.locator('input[type=date]').fill('2099-01-01'); save(pg, 400)
    check('a date later than today: refused before sending, text kept', 'The date can’t be later than today.' in text(d) and len(rpcs(pg, 'business_note_add')) == k
          and d.locator('textarea').input_value() == SECRET, text(d))
    d.locator('input[type=date]').fill('2026-12-01')
    pg.evaluate("window.__MOCK.rpc.business_note_add = { __error: { code: '22023', message: 'note date' } }")
    save(pg, 500)
    check('the database saying so: the same line', 'The date can’t be later than today.' in text(d) and 'characters' not in text(d), text(d))
    pg.evaluate("delete window.__MOCK.rpc.business_note_add; window.__rpcFailIf = n => n === 'business_note_add' && !window.__ok;")
    save(pg, 1800)
    check('anything else: the plain failure line, text kept', 'The note couldn’t be saved. Try again.' in text(d) and d.locator('textarea').input_value() == SECRET, text(d))
    pg.evaluate('window.__ok = true; window.__rpcSlow = { business_note_add: 1500 }')
    k = len(rpcs(pg, 'business_note_add'))
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(150)
    d.locator('button[type=submit]').click(); pg.keyboard.press('Escape'); pg.wait_for_timeout(150)
    check('while saving: a second press and Escape do nothing', nd(pg).count() == 1)
    pg.wait_for_timeout(1800)
    check('then it saves, once', len(rpcs(pg, 'business_note_add')) == k + 1 and bodies(pg)[0] == SECRET and 'couldn’t' not in text(d), [len(rpcs(pg, 'business_note_add')) - k, bodies(pg)[:1]])
    pg.evaluate('window.__rpcSlow = null')
    # the note's text never goes anywhere else
    leak = pg.evaluate("""s => JSON.stringify((window.__rpcs || []).filter(r => r.fn !== 'business_note_add')).includes(s)
        || JSON.stringify(window.__writes || []).includes(s) || location.href.includes(encodeURIComponent(s)) || location.href.includes(s)
        || Object.keys(localStorage).some(k => (localStorage.getItem(k) || '').includes(s) || k.includes(s))
        || Object.keys(sessionStorage).some(k => (sessionStorage.getItem(k) || '').includes(s))""", SECRET)
    check('the text is never logged, put in the URL or kept on the device', not leak)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape shuts it', nd(pg).count() == 0)
    ctx.close()

    # 3. Delete: only where allowed, after a dialog
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/contacts')
    open_notes(pg, 'p1'); d = nd(pg)
    dels = d.locator('.bizn-item').evaluate_all("els => els.map(e => !!e.querySelector('.bizn-del'))")
    check('team: Delete only on your own note', dels == [True, False, False], dels)
    d.locator('.bizn-del').click(); pg.wait_for_timeout(300)
    cd = pg.locator('dialog.bizndel[open]')
    check('asks first, in an app dialog', cd.count() == 1 and 'delete this note?' in text(cd).lower() and 'can’t be undone' in text(cd), text(cd))
    cd.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel: nothing deleted, notes still open', not rpcs(pg, 'business_note_delete') and nd(pg).count() == 1 and len(bodies(pg)) == 3)
    d.locator('.bizn-del').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.bizndel[open] button[type=submit]').click(); pg.wait_for_timeout(800)
    check('Delete: by the note\'s id', rpcs(pg, 'business_note_delete') == [{'p_note': 'n3'}], rpcs(pg, 'business_note_delete'))
    check('gone from the list, the rest stay', bodies(pg) == ['Loves vinyl reissues', 'Met at the showcase'] and nd(pg).count() == 1, bodies(pg))
    d.locator('button.bizn-close').click(); pg.wait_for_timeout(500)
    check('the row\'s count goes down', count_of(pg, 'p1') == '2', count_of(pg, 'p1'))
    ctx.close()
    # the database refusing a delete: says so
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    open_notes(pg, 'p1'); d = nd(pg)
    pg.evaluate("window.__MOCK.rpc.business_note_delete = { __error: { code: '42501', message: 'not allowed' } }")
    d.locator('.bizn-del').first.click(); pg.wait_for_timeout(300)
    pg.locator('dialog.bizndel[open] button[type=submit]').click(); pg.wait_for_timeout(600)
    check('refused: says so, nothing gone', 'Only its writer or an admin can delete this note.' in text(pg.locator('dialog.bizndel[open]')) and len(bodies(pg)) == 3, text(pg.locator('dialog.bizndel[open]')))
    ctx.close()

    # 4. Someone who took themselves out: what there is, no add box, and why
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    open_notes(pg, 'p4'); d = nd(pg)
    check('left: no add box, says why', d.locator('textarea').count() == 0 and 'They’ve taken themselves out of Northside Records, so no new notes.' in text(d)
          and 'No notes yet.' in text(d) and d.locator('button', has_text='Save').count() == 0 and d.locator('button[type=submit]').inner_text().strip() == 'Close', text(d))
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    ctx.close()

    # 5. A guest known only through an invite: their first note gives their row a new id, and nothing holds the old one
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    open_notes(pg, INV); d = nd(pg)
    check('no notes yet: says so, and the add box', 'No notes yet.' in text(d) and d.locator('textarea').count() == 1, text(d))
    d.locator('textarea').fill('Came with Sam'); save(pg)
    d.locator('textarea').fill('Wants the newsletter'); save(pg)
    adds = [a['p_person'] for a in rpcs(pg, 'business_note_add')]
    check('both notes saved while the dialog was open', adds == [INV, INV] and bodies(pg) == ['Wants the newsletter', 'Came with Sam'], [adds, bodies(pg)])
    d.locator('button.bizn-close').click(); pg.wait_for_timeout(500)
    check('the row now has its new id and count', pg.locator(f'{TBL} [data-id="{INV}"]').count() == 0 and count_of(pg, NEWID) == '2', count_of(pg, NEWID))
    k = len(rpcs(pg, 'business_notes_list'))
    open_notes(pg, NEWID)
    check('opening it again asks with the new id', rpcs(pg, 'business_notes_list')[k:] == [{'p_business': BIZ, 'p_person': NEWID}] and len(bodies(pg)) == 2, rpcs(pg, 'business_notes_list')[k:])
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    ctx.close()

    # 5b. A team member who isn't an admin can't manage its events: no invite-only guest, and no note about them
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/contacts')
    check('team: the invite-only guest isn\'t on their list', pg.locator(f'{TBL} [data-id="{INV}"]').count() == 0 and pg.locator(f'{TBL} [data-id="{OLA}"]').count() == 1)
    check('and a note about them is refused as not on the list', call(pg, 'business_note_add', {'p_business': BIZ, 'p_person': INV, 'p_body': 'x'}) == 'P0002')
    ctx.close()
    # notes about yourself: refused to read, write and delete, even for an admin
    m = mock(); m['bizNotes'][BIZ].append({'id': 'n9', 'person': 'u1', 'noted_on': '2026-11-01', 'body': 'About Tim', 'author_id': SAM['id'], 'created_at': '2026-11-01T00:00:00Z'})
    ctx, pg = open_page(b, m, '#/b/northside/contacts')
    check('notes about yourself: refused, to read, write and delete', call(pg, 'business_notes_list', {'p_business': BIZ, 'p_person': 'u1'}) == '42501'
          and call(pg, 'business_note_add', {'p_business': BIZ, 'p_person': 'u1', 'p_body': 'x'}) == '42501'
          and call(pg, 'business_note_delete', {'p_note': 'n9'}) == '42501')
    ctx.close()

    # 6. A failed load says so with Try again, never "No notes yet"
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts', "window.__rpcFailIf = n => n === 'business_notes_list' && !window.__ok;")
    open_notes(pg, 'p1'); pg.wait_for_timeout(1800); d = nd(pg)
    check('failed: says so with Try again', 'The notes couldn’t be loaded.' in text(d) and d.locator('.bizn-failed button', has_text='Try again').count() == 1
          and 'No notes yet' not in text(d), text(d))
    pg.evaluate('window.__ok = true')
    d.locator('.bizn-failed button', has_text='Try again').click(); pg.wait_for_timeout(700)
    check('Try again loads them', len(bodies(pg)) == 3 and d.locator('.bizn-failed').count() == 0, bodies(pg))
    pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    ctx.close()

    # 7. Signed in as Jo, the person the notes are about: their own notes show, the business's never do
    m = mock(uid='p1')
    m['tables']['business_members'] = [x for x in m['tables']['business_members'] if x['profile_id'] != 'p1']
    m['tables']['profiles'][2] = dict(JO, about={}, locale='en', interests=[], searchable=True, card_photo=False, pass_on=False, deleting_at=None, aka=None)
    m['tables']['profile_private'] = [{'id': 'p1', 'channels': {}, 'card_shows': {}}]
    m['tables']['business_follows'] = [{'business_id': BIZ, 'profile_id': 'p1'}]
    m['tables']['connections'] = [{'id': 'c1', 'requester': 'p1', 'addressee': SAM['id'], 'status': 'accepted', 'created_at': '2026-10-01T00:00:00Z', 'accepted_at': '2026-10-01T00:00:00Z'}]
    m['tables']['conversations'] = [{'id': 'cv1', 'owner': 'p1', 'body': 'Jo’s own note about Sam', 'happened_on': '2026-11-02', 'created_at': '2026-11-02T00:00:00Z',
                                     'event_id': None, 'log_event_id': None}]
    m['tables']['conversation_links'] = [{'conversation_id': 'cv1', 'owner': 'p1', 'kind': 'member', 'target': SAM['id'], 'pinned_at': None}]
    ctx, pg = open_page(b, m, '#/m/sam/notes', wait='main h1')
    pg.wait_for_timeout(600)
    check('Jo\'s own notes screen renders their note', 'Jo’s own note about Sam' in pg.locator('main').inner_text(), pg.locator('main').inner_text()[:300])
    seen = []
    for hsh in ('#/m/sam', '#/m/sam/notes', '#/profile', '#/contacts', '#/notes', '#/b/northside', '#/b/northside/contacts', '#/b/northside/manage'):
        pg.evaluate('h => { location.hash = h; }', hsh); pg.wait_for_timeout(1300)
        seen.append(pg.locator('body').inner_text())
    allseen = '\n'.join(seen)
    check('none of the business\'s notes about Jo, anywhere Jo can reach', not any(n['body'].split('\n')[0] in allseen for n in NOTES), [n['body'] for n in NOTES if n['body'].split('\n')[0] in allseen])
    check('the screens never asked for them', not rpcs(pg, 'business_notes_list'))
    check('asking straight is refused', call(pg, 'business_notes_list', {'p_business': BIZ, 'p_person': 'p1'}) == '42501')
    ctx.close()

    check('never a browser pop-up', not popups, popups)
    b.close()
print('errors:', errs)
