-- Event cards, part two: per-event Look, the poster line, our own events, and the public event page.

-- Look: {"layout": "beside"|"band"|"full" (missing = pick from the poster's shape),
--        "bg": "pink"|"black"|"white"|"#rrggbb", "hi": "black"|"white"|"#rrggbb", "logo": true|false}
alter table public.events add column if not exists look jsonb not null default '{}'::jsonb;
alter table public.events add column if not exists poster_line text;
alter table public.event_series add column if not exists look jsonb not null default '{}'::jsonb;
alter table public.event_series add column if not exists poster_line text;
alter table public.events drop constraint if exists events_poster_line_len;
alter table public.events add constraint events_poster_line_len check (char_length(poster_line) <= 120);
alter table public.event_series drop constraint if exists event_series_poster_line_len;
alter table public.event_series add constraint event_series_poster_line_len check (char_length(poster_line) <= 120);
alter table public.events drop constraint if exists events_look_object;
alter table public.events add constraint events_look_object check (jsonb_typeof(look) = 'object');
alter table public.event_series drop constraint if exists event_series_look_object;
alter table public.event_series add constraint event_series_look_object check (jsonb_typeof(look) = 'object');

grant select (look, poster_line) on public.events to authenticated, anon;
grant insert (look, poster_line), update (look, poster_line) on public.events to authenticated;
grant select (look, poster_line) on public.event_series to authenticated;
grant insert (look, poster_line), update (look, poster_line) on public.event_series to authenticated;

-- The exact address of a public event is no longer readable by strangers straight from the table.
-- They see the area only, through public_event().
-- anon had a table-wide SELECT, so a column revoke alone did nothing. Swap it for a column list.
do $g$
declare cols text;
begin
  select string_agg(quote_ident(column_name), ', ' order by ordinal_position) into cols
  from information_schema.columns where table_schema = 'public' and table_name = 'events'
    and column_name not in ('address', 'lat', 'lng');
  execute 'revoke select on public.events from anon';
  execute format('grant select (%s) on public.events to anon', cols);
end $g$;

-- Our own businesses: their events can use the pink (or black) Familiar Strangers template.
-- Set by Tim only; members have no update grant on this column.
alter table public.businesses add column if not exists is_house boolean not null default false;
-- authenticated had a table-wide UPDATE on businesses (which also let members change id). Column list instead.
revoke update on public.businesses from authenticated;
grant update (name, handle, description, city, parent_id, links, logo_path, is_venue, address, lat, lng) on public.businesses to authenticated;
update public.businesses b set is_house = true
where lower(b.handle) = 'familiar_strangers'
   or b.parent_id in (select id from public.businesses where lower(handle) = 'familiar_strangers');

-- Series nights copy the Look and the poster line.
create or replace function private.fill_series(p uuid)
 returns void language plpgsql security definer set search_path to 'public'
as $function$
declare s public.event_series; d date; today date; st timestamptz;
begin
  select * into s from event_series where id = p;
  if not found then return; end if;
  today := (now() at time zone s.timezone)::date;
  d := s.starts_on;
  if d < today then d := d + (ceil((today - d)::numeric / (7 * s.every_weeks)) * 7 * s.every_weeks)::int; end if;
  while d <= today + 56 and (s.ends_on is null or d <= s.ends_on) loop
    st := (d + s.start_time) at time zone s.timezone;
    insert into events (host_id, business_id, series_id, occurs_on, title, description, venue, address, city, links, visibility, capacity, timezone, starts_at, ends_at, cover_path, poster_path, partners, venue_business_id, lat, lng, look, poster_line)
    values (s.host_id, s.business_id, s.id, d, s.title, s.description, s.venue, s.address, s.city, s.links, s.visibility, s.capacity, s.timezone,
            st, st + make_interval(mins => s.duration_minutes), s.cover_path, s.poster_path, s.partners, s.venue_business_id, s.lat, s.lng, s.look, s.poster_line)
    on conflict (series_id, occurs_on) where series_id is not null do nothing;
    d := d + 7 * s.every_weeks;
  end loop;
end $function$;

create or replace function private.series_changed()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  if tg_op = 'UPDATE' then
    delete from events e where e.series_id = new.id and not e.detached and e.starts_at > now()
      and not exists (select 1 from rsvps r where r.event_id = e.id);
    update events e set title = new.title, description = new.description, venue = new.venue, address = new.address,
      city = new.city, links = new.links, visibility = new.visibility, capacity = new.capacity, timezone = new.timezone,
      cover_path = new.cover_path, poster_path = new.poster_path, partners = new.partners, venue_business_id = new.venue_business_id, lat = new.lat, lng = new.lng,
      look = new.look, poster_line = new.poster_line,
      starts_at = (e.occurs_on + new.start_time) at time zone new.timezone,
      ends_at = ((e.occurs_on + new.start_time) at time zone new.timezone) + make_interval(mins => new.duration_minutes)
    where e.series_id = new.id and not e.detached and e.starts_at > now();
    update events e set cancelled = true
    where e.series_id = new.id and new.ends_on is not null and e.occurs_on > new.ends_on and e.starts_at > now();
  end if;
  perform private.fill_series(new.id);
  return new;
end $function$;

-- The public event page. Anyone can call it. Strangers get the area only (venue and city).
-- The street address comes back only for someone who has RSVPed going or maybe, or who manages the event.
-- Members-only events give strangers a short version: no description.
create or replace function public.public_event(p_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare e public.events; me uuid := (select auth.uid()); b public.businesses; pb public.businesses;
  host_name text; host_handle text; host_logo text; house boolean := false; can_see boolean := false; my_status text;
begin
  select * into e from public.events where id = p_id;
  if not found then return null; end if;
  if e.business_id is not null then
    select * into b from public.businesses where id = e.business_id;
    select * into pb from public.businesses where id = b.parent_id;
    host_name := b.name; host_handle := b.handle; host_logo := coalesce(b.logo_path, pb.logo_path); house := coalesce(b.is_house, false);
  else
    select coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), p.handle), p.handle into host_name, host_handle
    from public.profiles p where p.id = e.host_id and p.deleting_at is null;
  end if;
  if me is not null then
    select r.status into my_status from public.rsvps r where r.event_id = e.id and r.profile_id = me;
    can_see := my_status in ('going', 'maybe') or private.can_manage_event(e.id);
  end if;
  return jsonb_build_object(
    'id', e.id, 'title', e.title, 'translations', e.translations,
    'starts_at', e.starts_at, 'ends_at', e.ends_at, 'timezone', e.timezone,
    'venue', e.venue, 'city', e.city,
    'address', case when can_see then e.address end,
    'description', case when e.visibility = 'public' or me is not null then e.description end,
    'members_only', e.visibility <> 'public',
    'cancelled', coalesce(e.cancelled, false), 'rsvp_open', coalesce(e.rsvp_open, true),
    'over', coalesce(e.ends_at, e.starts_at + interval '3 hours') < now(),
    'poster_path', e.poster_path, 'cover_path', e.cover_path,
    'look', coalesce(e.look, '{}'::jsonb), 'poster_line', e.poster_line,
    'host', jsonb_build_object('name', host_name, 'handle', host_handle, 'logo_path', host_logo, 'business', e.business_id is not null),
    'house', house,
    'signed_in', me is not null, 'my_rsvp', my_status);
end $function$;
revoke all on function public.public_event(uuid) from public;
grant execute on function public.public_event(uuid) to anon, authenticated;

-- Applied separately as "businesses_insert_columns" (4 Dec): members also had a table-wide INSERT on businesses,
-- so they could create one with is_house already on. Column list instead.
revoke insert on public.businesses from authenticated;
grant insert (name, handle, description, city, parent_id, links, created_by, logo_path, is_venue, address, lat, lng) on public.businesses to authenticated;
