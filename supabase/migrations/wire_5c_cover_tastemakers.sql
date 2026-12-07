-- News wire W5c (7 Dec 2026): Admin → This week's cover, with its reminders, and Admin → Taste makers.
-- Plan: vault `App/News wire build plan.md` ("Design answers to build to", W5) and the canvas artboards 20 (cover)
-- and the taste makers board.
--
-- * This week's cover is the promo shown big at the top of Everything. Weeks run on Auckland time: the cover for the
--   issue out on Monday M is picked from open promos published in the 7 days before M, and shows from M 00:00
--   Auckland until the next one. Tim (any admin) picks it, with an optional line under it.
-- * Reminders go to every admin, in Updates and by email: Saturday 10 am Auckland, and Sunday 6 pm if nothing is
--   picked yet. If nothing is picked by Sunday 11:59 pm, the promo most people were into goes up, marked automatic.
--   A pg_cron job (`wire-cover`, every 15 minutes, plain SQL) does both. The emails go through the `emails`
--   edge function's queue (wire_cover_reminders_due / _sent / _retry).
-- * Members see the cover only if the promo reaches them anyway (wire_route, mutes respected); it counts as reach.
-- * Taste makers: per member over 30 or 90 days, reach, reacted and Say more notes, with a "not tagged yet" filter
--   (members without the taste maker role) and the existing roles. Admins only, totals from one function, with sort,
--   direction and paging as parameters so the later analytics round only changes screens. Roles stay internal.
-- All tables: RLS on, no grants, functions only.

create table if not exists public.wire_covers (
  week date primary key check (extract(isodow from week) = 1),
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  line text check (line is null or char_length(line) between 1 and 200),
  automatic boolean not null default false,
  picked_by uuid references public.profiles(id) on delete set null,
  picked_at timestamptz not null default now()
);
create index if not exists wire_covers_promo_idx on public.wire_covers (promo_id);
create index if not exists wire_covers_picked_by_idx on public.wire_covers (picked_by);
alter table public.wire_covers enable row level security;

create table if not exists public.wire_cover_reminders (
  week date not null,
  kind text not null check (kind in ('saturday', 'sunday')),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  email_due_at timestamptz default now(),
  email_sent_at timestamptz,
  email_id text,
  primary key (week, kind, profile_id)
);
create index if not exists wire_cover_reminders_profile_idx on public.wire_cover_reminders (profile_id);
create index if not exists wire_cover_reminders_due_idx on public.wire_cover_reminders (email_due_at) where email_sent_at is null;
alter table public.wire_cover_reminders enable row level security;

-- Updates gets a new kind: the reminder to pick the cover (admins only)
alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind = any (array['board_mention', 'board_reply', 'board_answer',
  'board_request', 'board_approved', 'board_invite', 'board_report', 'business_mention', 'business_claim', 'wire_cover_due']));

-- The Monday (Auckland) of the week a moment falls in. The cover for that Monday is the one showing.
create or replace function private.wire_cover_week(p_at timestamptz) returns date
language sql stable set search_path = '' as $$
  select date_trunc('week', p_at at time zone 'Pacific/Auckland')::date;
$$;
-- Midnight at the start of a day, Auckland time
create or replace function private.wire_akl(p_day date) returns timestamptz
language sql stable set search_path = '' as $$
  select p_day::timestamp at time zone 'Pacific/Auckland';
$$;

-- What can be the cover for Monday p_week: open, live promos published in the 7 days before it, one per duplicate
-- group (the earliest). into_it counts every Into it so far.
create or replace function private.wire_cover_candidates(p_week date)
returns table (promo_id uuid, published_at timestamptz, into_it bigint, newcomer boolean)
language sql stable security definer set search_path = '' as $$
  select x.id, x.published_at, x.into_it, x.newcomer from (
    select distinct on (coalesce(p.dup_group_id, p.id)) p.id, p.published_at,
      (select count(*) from public.wire_reactions r where r.promo_id = p.id and r.reaction = 'into_it') as into_it,
      (p.business_id is not null and (select count(*) from public.wire_promos q where q.business_id = p.business_id
        and q.state in ('published', 'unclaimed') and q.published_at <= p.published_at) <= 5) as newcomer
    from public.wire_promos p
    where p.state in ('published', 'unclaimed') and p.audience = 'open' and p.taken_down_at is null
      and p.published_at >= private.wire_akl(p_week - 7) and p.published_at < private.wire_akl(p_week)
    order by coalesce(p.dup_group_id, p.id), p.published_at) x;
$$;

-- The one that goes up if nobody picks: most into it, then the earlier one
create or replace function private.wire_cover_auto(p_week date) returns uuid
language sql stable security definer set search_path = '' as $$
  select promo_id from private.wire_cover_candidates(p_week) order by into_it desc, published_at limit 1;
