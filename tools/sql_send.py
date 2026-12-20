"""Sends a long SQL file to a Supabase project through execute_sql, exactly, and proves it arrived unchanged.

Why: a migration or a built test block is often too long to send in one call, and a copy typed out again can differ by
one character. So the text goes into a scratch table in pieces, is checked there by md5 against the file, and is then
run from the table. A migration is applied by a small wrapper that refuses to run a copy whose md5 differs.

  python3 tools/sql_send.py setup                       SQL that makes the scratch table (once per project)
  python3 tools/sql_send.py pieces <name> <file> <dir>  writes <dir>/<name>_<n>.sql, one insert each; prints pieces, chars, md5
  python3 tools/sql_send.py check <name> [<name> ...]   SQL that reports pieces, chars and md5 of what is loaded
  python3 tools/sql_send.py run <name> [<name> ...]     SQL that runs loaded blocks in order and returns the result line
  python3 tools/sql_send.py apply <name> <file>         the wrapper to give apply_migration: runs the loaded copy of <file>
  python3 tools/sql_send.py drop <prefix> [<prefix> ...] SQL that deletes the blocks whose names start with a prefix
                                                        (one batch's own; 3 characters at least) and returns what went
  python3 tools/sql_send.py drop                        SQL that drops the whole scratch schema, every session's blocks
                                                        (only for an empty or abandoned schema)

What is stored are blocks: rows in the shared table zz_scratch.blocks (one row per piece, under the block's name),
which every session loads into.
Order of work: setup; pieces; send each piece file with execute_sql, character for character; check, and compare with
what `pieces` printed; then run (a rolled-back test) or apply (a migration, with apply_migration). A piece that does
not match is loaded again under a new name, never deleted: loads are inserts only, since a `delete` can raise a
confirmation that stalls an unattended run. Always load from the branch you are testing: a block left in the table
from an earlier build is stale, and its result says nothing about the files now. When the batch is settled it removes
only its own blocks, by prefix (`drop <prefix>`), on staging and on production; on production the block of the latest
smoke test stays, since it is run again (supabase/MIGRATIONS.md, "Sending long SQL"). The whole-schema `drop` is for an
empty or abandoned schema only.

The text is sent as it is, so the md5 is the file's own (`md5 -q <file>`). The scratch schema is closed to anon and
authenticated. `run` is for blocks that roll themselves back by raising (`raise exception 'TEST …'`); it catches the
raise and raises it again as its own message, so nothing a block did is kept.

On staging, `tools/staging_send.py` does the setup, pieces and check steps from the Mac over HTTPS (15 Dec, ticket 54),
so a block's text never passes through an agent; only `run` is still sent with execute_sql. Production keeps the steps
above, with Tim's yes. setup_sql() is also the text the staging helper makes the table with: after changing it, run
`python3 tools/staging_send.py --helper-sql` into supabase/seed/staging_helper.sql and the seed (staging_send_check.py
fails until both match).
"""
import hashlib, os, sys

SCHEMA = 'zz_scratch'
TABLE = SCHEMA + '.blocks'
SIZE = 38000          # characters per piece: small enough to send in one call without shortening
TAG = '$zzc$'         # the dollar-quote around each piece; a file that contains it is refused


def md5(text):
    return hashlib.md5(text.encode('utf-8')).hexdigest()


def good_name(name):
    if not name or not all(c.isalnum() or c == '_' for c in name):
        sys.exit(f'{name!r}: a name is letters, digits and _ only')
    return name


def split(text, size=SIZE):
    """The text in pieces of at most `size` characters; joined in order they are the text again."""
    return [text[i:i + size] for i in range(0, len(text), size)] or ['']


def piece_sql(name, n, body):
    return f"insert into {TABLE}(name,n,body) values ('{name}',{n},{TAG}{body}{TAG});"


def pieces(name, text):
    """[(n, insert statement)] for the text, refused if the text holds the quote tag."""
    good_name(name)
    if TAG in text:
        sys.exit(f'{name}: the text contains {TAG}, so it cannot be quoted with it')
    return [(i + 1, piece_sql(name, i + 1, body)) for i, body in enumerate(split(text))]


