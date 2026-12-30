-- Staging's second seed, the alpha (review-fixes 25, 21 Dec 2026): about 30 pretend members, 4 businesses, 8 events,
-- RSVPs, invites to members and to email guests, 3 lists, connections, shares, team members and a board, each made
-- the way the app makes it: the same function, or the same insert under the same row rules, as the person who would
-- make it (a stranger on the join form, the member, the business's admin, the app admin). Every member comes in
-- through the join form, an admin's approval and the profile form, so each has consent rows; some tick the join
-- form's second box and some don't. Members who came by someone's card, share, event or invite link carry that door,
-- so "who brought whom in" is filled as it is in real life.
--
-- MADE BY `python3 tools/seed_build.py --write`; never edit this file by hand (tools/seed_check.py fails until it
-- equals the builder's output). Where SQL can't do what the app does (Supabase Auth's invite and sign-in, the app
-- admin's second factor, the work email's link), the builder copies the step from tools/rollback_tests/test_member.sql
-- word for word; each such step says so.
--
-- Run it on staging after supabase/seed/staging.sql (whose seed admin approves every sign-up here). It is too long
-- to type into one call: from the repo root,
--   python3 tools/staging_send.py <name>=supabase/seed/staging_alpha.sql
-- then send the wrapper `python3 tools/sql_send.py apply <name> supabase/seed/staging_alpha.sql` prints, with
-- execute_sql (not apply_migration: a seed is not a migration). The wrapper answers nothing: to see what exists,
-- send this file's last `select` (the counts) on its own afterwards.
-- It refuses on production (private.is_production()), and does nothing on a database that already has it.
-- It leaves the first seed's rows as they are. The join form takes 20 sign-ups a minute: the seed raises that for its
-- own run and puts back the value it found, in the same transaction; its 30 sign-ups still fill the next minute's
-- count, so wait a minute before the smoke test (which signs one up).
-- Addresses are on example.test, which takes no mail; off production the sending functions record every email to it as
-- skipped and send nothing, so the invites, thank-yous and reminders it queues go nowhere.
-- Ids are a1fa0000-0000-4000-8000-0000000000NN (NN the member's number), handles alpha_<first name>.
-- To start again from nothing: supabase/seed/staging_reset.sql.

create or replace function pg_temp.alpha_domain() returns text language sql immutable as $fn$ select 'example.test' $fn$;

create or replace function pg_temp.alpha_id(n int) returns uuid language sql immutable as $fn$
  select ('a1fa0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$fn$;

-- A stranger: the join form and an email guest's page are used signed out.
create or replace function pg_temp.alpha_as_anon() returns void language plpgsql as $fn$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
end $fn$;

-- SQL can't sign in. As tools/rollback_tests/test_member.sql does (step 4, copied by the builder): the claims a
-- member's first sign-in gives, then the signed-in role. The caller resets the role when the member is done.
create or replace function pg_temp.alpha_as(uid uuid) returns void language plpgsql as $fn$
declare em text := (select u.email from auth.users u where u.id = uid);
begin
  if em is null then raise exception 'alpha seed: no account %', uid; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'email', em, 'aal', 'aal1',
    'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
end $fn$;

-- SQL can't give the app admin's second factor. As test_member.sql does (step 2's claims, copied by the builder).
create or replace function pg_temp.alpha_as_admin(adm uuid) returns void language plpgsql as $fn$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
end $fn$;

-- Admin → Sign-ups, approve: test_member.sql's step 2, copied by the builder (the second factor forged, as above).
create or replace function pg_temp.alpha_approve(sid uuid, em text, p_admin uuid) returns void language plpgsql as $fn$
declare adm uuid := p_admin; done jsonb;
begin
  -- 2. an admin approves it
  if adm is null then
    select a.user_id into adm from private.admins a join public.profiles p on p.id = a.user_id
    join private.admin_kind_can c on c.kind = a.kind and c.can in ('signups', '*') order by a.user_id limit 1;
  end if;
  if adm is null then raise exception 'test_member: no admin with a profile to approve the sign-up'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  done := public.admin_signup_decide(array[sid], 'approve');
  reset role;
  if not done @> to_jsonb(array[sid]) then raise exception 'test_member: the approval changed nothing for %', em; end if;
end $fn$;

-- The welcome function's invite (Supabase Auth makes the sign-in account and emails it): SQL can't, so this is
-- test_member.sql's step 3, copied by the builder, with the member's fixed id.
create or replace function pg_temp.alpha_welcome(uid uuid, em text, sid uuid) returns void language plpgsql as $fn$
begin
  -- 3. the welcome function's invite makes the sign-in account
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em, now(), now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now());
  update public.signups set welcome_sent_at = now() where id = sid;
end $fn$;

-- The work email's confirmation link, opened from the inbox: only the email carries its token, so this is
-- test_member.sql's step 6, copied by the builder (the token read from the table), after the member's sign-in claims.
create or replace function pg_temp.alpha_work_link(uid uuid) returns void language plpgsql as $fn$
declare em text := (select u.email from auth.users u where u.id = uid); tok uuid; p_work_email boolean := true;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'email', em, 'aal', 'aal1',
    'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  -- 6. the work email's confirmation link, opened by the member (only where ticket 51's migration is)
  if p_work_email and to_regclass('public.work_email_messages') is not null then
    execute 'select m.token from public.work_email_messages m join public.work_email_requests r on r.id = m.request_id
             where r.profile_id = $1 and not m.held order by m.created_at desc limit 1' into tok using uid;
    set local role authenticated;
    if tok is null or (public.work_email_confirm(tok) ->> 'status') is distinct from 'confirmed' then
      raise exception 'test_member: the work email of % was not confirmed', em; end if;
    reset role;
  end if;
end $fn$;

-- One member, through every door a real one comes in by. p_doors is the browser's list of doors (docs/track.js:
-- k card code, t share tag, e event, g guest invite, i invite handle, each with its time `at`), oldest first.
create or replace function pg_temp.alpha_join(n int, p_first text, p_last text, p_city text, p_roles text,
  p_company text, p_hear_from boolean, p_find text, p_doors jsonb default '[]') returns uuid
language plpgsql as $fn$
declare
  uid uuid := pg_temp.alpha_id(n);
  em text := 'alpha.' || lower(p_first) || '@' || pg_temp.alpha_domain();
  hnd text := 'alpha_' || lower(p_first);
  sid uuid; latest jsonb; first_d jsonb := p_doors -> 0; inv text; q text;
begin
  -- the browser's first touch (docs/track.js): the latest card or event door, the first invite handle, the first page
  select x.d into latest from jsonb_array_elements(p_doors) with ordinality x(d, i) where x.d ? 'k' or x.d ? 'e' order by x.i desc limit 1;
  select x.d ->> 'i' into inv from jsonb_array_elements(p_doors) with ordinality x(d, i) where x.d ? 'i' order by x.i limit 1;
  select string_agg(k || '=' || (first_d ->> k), '&' order by o) into q
  from unnest(array['k', 't', 'e', 'g', 'i']) with ordinality u(k, o) where first_d ? k;

  -- 1. the join form, signed out (docs/join.js): the row it sends, box 1 ticked, box 2 as p_hear_from
  perform pg_temp.alpha_as_anon();
  insert into public.signups (first_name, last_name, email, city, linkedin, host_interest, share_interest, topics, consent,
    consent_text, hear_from, hear_from_text, invited_by, heard_about, invite_code, src_card_code, src_tag, src_event,
    src_wire_sender, src_wire_promo, first_source, first_landing, referrer, utm, language, src_invite, src_doors)
  values (p_first, p_last, em, p_city, null, null, null, '{}', true,
    'I agree to the terms and privacy policy, and I’m happy for Familiar Strangers to keep these details. I can ask to be removed at any time.',
    p_hear_from,
    'Send me event invites, news and promotions from Familiar Strangers.',
    'Invited by @' || inv, 'Invited by @' || inv, inv,
    (latest ->> 'k')::uuid, case when latest ? 'k' then latest ->> 't' end, (latest ->> 'e')::uuid, null, null,
    case when q is null then 'instagram' end, '/join.html' || coalesce('?' || q, ''), null, '{}', 'en-NZ',
    case when latest ? 'e' then (latest ->> 'g')::uuid end,
    case when jsonb_array_length(p_doors) > 0 then p_doors end);
  reset role;
  select s.id into sid from public.signups s where lower(s.email) = em;

  -- 2. an admin approves it; 3. the welcome function makes the sign-in account (both SQL can't do: see above)
  perform pg_temp.alpha_approve(sid, em, '5eed0000-0000-4000-8000-000000000001');
  perform pg_temp.alpha_welcome(uid, em, sid);

  -- 4. first sign-in, then the profile form's first save (docs/app/app.js): the profile, then the private details
  perform pg_temp.alpha_as(uid);
  insert into public.profiles (id, handle, first_name, last_name, aka, city, roles, company, linkedin, locale,
    avatar_path, find_level, find_by_handle, find_by_email, card_photo, auto_accept, onboard_started_at)
  values (uid, hnd, p_first, p_last, null, p_city, p_roles, p_company, null, 'en',
    null, p_find, true, false, false, false, null);
  insert into public.profile_private (id, channels, card_shows, birth_day, birth_month)
  values (uid, '{}', '{"email":false,"work_email":false,"channels":true}', null, null)
  on conflict (id) do update set channels = excluded.channels, card_shows = excluded.card_shows,
    birth_day = excluded.birth_day, birth_month = excluded.birth_month;
  reset role;
  return uid;
end $fn$;

-- A door the browser noted: its fields and the time it was opened.
create or replace function pg_temp.alpha_door(p jsonb, p_days_ago int) returns jsonb language sql stable as $fn$
  select p || jsonb_build_object('at', to_char((now() - make_interval(days => p_days_ago)) at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
$fn$;

do $alpha$
declare
  sam constant uuid := '5eed0000-0000-4000-8000-000000000001';
  t0 constant timestamptz := date_trunc('hour', now());
  brake int;
  m uuid[] := array_fill(null::uuid, array[30]);
  harbour uuid; kiln uuid; nightbus uuid; lantern uuid;
  e1 uuid; e2 uuid; e3 uuid; e4 uuid; e5 uuid; e6 uuid; e7 uuid; e8 uuid;
  card1 uuid; code1 uuid; card2w uuid; code2w uuid; code2 uuid; code3 uuid; code4 uuid; code1w uuid;
  passed jsonb; r jsonb; lst1 uuid; lst2 uuid; lst3 uuid; brd uuid; x uuid; i int;
  o_nina uuid; o_omar uuid; o_pita uuid; o_quinn uuid; g_nina uuid; g_omar uuid; g_pita uuid; g_quinn uuid;
begin
  if private.is_production() then
    raise exception 'This is production. The alpha seed only runs on a staging branch.';
  end if;
  if not exists (select 1 from public.profiles p join private.admins a on a.user_id = p.id where p.id = sam) then
    raise exception 'alpha seed: run supabase/seed/staging.sql first; its seed admin approves every sign-up here';
  end if;
  if exists (select 1 from auth.users u where u.id = pg_temp.alpha_id(1)) then
    raise notice 'alpha seed: already on this database, nothing done (supabase/seed/staging_reset.sql starts again)';
    return;
  end if;
  -- the join form's brake (20 a minute) would refuse the 21st sign-up: raised for this run, put back at the end
  select s.per_minute into brake from private.join_form_settings s where s.id;
  update private.join_form_settings set per_minute = 10000 where id;

  -- ---------- the first five: the website, no door ----------
  m[1] := pg_temp.alpha_join(1, 'Mara', 'Okafor', 'Auckland', 'Producer', 'Harbour Sound', true, 'anyone');
  m[2] := pg_temp.alpha_join(2, 'Jonah', 'Reyes', 'Wellington', 'Mix engineer', 'Kiln Studios', true, 'anyone');
  m[3] := pg_temp.alpha_join(3, 'Priya', 'Nair', 'Auckland', 'Label manager', 'Night Bus Records', true, 'exact');
  m[4] := pg_temp.alpha_join(4, 'Lev', 'Andersen', 'Christchurch', 'Venue booker', 'Lantern Hall', false, 'exact');
  m[5] := pg_temp.alpha_join(5, 'Ines', 'Duarte', 'Auckland', 'Songwriter', null, true, 'anyone');

  -- ---------- four businesses (docs/app/app.js, new business; the creator becomes its admin) ----------
  perform pg_temp.alpha_as(m[1]);
  insert into public.businesses (name, handle, created_by) values ('Harbour Sound', 'alpha_harbour_sound', m[1]);
  reset role;
  perform pg_temp.alpha_as(m[2]);
  insert into public.businesses (name, handle, created_by) values ('Kiln Studios', 'alpha_kiln_studios', m[2]);
  reset role;
  perform pg_temp.alpha_as(m[3]);
  insert into public.businesses (name, handle, created_by) values ('Night Bus Records', 'alpha_night_bus', m[3]);
  reset role;
  perform pg_temp.alpha_as(m[4]);
  insert into public.businesses (name, handle, created_by) values ('Lantern Hall', 'alpha_lantern_hall', m[4]);
  reset role;
  select b.id into harbour from public.businesses b where b.handle = 'alpha_harbour_sound';
  select b.id into kiln from public.businesses b where b.handle = 'alpha_kiln_studios';
  select b.id into nightbus from public.businesses b where b.handle = 'alpha_night_bus';
  select b.id into lantern from public.businesses b where b.handle = 'alpha_lantern_hall';
  -- the business's edit form
  perform pg_temp.alpha_as(m[1]);
  update public.businesses set city = 'Auckland', description = 'A small studio by the water.' where id = harbour;
  reset role;
  perform pg_temp.alpha_as(m[4]);
  update public.businesses set city = 'Christchurch', is_venue = true, address = '3 Example Lane',
    description = 'A room for 120, with a good piano.' where id = lantern;
  reset role;

  -- ---------- the owners' work emails, confirmed from the inbox ----------
  perform pg_temp.alpha_as(m[1]);
  r := public.work_email_add('mara@harbour-sound.' || pg_temp.alpha_domain(), harbour, 'Owner', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[1]);
  reset role;
  perform pg_temp.alpha_as(m[2]);
  r := public.work_email_add('jonah@kiln.' || pg_temp.alpha_domain(), kiln, 'Head engineer', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[2]);
  reset role;

  -- ---------- cards and shares: the codes are what each member's own card page shows them ----------
  select c.id, c.code into card1, code1 from public.cards c where c.profile_id = m[1] and c.kind = 'personal';
  select c.code into code1w from public.cards c where c.profile_id = m[1] and c.kind = 'work' and c.removed_at is null;
  select c.id, c.code into card2w, code2w from public.cards c where c.profile_id = m[2] and c.kind = 'work' and c.removed_at is null;
  select c.code into code2 from public.cards c where c.profile_id = m[2] and c.kind = 'personal';
  select c.code into code3 from public.cards c where c.profile_id = m[3] and c.kind = 'personal';
  select c.code into code4 from public.cards c where c.profile_id = m[4] and c.kind = 'personal';
  -- Mara lets contacts pass her card on (Settings), and sends her card; Jonah copies his work card's link
  perform pg_temp.alpha_as(m[1]);
  update public.profiles set pass_on = true where id = m[1];
  perform public.record_share(card1, 'send', 'alphamara01');
  reset role;
  perform pg_temp.alpha_as(m[2]);
  perform public.record_share(card2w, 'copy', 'alphajonah01');
  reset role;

  -- ---------- eight events (a business's admin, docs/app/app.js new event) ----------
  perform pg_temp.alpha_as(m[1]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id)
  values ('Harbour listening night', 'New mixes, played loud, with notes after.', t0 + interval '22 hours',
          t0 + interval '25 hours', 'Pacific/Auckland', 'Harbour Sound', '12 Example Wharf', 'Auckland', 60, 'public', '[]', m[1], harbour),
         ('Songwriters'' circle', 'Bring one song, half finished.', t0 + interval '6 days', t0 + interval '6 days 3 hours',
          'Pacific/Auckland', 'Harbour Sound', '12 Example Wharf', 'Auckland', 20, 'members', '[]', m[1], harbour),
         ('Winter mixer', 'Drinks and records.', t0 - interval '20 days', t0 - interval '20 days' + interval '4 hours',
          'Pacific/Auckland', 'Harbour Sound', '12 Example Wharf', 'Auckland', null, 'public', '[]', m[1], harbour);
  reset role;
  perform pg_temp.alpha_as(m[2]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id)
  values ('Open studio', 'See the room, hear the desk.', t0 + interval '9 days', t0 + interval '9 days 3 hours',
          'Pacific/Auckland', 'Kiln Studios', '40 Example Road', 'Wellington', 40, 'public', '[]', m[2], kiln),
         ('Mix clinic', 'Bring a mix that isn''t working.', t0 - interval '7 days', t0 - interval '7 days' + interval '2 hours',
          'Pacific/Auckland', 'Kiln Studios', '40 Example Road', 'Wellington', 12, 'members', '[]', m[2], kiln);
  reset role;
  perform pg_temp.alpha_as(m[3]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id)
  values ('Label showcase', 'Four acts, twenty minutes each.', t0 + interval '14 days', t0 + interval '14 days 4 hours',
          'Pacific/Auckland', 'The Example Room', '8 Example Street', 'Auckland', 150, 'public', '[]', m[3], nightbus),
         ('Release party', 'The first record, out at last.', t0 - interval '35 days', t0 - interval '35 days' + interval '5 hours',
          'Pacific/Auckland', 'The Example Room', '8 Example Street', 'Auckland', 150, 'public', '[]', m[3], nightbus);
  reset role;
  perform pg_temp.alpha_as(m[4]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id, venue_business_id)
  values ('Lantern sessions', 'Quiet sets, members only.', t0 + interval '3 days', t0 + interval '3 days 3 hours',
          'Pacific/Auckland', 'Lantern Hall', '3 Example Lane', 'Christchurch', 120, 'members', '[]', m[4], lantern, lantern);
  reset role;
  select e.id into e1 from public.events e where e.business_id = harbour and e.title = 'Harbour listening night';
  select e.id into e2 from public.events e where e.business_id = harbour and e.title = 'Songwriters'' circle';
  select e.id into e3 from public.events e where e.business_id = harbour and e.title = 'Winter mixer';
  select e.id into e4 from public.events e where e.business_id = kiln and e.title = 'Open studio';
  select e.id into e5 from public.events e where e.business_id = kiln and e.title = 'Mix clinic';
  select e.id into e6 from public.events e where e.business_id = nightbus and e.title = 'Label showcase';
  select e.id into e7 from public.events e where e.business_id = nightbus and e.title = 'Release party';
  select e.id into e8 from public.events e where e.business_id = lantern and e.title = 'Lantern sessions';

  -- ---------- people not on the app: Priya's contacts, invited to the showcase by email ----------
  perform pg_temp.alpha_as(m[3]);
  insert into public.offline_contacts (name, company, roles, email, links) values
    ('Nina Kowal', null, 'Singer', 'alpha.nina@' || pg_temp.alpha_domain(), '[]'),
    ('Omar Haddad', 'Haddad Films', 'Director', 'alpha.omar@' || pg_temp.alpha_domain(), '[]'),
    ('Pita Ngata', null, 'Drummer', 'alpha.pita@' || pg_temp.alpha_domain(), '[]'),
    ('Quinn Byrne', null, 'Photographer', 'alpha.quinn@' || pg_temp.alpha_domain(), '[]');
  reset role;
  select o.id into o_nina from public.offline_contacts o where o.owner = m[3] and o.name = 'Nina Kowal';
  select o.id into o_omar from public.offline_contacts o where o.owner = m[3] and o.name = 'Omar Haddad';
  select o.id into o_pita from public.offline_contacts o where o.owner = m[3] and o.name = 'Pita Ngata';
  select o.id into o_quinn from public.offline_contacts o where o.owner = m[3] and o.name = 'Quinn Byrne';
  perform pg_temp.alpha_as(m[3]);
  r := public.invite_people_to_event(p_event => e6, p_list => null, p_ids => array[o_nina, o_omar, o_pita, o_quinn],
    p_message => 'Come and hear what we''ve been working on.');
  reset role;
  if (r ->> 'guests')::int is distinct from 4 then raise exception 'alpha seed: guest invites made %, not 4', r; end if;
  -- the link in each guest's email carries its token; only the email has it, so it is read from the table
  select g.link_token into g_nina from public.guest_invites g where g.offline_id = o_nina and g.event_id = e6;
  select g.link_token into g_omar from public.guest_invites g where g.offline_id = o_omar and g.event_id = e6;
  select g.link_token into g_pita from public.guest_invites g where g.offline_id = o_pita and g.event_id = e6;
  select g.link_token into g_quinn from public.guest_invites g where g.offline_id = o_quinn and g.event_id = e6;
  -- Pita answers from the event page, signed out; Quinn only opens the link
  perform pg_temp.alpha_as_anon();
  perform public.invite_clicked(g_pita);
  perform public.guest_rsvp(g_pita, 'going');
  perform public.invite_clicked(g_quinn);
  reset role;

  -- ---------- members who came in through a door ----------
  -- Mara's card link (passed hand to hand): the sign-up connects them to her (signup_doors_connect)
  m[6] := pg_temp.alpha_join(6, 'Tama', 'Whaanga', 'Auckland', 'Studio assistant', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 12)));
  m[7] := pg_temp.alpha_join(7, 'Aroha', 'Tane', 'Auckland', 'Vocalist', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 11)));
  m[8] := pg_temp.alpha_join(8, 'Ben', 'Carter', 'Auckland', 'Guitarist', null, false, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 11)));
  m[9] := pg_temp.alpha_join(9, 'Chloe', 'Martin', 'Hamilton', 'Manager', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 10)));
  -- two doors: Mara's work card, then the listening night's page
  m[10] := pg_temp.alpha_join(10, 'Daniel', 'Kim', 'Auckland', 'Keys', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1w), 9), pg_temp.alpha_door(jsonb_build_object('e', e1), 2)));
  -- the link Mara sent (a share)
  m[11] := pg_temp.alpha_join(11, 'Eva', 'Lindqvist', 'Auckland', 'Composer', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1, 't', 'alphamara01'), 8)));
  m[12] := pg_temp.alpha_join(12, 'Finn', 'Doyle', 'Dunedin', 'Bassist', null, false, 'nobody',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1, 't', 'alphamara01'), 8)));
  -- Jonah's work card link (a share)
  m[13] := pg_temp.alpha_join(13, 'Grace', 'Liu', 'Wellington', 'Assistant engineer', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code2w, 't', 'alphajonah01'), 7)));
  -- Tama passes Mara's card on (member page, "show their card"): Hiro comes in by it, introduced by Tama
  perform pg_temp.alpha_as(m[6]);
  passed := public.pass_on_card(m[1]);
  if passed is null then raise exception 'alpha seed: Tama could not pass on Mara''s card'; end if;
  perform public.record_share((passed ->> 'card_id')::uuid, 'pass_send', 'alphapass01');
  reset role;
  m[14] := pg_temp.alpha_join(14, 'Hiro', 'Tanaka', 'Auckland', 'Cellist', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1, 't', 'alphapass01'), 6)));
  -- event pages
  m[15] := pg_temp.alpha_join(15, 'Isla', 'Brown', 'Auckland', 'Engineer', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e1), 5)));
  m[16] := pg_temp.alpha_join(16, 'Jack', 'Wilson', 'Wellington', 'Drummer', null, false, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e4), 5)));
  m[17] := pg_temp.alpha_join(17, 'Kiri', 'Parata', 'Auckland', 'DJ', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e6), 4)));
  -- personal invite links (?i=handle)
  m[18] := pg_temp.alpha_join(18, 'Leo', 'Rossi', 'Auckland', 'Trumpet', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('i', 'alpha_mara'), 4)));
  m[19] := pg_temp.alpha_join(19, 'Maya', 'Singh', 'Auckland', 'Publicist', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('i', 'alpha_priya'), 3)));
  -- email guests who then joined, from the link in their invite (event page with g=)
  m[20] := pg_temp.alpha_join(20, 'Nina', 'Kowal', 'Auckland', 'Singer', null, false, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e6, 'g', g_nina), 2)));
  m[21] := pg_temp.alpha_join(21, 'Omar', 'Haddad', 'Auckland', 'Director', 'Haddad Films', true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e6, 'g', g_omar), 2)));
  -- Lev's card, at the venue
  m[22] := pg_temp.alpha_join(22, 'Rua', 'Tipene', 'Christchurch', 'Sound tech', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code4), 2)));
  m[23] := pg_temp.alpha_join(23, 'Sione', 'Fifita', 'Christchurch', 'Vocalist', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code4), 1)));
  -- the website again, no door
  m[24] := pg_temp.alpha_join(24, 'Tess', 'Moore', 'Auckland', 'Sync agent', null, false, 'exact');
  m[25] := pg_temp.alpha_join(25, 'Uma', 'Patel', 'Wellington', 'Lawyer', null, true, 'exact');
  m[26] := pg_temp.alpha_join(26, 'Vik', 'Sharma', 'Auckland', 'Producer', null, true, 'anyone');
  m[27] := pg_temp.alpha_join(27, 'Wren', 'Hughes', 'Auckland', 'Writer', null, true, 'exact');
  m[28] := pg_temp.alpha_join(28, 'Xavier', 'Ruiz', 'Christchurch', 'Promoter', null, false, 'exact');
  m[29] := pg_temp.alpha_join(29, 'Yara', 'Costa', 'Auckland', 'Designer', null, true, 'anyone');
  m[30] := pg_temp.alpha_join(30, 'Zane', 'Fox', 'Wellington', 'Guitarist', null, true, 'nobody');

  -- ---------- connections ----------
  -- scans (the card's QR code, docs/app/card.js): Ines scans Jonah; Tess scans Priya; Uma scans Mara's work card;
  -- Mara and Priya, and Lev and Mara, met in person. Each scan asks, and the card's owner accepts
  perform pg_temp.alpha_as(m[5]);  r := public.ask_by_card('alpha_jonah', code2, null, null);  reset role;
  perform pg_temp.alpha_as(m[2]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[24]);  r := public.ask_by_card('alpha_priya', code3, null, null);  reset role;
  perform pg_temp.alpha_as(m[3]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[25]);  r := public.ask_by_card('alpha_mara', code1w, null, null);  reset role;
  perform pg_temp.alpha_as(m[1]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[3]);  r := public.ask_by_card('alpha_mara', code1, null, null);  reset role;
  perform pg_temp.alpha_as(m[1]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[4]);  r := public.ask_by_card('alpha_mara', code1, null, null);  reset role;
  perform pg_temp.alpha_as(m[1]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  -- requests, then the other one accepts (member page, Connect; Requests, Accept)
  foreach i in array array[2, 26, 27] loop
    perform pg_temp.alpha_as(m[i]);
    r := public.connect_request(m[case when i = 27 then 3 else 1 end], 'Good to meet you.', 'app');
    reset role;
    perform pg_temp.alpha_as(m[case when i = 27 then 3 else 1 end]);
    r := public.connection_accept((r ->> 'connection_id')::uuid);
    reset role;
  end loop;
  perform pg_temp.alpha_as(m[3]);
  r := public.connect_request(m[2], null, 'app');
  reset role;
  perform pg_temp.alpha_as(m[2]);
  r := public.connection_accept((r ->> 'connection_id')::uuid);
  reset role;
  -- one still waiting: Xavier asked Jonah, who hasn't answered
  perform pg_temp.alpha_as(m[28]);
  r := public.connect_request(m[2], 'Saw your open studio post.', 'directory');
  reset role;
  -- and a scan still waiting: Jonah shows his code on his phone, and Zane scans it
  select k.id into x from public.cards k where k.code = code2;
  perform pg_temp.alpha_as(m[2]);
  perform public.record_share(x, 'show', 'alphashow01');
  reset role;
  perform pg_temp.alpha_as(m[30]);
  r := public.ask_by_card('alpha_jonah', code2, null, 'alphashow01');
  reset role;
  if r ->> 'state' <> 'sent' then raise exception 'alpha seed: Zane scans Jonah: %', r; end if;

  -- ---------- team members, with confirmed work emails ----------
  -- the business's admin invites (Team, Invite), the member accepts (in-app notice), then adds their work email at the
  -- business and confirms it from the inbox
  perform pg_temp.alpha_as(m[1]);  r := public.team_invite(harbour, m[6], 'Studio assistant');  reset role;
  if r ->> 'status' <> 'invited' then raise exception 'alpha seed: team invite to Tama: %', r; end if;
  perform pg_temp.alpha_as(m[6]);  r := public.team_invite_answer((r ->> 'id')::uuid, true);  reset role;
  perform pg_temp.alpha_as(m[6]);
  r := public.work_email_add('tama@harbour-sound.' || pg_temp.alpha_domain(), harbour, 'Studio assistant', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[6]);
  reset role;
  perform pg_temp.alpha_as(m[2]);  r := public.team_invite(kiln, m[13], 'Assistant engineer');  reset role;
  if r ->> 'status' <> 'invited' then raise exception 'alpha seed: team invite to Grace: %', r; end if;
  perform pg_temp.alpha_as(m[13]);  r := public.team_invite_answer((r ->> 'id')::uuid, true);  reset role;
  perform pg_temp.alpha_as(m[13]);
  r := public.work_email_add('grace@kiln.' || pg_temp.alpha_domain(), kiln, 'Assistant engineer', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[13]);
  reset role;
  -- an invite still open: Priya asks Maya to join Night Bus's team
  perform pg_temp.alpha_as(m[3]);  r := public.team_invite(nightbus, m[19], 'Press');  reset role;

  -- ---------- RSVPs (the event page): members going, some maybe, some to past nights ----------
  foreach i in array array[1, 6, 7, 8, 10, 11, 14, 15, 18, 25, 26] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility)
    values (e1, m[i], case when i in (8, 26) then 'maybe' else 'going' end, case when i = 8 then 'anonymous' else 'public' end);
    reset role;
  end loop;
  foreach i in array array[1, 6, 7, 11, 5] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e2, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[1, 3, 6, 9, 12] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e3, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[2, 5, 13, 16, 30] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e4, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[2, 13, 16] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e5, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[3, 17, 19, 20, 21, 24, 29] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility)
    values (e6, m[i], case when i = 29 then 'not_going' else 'going' end, 'public');
    reset role;
  end loop;
  foreach i in array array[3, 1, 19] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e7, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[4, 22, 23, 28] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e8, m[i], 'going', 'public');
    reset role;
  end loop;

  -- ---------- three lists ----------
  -- Mara's own list of her connections; the Harbour Sound list of its guests; Priya's own list
  perform pg_temp.alpha_as(m[1]);
  lst1 := public.list_save(null, 'Studio regulars', null);
  perform public.list_add(lst1, array[m[6], m[7], m[8], m[9], m[11], m[14], m[26]]);
  lst2 := public.list_save(null, 'Listening night crowd', harbour);
  perform public.list_add(lst2, array[m[6], m[7], m[10], m[15], m[18], m[25]]);
  reset role;
  perform pg_temp.alpha_as(m[3]);
  lst3 := public.list_save(null, 'Label friends', null);
  perform public.list_add(lst3, array[m[1], m[2], m[24], m[27], o_pita, o_quinn]);
  reset role;

  -- ---------- invites to members ----------
  -- Mara invites her list to the songwriters' circle; Jonah invites his connections to the open studio
  perform pg_temp.alpha_as(m[1]);
  r := public.invite_people_to_event(p_event => e2, p_list => lst1, p_ids => null, p_message => 'A small one this time.');
  reset role;
  perform pg_temp.alpha_as(m[2]);
  r := public.invite_people_to_event(p_event => e4, p_list => null, p_ids => array[m[1], m[3], m[5]], p_message => null);
  reset role;

  -- ---------- a board (the app admin makes it; members ask to join or are invited; posts) ----------
  perform pg_temp.alpha_as_admin(sam);
  brd := public.board_create('Alpha sync briefs', 'Briefs, questions and who has the rights to what.', true, 'public',
    array['sync', 'briefs']);
  reset role;
  foreach i in array array[1, 3, 5, 6] loop
    perform pg_temp.alpha_as(m[i]);
    perform public.board_request_join(brd, 'Keen to see the briefs.');
    reset role;
  end loop;
  -- the moderator's list of requests (read here as the owner), each approved
  for x in select q.id from public.board_requests q where q.board_id = brd and q.decided_at is null order by q.created_at loop
    perform pg_temp.alpha_as_admin(sam);
    perform public.board_decide(x, true);
    reset role;
  end loop;
  -- posts: a brief, a discussion, a job
  perform pg_temp.alpha_as(m[1]);
  x := public.board_post_create(brd, 'brief', 'Warm piano piece for a café ad', 'Thirty seconds, no vocals.',
    jsonb_build_object('deadline', 'Friday', 'budget', 'Small'));
  reset role;
  perform pg_temp.alpha_as(m[3]);
  x := public.board_post_create(brd, 'discussion', 'Who clears samples here?', 'Asking for a friend.', '{}');
  reset role;
  perform pg_temp.alpha_as_admin(sam);
  x := public.board_post_create(brd, 'job', 'Studio runner, two days a week', 'Paid, Auckland.', '{}');
  reset role;

  update private.join_form_settings set per_minute = brake where id;
  perform set_config('request.jwt.claims', '{}', true);
end $alpha$;

select (select count(*) from public.profiles p where p.id::text like 'a1fa0000-%') as alpha_members,
       (select count(*) from public.businesses b where b.handle like 'alpha\_%') as alpha_businesses,
       (select count(*) from public.events e join public.businesses b on b.id = e.business_id where b.handle like 'alpha\_%') as alpha_events,
       (select count(*) from public.signup_doors d join public.signups s on s.id = d.signup_id where s.email like 'alpha.%') as alpha_doors;
