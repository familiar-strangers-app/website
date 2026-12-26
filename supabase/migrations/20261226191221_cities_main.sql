-- The cities store, second step (new look, ticket 65a): which cities are main ones, their map ids, and a link that keeps
-- up with the typed city. On top of cities_store. Nothing on screen changes: no screen reads or sends any of this yet.
--
-- What it adds
--   1. public.cities.main: true for the join form's 125 cities, empty for any other. Each of the 125 gets the map
--      service's id (osm_type, osm_id) and, where the map gives one, its region. One map id is one row.
--   2. Strangers read id, name and country_code of main cities only. A city that isn't a main one can say where a member
--      is or where a private event is held, so it never reaches them. Members read the list as before. Nobody writes it.
--   3. events are linked to the main city they name, by cities_store's rule: trimmed and in lower case, exactly one main
--      city's name. The typed text isn't written and no event gets a new id; each linked event's rev moves by one.
--      event_series is never updated here: an update of a series remakes its future nights under new ids, and links to
--      them would die (private.series_changed).
--   4. One trigger on each of the five tables with a city keeps city, city_id and country_code in step (private.city_link).
--      The typed city stays everywhere. An old copy of the join page or the app sends the city alone and still saves. A
--      row with no link gets one the next time it is saved with a city that is a main city's name.
--   5. A series hands its link and country to its nights, and my_signup gives the link with the city.
--   6. Members may save city_id on their profile, events and series; strangers may send it on a sign-up. country_code
--      has no write grant: the trigger sets it.
-- Safe to run twice.

-- ---------- 1. main cities, their map ids and regions ----------
alter table public.cities add column if not exists main boolean;
comment on column public.cities.main is 'True for a main city, one members pick as theirs. Empty for any other.';
comment on column public.cities.region is 'State or region as the map service gives it. Empty where it gives none.';
comment on column public.cities.osm_type is 'The map service''s kind for this place, with osm_id: N (a point) or R (an area). Filled for the main cities.';
comment on column public.cities.osm_id is 'The map service''s id for this place, with osm_type. Filled for the main cities.';

