-- Deleting an account leaves a former member (ticket 27; Tim, 11 Dec 2026, adr/0002). Takes in the earlier account
-- deletion fix (11 Dec: consent rows, the business creator, the direct profile delete, the work-email trigger).
--
-- What a former member is: the member's own profiles row, kept, with deleted_at set and everything personal
-- emptied (names, handle, city, links, about, picture, card code), so that other people's records keep pointing at
-- it: who brought them in, shares, introductions, connections, connection requests, RSVPs, "met at", invites,
-- board and group places, posts, hosted events. deleting_at stays set too, so every filter that already hides an
-- account in its 30 days (the profiles read rule, search, contacts, following, card links, member lists) hides a
-- former member the same way. What tells the two apart is deleted_at (and first_name = '', which only a former member
-- may have): a hidden member can come back, a former member can't.
--
-- How a deletion runs: the sign-in user is deleted (the account-delete edge function's auth.admin.deleteUser, or a
-- delete in the dashboard). A trigger on auth.users runs private.make_former_member() first, in the same
-- transaction, so a deletion either happens whole or not at all. The profile no longer hangs off auth.users by a
-- foreign key (it used to cascade, taking every other person's history with it), and nothing may delete a profiles
-- row at all, so no ON DELETE rule on any foreign key to profiles runs any more.
--
-- Which rows go: private.former_member_rules lists every foreign key to profiles and says, for each, whether the
-- rows a former member's id sits in are the member's own (deleted: their notes, contacts, follows, settings, logs,
-- usage, work emails) or tie other people to them (kept). The rolled-back test fails when a foreign key to profiles
-- exists that the list doesn't name, so a new table has to be thought about.
--
-- A person who comes back gets a new sign-in, so a new id and a new profile: never their former member. Their
-- address's consent history (email_consents, kept by address) is linked to the new profile by profiles_link_consent,
-- as it was before; that is the address's record, not the former member's.
--
-- Hook points for the other deletion tickets are marked "ticket 28/29/30" inside make_former_member.

-- ---------- 1. consent rows keep the email and lose the link (earlier fix) ----------
alter table public.email_consents
  drop constraint if exists email_consents_profile_id_fkey,
  add constraint email_consents_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete set null;

-- ---------- 2. a business can outlive the member who created it (earlier fix) ----------
alter table public.businesses alter column created_by drop not null;

-- ---------- 3. no direct delete of a profile (earlier fix) ----------
-- profiles has no table-wide grants besides this DELETE (checked in information_schema.role_table_grants).
-- baseline: drops policy public.profiles.delete own profile
drop policy if exists "delete own profile" on public.profiles;
revoke delete on public.profiles from authenticated, anon;

-- ---------- 4. the former member's flag ----------
alter table public.profiles add column if not exists deleted_at timestamptz;
grant select (deleted_at) on public.profiles to authenticated;   -- set only by make_former_member
comment on column public.profiles.deleted_at is 'Set when the account was deleted: this row is a former member, kept emptied so other people''s history can point at it.';

-- An emptied first name is allowed only on a former member.
alter table public.profiles drop constraint if exists profiles_first_name_check;
alter table public.profiles add constraint profiles_first_name_check
  check ((length(first_name) >= 1 and length(first_name) <= 80) or (deleted_at is not null and first_name = ''));

-- A former member never comes back to life, and nothing personal can be written into one.
create or replace function private.former_member_stays() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'a profile is never deleted: deleting the account leaves a former member' using errcode = '42501';
  end if;
  if old.deleted_at is not null and (new.deleted_at is null or new.first_name <> '' or new.last_name <> ''
     or new.aka is not null or new.city is not null or new.roles is not null or new.company is not null
     or new.linkedin is not null or new.avatar_path is not null or new.about <> '{}'::jsonb or new.interests <> '{}'::text[]) then
    raise exception 'a former member can''t be changed' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.former_member_stays() from public, anon, authenticated;
drop trigger if exists former_member_stays on public.profiles;
create trigger former_member_stays before update or delete on public.profiles
  for each row execute function private.former_member_stays();

-- ---------- 5. the profile no longer goes with the sign-in ----------
-- baseline: drops constraint public.profiles.profiles_id_fkey
alter table public.profiles drop constraint if exists profiles_id_fkey;
-- What still ties a living member's profile to a real sign-in: the insert rule ("approved create own profile":
-- id = auth.uid()), and this trigger, which refuses any new profile, from any role, without a sign-in behind it.
create or replace function private.profile_has_sign_in() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from auth.users u where u.id = new.id) then
    raise exception 'a profile needs a sign-in' using errcode = '23503';
  end if;
  return new;
