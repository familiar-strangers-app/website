-- Checks for the cities_main migration (new look, ticket 65a): main cities with their map ids, the three columns strangers
-- read, events linked to the main city they name, and one trigger that keeps city, city_id and country_code in step.
-- Old rows, made before the migration through the app's own doors:
--   Ann, whose business hosts four public nights: "  reyKJAVIK " (matches), "Reykjavik, Iceland" (a near miss), "Zz65ville"
--   (on no list) and "Lisbon", which is linked already (by hand, as the owner). And a weekly series in "Reykjavik" whose
--   second and fourth nights Bob has RSVPed to; the others have no RSVP, no invite and no reminder.
--   Six more weekly series in "Reykjavik" with no RSVP on any night. Three are saved before the migration and their three
--   twins after it, in the same three ways: the same city and nothing else, the host alone, and the whole form as an old
--   page sends it (the city, no link). Each time the test counts how many future nights kept their ids (check 6c).
--   Every event and every series row is copied, whole, to be compared after.
-- The migration runs a second time after the first checks, beside a second Kansas City that isn't a main one.
-- Holds on a database that already has the migration: there the trigger links the old rows as they are made (`had`), so
-- the fill has nothing to do and no rev moves.
-- Which columns of the list members read is cities_read_columns_checks.sql's. When a later ticket lets members add cities,
-- checks 2 and 9 are that ticket's.
-- declare: had boolean; ann uuid; bob uuid; del uuid; dsu uuid; b1 uuid; ser uuid; e1 uuid; e2 uuid; e3 uuid; e4 uuid; ex uuid; night2 uuid; night4 uuid; d date := current_date + 3; events0 jsonb; events1 jsonb; series0 jsonb; series1 jsonb; cities0 jsonb; rk uuid; tk uuid; li uuid; zt uuid; tw uuid; n int; n2 int; txt text; txt2 text; j jsonb; r record; t text; c text; v_city text; v_id uuid; v_cc text; k uuid; em text; sx uuid; nx uuid; lt uuid; ss uuid[] := '{}'; sv text[] := '{}'; ids uuid[]; rv int; hosted jsonb;
-- before:
  perform set_config('request.jwt.claims', '{}', true);
  had := exists (select 1 from pg_trigger where tgrelid = 'public.events'::regclass and tgname = 'events_city_link');
  ann := pg_temp.test_member('zz65.ann', 'Ann', 'Zzcities', 'Lima', p_business => 'Zz65 Ann Records');
  bob := pg_temp.test_member('zz65.bob', 'Bob', 'Zzcities', 'Lima');
  select id into b1 from public.businesses where created_by = ann;
  perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (ann, b1, 'Zz65 one', now() + interval '5 days', 'UTC', 'Bar', '  reyKJAVIK ', 'public') returning id into e1;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (ann, b1, 'Zz65 two', now() + interval '5 days', 'UTC', 'Bar', 'Reykjavik, Iceland', 'public') returning id into e2;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (ann, b1, 'Zz65 three', now() + interval '5 days', 'UTC', 'Bar', 'Zz65ville', 'public') returning id into e3;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (ann, b1, 'Zz65 four', now() + interval '5 days', 'UTC', 'Bar', 'Lisbon', 'public') returning id into e4;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
  values (b1, ann, 'Zz65 weekly', 'UTC', '20:00', 120, 1, d, 'members', 'Reykjavik', 'Bar') returning id into ser;
  for i in 1..6 loop
    insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
    values (b1, ann, 'Zz65 save', 'UTC', '20:00', 120, 1, d, 'members', 'Reykjavik', 'Bar') returning id into ex;
    ss := ss || ex;
  end loop;
  reset role;
  for i in 1..3 loop
    select array_agg(e.id) into ids from public.events e where e.series_id = ss[0 + i] and e.starts_at > now();
    select s.rev into rv from public.event_series s where s.id = ss[0 + i];
    if i = 2 then
      perform set_config('request.jwt.claims', '{}', true);
      update public.event_series set host_id = bob where id = ss[0 + i];
    else
      perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
      set local role authenticated;
      if i = 1 then update public.event_series set city = 'Reykjavik' where id = ss[0 + i];
      else update public.event_series set rev = rv, title = 'Zz65 save', description = null, starts_on = d, start_time = '20:00', duration_minutes = 120,
        every_weeks = 1, ends_on = null, venue = 'Bar', address = null, city = 'Reykjavik', visibility = 'members' where id = ss[0 + i];
      end if;
      reset role;
    end if;
    select count(*) filter (where e.id = any (ids)) || ' of ' || cardinality(ids) || ' kept, ' || count(*) || ' now, rev +'
        || (select coalesce(s.rev, 0) - coalesce(rv, 0) from public.event_series s where s.id = ss[0 + i])
      into txt from public.events e where e.series_id = ss[0 + i] and e.starts_at > now();
    sv := sv || txt;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  update public.events set city_id = (select id from public.cities where name = 'Lisbon' and country_code = 'PT'), country_code = 'PT' where id = e4;
  select id into night2 from public.events where series_id = ser and occurs_on = d + 7;
  select id into night4 from public.events where series_id = ser and occurs_on = d + 21;
  perform set_config('request.jwt.claims', json_build_object('sub', bob, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (night2, bob, 'going', 'public'), (night4, bob, 'maybe', 'public');
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  select jsonb_object_agg(e.id, to_jsonb(e)) into events0 from public.events e;
  select jsonb_object_agg(s.id, to_jsonb(s)) into series0 from public.event_series s;
-- end before
  select id into rk from public.cities where name = 'Reykjavik' and country_code = 'IS' and main;
  select id into tk from public.cities where name = 'Tokyo' and country_code = 'JP' and main;
  select id into li from public.cities where name = 'Lisbon' and country_code = 'PT' and main;

  -- 1. the 125: marked, each with its own map id, and nothing marked beside them on a list nobody has added to
  begin
    select count(*), count(distinct (osm_type, osm_id)) into n, n2 from public.cities where main is true and osm_id is not null and osm_type in ('N', 'R');
    if n >= 125 and n2 = n then ok := ok + 1; else problems := problems || format('%s main cities with a map id, %s different ones', n, n2); end if;
    select count(*) into n from (values ('Portland', 'US', 'R', 186579, 'Oregon'), ('Kansas City', 'US', 'R', 141008, 'Missouri'),
      ('San Juan', 'PR', 'N', 53200527, 'Puerto Rico'), ('Hong Kong', 'HK', 'R', 20044132, 'Hong Kong'), ('Wellington', 'NZ', 'N', 204648, 'Wellington'),
      ('Bogotá', 'CO', 'R', 7426387, 'Bogota, Capital District'), ('Havana', 'CU', 'R', 1854615, null)) v(nm, cc, ot, oi, rg)
    where exists (select 1 from public.cities x where x.name = v.nm and x.country_code = v.cc and x.main and x.osm_type = v.ot and x.osm_id = v.oi
      and x.region is not distinct from v.rg);
    if n = 7 then ok := ok + 1; else problems := problems || format('%s of 7 main cities have the map id and region expected', n); end if;
    begin
      insert into public.cities (name, country_code, osm_type, osm_id) values ('Zz65 twin', 'IS', 'R', 186579);
      problems := problems || 'one map id went on the list twice'::text;
    exception when unique_violation then ok := ok + 1; end;
    insert into public.cities (name, region, country_code, osm_type, osm_id) values ('Zz65town', 'Zz65land', 'NZ', 'N', 990000065) returning id into zt;
    insert into public.cities (name, region, country_code) values ('Kansas City', 'Zz65 Kansas', 'US') returning id into tw;
    ok := ok + 1;
  exception when others then problems := problems || ('the 125: ' || sqlerrm); end;

  -- 2. strangers: three columns of main cities, nothing else, no writes; members read as before and write nothing
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    select count(*) into n from (select id, name, country_code from public.cities) q;
    select count(*) into n2 from (select id, name, country_code from public.cities where id in (zt, tw) or name = 'Zz65town') q;
    if n >= 125 and n2 = 0 then ok := ok + 1; else problems := problems || format('stranger: read %s cities, %s of them not main', n, n2); end if;
    foreach c in array array['region', 'created_at', 'main', 'osm_id', 'osm_type'] loop
      begin
        execute format('select count(%I) from public.cities', c) into n;
        problems := problems || ('stranger: read cities.' || c);
      exception when insufficient_privilege then ok := ok + 1; end;
    end loop;
    begin
      select count(*) into n from public.cities where main;
      problems := problems || 'stranger: filtered on the main mark'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    reset role;
    foreach t in array array['anon', 'authenticated'] loop
      perform set_config('request.jwt.claims', case t when 'anon' then '{"role":"anon"}' else json_build_object('sub', ann, 'role', 'authenticated')::text end, true);
      execute 'set local role ' || t;
      foreach c in array array['insert into public.cities (name, country_code) values (''Zz65 mine'', ''IS'')',
          'update public.cities set name = ''Zz65 mine'' where name = ''Reykjavik''', 'update public.cities set main = true where name = ''Zz65town''',
          'delete from public.cities where name = ''Zz65town'''] loop
        begin
          execute c;
          problems := problems || (t || ' could: ' || c);
        exception when insufficient_privilege then ok := ok + 1; end;
      end loop;
      reset role;
    end loop;
  exception when others then reset role; problems := problems || ('who reads the list: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);

  -- 3. every event keeps its id and every column but the link, the country and rev; linked ones are the ones that name a
  -- main city, and only their rev moved, by one; no series row changed at all
  begin
    select jsonb_object_agg(e.id, to_jsonb(e)) into events1 from public.events e;
    select jsonb_object_agg(s.id, to_jsonb(s)) into series1 from public.event_series s;
    if (select array_agg(x order by x) from jsonb_object_keys(events0) x) = (select array_agg(x order by x) from jsonb_object_keys(events1) x)
    then ok := ok + 1; else problems := problems || 'an event''s id changed'::text; end if;
    if series1 = series0 then ok := ok + 1; else problems := problems || 'a series row changed'::text; end if;
    select count(*) into n from jsonb_each(events0) o join jsonb_each(events1) w using (key)
    where (o.value - 'city_id' - 'country_code' - 'rev') is distinct from (w.value - 'city_id' - 'country_code' - 'rev');
    if n = 0 then ok := ok + 1; else problems := problems || format('%s events changed in another column', n); end if;
    select count(*) into n from jsonb_each(events0) o join jsonb_each(events1) w using (key)
    where coalesce((w.value ->> 'rev')::int, 0) - coalesce((o.value ->> 'rev')::int, 0)
      <> case when o.value ->> 'city_id' is null and w.value ->> 'city_id' is not null then 1 else 0 end;
    if n = 0 then ok := ok + 1; else problems := problems || format('%s events whose rev moved otherwise than by one for a new link', n); end if;
    if not had then
      select count(*) into n from jsonb_each(events0) o join jsonb_each(events1) w using (key)
        left join public.cities m on m.main and lower(m.name) = lower(trim(o.value ->> 'city'))
      where o.value ->> 'city_id' is null and o.value ->> 'country_code' is null
        and (w.value ->> 'city_id' is distinct from m.id::text or w.value ->> 'country_code' is distinct from m.country_code);
      if n = 0 then ok := ok + 1; else problems := problems || format('%s events not linked as their city says', n); end if;
      select (events1 -> e1::text ->> 'rev')::int - coalesce((events0 -> e1::text ->> 'rev')::int, 0) into n;
      if n = 1 then ok := ok + 1; else problems := problems || format('the matching event''s rev moved by %s', n); end if;
      if (select city_id is null and country_code is null from public.event_series where id = ser)
      then ok := ok + 1; else problems := problems || 'the series was linked'::text; end if;
    else skipped := skipped || 'the fill itself (the migration is here already)'::text; end if;
    if exists (select 1 from public.events where id = e1 and city_id = rk and country_code = 'IS' and city collate "C" = '  reyKJAVIK ')
    then ok := ok + 1; else problems := problems || 'a night in other capitals with spaces round its city was not linked, or its city was rewritten'::text; end if;
    select count(*) into n from public.events where id in (e2, e3) and city_id is null and country_code is null;
    if n = 2 then ok := ok + 1; else problems := problems || format('%s of 2 nights off the list or near it were left alone', n); end if;
    if exists (select 1 from public.events where id = e4 and city_id = li and country_code = 'PT') and events0 -> e4::text = events1 -> e4::text
    then ok := ok + 1; else problems := problems || 'a night linked already was changed'::text; end if;
    select count(*) into n from public.events where series_id = ser and city_id = rk and country_code = 'IS' and city = 'Reykjavik';
    select count(*) into n2 from public.events where series_id = ser;
    if n = n2 and n >= 8 then ok := ok + 1; else problems := problems || format('%s of %s nights of the series linked', n, n2); end if;
  exception when others then problems := problems || ('the fill: ' || sqlerrm); end;

  -- 4. a second run changes nothing, and marks no city of a main city's name and country added since
  begin
    select jsonb_object_agg(x.id, to_jsonb(x)) into cities0 from public.cities x;
    select concat_ws('|', pg_get_functiondef('private.series_changed()'::regprocedure), pg_get_functiondef('private.fill_series(uuid)'::regprocedure),
      pg_get_functiondef('public.my_signup()'::regprocedure)) into txt;
  exception when others then problems := problems || ('before the second run: ' || sqlerrm); end;
-- migration again
  begin
    select jsonb_object_agg(x.id, to_jsonb(x)) into j from public.cities x;
    if j = cities0 and (j -> tw::text ->> 'main') is null then ok := ok + 1; else problems := problems || 'a second run changed the list'::text; end if;
    select jsonb_object_agg(e.id, to_jsonb(e)) into j from public.events e;
    if j = events1 then ok := ok + 1; else problems := problems || 'a second run changed an event'::text; end if;
    select jsonb_object_agg(s.id, to_jsonb(s)) into j from public.event_series s;
    if j = series1 then ok := ok + 1; else problems := problems || 'a second run changed a series'::text; end if;
    select concat_ws('|', pg_get_functiondef('private.series_changed()'::regprocedure), pg_get_functiondef('private.fill_series(uuid)'::regprocedure),
      pg_get_functiondef('public.my_signup()'::regprocedure)) into txt2;
    if txt2 = txt and (length(txt) - length(replace(txt, 's.city_id', ''))) / length('s.city_id') = 2
    then ok := ok + 1; else problems := problems || 'a second run changed a function, or a patch is missing'::text; end if;
  exception when others then problems := problems || ('the second run: ' || sqlerrm); end;

  -- 5. the rule, on each table a member saves (profiles, events, series as Ann herself; businesses: the city as Ann, the
  -- link as the owner, since members have no grant on it). Each line: what is saved, then the city, link and country.
  -- Only events and series that are Ann's are written; the series checks are on a second one with no nights to lose.
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
    values (b1, ann, 'Zz65 rule', 'UTC', '20:00', 120, 1, d, 'members', 'Lima', 'Bar') returning id into ex;
    reset role;
    for r in select * from (values ('profiles', ann), ('businesses', b1), ('events', e3), ('event_series', ex)) q(tab, id) loop
      foreach c in array array[
          'an old page saves a main city|city = ''  tOKYO ''|  tOKYO |tk|JP',
          'the same city saved again|city = ''  tOKYO ''|  tOKYO |tk|JP',
          'an old page saves a city off the list|city = ''Zz65ville''|Zz65ville||',
          'a link alone|city_id = tk|Tokyo|tk|JP',
          'a link beside another city''s name|city = ''Auckland'', city_id = rk|Reykjavik|rk|IS',
          'a new city beside the link there was|city = ''Tokyo'', city_id = rk|Tokyo|tk|JP',
          'a city that isn''t a main one, linked|city_id = zt|Zz65town|zt|NZ',
          'its name typed, no link|city = ''zz65TOWN'', city_id = null|zz65TOWN||',
          'a link again|city_id = rk|Reykjavik|rk|IS',
          'the link emptied beside a main city''s name: matched again|city_id = null|Reykjavik|rk|IS',
          'a link to a city that isn''t a main one again|city_id = zt|Zz65town|zt|NZ',
          'that link emptied|city_id = null|Zz65town||',
          'no city|city = null|~||'] loop
        txt := replace(replace(replace(split_part(c, '|', 2), '= tk', format('= %L', tk)), '= rk', format('= %L', rk)), '= zt', format('= %L', zt));
        if r.tab <> 'businesses' or txt !~ 'city_id' then
          perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
          set local role authenticated;
        else
          perform set_config('request.jwt.claims', '{}', true);
        end if;
        execute format('update public.%I set %s where id = %L', r.tab, txt, r.id);
        reset role;
        execute format('select city, city_id, country_code from public.%I where id = %L', r.tab, r.id) into v_city, v_id, v_cc;
        k := case split_part(c, '|', 4) when 'tk' then tk when 'rk' then rk when 'zt' then zt end;
        if coalesce(v_city, '~') collate "C" = split_part(c, '|', 3) and v_id is not distinct from k and v_cc is not distinct from nullif(split_part(c, '|', 5), '')
        then ok := ok + 1; else problems := problems || format('%s, %s: %s, %s, %s', r.tab, split_part(c, '|', 1), v_city, v_id, v_cc); end if;
      end loop;
    end loop;
    -- a country sent alone or against the link is overruled (the owner; no member can send one)
    perform set_config('request.jwt.claims', '{}', true);
    update public.profiles set city = 'Reykjavik', country_code = 'JP' where id = ann;
    if exists (select 1 from public.profiles where id = ann and city_id = rk and country_code = 'IS') then ok := ok + 1; else problems := problems || 'a country that isn''t the city''s was kept'::text; end if;
    -- new rows: a link, and a name
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, city_id, visibility)
    values (ann, b1, 'Zz65 five', now() + interval '5 days', 'UTC', 'Bar', 'Auckland', tk, 'members') returning city || ' ' || country_code into txt;
    if txt = 'Tokyo JP' then ok := ok + 1; else problems := problems || ('a new night with a link: ' || coalesce(txt, 'none')); end if;
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
    values (ann, b1, 'Zz65 six', now() + interval '5 days', 'UTC', 'Bar', 'KANSAS city', 'members') returning city || ' ' || country_code into txt;
    if txt = 'KANSAS city US' then ok := ok + 1; else problems := problems || ('a new night in the main Kansas City: ' || coalesce(txt, 'none')); end if;
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, visibility)
    values (ann, b1, 'Zz65 seven', now() + interval '5 days', 'UTC', 'Bar', 'members');
    ok := ok + 1;
    reset role;
  exception when others then reset role; problems := problems || ('the rule: ' || sqlerrm); end;

  -- 6. sign-ups, as a stranger: today's page (a city alone), the coming one (city and link), a link that isn't a main
  -- city's, and a link to nothing. None is refused.
  begin
    n := 0;
    foreach c in array array['Tokyo||Tokyo|tk|JP', ' tokyo ||' || ' tokyo |tk|JP', 'Zz65ville||Zz65ville||', '-||-||', 'Reykjavik|rk|Reykjavik|rk|IS',
        'Auckland|rk|Reykjavik|rk|IS', 'Zz65town|zt|Zz65town||', 'Tokyo|zt|Tokyo|tk|JP', 'Tokyo|none|Tokyo|tk|JP'] loop
      n := n + 1;
      em := 'zz65.s' || n || '@example.test';
      k := case split_part(c, '|', 2) when 'rk' then rk when 'zt' then zt when 'none' then gen_random_uuid() end;
      perform set_config('request.jwt.claims', '{"role":"anon"}', true);
      set local role anon;
      if split_part(c, '|', 2) = '' then
        insert into public.signups (first_name, last_name, email, city, host_interest, share_interest, topics, consent, consent_text, first_landing, utm, language)
        values ('Zz65', 'Zzcities', em, split_part(c, '|', 1), 'no', 'busy', '{}', true, 'Zz65 consent', '/join.html', '{}', 'en');
      else
        insert into public.signups (first_name, last_name, email, city, city_id, host_interest, share_interest, topics, consent, consent_text, first_landing, utm, language)
        values ('Zz65', 'Zzcities', em, split_part(c, '|', 1), k, 'no', 'busy', '{}', true, 'Zz65 consent', '/join.html', '{}', 'en');
      end if;
      reset role;
      select s.city, s.city_id, s.country_code into v_city, v_id, v_cc from public.signups s where s.email = em;
      k := case split_part(c, '|', 4) when 'tk' then tk when 'rk' then rk end;
      if v_city = split_part(c, '|', 3) and v_id is not distinct from k and v_cc is not distinct from nullif(split_part(c, '|', 5), '')
      then ok := ok + 1; else problems := problems || format('sign-up %s: %s, %s, %s', c, v_city, v_id, v_cc); end if;
    end loop;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    begin
      insert into public.signups (first_name, last_name, email, city, country_code, consent, consent_text)
      values ('Zz65', 'Zzcities', 'zz65.cc@example.test', 'Tokyo', 'JP', true, 'Zz65 consent');
      problems := problems || 'stranger: sent a country_code'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    reset role;
    perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'email', 'zz65.s5@example.test')::text, true);
    set local role authenticated;
    j := public.my_signup();
    reset role;
    if j ->> 'city' = 'Reykjavik' and (j ->> 'city_id')::uuid = rk and j ->> 'first_name' = 'Zz65' then ok := ok + 1; else problems := problems || ('my_signup: ' || coalesce(j::text, 'nothing')); end if;
  exception when others then reset role; problems := problems || ('sign-ups: ' || sqlerrm); end;

  -- 6b. rows with a main city's name and no link: made by adding the city to the list after they were typed, so this
  -- holds where the trigger was there from the start. Any save that carries the city links them. A series: a change of
  -- host alone touches nothing else and remakes no night; a save without the city links the kept night, not the series; a
  -- save with the same city links the series and every night.
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.profiles set city = 'Zz65later' where id = ann;
    update public.businesses set city = 'Zz65later' where id = b1;
    update public.events set city = 'Zz65later' where id = e3;
    insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
    values (b1, ann, 'Zz65 later', 'UTC', '20:00', 120, 1, d, 'members', 'Zz65later', 'Bar') returning id into sx;
    reset role;
    select id into nx from public.events where series_id = sx and occurs_on = d + 7;
    perform set_config('request.jwt.claims', json_build_object('sub', bob, 'role', 'authenticated')::text, true);
    set local role authenticated;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (nx, bob, 'going', 'public');
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    insert into public.cities (name, country_code, main) values ('Zz65later', 'IS', true) returning id into lt;
    -- the host alone
    select to_jsonb(s) into series0 from public.event_series s where s.id = sx;
    select jsonb_object_agg(e.id, to_jsonb(e)) into events0 from public.events e where e.series_id = sx;
    update public.event_series set host_id = bob where id = sx;
    select to_jsonb(s) into series1 from public.event_series s where s.id = sx;
    select jsonb_object_agg(e.id, to_jsonb(e)) into events1 from public.events e where e.series_id = sx;
    if series1 ->> 'host_id' = bob::text and series1 - 'host_id' = series0 - 'host_id' and series1 ->> 'city_id' is null
    then ok := ok + 1; else problems := problems || 'a change of host alone changed something else on the series'::text; end if;
    if events1 = events0 and (select count(*) from jsonb_object_keys(events0)) >= 8
    then ok := ok + 1; else problems := problems || 'a change of host alone remade or changed a night'::text; end if;
    update public.event_series set host_id = ann where id = sx;
    -- a save without the city
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    set local role authenticated;
    update public.event_series set cover_path = 's/' || sx || '/zz65.jpg' where id = sx;
    reset role;
    if exists (select 1 from public.events where id = nx and city_id = lt and country_code = 'IS') and exists (select 1 from public.event_series where id = sx and city_id is null)
    then ok := ok + 1; else problems := problems || 'a save without the city: the kept night isn''t linked, or the series is'::text; end if;
    -- saves with the same city
    set local role authenticated;
    update public.event_series set title = 'Zz65 later again', city = 'Zz65later' where id = sx;
    update public.profiles set city = 'Zz65later' where id = ann;
    update public.businesses set city = 'Zz65later' where id = b1;
    update public.events set city = 'Zz65later' where id = e3;
    reset role;
    select (select count(*) from public.profiles where id = ann and city_id = lt and country_code = 'IS')
      + (select count(*) from public.businesses where id = b1 and city_id = lt and country_code = 'IS')
      + (select count(*) from public.events where id = e3 and city_id = lt and country_code = 'IS')
      + (select count(*) from public.event_series where id = sx and city_id = lt and country_code = 'IS') into n;
    if n = 4 then ok := ok + 1; else problems := problems || format('%s of 4 rows with no link were linked by a save of the same city', n); end if;
    select count(*), count(*) filter (where city_id = lt and country_code = 'IS') into n, n2 from public.events where series_id = sx;
    if n = n2 and n >= 8 and exists (select 1 from public.events where id = nx) then ok := ok + 1; else problems := problems || format('%s of %s nights linked with their series', n2, n); end if;
  exception when others then reset role; problems := problems || ('rows with no link: ' || sqlerrm); end;

  -- 6c. the three saves on the twins: no more nights remade than before the migration. A save that carries the city has
  -- always remade every future night nobody has answered; the host alone never has. Its row changes in nothing else.
  begin
    select to_jsonb(s) - 'host_id' into hosted from public.event_series s where s.id = ss[5];
    for i in 1..3 loop
      select array_agg(e.id) into ids from public.events e where e.series_id = ss[3 + i] and e.starts_at > now();
      select s.rev into rv from public.event_series s where s.id = ss[3 + i];
      if i = 2 then
        perform set_config('request.jwt.claims', '{}', true);
        update public.event_series set host_id = bob where id = ss[3 + i];
      else
        perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
        set local role authenticated;
        if i = 1 then update public.event_series set city = 'Reykjavik' where id = ss[3 + i];
        else update public.event_series set rev = rv, title = 'Zz65 save', description = null, starts_on = d, start_time = '20:00', duration_minutes = 120,
          every_weeks = 1, ends_on = null, venue = 'Bar', address = null, city = 'Reykjavik', visibility = 'members' where id = ss[3 + i];
        end if;
        reset role;
      end if;
      select count(*) filter (where e.id = any (ids)) || ' of ' || cardinality(ids) || ' kept, ' || count(*) || ' now, rev +'
          || (select coalesce(s.rev, 0) - coalesce(rv, 0) from public.event_series s where s.id = ss[3 + i])
        into txt from public.events e where e.series_id = ss[3 + i] and e.starts_at > now();
      sv := sv || txt;
    end loop;
    perform set_config('request.jwt.claims', '{}', true);
    -- six results: 1 to 3 before the migration, 4 to 6 after
    for i in 1..3 loop
      if split_part(sv[i + 3], ', rev', 1) = split_part(sv[i], ', rev', 1) then ok := ok + 1;
      else problems := problems || format('save %s keeps other nights than before the migration: %s, then %s', i, sv[i], sv[i + 3]); end if;
    end loop;
    if sv[5] ~ '^([0-9]+) of \1 kept, \1 now, rev \+0$' and (select to_jsonb(s) - 'host_id' from public.event_series s where s.id = ss[5]) = hosted
    then ok := ok + 1; else problems := problems || ('the host alone: ' || sv[5]); end if;
    -- rev: the link counts as a change, so the save of the same city moves it by one the first time, where it moved by none
    if not had then
      if sv[1] like '%rev +0' and sv[4] like '%rev +1' and split_part(sv[3], 'rev', 2) in (' +0', ' +1') and sv[6] like '%rev +1'
      then ok := ok + 1; else problems := problems || ('rev through the saves: ' || array_to_string(sv, ' / ')); end if;
    else skipped := skipped || 'rev through the first save that links (the migration is here already)'::text; end if;
    select count(*) into n from public.event_series where id in (ss[4], ss[6]) and city_id = rk and country_code = 'IS';
    if n = 2 then ok := ok + 1; else problems := problems || format('%s of 2 series linked by the saves', n); end if;
  exception when others then reset role; problems := problems || ('the three saves: ' || sqlerrm); end;

  -- 7. the series from before: a form save with the same city works as before, and links the series. Nights with an RSVP
  -- keep their ids and their link; the others are made again, linked too. Then the city moves by link, and every night follows.
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    -- first a save that doesn't carry the city: the series' own link stays as it was, the kept nights stay linked
    select city_id into k from public.event_series where id = ser;
    set local role authenticated;
    update public.event_series set cover_path = 's/' || ser || '/zz65.jpg' where id = ser;
    reset role;
    select count(*) into n from public.events where id in (night2, night4) and cover_path like '%zz65.jpg' and city = 'Reykjavik' and city_id = rk and country_code = 'IS';
    if n = 2 and (select city_id is not distinct from k from public.event_series where id = ser)
    then ok := ok + 1; else problems := problems || format('%s of 2 nights with an RSVP kept their id and link through a save without the city', n); end if;
    set local role authenticated;
    update public.event_series set title = 'Zz65 weekly again', venue = 'Bar', city = 'Reykjavik', rev = rev where id = ser;
    get diagnostics n = row_count;
    reset role;
    if n = 1 and exists (select 1 from public.event_series where id = ser and city_id = rk and country_code = 'IS')
    then ok := ok + 1; else problems := problems || 'the series form didn''t save, or didn''t link the series'::text; end if;
    select count(*) into n from public.events where id in (night2, night4) and title = 'Zz65 weekly again' and city = 'Reykjavik' and city_id = rk and country_code = 'IS';
    if n = 2 then ok := ok + 1; else problems := problems || format('%s of 2 nights with an RSVP kept their id and link through a save', n); end if;
    select count(*), count(*) filter (where city_id = rk and country_code = 'IS' and title = 'Zz65 weekly again') into n, n2 from public.events where series_id = ser;
    if n = n2 and n >= 8 then ok := ok + 1; else problems := problems || format('%s of %s nights linked after a save', n2, n); end if;
    set local role authenticated;
    update public.event_series set city = 'Tokyo', city_id = tk where id = ser;
    reset role;
    select count(*), count(*) filter (where city = 'Tokyo' and city_id = tk and country_code = 'JP') into n, n2 from public.events where series_id = ser;
    if n = n2 and n >= 8 and exists (select 1 from public.events where id = night2) and exists (select 1 from public.event_series where id = ser and city_id = tk and country_code = 'JP')
    then ok := ok + 1; else problems := problems || format('%s of %s nights followed the series'' link', n2, n); end if;
    set local role authenticated;
    update public.event_series set city = 'Zz65ville' where id = ser;
    reset role;
    select count(*), count(*) filter (where city = 'Zz65ville' and city_id is null and country_code is null) into n, n2 from public.events where series_id = ser;
    if n = n2 and n >= 8 then ok := ok + 1; else problems := problems || format('%s of %s nights followed the series off the list', n2, n); end if;
    -- a link to a city that isn't a main one can't come from the name, so only the copy brings it to a night
    set local role authenticated;
    update public.event_series set city_id = zt where id = ser;
    reset role;
    select count(*), count(*) filter (where city = 'Zz65town' and city_id = zt and country_code = 'NZ') into n, n2 from public.events where series_id = ser;
    if n = n2 and n >= 8 then ok := ok + 1; else problems := problems || format('%s of %s nights took a link that isn''t a main city''s', n2, n); end if;
  exception when others then reset role; problems := problems || ('the series: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);

  -- 8. deleting an account still empties all three, on the former member's profile and on the sign-up
  begin
    del := pg_temp.test_member('zz65.del', 'Del', 'Zzcities', 'Reykjavik');
    select joined_signup into dsu from public.profiles where id = del;
    if exists (select 1 from public.profiles where id = del and city_id = rk and country_code = 'IS')
       and exists (select 1 from public.signups where id = dsu and city_id = rk and country_code = 'IS')
    then ok := ok + 1; else problems := problems || 'someone who joined with the city alone was not linked'::text; end if;
    delete from auth.users where id = del;
    if exists (select 1 from public.profiles where id = del and deleted_at is not null and city is null and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'a deleted member''s profile kept a city, a link or a country'::text; end if;
    if exists (select 1 from public.signups where id = dsu and city = '-' and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'a deleted member''s sign-up kept a city, a link or a country'::text; end if;
  exception when others then problems := problems || ('the deletion: ' || sqlerrm); end;

  -- 9. grants and trigger order, from the catalog
  begin
    select string_agg(q.r || ' ' || q.p || ' ' || q.t || '.' || q.c, ', ') into txt from (
      select * from unnest(array['anon', 'authenticated']) x1(r), unnest(array['INSERT', 'UPDATE']) x2(p),
        unnest(array['profiles', 'businesses', 'events', 'event_series', 'signups']) x3(t), unnest(array['city_id', 'country_code']) x4(c)) q
    where has_column_privilege(q.r, 'public.' || q.t, q.c, q.p) <>
      (q.c = 'city_id' and ((q.r = 'authenticated' and q.t in ('profiles', 'events', 'event_series')) or (q.r = 'anon' and q.t = 'signups' and q.p = 'INSERT')));
    if txt is null then ok := ok + 1; else problems := problems || ('write grants not as asked: ' || txt); end if;
    if not has_function_privilege('anon', 'private.city_link()', 'execute') and not has_function_privilege('authenticated', 'private.city_link()', 'execute')
       and not has_table_privilege('anon', 'public.cities', 'SELECT') and has_column_privilege('authenticated', 'public.cities', 'main', 'SELECT')   -- which columns: cities_read_columns_checks.sql
    then ok := ok + 1; else problems := problems || 'the trigger''s function or the list is open wider than asked'::text; end if;
    select count(*) into n from pg_trigger a join pg_trigger b on b.tgrelid = a.tgrelid
    where (a.tgname, b.tgname) in (('events_city_link', 'events_stale_save'), ('series_city_link', 'series_stale_save')) and a.tgname < b.tgname;
    if n = 2 then ok := ok + 1; else problems := problems || 'a city trigger doesn''t come before its stale-save trigger'::text; end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;
