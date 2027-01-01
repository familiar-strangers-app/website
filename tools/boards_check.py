# Member roles and boards v1 (roadmap steps 3 and 4): the boards list (invites, ask to join, digest switch),
# a board, a thread (answer, found this useful, report, reply with the board-only @ picker), a new post with
# the four kinds, the moderator's page, notes for you with the menu count, the admin roles page, and
# "Invite to a board" on a list's page.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
BD = '00000000-0000-4000-8000-0000000000d1'
BD2 = '00000000-0000-4000-8000-0000000000d2'
BD3 = '00000000-0000-4000-8000-0000000000d3'
P1 = '00000000-0000-4000-8000-0000000000f1'
R1, R2, R3 = '00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-0000000000a3'
G1 = '00000000-0000-4000-8000-0000000000c1'
BEN = '00000000-0000-4000-8000-0000000000b9'
BIZ = '00000000-0000-4000-8000-0000000000b1'
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[],
      'searchable':True,'card_photo':False,'pass_on':False,'deleting_at':None,'avatar_path':None}
ana = {'id':'u2','handle':'ana','name':'Ana Ruiz','roles':'Music supervisor','company':'Loop Sync','avatar_path':None}
ben = {'id':BEN,'handle':'ben','name':'Ben Ortiz','roles':'Publisher','company':None,'avatar_path':None}
def mock(mod=True, admin=False, **kw):
    post = {'id':P1,'board_id':BD,'board':'Sync rights','rights_note':True,'kind':'rights','title':'Who has the publishing on Marea?',
            'body':'Master is with @[Northside](b:' + BIZ + '). Ask @[Ben](m:' + BEN + ').','fields':{'song':'Marea','artist':'Vela','recording':'Live at Roundhouse, 2019'},
            'created_at':'2026-12-04T08:00:00+00:00','hidden':False,'answer_reply':R1,'pinned':False,'mine':True,'moderator':mod,'bell':'all','fav':False,'bell_people':[],'author':ana,
            'replies':[{'id':R1,'parent_id':None,'body':'Koze Music since 2021.','hidden':False,'created_at':'2026-12-04T09:00:00+00:00','mine':False,'useful':2,'i_found_useful':False,'bell':False,'fav':False,'author':ben},
                       {'id':R2,'parent_id':None,'body':'Not sure, maybe ask the label.','hidden':False,'created_at':'2026-12-04T10:00:00+00:00','mine':False,'useful':0,'i_found_useful':False,'bell':False,'fav':False,'author':ana},
                       {'id':R3,'parent_id':R1,'body':'Confirmed with Koze today.','hidden':False,'created_at':'2026-12-04T11:00:00+00:00','mine':False,'useful':0,'i_found_useful':False,'bell':False,'fav':False,'author':ben}]}
    m = {'session':{'user':{'id':'u1','email':'tim@example.com'}},
         'tables':{'profiles':[me], 'profile_private':[{'id':'u1','channels':{},'card_shows':{},'business_lists':True,'board_digest':True}],
                   'businesses':[], 'business_members':[], 'events':[], 'connections':[], 'rsvps':[]},
         'rpc':{'am_i_admin':admin,'my_signup':None,
                'my_boards':{'mine':[{'id':BD,'slug':'sync-rights-abc123','name':'Sync rights','description':'Who controls what','role':'moderator' if mod else 'member','members':12,'new':2,'visibility':'private','tags':[{'id':'t1','name':'Sync'}],
                                      'latest':{'id':P1,'title':'Who has the publishing on Marea?','answered':True}}],
                             'others':[{'id':BD2,'slug':'briefs-x','name':'Briefs','description':'Live briefs','members':5,'requested':False,'visibility':'public','tags':[{'id':'t2','name':'Briefs'}]},
                                       {'id':BD3,'slug':'pub-x','name':'Publishing talk','description':'Admin and royalties','members':9,'requested':False,'visibility':'public','tags':[{'id':'t3','name':'Publishing'}]}],
                             'invites':[{'id':'inv1','board_id':BD2,'board':'Briefs','as_moderator':False,'from':'Ana Ruiz'}],
                             'can_create':mod,'staff':False,'digest':True},
                'board_view':{'id':BD,'name':'Sync rights','description':'Who controls what','rights_note':True,'member':True,'visibility':'private','tags':[{'id':'t1','name':'Sync'}],'moderator':mod,'members':12,'requests':1 if mod else None,'reports':1 if mod else None},
                'board_posts_page':{'pinned':[{'id':'pinned1','kind':'discussion','title':'Read this first','fields':{},'created_at':'2026-12-01T08:00:00+00:00','hidden':False,'answered':False,'pinned':True,'replies':0,'author':ana}],'items':[{'id':P1,'kind':'rights','title':'Who has the publishing on Marea?','fields':{'song':'Marea','artist':'Vela'},'created_at':'2026-12-04T08:00:00+00:00',
                                              'hidden':False,'answered':True,'replies':2,'author':ana}],'more':False},
                'board_post':post,
                'board_mention_search':{'people':[{'id':BEN,'name':'Ben Ortiz','sub':'Publisher'}],'businesses':[{'id':BIZ,'name':'Northside Records'}]},
                'board_post_create':P1,'board_reply_create':R2,'board_invite':3,'board_invite_answer':BD2,'board_create':BD,
                'board_requests_page':{'counts':{'waiting':1,'approved':1,'turned_down':0,'all':2},'total':2,'rows':[
                    {'id':'rq1','note':'I clear sync for TV','created_at':'2026-12-04T08:00:00+00:00','status':'waiting','decided_at':None,'decided_by':None,'profile_id':'u3','handle':'cat','name':'Cat Lee','roles':'Clearance','company':None,'city':'Auckland','avatar_path':None},
                    {'id':'rq2','note':None,'created_at':'2026-12-03T08:00:00+00:00','status':'approved','decided_at':'2026-12-03T09:00:00+00:00','decided_by':{'name':'Tim Bern','handle':'timbern'},'profile_id':'u4','handle':'dev','name':'Dev Shah','roles':'Editor','company':None,'city':'Wellington','avatar_path':None}]},
                'board_reports_list':[{'id':'rp1','post_id':P1,'reply_id':R2,'reason':'Not sure this is right','created_at':'2026-12-04T11:00:00+00:00','title':'Who has the publishing on Marea?','text':'Not sure, maybe ask the label.','reporter':'Dev Shah'}],
                'board_members_list':[{'profile_id':'u1','handle':'timbern','name':'Tim Bern','roles':'Connector','company':None,'avatar_path':None,'moderator':True},
                                      {'profile_id':BEN,'handle':'ben','name':'Ben Ortiz','roles':'Publisher','company':None,'avatar_path':None,'moderator':False}],
                'my_lists':[{'id':G1,'name':'Rights people','business_id':None,'count':4}],
                'board_tag_suggest':[{'id':'t1','name':'Sync','uses':3,'same':False}],
                'board_library':{'items':[{'post_id':P1,'reply_id':R1,'board_id':BD,'board':'Sync rights','title':'Who has the publishing on Marea?','kind':'rights','text':'Koze Music since 2021.',
                                           'written_at':'2026-12-04T09:00:00+00:00','saved_at':'2026-12-04T12:00:00+00:00','bell':False,'scope':None,'fav':True,'is_answer':True,'author':'Ben Ortiz'},
                                          {'post_id':P1,'reply_id':None,'board_id':BD,'board':'Sync rights','title':'Who has the publishing on Marea?','kind':'rights','text':'Anyone?',
                                           'written_at':'2026-12-04T08:00:00+00:00','saved_at':'2026-12-04T08:00:00+00:00','bell':True,'scope':'all','fav':False,'is_answer':False,'author':'Ana Ruiz'}],
                                 'total':2,'boards':[{'id':BD,'name':'Sync rights'}]},
                'my_notifications':[{'id':3,'kind':'board_reply','created_at':'2026-12-04T12:00:00+00:00','seen':False,'board_id':BD,'board':'Sync rights','post_id':P1,'post':'Who has the publishing on Marea?','reply_id':R3,'count':5,'others':2,'actor':'Ben Ortiz','actor_handle':'ben'},
                                    {'id':1,'kind':'board_mention','created_at':'2026-12-04T09:00:00+00:00','seen':False,'board_id':BD,'board':'Sync rights','post_id':P1,'post':'Who has the publishing on Marea?','reply_id':None,'actor':'Ana Ruiz','actor_handle':'ana'},
                                    {'id':2,'kind':'board_request','created_at':'2026-12-04T08:00:00+00:00','seen':True,'board_id':BD,'board':'Sync rights','post_id':None,'post':None,'reply_id':None,'actor':'Cat Lee','actor_handle':'cat'}],
                'admin_member_roles':[{'id':'u2','handle':'ana','name':'Ana Ruiz','roles':'Music supervisor','city':'Auckland','avatar_path':None,'member_roles':['moderator']}],
                'my_contact_tag_names':[]}}
    for k, v in kw.get('rpc', {}).items(): m['rpc'][k] = v
    return m
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + f'{size}: ' + name + ('' if ok else '  ' + str(detail)[:400]))
    if not ok: errs.append(f'{size}: ' + name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, lang='en', answer='Looks wrong'):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept(answer))
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    def menu(pg, scope, text):
        pg.locator(scope + ' > .replytools .moremenu > summary').click(); pg.wait_for_timeout(150)
        pg.locator(scope + ' > .replytools [role=menuitem]', has_text=text).click()
    wide = lambda pg: pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')
    url = BASE + '/app/#/'

    # 1. the boards list
    c, pg = ctx_for(mock())
    pg.goto(url + 'boards'); pg.wait_for_timeout(1300)
    txt = pg.locator('main').inner_text()
    check('menu has Boards and Inbox', pg.locator('.side-nav a[href="#/boards"]').count() == 1 and pg.locator('.side-nav a[href="#/notes"]').count() == 1)
    check('menu shows how many are unread in Priority', pg.locator('.side-nav a[href="#/notes"] .navcount').inner_text() == '1' if pg.locator('.side-nav a[href="#/notes"] .navcount').count() else False)
    check('lists your board with new posts and the latest', 'Sync rights' in txt and '2 new' in txt and 'Latest: Who has the publishing on Marea?' in txt, txt[:500])
    check('a moderator can create a board', pg.locator('a[href="#/boards/new"]').count() == 1)
    check('page fits the screen', not wide(pg))
    pg.locator('button', has_text='Ask to join').first.click(); pg.wait_for_timeout(200)
    pg.locator('.askrow input').first.fill('I run sync at Loop'); pg.locator('.askrow button', has_text='Send').first.click(); pg.wait_for_timeout(500)
    check('ask to join sends the note', rpcs(pg, 'board_request_join') == [{'p_board': BD2, 'p_note': 'I run sync at Loop'}], rpcs(pg, 'board_request_join'))
    dg = pg.locator('label.ch', has_text='Weekly email').locator('input')
    check('digest switch is on', dg.is_checked())
    dg.uncheck(); pg.wait_for_timeout(500)
    upd = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profile_private' and w['op'] == 'update']
    check('switching the digest off saves', upd and upd[-1] == {'board_digest': False}, upd)
    pg.locator('button', has_text='Join').first.click(); pg.wait_for_timeout(600)
    check('accepting an invite', rpcs(pg, 'board_invite_answer') == [{'p_invite': 'inv1', 'p_accept': True}] and pg.url.endswith('#/boards/' + BD2), (rpcs(pg, 'board_invite_answer'), pg.url))
    c.close()

    # 2. a board, as a plain member: no create, no moderate
    c, pg = ctx_for(mock(mod=False))
    pg.goto(url + 'boards'); pg.wait_for_timeout(1100)
    check('members without the permission can\'t create boards', pg.locator('a[href="#/boards/new"]').count() == 0)
    pg.goto(url + 'boards/' + BD); pg.wait_for_timeout(1200)
    txt = pg.locator('main').inner_text()
    check('board shows its posts and the rights note', 'Who has the publishing on Marea?' in txt and 'not legal advice' in txt and 'Answered' in txt, txt[:500])
    check('no moderate button for a member', pg.locator('a[href="#/boards/' + BD + '/mod"]').count() == 0)
    pg.locator('.actions .moremenu > summary').click(); pg.wait_for_timeout(150)
    check('no Moderator tools in the menu for a member', pg.locator('.actions [role=menuitem]', has_text='Moderator tools').count() == 0, pg.locator('.actions .menu-pop').inner_text())
    pg.keyboard.press('Escape')
    pg.locator('.chiprow a', has_text='Briefs').click(); pg.wait_for_timeout(800)
    check('kind tabs filter', rpcs(pg, 'board_posts_page')[-1].get('p_kind') == 'brief', rpcs(pg, 'board_posts_page')[-1])
    c.close()

    # 3. a new post: kinds, the boxes for each, and the board-only @ picker
    c, pg = ctx_for(mock())
    pg.goto(url + 'boards/' + BD + '/new'); pg.wait_for_timeout(1200)
    check('ask about ownership rights is first, with song, artist and recording only', pg.locator('[role=radio][aria-checked=true]').inner_text() == 'Ask about ownership rights' and pg.locator('input[name=song]').count() == 1 and pg.locator('input[name=recording]').count() == 1 and pg.locator('input[name=writers], input[name=territory], input[name=use]').count() == 0)
    pg.locator('[role=radio]', has_text='Brief').click(); pg.wait_for_timeout(100)
    check('a brief has deadline and budget instead', pg.locator('input[name=deadline]').count() == 1 and pg.locator('input[name=song]').count() == 0)
    pg.locator('[role=radio]', has_text='Ask about ownership rights').click()
    pg.locator('label.f', has_text='Title').locator('input').fill('Who has Marea?')
    pg.locator('input[name=song]').fill('Marea'); pg.locator('input[name=artist]').fill('Vela'); pg.locator('input[name=recording]').fill('Live at Roundhouse, 2019')
    check('no # button in board posts', pg.locator('.toolbar .tool', has_text='#').count() == 0)
    ed = pg.locator('.editor'); ed.click(); pg.keyboard.type('Ask @Be'); pg.wait_for_timeout(700)
    check('@ looks only in this board', rpcs(pg, 'board_mention_search') and rpcs(pg, 'board_mention_search')[-1]['p_board'] == BD and not rpcs(pg, 'search_all'), (rpcs(pg, 'board_mention_search'), rpcs(pg, 'search_all')))
    pg.locator('.mention-opt', has_text='Ben Ortiz').click(); pg.wait_for_timeout(100)
    # mention a business none of whose admins are on the board: warned once, then it posts
    pg.evaluate("window.__MOCK.rpc.board_mention_check = [{id: '%s', name: 'Northside Records'}]" % BIZ)
    pg.keyboard.type(' and @Nor'); pg.wait_for_timeout(700)
    pg.locator('.mention-opt', has_text='Northside Records').click(); pg.wait_for_timeout(100)
    pg.locator('button[type=submit]', has_text='Post').click(); pg.wait_for_timeout(600)
    check('warned before posting a business that is not on the board', pg.locator('.mentionwarn', has_text='Northside Records').count() == 1 and pg.locator('.savebar .mentionwarn').count() == 0 and not rpcs(pg, 'board_post_create')
          and rpcs(pg, 'board_mention_check') and rpcs(pg, 'board_mention_check')[-1] == {'p_board': BD, 'p_businesses': [BIZ]}, rpcs(pg, 'board_mention_check'))
    pg.screenshot(path=f'/tmp/k/mentionwarn_{size}.png', full_page=True)
    pg.locator('button[type=submit]', has_text='Post anyway').click(); pg.wait_for_timeout(600)
    made = rpcs(pg, 'board_post_create')
    check('post saves kind, fields and the mentions', made and made[0]['p_kind'] == 'rights' and made[0]['p_fields'] == {'song': 'Marea', 'artist': 'Vela', 'recording': 'Live at Roundhouse, 2019'} and '@[Ben Ortiz](m:' + BEN + ')' in made[0]['p_body'] and '(b:' + BIZ + ')' in made[0]['p_body'], made)
    check('goes to the new thread', pg.url.endswith('#/post/' + P1), pg.url)
    c.close()

    # 4. a thread: the answer first, useful, mark answer, report, reply
    c, pg = ctx_for(mock(mod=False))
    pg.goto(url + 'post/' + P1); pg.wait_for_timeout(1300)
    txt = pg.locator('main').inner_text()
    check('thread shows the fields and the rights note', 'Marea' in txt and 'Live at Roundhouse, 2019' in txt and 'not legal advice' in txt, txt[:600])
    rc = pg.locator('main section.card > h2.first').first
    check('the reply count reads "3 replies", not in capitals', rc.inner_text().strip() == '3 replies', rc.inner_text())
    check('the answer is marked and comes first', pg.locator('.reply').first.get_attribute('class').find('answer') >= 0 and 'The answer' in pg.locator('.reply').first.inner_text())
    check('mentions link to the person and the business', pg.locator('.thread a.mention[href="#/m/' + BEN + '"]').count() == 1 and pg.locator('.thread a.mention[href="#/b/' + BIZ + '"]').count() == 1)
    pg.locator('.reply').first.locator('> .replytools button', has_text='Useful').click(); pg.wait_for_timeout(500)
    check('found this useful', rpcs(pg, 'board_mark_useful') == [{'p_reply': R1, 'p_on': True}], rpcs(pg, 'board_mark_useful'))
    menu(pg, '#r-' + R2, 'Mark as the answer'); pg.wait_for_timeout(500)
    check('the asker can change the answer', rpcs(pg, 'board_mark_answer') == [{'p_post': P1, 'p_reply': R2}], rpcs(pg, 'board_mark_answer'))
    menu(pg, '#r-' + R2, 'Report'); pg.wait_for_timeout(500)
    check('report sends the reason', rpcs(pg, 'board_report') == [{'p_post': P1, 'p_reply': R2, 'p_reason': 'Looks wrong'}], rpcs(pg, 'board_report'))
    check('no hide button for a member', pg.locator('.thread [role=menuitem]', has_text='Hide').count() == 0)
    box = pg.locator('.replyform .editor'); box.click(); pg.keyboard.type('Thanks, that helps')
    pg.locator('.replyform button[type=submit]').click(); pg.wait_for_timeout(500)
    check('reply sends', rpcs(pg, 'board_reply_create') == [{'p_post': P1, 'p_body': 'Thanks, that helps', 'p_parent': None}], rpcs(pg, 'board_reply_create'))
    check('thread fits the screen', not wide(pg))
    c.close()

    # 5. the moderator's page: requests, reports, invite a list; members and moderators
    c, pg = ctx_for(mock())
    pg.goto(url + 'boards/' + BD); pg.wait_for_timeout(1100)
    rev = pg.locator('.actions > a.btn[href="#/boards/' + BD + '/mod"]')
    check('with 2 waiting, a button says 2 to review', rev.count() == 1 and rev.inner_text().strip() == '2 to review', rev.all_inner_texts())
    pg.locator('.actions .moremenu > summary').click(); pg.wait_for_timeout(150)
    check('Moderator tools is in the menu', pg.locator('.actions a[role=menuitem][href="#/boards/' + BD + '/mod"]', has_text='Moderator tools').count() == 1)
    pg.keyboard.press('Escape')
    rev.click(); pg.wait_for_timeout(1300)
    check('the review button opens the moderation screen', pg.url.endswith('#/boards/' + BD + '/mod') and pg.locator('h1', has_text='Moderating').count() == 1, pg.url)
    txt = pg.locator('main').inner_text()
    check('shows who asked, with their note', 'Cat Lee' in txt and 'I clear sync for TV' in txt, txt[:500])
    check('requests ask the paged reader for waiting ones', (rpcs(pg, 'board_requests_page') or [{}])[0] == {'p_board': BD, 'p_status': 'waiting', 'p_q': None, 'p_sort': 'created_at', 'p_dir': 'desc', 'p_limit': 50, 'p_offset': 0},
          rpcs(pg, 'board_requests_page'))
    check('status chips: Waiting, Let in, Turned down, All', [pg.locator(f'.boardreqs .dt-chip[data-status="{k}"]').count() for k in ['waiting', 'approved', 'turned_down', 'all']] == [1, 1, 1, 1])
    done = pg.locator('.boardreqs [data-id="rq2"]').inner_text()
    check('a decided row says who let them in', 'Let in' in done and 'by Tim Bern' in done, done)
    check('a decided row has no tick box and no buttons', pg.locator('.boardreqs [data-id="rq2"] input.dt-tick').count() == 0 and pg.locator('.boardreqs [data-id="rq2"] .dt-actions').count() == 0)
    check("No thanks can't be undone: red outline", pg.locator('.boardreqs [data-id="rq1"] .dt-actions button.danger', has_text='No thanks').count() == 1)
    pg.evaluate('window.confirm = () => false')
    pg.locator('.boardreqs [data-id="rq1"] button', has_text='No thanks').click(); pg.wait_for_timeout(300)
    check('No thanks asks first; cancelling does nothing', rpcs(pg, 'board_decide') == [], rpcs(pg, 'board_decide'))
    pg.locator('.boardreqs [data-id="rq1"] .dt-tick').check(); pg.wait_for_timeout(200)
    check('bulk bar: Let 1 in, and no bulk No thanks', pg.locator('.boardreqs .dt-bar [data-bulk]').all_inner_texts() == ['Let 1 in'], pg.locator('.boardreqs .dt-bar').inner_text())
    pg.locator('.boardreqs .dt-bar [data-bulk="approve"]').click(); pg.wait_for_timeout(500)
    check('approve', rpcs(pg, 'board_decide') == [{'p_request': 'rq1', 'p_approve': True}], rpcs(pg, 'board_decide'))
    pg.locator('.boardreqs .dt-search').fill('cat'); pg.wait_for_timeout(700)
    check('request search goes to the database', rpcs(pg, 'board_requests_page')[-1].get('p_q') == 'cat', rpcs(pg, 'board_requests_page')[-1])
    check('moderator page fits the screen', not wide(pg))
    pg.locator('button', has_text='Hide').first.click(); pg.wait_for_timeout(500)
    check('hiding a reported reply', rpcs(pg, 'board_hide') == [{'p_post': P1, 'p_reply': R2, 'p_hide': True, 'p_reason': 'Not sure this is right'}], rpcs(pg, 'board_hide'))
    pg.locator('label.ch', has_text='as moderators').locator('input').check()
    pg.locator('button', has_text='Send invites').click(); pg.wait_for_timeout(500)
    check('invite a list as moderators', rpcs(pg, 'board_invite_people') == [{'p_board': BD, 'p_ids': None, 'p_list': G1, 'p_as_moderator': True}], rpcs(pg, 'board_invite_people'))
    pg.goto(url + 'boards/' + BD + '/members'); pg.wait_for_timeout(1100)
    pg.locator('button', has_text='Make moderator').click(); pg.wait_for_timeout(500)
    check('make another member a moderator', rpcs(pg, 'board_set_moderator') == [{'p_board': BD, 'p_profile': BEN, 'p_on': True}], rpcs(pg, 'board_set_moderator'))
    pg.goto(url + 'boards/new'); pg.wait_for_timeout(900)
    pg.locator('label.f', has_text='Name').locator('input').fill('Sync rights NZ')
    pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(500)
    check('create a board', rpcs(pg, 'board_create') == [{'p_name': 'Sync rights NZ', 'p_description': None, 'p_rights_note': True, 'p_visibility': 'public', 'p_tags': []}], rpcs(pg, 'board_create'))
    check('no business picked, none set', not rpcs(pg, 'board_set_business'))
    # a moderator who admins a business can say the board belongs to it
    pg.evaluate("window.__MOCK.rpc.my_admin_businesses = [{id: '%s', name: 'Northside Records', handle: 'northside'}]" % BIZ)
    pg.goto(url + 'boards/new'); pg.wait_for_timeout(900)
    pg.locator('label.f', has_text='Name').locator('input').fill('Northside sync desk')
    pg.locator('label.f', has_text='Belongs to').locator('select').select_option(BIZ)
    pg.screenshot(path=f'/tmp/k/belongsto_{size}.png', full_page=True)
    pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(600)
    sb_ = rpcs(pg, 'board_set_business')
    check('belongs to a business', len(sb_) == 1 and sb_[0]['p_business'] == BIZ, sb_)
    c.close()

    # 5b. the review button: none with nothing waiting, "1 to review" for one; Moderator tools stays in the menu
    for waiting, want in [(0, None), (1, '1 to review')]:
        bv = dict(mock()['rpc']['board_view'], requests=waiting, reports=0)
        c, pg = ctx_for(mock(rpc={'board_view': bv}))
        pg.goto(url + 'boards/' + BD); pg.wait_for_timeout(1100)
        rev = pg.locator('.actions > a.btn[href="#/boards/' + BD + '/mod"]')
        if want: check('one waiting says 1 to review', rev.count() == 1 and rev.inner_text().strip() == want, rev.all_inner_texts())
        else: check('nothing waiting: no moderation button among the main buttons', rev.count() == 0 and pg.locator('.actions > .btn').count() == 1, pg.locator('.actions').inner_text())
        pg.locator('.actions .moremenu > summary').click(); pg.wait_for_timeout(150)
        check(f'Moderator tools is in the menu ({waiting} waiting)', pg.locator('.actions a[role=menuitem][href="#/boards/' + BD + '/mod"]', has_text='Moderator tools').count() == 1)
        c.close()

    # 6. the inbox: listed, linked, and only the one that's opened is marked (inbox_check.py has the rest)
    c, pg = ctx_for(mock())
    pg.goto(url + 'notes'); pg.wait_for_timeout(1300)
    pg.locator('.msgtabs [data-tab=everything]').click(); pg.wait_for_timeout(400)
    txt = pg.locator('main').inner_text()
    check('messages say what happened', 'Ana Ruiz mentioned you in “Who has the publishing on Marea?”' in txt and 'Cat Lee asked to join Sync rights' in txt, txt[:400])
    check('a mention links to the thread, a request to the moderator page', pg.locator('[data-kind=board_mention] a.msgline[href="#/post/' + P1 + '"]').count() == 1 and pg.locator('.msg a[href="#/boards/' + BD + '/mod"]').count() == 1)
    check('opening the inbox marks nothing', rpcs(pg, 'inbox_read') == [] and pg.locator('.side-nav a[href="#/notes"] .navcount').inner_text() == '1')
    pg.locator('[data-kind=board_reply] .msgline').click(); pg.wait_for_timeout(700)
    check('opening one marks it and clears the count', rpcs(pg, 'inbox_read') == [{'p_id': 3}] and pg.locator('.side-nav a[href="#/notes"] .navcount').count() == 0)
    c.close()

    # 7. admin roles: Tim only
    c, pg = ctx_for(mock(admin=True))
    pg.goto(url + 'admin/roles'); pg.wait_for_timeout(1300)
    row = pg.locator('.roleslist li').first
    check('roles page lists members and their roles', 'Ana Ruiz' in row.inner_text() and row.locator('button.chip.on', has_text='Moderator').count() == 1, row.inner_text())
    row.locator('button.chip', has_text='Staff').click(); pg.wait_for_timeout(500)
    check('give a role', rpcs(pg, 'admin_set_role') == [{'p_profile': 'u2', 'p_role': 'staff', 'p_on': True}], rpcs(pg, 'admin_set_role'))
    c.close()
    c, pg = ctx_for(mock(admin=False))
    pg.goto(url + 'admin/roles'); pg.wait_for_timeout(1100)
    check('members can\'t open the roles page', not rpcs(pg, 'admin_member_roles') and pg.url.endswith('#/profile'), pg.url)
    c.close()

    # 8. A list's page (ticket 07): invite to a board, for moderators only
    def with_list(m):
        m['tables']['profiles'] = m['tables']['profiles'] + [{'id':'u2','handle':'ana','first_name':'Ana','last_name':'Ruiz','roles':'Music supervisor','city':'Auckland','avatar_path':None}]
        m['tables']['lists'] = [{'id':G1,'owner':'u1','business_id':None,'name':'Rights people'}]
        m['tables']['list_members'] = [{'list_id':G1,'profile_id':'u2','offline_id':None}]
        return m
    c, pg = ctx_for(with_list(mock()))
    pg.goto(url + 'contacts/list/' + G1); pg.wait_for_timeout(1400)
    pg.locator('.dt[data-table="list"] [data-id="u2"] input.dt-tick').check(); pg.wait_for_timeout(200)
    pg.locator('.dt-bar [data-bulk="board"]').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.appdialog button', has_text='Send invites').click(); pg.wait_for_timeout(800)
    inv = rpcs(pg, 'board_invite_people')
    check('invite the whole list to a board, through the list', inv and inv[0]['p_board'] == BD and inv[0]['p_ids'] is None and inv[0]['p_list'] == G1, inv)
    c.close()
    c, pg = ctx_for(with_list(mock(mod=False)))
    pg.goto(url + 'contacts/list/' + G1); pg.wait_for_timeout(1400)
    pg.locator('.dt[data-table="list"] [data-id="u2"] input.dt-tick').check(); pg.wait_for_timeout(200)
    check('no board invite for non-moderators', pg.locator('.dt-bar [data-bulk="board"]').count() == 0 and pg.locator('.dt-bar [data-bulk="takeout"]').count() == 1)
    c.close()

    # 9. Tim's additions: tags and privacy, pins, bells, favourites, replies to replies, person bell, library, folded notes
    c, pg = ctx_for(mock())
    pg.goto(url + 'boards'); pg.wait_for_timeout(1300)
    check('private boards are marked', 'Private' in pg.locator('.boardlist').first.inner_text())
    pg.locator('.chiprow .fchip', has_text='Publishing').click(); pg.wait_for_timeout(200)
    vis = [x for x in pg.locator('.boardlist').nth(1).locator('li').all() if x.is_visible()]
    check('filtering by subject', len(vis) == 1 and 'Publishing talk' in vis[0].inner_text(), [x.inner_text()[:30] for x in vis])
    pg.goto(url + 'boards/new'); pg.wait_for_timeout(900)
    pg.locator('label.f', has_text='Name').locator('input').fill('Sync NZ')
    pg.locator('[role=radio]', has_text='Private').click()
    pg.locator('.tagpicker input').fill('syn'); pg.wait_for_timeout(600)
    check('similar subjects are offered first', pg.locator('.tagsuggest .chip').first.inner_text().startswith('Sync'), pg.locator('.tagsuggest').inner_text())
    pg.locator('.tagsuggest .chip').first.click()
    pg.locator('.tagpicker input').fill('Library music'); pg.wait_for_timeout(600)
    pg.locator('.tagsuggest .chip.add').click()
    pg.locator('form button[type=submit]').click(); pg.wait_for_timeout(500)
    made = rpcs(pg, 'board_create')
    check('create sends privacy and subjects', made and made[-1]['p_visibility'] == 'private' and made[-1]['p_tags'] == ['Sync', 'Library music'], made)
    pg.goto(url + 'boards/' + BD); pg.wait_for_timeout(1200)
    check('pinned posts come first', pg.locator('.postlist li').first.inner_text().find('Read this first') >= 0 and 'Pinned' in pg.locator('.postlist li').first.inner_text())
    pg.goto(url + 'post/' + P1); pg.wait_for_timeout(1300)
    pg.locator('.posttools .moremenu > summary').click(); pg.wait_for_timeout(150); pg.locator('.posttools [role=menuitem]', has_text='Pin to the top').click(); pg.wait_for_timeout(400)
    check('moderators pin', rpcs(pg, 'board_pin') == [{'p_post': P1, 'p_on': True}], rpcs(pg, 'board_pin'))
    c.close()

    c, pg = ctx_for(mock(mod=False))
    pg.goto(url + 'post/' + P1 + '/' + R3); pg.wait_for_timeout(1300)
    check('reply to a reply sits under it', pg.locator('#r-' + R1 + ' .replies.sub #r-' + R3).count() == 1)
    check('linked reply is shown', 'focus' in (pg.locator('#r-' + R3).get_attribute('class') or ''))
    check('no pin for members', pg.locator('.thread [role=menuitem]', has_text='Pin to the top').count() == 0)
    check('no reply button on a reply to a reply', pg.locator('#r-' + R3 + ' button', has_text='Reply').count() == 0)
    pg.locator('.thread .bellpick').select_option('top'); pg.wait_for_timeout(400)
    check('post bell: direct replies only', rpcs(pg, 'board_bell')[-1] == {'p_post': P1, 'p_reply': None, 'p_scope': 'top'}, rpcs(pg, 'board_bell'))
    menu(pg, '#r-' + R2, 'Tell me about replies'); pg.wait_for_timeout(400)
    check('bell on a reply', rpcs(pg, 'board_bell')[-1] == {'p_post': P1, 'p_reply': R2, 'p_scope': 'all'}, rpcs(pg, 'board_bell'))
    menu(pg, '#r-' + R1, 'Save to my library'); pg.wait_for_timeout(400)
    check('save a reply to the library', rpcs(pg, 'board_fav')[-1] == {'p_post': P1, 'p_reply': R1, 'p_on': True} , rpcs(pg, 'board_fav'))
    menu(pg, '#r-' + R1, 'writes here'); pg.wait_for_timeout(400)
    check('bell on a person in the thread', rpcs(pg, 'board_bell_person') == [{'p_post': P1, 'p_person': BEN, 'p_on': True}], rpcs(pg, 'board_bell_person'))
    pg.goto(url + 'post/' + P1); pg.wait_for_timeout(1200)
    pg.locator('#r-' + R2 + ' > .replytools button', has_text='Reply').click(); pg.wait_for_timeout(200)
    pg.locator('#r-' + R2 + ' .subreply .editor').click(); pg.keyboard.type('Ask Northside')
    pg.locator('#r-' + R2 + ' .subreply button[type=submit]').click(); pg.wait_for_timeout(500)
    check('reply to a reply sends its parent', rpcs(pg, 'board_reply_create')[-1] == {'p_post': P1, 'p_body': 'Ask Northside', 'p_parent': R2}, rpcs(pg, 'board_reply_create'))
    check('thread with nesting fits the screen', not wide(pg))
    c.close()

    c, pg = ctx_for(mock())
    pg.goto(url + 'boards/library'); pg.wait_for_timeout(1300)
    txt = pg.locator('main').inner_text()
    check('library lists saved replies and belled posts', txt.count('Who has the publishing on Marea?') == 2 and 'Koze Music since 2021.' in txt, txt[:400])
    check('library links straight to the reply', pg.locator('.library a[href="#/post/' + P1 + '/' + R1 + '"]').count() >= 1)
    # dec-design 01: a reply's bell button says Alert off / Alert on
    rb = pg.locator('.library li', has=pg.locator('a[href="#/post/' + P1 + '/' + R1 + '"]')).locator('button[aria-pressed]').first
    check('a reply bell says Alert off', rb.inner_text().strip() == 'Alert off', rb.inner_text())
    rb.click(); pg.wait_for_timeout(500)
    check('and Alert on once turned on', rb.inner_text().strip() == 'Alert on', rb.inner_text())
    pg.locator('.libfilters input').fill('Koze'); pg.wait_for_timeout(600)
    pg.locator('[role=radio]', has_text='Saved').click(); pg.wait_for_timeout(400)
    last = rpcs(pg, 'board_library')[-1]
    check('library search and filter', last['q'] == 'Koze' and last['p_what'] == 'fav', last)
    pg.locator('.library button', has_text='Saved').first.click(); pg.wait_for_timeout(400)
    check('un-save from the library', rpcs(pg, 'board_fav')[-1] == {'p_post': P1, 'p_reply': R1, 'p_on': False}, rpcs(pg, 'board_fav'))
    check('library fits the screen', not wide(pg))
    pg.goto(url + 'notes'); pg.wait_for_timeout(1200)
    check('busy threads fold into one message', 'Ben Ortiz and 2 others replied to “Who has the publishing on Marea?”' in pg.locator('main').inner_text(), pg.locator('main').inner_text()[:300])
    c.close()

    # dec-design 01: plurals read right at 1. The singular follows the number of others, never the reply count.
    note = lambda i, post, count, others: {'id': i, 'kind': 'board_reply', 'created_at': '2026-12-04T12:00:00+00:00', 'seen': True, 'board_id': BD, 'board': 'Sync rights',
                                           'post_id': P1, 'post': post, 'reply_id': R3, 'count': count, 'others': others, 'actor': 'Ben Ortiz', 'actor_handle': 'ben'}
    for lang, one, two in (('en', 'Ben Ortiz and 1 other replied to “A”', 'Ben Ortiz and 2 others replied to “B”'),
                           ('es-419', 'Ben Ortiz y 1 más respondieron a “A”', 'Ben Ortiz y 2 más respondieron a “B”')):
        m = mock(rpc={'my_notifications': [note(11, 'A', 5, 1), note(12, 'B', 1, 2)]}); m['tables']['profiles'] = [dict(me, locale=lang)]
        c, pg = ctx_for(m, lang)
        pg.goto(url + 'notes'); pg.wait_for_timeout(1200)
        txt = pg.locator('main').inner_text()
        check('plurals: ' + lang + ' one other, and two others with one reply', one in txt and two in txt, txt[:400])
        c.close()

    # 10. Japanese and Spanish
    for lang, word in (('ja', 'ボード'), ('es-419', 'Tableros')):
        m = mock(); m['tables']['profiles'] = [dict(me, locale=lang)]
        c, pg = ctx_for(m, lang)
        pg.goto(url + 'boards'); pg.wait_for_timeout(1300)
        check(lang + ' wording', word in pg.locator('main h1').inner_text(), pg.locator('main h1').inner_text())
        c.close()
    b.close()
print('errors:', errs)
