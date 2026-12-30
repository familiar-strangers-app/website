"""Checks, without a browser or a database, that the functions the screen tests' fake database knows are the ones the
app calls and the migrations make (working-notes 13).

  python3 tools/stub_known_check.py            run the made-up cases, then check this checkout
  python3 tools/stub_known_check.py --list     the same, and print every name read from each of the three places

tools/stub-supabase.js answers a database function only if knows() accepts its name: a key of S.rpc (empty in the
stub's own source; each test fills it through window.__MOCK), a key of `derived`, or a name in KNOWN. Any other name
gets PGRST202, "no such function". On 19 Dec `introduce` was missing from KNOWN and no screen test made that call.

It fails when:
 1. the app calls a function the stub doesn't know. "The app" is every file under docs/ the site serves that can call
    the database: the .js and .mjs files, and the inline <script>s of the .html files. A call is .rpc('<name>', ...),
    or a call to a wrapper: a function whose own first argument goes on to .rpc() as the name (rpcTry, call, rpc,
    rpcRetry ...), in its own file or a file that imports it. A name in a comment is not a call. A call whose name is
    not a string (a variable) is listed as "can't read" and fails unless CANT_READ below gives its reason.
    When a migration makes the function, the line says so: that is a new function never added to the stub.
 2. the stub knows a name no migration makes in schema public. The files are read in run order (the baseline first),
    following create function, drop function and alter function ... rename to / set schema, so a function dropped by a
    later file and not made again is gone. A name in private only counts as not made. One overload is enough.
 3. an entry in EXCEPTIONS no longer breaks a rule ("no longer needed"), so the list can't rot.
Not a fault: a public function a migration makes that the app never calls and the stub doesn't know (triggers, jobs,
admin tools); the summary line counts them.

Its made-up cases run first, every time, against small trees in a temporary folder. The last line is "errors: []" on a
pass, as check.sh reads it.
"""
import os, re, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, date_migrations

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STUB = os.path.join('tools', 'stub-supabase.js')

# Names that are right but break a rule above, each with its reason. An entry that no longer breaks one fails.
EXCEPTIONS = {
    name: 'new-look 58 part 4: made by the account holds migration, which goes out before these screens; the entry comes out when its file is in this tree'
    for name in ('admin_hold_end', 'admin_hold_put', 'member_unavailable', 'my_hold')
}
# Calls whose function name isn't a string, keyed by (file under docs/, the call's text with spaces squeezed), with
# the reason the name can't be read and where it is checked instead.
CANT_READ = {
}


# ---------- reading JavaScript ----------

REGEX_BEFORE = set('(,=:[!&|?{};+-*%<>~^')
REGEX_WORDS = {'return', 'typeof', 'case', 'in', 'of', 'void', 'delete', 'new', 'throw', 'else', 'do', 'yield', 'await'}


def blank_js(text):
    """(code, skel): code has comments turned to spaces; skel also has the inside of every string, template and regex
    literal turned to spaces (quotes kept). Newlines are kept, so offsets and line numbers hold in both."""
    code, skel, i, n = [], [], 0, len(text)
    sp = lambda s: re.sub(r'[^\n]', ' ', s)
    def prev_token():
        s = ''.join(skel).rstrip()
        if not s:
            return ''
        m = re.search(r'[A-Za-z_$][\w$]*$', s)
        return m.group(0) if m else s[-1]
    while i < n:
        c = text[i]
        if text.startswith('//', i):
            j = text.find('\n', i); j = n if j < 0 else j
            code.append(sp(text[i:j])); skel.append(sp(text[i:j])); i = j; continue
        if text.startswith('/*', i):
            j = text.find('*/', i + 2); j = n if j < 0 else j + 2
            code.append(sp(text[i:j])); skel.append(sp(text[i:j])); i = j; continue
        if c in '\'"`':
            j = i + 1
            while j < n and text[j] != c:
                if text[j] == '\\':
                    j += 1
                elif c != '`' and text[j] == '\n':
                    break
                j += 1
            j = min(j + 1, n)
            code.append(text[i:j]); skel.append(c + sp(text[i + 1:j - 1]) + (text[j - 1] if j - i > 1 else '')); i = j; continue
        if c == '/':
            p = prev_token()
            if p == '' or p in REGEX_BEFORE or p in REGEX_WORDS:
                j, cls = i + 1, False
                while j < n and text[j] != '\n':
                    if text[j] == '\\':
                        j += 2; continue
                    if text[j] == '[':
                        cls = True
                    elif text[j] == ']':
                        cls = False
                    elif text[j] == '/' and not cls:
                        break
                    j += 1
                j = min(j + 1, n)
                code.append(text[i:j]); skel.append('/' + sp(text[i + 1:j - 1]) + '/'); i = j; continue
        code.append(c); skel.append(c); i += 1
    return ''.join(code), ''.join(skel)


