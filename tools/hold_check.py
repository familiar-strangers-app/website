# New-look 58 part 4: an account on hold. Uses ui_check's mock; the stub's S.onHold, S.cardHeld and S.heldMembers say who is.
#  - the one page someone on hold sees, whatever the address; deleting from it, keeping it, and the only admin's pop-up
#  - an open app turns to it on the first answer that says so, and is never signed out; off hold, the next load is the app
#  - slow, stalled, failed, refused and doubled presses; a database with none of these calls; someone not let in yet
#  - a hold kept after the account is deleted: off, nothing promises it; on, every number of months is the setting's; and
#    the page of someone who joined with that email, with the day it ends
#  - a card on hold, signed out and in; the same box on the page of someone you have nothing to do with; a failed
#    connection and a dead link still say what they say
# python3 tools/hold_check.py [width]     SHOTS=<folder> keeps a picture of each state
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, sys, copy
from datetime import datetime, timedelta
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
SIZE = 'phone' if PHONE else 'desktop'
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:500]))
    if not ok: errs.append(f'{W}: ' + name)
CODE = '00000000-0000-4000-8000-00000000c0de'
KIT = '00000000-0000-4000-8000-0000000000a1'
now = datetime.now().astimezone()
def on(days): d = now + timedelta(days=days); return f'{d.day} {d.strftime("%B %Y")}'
iso = lambda d: d.isoformat()
CARD = {'handle': 'kit', 'first_name': 'Kit', 'last_name': 'Marlow', 'channels': {}, 'linkedin': None}
kit = {'id': KIT, 'handle': 'kit', 'first_name': 'Kit', 'last_name': 'Marlow', 'about': {}, 'locale': 'en', 'interests': [], 'listed': True, 'find_level': 'members'}
def mock(held=False, deleting=None, lang='en', rpc=None, **kw):
    m = copy.deepcopy(base); m['rpc'].update({'my_delete_check': {'only_admin': [], 'events_lost': 0}, 'public_card': CARD}); m['rpc'].update(rpc or {})
    m['rpc'].setdefault('am_i_approved', True)
    if held: m['onHold'] = {'deleting_at': iso(deleting) if deleting else None}
    for p in m['tables'].get('profiles', []): p['locale'] = lang
    m['tables']['profiles'].append(copy.deepcopy(kit)); m.update(kw)
    if m.get('heldMembers'): m['names'] = [copy.deepcopy(kit)]   # member_names still gives a name and a picture
    return m
