-- Tickets 14 and 15 (review fixes, B 8 and B 9): only a series' own business adds its nights; a host who is removed
-- from a business's team, or demoted, loses its events; the business can hand an event on.
-- Spec: vault App/Tickets/review-fixes/spec.md, "Planted nights and removed hosts"; Needs Tim 24 (only the business's
-- admins remove hosts or organizers).
--
-- What changes
--   * events: members' table-wide INSERT goes; they insert by column, without id, created_at, series_id, occurs_on,
--     detached or cancelled. So only private.fill_series (the series' own nights) puts an event in a series, and nobody
--     can plant a night in another business's series. UPDATE was already by column (no id, series_id, host_id or
--     business_id). Ticket 47 does the same for the other first-days tables.
--   * Who runs an event:
--       - an event with no business (from before businesses): its host and its organizers, as before.
--       - a business's event: the business's admins (as before), and organizers who still hold their place: those on
--         the business's team themselves (any role), and those added by someone who is an admin there now, or by an
--         organizer who holds their place, unless they have left the team (or been taken off it) since being added.
--         The host's own rights come from being an admin, so a host who is removed or made 'team' loses them at that
--         moment, and so do the outside organizers they added. Nothing has to be
--         cleaned up when someone leaves: rights end by rule (private.can_manage_event, which every event right uses:
--         edit and delete rules, check_in, the anonymous RSVPs, event_insights, the invite functions, public_event's
--         address, pictures, business guests in group_pool and invite_check).
--   * event_organizers gains added_by (who added them) and added_at, stamped by a trigger from the signed-in member, so
--     they can't be put in someone else's name. Rows from before are counted as added by the event's host.
--   * Removing an organizer: on a business's event only its admins (or the organizer, taking themselves off); on an
--     event with no business, as before. Nobody but an admin can change the host, and only through event_hand_on.
--   * Series: editing, ending and series pictures are for the business's admins (the host's own right went with being
--     an admin, as above).
--   * event_hand_on(p_event, p_to): a business admin hands one of its events to another admin of the business (the role
--     that may run events). The event's id, RSVPs, "met at" records and organizers are untouched. Handing on a night of
--     a weekly series hands on the series too, with its nights still to come that had the same host, so new nights
--     aren't made in the old host's name. Each move is kept in event_handovers (who, from, to, by whom, when), closed
--     to members like team_places_ended, and kept when the event, business or people it names are deleted.
--   * private.series_changed: an update that changes only the host no longer remakes the series' nights (the hand-on
--     above, and account deletion, which already hands series to another admin).
--
-- The front end in main before this ships: posting an event (the columns it sends are all granted), editing, cancelling
-- a night, adding organizers, the series form and check-in keep working for admins; a removed or demoted host sees the
-- event as a guest. It never removes organizers or deletes events or series directly.
-- Safe to run twice.

-- 1. events: inserts by column (ticket 14) ------------------------------------------------------------------------------
revoke insert on public.events from anon, authenticated;
grant insert (host_id, business_id, title, description, translations, starts_at, ends_at, timezone, venue, address, city,
  capacity, visibility, rsvp_open, links, cover_path, poster_path, partners, look, poster_line, venue_business_id, lat, lng)
  on public.events to authenticated;

-- 2. Who added an organizer -----------------------------------------------------------------------------------------------
alter table public.event_organizers add column if not exists added_by uuid references public.profiles(id) on delete set null;
alter table public.event_organizers add column if not exists added_at timestamptz;
create index if not exists event_organizers_added_by_idx on public.event_organizers (added_by);
-- rows from before: added by the event's host, at the event's making (as early as they can have been). Only rows never
-- stamped are touched, and this stamps them, so a second run changes nothing (an adder whose account later goes leaves
-- a blank added_by that stays blank).
update public.event_organizers o set added_by = coalesce(o.added_by, e.host_id), added_at = e.created_at
from public.events e where e.id = o.event_id and o.added_at is null;
alter table public.event_organizers alter column added_at set default now();
grant select (added_by, added_at) on public.event_organizers to authenticated;

