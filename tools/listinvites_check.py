# Lists (roadmap step 2): invites under Events, the host's per-person invite list, private tags on a contact, and the
# list settings. The old Lists page's checks moved to listpage_check.py when each list got its own page (ticket 07).
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
# Until 04 six functions take their list as p_group / p_groups, so the app tries p_list / p_lists first and sends the
# same call again with the old name (lib.js rpcList): the pair counts as the one call it made
def sent_once(calls):   # 04: remove
    old = {'p_group': 'p_list', 'p_groups': 'p_lists'}   # 04: remove
    return [c for i, c in enumerate(calls) if not (i and c and any(k in c for k in old) and calls[i - 1] == {old.get(k, k): v for k, v in c.items()})]   # 04: remove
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
  {'id':'p1','handle':'jo','first_name':'Jo','last_name':'Marsh','roles':'Music supervisor','city':'Auckland','interests':['sync','indie'],'contact_tags':['film'],'lists':[{'id':G1,'name':'Showcase regulars'}]},
  {'id':'p2','handle':'sam','first_name':'Sam','last_name':'Kim','roles':'Sync agent','city':'Auckland','interests':['sync'],'contact_tags':[],'lists':[]},
  {'id':'p3','handle':'leo','first_name':'Leo','last_name':'Park','roles':'Music director','city':'Buenos Aires','interests':['radio'],'contact_tags':[],'lists':[]}]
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
                   'list_optouts':[], 'event_organizers':[], 'rsvps':[]},
         'rpc':{'am_i_admin':False,'my_signup':None,
                'my_lists':[{'id':G1,'name':'Showcase regulars','business_id':None,'count':1},{'id':G2,'name':'Sync night invites','business_id':None,'count':0}],
                'my_contact_tag_names':['film'],
                'list_save':G2,'list_add':1,'invite_to_event':3,
                'my_invites':[{'event_id':EV,'seen':False,'message':"I'd like to invite you to:",'from_name':'Ana Ruiz','business_name':'Northside Records','title':'Sync night','starts_at':future,'timezone':'Pacific/Auckland'}],
                'can_i_manage_event':True,'event_insights':None,
                'event_invite_stats':{'invited':2,'emailed':1,'delivered':1,'opened':1,'clicked':0,'opened_in_app':1,'bounced':0,'going':1,'maybe':0,'not_going':0},
                'event_invite_people':[{'profile_id':'p1','name':'Jo Marsh','handle':'jo','emailed_at':future,'open_count':2,'clicked_at':None,'app_opened_at':future,'bounced':False,'rsvp':'going'},
                                       {'profile_id':'p2','name':'Sam Kim','handle':'sam','emailed_at':None,'open_count':0,'clicked_at':None,'app_opened_at':None,'bounced':False,'rsvp':None}],
                'businesses_listing_me':[{'id':BIZ,'name':'Northside Records','handle':'northside','follows':False}],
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
    rpcs = lambda pg, fn: sent_once([r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn])
    wide = lambda pg: pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')

    # 5. invites under Events: who invited you and their message, never a list
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/events'); pg.wait_for_timeout(1500)
    inv = pg.locator('.invites')
    check('invite shows who and the message', inv.count() == 1 and 'Ana Ruiz invited you' in inv.inner_text() and "I'd like to invite you to:" in inv.inner_text())
    check('no list (or list) named on the invite', not any(w in inv.inner_text().lower() for w in ('list', 'list')), inv.inner_text())
    c.close()

    # 6. the host's view of an event: per-person invites and "invite a list"
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/event/' + EV); pg.wait_for_timeout(1500)
    hi = pg.locator('.hostinvites')
    check('host sees invites per person', hi.count() == 1 and 'Jo Marsh' in hi.inner_text() and 'Sam Kim' in hi.inner_text(), hi.inner_text() if hi.count() else '')
    hi.screenshot(path=f'/tmp/k/inviteнumbers.png'.replace('н','n'))
    check('opens are labelled as rough', 'may include automatic opens' in hi.inner_text() and 'run high' in hi.inner_text())
    hi.locator('select').select_option(G1); pg.wait_for_timeout(300)
    hi.locator('button', has_text='Send invites').click(); pg.wait_for_timeout(700)
    check('invite a list from the event page', (rpcs(pg, 'invite_people_to_event') or [{}])[0].get('p_list') == G1)
    check('event page fits the screen', not wide(pg))
    c.close()
    # ticket 17: the event's invite box says who was skipped and why, never who
    m = mock(); m['rpc']['invite_people_to_event'] = {'invited': 1, 'guests': 1, 'total': 2, 'already': 1,
                                                      'skipped': {'not_linked': 3, 'stopped': 0, 'unavailable': 0, 'daily_limit': 0}}
    c, pg = ctx_for(m)
    pg.goto(BASE + '/app/#/event/' + EV); pg.wait_for_timeout(1500)
    hi = pg.locator('.hostinvites')
    hi.locator('select').select_option(G1); pg.wait_for_timeout(300)
    hi.locator('button', has_text='Send invites').click(); pg.wait_for_timeout(900)
    fl = (pg.locator('p.flash').all_inner_texts() or [''])[-1].strip()
    check('event page invite box: invited, already, and the saved-only line', fl == 'Invited 2. 1 was already invited. 3 skipped: you have no link with them yet. Connect with them first.', fl)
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

    # 9. settings: the list switch, and Remove me (batch 3 absorbed batch 2's Take me out: one control, in the list of
    # businesses that have you as a contact; settings_check covers the list itself)
    m9 = mock(); m9['bizLinks'] = [{'business_id': BIZ, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None,
        'links': [{'type': 'added', 'by_name': 'Ana Ruiz', 'at': '2026-11-02T00:00:00Z', 'how': 'list'}],
        'can_remove': True, 'left': False, 'stopped': False, 'holiday_until': None}]
    c, pg = ctx_for(m9)
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1500)
    gs = pg.locator('.listsettings')
    check('settings has the list switch, on', gs.count() == 1 and gs.locator('input[type=checkbox]').is_checked())
    gs.locator('input[type=checkbox]').uncheck(); pg.wait_for_timeout(500)
    upd = [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'business_lists_set']
    check('switching it off saves', upd == [{'p_on': False}], upd)
    check('lists the business that has you', 'Northside Records' in gs.inner_text())
    # Remove me: an app dialog that says what it does; Cancel and Escape do nothing and give focus back; a second press
    # while saving does nothing; afterwards focus is on that business's Let them add me again
    popups = []; pg.on('dialog', lambda d: popups.append(d.message))
    tmo = gs.locator('button.removeme')
    tmo.focus(); tmo.click(); pg.wait_for_timeout(300)
    d = pg.locator('dialog.removemedlg[open]')
    txt = ' '.join(d.text_content().split()) if d.count() else ''
    check('remove me: an app dialog with true words', 'Remove yourself from Northside Records?' in txt
          and 'out of their contacts and off their lists, and deletes their notes about you' in txt, txt)
    d.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel: nothing sent, focus back', not rpcs(pg, 'leave_business_lists') and pg.evaluate("document.activeElement && document.activeElement.classList.contains('removeme')"))
    tmo.click(); pg.wait_for_timeout(300); pg.keyboard.press('Escape'); pg.wait_for_timeout(300)
    check('Escape: nothing sent, focus back', not rpcs(pg, 'leave_business_lists') and pg.locator('dialog.removemedlg').count() == 0
          and pg.evaluate("document.activeElement && document.activeElement.classList.contains('removeme')"))
    pg.evaluate("window.__rpcSlow = { leave_business_lists: 800 }")
    tmo.click(); pg.wait_for_timeout(300)
    d = pg.locator('dialog.removemedlg[open]')
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(100); d.locator('button[type=submit]').click(); pg.wait_for_timeout(100)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(100)
    check('while saving: a second press does nothing, Escape doesn\'t close', pg.locator('dialog.removemedlg[open]').count() == 1)
    pg.wait_for_timeout(1800)
    check('remove me', rpcs(pg, 'leave_business_lists') == [{'p_business': BIZ}], rpcs(pg, 'leave_business_lists'))
    check('afterwards: focus on its Let back in', pg.evaluate("document.activeElement && document.activeElement.classList.contains('letback')"),
          pg.evaluate("document.activeElement && document.activeElement.outerHTML"))
    check('never a browser pop-up', not popups, popups)
    c.close()

    b.close()
print('errors:', errs)
