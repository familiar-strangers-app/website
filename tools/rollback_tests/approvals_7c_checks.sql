-- Checks for 20261207084201_approvals_7c.sql: the business inbox and a board's join requests as paged tables. Only the business's
-- admins and the board's moderators can read them; strangers can't call them; chips count right; status, kind,
-- search, sort and paging work; done rows say who decided and when; a hidden Say more note is never searchable; the old
-- readers still answer the same way.
-- declare: a uuid; b uuid; m uuid; u1 uuid; u2 uuid; u3 uuid; biz uuid; bd uuid; i1 uuid; i2 uuid; i3 uuid; ca text; cb text; j jsonb; j2 jsonb; rq uuid;
  a := gen_random_uuid(); b := gen_random_uuid(); m := gen_random_uuid(); u1 := gen_random_uuid(); u2 := gen_random_uuid(); u3 := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.em, now(), '{}', '{}', now(), now()
  from (values (a, 'zz7d.a@example.test'), (b, 'zz7d.b@example.test'), (m, 'zz7d.m@example.test'), (u1, 'zz7d.u1@example.test'),
               (u2, 'zz7d.u2@example.test'), (u3, 'zz7d.u3@example.test')) v(id, em);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  values (a, 'zz7d_a_' || substr(replace(a::text, '-', ''), 1, 8), 'Ann', 'Zz7dqa', 'Lima', 'Owner', false, 'en'),
         (b, 'zz7d_b_' || substr(replace(b::text, '-', ''), 1, 8), 'Bea', 'Zz7dqa', 'Oslo', 'Team', false, 'en'),
         (m, 'zz7d_m_' || substr(replace(m::text, '-', ''), 1, 8), 'Mia', 'Zz7dqa', 'Bonn', 'DJ', false, 'en'),
         (u1, 'zz7d_u1_' || substr(replace(u1::text, '-', ''), 1, 8), 'Uma', 'Zz7dqa', 'Rome', 'Agent', false, 'en'),
         (u2, 'zz7d_u2_' || substr(replace(u2::text, '-', ''), 1, 8), 'Vic', 'Zz7dqa', 'Lima', 'Writer', false, 'en'),
         (u3, 'zz7d_u3_' || substr(replace(u3::text, '-', ''), 1, 8), 'Wes', 'Zz7dqa', 'Oslo', 'Producer', false, 'en');
  insert into public.businesses (name, handle, created_by) values ('Zz7d Records', 'zz7d' || substr(md5(random()::text), 1, 6), a) returning id into biz;
  insert into public.business_members (business_id, profile_id, role) values (biz, a, 'admin'), (biz, b, 'team') on conflict do nothing;
  insert into public.business_inbox (business_id, kind, from_profile, excerpt, created_at) values (biz, 'board_mention', m, 'first zz7dneedle', now() - interval '3 hours') returning id into i1;
  insert into public.business_inbox (business_id, kind, from_profile, excerpt, created_at) values (biz, 'board_mention', u1, 'second one', now() - interval '2 hours') returning id into i2;
  insert into public.business_inbox (business_id, kind, from_profile, excerpt, created_at, handled_at, handled_by) values (biz, 'board_mention', u2, 'third one', now() - interval '1 hour', now(), a) returning id into i3;
  insert into public.boards (slug, name, created_by) values ('zz7d-' || substr(md5(random()::text), 1, 8), 'Zz7d board', a) returning id into bd;
  insert into public.board_members (board_id, profile_id, role, joined_via) values (bd, a, 'moderator', 'created'), (bd, b, 'member', 'admin');
  insert into public.board_requests (board_id, profile_id, note, created_at) values (bd, u1, 'let me in zz7dplease', now() - interval '3 hours') returning id into rq;
  insert into public.board_requests (board_id, profile_id, note, created_at, decided_at, decided_by, approved) values (bd, u2, null, now() - interval '2 hours', now(), a, true);
  insert into public.board_requests (board_id, profile_id, note, created_at, decided_at, decided_by, approved) values (bd, u3, null, now() - interval '1 hour', now(), a, false);

  -- grants and the index
  if has_function_privilege('authenticated', 'public.business_inbox_page(uuid, text, text, text, text, text, integer, integer)', 'execute')
     and has_function_privilege('authenticated', 'public.board_requests_page(uuid, text, text, text, text, integer, integer)', 'execute')
     and not has_function_privilege('anon', 'public.business_inbox_page(uuid, text, text, text, text, text, integer, integer)', 'execute')
     and not has_function_privilege('anon', 'public.board_requests_page(uuid, text, text, text, text, integer, integer)', 'execute')
     and not has_function_privilege('anon', 'private.biz_inbox_item(uuid)', 'execute') and not has_function_privilege('authenticated', 'private.biz_inbox_item(uuid)', 'execute')
  then ok := ok + 1; else problems := problems || 'function grants'::text; end if;
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'board_requests_board_idx') then ok := ok + 1; else problems := problems || 'board_requests index'::text; end if;

  ca := json_build_object('sub', a, 'role', 'authenticated')::text;
  cb := json_build_object('sub', b, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', ca, true);
  set local role authenticated;

  -- the business inbox, as its admin
  j := public.business_inbox_page(biz);
  if (j -> 'counts' ->> 'open')::int = 2 and (j -> 'counts' ->> 'done')::int = 1 and (j -> 'counts' ->> 'all')::int = 3 and (j ->> 'total')::int = 2
     and jsonb_array_length(j -> 'rows') = 2 and j -> 'rows' -> 0 ->> 'id' = i2::text and j -> 'rows' -> 0 -> 'from' ->> 'name' = 'Uma Zz7dqa'
  then ok := ok + 1; else problems := problems || ('inbox open: ' || left(j::text, 300)); end if;
  if (j -> 'kinds' ->> 'board_mention')::int = 2 then ok := ok + 1; else problems := problems || 'inbox kind counts'::text; end if;
  j := public.business_inbox_page(biz, 'done');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 -> 'handled_by' ->> 'name' = 'Ann Zz7dqa' and (j -> 'rows' -> 0 ->> 'handled_at') is not null
  then ok := ok + 1; else problems := problems || ('inbox done: ' || left(j::text, 300)); end if;
  if (public.business_inbox_page(biz, 'all', null, 'zz7dneedle') ->> 'total')::int = 1 and (public.business_inbox_page(biz, 'all', null, 'Mia') ->> 'total')::int = 1
     and (public.business_inbox_page(biz, 'all', null, '%') ->> 'total')::int = 0
  then ok := ok + 1; else problems := problems || 'inbox search'::text; end if;
  if (public.business_inbox_page(biz, 'all', 'wire_note') ->> 'total')::int = 0 and (public.business_inbox_page(biz, 'all', 'board_mention') ->> 'total')::int = 3
  then ok := ok + 1; else problems := problems || 'inbox kind filter'::text; end if;
  j := public.business_inbox_page(biz, 'all', null, null, 'from', 'asc');
  if j -> 'rows' -> 0 ->> 'id' = i1::text and j -> 'rows' -> 2 ->> 'id' = i3::text then ok := ok + 1; else problems := problems || 'inbox sort by who'::text; end if;
  j := public.business_inbox_page(biz, 'all', null, null, 'created_at', 'desc', 1, 1);
  if jsonb_array_length(j -> 'rows') = 1 and j -> 'rows' -> 0 ->> 'id' = i2::text and (j ->> 'total')::int = 3 then ok := ok + 1; else problems := problems || 'inbox paging'::text; end if;
  -- the same item as the old reader
  j := public.business_inbox_page(biz, 'open', null, 'zz7dneedle') -> 'rows' -> 0;
  j2 := (select x from jsonb_array_elements(public.business_inbox(biz, 'new', 'all') -> 'items') x where x ->> 'id' = i1::text);
  if j = j2 then ok := ok + 1; else problems := problems || 'inbox item differs from business_inbox'::text; end if;
  begin perform public.business_inbox_page(biz, 'new'); problems := problems || 'bad status accepted'::text; exception when others then ok := ok + 1; end;
  begin perform public.business_inbox_page(biz, 'open', null, null, 'excerpt'); problems := problems || 'bad sort accepted'::text; exception when others then ok := ok + 1; end;

  -- board join requests, as the moderator
  j := public.board_requests_page(bd);
  if (j -> 'counts' ->> 'waiting')::int = 1 and (j -> 'counts' ->> 'approved')::int = 1 and (j -> 'counts' ->> 'turned_down')::int = 1 and (j -> 'counts' ->> 'all')::int = 3
     and (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'name' = 'Uma Zz7dqa' and j -> 'rows' -> 0 ->> 'status' = 'waiting' and j -> 'rows' -> 0 ->> 'note' = 'let me in zz7dplease'
     and not (j -> 'rows' -> 0 ->> 'member')::boolean
  then ok := ok + 1; else problems := problems || ('requests waiting: ' || left(j::text, 300)); end if;
  j := public.board_requests_page(bd, 'approved');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'name' = 'Vic Zz7dqa' and j -> 'rows' -> 0 -> 'decided_by' ->> 'name' = 'Ann Zz7dqa' and (j -> 'rows' -> 0 ->> 'decided_at') is not null
  then ok := ok + 1; else problems := problems || ('requests approved: ' || left(j::text, 300)); end if;
  if (public.board_requests_page(bd, 'turned_down') -> 'rows' -> 0 ->> 'name') = 'Wes Zz7dqa' then ok := ok + 1; else problems := problems || 'requests turned down'::text; end if;
  if (public.board_requests_page(bd, 'all', 'zz7dplease') ->> 'total')::int = 1 and (public.board_requests_page(bd, 'all', 'Oslo') ->> 'total')::int = 1
  then ok := ok + 1; else problems := problems || 'requests search'::text; end if;
  j := public.board_requests_page(bd, 'all', null, 'name', 'asc');
  if j -> 'rows' -> 0 ->> 'name' = 'Uma Zz7dqa' and j -> 'rows' -> 2 ->> 'name' = 'Wes Zz7dqa' then ok := ok + 1; else problems := problems || 'requests sort by name'::text; end if;
  j := public.board_requests_page(bd, 'all', null, 'created_at', 'asc', 1, 2);
  if jsonb_array_length(j -> 'rows') = 1 and j -> 'rows' -> 0 ->> 'name' = 'Wes Zz7dqa' then ok := ok + 1; else problems := problems || 'requests paging'::text; end if;
  if jsonb_array_length(public.board_requests(bd)) = 1 then ok := ok + 1; else problems := problems || 'old board_requests changed'::text; end if;
  -- approving through the old function shows up as approved, with who decided
  perform public.board_decide(rq, true);
  j := public.board_requests_page(bd, 'approved', 'Uma');
  if (j ->> 'total')::int = 1 and (j -> 'rows' -> 0 ->> 'member')::boolean and j -> 'rows' -> 0 -> 'decided_by' ->> 'name' = 'Ann Zz7dqa'
  then ok := ok + 1; else problems := problems || 'approve then list'::text; end if;

  -- a team member who isn't an admin, and a board member who isn't a moderator
  perform set_config('request.jwt.claims', cb, true);
  begin perform public.business_inbox_page(biz); problems := problems || 'a non-admin read the inbox'::text; exception when others then ok := ok + 1; end;
  begin perform public.board_requests_page(bd); problems := problems || 'a non-moderator read the requests'::text; exception when others then ok := ok + 1; end;

  -- a stranger
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform public.business_inbox_page(biz); problems := problems || 'a stranger read the inbox'::text; exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.board_requests_page(bd); problems := problems || 'a stranger read the requests'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
