-- Nobody deletes an event, a series or a business through the API (ticket 30, the simple version; review report NP 1,
-- events and businesses). Builds on 20261212200000_former_member.sql (27), 20261213000128_deletion_works.sql (28) and
-- 20261213000129_contacts_no_longer_on_app.sql (29).
--
-- Before this, members had a table-wide DELETE on events, event_series and businesses, with the rules "organizers
-- delete event", "business admins end series" and "admins delete business". The app has no button for any of them,
-- but the API's DELETE took every guest's RSVP, "met at", invites and guest invites with it (their foreign keys
-- cascade), and a business's delete took its events too. So the door is closed instead of building a "removed" state:
--
--   1. anon and authenticated lose DELETE on the three tables, and the three delete rules go. An event or a night is
--      called off by cancelling it (unchanged), and a series by its end date (unchanged). So an event or a business is
--      never deleted by a member: guests keep their history, and a business's handle is never freed for another.
--      Deleting one outright is a step by hand for the database owner (supabase/BY_HAND.md), only if the law required it.
--   2. What still deletes works as before. A series edit clears the future nights nobody RSVPed to in
--      private.series_changed, a security-definer trigger function owned by the database owner, so it deletes as its
--      owner and never needed the member's DELETE right. It now also keeps a night with a guest's or member's invite
--      (below), so an email guest's answer isn't wiped by an edit. Account deletion (27, 28) deletes no
--      event, series or business (it hands them on or cancels them).
--   3. A business whose only admin deletes their account goes to the office account (the one profile with
--      backoffice = true), inside the deletion, at the end of prepare_account_delete: after ticket 28 has cancelled its
--      upcoming events, which stay cancelled; the office, as its admin, may bring them back (Tim, 12 Dec). With no
--      office account, or more than one, nothing is handed over and the deletion still goes ahead. backoffice_refuse
--      lets that one insert through. my_delete_check says whether the office takes it ('office'), for Settings' words.
--
-- The front end in main before this ships never deletes an event, series or business, and ignores the new 'office' key
-- in my_delete_check, so it works the same with this applied. Safe to run twice.

-- ---------- 1. no delete through the API ----------
-- Table-wide grants (information_schema.role_table_grants, 12 Dec): authenticated had DELETE on all three; anon none.
-- baseline: drops policy public.events.organizers delete event
-- baseline: drops policy public.event_series.business admins end series
-- baseline: drops policy public.businesses.admins delete business
revoke delete on public.events, public.event_series, public.businesses from anon, authenticated;
drop policy if exists "organizers delete event" on public.events;
drop policy if exists "business admins end series" on public.event_series;
drop policy if exists "admins delete business" on public.businesses;

-- A series edit clears only the future nights nobody has a record of. It kept nights with an RSVP; it now also keeps
-- nights with a guest's emailed invite (whose answer is in guest_invites.rsvp) or a member's invite, which a delete
-- would take with it. A kept night is moved to the new time like the rest (fill_series makes no second night on its
-- date). Patched in place (series_changed as 20261212060607_event_rights.sql makes it).
do $patch$
declare d text := pg_get_functiondef('private.series_changed()'::regprocedure);
  anchor text := 'and not exists (select 1 from rsvps r where r.event_id = e.id);';
