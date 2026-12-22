-- Hidden events, ticket 05: a series can be hidden. It takes the same two settings as an event, every night it makes
-- takes them from it, one invite to any night stands for the whole series, and its regulars see every night.
-- Spec: vault App/Tickets/hidden-events/spec.md, "A hidden series", "Who reads a hidden event".
--
-- What changes
--   1. event_series.visibility allows 'hidden' (only people invited), and event_series gets email_guests, meaning what
--      it means on events: null or true, an email link is enough; false, in the app only. Who may save either is who
--      may save the series: an admin of its business. A series always has a business, so it needs no check for that.
--   2. The nights take both settings where they took visibility: private.fill_series on every night it makes,
--      private.series_changed on every future night that isn't detached. Past nights and detached nights keep what they
--      have, when a series is hidden and when it is opened up. Patched in place, one column each.
--   3. private.can_see_series is decided from the series' own visibility, no longer from its nights. Not hidden: any
--      member, as before. Hidden: an admin or team member of its business; a regular; anyone invited to any night of
--      it, in the app or as an email guest who joined through their invite (the same tests as the series arm of
--      private.can_see_event). Going to one night, or organizing one, gives that night and not the series. The series
--      read rule, series_regular_count and "become a regular" ask it, as before.
--   4. The members' read rule on event_series lets an admin of the business read the row from the row itself. The app
--      inserts and asks for the id back, and the helper can't find a row still being inserted. The helper says yes to
--      the same admins, so nobody gains sight of anything.
-- Nothing else needed a change: private.can_see_event, the day-before reminder and the trigger
-- events_hidden_night_detached (20261222031033_hidden_event_settings.sql) already know a hidden series. No message goes
-- out when a night is made.
--
-- With today's front end: no series is hidden, so every member reads, counts and joins every series as before. Its
-- form saves members or public and sends no email_guests, and refuses hidden together with "Repeats".
-- Safe to run twice.

-- 1. The level and the setting ------------------------------------------------------------------------------------------
alter table public.event_series add column if not exists email_guests boolean;
alter table public.event_series drop constraint if exists event_series_visibility_check;
alter table public.event_series add constraint event_series_visibility_check
  check (visibility = any (array['members'::text, 'public'::text, 'hidden'::text]));
grant select (email_guests), insert (email_guests), update (email_guests) on public.event_series to authenticated;

-- 2. The nights take both settings ----------------------------------------------------------------------------------------
do $patch$
declare d text; r record;
begin
  d := pg_get_functiondef('private.fill_series(uuid)'::regprocedure);
  if position('email_guests' in d) = 0 then
    for r in select * from (values (' links, visibility, capacity,', ' links, visibility, email_guests, capacity,'),
        (' s.links, s.visibility, s.capacity,', ' s.links, s.visibility, s.email_guests, s.capacity,')) v(was, now_) loop
      if (length(d) - length(replace(d, r.was, ''))) / length(r.was) <> 1 then
        raise exception 'fill_series: "%" was not found once', r.was;
      end if;
      d := replace(d, r.was, r.now_);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('private.series_changed()'::regprocedure);
  if position('email_guests' in d) = 0 then
    if (length(d) - length(replace(d, ' visibility = new.visibility,', ''))) / length(' visibility = new.visibility,') <> 1 then
      raise exception 'series_changed: its visibility was not found once';
    end if;
    execute replace(d, ' visibility = new.visibility,', ' visibility = new.visibility, email_guests = new.email_guests,');
  end if;
end $patch$;

-- 3. Who reads a series ----------------------------------------------------------------------------------------------------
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
      -- an email guest of any night of it who joined through their invite
      or exists (select 1 from public.guest_invites gi join joined j on j.gid = gi.id join public.events n on n.id = gi.event_id
                 where n.series_id = es.id))
    from public.event_series es cross join me where es.id = s), false);
$$;
revoke all on function private.can_see_series(uuid) from public, anon;
grant execute on function private.can_see_series(uuid) to authenticated;   -- the read rule runs as the member

-- 4. The members' read rule: an admin of the business is decided from the row, so insert … returning works ------------------
alter policy "members read series" on public.event_series
  using ((select private.is_member()) and (private.is_business_admin(business_id) or private.can_see_series(id)));
