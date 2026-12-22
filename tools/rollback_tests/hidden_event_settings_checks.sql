-- Checks for 20261222031033_hidden_event_settings.sql (hidden events 04): who can do what with the two settings.
-- The cast: Zzhs Main with its admin Ada, Oto (an organizer she added, not on the team) and Tess (on the team); Xia, admin
-- of another business; Una, an ordinary member; Ivo, invited; Gus, going. An admin makes a hidden event and gets its id
-- back; an admin changes the settings; nobody else can (an organizer could until hidden events 09, whose own test,
-- hidden_admin_only, has every way of trying). The form's counts; inviting people not on the app
-- to an event that is in the app only; a guest's link after the switch; one hidden night of an open series; the
-- reminder; opening an event up and closing it. Hidden series came with ticket 05 (hidden_series has their own test): the
-- ones here are made by the owner, with the series' own check taken off inside the block, as before that ticket.
-- declare: a uuid; o uuid; t uuid; x uuid; un uuid; inv uuid; g uuid; reg uuid; oth uuid; nin uuid; bz uuid; bx uuid; ev_h uuid; ev_a uuid; ev_m uuid; ev_o uuid; ev_c uuid; ev_r uuid; ev_n uuid; sr uuid; srh uuid; sre uuid; e1 uuid; e2 uuid; e3 uuid; n1 uuid; n2 uuid; n3 uuid; h1 uuid; c_ann uuid; c_blank uuid; c_none uuid; c_kept uuid; ids uuid[]; tok uuid; tok2 uuid; j jsonb; j2 jsonb; r record; cnt int; cnt2 int; txt text; st text; bad text;

  perform set_config('request.jwt.claims', '{}', true);

  -- people, made through the real doors
  a := pg_temp.test_member('zzhs.a', 'Ada', p_business => 'Zzhs Main');
  select business_id into bz from public.business_members where profile_id = a;
  x := pg_temp.test_member('zzhs.x', 'Xia', p_business => 'Zzhs Other');
  select business_id into bx from public.business_members where profile_id = x;
  o := pg_temp.test_member('zzhs.o', 'Oto'); t := pg_temp.test_member('zzhs.t', 'Tess'); un := pg_temp.test_member('zzhs.un', 'Una');
  inv := pg_temp.test_member('zzhs.inv', 'Ivo'); g := pg_temp.test_member('zzhs.g', 'Gus');
  reg := pg_temp.test_member('zzhs.reg', 'Rex'); oth := pg_temp.test_member('zzhs.oth', 'Olga'); nin := pg_temp.test_member('zzhs.nin', 'Nia');
  insert into public.business_members (business_id, profile_id, role) values (bz, t, 'team');   -- as after an accepted invite

  -- 1. the hold is gone; the grants; every event not hidden is read by any member, a hidden one by the helper's word
  if not exists (select 1 from pg_trigger where tgrelid = 'public.events'::regclass and tgname = 'events_hidden_shut') then ok := ok + 1;
  else problems := problems || 'the trigger events_hidden_shut is still there'::text; end if;
  if has_column_privilege('authenticated', 'public.events', 'email_guests', 'INSERT') and has_column_privilege('authenticated', 'public.events', 'email_guests', 'UPDATE')
     and has_column_privilege('authenticated', 'public.events', 'email_guests', 'SELECT')
     and not has_column_privilege('anon', 'public.events', 'email_guests', 'SELECT') and not has_column_privilege('anon', 'public.events', 'email_guests', 'INSERT')
     and not has_column_privilege('anon', 'public.events', 'email_guests', 'UPDATE') and not has_table_privilege('authenticated', 'public.events', 'INSERT')
  then ok := ok + 1; else problems := problems || 'events.email_guests: its grants are wrong'::text; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  select count(*) into cnt2 from public.events e where e.visibility <> 'hidden' or private.can_see_event(e.id);   -- as the owner
  set local role authenticated;
  select count(*) into cnt from public.events;
  reset role;
  if cnt = cnt2 and cnt > 0 then ok := ok + 1; else problems := problems || format('a member reads %s events, %s expected', cnt, cnt2); end if;

  -- 2. making one, as the app does: insert … returning id. The admin, with each value of email_guests
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  bad := '';
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, email_guests)
    values (a, bz, 'Zzhs private dinner', now() + interval '7 days', 'Pacific/Auckland', 'Bar', '3 Zzhs Street', 'Lima', 'hidden', null) returning id into ev_h;
    insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests)
    values (a, bz, 'Zzhs app dinner', now() + interval '8 days', 'Pacific/Auckland', 'Lima', 'hidden', false) returning id into ev_a;
    insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests)
    values (a, bz, 'Zzhs link dinner', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'hidden', true) returning id into ev_o;
    insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
    values (a, bz, 'Zzhs members night', now() + interval '6 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_m;
  exception when others then bad := sqlstate || ' ' || sqlerrm; end;
  select count(*) into cnt from public.events where id in (ev_h, ev_a, ev_o) and visibility = 'hidden';
  reset role;
  if bad = '' and cnt = 3 then ok := ok + 1; else problems := problems || format('an admin making a hidden event: %s, reads %s of 3', bad, cnt); end if;
  if ev_h is null then raise exception 'no hidden event to go on with: %', bad; end if;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.event_organizers (event_id, profile_id, added_by) select e, o, a from unnest(array[ev_h, ev_a, ev_o, ev_m]) e;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, inv, a, bz);

  -- nobody else makes one for this business, hidden or with the setting; nor does anyone with no business
  for r in select * from (values ('organizer', o), ('team member', t), ('another business''s admin', x), ('member', un)) v(label, pid) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    bad := '';
    begin
      insert into public.events (host_id, business_id, title, starts_at, timezone, visibility) values (r.pid, bz, 'Zzhs sneaky', now() + interval '9 days', 'Pacific/Auckland', 'hidden');
      bad := bad || ' hidden;';
    exception when insufficient_privilege then null; end;
    begin
      insert into public.events (host_id, business_id, title, starts_at, timezone, visibility, email_guests)
      values (r.pid, bz, 'Zzhs sneaky', now() + interval '9 days', 'Pacific/Auckland', 'members', false);
      bad := bad || ' email_guests;';
    exception when insufficient_privilege then null; end;
    begin
      insert into public.events (host_id, title, starts_at, timezone, visibility) values (r.pid, 'Zzhs sneaky', now() + interval '9 days', 'Pacific/Auckland', 'hidden');
      bad := bad || ' with no business;';
    exception when insufficient_privilege or check_violation then null; end;
    reset role;
    if bad = '' then ok := ok + 1; else problems := problems || format('%s could insert:%s', r.label, bad); end if;
  end loop;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, visibility) values (a, bz, 'Zzhs sneaky', now() + interval '9 days', 'Pacific/Auckland', 'hidden');
    st := 'made one';
  exception when insufficient_privilege then st := ''; end;
  reset role;
  if st = '' then ok := ok + 1; else problems := problems || 'a stranger made a hidden event'::text; end if;

  -- 3. changing it: the admin, there and back; an organizer is refused (hidden events 09), and nobody else changes a row,
  -- on an event they can read or can't
  for r in select * from (values ('admin', a, '1111'), ('organizer', o, 'refused'), ('team member', t, '0000'), ('another business''s admin', x, '0000'),
      ('member', un, '0000'), ('invited member', inv, '0000')) v(label, pid, want) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    bad := '';
    begin
      update public.events set visibility = 'hidden', email_guests = false where id = ev_m; get diagnostics cnt = row_count; bad := bad || cnt;
      update public.events set visibility = 'members', email_guests = null where id = ev_m; get diagnostics cnt = row_count; bad := bad || cnt;
      update public.events set email_guests = false where id = ev_h; get diagnostics cnt = row_count; bad := bad || cnt;
      update public.events set email_guests = null where id = ev_h; get diagnostics cnt = row_count; bad := bad || cnt;
    exception when others then bad := case when sqlstate = '42501' and sqlerrm = 'only an admin changes who sees a hidden event' then bad || 'refused' else bad || ' ' || sqlerrm end; end;
    reset role;
    if bad = r.want then ok := ok + 1; else problems := problems || format('%s changing the settings: rows %s', r.label, bad); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  if (select visibility = 'members' and email_guests is null from public.events where id = ev_m) then ok := ok + 1;
  else problems := problems || 'the members event didn''t end as it began'::text; end if;

  -- who reads the new hidden dinner: only its readers (the rule's new arm lets nobody else in)
  for r in select * from (values ('admin', a, 1), ('organizer', o, 1), ('team member', t, 1), ('invited member', inv, 1),
      ('another business''s admin', x, 0), ('member', un, 0)) v(label, pid, n) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.events where id = ev_h;
    reset role;
    if cnt = r.n and private.can_see_event(ev_h) = (r.n = 1) then ok := ok + 1; else problems := problems || format('%s reads %s of the hidden dinner', r.label, cnt); end if;
  end loop;

  -- 4. the form's counts, on an event of each kind of answer
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhs counted', now() + interval '10 days', 'Pacific/Auckland', 'Lima', 'hidden') returning id into ev_c;
  insert into public.event_organizers (event_id, profile_id, added_by) values (ev_c, o, a);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_c, g, 'going', 'public'), (ev_c, inv, 'maybe', 'anonymous'), (ev_c, un, 'not_going', 'public');
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, rsvp) values
    (ev_c, 'Zz One', 'zzhs.g1@example.test', a, bz, 'going'), (ev_c, 'Zz Two', 'zzhs.g2@example.test', a, bz, 'maybe'),
    (ev_c, 'Zz Three', 'zzhs.g3@example.test', a, bz, 'not_going'), (ev_c, 'Zz Four', 'zzhs.g4@example.test', a, bz, null), (ev_c, 'Zz Five', 'zzhs.g5@example.test', a, bz, null);
  for r in select * from (values ('admin', a, true), ('organizer', o, true), ('team member', t, false), ('another business''s admin', x, false),
      ('member who is going', g, false), ('member', un, false)) v(label, pid, may) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    begin st := (public.event_visibility_counts(ev_c) = '{"going_maybe": 4, "email_guests": 5}'::jsonb)::text;
    exception when insufficient_privilege then st := sqlerrm; end;
    reset role;
    if st = (case when r.may then 'true' else 'not allowed' end) then ok := ok + 1; else problems := problems || format('counts, %s: %s', r.label, st); end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  st := '';
  begin perform public.event_visibility_counts(null); st := st || ' null;'; exception when insufficient_privilege then null; end;
  begin perform public.event_visibility_counts(gen_random_uuid()); st := st || ' no such event;'; exception when insufficient_privilege then null; end;
  if public.event_visibility_counts(ev_m) <> '{"going_maybe": 0, "email_guests": 0}'::jsonb then st := st || ' an empty event isn''t two noughts;'; end if;
  reset role;
  if has_function_privilege('anon', 'public.event_visibility_counts(uuid)', 'execute') then st := st || ' a stranger may call it;'; end if;
  if st = '' then ok := ok + 1; else problems := problems || ('counts:' || st); end if;

  -- 5. inviting people not on the app. Ada's contacts: Ann; one with only an email; one with no email; Kit, invited
  -- while an email link was still enough; and 60 more for the list of names
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.offline_contacts (name, email) values ('Ann Zzhs', 'zzhs.ann@example.test') returning id into c_ann;
  insert into public.offline_contacts (name, email) values (' ', 'ZZHS.blank@example.test') returning id into c_blank;
  insert into public.offline_contacts (name) values ('Nora Noemail') returning id into c_none;
  insert into public.offline_contacts (name, email) values ('Kit Zzhs', 'zzhs.kit@example.test') returning id into c_kept;
  with more as (insert into public.offline_contacts (name, email) select 'Zzmany ' || lpad(i::text, 2, '0'), 'zzhs.many' || i || '@example.test' from generate_series(1, 60) i returning id)
  select array_agg(id) into ids from more;
  -- an email link is enough (null, then true), or the event isn't hidden (whatever email_guests says): invited as ever
  j := public.invite_people_to_event(ev_h, null, array[c_kept, c_none]);
  if j ->> 'guests' = '1' and j -> 'skipped' ->> 'app_only' = '0' and j -> 'left_out' = '[]'::jsonb and j ->> 'total' = '1' then ok := ok + 1;
  else problems := problems || ('email_guests null: ' || j::text); end if;
  -- the same on one saved with no email_guests at all
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhs unset dinner', now() + interval '12 days', 'Pacific/Auckland', 'Lima', 'hidden') returning id into ev_n;
  j := public.invite_people_to_event(ev_n, null, array[c_ann]);
  if (select email_guests is null from public.events where id = ev_n) and j ->> 'guests' = '1' and j -> 'skipped' ->> 'app_only' = '0'
     and j -> 'left_out' = '[]'::jsonb then ok := ok + 1;
  else problems := problems || ('email_guests never set: ' || j::text); end if;
  j := public.invite_people_to_event(ev_o, null, array[c_ann]);
  if j ->> 'guests' = '1' and j -> 'skipped' ->> 'app_only' = '0' and j -> 'left_out' = '[]'::jsonb then ok := ok + 1;
  else problems := problems || ('email_guests true: ' || j::text); end if;
  update public.events set email_guests = false where id = ev_m;
  j := public.invite_people_to_event(ev_m, null, array[c_ann]);
  update public.events set email_guests = null where id = ev_m;
  if j ->> 'guests' = '1' and j -> 'skipped' ->> 'app_only' = '0' and j -> 'left_out' = '[]'::jsonb then ok := ok + 1;
  else problems := problems || ('not hidden, email_guests false: ' || j::text); end if;
  -- in the app only: alone
  j := public.invite_people_to_event(ev_a, null, array[c_ann]);
  if j ->> 'guests' = '0' and j ->> 'total' = '0' and j ->> 'already' = '0' and j -> 'skipped' ->> 'app_only' = '1' and j -> 'skipped' ->> 'daily_limit' = '0'
     and j -> 'left_out' = '["Ann Zzhs"]'::jsonb
     and array(select jsonb_object_keys(j) order by 1) = array['already', 'guests', 'invited', 'left_out', 'skipped', 'total']
     and array(select jsonb_object_keys(j -> 'skipped') order by 1) = array['app_only', 'daily_limit', 'not_linked', 'stopped', 'unavailable']
  then ok := ok + 1; else problems := problems || ('app only, one contact: ' || j::text); end if;
  -- the older door says none were invited
  if public.invite_to_event(ev_a, null, array[c_ann]) = 0 then ok := ok + 1; else problems := problems || 'app only: invite_to_event invited someone'::text; end if;
  reset role;
  -- mixed: the members are invited exactly as on any event, the contacts with an email are named, by name (an email where there's none)
  insert into public.connections (requester, addressee, status, source, accepted_at) values (a, reg, 'accepted', 'app', now()), (a, oth, 'accepted', 'app', now());
  set local role authenticated;
  j := public.invite_people_to_event(ev_a, null, array[c_blank, reg, c_none, c_ann, oth, un]);
  j2 := public.invite_people_to_event(ev_o, null, array[reg, oth, un]);
  reset role;
  if j ->> 'invited' = '2' and j ->> 'invited' = j2 ->> 'invited' and j -> 'skipped' ->> 'not_linked' = j2 -> 'skipped' ->> 'not_linked'
     and j ->> 'guests' = '0' and j -> 'skipped' ->> 'app_only' = '2' and j -> 'left_out' = '["Ann Zzhs", "zzhs.blank@example.test"]'::jsonb
     and (select count(*) from public.event_invites where event_id = ev_a and profile_id in (reg, oth)) = 2
  then ok := ok + 1; else problems := problems || format('app only, mixed: %s; on the other event %s', j, j2); end if;
  -- the names stop at 50, the count doesn't
  set local role authenticated;
  j := public.invite_people_to_event(ev_a, null, ids);
  reset role;
  if j -> 'skipped' ->> 'app_only' = '60' and jsonb_array_length(j -> 'left_out') = 50 and j -> 'left_out' ->> 0 = 'Zzmany 01' and j -> 'left_out' ->> 49 = 'Zzmany 50'
  then ok := ok + 1; else problems := problems || format('app only, 60 contacts: %s counted, %s named', j -> 'skipped' ->> 'app_only', jsonb_array_length(j -> 'left_out')); end if;
  if not exists (select 1 from public.guest_invites where event_id = ev_a) then ok := ok + 1; else problems := problems || 'app only: a guest invite was made'::text; end if;

  -- 6. invited by email, then switched to in the app only: Kit keeps the place, the link and the answer; nobody new
  set local role authenticated;
  update public.events set email_guests = false where id = ev_h;
  j := public.invite_people_to_event(ev_h, null, array[c_kept, c_ann]);
  reset role;
  if j ->> 'already' = '1' and j -> 'skipped' ->> 'app_only' = '1' and j -> 'left_out' = '["Ann Zzhs"]'::jsonb then ok := ok + 1;
  else problems := problems || ('after the switch: ' || j::text); end if;
  select link_token into tok from public.guest_invites where event_id = ev_h and offline_id = c_kept;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.guest_invite_view(tok);
  j2 := public.guest_rsvp(tok, 'going');
  reset role;
  if j -> 'event' ->> 'title' = 'Zzhs private dinner' and j ->> 'can_rsvp' = 'true' and j2 ->> 'ok' = 'true' and j2 ->> 'rsvp' = 'going' and j2 ->> 'address' = '3 Zzhs Street'
     and (select rsvp from public.guest_invites where link_token = tok) = 'going'
  then ok := ok + 1; else problems := problems || format('a guest''s link after the switch: %s, %s', left(coalesce(j::text, 'nothing'), 200), left(coalesce(j2::text, 'nothing'), 200)); end if;

  -- 7. one hidden night of a series that isn't hidden: its own invitee and those who are going read it. A regular, or
  -- someone invited to another night, doesn't. The night form saves visibility and detached
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhs Thursdays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 22, 'Lima', 'members') returning id into sr;
  reset role;
  select id into n1 from public.events where series_id = sr order by occurs_on limit 1;
  select id into n2 from public.events where series_id = sr order by occurs_on limit 1 offset 1;
  select id into n3 from public.events where series_id = sr order by occurs_on limit 1 offset 2;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (n1, oth, a, bz), (n2, nin, a, bz);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (n2, g, 'going', 'public');
  perform set_config('request.jwt.claims', json_build_object('sub', reg, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.series_regulars (series_id, profile_id) values (sr, reg);   -- before the night is hidden
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.events set visibility = 'hidden', detached = true where id = n2; get diagnostics cnt = row_count;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.series_regulars (series_id, profile_id) values (sr, un);   -- and after
  reset role;
  if n3 is not null and cnt = 1 then ok := ok + 1; else problems := problems || 'the series made too few nights, or its night wasn''t made hidden'::text; end if;
  for r in select * from (values ('regular', reg, 2), ('regular since it was hidden', un, 2), ('invited to another night', oth, 2), ('invited to the night', nin, 3),
      ('going to the night', g, 3), ('admin', a, 3), ('team member', t, 3), ('another business''s admin', x, 2)) v(label, pid, n) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.events where id in (n1, n2, n3);
    select count(*) into cnt2 from public.events where id = n2;
    st := coalesce(public.public_event(n2) ->> 'private', 'false');
    reset role;
    if cnt = r.n and cnt2 = r.n - 2 and st = (case when r.n = 3 then 'false' else 'true' end) then ok := ok + 1;
    else problems := problems || format('one hidden night, %s: reads %s of 3 nights, %s of the hidden one, its page private: %s', r.label, cnt, cnt2, st); end if;
  end loop;

  -- 7b. such a night must be detached, or the next edit of the series would open it again. Each of these is a direct
  -- call: the night form always sends both
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhs Saturdays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 22, 'Lima', 'members') returning id into sre;
  select id into e1 from public.events where series_id = sre order by occurs_on limit 1;
  select id into e2 from public.events where series_id = sre order by occurs_on limit 1 offset 1;
  select id into e3 from public.events where series_id = sre order by occurs_on limit 1 offset 2;
  bad := '';
  begin
    update public.events set visibility = 'hidden' where id = e3; bad := bad || ' hidden without detached was saved;';
  exception when raise_exception then if sqlerrm not like '%must be detached%' then bad := bad || ' ' || sqlerrm || ';'; end if; end;
  begin
    update public.events set visibility = 'hidden', detached = true where id in (e1, e2); get diagnostics cnt = row_count;
    if cnt <> 2 then bad := bad || ' hidden with detached changed ' || cnt || ' of 2;'; end if;
  exception when others then bad := bad || ' hidden with detached: ' || sqlerrm || ';'; end;
  begin
    update public.events set detached = false where id = e1; bad := bad || ' detached was cleared on a hidden night;';
  exception when raise_exception then if sqlerrm not like '%must be detached%' then bad := bad || ' ' || sqlerrm || ';'; end if; end;
  reset role;
  if e3 is not null and bad = '' then ok := ok + 1; else problems := problems || ('a hidden night of an open series:' || coalesce(nullif(bad, ''), ' too few nights')); end if;
  -- the series edited: both hidden nights stay, one with an answer and one with nobody on it; the open one follows
  insert into public.rsvps (event_id, profile_id, status, visibility) values (e1, g, 'going', 'public');
  set local role authenticated;
  update public.event_series set title = 'Zzhs Saturdays, moved', start_time = '20:00', visibility = 'public' where id = sre; get diagnostics cnt = row_count;
  reset role;
  select string_agg(concat_ws(' ', case e.id when e1 then 'e1' when e2 then 'e2' else 'open' end, e.visibility, e.title), ', ' order by e.occurs_on) into txt
  from public.events e where e.series_id = sre;
  if cnt = 1 and txt = 'e1 hidden Zzhs Saturdays, e2 hidden Zzhs Saturdays, open public Zzhs Saturdays, moved' then ok := ok + 1;
  else problems := problems || ('after an edit of the series: ' || coalesce(txt, 'no nights')); end if;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select count(*) into cnt from public.events where series_id = sre;
  reset role;
  if cnt = 1 then ok := ok + 1; else problems := problems || format('after an edit of the series a member reads %s of its nights, 1 expected', cnt); end if;

  -- 8. a hidden series (ticket 05): a regular, and someone invited to one night, read every night
  perform set_config('request.jwt.claims', '{}', true);
  alter table public.event_series drop constraint if exists event_series_visibility_check;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhs hidden Fridays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 15, 'Lima', 'hidden') returning id into srh;
  select id into h1 from public.events where series_id = srh order by occurs_on limit 1;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (h1, oth, a, bz);
  insert into public.series_regulars (series_id, profile_id) values (srh, reg);
  update public.event_series set title = 'Zzhs hidden Fridays, moved' where id = srh;   -- its nights: hidden, not detached
  select count(*) into cnt2 from public.events where series_id = srh and visibility = 'hidden' and not detached;
  select id into h1 from public.events where series_id = srh order by occurs_on limit 1;
  for r in select * from (values ('regular', reg, true), ('invited to one night', oth, true), ('member', un, false), ('another business''s admin', x, false)) v(label, pid, sees) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    select count(*) into cnt from public.events where series_id = srh;
    reset role;
    if cnt2 > 1 and cnt = (case when r.sees then cnt2 else 0 end) then ok := ok + 1; else problems := problems || format('hidden series, %s: reads %s of %s nights', r.label, cnt, cnt2); end if;
  end loop;

  -- 9. the day-before reminder: a hidden night of an open series goes to who is going, not to its regulars; an open
  -- night and a hidden series' night go to their regulars. First tries, then second tries
  perform set_config('request.jwt.claims', '{}', true);
  update public.events set starts_at = now() + interval '23 hours' where id in (n1, n2, h1);
  if not private.may_send(reg, null, null, null, 'reminders', 'email') or not private.may_send(g, null, null, null, 'reminders', 'email') then
    skipped := skipped || 'the day-before reminder: the one check sends no reminder to these test members here'::text;
  else
    select string_agg(v.k, ' ' order by v.k) into txt from (
      select case c.event_id when n1 then 'open' when n2 then 'night' else 'series' end || ':' || case c.profile_id when reg then 'reg' when un then 'un' when g then 'g' else 'other' end as k
      from private.reminders_claim(null) c where c.event_id in (n1, n2, h1)) v;
    if txt = 'night:g open:reg open:un series:reg' then ok := ok + 1; else problems := problems || ('reminders: ' || coalesce(txt, 'none')); end if;
    -- a claim made while the night was open, whose email failed: tried again for the others, let go for the regular
    insert into public.reminders_sent (event_id, profile_id) values (n2, reg) on conflict do nothing;
    insert into private.email_reporting (fn, since) values ('reminders', now() - interval '1 hour') on conflict (fn) do update set since = excluded.since;
    delete from private.email_tries where kind = 'reminder' and ref in (n1 || ':' || reg, n2 || ':' || reg, n2 || ':' || g, h1 || ':' || reg);
    insert into private.email_tries (kind, ref, tries, last_try_at, next_try_at)
    select 'reminder', k, 1, now() - interval '20 minutes', now() - interval '10 minutes' from unnest(array[n1 || ':' || reg, n2 || ':' || reg, n2 || ':' || g, h1 || ':' || reg]) k;
    j := public.reminder_emails_due(500);
    select string_agg(v.k, ' ' order by v.k) into txt from (
      select case e ->> 'event_id' when n1::text then 'open' when n2::text then 'night' else 'series' end || ':' || case e ->> 'profile_id' when reg::text then 'reg' when g::text then 'g' else 'other' end as k
      from jsonb_array_elements(j) e where (e ->> 'event_id')::uuid in (n1, n2, h1)) v;
    if txt = 'night:g open:reg series:reg' and (select let_go_at from private.email_tries where kind = 'reminder' and ref = n2 || ':' || reg) is not null then ok := ok + 1;
    else problems := problems || ('reminders, second tries: ' || coalesce(txt, 'none')); end if;
  end if;

  -- 10. closing an open event, and opening it up, to members and to anyone: every answer and invite stays as it is, and
  -- nothing new waits to be sent. Closed: those going keep it, an uninvited "not going" loses it
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzhs switched', now() + interval '11 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_r;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_r, g, 'going', 'anonymous'), (ev_r, un, 'not_going', 'public'), (ev_r, reg, 'maybe', 'public');
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_r, inv, a, bz);
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, rsvp) values (ev_r, 'Zz Six', 'zzhs.g6@example.test', a, bz, 'maybe') returning link_token into tok2;
  st := null; bad := '';
  for r in select * from (values (0, null, ''), (1, 'hidden', 'g inv reg'), (2, 'members', 'g inv reg un x'), (3, 'hidden', 'g inv reg'), (4, 'public', 'g inv reg un x')) v(n, vis, readers) order by n loop
    if r.vis is not null then
      perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
      set local role authenticated;
      update public.events set visibility = r.vis where id = ev_r;
      reset role;
      txt := '';
      for j in select jsonb_build_object('k', k, 'p', p) from (values ('g', g), ('inv', inv), ('reg', reg), ('un', un), ('x', x)) v(k, p) order by k loop
        perform set_config('request.jwt.claims', json_build_object('sub', j ->> 'p', 'role', 'authenticated')::text, true);
        set local role authenticated;
        if exists (select 1 from public.events where id = ev_r) then txt := txt || ' ' || (j ->> 'k'); end if;
        reset role;
      end loop;
      if trim(txt) <> r.readers then bad := bad || format(' step %s (%s) is read by%s;', r.n, r.vis, txt); end if;
    end if;
    perform set_config('request.jwt.claims', '{}', true);
    select md5(concat_ws('|', (select jsonb_agg(to_jsonb(q) order by q.profile_id) from public.rsvps q where q.event_id = ev_r),
      (select jsonb_agg(to_jsonb(q) order by q.id) from public.guest_invites q where q.event_id = ev_r), (select jsonb_agg(to_jsonb(q) order by q.profile_id) from public.event_invites q where q.event_id = ev_r),
      (select count(*) from public.event_invites), (select count(*) from public.guest_invites), (select count(*) from public.notifications),
      (select count(*) from private.email_tries), (select count(*) from public.reminders_sent))) into txt;
    if st is null then st := txt; elsif st <> txt then bad := bad || format(' step %s (%s) changed an answer or an invite, or queued something;', r.n, r.vis); end if;
  end loop;
  if bad = '' then ok := ok + 1; else problems := problems || ('closing and opening up:' || bad); end if;
  if (select e.visibility = 'public' from public.events e where e.id = ev_r) and exists (select 1 from public.guest_invites where link_token = tok2 and rsvp = 'maybe') then ok := ok + 1;
  else problems := problems || 'opening up: the event isn''t public, or its guest went'::text; end if;
  perform set_config('request.jwt.claims', '{}', true);