def first_arg(code, skel, start):
    """The first argument of the call whose '(' is at start: (text, end), cut at the first top-level comma or ')'."""
    depth, j = 0, start + 1
    while j < len(skel):
        ch = skel[j]
        if ch in '([{':
            depth += 1
        elif ch in ')]}':
            if depth == 0:
                break
            depth -= 1
        elif ch == ',' and depth == 0:
            break
        j += 1
    return code[start + 1:j].strip(), j


LITERAL = re.compile(r"""^(?:'([\w$]+)'|"([\w$]+)"|`([\w$]+)`)$""")


def literal(arg):
    m = LITERAL.match(arg)
    return (m[1] or m[2] or m[3]) if m else None


def line_of(text, pos):
    return text.count('\n', 0, pos) + 1


def scripts_of(path, text):
    """The JavaScript in a file, as one text with the rest blanked (so line numbers hold): a .js or .mjs file whole,
    an .html file's inline <script>s (not those with src=)."""
    if not path.endswith('.html'):
        return text
    out = re.sub(r'[^\n]', ' ', text)
    for m in re.finditer(r'<script\b([^>]*)>(.*?)</script>', text, re.S | re.I):
        if 'src=' in m.group(1).lower():
            continue
        out = out[:m.start(2)] + m.group(2) + out[m.end(2):]
    return out


FUNC_DEFS = [
    re.compile(r'(?<![\w$.])function\s*\*?\s*([A-Za-z_$][\w$]*)\s*\(\s*([A-Za-z_$][\w$]*)'),
    re.compile(r'(?<![\w$.])(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s+)?function\s*\*?\s*\(\s*([A-Za-z_$][\w$]*)'),
    re.compile(r'(?<![\w$.])(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?\(\s*([A-Za-z_$][\w$]*)'),
    re.compile(r'(?<![\w$.])(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s+)?([A-Za-z_$][\w$]*)\s*=>'),
]


def enclosing_fn(skel, pos, param):
    """The name of the innermost named function around pos whose first parameter is param, or None."""
    best = None
    for rx in FUNC_DEFS:
        for m in rx.finditer(skel, 0, pos):
            if m.group(2) != param:
                continue
            # its body: from the first '{' or '=>' after the header to the matching close
            k = skel.find('{', m.end())
            arrow = skel.find('=>', m.end())
            if arrow >= 0 and (k < 0 or arrow < k) and not skel[arrow + 2:].lstrip().startswith('{'):
                end = len(skel)   # an arrow with an expression body: to the end of its statement
                depth = 0
                for j in range(arrow + 2, len(skel)):
                    ch = skel[j]
                    if ch in '([{':
                        depth += 1
                    elif ch in ')]}':
                        if depth == 0:
                            end = j; break
                        depth -= 1
                    elif ch in ';\n' and depth == 0:
                        end = j; break
            else:
                if k < 0:
                    continue
                depth, end = 0, len(skel)
                for j in range(k, len(skel)):
                    if skel[j] == '{':
                        depth += 1
                    elif skel[j] == '}':
                        depth -= 1
                        if depth == 0:
                            end = j; break
            if m.start() < pos < end and (best is None or m.start() > best[0]):
                best = (m.start(), m.group(1))
    return best[1] if best else None


def app_files(root):
    """Every file under docs/ that can hold a call, except docs/app/vendor/: the libraries saved from npm, never edited
    by hand (review-fixes 18), whose own .rpc( is the database library's, not the app's."""
    out = []
    vendor = os.path.join(root, 'docs', 'app', 'vendor')
    for d, dirs, files in os.walk(os.path.join(root, 'docs')):
        dirs[:] = sorted(x for x in dirs if os.path.join(d, x) != vendor)
        for f in sorted(files):
            if f.endswith(('.js', '.mjs', '.html')):
                out.append(os.path.join(d, f))
    return out


