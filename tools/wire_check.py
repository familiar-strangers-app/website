# News wire W3: reading the wire (canvas artboards 1–7). Uses ui_check's mock.
#  - the menu has News wire under What's on; signing in sends the browser's time zone once
#  - My issue: the cover first (most into it), every card links to its promo; empty issue offers Everything
#  - Everything: newest first, with Older after a full page
#  - a promo: the sender's colour band, blocks as text (never HTML), listen / download record plays and downloads,
#    Into it / Not for me (pressing again takes it back), Say more, share link
#  - a promo the member can't see says so; a dropped connection is retried, not shown as missing
#  - a shared link records its code; signed out, the link waits for sign-in
#  - W4: with Promos off, My issue says so and links back to the switch; a business page shows "On the News wire",
#    which opens that business's promos (source 'business')
# python3 tools/wire_check.py [width]
from chrome import CHROME
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
IMG = 'img/0b0c8f0e-1f2a-4c3d-9e8f-123456789abc.webp'
P1, P2, P3 = '11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', '33333333-3333-4333-8333-333333333333'
biz = {'id': 'b9', 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None}
cards = [
    {'id': P1, 'title': 'Ana Ruiz — Night Bus', 'summary': 'Out Friday', 'published_at': '2026-12-04T03:00:00Z', 'audience': 'open', 'business': biz, 'sender_name': None,
     'cover': {'path': IMG, 'width': 600, 'height': 400}, 'my_reaction': None, 'newcomer': True},
    {'id': P2, 'title': 'Winter cues', 'summary': None, 'published_at': '2026-12-03T03:00:00Z', 'audience': 'open', 'business': None, 'sender_name': 'Kōen Promotion',
     'cover': None, 'my_reaction': 'into_it', 'newcomer': False},
    {'id': P3, 'title': 'Stems for the team', 'summary': None, 'published_at': '2026-12-02T03:00:00Z', 'audience': 'limited', 'business': biz, 'sender_name': None,
     'cover': None, 'my_reaction': None, 'newcomer': False}]
