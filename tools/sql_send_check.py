"""tools/sql_send.py, no database: pieces join back to the file exactly, each is one insert of at most the piece size,
the md5 it prints is the file's own, a text holding the quote tag is refused, and the apply wrapper names that md5.
The clean-up, through the command line (run from another folder) and through drop_sql(): `drop <prefix> ...` prints one
`delete ... where starts_with(name, '<p>') [or ...] returning name, n;` for one prefix and for several; `drop` alone
prints the whole-schema drop under its comment line; and a prefix that is an empty string, `%`, holds a quote, is 2
characters, or is one bad prefix among good ones, is refused with a reason on stderr and nothing on stdout.
Ends 'errors: []'."""
import hashlib, os, re, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import sql_send

errors = []
def want(cond, what):
    if not cond: errors.append(what)

TOOL = os.path.join(ROOT, 'tools', 'sql_send.py')
PIECE = re.compile(r"^insert into zz_scratch\.blocks\(name,n,body\) values \('([a-z0-9_]+)',(\d+),\$zzc\$(.*)\$zzc\$\);$", re.S)

def bodies(folder, name):
    out = {}
    for fn in os.listdir(folder):
        m = PIECE.match(open(os.path.join(folder, fn), encoding='utf-8', newline='').read())
        want(m is not None, f'{fn} is not one insert')
        if m:
            want(m.group(1) == name and fn == f'{name}_{m.group(2)}.sql', f'{fn} names the wrong piece')
            out[int(m.group(2))] = m.group(3)
    return out

# 1. a text with quotes, dollar quotes, non-ASCII, CRLF and no final newline, longer than two pieces
text = ("-- it's a test: $f$ body $f$, café, 日本語\r\n" + "select 'x' as \"y\"; $wrap$ $$ \\ \n" * 2600 + "end")
want(len(text) > 2 * sql_send.SIZE, 'the sample is not longer than two pieces')
with tempfile.TemporaryDirectory() as d:
    src = os.path.join(d, 'sample.sql'); out = os.path.join(d, 'out')
    open(src, 'w', encoding='utf-8', newline='').write(text)
    r = subprocess.run([sys.executable, TOOL, 'pieces', 'zz_sample', src, out], capture_output=True, text=True)
    want(r.returncode == 0, 'pieces failed: ' + r.stderr[-200:])
    got = bodies(out, 'zz_sample')
    want(sorted(got) == list(range(1, len(got) + 1)) and len(got) >= 3, 'pieces are not numbered 1..n')
    want(''.join(got[n] for n in sorted(got)) == text, 'the pieces do not join back to the file')
    want(all(len(b) <= sql_send.SIZE for b in got.values()), 'a piece is over the size')
    digest = hashlib.md5(text.encode('utf-8')).hexdigest()
    want(r.stdout.strip() == f'zz_sample pieces={len(got)} chars={len(text)} md5={digest}', 'the printed line is wrong: ' + r.stdout.strip())
    # 2. the wrapper refuses another copy: it names this file's md5 and compares before it runs
    r = subprocess.run([sys.executable, TOOL, 'apply', 'zz_sample', src], capture_output=True, text=True)
    want(r.returncode == 0 and digest in r.stdout and 'is distinct from' in r.stdout
         and r.stdout.index('is distinct from') < r.stdout.index('execute q'), 'the apply wrapper does not check the md5 first')
    # 3. a text that holds the quote tag is refused, and nothing is written
    bad = os.path.join(d, 'bad.sql'); out2 = os.path.join(d, 'out2')
    open(bad, 'w', encoding='utf-8').write('select $zzc$ x $zzc$;')
    r = subprocess.run([sys.executable, TOOL, 'pieces', 'zz_bad', bad, out2], capture_output=True, text=True)
    want(r.returncode != 0 and not os.path.exists(out2), 'a text holding the quote tag was not refused')
    # 4. an empty file is one empty piece; a bad name is refused
    empty = os.path.join(d, 'empty.sql'); open(empty, 'w').write('')
    r = subprocess.run([sys.executable, TOOL, 'pieces', 'zz_empty', empty, os.path.join(d, 'out3')], capture_output=True, text=True)
    want(r.returncode == 0 and 'pieces=1 chars=0' in r.stdout, 'an empty file is not one empty piece')
    r = subprocess.run([sys.executable, TOOL, 'check', "x'; drop"], capture_output=True, text=True)
    want(r.returncode != 0, 'a name with a quote was accepted')

