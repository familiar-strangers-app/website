-- Checks for 20261219120000_lists_old_names_gone.sql (lists-rename ticket 04, the contract): lists work end to end under
-- the list names alone, as real members (made with pg_temp.test_member) call them, with the argument names the app
-- sends; every record still says who was brought in through which list, by whom and when; no old name or stored old
-- value is left anywhere in the database; the grants are what they were; account deletion still clears a member's
-- list opt-outs and list rows; and the migration run a second time changes nothing and raises nothing.
-- Old values stored before the migration (the before section: activity and its monthly roll-up, wire_audit, wire_reach,
-- wire_issue_items, board_members, business_contacts) read their list names after it, with nothing else in those rows
-- moved (section G). It holds on a database that already has the migration: nothing here calls an old name, the old
-- values can't be stored there so section G is skipped, and the second run is counted only where it really runs here.
-- People: Ann (a personal list, and a business, Zz04 Records, she runs), Bea (connected to Ann, follows the
-- business), Cal (connected to Ann, on no list), Dee (deleted at the end), Sam (a stranger to all of them).
-- The result line carries counts and check names only.
-- declare: u_ann uuid; u_bea uuid; u_cal uuid; u_dee uuid; u_sam uuid; v_biz uuid; v_oc uuid; l1 uuid; lb uuid; ld uuid; ev uuid; bd uuid; inv uuid; pr uuid; ad uuid; j jsonb; r text; n int; q record; left_over text; v_seen text; v_again text; v_con oid; s_seeded boolean; s_ann uuid; s_bea uuid; s_biz uuid; s_vis uuid; s_list uuid; s_bd uuid; s_pr uuid;

-- before:
  -- Old-named rows for the migration's rewrite of stored values to find (people: Sia runs Zz04s Shop, Tom is on its
  -- list). Only where the old values can still be stored: once the migration is in, they can't, and G is skipped.
  s_seeded := to_regclass('public.groups') is not null and not exists (select 1 from public.activity_monthly where month = '1999-01-01');
  if s_seeded then
    perform set_config('request.jwt.claims', '{}', true);
    s_ann := pg_temp.test_member('zz04s.sia', 'Sia', 'Zz04s', p_business => 'Zz04s Shop');
    s_bea := pg_temp.test_member('zz04s.tom', 'Tom', 'Zz04s');
    select id into s_biz from public.businesses where created_by = s_ann;
    execute 'insert into public.groups (business_id, name, created_by) values ($1, $2, $3) returning id' into s_list using s_biz, 'Zz04s regulars', s_ann;
    -- the activity log: every old kind, and a board invite aimed at a list
    s_vis := gen_random_uuid();
    insert into public.visits (id, profile_id) values (s_vis, s_ann);
    insert into public.activity (visit_id, profile_id, kind, target, at)
    select s_vis, case when o % 2 = 0 then s_bea else s_ann end, k, case when k = 'board_invite' then 'group' else 'zz04s' end,
           now() - make_interval(mins => o::int)
    from unnest(array['group_new', 'group_rename', 'group_delete', 'group_remove', 'contacts_add_group', 'biz_contacts_add_group',
                      'setting_business_groups_on', 'setting_business_groups_off', 'group_add', 'groups_leave', 'board_invite',
                      'group_add']) with ordinality u(k, o);
    create temp table zz04s_act as select id, visit_id, profile_id, kind, target, page, at from public.activity where visit_id = s_vis;
    -- the monthly roll-up, in a month the roll-up no longer recomputes: one name only old, one held under both names
    insert into public.activity_monthly (month, kind, events, members)
    values ('1999-01-01', 'group_new', 5, 2), ('1999-01-01', 'group_add', 7, 3), ('1999-01-01', 'list_add', 4, 1), ('1999-01-01', 'visit', 9, 6);
    -- the wire: a promo reached Tom through the list, in his weekly issue; its audit names the old key and fields
    insert into public.wire_promos (business_id, state, title, came_in_as, created_by, published_at, published_by)
    values (s_biz, 'published', 'Zz04s promo', 'builder', s_ann, now(), s_ann) returning id into s_pr;
    insert into public.wire_reach (promo_id, profile_id, via, via_ref, shown_in, first_shown_at)
    values (s_pr, s_bea, 'group', s_list, 'issue', '2026-12-10 09:00+00');
    insert into public.wire_issue_items (profile_id, week, promo_id, position, via) values (s_bea, '2026-12-07', s_pr, 3, 'group');
    insert into public.wire_audit (at, actor, action, target_kind, target_id, detail)
    values ('2026-12-09 08:00+00', s_ann, 'edit', 'promo', s_pr, jsonb_build_object('fields', jsonb_build_array('title', 'groups', 'download_groups', 'lists'), 'zz04s', 1)),
           ('2026-12-09 08:01+00', s_ann, 'address_new', 'business', s_biz, jsonb_build_object('group', s_list, 'zz04s', 2)),
           ('2026-12-09 08:02+00', s_ann, 'edit', 'promo', s_pr, jsonb_build_object('fields', jsonb_build_array('title'), 'zz04s', 3));
    -- a board Tom joined through the list, and his business contact row from it
    insert into public.boards (slug, name, created_by) values ('zz04s-board', 'Zz04s board', s_ann) returning id into s_bd;
    execute 'insert into public.board_members (board_id, profile_id, role, joined_at, joined_via, brought_by, via_group)
             values ($1, $2, $3, $4, $5, $6, $7)' using s_bd, s_bea, 'member', '2026-12-11 10:00+00'::timestamptz, 'group_invite', s_ann, s_list;
    execute 'insert into public.business_contacts (business_id, member_id, how, added_by, added_at, via_group)
             values ($1, $2, $3, $4, $5, $6)' using s_biz, s_bea, 'group', s_ann, '2026-12-12 10:00+00'::timestamptz, s_list;
  end if;
