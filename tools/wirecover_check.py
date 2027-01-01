# News wire W5c: Admin → This week's cover and Admin → Taste makers (canvas artboard 20). Uses ui_check's mock.
#  - the cover page lists last week's promos, the automatic pick pre-chosen; sort chips; Find another promo
#  - Set as cover sends the week, the promo and the optional line; past covers say who picked them
#  - Everything leads with this week's cover and its line, and doesn't show it twice
#  - The inbox links a cover reminder to the cover page
#  - Weekly issue switch in the holding pen (off by default); the cover page says when it's off
#  - Taste makers: 30 / 90 days, Not tagged yet first, a member's detail with role chips that save at once
# python3 tools/wirecover_check.py [width]
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys, copy
src = open('tools/ui_check.py').read().split('W=int')[0]
ns = {}; exec(src, ns); base = ns['mock']
W = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
IMG = 'img/0b0c8f0e-1f2a-4c3d-9e8f-123456789abc.webp'
P1, P2, P3 = '11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', '33333333-3333-4333-8333-333333333333'
U1 = '44444444-4444-4444-8444-444444444444'
biz = {'id': 'b9', 'name': 'Northside Records', 'handle': 'northside', 'logo_path': None}
def promo(i, title, into, **k):
    d = {'id': i, 'title': title, 'summary': None, 'published_at': '2026-12-03T03:00:00Z', 'audience': 'open', 'business': biz, 'sender_name': None,
         'cover': None, 'my_reaction': None, 'newcomer': False, 'into_it': into, 'unclaimed': False}
    d.update(k); return d
cands = [promo(P1, 'Ana Ruiz — Night Bus', 12, cover={'path': IMG, 'width': 600, 'height': 400}, newcomer=True),
         promo(P2, 'Winter cues', 7, business=None, sender_name='Kōen Promotion', unclaimed=True)]
cover_data = {'week': '2026-12-07', 'deadline': '2026-12-13T10:59:00Z', 'current': {'week': '2026-11-30', 'line': 'Late-night radio staple.', 'automatic': False,
              'picked_by': 'Tim Bern', 'picked_at': '2026-11-29T01:00:00Z', 'promo': promo(P3, 'Stems for the team', 4)},
              'next': None, 'auto_id': P1, 'candidates': cands, 'results': [], 'weekly': {'on': True, 'from': '2026-11-30', 'at': '2026-11-25T01:00:00Z', 'by': 'Familiar Strangers'}}
tms = {'total': 2, 'untagged': 2, 'taste_makers': 1, 'rows': [
    {'id': U1, 'handle': 'mika', 'name': 'Mika Sato', 'line': 'Music supervisor', 'avatar_path': None, 'reach': 40, 'reacted': 22, 'into_it': 18, 'notes': 5, 'rate': 55,
     'member_roles': [], 'top': ['indie', 'night']},
    {'id': 'u2', 'handle': 'ben', 'name': 'Ben Ortiz', 'line': None, 'avatar_path': None, 'reach': 30, 'reacted': 3, 'into_it': 2, 'notes': 0, 'rate': 10,
     'member_roles': [], 'top': []}]}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok: errs.append(name + (' :: ' + str(info)[:300] if info else ''))
def open_page(b, mock, hsh, init=''):
    ctx = b.new_context(viewport={'width': W, 'height': 900}, timezone_id='Pacific/Auckland')
    ctx.add_init_script('window.__MOCK=' + json.dumps(mock) + ';' + init)
    ctx.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    ctx.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    ctx.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = ctx.new_page(); pe = []; pg.on('pageerror', lambda e: pe.append(str(e)))
    pg.goto(BASE + '/app/' + hsh); pg.wait_for_selector('main section, main article, main form', timeout=8000); pg.wait_for_timeout(600)
    return ctx, pg, pe
