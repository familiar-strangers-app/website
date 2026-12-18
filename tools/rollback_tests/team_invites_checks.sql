-- Checks for 20261211233538_team_invites.sql (ticket 12, review fixes B 4): joining a business's team needs a yes.
-- People: Ada (admin of Zzti Records), Tom (on its team, with a work face for it), Mia, Max and Mel (invited), Otto
-- (took himself out of the business), Stan (stopped it), Xia (admin of another business), Pia and Pol (Tom's contacts
-- through the business's work face), Quy and Qin (Tom's own contacts). Covered: no direct joining, leaving or moving a
-- team row, as a member, as another business's admin and as the business's own admin; an invite changes nothing until
-- it's accepted; accept, decline and withdraw are kept as dated rows; who can't be invited; the business network shows
-- only introductions made through the business; leaving and removing; making a business still makes its first admin;
-- the migration changes no existing team row; strangers can call none of it.
-- Every check catches its own error, so run without the migration (see the report) it lists what fails instead of
-- stopping at the first.
-- 04: still uses a write to the table group_optouts (the views are read-only).
-- declare: a uuid; t uuid; m uuid; m2 uuid; m3 uuid; o uuid; s uuid; x uuid; p1 uuid; p2 uuid; q1 uuid; q2 uuid; bz uuid; bx uuid; bn uuid; wf uuid; inv uuid; inv2 uuid; inv3 uuid; j jsonb; cnt int; cl_a text; cl_t text; cl_m text; cl_m2 text; cl_m3 text; cl_x text; nh text; pa uuid; pt uuid; pb uuid; bx2 uuid; inv4 uuid; inv5 uuid; cl_p2 text; cl_q1 text; cl_q2 text; cl_x2 text; r1 uuid; r2 uuid; r3 uuid; r4 uuid; c1 uuid; c2 uuid; c3 uuid; inv6 uuid; inv7 uuid; cl_r1 text; cl_r2 text; cl_r3 text;
-- before:
  -- a team as it is today, made before the migration: its admin (by the creator trigger) and a teammate added directly
  pa := gen_random_uuid(); pt := gen_random_uuid();
  perform set_config('request.jwt.claims', '{}', true);
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', 'zzti.' || v.k || '@example.test', now(), '{}', '{}', now(), now()
  from (values (pa, 'pa'), (pt, 'pt')) v(id, k);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  select v.id, 'zzti_' || substr(replace(v.id::text, '-', ''), 1, 10), 'Pre', 'Zztiqa', 'Lima', 'Writer', false, 'en' from (values (pa), (pt)) v(id);
  insert into public.businesses (name, handle, created_by) values ('Zzti Before', 'zzti' || substr(md5(random()::text), 1, 8), pa) returning id into pb;
  insert into public.business_members (business_id, profile_id, role, title) values (pb, pt, 'team', 'Old role');
