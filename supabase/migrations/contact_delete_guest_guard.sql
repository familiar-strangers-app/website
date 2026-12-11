-- Review fixes, ticket 04: a guest can't vanish from an event when the person who invited them tidies their contacts.
-- A stopgap until the guest list belongs to the event (ticket 46).
--
-- Why: a guest not on the app hangs off the inviter's own contact (guest_invites.offline_id, ON DELETE CASCADE). Deleting
-- that contact took the guest, their answer and their emailed link off the event, and blanked which invite brought them
-- in if they've since joined (signups.guest_invite_id). That can't be rebuilt.
--
-- What changes
--   * Deleting one of your own contacts (offline_contacts) who has a guest invite to any event, past or coming, cancelled
--     or not, is refused: the invite and its RSVP are history. Nothing else about the contact changes; editing still works.
--   * The refusal: SQLSTATE FS409, message 'contact is on a guest list', detail = a JSON array of the events, newest
--     first: [{ "id", "title", "translations", "starts_at" }]. The app names them. These are events the contact's owner
--     invited them to (only someone who could manage the event could), so nothing new is shown.
--   * A contact with no guest invites deletes exactly as before.
--   * A whole account going is never blocked: auth.users -> profiles -> offline_contacts cascades, and by the time the
--     cascade reaches the contact the owner's profile row is already gone in this transaction, so the guard lets it
--     through. (Those guests still go with the account today; that's the deletion tickets' and ticket 46's to fix.)
--   * Deleting an event still takes its guest invites with it, as before (that path doesn't delete contacts).
--
-- Nothing the live app reads or calls changes shape: no new column, table, grant or function members can call.
-- Safe to run twice.

create or replace function private.offline_contact_guest_guard()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare evs jsonb;
begin
  -- an account being deleted: its profile is already gone, so this is the cascade, not a member tidying up
  if not exists (select 1 from public.profiles p where p.id = old.owner) then return old; end if;
  select jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations, 'starts_at', e.starts_at)
                   order by e.starts_at desc)
    into evs
  from public.guest_invites g join public.events e on e.id = g.event_id
  where g.offline_id = old.id;
  if evs is null then return old; end if;
  raise exception 'contact is on a guest list' using errcode = 'FS409', detail = evs::text;
end $$;
revoke all on function private.offline_contact_guest_guard() from public, anon, authenticated;

create or replace trigger offline_contacts_guest_guard
  before delete on public.offline_contacts
  for each row execute function private.offline_contact_guest_guard();
