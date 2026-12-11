-- News wire: an off switch for the weekly issue (Tim, 7 Dec). Admin → Holding pen, next to auto-publish.
-- Off: no automatic cover pick, no cover reminders (Updates or email), no wire_covers rows, and Everything shows no cover.
--      The wire-cover job keeps running and does nothing.
-- Stays on regardless: receiving and processing promos, the holding pen, approval and claim emails, reading what's published.
-- On: starts from the next Monday (Auckland), with no back-fill. Off once applied. Super admin only (an app-wide setting).

-- (the setting notes whether the columns are new, so a second run doesn't switch the weekly issue off)
select set_config('fs.weekly_switch_new', (not exists (select 1 from pg_attribute
  where attrelid = 'public.wire_settings'::regclass and attname = 'weekly_on' and not attisdropped))::text, true);
alter table public.wire_settings
  add column if not exists weekly_on boolean not null default false,
  add column if not exists weekly_from date,                       -- first Monday the weekly issue runs; null while off
  add column if not exists weekly_by uuid references public.profiles (id) on delete set null,
  add column if not exists weekly_at timestamptz;
create index if not exists wire_settings_weekly_by_idx on public.wire_settings (weekly_by);
update public.wire_settings set weekly_on = false, weekly_from = null where id and current_setting('fs.weekly_switch_new') = 'true';

-- Is the weekly issue running for the week starting p_week (a Monday)?
create or replace function private.wire_weekly_active(p_week date) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select weekly_on and weekly_from is not null and p_week >= weekly_from from public.wire_settings where id), false);
$$;
revoke all on function private.wire_weekly_active(date) from public, anon, authenticated;

-- The job: picks and reminds only for weeks the weekly issue covers.
create or replace function private.wire_cover_tick(p_at timestamptz default now()) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cur date := private.wire_cover_week(p_at); nxt date := cur + 7; auto uuid; rk text; n int := 0; picked boolean := false;
begin
  if private.wire_weekly_active(cur) and not exists (select 1 from public.wire_covers where week = cur) then
    auto := private.wire_cover_auto(cur);
    if auto is not null then
      insert into public.wire_covers (week, promo_id, automatic, picked_at) values (cur, auto, true, p_at) on conflict do nothing;
      insert into public.wire_audit (actor, action, target_kind, target_id, detail) values (null, 'cover_auto', 'promo', auto, jsonb_build_object('week', cur));
      picked := true;
    end if;
  end if;
  if private.wire_weekly_active(nxt) and not exists (select 1 from public.wire_covers where week = nxt) then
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
  return jsonb_build_object('week', cur, 'weekly', private.wire_weekly_active(cur) or private.wire_weekly_active(nxt), 'auto', picked, 'reminded', n);
end $$;

-- Reminder emails: anything waiting for a week the weekly issue no longer covers is dropped, like one whose cover is picked.
create or replace function public.wire_cover_reminders_due(lim integer default 20)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare out jsonb := '[]'::jsonb; r record;
begin
  update public.wire_cover_reminders m set email_sent_at = now(), email_id = 'not-needed'
  where m.email_sent_at is null
    and (exists (select 1 from public.wire_covers c where c.week = m.week) or not private.wire_weekly_active(m.week));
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

-- Picking a cover by hand needs the weekly issue on for that week.
create or replace function public.admin_wire_cover_set(p_week date, p_promo uuid, p_line text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); cur date := private.wire_cover_week(now()); ln text := nullif(trim(p_line), '');
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_week is null or p_week not in (cur, cur + 7) then raise exception 'bad week'; end if;
  if not private.wire_weekly_active(p_week) then raise exception 'weekly issue off'; end if;
  if ln is not null and char_length(ln) > 200 then raise exception 'bad line'; end if;
  if not exists (select 1 from public.wire_promos where id = p_promo and state in ('published', 'unclaimed') and audience = 'open' and taken_down_at is null) then
    raise exception 'bad promo';
  end if;
  insert into public.wire_covers (week, promo_id, line, automatic, picked_by, picked_at) values (p_week, p_promo, ln, false, uid, now())
  on conflict (week) do update set promo_id = excluded.promo_id, line = excluded.line, automatic = false, picked_by = uid, picked_at = now();
  perform private.wire_audit('cover_set', 'promo', p_promo, jsonb_build_object('week', p_week, 'line', ln is not null));
  return private.wire_cover_row(p_week, uid);
end $$;

-- Everything shows no cover while the weekly issue is off.
create or replace function public.wire_cover_now()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record; rt record;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if not private.wire_weekly_active(private.wire_cover_week(now())) then return null; end if;
  select w.week, w.promo_id, w.line into c from public.wire_covers w join public.wire_promos p on p.id = w.promo_id
  where w.week = private.wire_cover_week(now()) and p.state in ('published', 'unclaimed') and p.audience = 'open' and p.taken_down_at is null;
  if c.promo_id is null then return null; end if;
  select * into rt from private.wire_route(c.promo_id, uid);
  if rt.via is null or private.wire_muted(c.promo_id, uid) then return null; end if;
  perform private.wire_reached(c.promo_id, uid, rt.via, rt.via_ref, 'feed');
  return jsonb_build_object('week', c.week, 'line', c.line, 'promo', private.wire_card(c.promo_id, uid));
end $$;

-- What Admin shows: the switch, from when, and who changed it last.
create or replace function private.wire_weekly_json() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', weekly_on, 'from', weekly_from, 'at', weekly_at, 'by', private.person_name(weekly_by))
  from public.wire_settings where id;
$$;
revoke all on function private.wire_weekly_json() from public, anon, authenticated;

create or replace function public.admin_wire_counts()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'unknown', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'unknown'),
    'forward', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'forward'),
    'failed_check', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'failed_check'),
    'drafts', (select count(*) from public.wire_promos where state = 'draft'),
    'problems', (select count(*) from public.wire_inbound where status = 'failed' and received_at > now() - interval '30 days'),
    'ignored', (select count(*) from public.wire_inbound where status = 'ignored' and received_at > now() - interval '30 days'),
    'working', (select count(*) from public.wire_inbound where status in ('queued', 'working')),
    'auto_publish', (select auto_publish from public.wire_settings where id),
    'weekly', private.wire_weekly_json());
end $$;

-- The cover page says whether the weekly issue is on.
create or replace function public.admin_wire_cover(p_sort text default 'into_it', p_q text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); cur date := private.wire_cover_week(now()); nxt date := cur + 7;
  srt text := case when p_sort in ('into_it', 'newest', 'newcomers') then p_sort else 'into_it' end; q text := nullif(trim(p_q), '');
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'week', nxt,
    'weekly', private.wire_weekly_json(),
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

-- The switch. Turning it on starts from the next Monday; turning it off stops picks and reminders at once.
create or replace function public.admin_wire_set_weekly(p_on boolean) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.admin_can('settings') then raise exception 'super admin only'; end if;
  if coalesce(p_on, false) then
    update public.wire_settings set weekly_on = true, weekly_from = private.wire_cover_week(now()) + 7,
      weekly_by = (select auth.uid()), weekly_at = now() where id and not weekly_on;
  else
    update public.wire_settings set weekly_on = false, weekly_from = null, weekly_by = (select auth.uid()), weekly_at = now() where id and weekly_on;
  end if;
  if found then perform private.wire_audit(case when p_on then 'weekly_on' else 'weekly_off' end, 'settings', null, null); end if;
  return private.wire_weekly_json();
end $$;
revoke all on function public.admin_wire_set_weekly(boolean) from public, anon;
grant execute on function public.admin_wire_set_weekly(boolean) to authenticated;
