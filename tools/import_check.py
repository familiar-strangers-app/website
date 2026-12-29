# Ticket 21: Add people on Business contacts (bizimport.js; business_contact_add, business_contacts_import and
# business_imports_list in 20261209153442_directory_no_spam.sql). Uses bizcontacts_check's mock.
#  - the CSV reader on its own: quoted commas, doubled quotes, line breaks inside quotes, CRLF, a byte order mark, empty
#    lines, semicolons, a missing email, which row is headings and which column is which
#  - admins only: the team never sees Add people, and the database refuses the team
#  - one person by hand (name and email): added, already on the list, skipped (one wording that never says which
#    reason), a bad email caught before anything is sent; the list reloads and shows them added by you, by hand
#  - a spreadsheet: CSV only (a spreadsheet's own file is turned away with how to save it), up to 1,000 rows said
#    above, the hint below the field; columns pre-guessed from the headings and changeable; a preview (a dry run) with
#    the counts and the rows that can't be read; nothing saved before Confirm (Cancel and Back save nothing); "the whole
#    team will see"; "list only for now"; Confirm saves, the list reloads, imported people show added by you from the file
#  - past imports: when, who, the file (or one at a time) and the counts, never an address
#  - the daily limit (FS430) and more than 1,000 rows: plain messages, nothing saved
# FS_TEST_PORT=<port> python3 tools/import_check.py [width]
from playwright.sync_api import sync_playwright
import json, sys, copy
exec(open('tools/bizcontacts_check.py').read().split('with sync_playwright() as p:')[0])
errs.clear()
lastrpc = lambda pg, fn: (rpcs(pg, fn) or [None])[-1]
def add_menu(pg, key):
    pg.locator('main .bimp-btn').click(); pg.wait_for_timeout(150)
    pg.locator(f'main .bimp-menu [data-add="{key}"]').click(); pg.wait_for_timeout(300)
def choose(pg, name, text, mime='text/csv'):
    data = text if isinstance(text, bytes) else text.encode('utf-8')
    pg.set_input_files('dialog.bimpfile input.bimp-file', files=[{'name': name, 'mimeType': mime, 'buffer': data}]); pg.wait_for_timeout(300)
okbtn = lambda pg: dlg(pg).locator('button[type=submit]')
dtext = lambda pg: ' '.join(dlg(pg).inner_text().split())
stored = lambda pg: pg.evaluate('JSON.stringify(window.__MOCK.bizContacts)')
CSV = ('﻿Full name,Email,City\r\n'
       '"Ruiz, Ana",ana@new.test,Lisbon\r\n'
       '\r\n'
       'Ben Okafor,not-an-email,Lagos\r\n'
       '"Cy ""DJ"" Park",cy@new.test,Seoul\r\n'
       'Jo again,JO@example.com,Auckland\r\n'
       'Ana twice,ana@new.test,\r\n'
       'Blocked person,blocked@new.test,\r\n'
       'No email,,\r\n')

