# Groups (roadmap step 2): filter, select all, add to a group, invite a group to an event,
# invites under Events, the host's per-person invite list, private tags on a contact, and the group settings.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
BIZ = '00000000-0000-4000-8000-0000000000b1'
EV = '00000000-0000-4000-8000-0000000000e1'
PAST = '00000000-0000-4000-8000-0000000000e0'
G1, G2 = '00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c2'
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[],
      'searchable':True,'card_photo':False,'pass_on':False,'deleting_at':None,'avatar_path':None}
people = [
  {'id':'p1','handle':'jo','first_name':'Jo','last_name':'Marsh','roles':'Music supervisor','city':'Auckland','interests':['sync','indie'],'contact_tags':['film'],'groups':[{'id':G1,'name':'Showcase regulars'}]},
  {'id':'p2','handle':'sam','first_name':'Sam','last_name':'Kim','roles':'Sync agent','city':'Auckland','interests':['sync'],'contact_tags':[],'groups':[]},
  {'id':'p3','handle':'leo','first_name':'Leo','last_name':'Park','roles':'Music director','city':'Buenos Aires','interests':['radio'],'contact_tags':[],'groups':[]}]
future = '2027-01-20T08:00:00+00:00'
def mock(**kw):
    m = {'session':{'user':{'id':'u1','email':'tim@example.com'}},
         'tables':{'profiles':[me] + [dict((k, p[k]) for k in ('id','handle','first_name','last_name','roles','city')) for p in people],
                   'profile_private':[{'id':'u1','channels':{},'card_shows':{},'business_groups':True}],
                   'businesses':[{'id':BIZ,'name':'Northside Records','handle':'northside','logo_path':None,'parent_id':None}],
                   'business_members':[{'business_id':BIZ,'profile_id':'u1','role':'admin'}],
                   'events':[{'id':EV,'host_id':'u1','business_id':None,'title':'Sync night','translations':None,'starts_at':future,'ends_at':None,'timezone':'Pacific/Auckland','city':'Auckland','cancelled':False,'look':None},
                             {'id':PAST,'host_id':'u1','business_id':None,'title':'Showcase #11','translations':None,'starts_at':'2026-11-01T08:00:00+00:00','timezone':'Pacific/Auckland','city':'Auckland','cancelled':False}],
                   'connections':[{'id':'c1','requester':'u1','addressee':'p1','status':'accepted'}],
                   'contact_tags':[{'owner':'u1','contact':'p1','tag':'film'}],
                   'group_optouts':[], 'event_organizers':[], 'rsvps':[]},
         'rpc':{'am_i_admin':False,'my_signup':None,
                'my_groups':[{'id':G1,'name':'Showcase regulars','business_id':None,'count':1},{'id':G2,'name':'Sync night invites','business_id':None,'count':0}],
                'my_contact_tag_names':['film'],
                'group_candidates':{'items':people,'more':False,'next_name':None,'next_id':None,'total':3},
                'group_save':G2,'group_add':1,'group_add_filtered':3,'invite_to_event':3,
                'my_invites':[{'event_id':EV,'seen':False,'message':"I'd like to invite you to:",'from_name':'Ana Ruiz','business_name':'Northside Records','title':'Sync night','starts_at':future,'timezone':'Pacific/Auckland'}],
                'can_i_manage_event':True,'event_insights':None,
                'event_invite_stats':{'invited':2,'emailed':1,'delivered':1,'opened':1,'clicked':0,'opened_in_app':1,'bounced':0,'going':1,'maybe':0,'not_going':0},
                'event_invite_people':[{'profile_id':'p1','name':'Jo Marsh','handle':'jo','emailed_at':future,'open_count':2,'clicked_at':None,'app_opened_at':future,'bounced':False,'rsvp':'going'},
                                       {'profile_id':'p2','name':'Sam Kim','handle':'sam','emailed_at':None,'open_count':0,'clicked_at':None,'app_opened_at':None,'bounced':False,'rsvp':None}],
                'businesses_grouping_me':[{'id':BIZ,'name':'Northside Records','handle':'northside','follows':False}],
                'contact_emails':[],'events_together':[],'member_work':[],'contact_tag_set':1}}
    for k, v in kw.get('rpc', {}).items(): m['rpc'][k] = v
    return m
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + f'{size}: ' + name + ('' if ok else '  ' + str(detail)[:400]))
    if not ok: errs.append(f'{size}: ' + name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, lang='en'):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';')
        c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept('Renamed'))
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    wide = lambda pg: pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')

    # 1. the Groups page: who's offered, filters, select all, add to a new group
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/contacts/groups/me'); pg.wait_for_timeout(1200)
    txt = pg.locator('main').inner_text()
    check('page shows the people you could add', all(n in txt for n in ('Jo Marsh', 'Sam Kim', 'Leo Park')), txt[:300])
    check('says who it searches, and nobody else', 'Nobody else' in txt)
    check('Groups is a view of Contacts, lit in the bar', pg.locator('main .seg.views .segbtn.on[data-view="groups"]').count() == 1 and pg.locator('.side-nav .nav-item.on[href="#/contacts"]').count() == 1)
    check('your private tags and their own tags offered as filters', pg.locator('button.chip.mine', has_text='film').count() == 1 and pg.locator('button.chip.theirs', has_text='sync').count() == 1)
    first = rpcs(pg, 'group_candidates')[0]
    check('personal groups ask with no business', first.get('p_business') is None, first)
    pg.locator('button.chip.theirs', has_text='sync').click(); pg.wait_for_timeout(500)
    check('a profile tag filters', rpcs(pg, 'group_candidates')[-1].get('p_tags') == ['sync'], rpcs(pg, 'group_candidates')[-1])
    pg.locator('button.chip.mine', has_text='film').click(); pg.wait_for_timeout(500)
    check('a private tag filters', rpcs(pg, 'group_candidates')[-1].get('p_contact_tags') == ['film'])
    pg.locator('.groupfilters input[type=text]').nth(1).fill('Auckland'); pg.wait_for_timeout(700)
    pg.locator('.groupfilters select').select_option(PAST); pg.wait_for_timeout(500)
    last = rpcs(pg, 'group_candidates')[-1]
    check('city and came-to filters sent', last.get('p_city') == 'Auckland' and last.get('p_event') == PAST, last)
    pg.locator('.selall').check(); pg.wait_for_timeout(200)
    check('select all says how many', '3 of 3 selected' in pg.locator('.selrow').inner_text(), pg.locator('.selrow').inner_text())
    pg.locator('.selrow select').select_option('__new'); pg.locator('.selrow input[type=text]').fill('Auckland sync'); pg.wait_for_timeout(100)
    pg.locator('.selrow button', has_text='Add').click(); pg.wait_for_timeout(800)
    save = rpcs(pg, 'group_save'); filt = rpcs(pg, 'group_add_filtered')
    check('new group made, then everyone matching added without sending a list', save and save[0]['p_name'] == 'Auckland sync' and filt and filt[0]['p_group'] == G2
          and filt[0].get('p_city') == 'Auckland' and filt[0].get('p_tags') == ['sync'] and 'p_business' not in filt[0], (save, filt))
    check('fits the screen', not wide(pg))
    c.close()

    # 2. pick one person, add to an existing group
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/contacts/groups/me'); pg.wait_for_timeout(1200)
    pg.locator('input[data-id="p2"]').check(); pg.wait_for_timeout(100)
    pg.locator('.selrow select').select_option(G1)
    pg.locator('.selrow button', has_text='Add').click(); pg.wait_for_timeout(700)
    add = rpcs(pg, 'group_add')
    check('one person added to the chosen group', add and add[0] == {'p_group': G1, 'p_ids': ['p2']}, add)
    c.close()

    # 3. open a group, select all, invite it to an event with your own message
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/contacts/groups/me'); pg.wait_for_timeout(1200)
    pg.locator('.groupside .grp', has_text='Showcase regulars').click(); pg.wait_for_timeout(600)
    check('opening a group lists its members', rpcs(pg, 'group_candidates')[-1].get('p_group') == G1)
    pg.locator('.selall').check(); pg.wait_for_timeout(100)
    pg.locator('.selrow button', has_text='Invite to an event').click(); pg.wait_for_timeout(800)
    box = pg.locator('.invitebox')
    check('invite box starts with Tim\'s wording', box.locator('textarea').input_value() == "I'd like to invite you to:")
    check('invite box offers your upcoming events only', box.locator('option', has_text='Sync night').count() == 1 and box.locator('option', has_text='Showcase #11').count() == 0)
    box.locator('select').select_option(EV)
    box.locator('textarea').fill("I'd like to invite you to: our sync night")
    box.locator('button', has_text='Send invites').click(); pg.wait_for_timeout(700)
    inv = rpcs(pg, 'invite_to_event')
    check('the whole group is invited, with the message', inv and inv[0]['p_event'] == EV and inv[0]['p_group'] == G1 and inv[0]['p_ids'] is None
          and inv[0]['p_message'] == "I'd like to invite you to: our sync night", inv)
    check('rename and delete for a group', pg.locator('.groupside button', has_text='Rename').count() == 1 and pg.locator('.groupside button', has_text='Delete group').count() == 1)
    c.close()

    # 4. a business's groups
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/contacts/groups/' + BIZ); pg.wait_for_timeout(1200)
    check('business groups asked for that business', rpcs(pg, 'my_groups')[-1] == {'p_business': BIZ} and rpcs(pg, 'group_candidates')[-1].get('p_business') == BIZ)
    check('says it searches the business\'s followers and guests', "Northside Records's followers" in pg.locator('main').inner_text())
    c.close()

    # 5. invites under Events: who invited you and their message, never a group
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/events'); pg.wait_for_timeout(1500)
    inv = pg.locator('.invites')
    check('invite shows who and the message', inv.count() == 1 and 'Ana Ruiz invited you' in inv.inner_text() and "I'd like to invite you to:" in inv.inner_text())
    check('no group named on the invite', 'group' not in inv.inner_text().lower())
    c.close()

    # 6. the host's view of an event: per-person invites and "invite a group"
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/event/' + EV); pg.wait_for_timeout(1500)
    hi = pg.locator('.hostinvites')
    check('host sees invites per person', hi.count() == 1 and 'Jo Marsh' in hi.inner_text() and 'Sam Kim' in hi.inner_text(), hi.inner_text() if hi.count() else '')
    hi.screenshot(path=f'/tmp/k/inviteнumbers.png'.replace('н','n'))
    check('opens are labelled as rough', 'may include automatic opens' in hi.inner_text() and 'run high' in hi.inner_text())
    hi.locator('select').select_option(G1); pg.wait_for_timeout(300)
    hi.locator('button', has_text='Send invites').click(); pg.wait_for_timeout(700)
    check('invite a group from the event page', (rpcs(pg, 'invite_to_event') or [{}])[0].get('p_group') == G1)
    check('event page fits the screen', not wide(pg))
    c.close()

    # 7. a guest opening an event marks their invite opened in the app
    c, pg = ctx_for(mock(rpc={'can_i_manage_event': False}))
    pg.goto(BASE + '/app/#/event/' + EV); pg.wait_for_timeout(1500)
    check('guest open is recorded', rpcs(pg, 'invite_opened_in_app') == [{'p_event': EV}])
    check('guest sees no host invite list', pg.locator('.hostinvites').count() == 0)
    c.close()

    # 8. private tags on a contact
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/m/jo'); pg.wait_for_timeout(1500)
    ct = pg.locator('.ctags')
    check('contact shows your private tags', ct.count() == 1 and 'film' in ct.inner_text())
    ct.locator('input').fill('sync night'); ct.locator('button', has_text='Add').click(); pg.wait_for_timeout(500)
    check('adding a tag saves it', rpcs(pg, 'contact_tag_set') == [{'p_contacts': ['p1'], 'p_tag': 'sync night', 'p_on': True}], rpcs(pg, 'contact_tag_set'))
    pg.goto(BASE + '/app/#/m/sam'); pg.wait_for_timeout(1500)
    check('no private tags for someone who isn\'t a contact', pg.locator('.ctags').count() == 0)
    c.close()

    # 9. settings: the group switch, and taking yourself out of a business's groups
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1500)
    gs = pg.locator('.groupsettings')
    check('settings has the group switch, on', gs.count() == 1 and gs.locator('input[type=checkbox]').is_checked())
    gs.locator('input[type=checkbox]').uncheck(); pg.wait_for_timeout(500)
    upd = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profile_private' and w['op'] == 'update']
    check('switching it off saves', upd and upd[-1] == {'business_groups': False}, upd)
    check('lists the business that has you in a group', 'Northside Records' in gs.inner_text())
    gs.locator('button', has_text='Take me out').click(); pg.wait_for_timeout(600)
    check('take me out', rpcs(pg, 'leave_business_groups') == [{'p_business': BIZ}])
    c.close()

    # 10. Japanese
    c, pg = ctx_for(dict(mock(), tables=dict(mock()['tables'], profiles=[dict(me, locale='ja')] + mock()['tables']['profiles'][1:])), 'ja')
    pg.goto(BASE + '/app/#/contacts/groups/me'); pg.wait_for_timeout(1300)
    check('Japanese wording', 'コンタクト' in pg.locator('main h1').inner_text() and 'グループ' in pg.locator('main .seg.views .segbtn.on').inner_text(), pg.locator('main h1').inner_text())
    c.close()
    b.close()
print('errors:', errs)
