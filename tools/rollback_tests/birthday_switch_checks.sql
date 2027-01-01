-- Checks for the birthday_switch migration (new look, ticket 104, part 1): the birthday switch, and a private row only
-- its owner reads.
-- People (all through pg_temp.test_member): Ann, whose private row has a value in every column; Ben, connected to her;
-- Cat, a stranger to both; Dee, whose request to Ann is still waiting; Eve, connected to Ann, whose account is deleted
-- in check 7; Fay, who has no private row until she uses the switch.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ann uuid; ben uuid; cat uuid; dee uuid; eve uuid; fay uuid; cl_ann text; cl_ben text; cl_cat text; cl_dee text; cl_eve text; cl_fay text; le uuid; ann_code uuid; ann_handle text; r record; c record; got text; want text; bad text; n int; own jsonb; j jsonb; base jsonb;

  perform set_config('request.jwt.claims', '{}', true);

  -- bs_read runs one query as a member (or, with null claims, as a stranger) and gives its one value as text, or
  -- 'ERR <sqlstate>'; bs_write runs one write the same way and gives the rows it changed, or 'ERR <sqlstate>'.
  execute $f$
  create function pg_temp.bs_read(cl text, q text, out res text) language plpgsql as $q$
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
  create function pg_temp.bs_write(cl text, q text, out res text) language plpgsql as $q$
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

  ann := pg_temp.test_member('zzbs.ann', 'Ann', p_business => 'Zzbs Ann Records', p_work_email => true);
  ben := pg_temp.test_member('zzbs.ben', 'Ben');
  cat := pg_temp.test_member('zzbs.cat', 'Cat');
  dee := pg_temp.test_member('zzbs.dee', 'Dee');
  eve := pg_temp.test_member('zzbs.eve', 'Eve');
  fay := pg_temp.test_member('zzbs.fay', 'Fay');
  cl_ann := json_build_object('sub', ann, 'role', 'authenticated')::text;
  cl_ben := json_build_object('sub', ben, 'role', 'authenticated')::text;
  cl_cat := json_build_object('sub', cat, 'role', 'authenticated')::text;
  cl_dee := json_build_object('sub', dee, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_fay := json_build_object('sub', fay, 'role', 'authenticated')::text;
  select handle into ann_handle from public.profiles where id = ann;
  select code into ann_code from public.cards where profile_id = ann and kind = 'personal';
  update public.profile_private set work_email = 'zzbs.ann@work.example.test', channels = '{"whatsapp": "zzbs-ann"}',
    card_shows = '{"email":true,"work_email":false,"channels":true}', birth_day = 3, birth_month = 4,
    business_lists = true, board_digest = true, emails_snoozed_until = now() + interval '2 days' where id = ann;
  update public.profile_private set birth_day = 9, birth_month = 10 where id = eve;
  delete from public.profile_private where id = fay;
  insert into public.connections (requester, addressee, status, source, accepted_at) values
    (ann, ben, 'accepted', 'app', now()), (eve, ann, 'accepted', 'app', now());
  insert into public.connections (requester, addressee, status, source) values (dee, ann, 'pending', 'app');
  insert into public.my_log_events (owner, name, happened_on) values (ben, 'Zzbs supper', '2025-02-03') returning id into le;
  insert into public.met_at (owner, member_id, log_event_id) values (ben, ann, le);

  -- 1. the column: yes, no or empty, nothing filled in, members' three grants, none for strangers
  begin
    select format_type(a.atttypid, a.atttypmod) || ' notnull=' || a.attnotnull || ' default=' || a.atthasdef || ' grants=' || coalesce(a.attacl::text, 'none') into got
    from pg_attribute a where a.attrelid = 'public.profile_private'::regclass and a.attname = 'birthday_shown' and not a.attisdropped;
    if got = 'boolean notnull=false default=false grants={authenticated=arw/postgres}' then ok := ok + 1;
    else problems := problems || ('1 the column is: ' || coalesce(got, 'not there')); end if;
    got := pg_temp.bs_read(cl_ann, format('select coalesce(birthday_shown::text, ''empty'') from public.profile_private where id = %L', ann));
    if got = 'empty' then ok := ok + 1; else problems := problems || ('1 a new member''s switch is ' || coalesce(got, 'nothing')); end if;
    if (select status from public.connections where requester = dee and addressee = ann) = 'pending' then ok := ok + 1;
    else problems := problems || '1 the waiting request isn''t waiting, so it tests nothing'::text; end if;
  exception when others then problems := problems || ('1 the column: ' || sqlerrm); end;

  -- 2. the switch empty, off, on, off again: who reads what. Ann saves it as Settings does (an upsert of id and the switch)
  for r in select * from (values (1, 'empty', null::boolean), (2, 'off', false), (3, 'on', true), (4, 'off again', false)) v(o, label, sw) order by o loop
    begin
      if r.sw is not null then
        got := pg_temp.bs_write(cl_ann, format('insert into public.profile_private (id, birthday_shown) values (%L, %L) on conflict (id) do update set id = excluded.id, birthday_shown = excluded.birthday_shown', ann, r.sw));
        if got = '1' then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': saving the switch gave ' || got); end if;
      end if;

      -- the table: Ben finds no row of Ann's, whichever column he asks for or searches by
      bad := '';
      for c in select a.attname from pg_attribute a where a.attrelid = 'public.profile_private'::regclass and a.attnum > 0 and not a.attisdropped order by a.attnum loop
        got := pg_temp.bs_read(cl_ben, format('select count(*)::text from (select %I from public.profile_private where id = %L) x', c.attname, ann));
        if got is distinct from '0' then bad := bad || ' ' || c.attname || '=' || coalesce(got, 'null'); end if;
      end loop;
      if bad = '' then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': Ben reads Ann''s row by column:' || bad); end if;
      got := pg_temp.bs_read(cl_ben, format('select count(*)::text from public.profile_private where birth_day = 3 and id <> %L', ben));
      if got = '0' then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': Ben finds rows by birthday: ' || coalesce(got, 'null')); end if;
      -- nobody but the owner, whoever asks for everything they can read
      bad := '';
      for c in select * from (values ('Ann', cl_ann, ann), ('Ben', cl_ben, ben), ('Cat', cl_cat, cat), ('Dee', cl_dee, dee), ('Eve', cl_eve, eve)) v(who, cl, id) loop
        got := pg_temp.bs_read(c.cl, 'select string_agg(x.id::text, '','') from (select * from public.profile_private) x');
        if got is distinct from c.id::text then bad := bad || ' ' || c.who || ' reads ' || coalesce(cardinality(string_to_array(got, ','))::text, 'no') || ' rows'; end if;
      end loop;
      if bad = '' then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': not only their own row:' || bad); end if;
      got := pg_temp.bs_read(null, 'select count(*)::text from public.profile_private');
      if got = 'ERR 42501' then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': a stranger at the table got ' || coalesce(got, 'null')); end if;

      -- the Birthdays view: Ben has one line for Ann, the birthday in it only while the switch is on
      select jsonb_build_array(jsonb_build_object('id', p.id, 'handle', p.handle, 'first_name', p.first_name, 'last_name', p.last_name, 'aka', p.aka, 'avatar_path', p.avatar_path,
        'birth_day', case when r.sw then 3 end, 'birth_month', case when r.sw then 4 end, 'connected_on', current_date, 'first_met_on', '2025-02-03'::date, 'first_met_where', 'Zzbs supper'))
        into j from public.profiles p where p.id = ann;
      got := pg_temp.bs_read(cl_ben, 'select jsonb_agg(to_jsonb(d))::text from public.my_contact_dates() d');
      if got::jsonb = j then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': Ben''s dates are ' || coalesce(got, 'nothing')); end if;
      bad := '';
      for c in select * from (values ('Cat', cl_cat), ('Dee', cl_dee)) v(who, cl) loop
        got := pg_temp.bs_read(c.cl, 'select count(*)::text from public.my_contact_dates()');
        if got is distinct from '0' then bad := bad || ' ' || c.who || '=' || coalesce(got, 'null'); end if;
      end loop;
      if bad = '' then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': dates for someone not connected:' || bad); end if;
      got := pg_temp.bs_read(null, 'select count(*)::text from public.my_contact_dates()');
      if got in ('0', 'ERR 42501') then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': dates for a stranger: ' || coalesce(got, 'null')); end if;

      -- Ann reads the whole of her own row, the birthday still saved
      select to_jsonb(x) into own from public.profile_private x where x.id = ann;
      got := pg_temp.bs_read(cl_ann, format('select to_jsonb(x)::text from (select * from public.profile_private where id = %L) x', ann));
      if got::jsonb = own and own ->> 'birth_day' = '3' and own ->> 'birth_month' = '4' and (own ->> 'birthday_shown')::boolean is not distinct from r.sw then ok := ok + 1;
      else problems := problems || ('2 ' || r.label || ': Ann''s own row, as she reads it, is ' || coalesce(got, 'nothing')); end if;
    exception when others then problems := problems || ('2 ' || r.label || ': ' || sqlerrm); end;
  end loop;

  -- 3. setting it: by update too; a first row; never someone else's; the upsert touches nothing else
  begin
    select to_jsonb(x) - 'birthday_shown' - 'updated_at' into base from public.profile_private x where x.id = ann;
    got := pg_temp.bs_write(cl_ann, format('update public.profile_private set birthday_shown = true where id = %L', ann));
    select to_jsonb(x) into own from public.profile_private x where x.id = ann;
    if got = '1' and own -> 'birthday_shown' = 'true'::jsonb and own - 'birthday_shown' - 'updated_at' = base then ok := ok + 1;
    else problems := problems || ('3 Ann''s update gave ' || coalesce(got, 'null')); end if;
    got := pg_temp.bs_write(cl_ann, format('insert into public.profile_private (id, birthday_shown) values (%L, false) on conflict (id) do update set id = excluded.id, birthday_shown = excluded.birthday_shown', ann));
    select to_jsonb(x) into own from public.profile_private x where x.id = ann;
    if got = '1' and own -> 'birthday_shown' = 'false'::jsonb and own - 'birthday_shown' - 'updated_at' = base then ok := ok + 1;
    else problems := problems || ('3 Ann''s upsert gave ' || coalesce(got, 'null') || ', or changed something else'); end if;
    got := pg_temp.bs_write(cl_ben, format('update public.profile_private set birthday_shown = true where id = %L', ann));
    if got = '0' then ok := ok + 1; else problems := problems || ('3 Ben''s update of Ann''s switch gave ' || coalesce(got, 'null')); end if;
    got := pg_temp.bs_write(cl_ben, format('insert into public.profile_private (id, birthday_shown) values (%L, true) on conflict (id) do update set id = excluded.id, birthday_shown = excluded.birthday_shown', ann));
    if got = 'ERR 42501' then ok := ok + 1; else problems := problems || ('3 Ben''s upsert of Ann''s switch gave ' || coalesce(got, 'null')); end if;
    got := pg_temp.bs_write(null, format('update public.profile_private set birthday_shown = true where id = %L', ann));
    if got = 'ERR 42501' then ok := ok + 1; else problems := problems || ('3 a stranger''s update gave ' || coalesce(got, 'null')); end if;
    select to_jsonb(x) into own from public.profile_private x where x.id = ann;
    if own -> 'birthday_shown' = 'false'::jsonb then ok := ok + 1; else problems := problems || '3 Ann''s switch was changed by someone else'::text; end if;
    got := pg_temp.bs_write(cl_fay, format('insert into public.profile_private (id, birthday_shown) values (%L, true) on conflict (id) do update set id = excluded.id, birthday_shown = excluded.birthday_shown', fay));
    select to_jsonb(x) into own from public.profile_private x where x.id = fay;
    if got = '1' and own -> 'birthday_shown' = 'true'::jsonb and own -> 'birth_day' = 'null'::jsonb then ok := ok + 1;
    else problems := problems || ('3 Fay''s first row gave ' || coalesce(got, 'null')); end if;
  exception when others then problems := problems || ('3 setting it: ' || sqlerrm); end;

  -- 4. the profile form's save (its five columns) leaves the switch as it was, and the new birthday is what shows
  begin
    perform pg_temp.bs_write(cl_ann, format('update public.profile_private set birthday_shown = true where id = %L', ann));
    got := pg_temp.bs_write(cl_ann, format('insert into public.profile_private (id, channels, card_shows, birth_day, birth_month) values (%L, %L, %L, 5, 6)
      on conflict (id) do update set id = excluded.id, channels = excluded.channels, card_shows = excluded.card_shows, birth_day = excluded.birth_day, birth_month = excluded.birth_month',
      ann, '{"whatsapp": "zzbs-ann"}', '{"email":true,"work_email":false,"channels":true}'));
    want := pg_temp.bs_read(cl_ben, format('select birth_day || ''/'' || birth_month from public.my_contact_dates() where id = %L', ann));
    if got = '1' and want = '5/6' then ok := ok + 1; else problems := problems || ('4 the form saved ' || coalesce(got, 'null') || ', then Ben reads ' || coalesce(want, 'nothing')); end if;
  exception when others then problems := problems || ('4 the profile form: ' || sqlerrm); end;

  -- 5. what a connection sees through the functions, the switch on and off: the same
  for r in select * from (values ('on', true), ('off', false)) v(label, sw) loop
    begin
      perform pg_temp.bs_write(cl_ann, format('update public.profile_private set birthday_shown = %L where id = %L', r.sw, ann));
      got := pg_temp.bs_read(cl_ben, format('select concat_ws('' '', x.email, x.work_email, x.channels ->> ''whatsapp'') from public.contact_emails() x where x.id = %L', ann));
      if got = 'zzbs.ann@example.test zzbs.ann@work.example.test zzbs-ann' then ok := ok + 1; else problems := problems || ('5 ' || r.label || ': contact_emails gives Ben ' || coalesce(got, 'nothing')); end if;
      got := pg_temp.bs_read(cl_ben, format('select concat_ws('' '', x ->> ''kind'', x ->> ''email'', x ->> ''phone'') from jsonb_array_elements(public.my_contacts_table() -> ''rows'') x where x ->> ''id'' = %L', ann));
      if got = 'connected zzbs.ann@example.test zzbs-ann' then ok := ok + 1; else problems := problems || ('5 ' || r.label || ': my_contacts_table gives Ben ' || coalesce(got, 'nothing')); end if;
      bad := '';
      for c in select * from (values ('Ben', cl_ben), ('Cat', cl_cat), ('a stranger', null)) v(who, cl) loop
        got := pg_temp.bs_read(c.cl, format('select concat_ws('' '', x ->> ''first_name'', x ->> ''email'', x -> ''channels'' ->> ''whatsapp'', case when x::text ~ ''birth'' then ''and a birthday'' end) from public.open_card(%L, %L) x', ann_handle, ann_code));
        if got is distinct from 'Ann zzbs.ann@example.test zzbs-ann' then bad := bad || ' ' || c.who || ': ' || coalesce(got, 'nothing'); end if;
      end loop;
      if bad = '' then ok := ok + 1; else problems := problems || ('5 ' || r.label || ': the card gives' || bad); end if;
    exception when others then problems := problems || ('5 ' || r.label || ': ' || sqlerrm); end;
  end loop;
  -- the two that run as the caller answer for the caller only: Ben's own setting, saved and read back; Ann's is as it was
  begin
    got := concat_ws(' ', pg_temp.bs_read(cl_ben, 'select public.business_lists_setting()::text'), pg_temp.bs_read(cl_ben, 'select ''saved'' from (select public.business_lists_set(false)) x'),
      pg_temp.bs_read(cl_ben, 'select public.business_lists_setting()::text'), pg_temp.bs_read(cl_ann, 'select public.business_lists_setting()::text'));
    if got = 'true saved false true' then ok := ok + 1; else problems := problems || ('5 the business lists switch answers ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('5 the business lists switch: ' || sqlerrm); end;

  -- 6. every function that reads the table as its caller is one of those two, and no view reads it: a new one has to be
  --    looked at against the rule that a row is its owner's
  begin
    select string_agg(p.oid::regproc::text, ', ' order by p.oid::regproc::text) into got from pg_proc p
    where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and not p.prosecdef and p.prosrc ~* '\mprofile_private\M';
    if got in ('business_lists_set, business_lists_setting', 'public.business_lists_set, public.business_lists_setting') then ok := ok + 1;
    else problems := problems || ('6 functions reading it as the caller: ' || coalesce(got, 'none')); end if;
    select string_agg(distinct w.ev_class::regclass::text, ', ') into got from pg_depend d join pg_rewrite w on w.oid = d.objid
    where d.classid = 'pg_rewrite'::regclass and d.refobjid = 'public.profile_private'::regclass;
    if got is null then ok := ok + 1; else problems := problems || ('6 views reading it: ' || got); end if;
    -- and only my_contact_dates gives a birthday (new-look 121's save and lock name one and give none: birth_year_checks.sql;
    -- new-look 111's is_under_18 says yes or no, and own_hay reads my_contact_dates: exact_email_search_checks.sql)
    select string_agg(p.proname, ', ' order by p.proname) into got from pg_proc p
    where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prosrc ~* '\mbirth_(day|month)\M'
      and p.proname not in ('birthday_save', 'birth_date_lock', 'is_under_18', 'own_hay');
    if got = 'my_contact_dates' then ok := ok + 1; else problems := problems || ('6 functions naming a birthday: ' || coalesce(got, 'none')); end if;
  exception when others then problems := problems || ('6 who reads it: ' || sqlerrm); end;

  -- 7. an account deleted takes its private row, the switch included; Ann keeps no birthday of theirs
  begin
    perform pg_temp.bs_write(cl_eve, format('update public.profile_private set birthday_shown = true where id = %L', eve));
    got := pg_temp.bs_read(cl_ann, format('select birth_day || ''/'' || birth_month from public.my_contact_dates() where id = %L', eve));
    if got = '9/10' then ok := ok + 1; else problems := problems || ('7 before: Ann reads Eve''s birthday as ' || coalesce(got, 'nothing')); end if;
    delete from auth.users where id = eve;
    got := pg_temp.bs_read(cl_ann, format('select birth_day || ''/'' || birth_month from public.my_contact_dates() where id = %L', eve));
    if got is null and not exists (select 1 from public.profile_private where id = eve) and exists (select 1 from public.profiles where id = eve and deleted_at is not null) then ok := ok + 1;
    else problems := problems || ('7 after: Ann reads ' || coalesce(got, 'nothing') || ', or the row is still there'); end if;
  exception when others then problems := problems || ('7 a deleted account: ' || sqlerrm); end;

  -- 8. the migration again changes nothing: the switch as Ann left it, and Ben still reads no row
  begin
    perform pg_temp.bs_write(cl_ann, format('update public.profile_private set birthday_shown = true where id = %L', ann));
-- migration again
    got := concat_ws(' ', pg_temp.bs_read(cl_ann, format('select birthday_shown::text from public.profile_private where id = %L', ann)),
      pg_temp.bs_read(cl_ben, format('select count(*)::text from public.profile_private where id = %L', ann)),
      pg_temp.bs_read(cl_ben, format('select birth_day || ''/'' || birth_month from public.my_contact_dates() where id = %L', ann)));
    if got = 'true 0 5/6' then ok := ok + 1; else problems := problems || ('8 after the migration again: ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('8 the migration again: ' || sqlerrm); end;
