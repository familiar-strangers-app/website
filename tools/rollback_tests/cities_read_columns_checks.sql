-- Checks for the cities_read_columns migration (new look, ticket 65c part 1): members read five columns of the cities list,
-- strangers read what they did, nobody writes it, and a member's main city still saves every way the app sends it.
-- Holds on a database that already has the migration. Every check catches its own error.
-- declare: ann uuid; akl uuid; wlg uuid; n int; n2 int; txt text; c text; t text; v_city text; v_id uuid; v_cc text; r record;
  perform set_config('request.jwt.claims', '{}', true);
  ann := pg_temp.test_member('zz65c.ann', 'Ann', 'Zzcities', 'Zz65cville');
  select id into akl from public.cities where name = 'Auckland' and country_code = 'NZ' and main;
  select id into wlg from public.cities where name = 'Wellington' and country_code = 'NZ' and main;
  insert into public.cities (name, region, country_code) values ('Zz65ctown', 'Zz65cland', 'NZ');

  -- 1. a member: the five columns, the app's own read, and nothing else of the table
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into n from (select id, name, region, country_code, main from public.cities) q;
    select count(*) into n2 from (select id, name, country_code from public.cities where main is true order by name) q;
    if n >= 126 and n2 >= 125 and n2 < n then ok := ok + 1; else problems := problems || format('member: read %s cities, %s main ones', n, n2); end if;
    foreach c in array array['select count(osm_type) from public.cities', 'select count(osm_id) from public.cities', 'select count(created_at) from public.cities',
        'select count(x) from (select * from public.cities) x', 'select count(*) from public.cities where osm_id = 1', 'select count(id) from public.cities where created_at > now()',
        'select count(to_jsonb(k)) from public.cities k'] loop
      begin
        execute c into n;
        problems := problems || ('member could: ' || c);
      exception when insufficient_privilege then ok := ok + 1; end;
    end loop;
    reset role;
  exception when others then reset role; problems := problems || ('what a member reads: ' || sqlerrm); end;

  -- 2. a stranger: three columns of main cities, as before
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    select count(*), count(*) filter (where name = 'Zz65ctown') into n, n2 from (select id, name, country_code from public.cities) q;
    if n >= 125 and n2 = 0 then ok := ok + 1; else problems := problems || format('stranger: read %s cities, %s of them not main', n, n2); end if;
    foreach c in array array['region', 'main', 'osm_type', 'osm_id', 'created_at'] loop
      begin
        execute format('select count(%I) from public.cities', c) into n;
        problems := problems || ('stranger: read cities.' || c);
      exception when insufficient_privilege then ok := ok + 1; end;
    end loop;
    reset role;
  exception when others then reset role; problems := problems || ('what a stranger reads: ' || sqlerrm); end;

  -- 3. nobody writes the list
  begin
    foreach t in array array['anon', 'authenticated'] loop
      perform set_config('request.jwt.claims', case t when 'anon' then '{"role":"anon"}' else json_build_object('sub', ann, 'role', 'authenticated')::text end, true);
      execute 'set local role ' || t;
      foreach c in array array['insert into public.cities (name, country_code) values (''Zz65c mine'', ''NZ'')',
          'update public.cities set main = true where name = ''Zz65ctown''', 'update public.cities set name = ''Zz65c mine''', 'delete from public.cities where name = ''Zz65ctown'''] loop
        begin
          execute c;
          problems := problems || (t || ' could: ' || c);
        exception when insufficient_privilege then ok := ok + 1; end;
      end loop;
      reset role;
    end loop;
  exception when others then reset role; problems := problems || ('writes: ' || sqlerrm); end;

  -- 4. from the catalog: exactly these grants, and the two policies as they were
  begin
    select string_agg(g.grantee || ' ' || g.column_name, ', ' order by g.grantee, g.column_name) into txt
    from information_schema.column_privileges g where g.table_schema = 'public' and g.table_name = 'cities' and g.privilege_type = 'SELECT' and g.grantee in ('anon', 'authenticated', 'PUBLIC');
    if txt = 'anon country_code, anon id, anon name, authenticated country_code, authenticated id, authenticated main, authenticated name, authenticated region'
       and not has_table_privilege('authenticated', 'public.cities', 'SELECT') and not has_table_privilege('anon', 'public.cities', 'SELECT')
    then ok := ok + 1; else problems := problems || ('column grants: ' || coalesce(txt, 'none')); end if;
    select string_agg(policyname || ' / ' || roles::text || ' / ' || cmd || ' / ' || qual, ', ' order by policyname) into txt from pg_policies where schemaname = 'public' and tablename = 'cities';
    if txt = 'anyone reads main cities / {anon} / SELECT / (main IS TRUE), signed in read cities / {authenticated} / SELECT / true'
    then ok := ok + 1; else problems := problems || ('policies: ' || coalesce(txt, 'none')); end if;
  exception when others then problems := problems || ('the catalog: ' || sqlerrm); end;

  -- 5. a member's main city, each way it is sent, in this order; each asks for the row back, as the app does
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    set local role authenticated;
    for r in select * from (values
        (1, 'a pick, over typed words', 'both', 'Auckland', akl, 'Auckland', akl, 'NZ'),
        (2, 'the same pick again', 'both', 'Auckland', akl, 'Auckland', akl, 'NZ'),
        (3, 'another pick', 'both', 'Wellington', wlg, 'Wellington', wlg, 'NZ'),
        (4, 'cleared', 'both', null, null, null, null, null),
        (5, 'typed, with no list to pick from', 'both', ' auckland ', null, ' auckland ', akl, 'NZ'),
        (6, 'typed, on no list', 'both', 'Zz65cville', null, 'Zz65cville', null, null),
        (7, 'typed, a city that is not a main one', 'both', 'Zz65ctown', null, 'Zz65ctown', null, null),
        (8, 'the city alone, a main one', 'city', 'Wellington', null, 'Wellington', wlg, 'NZ'),
        (9, 'the city alone, the same', 'city', 'Wellington', null, 'Wellington', wlg, 'NZ'),
        (10, 'the city alone, another main one', 'city', 'Auckland', null, 'Auckland', akl, 'NZ'),
        (11, 'the city alone, typed', 'city', 'Zz65cville', null, 'Zz65cville', null, null),
        (12, 'something else saved, typed words kept', 'none', null, null, 'Zz65cville', null, null),
        (13, 'a pick after it', 'both', 'Auckland', akl, 'Auckland', akl, 'NZ'),
        (14, 'something else saved, the link kept', 'none', null, null, 'Auckland', akl, 'NZ'),
        (15, 'the city alone, emptied', 'city', null, null, null, null, null)) v(i, what, how, city, city_id, w_city, w_id, w_cc) order by i loop
      if r.how = 'both' then update public.profiles set city = r.city, city_id = r.city_id::uuid where id = ann returning city, city_id, country_code into v_city, v_id, v_cc;
      elsif r.how = 'city' then update public.profiles set city = r.city where id = ann returning city, city_id, country_code into v_city, v_id, v_cc;
      else update public.profiles set aka = 'Zz ' || r.i where id = ann returning city, city_id, country_code into v_city, v_id, v_cc; end if;
      if v_city is not distinct from r.w_city and v_id is not distinct from r.w_id::uuid and v_cc is not distinct from r.w_cc
      then ok := ok + 1; else problems := problems || format('%s: %s, %s, %s', r.what, v_city, v_id, v_cc); end if;
    end loop;
    begin
      update public.profiles set city = 'Zz', city_id = gen_random_uuid() where id = ann;
      problems := problems || 'a link to no city was kept'::text;
    exception when foreign_key_violation then ok := ok + 1; end;
    reset role;
  exception when others then reset role; problems := problems || ('saving a main city: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
