# News wire W1: Admin → Holding pen (plain). Uses ui_check's mock with Tim as an admin.
#  - the admin page links to the holding pen; the pen shows counts per tab and the emails in the tab
#  - a row: title, sender, who forwarded it, the check pills, pictures, duplicates and warnings
#  - one email: the cleaned promo as blocks (text never becomes HTML), copied pictures from the wire bucket only,
#    a track with its streaming and download slots, the raw-email button calling wire-admin
#  - a held draft (new-look 124 part 1) says why nobody gets it, with no Publish
#  - someone who isn't an admin is sent away
# python3 tools/wirepen_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
IMG = 'img/0b0c8f0e-1f2a-4c3d-9e8f-123456789abc.webp'
checks = {'result': 'pass', 'how': 'dmarc', 'spf': 'pass', 'dkim': 'pass', 'dmarc': 'pass', 'via_forward': True}
row = {'id': 'w1', 'received_at': '2026-12-06T03:00:00Z', 'subject': 'Fwd: Night Bus', 'title': 'Night Bus', 'summary': 'Out Friday on Northside.',
       'from_address': 'tim@x.test', 'from_name': 'Tim', 'plus_tag': 'northside-sync-7f3k', 'status': 'parsed', 'error': None, 'ignored_reason': None,
       'checks': checks, 'warnings': ['download_links', 'disco_check'], 'sender_address': 'news@northside.test', 'sender_name': 'Northside Records',
       'sender_status': 'unknown', 'sender_sends': 1, 'forward': {'from_address': 'news@northside.test'}, 'forwarded_by': {'id': 'u1', 'name': 'Tim Bern'},
       'images': 1, 'duplicates': 1, 'has_raw': True}
