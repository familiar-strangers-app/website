# House rules a machine can check, with no browser:
#   1. Words: every key is in en.json, ja.json and es-419.json, with the same {placeholders} in each, and every key
#      the code names outright exists.
#   2. Pop-ups: the browser's own prompt(), confirm() and alert() only go down. New flows use appDialog (lib.js).
#   3. CLAUDE.md stays short: it is loaded on every turn of every session, so it has a size limit (working-notes 15).
# Usage: python3 tools/words_check.py     The last line is `errors: []` when all is well.
import glob, json, os, re
os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
errors = []

# ---- 1. Words ----
LOCALES = ['en', 'ja', 'es-419']
def flat(d, p=''):
    out = {}
    for k, v in d.items():
        if isinstance(v, dict): out.update(flat(v, p + k + '.'))
        else: out[p + k] = v
    return out
words = {}
for n in LOCALES:
    words[n] = {k: v for k, v in flat(json.load(open('docs/app/i18n/%s.json' % n, encoding='utf-8'))).items() if not k.startswith('_meta')}
en = words['en']
holes = lambda s: sorted(set(re.findall(r'\{(\w+)\}', s))) if isinstance(s, str) else []
for n in LOCALES[1:]:
    for k in en:
        if k not in words[n]: errors.append('%s.json has no "%s"' % (n, k))
        elif holes(en[k]) != holes(words[n][k]): errors.append('%s.json "%s": placeholders %s, English has %s' % (n, k, holes(words[n][k]), holes(en[k])))
    for k in words[n]:
        if k not in en: errors.append('%s.json has "%s", which English does not' % (n, k))

# Keys the code names outright. A key built from parts ('boards.kind_' + kind) ends in "_" here and is skipped.
KEY = r"""['"]([a-z0-9_]+(?:\.[A-Za-z0-9_]+)+)['"]"""
used = {}
for f in sorted(glob.glob('docs/app/*.js') + glob.glob('docs/app/*.html')):
    src = open(f, encoding='utf-8').read()
    for pat in (r'\bt\(\s*' + KEY + r'\s*[,)]', r'\bi18n\w*:\s*' + KEY + r'\s*[,}]', r'data-i18n[a-z-]*=' + KEY):
        for k in re.findall(pat, src): used.setdefault(k, f)
for k, f in sorted(used.items()):
    if k.endswith('_'): continue
    if not any(x in en for x in (k, k + '_one', k + '_other')): errors.append('%s uses "%s", which en.json does not have' % (f, k))

# The "Couldn't connect" words built into i18n.js (ticket 38), for when a language file can't be loaded: each one exactly
# as its file has it, in every language.
m = re.search(r'const BUILT_IN = (\{.*?\n\});', open('docs/app/i18n.js', encoding='utf-8').read(), re.S)
built = json.loads(m.group(1)) if m else None
if not built: errors.append('i18n.js: no BUILT_IN words found')
else:
    if sorted(built) != sorted(LOCALES): errors.append('i18n.js BUILT_IN has %s, want %s' % (sorted(built), sorted(LOCALES)))
    for n, ws in built.items():
        if sorted(ws) != ['app.load_failed', 'common.try_again']: errors.append('i18n.js BUILT_IN %s has %s' % (n, sorted(ws)))
        for k, v in ws.items():
            if n in words and words[n].get(k) != v: errors.append('i18n.js BUILT_IN %s "%s" is %r; %s.json has %r' % (n, k, v, n, words[n].get(k)))

# ---- 2. Pop-ups: a ratchet ----
# How many browser pop-ups each file may have. Convert one to appDialog, then lower its number here.
# A new file starts at 0. The number never goes up.
POPUPS = {'admin.js': 1, 'app.js': 9, 'boards.js': 5, 'claim.js': 1, 'notes.js': 1, 'wire.js': 1, 'wire_admin.js': 5,
          'wire_biz.js': 4, 'wire_editor.js': 2, 'wire_sender.js': 2}
CALL = re.compile(r'(?<![\w.$])(?:window\.)?(?:prompt|confirm|alert)\(')
for f in sorted(glob.glob('docs/app/*.js')):
    name = os.path.basename(f)
    n = len(CALL.findall(open(f, encoding='utf-8').read())); allowed = POPUPS.get(name, 0)
    if n > allowed: errors.append('%s has %d browser pop-ups (prompt, confirm, alert); %d allowed. Use appDialog from lib.js' % (name, n, allowed))
    elif n < allowed: errors.append('%s is down to %d browser pop-ups: lower its number in tools/words_check.py from %d' % (name, n, allowed))

# ---- 3. CLAUDE.md's size ----
# Set just above the file's size on 20 Dec 2026 (14,460 bytes). A new rule may need the limit raised by its own
# length; the story behind a rule never does. Raised 26 Dec 2026 from 14,600 for new-look 57's four rule lines
# (links open a page that helps, a scan asks, an email on a card, "Find me by email"): the file is then 15,163 bytes.
# Lowered 2 Jan 2027 from 15,200 (working-notes 32): procedures and lists moved to supabase/MIGRATIONS.md and
# supabase/built.md, each behind a pointer; rules 1 and 4 and the builders' go-ahead kept every word. The file is then
# 11,876 bytes.
CLAUDE_MD_LIMIT = 12000
def claude_md_error(size, limit=CLAUDE_MD_LIMIT):
    if size <= limit: return None
    return ('CLAUDE.md is %d bytes; the limit is %d. A rule keeps its sentence, who said it, the date and a few words '
            'of why. The story behind it (which pull request, what it cost) goes in supabase/MIGRATIONS.md, '
            '"Why each rule is there"' % (size, limit))
if claude_md_error(CLAUDE_MD_LIMIT) or not claude_md_error(CLAUDE_MD_LIMIT + 1) \
        or 'Why each rule is there' not in claude_md_error(CLAUDE_MD_LIMIT + 1):
    errors.append("the CLAUDE.md size test doesn't fail one byte over its limit, or doesn't say where a story goes")
e = claude_md_error(os.path.getsize('CLAUDE.md'))
if e: errors.append(e)
if '## Why each rule is there' not in open('supabase/MIGRATIONS.md', encoding='utf-8').read():
    errors.append('supabase/MIGRATIONS.md has no section "Why each rule is there", which CLAUDE.md points at')

for e in errors[:40]: print('FAIL', e)
if len(errors) > 40: print('… and %d more' % (len(errors) - 40))
print('errors: ' + ('[]' if not errors else '[%d]' % len(errors)))
