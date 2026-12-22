-- Hidden events, ticket 04: the event form's two settings. This is the migration that lets a hidden event exist: a
-- business admin making an event, or anyone who may edit it, can now save visibility 'hidden' and email_guests.
-- Spec: vault App/Tickets/hidden-events/spec.md, "Who can see it", "is an email link enough", "Changing the setting later".
--
-- What changes
--   1. The hold goes: the trigger events_hidden_shut and its function (20261221044334_hidden_events_helper.sql).
--      email_guests gets insert and update grants. Who may save either is the rules on events as they are: insert, an
--      admin of the business; update, whoever private.can_manage_event passes.
--   2. The members' read rule on events lets an admin of the event's business read a hidden row from the row itself.
--      The app inserts and asks for the id back, and Postgres then checks the read rule on the new row, which
--      private.can_see_event can't find yet (it looks the event up), so the insert was refused. Nobody gains sight of
--      anything: the helper already says yes to the same admins, by the same check.
--   3. private.can_see_event: the series arm (a regular, or someone invited to any night) counts only when the series
--      itself is hidden. One night of an open series can now be made hidden, and any member can become a regular of an
--      open series. No series can be hidden until ticket 05, so until then the arm lets nobody in. Nothing else in it
--      changes.
--   4. The day-before reminder follows 3: it names the event, its place and its street address, so a series' regulars
--      get one for a hidden night only when the series is hidden. Going and maybe are reminded as before. Patched in
--      place, one condition each: private.reminders_claim and reminder_emails_due (its second tries).
--   5. event_visibility_counts(event): how many are going or maybe (members and email guests) and how many email guests
--      are on the list, for the form's warnings. Only for those who may manage the event.
--   6. invite_people_to_event: on a hidden event with email_guests false, someone not on the app is left off the guest
--      list and named to the host. The answer gains skipped.app_only and left_out, and keeps every key it had.
--      invite_to_event calls it, so it follows; nothing else makes a guest invite. An email guest already on the list
--      keeps their place, link and answer.
--   7. A hidden night of a series that isn't hidden must be detached (the trigger events_hidden_night_detached). Saving
--      a series rewrites its nights that aren't detached with the series' own visibility, or removes and remakes them,
--      so such a night would come back open. The app's night form always detaches, so only a direct call is refused.
--      A hidden series' nights (ticket 05) are hidden and not detached, and pass. A check constraint can't hold this
--      without refusing those, since it can't look at the series.
--
-- With today's front end: every event stays exactly as visible as it was (none is hidden), its form saves members and
-- public as before, and the two new keys in the invite answer are ones it doesn't read.
-- Safe to run twice.

-- 1. The hold goes, and the setting can be saved ------------------------------------------------------------------------
drop trigger if exists events_hidden_shut on public.events;
drop function if exists private.events_hidden_shut();
grant select (email_guests), insert (email_guests), update (email_guests) on public.events to authenticated;

-- 2. The members' read rule: an admin of the business is decided from the row, so insert … returning works ----------------
alter policy "members read events" on public.events
  using ((select private.is_member()) and case when visibility = 'hidden'
    then private.is_business_admin(business_id) or private.can_see_event(id) else true end);

-- 3. The helper (as in 20261221044334_hidden_events_helper.sql; only the series arm changes) ---------------------------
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
        -- an email guest who joined through their invite
        or exists (select 1 from public.guest_invites gi join joined j on j.gid = gi.id where gi.event_id = ev.id)
        -- a night of a hidden series: invited to any night (in the app, or as an email guest who joined), or a regular.
        -- A hidden night of a series that isn't hidden has only its own readers, above
        or (exists (select 1 from public.event_series es where es.id = ev.series_id and es.visibility = 'hidden') and (
          exists (select 1 from public.series_regulars sr where sr.series_id = ev.series_id and sr.profile_id = me.uid)
          or exists (select 1 from public.event_invites i join public.events n on n.id = i.event_id
                     where n.series_id = ev.series_id and i.profile_id = me.uid)
          or exists (select 1 from public.guest_invites gi join joined j on j.gid = gi.id join public.events n on n.id = gi.event_id
                     where n.series_id = ev.series_id))))
    end
    from public.events ev cross join me where ev.id = e), false);
$$;
revoke all on function private.can_see_event(uuid) from public, anon;
grant execute on function private.can_see_event(uuid) to authenticated;   -- the read rule runs as the member

