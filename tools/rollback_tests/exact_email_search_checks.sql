-- Checks for the exact_email_search migration (new-look 111 part 1c): finding someone by their whole email address, the words
-- that say why a person came up, and birthdays.
-- The cast. Val searches. Tar is looked for: a sign-in and a work address, "Find me by email" on, nothing to Val. Oda is another
-- member. Cam is connected to Val and has something in every field; Sal is listed and in Val's contacts, not connected; Lis is
-- listed and nothing to Val. Off is a contact Val typed in.
--   1. who an address finds, and what comes back
--   2. every "no" is one answer, to the letter
--   3. the day's limit
--   4. who may read or call what, what is kept, and when it goes
--   5. found_text, for each field, in search and in Contacts
--   6. never a text the caller can't see; null when found_by is
--   7. a short piece of a note
--   8. birthdays
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: val uuid; tar uuid; oda uuid; cam uuid; sal uuid; lis uuid; mar uuid; off_ uuid; biz uuid; lst uuid; ev uuid; cv uuid; j jsonb; k jsonb; r record; x text; got text; want text; wmail text; n int; i int; today date := (now() at time zone 'utc')::date; m1 bytea[]; m2 bytea[];
  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.ee_call(p_me uuid, p_sql text) returns jsonb language plpgsql as $f$ declare o jsonb; begin
    begin
      perform set_config('request.jwt.claims', json_build_object('sub', p_me, 'role', 'authenticated')::text, true); set local role authenticated;
      execute 'select ' || p_sql into o;
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    return o;
  end $f$;
  -- one call, and the two a page makes. This block is one transaction, so between them its tries are marked as an earlier one's
  create or replace function pg_temp.ee1(p_me uuid, p_email text) returns jsonb language sql as $f$ select pg_temp.ee_call(p_me, format('public.member_by_email(p_email => %L)', p_email)) $f$;
  create or replace function pg_temp.ee(p_me uuid, p_email text) returns jsonb language plpgsql as $f$ declare o jsonb; begin
    o := pg_temp.ee1(p_me, p_email);
    if o ->> 'state' = 'again' then update private.email_lookups set added_in = '3' where member = p_me; o := pg_temp.ee1(p_me, p_email); end if;
    return o;
  end $f$;
  -- the same after something the owner of the database does, undone again
  create or replace function pg_temp.ee_after(p_act text, p_me uuid, p_email text) returns jsonb language plpgsql as $f$ declare o jsonb; begin
    begin
      execute p_act; reset role; perform set_config('request.jwt.claims', '{}', true);
      o := pg_temp.ee(p_me, p_email);
      raise exception 'ee_undo';
    exception when others then if sqlerrm <> 'ee_undo' then o := jsonb_build_object('act', sqlerrm); end if; end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    return o;
  end $f$;
  -- why someone came up, "field: text", in search and in Contacts; "-" for no such row, "null" for a null
  create or replace function pg_temp.ee_why(p_me uuid, p_who uuid, p_q text) returns text language plpgsql as $f$ declare s jsonb; c jsonb; o text; v jsonb; begin
    s := pg_temp.ee_call(p_me, format('public.search_v2(%L, ''people'', ''{}'', ''name'', 0, 50)', p_q)); c := pg_temp.ee_call(p_me, format('public.my_contacts_table(p_q => %L, p_limit => 500)', p_q));
    if s ? 'error' or c ? 'error' then return left(concat_ws(' ', 'error', s ->> 'error', c ->> 'error'), 200); end if;
    foreach v in array array[(select r from jsonb_array_elements(s -> 'results' -> 'people') r where r ->> 'id' = p_who::text), (select r from jsonb_array_elements(c -> 'rows') r where r ->> 'id' = p_who::text)] loop
      o := concat_ws(' | ', o, case when v is null then '-' when not v ? 'found_text' then 'no found_text' else coalesce(v ->> 'found_by', 'null') || ': ' || coalesce(v ->> 'found_text', 'null') end);
    end loop;
    return o;
  end $f$;
  create or replace function pg_temp.ee_why_after(p_act text, p_me uuid, p_who uuid, p_q text) returns text language plpgsql as $f$ declare o text; begin
    begin
      execute p_act; reset role; perform set_config('request.jwt.claims', '{}', true);
      o := pg_temp.ee_why(p_me, p_who, p_q);
      raise exception 'ee_undo';
    exception when others then if sqlerrm <> 'ee_undo' then o := 'the act: ' || sqlerrm; end if; end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    return o;
  end $f$;

  val := pg_temp.test_member('zzee.val', 'Eeval'); oda := pg_temp.test_member('zzee.oda', 'Eeoda');
  tar := pg_temp.test_member('zzee.tar', 'Eetar', p_business => 'Zzee Tarco', p_work_email => true);
  cam := pg_temp.test_member('zzeecam.signin', 'Eecam'); sal := pg_temp.test_member('zzeesal.signin', 'Eesal', p_searchable => true); lis := pg_temp.test_member('zzeelis.signin', 'Eelis', p_searchable => true);
  mar := pg_temp.test_member('zzee.mar', 'Eemar', p_business => 'Zzee Marteam');
  select email into wmail from public.work_emails where profile_id = tar;
  update public.profiles set find_level = 'exact', find_by_email = true, avatar_path = 'u/' || tar || '/a.jpg' where id = tar;

  -- 1. found: by either address, however it is typed, on both choices, connected or not
  want := jsonb_build_object('state', 'found', 'person', jsonb_build_object('id', tar, 'handle', (select handle from public.profiles where id = tar), 'name', 'Eetar Zzmember', 'avatar_path', 'u/' || tar || '/a.jpg'))::text;
  for r in select * from (values ('the sign-in address', 'zzee.tar@example.test'), ('the work address', wmail), ('capitals and spaces', '  ZZEE.Tar@Example.TEST '), ('full-width letters', 'ｚｚｅｅ．ｔａｒ＠ｅｘａｍｐｌｅ．ｔｅｓｔ')) v(label, q) loop
    got := pg_temp.ee(val, r.q)::text;
    if got = want then ok := ok + 1; else problems := problems || format('1 %s: %s', r.label, got); end if;
  end loop;
  for r in select * from (values ('listed', format('update public.profiles set find_level = ''anyone'' where id = %L', tar)),
      ('connected', format('insert into public.connections (requester, addressee, status, source, accepted_at) values (%L, %L, ''accepted'', ''app'', now())', val, tar)),
      ('18 today', format('update public.profile_private set birth_day = %s, birth_month = %s, birth_year = %s where id = %L', extract(day from today - interval '18 years'), extract(month from today - interval '18 years'), extract(year from today - interval '18 years'), tar)),
      ('a birthday with no year', format('update public.profile_private set birth_day = 3, birth_month = 4 where id = %L', tar)),
      ('a block that ended', format('insert into private.person_blocks (blocker, blocked, ended_at) values (%L, %L, now()), (%L, %L, now())', val, tar, tar, val)),
      ('a hold that ended', format('insert into private.account_holds (member, ended_at) values (%L, now())', tar))) v(label, act) loop
    got := pg_temp.ee_after(r.act, val, 'zzee.tar@example.test')::text;
    if got = want then ok := ok + 1; else problems := problems || format('1 %s: %s', r.label, got); end if;
  end loop;

  -- 2. every "no", by the sign-in address and by the work one
  want := '{"state": "nobody"}';
  for r in select * from (values ('the switch off', format('update public.profiles set find_by_email = false where id = %L', tar)),
      ('Nobody', format('update public.profiles set find_level = ''nobody'' where id = %L', tar)),
      ('the switch off, though connected', format('update public.profiles set find_by_email = false where id = %L; insert into public.connections (requester, addressee, status, source, accepted_at) values (%L, %L, ''accepted'', ''app'', now())', tar, val, tar)),
      ('18 tomorrow', format('update public.profile_private set birth_day = %s, birth_month = %s, birth_year = %s where id = %L', extract(day from today - interval '18 years' + interval '1 day'), extract(month from today - interval '18 years' + interval '1 day'), extract(year from today - interval '18 years' + interval '1 day'), tar)),
      ('on hold', format('insert into private.account_holds (member) values (%L)', tar)),
      ('being deleted', format('update public.profiles set deleting_at = now() where id = %L', tar)),
      ('a former member', format('delete from auth.users where id = %L', tar)),
      ('the office account', format('update public.profiles set backoffice = true where id = %L', tar)),
      ('Val blocked them', format('insert into private.person_blocks (blocker, blocked) values (%L, %L)', val, tar)),
      ('they blocked Val', format('insert into private.person_blocks (blocker, blocked) values (%L, %L)', tar, val))) v(label, act) loop
    foreach x in array array['zzee.tar@example.test', wmail] loop
      got := pg_temp.ee_after(r.act, val, x)::text;
      if got = want then ok := ok + 1; else problems := problems || format('2 %s, %s: %s', r.label, x, got); end if;
    end loop;
  end loop;
  for r in select * from (values ('nobody''s address', val, 'zzee.none@example.test'), ('Val''s own', val, 'zzee.val@example.test'), ('Tar''s own', tar, 'zzee.tar@example.test'), ('part of an address', val, 'zzee.tar@example'), ('the end of one', val, 'tar@example.test'),
      ('a letter that stands for any', val, 'zzee_tar@example.test'), ('a sign that stands for any', val, '%@example.test'), ('two', val, 'zzee.tar@example.test zzee.none@example.test'), ('no address', val, 'Eetar'), ('nothing', val, ''), ('null', val, null), ('a very long one', val, repeat('z', 300) || '@example.test')) v(label, who, q) loop
    got := pg_temp.ee(r.who, r.q)::text;
    if got = want then ok := ok + 1; else problems := problems || format('2 %s: %s', r.label, got); end if;
  end loop;
  -- a work address waiting to be confirmed is nobody's
  begin
    update public.profiles set find_by_email = true where id = oda;
    perform pg_temp.ee_call(oda, 'public.work_email_add(''zzee.waits@label.test'', null, null, 0, null)');
    n := (select count(*) from public.work_email_requests where profile_id = oda);
  exception when others then n := -1; end;
  got := pg_temp.ee(val, 'zzee.waits@label.test')::text;
  if n = 1 and got = want then ok := ok + 1; else problems := problems || format('2 an address not confirmed yet (%s waiting): %s', n, got); end if;

  -- only a work address someone proved: not one kept from before there was a check, nor one written by hand
  foreach x in array array['migration', 'by_hand'] loop
    got := pg_temp.ee_after(format('update public.work_emails set confirmed_how = %L where profile_id = %L', x, tar), val, wmail)::text;
    if got = want then ok := ok + 1; else problems := problems || format('2 a work address, %s: %s', x, got); end if;
  end loop;
  -- two people with one address: who proved it over who didn't, whoever had it first; and who signs in with it over who proved it
  got := pg_temp.ee_after(format('insert into public.work_emails (profile_id, email, confirmed_how, created_at) values (%L, %L, ''migration'', ''2020-01-01'')', oda, wmail), val, wmail) -> 'person' ->> 'id';
  if got = tar::text then ok := ok + 1; else problems := problems || format('2 an address two have, one proved: %s', got); end if;
  got := pg_temp.ee_after(format('update public.work_emails set email = ''zzee.oda@example.test'' where profile_id = %L', tar), val, 'zzee.oda@example.test') -> 'person' ->> 'id';
  if got = oda::text then ok := ok + 1; else problems := problems || format('2 an address one signs in with and another proved: %s', got); end if;
  got := pg_temp.ee_after(format('insert into auth.users (instance_id, id, aud, role, email, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values (''00000000-0000-0000-0000-000000000000'', gen_random_uuid(), ''authenticated'', ''authenticated'', %L, ''{}'', ''{}'', now(), now())', wmail), val, wmail) -> 'person' ->> 'id';
  if got = tar::text then ok := ok + 1; else problems := problems || format('2 a proved address of someone else''s sign-in with no profile: %s', got); end if;

  -- 3. a new address is counted first and answered by the next call, and not in the same transaction
  begin
    delete from private.email_lookups; i := 0;
    foreach x in array array['zzee.tar@example.test', wmail, 'zzee.none@example.test', 'zzee.val@example.test'] loop
      j := pg_temp.ee1(val, x); k := pg_temp.ee1(val, x); i := i + 1;
      n := (select cardinality(marks) from private.email_lookups where member = val);
      if j = '{"state": "again"}' and k = j and n = i then ok := ok + 1; else problems := problems || format('3 the first call for %s: %s, then %s, %s counted', x, j, k, n); end if;
    end loop;
    -- counted by an earlier transaction, one is answered, and it counts nothing. While this one has written a try, none is
    update private.email_lookups set added_in = '3' where member = val;
    j := pg_temp.ee1(val, wmail); n := (select cardinality(marks) from private.email_lookups where member = val);
    perform pg_temp.ee1(val, 'zzee.none2@example.test'); k := pg_temp.ee1(val, wmail);
    if j ->> 'state' = 'found' and n = 4 and k = '{"state": "again"}' then ok := ok + 1; else problems := problems || format('3 the second call: %s, %s counted; after another try: %s', j, n, k); end if;
    -- a try undone after its call leaves no answer behind
    begin perform pg_temp.ee1(val, 'zzee.none3@example.test'); raise exception 'ee_undo'; exception when others then null; end;
    update private.email_lookups set added_in = '3' where member = val; j := pg_temp.ee1(val, 'zzee.none3@example.test');
    if j = '{"state": "again"}' then ok := ok + 1; else problems := problems || format('3 after an undone try: %s', j); end if;
  exception when others then problems := problems || ('3 ' || sqlerrm); end;

  -- the limit
  begin
    delete from private.email_lookups;
    for i in 1..19 loop j := pg_temp.ee(val, 'zzee.none' || i || '@example.test'); if j::text <> want then problems := problems || format('3 address %s: %s', i, j); end if; end loop;
    for i in 1..3 loop perform pg_temp.ee(val, 'ZZEE.none1@example.test '); end loop;   -- one asked for already
    perform pg_temp.ee(val, 'zzee.none');   -- not a whole address
    n := (select cardinality(marks) from private.email_lookups where member = val);
    if n = 19 then ok := ok + 1; else problems := problems || format('3 tries after 19 addresses, one of them four times: %s', n); end if;
    if pg_temp.ee(val, 'zzee.tar@example.test') ->> 'state' = 'found' then ok := ok + 1; else problems := problems || '3 the 20th isn''t answered'::text; end if;
    j := pg_temp.ee(val, wmail); k := pg_temp.ee(val, 'zzee.none21@example.test');
    if j = '{"state": "limit"}' and k = j then ok := ok + 1; else problems := problems || format('3 the 21st: %s for one that would be found, %s for nobody''s', j, k); end if;
    if (select cardinality(marks) from private.email_lookups where member = val) = 20 then ok := ok + 1; else problems := problems || '3 a refused one was counted'::text; end if;
    if pg_temp.ee(val, 'zzee.tar@example.test') ->> 'state' = 'found' and pg_temp.ee(val, 'zzee.none5@example.test')::text = want then ok := ok + 1; else problems := problems || '3 one asked for already isn''t answered after the 20'::text; end if;
    j := pg_temp.ee(oda, wmail);   -- on its own line: a statement doesn't see what a call inside it writes
    if j ->> 'state' = 'found' and (select cardinality(marks) from private.email_lookups where member = oda) = 1 then ok := ok + 1; else problems := problems || '3 Val''s tries count against Oda'::text; end if;
    -- the next day
    select marks into m1 from private.email_lookups where member = val;
    update private.email_lookups set day = day - 1 where member = val;
    j := pg_temp.ee(val, wmail); k := pg_temp.ee(val, 'zzee.tar@example.test');
    if j ->> 'state' = 'found' and k ->> 'state' = 'found' and (select cardinality(marks) from private.email_lookups where member = val and day = private.app_day(now())) = 2
    then ok := ok + 1; else problems := problems || '3 the next day doesn''t start again'::text; end if;
  exception when others then problems := problems || ('3 ' || sqlerrm); end;
  -- one row to lock for a member's day, and it is locked before it is counted
  begin
    x := regexp_replace((select prosrc from pg_proc where oid = 'private.email_lookup_try(uuid,text)'::regprocedure), '--[^\n]*', '', 'g');
    if position('for update' in x) between 1 and position('cardinality(' in x) and exists (select 1 from pg_index where indrelid = 'private.email_lookups'::regclass and indisprimary and indnkeyatts = 2) then ok := ok + 1; else problems := problems || '3 two calls at once may count as one'::text; end if;
  exception when others then problems := problems || ('3 the lock: ' || sqlerrm); end;

  -- 4. what is kept: no address; the same address leaves another mark for another day and another member
  begin
    select marks into m2 from private.email_lookups where member = val and day = private.app_day(now());
    if not m1 && m2 and not m2 && (select marks from private.email_lookups where member = oda) and (select bool_and(length(b) = 32) from unnest(m2) b) then ok := ok + 1; else problems := problems || '4 marks can be compared'::text; end if;
    if (select bool_and(l::text !~* 'example|zzee|label') from private.email_lookups l) then ok := ok + 1; else problems := problems || '4 an address is kept'::text; end if;
    perform private.email_tries_prune();
    if (select count(*) from private.email_lookups where day < private.app_day(now())) = 0 and (select count(*) from private.email_lookups where member in (val, oda)) = 2 then ok := ok + 1; else problems := problems || '4 the daily clearing took the wrong rows'::text; end if;
    if exists (select 1 from cron.job where jobname = 'email-tries-prune' and command like '%private.email_tries_prune()%') then ok := ok + 1; else problems := problems || '4 no job clears them'::text; end if;
    begin
      delete from auth.users where id = oda;
      n := (select count(*) from private.email_lookups where member = oda);
      raise exception 'ee_undo';
    exception when others then if sqlerrm <> 'ee_undo' then n := -1; end if; end;
    if n = 0 then ok := ok + 1; else problems := problems || format('4 a former member''s tries stay (%s)', n); end if;
    select string_agg(p.oid::regprocedure::text, ', ' order by p.oid::regprocedure::text) into got from pg_proc p where p.prosrc like '%email_lookups%' and p.pronamespace in ('public'::regnamespace, 'private'::regnamespace);
    if got = 'private.email_lookup_try(uuid,text), private.email_tries_prune()' then ok := ok + 1; else problems := problems || format('4 what reads the tries: %s', got); end if;
    select string_agg(rl.r || ' ' || pv.p, ', ') into got from (values ('anon'), ('authenticated')) rl(r), (values ('select'), ('insert'), ('update'), ('delete'), ('truncate'), ('references'), ('trigger')) pv(p) where has_table_privilege(rl.r, 'private.email_lookups', pv.p);
    if got is null then ok := ok + 1; else problems := problems || format('4 the table is open: %s', got); end if;
  exception when others then problems := problems || ('4 ' || sqlerrm); end;
  j := pg_temp.ee_call(val, '(select count(*) from private.email_lookups)');
  if j ->> 'code' = '42501' then ok := ok + 1; else problems := problems || format('4 a member reads the tries: %s', j); end if;
  for x in select unnest(array['private.email_lookup_try(uuid,text)', 'private.proved_address_member(text,uuid)', 'private.is_under_18(uuid)', 'private.birthday_words(integer,integer,text)', 'private.month_name(integer,text)', 'private.own_hay(text[])', 'private.note_plain(text)', 'private.search_piece(text,text)', 'private.search_fields(text[])', 'private.search_found(text[],text,text,text,jsonb)', 'private.contact_hay()']) loop
    if to_regprocedure(x) is null then problems := problems || ('4 missing: ' || x); continue; end if;
    if has_function_privilege('anon', x, 'execute') or has_function_privilege('authenticated', x, 'execute') then problems := problems || ('4 members can call ' || x); else ok := ok + 1; end if;
  end loop;
  x := 'public.member_by_email(text)';
  if to_regprocedure(x) is not null then
    if has_function_privilege('authenticated', x, 'execute') and not has_function_privilege('anon', x, 'execute') then ok := ok + 1; else problems := problems || '4 who may call member_by_email'::text; end if;
  else problems := problems || '4 missing: member_by_email'::text; end if;
  j := pg_temp.ee(gen_random_uuid(), 'zzee.tar@example.test');   -- a sign-in with no profile
  if j ->> 'code' = '42501' then ok := ok + 1; else problems := problems || format('4 a sign-in with no profile: %s', j); end if;

  -- 5. found_text. Cam has a field of each kind, two of some
  update public.profiles set roles = 'Zzcamrole Player', company = 'Zzcamcompany Ltd', city = 'Zzcámville', aka = 'Zzcamaka', linkedin = 'https://www.linkedin.com/in/zzcamlinked' where id = cam;
  update public.profile_private set channels = '{"whatsapp": "+64 21 555 0123", "instagram": "zzcaminsta", "telegram": "@zzcamtele", "signal": "zzcamsig.42"}' where id = cam;
  insert into public.work_emails (profile_id, email, title, business_typed) values (cam, 'zzcam.one@label.test', 'Zzcamtitle One', 'Zzcamtyped One'), (cam, 'zzcam.two@label.test', 'Zzcamsecond Two', 'Zzcamother Two');
  insert into private.member_other_roles (profile_id, role_id, place) select cam, q.id, 1 from public.industry_roles q where q.name_ja = '音楽プロデューサー';
  insert into public.connections (requester, addressee, status, source, accepted_at) values (val, cam, 'accepted', 'app', now());
  insert into public.saved_contacts (owner, member, source) values (val, sal, 'member_page');
  insert into public.offline_contacts (owner, name, company, roles, email, notes, ext_id, links) values (val, 'Eeoff Zzmember', 'Zzoffcompany', 'Zzoffrole', 'Zzoff@Label.test', 'Zzoffoldnote', 'ZZOFF-7', '[{"label": "Zzofflabel", "url": "https://zzoffsite.test/a"}]') returning id into off_;
  insert into public.lists (owner, name, created_by) values (val, 'Zzlisted Vénues', val) returning id into lst;
  insert into public.list_members (list_id, profile_id, added_by) values (lst, cam, val), (lst, sal, val);
  insert into public.events (host_id, title, starts_at, visibility, translations) values (mar, 'Zzeenight', now() - interval '3 days', 'members', '{"es-419": {"title": "Zzeenoche"}}') returning id into ev;
  insert into public.met_at (owner, member_id, event_id) values (val, cam, ev);
  insert into public.contact_notes (owner, contact, how_met, note, ext_id) values (val, cam, 'Zzcamhowmet at a gig', null, 'ZZcam-9'), (val, sal, 'Zzsalhowmet', null, 'ZZsal-9');
  insert into public.contact_tags (owner, contact, tag) values (val, cam, 'Zzcamtag');
  insert into public.conversations (owner, body, happened_on) values (val, '- Wants the **zzkick** mic back by [Monday](https://zzcal.test/a), says @[Ana Ruiz](m:' || mar || ')', current_date) returning id into cv;
  insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, val, 'member', cam);
  for r in select v.who, v.q, v.want from (values (cam, 'zzeecam.signin@', 'email: zzeecam.signin@example.test'), (cam, 'zzcam.two', 'email: zzcam.two@label.test'), (cam, '021 555 0123', 'phone: +64 21 555 0123'), (cam, '5550123', 'phone: +64 21 555 0123'), (cam, 'zzcaminsta', 'instagram: zzcaminsta'),
      (cam, 'zzcamtele', 'telegram: @zzcamtele'), (cam, 'zzcamsig', 'signal: zzcamsig.42'), (cam, 'zzcamlinked', 'linkedin: https://www.linkedin.com/in/zzcamlinked'), (cam, 'zzcamaka', 'aka: Zzcamaka'), (cam, 'zzcamrole', 'role: Zzcamrole Player'), (cam, 'zzcamsecond', 'role: Zzcamsecond Two'),
      (cam, 'zzcamcompany', 'business: Zzcamcompany Ltd'), (cam, 'zzcamother', 'business: Zzcamother Two'), (cam, 'zzcamville', 'city: Zzcámville'), (cam, 'zzcam-9', 'ext_id: ZZcam-9'), (cam, 'zzlisted venues', 'list: Zzlisted Vénues'), (cam, 'zzcamtag', 'tag: Zzcamtag'), (cam, 'zzcamhowmet', 'met: Zzcamhowmet at a gig'),
      (cam, 'zzeenight', 'met: Zzeenight'), (cam, 'zzeenoche', 'met: Zzeenight'), (cam, 'zzkick', 'note: Wants the zzkick mic back by Monday, says @Ana Ruiz'), (cam, 'eecam zzcamtag', 'tag: Zzcamtag'), (cam, 'eecam', 'null: null'),
      (cam, '@' || (select handle from public.profiles where id = cam), 'handle: @' || (select handle from public.profiles where id = cam)),
      (off_, 'zzoff@label', 'email: Zzoff@Label.test'), (off_, 'zzoffrole', 'role: Zzoffrole'), (off_, 'zzoffcompany', 'business: Zzoffcompany'), (off_, 'zzoffoldnote', 'note: Zzoffoldnote'), (off_, 'zzoff-7', 'ext_id: ZZOFF-7'), (off_, 'zzofflabel', 'link: Zzofflabel'), (off_, 'zzoffsite', 'link: https://zzoffsite.test/a')) v(who, q, want) loop
    got := pg_temp.ee_why(val, r.who, r.q);
    if got = r.want || ' | ' || r.want then ok := ok + 1; else problems := problems || format('5 "%s": %s', r.q, got); end if;
  end loop;
  -- in the reader's language, as the page has it
  update public.profiles set locale = 'es-419' where id = val; got := pg_temp.ee_why(val, cam, 'zzeenight');
  if got = 'met: Zzeenoche | met: Zzeenoche' then ok := ok + 1; else problems := problems || format('5 an event, in Spanish: %s', got); end if;
  update public.profiles set locale = 'ja' where id = val; got := pg_temp.ee_why(val, cam, (select name_en from public.industry_roles where name_ja = '音楽プロデューサー'));
  if got = 'role: 音楽プロデューサー | role: 音楽プロデューサー' then ok := ok + 1; else problems := problems || format('5 a role, in Japanese: %s', got); end if;
  update public.profiles set locale = 'en' where id = val;

  -- 6. nothing typed: null for all, in both. Then what isn't to be seen
  begin
    select count(*), count(*) filter (where v ? 'found_text' and v ->> 'found_text' is null and v ->> 'found_by' is null) into n, i from (select jsonb_array_elements(pg_temp.ee_call(val, 'public.search_v2('''', ''people'')') -> 'results' -> 'people') union all select jsonb_array_elements(pg_temp.ee_call(val, 'public.my_contacts_table()') -> 'rows')) t(v);
    if n > 3 and i = n then ok := ok + 1; else problems := problems || format('6 nothing typed: %s of %s rows are null', i, n); end if;
  exception when others then problems := problems || ('6 ' || sqlerrm); end;
  -- Sal and Lis have what Cam has; not connected, so none of it finds them, and what does names only what everyone sees
  for r in select * from (values (sal, 'sal'), (lis, 'lis')) v(id, w) loop
    update public.profile_private set channels = jsonb_build_object('whatsapp', '+64 21 777 0' || case r.w when 'sal' then '111' else '222' end, 'instagram', 'zz' || r.w || 'insta'), birth_day = 9, birth_month = 11, birthday_shown = true where id = r.id;
    insert into public.work_emails (profile_id, email, title) values (r.id, 'zz' || r.w || '.work@label.test', 'Zz' || r.w || 'title');
    insert into public.businesses (name, handle, created_by) values ('Zz' || r.w || 'team Works', 'zz' || r.w || 'team' || substr(md5(random()::text), 1, 6), mar) returning id into biz;
    insert into public.business_members (business_id, profile_id, role) values (biz, r.id, 'team');
  end loop;
  for r in select * from (values (sal, 'zzeesal.signin@', '- | -'), (sal, 'zzsalinsta', '- | -'), (sal, '021 777 0111', '- | -'), (sal, 'zzsal.work@', '- | -'), (sal, 'eesal 9 november', '- | -'), (lis, 'zzeelis.signin@example.test', '- | -'), (lis, 'zzlisinsta', '- | -'),
      (sal, 'zzsal-9', 'ext_id: ZZsal-9 | ext_id: ZZsal-9'), (lis, 'zzlistitle', 'role: Zzlistitle | -'), (lis, 'zzlisteam', 'business: null | -')) v(who, q, want) loop
    got := pg_temp.ee_why(val, r.who, r.q);
    if got = r.want then ok := ok + 1; else problems := problems || format('6 "%s": %s', r.q, got); end if;
  end loop;
  -- Cam, on hold or no longer connected: what Val wrote, and nothing else
  update public.profile_private set birth_day = 12, birth_month = 3, birthday_shown = true where id = cam;
  for r in select * from (values ('on hold', format('insert into private.account_holds (member) values (%L)', cam)), ('blocked Val', format('delete from public.connections where requester = %L and addressee = %L; insert into public.saved_contacts (owner, member, source) values (%L, %L, ''member_page'') on conflict do nothing; insert into private.person_blocks (blocker, blocked) values (%L, %L)', val, cam, val, cam, cam, val))) v(label, act) loop
    foreach x in array array['zzeecam.signin@', '021 555 0123', 'zzcaminsta', 'zzcamlinked', 'zzcamtyped', '12 march'] loop
      got := pg_temp.ee_why_after(r.act, val, cam, x);
      if got = '- | -' then ok := ok + 1; else problems := problems || format('6 %s, "%s": %s', r.label, x, got); end if;
    end loop;
    got := pg_temp.ee_why_after(r.act, val, cam, 'zzcam-9');
    if got = '- | ext_id: ZZcam-9' then ok := ok + 1; else problems := problems || format('6 %s, the Ext ID: %s', r.label, got); end if;
  end loop;
  -- another member sees nothing of what Val wrote
  got := concat_ws(' / ', pg_temp.ee_why(oda, cam, 'zzcamhowmet'), pg_temp.ee_why(oda, sal, 'zzsal-9'), pg_temp.ee_why(oda, cam, 'zzkick'));
  if got = '- | - / - | - / - | -' then ok := ok + 1; else problems := problems || format('6 Oda: %s', got); end if;

  -- 7. a short piece: whole words around the match, never over 82 letters with its dots; letters that change length; no spaces
  begin
    x := repeat('one two three four ', 20) || 'zzneedle' || repeat(' five six seven eight', 20);
    got := private.search_piece(x, '%zzneedle%');
    if got ~ '^…(\w+ )+zzneedle( \w+)+…$' and char_length(got) <= 82 and position(btrim(got, '…') in x) > 0 and substr(x, position(btrim(got, '…') in x) - 1, 1) = ' ' and substr(x, position(btrim(got, '…') in x) + char_length(btrim(got, '…')), 1) = ' ' then ok := ok + 1; else problems := problems || format('7 the middle: %s', got); end if;
    got := private.search_piece('zzneedle ' || repeat('five six seven eight ', 20), '%zzneedle%');
    if got ~ '^zzneedle five .*\w…$' and char_length(got) <= 81 then ok := ok + 1; else problems := problems || format('7 the start: %s', got); end if;
    got := private.search_piece(repeat('one two three four ', 20) || 'zzneedle', '%zzneedle%');
    if got ~ '^…\w.* four zzneedle$' and char_length(got) <= 81 then ok := ok + 1; else problems := problems || format('7 the end: %s', got); end if;
    got := private.search_piece(repeat('… ㍿ ', 60) || 'Zznéedle ' || repeat('word ', 40), '%zzneedle%');
    if position('Zznéedle' in got) > 0 and char_length(got) <= 82 then ok := ok + 1; else problems := problems || format('7 letters read as more: %s', got); end if;
    got := private.search_piece(repeat('あいうえお', 30) || '東京' || repeat('かきくけこ', 30), '%東京%');
    if got ~ '^….*東京.*…$' and char_length(got) = 82 then ok := ok + 1; else problems := problems || format('7 Japanese: %s', got); end if;
    got := private.search_piece(repeat('one two ', 20) || '50% off_now', '%50\%%') || ' / ' || private.search_piece(repeat('one two ', 20) || 'end', '%absent%');
    if got ~ '50% off_now / one two .*…$' then ok := ok + 1; else problems := problems || format('7 signs, and a word that isn''t in it: %s', got); end if;
    if private.search_piece(null, '%a%') is null and private.search_piece(E'short\n  note', '%note%') = 'short note' then ok := ok + 1; else problems := problems || '7 a short one, or none'::text; end if;
    got := private.note_plain(E'- **Bold** and *slanted*\n2. #[Night](e:' || ev || ') @[~](m:' || mar || ') [site](https://a.test/b_c) https://b.test 2*3');
    if got = E'Bold and slanted\n#Night … site https://b.test 2*3' then ok := ok + 1; else problems := problems || format('7 marks: %s', got); end if;
  exception when others then problems := problems || ('7 ' || sqlerrm); end;

  -- 8. birthdays. Cam's is 12 March, shown; the number in WhatsApp has a 12 in it, which mustn't be what is named
  update public.profile_private set channels = '{"whatsapp": "+64 21 112 0123"}' where id = cam;
  for r in select * from (values ('en', '12 March', '12 March'), ('en', 'march 12', '12 March'), ('en', 'eecam 12 mar', '12 March'), ('ja', '3月12日', '3月12日'), ('ja', '３月', '3月12日'), ('es-419', '12 de marzo', '12 de marzo'), ('es-419', 'Marzo', '12 de marzo')) v(lang, q, want) loop
    update public.profiles set locale = r.lang where id = val;
    got := pg_temp.ee_why(val, cam, r.q);
    if got = format('birthday: %s | birthday: %s', r.want, r.want) then ok := ok + 1; else problems := problems || format('8 %s "%s": %s', r.lang, r.q, got); end if;
  end loop;
  update public.profiles set locale = 'en' where id = val;
  for r in select * from (values ('switched off', 'update public.profile_private set birthday_shown = false where id = %L'), ('never switched on', 'update public.profile_private set birthday_shown = null where id = %L'), ('none saved', 'update public.profile_private set birth_day = null, birth_month = null where id = %L'),
      ('another month', 'update public.profile_private set birth_month = 4 where id = %L')) v(label, act) loop
    got := pg_temp.ee_why_after(format(r.act, cam), val, cam, '12 March');
    if got = '- | -' then ok := ok + 1; else problems := problems || format('8 %s: %s', r.label, got); end if;
  end loop;
  got := concat_ws(' / ', pg_temp.ee_why(oda, cam, '12 March'), pg_temp.ee_why(val, sal, '9 November'), pg_temp.ee_why(val, lis, '9 November'));
  if got = '- | - / - | - / - | -' then ok := ok + 1; else problems := problems || format('8 someone not connected: %s', got); end if;
  -- words that can't be a birthday don't read them; "de" is in every Spanish one
  update public.profiles set locale = 'es-419' where id = val;
  got := pg_temp.ee_why_after(format('update public.contact_notes set how_met = null, ext_id = null where contact = %L', cam), val, cam, 'de');
  if position('birthday' in got) = 0 then ok := ok + 1; else problems := problems || format('8 "de": %s', got); end if;
  update public.profiles set locale = 'en' where id = val;
  -- the year is no part of it
  update public.profile_private set birth_year = 1987 where id = cam; got := pg_temp.ee_why(val, cam, '1987');
  if got = '- | -' then ok := ok + 1; else problems := problems || format('8 the year: %s', got); end if;
  begin
    select string_agg(private.birthday_words(29, m.m, l.l), ' ' order by l.o, m.m) into got from generate_series(1, 12) m(m), (values ('en', 1), ('es-419', 2), ('ko', 3)) l(l, o) where m.m in (1, 9, 12);
    if got = '29 January 29 September 29 December 29 de enero 29 de septiembre 29 de diciembre 29 January 29 September 29 December' and private.birthday_words(null, null, 'ja') is null and private.birthday_words(1, 2, null) = '1 February' then ok := ok + 1; else problems := problems || format('8 the words: %s', got); end if;
    select count(*) into n from generate_series(1, 31) d, generate_series(1, 12) m, unnest(array['en', 'ja', 'es-419']) l where lower(private.birthday_words(d, m, l)) is distinct from private.search_norm(private.birthday_words(d, m, l));
    if n = 0 then ok := ok + 1; else problems := problems || format('8 %s birthdays aren''t written as search reads them', n); end if;
  exception when others then problems := problems || ('8 ' || sqlerrm); end;
