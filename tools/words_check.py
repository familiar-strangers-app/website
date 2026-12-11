# House rules a machine can check, with no browser:
#   1. Words: every key is in en.json, ja.json and es-419.json, with the same {placeholders} in each, and every key
#      the code names outright exists.
#   2. Pop-ups: the browser's own prompt(), confirm() and alert() only go down. New flows use appDialog (lib.js).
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

# ---- 2. Pop-ups: a ratchet ----
# How many browser pop-ups each file may have. Convert one to appDialog, then lower its number here.
# A new file starts at 0. The number never goes up.
POPUPS = {'admin.js': 1, 'app.js': 13, 'boards.js': 5, 'claim.js': 1, 'notes.js': 1, 'wire.js': 1, 'wire_admin.js': 5,
          'wire_biz.js': 4, 'wire_editor.js': 2, 'wire_sender.js': 2}
CALL = re.compile(r'(?<![\w.$])(?:window\.)?(?:prompt|confirm|alert)\(')
for f in sorted(glob.glob('docs/app/*.js')):
    name = os.path.basename(f)
    n = len(CALL.findall(open(f, encoding='utf-8').read())); allowed = POPUPS.get(name, 0)
    if n > allowed: errors.append('%s has %d browser pop-ups (prompt, confirm, alert); %d allowed. Use appDialog from lib.js' % (name, n, allowed))
    elif n < allowed: errors.append('%s is down to %d browser pop-ups: lower its number in tools/words_check.py from %d' % (name, n, allowed))

for e in errors[:40]: print('FAIL', e)
if len(errors) > 40: print('… and %d more' % (len(errors) - 40))
print('errors: ' + ('[]' if not errors else '[%d]' % len(errors)))
