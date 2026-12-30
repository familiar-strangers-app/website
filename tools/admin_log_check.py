"""Checks, without a database, that App admin keeps its log (new-look 126 part 2): every function that asks an admin
question (private.admin_can, private.is_super_admin, private.is_admin) writes a line in the same call, or is on the list
below (NO_LINE) with why not.

  python3 tools/admin_log_check.py             check supabase/migrations/
  python3 tools/admin_log_check.py <folder>    check the .sql files in another folder (a scratch copy)

When it fails on something new, write the line in the function that hands the people over or makes the change:
  perform private.admin_log('<its name>', 'opened' | 'changed' | 'downloaded', '<page>', '<kind of thing>', <its id or null>, <facts>);
Facts are ids, numbers, dates, yes or no, and single lower-case words: never a name, an address, a title or what somebody
typed. What each one says: supabase/app.md, "The admin log".
What counts as a line: private.admin_log with those four written out; a decision kept in the wire's own record
(private.wire_audit, or a row put in public.wire_audit). Of a private function that asks and the ones that run it, one of
the two writes: it does itself, or every function that runs it does, and at least one.
It also holds the store: only private.admin_log puts a row in private.admin_audit, only private.admin_log_prune deletes
one, and no function changes one.
Reads each function's newest text, patches applied, as admin_ability_check.py does (its limits hold here too). It can't
tell whether a line is reached on every path, or says the right thing: the rolled-back test does
(tools/rollback_tests/admin_log_store_checks.sql). Runs its own cases first. The last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import admin_ability_check, event_reads_check, sql_endstate

ASKS = re.compile(r'\bprivate\s*\.\s*(?:admin_can|is_super_admin|is_admin)\s*\(', re.I)
LINE = re.compile(r"\bprivate\s*\.\s*admin_log\s*\(\s*'\w+'\s*,\s*'(?:opened|changed|downloaded)'\s*,\s*'\w+'\s*,\s*'\w+'\s*,", re.I)
WIRE = re.compile(r'\bprivate\s*\.\s*wire_audit\s*\(|\binsert\s+into\s+public\s*\.\s*wire_audit\b', re.I)
STORE = (('puts a row in', re.compile(r'\binsert\s+into\s+private\s*\.\s*admin_audit\b', re.I), 'private.admin_log'),
         ('deletes from', re.compile(r'\b(?:delete\s+from|truncate(?:\s+table)?)\s+(?:only\s+)?private\s*\.\s*admin_audit\b', re.I), 'private.admin_log_prune'),
         ('changes a row in', re.compile(r'\bupdate\s+(?:only\s+)?private\s*\.\s*admin_audit\b', re.I), None))

SELF = 'answers about the caller only'
NO_LINE = {
    'function private.admin_can(text)': 'the question itself',
    'function private.is_super_admin()': 'the question itself',
    'function private.is_staff()': 'opening and looking after boards writes no line',
    'function public.can_create_board()': SELF,
    'function private.may_remove_photos()': SELF + ', for the storage rule',
    'function public.may_answer_signups()': SELF,
    'function public.admin_status()': SELF,
    'function public.am_i_admin()': SELF,
    'function public.admin_jobs()': 'names nobody',
    'function public.admin_wire_counts()': 'totals, and which FS app owner last moved a switch',
    'function public.admin_reports_open_count()': 'a number, names nobody',
    'function public.admin_wire_settings()': 'a switch, and which FS app owner last moved it',
}


def problems(files, listed):
    funcs = {k: event_reads_check.no_comments(v[0]) for k, v in admin_ability_check.newest(files)[0].items()}

    def runs(name):
        call = re.compile(rf'\b{re.escape(name)}\s*\(', re.I)
        return [k for k, t in funcs.items() if k[0] != name and call.search(t)]
    writes = {k for k, t in funcs.items() if LINE.search(t) or WIRE.search(t)}
    writes |= {r for k in writes if k[0].startswith('private.') and ASKS.search(funcs[k]) and k[0] != 'private.admin_log' for r in runs(k[0])}
    out, seen = [], set()
    for key, text in sorted(funcs.items()):
        what = event_reads_check.what_of(key)
        for does, pat, only in STORE:
            if pat.search(text) and key[0] != only:
                out.append(f'{what} {does} private.admin_audit: ' + (f'only {only} does' if only else 'nothing does'))
        if key[0] == 'private.admin_log' or not ASKS.search(text):
            continue
        seen.add(what)
        if what in listed or key in writes:
            continue
        front = runs(key[0]) if key[0].startswith('private.') else []
        if not front or any(k not in writes for k in front):
            out.append(f'{what} asks an admin question and writes no line in the admin log (how: the top of tools/admin_log_check.py)')
    out += [f'NO_LINE has {w}, which is gone or no longer asks: take it off the list' for w in sorted(set(listed) - seen)]
    return out


def f(name, body, args=''):
    return f'create or replace function {name}({args}) returns int language sql as $$ {body} $$;'


ASK = "select 1 where private.admin_can('wire');"
SAID = " select private.admin_log('x', 'opened', 'wire', 'wire', null);"
# (name, the file, listed, how many problems)
CASES = [
    ('one that asks and writes nothing fails', f('public.x', ASK), {}, 1),
    ('one that writes its line passes', f('public.x', ASK + SAID), {}, 0),
    ('the super kind counts as asking', f('public.x', 'select 1 where private.is_super_admin()'), {}, 1),
    ('a line in a comment is no line', f('public.x', ASK + '\n --' + SAID + '\n'), {}, 1),
    ('a line that doesn\'t say what was done fails', f('public.x', ASK + " select private.admin_log('x', null, 'wire', 'wire', null);"), {}, 1),
    ('the name it had is no line', f('public.x', ASK + " select private.admin_audit_add('x', '{}');"), {}, 1),
    ('a decision in the wire\'s record passes', f('public.x', ASK + " select private.wire_audit('publish', 'promo', null);"), {}, 0),
    ('an inner one whose front writes passes', f('private.x', ASK) + f('public.y', 'select private.x();' + SAID), {}, 0),
    ('an inner one with a front that doesn\'t fails', f('private.x', ASK) + f('public.y', 'select private.x();' + SAID) + f('public.z', 'select private.x();'), {}, 1),
    ('an inner one nobody runs fails', f('private.x', ASK), {}, 1),
    ('one in front of an inner one that writes passes', f('private.x', ASK + SAID) + f('public.y', ASK + ' select private.x();'), {}, 0),
    ('one on the list passes', f('public.x', ASK), {'function public.x()': 'why'}, 0),
    ('a name on the list that is gone fails', f('public.y', 'select 1'), {'function public.x()': 'why'}, 1),
    ('a later patch that takes the line out fails', f('public.x', ASK + SAID)
     + "do $d$ begin execute replace(pg_get_functiondef('public.x()'::regprocedure), 'private.admin_log(', 'private.other('); end $d$;", {}, 1),
    ('a row put in by hand fails', f('public.x', ASK + SAID + ' insert into private.admin_audit (actor) values (null);'), {}, 1),
    ('a row changed fails', f('public.x', 'update private.admin_audit set args = null;'), {}, 1),
    ('a row deleted fails', f('public.x', 'delete from private.admin_audit;'), {}, 1),
    ('the nightly delete passes', f('private.admin_log_prune', 'delete from private.admin_audit;'), {}, 0),
]


def main(argv):
    errs = []
    for name, text, listed, want in CASES:
        got = problems([('1_a.sql', text)], listed)
        if len(got) != want:
            errs.append(f'case "{name}": expected {want} problems, got {got}')
    print(f'{len(CASES) - len(errs)} of {len(CASES)} cases right')
    files = sql_endstate.migration_files(argv[0] if argv else sql_endstate.MIG)
    out = problems(files, NO_LINE)
    print(f'{len(files)} files read, {len(NO_LINE)} listed')
    for e in errs + out:
        print('  ' + e)
    print('errors: []' if not errs + out else f'errors: [{len(errs)} cases wrong, {len(out)} to put right, listed above]')
    return 1 if errs + out else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
