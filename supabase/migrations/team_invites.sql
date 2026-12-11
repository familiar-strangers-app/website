-- Ticket 12 (review fixes, B 4): joining a business's team needs a yes.
-- Spec: vault App/Tickets/review-fixes/spec.md, "Team places need a yes (B 4)", "The role on a business link (NP 6)",
-- choices 4, 16 and 24.
--
-- What changes
--   * team_invites (new): a business's admin invites a member to its team and proposes a role (the free-text "what I
--     do here", up to 120 characters, the same field as business_members.title). The member accepts or declines.
--     Each row records who invited, to which business, the proposed role, when (the database's clock), and the answer
--     ('accepted', 'declined', 'withdrawn' by an admin, or 'expired') with who gave it and when. Nothing is deleted: a declined or
--     withdrawn invite stays as a dated row. At most one invite waits per business and member. Members can't read or
--     write the table; it is reached only through the functions below. The member's or the business's going removes
--     the rows (as every other per-member record today); an inviter's going keeps the row and forgets who invited.
--   * Nothing about the member changes until they accept: they aren't on business_members, so they aren't on the team,
--     in its business network, its staff checks or invite_check's "team".
--   * business_members: members lose the direct INSERT and DELETE, and UPDATE narrows to the column `role` (Make admin
--     / Remove admin keep working as today). Before this, the table-wide UPDATE let an admin move a row to another
--     member (profile_id), which was the same hole by another door. The policies "admins add team" and "admins remove
--     team or leave" go with their grants. Reading stays as it was ("members read teams": a team place is public
--     once the member said yes).
--   * Joining, leaving and removing go through security-definer functions:
--       team_invite(p_business, p_profile, p_title)  admin: invite, with a note in the member's Updates ('team_invite')
--       team_invite_withdraw(p_invite)                admin: withdraw an invite still waiting
--       team_invites_waiting(p_business)              admin: the invites still waiting, with who they're for
--       my_team_invites()                             member: my invites still waiting
--       team_invite_answer(p_invite, p_accept)        member: accept (joins as 'team' with the proposed role) or decline
--       team_leave(p_business)                        member: take myself off a team
--       team_remove(p_business, p_profile)            admin: take someone else off the team
--     Leaving and removing both end the place through private.team_place_end(), the one spot ticket 48 changes to keep
--     a left date instead of deleting the row.
--   * Who can't be invited (the answer is 'unavailable', one word for every reason so the business learns nothing
--     more): a member who took themselves out of the business (group_optouts, written by leave_business_groups, Settings
--     "Remove me"), a member who stopped it (muted its invites or everything in hear_from; a follower who only turned
--     event invites off is not stopped for this) or muted the inviter as a person, a member being deleted, the office
--     account. Per business and person, whatever closed the last invite: 30 days after a decline or after they left
--     the team, 7 days after an invite was withdrawn or expired; being removed by an admin keeps no wait. Per inviter
--     and member, across all the inviter's businesses: at most 2 open invites, and none for 30 days after the member
--     declined one of theirs. Someone already on the team gets 'on_team'; an invite already waiting gets 'waiting'. A
--     business, and an inviter, can send 20 invites a day ('daily_limit', its own plain message). The switch "Let
--     businesses I'm linked to add me" (business_groups) covers being added to contacts and groups without asking; an
--     invite asks, so it doesn't apply here.
--   * An invite stays open for 30 days, and only while whoever sent it is still an admin of the business. After that
--     it is closed for good as 'expired' with its time (at the moment the sender stops being an admin, through a
--     trigger on business_members; otherwise when it's next read), drops out of both waiting lists, and its note leaves
--     the member's Updates, as a withdrawn invite's does. A closed invite never reopens.
--   * team_places_ended (new): who left a team or was taken off it, how ('left' or 'removed'), by whom and when.
--     Closed to members like team_invites.
--   * A business always keeps an admin: a trigger refuses a signed-in member's update that would take the last
--     admin's role away. team_leave, team_remove and that trigger take one lock per business (private.team_lock)
--     before counting admins, so two changes at once can't leave none. Account deletion removes team rows by DELETE
--     and isn't touched (a business whose only admin deletes is the deletion tickets' job).
--   * business_network(b): 'intros' now lists only introductions made through the business: by a team member, between
--     two people that member is connected with through one of the business's work faces (the same links the network's
--     'faced' list shows). A team member's other introductions are no longer visible to the business. Everything else
--     the function returns is unchanged.
--   * private.may_make_business(p_profile): the one check for "may this member make a business" (true for every member
--     today; plans will be asked here later). The policy "members create businesses" (the only way a business or an
--     office is made) now calls it. Making a business still makes its creator the first admin without an invite
--     (public.businesses_after_insert(), a security-definer trigger: unchanged).
--   * notifications.kind gains 'team_invite' (business_id = the business, actor = who invited, detail = { invite, title }).
--
-- The front end in main before this ships inserts and deletes business_members rows directly (the Team screen's Add and
-- Remove). Between this migration and the new front end those two refuse with "permission denied" (42501), which the
-- screen shows as its usual error; nothing else it does changes. Make admin / Remove admin, every read of
-- business_members, business_network and making a business keep working.
-- Safe to run twice.

