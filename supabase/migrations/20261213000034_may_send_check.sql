-- One "may we send this to them" check (review fixes, ticket 34: NP 8 and B 10), 12 Dec 2026.
--
-- Before this, each sending path checked consent its own way: member invite emails asked private.can_email, guest
-- invite emails private.can_email_guest (which never asked whether the address was a member's), in-app invites
-- private.invite_check, the confirm and thank-you emails read email_blocks inline, and the News wire's approval and
-- claim emails read nothing. A member who turned all emails off, or stopped a business, still got that business's
-- invite "as a guest" when someone there held their address in their own contacts.
--
-- What changes
--   * private.message_kinds: every kind of message, registered once: 'sign_in' (sign-in links and the welcome email,
--     always sent), 'transactional' (blocks and deletion only) or 'chosen' (everything: consent, all off, snooze, stops).
--     A chosen kind names the consent it reads (email_consents.scope) and its own default when there's no row
--     (can_email treated "no row" as off; ticket 35's reminders need on), and whether a business follow's switch for
--     that scope counts as a stop (follow_switch).
--   * private.send_verdict(person, address, sender kind, sender id, kind, channel): the one check. Give a person or an
--     address; an address is looked up by sign-in email only (any case; a work email proves nothing, so it stays a
--     plain address), and when it's a member's, that member's own rules apply (a stop pressed on their address is
--     recorded as their own mute; part 6). The channel is 'email' or 'app': all off, the per-kind switch and the snooze are about
--     email only; blocks need an address; sender stops (mute, holiday, a follow with invites off) apply to both.
--     Answers 'ok', 'off', 'snoozed', 'stopped', 'holiday', 'blocked', 'gone' (account being deleted) or 'no_address'.
--     private.may_send(...) is the same as a yes or no. A kind nobody registered is an error, never a yes.
--   * Everything that decides whether to send now asks it:
--     - private.can_email (member invite emails) and private.can_email_guest (guest invite emails) are now one line each.
--     - guest_invite_emails_due: a refused guest invite is marked email_held_at instead of handed out.
--     - private.invite_check (in-app event and board invites): its stop and holiday branches ask the check with the
--       channel 'app'. A person's stop now covers that person's personal events and boards (it said "You won't get
--       invites from {sender}" and didn't); that skip is counted as "unavailable", since "stopped" says "a business".
--     - wire_approval_emails_due, wire_claim_emails_due: nothing to a blocked address (tried again every 10 minutes,
--       so it goes if the block is cleared, and given up after 3 days, marked by new *_held_at columns).
--     - public.team_invite: its stop rule asks the check (kind 'team_invite'), every answer as before.
--     - confirm_emails_due and signup_thanks_due: the inline block reads become the check, so someone whose account is
--       being deleted gets neither.
--     - The rule pieces private.sender_muted / sender_snoozed are what the check reads; biz_stopped, biz_holiday and
--       sender_on (Settings' switches) are rewritten on them, so the stop rules exist once.
--   * The host is told nothing about any address (Tim, 12 Dec). invite_people_to_event makes a guest invite for every
--     address it's given (bar "already" and the daily limit); whether it's emailed is decided later by the check. So
--     its guest "stopped" count is always 0 now, and a stopped or blocked address counts as invited like any other.
--     event_invite_people and event_invite_stats show a held guest invite as emailed and delivered at the moment it was
--     held, so no list, number or time the host sees differs by whether the address is a member's or is blocked.
--   * A stop link pressed for a member's sign-in address is that member's own stop: a hear_from mute ("invites"),
--     made when they join (for earlier presses), by a trigger on guest_email_stops (for later ones) and once for
--     existing members. Settings lists it, lifting it there lifts it, and it covers in-app invites like any mute.
--     A member whose sign-in email changes to such an address gets its stops the same way (trigger on auth.users).
--
-- Left as they were, and why: private.guest_stopped (now only the business import's "stopped" verdict for someone not
-- on the app, which is about adding to a list, not sending); import_member_verdict, business_group_reach,
-- holiday_notes_due (they read biz_stopped and biz_holiday, now built on the same pieces); wire_cover_reminders_due
-- (admins' own duty reminders); the welcome and sign-in emails (Supabase Auth, the 'sign_in' class); reminders_due
-- (ticket 35 brings it into the repo and through this check). No edge function changes: every decision is in the
-- *_due functions the `emails` function calls.
--
-- Nothing members call changes its arguments or the shape of its answer. New column guest_invites.email_held_at: the
-- table has no member grants (functions only), so none is added. Safe to run twice.

-- ---------- 1. the kinds ----------
create table if not exists private.message_kinds (
  kind text primary key,
  class text not null check (class in ('sign_in', 'transactional', 'chosen')),
  consent_scope text,                       -- for a chosen kind: the email_consents scope and hear_from kind it reads
  default_on boolean not null default false,
  follow_switch boolean not null default false,   -- a business follow's switch for this scope (event_invites, news) counts as a stop
  about text not null,
  check ((class = 'chosen') = (consent_scope is not null))
);
alter table private.message_kinds add column if not exists follow_switch boolean not null default false;
revoke all on table private.message_kinds from public, anon, authenticated;

insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about) values
  ('sign_in', 'sign_in', null, true, false, 'Sign-in links and email-change confirmations (Supabase Auth). Always sent.'),
  ('welcome', 'sign_in', null, true, false, 'The "You''re in" email after approval (Supabase Auth invite). A sign-in link, so always sent.'),
  ('invites', 'chosen', 'invites', false, true, 'Event invites by email (to members and to guests) and in the app; board invites in the app.'),
  ('news', 'chosen', 'news', false, true, 'News from a business. No email path yet.'),
  ('team_invite', 'chosen', 'invites', false, false, 'An invite to join a business''s team, in the app. A stop of the business or of the inviter refuses it; a holiday and a follow''s event-invite switch don''t (Tim, 12 Dec).'),
  ('email_confirm', 'transactional', null, true, false, 'The confirm email before turning something back on from outside the app.'),
  ('signup_thanks', 'transactional', null, true, false, 'The thank-you after the join form.'),
  ('wire_approval', 'transactional', null, true, false, 'The News wire''s one approval email to a remembered sender.'),
  ('wire_claim', 'transactional', null, true, false, 'The News wire''s claim confirm email.')
on conflict (kind) do update set class = excluded.class, consent_scope = excluded.consent_scope,
  default_on = excluded.default_on, follow_switch = excluded.follow_switch, about = excluded.about;

-- ---------- 2. the pieces it reads ----------
-- The member an address belongs to: only their sign-in email, the one address they've proven. work_emails has no
-- record of being verified (any member can add any address), so a work email is a plain address here: only the
-- stops, blocks and kept "no"s recorded against the address itself apply, and nobody's settings reach it.
create or replace function private.address_member(p_email text) returns uuid
language sql stable security definer set search_path to '' as $$
  select p.id from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = lower(trim(p_email)) limit 1;
$$;

-- Stopped: muted this sender (for this kind or everything), or (when p_follow) follows the business with that kind
-- switched off.
create or replace function private.sender_muted(p_profile uuid, p_sender_kind text, p_sender_id uuid, p_scope text,
  p_follow boolean default true) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_profile is not null and p_sender_id is not null and (
    exists (select 1 from public.hear_from h where h.profile_id = p_profile and h.sender_kind = p_sender_kind and h.sender_id = p_sender_id
            and h.kind in ('all', p_scope) and h.state = 'muted')
    or (p_follow and p_sender_kind = 'business' and exists (select 1 from public.business_follows f where f.profile_id = p_profile and f.business_id = p_sender_id
            and ((p_scope = 'invites' and not f.event_invites) or (p_scope = 'news' and not f.news)))));
$$;
-- On holiday from this sender: a snooze that hasn't ended.
create or replace function private.sender_snoozed(p_profile uuid, p_sender_kind text, p_sender_id uuid, p_scope text) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_profile is not null and p_sender_id is not null and exists (
    select 1 from public.hear_from h where h.profile_id = p_profile and h.sender_kind = p_sender_kind and h.sender_id = p_sender_id
      and h.kind in ('all', p_scope) and h.state = 'snoozed' and h.until > now());
$$;

-- ---------- 3. the one check ----------
create or replace function private.send_verdict(p_profile uuid, p_email text, p_sender_kind text, p_sender_id uuid,
  p_kind text, p_channel text) returns text
language plpgsql stable security definer set search_path to '' as $$
declare k record; pid uuid := p_profile; em text := nullif(lower(trim(coalesce(p_email, ''))), '');
begin
  select * into k from private.message_kinds where kind = p_kind;
  if k.kind is null then raise exception 'send_verdict: no kind of message called %', p_kind; end if;
  if p_channel is null or p_channel not in ('email', 'app') then raise exception 'send_verdict: no channel called %', p_channel; end if;
  if k.class = 'sign_in' then return 'ok'; end if;
  if pid is null and em is not null then pid := private.address_member(em); end if;
  if p_channel = 'email' then
    if em is null and pid is not null then select lower(u.email) into em from auth.users u where u.id = pid; end if;
    if em is null or em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return 'no_address'; end if;
  elsif pid is null then
    return 'no_address';   -- only a member can be reached in the app
  end if;
  -- every kind but sign-in: an account being deleted, and (by email) a bounce, a complaint or "stop all"
  if pid is not null and not exists (select 1 from public.profiles p where p.id = pid and p.deleting_at is null) then return 'gone'; end if;
  if p_channel = 'email' and exists (select 1 from public.email_blocks b where b.email = em and b.cleared_at is null) then return 'blocked'; end if;
  if k.class = 'transactional' then return 'ok'; end if;
  if pid is not null then
    -- a member: their own switches (email only), then who they hear from (email and app)
    if p_channel = 'email' then
      if not coalesce(private.newest_consent(pid, 'all'), true) then return 'off'; end if;
      if not coalesce(private.newest_consent(pid, k.consent_scope), k.default_on) then return 'off'; end if;
      if exists (select 1 from public.profile_private pp where pp.id = pid and pp.emails_snoozed_until > now()) then return 'snoozed'; end if;
    end if;
    if private.sender_muted(pid, p_sender_kind, p_sender_id, k.consent_scope, k.follow_switch) then return 'stopped'; end if;
    if private.sender_snoozed(pid, p_sender_kind, p_sender_id, k.consent_scope) then return 'holiday'; end if;
    return 'ok';
  end if;
  -- an address not on the app: a "no" kept for that address (a former member's), and this sender's stop link
  if (select c.granted from public.email_consents c where lower(c.email) = em and c.scope = 'all'
      order by c.created_at desc, c.id desc limit 1) is false
     or (select c.granted from public.email_consents c where lower(c.email) = em and c.scope = k.consent_scope
      order by c.created_at desc, c.id desc limit 1) is false then
    return 'off';
  end if;
  if p_sender_id is not null and exists (select 1 from public.guest_email_stops s
       where s.email = em and s.sender_kind = p_sender_kind and s.sender_id = p_sender_id) then
    return 'stopped';
  end if;
  return 'ok';
end $$;

create or replace function private.may_send(p_profile uuid, p_email text, p_sender_kind text, p_sender_id uuid,
  p_kind text, p_channel text) returns boolean
language sql stable security definer set search_path to '' as $$
  select private.send_verdict(p_profile, p_email, p_sender_kind, p_sender_id, p_kind, p_channel) = 'ok';
$$;

-- ---------- 4. the old checks answer through it ----------
create or replace function private.can_email(p_profile uuid, p_kind text, p_sender_kind text, p_sender_id uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select private.send_verdict(p_profile, null, p_sender_kind, p_sender_id, p_kind, 'email') = 'ok';
$$;

create or replace function private.can_email_guest(p_email text, p_sender_kind text, p_sender_id uuid)
 returns boolean language sql stable security definer set search_path to '' as $$
  select private.send_verdict(null, p_email, p_sender_kind, p_sender_id, 'invites', 'email') = 'ok';
$$;

create or replace function private.biz_stopped(p_profile uuid, p_business uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_business is not null and private.sender_muted(p_profile, 'business', p_business, 'invites');
$$;
create or replace function private.biz_holiday(p_profile uuid, p_business uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_business is not null and private.sender_snoozed(p_profile, 'business', p_business, 'invites');
$$;

-- Settings: is this kind on for this sender?
create or replace function private.sender_on(p_profile uuid, sk text, sid uuid, w text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not private.sender_muted(p_profile, sk, sid, w) and not private.sender_snoozed(p_profile, sk, sid, w);
$$;

-- In-app invites: the link rules stay here; stops and deletion come from the check (channel 'app').
create or replace function private.invite_check(p_business uuid, p_ids uuid[])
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
      p_business is not null and exists (select 1 from public.group_optouts o where o.profile_id = i.pid and o.business_id = p_business) as has_left,
      coalesce((select pp.business_groups from public.profile_private pp where pp.id = i.pid), true) as switch_on
    from ids i join public.profiles p on p.id = i.pid),
  judged as (
    select x.*, x.connected or x.my_guest or x.team or ((select me.staff from me) and (x.follows or x.guest or x.contact)) as linked,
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

-- ---------- 5. guest invites: every address invited, the check decides the email ----------
alter table public.guest_invites add column if not exists email_held_at timestamptz;   -- functions only; no member grant

create or replace function public.invite_people_to_event(p_event uuid, p_group uuid default null, p_ids uuid[] default null,
  p_message text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); eb uuid; cand uuid[]; msg text := nullif(left(trim(p_message), 1000), '');
  n int; v_already int; v_nl int; v_st int; v_un int; today int;
  m int; g_already int; g_lim int;
begin
  if uid is null or p_event is null or not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  if p_group is not null and not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id into eb from public.events where id = p_event;
  cand := case when p_group is not null
               then array(select gm.profile_id from public.group_members gm where gm.group_id = p_group and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  with chk as (select * from private.invite_check(eb, cand)),
  fresh as (
    select c.profile_id from chk c
    where c.verdict = 'ok'
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = c.profile_id)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = c.profile_id)),
  ins as (
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, group_id, message)
    select p_event, f.profile_id, uid, eb, p_group, msg from fresh f
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from chk where verdict = 'ok') - (select count(*) from ins),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into n, v_already, v_nl, v_st, v_un;
  -- people not on the app: only your own contacts, with an email, at most 200 a day. Every address is invited; whether
  -- it's emailed is decided by the check when the email job runs, and the host is told nothing about any address.
  select count(*) into today from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day';
  with cands as (
    select o.id, o.email, o.created_at from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null
      and case when p_group is not null then exists (select 1 from public.group_members gm where gm.group_id = p_group and gm.offline_id = o.id)
               else o.id = any(coalesce(p_ids, '{}')) end),
  judged as (
    select c.*, exists (select 1 from public.guest_invites gi where gi.event_id = p_event and gi.offline_id = c.id) as already
    from cands c),
  ok_ as (select * from judged where not already order by created_at limit greatest(200 - today, 0)),
  ins as (
    insert into public.guest_invites (event_id, offline_id, invited_by, business_id, group_id, message)
    select p_event, k.id, uid, eb, p_group, msg from ok_ k
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from judged where already) + (select count(*) from ok_) - (select count(*) from ins),
         (select count(*) from judged where not already) - (select count(*) from ok_)
  into m, g_already, g_lim;
  return jsonb_build_object('invited', n, 'guests', m, 'total', n + m, 'already', v_already + g_already,
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st, 'unavailable', v_un, 'daily_limit', g_lim));
end $$;

create or replace function public.guest_invite_emails_due(lim integer default 40)
 returns jsonb language plpgsql security definer set search_path to '' as $function$
declare r record; out jsonb := '[]'::jsonb; sk text; sid uuid; em text; loc text; handed text[] := '{}';
begin
  for r in
    select gi.id, gi.event_id, gi.invited_by, gi.business_id, gi.message, gi.link_token,
           e.title, e.translations, e.starts_at, e.ends_at, e.timezone, e.venue, e.city, o.email, o.name
    from public.guest_invites gi
    join public.events e on e.id = gi.event_id
    join public.offline_contacts o on o.id = gi.offline_id
    where gi.emailed_at is null and gi.email_checked_at is null
      and gi.created_at > now() - interval '2 days'
      and e.starts_at > now() and not coalesce(e.cancelled, false)
    order by gi.created_at
    limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of gi skip locked
  loop
    update public.guest_invites set email_checked_at = now() where id = r.id;
    sk := case when r.business_id is not null then 'business' else 'person' end;
    sid := coalesce(r.business_id, r.invited_by);
    em := lower(trim(coalesce(r.email, '')));
    if sid is null then continue; end if;
    -- the one check: a member's address gets that member's own rules
    if not private.may_send(null, em, sk, sid, 'invites', 'email') then
      update public.guest_invites set email_held_at = now() where id = r.id;
      continue;
    end if;
    -- one email per address per event: skip if one went out already, or is going out in this run
    if (r.event_id::text || ' ' || em) = any(handed)
       or exists (select 1 from public.guest_invites x join public.offline_contacts xo on xo.id = x.offline_id
                  where x.event_id = r.event_id and x.id <> r.id and x.emailed_at is not null and lower(trim(xo.email)) = em) then continue; end if;
    handed := handed || (r.event_id::text || ' ' || em);
    loc := coalesce((select p.locale from public.profiles p where p.id = r.invited_by), 'en');
    out := out || jsonb_build_object(
      'guest_invite_id', r.id, 'event_id', r.event_id, 'email', em, 'first_name', split_part(trim(r.name), ' ', 1), 'locale', loc,
      'from_name', coalesce(private.person_name(r.invited_by), (select name from public.businesses where id = r.business_id)),
      'business', (select name from public.businesses where id = r.business_id),
      'sender_name', case when sk = 'business' then (select name from public.businesses where id = sid) else private.person_name(sid) end,
      'message', r.message, 'link_token', r.link_token,
      'stop_token', private.guest_email_link(em, sk, sid),
      'stop_all_token', private.guest_email_link(em, 'all', null),
      'title', coalesce(r.translations -> loc ->> 'title', r.title),
      'starts_at', r.starts_at, 'ends_at', r.ends_at, 'timezone', r.timezone, 'venue', r.venue, 'city', r.city);
  end loop;
  return out;
end $function$;

-- The host's list and numbers: a held guest invite looks like one that was emailed and delivered when it was held
create or replace function public.event_invite_people(p_event uuid)
 returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select case when private.can_manage_event(p_event) then coalesce(jsonb_agg(x.j order by lower(x.sortname)), '[]'::jsonb) end
  from (
    select coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '') as sortname, jsonb_build_object(
      'profile_id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'handle', p.handle,
      'avatar_path', p.avatar_path, 'invited_at', i.created_at,
      'emailed_at', i.emailed_at, 'delivered_at', i.delivered_at, 'opened_at', i.opened_at, 'open_count', i.open_count,
      'clicked_at', i.clicked_at, 'bounced', i.bounced_at is not null, 'app_opened_at', i.app_opened_at,
      'rsvp', r.status) as j
    from public.event_invites i join public.profiles p on p.id = i.profile_id
    left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
    where i.event_id = p_event
    union all
    select o.name, jsonb_build_object(
      'guest', true, 'guest_id', gi.id, 'name', o.name, 'invited_at', gi.created_at,
      'emailed_at', coalesce(gi.emailed_at, gi.email_held_at), 'delivered_at', coalesce(gi.delivered_at, gi.email_held_at),
      'opened_at', gi.opened_at, 'open_count', gi.open_count,
      'clicked_at', gi.clicked_at, 'bounced', gi.bounced_at is not null, 'rsvp', gi.rsvp)
    from public.guest_invites gi join public.offline_contacts o on o.id = gi.offline_id
    where gi.event_id = p_event) x;
$function$;

create or replace function public.event_invite_stats(p_event uuid)
 returns jsonb language sql stable security definer set search_path to 'public' as $function$
  with a as (
    select i.emailed_at, i.delivered_at, i.opened_at, i.clicked_at, i.app_opened_at, i.bounced_at, r.status as rsvp
    from public.event_invites i left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
    where i.event_id = p_event
    union all
    select coalesce(gi.emailed_at, gi.email_held_at), coalesce(gi.delivered_at, gi.email_held_at), gi.opened_at, gi.clicked_at,
           null, gi.bounced_at, gi.rsvp
    from public.guest_invites gi where gi.event_id = p_event)
  select case when private.can_manage_event(p_event) then jsonb_build_object(
    'invited', count(*),
    'emailed', count(a.emailed_at),
    'delivered', count(a.delivered_at),
    'opened', count(a.opened_at),
    'clicked', count(a.clicked_at),
    'opened_in_app', count(a.app_opened_at),
    'bounced', count(a.bounced_at),
    'going', count(*) filter (where a.rsvp = 'going'),
    'maybe', count(*) filter (where a.rsvp = 'maybe'),
    'not_going', count(*) filter (where a.rsvp = 'not_going')) end
  from a;
$function$;

-- ---------- 6. a stop on a member's sign-in address is the member's own stop ----------
-- A guest stop link pressed for an address that is (or later becomes) a member's sign-in email is recorded as that
-- member's mute of the sender's invites in hear_from: Settings lists it, lifting it there truly lifts it, and it covers
-- in-app invites from that sender exactly as a mute made in Settings does. The guest_email_stops row stays as the
-- record of the press; send_verdict never reads it for a member. carried_at marks the rows already carried, so nothing
-- is carried twice (a lifted stop stays lifted, even if this file runs again). For a plain address (not a member's
-- sign-in email, including an unproven work email) the row is what holds. Blocks stay address-level (part 3).
alter table public.guest_email_stops add column if not exists carried_at timestamptz;   -- functions only; no member grant

-- carry the stops not yet carried, for one member (p_profile) or all of them
create or replace function private.carry_guest_stops(p_profile uuid default null) returns integer
language plpgsql security definer set search_path to '' as $$
declare n integer;
begin
  with todo as (
    select s.email, s.sender_kind, s.sender_id, s.source, p.id as pid
    from public.guest_email_stops s
    join auth.users u on lower(u.email) = s.email
    join public.profiles p on p.id = u.id
    where s.carried_at is null and (p_profile is null or p.id = p_profile)
    for update of s),
  ins as (
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    select t.pid, t.sender_kind, t.sender_id, 'invites', 'muted', null, case when t.source = 'complaint' then 'complaint' else 'email_link' end
    from todo t
    on conflict (profile_id, sender_kind, sender_id, kind) do nothing   -- a choice the member already made stands
    returning 1)
  update public.guest_email_stops s set carried_at = now()
  from todo t where s.email = t.email and s.sender_kind = t.sender_kind and s.sender_id = t.sender_id;
  get diagnostics n = row_count;
  return n;
end $$;

-- joining: the stops pressed while a guest
create or replace function private.profiles_carry_guest_stops() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  perform private.carry_guest_stops(new.id);
  return new;
end $$;
create or replace trigger profiles_carry_guest_stops after insert on public.profiles
  for each row execute function private.profiles_carry_guest_stops();

-- a link pressed after joining, whatever writes the row: the member's mute, now (pressing it is a fresh choice, so it
-- mutes again even if they had lifted an earlier one)
create or replace function private.guest_stop_to_member() returns trigger
language plpgsql security definer set search_path to '' as $$
declare pid uuid;
begin
  select p.id into pid from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = new.email limit 1;
  if pid is not null then
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    values (pid, new.sender_kind, new.sender_id, 'invites', 'muted', null, case when new.source = 'complaint' then 'complaint' else 'email_link' end)
    on conflict (profile_id, sender_kind, sender_id, kind)
    do update set state = 'muted', until = null, source = excluded.source, updated_at = now();
    new.carried_at := now();
  end if;
  return new;
end $$;
create or replace trigger guest_stop_to_member before insert on public.guest_email_stops
  for each row execute function private.guest_stop_to_member();

-- a member's sign-in email changes to an address that had stopped senders as a guest: carry those stops now, in the
-- same transaction (nothing else in the repo follows a sign-in email change, so this hangs on auth.users itself). The
-- address's rows are carried afresh for the new owner, since any earlier carry was another member's
create or replace function private.users_email_carry_stops() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if new.email is not null and lower(new.email) is distinct from lower(old.email)
     and exists (select 1 from public.profiles p where p.id = new.id) then
    -- a fault here must never undo the email change itself: signing in comes first
    begin
      update public.guest_email_stops set carried_at = null where email = lower(new.email);
      perform private.carry_guest_stops(new.id);
    exception when others then
      raise warning 'users_email_carry_stops: % (%)', sqlerrm, sqlstate;
    end;
  end if;
  return new;
end $$;
create or replace trigger users_email_carry_stops after update of email on auth.users
  for each row execute function private.users_email_carry_stops();

-- members who joined before this: their stops, carried once
select private.carry_guest_stops();

-- ---------- 7. the other emails ask the check ----------
-- The News wire's approval and claim emails to an address the check refuses are held: tried again every 10 minutes
-- (so they go if the block is cleared) for 3 days from the first hold, then given up: the due time is cleared and the
-- held time stays, so an admin sees "never sent, held since". Functions only: these tables have no member grants.
alter table public.wire_senders add column if not exists approval_email_held_at timestamptz;
alter table public.wire_claims add column if not exists email_held_at timestamptz;

create or replace function public.wire_claim_emails_due(lim integer default 20)
returns table (claim_id uuid, address text, business text, claimant text, token text, locale text)
language plpgsql security definer set search_path = '' as $$
declare r record; tk text;
begin
  for r in select c.id, s.address, b.name as bname, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as cname, p.locale as loc,
             c.email_held_at as held
           from public.wire_claims c join public.wire_senders s on s.id = c.sender_id join public.businesses b on b.id = c.business_id
           left join public.profiles p on p.id = c.claimant
           where c.email_due_at <= now() and c.email_sent_at is null and c.status = 'waiting'
           order by c.email_due_at limit lim for update of c skip locked loop
    if not private.may_send(null, r.address, null, null, 'wire_claim', 'email') then
      update public.wire_claims set email_held_at = coalesce(r.held, now()),
        email_due_at = case when r.held < now() - interval '3 days' then null else now() + interval '10 minutes' end
      where id = r.id;
      continue;
    end if;
    tk := private.wire_token();
    update public.wire_claims set email_held_at = null, token_hash = private.wire_hash(tk), token_expires_at = now() + interval '7 days', email_due_at = now() + interval '10 minutes' where id = r.id;
    claim_id := r.id; address := r.address; business := r.bname; claimant := r.cname; token := tk; locale := r.loc;
    return next;
  end loop;
end $$;

create or replace function public.wire_approval_emails_due(lim integer default 20)
returns table (sender_id uuid, address text, name text, title text, token text)
language plpgsql security definer set search_path = '' as $$
declare r record; tk text;
begin
  for r in select s.id, s.address, coalesce(s.display_name, s.domain) as nm,
             (select p.title from public.wire_promos p where p.sender_id = s.id and p.state in ('published', 'unclaimed') order by p.published_at desc limit 1) as ttl,
             s.approval_email_held_at as held
           from public.wire_senders s
           where s.approval_email_due_at <= now() and s.approval_email_at is null and s.status = 'remembered'
           order by s.approval_email_due_at limit lim for update of s skip locked loop
    if not private.may_send(null, r.address, null, null, 'wire_approval', 'email') then
      update public.wire_senders set approval_email_held_at = coalesce(r.held, now()),
        approval_email_due_at = case when r.held < now() - interval '3 days' then null else now() + interval '10 minutes' end
      where id = r.id;
      continue;
    end if;
    tk := private.wire_token();
    update public.wire_senders set approval_email_held_at = null, claim_token_hash = case when business_id is null then private.wire_hash(tk) end,
      claim_token_expires_at = case when business_id is null then now() + interval '30 days' end,
      approval_email_due_at = now() + interval '10 minutes' where id = r.id;
    sender_id := r.id; address := r.address; name := r.nm; title := r.ttl; token := tk;
    return next;
  end loop;
end $$;

create or replace function public.confirm_emails_due(lim integer default 40) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb;
begin
  for r in
    select c.token, c.profile_id, c.action, u.email, coalesce(p.locale, 'en') as locale
    from public.email_confirms c join auth.users u on u.id = c.profile_id join public.profiles p on p.id = c.profile_id
    where c.sent_at is null and c.used_at is null and c.expires_at > now() and c.created_at > now() - interval '1 day'
    order by c.created_at limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of c skip locked
  loop
    update public.email_confirms set sent_at = now() where token = r.token;
    -- the one check: nothing to a bounced or spam-marked address, or to an account being deleted
    if not private.may_send(r.profile_id, null, null, null, 'email_confirm', 'email') then continue; end if;
    out := out || jsonb_build_object('token', r.token, 'email', r.email, 'locale', r.locale, 'what', r.action->>'what',
      'sender', case r.action->>'sender_kind' when 'business' then (select name from public.businesses where id = (r.action->>'sender_id')::uuid)
                                             when 'person' then private.person_name((r.action->>'sender_id')::uuid) end);
  end loop;
  return out;
end $$;

create or replace function public.signup_thanks_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; wait interval;
begin
  -- the delay from join_form_flood_brake (ticket 13): a sign-up is due once it is thanks_delay old
  select s.thanks_delay into wait from private.join_form_settings s where s.id;
  wait := coalesce(wait, interval '5 minutes');
  for r in
    select s.id, s.email, s.first_name from public.signups s
    where s.thanks_sent_at is null and s.created_at > now() - interval '2 days' and s.created_at <= now() - wait
    order by s.created_at limit least(greatest(coalesce(lim, 20), 1), 50)
    for update of s skip locked
  loop
    update public.signups set thanks_sent_at = now() where id = r.id;
    if not private.may_send(null, r.email, null, null, 'signup_thanks', 'email') then
      update public.signups set thanks_resend_id = 'blocked' where id = r.id;
      continue;
    end if;
    out := out || jsonb_build_object('signup_id', r.id, 'email', r.email, 'first_name', r.first_name);
  end loop;
  return out;
end $$;

-- ---------- 7b. team invites ask the check ----------
-- public.team_invite (20261211233538_team_invites.sql) read hear_from itself. Its stop rule now comes from the check,
-- kind 'team_invite' (channel 'app'): refused when the member muted the business or the inviter, for invites or
-- everything; not refused for a holiday or a follow with event invites switched off. Every answer is what it was
-- (Tim's rules of 12 Dec); everything else in it is unchanged.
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
     -- a stop of the business or of the inviter, asked of the one check (kind team_invite: a holiday passes, as before)
     or private.send_verdict(p_profile, null, 'business', p_business, 'team_invite', 'app') not in ('ok', 'holiday')
     or private.send_verdict(p_profile, null, 'person', uid, 'team_invite', 'app') not in ('ok', 'holiday')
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

-- ---------- 8. who can call what ----------
-- The check and its pieces are for other functions only. The public functions above keep the grants they had
-- (create or replace keeps them): members call invite_people_to_event, event_invite_people and event_invite_stats; the
-- email job (service role) calls the *_due functions.
revoke all on function private.address_member(text), private.sender_muted(uuid, text, uuid, text, boolean),
  private.sender_snoozed(uuid, text, uuid, text), private.send_verdict(uuid, text, text, uuid, text, text),
  private.may_send(uuid, text, text, uuid, text, text), private.profiles_carry_guest_stops(),
  private.carry_guest_stops(uuid), private.guest_stop_to_member(), private.users_email_carry_stops()
  from public, anon, authenticated;
