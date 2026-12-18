# News wire W5a: for senders. Uses ui_check's mock (Tim admins DISCO).
#  - the business inbox (a table since 7c PR 4): the kind filter asks the database for that kind; a Say more row's panel
#    shows the person, their profile line, the promo (linked to its stats), the track and "Also into it"; a claim's panel
#    shows the address and whether it's confirmed, and "Yes, they're ours" calls wire_claim_answer; a claim nobody has
#    answered has no Done and no tick box
#  - sender stats: 30 / 90 days / All time, totals, "Sent to N followers", a row per promo; the CSV exports download a file
#    with a header row and no member emails; one promo: routes, tracks, links, who was into it, notes, Not for me as a count
#  - the claim page: promos waiting, pick a business, the terms tick box is required, the claim calls wire_claim_start;
#    with the approval email's link, "Use the link from our email" is picked and "This isn't us" is offered
#  - a claim waiting for the confirm email says "Check the inbox"
#  - Admin → Claims lists claims with their checks; Approve calls admin_wire_claim_decide
#  - claim.html (signed out): nothing happens until Confirm; then it says what happened; a bad link says so
#  - an unclaimed promo links to its claim page
#  - claim.html?s=&k= (the approval email): signed out it shows the promos, Sign in keeps the way back to the claim
#    page, "This isn't us" works without an account; signed in it goes straight to the claim page, which says who's
#    signed in, and "Not you?" signs out and opens the signed-out page for the same link; a dead link says so
# python3 tools/wiresender_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy, os
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']; biz = ns['biz']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
os.makedirs('/tmp/k', exist_ok=True)
P1 = '11111111-1111-4111-8111-111111111111'
S1 = '55555555-5555-4555-8555-555555555555'
TOKEN = 'a' * 64
person = {'name': 'Ana Ruiz', 'handle': 'ana', 'roles': 'Music supervisor', 'company': 'Loop Sync', 'city': 'Mexico City', 'avatar_path': None}
note_item = {'id': 'i2', 'kind': 'wire_note', 'created_at': '2026-12-06T04:00:00Z', 'excerpt': 'Love the instrumental', 'from': person,
             'promo': {'id': P1, 'title': 'Night Bus'}, 'note': {'body': 'Love the instrumental, is it cleared for TV?', 'also_into_it': True, 'track': 2, 'track_label': 'Night Bus (instrumental)', 'hidden': False},
             'handled_at': None, 'handled_by': None, 'notes': []}
claim_item = {'id': 'i3', 'kind': 'wire_claim', 'created_at': '2026-12-06T05:00:00Z', 'excerpt': None, 'from': dict(person, name='Sam Rivera', handle='sam'),
              'claim': {'id': 'cl1', 'status': 'waiting', 'address': 'news@disco.ac', 'inbox_proven': False, 'consent': None, 'promos': 3},
              'handled_at': None, 'handled_by': None, 'notes': []}
inbox = {'counts': {'open': 2, 'done': 0, 'all': 2}, 'total': 2, 'kinds': {'wire_note': 1, 'wire_claim': 1}, 'rows': [note_item, claim_item]}
nums = {'reached': 120, 'opened': 80, 'played': 40, 'downloaded': 9, 'clicked': 12, 'shared': 3, 'into_it': 21, 'not_for_me': 4, 'notes': 2}
stats = {'total': 1, 'followers': 150, 'totals': dict(nums, promos=1),
         'rows': [dict(nums, id=P1, title='Night Bus', published_at='2026-12-04T03:00:00Z', state='published', audience='open', followers=150, before_claim=False, lists=[])]}
pstats = {'id': P1, 'title': 'Night Bus', 'published_at': '2026-12-04T03:00:00Z', 'state': 'published', 'audience': 'open', 'business_id': biz['id'], 'before_claim': True,
          'numbers': nums, 'followers': 150,
          'routes': [{'via': 'business_follow', 'ref': biz['id'], 'label': None, 'reached': 90, 'opened': 60, 'played': 30, 'clicked': 10, 'into_it': 15},
                     {'via': 'list', 'ref': 'g1', 'label': 'Sync friends', 'reached': 30, 'opened': 20, 'played': 10, 'clicked': 2, 'into_it': 6}],
          'tracks': [{'n': 1, 'label': 'Night Bus', 'played': 30, 'downloaded': 5, 'notes': 0}, {'n': 2, 'label': 'Night Bus (instrumental)', 'played': 10, 'downloaded': 4, 'notes': 1}],
          'links': [{'url': 'https://ffm.to/nightbus', 'clicked': 12}]}