def app_calls(root):
    """(calls, cant_read, wrappers, files): calls is [(name, file, line)], cant_read [(file, line, text)], wrappers
    {(file, name)}, files the files that make a call. Files are relative to root."""
    texts = {}
    for p in app_files(root):
        rel = os.path.relpath(p, root)
        texts[rel] = blank_js(scripts_of(p, open(p, encoding='utf-8', errors='replace').read()))
    # wrappers, to a fixed point: a function whose first parameter goes on to .rpc() or another wrapper as the name
    wrappers, changed = set(), True
    def callee_sites(rel, skel):
        names = {w for f, w in wrappers if f == rel or imports_name(texts[rel][0], f, w)}
        for m in re.finditer(r'\.rpc\s*\(', skel):
            yield m.end() - 1, '.rpc'
        for w in names:
            for m in re.finditer(rf'(?<![\w$.]){re.escape(w)}\s*\(', skel):
                yield m.end() - 1, w
    while changed:
        changed = False
        for rel, (code, skel) in texts.items():
            for at, _ in list(callee_sites(rel, skel)):
                arg, _ = first_arg(code, skel, at)
                if re.fullmatch(r'[A-Za-z_$][\w$]*', arg):
                    w = enclosing_fn(skel, at, arg)
                    if w and (rel, w) not in wrappers:
                        wrappers.add((rel, w)); changed = True
    calls, cant, files = [], [], set()
    for rel, (code, skel) in texts.items():
        for at, who in callee_sites(rel, skel):
            # a wrapper's own definition line is not a call
            if who != '.rpc' and re.search(rf'(?:function\s*\*?\s*|(?:const|let|var)\s+){re.escape(who)}\s*(?:=\s*(?:async\s*)?)?$', skel[:at].rstrip()):
                continue
            arg, _ = first_arg(code, skel, at)
            name = literal(arg)
            if name:
                calls.append((name, rel, line_of(code, at))); files.add(rel); continue
            if re.fullmatch(r'[A-Za-z_$][\w$]*', arg) and enclosing_fn(skel, at, arg):
                files.add(rel); continue   # inside a wrapper: its callers are read instead
            line_start = code.rfind('\n', 0, at) + 1
            lead = re.search(r'[\w$.]*$', code[line_start:at]).group(0)
            cant.append((rel, line_of(code, at), re.sub(r'\s+', ' ', f'{lead}({arg}')))
            files.add(rel)
    return calls, cant, wrappers, sorted(files)


def imports_name(code, from_file, name):
    """Does this file import name from from_file (matched by its file name)?"""
    base = re.escape(os.path.basename(from_file))
    for m in re.finditer(rf'import\s*\{{([^}}]*)\}}\s*from\s*[\'"][^\'"]*/{base}(?:\?[^\'"]*)?[\'"]', code):
        if name in [p.strip().split(' as ')[0].strip() for p in m.group(1).split(',')]:
            return True
    return False


# ---------- reading the stub ----------

class Unreadable(Exception):
    pass


def object_keys(code, skel, open_at):
    """The keys at the top level of the object literal whose '{' is at open_at: (keys, end)."""
    depth, keys, j, start = 0, [], open_at, open_at
    while j < len(skel):
        ch = skel[j]
        if ch in '([{':
            depth += 1
            if depth == 1:
                start = j + 1
        elif ch in ')]}':
            depth -= 1
            if depth == 0:
                break
        elif ch == ',' and depth == 1:
            start = j + 1
        if depth == 1 and j + 1 == start:
            m = re.match(r'\s*(?:async\s+)?(?:([A-Za-z_$][\w$]*)|\'([\w$]+)\'|"([\w$]+)")\s*(\(|:)', code[start:])
            if m and skel[start:start + m.end()].strip():
                keys.append(m[1] or m[2] or m[3])
            elif re.match(r'\s*(\.\.\.|\[)', skel[start:]):
                raise Unreadable(f'an entry at line {line_of(code, start)} is spread or computed, not a plain key')
        j += 1
    return keys, j


