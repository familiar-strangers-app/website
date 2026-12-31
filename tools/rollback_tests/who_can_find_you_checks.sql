-- Checks for 20261213110403_who_can_find_you.sql (ticket 32, review report B 3): who can find you, the three levels.
-- People, all made by pg_temp.test_member before the migration (so the fill-in finds them as old rows):
--   Ann: search on ("Anyone on the app").      Eve: search off (lands on "Only people who know my handle or email").
--   Nob: search off, then picks "Nobody".       Con: search off, connected to Val.
--   Val: the member asking (search off).        Hos: hosts a members-only night Eve RSVPs to (not shown), and runs a
--   business Eve is on the team of.             Nell: a sign-in with no profile. And a stranger.
-- Val, as a member, lists and filters public.profiles: only Ann, Con and herself come back, whatever she asks
-- (by id, by handle, by "not searchable"). Names still show through member_names; the exact @handle follows the
-- choice, and an exact email the switch (new-look 104 part 2); the directory and search list only Ann (and, in search, Val's own connection); card links still open.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: gon uuid; cl_gon text; ann uuid; eve uuid; nob uuid; con uuid; val uuid; hos uuid; nl uuid; bz uuid; ev uuid; ecode uuid; n int; j jsonb; txt text; hnd_e text; hnd_n text; hnd_a text; cl_val text; cl_eve text; cl_hos text; cl_n text; em_n text;
-- before:
  ann := pg_temp.test_member('zz32.ann', 'Annfy', 'Zzfind', p_searchable => true);
  eve := pg_temp.test_member('zz32.eve', 'Evefy', 'Zzfind');
  nob := pg_temp.test_member('zz32.nob', 'Nobfy', 'Zzfind');
  con := pg_temp.test_member('zz32.con', 'Confy', 'Zzfind');
  val := pg_temp.test_member('zz32.val', 'Valfy', 'Zzfind');
  hos := pg_temp.test_member('zz32.hos', 'Hosfy', 'Zzfind', p_business => 'Zz32 Hosco');
  gon := pg_temp.test_member('zz32.gon', 'Gonfy', 'Zzfind');
-- end before
-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  select handle into hnd_e from public.profiles where id = eve;
  select handle into hnd_n from public.profiles where id = nob;
  select handle into hnd_a from public.profiles where id = ann;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (val, con, 'accepted', 'app', now());
  bz := (select id from public.businesses where created_by = hos);
  insert into public.business_members (business_id, profile_id, role) values (bz, eve, 'team') on conflict do nothing;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (hos, bz, 'Zz32 members night', now() + interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima', 'members') returning id into ev;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, eve, 'going', 'anonymous');
  select c.code into ecode from public.cards c where c.profile_id = eve and c.kind = 'personal' limit 1;
  em_n := 'zz32.nell.' || substr(md5(random()::text), 1, 6) || '@example.test';
  nl := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', nl, 'authenticated', 'authenticated', em_n, now(), '{}', '{}', now(), now());
  cl_val := json_build_object('sub', val, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_hos := json_build_object('sub', hos, 'role', 'authenticated')::text;
  cl_n := json_build_object('sub', nl, 'role', 'authenticated', 'email', em_n)::text;

  -- 1. the columns, their grants, the helper, the rule
  begin
    select count(*) into n from information_schema.column_privileges
    where table_schema = 'public' and table_name = 'profiles' and grantee = 'authenticated'
      and column_name in ('find_level', 'find_by_handle', 'find_by_email') and privilege_type in ('SELECT', 'INSERT', 'UPDATE');
    if n = 9 then ok := ok + 1; else problems := problems || format('the three columns have %s of 9 grants (select, insert, update)', n); end if;
    select count(*) into n from information_schema.column_privileges
    where table_schema = 'public' and table_name = 'profiles' and grantee = 'anon' and column_name in ('find_level', 'find_by_handle', 'find_by_email');
    if n = 0 then ok := ok + 1; else problems := problems || 'strangers have grants on the find columns'::text; end if;
    if exists (select 1 from pg_proc where oid = to_regprocedure('private.profile_view(uuid,uuid)') and prosecdef and provolatile = 's'
               and array_to_string(proconfig, ',') like 'search_path=%')
       and not has_function_privilege('anon', to_regprocedure('private.profile_view(uuid,uuid)'), 'execute')
       and not has_function_privilege('anon', to_regprocedure('public.member_names(uuid[])'), 'execute')
    then ok := ok + 1; else problems := problems || 'profile_view or member_names missing, not security definer, or callable by strangers'::text; end if;
    if (select qual from pg_policies where schemaname = 'public' and tablename = 'profiles' and cmd = 'SELECT' and policyname = 'members read profiles') like '%profile_view%'
       and (select count(*) from pg_policies where schemaname = 'public' and tablename = 'profiles' and cmd in ('SELECT', 'ALL')) = 1
    then ok := ok + 1; else problems := problems || 'the profiles read rule doesn''t ask profile_view, or another read rule exists'::text; end if;
  exception when others then problems := problems || ('setup checks failed: ' || sqlerrm); end;

  -- 2. old rows filled in; searchable and the level in step everywhere
  begin
    execute 'select count(*) from public.profiles where find_level is null or find_by_handle is null or find_by_email is null' into n;
    if n = 0 then ok := ok + 1; else problems := problems || format('%s profiles with no level or ticks', n); end if;
    execute 'select count(*) from public.profiles where searchable is distinct from (find_level = ''anyone'')' into n;
    if n = 0 then ok := ok + 1; else problems := problems || format('%s profiles where searchable and the level disagree', n); end if;
    execute 'select count(*) from public.profiles where (backoffice or deleted_at is not null) and find_level <> ''nobody''' into n;
    if n = 0 then ok := ok + 1; else problems := problems || format('%s office or former-member rows not on nobody', n); end if;
    execute 'select find_level from public.profiles where id = $1' into txt using ann;
    if txt = 'anyone' then ok := ok + 1; else problems := problems || ('search on moved to ' || coalesce(txt, 'null')); end if;
    execute 'select find_level || find_by_handle::text || find_by_email::text from public.profiles where id = $1' into txt using eve;
    if txt = 'exacttruefalse' then ok := ok + 1; else problems := problems || ('search off moved to ' || coalesce(txt, 'null')); end if;
  exception when others then problems := problems || ('levels not filled: ' || sqlerrm); end;

  -- 3. members change their level; the old switch moves it too
  begin
    perform set_config('request.jwt.claims', cl_eve, true);
    set local role authenticated;
    execute 'update public.profiles set find_by_handle = false where id = $1' using eve;
    update public.profiles set searchable = true where id = eve;     -- the old app's switch, on
    execute 'select find_level from public.profiles where id = $1' into txt using eve;
    if txt = 'anyone' then ok := ok + 1; else problems := problems || ('the old switch on gave ' || coalesce(txt, 'null')); end if;
    update public.profiles set searchable = false where id = eve;    -- and off: back to exact, found by the handle (new-look 104 part 2)
    execute 'select find_level || find_by_handle::text from public.profiles where id = $1' into txt using eve;
    if txt = 'exacttrue' then ok := ok + 1; else problems := problems || ('the old switch off gave ' || coalesce(txt, 'null')); end if;
    execute 'update public.profiles set find_level = ''anyone'' where id = $1' using eve;
    if (select searchable from public.profiles where id = eve) then ok := ok + 1; else problems := problems || 'anyone didn''t turn searchable on'::text; end if;
    execute 'update public.profiles set find_level = ''exact'', find_by_handle = true where id = $1' using eve;
    if not (select searchable from public.profiles where id = eve) then ok := ok + 1; else problems := problems || 'exact left searchable on'::text; end if;
    begin
      execute 'update public.profiles set find_level = ''everyone'' where id = $1' using eve;
      problems := problems || 'a made-up level was saved'::text;
    exception when check_violation then ok := ok + 1; end;
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', nob, 'role', 'authenticated')::text, true);
    set local role authenticated;
    execute 'update public.profiles set find_level = ''nobody'' where id = $1' using nob;
    reset role;
  exception when others then reset role; problems := problems || ('changing the level failed: ' || sqlerrm); end;
  update public.profiles set find_by_email = true where id = con;   -- looked up by email below

  -- 4. a member lists and filters: only the listed, the connected and herself
  begin
    perform set_config('request.jwt.claims', cl_val, true);
    set local role authenticated;
    select count(*) into n from public.profiles where id in (ann, eve, nob, con, val);
    if n = 3 then ok := ok + 1; else problems := problems || format('member: listed %s of the 5 (want Ann, Con and herself)', n); end if;
    select count(*) into n from public.profiles where id in (eve, nob);
    if n = 0 then ok := ok + 1; else problems := problems || format('member: asked for the unlisted by id and got %s', n); end if;
    select count(*) into n from public.profiles where handle in (hnd_e, hnd_n) or handle ilike 'zz32%';
    if n = 3 then ok := ok + 1; else problems := problems || format('member: filtering by handle turned up %s (want 3)', n); end if;
    select count(*) into n from public.profiles where not searchable and id not in (val, con);
    if n = 0 then ok := ok + 1; else problems := problems || format('member: listed %s members who aren''t findable', n); end if;
    select count(*) into n from public.profiles where last_name = 'Zzfind' and id not in (ann, con, val);
    if n = 0 then ok := ok + 1; else problems := problems || format('member: filtering by name turned up %s unlisted', n); end if;
    -- names still show where people chose to appear
    select count(*) into n from public.member_names(array[eve, nob]) m where m.first_name in ('Evefy', 'Nobfy');
    if n = 2 then ok := ok + 1; else problems := problems || format('member: member_names gave %s of 2 names', n); end if;
    select count(*) into n from public.member_names(array(select gen_random_uuid() from generate_series(1, 201)) || eve);
    if n = 0 then ok := ok + 1; else problems := problems || 'member_names took more than 200 ids'::text; end if;
    -- the exact @handle: Eve (the middle choice) yes, name and picture only; Nob (nobody) as for no such handle; Ann in full
    select count(*), max(f.city) into n, txt from public.find_member('@' || hnd_e) f where f.id = eve and f.matched = 'handle';
    if n = 1 and txt is null then ok := ok + 1; else problems := problems || format('exact handle of an unlisted member: %s rows, city %s', n, coalesce(txt, '-')); end if;
    select count(*) into n from public.find_member(hnd_n) f;
    if n = 0 then ok := ok + 1; else problems := problems || 'exact handle found someone on nobody'::text; end if;
    select count(*) into n from public.find_member(hnd_a) f where f.id = ann and f.city = 'Lima';
    if n = 1 then ok := ok + 1; else problems := problems || 'exact handle of a listed member: not found in full'::text; end if;
    select count(*) into n from public.find_member('zz32.eve@example.test');
    if n = 0 then ok := ok + 1; else problems := problems || 'exact email turned up an unlisted member'::text; end if;
    select count(*) into n from public.find_member('zz32.con@example.test') f where f.id = con;
    if n = 1 then ok := ok + 1; else problems := problems || 'exact email of a connection: not found'::text; end if;
    -- the directory and search: only Ann (and Val's own connection, in search)
    j := public.directory_table('Zzfind');
    if j::text like '%' || ann || '%' and j::text not like '%' || eve || '%' and j::text not like '%' || nob || '%' and j::text not like '%' || con || '%'
    then ok := ok + 1; else problems := problems || 'directory: not exactly Ann'::text; end if;
    j := public.search_v2('Zzfind', 'people');
    if j::text like '%' || ann || '%' and j::text like '%' || con || '%' and j::text not like '%' || eve || '%' and j::text not like '%' || nob || '%'
    then ok := ok + 1; else problems := problems || 'search: not Ann and Con only'::text; end if;
    -- a card link opens for a member who can't read the row
    j := public.open_card('anything', ecode, null, null);
    if j is not null then ok := ok + 1; else problems := problems || 'member: an unlisted member''s card link failed'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('member reads failed: ' || sqlerrm); end;

  -- 5. after connecting, Val sees Eve in full; Eve always reads her own row
  begin
    perform set_config('request.jwt.claims', '{}', true);
    insert into public.connections (requester, addressee, status, source, accepted_at) values (eve, val, 'accepted', 'app', now());
    perform set_config('request.jwt.claims', cl_val, true);
    set local role authenticated;
    select count(*) into n from public.profiles where id = eve;
    if n = 1 then ok := ok + 1; else problems := problems || 'member: can''t read someone she''s connected to'::text; end if;
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', nob, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into n from public.profiles where id = nob;
    if n = 1 then ok := ok + 1; else problems := problems || 'a member on nobody can''t read her own row'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('connected reads failed: ' || sqlerrm); end;

  -- 6. the host sees a guest for check-in, and the business sees its team, by name
  begin
    perform set_config('request.jwt.claims', cl_hos, true);
    set local role authenticated;
    select count(*) into n from public.rsvps r where r.event_id = ev and r.profile_id = eve;
    if n = 1 then ok := ok + 1; else problems := problems || 'host: can''t see an unlisted guest'::text; end if;
    select count(*) into n from public.business_members bm join public.member_names(array[eve]) m on m.id = bm.profile_id where bm.business_id = bz;
    if n = 1 then ok := ok + 1; else problems := problems || 'business admin: can''t name an unlisted teammate'::text; end if;
    select count(*) into n from public.profiles where id = eve;
    if n = 0 then ok := ok + 1; else problems := problems || 'host: reads an unlisted guest''s full profile'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('host and team failed: ' || sqlerrm); end;

  -- 7. can't: a sign-in with no profile, and a stranger
  begin
    perform set_config('request.jwt.claims', cl_n, true);
    set local role authenticated;
    select count(*) into n from public.profiles where id in (ann, eve, nob);
    if n = 0 then ok := ok + 1; else problems := problems || format('no profile: read %s profiles', n); end if;
    select count(*) into n from public.member_names(array[ann, eve]);
    if n = 0 then ok := ok + 1; else problems := problems || 'no profile: member_names gave names'::text; end if;
    select count(*) into n from public.find_member(hnd_e);
    if n = 0 then ok := ok + 1; else problems := problems || 'no profile: find_member found someone'::text; end if;
    j := public.open_card('anything', ecode, null, null);
    if j is not null then ok := ok + 1; else problems := problems || 'no profile: a card link failed'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('no-profile checks failed: ' || sqlerrm); end;
  -- a former member: his sign-in is deleted, but his token is still valid until it runs out
  begin
    perform set_config('request.jwt.claims', '{}', true);
    delete from auth.users where id = gon;
    cl_gon := json_build_object('sub', gon, 'role', 'authenticated')::text;
    perform set_config('request.jwt.claims', cl_gon, true);
    set local role authenticated;
    select count(*) into n from public.profiles where id in (ann, con, val);
    if n = 0 then ok := ok + 1; else problems := problems || format('former member''s token: read %s full profiles', n); end if;
    select count(*) into n from public.member_names(array[ann, eve]);
    if n = 0 then ok := ok + 1; else problems := problems || 'former member''s token: member_names gave names'::text; end if;
    select count(*) into n from public.find_member(hnd_a);
    if n = 0 then ok := ok + 1; else problems := problems || 'former member''s token: find_member found someone'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('former-member checks failed: ' || sqlerrm); end;
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    begin
      select count(*) into n from public.profiles where id in (ann, eve);
      if n = 0 then ok := ok + 1; else problems := problems || 'stranger: read profiles'::text; end if;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin
      select count(*) into n from public.member_names(array[ann, eve]);
      problems := problems || 'stranger: member_names answered'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    j := public.open_card('anything', ecode, null, null);
    if j is not null then ok := ok + 1; else problems := problems || 'stranger: a card link failed'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('stranger checks failed: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
