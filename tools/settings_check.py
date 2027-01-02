# Per-card codes, share tags and the Settings page.
# Each share (show, copy, send, saved QR, print) gets its own tag; Settings makes new codes per card,
# moves privacy out of Edit profile, changes the sign-in email, and hides or deletes the account.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, os, re, sys
from datetime import date
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[],
      'searchable':True,'card_photo':False,'pass_on':False,'deleting_at':None,'avatar_path':None}
koze = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Koze Music','handle':'koze','logo_path':None,'parent_id':None}
w1 = {'id':'00000000-0000-4000-8000-0000000000a1','profile_id':'u1','email':'tim@koze.com','title':'Partner','business_id':koze['id'],'position':0}
def mock(**kw):
    m = {'session':{'user':{'id':'u1','email':'tim@example.com'}},'tables':{'profiles':[dict(me, **kw.get('me', {}))],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],
         'work_emails':[w1],'businesses':[koze],'business_members':[]},'rpc':{'am_i_admin':False,'my_signup':None,
           'my_email_prefs':{'all':True,'invites':True,'news':True,'reminders':True,'snoozed_until':None,'senders':[]}}}
    if 'session' in kw: m['session'] = kw['session']
    if 'fn' in kw: m['fn'] = kw['fn']
    m['rpc'].update(kw.get('rpc', {}))
    return m
# my_business_links(), as the contract gives it. A stray list name rides along on one row: the screen must never show it.
BN, BL, BH, BS, BO = ('00000000-0000-4000-8000-0000000000' + x for x in ('c1', 'c2', 'c3', 'c4', 'c5'))
def biz_links():
    return [
      {'business_id': BH, 'name': 'Halfmoon Records', 'handle': 'halfmoon', 'logo_path': None,
       'links': [{'type': 'guest', 'events': 1, 'last_at': '2026-10-01T20:00:00Z'}, {'type': 'added', 'by_name': None, 'at': '2026-11-20T00:00:00Z', 'how': 'import'}],
       'can_remove': True, 'left': False, 'stopped': False, 'holiday_until': '2027-06-01T09:00:00Z'},
      {'business_id': BL, 'name': 'Loop Sync', 'handle': 'loopsync', 'logo_path': None, 'list': 'VIP list',
       'links': [{'type': 'added', 'by_name': 'Ana Ruiz', 'at': '2026-11-02T00:00:00Z', 'how': 'list'}],
       'can_remove': True, 'left': False, 'stopped': False, 'holiday_until': None},
      {'business_id': BN, 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None,
       'links': [{'type': 'follower', 'since': '2026-09-03T00:00:00Z'}, {'type': 'guest', 'events': 3, 'last_at': '2026-11-01T20:00:00Z'}],
       'can_remove': False, 'left': False, 'stopped': False, 'holiday_until': None},
      {'business_id': BO, 'name': 'Old Label', 'handle': 'oldlabel', 'logo_path': None, 'links': [],
       'can_remove': False, 'left': True, 'stopped': False, 'holiday_until': None},
      {'business_id': BS, 'name': 'Static Sound', 'handle': 'static', 'logo_path': None,
       'links': [{'type': 'guest', 'events': 2, 'last_at': '2026-08-01T20:00:00Z'}],
       'can_remove': False, 'left': False, 'stopped': True, 'holiday_until': None},
      {'business_id': BQ, 'name': 'Quiet Room', 'handle': 'quietroom', 'logo_path': None, 'links': [],
       'can_remove': False, 'left': True, 'stopped': False, 'holiday_until': '2027-05-01T09:00:00Z'}]
BQ = '00000000-0000-4000-8000-0000000000c6'
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)
# the delete pop-up's paragraph and four lines, as drawn (Deleteacct_phone)
DELETE_SAYS = [['Your profile, card, pictures, notes and the contacts you added all go.'],
               ['What you did with other people stays in their history, as “a former member”.', 'A contact you put on a guest list or a business’s list stays there.',
                'People who saved you keep the name they knew you by, and their own notes.', 'If you come back, you start fresh.']]