-- 1. The invites, and the record of team places that ended ------------------------------------------------------------
create table if not exists public.team_invites (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  invited_by uuid references public.profiles(id) on delete set null,
  title text check (title is null or length(title) <= 120),
  created_at timestamptz not null default now(),
  answer text check (answer in ('accepted', 'declined', 'withdrawn', 'expired')),
  answered_at timestamptz,
  answered_by uuid references public.profiles(id) on delete set null,
  constraint team_invites_answer_dated check ((answer is null) = (answered_at is null))
);
create index if not exists team_invites_business_idx on public.team_invites (business_id, created_at desc);
create index if not exists team_invites_profile_idx on public.team_invites (profile_id, created_at desc);
create index if not exists team_invites_invited_by_idx on public.team_invites (invited_by, created_at desc);
create index if not exists team_invites_answered_by_idx on public.team_invites (answered_by);
create unique index if not exists team_invites_one_waiting on public.team_invites (business_id, profile_id) where answer is null;
alter table public.team_invites enable row level security;
revoke all on public.team_invites from public, anon, authenticated;

-- Who left a team or was taken off it, when, and by whom. Written only by private.team_place_end().
create table if not exists public.team_places_ended (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  how text not null check (how in ('left', 'removed')),
  ended_by uuid references public.profiles(id) on delete set null,
  ended_at timestamptz not null default now()
);
create index if not exists team_places_ended_business_idx on public.team_places_ended (business_id, profile_id, ended_at desc);
create index if not exists team_places_ended_profile_idx on public.team_places_ended (profile_id);
create index if not exists team_places_ended_ended_by_idx on public.team_places_ended (ended_by);
alter table public.team_places_ended enable row level security;
revoke all on public.team_places_ended from public, anon, authenticated;

-- 2. Notes: a new kind -------------------------------------------------------------------------------------------------
alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind = any (array['board_mention', 'board_reply', 'board_answer',
  'board_request', 'board_approved', 'board_invite', 'board_report', 'business_mention', 'business_claim', 'wire_cover_due',
  'holiday_over', 'team_invite']));

-- 3. The team table: no direct joining or leaving ----------------------------------------------------------------------
revoke insert, update, delete on public.business_members from authenticated, anon;
grant update (role) on public.business_members to authenticated;
-- baseline: drops policy public.business_members.admins add team
drop policy if exists "admins add team" on public.business_members;
-- baseline: drops policy public.business_members.admins remove team or leave
drop policy if exists "admins remove team or leave" on public.business_members;