-- San Juan keeps PR and Hong Kong keeps HK, though the map files them under US and CN. Only a row with neither a map id
-- nor a region is written, and never beside a main city of that name: a second run changes nothing, and can't mark a
-- city of the same name and country added since.
update public.cities c set main = true, osm_type = v.osm_type, osm_id = v.osm_id, region = v.region
from (values
    ('Atlanta', 'US', 'R', 119557, 'Georgia'), ('Austin', 'US', 'R', 113314, 'Texas'),
    ('Boston', 'US', 'R', 2315704, 'Massachusetts'), ('Calgary', 'CA', 'R', 3227127, 'Alberta'),
    ('Chicago', 'US', 'R', 122604, 'Illinois'), ('Dallas', 'US', 'R', 6571629, 'Texas'),
    ('Denver', 'US', 'R', 1411339, 'Colorado'), ('Detroit', 'US', 'R', 134591, 'Michigan'),
    ('Houston', 'US', 'R', 2688911, 'Texas'), ('Kansas City', 'US', 'R', 141008, 'Missouri'),
    ('Las Vegas', 'US', 'R', 170117, 'Nevada'), ('Los Angeles', 'US', 'R', 207359, 'California'),
    ('Miami', 'US', 'R', 1216769, 'Florida'), ('Nashville', 'US', 'R', 197472, 'Tennessee'),
    ('New Orleans', 'US', 'R', 131885, 'Louisiana'), ('New York City', 'US', 'R', 175905, 'New York'),
    ('Philadelphia', 'US', 'R', 188022, 'Pennsylvania'), ('Portland', 'US', 'R', 186579, 'Oregon'),
    ('Sacramento', 'US', 'R', 6232940, 'California'), ('Salt Lake City', 'US', 'R', 198770, 'Utah'),
    ('San Diego', 'US', 'R', 253832, 'California'), ('San Francisco', 'US', 'R', 111968, 'California'),
    ('Seattle', 'US', 'R', 237385, 'Washington'), ('Toronto', 'CA', 'R', 324211, 'Ontario'),
    ('Vancouver', 'CA', 'R', 1852574, 'British Columbia'), ('Washington DC', 'US', 'R', 5396194, 'District of Columbia'),
    ('Bogotá', 'CO', 'R', 7426387, 'Bogota, Capital District'),
    ('Buenos Aires', 'AR', 'R', 1224652, 'Autonomous City of Buenos Aires'),
    ('Caracas', 'VE', 'R', 11219583, 'Capital District'), ('Concepción', 'CL', 'R', 1620105, 'Biobío Region'),
    ('Frutillar', 'CL', 'R', 1796410, 'Los Lagos Region'), ('Havana', 'CU', 'R', 1854615, null),
    ('Huancayo', 'PE', 'N', 268127318, 'Department of Junín'), ('Ibagué', 'CO', 'R', 1342108, 'Tolima'),
    ('Kingston', 'JM', 'N', 53371112, null), ('Lima', 'PE', 'N', 4289361265, 'Department of Lima'),
    ('Medellín', 'CO', 'R', 1343264, 'Antioquia'), ('Mexico City', 'MX', 'R', 17483459, 'Mexico City'),
    ('Port of Spain', 'TT', 'R', 7363637, null), ('Rio de Janeiro', 'BR', 'R', 2697338, 'Rio de Janeiro'),
    ('San Juan', 'PR', 'N', 53200527, 'Puerto Rico'), ('Santiago', 'CL', 'N', 50016356, 'Santiago Metropolitan Region'),
    ('São Paulo', 'BR', 'R', 298285, 'São Paulo'), ('Belfast', 'GB', 'R', 19414244, 'Northern Ireland'),
    ('Brighton', 'GB', 'N', 1326762432, 'England'), ('Cardiff', 'GB', 'N', 738885245, 'Wales'),
    ('Dublin', 'IE', 'R', 1109531, null), ('Edinburgh', 'GB', 'R', 1920901, 'Scotland'),
    ('Glasgow', 'GB', 'N', 11127374, 'Scotland'), ('Liverpool', 'GB', 'N', 21421501, 'England'),
    ('London', 'GB', 'R', 175342, 'England'), ('Manchester', 'GB', 'N', 294001443, 'England'),
    ('Amarante', 'PT', 'R', 5268485, null), ('Amsterdam', 'NL', 'R', 271110, 'North Holland'),
    ('Banja Luka', 'BA', 'R', 9063920, 'Republika Srpska'), ('Barcelona', 'ES', 'R', 347950, 'Catalonia'),
    ('Batumi', 'GE', 'R', 2009237, 'Autonomous Republic of Adjara'), ('Belgrade', 'RS', 'N', 60571493, 'Central Serbia'),
    ('Berlin', 'DE', 'R', 62422, null), ('Bern', 'CH', 'R', 1682378, 'Bern'),
    ('Bologna', 'IT', 'R', 43172, 'Emilia-Romagna'), ('Bolzano', 'IT', 'R', 47207, 'Trentino – Alto Adige/Südtirol'),
    ('Brno', 'CZ', 'R', 438171, 'South Moravian Region'), ('Brussels', 'BE', 'R', 58274, 'Brussels-Capital'),
    ('Bydgoszcz', 'PL', 'R', 358688, 'Kuyavian-Pomeranian Voivodeship'), ('Ghent', 'BE', 'R', 897671, 'East Flanders'),
    ('Hannover', 'DE', 'R', 59418, 'Lower Saxony'), ('Katowice', 'PL', 'R', 332321, 'Silesian Voivodeship'),
    ('Kharkiv', 'UA', 'R', 3154746, 'Kharkiv Oblast'), ('Kyiv', 'UA', 'R', 421866, null),
    ('Lisbon', 'PT', 'R', 5400890, null), ('Madrid', 'ES', 'R', 5326784, 'Community of Madrid'),
    ('Mannheim', 'DE', 'R', 62691, 'Baden-Württemberg'), ('Montreux', 'CH', 'R', 1685062, 'Vaud'),
    ('Moscow', 'RU', 'R', 2555133, 'Moscow'), ('Munich', 'DE', 'R', 62428, 'Bavaria'), ('Nikšić', 'ME', 'R', 11497014, null),
    ('Norrköping', 'SE', 'N', 27431648, null), ('Paris', 'FR', 'R', 71525, 'Île-de-France'),
    ('Reykjavik', 'IS', 'R', 2580605, null), ('Riga', 'LV', 'R', 13048688, null), ('Rome', 'IT', 'R', 41485, 'Lazio'),
    ('Seville', 'ES', 'R', 342563, 'Andalusia'), ('Stockholm', 'SE', 'N', 25929985, null),
    ('Tallinn', 'EE', 'R', 2164745, null), ('Veszprém', 'HU', 'R', 1078442, 'Transdanubia'),
    ('Vienna', 'AT', 'R', 109166, null), ('Vilnius', 'LT', 'R', 1529146, 'Vilnius County'),
    ('Warsaw', 'PL', 'R', 336075, 'Masovian Voivodeship'), ('Abu Dhabi', 'AE', 'R', 4479763, 'Abu Dhabi'),
    ('Brazzaville', 'CG', 'R', 16370691, 'Brazzaville (department)'), ('Cairo', 'EG', 'R', 5466227, 'Cairo'),
    ('Cape Town', 'ZA', 'N', 32675806, 'Western Cape'), ('Essaouira', 'MA', 'R', 2821038, 'Marrakesh-Safi'),
    ('Lagos', 'NG', 'N', 27565124, 'Lagos'), ('Nairobi', 'KE', 'R', 9185096, 'Nairobi County'),
    ('Praia', 'CV', 'N', 28095099, null), ('Ambon', 'ID', 'R', 13262351, 'Moluccas'), ('Bangkok', 'TH', 'R', 92277, null),
    ('Beijing', 'CN', 'R', 912940, null), ('Da Lat', 'VN', 'N', 369486906, 'Lâm Đồng Province'),
    ('Daegu', 'KR', 'R', 2395674, null), ('Delhi', 'IN', 'R', 21180767, 'Delhi'),
    ('Hamamatsu', 'JP', 'R', 4674741, 'Shizuoka Prefecture'), ('Hanoi', 'VN', 'R', 1903516, null),
    ('Hong Kong', 'HK', 'R', 20044132, 'Hong Kong'), ('Kuala Lumpur', 'MY', 'R', 2939672, null),
    ('Kyoto', 'JP', 'R', 357794, 'Kyoto Prefecture'), ('Manila', 'PH', 'R', 103703, 'Metro Manila'),
    ('Mumbai', 'IN', 'R', 7888990, 'Maharashtra'), ('Osaka', 'JP', 'R', 358674, 'Osaka Prefecture'),
    ('Seoul', 'KR', 'R', 2297418, null), ('Shanghai', 'CN', 'N', 778910398, 'Shanghai'),
    ('Singapore', 'SG', 'R', 17140517, null), ('Taipei', 'TW', 'R', 1293250, null), ('Tokyo', 'JP', 'R', 1543125, null),
    ('Yokohama', 'JP', 'R', 2689482, 'Kanagawa Prefecture'), ('Adelaide', 'AU', 'R', 11381689, 'South Australia'),
    ('Auckland', 'NZ', 'N', 292806332, 'Auckland'), ('Brisbane', 'AU', 'R', 14027280, 'Queensland'),
    ('Gold Coast', 'AU', 'N', 145620822, 'Queensland'), ('Melbourne', 'AU', 'R', 4246124, 'Victoria'),
    ('Perth', 'AU', 'N', 29277817, 'Western Australia'), ('Sydney', 'AU', 'R', 5750005, 'New South Wales'),
    ('Wellington', 'NZ', 'N', 204648, 'Wellington')
  ) v(name, country_code, osm_type, osm_id, region)
