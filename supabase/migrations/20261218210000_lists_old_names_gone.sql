-- Groups become lists, step 4 of 4: the contract (App/Tickets/lists-rename, ticket 04). Every name and stored value
-- that still says "group" for lists takes its list name, and the old names leave the database. Nothing changes in who
-- can do what, what is returned (apart from the key names) or the error codes. The live app (main, from ticket 03)
-- calls only list names first, reads the list-named keys first and falls back to the old ones only when a list name
-- is missing, so it works before and after this file.
--
-- The final names are the plain substitution: group -> list, groups -> lists, grouping -> listing. Kept, not this
-- feature: wire_promos.dup_group_id (and its index) and SQL's own "group by".
--
-- In order, all in one transaction:
--   1. The three bridging views from the expand (lists, list_members, list_optouts) are dropped and their tables
--      renamed to the same names, so the app sees no gap; the two wire tables, the identity sequence, ten columns,
--      27 constraints, 18 indexes and two policies follow. Grants sit on the tables and columns, so they stay.
--   2. Stored values: business_contacts.how (and its default) 'group' -> 'list', wire_reach.via and
--      wire_issue_items.via 'group' -> 'list', board_members.joined_via 'group_invite' -> 'list_invite', with the
--      value checks; the table names in private.former_member_rules (account deletion reads them, so without this it
--      would stop clearing a member's list opt-outs); the field names in wire_audit; the activity names in activity
--      and its monthly roll-up (summed where both names hold a month, then this month and last recomputed).
--   3. Every function in public and private that still says group is rebuilt from its live definition with the plain
--      substitution (checked first against the words it may hold, so nothing unexpected is rewritten). A group-named
--      function becomes its list twin: the expand's list wrappers take over the full bodies. A function whose
--      argument is renamed (p_group, p_groups) is dropped and made again. Each new or remade function gets exactly the
--      EXECUTE grants of the one it replaces. The contacts tables read only the filter key 'list' (an old 'group'
--      key is ignored, never refused); wire_promo_save reads 'lists' and 'download_lists' under the same "p ? key"
--      guard, so a payload without them leaves a promo's lists alone.
--   4. The list_members policy and the offline check trigger move to the list helpers; the old functions are dropped.
--   5. A last check raises if any old name or stored value is left (so a database that differs from staging stops
--      here, with nothing changed).
-- Safe to run twice: every rename looks in the catalog first, the value updates only touch old values, a function
-- with no old word left is not rebuilt, and the drops say "if exists".
--
-- Not this file: the app's fallbacks to the old names (removed by ticket 04b, a sibling branch in the same pull
-- request batch); edge functions (none names a group).
--
-- baseline: drops function public.group_save
-- baseline: drops function public.group_drop
-- baseline: drops function public.group_add
-- baseline: drops function public.group_remove
-- baseline: drops function public.my_groups
-- baseline: drops function public.businesses_grouping_me
-- baseline: drops function public.leave_business_groups
-- baseline: drops function public.allow_business_groups
-- baseline: drops function public.business_group_reach
-- baseline: drops function public.group_add_filtered
-- baseline: drops function public.group_candidates
-- baseline: drops function private.can_edit_group
-- baseline: drops function private.group_pool
-- baseline: drops function private.group_members_offline_check
-- baseline: drops function private.group_filter
-- baseline: drops function private.group_filter_offline

