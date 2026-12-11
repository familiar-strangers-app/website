-- Checks for linkedin_web_links.sql (ticket 03). A test member saves their LinkedIn the way the profile form does
-- (an update of their own row, signed in): web addresses go in, anything else is refused. Everything rolls back.
-- declare: m uuid; v text; good text[] := array['https://www.linkedin.com/in/zzlw', 'http://zzlw.example', 'HTTPS://ZZLW.EXAMPLE/x']; bad text[] := array['javascript:alert(1)', 'JaVaScRiPt:alert(1)', ' javascript:alert(1)', 'java' || chr(9) || 'script:x', 'data:text/html,<b>x</b>', 'vbscript:x', 'mailto:zzlw@example.test', 'linkedin.com/in/zzlw', 'https:zzlw.example', '//zzlw.example'];
  m := gen_random_uuid();
  perform set_config('request.jwt.claims', '{}', true);
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', m, 'authenticated', 'authenticated', 'zzlw.m@example.test', now(), '{}', '{}', now(), now());
  insert into public.profiles (id, handle, first_name, last_name, locale) values (m, 'zzlw_' || substr(replace(m::text, '-', ''), 1, 10), 'Lin', 'Zzlwqa', 'en');
  -- 1. The rule is there, on profiles.linkedin, and valid when no old row breaks it.
  if exists (select 1 from pg_constraint where conname = 'profiles_linkedin_web' and conrelid = 'public.profiles'::regclass
             and (convalidated or exists (select 1 from public.profiles where linkedin !~* '^https?://')))
  then ok := ok + 1; else problems := problems || 'profiles_linkedin_web missing (or not valid with no bad rows)'::text; end if;
  -- 2. Signed in as the member, as the profile form saves
  perform set_config('request.jwt.claims', json_build_object('sub', m, 'role', 'authenticated')::text, true);
  set local role authenticated;
  foreach v in array good loop
    begin update public.profiles set linkedin = v where id = m; ok := ok + 1;
    exception when others then problems := problems || ('web address refused: ' || v || ' (' || sqlerrm || ')'); end;
  end loop;
  begin update public.profiles set linkedin = null where id = m; ok := ok + 1;
  exception when others then problems := problems || ('clearing LinkedIn refused: ' || sqlerrm); end;
  foreach v in array bad loop
    begin update public.profiles set linkedin = v where id = m; problems := problems || ('non-web address saved: ' || v);
    exception when check_violation then ok := ok + 1; end;
  end loop;
  -- 3. Other profile saves (LinkedIn untouched) still work
  begin update public.profiles set city = 'Zzlw City' where id = m; ok := ok + 1;
  exception when others then problems := problems || ('ordinary profile save refused: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- 4. The length rule still holds alongside
  begin update public.profiles set linkedin = 'https://' || repeat('x', 300) where id = m; problems := problems || '301-character LinkedIn saved'::text;
  exception when check_violation then ok := ok + 1; end;