said = lambda d: [d.locator('p:not(.confirmbox p, .btns p)').filter(has_text=re.compile(r'\S')).all_inner_texts(), d.locator('ul li').all_inner_texts()]
# the text in a pop-up is the app's ink, never the browser's own black: every piece that isn't
not_ink = lambda d: d.evaluate("d => [d, ...d.querySelectorAll('*')].filter(e => !e.closest('svg') && !e.matches('input[type=checkbox],input[type=radio]') && getComputedStyle(e).color === 'rgb(0, 0, 0)').map(e => e.tagName + '.' + e.className)")
PERSONAL = '00000000-0000-4000-8000-00000000000f'
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    def ctx_for(m, lang='en'):
        c = b.new_context(viewport={'width':size,'height':900}, locale=lang)
        c.add_init_script('window.__MOCK=' + json.dumps(m) + ';window.print=()=>{window.__printed=(window.__printed||0)+1};')
        c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
        c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(c,u){window.__qr=u;(window.__qrs=window.__qrs||[]).push(u)}}'))
        c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
        pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.accept())
        return c, pg
    rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
    tag_of = lambda u: (re.search(r'[?&]t=([a-z0-9]+)', u or '') or [None, None])[1]

    # 0. opening the app (no screen in the address) shows the profile and records no share: a share is recorded
    #    only when someone chooses to show the card (Tim, 18 Dec)
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/'); pg.wait_for_timeout(1200)
    check('opening the app shows the profile, with the card one tap away', pg.locator('.showmode').count() == 0 and pg.locator('a[href="#/card"]').count() >= 1)
    check('opening the app records no share', not rpcs(pg, 'record_share'), rpcs(pg, 'record_share'))
    c.close()

    # 1. show-my-card QR (moved off the profile): personal card's own code plus a tag, recorded as a show
    c, pg = ctx_for(mock())
    c.grant_permissions(['clipboard-read', 'clipboard-write'])
    pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(1200)
    qr = pg.evaluate('window.__qr') or ''
    check('profile QR uses the personal card code with a tag', 'k=' + PERSONAL in qr and tag_of(qr) and 'f=' not in qr, qr)
    shares = rpcs(pg, 'record_share')
    check('profile QR share recorded', any(s['p_method'] == 'show' and s['p_tag'] == tag_of(qr) and s['p_card'] == 'card-p' for s in shares), shares)
    check('no old my_card_token call', not rpcs(pg, 'my_card_token'))
    check('your own card page never shows your email (switched off)', 'tim@example.com' not in pg.locator('.showcard').inner_text())
    c.close()
    m2 = mock(); m2['tables']['profile_private'] = [{'id':'u1','channels':{},'card_shows':{'email': True}}]
    c, pg = ctx_for(m2)
    c.grant_permissions(['clipboard-read', 'clipboard-write'])
    pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(1200)
    check('nor when it is on the card: only the lines other people see', 'tim@example.com' not in pg.locator('.showcard').inner_text() and pg.locator('.showcard .cardlines .cardcity').count() == 1, pg.locator('.showcard').inner_text())

    # 2. show view: fresh tag each open; copy, send, save QR and print each get their own
    pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(1000)
    q1 = pg.evaluate('window.__qr'); t1 = tag_of(q1)
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(600)
    pg.goto(BASE + '/app/#/card'); pg.wait_for_timeout(1000)
    t2 = tag_of(pg.evaluate('window.__qr'))
    check('show view gets a fresh tag each time it opens', t1 and t2 and t1 != t2, (t1, t2))
    pg.locator('.linkbox .copy').click(); pg.wait_for_timeout(400)
    copied = pg.evaluate('navigator.clipboard.readText()')
    pg.evaluate('navigator.share = undefined')
    try:
        with pg.expect_download() as dl: pg.get_by_text('Save QR').click()
        d = dl.value; saved = (d.suggested_filename, open(d.path(), 'rb').read(8))
    except Exception as e: saved = (None, str(e)[:80])
    check('Save QR downloads a PNG', saved[0] and saved[0].endswith('.png') and saved[1] == b'\x89PNG\r\n\x1a\n', saved)
    pg.wait_for_timeout(300)
    pg.locator('.acts .act').last.click(); pg.wait_for_timeout(300)
    by = {s['p_method']: s['p_tag'] for s in rpcs(pg, 'record_share')}
    check('copy link carries its own recorded tag', tag_of(copied) and by.get('copy') == tag_of(copied) and tag_of(copied) != t2, (copied, by))
    check('saved QR and print get their own tags', by.get('save_qr') and by.get('print') and len({by.get('save_qr'), by.get('print'), t2}) == 3, by)
    check('print ran', pg.evaluate('window.__printed') == 1)
    # work card: its own code, no face param
    pg.locator('.face', has_text='Koze').click(); pg.wait_for_timeout(700)
    qw = pg.evaluate('window.__qr')
    check('work card uses its own code', 'k=00000000-0000-4000-8000-000000000100' in qw and 'f=' not in qw, qw)
    pg.evaluate("localStorage.removeItem('fs_face')")
    c.close()

    # 3. the name and photo page: no new-code button, no privacy switches, and saving doesn't touch them
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/profile/name'); pg.wait_for_timeout(1000)
    txt = pg.locator('main').inner_text()
    check('Make a new code is gone from Edit profile', 'Make a new code' not in txt)
    check('privacy switches moved out of Edit profile', 'Let other members find me' not in txt)
    pg.locator('input[name=city]').fill('Lima'); pg.keyboard.press('Escape'); pg.locator('form button[type=submit]').last.click(); pg.wait_for_timeout(1000)
    upd = [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles' and w['op'] == 'update']
    check('profile save leaves privacy alone', upd == [{'city': 'Lima', 'city_id': 'city-Lima'}], upd)
    c.close()

    # 4. settings
    c, pg = ctx_for(mock())
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(900)
    if size < 800: pg.locator('.mbar .menu').first.click(); pg.wait_for_timeout(300)
    pg.locator('.side-foot a[href="#/settings"]').click(); pg.wait_for_timeout(1000)
    txt = pg.locator('main').inner_text()
    check('settings opens from the side menu', 'card links' in txt.lower() and 'tim@example.com' in pg.locator('main .settings').inner_text(), txt[:120])
    # the sections, in the drawn order; the intro line is gone (new-look 05)
    heads = [x.strip().lower() for x in pg.locator('main h1, main h2').all_inner_texts()]
    check('settings: the sections in order, no intro line', heads == ['settings', 'account', 'privacy', 'emails', 'sounds', 'card links', 'delete my account'] and 'Who sees what' not in txt, heads)
    profupd = lambda: [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'profiles' and w['op'] == 'update']
    # the two card switches and auto-accept are here and not on the profile
    THREE = ('Accept requests from other members automatically', 'Contacts can pass my card on', 'Photo on my card for non-members')
    sw = lambda name: pg.locator('main label.switchrow', has_text=name)
    check('the three switches are on Settings', [sw(n).count() for n in THREE] == [1, 1, 1], [sw(n).count() for n in THREE])
    for n, col in zip(THREE, ('auto_accept', 'pass_on', 'card_photo')):
        before = len(profupd())
        if sw(n).count(): sw(n).click(); pg.wait_for_timeout(500)
        check(f'{col} saves from Settings, on its own', profupd()[before:] == [{col: True}], profupd())
    # a save that fails puts the switch back
    pg.evaluate('window.__tableFail = { profiles: 1 }')
    if sw(THREE[0]).count(): sw(THREE[0]).click(); pg.wait_for_timeout(500)
    NOT_SAVED = 'That didn’t save. Check your connection and try again.'
    # the words under a row, read out and tied to the switch or choice they're about; and no other message for it
    note = lambda row: row.locator('xpath=following-sibling::*[1][contains(@class, "notsaved")]')
    not_saved_note = lambda row, box: (note(row).count() == 1 and note(row).inner_text() == NOT_SAVED and note(row).get_attribute('role') == 'alert'
                             and box.get_attribute('aria-describedby') == note(row).get_attribute('id') and pg.locator('.flash.bad').count() == 0)
    check('a switch whose save fails goes back, and says so under it', sw(THREE[0]).count() == 1 and sw(THREE[0]).locator('input').is_checked() and not_saved_note(sw(THREE[0]), sw(THREE[0]).locator('input')), pg.locator('.notsaved').all_inner_texts())
    if sw(THREE[0]).count(): sw(THREE[0]).click(); pg.wait_for_timeout(500)
    check('... and the words go once it saves', note(sw(THREE[0])).count() == 0 and not sw(THREE[0]).locator('input').is_checked())
    # the same for the other switches and choices here: an email kind, all emails, the businesses tick, the language
    pg.evaluate("window.__rpcFailIf = name => ['set_email_kind', 'business_lists_set'].includes(name)")
    for n in ('Event invites', 'All Familiar Strangers emails'):
        sw(n).click(); pg.wait_for_timeout(400)
        check(f'{n}: a failed save goes back and says so', sw(n).locator('input').is_checked() and not_saved_note(sw(n), sw(n).locator('input')), pg.locator('.notsaved').all_inner_texts())
    tick = pg.locator('main .listsettings label.ch'); tick.click(); pg.wait_for_timeout(400)
    check('only the newest “That didn’t save” is up', pg.locator('.notsaved:visible').count() == 1, pg.locator('.notsaved:visible').count())
    check('the businesses tick: a failed save goes back and says so', tick.locator('input').is_checked() and not_saved_note(tick, tick.locator('input')), pg.locator('.notsaved').all_inner_texts())
    pg.evaluate('window.__rpcFailIf = null'); tick.click(); pg.wait_for_timeout(400)
    check('... and saves the next time', not tick.locator('input').is_checked() and note(tick).count() == 0 and rpcs(pg, 'business_lists_set')[-1] == {'p_on': False}, rpcs(pg, 'business_lists_set'))
    pg.locator('main #setlangbtn').click(); pg.wait_for_timeout(200)
    lang, langrow = pg.locator('main select.lang'), pg.locator('main .setrow:has(select.lang)')
    pg.evaluate('window.__tableFail = { profiles: 1 }'); lang.select_option('ja'); pg.wait_for_timeout(600)
    check('the language: a failed save stays in the language it was, and says so', lang.input_value() == 'en' and lang.is_enabled() and pg.locator('main h1').inner_text() == 'Settings' and not_saved_note(langrow, lang), pg.locator('.notsaved').all_inner_texts())
    before = len(profupd()); lang.select_option('ja'); pg.wait_for_timeout(1200)
    check('... and changes the next time, saved once', pg.locator('main h1').inner_text() == '設定' and profupd()[before:] == [{'locale': 'ja'}], profupd()[before:])
    pg.locator('main #setlangbtn').click(); pg.locator('main select.lang').select_option('en'); pg.wait_for_timeout(1200)
    # each of them again, left before its answer comes: a save that failed is said on the page they're on
    ERR = json.load(open('docs/app/i18n/en.json'))['common.error']
    def language(): pg.locator('main #setlangbtn').click(); pg.locator('main select.lang').select_option('ja')
    for what, key, press in (('a switch', 'profiles', lambda: sw(THREE[0]).click()), ('an email kind', 'set_email_kind', lambda: sw('Event invites').click()),
                             ('the businesses tick', 'business_lists_set', lambda: pg.locator('main .listsettings label.ch').click()), ('the language', 'profiles', language)):
        pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(4000)
        pg.evaluate("k => { window.__hold = { [k]: 1 }; if (k === 'profiles') window.__tableFail = { profiles: 1 }; else window.__rpcFailIf = n => n === k; }", key)
        press(); pg.wait_for_timeout(200); pg.evaluate("location.hash = '#/help'"); pg.wait_for_timeout(700)
        n = pg.evaluate('k => window.__release(k)', key); pg.wait_for_timeout(400)
        check(f'{what}, left before the answer: a failed save is said there', n == 1 and pg.locator('.flash.bad').all_inner_texts() == [ERR], (n, pg.locator('.flash').all_inner_texts()))
        pg.evaluate('window.__tableFail = null; window.__rpcFailIf = null')
    # the account was closed meanwhile: the app's own page says so, and no message about the save beside it
    cg, pgg = ctx_for(mock()); pgg.goto(BASE + '/app/#/settings'); pgg.wait_for_timeout(1000)
    pgg.evaluate('window.__MOCK.gone = window.__MOCK.closed = true'); pgg.locator('main label.switchrow', has_text=THREE[0]).click(); pgg.wait_for_timeout(1500)
    check('the account was closed: its own page, and no message about the save as well', pgg.locator('main .settwo').count() == 0 and pgg.locator('.flash').count() == 0 and ERR not in pgg.locator('body').inner_text(), pgg.locator('body').inner_text()[:300]); cg.close()
    pg.goto(BASE + '/app/#/profile'); pg.wait_for_timeout(1000)
    ptxt = pg.locator('main').inner_text()
    check('none of the three switches is on the profile', not any(n in ptxt for n in THREE) and 'Show my photo on my card' not in ptxt and pg.locator('main a[href="#/settings/privacy"]', has_text='Settings › Privacy').count() == 1, ptxt[-500:])
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1000)
    dlg = lambda cls: pg.locator(f'dialog.{cls}[open]')
    wide = lambda: pg.evaluate('document.documentElement.scrollWidth > document.documentElement.clientWidth')
    # language: Change shows today's menu
    langbtn = pg.locator('main .settings #setlangbtn')
    if langbtn.count(): langbtn.click(); pg.wait_for_timeout(200)
    check('language: Change opens the menu', pg.locator('main select.lang').count() == 1 and langbtn.count() == 0)
    # the two buttons at the foot only open a question, so they're plain; the red ones are inside the pop-ups (new-look 87)
    plain = lambda n: pg.get_by_role('button', name=n).evaluate("el => { const c = getComputedStyle(el); return [c.color, c.borderTopColor, c.backgroundColor, el.classList.contains('danger')]; }")
    check('the buttons that open new codes and deleting are plain, not red',
          all(plain(n) == ['rgb(17, 17, 17)', 'rgb(17, 17, 17)', 'rgb(255, 255, 255)', False] for n in ('Make new codes…', 'Delete my account…')), [plain(n) for n in ('Make new codes…', 'Delete my account…')])
    # card links: the pop-up; nothing picked, then just the work card
    opencodes = lambda: (pg.get_by_role('button', name='Make new codes…').click(), pg.wait_for_timeout(300))
    pg.screenshot(path=f'/tmp/k/settings_{size}.png', full_page=True)
    opencodes(); d = dlg('codesdlg')
    check('new codes: a pop-up with no dates for cards never changed', d.count() == 1 and 'Personal card' in d.inner_text() and 'Koze Music card' in d.inner_text()
          and 'code made' not in d.inner_text() and 'printouts stop working. The cards you don’t pick keep working.' in d.inner_text(), d.all_inner_texts())
    check('new codes: the text is the ink colour', not_ink(d) == [], not_ink(d))
    ok = d.locator('button[type=submit]')
    none = lambda: ok.is_disabled() and ok.inner_text() == 'Make new codes' and d.locator('label.ch input:checked').count() == 0
    check('nothing is picked to start with, and the button is greyed out', none() and ok.evaluate('el => getComputedStyle(el).opacity') == '0.5', ok.inner_text())
    d.locator('input.allcards').press('Enter'); pg.wait_for_timeout(200)
    check('Enter with nothing picked makes no code', d.count() == 1 and not rpcs(pg, 'new_card_codes'))
    d.locator('label.ch', has_text='Personal').locator('input').check()
    check('the button names the personal card, and works', ok.inner_text() == 'Make a new code for Personal' and ok.is_enabled(), ok.inner_text())
    pg.screenshot(path=f'/tmp/k/settings_newcodes_{size}.png')
    d.locator('input.allcards').check()
    check('All my cards ticks every card, and the button says so', d.locator('label.ch input:checked').count() == 3 and ok.inner_text() == 'Make new codes for all my cards', ok.inner_text())
    d.locator('label.ch', has_text='Personal').locator('input').uncheck()
    check('the button names a business card', ok.inner_text() == 'Make a new code for Koze Music' and not d.locator('input.allcards').is_checked(), ok.inner_text())
    d.locator('label.ch', has_text='Koze Music').locator('input').uncheck()
    check('with the last tick gone, the button is greyed out again', none(), ok.inner_text())
    d.locator('label.ch', has_text='Personal').locator('input').check(); d.locator('label.ch', has_text='Koze Music').locator('input').check()
    check('ticking every card ticks All my cards', d.locator('input.allcards').is_checked() and ok.inner_text() == 'Make new codes for all my cards', ok.inner_text())
    check('nothing changed before confirming', not rpcs(pg, 'new_card_codes'))
    d.get_by_role('button', name='Cancel').click(); pg.wait_for_timeout(200)
    check('Cancel makes no code', d.count() == 0 and not rpcs(pg, 'new_card_codes'))
    # a save that fails is said inside the pop-up, which stays open; then one confirm makes the code
    opencodes(); d.locator('label.ch', has_text='Koze Music').locator('input').check()
    pg.evaluate("window.__rpcFailIf = n => n === 'new_card_codes' && (window.__rpcFailIf = null, true)"); ok.click(); pg.wait_for_timeout(400)
    check('new codes: a failed save says so in the pop-up, still open', d.count() == 1 and 'Something went wrong' in d.inner_text())
    ok.click(); pg.wait_for_timeout(600)
    check('new code only for the chosen card, with one confirm', d.count() == 0 and rpcs(pg, 'new_card_codes')[-1:] == [{'p_cards': ['card-w0']}] and len(rpcs(pg, 'new_card_codes')) == 2, rpcs(pg, 'new_card_codes'))
    opencodes()
    lines = [x for x in d.locator('label.ch').all_inner_texts() if 'code made' in x]
    check('only the changed card shows when its code was made', len(lines) == 1 and 'Koze Music card · code made' in lines[0], d.locator('label.ch').all_inner_texts())
    pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
    # email change: Save is off until it looks like another address; a failure stays in the pop-up; then the line under the row
    auths = lambda: [w['r'] for w in pg.evaluate('window.__writes || []') if w['table'] == 'auth']
    pg.get_by_role('button', name='Change email').click(); pg.wait_for_timeout(300)
    d = dlg('emaildlg'); ok = d.locator('button[type=submit]'); box = d.locator('input[type=email]')
    check('change email: the text is the ink colour', not_ink(d) == [], not_ink(d))
    check('change email: the drawn words', 'Change your email' in d.inner_text() and 'You keep signing in with tim@example.com until you click it.' in d.inner_text(), d.all_inner_texts())
    pg.screenshot(path=f'/tmp/k/settings_email_{size}.png')
    states = []
    for v in ('', 'tim', 'tim@new', 'tim@example.com', 'tim@new.example'):
        box.fill(v); states.append(ok.is_disabled())
    check('change email: Save is off until it is another address', states == [True, True, True, True, False], states)
    box.fill('tim@new'); box.press('Enter'); pg.wait_for_timeout(200)
    check('change email: Enter on a non-address sends nothing', auths() == [] and d.count() == 1, auths())
    pg.evaluate("window.__updateUserError = 'User already registered'")
    box.fill('tim@new.example'); ok.click(); pg.wait_for_timeout(400)
    check('change email: a taken address is said in the pop-up, still open', d.count() == 1 and 'already belongs to another account' in d.inner_text() and pg.locator('.setrow + p').first.inner_text() == '', d.all_inner_texts())
    pg.evaluate('window.__writes = []'); ok.click(); pg.wait_for_timeout(400)
    under = pg.locator('.setrow:has(button:text-is("Change email")) + p')
    check('email change asks Supabase to confirm; the pop-up closes and the line is under the row',
          auths() == [{'email': 'tim@new.example'}] and d.count() == 0 and under.inner_text() == 'Check tim@new.example for a confirmation link. Your sign-in email changes once you click it.', (auths(), under.all_inner_texts()))
    check('settings fits the screen', not wide())
    # delete: hide for 30 days is the default
    pg.get_by_role('button', name='Delete my account…').click(); pg.wait_for_timeout(500)
    d = dlg('deletedlg')
    check('hide for 30 days is picked by default', d.locator('input[name=how][value=hide]').is_checked())
    check('delete: the text is the ink colour', not_ink(d) == [], not_ink(d))
    # the two circles look as every one in the app: a 2px ink ring, with a pink dot in it when it's picked
    ring = lambda v: d.locator(f'input[name=how][value={v}]').evaluate("el => { const c = getComputedStyle(el), r = el.getBoundingClientRect(); return [c.appearance, c.borderTopWidth, c.borderTopColor, c.borderRadius, r.width, r.height, /rgb\\(190, 24, 93\\)/.test(c.backgroundImage)]; }")
    OPEN, PICKED = [['none', '2px', 'rgb(17, 17, 17)', '50%', 18, 18, on] for on in (False, True)]
    check('delete: the circles as drawn', [ring('hide'), ring('now')] == [PICKED, OPEN], [ring('hide'), ring('now')])
    d.locator('input[name=how][value=hide]').focus(); pg.keyboard.press('ArrowDown')
    check('delete: the arrow keys move the pick, and the circles with it', [ring('hide'), ring('now')] == [OPEN, PICKED], [ring('hide'), ring('now')])
    check('delete: the circle the keyboard is on has a line around it', d.locator('input[value=now]').evaluate("el => { const c = getComputedStyle(el); return el === document.activeElement && [c.outlineStyle, c.outlineWidth, c.outlineColor, c.outlineOffset].join(' '); }") == 'solid 2px rgb(190, 24, 93) 2px')
    pg.screenshot(path=f'/tmp/k/settings_delete_focus_{size}.png')
    pg.keyboard.press('ArrowUp'); pg.evaluate('document.activeElement.blur()')
    check('the button that deletes is red', d.locator('button[type=submit]').evaluate('el => getComputedStyle(el).color') == 'rgb(185, 28, 28)')
    # what happens, in the drawn words (new-look 103 part 2): a paragraph, four lines, then the two choices
    dt = d.inner_text().replace('’', "'")
    check('the delete pop-up says what happens, as drawn', said(d) == DELETE_SAYS and d.locator('.confirmbox').count() == 0
          and 'Sign in before then to keep it.' in d.inner_text() and 'This can’t be undone.' in d.inner_text(), said(d))
    pg.screenshot(path=f'/tmp/k/settings_delete_{size}.png')
    d.get_by_role('button', name='Keep it').click(); pg.wait_for_timeout(200)
    check('Keep it closes it and changes nothing', d.count() == 0 and not rpcs(pg, 'set_account_deleting'))
    pg.get_by_role('button', name='Delete my account…').click(); pg.wait_for_timeout(500)
    pg.evaluate("window.__rpcFailIf = n => n === 'set_account_deleting' && (window.__rpcFailIf = null, true)"); d.locator('button[type=submit]').click(); pg.wait_for_timeout(400)
    check('a hide that fails says so in the pop-up, still open', d.count() == 1 and 'Something went wrong' in d.inner_text())
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(700)
    check('hiding sets the account aside', rpcs(pg, 'set_account_deleting')[-1:] == [{'p_on': True}], rpcs(pg, 'set_account_deleting'))
    txt = pg.locator('main').inner_text()
    check('hidden screen shows the delete date', 'Your account is hidden' in txt and 'Keep my account' in txt and re.search(r"deleted on \d{1,2} [A-Z][a-z]+ 20\d\d\.", txt), txt[:200])
    check('hidden screen has Sign out, once', pg.get_by_role('button', name='Sign out').count() == 1 and pg.locator('select.lang').count() == 1)
    # as drawn (Deleting_phone): the first button is pink with its mark; Delete now only opens the question, so it's plain
    keep = pg.get_by_role('button', name='Keep my account'); later = pg.get_by_role('button', name='Delete now')
    check('Keep my account has its mark, before the words', keep.locator('svg.icon').count() == 1 and keep.evaluate("el => el.querySelector('svg').getBoundingClientRect().right < el.querySelector('span').getBoundingClientRect().left"), keep.inner_html())
    check('Delete now is plain, not red', plain('Delete now') == ['rgb(17, 17, 17)', 'rgb(17, 17, 17)', 'rgb(255, 255, 255)', False], plain('Delete now'))
    # Delete now is there too, and still asks once more
    pg.get_by_role('button', name='Delete now').click(); pg.wait_for_timeout(300)
    ask = pg.locator('main .confirmbox')
    check('Delete now asks once more, on the page', ask.count() == 1 and ask.is_visible() and 'Delete it for good?' in ask.inner_text() and not rpcs(pg, 'function:account-delete'), ask.all_inner_texts())
    check('the yes inside the question is red', ask.get_by_role('button', name='Yes, delete it').evaluate('el => getComputedStyle(el).color') == 'rgb(185, 28, 28)')
    pg.screenshot(path=f'/tmp/k/deleting_ask_{size}.png', full_page=True)
    ask.get_by_role('button', name='Cancel').click(); pg.wait_for_timeout(200)
    check('Cancel deletes nothing', not ask.is_visible() and not rpcs(pg, 'function:account-delete'))
    pg.screenshot(path=f'/tmp/k/deleting_{size}.png', full_page=True)
    # pressed on the words or on the mark, a keep that fails can be pressed again
    pg.evaluate("window.__rpcFailIf = n => n === 'set_account_deleting' && (window.__rpcFailIf = null, true)"); keep.locator('svg.icon').click(); pg.wait_for_timeout(400)
    check('a keep that fails can be pressed again', keep.is_enabled() and 'Your account is hidden' in pg.locator('main').inner_text())
    pg.evaluate("window.__rpcSlow = { set_account_deleting: 500 }"); n = len(rpcs(pg, 'set_account_deleting'))
    keep.locator('span').click(); pg.wait_for_timeout(100)
    check('the whole button is off while it keeps the account', keep.is_disabled())
    keep.click(force=True); pg.wait_for_timeout(1200)
    check('two quick presses ask once', len(rpcs(pg, 'set_account_deleting')) == n + 1, rpcs(pg, 'set_account_deleting'))
    check('keep brings the account back', rpcs(pg, 'set_account_deleting')[-1] == {'p_on': False} and 'Your account is hidden' not in pg.locator('main').inner_text())
    c.close()

    # 5. delete now, from Settings; a delete that fails stays in the pop-up
    c, pg = ctx_for(mock(rpc={'my_delete_check': {'only_admin': [{'name': 'Koze Music'}], 'events_lost': 2, 'office': True}}, fn={'account-delete': {'ok': False}}))
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(900)
    pg.get_by_role('button', name='Delete my account…').click(); pg.wait_for_timeout(500)
    d = pg.locator('dialog.deletedlg[open]'); dt = d.inner_text().replace('’', "'")
    check('the only-admin and events warnings are in the pop-up', "You're the only admin of Koze Music. If you delete your account, Familiar Strangers looks after it" in dt
          and "Upcoming events you host on your own: 2. They'll be cancelled." in dt and said(d) == DELETE_SAYS, dt)
    check('the warnings sit under the drawn lines, above the choices', d.evaluate("d => { const y = s => d.querySelector(s).getBoundingClientRect(); return y('ul').bottom <= y('.confirmbox').top && y('.confirmbox').bottom <= y('.setopts').top; }"))
    check('the pop-up fits the screen', pg.evaluate("(() => { const r = document.querySelector('dialog.deletedlg').getBoundingClientRect(); return r.left >= 0 && r.right <= innerWidth && r.top >= 0 && r.bottom <= innerHeight; })()"))
    pg.screenshot(path=f'/tmp/k/settings_delete_admin_{size}.png')
    d.locator('input[name=how][value=now]').check()
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(700)
    check('a delete that fails says so in the pop-up, still open', d.count() == 1 and 'Something went wrong' in d.inner_text() and 'has been deleted' not in pg.locator('body').inner_text())
    pg.evaluate("window.__MOCK.fn = {}"); d.locator('button[type=submit]').click(); pg.wait_for_timeout(700)
    check('delete now calls the delete function with confirm', d.count() == 0 and rpcs(pg, 'function:account-delete') == [{'confirm': 'delete'}] * 2, rpcs(pg, 'function:account-delete'))
    c.close()
    # with no office account, the other only-admin line
    c, pg = ctx_for(mock(rpc={'my_delete_check': {'only_admin': [{'name': 'Koze Music'}], 'events_lost': 0}}))
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(900)
    pg.get_by_role('button', name='Delete my account…').click(); pg.wait_for_timeout(500)
    check('no office account: add another admin first', 'or nobody will be able to manage it' in pg.locator('dialog.deletedlg[open]').inner_text())
    c.close()
    # the hidden screen's own Delete now, once it's been asked again
    c, pg = ctx_for(mock(me={'deleting_at': '2026-12-01T00:00:00Z'}))
    pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(900)
    check('hidden screen, on signing in: Keep my account, Delete now, and one Sign out', [pg.get_by_role('button', name=n).count() for n in ('Keep my account', 'Delete now', 'Sign out')] == [1, 1, 1])
    pg.get_by_role('button', name='Delete now').click(); pg.wait_for_timeout(500)
    check('hidden screen: Delete now deletes nothing until asked again', not rpcs(pg, 'function:account-delete') and 'Delete it for good?' in pg.locator('main').inner_text(), rpcs(pg, 'function:account-delete'))
    pg.evaluate("localStorage.setItem('fs_recent_searches', JSON.stringify({ by: 'u1', list: ['wine cellar'] }))")
    pg.get_by_role('button', name='Yes, delete it').click(); pg.wait_for_timeout(700)
    check('hidden screen: Yes, delete it deletes', rpcs(pg, 'function:account-delete') == [{'confirm': 'delete'}], rpcs(pg, 'function:account-delete'))
    check('and the last searches go with the account', pg.evaluate("localStorage.getItem('fs_recent_searches')") is None)
    c.close()
    # the cards can't be read: said on the page, with Try again
    c, pg = ctx_for(mock())
    pg.add_init_script("window.__rpcFailIf = fn => fn === 'my_cards'")
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(6000)
    again = pg.locator('.setact').get_by_role('button', name='Try again')
    check('cards that fail to load: Try again on the page', again.count() == 1 and pg.get_by_role('button', name='Make new codes…').count() == 0)
    pg.evaluate("window.__rpcFailIf = null"); again.click(); pg.wait_for_timeout(700)
    check('Try again brings the button back', pg.get_by_role('button', name='Make new codes…').count() == 1)
    c.close()

    # new-look 103 part 2, in each language: the new-codes rows are 44px apart in the four drawn states, and these three
    # screens fit across the screen with nothing cut off
    box2 = {'id': '00000000-0000-4000-8000-0000000000b2', 'name': 'Box Brats', 'handle': 'boxbrats', 'logo_path': None, 'parent_id': None}
    fits = lambda pg, sel: pg.evaluate("sel => { const d = document.querySelector(sel), r = d.getBoundingClientRect(); return document.documentElement.scrollWidth <= innerWidth && r.left >= 0 && r.right <= innerWidth && [d, ...d.querySelectorAll('*')].every(e => e.closest('svg') || (e.scrollWidth <= e.clientWidth || getComputedStyle(e).display === 'inline') && e.getBoundingClientRect().right <= r.right); }", sel)
    year = date.today().year   # a date in this year shows no year
    for lang in ('en', 'ja', 'es-419'):
        m = mock(me={'locale': lang}, rpc={'my_delete_check': {'only_admin': [{'name': 'Koze Music'}], 'events_lost': 2, 'office': True}})
        m['tables']['businesses'] = [box2, koze]
        m['tables']['work_emails'] = [dict(w1, id='00000000-0000-4000-8000-0000000000a2', email='tim@boxbrats.co.nz', business_id=box2['id']), dict(w1, position=1)]
        m['cards'] = [{'id': 'card-p', 'kind': 'personal', 'code': PERSONAL, 'work_email_id': None, 'code_changed_at': f'{year}-11-03T06:00:00Z'}] + [
            {'id': f'card-w{i}', 'kind': 'work', 'code': f'00000000-0000-4000-8000-00000000010{i}', 'work_email_id': m['tables']['work_emails'][i]['id'], 'title': 'Partner', 'business': n, 'code_changed_at': at}
            for i, (n, at) in enumerate((('Box Brats', f'{year}-12-09T06:00:00Z'), ('Koze Music', f'{year}-12-02T06:00:00Z')))]
        c, pg = ctx_for(m, lang); pg.add_init_script(f"localStorage.setItem('fs_locale', '{lang}')")
        pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1000)
        acts = pg.locator('.setact button'); acts.nth(0).click(); pg.wait_for_selector('dialog.codesdlg[open]')
        d = pg.locator('dialog.codesdlg[open]'); boxes = d.locator('label.ch input')
        if lang == 'en': check('new codes: each row as drawn', d.locator('label.ch').all_inner_texts() == ['All my cards', 'Personal card · code made 3 Nov', 'Box Brats card · code made 9 Dec', 'Koze Music card · code made 2 Dec'], d.locator('label.ch').all_inner_texts())
        for state, picks in (('none', []), ('one', [1]), ('two', [1, 2]), ('all', [0])):
            for i in range(4): boxes.nth(i).uncheck()
            for i in picks: boxes.nth(i).check()
            ys = d.locator('label.ch').evaluate_all('els => els.map(e => e.getBoundingClientRect().top)')
            check(f'{lang}: new codes, {state}: the rows are 44px apart', [round(b_ - a_, 1) for a_, b_ in zip(ys, ys[1:])] == [44, 44, 44], ys)
            check(f'{lang}: new codes, {state}: it fits', fits(pg, 'dialog.codesdlg'))
            pg.screenshot(path=f'/tmp/k/Newcodes-{state}-{lang}-{size}.png')
        pg.keyboard.press('Escape'); pg.wait_for_timeout(200)
        acts.nth(1).click(); pg.wait_for_selector('dialog.deletedlg[open]'); pg.wait_for_timeout(200); d = pg.locator('dialog.deletedlg[open]')
        check(f'{lang}: the delete pop-up has a paragraph and four lines, and fits', [len(x) for x in said(d)] == [1, 4] and 'settings.' not in d.inner_text() and fits(pg, 'dialog.deletedlg'), said(d))
        pg.screenshot(path=f'/tmp/k/Deleteacct-warnings-{lang}-{size}.png')
        d.locator('button[type=submit]').click(); pg.wait_for_selector('.deleting'); pg.wait_for_timeout(300)
        check(f'{lang}: the deleting page fits', fits(pg, '.deleting')); pg.screenshot(path=f'/tmp/k/Deleting-hidden-{lang}-{size}.png')
        c.close()

    # 6. signing in to a hidden account lands on the hidden screen, whatever the link
    c, pg = ctx_for(mock(me={'deleting_at': '2026-12-01T00:00:00Z'}))
    pg.goto(BASE + '/app/#/contacts'); pg.wait_for_timeout(900)
    check('hidden account sees only the hidden screen', 'Your account is hidden' in pg.locator('main').inner_text())
    c.close()

    # 7. card page: opens with the tag; signing in to connect keeps the tag
    c, pg = ctx_for(mock(session=None, rpc={'public_card': {'handle':'timbern','first_name':'Tim','last_name':'Bern','channels':{}}}))
    pg.goto(f'{BASE}/app/card.html?h=timbern&k={PERSONAL}&t=abc12345xy'); pg.wait_for_timeout(1500)
    oc = rpcs(pg, 'open_card')
    check('card page opens with open_card and the tag', oc and oc[0]['p_tag'] == 'abc12345xy' and oc[0]['p_token'] == PERSONAL, oc)
    pg.get_by_role('button', name='Sign in to connect').click(); pg.wait_for_timeout(500)
    pend = pg.evaluate("JSON.parse(localStorage.getItem('fs_pending_card') || 'null')") if 'card.html' in pg.url or True else None
    check('pending scan keeps the tag', pend and pend.get('t') == 'abc12345xy', pend)
    c.close()
    c, pg = ctx_for(mock(session=None, rpc={'public_card': {'handle':'timbern','first_name':'Tim','channels':{}}}))
    pg.goto(f'{BASE}/app/card.html?h=timbern&k={PERSONAL}&t=BAD!'); pg.wait_for_timeout(1200)
    check('a bad tag is dropped, the card still opens', (rpcs(pg, 'open_card') or [{}])[0].get('p_tag') is None and 'Tim' in pg.locator('main').inner_text())
    c.close()
    m7 = mock(me={'id':'u2','handle':'sam'}, session={'user':{'id':'u2'}}, rpc={'public_card': {'handle':'timbern','first_name':'Tim','channels':{}}})
    m7['tables']['profiles'].append({'id':'u1','handle':'timbern','first_name':'Tim'})
    c, pg = ctx_for(m7)
    pg.add_init_script("localStorage.setItem('fs_pending_card', JSON.stringify({h:'timbern',k:'%s',f:null,t:'abc12345xy'}))" % PERSONAL)
    pg.goto(BASE + '/app/'); pg.wait_for_timeout(1500)
    check('nobody is asked by signing in', not rpcs(pg, 'ask_by_card') and not rpcs(pg, 'connect_by_card'))
    pg.locator('.scancard .connect').click(); pg.wait_for_timeout(500)
    cb = rpcs(pg, 'ask_by_card')
    check('connecting after sign-in passes the tag', cb and cb[0].get('p_tag') == 'abc12345xy', cb)
    c.close()

    # 9. Businesses that have you as a contact (batch 3, tickets 18 and 19): how you're linked in plain words, never a
    # list's name; Remove me only where someone else added you; a holiday offered before a full stop; End holiday;
    # Stopped with Start hearing from them again; Let them add me again after taking yourself out; the switch's words
    m9 = mock(); m9['bizLinks'] = biz_links()
    c, pg = ctx_for(m9)
    popups = []; pg.on('dialog', lambda d: popups.append(d.message))
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
    gs = pg.locator('.listsettings')
    row = lambda bid: gs.locator(f'li.bizlink[data-biz="{bid}"]')
    txt = ' '.join(gs.inner_text().split())
    check('bizlinks: under Your card, with its heading', pg.locator('main h3', has_text='Businesses that have you as a contact').count() == 1
          and pg.locator('main').text_content().index('Your card') < pg.locator('main').text_content().index('Businesses that have you as a contact'), pg.locator('main').text_content()[:300])
    check('bizlinks: the switch says contacts and lists, hint below', "Let businesses I'm linked to add me to their contacts and lists" in txt
          and 'from now on, only businesses you follow can add you' in txt, txt[:400])
    check('bizlinks: follower and guest in plain words', 'You follow them · You’ve been to 3 of their events' in row(BN).inner_text().replace("'", '’'), row(BN).inner_text())
    check('bizlinks: one event says one', 'You’ve been to one of their events' in row(BH).inner_text().replace("'", '’'), row(BH).inner_text())
    check('bizlinks: added by a named person, with the date', 'Added by Ana Ruiz on' in row(BL).inner_text() and '2026' in row(BL).inner_text(), row(BL).inner_text())
    check('bizlinks: imported is worded as added; someone gone', 'Added by someone who has since left' in row(BH).inner_text(), row(BH).inner_text())
    check('bizlinks: never a list name', 'VIP list' not in pg.locator('main').inner_text(), txt)
    check('bizlinks: Remove me only where someone else added you', row(BL).locator('.removeme').count() == 1 and row(BH).locator('.removeme').count() == 1
          and row(BN).locator('.removeme').count() == 0 and row(BS).locator('.removeme').count() == 0)
    check('bizlinks: on holiday shows the date and End holiday', 'On holiday until' in row(BH).inner_text() and row(BH).locator('.endholiday').count() == 1
          and row(BH).locator('.holidaybtn').count() == 0)
    check('bizlinks: stopped shows Stopped and Start hearing from them again', 'Stopped' in row(BS).inner_text()
          and row(BS).get_by_role('button', name='Start hearing from them again').count() == 1 and row(BS).locator('.holidaybtn').count() == 0)
    check('bizlinks: taken out shows so, with Let them add me again', 'You took yourself out' in row(BO).inner_text() and row(BO).locator('.letback').count() == 1
          and row(BO).locator('.holidaybtn').count() == 0)
    check('bizlinks: taken out and on holiday shows both, with End holiday', 'You took yourself out' in row(BQ).inner_text() and 'On holiday until' in row(BQ).inner_text()
          and row(BQ).locator('.endholiday').count() == 1 and row(BQ).locator('.letback').count() == 1, row(BQ).inner_text())
    check('bizlinks: the old Take me out is gone', gs.locator('.takemeout').count() == 0 and 'Take me out' not in txt)
    pg.screenshot(path=f'/tmp/k/bizlinks_{size}.png', full_page=True)
    check('bizlinks: fits the screen', not pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1'))

    # Remove me: an app dialog that says what it does; Cancel sends nothing; OK takes you out, focus on Let them add me again
    rm = row(BL).locator('.removeme'); rm.click(); pg.wait_for_timeout(300)
    d = pg.locator('dialog.removemedlg[open]')
    dt = ' '.join(d.text_content().split()) if d.count() else ''
    check('remove me: says what it does', 'Remove yourself from Loop Sync?' in dt and 'out of their contacts and off their lists' in dt
          and 'deletes their notes about you' in dt and 'can’t add you again unless you allow it' in dt.replace("'", '’'), dt)
    d.locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('remove me: Cancel sends nothing', not rpcs(pg, 'leave_business_lists'))
    row(BL).locator('.removeme').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.removemedlg[open] button[type=submit]').click(); pg.wait_for_timeout(800)
    check('remove me: calls leave_business_lists', rpcs(pg, 'leave_business_lists') == [{'p_business': BL}], rpcs(pg, 'leave_business_lists'))
    check('remove me: the row says you took yourself out, Remove me gone', 'You took yourself out' in row(BL).inner_text() and row(BL).locator('.removeme').count() == 0)
    check('remove me: focus on Let them add me again', pg.evaluate(f"document.activeElement && document.activeElement.classList.contains('letback') && document.activeElement.closest('li').dataset.biz === '{BL}'"))
    pg.locator(f'li.bizlink[data-biz="{BL}"] .letback').click(); pg.wait_for_timeout(600)
    check('let them add me again', rpcs(pg, 'allow_business_lists') == [{'p_business': BL}] and 'You took yourself out' not in row(BL).inner_text())

    # Holiday first: 2 weeks picked, 1 month chosen, Start holiday
    row(BN).locator('.holidaybtn').click(); pg.wait_for_timeout(300)
    d = pg.locator('dialog.holidaydlg[open]')
    dt = ' '.join(d.text_content().split()) if d.count() else ''
    check('holiday: offered first, then stop', 'Take a holiday from Northside Records' in dt and dt.index('2 weeks') < dt.index('1 month') < dt.index('3 months')
          < dt.index('Stop emails from Northside Records'), dt)
    check('holiday: 2 weeks picked', d.get_by_label('2 weeks').is_checked())
    d.get_by_label('1 month').check(); d.locator('button[type=submit]').click(); pg.wait_for_timeout(700)
    hf = rpcs(pg, 'set_hear_from')
    import datetime
    days = (datetime.datetime.fromisoformat(hf[0]['p_until'].replace('Z', '+00:00')) - datetime.datetime.now(datetime.timezone.utc)).days if hf else -1
    check('holiday: the sender snooze for about a month', len(hf) == 1 and hf[0]['p_sender_kind'] == 'business' and hf[0]['p_sender_id'] == BN
          and hf[0]['p_kind'] == 'all' and hf[0]['p_state'] == 'snoozed' and 27 <= days <= 31, hf)
    check('holiday: the row shows it, with End holiday', 'On holiday until' in row(BN).inner_text() and row(BN).locator('.endholiday').count() == 1)
    # End holiday, then stop for good from the same dialog
    row(BH).locator('.endholiday').click(); pg.wait_for_timeout(700)
    ends = rpcs(pg, 'set_hear_from')[1:]
    check('end holiday: clears the snooze', sorted(x['p_kind'] for x in ends) == ['all', 'invites'] and all(x['p_state'] is None and x['p_sender_id'] == BH for x in ends), ends)
    check('end holiday: the row offers a holiday again', row(BH).locator('.holidaybtn').count() == 1 and 'On holiday' not in row(BH).inner_text())
    row(BH).locator('.holidaybtn').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.holidaydlg[open]').get_by_role('button', name='Stop emails from Halfmoon Records').click(); pg.wait_for_timeout(700)
    check('stop: stops all their emails (invites and announcements)', rpcs(pg, 'set_sender_email') == [{'p_sender_kind': 'business', 'p_sender_id': BH, 'p_kind': k, 'p_on': False} for k in ('invites', 'news')], rpcs(pg, 'set_sender_email'))
    check('stop: dialog closed, row says Stopped', pg.locator('dialog.holidaydlg').count() == 0 and 'Stopped' in row(BH).inner_text() and row(BH).locator('.hearagain').count() == 1)
    row(BS).locator('.hearagain').click(); pg.wait_for_timeout(700)
    check('start hearing again: only the member can, and it turns back on what Stop turned off', rpcs(pg, 'set_sender_email')[-2:] == [{'p_sender_kind': 'business', 'p_sender_id': BS, 'p_kind': k, 'p_on': True} for k in ('invites', 'news')]
          and 'Stopped' not in row(BS).inner_text())
    # A stopped business also offers a holiday instead: the lengths only, then back on and the holiday, in that order
    hi = row(BH).locator('.holidayinsteadbtn')
    check('stopped: Take a holiday instead beside Start hearing again', hi.count() == 1 and hi.inner_text().strip() == 'Take a holiday instead' and row(BH).locator('.hearagain').count() == 1)
    hi.click(); pg.wait_for_timeout(300)
    d = pg.locator('dialog.holidaydlg.holidayinstead[open]')
    dt = ' '.join(d.text_content().split()) if d.count() else ''
    check('instead: the lengths, no second Stop', '2 weeks' in dt and 'switches their emails back on' in dt and 'Stop emails from' not in dt, dt)
    n_se, n_hf = len(rpcs(pg, 'set_sender_email')), len(rpcs(pg, 'set_hear_from'))
    d.get_by_label('3 months').check(); d.locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    order = [r['fn'] for r in pg.evaluate('window.__rpcs') if r['fn'] in ('set_sender_email', 'set_hear_from')][n_se + n_hf:]
    check('instead: back on first, then the holiday', order == ['set_sender_email', 'set_sender_email', 'set_hear_from']
          and rpcs(pg, 'set_sender_email')[-2:] == [{'p_sender_kind': 'business', 'p_sender_id': BH, 'p_kind': k, 'p_on': True} for k in ('invites', 'news')]
          and rpcs(pg, 'set_hear_from')[-1]['p_state'] == 'snoozed', order)
    check('instead: the row shows the holiday, no longer stopped', 'On holiday until' in row(BH).inner_text() and 'Stopped' not in row(BH).inner_text()
          and row(BH).locator('.endholiday').count() == 1, row(BH).inner_text())
    gs.locator('input[type=checkbox]').first.uncheck(); pg.wait_for_timeout(500)
    upd = [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == 'business_lists_set']
    check('the switch off saves', upd == [{'p_on': False}], upd)
    check('never a browser pop-up', not popups, popups)
    c.close()

    # Holiday instead, when the second step fails: the dialog says so plainly and stays; Start holiday tries only the
    # holiday again; closing it shows the row as it really is (back on, no holiday)
    m9 = mock(); m9['bizLinks'] = biz_links()
    c, pg = ctx_for(m9)
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
    gs = pg.locator('.listsettings'); row = lambda bid: gs.locator(f'li.bizlink[data-biz="{bid}"]')
    pg.evaluate("window.__rpcFailIf = n => n === 'set_hear_from' && !window.__ok")
    row(BS).locator('.holidayinsteadbtn').click(); pg.wait_for_timeout(300)
    d = pg.locator('dialog.holidayinstead[open]')
    d.locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    dt = ' '.join(d.text_content().split()) if d.count() else ''
    check('instead, half done: says the emails are back on but the holiday wasn\'t set', d.count() == 1 and 'Their emails are back on, but the holiday couldn’t be set.' in dt.replace("'", '’'), dt)
    n_se = len(rpcs(pg, 'set_sender_email'))
    pg.evaluate('window.__ok = true'); d.locator('button[type=submit]').click(); pg.wait_for_timeout(800)
    check('instead, try again: only the holiday is asked again', len(rpcs(pg, 'set_sender_email')) == n_se and pg.locator('dialog.holidayinstead[open]').count() == 0
          and 'On holiday until' in row(BS).inner_text(), row(BS).inner_text())
    c.close()
    m9 = mock(); m9['bizLinks'] = biz_links()
    c, pg = ctx_for(m9)
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
    gs = pg.locator('.listsettings'); row = lambda bid: gs.locator(f'li.bizlink[data-biz="{bid}"]')
    pg.evaluate("window.__rpcFailIf = n => n === 'set_hear_from'")
    row(BS).locator('.holidayinsteadbtn').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.holidayinstead[open] button[type=submit]').click(); pg.wait_for_timeout(800)
    pg.locator('dialog.holidayinstead[open]').locator('button', has_text='Cancel').click(); pg.wait_for_timeout(800)
    check('instead, given up: the row shows the true state (back on, no holiday)', 'Stopped' not in row(BS).inner_text() and 'On holiday' not in row(BS).inner_text()
          and row(BS).locator('.holidaybtn').count() == 1, row(BS).inner_text())
    c.close()

    # Between deploys (the screens before the batch 3 migration): no my_business_links, so the list comes from what the
    # old database has (businesses with you in a list, and the ones you took yourself out of); Remove me still works
    mo = mock(); mo['oldDb'] = True
    mo['rpc']['businesses_listing_me'] = [{'id': BL, 'name': 'Loop Sync', 'handle': 'loopsync', 'follows': True}]
    mo['tables']['list_optouts'] = [{'profile_id': 'u1', 'business_id': BO}]
    mo['tables']['businesses'].append({'id': BO, 'name': 'Old Label', 'handle': 'oldlabel', 'logo_path': None, 'parent_id': None})
    c, pg = ctx_for(mo)
    pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
    gs = pg.locator('.listsettings'); row = lambda bid: gs.locator(f'li.bizlink[data-biz="{bid}"]')
    check('old database: the list still shows, from the old functions', 'You follow them' in row(BL).inner_text() and row(BL).locator('.removeme').count() == 1
          and 'You took yourself out' in row(BO).inner_text() and 'Something went wrong' not in gs.inner_text(), gs.inner_text())
    row(BL).locator('.removeme').click(); pg.wait_for_timeout(300)
    pg.locator('dialog.removemedlg[open] button[type=submit]').click(); pg.wait_for_timeout(800)
    check('old database: Remove me calls leave_business_lists', rpcs(pg, 'leave_business_lists') == [{'p_business': BL}])
    c.close()

    # 10. your birthday (new-look 104): one switch under Privacy, after Your card and above the businesses, off until it's
    # turned on; saved on its own; back as it was, with the error, when the save fails
    SHOTS = os.environ.get('FS_SHOTS')   # a folder to keep pictures of the switch off and on in
    BDAY = {'en': ('Your birthday', 'Show it to people I’m connected to', 'Day and month. Nobody sees the year.'),
            'ja': ('あなたの誕生日', 'つながりのある人に見せる', '月と日だけ。年は誰にも見えません。'),
            'es-419': ('Tu cumpleaños', 'Mostrarlo a las personas con las que conecto', 'Día y mes. Nadie ve el año.')}
    NO_BDAY = {'en': 'Day and month. Nobody sees the year. Nothing shows until you add your birthday.', 'ja': '月と日だけ。年は誰にも見えません。誕生日を追加するまで、何も表示されません。',
               'es-419': 'Día y mes. Nadie ve el año. No se muestra nada hasta que agregues tu cumpleaños.'}
    def bday_page(row, lang='en'):
        mb = mock(me={'locale': lang}); mb['tables']['profile_private'] = row
        c, pg = ctx_for(mb, lang)
        pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
        return c, pg, pg.locator('main label.switchrow', has_text=BDAY[lang][1])
    PV = {'id': 'u1', 'channels': {'instagram': 'timig'}, 'card_shows': {'email': True}, 'birth_day': 3, 'birth_month': 5}
    bsaves = lambda pg: [(w['op'], w['r']) for w in pg.evaluate('window.__writes || []') if w['table'] == 'profile_private']
    stored = lambda pg: pg.evaluate('window.__MOCK.tables.profile_private')
    kinds = lambda pg: pg.evaluate("import('./activity.js' + (document.querySelector('script[src*=\"app.js\"]').src.match(/\\?.*$/) || [''])[0]).then(m => { m.flush(); return (window.__rpcs || []).filter(r => r.fn === 'log_activity').flatMap(r => r.args.p_items.map(i => i.kind)); })")
    for name, row in (('null', [dict(PV, birthday_shown=None)]), ('missing', [dict(PV)]), ('false', [dict(PV, birthday_shown=False)]),
                      ('no birthday saved', [{'id': 'u1', 'channels': {}, 'card_shows': {}}]), ('no private row', [])):
        c, pg, bs = bday_page(row)
        check(f'birthday switch, {name}: there, and off', bs.count() == 1 and not bs.locator('input').is_checked(), bs.count())
        if name == 'no private row':
            bs.click(); pg.wait_for_timeout(500)
            check('birthday switch, no private row: the line says nothing shows yet', bs.locator('.hint').inner_text() == NO_BDAY['en'], bs.all_inner_texts())
            check('birthday switch, no private row: turning it on makes one with the two fields', bsaves(pg) == [('upsert', {'id': 'u1', 'birthday_shown': True})] and bs.locator('input').is_checked(), bsaves(pg))
        elif name == 'no birthday saved':   # drawn as Settings_phonenobirthday
            check('no birthday saved: the line says nothing shows until there is one', bs.locator('.hint').inner_text() == NO_BDAY['en'], bs.all_inner_texts())
            if SHOTS: pg.screenshot(path=f'{SHOTS}/settings-nobirthday-{size}.png', full_page=True)
            bs.click(position={'x': 5, 'y': 12}); pg.wait_for_timeout(500)
            check('no birthday saved: the switch works', bs.locator('input').is_checked() and bsaves(pg) == [('upsert', {'id': 'u1', 'birthday_shown': True})], bsaves(pg))
            bs.locator('a', has_text='add your birthday').click(); pg.wait_for_timeout(900)
            check('no birthday saved: the link opens where it is added, and leaves the switch alone', pg.evaluate('location.hash') == '#/profile/birthday' and pg.locator('#birthday').get_by_label('Month').count() == 1 and len(bsaves(pg)) == 1, pg.evaluate('location.hash'))
        c.close()
    for lang in ('ja', 'es-419'):
        c, pg, bs = bday_page([], lang)
        check(f'no birthday saved, in {lang}', bs.locator('.hint').inner_text() == NO_BDAY[lang], bs.all_inner_texts()); c.close()
    c, pg, bs = bday_page([dict(PV, birthday_shown=True)])
    check('birthday switch: on when it is stored on', bs.count() == 1 and bs.locator('input').is_checked())
    c.close()
    c, pg, bs = bday_page([dict(PV)])
    # where it stands: in the first column, a small heading, then the row, between the card's switches and the businesses
    order = pg.evaluate("""() => { const col = document.querySelector('main .settwo > div'); return [...col.children].map(e => e.matches('h2,h3') ? e.textContent : e.matches('.switchrow') ? '[' + e.querySelector('.swlabel').firstChild.textContent + ']' : e.matches('.listsettings') ? '(businesses)' : null).filter(Boolean); }""")
    want = ['Your card', '[Contacts can pass my card on]', '[Photo on my card for non-members]', 'Your birthday', '[Show it to people I’m connected to]', 'Businesses that have you as a contact', '(businesses)']
    check('birthday switch: after Your card, above the businesses, under Privacy', order[-7:] == want and order.index('Privacy') < order.index('Your birthday'), order)
    check('birthday switch: its hint', bs.locator('.hint').inner_text() == BDAY['en'][2], bs.all_inner_texts())
    if SHOTS: pg.screenshot(path=f'{SHOTS}/settings_birthday_off_{size}.png', full_page=True)
    bs.click(); pg.wait_for_timeout(500)
    check('birthday switch: on saves the two fields and nothing else', bsaves(pg) == [('upsert', {'id': 'u1', 'birthday_shown': True})] and bs.locator('input').is_checked(), bsaves(pg))
    check('birthday switch: the rest of the row is as it was', stored(pg) == [dict(PV, birthday_shown=True)], stored(pg))
    if SHOTS: pg.wait_for_timeout(4000); pg.screenshot(path=f'{SHOTS}/settings_birthday_on_{size}.png', full_page=True)
    pg.evaluate("location.hash = '#/profile'"); pg.wait_for_timeout(700); pg.evaluate("location.hash = '#/settings'"); pg.wait_for_timeout(1000)
    check('birthday switch: still on when Settings opens again', bs.count() == 1 and bs.locator('input').is_checked())
    bs.click(); pg.wait_for_timeout(500)
    check('birthday switch: off saves the two fields and nothing else', bsaves(pg)[1:] == [('upsert', {'id': 'u1', 'birthday_shown': False})] and not bs.locator('input').is_checked(), bsaves(pg))
    for start in (False, True):   # a save that fails, each way
        if start: bs.click(); pg.wait_for_timeout(500)
        pg.evaluate('window.__upsertFail = { profile_private: 1 }')
        bs.click(); pg.wait_for_timeout(500)
        check(f'birthday switch: a save that fails goes back to {"on" if start else "off"} and says so', bs.locator('input').is_checked() == start and bs.locator('input').is_enabled()
              and pg.locator('main label.switchrow + .notsaved').all_inner_texts() == [NOT_SAVED] and pg.locator('.flash.bad').count() == 0 and stored(pg) == [dict(PV, birthday_shown=start)], (stored(pg), pg.locator('.notsaved').all_inner_texts()))
    logged = kinds(pg)
    check('birthday switch: each change that saved is logged, a failed one isn\'t', [k for k in logged if k.startswith('setting_birthday')] == ['setting_birthday_shown_on', 'setting_birthday_shown_off', 'setting_birthday_shown_on'], logged)
    check('birthday switch: fits the screen', not pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1'))
    c.close()
    HINT = {'en': 'Optional. Just the day and month.', 'ja': '任意。月と日だけ。', 'es-419': 'Opcional. Solo día y mes.'}
    for lang, (head, lab, hint) in BDAY.items():
        c, pg, bs = bday_page([dict(PV)], lang)
        check(f'birthday switch in {lang}: heading, label and hint', pg.locator('main h3.label', has_text=head).count() == 1 and bs.count() == 1 and bs.locator('.hint').inner_text() == hint, pg.locator('main').inner_text()[:400])
        pg.goto(BASE + '/app/#/profile/birthday'); pg.wait_for_timeout(1000)
        words = json.load(open(f'docs/app/i18n/{lang}.json')); want = words['profile.birthday_check'] + ('' if lang == 'ja' else ' ') + words['profile.birthday_note'].replace('{link}', words['nav.settings'])
        said = pg.locator('#birthday .hint').all_inner_texts()
        check(f'the hint under the birthday boxes in {lang}', want in said, said)
        c.close()
        mb = mock(rpc={'am_i_approved': True}); mb['tables'].update(profiles=[], profile_private=[], work_emails=[])   # the first-time form asks for the day and month alone
        c, pg = ctx_for(mb, lang); pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(1200)
        said = pg.evaluate("[...document.querySelectorAll('main form .hint')].map(e => e.textContent)")
        check(f'first-time form: the hint under the birthday boxes in {lang} says only what is true', HINT[lang] in said, said)
        c.close()

    # 7b. the new-codes button names the cards picked, as a list in the member's language (new-look 87)
    def codes_page(names, lang='en'):
        mc = mock(me={'locale': lang})
        mc['tables']['businesses'] = [dict(koze, id=f'biz{i}', name=n, handle=f'biz{i}') for i, n in enumerate(names)]
        mc['tables']['work_emails'] = [dict(w1, id=f'w{i}', email=f'tim@b{i}.example', business_id=f'biz{i}', position=i) for i in range(len(names))]
        c, pg = ctx_for(mc, lang)
        pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
        pg.locator('main .settings .setact button').first.click(); pg.wait_for_timeout(300)
        d = pg.locator('dialog.codesdlg[open]')
        return c, pg, d, d.locator('button[type=submit]'), d.locator('label.ch:not(:has(.allcards)) input')
    FOUR = ['Box Brats', 'Koze Music', 'Loop Sync']
    for lang, two, three in (('en', 'Make new codes for Personal and Box Brats', 'Make new codes for Personal, Box Brats and Koze Music'),
                             ('es-419', 'Crear códigos nuevos para Personal y Box Brats', 'Crear códigos nuevos para Personal, Box Brats y Koze Music'),
                             ('ja', '個人、Box Bratsの新しいコードを作る', '個人、Box Brats、Koze Musicの新しいコードを作る')):
        c, pg, d, ok, boxes = codes_page(FOUR, lang)
        check(f'four cards in {lang}: nothing picked, greyed out', boxes.count() == 4 and ok.is_disabled(), boxes.count())
        boxes.nth(0).check(); boxes.nth(1).check(); said = ok.inner_text()
        check(f'two of four in {lang}', said == two, said)
        boxes.nth(2).check(); said = ok.inner_text()
        check(f'three of four in {lang}', said == three and not d.locator('input.allcards').is_checked(), said)
        # a long label wraps inside the pop-up
        check(f'three of four in {lang}: the button stays inside the pop-up', pg.evaluate("(() => { const d = document.querySelector('dialog.codesdlg'), b = d.querySelector('button[type=submit]'); return b.getBoundingClientRect().right <= d.getBoundingClientRect().right && b.scrollWidth <= b.clientWidth && d.scrollWidth <= d.clientWidth; })()"))
        if lang == 'en':
            ok.click(); pg.wait_for_timeout(500)
            check('three of four: new codes for those three only', rpcs(pg, 'new_card_codes') == [{'p_cards': ['card-p', 'card-w0', 'card-w1']}], rpcs(pg, 'new_card_codes'))
        c.close()
    c, pg, d, ok, boxes = codes_page([])
    check('one card: no tick for all cards', boxes.count() == 1 and d.locator('input.allcards').count() == 0 and ok.is_disabled())
    boxes.check(); check('one card: the button names it', ok.inner_text() == 'Make a new code for Personal' and ok.is_enabled(), ok.inner_text())
    c.close()

    # 8. Japanese and Spanish: settings renders with no missing words
    for lang, word in (('ja', '設定'), ('es-419', 'Ajustes')):
        ml = mock(me={'locale': lang}); ml['bizLinks'] = biz_links()
        c, pg = ctx_for(ml, lang)
        pg.goto(BASE + '/app/#/settings'); pg.wait_for_timeout(1200)
        txt = pg.locator('main').inner_text()
        check(f'settings in {lang}', word in txt and 'settings.' not in txt and 'bizlinks.' not in txt, txt[:100])
        wide = pg.evaluate('document.documentElement.scrollWidth > window.innerWidth + 1')
        check(f'settings fits the screen in {lang}', not wide)
        pg.screenshot(path=f'/tmp/k/settings_{lang}_{size}.png', full_page=True)
        c.close()
    b.close()
print('errors:', errs)