with sync_playwright() as p:
    b = p.chromium.launch(**CHROME)

    # 1. The CSV reader, on its own
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    res = pg.evaluate(r'''import('./bizimport.js').then(m => {
      const P = s => m.parseCsv(s).map(r => r.slice());
      const L = s => m.parseCsv(s).map(r => r.line);
      const g = s => { const rows = m.parseCsv(s), hd = m.looksLikeHeader(rows), c = m.guessColumns(rows, hd); return { hd, c, picked: m.pickRows(rows, hd, c).map(r => [r.name, r.email]) }; };
      return {
        quoted: P('name,email\n"Ruiz, Ana",ana@x.test'),
        doubled: P('"He said ""hi""",x\n"two\nlines",y'),
        crlf: P('a,b\r\nc,d\r\n'),
        cr: P('a,b\rc,d'),
        bom: P('﻿name,email\nA,a@x.test'),
        empty: P('a,b\n\n\nc,d\n,\n  \n'), emptyLines: L('a,b\n\n\nc,d\n,\n'),
        multiLines: L('"x\ny",1\nz,2'),
        semi: P('name;email\n"A; B";a@x.test'),
        tab: P('name\temail\nA\ta@x.test'),
        noEnd: (() => { try { m.parseCsv('a,b\n"c,d\ne'); return 'no error'; } catch (e) { return [e.code, e.line]; } })(),
        steadySemi: P('Name;Notes, more, still;Email\nA;x;a@x.test\n\nB;y, z;b@x.test'),
        steadyComma: P('Name,Email\n"A; B; C",a@x.test\nD,d@x.test'),
        missing: g('Name,Email\nAna,\nBen,ben@x.test'),
        swapped: g('Email Address,Full Name\na@x.test,Ana'),
        firstLast: g('First name,Last name,E-mail\nAna,Ruiz,a@x.test'),
        noHeader: g('Ana,ana@x.test\nBen,ben@x.test'),
        spanish: g('Nombre;Correo\nAna;a@x.test'),
        nothing: P(''), blanks: P('\n\r\n,,\n')
      }; })''')
    check('quoted commas stay in one cell', res['quoted'] == [['name', 'email'], ['Ruiz, Ana', 'ana@x.test']], res['quoted'])
    check('doubled quotes and line breaks inside quotes', res['doubled'] == [['He said "hi"', 'x'], ['two\nlines', 'y']], res['doubled'])
    check('CRLF line ends', res['crlf'] == [['a', 'b'], ['c', 'd']], res['crlf'])
    check('CR line ends', res['cr'] == [['a', 'b'], ['c', 'd']], res['cr'])
    check('a byte order mark is dropped', res['bom'][0] == ['name', 'email'], res['bom'])
    check('empty lines are left out, line numbers kept', res['empty'] == [['a', 'b'], ['c', 'd']] and res['emptyLines'] == [1, 4], [res['empty'], res['emptyLines']])
    check('a line break inside quotes counts toward the line number', res['multiLines'] == [1, 3], res['multiLines'])
    check('semicolon CSV', res['semi'] == [['name', 'email'], ['A; B', 'a@x.test']], res['semi'])
    check('tab-separated', res['tab'] == [['name', 'email'], ['A', 'a@x.test']], res['tab'])
    check('a file ending inside a quote names the line the quote opened on', res['noEnd'] == ['open_quote', 2], res['noEnd'])
    check('the separator that gives every line the same columns wins, not the first line\'s most', res['steadySemi'] == [['Name', 'Notes, more, still', 'Email'], ['A', 'x', 'a@x.test'], ['B', 'y, z', 'b@x.test']], res['steadySemi'])
    check('commas stay the separator when quoted cells hold semicolons', res['steadyComma'] == [['Name', 'Email'], ['A; B; C', 'a@x.test'], ['D', 'd@x.test']], res['steadyComma'])
    check('a missing email stays empty (the database calls it not valid)', res['missing'] == {'hd': True, 'c': {'email': '1', 'name': '0'}, 'picked': [['Ana', ''], ['Ben', 'ben@x.test']]}, res['missing'])
    check('columns guessed from headings in any order', res['swapped']['c'] == {'email': '0', 'name': '1'} and res['swapped']['picked'] == [['Ana', 'a@x.test']], res['swapped'])
    check('first and last name joined', res['firstLast']['c'] == {'email': '2', 'name': '0+1'} and res['firstLast']['picked'] == [['Ana Ruiz', 'a@x.test']], res['firstLast'])
    check('no heading row: found from the emails', res['noHeader'] == {'hd': False, 'c': {'email': '1', 'name': '0'}, 'picked': [['Ana', 'ana@x.test'], ['Ben', 'ben@x.test']]}, res['noHeader'])
    check('Spanish headings', res['spanish']['c'] == {'email': '1', 'name': '0'}, res['spanish'])
    check('an empty file has no rows', res['nothing'] == [] and res['blanks'] == [], [res['nothing'], res['blanks']])
    ctx.close()

    # 2. Admins only: the team doesn't see Add people, and the database refuses them
    ctx, pg = open_page(b, mock(role='team'), '#/b/northside/contacts')
    check('the team has no Add people', pg.locator('main .bimp-btn').count() == 0 and 'Add people' not in pg.locator('main').inner_text())
    res = pg.evaluate("""import('./vendor/supabase-js-2.49.4.js').then(async m => { const c = m.createClient();
      const a = await c.rpc('business_contacts_import', { p_business: '%s', p_rows: [{ name: 'X', email: 'x@x.test' }], p_file_name: 'x.csv', p_dry_run: true });
      const b = await c.rpc('business_contact_add', { p_business: '%s', p_name: 'X', p_email: 'x@x.test' });
      const d = await c.rpc('business_imports_list', { p_business: '%s' });
      return [a.error && a.error.code, b.error && b.error.code, d.error && d.error.code]; })""" % (BIZ, BIZ, BIZ))
    check('the database refuses the team (42501)', res == ['42501', '42501', '42501'], res)
    ctx.close()

    # 3. One person, as an admin
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    btn = pg.locator('main .pagehead .bimp-btn')
    check('admins have Add people beside the heading', btn.count() == 1 and 'Add people' in btn.inner_text())
    btn.click(); pg.wait_for_timeout(150)
    items = [' '.join(x.split()) for x in pg.locator('main .bimp-menu [data-add]').all_inner_texts()]
    check('two ways in, and past imports', items == ['One person', 'From a spreadsheet (CSV)', 'Past imports'], items)
    pg.keyboard.press('Escape'); pg.wait_for_timeout(150)
    add_menu(pg, 'one')
    check('an app dialog for one person', dlg(pg).count() == 1 and dlg(pg).locator('h2').text_content() == 'Add one person', dtext(pg) if dlg(pg).count() else '')
    t_ = dtext(pg)
    check('it says the team will see them, and list only for now', 'Your team will see these names. Only admins and you will see the emails.' in t_ and 'Inviting people who aren’t on the app from here comes later.' in t_, t_)
    dlg(pg).locator('input[name=name]').fill('Dee Lane'); dlg(pg).locator('input[name=email]').fill('dee@'); okbtn(pg).click(); pg.wait_for_timeout(300)
    check('a bad email is caught before anything is sent', 'That email doesn’t look right.' in dtext(pg) and not rpcs(pg, 'business_contact_add'), dtext(pg))
    dlg(pg).locator('input[name=email]').fill('ola@example.com'); okbtn(pg).click(); pg.wait_for_timeout(400)
    check('already on the list: says so and stays open', 'Dee Lane is already in Business contacts.' in dtext(pg), dtext(pg))
    pg.evaluate("window.__MOCK.importSkip = ['blocked@new.test']")
    dlg(pg).locator('input[name=email]').fill('blocked@new.test'); okbtn(pg).click(); pg.wait_for_timeout(400)
    t_ = dtext(pg)
    check('skipped: one wording, never which reason', 'This person can’t be added: the address is blocked, they’ve chosen not to hear from Northside Records, or they’re a member who has no link with you yet.' in t_, t_)
    dlg(pg).locator('input[name=email]').fill('dee@new.test'); okbtn(pg).click(); pg.wait_for_timeout(900)
    check('the call: the business, the name and the email', lastrpc(pg, 'business_contact_add') == {'p_business': BIZ, 'p_name': 'Dee Lane', 'p_email': 'dee@new.test'}, lastrpc(pg, 'business_contact_add'))
    check('one person: the dialog closes and says so', dlg(pg).count() == 0 and 'Added Dee Lane to Business contacts.' in lastflash(pg), lastflash(pg))
    dee = [x for x in pg.evaluate("[...document.querySelectorAll('[data-table^=bizcontacts] [data-id]')].map(e => e.dataset.id + '|' + e.innerText)") if 'Dee Lane' in x]
    check('the list reloads with them, added by you, by hand', len(dee) == 1 and 'Added by Tim Bern' in dee[0] and 'by hand' in dee[0] and 'Not on the app' in dee[0], dee)
    check('fits the screen', nowide(pg))

    # 4. A spreadsheet: choose, check the columns, preview, Back, preview again, Confirm
    add_menu(pg, 'file')
    t_ = dtext(pg)
    check('an app dialog for a spreadsheet', dlg(pg).locator('h2').text_content() == 'Add people from a spreadsheet', t_)
    check('up to 1,000 a file, said plainly above the file', dlg(pg).locator('.bimp-max').inner_text().startswith('Up to 1,000 people a file.')
          and pg.evaluate("(() => { const d = document.querySelector('dialog.bimpfile'); return d.querySelector('.bimp-max').compareDocumentPosition(d.querySelector('input.bimp-file')) & 4; })()") == 4)
    hint = pg.evaluate("(() => { const i = document.querySelector('dialog.bimpfile input.bimp-file'), h = i.closest('label').querySelector('.hint'); return h && (i.compareDocumentPosition(h) & 4) ? h.textContent : null; })()")
    check('"Save your spreadsheet as CSV first" below the field', hint == 'Save your spreadsheet as CSV first.', hint)
    check('CSV only', dlg(pg).locator('input.bimp-file').get_attribute('accept') == '.csv,text/csv')
    okbtn(pg).click(); pg.wait_for_timeout(200)
    check('Preview with no file asks for one', 'Choose a CSV file first.' in dtext(pg) and not rpcs(pg, 'business_contacts_import'), dtext(pg))
    choose(pg, 'export.xlsx', b'PK\x03\x04\x14\x00\x06\x00rest', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
    check('a spreadsheet\'s own file: how to save it as CSV', 'Save it as CSV first' in dtext(pg) and dlg(pg).locator('.bimp-cols').count() == 0, dtext(pg))
    choose(pg, 'list.csv', CSV)
    check('the rows are counted (headings left out)', '7 rows in this file.' in dtext(pg), dtext(pg))
    check('the heading row is found', dlg(pg).locator('.bimp-header input').is_checked())
    sel = lambda k: dlg(pg).locator(f'select[name={k}]')
    check('columns pre-guessed from the headings', sel('name').input_value() == '0' and sel('email').input_value() == '1'
          and sel('email').locator('option:checked').inner_text() == 'Email', [sel('name').input_value(), sel('email').input_value()])
    check('the first rows as they\'ll be read', 'Ruiz, Ana · ana@new.test' in dtext(pg) and 'Cy "DJ" Park · cy@new.test' in dtext(pg), dtext(pg))
    sel('name').select_option('2'); pg.wait_for_timeout(150)
    check('the name column can be changed', 'Lisbon · ana@new.test' in dtext(pg), dtext(pg))
    sel('name').select_option('0'); pg.wait_for_timeout(150)
    before = stored(pg); runs = pg.evaluate('(window.__MOCK.bizImports || []).length')
    okbtn(pg).click(); pg.wait_for_timeout(700)
    a = lastrpc(pg, 'business_contacts_import') or {}
    check('the preview is a dry run of every row, with the file name', a.get('p_dry_run') is True and a.get('p_file_name') == 'list.csv' and a.get('p_business') == BIZ
          and a.get('p_rows') == [{'name': 'Ruiz, Ana', 'email': 'ana@new.test'}, {'name': 'Ben Okafor', 'email': 'not-an-email'}, {'name': 'Cy "DJ" Park', 'email': 'cy@new.test'},
                                  {'name': 'Jo again', 'email': 'JO@example.com'}, {'name': 'Ana twice', 'email': 'ana@new.test'}, {'name': 'Blocked person', 'email': 'blocked@new.test'},
                                  {'name': 'No email', 'email': ''}], a)
    t_ = dtext(pg)
    check('the counts', 'Will be added: 2' in t_ and 'Already in Business contacts: 2' in t_ and 'Not valid: 2' in t_, t_)
    check('skipped, in the agreed words', 'Skipped: 1. This person can’t be added: the address is blocked, they’ve chosen not to hear from Northside Records, or they’re a member who has no link with you yet.' in t_, t_)
    inval = [' '.join(x.split()) for x in dlg(pg).locator('.bimp-invalid li').all_inner_texts()]
    check('the rows that can\'t be read, by their line in the file', inval == ['Line 4: “not-an-email” isn’t an email', 'Line 9: “—” isn’t an email'], inval)
    check('who will see these, before Confirm', 'Your team will see these names. Only admins and you will see the emails.' in t_, t_)
    check('list only for now', 'For now this adds them to Business contacts. Inviting people who aren’t on the app from here comes later.' in t_, t_)
    check('nothing saved by the preview', stored(pg) == before and pg.evaluate('(window.__MOCK.bizImports || []).length') == runs)
    check('Confirm says how many', okbtn(pg).inner_text().strip() == 'Add 2 people', okbtn(pg).inner_text())
    dlg(pg).locator('.bimp-back').click(); pg.wait_for_timeout(200)
    check('Back returns to the columns, still set', dlg(pg).locator('.bimp-cols').is_visible() and sel('email').input_value() == '1' and okbtn(pg).inner_text().strip() == 'Preview')
    okbtn(pg).click(); pg.wait_for_timeout(700)
    dry = lastrpc(pg, 'business_contacts_import') or {}
    check('preview again: still a dry run, nothing saved', dry.get('p_dry_run') is True and stored(pg) == before)
    if PHONE: check('phone: the dialog fits', nowide(pg) and pg.evaluate("document.querySelector('dialog.bimpfile').getBoundingClientRect().right") <= W + 1)
    okbtn(pg).click(); pg.wait_for_timeout(1000)
    a = lastrpc(pg, 'business_contacts_import') or {}
    check('Confirm runs it for real with the very rows the preview sent', a.get('p_dry_run') is False and a.get('p_file_name') == 'list.csv' and a.get('p_rows') == dry.get('p_rows') and len(a.get('p_rows')) == 7, a)
    pg.wait_for_timeout(2500)
    done = ' '.join(dlg(pg).locator('.bimp-done').inner_text().split()) if dlg(pg).locator('.bimp-done').count() else dtext(pg)
    check('what happened stays in the dialog, with full stops', dlg(pg).count() == 1 and done == 'Added 2 people to Business contacts. Already in Business contacts: 2. Skipped: 1. Not valid: 2.', done)
    check('then the button only closes', okbtn(pg).inner_text().strip() == 'Close' and dlg(pg).locator('.bimp-back').is_hidden())
    n = len(rpcs(pg, 'business_contacts_import')); okbtn(pg).click(); pg.wait_for_timeout(500)
    check('Close closes and saves nothing more', dlg(pg).count() == 0 and len(rpcs(pg, 'business_contacts_import')) == n)
    rows = {x.split('|')[1].split('\n')[0]: x for x in pg.evaluate("[...document.querySelectorAll('[data-table^=bizcontacts] [data-id]')].map(e => e.dataset.id + '|' + e.innerText)")}
    ana = next((v for k, v in rows.items() if 'Ruiz, Ana' in v), '')
    check('the list reloads: imported people show added by you, from the file', 'Added by Tim Bern' in ana and 'from list.csv' in ana and 'Not on the app' in ana, ana)
    check('nobody skipped or not valid was added', not any('Blocked person' in v or 'Ben Okafor' in v for v in rows.values()))

    # 5. Past imports: when, who, the file and the counts; never an address
    add_menu(pg, 'past')
    items = [' '.join(x.split()) for x in dlg(pg).locator('.bimp-pastlist li').all_inner_texts()]
    # every real run is recorded, one at a time too (the database records each business_contact_add, added or not)
    check('past imports, newest first', len(items) == 4 and items[0].startswith('list.csv') and all(x.startswith('Added one at a time') for x in items[1:]), items)
    check('who, and the counts', 'Tim Bern' in items[0] and '7 rows · 2 added · 2 already in contacts · 1 skipped · 2 not valid' in items[0], items)
    check('never an address', '@' not in dtext(pg), dtext(pg))
    check('asked for this business', lastrpc(pg, 'business_imports_list') == {'p_business': BIZ})
    okbtn(pg).click(); pg.wait_for_timeout(200)
    check('nothing popped up from the browser', not popups, popups)
    ctx.close()

    # 6. Cancel after the preview saves nothing
    ctx, pg = open_page(b, mock(), '#/b/northside/contacts')
    add_menu(pg, 'file'); choose(pg, 'list.csv', 'email\nx@new.test\n'); before = stored(pg)
    check('one column of emails: no heading guess needed', dlg(pg).locator('select[name=email]').input_value() == '0' and dlg(pg).locator('select[name=name]').input_value() == '', dtext(pg))
    okbtn(pg).click(); pg.wait_for_timeout(600)
    check('Add 1 person', okbtn(pg).inner_text().strip() == 'Add 1 person', okbtn(pg).inner_text())
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(300)
    check('Cancel after the preview saves nothing', dlg(pg).count() == 0 and stored(pg) == before and all(x.get('p_dry_run') for x in rpcs(pg, 'business_contacts_import')))

    # 7. Nobody new: nothing to confirm
    add_menu(pg, 'file'); choose(pg, 'again.csv', 'Name,Email\nJo,jo@example.com\n'); okbtn(pg).click(); pg.wait_for_timeout(600)
    check('nobody new: says so, and the button only closes', 'Nobody new to add from this file.' in dtext(pg) and okbtn(pg).inner_text().strip() == 'Close', dtext(pg))
    n = len(rpcs(pg, 'business_contacts_import')); okbtn(pg).click(); pg.wait_for_timeout(300)
    check('closing runs nothing', dlg(pg).count() == 0 and len(rpcs(pg, 'business_contacts_import')) == n)

    # 8. More than 1,000 rows, a very large file, a file over 5 MB, an open quote: said plainly as soon as it's chosen,
    # nothing sent
    n = len(rpcs(pg, 'business_contacts_import'))
    big = 'name,email\n' + ''.join('P%d,p%d@new.test\n' % (i, i) for i in range(1001))
    add_menu(pg, 'file'); choose(pg, 'big.csv', big)
    check('over 1,000: says so on choosing', 'This file has 1001 people. Up to 1,000 a file' in dtext(pg) and dlg(pg).locator('.bimp-cols').count() == 0, dtext(pg))
    okbtn(pg).click(); pg.wait_for_timeout(300)
    check('and Preview sends nothing', len(rpcs(pg, 'business_contacts_import')) == n and 'Choose a CSV file first.' in dtext(pg), dtext(pg))
    huge = 'name,email\n' + 'A,a@x.test\n' * 300000
    choose(pg, 'huge.csv', huge); pg.wait_for_timeout(500)
    check('300,000 rows: the same plain message, no crash', 'This file has 300000 people.' in dtext(pg), dtext(pg)[:300])
    choose(pg, 'giant.csv', b'a,b\n' * (5 * 1024 * 1024 // 4 + 1))
    check('over 5 MB: refused before reading', 'That file is over 5 MB.' in dtext(pg), dtext(pg)[:300])
    choose(pg, 'quote.csv', 'name,email\nAna,ana@x.test\n"Ben,ben@x.test\nCy,cy@x.test\n')
    check('an open quote: names the line', 'A quote opened on line 3 is never closed.' in dtext(pg) and dlg(pg).locator('.bimp-cols').count() == 0, dtext(pg)[:300])
    check('nothing sent for any of them', len(rpcs(pg, 'business_contacts_import')) == n)
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)

    # 8b. A dropped connection: a preview is retried; Confirm and Add are not, they say so and the list reloads
    pg.evaluate("window.__rpcFailIf = (n, a) => (n === 'business_contacts_import' && a.p_dry_run === false) || n === 'business_contact_add'")
    add_menu(pg, 'file'); choose(pg, 'drop.csv', 'email\nq@new.test\n'); okbtn(pg).click(); pg.wait_for_timeout(600)
    n, nt = len(rpcs(pg, 'business_contacts_import')), len(rpcs(pg, 'business_contacts_table'))
    okbtn(pg).click(); pg.wait_for_timeout(2200)
    check('Confirm is not retried after a dropped connection', len(rpcs(pg, 'business_contacts_import')) == n + 1, len(rpcs(pg, 'business_contacts_import')) - n)
    check('it says so and the list reloads', 'The connection dropped' in dtext(pg) and len(rpcs(pg, 'business_contacts_table')) > nt, dtext(pg))
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)
    add_menu(pg, 'one'); dlg(pg).locator('input[name=email]').fill('q@new.test'); n = len(rpcs(pg, 'business_contact_add'))
    okbtn(pg).click(); pg.wait_for_timeout(2200)
    check('Add one is not retried either, and says so', len(rpcs(pg, 'business_contact_add')) == n + 1 and 'The connection dropped' in dtext(pg), dtext(pg))
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)
    pg.evaluate("window.__rpcFailIf = (n, a) => n === 'business_contacts_import' && a.p_dry_run === true && !window.__retried && (window.__retried = true)")
    add_menu(pg, 'file'); choose(pg, 'drop.csv', 'email\nq@new.test\n'); n = len(rpcs(pg, 'business_contacts_import'))
    okbtn(pg).click(); pg.wait_for_timeout(2200)
    check('a preview is retried once and works', len(rpcs(pg, 'business_contacts_import')) == n + 2 and 'Will be added: 1' in dtext(pg), dtext(pg))
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)
    pg.evaluate('window.__rpcFailIf = null')

    # 9. The daily limit (FS430): a plain message with when it frees up; nothing saved
    pg.evaluate("window.__importCap = '2026-12-11T09:00:00Z'")
    add_menu(pg, 'file'); choose(pg, 'list.csv', 'email\nz@new.test\n'); before = stored(pg); n = len(rpcs(pg, 'business_contacts_import'))
    okbtn(pg).click(); pg.wait_for_timeout(600)
    t_ = dtext(pg)
    check('the daily limit: a plain message with when', 'You’ve reached today’s limit for checking spreadsheet rows. You can carry on after' in t_ and ('11 Dec' in t_ or 'Dec 11' in t_), t_)
    check('the limit is asked once, not retried', len(rpcs(pg, 'business_contacts_import')) == n + 1, len(rpcs(pg, 'business_contacts_import')) - n)
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)
    add_menu(pg, 'one'); dlg(pg).locator('input[name=email]').fill('z@new.test'); okbtn(pg).click(); pg.wait_for_timeout(500)
    check('one person at the limit: the same message', 'You’ve reached today’s limit' in dtext(pg) and stored(pg) == before, dtext(pg))
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)
    ctx.close()

    # 9b. The database from before import (S.oldDb): a plain "didn't work", nothing saved, nothing breaks
    m = mock(); m['oldDb'] = True
    ctx, pg = open_page(b, m, '#/b/northside/contacts')
    before = stored(pg)
    add_menu(pg, 'one'); dlg(pg).locator('input[name=email]').fill('z@new.test'); okbtn(pg).click(); pg.wait_for_timeout(700)
    check('old database: adding one says it didn\'t work, nothing saved', 'That didn’t work. Try again in a moment.' in dtext(pg) and stored(pg) == before, dtext(pg))
    dlg(pg).locator('button', has_text='Cancel').click(); pg.wait_for_timeout(200)
    add_menu(pg, 'past'); pg.wait_for_timeout(700)
    check('old database: Past imports says it couldn\'t load', 'Past imports couldn’t be loaded.' in dtext(pg), dtext(pg))
    ctx.close()

    # 10. In Japanese: the button and the agreed hint
    ctx, pg = open_page(b, mock(lang='ja'), '#/b/northside/contacts', lang='ja')
    check('Japanese: Add people', '人を追加' in pg.locator('main .bimp-btn').inner_text(), pg.locator('main .bimp-btn').inner_text())
    ctx.close()
    b.close()

print('PASS' if not errs else 'FAIL', errs)
