-- Checks for the own_pictures_removed migration (review-fixes 69): who may list and remove which files in `media`.
-- The cast: Mem, a member who runs Zz69 Mem Records; Oth, another, who runs Zz69 Oth Records; Sta, a staff admin; Sup, a
-- super admin; Kit, an admin of a kind made for this test, without `photos` and then with it; and a stranger.
-- Each has the same questions asked of the same files, as `authenticated` or `anon`, each undone before the next: how many
-- rows of the file they see, and how many a delete takes. Nothing here is kept.
-- declare: mem uuid; oth uuid; sta uuid; sup uuid; kit uuid; biz_m uuid; biz_o uuid; hid uuid; srs uuid; f_hid text; f_srs text; f_mem text; f_old text; f_oth text; f_bm text; f_bo text; c record; x text; y text; cl_mem text; cl_oth text; cl_sta text; cl_off text; cl_sup text; cl_kit text;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  perform set_config('storage.allow_delete_query', 'true', true);   -- Storage refuses a delete written in SQL without it

  create or replace function pg_temp.zz69_call(cl text, stmt text, out res text) language plpgsql as $zz$
  declare v text;
  begin
    begin
      perform set_config('request.jwt.claims', cl, true);
      if cl like '%"anon"%' then set local role anon; else set local role authenticated; end if;
      execute stmt into v;
      raise exception using message = 'zz69 ok ' || coalesce(v, 'null');
    exception when others then
      res := case when sqlerrm like 'zz69 ok %' then substr(sqlerrm, 6) else 'err ' || sqlstate || ' ' || sqlerrm end;
    end;
  end $zz$;
  create or replace function pg_temp.zz69_claims(who uuid, code boolean, out cl text) language sql as $zz$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', case when code then 'aal2' else 'aal1' end, 'amr',
      json_build_array(json_build_object('method', case when code then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text $zz$;

  mem := pg_temp.test_member('zz69.mem', 'Mem', p_business => 'Zz69 Mem Records');
  oth := pg_temp.test_member('zz69.oth', 'Oth', p_business => 'Zz69 Oth Records');
  sta := pg_temp.test_member('zz69.sta', 'Sta');
  sup := pg_temp.test_member('zz69.sup', 'Sup');
  kit := pg_temp.test_member('zz69.kit', 'Kit');
  perform set_config('request.jwt.claims', '{}', true);
  select id into biz_m from public.businesses where created_by = mem;
  select id into biz_o from public.businesses where created_by = oth;
  insert into private.admin_kinds (kind, label) values ('zz_sixnine', 'Zz69');
  insert into private.admin_kind_can (kind, can) values ('zz_sixnine', 'zz69_made_up');
  insert into private.admins (user_id, kind) values (sta, 'staff'), (sup, 'super'), (kit, 'zz_sixnine');
  f_mem := 'u/' || mem || '/zz69.webp'; f_oth := 'u/' || oth || '/zz69.webp'; f_bm := 'b/' || biz_m || '/zz69.webp'; f_bo := 'b/' || biz_o || '/zz69.webp';
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city, visibility)
  values (oth, biz_o, 'Zz69 private supper', current_date + 30 + time '12:00', 'UTC', 'Zz69 cellar', 'Lima', 'hidden') returning id into hid;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (biz_o, oth, 'Zz69 private nights', 'UTC', '12:00', current_date + 7, current_date + 14, 'Lima', 'hidden') returning id into srs;
  f_hid := 'e/' || hid || '/zz69.webp'; f_srs := 's/' || srs || '/zz69.webp';
  f_old := 'u/' || mem || '/zz69-old.webp';   -- left from before, no profile's picture
  insert into storage.objects (bucket_id, name, created_at) values ('media', f_old, now() - interval '40 days');
  insert into storage.objects (bucket_id, name) values ('media', f_hid), ('media', f_srs), ('media', f_mem), ('media', f_oth), ('media', f_bm), ('media', f_bo), ('wire-raw', f_mem);
  cl_mem := pg_temp.zz69_claims(mem, true);   -- a member may have an authenticator too
  cl_oth := pg_temp.zz69_claims(oth, true); cl_sta := pg_temp.zz69_claims(sta, true); cl_off := pg_temp.zz69_claims(sta, false); cl_sup := pg_temp.zz69_claims(sup, true); cl_kit := pg_temp.zz69_claims(kit, true);

  -- 1. list and remove, one file at a time
  for c in select * from (values
      ('a member, their own', cl_mem, 'media', f_mem, 1), ('a member, their own from before', cl_mem, 'media', f_old, 1), ('another member, that one', cl_oth, 'media', f_old, 0), ('a member, someone else''s', cl_mem, 'media', f_oth, 0),
      ('a member, a business they run', cl_mem, 'media', f_bm, 0), ('a member, a business they don''t', cl_mem, 'media', f_bo, 0),
      ('a member, their id in another bucket', cl_mem, 'wire-raw', f_mem, 0),
      ('a staff admin with the code, a member''s', cl_sta, 'media', f_oth, 1), ('a staff admin with the code, a business''s', cl_sta, 'media', f_bo, 0),
      ('a staff admin with the code, a hidden event''s', cl_sta, 'media', f_hid, 0), ('a staff admin with the code, a series''', cl_sta, 'media', f_srs, 0),
      ('the super admin, a hidden event''s', cl_sup, 'media', f_hid, 0), ('a member, a hidden event''s', cl_mem, 'media', f_hid, 0),
      ('the host, a hidden event''s', cl_oth, 'media', f_hid, 0),
      ('a staff admin without the code, a member''s', cl_off, 'media', f_oth, 0), ('a staff admin without the code, a business''s', cl_off, 'media', f_bo, 0),
      ('the super admin, a member''s', cl_sup, 'media', f_oth, 1), ('the super admin, another bucket', cl_sup, 'wire-raw', f_mem, 0),
      ('a kind without photos, a member''s', cl_kit, 'media', f_oth, 0),
      ('a stranger, a member''s', '{"role":"anon"}', 'media', f_mem, 0), ('a stranger, a business''s', '{"role":"anon"}', 'media', f_bm, 0)) v(name, cl, bucket, file, want) loop
    x := pg_temp.zz69_call(c.cl, format('select count(*) from storage.objects where bucket_id = %L and name = %L', c.bucket, c.file));
    y := pg_temp.zz69_call(c.cl, format('with d as (delete from storage.objects where bucket_id = %L and name = %L returning 1) select count(*) from d', c.bucket, c.file));
    if x = 'ok ' || c.want or (c.cl like '%"anon"%' and x like 'err 42501%') then ok := ok + 1; else problems := problems || ('list, ' || c.name || ': ' || left(x, 90)); end if;
    if y = 'ok ' || c.want or (c.cl like '%"anon"%' and y like 'err 42501%') then ok := ok + 1; else problems := problems || ('remove, ' || c.name || ': ' || left(y, 90)); end if;
  end loop;

  -- 2. asked for everything, a member gets their own files and no more; asked to remove all but their picture, only the old one goes
  x := pg_temp.zz69_call(cl_mem, format('with d as (delete from storage.objects where name <> %L returning name) select string_agg(name, '','') from d', f_mem));
  if x = 'ok ' || f_old then ok := ok + 1; else problems := problems || ('a member removes all but their picture: ' || left(x, 200)); end if;
  x := pg_temp.zz69_call(cl_mem, 'select string_agg(name, '','' order by length(name)) from storage.objects');
  if x = 'ok ' || f_mem || ',' || f_old then ok := ok + 1; else problems := problems || ('a member lists everything: ' || left(x, 200)); end if;

  -- asked for everything, an admin with photos gets profile pictures and nothing else
  x := pg_temp.zz69_call(cl_sta, 'select bool_and(name like ''u/%'')::text || '' '' || count(*) filter (where name like ''%/zz69.webp'') from storage.objects');
  if x = 'ok true 2' then ok := ok + 1; else problems := problems || ('a staff admin lists everything: ' || left(x, 200)); end if;

  -- 3. writing over a file: their own only, and never into someone else's folder
  x := pg_temp.zz69_call(cl_mem, format('with d as (update storage.objects set name = %L where name = %L and bucket_id = ''media'' returning 1) select count(*) from d', 'u/' || mem || '/zz69b.webp', f_mem));
  if x = 'ok 1' then ok := ok + 1; else problems := problems || ('a member''s own file, inside their folder: ' || left(x, 90)); end if;
  x := pg_temp.zz69_call(cl_mem, format('with d as (update storage.objects set name = %L where name = %L and bucket_id = ''media'' returning 1) select count(*) from d', 'u/' || oth || '/zz69b.webp', f_mem));
  if x like 'err 42501%' then ok := ok + 1; else problems := problems || ('a member''s file into someone else''s folder: ' || left(x, 90)); end if;
  x := pg_temp.zz69_call(cl_sta, format('with d as (update storage.objects set name = %L where name = %L and bucket_id = ''media'' returning 1) select count(*) from d', 'u/' || oth || '/zz69b.webp', f_oth));
  if x = 'ok 0' then ok := ok + 1; else problems := problems || ('an admin writes over a member''s file: ' || left(x, 90)); end if;

  -- 4. a kind given photos may; an account that was deleted may not, with a sign-in it still holds
  update private.admin_kind_can set can = 'photos' where kind = 'zz_sixnine';
  x := pg_temp.zz69_call(cl_kit, format('with d as (delete from storage.objects where bucket_id = ''media'' and name = %L returning 1) select count(*) from d', f_oth));
  if x = 'ok 1' then ok := ok + 1; else problems := problems || ('a kind with photos: ' || left(x, 90)); end if;
  begin
    delete from auth.users where id = mem;   -- as account-delete does; the profile stays as a former member's
    if not exists (select 1 from public.profiles where id = mem and deleted_at is not null) then raise exception 'no former member was made'; end if;
    x := pg_temp.zz69_call(cl_mem, 'select count(*) from storage.objects');
    raise exception 'zz69 undo';
  exception when others then
    if sqlerrm <> 'zz69 undo' then x := sqlerrm; end if;
  end;
  if x = 'ok 0' or x like 'err 42501%' then ok := ok + 1; else problems := problems || ('a deleted account lists files: ' || left(x, 90)); end if;
