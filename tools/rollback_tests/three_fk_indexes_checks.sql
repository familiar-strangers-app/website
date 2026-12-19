-- Checks for the three_fk_indexes migration (working notes, ticket 03): board_bells.profile_id, board_favs.profile_id
-- and board_invites.board_id each have an index Postgres can use when the member or board they point at is deleted.
-- An index counts by what it is, not its name: valid, ready, not partial, a plain btree, its first key column the key.
-- Covered: one check per key; the partial indexes each table had before are all still there (added, not replaced);
-- the migration a second time adds no index. No test members or rows.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: n int; m int; part_before int[];

-- before:
  -- plain full btree indexes on tbl whose first key column is col
  create or replace function pg_temp.w03_full(tbl regclass, col name) returns int language sql stable as $fn$
    select count(*)::int from pg_index i join pg_class c on c.oid = i.indexrelid join pg_am a on a.oid = c.relam
    where i.indrelid = tbl and i.indisvalid and i.indisready and i.indpred is null and a.amname = 'btree'
      and i.indkey[0] = (select attnum from pg_attribute where attrelid = tbl and attname = col and not attisdropped)
  $fn$;
  -- partial indexes on tbl
  create or replace function pg_temp.w03_partial(tbl regclass) returns int language sql stable as $fn$
    select count(*)::int from pg_index i where i.indrelid = tbl and i.indpred is not null
  $fn$;
  part_before := array[pg_temp.w03_partial('public.board_bells'), pg_temp.w03_partial('public.board_favs'),
                       pg_temp.w03_partial('public.board_invites')];
-- end before

  -- 1-3. each key has a plain full btree index leading with it
  begin
    if pg_temp.w03_full('public.board_bells', 'profile_id') >= 1 then ok := ok + 1;
    else problems := problems || 'board_bells (profile_id) has no plain full index'::text; end if;
  exception when others then problems := problems || ('board_bells index: ' || sqlerrm); end;
  begin
    if pg_temp.w03_full('public.board_favs', 'profile_id') >= 1 then ok := ok + 1;
    else problems := problems || 'board_favs (profile_id) has no plain full index'::text; end if;
  exception when others then problems := problems || ('board_favs index: ' || sqlerrm); end;
  begin
    if pg_temp.w03_full('public.board_invites', 'board_id') >= 1 then ok := ok + 1;
    else problems := problems || 'board_invites (board_id) has no plain full index'::text; end if;
  exception when others then problems := problems || ('board_invites index: ' || sqlerrm); end;

  -- 4-6. the partial indexes each table had before the migration are all still there (it added, it didn't replace)
  begin
    n := pg_temp.w03_partial('public.board_bells');
    if n = part_before[1] and n >= 3 then ok := ok + 1;
    else problems := problems || ('board_bells partial indexes: ' || part_before[1] || ' before, ' || n || ' after')::text; end if;
  exception when others then problems := problems || ('board_bells partial: ' || sqlerrm); end;
  begin
    n := pg_temp.w03_partial('public.board_favs');
    if n = part_before[2] and n >= 2 then ok := ok + 1;
    else problems := problems || ('board_favs partial indexes: ' || part_before[2] || ' before, ' || n || ' after')::text; end if;
  exception when others then problems := problems || ('board_favs partial: ' || sqlerrm); end;
  begin
    n := pg_temp.w03_partial('public.board_invites');
    if n = part_before[3] and n >= 1 then ok := ok + 1;
    else problems := problems || ('board_invites partial indexes: ' || part_before[3] || ' before, ' || n || ' after')::text; end if;
  exception when others then problems := problems || ('board_invites partial: ' || sqlerrm); end;

  -- 7. the migration a second time: no error, and no index added on any of the three tables
  begin
    select count(*)::int into n from pg_index where indrelid in ('public.board_bells'::regclass, 'public.board_favs'::regclass,
                                                                 'public.board_invites'::regclass);
-- migration again
    select count(*)::int into m from pg_index where indrelid in ('public.board_bells'::regclass, 'public.board_favs'::regclass,
                                                                 'public.board_invites'::regclass);
    if m = n then ok := ok + 1; else problems := problems || ('the second run changed the index count: ' || n || ' -> ' || m)::text; end if;
  exception when others then problems := problems || ('second run: ' || sqlerrm); end;
