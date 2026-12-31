-- Checks for the work_email_typed_name migration (new look, ticket 93): a work email keeps its business name as typed,
-- the card and member_work send it while no page is linked, and every link and unlink of a page is kept.
-- People (all through pg_temp.test_member): Ann, who adds work emails; Bob, another member, who opens her cards; Cal,
-- who has the page Zztn One and a work email at it, and makes Zztn Two; Dee, who deletes her account; Eve, whose account
-- is being deleted; Fay, who becomes a back office account.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ann uuid; bob uuid; cal uuid; dee uuid; eve uuid; fay uuid; cl_ann text; cl_bob text; cl_cal text; cl_dee text; cl_eve text; cl_fay text; one uuid; two uuid; three uuid; rq uuid; rq2 uuid; rq_eve uuid; rq_fay uuid; w uuid; w2 uuid; w3 uuid; wd uuid; wc uuid; hn text; tok uuid; code uuid; pcode uuid; n int; n0 int; biz0 int; r record; got text; js jsonb; js2 jsonb; def text; old_def text; md text; md2 text; h0 jsonb; h1 jsonb; tgt uuid; other uuid;

  perform set_config('request.jwt.claims', '{}', true);

  -- tn_read runs one query as a member (or, with null claims, as a stranger) and gives its one value as text, or
  -- 'ERR <sqlstate>'; tn_write runs one write the same way and gives the rows it changed, or 'ERR <sqlstate>'.
  execute $f$
  create function pg_temp.tn_read(cl text, q text, out res text) language plpgsql as $q$
  begin
    perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
    if cl is null then set local role anon; else set local role authenticated; end if;
    execute q into res;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  execute $f$
  create function pg_temp.tn_write(cl text, q text, out res text) language plpgsql as $q$
  declare k int;
  begin
    perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
    if cl is null then set local role anon; else set local role authenticated; end if;
    execute q; get diagnostics k = row_count; res := k::text;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  -- tn_now reads as the block's owner in a statement of its own, so it sees what an earlier part of the same line wrote
  execute $f$
  create function pg_temp.tn_now(q text) returns text language plpgsql volatile as $q$
  declare x text;
  begin execute q into x; return x; end $q$ $f$;
  -- a waiting address, added through the app's call: its request's id
  execute $f$
  create function pg_temp.tn_add(cl text, em text, biz uuid, role_ text, rep uuid) returns uuid language sql as $q$
    select (pg_temp.tn_read(cl, format('select public.work_email_add(p_email => %L, p_business => %L, p_title => %L, p_position => 0, p_replaces => %L) ->> ''id''', em, biz, role_, rep)))::uuid
  $q$ $f$;
  execute $f$
  create function pg_temp.tn_name(cl text, rq uuid, nm text) returns text language sql as $q$
    select pg_temp.tn_read(cl, format('select public.work_email_name_set(p_request => %L, p_name => %L) ->> ''status''', rq, nm))
  $q$ $f$;
  -- the link in the message, opened signed in: the answer's status
  execute $f$
  create function pg_temp.tn_confirm(cl text, rq uuid) returns text language sql as $q$
    select pg_temp.tn_read(cl, format('select public.work_email_confirm(%L) ->> ''status''',
      (select m.token from public.work_email_messages m where m.request_id = rq order by m.created_at desc limit 1)))
  $q$ $f$;
  -- a work card opened four ways (stranger and member, by the card's own code and by the old shared code): the one
  -- answer all four got, without 'member'; or null when they differ or one didn't open
  execute $f$
  create function pg_temp.tn_card(cl text, hn text, tok uuid, code uuid, face uuid) returns jsonb language plpgsql as $q$
  declare a jsonb[] := '{}'; v text; x text;
  begin
    foreach v in array array[null, cl] loop
      foreach x in array array[format('select public.open_card(%L, %L, null, null)::text', hn, code), format('select public.public_card(%L, %L, %L)::text', hn, tok, face)] loop
        x := pg_temp.tn_read(v, x);
        if x is null or x like 'ERR%' then return null; end if;
        a := a || (x::jsonb - 'member');
      end loop;
    end loop;
    if a[1] = all (a) then return a[1]; end if;
    return null;
  end $q$ $f$;
  -- the history of one work email, in order: action, how, which page, typed_first
  execute $f$
  create function pg_temp.tn_links(who uuid, one uuid, two uuid, three uuid) returns text language plpgsql as $q$
  declare res text;
  begin
    execute 'select string_agg(concat_ws('' '', l.action, l.how, case l.business_id when $2 then ''one'' when $3 then ''two'' when $4 then ''three'' else ''?'' end, l.typed_first::text), '', '' order by l.id)
      from public.work_email_links l where l.work_email_id = $1 and l.created_at = now()' into res using who, one, two, three;
    return coalesce(res, 'none');
  end $q$ $f$;

  ann := pg_temp.test_member('zztn.ann', 'Ann');
  bob := pg_temp.test_member('zztn.bob', 'Bob');
  cal := pg_temp.test_member('zztn.cal', 'Cal', p_business => 'Zztn One', p_work_email => true);
  dee := pg_temp.test_member('zztn.dee', 'Dee', p_work_email => true);
  eve := pg_temp.test_member('zztn.eve', 'Eve');
  fay := pg_temp.test_member('zztn.fay', 'Fay');
  cl_ann := json_build_object('sub', ann, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_cal := json_build_object('sub', cal, 'role', 'authenticated')::text;
  cl_dee := json_build_object('sub', dee, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_fay := json_build_object('sub', fay, 'role', 'authenticated')::text;
  select id into one from public.businesses where created_by = cal;
  insert into public.businesses (name, handle, created_by) values ('Zztn Two', 'zztntwo' || substr(md5(random()::text), 1, 8), cal) returning id into two;
  insert into public.businesses (name, handle, created_by) values ('Zztn Three', 'zztnthree' || substr(md5(random()::text), 1, 8), cal) returning id into three;
  select handle, card_token into hn, tok from public.profiles where id = ann;
  select c.code into pcode from public.cards c where c.profile_id = ann and c.kind = 'personal';
  select id into wd from public.work_emails where profile_id = dee;
  select id into wc from public.work_emails where profile_id = cal;
  biz0 := (select count(*) from public.businesses);

  -- 1. who may touch what
  begin
    if (select count(*) from information_schema.columns c where c.table_schema = 'public' and c.is_nullable = 'YES'
          and (c.table_name, c.column_name, c.udt_name) in (('work_emails', 'business_typed', 'text'), ('work_emails', 'said_no_to', '_uuid'), ('work_email_requests', 'business_typed', 'text'))) = 3
       and has_column_privilege('authenticated', 'public.work_emails', 'business_typed', 'SELECT') and has_column_privilege('authenticated', 'public.work_emails', 'business_typed', 'UPDATE')
       and has_column_privilege('authenticated', 'public.work_emails', 'said_no_to', 'SELECT') and has_column_privilege('authenticated', 'public.work_emails', 'said_no_to', 'UPDATE')
       and has_column_privilege('authenticated', 'public.work_email_requests', 'business_typed', 'SELECT')
       and not exists (select 1 from information_schema.column_privileges p where p.table_schema = 'public' and p.column_name in ('business_typed', 'said_no_to')
         and p.table_name in ('work_emails', 'work_email_requests')
         and (p.grantee = 'anon' or (p.grantee = 'authenticated' and (p.privilege_type not in ('SELECT', 'UPDATE') or (p.table_name = 'work_email_requests' and p.privilege_type <> 'SELECT')))))
    then ok := ok + 1; else problems := problems || '1 the columns, or who can read or write them'::text; end if;
    if (select prosecdef and proconfig = array['search_path=""'] from pg_proc where oid = 'public.work_email_name_set(uuid,text)'::regprocedure)
       and has_function_privilege('authenticated', 'public.work_email_name_set(uuid,text)', 'execute') and not has_function_privilege('anon', 'public.work_email_name_set(uuid,text)', 'execute')
       and has_function_privilege('authenticated', 'public.work_email_confirm(uuid)', 'execute') and not has_function_privilege('anon', 'public.work_email_confirm(uuid)', 'execute')
       and has_function_privilege('authenticated', 'public.member_work(uuid)', 'execute') and not has_function_privilege('anon', 'public.member_work(uuid)', 'execute')
       and not exists (select 1 from (values ('anon'), ('authenticated')) a(rl), (values ('private.card_json(public.cards)'), ('private.work_email_link_write()'), ('private.work_email_link_kept()')) f(fn)
         where has_function_privilege(a.rl, f.fn, 'execute'))
       and pg_get_function_result('public.member_work(uuid)'::regprocedure) = 'TABLE(id uuid, business_id uuid, name text, handle text, logo_path text, title text)'
    then ok := ok + 1; else problems := problems || '1 the functions: how they run, or who can run them'::text; end if;
    if (select relrowsecurity from pg_class where oid = 'public.work_email_links'::regclass)
       and has_column_privilege('authenticated', 'public.work_email_links', 'how', 'SELECT')
       and not exists (select 1 from information_schema.column_privileges p where p.table_schema = 'public' and p.table_name = 'work_email_links'
         and (p.grantee = 'anon' or (p.grantee = 'authenticated' and p.privilege_type <> 'SELECT')))
       and not exists (select 1 from (values ('anon'), ('authenticated')) a(rl), (values ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) o(op)
         where has_table_privilege(a.rl, 'public.work_email_links', o.op))
       and (select array_agg(confrelid::regclass::text) from pg_constraint where conrelid = 'public.work_email_links'::regclass and contype = 'f') = array[('public.profiles'::regclass)::text]
       and (select action from private.former_member_rules where tbl = 'public.work_email_links' and col = 'profile_id') = 'keep'
    then ok := ok + 1; else problems := problems || '1 the history table: its keys, its rule, or who can touch it'::text; end if;
  exception when others then problems := problems || ('1 who may touch what: ' || sqlerrm); end;

  -- 2. a name on a waiting request: trimmed, read by its owner only, set by its owner only
  begin
    rq := pg_temp.tn_add(cl_ann, 'zztn.a1@work.example.test', null, 'Booker', null);
    got := concat_ws(' / ', pg_temp.tn_name(cl_ann, rq, '  Zztn Typed  '),
      pg_temp.tn_read(cl_ann, format('select business_typed from public.work_email_requests where id = %L', rq)),
      pg_temp.tn_read(cl_bob, format('select count(*) from public.work_email_requests where id = %L', rq)),
      pg_temp.tn_read(null, format('select business_typed from public.work_email_requests where id = %L', rq)));
    if got = 'saved / Zztn Typed / 0 / ERR 42501' then ok := ok + 1; else problems := problems || ('2 set and read back: ' || coalesce(got, 'null')); end if;
    got := concat_ws(' / ', pg_temp.tn_name(cl_bob, rq, 'Zztn Taken'), pg_temp.tn_name(null, rq, 'Zztn Taken'), pg_temp.tn_name(cl_ann, gen_random_uuid(), 'Zztn Taken'),
      coalesce(pg_temp.tn_name(cl_ann, null, 'Zztn Taken'), 'null'),
      pg_temp.tn_write(cl_ann, format('update public.work_email_requests set business_typed = ''Zztn Taken'' where id = %L', rq)));
    got := concat_ws(' / ', got, pg_temp.tn_now(format('select business_typed from public.work_email_requests where id = %L', rq)));
    if got = 'ERR 42501 / ERR 42501 / ERR 42501 / ERR 42501 / ERR 42501 / Zztn Typed' then ok := ok + 1; else problems := problems || ('2 set by someone else: ' || coalesce(got, 'null')); end if;
    got := pg_temp.tn_name(cl_ann, rq, repeat('z', 121));
    got := concat_ws(' / ', got, pg_temp.tn_now(format('select business_typed from public.work_email_requests where id = %L', rq)));
    got := concat_ws(' / ', got, pg_temp.tn_name(cl_ann, rq, '  ' || repeat('z', 120) || ' '));
    got := concat_ws(' / ', got, pg_temp.tn_now(format('select length(business_typed) from public.work_email_requests where id = %L', rq)));
    if got = 'ERR 22001 / Zztn Typed / saved / 120' then ok := ok + 1; else problems := problems || ('2 the length: ' || coalesce(got, 'null')); end if;
    for r in select * from (values ('nothing', ''::text), ('spaces', '   '), ('null', null), ('a tab', chr(9)), ('a line break', chr(10)), ('a non-breaking space', chr(160)),
      ('a wide space', chr(12288)), ('all of them', ' ' || chr(9) || chr(13) || chr(10) || chr(160) || chr(12288) || ' ')) v(label, nm) loop
      perform pg_temp.tn_name(cl_ann, rq, 'Zztn Typed');
      got := pg_temp.tn_name(cl_ann, rq, r.nm);
      got := got || ' ' || coalesce(pg_temp.tn_now(format('select business_typed from public.work_email_requests where id = %L', rq)), 'null');
      if got = 'saved null' then ok := ok + 1; else problems := problems || ('2 an empty name, ' || r.label || ': ' || coalesce(got, 'null')); end if;
    end loop;
    got := pg_temp.tn_name(cl_ann, rq, chr(160) || chr(9) || 'Zztn' || chr(160) || 'Typed' || chr(10) || ' ');
    got := got || ' ' || pg_temp.tn_now(format('select business_typed from public.work_email_requests where id = %L', rq));
    if got = 'saved Zztn' || chr(160) || 'Typed' then ok := ok + 1; else problems := problems || ('2 blank only at the ends: ' || coalesce(got, 'null')); end if;
    perform pg_temp.tn_name(cl_ann, rq, 'Zztn Typed');
  exception when others then problems := problems || ('2 a waiting name: ' || sqlerrm); end;

  -- 3. confirming copies it to the new row, with no page and no history; the role and the rest as before
  begin
    got := pg_temp.tn_confirm(cl_ann, rq);
    select x.id, to_jsonb(x) into w, js from public.work_emails x where x.profile_id = ann and x.email = 'zztn.a1@work.example.test';
    if got = 'confirmed' and js ->> 'business_typed' = 'Zztn Typed' and js -> 'business_id' = 'null' and js -> 'said_no_to' = 'null' and js ->> 'title' = 'Booker' and js ->> 'confirmed_how' = 'link'
       and pg_temp.tn_read(cl_ann, format('select business_typed from public.work_emails where id = %L', w)) = 'Zztn Typed'
       and pg_temp.tn_read(cl_bob, format('select count(*) from public.work_emails where id = %L', w)) = '0'
       and pg_temp.tn_read(null, format('select business_typed from public.work_emails where id = %L', w)) = 'ERR 42501'
       and pg_temp.tn_links(w, one, two, three) = 'none'
    then ok := ok + 1; else problems := problems || ('3 confirming: ' || coalesce(got, 'null') || ', ' || coalesce(js::text, 'no row')); end if;
    select c.code into code from public.cards c where c.work_email_id = w;
  exception when others then problems := problems || ('3 confirming: ' || sqlerrm); end;

  -- 4. a confirmed request and a withdrawn one answer gone and stay as they were, whatever is sent
  begin
    rq2 := pg_temp.tn_add(cl_ann, 'zztn.a2@work.example.test', null, null, null);
    perform pg_temp.tn_name(cl_ann, rq2, 'Zztn Before');
    perform pg_temp.tn_read(cl_ann, format('select public.work_email_withdraw(%L)::text', rq2));
    got := concat_ws(' / ', pg_temp.tn_name(cl_ann, rq, 'Zztn After'), pg_temp.tn_name(cl_ann, rq, repeat('z', 121)), pg_temp.tn_name(cl_ann, rq2, 'Zztn After'), pg_temp.tn_name(cl_ann, rq2, null));
    got := concat_ws(' / ', got, pg_temp.tn_now(format('select string_agg(business_typed, '', '' order by email) from public.work_email_requests where id in (%L, %L)', rq, rq2)),
      pg_temp.tn_now(format('select business_typed from public.work_emails where id = %L', w)), pg_temp.tn_name(cl_bob, rq, 'Zztn After'));
    if got = 'gone / gone / gone / gone / Zztn Typed, Zztn Before / Zztn Typed / ERR 42501' then ok := ok + 1; else problems := problems || ('4 gone: ' || coalesce(got, 'null')); end if;
  exception when others then problems := problems || ('4 gone: ' || sqlerrm); end;

  -- 5. what copies nothing: a changed address, an address already there; and an insert from the app's old way still works
  begin
    rq2 := pg_temp.tn_add(cl_ann, 'zztn.a1b@work.example.test', two, null, w);
    got := concat_ws(' / ', pg_temp.tn_name(cl_ann, rq2, 'Zztn Stale'), pg_temp.tn_confirm(cl_ann, rq2));
    got := concat_ws(' / ', got, pg_temp.tn_now(format('select concat_ws('' '', email, business_typed, coalesce(business_id::text, ''no page'')) from public.work_emails where id = %L', w)), pg_temp.tn_links(w, one, two, three));
    if got = 'saved / confirmed / zztn.a1b@work.example.test Zztn Typed no page / none' then ok := ok + 1; else problems := problems || ('5 a changed address: ' || coalesce(got, 'null')); end if;
    rq2 := pg_temp.tn_add(cl_ann, 'zztn.a3@work.example.test', null, null, null);
    perform pg_temp.tn_name(cl_ann, rq2, 'Zztn Second');
    insert into public.work_emails (profile_id, email) values (ann, 'zztn.a3@work.example.test') returning id into w2;
    got := pg_temp.tn_confirm(cl_ann, rq2);
    got := got || ' ' || pg_temp.tn_now(format('select coalesce(business_typed, ''null'') from public.work_emails where id = %L', w2));
    if got = 'confirmed null' then ok := ok + 1; else problems := problems || ('5 an address already there: ' || coalesce(got, 'null')); end if;
    delete from public.work_emails where id = w2;
    got := pg_temp.tn_write(cl_ann, format('insert into public.work_emails (profile_id, email, business_id, title, position) values (%L, ''zztn.a4@work.example.test'', %L, ''Old way'', 0)', ann, one));
    n := (select count(*) from public.work_emails where profile_id = ann and email = 'zztn.a4@work.example.test');
    n0 := (select count(*) from public.work_email_links where profile_id = ann);
    select q.id into rq2 from public.work_email_requests q where q.profile_id = ann and q.email = 'zztn.a4@work.example.test' and q.confirmed_at is null;
    got := concat_ws(' / ', got, n, n0, pg_temp.tn_confirm(cl_ann, rq2));
    select x.id into w2 from public.work_emails x where x.profile_id = ann and x.email = 'zztn.a4@work.example.test';
    got := concat_ws(' / ', got, (select concat_ws(' ', x.title, coalesce(to_jsonb(x) ->> 'business_typed', 'null'), x.business_id = one) from public.work_emails x where x.id = w2), pg_temp.tn_links(w2, one, two, three));
    if got = '0 / 0 / 0 / confirmed / Old way null t / linked confirm one' then ok := ok + 1; else problems := problems || ('5 the old way: ' || coalesce(got, 'null')); end if;
  exception when others then problems := problems || ('5 what copies nothing: ' || sqlerrm); end;

  -- 6. the owner's own update: what is taken and what is refused, on both columns; nobody else's
  for r in select * from (values
    ('null',               'business_typed = null',                                '1'),
    ('120 characters',     'business_typed = repeat(''z'', 120)',                  '1'),
    ('121 characters',     'business_typed = repeat(''z'', 121)',                  'ERR 23514'),
    ('an empty string',    'business_typed = ''''',                                'ERR 23514'),
    ('a space before',     'business_typed = '' Zztn''',                           'ERR 23514'),
    ('a space after',      'business_typed = ''Zztn ''',                           'ERR 23514'),
    ('only spaces',        'business_typed = ''  ''',                              'ERR 23514'),
    ('only a tab',         'business_typed = chr(9)',                              'ERR 23514'),
    ('only a line break',  'business_typed = chr(10)',                             'ERR 23514'),
    ('only a non-breaking space', 'business_typed = chr(160)',                     'ERR 23514'),
    ('a line break after', 'business_typed = ''Zztn'' || chr(10)',                 'ERR 23514'),
    ('no to 50 pages',     'said_no_to = array(select gen_random_uuid() from generate_series(1, 50))', '1'),
    ('no to 51 pages',     'said_no_to = array(select gen_random_uuid() from generate_series(1, 51))', 'ERR 23514'),
    ('no to none',         'said_no_to = ''{}''',                                  '1'),
    ('put back',           'business_typed = ''Zztn Typed'', said_no_to = null',   '1')) v(label, sets, want) loop
    begin
      got := pg_temp.tn_write(cl_ann, format('update public.work_emails set %s where id = %L', r.sets, w));
      if got = r.want then ok := ok + 1; else problems := problems || ('6 ' || r.label || ': ' || coalesce(got, 'null')); end if;
    exception when others then problems := problems || ('6 ' || r.label || ': ' || sqlerrm); end;
  end loop;
  begin
    got := concat_ws(' / ', pg_temp.tn_write(cl_bob, format('update public.work_emails set business_typed = ''Zztn Taken'', said_no_to = ''{}'' where id = %L', w)),
      pg_temp.tn_write(null, format('update public.work_emails set business_typed = ''Zztn Taken'' where id = %L', w)));
    if got = '0 / ERR 42501' then ok := ok + 1; else problems := problems || ('6 someone else''s update: ' || coalesce(got, 'null')); end if;
    foreach got in array array[repeat('z', 121), '', ' Zztn', chr(9), chr(10), chr(160)] loop
      begin
        update public.work_email_requests set business_typed = got where id = rq;
        problems := problems || ('6 a request took the name ' || left(to_json(got)::text, 20));
      exception when check_violation then ok := ok + 1; end;
    end loop;
  exception when others then problems := problems || ('6 the checks: ' || sqlerrm); end;

  -- 7. the card and member_work: a typed name with no page, a page, the page changed, the page deleted, no name at all
  begin
    js := pg_temp.tn_card(cl_bob, hn, tok, code, w);
    if js ->> 'company' = 'Zztn Typed' and js ? 'face' and js -> 'face' = 'null' and js ->> 'roles' = 'Booker' and js ->> 'first_name' = 'Ann' and js -> 'work_email' = 'null' and js -> 'email' = 'null'
    then ok := ok + 1; else problems := problems || ('7 a typed name on the card: ' || coalesce(js::text, 'the four answers differ')); end if;
    got := pg_temp.tn_read(cl_bob, format('select to_jsonb(m)::text from public.member_work(%L) m where m.id = %L', ann, w));
    if got::jsonb = jsonb_build_object('id', w, 'business_id', null, 'name', 'Zztn Typed', 'handle', null, 'logo_path', null, 'title', 'Booker') then ok := ok + 1;
    else problems := problems || ('7 a typed name in member_work: ' || coalesce(got, 'nothing')); end if;
    got := concat_ws(' / ', pg_temp.tn_read(null, format('select count(*) from public.member_work(%L)', ann)),
      pg_temp.tn_read(json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, format('select count(*) from public.member_work(%L)', ann)));
    if got = 'ERR 42501 / 0' then ok := ok + 1; else problems := problems || ('7 member_work for someone who isn''t a member: ' || coalesce(got, 'null')); end if;
    -- the switches of ticket 91 decide what shows, page or no page
    for r in select * from (values ('no page', null::uuid), ('a page', one)) v(label, biz) loop
      update public.work_emails set business_id = r.biz where id = w;
      update public.profile_private set channels = '{"signal":"zztn-signal","whatsapp":"zztn-whatsapp"}',
        card_shows = jsonb_build_object('email', true, 'work_email', false, 'channels', true, 'whatsapp', false, 'work_emails', jsonb_build_object(w, true)) where id = ann;
      js := pg_temp.tn_card(cl_bob, hn, tok, code, w);
      update public.profile_private set card_shows = jsonb_build_object('work_email', true, 'channels', false, 'work_emails', '{}'::jsonb) where id = ann;
      js2 := pg_temp.tn_card(cl_bob, hn, tok, code, w);
      if js ->> 'work_email' = 'zztn.a1b@work.example.test' and js -> 'channels' = '{"signal":"zztn-signal"}' and js -> 'email' = 'null'
         and js2 -> 'work_email' = 'null' and js2 -> 'channels' = '{}' then ok := ok + 1;
      else problems := problems || ('7 the switches, ' || r.label || ': ' || coalesce(js::text, 'null') || ' then ' || coalesce(js2::text, 'null')); end if;
    end loop;
    -- a page is linked: its name and face show, and the typed name is kept. The role is Ann's at that business (roles_store)
    js := pg_temp.tn_card(cl_bob, hn, tok, code, w);
    got := pg_temp.tn_read(cl_bob, format('select to_jsonb(m)::text from public.member_work(%L) m where m.id = %L', ann, w));
    select to_jsonb(b) into js2 from public.businesses b where b.id = one;
    if js ->> 'company' = 'Zztn One' and js -> 'face' = jsonb_build_object('id', w, 'name', 'Zztn One', 'handle', js2 ->> 'handle', 'logo_path', null, 'description', null)
       and got::jsonb = jsonb_build_object('id', w, 'business_id', one, 'name', 'Zztn One', 'handle', js2 ->> 'handle', 'logo_path', null, 'title', 'Old way') and js ->> 'roles' = 'Old way'
       and (select to_jsonb(x) ->> 'business_typed' from public.work_emails x where x.id = w) = 'Zztn Typed'
    then ok := ok + 1; else problems := problems || ('7 with a page: ' || coalesce(js::text, 'the four answers differ') || ', member_work ' || coalesce(got, 'nothing')); end if;
    -- the page is deleted: the typed name again
    update public.work_emails set business_id = three where id = w;
    delete from public.businesses where id = three;
    js := pg_temp.tn_card(cl_bob, hn, tok, code, w);
    if (select business_id is null from public.work_emails where id = w) and js ->> 'company' = 'Zztn Typed' and js -> 'face' = 'null'
       and pg_temp.tn_read(cl_bob, format('select m.name from public.member_work(%L) m where m.id = %L', ann, w)) = 'Zztn Typed'
    then ok := ok + 1; else problems := problems || ('7 the page deleted: ' || coalesce(js::text, 'the four answers differ')); end if;
    biz0 := biz0 - 1;
    -- neither a name nor a page: the role alone
    update public.work_emails set business_typed = null where id = w;
    js := pg_temp.tn_card(cl_bob, hn, tok, code, w);
    update public.work_emails set business_typed = 'Zztn Typed' where id = w;
    if js -> 'company' = 'null' and js -> 'face' = 'null' and js ->> 'roles' = 'Old way' then ok := ok + 1; else problems := problems || ('7 neither: ' || coalesce(js::text, 'the four answers differ')); end if;
    -- the personal card, with its own company
    update public.profiles set company = 'Zztn Own' where id = ann;
    update public.profile_private set card_shows = '{"email":true,"work_email":true,"channels":true}' where id = ann;
    js := pg_temp.tn_card(cl_bob, hn, tok, pcode, null);
    if js = jsonb_build_object('handle', hn, 'aka', null, 'first_name', 'Ann', 'last_name', 'Zzmember', 'city', 'Lima', 'roles', 'Producer', 'company', 'Zztn Own', 'linkedin', null, 'avatar_path', null,
      'email', 'zztn.ann@example.test', 'work_email', null, 'channels', '{"signal":"zztn-signal","whatsapp":"zztn-whatsapp"}'::jsonb, 'face', null) then ok := ok + 1;
    else problems := problems || ('7 the personal card: ' || coalesce(js::text, 'the four answers differ')); end if;
  exception when others then problems := problems || ('7 the card: ' || sqlerrm); end;

  -- 8. the history, on a work email of its own: the row at confirm, then the owner's updates as the app sends them
  begin
    rq2 := pg_temp.tn_add(cl_ann, 'zztn.a5@work.example.test', one, 'Agent', null);
    perform pg_temp.tn_confirm(cl_ann, rq2);
    select x.id into w3 from public.work_emails x where x.profile_id = ann and x.email = 'zztn.a5@work.example.test';
    for r in select * from (values
      (1, 'a link at confirm',           null::text,                                                   'linked confirm one'),
      (2, 'the role, the page sent too', 'title = ''Manager'', business_id = ''ONE''',                'linked confirm one'),
      (3, 'the name only',               'business_typed = ''Zztn One''',                              'linked confirm one'),
      (4, 'another page',                'business_id = ''TWO'', business_typed = ''Zztn Two''',       'linked confirm one, unlinked update one, linked update two'),
      (5, 'no page',                     'business_id = null, title = ''Manager''',                    'linked confirm one, unlinked update one, linked update two, unlinked update two'),
      (6, 'typed, then linked',          'business_id = ''TWO''',                                      'linked confirm one, unlinked update one, linked update two, unlinked update two, linked update two true'),
      (7, 'no page and no name',         'business_id = null, business_typed = null',                  'linked confirm one, unlinked update one, linked update two, unlinked update two, linked update two true, unlinked update two'),
      (8, 'linked, nothing typed',       'business_id = ''ONE'', business_typed = ''Zztn One''',       'linked confirm one, unlinked update one, linked update two, unlinked update two, linked update two true, unlinked update two, linked update one'))
      v(k, label, sets, want) order by k loop
      got := case when r.sets is null then '1' else pg_temp.tn_write(cl_ann, format('update public.work_emails set %s where id = %L', replace(replace(r.sets, 'ONE', one::text), 'TWO', two::text), w3)) end;
      if got = '1' and pg_temp.tn_links(w3, one, two, three) = r.want then ok := ok + 1;
      else problems := problems || ('8 ' || r.label || ': ' || coalesce(got, 'null') || ', ' || pg_temp.tn_links(w3, one, two, three)); end if;
    end loop;
    -- removed by its owner, linked: the rows stay, with both ids and whose it was
    got := pg_temp.tn_write(cl_ann, format('delete from public.work_emails where id = %L', w3));
    n := (select count(*) from public.work_email_links where work_email_id = w3 and profile_id = ann);
    if got = '1' and not exists (select 1 from public.work_emails where id = w3) and n = 8 and pg_temp.tn_links(w3, one, two, three) like '%linked update one, unlinked email_removed one' then ok := ok + 1;
    else problems := problems || ('8 removed: ' || coalesce(got, 'null') || ', ' || n || ' rows, ' || pg_temp.tn_links(w3, one, two, three)); end if;
    -- the deleted page of check 7, and the changes made there by hand
    got := pg_temp.tn_links(w, one, two, three);
    if got = 'linked other one true, unlinked other one, linked other three, unlinked page_removed three' then ok := ok + 1; else problems := problems || ('8 by hand, and a page deleted: ' || got); end if;
    -- a deleted page whose owner is signed in is still a page deleted; removed with no page writes nothing
    insert into public.businesses (name, handle, created_by) values ('Zztn Four', 'zztnfour' || substr(md5(random()::text), 1, 8), cal) returning id into other;
    perform pg_temp.tn_write(cl_ann, format('update public.work_emails set business_id = %L where id = %L', other, w2));
    perform set_config('request.jwt.claims', cl_ann, true);
    delete from public.businesses where id = other;
    perform set_config('request.jwt.claims', '{}', true);
    got := pg_temp.tn_links(w2, one, two, other);
    if got = 'linked confirm one, unlinked update one, linked update three, unlinked page_removed three' then ok := ok + 1; else problems := problems || ('8 a page deleted, signed in: ' || got); end if;
    got := pg_temp.tn_write(cl_ann, format('delete from public.work_emails where id = %L', w2));
    got := got || ' ' || pg_temp.tn_now(format('select count(*) from public.work_email_links where work_email_id = %L', w2));
    if got = '1 4' then ok := ok + 1; else problems := problems || ('8 removed with no page: ' || got); end if;
  exception when others then problems := problems || ('8 the history: ' || sqlerrm); end;

  -- 9. who reads the history, and that nobody writes it, its owner and the database's owner included
  begin
    n := (select count(*) from public.work_email_links where profile_id = ann);
    got := concat_ws(' / ', pg_temp.tn_read(cl_ann, 'select count(*) || '' '' || count(*) filter (where profile_id = auth.uid()) from public.work_email_links') = n || ' ' || n, n > 0,
      pg_temp.tn_read(cl_bob, 'select count(*) from public.work_email_links'), pg_temp.tn_read(null, 'select count(id) from public.work_email_links'),
      pg_temp.tn_write(cl_ann, format('insert into public.work_email_links (profile_id, work_email_id, business_id, action, how) values (%L, %L, %L, ''linked'', ''update'')', ann, w, one)),
      pg_temp.tn_write(cl_ann, format('update public.work_email_links set how = ''other'' where profile_id = %L', ann)),
      pg_temp.tn_write(cl_ann, format('delete from public.work_email_links where profile_id = %L', ann)));
    if got = 't / t / 0 / ERR 42501 / ERR 42501 / ERR 42501 / ERR 42501' then ok := ok + 1; else problems := problems || ('9 the history: ' || coalesce(got, 'null')); end if;
    begin update public.work_email_links set how = 'other' where profile_id = ann; problems := problems || '9 a history row was changed'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin delete from public.work_email_links where profile_id = ann; problems := problems || '9 a history row was deleted'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
  exception when others then problems := problems || ('9 the history: ' || sqlerrm); end;

  -- 10. an account deleted: its work email keeps no name and no answers, its history stays and gains nothing
  begin
    update public.work_emails set business_id = one, business_typed = 'Zztn Dee', said_no_to = array[two] where id = wd;
    rq2 := pg_temp.tn_add(cl_dee, 'zztn.d2@work.example.test', null, null, null);
    perform pg_temp.tn_name(cl_dee, rq2, 'Zztn Dee Two');
    got := pg_temp.tn_links(wd, one, two, three);
    delete from auth.users where id = dee;
    select to_jsonb(x) into js from public.work_emails x where x.id = wd;
    if got = 'linked other one' and pg_temp.tn_links(wd, one, two, three) = got and js -> 'business_typed' = 'null' and js -> 'said_no_to' = 'null' and js -> 'title' = 'null'
       and js ->> 'email' like 'former-%' and js ->> 'business_id' = one::text and not exists (select 1 from public.work_email_requests where profile_id = dee)
    then ok := ok + 1; else problems := problems || ('10 a former member: ' || coalesce(js::text, 'no row') || ', history ' || pg_temp.tn_links(wd, one, two, three)); end if;
    update public.work_emails set business_id = null where id = wd;
    got := pg_temp.tn_read(cl_bob, format('select count(*) || '' '' || count(m.name) from public.member_work(%L) m', dee));
    if got = '1 0' then ok := ok + 1; else problems := problems || ('10 member_work for a former member: ' || coalesce(got, 'null')); end if;
    def := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
    if position('private.former_member_signup' in def) > 0 and position('private.keep_contact_names' in def) > 0 and position('private.email_tries_forget' in def) > 0
       and position('city_id = null' in def) > 0 and position('guest_invites g where g.offline_id' in def) = 0
       and (length(def) - length(replace(def, 'business_typed = null, said_no_to = null', ''))) / 40 = 1
    then ok := ok + 1; else problems := problems || '10 make_former_member lost something, or empties the new columns more or less than once'::text; end if;
  exception when others then problems := problems || ('10 a former member: ' || sqlerrm); end;

  -- 11. an account being deleted and a back office one can't set a name
  begin
    rq_eve := pg_temp.tn_add(cl_eve, 'zztn.e1@work.example.test', null, null, null);
    rq_fay := pg_temp.tn_add(cl_fay, 'zztn.f1@work.example.test', null, null, null);
    got := concat_ws(' ', pg_temp.tn_name(cl_eve, rq_eve, 'Zztn Eve'), pg_temp.tn_name(cl_fay, rq_fay, 'Zztn Fay'));
    update public.profiles set deleting_at = now() where id = eve;
    update public.profiles set backoffice = true where id = fay;
    got := concat_ws(' / ', got, pg_temp.tn_name(cl_eve, rq_eve, 'Zztn After'), pg_temp.tn_name(cl_fay, rq_fay, 'Zztn After'));
    got := concat_ws(' / ', got, pg_temp.tn_now(format('select string_agg(business_typed, '', '' order by email) from public.work_email_requests where id in (%L, %L)', rq_eve, rq_fay)));
    if got = 'saved saved / ERR 42501 / ERR 42501 / Zztn Eve, Zztn Fay' then ok := ok + 1; else problems := problems || ('11 who can''t set a name: ' || coalesce(got, 'null')); end if;
    update public.profiles set backoffice = false where id = fay;   -- so the link checks below meet only ordinary members
  exception when others then problems := problems || ('11 who can''t set a name: ' || sqlerrm); end;

  -- 12. link_health(): nothing to say about a work card with a typed name and no page (Ann's first), with neither (Ann's
  --     second), or with a page (Cal's); as many checks as the function had without this migration's change to it
  begin
    insert into public.work_emails (profile_id, email) values (ann, 'zztn.a6@work.example.test') returning id into w2;
    execute $f$
    create function pg_temp.tn_health() returns jsonb language plpgsql as $q$
    begin
      update private.health_runs set at = now() - interval '1 hour' where id = 1;
      return public.link_health();
    end $q$ $f$;
    if (select business_typed is not null and business_id is null from public.work_emails where id = w) and (select business_typed is null and business_id is null from public.work_emails where id = w2)
       and (select business_id = one from public.work_emails where id = wc) then ok := ok + 1; else problems := problems || '12 premise: the three work cards aren''t as said'::text; end if;
    h1 := pg_temp.tn_health();
    if (h1 ->> 'ok')::boolean and h1 -> 'problems' = '[]' and not h1 ? 'cached' and (public.link_health() ->> 'cached')::boolean then ok := ok + 1;
    else problems := problems || ('12 link_health: ' || (h1 -> 'problems')::text); end if;
    if array(select jsonb_object_keys(h1) order by 1) = array['at', 'checks', 'ok', 'problems', 'sampled'] and has_function_privilege('service_role', 'public.link_health()', 'execute')
       and not has_function_privilege('anon', 'public.link_health()', 'execute') and not has_function_privilege('authenticated', 'public.link_health()', 'execute') then ok := ok + 1;
    else problems := problems || '12 link_health: the shape of its answer, or who can run it'::text; end if;
    -- the function with its three tests as they were: it counts the same, and reports the cards with no page
    def := pg_get_functiondef('public.link_health()'::regprocedure);
    got := '(select w.id::text from work_emails w where w.id = r.work_email_id and w.business_id is not null)';
    old_def := replace(def, '((private.resolve_card(r.code, null)).work_email_id is distinct from r.work_email_id or c->''face''->>''id'' is distinct from ' || got || ')', 'c->''face''->>''id'' is distinct from r.work_email_id::text');
    old_def := replace(old_def, '((private.resolve_card(r.card_token, r.work_email_id)).work_email_id is distinct from r.work_email_id or c->''face''->>''id'' is distinct from ' || got || ')', 'c->''face''->>''id'' is distinct from r.work_email_id::text');
    old_def := replace(old_def, 'if c is null or c->''face'' <> ''null''::jsonb or (private.resolve_card(wcode, null)).work_email_id is distinct from fa then', 'if c->''face''->>''id'' is distinct from fa::text then');
    if position('private.resolve_card' in def) = 0 or position('private.resolve_card' in old_def) > 0 then raise exception 'its three tests are not as this file expects'; end if;
    execute replace(old_def, 'FUNCTION public.link_health()', 'FUNCTION pg_temp.tn_old_health()');
    update private.health_runs set at = now() - interval '1 hour' where id = 1;
    h0 := pg_temp.tn_old_health();
    if (h0 ->> 'sampled')::boolean then skipped := skipped || '12 as many checks as before (it samples cards here, so two runs can differ)'::text;
    elsif h0 -> 'checks' = h1 -> 'checks' then ok := ok + 1; else problems := problems || format('12 link_health made %s checks, %s before', h1 ->> 'checks', h0 ->> 'checks'); end if;
    if h0 -> 'problems' @> '["a work card link fails", "an old work card link stopped working", "a new work card code does not work"]' then ok := ok + 1;
    else problems := problems || ('12 the three tests as they were find nothing: ' || (h0 -> 'problems')::text); end if;
  exception when others then problems := problems || ('12 link_health: ' || sqlerrm); end;

  -- 13. a broken link is reported, for each kind of work card and for link_health's own new code: one that doesn't open,
  --     one that opens the personal card, one that opens another work email's card. First by hand in the row (the old
  --     shared code made the same as another card's code), then through a resolve_card that goes wrong for that card.
  begin
    for r in select * from (values
      ('the personal card',           (select c.code from public.cards c where c.profile_id = ann and c.kind = 'personal')),
      ('another work email''s card',  (select c.code from public.cards c where c.work_email_id = wc))) v(label, sent) loop
      update public.profiles set card_token = r.sent where id = ann;
      h1 := pg_temp.tn_health();
      if h1 -> 'problems' ? 'an old work card link stopped working' then ok := ok + 1; else problems := problems || ('13 an old code that opens ' || r.label || ': ' || (h1 -> 'problems')::text); end if;
      update public.profiles set card_token = tok where id = ann;
    end loop;
    def := pg_get_functiondef('private.resolve_card(uuid,uuid)'::regprocedure);
    execute replace(def, 'FUNCTION private.resolve_card(', 'FUNCTION pg_temp.tn_resolve(');
    execute $f$
    create or replace function private.resolve_card(p_token uuid, p_face uuid) returns public.cards language plpgsql stable security definer set search_path = '' as $q$
    declare c public.cards; t text := current_setting('zztn.card', true); how text := current_setting('zztn.how', true);
    begin
      c := pg_temp.tn_resolve(p_token, p_face);
      if c.id is null or c.kind <> 'work' or not (c.id::text = t or (t = 'own' and c.code_changed_at is not null
           and exists (select 1 from public.profiles p where p.id = c.profile_id and p.handle like 'zzhealth%'))) then return c; end if;
      if how = 'shut' then return null; end if;
      if how = 'personal' then select * into c from public.cards x where x.profile_id = c.profile_id and x.kind = 'personal'; return c; end if;
      select * into c from public.cards x where x.kind = 'work' and x.id::text = current_setting('zztn.other', true);
      return c;
    end $q$ $f$;
    for r in select t.label, t.id, t.oth, h.how from (values
        ('a typed name', (select c.id::text from public.cards c where c.work_email_id = w),  (select c.id::text from public.cards c where c.work_email_id = w2)),
        ('no name',      (select c.id::text from public.cards c where c.work_email_id = w2), (select c.id::text from public.cards c where c.work_email_id = w)),
        ('a page',       (select c.id::text from public.cards c where c.work_email_id = wc), (select c.id::text from public.cards c where c.work_email_id = w)),
        ('its own',      'own',                                                              (select c.id::text from public.cards c where c.work_email_id = w))) t(label, id, oth),
      (values ('shut'), ('personal'), ('other')) h(how) loop
      perform set_config('zztn.card', r.id, true), set_config('zztn.how', r.how, true), set_config('zztn.other', r.oth, true);
      h1 := pg_temp.tn_health();
      if h1 -> 'problems' @> (case when r.id = 'own' then '["a new work card code does not work"]' else '["a work card link fails", "an old work card link stopped working"]' end)::jsonb
         and not (h1 ->> 'ok')::boolean then ok := ok + 1;
      else problems := problems || format('13 %s, %s: %s', r.label, r.how, h1 -> 'problems'); end if;
    end loop;
    perform set_config('zztn.card', '', true);
    execute def;
    -- the card found is right and the answer shows the wrong thing: no face for a page, a face for none
    def := pg_get_functiondef('private.card_json(public.cards)'::regprocedure);
    execute replace(def, 'FUNCTION private.card_json(', 'FUNCTION pg_temp.tn_json(');
    execute $f$
    create or replace function private.card_json(c public.cards) returns jsonb language plpgsql stable security definer set search_path = '' as $q$
    declare j jsonb := pg_temp.tn_json(c);
    begin
      if c.id::text = current_setting('zztn.card', true) then return j || jsonb_build_object('face', case when j -> 'face' = 'null' then jsonb_build_object('id', c.work_email_id) end); end if;
      return j;
    end $q$ $f$;
    foreach tgt in array array[w, wc] loop
      perform set_config('zztn.card', (select c.id::text from public.cards c where c.work_email_id = tgt), true);
      h1 := pg_temp.tn_health();
      if h1 -> 'problems' @> '["a work card link fails", "an old work card link stopped working"]' then ok := ok + 1; else problems := problems || ('13 the wrong face: ' || (h1 -> 'problems')::text); end if;
    end loop;
    perform set_config('zztn.card', '', true);
    execute def;
    h1 := pg_temp.tn_health();
    if h1 -> 'problems' = '[]' then ok := ok + 1; else problems := problems || ('13 put back: ' || (h1 -> 'problems')::text); end if;
  exception when others then problems := problems || ('13 a broken link: ' || sqlerrm); end;

  -- 14. nothing here made a business page, and the migration again changes nothing
  begin
    n := (select count(*) from public.businesses);
    if n = biz0 then ok := ok + 1; else problems := problems || format('14 %s business pages, %s expected', n, biz0); end if;
    select string_agg(md5(pg_get_functiondef(f::regprocedure)), ' ') into md from unnest(array['private.make_former_member(uuid)', 'public.link_health()', 'private.card_json(public.cards)',
      'public.member_work(uuid)', 'public.work_email_confirm(uuid)', 'private.work_email_link_write()']) f;
    select jsonb_agg(to_jsonb(x) order by x.id) into js from public.work_emails x where x.profile_id = ann;
    n := (select count(*) from public.work_email_links);
-- migration again
    select string_agg(md5(pg_get_functiondef(f::regprocedure)), ' ') into md2 from unnest(array['private.make_former_member(uuid)', 'public.link_health()', 'private.card_json(public.cards)',
      'public.member_work(uuid)', 'public.work_email_confirm(uuid)', 'private.work_email_link_write()']) f;
    got := concat_ws(' ', md = md2, js = (select jsonb_agg(to_jsonb(x) order by x.id) from public.work_emails x where x.profile_id = ann), n = (select count(*) from public.work_email_links),
      (select count(*) from pg_trigger where tgrelid = 'public.work_emails'::regclass and tgname = 'work_email_link_write'));
    got := concat_ws(' ', got, pg_temp.tn_write(cl_ann, format('update public.work_emails set business_id = %L where id = %L', two, w)));
    got := concat_ws(' ', got, (select count(*) from public.work_email_links) - n);
    if got = 't t t 1 1 1'
    then ok := ok + 1; else problems := problems || ('14 the migration a second time: ' || coalesce(got, 'null')); end if;
  exception when others then problems := problems || ('14 the migration again: ' || sqlerrm); end;
