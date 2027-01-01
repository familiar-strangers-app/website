"""What adminreports_check.py and adminholds_check.py share: the mock, opening App admin → Reports with it, and the short names
both use. Not a check itself. The size and SHOTS are read here, from the command line of whichever of the two is running."""
from chrome import BASE
from fake_audio import ON
import json, os, sys, copy
from datetime import datetime, timedelta
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
PHONE = W <= 700
asked, answer = [], {'yes': True}   # what the browser asked since the page was opened, and the answer it gets
SIZE = 'phone' if PHONE else 'desktop'
stub = open('tools/stub-supabase.js').read()
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + f'{W}: ' + name + ('' if ok else '  ' + str(info)[:400]))
    if not ok: errs.append(f'{W}: ' + name)
OWNER = {'listed': True, 'unlocked': True, 'staff': True, 'backoffice': True, 'kind': 'super'}
STAFF = {'listed': True, 'unlocked': True, 'staff': True, 'backoffice': False, 'kind': 'staff'}
now = datetime.now().replace(hour=9, minute=40, second=0, microsecond=0)
iso = lambda d: d.astimezone().isoformat()
def rep(i, about, frm, reason, at, **kw):
    return dict({'id': i, 'about': about, 'about_first': about.split(' ')[0], 'about_id': 'p-' + i, 'about_line': 'DJ · Auckland', 'avatar_path': None,
                 'from': frm, 'from_first': frm.split(' ')[0], 'reason': reason, 'note': None, 'sent_at': iso(at), 'opened': False, 'done': False, 'reported': 1, 'blocked_by': 0, 'can_reply': True}, **kw)
NOTE = 'Two rude replies to me on the SYNC board this week, after I’d asked Kit to stop.'
KIT = rep('r1', 'Kit Marlow', 'Ana Ruiz', 'unsafe', now, note=NOTE, reported=2, blocked_by=3)
MAX = rep('r2', 'Max Webb', 'Leo Park', 'pretending', now - timedelta(days=12), opened=True, done=True, about_line='Booker')
DEE = rep('r3', 'Dee Hart', 'Ray Cole', 'unwanted', now - timedelta(days=21), opened=True, done=True, about_line='', reported=4, blocked_by=1)
def mock(reports=(KIT, MAX, DEE), adm=OWNER, lang='en'):
    m = copy.deepcopy(base); m['rpc']['am_i_admin'] = True; m['adm'] = dict(adm); m['sounds'] = {m['session']['user']['id']: ON}; m['reports'] = copy.deepcopy(list(reports))
    for p in m['tables'].get('profiles', []): p['locale'] = lang
    return m
