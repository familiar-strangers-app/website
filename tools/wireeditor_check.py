# News wire W5b: the editor, the builder, sender settings and the member views. Uses ui_check's mock (Tim admins DISCO).
#  - Your promos: the business page links to it; drafts with what they still need; New promo makes a draft and opens it
#  - the editor on an imported promo: its blocks (bold and links kept), the Player with both link slots and the DISCO
#    note, what was left out, tags with the suggested one marked, Who gets it with the head count and Downloads for
#  - editing: bold from the toolbar, move and remove blocks, a button with no link is caught before saving, and
#    Save draft sends the whole promo
#  - Limited: followers off, the screenshot line, Downloads for starts as the lists that get it
#  - a held draft (new-look 124 part 1) says at the top why nobody gets it yet; picking a list ends it
#  - Preview shows it as members will, with no fields
#  - Put it on the wire: the DISCO question (Yes is remembered for the playlist), the downloads question (Keep it off),
#    and when nothing's missing it goes on the wire
#  - the builder: an empty draft, the header image goes to the business's own pictures, a text block saves
#  - News wire settings: main type, Limited switch, Make a new code, a DISCO playlist's answer, the look
#  - members: "This promo isn't available" names the sender of a limited promo (and only then); a limited promo shows
#    "Not for sharing" and no Share; no Download buttons without download rights; uploaded pictures show
# python3 tools/wireeditor_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy, os
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']; biz = ns['biz']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
os.makedirs('/tmp/k', exist_ok=True)
if not os.path.exists('/tmp/k/wide.jpg'):
    from PIL import Image
    Image.new('RGB', (1600, 900), (240, 160, 200)).save('/tmp/k/wide.jpg')
P1 = '11111111-1111-4111-8111-111111111111'
P2 = '22222222-2222-4222-8222-222222222222'
G1, G2 = '33333333-3333-4333-8333-333333333333', '44444444-4444-4444-8444-444444444444'
IMG = 'img/' + '9' * 8 + '-9999-4999-8999-' + '9' * 12 + '.webp'
UP = 'b/' + biz['id'] + '/' + 'a' * 8 + '-aaaa-4aaa-8aaa-' + 'a' * 12 + '.webp'
DK = 'northside.disco.ac/p/9f3/salt-lines'
bizinfo = {'id': biz['id'], 'name': 'DISCO', 'handle': 'disco', 'is_admin': True, 'types': ['label', 'publisher'], 'main_type': 'label',
           'downloads_to_network': False, 'downloads_asked': False, 'followers': 214,
           'lists': [{'id': G1, 'name': 'Sync supervisors', 'members': 18}, {'id': G2, 'name': 'Radio NZ', 'members': 31}]}
promo = {'id': P1, 'state': 'draft', 'came_in_as': 'email', 'title': 'Mara Quinn — Salt Lines', 'summary': 'First taste of the second album',
         'blocks': [
             {'type': 'image', 'img': 0, 'alt': 'Cover'},
             {'type': 'heading', 'level': 2, 'runs': [{'text': 'Salt Lines'}]},
             {'type': 'text', 'runs': [{'text': 'First taste of the '}, {'text': 'second album', 'b': True}, {'text': ', out now', 'href': 'https://northside.test/salt'}]},
             {'type': 'track', 'label': 'Salt Lines', 'provider': 'disco', 'stream': 'https://' + DK, 'download': None},
             {'type': 'button', 'label': 'Press kit', 'href': 'https://northside.test/press'}],
         'audience': 'open', 'followers': True, 'sent_as': ['label'], 'look': {'colors': ['#112233'], 'font': 'Playfair Display', 'button_shape': 'square'}, 'look_from': 'email',
         'from': 'news@northside.test', 'arrived_at': '2026-12-04T03:00:00Z', 'via_address': None, 'lists': [G1], 'download_lists': [],
         'tags': [{'facet': 'genre', 'value': 'folk', 'suggested': False}, {'facet': 'genre', 'value': 'ambient', 'suggested': True}],
         'images': [{'position': 0, 'path': IMG, 'width': 1200, 'height': 600}], 'image_count': 1, 'left_out_pixels': 2,
         'disco': [{'key': DK, 'url': 'https://' + DK, 'label': 'Salt Lines', 'downloads': None, 'how': None}], 'business': bizinfo,
         'tag_values': {'kind': ['single', 'album'], 'genre': ['folk', 'ambient', 'jazz'], 'territory': ['nz', 'au']},
         'needs': [{'kind': 'disco', 'key': DK, 'url': 'https://' + DK, 'label': 'Salt Lines'}]}
