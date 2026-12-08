# 7c PR 3: groups take all three kinds (connected, on the app, not on the app), and contacts who aren't on the app
# get an email invite they can answer without an account. Covers the Groups page, the host's invite list, the public
# event page opened from a guest link, the stop page for a guest, and the contacts table's bulk actions.
# Usage: python3 tools/groups7c_check.py [width]   (needs the local server from check.sh on FS_TEST_PORT, default 8791)
from chrome import CHROME, BASE as ROOT
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
BASE = ROOT + '/app/'
EV = '00000000-0000-4000-8000-0000000000e1'
G1 = '00000000-0000-4000-8000-0000000000c1'
O1, O2 = '00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000f2'
TOK = '00000000-0000-4000-8000-00000000aa01'
STOP = '00000000-0000-4000-8000-00000000bb01'
future = '2027-01-20T08:00:00+00:00'
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[],
      'searchable':True,'card_photo':False,'pass_on':False,'deleting_at':None,'avatar_path':None}
items = [
  {'id':'p1','kind':'connected','has_email':True,'handle':'jo','first_name':'Jo','last_name':'Marsh','name':'Jo Marsh','roles':'Music supervisor','city':'Auckland','interests':[],'contact_tags':[],'groups':[]},
  {'id':'p2','kind':'on_app','has_email':True,'handle':'sam','first_name':'Sam','last_name':'Kim','name':'Sam Kim','roles':'Sync agent','city':'Auckland','interests':[],'contact_tags':None,'groups':[]},
  {'id':O1,'kind':'not_on_app','has_email':True,'handle':None,'first_name':None,'last_name':None,'name':'Olga Ruiz','roles':'Host','company':'Bar Uno','city':None,'interests':None,'contact_tags':None,'groups':[]},
  {'id':O2,'kind':'not_on_app','has_email':False,'handle':None,'first_name':None,'last_name':None,'name':'Pia Lund','roles':'DJ','company':None,'city':None,'interests':None,'contact_tags':None,'groups':[]}]
def app_mock(**rpc):
    m = {'session':{'user':{'id':'u1','email':'tim@example.com'}},
         'tables':{'profiles':[me, {'id':'p1','handle':'jo','first_name':'Jo','last_name':'Marsh'}],
                   'profile_private':[{'id':'u1','channels':{},'card_shows':{},'business_groups':True}],
                   'businesses':[], 'business_members':[],
                   'events':[{'id':EV,'host_id':'u1','business_id':None,'title':'Sync night','translations':None,'starts_at':future,'ends_at':None,'timezone':'Pacific/Auckland','city':'Auckland','cancelled':False,'look':None}],
                   'connections':[{'id':'c1','requester':'u1','addressee':'p1','status':'accepted'}],
                   'contact_tags':[], 'group_optouts':[], 'event_organizers':[], 'rsvps':[]},
         'rpc':{'am_i_admin':False,'my_signup':None,
                'my_groups':[{'id':G1,'name':'Showcase regulars','business_id':None,'count':4}],
                'my_contact_tag_names':[],
                'group_candidates':{'items':items,'more':False,'next_name':None,'next_id':None,'total':4},
                'group_save':G1,'group_add':1,'group_add_filtered':4,'invite_to_event':3,'my_invites':[],
                'can_i_manage_event':True,'event_insights':None,
                'event_invite_stats':{'invited':2,'emailed':2,'delivered':2,'opened':1,'clicked':1,'opened_in_app':1,'bounced':0,'going':2,'maybe':0,'not_going':0},
                'event_invite_people':[
                  {'profile_id':'p1','name':'Jo Marsh','handle':'jo','emailed_at':future,'open_count':2,'clicked_at':None,'app_opened_at':future,'bounced':False,'rsvp':'going'},
                  {'guest':True,'guest_id':'gi1','name':'Olga Ruiz','emailed_at':future,'open_count':1,'clicked_at':future,'bounced':False,'rsvp':'going'}],
                'businesses_grouping_me':[], 'contact_emails':[], 'events_together':[], 'member_work':[]}}
    m['rpc'].update(rpc)
    return m
