"""Checks, without a database, that everything in the database that is for App admin asks for its own ability
(new-look 126 part 1): no function, view, policy or other statement asks private.is_admin(),
public.am_i_admin() or public.admin_status(), and none reads private.admins itself, but the few on the list below (LISTED).

  python3 tools/admin_ability_check.py                  check supabase/migrations/
  python3 tools/admin_ability_check.py <folder>         check the .sql files in another folder (a scratch copy)
  python3 tools/admin_ability_check.py --show <name>    print the text the check reads for one function, patches applied

When it fails on something new, ask for the one thing the caller is there to do:
  - in a function: private.admin_can('<ability>'). The abilities are in supabase/app.md, "App admin: who may do what".
  - in a policy, which runs as the member: a small function that answers about the caller only, as
    private.may_remove_photos() does. Members may not run private.admin_can.
  - to pick out admins when nobody is signed in: private.admins under a short name, with
    private.admin_kind_has(<short name>.user_id, '<ability>') as a condition of that read.
Every mention counts, not only the first line's: a function that asks for its ability and is_admin() too still fails.

Reads each function's newest text, in any schema: the last full one across the files (event_reads_check.py's replay:
create, drop, rename, set schema, DO blocks too), with every later patch by a plain replace(<text>, '<old>', '<new>')
applied to it. Only replace is read: a patch that names one of the checked words in any other form or call
(regexp_replace, overlay, a variable) fails, so write it as that replace, or make the function again whole. Policies come
from policy_uid_check.py's replay. Comments never count.
A read of private.admins (or of a bare admins, under any search_path) passes only when a where of its own, with no `or`
or `case` at its top, has private.admin_kind_has(<short name>.user_id, '<ability>') as one whole condition.
A statement that names one of the checked words, and isn't a function, view or policy the replays read, fails as
"statement in <file>, line <n>": a column's or an argument's default, a trigger's when, a table's check. So does a DO
block that names one and doesn't write out which function or policy it changes: a loop over pg_proc, a function found
by proname or given without its arguments ('public.x'::regproc), a policy or view made by format() or from
pieces. Write it out, one by one. (Making or changing private.admins itself, grants, revokes, comments on a function and
drops pass.)
Every function that asks for an ability, or for the super kind, also needs its line in the rolled-back test
(tools/rollback_tests/admin_own_ability_checks.sql, the table zz126_case): the function with its argument types, the
ability it asks, one call, what a refusal looks like and what somebody let in gets. The test then tries it as a stranger, a
member, an admin without the code, each kind, and a kind with every other ability. A function without one fails here.
LISTED can't go stale: a name that is gone, or no longer asks, fails until it is taken off.

What it can't check, so a review still reads these:
  - that the ability asked for is the right one, that it is asked before anything is read or written, and that nothing
    beside it (an `or`) lets others in
  - a checked word that is itself put together from pieces ('is_' || 'admin')
  - a DO block that names a function by its signature and then doesn't patch it, or patches it only under a condition: it
    is read as patched; and a patch that takes a function's question out altogether
  - anything changed by hand on a database. The rolled-back test reads the database's own text for that.
Runs its own cases first, then the files. The last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import date_migrations, event_reads_check, policy_uid_check, sql_endstate, sqlscan

IDENT, QNAME = sqlscan.IDENT, sqlscan.QNAME
ANY_ADMIN = re.compile(r'(?<![\w$])"?(?:is_admin|am_i_admin|admin_status)"?\s*\(', re.I)
# the list, with its schema or (under a search_path that has private) without
THE_LIST = re.compile(r'(?:\bprivate"?\s*\.\s*"?admins\b|\b(?:from|join|into|update|using|table)\s+(?:only\s+)?"?admins\b)"?(?:\s+(?:as\s+)?([a-z_]\w*))?', re.I)
WORD = re.compile(r'\b(?:is_admin|am_i_admin|admin_status)\b', re.I)
WHERE_ENDS = re.compile(r'\b(?:\w+\s+by|having|limit|offset|fetch|for|returning|union|except|intersect|window|loop|then|on\s+conflict)\b', re.I)

# What may ask only "is this an admin", or read the list of admins, and why. A second value is what it must ask as well.
LISTED = {
    'function private.is_admin()': ('the question itself', None),
    'function private.admin_can(text)': ('built on it: asks for one ability', 'admin_kind_can'),
    'function private.admin_kind_has(uuid,text)': ('built on the list: whether one person\'s kind has an ability', 'admin_kind_can'),
    'function private.is_super_admin()': ('built on it: the super kind', "'super'"),
    'function private.admin_log(text,text,text,text,text,jsonb)': ('the admin log\'s writer: hands back only when it wrote', None),
    'function private.make_backoffice_admin(uuid,uuid)': ('not a gate: writes the list, run by hand', None),
    'function public.admin_status()': ('answers about the caller only', None),
    'function public.am_i_admin()': ('answers about the caller only; stays until the new welcome function is live', None),
    'function public.admin_hidden_events()': ('asks for the office account too', 'backoffice'),
    'function public.admin_event_open(uuid)': ('asks for the office account too', 'backoffice'),
}

STR = r"'((?:[^']|'')*)'"
PAIR = re.compile(rf"(?<=,)\s*{STR}\s*,\s*{STR}\s*\)")
LOOKED_FOR = re.compile(rf"\bposition\s*\(\s*{STR}\s+in\b", re.I)


def level(text, start):
    """text from start to the end of its own select or statement: what's in brackets or strings is blanked, same length."""
    out, depth, i = [], 0, start
    while i < len(text):
        c = text[i]
        if c == "'":
            j = re.compile(r"'(?:[^']|'')*'?").match(text, i).end()
            out.append(' ' * (j - i))
            i = j
            continue
        if (c == ')' and not depth) or (c == ';' and not depth):
            break
        depth += (c == '(') - (c == ')')
        out.append(c if not depth and c != ')' else ' ')
        i += 1
    return ''.join(out)