def setup_sql():
    return (f"create schema if not exists {SCHEMA};\n"
            f"revoke all on schema {SCHEMA} from public, anon, authenticated;\n"
            f"create table if not exists {TABLE}(name text not null, n integer not null, body text not null, primary key (name, n));\n"
            f"revoke all on {TABLE} from public, anon, authenticated;")


def check_sql(names):
    quoted = ', '.join(f"'{good_name(n)}'" for n in names)
    return (f"select name, count(*) as pieces, sum(length(body)) as chars, md5(string_agg(body, '' order by n)) as md5\n"
            f"from {TABLE} where name in ({quoted}) group by name order by name;")


def run_sql(names):
    quoted = ', '.join(f"'{good_name(n)}'" for n in names)
    return (f"do $r$ declare q text; nm text; msg text; begin\n"
            f"begin\n"
            f"  foreach nm in array array[{quoted}] loop\n"
            f"    select string_agg(body, '' order by n) into q from {TABLE} where name = nm;\n"
            f"    if q is null then raise exception 'TEST ok=0 problems=block % is not loaded', nm; end if;\n"
            f"    execute q;\n"
            f"  end loop;\n"
            f"  raise exception 'TEST ok=0 problems=the blocks ended without a result line';\n"
            f"exception when others then msg := left(sqlerrm, 3000); end;\n"
            f"raise exception '%', msg;\n"
            f"end $r$;")


def apply_sql(name, path, text):
    good_name(name)
    digest = md5(text)
    return (f"-- Runs {path} from its md5-checked copy ({digest}).\n"
            f"do $w$ declare q text; begin\n"
            f"  select string_agg(body, '' order by n) into q from {TABLE} where name = '{name}';\n"
            f"  if md5(q) is distinct from '{digest}' then raise exception '{name}: the loaded copy does not match the file'; end if;\n"
            f"  execute q;\n"
            f"end $w$;")


MIN_PREFIX = 3        # a shorter prefix is too short to be one batch's own


def drop_sql(prefixes=()):
    """With prefixes: one delete of the blocks whose names start with any of them. With none: the whole-schema drop,
    under a line saying it removes every session's blocks. A bad or short prefix refuses the whole call."""
    if not prefixes:
        return ("-- Removes every session's blocks: only for an empty or abandoned scratch schema."
                " One batch's own blocks: sql_send.py drop <prefix>.\n"
                f"drop schema {SCHEMA} cascade;")
    for p in prefixes:
        good_name(p)
        if len(p) < MIN_PREFIX:
            sys.exit(f'{p!r}: a prefix is at least {MIN_PREFIX} characters, too short otherwise to be one batch\'s own;'
                     f' the whole-schema form is `drop` with no prefix')
    match = ' or '.join(f"starts_with(name, '{p}')" for p in prefixes)
    return f"delete from {TABLE} where {match} returning name, n;"


def read(path):
    with open(path, encoding='utf-8', newline='') as f:
        return f.read()


def main(argv):
    if len(argv) < 2 or argv[1] in ('-h', '--help'):
        print(__doc__); return 0
    cmd, args = argv[1], argv[2:]
    if cmd == 'setup' and not args:
        print(setup_sql())
    elif cmd == 'drop':
        print(drop_sql(args))
    elif cmd == 'check' and args:
        print(check_sql(args))
    elif cmd == 'run' and args:
        print(run_sql(args))
    elif cmd == 'apply' and len(args) == 2:
        print(apply_sql(args[0], args[1], read(args[1])))
    elif cmd == 'pieces' and len(args) == 3:
        name, path, out = args
        text = read(path)
        made = pieces(name, text)
        os.makedirs(out, exist_ok=True)
        for n, sql in made:
            with open(os.path.join(out, f'{name}_{n}.sql'), 'w', encoding='utf-8', newline='') as f:
                f.write(sql)
        print(f'{name} pieces={len(made)} chars={len(text)} md5={md5(text)}')
    else:
        print(__doc__); return 2
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
