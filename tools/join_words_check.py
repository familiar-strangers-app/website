"""The website's join page doesn't carry the longer second tick box line yet (new-look 03a). The drawing's line, "… from
Familiar Strangers and the people and businesses I'm linked to", can only go live once Tim says the app is open to people
(26 Dec), so this fails while docs/join.html or docs/join.js holds those words, with a straight or a curly apostrophe,
over a line break, with a tag inside, or with the apostrophe written as code (&rsquo;, \\u2019, \\').
When Tim opens the app, the change that puts the line in takes this check out.
No browser and no server, so it runs in `sh tools/check.sh quick`. Tries its own samples first.
Usage: python3 tools/join_words_check.py. The last line is "errors: []" on a pass."""
import html, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FILES = ('docs/join.html', 'docs/join.js')
HELD = "and the people and businesses i'm linked to"


def carries(text):
    text = html.unescape(re.sub(r'<[^<>]*>', '', text))
    text = re.sub(r'\\u2019|\\?[\u2019\']', "'", text)
    return HELD in ' '.join(text.split()).lower()


def run_cases():
    line = 'Send me event invites, news and promotions from Familiar Strangers and the people and businesses I%sm linked to.'
    cases = [
        ('a straight apostrophe', '<span>' + line % "'" + '</span>', True),
        ('a curly apostrophe', '<span>' + line % '\u2019' + '</span>', True),
        ('&rsquo;', line % '&rsquo;', True),
        ('&#39;', line % '&#39;', True),
        ('a script string, \\u2019', "x = '" + line % '\\u2019' + "';", True),
        ("a script string, \\'", "x = '" + line % "\\'" + "';", True),
        ('over a line break', (line % '\u2019').replace('people and', 'people\n  and'), True),
        ('a tag inside', (line % '\u2019').replace('businesses', '<b>businesses</b>'), True),
        ("today's line", '<span>Send me event invites, news and promotions from Familiar Strangers.</span>', False),
    ]
    return [f'case "{name}": wanted {want}' for name, text, want in cases if carries(text) != want]


def main():
    errs = run_cases()
    for f in FILES:
        try:
            text = open(os.path.join(ROOT, f), encoding='utf-8').read()
        except OSError as e:
            errs.append(f"{f}: couldn't be read ({e.strerror})"); continue
        if carries(text):
            errs.append(f'{f}: carries the longer second tick box line, held until Tim says the app is open')
    print('errors:', errs)
    return 1 if errs else 0


if __name__ == '__main__':
    sys.exit(main())
