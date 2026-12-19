# Every screen draw goes through a navigation (review-fixes 39), as far as a search of the source can tell.
# render() in app.js starts a navigation for each address, and a navigation that has gone stale draws nothing. This
# fails when a later change could draw outside one:
#  1. The raw draws (drawPage, drawShow, app.replaceChildren) are used only by the navigation itself (startNav).
#  2. There is no module-wide page(): no top-level `page`, nothing hands `page` to a module (ctx.page, `page:`).
#  3. A function that calls page() takes it as a parameter, or gets it from here() / ctx.here(); and every here() in a
#     function comes before its first await or .then(, so it answers the navigation the function was started in.
#  4. A view (a function that takes here()) is called, or handed on, only through nav.run(…), except by the route
#     table, whose rows render() runs; a row that waits (.then) uses its own nav.
#  5. A view's own statements after an await move the address only through nav.go / nav.swap.
# It can't see: a draw by some other route into the page (document.querySelector('main').append, a dialog), an address
# change after an await inside a nested block or callback of a view (rule 5 reads only the view's own top-level lines),
# or what a stale view does besides drawing (its reads, track(), a save it started). Those are for review.
# python3 tools/nav_check.py
import re, glob, os
PUBLIC = {'card.js', 'event.js', 'business.js', 'claim.js', 'email.js'}   # single-screen pages, no navigation
files = sorted(f for f in glob.glob('docs/app/*.js') if os.path.basename(f) not in PUBLIC)
src = {f: open(f).read() for f in files}
errs = []
def check(name, ok, info=''):
    print(('ok   ' if ok else 'FAIL ') + name + ('' if ok or not info else ' :: ' + str(info)[:400]))
    if not ok: errs.append(name)

FN = re.compile(r'^(?:export )?(?:async )?function (\w+)\(([^)]*)\) \{$')
def functions(text):
    """Top-level functions: (name, params, first line no, body lines). A body ends at the next line that is just '}'."""
    lines, out, i = text.split('\n'), [], 0
    while i < len(lines):
        m = FN.match(lines[i])
        if m:
            j = i + 1
            while j < len(lines) and lines[j] != '}': j += 1
            out.append((m.group(1), m.group(2), i + 1, lines[i + 1:j])); i = j
        i += 1
    return out
code = lambda l: l.split(' // ')[0] if not l.lstrip().startswith('//') else ''

# 1. raw draws only inside the navigation
app = src['docs/app/app.js']
nav_fn = {n: body for n, _, _, body in functions(app)}
outside = []
for f, text in src.items():
    for n, _, line, body in functions(text) or []:
        for k, l in enumerate(body):
            c = code(l)
            if re.search(r'\b(drawPage|drawShow)\(', c) and n != 'startNav': outside.append(f'{f}:{line + k + 1} {n}')
            if 'app.replaceChildren(' in c and n not in ('startNav', 'drawPage', 'drawShow'): outside.append(f'{f}:{line + k + 1} {n}')
    for k, l in enumerate(text.split('\n')):   # one-line consts too (a helper written as an arrow)
        c = code(l)
        if not FN.match(l) and not l.startswith(' ') and ('app.replaceChildren(' in c or re.search(r'\b(drawPage|drawShow)\(', c)):
            outside.append(f'{f}:{k + 1}')
        if f != 'docs/app/app.js' and re.search(r"getElementById\('app'\)|querySelector\('#app", c): outside.append(f'{f}:{k + 1}')
check('raw draws only inside the navigation (startNav)', not outside, outside)
check('startNav refuses a stale draw in one place (nav.run)', 'startNav' in nav_fn and any('nav.run = ' in l and 'nav.live()' in l for l in nav_fn['startNav']))

# 2. no module-wide page
wide = []
for f, text in src.items():
    for k, l in enumerate(text.split('\n')):
        c = code(l)
        if re.match(r'(export )?(async )?function page\(|(export )?(const|let|var) page\b', l) or 'ctx.page' in c or re.search(r'\bpage:\s*(\(|page\b)', c):
            wide.append(f'{f}:{k + 1} {l.strip()[:80]}')
check('no page() for the whole module, and none handed to a module', not wide, wide)

# 3. page() only from a parameter or here(), and here() before the first await
VIEWS = {}
bad3 = []
for f, text in src.items():
    for n, params, line, body in functions(text):
        joined = '\n'.join(code(l) for l in body)
        first_wait = next((k for k, l in enumerate(body) if re.search(r'\bawait\b|\.then\(', code(l))), len(body))
        heres = [k for k, l in enumerate(body) if re.search(r'(?<![\w.])here\(\)|ctx\.here\(\)', code(l))]
        if heres: VIEWS[n] = f
        late = [k for k in heres if k > first_wait]
        if late: bad3.append(f'{f}:{line + late[0] + 1} {n}: here() after an await')
        if re.search(r'(?<![\w.])page\(', joined) and not re.search(r'\bpage\b', params):
            bound = any(re.search(r'\{ page \} = nav|page = (nav\.page|helpPage\(nav\))', code(body[k])) for k in range(min(first_wait + 1, len(body))))
            if not (heres and heres[0] <= first_wait and bound): bad3.append(f'{f}:{line} {n}: page() without its navigation')
    for k, l in enumerate(text.split('\n')):   # top-level arrows that draw must be handed page
        m = re.match(r'(?:export )?const (\w+) = (?:async )?\(?([^=]*?)\)? =>', l)
        if m and re.search(r'(?<![\w.])page\(', code(l)) and not re.search(r'\bpage\b', m.group(2)): bad3.append(f'{f}:{k + 1} {m.group(1)}: page() without its navigation')