-- 4. "May this member make a business" ---------------------------------------------------------------------------------
create or replace function private.may_make_business(p_profile uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_profile is not null and exists (select 1 from public.profiles p where p.id = p_profile);
$$;
revoke all on function private.may_make_business(uuid) from public, anon;
grant execute on function private.may_make_business(uuid) to authenticated;   -- the businesses insert policy calls it
alter policy "members create businesses" on public.businesses
  with check (created_by = (select auth.uid()) and private.may_make_business((select auth.uid())));

-- 5. Ending a team place: one spot, for leaving and removing (ticket 48 keeps a left date here) ------------------------
-- The row goes (as before); team_places_ended keeps who, how and when.
drop function if exists private.team_place_end(uuid, uuid);
create or replace function private.team_place_end(p_business uuid, p_profile uuid, p_how text) returns boolean
language plpgsql security definer set search_path to '' as $$
begin
  delete from public.business_members where business_id = p_business and profile_id = p_profile;
  if not found then return false; end if;
  insert into public.team_places_ended (business_id, profile_id, how, ended_by) values (p_business, p_profile, p_how, (select auth.uid()));
  return true;
end $$;
revoke all on function private.team_place_end(uuid, uuid, text) from public, anon, authenticated;

-- One lock per business for every change to who its admins are (team_leave, team_remove, a role change), taken before
-- the admins are counted, so two changes at the same moment can't both count the other as the admin who stays. It is
-- held to the end of the transaction; taking it twice in one transaction is fine.
create or replace function private.team_lock(p_business uuid) returns void
language sql volatile security definer set search_path to '' as $$
  select pg_advisory_xact_lock(hashtextextended('team_place:' || p_business::text, 0));
$$;
revoke all on function private.team_lock(uuid) from public, anon, authenticated;

-- A business always keeps an admin: a signed-in member can't take the last admin's role away (Remove admin on
-- someone else, or a direct update on yourself). Account deletion removes rows by DELETE and isn't touched.
create or replace function private.team_keep_an_admin() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if old.role = 'admin' and new.role is distinct from 'admin' and (select auth.uid()) is not null then
    perform private.team_lock(old.business_id);
    if not exists (select 1 from public.business_members m
                   where m.business_id = old.business_id and m.role = 'admin' and m.profile_id <> old.profile_id) then
      raise exception 'a business needs an admin' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
revoke all on function private.team_keep_an_admin() from public, anon, authenticated;
drop trigger if exists team_keep_an_admin on public.business_members;
create trigger team_keep_an_admin before update of role on public.business_members
  for each row execute function private.team_keep_an_admin();

-- Is an invite still open? Not answered, under 30 days old, and whoever sent it is still an admin of the business.
create or replace function private.team_invite_open(p_business uuid, p_invited_by uuid, p_created timestamptz, p_answer text)
returns boolean language sql stable security definer set search_path to '' as $$
  select p_answer is null and p_created > now() - interval '30 days'
    and exists (select 1 from public.business_members m where m.business_id = p_business and m.profile_id = p_invited_by and m.role = 'admin');
$$;
revoke all on function private.team_invite_open(uuid, uuid, timestamptz, text) from public, anon, authenticated;

-- Close for good every invite still waiting that is no longer open (over 30 days old, or its sender is no longer an admin
-- there): answer 'expired' with the time, and its note leaves the member's Updates, as a withdrawn one's does. A closed
-- invite never reopens. p_business / p_profile narrow it (null: any).
create or replace function private.team_invites_expire(p_business uuid, p_profile uuid) returns void
language plpgsql volatile security definer set search_path to '' as $$
declare ids uuid[];
begin
  with gone as (
    update public.team_invites i set answer = 'expired', answered_at = now()
    where i.answer is null and (p_business is null or i.business_id = p_business) and (p_profile is null or i.profile_id = p_profile)
      and not private.team_invite_open(i.business_id, i.invited_by, i.created_at, i.answer)
    returning i.id)
  select array_agg(id) into ids from gone;
  if ids is not null then
    delete from public.notifications n where n.kind = 'team_invite' and n.detail ->> 'invite' = any (ids::text[]);
  end if;
end $$;
revoke all on function private.team_invites_expire(uuid, uuid) from public, anon, authenticated;

-- When an admin stops being one (Remove admin, leaving, being removed, their account going), the invites they sent for
-- that business close at that moment.
create or replace function private.team_admin_gone() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if old.role = 'admin' and (tg_op = 'DELETE' or new.role is distinct from 'admin') then
    perform private.team_invites_expire(old.business_id, null);
  end if;
  return null;
end $$;
revoke all on function private.team_admin_gone() from public, anon, authenticated;
drop trigger if exists team_admin_gone on public.business_members;
create trigger team_admin_gone after update of role or delete on public.business_members
  for each row execute function private.team_admin_gone();

-- 6. Inviting ----------------------------------------------------------------------------------------------------------
-- Answers: 'invited', 'waiting' (one is open already), 'on_team', 'daily_limit' (20 a day per business and per
-- inviter), or 'unavailable' for every other reason, so the business learns nothing about why: being deleted, the
-- office account, took themselves out of the business, stopped it (muted its invites or everything), muted the inviter
-- as a person; at this business: declined within 30 days, left the team within 30 days, an invite withdrawn or
-- expired within 7 days; from this inviter through any business: 2 invites already open, or one declined within 30 days.
create or replace function public.team_invite(p_business uuid, p_profile uuid, p_title text default null) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); t text := nullif(trim(coalesce(p_title, '')), ''); iid uuid;
begin
  if uid is null or p_business is null or not private.is_business_admin(p_business) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  if length(t) > 120 then raise exception 'role too long' using errcode = '22001'; end if;
  if p_profile is null or p_profile = uid then return jsonb_build_object('status', 'unavailable'); end if;
  -- one invite to a member at a time, whoever sends it, so the per-member counts below hold
  perform pg_advisory_xact_lock(hashtextextended('team_invite:' || p_profile::text, 0));
  if exists (select 1 from public.business_members m where m.business_id = p_business and m.profile_id = p_profile) then
    return jsonb_build_object('status', 'on_team'); end if;
  perform private.team_invites_expire(null, p_profile);   -- anything ran out closes first
  select i.id into iid from public.team_invites i where i.business_id = p_business and i.profile_id = p_profile and i.answer is null;
  if iid is not null then return jsonb_build_object('status', 'waiting', 'id', iid); end if;
  if (select count(*) from public.team_invites i where i.business_id = p_business and i.created_at > now() - interval '1 day') >= 20
     or (select count(*) from public.team_invites i where i.invited_by = uid and i.created_at > now() - interval '1 day') >= 20 then
    return jsonb_build_object('status', 'daily_limit'); end if;
  if not exists (select 1 from public.profiles p where p.id = p_profile and p.deleting_at is null and not coalesce(p.backoffice, false))
     or exists (select 1 from public.group_optouts o where o.profile_id = p_profile and o.business_id = p_business)
     or exists (select 1 from public.hear_from h where h.profile_id = p_profile and h.kind in ('all', 'invites') and h.state = 'muted'
                and ((h.sender_kind = 'business' and h.sender_id = p_business) or (h.sender_kind = 'person' and h.sender_id = uid)))
     or exists (select 1 from public.team_invites i where i.business_id = p_business and i.profile_id = p_profile
                and ((i.answer = 'declined' and i.answered_at > now() - interval '30 days')
                  or (i.answer in ('withdrawn', 'expired') and i.answered_at > now() - interval '7 days')))
     or exists (select 1 from public.team_places_ended e where e.business_id = p_business and e.profile_id = p_profile
                and e.how = 'left' and e.ended_at > now() - interval '30 days')
     or (select count(*) from public.team_invites i where i.invited_by = uid and i.profile_id = p_profile and i.answer is null) >= 2
     or exists (select 1 from public.team_invites i where i.invited_by = uid and i.profile_id = p_profile
                and i.answer = 'declined' and i.answered_at > now() - interval '30 days') then
    return jsonb_build_object('status', 'unavailable'); end if;
  begin
    insert into public.team_invites (business_id, profile_id, invited_by, title) values (p_business, p_profile, uid, t) returning id into iid;
  exception when unique_violation then   -- two admins at once: the other one's invite is waiting
    select i.id into iid from public.team_invites i where i.business_id = p_business and i.profile_id = p_profile and i.answer is null;
    return jsonb_build_object('status', 'waiting', 'id', iid);
  end;
  insert into public.notifications (profile_id, kind, actor, business_id, detail)
  values (p_profile, 'team_invite', uid, p_business, jsonb_build_object('invite', iid, 'title', t));
  return jsonb_build_object('status', 'invited', 'id', iid);
