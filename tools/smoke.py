"""Build the smoke test from the app's own code: one SQL text that acts as a member, tries for real what the live app
does, checks that strangers and other members can't do what they mustn't, and rolls everything back.
Usage: python3 tools/smoke.py [<member id>] > smoke.sql, then run the SQL (execute_sql, or tools/sql_send.py when it's
long). It must end 'SMOKE ok=… problems=none'. Tim's id is the default (production); on staging use the seed admin.
       python3 tools/smoke.py --from main [<member id>]   the same, built from a checkout of main (the live app's
                                                         version): run it after every migration, before the merge.
       python3 tools/smoke.py --diff main   names only, no SQL: the writes (and their columns), calls (and their
                                            argument names) and selects this tree's app has and main's doesn't, and
                                            the reverse. Run it when a run's ok= count moves, and post it with the count.
It stops, printing no SQL, when a write's row or a call's arguments can't be read from the call and EXTRA or
UNREAD_CALLS (below) doesn't name it, or a select's table isn't named in the call. Comments in the app are skipped. SMOKE_SRC: see below.

What it does, in one rolled-back block (it always ends by raising, so nothing is kept):
  1. Every select the app makes runs as the member.
  2. Every column the app writes holds the members' privilege (insert, update; an upsert needs both unless it skips duplicates).
  3. Every function the app calls exists, members may run it, strangers too where a stranger page calls it, and it
     takes the argument names the app sends.
  4. Test people are made through the real doors (pg_temp.test_member, tools/rollback_tests/test_member.sql), so it
     works the same on production and leaves nothing.
  5. Every direct insert, update, upsert and delete the app makes is tried for real, under the member's role and
     claims (or the other member's, where the app does it as them). A refusal, or no row changed, fails the test.
     A write the app makes that has no try here fails the test too, so a new screen can't slip past.
  6. The stranger pages as a stranger: the join form's insert, the card, business and event pages, the guest invite
     page and the email link pages.
  7. The "can't" block, as a stranger, a sign-in with no profile, an ordinary member and another business's admin. Its
     part (f) holds everything about hidden events, and what each kind of reader of one does read.
     A hole still open that the lead has decided to live with for now is listed under known=, not problems=.
  8. The older checks of the member's own lists, and link_health().
It prints counts and the names of checks only: error messages pass through pg_temp.smoke_err, which blanks emails,
ids and quoted text, and every row it reads or writes for other people belongs to its own test people."""
import re, sys, os, glob, subprocess, tempfile, shutil

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
os.chdir(ROOT)   # from any folder

def n_(k, word):   # "1 write", "2 writes"
    return f'{k} {word}' + ('' if k == 1 else 's')

def bail(msg, code=2):
    print('smoke.py: ' + msg, file=sys.stderr)
    sys.exit(code)

def git_tree(ref, paths):
    """A temp folder holding <paths> as they are at <ref> in this repo; a plain line and exit 2 for an unknown ref."""
    if subprocess.run(['git', '-C', ROOT, 'rev-parse', '--verify', '--quiet', ref + '^{commit}'], capture_output=True).returncode:
        bail(f'no such commit or branch here: {ref}')
    tmp = tempfile.mkdtemp(prefix='smoke-')
    tar = subprocess.run(['git', '-C', ROOT, 'archive', ref] + paths, check=True, capture_output=True).stdout
    subprocess.run(['tar', '-x', '-C', tmp], input=tar, check=True)
    return tmp

if '--from' in sys.argv:   # build from another commit's checkout (main: the live app), with that commit's own smoke.py
    i = sys.argv.index('--from')
    ref, rest = sys.argv[i + 1], sys.argv[1:i] + sys.argv[i + 2:]
    tmp = git_tree(ref, ['docs', 'tools'])
    try:
        env = {k: v for k, v in os.environ.items() if k != 'SMOKE_SRC'}   # that commit's own app files, always
        # its stderr (problems, the summary) passes through; only its stdout is the SQL
        r = subprocess.run([sys.executable, os.path.join(tmp, 'tools', 'smoke.py')] + rest, cwd=tmp, env=env,
                           stdout=subprocess.PIPE, text=True)
        if r.returncode: bail(f"{ref}'s smoke.py stopped (above); no SQL printed", 1)
        out = r.stdout
        if os.path.exists(os.path.join(tmp, 'tools', 'smoke_compact.py')):   # older versions print the long form
            out = subprocess.run([sys.executable, os.path.join(tmp, 'tools', 'smoke_compact.py')], input=out, cwd=tmp,
                                 check=True, capture_output=True, text=True).stdout
        sys.stdout.write(out)
    finally:
        shutil.rmtree(tmp)
    sys.exit(0)

sys.path.insert(0, os.path.join(HERE, 'rollback_tests'))
from blockcheck import refuse

# SMOKE_SRC: the folder whose docs/app/*.js and join form (docs/join.js, or docs/join.html before review-fixes 37) are
# read (smoke_read_check.py points it at made-up apps). Unset or empty: this repo. A folder that doesn't exist, or holds no docs/app/*.js: a plain line, exit 2.
# --from ignores it (it reads the commit's own files); --diff reads its docs and runs git in it.
SRC = os.environ.get('SMOKE_SRC', '')
APP_ROOT = os.path.abspath(SRC) if SRC else ROOT
if SRC and not os.path.isdir(APP_ROOT): bail(f'SMOKE_SRC is {SRC}, which is not a folder')


def obj_keys(s, i, end=False):
    """Top-level keys of the JavaScript object literal at s[i] == '{', and whether some key can't be known (a spread,
    a computed key); with end, also the index of its closing brace."""
    depth, j, keys, unknown, expect = 0, i, [], False, True
    while j < len(s):
        c = s[j]
        if c in '\'"`':
            q = c; j += 1
            while j < len(s) and s[j] != q:
                if s[j] == '\\': j += 1
                j += 1
        elif c in '{[(':
            depth += 1
            if depth == 1: expect = True
        elif c in '}])':
            depth -= 1
            if depth == 0: break
        elif depth == 1 and c == ',':
            expect = True
        elif depth == 1 and expect and not c.isspace():
            expect = False
            m = re.match(r"\.\.\.|\[|(\w+)\s*(:|,|\}|\()|'(\w+)'\s*:", s[j:])
            if not m or m.group(0) in ('...', '['): unknown = True
            elif m.group(2) == '(': unknown = True
            else: keys.append(m.group(1) or m.group(3))
        j += 1
    return (keys, unknown, j) if end else (keys, unknown)


def skip_ws(s, i):
    while i < len(s) and s[i] in ' \n\t': i += 1
    return i


REGEX_AFTER = set('(,=:[!&|?{};+-*%<>~^')   # a / after one of these (or return, typeof…) starts a regex, not a division
def strip_comments(s):
    """s with every // and /* */ comment turned to spaces, newlines kept, so offsets and line numbers stay the file's.
    Strings ('…', "…", `…`) and regex literals are stepped over whole, so 'https://…' and 'image/*' are not comments.
    Not handled: a `…${ `…` }…` template nested in a template, and a regex after a ) or } (taken as a division)."""
    out, i, n, prev = list(s), 0, len(s), ''
    def blank(a, b):
        for k in range(a, b):
            if out[k] != '\n': out[k] = ' '
    while i < n:
        c = s[i]
        if s.startswith('//', i):
            j = s.find('\n', i); j = n if j < 0 else j
            blank(i, j); i = j
        elif s.startswith('/*', i):
            j = s.find('*/', i + 2); j = n if j < 0 else j + 2
            blank(i, j); i = j
        elif c in '\'"`':
            j = i + 1
            while j < n and s[j] != c and (c == '`' or s[j] != '\n'):
                j += 2 if s[j] == '\\' else 1
            i, prev = j + 1, c
        elif c == '/' and (prev in REGEX_AFTER or prev == '' or re.search(r'\b(return|typeof|case|in|of|void)\s*$', s[max(0, i - 12):i])):
            j, cls = i + 1, False
            while j < n and s[j] != '\n' and (cls or s[j] != '/'):
                if s[j] == '\\': j += 1
                elif s[j] == '[': cls = True
                elif s[j] == ']': cls = False
                j += 1
            i, prev = j + 1, '/'
        else:
            if not c.isspace(): prev = c
            i += 1
    return ''.join(out)


STRANGER_FILES = ('docs/app/business.js', 'docs/app/claim.js', 'docs/app/email.js', 'docs/app/event.js')
ANON_RPCS = {'open_card', 'public_card', 'help_anon_read', 'help_missed'}   # card.js and signed-out help (app.js)
# calls on a stranger page that only a signed-in member is offered: anon has no execute on them, rightly
MEMBER_CALLS = {('docs/app/event.js', 'connect_request')}   # Connect, on a member's own guest invite (hidden events 11)
# app helpers that pass the arguments their callers build on to these functions: the callers are read instead
WRAPPERS = {'inviteToEvent': ('invite_people_to_event', 'invite_to_event'), 'inviteToBoard': ('board_invite_people', 'board_invite'),
            'bizcRead': ('business_contacts_table',)}
# sb.from(, and the forms the reader also takes for it: sb.from (…) with a space, sb['from'](…) and sb["from"](…)
FROM = r"""(?:\.\s*from|\[\s*(?:'from'|"from")\s*\])\s*\("""

def read_app(root):
    """What the app at <root>/docs/app/*.js reads, writes and calls, as far as the patterns can see, and where they
    can't: (selects, writes, upsert_updates, calls, unread, files). unread lists each write whose row isn't a plain
    literal (('write', file, line, table, kind)), each write to a table that isn't one string literal
    (('table', file, line, kind)), each select from one (('select', file, line)) and each call whose arguments can't
    be read (('call', file, line, name))."""
    texts = {os.path.relpath(f, root): strip_comments(open(f).read()) for f in sorted(glob.glob(os.path.join(root, 'docs', 'app', '*.js')))}
    src = ''.join(texts.values())   # every app file, so new modules are checked too
    consts = dict(re.findall(r"const (\w+) = '([^']+)';", src))
    line = lambda text, i: text.count('\n', 0, i) + 1
    selects = set()
    for m in re.finditer(FROM + r"\s*'(\w+)'\s*\)\s*\.\s*select\(\s*('([^']*)'|(\w+))", src):
        cols = m.group(3) if m.group(3) is not None else consts.get(m.group(4))
        if cols: selects.add((m.group(1), cols))
    writes = {}   # (table, 'insert' | 'update' | 'upsert' | 'delete') -> keys the app sends
    upsert_updates = set()   # tables with an upsert that updates on conflict (ignoreDuplicates needs insert only)
    calls = set()   # (function, keys the app sends or None if they can't be read, a stranger page calls it)
    unread = []
    for f, text in texts.items():
        for fm in re.finditer(FROM, text):
            close = obj_keys(text, fm.end() - 1, end=True)[2]   # the argument ends at the bracket that balances
            tm = re.fullmatch(r"\s*'(\w+)'\s*", text[fm.end():close])
            if not tm and re.compile(r"\s*\.\s*select\(").match(text, close + 1):   # .from(t).select(, .from(f(x)).select(
                unread.append(('select', f, line(text, fm.start()))); continue
            m = re.compile(r"\s*\.\s*(insert|update|upsert|delete)\(").match(text, close + 1)
            if not m: continue   # a select, or not a table (Array.from)
            if not tm:   # .from(table), .from(pick(x)): which table, the reader can't say
                unread.append(('table', f, line(text, fm.start()), m.group(1))); continue
            t, kind = tm.group(1), m.group(1)
            keys = writes.setdefault((t, kind), set())
            if kind == 'upsert' and 'ignoreDuplicates: true' not in text[m.end():text.find(';', m.end())]:
                upsert_updates.add(t)
            i = skip_ws(text, m.end())
            unk = True
            if text[i] == '{':
                ks, unk = obj_keys(text, i)
                keys.update(ks)
            elif text[i] == '[':   # an array of rows: every one must be a literal
                i, unk = skip_ws(text, i + 1), False
                while text[i] == '{':
                    ks, u, i = obj_keys(text, i, end=True)
                    keys.update(ks); unk = unk or u
                    i = skip_ws(text, i + 1)
                    if text[i] == ',': i = skip_ws(text, i + 1)
                if text[i] != ']' or text[skip_ws(text, i + 1)] not in '),': unk = True   # [..].concat(x): not just rows
            if unk and kind != 'delete': unread.append(('write', f, line(text, fm.start()), t, kind))
        for m in re.finditer(r"\b(?:rpc\w*|call)\(\s*'(\w+)'\s*([,)])", text):   # sb.rpc('…') and the modules' helpers
            keys = ()
            if m.group(2) == ',':
                i = skip_ws(text, m.end())
                if text[i] == '{':
                    ks, unk = obj_keys(text, i)
                    keys = None if unk else tuple(sorted(set(ks)))
                elif text[i] == 'n' and text.startswith('null', i): keys = ()
                else: keys = None
            if keys is None: unread.append(('call', f, line(text, m.start()), m.group(1)))
            calls.add((m.group(1), keys, (f in STRANGER_FILES and (f, m.group(1)) not in MEMBER_CALLS) or m.group(1) in ANON_RPCS))
        # the WRAPPERS (skipped.js's inviteToEvent / inviteToBoard, app.js's bizcRead) pass on what their callers build
        for m in re.finditer(r"(?<!function )\b(" + '|'.join(WRAPPERS) + r")\(", text):
            i = skip_ws(text, m.end())
            keys = None
            if text[i] == '{':
                ks, unk = obj_keys(text, i)
                keys = None if unk else tuple(sorted(set(ks)))
            if keys is None: unread.append(('call', f, line(text, m.start()), m.group(1)))
            for fn in WRAPPERS[m.group(1)]: calls.add((fn, keys, False))
    return selects, writes, upsert_updates, calls, unread, set(texts)


if not glob.glob(os.path.join(APP_ROOT, 'docs', 'app', '*.js')): bail(f'no app files (docs/app/*.js) in {APP_ROOT}')
selects, writes, upsert_updates, calls, unread, app_files = read_app(APP_ROOT)
args = [a for a in sys.argv[1:] if not a.startswith('--')]
if '--diff' in sys.argv:
    i = sys.argv.index('--diff')
    args = [a for a in args if a != (sys.argv[i + 1] if i + 1 < len(sys.argv) else None)]
MEMBER = args[0] if args else 'd213d6df-e263-4d50-ab71-2fd0d4f0eceb'
if not re.fullmatch(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}', MEMBER):
    sys.exit('the member id must be a uuid')

# saves the parser can't see because the row is built first (or spread in): keep these in step with app.js. A write
# whose row the reader can't see and that has no entry here stops the build (working-notes 12). An entry that is here
# but out of date can't be caught that way, and `--diff main` can't see it either: it lists every write whose row it
# can't read, and their entries here have to be checked by hand.
PROFILE = 'handle first_name last_name aka city city_id roles company linkedin locale avatar_path searchable card_photo auto_accept find_level find_by_handle find_by_email'   # searchable and find_by_handle: only older copies of the app send them
EXTRA = {('profiles', 'insert'): 'id onboard_started_at ' + PROFILE,
         ('profiles', 'update'): PROFILE + ' pass_on',
         ('conversations', 'insert'): 'owner body happened_on event_id log_event_id', ('conversations', 'update'): 'body happened_on event_id log_event_id updated_at',
         ('conversation_links', 'upsert'): 'conversation_id owner kind target',
         ('contact_notes', 'upsert'): 'owner contact how_met note',
         ('events', 'insert'): 'host_id business_id title description starts_at ends_at timezone venue address city capacity visibility email_guests links cover_path poster_path partners look poster_line venue_business_id lat lng',
         ('events', 'update'): 'title description starts_at ends_at timezone venue address city capacity visibility email_guests links detached cancelled cover_path poster_path partners look poster_line venue_business_id lat lng rev',
         ('event_series', 'update'): 'cover_path poster_path partners look poster_line venue_business_id lat lng rev', ('businesses', 'update'): 'logo_path',
         ('offline_contacts', 'insert'): 'name company roles email notes links', ('offline_contacts', 'update'): 'name company roles email notes links',
         ('met_at', 'insert'): 'owner member_id offline_id event_id log_event_id',
         ('work_emails', 'update'): 'title business_id business_typed said_no_to',   # only what changed is sent (new-look 04)
         ('profile_story', 'upsert'): 'id good_at how_got_good good_at_show how_got_good_show',   # the same
         ('business_follows', 'update'): 'event_invites news jobs creative'}
# The two lists below excuse sites the reader can't see, each with how many such sites its file has and why. More or
# fewer sites than the count stops the build (lines move with every edit, so they aren't the key): an entry excuses
# only what it was written for. Writes to a table named by a variable, by (file, kind):
UNREAD_TABLES = {
    ('docs/app/app.js', 'update'): (1, "withMedia in the new-event form: sb.from(table) is events or event_series; its "
                                       "columns, poster_path and partners, are in EXTRA for both"),
}
# Calls whose arguments the reader can't see, by (file, function). They are still checked (the function exists and
# members may run it). An entry's third item, when it has one, is the argument names those sites send, kept by hand:
# each list (space-separated; '' for none) is checked against the function as a read call's are. Like EXTRA, a list
# that is out of date can't be caught here: keep it in step with the call.
UNREAD_CALLS = {
    ('docs/app/admin.js', 'admin_feedback_set'): (1, 'setFb adds p_id to one change at a time (p_status or p_read)'),
    ('docs/app/app.js', 'wire_prefs_set'): (1, "the filters save sets p_types, p_genres or p_territories by name ('p_' + kind)"),
    ('docs/app/app.js', 'business_contacts_table'): (2, 'the bizcRead wrapper: its callers are read through bizcRead('),
    ('docs/app/boards.js', 'inviteToBoard'): (1, 'a list or picked people: one of two literals (p_board p_ids p_list p_as_moderator)'),
    ('docs/app/skipped.js', 'invite_people_to_event'): (1, 'the inviteToEvent wrapper: its callers are read through inviteToEvent('),
    ('docs/app/skipped.js', 'invite_to_event'): (1, 'the inviteToEvent wrapper: its callers are read through inviteToEvent('),
    ('docs/app/skipped.js', 'board_invite_people'): (1, 'the inviteToBoard wrapper: its callers are read through inviteToBoard('),
    ('docs/app/skipped.js', 'board_invite'): (1, 'the inviteToBoard wrapper: its callers are read through inviteToBoard('),
}


def diff(ref):
    """What the smoke test reads from the calls in the app here and not at <ref>, and the reverse: writes and their
    literal columns, calls and their argument names, selects. Both sides are read by this smoke.py with its EXTRA, so
    the lists compare. It can't see into a row built before the call: it lists those writes instead."""
    git = ['git', '-C', APP_ROOT]
    if subprocess.run(git + ['rev-parse', '--verify', '--quiet', ref + '^{commit}'], capture_output=True).returncode:
        bail(f'no such commit or branch here: {ref}')
    tmp = tempfile.mkdtemp(prefix='smoke-diff-')
    try:
        tar = subprocess.run(git + ['archive', ref, 'docs'], check=True, capture_output=True).stdout
        subprocess.run(['tar', '-x', '-C', tmp], input=tar, check=True)
        there = read_app(tmp)
    finally:
        shutil.rmtree(tmp)
    def cover(r):
        sel, wr, _, cl, un, _ = r
        wr = {k: set(v) for k, v in wr.items()}
        for k, v in EXTRA.items(): wr.setdefault(k, set()).update(v.split())
        fmt = lambda c: c[0] + ('(?)' if c[1] is None else '(' + ', '.join(c[1]) + ')') + (' for a stranger' if c[2] else '')
        blind = [(u[1], u[2], u[3] if u[0] == 'write' else '(table in a variable)', u[4] if u[0] == 'write' else u[3])
                 for u in un if u[0] in ('write', 'table')]   # (file, line, table, kind)
        return sel, wr, {c[0] for c in cl}, {fmt(c) for c in cl}, blind
    s1, w1, n1, c1, b1 = cover((selects, writes, upsert_updates, calls, unread, app_files))
    s0, w0, n0, c0, b0 = cover(there)
    out = []
    for (t, kind) in sorted(set(w1) | set(w0)):
        a, b = w1.get((t, kind)), w0.get((t, kind))
        if b is None: out.append(f'+ write {kind} {t}' + (f" (columns: {' '.join(sorted(a))})" if a else ''))
        elif a is None: out.append(f'- write {kind} {t}' + (f" (columns: {' '.join(sorted(b))})" if b else ''))
        else:
            out += [f'+ column {kind} {t}.{k}' for k in sorted(a - b)] + [f'- column {kind} {t}.{k}' for k in sorted(b - a)]
    out += [f'+ call {n}' for n in sorted(n1 - n0)] + [f'- call {n}' for n in sorted(n0 - n1)]
    both = n1 & n0
    out += [f'+ call {c}' for c in sorted(c1 - c0) if c.split('(')[0] in both] + [f'- call {c}' for c in sorted(c0 - c1) if c.split('(')[0] in both]
    out += [f'+ select {t}: {c}' for t, c in sorted(s1 - s0)] + [f'- select {t}: {c}' for t, c in sorted(s0 - s1)]
    count = lambda bl: {k: sum(1 for x in bl if (x[0], x[2], x[3]) == k) for k in {(x[0], x[2], x[3]) for x in bl}}
    k1, k0 = count(b1), count(b0)   # matched by file, table and kind, never by line or position
    for k in sorted(set(k1) | set(k0)):
        a, b = k1.get(k, 0), k0.get(k, 0)
        if a != b: out.append(f"{'+' if a > b else '-'} a write it can't see into: {k[2]} {k[1]} in {k[0]} ({a} here, {b} in {ref})")
    if out: out.insert(0, f'smoke.py --diff {ref}: lines starting + are in this tree and not in {ref}, lines starting - '
                          f"the reverse. Both are read with this tree's smoke.py and its EXTRA, so a change to EXTRA itself "
                          f'does not show here.')
    changed = bool(out)
    if b1: out += [f"Writes it can't see into (the row is built before the call or spread into it, or the table is in "
                   f"a variable): a change to these rows does not show here; check their EXTRA entries by hand."]
    out += [f'  {x[0]}:{x[1]}: {x[3]} {x[2]}' for x in sorted(b1, key=lambda x: (x[0], x[1], x[3]))]
    tail = n_(len(b1), 'write') + " it can't see into" + (' (listed above)' if b1 else '')
    out.append(tail if changed else f'smoke.py --diff {ref}: no difference in what it reads from the calls; {tail}')
    print('\n'.join(out))