$$;

-- Every 15 minutes (pg_cron `wire-cover`): the automatic pick once a week starts without one, and the two reminders.
-- p_at is only for the rolled-back test.
create or replace function private.wire_cover_tick(p_at timestamptz default now()) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cur date := private.wire_cover_week(p_at); nxt date := cur + 7; auto uuid; rk text; n int := 0; picked boolean := false;
begin
  if not exists (select 1 from public.wire_covers where week = cur) then
    auto := private.wire_cover_auto(cur);
    if auto is not null then
      insert into public.wire_covers (week, promo_id, automatic, picked_at) values (cur, auto, true, p_at) on conflict do nothing;
      insert into public.wire_audit (actor, action, target_kind, target_id, detail) values (null, 'cover_auto', 'promo', auto, jsonb_build_object('week', cur));
      picked := true;
    end if;
  end if;
  if not exists (select 1 from public.wire_covers where week = nxt) then
    rk := case when p_at >= private.wire_akl(nxt - 1) + interval '18 hours' then 'sunday'
                 when p_at >= private.wire_akl(nxt - 2) + interval '10 hours' then 'saturday' end;
    -- Saturday's is skipped once Sunday's is due, so a late start never sends both at once
    if rk is not null and not exists (select 1 from public.wire_cover_reminders r where r.week = nxt and r.kind = 'sunday') then
      with sent as (
        insert into public.wire_cover_reminders (week, kind, profile_id, created_at, email_due_at)
        select nxt, rk, a.user_id, p_at, p_at from private.admins a join public.profiles pr on pr.id = a.user_id
        where pr.deleting_at is null
          and not exists (select 1 from public.wire_cover_reminders r where r.week = nxt and r.kind = rk and r.profile_id = a.user_id)
        on conflict do nothing returning profile_id)
      insert into public.notifications (profile_id, kind, created_at) select profile_id, 'wire_cover_due', p_at from sent;
      get diagnostics n = row_count;
    end if;
  end if;
  return jsonb_build_object('week', cur, 'auto', picked, 'reminded', n);
end $$;