where c.name = v.name and c.country_code = v.country_code and c.osm_id is null and c.region is null
  and not exists (select 1 from public.cities m where m.name = v.name and m.country_code = v.country_code and m.main is true);

create unique index if not exists cities_osm_key on public.cities (osm_type, osm_id) where osm_id is not null;

-- ---------- 2. strangers: three columns of the main cities ----------
grant select (id, name, country_code) on public.cities to anon;
do $policy$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'cities' and policyname = 'anyone reads main cities') then
    create policy "anyone reads main cities" on public.cities for select to anon using (main is true);
  end if;
end $policy$;

-- ---------- 3. events that name a main city ----------
-- Before the trigger is made, and only then: with it there, writing the link would write the city's name over what was
-- typed. Once it is there every new event is linked as it is saved.
do $fill$
begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.events'::regclass and tgname = 'events_city_link') then
    update public.events t set city_id = c.id, country_code = c.country_code
    from (select lower(name) as name_key, min(id::text)::uuid as id, min(country_code) as country_code
          from public.cities where main is true group by lower(name) having count(*) = 1) c
    where t.city_id is null and t.country_code is null and lower(trim(t.city)) = c.name_key;
  end if;
end $fill$;

-- ---------- 4. city, city_id and country_code in step ----------
-- In this order:
--   a. A link was given: the city takes that city's name and the country its country. A sign-up may only link to a main
--      city; any other link there is emptied and the next rule decides.
--   b. Otherwise, if the row has no link or its city changed: the link and country are those of the one main city of that
--      name (trimmed, any capitals), or empty. So a link can't be emptied while the city is a main city's name.
--   c. Otherwise nothing changes.
-- It refuses nothing. A link to no city at all is left for the foreign key to refuse, except on a sign-up (rule a).
-- Security definer, since a stranger's sign-up runs it and strangers can't read cities.main.
create or replace function private.city_link() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  link_given boolean := new.city_id is not null;
  by_name boolean := true;
  c_id uuid; c_name text; c_country text;
