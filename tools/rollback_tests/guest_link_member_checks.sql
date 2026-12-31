-- Checks for the guest_link_member migration (hidden events 11): who can see what through someone else's email link to a
-- hidden event, who joining through a link lets in, who is offered the person who invited them to connect with, and what an
-- invite to a member's address gives.
-- The cast: Zzgl Main with its admin Mara and Tess (on the team); Dana, whose confirmed work address Mara's email invite
-- was sent to; Lee, a member she passes the link to; Ivy, invited in the app. Joining: Jo joined through an invite sent
-- to her own address, Max through Dana's, and Rae, already a member, came by Dana's link again. For part 2, members Mara
-- isn't linked to: Wes (his confirmed work address, on 'anyone'), Sig (her sign-in address),
-- Pat (a work address still waiting), Stu (stopped the business), Opa (left its lists), Bix (her address is blocked for
-- email), Kit (already an email guest), Lou (keeps businesses' lists out), all with the email switch on; not found by email, Tod (switch off), Nul (level
-- and tick null) and Nob (on 'nobody'). Ann is nobody's address. Hana hosts the day-limit checks.
-- pg_temp.zzgl(member, sql) runs one statement as that member (null: signed out) and answers its first value or the
-- refusal; pg_temp.zzgl_n answers how many rows it changed.
-- declare: ma uuid; te uuid; lee uuid; dana uuid; ivy uuid; jo uuid; mx uuid; rae uuid; lou uuid; wes uuid; sig uuid; pat uuid; stu uuid; opa uuid; bix uuid; kit uuid; tod uuid; nul uuid; nob uuid; ha uuid; gus uuid; ola uuid; nop uuid := gen_random_uuid(); bz uuid; ev uuid; ev_a uuid; ev_m uuid; ev_h uuid; sr uuid; n1 uuid; n2 uuid; gd uuid; gj uuid; gx uuid; gsd uuid; gsj uuid; tok uuid; tok_m uuid; tok_s uuid; tok_j uuid; tok_x uuid; c_wes uuid; c_wes2 uuid; c_sig uuid; c_pat uuid; c_stu uuid; c_opa uuid; c_bix uuid; c_kit uuid; c_ann uuid; c_me uuid; c_lou uuid; c_te uuid; c_x uuid; li uuid; j jsonb; j2 jsonb; anon_ jsonb; r record; cnt int; before_ jsonb; st text; bad text; due text;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  update private.join_form_settings set per_minute = 1000 where id;   -- the cast joins in one minute

  create or replace function pg_temp.zzgl(p uuid, q text) returns text language plpgsql as $zz$
  declare said text;
  begin
    if p is null then
      perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    else
      perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated;
    end if;
    begin execute q into said; exception when others then said := sqlstate || ' ' || sqlerrm; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return said;
  end $zz$;
  create or replace function pg_temp.zzgl_n(p uuid, q text) returns text language plpgsql as $zz$
  declare k int; said text;
  begin
    perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true); set local role authenticated;
    begin execute q; get diagnostics k = row_count; said := k::text; exception when others then said := sqlstate; end;
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    return said;
  end $zz$;
  -- would the invite email job take this row? Its own condition (invite_emails_due)
  create or replace function pg_temp.zzgl_due(e uuid, p uuid) returns boolean language sql as $zz$
    select exists (select 1 from public.event_invites i join public.events ev on ev.id = i.event_id
      where i.event_id = e and i.profile_id = p and i.emailed_at is null
        and (i.email_checked_at is null or private.email_back('invite', i.event_id::text || ':' || i.profile_id::text))
        and private.email_due_ok('invite', i.event_id::text || ':' || i.profile_id::text)
        and i.created_at > now() - interval '2 days' and ev.starts_at > now() and not coalesce(ev.cancelled, false));
  $zz$;

  ma := pg_temp.test_member('zzgl.ma', 'Mara', p_business => 'Zzgl Main');
  select business_id into bz from public.business_members where profile_id = ma;
  te := pg_temp.test_member('zzgl.te', 'Tess'); lee := pg_temp.test_member('zzgl.lee', 'Lee'); dana := pg_temp.test_member('zzgl.dana', 'Dana', p_work_email => true);
  ivy := pg_temp.test_member('zzgl.ivy', 'Ivy'); jo := pg_temp.test_member('zzgl.jo', 'Jo'); mx := pg_temp.test_member('zzgl.mx', 'Max'); rae := pg_temp.test_member('zzgl.rae', 'Rae');
  lou := pg_temp.test_member('zzgl.lou', 'Lou'); wes := pg_temp.test_member('zzgl.wes', 'Wes', p_work_email => true);
  sig := pg_temp.test_member('zzgl.sig', 'Sig'); pat := pg_temp.test_member('zzgl.pat', 'Pat'); stu := pg_temp.test_member('zzgl.stu', 'Stu');
  opa := pg_temp.test_member('zzgl.opa', 'Opa'); bix := pg_temp.test_member('zzgl.bix', 'Bix'); kit := pg_temp.test_member('zzgl.kit', 'Kit');
  tod := pg_temp.test_member('zzgl.tod', 'Tod'); nul := pg_temp.test_member('zzgl.nul', 'Nul'); nob := pg_temp.test_member('zzgl.nob', 'Nob');
  ha := pg_temp.test_member('zzgl.ha', 'Hana'); gus := pg_temp.test_member('zzgl.gus', 'Gus');
  update public.profiles set find_level = 'anyone', find_by_email = true where id = wes;
  update public.profiles set find_level = 'exact', find_by_email = true where id in (sig, pat, stu, opa, bix, kit, lou, te);
  update public.profiles set find_level = 'exact', find_by_email = false where id = tod;
  update public.profiles set find_level = 'nobody', find_by_email = true where id = nob;
  insert into public.business_members (business_id, profile_id, role) values (bz, te, 'team');   -- as after an accepted invite
  -- a sign-in with no profile
  insert into auth.users (instance_id, id, aud, role, email, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', nop, 'authenticated', 'authenticated', 'zzgl.nop@example.test', now(), now());

  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (ma, bz, 'Zzgl dinner', now() + interval '7 days', 'Pacific/Auckland', 'Lima', 'hidden') returning id into ev;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility, email_guests)
  values (ma, bz, 'Zzgl app dinner', now() + interval '8 days', 'Pacific/Auckland', 'Lima', 'hidden', false) returning id into ev_a;
  insert into public.events (host_id, business_id, title, starts_at, timezone, city, visibility)
  values (ma, bz, 'Zzgl members', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_m;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, ma, 'Zzgl nights', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 21, 'Lima', 'hidden') returning id into sr;
  select id into n1 from public.events where series_id = sr order by occurs_on limit 1;
  select id into n2 from public.events where series_id = sr order by occurs_on offset 1 limit 1;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id, emailed_at) values (ev, ivy, ma, bz, now());
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, message, rsvp, rsvp_at)
  values (ev, 'Dana Zzgl', 'zzgl.dana@work.example.test', ma, bz, 'For Dana only', 'going', now()) returning id, link_token into gd, tok;
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (ev_m, 'Dana Zzgl', 'zzgl.dana@work.example.test', ma, bz) returning link_token into tok_m;
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (ev, 'Jo Zzgl', 'zzgl.jo@example.test', ma, bz) returning id, link_token into gj, tok_j;
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (n1, 'Dana Zzgl', 'zzgl.dana@work.example.test', ma, bz) returning id, link_token into gsd, tok_s;
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (n1, 'Jo Zzgl', 'ZZGL.jo@example.test', ma, bz) returning id into gsj;

  -- 1. Dana's link to the hidden dinner
  anon_ := pg_temp.zzgl(null, format('select public.guest_invite_view(%L)', tok))::jsonb;
  if anon_ ->> 'event_id' = ev::text and anon_ ->> 'first_name' = 'Dana' and anon_ ->> 'message' = 'For Dana only' and anon_ ->> 'rsvp' = 'going'
     and anon_ -> 'event' ->> 'title' = 'Zzgl dinner' and not anon_ ? 'not_yours' and not anon_ ? 'private'
  then ok := ok + 1; else problems := problems || ('signed out, her link: ' || coalesce(anon_::text, 'nothing')); end if;
  -- Lee: the private answer, word for word, and that it isn't his. Nothing of Dana's or of the event
  select to_jsonb(g) into before_ from public.guest_invites g where g.id = gd;
  j := pg_temp.zzgl(lee, format('select public.guest_invite_view(%L)', tok))::jsonb;
  if j = pg_temp.zzgl(lee, format('select public.public_event(%L)', ev))::jsonb || '{"not_yours": true}'::jsonb and j -> 'private' = 'true'::jsonb
     and j -> 'host' ->> 'name' = 'Zzgl Main' and (select array_agg(k order by k) from jsonb_object_keys(j) k) = array['host', 'not_yours', 'private', 'signed_in']
  then ok := ok + 1; else problems := problems || ('Lee, her link: ' || coalesce(j::text, 'nothing')); end if;
  j := pg_temp.zzgl(lee, format('select public.guest_rsvp(%L, ''not_going'')', tok))::jsonb;
  j2 := pg_temp.zzgl(lee, format('select public.guest_rsvp(%L, ''going'')', gen_random_uuid()))::jsonb;
  if j = '{"ok": false, "why": "not_found"}'::jsonb and j = j2 and (select to_jsonb(g) from public.guest_invites g where g.id = gd) = before_
     and not exists (select 1 from public.rsvps where event_id = ev) and pg_temp.zzgl(lee, format('select private.can_see_event(%L)', ev)) = 'false'
  then ok := ok + 1; else problems := problems || format('Lee answers on her link: %s, a link that isn''t there: %s', j, j2); end if;
  update public.guest_invites set rsvp = 'going' where id = gd;
  -- readers, someone signed in with no profile, and Dana herself signed in: the guest's page, as signed out (connect_to is 3's)
  for r in select * from (values ('the host', ma), ('the team', te), ('invited in the app', ivy), ('signed in, no profile', nop), ('Dana, by her work address', dana)) v(label, pid) loop
    j := pg_temp.zzgl(r.pid, format('select public.guest_invite_view(%L)', tok))::jsonb;
    j2 := pg_temp.zzgl(r.pid, format('select public.guest_rsvp(%L, ''maybe'')', tok))::jsonb;
    if j - 'event' - 'connect_to' = anon_ - 'event' and j -> 'event' ->> 'title' = 'Zzgl dinner' and j2 ->> 'ok' = 'true' and j2 ->> 'rsvp' = 'maybe' and j2 -> 'event' ->> 'title' = 'Zzgl dinner'
       and (select rsvp from public.guest_invites where id = gd) = 'maybe' then ok := ok + 1;
    else problems := problems || format('%s, her link: %s, answering %s', r.label, j, j2); end if;
    update public.guest_invites set rsvp = 'going' where id = gd;
  end loop;
  j := pg_temp.zzgl(null, format('select public.guest_rsvp(%L, ''not_going'')', tok))::jsonb;
  if j ->> 'ok' = 'true' and j ->> 'rsvp' = 'not_going' and (select rsvp from public.guest_invites where id = gd) = 'not_going' then ok := ok + 1;
  else problems := problems || ('signed out, answering: ' || coalesce(j::text, 'nothing')); end if;
  -- a hidden night of a series is a hidden event like any other
  j := pg_temp.zzgl(lee, format('select public.guest_invite_view(%L)', tok_s))::jsonb;
  if j -> 'not_yours' = 'true'::jsonb and not j ? 'event' then ok := ok + 1; else problems := problems || ('Lee, a link to a hidden night: ' || coalesce(j::text, 'nothing')); end if;
  -- the same link to an event that isn't hidden: everyone, as before
  anon_ := pg_temp.zzgl(null, format('select public.guest_invite_view(%L)', tok_m))::jsonb;
  for r in select * from (values ('signed out', null::uuid), ('Lee', lee), ('the team', te), ('Dana', dana)) v(label, pid) loop
    j := pg_temp.zzgl(r.pid, format('select public.guest_invite_view(%L)', tok_m))::jsonb;
    j2 := pg_temp.zzgl(r.pid, format('select public.guest_rsvp(%L, ''going'')', tok_m))::jsonb;
    if j - 'connect_to' = anon_ and j ->> 'event_id' = ev_m::text and j ->> 'first_name' = 'Dana' and not j ? 'event' and not j ? 'not_yours' and j2 ->> 'ok' = 'true' and j2 ->> 'rsvp' = 'going' then ok := ok + 1;
    else problems := problems || format('%s, a link to an event that isn''t hidden: %s, answering %s', r.label, j, j2); end if;
    update public.guest_invites set rsvp = null where link_token = tok_m;
  end loop;

  -- 2. joining through a link (the recorded link, as the join form writes it from the invite's token; hidden_events_helper
  -- walks that whole door). Rae's is written by the join form's own call
  st := concat_ws(' ', pg_temp.zzgl(jo, format('select private.can_see_event(%L)', ev)), pg_temp.zzgl(mx, format('select private.can_see_event(%L)', ev)), pg_temp.zzgl(jo, format('select private.can_see_series(%L)', sr)));
  if st = 'false false false' then ok := ok + 1; else problems := problems || ('before joining through a link: ' || st); end if;
  update public.signups set guest_invite_id = gj where id = (select joined_signup from public.profiles where id = jo);
  update public.signups set guest_invite_id = gd where id = (select joined_signup from public.profiles where id = mx);
  perform pg_temp.zzgl(null, format('select public.signup_repeat_doors(%L, %L::jsonb)::text', 'zzgl.rae@example.test',
    jsonb_build_array(jsonb_build_object('g', tok, 'e', ev), jsonb_build_object('g', tok_s, 'e', n1))));
  if (select count(*) from public.signup_doors d where d.member_id = rae and d.guest_invite_id in (gd, gsd) and d.repeat_of is not null) = 2 then ok := ok + 1;
  else problems := problems || 'coming again by someone else''s link: the doors weren''t written'::text; end if;
  for r in select * from (values ('joined, sent to her own address', jo, 'true 1'), ('joined through someone else''s', mx, 'false 0'), ('a member, by someone else''s', rae, 'false 0')) v(label, pid, want) loop
    st := concat_ws(' ', pg_temp.zzgl(r.pid, format('select private.can_see_event(%L)', ev)), pg_temp.zzgl(r.pid, format('select count(*) from public.events where id = %L', ev)));
    if st = r.want then ok := ok + 1; else problems := problems || format('%s, the event: %s', r.label, st); end if;
  end loop;
  -- the same for a hidden series, by an invite to one of its nights. Jo's by a kept door
  update public.signups set guest_invite_id = gsd where id = (select joined_signup from public.profiles where id = mx);
  insert into public.signup_doors (signup_id, member_id, position, kind, guest_invite_id, proof)
  select p.joined_signup, jo, 20, 'event_invite', gsj, 'proven' from public.profiles p where p.id = jo;
  for r in select * from (values ('joined, sent to her own address', jo, 'true true true 1'), ('joined through someone else''s', mx, 'false false false 0'), ('a member, by someone else''s', rae, 'false false false 0')) v(label, pid, want) loop
    st := concat_ws(' ', pg_temp.zzgl(r.pid, format('select private.can_see_series(%L)', sr)), pg_temp.zzgl(r.pid, format('select private.can_see_event(%L)', n1)),
      pg_temp.zzgl(r.pid, format('select private.can_see_event(%L)', n2)), pg_temp.zzgl(r.pid, format('select count(*) from public.event_series where id = %L', sr)));
    if st = r.want then ok := ok + 1; else problems := problems || format('%s, the series: %s', r.label, st); end if;
  end loop;
  -- and for the "regular" tick when a place on the team ends
  insert into public.business_members (business_id, profile_id, role) values (bz, jo, 'team'), (bz, mx, 'team'), (bz, rae, 'team');
  insert into public.series_regulars (series_id, profile_id) values (sr, jo), (sr, mx), (sr, rae);
  for r in select * from (values ('joined, sent to her own address', jo, 1), ('joined through someone else''s', mx, 0), ('a member, by someone else''s', rae, 0)) v(label, pid, want) loop
    st := pg_temp.zzgl(ma, format('select public.team_remove(%L, %L)', bz, r.pid));
    if st like '%"removed"%' and (select count(*) from public.series_regulars where series_id = sr and profile_id = r.pid) = r.want
       and pg_temp.zzgl(r.pid, format('select private.can_see_series(%L)', sr)) = (r.want = 1)::text then ok := ok + 1;
    else problems := problems || format('off the team, %s: %s', r.label, st); end if;
  end loop;

  -- 3. who the page offers to connect with: only the member whose own invite it is, on any event
  j := pg_temp.zzgl(dana, format('select public.guest_invite_view(%L) -> ''connect_to''', tok))::jsonb;
  j2 := pg_temp.zzgl(dana, format('select public.guest_invite_view(%L) -> ''connect_to''', tok_m))::jsonb;
  if j = jsonb_build_object('id', ma, 'first_name', 'Mara') and j2 = j
     and pg_temp.zzgl(dana, format('select public.guest_rsvp(%L, ''going'') -> ''connect_to''', tok_m))::jsonb = j then ok := ok + 1;
  else problems := problems || format('Dana, who to connect with: %s; not hidden: %s', j, j2); end if;
  bad := '';
  for r in select v.label, v.pid, t.tk from (values ('signed out', null::uuid), ('no profile', nop), ('Lee', lee), ('the host', ma), ('the team', te), ('invited in the app', ivy)) v(label, pid),
      (values (tok), (tok_m)) t(tk) loop
    j := pg_temp.zzgl(r.pid, format('select public.guest_invite_view(%L)', r.tk))::jsonb;
    if j is null or j ? 'connect_to' then bad := bad || format(' %s: %s;', r.label, j); end if;
  end loop;
  if bad = '' then ok := ok + 1; else problems := problems || ('offered someone to connect with:' || bad); end if;
  -- whoever made it: Gus, then nobody recorded, the office account, Dana herself, and Gus going
  select p.id into ola from public.profiles p where p.backoffice limit 1;
  if ola is null then   -- none here: one made for the test
    ola := pg_temp.test_member('zzgl.off', 'Ola');
    update public.profiles set backoffice = true where id = ola;
  end if;
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by) values (ev_m, 'Dana again', 'zzgl.dana@example.test', gus) returning id, link_token into gx, tok_x;
  st := pg_temp.zzgl(dana, format('select public.guest_invite_view(%L) -> ''connect_to'' ->> ''first_name''', tok_x));
  bad := case when st = 'Gus' then '' else format(' Gus: %s;', coalesce(st, 'nobody')) end;
  for r in select * from (values ('nobody recorded', null::uuid), ('the office account', ola), ('Dana herself', dana)) v(label, pid) loop
    update public.guest_invites set invited_by = r.pid where id = gx;
    j := pg_temp.zzgl(dana, format('select public.guest_invite_view(%L)', tok_x))::jsonb;
    if j ->> 'event_id' is distinct from ev_m::text or j ? 'connect_to' then bad := bad || format(' %s: %s;', r.label, j); end if;
  end loop;
  update public.guest_invites set invited_by = gus where id = gx;
  update public.profiles set deleting_at = now() where id = gus;
  j := pg_temp.zzgl(dana, format('select public.guest_invite_view(%L)', tok_x))::jsonb;
  if j ->> 'event_id' is distinct from ev_m::text or j ? 'connect_to' then bad := bad || format(' going: %s;', j); end if;
  if bad = '' then ok := ok + 1; else problems := problems || ('who made the invite:' || bad); end if;
  delete from public.guest_invites where id = gx;
  -- Dana presses Connect: an ordinary request, recorded as made from an event invite, and nothing is offered again,
  -- waiting or accepted. Jo is asked by Mara: the other direction counts too
  j := pg_temp.zzgl(dana, format('select public.connect_request(%L, null, ''event_invite'')', ma))::jsonb;
  if (select array_agg(k order by k) from jsonb_object_keys(j) k) = array['connection_id', 'new', 'requests', 'state'] and j ->> 'state' = 'request_sent' and j ->> 'new' = 'true'
     and (select source || ' ' || status from public.connections where requester = dana and addressee = ma) = 'event_invite pending'
     and (select source from public.connection_requests where requester = dana and addressee = ma) = 'event_invite'
     and pg_temp.zzgl(ma, 'select public.my_requests() -> ''received'' -> 0 ->> ''source''') = 'event_invite'
     and not pg_temp.zzgl(dana, format('select public.guest_invite_view(%L)', tok))::jsonb ? 'connect_to' then ok := ok + 1;
  else problems := problems || ('Dana asks to connect: ' || coalesce(j::text, 'nothing')); end if;
  st := pg_temp.zzgl(ma, format('select public.connection_accept(%L) ->> ''state''', j ->> 'connection_id'));
  if st = 'connected' and not pg_temp.zzgl(dana, format('select public.guest_invite_view(%L)', tok))::jsonb ? 'connect_to'
     and (select f.source from public.first_links f where f.member_a = least(ma, dana) and f.member_b = greatest(ma, dana)) = 'event_invite' then ok := ok + 1;
  else problems := problems || ('Mara accepts: ' || coalesce(st, 'nothing')); end if;
  st := pg_temp.zzgl(jo, format('select public.guest_invite_view(%L) -> ''connect_to'' ->> ''first_name''', tok_j));
  perform pg_temp.zzgl(ma, format('select public.connect_request(%L, null, ''zzgl_no_such'')', jo));
  if st = 'Mara' and (select source from public.connections where requester = ma and addressee = jo) = 'app'
     and not pg_temp.zzgl(jo, format('select public.guest_invite_view(%L)', tok_j))::jsonb ? 'connect_to' then ok := ok + 1;
  else problems := problems || ('asked the other way, or a source nobody knows: ' || coalesce(st, 'nothing')); end if;

  -- 4. the column and who may touch it: members read event_invites by its column list, without the note (new-look 58 part 2:
  --    it comes through my_invites, which leaves out a note from someone you block), and nothing more
  select string_agg(v.c, ' ') into bad from unnest(array['event_id', 'profile_id', 'invited_by', 'business_id', 'created_at', 'seen_at', 'message']) v(c)
  where has_column_privilege('authenticated', 'public.event_invites', v.c, 'SELECT') = (v.c = 'message');
  if bad is null and pg_temp.zzgl(ma, 'select count(*) from (select event_id, profile_id, invited_by, business_id, created_at, seen_at from public.event_invites) x') ~ '^\d+$'
     and pg_temp.zzgl(ivy, 'select count(event_id) from public.event_invites') = '1'
  then ok := ok + 1; else problems := problems || ('who reads event_invites'' columns: ' || coalesce(bad, 'the select failed')); end if;
  select string_agg(v.rl || ' ' || v.c || ' ' || v.op, ', ') into bad
  from (select rl, c, op from unnest(array['anon', 'authenticated']) rl, unnest(array['offline_id', 'by_address', 'list_id']) c, unnest(array['SELECT', 'INSERT', 'UPDATE', 'REFERENCES']) op) v
  where has_column_privilege(v.rl, 'public.event_invites', v.c, v.op);
  if bad is null and pg_temp.zzgl_n(ivy, 'select offline_id from public.event_invites') = '42501' and pg_temp.zzgl_n(ma, 'select by_address from public.event_invites') = '42501' and pg_temp.zzgl_n(ma, 'update public.event_invites set offline_id = null') = '42501'
     and not exists (select 1 from unnest(array['anon', 'authenticated']) rl, unnest(array['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) op
       where has_table_privilege(rl, 'public.event_invites', op) or (op in ('INSERT', 'UPDATE') and has_any_column_privilege(rl, 'public.event_invites', op)))
  then ok := ok + 1; else problems := problems || ('grants on event_invites: ' || coalesce(bad, 'a write')); end if;
  select count(*) into cnt from pg_constraint k join pg_attribute a on a.attrelid = k.conrelid and a.attnum = k.conkey[1]
  where k.conrelid = 'public.event_invites'::regclass and k.contype = 'f' and k.confdeltype = 'n' and a.attname = 'offline_id' and k.confrelid = 'public.offline_contacts'::regclass;
  if cnt = 1 then ok := ok + 1; else problems := problems || 'offline_id: no foreign key, or not set null'::text; end if;
  select string_agg(v.rl || ' ' || v.f, ', ') into bad
  from (select rl, f from unnest(array['anon', 'authenticated']) rl, unnest(array['private.invite_check_known(uuid, uuid[], uuid[])', 'private.guest_invite_own(uuid, uuid)',
    'private.found_by_email(uuid)', 'private.guest_link_not_yours(uuid)', 'private.guest_connect_to(uuid, uuid)']) f) v where has_function_privilege(v.rl, v.f, 'execute');
  if bad is null and has_function_privilege('anon', 'public.guest_invite_view(uuid)', 'execute') and has_function_privilege('authenticated', 'public.guest_invite_view(uuid)', 'execute')
     and has_function_privilege('anon', 'public.guest_rsvp(uuid, text)', 'execute') and has_function_privilege('authenticated', 'public.guest_rsvp(uuid, text)', 'execute')
     and has_function_privilege('authenticated', 'public.connect_request(uuid, text, text)', 'execute') and not has_function_privilege('anon', 'public.connect_request(uuid, text, text)', 'execute')
     and has_function_privilege('authenticated', 'private.can_see_event(uuid)', 'execute') and has_function_privilege('authenticated', 'private.can_see_series(uuid)', 'execute')
     and not has_function_privilege('anon', 'private.can_see_event(uuid)', 'execute') and not has_function_privilege('authenticated', 'private.team_place_end(uuid, uuid, text)', 'execute')
  then ok := ok + 1; else problems := problems || ('who may call the functions is wrong: ' || coalesce(bad, 'an older one')); end if;

  -- 5. part 2: Mara's contacts, none of them linked to her
  st := pg_temp.zzgl(pat, 'select public.work_email_add(''zzgl.pat@work.example.test'')');
  if private.address_member('zzgl.pat@work.example.test') is not null or not exists (select 1 from public.work_email_requests where profile_id = pat) then
    problems := problems || ('Pat''s work address isn''t waiting: ' || coalesce(st, 'nothing')); end if;
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values (stu, 'business', bz, 'invites', 'muted', 'email_link');
  insert into public.list_optouts (profile_id, business_id) values (opa, bz);
  insert into public.email_blocks (email, reason) values ('zzgl.bix@example.test', 'bounced');
  insert into public.offline_contacts (owner, name, email) values (ma, 'Wes from work', ' ZZGL.wes@work.example.test ') returning id into c_wes;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Wes at home', 'zzgl.wes@example.test') returning id into c_wes2;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Sig', 'zzgl.sig@example.test') returning id into c_sig;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Pat', 'zzgl.pat@work.example.test') returning id into c_pat;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Stu', 'zzgl.stu@example.test') returning id into c_stu;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Opa', 'zzgl.opa@example.test') returning id into c_opa;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Bix', 'zzgl.bix@example.test') returning id into c_bix;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Kit', 'zzgl.kit@example.test') returning id into c_kit;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Ann', 'zzgl.ann@example.test') returning id into c_ann;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Me', 'zzgl.ma@example.test') returning id into c_me;
  insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (ev, 'Kit', 'zzgl.kit@example.test', ma, bz);

  -- picked by id, someone not linked is still refused; and so are they to the old check
  j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L, %L]::uuid[])', ev, wes, sig))::jsonb;
  if j ->> 'total' = '0' and j -> 'skipped' ->> 'not_linked' = '2' then ok := ok + 1; else problems := problems || ('not linked, by id: ' || coalesce(j::text, 'nothing')); end if;
  -- a work address: the ticket's example 2, on its own
  j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L]::uuid[], ''Come along'')', ev, c_wes))::jsonb;
  select * into r from public.event_invites where event_id = ev and profile_id = wes;
  if j = '{"total": 1, "guests": 0, "already": 0, "invited": 1, "skipped": {"stopped": 0, "app_only": 0, "not_linked": 0, "daily_limit": 0, "unavailable": 0}, "left_out": []}'::jsonb
     and r.invited_by = ma and r.offline_id = c_wes and r.by_address and r.message = 'Come along'
     and pg_temp.zzgl(wes, format('select title from public.events where id = %L', ev)) = 'Zzgl dinner'
     and pg_temp.zzgl(wes, 'select public.my_invites()')::jsonb @> jsonb_build_array(jsonb_build_object('event_id', ev))
  then ok := ok + 1; else problems := problems || ('a confirmed work address: ' || coalesce(j::text, 'nothing')); end if;
  -- the rest together: Wes twice over is already in, Sig and Bix are members, Pat and Ann guests, Kit stays a guest,
  -- Stu stopped, Opa left, Mara herself is dropped
  j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, %L::uuid[])', ev, array[c_wes, c_wes2, c_sig, c_pat, c_stu, c_opa, c_bix, c_kit, c_ann, c_me]))::jsonb;
  if j = '{"total": 4, "guests": 2, "already": 2, "invited": 2, "skipped": {"stopped": 1, "app_only": 0, "not_linked": 0, "daily_limit": 0, "unavailable": 1}, "left_out": []}'::jsonb
  then ok := ok + 1; else problems := problems || ('the contacts together: ' || coalesce(j::text, 'nothing')); end if;
  if (select count(*) from public.event_invites where event_id = ev and profile_id in (sig, bix)) = 2
     and not exists (select 1 from public.event_invites where event_id = ev and profile_id in (pat, stu, opa, kit, ma)) then ok := ok + 1;
  else problems := problems || 'the wrong members were invited'::text; end if;
  select string_agg(split_part(g.guest_email, '@', 1), ' ' order by g.guest_email) into st from public.guest_invites g where g.event_id = ev;
  if st = 'zzgl.ann zzgl.dana zzgl.jo zzgl.kit zzgl.pat' then ok := ok + 1; else problems := problems || ('the guest list: ' || coalesce(st, 'nobody')); end if;
  -- a member an email can't find is a guest, and the answer is the one anybody's address gets. The null level is written
  -- past the trigger that fills it
  alter table public.profiles disable trigger profiles_find_level;
  update public.profiles set find_level = null, find_by_email = null where id = nul;
  alter table public.profiles enable trigger profiles_find_level;
  if (select find_level is null and find_by_email is null from public.profiles where id = nul) then ok := ok + 1; else problems := problems || 'no null level to try'::text; end if;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Zed', 'zzgl.zed@example.test') returning id into c_x;
  j2 := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L]::uuid[])', ev, c_x))::jsonb;
  for r in select * from (values ('tick off', tod, 'zzgl.tod@example.test'), ('null level and tick', nul, 'zzgl.nul@example.test'), ('nobody, tick on', nob, 'zzgl.nob@example.test')) v(label, pid, em) loop
    insert into public.offline_contacts (owner, name, email) values (ma, 'Zzgl ' || r.label, r.em) returning id into c_x;
    j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L]::uuid[])', ev, c_x))::jsonb;
    if private.address_member(r.em) = r.pid and j = j2 and j ->> 'guests' = '1' and j ->> 'invited' = '0' and not exists (select 1 from public.event_invites where event_id = ev and profile_id = r.pid)
       and exists (select 1 from public.guest_invites where event_id = ev and guest_email = r.em and offline_id = c_x) then ok := ok + 1;
    else problems := problems || format('%s: %s, anyone %s', r.label, j, j2); end if;
  end loop;
  -- the mail: the job takes a matched member's row as any invite's; the check decides, and a blocked address gets none
  if pg_temp.zzgl_due(ev, wes) and pg_temp.zzgl_due(ev, sig) and not pg_temp.zzgl_due(ev, ivy) and not private.can_email(bix, 'invites', 'business', bz)
  then ok := ok + 1; else problems := problems || 'the invite email job: wrong rows are due'::text; end if;
  select string_agg(split_part(x ->> 'email', '@', 1), ' ' order by x ->> 'email') into due from jsonb_array_elements(public.invite_emails_due(100)) x where x ->> 'event_id' = ev::text;
  if due = 'zzgl.sig zzgl.wes' and not exists (select 1 from jsonb_array_elements(public.invite_emails_due(100)) x where x ->> 'event_id' = ev::text) then ok := ok + 1;
  elsif (select count(*) from public.event_invites where emailed_at is null and email_checked_at is null and created_at > now() - interval '2 days') > 0 then
    skipped := skipped || 'the email job''s own answer: too many other invites are waiting here'::text;
  else problems := problems || ('the invite email job sends to: ' || coalesce(due, 'nobody')); end if;
  -- the host sees a matched member as any invited member, with no word of the address
  j := pg_temp.zzgl(ma, format('select public.event_invite_people(%L)', ev))::jsonb;
  if (select count(*) = 1 and bool_and(x ->> 'name' = 'Wes Zzmember' and not x ? 'guest') from jsonb_array_elements(j) x where x ->> 'profile_id' = wes::text)
     and position('@' in j::text) = 0 then ok := ok + 1; else problems := problems || 'the host''s list shows a matched member otherwise'::text; end if;
  -- in the app only: the member is invited, the one who isn't on the app is left out
  j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L, %L, %L]::uuid[])', ev_a, c_wes2, c_ann, c_pat))::jsonb;
  if j ->> 'invited' = '1' and j ->> 'guests' = '0' and j -> 'skipped' ->> 'app_only' = '2' and j -> 'left_out' = '["Ann", "Pat"]'::jsonb
     and exists (select 1 from public.event_invites where event_id = ev_a and profile_id = wes) and not exists (select 1 from public.guest_invites where event_id = ev_a)
  then ok := ok + 1; else problems := problems || ('in the app only: ' || coalesce(j::text, 'nothing')); end if;
  -- the member's other refusals hold: the switch that keeps businesses' lists out; and, on Mara's own event with no
  -- business, a stop of Mara herself (Stu's stop was of the business, so he is invited)
  update public.profile_private set business_lists = false where id = lou;
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values (opa, 'person', ma, 'invites', 'muted', 'email_link');
  insert into public.offline_contacts (owner, name, email) values (ma, 'Lou', 'zzgl.lou@example.test') returning id into c_lou;
  insert into public.events (host_id, title, starts_at, timezone, city, visibility) values (ma, 'Zzgl own', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_h;
  j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L]::uuid[])', ev_a, c_lou))::jsonb;
  j2 := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L, %L]::uuid[])', ev_h, c_stu, c_opa))::jsonb;
  if j ->> 'total' = '0' and j -> 'skipped' ->> 'unavailable' = '1' and j -> 'skipped' ->> 'app_only' = '0'
     and j2 ->> 'invited' = '1' and j2 ->> 'guests' = '0' and j2 -> 'skipped' ->> 'unavailable' = '1'
  then ok := ok + 1; else problems := problems || format('the switch, and a stop of a person: %s, %s', j, j2); end if;
  -- from a list that holds the contact; and someone linked who is picked both ways is invited as picked, not by the contact
  insert into public.lists (owner, name, created_by) values (ma, 'Zzgl list', ma) returning id into li;
  insert into public.list_members (list_id, offline_id, added_by) values (li, c_sig, ma), (li, c_ann, ma);
  j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, %L)', ev_m, li))::jsonb;
  if j ->> 'invited' = '1' and j ->> 'guests' = '1' and exists (select 1 from public.event_invites where event_id = ev_m and profile_id = sig and list_id = li and offline_id = c_sig)
  then ok := ok + 1; else problems := problems || ('from a list: ' || coalesce(j::text, 'nothing')); end if;
  insert into public.offline_contacts (owner, name, email) values (ma, 'Tess', 'zzgl.te@example.test') returning id into c_te;
  j := pg_temp.zzgl(ma, format('select public.invite_people_to_event(%L, null, array[%L, %L]::uuid[])', ev_m, te, c_te))::jsonb;
  if j ->> 'total' = '1' and j ->> 'invited' = '1' and exists (select 1 from public.event_invites where event_id = ev_m and profile_id = te and offline_id is null and by_address is null)
  then ok := ok + 1; else problems := problems || ('picked both ways: ' || coalesce(j::text, 'nothing')); end if;
  -- Mara deletes the contact: Wes stays invited
  st := pg_temp.zzgl_n(ma, format('delete from public.offline_contacts where id = %L', c_wes));
  if st = '1' and exists (select 1 from public.event_invites where event_id = ev and profile_id = wes and offline_id is null and by_address) then ok := ok + 1;
  else problems := problems || ('the contact deleted: ' || st); end if;
  -- 6. 200 addresses a day, a member's counted like a guest's. Hana has asked 198 guests and one member by a contact today
  insert into public.events (host_id, title, starts_at, timezone, city, visibility) values (ha, 'Zzgl full', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_h;
  insert into public.guest_invites (event_id, guest_email, invited_by) select ev_h, 'zzgl.full' || i || '@example.test', ha from generate_series(1, 198) i;
  insert into public.offline_contacts (owner, name, email, created_at) values (ha, 'Lou', 'zzgl.lou@example.test', now() - interval '9 hours') returning id into c_lou;
  insert into public.offline_contacts (owner, name, email, created_at) values (ha, 'Wes', 'zzgl.wes@work.example.test', now() - interval '8 hours') returning id into c_wes;
  insert into public.offline_contacts (owner, name, email, created_at) values (ha, 'Sig', 'zzgl.sig@example.test', now() - interval '7 hours') returning id into c_sig;
  insert into public.offline_contacts (owner, name, email, created_at) values (ha, 'Ann', 'zzgl.ann@example.test', now() - interval '10 hours') returning id into c_ann;
  insert into public.event_invites (event_id, profile_id, invited_by, offline_id, by_address) values (ev_h, lou, ha, c_lou, true);
  -- one place left: the first member has it; the second and the guest are over, both told as over the day's limit
  j := pg_temp.zzgl(ha, format('select public.invite_people_to_event(%L, null, array[%L, %L, %L, %L]::uuid[])', ev_h, c_sig, c_wes, c_ann, c_lou))::jsonb;
  if j ->> 'invited' = '1' and j ->> 'guests' = '0' and j ->> 'already' = '1' and j -> 'skipped' ->> 'daily_limit' = '2'
     and exists (select 1 from public.event_invites where event_id = ev_h and profile_id = wes and offline_id = c_wes)
     and not exists (select 1 from public.event_invites where event_id = ev_h and profile_id = sig) and not exists (select 1 from public.guest_invites where event_id = ev_h and guest_email ~ 'sig|ann')
  then ok := ok + 1; else problems := problems || ('one place left today: ' || coalesce(j::text, 'nothing')); end if;
  j := pg_temp.zzgl(ha, format('select public.invite_people_to_event(%L, null, array[%L, %L]::uuid[])', ev_h, c_ann, c_sig))::jsonb;
  if j ->> 'total' = '0' and j -> 'skipped' ->> 'daily_limit' = '2' then ok := ok + 1; else problems := problems || ('none left today: ' || coalesce(j::text, 'nothing')); end if;
  -- Hana deletes the contact Wes's invite came from: his place is still used
  st := pg_temp.zzgl_n(ha, format('delete from public.offline_contacts where id = %L', c_wes));
  j := pg_temp.zzgl(ha, format('select public.invite_people_to_event(%L, null, array[%L, %L]::uuid[])', ev_h, c_ann, c_sig))::jsonb;
  if st = '1' and j ->> 'total' = '0' and j -> 'skipped' ->> 'daily_limit' = '2' then ok := ok + 1; else problems := problems || format('the day''s limit, a contact deleted: %s, %s', st, j); end if;
  delete from public.event_invites where event_id = ev_h and profile_id = sig;   -- so the next check stands on its own
  delete from public.guest_invites where event_id = ev_h and guest_email = 'zzgl.ann@example.test';
  -- Lou's was the day before yesterday: one place again, and a guest doesn't get a second
  update public.event_invites set created_at = now() - interval '2 days' where event_id = ev_h and profile_id = lou;
  j := pg_temp.zzgl(ha, format('select public.invite_people_to_event(%L, null, array[%L, %L]::uuid[])', ev_h, c_ann, c_sig))::jsonb;
  if j ->> 'invited' = '1' and j ->> 'guests' = '0' and j -> 'skipped' ->> 'daily_limit' = '1' then ok := ok + 1; else problems := problems || ('one place again: ' || coalesce(j::text, 'nothing')); end if;
  -- the contact and the same member picked in one call: the address is what lets Sig through, so she takes Rae's last place
  insert into public.events (host_id, title, starts_at, timezone, city, visibility) values (rae, 'Zzgl nearly full', now() + interval '9 days', 'Pacific/Auckland', 'Lima', 'members') returning id into ev_h;
  insert into public.guest_invites (event_id, guest_email, invited_by) select ev_h, 'zzgl.near' || i || '@example.test', rae from generate_series(1, 199) i;
  insert into public.offline_contacts (owner, name, email) values (rae, 'Sig', 'zzgl.sig@example.test') returning id into c_sig;
  insert into public.offline_contacts (owner, name, email) values (rae, 'Wes', 'zzgl.wes@example.test') returning id into c_wes;
  insert into public.offline_contacts (owner, name, email) values (rae, 'Lou', 'zzgl.lou@example.test') returning id into c_lou;
  insert into public.offline_contacts (owner, name, email) values (rae, 'Ann', 'zzgl.ann@example.test') returning id into c_ann;
  j := pg_temp.zzgl(rae, format('select public.invite_people_to_event(%L, null, array[%L, %L]::uuid[])', ev_h, c_sig, sig))::jsonb;
  j2 := pg_temp.zzgl(rae, format('select public.invite_people_to_event(%L, null, array[%L, %L, %L]::uuid[])', ev_h, c_ann, c_wes, wes))::jsonb;
  if j ->> 'total' = '1' and j ->> 'invited' = '1' and j2 ->> 'total' = '0' and j2 -> 'skipped' ->> 'daily_limit' = '2' and j2 -> 'skipped' ->> 'not_linked' = '0'
     and (select offline_id from public.event_invites where event_id = ev_h and profile_id = sig) = c_sig
  then ok := ok + 1; else problems := problems || format('the day''s limit, contact and member picked together: %s, then %s', j, j2); end if;
  -- someone linked needs no address to be let through: no place taken, none needed
  insert into public.connections (requester, addressee, status, source, accepted_at) values (rae, lou, 'accepted', 'app', now());
  j := pg_temp.zzgl(rae, format('select public.invite_people_to_event(%L, null, array[%L]::uuid[])', ev_h, c_lou))::jsonb;
  if j ->> 'invited' = '1' and j -> 'skipped' ->> 'daily_limit' = '0' and exists (select 1 from public.event_invites where event_id = ev_h and profile_id = lou and offline_id = c_lou and by_address is null)
  then ok := ok + 1; else problems := problems || ('the day''s limit, someone linked: ' || coalesce(j::text, 'nothing')); end if;
  perform set_config('request.jwt.claims', '{}', true);