mine = [{'id': P1, 'title': 'Mara Quinn — Salt Lines', 'state': 'draft', 'came_in_as': 'email', 'audience': 'open', 'created_at': '2026-12-04T03:00:00Z', 'published_at': None, 'needs': 1}]
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:400] if info else ''))
def open_page(b, mock, path):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    ctx.route('**/storage/v1/object/public/**', lambda r: r.fulfill(status=200, content_type='image/png', body=open('/tmp/k/wide.jpg', 'rb').read()))
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    dialogs = []; pg.on('dialog', lambda d: (dialogs.append(d.message), d.accept()))
    pg.goto(BASE + '/app/' + path); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(700)
    return ctx, pg, pe, dialogs
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
def mk(**rpc):
    m = copy.deepcopy(base)
    m['rpc'].update({'business_boards': [], 'business_inbox_page': {'counts': {'open': 0, 'done': 0, 'all': 0}, 'total': 0, 'kinds': {}, 'rows': []}, 'business_wire_summary': None,
                     'wire_my_promos': mine, 'wire_promo_new': P2, 'wire_promo_edit': promo, 'wire_promo_save': {'needs': promo['needs']},
                     'wire_audience_count': {'followers': 214, 'lists': {G1: 18}, 'total': 226}, 'wire_promo_publish': {'published': False, 'needs': promo['needs']}})
    m['rpc'].update(rpc)
    return m
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # the business's dashboard (ticket 10; the public page no longer carries the tools) and Your promos
    ctx, pg, pe, dl = open_page(b, mk(), '#/b/disco/manage')
    check('dashboard links to Your promos', pg.locator('main a[href="#/b/disco/promos"]', has_text='Your promos').count() == 1)
    errs.extend(pe); ctx.close()
    ctx, pg, pe, dl = open_page(b, mk(), '#/b/disco/promos')
    txt = pg.locator('main').inner_text()
    check('Your promos: drafts with what they need', 'Mara Quinn — Salt Lines' in txt and '1 thing to sort' in txt and 'from your email' in txt
          and pg.locator(f'main a[href="#/wire/edit/{P1}"]').count() == 1, txt[:400])
    check('Your promos asks for drafts', rpcs(pg, 'wire_my_promos')[0] == {'p_business': biz['id'], 'p_state': 'draft', 'p_limit': 20, 'p_offset': 0})
    check('Your promos fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5bmine_{W}.png', full_page=True)
    pg.locator('main button', has_text='New promo').click(); pg.wait_for_timeout(800)
    check('New promo makes a draft and opens it', rpcs(pg, 'wire_promo_new') == [{'p_business': biz['id']}] and pg.url.endswith('#/wire/edit/' + P2), pg.url)
    errs.extend(pe); ctx.close()

    # the editor on an imported promo
    ctx, pg, pe, dl = open_page(b, mk(), f'#/wire/edit/{P1}')
    txt = pg.locator('main').inner_text()
    check('editor: heading, arrived from', 'Check your promo' in txt and 'news@northside.test' in txt and 'Draft' in txt, txt[:300])
    check('editor: five blocks, the picture shows', pg.locator('.wireblock').count() == 5 and pg.locator('.wireblock img.wireimg').count() == 1)
    rich = pg.locator('.wireblock[data-type=text] .wirerich')
    check('editor: bold and the link kept in the text', rich.locator('strong', has_text='second album').count() == 1 and rich.locator('a[href="https://northside.test/salt"]').count() == 1)
    trk = pg.locator('.wireblock[data-type=track]')
    tt = trk.inner_text().lower()
    check('editor: player with both link slots and who gets each', 'streaming link' in tt and 'download link' in tt
          and 'everyone who gets the promo' in tt and 'only the lists under downloads for' in tt, tt)
    check('editor: the DISCO note, answer once', 'allows downloads' in trk.inner_text() and trk.locator('button', has_text='Answer once').count() == 1)
    check('editor: what was left out', '2 tracking images' in txt)
    check('editor: look taken from the email', 'Playfair Display' in txt and 'Fix it once' in txt)
    check('editor: tags, the suggested one marked', pg.locator('.wiretags .chip.on', has_text='Folk').count() == 1 and pg.locator('.wiretags .chip.mine', has_text='Ambient').count() == 1
          and pg.locator('.wiretags .chip.on', has_text='Label').count() == 1, pg.locator('.wiretags').inner_text()[:300])
    check('editor: who gets it, open, with the head count', 'Your followers · 214 people' in txt and 'List: Sync supervisors · 18 people' in txt and 'About 226 issues' in txt, txt[-1500:])
    check('editor: downloads for nobody, network off', 'Downloads for' in txt and '(now off)' in txt)
    check('editor: what it still needs', 'before it goes on the wire' in txt.lower() and 'Does the DISCO playlist Salt Lines allow downloads?' in txt)
    check('editor fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5bedit_{W}.png', full_page=True)

    # editing: bold from the toolbar on the headline, move, remove
    head = pg.locator('.wireblock[data-type=heading] .wirerich')
    head.click(); pg.keyboard.press('ControlOrMeta+a')
    pg.locator('.wireblock[data-type=heading] .wirerichbar button').first.click(); pg.wait_for_timeout(100)
    pg.locator('.wireblock[data-type=button] button[aria-label="Move up"]').click(); pg.wait_for_timeout(100)
    pg.locator('.wireblock[data-type=image] button[aria-label="Remove"]').click(); pg.wait_for_timeout(100)
    pg.locator('#wiretitle').fill('Mara Quinn — Salt Lines (new)')
    pg.locator('.wiretags .chip', has_text='Publisher').click(); pg.locator('.wiretags .chip', has_text='Single').click()
    pg.locator('.wirewho label', has_text='Radio NZ').first.click()
    pg.locator('.wireedit button[type=submit]', has_text='Save draft').click(); pg.wait_for_timeout(700)
    sv = rpcs(pg, 'wire_promo_save')
    p0 = (sv[0] if sv else {}).get('p') or {}
    types = [x['type'] for x in p0.get('blocks', [])]
    check('save: title and blocks in the new order, picture gone', p0.get('title') == 'Mara Quinn — Salt Lines (new)' and types == ['heading', 'text', 'button', 'track'], [p0.get('title'), types])
    hb = (p0.get('blocks') or [{}])[0]
    check('save: bold from the toolbar', hb.get('runs') == [{'text': 'Salt Lines', 'b': True}], hb)
    tb = (p0.get('blocks') or [{}, {}])[1]
    check('save: text runs keep bold and link', tb.get('runs') == [{'text': 'First taste of the '}, {'text': 'second album', 'b': True}, {'text': ', out now', 'href': 'https://northside.test/salt'}], tb)
    check('save: sent as, tags, who gets it', sorted(p0.get('sent_as') or []) == ['label', 'publisher'] and sorted(p0['tags']['genre']) == ['ambient', 'folk'] and p0['tags']['kind'] == ['single']
          and p0.get('audience') == 'open' and p0.get('followers') is True and sorted(p0.get('lists') or []) == sorted([G1, G2]) and p0.get('download_lists') == [], p0)
    check('save draws again from the database', len(rpcs(pg, 'wire_promo_edit')) >= 2)
    errs.extend(pe); ctx.close()

    # Lists (lists-rename): the database answers lists, download_lists, the address's list and needs kind 'lists', and
    # wire_audience_count takes p_lists. The editor shows them, the count is asked once, and a save sends the lists.
    raw = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    m = mk(wire_promo_edit=dict(promo, via_address={'list': 'Sync supervisors'}, needs=promo['needs'] + [{'kind': 'lists'}]))
    ctx, pg, pe, dl = open_page(b, m, f'#/wire/edit/{P1}')
    txt = pg.locator('main').inner_text()
    check('lists: the lists, the count, the address and what it needs', 'List: Sync supervisors · 18 people' in txt and 'List: Radio NZ · 31 people' in txt
          and 'About 226 issues' in txt and 'Arrived through your Sync supervisors address' in txt and 'Pick at least one list for a limited promo.' in txt, txt[-1500:])
    cnt = raw(pg, 'wire_audience_count')
    check('lists: the count goes once, with p_lists', cnt[:1] == [{'p_business': biz['id'], 'p_followers': True, 'p_lists': [G1]}], cnt)
    pg.locator('.wirewho label', has_text='Radio NZ').first.click(); pg.wait_for_timeout(400)
    pg.locator('.wireedit button[type=submit]', has_text='Save draft').click(); pg.wait_for_timeout(700)
    p0 = (raw(pg, 'wire_promo_save') or [{}])[0].get('p') or {}
    check('lists: save sends the lists, and nothing under another name', sorted(p0.get('lists') or []) == sorted([G1, G2]) and p0.get('download_lists') == []
          and set(p0) <= {'title', 'summary', 'blocks', 'sent_as', 'tags', 'audience', 'followers', 'lists', 'download_lists'}, p0)
    errs.extend(pe); ctx.close()

    # new-look 124 part 1: a draft held because its email named a list we can't find, or had none of our addresses in To,
    # says so at the top, seen without scrolling; a word this copy doesn't know reads as the first; not held, no line
    held = dict(promo, audience='limited', followers=False, lists=[], needs=[{'kind': 'lists'}])
    LINES = {'list': 'The email named a list we couldn’t find, so nobody gets this wire yet. Pick who gets it.',
             'address': 'We couldn’t tell who this email was meant for, so nobody gets this wire yet. Pick who gets it.'}
    for word, line in (('list', LINES['list']), ('address', LINES['address']), ('later', LINES['list'])):
        ctx, pg, pe, dl = open_page(b, mk(wire_promo_edit=dict(held, held=word), wire_promo_publish={'published': False, 'needs': held['needs']}), f'#/wire/edit/{P1}')
        note = pg.locator('.wireedit .wireheld')
        box = note.bounding_box() if note.count() == 1 else None
        check(f'held ({word}): the line is at the top, seen without scrolling', note.count() == 1 and note.inner_text().strip() == line and box and box['y'] >= 0
              and box['y'] + box['height'] <= 900 and pg.evaluate('scrollY') == 0, [note.all_inner_texts(), box])
        check(f'held ({word}): limited, no list picked, and it says to pick one', pg.locator('.wirewho .segbtn.on').inner_text() == 'Limited'
              and pg.locator('.wirewho input[type=checkbox]:checked').count() == 1 and 'Pick at least one list' in pg.locator('.wireneeds').inner_text(), pg.locator('.wirewho').inner_text()[:400])
        check(f'held ({word}): fits the screen', nowide(pg))
        pg.screenshot(path=f'/tmp/k/w124held_{word}_{W}.png')
        if word == 'list':
            # a list picked and saved: the database says it's no longer held, and the line goes
            pg.evaluate("window.__MOCK.rpc.wire_promo_edit = Object.assign({}, window.__MOCK.rpc.wire_promo_edit, { held: null, lists: ['%s'], needs: [] })" % G1)
            pg.locator('.wirewho label.wirewhorow', has_text='Sync supervisors').first.locator('input').check()
            pg.locator('.wireedit button[type=submit]', has_text='Save draft').click(); pg.wait_for_timeout(700)
            p0 = (rpcs(pg, 'wire_promo_save') or [{}])[0].get('p') or {}
            check('held: picking a list saves it, limited, and the line goes', p0.get('audience') == 'limited' and p0.get('lists') == [G1] and pg.locator('.wireheld').count() == 0, p0)
        errs.extend(pe); ctx.close()
    for name, extra in (('says not held', {'held': None}), ("doesn't say (a database from before)", {})):
        ctx, pg, pe, dl = open_page(b, mk(wire_promo_edit=dict(held, **extra)), f'#/wire/edit/{P1}')
        check(f'a draft the database {name}: no line', pg.locator('.wireedit').count() == 1 and pg.locator('.wireheld').count() == 0)
        errs.extend(pe); ctx.close()

    # a button with no link is caught before saving
    ctx, pg, pe, dl = open_page(b, mk(), f'#/wire/edit/{P1}')
    pg.locator('.wireadd .chip', has_text='Link or button').click(); pg.wait_for_timeout(200)
    pg.locator('.wireedit button[type=submit]', has_text='Save draft').click(); pg.wait_for_timeout(500)
    check('a button with no link: says which block, saves nothing', not rpcs(pg, 'wire_promo_save') and 'Block 6' in pg.locator('body').inner_text(), pg.locator('body').inner_text()[-300:])
    errs.extend(pe); ctx.close()

    # Limited
    ctx, pg, pe, dl = open_page(b, mk(), f'#/wire/edit/{P1}')
    pg.locator('.wirewho .segbtn', has_text='Limited').click(); pg.wait_for_timeout(400)
    txt = pg.locator('.wirewho').inner_text()
    check('limited: the rules, the screenshot line, followers off', "can't share or forward" in txt and 'screenshot' in txt and 'Not available for limited promos' in txt
          and pg.locator('.wirewho .wirewhorow.off input').is_disabled(), txt[:500])
    check('limited: downloads start as the lists that get it', 'Starts as the lists that get it' in txt and pg.locator('.wirewho label', has_text='Sync supervisors').nth(1).locator('input').is_checked())
    check('limited: the count asks without followers', rpcs(pg, 'wire_audience_count')[-1] == {'p_business': biz['id'], 'p_followers': False, 'p_lists': [G1]}, rpcs(pg, 'wire_audience_count')[-1:])
    pg.locator('.wireedit button[type=submit]', has_text='Save draft').click(); pg.wait_for_timeout(600)
    p0 = (rpcs(pg, 'wire_promo_save') or [{}])[0].get('p') or {}
    check('limited saves: followers off, downloads to its lists', p0.get('audience') == 'limited' and p0.get('followers') is False and p0.get('lists') == [G1] and p0.get('download_lists') == [G1], p0)
    errs.extend(pe); ctx.close()

    # Tickets 17 and 19: under each list picked, how many a promo to it would reach and how many are skipped
    # (business_list_reach), only when someone is; never a holiday; asked once per list
    m = mk(); m['reach'] = {G1: {'members': 18, 'reachable': 15, 'skipped': {'stopped': 2, 'unavailable': 1}},
                            G2: {'members': 31, 'reachable': 31, 'skipped': {'stopped': 0, 'unavailable': 0}}}
    ctx, pg, pe, dl = open_page(b, m, f'#/wire/edit/{P1}')
    r1 = pg.locator(f'.wirewho .wirereach[data-list="{G1}"]')
    check('promo reach: under a list picked, who it reaches and who is skipped', r1.count() == 1 and r1.is_visible()
          and r1.inner_text().strip() == 'Reaches 15 of 18. 2 have stopped emails. 1 can’t be reached right now.', r1.inner_text() if r1.count() else '')
    check('promo reach: asked for that list', rpcs(pg, 'business_list_reach') == [{'p_list': G1}], rpcs(pg, 'business_list_reach'))
    check('promo reach: a list not picked says nothing', pg.locator(f'.wirewho .wirereach[data-list="{G2}"]').count() == 0)
    pg.locator('.wirewho label.wirewhorow', has_text='Radio NZ').first.locator('input').check(); pg.wait_for_timeout(500)
    r2 = pg.locator(f'.wirewho .wirereach[data-list="{G2}"]')
    check('promo reach: nobody skipped, nothing said', r2.count() == 1 and not r2.is_visible(), r2.inner_text() if r2.count() else '')
    check('promo reach: each list asked once, however often the box redraws', sorted(x['p_list'] for x in rpcs(pg, 'business_list_reach')) == sorted([G1, G2]), rpcs(pg, 'business_list_reach'))
    check('promo reach: never a holiday', 'holiday' not in pg.locator('.wirewho').inner_text().lower())
    errs.extend(pe); ctx.close()
    # it can't be had (an old database, or refused): nothing is said, and the editor works
    ctx, pg, pe, dl = open_page(b, mk(), f'#/wire/edit/{P1}')
    pg.evaluate("window.__rpcFailIf = n => n === 'business_list_reach'")
    pg.locator('.wirewho label.wirewhorow', has_text='Radio NZ').first.locator('input').check(); pg.wait_for_timeout(500)
    r2 = pg.locator(f'.wirewho .wirereach[data-list="{G2}"]')
    check('promo reach: a failed lookup says nothing', r2.count() == 1 and not r2.is_visible())
    errs.extend(pe); ctx.close()
    # the database from before business_list_reach (S.oldDb): the same, and no page error
    m = mk(); m['oldDb'] = True
    ctx, pg, pe, dl = open_page(b, m, f'#/wire/edit/{P1}')
    r1 = pg.locator(f'.wirewho .wirereach[data-list="{G1}"]')
    check('promo reach, old database: nothing said, the editor works', r1.count() == 1 and not r1.is_visible() and pg.locator('.wirewho').count() == 1)
    errs.extend(pe); ctx.close()

    # Preview
    ctx, pg, pe, dl = open_page(b, mk(), f'#/wire/edit/{P1}')
    pg.locator('.wireedit .segbtn', has_text='Preview').click(); pg.wait_for_timeout(300)
    pv = pg.locator('.wirepreviewpart')
    check('preview: as members see it, no fields', pv.is_visible() and 'Mara Quinn — Salt Lines' in pv.inner_text() and pv.locator('input, [contenteditable]').count() == 0
          and pv.locator('.wiretrack').count() == 1 and not pg.locator('.wireeditpart').is_visible())
    check('preview: the sender colour band', 'rgb(17, 34, 51)' in (pv.locator('.wireband').get_attribute('style') or '') or '#112233' in (pv.locator('.wireband').get_attribute('style') or ''))
    pg.screenshot(path=f'/tmp/k/w5bpreview_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # Put it on the wire: the DISCO question
    ctx, pg, pe, dl = open_page(b, mk(), f'#/wire/edit/{P1}')
    pg.locator('.wireedit button', has_text='Put it on the wire').click(); pg.wait_for_timeout(900)
    sh = pg.locator('.wiresheet')
    check('publish: saves first, then asks about the playlist', len(rpcs(pg, 'wire_promo_save')) == 1 and len(rpcs(pg, 'wire_promo_publish')) == 1 and sh.count() == 1
          and 'does this playlist allow downloads?' in sh.inner_text().lower() and 'Salt Lines' in sh.inner_text(), sh.inner_text() if sh.count() else 'no sheet')
    check('the sheet fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5bdisco_{W}.png')
    sh.locator('button', has_text='Yes').click(); pg.wait_for_timeout(900)
    check('Yes is remembered for the playlist', rpcs(pg, 'wire_disco_answer') == [{'p_business': biz['id'], 'p_key': DK, 'p_downloads': True, 'p_promo': P1}], rpcs(pg, 'wire_disco_answer'))
    check('then it tries again without saving over the moved link', len(rpcs(pg, 'wire_promo_publish')) == 2 and len(rpcs(pg, 'wire_promo_save')) == 1, [len(rpcs(pg, 'wire_promo_publish')), len(rpcs(pg, 'wire_promo_save'))])
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    errs.extend(pe); ctx.close()

    # the downloads question
    dq = [{'kind': 'downloads_question', 'can_answer': True}]
    ctx, pg, pe, dl = open_page(b, mk(wire_promo_publish={'published': False, 'needs': dq}, wire_promo_edit=dict(promo, needs=dq)), f'#/wire/edit/{P1}')
    pg.locator('.wireedit button', has_text='Put it on the wire').click(); pg.wait_for_timeout(900)
    sh = pg.locator('.wiresheet')
    check('the downloads question', sh.count() == 1 and 'send download links to the network?' in sh.inner_text().lower() and 'Mara Quinn' in sh.inner_text(), sh.inner_text() if sh.count() else 'no sheet')
    pg.screenshot(path=f'/tmp/k/w5bdlq_{W}.png')
    sh.locator('button', has_text='Keep it off').click(); pg.wait_for_timeout(700)
    check('Keep it off answers it', rpcs(pg, 'business_wire_set_downloads') == [{'p_business': biz['id'], 'p_on': False}], rpcs(pg, 'business_wire_set_downloads'))
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    errs.extend(pe); ctx.close()
    # a team member can't answer it
    dq2 = [{'kind': 'downloads_question', 'can_answer': False}]
    ctx, pg, pe, dl = open_page(b, mk(wire_promo_edit=dict(promo, needs=dq2)), f'#/wire/edit/{P1}')
    check('team member: pick lists or ask an admin', 'ask an admin' in pg.locator('.wireneeds').inner_text())
    errs.extend(pe); ctx.close()

    # nothing missing: it goes on the wire
    ctx, pg, pe, dl = open_page(b, mk(wire_promo_publish={'published': True}, wire_promo_edit=dict(promo, needs=[])), f'#/wire/edit/{P1}')
    pg.locator('.wireedit button', has_text='Put it on the wire').click(); pg.wait_for_timeout(900)
    check('published: back to Your promos, on the wire', pg.url.endswith('#/b/disco/promos') and rpcs(pg, 'wire_my_promos')[-1]['p_state'] == 'published', [pg.url, rpcs(pg, 'wire_my_promos')[-1:]])
    errs.extend(pe); ctx.close()

    # a published promo: save changes, take it off the wire
    ctx, pg, pe, dl = open_page(b, mk(wire_promo_edit=dict(promo, state='published', needs=[])), f'#/wire/edit/{P1}')
    check('published: Save changes, no Save draft', pg.locator('.wireedit button', has_text='Save changes').count() == 1 and pg.locator('.wireedit button', has_text='Save draft').count() == 0)
    pg.locator('.wireedit button', has_text='Take it off the wire').click(); pg.wait_for_timeout(700)
    check('take it off asks, then calls the database', len(dl) == 1 and rpcs(pg, 'wire_promo_withdraw') == [{'p_promo': P1, 'p_reason': None}], [dl, rpcs(pg, 'wire_promo_withdraw')])
    errs.extend(pe); ctx.close()

    # the builder
    empty = dict(promo, id=P2, came_in_as='builder', title='', summary=None, blocks=[], images=[], image_count=0, left_out_pixels=0, disco=[], tags=[], look=None, look_from=None,
                 arrived_at=None, lists=[], needs=[{'kind': 'title'}, {'kind': 'content'}])
    empty['from'] = None
    ctx, pg, pe, dl = open_page(b, mk(wire_promo_edit=empty, wire_promo_save={'needs': []}), f'#/wire/edit/{P2}')
    txt = pg.locator('main').inner_text()
    check('builder: New promo, the email address, nothing left out', 'New promo' in txt and 'send-it-to@familiarstrangers.org' in txt and 'tracking images' not in txt, txt[:400])
    check('builder: add a block offers the five kinds', all(x in pg.locator('.wireadd').inner_text() for x in ['Header image', 'Headline', 'Text', 'Link or button', 'DISCO link']))
    check('builder: what it needs', 'Give it an artist and title' in txt and 'Add at least one block' in txt)
    pg.locator('.wireadd input[type=file]').set_input_files('/tmp/k/wide.jpg'); pg.wait_for_timeout(1500)
    up = [w for w in pg.evaluate('window.__writes || []') if w['table'] == 'storage']
    check('header image goes to the business\'s pictures', len(up) == 1 and up[0]['r']['path'].startswith('b/' + biz['id'] + '/'), up)
    pg.locator('.wireadd .chip', has_text='Text').click(); pg.wait_for_timeout(100)
    pg.keyboard.type('Winter cues for sync.')
    pg.locator('#wiretitle').fill('Various — Winter cues')
    pg.locator('.wireedit button[type=submit]', has_text='Save draft').click(); pg.wait_for_timeout(700)
    p0 = (rpcs(pg, 'wire_promo_save') or [{}])[0].get('p') or {}
    bl = p0.get('blocks') or []
    check('builder saves the picture and the text', len(bl) == 2 and bl[0].get('type') == 'image' and (bl[0].get('path') or '').startswith('b/' + biz['id'] + '/')
          and bl[1] == {'type': 'text', 'runs': [{'text': 'Winter cues for sync.'}]}, bl)
    check('builder fits the screen', nowide(pg))
    pg.screenshot(path=f'/tmp/k/w5bbuilder_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # not on the team: no editor
    m3 = mk(); m3['tables']['business_members'] = []; m3['rpc']['am_i_admin'] = False
    ctx, pg, pe, dl = open_page(b, m3, '#/b/disco/promos')
    check('outside the team: Your promos sends you to the business page', pg.url.endswith('#/b/disco') and not rpcs(pg, 'wire_my_promos'), pg.url)
    errs.extend(pe); ctx.close()

    # News wire settings
    settings = {'types': ['label', 'publisher'], 'main_type': 'label', 'downloads_to_network': False, 'look': {'colors': ['#112233'], 'font': 'Playfair Display', 'button_shape': 'square'},
                'lists': [{'id': G1, 'name': 'Sync supervisors', 'members': 18}],
                'addresses': [{'id': 'a1', 'code': 'k7q2', 'address': 'send-it-to+k7q2@in.familiarstrangers.org', 'list_id': G1, 'list': 'Sync supervisors', 'limited': True, 'off': False},
                              {'id': 'a0', 'code': 'old1', 'address': 'send-it-to+old1@in.familiarstrangers.org', 'list_id': G1, 'list': 'Sync supervisors', 'limited': True, 'off': True}],
                'disco': [{'key': DK, 'downloads': 'yes', 'how': 'sender', 'label': 'Salt Lines, promo', 'at': '2026-12-06T03:00:00Z'},
                          {'key': 'northside.disco.ac/p/1/cat', 'downloads': 'no', 'how': 'page', 'label': 'Northside catalogue 2026', 'at': None}]}
    ctx, pg, pe, dl = open_page(b, mk(business_wire_settings=settings, business_wire_set_look={'colors': ['#ff0066'], 'font': 'Playfair Display', 'button_shape': 'pill'},
                                      business_audience_address_new_code={'id': 'a2'}), '#/b/disco/edit')
    pg.wait_for_selector('.wirebiz #wiremain', timeout=5000)
    txt = pg.locator('.wirebiz').inner_text()
    check('settings: heading, admins only, main type', 'news wire settings' in txt.lower() and 'Admins only' in txt and pg.locator('#wiremain').input_value() == 'label', txt[:300])
    check('settings: the nudge to make another page', 'Make another business page' in txt)
    check('settings: DISCO playlists and how we know', 'Salt Lines, promo' in txt and 'Allows downloads · you told us' in txt and 'No downloads · read from DISCO' in txt, txt)
    check('settings: one live address, the old one tucked away', pg.locator('.wireaddrcards li').count() == 1 and 'Turned off (1)' in txt)
    pg.locator('#wiremain').select_option('publisher'); pg.locator('.wirebiz button', has_text='Save').first.click(); pg.wait_for_timeout(400)
    got = rpcs(pg, 'business_types_set')
    check('settings: main type saved with the others', len(got) == 1 and got[0]['p_main'] == 'publisher' and sorted(got[0]['p_types']) == ['label', 'publisher'], got)
    pg.locator('.wireaddrcards .switchrow').click(); pg.wait_for_timeout(400)
    check('settings: Limited switch', rpcs(pg, 'business_audience_address_set') == [{'p_id': 'a1', 'p_limited': False}], rpcs(pg, 'business_audience_address_set'))
    pg.locator('.wireaddrcards button', has_text='Make a new code').click(); pg.wait_for_timeout(500)
    check('settings: Make a new code asks, then calls the database', rpcs(pg, 'business_audience_address_new_code') == [{'p_id': 'a1'}] and any('stops working' in d for d in dl), [dl, rpcs(pg, 'business_audience_address_new_code')])
    pg.locator('.wiredisco li', has_text='Salt Lines, promo').locator('button').click(); pg.wait_for_timeout(500)
    check('settings: a playlist answer can be changed', rpcs(pg, 'wire_disco_answer') == [{'p_business': biz['id'], 'p_key': DK, 'p_downloads': False, 'p_promo': None}], rpcs(pg, 'wire_disco_answer'))
    pg.wait_for_selector('.wirebiz .wirelook', timeout=5000)
    pg.locator('.wirebiz .wirelookedit, .wirebiz button:has-text("Change")').last.click(); pg.wait_for_timeout(300)
    pg.locator('.wirelookedit input[type=color]').first.fill('#ff0066')
    pg.locator('.wirelookedit .radiorow', has_text='round buttons').click()
    pg.locator('.wirelookedit button', has_text='Save').click(); pg.wait_for_timeout(500)
    lk = (rpcs(pg, 'business_wire_set_look') or [{}])[0]
    check('settings: the look saves', lk.get('p_business') == biz['id'] and (lk.get('p_look') or {}).get('colors') == ['#ff0066'] and lk['p_look'].get('button_shape') == 'pill', lk)
    check('settings fit the screen', nowide(pg))
    pg.locator('.wirebiz').screenshot(path=f'/tmp/k/w5bsettings_{W}.png')
    errs.extend(pe); ctx.close()

    # no lists yet: "Make a list" goes to this business's lists, in the settings and in the editor
    ctx, pg, pe, dl = open_page(b, mk(business_wire_settings=dict(settings, lists=[], addresses=[])), '#/b/disco/edit')
    pg.wait_for_selector('.wirebiz #wiremain', timeout=5000)
    hrefs = pg.locator('.wirebiz a', has_text='Make a list').evaluate_all('xs => xs.map(x => x.getAttribute("href"))')
    check('settings, no lists: Make a list opens this business\'s lists', hrefs == ['#/contacts/lists/of/' + biz['id']], hrefs)
    errs.extend(pe); ctx.close()
    ctx, pg, pe, dl = open_page(b, mk(wire_promo_edit=dict(promo, lists=[], business=dict(bizinfo, lists=[]))), f'#/wire/edit/{P1}')
    hrefs = pg.locator('.wirewho a', has_text='Make a list').evaluate_all('xs => xs.map(x => x.getAttribute("href"))')
    check('editor, no lists: Make a list opens this business\'s lists', hrefs == ['#/contacts/lists/of/' + biz['id']], hrefs)
    errs.extend(pe); ctx.close()

    # members: "This promo isn't available"
    ctx, pg, pe, dl = open_page(b, mk(wire_promo=None, wire_promo_unavailable={'limited': True, 'business': {'name': 'Northside Records', 'handle': 'northside'}}), f'#/wire/p/{P1}/link')
    txt = pg.locator('main').inner_text()
    check("limited, from outside: isn't available, names the sender", "This promo isn't available" in txt and 'a few people' in txt
          and pg.locator('main a[href="#/b/northside"]', has_text='See Northside Records').count() == 1 and pg.locator('main a[href="#/wire"]', has_text='Back to News wire').count() == 1, txt)
    pg.screenshot(path=f'/tmp/k/w5bgone_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()
    ctx, pg, pe, dl = open_page(b, mk(wire_promo=None, wire_promo_unavailable=None), f'#/wire/p/{P1}/link')
    txt = pg.locator('main').inner_text()
    check('taken down: no sender named', "This promo isn't available" in txt and 'See ' not in txt and 'taken down' in txt, txt)
    errs.extend(pe); ctx.close()
    # a limited promo with stream only, and an uploaded picture
    view = {'id': P1, 'title': 'Salt Lines', 'summary': None, 'audience': 'limited', 'published_at': '2026-12-04T03:00:00Z', 'downloads': False, 'can_share': False,
            'business': {'id': biz['id'], 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None}, 'sender_name': None, 'look': None, 'images': [],
            'also_from': [], 'my_reaction': None, 'newcomer': False,
            'blocks': [{'type': 'image', 'path': UP, 'alt': 'Cover'}, {'type': 'track', 'label': 'Salt Lines', 'provider': 'disco', 'stream': 'https://' + DK, 'download': None}]}
    ctx, pg, pe, dl = open_page(b, mk(wire_promo=view), f'#/wire/p/{P1}/feed')
    check('limited: Not for sharing, no Share', 'Not for sharing' in pg.locator('.wireactions').inner_text() and pg.locator('.wireactions button', has_text='Share').count() == 0)
    check('stream only: no Download button', pg.locator('.wiretrack a', has_text='Download').count() == 0 and pg.locator('.wiretrack a', has_text='Listen').count() == 1)
    check('an uploaded picture shows', (pg.locator('.wirebody img.wireimg').get_attribute('src') or '').endswith('/storage/v1/object/public/media/' + UP))
    pg.screenshot(path=f'/tmp/k/w5blimited_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()
    # an open one: Share, Download for members who get it, also from
    ctx, pg, pe, dl = open_page(b, mk(wire_promo=dict(view, audience='open', can_share=True, downloads=True, also_from=['Loop Sync'],
        blocks=[{'type': 'track', 'label': 'Salt Lines', 'provider': 'disco', 'stream': None, 'download': 'https://' + DK}])), f'#/wire/p/{P1}/feed')
    check('open: Share, Download, also from', pg.locator('.wireactions button', has_text='Share').count() == 1 and pg.locator('.wiretrack a', has_text='Download').count() == 1
          and 'Loop Sync' in pg.locator('main').inner_text() and 'Not for sharing' not in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()
    # a builder promo's cover in the feed
    ctx, pg, pe, dl = open_page(b, mk(wire_feed=[{'id': P1, 'title': 'Winter cues', 'summary': None, 'published_at': '2026-12-04T03:00:00Z', 'audience': 'open',
        'business': {'id': biz['id'], 'name': 'Loop Sync', 'handle': 'loop'}, 'sender_name': None, 'cover': {'media': UP}, 'my_reaction': None, 'newcomer': False}]), '#/wire/everything')
    check('feed: a builder promo\'s uploaded cover', (pg.locator('.wirecover').get_attribute('src') or '').endswith('/media/' + UP))
    errs.extend(pe); ctx.close()
    b.close()
print('errors:', errs)
