-- Checks for the hidden_admin_only migration (hidden events 09): only an admin of the business changes who sees a hidden
-- event, and leaving a team ends the person's "I'm a regular" on that business's hidden series.
-- The cast: Zzha Main with its admins Ada and Abe; three organizers of its events who aren't its admins: Oto (not on the
-- team), Tess (on the team) and Xia (admin of Zzha Other); Una, a member who runs nothing. For the ticks: Lea leaves the
-- team and Rem is taken off it, invited to nothing; Ivo has an invite in the app; Gia and Dee joined as email guests
-- (Gia's sign-up recorded the invite, Dee has a door kept with her id); Kai stays on the team; Rex is a regular who was
-- never on it; Hal, an admin, and Sol, his business's only one, delete their accounts.
-- pg_temp.zzha(member, sql) runs one statement as that member (their claims, role authenticated) and answers how many
-- rows it changed, or the refusal. As the owner, with no member behind the call: people, invites, answers and organizers
-- that set the scene, the nightly job, the deletions' database step, and reading results.
-- declare: a uuid; a2 uuid; o uuid; t uuid; x uuid; un uuid; bz uuid; bx uuid; bs uuid; lea uuid; rem uuid; ivo uuid; gia uuid; dee uuid; kai uuid; rex uuid; hal uuid; sol uuid; ev_n uuid; ev_f uuid; ev_m uuid; ev_p uuid; ev_e uuid; ev_s uuid; ev_l uuid; sr uuid; sh uuid; sh2 uuid; so uuid; sc uuid; sx uuid; n1 uuid; n2 uuid; nl uuid; gi uuid; gi2 uuid; refused text := '42501 only an admin changes who sees a hidden event'; j jsonb; r record; q record; cnt int; txt text; st text; bad text; fp text;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  create or replace function pg_temp.zzha(p uuid, q text) returns text language plpgsql as $zz$
  declare k int; said text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
    set local role authenticated;
    if current_user <> 'authenticated' or (select auth.uid()) is distinct from p then raise exception 'zzha: not run as the member'; end if;
    begin execute q; get diagnostics k = row_count; said := k::text;
    exception when others then said := sqlstate || ' ' || sqlerrm; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return said;
  end $zz$;
  -- an event's two settings, as stored
  create or replace function pg_temp.zzha_set(e uuid) returns text language sql as $zz$
    select v.visibility || ' ' || coalesce(v.email_guests::text, 'unset') from public.events v where v.id = e;
  $zz$;
  -- the two settings put back as they were, with no member behind the call
  create or replace function pg_temp.zzha_put(e uuid, was text) returns void language sql as $zz$
    update public.events set visibility = split_part(was, ' ', 1), email_guests = nullif(split_part(was, ' ', 2), 'unset')::boolean where id = e;
  $zz$;
  -- which of the test's series someone is a regular of
  create or replace function pg_temp.zzha_ticks(p uuid) returns text language sql as $zz$
    select coalesce(string_agg(replace(s.title, 'Zzha ', ''), ', ' order by s.title), 'none')
    from public.series_regulars sr join public.event_series s on s.id = sr.series_id where sr.profile_id = p;
  $zz$;

  -- people, made through the real doors
  a := pg_temp.test_member('zzha.a', 'Ada', p_business => 'Zzha Main');
  select business_id into bz from public.business_members where profile_id = a;
  x := pg_temp.test_member('zzha.x', 'Xia', p_business => 'Zzha Other');
  select business_id into bx from public.business_members where profile_id = x;
  sol := pg_temp.test_member('zzha.sol', 'Sol', p_business => 'Zzha Solo');
  select business_id into bs from public.business_members where profile_id = sol;
  a2 := pg_temp.test_member('zzha.a2', 'Abe'); o := pg_temp.test_member('zzha.o', 'Oto'); t := pg_temp.test_member('zzha.t', 'Tess');
  un := pg_temp.test_member('zzha.un', 'Una'); lea := pg_temp.test_member('zzha.lea', 'Lea'); rem := pg_temp.test_member('zzha.rem', 'Rem');
  ivo := pg_temp.test_member('zzha.ivo', 'Ivo'); gia := pg_temp.test_member('zzha.gia', 'Gia'); dee := pg_temp.test_member('zzha.dee', 'Dee');
  kai := pg_temp.test_member('zzha.kai', 'Kai'); rex := pg_temp.test_member('zzha.rex', 'Rex'); hal := pg_temp.test_member('zzha.hal', 'Hal');
  insert into public.business_members (business_id, profile_id, role) values (bz, a2, 'admin'), (bz, hal, 'admin'), (bz, t, 'team'), (bz, lea, 'team'),
    (bz, rem, 'team'), (bz, ivo, 'team'), (bz, gia, 'team'), (bz, dee, 'team'), (bz, kai, 'team');   -- as after accepted invites

  -- 1. the trigger and the two functions
  if exists (select 1 from pg_trigger g where g.tgrelid = 'public.events'::regclass and g.tgname = 'events_who_sees_admin_only' and g.tgenabled <> 'D'
             and pg_get_triggerdef(g.oid) like '%BEFORE UPDATE OF visibility, email_guests%FOR EACH ROW%events_who_sees_admin_only()')
  then ok := ok + 1; else problems := problems || 'the trigger events_who_sees_admin_only is missing or not as it should be'::text; end if;
  select count(*) into cnt from pg_proc p where p.pronamespace = 'private'::regnamespace and p.proname in ('events_who_sees_admin_only', 'team_place_end')
    and p.prosecdef and array_to_string(p.proconfig, ',') like 'search_path=%' and not has_function_privilege('anon', p.oid, 'execute')
    and not has_function_privilege('authenticated', p.oid, 'execute');
  if cnt = 2 then ok := ok + 1; else problems := problems || format('%s of the 2 functions are security definer, with a search path and nobody''s to call', cnt); end if;

  -- 2. who changes the settings. Ada makes the events: hidden with the setting empty, hidden in the app only, all
  -- members, anyone
  st := pg_temp.zzha(a, format($q$insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests) values
    (%1$L, %2$L, 'Zzha unset', now() + interval '7 days', 'Pacific/Auckland', 'Lima', 'hidden', null),
    (%1$L, %2$L, 'Zzha app only', now() + interval '8 days', 'Pacific/Auckland', 'Lima', 'hidden', false),
    (%1$L, %2$L, 'Zzha members', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'members', null),
    (%1$L, %2$L, 'Zzha public', now() + interval '10 days', 'Pacific/Auckland', 'Lima', 'public', null)$q$, a, bz));
  if st <> '4' then raise exception 'an admin couldn''t make the events: %', st; end if;
  select id into ev_n from public.events where business_id = bz and title = 'Zzha unset';
  select id into ev_f from public.events where business_id = bz and title = 'Zzha app only';
  select id into ev_m from public.events where business_id = bz and title = 'Zzha members';
  select id into ev_p from public.events where business_id = bz and title = 'Zzha public';
  insert into public.event_organizers (event_id, profile_id, added_by) select e, p, a from unnest(array[ev_n, ev_f, ev_m, ev_p]) e, unnest(array[o, t, x]) p;
  -- each change on its own: the event, what is set, and what it holds after an admin's save. Then put back by the owner
  for r in select * from (values ('hidden to all members', ev_n, $q$visibility = 'members'$q$, 'members unset'), ('hidden to anyone', ev_n, $q$visibility = 'public'$q$, 'public unset'),
      ('opened, both values sent', ev_f, $q$visibility = 'members', email_guests = null$q$, 'members unset'), ('members to hidden', ev_m, $q$visibility = 'hidden'$q$, 'hidden unset'),
      ('members to hidden, both values sent', ev_m, $q$visibility = 'hidden', email_guests = true$q$, 'hidden true'), ('public to hidden', ev_p, $q$visibility = 'hidden', email_guests = false$q$, 'hidden false'),
      ('empty to app only', ev_n, $q$email_guests = false$q$, 'hidden false'), ('app only to true', ev_f, $q$email_guests = true$q$, 'hidden true'),
      ('app only to empty', ev_f, $q$email_guests = null$q$, 'hidden unset'), ('a title beside it', ev_n, $q$title = 'Zzha taken', visibility = 'members'$q$, 'members unset')) v(label, ev, sets, after_) loop
    fp := pg_temp.zzha_set(r.ev);
    for q in select * from (values ('organizer', o), ('organizer on the team', t), ('organizer who is another business''s admin', x)) v(label, pid) loop
      st := pg_temp.zzha(q.pid, format('update public.events set %s where id = %L', r.sets, r.ev));
      if st = refused and pg_temp.zzha_set(r.ev) = fp and not exists (select 1 from public.events where id = r.ev and title = 'Zzha taken') then ok := ok + 1;
      else problems := problems || format('%s, %s: %s, now %s', q.label, r.label, st, pg_temp.zzha_set(r.ev)); end if;
      perform pg_temp.zzha_put(r.ev, fp);
    end loop;
    st := pg_temp.zzha(a, format('update public.events set %s where id = %L', r.sets, r.ev));
    if st = '1' and pg_temp.zzha_set(r.ev) = r.after_ then ok := ok + 1; else problems := problems || format('an admin, %s: %s, now %s', r.label, st, pg_temp.zzha_set(r.ev)); end if;
    -- and with no member behind the call (this block's owner): put back
    perform pg_temp.zzha_put(r.ev, fp);
    if pg_temp.zzha_set(r.ev) = fp then ok := ok + 1; else problems := problems || format('no member behind it, %s: not put back', r.label); end if;
  end loop;
  -- what an organizer still saves: anything else, the same values sent again (true where it's empty, as the form sends
  -- it, and empty where it's true), a move between members and public, the setting on an event that isn't hidden, a cancel
  update public.events set title = 'Zzha unset' where id = ev_n;
  update public.events set email_guests = true where id = ev_f;   -- so this one holds true
  for r in select * from (values ('a title', ev_n, $q$title = 'Zzha new title'$q$, 'hidden unset'), ('a title, the form''s way', ev_n, $q$title = 'Zzha form title', visibility = 'hidden', email_guests = true$q$, 'hidden true'),
      ('empty for true', ev_f, $q$description = 'Zzha', visibility = 'hidden', email_guests = null$q$, 'hidden unset'),
      ('a title on an open event, the form''s way', ev_m, $q$title = 'Zzha members, again', visibility = 'members', email_guests = null$q$, 'members unset'),
      ('members to public', ev_m, $q$visibility = 'public', email_guests = null$q$, 'public unset'), ('public to members', ev_m, $q$visibility = 'members'$q$, 'members unset'),
      ('the setting on an open event', ev_p, $q$email_guests = false$q$, 'public false'), ('cancel a hidden event', ev_n, $q$cancelled = true$q$, 'hidden true'),
      ('and bring it back', ev_n, $q$cancelled = false$q$, 'hidden true')) v(label, ev, sets, after_) loop
    st := pg_temp.zzha(o, format('update public.events set %s where id = %L', r.sets, r.ev));
    if st = '1' and pg_temp.zzha_set(r.ev) = r.after_ then ok := ok + 1; else problems := problems || format('an organizer, %s: %s, now %s', r.label, st, pg_temp.zzha_set(r.ev)); end if;
  end loop;
  if (select title from public.events where id = ev_n) = 'Zzha form title' then ok := ok + 1; else problems := problems || 'an organizer''s title wasn''t kept'::text; end if;
  -- the same on one that is in the app only: false sent again
  update public.events set email_guests = false where id = ev_f;
  st := pg_temp.zzha(t, format('update public.events set title = %L, visibility = %L, email_guests = false where id = %L', 'Zzha app only, again', 'hidden', ev_f));
  if st = '1' and pg_temp.zzha_set(ev_f) = 'hidden false' then ok := ok + 1; else problems := problems || format('an organizer, app only sent again: %s', st); end if;
  -- a member who runs nothing changes no row, as before
  st := concat_ws(' ', pg_temp.zzha(un, format('update public.events set visibility = %L where id = %L', 'members', ev_n)), pg_temp.zzha(un, format('update public.events set visibility = %L where id = %L', 'hidden', ev_m)));
  if st = '0 0' then ok := ok + 1; else problems := problems || format('a member who runs nothing: %s', st); end if;
  -- the service role
  if has_column_privilege('service_role', 'public.events', 'visibility', 'UPDATE') then
    perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
    set local role service_role;
    update public.events set visibility = 'hidden', email_guests = false where id = ev_m; get diagnostics cnt = row_count;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if cnt = 1 and pg_temp.zzha_set(ev_m) = 'hidden false' then ok := ok + 1; else problems := problems || format('the service role changed %s rows', cnt); end if;
    update public.events set visibility = 'members', email_guests = null where id = ev_m;
  else skipped := skipped || 'the service role: it has no update on events here'::text; end if;

  -- 3. what the database does to nights by itself. (a) An admin edits a hidden series: two nights that are kept (an
  -- answer on each), one with an organizer. Its title, then its second setting, then opened, then hidden again
  st := pg_temp.zzha(a, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility, email_guests)
    values (%L, %L, 'Zzha nights', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 28, 'Lima', 'hidden', null)$q$, bz, a));
  select id into sr from public.event_series where business_id = bz and title = 'Zzha nights';
  select id into n1 from public.events where series_id = sr order by occurs_on limit 1;
  select id into n2 from public.events where series_id = sr order by occurs_on offset 1 limit 1;
  if n2 is null then raise exception 'no hidden series to go on with: %', st; end if;
  insert into public.event_organizers (event_id, profile_id, added_by) values (n1, o, a);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n1, rex, 'going', 'public'), (n2, rex, 'going', 'public');
  for r in select * from (values (1, 'a title', $q$title = 'Zzha nights, moved', start_time = '20:00'$q$, 'hidden unset'), (2, 'app only', $q$email_guests = false$q$, 'hidden false'),
      (3, 'opened', $q$visibility = 'members', email_guests = null$q$, 'members unset'), (4, 'hidden again', $q$visibility = 'hidden', email_guests = true$q$, 'hidden true')) v(k, label, sets, after_) order by k loop
    st := pg_temp.zzha(a, format('update public.event_series set %s where id = %L', r.sets, sr));
    select count(*) into cnt from public.events e where e.series_id = sr and pg_temp.zzha_set(e.id) = r.after_ and e.title = 'Zzha nights, moved';
    if st = '1' and cnt = 4 and (select count(*) from public.events where id in (n1, n2)) = 2 then ok := ok + 1;
    else problems := problems || format('an admin edits a series, %s: %s, %s of 4 nights follow', r.label, st, cnt); end if;
  end loop;
  -- (b) a series' own two settings: nobody but an admin of its business, the organizer of a night of it included
  st := '';
  for q in select * from (values (o), (t), (x), (un)) v(pid) loop
    st := st || ' ' || pg_temp.zzha(q.pid, format('update public.event_series set visibility = %L where id = %L', 'members', sr))
             || ' ' || pg_temp.zzha(q.pid, format('update public.event_series set email_guests = false where id = %L', sr));
  end loop;
  if st = ' 0 0 0 0 0 0 0 0' and (select visibility = 'hidden' and email_guests from public.event_series where id = sr) then ok := ok + 1;
  else problems := problems || format('someone who isn''t an admin edits a series: %s', st); end if;
  -- (c) the nightly job, with no member: a night that is missing comes back with the series' settings, and a series
  -- edited with no member behind it still moves its nights
  select id into nl from public.events where series_id = sr order by occurs_on desc limit 1;
  delete from public.events where id = nl;
  perform private.fill_all_series();
  select count(*) into cnt from public.events e where e.series_id = sr and pg_temp.zzha_set(e.id) = 'hidden true';
  if cnt = 4 and not exists (select 1 from public.events where id = nl) then ok := ok + 1; else problems := problems || format('the nightly job: %s of 4 hidden nights', cnt); end if;
  update public.event_series set visibility = 'members' where id = sr;
  update public.event_series set visibility = 'hidden', email_guests = false where id = sr;
  select count(*) into cnt from public.events e where e.series_id = sr and pg_temp.zzha_set(e.id) = 'hidden false';
  if cnt = 4 then ok := ok + 1; else problems := problems || format('a series edited with no member behind it: %s of 4 nights follow', cnt); end if;
  -- (d) handing on: an admin hands a hidden event, then a hidden series with its nights; an organizer still can't
  st := concat_ws(' ', pg_temp.zzha(o, format('select public.event_hand_on(%L, %L)', ev_n, a2)), pg_temp.zzha(a, format('select public.event_hand_on(%L, %L)', ev_n, a2)),
    pg_temp.zzha(a, format('select public.event_hand_on(%L, %L)', n1, a2)));
  if st = '42501 not allowed 1 1' and (select host_id from public.events where id = ev_n) = a2 and pg_temp.zzha_set(ev_n) = 'hidden true'
     and (select count(*) from public.events e where e.series_id = sr and e.host_id = a2 and pg_temp.zzha_set(e.id) = 'hidden false') = 4
     and (select host_id from public.event_series where id = sr) = a2 then ok := ok + 1; else problems := problems || format('handing on: %s', st); end if;
  -- (e) an organizer cancels a hidden night; the admin ends the series, which cancels the nights after
  st := pg_temp.zzha(o, format('update public.events set cancelled = true where id = %L', n1));
  if st = '1' and (select cancelled from public.events where id = n1) and pg_temp.zzha_set(n1) = 'hidden false' then ok := ok + 1; else problems := problems || format('an organizer cancels a hidden night: %s', st); end if;
  st := pg_temp.zzha(a, format('update public.event_series set ends_on = current_date + 7 where id = %L', sr));
  if st = '1' and (select cancelled from public.events where id = n2) and pg_temp.zzha_set(n2) = 'hidden false' then ok := ok + 1; else problems := problems || format('an admin ends a hidden series: %s', st); end if;

  -- 4. ticks. Three series of Zzha Main that are hidden now (one was open when they were ticked), one open; and a
  -- hidden one of Zzha Other. Everyone ticks the four of Zzha Main as themselves
  bad := '';
  for r in select * from (values ('Zzha hidden A', 'hidden'), ('Zzha hidden B', 'hidden'), ('Zzha open', 'members'), ('Zzha since hidden', 'members')) v(title, vis) loop
    st := pg_temp.zzha(a, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
      values (%L, %L, %L, 'Pacific/Auckland', '19:00', current_date + 7, current_date + 21, 'Lima', %L)$q$, bz, a, r.title, r.vis));
    if st <> '1' then bad := bad || format(' %s: %s;', r.title, st); end if;
  end loop;
  st := pg_temp.zzha(x, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
    values (%L, %L, 'Zzha other', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 21, 'Lima', 'hidden')$q$, bx, x));
  if st <> '1' then bad := bad || format(' the other business''s: %s;', st); end if;
  select id into sh from public.event_series where business_id = bz and title = 'Zzha hidden A';
  select id into sh2 from public.event_series where business_id = bz and title = 'Zzha hidden B';
  select id into so from public.event_series where business_id = bz and title = 'Zzha open';
  select id into sc from public.event_series where business_id = bz and title = 'Zzha since hidden';
  select id into sx from public.event_series where business_id = bx and title = 'Zzha other';
  for r in select p from unnest(array[lea, rem, ivo, gia, dee, kai, hal]) p loop
    st := pg_temp.zzha(r.p, format('insert into public.series_regulars (series_id, profile_id) select s, %L from unnest(%L::uuid[]) s', r.p, array[sh, sh2, so, sc]));
    if st <> '4' then bad := bad || format(' a tick: %s;', st); end if;
    insert into public.series_regulars (series_id, profile_id) values (sx, r.p);   -- as the owner: they don't see that one
  end loop;
  insert into public.series_regulars (series_id, profile_id) values (sh, rex), (sh2, rex);   -- as after an invite since taken away
  st := pg_temp.zzha(a, format('update public.event_series set visibility = %L where id = %L', 'hidden', sc));
  if st <> '1' then bad := bad || format(' closing one: %s;', st); end if;
  if bad <> '' then raise exception 'the ticks to go on with:%', bad; end if;
  -- invites to one night of hidden A: Ivo in the app; Gia and Dee as email guests who joined through theirs (the recorded
  -- link, as the join form writes it from the invite's token; hidden_events_helper walks that whole door)
  select id into n1 from public.events where series_id = sh order by occurs_on offset 1 limit 1;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n1, ivo, a, bz);
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (n1, 'Gia Zzmember', 'zzha.gia.guest@example.test', a, bz) returning id into gi;
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (n1, 'Dee Zzmember', 'zzha.dee.guest@example.test', a, bz) returning id into gi2;
  update public.signups set guest_invite_id = gi where id = (select joined_signup from public.profiles where id = gia);
  insert into public.signup_doors (signup_id, member_id, position, kind, guest_invite_id, proof)
  select p.joined_signup, dee, 20, 'event_invite', gi2, 'proven' from public.profiles p where p.id = dee;
  if (select count(*) from public.signups s join public.profiles p on p.joined_signup = s.id where p.id = dee and s.guest_invite_id is not null) = 0
     and (select string_agg(pg_temp.zzha_ticks(p), '|') from unnest(array[lea, rem, ivo, gia, dee, kai, hal]) p)
       = array_to_string(array_fill('hidden A, hidden B, open, other, since hidden'::text, array[7]), '|') then ok := ok + 1;
  else problems := problems || 'the ticks didn''t begin as they should'::text; end if;
  -- leaving, and being taken off: Lea and Ivo leave, and so on, each one way
  for r in select * from (values ('leaves', lea, true, 'open, other', 0), ('is taken off', rem, false, 'open, other', 0), ('invited in the app, leaves', ivo, true, 'hidden A, open, other', 1),
      ('email guest who joined, is taken off', gia, false, 'hidden A, open, other', 1), ('email guest who joined, by a kept door, leaves', dee, true, 'hidden A, open, other', 1)) v(label, pid, self, keeps, sees) loop
    perform set_config('request.jwt.claims', json_build_object('sub', case when r.self then r.pid else a end, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := case when r.self then public.team_leave(bz) else public.team_remove(bz, r.pid) end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    txt := pg_temp.zzha_ticks(r.pid);
    if j = jsonb_build_object('status', case when r.self then 'left' else 'removed' end) and txt = r.keeps
       and (select count(*) from public.team_places_ended e where e.business_id = bz and e.profile_id = r.pid and e.ended_by = (case when r.self then r.pid else a end)) = 1
    then ok := ok + 1; else problems := problems || format('%s: %s, still a regular of %s', r.label, j, txt); end if;
    -- and so what they read: hidden A only if invited, never hidden B; the open one as anyone
    st := concat_ws(' ', pg_temp.zzha(r.pid, format('select 1 from public.event_series where id = %L', sh)), pg_temp.zzha(r.pid, format('select 1 from public.event_series where id = %L', sh2)),
      pg_temp.zzha(r.pid, format('select 1 from public.event_series where id = %L', so)));
    if st = r.sees || ' 0 1' then ok := ok + 1; else problems := problems || format('%s, then reads: %s', r.label, st); end if;
  end loop;
  -- nobody else's tick went; someone not on the team who asks to leave it, and an only admin who can't, keep theirs
  st := pg_temp.zzha(rex, format('select public.team_leave(%L)', bz));
  if pg_temp.zzha_ticks(kai) = 'hidden A, hidden B, open, other, since hidden' and pg_temp.zzha_ticks(rex) = 'hidden A, hidden B' then ok := ok + 1;
  else problems := problems || format('someone else''s ticks: Kai %s; Rex %s (%s)', pg_temp.zzha_ticks(kai), pg_temp.zzha_ticks(rex), st); end if;
  insert into public.series_regulars (series_id, profile_id) values (sx, x) on conflict do nothing;
  perform set_config('request.jwt.claims', json_build_object('sub', x, 'role', 'authenticated')::text, true);
  set local role authenticated;
  j := public.team_leave(bx);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if j ->> 'status' = 'last_admin' and pg_temp.zzha_ticks(x) = 'other' then ok := ok + 1; else problems := problems || format('an only admin who can''t leave: %s, a regular of %s', j, pg_temp.zzha_ticks(x)); end if;

  -- 5. account deletion's database step. Hal hosts a hidden event and a hidden series of a business with other admins:
  -- both are handed on. Sol's business has no other admin: his hidden event is cancelled. Nothing changes who sees one
  st := concat_ws(' ', pg_temp.zzha(hal, format($q$insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests)
      values (%L, %L, 'Zzha by Hal', now() + interval '12 days', 'Pacific/Auckland', 'Lima', 'hidden', false)$q$, hal, bz)),
    pg_temp.zzha(hal, format($q$insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
      values (%L, %L, 'Zzha Hal weekly', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 21, 'Lima', 'hidden')$q$, bz, hal)),
    pg_temp.zzha(sol, format($q$insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests)
      values (%L, %L, 'Zzha by Sol', now() + interval '12 days', 'Pacific/Auckland', 'Lima', 'hidden', false)$q$, sol, bs)));
  select id into ev_e from public.events where business_id = bz and title = 'Zzha by Hal';
  select id into ev_s from public.events where business_id = bs and title = 'Zzha by Sol';
  select min(e.id::text)::uuid into ev_l from public.events e join public.event_series s on s.id = e.series_id where s.business_id = bz and s.title = 'Zzha Hal weekly';
  if st <> '1 1 1' or ev_l is null then raise exception 'the deletions have nothing to go on with: %', st; end if;
  bad := '';
  begin delete from auth.users where id = hal; exception when others then bad := bad || ' Hal: ' || sqlerrm || ';'; end;
  begin delete from auth.users where id = sol; exception when others then bad := bad || ' Sol: ' || sqlerrm || ';'; end;
  if bad = '' and (select deleted_at is not null from public.profiles where id = hal) and (select host_id in (a, a2) and not coalesce(cancelled, false) from public.events where id = ev_e)
     and (select host_id in (a, a2) from public.events where id = ev_l) and concat_ws('|', pg_temp.zzha_set(ev_e), pg_temp.zzha_set(ev_l)) = 'hidden false|hidden unset'
     and pg_temp.zzha_ticks(hal) = 'none' and exists (select 1 from public.team_places_ended where business_id = bz and profile_id = hal and how = 'left')
  then ok := ok + 1; else problems := problems || format('an admin''s account deleted:%s %s, %s, a regular of %s', bad, pg_temp.zzha_set(ev_e), pg_temp.zzha_set(ev_l), pg_temp.zzha_ticks(hal)); end if;
  if bad = '' and (select cancelled from public.events where id = ev_s) and pg_temp.zzha_set(ev_s) = 'hidden false' then ok := ok + 1;
  else problems := problems || format('an only admin''s account deleted:%s cancelled %s, %s', bad, (select cancelled from public.events where id = ev_s), pg_temp.zzha_set(ev_s)); end if;
  perform set_config('request.jwt.claims', '{}', true);