if '--diff' in sys.argv:
    i = sys.argv.index('--diff')
    if i + 1 >= len(sys.argv): bail('usage: python3 tools/smoke.py --diff <ref>   (main, usually)')
    diff(sys.argv[i + 1])
    sys.exit(0)

# a row, table or arguments the reader can't see, beyond what EXTRA and the two lists excuse: stop before any SQL
stop = []
for u in unread:
    if u[0] == 'write' and (u[3], u[4]) not in EXTRA:
        stop.append(f'{u[1]}:{u[2]}: {u[4]} {u[3]}: the row is built before the call or spread into it, so its columns '
                    f"can't be read; list them in EXTRA in tools/smoke.py as ('{u[3]}', '{u[4]}')")
for kind, lst, what in (('table', UNREAD_TABLES, 'a write to a table that is not named in the call (.from(<name>))'),
                        ('call', UNREAD_CALLS, "a call whose arguments are not an object literal, so their names can't be read")):
    sites = {}
    for u in unread:
        if u[0] == kind: sites.setdefault((u[1], u[3]), []).append(f'{u[1]}:{u[2]}')
    for key in sorted(set(sites) | set(lst)):
        have, want = sites.get(key, []), lst.get(key, (0, ''))[0]
        name = 'UNREAD_TABLES' if kind == 'table' else 'UNREAD_CALLS'
        if key not in lst:
            stop += [f'{w}: {key[1]}: {what}; write it out in the call, or add {key} to {name} in tools/smoke.py with '
                     f'the count and the reason' for w in have]
        elif not have and (key[0] in app_files or not SRC):
            stop.append(f'{name} {key}: no such site any more; the entry is no longer needed, remove it')
        elif have and len(have) != want:
            stop.append(f"{name} {key} covers {want} site(s), and there are {len(have)}: {', '.join(have)}; "
                        + (f'lower its count to {len(have)}' if len(have) < want else 'write the new one out in the call, or raise the count with its reason'))
stop += [f"{u[1]}:{u[2]}: a select from a table that is not named in the call (.from(<name>).select(…)), so which "
         f"table it reads can't be said; name the table in the call" for u in unread if u[0] == 'select']
if stop:
    for s in stop: print('smoke.py: ' + s, file=sys.stderr)
    bail(f"{len(stop)} write(s), select(s) or call(s) it can't read; no SQL printed", 1)
# the argument names kept by hand in UNREAD_CALLS, for the sites this app has
for (f, fn), entry in UNREAD_CALLS.items():
    if len(entry) > 2 and f in app_files:
        for names in entry[2]: calls.add((fn, tuple(sorted(names.split())), f in STRANGER_FILES or fn in ANON_RPCS))

for k, v in EXTRA.items(): writes.setdefault(k, set()).update(v.split())

def ops(t, kind):   # privileges a write needs: an upsert needs update too, unless it skips duplicates
    if kind == 'upsert': return ('INSERT', 'UPDATE') if t in upsert_updates else ('INSERT',)
    return (kind.upper(),)

# functions the database offers members before every screen calls them (batch 2 and batch 3)
for fn in ('business_contacts_table', 'business_contact_remove', 'business_notes_list', 'business_note_add', 'business_note_delete',
           'directory_table', 'connect_request', 'connection_decline', 'my_requests', 'invite_people_to_event', 'board_invite_people', 'business_list_reach',
           'business_contacts_import', 'business_contact_add', 'business_imports_list', 'my_business_links', 'admin_request_flags',
           'admin_jobs', 'may_start',
           'connect_by_card'):   # new-look 120: only apps opened before a scan asked still call it, with these arguments
    calls.add((fn, None, False))
calls.add(('connect_by_card', ('p_face', 'p_handle', 'p_tag', 'p_token'), False))
# the inbox (new-look 106): with p_for, which its page doesn't send yet, and the welcome, which nothing calls yet. Then the calls it took the
# place of, which apps opened before it still make
for fn, names in (('inbox_page', 'p_before p_before_id p_for p_limit p_tab p_types'), ('inbox_welcome', ''),
                  ('my_notifications', 'lim p_all'), ('my_notification_count', 'p_all'), ('notifications_seen', 'p_all'), ('notifications_seen', '')):
    calls.add((fn, tuple(names.split()), False))

# the join form: one insert into signups, signed out. Its code is in docs/join.js since review-fixes 37 (the page's policy
# runs no inline script); before that, inline in docs/join.html, which an older tree (--from, --diff, SMOKE_SRC) still has.
jpath = os.path.join(APP_ROOT, 'docs', 'join.js')
if not os.path.exists(jpath): jpath = os.path.join(APP_ROOT, 'docs', 'join.html')
if not os.path.exists(jpath): bail(f'no join form at {jpath}')
join = open(jpath).read()
jm = re.search(r"var row = \{", join)
join_keys = set(obj_keys(join, jm.end() - 1)[0]) | set(re.findall(r"\brow\.(\w+) = ", join))

q = lambda s: "'" + s.replace("'", "''") + "'"
problems_at_build = []


# ---------- the SQL ----------
L = []
def add(*lines): L.extend(lines)
def as_(cl): return f"perform pg_temp.smoke_as({cl});"   # signed in with these claims
AS_ANON = "perform pg_temp.smoke_as(null);"                   # a stranger: no sign-in
BACK = "perform pg_temp.smoke_as('');"                        # back to the block's owner, no claims
ERR = "pg_temp.smoke_err(sqlerrm)"

def step(label, body):
    """One check in its own block: an error is a problem named by label, and the role it set is undone."""
    add("  begin", *["    " + x for x in body.strip('\n').split('\n')],
        f"  exception when others then bad := bad || ' | {label}: ' || {ERR}; end;", f"  {BACK}")

# 5. writes for real. Each try names the table and kind it covers; sample values for every column the app sends.
covered = set()
def cols_vals(t, kind, vals):
    keys = sorted(k for k in writes.get((t, kind), set()) if k != 'id' or kind != 'update')
    missing = [k for k in keys if k not in vals]
    if missing: problems_at_build.append(f'no sample value for {kind} {t}: {" ".join(missing)}')
    keys = [k for k in keys if k in vals]
    return keys, [vals[k] for k in keys]

def w_insert(t, actor, vals, into=None, conflict=None, ignore=False, kind='insert'):
    keys, vs = cols_vals(t, kind, vals)
    covered.add((t, kind))
    tail = ''
    if kind == 'upsert':
        tail = f" on conflict ({conflict}) do " + ('nothing' if ignore else 'update set ' + ', '.join(f'{k} = excluded.{k}' for k in keys))
    ret = f' returning id into {into}' if into else ''
    step(f'{kind} {t}', f"""{as_(actor)}
insert into public.{t} ({', '.join(keys)}) values ({', '.join(vs)}){tail}{ret};
get diagnostics n = row_count;
if n >= 1 or ({'true' if ignore else 'false'}) then ok := ok + 1; else bad := bad || ' | {kind} {t}: no row'; end if;""")

def w_update(t, actor, where, vals=None):
    vals = vals or {}
    keys = sorted(k for k in writes.get((t, 'update'), set()) if k != 'id')
    covered.add((t, 'update'))
    sets = ', '.join(f'{k} = {vals.get(k, k)}' for k in keys)
    step(f'update {t}', f"""{as_(actor)}
update public.{t} set {sets} where {where};
get diagnostics n = row_count;
if n >= 1 then ok := ok + 1; else bad := bad || ' | update {t}: no row changed'; end if;""")

def w_delete(t, actor, where):
    covered.add((t, 'delete'))
    step(f'delete {t}', f"""{as_(actor)}
delete from public.{t} where {where};
get diagnostics n = row_count;
if n >= 1 then ok := ok + 1; else bad := bad || ' | delete {t}: no row deleted'; end if;""")

def cant(name, actor, sql, known=False):
    """A "can't": sql sets n to the rows it read or changed; a refusal (42501, or a guard's raise) counts as none."""
    hit = (f"known := known || '; ' || {q(name)};" if known else f"bad := bad || ' | can''t: ' || {q(name)};")
    note = q(name + " (closed now: make it a plain can't)")
    closed = f" known := known || '; ' || {note};" if known else ''
    switch = AS_ANON if actor == 'anon' else as_(actor)
    add("  begin", f"    {switch}", "    begin",
        *["      " + x for x in sql.strip('\n').split('\n')],
        "    exception when insufficient_privilege or raise_exception then n := 0; end;",
        f"    {BACK}",
        f"    if n = 0 then ok := ok + 1;{closed} else {hit} end if;",
        f"  exception when others then bad := bad || ' | can''t ' || {q(name)} || ': the check broke: ' || {ERR}; end;",
        f"  {BACK}")


add("do $smoke$",
    "declare ok int := 0; bad text := ''; known text := ''; r record; n int; j jsonb;",
    "  m uuid := '@M@'; cl_m text; adm uuid; cl_adm text; cl_s text;",
    "  b uuid; c uuid; d uuid; u uuid; v uuid; nn uuid; cl_b text; cl_c text; cl_d text; cl_n text; cl_u text; cl_v text; sid uuid; nemail text;",
    "  bb uuid; bd uuid; bm uuid; ev_b uuid; ev_h uuid; ev_n uuid; sr_b uuid; sr_h uuid; ev_ho uuid; hn1 uuid; hn2 uuid; hn3 uuid; ev_d uuid; ev_dd uuid; sr_d uuid; oc_b uuid; tk uuid; gtok uuid; etok uuid; ctok uuid; drep uuid; dcode uuid; zword text;",
    "  bh text; bbh text; bcode uuid; we uuid; oc uuid; le uuid; mt uuid; cv uuid; cn uuid; sm uuid; em uuid;",
    "begin",
    "  -- smoke: loops (smoke_compact.py passes this form through as it is)",
    "  execute $member$",
    re.sub(r'\A(--.*\n)+', '', open(os.path.join(HERE, 'rollback_tests', 'test_member.sql')).read()),   # without its header comment
    "$member$;",
    # an error message as it may be printed: no emails, ids or quoted text
    "  execute $err$ create or replace function pg_temp.smoke_err(msg text) returns text language sql immutable as $f$",
    "    select left(regexp_replace(regexp_replace(regexp_replace(coalesce(msg, ''), '[^\\s@'']+@[^\\s@'']+', '<email>', 'g'),",
    "      '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}', '<id>', 'g'),",
    "      '''[^'']*''|“[^”]*”|‘[^’]*’|\\([^()]*=[^()]*\\)', '<value>', 'g'), 200) $f$ $err$;",
    "  -- who the next statements run as: claims (a member), null (a stranger) or '' (the block's owner, no claims)",
    "  execute $as$ create or replace function pg_temp.smoke_as(cl text) returns void language plpgsql as $f$ begin",
    "    if cl = '' then reset role; perform set_config('request.jwt.claims', '{}', true);",
    "    elsif cl is null then perform set_config('request.jwt.claims', '{\"role\":\"anon\"}', true); set local role anon;",
    "    else perform set_config('request.jwt.claims', cl, true); set local role authenticated; end if; end $f$ $as$;",
    "  cl_m := json_build_object('sub', m, 'role', 'authenticated')::text;",
    "",
    "  -- 1. every select the app makes, as the member",
    f"  {as_('cl_m')}",
    "  for r in select * from (values " + ",".join(f"({q(t)},{q(c)})" for t, c in sorted(selects)) + ") v(t, c) loop",
    "    begin execute format('select 1 from (select %s from public.%I limit 1) x', r.c, r.t); ok := ok + 1;",
    f"    exception when others then bad := bad || ' | select ' || r.t || '(' || left(r.c, 40) || '): ' || {ERR}; end;",
    "  end loop;",
    f"  {BACK}",
    "  -- 2. members hold the privilege for every column the app writes (an upsert needs insert and update, unless it skips duplicates)",
    "  for r in select * from (values " + ",".join(
        f"({q(t)},{q(k)},{q(op)})" for (t, kind), keys in sorted(writes.items()) if kind != 'delete'
        for op in ops(t, kind) for k in sorted(keys)
        if not (op == 'UPDATE' and k == 'id' and kind == 'update')) + ") v(t, c, p) loop",
    "    if not has_column_privilege('authenticated', 'public.' || r.t, r.c, r.p) then bad := bad || ' | ' || lower(r.p) || ' ' || r.t || '.' || r.c; else ok := ok + 1; end if;",
    "  end loop;",
    "  -- 3. every function the app calls: it exists, members may run it (strangers too, from a stranger page), and it takes",
    "  -- the argument names the app sends (all its arguments without a default among them, and none it doesn't know).",
    "  execute $fnok$ create or replace function pg_temp.smoke_fn_ok(fn text, keys text[], anon boolean) returns boolean language sql stable as $f$",
    "    select exists (select 1 from pg_proc p cross join lateral (",
    "        select coalesce(array_agg(x.nm order by x.o), '{}') as nm from unnest(p.proargnames,",
    "          coalesce(p.proargmodes::text[], array_fill('i'::text, array[coalesce(cardinality(p.proargnames), 0)]))) with ordinality x(nm, md, o)",
    "        where x.md in ('i', 'b', 'v')) a",
    "      where p.proname = fn and p.pronamespace = 'public'::regnamespace and has_function_privilege('authenticated', p.oid, 'EXECUTE')",
    "        and (not anon or has_function_privilege('anon', p.oid, 'EXECUTE'))",
    "        and (keys is null or (keys <@ a.nm and a.nm[1:p.pronargs - p.pronargdefaults] <@ keys))) $f$ $fnok$;",
    "  for r in select * from (values " + ",".join(
        f"({q(fn)},{'null' if keys is None else 'array[' + ','.join(q(k) for k in keys) + ']'}::text[],{str(anon).lower()})"
        for fn, keys, anon in sorted(calls, key=lambda x: (x[0], x[1] is None, x[1] or (), x[2]))) + ") v(fn, keys, anon) loop",
    "    if pg_temp.smoke_fn_ok(r.fn, r.keys, r.anon) then ok := ok + 1;",
    "    else bad := bad || ' | rpc ' || r.fn || coalesce('(' || array_to_string(r.keys, ',') || ')', '') || case when r.anon then ' for a stranger' else '' end;",
    "    end if;",
    "  end loop;",
    "",
    "  -- 4. test people, made through the real doors. Bea runs Zzsmoke Bea Records (an event with a street address, a weekly",
    "  -- series, a guest invite); Cal is an ordinary member; Dov runs another business and is on Bea's team until she",
    "  -- removes him; Una and Vic are members who aren't findable. Bea introduced Una and Vic, not through any business,",
    "  -- and is connected to Una.",
    "  b := pg_temp.test_member('zzsmoke.bea', 'Bea', p_business => 'Zzsmoke Bea Records');",
    "  c := pg_temp.test_member('zzsmoke.cal', 'Cal');",
    "  d := pg_temp.test_member('zzsmoke.dov', 'Dov', p_business => 'Zzsmoke Dov Records');",
    "  u := pg_temp.test_member('zzsmoke.una', 'Una');",
    "  v := pg_temp.test_member('zzsmoke.vic', 'Vic');",
    "  select business_id into bb from public.business_members where profile_id = b;",
    "  select business_id into bd from public.business_members where profile_id = d;",
    "  select handle into bbh from public.businesses where id = bb;",
    "  cl_b := json_build_object('sub', b, 'role', 'authenticated')::text; cl_c := json_build_object('sub', c, 'role', 'authenticated')::text;",
    "  cl_d := json_build_object('sub', d, 'role', 'authenticated')::text; cl_u := json_build_object('sub', u, 'role', 'authenticated')::text;",
    "  cl_v := json_build_object('sub', v, 'role', 'authenticated')::text;",
    "  select a.user_id into adm from private.admins a join public.profiles p on p.id = a.user_id",
    "    join private.admin_kind_can k on k.kind = a.kind and k.can in ('signups', '*') order by a.user_id limit 1;",
    "  cl_adm := json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp',",
    "    'timestamp', extract(epoch from now())::bigint)))::text;",
    f"  {as_('cl_b')}",
    "  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility)",
    "  values (b, bb, 'Zzsmoke night', now() + interval '20 days', 'Pacific/Auckland', 'Zzsmoke Bar', '1 Zzsmoke Street', 'Lima', 'public') returning id into ev_b;",
    "  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city)",
    "  values (bb, b, 'Zzsmoke Thursdays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 30, 'Lima') returning id into sr_b;",
    "  insert into public.offline_contacts (name, email) values ('Zzsmoke Guest', 'zzsmoke.guest@example.test') returning id into oc_b;",
    f"  {BACK}",
    "  select p.handle, k.code into bh, bcode from public.profiles p join public.cards k on k.profile_id = p.id and k.kind = 'personal' where p.id = b limit 1;",
    "  insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev_b, oc_b, b, bb) returning link_token into gtok;",
    "  insert into public.email_links (profile_id, sender_kind, sender_id, kind) values (c, 'business', bb, 'invites') returning token into etok;",
    "  insert into public.email_confirms (profile_id, action) values (c, jsonb_build_object('what', 'invites', 'sender_kind', 'business', 'sender_id', bb))",
    "  returning token into ctok;",
    "  insert into public.business_members (business_id, profile_id, role) values (bb, d, 'admin'), (bd, b, 'team');   -- as after accepted invites",
    "  insert into public.introductions (introducer, person_a, person_b) values (b, u, v);",
    "  insert into public.connections (requester, addressee, status, source, accepted_at) values (b, u, 'accepted', 'app', now());",
    f"  {as_('cl_d')}",
    "  insert into public.events (host_id, business_id, title, starts_at, timezone, city) values (d, bb, 'Zzsmoke Dov at Bea', now() + interval '21 days', 'Pacific/Auckland', 'Lima')",
    "  returning id into ev_d;",
    "  insert into public.events (host_id, business_id, title, starts_at, timezone, city) values (d, bd, 'Zzsmoke Dov night', now() + interval '22 days', 'Pacific/Auckland', 'Lima')",
    "  returning id into ev_dd;",
    "  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on) values (bd, d, 'Zzsmoke Dov weekly', 'Pacific/Auckland', '20:00', current_date + 7, current_date + 30)",
    "  returning id into sr_d;",
    f"  {BACK}",
    f"  {as_('cl_b')}",
    "  perform public.team_remove(bb, d);   -- Bea takes Dov off her team",
    f"  {BACK}",
    "  -- a hidden event of Bea's business, made by her as the form makes it (hidden events 04), and one hidden night of her",
    "  -- weekly series, which isn't hidden itself; Cal is a regular of that series",
    f"  {as_('cl_b')}",
    "  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests)",
    "  values (b, bb, 'Zzsmoke private dinner', now() + interval '23 days', 'Pacific/Auckland', 'Lima', 'hidden', true) returning id into ev_h;",
    "  select id into ev_n from public.events where series_id = sr_b order by occurs_on limit 1;",
    "  update public.events set visibility = 'hidden', detached = true where id = ev_n;",
    f"  {BACK}",
    "  insert into public.series_regulars (series_id, profile_id) values (sr_b, c);",
    "  -- a hidden series of Bea's, made as the form makes it, one night of it opened to all members (hidden events 05)",
    f"  {as_('cl_b')}",
    "  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility, email_guests)",
    "  values (bb, b, 'Zzsmoke private Fridays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 30, 'Lima', 'hidden', false) returning id into sr_h;",
    "  select id into ev_ho from public.events where series_id = sr_h order by occurs_on limit 1;",
    "  update public.events set visibility = 'members', detached = true where id = ev_ho;",
    f"  {BACK}",
    "  -- one guest going (so a reader) and one invite on ev_h, for the must-nots below (hidden events 02)",
    "  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, u, 'going', 'public');",
    "  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, v, b, bb);",
    "  ok := ok + 1;",
    "",
    "  -- 5. every direct write the app makes, for real, as the member (rolled back with everything else)",
)