end $$;

-- Withdrawing keeps the invite as a dated row; its note goes from the member's Updates.
create or replace function public.team_invite_withdraw(p_invite uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); r public.team_invites;
begin
  select * into r from public.team_invites where id = p_invite for update;
  if uid is null or not found or not private.is_business_admin(r.business_id) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  if r.answer is not null then return jsonb_build_object('status', r.answer); end if;
  update public.team_invites set answer = 'withdrawn', answered_at = now(), answered_by = uid where id = p_invite;
  delete from public.notifications where profile_id = r.profile_id and kind = 'team_invite' and detail ->> 'invite' = p_invite::text;
  return jsonb_build_object('status', 'withdrawn');
end $$;

create or replace function public.team_invites_waiting(p_business uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
begin
  if (select auth.uid()) is null or not private.is_business_admin(p_business) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.team_invites_expire(p_business, null);
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'profile_id', p.id, 'handle', p.handle, 'first_name', p.first_name,
      'last_name', p.last_name, 'avatar_path', p.avatar_path, 'title', i.title, 'created_at', i.created_at) order by i.created_at desc)
    from public.team_invites i join public.profiles p on p.id = i.profile_id
    where i.business_id = p_business and i.answer is null), '[]'::jsonb);
end $$;

-- 7. Answering ---------------------------------------------------------------------------------------------------------
create or replace function public.my_team_invites() returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then return '[]'::jsonb; end if;
  perform private.team_invites_expire(null, uid);
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'business_id', b.id, 'business', b.name, 'business_handle', b.handle,
      'logo_path', b.logo_path, 'title', i.title, 'created_at', i.created_at,
      'invited_by', nullif(trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')), '')) order by i.created_at desc)
    from public.team_invites i join public.businesses b on b.id = i.business_id left join public.profiles a on a.id = i.invited_by
    where i.profile_id = uid and i.answer is null), '[]'::jsonb);
