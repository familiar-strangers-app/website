"""No file the site serves names the outside services pages used to start from (review-fixes 18): esm.sh, unpkg.com,
fonts.googleapis.com or fonts.gstatic.com. The libraries and fonts are served from our own site instead: docs/app/vendor/
(the libraries, never edited by hand, so not read here), docs/fonts.css and docs/assets/fonts/.
No browser and no server, so it runs in `sh tools/check.sh quick`; tools/ownsite_check.py is the screen test that
blocks those hosts and opens the pages. Usage: python3 tools/ownsite_static_check.py. The last line is "errors: []"
on a pass."""
import os, re, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOSTS = re.compile(r'esm\.sh|unpkg\.com|fonts\.googleapis\.com|fonts\.gstatic\.com', re.I)
SKIP = os.path.join('docs', 'app', 'vendor')
BINARY = ('.png', '.jpg', '.jpeg', '.gif', '.webp', '.ico', '.woff', '.woff2', '.ttf', '.otf', '.pdf', '.mp4', '.zip')


def faults(root):
    out = []
    for d, dirs, files in os.walk(os.path.join(root, 'docs')):
        rel_d = os.path.relpath(d, root)
        dirs[:] = sorted(x for x in dirs if os.path.join(rel_d, x) != SKIP)
        for f in sorted(files):
            if f.lower().endswith(BINARY):
                continue
            rel = os.path.join(rel_d, f)
            try:
                text = open(os.path.join(root, rel), encoding='utf-8').read()
            except UnicodeDecodeError:
                continue
            for n, line in enumerate(text.splitlines(), 1):
                m = HOSTS.search(line)
                if m:
                    out.append(f'{rel}:{n}: names {m.group(0)}; serve it from our own site (docs/app/vendor/, docs/fonts.css)')
    return out


def run_cases():
    errs = []
    with tempfile.TemporaryDirectory() as d:
        os.makedirs(os.path.join(d, 'docs', 'app', 'vendor'))
        open(os.path.join(d, 'docs', 'app', 'vendor', 'lib.js'), 'w').write("// from https://esm.sh/x\n")
        open(os.path.join(d, 'docs', 'app', 'ok.js'), 'w').write("import x from './vendor/lib.js';\n")
        if faults(d):
            errs.append(f'case "the vendor folder is skipped": got {faults(d)}')
        open(os.path.join(d, 'docs', 'page.html'), 'w').write('<p>\n<link href="https://fonts.googleapis.com/css2">\n')
        got = faults(d)
        if len(got) != 1 or not got[0].startswith(os.path.join('docs', 'page.html') + ':2: names fonts.googleapis.com'):
            errs.append(f'case "a page naming Google Fonts fails": got {got}')
    return errs


def main():
    errs = run_cases()
    found = faults(ROOT)
    for e in errs + found:
        print('  ' + e)
    print(f'OWN SITE STATIC CHECK: {len(errs)} made-up cases wrong, {len(found)} lines naming an outside host')
    print('errors: []' if not errs and not found else f'errors: [{len(errs)} cases wrong, {len(found)} lines, listed above]')
    return 1 if errs or found else 0


if __name__ == '__main__':
    sys.exit(main())
