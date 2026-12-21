# A board thread keeps what you're writing (review-fixes 23): text in the main reply box and in a reply-to-a-reply box
# survives "useful", a reply's bell and favourite, marking the answer and sending another reply. Each control shows its
# new state, the thread isn't loaded again for any of them except sending, and the window stays where it was.
# Usage: python3 tools/replykept_check.py [390|1280]   (needs the local server from check.sh on FS_TEST_PORT)
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
qr = 'export default {toCanvas(){return Promise.resolve()}}'
BD = '00000000-0000-4000-8000-0000000000d1'
P1 = '00000000-0000-4000-8000-0000000000f1'
R1, R2, R3, R4 = ('00000000-0000-4000-8000-0000000000a%d' % n for n in (1, 2, 3, 4))
me = {'id': 'u1', 'handle': 'timbern', 'first_name': 'Tim', 'last_name': 'Bern', 'city': 'Auckland', 'about': {}, 'locale': 'en', 'interests': [],
      'searchable': True, 'card_photo': False, 'pass_on': False, 'deleting_at': None, 'avatar_path': None}
ana = {'id': 'u2', 'handle': 'ana', 'name': 'Ana Ruiz', 'roles': 'Music supervisor', 'company': None, 'avatar_path': None}
ben = {'id': 'u3', 'handle': 'ben', 'name': 'Ben Ortiz', 'roles': 'Publisher', 'company': None, 'avatar_path': None}
rep = lambda i, parent, body, who, useful=0: {'id': i, 'parent_id': parent, 'body': body, 'hidden': False, 'created_at': '2026-12-04T09:00:00+00:00', 'mine': False,
                                              'useful': useful, 'i_found_useful': False, 'bell': False, 'fav': False, 'author': who}
post = {'id': P1, 'board_id': BD, 'board': 'Sync rights', 'rights_note': False, 'kind': 'discussion', 'title': 'Who has the publishing on Marea?', 'body': 'Anyone?', 'fields': {},
        'created_at': '2026-12-04T08:00:00+00:00', 'hidden': False, 'answer_reply': R1, 'pinned': False, 'mine': True, 'moderator': False, 'bell': None, 'fav': False,
        'bell_people': [], 'author': me,
        'replies': [rep(R1, None, 'Koze Music since 2021.', ben, 2), rep(R2, None, 'Maybe ask the label. ' * 30, ana), rep(R3, R1, 'Confirmed with Koze today.', ben),
                    rep(R4, None, 'One more thought. ' * 30, ben)]}
mock = {'session': {'user': {'id': 'u1', 'email': 'tim@example.com'}},
        'tables': {'profiles': [me], 'profile_private': [{'id': 'u1', 'channels': {}, 'card_shows': {}, 'board_digest': True}], 'businesses': [], 'business_members': [],
                   'events': [], 'connections': [], 'rsvps': []},
        'rpc': {'am_i_admin': False, 'my_signup': None, 'my_notification_count': 0, 'board_post': post, 'board_reply_create': 'new-reply',
                'board_mention_search': {'people': [], 'businesses': []}, 'my_contact_tag_names': []}}