end $$;

-- An invite older than 30 days, or whose sender is no longer an admin there, can't be accepted: it's closed as
-- 'expired' (for good) and the answer is 'expired'.
create or replace function public.team_invite_answer(p_invite uuid, p_accept boolean) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); r public.team_invites;
begin
  if uid is null or p_accept is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into r from public.team_invites where id = p_invite and profile_id = uid for update;
  if not found then raise exception 'not found' using errcode = 'P0002'; end if;
  if r.answer is not null then return jsonb_build_object('status', r.answer); end if;
  if not private.team_invite_open(r.business_id, r.invited_by, r.created_at, r.answer) then
    perform private.team_invites_expire(r.business_id, uid);
    return jsonb_build_object('status', 'expired');
  end if;
  update public.team_invites set answer = case when p_accept then 'accepted' else 'declined' end, answered_at = now(), answered_by = uid
  where id = p_invite;
  if p_accept then
    insert into public.business_members (business_id, profile_id, role, title) values (r.business_id, uid, 'team', r.title)
    on conflict (business_id, profile_id) do nothing;
  end if;
  update public.notifications set seen_at = now()
  where profile_id = uid and kind = 'team_invite' and seen_at is null and detail ->> 'invite' = p_invite::text;
  return jsonb_build_object('status', case when p_accept then 'accepted' else 'declined' end);
end $$;

