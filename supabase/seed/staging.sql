-- Seed data for the staging branch (6 Dec 2026). A branch starts with the schema and no rows. The smoke test needs
-- only the seed admin: a member with a profile, a handle and a card, in private.admins (so it can approve sign-ups);
-- it makes its own people. The rest here (Ana, a work face, a business, a list, a connection, an event) is for
-- looking around. The second seed, supabase/seed/staging_alpha.sql, runs after this one.
-- Run it on staging with execute_sql (as the database owner). Safe to run again: fixed ids, on conflict do nothing.
-- Never on production: it stops when private.is_production() says so. It no longer looks at the accounts: staging
-- may hold one that isn't on example.test (a sign-in probe), and the file stopped there (review-fixes 25).
-- To start staging again from nothing: supabase/seed/staging_reset.sql, then this file, then the alpha seed.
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
-- Nobody can sign in as Sam or Ana: their addresses are on example.test, which takes no mail, so no sign-in code
-- reaches anyone; only a link made with staging's secret key does (tools/photo_probe.py). Other accounts on staging (a sign-in probe, members on a real test domain) are not this file's.
-- It also makes the scratch loader's helper functions (see supabase/seed/staging_helper.sql and tools/staging_send.py).

do $seed$
declare
  admin uuid := '5eed0000-0000-4000-8000-000000000001';   -- Sam Seed: app admin, admin of Seed Records
  member uuid := '5eed0000-0000-4000-8000-000000000002';  -- Ana Test: an ordinary member
  biz uuid := '5eed0000-0000-4000-8000-000000000101';
  face uuid := '5eed0000-0000-4000-8000-000000000111';
  lst uuid := '5eed0000-0000-4000-8000-000000000201';
  ev uuid := '5eed0000-0000-4000-8000-000000000301';
begin
  if private.is_production() then
    raise exception 'This is production. The staging seed only runs on a staging branch.';
  end if;

  -- the four blanks: Supabase's sign-in answers 500 for an account that has null there (tools/photo_probe.py signs in as them)
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', admin, 'authenticated', 'authenticated', 'seed-admin@example.test', now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', ''),
         ('00000000-0000-0000-0000-000000000000', member, 'authenticated', 'authenticated', 'seed-member@example.test', now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '')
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

  -- A business list with Ana in it.
  insert into public.lists (id, business_id, name, created_by) values (lst, biz, 'Seed listeners', admin) on conflict (id) do nothing;
  insert into public.list_members (list_id, profile_id, added_by) values (lst, member, admin) on conflict do nothing;

  -- A public event a month out, with a street address (the public page must hide it).
  insert into public.events (id, host_id, business_id, title, description, starts_at, ends_at, timezone, city, venue, address, visibility)
  values (ev, admin, biz, 'Seed night', 'A made-up event for testing on staging.', date_trunc('hour', now()) + interval '30 days',
          date_trunc('hour', now()) + interval '30 days 3 hours', 'Pacific/Auckland', 'Auckland', 'The Test Room', '1 Example Street', 'public')
  on conflict (id) do nothing;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, member, 'going', 'public') on conflict do nothing;
end $seed$;