into = {'total': 1, 'items': [dict(person, at='2026-12-05T01:00:00Z', has_note=True)]}
notes = {'total': 1, 'items': [dict(person, body='Love the instrumental, is it cleared for TV?', track=2, also_into_it=True, at='2026-12-05T01:00:00Z', item={'id': 'i2', 'handled': False})]}
export = [{'promo': 'Night Bus', 'name': 'Ana Ruiz', 'handle': 'ana', 'roles': 'Music supervisor', 'company': 'Loop Sync', 'city': 'Mexico City', 'reaction': 'note', 'track': 2,
           'note': 'Love it, "cleared"?', 'at': '2026-12-05T01:00:00Z'}]
page = {'id': S1, 'name': 'Northside Records', 'domain': 'northside.test', 'address': None, 'token_ok': False, 'free_mail': False, 'claimed': False, 'business': None,
        'promos': [{'id': P1, 'title': 'Night Bus', 'published_at': '2026-12-04T03:00:00Z', 'into_it': 5, 'notes': 1}], 'mine': []}
aclaims = {'needs_admin': 1, 'waiting': 0, 'items': [{'id': 'cl2', 'status': 'needs_admin', 'method': 'admin', 'created_at': '2026-12-06T05:00:00Z', 'note': 'I run their promo',
           'inbox_proven_by': None, 'consent': None, 'consent_by': None, 'sender': {'id': S1, 'address': 'promo@gmail.com', 'name': 'Northside', 'domain': 'gmail.com', 'free_mail': True},
           'domain_matches': False, 'business': {'id': biz['id'], 'name': 'DISCO', 'handle': 'disco', 'links': [{'url': 'https://disco.ac'}], 'created_at': '2026-11-01T00:00:00Z'},
           'claimant': {'id': 'x', 'name': 'Sam Rivera', 'handle': 'sam'}, 'promos': 2, 'decided_note': None}]}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def open_page(b, mock, path, dl=False):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, accept_downloads=dl)
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    dialogs = []; pg.on('dialog', lambda d: (dialogs.append(d.message), d.accept()))
    pg.goto(BASE + '/app/' + path); pg.wait_for_selector('main section, main article', timeout=8000); pg.wait_for_timeout(700)
    return ctx, pg, pe, dialogs
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    m = copy.deepcopy(base)
    m['rpc'].update({'business_inbox_page': inbox, 'business_boards': [], 'wire_sender_stats': stats, 'wire_promo_stats': pstats, 'wire_promo_people': into,
                     'wire_stats_export': export, 'wire_claim_page': page, 'wire_claim_start': {'id': 'cl9', 'status': 'waiting'}, 'wire_claim_answer': 'waiting',
                     'admin_wire_claims': aclaims, 'admin_wire_claim_decide': 'approved'})

    # the inbox
    ctx, pg, pe, dl = open_page(b, m, '#/b/disco/inbox')
    pg.wait_for_selector('.dt [data-id]', timeout=5000); pg.wait_for_timeout(300)
    txt = pg.locator('main').inner_text()
    check('rows: Say more and Claim, with what they are about', 'Say more' in pg.locator('.dt [data-id="i2"]').inner_text() and 'Night Bus' in pg.locator('.dt [data-id="i2"]').inner_text()
          and 'news@disco.ac' in pg.locator('.dt [data-id="i3"]').inner_text(), txt[:400])
    check('a claim nobody answered: no Done and no tick box, an Answer button instead', pg.locator('.dt [data-id="i3"] input.dt-tick').count() == 0
          and pg.locator('.dt [data-id="i3"] .dt-actions button').all_inner_texts() == ['Answer'], pg.locator('.dt [data-id="i3"]').inner_text())
    check('inbox fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5inbox_{W}.png', full_page=True)
    pg.locator('.dt [data-id="i2"] .dt-open').click(); pg.wait_for_timeout(300)
    ptxt = pg.locator('.dt-panel').inner_text()
    check('Say more: who, profile line, promo and track', 'Ana Ruiz said more about Night Bus' in ptxt and 'Music supervisor · Loop Sync' in ptxt and 'About Night Bus (instrumental)' in ptxt, ptxt[:500])
    check('Say more: also into it, the note, promo links to its stats', 'Also into it' in ptxt and 'cleared for TV' in ptxt and pg.locator(f'.dt-panel a[href="#/b/disco/stats/{P1}"]').count() == 1)
    pg.locator('.dt-panel .btns button', has_text='Done').click(); pg.wait_for_timeout(400)
    check('Done on a note calls the database', rpcs(pg, 'business_inbox_handle') == [{'p_item': 'i2', 'p_on': True}], rpcs(pg, 'business_inbox_handle'))
    pg.locator('.dt-close').click(); pg.wait_for_timeout(200)
    pg.locator('.dt [data-id="i3"] .dt-actions button', has_text='Answer').click(); pg.wait_for_timeout(300)
    ptxt = pg.locator('.dt-panel').inner_text()
    check('claim: address, promos, waiting for the confirm link', 'news@disco.ac' in ptxt and '3 promos would move' in ptxt and 'Waiting for the confirm link' in ptxt, ptxt)
    check('no Done button on a claim nobody answered', pg.locator('.dt-panel .btns button', has_text='Done').count() == 0)
    check("Not ours can't be undone: red outline", pg.locator('.dt-panel button.danger').count() == 1)
    pg.locator('.dt-panel button', has_text="Yes, they're ours").click(); pg.wait_for_timeout(500)
    check("Yes, they're ours calls wire_claim_answer", rpcs(pg, 'wire_claim_answer') == [{'p_claim': 'cl1', 'p_yes': True}], rpcs(pg, 'wire_claim_answer'))
    if pg.locator('.dt-close').count(): pg.locator('.dt-close').click(); pg.wait_for_timeout(200)
    pg.click('.dt-filter[data-filter="kind"]'); pg.wait_for_timeout(200)
    menu = pg.locator('.dt-filter[data-filter="kind"] + .dt-menu')
    check('kind filter lists what is there', menu.locator('.dt-menuitem').all_inner_texts() == ['Any', 'Say more (1)', 'Claims (1)'], menu.locator('.dt-menuitem').all_inner_texts())
    menu.locator('.dt-menuitem', has_text='Say more').click(); pg.wait_for_timeout(500)
    check('a kind asks the database for that kind', rpcs(pg, 'business_inbox_page')[-1].get('p_kind') == 'wire_note' and rpcs(pg, 'business_inbox_page')[-1].get('p_status') == 'open', rpcs(pg, 'business_inbox_page')[-1])
    errs.extend(pe); ctx.close()

    # sender stats
    ctx, pg, pe, dl = open_page(b, m, '#/b/disco/stats', dl=True)
    txt = pg.locator('main').inner_text()
    check('stats: ranges, followers, totals and the promo row', '30 days' in txt and 'All time' in txt and 'Sent to 150 followers' in txt and pg.locator(f'main a[href="#/b/disco/stats/{P1}"]').count() == 1, txt[:400])
    check('stats ask for the last 30 days, newest first', (rpcs(pg, 'wire_sender_stats')[0] or {}).get('p_sort') == 'published_at' and rpcs(pg, 'wire_sender_stats')[0].get('p_from'))
    check('played is labelled honestly', 'Opened the player' in txt)
    pg.screenshot(path=f'/tmp/k/w5stats_{W}.png', full_page=True)
    with pg.expect_download() as d:
        pg.locator('.statexports button', has_text='Reactions and notes').click()
    body = open(d.value.path(), encoding='utf-8-sig').read()
    check('CSV: header row, quoted note, no emails', body.startswith('Promo,Name,Handle') and '"Love it, ""cleared""?"' in body and '@' not in body, body[:200])
    check('CSV file name', d.value.suggested_filename.startswith('disco-reactions-'), d.value.suggested_filename)
    pg.locator('.seg button', has_text='All time').click(); pg.wait_for_timeout(500)
    check('All time asks with no start date', rpcs(pg, 'wire_sender_stats')[-1].get('p_from') is None)
    errs.extend(pe); ctx.close()

    ctx, pg, pe, dl = open_page(b, m, f'#/b/disco/stats/{P1}')
    txt = pg.locator('main').inner_text()
    check('one promo: routes by name', 'Follows DISCO' in txt and 'List: Sync friends' in txt, txt[:500])
    check('one promo: tracks and links', 'Night Bus (instrumental)' in txt and 'https://ffm.to/nightbus' in txt)
    check('one promo: who was into it, Not for me only as a count', 'into it (1)' in txt.lower() and 'Ana Ruiz' in txt and 'Not for me: 4' in txt)
    check('sent before the claim says so', 'before you claimed' in txt)
    check('promo stats fit the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5promo_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # Lists between 02 and 04 (lists-rename 03): today the database says a promo reached someone through a list with
    # via / route 'group' and names the CSV column group; after 04 (S.after04) 'list'. The labels read the same.
    aud = [{'promo': 'Night Bus', 'sent': '2026-12-04T03:00:00Z', 'route': 'list', 'list': 'Sync friends', 'person': 'Ana Ruiz', 'reached': 1, 'opened': 1, 'into_it': 0}]
    for after04 in (False, True):
        tag = 'after 04' if after04 else 'today'
        m4 = copy.deepcopy(m); m4['after04'] = after04; m4['rpc']['wire_stats_export'] = aud
        ctx, pg, pe, dl = open_page(b, m4, f'#/b/disco/stats/{P1}', dl=True)
        txt = pg.locator('main').inner_text()
        check(f'{tag}: a route through a list says List and its name', 'List: Sync friends' in txt, txt[:500])
        with pg.expect_download() as d:
            pg.locator('.statexports button', has_text='By audience').click()
        body = open(d.value.path(), encoding='utf-8-sig').read()
        check(f'{tag}: the audience CSV has the List column and says A list', body.startswith('Promo,Sent,Route,List,Person') and 'A list,Sync friends,Ana Ruiz' in body, body[:300])
        errs.extend(pe); ctx.close()

    # not on the team: no stats
    m3 = copy.deepcopy(m); m3['tables']['business_members'] = []; m3['rpc']['am_i_admin'] = False
    ctx, pg, pe, dl = open_page(b, m3, '#/b/disco/stats')
    check('outside the team: sent to the business page', pg.url.endswith('#/b/disco') and not rpcs(pg, 'wire_sender_stats'), pg.url)
    errs.extend(pe); ctx.close()

    # the claim page
    ctx, pg, pe, dl = open_page(b, m, f'#/wire/claim/{S1}')
    txt = pg.locator('main').inner_text()
    check('claim page: name, promos waiting, the ways', 'Claim Northside Records' in txt and '1 promo waiting' in txt.lower() and 'Email a link to the sending address' in txt and 'Ask Familiar Strangers' in txt, txt[:500])
    check('admins of the business are not offered "ask the admins"', "Ask the business's admins" not in txt)
    check('no "This isn\'t us" without the email link', pg.locator('.claimnotus').count() == 0)
    pg.locator('.claimform button[type=submit]').click(); pg.wait_for_timeout(300)
    check('the terms tick box is required', not rpcs(pg, 'wire_claim_start') and 'Tick the box' in pg.locator('main').inner_text())
    pg.locator('#claimterms').check(); pg.locator('.claimform button[type=submit]').click(); pg.wait_for_timeout(500)
    check('claim calls wire_claim_start', rpcs(pg, 'wire_claim_start') == [{'p_sender': S1, 'p_business': biz['id'], 'p_method': 'email', 'p_terms': True, 'p_note': None, 'p_token': None}], rpcs(pg, 'wire_claim_start'))
    check('claim page fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5claim_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    m4 = copy.deepcopy(m); m4['rpc']['wire_claim_page'] = dict(page, token_ok=True, address='news@northside.test')
    ctx, pg, pe, dl = open_page(b, m4, f'#/wire/claim/{S1}/{TOKEN}')
    check('with the email link: it is picked and the address shown', pg.locator('input[name=claimway][value=token]').is_checked() and 'news@northside.test' in pg.locator('main').inner_text())
    check('the page asks with the link', rpcs(pg, 'wire_claim_page')[0] == {'p_sender': S1, 'p_token': TOKEN})
    pg.locator('.claimnotus button').click(); pg.wait_for_timeout(500)
    check("This isn't us calls the database and says so", rpcs(pg, 'wire_claim_not_us') == [{'p_sender': S1, 'p_token': TOKEN}] and 'Taken down' in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()

    m5 = copy.deepcopy(m); m5['rpc']['wire_claim_page'] = dict(page, mine=[{'id': 'cl9', 'status': 'waiting', 'method': 'email', 'created_at': '2026-12-06T05:00:00Z', 'inbox_proven': False,
        'consent': 'yes', 'email_sent': True, 'business': {'id': biz['id'], 'name': 'DISCO', 'handle': 'disco'}}])
    ctx, pg, pe, dl = open_page(b, m5, f'#/wire/claim/{S1}')
    txt = pg.locator('main').inner_text()
    check('waiting for the confirm email: check the inbox, no second form', 'Check the inbox the promos came from' in txt and pg.locator('.claimform').count() == 0, txt[:400])
    pg.locator('.claimmine button', has_text='Withdraw').click(); pg.wait_for_timeout(400)
    check('withdraw calls the database', rpcs(pg, 'wire_claim_withdraw') == [{'p_claim': 'cl9'}])
    errs.extend(pe); ctx.close()

    # Admin → Claims
    ctx, pg, pe, dl = open_page(b, m, '#/admin/wire/claims')
    pg.wait_for_selector('.dt [data-id="cl2"]', timeout=5000)
    txt = pg.locator('main').inner_text()
    check('claims table: business, address, checks, claimant', 'promo@gmail.com' in txt and 'Free mail' in txt and "Domain doesn't match" in txt and 'Sam Rivera' in txt, txt[:500])
    check('claims: Needs you first, with its count', pg.locator('.dt-chip.on').get_attribute('data-status') == 'needs_admin' and '1' in pg.locator('.dt-chip.on').inner_text())
    check('claims: no bulk (deciding can\'t be undone)', pg.locator('.dt input.dt-tick').count() == 0)
    pg.locator('.dt [data-id="cl2"]').get_by_role('button', name='Review').click(); pg.wait_for_timeout(300)
    check('side panel: the note', 'I run their promo' in pg.locator('.dt-panel').inner_text())
    pg.locator('.dt-panel button', has_text='Approve').click(); pg.wait_for_timeout(400)
    check('Approve calls admin_wire_claim_decide', rpcs(pg, 'admin_wire_claim_decide') == [{'p_claim': 'cl2', 'p_yes': True, 'p_note': None}], rpcs(pg, 'admin_wire_claim_decide'))
    check('claims queue fits the screen', nowide(pg))
    errs.extend(pe); ctx.close()

    # an unclaimed promo links to its claim page
    promo = {'id': P1, 'title': 'Night Bus', 'summary': None, 'audience': 'open', 'published_at': '2026-12-04T03:00:00Z', 'downloads': False, 'can_share': True,
             'business': None, 'sender_name': 'Northside Records', 'look': None, 'images': [], 'also_from': [], 'my_reaction': None, 'newcomer': False, 'blocks': []}
    m6 = copy.deepcopy(m); m6['rpc'].update({'wire_promo': promo, 'wire_promo_sender': S1})
    ctx, pg, pe, dl = open_page(b, m6, f'#/wire/p/{P1}/feed')
    check('unclaimed promo: "Is this yours? Claim it"', pg.locator(f'main a[href="#/wire/claim/{S1}"]', has_text='Claim it').count() == 1)
    errs.extend(pe); ctx.close()

    # claim.html, signed out
    ms = copy.deepcopy(m); ms['session'] = None; ms['rpc']['wire_claim_confirm'] = {'ok': True, 'status': 'needs_admin', 'business': 'DISCO'}
    ctx, pg, pe, dl = open_page(b, ms, f'claim.html?t={TOKEN}')
    check('confirm page waits for the button', not rpcs(pg, 'wire_claim_confirm') and "Confirm it's us" in pg.locator('main').inner_text())
    pg.locator('main button', has_text="Confirm it's us").click(); pg.wait_for_timeout(500)
    check('confirm calls the database and says what happens next', rpcs(pg, 'wire_claim_confirm') == [{'p_token': TOKEN}] and 'Familiar Strangers checks the rest' in pg.locator('main').inner_text())
    pg.screenshot(path=f'/tmp/k/w5confirm_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()
    ctx, pg, pe, dl = open_page(b, ms, 'claim.html?t=nope')
    check('a bad link says so', "This link doesn't work" in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()

    # claim.html?s=&k=, the approval email's link
    prev = {'id': S1, 'name': 'Northside Records', 'domain': 'northside.test', 'address': 'news@northside.test', 'claimed': False,
            'promos': [{'title': 'Night Bus', 'published_at': '2026-12-04T03:00:00Z'}, {'title': 'Low Tide', 'published_at': '2026-12-01T03:00:00Z'}]}
    ms2 = copy.deepcopy(ms); ms2['rpc'].update({'wire_claim_preview': prev, 'wire_claim_not_us': True})
    ctx, pg, pe, dl = open_page(b, ms2, f'claim.html?s={S1}&k={TOKEN}')
    txt = pg.locator('main').inner_text()
    check('sender link, signed out: name, address, promos, sign in', 'Claim Northside Records' in txt and 'news@northside.test' in txt and 'Night Bus' in txt and 'Low Tide' in txt
          and '2 promos waiting' in txt.lower() and 'Sign in to claim' in txt and 'Create your profile' in txt, txt[:500])
    check('the page asks with the code', rpcs(pg, 'wire_claim_preview') == [{'p_sender': S1, 'p_token': TOKEN}])
    check('sender page fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5senderlink_{W}.png', full_page=True)
    pg.locator('.claimnotus button').click(); pg.wait_for_timeout(500)
    check("This isn't us works signed out", rpcs(pg, 'wire_claim_not_us') == [{'p_sender': S1, 'p_token': TOKEN}] and 'Taken down' in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()
    ctx, pg, pe, dl = open_page(b, ms2, f'claim.html?s={S1}&k={TOKEN}')
    pg.locator('main button', has_text='Sign in to claim').click(); pg.wait_for_timeout(800)
    ret = pg.evaluate("JSON.parse(localStorage.getItem('fs_return') || 'null')")
    check('Sign in keeps the way back to the claim page', (ret or {}).get('to') == f'#/wire/claim/{S1}/{TOKEN}' or '/wire/claim/' in pg.url, [ret, pg.url])
    errs.extend(pe); ctx.close()
    # Create your profile carries the sender and the newest promo to the join form, which remembers them
    ms4 = copy.deepcopy(ms2); ms4['rpc']['wire_claim_preview'] = dict(prev, promos=[dict(p, id=P1) for p in prev['promos']])
    ctx, pg, pe, dl = open_page(b, ms4, f'claim.html?s={S1}&k={TOKEN}')
    href = pg.locator('main a', has_text='Create your profile').get_attribute('href')
    check('Create your profile carries the sender and promo', href == f'../join.html?ws={S1}&wp={P1}', href)
    errs.extend(pe)
    pg.goto(f'{BASE}/join.html?ws={S1}&wp={P1}'); pg.wait_for_timeout(500)
    touch = pg.evaluate("JSON.parse(localStorage.getItem('fs_first_touch') || 'null')") or {}
    check('the join form remembers the News wire', touch.get('wire_sender') == S1 and touch.get('wire_promo') == P1, touch)
    ctx.close()
    ms3 = copy.deepcopy(ms2); ms3['rpc']['wire_claim_preview'] = None
    ctx, pg, pe, dl = open_page(b, ms3, f'claim.html?s={S1}&k={TOKEN}')
    check('sender link, expired: says so', "This link doesn't work" in pg.locator('main').inner_text() and 'lasts 30 days' in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()
    ctx, pg, pe, dl = open_page(b, ms2, f'claim.html?s={S1}&k=short')
    check('sender link, broken code: says so without asking', "This link doesn't work" in pg.locator('main').inner_text() and not rpcs(pg, 'wire_claim_preview'))
    errs.extend(pe); ctx.close()
    m7 = copy.deepcopy(m4)
    ctx, pg, pe, dl = open_page(b, m7, f'claim.html?s={S1}&k={TOKEN}')
    check('sender link, signed in: straight to the claim page', f'#/wire/claim/{S1}/{TOKEN}' in pg.url and 'Claim Northside Records' in pg.locator('main').inner_text(), pg.url)
    who = pg.locator('.claimwho')
    check('the claim page says who is signed in', who.count() == 1 and 'Signed in as @' in who.inner_text() and 'Not you? Sign out' in who.inner_text(), who.all_inner_texts())
    went = []; pg.on('framenavigated', lambda f: went.append(f.url))
    who.locator('button').click(); pg.wait_for_timeout(800)
    check('Not you? signs out and opens the signed-out claim page for the same link', any(f'claim.html?s={S1}&k={TOKEN}' in u for u in went), went)
    errs.extend(pe); ctx.close()
print('errors:', errs)
