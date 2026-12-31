-- Checks for the other_cities migration (new look, ticket 104 part 4): a member's other cities, and adding one the city search
-- found to the shared list.
-- People (all through pg_temp.test_member): Ann, who adds cities; Bob, another member; Eve, who reaches the day's limit; Fay,
-- who reaches the most one member can have; Dee, who deletes her account;
-- Gia, who adds places with every kind of name.
-- Before the migration, members' SELECT on public.cities is made one of columns, as ticket 65c part 1 makes it, so the test holds
-- with that migration there or not, and sees that this one doesn't give the table-wide one back.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- Two people adding the same city at the same moment can't be tried in one block: that is the insert's "on conflict do nothing"
-- and the second look-up after it, and check 4 tries each way a place is already there.
-- declare: ann uuid; bob uuid; eve uuid; fay uuid; dee uuid; gia uuid; cl_gia text; cl_ann text; cl_bob text; cl_eve text; cl_fay text; cl_dee text; tk uuid; lm uuid; hk uuid; pd uuid; c1 uuid; c2 uuid; c3 uuid; j jsonb; j2 jsonb; got text; n int; n0 int; r record;

-- before:
  perform set_config('request.jwt.claims', '{}', true);
  revoke select on public.cities from authenticated;
  grant select (id, name, region, country_code, main) on public.cities to authenticated;
