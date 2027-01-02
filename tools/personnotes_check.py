# Your notes about a person (new-look 105 part 3): the Notes tab, and adding a note.
#  - the tab with notes, with none and when it can't be read; tags and + Tag
#  - adding: the box closed until pressed, the day, five tools, the pin; the look-ups for @ and #, with nothing found and when they can't be read
#  - changing one keeps its day, its event and words in italic; pin, unpin, delete
#  - a save that fails, at each step: the words stay, nothing is sent again by itself, and the next press ends with one note
#  - a save with no answer: the note is looked for, and sent again only when it isn't there
#  - what's typed stays after another tab, another note's save, a read of the page, and is asked about before leaving
#  - someone not connected, not on the app, not available for now, and no longer on the app
# Usage: python3 tools/personnotes_check.py [390|1280]      (FS_SHOTS=<folder> also takes pictures)
from chrome import CHROME, BASE, wait_until
from playwright.sync_api import sync_playwright
import datetime, json, os, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
SHOTS = os.environ.get('FS_SHOTS')
stub = open('tools/stub-supabase.js').read()
T = {l: json.load(open(f'docs/app/i18n/{l}.json')) for l in ('en', 'ja', 'es-419')}
uid = lambda n: f'00000000-0000-4000-8000-0000000000{n:02x}'
ME, TED, JO, FRIEDA, OLI, BIZ, EV, GONE = [uid(n) for n in (0x10, 0x20, 0x30, 0x50, 0x80, 0xb1, 0xe1, 0x90)]
N1, N2, N3 = [uid(n) for n in (0xc1, 0xc2, 0xc3)]
now = datetime.datetime.now()
YEAR, MON = now.year, 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec'.split()
TODAY, SAID = now.strftime('%Y-%m-%d'), f'{now.day} {MON[now.month - 1]}'
who = lambda id, handle, first, last, **k: {'id': id, 'handle': handle, 'first_name': first, 'last_name': last, 'aka': None, 'city': None, 'roles': None, 'company': None, 'linkedin': None, 'avatar_path': None, 'locale': 'en', **k}
note = lambda id, body, day, **k: {'id': id, 'owner': ME, 'body': body, 'happened_on': day, 'event_id': None, 'log_event_id': None, 'created_at': day + 'T10:00:00+00:00', 'updated_at': day + 'T10:00:00+00:00', **k}
to = lambda n, kind, target, pinned=None: {'conversation_id': n, 'kind': kind, 'target': target, 'owner': ME, 'pinned_at': pinned}
FOUND = {'people': [{'kind': 'member', 'id': FRIEDA, 'title': 'Frieda Lane', 'handle': 'frieda', 'avatar_path': None, 'connected': True, 'sub': 'Producer'}, {'kind': 'member', 'id': JO, 'title': 'Frida Marsh', 'avatar_path': None, 'connected': False, 'sub': None}, {'kind': 'offline', 'id': OLI, 'title': 'Fritz Reed', 'avatar_path': None, 'connected': False, 'sub': None}],
         'businesses': [{'id': BIZ, 'name': 'Frizzle Enterprises', 'handle': 'frizzle', 'logo_path': None}], 'events': [{'kind': 'event', 'id': EV, 'title': 'White shirt party', 'at': f'{YEAR}-06-22T18:00:00', 'sub': 'The Pier'}]}