TODAY = 'current_date'
w_update('profiles', 'cl_m', 'id = m')
# new-look 65c: the main city, picked (the city and its link) and as an older page sends it (the city alone); the list it's picked from
step('a main city', f"""{as_('cl_m')}
update public.profiles set city = k.name, city_id = k.id from public.cities k where k.name = 'Lima' and k.main and profiles.id = m;
if exists (select 1 from public.profiles where id = m and city = 'Lima' and city_id is not null and country_code = 'PE') then ok := ok + 1; else bad := bad || ' | a main city: picked, not linked'; end if;
update public.profiles set city = 'Tokyo' where id = m;
if exists (select 1 from public.profiles p join public.cities k on k.id = p.city_id where p.id = m and k.name = 'Tokyo' and p.country_code = 'JP') then ok := ok + 1; else bad := bad || ' | a main city: the city alone, not linked'; end if;
update public.profiles set city = null, city_id = null where id = m;
if exists (select 1 from public.profiles where id = m and city is null and city_id is null and country_code is null) then ok := ok + 1; else bad := bad || ' | a main city: not cleared'; end if;
if (select count(*) from public.cities where main) >= 125 then ok := ok + 1; else bad := bad || ' | a main city: the list'; end if;""")
w_insert('profile_private', 'cl_m', kind='upsert', conflict='id', vals={
    'id': 'm', 'channels': "coalesce((select x.channels from public.profile_private x where x.id = m), '{}'::jsonb)",
    'card_shows': "coalesce((select x.card_shows from public.profile_private x where x.id = m), '{\"email\":false,\"work_email\":false,\"channels\":true}'::jsonb)",
    'birth_day': '(select x.birth_day from public.profile_private x where x.id = m)', 'birth_month': '(select x.birth_month from public.profile_private x where x.id = m)',
    'birthday_shown': '(select x.birthday_shown from public.profile_private x where x.id = m)'})   # the Settings switch (new-look 104)
w_update('profile_private', 'cl_m', 'id = m')
w_insert('businesses', 'cl_m', into='bm', vals={'name': "'Zzsmoke Records'", 'handle': "'zzsmoke' || substr(md5(random()::text), 1, 8)", 'city': "'Lima'",
                                               'parent_id': 'null', 'created_by': 'm'})
w_update('businesses', 'cl_m', 'id = bm')
# A work email lands only once its inbox confirms it (ticket 51), so the app never inserts one: the face to edit and
# remove is made here as the database owner, the way a confirmed one is written.
add("  insert into public.work_emails (profile_id, email, title, business_id, position)",
    "  values (m, 'zzsmoke.m@work.example.test', 'Smoke', bm, 99) returning id into we;")
w_update('work_emails', 'cl_m', 'id = we')
w_delete('work_emails', 'cl_m', 'id = we')
# a business name as typed (new-look 93), by hand until the app calls it (new-look 04): Una adds an address, names the
# business on the waiting request, opens the link, and her work card shows the name with no page; then she links Bea's page
step('a typed business name', f"""{as_('cl_u')}
we := (public.work_email_add(p_email => 'zzsmoke.una@work.example.test', p_business => null, p_title => 'Smoke', p_position => 0, p_replaces => null) ->> 'id')::uuid;
if public.work_email_name_set(p_request => we, p_name => ' Zzsmoke Typed ') ->> 'status' = 'saved' then ok := ok + 1; else bad := bad || ' | work_email_name_set: not saved'; end if;
{BACK}
select x.token into tk from public.work_email_messages x where x.request_id = we;
{as_('cl_u')}
j := public.work_email_confirm(p_token => tk);
we := (j ->> 'id')::uuid;
{BACK}
select x.code into tk from public.cards x where x.work_email_id = we;
{AS_ANON}
j := public.open_card(p_handle => 'zzsmoke', p_token => tk, p_face => null, p_tag => null);
if j ->> 'company' = 'Zzsmoke Typed' and j -> 'face' = 'null' and j ->> 'roles' = 'Smoke' then ok := ok + 1; else bad := bad || ' | a typed business name is not on its card'; end if;
{as_('cl_u')}
update public.work_emails set business_id = bb where id = we;
if exists (select 1 from public.work_email_links where work_email_id = we and business_id = bb and action = 'linked' and how = 'update' and typed_first) then ok := ok + 1;
else bad := bad || ' | linking a page left no row in work_email_links'; end if;
delete from public.work_emails where id = we;
if exists (select 1 from public.work_email_links where work_email_id = we and action = 'unlinked' and how = 'email_removed') then ok := ok + 1;
else bad := bad || ' | a work email removed left no row in work_email_links'; end if;""")
# what people do (new-look 103 part 4a), by hand until the app calls it (part 4b): Una picks a main role, adds another and
# swaps them; Bea sets her role at her business; a save of the column by today's forms is a typed main role
step('roles', f"""{as_('cl_u')}
select i.id into tk from public.industry_roles i where i.id = md5('industry_role:Music producer')::uuid;
j := public.role_main_set(p_role => tk);
if j -> 'main' ->> 'role' = tk::text and exists (select 1 from public.profiles where id = u and role_id = tk and roles = j -> 'main' ->> 'name') then ok := ok + 1; else bad := bad || ' | role_main_set: not the one picked'; end if;
j := public.role_other_add(p_words => 'Zzsmoke Curator');
j := public.role_other_to_main(p_id => (j -> 'others' -> 0 ->> 'id')::uuid);
if j -> 'main' ->> 'name' = 'Zzsmoke Curator' and j -> 'others' -> 0 ->> 'role' = tk::text and jsonb_array_length(j -> 'others') = 1 then ok := ok + 1; else bad := bad || ' | role_other_to_main: the two did not change places'; end if;
j := public.role_other_remove(p_id => (j -> 'others' -> 0 ->> 'id')::uuid);
j := public.role_offer_answer(p_role => tk, p_use => true);   -- no offer stands, so nothing changes
if j -> 'others' = '[]'::jsonb and j -> 'main' ->> 'name' = 'Zzsmoke Curator' then ok := ok + 1; else bad := bad || ' | role_other_remove or role_offer_answer'; end if;
update public.profiles set roles = 'Zzsmoke typed' where id = u;
j := public.my_roles();
if j -> 'main' ->> 'name' = 'Zzsmoke typed' and j -> 'main' -> 'role' = 'null'::jsonb then ok := ok + 1; else bad := bad || ' | a role saved on the profile is not the main one'; end if;
update public.profiles set roles = 'Producer' where id = u;
{BACK}
{as_('cl_b')}
j := public.role_business_set(p_business => bb, p_role => tk);
if exists (select 1 from public.business_members where business_id = bb and profile_id = b and role_id = tk and title_own) then ok := ok + 1; else bad := bad || ' | role_business_set: not on the team'; end if;""")
w_insert('offline_contacts', 'cl_m', into='oc', vals={'name': "'Zzsmoke Contact'", 'company': 'null', 'roles': 'null', 'email': 'null', 'notes': 'null', 'links': "'[]'"})
w_update('offline_contacts', 'cl_m', 'id = oc')
# the Ext ID (new-look 105 part 2), by hand until the app saves it: on a typed-in contact, then on a member's own note of someone
step('Ext ID of a typed-in contact', f"""{as_('cl_m')}
update public.offline_contacts set ext_id = 'Zzsmoke 0417' where id = oc;
get diagnostics n = row_count;
if n = 1 and exists (select 1 from public.offline_contacts where id = oc and ext_id = 'Zzsmoke 0417') then ok := ok + 1; else bad := bad || ' | Ext ID of a typed-in contact: not saved'; end if;""")
w_insert('my_log_events', 'cl_m', into='le', vals={'name': "'Zzsmoke night'", 'happened_on': TODAY, 'place': 'null'})
w_update('my_log_events', 'cl_m', 'id = le')
w_insert('met_at', 'cl_m', into='mt', vals={'owner': 'm', 'member_id': 'null', 'offline_id': 'oc', 'event_id': 'null', 'log_event_id': 'le'})
w_delete('met_at', 'cl_m', 'id = mt')
w_insert('conversations', 'cl_m', into='cv', vals={'owner': 'm', 'body': "'Smoke test'", 'happened_on': TODAY, 'event_id': 'null', 'log_event_id': 'null'})
w_update('conversations', 'cl_m', 'id = cv', {'updated_at': 'now()'})
w_insert('conversation_links', 'cl_m', vals={'conversation_id': 'cv', 'owner': 'm', 'kind': "'offline'", 'target': 'oc'})
w_insert('conversation_links', 'cl_m', kind='upsert', conflict='conversation_id, kind, target', ignore=True,
         vals={'conversation_id': 'cv', 'owner': 'm', 'kind': "'offline'", 'target': 'oc'})
w_delete('conversation_links', 'cl_m', 'conversation_id = cv')
w_delete('conversations', 'cl_m', 'id = cv')
w_delete('my_log_events', 'cl_m', 'id = le')
w_delete('offline_contacts', 'cl_m', 'id = oc')
# Connecting goes through functions (ticket 43): the member asks Cal, Cal accepts, and the database writes the first link
step('connect_request', f"""{as_('cl_m')}
cn := (public.connect_request(c, null, 'app') ->> 'connection_id')::uuid;
if cn is not null then ok := ok + 1; else bad := bad || ' | connect_request: no request'; end if;""")
step('connection_accept', f"""{as_('cl_c')}
j := public.connection_accept(cn);
{BACK}
if j ->> 'state' = 'connected' and exists (select 1 from public.first_links where member_a = least(m, c) and member_b = greatest(m, c))
then ok := ok + 1; else bad := bad || ' | connection_accept: not connected, or no first link'; end if;""")
w_insert('contact_notes', 'cl_m', kind='upsert', conflict='owner, contact', vals={'owner': 'm', 'contact': 'c', 'how_met': "'Smoke test'", 'note': 'null', 'ext_id': "'Zzsmoke 0416'"})
step('Ext ID of a member', f"""{as_('cl_m')}
insert into public.contact_notes (owner, contact, ext_id) values (m, c, 'Zzsmoke 0417') on conflict (owner, contact) do update set owner = excluded.owner, contact = excluded.contact, ext_id = excluded.ext_id;
if exists (select 1 from public.contact_notes where owner = m and contact = c and ext_id = 'Zzsmoke 0417' and how_met = 'Smoke test') then ok := ok + 1; else bad := bad || ' | Ext ID of a member: not saved, or the line beside it went'; end if;""")
# new-look 111 part 1b: a connection comes up by the address they sign in with, in the menu's search and in Contacts, and for nobody else
step('a connection by their email', f"""{as_('cl_m')}
n := (public.search_v2('zzsmoke.cal@example.test', 'people') ->> 'total')::int * 10 + (public.my_contacts_table(p_q => 'zzsmoke.cal@example.test') ->> 'total')::int;
if n = 11 then ok := ok + 1; else bad := bad || ' | a connection by their email: not found, or not once'; end if;
{as_('cl_u')}
n := (public.search_v2('zzsmoke.cal@example.test') -> 'found' ->> 'people')::int + (public.my_contacts_table(p_q => 'zzsmoke.cal@example.test') ->> 'total')::int;
if n = 0 then ok := ok + 1; else bad := bad || ' | a connection by their email: found by someone not connected'; end if;""")
# new-look 58: a disconnect puts each in the other's contacts, and is recorded
step('connection_remove', f"""{as_('cl_m')}
j := public.connection_remove(p_connection => cn);
{BACK}
if j ->> 'state' = 'removed' and exists (select 1 from public.first_links where member_a = least(m, c) and member_b = greatest(m, c))
   and (select count(*) from public.saved_contacts where removed_at is null and ((owner = m and member = c) or (owner = c and member = m))) = 2
   and exists (select 1 from private.connection_endings where connection_id = cn and ended_by = m and how = 'removed')
then ok := ok + 1; else bad := bad || ' | connection_remove: not removed, the first link went, or it was not saved and recorded'; end if;""")
step('connection_decline', f"""{as_('cl_m')}
cn := (public.connect_request(d, null, 'event_invite') ->> 'connection_id')::uuid;
if (select source from public.connections where id = cn) = 'event_invite' then ok := ok + 1; else bad := bad || ' | connect_request: the source event_invite was not kept'; end if;
{as_('cl_d')}
j := public.connection_decline(cn);
if j ->> 'state' = 'declined' then ok := ok + 1; else bad := bad || ' | connection_decline: not declined'; end if;""")
# new-look 120: a scan asks. Dov, who pressed Not now, shows his code; the member scans it; Dov is asked again and accepts
step('ask_by_card', f"""select k.id, k.code into we, tk from public.cards k where k.profile_id = d and k.kind = 'personal';
{as_('cl_d')}
if public.asks_for_me(cn) = '[]'::jsonb then ok := ok + 1; else bad := bad || ' | asks_for_me: an ask put off is still there'; end if;
perform public.record_share(we, 'show', 'zzsmokeshow1');
{as_('cl_m')}
if public.card_state('zzsmoke', tk, null, 'zzsmokeshow1') ->> 'state' = 'asked' then ok := ok + 1; else bad := bad || ' | card_state: not asked'; end if;
j := public.ask_by_card(p_handle => 'zzsmoke', p_token => tk, p_face => null, p_tag => 'zzsmokeshow1');
if j ->> 'state' = 'sent' and (j ->> 'connection_id')::uuid = cn then ok := ok + 1; else bad := bad || ' | ask_by_card: not sent'; end if;
{as_('cl_d')}
if (public.asks_for_me() -> 0 ->> 'in_person')::boolean then ok := ok + 1; else bad := bad || ' | asks_for_me: the scan is not there, or not in person'; end if;
j := public.connection_accept(cn);
{BACK}
if exists (select 1 from public.connections where id = cn and status = 'accepted')
   and exists (select 1 from public.first_links where connection_id = cn and source = 'scan' and via_share is not null)
then ok := ok + 1; else bad := bad || ' | an accepted scan: not connected, or no first link'; end if;
{as_('cl_m')}
if public.card_state('zzsmoke', tk) ->> 'state' = 'connected' then ok := ok + 1; else bad := bad || ' | card_state: not connected'; end if;
perform public.connection_remove(cn);""")
step('connection_take_back', f"""{as_('cl_m')}
cn := (public.connect_request(c, null, 'app') ->> 'connection_id')::uuid;
if public.connection_take_back(cn) ->> 'state' = 'taken_back' and public.connect_request(c, null, 'app') ->> 'state' = 'wait' then ok := ok + 1;
else bad := bad || ' | connection_take_back: not taken back, or the wait does not hold'; end if;""")
# new-look 58: a block. Cal blocks Dov, whose ask and scan are answered and kept but make nothing; unblocked, he can ask
step('member_block', f"""select code into tk from public.cards where profile_id = c and kind = 'personal';
{as_('cl_c')}
if jsonb_typeof(public.block_question(d) -> 'shared') = 'array' and jsonb_typeof(public.block_question(d) -> 'businesses') = 'array' then ok := ok + 1; else bad := bad || ' | block_question: no places'; end if;
j := public.member_block(d);
if j ->> 'state' = 'blocked' and jsonb_typeof(j -> 'shared') = 'array' then ok := ok + 1; else bad := bad || ' | member_block: not blocked'; end if;
if public.my_blocks() -> 0 ->> 'id' = d::text and jsonb_array_length(public.my_blocks()) = 1 then ok := ok + 1; else bad := bad || ' | my_blocks: not the one blocked'; end if;
if public.my_contacts_table(p_limit => 500)::text not like '%' || d::text || '%' then ok := ok + 1; else bad := bad || ' | my_contacts_table: has someone you block'; end if;
j := public.my_contacts_table(p_limit => 500, p_filters => '{{"choices": true, "kind": ["connected", "on_app"], "city": []}}');
if (j -> 'choices' ->> 'all')::int = (public.my_contacts_table() ->> 'total')::int and (j ->> 'total')::int = jsonb_array_length(j -> 'rows') and j::text not like '%' || d::text || '%'
then ok := ok + 1; else bad := bad || ' | my_contacts_table, choices: counts someone you block, or none given'; end if;
if public.directory_table(p_limit => 500)::text not like '%' || d::text || '%' then ok := ok + 1; else bad := bad || ' | directory_table: has someone you block'; end if;
if public.connect_request(d, null, 'app') ->> 'state' = 'blocked' then ok := ok + 1; else bad := bad || ' | connect_request: the one who blocked is not told so'; end if;""")
step('an ask and a scan by someone blocked', f"""{as_('cl_d')}
if public.connect_request(c, null, 'app') = '{{"state": "unavailable"}}' then ok := ok + 1; else bad := bad || ' | connect_request: someone blocked is not refused'; end if;
if public.ask_by_card('zzsmoke', tk) = '{{"state": "unavailable"}}' then ok := ok + 1; else bad := bad || ' | ask_by_card: someone blocked is not refused'; end if;
if public.connect_by_card('zzsmoke', tk) is null then ok := ok + 1; else bad := bad || ' | connect_by_card: someone blocked is not refused'; end if;
if public.my_blocks() = '[]'::jsonb and public.card_state('zzsmoke', tk) ->> 'state' = 'none' then ok := ok + 1; else bad := bad || ' | someone blocked can see it'; end if;
{BACK}
if not exists (select 1 from public.connections where c in (requester, addressee) and d in (requester, addressee))
   and (select count(*) from private.block_attempts where member = d and to_member = c) = 2 then ok := ok + 1;
else bad := bad || ' | a blocked ask: something was made, or the attempts are not kept'; end if;""")
step('a reply by someone blocked', f"""insert into public.boards (slug, name, created_by) values ('zzsmoke-block', 'Zzsmoke block', c) returning id into cn;
insert into public.board_members (board_id, profile_id, joined_via) values (cn, c, 'admin'), (cn, d, 'admin') on conflict do nothing;
{as_('cl_c')}
cn := public.board_post_create(cn, 'discussion', 'Zzsmoke block', 'Anyone?', null);
{as_('cl_d')}
perform public.board_reply_create(cn, 'Zzsmoke a reply');
perform public.board_reply_create(cn, 'Zzsmoke @[Cal](m:' || c || ')');
{BACK}
if (select count(*) from public.board_replies where post_id = cn) = 2 then ok := ok + 1; else bad := bad || ' | board_reply_create: the replies of someone blocked are not kept'; end if;
if not exists (select 1 from public.notifications where profile_id = c and post_id = cn) then ok := ok + 1; else bad := bad || ' | a notice of a reply by someone blocked'; end if;""")
# the inbox (new-look 106 part 1): Cal's welcome, made once, read, Done and put back. Dov can't mark it, and doesn't see it
step('the inbox', f"""{as_('cl_c')}
if public.inbox_welcome() = '{{"made": true}}' and public.inbox_welcome() = '{{"made": false}}' then ok := ok + 1; else bad := bad || ' | inbox_welcome: not once'; end if;
j := public.inbox_page(p_tab => 'priority', p_types => '{{other}}', p_for => c, p_before => null, p_before_id => null, p_limit => 5) -> 'rows' -> 0;
if j ->> 'kind' = 'inbox_welcome' and not (j ->> 'read')::boolean and not (j ->> 'done')::boolean then ok := ok + 1; else bad := bad || ' | inbox_page: the welcome is not there'; end if;
{as_('cl_d')}
if public.inbox_read(p_id => (j ->> 'id')::bigint) ->> 'found' = 'false' and public.inbox_done(p_id => (j ->> 'id')::bigint, p_on => true) ->> 'found' = 'false'
   and not exists (select 1 from jsonb_array_elements(public.inbox_page('everything', p_limit => 100) -> 'rows') x(v) where x.v ->> 'id' = j ->> 'id') then ok := ok + 1;
else bad := bad || ' | can\'\'t: read or mark someone else\'\'s message'; end if;
{as_('cl_c')}
if (public.inbox_page('priority') -> 'rows' -> 0) = j then ok := ok + 1; else bad := bad || ' | someone else marked a message'; end if;
n := (public.inbox_count() ->> 'unread')::int;
if (public.inbox_read((j ->> 'id')::bigint) ->> 'unread')::int = n - 1 then ok := ok + 1; else bad := bad || ' | inbox_read: the number did not fall by one'; end if;
perform public.inbox_done((j ->> 'id')::bigint, true);
if public.inbox_page('done') -> 'rows' -> 0 ->> 'id' = j ->> 'id' then ok := ok + 1; else bad := bad || ' | inbox_done: not in Done'; end if;
perform public.inbox_done((j ->> 'id')::bigint, false);
if (public.inbox_page('priority') -> 'rows' -> 0) = j || '{{"read": true}}' and jsonb_array_length(public.inbox_page('done') -> 'rows') = 0 then ok := ok + 1; else bad := bad || ' | inbox_done: put back, not as it stood'; end if;""")
for call in ('inbox_page()', 'inbox_count()', 'inbox_read(1)', 'inbox_done(1)', 'inbox_welcome()'):
    cant(f"call {call.split('(')[0]} (a stranger)", 'anon', f"perform public.{call};\nn := 1;")
