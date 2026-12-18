-- Checks for 20261218055719_lists_names_added.sql (lists-rename ticket 02, the expand): every list-named function answers as its
-- group-named one on the same data, for a personal list owner, a business admin, a team member, a member with no
-- rights and a stranger, refusals included; the views give each caller what the tables give them and take no writes;
-- the contacts filters give the same people for 'list' as for 'group'; grants match, read from the catalog; nothing
-- else the live app runs on changed; the settings functions do what the app's direct read and write do; and the
-- migration run a second time changes nothing.
-- After 04 (old names gone) each comparison adds to skipped, never to ok, and nothing raises: a comparison checks
-- the old name in the catalog first, and everything the test needs either way (setup, reads of the rows) goes through
-- names that exist both now and after 04 (the list functions, lists, list_members, list_optouts, the settings
-- functions) or picks the column that exists. There is no '-- before:' section on purpose: with one, the suite would
-- put the migration in front of the checks, and after 04 the migration can't run again (its wrappers call the old
-- functions). So E reads "changed by this block" from the catalog (a pg_proc row written in this transaction).
-- The result line carries counts and check names only.
-- declare: u_o uuid; u_a uuid; u_t uuid; u_n uuid; u_p1 uuid; u_p2 uuid; u_p3 uuid; u_m0 uuid; u_m1 uuid; v_biz uuid; v_oc uuid; g1 uuid; l1 uuid; gb uuid; lb uuid; r1 text; r2 text; who text; q record; v_n int; old_left boolean; v_col text; v_b boolean; v_xid bigint; v_again text; v_list_save regprocedure;

  -- Helpers (temporary, gone with the block). zzl2_as runs one query as a member (or 'anon', claims cleared first) and
  -- gives its answer as text, or 'ERR <sqlstate> <message>' with group/list made alike (a refusal for want of a grant
  -- is 'ERR 42501' alone, since its message names the object). zzl2_cmp compares an old call with its new one as the
  -- same caller and records ok, skip (the old name is gone) or a problem in zzl2_res.
  execute $q$
create or replace function pg_temp.zzl2_as(who text, q text) returns text language plpgsql as $h$
declare r text; st text;
begin
  if who = 'anon' then
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    execute 'set local role anon';
  else
    perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated')::text, true);
    execute 'set local role authenticated';
  end if;
  begin
    execute q into r;
    r := coalesce(r, '<null>');
  exception when others then
    st := sqlstate;
    r := case when st = '42501' and sqlerrm like 'permission denied%' then 'ERR 42501'
              else 'ERR ' || st || ' ' || regexp_replace(sqlerrm, 'group|list', 'G', 'g') end;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '{}', true);
  return r;
end $h$;
create temp table if not exists zzl2_res (name text, verdict text);
create or replace function pg_temp.zzl2_cmp(name text, who text, q_old text, q_new text, old_sig text) returns text language plpgsql as $h$
declare a text; b text; v text;
begin
  if (case when old_sig = 'views' then coalesce((select relkind from pg_class where oid = to_regclass('public.lists')), 'x') <> 'v'
           else to_regprocedure(old_sig) is null end) then
    v := 'skip';
    perform pg_temp.zzl2_as(who, q_new);   -- the new name still does its part, so later checks see the same data
  else
    a := pg_temp.zzl2_as(who, q_old);
    b := pg_temp.zzl2_as(who, q_new);
    v := case when a = b then 'ok' else 'differ' end;
  end if;
  insert into zzl2_res values (name, v);
  return v;