def kind_asked(text, m, name):
    """True when the read of the list at m, under that short name, keeps only the kinds with an ability: a where of its
    own, whose conditions all have to hold, one of them private.admin_kind_has(<name>.user_id, '<ability>') and no more."""
    top = level(text, m.start())
    w = re.search(r'\bwhere\b', top, re.I)
    if not w or WHERE_ENDS.search(top[:w.start()]):
        return False
    end = WHERE_ENDS.search(top, w.end())
    end = end.start() if end else len(top)
    if re.search(r'\b(?:or|case)\b', top[w.end():end], re.I):
        return False
    cuts = [w.end()] + [x for a in re.finditer(r'\band\b', top[w.end():end], re.I) for x in (w.end() + a.start(), w.end() + a.end())] + [end]
    own = re.compile(rf"\(*\s*private\s*\.\s*admin_kind_has\s*\(\s*{re.escape(name)}\s*\.\s*user_id\s*,\s*'\w+'(?:::text)?\s*\)[\s)]*", re.I)
    return any(own.fullmatch(text[m.start() + a:m.start() + b].strip()) for a, b in zip(cuts[::2], cuts[1::2]))


def asks(text):
    """What in text asks only "is this an admin": a list of short phrases, empty when nothing does."""
    out = ['asks only whether the caller is an admin'] if ANY_ADMIN.search(text) else []
    for m in THE_LIST.finditer(text):
        if not (m.group(1) and kind_asked(text, m, m.group(1))):
            out.append('reads the list of admins itself')
            break
    return out


def names(text):
    """asks(text), and a checked word on its own too: what a patch puts in may be only part of a call."""
    return asks(text) or (['names an admin question'] if WORD.search(text) else [])


def pairs(body):
    """[(start, end, old, new, the call's own text)] for each '<old>', '<new>' that ends a plain replace(…), no other call."""
    out, opened, i = [], [], 0
    token = re.compile(rf"{STR}|\(|\)", re.S)
    closes = {m.end() - 1: m for m in PAIR.finditer(body)}
    for t in token.finditer(body):
        if t.group(0) == '(':
            opened.append(t.start())
        elif t.group(0) == ')' and opened:
            at, m = opened.pop(), closes.get(t.start())
            if m and re.search(r'(?:(?<![\w$."])|\bpg_catalog\s*\.\s*)replace\s*$', body[:at], re.I):
                out.append((m.start(), m.end(), m.group(1).replace("''", "'"), m.group(2).replace("''", "'"), body[at:m.start()]))
    return out


