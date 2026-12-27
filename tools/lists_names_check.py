"""Checks, without a database, that "group" isn't used for lists (the feature once called Groups) anywhere the
files can show it (lists-rename 04). The word is kept free for the new Groups feature.

  python3 tools/lists_names_check.py               the cases, then the files
  python3 tools/lists_names_check.py --self-test   the cases only

Every "group" (any case, inside any word) in these places fails, unless an entry in ALLOW covers it:
  - docs/ (the app, the website, the three language files: keys and values)
  - tools/ (the screen tests, the stub, the smoke test, the rolled-back tests)
  - supabase/functions/, supabase/seed/, supabase/app.md
  - supabase/migrations/: every file dated after the contract (the migration named CONTRACT) is read in full. The
    contract and everything before it are history and aren't read (until the contract is in the folder, the expand,
    EXPAND, is the last file that's history). The live catalog is asserted by the contract's rolled-back test.
  - the names of those files and folders.
ALLOW is one entry per line: (path pattern, regex, reason). The path pattern is fnmatch's (its * crosses folders);
the regex (case ignored) must match a stretch of the line that holds the whole "group"; None stands for the whole file,
used only where a pattern can't do it. An entry that covers nothing fails, so the list can't go stale.
The new Groups feature (App/Tickets/groups) adds its own entries when it's built.
Runs its own cases first, then the files. The last line is "errors: []" on a pass.
"""
import fnmatch, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SELF = 'tools/lists_names_check.py'
CONTRACT = 'lists_old_names_gone'
EXPAND = 'lists_names_added'
WORD = re.compile('group', re.I)
SKIP_DIRS = {'__pycache__', 'node_modules'}
TEXT = ('.js', '.mjs', '.ts', '.py', '.sh', '.sql', '.json', '.html', '.css', '.md', '.txt', '.webmanifest', '.svg', '')

