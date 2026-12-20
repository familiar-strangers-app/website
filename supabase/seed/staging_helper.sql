-- Staging only: the scratch loader's three functions (ticket 54, 15 Dec 2026; the parse, 20 Dec, working-notes 06).
-- Made by `python3 tools/staging_send.py --helper-sql`; tools/staging_send_check.py checks this file and the staging
-- seed hold that text word for word. Never in supabase/migrations/, which reach production.
-- zz_scratch_put stores one piece of text in zz_scratch.blocks (making the table with the text of
-- `sql_send.py setup` when it is missing) and refuses a piece that is already there. zz_scratch_check reports each
-- name's pieces, characters and md5. zz_scratch_parse has Postgres parse one do block's body: it makes a throwaway
-- plpgsql function with that body (Postgres checks its syntax as it is made, with check_function_bodies on), never
-- calls it, and always rolls it back; it returns null, or Postgres's message. So the helper stores text and has
-- Postgres parse it; it still never runs it: running stays with `sql_send.py run` through execute_sql. Only
-- service_role (staging's secret key) may call them. Safe to run again.
-- The guard asks one question, private.is_production(), as each function does. It no longer looks at the accounts:
-- staging may hold one that is not a seed account (a sign-in probe), and the file stopped there (working-notes 18).
do $guard$ begin
  if private.is_production() then
    raise exception 'This is production. The scratch loader is for staging only.';
  end if;
end $guard$;

create or replace function public.zz_scratch_put(p_name text, p_n integer, p_body text) returns integer
language plpgsql security definer set search_path = '' as $f$
begin
  if private.is_production() then
    raise exception 'zz_scratch_put: this is production; the scratch loader is for staging only';
  end if;
  if p_name is null or p_name !~ '^[A-Za-z0-9_]+$' or p_n is null or p_n < 1 or p_body is null then
    raise exception 'zz_scratch_put: a name is letters, digits and _ only, pieces count from 1, and a piece has text';
  end if;
  if to_regclass('zz_scratch.blocks') is null then
    create schema if not exists zz_scratch;
    revoke all on schema zz_scratch from public, anon, authenticated;
    create table if not exists zz_scratch.blocks(name text not null, n integer not null, body text not null, primary key (name, n));
    revoke all on zz_scratch.blocks from public, anon, authenticated;
  end if;
  if exists (select 1 from zz_scratch.blocks b where b.name = p_name and b.n = p_n) then
    raise exception 'zz_scratch_put: % piece % is already loaded; load again under a new name', p_name, p_n;
  end if;
  insert into zz_scratch.blocks(name, n, body) values (p_name, p_n, p_body);
  return length(p_body);
end $f$;

create or replace function public.zz_scratch_check(p_names text[])
returns table(block text, pieces bigint, chars bigint, md5sum text)
language plpgsql stable security definer set search_path = '' as $f$
begin
  if private.is_production() then
    raise exception 'zz_scratch_check: this is production; the scratch loader is for staging only';
  end if;
  if to_regclass('zz_scratch.blocks') is null then
    return;
  end if;
  return query
    select b.name, count(*), sum(length(b.body))::bigint, pg_catalog.md5(string_agg(b.body, '' order by b.n))
    from zz_scratch.blocks b where b.name = any(p_names) group by b.name order by b.name;
end $f$;

create or replace function public.zz_scratch_parse(p_body text) returns text
language plpgsql security definer set search_path = '' set check_function_bodies = on as $f$
declare
  made boolean := false;
  msg text;
begin
  if private.is_production() then
    raise exception 'zz_scratch_parse: this is production; the scratch loader is for staging only';
  end if;
  if p_body is null then
    raise exception 'zz_scratch_parse: a body has text';
  end if;
  -- the body goes in as a quoted literal (%L), never as a statement; the function made is never called, and the
  -- raise at the end of this sub-block rolls it back every time
  begin
    execute pg_catalog.format('create function pg_temp.zz_scratch_parse_probe() returns void language plpgsql as %L', p_body);
    made := true;
    raise exception 'zz_scratch_parse: parsed; rolled back';
  exception when others then
    if not made then
      msg := sqlerrm;
    end if;
  end;
  return msg;
end $f$;

revoke all on function public.zz_scratch_put(text, integer, text) from public, anon, authenticated;
revoke all on function public.zz_scratch_check(text[]) from public, anon, authenticated;
revoke all on function public.zz_scratch_parse(text) from public, anon, authenticated;
grant execute on function public.zz_scratch_put(text, integer, text) to service_role;
grant execute on function public.zz_scratch_check(text[]) to service_role;
grant execute on function public.zz_scratch_parse(text) to service_role;
notify pgrst, 'reload schema';