FAST = 'window.__dbTiming = { tries: 2, limitMs: 500, pauseMs: 50 };'
HOLD = 'main .holdcard'
def open_page(b, m, hsh='#/profile', init='', wait=HOLD, page=None, settle=250):
    ctx = b.new_context(viewport={'width': W, 'height': 844 if PHONE else 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.set_default_timeout(8000); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/' + (page or hsh))
    if wait: pg.wait_for_selector(wait)
    pg.wait_for_timeout(settle)
    return ctx, pg, pe
def shot(pg, name):
    if os.environ.get('SHOTS'): pg.wait_for_timeout(150); pg.screenshot(path=os.path.join(os.environ['SHOTS'], name + '.png'))
def closes(pg, name, pe, ctx): check(name + ': no page errors', not pe, pe); ctx.close()
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
words = lambda pg, sel: ' '.join(pg.locator(sel).first.inner_text().split())
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
btn = lambda pg, w, sel=HOLD: pg.locator(f'{sel} button', has_text=w)
focused = lambda pg: pg.evaluate("document.activeElement.className + '|' + document.activeElement.textContent")
signed_in = lambda pg: pg.evaluate('!!window.__MOCK.session')
DLG = 'dialog.holddlg'
TOP = 'Your account is on hold You can’t use Familiar Strangers for now.'
WHY = 'We’ve emailed you about why. Reply to that, or write to us, and we will take your response into consideration. Write to us Sign out'
PAGE = f'{TOP} Nothing’s been deleted. {WHY} Delete my account'
GOING = lambda d: f'{TOP} {WHY} Your account will be deleted on {d} Changed your mind? You can keep it until then. It’ll still be on hold. Keep my account'
BOX = 'This card isn’t available right now You haven’t done anything wrong. Try the link again another time. Go to Familiar Strangers'

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The page, whatever the address
    ctx, pg, pe = open_page(b, mock(held=True))
    check('the page, as drawn', words(pg, HOLD) == PAGE, words(pg, HOLD)); shot(pg, 'Accthold_' + SIZE)
    check('only the logo and the language above it', pg.locator('header a, header button').count() == 1 and pg.locator('header select').count() == 1 and pg.locator('#side, .mbar').count() == 0, pg.locator('body').inner_html()[:400])
    at = pg.evaluate("(r => [Math.round(r.left), Math.round(r.width)])(document.querySelector('main .holdcard').getBoundingClientRect())")
    check('where it’s drawn', at == ([16, 358] if PHONE else [340, 600]), at)
    check('Write to us writes to support', pg.locator(HOLD + ' a').get_attribute('href') == 'mailto:support@familiarstrangers.org')
    hs = pg.evaluate("[...document.querySelectorAll('main .holdcard a, main .holdcard button')].map(e => Math.round(e.getBoundingClientRect().height))")
    check('44px to press on each', all(h >= 43 for h in hs), hs)
    check('nothing sideways', nowide(pg))
    asked = len(pg.evaluate('window.__rpcs'))
    for h in ('#/settings', '#/m/kit', '#/admin', '#/event/' + CODE, '#/nowhere'):
        pg.evaluate('h => { location.hash = h; }', h); pg.wait_for_timeout(250)
        check('the same page at ' + h.split('/' + CODE)[0], words(pg, HOLD) == PAGE and signed_in(pg), words(pg, 'main'))
    check('and nothing more is asked for', len(pg.evaluate('window.__rpcs')) == asked, pg.evaluate('window.__rpcs').__str__()[-300:])
    pg.locator('header select').select_option('ja'); pg.wait_for_timeout(400)
    check('its language can be changed', 'アカウントは一時停止中です' in words(pg, HOLD), words(pg, HOLD))
    check('Sign out is there to press', btn(pg, 'ログアウト').is_enabled()); btn(pg, 'ログアウト').click()
    pg.evaluate("window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"); pg.wait_for_timeout(500)   # what the stub's sign-out leaves to the test
    check('signed out: the sign-in page, not this one', pg.locator(HOLD).count() == 0 and pg.locator('main input[type=email]').count() == 1, words(pg, 'main'))
    pg.evaluate("delete window.__MOCK.onHold; window.__MOCK.session = " + json.dumps(base['session']) + "; window.__authCb('SIGNED_IN', window.__MOCK.session);"); pg.wait_for_timeout(900)
    check('whoever signs in next, not on hold, gets the app', pg.locator(HOLD).count() == 0 and pg.locator('#side').count() == 1, words(pg, 'body')[:200])
    pg.evaluate("window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"); pg.wait_for_timeout(400)
    pg.evaluate("window.__MOCK.onHold = { deleting_at: null }; window.__MOCK.session = " + json.dumps(base['session']) + "; window.__authCb('SIGNED_IN', window.__MOCK.session);"); pg.wait_for_timeout(900)
    check('signing in on hold gets the page', pg.locator(HOLD).count() == 1 and signed_in(pg), words(pg, 'body')[:200]); closes(pg, 'the page', pe, ctx)

    # 2. Deleting from it, and keeping it
    ctx, pg, pe = open_page(b, mock(held=True))
    btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG)
    check('it asks first, as drawn', words(pg, DLG) == f'Delete your account? It’ll be deleted on {on(30)}. You can sign in and keep it until then. Cancel Delete my account', words(pg, DLG))
    d = pg.evaluate("(e => { const r = e.getBoundingClientRect(); return [Math.round(r.left), Math.round(r.top), Math.round(r.width)]; })(document.querySelector('dialog.holddlg'))")
    check('where the pop-up is drawn', d == ([16, 90, 358] if PHONE else [380, 110, 520]), d); shot(pg, 'Accthold_' + ('phonedelete' if PHONE else 'desktop-delete'))
    check('red, and nothing pink', pg.locator(DLG + ' .btn.danger').count() == 1 and pg.locator(DLG + ' .btn:not(.ghost):not(.danger)').count() == 0, pg.locator(DLG).inner_html())
    btn(pg, 'Cancel', DLG).click(); pg.wait_for_timeout(200)
    check('Cancel changes nothing', words(pg, HOLD) == PAGE and not rpcs(pg, 'set_account_deleting') and 'holddel' in focused(pg), focused(pg))
    btn(pg, 'Delete my account').dblclick(); pg.wait_for_timeout(400)
    check('two quick presses open one', pg.locator(DLG).count() == 1)
    btn(pg, 'Delete my account', DLG).dblclick(); pg.wait_for_selector('.holdgoing'); pg.wait_for_timeout(300)
    check('two quick presses ask once', rpcs(pg, 'set_account_deleting') == [{'p_on': True}], rpcs(pg, 'set_account_deleting'))
    check('it says when, as drawn', words(pg, HOLD) == GOING(on(30)) and pg.locator(DLG).count() == 0, words(pg, HOLD)); shot(pg, 'Accthold_' + SIZE + 'deleting')
    check('the focus goes to it', 'holdgoing' in focused(pg), focused(pg))
    btn(pg, 'Keep my account').click(); pg.wait_for_timeout(400)
    check('Keep my account keeps it, asked once, still on hold', words(pg, HOLD) == PAGE and rpcs(pg, 'set_account_deleting') == [{'p_on': True}, {'p_on': False}] and 'holddel' in focused(pg), [rpcs(pg, 'set_account_deleting'), focused(pg)])
    closes(pg, 'deleting', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True, deleting=now - timedelta(days=10)))
    check('a deletion that had started keeps its date', words(pg, HOLD) == GOING(on(20)), words(pg, HOLD)); closes(pg, 'already deleting', pe, ctx)

    # 3. The only admin of a business
    for n, names, title, body in ((1, ['Box Brats'], 'Box Brats needs an owner first', 'You own it, so your account can’t be deleted yet. You can’t hand it over or close it while you’re on hold.'),
            (2, ['Box Brats', 'Koze Music'], 'Box Brats and Koze Music need an owner first', 'You own them, so your account can’t be deleted yet. You can’t hand them over or close them while you’re on hold.'),
            (3, ['Box Brats', 'Koze Music', 'Loop Sync'], '3 businesses need an owner first', 'You own Box Brats, Koze Music and Loop Sync, so your account can’t be deleted yet. You can’t hand them over or close them while you’re on hold.')):
        ctx, pg, pe = open_page(b, mock(held=True, rpc={'my_delete_check': {'only_admin': [{'name': x, 'handle': None} for x in names], 'events_lost': 0}}))
        btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG)
        check(f'{n} with no other admin: as drawn', words(pg, DLG) == f'{title} {body} Write to us and we’ll sort it out. Not now Write to us', words(pg, DLG)); shot(pg, f'Accthold_{SIZE}owner' + ('' if n == 1 else 'two' if n == 2 else 'more'))
        btn(pg, 'Not now', DLG).click(); pg.wait_for_timeout(200)
        check(f'{n}: Not now closes it, nothing asked', pg.locator(DLG).count() == 0 and not rpcs(pg, 'set_account_deleting') and 'holddel' in focused(pg), focused(pg)); closes(pg, f'{n} businesses', pe, ctx)

    # 4. Presses that don't get through
    ctx, pg, pe = open_page(b, mock(held=True), init=FAST)
    pg.evaluate("window.__rpcHang = { my_delete_check: true }"); btn(pg, 'Delete my account').click(); pg.wait_for_selector(HOLD + ' [role=alert]:not([hidden])')
    check('what would stop it can’t be read: says so and goes no further', 'That didn’t work. Your account isn’t being deleted.' in words(pg, HOLD) and pg.locator(DLG).count() == 0, words(pg, HOLD)); shot(pg, 'Accthold_' + SIZE + '_notchecked')
    pg.evaluate("window.__rpcHang = { set_account_deleting: true }"); btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG); btn(pg, 'Delete my account', DLG).click()
    pg.locator(DLG, has_text='We don’t know').wait_for()
    check('no answer to Delete: says so, still there to press', pg.locator(DLG).count() == 1, words(pg, DLG)); shot(pg, 'Accthold_' + SIZE + 'delete_noanswer')
    pg.evaluate("window.__rpcHang = null"); btn(pg, 'Delete my account', DLG).click(); pg.wait_for_selector('.holdgoing')
    check('pressing again works', words(pg, HOLD) == GOING(on(30)), words(pg, HOLD))
    pg.evaluate("window.__rpcHang = { set_account_deleting: true }"); btn(pg, 'Keep my account').click(); pg.wait_for_selector(HOLD + ' [role=alert]:not([hidden])')
    check('no answer to Keep: says it may still be deleted', 'Your account may still be deleted.' in words(pg, HOLD) and btn(pg, 'Keep my account').count() == 1, words(pg, HOLD)); shot(pg, 'Accthold_' + SIZE + 'deleting_noanswer')
    pg.evaluate("window.__MOCK.onHold.deleting_at = null"); btn(pg, 'Keep my account').click(); pg.wait_for_selector('.holddel')
    check('no answer, but it had been saved: shows what’s so', words(pg, HOLD) == PAGE, words(pg, HOLD)); closes(pg, 'no answer', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True), init="window.__rpcError = { set_account_deleting: { code: 'P0001', message: 'no', status: 400 } };")
    btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG); btn(pg, 'Delete my account', DLG).click(); pg.wait_for_timeout(400)
    check('refused: says so, asked once', pg.locator(DLG + ' [role=alert], ' + DLG + ' .error, ' + DLG + ' .warn').count() >= 1 and len(rpcs(pg, 'set_account_deleting')) == 1, words(pg, DLG)); closes(pg, 'refused', pe, ctx)

    # 5. An app that's open when it happens, and one that opens while the first answers are slow
    ctx, pg, pe = open_page(b, mock(), '#/settings', wait='main section')
    check('not on hold: the app as it is', pg.locator(HOLD).count() == 0)
    pg.evaluate("window.__MOCK.onHold = { deleting_at: null }"); pg.evaluate("location.hash = '#/m/kit'"); pg.wait_for_selector(HOLD); pg.wait_for_timeout(300)
    check('an open app turns to it on the next answer, still signed in', words(pg, HOLD) == PAGE and signed_in(pg) and pg.locator('dialog[open]').count() == 0 and pg.locator('#side').count() == 0, words(pg, 'body')[:300])
    pg.evaluate("delete window.__MOCK.onHold"); pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(300)
    check('it stays until the next load', pg.locator(HOLD).count() == 1); pg.reload(); pg.wait_for_selector('main section'); pg.wait_for_timeout(400)
    check('off hold, the next load is the app', pg.locator(HOLD).count() == 0 and signed_in(pg)); closes(pg, 'an open app', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True), init=FAST + "window.__rpcHang = { my_hold: true };", wait='main .card')
    check('on hold but the date can’t be read: today’s card with Try again, no loop', pg.locator('main button').count() == 1 and signed_in(pg) and pg.locator(HOLD).count() == 0, words(pg, 'main')); shot(pg, 'Accthold_' + SIZE + '_notread'); closes(pg, 'not read', pe, ctx)
    ctx, pg, pe = open_page(b, mock(), '#/profile', init=FAST + "window.__rpcHang = { my_hold: true };", wait='main section')
    check('the call never answers: the app goes on', pg.locator(HOLD).count() == 0 and signed_in(pg)); closes(pg, 'my_hold stalled', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True, rpc={'am_i_approved': False}), wait='main section, main .card')
    check('not let in yet comes first', pg.locator(HOLD).count() == 0 and pg.locator('main').inner_text().strip() != '', words(pg, 'main')); shot(pg, 'Waiting_' + SIZE + '_onhold'); closes(pg, 'waiting', pe, ctx)

    # 6. A database with none of these calls
    ctx, pg, pe = open_page(b, mock(noHolds=True, heldMembers=[KIT], onHold={'deleting_at': None}), '#/profile', wait='main section')
    check('no such calls: the app as it is', pg.locator(HOLD).count() == 0 and pg.locator('dialog[open]').count() == 0, words(pg, 'main')[:200])
    pg.evaluate("location.hash = '#/m/nobody-here'"); pg.wait_for_timeout(700)
    check('no such calls: a page that isn’t there says what it did', pg.locator('main .card').count() == 1 and pg.locator(HOLD).count() == 0, words(pg, 'main')); closes(pg, 'an older database', pe, ctx)

    # 7. A card on hold
    LINK = f'card.html?h=kit&k={CODE}'
    m = mock(cardHeld=True); m['session'] = None
    ctx, pg, pe = open_page(b, m, page=LINK)
    check('signed out: the page, as drawn', words(pg, 'main') == BOX and 'Kit' not in pg.locator('body').inner_text(), words(pg, 'main')); shot(pg, 'Cardhold_' + SIZE)
    check('its button goes to the app', pg.locator(HOLD + ' a').get_attribute('href') == './' and nowide(pg)); closes(pg, 'a card, signed out', pe, ctx)
    ctx, pg, pe = open_page(b, m, page=LINK, init=FAST + "window.__rpcHang = { open_card: true };", wait='main p', settle=2500)
    check('a failed connection never shows it', pg.locator(HOLD).count() == 0 and pg.locator('main button').count() >= 1, words(pg, 'main')); closes(pg, 'a card, no connection', pe, ctx)
    m = mock(rpc={'public_card': None}); m['session'] = None
    ctx, pg, pe = open_page(b, m, page=LINK, wait='main p', settle=800)
    en = json.load(open('docs/app/i18n/en.json'))
    check('a dead link still says so', en['public.not_found'] in words(pg, 'main') and pg.locator(HOLD).count() == 0, words(pg, 'main')); closes(pg, 'a dead link', pe, ctx)
    ctx, pg, pe = open_page(b, mock(cardHeld=True), f'#/scan/kit/{CODE}')
    check('signed in: the same box', words(pg, HOLD) == BOX and pg.locator(HOLD + ' a').get_attribute('href') in ('#/profile', './'), words(pg, 'main')); shot(pg, 'Cardhold_' + SIZE + '_signedin'); closes(pg, 'a card, signed in', pe, ctx)
    ctx, pg, pe = open_page(b, mock(), f'#/scan/kit/{CODE}', wait='main .scancard button', settle=500)
    pg.evaluate("window.__MOCK.cardHeld = true"); pg.locator('main .scancard button', has_text='Connect').first.click(); pg.wait_for_selector(HOLD)
    check('a card left open: the press turns it to the box', words(pg, HOLD) == BOX, words(pg, 'main')); closes(pg, 'a card left open', pe, ctx)

    # 8. Their page, for a member
    for h in ('#/m/kit', '#/m/' + KIT):
        ctx, pg, pe = open_page(b, mock(heldMembers=[KIT]), h)
        check(f'{"by id" if KIT in h else "by handle"}: the same box in the app', words(pg, HOLD) == BOX and 'Marlow' not in words(pg, 'main'), words(pg, 'main'))
        if KIT not in h: shot(pg, 'Cardhold_' + SIZE + '_inapp')
        closes(pg, h[:7], pe, ctx)
    me = base['session']['user']['id']
    T = {'connected': {'connections': [{'id': 'c9', 'requester': me, 'addressee': KIT, 'status': 'accepted', 'created_at': iso(now)}]},
         'saved': {'saved_contacts': [{'id': 's9', 'owner': me, 'member': KIT, 'created_at': iso(now), 'removed_at': None}]}}
    for who, extra in T.items():
        m = mock(heldMembers=[KIT])
        for k, v in extra.items(): m['tables'][k] = m['tables'].get(k, []) + v
        ctx, pg, pe = open_page(b, m, '#/m/' + KIT, wait='main section', settle=700)
        check(who + ': their page stays as it was', pg.locator(HOLD).count() == 0 and 'Kit Marlow' in words(pg, 'main'), words(pg, 'main')); shot(pg, f'Person_{SIZE}_{who}_asnow'); closes(pg, who, pe, ctx)
    for why, init in (('no answer', FAST + "window.__rpcHang = { member_unavailable: true };"), ('refused', "window.__rpcError = { member_unavailable: { code: 'P0001', message: 'no', status: 400 } };")):
        ctx, pg, pe = open_page(b, mock(heldMembers=[KIT]), '#/m/' + KIT, init=init, wait='main section, main .card', settle=1500)
        check(why + ': the page stays as it was', pg.locator(HOLD).count() == 0 and 'Kit Marlow' in words(pg, 'main'), words(pg, 'main')); closes(pg, why, pe, ctx)
    ctx, pg, pe = open_page(b, mock(), '#/m/kit', wait='main section', settle=600)
    check('a page that opens asks nothing about holds', rpcs(pg, 'member_unavailable') == [] and 'Kit Marlow' in words(pg, 'main'), rpcs(pg, 'member_unavailable')); closes(pg, 'not on hold', pe, ctx)

    # 9. The other two languages
    for lang in ('ja', 'es-419'):
        ctx, pg, pe = open_page(b, mock(held=True, deleting=now, lang=lang, locale=lang), init=f"localStorage.setItem('fs_locale', '{lang}');")
        pg.locator('header select').select_option(lang); pg.wait_for_timeout(400)
        t = words(pg, HOLD); check(lang + ': the page in its words', 'hold.' not in t and '{' not in t and 'account' not in t and nowide(pg), t); shot(pg, f'Accthold_{SIZE}deleting-{lang}'); closes(pg, lang, pe, ctx)

    # 10. An answer that comes late goes to the hold page that is up, and it shows what is so
    SLOW = "window.__rpcSlow = { set_account_deleting: 1500 }"
    KEEP = {'en': 'Keep my account', 'es': json.load(open('docs/app/i18n/es-419.json'))['settings.keep']}
    es = json.load(open('docs/app/i18n/es-419.json'))
    ctx, pg, pe = open_page(b, mock(held=True, deleting=now)); pg.evaluate(SLOW)
    btn(pg, KEEP['en']).click(); pg.wait_for_timeout(200); pg.locator('header select').select_option('es-419'); pg.wait_for_timeout(2300)
    check('late: Keep, then another language: shows it’s kept', pg.locator('.holdgoing').count() == 0 and pg.locator('.holddel').count() == 1 and es['hold.cant_use_kept'] in words(pg, HOLD), words(pg, HOLD)); closes(pg, 'late keep', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True)); pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(300); pg.evaluate(SLOW)
    btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG); btn(pg, 'Delete my account', DLG).click(); pg.wait_for_timeout(200); pg.go_back(); pg.wait_for_timeout(2300)
    check('late: Delete, then Back: shows when it goes', words(pg, HOLD) == GOING(on(30)) and pg.locator(DLG).count() == 0, words(pg, HOLD)); closes(pg, 'late delete', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True, deleting=now), init=FAST); pg.evaluate("window.__rpcHang = { set_account_deleting: true }")
    btn(pg, KEEP['en']).click(); pg.wait_for_timeout(200); pg.locator('header select').select_option('es-419'); pg.wait_for_timeout(2500)
    check('late: no answer to Keep: the page that is up says so', es['hold.not_kept'] in words(pg, HOLD) and pg.locator('.holdgoing').count() == 1, words(pg, HOLD)); closes(pg, 'late no answer', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True)); pg.evaluate("window.__rpcSlow = { my_delete_check: 900 }"); btn(pg, 'Delete my account').click(); pg.evaluate("location.hash = '#/x'"); pg.wait_for_timeout(200); btn(pg, 'Delete my account').click(); pg.wait_for_timeout(1600)
    check('late: the question opens once, on the page that is up', pg.locator(DLG).count() == 1, pg.locator(DLG).count()); closes(pg, 'late question', pe, ctx)

    # and pressed again meanwhile: an old look at how it stands never beats a newer press
    ctx, pg, pe = open_page(b, mock(held=True, deleting=now)); pg.evaluate("window.__rpcSlow = { set_account_deleting: 1000 }")
    btn(pg, KEEP['en']).click(); pg.wait_for_timeout(100); pg.locator('header select').select_option('es-419'); pg.wait_for_timeout(250); pg.evaluate("window.__rpcSlow = { my_hold: 2500 }")
    btn(pg, KEEP['es']).click(); pg.wait_for_selector('.holddel'); pg.wait_for_timeout(1100); pg.locator('.holddel').click(); pg.wait_for_selector(DLG); pg.locator(DLG + ' button[type=submit]').click(); pg.wait_for_timeout(400)
    first = pg.locator('.holdgoing').count(); pg.wait_for_timeout(3000)
    check('late: Keep twice, then Delete: still shows it’s going', first == 1 and pg.locator('.holdgoing').count() == 1, [first, words(pg, HOLD)]); closes(pg, 'late look', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True, deleting=now), init=FAST); pg.evaluate("window.__rpcHang = { set_account_deleting: true }"); btn(pg, KEEP['en']).click(); pg.wait_for_timeout(900)
    pg.evaluate("window.__rpcSlow = { my_hold: 450 }"); pg.locator('header select').select_option('es-419'); pg.wait_for_timeout(250); pg.evaluate("window.__rpcHang = {}"); btn(pg, KEEP['es']).click(); pg.wait_for_timeout(2500)
    check('late: Keep lost, then kept: says only that it’s kept', pg.locator('.holddel').count() == 1 and es['hold.not_kept'] not in words(pg, HOLD), words(pg, HOLD)); closes(pg, 'late lost', pe, ctx)

    # 11. The database says no: it didn't work, and it isn't the connection
    NO = 'That didn’t work. Try again in a moment.'
    REF = lambda fn: "window.__rpcError = { %s: { code: 'P0001', message: 'no', status: 400 } };" % fn
    ctx, pg, pe = open_page(b, mock(held=True), init=REF('set_account_deleting'))
    btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG); btn(pg, 'Delete my account', DLG).click(); pg.wait_for_timeout(500)
    check('refused, Delete: it didn’t work', NO in words(pg, DLG) and 'don’t know' not in words(pg, DLG), words(pg, DLG)); shot(pg, 'Accthold_' + SIZE + 'delete_refused'); closes(pg, 'refused delete', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True, deleting=now), init=REF('set_account_deleting')); btn(pg, KEEP['en']).click(); pg.wait_for_timeout(500)
    check('refused, Keep: it didn’t work', NO in words(pg, HOLD) and 'don’t know' not in words(pg, HOLD), words(pg, HOLD)); closes(pg, 'refused keep', pe, ctx)
    ctx, pg, pe = open_page(b, mock(held=True), init=REF('my_delete_check')); btn(pg, 'Delete my account').click(); pg.wait_for_timeout(500)
    check('refused, what would stop it: it didn’t work', NO in words(pg, HOLD), words(pg, HOLD)); closes(pg, 'refused check', pe, ctx)

    # 12. An open app that turns to it: the focus on its heading, and the title; both go when they sign out
    ctx, pg, pe = open_page(b, mock(), '#/settings', wait='main section'); was = pg.title()
    pg.evaluate("window.__MOCK.onHold = { deleting_at: null }; location.hash = '#/contacts'"); pg.wait_for_selector(HOLD); pg.wait_for_timeout(300)
    check('turned: the heading has the focus, and the title says it', pg.evaluate("document.activeElement.tagName + document.activeElement.textContent") == 'H1Your account is on hold' and pg.title() == 'Your account is on hold · Familiar Strangers', [pg.title(), focused(pg)[:80]])
    pg.evaluate("window.__MOCK.session = null; window.__authCb('SIGNED_OUT', null);"); pg.wait_for_timeout(400)
    check('signed out: the title is the app’s again', pg.title() == was, pg.title()); closes(pg, 'turned', pe, ctx)

    # 13. A page that isn't there, while whether it's on hold isn't answered: one try, then what it said before
    ctx, pg, pe = open_page(b, mock(), '#/profile', wait='main section'); pg.evaluate("window.__rpcHang = { member_unavailable: true }; window.__t0 = performance.now(); location.hash = '#/m/nobody-here'")
    pg.locator('main', has_text=en['member.not_found']).wait_for(); took = pg.evaluate('performance.now() - window.__t0')
    check('no answer about a hold: not found within 3 seconds or so, asked once', took < 4000 and len(rpcs(pg, 'member_unavailable')) == 1, [took, len(rpcs(pg, 'member_unavailable'))]); closes(pg, 'not found', pe, ctx)

    # 14. The sizes drawn
    ctx, pg, pe = open_page(b, mock(held=True))
    got = pg.evaluate("(() => { const s = q => getComputedStyle(document.querySelector(q)); const p = [...document.querySelectorAll('main .holdcard > p')].map(e => e.getBoundingClientRect()); return [s('main .holdcard h1').fontSize, Math.round(p[1].top - p[0].bottom)]; })()")
    check('the heading and the gap at their drawn sizes', got == ['28px' if PHONE else '32px', 8], got)
    btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG); sh = pg.evaluate("getComputedStyle(document.querySelector('dialog.holddlg')).boxShadow")
    check('the pop-up’s shadow', sh == 'rgba(17, 17, 17, 0.35) 6px 6px 0px 0px', sh); closes(pg, 'sizes', pe, ctx)

    # 15. The hold kept after the account is deleted (kept_months), and joined again with that email (until)
    ASKS = lambda more: f'Delete your account? It’ll be deleted on {on(30)}. You can sign in and keep it until then. {more}Cancel Delete my account'
    LASTS = lambda n: f'The hold lasts for {n} after it’s deleted. If you join again in that time, your new account will be on hold too. So we can do that, we keep your email, the reports about you, and when and why you were put on hold. Only the people who run Familiar Strangers can see it, and we delete it after the {n}. '
    held_ = lambda lang='en', **kw: dict(mock(lang=lang), onHold=dict({'deleting_at': None}, **kw))
    for months, more in ((None, ''), (12, LASTS('12 months')), (6, LASTS('6 months')), (1, LASTS('1 month'))):
        ctx, pg, pe = open_page(b, held_(kept_months=months)); check(f'kept {months}: the page itself is as it was', words(pg, HOLD) == PAGE, words(pg, HOLD))
        btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG)
        check(f'kept {months}: the pop-up says what’s so', words(pg, DLG) == ASKS(more), words(pg, DLG))
        if months: check(f'kept {months}: it fits, the last line small, red and nothing pink', nowide(pg) and pg.locator(DLG + ' p.hint:not(.warn)').count() == 1 and pg.locator(DLG + ' .btn.danger').count() == 1 and pg.locator(DLG + ' .btn.pink').count() == 0 and pg.evaluate("(r => r.bottom <= innerHeight)(document.querySelector('dialog.holddlg').getBoundingClientRect())")); shot(pg, f'Accthold_{SIZE}delete_kept{months}')
        btn(pg, 'Delete my account', DLG).click(); pg.wait_for_selector('.holdgoing')
        check(f'kept {months}: deleting, as drawn', words(pg, HOLD) == GOING(on(30)) and rpcs(pg, 'set_account_deleting') == [{'p_on': True}], words(pg, HOLD)); closes(pg, f'kept {months}', pe, ctx)
    END = on(300)
    AGAIN = f'{TOP} There’s a hold on this email until {END}. If you think that’s a mistake, or want to talk about it, write to us and we will take your response into consideration. Write to us Sign out '
    ctx, pg, pe = open_page(b, held_(until=iso(now + timedelta(days=300))))
    check('joined again: as drawn, with the day in bold, and no word of an email or why', words(pg, HOLD) == AGAIN + 'Delete my account' and pg.locator(HOLD + ' p strong').inner_text() == END, words(pg, HOLD)); shot(pg, 'Accthold_' + SIZE + 'again')
    btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG)
    check('joined again: the pop-up says the day doesn’t move', words(pg, DLG) == ASKS(f'The hold on this email still ends on {END}. Deleting the account doesn’t change that. '), words(pg, DLG)); shot(pg, 'Accthold_' + SIZE + 'again-delete')
    btn(pg, 'Delete my account', DLG).click(); pg.wait_for_selector('.holdgoing')
    check('joined again, deleting: the same words above it', words(pg, HOLD) == AGAIN + f'Your account will be deleted on {on(30)} Changed your mind? You can keep it until then. It’ll still be on hold. Keep my account', words(pg, HOLD)); shot(pg, 'Accthold_' + SIZE + 'again-deleting')
    btn(pg, 'Keep my account').click(); pg.wait_for_selector('.holddel'); check('joined again, kept: as it was', words(pg, HOLD) == AGAIN + 'Delete my account', words(pg, HOLD)); closes(pg, 'joined again', pe, ctx)
    ctx, pg, pe = open_page(b, held_(until=iso(now + timedelta(days=300))), init=FAST); pg.evaluate("window.__rpcHang = { set_account_deleting: true }"); btn(pg, 'Delete my account').click(); pg.wait_for_selector(DLG); btn(pg, 'Delete my account', DLG).click()
    pg.locator(DLG, has_text='We don’t know').wait_for(); check('joined again, no answer: says so, the day still there', END in words(pg, DLG), words(pg, DLG)); closes(pg, 'joined again, no answer', pe, ctx)
    for lang in ('ja', 'es-419'):
        L = json.load(open(f'docs/app/i18n/{lang}.json'))
        for name, kw, key in (('again', {'until': iso(now + timedelta(days=300))}, 'hold.still_ends'), ('kept', {'kept_months': 7}, 'hold.lasts')):
            ctx, pg, pe = open_page(b, held_(lang, **kw), init=f"localStorage.setItem('fs_locale', '{lang}');")
            pg.locator('header select').select_option(lang); pg.wait_for_timeout(400); shot(pg, f'Accthold_{SIZE}{name}_{lang}'); pg.locator('.holddel').click(); pg.wait_for_selector(DLG); t = words(pg, HOLD) + words(pg, DLG)
            check(f'{lang}, {name}: its words, nothing sideways', L[key].split('{')[0] in t and 'hold.' not in t and '{' not in t and nowide(pg) and (name == 'again' or '7' in t and '12' not in t.replace(str(now.day), '')), t); shot(pg, f'Accthold_{SIZE}{name}-delete_{lang}'); closes(pg, lang, pe, ctx)
    b.close()
print('errors:', errs)