def patch(key, text, body):
    """(text with the DO block's replaces applied, True when the block has the checked words in a form not read here)."""
    unread, rest = False, body
    for start, end, old, new, call in sorted(pairs(body), reverse=True):
        rest = rest[:start] + ' ' + rest[end:]
    for _, _, old, new, call in sorted(pairs(body), key=lambda p: p[1]):
        named = event_reads_check.patch_targets(call) if re.search(r"pg_get_functiondef\s*\(\s*'", call) else []
        if named and key not in named:
            continue           # this replace is for another function the block names
        if old and old in text:
            text = text.replace(old, new)
        elif names(new):
            unread = True      # it would put the question in, but where it goes wasn't found
    return text, unread or bool(names(LOOKED_FOR.sub(' ', rest).replace("''", "'")))


CATALOGUE = re.compile(r'\bpg_(?:proc|policy|policies|views|rewrite|get_viewdef|attrdef|trigger)\b|\bproname\b|::\s*regproc\b|\bto_regproc\b', re.I)
READ = re.compile(rf'(?:create (?:or replace )?(?:function|procedure) {QNAME}\s*\(|create (?:or replace )?(?:materialized )?view (?:if not exists )?{QNAME}'
                  rf'|(?:create|alter) policy {IDENT} on {QNAME}(?=[\s(]|$))', re.I)
NO_GATE = re.compile(r'(?:grant|revoke|comment on|drop|alter function)\b', re.I)      # names a function, never asks it

# the list's own table made, changed or filled by a migration: not a question
OWN_TABLE = re.compile(r"\b(?:create table(?: if not exists)?|alter table(?: if exists)?(?: only)?|update(?: only)?|insert into|on)\s+private\.admins\b(?!\s*\.)|'private\.admins'::regclass", re.I)


def loose(files):
    """{what: (what it does, file, text)} for each statement that names the question where no replay reads it: a column's
    default, a trigger's when, a function's argument default, and a DO block that changes something it doesn't name."""
    out = {}
    for n, (fn, text) in enumerate(files):
        for line, stmt in sqlscan.split_statements(text):
            def read(s):
                return READ.match(sql_endstate.flat(sqlscan.strip_bodies(s)))

            def around(s):
                """a statement that is read, without the part that is: only a function has more, its arguments"""
                off, body = sql_endstate.first_body(s)
                if not re.match(r'create\s+(or\s+replace\s+)?(function|procedure)', s, re.I):
                    return ''
                return '' if body is None else s[s.index('('):off] + ' ' + s[off + len(body):]
            s = event_reads_check.no_comments(stmt)
            if re.match(r'do\b', s, re.I):
                rest = body = sql_endstate.first_body(s)[1] or s
                for _, one, _ in sql_endstate.statements(s):
                    for form in (one, one.replace("'", "''")):
                        if read(one) and form in rest:
                            rest = rest.replace(form, ' ' + around(one) + ' ', 1)
                            break
                named = [k for k in event_reads_check.patch_targets(body) if not ANY_ADMIN.search(k[0] + '(')] if 'pg_get_functiondef' in body else []
                if named and names(body.replace("''", "'")) and not CATALOGUE.search(body):
                    known = set(event_reads_check.replay(files[:n])[0]) | set(event_reads_check.replay(files[:n + 1])[0])
                    if all(k in known for k in named):
                        continue            # patch() reads it, for the functions it names
                rest, why = LOOKED_FOR.sub(' ', rest).replace("''", "'"), 'names an admin question, and this check can\'t tell which function or policy it changes'
            else:
                rest, why = around(s) if read(s) else '' if NO_GATE.match(sql_endstate.flat(s)) else s, None
            a = (names if why else asks)(OWN_TABLE.sub(' ', re.sub(r'\s+', ' ', rest)))
            if a:
                out[f'statement in {date_migrations.short_name(fn)}, line {line}'] = ([why] if why else a, fn, s)
    return out


def newest(files):
    """{(name, types): (text, file, unread)} for every function, its later patches applied."""
    funcs, views, patched = event_reads_check.replay(files)
    bodies = {}
    for fn, text in files:
        for _, stmt in sqlscan.split_statements(text):
            if re.match(r'do\b', stmt, re.I):
                body = event_reads_check.no_comments(sql_endstate.first_body(stmt)[1] or '')
                bodies.setdefault((event_reads_check.strings(body), fn), body)
    out = {}
    for key, (text, fn) in funcs.items():
        unread = False
        for strings, pfn in patched.get(key, []):
            text, u = patch(key, text, bodies[(strings, pfn)])
            unread, fn = unread or u, pfn + ', in place'
        out[key] = (text, fn, unread)
    return out, views


