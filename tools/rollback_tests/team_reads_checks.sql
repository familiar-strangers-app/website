-- Checks for 20261229230500_team_reads.sql (new-look 114 part 1, "Part 1" and the Rule 4 box). Zztr Records: Ada runs it,
-- Tom and Tia are on its team and aren't admins. On its list: Fay (follows it, connected to Tom, email on her card), Stu
-- (stopped its emails), Hal (on holiday from it), Lea (took herself out), Sol (came to its event, lists switched off),
-- and not on the app Olive and Ugo (Tom's contacts, which he added; Ugo stopped its emails), Nora and one address with no
-- name (Ada's import), Gus (a guest of its event, which Ada and Tom run, so not on Tia's list). Ron has no link to it.
-- The before section takes each answer an admin gets, and what a personal event and board answer, ahead of the
-- migration; the same calls after it must give the same bytes. Every call is made as the member and undone.
-- A later migration that makes one of the four functions again adds this test to NO_REPLAY in suite.py.
-- declare: ada uuid; tom uuid; tia uuid; fay uuid; stu uuid; hal uuid; lea uuid; sol uuid; ron uuid; biz uuid; ev uuid; ev0 uuid; ev_t uuid; bd uuid; bd_t uuid; l_all uuid; l_stu uuid; l_hal uuid; o_olive uuid; o_ugo uuid; o_gus uuid; o_pat uuid; o_gil uuid; o_guy uuid; o_una uuid; max uuid; fia uuid; eve uuid; tess uuid; tag text; qs text[]; was text[]; pq text[]; pwas text[]; keys_was text; acl_was text; acl_now text; acl_q text; q text; r text; r2 text; j jsonb; ja jsonb; rw jsonb; n int; k int; f record;
-- before:
  execute $q$
create or replace function pg_temp.zztr_ask(who uuid, q text) returns text language plpgsql as $h$
declare a text;
begin
  perform set_config('request.jwt.claims', case when who is null then '{"role":"anon"}' else json_build_object('sub', who, 'role', 'authenticated')::text end, true);
  execute 'set local role ' || case when who is null then 'anon' else 'authenticated' end;
  begin
    execute q into a;
    raise exception using errcode = 'ZZ001', message = 'undo';
  exception when sqlstate 'ZZ001' then a := coalesce(a, '<null>');
    when others then a := 'ERR ' || sqlstate || ' ' || sqlerrm;
  end;
  execute 'reset role';
  perform set_config('request.jwt.claims', '{}', true);
  return a;
end $h$
$q$;
  tag := 'zztr' || substr(md5(random()::text), 1, 6);
  ada := pg_temp.test_member(tag || '.ada', 'Ada', 'Zztrqa', p_business => 'Zztr Records');
  tom := pg_temp.test_member(tag || '.tom', 'Tom', 'Zztrqa');
  tia := pg_temp.test_member(tag || '.tia', 'Tia', 'Zztrqa');
  fay := pg_temp.test_member(tag || '.fay', 'Fay', 'Zztrqa');
  stu := pg_temp.test_member(tag || '.stu', 'Stu', 'Zztrqa');
  hal := pg_temp.test_member(tag || '.hal', 'Hal', 'Zztrqa');
  lea := pg_temp.test_member(tag || '.lea', 'Lea', 'Zztrqa');
  sol := pg_temp.test_member(tag || '.sol', 'Sol', 'Zztrqa');
  ron := pg_temp.test_member(tag || '.ron', 'Ron', 'Zztrqa');
  perform set_config('request.jwt.claims', '{}', true);
  select business_id into biz from public.business_members where profile_id = ada and role = 'admin';
  insert into public.business_members (business_id, profile_id, role) values (biz, tom, 'team'), (biz, tia, 'team');
  insert into public.business_follows (business_id, profile_id) values (biz, fay), (biz, stu), (biz, hal), (biz, lea);
  insert into public.connections (requester, addressee, status, source, accepted_at)
  values (tom, fay, 'accepted', 'app', now()), (tom, stu, 'accepted', 'app', now());
  update public.profile_private set card_shows = '{"email":true}' where id = fay;
  update public.profile_private set business_lists = false where id = sol;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (ada, biz, 'Zztr last week', now() - interval '6 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev0;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (ada, biz, 'Zztr next week', now() + interval '6 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev;
  insert into public.events (host_id, title, starts_at, timezone, venue, city)
  values (tom, 'Zztr at home', now() + interval '7 days', 'Pacific/Auckland', 'Home', 'Lima') returning id into ev_t;
  insert into public.event_organizers (event_id, profile_id, added_by) values (ev, tom, ada), (ev0, tom, ada);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev0, sol, 'going', 'public');
  insert into public.boards (slug, name, created_by, business_id) values (tag || '-b', 'Zztr board', ada, biz) returning id into bd;
  insert into public.boards (slug, name, created_by) values (tag || '-t', 'Zztr Tom board', tom) returning id into bd_t;
  insert into public.board_members (board_id, profile_id, role, joined_via)
  values (bd, ada, 'moderator', 'created'), (bd, tom, 'moderator', 'admin'), (bd_t, tom, 'moderator', 'created') on conflict do nothing;
  insert into public.offline_contacts (owner, name, email) values (tom, 'Olive Zztrqa', tag || '.olive@example.test') returning id into o_olive;
  insert into public.offline_contacts (owner, name, email) values (tom, 'Ugo Zztrqa', tag || '.ugo@example.test') returning id into o_ugo;
  insert into public.offline_contacts (owner, name, email) values (ada, 'Gus Zztrqa', tag || '.gus@example.test') returning id into o_gus;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev0, o_gus, ada, biz);
  update public.guest_invites set rsvp = 'going', rsvp_at = now() where event_id = ev0 and offline_id = o_gus;
  insert into public.lists (owner, business_id, name, created_by) values (null, biz, 'Zztr all', ada) returning id into l_all;
  insert into public.lists (owner, business_id, name, created_by) values (null, biz, 'Zztr one', ada) returning id into l_stu;
  insert into public.lists (owner, business_id, name, created_by) values (null, biz, 'Zztr other one', ada) returning id into l_hal;
  -- Tom puts his two contacts on the business's list, Ada imports two addresses, each through the app's own call
  perform set_config('request.jwt.claims', json_build_object('sub', tom, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.list_add(l_all, array[fay, stu, hal, o_olive, o_ugo]);
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', ada, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.list_add(l_stu, array[stu]);
  perform public.list_add(l_hal, array[hal]);
  j := public.business_contacts_import(biz, jsonb_build_array(jsonb_build_object('name', 'Nora Zztrqa', 'email', tag || '.nora@example.test'),
                                                              jsonb_build_object('name', '', 'email', tag || '.noname@example.test')), 'zztr.csv', false);
  reset role;
  -- then Stu and Ugo stop its emails, Hal takes a holiday from it, and Lea takes herself out
  perform set_config('request.jwt.claims', json_build_object('sub', lea, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.leave_business_lists(biz);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  update public.business_follows set event_invites = false where business_id = biz and profile_id = stu;
  insert into public.guest_email_stops (email, sender_kind, sender_id) values (tag || '.ugo@example.test', 'business', biz);
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source, updated_at)
  values (hal, 'business', biz, 'invites', 'snoozed', now() + interval '3 days', 'settings', now());
  -- everything an admin can ask, and a person inviting to what is their own
  qs := array[
    format('select public.business_contacts_table(%L)', biz),
    format('select public.business_contacts_table(%L, %L, %L)', biz, 'stu', '{}'),
    format('select public.business_contacts_table(%L, %L)', biz, tag || '.nora'),
    format('select public.business_contacts_table(%L, null, %L)', biz, '{"stopped":true}'),
    format('select public.business_contacts_table(%L, null, %L, %L, %L)', biz, '{"stopped":false}', 'since', 'desc'),
    format('select public.business_contacts_table(%L, null, %L)', biz, jsonb_build_object('link', 'added', 'list', l_all, 'city', 'Lima')),
    format('select public.invite_people_to_event(%L, null, %L)', ev, array[fay, stu, hal, lea, sol, ron]),
    format('select public.invite_people_to_event(%L, %L)', ev, l_all),
    format('select public.invite_people_to_event(%L, null, %L)', ev, array[stu]),
    format('select public.board_invite_people(%L, %L)', bd, array[fay, stu, hal, lea, sol, ron]),
    format('select public.board_invite_people(%L, null, %L)', bd, l_stu),
    format('select public.business_list_reach(%L)', l_all),
    format('select public.business_list_reach(%L)', l_stu)];
  foreach q in array qs loop was := was || pg_temp.zztr_ask(ada, q); end loop;
  pq := array[
    format('select public.invite_people_to_event(%L, null, %L)', ev_t, array[fay, stu, ron, o_olive, o_ugo]),
    format('select public.board_invite_people(%L, %L)', bd_t, array[fay, stu, ron])];
  foreach q in array pq loop pwas := pwas || pg_temp.zztr_ask(tom, q); end loop;
  keys_was := pg_temp.zztr_ask(tom, format('select (select string_agg(x, '','' order by x) from jsonb_object_keys(t) x) || (select string_agg(x, '','' order by x) from jsonb_object_keys(t -> ''counts'') x)
    || (select string_agg(x, '','' order by x) from jsonb_object_keys(t -> ''rows'' -> 0) x) from public.business_contacts_table(%L) t', biz));
  acl_q := $q$select string_agg(p.oid::regprocedure::text || ' ' || pg_get_function_arguments(p.oid) || ' ' || coalesce(p.proacl::text, '-') || ' ' || p.prosecdef::text || p.provolatile::text || ' ' || p.proowner::text, E'\n' order by p.proname)
    from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('business_contacts_table', 'invite_people_to_event', 'board_invite_people', 'business_list_reach')$q$;
  execute acl_q into acl_was;
-- end before

  -- 0. the setup is what the header says: everyone is on Ada's list, with what she reads about each
  ja := pg_temp.zztr_ask(ada, format('select public.business_contacts_table(%L)', biz))::jsonb;
  select string_agg(coalesce(v ->> 'name', '-') || ':' || case when (v ->> 'left')::boolean then 'left ' else '' end || case when (v ->> 'stopped')::boolean then 'stopped ' else '' end
                    || case when (v ->> 'can_add')::boolean then 'add ' else '' end || case when (v ->> 'invitable')::boolean then 'invite' else '' end, '|' order by v ->> 'name' collate "C")
    into r from jsonb_array_elements(ja -> 'rows') v where v ->> 'kind' = 'member';
  if r = 'Fay Zztrqa:add invite|Hal Zztrqa:add |Lea Zztrqa:left |Sol Zztrqa:|Stu Zztrqa:stopped add ' then ok := ok + 1;
  else problems := problems || ('setup: Ada reads ' || coalesce(r, 'nothing')); end if;
  select string_agg(replace(v ->> 'name', tag, 'tag') || ':' || coalesce(replace(v ->> 'email', tag, 'tag'), '-') || ':' || (v ->> 'stopped'), '|' order by replace(v ->> 'name', tag, 'tag') collate "C")
    into r from jsonb_array_elements(ja -> 'rows') v where v ->> 'kind' = 'not_on_app';
  if r = 'Gus Zztrqa:-:false|Nora Zztrqa:tag.nora@example.test:false|Olive Zztrqa:tag.olive@example.test:false|Ugo Zztrqa:tag.ugo@example.test:true|tag.noname@example.test:tag.noname@example.test:false'
  then ok := ok + 1; else problems := problems || ('setup: Ada reads of those not on the app ' || coalesce(r, 'nothing')); end if;
  if ja -> 'counts' ->> 'stopped' = '2' then ok := ok + 1; else problems := problems || ('setup: Ada''s count of who stopped ' || (ja -> 'counts')::text); end if;

  -- 1. same arguments, same grants, still security definer; an admin's answers, and a personal event's and board's, the same bytes
  execute acl_q into acl_now;
  if acl_now = acl_was then ok := ok + 1; else problems := problems || ('arguments or grants moved: ' || acl_now); end if;
  if (select count(*) = 4 and bool_and(has_function_privilege('authenticated', p.oid, 'execute') and not has_function_privilege('anon', p.oid, 'execute'))
      from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('business_contacts_table', 'invite_people_to_event', 'board_invite_people', 'business_list_reach'))
  then ok := ok + 1; else problems := problems || 'one version of each, for members and never a stranger'::text; end if;
  for k in 1 .. cardinality(qs) loop
    r := pg_temp.zztr_ask(ada, qs[k]);
    if r = was[k] and r not like 'ERR%' then ok := ok + 1; else problems := problems || format('admin: answer %s changed: %s, was %s', k, left(r, 300), left(was[k], 300)); end if;
  end loop;
  for k in 1 .. cardinality(pq) loop
    r := pg_temp.zztr_ask(tom, pq[k]);
    if r = pwas[k] and r not like 'ERR%' and (r::jsonb -> 'skipped' ->> 'stopped') = '0' then ok := ok + 1;
    else problems := problems || format('own event or board: answer %s: %s, was %s', k, left(r, 300), left(pwas[k], 300)); end if;
  end loop;
  -- what an admin is told apart, in numbers
  j := pg_temp.zztr_ask(ada, qs[7])::jsonb;
  if j -> 'skipped' @> '{"stopped": 1, "unavailable": 3, "not_linked": 1}' and j ->> 'invited' = '1' then ok := ok + 1; else problems := problems || ('admin event invite ' || j::text); end if;
  j := pg_temp.zztr_ask(ada, qs[10])::jsonb;
  if j -> 'skipped' @> '{"stopped": 1, "unavailable": 3, "not_linked": 1}' and j ->> 'invited' = '1' then ok := ok + 1; else problems := problems || ('admin board invite ' || j::text); end if;
  j := pg_temp.zztr_ask(ada, qs[12])::jsonb;
  if j = '{"members": 3, "reachable": 1, "skipped": {"stopped": 1, "unavailable": 1}}' then ok := ok + 1; else problems := problems || ('admin reach ' || j::text); end if;

  -- 2. the Contacts page, for Tom and for Tia: no row says who stopped or who left, and every member's row says the same
  for f in select * from (values (tom, 'Tom'), (tia, 'Tia')) v(id, nm) loop
    j := pg_temp.zztr_ask(f.id, format('select public.business_contacts_table(%L)', biz))::jsonb;
    select count(*) into n from jsonb_array_elements(j -> 'rows') v where v ->> 'kind' = 'member' and v -> 'left' = 'null' and v -> 'stopped' = 'null'
      and v -> 'can_add' = 'true' and v -> 'invitable' = 'true';
    if n = 5 and (select count(*) from jsonb_array_elements(j -> 'rows') v where v ->> 'kind' = 'member') = 5 then ok := ok + 1;
    else problems := problems || format('%s: %s of 5 members'' rows say nothing apart', f.nm, n); end if;
    if not exists (select 1 from jsonb_array_elements(j -> 'rows') v where v -> 'left' <> 'null' or v -> 'stopped' <> 'null') then ok := ok + 1;
    else problems := problems || format('%s: a row says who left or stopped', f.nm); end if;
    if not exists (select 1 from jsonb_array_elements(j -> 'rows') v where v ->> 'kind' = 'not_on_app' and v -> 'can_add' = 'true') then ok := ok + 1;
    else problems := problems || format('%s: someone not on the app can go in a list', f.nm); end if;
    r := pg_temp.zztr_ask(f.id, format('select (select string_agg(x, '','' order by x) from jsonb_object_keys(t) x) || (select string_agg(x, '','' order by x) from jsonb_object_keys(t -> ''counts'') x)
      || (select string_agg(x, '','' order by x) from jsonb_object_keys(t -> ''rows'' -> 0) x) from public.business_contacts_table(%L) t', biz));
    if r = keys_was then ok := ok + 1; else problems := problems || (f.nm || ': the answer''s keys moved: ' || r); end if;
    -- the filter: yes finds nobody, no leaves nobody out
    j := pg_temp.zztr_ask(f.id, format('select public.business_contacts_table(%L, null, %L)', biz, '{"stopped":true}'))::jsonb;
    if j ->> 'total' = '0' and j -> 'rows' = '[]' then ok := ok + 1; else problems := problems || (f.nm || ': the stopped filter lists ' || (j ->> 'total')); end if;
    j := pg_temp.zztr_ask(f.id, format('select public.business_contacts_table(%L, null, %L)', biz, '{"stopped":false}'))::jsonb;
    if j ->> 'total' = j -> 'counts' ->> 'all' then ok := ok + 1; else problems := problems || (f.nm || ': the filter for the others leaves out ' || (j -> 'counts' ->> 'all') || ' less ' || (j ->> 'total')); end if;
    -- the count: the same one whatever is searched or filtered, one person at a time included. Stu is in
    -- it; Ugo isn't on the app, so he isn't, whoever added him
    for q in select format('select public.business_contacts_table(%L, %L, %L) -> ''counts'' ->> ''stopped''', biz, v.s, v.fl)
             from (values ('', '{}'), ('stu', '{}'), ('fay zztrqa', '{}'), ('nobody at all', '{}'), ('', '{"city":"Lima"}'), ('', '{"city":"Nowhere"}'),
                          ('', '{"link":"follower"}'), ('', '{"link":"not_on_app"}'), ('', '{"role":"Producer"}'), ('', '{"stopped":true}'), ('', '{"stopped":false}'),
                          ('', jsonb_build_object('list', l_stu)::text), ('', jsonb_build_object('list', l_hal)::text), ('stu', '{"stopped":true}')) v(s, fl) loop
      r := pg_temp.zztr_ask(f.id, q);
      if r = '1' then ok := ok + 1; else problems := problems || format('%s: the count of who stopped is %s in %s', f.nm, r, right(q, 90)); end if;
    end loop;
    j := pg_temp.zztr_ask(f.id, format('select public.business_contacts_table(%L, %L, %L)', biz, 'stu', '{"stopped":true}'))::jsonb;
    if j ->> 'total' = '0' then ok := ok + 1; else problems := problems || (f.nm || ': one name and the stopped filter find someone'); end if;
  end loop;

  -- 3. the email of someone not on the app: only on a row the caller added, there and in the search
  j := pg_temp.zztr_ask(tom, format('select public.business_contacts_table(%L)', biz))::jsonb;
  select string_agg(coalesce(replace(v ->> 'name', tag, 'tag'), '-') || ':' || coalesce(replace(v ->> 'email', tag, 'tag'), '-') || ':' || (v ->> 'email_hidden'), '|' order by coalesce(v ->> 'name', '-') collate "C")
    into r from jsonb_array_elements(j -> 'rows') v where v ->> 'kind' = 'not_on_app';
  if r = '-:-:true|Gus Zztrqa:-:true|Nora Zztrqa:-:true|Olive Zztrqa:tag.olive@example.test:false|Ugo Zztrqa:tag.ugo@example.test:false' then ok := ok + 1;
  else problems := problems || ('Tom reads of those not on the app ' || coalesce(r, 'nothing')); end if;
  if position(tag || '.nora' in j::text) = 0 and position(tag || '.noname' in j::text) = 0 and position(tag || '.gus' in j::text) = 0 then ok := ok + 1;
  else problems := problems || 'Tom''s answer holds an address he didn''t add'::text; end if;
  -- a member's email: only the one they put on their card
  select string_agg((v ->> 'first_name') || ':' || replace(v ->> 'email', tag, 'tag'), '|') into r from jsonb_array_elements(j -> 'rows') v where v ->> 'kind' = 'member' and v ->> 'email' is not null;
  if r = 'Fay:tag.fay@example.test' then ok := ok + 1; else problems := problems || ('Tom reads members'' emails ' || coalesce(r, 'none')); end if;
  j := pg_temp.zztr_ask(tia, format('select public.business_contacts_table(%L)', biz))::jsonb;
  if j::text !~ '@example\.test' and (select count(*) from jsonb_array_elements(j -> 'rows') v where v ->> 'kind' = 'not_on_app') = 4 then ok := ok + 1;
  else problems := problems || 'Tia, who added nobody, reads an address, or not everyone is there'::text; end if;
  for f in select * from (values (ada, 'Ada', 'nora', 1), (ada, 'Ada', 'noname', 1), (ada, 'Ada', 'olive', 1), (tom, 'Tom', 'olive', 1), (tom, 'Tom', 'ugo', 1),
                                 (tom, 'Tom', 'nora', 0), (tom, 'Tom', 'noname', 0), (tia, 'Tia', 'olive', 0), (tia, 'Tia', 'ugo', 0), (tia, 'Tia', 'nora', 0)) v(id, nm, who, want) loop
    j := pg_temp.zztr_ask(f.id, format('select public.business_contacts_table(%L, %L)', biz, tag || '.' || f.who || '@example.test'))::jsonb;
    if (j ->> 'total')::int = f.want and (j -> 'counts' ->> 'all')::int = f.want then ok := ok + 1;
    else problems := problems || format('%s searching the address of %s finds %s, not %s', f.nm, f.who, j ->> 'total', f.want); end if;
  end loop;
  j := pg_temp.zztr_ask(tom, format('select public.business_contacts_table(%L, %L)', biz, 'nora zztrqa'))::jsonb;
  if j ->> 'total' = '1' then ok := ok + 1; else problems := problems || 'Tom can''t find someone not on the app by name'::text; end if;

  -- 4. what an invite and a list's reach say to Tom: one number, whoever it is about, one person at a time included
  j := pg_temp.zztr_ask(tom, qs[7])::jsonb;
  if j -> 'skipped' @> '{"stopped": 0, "unavailable": 4, "not_linked": 1}' and j ->> 'invited' = '1' then ok := ok + 1; else problems := problems || ('Tom''s event invite ' || j::text); end if;
  j := pg_temp.zztr_ask(tom, qs[8])::jsonb;
  if j -> 'skipped' @> '{"stopped": 0, "unavailable": 2}' and j ->> 'invited' = '1' then ok := ok + 1; else problems := problems || ('Tom''s event invite of a list ' || j::text); end if;
  j := pg_temp.zztr_ask(tom, qs[10])::jsonb;
  if j -> 'skipped' @> '{"stopped": 0, "unavailable": 4, "not_linked": 1}' and j ->> 'invited' = '1' then ok := ok + 1; else problems := problems || ('Tom''s board invite ' || j::text); end if;
  r := pg_temp.zztr_ask(tom, qs[12]);
  if r::jsonb = '{"members": 3, "reachable": 1, "skipped": {"stopped": 0, "unavailable": 2}}' then ok := ok + 1; else problems := problems || ('Tom''s reach ' || r); end if;
  -- the invite Tom's answer says can go to everyone: the database still leaves out who it must
  for f in select * from (values
      ('event, one person', format('select public.invite_people_to_event(%L, null, %%L)', ev)),
      ('board, one person', format('select public.board_invite_people(%L, %%L)', bd))) v(nm, call) loop
    r := pg_temp.zztr_ask(tom, format(f.call, array[stu])); r2 := pg_temp.zztr_ask(tom, format(f.call, array[hal]));
    if r = r2 and r::jsonb ->> 'invited' = '0' and r::jsonb -> 'skipped' ->> 'unavailable' = '1' and r = pg_temp.zztr_ask(tom, format(f.call, array[lea]))
       and r = pg_temp.zztr_ask(tom, format(f.call, array[sol])) then ok := ok + 1;
    else problems := problems || format('%s: Tom can tell them apart: %s and %s', f.nm, r, r2); end if;
  end loop;
  for f in select * from (values
      ('event, a list of one', format('select public.invite_people_to_event(%L, %%L)', ev)),
      ('board, a list of one', format('select public.board_invite_people(%L, null, %%L)', bd)),
      ('reach, a list of one', 'select public.business_list_reach(%L)')) v(nm, call) loop
    r := pg_temp.zztr_ask(tom, format(f.call, l_stu)); r2 := pg_temp.zztr_ask(tom, format(f.call, l_hal));
    if r = r2 and r::jsonb -> 'skipped' ->> 'stopped' = '0' and r::jsonb -> 'skipped' ->> 'unavailable' = '1' then ok := ok + 1;
    else problems := problems || format('%s: Tom can tell them apart: %s and %s', f.nm, r, r2); end if;
  end loop;

  -- 5. adding someone never moves the adder's own count, and moves the others' only for a member new to them (someone
  --    not on the app is in nobody's but the admin's, which follows the address the business holds). Tom adds
  --    each through the app's call: Max (stopped, no link but his), Fia (stopped, follows), Eve (stopped, came to an
  --    event), Tess (stopped, Tia added her), then his contacts Pat (stopped, new), Gil (stopped; a row Tia's note made,
  --    which adding takes over), Guy (stopped, on the guest list of the event Tom runs, and the contact's address has
  --    changed since) and Una (not stopped by the address on that guest list, stopped by the contact's)
  max := pg_temp.test_member(tag || '.max', 'Max', 'Zztrqa'); fia := pg_temp.test_member(tag || '.fia', 'Fia', 'Zztrqa');
  eve := pg_temp.test_member(tag || '.eve', 'Eve', 'Zztrqa'); tess := pg_temp.test_member(tag || '.tess', 'Tess', 'Zztrqa');
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.connections (requester, addressee, status, source, accepted_at)
  select tom, z, 'accepted', 'app', now() from unnest(array[max, fia, eve, tess]) z;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (tia, tess, 'accepted', 'app', now());
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source, updated_at)
  select z, 'business', biz, 'invites', 'muted', 'settings', now() from unnest(array[max, fia, eve, tess]) z;
  insert into public.business_follows (business_id, profile_id) values (biz, fia);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (ev0, eve, 'going', 'public');
  insert into public.offline_contacts (owner, name, email) values (tom, 'Pat Zztrqa', tag || '.pat@example.test') returning id into o_pat;
  insert into public.offline_contacts (owner, name, email) values (tom, 'Gil Zztrqa', tag || '.gil@example.test') returning id into o_gil;
  insert into public.offline_contacts (owner, name, email) values (tom, 'Guy Zztrqa', tag || '.guy@example.test') returning id into o_guy;
  insert into public.offline_contacts (owner, name, email) values (tom, 'Una Zztrqa', tag || '.una@example.test') returning id into o_una;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev0, o_guy, tom, biz), (ev0, o_una, tom, biz);
  update public.guest_invites set rsvp = 'going', rsvp_at = now() where event_id = ev0 and offline_id in (o_guy, o_una);
  update public.offline_contacts set email = tag || '.guynew@example.test' where id = o_guy;
  update public.offline_contacts set email = tag || '.unanew@example.test' where id = o_una;
  insert into public.business_contacts (business_id, offline_id, name, how, added_by) values (biz, o_gil, 'Gil Zztrqa', 'guest', tia);
  insert into public.guest_email_stops (email, sender_kind, sender_id)
  select tag || z || '@example.test', 'business', biz from unnest(array['.pat', '.gil', '.guy', '.unanew']) z;
  perform set_config('request.jwt.claims', json_build_object('sub', tia, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.list_add(l_all, array[tess]);
  reset role;
  for f in select * from (values (max, 'Max', 1, 1), (fia, 'Fia', 0, 0), (eve, 'Eve', 0, 0), (tess, 'Tess', 0, 0),
                                 (o_pat, 'Pat', 0, 1), (o_gil, 'Gil', 0, 0), (o_guy, 'Guy', 0, -1), (o_una, 'Una', 0, 1)) v(id, nm, tias, adas) loop
    q := format('select public.business_contacts_table(%L) -> ''counts'' ->> ''stopped''', biz);
    r := pg_temp.zztr_ask(tom, q) || '/' || pg_temp.zztr_ask(tia, q) || '/' || pg_temp.zztr_ask(ada, q);
    perform set_config('request.jwt.claims', json_build_object('sub', tom, 'role', 'authenticated')::text, true);
    set local role authenticated;
    perform public.list_add(l_stu, array[f.id]);
    reset role;
    r2 := pg_temp.zztr_ask(tom, q) || '/' || pg_temp.zztr_ask(tia, q) || '/' || pg_temp.zztr_ask(ada, q);
    if split_part(r, '/', 1) = split_part(r2, '/', 1) then ok := ok + 1;
    else problems := problems || format('Tom adding %s moves his count from %s to %s', f.nm, split_part(r, '/', 1), split_part(r2, '/', 1)); end if;
    if split_part(r2, '/', 2)::int - split_part(r, '/', 2)::int = f.tias and split_part(r2, '/', 3)::int - split_part(r, '/', 3)::int = f.adas then ok := ok + 1;
    else problems := problems || format('Tom adding %s: Tom/Tia/Ada read %s, then %s', f.nm, r, r2); end if;
    -- it went in, by Tom, or the row was someone else's and stays theirs
    if exists (select 1 from public.business_contacts bc where bc.business_id = biz and bc.removed_at is null and bc.how = 'list'
               and (bc.member_id = f.id or bc.offline_id = f.id) and bc.added_by = case when f.nm = 'Tess' then tia else tom end) then ok := ok + 1;
    else problems := problems || format('%s has no row, or the wrong adder', f.nm); end if;
  end loop;
  -- the count itself: Tom's has Stu, Fia, Eve and Tess; Ada's has everyone who stopped, by the filter too
  r := pg_temp.zztr_ask(tom, q);
  if r = '4' then ok := ok + 1; else problems := problems || ('Tom''s count in the end ' || r); end if;
  j := pg_temp.zztr_ask(ada, format('select public.business_contacts_table(%L, null, %L)', biz, '{"stopped":true}'))::jsonb;
  select string_agg(split_part(v ->> 'name', ' ', 1), ',' order by v ->> 'name' collate "C") into r from jsonb_array_elements(j -> 'rows') v;
  if r = 'Eve,Fia,Gil,Max,Pat,Stu,Tess,Ugo,Una' and j -> 'counts' ->> 'stopped' = '9' then ok := ok + 1; else problems := problems || ('Ada''s who stopped in the end ' || r); end if;

  -- nor does anything Tom does with a contact who isn't on the app. Zed said yes to one event; Tom changes the address
  -- to one that stopped, and invites it to a second
  insert into public.offline_contacts (owner, name, email) values (tom, 'Zed Zztrqa', tag || '.zed@example.test') returning id into o_pat;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev0, o_pat, tom, biz);
  -- yesterday, so the second invite is the newer one: the table reads a guest's address from the newest
  update public.guest_invites set rsvp = 'going', rsvp_at = now(), created_at = now() - interval '1 day' where event_id = ev0 and offline_id = o_pat;
  insert into public.guest_email_stops (email, sender_kind, sender_id)
  values (tag || '.zednew@example.test', 'business', biz), (tag || '.wim@example.test', 'business', biz);
  r := pg_temp.zztr_ask(tom, q);
  perform set_config('request.jwt.claims', json_build_object('sub', tom, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.offline_contacts set email = tag || '.zednew@example.test' where id = o_pat;
  get diagnostics n = row_count;
  reset role;
  r := r || '/' || pg_temp.zztr_ask(tom, q);
  perform set_config('request.jwt.claims', json_build_object('sub', tom, 'role', 'authenticated')::text, true);
  set local role authenticated;
  j := public.invite_people_to_event(ev, null, array[o_pat]);
  reset role;
  r := r || '/' || pg_temp.zztr_ask(tom, q);
  if n = 1 and j ->> 'guests' = '1' and r = '4/4/4' then ok := ok + 1;
  else problems := problems || format('Zed, address changed and invited again: Tom''s count %s (%s changed, invite %s)', r, n, j); end if;
  -- Wim is Tom's contact, a guest of an event Tom doesn't run, with a row Tia's note made; Tom deletes the contact
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (ada, biz, 'Zztr another', now() - interval '3 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev_t;
  insert into public.offline_contacts (owner, name, email) values (tom, 'Wim Zztrqa', tag || '.wim@example.test') returning id into o_gil;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev_t, o_gil, tom, biz) returning id into o_una;
  update public.guest_invites set rsvp = 'going', rsvp_at = now() where id = o_una;
  insert into public.business_contacts (business_id, offline_id, guest_invite_id, name, how, added_by) values (biz, o_gil, o_una, 'Wim Zztrqa', 'guest', tia);
  r := pg_temp.zztr_ask(tom, q);
  perform set_config('request.jwt.claims', json_build_object('sub', tom, 'role', 'authenticated')::text, true);
  set local role authenticated;
  delete from public.offline_contacts where id = o_gil;
  get diagnostics n = row_count;
  reset role;
  r := r || '/' || pg_temp.zztr_ask(tom, q);
  if n = 1 and r = '4/4' then ok := ok + 1; else problems := problems || format('Wim, contact deleted: Tom''s count %s (%s deleted)', r, n); end if;
  -- a former member never counts as stopped, for Tom or for Ada: Max deletes his account
  r := pg_temp.zztr_ask(ada, q);
  perform public.prepare_account_delete(max);
  delete from auth.users where id = max;
  r := r || '/' || pg_temp.zztr_ask(ada, q);
  if split_part(r, '/', 2)::int = split_part(r, '/', 1)::int - 1 and pg_temp.zztr_ask(tom, q) = '4'
     and exists (select 1 from jsonb_array_elements(pg_temp.zztr_ask(tom, format('select public.business_contacts_table(%L)', biz))::jsonb -> 'rows') v
                 where v -> 'no_longer_on_app' = 'true' and v -> 'stopped' = 'null') then ok := ok + 1;
  else problems := problems || format('Max deleted: Ada''s count %s, Tom''s %s', r, pg_temp.zztr_ask(tom, q)); end if;

  -- 6. everyone else: refused, the person a row is about and a stranger alike; so is Tom once he's off the team
  delete from public.business_members where business_id = biz and profile_id = tom;
  for f in select * from (values (stu, 'Stu, whose row it is'), (ron, 'Ron'), (null::uuid, 'someone signed out'), (tom, 'Tom, off the team')) v(id, nm) loop
    r := pg_temp.zztr_ask(f.id, format('select public.business_contacts_table(%L)', biz));
    r2 := pg_temp.zztr_ask(f.id, format('select public.business_list_reach(%L)', l_all));
    if r like 'ERR 42501%' and r2 like 'ERR 42501%' then ok := ok + 1; else problems := problems || format('%s: %s, %s', f.nm, left(r, 120), left(r2, 120)); end if;
    if f.id is distinct from tom then
      r := pg_temp.zztr_ask(f.id, qs[9]); r2 := pg_temp.zztr_ask(f.id, qs[11]);
      if r like 'ERR %' and r2 like 'ERR %' then ok := ok + 1; else problems := problems || format('%s invites: %s, %s', f.nm, left(r, 120), left(r2, 120)); end if;
    end if;
  end loop;
