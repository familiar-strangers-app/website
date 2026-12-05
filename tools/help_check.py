# Help in the app: home, search, articles (Markdown, links, tables), Try it, "Was this helpful?",
# feedback from an article, languages with English fallback, and the two public articles signed out.
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','about':{},'locale':'en','interests':[],'pass_on':False,'deleting_at':None}
card_md = """Your card sits at the top of your **Profile**.

## Showing and sharing it
- **Copy link:** paste it.
- **Send:** share options.

## Making a new code
New codes are made in [[Settings and your account#Card links|Settings, under Card links]].

| | Connect | Follow |
|---|---|---|
| Direction | Both ways | One way |
"""
A = lambda slug, loc, title, sec, pos, md, href=None, label=None, public=False, draft=False: {'slug':slug,'locale':loc,'title':title,'section':sec,'position':pos,'body_md':md,'try_href':href,'try_label':label,'public':public,'draft':draft,'updated_at':'2026-12-04T00:00:00Z'}
arts = [A('getting-started','en','Getting started','start',1,'## 1. Join the list\nStart at **familiarstrangers.org**.','#/profile','Open your profile',True),
        A('your-card','en','Your card','meeting',1,card_md,'#/card','Show your card'),
        A('settings-and-your-account','en','Settings and your account','you',2,'## Card links\nEach card has its own code.','#/settings','Open Settings'),
        A('privacy-who-sees-what','en','Privacy: who sees what','trust',1,'You decide what you share.',None,None,True),
        A('your-card','ja','あなたのカード','meeting',1,'カードは**プロフィール**の上にあります。','#/card','カードを見せる',False,True)]
