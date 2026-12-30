# The paths that must never fail: RSVPs (double taps, stale page, a dropped save), signed-out links returning after sign-in,
# removed events, the end-time check, and the card page on a bad connection.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, datetime
stub = open('tools/stub-supabase.js').read()
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
iso = lambda d: d.strftime('%Y-%m-%dT%H:%M:%SZ')
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','city':'Auckland','about':{},'locale':'en','interests':[]}
e1 = {'id':'e1','host_id':'u2','title':'Drinks','starts_at':iso(now + datetime.timedelta(days=2)),'timezone':'Pacific/Auckland','venue':'Bar','city':'Auckland','translations':{},'links':[],'partners':[]}
def mock(**over):
    m = {'session':{'user':{'id':'u1'}},'tables':{'profiles':[me],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],'businesses':[],'business_members':[],'business_follows':[],
      'events':[e1],'rsvps':[],'event_organizers':[],'my_log_events':[],'connections':[],'contact_notes':[],'offline_contacts':[],'met_at':[],'introductions':[]},
      'rpc':{'am_i_admin':False,'contact_emails':[],'can_i_manage_event':False}}
    m.update(over); return m
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail)
    if not ok: fails.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, w=390):
        c = b.new_context(viewport={'width':w,'height':900})
        c.add_init_script('window.__MOCK=' + json.dumps(m))
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        for u in ('https://fonts.googleapis.com/**','https://basemaps.cartocdn.com/**','https://photon.komoot.io/**'): c.route(u, lambda r: r.abort())
        pg = c.new_page(); errs = []; pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg, errs
    rs = lambda pg: pg.evaluate("(window.__MOCK.tables.rsvps||[]).filter(r=>r.event_id==='e1'&&r.profile_id==='u1').map(r=>r.status)")

    # RSVP: first tap saves; double tap saves once; a stale page (row already there) still saves
    c, pg, errs = ctx_for(mock())
    pg.goto(BASE + '/app/#/event/e1'); pg.wait_for_timeout(900)
    btn = pg.locator('.rsvp-seg button').first
    btn.click(); btn.click(force=True) if btn.is_enabled() else None; pg.wait_for_timeout(900)
    check('RSVP saves, double tap gives one row', rs(pg) == ['going'], str(rs(pg)))
    pg.evaluate("window.__MOCK.tables.rsvps[0].status='maybe'")   # someone changed it in another tab; this page still thinks 'going'
    pg.goto(BASE + '/app/#/events'); pg.wait_for_timeout(300); pg.goto(BASE + '/app/#/event/e1'); pg.wait_for_timeout(900)
    pg.evaluate("window.__MOCK.tables.rsvps.length = 0; window.__MOCK.tables.rsvps.push({event_id:'e1',profile_id:'u1',status:'going',visibility:'public'})")
    pg.locator('.rsvp-seg button').nth(2).click(); pg.wait_for_timeout(900)
    check('RSVP change saves when the page was out of date', rs(pg) == ['not_going'], str(rs(pg)))
    # a dropped save is retried
    pg.evaluate("window.__MOCK.tables.rsvps.length = 0; window.__failNext = 1")
    pg.goto(BASE + '/app/#/events'); pg.wait_for_timeout(300); pg.goto(BASE + '/app/#/event/e1'); pg.wait_for_timeout(900)
    pg.locator('.rsvp-seg button').nth(1).click(); pg.wait_for_timeout(2500)
    check('RSVP retried after a dropped save', rs(pg) == ['maybe'], str(rs(pg)))
    # removed event
    pg.goto(BASE + '/app/#/event/00000000-0000-4000-8000-000000000999'); pg.wait_for_timeout(900)
    check('removed event says so', "isn't here anymore" in pg.locator('main').inner_text())
    # end time: nothing said while picking, moving the start carries the end, save is stopped with the message by the end field
    pg.evaluate("window.__MOCK.tables.businesses.push({id:'00000000-0000-4000-8000-0000000000b1',name:'FS',handle:'fs',parent_id:null,links:[]}); window.__MOCK.tables.business_members.push({business_id:'00000000-0000-4000-8000-0000000000b1',profile_id:'u1',role:'admin'})")
    pg.goto(BASE + '/app/#/b/fs/new-event'); pg.wait_for_timeout(1200)
    st, en = pg.locator('input[type=datetime-local]').nth(0), pg.locator('input[type=datetime-local]').nth(1)
    if st.count():
        s0, e0 = st.input_value(), en.input_value()
        en.fill(s0[:11] + '05:00'); pg.wait_for_timeout(200)
        check('no warning while picking the end', pg.locator('.error:visible', has_text='before the start').count() == 0)
        en.fill(e0); st.fill(s0[:11] + '21:00'); st.dispatch_event('change'); pg.wait_for_timeout(200)
        check('moving the start moves the end', en.input_value()[11:] == '00:00' or en.input_value() > st.input_value(), en.input_value())
        en.fill(st.input_value()[:11] + '10:00'); pg.locator('input[maxlength="200"]').first.fill('Test')
        pg.locator('form button.btn:not(.ghost)').last.click(); pg.wait_for_timeout(400)
        check('end before start stops the save, message by the end field', pg.locator('.error', has_text='before the start').count() == 1)
    else: check('event form found', False)
    check('no page errors (signed in)', not errs, str(errs)); c.close()

    # signed out: an event link comes back after sign-in
    c, pg, errs = ctx_for(mock(session=None))
    pg.goto(BASE + '/app/#/event/e1'); pg.wait_for_timeout(900)
    ret = pg.evaluate("localStorage.getItem('fs_return')")
    check('signed-out event link is remembered', ret is not None and '#/event/e1' in ret, str(ret))
    c.close()
    # a real (uuid) event link opened signed out goes to the public event page, and Sign in to RSVP brings you back to it
    U = '00000000-0000-4000-8000-0000000000e1'
    m = mock(session=None); m['rpc']['public_event'] = {'id': U, 'title': 'Drinks', 'starts_at': '2030-01-01T07:00:00Z', 'timezone': 'Pacific/Auckland', 'venue': 'The bar', 'city': 'Auckland',
        'members_only': True, 'cancelled': False, 'over': False, 'look': {}, 'host': {'name': 'FS', 'handle': 'fs', 'business': True}, 'house': True, 'signed_in': False}
    c, pg, errs = ctx_for(m)
    pg.goto(BASE + '/app/#/event/' + U); pg.wait_for_timeout(1500)
    check('signed-out event link opens the public page', pg.url.endswith('/app/event.html?id=' + U) and 'Drinks' in pg.locator('main').inner_text(), pg.url)
    pg.locator('.evbtns .btn').first.click(); pg.wait_for_timeout(1200)
    ret = pg.evaluate("localStorage.getItem('fs_return')")
    check('sign in to RSVP is remembered', ret is not None and ('#/event/' + U) in ret and pg.locator('input[type=email]').count() == 1, str(ret))
    check('no page errors (public event)', not errs, str(errs)); c.close()
    c, pg, errs = ctx_for(mock())
    pg.add_init_script("localStorage.setItem('fs_return', JSON.stringify({to:'#/event/e1', at: Date.now()}))")
    pg.goto(BASE + '/app/'); pg.wait_for_timeout(1200)
    check('after sign-in you land on the event', pg.url.endswith('#/event/e1') and 'Drinks' in pg.locator('main').inner_text(), pg.url)
    c.close()

    # scanned a card while signed out, then signed in: the card opens (nobody is asked by it), and is kept for later if it can't yet
    for fail_n, want_kept in ((1, False), (9, True)):
        c, pg, errs = ctx_for(mock(rpc={'am_i_admin': False, 'contact_emails': [], 'public_card': {'handle': 'sam', 'first_name': 'Sam', 'channels': {}}, 'card_state': {'state': 'none', 'in_person': False, 'asked_you': False}}))
        pg.add_init_script("localStorage.setItem('fs_pending_card', JSON.stringify({h:'sam',k:'00000000-0000-4000-8000-000000000002',f:null})); let n = %d; window.__rpcFailIf = f => f === 'open_card' && n-- > 0;" % fail_n)
        pg.goto(BASE + '/app/'); pg.wait_for_timeout(5000)
        kept = pg.evaluate("localStorage.getItem('fs_pending_card')") is not None
        tried = sum(1 for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'open_card')
        asked = [r for r in pg.evaluate('window.__rpcs || []') if r['fn'] in ('ask_by_card', 'connect_by_card')]
        opened = 'Connect with Sam' in pg.locator('main').inner_text()
        check(f'pending scan with {fail_n} failure(s): ' + ('kept for next time' if want_kept else 'the card opens, nobody asked'), kept == want_kept and tried >= 2 and opened == (not want_kept) and not asked, f'kept={kept} tries={tried} opened={opened} asked={asked}')
        c.close()

    # card page: a connection blip is retried, never shown as a dead link
    c, pg, errs = ctx_for(mock(session=None, rpc={'public_card':{'handle':'timbern','first_name':'Tim','last_name':'Bern','channels':{}}}))
    pg.add_init_script("window.__rpcFail = 2")
    pg.goto(BASE + '/app/card.html?h=timbern&k=00000000-0000-4000-8000-000000000001'); pg.wait_for_timeout(4000)
    check('card loads after two failed tries', 'Tim Bern' in pg.locator('main').inner_text(), pg.locator('main').inner_text()[:80])
    c.close()
    # signed in with no profile yet (between the welcome email and saving a profile): the card still opens
    c, pg, errs = ctx_for(mock(session={'user':{'id':'u9'}}, tables={'profiles':[],'profile_private':[]}, rpc={'public_card':{'handle':'timbern','first_name':'Tim','last_name':'Bern','channels':{}}}))
    pg.goto(BASE + '/app/card.html?h=timbern&k=00000000-0000-4000-8000-000000000001&t=abc12345xy'); pg.wait_for_timeout(1500)
    opened = [r for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'open_card']
    check('no profile: card link opens', 'Tim Bern' in pg.locator('main').inner_text() and len(opened) == 1 and not errs, pg.locator('main').inner_text()[:80] + str(errs))
    c.close()
    c, pg, errs = ctx_for(mock(session=None))
    pg.add_init_script("window.__rpcFail = 9")
    pg.goto(BASE + '/app/card.html?h=timbern&k=00000000-0000-4000-8000-000000000001'); pg.wait_for_timeout(6000)
    t = pg.locator('main').inner_text()
    check('no connection: says the link is fine, not dead', 'link is fine' in t and "doesn't work" not in t, t[:80])
    c.close()
print('FAIL' if fails else 'PASS', fails)
