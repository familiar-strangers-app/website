-- Checks for linkedin_web_links.sql (ticket 03). A test member saves their LinkedIn the way the profile form does
-- (an update of their own row, signed in): web addresses go in, anything else is refused. Sign-ups the same, joining
-- as a stranger the way the join form posts, and old sign-ups saved before the rule are fixed up (bare links get
-- https://) or, with a non-web link, left alone with the rule not valid. Everything rolls back.
-- before:
  -- Old sign-ups, as the join form saved them before this change (the rule taken off first if it's already there)
  alter table public.signups drop constraint if exists signups_linkedin_web;
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, linkedin)
  select 'Old', 'Zzlwqa', 'zzlw.old' || o.k || '@example.test', 'Zzlw City', true, 'zzlw consent', o.l
  from (values (1, 'linkedin.com/in/zzlwold'), (2, '  //zzlw.example/x '), (3, '   '), (4, ' https://zzlw.example/t '),
               (5, 'HTTP://zzlw.example/u'), (6, 'mailto:zzlw@example.test'), (7, repeat('z', 295))) o(k, l);
-- end before
-- declare: m uuid; v text; sg uuid; good text[] := array['https://www.linkedin.com/in/zzlw', 'http://zzlw.example', 'HTTPS://ZZLW.EXAMPLE/x']; bad text[] := array['javascript:alert(1)', 'JaVaScRiPt:alert(1)', ' javascript:alert(1)', 'java' || chr(9) || 'script:x', 'data:text/html,<b>x</b>', 'vbscript:x', 'mailto:zzlw@example.test', 'linkedin.com/in/zzlw', 'https:zzlw.example', '//zzlw.example'];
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
  -- 5. Old sign-ups fixed up: bare gets https://, slashes and spaces dropped, blank emptied, web links kept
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
  -- ...and what still fails is left as it was, with the rule there but not valid
  if (select linkedin from public.signups where email = 'zzlw.old6@example.test') = 'mailto:zzlw@example.test'
     and (select linkedin from public.signups where email = 'zzlw.old7@example.test') = repeat('z', 295) then ok := ok + 1;
  else problems := problems || 'old non-web or too-long sign-up link changed'::text; end if;
  if exists (select 1 from pg_constraint where conname = 'signups_linkedin_web' and conrelid = 'public.signups'::regclass and not convalidated)
  then ok := ok + 1; else problems := problems || 'signups_linkedin_web missing, or valid with a bad row left'::text; end if;
  -- A fixed-up link passes the profiles rule (the first profile form is filled from the sign-up)
  begin update public.profiles set linkedin = (select linkedin from public.signups where email = 'zzlw.old1@example.test') where id = m; ok := ok + 1;
  exception when others then problems := problems || ('fixed-up sign-up link refused on profiles: ' || sqlerrm); end;
  -- A left-over row can't change until its link is fixed (what the migration's header warns about)
  begin update public.signups set approved = true where email = 'zzlw.old6@example.test'; problems := problems || 'left-over row changed with its bad link'::text;
  exception when check_violation then ok := ok + 1; end;
  -- Cleared by hand, the rule can be made valid
  update public.signups set linkedin = null where email in ('zzlw.old6@example.test', 'zzlw.old7@example.test');
  begin
    if not exists (select 1 from public.signups where linkedin is not null and linkedin !~* '^https?://') then
      alter table public.signups validate constraint signups_linkedin_web; ok := ok + 1;
    else ok := ok + 1; end if;   -- other bad rows already on this database: counted in the report, not here
  exception when others then problems := problems || ('validating signups_linkedin_web: ' || sqlerrm); end;
  -- 6. Joining as a stranger, the way the join form posts: web links and none go in, anything else is refused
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
