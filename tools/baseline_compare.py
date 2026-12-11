"""Compares two databases' shapes: names of tables, columns, constraints, indexes, rules, triggers, grants, functions,
jobs and the rest, and what each one says (types, defaults, expressions, function bodies as md5).

  python3 tools/baseline_compare.py <fresh dump> <production dump>
  python3 tools/baseline_compare.py <fresh dump> "<vault>/App/Code review/live-database"
  python3 tools/baseline_compare.py --saved "<vault>/App/Code review/live-database" > production.tsv

A dump is the output of tools/baseline_compare/catalogue.sql: lines of kind<tab>name<tab>detail (psql -At), or the
JSON that execute_sql returns ([{"line": ...}, ...]). Given the live-database folder instead, it reads production's
saved definitions (11 Dec 2026) into the same form. Those hold function bodies only for the functions no file made,
so function bodies are compared only where both sides have one; everything else is compared in full.

Prints what is only on one side and what differs, then a count. Exits 1 if anything differs. Read only; no network.

Tried on staging (12 Dec 2026, catalogue parts only) against the saved folder: everything matched, including
all 40 function bodies, except pg_net's schema (extensions on staging, public on production).
"""
import hashlib, json, os, re, sys

KINDS = ('extension', 'default', 'table', 'view', 'column', 'constraint', 'index', 'policy', 'trigger', 'function',
         'body', 'grant', 'job', 'bucket')


def read_dump(path):
    text = open(path, encoding='utf-8').read()
    if text.lstrip().startswith('{'):                  # execute_sql's whole answer: the rows sit inside "result"
        text = json.loads(text).get('result', '')
    rows = []
    if text.lstrip().startswith('['):
        rows = [r['line'] for r in json.loads(text)]
    else:
        m = re.search(r'\[\s*\{\s*"line"', text)      # execute_sql output saved whole, with its wrapper text
        if m:
            depth, i = 0, m.start()
            for j in range(m.start(), len(text)):
                depth += {'[': 1, ']': -1}.get(text[j], 0)
                if depth == 0:
                    rows = [r['line'] for r in json.loads(text[i:j + 1])]
                    break
        else:
            rows = [l for l in text.splitlines() if l.strip()]
    out = {}
    for line in rows:
        kind, name, detail = (line.split('\t', 2) + ['', ''])[:3]
        out[(kind, name)] = detail
    return out


def body_md5(src):
    return hashlib.md5(re.sub(r'\s+', '', src).encode()).hexdigest()