for what, sql in (('read the messages', 'select count(*) into n from public.notifications;\nn := 1;'), ('change a message', "update public.notifications set seen_at = now();\nn := 1;"),
                  ("read a business's inbox", 'select count(*) into n from public.business_inbox;\nn := 1;'), ('read the kinds of message', 'select count(*) into n from private.message_kinds;\nn := 1;'),
                  ('make a message', "perform private.message_make('inbox_welcome', p_to => d);\nn := 1;"),
                  ('settle a message', "perform private.message_settled('board_request', gen_random_uuid());\nn := 1;"),
                  ('close a message', "perform private.message_gone('board_request', gen_random_uuid());\nn := 1;"),
                  ("count someone's messages", 'n := private.inbox_unread(d) + 1;')):
    for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member')):
        cant(f'{what} ({whom})', who, sql)
w_insert('business_follows', 'cl_m', kind='upsert', conflict='business_id, profile_id',
         vals={'business_id': 'bb', 'profile_id': 'm', 'event_invites': 'true', 'news': 'false', 'jobs': 'false', 'creative': 'false'})
w_update('business_follows', 'cl_m', 'business_id = bb and profile_id = m')
w_delete('business_follows', 'cl_m', 'business_id = bb and profile_id = m')
step('a follow that ended is recorded', """if exists (select 1 from private.business_follow_endings where business_id = bb and profile_id = m and ended_by = m and how = 'removed')
then ok := ok + 1; else bad := bad || ' | a follow that ended is not recorded'; end if;""")
w_insert('event_series', 'cl_m', into='sm', vals={
    'business_id': 'bm', 'host_id': 'm', 'title': "'Zzsmoke weekly'", 'description': 'null', 'venue': 'null', 'address': 'null', 'city': "'Lima'",
    'venue_business_id': 'null', 'lat': 'null', 'lng': 'null', 'links': "'[]'", 'visibility': "'members'", 'email_guests': 'null', 'capacity': 'null',
    'timezone': "'Pacific/Auckland'", 'start_time': "'19:00'", 'duration_minutes': '180', 'every_weeks': '1', 'starts_on': f'{TODAY} + 7',
    'ends_on': f'{TODAY} + 35', 'look': "'{}'", 'poster_line': 'null'})
w_update('event_series', 'cl_m', 'id = sm')
w_insert('series_regulars', 'cl_m', vals={'series_id': 'sm', 'profile_id': 'm'})
w_delete('series_regulars', 'cl_m', 'series_id = sm and profile_id = m')
w_insert('events', 'cl_m', into='em', vals={
    'host_id': 'm', 'business_id': 'bm', 'title': "'Zzsmoke members night'", 'description': 'null', 'starts_at': "now() + interval '10 days'",
    'ends_at': 'null', 'timezone': "'Pacific/Auckland'", 'venue': 'null', 'address': 'null', 'city': "'Lima'", 'capacity': 'null',
    'visibility': "'members'", 'email_guests': 'null', 'links': "'[]'", 'cover_path': 'null', 'poster_path': 'null', 'partners': "'[]'", 'look': "'{}'",
    'poster_line': 'null', 'venue_business_id': 'null', 'lat': 'null', 'lng': 'null'})
w_update('events', 'cl_m', 'id = em')
# hidden events 10: an edit form's save names the version it was opened from (rev). It passes once, and a second save from
# the same version, as a form opened before the first one sends it, is refused with FS409 and writes nothing
for t, rid in (('events', 'em'), ('event_series', 'sm')):
    step(f'{t}: a second save from a version already used', f"""{as_('cl_m')}
select rev into n from public.{t} where id = {rid};
update public.{t} set description = 'Zzsmoke first', rev = n where id = {rid};
if not found then raise exception using errcode = '22000', message = 'the first save changed no row'; end if;
begin
  update public.{t} set description = 'Zzsmoke over it', rev = n where id = {rid};
  bad := bad || ' | {t}: a second save from a version already used went through';
exception when sqlstate 'FS409' then
  if (select description from public.{t} where id = {rid}) = 'Zzsmoke first' then ok := ok + 1;
  else bad := bad || ' | {t}: the first save was not kept'; end if;
end;""")
# review-fixes 65: the member ends their series before its first night, by the argument name the app sends. The one night
# someone answered stays, cancelled; the others go; the daily job makes none
add("  insert into public.rsvps (event_id, profile_id, status, visibility) select e.id, c, 'going', 'public' from public.events e where e.series_id = sm order by e.occurs_on limit 1;")
step('series_end', f"""{as_('cl_m')}
j := public.series_end(p => sm);
{BACK}
perform private.fill_series(sm);
if j ->> 'status' = 'ended' and (select ended_at is not null and ends_on = starts_on from public.event_series where id = sm)
   and (select count(*) = 1 and bool_and(cancelled) from public.events where series_id = sm)
then ok := ok + 1; else bad := bad || ' | series_end: not ended, or a night of it is still on'; end if;""")
w_insert('event_organizers', 'cl_m', vals={'event_id': 'em', 'profile_id': 'c'})
w_insert('rsvps', 'cl_m', vals={'event_id': 'ev_b', 'profile_id': 'm', 'status': "'going'", 'visibility': "'public'"})
w_update('rsvps', 'cl_m', 'event_id = ev_b and profile_id = m', {'status': "'maybe'", 'visibility': "'anonymous'"})
add("  insert into public.business_members (business_id, profile_id, role) values (bm, c, 'team');   -- as after an accepted invite")
w_update('business_members', 'cl_m', 'business_id = bm and profile_id = c', {'role': "'admin'"})

# 6. stranger pages, as a stranger
JOIN = {'first_name': "'Nell'", 'last_name': "'Zzsmoke'", 'email': 'nemail', 'city': "'Lima'", 'linkedin': 'null', 'host_interest': "'no'",
        'share_interest': "'busy'", 'topics': "'{}'", 'consent': 'true',
        'consent_text': "'I agree to the terms and privacy policy, and I’m happy for Familiar Strangers to keep these details. I can ask to be removed at any time.'",
        # box 2 (ticket 52), ticked so Nell hears from us as before; the older form sends neither and is still taken
        'hear_from': 'true',
        'hear_from_text': "'Send me event invites, news and promotions from Familiar Strangers and the people and businesses I’m linked to. I can change this any time in Settings.'",
        'invited_by': 'null', 'heard_about': 'null', 'invite_code': 'null', 'src_card_code': 'null', 'src_tag': 'null', 'src_event': 'null',
        'src_wire_sender': 'null', 'src_wire_promo': 'null', 'first_source': 'null', 'first_landing': "'/join.html'", 'referrer': 'null',
        'utm': "'{}'", 'language': "'en'", 'src_invite': 'null',
        # every door the browser saw (ticket 44): one event nobody hosts, kept with no credit; then Bea's business page
        # (ticket 45), proven, crediting her business
        'src_doors': "jsonb_build_array(jsonb_build_object('e', '00000000-0000-4000-8000-000000000044', 'at', '2026-12-19T00:00:00Z'), jsonb_build_object('b', bbh))"}
miss = sorted(join_keys - set(JOIN))
if miss: problems_at_build.append('no sample value for the join form: ' + ' '.join(miss))
jk = sorted(join_keys & set(JOIN))
add("", "  -- 6. the stranger pages, as a stranger (no sign-in): the join form, then the card, business, event, guest invite and",
    "  -- email link pages. Nell's sign-up is approved and her sign-in made, so she is the sign-in with no profile below.",
    "  nemail := 'zzsmoke.nell.' || substr(md5(random()::text), 1, 6) || '@example.test';")
step('join form', f"""{AS_ANON}
insert into public.signups ({', '.join(jk)}) values ({', '.join(JOIN[k] for k in jk)});
reset role;
select id into sid from public.signups where lower(email) = nemail;
if sid is not null then ok := ok + 1; else bad := bad || ' | join form: no sign-up'; end if;""")
step('join form: a business page door', """if exists (select 1 from public.signup_doors where signup_id = sid and kind = 'business' and proof = 'proven' and credited_business = bb
  and credited_profile is null and repeat_of is null) then ok := ok + 1; else bad := bad || ' | join form: the business door is not kept'; end if;""")
# the form again, from the same email (ticket 45): refused by the insert, then its doors kept against the first sign-up;
# the sign-up's single credit unchanged
step('join form again: the doors kept against the first', f"""{AS_ANON}
perform public.signup_repeat_doors(nemail, jsonb_build_array(jsonb_build_object('b', bbh)));
{BACK}
if exists (select 1 from public.signup_doors where repeat_of = sid and signup_id <> sid and kind = 'business' and credited_business = bb)
  and (select came_via = 'website' and brought_by is null from public.signups where id = sid)
then ok := ok + 1; else bad := bad || ' | join form again: the doors were not kept, or the credit changed'; end if;""")
add("  nn := gen_random_uuid(); cl_n := json_build_object('sub', nn, 'role', 'authenticated', 'email', nemail)::text;")
step('approving the join form', f"""{as_('cl_adm')}
j := public.admin_signup_decide(array[sid], 'approve');
reset role;
insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values ('00000000-0000-0000-0000-000000000000', nn, 'authenticated', 'authenticated', nemail, now(), now(), '{{"provider":"email","providers":["email"]}}', '{{}}', now(), now());
update public.signups set welcome_sent_at = now() where id = sid;
ok := ok + 1;""")
step('card page', f"""{AS_ANON}
if public.open_card(bh, bcode, null, null) is not null and public.public_card(bh, bcode, null) is not null then ok := ok + 1; else bad := bad || ' | card page: empty'; end if;""")
step('business page', f"""{AS_ANON}
if public.public_business(bbh) is not null then ok := ok + 1; else bad := bad || ' | business page: empty'; end if;""")
step('event page', f"""{AS_ANON}
j := public.public_event(ev_b);
if j is not null and j ->> 'address' is null then ok := ok + 1; else bad := bad || ' | event page: empty, or shows the street address'; end if;""")
# hidden events 03: a hidden event's link gives a stranger, and a member who isn't a reader, only the private answer
# (never null, which is a missing event), with the business's name and no title
step('hidden event page', f"""{AS_ANON}
j := public.public_event(ev_h);
if j -> 'private' = 'true'::jsonb and j -> 'host' ->> 'name' is not null and not (j ? 'title') then ok := ok + 1;
else bad := bad || ' | hidden event page, stranger: ' || case when j is null then 'null, as if missing' else 'not the private answer' end; end if;
{as_('cl_c')}
j := public.public_event(ev_h);
if j -> 'private' = 'true'::jsonb and j -> 'host' ->> 'name' is not null and not (j ? 'title') then ok := ok + 1;
else bad := bad || ' | hidden event page, member who isn''t invited: ' || case when j is null then 'null, as if missing' else 'not the private answer' end; end if;""")
# hidden events 08: Una, going to the hidden event, notes that she met Bea there; then she changes her answer (no invite),
# so she stops being a reader. Her records stay, with the event's id and without its title or date; as a reader she had both
UNA_READS = {
    'my_contact_dates': ("exists (select 1 from public.my_contact_dates() x where x.id = b and x.first_met_where = 'Zzsmoke private dinner' and x.first_met_on is not null)",
                         "exists (select 1 from public.my_contact_dates() x where x.id = b and x.first_met_where is null and x.first_met_on is null)"),
    'my_network': ("public.my_network() -> 'events' @> jsonb_build_array(jsonb_build_object('id', ev_h, 'title', 'Zzsmoke private dinner'))",
                   "public.my_network() -> 'events' @> jsonb_build_array(jsonb_build_object('id', ev_h, 'title', null, 'on', null))"),
    'my_contacts_table': ("(select x -> 'met' from jsonb_array_elements(public.my_contacts_table() -> 'rows') x where x ->> 'id' = b::text)\n"
                          "     @> jsonb_build_array(jsonb_build_object('id', ev_h, 'title', 'Zzsmoke private dinner'))",
                          "(select x -> 'met' from jsonb_array_elements(public.my_contacts_table() -> 'rows') x where x ->> 'id' = b::text)\n"
                          "     @> jsonb_build_array(jsonb_build_object('kind', 'event', 'id', ev_h, 'title', null, 'translations', null, 'on', null))"),
    'search_v2': ("(select x -> 'met' from jsonb_array_elements(public.search_v2('bea', 'people') -> 'results' -> 'people') x where x ->> 'id' = b::text) = to_jsonb('Zzsmoke private dinner'::text)\n"
                  "   and public.search_v2('', 'notes') -> 'results' -> 'notes' @> jsonb_build_array(jsonb_build_object('id', cv, 'links', jsonb_build_array(jsonb_build_object('id', ev_h, 'name', 'Zzsmoke private dinner'))))",
                  "(select x -> 'met' from jsonb_array_elements(public.search_v2('bea', 'people') -> 'results' -> 'people') x where x ->> 'id' = b::text) = 'null'::jsonb\n"
                  "   and public.search_v2('', 'notes') -> 'results' -> 'notes' @> jsonb_build_array(jsonb_build_object('id', cv, 'links', jsonb_build_array(jsonb_build_object('id', ev_h, 'name', null))))\n"
                  "   and public.search_v2('zzsmoke private dinner', 'notes') ->> 'total' = '0' and public.search_v2('', 'people') -> 'facets' -> 'met_at' = '[]'::jsonb"),
    'search_all': ("(select x -> 'met' from jsonb_array_elements(public.search_all('bea') -> 'people') x where x ->> 'id' = b::text) = to_jsonb('Zzsmoke private dinner'::text)",
                   "(select x -> 'met' from jsonb_array_elements(public.search_all('bea') -> 'people') x where x ->> 'id' = b::text) = 'null'::jsonb\n"
                   "   and public.search_all('zzsmoke private dinner') -> 'conversations' = '[]'::jsonb"),
}
step('records at a hidden event: writing them', f"""{as_('cl_u')}
insert into public.met_at (owner, member_id, event_id) values (u, b, ev_h);
insert into public.conversations (owner, body, happened_on, event_id) values (u, 'Zzsmoke note', current_date, ev_h) returning id into cv;
insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, u, 'event', ev_h);
ok := ok + 1;""")
for i, when in enumerate(('a reader gets no title', 'someone who stopped being a reader: no record, or its title or date')):
    if i:
        step('records at a hidden event: changing the answer', f"""{as_('cl_u')}
update public.rsvps set status = 'not_going' where event_id = ev_h and profile_id = u;
get diagnostics n = row_count;
if n = 1 then ok := ok + 1; else bad := bad || ' | records at a hidden event: the answer didn''t change'; end if;""")
    for fn, tests in UNA_READS.items():
        step(f'records at a hidden event: {fn}', f"""{as_('cl_u')}
if {tests[i]}
then ok := ok + 1; else bad := bad || ' | records at a hidden event, {fn}: {when}'; end if;""")
# the birthday switch (new-look 104): Una, connected to Bea, reads Bea's day and month only while Bea's switch is on; Bea
# sets it as Settings does
for sw, when in (('null', 'never set'), ('true', 'on'), ('false', 'off')):
    step(f'birthday switch {when}', f"""{as_('cl_b')}
insert into public.profile_private (id, birth_day, birth_month) values (b, 3, 4) on conflict (id) do update set id = excluded.id, birth_day = excluded.birth_day, birth_month = excluded.birth_month;
insert into public.profile_private (id, birthday_shown) values (b, {sw}) on conflict (id) do update set id = excluded.id, birthday_shown = excluded.birthday_shown;
{as_('cl_u')}
if exists (select 1 from public.my_contact_dates() x where x.id = b and x.birth_day is not distinct from {'3' if sw == 'true' else 'null'} and x.birth_month is not distinct from {'4' if sw == 'true' else 'null'})
then ok := ok + 1; else bad := bad || ' | birthday switch {when}: a connection reads something else'; end if;""")
# the date of birth (new-look 121 part 1a): Bea saves hers once, by the call's argument names; the second save is refused
step('birthday_save', f"""{as_('cl_b')}
j := public.birthday_save(p_day => 3, p_month => 4, p_year => 1988);
if j ->> 'state' = 'saved'
   and exists (select 1 from public.profile_private where id = b and birth_day = 3 and birth_month = 4 and birth_year = 1988)
then ok := ok + 1; else bad := bad || ' | birthday_save: not saved'; end if;
if public.birthday_save(p_day => 5, p_month => 6, p_year => 1989) ->> 'state' = 'locked' then ok := ok + 1; else bad := bad || ' | birthday_save: a second save was taken'; end if;""")
step('guest invite page', f"""{AS_ANON}
if public.guest_invite_view(gtok) is not null then ok := ok + 1; else bad := bad || ' | guest invite page: empty'; end if;
if public.invite_clicked(gtok) = ev_b then ok := ok + 1; else bad := bad || ' | guest invite click not counted'; end if;
if (public.guest_rsvp(gtok, 'going') ->> 'ok')::boolean then ok := ok + 1; else bad := bad || ' | guest RSVP refused'; end if;""")
# hidden events 11: Bea's email guest at the hidden dinner passes the link to Cal, who reads and answers nothing with it. Then
# Bea invites a contact whose address is Dov's sign-in, and he can be found by it: his own invite, not a guest's. Dov's
# row goes again, so the must-nots below find him as he was
step('someone else\'s link to a hidden event'.replace("'", "''"), f"""{BACK}
insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (ev_h, 'Zzsmoke Dana', 'zzsmoke.dana@example.test', b, bb) returning link_token into tk;
{as_('cl_c')}
j := public.guest_invite_view(tk);
if (j ->> 'not_yours')::boolean and (j ->> 'private')::boolean and not j ? 'event' and public.guest_rsvp(tk, 'going') ->> 'why' = 'not_found'
then ok := ok + 1; else bad := bad || ' | someone else''s link to a hidden event: shown, or answered'; end if;""")
step('invite a contact whose address is a member\'s'.replace("'", "''"), f"""{BACK}
update public.profiles set find_by_email = true where id = d;
{as_('cl_b')}
insert into public.offline_contacts (name, email) values ('Zzsmoke Dov', 'zzsmoke.dov@example.test') returning id into tk;
j := public.invite_people_to_event(p_event => ev_h, p_list => null, p_ids => array[tk], p_message => null);
{BACK}
if j ->> 'invited' = '1' and j ->> 'guests' = '0' and exists (select 1 from public.event_invites where event_id = ev_h and profile_id = d)
then ok := ok + 1; else bad := bad || ' | invite a contact whose address is a member''s: not that member''s invite'; end if;""")
add("  delete from public.event_invites where event_id = ev_h and profile_id = d;", "  update public.profiles set find_by_email = false where id = d;")
# new-look 104: Dov on the first choice, with "Find me by email" off: no email finds him, and a contact with his address is
# a guest. With it on, his address finds him, as Cal sees him in full. The @handle does either way. On the
# middle choice, switch on, Cal isn't connected to him: his address finds nobody, like one that's nobody's
step('find me by email, on the first choice', f"""{BACK}
update public.profiles set find_level = 'anyone', find_by_email = false where id = d;
{as_('cl_c')}
if not exists (select 1 from public.find_member(q => 'zzsmoke.dov@example.test')) and exists (select 1 from public.find_member(q => (select '@' || handle from public.profiles where id = d)) f where f.id = d)
then ok := ok + 1; else bad := bad || ' | find me by email, off: an email finds him, or his handle does not'; end if;
{as_('cl_b')}
j := public.invite_people_to_event(p_event => ev_h, p_list => null, p_ids => array[tk], p_message => null);
{BACK}
if j ->> 'invited' = '0' and j ->> 'guests' = '1' and not exists (select 1 from public.event_invites where event_id = ev_h and profile_id = d)
then ok := ok + 1; else bad := bad || ' | find me by email, off: invited as a member'; end if;
update public.profiles set find_by_email = true where id = d;
{as_('cl_c')}
if exists (select 1 from public.find_member(q => 'zzsmoke.dov@example.test') f where f.id = d) then ok := ok + 1; else bad := bad || ' | find me by email, on: not found'; end if;
{BACK}
update public.profiles set find_level = 'exact' where id = d;
{as_('cl_c')}
if not exists (select 1 from public.find_member(q => 'zzsmoke.dov@example.test')) then ok := ok + 1; else bad := bad || ' | find me by email, on: an email finds someone a stranger does not see in full'; end if;""")
# new-look 111 part 1c: the whole address finds Dov on the middle choice while the switch is on, and with it off he is nobody.
# Vic looks: Cal has blocked Dov by now
step('someone by their whole email address', f"""{as_('cl_v')}
j := jsonb_build_array(public.member_by_email(p_email => 'zzsmoke.dov@example.test'), public.member_by_email(p_email => 'zzsmoke.nobody@example.test'));
if j = '[{{"state": "again"}}, {{"state": "again"}}]' then ok := ok + 1; else bad := bad || ' | by whole address, the first call: ' || coalesce(j::text, 'null'); end if;
{BACK}
update private.email_lookups set added_in = '3' where member = v;   -- as if that was an earlier call: this test is one transaction
{as_('cl_v')}
j := public.member_by_email(p_email => 'zzsmoke.dov@example.test');
if j ->> 'state' = 'found' and j -> 'person' ->> 'id' = d::text and position('@' in j::text) = 0 then ok := ok + 1; else bad := bad || ' | by whole address, on: ' || coalesce(j::text, 'null'); end if;
{BACK}
update public.profiles set find_by_email = false where id = d;
{as_('cl_v')}
if public.member_by_email(p_email => 'zzsmoke.dov@example.test') = '{{"state": "nobody"}}' and public.member_by_email(p_email => 'zzsmoke.nobody@example.test') = '{{"state": "nobody"}}'
then ok := ok + 1; else bad := bad || ' | by whole address, off: not nobody'; end if;""")
cant('look someone up by address as a stranger', 'anon', "perform public.member_by_email(p_email => 'zzsmoke.dov@example.test');\nn := 1;")
cant('read who looked up how many addresses', 'cl_c', "select count(*) into n from private.email_lookups;")
add("  delete from public.guest_invites where event_id = ev_h and offline_id = tk;", "  update public.profiles set find_level = 'exact', find_by_email = false where id = d;")
# ticket 46: the guest list belongs to the event, so Bea can delete her contact who is a guest, and the guest stays
step('delete a contact on a guest list', f"""{as_('cl_b')}
delete from public.offline_contacts where id = oc_b;
get diagnostics n = row_count;
{BACK}
if n = 1 and exists (select 1 from public.guest_invites where link_token = gtok and offline_id is null and guest_name is not null and rsvp = 'going')
   and public.guest_invite_view(gtok) ->> 'first_name' is not null
then ok := ok + 1; else bad := bad || ' | delete a contact on a guest list: refused, or the guest went'; end if;""")
step('email link pages', f"""{AS_ANON}
if (public.email_choices(etok) ->> 'ok')::boolean then ok := ok + 1; else bad := bad || ' | email choices page: no'; end if;
if (public.email_choice_set(etok, 'invites', false) ->> 'ok')::boolean then ok := ok + 1; else bad := bad || ' | email choice (off): no'; end if;
if (public.email_stop(etok) ->> 'ok')::boolean then ok := ok + 1; else bad := bad || ' | email stop: no'; end if;
if (public.email_confirm(ctok) ->> 'ok')::boolean then ok := ok + 1; else bad := bad || ' | email confirm: no'; end if;""")