-- The scratch loader (ticket 54): the same text as supabase/seed/staging_helper.sql, which can also be sent alone.
-- Staging only: the scratch loader's three functions (ticket 54, 15 Dec 2026; the parse, 20 Dec, working-notes 06).
-- Made by `python3 tools/staging_send.py --helper-sql`; tools/staging_send_check.py checks this file and the staging
-- seed hold that text word for word. Never in supabase/migrations/, which reach production.
-- zz_scratch_put stores one piece of text in zz_scratch.blocks (making the table with the text of
-- `sql_send.py setup` when it is missing) and refuses a piece that is already there. zz_scratch_check reports each
-- name's pieces, characters and md5. zz_scratch_parse has Postgres parse one do block's body: it makes a throwaway
-- plpgsql function with that body (Postgres checks its syntax as it is made, with check_function_bodies on), never
-- calls it, and always rolls it back; it returns null, or Postgres's message. So the helper stores text and has
-- Postgres parse it; it still never runs it: running stays with `sql_send.py run` through execute_sql. Only
-- service_role (staging's secret key) may call them. Safe to run again.
-- The guard asks one question, private.is_production(), as each function does. It no longer looks at the accounts:
-- staging may hold one that is not a seed account (a sign-in probe), and the file stopped there (working-notes 18).
do $guard$ begin
  if private.is_production() then
    raise exception 'This is production. The scratch loader is for staging only.';
  end if;
end $guard$;

create or replace function public.zz_scratch_put(p_name text, p_n integer, p_body text) returns integer
language plpgsql security definer set search_path = '' as $f$
begin
  if private.is_production() then
    raise exception 'zz_scratch_put: this is production; the scratch loader is for staging only';
  end if;
  if p_name is null or p_name !~ '^[A-Za-z0-9_]+$' or p_n is null or p_n < 1 or p_body is null then
    raise exception 'zz_scratch_put: a name is letters, digits and _ only, pieces count from 1, and a piece has text';
  end if;
  if to_regclass('zz_scratch.blocks') is null then
    create schema if not exists zz_scratch;
    revoke all on schema zz_scratch from public, anon, authenticated;
    create table if not exists zz_scratch.blocks(name text not null, n integer not null, body text not null, primary key (name, n));
    revoke all on zz_scratch.blocks from public, anon, authenticated;
  end if;
  if exists (select 1 from zz_scratch.blocks b where b.name = p_name and b.n = p_n) then
    raise exception 'zz_scratch_put: % piece % is already loaded; load again under a new name', p_name, p_n;
  end if;
  insert into zz_scratch.blocks(name, n, body) values (p_name, p_n, p_body);
  return length(p_body);
end $f$;

create or replace function public.zz_scratch_check(p_names text[])
returns table(block text, pieces bigint, chars bigint, md5sum text)
language plpgsql stable security definer set search_path = '' as $f$
begin
  if private.is_production() then
    raise exception 'zz_scratch_check: this is production; the scratch loader is for staging only';
  end if;
  if to_regclass('zz_scratch.blocks') is null then
    return;
  end if;
  return query
    select b.name, count(*), sum(length(b.body))::bigint, pg_catalog.md5(string_agg(b.body, '' order by b.n))
    from zz_scratch.blocks b where b.name = any(p_names) group by b.name order by b.name;
end $f$;

create or replace function public.zz_scratch_parse(p_body text) returns text
language plpgsql security definer set search_path = '' set check_function_bodies = on as $f$
declare
  made boolean := false;
  msg text;
begin
  if private.is_production() then
    raise exception 'zz_scratch_parse: this is production; the scratch loader is for staging only';
  end if;
  if p_body is null then
    raise exception 'zz_scratch_parse: a body has text';
  end if;
  -- the body goes in as a quoted literal (%L), never as a statement; the function made is never called, and the
  -- raise at the end of this sub-block rolls it back every time
  begin
    execute pg_catalog.format('create function pg_temp.zz_scratch_parse_probe() returns void language plpgsql as %L', p_body);
    made := true;
    raise exception 'zz_scratch_parse: parsed; rolled back';
  exception when others then
    if not made then
      msg := sqlerrm;
    end if;
  end;
  return msg;
end $f$;

revoke all on function public.zz_scratch_put(text, integer, text) from public, anon, authenticated;
revoke all on function public.zz_scratch_check(text[]) from public, anon, authenticated;
revoke all on function public.zz_scratch_parse(text) from public, anon, authenticated;
grant execute on function public.zz_scratch_put(text, integer, text) to service_role;
grant execute on function public.zz_scratch_check(text[]) to service_role;
grant execute on function public.zz_scratch_parse(text) to service_role;
notify pgrst, 'reload schema';

select (select count(*) from public.profiles where id::text like '5eed%') as profiles,
       (select count(*) from public.cards where profile_id::text like '5eed%') as cards,
       (select count(*) from public.business_members where business_id = '5eed0000-0000-4000-8000-000000000101') as business_admins;
