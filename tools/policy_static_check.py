"""Each page says where scripts may come from (review-fixes 37), read from the files: every .html file under docs/ has
its content security policy as a <meta http-equiv="Content-Security-Policy"> tag, once, before its first script or
stylesheet; no inline <script> (every script has a src) and no on...= handler attribute; and its script-src holds
'self' and nothing else, except the app's own page (docs/app/index.html), which may also load the sign-in captcha
from https://challenges.cloudflare.com. It also asks for object-src 'none' and base-uri, which every page has.
No browser and no server, so it runs in `sh tools/check.sh quick`; tools/policy_check.py is the screen test that opens
every page and sees nothing blocked that a page needs, and everything blocked that it doesn't.
Usage: python3 tools/policy_static_check.py. The last line is "errors: []" on a pass."""
import os, sys, tempfile
from html.parser import HTMLParser

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT_SRC = {os.path.join('docs', 'app', 'index.html'): ["'self'", 'https://challenges.cloudflare.com']}


class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.policies, self.first_load, self.inline, self.handlers, self.n = [], None, [], [], 0

    def handle_starttag(self, tag, attrs):
        self.n += 1
        a = {k.lower(): (v or '') for k, v in attrs}
        line = self.getpos()[0]
        if tag == 'meta' and a.get('http-equiv', '').lower() == 'content-security-policy':
            self.policies.append((self.n, line, a.get('content', '')))
        loads = tag in ('script', 'style') or (tag == 'link' and 'stylesheet' in a.get('rel', '').lower().split())
        if loads and self.first_load is None:
            self.first_load = (self.n, line, tag)
        if tag == 'script' and not a.get('src'):
            self.inline.append(line)
        for k in a:
            if k.startswith('on'):
                self.handlers.append(f'{line}: {tag} {k}=')

    handle_startendtag = handle_starttag


def directives(content):
    out = {}
    for part in content.split(';'):
        bits = part.split()
        if bits: out.setdefault(bits[0].lower(), bits[1:])
    return out


def faults(root):
    out = []
    for d, dirs, files in os.walk(os.path.join(root, 'docs')):
        dirs.sort()
        for f in sorted(files):
            if not f.lower().endswith(('.html', '.htm')): continue
            rel = os.path.relpath(os.path.join(d, f), root)
            pg = Page(); pg.feed(open(os.path.join(root, rel), encoding='utf-8').read()); pg.close()
            if len(pg.policies) != 1:
                out.append(f'{rel}: has {len(pg.policies)} policy tags; it needs exactly one'); continue
            n, line, content = pg.policies[0]
            if pg.first_load and pg.first_load[0] < n:
                out.append(f'{rel}:{line}: the policy comes after the first {pg.first_load[2]} (line {pg.first_load[1]}); put it first in <head>')
            for l in pg.inline:
                out.append(f'{rel}:{l}: an inline <script>; move it into a file and load it with <script src>')
            for h in pg.handlers:
                out.append(f'{rel}:{h} is an inline handler; use addEventListener in a script file')
            ds = directives(content)
            want = SCRIPT_SRC.get(rel, ["'self'"])
            if ds.get('script-src') != want:
                out.append(f'{rel}:{line}: script-src is {ds.get("script-src")}; it must be exactly {want}')
            if ds.get('object-src') != ["'none'"]:
                out.append(f"{rel}:{line}: object-src must be 'none'")
            if 'base-uri' not in ds or 'default-src' not in ds:
                out.append(f'{rel}:{line}: default-src and base-uri must be set')
    return out


def run_cases():
    errs = []
    ok = ("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'self'; script-src 'self'; object-src 'none'; "
          "base-uri 'self'\">")
    cases = [
        ('a good page', f'<head><meta charset="utf-8">{ok}<link rel="stylesheet" href="a.css"><script src="a.js"></script></head>', 0),
        ('no policy', '<head><script src="a.js"></script></head>', 1),
        ('the policy after a stylesheet', f'<head><link rel="stylesheet" href="a.css">{ok}</head>', 1),
        ('an inline script', f'<head>{ok}</head><body><script>x()</script></body>', 1),
        ('an inline handler', f'<head>{ok}</head><body><button onclick="x()">b</button><img src=a ONERROR=x></body>', 2),
        ('unsafe-inline in script-src', ok.replace("script-src 'self'", "script-src 'self' 'unsafe-inline'"), 1),
        ('another host in script-src', ok.replace("script-src 'self'", "script-src 'self' https://esm.sh"), 1),
        ('the captcha host on a page that is not the app', ok.replace("script-src 'self'", "script-src 'self' https://challenges.cloudflare.com"), 1),
        ('two policies', ok + ok, 1),
    ]
    with tempfile.TemporaryDirectory() as d:
        os.makedirs(os.path.join(d, 'docs'))
        for name, html, want in cases:
            open(os.path.join(d, 'docs', 'page.html'), 'w').write(html)
            got = faults(d)
            if len(got) != want:
                errs.append(f'case "{name}": wanted {want} faults, got {got}')
        os.makedirs(os.path.join(d, 'docs', 'app'))
        os.remove(os.path.join(d, 'docs', 'page.html'))
        open(os.path.join(d, 'docs', 'app', 'index.html'), 'w').write(ok.replace("script-src 'self'", "script-src 'self' https://challenges.cloudflare.com"))
        if faults(d):
            errs.append(f'case "the captcha host on the app\'s page": got {faults(d)}')
    return errs


def main():
    errs = run_cases()
    found = faults(ROOT)
    for e in errs + found:
        print('  ' + e)
    print(f'POLICY STATIC CHECK: {len(errs)} made-up cases wrong, {len(found)} faults in the pages')
    print('errors: []' if not errs and not found else f'errors: [{len(errs)} cases wrong, {len(found)} faults, listed above]')
    return 1 if errs or found else 0


if __name__ == '__main__':
    sys.exit(main())