promo = {'id': P1, 'title': 'Ana Ruiz — Night Bus', 'summary': 'Out Friday on Northside.', 'audience': 'open', 'published_at': '2026-12-04T03:00:00Z',
         'downloads': True, 'can_share': True, 'business': biz, 'sender_name': None, 'look': {'colors': ['#ff3366']},
         'images': [{'position': 0, 'path': IMG, 'width': 600, 'height': 400}], 'also_from': ['Loop Sync'], 'my_reaction': None, 'newcomer': True,
         'blocks': [
             {'type': 'heading', 'level': 1, 'runs': [{'text': 'Night Bus'}]},
             {'type': 'image', 'img': 0, 'alt': 'cover'},
             {'type': 'text', 'runs': [{'text': 'Out Friday. <img src=x onerror=alert(1)> '}, {'text': 'bad link', 'href': 'javascript:alert(1)'}, {'text': ' good', 'href': 'https://example.com/x'}]},
             {'type': 'track', 'label': 'Night Bus', 'provider': 'disco', 'stream': 'https://northside.disco.ac/p/1/x', 'download': 'https://www.dropbox.com/s/x/a.wav'},
             {'type': 'track', 'label': 'Night Bus (instrumental)', 'provider': None, 'stream': 'https://northside.disco.ac/p/1/y', 'download': None},
             {'type': 'button', 'label': 'Pre-save', 'href': 'https://ffm.to/nightbus'}]}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def open_page(b, mock, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, timezone_id='Pacific/Auckland')
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + ';' + init)
    ctx.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    dialogs = []; pg.on('dialog', lambda d: (dialogs.append(d.message), d.dismiss()))
    pg.goto('http://localhost:8791/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(500)
    return ctx, pg, pe, dialogs
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    m = copy.deepcopy(base)
    m['rpc']['wire_issue'] = {'week': '2026-11-30', 'cover': P2, 'items': cards}
    m['rpc']['wire_feed'] = cards
    m['rpc']['wire_promo'] = promo
    m['rpc']['wire_share'] = 'abcdefghjk'

    ctx, pg, pe, dialogs = open_page(b, m, '#/wire')
    pg.wait_for_selector('.wirecard', timeout=5000)
    check('menu: News wire under What’s on', pg.locator('#side a[href="#/wire"]').count() == 1 and pg.locator('#side a[href="#/wire"].on').count() == 1)
    check('time zone sent once, from the browser', rpcs(pg, 'set_my_timezone') == [{'p_tz': 'Pacific/Auckland'}], rpcs(pg, 'set_my_timezone'))
    check('asked for this week’s issue', rpcs(pg, 'wire_issue') == [{'p_week': None}], rpcs(pg, 'wire_issue'))
    txt = pg.locator('main').inner_text()
    first = pg.locator('.wirecard').first
    check('cover comes first, labelled', first.locator('.wirekicker').count() == 1 and 'Winter cues' in first.inner_text(), first.inner_text())
    check('issue date and count', 'Monday, November 30' in txt and '3 promos' in txt, txt[:300])
    check('cards link to their promo from the issue', pg.locator(f'.wirecard a[href="#/wire/p/{P1}/issue"]').count() == 1 and pg.locator('.wirecard a').count() == 3)
    check('labels: new on the wire, unclaimed, limited, your reaction', 'New on the wire' in txt and 'Unclaimed' in txt and 'Limited' in txt and 'Into it' in txt, txt)
    check('cover picture from our own copy only', pg.locator('.wirecover').count() == 1 and pg.locator('.wirecover').get_attribute('src').endswith('/storage/v1/object/public/wire/' + IMG))
    check('last week’s issue link', pg.locator('a[href="#/wire/week/2026-11-23"]').count() == 1)
    pg.screenshot(path=f'/tmp/k/wireissue_{W}.png', full_page=True)
    check('issue: no sideways scrolling', nowide(pg))
    errs.extend(pe); ctx.close()

    # the time zone isn't sent again once it's known
    ctx, pg, pe, dialogs = open_page(b, m, '#/wire', "localStorage.setItem('fs_tz_u1','Pacific/Auckland')")
    check('time zone not sent again', rpcs(pg, 'set_my_timezone') == [], rpcs(pg, 'set_my_timezone'))
    errs.extend(pe); ctx.close()

    # an earlier, empty issue; and this week's, empty
    m2 = copy.deepcopy(m); m2['rpc']['wire_issue'] = {'week': '2026-11-23', 'cover': None, 'items': []}
    ctx, pg, pe, dialogs = open_page(b, m2, '#/wire/week/2026-11-23')
    check('earlier issue asked for by week', rpcs(pg, 'wire_issue') == [{'p_week': '2026-11-23'}], rpcs(pg, 'wire_issue'))
    check('empty earlier issue', 'Nothing reached you that week.' in pg.locator('main').text_content() and pg.locator('a[href="#/wire"]', has_text='This week').count() == 1)
    errs.extend(pe); ctx.close()
    ctx, pg, pe, dialogs = open_page(b, m2, '#/wire')
    txt = pg.locator('main').text_content()
    check('empty issue: how it fills up, Browse Everything', 'fills up from who you follow' in txt and pg.locator('.wireempty a[href="#/wire/everything"]').count() == 1, txt)
    pg.screenshot(path=f'/tmp/k/wireempty_{W}.png', full_page=True)
    errs.extend(pe); ctx.close()

    # Everything, a full page has Older
    m3 = copy.deepcopy(m)
    many = [dict(cards[1], id='%08d-0000-4000-8000-000000000000' % k, published_at='2026-12-%02dT0%d:00:00Z' % (1 + k // 10, k % 10)) for k in range(30)]
    m3['rpc']['wire_feed'] = many
    ctx, pg, pe, dialogs = open_page(b, m3, '#/wire/everything')
    pg.wait_for_selector('.wirecard', timeout=5000)
    check('Everything tab selected', pg.locator('.wiretabs .segbtn.on').inner_text() == 'Everything')
    check('feed asked from the top', rpcs(pg, 'wire_feed') == [{'p_before': None}], rpcs(pg, 'wire_feed'))
    check('feed cards link from the feed', pg.locator('.wirecard a[href$="/feed"]').count() == 30)
    older = pg.locator('a', has_text='Older')
    check('Older after a full page', older.count() == 1 and older.get_attribute('href') == '#/wire/everything/' + many[29]['published_at'].replace(':', '%3A'), older.get_attribute('href') if older.count() else None)
    older.click(); pg.wait_for_timeout(600)
    check('Older asks before the last card', rpcs(pg, 'wire_feed')[-1] == {'p_before': many[29]['published_at']}, rpcs(pg, 'wire_feed'))
    errs.extend(pe); ctx.close()

    # one promo
    ctx, pg, pe, dialogs = open_page(b, m, f'#/wire/p/{P1}/issue')
    pg.wait_for_selector('.wirepromo .wirebody', timeout=5000)
    pg.evaluate("document.addEventListener('click', e => { if (e.target.closest('a[target=_blank]')) e.preventDefault(); }, true)")
    check('opened from the issue', rpcs(pg, 'wire_promo') == [{'p_id': P1, 'p_source': 'issue', 'p_share': None}], rpcs(pg, 'wire_promo'))
    band = pg.locator('.wireband')
    check('band in the sender’s colour, readable', band.evaluate('e => getComputedStyle(e).backgroundColor') == 'rgb(255, 51, 102)' and band.evaluate('e => getComputedStyle(e).color') == 'rgb(20, 20, 20)' and band.locator('a[href="#/b/northside"]').count() == 1)
    check('title, summary, back to My issue', pg.locator('main h1').inner_text() == 'Ana Ruiz — Night Bus' and 'Out Friday on Northside.' in pg.locator('main').inner_text() and pg.locator('main a.backlink[href="#/wire"]').count() == 1)
    check('markup in text stays text', '<img src=x onerror=alert(1)>' in pg.locator('.wirebody').inner_text() and pg.locator('.wirebody img[onerror]').count() == 0)
    check('javascript link not made a link', pg.locator('.wirebody a[href^="javascript"]').count() == 0 and pg.locator('.wirebody a[href="https://example.com/x"]').count() == 1)
    check('also sent by', 'Also sent by Loop Sync' in pg.locator('main').inner_text())
    check('tracks: listen on DISCO and download', pg.locator('.wiretrack').count() == 2 and pg.locator('.wiretrack a', has_text='Listen on DISCO').count() == 1 and pg.locator('.wiretrack a', has_text='Download').count() == 1)
    pg.locator('.wiretrack a', has_text='Listen on DISCO').click(); pg.locator('.wiretrack a', has_text='Download').click()
    pg.locator('.wirebody a[href="https://example.com/x"]').click(); pg.wait_for_timeout(300)
    ev = rpcs(pg, 'wire_event')
    check('plays, downloads and clicks recorded with where', ev == [{'p_promo': P1, 'p_kind': 'played', 'p_ref': '1', 'p_source': 'issue'}, {'p_promo': P1, 'p_kind': 'downloaded', 'p_ref': '1', 'p_source': 'issue'},
                                                                  {'p_promo': P1, 'p_kind': 'clicked', 'p_ref': 'https://example.com/x', 'p_source': 'issue'}], ev)
    into = pg.locator('.wirereact[data-r=into_it]')
    into.click(); pg.wait_for_timeout(200)
    check('Into it pressed', into.get_attribute('aria-pressed') == 'true' and rpcs(pg, 'wire_react')[-1] == {'p_promo': P1, 'p_reaction': 'into_it'})
    pg.locator('.wirereact[data-r=not_for_me]').click(); pg.wait_for_timeout(200)
    check('Not for me replaces it', into.get_attribute('aria-pressed') == 'false' and rpcs(pg, 'wire_react')[-1] == {'p_promo': P1, 'p_reaction': 'not_for_me'})
    pg.locator('.wirereact[data-r=not_for_me]').click(); pg.wait_for_timeout(200)
    check('pressing again takes it back', rpcs(pg, 'wire_react')[-1] == {'p_promo': P1, 'p_reaction': None} and pg.locator('.wirereact[aria-pressed=true]').count() == 0)
    pg.locator('button', has_text='Say more').click()
    check('Say more opens with the tracks', pg.locator('#wiretrack option').count() == 3 and 'Northside Records' in pg.locator('.wiresay').inner_text())
    pg.locator('#wirenote').fill('  Could work for a coastal spot. One-stop?  ')
    pg.locator('#wiretrack').select_option('2'); pg.locator('#wirealso').check()
    pg.locator('.wiresay button[type=submit]').click(); pg.wait_for_timeout(400)
    check('Say more sent', rpcs(pg, 'wire_say_more') == [{'p_promo': P1, 'p_track': 2, 'p_body': 'Could work for a coastal spot. One-stop?', 'p_also_into_it': True}], rpcs(pg, 'wire_say_more'))
    check('Say more closes and marks Into it', pg.locator('.wiresay').is_hidden() and into.get_attribute('aria-pressed') == 'true')
    pg.evaluate("navigator.clipboard.writeText = t => { window.__copied = t; return Promise.resolve(); }; delete navigator.share")
    pg.locator('.wireactions button', has_text='Share').click(); pg.wait_for_timeout(400)
    copied = pg.evaluate('window.__copied || ""')
    check('share link with the code', rpcs(pg, 'wire_share') == [{'p_promo': P1}] and copied.endswith(f'/app/#/wire/p/{P1}/link/abcdefghjk'), copied)
    pg.screenshot(path=f'/tmp/k/wirepromo_{W}.png', full_page=True)
    check('promo: no sideways scrolling', nowide(pg))
    errs.extend(pe); ctx.close()

    # a limited promo without downloads: no share button, no download
    m4 = copy.deepcopy(m); m4['rpc']['wire_promo'] = dict(promo, can_share=False, audience='limited', downloads=False,
        blocks=[dict(promo['blocks'][3], download=None)], business=None, sender_name='Kōen Promotion', look={})
    ctx, pg, pe, dialogs = open_page(b, m4, f'#/wire/p/{P1}/feed')
    pg.wait_for_selector('.wirepromo', timeout=5000)
    txt = pg.locator('main').inner_text()
    check('limited: no share, no download, unclaimed note', pg.locator('.wireactions button', has_text='Share').count() == 0 and pg.locator('.wiretrack a', has_text='Download').count() == 0
          and 'Sent as “Kōen Promotion”' in txt and pg.locator('main a.backlink[href="#/wire/everything"]').count() == 1, txt)
    errs.extend(pe); ctx.close()

    # can't see it
    m5 = copy.deepcopy(m); m5['rpc']['wire_promo'] = None
    ctx, pg, pe, dialogs = open_page(b, m5, f'#/wire/p/{P1}/feed')
    check('not available says so', "This promo isn't available" in pg.locator('main').inner_text())
    errs.extend(pe); ctx.close()

    # a dropped connection is retried, not shown as missing
    ctx, pg, pe, dialogs = open_page(b, m, f'#/wire/p/{P1}/feed', 'window.__rpcFail = 1')
    pg.wait_for_selector('.wirepromo h1', timeout=6000)
    check('retried after a dropped connection', pg.locator('main h1').inner_text() == 'Ana Ruiz — Night Bus')
    errs.extend(pe); ctx.close()

    # a shared link
    ctx, pg, pe, dialogs = open_page(b, m, f'#/wire/p/{P1}/link/abcdefghjk')
    check('shared link opens with its code', rpcs(pg, 'wire_promo') == [{'p_id': P1, 'p_source': 'link', 'p_share': 'abcdefghjk'}], rpcs(pg, 'wire_promo'))
    errs.extend(pe); ctx.close()

    # signed out: the link waits for sign-in
    m6 = copy.deepcopy(m); m6['session'] = None
    ctx, pg, pe, dialogs = open_page(b, m6, f'#/wire/p/{P1}/link/abcdefghjk')
    saved = pg.evaluate("localStorage.getItem('fs_return') || ''")
    check('signed out: sign-in, link kept for after', pg.locator('input[type=email]').count() == 1 and f'#/wire/p/{P1}/link/abcdefghjk' in saved, saved)
    errs.extend(pe); ctx.close()
    # W4: Promos switched off
    m7 = copy.deepcopy(m); m7['rpc']['wire_issue'] = {'week': '2026-11-30', 'cover': None, 'items': [], 'off': True}
    ctx, pg, pe, dialogs = open_page(b, m7, '#/wire')
    txt = pg.locator('main').inner_text()
    check('promos off: My issue says so, links to the switch and Everything', 'My issue is off' in pg.locator('main').text_content() and pg.locator('a[href="#/settings/emails"]').count() == 1
          and pg.locator('main a[href="#/wire/everything"]').count() >= 1, txt[:300])
    errs.extend(pe); ctx.close()

    # W4: a business page links out to its promos on the wire
    bz = ns['biz']
    m8 = copy.deepcopy(m); m8['rpc']['business_wire_summary'] = {'count': 3, 'latest': {'id': P1, 'title': 'Mara Quinn, Salt Lines', 'published_at': '2026-12-04T03:00:00Z'}}
    ctx, pg, pe, dialogs = open_page(b, m8, '#/b/' + bz['handle'])
    link = pg.locator(f'a[href="#/wire/b/{bz["id"]}"]')
    txt = pg.locator('main').inner_text()
    check('business page: On the News wire, count and latest', link.count() == 1 and 'On the News wire' in link.inner_text()
          and '3 promos in the last month · latest: Mara Quinn, Salt Lines' in txt, txt[:500])
    check('business page fits the screen', nowide(pg))
    errs.extend(pe); ctx.close()
    m9 = copy.deepcopy(m); m9['rpc']['business_wire_summary'] = {'count': 0, 'latest': None}
    ctx, pg, pe, dialogs = open_page(b, m9, '#/b/' + bz['handle'])
    check('business page: nothing on the wire, no line', pg.locator('a[href^="#/wire/b/"]').count() == 0)
    errs.extend(pe); ctx.close()

    # W4: the business's promos
    B9 = '99999999-9999-4999-8999-999999999999'
    m10 = copy.deepcopy(m); m10['rpc']['wire_business_promos'] = cards[:1]
    m10.setdefault('tables', {}).setdefault('businesses', []).append({'id': B9, 'name': 'Northside Records', 'handle': 'northside'})
    ctx, pg, pe, dialogs = open_page(b, m10, f'#/wire/b/{B9}')
    txt = pg.locator('main').inner_text()
    check('business promos: heading, cards, back to the business', 'On the News wire from Northside Records' in txt
          and pg.locator(f'.wirecard a[href="#/wire/p/{P1}/business"]').count() == 1 and pg.locator('a[href="#/b/northside"]').count() >= 1, txt[:300])
    check('business promos: asked for that business', rpcs(pg, 'wire_business_promos') == [{'p_business': B9, 'p_before': None}])
    errs.extend(pe); ctx.close()
    b.close()
print('errors:', errs)