-- 1. Tables, columns, constraints, indexes, policies -------------------------------------------------------------
do $rename$
declare x record;
begin
  -- the views go and the tables take their names (a view and a table can't share a name)
  for x in select * from (values ('groups', 'lists'), ('group_members', 'list_members'), ('group_optouts', 'list_optouts'),
                                 ('wire_promo_groups', 'wire_promo_lists'), ('wire_download_groups', 'wire_download_lists')) v(o, n) loop
    if to_regclass('public.' || x.o) is not null then
      if coalesce((select relkind from pg_class where oid = to_regclass('public.' || x.n)), 'x') = 'v' then
        execute format('drop view public.%I', x.n);
      end if;
      execute format('alter table public.%I rename to %I', x.o, x.n);
    end if;
  end loop;
  if to_regclass('public.group_members_id_seq') is not null then
    alter sequence public.group_members_id_seq rename to list_members_id_seq;
  end if;

  for x in select * from (values ('list_members', 'group_id'), ('wire_promo_lists', 'group_id'), ('wire_download_lists', 'group_id'),
                                 ('event_invites', 'group_id'), ('guest_invites', 'group_id'), ('wire_audience_addresses', 'group_id'),
                                 ('board_invites', 'via_group'), ('board_members', 'via_group'), ('business_contacts', 'via_group'),
                                 ('profile_private', 'business_groups')) v(t, c) loop
    if exists (select 1 from pg_attribute where attrelid = ('public.' || x.t)::regclass and attname = x.c and not attisdropped) then
      execute format('alter table public.%I rename column %I to %I', x.t, x.c, replace(x.c, 'group', 'list'));
    end if;
  end loop;

  -- constraints (a primary key's index goes with it)
  for x in select * from (values
      ('lists', 'groups_pkey'), ('lists', 'groups_check'), ('lists', 'groups_name_check'), ('lists', 'groups_owner_fkey'),
      ('lists', 'groups_business_id_fkey'), ('lists', 'groups_created_by_fkey'),
      ('list_members', 'group_members_pkey'), ('list_members', 'group_members_group_id_fkey'), ('list_members', 'group_members_profile_id_fkey'),
      ('list_members', 'group_members_offline_id_fkey'), ('list_members', 'group_members_added_by_fkey'), ('list_members', 'group_members_one_kind'),
      ('list_optouts', 'group_optouts_pkey'), ('list_optouts', 'group_optouts_profile_id_fkey'), ('list_optouts', 'group_optouts_business_id_fkey'),
      ('wire_promo_lists', 'wire_promo_groups_pkey'), ('wire_promo_lists', 'wire_promo_groups_group_id_fkey'), ('wire_promo_lists', 'wire_promo_groups_promo_id_fkey'),
      ('wire_download_lists', 'wire_download_groups_pkey'), ('wire_download_lists', 'wire_download_groups_group_id_fkey'),
      ('wire_download_lists', 'wire_download_groups_promo_id_fkey'),
      ('event_invites', 'event_invites_group_id_fkey'), ('guest_invites', 'guest_invites_group_id_fkey'),
      ('wire_audience_addresses', 'wire_audience_addresses_group_id_fkey'), ('board_invites', 'board_invites_via_group_fkey'),
      ('board_members', 'board_members_via_group_fkey'), ('business_contacts', 'business_contacts_via_group_fkey')) v(t, c) loop
    if exists (select 1 from pg_constraint where conrelid = ('public.' || x.t)::regclass and conname = x.c) then
      execute format('alter table public.%I rename constraint %I to %I', x.t, x.c, replace(x.c, 'group', 'list'));
    end if;
  end loop;

  -- indexes that aren't a constraint's
  for x in select * from (values ('groups_owner_idx'), ('groups_business_idx'), ('groups_created_by_idx'), ('group_members_group_idx'),
      ('group_members_member_key'), ('group_members_offline_key'), ('group_members_offline_idx'), ('group_members_profile_idx'),
      ('group_members_added_by_idx'), ('group_optouts_business_idx'), ('wire_promo_groups_group_idx'), ('wire_download_groups_group_idx'),
      ('board_invites_group_idx'), ('board_members_via_group_idx'), ('business_contacts_via_group_idx'), ('event_invites_group_idx'),
      ('guest_invites_group_idx'), ('wire_audience_addresses_group_idx')) v(i) loop
    if to_regclass('public.' || x.i) is not null then
      execute format('alter index public.%I rename to %I', x.i, replace(x.i, 'group', 'list'));
    end if;
  end loop;

  -- policies (the one on list_members is pointed at the list helper in part 4)
  for x in select * from (values ('lists', 'groups_read'), ('list_members', 'group_members_read'), ('list_optouts', 'group_optouts_read')) v(t, p) loop
    if exists (select 1 from pg_policy where polrelid = ('public.' || x.t)::regclass and polname = x.p) then
      execute format('alter policy %I on public.%I rename to %I', x.p, x.t, replace(x.p, 'group', 'list'));
    end if;
  end loop;
end $rename$;

-- 2. Stored values -------------------------------------------------------------------------------------------------
-- how a business contact arose
alter table public.business_contacts alter column how set default 'list';
alter table public.business_contacts drop constraint if exists business_contacts_how_check;
alter table public.business_contacts drop constraint if exists business_contacts_check;
update public.business_contacts set how = 'list' where how = 'group';
alter table public.business_contacts add constraint business_contacts_how_check check (how in ('list', 'guest', 'import'));
alter table public.business_contacts add constraint business_contacts_check check (
  case when member_id is not null then name is null and email is null and offline_id is null and how in ('list', 'import')
       else nullif(trim(name), '') is not null end);

-- how a promo reached someone (wire_issue_items.via has no check)
alter table public.wire_reach drop constraint if exists wire_reach_via_check;
update public.wire_reach set via = 'list' where via = 'group';
alter table public.wire_reach add constraint wire_reach_via_check
  check (via in ('business_follow', 'list', 'person_follow', 'filter', 'newcomer', 'everything'));
update public.wire_issue_items set via = 'list' where via = 'group';

-- how someone joined a board
alter table public.board_members drop constraint if exists board_members_joined_via_check;
update public.board_members set joined_via = 'list_invite' where joined_via = 'group_invite';
alter table public.board_members add constraint board_members_joined_via_check
  check (joined_via in ('created', 'request', 'invite', 'list_invite', 'admin'));

-- account deletion finds the tables by these names (and the reasons are the app's own words)
update private.former_member_rules set tbl = replace(tbl, 'group', 'list'), why = replace(why, 'group', 'list')
  where tbl ~ 'group' or why ~ 'group';

-- the wire's audit: an address's list, and the field names of an edit (a name sent twice is kept once)
update public.wire_audit set detail = (detail - 'group') || jsonb_build_object('list', detail -> 'group')
  where action = 'address_new' and detail ? 'group';
update public.wire_audit w set detail = jsonb_set(w.detail, '{fields}', (
    select coalesce(jsonb_agg(to_jsonb(k) order by o1), '[]'::jsonb)
    from (select k, min(o) as o1
          from jsonb_array_elements_text(w.detail -> 'fields') with ordinality e(f, o),
               lateral (select case f when 'groups' then 'lists' when 'download_groups' then 'download_lists' else f end as k) m
          group by k) s))
  where w.action = 'edit' and jsonb_typeof(w.detail -> 'fields') = 'array' and (w.detail -> 'fields') ?| array['groups', 'download_groups'];

-- activity names: the log, then the monthly roll-up (summed where a month has both names), then this month and last
-- recomputed from the renamed log
update public.activity a set kind = m.new
  from (values ('group_new', 'list_new'), ('group_rename', 'list_rename'), ('group_delete', 'list_delete'), ('group_remove', 'list_remove'),
               ('contacts_add_group', 'contacts_add_list'), ('biz_contacts_add_group', 'biz_contacts_add_list'),
               ('setting_business_groups_on', 'setting_business_lists_on'), ('setting_business_groups_off', 'setting_business_lists_off'),
               ('group_add', 'list_add'), ('groups_leave', 'lists_leave')) m(old, new)
  where a.kind = m.old;
update public.activity set target = 'list' where kind = 'board_invite' and target = 'group';
with m(old, new) as (values ('group_new', 'list_new'), ('group_rename', 'list_rename'), ('group_delete', 'list_delete'), ('group_remove', 'list_remove'),
               ('contacts_add_group', 'contacts_add_list'), ('biz_contacts_add_group', 'biz_contacts_add_list'),
               ('setting_business_groups_on', 'setting_business_lists_on'), ('setting_business_groups_off', 'setting_business_lists_off'),
               ('group_add', 'list_add'), ('groups_leave', 'lists_leave')),
gone as (delete from public.activity_monthly am using m where am.kind = m.old
         returning am.month, m.new as kind, am.events, am.members)
insert into public.activity_monthly as t (month, kind, events, members)
select month, kind, events, members from gone
on conflict (month, kind) do update set events = t.events + excluded.events, members = t.members + excluded.members;
do $rollup$
begin
  perform private.activity_rollup();
end $rollup$;

-- 3. Functions -----------------------------------------------------------------------------------------------------
-- These four go with no list twin: nothing calls the first two (the app never did), and only they call the helpers.
drop function if exists public.group_candidates(uuid, text, text, text, uuid, text[], text[], uuid, text, uuid, integer);
drop function if exists public.group_add_filtered(uuid, text, text, text, uuid, text[], text[]);
drop function if exists private.group_filter(uuid, text, text, text, uuid, text[], text[]);
drop function if exists private.group_filter_offline(uuid, text, text, text, uuid, text[], text[]);

do $fns$
declare
  -- every word with "group" in it that a function here may hold (after "group by" and dup_group_id are set aside);
  -- a function holding any other is not rewritten, and the migration stops
  allowed constant text[] := array[
    '''download_groups''', '''group_id''', '''group_invite''', '''group''', '''groups''', '''via_group''', 'groups''',
    'a.group_id', 'business_groups', 'c.via_group', 'dg.group_id', 'f_group', 'gm.group_id', 'group', 'group_id',
    'group_members', 'groups', 'i.group_id', 'i.via_group', 'new.group_id', 'p_group', 'p_groups', 'pg.group_id',
    'pp.business_groups', 'private.can_edit_group', 'private.group_members_offline_check', 'private.group_pool',
    'public.allow_business_groups', 'public.business_group_reach', 'public.businesses_grouping_me', 'public.group_add',
    'public.group_drop', 'public.group_members', 'public.group_optouts', 'public.group_remove', 'public.group_save',
    'public.groups', 'public.leave_business_groups', 'public.my_groups', 'public.wire_download_groups',
    'public.wire_promo_groups', 'v_groups', 'via_group'];
  -- the expand's list-named wrappers: each is replaced by its group function's body, never rewritten itself
  wrappers constant text[] := array['list_save', 'list_drop', 'list_add', 'list_remove', 'my_lists', 'businesses_listing_me',
    'leave_business_lists', 'allow_business_lists', 'business_list_reach'];
  -- the filter both contacts tables read: the list key only from now on
  both_keys constant text := 'coalesce(p_filters ->> ''list'', p_filters ->> ''group'')';
  todo oid[]; f oid; p record; d text; nd text; bad text; v_new regprocedure; v_target regprocedure;
  v_acl aclitem[]; a record;
begin
  -- group-named functions first (private helpers before the public ones that call them), so the wrappers are
  -- replaced before anything reaches them
  select coalesce(array_agg(p0.oid order by (p0.proname ~ 'group') desc, n.nspname = 'public', p0.proname, p0.oid), '{}') into todo
  from pg_proc p0 join pg_namespace n on n.oid = p0.pronamespace
  where n.nspname in ('public', 'private') and p0.prokind = 'f'
    and regexp_replace(regexp_replace(pg_get_functiondef(p0.oid), 'group\s+by', '', 'gi'), 'dup_group_id', '', 'g') ~* 'group';

  foreach f in array todo loop
    select p0.oid, n.nspname, p0.proname, p0.proowner, p0.proargnames, oidvectortypes(p0.proargtypes) as types,
           coalesce(p0.proacl, acldefault('f', p0.proowner)) as acl
      into p from pg_proc p0 join pg_namespace n on n.oid = p0.pronamespace where p0.oid = f;
    d := pg_get_functiondef(f);
    if position(chr(1) in d) > 0 or position(chr(2) in d) > 0 then
      raise exception 'lists_old_names_gone: %.% holds a control character this needs', p.nspname, p.proname;
    end if;
    -- set aside what stays, then the words left must all be known ones
    nd := replace(regexp_replace(d, 'group(\s+by)', chr(1) || '\1', 'g'), 'dup_group_id', chr(2));
    if nd !~* 'group' then continue; end if;   -- already rewritten (a wrapper replaced earlier in this loop)
    if p.proname = any (wrappers) then
      raise exception 'lists_old_names_gone: %.% still calls its group function, which is not there to take its body from', p.nspname, p.proname;
    end if;
    select string_agg(distinct w[1], ', ') into bad
      from regexp_matches(nd, '([A-Za-z_0-9.'']*[Gg][Rr][Oo][Uu][Pp][A-Za-z_0-9'']*)', 'g') w where not (w[1] = any (allowed));
    if bad is not null then
      raise exception 'lists_old_names_gone: %.% holds words this file does not know: %', p.nspname, p.proname, bad;
    end if;
    if position('''group''' in nd) > 0 and p.proname in ('my_contacts_table', 'business_contacts_table') then
      if (length(nd) - length(replace(nd, both_keys, ''))) / length(both_keys) <> 2 then
        raise exception 'lists_old_names_gone: %.% does not read its list filter as the expand left it', p.nspname, p.proname;
      end if;
      nd := replace(nd, both_keys, '(p_filters ->> ''list'')');
    end if;
    nd := replace(replace(replace(nd, 'group', 'list'), chr(1), 'group'), chr(2), 'dup_group_id');

    -- where it goes: its list name with the same argument types
    v_target := to_regprocedure(format('%I.%I(%s)', p.nspname, replace(p.proname, 'group', 'list'), p.types));
    if v_target is not null and (select array_to_string(proargnames, ',') from pg_proc where oid = v_target)
                                 is distinct from replace(array_to_string(p.proargnames, ','), 'group', 'list') then
      if v_target <> f then
        raise exception 'lists_old_names_gone: % is there with other argument names', v_target;
      end if;
      execute format('drop function %s', f::regprocedure);   -- an argument is renamed: made again below
    end if;
    execute nd;
    v_new := to_regprocedure(format('%I.%I(%s)', p.nspname, replace(p.proname, 'group', 'list'), p.types));
    if v_new is null or (select proowner from pg_proc where oid = v_new) <> p.proowner then
      raise exception 'lists_old_names_gone: % was not made as it was (name or owner)', p.proname;
    end if;
    -- exactly the EXECUTE grants the old one had
    for a in select * from aclexplode((select coalesce(proacl, acldefault('f', proowner)) from pg_proc where oid = v_new))
             where grantee <> p.proowner loop
      execute format('revoke all on function %s from %s', v_new, case when a.grantee = 0 then 'public' else a.grantee::regrole::text end);
    end loop;
    for a in select * from aclexplode(p.acl) where grantee <> p.proowner loop
      execute format('grant %s on function %s to %s%s', a.privilege_type, v_new,
                     case when a.grantee = 0 then 'public' else a.grantee::regrole::text end,
                     case when a.is_grantable then ' with grant option' else '' end);
    end loop;
  end loop;
end $fns$;

-- 4. The policy and trigger move to the list helpers; then the old functions go ------------------------------------
alter policy list_members_read on public.list_members using ((select private.can_edit_list(list_members.list_id)));
drop trigger if exists group_members_offline_check on public.list_members;
drop trigger if exists list_members_offline_check on public.list_members;
create trigger list_members_offline_check before insert or update of list_id, offline_id on public.list_members
  for each row execute function private.list_members_offline_check();

drop function if exists public.group_save(uuid, text, uuid);
drop function if exists public.group_drop(uuid);
drop function if exists public.group_add(uuid, uuid[]);
drop function if exists public.group_remove(uuid, uuid[]);
drop function if exists public.my_groups(uuid);
drop function if exists public.businesses_grouping_me();
drop function if exists public.leave_business_groups(uuid);
drop function if exists public.allow_business_groups(uuid);
drop function if exists public.business_group_reach(uuid);
drop function if exists private.can_edit_group(uuid);
drop function if exists private.group_pool(uuid);
drop function if exists private.group_members_offline_check();

-- 5. Nothing old is left (the same list the rolled-back test reads) -------------------------------------------------
do $left$
declare left_over text;
begin
  select string_agg(w, '; ' order by w) into left_over from (
    -- relations, sequences, indexes, types
    select 'relation ' || n.nspname || '.' || c.relname as w from pg_class c join pg_namespace n on n.oid = c.relnamespace
      where n.nspname in ('public', 'private') and c.relname ~* 'group'
    union all select 'type ' || n.nspname || '.' || t.typname from pg_type t join pg_namespace n on n.oid = t.typnamespace
      where n.nspname in ('public', 'private') and t.typname ~* 'group'
    -- columns (not an index's own column labels: Postgres keeps those as made and shows the table's names)
    union all select 'column ' || c.relname || '.' || a.attname from pg_attribute a join pg_class c on c.oid = a.attrelid
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname in ('public', 'private') and c.relkind <> 'i' and a.attnum > 0 and not a.attisdropped and a.attname ~* 'group'
        and not (c.relname = 'wire_promos' and a.attname = 'dup_group_id')
    -- constraints, indexes, defaults
    union all select 'constraint ' || c.conname from pg_constraint c join pg_namespace n on n.oid = c.connamespace
      where n.nspname in ('public', 'private')
        and (c.conname ~* 'group' or regexp_replace(pg_get_constraintdef(c.oid), 'dup_group_id', '', 'g') ~* 'group')
    union all select 'index ' || i.indexname from pg_indexes i
      where i.schemaname in ('public', 'private') and regexp_replace(i.indexdef, 'dup_group_id', '', 'g') ~* 'group'
    union all select 'default ' || c.relname || '.' || a.attname from pg_attrdef d join pg_class c on c.oid = d.adrelid
      join pg_namespace n on n.oid = c.relnamespace join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
      where n.nspname in ('public', 'private') and pg_get_expr(d.adbin, d.adrelid) ~* 'group'
    -- policies, triggers
    union all select 'policy ' || p.tablename || '.' || p.policyname from pg_policies p
      where p.schemaname in ('public', 'private') and (p.policyname ~* 'group' or coalesce(p.qual, '') ~* 'group' or coalesce(p.with_check, '') ~* 'group')
    union all select 'trigger ' || t.tgname from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
      where not t.tgisinternal and n.nspname in ('public', 'private') and (t.tgname ~* 'group' or pg_get_triggerdef(t.oid) ~* 'group')
    -- functions: names, argument names, bodies
    union all select 'function ' || n.nspname || '.' || p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname in ('public', 'private') and p.prokind in ('f', 'p')
        and (p.proname ~* 'group' or coalesce(array_to_string(p.proargnames, ','), '') ~* 'group'
             or regexp_replace(regexp_replace(pg_get_functiondef(p.oid), 'group\s+by', '', 'gi'), 'dup_group_id', '', 'g') ~* 'group')
    -- comments
    union all select 'comment on ' || d.classoid::regclass::text || ' ' || d.objoid from pg_description d
      where d.description ~* 'group' and (
        exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where d.classoid = 'pg_class'::regclass and c.oid = d.objoid and n.nspname in ('public', 'private'))
        or exists (select 1 from pg_proc c join pg_namespace n on n.oid = c.pronamespace where d.classoid = 'pg_proc'::regclass and c.oid = d.objoid and n.nspname in ('public', 'private'))
        or exists (select 1 from pg_constraint c join pg_namespace n on n.oid = c.connamespace where d.classoid = 'pg_constraint'::regclass and c.oid = d.objoid and n.nspname in ('public', 'private')))
    -- stored values
    union all select 'value business_contacts.how' where exists (select 1 from public.business_contacts where how = 'group')
    union all select 'value wire_reach.via' where exists (select 1 from public.wire_reach where via = 'group')
    union all select 'value wire_issue_items.via' where exists (select 1 from public.wire_issue_items where via = 'group')
    union all select 'value board_members.joined_via' where exists (select 1 from public.board_members where joined_via = 'group_invite')
    union all select 'value former_member_rules' where exists (select 1 from private.former_member_rules where tbl ~* 'group' or why ~* 'group')
    union all select 'value wire_audit' where exists (select 1 from public.wire_audit where (action = 'address_new' and detail ? 'group')
      or (action = 'edit' and jsonb_typeof(detail -> 'fields') = 'array' and (detail -> 'fields') ?| array['groups', 'download_groups']))
    union all select 'value activity' where exists (select 1 from public.activity where kind in ('group_new', 'group_rename', 'group_delete',
      'group_remove', 'contacts_add_group', 'biz_contacts_add_group', 'setting_business_groups_on', 'setting_business_groups_off', 'group_add',
      'groups_leave') or (kind = 'board_invite' and target = 'group'))
    union all select 'value activity_monthly' where exists (select 1 from public.activity_monthly where kind in ('group_new', 'group_rename',
      'group_delete', 'group_remove', 'contacts_add_group', 'biz_contacts_add_group', 'setting_business_groups_on', 'setting_business_groups_off',
      'group_add', 'groups_leave'))
  ) s;
  if left_over is not null then
    raise exception 'lists_old_names_gone: old names left: %', left_over;
  end if;
end $left$;
