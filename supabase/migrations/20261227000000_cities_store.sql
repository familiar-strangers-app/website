-- The cities store (new look, ticket 33): one list of cities, each with its country, and room for a link to it wherever
-- a city is kept. Nothing on screen changes: no function, screen or filter reads any of this yet (ticket 65 does).
--
-- What it adds
--   * public.cities: a city's name in English, its state or region where one is needed, and its two-letter country code.
--     The same name, region and country is one row, whatever the capitals; one country may have many cities of one name
--     when their regions differ. It starts as the 125 cities of the join form (docs/join.html), with no region.
--     osm_type and osm_id are room for the map service's own id, empty until ticket 65.
--   * city_id (a link to the list) and country_code on profiles, businesses, event_series, events and signups. Both can
--     be empty, so a city typed by hand can carry a country and no link.
--   * What members, businesses and sign-ups typed is matched to the list where, trimmed and in lower case, it is the
--     name of exactly one row. No guessing, and the typed text is never written. profiles.updated_at moves for matched
--     members (profiles_touch).
--
-- events and event_series are never updated here: any update of a series runs private.series_changed, which makes its
-- future nights again under new ids, and links to them would die. Their two columns stay empty until ticket 65.
-- Deleting an account empties both columns wherever it empties the city: on the former member's profile and on their
-- sign-up (part 4).
-- Members can read the new columns and the list. Nobody can write either yet, and strangers get nothing.
-- Safe to run twice.

-- ---------- 1. the list ----------
create table if not exists public.cities (
  id uuid primary key default gen_random_uuid(),
  name text not null constraint cities_name_check check (name = btrim(name) and length(name) between 1 and 120),
  region text constraint cities_region_check check (region = btrim(region) and length(region) between 1 and 120),
  country_code text not null constraint cities_country_code_check check (country_code ~ '^[A-Z]{2}$'),
  osm_type text,
  osm_id bigint,
  created_at timestamptz not null default now()
);
create unique index if not exists cities_name_region_country_key
  on public.cities (lower(name), lower(coalesce(region, '')), country_code);
comment on table public.cities is 'The one list of cities, each with its country. Same name, region and country (any capitals) is one row.';
comment on column public.cities.name is 'The city''s name in English.';
comment on column public.cities.region is 'State or region, where the name alone doesn''t say which city. Empty for the join form''s cities.';
comment on column public.cities.country_code is 'ISO 3166-1 alpha-2, in capitals.';
comment on column public.cities.osm_type is 'The map service''s kind for this place, with osm_id. Not filled yet.';
comment on column public.cities.osm_id is 'The map service''s id for this place, with osm_type. Not filled yet.';

alter table public.cities enable row level security;
revoke all on public.cities from public, anon, authenticated;
grant select on public.cities to authenticated;
do $policy$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'cities' and policyname = 'signed in read cities') then
    create policy "signed in read cities" on public.cities for select to authenticated using (true);
  end if;
end $policy$;