-- end before

  -- 0. the migration changed no existing team row (counted in this transaction, before the test's own rows)
  if coalesce((select n_tup_del + n_tup_upd from pg_stat_xact_user_tables where relid = 'public.business_members'::regclass), 0) = 0
     and exists (select 1 from public.business_members where business_id = pb and profile_id = pa and role = 'admin')
     and exists (select 1 from public.business_members where business_id = pb and profile_id = pt and role = 'team' and title = 'Old role')
  then ok := ok + 1; else problems := problems || 'the migration changed or removed existing team rows'::text; end if;

  a := gen_random_uuid(); t := gen_random_uuid(); m := gen_random_uuid(); m2 := gen_random_uuid(); m3 := gen_random_uuid();
  o := gen_random_uuid(); s := gen_random_uuid(); x := gen_random_uuid(); p1 := gen_random_uuid(); p2 := gen_random_uuid();
  q1 := gen_random_uuid(); q2 := gen_random_uuid();
  perform set_config('request.jwt.claims', '{}', true);   -- setup rows are written by nobody signed in
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', 'zzti.' || v.k || '@example.test', now(), '{}', '{}', now(), now()
  from (values (a, 'a'), (t, 't'), (m, 'm'), (m2, 'm2'), (m3, 'm3'), (o, 'o'), (s, 's'), (x, 'x'), (p1, 'p1'), (p2, 'p2'), (q1, 'q1'), (q2, 'q2')) v(id, k);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  select v.id, 'zzti_' || substr(replace(v.id::text, '-', ''), 1, 10), v.fn, 'Zztiqa', 'Lima', 'Writer', false, 'en'
  from (values (a, 'Ada'), (t, 'Tom'), (m, 'Mia'), (m2, 'Max'), (m3, 'Mel'), (o, 'Otto'), (s, 'Stan'), (x, 'Xia'),
               (p1, 'Pia'), (p2, 'Pol'), (q1, 'Quy'), (q2, 'Qin')) v(id, fn);
  insert into public.businesses (name, handle, created_by) values ('Zzti Records', 'zzti' || substr(md5(random()::text), 1, 8), a) returning id into bz;
  insert into public.businesses (name, handle, created_by) values ('Zzti Other', 'zzti' || substr(md5(random()::text), 1, 8), x) returning id into bx;
  insert into public.business_members (business_id, profile_id, role) values (bz, t, 'team') on conflict do nothing;
  insert into public.group_optouts (profile_id, business_id) values (o, bz);   -- Otto took himself out
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values (s, 'business', bz, 'invites', 'muted', 'settings');
  insert into public.work_emails (profile_id, email, business_id) values (t, 'tom.zzti@example.test', bz) returning id into wf;
  insert into public.connections (requester, addressee, status, source, accepted_at, face_id, face_owner) values
    (p1, t, 'accepted', 'scan', now(), wf, t), (t, p2, 'accepted', 'app', now(), wf, t),
    (t, q1, 'accepted', 'app', now(), null, null), (q2, t, 'accepted', 'app', now(), null, null);
  insert into public.introductions (introducer, person_a, person_b) values (t, p1, p2), (t, q1, q2);
  cl_a := json_build_object('sub', a, 'role', 'authenticated')::text; cl_t := json_build_object('sub', t, 'role', 'authenticated')::text;
  cl_m := json_build_object('sub', m, 'role', 'authenticated')::text; cl_m2 := json_build_object('sub', m2, 'role', 'authenticated')::text;
  cl_m3 := json_build_object('sub', m3, 'role', 'authenticated')::text; cl_x := json_build_object('sub', x, 'role', 'authenticated')::text;
  if exists (select 1 from public.business_members where business_id = bz and profile_id = a and role = 'admin')
  then ok := ok + 1; else problems := problems || 'premise: the business''s creator isn''t its admin'::text; end if;

  -- 1. grants: no direct insert or delete on the team table, update only of the role; the invites table closed
  if not has_table_privilege('authenticated', 'public.business_members', 'INSERT') and not has_table_privilege('authenticated', 'public.business_members', 'DELETE')
     and not has_column_privilege('authenticated', 'public.business_members', 'profile_id', 'UPDATE')
     and not has_column_privilege('authenticated', 'public.business_members', 'business_id', 'UPDATE')
     and not has_column_privilege('authenticated', 'public.business_members', 'title', 'UPDATE')
     and has_column_privilege('authenticated', 'public.business_members', 'role', 'UPDATE')
     and has_table_privilege('authenticated', 'public.business_members', 'SELECT')
  then ok := ok + 1; else problems := problems || 'business_members grants: members can still insert, delete or move a team row'::text; end if;
  begin
    if (select relrowsecurity from pg_class where oid = 'public.team_invites'::regclass)
       and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'team_invites' and grantee in ('anon', 'authenticated', 'PUBLIC'))
       and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'team_invites' and grantee in ('anon', 'authenticated', 'PUBLIC'))
       and (select count(*) from pg_index ix join pg_attribute at on at.attrelid = ix.indrelid and at.attnum = ix.indkey[0]
            where ix.indrelid = 'public.team_invites'::regclass and at.attname in ('business_id', 'profile_id', 'invited_by', 'answered_by')) >= 4
    then ok := ok + 1; else problems := problems || 'team_invites: not closed, or a foreign key without an index'::text; end if;
  exception when others then problems := problems || ('team_invites table: ' || sqlerrm); end;

  -- 2. "can't": joining a team directly, as a member, as another business's admin, and as the business's own admin
  begin
    perform set_config('request.jwt.claims', cl_m, true); set local role authenticated;
    insert into public.business_members (business_id, profile_id, role) values (bz, m, 'team');
    problems := problems || 'a member put themselves on a team directly'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('member insert: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    insert into public.business_members (business_id, profile_id, role) values (bz, m, 'team');
    problems := problems || 'another business''s admin put someone on a team'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('other admin insert: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    insert into public.business_members (business_id, profile_id, role) values (bz, m, 'team');
    problems := problems || 'an admin put someone on the team without asking'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('admin insert: ' || sqlerrm); end;
  reset role;
  begin   -- the other door: moving an existing row to someone else
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    update public.business_members set profile_id = m where business_id = bz and profile_id = t;
    problems := problems || 'an admin moved a team place to someone else'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('admin move: ' || sqlerrm); end;
  reset role;
  begin   -- Make admin / Remove admin still work (the screen in main uses it)
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    update public.business_members set role = 'admin' where business_id = bz and profile_id = t;
    update public.business_members set role = 'team' where business_id = bz and profile_id = t;
    get diagnostics cnt = row_count;
    reset role;
    if cnt = 1 then ok := ok + 1; else problems := problems || 'Make admin stopped working'::text; end if;
  exception when others then problems := problems || ('Make admin: ' || sqlerrm); end;
  reset role;

  -- 3. inviting: nothing changes until the answer
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    j := public.team_invite(bz, m, '  Booker  ');
    inv := (j ->> 'id')::uuid;
    reset role;
    if j ->> 'status' = 'invited' and inv is not null
       and not exists (select 1 from public.business_members where business_id = bz and profile_id = m)
       and exists (select 1 from public.team_invites i where i.id = inv and i.invited_by = a and i.title = 'Booker' and i.answer is null and i.created_at <= now())
       and exists (select 1 from public.notifications n where n.profile_id = m and n.kind = 'team_invite' and n.business_id = bz and n.actor = a and n.detail ->> 'invite' = inv::text)
    then ok := ok + 1; else problems := problems || ('invite: ' || coalesce(j::text, 'null')); end if;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    j := public.business_network(bz);
    if not exists (select 1 from jsonb_array_elements(j -> 'people') e where e ->> 'id' = m::text)
       and public.team_invite(bz, m, 'Again') ->> 'status' = 'waiting'
       and jsonb_array_length(public.team_invites_waiting(bz)) = 1
    then ok := ok + 1; else problems := problems || 'an invited member showed in the business network, or a second invite was made'::text; end if;
    reset role;
    perform set_config('request.jwt.claims', cl_m, true); set local role authenticated;
    j := public.my_team_invites();
    reset role;
    if jsonb_array_length(j) = 1 and j -> 0 ->> 'title' = 'Booker' and j -> 0 ->> 'business_id' = bz::text and j -> 0 ->> 'invited_by' = 'Ada Zztiqa'
    then ok := ok + 1; else problems := problems || ('my_team_invites: ' || j::text); end if;
  exception when others then problems := problems || ('inviting: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    perform public.team_invite(bz, m2, null);
    problems := problems || 'another business''s admin invited someone to this team'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('other admin invite: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_t, true); set local role authenticated;
    perform public.team_invite(bz, m2, null);
    problems := problems || 'a team member who isn''t an admin invited someone'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('team member invite: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_t, true); set local role authenticated;
    perform public.team_invite_answer(inv, true);
    problems := problems || 'someone answered another member''s invite'::text;
  exception when no_data_found then ok := ok + 1; when others then problems := problems || ('answer as someone else: ' || sqlerrm); end;
  reset role;

  -- 4. decline: kept as a dated row; not on the team; no new invite for 30 days
  begin
    perform set_config('request.jwt.claims', cl_m, true); set local role authenticated;
    j := public.team_invite_answer(inv, false);
    reset role;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    nh := public.team_invite(bz, m, 'Booker') ->> 'status';   -- asked again within 30 days
    reset role;
    if j ->> 'status' = 'declined' and nh = 'unavailable'
       and exists (select 1 from public.team_invites i where i.id = inv and i.answer = 'declined' and i.answered_by = m and i.answered_at is not null)
       and not exists (select 1 from public.business_members where business_id = bz and profile_id = m)
    then ok := ok + 1; else problems := problems || ('decline: ' || coalesce(j::text, 'null') || ', again: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('declining: ' || sqlerrm); end;
  reset role;

  -- 5. accept: on the team, as 'team', with the proposed role; answering twice changes nothing
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    inv2 := (public.team_invite(bz, m2, 'Sound') ->> 'id')::uuid;
    reset role;
    perform set_config('request.jwt.claims', cl_m2, true); set local role authenticated;
    j := public.team_invite_answer(inv2, true);
    if public.team_invite_answer(inv2, false) ->> 'status' <> 'accepted' then problems := problems || 'a second answer changed an accepted invite'::text; end if;
    reset role;
    if j ->> 'status' = 'accepted'
       and exists (select 1 from public.business_members where business_id = bz and profile_id = m2 and role = 'team' and title = 'Sound')
       and exists (select 1 from public.team_invites i where i.id = inv2 and i.answer = 'accepted' and i.answered_at is not null)
       and not exists (select 1 from public.notifications n where n.profile_id = m2 and n.kind = 'team_invite' and n.seen_at is null)
    then ok := ok + 1; else problems := problems || ('accept: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('accepting: ' || sqlerrm); end;
  reset role;

  -- 6. withdraw: kept as a dated row; the member's answer comes too late
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    inv3 := (public.team_invite(bz, m3, null) ->> 'id')::uuid;
    j := public.team_invite_withdraw(inv3);
    reset role;
    perform set_config('request.jwt.claims', cl_m3, true); set local role authenticated;
    if j ->> 'status' = 'withdrawn' and public.team_invite_answer(inv3, true) ->> 'status' = 'withdrawn'
       and jsonb_array_length(public.my_team_invites()) = 0 then ok := ok + 1;
    else problems := problems || 'withdraw: the invite could still be accepted'::text; end if;
    reset role;
    if not exists (select 1 from public.business_members where business_id = bz and profile_id = m3)
       and exists (select 1 from public.team_invites i where i.id = inv3 and i.answer = 'withdrawn' and i.answered_by = a)
    then ok := ok + 1; else problems := problems || 'withdraw: on the team, or the row wasn''t kept'::text; end if;
  exception when others then problems := problems || ('withdrawing: ' || sqlerrm); end;
  reset role;

  -- 7. "can't": someone who took themselves out, or stopped the business, can't be invited; nor can you invite yourself
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    if public.team_invite(bz, o, null) ->> 'status' = 'unavailable' and public.team_invite(bz, s, null) ->> 'status' = 'unavailable'
       and public.team_invite(bz, a, null) ->> 'status' = 'unavailable' and public.team_invite(bz, t, null) ->> 'status' = 'on_team'
    then ok := ok + 1; else problems := problems || 'someone who took themselves out or stopped the business was invited'::text; end if;
    reset role;
    if not exists (select 1 from public.team_invites where business_id = bz and profile_id in (o, s, a))
       and not exists (select 1 from public.notifications where profile_id in (o, s) and kind = 'team_invite')
    then ok := ok + 1; else problems := problems || 'a refused invite left a row or a note'::text; end if;
  exception when others then problems := problems || ('took themselves out: ' || sqlerrm); end;
  reset role;

  -- 8. "can't": the business network shows only introductions made through the business
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    j := public.business_network(bz);
    reset role;
    if exists (select 1 from jsonb_array_elements(j -> 'intros') e where e ->> 'by' = t::text and e ->> 'a' = p1::text and e ->> 'b' = p2::text)
    then ok := ok + 1; else problems := problems || 'an introduction made through the business is missing'::text; end if;
    if not exists (select 1 from jsonb_array_elements(j -> 'intros') e where e ->> 'a' in (q1::text, q2::text) or e ->> 'b' in (q1::text, q2::text))
    then ok := ok + 1; else problems := problems || 'an admin can read a team member''s other introductions'::text; end if;
  exception when others then problems := problems || ('business network: ' || sqlerrm); end;
  reset role;

  -- 9. leaving and removing go through functions; no direct delete; the last admin stays
  begin
    perform set_config('request.jwt.claims', cl_m2, true); set local role authenticated;
    delete from public.business_members where business_id = bz and profile_id = m2;
    problems := problems || 'a member left a team by a direct delete'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('direct delete: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_m2, true); set local role authenticated;
    j := public.team_leave(bz);
    reset role;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    nh := public.team_leave(bz) ->> 'status';   -- the last admin can't leave
    nh := nh || ' ' || (public.team_remove(bz, t) ->> 'status');
    reset role;
    if j ->> 'status' = 'left' and nh = 'last_admin removed'
       and not exists (select 1 from public.business_members where business_id = bz and profile_id = m2)
       and exists (select 1 from public.business_members where business_id = bz and profile_id = a and role = 'admin')
       and not exists (select 1 from public.business_members where business_id = bz and profile_id = t)
    then ok := ok + 1; else problems := problems || ('leave or remove: ' || coalesce(j::text, 'null') || ', admin: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('leaving: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    perform public.team_remove(bz, a);
    problems := problems || 'another business''s admin removed someone'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('other admin remove: ' || sqlerrm); end;
  reset role;

  -- 10. making a business still makes its creator the first admin, without an invite
  begin
    nh := 'zzti' || substr(md5(random()::text), 1, 8);
    perform set_config('request.jwt.claims', cl_m, true); set local role authenticated;
    insert into public.businesses (name, handle, created_by) values ('Zzti Mia band', nh, m) returning id into bn;
    reset role;
    if exists (select 1 from public.business_members where business_id = bn and profile_id = m and role = 'admin')
       and private.may_make_business(m) then ok := ok + 1;
    else problems := problems || 'making a business no longer makes its admin'::text; end if;
  exception when others then problems := problems || ('making a business: ' || sqlerrm); end;
  reset role;
  begin   -- someone else's name on a new business is still refused
    perform set_config('request.jwt.claims', cl_m, true); set local role authenticated;
    insert into public.businesses (name, handle, created_by) values ('Zzti fake', 'zzti' || substr(md5(random()::text), 1, 8), a);
    problems := problems || 'a business was made in someone else''s name'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('business in another name: ' || sqlerrm); end;
  reset role;

  -- 11. strangers can call none of it; members can call the public ones; the helpers stay private
  begin
    if (select bool_and(has_function_privilege('authenticated', fn::regprocedure, 'execute') and not has_function_privilege('anon', fn::regprocedure, 'execute'))
        from unnest(array['public.team_invite(uuid,uuid,text)', 'public.team_invite_withdraw(uuid)', 'public.team_invites_waiting(uuid)',
                          'public.my_team_invites()', 'public.team_invite_answer(uuid,boolean)', 'public.team_leave(uuid)', 'public.team_remove(uuid,uuid)']) fn)
       and not has_function_privilege('authenticated', 'private.team_place_end(uuid,uuid,text)', 'execute')
       and not has_function_privilege('anon', 'private.may_make_business(uuid)', 'execute')
    then ok := ok + 1; else problems := problems || 'function grants'::text; end if;
  exception when others then problems := problems || ('function grants: ' || sqlerrm); end;
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    perform public.my_team_invites();
    problems := problems || 'a stranger called my_team_invites'::text;
  exception when insufficient_privilege then ok := ok + 1; when others then problems := problems || ('stranger: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- Review round (13 to 17)
  cl_p2 := json_build_object('sub', p2, 'role', 'authenticated')::text; cl_q1 := json_build_object('sub', q1, 'role', 'authenticated')::text;
  cl_q2 := json_build_object('sub', q2, 'role', 'authenticated')::text;

  -- 13. no invite spam: a withdrawn invite's note goes, and no new invite for 7 days; leaving blocks one for 30 days;
  --     being taken off the team doesn't
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    nh := (public.team_invite(bz, m3, null) ->> 'status');                         -- withdrawn in 6.
    nh := nh || ' ' || (public.team_invite(bz, m2, null) ->> 'status');           -- left in 9.
    nh := nh || ' ' || (public.team_invite(bz, t, null) ->> 'status');            -- removed in 9.
    reset role;
    if nh = 'unavailable unavailable invited'
       and not exists (select 1 from public.notifications where profile_id = m3 and kind = 'team_invite')
       and exists (select 1 from public.team_places_ended e where e.business_id = bz and e.profile_id = m2 and e.how = 'left' and e.ended_by = m2)
       and exists (select 1 from public.team_places_ended e where e.business_id = bz and e.profile_id = t and e.how = 'removed' and e.ended_by = a)
    then ok := ok + 1; else problems := problems || ('re-invite limits: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('re-invite limits: ' || sqlerrm); end;
  reset role;

  -- 13b. 20 invites a day per business and per inviter, with their own answer
  begin
    insert into public.team_invites (business_id, profile_id, invited_by, answer, answered_at)
    select bx, q1, null, 'withdrawn', now() from generate_series(1, 20);
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    nh := public.team_invite(bx, m, null) ->> 'status';
    reset role;
    insert into public.businesses (name, handle, created_by) values ('Zzti Other two', 'zzti' || substr(md5(random()::text), 1, 8), x) returning id into bx2;
    insert into public.team_invites (business_id, profile_id, invited_by, answer, answered_at)
    select bx, q1, x, 'withdrawn', now() from generate_series(1, 20);   -- Xia's own count (bx is full already)
    perform set_config('request.jwt.claims', cl_x, true); set local role authenticated;
    nh := nh || ' ' || (public.team_invite(bx2, m, null) ->> 'status');
    reset role;
    if nh = 'daily_limit daily_limit' and not exists (select 1 from public.team_invites where profile_id = m and business_id in (bx, bx2))
    then ok := ok + 1; else problems := problems || ('daily limit: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('daily limit: ' || sqlerrm); end;
  reset role;

  -- 14. an invite older than 30 days, or from someone no longer an admin there, can't be accepted and isn't listed
  begin
    insert into public.team_invites (business_id, profile_id, invited_by, title, created_at)
    values (bz, q1, a, 'Old', now() - interval '31 days') returning id into inv4;
    insert into public.business_members (business_id, profile_id, role) values (bz, p2, 'admin');   -- a second admin (setup)
    perform set_config('request.jwt.claims', cl_p2, true); set local role authenticated;
    inv5 := (public.team_invite(bz, q2, 'Late') ->> 'id')::uuid;
    reset role;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    update public.business_members set role = 'team' where business_id = bz and profile_id = p2;   -- Pol is no longer admin
    j := public.team_invites_waiting(bz);
    reset role;
    perform set_config('request.jwt.claims', cl_q1, true); set local role authenticated;
    nh := (select count(*)::text from jsonb_array_elements(public.my_team_invites()));
    nh := nh || ' ' || (public.team_invite_answer(inv4, true) ->> 'status');
    reset role;
    perform set_config('request.jwt.claims', cl_q2, true); set local role authenticated;
    nh := nh || ' ' || (select count(*)::text from jsonb_array_elements(public.my_team_invites()));
    nh := nh || ' ' || (public.team_invite_answer(inv5, true) ->> 'status');
    reset role;
    if inv5 is not null and nh = '0 expired 0 expired'
       and not exists (select 1 from jsonb_array_elements(j) e where e ->> 'id' in (inv4::text, inv5::text))
       and not exists (select 1 from public.business_members where business_id = bz and profile_id in (q1, q2))
       and (select count(*) from public.team_invites where id in (inv4, inv5) and answer = 'expired' and answered_at is not null) = 2
    then ok := ok + 1; else problems := problems || ('stale invites: ' || coalesce(nh, 'null') || ' ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('stale invites: ' || sqlerrm); end;
  reset role;

  -- 15. a business keeps an admin: the last admin can't take their own role away; account deletion isn't blocked
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    update public.business_members set role = 'team' where business_id = bz and profile_id = a;
    reset role;
    problems := problems || 'the last admin made themselves team'::text;
  exception when check_violation then ok := ok + 1; when others then problems := problems || ('last admin: ' || sqlerrm); end;
  reset role;
  begin
    perform set_config('request.jwt.claims', '{}', true);
    -- Pre (pt) becomes the only admin of "Zzti Before" (done by nobody signed in, so the trigger lets it be), then
    -- deletes their account: the cascade takes the team row. (Its creator, pa, can't be deleted here: businesses.created_by
    -- is not null with on delete set null, the deletion tickets' problem, not this one's.)
    update public.business_members set role = 'admin' where business_id = pb and profile_id = pt;
    delete from public.business_members where business_id = pb and profile_id = pa;
    delete from auth.users where id = pt;
    if not exists (select 1 from public.business_members where profile_id = pt) then ok := ok + 1;
    else problems := problems || 'deleting the last admin''s account left their team row'::text; end if;
  exception when others then problems := problems || ('deleting the last admin''s account: ' || sqlerrm); end;

  -- 16. a follower who only turned event invites off can still be invited; a real stop still can't
  begin
    insert into public.business_follows (business_id, profile_id) values (bz, p1);
    update public.business_follows set event_invites = false where business_id = bz and profile_id = p1;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    nh := public.team_invite(bz, p1, null) ->> 'status';
    nh := nh || ' ' || (public.team_invite(bz, s, null) ->> 'status');
    reset role;
    if nh = 'invited unavailable' then ok := ok + 1; else problems := problems || ('follower with event invites off: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('follower with event invites off: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- Re-check round (18 to 21): new people Ria, Rex (owns three businesses), Roz, Rob
  r1 := gen_random_uuid(); r2 := gen_random_uuid(); r3 := gen_random_uuid(); r4 := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', 'zzti.' || v.k || '@example.test', now(), '{}', '{}', now(), now()
  from (values (r1, 'r1'), (r2, 'r2'), (r3, 'r3'), (r4, 'r4')) v(id, k);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  select v.id, 'zzti_' || substr(replace(v.id::text, '-', ''), 1, 10), v.fn, 'Zztiqa', 'Lima', 'Writer', false, 'en'
  from (values (r1, 'Ria'), (r2, 'Rex'), (r3, 'Roz'), (r4, 'Rob')) v(id, fn);
  cl_r1 := json_build_object('sub', r1, 'role', 'authenticated')::text; cl_r2 := json_build_object('sub', r2, 'role', 'authenticated')::text;
  cl_r3 := json_build_object('sub', r3, 'role', 'authenticated')::text;
  update public.business_members set role = 'admin' where business_id = bz and profile_id = p2;   -- Pol is admin again (setup)

  -- 18. expired is final: an invite from an admin who is demoted closes at once (note gone) and stays closed when
  --     they're made admin again
  begin
    perform set_config('request.jwt.claims', cl_p2, true); set local role authenticated;
    inv6 := (public.team_invite(bz, r1, null) ->> 'id')::uuid;
    reset role;
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    update public.business_members set role = 'team' where business_id = bz and profile_id = p2;
    reset role;
    nh := coalesce((select answer from public.team_invites where id = inv6), 'open')
      || ' ' || (select count(*)::text from public.notifications where profile_id = r1 and kind = 'team_invite');
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    update public.business_members set role = 'admin' where business_id = bz and profile_id = p2;
    reset role;
    perform set_config('request.jwt.claims', cl_r1, true); set local role authenticated;
    nh := nh || ' ' || (select count(*)::text from jsonb_array_elements(public.my_team_invites()));
    nh := nh || ' ' || (public.team_invite_answer(inv6, true) ->> 'status');
    reset role;
    if inv6 is not null and nh = 'expired 0 0 expired' and not exists (select 1 from public.business_members where business_id = bz and profile_id = r1)
    then ok := ok + 1; else problems := problems || ('expired is final: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('expired is final: ' || sqlerrm); end;
  reset role;

  -- 19. demote dodge: after an invite closed because its sender was demoted, another admin waits 7 days too
  begin
    perform set_config('request.jwt.claims', cl_a, true); set local role authenticated;
    nh := public.team_invite(bz, r1, null) ->> 'status';
    reset role;
    if nh = 'unavailable' and (select count(*) from public.notifications where profile_id = r1 and kind = 'team_invite') = 0
    then ok := ok + 1; else problems := problems || ('demote dodge: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('demote dodge: ' || sqlerrm); end;
  reset role;

  -- 20. across businesses: one inviter, at most 2 open invites to one member; none for 30 days after a decline from
  --     them; and none at all if the member muted them as a person
  begin
    insert into public.businesses (name, handle, created_by) values ('Zzti Rex one', 'zzti' || substr(md5(random()::text), 1, 8), r2) returning id into c1;
    insert into public.businesses (name, handle, created_by) values ('Zzti Rex two', 'zzti' || substr(md5(random()::text), 1, 8), r2) returning id into c2;
    insert into public.businesses (name, handle, created_by) values ('Zzti Rex three', 'zzti' || substr(md5(random()::text), 1, 8), r2) returning id into c3;
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values (r4, 'person', r2, 'invites', 'muted', 'settings');
    perform set_config('request.jwt.claims', cl_r2, true); set local role authenticated;
    inv7 := (public.team_invite(c1, r3, null) ->> 'id')::uuid;
    nh := (public.team_invite(c2, r3, null) ->> 'status');
    nh := nh || ' ' || (public.team_invite(c3, r3, null) ->> 'status');
    reset role;
    perform set_config('request.jwt.claims', cl_r3, true); set local role authenticated;
    perform public.team_invite_answer(inv7, false);
    reset role;
    perform set_config('request.jwt.claims', cl_r2, true); set local role authenticated;
    nh := nh || ' ' || (public.team_invite(c3, r3, null) ->> 'status');
    nh := nh || ' ' || (public.team_invite(c1, r4, null) ->> 'status');
    reset role;
    if nh = 'invited unavailable unavailable unavailable'
       and (select count(*) from public.notifications where profile_id = r3 and kind = 'team_invite') = 2
       and not exists (select 1 from public.notifications where profile_id = r4 and kind = 'team_invite')
    then ok := ok + 1; else problems := problems || ('across businesses: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('across businesses: ' || sqlerrm); end;
  reset role;

  -- 21. an inviting admin deletes their account, and a business with an invite waiting is deleted: neither is blocked,
  --     the invite closes; and the admin-count paths take the business's lock
  begin
    perform set_config('request.jwt.claims', cl_p2, true); set local role authenticated;
    inv7 := (public.team_invite(bz, r4, null) ->> 'id')::uuid;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    delete from auth.users where id = p2;
    nh := coalesce((select answer from public.team_invites where id = inv7), 'open');
    delete from public.businesses where id = c2;   -- Roz's invite from Rex two is still waiting
    if inv7 is not null and nh = 'expired' and not exists (select 1 from public.notifications where profile_id = r4 and kind = 'team_invite')
       and not exists (select 1 from public.team_invites where business_id = c2)
       and (select bool_and(pg_get_functiondef(f::regprocedure) like '%team_lock%') from unnest(array['public.team_leave(uuid)',
            'public.team_remove(uuid,uuid)', 'private.team_keep_an_admin()']) f)
    then ok := ok + 1; else problems := problems || ('account or business deleted: ' || coalesce(nh, 'null')); end if;
  exception when others then problems := problems || ('account or business deleted: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 17. safe to run twice: the migration again changes nothing above
  cnt := (select count(*) from public.team_invites where business_id = bz);
-- migration again
  if (select count(*) from public.team_invites where business_id = bz) = cnt
     and exists (select 1 from public.business_members where business_id = bz and profile_id = a and role = 'admin')
     and not has_table_privilege('authenticated', 'public.business_members', 'INSERT')
     and has_column_privilege('authenticated', 'public.business_members', 'role', 'UPDATE')
  then ok := ok + 1; else problems := problems || 'running the migration twice changed something'::text; end if;
