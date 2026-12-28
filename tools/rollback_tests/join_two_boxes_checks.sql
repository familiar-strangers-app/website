-- Checks for the join_two_boxes migration (ticket 52): the join form has two tick boxes. Box 1 (terms, privacy, keeping
-- the details) is required, as consent always was; box 2 (event invites, news and promotions) is optional, and its
-- answer and words are kept on the sign-up and become the member's first invites and news choice.
-- Covered, line by line from the ticket's "Done when":
--   * a stranger can join with only box 1 ticked, and can't with box 1 unticked (anon, the way the form posts);
--   * joined with box 2 unticked, approved and signed in (pg_temp.test_member): my_email_prefs shows invites off, news
--     off, reminders on, all on; send_verdict refuses an invite and an announcement and allows a reminder (and every
--     functional email); they turn invites on in Settings and then get them;
--   * joined with box 2 ticked: as today (invites and news on, in box 2's words);
--   * a row with no box 2 answer (an old copy of the page): as today (on, in consent_text's words);
--   * existing members and sign-ups are unchanged, also after the migration runs a second time, except that existing
--     sign-ups have both boxes ticked (Tim, 13 Dec): hear_from true, no consent row written or changed, and a member who
--     turned invites off in Settings keeps them off. Where the database already has the migration (the suite), the
--     backfill checks are listed as skipped.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: amy uuid; ben uuid; cy uuid; j jsonb; jb jsonb; jc jsonb; n int; mx bigint; h0 text; hs0 text; h1 text; hs1 text; ht0 text; ht1 text; box1 text; box2 text; old text; had_col boolean; pre uuid; jp jsonb;

-- before:
  -- an existing member, joined from the one-box form, who has since turned invites off in Settings
  had_col := exists (select 1 from pg_attribute where attrelid = 'public.signups'::regclass and attname = 'hear_from' and not attisdropped);
  pre := pg_temp.test_member('zzj2.pre', 'Pre', p_hear_from => null);
  perform set_config('request.jwt.claims', json_build_object('sub', pre, 'role', 'authenticated')::text, true);
  set local role authenticated; perform public.set_email_kind('invites', false); reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- what was there before: every consent row and every sign-up, as a fingerprint
  select coalesce(max(c.id), 0), md5(coalesce(string_agg(concat_ws('|', c.id, c.profile_id, c.email, c.scope, c.granted, c.source, c.wording, c.created_at), ',' order by c.id), ''))
    into mx, h0 from public.email_consents c;
  select md5(coalesce(string_agg(concat_ws('|', s.id, s.email, s.consent, s.consent_text, s.approved, s.created_at), ',' order by s.id), ''))
    into hs0 from public.signups s where s.email not like 'zzj2.%';
  -- where the database already has the migration: box 2's words on every existing sign-up, to compare after it runs again
  if had_col then
    select md5(coalesce(string_agg(concat_ws('|', s.id, s.hear_from_text), ',' order by s.id), ''))
      into ht0 from public.signups s where s.email not like 'zzj2.%';
  end if;
-- end before

  box1 := 'I agree to the terms and privacy policy, and I’m happy for Familiar Strangers to keep these details. I can ask to be removed at any time.';
  box2 := 'Send me event invites, news and promotions from Familiar Strangers and the people and businesses I’m linked to. I can change this any time in Settings.';
  old := 'I’m happy for Familiar Strangers to keep these details to send me invites and news. I can ask to be removed at any time.';

  -- 1. the new columns: nullable, strangers may only add them (no read, no change), members get nothing
  begin
    if (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'signups'
        and column_name in ('hear_from', 'hear_from_text') and is_nullable = 'YES') = 2
       and has_column_privilege('anon', 'public.signups', 'hear_from', 'INSERT')
       and has_column_privilege('anon', 'public.signups', 'hear_from_text', 'INSERT')
       and not exists (select 1 from (values ('anon', 'SELECT'), ('anon', 'UPDATE'), ('authenticated', 'SELECT'),
                         ('authenticated', 'INSERT'), ('authenticated', 'UPDATE')) p(rl, pv), (values ('hear_from'), ('hear_from_text')) c(col)
                       where has_column_privilege(p.rl, 'public.signups', c.col, p.pv))
    then ok := ok + 1; else problems := problems || 'signups.hear_from / hear_from_text missing, not nullable, or granted wrong'::text; end if;
  exception when others then problems := problems || ('columns: ' || sqlerrm); end;

  -- 2. a stranger joins with only box 1 ticked; box 1 unticked (or no answer) is refused
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, hear_from, hear_from_text, utm)
    values ('Test', 'Zzjtwo', 'zzj2.only1@example.test', 'Lima', '{}', true, box1, false, box2, '{}');
    ok := ok + 1;
  exception when others then problems := problems || ('a sign-up with only box 1 ticked was refused: ' || sqlerrm); end;
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, hear_from, hear_from_text, utm)
    values ('Test', 'Zzjtwo', 'zzj2.both@example.test', 'Lima', '{}', true, box1, true, box2, '{}');
    ok := ok + 1;
  exception when others then problems := problems || ('a sign-up with both boxes ticked was refused: ' || sqlerrm); end;
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
    values ('Test', 'Zzjtwo', 'zzj2.oldpage@example.test', 'Lima', '{}', true, old, '{}');
    ok := ok + 1;
  exception when others then problems := problems || ('a sign-up from an old copy of the page was refused: ' || sqlerrm); end;
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, hear_from, hear_from_text, utm)
    values ('Test', 'Zzjtwo', 'zzj2.nobox1@example.test', 'Lima', '{}', false, box1, true, box2, '{}');
    problems := problems || 'a sign-up with box 1 unticked was taken'::text;
  exception when others then
    if sqlstate in ('23514', '23502') then ok := ok + 1; else problems := problems || ('box 1 unticked: ' || sqlerrm); end if;
  end;
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent_text, hear_from, hear_from_text, utm)
    values ('Test', 'Zzjtwo', 'zzj2.nobox1b@example.test', 'Lima', '{}', box1, true, box2, '{}');
    problems := problems || 'a sign-up with no box 1 answer was taken'::text;
  exception when others then
    if sqlstate in ('23514', '23502') then ok := ok + 1; else problems := problems || ('no box 1 answer: ' || sqlerrm); end if;
  end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 3. what each sign-up recorded: both answers and both wordings, and the consent rows they made
  begin
    if exists (select 1 from public.signups s where s.email = 'zzj2.only1@example.test'
               and s.consent and s.consent_text = box1 and s.hear_from = false and s.hear_from_text = box2)
       and exists (select 1 from public.signups s where s.email = 'zzj2.both@example.test' and s.hear_from and s.hear_from_text = box2)
       and exists (select 1 from public.signups s where s.email = 'zzj2.oldpage@example.test' and s.hear_from is null and s.hear_from_text is null)
    then ok := ok + 1; else problems := problems || 'a sign-up didn''t keep both answers and both wordings'::text; end if;
    -- box 2 unticked: invites and news off, in box 2's words, from the sign-up; nothing about reminders or all
    select jsonb_object_agg(c.scope, jsonb_build_object('granted', c.granted, 'source', c.source, 'wording', c.wording)) into j
    from public.email_consents c where lower(c.email) = 'zzj2.only1@example.test';
    if j = jsonb_build_object('invites', jsonb_build_object('granted', false, 'source', 'signup', 'wording', box2),
                              'news', jsonb_build_object('granted', false, 'source', 'signup', 'wording', box2))
       and (select count(*) from public.email_consents c where lower(c.email) = 'zzj2.only1@example.test') = 2
    then ok := ok + 1; else problems := problems || ('box 2 unticked made the wrong consent rows: ' || coalesce(j::text, 'none')); end if;
    -- box 2 ticked: on, in box 2's words
    select jsonb_object_agg(c.scope, jsonb_build_object('granted', c.granted, 'source', c.source, 'wording', c.wording)) into j
    from public.email_consents c where lower(c.email) = 'zzj2.both@example.test';
    if j = jsonb_build_object('invites', jsonb_build_object('granted', true, 'source', 'signup', 'wording', box2),
                              'news', jsonb_build_object('granted', true, 'source', 'signup', 'wording', box2))
       and (select count(*) from public.email_consents c where lower(c.email) = 'zzj2.both@example.test') = 2
    then ok := ok + 1; else problems := problems || ('box 2 ticked made the wrong consent rows: ' || coalesce(j::text, 'none')); end if;
    -- no box 2 answer (an old copy of the page): on, in the words it showed, as today
    select jsonb_object_agg(c.scope, jsonb_build_object('granted', c.granted, 'source', c.source, 'wording', c.wording)) into j
    from public.email_consents c where lower(c.email) = 'zzj2.oldpage@example.test';
    if j = jsonb_build_object('invites', jsonb_build_object('granted', true, 'source', 'signup', 'wording', old),
                              'news', jsonb_build_object('granted', true, 'source', 'signup', 'wording', old))
       and (select count(*) from public.email_consents c where lower(c.email) = 'zzj2.oldpage@example.test') = 2
    then ok := ok + 1; else problems := problems || ('an old page''s sign-up made the wrong consent rows: ' || coalesce(j::text, 'none')); end if;
  exception when others then problems := problems || ('sign-up rows: ' || sqlerrm); end;

  -- 4. members, through every door: Amy left box 2 unticked, Ben ticked it, Cy joined from an old copy of the page
  begin
    amy := pg_temp.test_member('zzj2.amy', 'Amy', p_hear_from => false);
  exception when others then problems := problems || ('a member with box 2 unticked couldn''t be made: ' || sqlerrm); end;
  begin
    ben := pg_temp.test_member('zzj2.ben', 'Ben');
    cy := pg_temp.test_member('zzj2.cy', 'Cy', p_hear_from => null);
  exception when others then problems := problems || ('members couldn''t be made: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);

  -- 5. Amy's Settings: invites off, news off, reminders on, all on; her two rows are hers now
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', amy, 'role', 'authenticated')::text, true);
    set local role authenticated; j := public.my_email_prefs(); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if j ->> 'invites' = 'false' and j ->> 'news' = 'false' and j ->> 'reminders' = 'true' and j ->> 'all' = 'true'
    then ok := ok + 1; else problems := problems || ('box 2 unticked: Settings show ' || coalesce(j::text, 'nothing')); end if;
    if (select count(*) from public.email_consents c where c.profile_id = amy and c.source = 'signup' and not c.granted
        and c.scope in ('invites', 'news') and c.wording = box2) = 2
    then ok := ok + 1; else problems := problems || 'box 2 unticked: the sign-up''s rows aren''t linked to the member'::text; end if;
  exception when others then problems := problems || ('Amy''s Settings: ' || sqlerrm); end;
  reset role;

  -- 6. the one check for Amy: no invites or announcements by email; reminders and every functional email still go
  begin
    if private.send_verdict(amy, null, 'person', ben, 'invites', 'email') = 'off'
       and private.send_verdict(amy, null, 'person', ben, 'news', 'email') = 'off'
       and private.send_verdict(amy, null, null, null, 'reminders', 'email') = 'ok'
       and private.send_verdict(amy, null, null, null, 'sign_in', 'email') = 'ok'
       and private.send_verdict(amy, null, null, null, 'welcome', 'email') = 'ok'
       and private.send_verdict(amy, null, null, null, 'email_confirm', 'email') = 'ok'
       and private.send_verdict(null, 'zzj2.amy@example.test', null, null, 'signup_thanks', 'email') = 'ok'
       and private.send_verdict(null, 'zzj2.amy@example.test', null, null, 'wire_approval', 'email') = 'ok'
       and private.send_verdict(null, 'zzj2.amy@example.test', null, null, 'wire_claim', 'email') = 'ok'
       -- a guest invite to her address is her own rule too
       and private.send_verdict(null, 'zzj2.amy@example.test', 'person', ben, 'invites', 'email') = 'off'
    then ok := ok + 1; else problems := problems || 'box 2 unticked: the one check answers wrong'::text; end if;
  exception when others then problems := problems || ('the check for Amy: ' || sqlerrm); end;

  -- 7. Amy turns invites on in Settings, and then gets them (news stays off)
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', amy, 'role', 'authenticated')::text, true);
    set local role authenticated; perform public.set_email_kind('invites', true); j := public.my_email_prefs(); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if j ->> 'invites' = 'true' and j ->> 'news' = 'false'
       and private.send_verdict(amy, null, 'person', ben, 'invites', 'email') = 'ok'
       and private.send_verdict(amy, null, 'person', ben, 'news', 'email') = 'off'
    then ok := ok + 1; else problems := problems || ('Amy turned invites on and still doesn''t get them: ' || coalesce(j::text, 'nothing')); end if;
  exception when others then problems := problems || ('Amy turns invites on: ' || sqlerrm); end;
  reset role;

  -- 8. Ben (ticked) and Cy (old page): as today, everything on
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', ben, 'role', 'authenticated')::text, true);
    set local role authenticated; jb := public.my_email_prefs(); reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', cy, 'role', 'authenticated')::text, true);
    set local role authenticated; jc := public.my_email_prefs(); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if jb ->> 'invites' = 'true' and jb ->> 'news' = 'true' and jb ->> 'reminders' = 'true' and jb ->> 'all' = 'true'
       and private.send_verdict(ben, null, 'person', cy, 'invites', 'email') = 'ok'
       and private.send_verdict(ben, null, 'person', cy, 'news', 'email') = 'ok'
       and (select count(*) from public.email_consents c where c.profile_id = ben and c.source = 'signup' and c.granted and c.wording = box2) = 2
    then ok := ok + 1; else problems := problems || ('box 2 ticked: not as today: ' || coalesce(jb::text, 'nothing')); end if;
    if jc ->> 'invites' = 'true' and jc ->> 'news' = 'true' and jc ->> 'reminders' = 'true' and jc ->> 'all' = 'true'
       and private.send_verdict(cy, null, 'person', ben, 'invites', 'email') = 'ok'
       and private.send_verdict(cy, null, 'person', ben, 'news', 'email') = 'ok'
       and (select count(*) from public.email_consents c where c.profile_id = cy and c.source = 'signup' and c.granted and c.wording = old) = 2
    then ok := ok + 1; else problems := problems || ('an old page''s member: not as today: ' || coalesce(jc::text, 'nothing')); end if;
  exception when others then problems := problems || ('Ben and Cy: ' || sqlerrm); end;
  reset role;

  -- 9. existing members and sign-ups are unchanged
  begin
    select md5(coalesce(string_agg(concat_ws('|', c.id, c.profile_id, c.email, c.scope, c.granted, c.source, c.wording, c.created_at), ',' order by c.id), ''))
      into h1 from public.email_consents c where c.id <= mx;
    select md5(coalesce(string_agg(concat_ws('|', s.id, s.email, s.consent, s.consent_text, s.approved, s.created_at), ',' order by s.id), ''))
      into hs1 from public.signups s where s.email not like 'zzj2.%';
    -- box 2's words on existing sign-ups: none on a database that didn't have the migration; where it had it (sign-ups
    -- made through the two-box form have them), the same as before this run
    select md5(coalesce(string_agg(concat_ws('|', s.id, s.hear_from_text), ',' order by s.id), ''))
      into ht1 from public.signups s where s.email not like 'zzj2.%';
    if h1 = h0 and hs1 = hs0
       and ((had_col and ht1 = ht0)
            or (not had_col and not exists (select 1 from public.signups s where s.email not like 'zzj2.%' and s.hear_from_text is not null)))
    then ok := ok + 1; else problems := problems || 'existing consent rows or sign-ups changed'::text; end if;
  exception when others then problems := problems || ('existing rows: ' || sqlerrm); end;

  -- 9b. existing sign-ups have both boxes ticked: hear_from true, no words of box 2, and their consent rows as they were
  begin
    if had_col then
      skipped := skipped || 'existing sign-ups ticked: the database already had the migration'::text;
    elsif exists (select 1 from public.signups s where s.email = 'zzj2.pre@example.test' and s.hear_from and s.hear_from_text is null)
       and not exists (select 1 from public.signups s where s.email not like 'zzj2.%' and s.hear_from is not true)
    then ok := ok + 1; else problems := problems || 'existing sign-ups don''t all have box 2 ticked'::text; end if;
    -- their consent rows: the two from the sign-up and the Settings "off", nothing added (the fingerprint above covers content)
    if (select count(*) from public.email_consents c where c.profile_id = pre) = 3 then ok := ok + 1;
    else problems := problems || 'the existing member''s consent rows changed in number'::text; end if;
  exception when others then problems := problems || ('existing sign-ups ticked: ' || sqlerrm); end;

  -- 9c. the existing member who turned invites off keeps them off; news stays on
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', pre, 'role', 'authenticated')::text, true);
    set local role authenticated; jp := public.my_email_prefs(); reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if jp ->> 'invites' = 'false' and jp ->> 'news' = 'true'
       and private.send_verdict(pre, null, 'person', ben, 'invites', 'email') = 'off'
       and private.send_verdict(pre, null, 'person', ben, 'news', 'email') = 'ok'
    then ok := ok + 1; else problems := problems || ('the existing member''s own choice changed: ' || coalesce(jp::text, 'nothing')); end if;
  exception when others then problems := problems || ('existing member''s choice: ' || sqlerrm); end;
  reset role;

-- migration again

  -- 10. after the migration runs a second time: nothing existing or new changed, the grants hold
  begin
    select md5(coalesce(string_agg(concat_ws('|', c.id, c.profile_id, c.email, c.scope, c.granted, c.source, c.wording, c.created_at), ',' order by c.id), ''))
      into h1 from public.email_consents c where c.id <= mx;
    select md5(coalesce(string_agg(concat_ws('|', s.id, s.email, s.consent, s.consent_text, s.approved, s.created_at), ',' order by s.id), ''))
      into hs1 from public.signups s where s.email not like 'zzj2.%';
    if h1 = h0 and hs1 = hs0
       and (select count(*) from public.email_consents c where c.profile_id = amy) = 3
       and (select count(*) from public.email_consents c where c.profile_id = pre) = 3
       and private.send_verdict(pre, null, 'person', ben, 'invites', 'email') = 'off'
       and private.send_verdict(amy, null, 'person', ben, 'news', 'email') = 'off'
       and has_column_privilege('anon', 'public.signups', 'hear_from', 'INSERT')
       and not has_column_privilege('anon', 'public.signups', 'hear_from', 'SELECT')
    then ok := ok + 1; else problems := problems || 'running the migration twice changed something'::text; end if;
  exception when others then problems := problems || ('twice: ' || sqlerrm); end;
  -- a second run also ticks a later sign-up from an old cached page, as signups_consent already treats it
  begin
    if had_col then skipped := skipped || 'second run ticks a later old-page sign-up: the database already had the migration'::text;
    elsif exists (select 1 from public.signups s where s.email = 'zzj2.oldpage@example.test' and s.hear_from and s.hear_from_text is null)
    then ok := ok + 1; else problems := problems || 'a second run didn''t tick a later old-page sign-up'::text; end if;
  exception when others then problems := problems || ('second run: ' || sqlerrm); end;