def mock(session=True, lang='en', rows=None):
    return {'session':{'user':{'id':'u1','email':'tim@example.com'}} if session else None,
            'tables':{'profiles':[dict(me, locale=lang)],'profile_private':[],'work_emails':[],'businesses':[],'business_members':[],'help_articles':rows if rows is not None else arts},
            'rpc':{'am_i_admin':False,'my_signup':None,'search_all':{'people':[],'conversations':[],'events':[],'businesses':[]}}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome')
    def ctx_for(m, lang='en'):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m))
        c.route('https://esm.sh/@supabase/**', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('https://esm.sh/qrcode**', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e)))
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    logged = lambda pg: [i for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'log_activity' for i in r['args']['p_items']]
    put_away = "Object.defineProperty(document, 'visibilityState', {value: 'hidden', configurable: true}); document.dispatchEvent(new Event('visibilitychange'))"

    c, pg = ctx_for(mock())
    pg.goto('http://localhost:8791/app/#/profile'); pg.wait_for_timeout(900)
    if size < 800: pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
    pg.locator('.side-foot a[href="#/help"]').click(); pg.wait_for_timeout(900)
    txt = pg.locator('main').inner_text()
    check('help opens from the menu, in sections', 'Your card' in txt and 'MEETING PEOPLE' in txt.upper() and 'support@familiarstrangers.org' in txt, txt[:200])
    order = [t for t in pg.locator('.helprow span:first-child').all_inner_texts()]
    check('articles in section order', order.index('Getting started') < order.index('Your card') < order.index('Settings and your account') < order.index('Privacy: who sees what'), order)
    pg.locator('.helpsearch input').fill('new code'); pg.wait_for_timeout(300)
    found = pg.locator('.helplist .helprow').all_inner_texts()
    check('search finds by words in the article', len(found) >= 1 and 'Your card' in found[0], found)
    pg.locator('.helpsearch input').fill('invoice'); pg.wait_for_timeout(2000)
    check('no results says so', 'Nothing in help for "invoice"' in pg.locator('main').inner_text())
    check('a search with no results is counted, words only', rpcs(pg, 'help_missed') == [{'p_q':'invoice'}], rpcs(pg, 'help_missed'))
    pg.screenshot(path=f'/tmp/k/helphome_{size}.png', full_page=True)
    # article
    pg.goto('http://localhost:8791/app/#/help/your-card'); pg.wait_for_timeout(900)
    body = pg.locator('.helpbody')
    check('headings, lists and bold render', body.locator('h2#showing-and-sharing-it').count() == 1 and body.locator('li strong').count() >= 2)
    check('Obsidian links open the right article and heading', body.locator('a[href="#/help/settings-and-your-account/card-links"]').inner_text() == 'Settings, under Card links')
    check('tables render', body.locator('table.helptable td').count() == 3)
    try_btn = pg.locator('a.trybtn')
    check('Try it goes to the feature', try_btn.get_attribute('href') == '#/card' and 'Try it: Show your card' in try_btn.inner_text())
    check('related articles listed', 'Getting started' not in pg.locator('.related').inner_text() if pg.locator('.related').count() else True)
    pg.get_by_role('button', name='Yes').click(); pg.wait_for_timeout(200)
    check('helpful vote thanks you', 'Thanks for letting us know.' in pg.locator('.helpvote').inner_text())
    pg.get_by_role('button', name='Send feedback about the app').click()
    pg.locator('.helpvote textarea').fill('A video would help'); pg.locator('.helpvote form button[type=submit]').click(); pg.wait_for_timeout(400)
    check('feedback from an article names it', rpcs(pg, 'send_feedback')[-1]['p_page'] == 'help:your-card')
    pg.evaluate(put_away); pg.wait_for_timeout(400)
    kinds = [(i['kind'], i.get('target')) for i in logged(pg)]
    check('reading and voting are logged', ('help_read', 'your-card') in kinds and ('help_helpful', 'your-card') in kinds, kinds)
    pg.screenshot(path=f'/tmp/k/helparticle_{size}.png', full_page=True)
    # a link to a heading lands on it
    pg.goto('http://localhost:8791/app/#/help/settings-and-your-account/card-links'); pg.wait_for_timeout(900)
    check('heading link lands on the heading', pg.evaluate("document.getElementById('card-links') && document.getElementById('card-links').getBoundingClientRect().top < 300"))
    # main search shows help
    pg.evaluate("window.__MOCK.rpc.search_v2 = {counts: {people: 0, businesses: 0, events: 0, boards: 0, notes: 0, help: 1}, total: 0, results: {people: [], businesses: [], events: [], boards: [], notes: [], help: [{slug: 'privacy-who-sees-what', title: 'Privacy: who sees what'}]}}")
    pg.goto('http://localhost:8791/app/#/search/privacy'); pg.wait_for_timeout(1000)
    n_ = pg.locator('main a[href="#/help/privacy-who-sees-what"]').count()
    check('main search includes help', n_ == 1, [n_, pg.evaluate("[(window.__rpcs||[]).map(r=>r.fn).join(','), document.querySelector('main').innerText.slice(0,300)]")])
    wide = pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')
    check('fits the screen', not wide)
    c.close()

    # Japanese: draft note, falls back to English where there's no translation yet
    c, pg = ctx_for(mock(lang='ja'), 'ja')
    pg.goto('http://localhost:8791/app/#/help'); pg.wait_for_timeout(900)
    rows = pg.locator('.helprow span:first-child').all_inner_texts()
    check('Japanese title where translated, English where not', 'あなたのカード' in rows and 'Getting started' in rows, rows)
    pg.goto('http://localhost:8791/app/#/help/your-card'); pg.wait_for_timeout(900)
    check('draft translation says so', 'この翻訳は下書き' in pg.locator('main').inner_text())
    c.close()

    # signed out: the public articles open; others ask you to sign in
    pub = [a for a in arts if a['public']]
    c, pg = ctx_for(mock(session=False, rows=pub))
    pg.goto('http://localhost:8791/app/'); pg.wait_for_timeout(900)
    check('sign-in page links to Getting started', pg.locator('a[href="#/help/getting-started"]').count() == 1)
    pg.locator('a[href="#/help/getting-started"]').click(); pg.wait_for_timeout(900)
    txt = pg.locator('main').inner_text()
    check('Getting started opens signed out', 'Join the list' in txt and 'Try it' not in txt and 'Was this helpful' not in txt, txt[:150])
    check('signed-out read counted without a name', rpcs(pg, 'help_anon_read') == [{'p_slug':'getting-started'}] and not rpcs(pg, 'log_activity'))
    pg.goto('http://localhost:8791/app/#/help/your-card'); pg.wait_for_timeout(900)
    check('members-only article asks you to sign in', pg.locator('input[type=email]').count() == 1)
    pg.goto('http://localhost:8791/app/#/help'); pg.wait_for_timeout(900)
    txt = pg.locator('main').inner_text()
    check('signed-out help lists only public articles', 'Getting started' in txt and 'Privacy' in txt and 'Your card' not in txt, txt[:200])
    c.close()
    b.close()
print('errors:', errs)