-- A promo as the cover page lists it
create or replace function private.wire_cover_item(p_promo uuid, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.wire_card(p_promo, p_viewer) || jsonb_build_object(
    'into_it', (select count(*) from public.wire_reactions r where r.promo_id = p_promo and r.reaction = 'into_it'),
    'unclaimed', (select p.business_id is null from public.wire_promos p where p.id = p_promo));
$$;
create or replace function private.wire_cover_row(p_week date, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('week', c.week, 'line', c.line, 'automatic', c.automatic, 'picked_at', c.picked_at,
    'picked_by', private.person_name(c.picked_by), 'promo', private.wire_cover_item(c.promo_id, p_viewer))
  from public.wire_covers c where c.week = p_week;
$$;

-- Admin → This week's cover. p_sort: into_it (most into it first), newest, newcomers. p_q: find another promo by
-- title, among open, live promos from the last 90 days.
create or replace function public.admin_wire_cover(p_sort text default 'into_it', p_q text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); cur date := private.wire_cover_week(now()); nxt date := cur + 7;
  srt text := case when p_sort in ('into_it', 'newest', 'newcomers') then p_sort else 'into_it' end; q text := nullif(trim(p_q), '');
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'week', nxt,
    'deadline', private.wire_akl(nxt),
    'current', private.wire_cover_row(cur, uid),
    'next', private.wire_cover_row(nxt, uid),
    'auto_id', private.wire_cover_auto(nxt),
    'candidates', coalesce((select jsonb_agg(private.wire_cover_item(c.promo_id, uid) order by
        case when srt = 'newest' then null else c.into_it end desc nulls last, c.published_at desc)
      from (select * from private.wire_cover_candidates(nxt) where srt <> 'newcomers' or newcomer limit 60) c), '[]'::jsonb),
    'results', case when q is null then null else coalesce((select jsonb_agg(private.wire_cover_item(p.id, uid) order by p.published_at desc)
      from (select p.id, p.published_at from public.wire_promos p
            where p.state in ('published', 'unclaimed') and p.audience = 'open' and p.taken_down_at is null
              and p.published_at > now() - interval '90 days' and p.title ilike '%' || replace(replace(replace(left(q, 80), '\', '\\'), '%', '\%'), '_', '\_') || '%'
            order by p.published_at desc limit 20) p), '[]'::jsonb) end);
end $$;

-- Sets (or changes) the cover for this week or next. Any open, live promo can be picked; the line is optional.
create or replace function public.admin_wire_cover_set(p_week date, p_promo uuid, p_line text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); cur date := private.wire_cover_week(now()); ln text := nullif(trim(p_line), '');
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_week is null or p_week not in (cur, cur + 7) then raise exception 'bad week'; end if;
  if ln is not null and char_length(ln) > 200 then raise exception 'bad line'; end if;
  if not exists (select 1 from public.wire_promos where id = p_promo and state in ('published', 'unclaimed') and audience = 'open' and taken_down_at is null) then
    raise exception 'bad promo';
  end if;
  insert into public.wire_covers (week, promo_id, line, automatic, picked_by, picked_at) values (p_week, p_promo, ln, false, uid, now())
  on conflict (week) do update set promo_id = excluded.promo_id, line = excluded.line, automatic = false, picked_by = uid, picked_at = now();
  perform private.wire_audit('cover_set', 'promo', p_promo, jsonb_build_object('week', p_week, 'line', ln is not null));
  return private.wire_cover_row(p_week, uid);
end $$;

-- Past covers, newest first, 20 at a time
create or replace function public.admin_wire_covers_past(p_before date default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return coalesce((select jsonb_agg(private.wire_cover_row(c.week, uid) order by c.week desc)
    from (select week from public.wire_covers where week <= private.wire_cover_week(now()) and (p_before is null or week < p_before)
          order by week desc limit 20) c), '[]'::jsonb);
end $$;

-- Everything's cover for a member: this week's pick, only if it reaches them anyway (and they haven't muted it).
create or replace function public.wire_cover_now()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record; rt record;
begin
  if uid is null then raise exception 'not signed in'; end if;
  select w.week, w.promo_id, w.line into c from public.wire_covers w join public.wire_promos p on p.id = w.promo_id
  where w.week = private.wire_cover_week(now()) and p.state in ('published', 'unclaimed') and p.audience = 'open' and p.taken_down_at is null;
  if c.promo_id is null then return null; end if;
  select * into rt from private.wire_route(c.promo_id, uid);
  if rt.via is null or private.wire_muted(c.promo_id, uid) then return null; end if;
  perform private.wire_reached(c.promo_id, uid, rt.via, rt.via_ref, 'feed');
  return jsonb_build_object('week', c.week, 'line', c.line, 'promo', private.wire_card(c.promo_id, uid));
end $$;

-- The reminder emails, for the emails function (service role). Claimed before sending; put back if Resend refuses.
-- Skipped once the cover is picked, or after two days.
create or replace function public.wire_cover_reminders_due(lim integer default 20)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare out jsonb := '[]'::jsonb; r record;
begin
  update public.wire_cover_reminders m set email_sent_at = now(), email_id = 'not-needed'
  where m.email_sent_at is null and exists (select 1 from public.wire_covers c where c.week = m.week);
  for r in select m.week, m.kind, m.profile_id, u.email, p.first_name from public.wire_cover_reminders m
           join public.profiles p on p.id = m.profile_id join auth.users u on u.id = m.profile_id
           where m.email_sent_at is null and m.email_due_at <= now() and m.created_at > now() - interval '2 days'
           order by m.created_at limit least(greatest(coalesce(lim, 20), 1), 50) for update of m skip locked loop
    update public.wire_cover_reminders set email_due_at = now() + interval '10 minutes'
    where week = r.week and kind = r.kind and profile_id = r.profile_id;
    out := out || jsonb_build_array(jsonb_build_object('week', r.week, 'kind', r.kind, 'profile_id', r.profile_id,
      'email', r.email, 'first_name', r.first_name, 'deadline', private.wire_akl(r.week)));
  end loop;
  return out;
end $$;
create or replace function public.wire_cover_reminder_sent(p_week date, p_kind text, p_profile uuid, p_resend_id text)
returns void language sql security definer set search_path = '' as $$
  update public.wire_cover_reminders set email_sent_at = now(), email_id = left(p_resend_id, 100)
  where week = p_week and kind = p_kind and profile_id = p_profile;
$$;
create or replace function public.wire_cover_reminder_retry(p_week date, p_kind text, p_profile uuid)
returns void language sql security definer set search_path = '' as $$
  update public.wire_cover_reminders set email_due_at = now() + interval '15 minutes'
  where week = p_week and kind = p_kind and profile_id = p_profile and email_sent_at is null;
$$;

-- Admin → Taste makers. p_days: 30 or 90 (anything from 1 to 365 works). p_filter: untagged (no taste maker role),
-- taste_makers, all. p_sort: reach, reacted, notes, rate, name; p_dir: asc or desc. Only members with something in
-- the window. Notes count Say more notes that weren't hidden. top: the three tags seen most on promos they were into.
create or replace function public.admin_taste_makers(p_days integer default 90, p_filter text default 'untagged', p_sort text default 'reach',
  p_dir text default 'desc', p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 90), 1), 365));
  flt text := case when p_filter in ('untagged', 'taste_makers', 'all') then p_filter else 'untagged' end;
  srt text := case when p_sort in ('reach', 'reacted', 'notes', 'rate', 'name') then p_sort else 'reach' end;
  dsc boolean := coalesce(p_dir, 'desc') <> 'asc';
  lim int := least(greatest(coalesce(p_limit, 50), 1), 200); off int := greatest(coalesce(p_offset, 0), 0);
  res jsonb;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  with act as (
    select profile_id, sum(reach)::int reach, sum(reacted)::int reacted, sum(into_it)::int into_it, sum(notes)::int notes from (
      select profile_id, count(*) reach, 0 reacted, 0 into_it, 0 notes from public.wire_reach where first_shown_at >= since group by 1
      union all select profile_id, 0, count(*), count(*) filter (where reaction = 'into_it'), 0 from public.wire_reactions where at >= since group by 1
      union all select profile_id, 0, 0, 0, count(*) from public.wire_notes where at >= since and hidden_at is null group by 1) z
    group by profile_id),
  ranked as (
    select p.id, p.handle, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, p.roles as line, p.avatar_path,
      a.reach, a.reacted, a.into_it, a.notes,
      case when a.reach > 0 then round(100.0 * least(a.reacted, a.reach) / a.reach)::int end as rate,
      exists (select 1 from public.member_roles m where m.profile_id = p.id and m.role = 'taste_maker') as tm
    from act a join public.profiles p on p.id = a.profile_id where p.deleting_at is null),
  pick as (
    select * from ranked where flt = 'all' or (flt = 'taste_makers') = tm
    order by
      case when dsc and srt = 'reach' then reach end desc nulls last, case when not dsc and srt = 'reach' then reach end asc nulls last,
      case when dsc and srt = 'reacted' then reacted end desc nulls last, case when not dsc and srt = 'reacted' then reacted end asc nulls last,
      case when dsc and srt = 'notes' then notes end desc nulls last, case when not dsc and srt = 'notes' then notes end asc nulls last,
      case when dsc and srt = 'rate' then rate end desc nulls last, case when not dsc and srt = 'rate' then rate end asc nulls last,
      case when dsc and srt = 'name' then lower(name) end desc, case when not dsc and srt = 'name' then lower(name) end asc,
      reach desc, lower(name)
    limit lim offset off)
  select jsonb_build_object(
    'total', (select count(*) from ranked where flt = 'all' or (flt = 'taste_makers') = tm),
    'untagged', (select count(*) from ranked where not tm),
    'taste_makers', (select count(*) from public.member_roles m join public.profiles p on p.id = m.profile_id where m.role = 'taste_maker' and p.deleting_at is null),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'handle', k.handle, 'name', k.name, 'line', k.line, 'avatar_path', k.avatar_path,
        'reach', k.reach, 'reacted', k.reacted, 'into_it', k.into_it, 'notes', k.notes, 'rate', k.rate,
        'member_roles', coalesce((select jsonb_agg(m.role order by m.role) from public.member_roles m where m.profile_id = k.id), '[]'::jsonb),
        'top', coalesce((select jsonb_agg(t.value) from (select g.value, count(*) n from public.wire_reactions r join public.wire_promo_tags g on g.promo_id = r.promo_id
            where r.profile_id = k.id and r.reaction = 'into_it' and r.at >= since group by g.value order by n desc, g.value limit 3) t), '[]'::jsonb))
      ) from pick k), '[]'::jsonb))
  into res;
  return res;
