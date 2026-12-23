-- Hidden events, ticket 11: a guest link puts the event in a member's app, and an invite to a member's address is that
-- member's invite. Spec: vault App/Tickets/hidden-events/issues/11-a-guest-link-puts-the-event-in-a-members-app.md.
--
-- What changes
--   1. event_invites.via_guest_invite (nullable): the email guest's invite whose link a member used to add the event
--      to their app. With invited_by, business_id and created_at it says through whose invite, by which link and when.
--      event_invites.offline_id (nullable): the inviter's contact a member's invite was made from, as
--      guest_invites.offline_id. No grant on either to anyone (as list_id), and both are indexed. Both are ON DELETE
--      SET NULL: the invite, and what it lets the member see, outlive what it points at (as connections.via_share).
--      A guest invite goes only with its event, which takes these rows too, so nothing is lost today.
--   2. public.event_add_from_guest_link(p_token): a signed-in member adds the event of an email guest's link to their
--      app. It writes one row, their own invite, never emailed, and nothing on the guest invite or its answer. Answers
--        {"ok": true, "event_id", "already"}   already: they could see the event before, and nothing is written;
--        {"ok": false, "reason"}               not_member, not_found, closed (cancelled, or over as the guest's page says).
--   3. event_invite_people: a member who came through a guest's link carries via_guest and via_guest_name, the guest's
--      name as the guest's own row shows it. Never an address. Every other row is as it was.
--   4. invite_people_to_event: a contact whose address is a member's (private.address_member: their sign-in address or a
--      confirmed work address) is invited as that member, counted in 'invited'. Knowing the address counts as being
--      linked, for that invite only; every other verdict stands. The answer keeps its shape. invite_to_event calls it,
--      so it follows. private.invite_check's rules move to private.invite_check_known, which takes who counts as
--      linked; invite_check asks it with nobody, so it answers as before.
--
-- Guest invites made earlier are not converted. signup_repeat_doors is not touched.
-- With today's front end: the two new keys are ones it doesn't read, and nothing calls the new function.
-- Safe to run twice.

-- 1. How a member's invite came about ------------------------------------------------------------------------------------
alter table public.event_invites add column if not exists via_guest_invite uuid references public.guest_invites(id) on delete set null;
alter table public.event_invites add column if not exists offline_id uuid references public.offline_contacts(id) on delete set null;
create index if not exists event_invites_via_guest_invite_idx on public.event_invites (via_guest_invite) where via_guest_invite is not null;
create index if not exists event_invites_offline_idx on public.event_invites (offline_id) where offline_id is not null;

-- 2. Add this event to my app ----------------------------------------------------------------------------------------------
create or replace function public.event_add_from_guest_link(p_token text) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); tok uuid; g record; page jsonb; n int;
begin
  if uid is null or not private.is_member() then return jsonb_build_object('ok', false, 'reason', 'not_member'); end if;
  begin tok := trim(p_token)::uuid; exception when invalid_text_representation then tok := null; end;
  select gi.id, gi.event_id, gi.invited_by, gi.business_id into g from public.guest_invites gi where gi.link_token = tok;
  if not found then return jsonb_build_object('ok', false, 'reason', 'not_found'); end if;
  -- a reader already (anyone invited is one): nothing to add, whether or not the event is over
  if private.can_see_event(g.event_id) then
    return jsonb_build_object('ok', true, 'event_id', g.event_id, 'already', true);
  end if;
  page := private.event_page_json(g.event_id);   -- the guest page's own "cancelled" and "over"
  if (page ->> 'cancelled')::boolean or (page ->> 'over')::boolean then
    return jsonb_build_object('ok', false, 'reason', 'closed');
  end if;
  -- the office account can't be invited (the trigger backoffice_refuse would stop the insert)
  if private.is_backoffice(uid) then return jsonb_build_object('ok', false, 'reason', 'not_member'); end if;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id, via_guest_invite, email_checked_at)
  values (g.event_id, uid, g.invited_by, g.business_id, g.id, now())   -- checked: they added it themselves, so no invite email
  on conflict do nothing;
  get diagnostics n = row_count;
  return jsonb_build_object('ok', true, 'event_id', g.event_id, 'already', n = 0);
end $$;
revoke all on function public.event_add_from_guest_link(text) from public, anon;
grant execute on function public.event_add_from_guest_link(text) to authenticated;