end $h$;
$q$;

  -- the expand stage: the old functions are there and the list names are views over the old tables
  old_left := to_regprocedure('public.group_save(uuid,text,uuid)') is not null
              and coalesce((select relkind from pg_class where oid = to_regclass('public.lists')), 'x') = 'v';
  -- the settings column, whichever name it has (business_groups now, business_lists after 04)
  v_col := case when exists (select 1 from pg_attribute where attrelid = 'public.profile_private'::regclass and attname = 'business_groups' and not attisdropped)
                then 'business_groups' else 'business_lists' end;
  v_xid := txid_current() % 4294967296;   -- this transaction's id: a catalog row with an xmin from here on was written by this block

  -- The people: a personal list owner, a business admin, a team member, one with no rights, three to put on lists
  u_o := pg_temp.test_member('zzl2.o');
  u_a := pg_temp.test_member('zzl2.a', p_business => 'Zzl2 Records');
  u_t := pg_temp.test_member('zzl2.t');
  u_n := pg_temp.test_member('zzl2.n');
  u_p1 := pg_temp.test_member('zzl2.p1');
  u_p2 := pg_temp.test_member('zzl2.p2');
  u_p3 := pg_temp.test_member('zzl2.p3');
  select id into v_biz from public.businesses where created_by = u_a;
  insert into public.business_members (business_id, profile_id, role) values (v_biz, u_t, 'team') on conflict do nothing;
  insert into public.connections (requester, addressee, status, source, accepted_at)
  values (u_o, u_p1, 'accepted', 'app', now()), (u_p2, u_o, 'accepted', 'app', now());
  insert into public.business_follows (business_id, profile_id) values (v_biz, u_p1), (v_biz, u_p2);
  insert into public.offline_contacts (owner, name) values (u_o, 'Zzl2 Olga') returning id into v_oc;

  -- A. Making lists: the same row through each name
  begin
    if old_left then
      g1 := pg_temp.zzl2_as(u_o::text, format('select public.group_save(null, %L, null)', 'Zzl2 crew'))::uuid;
      gb := pg_temp.zzl2_as(u_a::text, format('select public.group_save(null, %L, %L)', 'Zzl2 door', v_biz))::uuid;
    else
      g1 := pg_temp.zzl2_as(u_o::text, format('select public.list_save(null, %L, null)', 'Zzl2 crew'))::uuid;
      gb := pg_temp.zzl2_as(u_a::text, format('select public.list_save(null, %L, %L)', 'Zzl2 door', v_biz))::uuid;
    end if;
    l1 := pg_temp.zzl2_as(u_o::text, format('select public.list_save(null, %L, null)', 'Zzl2 crew'))::uuid;
    lb := pg_temp.zzl2_as(u_a::text, format('select public.list_save(null, %L, %L)', 'Zzl2 door', v_biz))::uuid;
    if not old_left then skipped := skipped || 'A save new'::text;
    elsif (select row(owner, business_id, name, created_by)::text from public.lists where id = g1)
          = (select row(owner, business_id, name, created_by)::text from public.lists where id = l1)
      and (select row(owner, business_id, name, created_by)::text from public.lists where id = gb)
          = (select row(owner, business_id, name, created_by)::text from public.lists where id = lb)
      and (select owner from public.lists where id = l1) = u_o and (select business_id from public.lists where id = lb) = v_biz
    then ok := ok + 1; else problems := problems || 'A save new'::text; end if;
  exception when others then problems := problems || ('A save new stopped: ' || sqlstate); end;

  -- A. Writes through each name on like data, then the rows compared
  begin
    -- personal: Pia's connection and Olga (your own contact) go in; a stranger and a business follower don't
    perform pg_temp.zzl2_cmp('A add personal', u_o::text,
      format('select public.group_add(%L, %L)', g1, array[u_p1, v_oc, u_n, u_p3]),
      format('select public.list_add(%L, %L)', l1, array[u_p1, v_oc, u_n, u_p3]), 'public.group_add(uuid,uuid[])');
    -- business: the admin adds a follower and someone not linked; the team member adds the other follower, then
    -- takes them out again
    perform pg_temp.zzl2_cmp('A add business admin', u_a::text,
      format('select public.group_add(%L, %L)', gb, array[u_p1, u_p3]),
      format('select public.list_add(%L, %L)', lb, array[u_p1, u_p3]), 'public.group_add(uuid,uuid[])');
    perform pg_temp.zzl2_cmp('A add business team', u_t::text,
      format('select public.group_add(%L, %L)', gb, array[u_p2]),
      format('select public.list_add(%L, %L)', lb, array[u_p2]), 'public.group_add(uuid,uuid[])');
    perform pg_temp.zzl2_cmp('A remove team', u_t::text,
      format('select public.group_remove(%L, %L)', gb, array[u_p2]),
      format('select public.list_remove(%L, %L)', lb, array[u_p2]), 'public.group_remove(uuid,uuid[])');
    if not old_left then skipped := skipped || 'A members after writes'::text;
    elsif (select string_agg(coalesce(profile_id::text, 'o:' || offline_id::text) || '/' || added_by, ',' order by profile_id, offline_id) from public.list_members where list_id = g1)
          = (select string_agg(coalesce(profile_id::text, 'o:' || offline_id::text) || '/' || added_by, ',' order by profile_id, offline_id) from public.list_members where list_id = l1)
      and (select string_agg(profile_id::text, ',' order by profile_id) from public.list_members where list_id = gb)
          = (select string_agg(profile_id::text, ',' order by profile_id) from public.list_members where list_id = lb)
      and (select count(*) from public.list_members where list_id = l1) = 2
      and (select count(*) from public.list_members where list_id = lb) = 1
      -- everyone put on a business list through either name is a business contact (recorded once, by whichever came first)
      and not exists (select 1 from public.list_members gm where gm.list_id in (gb, lb) and not exists (select 1 from public.business_contacts c
                      where c.business_id = v_biz and c.member_id = gm.profile_id and c.removed_at is null and c.how in ('group', 'list')))
    then ok := ok + 1; else problems := problems || 'A members after writes'::text; end if;
    -- renaming
    perform pg_temp.zzl2_cmp('A rename', u_o::text,
      format('select (select name from public.lists where id = public.group_save(%L, %L, null))', g1, 'Zzl2 crew two'),
      format('select (select name from public.lists where id = public.list_save(%L, %L, null))', l1, 'Zzl2 crew two'), 'public.group_save(uuid,text,uuid)');
  exception when others then problems := problems || ('A writes stopped: ' || sqlstate); end;

  -- A. Refusals: the member with no rights, the team member on a personal list, and a stranger, through each name
  begin
    foreach who in array array[u_n::text, u_t::text, 'anon'] loop
      perform pg_temp.zzl2_cmp('A refused save', who, format('select public.group_save(%L, %L, null)', g1, 'x'), format('select public.list_save(%L, %L, null)', l1, 'x'), 'public.group_save(uuid,text,uuid)');
      if who <> u_t::text then perform pg_temp.zzl2_cmp('A refused save business', who, format('select public.group_save(null, %L, %L)', 'x', v_biz), format('select public.list_save(null, %L, %L)', 'x', v_biz), 'public.group_save(uuid,text,uuid)'); end if;
      perform pg_temp.zzl2_cmp('A refused add', who, format('select public.group_add(%L, %L)', g1, array[u_p2]), format('select public.list_add(%L, %L)', l1, array[u_p2]), 'public.group_add(uuid,uuid[])');
      perform pg_temp.zzl2_cmp('A refused remove', who, format('select public.group_remove(%L, %L)', g1, array[u_p1]), format('select public.list_remove(%L, %L)', l1, array[u_p1]), 'public.group_remove(uuid,uuid[])');
      perform pg_temp.zzl2_cmp('A refused drop', who, format('select public.group_drop(%L)::text', g1), format('select public.list_drop(%L)::text', l1), 'public.group_drop(uuid)');
    end loop;
    perform pg_temp.zzl2_cmp('A refused add business', u_n::text, format('select public.group_add(%L, %L)', gb, array[u_p2]), format('select public.list_add(%L, %L)', lb, array[u_p2]), 'public.group_add(uuid,uuid[])');
    perform pg_temp.zzl2_cmp('A refused add business', 'anon', format('select public.group_add(%L, %L)', gb, array[u_p2]), format('select public.list_add(%L, %L)', lb, array[u_p2]), 'public.group_add(uuid,uuid[])');
    if not old_left then skipped := skipped || 'A refusals changed nothing'::text;
    elsif (select name from public.lists where id = g1) = 'Zzl2 crew two' and (select count(*) from public.list_members where list_id in (g1, l1)) = 4
       and (select count(*) from public.lists where business_id = v_biz) = 2
    then ok := ok + 1; else problems := problems || 'A refusals changed nothing'::text; end if;
  exception when others then problems := problems || ('A refusals stopped: ' || sqlstate); end;

  -- A. Reads: the same call through each name, as each caller, on the same data
  begin
    foreach who in array array[u_o::text, u_a::text, u_t::text, u_n::text, 'anon'] loop
      perform pg_temp.zzl2_cmp('A my lists', who, 'select public.my_groups(null)::text', 'select public.my_lists(null)::text', 'public.my_groups(uuid)');
      perform pg_temp.zzl2_cmp('A my lists default', who, 'select public.my_groups()::text', 'select public.my_lists()::text', 'public.my_groups(uuid)');
      perform pg_temp.zzl2_cmp('A business lists', who, format('select public.my_groups(%L)::text', v_biz), format('select public.my_lists(%L)::text', v_biz), 'public.my_groups(uuid)');
      perform pg_temp.zzl2_cmp('A reach', who, format('select public.business_group_reach(%L)::text', gb), format('select public.business_list_reach(%L)::text', gb), 'public.business_group_reach(uuid)');
      perform pg_temp.zzl2_cmp('A reach personal', who, format('select public.business_group_reach(%L)::text', g1), format('select public.business_list_reach(%L)::text', g1), 'public.business_group_reach(uuid)');
    end loop;
    foreach who in array array[u_p1::text, u_p2::text, u_n::text, 'anon'] loop
      perform pg_temp.zzl2_cmp('A businesses listing me', who, 'select public.businesses_grouping_me()::text', 'select public.businesses_listing_me()::text', 'public.businesses_grouping_me()');
    end loop;
    if old_left and pg_temp.zzl2_as(u_a::text, 'select public.my_lists(' || quote_literal(v_biz) || ')::text') not like '%Zzl2 door%' then
      problems := problems || 'A my lists empty'::text; end if;
  exception when others then problems := problems || ('A reads stopped: ' || sqlstate); end;

  -- B. Views: each caller reads the same rows through the view as through the table, and writes nothing through it
  begin
    foreach who in array array[u_o::text, u_a::text, u_t::text, u_n::text, u_p1::text, 'anon'] loop
      perform pg_temp.zzl2_cmp('B lists', who,
        'select count(*) || md5(coalesce(string_agg(row(id, owner, business_id, name, created_by, created_at, updated_at)::text, '','' order by id), '''')) from public.groups',
        'select count(*) || md5(coalesce(string_agg(row(id, owner, business_id, name, created_by, created_at, updated_at)::text, '','' order by id), '''')) from public.lists', 'views');
      perform pg_temp.zzl2_cmp('B list count', who, 'select count(id) from public.groups', 'select count(id) from public.lists', 'views');
      perform pg_temp.zzl2_cmp('B one list', who,
        format('select row(id, name, business_id, owner)::text from public.groups where id = %L', gb),
        format('select row(id, name, business_id, owner)::text from public.lists where id = %L', gb), 'views');
      perform pg_temp.zzl2_cmp('B list members', who,
        'select count(*) || md5(coalesce(string_agg(row(id, group_id, profile_id, offline_id, added_by, added_at)::text, '','' order by id), '''')) from public.group_members',
        'select count(*) || md5(coalesce(string_agg(row(id, list_id, profile_id, offline_id, added_by, added_at)::text, '','' order by id), '''')) from public.list_members', 'views');
      perform pg_temp.zzl2_cmp('B one list''s members', who,
        format('select string_agg(coalesce(profile_id, offline_id)::text, '','' order by id) from public.group_members where group_id = %L', g1),
        format('select string_agg(coalesce(profile_id, offline_id)::text, '','' order by id) from public.list_members where list_id = %L', g1), 'views');
      perform pg_temp.zzl2_cmp('B optouts', who,
        'select count(*) || md5(coalesce(string_agg(row(profile_id, business_id, created_at)::text, '','' order by profile_id, business_id), '''')) from public.group_optouts',
        'select count(*) || md5(coalesce(string_agg(row(profile_id, business_id, created_at)::text, '','' order by profile_id, business_id), '''')) from public.list_optouts', 'views');
      perform pg_temp.zzl2_cmp('B no insert', who,
        format('insert into public.groups (owner, name, created_by) values (%L, %L, %L) returning id', who, 'x', who),
        format('insert into public.lists (owner, name, created_by) values (%L, %L, %L) returning id', who, 'x', who), 'views');
      perform pg_temp.zzl2_cmp('B no update', who,
        format('update public.group_members set added_by = null where group_id = %L returning id', gb),
        format('update public.list_members set added_by = null where list_id = %L returning id', gb), 'views');
      perform pg_temp.zzl2_cmp('B no delete', who,
        'delete from public.group_optouts returning profile_id', 'delete from public.list_optouts returning profile_id', 'views');
    end loop;
    -- the views see something for someone (a check that compares two empty answers proves nothing)
    if pg_temp.zzl2_as(u_a::text, format('select count(*) from public.list_members where list_id = %L', lb)) = '1'
       and pg_temp.zzl2_as(u_o::text, 'select count(*) from public.lists') = '2'
    then ok := ok + 1; else problems := problems || 'B views see the caller''s lists'::text; end if;
  exception when others then problems := problems || ('B views stopped: ' || sqlstate); end;

  -- A/B. Leaving and allowing again: Pia through the old names, Pablo through the new; then the same state for each,
  -- and the optouts view while they're out
  begin
    if not old_left then skipped := skipped || 'A leave and allow'::text;
    else
      perform pg_temp.zzl2_as(u_a::text, format('select public.group_add(%L, %L)', gb, array[u_p2]));
      perform pg_temp.zzl2_as(u_a::text, format('select public.list_add(%L, %L)', lb, array[u_p1, u_p2]));
      r1 := pg_temp.zzl2_as(u_p1::text, format('select public.leave_business_groups(%L)::text', v_biz));
      r2 := pg_temp.zzl2_as(u_p2::text, format('select public.leave_business_lists(%L)::text', v_biz));
      if r1 = r2
         and (select row(exists (select 1 from public.list_optouts where profile_id = u_p1 and business_id = v_biz),
                         (select count(*) from public.list_members gm join public.lists g on g.id = gm.list_id where g.business_id = v_biz and gm.profile_id = u_p1),
                         (select count(*) from public.business_contacts where business_id = v_biz and member_id = u_p1 and removed_at is null))::text)
           = (select row(exists (select 1 from public.list_optouts where profile_id = u_p2 and business_id = v_biz),
                         (select count(*) from public.list_members gm join public.lists g on g.id = gm.list_id where g.business_id = v_biz and gm.profile_id = u_p2),
                         (select count(*) from public.business_contacts where business_id = v_biz and member_id = u_p2 and removed_at is null))::text)
         and exists (select 1 from public.list_optouts where profile_id = u_p2 and business_id = v_biz)
      then ok := ok + 1; else problems := problems || 'A leave'::text; end if;
      foreach who in array array[u_p1::text, u_p2::text, u_a::text] loop
        perform pg_temp.zzl2_cmp('B optouts while out', who,
          'select count(*) || md5(coalesce(string_agg(row(profile_id, business_id, created_at)::text, '','' order by profile_id), '''')) from public.group_optouts',
          'select count(*) || md5(coalesce(string_agg(row(profile_id, business_id, created_at)::text, '','' order by profile_id), '''')) from public.list_optouts', 'views');
      end loop;
      if pg_temp.zzl2_as(u_p2::text, 'select count(*) from public.list_optouts') = '1' then ok := ok + 1; else problems := problems || 'B own optout seen'::text; end if;
      perform pg_temp.zzl2_cmp('A leave refused', 'anon', format('select public.leave_business_groups(%L)::text', v_biz), format('select public.leave_business_lists(%L)::text', v_biz), 'public.leave_business_groups(uuid)');
      perform pg_temp.zzl2_cmp('A allow refused', 'anon', format('select public.allow_business_groups(%L)::text', v_biz), format('select public.allow_business_lists(%L)::text', v_biz), 'public.allow_business_groups(uuid)');
      r1 := pg_temp.zzl2_as(u_p1::text, format('select public.allow_business_groups(%L)::text', v_biz));
      r2 := pg_temp.zzl2_as(u_p2::text, format('select public.allow_business_lists(%L)::text', v_biz));
      if r1 = r2 and not exists (select 1 from public.list_optouts where profile_id in (u_p1, u_p2) and business_id = v_biz)
      then ok := ok + 1; else problems := problems || 'A allow'::text; end if;
    end if;
  exception when others then problems := problems || ('A leave stopped: ' || sqlstate); end;

  -- C. The contacts filters: 'list' gives the same people as 'group'; 'list' wins when both are sent
  begin
    foreach who in array array[u_o::text, u_n::text] loop
      perform pg_temp.zzl2_cmp('C contacts filter', who,
        format('select public.my_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', 'all', jsonb_build_object('group', g1), 'name', 'asc'),
        format('select public.my_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', 'all', jsonb_build_object('list', g1), 'name', 'asc'), 'public.group_save(uuid,text,uuid)');
      perform pg_temp.zzl2_cmp('C contacts filter list wins', who,
        format('select public.my_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', 'all', jsonb_build_object('group', g1), 'name', 'asc'),
        format('select public.my_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', 'all', jsonb_build_object('list', g1, 'group', l1), 'name', 'asc'), 'public.group_save(uuid,text,uuid)');
    end loop;
    foreach who in array array[u_a::text, u_t::text, u_n::text] loop
      perform pg_temp.zzl2_cmp('C business contacts filter', who,
        format('select public.business_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', v_biz, jsonb_build_object('group', gb), 'name', 'asc'),
        format('select public.business_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', v_biz, jsonb_build_object('list', gb), 'name', 'asc'), 'public.group_save(uuid,text,uuid)');
      perform pg_temp.zzl2_cmp('C business contacts filter list wins', who,
        format('select public.business_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', v_biz, jsonb_build_object('group', gb), 'name', 'asc'),
        format('select public.business_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', v_biz, jsonb_build_object('list', gb, 'group', lb), 'name', 'asc'), 'public.group_save(uuid,text,uuid)');
    end loop;
    -- the filter filters (through the new key and the lists made through the new names, so it holds after 04 too):
    -- the list leaves Pablo (a connection not on it) out, and it isn't the same as no filter
    if (pg_temp.zzl2_as(u_o::text, format('select public.my_contacts_table(%L, null, %L, %L, %L, 50, 0) ->> %L', 'all', jsonb_build_object('list', l1), 'name', 'asc', 'total')))::int = 2
       and pg_temp.zzl2_as(u_o::text, format('select public.my_contacts_table(%L, null, %L, %L, %L, 50, 0) ->> %L', 'all', '{}', 'name', 'asc', 'total'))::int > 2
       and pg_temp.zzl2_as(u_a::text, format('select public.business_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', v_biz, jsonb_build_object('list', lb), 'name', 'asc'))
           <> pg_temp.zzl2_as(u_a::text, format('select public.business_contacts_table(%L, null, %L, %L, %L, 50, 0)::text', v_biz, '{}', 'name', 'asc'))
    then ok := ok + 1; else problems := problems || 'C the list filter filters'::text; end if;
  exception when others then problems := problems || ('C filters stopped: ' || sqlstate); end;

  -- A. Dropping, last: the same through each name
  begin
    perform pg_temp.zzl2_cmp('A drop', u_o::text, format('select public.group_drop(%L)::text', g1), format('select public.list_drop(%L)::text', l1), 'public.group_drop(uuid)');
    -- the list dropped through the new name is gone (and the old one's, where the old name was there to drop it)
    if not exists (select 1 from public.lists where id = l1) and (not old_left or not exists (select 1 from public.lists where id = g1))
    then ok := ok + 1; else problems := problems || 'A drop left a list'::text; end if;
  exception when others then problems := problems || ('A drop stopped: ' || sqlstate); end;

  -- J. The settings switch: the functions against the app's direct read and write
  begin
    u_m0 := pg_temp.test_member('zzl2.m0');
    u_m1 := pg_temp.test_member('zzl2.m1');
    delete from public.profile_private where id in (u_m0, u_m1);   -- two members with no row, as before the profile form saved one
    -- an ordinary member: the same answer as the direct read, then off through the function and through the table
    if pg_temp.zzl2_as(u_p1::text, 'select public.business_lists_setting()::text') = 'true'
       and pg_temp.zzl2_as(u_p1::text, format('select (select %I from public.profile_private where id = %L) is not false', v_col, u_p1)) = 'true'
    then ok := ok + 1; else problems := problems || 'J setting read'::text; end if;
    r1 := pg_temp.zzl2_as(u_p1::text, 'select public.business_lists_set(false)::text');
    r2 := pg_temp.zzl2_as(u_p2::text, format('update public.profile_private set %I = false where id = %L returning %L', v_col, u_p2, ''));
    execute format('select %I from public.profile_private where id = $1', v_col) into v_b using u_p1;
    if r1 = r2 and v_b = false
       and pg_temp.zzl2_as(u_p1::text, 'select public.business_lists_setting()::text') = 'false'
       and pg_temp.zzl2_as(u_p2::text, 'select public.business_lists_setting()::text') = 'false'
    then ok := ok + 1; else problems := problems || 'J setting off'::text; end if;
    perform pg_temp.zzl2_as(u_p1::text, 'select public.business_lists_set(true)::text');
    execute format('select (select %1$I from public.profile_private where id = $1) and not (select %1$I from public.profile_private where id = $2)', v_col) into v_b using u_p1, u_p2;
    if v_b
    then ok := ok + 1; else problems := problems || 'J setting on, and only your own'::text; end if;
    -- no row: on, as the app reads it; off makes the row, as the app's insert does
    r1 := pg_temp.zzl2_as(u_m0::text, 'select public.business_lists_setting()::text');
    r2 := pg_temp.zzl2_as(u_m0::text, format('select count(*) from public.profile_private where id = %L', u_m0));
    if r1 = 'true' and r2 = '0' then ok := ok + 1; else problems := problems || 'J no row reads on'::text; end if;
    r1 := pg_temp.zzl2_as(u_m0::text, 'select public.business_lists_set(false)::text');
    r2 := pg_temp.zzl2_as(u_m1::text, format('insert into public.profile_private (id, %I) values (%L, false) returning %L', v_col, u_m1, ''));
    execute format('select (select row(%1$I, channels, card_shows, birth_day, birth_month)::text from public.profile_private where id = $1)
                     = (select row(%1$I, channels, card_shows, birth_day, birth_month)::text from public.profile_private where id = $2)', v_col) into v_b using u_m0, u_m1;
    if r1 = r2 and v_b
    then ok := ok + 1; else problems := problems || 'J no row, off'::text; end if;
    -- refusals: no answer for nothing, a stranger gets neither, nor the table
    execute format('select %I from public.profile_private where id = $1', v_col) into v_b using u_p1;
    if pg_temp.zzl2_as(u_p1::text, 'select public.business_lists_set(null)::text') like 'ERR 22004%'
       and v_b
    then ok := ok + 1; else problems := problems || 'J null refused'::text; end if;
    if pg_temp.zzl2_as('anon', 'select public.business_lists_setting()::text') = 'ERR 42501'
       and pg_temp.zzl2_as('anon', 'select public.business_lists_set(false)::text') = 'ERR 42501'
       and pg_temp.zzl2_as('anon', format('select %I::text from public.profile_private limit 1', v_col)) = 'ERR 42501'
    then ok := ok + 1; else problems := problems || 'J stranger refused'::text; end if;
    if not (select prosecdef from pg_proc where oid = 'public.business_lists_setting()'::regprocedure)
       and not (select prosecdef from pg_proc where oid = 'public.business_lists_set(boolean)'::regprocedure)
       and (select proconfig from pg_proc where oid = 'public.business_lists_setting()'::regprocedure) is not null
       and (select proconfig from pg_proc where oid = 'public.business_lists_set(boolean)'::regprocedure) is not null
    then ok := ok + 1; else problems := problems || 'J security invoker with search_path'::text; end if;
    if (select array_agg(x order by x) from (select a.grantee::regrole::text || ':' || a.privilege_type as x from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
        where p.oid = 'public.business_lists_setting()'::regprocedure) s) = array['authenticated:EXECUTE', 'postgres:EXECUTE']
       and (select array_agg(x order by x) from (select a.grantee::regrole::text || ':' || a.privilege_type as x from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
        where p.oid = 'public.business_lists_set(boolean)'::regprocedure) s) = array['authenticated:EXECUTE', 'postgres:EXECUTE']
    then ok := ok + 1; else problems := problems || 'J grants'::text; end if;
  exception when others then problems := problems || ('J settings stopped: ' || sqlstate); end;

  -- D and G. From the catalog: every group-named public function has its list-named twin with the same argument
  -- types and defaults, list-named arguments, rights, search_path, volatility, return type and EXECUTE grants.
  -- group_candidates and group_add_filtered have none on purpose: the app never calls them and 04 drops them.
  begin
    v_n := 0;
    for q in
      select o.oid as o_oid, o.proname as o_name, t.oid as t_oid,
        o.proargtypes = t.proargtypes and o.prorettype = t.prorettype and o.prosecdef = t.prosecdef and o.provolatile = t.provolatile
          and o.proconfig is not distinct from t.proconfig and o.pronargdefaults = t.pronargdefaults
          and o.proretset = t.proretset
          and regexp_replace(coalesce(array_to_string(o.proargnames, ','), ''), 'group', 'list', 'g') = coalesce(array_to_string(t.proargnames, ','), '')
          and pg_get_expr(o.proargdefaults, 0) is not distinct from pg_get_expr(t.proargdefaults, 0) as same_shape,
        (select array_agg(x order by x) from (select a.grantee::regrole::text || ':' || a.privilege_type as x from aclexplode(coalesce(o.proacl, acldefault('f', o.proowner))) a) s)
          is not distinct from (select array_agg(x order by x) from (select a.grantee::regrole::text || ':' || a.privilege_type as x from aclexplode(coalesce(t.proacl, acldefault('f', t.proowner))) a) s) as same_grants
      from pg_proc o
      left join pg_proc t on t.pronamespace = 'public'::regnamespace and t.prokind = 'f'
        and t.proname = replace(replace(replace(o.proname, 'grouping', 'listing'), 'groups', 'lists'), 'group', 'list')
      where o.pronamespace = 'public'::regnamespace and o.prokind = 'f' and o.proname ~ 'group'
        and o.proname not in ('group_candidates', 'group_add_filtered')
    loop
      v_n := v_n + 1;
      if q.t_oid is null then problems := problems || ('G no list twin for ' || q.o_name);
      elsif not q.same_shape then problems := problems || ('G twin differs in shape: ' || q.o_name);
      elsif not q.same_grants then problems := problems || ('D twin differs in grants: ' || q.o_name);
      else ok := ok + 1; end if;
    end loop;
    if v_n = 0 then skipped := skipped || 'G no group-named functions left'::text;
    elsif v_n <> 9 then problems := problems || ('G expected 9 group-named functions, found ' || v_n); end if;
    -- nothing list-named is callable by anon or PUBLIC
    if exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('list_save', 'list_drop', 'list_add', 'list_remove', 'my_lists', 'businesses_listing_me', 'leave_business_lists', 'allow_business_lists', 'business_list_reach', 'business_lists_setting', 'business_lists_set')
               and (has_function_privilege('anon', p.oid, 'execute') or exists (select 1 from aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a where a.grantee = 0)))
    then problems := problems || 'D a list function is open to strangers'::text; else ok := ok + 1; end if;
  exception when others then problems := problems || ('G catalog stopped: ' || sqlstate); end;

  -- D. The views: the table's grants, column for column (group_id read as list_id), security_invoker, nothing for anon,
  -- and none of TRUNCATE, REFERENCES, TRIGGER or MAINTAIN for anon or authenticated
  begin
    for q in select * from (values ('groups', 'lists'), ('group_members', 'list_members'), ('group_optouts', 'list_optouts')) v(t, w) loop
      if coalesce((select relkind from pg_class where oid = to_regclass('public.' || q.t)), 'x') <> 'r'   -- the old table is gone (no cast that could raise)
         or coalesce((select relkind from pg_class where oid = to_regclass('public.' || q.w)), 'v') <> 'v' then
        skipped := skipped || ('D view ' || q.w || ': its table is renamed');
      elsif to_regclass('public.' || q.w) is null then problems := problems || ('D no view ' || q.w);
      elsif (select array_agg(x order by x) from (select a.grantee::regrole::text || ':' || a.privilege_type as x from pg_class c, aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a where c.oid = ('public.' || q.t)::regclass) s)
            is distinct from (select array_agg(x order by x) from (select a.grantee::regrole::text || ':' || a.privilege_type as x from pg_class c, aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a where c.oid = ('public.' || q.w)::regclass) s)
         or (select array_agg(x order by x) from (select replace(t.attname, 'group_id', 'list_id') || ':' || a.grantee::regrole::text || ':' || a.privilege_type as x from pg_attribute t, aclexplode(t.attacl) a where t.attrelid = ('public.' || q.t)::regclass and t.attnum > 0 and not t.attisdropped) s)
            is distinct from (select array_agg(x order by x) from (select t.attname || ':' || a.grantee::regrole::text || ':' || a.privilege_type as x from pg_attribute t, aclexplode(t.attacl) a where t.attrelid = ('public.' || q.w)::regclass and t.attnum > 0) s)
         or (select array_agg(replace(attname::text, 'group_id', 'list_id') order by attnum) from pg_attribute where attrelid = ('public.' || q.t)::regclass and attnum > 0 and not attisdropped)
            is distinct from (select array_agg(attname::text order by attnum) from pg_attribute where attrelid = ('public.' || q.w)::regclass and attnum > 0)
         or not coalesce((select 'security_invoker=true' = any(reloptions) from pg_class where oid = ('public.' || q.w)::regclass), false)
         or has_table_privilege('anon', 'public.' || q.w, 'select') or has_any_column_privilege('anon', 'public.' || q.w, 'select')
         or exists (select 1 from pg_class c, aclexplode(c.relacl) a where c.oid = ('public.' || q.w)::regclass and a.grantee::regrole::text in ('anon', 'authenticated')
                    and a.privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN', 'INSERT', 'UPDATE', 'DELETE'))
      then problems := problems || ('D view ' || q.w);
      else ok := ok + 1; end if;
    end loop;
  exception when others then problems := problems || ('D views stopped: ' || sqlstate); end;

  -- H. After 04: a comparison whose old name is gone adds to skipped and raises nothing (tried on a name that isn't)
  begin
    if pg_temp.zzl2_cmp('H skip path', u_o::text, 'select public.group_zz_never_made(null)', 'select 1', 'public.group_zz_never_made(uuid)') = 'skip'
    then ok := ok + 1; else problems := problems || 'H skip path'::text; end if;
    delete from zzl2_res where name = 'H skip path';
  exception when others then problems := problems || ('H skip path stopped: ' || sqlstate); end;

  -- E and I. Nothing else changed: no public function was rewritten by this block except the eleven new ones and the
  -- two contacts tables (read from the catalog: a pg_proc row written in this transaction has an xmin from here on), so
  -- the six with a p_group argument and the ones with group-named keys are untouched; and the two contacts tables now
  -- take 'list'. Where the migration didn't run in this block (the suite, after the apply) there is nothing to compare.
  begin
    v_list_save := to_regprocedure('public.list_save(uuid,text,uuid)');
    if not old_left then skipped := skipped || 'E unchanged (after 04)'::text;
    elsif v_list_save is null or (select xmin::text::bigint from pg_proc where oid = v_list_save) < v_xid then
      skipped := skipped || 'E unchanged (the migration ran before this block)'::text;
    elsif exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.xmin::text::bigint >= v_xid
                  and p.proname not in ('list_save', 'list_drop', 'list_add', 'list_remove', 'my_lists', 'businesses_listing_me', 'leave_business_lists',
                                        'allow_business_lists', 'business_list_reach', 'business_lists_setting', 'business_lists_set',
                                        'my_contacts_table', 'business_contacts_table'))
    then problems := problems || ('E changed: ' || (select string_agg(p.proname, ',') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.xmin::text::bigint >= v_xid
                  and p.proname not in ('list_save', 'list_drop', 'list_add', 'list_remove', 'my_lists', 'businesses_listing_me', 'leave_business_lists',
                                        'allow_business_lists', 'business_list_reach', 'business_lists_setting', 'business_lists_set',
                                        'my_contacts_table', 'business_contacts_table')));
    else ok := ok + 1; end if;
    if not old_left then skipped := skipped || 'I the named functions (after 04)'::text;
    elsif (select count(distinct proname) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('invite_people_to_event', 'invite_to_event', 'board_invite_people', 'board_invite', 'business_audience_address_new',
          'wire_audience_count', 'business_wire_settings', 'wire_promo_edit', 'wire_promo_save', 'wire_stats_export', 'wire_promo_stats', 'directory_table',
          'wire_sender_stats', 'business_contact_remove', 'my_business_links', 'wire_promo_publish',
          'group_save', 'group_drop', 'group_add', 'group_remove', 'my_groups', 'businesses_grouping_me', 'leave_business_groups', 'allow_business_groups',
          'business_group_reach', 'group_candidates', 'group_add_filtered')) <> 27
    then problems := problems || 'I the named functions are not all there'::text;
    else ok := ok + 1; end if;
    if not old_left then skipped := skipped || 'E filter patch (after 04)'::text;
    elsif position('coalesce(p_filters ->> ''list'', p_filters ->> ''group'')' in pg_get_functiondef('public.my_contacts_table(text,text,jsonb,text,text,integer,integer)'::regprocedure)) > 0
       and position('coalesce(p_filters ->> ''list'', p_filters ->> ''group'')' in pg_get_functiondef('public.business_contacts_table(uuid,text,jsonb,text,text,integer,integer)'::regprocedure)) > 0
    then ok := ok + 1; else problems := problems || 'E filter patch'::text; end if;
  exception when others then problems := problems || ('E unchanged stopped: ' || sqlstate); end;

  -- The comparisons' tally
  begin
    ok := ok + (select count(*) from zzl2_res where verdict = 'ok');
    skipped := skipped || coalesce((select array_agg(distinct name) from zzl2_res where verdict = 'skip'), '{}');
    problems := problems || coalesce((select array_agg(distinct name) from zzl2_res where verdict = 'differ'), '{}');
  exception when others then problems := problems || ('tally stopped: ' || sqlstate); end;

  -- F. The migration a second time changes nothing (definitions, views, grants). Counted only where it really runs a
  -- second time here (build.py); elsewhere (the suite, or after 04) the marker below is empty and F adds to skipped.
  begin
    v_list_save := to_regprocedure('public.list_save(uuid,text,uuid)');
    v_again := (select ctid::text from pg_proc where oid = v_list_save);   -- create or replace writes a new row version
    create temp table zzl2_once as
      select 'f:' || p.oid::text as k, md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') as m from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
      union all
      select 'v:' || c.relname, md5(pg_get_viewdef(c.oid)) || coalesce(c.relacl::text, '') || coalesce(c.reloptions::text, '')
        || coalesce((select string_agg(attname || coalesce(attacl::text, ''), ',' order by attnum) from pg_attribute where attrelid = c.oid and attnum > 0), '')
      from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'v';
  exception when others then problems := problems || ('F before again stopped: ' || sqlstate); end;
-- migration again
  begin
    if not old_left or v_list_save is null or (select ctid::text from pg_proc where oid = v_list_save) = v_again then
      skipped := skipped || 'F second run (not run in this block)'::text;
    elsif exists (
      (select k, m from zzl2_once)
      except
      (select 'f:' || p.oid::text, md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'
       union all
       select 'v:' || c.relname, md5(pg_get_viewdef(c.oid)) || coalesce(c.relacl::text, '') || coalesce(c.reloptions::text, '')
        || coalesce((select string_agg(attname || coalesce(attacl::text, ''), ',' order by attnum) from pg_attribute where attrelid = c.oid and attnum > 0), '')
       from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'v'))
      or (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f') <> (select count(*) from zzl2_once where k like 'f:%')
    then problems := problems || 'F a second run changed something'::text; else ok := ok + 1; end if;
  exception when others then problems := problems || ('F again stopped: ' || sqlstate); end;