def stub_names(stub_text):
    """{'S.rpc': [...], 'derived': [...], 'KNOWN': [...]} read from the stub's source. Raises Unreadable when the
    stub decides what it knows in a way these patterns can't read."""
    code, skel = blank_js(stub_text)
    m = re.search(r'const knows = name => (.*)', code)
    want = ("Object.prototype.hasOwnProperty.call(S.rpc, name) || Object.prototype.hasOwnProperty.call(derived, name) "
            "|| KNOWN.has(name);")
    if not m or m.group(1).strip() != want:
        raise Unreadable("knows() isn't the union of S.rpc, derived and KNOWN this check reads; update the check")
    m = re.search(r'const S = window\.__MOCK \|\| \{', skel)
    if not m:
        raise Unreadable("S isn't made as `const S = window.__MOCK || { ... }`")
    keys, _ = object_keys(code, skel, m.end() - 1)
    if 'rpc' not in keys:
        raise Unreadable("S's default has no rpc")
    r = re.search(r'\brpc\s*:\s*\{', skel[m.end():])
    rpc_keys, _ = object_keys(code, skel, m.end() + r.end() - 1)
    m = re.search(r'const derived = \{', skel)
    if not m:
        raise Unreadable("derived isn't made as `const derived = { ... }`")
    derived, _ = object_keys(code, skel, m.end() - 1)
    m = re.search(r'const KNOWN = new Set\(\[', skel)
    if not m:
        raise Unreadable("KNOWN isn't made as `const KNOWN = new Set([ ... ])`")
    end = skel.index(']', m.end())
    body = code[m.end():end]
    known = re.findall(r"'([\w$]+)'", body)
    if re.sub(r"'[\w$]+'|[\s,]", '', body):
        raise Unreadable("KNOWN holds something other than plain names")
    for rx, what in [(r'(?<![\w$])derived\s*(?:\.\s*[\w$]+|\[[^\]]*\])\s*=(?!=)', 'a key is added to derived at run time'),
                     (r'Object\.assign\(\s*derived\b', 'a key is added to derived at run time'),
                     (r'\bKNOWN\s*\.\s*(?:add|delete|clear)\s*\(', 'KNOWN is changed at run time'),
                     (r'(?<![\w$])S\s*\.\s*rpc\s*(?:\.\s*[\w$]+|\[[^\]]*\])\s*=(?!=)', 'the stub gives S.rpc a key at run time')]:
        mm = re.search(rx, skel)
        if mm:
            raise Unreadable(f'{what} (line {line_of(code, mm.start())})')
    return {'S.rpc': rpc_keys, 'derived': derived, 'KNOWN': known}


# ---------- reading the migrations ----------

def migration_functions(mig_dir):
    """({public name: file that made it last}, {private names}), the end state after every file in run order."""
    files = [f for f in os.listdir(mig_dir) if f.endswith('.sql')]
    by_short = {date_migrations.short_name(f): f for f in files}
    have = {}   # schema.name -> file
    for short in date_migrations.ordered(files):
        fn = by_short[short]
        for _, kind, name, _ in sqlscan.scan(open(os.path.join(mig_dir, fn), encoding='utf-8').read()):
            if kind == 'function':
                have[name] = fn
            elif kind == 'drop-function':
                have.pop(name, None)
            elif kind == 'rename-function':
                old, new = name
                if old in have:
                    have[new] = have.pop(old)
    public = {n.split('.', 1)[1]: f for n, f in have.items() if n.startswith('public.')}
    private = {n.split('.', 1)[1] for n in have if not n.startswith('public.')}
    return public, private


# ---------- the rules ----------