# what a person's page reads (new-look 105 part 2), by hand until the app calls them: Dov, whom Cal blocks, still reads the board both are on
step('a person\'s page'.replace("'", "''"), f"""{as_('cl_d')}
if exists (select 1 from public.boards_together(p_other => c) t where t.slug = 'zzsmoke-block') then ok := ok + 1; else bad := bad || ' | boards_together: not the board both are on'; end if;
{as_('cl_b')}
if jsonb_typeof(public.other_roles_of(p_other => u)) = 'array' then ok := ok + 1; else bad := bad || ' | other_roles_of: no list'; end if;
if jsonb_typeof(public.common_connections(p_other => d, p_lim => 5) -> 'people') = 'array' then ok := ok + 1; else bad := bad || ' | common_connections: no people for someone not connected'; end if;
select count(*) into n from public.events_together(p_other => u);
if n is not null then ok := ok + 1; else bad := bad || ' | events_together: no answer'; end if;
update public.offline_contacts set ext_id = 'Zzsmoke 0418' where name = 'Zzsmoke Dov';
insert into public.contact_notes (owner, contact, ext_id) values (b, u, 'Zzsmoke 0418') on conflict (owner, contact) do update set ext_id = excluded.ext_id;""")

# 7. the "can't" block
add("", "  -- 7. \"can't\": each tries what it must not do; reading or changing any row fails the test")
add("  -- (a) a stranger")
cant('a stranger reads profiles', 'anon', "select count(*) into n from public.profiles where id in (b, c, u);")
cant('a stranger reads an event\'s street address', 'anon', "select count(*) into n from public.events where id = ev_b and address is not null;")
cant('a stranger reads RSVPs', 'anon', "select count(*) into n from public.rsvps where event_id = ev_b;")
add("  -- (b) a sign-in with no profile (Nell, approved, between the welcome email and saving her profile)")
# new-look 58 part 4: someone with no profile keeps the day they asked to be deleted when a hold ends and starts again
step('a hold on someone with no profile', f"""{as_('cl_adm')}
perform public.admin_hold_put(nn, null, null);
{as_('cl_n')}
if public.set_account_deleting(true) = now() then ok := ok + 1; else bad := bad || ' | set_account_deleting, no profile: no day'; end if;
{BACK}
update private.account_deletes_asked set asked_at = now() - interval '25 days' where member = nn;
{as_('cl_adm')}
perform public.admin_hold_end(nn); perform public.admin_hold_put(nn, null, null);
{as_('cl_n')}
if (public.my_hold() ->> 'deleting_at')::timestamptz = now() - interval '25 days' and public.set_account_deleting(true) = now() - interval '25 days' then ok := ok + 1;
else bad := bad || ' | a hold put on again moved the day they asked'; end if;
perform public.set_account_deleting(false);
if public.my_hold() - 'until' - 'kept_months' = '{{"on_hold": true, "deleting_at": null}}' then ok := ok + 1; else bad := bad || ' | set_account_deleting, no profile: not kept'; end if;
{as_('cl_adm')}
perform public.admin_hold_end(nn);""")
cant('no profile: reads profiles', 'cl_n', "select count(*) into n from public.profiles where id in (b, c, u);")
cant('no profile: reads events or their addresses', 'cl_n', "select count(*) into n from public.events where id in (ev_b, ev_d);")
cant('no profile: reads RSVPs', 'cl_n', "select count(*) into n from public.rsvps where event_id = ev_b;")
cant('no profile: reads a team', 'cl_n', "select count(*) into n from public.business_members where business_id = bb;")
add("  -- ... and then she saves her profile, the way the app's profile form does. Bea's card was a door of her sign-up too")
add("  insert into public.signup_doors (signup_id, position, kind, proof, src_card_code, credited_profile) values (sid, 5, 'card', 'proven', bcode, b);")
w_insert('profiles', 'cl_n', vals={
    'id': 'nn', 'handle': "'zzsmoke_n_' || substr(md5(random()::text), 1, 6)", 'first_name': "'Nell'", 'last_name': "'Zzsmoke'", 'aka': 'null',
    'city': "'Lima'", 'city_id': "(select k.id from public.cities k where k.name = 'Lima' and k.main)", 'roles': "'Producer'", 'company': 'null', 'linkedin': 'null', 'locale': "'en'",
    'avatar_path': 'null', 'searchable': 'false', 'card_photo': 'false',
    'find_level': "'exact'", 'find_by_handle': 'true', 'find_by_email': 'false',
    'auto_accept': 'false', 'onboard_started_at': 'null'})
# joining through a card's link connects the two at once
cant('joining through a card connects before its owner says yes', 'cl_n',
     "select count(*) into n from public.connections where requester = nn and addressee = b and status = 'accepted';", known=True)
# ... and the Settings switch (lists-rename 03: through business_lists_set, no longer a write to profile_private)
step('business_lists_set', f"""{as_('cl_n')}
perform public.business_lists_set(false);
if not public.business_lists_setting() then ok := ok + 1; else bad := bad || ' | the lists switch: not saved'; end if;
perform public.business_lists_set(true);
if public.business_lists_setting() then ok := ok + 1; else bad := bad || ' | the lists switch: not back on'; end if;""")
add("  -- (c) an ordinary member (Cal)")
cant('list members who aren\'t findable', 'cl_c', "select count(*) into n from public.profiles where id in (u, v) and not searchable;")
cant('read the unlisted by asking for them', 'cl_c', "select count(*) into n from public.profiles where id in (u, v) or handle like 'zzsmoke_una_%' or handle like 'zzsmoke_vic_%';")
cant('read a city\'s map id', 'cl_c', "select count(osm_id) into n from public.cities;")
cant('read when a city was added', 'cl_c', "select count(created_at) into n from public.cities;")
cant('filter for the unlisted', 'cl_c', "select count(*) into n from public.profiles where find_level <> 'anyone' and id <> c and not private.are_connected(c, id);")
# ticket 53: saving or following someone by id doesn't open their details (name and picture only), and search never finds them
cant('save an unlisted member, then read their handle, role or city', 'cl_c',
     "perform public.contact_save(u, 'member_page', null);\n"
     "select count(*) into n from jsonb_array_elements(public.my_contacts_table('all') -> 'rows') x\n"
     "  where x ->> 'id' = u::text and coalesce(x ->> 'handle', x ->> 'roles', x ->> 'city') is not null;")
cant('find an unlisted member you saved by picking their city, or their role', 'cl_c',
     "perform public.contact_save(u, 'member_page', null);\n"
     "select count(*) into n from unnest(array['{\"city\": [\"Lima\"]}', '{\"role\": [\"Producer\"]}']) f, jsonb_array_elements(public.my_contacts_table(p_filters => f::jsonb) -> 'rows') x\n"
     "  where x ->> 'id' = u::text;")
cant('follow a person', 'cl_c', "insert into public.person_follows (follower, followed) values (c, u) on conflict do nothing;\nget diagnostics n = row_count;")
cant('find an unlisted member you saved, by name', 'cl_c',
     "select count(*) into n from jsonb_array_elements(public.search_all('Una') -> 'people') x where x ->> 'id' = u::text;")
# new-look 78b: the four old answers on profiles are closed to everybody. Una, connected to Bea, reads Bea's row in full, and
# Bea saves her own; each of the four, named, must be refused by the missing grant itself ("permission denied"), so a
# row rule's refusal or an empty answer never passes for one
for what, actor, sql in (('read by a connection', 'cl_u', "'select %1$I from public.profiles where id = %2$L'"),
                         ('changed by their owner', 'cl_b', "'update public.profiles set %1$I = null where id = %2$L'"),
                         ('saved in a new row by their owner', 'cl_b', "'insert into public.profiles (id, handle, first_name, last_name, %1$I) values (%2$L, ''zzsmoke_old'', ''Bea'', ''Zzsmoke'', null)'")):
    step(f'the old answers {what}', f"""{as_(actor)}
for r in select unnest(array['about', 'interests', 'host_interest', 'share_interest']) as c loop
  begin execute format({sql}, r.c, b); bad := bad || ' | can''t: {what}: ' || r.c;
  exception when others then
    if sqlstate = '42501' and sqlerrm like 'permission denied%' then ok := ok + 1; else bad := bad || ' | {what}: ' || r.c || ': the check broke: ' || {ERR}; end if; end;
end loop;""")
cant('write a first link (backdated, tied to an event)', 'cl_c',
     "insert into public.connections (requester, addressee, source, event_id, created_at) values (c, u, 'event', ev_b, '2015-01-01');\nget diagnostics n = row_count;")
cant('change or delete a first link', 'cl_c',
     "update public.first_links set created_at = '2015-01-01' where c in (member_a, member_b);\nget diagnostics n = row_count;\n"
     "if n = 0 then delete from public.first_links where c in (member_a, member_b); get diagnostics n = row_count; end if;")
# new-look 58: no member reads or writes who ended what
for who, cl in (('the one it ended with', 'cl_c'), ('the one who ended it', 'cl_m')):
    cant(f'read who ended a connection, as {who}', cl, "select count(*) into n from private.connection_endings;")
cant('write who ended a connection', 'cl_c', "insert into private.connection_endings (member_a, member_b, how, connection_id, requester) values (least(c, u), greatest(c, u), 'removed', gen_random_uuid(), c);\nget diagnostics n = row_count;")
# new-look 120: no member reads or writes a Not now, the one it was pressed on included
for who, cl in (('the one who asked', 'cl_m'), ('the one who pressed it', 'cl_d'), ('a stranger', 'anon')):
    cant(f'read a Not now, as {who}', cl, "select count(*) into n from private.connection_not_nows;\nn := 1;")
cant('write a Not now', 'cl_c', "insert into private.connection_not_nows (request_id, member) values (gen_random_uuid(), c);\nget diagnostics n = row_count;")
for fn, call in (('ask_by_card', "public.ask_by_card('zzsmoke', bcode)"), ('card_state', "public.card_state('zzsmoke', bcode)"),
                 ('asks_for_me', 'public.asks_for_me()'), ('connection_take_back', 'public.connection_take_back(gen_random_uuid())')):
    cant(f'call {fn} (a stranger)', 'anon', f"perform {call};\nn := 1;")
# new-look 58: no member reads or writes a block or a blocked ask, the two it is between included
for who, cl in (('the one who blocked', 'cl_c'), ('the one blocked', 'cl_d'), ('a stranger', 'anon')):
    for t, what in (('person_blocks', 'a block'), ('block_attempts', 'a blocked ask')):
        cant(f'read {what}, as {who}', cl, f"select count(*) into n from private.{t};\nn := 1;")
cant('write a block', 'cl_c', "insert into private.person_blocks (blocker, blocked) values (u, c);\nget diagnostics n = row_count;")
cant('end a block on yourself', 'cl_d', "perform public.member_unblock(c);\nupdate private.person_blocks set ended_at = now() where blocked = d;\nget diagnostics n = row_count;")
cant('write a blocked ask', 'cl_c', "insert into private.block_attempts (member, to_member, through) values (u, c, 'card');\nget diagnostics n = row_count;")
for call in ('block_question(c)', 'member_block(c)', 'member_unblock(c)', 'my_blocks()'):
    cant(f'call {call.split("(")[0]} (a stranger)', 'anon', f"perform public.{call};\nn := 1;")
# new-look 58 part 3: a report. Cal reports Dov; nobody but the app owner reads any of it
step('member_report', f"""tk := gen_random_uuid();
{as_('cl_c')}
if public.member_report(tk, d, 'unsafe', 'Zzsmoke note') = '{{"state": "sent"}}' and public.member_report(tk, d, 'unsafe', 'Zzsmoke note') = '{{"state": "sent"}}' then ok := ok + 1;
else bad := bad || ' | member_report: not sent'; end if;
{BACK}
if (select count(*) from private.person_reports where reporter = c and about = d) = 1 then ok := ok + 1; else bad := bad || ' | member_report: the same send twice is not one report'; end if;""")
for who, cl in (('the one who sent it', 'cl_c'), ('the one reported', 'cl_d'), ('a business\'s admin', 'cl_b'), ('a stranger', 'anon')):
    cant(f'read a report, as {who}', cl, "select count(*) into n from private.person_reports;\nn := 1;")
    # new-look 58 part 4: the reply to one, and the emails about an account
    for t in ('person_report_replies', 'account_emails'):
        cant(f'read {t}, as {who}', cl, f"select count(*) into n from private.{t};\nn := 1;")
    cant(f'call account_emails_due, as {who}', cl, "perform public.account_emails_due(1);\nn := 1;")
    for call in ('admin_reports_page()', 'admin_report_open(gen_random_uuid())', 'admin_report_done(gen_random_uuid())', "admin_report_reply(gen_random_uuid(), gen_random_uuid(), 'x')"):
        cant(f'call {call.split("(")[0]}, as {who}', cl, f"perform public.{call};\nn := 1;")
    cant(f'read the count of reports, as {who}', cl, "n := case when public.admin_reports_open_count() is null then 0 else 1 end;")
cant('write a report straight', 'cl_c', "insert into private.person_reports (send_id, reporter, about, reason) values (gen_random_uuid(), u, d, 'other');\nget diagnostics n = row_count;")
cant('call member_report (a stranger)', 'anon', "perform public.member_report(gen_random_uuid(), d, 'other', null);\nn := 1;")
# new-look 58 part 4: a hold. Dov is put on hold by the app owner, and it is taken off again; nobody else can do either
for who, cl in (('the one put on hold', 'cl_d'), ('a member', 'cl_c'), ('a business\'s admin', 'cl_b'), ('a stranger', 'anon')):
    cant(f'read a hold, as {who}', cl, "select count(*) into n from private.account_holds;\nn := 1;")
    cant(f'read when someone asked to be deleted, as {who}', cl, "select count(*) into n from private.account_deletes_asked;\nn := 1;")
    cant(f'read a kept hold, as {who}', cl, "select count(*) into n from private.kept_holds;\nn := 1;")
    cant(f'read the reports behind one, as {who}', cl, "select count(*) into n from private.kept_hold_reports;\nn := 1;")
    cant(f'turn keeping holds on or off, as {who}', cl, "update private.kept_hold_settings set months = 1;\nget diagnostics n = row_count;")
    for call in ('admin_hold_put(d, null, null)', 'admin_hold_end(d)', 'admin_kept_hold_end(gen_random_uuid())', "admin_account_close(d, 'x')"):
        cant(f'call {call.split("(")[0]}, as {who}', cl, f"perform public.{call};\nn := 1;")
