"""Sync the help center from Tim's Obsidian vault into the database.

Usage: python3 tools/help_sync.py "<path to Support center folder>" > /tmp/help.sql
Then run the printed SQL with execute_sql. English pages sit in the folder itself; translations
sit in ja/ and es-419/ with the same file names. A translation with `status: draft` in its
frontmatter is shown with a "draft translation" note. Wiki links stay as they are: the app turns
[[Page#Heading|text]] into a link to that article.
"""
import os, re, sys, json

# file name, section, order, Try it link, Try it words (en, ja, es-419), readable without signing in
ARTICLES = [
    ('Getting started', 'start', 1, '#/profile', ('Open your profile', 'プロフィールを開く', 'Abrir tu perfil'), True),
    ('How it all fits together', 'start', 2, None, None, False),
    ('Your card', 'meeting', 1, '#/card', ('Show your card', 'カードを見せる', 'Mostrar tu tarjeta'), False),
    ('Connecting, following and introductions', 'meeting', 2, '#/contacts', ('Open your contacts', 'コンタクトを開く', 'Abrir tus contactos'), False),
    ('Contacts, members and non-members', 'meeting', 3, '#/contacts', ('Open your contacts', 'コンタクトを開く', 'Abrir tus contactos'), False),
    ('Notes and how you met', 'meeting', 4, '#/contacts', ('Open your contacts', 'コンタクトを開く', 'Abrir tus contactos'), False),
    ('Your network and search', 'meeting', 5, '#/network', ('Open your network', 'ネットワークを開く', 'Abrir tu red'), False),
    ('Events and your event log', 'events', 1, '#/events', ('Open events', 'イベントを開く', 'Abrir eventos'), False),
    ('RSVPs, series and regulars', 'events', 2, '#/events', ('Open events', 'イベントを開く', 'Abrir eventos'), False),
    ('Running events', 'events', 3, '#/contacts/businesses', ('Open businesses', 'ビジネスを開く', 'Abrir negocios'), False),
    ('Your profile', 'you', 1, '#/profile/edit', ('Edit your profile', 'プロフィールを編集', 'Editar tu perfil'), False),
    ('Settings and your account', 'you', 2, '#/settings', ('Open Settings', '設定を開く', 'Abrir Ajustes'), False),
    ('Businesses and offices', 'you', 3, '#/contacts/businesses', ('Open businesses', 'ビジネスを開く', 'Abrir negocios'), False),
    ('Privacy, who sees what', 'trust', 1, '#/settings', ('Open Settings', '設定を開く', 'Abrir Ajustes'), True),
    ('Troubleshooting and questions', 'trust', 2, None, None, False),
]
LOCALES = [('en', ''), ('ja', 'ja'), ('es-419', 'es-419')]

def slug(name):   # the same rule as helpSlug() in the app
    return re.sub(r'-+', '-', re.sub(r'[^a-z0-9]+', '-', name.lower())).strip('-')

def parse(path):
    s = open(path, encoding='utf-8').read()
    fm = {}
    m = re.match(r'^---\n(.*?)\n---\n', s, re.S)
    if m:
        for line in m.group(1).splitlines():
            if ':' in line:
                k, v = line.split(':', 1); fm[k.strip()] = v.strip()
        s = s[m.end():]
    s = re.sub(r'```mermaid.*?```\n?', '', s, flags=re.S)   # diagrams don't show in the app yet
    t = re.search(r'^# (.+)$', s, re.M)
    title = t.group(1).strip() if t else None
    if t: s = s[:t.start()] + s[t.end():]
    return title, s.strip() + '\n', fm

def q(v):
    if v is None: return 'null'
    if isinstance(v, bool): return 'true' if v else 'false'
    if isinstance(v, int): return str(v)
    return "'" + str(v).replace("'", "''") + "'"

root = sys.argv[1]
rows, missing = [], []
for name, section, pos, href, labels, public in ARTICLES:
    for i, (loc, sub) in enumerate(LOCALES):
        path = os.path.join(root, sub, name + '.md')
        if not os.path.exists(path):
            missing.append(f'{loc}/{name}'); continue
        title, body, fm = parse(path)
        rows.append('(' + ', '.join(q(x) for x in [slug(name), loc, title or name, section, pos, body, href,
                    labels[i] if labels else None, public, 'draft' in fm.get('status', '')]) + ')')
print('-- help_sync: %d rows%s' % (len(rows), ('; missing ' + ', '.join(missing)) if missing else ''))
print('insert into public.help_articles (slug, locale, title, section, position, body_md, try_href, try_label, public, draft) values')
print(',\n'.join(rows))
print("""on conflict (slug, locale) do update set title = excluded.title, section = excluded.section, position = excluded.position,
  body_md = excluded.body_md, try_href = excluded.try_href, try_label = excluded.try_label, public = excluded.public, draft = excluded.draft,
  updated_at = case when public.help_articles.body_md is distinct from excluded.body_md or public.help_articles.title is distinct from excluded.title
                    then now() else public.help_articles.updated_at end;""")
