-- Checks for 20261221074256_hidden_private_page.sql (hidden events 03). Who gets what from public_event on a hidden
-- event of Zzpp Main: a stranger, someone signed in with no profile, an uninvited member and an app admin get only the
-- private answer (that it's private, the business, whether they're signed in); the invited, someone going without an
-- invite, an organizer, the team and the admins get the event as for any event. A missing event is still null, so
-- private, missing and an error are three different answers. An email guest's own link shows the event (its 'event'
-- key) before and after they answer, also on an event that is "in the app only"; a token for another event shows only
-- that event; a made-up token shows nothing. A public and a members event answer exactly as before the migration, to a
-- stranger, a member and a member who is going, and a guest's link to a public event answers as before.
-- declare: a uuid; t uuid; o uuid; inv uuid; g uuid; un uuid; nn uuid; adm uuid; bz uuid; bname text; ev_p uuid; ev_m uuid; ev_h uuid; ev_h2 uuid; gt_p uuid; gt_h uuid; gt_h2 uuid; j jsonb; k text[]; pkeys text[]; r record; b_an_p jsonb; b_an_m jsonb; b_un_p jsonb; b_un_m jsonb; b_g_p jsonb; b_g_m jsonb; b_gv_p jsonb; a_an_p jsonb; a_an_m jsonb; a_un_p jsonb; a_un_m jsonb; a_g_p jsonb; a_g_m jsonb; a_gv_p jsonb;

-- before:
  -- people and two events that aren't hidden, and what public_event and guest_invite_view answer before the migration
  a := pg_temp.test_member('zzpp.a', 'Ada', p_business => 'Zzpp Main');
  select business_id into bz from public.business_members where profile_id = a;
  un := pg_temp.test_member('zzpp.un', 'Una');
  g := pg_temp.test_member('zzpp.g', 'Gus');
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, description)
  values (a, bz, 'Zzpp open night', now() + interval '5 days', 'Pacific/Auckland', 'Bar', '1 Zzpp Street', 'Lima', 'public', 'Open to all') returning id into ev_p;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, description)
  values (a, bz, 'Zzpp members night', now() + interval '6 days', 'Pacific/Auckland', 'Bar', '2 Zzpp Street', 'Lima', 'members', 'Members only') returning id into ev_m;
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_p, g, 'going', 'public'), (ev_m, g, 'going', 'public');
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, rsvp)
  values (ev_p, 'Pia Zzguest', 'zzpp.pia@example.test', a, bz, 'going') returning link_token into gt_p;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  b_an_p := public.public_event(ev_p); b_an_m := public.public_event(ev_m); b_gv_p := public.guest_invite_view(gt_p);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  b_un_p := public.public_event(ev_p); b_un_m := public.public_event(ev_m);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', g, 'role', 'authenticated')::text, true);
  set local role authenticated;
  b_g_p := public.public_event(ev_p); b_g_m := public.public_event(ev_m);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
