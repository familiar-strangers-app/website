# The smoke test says when it can't read a write (working-notes 12). smoke.py reads the app's writes and calls from
# docs/app/*.js with patterns; this runs it on made-up app files in a temp folder (SMOKE_SRC) and checks that:
#  - a row built before the call, or spread into it, with no EXTRA entry stops the build: file, line, table and kind
#    on stderr, every one listed, and nothing on stdout (stdout is the SQL; half of one must never look usable)
#  - the same with an EXTRA entry builds
#  - a call whose arguments can't be read stops the build the same way, unless UNREAD_CALLS names it
#  - a call named only in a // or /* */ comment isn't read; // in a string ('https://…') and /* in one ('image/*')
#    are not comments; line numbers are the file's own
#  - --diff <ref> prints what a tree adds and drops against a commit: writes, their columns, calls, their arguments
#  - SMOKE_SRC set to a missing folder fails with a plain line; an unknown ref too
#  - (working-notes 16) bizcRead(…) is read as business_contacts_table; notifications_seen's argument names, kept by hand,
#    are checked, and so are connect_by_card's, which only apps already open still call; sb.from (t) and sb['from'](t) are read; a select from a table the call
#    doesn't name stops the build; a count of one is singular ("1 select")
# No browser, no database. python3 tools/smoke_read_check.py     The last line is `errors: []` when all is well.
import os, shutil, subprocess, sys, tempfile
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
SMOKE = os.path.abspath('tools/smoke.py')
errors = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok or not info else ' :: ' + str(info)[:400]))
    if not ok: errors.append(name)

JOIN = '<script>var row = { first_name: a, email: b };</script>\n'
work = tempfile.mkdtemp(prefix='smoke-read-')

def tree(name, files):
    """A made-up app: docs/app/<file> for each (file, text), and a join form."""
    root = os.path.join(work, name)
    os.makedirs(os.path.join(root, 'docs', 'app'))
    with open(os.path.join(root, 'docs', 'join.html'), 'w') as f: f.write(JOIN)
    for fn, text in files.items():
        with open(os.path.join(root, 'docs', 'app', fn), 'w') as f: f.write(text)
    return root

def smoke(root, *args, cwd=None):
    env = dict(os.environ)
    if root is None: env.pop('SMOKE_SRC', None)
    else: env['SMOKE_SRC'] = root
    return subprocess.run([sys.executable, SMOKE] + list(args), capture_output=True, text=True, env=env, cwd=cwd)

def fails(r): return r.returncode != 0 and r.stdout == ''

