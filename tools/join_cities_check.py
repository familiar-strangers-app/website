"""The join form's cities are the database's main cities (new-look 65b): the names and country codes in docs/join.html
(#city-list) are the same 125 as the `values` list that marks cities main in
supabase/migrations/20261226191221_cities_main.sql. The page lists them A to Z, ignoring capitals and accents, and no
two names are the same once those are ignored. A sign-up links to a main city by its exact name, so a name spelled
another way would save unlinked.
No browser and no server, so it runs in `sh tools/check.sh quick`. Tries its own samples first.
Usage: python3 tools/join_cities_check.py. The last line is "errors: []" on a pass."""
import os, re, sys, unicodedata
from html.parser import HTMLParser

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAGE = 'docs/join.html'
SEED = 'supabase/migrations/20261226191221_cities_main.sql'
COUNT = 125


def fold(s):
    return ''.join(c for c in unicodedata.normalize('NFD', s) if not unicodedata.combining(c)).lower().strip()


def seed_pairs(sql):
    m = re.search(r'from \(values(.*?)\) v\(name, country_code,', sql, re.S)
    return [(n.replace("''", "'"), c) for n, c in re.findall(r"\(\s*'((?:[^']|'')+)',\s*'([A-Z]{2})',\s*'[NR]'", m.group(1))] if m else []


class Lines(HTMLParser):
    """The (name, code) of each <li> inside #city-list, in the page's order"""
    def __init__(self):
        super().__init__(); self.inside = False; self.code = None; self.name = ''; self.pairs = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == 'ul' and a.get('id') == 'city-list': self.inside = True
        elif tag == 'li' and self.inside: self.code, self.name = a.get('data-cc') or '', ''

    def handle_data(self, data):
        if self.code is not None: self.name += data

    def handle_endtag(self, tag):
        if tag == 'li' and self.code is not None:
            self.pairs.append((self.name.strip(), self.code)); self.code = None
        elif tag == 'ul': self.inside = False


def page_pairs(text):
    p = Lines(); p.feed(text); p.close()
    return p.pairs


def faults(page, seed, count):
    out = []
    for what, pairs in ((PAGE, page), (SEED, seed)):
        if len(pairs) != count: out.append(f'{what}: {len(pairs)} cities, not {count}')
    out += [f'{PAGE}: no {n} ({c}), which the database has as a main city' for n, c in sorted(set(seed) - set(page))]
    out += [f'{PAGE}: {n} ({c}) is not a main city in the database' for n, c in sorted(set(page) - set(seed))]
    for (a, _), (b, _) in zip(page, page[1:]):
        if fold(a) > fold(b): out.append(f'{PAGE}: {b} comes after {a}, not A to Z')
    seen = {}
    for n, _ in page:
        if fold(n) in seen: out.append(f'{PAGE}: {seen[fold(n)]} and {n} are the same name')
        seen[fold(n)] = n
    return out


def run_cases():
    sql = "from (values\n ('Lima', 'PE', 'N', 1, null), ('Bogotá', 'CO', 'R', 2, 'x'),\n ('Bologna', 'IT', 'R', 3, 'y')\n ) v(name, country_code, osm_type)"
    ok = [('Bogotá', 'CO'), ('Bologna', 'IT'), ('Lima', 'PE')]
    ul = lambda pairs: '<ul><li>No</li></ul><ul id="city-list">' + ''.join(f'<li data-cc="{c}">{n}</li>\n' for n, c in pairs) + '</ul><li>No</li>'
    cases = [('the same', ok, 0), ('a changed code', [ok[0], ('Bologna', 'ES'), ok[2]], 2), ('a missing city', ok[:2], 2),
             ('a swapped order', [ok[1], ok[0], ok[2]], 1), ('an accent dropped', [('Bogota', 'CO')] + ok[1:], 2),
             ('the same name twice', [ok[0], ('Bogota', 'CO')] + ok[1:], 3)]
    out = []
    for name, pairs, want in cases:
        got = faults(page_pairs(ul(pairs)), seed_pairs(sql), 3)
        if len(got) != want: out.append(f'case "{name}": wanted {want} faults, got {got}')
    return out


def main():
    read = lambda f: open(os.path.join(ROOT, f), encoding='utf-8').read()
    errs = run_cases() + faults(page_pairs(read(PAGE)), seed_pairs(read(SEED)), COUNT)
    print('errors:', errs)
    return 1 if errs else 0


if __name__ == '__main__':
    sys.exit(main())
