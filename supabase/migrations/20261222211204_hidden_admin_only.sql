-- Hidden events, ticket 09: only an admin of the business changes who sees a hidden event, and leaving a team ends the
-- person's "I'm a regular" on that business's hidden series.
-- Spec: vault App/Tickets/hidden-events/spec.md, "Who can see it", "Who reads a hidden event"; ticket 09 there.
--
-- What changes
--   1. A trigger on events, events_who_sees_admin_only, refuses (42501) an update that changes visibility or
--      email_guests when the event is hidden before the change or after it, unless the member behind the call is an
--      admin of the event's business. So an organizer who isn't one can't open a hidden event, can't hide an open one
--      and can't change whether an email link is enough. It compares the old row with the new one, which a policy
--      can't. The same value sent again always passes, and an empty email_guests is the same as true. Everything else
--      an organizer saves is as before, and so is a change between members and public.
--      A call with no member behind it (the nightly job that makes a series' nights, the service role) always passes.
--      What the database itself does to nights still works: private.series_changed copies a series' two settings onto
--      its nights, and only an admin of the business can edit a series; private.fill_series only inserts;
--      event_hand_on, account deletion and a cancel don't name either column, so the trigger doesn't run for them.
--      It runs after events_hidden_night_detached (triggers of one kind run by name). Neither changes the row, so the
--      order only decides which refusal is given when both would refuse.
--   2. private.team_place_end, the one spot where a team place ends (team_leave, team_remove, account deletion), also
--      deletes the person's series_regulars rows on that business's series that are hidden now, whenever they ticked.
--      One stays when they hold an invite to any night of that series, in the app or as an email guest who joined
--      through it: the same two tests as private.can_see_series. Open series, and other businesses' series, are left
--      alone. As in 20261211233538_team_invites.sql, plus that one delete.
-- A series' own two settings needed nothing: its update rule already takes only an admin of its business.
--
-- With today's front end: the event form always sends both values. An organizer who edits anything else sends them
-- unchanged (true where the column is empty) and still saves. One who changes "Who can see it" to or from "Only people
-- invited", or the email-link choice, is refused: nothing is saved, the form stays open with what they typed, and it
-- shows the app's ordinary "Something went wrong. Try again in a moment."
-- Leaving a team and taking someone off it answer as before.
-- Safe to run twice.

-- 1. Who changes the two settings ----------------------------------------------------------------------------------------
-- Security definer, so it finds the caller's place on the team whichever role saves the event.
create or replace function private.events_who_sees_admin_only() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if (old.visibility = 'hidden' or new.visibility = 'hidden')
     and (new.visibility is distinct from old.visibility
          or coalesce(new.email_guests, true) is distinct from coalesce(old.email_guests, true))
     and (select auth.uid()) is not null
     and not private.is_business_admin(old.business_id) then
    raise exception 'only an admin changes who sees a hidden event' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.events_who_sees_admin_only() from public, anon, authenticated;
create or replace trigger events_who_sees_admin_only before update of visibility, email_guests on public.events
  for each row execute function private.events_who_sees_admin_only();

-- 2. Ending a team place -------------------------------------------------------------------------------------------------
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
                    where n.series_id = es.id
                      and (exists (select 1 from public.profiles p join public.signups su on su.id = p.joined_signup
                                   where p.id = p_profile and su.guest_invite_id = gi.id)
                           or exists (select 1 from public.signup_doors d where d.member_id = p_profile and d.guest_invite_id = gi.id)));
  return true;
end $$;
revoke all on function private.team_place_end(uuid, uuid, text) from public, anon, authenticated;
