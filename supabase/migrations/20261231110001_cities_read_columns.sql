-- Members read five columns of the cities list (new look, ticket 65c part 1): id, name, region, country_code and main.
-- The map id (osm_type, osm_id) and the day a city was added stay with the database.
--
-- A table-wide read becomes a list of columns, so this takes a grant away and gives a smaller one. The two policies and
-- what strangers read (id, name and country_code of main cities) don't change, and nobody writes the list.
-- What reads the table as a member: docs/app/cities.js, which asks for id, name and country_code and filters on main.
-- No view, policy of another table, edge function or function that runs as its caller reads it: private.city_link runs as its
-- owner, and so do the checks of the links to it.
-- A new column of this table is given to members by name, or they don't read it.
-- Safe to run twice.
revoke select on public.cities from authenticated;
grant select (id, name, region, country_code, main) on public.cities to authenticated;