-- 3. The host's list (as in 20261220213032_guest_list_event_owned.sql; only a member through a guest's link changes) ------
create or replace function public.event_invite_people(p_event uuid)
 returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select case when private.can_manage_event(p_event) then coalesce(jsonb_agg(x.j order by lower(x.sortname)), '[]'::jsonb) end
  from (
    select coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '') as sortname, jsonb_build_object(
      'profile_id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'handle', case when private.sees_in_full(auth.uid(), p.id) then p.handle end,
      'avatar_path', p.avatar_path, 'invited_at', i.created_at,
      'emailed_at', i.emailed_at, 'delivered_at', i.delivered_at, 'opened_at', i.opened_at, 'open_count', i.open_count,
      'clicked_at', i.clicked_at, 'bounced', i.bounced_at is not null, 'app_opened_at', i.app_opened_at,
      'rsvp', r.status)
      || case when i.via_guest_invite is not null then jsonb_build_object('via_guest', true, 'via_guest_name', vg.guest_name) else '{}'::jsonb end as j
    from public.event_invites i join public.profiles p on p.id = i.profile_id
    left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
    left join public.guest_invites vg on vg.id = i.via_guest_invite
    where i.event_id = p_event
    union all
    select coalesce(gi.guest_name, ''), jsonb_build_object(
      'guest', true, 'guest_id', gi.id, 'name', gi.guest_name, 'invited_at', gi.created_at,
      'emailed_at', coalesce(gi.emailed_at, gi.email_held_at), 'delivered_at', coalesce(gi.delivered_at, gi.email_held_at),
      'opened_at', gi.opened_at, 'open_count', gi.open_count,
      'clicked_at', gi.clicked_at, 'bounced', gi.bounced_at is not null, 'rsvp', gi.rsvp)
    from public.guest_invites gi
    where gi.event_id = p_event) x;
$function$;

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

-- 5. Inviting (as in 20261222031033_hidden_event_settings.sql; a contact whose address is a member's becomes that member's) --
create or replace function public.invite_people_to_event(p_event uuid, p_list uuid default null, p_ids uuid[] default null,
  p_message text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); eb uuid; cand uuid[]; msg text := nullif(left(trim(p_message), 1000), '');
  n int; v_already int; v_nl int; v_st int; v_un int; today int;
  m int; g_already int; g_lim int; app_only boolean; g_app int; g_left jsonb;
  c_ids uuid[]; c_members uuid[];
begin
  if uid is null or p_event is null or not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  if p_list is not null and not private.can_edit_list(p_list) then raise exception 'not allowed'; end if;
  select business_id, visibility = 'hidden' and email_guests is not distinct from false into eb, app_only
  from public.events where id = p_event;
  cand := case when p_list is not null
               then array(select gm.profile_id from public.list_members gm where gm.list_id = p_list and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  -- your contacts whose address is a member's (their sign-in address, or a work address they have confirmed) are invited
  -- as that member: knowing the address counts as being linked, and every other rule of a member invite holds. An
  -- address already on this event's guest list stays a guest. c_ids and c_members go in step, one pair per contact.
  select coalesce(array_agg(k.id order by k.created_at, k.id), '{}'), coalesce(array_agg(k.pid order by k.created_at, k.id), '{}')
  into c_ids, c_members
  from (select o.id, o.created_at, private.address_member(o.email) as pid
        from public.offline_contacts o
        where o.owner = uid and nullif(trim(o.email), '') is not null
          and case when p_list is not null then exists (select 1 from public.list_members gm where gm.list_id = p_list and gm.offline_id = o.id)
                   else o.id = any(coalesce(p_ids, '{}')) end
          and not exists (select 1 from public.guest_invites gi where gi.event_id = p_event
                          and (gi.offline_id = o.id or lower(gi.guest_email) = left(lower(trim(o.email)), 200)))) k
  where k.pid is not null;
  with chk as (select * from private.invite_check_known(eb, cand || c_members, c_members)),
  fresh as (
    select c.profile_id from chk c
    where c.verdict = 'ok'
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = c.profile_id)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = c.profile_id)),
  ins as (
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, list_id, message, offline_id)
    select p_event, f.profile_id, uid, eb, p_list, msg,
      -- the contact it came from: none when the member was picked themselves
      case when f.profile_id = any(cand) then null else c_ids[array_position(c_members, f.profile_id)] end
    from fresh f
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from chk where verdict = 'ok') - (select count(*) from ins),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into n, v_already, v_nl, v_st, v_un;
  -- people not on the app: only your own contacts, with an email that is no member's, at most 200 a day. Every address is
  -- invited; whether it's emailed is decided by the check when the email job runs, and the host isn't told. The
  -- guest's name and email are copied onto the event's list; an address already on it (from any contact) is skipped.
  -- On a hidden event that is in the app only nobody new goes on it: those left out are counted and named (your own
  -- contacts, the first 50 by name). Whoever is on it already keeps their link.
  select count(*) into today from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day';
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
  ok_ as (select * from judged where not already and not app_only order by created_at limit greatest(200 - today, 0)),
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
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st, 'unavailable', v_un, 'daily_limit', g_lim,
      'app_only', g_app), 'left_out', g_left);
end $$;
revoke all on function public.invite_people_to_event(uuid, uuid, uuid[], text) from public, anon;
grant execute on function public.invite_people_to_event(uuid, uuid, uuid[], text) to authenticated;