cant('call my_hold (a stranger)', 'anon', "perform public.my_hold();\nn := 1;")
cant('call member_unavailable (a stranger)', 'anon', "perform public.member_unavailable(d, null);\nn := 1;")
cant('call member_away (a stranger)', 'anon', "perform public.member_away(d, null);\nn := 1;")
cant('write when you asked to be deleted', 'cl_c', "insert into private.account_deletes_asked (member, asked_at) values (c, now());\nget diagnostics n = row_count;")
cant('write a hold', 'cl_c', "insert into private.account_holds (member) values (d);\nget diagnostics n = row_count;")
step('admin_hold_put', f"""select id into drep from private.person_reports where reporter = c and about = d;
select k.code into dcode from public.cards k where k.profile_id = d and k.kind = 'personal';
{as_('cl_adm')}
if public.admin_hold_put(d, null, 'Zzsmoke why') = '{{"state": "on_hold"}}' then ok := ok + 1; else bad := bad || ' | admin_hold_put: not on hold'; end if;
{as_('cl_d')}
if public.my_hold() - 'until' - 'kept_months' = '{{"on_hold": true, "deleting_at": null}}' then ok := ok + 1; else bad := bad || ' | my_hold: not on hold'; end if;
perform set_config('request.path', '/rpc/my_hold', true); perform public.api_request_gate(); ok := ok + 1;
begin perform set_config('request.path', '/profiles', true); perform public.api_request_gate(); bad := bad || ' | the gate lets someone on hold read profiles';
exception when sqlstate 'FS001' then ok := ok + 1; end;
perform set_config('request.path', '', true);
-- the 30-day way: the first day stays, they can keep the account, and nothing sooner deletes it
if public.set_account_deleting(true) = now() then ok := ok + 1; else bad := bad || ' | set_account_deleting on hold: no day'; end if;
{BACK}
update public.profiles set deleting_at = now() - interval '5 days', searchable = true where id = d;   -- findable, for the directory below
{as_('cl_d')}
if public.set_account_deleting(true) = now() - interval '5 days' and (public.my_hold() ->> 'deleting_at')::timestamptz = now() - interval '5 days' then ok := ok + 1;
else bad := bad || ' | set_account_deleting on hold: the first day did not stay'; end if;
{BACK}
begin delete from auth.users where id = d; bad := bad || ' | someone on hold was deleted before their 30 days';
exception when sqlstate 'FS001' then ok := ok + 1; end;
if not exists (select 1 from public.accounts_due_for_delete() x where x = d) then ok := ok + 1; else bad := bad || ' | accounts_due_for_delete: due at 5 days'; end if;
{as_('cl_d')}
if public.set_account_deleting(false) is null then ok := ok + 1; else bad := bad || ' | set_account_deleting on hold: not kept'; end if;
-- what they see of an event, and that they can't answer one (hold_answers)
select e.id into tk from public.events e where e.visibility = 'public' limit 1;
if tk is not null then
  if public.public_event(tk) -> 'on_hold' = 'true' and public.public_event(tk) -> 'member' = 'false' then ok := ok + 1; else bad := bad || ' | public_event: not a page to look at, for someone on hold'; end if;
end if;
-- a private event: only that it is one, until they're going to it (hold_last_answers)
if public.public_event(ev_h) -> 'private' = 'true' and not (public.public_event(ev_h) ? 'title') then ok := ok + 1; else bad := bad || ' | public_event: a private event, for someone on hold who is not going'; end if;
begin
  {BACK}
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, d, b, bb) on conflict do nothing;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, d, 'going', 'anonymous') on conflict (event_id, profile_id) do update set status = 'going';
  {as_('cl_d')}
  j := public.public_event(ev_h);
  raise exception 'zzsmoke %', case when j ->> 'title' = 'Zzsmoke private dinner' and j -> 'private_going' = 'true' and j -> 'description' = 'null' then 'shown' else 'not shown' end;
exception when others then if sqlerrm = 'zzsmoke shown' then ok := ok + 1; else bad := bad || ' | public_event: a private event, for someone on hold who is going: ' || sqlerrm; end if; end;
{as_('cl_d')}
begin perform public.guest_rsvp(gen_random_uuid(), 'going'); bad := bad || ' | guest_rsvp: someone on hold can answer';
exception when sqlstate 'FS001' then ok := ok + 1; end;
-- what others are told
{as_('cl_u')}
if public.member_away(d, null) = '{{"state": "card"}}' and public.member_away(v, null) is null then ok := ok + 1; else bad := bad || ' | member_away: wrong for a member with no tie'; end if;
if public.connect_request(d) = '{{"state": "unavailable"}}' and not public.contact_save(d) then ok := ok + 1; else bad := bad || ' | connect_request or contact_save: went to someone on hold'; end if;
if public.member_unavailable(d, null) and not public.member_unavailable(v, null) and not public.member_unavailable(null, null) then ok := ok + 1; else bad := bad || ' | member_unavailable: wrong for a member with no tie'; end if;
if public.directory_table('zzsmoke', p_limit => 500)::text not like '%' || d::text || '%' then ok := ok + 1; else bad := bad || ' | directory_table: has someone on hold'; end if;
{as_('cl_c')}
if public.member_away(d, null) is null then ok := ok + 1; else bad := bad || ' | member_away: says something to the one who blocked them'; end if;
if not public.member_unavailable(d, null) then ok := ok + 1; else bad := bad || ' | member_unavailable: true for the one who blocked them'; end if;
{as_('cl_d')}
if not public.member_unavailable(d, null) then ok := ok + 1; else bad := bad || ' | member_unavailable: true for themselves'; end if;
{AS_ANON}
begin perform public.open_card('x', dcode); bad := bad || ' | open_card: opened a card on hold';
exception when sqlstate 'FS002' then if sqlerrm = 'card not available' then ok := ok + 1; else bad := bad || ' | open_card: says why: ' || sqlerrm; end if; end;
{as_('cl_adm')}
j := public.admin_reports_page('hold');
select (x ->> 'id')::uuid into tk from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = drep::text and (x ->> 'on_hold')::boolean;
if tk = drep and (j -> 'counts' ->> 'hold')::int >= 1 then ok := ok + 1; else bad := bad || ' | admin_reports_page: the report about someone on hold is not under hold'; end if;
if public.admin_report_open(drep) ->> 'hold_since' is not null then ok := ok + 1; else bad := bad || ' | admin_report_open: no hold_since'; end if;
if public.admin_report_open(drep) ->> 'hold_email' = 'waiting' then ok := ok + 1; else bad := bad || ' | admin_report_open: the email about the hold is not waiting'; end if;
if public.admin_report_open(drep) ? 'only_admin' and (public.admin_report_open(drep) ->> 'reporters')::int = 1 then ok := ok + 1; else bad := bad || ' | admin_report_open: no reporters or only_admin'; end if;
if public.admin_hold_put(d, null, 'Zzsmoke other') -> 'already' = 'true' then ok := ok + 1; else bad := bad || ' | admin_hold_put: other words on someone on hold are not said to be left out'; end if;
{BACK}
if private.send_verdict(d, null, 'business', bb, 'invites', 'email') = 'on_hold' then ok := ok + 1; else bad := bad || ' | send_verdict: not on_hold'; end if;
if (select public.public_card('x', k.code, null) is null from public.cards k where k.profile_id = d and k.kind = 'personal') then ok := ok + 1; else bad := bad || ' | a hold left a card open'; end if;
{as_('cl_adm')}
if public.admin_hold_end(d) = '{{"state": "off_hold"}}' then ok := ok + 1; else bad := bad || ' | admin_hold_end: still on hold'; end if;
{as_('cl_d')}
if public.my_hold() - 'until' - 'kept_months' = '{{"on_hold": false, "deleting_at": null}}' then ok := ok + 1; else bad := bad || ' | my_hold: still on hold'; end if;
{as_('cl_u')}
if not public.member_unavailable(d, null) then ok := ok + 1; else bad := bad || ' | member_unavailable: true after the hold'; end if;
if public.directory_table('zzsmoke', p_limit => 500)::text like '%' || d::text || '%' then ok := ok + 1; else bad := bad || ' | directory_table: still without someone after a hold'; end if;
{BACK}
update public.profiles set searchable = false where id = d;
{as_('cl_adm')}
if public.admin_report_open(drep) -> 'hold_since' = 'null' then ok := ok + 1; else bad := bad || ' | admin_report_open: hold_since after the hold'; end if;
{BACK}
if (select public.public_card('x', k.code, null) is not null from public.cards k where k.profile_id = d and k.kind = 'personal') then ok := ok + 1; else bad := bad || ' | a card still shut after a hold'; end if;""")
# closing it for good: Dov once more on hold, closed, and all of it undone, so the steps after this still have Dov
step('admin_account_close', f"""select trim(concat_ws(' ', p.first_name, p.last_name)) into zword from public.profiles p where p.id = d;
{as_('cl_adm')}
begin perform public.admin_account_close(d, zword); bad := bad || ' | admin_account_close: went on for someone not on hold';
exception when sqlstate '22023' then ok := ok + 1; end;
begin
  perform public.admin_hold_put(d, null, 'Zzsmoke why');
  j := public.admin_account_close(d, zword);   -- Dov's own business has no other admin
  if j ->> 'state' = 'only_admin' and (j ->> 'count')::int = 1 then ok := ok + 1; else bad := bad || ' | admin_account_close: not stopped by a business with no other admin'; end if;
  {BACK}
  update public.business_members set role = 'admin' where business_id = bd and profile_id = b;
  {as_('cl_adm')}
  begin perform public.admin_account_close(d, zword || ' x'); bad := bad || ' | admin_account_close: a wrong name closed it';
  exception when sqlstate '22023' then ok := ok + 1; end;
  {BACK}
  insert into public.email_blocks (email, reason) select lower(u.email), 'bounced' from auth.users u where u.id = d;   -- an address known not to work
  {as_('cl_adm')}
  if public.admin_account_close(d, '  ' || upper(zword)) = '{{"state": "closed", "email": "not_sent"}}' then ok := ok + 1; else bad := bad || ' | admin_account_close: not closed, or not said it can''t be emailed'; end if;
  if public.admin_account_close(d, zword) = '{{"state": "closed", "already": true}}' then ok := ok + 1; else bad := bad || ' | admin_account_close: again is not already'; end if;
  {BACK}
  if not exists (select 1 from auth.users where id = d) and exists (select 1 from public.profiles where id = d and deleted_at is not null)
     and not exists (select 1 from private.person_reports where about = d) then ok := ok + 1; else bad := bad || ' | admin_account_close: something is left'; end if;
  {as_('cl_d')}
  begin perform set_config('request.path', '/profiles', true); perform public.api_request_gate(); bad := bad || ' | the gate lets a closed account in';
  exception when insufficient_privilege then ok := ok + 1; end;
  raise exception 'zzsmoke undo';
exception when others then if sqlerrm <> 'zzsmoke undo' then bad := bad || ' | admin_account_close: ' || sqlerrm; end if; end;
{BACK}
perform set_config('request.path', '', true);""")
# new-look 58 part 4: a kept hold, put there by hand (the switch isn't touched), opened and taken off by the app owner
step('a kept hold', f"""insert into private.kept_holds (email, started_at, why, deleted_at, ends_at) values ('zzsmoke-kept@example.test', now(), 'Zzsmoke why', now(), now() + interval '1 month') returning id into tk;
insert into private.kept_hold_reports (kept, reporter, reason, sent_at) values (tk, c, 'other', now());
{as_('cl_adm')}
if public.admin_reports_page('hold', p_limit => 200)::text like '%' || tk::text || '%' then ok := ok + 1; else bad := bad || ' | admin_reports_page: no kept hold'; end if;
j := public.admin_report_open(tk);
if j ->> 'email' = 'zzsmoke-kept@example.test' and jsonb_array_length(j -> 'reports') = 1 then ok := ok + 1; else bad := bad || ' | admin_report_open: a kept hold is wrong'; end if;
if public.admin_kept_hold_end(tk) = '{{"state": "off_hold"}}' then ok := ok + 1; else bad := bad || ' | admin_kept_hold_end: no'; end if;
{BACK}
if not exists (select 1 from private.kept_holds where id = tk) and not exists (select 1 from private.kept_hold_reports where kept = tk) then ok := ok + 1; else bad := bad || ' | admin_kept_hold_end: something is still kept'; end if;""")
step('member_unblock', f"""{as_('cl_c')}
if public.my_blocks() -> 0 ->> 'id' = d::text then ok := ok + 1; else bad := bad || ' | the block did not stand'; end if;
j := public.member_unblock(d);
if j ->> 'state' = 'unblocked' and public.my_blocks() = '[]'::jsonb then ok := ok + 1; else bad := bad || ' | member_unblock: still blocked'; end if;
{as_('cl_d')}
j := public.connect_request(c, null, 'app');
if j ->> 'state' in ('request_sent', 'connected') then ok := ok + 1; else bad := bad || ' | connect_request: still refused after an unblock'; end if;
perform public.connection_remove((j ->> 'connection_id')::uuid);""")
cant('read who stopped following your business', 'cl_b', "select count(*) into n from private.business_follow_endings;")
cant('write who stopped following a business', 'cl_c', "insert into private.business_follow_endings (business_id, profile_id, how) values (bb, c, 'removed');\nget diagnostics n = row_count;")
# the record of a work email's links (new-look 93): Una's own row, made above, which she can't touch and nobody else reads
cant('write a row in the record of your work email\'s links', 'cl_u',
     "insert into public.work_email_links (profile_id, work_email_id, business_id, action, how) values (u, we, bb, 'linked', 'update');\nget diagnostics n = row_count;")
cant('change a row in the record of your work email\'s links', 'cl_u', "update public.work_email_links set how = 'other' where profile_id = u;\nget diagnostics n = row_count;")
cant('delete a row in the record of your work email\'s links', 'cl_u', "delete from public.work_email_links where profile_id = u;\nget diagnostics n = row_count;")
cant('read another member\'s record of links', 'cl_c', "select count(*) into n from public.work_email_links where profile_id = u;")
cant('read the record of links (a stranger)', 'anon', "select count(profile_id) into n from public.work_email_links;")
cant('accept with a time of your choosing', 'cl_u',
     "update public.connections set accepted_at = '2015-01-01' where requester = b and addressee = u;\n"
     "select count(*) into n from public.connections where requester = b and addressee = u and accepted_at < now() - interval '1 day';")
cant('put someone on a team', 'cl_c', "insert into public.business_members (business_id, profile_id, role) values (bb, c, 'admin');\nget diagnostics n = row_count;")
cant('delete your own profile row', 'cl_c', "delete from public.profiles where id = c;\nget diagnostics n = row_count;")
cant('read another member\'s introductions', 'cl_c', "select count(*) into n from public.introductions where introducer = b;")
cant('read another member\'s contacts', 'cl_c',
     "select (select count(*) from public.connections where b in (requester, addressee))\n"
     "     + (select count(*) from public.offline_contacts where owner = b) into n;")
add("  -- (d) another business's admin (Dov)")
cant('add a night to another business\'s series', 'cl_d',
     "insert into public.events (host_id, business_id, series_id, occurs_on, title, starts_at, timezone)\n"
     "values (d, bd, sr_b, current_date + 80, 'Zzsmoke planted', now() + interval '80 days', 'Pacific/Auckland');\nget diagnostics n = row_count;")
cant('put someone on your team without their yes', 'cl_d',
     "insert into public.business_members (business_id, profile_id, role) values (bd, c, 'team');\nget diagnostics n = row_count;")
cant('keep event rights after removal', 'cl_d', "update public.events set title = 'Zzsmoke taken' where id = ev_d;\nget diagnostics n = row_count;")
cant('read the counts of an event you don\'t manage', 'cl_d', "n := case when public.event_visibility_counts(ev_b) is null then 0 else 1 end;")
cant('delete an event', 'cl_d', "delete from public.events where id = ev_dd;\nget diagnostics n = row_count;")
cant('end another business\'s series', 'cl_d', "perform public.series_end(sr_b);\nn := 1;")
cant('delete a series', 'cl_d', "delete from public.event_series where id = sr_d;\nget diagnostics n = row_count;")
cant('delete a business', 'cl_d', "delete from public.businesses where id = bd;\nget diagnostics n = row_count;")
cant('change a business handle', 'cl_d', "update public.businesses set handle = handle || 'x' where id = bd;\nget diagnostics n = row_count;")
cant('read a teammate\'s other introductions through your business', 'cl_d',
     "j := public.business_network(bd);\n"
     "if j is null then raise exception using errcode = '22000', message = 'business_network gave no answer'; end if;\n"
     "select count(*) into n from jsonb_array_elements(coalesce(j -> 'intros', '[]')) e where e ->> 'a' in (u::text, v::text) or e ->> 'b' in (u::text, v::text);")

add("  -- (e) the first days' tables (ticket 47): a column the app never writes is refused, one per table")
cant('backdate a note on a contact', 'cl_c',
     "insert into public.contact_notes (owner, contact, how_met, updated_at) values (c, b, 'Zzsmoke', '2015-01-01');\nget diagnostics n = row_count;")
cant('add an organizer in someone else\'s name', 'cl_b',
     "insert into public.event_organizers (event_id, profile_id, added_by, added_at) values (ev_b, c, u, '2015-01-01');\nget diagnostics n = row_count;")
cant('mark a met-at as scanned', 'cl_c',
     "insert into public.met_at (owner, member_id, event_id, source) values (c, b, ev_b, 'scan');\nget diagnostics n = row_count;")
cant('backdate a log event', 'cl_c',
     "insert into public.my_log_events (name, happened_on, created_at) values ('Zzsmoke old', current_date, '2015-01-01');\nget diagnostics n = row_count;")
cant('backdate a contact who isn\'t a member', 'cl_c',
     "insert into public.offline_contacts (name, created_at) values ('Zzsmoke Old', '2015-01-01');\nget diagnostics n = row_count;")
cant('set your own work email or snooze straight', 'cl_c',
     "update public.profile_private set work_email = 'zzsmoke.cal@example.test', emails_snoozed_until = now() + interval '1 day' where id = c;\nget diagnostics n = row_count;")
cant('read a connection\'s private details', 'cl_u', "select count(*) into n from public.profile_private where id = b;")
cant('read a stranger\'s private details', 'cl_c', "select count(*) into n from public.profile_private where id = b;")
cant('set a connection\'s birthday switch', 'cl_u', "update public.profile_private set birthday_shown = true where id = b;\nget diagnostics n = row_count;")
cant('read a connection\'s sounds', 'cl_u', "select count(*) into n from public.member_prefs where id = b;")
cant('write your own sounds straight', 'cl_c', "update public.member_prefs set sound_on = true where id = c;\nget diagnostics n = row_count;")
cant('write your own birth year straight', 'cl_c', "update public.profile_private set birth_year = 1990 where id = c;\nget diagnostics n = row_count;")
cant('change a locked date of birth', 'cl_b',
     "update public.profile_private set birth_day = 5, birth_month = 6 where id = b;\n"
     "select count(*) into n from public.profile_private where id = b and (birth_day, birth_month, birth_year) is distinct from (3, 4, 1988);")
cant('read a connection\'s birth year', 'cl_u', "select count(*) into n from public.profile_private where birth_year is not null and id = b;")
cant('read a stranger\'s birth year', 'cl_c', "select count(*) into n from public.profile_private where birth_year is not null and id = b;")
cant('save a date of birth signed out', 'anon', "perform public.birthday_save(3, 4, 1988);\nn := 1;")
cant('backdate a team place', 'cl_b', "update public.business_members set added_at = '2015-01-01' where business_id = bb;\nget diagnostics n = row_count;")
# members hold no direct write on connections (ticket 43's second half, connections_no_direct_writes)
cant('remove a connection directly', 'cl_b', "delete from public.connections where requester = b and addressee = u;\nget diagnostics n = row_count;")
# the email job's results and the jobs' health are the edge functions' and the database's own (emails_retried_jobs_kept)
for who in ('anon', 'cl_c'):
    for fn, call in (('email_sent', "public.email_sent('invite', '{}'::jsonb, null)"),
                     ('email_failed', "public.email_failed('invite', '{}'::jsonb, null)"),
                     ('email_reporting_on', "public.email_reporting_on('emails')"), ('job_health', 'public.job_health()')):
        cant(f"call {fn} ({'a stranger' if who == 'anon' else 'a member'})", who, f"perform {call};\nn := 1;")

# plans, part 1 (new-look 81): your own plan, the question asked before something new, and tables nobody reads. That a
# member still makes a business is the insert into businesses in part 5
step('my_sounds', f"""{as_('cl_c')}
if public.my_sounds_save(true, 'funky') = '{{"on": true, "kind": "funky"}}' then ok := ok + 1; else bad := bad || ' | my_sounds_save: not saved'; end if;
if public.my_sounds() = '{{"on": true, "kind": "funky"}}' then ok := ok + 1; else bad := bad || ' | my_sounds: not what was saved'; end if;
{as_('cl_b')}
if public.my_sounds() = '{{"on": false, "kind": "jazzy"}}' then ok := ok + 1; else bad := bad || ' | my_sounds: someone else''s'; end if;""")
step('my_plan', f"""{as_('cl_c')}
if public.my_plan() is null then ok := ok + 1; else bad := bad || ' | my_plan: a new member has a plan set by hand'; end if;
{as_('cl_m')}
perform public.my_plan();
ok := ok + 1;""")
for what in ('business', 'office', 'event', 'series', 'board', 'group', 'team_invite', 'event_invite', 'list', 'contact', 'wire', 'organizer'):
    step(f'may_start {what}', f"""{as_('cl_c')}
if (public.may_start({q(what)}) ->> 'ok')::boolean and (public.may_start({q(what)}, bb) ->> 'ok')::boolean then ok := ok + 1;
else bad := bad || ' | may_start {what}: not ok'; end if;""")
for who in ('anon', 'cl_c'):
    whom = 'a stranger' if who == 'anon' else 'a member'
    for t in ('plans', 'plan_limits', 'member_plans'):
        cant(f"read private.{t} ({whom})", who, f"select count(*) into n from private.{t};\nn := 1;")
    for fn, call in (('admin_plans', 'public.admin_plans(array[c])'), ('admin_plan_set', "public.admin_plan_set(c, 'tier3')"),
                     ('admin_plan_extra_set', 'public.admin_plan_extra_set(c, 1, 1)'),
                     ('admin_plan_limit_set', "public.admin_plan_limit_set('free', 'boards', 9, null, null)")):
        cant(f"call {fn} ({whom})", who, f"perform {call};\nn := 1;")
# the admin log (new-look 126 part 2): nobody touches a line through the API, and only the super admin's reader hands it over
for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member'), ('cl_adm', 'an admin')):
    cant(f'read private.admin_audit ({whom})', who, 'select count(*) into n from private.admin_audit;\nn := 1;')
    cant(f'change a line in the admin log ({whom})', who, "update private.admin_audit set action = 'zz' where true;\nn := 1;")
    cant(f'delete a line in the admin log ({whom})', who, 'delete from private.admin_audit where true;\nn := 1;')
    cant(f'write a line in the admin log ({whom})', who, "perform private.admin_log('zz', 'opened', 'stats', 'stats');\nn := 1;")
    cant(f'run the log\'s nightly delete ({whom})', who, 'perform private.admin_log_prune();\nn := 1;')
for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member')):
    cant(f'call admin_audit ({whom})', who, 'perform public.admin_audit();\nn := 1;')
cant('give yourself a plan straight', 'cl_c', "insert into private.member_plans (profile_id, plan_key, how) values (c, 'tier3', 'comp');\nget diagnostics n = row_count;")