-- The join form's cities, in its order
insert into public.cities (name, country_code) values
  -- North America
  ('Atlanta', 'US'), ('Austin', 'US'), ('Boston', 'US'), ('Calgary', 'CA'), ('Chicago', 'US'), ('Dallas', 'US'),
  ('Denver', 'US'), ('Detroit', 'US'), ('Houston', 'US'), ('Kansas City', 'US'), ('Las Vegas', 'US'),
  ('Los Angeles', 'US'), ('Miami', 'US'), ('Nashville', 'US'), ('New Orleans', 'US'), ('New York City', 'US'),
  ('Philadelphia', 'US'), ('Portland', 'US'), ('Sacramento', 'US'), ('Salt Lake City', 'US'), ('San Diego', 'US'),
  ('San Francisco', 'US'), ('Seattle', 'US'), ('Toronto', 'CA'), ('Vancouver', 'CA'), ('Washington DC', 'US'),
  -- Latin America and the Caribbean
  ('Bogotá', 'CO'), ('Buenos Aires', 'AR'), ('Caracas', 'VE'), ('Concepción', 'CL'), ('Frutillar', 'CL'),
  ('Havana', 'CU'), ('Huancayo', 'PE'), ('Ibagué', 'CO'), ('Kingston', 'JM'), ('Lima', 'PE'), ('Medellín', 'CO'),
  ('Mexico City', 'MX'), ('Port of Spain', 'TT'), ('Rio de Janeiro', 'BR'), ('San Juan', 'PR'), ('Santiago', 'CL'),
  ('São Paulo', 'BR'),
  -- UK and Ireland
  ('Belfast', 'GB'), ('Brighton', 'GB'), ('Cardiff', 'GB'), ('Dublin', 'IE'), ('Edinburgh', 'GB'), ('Glasgow', 'GB'),
  ('Liverpool', 'GB'), ('London', 'GB'), ('Manchester', 'GB'),
  -- Europe
  ('Amarante', 'PT'), ('Amsterdam', 'NL'), ('Banja Luka', 'BA'), ('Barcelona', 'ES'), ('Batumi', 'GE'),
  ('Belgrade', 'RS'), ('Berlin', 'DE'), ('Bern', 'CH'), ('Bologna', 'IT'), ('Bolzano', 'IT'), ('Brno', 'CZ'),
  ('Brussels', 'BE'), ('Bydgoszcz', 'PL'), ('Ghent', 'BE'), ('Hannover', 'DE'), ('Katowice', 'PL'), ('Kharkiv', 'UA'),
  ('Kyiv', 'UA'), ('Lisbon', 'PT'), ('Madrid', 'ES'), ('Mannheim', 'DE'), ('Montreux', 'CH'), ('Moscow', 'RU'),
  ('Munich', 'DE'), ('Nikšić', 'ME'), ('Norrköping', 'SE'), ('Paris', 'FR'), ('Reykjavik', 'IS'), ('Riga', 'LV'),
  ('Rome', 'IT'), ('Seville', 'ES'), ('Stockholm', 'SE'), ('Tallinn', 'EE'), ('Veszprém', 'HU'), ('Vienna', 'AT'),
  ('Vilnius', 'LT'), ('Warsaw', 'PL'),
  -- Africa and the Middle East
  ('Abu Dhabi', 'AE'), ('Brazzaville', 'CG'), ('Cairo', 'EG'), ('Cape Town', 'ZA'), ('Essaouira', 'MA'),
  ('Lagos', 'NG'), ('Nairobi', 'KE'), ('Praia', 'CV'),
  -- Asia
  ('Ambon', 'ID'), ('Bangkok', 'TH'), ('Beijing', 'CN'), ('Da Lat', 'VN'), ('Daegu', 'KR'), ('Delhi', 'IN'),
  ('Hamamatsu', 'JP'), ('Hanoi', 'VN'), ('Hong Kong', 'HK'), ('Kuala Lumpur', 'MY'), ('Kyoto', 'JP'), ('Manila', 'PH'),
  ('Mumbai', 'IN'), ('Osaka', 'JP'), ('Seoul', 'KR'), ('Shanghai', 'CN'), ('Singapore', 'SG'), ('Taipei', 'TW'),
  ('Tokyo', 'JP'), ('Yokohama', 'JP'),
  -- Australia and New Zealand
  ('Adelaide', 'AU'), ('Auckland', 'NZ'), ('Brisbane', 'AU'), ('Gold Coast', 'AU'), ('Melbourne', 'AU'),
  ('Perth', 'AU'), ('Sydney', 'AU'), ('Wellington', 'NZ')
on conflict (lower(name), lower(coalesce(region, '')), country_code) do nothing;

-- ---------- 2. the two columns, wherever a city is kept ----------
alter table public.profiles add column if not exists city_id uuid references public.cities(id);
alter table public.profiles add column if not exists country_code text
  constraint profiles_country_code_check check (country_code ~ '^[A-Z]{2}$');
alter table public.businesses add column if not exists city_id uuid references public.cities(id);
alter table public.businesses add column if not exists country_code text
  constraint businesses_country_code_check check (country_code ~ '^[A-Z]{2}$');
alter table public.event_series add column if not exists city_id uuid references public.cities(id);
alter table public.event_series add column if not exists country_code text
  constraint event_series_country_code_check check (country_code ~ '^[A-Z]{2}$');
alter table public.events add column if not exists city_id uuid references public.cities(id);
alter table public.events add column if not exists country_code text
  constraint events_country_code_check check (country_code ~ '^[A-Z]{2}$');