ALLOW = [
    # not this feature, anywhere
    ('*', r'\bgroup\s+by\b', "SQL's group by"),
    ('*.py', r'\.group\(', "Python's regex match groups"),
    ('*', r'\bdup_group_id\b', 'wire_promos.dup_group_id: duplicate promos, not lists'),
    ('tools/rollback_tests/wire2_test.py', r"it's grouped with the first as a duplicate", 'duplicate promos, not lists'),
    ('supabase/migrations/*_admin_stats_help_once.sql', r'worked out by joins and grouping', "a comment on SQL's grouping, in a file kept byte for byte as applied"),
    ('*', r'\d{14}_groups_2a_grants_message_source\b', 'an applied migration, by its file name'),
    ('*', r'groups_all_kinds', 'the applied migration groups_all_kinds and its rolled-back test, paired by name (build.py finds one by the other)'),
    ('docs/*', r'\boptgroup\b', 'HTML <optgroup>'),
    ('docs/*', r'''role[:=]\s*['"](radio)?group['"]''', 'ARIA role group / radiogroup'),
    ('*', r'\bnavgroup\b', "the menu's section headings (CSS class)"),
    ('*', r'\bresultgroup\b', "search results by kind (CSS class)"),
    ('docs/style.css', r'\.topic-group\b', "the website's help-topic headings"),
    ('docs/index.html', r'\bgroup events\b|another group\b', "the website's mingling tips, prose"),
    # help topics, the menu, search, sponsors: not this feature
    ('*', r'\btopicgroup\.', 'help-topic groupings (i18n keys topicgroup.*)'),
    ('docs/app/lib.js', r"\{ group: '", 'help-topic groupings (TOPICS[].group)'),
    ('docs/app/app.js', r"'topicgroup\.' \+ g\.group\b", 'help-topic groupings (TOPICS[].group)'),
    ('docs/app/app.js', r'results grouped by kind|const groups = SEARCH_KINDS|\(groups\.length\) return results\.replaceChildren\(\.\.\.groups\)', 'search results by kind'),
    ('docs/app/media.js', r"const group = kind =>|\bgroup\('(sponsor|collaborator)'\)", 'sponsors and collaborators, by kind'),
    ('tools/search_check.py', r'grouped by kind|groups for people, boards and notes', 'search results by kind'),
    ('tools/feedback_check.py', r'Group chat would be nice', 'sample feedback text'),
    # the "hear from" filter's groups (types, genres, territories): not this feature
    ('docs/app/app.js', r"saveList = async \(group, list\)|'p_' \+ group\b|cur\[group\]|'wire_filters', group\)|\bgroupEl\b|\(group, choices, label\)|'hear\.f_' \+ group\b|\{ group: t\('hear\.f_'|group === 'types'|saveList\(group,", 'the "hear from" filter\'s groups'),
    ('docs/app/i18n/*.json', r'"hear\.f_add": "[^"]*\{group\}', 'the "hear from" filter\'s {group} placeholder'),
    ('docs/app/i18n/en.json', r'"hear\.filters_hint": "[^"]*that group', 'the "hear from" filter\'s groups, prose'),
    ('tools/hearfrom_check.py', r'saves only its group\b', 'the "hear from" filter\'s groups'),
    # kept on purpose: a member's saved state, and the old addresses
    ('docs/app/app.js', r"prefsId: 'groups?'", "each device's saved column choices are kept under the tables' old ids (renaming would lose them)"),
    ('docs/app/app.js', r"\bkey: 'groups'|column's key stays `groups`", "the column's key, named in members' saved column choices (my_table_prefs): renaming would lose them"),
    ('tools/*_check.py', r"\bdt-c-groups\b|column's key stays `?groups\b", "the column's class follows its kept key 'groups'"),
    ('docs/app/app.js', r"path: '(contacts/)?groups?(/[^']*)?'", 'the old addresses keep landing on the list addresses, forever'),
    ('*', r"#/(contacts/)?groups?\b[^\s'\"\])]*", 'the old addresses keep landing on the list addresses, forever'),
    # kept on purpose: i18n placeholder names (no member reads them; renaming would change every language's value)
    ('docs/app/i18n/*.json', r'"(wirebiz\.list_is|wirebiz\.goes_to|wedit\.via_address)": "[^"]*\{group\}', 'the {group} placeholder names a list in its text; values are unchanged in this ticket'),
    ('docs/app/wire_biz.js', r"t\('wirebiz\.list_is', \{ group: ", 'passes the {group} placeholder'),
    ('docs/app/wire_editor.js', r"t\('wedit\.via_address', \{ group: |t\('wirebiz\.list_is', \{ group: ", 'passes the {group} placeholder'),
    # the new Groups feature: what a plan allows, and the word for starting one (new-look 81)
    ('supabase/migrations/*_plans_store.sql', r"'groups?'", "the plans' limit on groups, and starting a group"),
    ('tools/rollback_tests/plans_store_checks.sql', r"'groups?'", "the plans' limit on groups, and starting a group"),
    ('tools/stub-supabase.js', r"'board', 'group', 'team_invite'", 'starting a group, one of the words may_start knows'),
    ('tools/smoke.py', r"'board', 'group', 'team_invite'", 'starting a group, one of the words may_start knows'),
    ('supabase/app.md', r"`groups?`", "the plans' limit on groups, and starting a group"),
    # history: names that were real when written, and the tools that read them
    ('tools/baseline_names.txt', None, "the database's names on 11 Dec (the baseline), never edited"),
    ('tools/date_migrations.py', r"'groups(_2a_grants_message_source|_2b_consent_hear_from)?': '\d{14}'", 'applied migrations, by name'),
    ('tools/table_grants_check.py', r'\bgroups_2a\b', 'the applied migration groups_2a, by name'),
    ('tools/rollback_tests/lists_names_added_checks.sql', None, "the expand's test compares every old name with its new one (skipped once they're gone)"),
    ('tools/rollback_tests/lists_old_names_gone_checks.sql', None, "the contract's test asserts every old name is gone, so it names them"),
    ('tools/lists_contract_words_check.py', None, "replays the contract's word check on the files before it, so it names the old words"),
    ('tools/event_reads_check.py', r"with \"group\" in its name again under \"list\"|'group' in k\[0\]|replace\('group', 'list'\)", "follows the contract's renames through the old files"),
    # not ours: libraries saved from npm, never edited by hand (review-fixes 18)
    ('docs/app/vendor/leaflet-*/leaflet.js', None, "Leaflet's own code (its layer groups), a library saved from npm, never edited by hand"),
]


def migration_scope(names):
    """names: the migrations folder's .sql file names. Returns those read in full: every file after the contract (or,
    until it's there, after the expand)."""
    names = sorted(names)
    cut = [n for n in names if n[:-4].endswith('_' + CONTRACT)] or [n for n in names if n[:-4].endswith('_' + EXPAND)]
    if not cut:
        return names
    return [n for n in names if n > cut[-1]]


def files_in_scope(root):
    """Repo-relative paths of every file the check reads."""
    out = []
    for top in ('docs', 'tools', 'supabase/functions', 'supabase/seed'):
        for d, dirs, fs in os.walk(os.path.join(root, top)):
            dirs[:] = sorted(x for x in dirs if x not in SKIP_DIRS and not x.startswith('.'))
            for f in sorted(fs):
                if f.startswith('.') or os.path.splitext(f)[1].lower() not in TEXT:
                    continue
                out.append(os.path.relpath(os.path.join(d, f), root).replace(os.sep, '/'))
    if os.path.exists(os.path.join(root, 'supabase/app.md')):
        out.append('supabase/app.md')
    mig = os.path.join(root, 'supabase/migrations')
    out += ['supabase/migrations/' + n for n in migration_scope(n for n in os.listdir(mig) if n.endswith('.sql'))]
    return [p for p in out if p != SELF]


