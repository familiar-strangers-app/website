-- A series edit keeps a night someone was reminded of (ticket 59). private.series_changed clears the future nights of
-- a series that nobody has a record of and fill_series makes them again with new ids. reminders_sent (and the email
-- ledger's ref and Resend's idempotency key) are keyed by the night's id, and reminders_sent goes with the night
-- (its foreign key cascades), so a regular reminded 20 to 26 hours ahead was handed a second reminder after any edit.
-- Now a night with a reminders_sent row is kept like a night with an RSVP: updated in place with the edit (title,
-- time, place), its id unchanged, so its reminder is never handed out again.
--
-- Patched in place (series_changed as 20261212060607_event_rights.sql makes it and
-- 20261212222433_no_api_delete_events_businesses.sql patches it): only the one condition is added to its delete, so
-- nothing else the function does changes. Skipped when the condition is already there, so it is safe to run twice.
-- The front end in main never reads reminders_sent and only sees fewer nights remade; it works the same with this.
do $patch$
declare d text := pg_get_functiondef('private.series_changed()'::regprocedure);
  anchor text := 'and not exists (select 1 from event_invites ei where ei.event_id = e.id);';
begin
  if position('from reminders_sent s' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'series_changed: its delete was not found once'; end if;
    d := replace(d, anchor, 'and not exists (select 1 from event_invites ei where ei.event_id = e.id)
      -- ticket 59: nor a night someone was reminded of (its reminder is keyed by the night''s id)
      and not exists (select 1 from reminders_sent s where s.event_id = e.id);');
    execute d;
  end if;
end $patch$;
