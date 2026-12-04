-- Round 2, step 3: the activity log. Visits, the pages opened in them, and what members did.
-- Only Tim's admin stats read it (step 4). Raw rows are kept 13 months; monthly totals stay.
create table if not exists public.visits (
  id uuid primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  started_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  actions int not null default 0,
  device text check (device in ('phone', 'desktop')),
  locale text check (length(locale) <= 10)
);
create index if not exists visits_profile_started on public.visits (profile_id, started_at desc);
create index if not exists visits_started on public.visits (started_at);
alter table public.visits enable row level security;

create table if not exists public.activity (
  id bigint generated always as identity primary key,
  visit_id uuid not null references public.visits(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind ~ '^[a-z_]{2,40}$'),
  target text check (length(target) <= 80),
  page text check (length(page) <= 40),
  at timestamptz not null default now()
);
create index if not exists activity_visit on public.activity (visit_id);
create index if not exists activity_profile_at on public.activity (profile_id, at desc);
create index if not exists activity_kind_at on public.activity (kind, at);
alter table public.activity enable row level security;
-- No policies and no grants: members write only through log_activity, and nobody reads it directly.
revoke all on public.visits, public.activity from anon, authenticated;

create table if not exists public.activity_monthly (
  month date not null,
  kind text not null,
  events int not null,
  members int not null,
  primary key (month, kind)
);
alter table public.activity_monthly enable row level security;
revoke all on public.activity_monthly from anon, authenticated;

-- The app sends entries in batches of up to 50. Anything odd is dropped rather than failing the batch.
create or replace function public.log_activity(p_visit uuid, p_items jsonb, p_device text default null, p_locale text default null)
returns int language plpgsql security definer set search_path = ''
as $$
declare me uuid := (select auth.uid()); n int; acts int;
begin
  if me is null or p_visit is null or jsonb_typeof(p_items) <> 'array' then return 0; end if;
  if not exists (select 1 from public.profiles where id = me) then return 0; end if;
  with items as (
    select x->>'kind' as kind, left(x->>'target', 80) as target, left(x->>'page', 40) as page
    from jsonb_array_elements(p_items) with ordinality as e(x, i)
    where i <= 50 and jsonb_typeof(x) = 'object' and (x->>'kind') ~ '^[a-z_]{2,40}$')
  select count(*), count(*) filter (where kind not in ('open', 'view')) into n, acts from items;
  if n = 0 then return 0; end if;
  insert into public.visits (id, profile_id, actions, device, locale)
    values (p_visit, me, acts, case when p_device in ('phone', 'desktop') then p_device end, left(p_locale, 10))
  on conflict (id) do update set last_at = now(), actions = public.visits.actions + acts
    where public.visits.profile_id = me;
  if not exists (select 1 from public.visits where id = p_visit and profile_id = me) then return 0; end if;   -- someone else's visit id
  insert into public.activity (visit_id, profile_id, kind, target, page)
  select p_visit, me, x->>'kind', left(x->>'target', 80), left(x->>'page', 40)
  from jsonb_array_elements(p_items) with ordinality as e(x, i)
  where i <= 50 and jsonb_typeof(x) = 'object' and (x->>'kind') ~ '^[a-z_]{2,40}$';
  return n;
end $$;
revoke all on function public.log_activity(uuid, jsonb, text, text) from public, anon;
grant execute on function public.log_activity(uuid, jsonb, text, text) to authenticated;

-- Daily: refresh this month's and last month's totals, then drop raw rows older than 13 months.
create or replace function private.activity_rollup()
returns void language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.activity_monthly (month, kind, events, members)
  select date_trunc('month', a.at)::date, a.kind, count(*), count(distinct a.profile_id)
  from public.activity a where a.at >= date_trunc('month', now() - interval '1 month')
  group by 1, 2
  on conflict (month, kind) do update set events = excluded.events, members = excluded.members;
  insert into public.activity_monthly (month, kind, events, members)
  select date_trunc('month', v.started_at)::date, 'visit', count(*), count(distinct v.profile_id)
  from public.visits v where v.started_at >= date_trunc('month', now() - interval '1 month')
  group by 1
  on conflict (month, kind) do update set events = excluded.events, members = excluded.members;
  insert into public.activity_monthly (month, kind, events, members)
  select date_trunc('month', o.opened_at)::date, 'card_open', count(*), count(distinct c.profile_id)
  from public.card_opens o join public.cards c on c.id = o.card_id where o.opened_at >= date_trunc('month', now() - interval '1 month')
  group by 1
  on conflict (month, kind) do update set events = excluded.events, members = excluded.members;
  delete from public.activity where at < now() - interval '13 months';
  delete from public.visits where started_at < now() - interval '13 months';
  delete from public.card_opens where opened_at < now() - interval '13 months';
end $$;
revoke all on function private.activity_rollup() from public, anon, authenticated;
select cron.schedule('activity-rollup', '23 16 * * *', 'select private.activity_rollup()');