errors = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(detail)[:300]))
    if not ok: errors.append(f'{W}: ' + name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width': W, 'height': 700})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + ';')
    # both addresses of each library, so this passes before and after the libraries were saved into the repo
    for pat in ('**/vendor/supabase-js-*.js',):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    for pat in ('**/vendor/qrcode-*.js',):
        ctx.route(pat, lambda r: r.fulfill(status=200, content_type='application/javascript', body=qr))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []
    pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.on('dialog', lambda d: d.accept())
    pg.goto(BASE + '/app/#/post/' + P1); pg.wait_for_timeout(1500)
    rpcs = lambda fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    loads = lambda: len(rpcs('board_post'))
    main_box = pg.locator('.replyform .editor')
    nested_box = lambda: pg.locator('#r-' + R2 + ' .subreply .editor')
    texts = lambda: (main_box.inner_text().strip() if main_box.count() else None, nested_box().inner_text().strip() if nested_box().count() else None)
    def menu(rid, text):
        pg.locator('#r-' + rid + ' > .replytools .moremenu > summary').click(); pg.wait_for_timeout(150)
        pg.locator('#r-' + rid + ' > .replytools [role=menuitem]', has_text=text).click(); pg.wait_for_timeout(600)
    def menu_has(rid, text):
        return pg.locator('#r-' + rid + ' > .replytools [role=menuitem]', has_text=text).count() == 1

    # the two drafts: the main reply, and a reply to Ana's reply
    main_box.click(); pg.keyboard.type('My main draft')
    pg.locator('#r-' + R2 + ' > .replytools button', has_text='Reply').click(); pg.wait_for_timeout(200)
    nested_box().click(); pg.keyboard.type('My nested draft')
    check('both drafts are typed', texts() == ('My main draft', 'My nested draft'), texts())
    first = loads()
    # The editor pulls the line being typed back into view 60 ms after each keystroke (notes.js). Let the last of those
    # run before the window is moved, so the page is laid out the same way on a fast machine and a slow one
    # (working-notes 21: on a slow one it ran first, and the test's own next click then moved the window).
    pg.wait_for_timeout(200)
    # put Ben's useful button in view, a little way down the page
    pg.locator('#r-' + R4).evaluate("el => el.scrollIntoView({ block: 'center' })"); pg.wait_for_timeout(200)
    # The caret is still in the nested box from the typing, so nothing is clicked here: a Playwright click scrolls
    # what it clicks into view, and from here to "useful" the test must not move the window itself.
    check('before useful, the caret is in the nested box', pg.evaluate("!!(document.activeElement && document.activeElement.closest('#r-%s .subreply'))" % R2))

    # "useful" on Ben's last reply: count and pressed state change, the drafts stay
    pg.evaluate('window.__rpcSlow = { board_post: 300 }')   # a real connection takes a moment
    useful = pg.locator('#r-' + R4 + ' > .replytools button', has_text='Useful')
    y0 = pg.evaluate('window.scrollY')   # read last, so the check below measures only what pressing "useful" does
    useful.evaluate('el => el.click()'); pg.wait_for_timeout(900)
    pg.evaluate('window.__rpcSlow = null'); pg.wait_for_timeout(200)
    check('useful is sent', rpcs('board_mark_useful') == [{'p_reply': R4, 'p_on': True}], rpcs('board_mark_useful'))
    u = pg.locator('#r-' + R4 + ' > .replytools button', has_text='Useful')
    check('useful shows pressed, with the new count', u.count() == 1 and u.get_attribute('aria-pressed') == 'true' and 'Useful · 1' in u.inner_text(), u.inner_text() if u.count() else '')
    check('after useful, both drafts are still there', texts() == ('My main draft', 'My nested draft'), texts())
    check('after useful, the caret is still in the nested box', pg.evaluate("!!(document.activeElement && document.activeElement.closest('#r-%s .subreply'))" % R2))
    check('after useful, the window stays where it was', abs(pg.evaluate('window.scrollY') - y0) <= 1, (y0, pg.evaluate('window.scrollY')))

    # a reply's bell and favourite, from its "…" menu
    menu(R1, 'Tell me about replies')
    check('the bell is sent', rpcs('board_bell') == [{'p_post': P1, 'p_reply': R1, 'p_scope': 'all'}], rpcs('board_bell'))
    pg.locator('#r-' + R1 + ' > .replytools .moremenu > summary').click(); pg.wait_for_timeout(150)
    check('the bell now offers to turn off', menu_has(R1, 'Turn off the bell'))
    pg.keyboard.press('Escape')
    check('after the bell, both drafts are still there', texts() == ('My main draft', 'My nested draft'), texts())
    menu(R1, 'Save to my library')
    check('the favourite is sent', rpcs('board_fav') == [{'p_post': P1, 'p_reply': R1, 'p_on': True}], rpcs('board_fav'))
    pg.locator('#r-' + R1 + ' > .replytools .moremenu > summary').click(); pg.wait_for_timeout(150)
    check('the favourite now offers to take it out', menu_has(R1, 'Take out of my library'))
    pg.keyboard.press('Escape')
    check('after the favourite, both drafts are still there', texts() == ('My main draft', 'My nested draft'), texts())

    # the asker marks Ana's reply as the answer: it's marked and goes first, the drafts stay
    menu(R2, 'Mark as the answer')
    check('mark answer is sent', rpcs('board_mark_answer') == [{'p_post': P1, 'p_reply': R2}], rpcs('board_mark_answer'))
    firsts = pg.locator('.replies:not(.sub) > .reply')
    check('the new answer is marked and first', 'answer' in (firsts.first.get_attribute('class') or '') and firsts.first.get_attribute('id') == 'r-' + R2
          and pg.locator('.reply.answer').count() == 1, [firsts.nth(i).get_attribute('id') for i in range(firsts.count())])
    check('after marking the answer, both drafts are still there', texts() == ('My main draft', 'My nested draft'), texts())
    check("none of these loaded the thread again", loads() == first, loads())

    # sending the main reply: its box empties, the nested draft stays
    pg.locator('.replyform button[type=submit]').click(); pg.wait_for_timeout(900)
    check('the reply is sent', rpcs('board_reply_create') == [{'p_post': P1, 'p_body': 'My main draft', 'p_parent': None}], rpcs('board_reply_create'))
    check('after sending, its box is empty and the other draft is still there', texts() == ('', 'My nested draft'), texts())
    check('no page errors', not pe, pe)
    ctx.close(); b.close()
print('errors:', errors)