item = {'id': 'w1', 'received_at': '2026-12-06T03:00:00Z', 'subject': 'Fwd: Night Bus', 'from_address': 'tim@x.test', 'from_name': 'Tim',
        'to': ['send-it-to@in.familiarstrangers.org'], 'plus_tag': None, 'status': 'parsed', 'pen': 'forward', 'pen_state': 'waiting', 'checks': checks,
        'forward': {'from_name': 'Northside Records', 'from_address': 'news@northside.test', 'subject': 'Night Bus', 'note': 'Worth a look'},
        'forwarded_by': {'id': 'u1', 'name': 'Tim Bern'},
        'sender': {'id': 's1', 'address': 'news@northside.test', 'name': 'Northside Records', 'status': 'unknown', 'sends': 1, 'first_seen_at': '2026-12-06T03:00:00Z',
                   'brought_in_via': 'forward', 'brought_in_by': {'id': 'u1', 'name': 'Tim Bern'}},
        'parsed': {'title': 'Night Bus', 'summary': 'Out Friday', 'warnings': ['download_links'],
                   'look': {'colors': ['#ff3366'], 'button_bg': '#111111', 'font': 'Bebas Neue', 'button_shape': 'pill'},
                   'blocks': [
                       {'type': 'heading', 'level': 1, 'runs': [{'text': 'Ana Ruiz — Night Bus'}]},
                       {'type': 'image', 'img': 0, 'alt': 'cover'},
                       {'type': 'image', 'img': 1, 'alt': 'second'},
                       {'type': 'text', 'runs': [{'text': 'Out Friday on '}, {'text': 'Northside', 'b': True}, {'text': '. <img src=x onerror=alert(1)> '},
                                                 {'text': 'bad link', 'href': 'javascript:alert(1)'}, {'text': ' good', 'href': 'https://example.com/x'}]},
                       {'type': 'track', 'label': 'Listen', 'provider': 'disco', 'stream': 'https://northside.disco.ac/p/1/x', 'download': 'https://www.dropbox.com/s/x/a.wav'},
                       {'type': 'button', 'label': 'Pre-save', 'href': 'https://ffm.to/nightbus'},
                       {'type': 'divider'}]},
        'images': [{'position': 0, 'status': 'copied', 'path': IMG, 'width': 600, 'height': 400, 'error': None},
                   {'position': 1, 'status': 'copied', 'path': 'https://evil.test/x.png', 'width': 1, 'height': 1, 'error': None}],
        'duplicates': [{'id': 'w0', 'received_at': '2026-12-05T03:00:00Z', 'from_address': 'news@northside.test', 'subject': 'Night Bus'}], 'has_raw': True}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def open_page(b, mock, hsh):
    ctx = b.new_context(viewport={'width': W, 'height': 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock))
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    dialogs = []; pg.on('dialog', lambda d: (dialogs.append(d.message), d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000); pg.wait_for_timeout(500)
    return ctx, pg, pe, dialogs
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    m = copy.deepcopy(base)
    m['rpc']['am_i_admin'] = True
    m['rpc']['admin_wire_counts'] = {'unknown': 2, 'forward': 1, 'failed_check': 0, 'problems': 0, 'ignored': 3, 'working': 1}
    m['rpc']['admin_wire_pen'] = [row]
    m['rpc']['admin_wire_item'] = item
    m['fn'] = {'wire-admin': {'url': 'https://wbxeqxogzdcguwahoqnp.supabase.co/storage/v1/object/sign/wire-raw/raw/x.eml?token=t'}}

    ctx, pg, pe, dialogs = open_page(b, m, '#/admin')
    check('the App admin menu links to the holding pen', pg.locator('#side a[href="#/admin/wire"]').count() == 1)
    errs.extend(pe); ctx.close()

    ctx, pg, pe, dialogs = open_page(b, m, '#/admin/wire/forward')
    pg.wait_for_selector('.dt [data-id="w1"]', timeout=5000)
    txt = pg.locator('main').inner_text()
    chip = lambda k: pg.locator(f'.dt-chip[data-status="{k}"]').inner_text().replace('\n', ' ')
    check('status chips with counts (the tabs)', chip('forward') == 'Forwards 1' and chip('unknown') == 'New senders 2' and chip('ignored') == 'Ignored 3', [chip('forward'), chip('unknown')])
    check('forward chip is selected', pg.locator('.dt-chip.on').inner_text().startswith('Forwards'))
    check('asked for the forward tab, sorted newest first', rpcs(pg, 'admin_wire_pen_page') == [{'p_tab': 'forward', 'p_q': None, 'p_sort': 'received_at', 'p_dir': 'desc', 'p_limit': 50, 'p_offset': 0}], rpcs(pg, 'admin_wire_pen_page'))
    check('row: title, sender, forwarder', 'Night Bus' in txt and 'Northside Records' in txt and 'Forwarded by Tim Bern' in txt, txt[:500])
    check('row: still processing count', '1 still being processed' in txt)
    check('row links to the email', pg.locator('.dt a[href="#/admin/wire/item/w1"]').count() >= 1)
    pg.locator('.dt [data-id="w1"] .dt-open').first.click(); pg.wait_for_timeout(300)
    ptxt = pg.locator('.dt-panel').inner_text()
    check('side panel: pills and warnings', 'Sender checked' in ptxt and 'DMARC pass' in ptxt and 'Through our forward' in ptxt and 'Has download links' in ptxt and 'Seen once before' in ptxt and '1 picture' in ptxt, ptxt)
    check('side panel: open to decide', pg.locator('.dt-panel a[href="#/admin/wire/item/w1"]').count() == 1)
    pg.locator('.dt-panel .dt-close').click(); pg.wait_for_timeout(200)
    check('side panel closes', pg.locator('.dt-panel').is_hidden())
    pg.screenshot(path=f'/tmp/k/wirepen_{W}.png', full_page=True)
    check('no sideways scrolling', pg.evaluate('document.documentElement.scrollWidth') <= W + 1, pg.evaluate('document.documentElement.scrollWidth'))
    errs.extend(pe); ctx.close()

    ctx, pg, pe, dialogs = open_page(b, m, '#/admin/wire/item/w1')
    pg.wait_for_selector('.wirepreview', timeout=5000)
    txt = pg.locator('main').inner_text()
    check('item: title and original sender', 'Night Bus' in pg.locator('main h1').inner_text() and 'news@northside.test' in txt and 'Worth a look' in txt)
    check('item: brought in by', 'brought in by' in txt.lower() and pg.locator('.wiremeta a[href="#/person/u1"]').count() >= 1)
    check('item: sender line', 'New, first send' in txt, txt)
    check('item: markup in text stays text', '<img src=x onerror=alert(1)>' in pg.locator('.wirepreview').inner_text() and pg.locator('.wirepreview img[onerror]').count() == 0)
    check('item: javascript link not made a link', pg.locator('.wirepreview a[href^="javascript"]').count() == 0 and pg.locator('.wirepreview a[href="https://example.com/x"]').count() == 1)
    srcs = pg.eval_on_selector_all('.wirepreview img', 'els => els.map(e => e.getAttribute("src"))')
    check('item: only our own copied pictures are shown', len(srcs) == 1 and srcs[0].endswith('/storage/v1/object/public/wire/' + IMG), srcs)
    check('item: track shows both slots', pg.locator('.wiretrack a[href="https://northside.disco.ac/p/1/x"]').count() == 1 and pg.locator('.wiretrack a[href="https://www.dropbox.com/s/x/a.wav"]').count() == 1)
    check('item: links open in a new tab without referrer', pg.locator('.wirepreview a[target=_blank][rel*=noreferrer]').count() >= 3)
    check('item: duplicates listed', pg.locator('.wiredups a[href="#/admin/wire/item/w0"]').count() == 1)
    check('item: suggested look', pg.locator('.wireswatch').count() == 2 and 'Bebas Neue' in txt)
    check('item: back to the forward tab', pg.locator('main a[href="#/admin/wire/forward"]').count() >= 1)
    pg.screenshot(path=f'/tmp/k/wireitem_{W}.png', full_page=True)
    check('item: no sideways scrolling', pg.evaluate('document.documentElement.scrollWidth') <= W + 1, pg.evaluate('document.documentElement.scrollWidth'))
    asked = pg.evaluate("(window.__rpcs || []).length")
    signed = []
    pg.route('**/storage/v1/object/sign/**', lambda r: (signed.append(r.request.url), r.fulfill(status=200, content_type='text/plain', body='raw')))
    pg.locator('button', has_text='Download the raw email').click(); pg.wait_for_timeout(800)
    check('raw email: wire-admin gives a link and the browser opens it', len(signed) == 1 and 'wire-raw' in signed[0], signed)
    errs.extend(pe); ctx.close()

    # W2: deciding. A new sender's email: pick the suggested business, approve and remember
    m3 = copy.deepcopy(m)
    it3 = copy.deepcopy(item); it3['pen'] = 'unknown'; it3['forward'] = None; it3['forwarded_by'] = None
    it3['can'] = {'approve': True, 'remember': True, 'reject': True}; it3['promo'] = None
    m3['rpc']['admin_wire_item'] = it3
    m3['rpc']['admin_wire_business_suggest'] = [{'id': 'b9', 'name': 'Northside Records', 'handle': 'northside', 'matched': True}]
    ctx, pg, pe, dialogs = open_page(b, m3, '#/admin/wire/item/w1')
    pg.wait_for_selector('.wiredecide input[type=radio][value=b9]', timeout=5000)
    check('decide: suggested business shown as matching', 'same email domain' in pg.locator('.wirebizlist').inner_text())
    pg.locator('.wiredecide input[value=b9]').check()
    pg.locator('.wiredecide button', has_text='Approve and remember').click(); pg.wait_for_timeout(500)
    check('decide: approve and remember with the business', rpcs(pg, 'admin_wire_decide') == [{'p_id': 'w1', 'p_action': 'approve_remember', 'p_business': 'b9'}], rpcs(pg, 'admin_wire_decide'))
    pg.screenshot(path=f'/tmp/k/wiredecide_{W}.png', full_page=True)
    check('decide: no sideways scrolling', pg.evaluate('document.documentElement.scrollWidth') <= W + 1)
    errs.extend(pe); ctx.close()

    # a forward whose sender isn't approved yet: only reject
    m4 = copy.deepcopy(m)
    it4 = copy.deepcopy(item); it4['can'] = {'approve': False, 'remember': False, 'reject': True}; it4['promo'] = None
    m4['rpc']['admin_wire_item'] = it4
    ctx, pg, pe, dialogs = open_page(b, m4, '#/admin/wire/item/w1')
    pg.wait_for_selector('.wiredecide', timeout=5000)
    txt = pg.locator('.wiredecide').inner_text()
    check('forward waits: says why, no approve buttons', 'waits until news@northside.test' in txt and pg.locator('.wiredecide button', has_text='Approve').count() == 0 and 'Reject' in txt, txt)
    pg.locator('.wiredecide button', has_text='Reject and block').click(); pg.wait_for_timeout(400)
    check('reject and block asks first (dismissed: nothing sent)', len(dialogs) == 1 and rpcs(pg, 'admin_wire_decide') == [], dialogs)
    errs.extend(pe); ctx.close()

    # a draft: publish
    m5 = copy.deepcopy(m)
    it5 = copy.deepcopy(item); it5['can'] = {'approve': False, 'remember': False, 'reject': False}; it5['promo'] = {'id': 'p1', 'state': 'draft', 'audience': 'limited', 'published_at': None, 'taken_down_reason': None}
    m5['rpc']['admin_wire_item'] = it5
    ctx, pg, pe, dialogs = open_page(b, m5, '#/admin/wire/item/w1')
    pg.wait_for_selector('.wirepromo', timeout=5000)
    check('draft: state and audience shown, no decide panel', 'Draft' in pg.locator('.wirepromo').inner_text() and 'Limited' in pg.locator('.wirepromo').inner_text() and pg.locator('.wiredecide').count() == 0)
    check('draft: back goes to Drafts', pg.locator('main a[href="#/admin/wire/drafts"]').count() >= 1)
    pg.locator('.wirepromo button', has_text='Publish').click(); pg.wait_for_timeout(400)
    check('draft: publish calls the database', rpcs(pg, 'admin_wire_publish') == [{'p_promo': 'p1'}], rpcs(pg, 'admin_wire_publish'))
    errs.extend(pe); ctx.close()

    # new-look 124 part 1: a held draft says why and who has to pick, and has no Publish
    LIST, ADDR = 'Nobody gets this wire yet. The email named a list we couldn’t find. ', 'Nobody gets this wire yet. We couldn’t tell who the email was meant for. '
    PICK, WAIT = 'Someone on Northside Records’s team has to pick who gets it.', 'It waits until someone claims this sender.'
    for word, business, line in (('list', True, LIST + PICK), ('address', True, ADDR + PICK), ('later', True, LIST + PICK), ('list', False, LIST + WAIT), ('address', False, ADDR + WAIT)):
        mh = copy.deepcopy(m5); mh['rpc']['admin_wire_item']['promo']['held'] = word
        mh['rpc']['admin_wire_item']['sender']['business'] = {'id': 'b9', 'name': 'Northside Records', 'handle': 'northside'} if business else None
        if not business: word += ', nobody has claimed the sender'
        ctx, pg, pe, dialogs = open_page(b, mh, '#/admin/wire/item/w1')
        pg.wait_for_selector('.wirepromo', timeout=5000)
        box = pg.locator('.wirepromo')
        check(f'held ({word}): the panel says why, a draft, and no Publish', box.locator('.wireheld').count() == 1 and box.locator('.wireheld').inner_text().strip() == line
              and 'Draft' in box.inner_text() and 'On the wire' not in box.inner_text() and pg.locator('main button', has_text='Publish').count() == 0, box.inner_text())
        check(f'held ({word}): no sideways scrolling', pg.evaluate('document.documentElement.scrollWidth') <= W + 1)
        pg.screenshot(path=f'/tmp/k/w124pen_{word.replace(", nobody has claimed the sender", "_unclaimed")}_{W}.png', full_page=True)
        errs.extend(pe); ctx.close()
    # taken down while held: no Publish either (the database refuses it), and no line asking to pick
    mh = copy.deepcopy(m5); mh['rpc']['admin_wire_item']['promo'].update(held='list', state='taken_down', taken_down_reason='Asked by the label')
    ctx, pg, pe, dialogs = open_page(b, mh, '#/admin/wire/item/w1')
    pg.wait_for_selector('.wirepromo', timeout=5000)
    check('held, taken down: why it was taken down, no Publish, no line', 'Asked by the label' in pg.locator('.wirepromo').inner_text()
          and pg.locator('main button', has_text='Publish').count() == 0 and pg.locator('.wireheld').count() == 0, pg.locator('.wirepromo').inner_text())
    errs.extend(pe); ctx.close()
    mh['rpc']['admin_wire_item']['promo']['held'] = None
    ctx, pg, pe, dialogs = open_page(b, mh, '#/admin/wire/item/w1')
    pg.wait_for_selector('.wirepromo', timeout=5000)
    check('taken down, not held: Publish is there', pg.locator('.wirepromo button', has_text='Publish').count() == 1)
    errs.extend(pe); ctx.close()
    mh = copy.deepcopy(m5); mh['rpc']['admin_wire_item']['promo']['held'] = None
    ctx, pg, pe, dialogs = open_page(b, mh, '#/admin/wire/item/w1')
    pg.wait_for_selector('.wirepromo', timeout=5000)
    check('a draft that is not held: no line, and Publish is there', pg.locator('.wireheld').count() == 0 and pg.locator('.wirepromo button', has_text='Publish').count() == 1)
    errs.extend(pe); ctx.close()

    # the pen: Drafts tab and the auto-publish switch (asks first; dismissed leaves it off)
    m6 = copy.deepcopy(m); m6['rpc']['admin_wire_counts']['drafts'] = 2; m6['rpc']['admin_wire_counts']['auto_publish'] = False
    ctx, pg, pe, dialogs = open_page(b, m6, '#/admin/wire/drafts')
    pg.wait_for_selector('.wireauto', timeout=5000)
    check('drafts chip with count', pg.locator('.dt-chip.on').inner_text().replace('\n', ' ') == 'Drafts 2', pg.locator('.dt-chip.on').inner_text())
    pg.locator('.wireauto input').click(); pg.wait_for_timeout(300)
    check('auto-publish asks first', len(dialogs) == 1 and rpcs(pg, 'admin_wire_set_auto_publish') == [] and not pg.locator('.wireauto input').is_checked())
    errs.extend(pe); ctx.close()

    # a business's News wire settings, on its edit page (Tim admins DISCO in ui_check's mock)
    m7 = copy.deepcopy(m)
    m7['rpc']['business_wire_settings'] = {'types': ['label'], 'downloads_to_network': False, 'lists': [{'id': 'g1', 'name': 'Music supervisors'}],
        'addresses': [{'id': 'a1', 'code': 'disco-ab12', 'address': 'send-it-to+disco-ab12@in.familiarstrangers.org', 'list_id': 'g1', 'list': 'Music supervisors', 'limited': True, 'off': False}]}
    ctx, pg, pe, dialogs = open_page(b, m7, '#/b/disco/edit')
    pg.wait_for_selector('.wirebiz .wiretypes', timeout=5000)
    txt = pg.locator('.wirebiz').inner_text()
    check('biz: eleven types, label ticked', pg.locator('.wiretypes input').count() == 11 and pg.locator('.wiretypes input[value=label]').is_checked())
    check('biz: the address and its list, limited', 'send-it-to+disco-ab12@in.familiarstrangers.org' in txt and 'List: Music supervisors' in txt
          and pg.locator('.wireaddrcards .switchrow input').is_checked())
    pg.locator('.wiretypes input[value=publisher]').check(); pg.locator('.wirebiz button', has_text='Save').click(); pg.wait_for_timeout(400)
    got = rpcs(pg, 'business_types_set')
    check('biz: types saved', len(got) == 1 and sorted(got[0]['p_types']) == ['label', 'publisher'], got)
    pg.locator('.wirebiz .switchrow', has_text='Send download links to the network').click(); pg.wait_for_timeout(400)
    check('biz: downloads switch saves', rpcs(pg, 'business_wire_set_downloads')[-1:] == [{'p_business': ns['biz']['id'], 'p_on': True}], rpcs(pg, 'business_wire_set_downloads'))
    pg.locator('.wirebiz button', has_text='Make address').click(); pg.wait_for_timeout(400)
    check('biz: new address for the list, limited', rpcs(pg, 'business_audience_address_new') == [{'p_business': ns['biz']['id'], 'p_list': 'g1', 'p_limited': True}], rpcs(pg, 'business_audience_address_new'))
    pg.locator('.wirebiz').screenshot(path=f'/tmp/k/wirebiz_{W}.png')
    check('biz: no sideways scrolling', pg.evaluate('document.documentElement.scrollWidth') <= W + 1)
    errs.extend(pe); ctx.close()

    # not an admin
    m2 = copy.deepcopy(m); m2['rpc']['am_i_admin'] = False
    ctx, pg, pe, dialogs = open_page(b, m2, '#/admin/wire')
    pg.wait_for_timeout(500)
    check('non-admin is sent away', '#/admin/wire' not in pg.url and rpcs(pg, 'admin_wire_pen_page') == [], pg.url)
    errs.extend(pe); ctx.close()
    b.close()
print('errors:', errs)
