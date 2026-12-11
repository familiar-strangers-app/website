-- Seed data for the staging branch (6 Dec 2026). A branch starts with the schema and no rows, and the
-- smoke test needs a member with a card, a work face, a business, a group, a connection and an event.
-- Run it on staging with execute_sql (as the database owner). Safe to run again: fixed ids, on conflict do nothing.
-- Never on production: it stops if production's address is set or if any account isn't on example.test.
--
-- Making a new staging branch from the files (since 12 Dec): run supabase/migrations/ in order (baseline_signups,
-- baseline, then the rest), do the steps in supabase/BY_HAND.md that a test project needs, then this seed. No
-- placeholder account is needed; that was only for replaying production's history, as below.
--
-- The older way, replaying production's history: the migration admin_screen (3 Dec) makes Tim's account an admin by its id, so
-- a replay on an empty branch stops there. Before (or after a failed) replay, add a placeholder with that id
-- on the branch, then rebase it:
--   insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
--   values ('00000000-0000-0000-0000-000000000000', 'd213d6df-e263-4d50-ab71-2fd0d4f0eceb', 'authenticated', 'authenticated',
--           'owner-placeholder@example.test', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());
-- The earliest history row, baseline_signups, covers the signups table that was made by hand on 1 Dec.
--
-- Smoke test on staging, signed in as the seed admin:
--   python3 tools/smoke.py 5eed0000-0000-4000-8000-000000000001 | python3 tools/smoke_compact.py
-- Nobody can sign in as these people: the addresses are on example.test, which takes no mail.

do $seed$
declare
  admin uuid := '5eed0000-0000-4000-8000-000000000001';   -- Sam Seed: app admin, admin of Seed Records
  member uuid := '5eed0000-0000-4000-8000-000000000002';  -- Ana Test: an ordinary member
  biz uuid := '5eed0000-0000-4000-8000-000000000101';
  face uuid := '5eed0000-0000-4000-8000-000000000111';
  grp uuid := '5eed0000-0000-4000-8000-000000000201';
  ev uuid := '5eed0000-0000-4000-8000-000000000301';
begin
  -- Real accounts never use example.test, so any other address means this isn't staging.
  if private.is_production() or exists (select 1 from auth.users where email not like '%@example.test') then
    raise exception 'This is production. The staging seed only runs on a staging branch.';
  end if;

  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', admin, 'authenticated', 'authenticated', 'seed-admin@example.test', now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now()),
         ('00000000-0000-0000-0000-000000000000', member, 'authenticated', 'authenticated', 'seed-member@example.test', now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now())
  on conflict (id) do nothing;

  insert into public.profiles (id, handle, first_name, last_name, city, roles, company, locale, searchable)
  values (admin, 'seed_admin', 'Sam', 'Seed', 'Auckland', 'Producer', 'Seed Records', 'en', true),
         (member, 'seed_member', 'Ana', 'Test', 'Auckland', 'Songwriter', null, 'en', true)
  on conflict (id) do nothing;   -- each gets a personal card from the cards_for_profile trigger

  insert into private.admins (user_id) values (admin) on conflict do nothing;

  -- The business (its creator becomes its admin through businesses_after_insert).
  insert into public.businesses (id, name, handle, description, city, created_by)
  values (biz, 'Seed Records', 'seed_records', 'A made-up label for testing on staging.', 'Auckland', admin)
  on conflict (id) do nothing;

  -- Sam's work face at Seed Records (a work card comes from cards_for_work_email).
  insert into public.work_emails (id, profile_id, email, business_id, title, position)
  values (face, admin, 'sam@seed-records.example.test', biz, 'A&R', 0)
  on conflict (id) do nothing;

  -- Connected, through a scan.
  insert into public.connections (requester, addressee, status, source, accepted_at)
  select member, admin, 'accepted', 'scan', now()
  where not exists (select 1 from public.connections where requester in (admin, member) and addressee in (admin, member));

  -- A business group with Ana in it.
  insert into public.groups (id, business_id, name, created_by) values (grp, biz, 'Seed listeners', admin) on conflict (id) do nothing;
  insert into public.group_members (group_id, profile_id, added_by) values (grp, member, admin) on conflict do nothing;

  -- A public event a month out, with a street address (the public page must hide it).
  insert into public.events (id, host_id, business_id, title, description, starts_at, ends_at, timezone, city, venue, address, visibility)
  values (ev, admin, biz, 'Seed night', 'A made-up event for testing on staging.', date_trunc('hour', now()) + interval '30 days',
          date_trunc('hour', now()) + interval '30 days 3 hours', 'Pacific/Auckland', 'Auckland', 'The Test Room', '1 Example Street', 'public')
  on conflict (id) do nothing;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, member, 'going', 'public') on conflict do nothing;
end $seed$;

select (select count(*) from public.profiles where id::text like '5eed%') as profiles,
       (select count(*) from public.cards where profile_id::text like '5eed%') as cards,
       (select count(*) from public.business_members where business_id = '5eed0000-0000-4000-8000-000000000101') as business_admins;
