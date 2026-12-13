-- Ticket 47 (review fixes, B 8, the other first-days tables): members write only the columns the app sends.
-- Spec: vault App/Tickets/review-fixes/spec.md. Ticket 14 (event_rights.sql) did the same for events.
--
-- The first days' table-wide INSERT, UPDATE and DELETE for members (baseline.sql, "grants on these tables") are swapped
-- for column lists: the union of what the app on main and on this branch sends, listed with file and line in the pull
-- request's notes. DELETE stays only where the app deletes a row itself. A column grant does nothing while the
-- table-wide grant is there, and revoking the table-wide grant takes the column grants with it, so each table is
-- revoked first and then granted by column (which also makes a second run land in the same place).
--
--   contact_notes     insert, update (owner, contact, how_met, note): one upsert (owner, contact, how_met), and an
--                     upsert sets every column it sends, the key too; note is kept for the smoke test on main, which
--                     lists it, though no screen sends it. No delete: the app never deletes a note row.
--   event_organizers  insert (event_id, profile_id); added_by and added_at are the stamp trigger's. No delete: no
--                     screen removes an organizer.
--   met_at            insert (owner, member_id, offline_id, event_id, log_event_id); delete. No update.
--   my_log_events     insert (name, happened_on, place); update (name, happened_on, place, notes); delete. owner
--                     and id come from their defaults.
--   offline_contacts  insert and update (name, company, roles, email, links, notes); delete. notes is kept for the
--                     smoke test on main, which lists it, though the form no longer sends it.
--   profile_private   insert (id, channels, card_shows, birth_day, birth_month, business_groups); update the same
--                     plus board_digest. id stays updatable because the app upserts with it (its rule keeps a member
--                     to their own row). Delete was taken away by deletion_works.sql.
--
-- business_members and connections, the other two the review named, were done already: team_invites.sql (update of
-- role only) and first_link_kept.sql (insert and update by column). Members' direct delete on connections stays until
-- the app on main stops making it (ticket 43's second half, a later batch).
-- Nothing here touches anon (it holds no write on these tables), the service role (edge functions), or any rule.
-- Safe to run twice.

revoke insert, update, delete on public.contact_notes from anon, authenticated;
grant insert (owner, contact, how_met, note) on public.contact_notes to authenticated;
grant update (owner, contact, how_met, note) on public.contact_notes to authenticated;

revoke insert, update, delete on public.event_organizers from anon, authenticated;
grant insert (event_id, profile_id) on public.event_organizers to authenticated;

revoke insert, update, delete on public.met_at from anon, authenticated;
grant insert (owner, member_id, offline_id, event_id, log_event_id) on public.met_at to authenticated;
grant delete on public.met_at to authenticated;

revoke insert, update, delete on public.my_log_events from anon, authenticated;
grant insert (name, happened_on, place) on public.my_log_events to authenticated;
grant update (name, happened_on, place, notes) on public.my_log_events to authenticated;
grant delete on public.my_log_events to authenticated;

revoke insert, update, delete on public.offline_contacts from anon, authenticated;
grant insert (name, company, roles, email, links, notes) on public.offline_contacts to authenticated;
grant update (name, company, roles, email, links, notes) on public.offline_contacts to authenticated;
grant delete on public.offline_contacts to authenticated;

revoke insert, update, delete on public.profile_private from anon, authenticated;
grant insert (id, channels, card_shows, birth_day, birth_month, business_groups) on public.profile_private to authenticated;
grant update (id, channels, card_shows, birth_day, birth_month, business_groups, board_digest) on public.profile_private to authenticated;