-- end before

  perform set_config('request.jwt.claims', '{}', true);

  -- oc_run runs one query as a member (or, with null claims, as a stranger) and gives its one value as text; oc_write one
  -- write, and gives the rows it changed. Either gives 'ERR <sqlstate>' when it is refused.
  execute $f$
  create function pg_temp.oc_run(cl text, q text, out res text) language plpgsql as $q$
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
  create function pg_temp.oc_write(cl text, q text, out res text) language plpgsql as $q$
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
  -- a call's answer as jsonb, null when it was refused
  execute $f$
  create function pg_temp.oc_json(cl text, call text) returns jsonb language plpgsql as $q$
  declare x text := pg_temp.oc_run(cl, 'select (' || call || ')::text');
  begin if x like 'ERR%' then return null; end if; return x::jsonb; end $q$ $f$;
  -- an answer in short: its state, then the names in order
  execute $f$
  create function pg_temp.oc_says(j jsonb) returns text language sql as $q$
    select coalesce(j ->> 'state', 'nothing') || ': ' || coalesce((select string_agg(e ->> 'name', ', ' order by n) from jsonb_array_elements(j -> 'cities') with ordinality x(e, n)), 'none') $q$ $f$;
  -- a place the search found, sent as the page sends it
  execute $f$
  create function pg_temp.oc_place(nm text, region text, country text, ot text, oi bigint, kind text) returns text language sql as $q$
    select format('public.other_city_add_searched(p_name => %L, p_region => %L, p_country => %L, p_osm_type => %L, p_osm_id => %L, p_kind => %L)', nm, region, country, ot, oi, kind) $q$ $f$;

  ann := pg_temp.test_member('zz1044.ann', 'Ann');   -- her main city is Lima
  bob := pg_temp.test_member('zz1044.bob', 'Bob');
  eve := pg_temp.test_member('zz1044.eve', 'Eve');
  fay := pg_temp.test_member('zz1044.fay', 'Fay');
  dee := pg_temp.test_member('zz1044.dee', 'Dee');
  gia := pg_temp.test_member('zz1044.gia', 'Gia');
  cl_ann := json_build_object('sub', ann, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  cl_fay := json_build_object('sub', fay, 'role', 'authenticated')::text;
  cl_dee := json_build_object('sub', dee, 'role', 'authenticated')::text;
  cl_gia := json_build_object('sub', gia, 'role', 'authenticated')::text;
  select id into tk from public.cities where name = 'Tokyo' and country_code = 'JP' and main;
  select id into lm from public.cities where name = 'Lima' and country_code = 'PE' and main;
  select id into hk from public.cities where name = 'Hong Kong' and country_code = 'HK' and main;
  select id into pd from public.cities where name = 'Portland' and region = 'Oregon' and country_code = 'US' and main;

  -- 1. who may touch what
  begin
    if to_regclass('private.member_other_cities') is not null and to_regclass('private.member_city_adds') is not null
       and not exists (select 1 from (values ('private.member_other_cities'), ('private.member_city_adds')) t(t), (values ('anon'), ('authenticated')) a(a),
          (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) p(p) where has_table_privilege(a, t, p))
       and not exists (select 1 from pg_policies where tablename in ('member_other_cities', 'member_city_adds'))
    then ok := ok + 1; else problems := problems || '1 who reads or writes the store'::text; end if;
    if to_regclass('private.member_other_cities') is not null and not has_table_privilege('authenticated', 'public.cities', 'SELECT')
       and not exists (select 1 from (values ('INSERT'), ('UPDATE'), ('DELETE')) p(p), (values ('anon'), ('authenticated')) a(a) where has_table_privilege(a, 'public.cities', p))
       and not has_any_column_privilege('authenticated', 'public.cities', 'INSERT') and not has_any_column_privilege('authenticated', 'public.cities', 'UPDATE')
    then ok := ok + 1; else problems := problems || '1 the shared list''s grants'::text; end if;
    select string_agg(p.oid::regprocedure::text, ', '), count(*) into got, n from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where (s.nspname = 'public' and p.proname in ('my_other_cities', 'other_city_add', 'other_city_add_searched', 'other_city_remove')
           and (has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('authenticated', p.oid, 'execute') or not p.prosecdef))
       or (s.nspname = 'private' and p.proname in ('other_cities_caller', 'other_cities_answer', 'other_cities_full', 'other_city_link', 'city_listed', 'city_words')
           and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')));
    if n = 0 and to_regprocedure('public.my_other_cities()') is not null then ok := ok + 1; else problems := problems || ('1 who can run: ' || coalesce(got, 'nothing is there')); end if;
    -- someone on hold is refused at the gate
    if to_regprocedure('public.my_other_cities()') is not null
       and not exists (select 1 from unnest(array['my_other_cities', 'other_city_add', 'other_city_add_searched', 'other_city_remove']) f where private.hold_lets_through('/rpc/' || f))
    then ok := ok + 1; else problems := problems || '1 an account on hold'::text; end if;
    -- an account can't be deleted between the look at it and the change: its profile is held, after the member's own lock
    got := pg_get_functiondef(to_regprocedure('private.other_cities_caller()'));
    if position('pg_advisory_xact_lock' in got) between 1 and position('for key share' in got)
       and (select count(*) from pg_proc p where p.oid in (to_regprocedure('public.other_city_add(uuid)'), to_regprocedure('public.other_city_remove(uuid)'),
              to_regprocedure('public.other_city_add_searched(text,text,text,text,bigint,text)')) and p.prosrc like '%uid uuid := private.other_cities_caller();%') = 3
    then ok := ok + 1; else problems := problems || '1 the profile is not held'::text; end if;
    if (select count(*) from private.former_member_rules where tbl in ('private.member_other_cities', 'private.member_city_adds') and col = 'profile_id' and action = 'delete') = 2
    then ok := ok + 1; else problems := problems || '1 the deletion rules'::text; end if;
  exception when others then reset role; problems := problems || ('1 stopped: ' || sqlerrm); end;

  -- 2. picking from the shared list
  begin
    j := pg_temp.oc_json(cl_ann, 'public.my_other_cities()');
    if j = '{"state": "ok", "cities": []}'::jsonb then ok := ok + 1; else problems := problems || ('2 none yet: ' || coalesce(j::text, 'nothing')); end if;
    j := pg_temp.oc_json(cl_ann, format('public.other_city_add(p_city => %L)', tk));
    if j = jsonb_build_object('state', 'ok', 'cities', jsonb_build_array(jsonb_build_object('id', tk, 'name', 'Tokyo', 'region', null, 'country_code', 'JP', 'main', true)))
    then ok := ok + 1; else problems := problems || ('2 a main city: ' || coalesce(j::text, 'nothing')); end if;
    -- her own main city too; the same one again changes nothing, the order included
    perform pg_temp.oc_json(cl_ann, format('public.other_city_add(%L)', lm));
    j := pg_temp.oc_json(cl_ann, format('public.other_city_add(%L)', tk));
    if (select city_id from public.profiles where id = ann) = lm and pg_temp.oc_says(j) = 'ok: Tokyo, Lima' and j = pg_temp.oc_json(cl_ann, 'public.my_other_cities()')
    then ok := ok + 1; else problems := problems || ('2 her main city, and one twice: ' || pg_temp.oc_says(j)); end if;
    if pg_temp.oc_run(cl_ann, format('select public.other_city_add(%L)', gen_random_uuid())) = 'ERR 22023' and pg_temp.oc_run(cl_ann, 'select public.other_city_add(null)') = 'ERR 22023'
    then ok := ok + 1; else problems := problems || '2 no such city'::text; end if;
    -- removed, and removed again; added back it comes last
    j := pg_temp.oc_json(cl_ann, format('public.other_city_remove(p_city => %L)', tk));
    j2 := pg_temp.oc_json(cl_ann, format('public.other_city_remove(%L)', tk));
    if pg_temp.oc_says(j) = 'ok: Lima' and j = j2 then ok := ok + 1; else problems := problems || ('2 removing: ' || pg_temp.oc_says(j) || ' then ' || pg_temp.oc_says(j2)); end if;
    j := pg_temp.oc_json(cl_ann, format('public.other_city_add(%L)', tk));
    if pg_temp.oc_says(j) = 'ok: Lima, Tokyo' and (select city_id from public.profiles where id = ann) = lm then ok := ok + 1; else problems := problems || ('2 added back: ' || pg_temp.oc_says(j)); end if;
  exception when others then reset role; problems := problems || ('2 stopped: ' || sqlerrm); end;

  -- 3. nobody else's
  begin
    perform pg_temp.oc_json(cl_bob, format('public.other_city_add(%L)', hk));
    j := pg_temp.oc_json(cl_bob, format('public.other_city_remove(%L)', tk));
    if pg_temp.oc_says(j) = 'ok: Hong Kong' and pg_temp.oc_says(pg_temp.oc_json(cl_ann, 'public.my_other_cities()')) = 'ok: Lima, Tokyo'
    then ok := ok + 1; else problems := problems || ('3 someone else''s list: ' || pg_temp.oc_says(j)); end if;
    select string_agg(x.who || ' ' || x.q, '; ') into got from (
      select a.who, q.q, case when q.q like 'select%' then pg_temp.oc_run(a.cl, q.q) else pg_temp.oc_write(a.cl, q.q) end as res
      from (values ('Bob', cl_bob), ('a stranger', null)) a(who, cl), unnest(array['select count(*) from private.member_other_cities', 'select count(*) from private.member_city_adds',
        format('insert into private.member_other_cities (profile_id, city_id, place) values (%L, %L, 1)', ann, hk), 'delete from private.member_other_cities', 'delete from private.member_city_adds',
        'insert into public.cities (name, country_code) values (''Zz1044 straight'', ''NZ'')', 'update public.cities set main = true', 'delete from public.cities']) q(q)) x
    where x.res is distinct from 'ERR 42501';
    if got is null then ok := ok + 1; else problems := problems || ('3 not refused: ' || got); end if;
    select string_agg(q, '; ') into got from unnest(array['public.my_other_cities()', format('public.other_city_add(%L)', tk), format('public.other_city_remove(%L)', tk),
      pg_temp.oc_place('Zz1044 stranger', null, 'NZ', 'R', 990104499, 'city')]) q where pg_temp.oc_run(null, 'select ' || q) is distinct from 'ERR 42501';
    if got is null then ok := ok + 1; else problems := problems || ('3 a stranger called: ' || got); end if;
  exception when others then reset role; problems := problems || ('3 stopped: ' || sqlerrm); end;

  -- 4. one the search found
  begin
    j := pg_temp.oc_json(cl_ann, pg_temp.oc_place(' Zz1044 Harbor ', 'Maine', 'US', 'R', 990104401, 'town'));
    select * into r from public.cities where osm_type = 'R' and osm_id = 990104401;
    c1 := r.id;
    if pg_temp.oc_says(j) = 'ok: Lima, Tokyo, Zz1044 Harbor' and r.name = 'Zz1044 Harbor' and r.region = 'Maine' and r.country_code = 'US' and r.main is not true
       and j -> 'cities' -> 2 = jsonb_build_object('id', c1, 'name', 'Zz1044 Harbor', 'region', 'Maine', 'country_code', 'US', 'main', false)
    then ok := ok + 1; else problems := problems || ('4 a new one: ' || coalesce(j::text, 'nothing')); end if;
    select count(*) into n0 from public.cities;
    -- the same press again; Bob, by the same map id with other words; Bob, by the same words with another map id
    j := pg_temp.oc_json(cl_ann, pg_temp.oc_place('Zz1044 Harbor', 'Maine', 'US', 'R', 990104401, 'town'));
    j2 := pg_temp.oc_json(cl_bob, pg_temp.oc_place('Zz1044 Other', null, 'CA', 'R', 990104401, 'city'));
    if pg_temp.oc_says(j) = 'ok: Lima, Tokyo, Zz1044 Harbor' and pg_temp.oc_says(j2) = 'ok: Hong Kong, Zz1044 Harbor' then ok := ok + 1; else problems := problems || ('4 by its map id: ' || pg_temp.oc_says(j) || ' / ' || pg_temp.oc_says(j2)); end if;
    perform pg_temp.oc_json(cl_bob, format('public.other_city_remove(%L)', c1));
    j := pg_temp.oc_json(cl_bob, pg_temp.oc_place('ZZ1044 harbor', 'MAINE', 'US', 'N', 990104402, 'city'));
    if pg_temp.oc_says(j) = 'ok: Hong Kong, Zz1044 Harbor' then ok := ok + 1; else problems := problems || ('4 by its name: ' || pg_temp.oc_says(j)); end if;
    -- a row with no map id is used and gets none
    insert into public.cities (name, country_code) values ('Zz1044 Bare', 'NZ') returning id into c2;
    j := pg_temp.oc_json(cl_bob, pg_temp.oc_place('Zz1044 Bare', '  ', 'NZ', 'R', 990104403, 'city'));
    if j -> 'cities' -> 2 ->> 'id' = c2::text and (select osm_id is null and osm_type is null from public.cities where id = c2) then ok := ok + 1; else problems := problems || ('4 a row with no map id: ' || pg_temp.oc_says(j)); end if;
    -- main cities: by map id, whatever country the map files it under, and by name
    j := pg_temp.oc_json(cl_ann, pg_temp.oc_place('Zz1044 Hong Kong', null, 'CN', (select osm_type from public.cities where id = hk), (select osm_id from public.cities where id = hk), 'city'));
    j2 := pg_temp.oc_json(cl_ann, pg_temp.oc_place('portland', 'oregon', 'US', 'N', 990104404, 'city'));
    if j -> 'cities' -> 3 ->> 'id' = hk::text and j2 -> 'cities' -> 4 ->> 'id' = pd::text and (j2 -> 'cities' -> 4 ->> 'main')::boolean then ok := ok + 1; else problems := problems || ('4 a main city: ' || pg_temp.oc_says(j2)); end if;
    -- when the map id is one row's and the words another's, the map id says
    j := pg_temp.oc_json(cl_eve, pg_temp.oc_place('Zz1044 Bare', null, 'NZ', 'R', 990104401, 'city'));
    if j -> 'cities' -> 0 ->> 'id' = c1::text then ok := ok + 1; else problems := problems || ('4 map id before words: ' || pg_temp.oc_says(j)); end if;
    -- none of that added a city or changed one, or counted
    if (select count(*) from public.cities) = n0 + 1 and (select (name, region, country_code, osm_type, osm_id, main is true)::text from public.cities where id = c1) = '("Zz1044 Harbor",Maine,US,R,990104401,f)'
       and (select main and name = 'Hong Kong' and country_code = 'HK' from public.cities where id = hk) and (select main and name = 'Portland' and region = 'Oregon' from public.cities where id = pd)
       and (select count(*) from private.member_city_adds where profile_id = ann) = 1 and not exists (select 1 from private.member_city_adds where profile_id in (bob, eve))
    then ok := ok + 1; else problems := problems || '4 the shared list was changed, or a pick was counted'::text; end if;
    -- the same name in another region is another city, and a region can be missing
    j := pg_temp.oc_json(cl_bob, pg_temp.oc_place('Zz1044 Harbor', 'Texas', 'US', 'W', 990104405, 'town'));
    j2 := pg_temp.oc_json(cl_bob, pg_temp.oc_place('Zz1044 Harbor', null, 'NZ', 'R', 990104406, 'city'));
    if (select count(*) from public.cities where name = 'Zz1044 Harbor') = 3 and jsonb_array_length(j2 -> 'cities') = 5 and j2 -> 'cities' -> 4 -> 'region' = 'null'::jsonb
    then ok := ok + 1; else problems := problems || ('4 cities of one name: ' || pg_temp.oc_says(j2)); end if;
  exception when others then reset role; problems := problems || ('4 stopped: ' || sqlerrm); end;

  -- 5. what is refused, and adds nothing
  begin
    select count(*) into n0 from public.cities;
    select string_agg(x.what || ' ' || coalesce(x.res, 'taken'), '; ') into got from (
      select v.what, v.code, pg_temp.oc_run(cl_ann, 'select ' || pg_temp.oc_place(v.nm, v.rg, v.cc, v.ot, v.oi, v.kd)) as res from (values
        ('a village', '22023', 'Zz1044 No', 'Maine', 'US', 'R', 990104410, 'village'), ('a suburb', '22023', 'Zz1044 No', 'Maine', 'US', 'R', 990104410, 'suburb'),
        ('a province', '22023', 'Zz1044 No', 'Maine', 'US', 'R', 990104410, 'province'), ('no kind', '22023', 'Zz1044 No', 'Maine', 'US', 'R', 990104410, null),
        ('a listed place as a village', '22023', 'Zz1044 Bare', null, 'NZ', 'R', 990104410, 'village'),
        ('no name', '22023', null, 'Maine', 'US', 'R', 990104410, 'city'), ('a blank name', '22023', '  ', 'Maine', 'US', 'R', 990104410, 'city'),
        ('a long name', '22001', repeat('z', 121), 'Maine', 'US', 'R', 990104410, 'city'), ('a long region', '22001', 'Zz1044 No', repeat('z', 121), 'US', 'R', 990104410, 'city'),
        ('a line break', '22023', E'Zz1044\nNo', 'Maine', 'US', 'R', 990104410, 'city'), ('a control character', '22023', 'Zz1044 No', E'Ma\u0007ine', 'US', 'R', 990104410, 'city'),
        ('turned text', '22023', E'Zz1044 \u202eNo', 'Maine', 'US', 'R', 990104410, 'city'),
        ('three letters', '22023', 'Zz1044 No', 'Maine', 'USA', 'R', 990104410, 'city'), ('small letters', '22023', 'Zz1044 No', 'Maine', 'us', 'R', 990104410, 'city'),
        ('no country', '22023', 'Zz1044 No', 'Maine', null, 'R', 990104410, 'city'), ('another map kind', '22023', 'Zz1044 No', 'Maine', 'US', 'X', 990104410, 'city'),
        ('no map kind', '22023', 'Zz1044 No', 'Maine', 'US', null, 990104410, 'city'), ('no map id', '22023', 'Zz1044 No', 'Maine', 'US', 'R', null, 'city'),
        ('map id 0', '22023', 'Zz1044 No', 'Maine', 'US', 'R', 0, 'city'), ('a map id below 0', '22023', 'Zz1044 No', 'Maine', 'US', 'R', -5, 'city')
      ) v(what, code, nm, rg, cc, ot, oi, kd)) x where x.res is distinct from 'ERR ' || x.code;
    if got is null then ok := ok + 1; else problems := problems || ('5 not refused as it should be: ' || got); end if;
    if to_regclass('private.member_other_cities') is not null and (select count(*) from public.cities) = n0 and pg_temp.oc_says(pg_temp.oc_json(cl_ann, 'public.my_other_cities()')) = 'ok: Lima, Tokyo, Zz1044 Harbor, Hong Kong, Portland'
    then ok := ok + 1; else problems := problems || '5 a refused one left something'::text; end if;
    -- what can't be seen, inside a name, as the whole of one, and in a region; and names with no letter or digit
    select string_agg(x.what || ' ' || coalesce(x.res, 'taken'), '; ') into got from (
      select 'U+' || to_hex(ascii(v.ch)) || w.how as what, pg_temp.oc_run(cl_gia, 'select ' || pg_temp.oc_place(
        case w.how when ' inside' then 'Zz1044' || v.ch || 'No' when ' alone' then v.ch else 'Zz1044 No' end,
        case w.how when ' in a region' then 'Ma' || v.ch || 'ine' end, 'ZZ', 'R', 990104413, 'city')) as res
      from (values (E'\u0001'), (E'\u0085'), (E'\u00ad'), (E'\u034f'), (E'\u0600'), (E'\u061c'), (E'\u06dd'), (E'\u115f'), (E'\u1160'), (E'\u17b4'), (E'\u180b'), (E'\u180e'),
        (E'\u200b'), (E'\u200c'), (E'\u200d'), (E'\u200e'), (E'\u200f'), (E'\u202a'), (E'\u202e'), (E'\u2060'), (E'\u2066'), (E'\u2800'), (E'\u3164'), (E'\ufe0f'), (E'\uffa0'),
        (E'\ufff9'), (E'\U0001d173'), (E'\U000e0001'), (E'\U000e0100')) v(ch), unnest(array[' inside', ' alone', ' in a region']) w(how)
      union all select 'no letter: ' || v.nm, pg_temp.oc_run(cl_gia, 'select ' || pg_temp.oc_place(v.nm, null, 'ZZ', 'R', 990104413, 'city'))
      from unnest(array['---', '.', E'\u2019', '( )', E'\u0301', E'\u3000\u3000', E'\u2028', E'\ufeff', E'\u0627\u200c', E'\u200c\u0627']) v(nm)) x where x.res is distinct from 'ERR 22023';
    if got is null then ok := ok + 1; else problems := problems || ('5 not refused, a name that can''t be seen: ' || got); end if;
    -- real names, kept as they are, with the letter and its mark made one where they came apart (the tenth here)
    got := null; n := 0;
    foreach u in array array['São Paulo', 'Đà Lạt', 'Nikšić', '東京', 'L''Aquila', 'L’Aquila', '''s-Hertogenbosch', 'Saint-Denis', 'Washington, D.C.',
        E'Sa\u0303o Tome\u0301', '100 Mile House', 'Москва', 'กรุงเทพ', 'नई दिल्ली', '서울', E'\u0646\u062c\u0641\u200c\u0622\u0628\u0627\u062f', E'\u0dc1\u0dca\u200d\u0dbb\u0dd3', E'S\u0331x\u0331wx\u0331'] loop
      n := n + 1;
      delete from private.member_city_adds where profile_id = gia;   -- so the day's limit isn't what is tried here
      j := pg_temp.oc_json(cl_gia, pg_temp.oc_place(u, u, 'ZZ', 'R', 990104460 + n, 'city'));
      if j ->> 'state' is distinct from 'ok' or j -> 'cities' -> (n - 1) ->> 'name' is distinct from normalize(u, NFC) or j -> 'cities' -> (n - 1) ->> 'region' is distinct from normalize(u, NFC)
      then got := concat_ws(', ', got, u); end if;
    end loop;
    if got is null and n = 18 then ok := ok + 1; else problems := problems || ('5 real names refused or changed: ' || coalesce(got, 'none tried')); end if;
    -- 120 characters, and letters of any language, are fine
    perform pg_temp.oc_json(cl_dee, pg_temp.oc_place(repeat('z', 120), repeat('z', 120), 'US', 'R', 990104411, 'city'));
    j := pg_temp.oc_json(cl_dee, pg_temp.oc_place('Zz1044 東京 Ñandú', 'Đồng', 'VN', 'R', 990104412, 'town'));
    if jsonb_array_length(j -> 'cities') = 2 and j -> 'cities' -> 1 ->> 'name' = 'Zz1044 東京 Ñandú' then ok := ok + 1; else problems := problems || ('5 long and other letters: ' || pg_temp.oc_says(j)); end if;
  exception when others then reset role; problems := problems || ('5 stopped: ' || sqlerrm); end;

  -- 6. the day's limit: ten new to the shared list
  begin
    perform pg_temp.oc_json(cl_eve, format('public.other_city_remove(%L)', c1));
    for i in 1..10 loop j := pg_temp.oc_json(cl_eve, pg_temp.oc_place('Zz1044 Day ' || i, null, 'NZ', 'R', 990104420 + i, 'city')); end loop;
    if j ->> 'state' = 'ok' and jsonb_array_length(j -> 'cities') = 10 then ok := ok + 1; else problems := problems || ('6 ten: ' || pg_temp.oc_says(j)); end if;
    select count(*) into n0 from public.cities;
    j := pg_temp.oc_json(cl_eve, pg_temp.oc_place('Zz1044 Day 11', null, 'NZ', 'R', 990104431, 'city'));
    if j ->> 'state' = 'limit' and jsonb_array_length(j -> 'cities') = 10 and (select count(*) from public.cities) = n0 then ok := ok + 1; else problems := problems || ('6 the eleventh: ' || pg_temp.oc_says(j)); end if;
    -- one already there, picked or searched, still works, and one of hers again is not the limit
    j := pg_temp.oc_json(cl_eve, format('public.other_city_add(%L)', tk));
    j2 := pg_temp.oc_json(cl_eve, pg_temp.oc_place('Zz1044 Harbor', 'Maine', 'US', 'R', 990104401, 'town'));
    if j ->> 'state' = 'ok' and j2 ->> 'state' = 'ok' and jsonb_array_length(j2 -> 'cities') = 12
       and pg_temp.oc_json(cl_eve, pg_temp.oc_place('Zz1044 Day 1', null, 'NZ', 'R', 990104421, 'city')) = j2
    then ok := ok + 1; else problems := problems || ('6 one already there: ' || pg_temp.oc_says(j2)); end if;
    -- removing one gives no room, and nobody else is held to her ten
    select (j2 -> 'cities' -> 0 ->> 'id')::uuid into c3;
    perform pg_temp.oc_json(cl_eve, format('public.other_city_remove(%L)', c3));
    j := pg_temp.oc_json(cl_eve, pg_temp.oc_place('Zz1044 Day 11', null, 'NZ', 'R', 990104431, 'city'));
    j2 := pg_temp.oc_json(cl_bob, pg_temp.oc_place('Zz1044 Day 11', null, 'NZ', 'R', 990104431, 'city'));
    if j ->> 'state' = 'limit' and j2 ->> 'state' = 'ok' then ok := ok + 1; else problems := problems || ('6 after removing one: ' || pg_temp.oc_says(j)); end if;
    -- a day later there is room, and the old times are gone
    update private.member_city_adds set added_at = now() - interval '25 hours' where profile_id = eve;
    j := pg_temp.oc_json(cl_eve, pg_temp.oc_place('Zz1044 Day 12', null, 'NZ', 'R', 990104432, 'city'));
    if j ->> 'state' = 'ok' and (select count(*) from private.member_city_adds where profile_id = eve) = 1 and exists (select 1 from private.member_city_adds where profile_id = bob)
    then ok := ok + 1; else problems := problems || ('6 a day later: ' || pg_temp.oc_says(j)); end if;
  exception when others then reset role; problems := problems || ('6 stopped: ' || sqlerrm); end;

  -- 7. the most one member can have
  begin
    with made as (insert into public.cities (name, country_code) select 'Zz1044 Many ' || g, 'NZ' from generate_series(1, 199) g returning id)
    insert into private.member_other_cities (profile_id, city_id, place) select fay, id, row_number() over ()::int from made;
    j := pg_temp.oc_json(cl_fay, format('public.other_city_add(%L)', tk));
    j2 := pg_temp.oc_json(cl_fay, format('public.other_city_add(%L)', lm));
    if j ->> 'state' = 'ok' and jsonb_array_length(j -> 'cities') = 200 and j -> 'cities' -> 199 ->> 'id' = tk::text and j2 ->> 'state' = 'full' and j2 -> 'cities' = j -> 'cities'
    then ok := ok + 1; else problems := problems || ('7 the 200th and the next: ' || coalesce(j ->> 'state', 'nothing') || ', ' || coalesce(j2 ->> 'state', 'nothing')); end if;
    select count(*) into n0 from public.cities;
    j2 := pg_temp.oc_json(cl_fay, pg_temp.oc_place('Zz1044 Full', null, 'NZ', 'R', 990104440, 'city'));
    if j2 ->> 'state' = 'full' and (select count(*) from public.cities) = n0 and pg_temp.oc_json(cl_fay, format('public.other_city_add(%L)', tk)) = j
    then ok := ok + 1; else problems := problems || '7 a new one with no room, or one of hers again'::text; end if;
    perform pg_temp.oc_json(cl_fay, format('public.other_city_remove(%L)', tk));
    if pg_temp.oc_json(cl_fay, pg_temp.oc_place('Zz1044 Full', null, 'NZ', 'R', 990104440, 'city')) ->> 'state' = 'ok' then ok := ok + 1; else problems := problems || '7 room again'::text; end if;
  exception when others then reset role; problems := problems || ('7 stopped: ' || sqlerrm); end;

  perform set_config('request.jwt.claims', '{}', true);
-- migration again

  -- 8. an account deleted: none of it stays but the cities; one waiting to go reads its list and changes nothing
  begin
    n := (select count(*) from private.member_other_cities where profile_id = dee) + (select count(*) from private.member_city_adds where profile_id = dee);
    delete from auth.users where id = dee;
    if n = 4 and (select deleted_at is not null from public.profiles where id = dee) and not exists (select 1 from private.member_other_cities where profile_id = dee)
       and not exists (select 1 from private.member_city_adds where profile_id = dee) and exists (select 1 from public.cities where osm_id = 990104412)
       and pg_temp.oc_run(cl_dee, 'select public.my_other_cities()') = 'ERR 42501' and pg_temp.oc_run(cl_dee, format('select public.other_city_add(%L)', tk)) = 'ERR 42501'
    then ok := ok + 1; else problems := problems || '8 a deleted account'::text; end if;
    j := pg_temp.oc_json(cl_bob, 'public.my_other_cities()');
    perform pg_temp.oc_run(cl_bob, 'select public.set_account_deleting(true)');
    if pg_temp.oc_run(cl_bob, format('select public.other_city_add(%L)', tk)) = 'ERR 42501' and pg_temp.oc_run(cl_bob, format('select public.other_city_remove(%L)', hk)) = 'ERR 42501'
       and pg_temp.oc_run(cl_bob, 'select ' || pg_temp.oc_place('Zz1044 Going', null, 'NZ', 'R', 990104450, 'city')) = 'ERR 42501'
       and jsonb_array_length(j -> 'cities') > 0 and pg_temp.oc_json(cl_bob, 'public.my_other_cities()') = j
    then ok := ok + 1; else problems := problems || '8 an account waiting to go'::text; end if;
  exception when others then reset role; problems := problems || ('8 stopped: ' || sqlerrm); end;
