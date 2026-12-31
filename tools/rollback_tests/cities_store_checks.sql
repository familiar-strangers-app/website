-- Checks for the cities_store migration (new look, ticket 33): one list of cities with their countries, and the typed
-- cities of members, businesses and sign-ups matched to it.
-- Old rows, all made before the migration through the app's own doors:
--   Ann: "  SÃO PAULO " (matches: other capitals, spaces round it), with a business in " reykjavik ".
--   Bob: "Zzcity" (not on the list), with a business in "Reykjavik, Iceland" (a near miss).
--   Nia: "Sydney, Australia" (a near miss).
--   Fay: a former member. Her row is given a city back by hand, since the migration must pass a former member by
--   whatever the row says (an update of one raises). Her sign-up's city is '-'.
--   Each member's own sign-up has the same city as they do. And a sign-up whose city was typed as '-'.
--   Ann's business hosts a public night and a weekly series in Reykjavik, whose dates nobody has RSVPed to: their ids
--   and revs must not move, and neither new column may be set on any event or series by this migration.
-- After the migration, a second Veszprém goes on the list and Vera, who lives there, must match neither.
-- Del, matched like Ann, deletes his account after it: the link and the country go with the city, on his profile and his
-- sign-up.
-- Ova runs a main business with two offices, and one office has an office of its own, a state only the API can make. Any
-- update of that last one is refused, so the migration must pass it by and match the other three. In the same way it
-- passes by a deleted account's sign-up marked approved (made by hand, since no door makes one).
-- Holds on a database that already has the migration, and on one that has cities_main too (ticket 65a, `later`). There a
-- trigger links a row as it is saved, members may save city_id and strangers read the main cities, so the checks that say
-- otherwise are skipped (tools/rollback_tests/cities_main_checks.sql has the ones that took their place). The migration
-- isn't run again there (NO_REPLAY in suite.py): the list's cities have regions by then, so it would add each one twice.
-- declare: later boolean := exists (select 1 from pg_trigger where tgname = 'events_city_link'); ann uuid; bob uuid; nia uuid; fay uuid; vera uuid; del uuid; dsu uuid; ova uuid; oa uuid; ob uuid; oc uuid; od uuid; b1 uuid; b2 uuid; ser uuid; evp uuid; ev14 uuid; d date := current_date + 3; nights0 jsonb; nights1 jsonb; srev bigint; nset0 int := 0; nset1 int; n int; n2 int; sp uuid; rk uuid; j jsonb; tids text; tids2 text; txt text; form text[];
-- before:
  perform set_config('request.jwt.claims', '{}', true);
  ann := pg_temp.test_member('zz33.ann', 'Ann', 'Zzcities', '  SÃO PAULO ', p_business => 'Zz33 Ann Records');
  bob := pg_temp.test_member('zz33.bob', 'Bob', 'Zzcities', 'Zzcity', p_business => 'Zz33 Bob Records');
  nia := pg_temp.test_member('zz33.nia', 'Nia', 'Zzcities', 'Sydney, Australia');
  fay := pg_temp.test_member('zz33.fay', 'Fay', 'Zzcities', 'Reykjavik');
  del := pg_temp.test_member('zz33.del', 'Del', 'Zzcities', 'Reykjavik');
  select joined_signup into dsu from public.profiles where id = del;
  select id into b1 from public.businesses where created_by = ann;
  select id into b2 from public.businesses where created_by = bob;
  -- the business form, as each admin
  perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.businesses set city = ' reykjavik ' where id = b1;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (ann, b1, 'Zz33 public night', now() + interval '5 days', 'UTC', 'Bar', 'Reykjavik', 'public') returning id into evp;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, duration_minutes, every_weeks, starts_on, visibility, city, venue)
  values (b1, ann, 'Zz33 weekly', 'UTC', '20:00', 120, 1, d, 'members', 'Reykjavik', 'Bar') returning id into ser;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', bob, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.businesses set city = 'Reykjavik, Iceland' where id = b2;
  reset role;
  -- Ova's four, as her own API calls: the office gets its own office first, then goes under the main business
  ova := pg_temp.test_member('zz33.ova', 'Ova', 'Zzcities', 'Zzcity', p_business => 'Zz33 Main');
  select id into oa from public.businesses where created_by = ova;
  perform set_config('request.jwt.claims', json_build_object('sub', ova, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.businesses set city = 'Reykjavik' where id = oa;
  insert into public.businesses (name, handle, city, created_by) values ('Zz33 Office', 'zz33ob' || substr(md5(random()::text), 1, 10), 'Reykjavik', ova) returning id into ob;
  insert into public.businesses (name, handle, city, parent_id, created_by) values ('Zz33 Office of office', 'zz33oc' || substr(md5(random()::text), 1, 10), 'Reykjavik', ob, ova) returning id into oc;
  update public.businesses set parent_id = oa where id = ob;
  insert into public.businesses (name, handle, city, parent_id, created_by) values ('Zz33 Second office', 'zz33od' || substr(md5(random()::text), 1, 10), 'Reykjavik', oa, ova) returning id into od;
  reset role;
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, approved)
  values ('-', '-', 'former-zz33@former.invalid', 'Reykjavik', true, 'Zz33 consent', true);
  -- the join form, signed out, with a dash for a city
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, city, host_interest, share_interest, topics, consent, consent_text, first_landing, utm, language)
  values ('Dash', 'Zzcities', 'zz33.dash@example.test', '-', 'no', 'busy', '{}', true, 'Zz33 consent', '/join.html', '{}', 'en');
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- Fay deletes her account
  delete from auth.users where id = fay;
  perform set_config('fs.former_member', fay::text, true);
  update public.profiles set city = 'Reykjavik' where id = fay;
  perform set_config('fs.former_member', '', true);
  -- the series and its dates, as they are now
  select jsonb_agg(jsonb_build_array(e.id, e.rev, e.occurs_on) order by e.occurs_on) into nights0 from public.events e where e.series_id = ser;
  select e.id into ev14 from public.events e where e.series_id = ser and e.occurs_on = d + 14;
  select s.rev into srev from public.event_series s where s.id = ser;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'event_series' and column_name = 'city_id') then
    execute 'select (select count(*) from public.events where city_id is not null or country_code is not null)
                  + (select count(*) from public.event_series where city_id is not null or country_code is not null)' into nset0;
  end if;
