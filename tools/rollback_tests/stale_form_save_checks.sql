-- Checks for the stale_form_save migration (hidden events 10): an event or series form opened before someone else's
-- change can't save over it, and nothing that saves without naming a version is refused.
-- The cast: Zzhb Main with its admins Ada, Ben and Hal; Oto, an organizer of its events who isn't an admin; Una, a member
-- who runs nothing; Sol, his business's only admin. Hal and Sol delete their accounts.
-- pg_temp.zzhb(member, sql) runs one statement as that member (their claims, role authenticated) and answers how many
-- rows it changed, or the refusal. As the owner, with no member behind the call: people, organizers and answers that set
-- the scene, the nightly job, the deletions' database step, and reading results.
-- Two saves at the same moment need two connections, so they aren't tried here.
-- declare: a uuid; b uuid; o uuid; un uuid; hal uuid; sol uuid; bz uuid; bs uuid; ev uuid; ev2 uuid; ev_h uuid; ev_s uuid; sr uuid; s2 uuid; sh uuid; ss uuid; n1 uuid; n2 uuid; nd uuid; nl uuid; was int; stale text := 'FS409 changed since it was opened'; r record; cnt int; st text; bad text; fp text; fp2 text; cols text;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  create or replace function pg_temp.zzhb(p uuid, q text) returns text language plpgsql as $zz$
  declare k int; said text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
    set local role authenticated;
    if current_user <> 'authenticated' or (select auth.uid()) is distinct from p then raise exception 'zzhb: not run as the member'; end if;
    begin execute q; get diagnostics k = row_count; said := k::text;
    exception when others then said := sqlstate || ' ' || sqlerrm; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return said;
  end $zz$;

  -- an expression read from one event or series, as it is at that moment: a subquery beside a call sees the row as it was
  -- before the statement began
  create or replace function pg_temp.zzhb_is(t text, i uuid, x text) returns text language plpgsql volatile as $zz$
  declare said text;
  begin
    execute format('select concat_ws('''', %s) from public.%I where id = %L', x, t, i) into said;
    return said;
  end $zz$;

  -- 1. the two columns, the function and the two triggers
  select count(*) into cnt from information_schema.columns c where c.table_schema = 'public' and c.table_name in ('events', 'event_series')
    and c.column_name = 'rev' and c.data_type = 'integer' and c.is_nullable = 'YES' and c.column_default is null;
  if cnt = 2 then ok := ok + 1; else problems := problems || format('%s of the 2 rev columns are there, nullable and with no default', cnt); end if;
  select count(*) into cnt from pg_trigger g join pg_proc p on p.oid = g.tgfoid
  where (g.tgrelid, g.tgname) in (('public.events'::regclass, 'events_stale_save'), ('public.event_series'::regclass, 'series_stale_save')) and g.tgenabled <> 'D'
    and pg_get_triggerdef(g.oid) like '%BEFORE UPDATE ON %FOR EACH ROW%refuse_stale_save()'
    and not has_function_privilege('anon', p.oid, 'execute') and not has_function_privilege('authenticated', p.oid, 'execute');
  if cnt = 2 then ok := ok + 1; else problems := problems || format('%s of the 2 triggers are there, before every update, their function nobody''s to call', cnt); end if;

  -- 2. who holds the column: whoever reads the others reads it; members name it in an update, nobody in an insert
  select string_agg(t || ' ' || rl, ', ') into bad from unnest(array['public.events', 'public.event_series']) t, unnest(array['anon', 'authenticated', 'service_role']) rl
  where has_column_privilege(rl, t, 'title', 'SELECT') is distinct from has_column_privilege(rl, t, 'rev', 'SELECT');
  if bad is null then ok := ok + 1; else problems := problems || format('reads the title and not rev, or rev and not the title: %s', bad); end if;
  select string_agg(t || ' ' || rl, ', ') into bad from unnest(array['public.events', 'public.event_series']) t, unnest(array['anon', 'authenticated']) rl
  where has_column_privilege(rl, t, 'rev', 'UPDATE') is distinct from (rl = 'authenticated') or has_column_privilege(rl, t, 'rev', 'INSERT');
  if bad is null then ok := ok + 1; else problems := problems || format('who may write rev is wrong: %s', bad); end if;

  -- people, made through the real doors
  a := pg_temp.test_member('zzhb.a', 'Ada', p_business => 'Zzhb Main');
  select business_id into bz from public.business_members where profile_id = a;
  sol := pg_temp.test_member('zzhb.sol', 'Sol', p_business => 'Zzhb Solo');
  select business_id into bs from public.business_members where profile_id = sol;
  b := pg_temp.test_member('zzhb.b', 'Ben'); o := pg_temp.test_member('zzhb.o', 'Oto');
  un := pg_temp.test_member('zzhb.un', 'Una'); hal := pg_temp.test_member('zzhb.hal', 'Hal');
  insert into public.business_members (business_id, profile_id, role) values (bz, b, 'admin'), (bz, hal, 'admin');   -- as after accepted invites

  -- 3. a member's insert: as before, with no version on the new row; one that names rev is refused
  st := pg_temp.zzhb(a, format($q$insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility) values
    (%1$L, %2$L, 'Zzhb dinner', now() + interval '7 days', 'Pacific/Auckland', 'Lima', 'public'),
    (%1$L, %2$L, 'Zzhb second', now() + interval '8 days', 'Pacific/Auckland', 'Lima', 'members')$q$, a, bz));
  select id into ev from public.events where business_id = bz and title = 'Zzhb dinner' and rev is null;
  select id into ev2 from public.events where business_id = bz and title = 'Zzhb second' and rev is null;
  if st = '2' and ev is not null and ev2 is not null then ok := ok + 1; else raise exception 'an admin''s new events: %', st; end if;
  st := pg_temp.zzhb(a, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, city, visibility)
    values (%L, %L, 'Zzhb weekly', 'Pacific/Auckland', '19:00', current_date - 7, 'Lima', 'members')$q$, bz, a));
  select id into sr from public.event_series where business_id = bz and title = 'Zzhb weekly' and rev is null;
  select count(*) into cnt from public.events where series_id = sr and rev is null;
  if st = '1' and sr is not null and cnt >= 7 and not exists (select 1 from public.events where series_id = sr and rev is not null) then ok := ok + 1;
  else raise exception 'an admin''s new series: %, % nights', st, cnt; end if;
  st := pg_temp.zzhb(a, format($q$insert into public.events (host_id, business_id, title, starts_at, timezone, rev) values (%L, %L, 'Zzhb planted', now() + interval '7 days', 'UTC', 7)$q$, a, bz));
  if st like '42501 %' then ok := ok + 1; else problems := problems || format('a new event that names rev: %s', st); end if;
  st := pg_temp.zzhb(a, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, rev) values (%L, %L, 'Zzhb planted', 'UTC', '19:00', current_date + 7, 7)$q$, bz, a));
  if st like '42501 %' then ok := ok + 1; else problems := problems || format('a new series that names rev: %s', st); end if;
  insert into public.event_organizers (event_id, profile_id, added_by) values (ev, o, a), (ev2, o, a);

  -- 4. two saves from the same version. First from a row with none, as every row is when this lands: once, and the next
  -- save that says "none" is refused. Then from a version. The first save of each pair passes, the second writes nothing
  st := concat_ws('|', pg_temp.zzhb(a, format('update public.events set title = %L, address = %L, rev = null where id = %L', 'Zzhb dinner 1', '1 Zz St', ev)),
    pg_temp.zzhb_is('events', ev, $x$rev$x$), pg_temp.zzhb(o, format('update public.events set title = %L, address = null, rev = null where id = %L', 'Zzhb over it', ev)),
    pg_temp.zzhb_is('events', ev, $x$title || ' ' || address || ' ' || rev$x$));
  if st = '1|1|' || stale || '|Zzhb dinner 1 1 Zz St 1' then ok := ok + 1; else problems := problems || format('an event with no version, saved twice from none: %s', st); end if;
  st := concat_ws('|', pg_temp.zzhb(o, format('update public.events set title = %L, rev = 1 where id = %L', 'Zzhb dinner 2', ev)),
    pg_temp.zzhb_is('events', ev, $x$rev$x$), pg_temp.zzhb(a, format('update public.events set title = %L, rev = 1 where id = %L', 'Zzhb over it', ev)),
    pg_temp.zzhb_is('events', ev, $x$title || ' ' || rev$x$));
  if st = '1|2|' || stale || '|Zzhb dinner 2 2' then ok := ok + 1; else problems := problems || format('two saves of an event from the same version: %s', st); end if;
  -- the version only has to differ: one the row hasn't reached, or none again, is refused too; so is a stale save that
  -- would change nothing
  st := concat_ws('|', pg_temp.zzhb(a, format('update public.events set title = %L, rev = 9 where id = %L', 'Zzhb over it', ev)),
    pg_temp.zzhb(a, format('update public.events set title = %L, rev = null where id = %L', 'Zzhb over it', ev)),
    pg_temp.zzhb(a, format('update public.events set title = title, rev = 1 where id = %L', ev)), pg_temp.zzhb_is('events', ev, $x$title || ' ' || rev$x$));
  if st = stale || '|' || stale || '|' || stale || '|Zzhb dinner 2 2' then ok := ok + 1; else problems := problems || format('other wrong versions of an event: %s', st); end if;
  -- the series, by two admins; a refused save leaves its nights alone
  st := concat_ws('|', pg_temp.zzhb(a, format('update public.event_series set title = %L, rev = null where id = %L', 'Zzhb weekly 1', sr)), pg_temp.zzhb_is('event_series', sr, $x$rev$x$));
  select string_agg(id || ' ' || title || ' ' || coalesce(rev::text, '-'), ',' order by id) into fp from public.events where series_id = sr;
  st := concat_ws('|', st, pg_temp.zzhb(b, format('update public.event_series set title = %L, rev = null where id = %L', 'Zzhb over it', sr)),
    pg_temp.zzhb_is('event_series', sr, $x$title || ' ' || rev$x$));
  if st = '1|1|' || stale || '|Zzhb weekly 1 1' then ok := ok + 1; else problems := problems || format('a series with no version, saved twice from none: %s', st); end if;
  select string_agg(id || ' ' || title || ' ' || coalesce(rev::text, '-'), ',' order by id) into fp2 from public.events where series_id = sr;
  if fp = fp2 then ok := ok + 1; else problems := problems || 'a refused save of a series changed its nights'::text; end if;
  st := concat_ws('|', pg_temp.zzhb(b, format('update public.event_series set title = %L, rev = 1 where id = %L', 'Zzhb weekly 2', sr)), pg_temp.zzhb_is('event_series', sr, $x$rev$x$),
    pg_temp.zzhb(a, format('update public.event_series set title = %L, rev = 1 where id = %L', 'Zzhb over it', sr)), pg_temp.zzhb_is('event_series', sr, $x$title || ' ' || rev$x$));
  if st = '1|2|' || stale || '|Zzhb weekly 2 2' then ok := ok + 1; else problems := problems || format('two saves of a series from the same version: %s', st); end if;
  -- someone who may not edit them changes no row, whatever version they name, as before
  st := concat_ws('|', pg_temp.zzhb(un, format('update public.events set title = %L, rev = 1 where id = %L', 'Zzhb taken', ev)), pg_temp.zzhb(un, format('update public.event_series set title = %L, rev = 1 where id = %L', 'Zzhb taken', sr)));
  if st = '0|0' then ok := ok + 1; else problems := problems || format('a member who runs nothing: %s', st); end if;

  -- 5. a save that names no version is never refused, and moves the counter when it changed something; one that changes
  -- nothing leaves it, with a version or without
  st := concat_ws('|', pg_temp.zzhb(a, format('update public.events set title = %L where id = %L', 'Zzhb dinner 3', ev)), pg_temp.zzhb_is('events', ev, $x$rev$x$),
    pg_temp.zzhb(o, format('update public.events set venue = %L where id = %L', 'Zz Hall', ev)), pg_temp.zzhb_is('events', ev, $x$rev$x$),
    pg_temp.zzhb(o, format('update public.events set title = title, venue = venue, links = links, starts_at = starts_at where id = %L', ev)), pg_temp.zzhb_is('events', ev, $x$rev$x$),
    pg_temp.zzhb(o, format('update public.events set title = title, rev = 4 where id = %L', ev)), pg_temp.zzhb_is('events', ev, $x$rev$x$));
  if st = '1|3|1|4|1|4|1|4' then ok := ok + 1; else problems := problems || format('saves of an event that name no version, or change nothing: %s', st); end if;
  st := concat_ws('|', pg_temp.zzhb(a, format('update public.event_series set title = %L where id = %L', 'Zzhb weekly 3', sr)), pg_temp.zzhb_is('event_series', sr, $x$rev$x$),
    pg_temp.zzhb(b, format('update public.event_series set title = title, links = links where id = %L', sr)), pg_temp.zzhb_is('event_series', sr, $x$rev$x$),
    pg_temp.zzhb(b, format('update public.event_series set title = title, rev = 3 where id = %L', sr)), pg_temp.zzhb_is('event_series', sr, $x$rev$x$));
  if st = '1|3|1|3|1|3' then ok := ok + 1; else problems := problems || format('saves of a series that name no version, or change nothing: %s', st); end if;

  -- 6. a series edit and its nights. n1 has an answer, so it is kept and rewritten; nd was edited on its own; n2 has
  -- nothing, so it is made again under a new id
  select x.i[1], x.i[2], x.i[3] into n1, nd, n2 from (select array_agg(id order by occurs_on) as i from public.events where series_id = sr and occurs_on > current_date + 1) x;
  if n2 is null then raise exception 'the series has fewer than three nights to come'; end if;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n1, un, 'going', 'public');
  st := pg_temp.zzhb(a, format('update public.events set title = %L, detached = true where id = %L', 'Zzhb on its own', nd));
  select rev into was from public.events where id = n1;
  select rev into cnt from public.events where id = nd;
  st := concat_ws('|', st, pg_temp.zzhb(b, format('update public.event_series set title = %L, start_time = %L where id = %L', 'Zzhb weekly 4', '20:00', sr)),
    pg_temp.zzhb_is('events', n1, format($x$title || ' ' || (rev = coalesce(%s, 0) + 1)$x$, coalesce(was::text, 'null'))),
    pg_temp.zzhb(a, format('update public.events set title = %L, detached = true, rev = %s where id = %L', 'Zzhb over it', coalesce(was::text, 'null'), n1)),
    pg_temp.zzhb_is('events', n1, $x$title$x$));
  if st = '1|1|Zzhb weekly 4 true|' || stale || '|Zzhb weekly 4' then ok := ok + 1; else problems := problems || format('a night a series edit rewrote, then saved from before it: %s', st); end if;
  st := pg_temp.zzhb(a, format('update public.events set title = %L, detached = true, rev = null where id = %L', 'Zzhb over it', n2));
  if st = '0' and not exists (select 1 from public.events where id = n2) then ok := ok + 1; else problems := problems || format('a night a series edit removed, then saved: %s', st); end if;
  st := pg_temp.zzhb(a, format('update public.events set title = %L, rev = %s where id = %L', 'Zzhb on its own 2', cnt, nd));
  if st = '1' and (select rev from public.events where id = nd) = cnt + 1 then ok := ok + 1; else problems := problems || format('a night edited on its own, open during a series edit: %s', st); end if;
  -- a series saved with nothing changed leaves a kept night's version, so a form open on it still saves
  select rev into was from public.events where id = n1;
  st := concat_ws('|', pg_temp.zzhb(b, format('update public.event_series set title = title where id = %L', sr)), pg_temp.zzhb_is('events', n1, format($x$rev = %s$x$, coalesce(was::text, 'null'))),
    pg_temp.zzhb(a, format('update public.events set venue = %L, rev = %s where id = %L', 'Zz Room', was, n1)));
  if st = '1|t|1' then ok := ok + 1; else problems := problems || format('a kept night after a series save that changed nothing: %s', st); end if;

  -- 7. cancel, bring back and "End series", as the app sends them; a form open since before each is refused
  select rev into was from public.events where id = ev2;
  st := concat_ws('|', pg_temp.zzhb(o, format('update public.events set cancelled = true where id = %L', ev2)), pg_temp.zzhb_is('events', ev2, format($x$cancelled || ' ' || (rev - coalesce(%s, 0))$x$, coalesce(was::text, 'null'))),
    pg_temp.zzhb(a, format('update public.events set title = title, rev = %s where id = %L', coalesce(was::text, 'null'), ev2)),
    pg_temp.zzhb(o, format('update public.events set cancelled = false where id = %L', ev2)), pg_temp.zzhb_is('events', ev2, format($x$cancelled || ' ' || (rev - coalesce(%s, 0))$x$, coalesce(was::text, 'null'))));
  if st = '1|true 1|' || stale || '|1|false 2' then ok := ok + 1; else problems := problems || format('cancel and bring back: %s', st); end if;
  select rev into was from public.events where id = n1;
  select rev into cnt from public.event_series where id = sr;
  st := concat_ws('|', pg_temp.zzhb(a, format('update public.event_series set ends_on = current_date where id = %L', sr)), pg_temp.zzhb_is('event_series', sr, format($x$rev - %s$x$, cnt)),
    pg_temp.zzhb_is('events', n1, format($x$cancelled || ' ' || (rev > %s)$x$, coalesce(was::text, 'null'))), pg_temp.zzhb(b, format('update public.event_series set title = %L, ends_on = null, rev = %s where id = %L', 'Zzhb over it', cnt, sr)),
    pg_temp.zzhb_is('event_series', sr, $x$title || ' ' || (ends_on is not null)$x$));
  if st = '1|1|true true|' || stale || '|Zzhb weekly 4 true' then ok := ok + 1; else problems := problems || format('ending a series: %s', st); end if;

  -- 8. a change of host alone. Ada hands on a night of a series, so the series and its nights go too: first while it has
  -- no version, then back once it has one. Every night keeps its id and version, the ones nobody answered included
  st := pg_temp.zzhb(a, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, city, visibility)
    values (%L, %L, 'Zzhb handed', 'Pacific/Auckland', '19:00', current_date + 7, 'Lima', 'members')$q$, bz, a));
  select id into s2 from public.event_series where business_id = bz and title = 'Zzhb handed';
  for r in select * from (values (1, 'with no version', a, b), (2, 'with one', b, a)) v(k, label, from_, to_) order by k loop
    if r.k = 2 then st := pg_temp.zzhb(b, format('update public.event_series set description = %L where id = %L', 'Zzhb', s2)); end if;
    select string_agg(id || ' ' || coalesce(rev::text, '-'), ',' order by id), min(id::text)::uuid, count(*) into fp, nl, cnt from public.events where series_id = s2;
    select rev into was from public.event_series where id = s2;
    st := st || '|' || pg_temp.zzhb(r.from_, format('select public.event_hand_on(%L, %L)', nl, r.to_));
    select string_agg(id || ' ' || coalesce(rev::text, '-'), ',' order by id) into fp2 from public.events where series_id = s2;
    if st = '1|1' and cnt >= 7 and fp = fp2 and (select host_id = r.to_ and rev is not distinct from was and (was is null) = (r.k = 1) from public.event_series where id = s2)
       and (select count(*) from public.events where series_id = s2 and host_id = r.to_) = cnt then ok := ok + 1;
    else problems := problems || format('a series %s handed on: %s, %s nights, the same nights: %s', r.label, st, cnt, fp = fp2); end if;
  end loop;
  -- an event of its own: the host moves, the version stays, and a form open since before still saves
  select rev into was from public.events where id = ev;
  st := concat_ws('|', pg_temp.zzhb(a, format('select public.event_hand_on(%L, %L)', ev, b)), pg_temp.zzhb_is('events', ev, format($x$host_id = %L::uuid and rev = %s$x$, b, coalesce(was::text, 'null'))),
    pg_temp.zzhb(o, format('update public.events set title = %L, rev = %s where id = %L', 'Zzhb dinner 4', was, ev)));
  if st = '1|t|1' then ok := ok + 1; else problems := problems || format('an event handed on: %s', st); end if;

  -- 9. account deletion's database step. Hal hosts a series and an event of a business with other admins: both change host
  -- and nothing else. Sol's business has no other admin: what he hosts is cancelled, which counts as a change
  bad := '';
  for r in select * from (values (hal, bz), (sol, bs)) v(p, biz) loop
    st := concat_ws('|', pg_temp.zzhb(r.p, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, city, visibility)
        values (%L, %L, 'Zzhb leaver', 'Pacific/Auckland', '19:00', current_date + 7, 'Lima', 'members')$q$, r.biz, r.p)),
      pg_temp.zzhb(r.p, format($q$insert into public.events (host_id, business_id, title, starts_at, timezone, city) values (%L, %L, 'Zzhb leaver one', now() + interval '9 days', 'Pacific/Auckland', 'Lima')$q$, r.p, r.biz)));
    if st <> '1|1' then bad := bad || ' ' || st; end if;
  end loop;
  if bad <> '' then raise exception 'the deletions have nothing to go on with:%', bad; end if;
  select id into sh from public.event_series where business_id = bz and title = 'Zzhb leaver';
  select id into ss from public.event_series where business_id = bs and title = 'Zzhb leaver';
  select id into ev_h from public.events where business_id = bz and title = 'Zzhb leaver one';
  select id into ev_s from public.events where business_id = bs and title = 'Zzhb leaver one';
  st := pg_temp.zzhb(hal, format('update public.events set venue = %L where id = %L', 'Zz Hall', ev_h));   -- so this one has a version
  select string_agg(id || ' ' || coalesce(rev::text, '-'), ',' order by id) into fp from public.events where series_id = sh or id = ev_h;
  select string_agg(id::text, ',' order by id) into fp2 from public.events where series_id = ss or id = ev_s;
  begin delete from auth.users where id = hal; exception when others then bad := bad || ' Hal: ' || sqlerrm || ';'; end;
  begin delete from auth.users where id = sol; exception when others then bad := bad || ' Sol: ' || sqlerrm || ';'; end;
  perform set_config('request.jwt.claims', '{}', true);
  if bad = '' and (select host_id in (a, b) and rev is null from public.event_series where id = sh) and not exists (select 1 from public.events where (series_id = sh or id = ev_h) and (host_id not in (a, b) or cancelled))
     and fp = (select string_agg(id || ' ' || coalesce(rev::text, '-'), ',' order by id) from public.events where series_id = sh or id = ev_h) then ok := ok + 1;
  else problems := problems || format('an admin''s account deleted:%s the nights or versions of what they hosted changed', bad); end if;
  if bad = '' and fp2 = (select string_agg(id::text, ',' order by id) from public.events where series_id = ss or id = ev_s) and (select rev is null from public.event_series where id = ss)
     and not exists (select 1 from public.events where (series_id = ss or id = ev_s) and not (cancelled and rev is not distinct from 1)) then ok := ok + 1;
  else problems := problems || format('an only admin''s account deleted:%s their nights changed id, or weren''t cancelled with one change', bad); end if;

  -- 10. the nightly job: a night that is missing comes back with no version; the others keep theirs
  select id into nl from public.events where series_id = s2 order by occurs_on desc limit 1;
  delete from public.events where id = nl;
  select string_agg(id || ' ' || coalesce(rev::text, '-'), ',' order by id), count(*) into fp, cnt from public.events where series_id = s2;
  perform private.fill_all_series();
  select string_agg(id || ' ' || coalesce(rev::text, '-'), ',' order by id) into fp2 from public.events where series_id = s2 and position(id::text in fp) > 0;
  if fp = fp2 and (select count(*) from public.events where series_id = s2) = cnt + 1 and (select count(*) from public.events where series_id = s2 and position(id::text in fp) = 0 and rev is null) = 1 then ok := ok + 1;
  else problems := problems || format('the nightly job: %s nights, then %s', cnt, (select count(*) from public.events where series_id = s2)); end if;

  -- 11. everyone who read the two tables still does: members with every column, a stranger with the columns they hold on
  -- an event for anyone, the service role where it reads them
  st := concat_ws('|', pg_temp.zzhb(un, format('select * from public.events where id = %L', ev)), pg_temp.zzhb(un, format('select * from public.event_series where id = %L', s2)),
    pg_temp.zzhb(a, format('update public.events set venue = venue where id = %L returning *', ev)));
  if st = '1|1|1' then ok := ok + 1; else problems := problems || format('a member reads every column: %s', st); end if;
  select string_agg(quote_ident(column_name), ', ') into cols from information_schema.columns
  where table_schema = 'public' and table_name = 'events' and has_column_privilege('anon', 'public.events', column_name::text, 'SELECT');
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin execute format('select %s from public.events where id = %L', cols, ev); get diagnostics cnt = row_count; st := cnt::text;
  exception when others then st := sqlstate || ' ' || sqlerrm; end;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if st = '1' and cols like '%rev%' and cols like '%title%' and cols not like '%address%' then ok := ok + 1; else problems := problems || format('a stranger reads an event for anyone: %s (%s)', st, cols); end if;
  for r in select * from (values ('events', ev), ('event_series', s2)) v(tbl, id) loop
    if has_column_privilege('service_role', 'public.' || r.tbl, 'title', 'SELECT') then
      perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
      set local role service_role;
      begin execute format('select * from public.%I where id = %L', r.tbl, r.id); get diagnostics cnt = row_count; st := cnt::text;
      exception when others then st := sqlstate || ' ' || sqlerrm; end;
      reset role;
      perform set_config('request.jwt.claims', '{}', true);
      if st = '1' then ok := ok + 1; else problems := problems || format('the service role reads %s: %s', r.tbl, st); end if;
    else skipped := skipped || format('the service role doesn''t read %s here', r.tbl); end if;
  end loop;

  -- 12. beside hidden events 09. Oto opens the form, an admin hides the event, Oto saves the old "anyone": told it
  -- changed, and it stays hidden. From a fresh copy, opening it up is still only an admin's
  select rev into was from public.events where id = ev;
  st := concat_ws('|', pg_temp.zzhb(b, format('update public.events set visibility = %L, rev = %s where id = %L', 'hidden', was, ev)),
    pg_temp.zzhb(o, format('update public.events set address = %L, visibility = %L, rev = %s where id = %L', '2 Zz St', 'public', was, ev)),
    pg_temp.zzhb(o, format('update public.events set address = %L, visibility = %L, rev = %s where id = %L', '2 Zz St', 'public', was + 1, ev)),
    pg_temp.zzhb(o, format('update public.events set address = %L, visibility = %L, rev = %s where id = %L', '2 Zz St', 'hidden', was + 1, ev)),
    pg_temp.zzhb_is('events', ev, format($x$visibility || ' ' || address || ' ' || (rev - %s)$x$, coalesce(was::text, 'null'))));
  if st = '1|' || stale || '|42501 only an admin changes who sees a hidden event|1|hidden 2 Zz St 2' then ok := ok + 1; else problems := problems || format('an organizer''s old form over an admin''s "only people invited": %s', st); end if;