try:
    # a row built first, no EXTRA entry for (zz_things, insert)
    r = smoke(tree('built', {'a.js': "const row = { a: 1 };\n\nawait sb.from('zz_things').insert(row);\n"}))
    check('a row built first, no EXTRA entry: fails, nothing on stdout', fails(r), [r.returncode, r.stdout[:80], r.stderr])
    check('... naming file and line, table and kind, and EXTRA', all(s in r.stderr for s in ('docs/app/a.js:3', 'zz_things', 'insert', 'EXTRA')), r.stderr)

    # the same with an EXTRA entry (contact_notes upsert has one)
    r = smoke(tree('extra', {'a.js': "const row = { owner: 1 };\nawait sb.from('contact_notes').upsert(row);\n"}))
    check('a row built first with an EXTRA entry: builds', r.returncode == 0 and r.stdout.startswith('do $smoke$'), [r.returncode, r.stderr])
    check('... and the summary and the --diff pointer go to stderr, not into the SQL',
          'smoke.py --diff main' in r.stderr and 'smoke.py' not in r.stdout and '--diff' not in r.stdout, r.stderr)

    # a spread inside a literal, and a second failure in another file: both listed
    r = smoke(tree('spread', {'a.js': "\nawait sb.from('zz_things').update({ a: 1, ...more }).eq('id', 1);\n",
                              'b.js': "await sb.from('zz_others').upsert(cols);\n"}))
    check('a spread inside a literal: fails', fails(r) and 'docs/app/a.js:2' in r.stderr and 'zz_things' in r.stderr, r.stderr)
    check('... and every failure is listed, not only the first', 'docs/app/b.js:1' in r.stderr and 'zz_others' in r.stderr, r.stderr)

    # a call with arguments it can't read
    r = smoke(tree('args', {'a.js': "const args = { p_a: 1 };\nconst r = await sb.rpc('zz_fn', args);\n"}))
    check('a call with unreadable arguments: fails, naming file, line and function',
          fails(r) and all(s in r.stderr for s in ('docs/app/a.js:2', 'zz_fn', 'UNREAD_CALLS')), [r.returncode, r.stderr])
    r = smoke(tree('ternary', {'a.js': "await inviteToBoard(x ? { p_board: 1 } : { p_board: 2 });\n"}))
    check('an inviteToBoard(...) whose arguments are not a literal: fails too', fails(r) and 'docs/app/a.js:1' in r.stderr, [r.returncode, r.stderr])

    # comments are not calls; // and /* inside strings are not comments; line numbers are the file's own
    app = ("// sb.rpc('zz_ghost_line', args) in a line comment\n"
           "/* a block comment over lines:\n   sb.rpc('zz_ghost_block', args);\n   sb.from('zz_ghost_t').insert(row); */\n"
           "const u = 'https://zz.example.test/a'; const r = await sb.rpc('zz_url', { p_a: 1 });\n"
           "const i = h('input', { accept: 'image/*' }); await sb.rpc('zz_img', { p_b: 2 });\n"
           "const s = \"say // this\"; const t = `and /* this`; await sb.rpc('zz_str', { p_c: 3 });\n"
           "const re = /['\"]/g; await sb.rpc('zz_re', { p_d: 4 });   // a regex holding quotes\n"
           "await sb.from('zz_late').insert(row);\n")
    r = smoke(tree('comments', {'a.js': app}))
    check('calls and writes named only in comments are not read', 'zz_ghost' not in r.stdout + r.stderr and 'zz_late' in r.stderr, r.stderr)
    # the tree has one real unreadable write, on line 9: the build fails, and only for it
    check('... the only failure is the real write after them, on its own line (9)',
          fails(r) and 'docs/app/a.js:9' in r.stderr and 'zz_late' in r.stderr and r.stderr.count('docs/app/') == 1, r.stderr)
    ok = tree('comments_ok', {'a.js': app.replace("await sb.from('zz_late').insert(row);\n", '')})
    r = smoke(ok)
    check('... and without it, the calls after the strings and the regex are read with their arguments',
          r.returncode == 0 and all(f"('{fn}',array['{k}']::text[]" in r.stdout for fn, k in
                                    (('zz_url', 'p_a'), ('zz_img', 'p_b'), ('zz_str', 'p_c'), ('zz_re', 'p_d'))), [r.returncode, r.stderr])

    # SMOKE_SRC: a missing folder fails plainly; empty reads the repo, as unset does
    r = smoke(os.path.join(work, 'nowhere'))
    check('SMOKE_SRC set to a missing folder: a plain line, exit 2, nothing on stdout',
          r.returncode == 2 and r.stdout == '' and 'SMOKE_SRC' in r.stderr and 'Traceback' not in r.stderr, [r.returncode, r.stderr])
    r = smoke(tree('empty_app', {}))
    check('SMOKE_SRC set to a folder with no docs/app/*.js: a plain line, exit 2', r.returncode == 2 and r.stdout == '' and 'Traceback' not in r.stderr, [r.returncode, r.stderr])
    r0, r1 = smoke(None), smoke('')
    check('SMOKE_SRC empty reads the repo, the same SQL as unset', r0.returncode == 0 and r0.stdout == r1.stdout and r0.stdout.startswith('do $smoke$'), [r0.returncode, r1.returncode, r1.stderr])

    # --diff between two made-up trees: main has a write with three columns and two calls; the branch adds a write,
    # drops a column and a call
    repo = tree('diffrepo', {'a.js': "await sb.from('contact_notes').insert({ owner: 1, contact: 2, note: 3 });\n"
                                     "await sb.rpc('zz_keep', { p_a: 1 }); await sb.rpc('zz_gone', { p_b: 1 });\n"})
    git = lambda *a: subprocess.run(['git', '-C', repo] + list(a), check=True, capture_output=True)
    git('init', '-q', '-b', 'main'); git('add', '.')
    git('-c', 'user.name=t', '-c', 'user.email=t@example.test', 'commit', '-qm', 'main')
    r = smoke(repo, '--diff', 'main')
    check('--diff with no change: one line saying so', r.returncode == 0 and len(r.stdout.strip().split('\n')) == 1 and 'no difference' in r.stdout, [r.returncode, r.stdout, r.stderr])
    with open(os.path.join(repo, 'docs', 'app', 'a.js'), 'w') as f:
        f.write("await sb.from('contact_notes').insert({ owner: 1, contact: 2 });\n"
                "await sb.from('met_at').delete().eq('id', 1);\n"
                "await sb.rpc('zz_keep', { p_a: 1, p_new: 2 });\n")
    r = smoke(repo, '--diff', 'main', cwd=os.path.join(repo, 'docs'))
    out = r.stdout
    check('--diff: an added write', r.returncode == 0 and '+ write delete met_at' in out, [r.returncode, out, r.stderr])
    check('--diff: a dropped column', '- column insert contact_notes.note' in out, out)
    check('--diff: a dropped call', '- call zz_gone' in out, out)
    check('--diff: a changed argument list', '+ call zz_keep(p_a, p_new)' in out and '- call zz_keep(p_a)' in out, out)
    check('--diff prints names only, no SQL', 'insert into' not in out and 'do $smoke$' not in out, out)
    r = smoke(repo, '--diff', 'no-such-ref')
    check('--diff with an unknown ref: a plain line, exit 2', r.returncode == 2 and 'no-such-ref' in r.stderr and 'Traceback' not in r.stderr, [r.returncode, r.stderr])
    r = smoke(None, '--diff', 'HEAD', cwd=tempfile.gettempdir())
    check('--diff against HEAD on the repo, run from another folder: works', r.returncode == 0 and r.stdout.strip() != '', [r.returncode, r.stderr])

    # send-back 1, fix 1: writes and calls the patterns used to miss whole
    r = smoke(tree('vartable', {'a.js': "const table = 'events';\nawait sb.from(table).update(upd).eq('id', 1);\n"}))
    check('a write to a table named by a variable: fails, naming file and line', fails(r) and 'docs/app/a.js:2' in r.stderr and 'UNREAD_TABLES' in r.stderr, [r.returncode, r.stderr])
    r = smoke(tree('breaks', {'a.js': "await sb\n  .from('zz_brk')\n  .insert(row);\nawait sb.rpc(\n  'zz_brk_fn', args);\nawait sb.from( 'zz_sp' ) . upsert(cols);\n"}))
    check('line breaks and spaces between sb, .from(…), .insert( and rpc( and its name: still read (and fail here)',
          fails(r) and all(s in r.stderr for s in ('docs/app/a.js:2', 'zz_brk', 'docs/app/a.js:4', 'zz_brk_fn', 'docs/app/a.js:6', 'zz_sp')), r.stderr)
    # fix 2: every literal in an array is read; a non-literal in one stops the build
    r = smoke(tree('array', {'a.js': "await sb.from('contact_notes').insert([{ owner: 1 }, { zz_second: 2 }]);\n"}))
    check('an array of literals: the second literal\'s keys are read', r.returncode == 0 and "'zz_second'" in r.stdout, [r.returncode, r.stderr])
    r = smoke(tree('array2', {'a.js': "await sb.from('zz_arr').insert([{ owner: 1 }, row]);\n"}))
    check('an array holding a non-literal: fails', fails(r) and 'docs/app/a.js:1' in r.stderr and 'zz_arr' in r.stderr, r.stderr)
    # fix 4: an entry excuses exactly the sites it was written for (app.js's business_contacts_table entry covers 2)
    call = "await sb.rpc('business_contacts_table', args);\n"
    rest = "await sb.from(table).update(upd).eq('id', 1);\nawait sb.rpc('wire_prefs_set', args);\n"   # app.js's other entries, one site each
    r = smoke(tree('count2', {'app.js': rest + call * 2}))
    check('UNREAD_CALLS: as many sites as the entry says: builds', r.returncode == 0, [r.returncode, r.stderr])
    r = smoke(tree('count3', {'app.js': rest + call * 3}))
    check('UNREAD_CALLS: one site more than the entry says: fails, naming the sites',
          fails(r) and all(f'docs/app/app.js:{n}' in r.stderr for n in (3, 4, 5)) and 'business_contacts_table' in r.stderr, r.stderr)
    r = smoke(tree('count1', {'app.js': rest + call}))
    check('UNREAD_CALLS: fewer sites than the entry says: fails, saying to lower the count', fails(r) and 'business_contacts_table' in r.stderr and 'lower' in r.stderr, r.stderr)
    r = smoke(tree('vartable2', {'app.js': "await sb.from(table).update(upd).eq('id', 1);\nawait sb.from(other).update(x).eq('id', 1);\n"}))
    check('UNREAD_TABLES: a second such site in the same file is not excused by the first',
          fails(r) and 'docs/app/app.js:1' in r.stderr and 'docs/app/app.js:2' in r.stderr and 'UNREAD_TABLES' in r.stderr, r.stderr)
    # fix 5: with SMOKE_SRC, the summary names the folder read
    root = tree('named', {'a.js': "await sb.rpc('zz_named', { p_a: 1 });\n"})
    r = smoke(root)
    check('SMOKE_SRC set: the summary line names the folder it read', r.returncode == 0 and root in r.stderr, r.stderr)
    # send-back 2: --diff lists every write it can't see into, never pairs built rows, and never says a bare "no difference"
    repo = tree('builtrepo', {'a.js': "const row = { owner: 1, contact: 2 };\nrow.note = 3;\nawait sb.from('contact_notes').upsert(row);\n"
                                      "await sb.from('met_at').insert(Object.assign({ owner: 1 }, where));\n"})
    git = lambda *a: subprocess.run(['git', '-C', repo] + list(a), check=True, capture_output=True)
    git('init', '-q', '-b', 'main'); git('add', '.')
    git('-c', 'user.name=t', '-c', 'user.email=t@example.test', 'commit', '-qm', 'main')
    with open(os.path.join(repo, 'docs', 'app', 'a.js'), 'w') as f:
        f.write("const row = { owner: 1, contact: 2 };\nawait sb.from('contact_notes').upsert(row);\n"
                "await sb.from('met_at').insert(Object.assign({ owner: 1 }, where));\n")
    r = smoke(repo, '--diff', 'main')
    last = r.stdout.strip().split('\n')[-1]
    check("--diff, a column dropped from a built row (EXTRA on both sides): the row is listed as one it can't see into, with the count",
          'docs/app/a.js:2: upsert contact_notes' in r.stdout and 'docs/app/a.js:3: insert met_at' in r.stdout
          and "2 writes it can't see into" in last and 'EXTRA' in r.stdout, [r.stdout, r.stderr])
    check('... and no bare "no difference", and no column claimed', last != 'no difference' and not any(
          l.startswith(('+', '-')) and 'column' in l for l in r.stdout.split('\n')), r.stdout)
    with open(os.path.join(repo, 'docs', 'app', 'a.js'), 'w') as f:
        f.write("const other = make();\nawait sb.from('contact_notes').upsert(other);\n"
                "const row = { owner: 1, contact: 2 };\nrow.note = 3;\nawait sb.from('contact_notes').upsert(row);\n"
                "await sb.from('met_at').insert(Object.assign({ owner: 1 }, where));\n")
    r = smoke(repo, '--diff', 'main')
    check('--diff, a second built-first write above an unchanged one: no false column difference, and the added site is said',
          not any(l.startswith(('+', '-')) and 'column' in l for l in r.stdout.split('\n')) and '(2 here, 1 in main)' in r.stdout, r.stdout)

    # send-back 2: a table chosen by a function call, a line break after the dot, an array followed by more
    for name, js in (('fncall', "await sb.from(tableFor(kind)).update({ q: 1 }).eq('id', 1);\n"),
                     ('fncall2', "await sb.from(pick('a')).upsert(z);\n")):
        r = smoke(tree(name, {'a.js': js}))
        check(f'a table chosen by a function call ({js.strip()[6:40]}…): fails', fails(r) and 'docs/app/a.js:1' in r.stderr and 'UNREAD_TABLES' in r.stderr, [r.returncode, r.stderr])
    r = smoke(tree('dotbreak', {'a.js': "await sb.\n  from('zz_dot').insert(row);\n"}))
    check('a line break after the dot (sb.\\nfrom(…)): read, and fails here', fails(r) and 'zz_dot' in r.stderr, [r.returncode, r.stderr])
    r = smoke(tree('concat', {'a.js': "await sb.from('zz_cat').insert([{ a: 1 }].concat(x));\n"}))
    check('an array followed by more ([…].concat(x)): fails', fails(r) and 'zz_cat' in r.stderr, [r.returncode, r.stderr])
    r = smoke(tree('arropts', {'a.js': "await sb.from('contact_notes').upsert([{ owner: 1 }], { onConflict: 'owner' });\n"}))
    check('an array followed by an options argument: still builds', r.returncode == 0, [r.returncode, r.stderr])

    # new-look 120: a screen's calls of a scan are read, with their arguments
    r = smoke(tree('scanask', {'a.js': "await sb.rpc('ask_by_card', { p_handle: h, p_token: k, p_face: f, p_tag: t });\nawait sb.rpc('connection_take_back', { p_connection: c });\n"}))
    check('ask_by_card and connection_take_back: their arguments are read',
          r.returncode == 0 and "('ask_by_card',array['p_face','p_handle','p_tag','p_token']::text[],false)" in r.stdout
          and "('connection_take_back',array['p_connection']::text[],false)" in r.stdout, [r.returncode, r.stderr])

    # working-notes 16: the three calls whose argument names went unchecked
    r = smoke(tree('bizc', {'a.js': "await bizcRead({ p_business: 1, p_q: 2 });\n"}))
    check('bizcRead(…): read as a call to business_contacts_table with its arguments',
          r.returncode == 0 and "('business_contacts_table',array['p_business','p_q']::text[],false)" in r.stdout, [r.returncode, r.stderr])
    r = smoke(tree('cards', {'a.js': "const x = 1;\n"}))
    check("connect_by_card: checked with its arguments though no screen calls it now",
          r.returncode == 0 and "('connect_by_card',array['p_face','p_handle','p_tag','p_token']::text[],false)" in r.stdout, [r.returncode, r.stderr])
    check('the inbox: p_for, the welcome, and the calls older apps still make are checked though no screen here makes them',
          "('inbox_page',array['p_before','p_before_id','p_for','p_limit','p_tab','p_types']::text[],false)" in r.stdout
          and all(f"('{f}',array[{a}]::text[],false)" in r.stdout for f, a in (('inbox_welcome', ''), ('my_notifications', "'lim','p_all'"), ('my_notification_count', "'p_all'"),
                                                                              ('notifications_seen', "'p_all'"), ('notifications_seen', ''))), [r.returncode, r.stderr])
    r = smoke(tree('inbox', {'inbox.js': open('docs/app/inbox.js', encoding='utf-8').read()}))
    check("the inbox: its page's own calls are read, with their arguments",
          r.returncode == 0 and all(f"('{f}',array[{a}]::text[],false)" in r.stdout for f, a in (('inbox_page', "'p_before','p_before_id','p_limit','p_tab','p_types'"), ('inbox_count', ''), ('inbox_read', "'p_id'"),
                                                                                                ('inbox_done', "'p_id','p_on'"))), [r.returncode, r.stderr])
    r = smoke(tree('seen', {'boards.js': "await inviteToBoard(x ? { p_board: 1 } : { p_board: 2 });\n"}))
    check('notifications_seen: both argument lists kept by hand are checked (p_all, and none)',
          r.returncode == 0 and "('notifications_seen',array['p_all']::text[],false)" in r.stdout
          and "('notifications_seen',array[]::text[],false)" in r.stdout, [r.returncode, r.stderr])

    # working-notes 16: sb.from (t) with a space and sb['from'] are read; a select from a table the call doesn't name stops
    r = smoke(tree('fromsp', {'a.js': "await sb.from ('contact_notes').insert({ owner: 1, zz_sp_col: 2 });\n"
                                      "const r = await sb.from ('zz_sp_sel').select('a, b');\n"
                                      "await sb['from']('contact_notes').update({ zz_br_col: 1 }).eq('id', 1);\n"
                                      "const q = await sb[\"from\"]('zz_br_sel').select('c');\n"}))
    check("sb.from (t) and sb['from'](t): their writes and selects are read",
          r.returncode == 0 and all(s in r.stdout for s in ("'zz_sp_col'", "('zz_sp_sel','a, b')", "'zz_br_col'", "('zz_br_sel','c')")), [r.returncode, r.stderr])
    r = smoke(tree('fromsp2', {'a.js': "\nawait sb.from ('zz_sp2').insert(row);\nawait sb['from']('zz_br2').upsert(row);\n"}))
    check("... and an unreadable row through either still stops the build, naming file and line",
          fails(r) and all(s in r.stderr for s in ('docs/app/a.js:2', 'zz_sp2', 'docs/app/a.js:3', 'zz_br2')), r.stderr)
    r = smoke(tree('selfn', {'a.js': "const x = 1;\nconst r = await sb.from(tableFor(x)).select('a');\nconst s = await sb.from(t).select('b');\n"}))
    check('a select from a table the call does not name (.from(f(x)).select, .from(t).select): stops, naming file, line and form',
          fails(r) and all(s in r.stderr for s in ('docs/app/a.js:2', 'docs/app/a.js:3', '.from(<name>).select(')), r.stderr)

    # working-notes 16: a count of one reads "1 select", "1 write", not "1 selects"
    r = smoke(tree('one', {'a.js': "const r = await sb.from('zz_one').select('a');\n"}))
    check('the count line: "1 select", not "1 selects"', r.returncode == 0 and ' 1 select' in r.stderr and '1 selects' not in r.stderr, r.stderr)
    repo = tree('onerepo', {'a.js': "await sb.from('contact_notes').upsert(row);\n"})
    git = lambda *a: subprocess.run(['git', '-C', repo] + list(a), check=True, capture_output=True)
    git('init', '-q', '-b', 'main'); git('add', '.')
    git('-c', 'user.name=t', '-c', 'user.email=t@example.test', 'commit', '-qm', 'main')
    r = smoke(repo, '--diff', 'main')
    check('--diff: "1 write it can\'t see into", not "1 writes"', "1 write it can't see into" in r.stdout and '1 writes' not in r.stdout, r.stdout)
finally:
    shutil.rmtree(work, ignore_errors=True)

print('errors: ' + ('[]' if not errors else str(errors)))