-- 8. Leaving and removing ----------------------------------------------------------------------------------------------
-- A business always keeps an admin: its last admin can't leave (make someone else admin first).
create or replace function public.team_leave(p_business uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); mine text;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.team_lock(p_business);
  select m.role into mine from public.business_members m where m.business_id = p_business and m.profile_id = uid;
  if mine is null then return jsonb_build_object('status', 'not_on_team'); end if;
  if mine = 'admin' and not exists (select 1 from public.business_members m
                                    where m.business_id = p_business and m.role = 'admin' and m.profile_id <> uid) then
    return jsonb_build_object('status', 'last_admin'); end if;
  perform private.team_place_end(p_business, uid, 'left');
  return jsonb_build_object('status', 'left');
end $$;

create or replace function public.team_remove(p_business uuid, p_profile uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null or p_business is null then raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.team_lock(p_business);
  if not private.is_business_admin(p_business) then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_profile is null or p_profile = uid then raise exception 'use team_leave for yourself' using errcode = '22023'; end if;
  if not private.team_place_end(p_business, p_profile, 'removed') then return jsonb_build_object('status', 'not_on_team'); end if;
  return jsonb_build_object('status', 'removed');
end $$;

revoke all on function public.team_invite(uuid, uuid, text), public.team_invite_withdraw(uuid), public.team_invites_waiting(uuid),
  public.my_team_invites(), public.team_invite_answer(uuid, boolean), public.team_leave(uuid), public.team_remove(uuid, uuid)
  from public, anon;
grant execute on function public.team_invite(uuid, uuid, text), public.team_invite_withdraw(uuid), public.team_invites_waiting(uuid),
  public.my_team_invites(), public.team_invite_answer(uuid, boolean), public.team_leave(uuid), public.team_remove(uuid, uuid)
  to authenticated;

-- 9. The business network: only introductions made through the business -----------------------------------------------
-- Until now this function lived only in the database; this is its body as saved from production on 11 Dec 2026 with
-- one change, the 'intros' list.
create or replace function public.business_network(b uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare res jsonb;
begin
  if not private.is_business_admin(b) then raise exception 'not allowed'; end if;
  with fam as (select id from businesses where id = b or parent_id = b),
  team as (select distinct bm.profile_id as id from business_members bm where bm.business_id in (select id from fam)),
  evs as (select e.id, e.title, e.starts_at::date as on_date from events e where e.business_id in (select id from fam) and not e.cancelled order by e.starts_at desc limit 40),
  came as (select r.event_id, r.profile_id from rsvps r join evs on evs.id = r.event_id
           where r.status = 'going' and (r.visibility = 'public' or r.checked_in_at is not null)),
  faced as (select c.face_owner as member, case when c.requester = c.face_owner then c.addressee else c.requester end as contact
            from connections c join work_emails w on w.id = c.face_id
            where c.status = 'accepted' and w.business_id in (select id from fam) and c.face_owner in (select id from team)),
  ids as (select id from team union select profile_id from came union select contact from faced)
  select jsonb_build_object(
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'handle', p.handle, 'first_name', p.first_name, 'last_name', p.last_name, 'avatar_path', p.avatar_path, 'team', p.id in (select id from team)))
      from profiles p where p.id in (select id from ids)), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'title', title, 'on', on_date)) from evs), '[]'),
    'came', coalesce((select jsonb_agg(jsonb_build_object('event', event_id, 'person', profile_id)) from came), '[]'),
    'faced', coalesce((select jsonb_agg(jsonb_build_object('member', member, 'contact', contact)) from faced), '[]'),
    -- made through the business: a team member introducing two people they know through its work faces
    'intros', coalesce((select jsonb_agg(jsonb_build_object('by', i.introducer, 'a', i.person_a, 'b', i.person_b))
      from introductions i
      where exists (select 1 from faced f where f.member = i.introducer and f.contact = i.person_a)
        and exists (select 1 from faced f where f.member = i.introducer and f.contact = i.person_b)), '[]')) into res;
  return res;
end $function$;
