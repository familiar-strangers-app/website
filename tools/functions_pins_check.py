"""Every outside import in the edge functions carries one exact version (ticket 41, review-fixes): each `npm:`, `jsr:`
or `https:` module specifier in supabase/functions/**/*.ts names an exact x.y.z, and @supabase/supabase-js has one
version throughout (npm and jsr alike). So a deploy bundles the library the repo names, not whatever `@2` means that
day. The check also runs itself on a copy of the functions with one import set back to `@2`, and must see that fail.
Reads files only. Ends 'errors: []'."""
import os, re, shutil, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FUNCTIONS = os.path.join(ROOT, 'supabase', 'functions')

errors = []
def want(cond, what):
    if not cond: errors.append(what)

# A module specifier: any string starting npm: or jsr: (those are only ever specifiers), and an https: string where
# it is imported (from '…', import '…', import('…'), import.meta.resolve('…')). Other https: strings are addresses.
STR = r'''['"]([^'"\n]+)['"]'''
REGISTRY = re.compile(r'''['"]((?:npm|jsr):[^'"\n]+)['"]''')
IMPORTED = re.compile(r'(?:\bfrom\s*|\bimport\s*\(?\s*|\bimport\.meta\.resolve\(\s*)' + STR)
# npm:/jsr: then a name (scoped or not), then @x.y.z exactly, then nothing or a /path
EXACT = re.compile(r'(?:npm|jsr):((?:@[a-z0-9._-]+/)?[a-z0-9._-]+)@(\d+\.\d+\.\d+)(?:/[^\s]*)?')
HTTPS_EXACT = re.compile(r'https://[^\s]*@\d+\.\d+\.\d+(?:[/?#][^\s]*)?')


def specifiers(root):
    """(file relative to root, specifier) for every outside module specifier under root."""
    out = []
    for dirpath, _, names in os.walk(root):
        for n in sorted(names):
            if not n.endswith('.ts'):
                continue
            p = os.path.join(dirpath, n)
            with open(p, encoding='utf-8') as f:
                text = f.read()
            found = set(m.group(1) for m in REGISTRY.finditer(text))
            found |= set(m.group(1) for m in IMPORTED.finditer(text) if m.group(1).startswith('https:'))
            out += [(os.path.relpath(p, root), s) for s in sorted(found)]
    return sorted(out)


def problems(root):
    """What is wrong under root, one line each; [] when every specifier is exact and supabase-js has one version."""
    bad, versions = [], {}
    for rel, s in specifiers(root):
        if s.startswith('https:'):
            if not HTTPS_EXACT.fullmatch(s):
                bad.append(f'{rel}: {s} has no exact x.y.z version')
            continue
        m = EXACT.fullmatch(s)
        if not m:
            bad.append(f'{rel}: {s} has no exact x.y.z version')
            continue
        if m.group(1) == '@supabase/supabase-js':
            versions.setdefault(m.group(2), []).append(rel)
    if len(versions) > 1:
        bad.append(f'@supabase/supabase-js has more than one version: {sorted(versions)}')
    return bad


found = specifiers(FUNCTIONS)
want(len(found) >= 12, f'the specifiers were found (supabase-js in eleven functions, magick-wasm, functions-js): {found}')
want(any(s.startswith('jsr:') for _, s in found) and any(s.startswith('npm:') for _, s in found), 'both registries seen')
now = problems(FUNCTIONS)
want(not now, f'every outside import is pinned: {now}')

# the check fails on a copy with `@2`, and on a copy with two supabase-js versions
with tempfile.TemporaryDirectory() as t:
    copy = os.path.join(t, 'functions')
    shutil.copytree(FUNCTIONS, copy)
    p = os.path.join(copy, 'emails', 'index.ts')
    with open(p, encoding='utf-8') as f:
        text = f.read()
    with open(p, 'w', encoding='utf-8') as f:
        f.write(re.sub(r"npm:@supabase/supabase-js@[0-9.]+", 'npm:@supabase/supabase-js@2', text))
    got = problems(copy)
    want(any('emails/index.ts' in g and '@2' in g for g in got), f'a copy with @2 fails: {got}')
    with open(p, 'w', encoding='utf-8') as f:
        f.write(re.sub(r"npm:@supabase/supabase-js@[0-9.]+", 'npm:@supabase/supabase-js@2.0.1', text))
    got = problems(copy)
    want(any('more than one version' in g for g in got), f'a copy with two supabase-js versions fails: {got}')
    with open(p, 'w', encoding='utf-8') as f:
        f.write(text + "\nimport x from 'https://esm.sh/thing';\nconst y = await import('jsr:@std/path');\n"
                       "const site = 'https://familiarstrangers.org';\n")
    got = problems(copy)
    want(any('esm.sh/thing' in g for g in got) and any('jsr:@std/path' in g for g in got)
         and not any('familiarstrangers.org' in g for g in got), f'an unpinned https: or jsr: import fails, an address does not: {got}')

print('errors:', errors)
sys.exit(1 if errors else 0)
