-- Groups become lists, step 2 of 4: the expand (App/Tickets/lists-rename, ticket 02). The list names are added beside
-- the old ones; nothing is removed, renamed or revoked from what exists, so the live app (old names only) runs as before.
--
-- What it adds (decided 18 Dec, inventory in the ticket):
--   1. A list-named twin for each group-named public function the app calls: a thin wrapper over the old one (in the
--      old one's language where it returns void, so the answer is the same: '' from plpgsql, null from sql),
--      with list-named arguments and the old one's security definer, search_path, volatility and EXECUTE grants.
--      group_candidates and group_add_filtered get none (the app never calls them; 04 drops them).
--   2. Views lists, list_members, list_optouts over groups, group_members, group_optouts, with security_invoker, so a
--      caller reads exactly what the table lets them read. Columns as they'll be named after 04 (list_id). SELECT is
--      granted column by column as on the tables; members write to none of these tables, so the views take no writes.
--   3. The contacts filters accept 'list' as well as 'group' (my_contacts_table, business_contacts_table), patched in
--      place: only the f_group line changes; when both keys are sent, 'list' wins. Skipped when already there.
--   4. business_lists_setting() and business_lists_set(p_on), security invoker, for the settings switch the app now
--      reads and writes on profile_private.business_groups directly: the caller's own grants and the policy
--      "own private details" decide, exactly as for the direct read and write.
-- Not here (decided 18 Dec): the six functions with a p_group/p_groups argument and the group-named JSON keys in
-- functions that keep their names (04 recreates them; 03's app falls back), and stored values ('group',
-- 'group_invite'), which stay until 04. The wrappers carry no dependency on the old functions (string bodies), so 04
-- must give the list functions their full bodies before it drops the old ones.
-- Safe to run twice: every statement is create or replace, a grant, or the guarded patch.

-- 1. The list-named functions ------------------------------------------------------------------------------------
create or replace function public.list_save(p_id uuid, p_name text, p_business uuid default null) returns uuid
language sql volatile security definer set search_path = public as $fn$
  select public.group_save(p_id, p_name, p_business);
$fn$;

create or replace function public.list_drop(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public as $fn$
begin
  perform public.group_drop(p_id);
end $fn$;

create or replace function public.list_add(p_list uuid, p_ids uuid[]) returns integer
language sql volatile security definer set search_path = public as $fn$
  select public.group_add(p_list, p_ids);
$fn$;

create or replace function public.list_remove(p_list uuid, p_ids uuid[]) returns integer
language sql volatile security definer set search_path = public as $fn$
  select public.group_remove(p_list, p_ids);
$fn$;

create or replace function public.my_lists(p_business uuid default null) returns jsonb
language sql stable security definer set search_path = public as $fn$
  select public.my_groups(p_business);
$fn$;

create or replace function public.businesses_listing_me() returns jsonb
language sql stable security definer set search_path = public as $fn$
  select public.businesses_grouping_me();
$fn$;

create or replace function public.leave_business_lists(p_business uuid) returns void
language plpgsql volatile security definer set search_path = public as $fn$
begin
  perform public.leave_business_groups(p_business);
end $fn$;

create or replace function public.allow_business_lists(p_business uuid) returns void
language sql volatile security definer set search_path = public as $fn$
  select public.allow_business_groups(p_business);
$fn$;

create or replace function public.business_list_reach(p_list uuid) returns jsonb
language sql stable security definer set search_path = '' as $fn$
  select public.business_group_reach(p_list);
$fn$;

-- the same EXECUTE as the old ones: the owner and authenticated, never anon or PUBLIC
revoke all on function public.list_save(uuid, text, uuid), public.list_drop(uuid), public.list_add(uuid, uuid[]),
  public.list_remove(uuid, uuid[]), public.my_lists(uuid), public.businesses_listing_me(),
  public.leave_business_lists(uuid), public.allow_business_lists(uuid), public.business_list_reach(uuid)
  from public, anon, service_role;
grant execute on function public.list_save(uuid, text, uuid), public.list_drop(uuid), public.list_add(uuid, uuid[]),
  public.list_remove(uuid, uuid[]), public.my_lists(uuid), public.businesses_listing_me(),
  public.leave_business_lists(uuid), public.allow_business_lists(uuid), public.business_list_reach(uuid)
  to authenticated;

-- 2. The views ---------------------------------------------------------------------------------------------------
create or replace view public.lists with (security_invoker = true) as
  select id, owner, business_id, name, created_by, created_at, updated_at from public.groups;
create or replace view public.list_members with (security_invoker = true) as
  select group_id as list_id, profile_id, added_by, added_at, id, offline_id from public.group_members;   -- the table's column order
create or replace view public.list_optouts with (security_invoker = true) as
  select profile_id, business_id, created_at from public.group_optouts;

-- column by column, as on the tables (authenticated reads every column; nothing for anon)
grant select (id, owner, business_id, name, created_by, created_at, updated_at) on public.lists to authenticated;
grant select (list_id, profile_id, added_by, added_at, id, offline_id) on public.list_members to authenticated;
grant select (profile_id, business_id, created_at) on public.list_optouts to authenticated;

-- 3. The contacts filters take 'list' as well as 'group' ----------------------------------------------------------
do $patch$
declare d text; anchor text; fix text;
begin
  d := pg_get_functiondef('public.my_contacts_table(text, text, jsonb, text, text, integer, integer)'::regprocedure);
  anchor := 'f_group uuid := case when (p_filters ->> ''group'') ~* ''^[0-9a-f-]{36}$'' then (p_filters ->> ''group'')::uuid end;';
  fix := 'f_group uuid := case when coalesce(p_filters ->> ''list'', p_filters ->> ''group'') ~* ''^[0-9a-f-]{36}$'' then coalesce(p_filters ->> ''list'', p_filters ->> ''group'')::uuid end;';
  if position(fix in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'my_contacts_table: its group filter line was not found once'; end if;
    execute replace(d, anchor, fix);
  end if;

  d := pg_get_functiondef('public.business_contacts_table(uuid, text, jsonb, text, text, integer, integer)'::regprocedure);
  anchor := 'f_group uuid := case when (coalesce(p_filters, ''{}''::jsonb) ->> ''group'') ~* ''^[0-9a-f-]{36}$'' then (p_filters ->> ''group'')::uuid end;';
  fix := 'f_group uuid := case when coalesce(p_filters ->> ''list'', p_filters ->> ''group'') ~* ''^[0-9a-f-]{36}$'' then coalesce(p_filters ->> ''list'', p_filters ->> ''group'')::uuid end;';
  if position(fix in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'business_contacts_table: its group filter line was not found once'; end if;
    execute replace(d, anchor, fix);
  end if;
end $patch$;

-- 4. The settings switch: "Let businesses I'm linked to add me to their contacts and lists" ------------------------
-- What the app does today: no row, or a value that isn't false, means on.
create or replace function public.business_lists_setting() returns boolean
language sql stable security invoker set search_path = '' as $fn$
  select coalesce((select pp.business_groups from public.profile_private pp where pp.id = (select auth.uid())), true);
$fn$;

-- Updates the caller's own row, or makes it when there is none, as the app's direct update and insert do.
create or replace function public.business_lists_set(p_on boolean) returns void
language plpgsql volatile security invoker set search_path = '' as $fn$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not signed in' using errcode = '42501'; end if;
  if p_on is null then raise exception 'say on or off' using errcode = '22004'; end if;
  update public.profile_private set business_groups = p_on where id = uid;
  if not found then
    insert into public.profile_private (id, business_groups) values (uid, p_on);
  end if;
end $fn$;

revoke all on function public.business_lists_setting(), public.business_lists_set(boolean) from public, anon, service_role;
grant execute on function public.business_lists_setting(), public.business_lists_set(boolean) to authenticated;