-- end before

  -- 1. the list: every city of the join form, a real country code on each, one row per name, region and country
  begin
    form := array[
      'Atlanta', 'Austin', 'Boston', 'Calgary', 'Chicago', 'Dallas', 'Denver', 'Detroit', 'Houston', 'Kansas City',
      'Las Vegas', 'Los Angeles', 'Miami', 'Nashville', 'New Orleans', 'New York City', 'Philadelphia', 'Portland',
      'Sacramento', 'Salt Lake City', 'San Diego', 'San Francisco', 'Seattle', 'Toronto', 'Vancouver',
      'Washington DC', 'Bogotá', 'Buenos Aires', 'Caracas', 'Concepción', 'Frutillar', 'Havana', 'Huancayo',
      'Ibagué', 'Kingston', 'Lima', 'Medellín', 'Mexico City', 'Port of Spain', 'Rio de Janeiro', 'San Juan',
      'Santiago', 'São Paulo', 'Belfast', 'Brighton', 'Cardiff', 'Dublin', 'Edinburgh', 'Glasgow', 'Liverpool',
      'London', 'Manchester', 'Amarante', 'Amsterdam', 'Banja Luka', 'Barcelona', 'Batumi', 'Belgrade', 'Berlin',
      'Bern', 'Bologna', 'Bolzano', 'Brno', 'Brussels', 'Bydgoszcz', 'Ghent', 'Hannover', 'Katowice', 'Kharkiv',
      'Kyiv', 'Lisbon', 'Madrid', 'Mannheim', 'Montreux', 'Moscow', 'Munich', 'Nikšić', 'Norrköping', 'Paris',
      'Reykjavik', 'Riga', 'Rome', 'Seville', 'Stockholm', 'Tallinn', 'Veszprém', 'Vienna', 'Vilnius', 'Warsaw',
      'Abu Dhabi', 'Brazzaville', 'Cairo', 'Cape Town', 'Essaouira', 'Lagos', 'Nairobi', 'Praia', 'Ambon',
      'Bangkok', 'Beijing', 'Da Lat', 'Daegu', 'Delhi', 'Hamamatsu', 'Hanoi', 'Hong Kong', 'Kuala Lumpur', 'Kyoto',
      'Manila', 'Mumbai', 'Osaka', 'Seoul', 'Shanghai', 'Singapore', 'Taipei', 'Tokyo', 'Yokohama', 'Adelaide',
      'Auckland', 'Brisbane', 'Gold Coast', 'Melbourne', 'Perth', 'Sydney', 'Wellington'];
    select count(*) into n from unnest(form) f where exists (select 1 from public.cities c where c.name = f);
    if cardinality(form) = 125 and n = 125 then ok := ok + 1;
    else problems := problems || format('the list has %s of the join form''s 125 cities', n); end if;
    select count(*) into n from public.cities where country_code collate "C" !~ '^[A-Z][A-Z]$';
    if n = 0 then ok := ok + 1; else problems := problems || format('%s cities with a country code that isn''t two capitals', n); end if;
    select count(*) into n from (values ('São Paulo', 'BR'), ('Reykjavik', 'IS'), ('Wellington', 'NZ'), ('Vancouver', 'CA'), ('Portland', 'US')) v(nm, cc)
    where exists (select 1 from public.cities c where c.name = v.nm and c.country_code = v.cc);
    if n = 5 then ok := ok + 1; else problems := problems || format('%s of 5 cities have the country expected', n); end if;
    begin
      insert into public.cities (name, country_code) values ('REYKJAVIK', 'IS');
      problems := problems || 'the same city in other capitals went on the list twice'::text;
    exception when unique_violation then ok := ok + 1; end;
    insert into public.cities (name, region, country_code) values ('Zz33ville', 'Texas', 'US'), ('Zz33ville', 'Kansas', 'US');
    ok := ok + 1;
    begin
      insert into public.cities (name, region, country_code) values ('zz33VILLE', 'TEXAS', 'US');
      problems := problems || 'the same name, region and country went on the list twice'::text;
    exception when unique_violation then ok := ok + 1; end;
    begin
      insert into public.cities (name, country_code) values ('Zz33town', 'us');
      problems := problems || 'a country code in small letters was taken'::text;
    exception when check_violation then ok := ok + 1; end;
  exception when others then problems := problems || ('the list: ' || sqlerrm); end;

  -- 2. what matched
  begin
    select id into sp from public.cities where name = 'São Paulo' and country_code = 'BR';
    select id into rk from public.cities where name = 'Reykjavik' and country_code = 'IS';
    if exists (select 1 from public.profiles where id = ann and city_id = sp and country_code = 'BR')
    then ok := ok + 1; else problems := problems || 'a member''s city in other capitals with spaces round it was not matched'::text; end if;
    if exists (select 1 from public.signups where email = 'zz33.ann@example.test' and city_id = sp and country_code = 'BR')
    then ok := ok + 1; else problems := problems || 'a sign-up''s city in other capitals with spaces round it was not matched'::text; end if;
    if exists (select 1 from public.businesses where id = b1 and city_id = rk and country_code = 'IS')
    then ok := ok + 1; else problems := problems || 'a business''s city in other capitals with spaces round it was not matched'::text; end if;
  exception when others then problems := problems || ('what matched: ' || sqlerrm); end;

  -- 3. what didn't, and the typed text everywhere
  begin
    -- skipped with cities_main: its trigger links Fay's row when it is given its city back
    if later then skipped := skipped || 'a former member passed by'::text; end if;
    select count(*) into n from public.profiles where id in (bob, nia, fay) and (id <> fay or not later) and city_id is null and country_code is null;
    if n = (case when later then 2 else 3 end) then ok := ok + 1; else problems := problems || format('%s of 3 members off the list, near it or gone were left alone', n); end if;
    if exists (select 1 from public.businesses where id = b2 and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'a business''s near miss was matched'::text; end if;
    select count(*) into n from public.signups where city_id is null and country_code is null
      and (email in ('zz33.bob@example.test', 'zz33.nia@example.test', 'zz33.dash@example.test')
           or id = (select joined_signup from public.profiles where id = fay));
    if n = 4 then ok := ok + 1; else problems := problems || format('%s of 4 sign-ups off the list, near it or with a dash were left alone', n); end if;
    select count(*) into n from (
      select 1 from public.profiles p join (values (ann, '  SÃO PAULO '), (bob, 'Zzcity'), (nia, 'Sydney, Australia'), (fay, 'Reykjavik')) v(id, t)
        on v.id = p.id and p.city collate "C" = v.t
      union all
      select 1 from public.businesses b join (values (b1, ' reykjavik '), (b2, 'Reykjavik, Iceland')) v(id, t) on v.id = b.id and b.city collate "C" = v.t
      union all
      select 1 from public.signups s join (values ('ann', '  SÃO PAULO '), ('bob', 'Zzcity'), ('nia', 'Sydney, Australia'), ('dash', '-')) v(k, t)
        on s.email = 'zz33.' || v.k || '@example.test' and s.city collate "C" = v.t
      union all
      select 1 from public.signups s where s.id = (select joined_signup from public.profiles where id = fay) and s.city = '-') q;
    if n = 11 then ok := ok + 1; else problems := problems || format('%s of 11 typed cities are as they were typed', n); end if;
  exception when others then problems := problems || ('what didn''t match: ' || sqlerrm); end;

  -- 3b. rows a trigger refuses to change: passed by, and the ones beside them matched
  begin
    -- skipped with cities_main: its trigger links this one as it is made
    if later then skipped := skipped || 'an office of an office passed by'::text;
    elsif (select parent_id from public.businesses where id = oc) = ob and (select parent_id from public.businesses where id = ob) = oa
       and exists (select 1 from public.businesses where id = oc and city = 'Reykjavik' and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'an office of an office was not passed by, or was not set up'::text; end if;
    select count(*) into n from public.businesses where id in (oa, ob, od) and city_id = rk and country_code = 'IS';
    if n = 3 then ok := ok + 1; else problems := problems || format('%s of 3 businesses beside it were matched', n); end if;
    -- skipped with cities_main: its trigger links this one as it is made
    if later then skipped := skipped || 'a deleted account''s approved sign-up passed by'::text;
    elsif exists (select 1 from public.signups where email = 'former-zz33@former.invalid' and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'a deleted account''s approved sign-up was not passed by'::text; end if;
  exception when others then problems := problems || ('rows a trigger refuses: ' || sqlerrm); end;

  -- 4. no event or series was touched: the dates keep their ids and revs, so links to them live
  begin
    select jsonb_agg(jsonb_build_array(e.id, e.rev, e.occurs_on) order by e.occurs_on) into nights1 from public.events e where e.series_id = ser;
    if ev14 is not null and exists (select 1 from public.events where id = ev14) and nights1 = nights0
    then ok := ok + 1; else problems := problems || 'a series'' future dates changed their ids or revs'::text; end if;
    if exists (select 1 from public.event_series where id = ser and rev is not distinct from srev)
    then ok := ok + 1; else problems := problems || 'the series'' rev moved'::text; end if;
    select (select count(*) from public.events where city_id is not null or country_code is not null)
         + (select count(*) from public.event_series where city_id is not null or country_code is not null) into nset1;
    -- skipped with cities_main: it links events, and its trigger links new events and series
    if later then skipped := skipped || 'no event or series linked'::text;
    elsif nset1 = nset0 and not exists (select 1 from public.events where (series_id = ser or id = evp) and (city_id is not null or country_code is not null))
       and not exists (select 1 from public.event_series where id = ser and (city_id is not null or country_code is not null))
    then ok := ok + 1; else problems := problems || format('events or series with a new column set: %s before, %s after', nset0, nset1); end if;
  exception when others then problems := problems || ('events and series: ' || sqlerrm); end;

  -- 5. grants, read from the catalog
  begin
    select string_agg(r || ' ' || p, ', ') into txt from unnest(array['anon', 'authenticated']) r,
      unnest(array['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) p where has_table_privilege(r, 'public.cities', p);
    if txt is null and has_column_privilege('authenticated', 'public.cities', 'name', 'SELECT') and not has_table_privilege('anon', 'public.cities', 'SELECT')
       and (select relrowsecurity from pg_class where oid = 'public.cities'::regclass)
    then ok := ok + 1; else problems := problems || ('cities: grants or row security wrong: ' || coalesce(txt, 'select or row security')); end if;
    select string_agg(t || '.' || c, ', ') into txt from unnest(array['profiles', 'businesses', 'events', 'event_series']) t,
      unnest(array['city_id', 'country_code']) c where not has_column_privilege('authenticated', 'public.' || t, c, 'SELECT');
    if txt is null then ok := ok + 1; else problems := problems || ('members can''t read ' || txt); end if;
    select string_agg(r || ' ' || p || ' ' || t || '.' || c, ', ') into txt from unnest(array['anon', 'authenticated']) r,
      unnest(array['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) p, unnest(array['profiles', 'businesses', 'events', 'event_series', 'signups']) t,
      unnest(array['city_id', 'country_code']) c
    where has_column_privilege(r, 'public.' || t, c, p) and not (r = 'authenticated' and p = 'SELECT' and t <> 'signups');
    -- skipped with cities_main: it gives members and strangers city_id to write
    if later then skipped := skipped || 'no write grants'::text;
    elsif txt is null then ok := ok + 1; else problems := problems || ('grants nobody asked for: ' || txt); end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;

  -- 6. as a member: reads the list and the new columns, writes neither
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', ann, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into n from public.cities where name = 'Reykjavik';
    if n = 1 then ok := ok + 1; else problems := problems || format('member: read %s rows for Reykjavik', n); end if;
    select count(*) into n from public.profiles where id = ann and city_id = sp and country_code = 'BR';
    if n = 1 then ok := ok + 1; else problems := problems || 'member: can''t read the new columns on her profile'::text; end if;
    select to_jsonb(e) into j from public.events e where e.id = evp;
    if j ? 'city_id' and j ? 'country_code' then ok := ok + 1; else problems := problems || 'member: can''t read a whole event'::text; end if;
    select to_jsonb(s) into j from public.event_series s where s.id = ser;
    if j ? 'city_id' and j ? 'country_code' then ok := ok + 1; else problems := problems || 'member: can''t read a whole series'::text; end if;
    begin
      insert into public.cities (name, country_code) values ('Zz33 mine', 'IS');
      problems := problems || 'member: put a city on the list'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin
      update public.cities set name = 'Zz33 mine' where id = rk;
      problems := problems || 'member: renamed a city'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin
      delete from public.cities where name = 'Zz33ville';
      problems := problems || 'member: took a city off the list'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    -- skipped with cities_main: it lets a member save city_id on their profile
    if later then skipped := skipped || 'member can''t save city_id'::text;
    else begin
      update public.profiles set city_id = rk where id = ann;
      problems := problems || 'member: saved city_id on her profile'::text;
    exception when insufficient_privilege then ok := ok + 1; end; end if;
    begin
      update public.profiles set country_code = 'IS' where id = ann;
      problems := problems || 'member: saved country_code on her profile'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin
      update public.businesses set city_id = sp where id = b1;
      problems := problems || 'member: saved city_id on her business'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    begin
      update public.businesses set country_code = 'BR' where id = b1;
      problems := problems || 'member: saved country_code on her business'::text;
    exception when insufficient_privilege then ok := ok + 1; end;
    reset role;
  exception when others then reset role; problems := problems || ('as a member: ' || sqlerrm); end;

  -- 7. as a stranger: no list, and the public event still opens
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    -- skipped with cities_main: it lets strangers read the main cities
    if later then skipped := skipped || 'stranger can''t read the list'::text;
    else begin
      select count(*) into n from public.cities;
      problems := problems || 'stranger: read the list'::text;
    exception when insufficient_privilege then ok := ok + 1; end; end if;
    select e.title into txt from public.events e where e.id = evp and e.city = 'Reykjavik';
    if txt = 'Zz33 public night' then ok := ok + 1; else problems := problems || 'stranger: can''t read a public event'::text; end if;
    j := public.public_event(evp);
    if j ->> 'title' = 'Zz33 public night' then ok := ok + 1; else problems := problems || 'stranger: a public event''s page is empty'::text; end if;
    reset role;
  exception when others then reset role; problems := problems || ('as a stranger: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);

  -- 8. a name on the list twice matches nobody, and a second run changes nothing already matched (a rewritten row moves)
  begin
    vera := pg_temp.test_member('zz33.vera', 'Vera', 'Zzcities', 'Veszprém');
    insert into public.cities (name, region, country_code) values ('Veszprém', 'Zz33 region', 'HU');
  exception when others then problems := problems || ('setting up the second run: ' || sqlerrm); end;
  select count(*) into n2 from public.cities;
  select concat_ws(' ', (select ctid::text from public.profiles where id = ann), (select ctid::text from public.businesses where id = b1),
    (select ctid::text from public.signups where email = 'zz33.ann@example.test')) into tids;
-- migration again
  begin
    -- skipped with cities_main: a name counts there when one main city has it, and only one Veszprém is a main city
    if later then skipped := skipped || 'a name on the list twice'::text;
    elsif exists (select 1 from public.profiles where id = vera and city = 'Veszprém' and city_id is null and country_code is null)
       and exists (select 1 from public.signups where email = 'zz33.vera@example.test' and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'a name on the list twice was matched'::text; end if;
    select concat_ws(' ', (select ctid::text from public.profiles where id = ann), (select ctid::text from public.businesses where id = b1),
      (select ctid::text from public.signups where email = 'zz33.ann@example.test')) into tids2;
    select count(*) into n from public.cities;
    if tids2 = tids and n = n2 then ok := ok + 1; else problems := problems || 'a second run changed matched rows or the list'::text; end if;
    select jsonb_agg(jsonb_build_array(e.id, e.rev, e.occurs_on) order by e.occurs_on) into nights1 from public.events e where e.series_id = ser;
    if nights1 = nights0 then ok := ok + 1; else problems := problems || 'a second run changed a series'' dates'::text; end if;
  exception when others then problems := problems || ('the second run: ' || sqlerrm); end;

  -- 9. deleting the account (the sign-in goes, as the account-delete function does it) empties the link and the country
  begin
    select id into rk from public.cities where name = 'Reykjavik' and country_code = 'IS';
    if exists (select 1 from public.profiles where id = del and city_id = rk and country_code = 'IS')
       and exists (select 1 from public.signups where id = dsu and city_id = rk and country_code = 'IS')
    then ok := ok + 1; else problems := problems || 'the member about to delete was not matched'::text; end if;
    delete from auth.users where id = del;
    if exists (select 1 from public.profiles where id = del and deleted_at is not null and city is null and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'a deleted member''s profile kept the city link or the country'::text; end if;
    if exists (select 1 from public.signups where id = dsu and city = '-' and city_id is null and country_code is null)
    then ok := ok + 1; else problems := problems || 'a deleted member''s sign-up kept the city link or the country'::text; end if;
    if not has_function_privilege('authenticated', 'private.make_former_member(uuid)', 'execute')
       and not has_function_privilege('anon', 'private.make_former_member(uuid)', 'execute')
       and not has_function_privilege('authenticated', 'private.former_member_signup(uuid)', 'execute')
       and not has_function_privilege('anon', 'private.former_member_signup(uuid)', 'execute')
    then ok := ok + 1; else problems := problems || 'members or strangers can call a deletion function'::text; end if;
  exception when others then problems := problems || ('the deletion: ' || sqlerrm); end;
