-- Checks for the sounds migration (new look, ticket 104 part 3): the switch and the kind, each member's own, read and
-- written only through my_sounds and my_sounds_save.
-- People (all through pg_temp.test_member): Ann and Ben, two members; Dee, whose account is deleted in check 6; Kit, on
-- hold in check 5. nobody is a sign-in with no profile.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ann uuid; ben uuid; dee uuid; kit uuid; nobody uuid := gen_random_uuid(); got text; want text; bad text; r record;

  perform set_config('request.jwt.claims', '{}', true);

  -- so_ask runs one query as a member (or, with null, as a stranger) and gives its one value as text, or 'ERR <sqlstate>'
  execute $f$
  create function pg_temp.so_ask(who uuid, q text, out res text) language plpgsql as $q$
  begin
    perform set_config('request.jwt.claims', case when who is null then '{"role":"anon"}' else json_build_object('sub', who, 'role', 'authenticated')::text end, true);
    if who is null then set local role anon; else set local role authenticated; end if;
    execute q into res;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;

  ann := pg_temp.test_member('zzso.ann', 'Ann');
  ben := pg_temp.test_member('zzso.ben', 'Ben');
  dee := pg_temp.test_member('zzso.dee', 'Dee');
  kit := pg_temp.test_member('zzso.kit', 'Kit');

  -- 1. what is stored: two empty columns beside the column choices, and no way in but the functions
  begin
    select string_agg(a.attname || ' ' || format_type(a.atttypid, a.atttypmod) || ' ' || a.attnotnull || ' ' || a.atthasdef || ' ' || coalesce(a.attacl::text, 'none'), ', ' order by a.attname) into got
    from pg_attribute a where a.attrelid = 'public.member_prefs'::regclass and a.attname in ('sound_on', 'sound_kind') and not a.attisdropped;
    if got = 'sound_kind text false false none, sound_on boolean false false none' then ok := ok + 1; else problems := problems || ('1 the columns are: ' || coalesce(got, 'not there')); end if;
    select string_agg(w.who || ' ' || p.what, ', ') into got from (values ('anon'), ('authenticated')) w(who), (values ('select'), ('insert'), ('update'), ('delete')) p(what)
    where has_table_privilege(w.who, 'public.member_prefs', p.what) or (p.what <> 'delete' and has_any_column_privilege(w.who, 'public.member_prefs', p.what));
    if got is null then ok := ok + 1; else problems := problems || ('1 the table lets in: ' || got); end if;
    if not exists (select 1 from pg_policy where polrelid = 'public.member_prefs'::regclass) and (select relrowsecurity from pg_class where oid = 'public.member_prefs'::regclass) then ok := ok + 1;
    else problems := problems || '1 the table has a policy, or no row security'::text; end if;
    select string_agg(p.proname || ' ' || p.prosecdef || ' ' || coalesce(array_to_string(p.proconfig, ' '), 'no path') || ' ' || has_function_privilege('anon', p.oid, 'execute') || ' ' || has_function_privilege('authenticated', p.oid, 'execute'), ', ' order by p.proname)
      into got from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('my_sounds', 'my_sounds_save');
    if got = 'my_sounds true search_path="" false true, my_sounds_save true search_path="" false true' then ok := ok + 1; else problems := problems || ('1 the functions are: ' || coalesce(got, 'not there')); end if;
  exception when others then problems := problems || ('1 what is stored: ' || sqlerrm); end;

  -- 2. off and jazzy to start with, with no row; asking makes none
  begin
    got := pg_temp.so_ask(ann, 'select public.my_sounds()::text');
    if got::jsonb = '{"on": false, "kind": "jazzy"}' and not exists (select 1 from public.member_prefs where id = ann) then ok := ok + 1;
    else problems := problems || ('2 a new member has ' || coalesce(got, 'nothing')); end if;
    got := pg_temp.so_ask(ann, 'select public.my_sounds_save()::text');
    if got::jsonb = '{"on": false, "kind": "jazzy"}' and not exists (select 1 from public.member_prefs where id = ann) then ok := ok + 1;
    else problems := problems || ('2 saving nothing gave ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('2 to start with: ' || sqlerrm); end;

  -- 3. each saves alone and leaves the other, Ben's stay Ben's, and the column choices stay whichever is saved
  for r in select * from (values (1, 'p_on => true', '{"on": true, "kind": "jazzy"}'), (2, 'p_kind => ''funky''', '{"on": true, "kind": "funky"}'), (3, 'p_on => false', '{"on": false, "kind": "funky"}'),
      (4, 'p_kind => ''80s''', '{"on": false, "kind": "80s"}'), (5, 'p_on => true, p_kind => ''jazzy''', '{"on": true, "kind": "jazzy"}'), (6, 'p_on => null, p_kind => null', '{"on": true, "kind": "jazzy"}')) v(o, args, answer) order by o loop
    begin
      got := pg_temp.so_ask(ann, 'select public.my_sounds_save(' || r.args || ')::text');
      want := pg_temp.so_ask(ann, 'select public.my_sounds()::text');
      if got::jsonb = r.answer::jsonb and want::jsonb = r.answer::jsonb then ok := ok + 1; else problems := problems || format('3 %s: answered %s, then reads %s', r.args, got, want); end if;
      got := pg_temp.so_ask(ben, 'select public.my_sounds()::text');
      if got::jsonb = '{"on": false, "kind": "jazzy"}' then ok := ok + 1; else problems := problems || format('3 %s by Ann: Ben has %s', r.args, got); end if;
    exception when others then problems := problems || format('3 %s: %s', r.args, sqlerrm); end;
  end loop;
  begin
    perform pg_temp.so_ask(ann, $q$select public.set_table_prefs('contacts', '{"hidden": ["email"]}')::text$q$);
    perform pg_temp.so_ask(ben, $q$select public.set_table_prefs('contacts', '{"hidden": ["city"]}')::text$q$);
    perform pg_temp.so_ask(ben, 'select public.my_sounds_save(p_kind => ''80s'')::text');
    got := concat_ws(' ', pg_temp.so_ask(ann, 'select public.my_sounds()::text'), pg_temp.so_ask(ann, $q$select public.my_table_prefs('contacts')::text$q$),
      pg_temp.so_ask(ben, 'select public.my_sounds()::text'), pg_temp.so_ask(ben, $q$select public.my_table_prefs('contacts')::text$q$));
    want := concat_ws(' ', '{"on": true, "kind": "jazzy"}'::jsonb, '{"hidden": ["email"]}', '{"on": false, "kind": "80s"}'::jsonb, '{"hidden": ["city"]}');
    if got = want then ok := ok + 1; else problems := problems || ('3 beside the column choices: ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('3 beside the column choices: ' || sqlerrm); end;

  -- 4. what is refused, with nothing saved: another kind, a stranger, a sign-in with no profile, the table itself
  begin
    bad := '';
    for r in select * from (values ('another kind', ann, 'select public.my_sounds_save(true, ''loud'')::text', 'ERR 22023'), ('an empty kind', ann, 'select public.my_sounds_save(false, '''')::text', 'ERR 22023'),
        ('a stranger reading', null::uuid, 'select public.my_sounds()::text', 'ERR 42501'), ('a stranger saving', null, 'select public.my_sounds_save(true)::text', 'ERR 42501'),
        ('no profile, saving', nobody, 'select public.my_sounds_save(true)::text', 'ERR 42501'),
        ('Ben at the table', ben, 'select sound_on::text from public.member_prefs limit 1', 'ERR 42501'),
        ('Ben writing Ann''s', ben, format('with u as (update public.member_prefs set sound_on = false where id = %L returning 1) select count(*)::text from u', ann), 'ERR 42501')) v(what, who, q, answer) loop
      got := pg_temp.so_ask(r.who, r.q);
      if got is distinct from r.answer then bad := bad || ' | ' || r.what || ': ' || coalesce(got, 'null'); end if;
    end loop;
    if bad = '' then ok := ok + 1; else problems := problems || ('4 not refused' || bad); end if;
    got := pg_temp.so_ask(ann, 'select public.my_sounds()::text');
    if got::jsonb = '{"on": true, "kind": "jazzy"}' and not exists (select 1 from public.member_prefs where id = nobody) then ok := ok + 1; else problems := problems || ('4 after them Ann has ' || coalesce(got, 'nothing')); end if;
    begin update public.member_prefs set sound_kind = 'loud' where id = ann; problems := problems || '4 the column takes another kind'::text;
    exception when check_violation then ok := ok + 1; end;
  exception when others then problems := problems || ('4 what is refused: ' || sqlerrm); end;

  -- 5. on hold: the gate refuses both, and lets them through for everyone else
  begin
    insert into private.account_holds (member) values (kit);
    bad := '';
    for r in select * from (values (kit, '/rpc/my_sounds', 'ERR FS001'), (kit, '/rpc/my_sounds_save', 'ERR FS001'), (ann, '/rpc/my_sounds', ''), (ann, '/rpc/my_sounds_save', '')) v(who, path, answer) loop
      perform set_config('request.path', r.path, true);
      got := pg_temp.so_ask(r.who, 'select public.api_request_gate()::text');
      if coalesce(got, '') <> r.answer then bad := bad || ' | ' || case when r.who = kit then 'Kit ' else 'Ann ' end || r.path || ': ' || coalesce(got, 'let in'); end if;
    end loop;
    perform set_config('request.path', '', true);
    if bad = '' then ok := ok + 1; else problems := problems || ('5 on hold' || bad); end if;
  exception when others then perform set_config('request.path', '', true); problems := problems || ('5 on hold: ' || sqlerrm); end;

  -- 6. an account deleted takes them
  begin
    perform pg_temp.so_ask(dee, 'select public.my_sounds_save(true, ''funky'')::text');
    if (select sound_on and sound_kind = 'funky' from public.member_prefs where id = dee) then ok := ok + 1; else problems := problems || '6 before: Dee has none saved'::text; end if;
    delete from auth.users where id = dee;
    if not exists (select 1 from public.member_prefs where id = dee) and exists (select 1 from public.profiles where id = dee and deleted_at is not null) then ok := ok + 1;
    else problems := problems || '6 after: the row is still there'::text; end if;
  exception when others then problems := problems || ('6 a deleted account: ' || sqlerrm); end;

  -- 7. the migration again changes nothing
  begin
-- migration again
    got := pg_temp.so_ask(ann, 'select public.my_sounds()::text');
    if got::jsonb = '{"on": true, "kind": "jazzy"}' then ok := ok + 1; else problems := problems || ('7 after the migration again: ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('7 the migration again: ' || sqlerrm); end;