alter table public.signups add column if not exists city_id uuid references public.cities(id);
alter table public.signups add column if not exists country_code text
  constraint signups_country_code_check check (country_code ~ '^[A-Z]{2}$');

create index if not exists profiles_city_id_idx on public.profiles (city_id);
create index if not exists businesses_city_id_idx on public.businesses (city_id);
create index if not exists event_series_city_id_idx on public.event_series (city_id);
create index if not exists events_city_id_idx on public.events (city_id);
create index if not exists signups_city_id_idx on public.signups (city_id);

-- Read only. The app reads events and event_series with select('*'), so a column there without SELECT could break the
-- event page. businesses has table-wide SELECT for members, which covers its new columns; nobody reads signups.
grant select (city_id, country_code) on public.profiles to authenticated;
grant select (city_id, country_code) on public.events to authenticated;
grant select (city_id, country_code) on public.event_series to authenticated;

-- ---------- 3. what was typed, matched where it is exactly one city's name ----------
-- One row a trigger refuses would stop the whole migration, so every row an update of these two columns would be refused
-- on is passed by, and keeps both columns empty:
--   * a former member (former_member_stays refuses any change);
--   * a business whose parent has a parent itself (businesses_check_parent refuses any change to it; the app doesn't make
--     one, the API can);
--   * a deleted account's sign-up marked approved (former_signup_stays; the deletion takes the mark off, so none is
--     expected). A deleted account's sign-up has '-' for a city anyway.
update public.profiles t set city_id = c.id, country_code = c.country_code
from (select lower(name) as name_key, min(id::text)::uuid as id, min(country_code) as country_code
      from public.cities group by lower(name) having count(*) = 1) c
where t.city_id is null and t.deleted_at is null and t.city is not null and t.city <> '-'
  and lower(trim(t.city)) = c.name_key;

update public.businesses t set city_id = c.id, country_code = c.country_code
from (select lower(name) as name_key, min(id::text)::uuid as id, min(country_code) as country_code
      from public.cities group by lower(name) having count(*) = 1) c
where t.city_id is null and t.city is not null and t.city <> '-'
  and not exists (select 1 from public.businesses parent where parent.id = t.parent_id and parent.parent_id is not null)
  and lower(trim(t.city)) = c.name_key;

update public.signups t set city_id = c.id, country_code = c.country_code
from (select lower(name) as name_key, min(id::text)::uuid as id, min(country_code) as country_code
      from public.cities group by lower(name) having count(*) = 1) c
where t.city_id is null and t.city is not null and t.city <> '-'
  and not (t.email like 'former-%@former.invalid' and t.approved is true)
  and lower(trim(t.city)) = c.name_key;

-- ---------- 4. a deleted account's city goes whole ----------
-- The two functions that empty a city when an account is deleted now empty the link and the country with it.
-- The sign-up: as 20261212222409_deletion_works.sql makes it (the live text was compared), plus the two columns.
create or replace function private.former_member_signup(p_uid uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.signups s set
    email = 'former-' || substr(md5(gen_random_uuid()::text), 1, 16) || '@former.invalid',
    first_name = '-', last_name = '-', city = '-', city_id = null, country_code = null,
    roles = null, handle = null, linkedin = null, work_email = null,
    company = null, heard_about = null, referrer = null, utm = '{}'::jsonb, topics = '{}'::text[],
    host_interest = null, share_interest = null, approved = false,
    thanks_sent_at = coalesce(s.thanks_sent_at, now())
  where s.id = (select p.joined_signup from public.profiles p where p.id = p_uid)
     or lower(s.email) = (select lower(u.email) from auth.users u where u.id = p_uid);
  -- stops pressed as a guest at their sign-in address are carried afresh if they join again (ticket 34's carry)
  update public.guest_email_stops g set carried_at = null
  where g.email = (select lower(u.email) from auth.users u where u.id = p_uid);
end $$;
revoke all on function private.former_member_signup(uuid) from public, anon, authenticated;

-- The profile: make_former_member has been patched in place since it was made, so it is patched in place again. The
-- line's "city = null," must occur once, or this stops.
do $patch$
declare d text := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
  anchor text := ' city = null,';
begin
  if position('city_id = null' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'make_former_member: its city was not found once'; end if;
    execute replace(d, anchor, ' city = null, city_id = null, country_code = null,');
  end if;
end $patch$;
