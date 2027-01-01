-- Checks for the birth_year migration (new look, ticket 121, part 1a): the year's store, the one call that saves a date
-- of birth, and the lock from then on.
-- People (all through pg_temp.test_member): Ana, who saves 14 March 1988; Ben, connected to her, with a day and month and
-- no year; Cat, on whom every refused date is tried; Dee, whose account is being deleted for a while; Eve, who saves a
-- date and is then deleted; Fay, who has no private row; Kit, who is under 16; Ofc, the office account, if there is none.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ana uuid; ben uuid; cat uuid; dee uuid; eve uuid; fay uuid; kit uuid; ofc uuid; cl_ana text; cl_ben text; cl_cat text; cl_dee text; cl_eve text; cl_fay text; cl_kit text; ana_code uuid; ana_handle text; r record; c record; got text; want text; bad text; n int; own jsonb; base jsonb; tmrw date := (now() at time zone 'utc')::date + 1; young int := extract(year from now())::int - 10;

  perform set_config('request.jwt.claims', '{}', true);

  -- by_read runs one query as a member (or, with null claims, as a stranger) and gives its one value as text, or
  -- 'ERR <sqlstate>'; by_write runs one write the same way and gives the rows it changed, or 'ERR <sqlstate>'; by_save
  -- makes the call by its argument names and gives its state; by_date reads what is stored, as day/month/year.
  execute $f$
  create function pg_temp.by_read(cl text, q text, out res text) language plpgsql as $q$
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
  create function pg_temp.by_write(cl text, q text, out res text) language plpgsql as $q$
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
  execute $f$
  create function pg_temp.by_save(cl text, d int, m int, y int, out res text) language plpgsql as $q$
  begin
    res := pg_temp.by_read(cl, format('select public.birthday_save(p_day => %L, p_month => %L, p_year => %L) ->> ''state''', d, m, y));
  end $q$ $f$;
  execute $f$
  create function pg_temp.by_date(who uuid, out res text) language plpgsql as $q$
  begin
    select concat_ws('/', coalesce(j ->> 'birth_day', '-'), coalesce(j ->> 'birth_month', '-'), coalesce(j ->> 'birth_year', '-')) into res
    from (select to_jsonb(x) as j from public.profile_private x where x.id = who) y;
    res := coalesce(res, 'no row');
  end $q$ $f$;

  ana := pg_temp.test_member('zzby.ana', 'Ana');
  ben := pg_temp.test_member('zzby.ben', 'Ben');
  cat := pg_temp.test_member('zzby.cat', 'Cat');
  dee := pg_temp.test_member('zzby.dee', 'Dee');
  eve := pg_temp.test_member('zzby.eve', 'Eve');
  fay := pg_temp.test_member('zzby.fay', 'Fay');
  kit := pg_temp.test_member('zzby.kit', 'Kit');
  select id into ofc from public.profiles where backoffice and deleted_at is null and deleting_at is null limit 1;
  if ofc is null then
    ofc := pg_temp.test_member('zzby.ofc', 'Ofc');
    update public.profiles set backoffice = true where id = ofc;
  end if;
  cl_ana := json_build_object('sub', ana, 'role', 'authenticated')::text;
  cl_ben := json_build_object('sub', ben, 'role', 'authenticated')::text;
  cl_cat := json_build_object('sub', cat, 'role', 'authenticated')::text;
  cl_dee := json_build_object('sub', dee, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_fay := json_build_object('sub', fay, 'role', 'authenticated')::text;
  cl_kit := json_build_object('sub', kit, 'role', 'authenticated')::text;
  select handle into ana_handle from public.profiles where id = ana;
  select code into ana_code from public.cards where profile_id = ana and kind = 'personal';
  update public.profile_private set birth_day = 9, birth_month = 10 where id = ben;
  update public.profile_private set birth_day = 5, birth_month = 6 where id = cat;
  update public.profile_private set birthday_shown = true where id = ana;
  delete from public.profile_private where id = fay;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ana, ben, 'accepted', 'app', now());

  -- 1. the column and the call: nothing filled in, read by members only, written by the call only; strangers have neither
  begin
    select format_type(a.atttypid, a.atttypmod) || ' notnull=' || a.attnotnull || ' default=' || a.atthasdef || ' grants=' || coalesce(a.attacl::text, 'none') into got
    from pg_attribute a where a.attrelid = 'public.profile_private'::regclass and a.attname = 'birth_year' and not a.attisdropped;
    if got = 'smallint notnull=false default=false grants={authenticated=r/postgres}' then ok := ok + 1;
    else problems := problems || ('1 the column is: ' || coalesce(got, 'not there')); end if;
    if has_column_privilege('authenticated', 'public.profile_private', 'birth_year', 'SELECT') and not has_column_privilege('authenticated', 'public.profile_private', 'birth_year', 'INSERT, UPDATE, REFERENCES')
       and not has_column_privilege('anon', 'public.profile_private', 'birth_year', 'SELECT, INSERT, UPDATE, REFERENCES') then ok := ok + 1;
    else problems := problems || '1 who may read or write the column'::text; end if;
    if has_function_privilege('authenticated', 'public.birthday_save(int, int, int)', 'execute') and not has_function_privilege('anon', 'public.birthday_save(int, int, int)', 'execute')
       and (select p.prosecdef and p.proconfig = array['search_path=""'] from pg_proc p where p.oid = 'public.birthday_save(int, int, int)'::regprocedure) then ok := ok + 1;
    else problems := problems || '1 who may make the call, or how it runs'::text; end if;
    got := concat_ws(' ', pg_temp.by_save(null, 14, 3, 1988), pg_temp.by_read(null, 'select count(birth_year)::text from public.profile_private'));
    if got = 'ERR 42501 ERR 42501' then ok := ok + 1; else problems := problems || ('1 a stranger got ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('1 the column and the call: ' || sqlerrm); end;

  -- 2. each refused date stores nothing, on a row with a day and month (Cat) and where there is no row (Fay)
  for r in select * from (values
      ('no day', null, 3, 1988, 'missing'), ('no month', 14, null, 1988, 'missing'), ('no year', 14, 3, null, 'missing'), ('nothing', null, null, null, 'missing'),
      ('31 February', 31, 2, 1988, 'not_a_date'), ('30 February in a leap year', 30, 2, 1988, 'not_a_date'), ('29 February 1987', 29, 2, 1987, 'not_a_date'),
      ('29 February 1900', 29, 2, 1900, 'not_a_date'), ('31 April', 31, 4, 1988, 'not_a_date'), ('32 March', 32, 3, 1988, 'not_a_date'),
      ('day 0', 0, 3, 1988, 'not_a_date'), ('day -1', -1, 3, 1988, 'not_a_date'), ('month 0', 14, 0, 1988, 'not_a_date'), ('month 13', 14, 13, 1988, 'not_a_date'),
      ('31 December 1899', 31, 12, 1899, 'out_of_range'), ('year 88', 14, 3, 88, 'out_of_range'), ('a huge year', 14, 3, 2147483647, 'out_of_range'),
      ('tomorrow', extract(day from tmrw)::int, extract(month from tmrw)::int, extract(year from tmrw)::int, 'out_of_range')) v(label, d, m, y, st) loop
    begin
      select to_jsonb(x) into base from public.profile_private x where x.id = cat;
      got := pg_temp.by_save(cl_cat, r.d, r.m, r.y); want := pg_temp.by_save(cl_fay, r.d, r.m, r.y);
      select to_jsonb(x) into own from public.profile_private x where x.id = cat;
      if got = r.st and want = r.st and own = base and pg_temp.by_date(fay) = 'no row' then ok := ok + 1;
      else problems := problems || ('2 ' || r.label || ': ' || coalesce(got, 'null') || ' and ' || coalesce(want, 'null') || ', then ' || pg_temp.by_date(cat) || ' and ' || pg_temp.by_date(fay)); end if;
    exception when others then problems := problems || ('2 ' || r.label || ': ' || sqlerrm); end;
  end loop;
  -- ... and leaves the next good save free: a leap day, the first day taken, and someone under 16 (age isn't asked here)
  begin
    got := concat_ws(' ', pg_temp.by_save(cl_cat, 29, 2, 2000), pg_temp.by_date(cat));
    if got = 'saved 29/2/2000' then ok := ok + 1; else problems := problems || ('2 Cat''s good save: ' || got); end if;
    got := concat_ws(' ', pg_temp.by_save(cl_fay, 1, 1, 1900), pg_temp.by_date(fay));
    if got = 'saved 1/1/1900' then ok := ok + 1; else problems := problems || ('2 Fay''s good save, her first row: ' || got); end if;
    got := concat_ws(' ', pg_temp.by_save(cl_kit, 2, 1, young), pg_temp.by_date(kit));
    if got = 'saved 2/1/' || young then ok := ok + 1; else problems := problems || ('2 Kit''s save: ' || got); end if;
    want := pg_temp.by_read(cl_kit, format('select public.birthday_save(3, 1, %s)::text', young));
    if want::jsonb = '{"state": "locked"}'::jsonb then ok := ok + 1; else problems := problems || ('2 the answer holds more than its state: ' || coalesce(want, 'nothing')); end if;
  exception when others then problems := problems || ('2 a good save: ' || sqlerrm); end;

  -- 3. who else is refused: no sign-in, no profile, the office account, an account being deleted (free again when it stays)
  begin
    got := concat_ws(' ', pg_temp.by_save('{"role":"authenticated"}', 14, 3, 1988), pg_temp.by_save(json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, 14, 3, 1988));
    if got = 'not_member not_member' then ok := ok + 1; else problems := problems || ('3 no member got ' || got); end if;
    want := pg_temp.by_date(ofc);
    got := pg_temp.by_save(json_build_object('sub', ofc, 'role', 'authenticated')::text, 14, 3, 1988);
    if got = 'office' and pg_temp.by_date(ofc) = want then ok := ok + 1; else problems := problems || ('3 the office account got ' || coalesce(got, 'null')); end if;
    update public.profiles set deleting_at = now() where id = dee;
    got := concat_ws(' ', pg_temp.by_save(cl_dee, 14, 3, 1988), pg_temp.by_date(dee));
    update public.profiles set deleting_at = null where id = dee;
    got := concat_ws(' ', got, pg_temp.by_save(cl_dee, 14, 3, 1988), pg_temp.by_date(dee));
    if got = 'leaving -/-/- saved 14/3/1988' then ok := ok + 1; else problems := problems || ('3 an account being deleted, then kept: ' || got); end if;
  exception when others then problems := problems || ('3 who is refused: ' || sqlerrm); end;

  -- 4. Ana saves once; no second save by the call, of any of the three
  begin
    got := concat_ws(' ', pg_temp.by_save(cl_ana, 14, 3, 1988), pg_temp.by_date(ana));
    if got = 'saved 14/3/1988' then ok := ok + 1; else problems := problems || ('4 Ana''s save: ' || got); end if;
    got := pg_temp.by_read(cl_ana, format('select concat_ws(''/'', birth_day, birth_month, birth_year) from (select * from public.profile_private where id = %L) x', ana));
    if got = '14/3/1988' then ok := ok + 1; else problems := problems || ('4 Ana reads her own as ' || coalesce(got, 'nothing')); end if;
    for r in select * from (values ('the day', 15, 3, 1988), ('the month', 14, 4, 1988), ('the year', 14, 3, 1989), ('the same again', 14, 3, 1988), ('nothing', null, null, null), ('31 February', 31, 2, 1988)) v(label, d, m, y) loop
      got := concat_ws(' ', pg_temp.by_save(cl_ana, r.d, r.m, r.y), pg_temp.by_date(ana));
      if got = 'locked 14/3/1988' then ok := ok + 1; else problems := problems || ('4 Ana''s second save, ' || r.label || ': ' || got); end if;
    end loop;
  exception when others then problems := problems || ('4 saving once: ' || sqlerrm); end;

  -- 5. nor by any write of her own to the table. Day and month are kept quietly and the write goes through ('1'); the year,
  --    moving the row and deleting it are refused
  for r in select * from (values
      ('the day', 'update public.profile_private set birth_day = 15 where id = %1$L', '1'),
      ('the month', 'update public.profile_private set birth_month = 4 where id = %1$L', '1'),
      ('both emptied', 'update public.profile_private set birth_day = null, birth_month = null where id = %1$L', '1'),
      ('an upsert', 'insert into public.profile_private (id, birth_day, birth_month) values (%1$L, 15, 4) on conflict (id) do update set id = excluded.id, birth_day = excluded.birth_day, birth_month = excluded.birth_month', '1'),
      ('an upsert that empties it', 'insert into public.profile_private (id, birth_day, birth_month) values (%1$L, null, null) on conflict (id) do update set id = excluded.id, birth_day = excluded.birth_day, birth_month = excluded.birth_month', '1'),
      ('the year', 'update public.profile_private set birth_year = 1989 where id = %1$L', 'ERR 42501'),
      ('the year emptied', 'update public.profile_private set birth_year = null where id = %1$L', 'ERR 42501'),
      ('an upsert of the year', 'insert into public.profile_private (id, birth_year) values (%1$L, 1989) on conflict (id) do update set birth_year = excluded.birth_year', 'ERR 42501'),
      ('a second row', 'insert into public.profile_private (id, birth_day, birth_month) values (%1$L, 15, 4)', 'ERR 23505'),
      ('the row given another id', 'update public.profile_private set id = gen_random_uuid(), birth_day = 15 where id = %1$L', 'ERR 42501'),
      ('the row deleted', 'delete from public.profile_private where id = %1$L', 'ERR 42501')) v(label, q, res) loop
    begin
      got := pg_temp.by_write(cl_ana, format(r.q, ana));
      if got = r.res and pg_temp.by_date(ana) = '14/3/1988' then ok := ok + 1;
      else problems := problems || ('5 ' || r.label || ' gave ' || coalesce(got, 'null') || ', then ' || pg_temp.by_date(ana)); end if;
    exception when others then problems := problems || ('5 ' || r.label || ': ' || sqlerrm); end;
  end loop;
  -- ... nor by the functions that write the row for her, which still do their own job
  begin
    got := concat_ws(' ', pg_temp.by_read(cl_ana, 'select ''lists'' from (select public.business_lists_set(false)) x'), pg_temp.by_read(cl_ana, 'select ''snooze'' from (select public.set_email_snooze(now() + interval ''1 day'')) x'));
    select to_jsonb(x) into own from public.profile_private x where x.id = ana;
    if got = 'lists snooze' and own ->> 'business_lists' = 'false' and own ->> 'emails_snoozed_until' is not null and pg_temp.by_date(ana) = '14/3/1988' then ok := ok + 1;
    else problems := problems || ('5 the lists switch and the snooze: ' || coalesce(got, 'nothing') || ', then ' || pg_temp.by_date(ana)); end if;
    -- a write to someone else's row changes nothing there, and the call takes no one else's id
    got := concat_ws(' ', pg_temp.by_write(cl_ben, format('update public.profile_private set birth_day = 1 where id = %L', ana)), pg_temp.by_date(ana));
    if got = '0 14/3/1988' then ok := ok + 1; else problems := problems || ('5 Ben''s write to Ana''s row: ' || got); end if;
  exception when others then problems := problems || ('5 other writes: ' || sqlerrm); end;

  -- 6. the profile form's save (its five columns, app.js): with a year stored it goes through, saves the rest, leaves the date
  begin
    want := 'insert into public.profile_private (id, channels, card_shows, birth_day, birth_month) values (%L, %L, %L, %L, %L)
      on conflict (id) do update set id = excluded.id, channels = excluded.channels, card_shows = excluded.card_shows, birth_day = excluded.birth_day, birth_month = excluded.birth_month';
    for r in select * from (values ('the date as stored', 14, 3, 'one'), ('another date', 15, 4, 'two'), ('no date', null, null, 'three')) v(label, d, m, ch) loop
      got := pg_temp.by_write(cl_ana, format(want, ana, json_build_object('whatsapp', 'zzby-' || r.ch), '{"email":true,"work_email":false,"channels":true}', r.d, r.m));
      select to_jsonb(x) into own from public.profile_private x where x.id = ana;
      if got = '1' and own -> 'channels' ->> 'whatsapp' = 'zzby-' || r.ch and own -> 'card_shows' ->> 'email' = 'true' and pg_temp.by_date(ana) = '14/3/1988' then ok := ok + 1;
      else problems := problems || ('6 Ana''s form with ' || r.label || ' gave ' || coalesce(got, 'null') || ', then ' || pg_temp.by_date(ana)); end if;
    end loop;
    -- Ben has no year: his form changes and empties day and month as before, then he saves the three once and is locked
    got := concat_ws(' ', pg_temp.by_date(ben), pg_temp.by_write(cl_ben, format(want, ben, '{}', '{"channels":true}', 11, 12)), pg_temp.by_date(ben));
    if got = '9/10/- 1 11/12/-' then ok := ok + 1; else problems := problems || ('6 Ben''s form: ' || got); end if;
    got := concat_ws(' ', pg_temp.by_write(cl_ben, format(want, ben, '{}', '{"channels":true}', null, null)), pg_temp.by_date(ben), pg_temp.by_write(cl_ben, format(want, ben, '{}', '{"channels":true}', 11, 12)), pg_temp.by_date(ben));
    if got = '1 -/-/- 1 11/12/-' then ok := ok + 1; else problems := problems || ('6 Ben''s form, emptied and set again: ' || got); end if;
    got := concat_ws(' ', pg_temp.by_save(cl_ben, 12, 11, 1990), pg_temp.by_date(ben), pg_temp.by_save(cl_ben, 11, 12, 1990), pg_temp.by_write(cl_ben, format(want, ben, '{}', '{"channels":true}', 11, 12)), pg_temp.by_date(ben));
    if got = 'saved 12/11/1990 locked 1 12/11/1990' then ok := ok + 1; else problems := problems || ('6 Ben''s one save: ' || got); end if;
  exception when others then problems := problems || ('6 the profile form: ' || sqlerrm); end;

  -- 7. Ben, connected to Ana, whose birthday switch is on, reads the day and month and never the year
  begin
    got := concat_ws(' ', pg_temp.by_read(cl_ben, format('select count(*)::text from (select birth_year from public.profile_private where id = %L) x', ana)),
      pg_temp.by_read(cl_ben, format('select count(*)::text from public.profile_private where birth_year is not null and id <> %L', ben)));
    if got = '0 0' then ok := ok + 1; else problems := problems || ('7 Ben at the table: ' || got); end if;
    got := pg_temp.by_read(cl_ben, format('select to_jsonb(d)::text from public.my_contact_dates() d where d.id = %L', ana));
    if got::jsonb ->> 'birth_day' = '14' and got::jsonb ->> 'birth_month' = '3' and not got::jsonb ? 'birth_year' and got !~ '[^0-9a-f-]1988[^0-9a-f-]' then ok := ok + 1;
    else problems := problems || ('7 Ben''s dates give ' || coalesce(got, 'nothing')); end if;
    for c in select * from (values
        ('the card, as Ben', cl_ben, format('select public.open_card(%L, %L)::text', ana_handle, ana_code)),
        ('the card, as a stranger', null, format('select public.open_card(%L, %L)::text', ana_handle, ana_code)),
        ('contact_emails', cl_ben, format('select to_jsonb(x)::text from public.contact_emails() x where x.id = %L', ana)),
        ('my_contacts_table', cl_ben, 'select public.my_contacts_table()::text')) v(label, cl, q) loop
      got := pg_temp.by_read(c.cl, c.q);
      if length(got) > 20 and got !~ 'birth_' and got !~ '[^0-9a-f-]1988[^0-9a-f-]' then ok := ok + 1; else problems := problems || ('7 ' || c.label || ' gives ' || coalesce(got, 'nothing')); end if;
    end loop;
  exception when others then problems := problems || ('7 what Ben reads: ' || sqlerrm); end;

  -- 8. every function that names the year is one of the three here, no function reads the whole row, and no view reads the
  --    table: a new one has to be looked at against the rule that the year is its owner's
  begin
    select string_agg(p.proname, ', ' order by p.proname) into got from pg_proc p
    where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prosrc ~* '\mbirth_year\M';
    if got in ('birth_date_lock, birthday_save', 'birth_date_lock, birthday_save, is_under_18') then   -- the last one says yes or no, to the database only (exact_email_search)
      ok := ok + 1; else problems := problems || ('8 functions naming the year: ' || coalesce(got, 'none')); end if;
    select string_agg(distinct p.proname, ', ') into got from pg_proc p, regexp_matches(p.prosrc, '\mprofile_private\s+(?:as\s+)?(\w+)', 'gi') a(m)
    where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
      and p.prosrc ~* ('\m' || a.m[1] || '\.\*|\m(to_jsonb?|row_to_json|jsonb?_agg|row)\s*\(\s*' || a.m[1] || '\s*\)');
    if got is null then ok := ok + 1; else problems := problems || ('8 functions reading the whole row: ' || got); end if;
    select string_agg(distinct p.proname, ', ') into got from pg_proc p
    where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
      and (p.prosrc ~* 'select\s+\*\s+(into\s+\w+\s+)?from\s+(public\.)?profile_private\M' or p.prosrc ~* '\mprofile_private%rowtype');
    if got is null then ok := ok + 1; else problems := problems || ('8 functions reading every column: ' || got); end if;
    select string_agg(distinct w.ev_class::regclass::text, ', ') into got from pg_depend d join pg_rewrite w on w.oid = d.objid
    where d.classid = 'pg_rewrite'::regclass and d.refobjid = 'public.profile_private'::regclass;
    if got is null then ok := ok + 1; else problems := problems || ('8 views reading it: ' || got); end if;
  exception when others then problems := problems || ('8 who reads it: ' || sqlerrm); end;

  -- 9. room for a wrong date to be put right: the table's owner can change a stored date, only to a real one; Ana still can't
  begin
    execute 'update public.profile_private set birth_day = 15, birth_month = 4, birth_year = 1987 where id = $1' using ana;
    got := concat_ws(' ', pg_temp.by_date(ana), pg_temp.by_save(cl_ana, 14, 3, 1988), pg_temp.by_write(cl_ana, format('update public.profile_private set birth_day = 1 where id = %L', ana)), pg_temp.by_date(ana));
    if got = '15/4/1987 locked 1 15/4/1987' then ok := ok + 1; else problems := problems || ('9 put right by the owner: ' || got); end if;
  exception when others then problems := problems || ('9 put right by the owner: ' || sqlerrm); end;
  for r in select * from (values ('31 February', '31', '2', '1988'), ('29 February 1987', '29', '2', '1987'), ('29 February 1900', '29', '2', '1900'), ('31 April', '31', '4', '1988'),
      ('no day or month', 'null', 'null', '1988'), ('no day', 'null', '3', '1988'), ('1899', '14', '3', '1899')) v(label, d, m, y) loop
    begin
      execute format('update public.profile_private set birth_day = %s, birth_month = %s, birth_year = %s where id = %L', r.d, r.m, r.y, ana);
      problems := problems || ('9 the table took ' || r.label);
    exception when check_violation then ok := ok + 1;
      when others then problems := problems || ('9 ' || r.label || ': ' || sqlerrm); end;
  end loop;
  begin
    execute 'update public.profile_private set birth_day = 29, birth_month = 2, birth_year = 2000 where id = $1' using ana;
    execute 'update public.profile_private set birth_day = 14, birth_month = 3, birth_year = 1988 where id = $1' using ana;
    if pg_temp.by_date(ana) = '14/3/1988' then ok := ok + 1; else problems := problems || ('9 back again: ' || pg_temp.by_date(ana)); end if;
  exception when others then problems := problems || ('9 a real leap day: ' || sqlerrm); end;

  -- 10. a deleted account takes the date with it, and its old token saves none
  begin
    got := concat_ws(' ', pg_temp.by_save(cl_eve, 7, 8, 1979), pg_temp.by_date(eve));
    delete from auth.users where id = eve;
    got := concat_ws(' ', got, pg_temp.by_date(eve), pg_temp.by_save(cl_eve, 7, 8, 1979), pg_temp.by_date(eve));
    if got = 'saved 7/8/1979 no row not_member no row' and exists (select 1 from public.profiles where id = eve and deleted_at is not null) then ok := ok + 1;
    else problems := problems || ('10 a deleted account: ' || got); end if;
  exception when others then problems := problems || ('10 a deleted account: ' || sqlerrm); end;

  -- 11. the migration again changes nothing: the date as it was, still locked, one trigger and one check
  begin
-- migration again
    got := concat_ws(' ', pg_temp.by_date(ana), pg_temp.by_save(cl_ana, 1, 1, 1990), pg_temp.by_write(cl_ana, format('update public.profile_private set birth_day = 1 where id = %L', ana)), pg_temp.by_date(ana));
    select count(*) into n from pg_trigger where tgrelid = 'public.profile_private'::regclass and tgname = 'birth_date_lock' and tgenabled = 'O';
    if got = '14/3/1988 locked 1 14/3/1988' and n = 1 and (select convalidated from pg_constraint where conrelid = 'public.profile_private'::regclass and conname = 'birth_date_real') then ok := ok + 1;
    else problems := problems || ('11 after the migration again: ' || got); end if;
  exception when others then problems := problems || ('11 the migration again: ' || sqlerrm); end;
