-- Hidden events, ticket 10: an event or series form opened before someone else's change can't save over that change.
-- Ticket: vault App/Tickets/hidden-events/issues/10.
--
-- What changes
--   1. events and event_series each get rev, a counter of the row's changes. It is empty until the row's first change,
--      on the rows there are today and on new ones. A counter and not a time, since now() stands still in a transaction.
--   2. A trigger on each table, before every update, one function for both (private.refuse_stale_save):
--      a. A save that names a rev other than the row's own was made from an older copy: refused with FS409,
--         'changed since it was opened', and nothing is written. An empty rev counts as a version like any other, so a
--         form that read a row with none saves once.
--      b. Otherwise, if the save changes anything, rev goes up by one, whoever or whatever saves: a member, a series
--         rewriting its nights, a cancel, a job. rev itself and host_id don't count as a change.
--      A save that doesn't name rev keeps the row's own, so it is never refused.
--   Why host_id doesn't count: private.series_changed leaves a series' nights alone only when nothing but the host
--   changed (event_hand_on, account deletion). If rev moved with the host, that update would remake the future nights
--   under new ids, and links to them would die. With it left out, series_changed needs no change.
--
-- Order. Triggers of one kind run by name:
--   events: events_hidden_night_detached, events_stale_save, events_who_sees_admin_only. The other two only refuse or
--     pass, so the row compared is the row stored. The first refuses only a hidden night saved without being detached,
--     which the form never sends. An organizer whose old form would also change who sees a hidden event is told the event
--     changed (FS409), not that only an admin may (42501): the change was made since they opened it. From a fresh copy
--     they get 42501, as before.
--   event_series: series_check, series_stale_save. series_check only checks the time zone. private.series_changed runs
--     after the row is written, so a refused save never reaches the nights.
--   No column of either table is set by another trigger (search text is kept in its own table). A later trigger that sets
--   one before the update must sort ahead of these, or its column be left out of the comparison here.
--
-- Two saves at the same moment: the second waits for the first, and its trigger is then given the row as the first left
-- it, so it is refused too.
--
-- Grants. rev is read by whoever reads the other columns (members on both tables, strangers on events by their column
-- list) and named in an update by members. It isn't in members' insert columns, so a new row can't bring one.
--
-- With today's front end: no save names rev, so every save passes as before and moves the counter.
-- Safe to run twice.

-- 1. The counter ----------------------------------------------------------------------------------------------------------
alter table public.events add column if not exists rev integer;
alter table public.event_series add column if not exists rev integer;
grant select (rev) on public.events to authenticated, anon;
grant update (rev) on public.events to authenticated;
grant select (rev), update (rev) on public.event_series to authenticated;

-- 2. What keeps it --------------------------------------------------------------------------------------------------------
create or replace function private.refuse_stale_save() returns trigger
language plpgsql set search_path to '' as $$
begin
  if new.rev is distinct from old.rev then
    raise exception 'changed since it was opened' using errcode = 'FS409';
  end if;
  if (to_jsonb(new) - 'rev' - 'host_id') is distinct from (to_jsonb(old) - 'rev' - 'host_id') then
    new.rev := coalesce(old.rev, 0) + 1;
  end if;
  return new;
end $$;
revoke all on function private.refuse_stale_save() from public, anon, authenticated;
create or replace trigger events_stale_save before update on public.events
  for each row execute function private.refuse_stale_save();
create or replace trigger series_stale_save before update on public.event_series
  for each row execute function private.refuse_stale_save();
