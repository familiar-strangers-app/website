-- Checks for account_delete_fix.sql. Six made-up members, deleted the way the account-delete edge function does it
-- (prepare_account_delete, then the sign-in user), plus the direct delete a member could do before.
--   a: consent rows (two from the join form, one from Settings)     b: created a business
--   c: both                                                         d: neither
--   e: tries to delete their own profile row straight from the table
--   f: joins later with a's old address
--   g: has a work email (a second card face), made in this transaction, which is the case that failed (review 06)
--   h: stays, and removes a work email the ordinary way
--   the seed admin, when this runs on staging: a member whose rows were saved long ago, with a work email, a
--   business they created and are the only admin of, a group, a hosted event with an RSVP, and a connection
-- declare: a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); d uuid := gen_random_uuid(); e uuid := gen_random_uuid(); f uuid := gen_random_uuid(); biz_b uuid := gen_random_uuid(); biz_c uuid := gen_random_uuid(); n int; x uuid; g uuid := gen_random_uuid(); hh uuid := gen_random_uuid(); we uuid := gen_random_uuid(); seed uuid := '5eed0000-0000-4000-8000-000000000001';
  -- ---------- set up ----------
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.email, now(),
         '{"provider":"email","providers":["email"]}', '{}', now(), now()
  from (values (a, 'rb-del-a@example.test'), (b, 'rb-del-b@example.test'), (c, 'rb-del-c@example.test'),
               (d, 'rb-del-d@example.test'), (e, 'rb-del-e@example.test')) v(id, email);
  -- what the join form leaves behind: consent rows by address, before there is a profile
  insert into public.email_consents (email, scope, granted, source, wording)
  select v.email, s, true, 'signup', 'test wording'
  from (values ('rb-del-a@example.test'), ('rb-del-c@example.test')) v(email), unnest(array['invites', 'news']) s;
  insert into public.profiles (id, handle, first_name, last_name, city, roles, locale, searchable)
  select v.id, v.handle, 'Rb', v.handle, 'Auckland', 'Tester', 'en', false
  from (values (a, 'rb_del_a'), (b, 'rb_del_b'), (c, 'rb_del_c'), (d, 'rb_del_d'), (e, 'rb_del_e')) v(id, handle);
  -- what Settings writes when a member turns all email off
  insert into public.email_consents (profile_id, email, scope, granted, source) values (a, 'rb-del-a@example.test', 'all', false, 'settings');
  insert into public.businesses (id, name, handle, created_by) values (biz_b, 'Rb Del B', 'rb_del_biz_b', b), (biz_c, 'Rb Del C', 'rb_del_biz_c', c);

  -- 1. Joining still links the form's consent rows to the new profile.
  select count(*) into n from public.email_consents where profile_id in (a, c);
  if n = 5 then ok := ok + 1; else problems := problems || ('consent rows linked on joining: ' || n || ', expected 5'); end if;

  -- ---------- the consent record is still append-only ----------
  -- 2. no delete
  begin
    delete from public.email_consents where profile_id = a;
    problems := problems || 'consent rows could be deleted';
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent delete: ' || sqlerrm); end if;
  end;
  -- 3. no edit
  begin
    update public.email_consents set granted = not granted where profile_id = a;
    problems := problems || 'consent rows could be edited';
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent edit: ' || sqlerrm); end if;
  end;
  -- 4. no unlinking while the member is still here
  begin
    update public.email_consents set profile_id = null where profile_id = a;
    problems := problems || 'consent rows could be unlinked from a living profile';
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent unlink: ' || sqlerrm); end if;
  end;
  -- 5. no moving the rows to someone else
  begin
    update public.email_consents set profile_id = d where profile_id = a;
    problems := problems || 'consent rows could be moved to another member';
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('consent move: ' || sqlerrm); end if;
  end;

  -- ---------- the direct delete is closed ----------
  -- 6. e, signed in, deletes their own profile row: refused. (e has no consent rows and no business, so this
  --    delete went through before the migration.)
  perform set_config('request.jwt.claims', json_build_object('sub', e, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    delete from public.profiles where id = e;
    get diagnostics n = row_count;
    problems := problems || ('direct profile delete not refused, rows: ' || n);
  exception when insufficient_privilege then ok := ok + 1;
  end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
  if exists (select 1 from public.profiles where id = e) then ok := ok + 1; else problems := problems || 'e''s profile is gone'; end if;
  -- 8. the grant and the policy are gone, for members and strangers
  if not has_table_privilege('authenticated', 'public.profiles', 'DELETE') and not has_table_privilege('anon', 'public.profiles', 'DELETE')
     and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'profiles' and cmd in ('DELETE', 'ALL'))
  then ok := ok + 1; else problems := problems || 'a DELETE grant or policy is still on profiles'; end if;
  -- 9. no table-wide grants left on profiles for members or strangers
  select count(*) into n from information_schema.role_table_grants
  where table_schema = 'public' and table_name = 'profiles' and grantee in ('anon', 'authenticated');
  if n = 0 then ok := ok + 1; else problems := problems || ('table-wide grants left on profiles: ' || n); end if;

  -- ---------- deleting, the way account-delete does it ----------
  -- 10–13. each of the four goes: profile and sign-in both gone
  foreach x in array array[a, b, c, d] loop
    begin
      perform public.prepare_account_delete(x);
      delete from auth.users where id = x;
      if exists (select 1 from public.profiles where id = x) or exists (select 1 from auth.users where id = x)
      then problems := problems || ('still here after delete: ' || (select handle from public.profiles where id = x));
      else ok := ok + 1; end if;
    exception when others then
      problems := problems || ('delete failed for ' || case x when a then 'a (consent rows)' when b then 'b (created a business)'
                                when c then 'c (both)' else 'd (neither)' end || ': ' || sqlerrm);
    end;
  end loop;

  -- 14. a's three consent rows are all still there, with the address and no profile
  select count(*) into n from public.email_consents where email = 'rb-del-a@example.test' and profile_id is null;
  if n = 3 then ok := ok + 1; else problems := problems || ('a''s consent rows kept without a profile: ' || n || ', expected 3'); end if;
  -- 15. c's two as well
  select count(*) into n from public.email_consents where email = 'rb-del-c@example.test' and profile_id is null and granted and source = 'signup' and wording = 'test wording';
  if n = 2 then ok := ok + 1; else problems := problems || ('c''s consent rows kept without a profile: ' || n || ', expected 2'); end if;
  -- 16. no consent row points at a deleted member
  if not exists (select 1 from public.email_consents where profile_id in (a, b, c, d)) then ok := ok + 1;
  else problems := problems || 'a consent row still points at a deleted member'; end if;
  -- 17. both businesses are still there, with no creator
  select count(*) into n from public.businesses where id in (biz_b, biz_c) and created_by is null;
  if n = 2 then ok := ok + 1; else problems := problems || ('businesses kept with no creator: ' || n || ', expected 2'); end if;
  -- 18. the kept rows are still append-only
  begin
    delete from public.email_consents where email = 'rb-del-a@example.test';
    problems := problems || 'kept consent rows could be deleted';
  exception when others then
    if sqlerrm = 'email_consents is append-only' then ok := ok + 1; else problems := problems || ('kept consent delete: ' || sqlerrm); end if;
  end;

  -- ---------- the same address joins again ----------
  -- 19–20. f joins with a's old address: the history is linked to the new profile, and the newest answer for each
  --        kind still counts (all email off, from Settings; invites on, from the form).
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', f, 'authenticated', 'authenticated', 'rb-del-a@example.test', now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now());
  insert into public.profiles (id, handle, first_name, last_name, city, roles, locale, searchable)
  values (f, 'rb_del_f', 'Rb', 'rb_del_f', 'Auckland', 'Tester', 'en', false);
  select count(*) into n from public.email_consents where profile_id = f;
  if n = 3 then ok := ok + 1; else problems := problems || ('history linked on joining again: ' || n || ', expected 3'); end if;
  if private.newest_consent(f, 'all') is false and private.newest_consent(f, 'invites') is true then ok := ok + 1;
  else problems := problems || 'newest consent for the address joining again is wrong'; end if;

  -- 21. the shape: created_by may be empty, and the consent link is cleared, not cascaded
  if (select is_nullable from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'created_by') = 'YES'
     and (select confdeltype from pg_constraint where conname = 'email_consents_profile_id_fkey' and conrelid = 'public.email_consents'::regclass) = 'n'
  then ok := ok + 1; else problems := problems || 'created_by still not null, or the consent foreign key is not SET NULL'; end if;

  -- ---------- work emails ----------
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.email, now(),
         '{"provider":"email","providers":["email"]}', '{}', now(), now()
  from (values (g, 'rb-del-g@example.test'), (hh, 'rb-del-h@example.test')) v(id, email);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, locale, searchable)
  select v.id, v.handle, 'Rb', v.handle, 'Auckland', 'Tester', 'en', false from (values (g, 'rb_del_g'), (hh, 'rb_del_h')) v(id, handle);
  insert into public.work_emails (profile_id, email, title, position) values (g, 'g@work.example.test', 'Tester', 0);
  insert into public.work_emails (id, profile_id, email, title, position) values (we, hh, 'h@work.example.test', 'Tester', 0);
  -- 22. g, with a work email, is deleted
  begin
    perform public.prepare_account_delete(g);
    delete from auth.users where id = g;
    if exists (select 1 from public.profiles where id = g) or exists (select 1 from public.cards where profile_id = g)
       or exists (select 1 from public.work_emails where profile_id = g)
    then problems := problems || 'g (work email): something is left after the delete'; else ok := ok + 1; end if;
  exception when others then problems := problems || ('delete failed for g (work email): ' || sqlerrm); end;
  -- 23. h stays and removes a work email: that face's card is marked removed and kept, as before
  delete from public.work_emails where id = we;
  select count(*) into n from public.cards where profile_id = hh and kind = 'work' and removed_at is not null and work_email_id is null;
  if n = 1 and exists (select 1 from public.cards where profile_id = hh and kind = 'personal' and removed_at is null) then ok := ok + 1;
  else problems := problems || ('removing a work email for a member who stays: removed work cards ' || n || ', expected 1'); end if;

  -- ---------- a member whose rows were saved long ago (staging's seed admin) ----------
  -- 24. Skipped, and counted as passed, where there is no seed admin (production).
  if exists (select 1 from public.profiles where id = seed) then
    begin
      select count(*) into n from public.work_emails where profile_id = seed;
      if n = 0 or not exists (select 1 from public.businesses where created_by = seed) or not exists (select 1 from public.events where host_id = seed)
      then problems := problems || 'the seed admin no longer has a work email, a business and an event: rebuild staging from the seed'; end if;
      perform public.prepare_account_delete(seed);
      delete from auth.users where id = seed;
      if exists (select 1 from public.profiles where id = seed) or exists (select 1 from auth.users where id = seed)
      then problems := problems || 'the seed admin is still here after the delete'; else ok := ok + 1; end if;
    exception when others then problems := problems || ('delete failed for the seed admin: ' || sqlerrm); end;
  else ok := ok + 1; end if;
