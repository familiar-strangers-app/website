# Hints sit below their field everywhere, and screen readers read each hint with its field.
# On the main forms (profile, business, event, settings): every hint in a field comes after
# the control, is tied to it by aria-describedby, and isn't read again as part of its name.
# At desktop width the business name and role fields on the first-time form line up;
# at phone width nothing on these forms runs off the side.
from chrome import CHROME, BASE
from playwright.sync_api import sync_playwright
import json, sys
size = int(sys.argv[1]) if len(sys.argv) > 1 else 390
stub = open('tools/stub-supabase.js').read()
me = {'id':'u1','handle':'timbern','first_name':'Tim','last_name':'Bern','roles':'Connector','city':'Auckland','about':{},'locale':'en','interests':[],
      'searchable':True,'card_photo':False,'pass_on':False,'deleting_at':None,'avatar_path':None}
koze = {'id':'00000000-0000-4000-8000-0000000000b1','name':'Koze Music','handle':'koze','logo_path':None,'parent_id':None,'links':[]}
w1 = {'id':'00000000-0000-4000-8000-0000000000a1','profile_id':'u1','email':'tim@koze.com','title':'Partner','business_id':koze['id'],'position':0}
mock = {'session':{'user':{'id':'u1','email':'tim@example.com'}},
        'tables':{'profiles':[me],'profile_private':[{'id':'u1','channels':{},'card_shows':{}}],'work_emails':[w1],'businesses':[koze],
                  'business_members':[{'business_id':koze['id'],'profile_id':'u1','role':'admin'}]},
        'rpc':{'am_i_admin':False,'my_signup':None}}
errs = []
def check(name, ok, detail=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok else '  ' + str(detail)))
    if not ok: errs.append(name)

# Every hint that belongs to a field (a direct child of .f): where it sits and how it's read
AUDIT = """() => {
  const out = [];
  for (const hint of document.querySelectorAll('main .f > .hint')) {
    if (hint.hidden) continue;  // a status line that only shows once something is picked
    const f = hint.parentElement;
    let ctrls = [...f.querySelectorAll('input, select, textarea, [contenteditable=true]')].filter(c => c.type !== 'hidden' && !c.hidden);
    if (!ctrls.length) ctrls = [...f.querySelectorAll('button')];  // a picture field: its Choose button
    if (!ctrls.length) continue;
    const key = hint.textContent.slice(0, 40);
    const before = ctrls.some(c => hint.compareDocumentPosition(c) & Node.DOCUMENT_POSITION_FOLLOWING);
    const tied = !!hint.id && ctrls.some(c => (c.getAttribute('aria-describedby') || '').split(' ').includes(hint.id));
    // inside a <label>, the control must take its name from the label text alone, or the hint is read twice
    const lab = hint.closest('label');
    const twice = !!lab && ctrls.some(c => lab.contains(c) && !c.getAttribute('aria-labelledby') && !c.getAttribute('aria-label'));
    out.push({ key, before, tied, twice });
  }
  return out;
}"""

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)
    c = b.new_context(viewport={'width':size,'height':900})
    c.add_init_script('window.__MOCK=' + json.dumps(mock))
    c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.dismiss())

    pages = [('your name and photo', '#/profile/name'), ('a work email being edited', '#/profile/work'), ('business editor', '#/b/koze/edit'), ('event form', '#/b/koze/new-event'), ('settings', '#/settings')]
    total = 0
    for name, route in pages:
        pg.goto(BASE + '/app/' + route); pg.wait_for_timeout(1200)
        if route == '#/profile/work': pg.locator('.worktop + button').first.click(); pg.wait_for_timeout(300)
        rows = pg.evaluate(AUDIT); total += len(rows)
        # Settings has no field on the page since new-look 05 (its one box is in a pop-up, with no hint)
        check(f'{name}: has field hints to check', len(rows) > 0 or name == 'settings')
        check(f'{name}: every hint is below its field', not [r for r in rows if r['before']], [r['key'] for r in rows if r['before']])
        check(f'{name}: every hint is tied to its field', not [r for r in rows if not r['tied']], [r['key'] for r in rows if not r['tied']])
        check(f'{name}: no hint read twice', not [r for r in rows if r['twice']], [r['key'] for r in rows if r['twice']])
        over = pg.evaluate("document.documentElement.scrollWidth - document.documentElement.clientWidth")
        check(f'{name}: nothing runs off the side', over <= 0, over)
        pg.screenshot(path=f'/tmp/k/hints_{route.strip("#/").replace("/", "_")}_{size}.png', full_page=True)

    # the first-time form's work email: the business and the role there
    c.close(); c = b.new_context(viewport={'width':size,'height':900})
    new = json.loads(json.dumps(mock)); new['tables'].update(profiles=[], profile_private=[], work_emails=[], business_members=[]); new['rpc']['am_i_approved'] = True
    c.add_init_script('window.__MOCK=' + json.dumps(new))
    c.route('**/app/vendor/supabase-js-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body=stub))
    c.route('**/app/vendor/qrcode-*', lambda r: r.fulfill(status=200, content_type='application/javascript', body='export default {toCanvas(){}}'))
    c.route('https://fonts.googleapis.com/**', lambda r: r.abort())
    pg = c.new_page(); pg.on('pageerror', lambda e: errs.append('pageerror: ' + str(e))); pg.on('dialog', lambda d: d.dismiss())
    pg.goto(BASE + '/app/#/'); pg.wait_for_timeout(1200)
    if not pg.locator('.workrow').count(): pg.locator('.workedit > button').click(); pg.wait_for_timeout(300)
    rows = pg.evaluate(AUDIT); total += len(rows)
    check('first-time form: has field hints to check', len(rows) > 0)
    for r in rows: check(f'first-time form: "{r["key"]}" sits below its field, is read with it, and once', not r['before'] and r['tied'] and not r['twice'], r)
    row = pg.locator('.workrow .row').first
    bi, ti = row.locator('input').nth(0).bounding_box(), row.locator('input').nth(1).bounding_box()
    if size >= 900:
        check('business name and role sit on one line', abs(bi['y'] - ti['y']) <= 1 and ti['x'] > bi['x'], (bi, ti))
    else:
        check('business name and role stack on a phone', ti['y'] > bi['y'], (bi, ti))
    hint = row.locator('.hint').first
    check('business hint sits under the business name', hint.bounding_box()['y'] >= bi['y'] + bi['height'] - 1, (hint.bounding_box(), bi))
    name = pg.evaluate("el => { const id = el.getAttribute('aria-labelledby'); return id && document.getElementById(id).textContent }", row.locator('input').nth(0).element_handle())
    check('business name field keeps its own name', name and 'business' in name.lower() and len(name) < 30, name)
    print(size, 'hints checked:', total)
    print('errors:', errs)
    c.close(); b.close()
