-- Checks for the profile_story migration (new look, ticket 82): a member's two answers for introductions, the ticks, and
-- the one read for someone who could introduce two people.
-- The cast, all members: Ana, connected to Sam and to Jo; Ben, connected to Sam only; Cy, connected to Jo, and whose
-- request to Sam still waits; Sam, who writes both answers; Jo, who writes nothing until the last part; Fay, connected
-- to Ana, who writes both answers and then deletes the account.
-- Holds on a database that already has the migration. Nothing here is kept.
-- declare: ana uuid; ben uuid; cy uuid; sam uuid; jo uuid; fay uuid; cl_ana text; cl_ben text; cl_cy text; cl_sam text; cl_jo text; cl_fay text; r record; x jsonb; n int; txt text; w text; t0 timestamptz := '2015-01-01'; s record;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  -- one statement as someone (cl null is a stranger): the rows it touched, or the error's code
  create or replace function pg_temp.zz82_do(cl text, q text) returns text language plpgsql as $zz$
  declare k int; res text;
  begin
    begin
      perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
      if cl is null then set local role anon; else set local role authenticated; end if;
      execute q;
      get diagnostics k = row_count;
      res := k::text;
      reset role;
    exception when others then res := sqlstate; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return res;
  end $zz$;
  -- intro_stories as someone: its rows in the order given, each as [who, good_at, how_got_good], or {"error": <code>}
  create or replace function pg_temp.zz82_intro(cl text, a uuid, b uuid) returns jsonb language plpgsql as $zz$
  declare res jsonb;
  begin
    begin
      perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
      if cl is null then set local role anon; else set local role authenticated; end if;
      select coalesce(jsonb_agg(jsonb_build_array(i.profile_id, i.good_at, i.how_got_good) order by i.n), '[]') into res
      from public.intro_stories(a, b) with ordinality i (profile_id, good_at, how_got_good, n);
      reset role;
    exception when others then res := jsonb_build_object('error', sqlstate); end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return res;
  end $zz$;
  -- the app's save: an upsert of the whole row
  create or replace function pg_temp.zz82_save(cl text, who uuid, good text, how text, good_on boolean, how_on boolean) returns text language sql as $zz$
    select pg_temp.zz82_do(cl, format('insert into public.profile_story (id, good_at, how_got_good, good_at_show, how_got_good_show) values (%L, %L, %L, %L, %L)
      on conflict (id) do update set id = excluded.id, good_at = excluded.good_at, how_got_good = excluded.how_got_good,
        good_at_show = excluded.good_at_show, how_got_good_show = excluded.how_got_good_show', who, good, how, good_on, how_on)) $zz$;

  ana := pg_temp.test_member('zz82.ana', 'Ana', 'Zzstory');
  ben := pg_temp.test_member('zz82.ben', 'Ben', 'Zzstory');
  cy := pg_temp.test_member('zz82.cy', 'Cy', 'Zzstory');
  sam := pg_temp.test_member('zz82.sam', 'Sam', 'Zzstory', p_searchable => true);   -- listed: everyone reads the profile, nobody the answers
  jo := pg_temp.test_member('zz82.jo', 'Jo', 'Zzstory');
  fay := pg_temp.test_member('zz82.fay', 'Fay', 'Zzstory');
  cl_ana := json_build_object('sub', ana, 'role', 'authenticated')::text;
  cl_ben := json_build_object('sub', ben, 'role', 'authenticated')::text;
  cl_cy := json_build_object('sub', cy, 'role', 'authenticated')::text;
  cl_sam := json_build_object('sub', sam, 'role', 'authenticated')::text;
  cl_jo := json_build_object('sub', jo, 'role', 'authenticated')::text;
  cl_fay := json_build_object('sub', fay, 'role', 'authenticated')::text;
  insert into public.connections (requester, addressee, status, source, accepted_at) values
    (ana, sam, 'accepted', 'app', now()), (jo, ana, 'accepted', 'app', now()), (sam, ben, 'accepted', 'app', now()),
    (cy, jo, 'accepted', 'app', now()), (ana, fay, 'accepted', 'app', now());
  insert into public.connections (requester, addressee, status, source) values (cy, sam, 'pending', 'app');

  -- 1. a member's own save, read back by them
  begin
    if pg_temp.zz82_save(cl_sam, sam, E'  \n Listening\u3000 ', E' \t\n\u00a0', true, false) = '1' then ok := ok + 1; else problems := problems || 'Sam''s first save failed'::text; end if;
    perform set_config('request.jwt.claims', cl_sam, true); set local role authenticated;
    select to_jsonb(q) into x from (select id, good_at, how_got_good, good_at_show, how_got_good_show, updated_at from public.profile_story) q;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if x ->> 'id' = sam::text and x ->> 'good_at' = 'Listening' and x -> 'how_got_good' = 'null' and (x ->> 'good_at_show')::boolean
       and not (x ->> 'how_got_good_show')::boolean and (x ->> 'updated_at')::timestamptz = now()
    then ok := ok + 1; else problems := problems || ('Sam reads back: ' || coalesce(x::text, 'nothing')); end if;
    if pg_temp.zz82_save(cl_sam, sam, 'Finding the quiet part', '  Years of
two-line answers  ', true, true) = '1' then ok := ok + 1; else problems := problems || 'Sam''s second save failed'::text; end if;
    select * into s from public.profile_story where id = sam;
    if s.good_at = 'Finding the quiet part' and s.how_got_good = 'Years of
two-line answers' then ok := ok + 1; else problems := problems || format('the second save kept: %s / %s', s.good_at, s.how_got_good); end if;
    if (select count(*) from public.profile_story where id = sam) = 1 then ok := ok + 1; else problems := problems || 'not one row for Sam'::text; end if;
  exception when others then reset role; problems := problems || ('the own save: ' || sqlerrm); end;

  -- 2. 300 characters after trimming, each answer; a 301st is refused and changes nothing
  begin
    for r in select * from (values
      ('300', repeat('a', 300), '1', 300), ('300 with spaces around', '   ' || repeat('b', 300) || E'\n  ', '1', 300),
      ('300 that aren''t plain letters', repeat('é', 299) || '好', '1', 300), ('1', 'c', '1', 1),
      ('301', repeat('d', 301), '23514', null), ('301 with a space inside', repeat('e', 299) || ' f', '23514', null)) v (what, val, answer, len) loop
      foreach w in array array['good_at', 'how_got_good'] loop
        select to_jsonb(q) into x from public.profile_story q where q.id = sam;
        txt := pg_temp.zz82_do(cl_sam, format('update public.profile_story set %I = %L where id = %L', w, r.val, sam));
        select char_length(to_jsonb(q) ->> w) into n from public.profile_story q where q.id = sam;
        if txt = r.answer and n = coalesce(r.len, char_length(x ->> w)) then ok := ok + 1;
        else problems := problems || format('%s, %s characters: answered %s, holds %s', w, r.what, txt, n); end if;
      end loop;
    end loop;
    if pg_temp.zz82_save(cl_ben, ben, null, repeat('g', 301), false, false) = '23514' and not exists (select 1 from public.profile_story where id = ben)
    then ok := ok + 1; else problems := problems || 'a first save with 301 characters was taken'::text; end if;
  exception when others then reset role; problems := problems || ('the length: ' || sqlerrm); end;

  -- 3. the ticks: the time is the database's. The transaction's clock stands still, so an older time is put in by the
  --    table's owner with the trigger off, to tell "kept" from "set again"
  begin
    foreach w in array array['good_at_show', 'how_got_good_show'] loop
      -- off, then on, with another time sent: by the owner, since a member may not send one at all
      execute format('update public.profile_story set %1$I = false where id = $1', w) using sam;
      execute format('select %1$I from public.profile_story where id = $1', w || '_at') into t0 using sam;
      if t0 is null then ok := ok + 1; else problems := problems || (w || ': unticking kept its time'); end if;
      execute format('update public.profile_story set %1$I = true, %2$I = ''2015-01-01'' where id = $1', w, w || '_at') using sam;
      execute format('select %1$I from public.profile_story where id = $1', w || '_at') into t0 using sam;
      if t0 = now() then ok := ok + 1; else problems := problems || format('%s: ticked with a time sent, holds %s', w, t0); end if;
      -- and as the app does it, with no time
      txt := pg_temp.zz82_do(cl_sam, format('update public.profile_story set %I = false where id = %L', w, sam));
      txt := txt || pg_temp.zz82_do(cl_sam, format('update public.profile_story set %I = true where id = %L', w, sam));
      execute format('select %1$I from public.profile_story where id = $1', w || '_at') into t0 using sam;
      if txt = '11' and t0 = now() then ok := ok + 1; else problems := problems || format('%s: ticked by the member, answered %s, holds %s', w, txt, t0); end if;
    end loop;
    alter table public.profile_story disable trigger profile_story_set;
    update public.profile_story set good_at_show_at = '2020-02-02', how_got_good_show_at = '2020-03-03', updated_at = '2020-01-01' where id = sam;
    alter table public.profile_story enable trigger profile_story_set;
    txt := pg_temp.zz82_save(cl_sam, sam, 'Finding the quiet part', 'Years of it', true, true);
    select * into s from public.profile_story where id = sam;
    if txt = '1' and s.good_at_show_at = '2020-02-02' and s.how_got_good_show_at = '2020-03-03' and s.updated_at = now() then ok := ok + 1;
    else problems := problems || format('saved again with both ticks on: answered %s, times %s and %s, updated %s', txt, s.good_at_show_at, s.how_got_good_show_at, s.updated_at); end if;
    update public.profile_story set good_at_show_at = '2015-01-01', how_got_good_show_at = null, updated_at = '2015-01-01' where id = sam;
    select * into s from public.profile_story where id = sam;
    if s.good_at_show_at = '2020-02-02' and s.how_got_good_show_at = '2020-03-03' and s.updated_at = now() then ok := ok + 1;
    else problems := problems || format('a time sent while ticked was taken: %s and %s', s.good_at_show_at, s.how_got_good_show_at); end if;
    txt := pg_temp.zz82_save(cl_sam, sam, 'Finding the quiet part', 'Years of it', false, true);
    select * into s from public.profile_story where id = sam;
    if txt = '1' and s.good_at_show_at is null and s.how_got_good_show_at = '2020-03-03' then ok := ok + 1;
    else problems := problems || format('one unticked: answered %s, times %s and %s', txt, s.good_at_show_at, s.how_got_good_show_at); end if;
    -- a tick with no answer, in a new row that sends a time for each (by the owner), then taken away again
    insert into public.profile_story (id, good_at, good_at_show, good_at_show_at, how_got_good_show_at) values (fay, '  ', true, '2015-01-01', '2015-01-01');
    select * into s from public.profile_story where id = fay;
    if s.good_at is null and s.good_at_show and s.good_at_show_at = now() and not s.how_got_good_show and s.how_got_good_show_at is null then ok := ok + 1;
    else problems := problems || ('a tick with no answer in a new row: ' || to_jsonb(s)::text); end if;
    if pg_temp.zz82_save(cl_fay, fay, null, '', true, true) = '1' then ok := ok + 1; else problems := problems || 'a member''s ticks with no answers were refused'::text; end if;
  exception when others then reset role; problems := problems || ('the ticks: ' || sqlerrm); end;

  -- 4. nobody else, directly: connected (Ana, Ben), asked and waiting (Cy), not connected (Fay), a stranger. Sam's row as it was
  begin
    select to_jsonb(q) into x from public.profile_story q where q.id = sam;
    for r in select * from (values ('Ana', cl_ana), ('Ben', cl_ben), ('Cy', cl_cy), ('Fay', cl_fay), ('a stranger', null)) v (who, cl) loop
      -- a member finds no row; a stranger is refused
      foreach w in array array[format('select id from public.profile_story where id = %L', sam),
                               format('select good_at from public.profile_story where good_at is not null and id <> %L', fay),
                               format('update public.profile_story set good_at = ''Zz82 taken'' where id = %L', sam)] loop
        txt := pg_temp.zz82_do(r.cl, w);
        if txt = (case when r.cl is null then '42501' else '0' end) then ok := ok + 1; else problems := problems || format('%s: %s answered %s', r.who, w, txt); end if;
      end loop;
      foreach w in array array[format('insert into public.profile_story (id, good_at) values (%L, ''Zz82 planted'')', jo),
                               format('delete from public.profile_story where id = %L', sam)] loop
        txt := pg_temp.zz82_do(r.cl, w);
        if txt = '42501' then ok := ok + 1; else problems := problems || format('%s: %s answered %s', r.who, w, txt); end if;
      end loop;
      txt := pg_temp.zz82_save(r.cl, sam, 'Zz82 over it', null, false, false);
      if txt = '42501' then ok := ok + 1; else problems := problems || format('%s: a save over Sam''s row answered %s', r.who, txt); end if;
    end loop;
    -- the member: not onto someone else's id, no delete, and no hand on the times
    foreach w in array array[format('update public.profile_story set id = %L where id = %L', jo, sam), format('delete from public.profile_story where id = %L', sam),
                             format('update public.profile_story set good_at_show_at = now() where id = %L', sam),
                             format('update public.profile_story set how_got_good_show_at = now() where id = %L', sam),
                             format('update public.profile_story set updated_at = now() where id = %L', sam),
                             format('select good_at_show_at from public.profile_story where id = %L', sam)] loop
      txt := pg_temp.zz82_do(cl_sam, w);
      if txt = '42501' then ok := ok + 1; else problems := problems || format('Sam: %s answered %s', w, txt); end if;
    end loop;
    txt := pg_temp.zz82_do(cl_jo, format('insert into public.profile_story (id, good_at_show_at) values (%L, now())', jo));
    if txt = '42501' then ok := ok + 1; else problems := problems || ('Jo: a new row with a time answered ' || txt); end if;
    if (select to_jsonb(q) from public.profile_story q where q.id = sam) = x and not exists (select 1 from public.profile_story where id = jo) then ok := ok + 1;
    else problems := problems || 'a refused write left something behind'::text; end if;
  exception when others then reset role; problems := problems || ('nobody else: ' || sqlerrm); end;

  -- 5. intro_stories: both people or nothing
  begin
    x := jsonb_build_array(jsonb_build_array(sam, 'Finding the quiet part', 'Years of it'), jsonb_build_array(jo, null, null));
    if pg_temp.zz82_intro(cl_ana, sam, jo) = x then ok := ok + 1; else problems := problems || ('Ana, Sam and Jo: ' || pg_temp.zz82_intro(cl_ana, sam, jo)::text); end if;
    if pg_temp.zz82_intro(cl_ana, jo, sam) = jsonb_build_array(x -> 1, x -> 0) then ok := ok + 1;
    else problems := problems || ('Ana, Jo and Sam: ' || pg_temp.zz82_intro(cl_ana, jo, sam)::text); end if;
    for r in select * from (values
      ('Ben, Sam and Jo', cl_ben, sam, jo), ('Ben, Jo and Sam', cl_ben, jo, sam), ('Ben, Sam and Sam', cl_ben, sam, sam), ('Ben, Sam and Ben', cl_ben, sam, ben),
      ('Ben, Ben and Sam', cl_ben, ben, sam), ('Ana, Ana and Sam', cl_ana, ana, sam), ('Ana, Sam and Ana', cl_ana, sam, ana), ('Ana, Sam and Sam', cl_ana, sam, sam),
      ('Ana, Ana and Ana', cl_ana, ana, ana), ('Sam, Sam and Sam', cl_sam, sam, sam),
      ('Cy, whose request to Sam waits, Sam and Jo', cl_cy, sam, jo), ('Cy, Jo and Sam', cl_cy, jo, sam),
      ('Ana, Sam and nobody', cl_ana, sam, null), ('Ana, nobody and Sam', cl_ana, null, sam), ('Ana, nobody twice', cl_ana, null, null),
      ('Ana, Sam and an id that isn''t anyone', cl_ana, sam, gen_random_uuid()),
      ('signed in with no id', '{"role":"authenticated"}', sam, jo)) v (what, cl, a, b) loop
      x := pg_temp.zz82_intro(r.cl, r.a, r.b);
      if x = '[]' then ok := ok + 1; else problems := problems || (r.what || ': ' || x::text); end if;
    end loop;
    if pg_temp.zz82_intro(null, sam, jo) = '{"error": "42501"}' then ok := ok + 1; else problems := problems || 'a stranger could call intro_stories'::text; end if;
    -- hidden while a deletion waits: either of the two, or the one asking. Back again when it's called off
    foreach w in array array[sam::text, jo::text, ana::text] loop
      update public.profiles set deleting_at = now() where id = w::uuid;
      x := pg_temp.zz82_intro(cl_ana, sam, jo);
      update public.profiles set deleting_at = null where id = w::uuid;
      if x = '[]' then ok := ok + 1;
      else problems := problems || format('%s going: %s', case w::uuid when sam then 'Sam' when jo then 'Jo' else 'Ana' end, x); end if;
    end loop;
    if jsonb_array_length(pg_temp.zz82_intro(cl_ana, sam, jo)) = 2 then ok := ok + 1; else problems := problems || 'Sam and Jo don''t come back after a deletion is called off'::text; end if;
  exception when others then reset role; problems := problems || ('intro_stories: ' || sqlerrm); end;

  -- 6. the shape: grants, rules and the function's
  begin
    select string_agg(who || ' ' || p, ', ') into txt from unnest(array['anon', 'authenticated']) who,
      unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) p
    where has_table_privilege(who, 'public.profile_story', p)
       or ((who = 'anon' or p = 'REFERENCES') and p in ('SELECT', 'INSERT', 'UPDATE', 'REFERENCES') and has_any_column_privilege(who, 'public.profile_story', p));
    if txt is null then ok := ok + 1; else problems := problems || ('table grants: ' || txt); end if;
    for r in select * from (values ('SELECT', 'good_at good_at_show how_got_good how_got_good_show id updated_at'), ('INSERT', 'good_at good_at_show how_got_good how_got_good_show id'),
                                   ('UPDATE', 'good_at good_at_show how_got_good how_got_good_show id')) v (p, cols) loop
      select string_agg(a.attname, ' ' order by a.attname::text collate "C") into txt from pg_attribute a
      where a.attrelid = 'public.profile_story'::regclass and a.attnum > 0 and not a.attisdropped
        and a.attname in ('id', 'good_at', 'how_got_good', 'good_at_show', 'how_got_good_show', 'good_at_show_at', 'how_got_good_show_at', 'updated_at')
        and has_column_privilege('authenticated', 'public.profile_story', a.attname, r.p);
      if txt = r.cols then ok := ok + 1; else problems := problems || format('members'' %s: %s', r.p, coalesce(txt, 'none')); end if;
    end loop;
    if (select relrowsecurity from pg_class where oid = 'public.profile_story'::regclass)
       and (select string_agg(p.polcmd::text, '' order by p.polcmd::text collate "C") from pg_policy p where p.polrelid = 'public.profile_story'::regclass) = 'arw'
       and not exists (select 1 from pg_policy p where p.polrelid = 'public.profile_story'::regclass and p.polroles <> array['authenticated'::regrole::oid])
    then ok := ok + 1; else problems := problems || 'the rules on the table aren''t one each to read, add and change, for members'::text; end if;
    if has_function_privilege('authenticated', 'public.intro_stories(uuid, uuid)', 'execute') and not has_function_privilege('anon', 'public.intro_stories(uuid, uuid)', 'execute')
       and not has_function_privilege('authenticated', 'private.profile_story_set()', 'execute') and not has_function_privilege('anon', 'private.profile_story_set()', 'execute')
    then ok := ok + 1; else problems := problems || 'the functions'' grants'::text; end if;
  exception when others then problems := problems || ('the shape: ' || sqlerrm); end;

  -- 7. an account deleted, as account-delete does it: the row goes, and nobody else's does. Ana, still connected to Sam
  --    and once connected to Fay, gets nothing for the two
  begin
    if pg_temp.zz82_save(cl_fay, fay, 'Zz82 Fay good', 'Zz82 Fay how', true, true) = '1' and jsonb_array_length(pg_temp.zz82_intro(cl_ana, sam, fay)) = 2 then ok := ok + 1;
    else problems := problems || 'setup: Fay''s answers before the deletion'::text; end if;
    perform public.prepare_account_delete(fay);
    delete from auth.users where id = fay;
    if exists (select 1 from public.profiles where id = fay and deleted_at is not null) and not exists (select 1 from public.profile_story where id = fay)
       and exists (select 1 from public.profile_story where id = sam)
    then ok := ok + 1; else problems := problems || 'after the deletion: Fay''s row is still there, or Sam''s went'::text; end if;
    if pg_temp.zz82_intro(cl_ana, sam, fay) = '[]' then ok := ok + 1; else problems := problems || 'a former member is answered for'::text; end if;
    if (select fr.action from private.former_member_rules fr where fr.tbl = 'public.profile_story' and fr.col = 'id') = 'delete' then ok := ok + 1;
    else problems := problems || 'former_member_rules: no delete rule for profile_story'::text; end if;
  exception when others then reset role; problems := problems || ('the deletion: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