# 5. the SQL it prints: the runner raises its result again, the table is closed to members, check reads in order
run = sql_send.run_sql(['a1', 'b2'])
want("array['a1', 'b2']" in run and run.rstrip().endswith('end $r$;') and "raise exception '%', msg;" in run
     and 'exception when others' in run, 'the runner does not catch and raise the result again')
setup = sql_send.setup_sql()
want(setup.count('from public, anon, authenticated') == 2 and 'grant' not in setup.lower(), 'the scratch table is not closed to members')
want("string_agg(body, '' order by n)" in sql_send.check_sql(['a1']), 'check does not join the pieces in order')

# 6. clean-up: `drop <prefix> ...` prints one delete of the batch's own blocks; `drop` alone prints the whole-schema drop
#    under a comment line; a prefix that is empty, not a good name, or under 3 characters is refused with nothing printed
WHOLE = ("-- Removes every session's blocks: only for an empty or abandoned scratch schema."
         " One batch's own blocks: sql_send.py drop <prefix>.\n"
         "drop schema zz_scratch cascade;")
ONE = "delete from zz_scratch.blocks where starts_with(name, 'w45_') returning name, n;"
TWO = "delete from zz_scratch.blocks where starts_with(name, 'w45_') or starts_with(name, 'r45_') returning name, n;"

def drop_cli(*args):
    return subprocess.run([sys.executable, TOOL, 'drop', *args], capture_output=True, text=True, cwd=tempfile.gettempdir())

for args, want_out, what in [((), WHOLE, 'no prefix'), (('w45_',), ONE, 'one prefix'), (('w45_', 'r45_'), TWO, 'two prefixes')]:
    r = drop_cli(*args)
    want(r.returncode == 0 and r.stdout == want_out + '\n' and r.stderr == '', f'drop with {what} printed {r.stdout!r} {r.stderr!r}')
want(sql_send.drop_sql() == WHOLE, 'drop_sql() is not the commented whole-schema drop')
want(sql_send.drop_sql([]) == WHOLE, 'drop_sql([]) is not the commented whole-schema drop')
want(sql_send.drop_sql(['w45_']) == ONE, 'drop_sql with one prefix is wrong')
want(sql_send.drop_sql(['w45_', 'r45_']) == TWO, 'drop_sql with two prefixes is wrong')

for args, what, says in [(('',), 'an empty prefix', 'letters, digits'), (('%',), 'a % prefix', 'letters, digits'),
                         (("w45'x",), 'a prefix with a quote', 'letters, digits'), (('w4',), 'a 2-character prefix', '3 characters'),
                         (('w45_', 'r%'), 'one bad prefix among good ones', 'letters, digits'),
                         (('w45_', 'ab'), 'one short prefix among good ones', '3 characters')]:
    r = drop_cli(*args)
    want(r.returncode != 0 and r.stdout == '' and says in r.stderr, f'drop refused {what} wrongly: {r.returncode} {r.stdout!r} {r.stderr!r}')
r = drop_cli('w4')
want('`drop` with no prefix' in r.stderr,'the short-prefix refusal does not name the whole-schema form')
for bad in ([''], ['%'], ["w45'x"], ['w4'], ['w45_', 'r%']):
    try:
        sql_send.drop_sql(bad); want(False, f'drop_sql accepted {bad!r}')
    except SystemExit as e:
        want(e.code not in (None, 0), f'drop_sql refused {bad!r} with exit 0')

print('errors:', errors)
sys.exit(1 if errors else 0)