# a function that uses nav. has its own (a parameter, or const nav = …); a slip here is a ReferenceError at run time
for f, text in src.items():
    for n, params, line, body in functions(text):
        if n == 'startNav': continue
        joined = '\n'.join(code(l) for l in body)
        if re.search(r'(?<![\w.\'"])nav\.(?=\w+\()', joined) and not re.search(r'\bnav\b', params) and not re.search(r'\bconst nav = ', joined):
            bad3.append(f'{f}:{line} {n}: uses nav without one')
check('page() always comes from its navigation, taken before the first await', not bad3, bad3)
# a view moves the address after an await only through its nav (nav.go / nav.swap). Read: the view's own statements,
# leaving out what's inside a function or arrow written in it (a handler, a callback), by counting braces once strings
# are blanked. A { right after => or after a function's ) opens a function; any other { is a plain block.
STR = re.compile(r"'(?:\\.|[^'\\])*'" + r'|"(?:\\.|[^"\\])*"' + r"|`(?:\\.|[^`\\])*`")
moves = []
for f, text in src.items():
    for n, params, line, body in functions(text):
        if n not in VIEWS: continue
        first_wait = next((k for k, l in enumerate(body) if re.search(r'\bawait\b|\.then\(', code(l))), len(body))
        stack = []   # True for a block that is a function's body
        for k, l in enumerate(body):
            c = STR.sub("''", code(l))
            for m in re.finditer(r'[{}]|location\.hash\s*=(?!=)|location\.replace\(', c):
                t, before = m.group(0), c[:m.start()]
                if t == '{': stack.append(bool(re.search(r'=>\s*$', before) or (re.search(r'\)\s*$', before) and re.search(r'\bfunction\b', before))))
                elif t == '}':
                    if stack: stack.pop()
                elif k >= first_wait and not any(stack) and not re.search(r'=>(?![^(]*\))', before): moves.append(f'{f}:{line + k + 1} {n}')
check('views move the address after an await only through their navigation', not moves, moves)
# a top-level one-line forwarder to a view (adminScreen, which the route table calls) is a view too
for f, text in src.items():
    for l in text.split('\n'):
        m = re.match(r'const (\w+) = \([^)]*\) => (\w+)\(', l)
        if m and m.group(2) in VIEWS: VIEWS[m.group(1)] = f
check('the views were found', len(VIEWS) >= 60, len(VIEWS))

# 4. views are called or handed on only through nav.run (the route table excepted)
bad4 = []
pat = re.compile(r'(?<![\w.\'"-])(' + '|'.join(sorted(VIEWS)) + r')\b(?![\'"])')
for f, text in src.items():
    lines = text.split('\n')
    r0 = next((i for i, l in enumerate(lines) if l.startswith('const ROUTES = [')), None)
    r1 = next((i for i in range(r0, len(lines)) if lines[i] == '];'), None) if r0 is not None else None
    for k, l in enumerate(lines):
        c = code(l)
        if not c or l.startswith('import ') or FN.match(l) or re.match(r'const (\w+) = \([^)]*\) => ', l) and re.match(r'const (\w+)', l).group(1) in VIEWS: continue
        if r0 is not None and r0 <= k <= r1:
            if '.then(' in c and 'nav.' not in c: bad4.append(f'{f}:{k + 1}: a route row that waits without its nav')
            continue
        for m in pat.finditer(c):
            if c[m.end():m.end() + 1] == '.': continue   # a property of the function (statsView.state), not a call
            if '.run(' not in c[:m.start()]: bad4.append(f'{f}:{k + 1}: {m.group(1)} outside nav.run')
check('views are called only through nav.run, or by the route table', not bad4, bad4)
# render() itself: one navigation per call, checked after each of its awaits
rbody = nav_fn.get('render', [])
waits = [k for k, l in enumerate(rbody) if re.search(r'\bawait\b', code(l).split('async ')[0])]   # its own, not a callback's
check('render() starts a navigation', bool(rbody) and 'startNav()' in rbody[0], rbody[:1])
unchecked = [rbody[k].strip() for k in waits if not any('nav.live()' in x or 'nav.run(' in x for x in rbody[k + 1:k + 3])]
check('render() stops after each await once stale', bool(waits) and not unchecked, unchecked)
check('render() runs every view inside nav.run', not any(re.search(r'(?<!\.run\(\(\) => )\b(row\.view|signInView|notFoundView|deletingView|profileView|waitingView)\(', code(l)) and '.run(' not in code(l) for l in rbody))
print('errors:', errs if errs else '[]')
