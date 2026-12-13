-- Checks for 20261211233427_members_only_reads.sql (ticket 05). Who reads what: a sign-in with no profile (Nell, an approved email
-- that hasn't saved a profile yet), two members (Mia, a business admin who hosts a members-only night; Oto, an
-- organizer of it with a public RSVP and a work face), a member who chose "Hide for 30 days" (Dee), and a stranger.
-- Nell reads no profile, event, RSVP, team, business, organizer, series or work face; she can still open a card link
-- (with and without a share tag) and the public event page (area only, no members-only description), and save her own
-- profile, after which she reads like any member. Members read as before; strangers keep the public functions.
-- declare: m uuid; o uuid; nl uuid; d uuid; bz uuid; ev uuid; ev2 uuid; sr uuid; ccode uuid; cl_m text; cl_o text; cl_n text; cl_d text; cnt int; j jsonb; txt text; em text; lh jsonb;
  m := gen_random_uuid(); o := gen_random_uuid(); nl := gen_random_uuid(); d := gen_random_uuid();
  em := 'zzmo.n.' || substr(md5(random()::text), 1, 6) || '@example.test';
  perform set_config('request.jwt.claims', '{}', true);
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.e, now(), '{}', '{}', now(), now()
  from (values (m, 'zzmo.m@example.test'), (o, 'zzmo.o@example.test'), (nl, em), (d, 'zzmo.d@example.test')) v(id, e);
  insert into public.profiles (id, handle, first_name, last_name, city, locale, searchable)   -- listed: since ticket 32
  select v.id, 'zzmo_' || substr(replace(v.id::text, '-', ''), 1, 10), v.fn, 'Zzmoqa', 'Lima', 'en', true   -- members read only the listed
  from (values (m, 'Mia'), (o, 'Oto'), (d, 'Dee')) v(id, fn);
  update public.profiles set deleting_at = now() where id = d;
  insert into public.signups (first_name, last_name, email, city, consent, consent_text, approved)
  values ('Nell', 'Zzmoqa', em, 'Lima', true, 'test', true);
  insert into public.businesses (name, handle, created_by) values ('Zzmo Records', 'zzmo' || substr(md5(random()::text), 1, 8), m) returning id into bz;
  insert into public.business_members (business_id, profile_id, role) values (bz, m, 'admin') on conflict do nothing;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility, description)
  values (m, bz, 'Zzmo members night', now() + interval '5 days', 'Pacific/Auckland', 'Bar', '1 Zzmo Street', 'Lima', 'members', 'ZZMO secret plan')
  returning id into ev;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, address, city, visibility)
  values (m, bz, 'Zzmo open night', now() + interval '6 days', 'Pacific/Auckland', 'Bar', '2 Zzmo Street', 'Lima', 'public') returning id into ev2;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, address)
  values (bz, m, 'Zzmo Thursdays', 'Pacific/Auckland', '19:00', current_date + 7, '3 Zzmo Street') returning id into sr;
  insert into public.event_organizers (event_id, profile_id) values (ev, o);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, o, 'going', 'public');
  insert into public.work_emails (profile_id, email, business_id, title, position) values (o, 'oto@zzmo.example.test', bz, 'Booker', 0);
  select c.code into ccode from public.cards c where c.profile_id = m and c.kind = 'personal' limit 1;
  if ccode is null then insert into public.cards (profile_id, kind) values (m, 'personal') returning cards.code into ccode; end if;
  cl_m := json_build_object('sub', m, 'role', 'authenticated', 'email', 'zzmo.m@example.test')::text;
  cl_o := json_build_object('sub', o, 'role', 'authenticated', 'email', 'zzmo.o@example.test')::text;
  cl_n := json_build_object('sub', nl, 'role', 'authenticated', 'email', em)::text;
  cl_d := json_build_object('sub', d, 'role', 'authenticated', 'email', 'zzmo.d@example.test')::text;

  -- 1. the helper and the rules
  if exists (select 1 from pg_proc where oid = to_regprocedure('private.is_member()') and prosecdef and provolatile = 's'
             and array_to_string(proconfig, ',') like 'search_path=%')
     and not coalesce(has_function_privilege('anon', to_regprocedure('private.is_member()')::oid, 'execute'), true)
  then ok := ok + 1; else problems := problems || 'private.is_member() missing, not security definer and stable, or callable by strangers'::text; end if;
  select count(*) into cnt from pg_policies where schemaname = 'public' and cmd = 'SELECT' and 'authenticated' = any(roles)
    and tablename in ('profiles', 'events', 'rsvps', 'business_members', 'businesses', 'event_organizers', 'event_series')
    and qual not like '%is_member()%';
  if cnt = 0 then ok := ok + 1; else problems := problems || format('%s member read rules don''t ask is_member()', cnt); end if;
  if (select qual from pg_policies where schemaname = 'public' and tablename = 'events' and policyname = 'anyone reads public events') = '(visibility = ''public''::text)'
  then ok := ok + 1; else problems := problems || 'the strangers'' rule on events changed'::text; end if;

  -- 2. a sign-in with no profile: can't read any of it
  perform set_config('request.jwt.claims', cl_n, true);
  set local role authenticated;
  select count(*) into cnt from public.profiles where id in (m, o, d);
  if cnt = 0 then ok := ok + 1; else problems := problems || format('no profile: read %s profiles', cnt); end if;
  select count(*) into cnt from public.profiles where id = nl;   -- her own row: none yet, and asking doesn't fail
  if cnt = 0 then ok := ok + 1; else problems := problems || 'no profile: has a profile row?'::text; end if;
  select count(*), max(address) into cnt, txt from public.events where id in (ev, ev2);
  if cnt = 0 and txt is null then ok := ok + 1; else problems := problems || format('no profile: read %s events (address %s)', cnt, coalesce(txt, '-')); end if;
  select count(*) into cnt from public.rsvps where event_id = ev;
  if cnt = 0 then ok := ok + 1; else problems := problems || format('no profile: read %s RSVPs', cnt); end if;
  select count(*) into cnt from public.business_members where business_id = bz;
  if cnt = 0 then ok := ok + 1; else problems := problems || format('no profile: read %s team rows', cnt); end if;
  select count(*) into cnt from public.businesses where id = bz;
  if cnt = 0 then ok := ok + 1; else problems := problems || 'no profile: read a business'::text; end if;
  select count(*) into cnt from public.event_organizers where event_id = ev;
  if cnt = 0 then ok := ok + 1; else problems := problems || 'no profile: read an organizer'::text; end if;
  select count(*) into cnt from public.event_series where id = sr;
  if cnt = 0 then ok := ok + 1; else problems := problems || 'no profile: read a series (and its address)'::text; end if;
  select count(*) into cnt from public.member_work(o);
  if cnt = 0 then ok := ok + 1; else problems := problems || 'no profile: read a member''s work faces'::text; end if;
  -- the card link opens, and the open is counted as a stranger's
  begin
    j := public.open_card('anything', ccode, null, null);
    if j is not null and j ->> 'first_name' = 'Mia' and (j ->> 'member')::boolean = false then ok := ok + 1;
    else problems := problems || ('no profile: open_card returned no card, or not member=false: ' || coalesce(j::text, 'null')); end if;
    j := public.open_card('anything', ccode, null, 'zzmotag01');
    if j is not null then ok := ok + 1; else problems := problems || 'no profile: open_card with a tag returned no card'::text; end if;
  exception when others then problems := problems || ('no profile: open_card failed: ' || sqlerrm); end;
  -- the public event page: area only, no members-only description, not a member
  begin
    j := public.public_event(ev);
    if j is not null and j ->> 'address' is null and j ->> 'description' is null and (j ->> 'member')::boolean = false
       and (j ->> 'signed_in')::boolean and j ->> 'venue' = 'Bar'
    then ok := ok + 1; else problems := problems || ('no profile: public_event wrong: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('no profile: public_event failed: ' || sqlerrm); end;
  -- her own profile still saves (approved email), and then she reads like a member
  begin
    insert into public.profiles (id, handle, first_name, last_name, city, locale)
    values (nl, 'zzmo_' || substr(replace(nl::text, '-', ''), 1, 10), 'Nell', 'Zzmoqa', 'Lima', 'en');
    ok := ok + 1;
  exception when others then problems := problems || ('no profile: couldn''t save her own profile: ' || sqlerrm); end;
  select count(*) into cnt from public.profiles where id in (m, o, nl);
  if cnt = 3 then ok := ok + 1; else problems := problems || format('after saving a profile: read %s of 3 profiles', cnt); end if;
  reset role;

  -- 3. a member reads as before
  perform set_config('request.jwt.claims', cl_m, true);
  set local role authenticated;
  select count(*) into cnt from public.profiles where id in (m, o);
  if cnt = 2 then ok := ok + 1; else problems := problems || format('member: read %s of 2 profiles', cnt); end if;
  select count(*) into cnt from public.profiles where id = d;
  if cnt = 0 then ok := ok + 1; else problems := problems || 'member: read a hidden (deleting) profile'::text; end if;
  select address into txt from public.events where id = ev;
  if txt = '1 Zzmo Street' then ok := ok + 1; else problems := problems || 'member: can''t read the event and its address'::text; end if;
  select count(*) into cnt from public.rsvps where event_id = ev;
  if cnt = 1 then ok := ok + 1; else problems := problems || format('member: read %s of 1 RSVPs', cnt); end if;
  select count(*) into cnt from public.business_members where business_id = bz;
  if cnt >= 1 then ok := ok + 1; else problems := problems || 'member: can''t read the team'::text; end if;
  select count(*) into cnt from public.businesses where id = bz;
  if cnt = 1 then ok := ok + 1; else problems := problems || 'member: can''t read the business'::text; end if;
  select count(*) into cnt from public.event_organizers where event_id = ev;
  if cnt = 1 then ok := ok + 1; else problems := problems || 'member: can''t read organizers'::text; end if;
  select count(*) into cnt from public.event_series where id = sr;
  if cnt = 1 then ok := ok + 1; else problems := problems || 'member: can''t read the series'::text; end if;
  select count(*) into cnt from public.member_work(o);
  if cnt = 1 then ok := ok + 1; else problems := problems || 'member: can''t read a member''s work faces'::text; end if;
  j := public.public_event(ev);
  if (j ->> 'member')::boolean and j ->> 'description' = 'ZZMO secret plan' and j ->> 'address' = '1 Zzmo Street'
  then ok := ok + 1; else problems := problems || ('member: public_event wrong: ' || coalesce(j::text, 'null')); end if;
  reset role;
  perform set_config('request.jwt.claims', cl_o, true);
  set local role authenticated;
  j := public.open_card('anything', ccode, null, null);   -- a member opening someone's card is counted as them
  if j is not null and (j ->> 'member')::boolean then ok := ok + 1; else problems := problems || ('member: open_card returned no card, or not member=true: ' || coalesce(j::text, 'null')); end if;
  select count(*) into cnt from public.rsvps where event_id = ev and profile_id = o;
  if cnt = 1 then ok := ok + 1; else problems := problems || 'member: can''t read their own RSVP'::text; end if;
  reset role;
  -- a member who chose "Hide for 30 days" still reads their own row and others'
  perform set_config('request.jwt.claims', cl_d, true);
  set local role authenticated;
  select count(*) into cnt from public.profiles where id in (d, m);
  if cnt = 2 then ok := ok + 1; else problems := problems || format('hidden member: read %s of 2 profiles', cnt); end if;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  select count(*) into cnt from public.card_opens where card_id in (select cc.id from public.cards cc where cc.code = ccode) and viewer_id = o;
  if cnt >= 1 then ok := ok + 1; else problems := problems || 'a member''s open wasn''t counted as them'::text; end if;
  select count(*) into cnt from public.card_opens co join public.cards c on c.id = co.card_id where c.profile_id = m and co.viewer_id is null and co.tag = 'zzmotag01';
  if cnt = 1 then ok := ok + 1; else problems := problems || 'the no-profile open wasn''t counted as a stranger''s'::text; end if;

  -- 4. a stranger: the public functions as before
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.public_event(ev);
  if j is not null and j ->> 'address' is null and j ->> 'description' is null and not (j ->> 'signed_in')::boolean and not (j ->> 'member')::boolean
  then ok := ok + 1; else problems := problems || ('stranger: public_event wrong: ' || coalesce(j::text, 'null')); end if;
  j := public.open_card('anything', ccode, null, null);
  if j is not null then ok := ok + 1; else problems := problems || 'stranger: open_card returned no card'::text; end if;
  j := public.public_card('anything', ccode, null);
  if j is not null then ok := ok + 1; else problems := problems || 'stranger: public_card returned no card'::text; end if;
  select count(*) into cnt from public.events where id in (ev, ev2);
  if cnt = 1 then ok := ok + 1; else problems := problems || format('stranger: read %s events directly (1 public expected)', cnt); end if;
  reset role;
  perform set_config('request.jwt.claims', '{}', true);

  -- 5. link_health() (run as the owner, the way the live check does) opens a card as someone signed in with no profile,
  -- and ends clean. Its last answer is cached for 60 seconds, so that cache goes first (rolled back with the rest).
  if position('signed in without a profile' in pg_get_functiondef('public.link_health()'::regprocedure)) > 0
  then ok := ok + 1; else problems := problems || 'link_health doesn''t open a card as someone with no profile'::text; end if;
  delete from private.health_runs;
  begin
    lh := public.link_health();
    if (lh ->> 'ok')::boolean and not (lh ? 'cached') then ok := ok + 1; else problems := problems || ('link_health: ' || lh::text); end if;
  exception when others then problems := problems || ('link_health failed: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