-- end before

  perform set_config('request.jwt.claims', '{}', true);
  -- 0. the functions: same signatures, one of each, grants as before; the shared helper callable by nobody outside
  if (select count(*) from pg_proc where proname = 'public_event' and pronamespace = 'public'::regnamespace) = 1
     and (select count(*) from pg_proc where proname = 'guest_invite_view' and pronamespace = 'public'::regnamespace) = 1
     and to_regprocedure('public.public_event(uuid)') is not null and to_regprocedure('public.guest_invite_view(uuid)') is not null
  then ok := ok + 1; else problems := problems || 'public_event or guest_invite_view: a second overload, or the signature changed'::text; end if;
  if has_function_privilege('anon', 'public.public_event(uuid)', 'execute') and has_function_privilege('authenticated', 'public.public_event(uuid)', 'execute')
     and has_function_privilege('anon', 'public.guest_invite_view(uuid)', 'execute') and has_function_privilege('authenticated', 'public.guest_invite_view(uuid)', 'execute')
     and has_function_privilege('anon', 'public.guest_rsvp(uuid,text)', 'execute')
     and (select prosecdef and array_to_string(proconfig, ',') like 'search_path=%' from pg_proc where oid = 'public.public_event(uuid)'::regprocedure)
     and (select prosecdef and array_to_string(proconfig, ',') like 'search_path=%' from pg_proc where oid = 'public.guest_invite_view(uuid)'::regprocedure)
  then ok := ok + 1; else problems := problems || 'public_event or guest_invite_view: grants, security definer or search_path changed'::text; end if;
  if to_regprocedure('private.event_page_json(uuid)') is not null
     and not has_function_privilege('anon', 'private.event_page_json(uuid)', 'execute')
     and not has_function_privilege('authenticated', 'private.event_page_json(uuid)', 'execute')
     and (select array_to_string(proconfig, ',') like 'search_path=%' from pg_proc where oid = 'private.event_page_json(uuid)'::regprocedure)
  then ok := ok + 1; else problems := problems || 'private.event_page_json: missing, callable by strangers or members, or no search_path'::text; end if;
  -- public_event decides "private" by the helper and nothing else (it reads the caller's own answer too, for someone on hold)
  if pg_get_functiondef('public.public_event(uuid)'::regprocedure) like '%private.can_see_event(e.id)%'
     and replace(pg_get_functiondef('public.public_event(uuid)'::regprocedure), 'public.rsvps r where r.event_id = e.id and r.profile_id = (select auth.uid())', '')
       not similar to '%(business_members|event_invites|public.rsvps)%'
  then ok := ok + 1; else problems := problems || 'public_event decides "private" by more than can_see_event'::text; end if;

  -- 1. a public and a members event answer exactly as before (stranger, member, member going), and so does a guest's
  -- link to a public event
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  a_an_p := public.public_event(ev_p); a_an_m := public.public_event(ev_m); a_gv_p := public.guest_invite_view(gt_p);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  a_un_p := public.public_event(ev_p); a_un_m := public.public_event(ev_m);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', g, 'role', 'authenticated')::text, true);
  set local role authenticated;
  a_g_p := public.public_event(ev_p); a_g_m := public.public_event(ev_m);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  for r in select * from (values
      ('stranger, public event', b_an_p, a_an_p), ('stranger, members event', b_an_m, a_an_m),
      ('member, public event', b_un_p, a_un_p), ('member, members event', b_un_m, a_un_m),
      ('member going, public event', b_g_p, a_g_p), ('member going, members event', b_g_m, a_g_m),
      ('guest link, public event', b_gv_p, a_gv_p)) v(label, was, now_) loop
    if r.was is not null and r.was = r.now_ then ok := ok + 1;
    else problems := problems || format('%s: answered %s before, %s now', r.label, coalesce(r.was::text, 'null'), coalesce(r.now_::text, 'null')); end if;
  end loop;
  -- the shapes that tell a real answer from the others: the members event's address for the member going; no 'event' key
  if a_g_m ->> 'address' = '2 Zzpp Street' and a_an_p ->> 'address' is null and a_an_m ->> 'description' is null
     and not (a_gv_p ? 'event') and not (a_an_p ? 'private')
  then ok := ok + 1; else problems := problems || 'a public or members event: address, description or keys not as before'::text; end if;
  pkeys := array(select jsonb_object_keys(a_un_p) order by 1);

  -- 2. the hidden event and its people (made as the database owner: members can't make a hidden event until ticket 04)
  select name into bname from public.businesses where id = bz;
  t := pg_temp.test_member('zzpp.t', 'Tess'); o := pg_temp.test_member('zzpp.o', 'Oto'); inv := pg_temp.test_member('zzpp.inv', 'Ivo');
  select a_.user_id into adm from private.admins a_ join public.profiles p on p.id = a_.user_id
    join private.admin_kind_can k_ on k_.kind = a_.kind and k_.can in ('signups', '*') order by a_.user_id limit 1;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.business_members (business_id, profile_id, role) values (bz, t, 'team');   -- as after an accepted invite
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, email_guests, description)
  values (a, bz, 'Zzpp secret dinner', now() + interval '7 days', 'Pacific/Auckland', 'Zzpp hideaway', '3 Zzpp Street', 'Lima', 'hidden', true,
          'Zzpp secret menu') returning id into ev_h;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, email_guests)
  values (a, bz, 'Zzpp app-only dinner', now() + interval '8 days', 'Pacific/Auckland', 'Zzpp hideaway', '4 Zzpp Street', 'Lima', 'hidden', false) returning id into ev_h2;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, inv, a, bz);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, g, 'going', 'public');
  insert into public.event_organizers (event_id, profile_id, added_by) values (ev_h, o, a);
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id)
  values (ev_h, 'Hal Zzguest', 'zzpp.hal@example.test', a, bz) returning link_token into gt_h;
  -- the same guest on the "in the app only" event: a link given before the switch (as the owner, as ticket 04 allows)
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id)
  values (ev_h2, 'Hal Zzguest', 'zzpp.hal@example.test', a, bz) returning link_token into gt_h2;
  -- someone signed in with no profile (approved, before saving their profile): a sign-in only
  nn := gen_random_uuid();
  insert into auth.users (id, email, aud, role) values (nn, 'zzpp.nn.' || substr(md5(nn::text), 1, 6) || '@example.test', 'authenticated', 'authenticated');

  -- 3. not readers: only the private answer
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.public_event(ev_h);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  k := array(select jsonb_object_keys(coalesce(j, '{}')) order by 1);
  if k = array['host', 'private', 'signed_in'] and j -> 'private' = 'true'::jsonb and j -> 'signed_in' = 'false'::jsonb
     and array(select jsonb_object_keys(j -> 'host') order by 1) = array['business', 'handle', 'logo_path', 'name']
     and j -> 'host' ->> 'name' = bname and j -> 'host' -> 'business' = 'true'::jsonb
     and j::text not like '%Zzpp secret%' and j::text not like '%Zzpp hideaway%' and j::text not like '%3 Zzpp%'
  then ok := ok + 1; else problems := problems || ('stranger on a hidden event: not the private answer: ' || coalesce(j::text, 'null (as if missing)')); end if;
  for r in select * from (values ('signed in with no profile', nn), ('uninvited member', un), ('app admin', adm)) v(label, pid) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := public.public_event(ev_h);
    reset role;
    k := array(select jsonb_object_keys(coalesce(j, '{}')) order by 1);
    if k = array['host', 'private', 'signed_in'] and j -> 'private' = 'true'::jsonb and j -> 'signed_in' = 'true'::jsonb
       and array(select jsonb_object_keys(j -> 'host') order by 1) = array['business', 'handle', 'logo_path', 'name']
       and j -> 'host' ->> 'name' = bname and j::text not like '%Zzpp secret%' and j::text not like '%Zzpp hideaway%'
    then ok := ok + 1; else problems := problems || format('%s on a hidden event: not the private answer: %s', r.label, coalesce(j::text, 'null (as if missing)')); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);

  -- 4. readers: the event, as for any event (the same keys a public event gives, no 'private')
  for r in select * from (values ('invited member', inv, false), ('member going without an invite', g, true), ('organizer', o, true),
      ('team member', t, false), ('business admin', a, true)) v(label, pid, sees_address) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := public.public_event(ev_h);
    reset role;
    if j ->> 'title' = 'Zzpp secret dinner' and j ->> 'id' = ev_h::text and not (j ? 'private')
       and array(select jsonb_object_keys(j) order by 1) = pkeys and (j -> 'members_only') = 'true'::jsonb
       and j ->> 'description' = 'Zzpp secret menu' and (j -> 'signed_in') = 'true'::jsonb and (j -> 'member') = 'true'::jsonb
       and coalesce(j ->> 'address' = '3 Zzpp Street', false) = r.sees_address and (r.sees_address or j -> 'address' = 'null'::jsonb)
    then ok := ok + 1; else problems := problems || format('%s on a hidden event: not the event: %s', r.label, coalesce(j::text, 'null')); end if;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);

  -- 5. missing: null, for a stranger and a member (never the private answer)
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.public_event(gen_random_uuid());
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', un, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if j is null and public.public_event(gen_random_uuid()) is null then ok := ok + 1;
  else problems := problems || ('a missing event: not null: ' || coalesce(j::text, 'null')); end if;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 6. the email guest's own link, as a stranger: view, answer going, view again
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.guest_invite_view(gt_h);
  reset role;
  if j ->> 'event_id' = ev_h::text and j ->> 'first_name' = 'Hal' and j -> 'address' = 'null'::jsonb and (j -> 'can_rsvp') = 'true'::jsonb
     and j -> 'event' ->> 'title' = 'Zzpp secret dinner' and j -> 'event' ->> 'id' = ev_h::text and not (j -> 'event' ? 'private')
     and array(select jsonb_object_keys(j -> 'event') order by 1) = pkeys and j -> 'event' -> 'address' = 'null'::jsonb
     and j -> 'event' -> 'signed_in' = 'false'::jsonb and j -> 'event' -> 'member' = 'false'::jsonb and j -> 'event' -> 'my_rsvp' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('guest link to a hidden event, first view: ' || coalesce(j::text, 'null')); end if;
  set local role anon;
  j := public.guest_rsvp(gt_h, 'going');
  reset role;
  if (j -> 'ok') = 'true'::jsonb and j ->> 'rsvp' = 'going' and j ->> 'address' = '3 Zzpp Street'
     and j -> 'event' ->> 'title' = 'Zzpp secret dinner' and j -> 'event' -> 'address' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('guest answering going on a hidden event: ' || coalesce(j::text, 'null')); end if;
  set local role anon;
  j := public.guest_invite_view(gt_h);
  reset role;
  if j ->> 'rsvp' = 'going' and j ->> 'address' = '3 Zzpp Street' and j -> 'event' ->> 'title' = 'Zzpp secret dinner'
     and j -> 'event' -> 'address' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('guest link to a hidden event, after answering: ' || coalesce(j::text, 'null')); end if;
  -- ... and the stranger who holds no token still gets the private answer
  set local role anon;
  j := public.public_event(ev_h);
  reset role;
  if j -> 'private' = 'true'::jsonb and not (j ? 'title') then ok := ok + 1;
  else problems := problems || ('a hidden event after a guest answered: not private to a stranger: ' || coalesce(j::text, 'null')); end if;
  -- the same guest on the "in the app only" event: their link still shows it and lets them answer
  set local role anon;
  j := public.guest_invite_view(gt_h2);
  reset role;
  if j ->> 'event_id' = ev_h2::text and j -> 'event' ->> 'title' = 'Zzpp app-only dinner' and (j -> 'can_rsvp') = 'true'::jsonb
  then ok := ok + 1; else problems := problems || ('guest link to an "in the app only" event: ' || coalesce(j::text, 'null')); end if;
  set local role anon;
  j := public.guest_rsvp(gt_h2, 'maybe');
  reset role;
  if (j -> 'ok') = 'true'::jsonb and j ->> 'rsvp' = 'maybe' and j -> 'event' ->> 'title' = 'Zzpp app-only dinner' then ok := ok + 1;
  else problems := problems || ('guest answering on an "in the app only" event: ' || coalesce(j::text, 'null')); end if;
  -- a token for another event shows that event only; a made-up token shows nothing
  set local role anon;
  j := public.guest_invite_view(gt_p);
  reset role;
  if j ->> 'event_id' = ev_p::text and not (j ? 'event') and j::text not like '%Zzpp secret%' then ok := ok + 1;
  else problems := problems || ('a token for another event: ' || coalesce(j::text, 'null')); end if;
  set local role anon;
  j := public.guest_invite_view(gen_random_uuid());
  reset role;
  if j is null then ok := ok + 1; else problems := problems || ('a made-up token: ' || j::text); end if;
  set local role anon;
  j := public.guest_rsvp(gen_random_uuid(), 'going');
  reset role;
  if (j -> 'ok') = 'false'::jsonb and j ->> 'why' = 'not_found' and not (j ? 'event') then ok := ok + 1;
  else problems := problems || ('answering with a made-up token: ' || coalesce(j::text, 'null')); end if;
  perform set_config('request.jwt.claims', '{}', true);