end $$;

revoke all on function private.wire_cover_week(timestamptz), private.wire_akl(date), private.wire_cover_candidates(date), private.wire_cover_auto(date),
  private.wire_cover_tick(timestamptz), private.wire_cover_item(uuid, uuid), private.wire_cover_row(date, uuid) from public, anon, authenticated;
revoke all on function public.admin_wire_cover(text, text), public.admin_wire_cover_set(date, uuid, text), public.admin_wire_covers_past(date),
  public.wire_cover_now(), public.admin_taste_makers(integer, text, text, text, integer, integer),
  public.wire_cover_reminders_due(integer), public.wire_cover_reminder_sent(date, text, uuid, text), public.wire_cover_reminder_retry(date, text, uuid)
  from public, anon, authenticated;
grant execute on function public.admin_wire_cover(text, text), public.admin_wire_cover_set(date, uuid, text), public.admin_wire_covers_past(date),
  public.wire_cover_now(), public.admin_taste_makers(integer, text, text, text, integer, integer) to authenticated;
grant execute on function public.wire_cover_reminders_due(integer), public.wire_cover_reminder_sent(date, text, uuid, text),
  public.wire_cover_reminder_retry(date, text, uuid) to service_role;

select cron.schedule('wire-cover', '*/15 * * * *', $cron$ select private.wire_cover_tick() $cron$);
