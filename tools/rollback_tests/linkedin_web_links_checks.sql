-- Checks for 20261212000001_linkedin_web_links.sql (ticket 03). Old rows first: sign-ups as the join form saved them before (bare
-- links, host:port, spaces, blanks, and two the fix-up can't repair) and a profile with a mailto: link. After the
-- migration: bare links fixed up, the left-overs untouched, no rule on either table, and those rows still change
-- (approve, profile save). Then the left-overs are cleared by hand and the migration runs again: both rules there and
-- validated. A test member saves their LinkedIn the way the profile form does (web addresses go in, anything else is
-- refused), and a stranger joins the way the join form posts. Everything rolls back.
-- before:
  -- Old rows (the rules taken off first if they're already there)
  alter table public.signups drop constraint if exists signups_linkedin_web;
  alter table public.profiles drop constraint if exists profiles_linkedin_web;
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, linkedin)
  select 'Old', 'Zzlwqa', 'zzlw.old' || o.k || '@example.test', 'Zzlw City', true, 'zzlw consent', o.l
  from (values (1, 'linkedin.com/in/zzlwold'), (2, '  //zzlw.example/x '), (3, '   '), (4, ' https://zzlw.example/t '),
               (5, 'HTTP://zzlw.example/u'), (6, 'mailto:zzlw@example.test'), (7, repeat('z', 295)),
               (8, 'zzlw.example:8080/a'), (9, 'localhost:3000'), (10, 'zzlw.example:8080?q=1')) o(k, l);
  m := gen_random_uuid(); b := gen_random_uuid();
  perform set_config('request.jwt.claims', '{}', true);
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', m, 'authenticated', 'authenticated', 'zzlw.m@example.test', now(), '{}', '{}', now(), now()),
         ('00000000-0000-0000-0000-000000000000', b, 'authenticated', 'authenticated', 'zzlw.b@example.test', now(), '{}', '{}', now(), now());
  insert into public.profiles (id, handle, first_name, last_name, locale, linkedin)
  values (m, 'zzlw_' || substr(replace(m::text, '-', ''), 1, 10), 'Lin', 'Zzlwqa', 'en', null),
         (b, 'zzlw_' || substr(replace(b::text, '-', ''), 1, 10), 'Bad', 'Zzlwqa', 'en', 'mailto:zzlw.b@example.test');
-- end before
-- declare: m uuid; b uuid; v text; good text[] := array['https://www.linkedin.com/in/zzlw', 'http://zzlw.example', 'HTTPS://ZZLW.EXAMPLE/x']; bad text[] := array['javascript:alert(1)', 'JaVaScRiPt:alert(1)', ' javascript:alert(1)', 'java' || chr(9) || 'script:x', 'data:text/html,<b>x</b>', 'vbscript:x', 'mailto:zzlw@example.test', 'linkedin.com/in/zzlw', 'https:zzlw.example', '//zzlw.example', 'zzlw.example:8080/a'];
  -- 1. Old sign-ups fixed up: bare and host:port get https://, slashes and spaces dropped, blank emptied, web links kept
  if (select linkedin from public.signups where email = 'zzlw.old1@example.test') = 'https://linkedin.com/in/zzlwold' then ok := ok + 1;
  else problems := problems || 'old bare sign-up link not given https://'::text; end if;
  if (select linkedin from public.signups where email = 'zzlw.old2@example.test') = 'https://zzlw.example/x' then ok := ok + 1;
  else problems := problems || 'old //link not fixed up'::text; end if;
  if (select linkedin from public.signups where email = 'zzlw.old3@example.test') is null then ok := ok + 1;
  else problems := problems || 'old blank link not emptied'::text; end if;
  if (select linkedin from public.signups where email = 'zzlw.old4@example.test') = 'https://zzlw.example/t' then ok := ok + 1;
  else problems := problems || 'old web link with spaces not trimmed'::text; end if;
  if (select linkedin from public.signups where email = 'zzlw.old5@example.test') = 'HTTP://zzlw.example/u' then ok := ok + 1;
  else problems := problems || 'old web link changed'::text; end if;
  if (select linkedin from public.signups where email = 'zzlw.old8@example.test') = 'https://zzlw.example:8080/a'
     and (select linkedin from public.signups where email = 'zzlw.old9@example.test') = 'https://localhost:3000'
     and (select linkedin from public.signups where email = 'zzlw.old10@example.test') = 'https://zzlw.example:8080?q=1' then ok := ok + 1;
  else problems := problems || 'old host:port link not given https://'::text; end if;
  -- 2. What the fix-up can't repair is left as it was, and that table gets no rule; the rows still change
  if (select linkedin from public.signups where email = 'zzlw.old6@example.test') = 'mailto:zzlw@example.test'
     and (select linkedin from public.signups where email = 'zzlw.old7@example.test') = repeat('z', 295)
     and (select linkedin from public.profiles where id = b) = 'mailto:zzlw.b@example.test' then ok := ok + 1;
  else problems := problems || 'left-over link changed'::text; end if;
  if not exists (select 1 from pg_constraint where conname in ('signups_linkedin_web', 'profiles_linkedin_web')) then ok := ok + 1;
  else problems := problems || 'a rule was added with a left-over row'::text; end if;
  begin update public.signups set approved = true, decided_at = now() where email = 'zzlw.old6@example.test'; ok := ok + 1;
  exception when others then problems := problems || ('left-over sign-up could not be approved: ' || sqlerrm); end;
  begin update public.signups set thanks_sent_at = now() where email = 'zzlw.old7@example.test'; ok := ok + 1;
  exception when others then problems := problems || ('left-over sign-up could not be updated: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin update public.profiles set city = 'Zzlw City' where id = b; ok := ok + 1;
  exception when others then problems := problems || ('left-over profile could not save: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- 3. Cleared by hand, then the file again: both rules there and validated (and nothing else changed by the re-run)
  update public.signups set linkedin = null where email in ('zzlw.old6@example.test', 'zzlw.old7@example.test');
  update public.profiles set linkedin = null where id = b;
-- migration again
  if (select count(*) from pg_constraint where conname = 'signups_linkedin_web' and conrelid = 'public.signups'::regclass and convalidated) = 1
  then ok := ok + 1; else problems := problems || 'signups_linkedin_web missing or not validated once clean'::text; end if;
  if (select count(*) from pg_constraint where conname = 'profiles_linkedin_web' and conrelid = 'public.profiles'::regclass and convalidated) = 1
  then ok := ok + 1; else problems := problems || 'profiles_linkedin_web missing or not validated once clean'::text; end if;
  if (select linkedin from public.signups where email = 'zzlw.old1@example.test') = 'https://linkedin.com/in/zzlwold' then ok := ok + 1;
  else problems := problems || 'second run changed a fixed-up link'::text; end if;
  -- 4. Signed in as the member, as the profile form saves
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
  -- Other profile saves (LinkedIn untouched) still work
  begin update public.profiles set city = 'Zzlw City' where id = m; ok := ok + 1;
  exception when others then problems := problems || ('ordinary profile save refused: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- A fixed-up sign-up link passes the profiles rule (the first profile form is filled from it; read as
  -- the database owner, since members can't read sign-ups)
  begin update public.profiles set linkedin = (select linkedin from public.signups where email = 'zzlw.old8@example.test') where id = m; ok := ok + 1;
  exception when others then problems := problems || ('fixed-up sign-up link refused on profiles: ' || sqlerrm); end;
  -- The length rule still holds alongside
  begin update public.profiles set linkedin = 'https://' || repeat('x', 300) where id = m; problems := problems || '301-character LinkedIn saved'::text;
  exception when check_violation then ok := ok + 1; end;
  -- 5. Joining as a stranger, the way the join form posts: web links and none go in, anything else is refused
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  foreach v in array good || array[null::text] loop
    begin
      insert into public.signups (first_name, last_name, email, city, consent, consent_text, linkedin)
      values ('Joe', 'Zzlwqa', 'zzlw.new' || md5(coalesce(v, 'none')) || '@example.test', 'Zzlw City', true, 'zzlw consent', v);
      ok := ok + 1;
    exception when others then problems := problems || ('join with web link refused: ' || coalesce(v, '(none)') || ' (' || sqlerrm || ')'); end;
  end loop;
  foreach v in array bad loop
    begin
      insert into public.signups (first_name, last_name, email, city, consent, consent_text, linkedin)
      values ('Joe', 'Zzlwqa', 'zzlw.bad' || md5(v) || '@example.test', 'Zzlw City', true, 'zzlw consent', v);
      problems := problems || ('join with non-web link saved: ' || v);
    exception when check_violation then ok := ok + 1; end;
  end loop;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