-- 4. The day-before reminder: a series' regulars, for a hidden night, only when the series is hidden --------------------
do $patch$
declare d text; r record;
begin
  for r in select * from (values
      ('private.reminders_claim(integer)', 'join public.series_regulars sr on sr.series_id = d.series_id',
       ' and (d.visibility <> ''hidden'' or exists (select 1 from public.event_series es where es.id = d.series_id and es.visibility = ''hidden''))'),
      ('public.reminder_emails_due(integer)', 'where sr.series_id = ev.series_id and sr.profile_id = s.profile_id',
       ' and (ev.visibility <> ''hidden'' or exists (select 1 from public.event_series es where es.id = ev.series_id and es.visibility = ''hidden''))')
    ) v(fn, anchor, more) loop
    d := pg_get_functiondef(r.fn::regprocedure);
    if position('es.visibility' in d) = 0 then
      if (length(d) - length(replace(d, r.anchor, ''))) / length(r.anchor) <> 1 then
        raise exception '%: its series regulars were not found once', r.fn;
      end if;
      execute replace(d, r.anchor, r.anchor || r.more);
    end if;
  end loop;
end $patch$;

-- 5. The numbers the form shows before a change of setting ---------------------------------------------------------------
create or replace function public.event_visibility_counts(p_event uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
begin
  if (select auth.uid()) is null or p_event is null or not private.can_manage_event(p_event) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'going_maybe', (select count(*) from public.rsvps r where r.event_id = p_event and r.status in ('going', 'maybe'))
                 + (select count(*) from public.guest_invites gi where gi.event_id = p_event and gi.rsvp in ('going', 'maybe')),
    'email_guests', (select count(*) from public.guest_invites gi where gi.event_id = p_event));
end $$;
revoke all on function public.event_visibility_counts(uuid) from public, anon;
grant execute on function public.event_visibility_counts(uuid) to authenticated;

-- 6. Inviting (as in 20261220213032_guest_list_event_owned.sql; only the guest branch and the answer change) -----------
create or replace function public.invite_people_to_event(p_event uuid, p_list uuid default null, p_ids uuid[] default null,
  p_message text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); eb uuid; cand uuid[]; msg text := nullif(left(trim(p_message), 1000), '');
  n int; v_already int; v_nl int; v_st int; v_un int; today int;
  m int; g_already int; g_lim int; app_only boolean; g_app int; g_left jsonb;
begin
  if uid is null or p_event is null or not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  if p_list is not null and not private.can_edit_list(p_list) then raise exception 'not allowed'; end if;
  select business_id, visibility = 'hidden' and email_guests is not distinct from false into eb, app_only
  from public.events where id = p_event;
  cand := case when p_list is not null
               then array(select gm.profile_id from public.list_members gm where gm.list_id = p_list and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  with chk as (select * from private.invite_check(eb, cand)),
  fresh as (
    select c.profile_id from chk c
    where c.verdict = 'ok'
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = c.profile_id)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = c.profile_id)),
  ins as (
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, list_id, message)
    select p_event, f.profile_id, uid, eb, p_list, msg from fresh f
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from chk where verdict = 'ok') - (select count(*) from ins),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into n, v_already, v_nl, v_st, v_un;
  -- people not on the app: only your own contacts, with an email, at most 200 a day. Every address is invited; whether
  -- it's emailed is decided by the check when the email job runs, and the host is told nothing about any address. The
  -- guest's name and email are copied onto the event's list; an address already on it (from any contact) is skipped.
  -- On a hidden event that is in the app only nobody new goes on it: those left out are counted and named (your own
  -- contacts, the first 50 by name). Whoever is on it already keeps their link.
  select count(*) into today from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day';
  with cands as (
    select o.id, left(nullif(trim(o.name), ''), 160) as nm, left(lower(trim(o.email)), 200) as em, o.created_at
    from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null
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

-- 7. A hidden night of an open series is detached, so an edit of the series leaves it alone --------------------------------
-- Security definer, so it sees the series whoever saves the night.
create or replace function private.events_hidden_night_detached() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if new.visibility = 'hidden' and new.series_id is not null and not coalesce(new.detached, false)
     and not exists (select 1 from public.event_series es where es.id = new.series_id and es.visibility = 'hidden') then
    raise exception 'a hidden night of a series that is not hidden must be detached' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke all on function private.events_hidden_night_detached() from public, anon, authenticated;
create or replace trigger events_hidden_night_detached before insert or update of visibility, detached, series_id on public.events
  for each row execute function private.events_hidden_night_detached();
