-- Hidden events, ticket 01: the hidden level and the one "can see this event" helper. Database only: nothing on
-- screen changes, and no member can make a hidden event yet (ticket 04 opens it).
-- Spec: vault App/Tickets/hidden-events/spec.md, "Who reads a hidden event" and "Settled with Tim, 20 Dec".
--
-- What changes
--   1. events.visibility gains a third value, 'hidden' (only people invited). A hidden event must have a business.
--      events.email_guests (nullable, no default) says whether an email link is enough on a hidden event: null or true,
--      it is; false, in the app only. An event with neither set behaves exactly as today. No insert or update grant on
--      email_guests yet (members can't set anything hidden until ticket 04); members read it through their table-wide
--      select on events, strangers don't (their select is by column).
--   2. private.can_see_event(e): can the signed-in person see this event? Public: yes. Members: any member. Hidden:
--      a member who is invited to it; going or maybe; an organizer who holds their place; an admin or team member of
--      its own business (an office's team for an office's event, never the main business's); an email guest who
--      joined through their own invite link (the sign-up that recorded the invite, or a door kept with their id); and
--      on a night of a series, someone invited to any night of it (in the app, or as an email guest who joined) or a
--      regular of it. App admins get nothing extra. It reads teams only through is_business_staff and
--      is_business_admin. Each kind of reader is an independent arm, so a later kind (members an event is shared
--      with) is one more arm and no caller changes.
--   3. The members' read rule on events: every event that isn't hidden, as before; a hidden one when the helper says
--      yes. The strangers' rule (public only) is unchanged and already leaves hidden out.
--   4. Held shut until ticket 04: a trigger refuses any insert or update that makes an event hidden when it comes from
--      anyone signed in or through the API (a member directly, a function a member calls, the service role). Only the
--      database owner with no sign-in can (the rolled-back tests). Members and public writes are untouched. Series
--      can't carry it: event_series keeps its own check (members, public), and fill_series and series_changed copy
--      the series' value. Ticket 04 opens it by dropping the trigger events_hidden_shut (and grants email_guests).
-- Safe to run twice.

-- 1. The level and the setting ------------------------------------------------------------------------------------------
alter table public.events add column if not exists email_guests boolean;
alter table public.events drop constraint if exists events_visibility_check;
alter table public.events add constraint events_visibility_check
  check (visibility = any (array['members'::text, 'public'::text, 'hidden'::text]));
alter table public.events drop constraint if exists events_hidden_has_business;
alter table public.events add constraint events_hidden_has_business
  check (visibility <> 'hidden' or business_id is not null);

-- 2. The helper -----------------------------------------------------------------------------------------------------------
-- Arms, one per kind of reader of a hidden event. A later kind goes in as one more "or exists" arm.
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
        -- a night of a series: invited to any night (in the app, or as an email guest who joined), or a regular
        or (ev.series_id is not null and (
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

-- 3. The members' read rule: the helper only for hidden rows, so every other row is decided exactly as before --------
drop policy if exists "members read events" on public.events;
create policy "members read events" on public.events for select to authenticated
  using ((select private.is_member()) and case when visibility = 'hidden' then private.can_see_event(id) else true end);

-- 4. Held shut until ticket 04 ----------------------------------------------------------------------------------------------
-- Not security definer, so a member writing directly is seen as their own role; a function a member calls still
-- carries their sign-in. Only a change into 'hidden' is refused: editing an event that is already hidden is not.
create or replace function private.events_hidden_shut() returns trigger
language plpgsql set search_path to '' as $$
begin
  if new.visibility = 'hidden' and (tg_op = 'INSERT' or old.visibility is distinct from 'hidden')
     and (current_user in ('anon', 'authenticated', 'service_role')
          or (select auth.uid()) is not null or (select auth.role()) is not null) then
    raise exception 'hidden events are not open yet' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.events_hidden_shut() from public, anon, authenticated;
drop trigger if exists events_hidden_shut on public.events;
create trigger events_hidden_shut before insert or update of visibility on public.events
  for each row execute function private.events_hidden_shut();
