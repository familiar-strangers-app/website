-- Shorter join form (7 Dec 2026, Tim's decision; status board "shorten the live join form").
-- The form no longer asks for roles, where you work or how you heard. invited_by and heard_about are
-- sent only when the visitor came from an invite link. Both columns may now be empty; the length
-- checks stay for when they're filled (a check on a null value passes).
-- Must be live before the new docs/join.html goes out, or every sign-up fails.
alter table public.signups alter column roles drop not null;
alter table public.signups alter column invited_by drop not null;