def check(root, exceptions=None, cant_read=None):
    """(faults, summary, measure)."""
    exceptions = EXCEPTIONS if exceptions is None else exceptions
    cant_read = CANT_READ if cant_read is None else cant_read
    faults = []
    try:
        src = stub_names(open(os.path.join(root, STUB), encoding='utf-8').read())
    except Unreadable as e:
        return [f'{STUB}: can\'t read what the stub knows: {e}'], '', {}
    stub = set().union(*src.values())
    calls, cant, wrappers, files = app_calls(root)
    made, private = migration_functions(os.path.join(root, 'supabase', 'migrations'))
    called = {}
    for name, f, line in calls:
        called.setdefault(name, f'{f}:{line}')
    used = set()
    # 1. the app calls a name the stub doesn't know
    for name in sorted(called):
        if name in stub:
            continue
        if name in exceptions:
            used.add(name); continue
        if name in made:
            faults.append(f'{name}: the app calls it ({called[name]}), a migration makes it ({made[name]}), the stub '
                          f"doesn't know it: add it to KNOWN or give it a handler in {STUB}")
        else:
            where = ' (only in private)' if name in private else ''
            faults.append(f'{name}: the app calls it ({called[name]}), the stub doesn\'t know it, and no migration makes '
                          f'it in public{where}')
    # 2. the stub knows a name no migration makes
    for name in sorted(stub - set(made)):
        if name in exceptions:
            used.add(name); continue
        how = next(k for k in ('derived', 'KNOWN', 'S.rpc') if name in src[k])
        where = 'it is only in private' if name in private else 'no migration makes it in public, or a later one drops it'
        faults.append(f"{name}: the stub knows it ({how} in {STUB}), but {where}: remove it from the stub")
    # 3. stale exceptions
    for name in sorted(set(exceptions) - used):
        faults.append(f'{name}: the exception is no longer needed (it breaks no rule): remove it from EXCEPTIONS in '
                      f'tools/stub_known_check.py')
    # names that can't be read
    seen = set()
    for f, line, text in cant:
        key = (f, text)
        seen.add(key)
        if key not in cant_read:
            faults.append(f"{f}:{line}: can't read the function name in {text} ...): give the call a string name, or "
                          f'add it to CANT_READ with its reason')
    for key in sorted(set(cant_read) - seen):
        faults.append(f'{key[0]}: the CANT_READ entry for {key[1]} matches no call any more: remove it')
    unused = sorted(set(made) - set(called) - stub)
    summary = (f'the stub knows {len(stub)} ({len(src["KNOWN"])} KNOWN, {len(src["derived"])} derived, '
               f'{len(src["S.rpc"])} S.rpc), the app calls {len(called)} from {len(files)} files '
               f'({len(wrappers)} wrappers, {len(cant)} names not read), the migrations leave {len(made)} public; '
               f'{len(unused)} public functions neither called nor known; {len(exceptions)} exceptions')
    measure = {'src': src, 'calls': calls, 'called': called, 'cant': cant, 'wrappers': wrappers, 'files': files,
               'made': made, 'private': private, 'unused': unused}
    return faults, summary, measure


# ---------- made-up cases ----------

STUB_TMPL = """const S = window.__MOCK || { session: null, tables: {}, rpc: {} };
const KNOWN = new Set([
  %s
]);
const knows = name => Object.prototype.hasOwnProperty.call(S.rpc, name) || Object.prototype.hasOwnProperty.call(derived, name) || KNOWN.has(name);
const derived = {
  member_names(a) { return (S.names || []).filter(p => p.id); },
  find_member: (a) => [],
};
"""
BASE_SQL = ("create or replace function public.member_names(p_ids uuid[]) returns setof int language sql as $$ select 1 $$;\n"
            "create or replace function public.find_member(q text) returns setof int language sql as $$ select 1 $$;\n"
            "create or replace function public.ping() returns int language sql as $$ select 1 $$;\n")
APP_JS = ("// sb.rpc('in_a_comment') is not a call\n"
          "async function call(fn, args) { let r = await sb.rpc(fn, args); return r; }\n"
          "const a = await sb.rpc('ping', {});\n"
          "const b = await call('member_names', { p_ids: [] });\n"
          "const c = await sb.rpc('find_member', { q: '/x/' });\n")


def make_tree(d, known=("'ping'",), app=APP_JS, migrations=None):
    os.makedirs(os.path.join(d, 'tools')); os.makedirs(os.path.join(d, 'docs', 'app')); os.makedirs(os.path.join(d, 'supabase', 'migrations'))
    open(os.path.join(d, STUB), 'w').write(STUB_TMPL % ', '.join(known))
    open(os.path.join(d, 'docs', 'app', 'app.js'), 'w').write(app)
    for fn, sql in (migrations or {'20261201000001_baseline.sql': BASE_SQL}).items():
        open(os.path.join(d, 'supabase', 'migrations', fn), 'w').write(sql)