# two answers for introductions (new-look 82): the member's own row, which nobody else reads or writes, and the read for
# someone who could introduce two people. Bea is connected to Una only; Cal to neither. The save is the app's upsert
STORY = '''insert into public.profile_story (id, good_at, how_got_good, good_at_show, how_got_good_show) values ({0}, {1}, {2}, {3}, {4})
on conflict (id) do update set id = excluded.id, good_at = excluded.good_at, how_got_good = excluded.how_got_good,
  good_at_show = excluded.good_at_show, how_got_good_show = excluded.how_got_good_show;'''
covered.add(('profile_story', 'upsert'))
step('profile_story: the first save', f"""{as_('cl_u')}
{STORY.format('u', "'  Zzsmoke good  '", "'   '", 'true', 'false')}
if exists (select 1 from public.profile_story where id = u and good_at = 'Zzsmoke good' and how_got_good is null and good_at_show and not how_got_good_show)
then ok := ok + 1; else bad := bad || ' | profile_story: the first save was not kept, or not trimmed'; end if;
{BACK}
if (select good_at_show_at = now() and how_got_good_show_at is null from public.profile_story where id = u) then ok := ok + 1;
else bad := bad || ' | profile_story: a tick without the database''s time'; end if;""")
step('profile_story: a second save', f"""{as_('cl_u')}
{STORY.format('u', "'Zzsmoke better'", "'Zzsmoke how ' || chr(10)", 'false', 'true')}
if exists (select 1 from public.profile_story where id = u and good_at = 'Zzsmoke better' and how_got_good = 'Zzsmoke how' and not good_at_show and how_got_good_show)
then ok := ok + 1; else bad := bad || ' | profile_story: the second save was not kept, or not trimmed'; end if;
{BACK}
if (select good_at_show_at is null and how_got_good_show_at = now() from public.profile_story where id = u) then ok := ok + 1;
else bad := bad || ' | profile_story: unticking kept its time, or a tick has none'; end if;""")
# other cities (new-look 104 part 4), by hand until the app calls it (103 part 1): Una picks a main city and one the search
# found; Vic finds the same one, and there is one row; Cal can't take one off Una's list; a village is refused
FOUND = "p_name => 'Zzsmoke Harbor', p_region => 'Zzsmoke Land', p_country => 'NZ', p_osm_type => 'R', p_osm_id => 990104900"
step('other cities', f"""{as_('cl_u')}
select c.id into tk from public.cities c where c.name = 'Tokyo' and c.main;
j := public.other_city_add(p_city => tk);
j := public.other_city_add_searched({FOUND}, p_kind => 'town');
if j ->> 'state' = 'ok' and j -> 'cities' -> 0 ->> 'id' = tk::text and j -> 'cities' -> 1 ->> 'name' = 'Zzsmoke Harbor' and not (j -> 'cities' -> 1 ->> 'main')::boolean then ok := ok + 1; else bad := bad || ' | other cities: not the two added'; end if;
oc := (j -> 'cities' -> 1 ->> 'id')::uuid;
{BACK}
{as_('cl_v')}
j := public.other_city_add_searched({FOUND}, p_kind => 'city');
if j -> 'cities' -> 0 ->> 'id' = oc::text and jsonb_array_length(j -> 'cities') = 1 then ok := ok + 1; else bad := bad || ' | other_city_add_searched: the same city twice'; end if;
j := public.other_city_remove(p_city => oc);
if j -> 'cities' = '[]'::jsonb then ok := ok + 1; else bad := bad || ' | other_city_remove'; end if;
{BACK}
{as_('cl_c')}
j := public.other_city_remove(p_city => oc);
{BACK}
{as_('cl_u')}
if jsonb_array_length(public.my_other_cities() -> 'cities') = 2 then ok := ok + 1; else bad := bad || ' | can\'\'t: take a city off someone else\'\'s list'; end if;""")
step('other cities: a village', f"""{as_('cl_u')}
begin
  perform public.other_city_add_searched({FOUND.replace('Harbor', 'Village').replace('4900', '4901')}, p_kind => 'village');
  bad := bad || ' | other_city_add_searched: a village was taken';
exception when invalid_parameter_value then ok := ok + 1; end;""")
step('profile_story: 301 characters', f"""{as_('cl_u')}
begin
  update public.profile_story set good_at = repeat('z', 301) where id = u;
  bad := bad || ' | profile_story: 301 characters were taken';
exception when check_violation then ok := ok + 1; end;""")
for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member'), ('cl_b', 'a connection')):
    cant(f"read someone else's two answers ({whom})", who, "select count(*) into n from public.profile_story where id = u;")
    cant(f"change someone else's two answers ({whom})", who, "update public.profile_story set good_at = 'Zzsmoke taken' where id = u;\nget diagnostics n = row_count;")
    cant(f"write two answers as someone else ({whom})", who, "insert into public.profile_story (id, good_at) values (v, 'Zzsmoke planted');\nget diagnostics n = row_count;")
cant('set a tick\'s time yourself', 'cl_u', "update public.profile_story set good_at_show_at = '2015-01-01' where id = u;\nget diagnostics n = row_count;")
cant('read two people\'s answers, connected to one of them', 'cl_b', "select count(*) into n from public.intro_stories(u, v);")
cant('read one person\'s answers by naming them twice', 'cl_b', "select count(*) into n from public.intro_stories(u, u);")
cant('read two people\'s answers, connected to neither', 'cl_c', "select count(*) into n from public.intro_stories(u, v);")
cant('call intro_stories (a stranger)', 'anon', "perform public.intro_stories(u, v);\nn := 1;")

# what people do (new-look 103 part 4a): the list is read only, and each member's roles are set by them alone
for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member')):
    cant(f'add to the list of roles ({whom})', who, "insert into public.industry_roles (name_en, name_ja, name_es) values ('Zz', 'Zz', 'Zz');\nget diagnostics n = row_count;")
    cant(f'change the list of roles ({whom})', who, "update public.industry_roles set name_en = 'Zz' where name_en = 'A&R';\nget diagnostics n = row_count;")
    for t in ('member_other_roles', 'role_offers_answered'):
        cant(f'read private.{t} ({whom})', who, f"select count(*) into n from private.{t};\nn := 1;")
    cant(f'write another role straight ({whom})', who, "insert into private.member_other_roles (profile_id, words, place) values (u, 'Zz', 1);\nget diagnostics n = row_count;")
    cant(f"set a role at a business you're not at ({whom})", who, "perform public.role_business_set(bd, null, 'Zz');\nn := 1;")
cant('read the list of roles (a stranger)', 'anon', "select count(*) into n from public.industry_roles;\nn := 1;")
cant('say which listed role you have straight', 'cl_c', "update public.profiles set role_id = md5('industry_role:A&R')::uuid where id = c;\nget diagnostics n = row_count;")
cant("write a teammate's role at your business", 'cl_b', "update public.business_members set title = 'Zz' where business_id = bb;\nget diagnostics n = row_count;")
for call in ('my_roles()', "role_main_set(null, 'Zz')", "role_other_add(null, 'Zz')", 'role_other_remove(u)', 'role_other_to_main(u)', 'role_offer_answer(u, true)'):
    cant(f'call {call.split("(")[0]} (a stranger)', 'anon', f"perform public.{call};\nn := 1;")

# a person's page (new-look 105 part 2): an Ext ID is its owner's alone, and a stranger calls none of the reads
for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member'), ('cl_u', 'the one it is about, a connection')):
    cant(f"read someone else's Ext IDs ({whom})", who, "select (select count(*) from public.contact_notes where owner = b and ext_id is not null) + (select count(*) from public.offline_contacts where name = 'Zzsmoke Dov' and ext_id is not null) into n;")
    cant(f"change someone else's Ext ID ({whom})", who, "update public.contact_notes set ext_id = 'Zz' where owner = b;\nget diagnostics n = row_count;\nif n = 0 then update public.offline_contacts set ext_id = 'Zz' where name = 'Zzsmoke Dov'; get diagnostics n = row_count; end if;")
    cant(f'write an Ext ID as someone else ({whom})', who, "insert into public.contact_notes (owner, contact, ext_id) values (b, v, 'Zz');\nget diagnostics n = row_count;")
cant("read who someone else knows, connected to neither", 'cl_c', "n := (public.common_connections(u, 500) ->> 'count')::int;")
cant("read a board you're not on by asking about someone who is", 'cl_v', "select count(*) into n from public.boards_together(c);")
for call in ('boards_together(c)', 'other_roles_of(u)', 'common_connections(u)', 'events_together(u)'):
    cant(f'call {call.split("(")[0]} (a stranger)', 'anon', f"perform public.{call};\nn := 1;")

# other cities (new-look 104 part 4): each member's list is theirs alone, and the shared list of cities is written by nobody straight
for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member'), ('cl_b', 'a connection')):
    for t in ('member_other_cities', 'member_city_adds'):
        cant(f'read private.{t} ({whom})', who, f"select count(*) into n from private.{t};\nn := 1;")
    cant(f"write someone else's other city straight ({whom})", who, "insert into private.member_other_cities (profile_id, city_id, place) select u, x.id, 9 from public.cities x limit 1;\nget diagnostics n = row_count;")
    cant(f"remove someone else's other city straight ({whom})", who, "delete from private.member_other_cities where profile_id = u;\nget diagnostics n = row_count;")
    cant(f'add to the list of cities straight ({whom})', who, "insert into public.cities (name, country_code) values ('Zzsmoke straight', 'NZ');\nget diagnostics n = row_count;")
    cant(f'change the list of cities straight ({whom})', who, "update public.cities set main = true where name = 'Zzsmoke Harbor';\nget diagnostics n = row_count;")
    cant(f'remove from the list of cities straight ({whom})', who, "delete from public.cities where name = 'Zzsmoke Harbor';\nget diagnostics n = row_count;")
for call in ('my_other_cities()', 'other_city_add(u)', "other_city_add_searched('Zz', null, 'NZ', 'R', 990104902, 'city')", 'other_city_remove(u)'):
    cant(f'call {call.split("(")[0]} (a stranger)', 'anon', f"perform public.{call};\nn := 1;")

# the door record (ticket 44) is the database's own: nobody reads, writes, changes or removes it
for who in ('anon', 'cl_c'):
    whom = 'a stranger' if who == 'anon' else 'a member'
    cant(f"read sign-up doors ({whom})", who, "select count(*) into n from public.signup_doors;")
    cant(f"add a sign-up door ({whom})", who,
         "insert into public.signup_doors (signup_id, position, kind, proof, credited_profile) values (sid, 20, 'card', 'proven', c);\nget diagnostics n = row_count;")
    cant(f"change a sign-up door ({whom})", who, "update public.signup_doors set credited_profile = c;\nget diagnostics n = row_count;")
    cant(f"remove a sign-up door ({whom})", who, "delete from public.signup_doors;\nget diagnostics n = row_count;")
# the join form's second call (ticket 45) is the join form's: a stranger's, never a member's
cant("call signup_repeat_doors (a member)", 'cl_c', "perform public.signup_repeat_doors(nemail, '[]'::jsonb);\nn := 1;")

# Hidden events, together: everything a member who isn't a reader, and a stranger, must not be able to do with one (the
# lines hidden events 02, 04 and 05 wrote are here as they were), then what each kind of reader does read.
add("  -- (f) hidden events: who must not read or set one, then who reads one")
# Readers of the dinner: Una (going, no invite: she answered while it was open to all members, and it was closed after),
# Vic (invited, then answered not going without his name) and Nell (Bea's team). The member running this organizes it,
# and Bea's open night too, and isn't on her team.
# Readers of the hidden series: Una (a regular: invited, she ticked the box, and the invite was then taken away), Vic
# (invited to the last night only) and Nell. Una is going to the first hidden night, Vic maybe to the second. So every
# "can't" below has a row, or a count above zero, to find.
step('hidden events: their guests and readers', f"""{as_('cl_b')}
update public.events set visibility = 'members' where id = ev_h;
{as_('cl_u')}
update public.rsvps set status = 'going', visibility = 'public' where event_id = ev_h and profile_id = u;
get diagnostics n = row_count;
if n <> 1 then raise exception 'the open event took no answer'; end if;
{as_('cl_b')}
update public.events set visibility = 'hidden' where id = ev_h;
get diagnostics n = row_count;
if n <> 1 then raise exception 'the event was not closed'; end if;
insert into public.event_organizers (event_id, profile_id) values (ev_h, m), (ev_b, m);
{as_('cl_v')}
insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, v, 'not_going', 'anonymous');
{BACK}
select x.a[1], x.a[2], x.a[3] into hn1, hn2, hn3 from (select array_agg(id order by occurs_on) as a from public.events where series_id = sr_h and visibility = 'hidden') x;
if hn3 is null then raise exception 'the hidden series has fewer than three hidden nights'; end if;
insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (hn1, u, b, bb), (hn3, v, b, bb);
{as_('cl_u')}
insert into public.series_regulars (series_id, profile_id) values (sr_h, u);
{BACK}
delete from public.event_invites where event_id = hn1 and profile_id = u;
{as_('cl_u')}
insert into public.rsvps (event_id, profile_id, status, visibility) values (hn1, u, 'going', 'public');
{as_('cl_v')}
insert into public.rsvps (event_id, profile_id, status, visibility) values (hn2, v, 'maybe', 'public');
{BACK}
insert into public.business_members (business_id, profile_id, role) values (bb, nn, 'team');   -- as after an accepted invite
ok := ok + 1;""")
cant('read a hidden event without being one of its readers', 'cl_c', "select count(*) into n from public.events where id = ev_h;")
cant('read a hidden event\'s RSVPs without being one of its readers', 'cl_c', "select count(*) into n from public.rsvps where event_id = ev_h;")
cant('read a hidden event\'s invites without being one of its readers', 'cl_c', "select count(*) into n from public.event_invites where event_id = ev_h;")
cant('find a hidden event by its words without being one of its readers', 'cl_c',
     "select (select count(*) from jsonb_array_elements(public.find_events('Zzsmoke private dinner')) x where x->>'id' = ev_h::text)\n"
     "     + (select count(*) from jsonb_array_elements(public.search_v2('Zzsmoke private dinner', 'events')->'results'->'events') x where x->>'id' = ev_h::text)\n"
     "     + (select count(*) from jsonb_array_elements(public.search_all('Zzsmoke private dinner')->'events') x where x->>'id' = ev_h::text)\n"
     "  into n;")
cant('read a hidden night as a regular of a series that isn\'t hidden', 'cl_c',
     "if not exists (select 1 from public.series_regulars where series_id = sr_b and profile_id = c)\n"
     "   or not exists (select 1 from public.events where series_id = sr_b and id <> ev_n) then raise exception using errcode = '22000', message = 'not a regular, or no open night to read'; end if;\n"
     "select count(*) into n from public.events where id = ev_n;")
# hidden events 05: one night of a hidden series is open to every member; it gives that night and nothing of the series
cant('read a hidden series, or its regulars\' count, through its one open night', 'cl_c',
     "if not exists (select 1 from public.events where id = ev_ho) then raise exception using errcode = '22000', message = 'the open night isn''t read'; end if;\n"
     "select (select count(*) from public.event_series where id = sr_h) + public.series_regular_count(sr_h) into n;")
cant('read a hidden night of a hidden series', 'cl_c', "select count(*) into n from public.events where series_id = sr_h and id <> ev_ho;")
cant('become a regular of a hidden series you can\'t see', 'cl_c',
     "insert into public.series_regulars (series_id, profile_id) values (sr_h, c);\nget diagnostics n = row_count;")
cant('read who organizes a hidden event without being one of its readers', 'cl_c', "select count(*) into n from public.event_organizers where event_id = ev_h;")
cant('read a hidden series\' regulars', 'cl_c', "select count(*) into n from public.series_regulars where series_id = sr_h;")
SEARCHES = (('find_events', "jsonb_array_elements(public.find_events({q}, 100))"),
            ('search_v2', "jsonb_array_elements(public.search_v2({q}, 'events', '{{}}', null, 0, 50) -> 'results' -> 'events')"),
            ('search_all', "jsonb_array_elements(public.search_all({q}) -> 'events')"))
for fn, rows in SEARCHES:   # these also match every event of a business whose name matches
    cant(f'find a hidden event by its business\'s name ({fn})', 'cl_c',
         f"select count(*) into n from {rows.format(q=q('Zzsmoke Bea Records'))} x where x ->> 'id' in (ev_h::text, hn1::text, hn2::text, hn3::text);")
cant('learn from a search\'s counts that a hidden event matches', 'cl_c',
     "j := public.search_v2('Zzsmoke private dinner', 'all');\nn := (j -> 'counts' ->> 'events')::int + jsonb_array_length(j -> 'results' -> 'events');")
# new-look 111 part 1: a search finds an open wire, under All and by itself, and never a limited one (Una is on its list), a draft,
# or one taken down
step('wires for a search to find', f"""{BACK}
insert into public.wire_promos (business_id, state, title, audience, published_at) values (bb, 'published', 'Zzsmoke winterwire open', 'open', now()),
  (bb, 'published', 'Zzsmoke winterwire limited', 'limited', now()), (bb, 'draft', 'Zzsmoke winterwire draft', 'open', null), (bb, 'taken_down', 'Zzsmoke winterwire down', 'open', now());
with l as (insert into public.lists (business_id, name, created_by) values (bb, 'Zzsmoke wire list', b) returning id),
     m as (insert into public.list_members (list_id, profile_id, added_by) select l.id, u, b from l)
insert into public.wire_promo_lists (promo_id, list_id) select p.id, l.id from l, public.wire_promos p where p.business_id = bb and p.title = 'Zzsmoke winterwire limited';
if (select count(*) from public.wire_promos p, lateral private.wire_route(p.id, u) x where p.business_id = bb and p.title like 'Zzsmoke winterwire%' and x.via is not null) = 2
then ok := ok + 1; else bad := bad || ' | wires for a search to find: Una should have a way to two of them'; end if;""")
step('search_v2 finds an open wire', f"""{as_('cl_u')}
j := public.search_v2('Zzsmoke winterwire open', 'all');
if j -> 'found' ->> 'wires' = '1' and j -> 'results' -> 'wires' -> 0 ->> 'title' = 'Zzsmoke winterwire open' and public.search_v2('Zzsmoke winterwire', 'wires') ->> 'total' = '1'
then ok := ok + 1; else bad := bad || ' | search_v2 finds an open wire: it doesn''t, or not once'; end if;""")
for who, whom in (('cl_u', 'on its list'), ('cl_c', 'not on it'), ('cl_b', 'its business\'s admin')):
    cant(f'find or count a limited wire by search ({whom})', who, "j := public.search_v2('Zzsmoke winterwire limited', 'all', '{\"when\": \"month\"}');\n"
         "n := (j -> 'counts' ->> 'wires')::int + (j -> 'found' ->> 'wires')::int + jsonb_array_length(j -> 'results' -> 'wires');")
cant('find a draft wire, or one taken down, by search', 'cl_b', "n := (public.search_v2('Zzsmoke winterwire draft', 'wires') ->> 'total')::int + (public.search_v2('Zzsmoke winterwire down', 'wires') ->> 'total')::int;")
cant('learn a limited wire\'s words from the near spellings', 'cl_u',
     "j := public.search_v2('winterwirx limitad', 'all');\nif not j -> 'near' ? 'winterwire' then raise exception using errcode = '22000', message = 'the open wire gives no word'; end if;\n"
     "n := case when j -> 'near' ? 'limited' then 1 else 0 end;")
cant('ask for a search\'s wires past the call', 'cl_c', "select count(*) into n from private.sv_wires(u, '{}', '{}', null);\nn := 1;")
cant('learn from a filtered search, its counts or its cities that a hidden event matches', 'cl_c',
     "j := public.search_v2('Zzsmoke private dinner', 'all', '{\"when\": \"month\", \"city\": \"Lima\"}');\n"
     "n := (j -> 'found' ->> 'events')::int + jsonb_array_length(j -> 'results' -> 'events') + case when j -> 'cities' ? 'Lima' then 1 else 0 end;")
cant('search as a stranger', 'anon', "perform public.search_v2('Zzsmoke', 'wires');\nn := 1;")
# a stranger: the rows and the calls (most are refused outright: no grant)
for what, sql in (('events', "public.events where id in (ev_h, hn1, hn2, hn3)"), ('RSVPs', "public.rsvps where event_id in (ev_h, hn1, hn2)"),
                  ('invites', "public.event_invites where event_id in (ev_h, hn3)"), ('organizers', "public.event_organizers where event_id = ev_h"),
                  ('series', "public.event_series where id = sr_h"), ('regulars', "public.series_regulars where series_id = sr_h")):
    cant(f'a stranger reads hidden {what}', 'anon', f"select count(*) into n from {sql};")
