-- Review-fixes 65: a business admin can end a series before its first night.
-- Ticket: vault App/Tickets/review-fixes/issues/65.
--
-- Before this, "End the series" saved an end date of today from the app. event_series_check refuses an end date before the
-- first night, so a series that hadn't started couldn't be ended. The check stays as it is.
--
-- What changes
--   1. event_series.ended_at: when an admin ended the series, empty while it runs. Read by whoever reads the row; written
--      only here, never by a member (no insert or update grant).
--   2. public.series_end(p): an admin of the series' business ends it. It writes ended_at, and ends_on: today, or the
--      first night's date while that is still to come. Today is the day in the series' own time zone, not the device's. A
--      series already over (ended here, or its end date gone by) gets the same answer and its row is left alone, so no
--      night is made today; a night to come that was brought back since is cancelled again.
--   3. One rule, for a series that has started and one that hasn't: no night later than the day it was ended.
--      private.fill_series makes none, and private.series_changed cancels the ones that are kept (an RSVP, an invite, a
--      reminder sent, or edited on its own); the rest it removes, as it already did. Tonight's night stays when the
--      series is ended today, as before. private.fill_all_series (the daily job) needs no change: it calls fill_series.
--      Both are patched in place, on what 20261222073910_hidden_series.sql leaves; one condition is added to each.
--   4. Changing the end date brings the series back: a save that moves or clears ends_on empties ended_at (trigger
--      series_end_undone). A save that leaves ends_on alone leaves the series ended. Nights already cancelled stay
--      cancelled, as they do today when an ended series gets a later end date.
--
-- Order of the before triggers (they run by name): series_check, series_end_undone, series_stale_save. The last compares
-- the row that will be stored, so it must come after anything that sets a column.
--
-- With today's front end: its button still saves ends_on straight, which works as before (a series that has started ends;
-- one that hasn't is refused). It reads the row with every column, so ended_at has its SELECT grant.
-- Safe to run twice.

-- 1. The marker -----------------------------------------------------------------------------------------------------------
alter table public.event_series add column if not exists ended_at timestamptz;
grant select (ended_at) on public.event_series to authenticated;

-- 2. No night later than the day it was ended -------------------------------------------------------------------------------
do $patch$
declare d text; anchor text;
begin
  d := pg_get_functiondef('private.fill_series(uuid)'::regprocedure);
  if position('ended_at' in d) = 0 then
    anchor := ' and (s.ends_on is null or d <= s.ends_on) loop';
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'fill_series: its loop was not found once'; end if;
    execute replace(d, anchor, ' and (s.ends_on is null or d <= s.ends_on)
    and (s.ended_at is null or d <= (s.ended_at at time zone s.timezone)::date) loop');
  end if;
  d := pg_get_functiondef('private.series_changed()'::regprocedure);
  if position('ended_at' in d) = 0 then
    anchor := 'new.ends_on is not null and e.occurs_on > new.ends_on and e.starts_at > now();';
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'series_changed: its cancel line was not found once'; end if;
    execute replace(d, anchor, 'e.starts_at > now()
      and (e.occurs_on > new.ends_on or e.occurs_on > (new.ended_at at time zone new.timezone)::date);');
  end if;
end $patch$;

-- 3. A new end date brings it back --------------------------------------------------------------------------------------------
create or replace function private.series_end_undone() returns trigger
language plpgsql set search_path to '' as $$
begin
  new.ended_at := null;
  return new;
end $$;
revoke all on function private.series_end_undone() from public, anon, authenticated;
-- not series_end's own update: that one sets ended_at, on a row where it was empty
create or replace trigger series_end_undone before update on public.event_series
  for each row when (old.ended_at is not null and new.ended_at is not distinct from old.ended_at and new.ends_on is distinct from old.ends_on)
  execute function private.series_end_undone();

-- 4. Ending it ------------------------------------------------------------------------------------------------------------------
-- Refused (42501) unless the caller is an admin of the series' business; the same answer for a series that isn't there.
create or replace function public.series_end(p uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare s public.event_series; today date;
begin
  if (select auth.uid()) is null or p is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into s from public.event_series where id = p;
  if not found or s.business_id is null then raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.team_lock(s.business_id);   -- nobody's admin place changes while this runs
  if not private.is_business_admin(s.business_id) then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into s from public.event_series where id = p for update;
  if not found then raise exception 'not allowed' using errcode = '42501'; end if;
  today := (now() at time zone s.timezone)::date;
  if s.ended_at is null and (s.ends_on is null or s.ends_on >= today) then
    update public.event_series set ended_at = now(), ends_on = greatest(today, s.starts_on) where id = p;
  else
    -- already over: the row stays as it is, and a night brought back since is cancelled, by series_changed's own rule
    update public.events e set cancelled = true
    where e.series_id = p and e.starts_at > now()
      and (e.occurs_on > s.ends_on or e.occurs_on > (s.ended_at at time zone s.timezone)::date);
  end if;
  return jsonb_build_object('status', 'ended');
end $$;
revoke all on function public.series_end(uuid) from public, anon;
grant execute on function public.series_end(uuid) to authenticated;