NEW_FN = 'create or replace function public.brand_new(p int) returns int language sql as $$ select 1 $$;\n'
# (name, tree arguments, exceptions, a fragment every fault list must hold, or None for no fault)
CASES = [
    ('0: the made-up tree as it is passes', {}, {}, None),
    ('1: the app calls a name the stub lacks', {'app': APP_JS + "sb.rpc('nowhere');\n"}, {},
     "nowhere: the app calls it (docs/app/app.js:6), the stub doesn't know it, and no migration makes it in public"),
    ('2: the stub holds a name no migration makes', {'known': ("'ping'", "'ghost'")}, {},
     "ghost: the stub knows it (KNOWN in tools/stub-supabase.js), but no migration makes it"),
    ('3: made, then dropped by a later file, still in the stub', {'migrations': {
        '20261201000001_baseline.sql': BASE_SQL + 'create or replace function public.old_one() returns int language sql as $$ select 1 $$;\n',
        '20261205000000_drop_old.sql': 'drop function if exists public.old_one();\n'}, 'known': ("'ping'", "'old_one'")}, {},
     'old_one: the stub knows it (KNOWN in tools/stub-supabase.js), but no migration makes it in public, or a later one drops it'),
    ('4: made in private only', {'migrations': {
        '20261201000001_baseline.sql': BASE_SQL + 'create or replace function private.secret() returns int language sql as $$ select 1 $$;\n'},
        'known': ("'ping'", "'secret'")}, {},
     'secret: the stub knows it (KNOWN in tools/stub-supabase.js), but it is only in private'),
    ('5: a call named only in a comment is no fault', {'app': APP_JS + "f() /* sb.rpc('nor_this') */;\n/* over two lines\n   sb.rpc('nor_there') */\nconst s = 'sb.rpc(\"nor_that\")';\n"}, {}, None),
    ('6: a new migration\'s function, called by the app, missing from the stub', {'app': APP_JS + "await call('brand_new', { p: 1 });\n",
        'migrations': {'20261201000001_baseline.sql': BASE_SQL, '20261220000000_brand_new.sql': NEW_FN}}, {},
     "brand_new: the app calls it (docs/app/app.js:6), a migration makes it (20261220000000_brand_new.sql), the stub "
     "doesn't know it: add it to KNOWN"),
    ('7: a stale exception entry', {}, {'ping': 'once made by hand'},
     'ping: the exception is no longer needed'),
    ('7b: an exception in use passes', {'known': ("'ping'", "'by_hand'")}, {'by_hand': 'made by hand on production'}, None),
    ('8: a name that is a variable can\'t be read', {'app': APP_JS + "const k = 'ping'; await sb.rpc(k, {});\n"}, {},
     "docs/app/app.js:6: can't read the function name in sb.rpc(k ...)"),
]


def run_cases():
    errs = []
    for name, tree, exc, want in CASES:
        with tempfile.TemporaryDirectory() as d:
            make_tree(d, **tree)
            faults, _, _ = check(d, exceptions=exc, cant_read={})
        if want is None and faults:
            errs.append(f'case "{name}": expected no fault, got {faults}')
        elif want is not None and not any(want in f for f in faults):
            errs.append(f'case "{name}": expected a fault holding "{want}", got {faults or "none"}')
        elif want is not None and len(faults) != 1:
            errs.append(f'case "{name}": expected one fault, got {faults}')
    return errs


def main(argv):
    errs = run_cases()
    print(f'{len(CASES) - len(errs)} of {len(CASES)} made-up cases right')
    faults, summary, m = check(ROOT)
    if '--list' in argv and m:
        for k, v in m['src'].items():
            print(f'stub {k} ({len(v)}): {" ".join(sorted(v))}')
        print(f'app calls ({len(m["called"])}): {" ".join(sorted(m["called"]))}')
        print(f'app files: {" ".join(m["files"])}')
        print(f'wrappers: {" ".join(sorted(f"{f}:{w}" for f, w in m["wrappers"]))}')
        print(f'migrations, public ({len(m["made"])}): {" ".join(sorted(m["made"]))}')
        print(f'neither called nor known ({len(m["unused"])}): {" ".join(m["unused"])}')
    for e in errs + faults:
        print('  ' + e)
    if errs or faults:
        print(f'STUB KNOWN CHECK: {len(errs)} cases wrong, {len(faults)} faults; {summary}')
        print(f'errors: [{len(errs)} cases wrong, {len(faults)} faults, listed above]')   # check.sh reads this last line
        return 1
    print(f'STUB KNOWN CHECK ok: {summary}')
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