begin
  if tg_op = 'UPDATE' then
    link_given := new.city_id is not null and new.city_id is distinct from old.city_id;
    by_name := new.city_id is null or new.city is distinct from old.city;
  end if;
  if link_given and tg_table_name = 'signups'
     and not exists (select 1 from public.cities c where c.id = new.city_id and c.main is true) then
    new.city_id := null;
    link_given := false;
    by_name := true;
  end if;
  if link_given then
    select c.name, c.country_code into c_name, c_country from public.cities c where c.id = new.city_id;
    if found then
      new.city := c_name;
      new.country_code := c_country;
    end if;
  elsif by_name then
    select min(c.id::text)::uuid, min(c.country_code) into c_id, c_country
    from public.cities c where c.main is true and lower(c.name) = lower(trim(new.city)) having count(*) = 1;
    new.city_id := c_id;
    new.country_code := c_country;
  end if;
  return new;
end $$;
revoke all on function private.city_link() from public, anon, authenticated;

-- Triggers of one kind run by name. On events and event_series these come before events_stale_save and
-- series_stale_save, which compare the row as it will be stored (20261223072053_stale_form_save.sql).
-- The column list matters on event_series: an update of the host alone must not run this. If it linked the series too,
-- private.series_changed would no longer see a change of host only, and would remake the future nights under new ids.
create or replace trigger profiles_city_link before insert or update of city, city_id, country_code on public.profiles
  for each row execute function private.city_link();
create or replace trigger businesses_city_link before insert or update of city, city_id, country_code on public.businesses
  for each row execute function private.city_link();
create or replace trigger events_city_link before insert or update of city, city_id, country_code on public.events
  for each row execute function private.city_link();
create or replace trigger series_city_link before insert or update of city, city_id, country_code on public.event_series
  for each row execute function private.city_link();
create or replace trigger signups_city_link before insert or update of city, city_id, country_code on public.signups
  for each row execute function private.city_link();

-- ---------- 5. a series' nights, and my_signup ----------
-- Patched in place: each anchor must be found once, or this stops.
-- A series from before this has no link until it is saved with its city, while part 3 linked its nights. A night that is
-- kept through another change of the series is handed the empty link with the city, and events_city_link matches the
-- name again in the same update, so it stays linked.
do $patch$
declare d text; r record;
begin
  d := pg_get_functiondef('private.series_changed()'::regprocedure);
  if position('city_id' in d) = 0 then
    if (length(d) - length(replace(d, ' city = new.city,', ''))) / length(' city = new.city,') <> 1 then
      raise exception 'series_changed: its city was not found once';
    end if;
    execute replace(d, ' city = new.city,', ' city = new.city, city_id = new.city_id, country_code = new.country_code,');
  end if;
  d := pg_get_functiondef('private.fill_series(uuid)'::regprocedure);
  if position('city_id' in d) = 0 then
    for r in select * from (values (' address, city, links,', ' address, city, city_id, country_code, links,'),
        (' s.address, s.city, s.links,', ' s.address, s.city, s.city_id, s.country_code, s.links,')) v(was, now_) loop
      if (length(d) - length(replace(d, r.was, ''))) / length(r.was) <> 1 then
        raise exception 'fill_series: "%" was not found once', r.was;
      end if;
      d := replace(d, r.was, r.now_);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('public.my_signup()'::regprocedure);
  if position('city_id' in d) = 0 then
    if (length(d) - length(replace(d, '''city'', s.city', ''))) / length('''city'', s.city') <> 1 then
      raise exception 'my_signup: its city was not found once';
    end if;
    execute replace(d, '''city'', s.city', '''city'', s.city, ''city_id'', s.city_id');
  end if;
end $patch$;

-- ---------- 6. who may send a link ----------
grant insert (city_id), update (city_id) on public.profiles, public.events, public.event_series to authenticated;
grant insert (city_id) on public.signups to anon;