end $$;
revoke all on function private.profile_has_sign_in() from public, anon, authenticated;
drop trigger if exists profile_has_sign_in on public.profiles;
create trigger profile_has_sign_in before insert or update of id on public.profiles
  for each row execute function private.profile_has_sign_in();

-- ---------- 6. which rows go and which stay ----------
create table if not exists private.former_member_rules (
  tbl text not null,          -- schema.table
  col text not null,          -- the column pointing at profiles(id)
  action text not null check (action in ('delete', 'keep', 'special')),
  why text not null,
  primary key (tbl, col)
);
revoke all on private.former_member_rules from public, anon, authenticated;

insert into private.former_member_rules (tbl, col, action, why) values
  -- the member's own: deleted
  ('public.profile_private', 'id', 'delete', 'their private details: emails, channels, birthday, card switches'),
  ('public.member_prefs', 'id', 'delete', 'their screen settings'),
  ('public.contact_notes', 'owner', 'delete', 'notes they wrote about others'),
  ('public.contact_tags', 'owner', 'delete', 'tags they put on others'),
  ('public.saved_contacts', 'owner', 'delete', 'contacts they saved'),
  ('public.my_log_events', 'owner', 'delete', 'their own log of events'),
  ('public.met_at', 'owner', 'delete', 'their own "met at" records (other people''s records of meeting them stay)'),
  ('public.person_follows', 'follower', 'delete', 'people they followed'),
  ('public.conversations', 'owner', 'delete', 'their private conversation notes'),
  ('public.conversation_links', 'owner', 'delete', 'their private conversation notes'),
  ('public.reminders_sent', 'profile_id', 'delete', 'reminders sent to them'),
  ('public.work_emails', 'profile_id', 'delete', 'their work emails (the work card falls back, then stops with the account)'),
  ('public.visits', 'profile_id', 'delete', 'their usage'),
  ('public.activity', 'profile_id', 'delete', 'their usage'),
  ('public.feedback', 'profile_id', 'delete', 'feedback they sent, which can hold their details'),
  ('public.groups', 'owner', 'delete', 'their own groups'),
  ('public.group_optouts', 'profile_id', 'delete', 'their own setting'),
  ('public.hear_from', 'profile_id', 'delete', 'their own setting'),
  ('public.email_links', 'profile_id', 'delete', 'links in emails to them'),
  ('public.email_confirms', 'profile_id', 'delete', 'their email confirmations'),
  ('public.member_roles', 'profile_id', 'delete', 'roles they held'),
  ('public.business_follows', 'profile_id', 'delete', 'businesses they followed'),
  ('public.business_members', 'profile_id', 'delete', 'their team places (ending them is logged in team_places_ended)'),
  ('public.event_organizers', 'profile_id', 'delete', 'their rights to run events'),
  ('public.series_regulars', 'profile_id', 'delete', 'their place on a series'' regulars list'),
  ('public.board_requests', 'profile_id', 'delete', 'their own requests to join boards'),
  ('public.board_useful', 'profile_id', 'delete', 'their own marks'),
  ('public.board_favs', 'profile_id', 'delete', 'their own marks'),
  ('public.board_bells', 'profile_id', 'delete', 'their own alerts'),
  ('public.notifications', 'profile_id', 'delete', 'notifications to them'),
  ('public.wire_reach', 'profile_id', 'delete', 'their own wire data'),
  ('public.wire_issue_items', 'profile_id', 'delete', 'their own wire data'),
  ('public.wire_events', 'profile_id', 'delete', 'their own wire usage'),
  ('public.wire_reactions', 'profile_id', 'delete', 'their own wire data'),
  ('public.wire_prefs', 'profile_id', 'delete', 'their own setting'),
  ('public.wire_following_log', 'profile_id', 'delete', 'their own wire data'),
  ('public.wire_cover_reminders', 'profile_id', 'delete', 'reminders to them'),
  -- handled one by one in make_former_member
  ('public.email_consents', 'profile_id', 'special', 'kept by address, unlinked from the former member'),
  ('public.offline_contacts', 'owner', 'special', 'their typed-in contacts go, except guests still on an event''s guest list'),
  -- other people's history with them: kept, pointing at the former member
  ('public.profiles', 'brought_in_by', 'keep', 'who brought whom in'),
  ('public.signups', 'brought_by', 'keep', 'who brought whom in'),
  ('public.signups', 'decided_by', 'keep', 'who approved a sign-up'),
  ('public.connections', 'requester', 'keep', 'a connection'),
  ('public.connections', 'addressee', 'keep', 'a connection'),
  ('public.connections', 'face_owner', 'keep', 'a connection'),
  ('public.connection_requests', 'requester', 'keep', 'how a connection started'),
  ('public.connection_requests', 'addressee', 'keep', 'how a connection started'),
  ('public.contact_notes', 'contact', 'keep', 'what someone else wrote about them (ticket 29)'),
  ('public.contact_tags', 'contact', 'keep', 'what someone else wrote about them (ticket 29)'),
  ('public.saved_contacts', 'member', 'keep', 'someone else''s contact (ticket 29)'),
  ('public.events', 'host_id', 'keep', 'the event and its guests (ticket 30 hands it on)'),
  ('public.event_series', 'host_id', 'keep', 'the series and its guests (ticket 30 hands it on)'),
  ('public.rsvps', 'profile_id', 'keep', 'counted on the event, without a name'),
  ('public.met_at', 'member_id', 'keep', 'someone else met them there'),
  ('public.person_follows', 'followed', 'keep', 'someone else''s follow'),
  ('public.introductions', 'introducer', 'keep', 'an introduction'),
  ('public.introductions', 'person_a', 'keep', 'an introduction'),
  ('public.introductions', 'person_b', 'keep', 'an introduction'),
  ('public.cards', 'profile_id', 'keep', 'shares, opens and sign-ups point at the card; its link stops with the account'),
  ('public.card_shares', 'sharer_id', 'keep', 'who shared a card, and who joined or connected through it'),
  ('public.card_opens', 'viewer_id', 'keep', 'a card open'),
  ('public.groups', 'created_by', 'keep', 'who made a business group'),
  ('public.group_members', 'profile_id', 'keep', 'someone else''s group'),
  ('public.group_members', 'added_by', 'keep', 'who added whom'),
  ('public.event_invites', 'profile_id', 'keep', 'who invited whom'),
  ('public.event_invites', 'invited_by', 'keep', 'who invited whom'),
  ('public.guest_invites', 'invited_by', 'keep', 'who invited whom'),
  ('public.email_blocks', 'cleared_by', 'keep', 'who did what, for the record'),
  ('public.member_roles', 'granted_by', 'keep', 'who did what, for the record'),
  ('public.member_roles_log', 'profile_id', 'keep', 'the roles log'),
  ('public.member_roles_log', 'by', 'keep', 'the roles log'),
  ('public.boards', 'created_by', 'keep', 'who made a board'),
  ('public.board_members', 'profile_id', 'keep', 'who brought whom onto a board'),
  ('public.board_members', 'brought_by', 'keep', 'who brought whom onto a board'),
  ('public.board_members', 'made_moderator_by', 'keep', 'who did what, for the record'),
  ('public.board_requests', 'decided_by', 'keep', 'who did what, for the record'),
  ('public.board_invites', 'profile_id', 'keep', 'who invited whom'),
  ('public.board_invites', 'invited_by', 'keep', 'who invited whom'),
  ('public.board_posts', 'author', 'keep', 'posts stay, shown as by a former member'),
  ('public.board_posts', 'hidden_by', 'keep', 'who did what, for the record'),
  ('public.board_posts', 'pinned_by', 'keep', 'who did what, for the record'),
  ('public.board_replies', 'author', 'keep', 'replies stay, shown as by a former member'),
  ('public.board_replies', 'hidden_by', 'keep', 'who did what, for the record'),
  ('public.board_mentions', 'profile_id', 'keep', 'part of someone else''s post'),
  ('public.board_mentions', 'by', 'keep', 'part of a post'),
  ('public.board_reports', 'reporter', 'keep', 'a report the moderators act on'),
  ('public.board_reports', 'resolved_by', 'keep', 'who did what, for the record'),
  ('public.notifications', 'actor', 'keep', 'someone else''s notification'),
  ('public.board_tags', 'created_by', 'keep', 'who did what, for the record'),
  ('public.board_tag_links', 'added_by', 'keep', 'who did what, for the record'),
  ('public.board_bells', 'person_id', 'keep', 'someone else''s alert'),
  ('public.business_inbox', 'from_profile', 'keep', 'a business''s inbox'),
  ('public.business_inbox', 'handled_by', 'keep', 'who did what, for the record'),
  ('public.business_inbox_notes', 'author', 'keep', 'a business''s own notes'),
  ('public.business_contacts', 'member_id', 'keep', 'a business''s record of how they met'),
  ('public.business_contacts', 'added_by', 'keep', 'who added whom'),
  ('public.business_contacts', 'removed_by', 'keep', 'who did what, for the record'),
  ('public.business_notes', 'member_id', 'keep', 'a business''s own notes'),
  ('public.business_notes', 'author', 'keep', 'a business''s own notes'),
  ('public.business_imports', 'imported_by', 'keep', 'who did what, for the record'),
  ('public.businesses', 'created_by', 'keep', 'who made a business (ticket 30 hands it on)'),
  ('public.team_invites', 'profile_id', 'keep', 'a business''s invite record'),
  ('public.team_invites', 'invited_by', 'keep', 'a business''s invite record'),
  ('public.team_invites', 'answered_by', 'keep', 'a business''s invite record'),
  ('public.team_places_ended', 'profile_id', 'keep', 'a team place that ended'),
  ('public.team_places_ended', 'ended_by', 'keep', 'who did what, for the record'),
  ('public.wire_senders', 'profile_id', 'keep', 'a wire sender'),
  ('public.wire_senders', 'brought_in_by', 'keep', 'who brought whom in'),
  ('public.wire_senders', 'decided_by', 'keep', 'who did what, for the record'),
  ('public.wire_inbound', 'decided_by', 'keep', 'who did what, for the record'),
  ('public.wire_inbound', 'forwarded_by', 'keep', 'who did what, for the record'),
  ('public.wire_business_settings', 'updated_by', 'keep', 'who did what, for the record'),
  ('public.wire_audience_addresses', 'created_by', 'keep', 'who did what, for the record'),
  ('public.wire_audience_addresses', 'off_by', 'keep', 'who did what, for the record'),
  ('public.wire_promos', 'created_by', 'keep', 'who did what, for the record'),
  ('public.wire_promos', 'edited_by', 'keep', 'who did what, for the record'),
  ('public.wire_promos', 'forwarded_by', 'keep', 'who did what, for the record'),
  ('public.wire_promos', 'published_by', 'keep', 'who did what, for the record'),
  ('public.wire_promos', 'taken_down_by', 'keep', 'who did what, for the record'),
  ('public.wire_promo_tags', 'confirmed_by', 'keep', 'who did what, for the record'),
  ('public.wire_disco_playlists', 'decided_by', 'keep', 'who did what, for the record'),
  ('public.wire_settings', 'updated_by', 'keep', 'who did what, for the record'),
  ('public.wire_settings', 'weekly_by', 'keep', 'who did what, for the record'),
  ('public.wire_audit', 'actor', 'keep', 'the wire audit log'),
  ('public.wire_shares', 'profile_id', 'keep', 'who shared a promo, and who joined through it'),
  ('public.wire_notes', 'profile_id', 'keep', 'a note to a business, kept like a board post'),
  ('public.wire_notes', 'hidden_by', 'keep', 'who did what, for the record'),
  ('public.wire_claims', 'claimant', 'keep', 'a claim a business decided on'),
  ('public.wire_claims', 'consent_by', 'keep', 'who did what, for the record'),
  ('public.wire_claims', 'decided_by', 'keep', 'who did what, for the record'),
  ('public.wire_covers', 'picked_by', 'keep', 'who did what, for the record')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 7. the one function a deletion goes through ----------
