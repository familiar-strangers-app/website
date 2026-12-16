-- The News wire's cover reminder queue is dropped (review fixes, ticket 60 step 2), 16 Dec 2026.
--
-- Ticket 56 (15 Dec) made the cover reminder in the app only: wire_cover_reminders_due has handed out nothing since.
-- Step 1 of ticket 60 (16 Dec, pull request 63) took the queue out of the `emails` edge function, so nothing calls
-- these three any more; they go a batch after, as migrations only drop what the app has stopped using.
-- Nothing else changes: wire_cover_reminders keeps its email columns, 'cover_reminder' stays a kind in
-- private.email_ref (old ledger rows live up to 30 days), and private.wire_cover_tick is untouched.
-- Safe to run twice.
-- baseline: drops function public.wire_cover_reminders_due
-- baseline: drops function public.wire_cover_reminder_sent
-- baseline: drops function public.wire_cover_reminder_retry

drop function if exists public.wire_cover_reminders_due(integer);
drop function if exists public.wire_cover_reminder_sent(date, text, uuid, text);
drop function if exists public.wire_cover_reminder_retry(date, text, uuid);
