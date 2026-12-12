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
-- Which rows go: private.former_member_rules lists every foreign key to profiles (131 on 12 Dec 2026, 132 with ticket 14's event_organizers.added_by) and says, for
-- each, whether the rows a former member's id sits in are the member's own (delete: their notes, contacts, follows,
-- settings, logs, usage), their own but pointed at by someone else's record (special: kept, emptied of anything
-- personal, so no ON DELETE SET NULL or CASCADE ever blanks another person's row), or tie other people to them
-- (keep). The rolled-back test fails when a foreign key to profiles exists that the list doesn't name, so a new table
-- has to be thought about, and when deleting changes any row that isn't the member's own.
--
-- Mentions of the member in other people's board posts and replies (@[Name](m:<id>)) keep the id and lose the name:
-- @[~](m:<id>), which the app shows as "a former member"; the copy in a business's inbox becomes @~ the same way.
--
-- A former member's row can't be changed by anyone but make_former_member (it sets fs.former_member for its own
-- transaction), and a former member's sign-in token, valid until it runs out, no longer counts as a member's
-- (private.is_member). Their old handle is kept only as a hash in private.retired_handles, and no one can take it again.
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

-- A former member never comes back to life and can't be changed at all, and no one is made one, except by
-- make_former_member, which sets fs.former_member to the id for its own transaction while it works. Members can't set
-- it: they reach the database only through the API, which runs no SET. (A migration that backfills profiles must skip
-- former members: where deleted_at is null.)
create or replace function private.former_member_stays() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'a profile is never deleted: deleting the account leaves a former member' using errcode = '42501';
  end if;
  if (old.deleted_at is not null or new.deleted_at is distinct from old.deleted_at)
     and coalesce(current_setting('fs.former_member', true), '') <> old.id::text then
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

-- ---------- 5b. an old handle is never taken again ----------
-- A former member's handle is kept only as a one-way hash (sha256 of the lower-case handle), closed to everyone, so a
-- link or mention someone saved can never lead to a different person. The person themselves, joining again, picks a
-- new one too. Handles starting gone_ are the former members' own. Refused as "taken" (23505), which the app already says.
create table if not exists private.retired_handles (
  hash text primary key,
  retired_at timestamptz not null default now()
);
revoke all on private.retired_handles from public, anon, authenticated;
comment on table private.retired_handles is 'Handles of former members, as sha256(lower(handle)) in hex. Never given out again.';

create or replace function private.handle_not_retired() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.deleted_at is null and (tg_op = 'INSERT' or new.handle is distinct from old.handle)
     and (lower(new.handle) like 'gone\_%'
          or exists (select 1 from private.retired_handles r where r.hash = encode(sha256(convert_to(lower(new.handle), 'UTF8')), 'hex'))) then
    raise exception 'that handle is taken' using errcode = '23505';
  end if;
  return new;
end $$;
revoke all on function private.handle_not_retired() from public, anon, authenticated;
drop trigger if exists handle_not_retired on public.profiles;
create trigger handle_not_retired before insert or update of handle on public.profiles
  for each row execute function private.handle_not_retired();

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
  ('public.visits', 'profile_id', 'delete', 'their usage'),
  ('public.activity', 'profile_id', 'delete', 'their usage'),
  ('public.feedback', 'profile_id', 'delete', 'feedback they sent, which can hold their details'),
  ('public.group_optouts', 'profile_id', 'delete', 'their own setting'),
  ('public.hear_from', 'profile_id', 'delete', 'their own setting'),
  ('public.email_links', 'profile_id', 'delete', 'links in emails to them'),
  ('public.email_confirms', 'profile_id', 'delete', 'their email confirmations'),
  ('public.member_roles', 'profile_id', 'delete', 'roles they held'),
  ('public.business_follows', 'profile_id', 'delete', 'businesses they followed'),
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
  ('public.offline_contacts', 'owner', 'special', 'their typed-in contacts go, except one another person''s record points at (a guest list, a business contact, someone else''s group): kept with the name and email only'),
  ('public.work_emails', 'profile_id', 'special', 'kept without the address or title: connections made through that face, and its card, point at it'),
  ('public.groups', 'owner', 'special', 'kept without its name or members: invites, board places and business contacts made through the group point at it'),
  ('public.business_members', 'profile_id', 'special', 'their team places end through private.team_place_end, which records them in team_places_ended'),
  ('public.wire_senders', 'profile_id', 'special', 'their own sender address: kept without the address or name, since promos, claims and sign-ups point at it'),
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
  ('public.event_organizers', 'added_by', 'keep', 'who made whom an organizer (ticket 14); their own place goes with the delete rule on profile_id'),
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
declare r record; v_handle text; v_names text[]; v_posts uuid[]; v_replies uuid[]; v_name text; v_addrs text[];
  v_mention text := '@\[[^\]\n]{1,120}\]\(m:' || p_uid::text || '\)';
  v_marker text := '@[~](m:' || p_uid::text || ')';
begin
  select handle into v_handle from public.profiles where id = p_uid and deleted_at is null for update;
  if not found then return; end if;   -- no profile, or already a former member
  perform set_config('fs.former_member', p_uid::text, true);   -- the guard on profiles lets this, and only this, write the row

  -- ticket 30: hand events, series and businesses on (today: business events to another admin)
  perform public.prepare_account_delete(p_uid);

  -- flagged first, so every trigger below can tell the account is going (private.is_going)
  update public.profiles set deleted_at = now(), deleting_at = coalesce(deleting_at, now()) where id = p_uid;

  -- team places end the recorded way (team_places_ended; the invites they sent close with them), and invites to them close
  for r in select business_id from public.business_members where profile_id = p_uid loop
    perform private.team_place_end(r.business_id, p_uid, 'left');
  end loop;
  update public.team_invites set answer = 'expired', answered_at = now() where profile_id = p_uid and answer is null;

  -- requests still waiting, either way, end the way the app ends them: one they sent is withdrawn, one sent to them is
  -- declined. The request row (who asked whom, when) stays; the pending connection goes, so nothing is left to accept.
  update public.connection_requests q set outcome = case when q.requester = p_uid then 'withdrawn' else 'declined' end, outcome_at = now()
  where q.outcome is null and p_uid in (q.requester, q.addressee)
    and not exists (select 1 from public.connections c where c.id = q.connection_id and c.status = 'accepted');
  delete from public.connections where status = 'pending' and p_uid in (requester, addressee);

  -- consent history is the address's: kept, unlinked
  update public.email_consents set profile_id = null where profile_id = p_uid;

  -- mail that is theirs: forwarded by them, sent from an address that was theirs (sign-in, work emails, their own
  -- sender), or from their own sender whoever forwarded it. Structured fields that name the forwarder go (the address
  -- and name it came from, their note above it); the stored email's own text (subject, parsed copy) is left as it is
  -- (Tim, 12 Dec: deleting removes their current information, it doesn't scrub every trace from history). The venue's
  -- own address, in forward and on its sender row, stays. The note goes where they wrote it: mail forwarded by them,
  -- or sent from an address of theirs (the parser sets forwarded_by only for an address it knew at the time). On a row
  -- that is theirs only through their sender, someone else forwarded it and the note is that person's words: text
  -- others wrote is not edited. The note is decided in the same update, from the row's old from_address. Only column updates and a key removal, and never allowed to stop a deletion.
  begin
    select array_agg(distinct lower(e)) into v_addrs from (
      select u.email e from auth.users u where u.id = p_uid
      union all select we.email from public.work_emails we where we.profile_id = p_uid
      union all select pp.work_email from public.profile_private pp where pp.id = p_uid
      union all select ws.address from public.wire_senders ws where ws.profile_id = p_uid) q where e like '%@%';
    update public.wire_inbound set from_address = null, from_name = null,
      forward = case when forwarded_by = p_uid or lower(from_address) = any (coalesce(v_addrs, '{}'))
                     then forward - 'note' else forward end
    where forwarded_by = p_uid or lower(from_address) = any (coalesce(v_addrs, '{}'))
       or sender_id in (select ws.id from public.wire_senders ws where ws.profile_id = p_uid);
  exception when others then
    raise warning 'make_former_member: forwarded mail not emptied for % (%)', p_uid, sqlerrm;
  end;

  -- typed-in contacts: one that another person's record points at (an event's guest list, a business contact, someone
  -- else's group) stays with what that record needs, the name and email; the rest go
  update public.offline_contacts o set company = null, roles = null, links = '[]'::jsonb, notes = null
  where o.owner = p_uid
    and (exists (select 1 from public.guest_invites g where g.offline_id = o.id)
         or exists (select 1 from public.business_contacts c where c.offline_id = o.id)
         or exists (select 1 from public.group_members gm join public.groups gr on gr.id = gm.group_id
                    where gm.offline_id = o.id and gr.owner is distinct from p_uid));
  delete from public.offline_contacts o where o.owner = p_uid
    and not exists (select 1 from public.guest_invites g where g.offline_id = o.id)
    and not exists (select 1 from public.business_contacts c where c.offline_id = o.id)
    and not exists (select 1 from public.group_members gm join public.groups gr on gr.id = gm.group_id
                    where gm.offline_id = o.id and gr.owner is distinct from p_uid);

  -- their own groups: kept without a name or members, since invites, board places and business contacts made
  -- through a group point at it
  delete from public.group_members where group_id in (select id from public.groups where owner = p_uid);
  update public.groups set name = '-', updated_at = now() where owner = p_uid;

  -- their work emails: kept without the address, since connections made through that face and its card point at it
  update public.work_emails set email = 'former-' || substr(md5(id::text), 1, 16) || '@former.invalid', title = null
  where profile_id = p_uid;

  -- their own sender address: kept without the address or name (promos, claims and sign-ups point at it), and the
  -- copies of the address on mail that came in from it and on claims in a business's inbox go with it
  update public.wire_senders set address = 'former-' || substr(md5(id::text), 1, 16) || '@former.invalid',
    domain = 'former.invalid', display_name = null, claim_token_hash = null, claim_token_expires_at = null
  where profile_id = p_uid;
  update public.wire_inbound i set from_address = s.address, from_name = null
  from public.wire_senders s where s.id = i.sender_id and s.profile_id = p_uid;
  update public.business_inbox b set excerpt = s.address
  from public.wire_claims c join public.wire_senders s on s.id = c.sender_id
  where b.claim_id = c.id and b.kind = 'wire_claim' and s.profile_id = p_uid;

  -- ticket 29: other members' contacts of this person ("no longer on the app") go here

  for r in select tbl, col from private.former_member_rules where action = 'delete' order by tbl, col loop
    if to_regclass(r.tbl) is not null then
      execute format('delete from %s where %I = $1', r.tbl, r.col) using p_uid;
    end if;
  end loop;

  -- mentions of them in other people's posts and replies keep the id and lose the name; a business's inbox copy too
  select array_agg(id) into v_posts from public.board_posts where body ~ v_mention;
  select array_agg(id) into v_replies from public.board_replies where body ~ v_mention;
  select array_agg(distinct m[1]) into v_names from (
    select regexp_matches(body, '@\[([^\]\n]{1,120})\]\(m:' || p_uid::text || '\)', 'g') m from public.board_posts where id = any (coalesce(v_posts, '{}'))
    union all
    select regexp_matches(body, '@\[([^\]\n]{1,120})\]\(m:' || p_uid::text || '\)', 'g') from public.board_replies where id = any (coalesce(v_replies, '{}'))) q;
  update public.board_posts set body = regexp_replace(body, v_mention, v_marker, 'g') where id = any (coalesce(v_posts, '{}'));
  update public.board_replies set body = regexp_replace(body, v_mention, v_marker, 'g') where id = any (coalesce(v_replies, '{}'));
  foreach v_name in array coalesce(v_names, '{}') loop
    update public.business_inbox set excerpt = replace(excerpt, '@' || v_name, '@~')
    where kind = 'board_mention' and excerpt is not null
      and ((post_id = any (coalesce(v_posts, '{}')) and reply_id is null) or reply_id = any (coalesce(v_replies, '{}')));
  end loop;

  -- ticket 28: the sign-up record (scrambled email, approved false) and pointers with no foreign key go here

  -- the old handle is retired for good, as a hash
  insert into private.retired_handles (hash) values (encode(sha256(convert_to(lower(v_handle), 'UTF8')), 'hex')) on conflict do nothing;

  -- emptied: nothing personal left on the row
  update public.profiles set
    handle = 'gone_' || substr(md5(gen_random_uuid()::text), 1, 20),
    first_name = '', last_name = '', aka = null, city = null, roles = null, company = null, linkedin = null,
    about = '{}'::jsonb, interests = '{}'::text[], host_interest = null, share_interest = null, timezone = null,
    locale = 'en', avatar_path = null, card_photo = false, card_token = gen_random_uuid(),
    searchable = false, auto_accept = false, pass_on = false, onboard_started_at = null
  where id = p_uid;
  update public.cards set removed_at = coalesce(removed_at, now()) where profile_id = p_uid;
  -- last, after every update above has run its search trigger: nothing of theirs stays in the search index
  delete from private.search_text where owner = p_uid or (kind = 'profile' and key = p_uid);

  perform set_config('fs.former_member', '', true);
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

-- the guest-list guard on typed-in contacts (20261211233350): its "the profile is already gone, so this is the
-- cascade" step can no longer happen, since a profile is never deleted; make_former_member keeps every contact on a
-- guest list. Same function, with that step saying so.
create or replace function private.offline_contact_guest_guard()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare evs jsonb;
begin
  -- an account being deleted: make_former_member deletes only contacts no guest list holds, so let it through
  if private.is_going(old.owner) then return old; end if;
  select jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations, 'starts_at', e.starts_at)
                   order by e.starts_at desc)
    into evs
  from public.guest_invites g join public.events e on e.id = g.event_id
  where g.offline_id = old.id;
  if evs is null then return old; end if;
  raise exception 'contact is on a guest list' using errcode = 'FS409', detail = evs::text;