def full(kind='member', target=TED, **tables):
    return {'session': {'user': {'id': ME, 'email': 'tim@example.com'}},
      'tables': {'profiles': [who(ME, 'tim', 'Tim', 'Park', deleting_at=None), who(TED, 'ted', 'Ted', 'Bell', roles='Booker', company='Loud Cousins', city='Auckland'), who(JO, 'jomarsh', 'Jo', 'Marsh'), who(FRIEDA, 'frieda', 'Frieda', 'Lane')],
        'profile_private': [{'id': ME, 'channels': {}, 'card_shows': {}}], 'work_emails': [], 'work_email_requests': [], 'saved_contacts': [], 'business_members': [], 'businesses': [], 'contact_notes': [], 'introductions': [], 'first_links': [], 'met_at': [], 'rsvps': [], 'lists': [], 'list_members': [],
        'connections': [{'id': 'c1', 'requester': ME, 'addressee': TED, 'status': 'accepted', 'source': 'app', 'created_at': '2026-11-03T00:00:00+00:00', 'accepted_at': '2026-11-03T00:00:00+00:00', 'message': None, 'face_id': None, 'face_owner': None}],
        'contact_tags': [{'owner': ME, 'contact': target, 'tag': 'booker'}, {'owner': ME, 'contact': target, 'tag': 'venues'}], 'events': [{'id': EV, 'title': 'White shirt party', 'starts_at': f'{YEAR}-06-22T18:00:00+00:00', 'visibility': 'public'}],
        'conversations': [note(N2, f'Met through @[Frieda Lane](m:{FRIEDA}). Likes *small* rooms. Asked about #[White shirt party](e:{EV}).', f'{YEAR}-01-03'), note(N3, 'Said hello.', f'{YEAR - 1}-10-02', event_id=EV), note(N1, 'Books the big room. Open to a **March** date.', f'{YEAR - 1}-12-19')],
        'conversation_links': [to(N1, kind, target, '2026-12-20T00:00:00+00:00'), to(N2, kind, target), to(N2, 'member', FRIEDA), to(N2, 'event', EV), to(N3, kind, target), to(N3, 'event', EV)],
        'offline_contacts': [{'id': OLI, 'name': 'Olga Reed', 'company': None, 'roles': None, 'email': None, 'notes': None, 'links': [], 'ext_id': None}], **tables},
      'rpc': {'am_i_admin': False, 'am_i_approved': True, 'pass_on_card': None, 'member_work': [], 'other_roles_of': [], 'contact_emails': [{'id': TED, 'email': 'ted@post.example', 'work_email': None, 'channels': {}, 'work_emails': []}], 'my_contact_dates': [], 'boards_together': [], 'common_connections': {'count': 0, 'people': []}, 'events_together': [], 'contact_tag_set': 1, 'search_all': FOUND}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)[:700]))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    asked, stay = [], [False]   # the browser's own question before leaving, and what it's answered
    def opened(m=None, path='#/m/ted/notes', init='', lang='en'):
        m = m or full(); m['tables']['profiles'][0]['locale'] = lang; asked.clear(); stay[0] = False
        c = b.new_context(viewport={'width': W, 'height': 844})
        c.add_init_script('window.__MOCK = window.__MOCK || ' + json.dumps(m) + '; window.__dbTiming = { tries: 2, limitMs: 20000, pauseMs: 40 };' + f"localStorage.setItem('fs_lang', '{lang}');" + init)
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.set_default_timeout(9000); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        pg.on('dialog', lambda d: (asked.append(d.message), d.dismiss() if stay[0] else d.accept()))
        pg.goto(BASE + '/app/' + path); pg.wait_for_selector('main h1'); pg.wait_for_timeout(500)
        return c, pg
    text = lambda pg, sel='main': pg.locator(sel).first.inner_text()
    def shot(pg, name):
        if SHOTS: pg.screenshot(path=f'{SHOTS}/{name}-{W}.png', full_page=True)
    js = lambda pg, s: pg.evaluate(s)
    calls = lambda pg, fn: [r['args'] for r in js(pg, 'window.__rpcs || []') if r['fn'] == fn]
    writes = lambda pg, table, op=None: [w['r'] for w in js(pg, 'window.__writes || []') if w['table'] == table and op in (None, w['op'])]
    btn = lambda pg, name, scope='main': pg.locator(scope).get_by_role('button', name=name, exact=True)
    ED, FORM = '.convform .editor', '.convform'
    def go(pg, ms=400): pg.wait_for_timeout(ms)
    def typed(pg, words): btn(pg, 'Add a note').click(); pg.keyboard.type(words)
    def save(pg): btn(pg, 'Save', FORM).click(); go(pg, 500)
    def tab(pg, k): pg.locator('#tab-' + k).click(); go(pg, 100)
    def menu(pg, words, item): pg.locator('.conv', has_text=words).locator('summary').click(); go(pg, 100); pg.locator('.conv', has_text=words).get_by_role('menuitem', name=item, exact=True).click(); go(pg)
    box = lambda pg, sel: ' '.join(text(pg, sel + ' .savefail').split()) if pg.locator(sel + ' .savefail').count() else ''
    lost = lambda pg: pg.locator('dialog.notelost')
    def drop(pg, scope=FORM): btn(pg, 'Cancel', scope).click(); go(pg, 600); lost(pg).locator('.btn.danger').click() if lost(pg).count() else None; go(pg)   # past the double tap
    notes = lambda pg: [' '.join(x.split()) for x in pg.locator('.conv').all_inner_texts()]
    count = lambda pg: ' '.join(text(pg, '#tab-notes').split())
    def fits(pg, what): n = js(pg, 'document.documentElement.scrollWidth'); check(what + ': nothing sticks out', n <= W, n)
    stored = lambda pg: js(pg, 'window.__MOCK.tables.conversations.map(c => c.body)')
    linked = lambda pg, i: sorted(l['kind'] + ':' + l['target'] for l in js(pg, 'window.__MOCK.tables.conversation_links') if l['conversation_id'] == i)

    # ---------- the tab ----------
    c, pg = opened(); n = notes(pg)
    check('the pinned one first, then the newest', [x.split(' ', 2)[:2] for x in n] == [['19', 'Dec'], ['3', 'Jan'], ['2', 'Oct']] and 'Pinned' in n[0] and 'Pinned' not in n[1] + n[2], n)
    check('how many, on the tab', count(pg) == 'Notes 3', count(pg)); check('who sees them, said once', text(pg, '.pnotes').count('Only you see') == 1, text(pg))
    check('your tags, and + Tag', pg.locator('.notetag').all_inner_texts() == ['BOOKER', 'VENUES'] and btn(pg, 'Tag').count() == 1 and pg.locator('.ctags input').count() == 0, text(pg, '.ctags'))
    check('the box is closed until it’s pressed', pg.locator(FORM).count() == 0 and btn(pg, 'Add a note').get_attribute('aria-pressed') == 'false')
    check('words in italic and bold, a name and an event, as written', all(pg.locator('.conv ' + x).count() == 1 for x in ('i', 'b', f'a.mention[href="#/m/{FRIEDA}"]', f'a.mention[href="#/event/{EV}"]')), n)
    check('a note from an event still says so', 'White shirt party' in n[2] and pg.locator('.conv').nth(2).locator('.convhead a').get_attribute('href') == '#/event/' + EV, n[2])
    KEPT = lambda b: f'That didn’t save. What you typed is still here. Check your connection and press {b} again.'
    left = js(pg, "[...document.querySelectorAll('.conv')].map(x => x.getBoundingClientRect().left)")
    check('one under the other on a phone, two side by side on a computer', left[0] == left[1] if W < 900 else left[1] > left[0] + 200, left)
    look = js(pg, "[...document.querySelectorAll('.conv')].slice(0, 2).map(x => getComputedStyle(x).borderTopStyle)"); check('the pinned one has a solid line, the others a broken one', look == ['solid', 'dashed'], look)
    fits(pg, 'the tab'); shot(pg, 'Contactnotes'); pg.locator('.conv summary').first.click(); go(pg, 150)
    check('a note’s menu: edit, unpin, delete', pg.locator('.conv').first.get_by_role('menuitem').all_inner_texts() == ['Edit', 'Unpin', 'Delete'] and pg.locator('.conv summary').first.get_attribute('aria-label') == 'Note options'); check('and none of them is red: only the last button of a question is', js(pg, "[...document.querySelectorAll('.conv .moremenu[open] [role=menuitem]')].map(x => getComputedStyle(x).color)") == ['rgb(17, 17, 17)'] * 3, js(pg, "[...document.querySelectorAll('.conv .moremenu[open] [role=menuitem]')].map(x => getComputedStyle(x).color)")); fits(pg, 'the menu'); shot(pg, 'Contactnotes_menu'); c.close()
    c, pg = opened(full(conversations=[], conversation_links=[], contact_tags=[])); check('none: said, with no number', 'No notes yet.' in text(pg, '.pnotes') and count(pg) == 'Notes' and pg.locator('.partfailed').count() == 0 and btn(pg, 'Tag').count() == 1, text(pg)); shot(pg, 'Contactnotes_empty')
    btn(pg, 'Add a note').click(); check('and not over an open box', not pg.locator('.nonotes').is_visible()); c.close()
    for table in ('conversation_links', 'conversations', 'events'):
        c, pg = opened(init=f"window.__tableFail = {{ {table}: true }};"); m = text(pg, '.pnotes')
        check(f'{table} can’t be read: said, never as none', T['en']['search.failed'] in m and 'No notes yet.' not in m and count(pg) == 'Notes' and pg.locator('.conv').count() == 0 and btn(pg, 'Add a note').count() == 1, m)
        if table == 'conversations': shot(pg, 'Contactnotes_failed')
        js(pg, 'window.__tableFail = {}'); pg.locator('.notelist .partfailed button').click(); go(pg); check(f'{table}: Try again brings them', len(notes(pg)) == 3 and count(pg) == 'Notes 3', notes(pg)); c.close()

    # ---------- adding one ----------
    c, pg = opened(); btn(pg, 'Add a note').click(); m = text(pg, FORM)
    check('open: today, New note, Pin this note, Cancel and Save', all(x in m for x in ('Today, ' + SAID, 'New note', 'Use @ to reference a person or business, # for an event.', 'Pin this note', 'Cancel', 'Save')), m)
    check('the button says so', btn(pg, 'Adding a note').get_attribute('aria-pressed') == 'true' and btn(pg, 'Add a note').count() == 0)
    check('five tools, and italic isn’t one', js(pg, "[...document.querySelectorAll('.tool')].map(x => x.getAttribute('aria-label'))") == ['Bold', 'Link', 'List', 'Reference a person or business', 'Reference an event'])
    check('the tags: away on a phone, there on a computer', pg.locator('.ctags').is_visible() == (W >= 900))
    check('nothing asks where, and the day only once it’s pressed', pg.locator(FORM + ' select').count() == 0 and not pg.locator(FORM + ' input[type=date]').is_visible()); check('the pin isn’t ticked', not pg.locator('.pintick input').is_checked())
    check('Save is the only pink button', pg.locator('main .btn.pink:visible').all_inner_texts() == ['Save']); fits(pg, 'adding'); shot(pg, 'Noteadd_empty')
    btn(pg, 'Adding a note').click(); check('pressed again with nothing typed: closed', pg.locator(FORM).count() == 0 and js(pg, "document.activeElement.matches('.addnote')"))
    btn(pg, 'Add a note').click(); save(pg); check('nothing written: said, and nothing is sent', 'Write something first.' in text(pg, FORM) and not writes(pg, 'conversations'), text(pg, FORM)); shot(pg, 'Noteadd_nothing')
    pg.keyboard.type('Wants to bring @Fri'); go(pg, 600); rows = [' '.join(x.split()) for x in pg.locator('.mention-opt').all_inner_texts()]
    check('@: people and businesses, each with what it is and a picture', rows == ['FL Frieda Lane Contact', 'FM Frida Marsh On the app', 'FR Fritz Reed Contact', 'FE Frizzle Enterprises Business'], rows)
    r = js(pg, "(() => { const a = document.querySelector('.mentions').getBoundingClientRect(), e = document.querySelector('.editor').getBoundingClientRect(), f = document.querySelector('.convform').getBoundingClientRect(); return [a.top > e.top, a.top < e.bottom, a.left >= f.left, a.right <= f.right]; })()")
    check('it’s under the words, inside the box', all(r), r); check('the first is picked out', pg.locator('.mention-opt.on').count() == 1 and 'Frieda' in text(pg, '.mention-opt.on')); fits(pg, 'the look-up'); shot(pg, 'Noteadd')
    pg.keyboard.press('ArrowDown'); check('the arrows move it', 'Frida Marsh' in text(pg, '.mention-opt.on')); pg.keyboard.press('ArrowUp'); pg.keyboard.press('Enter'); go(pg, 100)
    check('Enter puts it in', pg.locator(ED + ' a.mention').inner_text() == '@Frieda Lane' and not pg.locator('.mentions').is_visible())
    pg.keyboard.type('and @Friz'); go(pg, 600); pg.locator('.mention-opt', has_text='Frizzle').click(); pg.keyboard.type('to #Whi'); go(pg, 600); shot(pg, 'Noteadd_event')
    rows = [' '.join(x.split()) for x in pg.locator('.mention-opt').all_inner_texts()]; check('#: events, with the day', rows == ['White shirt party 22 Jun · The Pier'], rows); pg.locator('.mention-opt').click()
    pg.locator('.pintick input').check(); save(pg); body = f'Wants to bring @[Frieda Lane](m:{FRIEDA}) and @[Frizzle Enterprises](b:{BIZ}) to #[White shirt party](e:{EV})'
    w = writes(pg, 'conversations', 'insert'); check('saved once, today, as written', w == [{'owner': ME, 'body': body, 'happened_on': TODAY}], w)
    new = js(pg, 'window.__MOCK.tables.conversations.at(-1).id'); check('it points at who and what it names, and at Ted', linked(pg, new) == sorted(['member:' + FRIEDA, 'business:' + BIZ, 'event:' + EV, 'member:' + TED]), linked(pg, new))
    check('pinned, in place of the one that was', calls(pg, 'note_pin') == [{'p_conversation': new, 'p_kind': 'member', 'p_target': TED, 'p_on': True}] and 'Wants to bring' in notes(pg)[0] and pg.locator('.pinnednote').count() == 1, notes(pg))
    check('the box has closed, the number’s right, and the focus is on Add a note', pg.locator(FORM).count() == 0 and count(pg) == 'Notes 4' and js(pg, "document.activeElement.matches('.addnote')"), count(pg)); c.close()
    c, pg = opened(init="window.__rpcFailIf = n => n === 'search_all' && !window.__mend;"); typed(pg, 'Ask @Fri'); go(pg, 900); m = text(pg, '.mentions'); check('a look-up that can’t be read: said, never as No match', 'Couldn’t load this' in m and 'Nothing’s been lost.' in m and 'No match' not in m, m); shot(pg, 'Noteadd_lookupfailed')
    js(pg, 'window.__mend = true'); btn(pg, 'Try again', '.mentions').click(); go(pg); check('Try again looks again, with the words still there', pg.locator('.mention-opt').count() == 4 and text(pg, ED).strip() == 'Ask @Fri', text(pg, '.mentions')); c.close()
    x = full(); x['rpc']['search_all'] = {'people': [], 'businesses': [], 'events': []}; c, pg = opened(x); typed(pg, 'Ask #Zzz'); go(pg, 600); check('nothing found: No match', text(pg, '.mentions') == 'No match'); shot(pg, 'Noteadd_nomatch'); c.close()

    # two with one name: the handle tells them apart, and for someone not on the app, where they work
    twins = dict(FOUND, people=FOUND['people'] + [{'kind': 'member', 'id': uid(0x61), 'title': 'Frieda Lane', 'handle': 'friedalane', 'avatar_path': None, 'connected': True, 'sub': None}, {'kind': 'offline', 'id': uid(0x62), 'title': 'Fritz Reed', 'handle': None, 'avatar_path': None, 'connected': False, 'sub': 'The Wine Cellar'}])
    x = full(); x['rpc']['search_all'] = twins; c, pg = opened(x); typed(pg, 'Ask @Fri'); go(pg, 600); rows = [' '.join(y.split()) for y in pg.locator('.mention-opt').all_inner_texts()]
    check('@: two with one name are told apart', rows == ['FL Frieda Lane @frieda', 'FM Frida Marsh On the app', 'FR Fritz Reed Contact', 'FL Frieda Lane @friedalane', 'FR Fritz Reed The Wine Cellar', 'FE Frizzle Enterprises Business'], rows); fits(pg, 'two with one name'); shot(pg, 'Noteadd_samename'); c.close()

    # ---------- the day a new note is about ----------
    day = now - datetime.timedelta(days=40); DAY, DAYSAID = day.strftime('%Y-%m-%d'), f'{day.day} {MON[day.month - 1]}' + ('' if day.year == YEAR else f' {day.year}'); LATER = (now + datetime.timedelta(days=3)).strftime('%Y-%m-%d')
    daybtn, daybox = (lambda pg: pg.locator(FORM + ' .noteday')), (lambda pg: pg.locator(FORM + ' input[type=date]'))
    c, pg = opened(); typed(pg, 'Plays bass'); check('the day is a button', daybtn(pg).evaluate('x => x.tagName') == 'BUTTON' and text(pg, FORM + ' .noteday') == 'Today, ' + SAID and daybtn(pg).get_attribute('aria-expanded') == 'false', text(pg, FORM))
    daybtn(pg).click(); go(pg, 200); check('it opens a date box: today, and nothing later', daybox(pg).is_visible() and daybox(pg).input_value() == TODAY and daybox(pg).get_attribute('max') == TODAY and daybtn(pg).get_attribute('aria-expanded') == 'true'); dayline = lambda: pg.locator(FORM + ' .daybox p').evaluate('e => [e.textContent, getComputedStyle(e).color, e.getAttribute("role")]'); plain = dayline(); check('under it, in grey: Today or earlier.', plain[0] == 'Today or earlier.' and plain[1] != 'rgb(185, 28, 28)' and not plain[2], plain); fits(pg, 'the day'); shot(pg, 'Noteadd_day')
    daybox(pg).fill(LATER); save(pg); check('a later day is refused, in red and read out, and nothing is sent', dayline() == ['Today or earlier.', 'rgb(185, 28, 28)', 'alert'] and not writes(pg, 'conversations') and js(pg, "document.activeElement.type") == 'date', text(pg, FORM)); shot(pg, 'Noteadd_daylate')
    daybox(pg).fill(DAY); go(pg, 100); check('an earlier one shows in its place', text(pg, FORM + ' .noteday') == DAYSAID and dayline() == plain, text(pg, FORM)); shot(pg, 'Noteadd_earlier')
    save(pg); w = writes(pg, 'conversations', 'insert'); check('the note is about that day; when it was written isn’t sent, so the database keeps its own', w == [{'owner': ME, 'body': 'Plays bass', 'happened_on': DAY}], w)
    check('and the list says that day', any(n.startswith(DAYSAID + ' ') and 'Plays bass' in n for n in notes(pg)), notes(pg)); c.close()
    # a year typed with two digits is the year 26: refused, with the box still open
    c, pg = opened(); typed(pg, 'Plays bass'); daybtn(pg).click(); check('no day before 1900', daybox(pg).get_attribute('min') == '1900-01-01', daybox(pg).get_attribute('min'))
    for early in ('0026-01-01', '1899-12-31'):
        daybox(pg).fill(early); go(pg, 100); save(pg); check(early + ': refused, says to check the year, and nothing is sent', 'Check the year.' in text(pg, FORM) and daybox(pg).is_visible() and not writes(pg, 'conversations') and text(pg, FORM + ' .noteday') == 'Today, ' + SAID and js(pg, "document.activeElement.type") == 'date', text(pg, FORM))
        daybox(pg).press('Enter'); go(pg, 100); check(early + ': Enter keeps the box open', daybox(pg).is_visible())
    fits(pg, 'a year too early'); shot(pg, 'Noteadd_dayearly')
    daybox(pg).fill('1900-01-01'); save(pg); w = writes(pg, 'conversations', 'insert'); check('the first day there is can be picked', [x['happened_on'] for x in w] == ['1900-01-01'], w); c.close()
    c, pg = opened(); typed(pg, 'Plays bass'); daybtn(pg).click(); daybox(pg).fill(DAY); daybox(pg).press('Enter'); go(pg, 200); check('Enter there closes the box and saves nothing', not daybox(pg).is_visible() and not writes(pg, 'conversations') and js(pg, "document.activeElement.matches('.noteday')"), text(pg, FORM)); c.close()
    c, pg = opened(); btn(pg, 'Add a note').click(); daybtn(pg).click(); daybox(pg).fill(DAY); btn(pg, 'Cancel', FORM).click(); go(pg, 600); check('a day picked and not saved is asked about', lost(pg).count() == 1); c.close()
    # the words saved, what they point at didn't; then the day is changed: one note, with the new day
    c, pg = opened(); typed(pg, 'Plays bass'); js(pg, 'window.__upsertFail = { conversation_links: true }'); save(pg); js(pg, 'window.__upsertFail = {}'); daybtn(pg).click(); daybox(pg).fill(DAY); save(pg); mine = js(pg, "window.__MOCK.tables.conversations.filter(c => c.body === 'Plays bass').map(c => c.happened_on)")
    check('the day changed after a save that failed half way: one note, on the new day', mine == [DAY] and pg.locator(FORM).count() == 0, (mine, text(pg, '.pnotes'))); c.close()
    # sent, and no answer came; then the day is changed
    c, pg = opened(); typed(pg, 'Plays bass'); js(pg, 'window.__lost = { conversations: 1 }; window.__readFail = { conversations: 3 }'); save(pg); js(pg, 'window.__readFail = {}'); daybtn(pg).click(); daybox(pg).fill(DAY); save(pg); mine = js(pg, "window.__MOCK.tables.conversations.filter(c => c.body === 'Plays bass').map(c => c.happened_on)")
    check('the day changed after a save with no answer: one note, on the new day', mine == [DAY] and pg.locator(FORM).count() == 0, (mine, text(pg, '.pnotes'))); c.close()

    # ---------- changing one, pinning, deleting ----------
    c, pg = opened(); menu(pg, 'small', 'Edit'); m = text(pg, FORM); check('changing one: its own day, and it’s where it was', '3 Jan' in m and 'Today' not in m and 'New note' not in m and pg.locator('.notelist > *').nth(1).evaluate("x => x.matches('.convform')"), m); shot(pg, 'Noteedit')
    save(pg); check('saved with nothing changed: nothing is sent', not writes(pg, 'conversations') and not writes(pg, 'conversation_links') and len(notes(pg)) == 3)
    menu(pg, 'small', 'Edit'); btn(pg, 'Cancel', FORM).click(); go(pg); check('Cancel with nothing changed: no question', lost(pg).count() == 0 and len(notes(pg)) == 3)
    menu(pg, 'small', 'Edit'); pg.locator(ED + ' a.mention').first.evaluate('x => x.remove()'); pg.locator(ED).evaluate("x => { x.focus(); const s = getSelection(); s.selectAllChildren(x); s.collapseToEnd(); }"); pg.keyboard.type(' Bring a coat.'); save(pg)
    u = writes(pg, 'conversations', 'update'); check('only its words are sent, with the italic kept', len(u) == 1 and set(u[0]) == {'body', 'updated_at'} and '*small*' in u[0]['body'] and u[0]['body'].endswith('Bring a coat.'), u)
    check('a name taken out stops pointing here; Ted and the event stay', linked(pg, N2) == sorted(['member:' + TED, 'event:' + EV]), linked(pg, N2)); check('the pinned one stays pinned', 'Pinned' in notes(pg)[0] and not calls(pg, 'note_pin'), notes(pg)); c.close()
    c, pg = opened(); menu(pg, 'Said hello', 'Edit'); pg.locator('.pintick input').check(); save(pg); check('a pin ticked while changing one', 'Said hello' in notes(pg)[0] and not writes(pg, 'conversations'), notes(pg))
    menu(pg, 'Said hello', 'Unpin'); check('Unpin: back in its place', 'Said hello' in notes(pg)[2] and pg.locator('.pinnednote').count() == 0, notes(pg)); menu(pg, 'small', 'Pin this note'); check('Pin this note: on top', 'small' in notes(pg)[0], notes(pg))
    check('the focus stays with the note', js(pg, "document.activeElement.closest('.conv')?.innerText.includes('small')"))
    menu(pg, 'Said hello', 'Delete'); check('Delete asks first, in red, with nothing pink', text(pg, 'dialog h2') == 'Delete this note?' and 'You can’t get it back.' in text(pg, 'dialog') and sorted(pg.locator('dialog .btn').all_inner_texts()) == ['Delete it', 'Keep it'] and pg.locator('dialog .btn.danger').count() == 1 and pg.locator('dialog .btn.pink').count() == 0 and not asked); shot(pg, 'Notedelete'); go(pg, 500)   # past the double tap the pop-up ignores
    btn(pg, 'Keep it', 'dialog').click(); go(pg); check('Keep it leaves it', len(notes(pg)) == 3 and not writes(pg, 'conversations'))
    menu(pg, 'Said hello', 'Delete'); go(pg, 500); js(pg, 'window.__tableFail = { conversations: true }'); btn(pg, 'Delete it', 'dialog').click(); go(pg, 500); check('what it says then is red', pg.locator('dialog .warn').evaluate('x => getComputedStyle(x).color') == 'rgb(185, 28, 28)'); check('it can’t be deleted: said, and still there', pg.locator('dialog[open]').count() == 1 and 'That didn’t save. Check your connection and try again.' in text(pg, 'dialog'), text(pg, 'dialog')); shot(pg, 'Notedelete_failed')
    js(pg, 'window.__tableFail = {}'); btn(pg, 'Delete it', 'dialog').click(); go(pg, 500); check('deleted', len(notes(pg)) == 2 and count(pg) == 'Notes 2' and len(stored(pg)) == 2, notes(pg)); c.close()
    c, pg = opened(init="window.__rpcFailIf = n => n === 'note_pin';"); menu(pg, 'small', 'Pin this note'); check('a pin that didn’t save: said, and shown as it is', 'didn’t save' in text(pg, 'body') and 'Books the big' in notes(pg)[0], notes(pg)); c.close()

    # ---------- a save that fails ----------
    STEPS = (('the note itself', 'window.__tableFail = { conversations: true }'), ('what it points at', 'window.__upsertFail = { conversation_links: true }'), ('the pin', "window.__rpcFailIf = n => n === 'note_pin'"))
    for what, off in STEPS:
        c, pg = opened(); typed(pg, 'Plays bass'); pg.locator('.pintick input').check(); js(pg, off); save(pg); m = text(pg, FORM)
        check(f'{what} doesn’t save: said, and the words stay', box(pg, FORM) == KEPT('Save') and 'Plays bass' in m and pg.locator('.pintick input').is_checked(), m)
        if what == 'the note itself': shot(pg, 'Noteadd_failed')
        k = len(writes(pg, 'conversations', 'insert')); go(pg, 600); check(f'{what}: the note is sent once, and never again by itself', k == 1 and len(writes(pg, 'conversations', 'insert')) == 1, k)
        js(pg, 'window.__tableFail = {}; window.__upsertFail = {}; window.__rpcFailIf = null'); save(pg)
        check(f'{what}: the next press ends with one note, pinned', stored(pg).count('Plays bass') == 1 and 'Plays bass' in notes(pg)[0] and 'Pinned' in notes(pg)[0], (stored(pg), notes(pg))); c.close()
    c, pg = opened(); typed(pg, 'Plays bass'); js(pg, 'window.__upsertFail = { conversation_links: true }'); save(pg); btn(pg, 'Cancel', FORM).click(); go(pg, 600); check('Cancel after only half of it saved asks too', lost(pg).count() == 1 and pg.locator(FORM).count() == 1); lost(pg).locator('.btn.danger').click() if lost(pg).count() else None; go(pg); check('cancelled after only half of it saved: nothing is left behind', 'Plays bass' not in stored(pg) and len(notes(pg)) == 3, stored(pg)); c.close()
    c, pg = opened(init='window.__lost = { conversations: 1 };'); typed(pg, 'Plays bass'); save(pg); check('saved, but no answer came: it’s found, and there’s one', stored(pg).count('Plays bass') == 1 and any('Plays bass' in x for x in notes(pg)) and pg.locator(FORM).count() == 0, notes(pg)); c.close()
    c, pg = opened(); typed(pg, 'Plays bass'); js(pg, 'window.__lost = { conversations: 1 }; window.__readFail = { conversations: 3 }'); save(pg); js(pg, 'window.__readFail = {}'); drop(pg); check('no answer, then thrown away: on nobody’s page, and nothing is deleted without its id', len(notes(pg)) == 3 and not writes(pg, 'conversations', 'delete'), notes(pg)); c.close()
    # the same words about someone else, today, aren't it
    x = full(); x['tables']['conversations'].append(note(uid(0xd1), 'Plays bass', TODAY)); x['tables']['conversation_links'].append(to(uid(0xd1), 'member', JO)); c, pg = opened(x); typed(pg, 'Plays bass'); js(pg, 'window.__refuse = {}; window.__failNext = 1'); save(pg)
    check('the same words in a note about someone else aren’t taken for it', 'didn’t save' in text(pg, FORM) and linked(pg, uid(0xd1)) == ['member:' + JO], linked(pg, uid(0xd1))); save(pg); check('and the next press saves it', stored(pg).count('Plays bass') == 2 and len(notes(pg)) == 4, notes(pg)); c.close()
    # no answer, and what's there can't be read either: the next press looks before it sends
    c, pg = opened(); typed(pg, 'Plays bass'); js(pg, 'window.__lost = { conversations: 1 }; window.__readFail = { conversations: 3 }'); save(pg); check('nor can it be looked for: the words stay', 'didn’t save' in text(pg, FORM), text(pg, FORM)); js(pg, 'window.__readFail = {}'); pg.locator(ED).click(); pg.keyboard.type(' well'); save(pg)
    check('the next press finds it, and changes it', [x for x in stored(pg) if 'Plays' in x] == ['Plays bass well'] and len(writes(pg, 'conversations', 'insert')) == 1, stored(pg)); c.close()
    c, pg = opened(); menu(pg, 'Said hello', 'Edit'); pg.locator(ED).click(); pg.keyboard.type('More. '); js(pg, 'window.__MOCK.tables.conversations = window.__MOCK.tables.conversations.filter(c => c.id !== "%s")' % N3); save(pg)
    w = writes(pg, 'conversations', 'insert'); check('deleted on another device while it was being changed: the words are a note again, on its day', len(w) == 1 and w[0]['happened_on'] == f'{YEAR - 1}-10-02' and w[0]['event_id'] == EV, w); c.close()
    # signed out while it saves
    c, pg = opened(init='window.__hold = { conversations: true };', path='#/m/jomarsh/notes', m=full(conversations=[], conversation_links=[])); typed(pg, 'Plays bass'); btn(pg, 'Save', FORM).click(); go(pg, 200); js(pg, "window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null)"); go(pg, 200); js(pg, "window.__release('conversations')"); go(pg)
    check('signed out while it’s saving: nothing more is sent', not writes(pg, 'conversation_links') and 'Saved' not in text(pg, 'body'), writes(pg, 'conversation_links')); c.close()

    # ---------- a save that got through only some of its steps ----------
    def part(name, f):
        try: f()
        except Exception as e: check(name, False, e)
    LINKS, MEND = 'window.__upsertFail = { conversation_links: true }', 'window.__tableFail = {}; window.__upsertFail = {}; window.__rpcFailIf = null'
    def half(pg): btn(pg, 'Save', FORM).click(); pg.wait_for_selector(FORM + ' .savefail'); go(pg, 100)   # every try of it has failed
    def endtype(pg, words): pg.locator(ED).click(); pg.keyboard.press('ControlOrMeta+End'); pg.keyboard.type(words)
    def name(pg):   # names someone, which is one more thing for it to point at
        js(pg, "(() => { const e = document.querySelector('.convform .editor'), a = Object.assign(document.createElement('a'), { className: 'mention', contentEditable: 'false', textContent: '@Olga Reed' }); Object.assign(a.dataset, { ref: 'm:%s', name: 'Olga Reed', trigger: '@' }); e.append(a); e.dispatchEvent(new Event('input', { bubbles: true })); })()" % JO)
    # a note's links go with it, as the database has it
    rows = lambda pg: js(pg, "JSON.stringify([window.__MOCK.tables.conversations.map(c => [c.id, c.body]).sort(), window.__MOCK.tables.conversation_links.filter(l => window.__MOCK.tables.conversations.some(c => c.id === l.conversation_id)).map(l => [l.conversation_id, l.kind, l.target, !!l.pinned_at]).sort()])")
    gone = lambda pg: [w['r'] for w in js(pg, 'window.__writes || []') if w['op'] == 'delete' and w['table'] == 'conversations']
    sent = lambda pg: js(pg, '(window.__writes || []).length') + len(calls(pg, 'note_pin'))
    def halves(what, off, tick=False):   # the words are in, and a later step isn't
        def begin():
            c, pg = opened(); menu(pg, 'Said hello', 'Edit'); endtype(pg, ' More.'); name(pg); pg.locator('.pintick input').check() if tick else None
            js(pg, off); half(pg); js(pg, MEND); return c, pg, sent(pg)
        is_new = lambda pg: any('Said hello. More.' in x and 'Pinned' not in x for x in notes(pg)) and any('Said hello. More.' in x for x in stored(pg)) and len(notes(pg)) == 3
        def cancel():
            c, pg, n = begin(); btn(pg, 'Cancel', FORM).click(); go(pg, 600)
            check(f'an older note, {what} not saved, then Cancel: no question, and it shows the words that are stored', lost(pg).count() == 0 and pg.locator(FORM).count() == 0 and is_new(pg), (text(pg, 'body')[-300:], notes(pg))); check(f'{what}: and nothing is written for it', sent(pg) == n and not gone(pg), sent(pg) - n); c.close()
        part('Cancel: ' + what, cancel)
        def more():
            c, pg, n = begin(); endtype(pg, ' Even more.'); drop(pg)
            check(f'{what} not saved, and more typed since, thrown away: only that goes', is_new(pg) and 'Even more' not in str(notes(pg)) + str(stored(pg)) and sent(pg) == n, (notes(pg), sent(pg) - n)); c.close()
            c, pg, n = begin(); endtype(pg, ' Even more.'); btn(pg, 'Cancel', FORM).click(); go(pg, 600); check(f'{what}: and that was asked about', lost(pg).count() == 1); c.close()
        part('more typed since: ' + what, more)
        def leave():
            c, pg, n = begin(); js(pg, "location.hash = '#/contacts'"); go(pg, 1500); check(f'{what} not saved, then the page left: no question, and nothing is written after', not asked and '/contacts' in pg.url and sent(pg) == n, (asked, sent(pg) - n))
            js(pg, "location.hash = '#/m/ted/notes'"); go(pg, 1200); check(f'{what}: and back again, the words that are stored', is_new(pg), notes(pg)); c.close()
        part('left: ' + what, leave)
    halves('what it points at', LINKS); halves('the pin', "window.__rpcFailIf = n => n === 'note_pin'", True)
    def putback():
        c, pg = opened(); had = rows(pg); menu(pg, 'Said hello', 'Edit'); endtype(pg, 'X'); name(pg); js(pg, LINKS); half(pg); js(pg, MEND); pg.locator(ED).click(); pg.keyboard.press('ControlOrMeta+a'); pg.keyboard.type('Said hello.'); save(pg)
        check('half saved, the old words typed back and Save: the old words are what’s stored', rows(pg) == had and pg.locator(FORM).count() == 0, rows(pg)); c.close()
    part('the old words typed back', putback)
    def newer():   # slow tries, so that any write still going would land after the newer words
        c, pg = opened(); menu(pg, 'Said hello', 'Edit'); endtype(pg, ' More.'); name(pg); js(pg, LINKS); half(pg); js(pg, MEND); js(pg, "import([...performance.getEntriesByType('resource')].map(x => x.name).find(x => x.includes('/db.js'))).then(m => { m.timing.pauseMs = 3000; })"); go(pg, 200)
        js(pg, "window.__tableFail = { conversations: 1 }; location.hash = '#/contacts'"); go(pg, 700); js(pg, MEND); js(pg, "location.hash = '#/m/ted/notes'"); go(pg, 1200); menu(pg, 'Said hello', 'Edit'); pg.locator(ED).click(); pg.keyboard.press('ControlOrMeta+a'); pg.keyboard.type('Said hello. Newer.'); save(pg); go(pg, 3500)
        check('left half saved, then changed again: the newer words are never written over', [x for x in stored(pg) if 'Said hello' in x] == ['Said hello. Newer.'] and any('Newer.' in x for x in notes(pg)), (stored(pg), notes(pg))); c.close()
    part('newer words', newer)
    def saving():   # the words' answer comes after the page was left
        c, pg = opened(); menu(pg, 'Said hello', 'Edit'); endtype(pg, ' More.'); name(pg); js(pg, 'window.__hold = { conversation_links: 1 }'); btn(pg, 'Save', FORM).click(); go(pg, 300); js(pg, "location.hash = '#/contacts'"); go(pg, 300); n = sent(pg); js(pg, "window.__release('conversation_links')"); go(pg, 900)
        check('an older note, left while it was saving: no step starts after that', len(asked) == 1 and sent(pg) == n, (asked, sent(pg) - n)); c.close()
        c, pg = opened(); menu(pg, 'Said hello', 'Edit'); endtype(pg, ' More.'); js(pg, 'window.__tableFail = { conversations: true }'); js(pg, 'window.__readFail = {}'); btn(pg, 'Save', FORM).click(); go(pg, 100); js(pg, "location.hash = '#/contacts'"); go(pg, 50); n = sent(pg); go(pg, 1500); check('nor another try of one that failed', sent(pg) == n, sent(pg) - n); c.close()
    part('left while saving', saving)
    def alone():   # a new one that points at nobody yet is on no page: letting go of it takes it away, once
        for how in ('thrown away', 'left', 'left while it was saving'):
            c, pg = opened(); had = rows(pg); typed(pg, 'Plays bass')
            if how == 'left while it was saving': js(pg, 'window.__hold = { conversations: 1 }'); btn(pg, 'Save', FORM).click(); go(pg, 300)
            else: js(pg, LINKS); half(pg); js(pg, MEND)
            i = [x[0] for x in json.loads(rows(pg))[0] if x[1] == 'Plays bass'][0]
            drop(pg) if how == 'thrown away' else js(pg, "location.hash = '#/contacts'"); go(pg); js(pg, "window.__release('conversations')"); go(pg, 1200)
            check(f'a new note that points at nobody, {how}: that one is deleted, once, by its id', gone(pg) == [{'id': i}] and rows(pg) == had and len(asked) == (how != 'thrown away'), (gone(pg), i, asked)); c.close()
        c, pg = opened(); typed(pg, 'Plays bass'); js(pg, LINKS); half(pg); js(pg, 'window.__tableFail = { conversations: true }'); js(pg, "location.hash = '#/contacts'"); go(pg, 2500); check('if that fails it isn’t sent again', len(gone(pg)) == 1, gone(pg)); c.close()
    part('a new note that points at nobody', alone)
    def newpin():
        c, pg = opened(); typed(pg, 'Plays bass'); pg.locator('.pintick input').check(); js(pg, "window.__rpcFailIf = n => n === 'note_pin'"); half(pg); js(pg, MEND); n = sent(pg); btn(pg, 'Cancel', FORM).click(); go(pg, 600)
        check('a new note, its pin not saved, then Cancel: it’s on their page already, so it stays, and the pinned one stays pinned', lost(pg).count() == 0 and pg.locator(FORM).count() == 0 and sent(pg) == n and not gone(pg) and len(notes(pg)) == 4 and 'Books the big' in notes(pg)[0] and 'Pinned' in notes(pg)[0], (notes(pg), sent(pg) - n)); c.close()
    part('a new note with its pin not saved', newpin)
    def stale():
        c, pg = opened(); menu(pg, 'Books the big', 'Edit'); endtype(pg, ' Yes.'); menu(pg, 'small', 'Pin this note'); save(pg); check('another was pinned while the pinned one was being changed: Save with the tick on pins it', 'Books the big' in notes(pg)[0] and 'Pinned' in notes(pg)[0] and calls(pg, 'note_pin')[-1]['p_conversation'] == N1, (notes(pg), calls(pg, 'note_pin'))); c.close()
    part('a pin that moved', stale)
    def slow():
        for what in ('a new one', 'an older one'):
            c, pg = opened(); (typed(pg, 'Plays bass') if what == 'a new one' else (menu(pg, 'Said hello', 'Edit'), endtype(pg, ' Plays bass')))
            if what != 'a new one': js(pg, 'window.__hold = { conversation_links: 1 }'); btn(pg, 'Save', FORM).click(); go(pg, 200); js(pg, "window.__release('conversation_links'); window.__hold = { conversation_links: true }")
            else: js(pg, 'window.__hold = { conversation_links: true }'); btn(pg, 'Save', FORM).click()
            go(pg, 500); check(what + ', saved, and the list not read yet: no form is open to type in, and the note is there', pg.locator(FORM).count() == 0 and any('Plays bass' in x for x in notes(pg)) and 'Saved' in text(pg, 'body'), notes(pg))
            js(pg, "window.__release('conversation_links')"); go(pg, 600); check(what + ': and once it’s read', len(notes(pg)) == (4 if what == 'a new one' else 3) and pg.locator(FORM).count() == 0 and js(pg, "document.activeElement !== document.body"), notes(pg)); c.close()
        c, pg = opened(); typed(pg, 'Plays bass'); js(pg, 'window.__hold = { conversation_links: true }'); btn(pg, 'Save', FORM).click(); go(pg, 400); typed(pg, 'And drums'); js(pg, "window.__release('conversation_links')"); go(pg, 600); pg.keyboard.type(' too')
        check('another note started before the list is read: it stays, and so does the caret', text(pg, ED).strip() == 'And drums too' and len(notes(pg)) == 4, (notes(pg), text(pg, '.pnotes'))); c.close()
    part('a slow read after a save', slow)
    def tagmore():
        c, pg = opened(); btn(pg, 'Tag').click(); pg.keyboard.type('drums'); js(pg, 'window.__rpcSlow = { contact_tag_set: 500 }'); btn(pg, 'Done').click(); pg.locator('.ctags input').fill('bass'); go(pg, 900); check('a tag typed while another saves with Done: still there', pg.locator('.ctags input').count() == 1 and pg.locator('.ctags input').input_value() == 'bass' and 'DRUMS' in text(pg, '.ctags'), text(pg, '.ctags')); c.close()
    part('a tag typed while another saves', tagmore)

    # ---------- from search ----------
    def found():
        for kind, target, name, at in (('member', TED, 'Ted Bell', '/m/'), ('offline', OLI, 'Olga Reed', '/person/')):
            n = [note(uid(0xd0 + i), f'Talk number {i}. ' + 'It went on and on. ' * 12, f'{YEAR - 1}-09-{i + 1:02}') for i in range(8)]; x = full(kind, target); x['tables']['conversations'] += n; x['tables']['conversation_links'] += [to(y['id'], kind, target) for y in n]; hit = n[0]
            none = {k: 0 for k in ('people', 'businesses', 'events', 'wires', 'boards', 'help')}; x['rpc']['search_v2'] = {'counts': {**none, 'notes': 1}, 'found': {**none, 'notes': 1}, 'total': 1, 'cities': [], 'near': [], 'facets': None, 'results': {**{k: [] for k in none}, 'notes': [{'id': hit['id'], 'body': hit['body'], 'happened_on': hit['happened_on'], 'links': [{'kind': kind, 'id': target, 'name': name}]}]}}
            c, pg = opened(x, '#/search/number%200'); go(pg, 600); pg.locator('main .hitrow a').first.click(); go(pg, 1500); el = pg.locator('.conv', has_text='Talk number 0.')
            check(f'a note found in search ({kind}): its person’s page, with the notes up, at that note', at in pg.url and name in text(pg) and el.count() == 1 and el.is_visible() and js(pg, "(() => { const r = [...document.querySelectorAll('.conv')].find(x => x.innerText.includes('Talk number 0.')).getBoundingClientRect(); return r.top >= 0 && r.top < innerHeight; })()"), (pg.url, text(pg)[:300])); shot(pg, 'Fromsearch-' + kind); c.close()
    part('a note found in search', found)

    # ---------- nothing typed is lost ----------
    c, pg = opened(); typed(pg, 'Plays bass'); tab(pg, 'about'); tab(pg, 'notes'); check('after the other tab', text(pg, ED).strip() == 'Plays bass'); btn(pg, 'Adding a note').click(); check('Adding a note pressed: it stays, with the focus in it', js(pg, "document.activeElement.matches('.editor')") and text(pg, ED).strip() == 'Plays bass')
    menu(pg, 'Said hello', 'Edit'); f = pg.locator('.notelist .convform'); f.locator('.editor').click(); pg.keyboard.type('More. '); btn(pg, 'Save', '.newnote').click(); go(pg, 500)
    check('one saved while another is being changed: that one’s words stay', 'More.' in f.locator('.editor').inner_text() and count(pg) == 'Notes 4', count(pg)); menu(pg, 'small', 'Pin this note'); check('and after a pin', 'More.' in f.locator('.editor').inner_text())
    # the list can't be read, then Try again: neither the one being changed nor a new one goes
    typed(pg, 'Plays drums'); js(pg, 'window.__tableFail = { conversation_links: true }'); menu(pg, 'small', 'Unpin'); both = lambda: 'More.' in f.locator('.editor').inner_text() and 'Plays drums' in text(pg, '.newnote .editor')
    check('the notes can’t be read again: both being written stay', pg.locator('.notelist .partfailed').count() == 1 and both(), text(pg, '.pnotes')); js(pg, 'window.__tableFail = {}'); pg.locator('.notelist .partfailed button').click(); go(pg)
    check('and after Try again', pg.locator('.partfailed').count() == 0 and count(pg) == 'Notes 4' and both(), text(pg, '.pnotes')); drop(pg, '.newnote')
    stay[0] = True; js(pg, "location.hash = '#/contacts'"); go(pg); check('leaving asks first', len(asked) == 1 and 'Leave without saving?' in asked[0] and '/m/ted' in pg.url and 'More.' in f.locator('.editor').inner_text(), (asked, pg.url)); btn(pg, 'Cancel', '.notelist .convform').click(); go(pg, 600)
    check('Cancel with words changed asks, with Keep writing first', lost(pg).count() == 1 and 'Throw away this draft?' in text(pg, 'dialog.notelost') and js(pg, 'document.activeElement.innerText') == 'Keep writing', text(pg, 'body')[-300:]); shot(pg, 'Notethrow')
    if lost(pg).count(): pg.keyboard.press('Enter'); go(pg); check('Keep writing keeps them, and the focus is back in them', f.count() == 1 and 'More.' in f.locator('.editor').inner_text() and js(pg, "document.activeElement.matches('.editor')")); drop(pg, '.notelist .convform')
    check('thrown away: the note as it was', any('Said hello.' in x for x in notes(pg)) and 'More.' not in str(notes(pg))); asked.clear(); js(pg, "location.hash = '#/contacts'"); go(pg); check('and then leaving doesn’t ask', not asked and '/contacts' in pg.url, asked); c.close()
    c, pg = opened(path='#/contacts'); js(pg, "location.hash = '#/m/ted/note'"); go(pg, 1300); pg.keyboard.type('Plays bass'); check('/note opens it, ready to type', text(pg, ED).strip() == 'Plays bass'); stay[0] = True; pg.go_back(); go(pg); check('the Back button asks too, and it stays', len(asked) == 1 and text(pg, ED).strip() == 'Plays bass', asked)
    c.close()
    c, pg = opened(path='#/m/ted'); tab(pg, 'notes'); btn(pg, 'Tag').click(); pg.keyboard.type('drums'); stay[0] = True; js(pg, "location.hash = '#/contacts'"); go(pg); check('a tag being typed is asked about too', len(asked) == 1 and pg.locator('.ctags input').input_value() == 'drums'); shot(pg, 'Contactnotes_tag')

    # ---------- tags ----------
    js(pg, "window.__rpcFailIf = n => n === 'contact_tag_set'"); btn(pg, 'Add tag').click(); go(pg); check('a tag that didn’t save: said, and still in the box', box(pg, '.ctags') == KEPT('Add tag') and pg.locator('.ctags input').input_value() == 'drums', text(pg, '.ctags')); shot(pg, 'Contactnotes_tagfailed')
    js(pg, 'window.__rpcFailIf = null; window.__rpcs = []'); btn(pg, 'Add tag').click(); go(pg); check('added', calls(pg, 'contact_tag_set') == [{'p_contacts': [TED], 'p_tag': 'drums', 'p_on': True}] and 'DRUMS' in text(pg, '.ctags') and pg.locator('.ctags input').input_value() == '', text(pg, '.ctags'))
    btn(pg, 'Remove the tag venues').click(); go(pg); pg.keyboard.type('bass'); btn(pg, 'Done').click(); go(pg)
    check('one taken off, and one typed goes in with Done', calls(pg, 'contact_tag_set')[1:] == [{'p_contacts': [TED], 'p_tag': 'venues', 'p_on': False}, {'p_contacts': [TED], 'p_tag': 'bass', 'p_on': True}] and pg.locator('.notetag').all_inner_texts() == ['BOOKER', 'DRUMS', 'BASS'] and pg.locator('.ctags input').count() == 0, calls(pg, 'contact_tag_set')); c.close()

    # ---------- everyone else ----------
    c, pg = opened(full(target=JO), '#/m/jomarsh/notes'); check('not connected: the same tab, with the tags to read', len(notes(pg)) == 3 and count(pg) == 'Notes 3' and 'BOOKER' in text(pg, '.ctags') and btn(pg, 'Tag').count() == 0 and btn(pg, 'Add a note').count() == 1, text(pg)); shot(pg, 'Notconnected_notes'); typed(pg, 'Plays bass'); save(pg); check('and a note saves', count(pg) == 'Notes 4'); c.close()
    c, pg = opened(full('offline', OLI), '#/person/' + OLI); check('not on the app: the same notes, under a heading', len(notes(pg)) == 3 and 'NOTES' in text(pg).upper() and 'Only you see these' in text(pg), text(pg)); shot(pg, 'Offline_notes'); typed(pg, 'Plays bass'); pg.locator('.pintick input').check(); save(pg)
    check('and a note saves there', calls(pg, 'note_pin')[0]['p_kind'] == 'offline' and 'Plays bass' in notes(pg)[0], notes(pg)); shot(pg, 'Offline_notes-saved'); c.close()
    x = full(); x['heldMembers'] = [TED]; c, pg = opened(x, '#/m/' + TED); check('not available for now: your notes, and a new one', len(notes(pg)) == 3 and 'Your notes are still here.' in text(pg), text(pg)); typed(pg, 'Plays bass'); shot(pg, 'Contact_notavailable-adding'); save(pg); check('it saves', len(notes(pg)) == 4); c.close()
    x = full(contact_tags=[]); x['heldMembers'] = [TED]; c, pg = opened(x, '#/m/' + TED, init='window.__tableFail = { conversations: true };'); check('there, notes that can’t be read are said, never as none', pg.locator('.notelist .partfailed').count() == 1, text(pg)); c.close()
    x = full(target=GONE, former_contacts=[{'owner': ME, 'member': GONE, 'name': 'Nia Vale'}]); x['rpc']['former_members'] = [GONE]; c, pg = opened(x, '#/m/' + GONE); check('no longer on the app: your notes', len(notes(pg)) == 3 and 'Nia Vale' in text(pg), text(pg)); shot(pg, 'Contact_gone'); c.close()

    # ---------- the other languages ----------
    for lang in ('ja', 'es-419'):
        w = T[lang]; c, pg = opened(lang=lang); fits(pg, lang + ' the tab'); check(lang + ': its own words', all(w[k] in text(pg) for k in ('notes.only_you', 'notes.add', 'notes.pinned', 'ctags.tag')), text(pg)); shot(pg, 'Contactnotes-' + lang)
        btn(pg, w['notes.add']).click(); pg.keyboard.type('@Fri'); go(pg, 600); fits(pg, lang + ' adding'); check(lang + ': adding', all(w[k] in text(pg) for k in ('notes.adding', 'notes.new', 'notes.pin', 'notes.help', 'notes.contact')), text(pg)); shot(pg, 'Noteadd-' + lang); c.close()
    b.close()
print('errors:', errs)