create or replace function private.make_former_member(p_uid uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  perform 1 from public.profiles where id = p_uid and deleted_at is null for update;
  if not found then return; end if;   -- no profile, or already a former member

  -- ticket 30: hand events, series and businesses on (today: business events to another admin)
  perform public.prepare_account_delete(p_uid);

  -- flagged first, so every trigger below can tell the account is going (private.is_going)
  update public.profiles set deleted_at = now(), deleting_at = coalesce(deleting_at, now()) where id = p_uid;

  -- consent history is the address's: kept, unlinked
  update public.email_consents set profile_id = null where profile_id = p_uid;
  -- typed-in contacts go, except a guest still on an event's guest list (that list is the event's history)
  delete from public.offline_contacts o where o.owner = p_uid
    and not exists (select 1 from public.guest_invites g where g.offline_id = o.id);

  -- ticket 29: other members' contacts of this person ("no longer on the app") go here

  for r in select tbl, col from private.former_member_rules where action = 'delete' order by tbl, col loop
    if to_regclass(r.tbl) is not null then
      execute format('delete from %s where %I = $1', r.tbl, r.col) using p_uid;
    end if;
  end loop;

  -- ticket 28: the sign-up record (scrambled email, approved false) and pointers with no foreign key go here

  -- emptied: nothing personal left on the row
  update public.profiles set
    handle = 'gone_' || substr(md5(gen_random_uuid()::text), 1, 20),
    first_name = '', last_name = '', aka = null, city = null, roles = null, company = null, linkedin = null,
    about = '{}'::jsonb, interests = '{}'::text[], host_interest = null, share_interest = null, timezone = null,
    locale = 'en', avatar_path = null, card_photo = false, card_token = gen_random_uuid(),
    searchable = false, auto_accept = false, pass_on = false, onboard_started_at = null
  where id = p_uid;
  delete from private.search_text where kind = 'profile' and key = p_uid;
  update public.cards set removed_at = coalesce(removed_at, now()) where profile_id = p_uid;