def found(files):
    """{what: (what it does, file, text)} for everything that asks only "is this an admin"."""
    funcs, views = newest(files)
    out = loose(files)
    for key, (text, fn, unread) in funcs.items():
        a = asks(text) + (['is patched in a way this check can\'t read'] if unread else [])
        if a:
            out[event_reads_check.what_of(key)] = (a, fn, text)
    for name, (text, fn) in views.items():
        if asks(text):
            out['view ' + name] = (asks(text), fn, text)
    for key, cl in policy_uid_check.replay(files)[0].items():
        text = ' '.join(c[0] for c in cl.values())
        if asks(text):
            out['policy ' + key] = (asks(text), max(c[1] for c in cl.values()), text)
    return out


def problems(files, listed):
    hits, out = found(files), []
    for what, (a, fn, text) in sorted(hits.items()):
        if what not in listed:
            out.append(f'{what} {" and ".join(a)} ({fn}): ask for its own ability (how: the top of tools/admin_ability_check.py)')
        elif "can't read" in ' '.join(a):
            out.append(f'{what} {" and ".join(a)} ({fn})')
        elif listed[what][1] and listed[what][1] not in text:
            out.append(f'{what} is on the list because it {listed[what][0]}, and no longer names {listed[what][1]} ({fn})')
    for what in sorted(listed):
        if what not in hits:
            out.append(f'LISTED has {what}, which is gone or no longer asks: take it off the list')
    return out


TESTS = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'rollback_tests', 'admin_own_ability_checks.sql')
OWN_ONE = re.compile(r"\bprivate\s*\.\s*admin_can\s*\(\s*'(\w+)'\s*\)", re.I)
ASKS_ONE = re.compile(r'\bprivate\s*\.\s*(?:admin_can|is_super_admin|admin_kind_has)\s*\(', re.I)
LINE = re.compile(r"^\s*\('((?:public|private)\.\w+)\(([^']*)\)', '(\w+)', '(?:api|in)', '((?:[^']|'')*)'", re.M)
ASKED = re.compile(r'\basked := array\[(.*?)\];', re.S)


def untested(files, tests, listed):
    """The functions that ask for an ability with no line in the rolled-back test, or a line for another ability."""
    tests = event_reads_check.no_comments(tests)
    lines, called = {}, set()
    for name, args, can, stmt in LINE.findall(tests):
        lines.setdefault((name, event_reads_check.arg_types(args)), set()).add(can)
        called.update(re.findall(r'\b(public\.\w+)\(', stmt))        # the public function in front of an inner one
    m = ASKED.search(tests)
    before = {'public.' + n for n in re.findall(r"'(\w+)'", m.group(1))} if m else set()   # asked before 126 part 1
    out = []
    for key, (text, fn, _) in sorted(newest(files)[0].items()):
        what = event_reads_check.what_of(key)
        if what in listed or not ASKS_ONE.search(text):
            continue
        own = set(OWN_ONE.findall(text))
        if key in lines:
            if own != lines[key]:
                out.append(f'{what} asks {", ".join(sorted(own)) or "no ability by name"} and its line in admin_own_ability_checks.sql says {", ".join(sorted(lines[key]))} ({fn})')
        elif key[0] in called or key[0] in before:
            continue
        elif not own and re.search(rf'\b{re.escape(key[0])}\(', tests):      # by admin_kind_has: it has its own part of the test
            continue
        else:
            out.append(f'{what} asks for an ability and has no line in tools/rollback_tests/admin_own_ability_checks.sql ({fn}): add one to zz126_case')
    return out


def f(name, body, args=''):
    return f'create or replace function {name}({args}) returns int language sql as $$ {body} $$;'


ASK = 'select 1 where private.is_admin()'
OWN = "select 1 where private.admin_can('wire')"
def swap(sig, old, new, how="execute replace(pg_get_functiondef(f::regprocedure), '{}', '{}');"):
    q = lambda s: s.replace("'", "''")
    return f"do $d$ declare f text; begin foreach f in array array['{sig}'] loop {how.format(q(old), q(new))} end loop; end $d$;"