def scan(files, allow=ALLOW):
    """files: [(path, text)]. Returns (hits, used): hits are 'path:line: text'; used is the set of ALLOW indexes that
    covered something. The path itself is read as line 0."""
    hits, used = [], set()
    for path, text in files:
        rules = [(i, r) for i, (pat, r, _) in enumerate(allow) if fnmatch.fnmatch(path, pat)]
        whole = [i for i, r in rules if r is None]
        lines = [(0, path)] + list(enumerate(text.split('\n'), 1))
        for n, line in lines:
            found = [m.start() for m in WORD.finditer(line)]
            if not found:
                continue
            if whole:
                used.add(whole[0])
                continue
            # every match at every start, overlapping ones too (one branch of an alternation can't hide another)
            spans = [(i, m.start(1), m.end(1)) for i, r in rules for m in re.finditer('(?=(' + r + '))', line, re.I)]
            for at in found:
                cover = [i for i, s, e in spans if s <= at and at + 5 <= e]
                if cover:
                    used.add(cover[0])
                else:
                    hits.append(f'{path}:{n}: {line.strip()[:160]}')
                    break
    return hits, used


# (what, [(path, text)], hits expected)
CASES = [
    ('a planted group_save call', [('docs/app/app.js', "await sb.rpc('group_save', { p_id: id });")], 1),
    ('a planted groups. i18n key', [('docs/app/i18n/ja.json', '  "groups.title": "リスト",')], 1),
    ('a planted p_group argument', [('docs/app/wire_editor.js', 'const r = await sb.rpc(fn, { p_event: e, p_group: g });')], 1),
    ('a planted old value', [('docs/app/wire_sender.js', "r.via === 'group' ? 1 : 2")], 1),
    ('a planted old key in the stub', [('tools/stub-supabase.js', 'row.groups = lists;')], 1),
    ('a planted old table in a seed', [('supabase/seed/staging.sql', 'insert into public.groups (id) values (1);')], 1),
    ('a file named for groups', [('tools/groupsave_check.py', 'print(1)')], 1),
    ('an allowed word next to a planted one, same line', [('docs/app/app.js', "h('div', { role: 'group' }, my_groups)")], 1),
    ('the allowed: ARIA, optgroup, routes, topics, group by, regex groups', [
        ('docs/app/app.js', "h('div', { class: 'seg', role: 'radiogroup' }); h('optgroup', {})"),
        ('docs/app/app.js', "{ path: 'contacts/groups/:owner/:id?', view: p => location.replace(p.id ? '#/contacts/list/' + p.id : '#/contacts/lists') },"),
        ('docs/app/app.js', "t('hear.f_add', { group: t('hear.f_' + group) })"),
        ('docs/app/i18n/en.json', '  "topicgroup.events": "Events and community",'),
        ('docs/app/i18n/es-419.json', ' "wirebiz.list_is": "Lista: {group}",'),
        ('tools/routes_check.py', "    '#/contacts/groups/of/' + BIZ: ['#/contacts/lists/of/' + BIZ],"),
        ('tools/smoke.py', "n = int(m.group(1))"),
        ('supabase/migrations/20270101000000_x.sql', 'select kind, count(*) from activity group by kind;'),
        ('docs/app/app.js', "id: 'lists', user: me.id, prefsId: 'groups',"),
        ('tools/baseline_names.txt', 'table\tpublic.groups'),
    ], 0),
]

# (what, migration file names, the ones read in full)
MIG_CASES = [
    ('before the contract: everything after the expand',
     ['20261201_a.sql', '20261218055719_lists_names_added.sql', '20261220_b.sql'], ['20261220_b.sql']),
    ('the contract and everything before it are history',
     ['20261201_a.sql', '20261218055719_lists_names_added.sql', '20261219_lists_old_names_gone.sql', '20261230_c.sql'],
     ['20261230_c.sql']),
    ('nothing after the contract: nothing read', ['20261218055719_lists_names_added.sql', '20261219_lists_old_names_gone.sql'], []),
]


def run_cases():
    errs = []
    for what, files, want in CASES:
        hits, _ = scan(files)
        if len(hits) != want:
            errs.append(f'case "{what}": {len(hits)} hits, wanted {want}: {hits}')
    for what, names, want in MIG_CASES:
        got = migration_scope(names)
        if got != want:
            errs.append(f'case "{what}": read {got}, wanted {want}')
    return errs


def main(argv):
    errs = run_cases()
    total = len(CASES) + len(MIG_CASES)
    print(f'{total - len(errs)} of {total} cases right')
    problems = []
    if '--self-test' not in argv:
        paths = files_in_scope(ROOT)
        files = []
        for p in paths:
            try:
                with open(os.path.join(ROOT, p), encoding='utf-8') as f:
                    files.append((p, f.read()))
            except UnicodeDecodeError:
                continue
        hits, used = scan(files)
        problems += [f'"group" used outside the allow-list: {h}' for h in hits]
        for i, (pat, r, why) in enumerate(ALLOW):
            if i not in used:
                problems.append(f'allow-list entry covers nothing, take it off: ({pat!r}, {r!r}) {why}')
        print(f'{len(files)} files read')
    for e in errs + problems:
        print('  ' + e)
    if errs or problems:
        print(f'errors: [{len(errs)} cases wrong, {len(problems)} names problems, listed above]')
        return 1
    print('errors: []')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