end $$;
revoke all on function private.make_former_member(uuid) from public, anon, authenticated;

-- true while an account is being deleted, and for good after: guards that let a deletion through use this
create or replace function private.is_going(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.profiles p where p.id = p_uid and p.deleted_at is null)
$$;
revoke all on function private.is_going(uuid) from public, anon, authenticated;

-- the sign-in goes: the former member is made first, in the same transaction
create or replace function private.auth_user_deleting() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.make_former_member(old.id);
  return old;
end $$;
revoke all on function private.auth_user_deleting() from public, anon, authenticated;
drop trigger if exists auth_user_deleting on auth.users;
create trigger auth_user_deleting before delete on auth.users
  for each row execute function private.auth_user_deleting();

-- ---------- 8. guards that let a deletion through ----------
-- consent rows: unlinking is allowed only once the account is going (earlier fix, now "going" not "gone")
create or replace function private.email_consents_append_only() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE'
     and (new.id, new.email, new.scope, new.granted, new.source, new.wording, new.created_at)
         is not distinct from (old.id, old.email, old.scope, old.granted, old.source, old.wording, old.created_at) then
    -- linking a sign-up's rows to the profile it became
    if old.profile_id is null and new.profile_id is not null then return new; end if;
    -- the account is being deleted: the row stays, without the link
    if old.profile_id is not null and new.profile_id is null and private.is_going(old.profile_id) then return new; end if;
  end if;
  raise exception 'email_consents is append-only';
