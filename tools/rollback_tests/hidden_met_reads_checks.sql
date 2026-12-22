-- Checks for 20261221230815_hidden_met_reads.sql (hidden events 08): a member's own "met at" records and notes follow the helper. Six
-- members each hold the same records (they met Zzfay, a contact, and an offline contact at an event, and wrote a note
-- about it): five lose sight of the event, each in a different way, through the app's own door where there is one (an
-- answer changed away from going with no invite; an organizer taken off; taken off the business's team; no longer a
-- series' regular; the event made hidden after the record was made) and one, invited, never does. Every read is taken
-- before and after: a reader gets the title, translations and date; a former reader gets the record, with its event
-- id, and none of the three, in no filter list and by no word of the title. Then sight comes back, and so does the
-- name. A member checked in whose answer is no longer going has the event in no filter either. It seeds all it reads.
-- declare: a uuid; fr uuid; fg uuid; rv uuid; og uuid; tm uuid; rg uuid; hd uuid; iv uuid; ck uuid; oc uuid; cv uuid; le uuid; bz uuid; sr uuid; ev_h uuid; ev_s uuid; ev_c uuid; j jsonb; want jsonb; r record; bad text; cnt int; t0 timestamptz := now() - interval '3 days'; m0 timestamptz := now() - interval '10 days'; tr jsonb := '{"ja": {"title": "Zzhm ja"}}'; seen jsonb := '{}';

  perform set_config('request.jwt.claims', '{}', true);

  -- everything a member reads of their records at one event (e_), about a member (f_), an offline contact (o_) and a note (c_)
  execute $f$
  create function pg_temp.hm_read(e_ uuid, f_ uuid, o_ uuid, c_ uuid) returns jsonb language sql as $q$
    select jsonb_build_object(
      'my_contact_dates', (select jsonb_build_object('on', d.first_met_on, 'where', d.first_met_where) from public.my_contact_dates() d where d.id = f_),
      'my_network event', (select jsonb_agg(x) from jsonb_array_elements(public.my_network()->'events') x where x->>'id' = e_::text),
      'my_network met', (select count(*) from jsonb_array_elements(public.my_network()->'met') x where x->>'event' = e_::text and x->>'person' = f_::text),
      'table met, member', (select x->'met' from jsonb_array_elements(public.my_contacts_table()->'rows') x where x->>'id' = f_::text),
      'table met, offline', (select x->'met' from jsonb_array_elements(public.my_contacts_table()->'rows') x where x->>'id' = o_::text),
      'table attended list', (select jsonb_agg(x - 'timezone' - 'starts_at') from jsonb_array_elements(public.my_contacts_table()->'facets'->'attended') x where x->>'id' = e_::text),
      'table attended filter', public.my_contacts_table(p_filters => jsonb_build_object('attended', e_))->'total',
      'table event filter', public.my_contacts_table(p_filters => jsonb_build_object('event', e_))->'total',
      'page met, member', (select x->'met' from jsonb_array_elements(public.my_contacts_page()->'items') x where x->>'id' = f_::text),
      'page met, offline', (select x->'met' from jsonb_array_elements(public.my_contacts_page()->'items') x where x->>'id' = o_::text),
      'search_v2 met, member', (select x->'met' from jsonb_array_elements(public.search_v2('zzfay', 'people')->'results'->'people') x where x->>'id' = f_::text),
      'search_v2 met, offline', (select x->'met' from jsonb_array_elements(public.search_v2('zzoffline', 'people')->'results'->'people') x where x->>'id' = o_::text),
      'search_v2 met_at list', (select jsonb_agg(x) from jsonb_array_elements(public.search_v2('', 'people')->'facets'->'met_at') x),
      'search_v2 met_at filter', public.search_v2('', 'people', jsonb_build_object('met_at', e_))->'total',
      'search_v2 note link', (select jsonb_agg(l->'name') from jsonb_array_elements(public.search_v2('', 'notes')->'results'->'notes') x, jsonb_array_elements(x->'links') l
                              where x->>'id' = c_::text and l->>'kind' = 'event' and l->>'id' = e_::text),
      'search_v2 about list', (select jsonb_agg(x->'name') from jsonb_array_elements(public.search_v2('', 'notes')->'facets'->'about') x where x->>'kind' = 'event'),
      'search_v2 title words', concat_ws(',', public.search_v2('zzfay zzlantern', 'people')->>'total', public.search_v2('zzoffline zzlantern', 'people')->>'total',
                                         public.search_v2('zzbody zzlantern', 'notes')->>'total'),
      'search_all met, member', (select x->'met' from jsonb_array_elements(public.search_all('zzfay')->'people') x where x->>'id' = f_::text),
      'search_all met, offline', (select x->'met' from jsonb_array_elements(public.search_all('zzoffline')->'people') x where x->>'id' = o_::text),
      'search_all title words', concat_ws(',', jsonb_array_length(public.search_all('zzfay zzlantern')->'people'), jsonb_array_length(public.search_all('zzoffline zzlantern')->'people'),
                                          jsonb_array_length(public.search_all('zzbody zzlantern')->'conversations'), jsonb_array_length(public.search_all('zzlantern')->'people'),
                                          jsonb_array_length(public.search_all('zzlantern')->'conversations')),
      'search_all note', (select count(*) from jsonb_array_elements(public.search_all('zzbody')->'conversations') x where x->>'id' = c_::text),
      'my_following', (select jsonb_build_object('what', x->'last_what', 'label', x->'last_label', 'ref', x->'last_ref', 'on', ((x->>'last_at')::timestamptz)::date)
                       from jsonb_array_elements(public.my_following()->'people') x where x->>'id' = f_::text)) $q$ $f$;
  -- what hm_read must give: a reader (reads_), or a member who no longer is one
  execute $f$
  create function pg_temp.hm_want(e_ uuid, reads_ boolean, title_ text, tr_ jsonb, on_ date, made_ date) returns jsonb language sql as $q$
    with v as (select case when reads_ then title_ end as t, case when reads_ then tr_ end as tr, case when reads_ then on_ end as d),
    m as (select v.*, jsonb_build_array(jsonb_build_object('kind', 'event', 'id', e_, 'title', t, 'translations', tr, 'on', d)) as met,
                 jsonb_build_array(jsonb_build_object('kind', 'event', 'id', e_, 'title', t, 'translations', tr)) as pmet from v)
    select jsonb_build_object(
      'my_contact_dates', jsonb_build_object('on', d, 'where', t),
      'my_network event', jsonb_build_array(jsonb_build_object('id', e_, 'title', t, 'on', d, 'log', false)), 'my_network met', 1,
      'table met, member', met, 'table met, offline', met,
      'table attended list', case when reads_ then jsonb_build_array(jsonb_build_object('id', e_, 'title', t, 'translations', tr)) end,
      'table attended filter', case when reads_ then 2 else 0 end, 'table event filter', 2,
      'page met, member', pmet, 'page met, offline', pmet,
      'search_v2 met, member', t, 'search_v2 met, offline', t,
      'search_v2 met_at list', case when reads_ then jsonb_build_array(jsonb_build_object('id', e_, 'title', t)) end,
      'search_v2 met_at filter', 2, 'search_v2 note link', jsonb_build_array(t),
      'search_v2 about list', case when reads_ then jsonb_build_array(t) end,
      'search_v2 title words', case when reads_ then '1,1,1' else '0,0,0' end,
      'search_all met, member', t, 'search_all met, offline', t,
      'search_all title words', case when reads_ then '1,1,1,2,1' else '0,0,0,0,0' end, 'search_all note', 1,
      'my_following', jsonb_build_object('what', 'met', 'label', t, 'ref', e_, 'on', case when reads_ then on_ else made_ end)) from m $q$ $f$;
  -- the reads that differ, by name, with what came back; '' when none does
  execute $f$
  create function pg_temp.hm_diff(got_ jsonb, want_ jsonb) returns text language sql as $q$
    select coalesce(string_agg(format(' %s: %s;', w.key, coalesce(left((got_->w.key)::text, 160), 'nothing')), '' order by w.key), '')
    from jsonb_each(want_) w where got_->w.key is distinct from w.value $q$ $f$;

  -- people, made through the real doors
  a := pg_temp.test_member('zzhm.a', 'Ada', p_business => 'Zzhm Main');
  select business_id into bz from public.business_members where profile_id = a;
  fr := pg_temp.test_member('zzhm.fr', 'Zzfay'); fg := pg_temp.test_member('zzhm.fg', 'Gia');
  rv := pg_temp.test_member('zzhm.rv', 'Ravi'); og := pg_temp.test_member('zzhm.og', 'Olga'); tm := pg_temp.test_member('zzhm.tm', 'Tess');
  rg := pg_temp.test_member('zzhm.rg', 'Rex'); hd := pg_temp.test_member('zzhm.hd', 'Hedy'); iv := pg_temp.test_member('zzhm.iv', 'Ivo');
  ck := pg_temp.test_member('zzhm.ck', 'Cleo');

  -- events: a hidden dinner; a hidden series' night; a members one that is hidden later. All three days ago, the same title
  insert into public.events (host_id, business_id, title, translations, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzlantern supper', tr, t0, 'Pacific/Auckland', 'Lima', 'hidden') returning id into ev_h;
  insert into public.events (host_id, business_id, title, translations, starts_at, timezone, city, visibility)
  values (a, bz, 'Zzlantern supper', tr, t0, 'Pacific/Auckland', 'Lima', 'members') returning id into ev_c;
  -- (before hidden events 05 the series' own check allowed no hidden one, so it comes off in here)
  alter table public.event_series drop constraint if exists event_series_visibility_check;
  insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, ends_on, city, visibility)
  values (bz, a, 'Zzhm Thursdays', 'Pacific/Auckland', '19:00', current_date + 7, current_date + 8, 'Lima', 'hidden') returning id into sr;
  select min(id::text)::uuid into ev_s from public.events where series_id = sr;
  update public.events set visibility = 'hidden', title = 'Zzlantern supper', translations = tr, starts_at = t0 where id = ev_s;
  -- how each one reads it
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_h, rv, 'going', 'public'), (ev_h, fg, 'going', 'public');
  insert into public.rsvps (event_id, profile_id, status, visibility, checked_in_at) values (ev_h, ck, 'going', 'public', t0);
  perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into public.event_organizers (event_id, profile_id) values (ev_h, og);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.business_members (business_id, profile_id, role) values (bz, tm, 'team');
  insert into public.series_regulars (series_id, profile_id) values (sr, rg);
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, iv, a, bz);

  -- the same records for each of the six, made ten days ago; and Cleo, connected to a guest, with no record of her own
  for r in select * from (values (rv, ev_h), (og, ev_h), (tm, ev_h), (rg, ev_s), (hd, ev_c), (iv, ev_h)) v(pid, ev) loop
    insert into public.connections (requester, addressee, status, source, accepted_at) values (r.pid, fr, 'accepted', 'app', now());
    insert into public.person_follows (follower, followed, created_at) values (r.pid, fr, now() - interval '60 days');
    insert into public.offline_contacts (owner, name) values (r.pid, 'Zzoffline Olive') returning id into oc;
    insert into public.met_at (owner, member_id, event_id, created_at) values (r.pid, fr, r.ev, m0);
    insert into public.met_at (owner, offline_id, event_id, created_at) values (r.pid, oc, r.ev, m0);
    insert into public.conversations (owner, body, happened_on, event_id) values (r.pid, 'Zzbody', current_date - 40, r.ev) returning id into cv;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (cv, r.pid, 'event', r.ev);
    seen := seen || jsonb_build_object(r.pid::text, jsonb_build_object('oc', oc, 'cv', cv));
  end loop;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ck, fg, 'accepted', 'app', now());

  -- 1. readers: every read gives the title, translations and date; 2. sight is lost, each in its own way;
  -- 3. former readers: the records are all there, the event's three are not; the invited member reads as before
  for cnt in 1..2 loop
    for r in select * from (values ('an answer changed away from going, no invite', rv, ev_h, false), ('an organizer taken off', og, ev_h, false),
        ('taken off the team', tm, ev_h, false), ('no longer a regular', rg, ev_s, false), ('the event made hidden', hd, ev_c, false),
        ('invited, never lost it', iv, ev_h, true)) v(label, pid, ev, stays) loop
      oc := (seen->r.pid::text->>'oc')::uuid; cv := (seen->r.pid::text->>'cv')::uuid;
      want := pg_temp.hm_want(r.ev, cnt = 1 or r.stays, 'Zzlantern supper', tr, t0::date, m0::date);
      perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
      set local role authenticated;
      j := pg_temp.hm_read(r.ev, fr, oc, cv);
      reset role;
      bad := pg_temp.hm_diff(j, want);
      if private.can_see_event(r.ev) <> (cnt = 1 or r.stays) then bad := bad || ' the helper itself answers the other way;'; end if;
      -- the texts a search is matched on, asked straight (the functions above only show what was found)
      if (private.member_hay(r.pid, fr) like '%zzlantern%') <> (cnt = 1 or r.stays) or private.member_hay(r.pid, fr) not like '%zzfay%' then bad := bad || ' member_hay;'; end if;
      if (private.offline_hay(r.pid, oc) like '%zzlantern%') <> (cnt = 1 or r.stays) or private.offline_hay(r.pid, oc) not like '%zzoffline%' then bad := bad || ' offline_hay;'; end if;
      if (private.conversation_hay(r.pid, cv) like '%zzlantern%') <> (cnt = 1 or r.stays) or private.conversation_hay(r.pid, cv) not like '%zzbody%' then bad := bad || ' conversation_hay;'; end if;
      perform set_config('request.jwt.claims', '{}', true);
      if bad = '' then ok := ok + 1;
      else problems := problems || format('%s, %s:%s', r.label, case when cnt = 1 then 'as a reader' else 'afterwards' end, bad); end if;
    end loop;

    -- Cleo's own RSVP: the dinner is offered as "events attended" and finds the guest she knows, until she can't see it
    perform set_config('request.jwt.claims', json_build_object('sub', ck, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := jsonb_build_array((select count(*) from jsonb_array_elements(public.my_contacts_table()->'facets'->'attended') x where x->>'id' = ev_h::text),
                           public.my_contacts_table(p_filters => jsonb_build_object('attended', ev_h))->'total', public.my_contacts_table()->'total');
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if j = (case when cnt = 1 then '[1, 1, 1]' else '[0, 0, 1]' end)::jsonb then ok := ok + 1;
    else problems := problems || format('checked in, %s: offered, matched, contacts %s', case when cnt = 1 then 'going' else 'no longer going' end, j); end if;

    if cnt = 1 then
      perform set_config('request.jwt.claims', json_build_object('sub', rv, 'role', 'authenticated')::text, true);
      set local role authenticated;
      update public.rsvps set status = 'not_going' where event_id = ev_h and profile_id = rv;
      reset role;
      perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
      set local role authenticated;
      perform public.team_remove(bz, tm);
      reset role;
      perform set_config('request.jwt.claims', json_build_object('sub', rg, 'role', 'authenticated')::text, true);
      set local role authenticated;
      delete from public.series_regulars where series_id = sr and profile_id = rg;
      reset role;
      perform set_config('request.jwt.claims', '{}', true);
      update public.events set visibility = 'hidden' where id = ev_c;   -- as the owner: members can't yet
      delete from public.event_organizers where event_id = ev_h and profile_id = og;   -- as the owner: the app has no way to
      update public.rsvps set status = 'not_going' where event_id = ev_h and profile_id = ck;
    end if;
  end loop;

  -- 4. nothing stored was touched: two records and the note's event for each of the six
  select count(*) into cnt from public.met_at m where m.owner in (rv, og, tm, rg, hd, iv) and m.event_id in (ev_h, ev_s, ev_c);
  if cnt = 12 and (select count(*) from public.conversations c where c.owner in (rv, og, tm, rg, hd, iv) and c.event_id in (ev_h, ev_s, ev_c)) = 6
  then ok := ok + 1; else problems := problems || format('the records themselves changed: %s met-at left of 12', cnt); end if;

  -- 5. another record with a date, at an entry of her own log: the Dates view falls to it, and it keeps its name
  insert into public.my_log_events (owner, name, happened_on) values (hd, 'Zzhm own entry', current_date - 20) returning id into le;
  insert into public.met_at (owner, member_id, log_event_id) values (hd, fr, le);
  perform set_config('request.jwt.claims', json_build_object('sub', hd, 'role', 'authenticated')::text, true);
  set local role authenticated;
  j := pg_temp.hm_read(ev_c, fr, (seen->hd::text->>'oc')::uuid, (seen->hd::text->>'cv')::uuid);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  if j->'my_contact_dates' = jsonb_build_object('on', current_date - 20, 'where', 'Zzhm own entry')
     and jsonb_array_length(j->'table met, member') = 2 and jsonb_array_length(j->'page met, member') = 2
     and j->'table met, member' @> jsonb_build_array(jsonb_build_object('kind', 'log', 'id', le, 'title', 'Zzhm own entry', 'on', current_date - 20),
                                                     jsonb_build_object('kind', 'event', 'id', ev_c, 'title', null, 'on', null))
     and j->'search_v2 met_at list' = jsonb_build_array(jsonb_build_object('id', le, 'title', 'Zzhm own entry'))
  then ok := ok + 1; else problems := problems || format('a second record, at a log entry: %s', left(j::text, 700)); end if;
  delete from public.met_at where log_event_id = le;

  -- 6. sight comes back: Ravi is invited, Hedy's event is opened again, and every read is a reader's again
  -- (the invite's row straight in: invite_people_to_event passes over anyone with an answer, a "not going" too)
  insert into public.event_invites (event_id, profile_id, invited_by, business_id) values (ev_h, rv, a, bz);
  update public.events set visibility = 'members' where id = ev_c;
  for r in select * from (values ('invited again', rv, ev_h), ('the event opened again', hd, ev_c)) v(label, pid, ev) loop
    perform set_config('request.jwt.claims', json_build_object('sub', r.pid, 'role', 'authenticated')::text, true);
    set local role authenticated;
    j := pg_temp.hm_read(r.ev, fr, (seen->r.pid::text->>'oc')::uuid, (seen->r.pid::text->>'cv')::uuid);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    bad := pg_temp.hm_diff(j, pg_temp.hm_want(r.ev, true, 'Zzlantern supper', tr, t0::date, m0::date));
    if bad = '' then ok := ok + 1; else problems := problems || format('%s:%s', r.label, bad); end if;
  end loop;

  -- 7. the functions keep who may call them and how they run
  bad := '';
  for r in select * from (values ('public.my_contact_dates()', true, true), ('public.my_network()', true, true), ('public.my_following()', true, true),
      ('public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', true, true), ('public.my_contacts_page(text,text,uuid,integer)', true, true),
      ('public.search_all(text)', true, true), ('public.search_v2(text,text,jsonb,text,integer,integer)', true, true),
      ('private.sv_people(uuid,text[],jsonb,text)', false, true), ('private.sv_notes(uuid,text[],jsonb,text)', false, true),
      ('private.member_hay(uuid,uuid)', false, false), ('private.offline_hay(uuid,uuid)', false, false), ('private.conversation_hay(uuid,uuid)', false, false)) v(fn, members, definer) loop
    if to_regprocedure(r.fn) is null then bad := bad || ' ' || r.fn || ' missing;'; continue; end if;
    if has_function_privilege('anon', to_regprocedure(r.fn), 'execute') or has_function_privilege('authenticated', to_regprocedure(r.fn), 'execute') <> r.members
       or (select prosecdef from pg_proc where oid = to_regprocedure(r.fn)) <> r.definer
       or not exists (select 1 from pg_proc where oid = to_regprocedure(r.fn) and array_to_string(proconfig, ',') like 'search_path=%')
    then bad := bad || ' ' || r.fn || ';'; end if;
  end loop;
  if bad = '' then ok := ok + 1; else problems := problems || ('grants or settings:' || bad); end if;
