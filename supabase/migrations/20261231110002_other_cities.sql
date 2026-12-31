-- Other cities: a member's own list of cities besides the main one, and adding one from the city search (new look, ticket 104
-- part 4, the store). No screen uses it until ticket 103 part 1.
--
-- The words used here: Kit's main city is the one on the profile. Other cities are links from Kit to public.cities, as many
-- as Kit likes up to 200. A main city can be one of them, and so can the one Kit has as main city.
--
--   * private.member_other_cities: the links. Only the member reads, adds and removes their own, through the calls below. It is
--     never on the profile others see, never on the card and never in search, and no business and no app owner has a read of it.
--   * private.member_city_adds: when a member put a city on the shared list that wasn't there, for the day's limit and
--     nothing else. It doesn't say which city. Rows over a day old go the next time the member adds one.
--   * public.cities stays the one shared list. It grows only through other_city_add_searched, and never by a main city. A row
--     that is there is never changed: not its name, region, country, map id or main mark.
--
-- Calls for the app, for signed-in members, about themselves only. Each answers with the whole list, in the order added:
--   {"state": "ok" | "limit" | "full", "cities": [{"id", "name", "region", "country_code", "main"}]}
--   limit: the city isn't on the shared list and the member has added ten to it in the last 24 hours. Nothing was added.
--   full: the member has 200 other cities. Nothing was added.
--   my_other_cities()            the list as it is
--   other_city_add(city)         one on the shared list, by id. No such city: 22023
--   other_city_add_searched(name, region, country, osm_type, osm_id, kind)
--                                one the city search found, with what the map service said about it
--   other_city_remove(city)      by id. One that isn't on the member's list changes nothing
--   A press sent twice (its answer was lost) changes nothing the second time.
--
-- What the kind check does and doesn't promise: the browser asks the map service and passes on its answer, and the database
-- can't ask the map service itself. So a place passed on as a suburb, a village or anything but a city or town is refused, but
-- the row's name, region, country and map id are what the browser said, not something checked with the map service.
--
-- Who can call: as for the roles store (20261231064424_roles_store.sql). An account on hold is refused by the gate every API call
-- passes. One waiting to be deleted can read its list and not change it. A deleted one can do neither.
-- Adds only. Nothing here grants or takes away a read of public.cities. Safe to run twice.
-- Test: tools/rollback_tests/other_cities_checks.sql.

-- ---------- 1. the store ----------
create table if not exists private.member_other_cities (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  city_id uuid not null references public.cities(id),
  place integer not null,                             -- the order they were added in
  added_at timestamptz not null default now(),
  primary key (profile_id, city_id)
);
create index if not exists member_other_cities_city_idx on private.member_other_cities (city_id);
revoke all on private.member_other_cities from public, anon, authenticated;
comment on table private.member_other_cities is 'A member''s cities besides the main one. Read by the member alone, through my_other_cities().';

create table if not exists private.member_city_adds (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  added_at timestamptz not null default now()
);
create index if not exists member_city_adds_profile_idx on private.member_city_adds (profile_id, added_at);
revoke all on private.member_city_adds from public, anon, authenticated;
comment on table private.member_city_adds is 'When a member put a new city on the shared list, for the day''s limit only. Not which city.';

insert into private.former_member_rules (tbl, col, action, why) values
  ('private.member_other_cities', 'profile_id', 'delete', 'their other cities'),
  ('private.member_city_adds', 'profile_id', 'delete', 'when they put a city on the shared list')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

comment on column public.cities.osm_type is 'The map service''s kind for this place, with osm_id: N (a point), R (an area) or W (an outline).';
comment on column public.cities.osm_id is 'The map service''s id for this place, with osm_type.';

-- ---------- 2. what the calls share ----------
-- Who is asking, one change at a time for each member. The profile is read under the lock and held until the call ends, so a
-- change and the account's deletion never overlap: private.make_former_member locks the same row for update, first of all.
-- If it is there first, this waits and then finds the account gone. If this is first, the deletion waits and then removes what
-- was added. The deletion never takes the advisory lock, so neither can wait for the other in a ring. An ordinary save of the
-- profile isn't held up by "for key share"; a change of handle waits for the call to end.
create or replace function private.other_cities_caller() returns uuid
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('member_other_cities:' || uid::text, 0));
  perform 1 from public.profiles p where p.id = uid and p.deleting_at is null and p.deleted_at is null
    and not coalesce(p.backoffice, false) for key share;
  if not found then raise exception 'not allowed' using errcode = '42501'; end if;
  return uid;
end $$;

-- the answer every call gives
create or replace function private.other_cities_answer(p_member uuid, p_state text) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('state', p_state, 'cities', coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'region', c.region, 'country_code', c.country_code, 'main', c.main is true)
                     order by o.place)
    from private.member_other_cities o join public.cities c on c.id = o.city_id where o.profile_id = p_member), '[]'::jsonb));
$$;

