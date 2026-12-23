-- Hidden events, ticket 11: a guest link to a hidden event is for the person it was sent to, and an invite to a member's
-- address is that member's invite.
-- Spec: vault App/Tickets/hidden-events/issues/11-a-guest-link-puts-the-event-in-a-members-app.md (Tim, 22 and 24 Dec).
--
-- What changes
--   1. private.guest_invite_own(invite, member): the one test of whose invite it is. The address it was sent to is the
--      member's, by private.address_member: their sign-in address, or a work address they have confirmed.
--      private.found_by_email(member): may an exact email find them. 'anyone', or 'exact' with the email tick on.
--   2. Joining through a guest link gives sight of the hidden event only when the invite is that member's own. This is
--      the "joined" part of private.can_see_event, private.can_see_series and private.team_place_end (each otherwise
--      as it was). The doors are still recorded: nothing that writes signups or signup_doors changes.
--   3. guest_invite_view and guest_rsvp: a signed-in member who isn't a reader of the hidden event, and whose own the
--      invite isn't, gets the private answer with "not_yours": true, and their answer is refused (why: not_found) with
--      nothing written. Everyone else, and every event that isn't hidden, is as before.
--   4. invite_people_to_event: a contact whose address is a member's who can be found by email is invited as that
--      member, counted in 'invited'. Knowing the address counts as being linked, for that invite only; every other
--      verdict stands. These count toward the same 200 a day as guest invites. Any other address is a guest's, exactly
--      as before. The answer keeps its shape, and invite_to_event follows. private.invite_check's rules move to
--      private.invite_check_known, which takes who counts as linked; invite_check asks it with nobody, so it answers
--      as before.
--   5. event_invites.offline_id (nullable): the inviter's contact such an invite was made from, as
--      guest_invites.offline_id. No grant to anyone (as list_id), indexed, and ON DELETE SET NULL: the invite outlives it.
--      event_invites.by_address (nullable, no grant): true when the address is what let the member through. The day's
--      limit counts this, not offline_id, which empties when the host deletes the contact.
--   6. guest_invite_view adds connect_to {id, first_name}, on any event, for a member whose own invite it is and who has no
--      connection or request with the member who made it. connect_request stores the source 'event_invite' when sent it
--      (connections_source_check gains it); its arguments and answer are as before. Whatever reads the source: admin_stats
--      counts everything but 'scan' as a request, my_requests hands it on, connection_requests and first_links copy it.
--
-- Guest invites made earlier are not converted. signup_repeat_doors is not touched.
-- With today's front end: the private answer has no event_id, so its guest page stays on the private page.
-- Safe to run twice.

-- 1. Whose invite, and who an email finds ----------------------------------------------------------------------------------
alter table public.event_invites add column if not exists offline_id uuid references public.offline_contacts(id) on delete set null;
create index if not exists event_invites_offline_idx on public.event_invites (offline_id) where offline_id is not null;
alter table public.event_invites add column if not exists by_address boolean;
comment on column public.event_invites.by_address is 'True: the inviter wasn''t linked to this member, and only knowing their address let the invite through. Counts toward the inviter''s 200 a day; outlives the contact (offline_id). Null: any other invite.';

