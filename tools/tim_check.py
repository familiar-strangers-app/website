# The "Work with Tim" page (/tim/). Tim shares it directly, so the home page does not link to it. Nothing on it may be a dead link.
# Usage: python3 tools/tim_check.py [width]  (needs the local server on :8791)
from chrome import CHROME
from playwright.sync_api import sync_playwright
import os, sys, urllib.request
BASE = 'http://localhost:%s/' % os.environ.get('PORT', '8791')
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
fails = []
def check(name, ok, detail=''):
    print(('ok  ' if ok else 'FAIL'), name, detail if not ok else '')
    if not ok: fails.append(name)

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    ctx = b.new_context(viewport={'width': W, 'height': 900}); pg = ctx.new_page(); errs = []
    pg.on('pageerror', lambda e: errs.append(str(e)))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())

    pg.goto(BASE); pg.wait_for_timeout(300)
    check('home page menu has no Work with Tim link', pg.locator('a', has_text='Work with Tim').count() == 0)
    check('the menu fits the screen', pg.evaluate('document.documentElement.scrollWidth <= window.innerWidth'))
    pg.goto(BASE + 'tim/'); pg.wait_for_timeout(300)
    check('/tim/ opens', pg.url == BASE + 'tim/', pg.url)

    check('opening line', 'I help music companies' in pg.locator('h1').inner_text())
    text = pg.locator('main').inner_text()
    for word in ['For music companies', 'Mentoring / pick my brain', 'US$300', 'US$500', 'Hospitality', 'From the Floor Up', 'Mominette', 'ask me about rates', 'hospo how-to guide', 'ongoing sessions are available', 'Why me', 'music supervision', 'DISCO Day Tokyo', 'Koze Music', 'School of DISCO', 'Auckland']:
        check('says: ' + word, word.lower() in text.lower())
    check('DISCO is always in capitals', 'Disco' not in text and 'disco' not in text.replace('DISCO', ''))
    check('no sideways scrolling', pg.evaluate('document.documentElement.scrollWidth <= window.innerWidth'))

    intro = pg.locator('a[data-book="intro"]'); ment = pg.locator('a[data-book="mentoring"]')
    check('free call buttons', intro.count() >= 3, str(intro.count()))
    check('mentoring buttons', ment.count() >= 2, str(ment.count()))
    hrefs = pg.eval_on_selector_all('a', 'els => els.map(a => a.getAttribute("href"))')
    check('every link goes somewhere', all(h and h != '#' for h in hrefs), str(hrefs))
    check('booking links are an address, an email or https', all(h.startswith(('mailto:tim@familiarstrangers.org', 'https://')) for h in pg.eval_on_selector_all('a[data-book]', 'els => els.map(a => a.getAttribute("href"))')))
    check('free call buttons open the calendar booking page', all(h == 'https://calendar.app.google/n2KaV16V1zVeLG5w5' for h in pg.eval_on_selector_all('a[data-book="intro"]', 'els => els.map(a => a.getAttribute("href"))')))
    check('mentoring is booked by email', all(h.startswith('mailto:tim@familiarstrangers.org') for h in pg.eval_on_selector_all('a[data-book="mentoring"]', 'els => els.map(a => a.getAttribute("href"))')))
    check('says calls start mid-January, twice', pg.get_by_text('taking calls from mid-January').count() == 2)
    row = pg.evaluate("""() => { const b = e => e.getBoundingClientRect(); const x = b(document.querySelector('header .brand')), y = b(document.querySelector('header .btn')); return Math.abs((x.top + x.bottom) / 2 - (y.top + y.bottom) / 2) < 8 }""")
    check('header button sits beside the brand, not under it', row)
    check('first call button is on one line', pg.evaluate("() => document.querySelector('main .top a.btn').getBoundingClientRect().height < 56"))
    check('email shown', pg.locator('a[href="mailto:tim@familiarstrangers.org"]').count() >= 1)
    for h in sorted(set(h for h in hrefs if not h.startswith(('mailto:', 'https://')))):
        try: code = urllib.request.urlopen(BASE + 'tim/' + h).status
        except Exception as e: code = str(e)
        check('link works: ' + h, code == 200, str(code))
    check('Familiar Strangers link goes home', pg.locator('#next a[href="../"]').count() == 1)
    pg.locator('#next img').scroll_into_view_if_needed(); pg.wait_for_timeout(400)
    check('both photos load', pg.evaluate('[...document.querySelectorAll("main img")].filter(i => i.complete && i.naturalWidth > 0).length') == 2)
    check('photos have alt text', pg.locator('main img[alt]:not([alt=""])').count() == 2)
    check('no page errors', not errs, str(errs))
    pg.screenshot(path='/tmp/tim_%d.png' % W, full_page=True)
    b.close()
print('errors:', fails)
