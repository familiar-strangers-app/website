-- Checks for the old_answers_closed migration (new look, ticket 78b): nobody reads or writes the four old answers on
-- profiles (about, interests, host_interest, share_interest) through the API, and everything else about a profile works.
-- The cast: Sam and Ana, connected; Kim, a stranger to both; Leo, connected to Sam, who deletes his account; Nia, who
-- signs up, is approved and saves her first profile here, with the columns the app sends.
-- Holds on a database that already has the migration. Nothing here is kept.
-- declare: sam uuid; ana uuid; kim uuid; leo uuid; nia uuid := gen_random_uuid(); adm uuid; cl_sam text; cl_ana text; cl_kim text; cl_nia text; em_nia text := 'zz78.nia@example.test'; r record; v record; x jsonb; k jsonb; code uuid; hnd text; txt text; w text; app_cols text := 'id,handle,first_name,last_name,city,roles,company,linkedin,locale,auto_accept,searchable,find_level,find_by_handle,find_by_email,aka,avatar_path,card_photo,pass_on,deleting_at,created_at,updated_at';

  perform set_config('request.jwt.claims', '{}', true);
  -- One statement as someone (cl null is a stranger). res: 'denied' when a grant is missing (a row rule's refusal has the
  -- same code and another message, so it isn't counted as one), else the rows it touched, else the error. keep false
  -- undoes what it did.
  create or replace function pg_temp.zz78_do(cl text, q text, keep boolean, out res text) language plpgsql as $zz$
  declare n int;
  begin
    begin
      perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
      if cl is null then set local role anon; else set local role authenticated; end if;
      execute q;
      get diagnostics n = row_count;
      res := n::text;
      if not keep then raise exception 'zz78 undo'; end if;
    exception when others then
      if sqlerrm = 'zz78 undo' then null;
      elsif sqlstate = '42501' and sqlerrm = 'permission denied for table profiles' then res := 'denied';
      else res := sqlstate || ' ' || sqlerrm; end if;
    end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
  end $zz$;

  sam := pg_temp.test_member('zz78.sam', 'Sam', 'Zzold');
  ana := pg_temp.test_member('zz78.ana', 'Ana', 'Zzold');
  kim := pg_temp.test_member('zz78.kim', 'Kim', 'Zzold');
  leo := pg_temp.test_member('zz78.leo', 'Leo', 'Zzold');
  cl_sam := json_build_object('sub', sam, 'role', 'authenticated')::text;
  cl_ana := json_build_object('sub', ana, 'role', 'authenticated')::text;
  cl_kim := json_build_object('sub', kim, 'role', 'authenticated')::text;
  cl_nia := json_build_object('sub', nia, 'role', 'authenticated', 'email', em_nia, 'aal', 'aal1',
    'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))::text;
  insert into public.connections (requester, addressee, status, source, accepted_at) values
    (ana, sam, 'accepted', 'app', now()), (leo, sam, 'accepted', 'app', now());
  -- both rows hold something in all four, put there by the table's owner
  update public.profiles set about = '{"good_at": "Zz78"}', interests = '{zz78}', host_interest = 'yes', share_interest = 'paid' where id in (sam, leo);
  select jsonb_build_array(p.about, p.interests, p.host_interest, p.share_interest) into k from public.profiles p where p.id = sam;

  -- Nia: the join form signed out, an admin's yes, the sign-in made. No profile yet
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    insert into public.signups (first_name, last_name, email, city, consent, consent_text) values ('Nia', 'Zzold', em_nia, 'Lima', true, 'Yes');
    reset role;
    select id into sid from public.signups where email = em_nia;
    select a.user_id into adm from private.admins a join public.profiles p on p.id = a.user_id
    join private.admin_kind_can c on c.kind = a.kind and c.can in ('signups', '*') order by a.user_id limit 1;
    perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
      'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
    set local role authenticated;
    x := to_jsonb(public.admin_signup_decide(array[sid], 'approve'));
    reset role; perform set_config('request.jwt.claims', '{}', true);
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', nia, 'authenticated', 'authenticated', em_nia, now(), now(),
            '{"provider":"email","providers":["email"]}', '{}', now(), now());
    update public.signups set welcome_sent_at = now() where id = sid;
    if (select approved from public.signups where id = sid) then ok := ok + 1; else problems := problems || ('Nia was not approved: ' || coalesce(x::text, 'nothing')); end if;
  exception when others then reset role; perform set_config('request.jwt.claims', '{}', true); problems := problems || ('Nia''s sign-up: ' || sqlerrm); end;

  -- 1. each of the four, named one at a time
  for r in select * from (values ('about', '{"good_at": "Zz78 taken"}'), ('interests', '{zz78taken}'), ('host_interest', 'no'), ('share_interest', 'busy')) q(col, val) loop
    -- read: named, and only filtered on, by Sam, Ana, Kim and a stranger
    for v in select * from (values ('Sam', cl_sam), ('Ana', cl_ana), ('Kim', cl_kim), ('a stranger', null)) q(who, cl) loop
      foreach w in array array[format('select %I from public.profiles where id = %L', r.col, sam),
                               format('select id from public.profiles where id = %L and %I is not null', sam, r.col)] loop
        txt := pg_temp.zz78_do(v.cl, w, false);
        if txt = 'denied' then ok := ok + 1; else problems := problems || format('%s: %s answered %s', v.who, w, txt); end if;
      end loop;
    end loop;
    -- change: Sam's own row, alone and beside a column Sam may change; and a stranger
    foreach w in array array[format('update public.profiles set %I = %L where id = %L', r.col, r.val, sam),
                             format('update public.profiles set city = ''Lima'', %I = %L where id = %L', r.col, r.val, sam)] loop
      txt := pg_temp.zz78_do(cl_sam, w, false);
      if txt = 'denied' then ok := ok + 1; else problems := problems || format('Sam: %s answered %s', w, txt); end if;
      txt := pg_temp.zz78_do(null, w, false);
      if txt = 'denied' then ok := ok + 1; else problems := problems || format('a stranger: %s answered %s', w, txt); end if;
    end loop;
    -- insert: Sam, who has a row; Nia, approved and with none yet, whose insert is refused for this column only; a stranger
    for v in select * from (values ('Sam', cl_sam, sam), ('Nia', cl_nia, nia), ('a stranger', null, nia)) q(who, cl, id) loop
      txt := pg_temp.zz78_do(v.cl, format('insert into public.profiles (id, handle, first_name, last_name, locale, %I) values (%L, %L, ''Zz'', ''Zzold'', ''en'', %L)',
        r.col, v.id, 'zz78_' || substr(md5(random()::text), 1, 8), r.val), false);
      if txt = 'denied' then ok := ok + 1; else problems := problems || format('%s: an insert naming %s answered %s', v.who, r.col, txt); end if;
    end loop;
    -- and no grant of any of the three kinds, on a role or on everyone
    if not exists (select 1 from unnest(array['anon', 'authenticated']) a(rl), unnest(array['SELECT', 'INSERT', 'UPDATE']) p(op)
                   where has_column_privilege(a.rl, 'public.profiles', r.col, p.op))
    then ok := ok + 1; else problems := problems || (r.col || ' still has a grant'); end if;
  end loop;
  if (select jsonb_build_array(p.about, p.interests, p.host_interest, p.share_interest) from public.profiles p where p.id = sam) = k
  then ok := ok + 1; else problems := problems || 'what Sam''s row holds in the four changed'::text; end if;

  -- 2. the app's read of a profile, with its exact columns (PROFILE_COLS in docs/app/app.js)
  for v in select * from (values ('Sam''s own', cl_sam, sam, '1'), ('Ana''s own', cl_ana, ana, '1'), ('Kim''s own', cl_kim, kim, '1'),
                                 ('Ana, Sam''s', cl_ana, sam, '1'), ('Kim, Sam''s', cl_kim, sam, '0'), ('Nia''s, before there is one', cl_nia, nia, '0')) q(who, cl, id, want) loop
    txt := pg_temp.zz78_do(v.cl, format('select %s from public.profiles where id = %L', app_cols, v.id), false);
    if txt = v.want then ok := ok + 1; else problems := problems || format('the app''s read, %s: %s, not %s', v.who, txt, v.want); end if;
  end loop;

  -- 3. Sam's ordinary saves: the profile form, then the switches Settings and the language menu send
  foreach w in array array[
    $q$handle = handle, first_name = 'Sam', last_name = 'Zzold', aka = 'Zz78aka', city = 'Lima', roles = 'Zz78 role', company = 'Zz78 Co', linkedin = 'https://linkedin.example.test/zz78', locale = 'en', avatar_path = null$q$,
    $q$auto_accept = false, card_photo = true$q$, $q$pass_on = false$q$, $q$find_level = 'exact', find_by_handle = true, find_by_email = false$q$, $q$locale = 'ja'$q$] loop
    txt := pg_temp.zz78_do(cl_sam, format('update public.profiles set %s where id = %L', w, sam), true);
    if txt = '1' then ok := ok + 1; else problems := problems || format('Sam''s save (%s): %s', w, txt); end if;
  end loop;
  if exists (select 1 from public.profiles p where p.id = sam and p.aka = 'Zz78aka' and p.roles = 'Zz78 role' and p.company = 'Zz78 Co' and p.card_photo and p.locale = 'ja'
             and jsonb_build_array(p.about, p.interests, p.host_interest, p.share_interest) = k)
  then ok := ok + 1; else problems := problems || 'Sam''s saves were not kept, or changed one of the four'::text; end if;

  -- 4. Nia, approved: what the join form knew, then the first profile, with the columns the app sends, read back
  begin
    perform set_config('request.jwt.claims', cl_nia, true); set local role authenticated;
    x := public.my_signup();
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if x ->> 'first_name' = 'Nia' then ok := ok + 1; else problems := problems || 'my_signup gave Nia nothing'::text; end if;
  exception when others then reset role; perform set_config('request.jwt.claims', '{}', true); problems := problems || ('my_signup: ' || sqlerrm); end;
  txt := pg_temp.zz78_do(cl_nia, format('insert into public.profiles (id, handle, first_name, last_name, aka, city, roles, company, linkedin, locale, avatar_path,
      find_level, find_by_handle, find_by_email, card_photo, auto_accept, onboard_started_at)
    values (%L, %L, ''Nia'', ''Zzold'', null, ''Lima'', ''Producer'', null, null, ''en'', null, ''exact'', true, false, false, false, now())',
    nia, 'zz78_nia_' || substr(md5(random()::text), 1, 6)), true);
  if txt = '1' then ok := ok + 1; else problems := problems || ('Nia''s first profile: ' || txt); end if;
  txt := pg_temp.zz78_do(cl_nia, format('select %s from public.profiles where id = %L', app_cols, nia), false);
  if txt = '1' then ok := ok + 1; else problems := problems || ('Nia reads the new profile: ' || txt); end if;
  if exists (select 1 from public.profiles p where p.id = nia and p.joined_signup = sid and p.about = '{}' and p.interests = '{}' and p.host_interest is null and p.share_interest is null)
  then ok := ok + 1; else problems := problems || 'Nia''s row is missing, has no sign-up, or holds something in the four'::text; end if;

  -- 5. Sam's card link, for a stranger, for Ana and for Kim
  begin
    select c.code, p.handle into code, hnd from public.cards c join public.profiles p on p.id = c.profile_id where p.id = sam and c.kind = 'personal';
    for v in select * from (values ('a stranger', null), ('Ana', cl_ana), ('Kim', cl_kim)) q(who, cl) loop
      perform set_config('request.jwt.claims', coalesce(v.cl, '{"role":"anon"}'), true);
      if v.cl is null then set local role anon; else set local role authenticated; end if;
      x := public.open_card(hnd, code, null, null);
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if x ->> 'first_name' = 'Sam' and not x ?| array['about', 'interests', 'host_interest', 'share_interest'] then ok := ok + 1;
      else problems := problems || format('Sam''s card link, for %s: %s', v.who, coalesce(x::text, 'nothing')); end if;
    end loop;
  exception when others then reset role; perform set_config('request.jwt.claims', '{}', true); problems := problems || ('the card link: ' || sqlerrm); end;

  -- 6. Leo leaves: the row stays as a former member's (private.make_former_member), with the four emptied
  begin
    delete from auth.users where id = leo;
    if exists (select 1 from public.profiles p where p.id = leo and p.deleted_at is not null and p.first_name = '' and p.about = '{}' and p.interests = '{}'
               and p.host_interest is null and p.share_interest is null)
    then ok := ok + 1; else problems := problems || 'Leo left, and the row is gone or still holds something'::text; end if;
  exception when others then problems := problems || ('Leo leaving: ' || sqlerrm); end;