create or replace function private.guest_invite_own(p_invite uuid, p_profile uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select coalesce((select private.address_member(gi.guest_email) = p_profile from public.guest_invites gi where gi.id = p_invite), false);
$$;
revoke all on function private.guest_invite_own(uuid, uuid) from public, anon, authenticated;

create or replace function private.found_by_email(p_target uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select coalesce((select case coalesce(p.find_level, 'exact') when 'anyone' then true when 'exact' then coalesce(p.find_by_email, false) else false end
                   from public.profiles p where p.id = p_target), false);
$$;
revoke all on function private.found_by_email(uuid) from public, anon, authenticated;

-- 2. Who reads (as in 20261222031033_hidden_event_settings.sql, 20261222073910_hidden_series.sql and
-- 20261222211204_hidden_admin_only.sql; only the email guest who joined changes) -----------------------------------------------
create or replace function private.can_see_event(e uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid),
  -- guest invites this member was brought in by: the sign-up that recorded the invite, or a door kept with their id
  joined as (
    select s.guest_invite_id as gid from me
      join public.profiles p on p.id = me.uid
      join public.signups s on s.id = p.joined_signup
    where s.guest_invite_id is not null
    union
    select d.guest_invite_id from me join public.signup_doors d on d.member_id = me.uid
    where d.guest_invite_id is not null)
  select coalesce((
    select case
      when ev.visibility = 'public' then true
      when ev.visibility <> 'hidden' then private.is_member()
      else me.uid is not null and private.is_member() and (
        -- invited to it
        exists (select 1 from public.event_invites i where i.event_id = ev.id and i.profile_id = me.uid)
        -- going or maybe (an answer counts as an invite)
        or exists (select 1 from public.rsvps r where r.event_id = ev.id and r.profile_id = me.uid and r.status in ('going', 'maybe'))
        -- an organizer who holds their place
        or private.event_organizer_holds(ev.id, ev.business_id, me.uid)
        -- an admin or team member of its own business
        or private.is_business_admin(ev.business_id)
        or private.is_business_staff(ev.business_id)
        -- an email guest who joined through their invite: one sent to an address of theirs, never someone else's link
        or exists (select 1 from public.guest_invites gi join joined j on j.gid = gi.id where gi.event_id = ev.id and private.guest_invite_own(gi.id, me.uid))
        -- a night of a hidden series: invited to any night (in the app, or as an email guest who joined), or a regular.
        -- A hidden night of a series that isn't hidden has only its own readers, above
        or (exists (select 1 from public.event_series es where es.id = ev.series_id and es.visibility = 'hidden') and (
          exists (select 1 from public.series_regulars sr where sr.series_id = ev.series_id and sr.profile_id = me.uid)
          or exists (select 1 from public.event_invites i join public.events n on n.id = i.event_id
                     where n.series_id = ev.series_id and i.profile_id = me.uid)
          or exists (select 1 from public.guest_invites gi join joined j on j.gid = gi.id join public.events n on n.id = gi.event_id
                     where n.series_id = ev.series_id and private.guest_invite_own(gi.id, me.uid)))))
    end
    from public.events ev cross join me where ev.id = e), false);
$$;
revoke all on function private.can_see_event(uuid) from public, anon;
grant execute on function private.can_see_event(uuid) to authenticated;   -- the read rule runs as the member

create or replace function private.can_see_series(s uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid),
  -- guest invites this member was brought in by, as in private.can_see_event
  joined as (
    select su.guest_invite_id as gid from me
      join public.profiles p on p.id = me.uid
      join public.signups su on su.id = p.joined_signup
    where su.guest_invite_id is not null
    union
    select d.guest_invite_id from me join public.signup_doors d on d.member_id = me.uid
    where d.guest_invite_id is not null)
  select coalesce((
    select private.is_member() and (es.visibility <> 'hidden'
      -- an admin or team member of its own business
      or private.is_business_admin(es.business_id)
      or private.is_business_staff(es.business_id)
      -- a regular
      or exists (select 1 from public.series_regulars sr where sr.series_id = es.id and sr.profile_id = me.uid)
      -- invited to any night of it
      or exists (select 1 from public.event_invites i join public.events n on n.id = i.event_id
                 where n.series_id = es.id and i.profile_id = me.uid)
      -- an email guest of any night of it who joined through their invite (sent to an address of theirs)
      or exists (select 1 from public.guest_invites gi join joined j on j.gid = gi.id join public.events n on n.id = gi.event_id
                 where n.series_id = es.id and private.guest_invite_own(gi.id, me.uid)))
    from public.event_series es cross join me where es.id = s), false);
$$;
revoke all on function private.can_see_series(uuid) from public, anon;
grant execute on function private.can_see_series(uuid) to authenticated;   -- the read rule runs as the member

create or replace function private.team_place_end(p_business uuid, p_profile uuid, p_how text) returns boolean
language plpgsql security definer set search_path to '' as $$
begin
  delete from public.business_members where business_id = p_business and profile_id = p_profile;
  if not found then return false; end if;
  insert into public.team_places_ended (business_id, profile_id, how, ended_by) values (p_business, p_profile, p_how, (select auth.uid()));
  -- their "regular" ticks on this business's hidden series, unless they hold an invite to a night of it
  delete from public.series_regulars sr using public.event_series es
  where sr.profile_id = p_profile and es.id = sr.series_id and es.business_id = p_business and es.visibility = 'hidden'
    and not exists (select 1 from public.event_invites i join public.events n on n.id = i.event_id
                    where n.series_id = es.id and i.profile_id = p_profile)
    -- an email guest who joined through their invite, as in private.can_see_series
    and not exists (select 1 from public.guest_invites gi join public.events n on n.id = gi.event_id
                    where n.series_id = es.id and private.guest_invite_own(gi.id, p_profile)
                      and (exists (select 1 from public.profiles p join public.signups su on su.id = p.joined_signup
                                   where p.id = p_profile and su.guest_invite_id = gi.id)
                           or exists (select 1 from public.signup_doors d where d.member_id = p_profile and d.guest_invite_id = gi.id)));
  return true;
end $$;
revoke all on function private.team_place_end(uuid, uuid, text) from public, anon, authenticated;

-- 3. The guest's page and answer -------------------------------------------------------------------------------------------
-- A hidden event's guest link in the hands of a member it wasn't sent to, who can't see the event otherwise. Someone
-- signed out, or signed in with no profile, is never told so: the token is all they have.
create or replace function private.guest_link_not_yours(p_token uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select private.is_member() and exists (
    select 1 from public.guest_invites gi join public.events e on e.id = gi.event_id
    where gi.link_token = p_token and e.visibility = 'hidden'
      and not private.guest_invite_own(gi.id, (select auth.uid())) and not private.can_see_event(e.id));
$$;
revoke all on function private.guest_link_not_yours(uuid) from public, anon, authenticated;

-- Who made this invite, for a member whose own it is and who has no connection or request with them, either way; null for
-- anyone else, and when they are going, are the office account or are the caller.
create or replace function private.guest_connect_to(p_invite uuid, p_inviter uuid) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', p.id, 'first_name', p.first_name)
  from public.profiles p
  where p.id = p_inviter and p.id <> (select auth.uid()) and p.deleting_at is null and p.deleted_at is null and not p.backoffice
    and private.is_member() and private.guest_invite_own(p_invite, (select auth.uid()))
    and not exists (select 1 from public.connections c
                    where (c.requester = (select auth.uid()) and c.addressee = p.id) or (c.addressee = (select auth.uid()) and c.requester = p.id));
$$;
revoke all on function private.guest_connect_to(uuid, uuid) from public, anon, authenticated;

-- (as in 20261221074256_hidden_private_page.sql, plus the refusal and connect_to)
create or replace function public.guest_invite_view(p_token uuid)
 returns jsonb language sql stable security definer set search_path to '' as $function$
  -- a hidden event, for a member who isn't one of its readers and whose invite this isn't: the private answer, no more
  select case when private.guest_link_not_yours(p_token) then public.public_event(gi.event_id) || jsonb_build_object('not_yours', true)
  else jsonb_build_object(
    'event_id', gi.event_id,
    'first_name', split_part(trim(gi.guest_name), ' ', 1),
    'from_name', coalesce(private.person_name(gi.invited_by), (select name from public.businesses where id = gi.business_id)),
    'message', gi.message,
    'rsvp', gi.rsvp,
    'can_rsvp', coalesce(e.rsvp_open, true) and not coalesce(e.cancelled, false) and coalesce(e.ends_at, e.starts_at + interval '3 hours') > now(),
    'address', case when gi.rsvp in ('going', 'maybe') and not coalesce(e.cancelled, false) then e.address end,
    'description', e.description)
    -- a hidden event: the page can't read it with public_event, so the event comes with the guest's own answer
    || case when e.visibility = 'hidden'
            then jsonb_build_object('event', private.event_page_json(e.id) || jsonb_build_object('address', null))
            else '{}'::jsonb end
    -- your own invite, and no connection or request with whoever made it: who to ask (absent for everyone else)
    || coalesce((select jsonb_build_object('connect_to', x.who) from (select private.guest_connect_to(gi.id, gi.invited_by) as who) x where x.who is not null), '{}'::jsonb)
  end
  from public.guest_invites gi join public.events e on e.id = gi.event_id
  where gi.link_token = p_token;
$function$;
revoke all on function public.guest_invite_view(uuid) from public;
grant execute on function public.guest_invite_view(uuid) to anon, authenticated;

-- (as in 20261209153442_directory_no_spam.sql, plus the source)
alter table public.connections drop constraint if exists connections_source_check;
alter table public.connections add constraint connections_source_check check (source = any (array['app', 'scan', 'event', 'directory', 'event_invite']));
create or replace function public.connect_request(p_member uuid, p_message text default null, p_source text default 'app')
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); msg text := nullif(trim(coalesce(p_message, '')), ''); c record; cid uuid; st text; src text;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  if length(msg) > 200 then raise exception 'message length' using errcode = '22023'; end if;
  if p_member is null or p_member = uid
     or not exists (select 1 from public.profiles p where p.id = p_member and p.deleting_at is null and not p.backoffice) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  select x.id, x.status, x.requester into c from public.connections x
  where (x.requester = uid and x.addressee = p_member) or (x.requester = p_member and x.addressee = uid)
  order by x.status = 'accepted' desc limit 1;
  if c.id is not null then
    if c.status = 'pending' and c.requester = p_member then
      update public.connections set status = 'accepted', accepted_at = now() where id = c.id;   -- they asked you: accept
      st := 'connected';
    else
      st := case when c.status = 'accepted' then 'connected' else 'request_sent' end;
    end if;
    return jsonb_build_object('state', st, 'connection_id', c.id, 'new', false, 'requests', private.request_quota(uid));
  end if;
  src := case when p_source = 'directory' and exists (select 1 from public.profiles p where p.id = p_member and p.searchable)
              then 'directory' when p_source = 'event_invite' then 'event_invite' else 'app' end;
  insert into public.connections (requester, addressee, status, source) values (uid, p_member, 'pending', src)
  returning id, status into cid, st;
  update public.connection_requests set message = msg where connection_id = cid and requester = uid;
  return jsonb_build_object('state', case when st = 'accepted' then 'connected' else 'request_sent' end, 'connection_id', cid,
    'new', true, 'requests', private.request_quota(uid));
end $$;
revoke all on function public.connect_request(uuid, text, text) from public, anon;
grant execute on function public.connect_request(uuid, text, text) to authenticated;

-- (as in 20261207071640_groups_all_kinds.sql, plus the refusal)
create or replace function public.guest_rsvp(p_token uuid, p_status text)
 returns jsonb language plpgsql security definer set search_path to '' as $function$
declare gi record;
begin
  if p_status not in ('going', 'maybe', 'not_going') then return jsonb_build_object('ok', false, 'why', 'status'); end if;
  select g.id, e.rsvp_open, e.cancelled, e.starts_at, e.ends_at into gi
  from public.guest_invites g join public.events e on e.id = g.event_id where g.link_token = p_token;
  -- someone else's invite to a hidden event: refused as a link that isn't there, and nothing is written
  if gi.id is null or private.guest_link_not_yours(p_token) then return jsonb_build_object('ok', false, 'why', 'not_found'); end if;
  if not coalesce(gi.rsvp_open, true) or coalesce(gi.cancelled, false) or coalesce(gi.ends_at, gi.starts_at + interval '3 hours') < now() then
    return jsonb_build_object('ok', false, 'why', 'closed');
  end if;
  update public.guest_invites set rsvp = p_status, rsvp_at = now(), clicked_at = coalesce(clicked_at, now()) where id = gi.id;
  return public.guest_invite_view(p_token) || jsonb_build_object('ok', true);
end $function$;
revoke all on function public.guest_rsvp(uuid, text) from public;
grant execute on function public.guest_rsvp(uuid, text) to anon, authenticated;

-- 4. Who may be invited (private.invite_check as 20261212060651_may_send_check.sql and 20261218210000_lists_old_names_gone.sql
-- left it, plus p_known: people who count as linked) -------------------------------------------------------------------------
create or replace function private.invite_check_known(p_business uuid, p_ids uuid[], p_known uuid[])
returns table (profile_id uuid, verdict text) language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid, p_business is not null and private.is_business_staff(p_business) as staff),
  ids as (select distinct x as pid from unnest(coalesce(p_ids, '{}'::uuid[])) x, me where x is not null and x is distinct from me.uid),
  ppl as (
    select i.pid, p.deleting_at is null and not p.backoffice as alive,
      exists (select 1 from public.connections c, me where c.status = 'accepted'
              and ((c.requester = me.uid and c.addressee = i.pid) or (c.addressee = me.uid and c.requester = i.pid))) as connected,
      exists (select 1 from public.rsvps r join public.events e on e.id = r.event_id, me
              where r.profile_id = i.pid and e.business_id is null and e.host_id = me.uid
                and (r.status = 'going' or r.checked_in_at is not null)) as my_guest,
      p_business is not null and exists (select 1 from public.business_members bm where bm.business_id = p_business and bm.profile_id = i.pid) as team,
      p_business is not null and exists (select 1 from public.business_follows f where f.business_id = p_business and f.profile_id = i.pid) as follows,
      (select me.staff from me) and exists (select 1 from public.rsvps r join public.events e on e.id = r.event_id
              where r.profile_id = i.pid and e.business_id = p_business and not coalesce(e.cancelled, false)
                and (r.status in ('going', 'maybe') or r.checked_in_at is not null)
                and (r.visibility = 'public' or private.can_manage_event(e.id))) as guest,
      (select me.staff from me) and exists (select 1 from public.business_contacts bc
              where bc.business_id = p_business and bc.member_id = i.pid and bc.removed_at is null) as contact,
      p_business is not null and exists (select 1 from public.list_optouts o where o.profile_id = i.pid and o.business_id = p_business) as has_left,
      coalesce((select pp.business_lists from public.profile_private pp where pp.id = i.pid), true) as switch_on
    from ids i join public.profiles p on p.id = i.pid),
  judged as (
    select x.*, x.pid = any(coalesce(p_known, '{}'::uuid[])) or x.connected or x.my_guest or x.team or ((select me.staff from me) and (x.follows or x.guest or x.contact)) as linked,
      private.send_verdict(x.pid, null, case when p_business is not null then 'business' else 'person' end,
                           coalesce(p_business, (select me.uid from me)), 'invites', 'app') as said
    from ppl x)
  select x.pid, case
      when not x.alive then 'unavailable'
      when not x.linked then 'not_linked'
      when p_business is not null and x.has_left and not x.team then 'unavailable'
      when p_business is not null and not (x.connected or x.follows or x.team) and not x.switch_on then 'unavailable'
      when x.said = 'ok' then 'ok'
      when x.said = 'stopped' and p_business is not null then 'stopped'
      else 'unavailable' end
  from judged x;
$$;
revoke all on function private.invite_check_known(uuid, uuid[], uuid[]) from public, anon, authenticated;

create or replace function private.invite_check(p_business uuid, p_ids uuid[])
returns table (profile_id uuid, verdict text) language sql stable security definer set search_path to '' as $$
  select k.profile_id, k.verdict from private.invite_check_known(p_business, p_ids, '{}'::uuid[]) k;
$$;

-- 5. Inviting (as in 20261222031033_hidden_event_settings.sql; a member's address becomes that member's invite) ---------------
create or replace function public.invite_people_to_event(p_event uuid, p_list uuid default null, p_ids uuid[] default null,
  p_message text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); eb uuid; cand uuid[]; msg text := nullif(left(trim(p_message), 1000), '');
  n int; v_already int; v_nl int; v_st int; v_un int;
  m int; g_already int; g_lim int; app_only boolean; g_app int; g_left jsonb;
  room int; c_ids uuid[]; c_from uuid[]; c_members uuid[]; c_by uuid[]; c_late uuid[]; c_new int; c_over int;
begin
  if uid is null or p_event is null or not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  if p_list is not null and not private.can_edit_list(p_list) then raise exception 'not allowed'; end if;
  select business_id, visibility = 'hidden' and email_guests is not distinct from false into eb, app_only
  from public.events where id = p_event;
  cand := case when p_list is not null
               then array(select gm.profile_id from public.list_members gm where gm.list_id = p_list and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  -- 200 addresses a day: today's guest invites, and today's member invites that only an address let through
  room := greatest(200 - (select count(*) from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day')
                       - (select count(*) from public.event_invites where invited_by = uid and by_address and created_at > now() - interval '1 day'), 0);
  -- your contacts whose address is a member's (their sign-in address, or a work address they have confirmed), when that
  -- member can be found by email, are invited as that member: knowing the address counts as being linked, and every other
  -- rule of a member invite holds. Any other address is a guest's, below, and the host is told nothing about it. An
  -- address already on this event's guest list stays a guest. c_ids: every such contact, so none of them is a guest
  -- below. c_from and c_members go in step, one contact per member. One who isn't linked to you takes a place in the
  -- day's limit (c_by), also when picked as a member in the same call; past it they are left out (c_late) and counted in
  -- daily_limit, as a guest is. You yourself, anyone linked to you, and anyone invited or answered already are outside it.
  with k as (
    select o.id, o.created_at, private.address_member(o.email) as pid
    from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null
      and case when p_list is not null then exists (select 1 from public.list_members gm where gm.list_id = p_list and gm.offline_id = o.id)
               else o.id = any(coalesce(p_ids, '{}')) end
      and not exists (select 1 from public.guest_invites gi where gi.event_id = p_event
                      and (gi.offline_id = o.id or lower(gi.guest_email) = left(lower(trim(o.email)), 200)))),
  mine as (select k.* from k where k.pid = uid or private.found_by_email(k.pid)),
  plain as (select v.profile_id from private.invite_check(eb, array(select mine.pid from mine)) v where v.verdict = 'not_linked'),
  one as (
    select distinct on (mine.pid) mine.pid, mine.id, mine.created_at,
      exists (select 1 from plain where plain.profile_id = mine.pid)
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = mine.pid)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = mine.pid) as fresh
    from mine order by mine.pid, mine.created_at, mine.id),
  put as (select one.*, not one.fresh or row_number() over (partition by one.fresh order by one.created_at, one.id) <= room as fits from one)
  select coalesce((select array_agg(mine.id) from mine), '{}'), coalesce(array_agg(put.id order by put.id) filter (where put.fits), '{}'),
         coalesce(array_agg(put.pid order by put.id) filter (where put.fits), '{}'),
         coalesce(array_agg(put.pid) filter (where put.fits and put.fresh), '{}'), coalesce(array_agg(put.pid) filter (where not put.fits), '{}')
  into c_ids, c_from, c_members, c_by, c_late from put;
  c_new := cardinality(c_by); c_over := cardinality(c_late);
  cand := array(select x from unnest(cand) x where x <> all(c_late));   -- counted once, in daily_limit
  with chk as (select * from private.invite_check_known(eb, cand || c_members, c_members)),
  fresh as (
    select c.profile_id from chk c
    where c.verdict = 'ok'
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = c.profile_id)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = c.profile_id)),
  ins as (
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, list_id, message, offline_id, by_address)
    select p_event, f.profile_id, uid, eb, p_list, msg,
      case when f.profile_id = any(cand) and f.profile_id <> all(c_by) then null else c_from[array_position(c_members, f.profile_id)] end,
      case when f.profile_id = any(c_by) then true end from fresh f
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from chk where verdict = 'ok') - (select count(*) from ins),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into n, v_already, v_nl, v_st, v_un;
  -- people not on the app: only your own contacts, with an email, within the day's limit. Every address is invited; whether
  -- it's emailed is decided by the check when the email job runs, and the host is told nothing about any address. The
  -- guest's name and email are copied onto the event's list; an address already on it (from any contact) is skipped.
  -- On a hidden event that is in the app only nobody new goes on it: those left out are counted and named (your own
  -- contacts, the first 50 by name). Whoever is on it already keeps their link.
  with cands as (
    select o.id, left(nullif(trim(o.name), ''), 160) as nm, left(lower(trim(o.email)), 200) as em, o.created_at
    from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null and o.id <> all(c_ids)
      and case when p_list is not null then exists (select 1 from public.list_members gm where gm.list_id = p_list and gm.offline_id = o.id)
               else o.id = any(coalesce(p_ids, '{}')) end),
  judged as (
    select c.*, exists (select 1 from public.guest_invites gi where gi.event_id = p_event
                        and (gi.offline_id = c.id or lower(gi.guest_email) = c.em)) as already
    from cands c),
  ok_ as (select * from judged where not already and not app_only order by created_at limit greatest(room - c_new, 0)),
  ins as (
    insert into public.guest_invites (event_id, offline_id, guest_name, guest_email, invited_by, business_id, list_id, message)
    select p_event, k.id, k.nm, k.em, uid, eb, p_list, msg from ok_ k
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from judged where already) + (select count(*) from ok_) - (select count(*) from ins),
         case when app_only then 0 else (select count(*) from judged where not already) - (select count(*) from ok_) end,
         case when app_only then (select count(*) from judged where not already) else 0 end,
         coalesce((select jsonb_agg(l.who order by lower(l.who), l.id)
                   from (select coalesce(j.nm, j.em) as who, j.id from judged j where app_only and not j.already
                         order by lower(coalesce(j.nm, j.em)), j.id limit 50) l), '[]'::jsonb)
  into m, g_already, g_lim, g_app, g_left;
  return jsonb_build_object('invited', n, 'guests', m, 'total', n + m, 'already', v_already + g_already,
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st, 'unavailable', v_un, 'daily_limit', g_lim + c_over,
      'app_only', g_app), 'left_out', g_left);
end $$;
revoke all on function public.invite_people_to_event(uuid, uuid, uuid[], text) from public, anon;
grant execute on function public.invite_people_to_event(uuid, uuid, uuid[], text) to authenticated;