def read_saved(folder):
    """Production's saved definitions in the dump's form (only what they record)."""
    out = {}
    tables = open(os.path.join(folder, 'tables.md'), encoding='utf-8').read()
    for name, body in re.findall(r'^## ((?:public|private)\.\w+)\n(.*?)(?=^## |\Z)', tables, re.S | re.M):
        if body.lstrip().startswith('View.'):
            d = re.search(r'```sql\n(.*?)```', body, re.S).group(1)
            out[('view', name)] = re.sub(r'\s+', ' ', d).strip()
            continue
        rls = re.search(r'RLS (?:\*\*)?(on|off)', body)
        out[('table', name)] = 'RLS ' + (rls.group(1) if rls else '?')
        for col, typ, nn, dflt in re.findall(r'^\| `(\w+)` \| ([^|]+?) \| (NN)? *\| ([^|]*)\|$', body, re.M):
            out[('column', f'{name}.{col}')] = f'{typ.strip()} | {nn} | {dflt.strip().strip("`")}'
        for kind, cname, d in re.findall(r'^- (primary key|unique|foreign key|check) `(\w+)`: (.*)$', body, re.M):
            d = d.strip().strip('`')
            if kind == 'foreign key':
                d = 'FOREIGN KEY ' + d
            out[('constraint', f'{name}.{cname}')] = d
        for u, iname, d in re.findall(r'^- index (U )?`(\w+)`: (.*)$', body, re.M):
            out[('index', name.split('.')[0] + '.' + iname)] = (u or '') + d.strip().strip('`')
    pol = open(os.path.join(folder, 'policies.md'), encoding='utf-8').read()
    for table, body in re.findall(r'^### ((?:public|private|storage)\.\w+).*?\n(.*?)(?=^### |\Z)', pol, re.S | re.M):
        for pname, cmd, roles, rest in re.findall(
                r'^- \*\*(.+?)\*\*: (\w+), permissive, roles `([^`]+)`\.[^\n]*\n((?:  - [^\n]*\n?)*)', body, re.M):
            u = re.search(r'using: `(.*)`', rest)
            c = re.search(r'with check: `(.*)`', rest)
            out[('policy', f'{table}.{pname}')] = f'{cmd} | {roles} | {u.group(1) if u else ""} | {c.group(1) if c else ""}'
    bk = re.search(r'## Storage buckets(.*?)\n## ', pol, re.S).group(1)
    for bid, _, public, size, types in re.findall(r'^\| ([\w-]+) \| ([\w-]+) \| (yes|no) \| (\d+)? ?[^|]*\| ([^|]+) \|$', bk, re.M):
        types = '' if types.strip().startswith('any') else types.strip()
        out[('bucket', bid)] = f'{"public" if public == "yes" else "private"} | {size} | {types}'
    tj = open(os.path.join(folder, 'triggers-and-jobs.md'), encoding='utf-8').read()
    sec = re.search(r'## Triggers on our tables.*?\n(.*?)\n## ', tj, re.S).group(1)
    for table, tname, _, d in re.findall(r'^\| `([\w.]+)` \| `(\w+)` \| `([\w.]+)` \| (.*) \|$', sec, re.M):
        out[('trigger', f'{table}.{tname}')] = d.strip()
    sec = re.search(r'## Scheduled jobs.*?\n(.*?)\n## ', tj, re.S).group(1)
    for _, jname, sched, cmd in re.findall(r'^\| (\d+) \| `([\w-]+)` \| `([^`]+)` \| `(.*?)` \|', sec, re.M):
        out[('job', jname)] = f'{sched} | {cmd}'
    sec = re.search(r'## Extensions.*?\n(.*?)(?:\n## |\Z)', tj, re.S).group(1)
    for ext, schema in re.findall(r'^- ([\w-]+) [\d.]+ \((\w+)\)', sec, re.M):
        out[('extension', ext)] = schema
    fi = open(os.path.join(folder, 'functions-index.md'), encoding='utf-8').read()
    for schema, fname, cells in re.findall(r'^\| (public|private) \| `(\w+)\(.*?\)` \| (.*)$', fi, re.M):
        c = [x.strip() for x in cells.split(' | ')]
        # returns may itself hold " | "-free text; the last five before "created by" are what we want
        sec_, vol, sp, exe = c[-5], c[-4], c[-3].strip('`'), c[-2]
        out[('function', f'{schema}.{fname}')] = f'{sec_} | {vol} | {sp} | {exe}'
    src = open(os.path.join(folder, 'functions-not-in-repo.sql'), encoding='utf-8').read()
    for m in re.finditer(r'CREATE OR REPLACE FUNCTION (\w+)\.(\w+)\(.*?\bAS (\$\w*\$)(.*?)\3', src, re.S):
        out[('body', f'{m.group(1)}.{m.group(2)}')] = body_md5(m.group(4))
    gr = open(os.path.join(folder, 'grants.md'), encoding='utf-8').read()
    for table, role, privs in re.findall(r'^\| `((?:public|private)\.\w+)` \| (anon|authenticated) \| ([A-Z,]+) \|$', gr, re.M):
        for p in privs.split(','):
            out[('grant', f'{table} {role} {p}')] = '*'
    for table, role, priv, cols in re.findall(
            r'^\| `((?:public|private)\.\w+)` \| (anon|authenticated) \| ([A-Z]+) \| ([^|]+) \|$', gr, re.M):
        out[('grant', f'{table} {role} {priv}')] = ', '.join(sorted(x.strip() for x in cols.split(',')))
    for owner, schema, typ, acl in re.findall(r'^\| (postgres) \| (\w+) \| (\w) \| `(.*)` \|$', gr, re.M):
        out[('default', f'{owner} {schema} {typ}')] = acl
    return out


def norm(kind, d):
    d = re.sub(r'\s+', ' ', d).strip()
    if kind in ('constraint', 'policy', 'index', 'trigger', 'column', 'view'):
        d = d.replace('public.', '')
    if kind == 'grant' and d != '*':
        d = ', '.join(sorted(x.strip() for x in d.split(',')))
    return d


def compare(a, b, label_a, label_b, bodies_both_only):
    lines = []
    for kind in KINDS:
        ka = {n: d for (k, n), d in a.items() if k == kind}
        kb = {n: d for (k, n), d in b.items() if k == kind}
        if kind == 'body' and bodies_both_only:
            ka = {n: d for n, d in ka.items() if n in kb}
        if kind == 'default' and not kb:
            continue
        for n in sorted(set(ka) - set(kb)):
            lines.append(f'only in {label_a}: {kind} {n}')
        for n in sorted(set(kb) - set(ka)):
            lines.append(f'only in {label_b}: {kind} {n}')
        for n in sorted(set(ka) & set(kb)):
            if norm(kind, ka[n]) != norm(kind, kb[n]):
                lines.append(f'differs: {kind} {n}\n    {label_a}: {ka[n]}\n    {label_b}: {kb[n]}')
    return lines


def main(argv):
    if argv[:1] == ['--saved']:
        for (k, n), d in sorted(read_saved(argv[1]).items()):
            print(f'{k}\t{n}\t{d}')
        return 0
    if len(argv) != 2:
        print(__doc__)
        return 2
    a = read_dump(argv[0])
    saved = os.path.isdir(argv[1])
    b = read_saved(argv[1]) if saved else read_dump(argv[1])
    out = compare(a, b, 'fresh', 'production', saved)
    for l in out:
        print(l)
    counts = {k: sum(1 for (kk, _) in b if kk == k) for k in KINDS}
    print(f'BASELINE COMPARE: {len(out)} differences ' + ('(none)' if not out else '') +
          f' [production side: ' + ', '.join(f'{v} {k}' for k, v in counts.items() if v) + ']')
    return 1 if out else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