-- room for one more?
create or replace function private.other_cities_full(p_member uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select count(*) >= 200 from private.member_other_cities o where o.profile_id = p_member;
$$;

-- a city on the shared list becomes one of the member's; one they have already stays where it is
create or replace function private.other_city_link(p_member uuid, p_city uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
begin
  if not exists (select 1 from private.member_other_cities o where o.profile_id = p_member and o.city_id = p_city) then
    if private.other_cities_full(p_member) then return private.other_cities_answer(p_member, 'full'); end if;
    insert into private.member_other_cities (profile_id, city_id, place)
    values (p_member, p_city, coalesce((select max(o.place) from private.member_other_cities o where o.profile_id = p_member), 0) + 1);
  end if;
  return private.other_cities_answer(p_member, 'ok');
end $$;

-- The row on the shared list for a place the search found: by its map id, then by name, region and country (any capitals).
create or replace function private.city_listed(p_name text, p_region text, p_country text, p_osm_type text, p_osm_id bigint) returns uuid
language sql stable security definer set search_path to '' as $$
  select coalesce(
    (select c.id from public.cities c where c.osm_type = p_osm_type and c.osm_id = p_osm_id),
    (select c.id from public.cities c where lower(c.name) = lower(p_name) and lower(coalesce(c.region, '')) = lower(coalesce(p_region, ''))
       and c.country_code = p_country));
$$;

-- A name or region as it is stored: the blanks at its ends off, null when nothing is left. Refuses what can't be seen, by
-- Unicode's own kinds: control characters, format characters (Cf), line and paragraph separators, every code point it calls
-- default ignorable (the Hangul fillers and variation selectors are among them), and the blank Braille pattern.
-- The two joiners are format characters that real names are spelled with, so they pass between two letters of the scripts that use
-- them (Arabic to Sinhala), and nowhere else.
create or replace function private.city_words(p text) returns text
language plpgsql immutable set search_path to '' as $$
declare w text := normalize(private.role_words(p), NFC);
begin
  if length(w) > 120 then raise exception 'city name too long' using errcode = '22001'; end if;
  if regexp_replace(w, '([\u0600-\u0dff])[\u200c\u200d](?=[\u0600-\u0dff])', '\1', 'g') ~ ('['
      || '\u0001-\u001f\u007f-\u009f\u00ad\u034f\u0600-\u0605\u061c\u06dd\u070f\u0890\u0891\u08e2\u115f\u1160\u17b4\u17b5\u180b-\u180f'
      || '\u200b-\u200f\u2028-\u202e\u2060-\u206f\u2800\u3164\ufe00-\ufe0f\ufeff\uffa0\ufff0-\ufffb'
      || '\U000110bd\U000110cd\U00013430-\U0001343f\U0001bca0-\U0001bca3\U0001d173-\U0001d17a\U000e0000-\U000e0fff'
      || ']') then
    raise exception 'not a city name' using errcode = '22023'; end if;
  return w;
end $$;

-- ---------- 3. what the app calls ----------
create or replace function public.my_other_cities() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null or not exists (select 1 from public.profiles p where p.id = uid and p.deleted_at is null) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  return private.other_cities_answer(uid, 'ok');
end $$;

create or replace function public.other_city_add(p_city uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.other_cities_caller();
begin
  if not exists (select 1 from public.cities c where c.id = p_city) then raise exception 'no such city' using errcode = '22023'; end if;
  return private.other_city_link(uid, p_city);
end $$;

create or replace function public.other_city_add_searched(p_name text, p_region text, p_country text, p_osm_type text, p_osm_id bigint, p_kind text)
returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.other_cities_caller(); v_name text := private.city_words(p_name); v_region text := private.city_words(p_region); c uuid;
begin
  if not coalesce(p_kind in ('city', 'town'), false) then raise exception 'not a city or town' using errcode = '22023'; end if;
  if v_name is null then raise exception 'a city name' using errcode = '22023'; end if;
  if v_name !~ '[[:alnum:]]' then raise exception 'not a city name' using errcode = '22023'; end if;   -- a letter or digit, any script
  if not coalesce(p_country ~ '^[A-Z]{2}$', false) then raise exception 'a country code' using errcode = '22023'; end if;
  if not coalesce(p_osm_type in ('N', 'W', 'R') and p_osm_id > 0, false) then raise exception 'a map id' using errcode = '22023'; end if;

  c := private.city_listed(v_name, v_region, p_country, p_osm_type, p_osm_id);
  if c is null then
    -- new to the shared list. Nothing goes on it that the member has no room for
    if private.other_cities_full(uid) then return private.other_cities_answer(uid, 'full'); end if;
    delete from private.member_city_adds a where a.profile_id = uid and a.added_at <= now() - interval '24 hours';
    if (select count(*) from private.member_city_adds a where a.profile_id = uid) >= 10 then return private.other_cities_answer(uid, 'limit'); end if;
    -- Someone adding the same one at this moment: the insert waits for them, then adds nothing, and their row is the one
    insert into public.cities (name, region, country_code, osm_type, osm_id) values (v_name, v_region, p_country, p_osm_type, p_osm_id)
    on conflict do nothing returning id into c;
    if c is not null then
      insert into private.member_city_adds (profile_id) values (uid);
    else
      c := private.city_listed(v_name, v_region, p_country, p_osm_type, p_osm_id);
    end if;
  end if;
  return private.other_city_link(uid, c);
end $$;

create or replace function public.other_city_remove(p_city uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.other_cities_caller();
begin
  delete from private.member_other_cities o where o.profile_id = uid and o.city_id = p_city;
  return private.other_cities_answer(uid, 'ok');
end $$;

revoke all on function private.other_cities_caller(), private.other_cities_answer(uuid, text), private.other_cities_full(uuid),
  private.other_city_link(uuid, uuid), private.city_listed(text, text, text, text, bigint), private.city_words(text),
  public.my_other_cities(), public.other_city_add(uuid), public.other_city_add_searched(text, text, text, text, bigint, text),
  public.other_city_remove(uuid) from public, anon, authenticated;
grant execute on function public.my_other_cities(), public.other_city_add(uuid),
  public.other_city_add_searched(text, text, text, text, bigint, text), public.other_city_remove(uuid) to authenticated;
