"""Checks, without a database, that no row-level security policy the migration files leave behind calls auth.uid()
bare: it must be written (select auth.uid()), so Postgres works it out once per query and not once per row
(CLAUDE.md, rule 3).

  python3 tools/policy_uid_check.py                  check supabase/migrations/
  python3 tools/policy_uid_check.py <folder>         check the .sql files in another folder (a scratch copy)

Replays every file in run order (sql_endstate.py; statements inside DO blocks and function bodies count) and keeps
each policy's last form: create policy, alter policy (a new USING or WITH CHECK replaces that clause only, rename to
moves it), drop policy, and drop or rename of its table. Then every auth.uid() in a USING or WITH CHECK clause that
isn't the whole of a "(select auth.uid())" fails, naming the policy and the file that wrote that clause.
A policy statement built at run time (execute format(...)) can't be read: it's listed under "not read:" and doesn't
fail the run.

KNOWN lists faults found in today's files, each to be fixed by its own ticket: they print as "known:" and don't fail,
and an entry that is no longer a fault fails, so the list can't go stale.
Runs its own cases first, then the files. The last line is "errors: []" on a pass.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sqlscan, sql_endstate

# 'schema.table.policy name': 'file that made the fault'
KNOWN = {}

IDENT, QNAME = sqlscan.IDENT, sqlscan.QNAME
CLAUSE = re.compile(r'\b(using|with\s+check)\s*\(', re.I)
UID = re.compile(r'"?auth"?\s*\.\s*"?uid"?\s*\(\s*\)', re.I)
WRAPPED = re.compile(r'\(\s*select\s+"?auth"?\s*\.\s*"?uid"?\s*\(\s*\)\s*\)', re.I)
RELEVANT = re.compile(r'\bpolicy\b', re.I)


def clauses(s, pos):
    """{'using': text, 'check': text} for the clauses written after pos."""
    out = {}
    while True:
        m = CLAUSE.search(s, pos)
        if not m:
            return out
        body = sqlscan.paren_body(s, m.end() - 1)
        out['using' if m.group(1).lower() == 'using' else 'check'] = body
        pos = m.end() + len(body) + 1


def bare_uids(expr):
    """How many auth.uid() calls in expr are not the whole of a (select auth.uid())."""
    e = sql_endstate.blank_strings(expr)
    return len(UID.findall(e)) - len(WRAPPED.findall(e))


def replay(files):
    """files: [(name, text)] in run order. Returns (policies, notes, count of policy statements read).
    policies: {'schema.table.name': {'using': (expr, file, line), 'check': (expr, file, line)}}"""
    pol, notes, n = {}, [], 0
    for fn, text in files:
        for line, stmt, where in sql_endstate.statements(text):
            if where == 'not read':
                if RELEVANT.search(stmt):
                    notes.append(f'{fn}:{line}: {sql_endstate.flat(stmt)[:100]}')
                continue
            s = sql_endstate.flat(stmt)
            m = re.match(rf'create policy ({IDENT}) on ({QNAME})', s, re.I)
            if m:
                n += 1
                key = f'{sqlscan.qualify(m.group(2))}.{sqlscan.unquote(m.group(1))}'
                pol[key] = {k: (v, fn, line) for k, v in clauses(s, m.end()).items()}
                continue
            m = re.match(rf'alter policy ({IDENT}) on ({QNAME})', s, re.I)
            if m:
                n += 1
                table = sqlscan.qualify(m.group(2))
                key = f'{table}.{sqlscan.unquote(m.group(1))}'
                rm = re.match(rf'\s*rename to ({IDENT})', s[m.end():], re.I)
                if rm:
                    if key in pol:
                        pol[f'{table}.{sqlscan.unquote(rm.group(1))}'] = pol.pop(key)
                    continue
                if key in pol:   # a DO block may alter a policy only while it exists
                    for k, v in clauses(s, m.end()).items():
                        pol[key][k] = (v, fn, line)
                continue
            m = re.match(rf'drop policy (?:if exists )?({IDENT}) on ({QNAME})', s, re.I)
            if m:
                n += 1
                pol.pop(f'{sqlscan.qualify(m.group(2))}.{sqlscan.unquote(m.group(1))}', None)
                continue
            m = re.match(r'drop table (?:if exists )?(.*?)(?: cascade| restrict)?$', s, re.I)
            if m:
                for t in m.group(1).split(','):
                    t = sqlscan.qualify(t.strip())
                    for key in [k for k in pol if k.startswith(t + '.')]:
                        pol.pop(key)
                continue
            m = re.match(rf'alter table (?:if exists )?(?:only )?({QNAME}) rename to ({IDENT})$', s, re.I)
            if m:
                old = sqlscan.qualify(m.group(1))
                new = old.split('.')[0] + '.' + sqlscan.unquote(m.group(2))
                for key in [k for k in pol if k.startswith(old + '.')]:
                    pol[new + key[len(old):]] = pol.pop(key)
    return pol, notes, n


def faults(pol):
    """{'schema.table.policy': 'file:line'} for each policy left with a bare auth.uid()."""
    out = {}
    for key, cl in sorted(pol.items()):
        for k in ('using', 'check'):
            if k in cl and bare_uids(cl[k][0]):
                out.setdefault(key, f'{cl[k][1]}:{cl[k][2]} ({"USING" if k == "using" else "WITH CHECK"})')
    return out


# (name, [(file, text)], policies expected to fail)
CASES = [
    ('a bare auth.uid() fails',
     [('1_a.sql', "create policy \"own rows\" on public.t_x for select to authenticated using (owner = auth.uid());")],
     {'public.t_x.own rows'}),
    ('a bare auth.uid() in WITH CHECK fails',
     [('1_a.sql', "create policy p_x on public.t_x for insert to authenticated with check (auth.uid() = owner);")],
     {'public.t_x.p_x'}),
    ('(select auth.uid()) passes',
     [('1_a.sql', "create policy p_x on public.t_x using (owner = (select auth.uid())) "
                  "with check (owner = ( SELECT auth.uid() ));")], set()),
    ('a later file that drops and makes it again correctly passes',
     [('1_a.sql', "create policy p_x on public.t_x using (owner = auth.uid());"),
      ('2_b.sql', "drop policy if exists p_x on public.t_x;\n"
                  "create policy p_x on public.t_x using (owner = (select auth.uid()));")], set()),
    ('a later alter policy that fixes it passes',
     [('1_a.sql', "create policy p_x on public.t_x using (owner = auth.uid());"),
      ('2_b.sql', "alter policy p_x on public.t_x using (owner = (select auth.uid()));")], set()),
    ('a later alter policy that breaks it fails',
     [('1_a.sql', "create policy p_x on public.t_x using (owner = (select auth.uid()));"),
      ('2_b.sql', "alter policy p_x on public.t_x with check (exists (select 1 from public.u where u.id = auth.uid()));")],
     {'public.t_x.p_x'}),
    ('a policy dropped later passes',
     [('1_a.sql', "create policy p_x on public.t_x using (owner = auth.uid());"),
      ('2_b.sql', "drop policy p_x on public.t_x;")], set()),
    ('a policy on a dropped table passes',
     [('1_a.sql', "create policy p_x on public.t_x using (owner = auth.uid());"),
      ('2_b.sql', "drop table if exists public.t_x cascade;")], set()),
    ('a bare auth.uid() in a DO block fails',
     [('1_a.sql', "do $$ begin\n  if not exists (select 1 from pg_policies where policyname = 'p_x') then\n"
                  "    create policy p_x on public.t_x using (owner = auth.uid());\n  end if;\nend $$;")],
     {'public.t_x.p_x'}),
    ('a select that is not the whole call fails',
     [('1_a.sql', "create policy p_x on public.t_x using ((select auth.uid() = owner));")], {'public.t_x.p_x'}),
    ('auth.uid() in a string or a function body passes',
     [('1_a.sql', "create policy p_x on public.t_x using (note <> 'auth.uid()' and private.mine(id));\n"
                  "create or replace function private.mine(i uuid) returns boolean language sql as $$ select auth.uid() = i $$;")],
     set()),
]


def run_cases():
    errs = []
    for name, files, want in CASES:
        got = set(faults(replay(files)[0]))
        if got != want:
            errs.append(f'case "{name}": expected {sorted(want) or "none"}, got {sorted(got) or "none"}')
    return errs


def main(argv):
    errs = run_cases()
    print(f'{len(CASES) - len(errs)} of {len(CASES)} cases right')
    files = sql_endstate.migration_files(argv[0] if argv else sql_endstate.MIG)
    pol, notes, n = replay(files)
    found = faults(pol)
    problems = []
    for key, where in found.items():
        if key in KNOWN:
            print(f'known: policy {key} calls auth.uid() bare ({where}; listed, made by {KNOWN[key]})')
        else:
            problems.append(f'policy {key} calls auth.uid() bare, not (select auth.uid()): {where}')
    for key in sorted(set(KNOWN) - set(found)):
        problems.append(f'KNOWN lists policy {key}, which no longer calls auth.uid() bare: take it off the list')
    for note in notes:
        print(f'not read: {note}')
    print(f'{len(files)} files read, {n} policy statements, {len(pol)} policies at the end')
    for e in errs + problems:
        print('  ' + e)
    if errs or problems:
        print(f'errors: [{len(errs)} cases wrong, {len(problems)} policy problems, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