# (name, [(file, text)], listed, how many problems)
CASES = [
    ('a function that asks only is_admin fails', [('1_a.sql', f('public.x', ASK))], {}, 1),
    ('one that asks for its ability passes', [('1_a.sql', f('public.x', OWN))], {}, 0),
    ('one that asks for its ability and is_admin further down fails', [('1_a.sql', f('private.x', OWN + ' or private.is_admin()'))], {}, 1),
    ('capitals and spaces are read', [('1_a.sql', f('public.x', 'select 1 where PRIVATE.Is_Admin ( )'))], {}, 1),
    ('am_i_admin fails too', [('1_a.sql', f('public.x', 'select 1 where public.am_i_admin()'))], {}, 1),
    ('a comment passes', [('1_a.sql', f('public.x', '-- private.is_admin()\n select 1 /* private.admins */'))], {}, 0),
    ('another name that ends the same passes', [('1_a.sql', f('public.x', "select 1 where private.is_biz_admin(1) and 'is_admin' = 'x'"))], {}, 0),
    ('reading the list itself fails', [('1_a.sql', f('private.x', 'select 1 from private.admins where user_id = p', 'p uuid'))], {}, 1),
    ('reading the list and asking each one\'s kind passes',
     [('1_a.sql', f('private.x', "select 1 from private.admins a where private.admin_kind_has(a.user_id, 'wire')"))], {}, 0),
    ('asking the kind of somebody else fails',
     [('1_a.sql', f('private.x', "select 1 from private.admins a where private.admin_kind_has(b.user_id, 'wire')"))], {}, 1),
    ('two reads, one asked, fails',
     [('1_a.sql', f('private.x', "select 1 from private.admins a where private.admin_kind_has(a.user_id, 'wire') or exists (select 1 from private.admins)"))], {}, 1),
    ('the tables beside the list pass', [('1_a.sql', f('private.x', 'select 1 from private.admin_kinds, private.admin_kind_can'))], {}, 0),
    ('a later file that goes back to is_admin fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', f('public.x', ASK))], {}, 1),
    ('a later file that puts it right passes', [('1_a.sql', f('public.x', ASK)), ('2_b.sql', f('public.x', OWN))], {}, 0),
    ('a dropped function passes', [('1_a.sql', f('public.x', ASK)), ('2_b.sql', 'drop function public.x();')], {}, 0),
    ('one moved to private is found there', [('1_a.sql', f('public.x', ASK)),
      ('2_b.sql', 'do $$ begin if true then alter function public.x() rename to y; alter function public.y() set schema private; end if; end $$;')],
     {'function private.y()': ('named', None)}, 0),
    ('one made inside a DO block is read', [('1_a.sql', 'do $d$ begin ' + f('public.x', ASK) + ' end $d$;')], {}, 1),
    ('a patch that puts it right passes', [('1_a.sql', f('public.x', ASK)),
      ('2_b.sql', swap('public.x()', 'private.is_admin()', "private.admin_can('wire')"))], {}, 0),
    ('a patch that looks for the old text first passes', [('1_a.sql', f('public.x', ASK)), ('2_b.sql', swap('public.x()', 'private.is_admin()', "private.admin_can('wire')",
      "if position('private.is_admin()' in f) = 0 then raise exception 'not there'; end if; execute replace(pg_get_functiondef(f::regprocedure), '{}', '{}');"))], {}, 0),
    ('a patch that leaves one out fails for that one', [('1_a.sql', f('public.x', ASK) + f('public.y', ASK)),
      ('2_b.sql', swap('public.x()', 'private.is_admin()', "private.admin_can('wire')"))], {}, 1),
    ('a patch that leaves one mention fails', [('1_a.sql', f('public.x', ASK + ' or private.is_admin() is null')),
      ('2_b.sql', swap('public.x()', 'private.is_admin() or', "private.admin_can('wire') or"))], {}, 1),
    ('a patch that puts is_admin in fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', swap('public.x()', "private.admin_can('wire')", 'private.is_admin()'))], {}, 1),
    ('a patch that puts it in where it can\'t be placed fails', [('1_a.sql', f('public.x', 'select 1')), ('2_b.sql', swap('public.x()', 'elsewhere', 'private.is_admin()'))], {}, 1),
    ('a patch that names it in another form fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql',
      "do $d$ declare n text := 'private.is_admin()'; begin execute replace(pg_get_functiondef('public.x()'::regprocedure), 'private.admin_can(''wire'')', n); end $d$;")], {}, 1),
    ('a full text after a patch wins', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', swap('public.x()', "private.admin_can('wire')", 'private.is_admin()')),
      ('3_c.sql', f('public.x', OWN))], {}, 0),
    ('a view fails', [('1_a.sql', 'create view public.v as select 1 as n where private.is_admin();')], {}, 1),
    ('a policy fails', [('1_a.sql', 'create policy "p" on storage.objects for delete using (name = \'a\' or private.is_admin());')], {}, 1),
    ('a policy altered to ask its own passes', [('1_a.sql', 'create policy "p" on storage.objects for delete using (private.is_admin());'),
      ('2_b.sql', 'alter policy "p" on storage.objects using (private.may_remove_photos());')], {}, 0),
    ('one on the list passes', [('1_a.sql', f('public.x', ASK))], {'function public.x()': ('named', None)}, 0),
    ('the same name with other arguments is not on the list', [('1_a.sql', f('public.x', ASK) + f('public.x', ASK, 'a uuid'))], {'function public.x()': ('named', None)}, 1),
    ('one on the list that stops asking for the office account fails', [('1_a.sql', f('public.x', ASK))], {'function public.x()': ('asks for it', 'backoffice')}, 1),
    ('a listed name that is gone fails', [('1_a.sql', f('public.x', OWN))], {'function public.z()': ('named', None)}, 1),
    # a patch by another call
    ('a patch by regexp_replace fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', swap('public.x()', "admin_can(''wire'')", 'private.is_admin()',
      "execute regexp_replace(pg_get_functiondef(f::regprocedure), '{}', '{}', 'g');"))], {}, 1),
    ('and without its last word', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', swap('public.x()', "private.admin_can('wire')", 'private.is_admin()',
      "execute regexp_replace(pg_get_functiondef(f::regprocedure), '{}', '{}');"))], {}, 1),
    ('and where the pair it takes is the wrong one', [('1_a.sql', f('public.x', ASK)), ('2_b.sql', swap('public.x()', 'private.is_admin()', "private.admin_can('wire')",
      "execute overlay(pg_get_functiondef(f::regprocedure), '{}', '{}');"))], {}, 1),
    ('a replace inside a replace is read', [('1_a.sql', f('public.x', ASK)), ('2_b.sql', swap('public.x()', 'private.is_admin()', "private.admin_can('wire')",
      "execute replace(replace(pg_get_functiondef(f::regprocedure), 'zz', 'yy'), '{}', '{}');"))], {}, 0),
    ('two functions patched in one block, one put right, fails for the other', [('1_a.sql', f('public.x', ASK) + f('public.y', ASK)), ('2_b.sql',
      "do $d$ begin execute replace(pg_get_functiondef('public.x()'::regprocedure), 'private.is_admin()', 'private.admin_can(''wire'')'); "
      "execute replace(pg_get_functiondef('public.y()'::regprocedure), 'zz', 'yy'); end $d$;")], {}, 1),
    # the caller's own answer
    ('admin_status unlocked fails', [('1_a.sql', f('public.x', "select 1 where (public.admin_status()->>'unlocked')::boolean"))], {}, 1),
    ('admin_status kind fails', [('1_a.sql', f('public.x', "select 1 where public.admin_status() ->> 'kind' = 'staff'"))], {}, 1),
    # statements that don't name what they change
    ('a patch that finds its functions in pg_proc fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql',
      "do $d$ declare p record; begin for p in select oid from pg_proc where proname = 'x' loop execute replace(pg_get_functiondef(p.oid), "
      "'private.admin_can(''wire'')', 'private.is_admin()'); end loop; end $d$;")], {}, 1),
    ('and fails with a function named beside it', [('1_a.sql', f('public.x', OWN) + f('public.y', OWN)), ('2_b.sql',
      "do $d$ declare p record; begin perform 'public.y()'::regprocedure; for p in select oid from pg_proc loop execute replace(pg_get_functiondef(p.oid), "
      "'zz', 'private.admin_can(''wire'')'); if 'private.is_admin()' = '' then null; end if; end loop; end $d$;")], {}, 2),
    ('a target without its arguments fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', "do $d$ begin execute replace(pg_get_functiondef('public.x'::regproc), "
      "'private.admin_can(''wire'')', 'private.is_admin()'); end $d$;")], {}, 1),
    ('and beside one with them', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', "do $d$ begin perform pg_get_functiondef('public.x()'::regprocedure); "
      "execute replace(pg_get_functiondef('public.y'::regproc), 'private.is_admin()', 'private.admin_can(''wire'')'); end $d$;")], {}, 1),
    ('a target found by its name fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', "do $d$ declare d text; begin select pg_get_functiondef(p.oid) into d from pg_proc p "
      "where proname = 'x'; execute replace(d, 'private.admin_can(''wire'')', 'private.is_admin()'); end $d$;")], {}, 1),
    ('only the word put in, without its brackets, fails', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', "do $d$ begin execute replace(pg_get_functiondef('public.x'::regproc), "
      "'admin_can(''wire'')', 'is_admin' || '()'); end $d$;")], {}, 1),
    ('old and new kept in a list fail', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', "do $d$ declare p text[]; begin foreach p slice 1 in array array[array['public.x()', "
      "'private.admin_can(''wire'')', 'private.is_admin()']] loop execute replace(pg_get_functiondef(p[1]::regprocedure), p[2], p[3]); end loop; end $d$;")], {}, 1),
    ('so do old and new in dollar quotes', [('1_a.sql', f('public.x', OWN)), ('2_b.sql', "do $d$ begin execute replace(pg_get_functiondef('public.x()'::regprocedure), "
      "$a$private.admin_can('wire')$a$, $b$private.is_admin()$b$); end $d$;")], {}, 1),
    ('a function named by to_regprocedure is read', [('1_a.sql', f('public.x', ASK)), ('2_b.sql', "do $d$ begin execute replace(pg_get_functiondef(to_regprocedure('public.x()')), "
      "'private.is_admin()', 'private.admin_can(''wire'')'); end $d$;")], {}, 0),
    ('one that names no admin question passes', [('1_a.sql',
      "do $d$ declare p record; begin for p in select oid from pg_proc loop execute replace(pg_get_functiondef(p.oid), 'zz', 'yy'); end loop; end $d$;")], {}, 0),
    ('a policy made by format in a loop fails', [('1_a.sql',
      "do $d$ declare t text; begin foreach t in array array['a', 'b'] loop execute format('create policy p on public.%I using (private.is_admin())', t); end loop; end $d$;")], {}, 1),
    ('a policy written out in a DO block is read as a policy', [('1_a.sql', "do $d$ begin if true then create policy p on public.t using (private.is_admin()); end if; end $d$;")],
     {'policy public.t.p': ('named', None)}, 0),
    ('so is one in a fixed execute', [('1_a.sql', "do $d$ begin execute 'create policy p on public.t using (private.is_admin() and a = ''b'')'; end $d$;")],
     {'policy public.t.p': ('named', None)}, 0),
    ('a view patched in place fails', [('1_a.sql', "do $d$ begin execute 'create or replace view public.v as ' || replace(pg_get_viewdef('public.v'::regclass), 'true', 'private.is_admin()'); end $d$;")], {}, 1),
    # rarer places
    ('a column default fails', [('1_a.sql', 'alter table public.t alter column a set default private.is_admin();')], {}, 1),
    ('a default in a new table fails', [('1_a.sql', 'create table public.t (a boolean default private.is_admin());')], {}, 1),
    ('an argument default fails', [('1_a.sql', f('public.x', 'select 1', 'a boolean default private.is_admin()'))], {}, 1),
    ("a trigger's when fails", [('1_a.sql', 'create trigger g before update on public.t for each row when (private.is_admin()) execute function public.g();')], {}, 1),
    ('the bare list fails', [('1_a.sql', "create function private.x() returns int language sql set search_path = private as $$ select 1 from admins where user_id = p $$;")], {}, 1),
    ('a function in another schema fails', [('1_a.sql', f('extra.x', ASK))], {}, 1),
    ("the list's own table and grants pass", [('1_a.sql', "create table private.admins (user_id uuid); create index i on private.admins (user_id); "
      "do $d$ begin update private.admins set kind = 'a'; end $d$; revoke all on function private.is_admin() from anon; comment on function private.is_admin() is 'a';")], {}, 0),
    # the list read with the ability only beside it
    ('the ability after an or fails', [('1_a.sql', f('private.x', "select 1 from private.admins a where a.user_id = p or private.admin_kind_has(a.user_id, 'wire')", 'p uuid'))], {}, 1),
    ('and in brackets', [('1_a.sql', f('private.x', "select 1 from private.admins a where (a.user_id = p or private.admin_kind_has(a.user_id, 'wire'))", 'p uuid'))], {}, 1),
    ('the ability turned round fails', [('1_a.sql', f('private.x', "select 1 from private.admins a where not private.admin_kind_has(a.user_id, 'wire')"))], {}, 1),
    ('the ability only picked fails', [('1_a.sql', f('private.x', "select private.admin_kind_has(a.user_id, 'wire') from private.admins a where a.user_id = p", 'p uuid'))], {}, 1),
    ('the ability compared fails', [('1_a.sql', f('private.x', "select 1 from private.admins a where private.admin_kind_has(a.user_id, 'wire') is not null"))], {}, 1),
    ('the ability in a case fails', [('1_a.sql', f('private.x', "select 1 from private.admins a where case when b and private.admin_kind_has(a.user_id, 'wire') and c then true else true end"))], {}, 1),
    ('the ability in a left join fails', [('1_a.sql', f('private.x', "select 1 from public.t left join private.admins a on private.admin_kind_has(a.user_id, 'wire')"))], {}, 1),
    ('a where further on, of another select, fails', [('1_a.sql', f('private.x', "for a in select user_id from private.admins a loop select 1 from public.t where private.admin_kind_has(a.user_id, 'wire'); end loop"))], {}, 1),
    ('one that has to hold with others passes', [('1_a.sql', f('private.x', "select 1 from private.admins a join public.p on p.id = a.user_id where (p.a or p.b) and private.admin_kind_has(a.user_id, 'wire') and p.c order by 1"))], {}, 0),
    ('a listed name that no longer asks fails', [('1_a.sql', f('public.x', OWN))], {'function public.x()': ('named', None)}, 1),
]