create or replace function private.event_organizer_stamp() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  new.added_at := now();
  if (select auth.uid()) is not null then new.added_by := (select auth.uid()); end if;
  return new;
end $$;
revoke all on function private.event_organizer_stamp() from public, anon, authenticated;
create or replace trigger event_organizer_stamp before insert on public.event_organizers
  for each row execute function private.event_organizer_stamp();

-- 3. Who runs an event (ticket 15) ----------------------------------------------------------------------------------------
-- On a business's event: does this organizer still hold their place? On the team now; or added by an admin of the
-- business (now) or by an organizer who holds theirs, as long as they haven't left the team, or been taken off it,
-- since they were added (team_places_ended: leaving means leaving, by rule, with nothing to clean up). Someone who
-- was never on the team keeps a place an admin gave them. Rows from before the migration take the event's making as
-- their added_at, so any leaving recorded since counts.
create or replace function private.event_organizer_holds(p_event uuid, p_business uuid, p_profile uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  with recursive cand as (
    select o.profile_id, o.added_by,
      exists (select 1 from public.business_members m where m.business_id = p_business and m.profile_id = o.profile_id) as on_team,
      exists (select 1 from public.team_places_ended t where t.business_id = p_business and t.profile_id = o.profile_id
              and t.ended_at >= coalesce(o.added_at, '-infinity'::timestamptz)) as left_since
    from public.event_organizers o where o.event_id = p_event),
  held(pid) as (
    select c.profile_id from cand c
    where c.on_team
       or (not c.left_since and exists (select 1 from public.business_members m
                                        where m.business_id = p_business and m.profile_id = c.added_by and m.role = 'admin'))
    union
    select c.profile_id from cand c join held h on c.added_by = h.pid
    where c.on_team or not c.left_since)
  select p_profile is not null and exists (select 1 from held where held.pid = p_profile);
$$;
revoke all on function private.event_organizer_holds(uuid, uuid, uuid) from public, anon, authenticated;

create or replace function private.can_manage_event(e uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.events ev where ev.id = e and (
    (ev.business_id is null and (ev.host_id = (select auth.uid())
       or exists (select 1 from public.event_organizers o where o.event_id = e and o.profile_id = (select auth.uid()))))
    or (ev.business_id is not null and (private.is_business_admin(ev.business_id)
       or private.event_organizer_holds(e, ev.business_id, (select auth.uid()))))));
$$;

-- Removing an organizer: a business's admins, or the organizer themselves; on an event with no business, as before.
create or replace function private.may_remove_organizer(p_event uuid, p_profile uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select (select auth.uid()) is not null and exists (select 1 from public.events ev where ev.id = p_event and (
    p_profile = (select auth.uid())
    or (ev.business_id is null and private.can_manage_event(p_event))
    or (ev.business_id is not null and private.is_business_admin(ev.business_id))));
$$;
revoke all on function private.may_remove_organizer(uuid, uuid) from public, anon;
grant execute on function private.may_remove_organizer(uuid, uuid) to authenticated;   -- the delete rule calls it
alter policy "organizers remove organizers" on public.event_organizers using (private.may_remove_organizer(event_id, profile_id));

-- Series: the business's admins (series always belong to a business)
alter policy "business admins edit series" on public.event_series
  using (private.is_business_admin(business_id)) with check (private.is_business_admin(business_id));
-- (only while the rule exists: 20261212222433_no_api_delete_events_businesses.sql drops it, and this file must still
-- run again on a database that has that one, as event_rights' rolled-back test does)
do $end_series$
begin
  if exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'event_series' and policyname = 'business admins end series') then
    alter policy "business admins end series" on public.event_series using (private.is_business_admin(business_id));
  end if;
end $end_series$;

-- Pictures: an event's follow can_manage_event; a series' are its business's admins'
create or replace function private.can_write_media(p_name text)
 returns boolean language plpgsql stable security definer set search_path to 'public'
as $function$
declare f text[] := storage.foldername(p_name); v_id uuid;
begin
  if coalesce(array_length(f, 1), 0) < 2 then return false; end if;
  begin v_id := f[2]::uuid; exception when others then return false; end;
  return case f[1]
    when 'u' then v_id = auth.uid()
    when 'b' then private.is_business_admin(v_id)
    when 'e' then private.can_manage_event(v_id)
    when 's' then exists (select 1 from event_series es where es.id = v_id and private.is_business_admin(es.business_id))
    else false end;
end $function$;

-- 4. A series whose host changes keeps its nights ----------------------------------------------------------------------
-- As in 20261204070529_event_look_public_page.sql, plus the first check.
create or replace function private.series_changed()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  if tg_op = 'UPDATE' and old.host_id is distinct from new.host_id and (to_jsonb(old) - 'host_id') = (to_jsonb(new) - 'host_id') then
    return new;   -- only the host changed (event_hand_on, account deletion): the nights stay as they are
  end if;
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

-- 5. Handing an event on -------------------------------------------------------------------------------------------------
-- The ids are plain columns with no foreign key on purpose: a record of who handed what to whom outlives the event,
-- series, business and people it names (a key would delete it, blank it, or block their deletion). Tickets 27 and 30
-- make deleted events, businesses and members leave a permanent row behind; keys can be added then.
create table if not exists public.event_handovers (
  id uuid primary key default gen_random_uuid(),
  event_id uuid,                 -- null: the row is the series itself
  series_id uuid,
  business_id uuid not null,
  from_host uuid,
  to_host uuid,
  handed_by uuid,
  handed_at timestamptz not null default now()
);
create index if not exists event_handovers_event_idx on public.event_handovers (event_id);
create index if not exists event_handovers_series_idx on public.event_handovers (series_id);
create index if not exists event_handovers_business_idx on public.event_handovers (business_id, handed_at desc);
create index if not exists event_handovers_from_idx on public.event_handovers (from_host);
create index if not exists event_handovers_to_idx on public.event_handovers (to_host);
create index if not exists event_handovers_by_idx on public.event_handovers (handed_by);
alter table public.event_handovers enable row level security;
revoke all on public.event_handovers from public, anon, authenticated;

-- Answers: 'handed', 'unchanged' (already theirs), 'not_admin' (p_to isn't an admin of the event's business).
-- Refused (42501) unless the caller is an admin of the event's business; events with no business can't be handed on.
create or replace function public.event_hand_on(p_event uuid, p_to uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); ev public.events; s public.event_series;
begin
  if uid is null or p_event is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into ev from public.events where id = p_event;
  if not found or ev.business_id is null then raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.team_lock(ev.business_id);   -- nobody's admin place changes while this runs
  if not private.is_business_admin(ev.business_id) then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_to is null or not exists (select 1 from public.business_members m
                                 where m.business_id = ev.business_id and m.profile_id = p_to and m.role = 'admin') then
    return jsonb_build_object('status', 'not_admin'); end if;
  select * into ev from public.events where id = p_event for update;
  if ev.series_id is not null then
    select * into s from public.event_series where id = ev.series_id for update;
  end if;
  if ev.host_id = p_to and (s.id is null or s.host_id = p_to) then return jsonb_build_object('status', 'unchanged'); end if;
  if ev.host_id is distinct from p_to then
    update public.events set host_id = p_to where id = p_event;
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_by)
    values (p_event, ev.series_id, ev.business_id, ev.host_id, p_to, uid);
  end if;
  if s.id is not null and s.host_id is distinct from p_to then
    with moved as (
      update public.events e set host_id = p_to
      where e.series_id = s.id and e.id <> p_event and e.host_id = s.host_id and e.starts_at > now()
      returning e.id)
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_by)
    select moved.id, s.id, s.business_id, s.host_id, p_to, uid from moved;
    update public.event_series set host_id = p_to where id = s.id;
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_by)
    values (null, s.id, s.business_id, s.host_id, p_to, uid);
  end if;
  return jsonb_build_object('status', 'handed');
end $$;
revoke all on function public.event_hand_on(uuid, uuid) from public, anon;
grant execute on function public.event_hand_on(uuid, uuid) to authenticated;
