-- New-look 126 part 20a: the Stats download. Database only, one new function; no table, column, policy, grant or
-- existing function changes.
--
--   public.admin_stats_file(from, to, city): what the Stats file is made from, for the super admin only (the ability
--   export_all in private.admin_kind_can). The numbers are public.admin_stats' own answer for the same dates and city, so
--   the file and the page can't disagree and which events are named is decided in one place. It hands back only the parts
--   the file has, the events without their ids. Each download is one row in private.admin_audit ('stats_download', with
--   the dates and the city, null for every city), written here in the same call (private.admin_audit_add writes nothing,
--   and says nothing, when is_admin is false), so no row, no file. A refusal writes none.
-- Safe to run twice.
create or replace function public.admin_stats_file(p_from date, p_to date, p_city text default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare s jsonb;
begin
  if not private.admin_can('export_all') then raise exception 'super admin only'; end if;
  if p_from is null or p_to is null then raise exception 'both dates are needed'; end if;
  s := public.admin_stats(p_from, p_to, p_city);
  insert into private.admin_audit (actor, action, args)
  values ((select auth.uid()), 'stats_download',
    jsonb_build_object('from', p_from, 'to', p_to, 'city', nullif(btrim(coalesce(p_city, '')), '')));
  return jsonb_build_object('tiles', s -> 'tiles', 'after', s -> 'after', 'weeks', s -> 'weeks', 'shares', s -> 'shares',
    'events', coalesce((select jsonb_agg(e.v - 'id' order by e.n) from jsonb_array_elements(s -> 'events') with ordinality e(v, n)), '[]'::jsonb),
    'members_by_month', s -> 'members_by_month', 'help', s -> 'help', 'missed', s -> 'missed');
end $$;
revoke all on function public.admin_stats_file(date, date, text) from public, anon;
grant execute on function public.admin_stats_file(date, date, text) to authenticated;
