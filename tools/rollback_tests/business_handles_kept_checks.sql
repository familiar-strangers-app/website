-- Checks for 20261213033327_business_handles_kept.sql (ticket 19, review report B 19): a business's handle is kept for
-- good. Members can't change it; every handle a business has held is kept and never given to another; an old handle
-- still opens the same business; a staff rename (super admin with two-factor) keeps the old one.
-- People, all made by pg_temp.test_member:
--   Ada: admin of Zz19 Ada Co. Tea: on its team. Oth: another member, with Zz19 Oth Co. Sam: made a super admin for
--   the block (rolled back with everything else). A stranger (anon).
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; tea uuid; oth uuid; sam uuid; ab uuid; obz uuid; ah text; ah2 text; oh text; cl_ada text; cl_tea text; cl_oth text; cl_sam text; cl_sam_weak text; j jsonb; n int; who text; cl text; err text; res text;

  -- ---------- set up ----------
  ada := pg_temp.test_member('zz19.ada', 'Ada', p_business => 'Zz19 Ada Co');
  tea := pg_temp.test_member('zz19.tea', 'Tea');
  oth := pg_temp.test_member('zz19.oth', 'Oth', p_business => 'Zz19 Oth Co');
  sam := pg_temp.test_member('zz19.sam', 'Sam');
  ab := (select id from public.businesses where created_by = ada);
  obz := (select id from public.businesses where created_by = oth);
  ah := (select handle from public.businesses where id = ab);
  oh := (select handle from public.businesses where id = obz);
  ah2 := 'zz19r' || substr(md5(random()::text), 1, 10);
  cl_ada := json_build_object('sub', ada, 'role', 'authenticated')::text;
  cl_tea := json_build_object('sub', tea, 'role', 'authenticated')::text;
  cl_oth := json_build_object('sub', oth, 'role', 'authenticated')::text;
  cl_sam := json_build_object('sub', sam, 'role', 'authenticated', 'aal', 'aal2', 'amr',
    json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  cl_sam_weak := json_build_object('sub', sam, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', '{}', true);
  begin
    insert into public.business_members (business_id, profile_id, role) values (ab, tea, 'team');
    insert into private.admins (user_id, kind) values (sam, 'super') on conflict (user_id) do update set kind = 'super';
  exception when others then problems := problems || ('setup: ' || sqlerrm); end;
  if ab is not null and obz is not null and exists (select 1 from public.business_members where business_id = ab and profile_id = tea)
  then ok := ok + 1; else problems := problems || 'setup: businesses or team member missing'::text; end if;

  -- ---------- 1. no UPDATE right on handle for anon or authenticated ----------
  begin
    select string_agg(r, ', ') into who from unnest(array['anon', 'authenticated']) r
    where has_column_privilege(r, 'public.businesses', 'handle', 'UPDATE');
    if who is null then ok := ok + 1; else problems := problems || ('handle update right left for: ' || who); end if;
  exception when others then problems := problems || ('handle grant: ' || sqlerrm); end;

  -- ---------- 2. admin, team member, other member and stranger each try to change the handle: refused ----------
  foreach cl in array array[cl_ada, cl_tea, cl_oth, '{"role":"anon"}'] loop
    who := coalesce((cl::jsonb) ->> 'sub', 'stranger');
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl like '%anon%' then set local role anon; else set local role authenticated; end if;
      update public.businesses set handle = 'zz19x' || substr(md5(random()::text), 1, 8) where id = ab;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      problems := problems || ('a member changed the handle (' || who || ')');
    exception when others then
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if sqlstate = '42501' then ok := ok + 1; else problems := problems || ('handle change by ' || who || ': ' || sqlerrm); end if;
    end;
  end loop;
  if (select handle from public.businesses where id = ab) = ah then ok := ok + 1; else problems := problems || 'Ada Co''s handle changed'::text; end if;

  -- ---------- 3. second lock: even with the column granted back, the trigger refuses the admin ----------
  begin
    grant update (handle) on public.businesses to authenticated;
    begin
      perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
      update public.businesses set handle = 'zz19y' || substr(md5(random()::text), 1, 8) where id = ab;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      problems := problems || 'with the grant back, the admin changed the handle (no second lock)'::text;
    exception when others then
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if sqlstate = '42501' then ok := ok + 1; else problems := problems || ('second lock: ' || sqlerrm); end if;
    end;
    revoke update (handle) on public.businesses from authenticated;
  exception when others then problems := problems || ('second lock setup: ' || sqlerrm); end;

  -- ---------- 4. every business's handle is kept ----------
  begin
    execute 'select count(*) from public.businesses b where not exists (select 1 from private.business_handles k where k.handle_lower = lower(b.handle) and k.business_id = b.id)' into n;
    if n = 0 then ok := ok + 1; else problems := problems || (n || ' businesses without their handle kept'); end if;
  exception when others then problems := problems || ('kept handles: ' || sqlerrm); end;

  -- ---------- 5. members can't read or write the kept handles ----------
  foreach cl in array array[cl_ada, '{"role":"anon"}'] loop
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl like '%anon%' then set local role anon; else set local role authenticated; end if;
      execute 'select count(*) from private.business_handles' into n;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      problems := problems || 'a member read the kept handles'::text;
    exception when others then
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if sqlstate = '42501' then ok := ok + 1; else problems := problems || ('kept handles read: ' || sqlerrm); end if;
    end;
  end loop;

  -- ---------- 6. staff rename: refused to a member and to an admin without two-factor; done by a super admin ----------
  foreach cl in array array[cl_ada, cl_sam_weak] loop
    begin
      perform set_config('request.jwt.claims', cl, true); set local role authenticated;
      execute 'select public.admin_rename_business($1, $2)' using ab, ah2;
      reset role; perform set_config('request.jwt.claims', '{}', true);
      problems := problems || 'admin_rename_business ran without a super admin with two-factor'::text;
    exception when others then
      reset role; perform set_config('request.jwt.claims', '{}', true);
      if sqlstate = '42501' then ok := ok + 1; else problems := problems || ('rename refusal: ' || sqlerrm); end if;
    end;
  end loop;
  begin
    perform set_config('request.jwt.claims', cl_sam, true); set local role authenticated;
    execute 'select public.admin_rename_business($1, $2)' using ab, '@' || ah2 into res;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if res = ah2 and (select handle from public.businesses where id = ab) = ah2 then ok := ok + 1;
    else problems := problems || ('staff rename gave ' || coalesce(res, 'null')); end if;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    problems := problems || ('staff rename: ' || sqlerrm);
  end;
  begin
    execute 'select count(*) from private.business_handles where business_id = $1 and handle_lower in (lower($2), lower($3))' using ab, ah, ah2 into n;
    if n = 2 then ok := ok + 1; else problems := problems || ('after the rename ' || n || ' of 2 handles kept'); end if;
  exception when others then problems := problems || ('kept after rename: ' || sqlerrm); end;

  -- ---------- 7. the old handle can't be taken by another business, in any letter case ----------
  begin
    perform set_config('request.jwt.claims', cl_oth, true); set local role authenticated;
    insert into public.businesses (name, handle, created_by) values ('Zz19 Taker', upper(ah), oth);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    problems := problems || 'another member made a business with the old handle'::text;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if sqlstate = '23505' then ok := ok + 1; else problems := problems || ('old handle taken: ' || sqlerrm); end if;
  end;
  begin
    perform set_config('request.jwt.claims', cl_sam, true); set local role authenticated;
    execute 'select public.admin_rename_business($1, $2)' using obz, initcap(ah);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    problems := problems || 'staff renamed another business to the old handle'::text;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if sqlstate = '23505' then ok := ok + 1; else problems := problems || ('staff rename to a held handle: ' || sqlerrm); end if;
  end;
  if (select handle from public.businesses where id = obz) = oh then ok := ok + 1; else problems := problems || 'Oth Co''s handle changed'::text; end if;

  -- ---------- 8. an old handle still opens the same business, for a stranger, any case, with or without @ ----------
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    j := public.public_business('@' || upper(ah));
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (j ->> 'id')::uuid = ab and j ->> 'handle' = ah2 then ok := ok + 1;
    else problems := problems || ('old handle opened: ' || coalesce(j::text, 'nothing')); end if;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    problems := problems || ('old handle: ' || sqlerrm);
  end;
  -- ... and current handles as before
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    j := public.public_business(ah2);
    who := public.public_business(oh) ->> 'id';
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (j ->> 'id')::uuid = ab and who::uuid = obz and public.public_business('zz19nobody' || substr(md5(random()::text), 1, 8)) is null
    then ok := ok + 1; else problems := problems || 'a current handle or an unknown one answered wrongly'::text; end if;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    problems := problems || ('current handle: ' || sqlerrm);
  end;

  -- ---------- 9. creating a business still picks a handle ----------
  begin
    perform set_config('request.jwt.claims', cl_tea, true); set local role authenticated;
    insert into public.businesses (name, handle, created_by) values ('Zz19 Tea Co', 'zz19t' || substr(md5(random()::text), 1, 8), tea);
    reset role; perform set_config('request.jwt.claims', '{}', true);
    ok := ok + 1;
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    problems := problems || ('a member could not create a business: ' || sqlerrm);
  end;

  -- ---------- 10. safe to run twice: the renamed business keeps both handles, and the old one still opens it ----------
-- migration again
  begin
    execute 'select count(*) from private.business_handles where business_id = $1 and handle_lower in (lower($2), lower($3))' using ab, ah, ah2 into n;
    if n = 2 and (public.public_business(ah) ->> 'id')::uuid = ab and not has_column_privilege('authenticated', 'public.businesses', 'handle', 'UPDATE')
    then ok := ok + 1; else problems := problems || 'after the migration again, kept handles or the lock changed'::text; end if;
  exception when others then problems := problems || ('run twice: ' || sqlerrm); end;

  -- ---------- 11. link_health still passes ----------
  begin
    j := public.link_health();
    if (j ->> 'ok')::boolean then ok := ok + 1; else problems := problems || ('link_health: ' || (j -> 'problems')::text); end if;
  exception when others then problems := problems || ('link_health: ' || sqlerrm); end;