end $$;
revoke all on function private.offline_contact_guest_guard() from public, anon, authenticated;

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

-- ---------- 11. a deleted member's token is no longer a member's ----------
-- An access token stays valid until it runs out (up to an hour) after the sign-in is deleted. Every read rule that asks
-- "is this a member?" now says no for it, so it sees what a stranger sees; and it can't write its own row back
-- (former_member_stays). Same function as 20261211233427_members_only_reads.sql, with deleted_at added.
create or replace function private.is_member()
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.profiles p where p.id = (select auth.uid()) and p.deleted_at is null) $$;
revoke all on function private.is_member() from public, anon;
grant execute on function private.is_member() to authenticated;   -- read rules run as the member

-- ---------- 12. a deleted member's token can change nothing through the API ----------
-- Read rules already treat it as a stranger's (section 11), but rules and functions that check only auth.uid() would
-- still let it write until it runs out. Rather than add a check to every rule and function, one gate runs before every
-- API request (PostgREST's db_pre_request, set on the authenticator role it signs in as): a token whose member is a
-- former member is refused outright. Strangers and the service role carry no member id, so
-- they pass; a signed-in request costs one primary-key lookup on profiles. Card, event and join links are strangers' or members' requests, so
-- they pass as before. (Storage uploads don't go through it: ticket 28/30 territory, noted on the board.)
create or replace function public.api_request_gate() returns void
language plpgsql stable security definer set search_path = '' as $$
declare gone boolean := false;
begin
  -- Fails open: it refuses one case only, a signed-in request whose member is a former member. Anything odd (no
  -- claims, a sub that isn't a uuid, a lookup error, no profile) lets the request through, so the gate itself can
  -- never stop a card or event link.
  begin
    gone := exists (select 1 from public.profiles p
                    where p.id = (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
                      and p.deleted_at is not null);
  exception when others then gone := false;
  end;
  if gone then
    raise exception 'this account was deleted' using errcode = '42501';
  end if;
end $$;
revoke all on function public.api_request_gate() from public;
-- PostgREST runs it as the request's role: every role authenticator can switch to (anon, authenticated, service_role)
grant execute on function public.api_request_gate() to anon, authenticated, service_role;
-- Before dropping or renaming this function, reset the setting first (supabase/BY_HAND.md): while it names a missing
-- function, every API call fails for everyone.
alter role authenticator set pgrst.db_pre_request = 'public.api_request_gate';
notify pgrst, 'reload config';

-- ---------- 13. link_health() watches the gate's setting ----------
-- If the function the API's pre-request setting names were ever missing, or an API role couldn't run it, every API
-- call would fail, card and event links included. link_health() (the smoke test and the live check) now says so.
-- Patched in place, like link_health_hidden.sql, so the rest of the function stays exactly as it is.
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
begin
  if position('pre-request function' in d) = 0 then
    if position('  res := jsonb_build_object(''ok'', cardinality(problems) = 0' in d) = 0 then raise exception 'link_health: result pattern not found'; end if;
    d := replace(d, '  res := jsonb_build_object(''ok'', cardinality(problems) = 0',
'  declare pre text; f regprocedure; begin
    select substr(cfg, length(''pgrst.db_pre_request='') + 1) into pre
    from pg_roles, unnest(rolconfig) cfg where rolname = ''authenticator'' and cfg like ''pgrst.db_pre_request=%'';
    if pre is not null then
      n := n + 1;
      f := to_regprocedure(pre || ''()'');
      if f is null then problems := problems || text ''the API pre-request function is missing'';
      elsif exists (select 1 from unnest(array[''anon'', ''authenticated'', ''service_role'']) ro where not has_function_privilege(ro, f, ''execute'')) then
        problems := problems || text ''an API role cannot run the pre-request function''; end if;
    end if;
  exception when others then problems := problems || (''pre-request check broke: '' || sqlerrm);
  end;
  res := jsonb_build_object(''ok'', cardinality(problems) = 0');
    execute d;
  end if;
end $patch$;