# (name, body of public.x(a uuid), the test's text, how many problems)
T = "    ('public.x(uuid)', 'wire', 'api', 'public.x($N)', 'err', '^ok'),"
TEST_CASES = [
    ('a function with its line passes', OWN, T, 0),
    ('one with no line fails', OWN, '', 1),
    ('a line in a comment is no line', OWN, '-- ' + T.strip(), 1),
    ('a line for another ability fails', OWN, T.replace("'wire'", "'jobs'"), 1),
    ('a line for other arguments fails', OWN, T.replace('(uuid)', '(text)').replace('public.x($N)', 'public.y($N)'), 1),
    ('the public one in front of a tested inner one passes', OWN, T.replace("'public.x(uuid)'", "'private.x_inner(uuid)'"), 0),
    ('one that asked before passes', OWN, "  asked := array['w', 'x'];", 0),
    ('the super kind needs a line too', 'select 1 where private.is_super_admin()', '', 1),
    ('one that picks out admins needs its part of the test', "select 1 where private.admin_kind_has(a, 'wire')", '', 1),
    ('and passes with one', "select 1 where private.admin_kind_has(a, 'wire')", 'if public.x(mem) then', 0),
    ('one that asks nothing needs none', 'select 1', '', 0),
]


def run_cases():
    errs = []
    for name, body, tests, want in TEST_CASES:
        got = untested([('1_a.sql', f('public.x', body, 'a uuid'))], tests, {})
        if len(got) != want:
            errs.append(f'case "{name}": expected {want} problems, got {got}')
    for name, files, listed, want in CASES:
        got = problems(files, listed)
        if len(got) != want:
            errs.append(f'case "{name}": expected {want} problems, got {got}')
    return errs


def main(argv):
    if argv[:1] == ['--show']:
        for key, (text, fn, _) in newest(sql_endstate.migration_files())[0].items():
            if key[0] == argv[1]:
                print(f'== {key[0]}({key[1]}) {fn}\n{text}')
        return 0
    errs = run_cases()
    print(f'{len(CASES) + len(TEST_CASES) - len(errs)} of {len(CASES) + len(TEST_CASES)} cases right')
    files = sql_endstate.migration_files(argv[0] if argv else sql_endstate.MIG)
    out = problems(files, LISTED) + untested(files, open(TESTS, encoding='utf-8').read(), LISTED)
    print(f'{len(files)} files read, {len(LISTED)} listed')
    for e in errs + out:
        print('  ' + e)
    if errs or out:
        print(f'errors: [{len(errs)} cases wrong, {len(out)} that don\'t ask for their own ability or aren\'t tested, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