-- end before

  -- Helpers (temporary, gone with the block). zz04_as runs one query as a member and gives its answer as text, or
  -- 'ERR <sqlstate> <message>'; the role and claims are reset after. zz04_left lists every old name or stored old
  -- value left in the database (the same list the migration's last step reads).
  execute $q$
create or replace function pg_temp.zz04_as(who uuid, q text) returns text language plpgsql as $h$
declare r text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
  begin
    execute q into r;
    r := coalesce(r, '<null>');
  exception when others then
    r := 'ERR ' || sqlstate || ' ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '{}', true);
  return r;
end $h$;
create or replace function pg_temp.zz04_left() returns text language sql as $h$
  select string_agg(w, '; ' order by w) from (
    select 'relation ' || n.nspname || '.' || c.relname as w from pg_class c join pg_namespace n on n.oid = c.relnamespace
      where n.nspname in ('public', 'private') and c.relname ~* 'group'
    union all select 'type ' || n.nspname || '.' || t.typname from pg_type t join pg_namespace n on n.oid = t.typnamespace
      where n.nspname in ('public', 'private') and t.typname ~* 'group'
    union all select 'column ' || c.relname || '.' || a.attname from pg_attribute a join pg_class c on c.oid = a.attrelid
      join pg_namespace n on n.oid = c.relnamespace
      where n.nspname in ('public', 'private') and c.relkind <> 'i' and a.attnum > 0 and not a.attisdropped and a.attname ~* 'group'
        and not (c.relname = 'wire_promos' and a.attname = 'dup_group_id')
    union all select 'constraint ' || c.conname from pg_constraint c join pg_namespace n on n.oid = c.connamespace
      where n.nspname in ('public', 'private')
        and (c.conname ~* 'group' or regexp_replace(pg_get_constraintdef(c.oid), 'dup_group_id', '', 'g') ~* 'group')
    union all select 'index ' || i.indexname from pg_indexes i
      where i.schemaname in ('public', 'private') and regexp_replace(i.indexdef, 'dup_group_id', '', 'g') ~* 'group'
    union all select 'default ' || c.relname || '.' || a.attname from pg_attrdef d join pg_class c on c.oid = d.adrelid
      join pg_namespace n on n.oid = c.relnamespace join pg_attribute a on a.attrelid = d.adrelid and a.attnum = d.adnum
      where n.nspname in ('public', 'private') and pg_get_expr(d.adbin, d.adrelid) ~* 'group'
    union all select 'policy ' || p.tablename || '.' || p.policyname from pg_policies p
      where p.schemaname in ('public', 'private') and (p.policyname ~* 'group' or coalesce(p.qual, '') ~* 'group' or coalesce(p.with_check, '') ~* 'group')
    union all select 'trigger ' || t.tgname from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
      where not t.tgisinternal and n.nspname in ('public', 'private') and (t.tgname ~* 'group' or pg_get_triggerdef(t.oid) ~* 'group')
    union all select 'function ' || n.nspname || '.' || p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
      where n.nspname in ('public', 'private') and p.prokind in ('f', 'p')
        and (p.proname ~* 'group' or coalesce(array_to_string(p.proargnames, ','), '') ~* 'group'
             or regexp_replace(regexp_replace(pg_get_functiondef(p.oid), 'group\s+by', '', 'gi'), 'dup_group_id', '', 'g') ~* 'group')
    union all select 'comment on ' || d.classoid::regclass::text || ' ' || d.objoid from pg_description d
      where d.description ~* 'group' and (
        exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace where d.classoid = 'pg_class'::regclass and c.oid = d.objoid and n.nspname in ('public', 'private'))
        or exists (select 1 from pg_proc c join pg_namespace n on n.oid = c.pronamespace where d.classoid = 'pg_proc'::regclass and c.oid = d.objoid and n.nspname in ('public', 'private'))
        or exists (select 1 from pg_constraint c join pg_namespace n on n.oid = c.connamespace where d.classoid = 'pg_constraint'::regclass and c.oid = d.objoid and n.nspname in ('public', 'private')))
    union all select 'value business_contacts.how' where exists (select 1 from public.business_contacts where how = 'group')
    union all select 'value wire_reach.via' where exists (select 1 from public.wire_reach where via = 'group')
    union all select 'value wire_issue_items.via' where exists (select 1 from public.wire_issue_items where via = 'group')
    union all select 'value board_members.joined_via' where exists (select 1 from public.board_members where joined_via = 'group_invite')
    union all select 'value former_member_rules' where exists (select 1 from private.former_member_rules where tbl ~* 'group' or why ~* 'group')
    -- the wire's audit: an edit from the live app between the apply and its next release names both keys (accepted,
    -- decided 19 Dec); one naming only the old key is from before the apply and should have been rewritten
    union all select 'value wire_audit' where exists (select 1 from public.wire_audit where (action = 'address_new' and detail ? 'group')
      or (action = 'edit' and jsonb_typeof(detail -> 'fields') = 'array'
          and (((detail -> 'fields') ? 'groups' and not (detail -> 'fields') ? 'lists')
               or ((detail -> 'fields') ? 'download_groups' and not (detail -> 'fields') ? 'download_lists'))))
    union all select 'value activity' where exists (select 1 from public.activity where kind in ('group_new', 'group_rename', 'group_delete',
      'group_remove', 'contacts_add_group', 'biz_contacts_add_group', 'setting_business_groups_on', 'setting_business_groups_off', 'group_add',
      'groups_leave') or (kind = 'board_invite' and target = 'group'))
    union all select 'value activity_monthly' where exists (select 1 from public.activity_monthly where kind in ('group_new', 'group_rename',
      'group_delete', 'group_remove', 'contacts_add_group', 'biz_contacts_add_group', 'setting_business_groups_on', 'setting_business_groups_off',
      'group_add', 'groups_leave'))
  ) s;