end $$;
revoke all on function private.email_consents_append_only() from public, anon, authenticated;

-- the work-email trigger steps aside when the account is going (earlier fix): there is nothing to mark, since the
-- cards are marked removed by make_former_member
create or replace function private.cards_for_work_email() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if TG_OP = 'INSERT' then
    insert into public.cards (profile_id, work_email_id, kind) values (NEW.profile_id, NEW.id, 'work') on conflict do nothing;
    return null;
  end if;
  if private.is_going(OLD.profile_id) then return OLD; end if;   -- the account is going
  update public.cards set removed_at = now() where work_email_id = OLD.id;   -- before delete: mark it, the link falls back to personal
  return OLD;
end $$;
revoke all on function private.cards_for_work_email() from public, anon, authenticated;

-- ---------- 9. the daily job never picks a former member up again ----------
create or replace function public.accounts_due_for_delete()
returns setof uuid language sql stable security definer set search_path = ''
as $$ select id from public.profiles where deleting_at < now() - interval '30 days' and deleted_at is null $$;
revoke all on function public.accounts_due_for_delete() from public, anon, authenticated;
grant execute on function public.accounts_due_for_delete() to service_role;

-- ---------- 10. which of these people are former members ----------
-- For the app: a former member's row can't be read (like a hidden one), so a line of history asks this to say
-- "a former member" rather than nothing. Answers only for former members, never for hidden ones (they may come back).
create or replace function public.former_members(p_ids uuid[])
returns setof uuid language sql stable security definer set search_path = '' as $$
  select p.id from public.profiles p
  where (select private.is_member()) and p.id = any(p_ids[1:500]) and p.deleted_at is not null
$$;
revoke all on function public.former_members(uuid[]) from public, anon;
grant execute on function public.former_members(uuid[]) to authenticated;