rpcs = lambda pg, fn: [r['args'] for r in pg.evaluate('window.__rpcs || []') if r['fn'] == fn]
nowide = lambda pg: pg.evaluate('document.documentElement.scrollWidth') <= W + 1
with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    m = copy.deepcopy(base)
    m['rpc']['admin_wire_cover'] = cover_data
    m['rpc']['admin_wire_cover_set'] = None
    m['rpc']['admin_wire_covers_past'] = [{'week': '2026-11-30', 'line': 'Late-night radio staple.', 'automatic': False, 'picked_by': 'Tim Bern', 'promo': promo(P3, 'Stems for the team', 4)},
                                          {'week': '2026-11-23', 'line': None, 'automatic': True, 'picked_by': None, 'promo': promo(P2, 'Winter cues', 9)}]
    m['rpc']['admin_taste_makers'] = tms
    m['rpc']['admin_set_role'] = None

    # Admin page has both new buttons
    ctx, pg, pe = open_page(b, m, '#/admin')
    check('admin: This week’s cover and Taste makers buttons', pg.locator('a[href="#/admin/wire/cover"]').count() == 1 and pg.locator('a[href="#/admin/wire/tastemakers"]').count() == 1)
    errs.extend(pe); ctx.close()

    ctx, pg, pe = open_page(b, m, '#/admin/wire/cover')
    pg.wait_for_selector('.coverpick', timeout=5000)
    txt = pg.locator('main').inner_text()
    check('cover: asked once, sorted by into it', rpcs(pg, 'admin_wire_cover') == [{'p_sort': 'into_it', 'p_q': None}], rpcs(pg, 'admin_wire_cover'))
    check('cover: both candidates listed with counts', pg.locator('.coverpick').count() == 2 and '12 into it' in txt and '7 into it' in txt, txt[:400])
    check('cover: the automatic pick is chosen and marked', pg.locator(f'input[name=cover][value="{P1}"]').is_checked() and pg.locator('.coverpick .pill').count() == 1)
    check('cover: new and unclaimed labels', 'New on the wire' in txt or pg.locator('.coverpick').first.inner_text().count('·') >= 2, txt[:400])
    check('cover: sort chips', pg.locator('a.chip[href^="#/admin/wire/cover/"]').count() >= 2 and pg.locator('a.chip.on[href="#/admin/wire/cover/into_it"]').count() == 1)
    check('cover: showing now, picked by', 'Stems for the team' in txt and 'Picked by Tim Bern' in txt and 'Late-night radio staple.' in txt, txt)
    check('cover: past covers link', pg.locator('a[href="#/admin/wire/covers"]').count() == 1)
    pg.screenshot(path=f'/tmp/k/wirecover_{W}.png', full_page=True)
    check('cover: no sideways scrolling', nowide(pg))
    # Find another promo
    pg.locator('.coverfind summary').click()
    pg.locator('.coverfind input[type=search]').fill('night')
    pg.locator('.coverfind button').click(); pg.wait_for_timeout(300)
    check('cover: find asks with the words', rpcs(pg, 'admin_wire_cover')[-1:] == [{'p_sort': 'into_it', 'p_q': 'night'}], rpcs(pg, 'admin_wire_cover'))
    check('cover: find with no results says so', pg.locator('.coverfind li.hint').count() == 1)
    # pick the second, add a line, set
    pg.locator(f'input[name=cover][value="{P2}"]').check()
    pg.locator('#coverline').fill('  Cold, bright and short.  ')
    pg.get_by_role('button', name='Set as cover').click(); pg.wait_for_timeout(500)
    check('cover: set sends week, promo and trimmed line', rpcs(pg, 'admin_wire_cover_set') == [{'p_week': '2026-12-07', 'p_promo': P2, 'p_line': 'Cold, bright and short.'}], rpcs(pg, 'admin_wire_cover_set'))
    check('cover: page reloads after setting', len(rpcs(pg, 'admin_wire_cover')) >= 3)
    errs.extend(pe); ctx.close()

    # Next week already set: says so and pre-picks it
    m3 = copy.deepcopy(m); m3['rpc']['admin_wire_cover'] = dict(cover_data, next={'week': '2026-12-07', 'line': 'Hi', 'automatic': False, 'picked_by': 'Tim Bern', 'promo': cands[1]})
    ctx, pg, pe = open_page(b, m3, '#/admin/wire/cover/newcomers')
    pg.wait_for_selector('.coverpick', timeout=5000)
    check('cover: set already — picked one chosen, no auto pill', pg.locator(f'input[name=cover][value="{P2}"]').is_checked() and pg.locator('.coverpick .pill').count() == 0)
    check('cover: line filled in', pg.locator('#coverline').input_value() == 'Hi')
    check('cover: newcomers sort asked', rpcs(pg, 'admin_wire_cover')[0] == {'p_sort': 'newcomers', 'p_q': None}, rpcs(pg, 'admin_wire_cover'))
    errs.extend(pe); ctx.close()

    # Past covers
    ctx, pg, pe = open_page(b, m, '#/admin/wire/covers')
    pg.wait_for_selector('.wirerow', timeout=5000)
    txt = pg.locator('main').inner_text()
    check('past: asked from the newest', rpcs(pg, 'admin_wire_covers_past') == [{'p_before': None}], rpcs(pg, 'admin_wire_covers_past'))
    check('past: who picked it, or automatic', 'Picked by Tim Bern' in txt and 'Went up automatically' in txt, txt)
    check('past: links to the promo', pg.locator(f'a[href="#/wire/p/{P3}/feed"]').count() == 1)
    check('past: no Older with fewer than 20', pg.locator('main button', has_text='Older').is_visible() is False)
    errs.extend(pe); ctx.close()

    # Everything: the cover leads, with its line, and isn't repeated
    mf = copy.deepcopy(m)
    mf['rpc']['wire_feed'] = [promo(P1, 'Ana Ruiz — Night Bus', 0), promo(P2, 'Winter cues', 0)]
    mf['rpc']['wire_cover_now'] = {'week': '2026-12-07', 'line': 'Cold, bright and short.', 'promo': promo(P2, 'Winter cues', 0)}
    ctx, pg, pe = open_page(b, mf, '#/wire/everything')
    pg.wait_for_selector('.wirecard', timeout=5000)
    first = pg.locator('.wirecard').first
    check('everything: the cover leads, labelled', 'Winter cues' in first.inner_text() and 'this week’s cover' in first.inner_text().lower(), first.inner_text())
    check('everything: the cover line shows', pg.locator('.wirecoverline').inner_text() == '“Cold, bright and short.”')
    check('everything: the cover isn’t shown twice', pg.locator('.wirecard').count() == 2)
    check('everything: asked for the cover once', len(rpcs(pg, 'wire_cover_now')) == 1)
    pg.screenshot(path=f'/tmp/k/wirecoverfeed_{W}.png', full_page=True)
    check('everything: no sideways scrolling', nowide(pg))
    errs.extend(pe); ctx.close()
    # older pages don't ask for the cover; no cover means the plain list
    ctx, pg, pe = open_page(b, mf, '#/wire/everything/' + '2026-12-01T00%3A00%3A00Z')
    pg.wait_for_selector('.wirecard', timeout=5000)
    check('everything: older page doesn’t ask for the cover', rpcs(pg, 'wire_cover_now') == [] and pg.locator('.wirecoverline').count() == 0)
    errs.extend(pe); ctx.close()

    # The inbox: a cover reminder opens the cover page
    mu = copy.deepcopy(m)
    mu['rpc']['my_notifications'] = [{'id': 9, 'kind': 'wire_cover_due', 'created_at': '2026-12-05T21:00:00+00:00', 'seen': False, 'count': 1, 'others': 0}]
    ctx, pg, pe = open_page(b, mu, '#/notes')
    pg.wait_for_timeout(500)
    check('inbox: cover reminder links to the cover page, from its line and its button', pg.locator('main .msg a[href="#/admin/wire/cover"]').count() == 2 and 'Pick Monday’s cover' in pg.locator('main').inner_text(), pg.locator('main').inner_text()[:300])
    errs.extend(pe); ctx.close()

    # Taste makers
    ctx, pg, pe = open_page(b, m, '#/admin/wire/tastemakers')
    pg.wait_for_selector('.tmtable', timeout=5000)
    txt = pg.locator('main').inner_text()
    check('tm: 90 days, not tagged yet, by reach', rpcs(pg, 'admin_taste_makers') == [{'p_days': 90, 'p_filter': 'untagged', 'p_sort': 'reach', 'p_dir': 'desc', 'p_limit': 50, 'p_offset': 0}], rpcs(pg, 'admin_taste_makers'))
    check('tm: filter chips with counts', 'Not tagged yet (2)' in txt and pg.locator('a.chip.on[href="#/admin/wire/tastemakers/90/untagged"]').count() == 1, txt[:300])
    check('tm: 30 / 90 day switch', pg.locator('a[href="#/admin/wire/tastemakers/30/untagged"]').count() == 1)
    check('tm: rows with reach, reacted and notes', pg.locator('.tmtable tbody tr').count() == 2 and '40' in pg.locator('.tmtable tbody tr').first.inner_text() and '22' in pg.locator('.tmtable tbody tr').first.inner_text())
    check('tm: no More when all shown', pg.locator('main button', has_text='More').is_visible() is False)
    check('tm: never shows an email', '@example' not in txt and '.com' not in txt, txt)
    pg.locator('.tmtable tbody tr').first.locator('button.link').click(); pg.wait_for_timeout(300)
    d = pg.locator('.tmdetail').inner_text()
    check('tm: detail shows rate and top tags', '55' in d and 'indie, night' in d, d)
    chip = pg.locator('.tmdetail button.chip').first
    check('tm: role chips start off', chip.get_attribute('aria-pressed') == 'false' and pg.locator('.tmdetail button.chip').count() >= 2)
    chip.click(); pg.wait_for_timeout(300)
    sr = rpcs(pg, 'admin_set_role')
    check('tm: a role chip saves at once', len(sr) == 1 and sr[0]['p_profile'] == U1 and sr[0]['p_on'] is True, sr)
    check('tm: the chip shows on', pg.locator('.tmdetail button.chip').first.get_attribute('aria-pressed') == 'true')
    pg.screenshot(path=f'/tmp/k/tastemakers_{W}.png', full_page=True)
    check('tm: no sideways scrolling', nowide(pg))
    errs.extend(pe); ctx.close()

    # 30 days, all members, with More
    mt = copy.deepcopy(m); mt['rpc']['admin_taste_makers'] = dict(tms, total=60)
    ctx, pg, pe = open_page(b, mt, '#/admin/wire/tastemakers/30/all')
    pg.wait_for_selector('.tmtable', timeout=5000)
    check('tm: 30 days, all', rpcs(pg, 'admin_taste_makers')[0]['p_days'] == 30 and rpcs(pg, 'admin_taste_makers')[0]['p_filter'] == 'all')
    pg.locator('main button', has_text='More').click(); pg.wait_for_timeout(300)
    check('tm: More asks from the next offset', rpcs(pg, 'admin_taste_makers')[-1]['p_offset'] == 2, rpcs(pg, 'admin_taste_makers'))
    errs.extend(pe); ctx.close()

    # The weekly issue switch: off by default, next to auto-publish; turning it on asks first and shows from when
    mw = copy.deepcopy(m)
    mw['rpc']['admin_wire_counts'] = {'unknown': 0, 'forward': 0, 'failed_check': 0, 'drafts': 0, 'problems': 0, 'ignored': 0, 'working': 0,
                                      'auto_publish': False, 'weekly': {'on': False, 'from': None, 'at': None, 'by': None}}
    mw['rpc']['admin_wire_pen'] = []
    mw['rpc']['admin_wire_set_weekly'] = {'on': True, 'from': '2026-12-14', 'at': '2026-12-07T09:00:00Z', 'by': 'Familiar Strangers'}
    ctx, pg, pe = open_page(b, mw, '#/admin/wire')
    box = pg.locator('#wire-weekly')
    check('pen: weekly switch shows, off', box.count() == 1 and not box.is_checked() and 'Off' in pg.locator('.wireweekly').inner_text())
    asked = []; pg.on('dialog', lambda d: (asked.append(d.message), d.accept()))
    box.click(); pg.wait_for_timeout(400)
    check('pen: turning on asks first and saves', len(asked) == 1 and rpcs(pg, 'admin_wire_set_weekly') == [{'p_on': True}], rpcs(pg, 'admin_wire_set_weekly'))
    check('pen: says from next Monday and who changed it', '14' in pg.locator('.wireweekly').inner_text() and 'Familiar Strangers' in pg.locator('.wireweekly').inner_text())
    check('pen: fits the screen', nowide(pg))
    check('pen: no page errors', not pe, pe)
    ctx.close()
    # The cover page while the weekly issue is off: no picker, a way to the switch
    mo = copy.deepcopy(m); mo['rpc']['admin_wire_cover'] = dict(cover_data, weekly={'on': False, 'from': None, 'at': None, 'by': None})
    ctx, pg, pe = open_page(b, mo, '#/admin/wire/cover')
    check('cover off: says so, no picker', pg.locator('.coverform').count() == 0 and pg.locator('a[href="#/admin/wire"]').count() >= 1
          and 'off' in pg.locator('.wirecoverpage').inner_text().lower())
    check('cover off: no page errors', not pe, pe)
    ctx.close()
    b.close()
print('errors:', errs)
sys.exit(1 if errs else 0)
