-- Round 2, step 4b: the help center. Articles are written in Obsidian and synced in by tools/help_sync.py.
-- One row per article per language. Members read them all; anyone can read the public ones (Getting started, Privacy).
create table if not exists public.help_articles (
  slug text not null check (slug ~ '^[a-z0-9-]{2,80}$'),
  locale text not null check (locale in ('en', 'ja', 'es-419')),
  title text not null check (length(title) <= 200),
  section text not null check (section ~ '^[a-z_]{2,40}$'),
  position int not null default 0,
  body_md text not null check (length(body_md) <= 60000),
  try_href text check (try_href ~ '^#/[A-Za-z0-9/_-]*$'),
  try_label text check (length(try_label) <= 80),
  public boolean not null default false,
  draft boolean not null default false,          -- machine-translated, waiting for a translator
  updated_at timestamptz not null default now(),
  primary key (slug, locale)
);
alter table public.help_articles enable row level security;
revoke all on public.help_articles from anon, authenticated;
grant select (slug, locale, title, section, position, body_md, try_href, try_label, public, draft, updated_at) on public.help_articles to anon, authenticated;
drop policy if exists "members read help" on public.help_articles;
create policy "members read help" on public.help_articles for select to authenticated using (true);
drop policy if exists "anyone reads public help" on public.help_articles;
create policy "anyone reads public help" on public.help_articles for select to anon using (public);

-- Reads by people who aren't signed in: counted per article per day, with no name or address
create table if not exists public.help_anon_reads (
  slug text not null, day date not null default current_date, n int not null default 0,
  primary key (slug, day)
);
alter table public.help_anon_reads enable row level security;
revoke all on public.help_anon_reads from anon, authenticated;
create or replace function public.help_anon_read(p_slug text)
returns void language sql security definer set search_path = ''
as $$
  insert into public.help_anon_reads (slug, day, n)
  select p_slug, current_date, 1 where exists (select 1 from public.help_articles where slug = p_slug and public)
  on conflict (slug, day) do update set n = public.help_anon_reads.n + 1
$$;
revoke all on function public.help_anon_read(text) from public;
grant execute on function public.help_anon_read(text) to anon, authenticated;

-- Help searches that found nothing: the words only, no name, counted per day, so Tim can see what's missing
create table if not exists public.help_missed_searches (
  q text not null check (length(q) between 1 and 60), day date not null default current_date, n int not null default 0,
  primary key (q, day)
);
alter table public.help_missed_searches enable row level security;
revoke all on public.help_missed_searches from anon, authenticated;
create or replace function public.help_missed(p_q text)
returns void language sql security definer set search_path = ''
as $$
  insert into public.help_missed_searches (q, day, n)
  select lower(left(btrim(p_q), 60)), current_date, 1 where length(btrim(coalesce(p_q, ''))) >= 2
  on conflict (q, day) do update set n = public.help_missed_searches.n + 1
$$;
revoke all on function public.help_missed(text) from public;
grant execute on function public.help_missed(text) to anon, authenticated;