begin
  if position('guest_invites' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'series_changed: its delete was not found once'; end if;
    d := replace(d, anchor, 'and not exists (select 1 from rsvps r where r.event_id = e.id)
      -- ticket 30: nor a night with a guest''s invite or a member''s invite
      and not exists (select 1 from guest_invites gi where gi.event_id = e.id)
      and not exists (select 1 from event_invites ei where ei.event_id = e.id);');
    execute d;
  end if;
end $patch$;

-- ---------- 2. a sole admin's business goes to the office account ----------
-- The office account is the one profile with backoffice = true (admin_lockdown_1.sql). It becomes admin of each
-- business the deleting member is the only admin of. Runs inside the deletion, after ticket 28 has handed on or
-- cancelled their events, so those events stay cancelled.
create or replace function private.office_takes_businesses(p_uid uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_office uuid; r record;
begin
  if (select count(*) from public.profiles p where p.backoffice and p.deleted_at is null) <> 1 then
    raise warning 'office_takes_businesses: not exactly one office account, nothing handed over for %', p_uid;
    return;
  end if;
  select p.id into v_office from public.profiles p where p.backoffice and p.deleted_at is null;
  if v_office = p_uid then return; end if;
  for r in select m.business_id from public.business_members m
           where m.profile_id = p_uid and m.role = 'admin' order by m.business_id loop
    perform private.team_lock(r.business_id);
    continue when exists (select 1 from public.business_members o where o.business_id = r.business_id and o.role = 'admin' and o.profile_id <> p_uid);
    perform set_config('fs.office_takes', r.business_id::text, true);
    insert into public.business_members (business_id, profile_id, role) values (r.business_id, v_office, 'admin')
    on conflict (business_id, profile_id) do update set role = 'admin';
    perform set_config('fs.office_takes', '', true);
  end loop;
end $$;
revoke all on function private.office_takes_businesses(uuid) from public, anon, authenticated;

-- Called at the end of prepare_account_delete (ticket 28's function, patched in place after its last statement).
do $patch$
declare d text := pg_get_functiondef('public.prepare_account_delete(uuid)'::regprocedure);
  anchor text := 'and (e.host_id = p_uid or e.series_id in (select s.id from public.event_series s where s.host_id = p_uid));';
begin
  if position('private.office_takes_businesses' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'prepare_account_delete: its last statement was not found once'; end if;
    d := replace(d, anchor, anchor || '
  -- ticket 30: a business whose only admin this is goes to the office account; its events stay cancelled
  perform private.office_takes_businesses(p_uid);');
    execute d;
  end if;
end $patch$;

-- Nobody teams up with the office account (admin_lockdown_1.sql), except that one hand-over.
-- As in 20261207023022_admin_lockdown_1.sql, plus the first check.
create or replace function private.backoffice_refuse() returns trigger
language plpgsql security definer set search_path = '' as $$
declare a uuid; b uuid;
begin
  if tg_table_name = 'business_members' then
    if coalesce(current_setting('fs.office_takes', true), '') = new.business_id::text then
      return new;   -- a sole admin's business going to the office (ticket 30)
    end if;
  end if;
  case tg_table_name
    when 'connections' then a := new.requester; b := new.addressee;
    when 'person_follows' then a := new.follower; b := new.followed;
    when 'introductions' then a := new.person_a; b := new.person_b;
    else a := new.profile_id;   -- business_members, group_members, board_members, event_invites
  end case;
  if private.is_backoffice(a) or private.is_backoffice(b) then
    raise exception 'not with the Familiar Strangers office account' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.backoffice_refuse() from public, anon, authenticated;

-- Settings' delete screen: as in 20261204011453_account_settings.sql, plus 'office' (true when a sole admin's
-- business would go to the office account).
create or replace function public.my_delete_check()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'only_admin', coalesce((select jsonb_agg(jsonb_build_object('name', b.name, 'handle', b.handle)) from public.business_members m join public.businesses b on b.id = m.business_id
                   where m.profile_id = (select auth.uid()) and m.role = 'admin'
                     and not exists (select 1 from public.business_members o where o.business_id = m.business_id and o.role = 'admin' and o.profile_id <> m.profile_id)), '[]'::jsonb),
    'events_lost', (select count(*) from public.events e where e.host_id = (select auth.uid()) and e.starts_at > now()
                     and not exists (select 1 from public.business_members o where o.business_id = e.business_id and o.role = 'admin' and o.profile_id <> e.host_id)),
    'office', (select count(*) = 1 from public.profiles p where p.backoffice and p.deleted_at is null))
$$;
revoke all on function public.my_delete_check() from public, anon;
grant execute on function public.my_delete_check() to authenticated;