$h$;
$q$;

  -- C. No old name or stored old value is left (written first: the point of the ticket)
  begin
    left_over := pg_temp.zz04_left();
    if left_over is null then ok := ok + 1; else problems := problems || ('C old names left: ' || left_over); end if;
    -- the two kept on purpose are still there (the check above isn't blind to them by accident)
    if exists (select 1 from pg_attribute where attrelid = 'public.wire_promos'::regclass and attname = 'dup_group_id' and not attisdropped)
       and to_regclass('public.wire_promos_dup_idx') is not null
    then ok := ok + 1; else problems := problems || 'C dup_group_id or its index went'::text; end if;
    -- the tables are tables now, under the list names, and the old functions are gone
    if (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'
          and relname in ('lists', 'list_members', 'list_optouts', 'wire_promo_lists', 'wire_download_lists')) = 5
       and to_regclass('public.list_members_id_seq') is not null
       and not exists (select 1 from pg_proc where pronamespace in ('public'::regnamespace, 'private'::regnamespace) and proname ~ 'group')
    then ok := ok + 1; else problems := problems || 'C the list tables or the old functions'::text; end if;
  exception when others then problems := problems || ('C stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- C. The functions the app calls have exactly the argument names it sends (main, from ticket 03)
  begin
    for q in select * from (values
        ('public.list_save(uuid,text,uuid)', 'p_id,p_name,p_business'), ('public.list_drop(uuid)', 'p_id'),
        ('public.list_add(uuid,uuid[])', 'p_list,p_ids'), ('public.list_remove(uuid,uuid[])', 'p_list,p_ids'),
        ('public.my_lists(uuid)', 'p_business'), ('public.businesses_listing_me()', ''),
        ('public.leave_business_lists(uuid)', 'p_business'), ('public.allow_business_lists(uuid)', 'p_business'),
        ('public.business_list_reach(uuid)', 'p_list'), ('public.business_lists_setting()', ''), ('public.business_lists_set(boolean)', 'p_on'),
        ('public.invite_people_to_event(uuid,uuid,uuid[],text)', 'p_event,p_list,p_ids,p_message'),
        ('public.invite_to_event(uuid,uuid,uuid[],text)', 'p_event,p_list,p_ids,p_message'),
        ('public.board_invite_people(uuid,uuid[],uuid,boolean)', 'p_board,p_ids,p_list,p_as_moderator'),
        ('public.board_invite(uuid,uuid[],uuid,boolean)', 'p_board,p_ids,p_list,p_as_moderator'),
        ('public.business_audience_address_new(uuid,uuid,boolean)', 'p_business,p_list,p_limited'),
        ('public.wire_audience_count(uuid,boolean,uuid[])', 'p_business,p_followers,p_lists')) v(f, a) loop
      if to_regprocedure(q.f) is null then problems := problems || ('C missing ' || q.f);
      elsif coalesce((select array_to_string(proargnames, ',') from pg_proc where oid = to_regprocedure(q.f)), '') <> q.a then
        problems := problems || ('C argument names of ' || q.f);
      else ok := ok + 1; end if;
    end loop;
  exception when others then problems := problems || ('C arguments stopped: ' || sqlstate); end;

  -- D. Grants: what the old ones had (read on staging before the change, 19 Dec): the public functions for
  -- authenticated, the private helpers as before, never anon or PUBLIC; the tables and columns as they were, and none of
  -- TRUNCATE, REFERENCES, TRIGGER or MAINTAIN for anon or authenticated
  begin
    for q in select * from (values
        ('public.list_save(uuid,text,uuid)', true), ('public.list_drop(uuid)', true), ('public.list_add(uuid,uuid[])', true),
        ('public.list_remove(uuid,uuid[])', true), ('public.my_lists(uuid)', true), ('public.businesses_listing_me()', true),
        ('public.leave_business_lists(uuid)', true), ('public.allow_business_lists(uuid)', true), ('public.business_list_reach(uuid)', true),
        ('public.invite_people_to_event(uuid,uuid,uuid[],text)', true), ('public.invite_to_event(uuid,uuid,uuid[],text)', true),
        ('public.board_invite_people(uuid,uuid[],uuid,boolean)', true), ('public.board_invite(uuid,uuid[],uuid,boolean)', true),
        ('public.business_audience_address_new(uuid,uuid,boolean)', true), ('public.wire_audience_count(uuid,boolean,uuid[])', true),
        ('public.business_contacts_table(uuid,text,jsonb,text,text,integer,integer)', true), ('public.wire_promo_save(uuid,jsonb)', true),
        ('private.can_edit_list(uuid)', true), ('private.list_pool(uuid)', true),
        ('private.list_members_offline_check()', false), ('private.business_contacts_record(uuid,uuid,uuid[],uuid[])', false),
        ('private.wire_route(uuid,uuid)', false), ('private.make_former_member(uuid)', false)) v(f, auth) loop
      if (select array_agg(x collate "C" order by x collate "C") from (select a.grantee::regrole::text || ':' || a.privilege_type as x
            from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a where p.oid = to_regprocedure(q.f)) s)
         is distinct from (case when q.auth then array['authenticated:EXECUTE', 'postgres:EXECUTE'] else array['postgres:EXECUTE'] end)
      then problems := problems || ('D grants on ' || q.f); else ok := ok + 1; end if;
    end loop;
    -- the tables: owner and service_role only, table-wide; authenticated reads the three list tables column by column
    if (select count(*) from pg_class c where c.oid in ('public.lists'::regclass, 'public.list_members'::regclass, 'public.list_optouts'::regclass,
          'public.wire_promo_lists'::regclass, 'public.wire_download_lists'::regclass)
          and (select array_agg(x collate "C" order by x collate "C") from (select a.grantee::regrole::text || ':' || a.privilege_type as x from aclexplode(c.relacl) a) s)
              = (select array_agg(x collate "C" order by x collate "C") from unnest(array['postgres:INSERT', 'postgres:SELECT', 'postgres:UPDATE', 'postgres:DELETE',
                   'postgres:TRUNCATE', 'postgres:REFERENCES', 'postgres:TRIGGER', 'postgres:MAINTAIN', 'service_role:TRUNCATE',
                   'service_role:REFERENCES', 'service_role:TRIGGER', 'service_role:MAINTAIN']) x)) = 5
    then ok := ok + 1; else problems := problems || 'D table grants on the list tables'::text; end if;
    if (select string_agg(c.relname || '.' || a.attname, ',' order by c.relname collate "C", a.attnum) from pg_attribute a join pg_class c on c.oid = a.attrelid
        where c.oid in ('public.lists'::regclass, 'public.list_members'::regclass, 'public.list_optouts'::regclass) and a.attnum > 0 and not a.attisdropped
          and a.attacl is not distinct from array['authenticated=r/postgres']::aclitem[])
       = 'list_members.list_id,list_members.profile_id,list_members.added_by,list_members.added_at,list_members.id,list_members.offline_id,'
         'list_optouts.profile_id,list_optouts.business_id,list_optouts.created_at,'
         'lists.id,lists.owner,lists.business_id,lists.name,lists.created_by,lists.created_at,lists.updated_at'
       and (select count(*) from pg_attribute a where a.attrelid in ('public.lists'::regclass, 'public.list_members'::regclass, 'public.list_optouts'::regclass)
            and a.attnum > 0 and not a.attisdropped) = 16
       and not exists (select 1 from pg_attribute a where a.attrelid in ('public.wire_promo_lists'::regclass, 'public.wire_download_lists'::regclass) and a.attacl is not null)
    then ok := ok + 1; else problems := problems || 'D column grants on the list tables'::text; end if;
    if (select attacl from pg_attribute where attrelid = 'public.profile_private'::regclass and attname = 'business_lists') = array['authenticated=arw/postgres']::aclitem[]
       and not exists (select 1 from pg_attribute a where a.attname in ('list_id', 'via_list') and a.attacl is not null
                       and a.attrelid in ('public.event_invites'::regclass, 'public.guest_invites'::regclass, 'public.wire_audience_addresses'::regclass,
                                          'public.board_invites'::regclass, 'public.board_members'::regclass, 'public.business_contacts'::regclass))
    then ok := ok + 1; else problems := problems || 'D grants on the renamed columns'::text; end if;
    if not exists (select 1 from pg_class c, aclexplode(c.relacl) a
                   where c.oid in ('public.lists'::regclass, 'public.list_members'::regclass, 'public.list_optouts'::regclass, 'public.wire_promo_lists'::regclass,
                                   'public.wire_download_lists'::regclass, 'public.list_members_id_seq'::regclass)
                     and a.grantee in ('anon'::regrole, 'authenticated'::regrole))
       and not has_any_column_privilege('anon', 'public.lists', 'select') and not has_any_column_privilege('anon', 'public.list_members', 'select')
       and not has_any_column_privilege('anon', 'public.list_optouts', 'select')
    then ok := ok + 1; else problems := problems || 'D anon or authenticated hold a table-wide right on a list table'::text; end if;
  exception when others then problems := problems || ('D stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- G. The old values stored before the migration read their list names; who, when, which list and the counts stay
  if not s_seeded then
    skipped := skipped || 'G stored old values (they cannot be stored on a database that has the migration)'::text;
  else
    begin
      if (select count(*) from public.activity where visit_id = s_vis) = 12
         and not exists (select 1 from pg_temp.zz04s_act o left join public.activity a on a.id = o.id
                         where a.id is null or a.visit_id <> o.visit_id or a.profile_id <> o.profile_id or a.at <> o.at
                            or a.page is distinct from o.page
                            or a.kind <> case o.kind when 'group_new' then 'list_new' when 'group_rename' then 'list_rename'
                                          when 'group_delete' then 'list_delete' when 'group_remove' then 'list_remove'
                                          when 'contacts_add_group' then 'contacts_add_list' when 'biz_contacts_add_group' then 'biz_contacts_add_list'
                                          when 'setting_business_groups_on' then 'setting_business_lists_on'
                                          when 'setting_business_groups_off' then 'setting_business_lists_off'
                                          when 'group_add' then 'list_add' when 'groups_leave' then 'lists_leave' else o.kind end
                            or a.target is distinct from (case when o.target = 'group' then 'list' else o.target end))
      then ok := ok + 1;
      else problems := problems || ('G activity: ' || coalesce((select string_agg(kind || '/' || coalesce(target, '-'), ',' order by id) from public.activity where visit_id = s_vis), 'none'));
      end if;
      if (select string_agg(kind || '=' || events || '/' || members, ',' order by kind collate "C") from public.activity_monthly where month = '1999-01-01')
         = 'list_add=11/4,list_new=5/2,visit=9/6'
      then ok := ok + 1;
      else problems := problems || ('G monthly: ' || coalesce((select string_agg(kind || '=' || events || '/' || members, ',' order by kind collate "C")
                                                               from public.activity_monthly where month = '1999-01-01'), 'none'));
      end if;
      if (select jsonb_agg(detail order by at) from public.wire_audit where actor = s_ann and at between '2026-12-09 08:00+00' and '2026-12-09 08:02+00')
         = jsonb_build_array(jsonb_build_object('fields', jsonb_build_array('title', 'lists', 'download_lists'), 'zz04s', 1),
                             jsonb_build_object('list', s_list, 'zz04s', 2),
                             jsonb_build_object('fields', jsonb_build_array('title'), 'zz04s', 3))
         and (select count(*) from public.wire_audit where actor = s_ann) = 3
      then ok := ok + 1;
      else problems := problems || ('G wire_audit: ' || coalesce((select jsonb_agg(detail order by at)::text from public.wire_audit where actor = s_ann), 'none'));
      end if;
      if (select via || '/' || (via_ref = s_list) || '/' || shown_in || '/' || (first_shown_at = '2026-12-10 09:00+00') from public.wire_reach where promo_id = s_pr and profile_id = s_bea)
         = 'list/true/issue/true' and (select count(*) from public.wire_reach where promo_id = s_pr) = 1
      then ok := ok + 1; else problems := problems || 'G wire_reach'::text; end if;
      if (select via || '/' || position || '/' || week from public.wire_issue_items where promo_id = s_pr and profile_id = s_bea) = 'list/3/2026-12-07'
         and (select count(*) from public.wire_issue_items where promo_id = s_pr) = 1
      then ok := ok + 1; else problems := problems || 'G wire_issue_items'::text; end if;
      execute 'select joined_via || ''/'' || (via_list = $3) || ''/'' || (brought_by = $4) || ''/'' || (joined_at = ''2026-12-11 10:00+00'') || ''/'' || role
               from public.board_members where board_id = $1 and profile_id = $2' into r using s_bd, s_bea, s_list, s_ann;
      if r = 'list_invite/true/true/true/member' and (select count(*) from public.board_members where board_id = s_bd) = 1
      then ok := ok + 1; else problems := problems || ('G board_members: ' || coalesce(r, 'none')); end if;
      execute 'select how || ''/'' || (via_list = $3) || ''/'' || (added_by = $4) || ''/'' || (added_at = ''2026-12-12 10:00+00'') || ''/'' || (removed_at is null)
               from public.business_contacts where business_id = $1 and member_id = $2' into r using s_biz, s_bea, s_list, s_ann;
      if r = 'list/true/true/true/true' and (select count(*) from public.business_contacts where business_id = s_biz) = 1
      then ok := ok + 1; else problems := problems || ('G business_contacts: ' || coalesce(r, 'none')); end if;
    exception when others then problems := problems || ('G stopped: ' || sqlstate || ' ' || sqlerrm); end;
  end if;

  -- The people
  u_ann := pg_temp.test_member('zz04.ann', 'Ann', 'Zz04', p_business => 'Zz04 Records');
  u_bea := pg_temp.test_member('zz04.bea', 'Bea', 'Zz04');
  u_cal := pg_temp.test_member('zz04.cal', 'Cal', 'Zz04');
  u_dee := pg_temp.test_member('zz04.dee', 'Dee', 'Zz04', p_work_email => true);
  u_sam := pg_temp.test_member('zz04.sam', 'Sam', 'Zz04');
  select id into v_biz from public.businesses where created_by = u_ann;
  insert into public.connections (requester, addressee, status, source, accepted_at)
  values (u_ann, u_bea, 'accepted', 'app', now()), (u_cal, u_ann, 'accepted', 'app', now()), (u_dee, u_ann, 'accepted', 'app', now());
  insert into public.business_follows (business_id, profile_id) values (v_biz, u_bea), (v_biz, u_dee) on conflict do nothing;
  insert into public.offline_contacts (owner, name, email) values (u_ann, 'Olga Zz04', 'zz04.olga@example.test') returning id into v_oc;

  -- A. Make, rename, fill, take out: a personal list
  begin
    l1 := pg_temp.zz04_as(u_ann, format('select public.list_save(p_id => null, p_name => %L, p_business => null)', 'Zz04 crew'))::uuid;
    r := pg_temp.zz04_as(u_ann, format('select public.list_save(p_id => %L, p_name => %L, p_business => null)', l1, 'Zz04 crew two'));
    if r = l1::text and (select name from public.lists where id = l1) = 'Zz04 crew two' and (select owner from public.lists where id = l1) = u_ann
    then ok := ok + 1; else problems := problems || ('A make and rename: ' || r); end if;
    r := pg_temp.zz04_as(u_ann, format('select public.list_add(p_list => %L, p_ids => %L)', l1, array[u_bea, u_cal, v_oc]));
    v_seen := pg_temp.zz04_as(u_ann, format('select public.list_remove(p_list => %L, p_ids => %L)', l1, array[u_cal]));
    n := (select count(*) from public.list_members where list_id = l1);
    if r = '3' and v_seen = '1' and n = 2
       and exists (select 1 from public.list_members where list_id = l1 and profile_id = u_bea and added_by = u_ann and added_at > now() - interval '1 minute')
    then ok := ok + 1;
    else problems := problems || format('A fill: add %s, remove %s, left %s, rows %s', r, v_seen, n,
                                        (select string_agg(coalesce(profile_id::text, 'off') || '/' || coalesce(added_by::text, '-'), ',') from public.list_members where list_id = l1));
    end if;
    -- nobody else can touch it, or read it
    if pg_temp.zz04_as(u_sam, format('select public.list_add(p_list => %L, p_ids => %L)', l1, array[u_sam])) like 'ERR%'
       and pg_temp.zz04_as(u_sam, format('select count(*) from public.list_members where list_id = %L', l1)) = '0'
       and pg_temp.zz04_as(u_sam, format('select count(*) from public.lists where id = %L', l1)) = '0'
       and pg_temp.zz04_as(u_ann, format('select count(*) from public.list_members where list_id = %L', l1)) = '2'
    then ok := ok + 1; else problems := problems || 'A someone else reached the list'::text; end if;
    -- the Lists view: my_lists, with the count; members never write the tables
    j := pg_temp.zz04_as(u_ann, 'select public.my_lists(p_business => null)')::jsonb;
    if (select (x ->> 'count')::int from jsonb_array_elements(j) x where x ->> 'id' = l1::text) = 2
       and pg_temp.zz04_as(u_ann, format('insert into public.lists (owner, name, created_by) values (%L, %L, %L) returning id', u_ann, 'x', u_ann)) like 'ERR 42501%'
    then ok := ok + 1; else problems := problems || 'A my_lists, or a direct write'::text; end if;
  exception when others then problems := problems || ('A personal stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- A/B. Invite the list to an event: Bea in the app, Olga by email; each record says through which list, by whom, when
  begin
    insert into public.events (host_id, title, starts_at, timezone, venue, city) values (u_ann, 'Zz04 night', now() + interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima')
      returning id into ev;
    j := pg_temp.zz04_as(u_ann, format('select public.invite_people_to_event(p_event => %L, p_list => %L, p_ids => null, p_message => %L)', ev, l1, 'Come along'))::jsonb;
    if (j ->> 'invited')::int = 1 and (j ->> 'guests')::int = 1
       and exists (select 1 from public.event_invites where event_id = ev and profile_id = u_bea and invited_by = u_ann and list_id = l1 and created_at > now() - interval '1 minute')
       and exists (select 1 from public.guest_invites where event_id = ev and offline_id = v_oc and invited_by = u_ann and list_id = l1)
    then ok := ok + 1; else problems := problems || ('B event invite through the list: ' || coalesce(j::text, 'null')); end if;
    if pg_temp.zz04_as(u_ann, format('select public.invite_to_event(p_event => %L, p_list => %L, p_ids => null, p_message => null)', ev, l1)) = '0'
    then ok := ok + 1; else problems := problems || 'B invite_to_event again'::text; end if;
    j := pg_temp.zz04_as(u_ann, 'select public.my_lists(p_business => null)')::jsonb;
    if (select x ->> 'last_invited' from jsonb_array_elements(j) x where x ->> 'id' = l1::text) is not null
    then ok := ok + 1; else problems := problems || 'B my_lists last_invited'::text; end if;
  exception when others then problems := problems || ('B event stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- A/B. Invite the list to a board; Bea says yes and joins through the list
  begin
    insert into public.boards (slug, name, created_by) values ('zz04-' || substr(md5(random()::text), 1, 8), 'Zz04 board', u_ann) returning id into bd;
    insert into public.board_members (board_id, profile_id, role, joined_via) values (bd, u_ann, 'moderator', 'created');
    j := pg_temp.zz04_as(u_ann, format('select public.board_invite_people(p_board => %L, p_ids => null, p_list => %L, p_as_moderator => false)', bd, l1))::jsonb;
    select id into inv from public.board_invites where board_id = bd and profile_id = u_bea and invited_by = u_ann and via_list = l1;
    if (j ->> 'invited')::int = 1 and inv is not null
       and pg_temp.zz04_as(u_ann, format('select public.board_invite(p_board => %L, p_ids => null, p_list => %L, p_as_moderator => false)', bd, l1)) = '0'
    then ok := ok + 1; else problems := problems || ('B board invite through the list: ' || coalesce(j::text, 'null')); end if;
    r := pg_temp.zz04_as(u_bea, format('select public.board_invite_answer(p_invite => %L, p_accept => true)', inv));
    if r = bd::text and exists (select 1 from public.board_members where board_id = bd and profile_id = u_bea
                                 and joined_via = 'list_invite' and via_list = l1 and brought_by = u_ann and joined_at > now() - interval '1 minute')
    then ok := ok + 1; else problems := problems || ('B joined the board through the list: ' || r); end if;
  exception when others then problems := problems || ('B board stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- A/B. A business list: Bea goes in and becomes a business contact through it
  begin
    lb := pg_temp.zz04_as(u_ann, format('select public.list_save(p_id => null, p_name => %L, p_business => %L)', 'Zz04 door', v_biz))::uuid;
    r := pg_temp.zz04_as(u_ann, format('select public.list_add(p_list => %L, p_ids => %L)', lb, array[u_bea, u_dee]));
    if r = '2' and exists (select 1 from public.business_contacts where business_id = v_biz and member_id = u_bea and how = 'list' and via_list = lb
                           and added_by = u_ann and added_at > now() - interval '1 minute' and removed_at is null)
    then ok := ok + 1; else problems := problems || ('B business contact through the list: ' || r); end if;
    j := pg_temp.zz04_as(u_ann, format('select public.business_list_reach(p_list => %L)', lb))::jsonb;
    if (j ->> 'members')::int = 2 and j ? 'reachable' and j -> 'skipped' ? 'stopped' then ok := ok + 1; else problems := problems || ('A reach ' || coalesce(j::text, 'null')); end if;
    -- the business contacts table: the list on the row, as a facet, as the link; the filter takes 'list' and
    -- ignores an old 'group' key sent beside it (the live app sends both until its next release)
    j := pg_temp.zz04_as(u_ann, format('select public.business_contacts_table(%L, null, %L, %L, %L, 50, 0)', v_biz,
           jsonb_build_object('list', lb, 'group', gen_random_uuid()), 'name', 'asc'))::jsonb;
    if (j ->> 'total')::int = 2
       and (select x -> 'lists' from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = u_bea::text) = jsonb_build_array(jsonb_build_object('id', lb, 'name', 'Zz04 door'))
       and (select l -> 'via_list' ->> 'id' = lb::text and l ->> 'how' = 'list' from jsonb_array_elements(j -> 'rows') x, jsonb_array_elements(x -> 'links') l
            where x ->> 'id' = u_bea::text and l ->> 'type' = 'added')
       and j -> 'facets' -> 'lists' @> jsonb_build_array(jsonb_build_object('id', lb))
       and not (j ? 'groups') and not (j -> 'facets' ? 'groups')
    then ok := ok + 1; else problems := problems || ('A business contacts table: ' || left(coalesce(j::text, 'null'), 300)); end if;
    -- my contacts: the same with the personal list
    j := pg_temp.zz04_as(u_ann, format('select public.my_contacts_table(%L, null, %L, %L, %L, 50, 0)', 'all',
           jsonb_build_object('list', l1, 'group', gen_random_uuid()), 'name', 'asc'))::jsonb;
    if (j ->> 'total')::int = 2
       and (select x -> 'lists' -> 0 ->> 'id' from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = u_bea::text) = l1::text
       and j -> 'facets' -> 'lists' @> jsonb_build_array(jsonb_build_object('id', l1))
    then ok := ok + 1; else problems := problems || ('A my contacts table: ' || left(coalesce(j::text, 'null'), 300)); end if;
    j := pg_temp.zz04_as(u_bea, 'select public.businesses_listing_me()')::jsonb;
    if j @> jsonb_build_array(jsonb_build_object('id', v_biz))
    then ok := ok + 1; else problems := problems || ('A businesses listing me: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('A business list stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- A/B. Pick the list for a limited promo and its downloads (the old keys sent beside are ignored); count the
  -- audience; an audience address; Bea opens the promo through the list
  begin
    pr := pg_temp.zz04_as(u_ann, format('select public.wire_promo_new(p_business => %L)', v_biz))::uuid;
    r := pg_temp.zz04_as(u_ann, format('select public.wire_promo_save(%L, %L)', pr,
           jsonb_build_object('audience', 'limited', 'lists', jsonb_build_array(lb), 'download_lists', jsonb_build_array(lb),
                              'groups', '[]'::jsonb, 'download_groups', '[]'::jsonb)));
    if r not like 'ERR%' and exists (select 1 from public.wire_promo_lists where promo_id = pr and list_id = lb)
       and exists (select 1 from public.wire_download_lists where promo_id = pr and list_id = lb)
    then ok := ok + 1; else problems := problems || ('B promo lists saved: ' || r); end if;
    -- a payload without the list keys leaves the promo's lists alone
    r := pg_temp.zz04_as(u_ann, format('select public.wire_promo_save(%L, %L)', pr, jsonb_build_object('title', 'Zz04 promo', 'groups', '[]'::jsonb)));
    j := pg_temp.zz04_as(u_ann, format('select public.wire_promo_edit(%L)', pr))::jsonb;
    if exists (select 1 from public.wire_promo_lists where promo_id = pr and list_id = lb)
       and j -> 'lists' = jsonb_build_array(lb) and j -> 'download_lists' = jsonb_build_array(lb)
       and j -> 'business' -> 'lists' @> jsonb_build_array(jsonb_build_object('id', lb))
       and not (j ? 'groups') and not (j ? 'download_groups')
    then ok := ok + 1; else problems := problems || ('B promo edit: ' || left(coalesce(j::text, r), 300)); end if;
    r := pg_temp.zz04_as(u_ann, format('select public.wire_promo_save(%L, %L)', pr, jsonb_build_object('lists', jsonb_build_array(gen_random_uuid()))));
    if r like 'ERR%not one of this business''s lists%' then ok := ok + 1; else problems := problems || ('B promo refuses another list: ' || r); end if;
    j := pg_temp.zz04_as(u_ann, format('select public.wire_audience_count(p_business => %L, p_followers => false, p_lists => %L)', v_biz, array[lb]))::jsonb;
    if (j -> 'lists' ->> lb::text)::int = 2 and not (j ? 'groups') then ok := ok + 1; else problems := problems || ('A audience count: ' || coalesce(j::text, 'null')); end if;
    j := pg_temp.zz04_as(u_ann, format('select public.business_audience_address_new(p_business => %L, p_list => %L, p_limited => true)', v_biz, lb))::jsonb;
    ad := (j ->> 'id')::uuid;
    if exists (select 1 from public.wire_audience_addresses where id = ad and list_id = lb)
       and exists (select 1 from public.wire_audit where action = 'address_new' and target_id = v_biz and detail ->> 'list' = lb::text and not detail ? 'group')
       and (select x ->> 'list' = 'Zz04 door' and x ->> 'list_id' = lb::text from jsonb_array_elements(pg_temp.zz04_as(u_ann, format('select public.business_wire_settings(%L)', v_biz))::jsonb -> 'addresses') x
            where x ->> 'id' = ad::text)
    then ok := ok + 1; else problems := problems || ('B audience address: ' || coalesce(j::text, 'null')); end if;
    -- published (by hand, the publishing rules aren't this test's), then Bea opens it: reached through the list
    update public.wire_promos set state = 'published', published_at = now() where id = pr;
    if (select via = 'list' and via_ref = lb from private.wire_route(pr, u_bea)) and (select via from private.wire_route(pr, u_cal)) is null
    then ok := ok + 1; else problems := problems || 'B the promo''s route'::text; end if;
    r := pg_temp.zz04_as(u_bea, format('select public.wire_promo(%L)', pr));
    j := pg_temp.zz04_as(u_ann, format('select public.wire_promo_stats(%L)', pr))::jsonb;
    if exists (select 1 from public.wire_reach where promo_id = pr and profile_id = u_bea and via = 'list' and via_ref = lb)
       and exists (select 1 from jsonb_array_elements(j -> 'routes') x where x ->> 'via' = 'list')
    then ok := ok + 1; else problems := problems || ('B reached through the list: ' || left(r, 200) || ' / ' || left(coalesce(j::text, 'null'), 200)); end if;
  exception when others then problems := problems || ('B promo stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- A. Bea leaves the business's lists, then allows them again; the settings switch
  begin
    r := pg_temp.zz04_as(u_bea, format('select public.leave_business_lists(p_business => %L)::text', v_biz));
    if r not like 'ERR%' and exists (select 1 from public.list_optouts where profile_id = u_bea and business_id = v_biz)
       and not exists (select 1 from public.list_members where list_id = lb and profile_id = u_bea)
       and pg_temp.zz04_as(u_bea, 'select count(*) from public.list_optouts') = '1'
       and pg_temp.zz04_as(u_ann, format('select public.list_add(p_list => %L, p_ids => %L)', lb, array[u_bea])) = '0'
    then ok := ok + 1; else problems := problems || ('A leave: ' || r); end if;
    r := pg_temp.zz04_as(u_bea, format('select public.allow_business_lists(p_business => %L)::text', v_biz));
    if r not like 'ERR%' and not exists (select 1 from public.list_optouts where profile_id = u_bea and business_id = v_biz)
    then ok := ok + 1; else problems := problems || ('A allow again: ' || r); end if;
    r := pg_temp.zz04_as(u_cal, 'select public.business_lists_set(p_on => false)::text');
    if pg_temp.zz04_as(u_cal, 'select public.business_lists_setting()::text') = 'false'
       and (select business_lists from public.profile_private where id = u_cal) = false
    then ok := ok + 1; else problems := problems || ('A the switch: ' || r); end if;
  exception when others then problems := problems || ('A leave stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- E. Account deletion clears Dee's list opt-outs and her own list's people (rules read by table name)
  begin
    ld := pg_temp.zz04_as(u_dee, format('select public.list_save(p_id => null, p_name => %L, p_business => null)', 'Zz04 Dee crew'))::uuid;
    perform pg_temp.zz04_as(u_dee, format('select public.list_add(p_list => %L, p_ids => %L)', ld, array[u_ann]));
    perform pg_temp.zz04_as(u_dee, format('select public.leave_business_lists(p_business => %L)::text', v_biz));
    if (select count(*) from public.list_optouts where profile_id = u_dee) = 1 and (select count(*) from public.list_members where list_id = ld) = 1
       and (select array_agg(tbl || '.' || col || ':' || action order by tbl collate "C", col collate "C") from private.former_member_rules where tbl in ('public.lists', 'public.list_members', 'public.list_optouts'))
           = array['public.list_members.added_by:keep', 'public.list_members.profile_id:keep', 'public.list_optouts.profile_id:delete',
                   'public.lists.created_by:keep', 'public.lists.owner:special']
    then ok := ok + 1; else problems := problems || 'E setup, or the deletion rules for the list tables'::text; end if;
    perform public.prepare_account_delete(u_dee);
    delete from auth.users where id = u_dee;
    if not exists (select 1 from public.list_optouts where profile_id = u_dee)
       and not exists (select 1 from public.list_members where list_id = ld)
       and exists (select 1 from public.lists where id = ld and name !~* 'dee')
    then ok := ok + 1; else problems := problems || 'E deleting an account left list opt-outs or list rows'::text; end if;
  exception when others then problems := problems || ('E stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- A. Delete the list: the records stay, no longer pointing at it
  begin
    r := pg_temp.zz04_as(u_ann, format('select public.list_drop(p_id => %L)::text', l1));
    if r not like 'ERR%' and not exists (select 1 from public.lists where id = l1)
       and exists (select 1 from public.event_invites where event_id = ev and profile_id = u_bea and invited_by = u_ann and list_id is null)
       and exists (select 1 from public.board_members where board_id = bd and profile_id = u_bea and joined_via = 'list_invite')
    then ok := ok + 1; else problems := problems || ('A delete: ' || r); end if;
    if pg_temp.zz04_as(u_sam, format('select public.list_drop(p_id => %L)::text', lb)) like 'ERR%' and exists (select 1 from public.lists where id = lb)
    then ok := ok + 1; else problems := problems || 'A a stranger deleted a business list'::text; end if;
  exception when others then problems := problems || ('A delete stopped: ' || sqlstate || ' ' || sqlerrm); end;

  -- F. The migration a second time changes nothing and raises nothing. Counted only where it really runs again here
  -- (build.py, where a value check is made again with a new oid); elsewhere (the suite) the marker below is empty.
  begin
    v_con := (select oid from pg_constraint where conname = 'business_contacts_how_check' and conrelid = 'public.business_contacts'::regclass);
    v_seen := (select md5(string_agg(k, '|' order by k)) from (
        select 'f:' || p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') as k from pg_proc p
          where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prokind = 'f'
        union all select 'c:' || conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
        union all select 'r:' || c.relname || c.relkind::text || coalesce(c.relacl::text, '') from pg_class c where c.relnamespace = 'public'::regnamespace
        union all select 'a:' || attrelid::regclass::text || attname || coalesce(attacl::text, '') from pg_attribute
          where attrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') and attnum > 0 and not attisdropped
        union all select 'p:' || tablename || policyname || coalesce(qual, '') from pg_policies where schemaname = 'public'
        union all select 't:' || pg_get_triggerdef(oid) from pg_trigger where not tgisinternal and tgrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace)
        union all select 'v:' || how || count(*) from public.business_contacts group by how
        union all select 'v:' || joined_via || count(*) from public.board_members group by joined_via
        union all select 'v:' || tbl || col || action || why from private.former_member_rules) s);
  exception when others then problems := problems || ('F before again stopped: ' || sqlstate); end;
  begin
-- migration again
    v_again := (select md5(string_agg(k, '|' order by k)) from (
        select 'f:' || p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') as k from pg_proc p
          where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace) and p.prokind = 'f'
        union all select 'c:' || conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
        union all select 'r:' || c.relname || c.relkind::text || coalesce(c.relacl::text, '') from pg_class c where c.relnamespace = 'public'::regnamespace
        union all select 'a:' || attrelid::regclass::text || attname || coalesce(attacl::text, '') from pg_attribute
          where attrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') and attnum > 0 and not attisdropped
        union all select 'p:' || tablename || policyname || coalesce(qual, '') from pg_policies where schemaname = 'public'
        union all select 't:' || pg_get_triggerdef(oid) from pg_trigger where not tgisinternal and tgrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace)
        union all select 'v:' || how || count(*) from public.business_contacts group by how
        union all select 'v:' || joined_via || count(*) from public.board_members group by joined_via
        union all select 'v:' || tbl || col || action || why from private.former_member_rules) s);
    if v_con is not distinct from (select oid from pg_constraint where conname = 'business_contacts_how_check' and conrelid = 'public.business_contacts'::regclass) then
      skipped := skipped || 'F second run (not run in this block)'::text;
    elsif v_again is distinct from v_seen then problems := problems || 'F a second run changed something'::text;
    elsif pg_temp.zz04_left() is not null then problems := problems || 'F old names after a second run'::text;
    else ok := ok + 1; end if;
  exception when others then problems := problems || ('F the second run raised: ' || sqlstate || ' ' || sqlerrm); end;