LIST = 'main .reportlist'
DONE_LOADING = LIST + ' [data-id], ' + LIST + ' .reportnone, ' + LIST + ' [role=alert]'
FAST = 'window.__dbTiming = { tries: 2, limitMs: 500, pauseMs: 50 };'
def open_page(b, m, hsh='#/admin/reports', init='', wait=DONE_LOADING):
    asked.clear(); answer['yes'] = True
    ctx = b.new_context(viewport={'width': W, 'height': 844 if PHONE else 900})
    ctx.add_init_script('window.__MOCK=' + json.dumps(m) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pg.set_default_timeout(6000); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.on('dialog', lambda d: (asked.append(d.message), d.accept() if answer['yes'] else d.dismiss()))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section', timeout=8000)
    if wait: pg.wait_for_selector(wait)
    pg.wait_for_timeout(300)
    return ctx, pg, pe
def shot(pg, state, name='Adminreports'):
    if os.environ.get('SHOTS'): pg.wait_for_timeout(150); pg.screenshot(path=os.path.join(os.environ['SHOTS'], f'{name}_{SIZE}{"-" + state if state else ""}.png'))
def closes(pg, name, pe, ctx): check(name + ': no page errors', not pe, pe); ctx.close()
rpcs = lambda pg, fn: [r.get('args') for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
words = lambda pg, sel: ' '.join(pg.locator(sel).first.inner_text().split())
ids = lambda pg: pg.evaluate("[...document.querySelectorAll('main .reportlist [data-id]')].map(e => e.dataset.id)")
row = lambda pg, i: words(pg, f'{LIST} [data-id="{i}"]')
chips = lambda pg: pg.locator('main .dt-chip:visible').all_inner_texts()
on = lambda pg: pg.locator('main .dt-chip[aria-pressed=true]').all_inner_texts()
chip = lambda pg, k: pg.locator(f'main .dt-chip[data-status="{k}"]')
name = lambda pg, i: pg.locator(f'{LIST} [data-id="{i}"] .reportname')
number = lambda pg: pg.evaluate("[...document.querySelectorAll('#side a[href=\"#/admin/reports\"] .navcount')].map(e => e.textContent).join()")
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
focus = lambda pg: pg.evaluate("(e => e.dataset.status || e.dataset.sort || (e.closest('[data-id]') || {dataset: {}}).dataset.id || e.getAttribute('aria-label') || e.textContent)(document.activeElement)")
DLG = 'dialog.reportdlg'
def opened(pg, i, wait='.reportfrom'): name(pg, i).click(); pg.wait_for_selector(DLG + ' ' + wait)
done = lambda pg: pg.locator(DLG + ' button', has_text='Mark as done')
reply = lambda pg: pg.locator(DLG + ' .replyto')
ASK = 'dialog.holdask'
def write(pg, text):   # press Reply, and type
    reply(pg).click(); pg.wait_for_selector(ASK); pg.wait_for_timeout(550)
    if text: pg.fill('#reply-message', text)
def let_go(pg):   # Escape, and yes to throwing the words away
    pg.keyboard.press('Escape'); pg.locator('.appdialog .btn.danger').click(); pg.wait_for_selector(ASK, state='detached')
RED = 'rgb(185, 28, 28)'
colour = lambda pg, sel: pg.locator(sel).first.evaluate('e => getComputedStyle(e).color')
def line_above(pg, what):   # why there's no reply: a line of its own, over the buttons (on a phone those two wrap, as they're drawn)
    at = pg.evaluate("[...document.querySelectorAll('dialog.reportdlg .reportend > *')].map(e => [e.className, e.getBoundingClientRect()]).filter(([, r]) => r.height).map(([c, r]) => [c, Math.round(r.top), Math.round(r.bottom), Math.round(r.width)])")
    line, rest = [x for x in at if 'noreply' in x[0]], [x for x in at if 'noreply' not in x[0]]
    check(what + ': why there’s no reply is on its own line above the buttons', len(line) == 1 and len(rest) == 2 and all(x[1] >= line[0][2] for x in rest) and (PHONE or rest[0][1] == rest[1][1]), at)
send = lambda pg: pg.locator(ASK + ' .reportend .btn:not(.ghost)')
sent = lambda pg: [[a['p_report'], a['p_message']] for a in rpcs(pg, 'admin_report_reply')]
sends = lambda pg: len({a['p_id'] for a in rpcs(pg, 'admin_report_reply')})
kept = lambda pg, i='r1': pg.evaluate("i => (window.__MOCK.reports.find(r => r.id === i).replies || []).map(r => r.message)", i)
def go(pg, to): pg.evaluate('h => { location.hash = h; }', to); pg.wait_for_timeout(600)
# an account on hold, in both files
PUT = 'dialog.holdask'
ask = lambda pg, who='Kit': pg.locator(DLG + ' .puthold', has_text=f'Put {who} on hold').click()
press = lambda pg, w, sel=PUT: pg.locator(sel + ' button', has_text=w)
holds = lambda pg: rpcs(pg, 'admin_hold_put')
HELD = lambda since='today', email='': f'Kit’s account is on hold Since {since}. Kit can sign in, but only sees that the account’s on hold. {email}Take it off hold Close the account'
GOES = 'We’re emailing Kit the reason. '
def write_hold(pg, text):   # press Put on hold, and type
    pg.locator(DLG + ' .puthold').click(); pg.wait_for_selector(ASK); pg.wait_for_timeout(550)
    if text: pg.fill('#hold-message', text)