pub = {'id': EV, 'title': 'Sync night', 'translations': {}, 'starts_at': future, 'ends_at': None, 'timezone': 'Pacific/Auckland',
       'venue': 'Bar Uno', 'city': 'Auckland', 'address': None, 'description': None, 'members_only': True, 'cancelled': False, 'rsvp_open': True,
       'over': False, 'poster_path': None, 'cover_path': None, 'look': {}, 'poster_line': None,
       'host': {'name': 'Tim Bern', 'handle': 'timbern', 'logo_path': None, 'business': False}, 'house': False, 'signed_in': False, 'my_rsvp': None}
view = {'event_id': EV, 'first_name': 'Olga', 'from_name': 'Tim Bern', 'message': 'Come along, Olga', 'rsvp': None, 'can_rsvp': True,
        'address': None, 'description': 'Four songs, then talk.'}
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
        c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){return Promise.resolve()}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    wide = lambda pg: pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')

    # 1. Groups: all three kinds, how each is reached, and a contact added by its own id
    c, pg = ctx_for(app_mock())
    pg.goto(BASE + '#/contacts/groups/me'); pg.wait_for_timeout(1300)
    rows = pg.locator('.grouplist li')
    check('all three kinds listed', rows.count() == 4 and pg.locator('.grouplist li[data-kind="not_on_app"]').count() == 2, rows.count())
    olga = pg.locator('.grouplist li[data-kind="not_on_app"]', has_text='Olga Ruiz')
    check('kind shown on each row', 'Connected' in pg.locator('.grouplist li', has_text='Jo Marsh').inner_text()
          and 'Not on the app' in olga.inner_text(), olga.inner_text())
    check('a contact not on the app opens their own page, not a member page', olga.locator('a[href="#/person/' + O1 + '"]').count() == 1)
    check('says invites reach them by email', 'Invites reach them by email.' in olga.inner_text())
    pia = pg.locator('.grouplist li', has_text='Pia Lund')
    check('a contact with no email says invites can\'t reach them', 'invites can’t reach them' in pia.inner_text() and pia.locator('.invitehow.warn').count() == 1, pia.inner_text())
    check('the contact\'s email address is never shown', '@' not in pg.locator('.grouplist').inner_text())
    pg.locator(f'input[data-id="{O1}"]').check(); pg.locator('input[data-id="p2"]').check(); pg.wait_for_timeout(100)
    pg.locator('.selrow select').select_option(G1)
    pg.locator('.selrow button', has_text='Add').click(); pg.wait_for_timeout(700)
    add = rpcs(pg, 'group_add')
    check('a member and a contact added together', add and add[0]['p_group'] == G1 and sorted(add[0]['p_ids']) == sorted(['p2', O1]), add)
    check('fits the screen', not wide(pg))
    c.close()

    # 2. the host's invite list: a guest row has no member link, says Not on the app, and has no "in the app" step
    c, pg = ctx_for(app_mock())
    pg.goto(BASE + '#/event/' + EV); pg.wait_for_timeout(1600)
    g = pg.locator('.inviteperson.guest')
    check('guest listed', g.count() == 1 and 'Olga Ruiz' in g.inner_text(), pg.locator('.hostinvites').inner_text() if pg.locator('.hostinvites').count() else '')
    check('guest has no member link', g.locator('a').count() == 0)
    check('guest marked Not on the app', 'Not on the app' in g.inner_text())
    check('guest has emailed, opened and clicked steps, no app step', g.locator('.step').count() == 3 and pg.locator('.inviteperson:not(.guest) .step').count() == 4,
          (g.locator('.step').count(), pg.locator('.inviteperson:not(.guest) .step').count()))
    check('guest answer shown', 'Going' in g.inner_text())
    check('event page fits the screen', not wide(pg))
    c.close()

    # 3. the public page from a guest link: greeting, message, answer without an account, address after Going
    m = {'session': None, 'tables': {}, 'rpc': {'public_event': pub, 'guest_invite_view': view, 'invite_clicked': EV,
         'guest_rsvp': dict(view, rsvp='going', address='1 Queen Street', ok=True)}}
    c, pg = ctx_for(m)
    pg.goto(BASE + f'event.html?id={EV}&g={TOK}'); pg.wait_for_timeout(1600)
    txt = pg.locator('main').inner_text()
    check('greets them and says who invited them', 'Hi Olga, Tim Bern invited you.' in txt, txt[:300])
    check('shows the inviter\'s message', 'Come along, Olga' in txt)
    check('members-only event still shows the guest the description', 'Four songs, then talk.' in txt)
    check('marks the link clicked', rpcs(pg, 'invite_clicked') == [{'p_token': TOK}], rpcs(pg, 'invite_clicked'))
    check('asks for an answer, no account needed', 'Are you coming?' in txt and 'You don’t need an account to answer.' in txt)
    check('three answers, no Sign in to RSVP', pg.locator('.guestrsvp button').count() == 3 and pg.locator('button', has_text='Sign in to RSVP').count() == 0)
    check('no street address before answering', '1 Queen Street' not in txt and 'The address shows once you RSVP.' in txt)
    check('join link carries the invite', pg.locator(f'a[href="../join.html?e={EV}&g={TOK}"]').count() == 1)
    pg.locator('.guestrsvp button[data-rsvp="going"]').click(); pg.wait_for_timeout(700)
    check('answer saved through the invite', rpcs(pg, 'guest_rsvp') == [{'p_token': TOK, 'p_status': 'going'}], rpcs(pg, 'guest_rsvp'))
    txt = pg.locator('main').inner_text()
    check('address shows once going', '1 Queen Street' in txt, txt[:400])
    check('says the host can see it', 'You’re going. Tim Bern can see your answer' in txt)
    check('their answer is pressed', pg.locator('.guestrsvp button[data-rsvp="going"][aria-pressed="true"]').count() == 1)
    check('guest page fits the screen', not wide(pg))
    pg.screenshot(path=f'/tmp/k/guest_event_{size}.png', full_page=True)
    c.close()

    # 3b. a closed event, and a link that doesn't belong to this event
    c, pg = ctx_for(dict(m, rpc=dict(m['rpc'], guest_invite_view=dict(view, can_rsvp=False))))
    pg.goto(BASE + f'event.html?id={EV}&g={TOK}'); pg.wait_for_timeout(1500)
    check('closed answers say so', 'Answers are closed for this event.' in pg.locator('main').inner_text() and pg.locator('.guestrsvp').count() == 0)
    c.close()
    c, pg = ctx_for(dict(m, rpc=dict(m['rpc'], guest_invite_view=dict(view, event_id='00000000-0000-4000-8000-0000000000e9'))))
    pg.goto(BASE + f'event.html?id={EV}&g={TOK}'); pg.wait_for_timeout(1500)
    check('a mismatched guest link falls back to the public page', pg.locator('.guestrsvp').count() == 0
          and pg.locator('button', has_text='Sign in to RSVP').count() == 1 and 'Hi Olga' not in pg.locator('main').inner_text())
    c.close()

    # 3c. a signed-in member opening a guest link stays on the page (it's for someone without an account)
    c, pg = ctx_for(dict(m, session={'user': {'id': 'u1', 'email': 'tim@example.com'}}))
    pg.goto(BASE + f'event.html?id={EV}&g={TOK}'); pg.wait_for_timeout(1500)
    check('guest link not redirected into the app', 'event.html' in pg.url and pg.locator('.guestrsvp').count() == 1, pg.url)
    c.close()

    # 4. the stop page for a guest: says what stopped, no settings, no "get again"
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'email_stop': {'ok': True, 'guest': True, 'all': False, 'sender': 'Tim Bern', 'kind': 'invites'}}})
    pg.goto(BASE + f'email.html?stop={STOP}'); pg.wait_for_timeout(1300)
    txt = pg.locator('main').inner_text()
    check('guest stop names the sender', 'You won’t get any more invites from Tim Bern.' in txt, txt[:300])
    check('no "get again" or settings link for a guest', pg.locator('button', has_text='again').count() == 0 and pg.locator('a[href^="email.html?t="]').count() == 0)
    c.close()
    c, pg = ctx_for({'session': None, 'tables': {}, 'rpc': {'email_stop': {'ok': True, 'guest': True, 'all': True, 'sender': None, 'kind': 'invites'}}})
    pg.goto(BASE + f'email.html?stop={STOP}'); pg.wait_for_timeout(1300)
    check('stop everything says so', 'You won’t get any more emails from Familiar Strangers.' in pg.locator('main').inner_text())
    c.close()

    # 5. Japanese guest page
    c, pg = ctx_for(m, 'ja')
    pg.goto(BASE + f'event.html?id={EV}&g={TOK}'); pg.wait_for_timeout(1600)
    check('Japanese greeting', 'Olgaさん、Tim Bernさんからの招待です。' in pg.locator('main').inner_text(), pg.locator('main').inner_text()[:200])
    c.close()
    b.close()
print('errors:', errs)