cant('a stranger reads the count of a hidden series\' regulars', 'anon', "n := public.series_regular_count(sr_h);")
for fn, rows in SEARCHES:
    cant(f'a stranger finds a hidden event by its words ({fn})', 'anon', f"select count(*) into n from {rows.format(q=q('Zzsmoke private dinner'))} x where x ->> 'id' = ev_h::text;")
cant('a stranger becomes a regular of a hidden series', 'anon',
     "insert into public.series_regulars (series_id, profile_id) values (sr_h, c);\nget diagnostics n = row_count;")
cant('make an event you don\'t manage hidden', 'cl_d',
     "update public.events set visibility = 'hidden', email_guests = false where id = ev_b;\nget diagnostics n = row_count;")
cant('hide a night of an open series without detaching it, so an edit of the series opens it', 'cl_b',
     "update public.events set visibility = 'hidden' where series_id = sr_b and id <> ev_n;\nget diagnostics n = row_count;")
# hidden events 09: an organizer who isn't an admin of the business can edit both events, and can't change who sees them
for what, ev, was, to in (('open a hidden event', 'ev_h', 'hidden', 'members'), ('hide an open event', 'ev_b', 'public', 'hidden')):
    cant(f'{what}, as an organizer who isn\'t an admin', 'cl_m',
         f"if not public.can_i_manage_event({ev}) or not exists (select 1 from public.events where id = {ev} and visibility = '{was}') then\n"
         "  raise exception using errcode = '22000', message = 'not its organizer, or it isn''t as it was made'; end if;\n"
         f"update public.events set visibility = '{to}' where id = {ev};\nget diagnostics n = row_count;")
# the hidden value on Bea's business, tried as each of those who don't run it; Dov hiding her event is the line above
for who, me_, whom in (('anon', 'c', 'a stranger'), ('cl_c', 'c', 'a member'), ('cl_n', 'nn', 'a team member'), ('cl_d', 'd', 'another business\'s admin')):
    if who != 'cl_d':
        cant(f'make an event hidden ({whom})', who, "update public.events set visibility = 'hidden', email_guests = false where id = ev_b;\nget diagnostics n = row_count;")
    cant(f'add a hidden event to a business they don\'t run ({whom})', who,
         "insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests)\n"
         f"values ({me_}, bb, 'Zzsmoke planted', now() + interval '24 days', 'Pacific/Auckland', 'Lima', 'hidden', true);\nget diagnostics n = row_count;")
    cant(f'make a series hidden ({whom})', who, "update public.event_series set visibility = 'hidden', email_guests = false where id = sr_b;\nget diagnostics n = row_count;")
    cant(f'add a hidden series to a business they don\'t run ({whom})', who,
         "insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility, email_guests)\n"
         f"values (bb, {me_}, 'Zzsmoke planted', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 30, 'Lima', 'hidden', false);\nget diagnostics n = row_count;")

# hidden events 12: opening one from Admin is the office account's alone. Cal, for these lines only, is a staff admin with a
# fresh code. (The office account's own open is in tools/rollback_tests/admin_event_open_checks.sql: whether the admin found
# here is that account differs between databases.)
OFFICE = (('open a hidden event from Admin', "perform public.admin_event_open(ev_h);\nn := 1;"), ('list the hidden events from Admin', "perform public.admin_hidden_events();\nn := 1;"))
for who, whom in (('anon', 'a stranger'), ('cl_c', 'a member')):
    for what, sql in OFFICE:
        cant(f'{what} ({whom})', who, sql)
step('a staff admin for the next few', f"""{BACK}
insert into private.admins (user_id, kind) values (c, 'staff');
cl_s := (cl_adm::jsonb || jsonb_build_object('sub', c))::text;
{as_('cl_s')}
j := public.admin_status();
if j ->> 'kind' = 'staff' and (j ->> 'unlocked')::boolean and not (j ->> 'backoffice')::boolean then ok := ok + 1; else bad := bad || ' | a staff admin for the next few: not one'; end if;""")
for what, sql in OFFICE:
    cant(f'{what} (a staff admin)', 'cl_s', sql)
# the reports about people are the app owner's alone too
cant('read a report (a staff admin)', 'cl_s', "select count(*) into n from private.person_reports;\nn := 1;")
cant('read a reply to a report (a staff admin)', 'cl_s', "select count(*) into n from private.person_report_replies;\nn := 1;")
for call in ('admin_reports_page()', 'admin_report_open(gen_random_uuid())', 'admin_report_done(gen_random_uuid())', "admin_report_reply(gen_random_uuid(), gen_random_uuid(), 'x')",
             'admin_hold_put(d, null, null)', 'admin_hold_end(d)', 'admin_kept_hold_end(gen_random_uuid())', "admin_account_close(d, 'x')"):
    cant(f'call {call.split("(")[0]} (a staff admin)', 'cl_s', f"perform public.{call};\nn := 1;")
cant('read the count of reports (a staff admin)', 'cl_s', "n := case when public.admin_reports_open_count() is null then 0 else 1 end;")
add("  delete from private.admins where user_id = c;")

# the other side: what each kind of reader reads, as them, the way the event page, the public page, the series page and search ask
def reads(name, actor, cond):
    step(f'a hidden event\'s reader: {name}'.replace("'", "''"), f"""{as_(actor)}
if {cond}
then ok := ok + 1; else bad := bad || ' | can''t, and should: ' || {q(name)}; end if;""")
# RSVPs as on any event: your own, and those shown by name. On the dinner that is Una's; Vic's is his alone to see
for who, label, seen in (('cl_v', 'someone invited', 2), ('cl_u', 'someone going without an invite', 1), ('cl_n', 'a team member', 1)):
    reads(f'{label} reads the event', who, "exists (select 1 from public.events where id = ev_h and title = 'Zzsmoke private dinner')\n"
          "   and public.public_event(ev_h) ->> 'title' = 'Zzsmoke private dinner'")
    reads(f'{label} reads its RSVPs and organizers', who, f"(select count(*) from public.rsvps where event_id = ev_h) = {seen}\n"
          "   and exists (select 1 from public.rsvps where event_id = ev_h and profile_id = u and status = 'going')\n"
          "   and exists (select 1 from public.event_organizers where event_id = ev_h and profile_id = m)")
for fn, rows in SEARCHES:
    reads(f'someone invited finds the event by its words ({fn})', 'cl_v', f"exists (select 1 from {rows.format(q=q('Zzsmoke private dinner'))} x where x ->> 'id' = ev_h::text)")
reads('someone invited reads their own invite', 'cl_v', "(select count(*) from public.event_invites where event_id = ev_h) = 1")
for who, label in (('cl_u', 'a regular'), ('cl_v', 'someone invited to another night'), ('cl_n', 'a team member')):
    reads(f'{label} reads the series and its regulars\' count', who, "exists (select 1 from public.event_series where id = sr_h and title = 'Zzsmoke private Fridays')\n"
          "   and public.series_regular_count(sr_h) = 1")
    reads(f'{label} reads every night of the series', who, "(select count(*) from public.events where id in (ev_ho, hn1, hn2, hn3) and series_id = sr_h) = 4\n"
          "   and public.public_event(hn1) ->> 'title' = 'Zzsmoke private Fridays' and public.public_event(hn2) ->> 'title' = 'Zzsmoke private Fridays'")
    reads(f'{label} reads the nights\' RSVPs', who, "exists (select 1 from public.rsvps where event_id = hn1 and profile_id = u and status = 'going')\n"
          "   and exists (select 1 from public.rsvps where event_id = hn2 and profile_id = v and status = 'maybe')")

# someone on the team who isn't an admin (team_reads): one count of who stopped the business's emails, no row that says who
# stopped or left, no address off the app but on a row they added; the business's admin reads the row
step('what a team member reads on Contacts', f"""{BACK}
insert into public.business_follows (business_id, profile_id, event_invites) values (bb, v, false) on conflict (business_id, profile_id) do update set event_invites = false;
insert into public.business_contacts (business_id, name, email, how, added_by) values (bb, 'Zzsmoke Offapp', 'zzsmoke.offapp@example.test', 'list', b);
{as_('cl_n')}
j := public.business_contacts_table(bb);
if (j -> 'counts' ->> 'stopped')::int >= 1 and jsonb_array_length(j -> 'rows') >= 2 and position('zzsmoke.offapp@' in j::text) = 0
   and not exists (select 1 from jsonb_array_elements(j -> 'rows') x where x -> 'stopped' <> 'null' or x -> 'left' <> 'null')
   and (public.business_contacts_table(bb, null, '{{"stopped":true}}') ->> 'total') = '0'
then ok := ok + 1; else bad := bad || ' | a team member who isn''t an admin reads who stopped, who left, or an address'; end if;
{as_('cl_b')}
j := public.business_contacts_table(bb, null, '{{"stopped":true}}');
if exists (select 1 from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = v::text and (x ->> 'stopped')::boolean) then ok := ok + 1;
else bad := bad || ' | an admin no longer reads who stopped'; end if;
{BACK}
delete from public.business_contacts where business_id = bb and email = 'zzsmoke.offapp@example.test';
delete from public.business_follows where business_id = bb and profile_id = v;""")

uncovered = sorted(k for k in writes if k not in covered)
for t, kind in uncovered: problems_at_build.append(f'no real try for {kind} {t}: add one in tools/smoke.py')

add("", "  -- 8. the member's own lists, the card link, and the database's own checks",
    "  -- the member's card link, as a stranger, with and without a face")
L.append("""  declare hh text; tk uuid; fc uuid; bh text; ev uuid; begin
    reset role;
    select handle, card_token into hh, tk from public.profiles where id = '@M@';
    select id into fc from public.work_emails where profile_id = '@M@' limit 1;
    select handle into bh from public.businesses order by created_at limit 1;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    if public.public_card(hh, tk, null) is null then bad := bad || ' | card link (personal) empty'; else ok := ok + 1; end if;
    if fc is not null and public.public_card(hh, tk, fc) is null then bad := bad || ' | card link (face) empty'; else ok := ok + 1; end if;
    if bh is null or public.public_business(bh) is not null then ok := ok + 1; else bad := bad || ' | business page empty'; end if;
    -- the public event page, as a real stranger (no sign-in): it opens, and never shows the street address
    reset role;
    select id into ev from public.events where address is not null order by starts_at desc limit 1;
    set local role anon;
    if ev is null or (public.public_event(ev) is not null and public.public_event(ev)->>'address' is null) then ok := ok + 1; else bad := bad || ' | event page shows the address or is empty'; end if;
    reset role;
  exception when others then bad := bad || ' | card link: ' || sqlerrm; end;
  perform set_config('request.jwt.claims', json_build_object('sub', '@M@', 'role', 'authenticated')::text, true);
  set local role authenticated;
  -- People filters and Last invited (ticket 09), as the member: they run and answer in the shape the app reads
  declare j jsonb; rl text; ev uuid; begin
    j := public.my_contacts_table('all', null, '{}', 'name', 'asc', 5, 0);
    if jsonb_typeof(j -> 'facets' -> 'roles') = 'array' and jsonb_typeof(j -> 'facets' -> 'attended') = 'array' then ok := ok + 1; else bad := bad || ' | contacts: no role or events-attended facets'; end if;
    rl := j -> 'facets' -> 'roles' ->> 0; ev := (j -> 'facets' -> 'attended' -> 0 ->> 'id')::uuid;
    j := public.my_contacts_table('all', null, jsonb_strip_nulls(jsonb_build_object('role', rl, 'attended', ev, 'city', 'Nowhere')), 'name', 'asc', 5, 0);
    if (j ->> 'total') is not null then ok := ok + 1; else bad := bad || ' | contacts filters'; end if;
    -- the Contacts filter (new-look 105): several picks under a heading, and a count beside every choice
    j := public.my_contacts_table(p_filters => '{"choices": true, "kind": ["connected", "not_on_app"]}', p_limit => 500);
    if j -> 'choices' ?& array['all', 'kind', 'city', 'role', 'list', 'attended'] and jsonb_array_length(j -> 'choices' -> 'kind') = 3
       and (j ->> 'total')::int = (j -> 'choices' -> 'kind' -> 0 ->> 'count')::int + (j -> 'choices' -> 'kind' -> 2 ->> 'count')::int
       and not public.my_contacts_table() ? 'choices' then ok := ok + 1; else bad := bad || ' | contacts filter: wrong shape, or its counts do not add up'; end if;
    j := public.my_lists(null);
    if jsonb_typeof(j) = 'array' and (jsonb_array_length(j) = 0 or (j -> 0) ? 'last_invited') then ok := ok + 1; else bad := bad || ' | lists: no last invited'; end if;
  exception when others then bad := bad || ' | people filters: ' || sqlerrm; end;
  -- Business contacts and business notes (batch 2), as the member, on the first business they're on the team of
  declare j jsonb; b uuid; pid uuid; nt jsonb; begin
    reset role;
    select m.business_id into b from public.business_members m where m.profile_id = '@M@' order by m.business_id limit 1;
    set local role authenticated;
    if b is null then ok := ok + 1; else
      j := public.business_contacts_table(b, null, '{}', 'name', 'asc', 50, 0);
      if j ?& array['counts', 'total', 'rows', 'facets'] and jsonb_typeof(j -> 'rows') = 'array' then ok := ok + 1; else bad := bad || ' | business contacts: wrong shape'; end if;
      -- the test note goes on the first row (of 50) that hasn't taken themselves out and has a name; none: skip it
      select (x.v ->> 'id')::uuid into pid from jsonb_array_elements(j -> 'rows') x(v)
      where not coalesce((x.v ->> 'left')::boolean, false) and nullif(trim(x.v ->> 'name'), '') is not null
      order by (x.v ->> 'kind') = 'member' desc limit 1;
      j := public.business_contacts_table(b, null, '{"link":"follower"}', 'since', 'desc', 5, 0);
      if (j ->> 'total') is not null then ok := ok + 1; else bad := bad || ' | business contacts filter'; end if;
      if pid is null then ok := ok + 1; else
        nt := public.business_note_add(b, pid, 'Smoke test note', null);
        if jsonb_typeof(public.business_notes_list(b, pid)) = 'array' and public.business_note_delete((nt ->> 'id')::uuid) then ok := ok + 1;
        else bad := bad || ' | business notes'; end if;
      end if;
    end if;
  exception when others then bad := bad || ' | business contacts: ' || sqlerrm; end;
  -- The directory, requests, Settings' businesses, import (dry run only) and promo reach (batch 3), as the member.
  -- Nothing here sends a request or an invite.
  declare j jsonb; b uuid; lid uuid; begin
    j := public.directory_table(null, '{}', 'name', 'asc', 5, 0);
    if j ?& array['counts', 'total', 'rows', 'facets', 'requests'] and not exists (select 1 from jsonb_array_elements(j -> 'rows') x(v)
         where x.v ->> 'id' = '@M@' or x.v -> 'email' <> 'null'::jsonb or x.v -> 'phone' <> 'null'::jsonb)
    then ok := ok + 1; else bad := bad || ' | directory: wrong shape, shows yourself, or an email or phone'; end if;
    j := public.my_requests();
    if j ?& array['received', 'sent', 'requests'] and (j -> 'requests' ->> 'limit')::int = 20 then ok := ok + 1; else bad := bad || ' | my_requests'; end if;
    j := public.my_business_links();
    -- never a list: no list keys ("how": "list" is fine), no list id, no list name
    if jsonb_typeof(j) = 'array' and j::text !~ '"(list_id|lists|list|via_list)":'
       and not exists (select 1 from public.list_members lm join public.lists l on l.id = lm.list_id
                       where lm.profile_id = '@M@' and l.business_id is not null
                         and (position(l.id::text in j::text) > 0
                              or (length(l.name) > 3 and position(l.name in j::text) > 0
                                  and not exists (select 1 from public.businesses z where z.name = l.name))))
    then ok := ok + 1; else bad := bad || ' | my_business_links: not an array, or names a list'; end if;
    if jsonb_typeof(public.my_notifications(40, true)) = 'array' and jsonb_typeof(public.my_notifications(40)) = 'array' then ok := ok + 1;
    else bad := bad || ' | my_notifications'; end if;
    if jsonb_typeof(public.my_boards() -> 'mine') = 'array' then ok := ok + 1; else bad := bad || ' | my_boards'; end if;
    reset role;
    select m.business_id into b from public.business_members m where m.profile_id = '@M@' and m.role = 'admin' order by m.business_id limit 1;
    select l.id into lid from public.lists l join public.business_members m on m.business_id = l.business_id and m.profile_id = '@M@' order by l.id limit 1;
    set local role authenticated;
    if b is null then ok := ok + 1; else
      j := public.business_contacts_import(b, '[{"name":"Smoke Test","email":"smoke.test@example.test"}]'::jsonb, 'smoke.csv', true);
      if (j ->> 'dry_run')::boolean and j -> 'import_id' = 'null'::jsonb and (j -> 'counts' ->> 'rows')::int = 1 then ok := ok + 1;
      else bad := bad || ' | import dry run'; end if;
      if jsonb_typeof(public.business_imports_list(b)) = 'array' then ok := ok + 1; else bad := bad || ' | business_imports_list'; end if;
      j := public.business_contacts_table(b, null, '{"stopped":true}', 'name', 'asc', 5, 0);
      if (j -> 'counts' ->> 'stopped') is not null then ok := ok + 1; else bad := bad || ' | business contacts: no stopped count'; end if;
    end if;
    if lid is null then ok := ok + 1; else
      j := public.business_list_reach(lid);
      if (j ->> 'reachable') is not null then ok := ok + 1; else bad := bad || ' | business_list_reach'; end if;
    end if;
    -- the admin flags need the authenticator code, which this session doesn't have: refused, never another error
    begin perform public.admin_request_flags(); ok := ok + 1;
    exception when insufficient_privilege then ok := ok + 1; end;
    -- the jobs page (emails_retried_jobs_kept): an admin with the authenticator code reads it; an ordinary member is refused
    if adm is null then ok := ok + 1; else
      perform pg_temp.smoke_as(cl_adm);
      j := public.admin_jobs();
      if j ?& array['jobs', 'problems', 'stuck', 'deletions'] and jsonb_typeof(j -> 'jobs') = 'array' then ok := ok + 1;
      else bad := bad || ' | admin_jobs: wrong shape'; end if;
    end if;
    perform pg_temp.smoke_as(cl_c);
    begin perform public.admin_jobs(); bad := bad || ' | admin_jobs open to a member';
    exception when insufficient_privilege then ok := ok + 1; end;
    perform pg_temp.smoke_as(cl_m);
    reset role;
    perform private.holiday_notes_due();   -- the hourly job runs (rolled back with everything else)
    ok := ok + 1;
    set local role authenticated;
  exception when others then bad := bad || ' | directory and no spam: ' || sqlerrm; end;
  -- the database's own link checks
  -- run as the database owner: members and strangers can't call link_health() (security baseline, 6 Dec)
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  declare lh jsonb; begin lh := public.link_health();
    if (lh->>'ok')::boolean then ok := ok + (lh->>'checks')::int; else bad := bad || ' | ' || (lh->'problems')::text; end if;
  exception when others then bad := bad || ' | link_health: ' || sqlerrm; end;""".replace('|| sqlerrm', '|| ' + ERR))
for p in problems_at_build:
    print('smoke.py: ' + p, file=sys.stderr)
    add(f"  bad := bad || ' | ' || {q(p)};")
print(f'smoke.py: read{" from " + APP_ROOT + ":" if SRC else ""} {n_(len(writes), "write")} '
      f'({n_(sum(len(v) for v in writes.values()), "column")}, EXTRA included), '
      f'{n_(len(calls), "call")} ({n_(len({c[0] for c in calls}), "function")}), {n_(len(selects), "select")}', file=sys.stderr)
print("smoke.py: when a run's ok= count differs from the last one on the status board, run "
      "`python3 tools/smoke.py --diff main` and post what it prints with the count", file=sys.stderr)
add("  raise exception 'SMOKE ok=% problems=%', ok, coalesce(nullif(bad, ''), 'none')",
    "    || case when known = '' then '' else ' known=' || substr(known, 3) end;",
    "end $smoke$;")
out = '\n'.join(L).replace('@M@', MEMBER)
refuse('\n'.join(L[1:-1]), 'the smoke test')   # no RETURN, COMMIT or ROLLBACK that could end it before its raise
print(out)

# Compact grant check: prints one query listing anything the app writes that members aren't allowed to
if '--grants' in sys.argv:
    vals = ',\n'.join(f"('{t}','{k}','{op}')" for (t, kind), keys in sorted(writes.items()) if kind != 'delete'
                      for op in ops(t, kind) for k in sorted(keys))
    print(f"select t, c, op from (values\n{vals}\n) v(t, c, op) where not has_column_privilege('authenticated', 'public.' || t, c, op);")
