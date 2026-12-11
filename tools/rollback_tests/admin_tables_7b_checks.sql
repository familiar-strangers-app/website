-- Checks for 20261207043843_admin_tables_7b.sql: paged admin lists (sort, filters, search, paging, counts), the Declined state with
-- who decided and when, Undo only where safe, HELD card links, and that members, strangers and the wrong admin type are refused.
-- declare: sup uuid; sa uuid; mem uuid; mem_email text; c_sup text; c_sa text; c_mem text; card uuid; j jsonb; j2 jsonb; ids uuid[]; s_held uuid; s_joined uuid; n int; fb uuid; ids_cy uuid[]; ids_cyana uuid[]; id_di uuid;
  select user_id into sup from private.admins where kind = 'super' order by user_id limit 1;
  select p.id, u.email into mem, mem_email from public.profiles p join auth.users u on u.id = p.id
  where not p.backoffice and p.deleting_at is null and not exists (select 1 from private.admins a where a.user_id = p.id) limit 1;
  select code into card from public.cards where code is not null limit 1;
  if sup is null or mem is null or card is null then problems := problems || 'no super admin, member or card to test with'::text; end if;
  c_sup := json_build_object('sub', sup, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  c_mem := json_build_object('sub', mem, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  sa := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', sa, 'authenticated', 'authenticated', 'tables-staff-admin@example.test', now(), '{}', '{}', now(), now());
  insert into public.profiles (id, handle, first_name, last_name, searchable, locale)
  values (sa, 'tables_sa_' || substr(replace(sa::text, '-', ''), 1, 8), 'Staff', 'Admin', false, 'en');
  insert into private.admins (user_id, kind) values (sa, 'staff');
  c_sa := json_build_object('sub', sa, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;

  -- test sign-ups: four from the website, 21 through one card link (the 20th onwards is HELD), one for a member who joined
  insert into public.signups (email, first_name, last_name, city, roles, consent, consent_text)
  values ('zz7b.ana@example.test', 'Ana', 'Zz7btest', 'Lima', 'Artist', true, 't'), ('zz7b.ben@example.test', 'Ben', 'Zz7btest', 'Oslo', 'Manager', true, 't'),
         ('zz7b.cy@example.test', 'Cy', 'Zz7btest', 'Lima', 'A&R', true, 't'), ('zz7b.di@example.test', 'Di', 'Zz7btest', 'Kyiv', 'Agent', true, 't');
  for n in 1..21 loop
    insert into public.signups (email, first_name, last_name, city, consent, consent_text, src_card_code, created_at)
    values ('zz7b.card' || n || '@example.test', 'Card' || n, 'Zz7bcard', 'Bonn', true, 't', card, now() - interval '1 hour' + n * interval '1 minute') returning id into s_held;
  end loop;
  select array_agg(id) into ids from public.signups where last_name = 'Zz7btest' and first_name in ('Ana', 'Ben');
  select array_agg(id) into ids_cy from public.signups where last_name = 'Zz7btest' and first_name = 'Cy';
  select array_agg(id) into ids_cyana from public.signups where last_name = 'Zz7btest' and first_name in ('Cy', 'Ana');
  select id into id_di from public.signups where last_name = 'Zz7btest' and first_name = 'Di';
  select id into s_joined from public.signups where lower(email) = lower(mem_email) order by created_at desc limit 1;
  if s_joined is null then insert into public.signups (email, first_name, last_name, city, consent, consent_text) values (mem_email, 'Joined', 'Zz7bjoined', 'Bonn', true, 't') returning id into s_joined; end if;

  -- 1. new columns closed to members and strangers; functions open to signed-in only
  if not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'signups'
       and column_name in ('declined_at', 'decided_by', 'decided_at') and grantee in ('anon', 'authenticated'))
     and not has_function_privilege('anon', 'public.admin_signups_page(text, text, text, text, text, text, int, int)', 'execute')
     and not has_function_privilege('anon', 'public.admin_signup_decide(uuid[], text)', 'execute')
     and not has_function_privilege('anon', 'public.admin_feedback_page(text, text, uuid, text, text, text, int, int)', 'execute')
     and has_function_privilege('authenticated', 'public.admin_wire_pen_page(text, text, text, text, int, int)', 'execute')
     and not has_function_privilege('authenticated', 'private.admin_like(text)', 'execute') then ok := ok + 1;
  else problems := problems || 'grants on new columns or functions are wrong'::text; end if;

  -- 2. a member (no admin type) is refused by every new function
  perform set_config('request.jwt.claims', c_mem, true); set local role authenticated;
  n := 0;
  begin perform public.admin_signups_page(); exception when others then n := n + 1; end;
  begin perform public.admin_signup_decide(array[s_held], 'approve'); exception when others then n := n + 1; end;
  begin perform public.admin_email_blocks_page(); exception when others then n := n + 1; end;
  begin perform public.admin_wire_pen_page(); exception when others then n := n + 1; end;
  begin perform public.admin_wire_claims_page(); exception when others then n := n + 1; end;
  begin perform public.admin_feedback_page(); exception when others then n := n + 1; end;
  reset role;
  if n = 6 then ok := ok + 1; else problems := problems || ('member got through ' || (6 - n) || ' of 6'); end if;
  -- an admin without a fresh code is refused too
  perform set_config('request.jwt.claims', json_build_object('sub', sup, 'role', 'authenticated', 'aal', 'aal1')::text, true); set local role authenticated;
  begin perform public.admin_signups_page(); problems := problems || 'admin without a code read join requests'::text;
  exception when others then ok := ok + 1; end;
  reset role;

  -- 3. the super admin: Waiting by default, counts, search, sort, paging
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  j := public.admin_signups_page('waiting', 'zz7btest');
  if (j -> 'counts' ->> 'waiting')::int = 4 and (j ->> 'total')::int = 4 and jsonb_array_length(j -> 'rows') = 4
     and (j -> 'rows' -> 0 ->> 'status') = 'waiting' and (j -> 'counts' ->> 'all')::int = 4 then ok := ok + 1;
  else problems := problems || ('waiting with search: ' || left(j::text, 300)); end if;
  j := public.admin_signups_page('all', 'zz7btest', null, null, 'name', 'asc');
  if j -> 'rows' -> 0 ->> 'first_name' = 'Ana' and j -> 'rows' -> 3 ->> 'first_name' = 'Di' then ok := ok + 1;
  else problems := problems || 'sort by name'::text; end if;
  j := public.admin_signups_page('all', 'zz7btest', null, 'Lima', 'name', 'desc');
  if (j ->> 'total')::int = 2 and j -> 'rows' -> 0 ->> 'first_name' = 'Cy' and j -> 'cities' ? 'Lima' then ok := ok + 1;
  else problems := problems || 'city filter or descending sort'::text; end if;
  j := public.admin_signups_page('all', 'zz7bcard', 'card', null, 'created_at', 'asc', 10, 0);
  j2 := public.admin_signups_page('all', 'zz7bcard', 'card', null, 'created_at', 'asc', 10, 10);
  if (j ->> 'total')::int = 21 and jsonb_array_length(j -> 'rows') = 10 and jsonb_array_length(j2 -> 'rows') = 10
     and j -> 'rows' -> 0 ->> 'first_name' = 'Card1' and j2 -> 'rows' -> 0 ->> 'first_name' = 'Card11' then ok := ok + 1;
  else problems := problems || ('paging: ' || left(j::text, 200)); end if;
  -- how they came in, and HELD from the 20th sign-up in a week through one card link
  j := public.admin_signups_page('all', 'zz7bcard', null, null, 'created_at', 'desc', 2, 0);
  if j -> 'rows' -> 0 ->> 'came_via' = 'card' and (j -> 'rows' -> 0 ->> 'held')::boolean and (j -> 'rows' -> 0 ->> 'card_week')::int >= 21
     and j -> 'rows' -> 0 -> 'brought_by' ->> 'name' is not null then ok := ok + 1;
  else problems := problems || ('held or came through: ' || left(j::text, 300)); end if;
  j := public.admin_signups_page('all', 'Card1 Zz7bcard');
  if not (j -> 'rows' -> 0 ->> 'held')::boolean then ok := ok + 1; else problems := problems || 'first card sign-up shown as held'::text; end if;
  begin perform public.admin_signups_page('all', null, null, null, 'email; drop table x'); problems := problems || 'bad sort accepted'::text;
  exception when others then ok := ok + 1; end;

  -- 4. approve two, decline one: who and when kept, counts move, logged
  j := public.admin_signup_decide(ids, 'approve');
  j2 := public.admin_signup_decide(ids, 'approve');   -- again: nothing changes
  if jsonb_array_length(j) = 2 and jsonb_array_length(j2) = 0 then ok := ok + 1; else problems := problems || 'approve returned wrong ids'::text; end if;
  perform public.admin_signup_decide(ids_cy, 'decline');
  j := public.admin_signups_page('all', 'zz7btest', null, null, 'name', 'asc');
  reset role;
  if j -> 'rows' -> 0 ->> 'status' = 'approved' and j -> 'rows' -> 0 ->> 'decided_by' is not null and j -> 'rows' -> 0 ->> 'decided_at' is not null
     and j -> 'rows' -> 2 ->> 'status' = 'declined' and (j -> 'counts' ->> 'approved')::int = 2 and (j -> 'counts' ->> 'declined')::int = 1
     and (j -> 'counts' ->> 'waiting')::int = 1 then ok := ok + 1;
  else problems := problems || ('after deciding: ' || left(j::text, 300)); end if;
  if (select count(*) from public.signups where id = any(ids) and approved and decided_by = sup and declined_at is null) = 2
     and (select approved from public.signups where first_name = 'Cy' and last_name = 'Zz7btest') = false
     and (select welcome_sent_at from public.signups where first_name = 'Cy' and last_name = 'Zz7btest') is null then ok := ok + 1;
  else problems := problems || 'decision not stored'::text; end if;
  if exists (select 1 from private.admin_audit where action = 'admin_signup_decide' and actor = sup and args ->> 'decision' = 'approve' and at > now() - interval '1 minute')
     and exists (select 1 from private.admin_audit where action = 'admin_signups_page' and actor = sup and at > now() - interval '1 minute') then ok := ok + 1;
  else problems := problems || 'not in the audit log'::text; end if;

  -- 5. Undo: a decline goes back to Waiting; an approval too until they've joined; after joining it's refused
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  perform public.admin_signup_decide(ids_cyana, 'undo');
  perform public.admin_signup_decide(array[s_joined], 'approve');
  begin perform public.admin_signup_decide(array[s_joined], 'undo'); problems := problems || 'undid the approval of someone who joined'::text;
  exception when others then if sqlerrm like '%already joined%' then ok := ok + 1; else problems := problems || ('undo joined: ' || sqlerrm); end if; end;
  j := public.admin_signups_page('all', mem_email, null, null, 'created_at', 'desc', 200, 0);
  reset role;
  if (select count(*) from public.signups where first_name in ('Cy', 'Ana') and last_name = 'Zz7btest' and not approved and declined_at is null and decided_by is null) = 2
  then ok := ok + 1; else problems := problems || 'undo did not go back to waiting'::text; end if;
  if exists (select 1 from jsonb_array_elements(j -> 'rows') r where r ->> 'id' = s_joined::text and (r ->> 'has_card')::boolean and r ->> 'status' = 'approved')
  then ok := ok + 1; else problems := problems || 'joined row'::text; end if;

  -- 6. a staff admin can work join requests; the old approve records who decided
  perform set_config('request.jwt.claims', c_sa, true); set local role authenticated;
  perform public.admin_set_approved(id_di, true);
  j := public.admin_signups_page('approved', 'zz7btest');
  reset role;
  if (select decided_by from public.signups where first_name = 'Di' and last_name = 'Zz7btest') = sa and (j ->> 'total')::int = 2 then ok := ok + 1;
  else problems := problems || 'staff admin approve or old approve'::text; end if;

  -- 7. blocked addresses: masked, searchable by the full address, blocked vs cleared counts
  insert into public.email_blocks (email, reason, detail) values ('zz7b.blocked@example.test', 'bounced', '{}'), ('zz7b.cleared@example.test', 'complained', '{}');
  update public.email_blocks set cleared_at = now(), cleared_by = sup where email = 'zz7b.cleared@example.test';
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  j := public.admin_email_blocks_page('blocked', 'zz7b.blocked@example.test');
  j2 := public.admin_email_blocks_page('all', 'zz7b.', 'reason', 'asc');
  reset role;
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'email' <> 'zz7b.blocked@example.test' and j -> 'rows' -> 0 ->> 'key' = md5('zz7b.blocked@example.test')
     and (j2 -> 'counts' ->> 'cleared')::int = 1 and (j2 -> 'counts' ->> 'blocked')::int = 1 and j2 -> 'rows' -> 0 ->> 'reason' = 'bounced'
     and j2 -> 'rows' -> 1 ->> 'cleared_by' is not null then ok := ok + 1;
  else problems := problems || ('blocked addresses: ' || left(j2::text, 300)); end if;

  -- 8. feedback: counts by status, search, source filter
  insert into public.feedback (profile_id, source, body, page) values (mem, 'app', 'zz7btest the map is slow', '#/map') returning id into fb;
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  j := public.admin_feedback_page('open', 'app', null, 'zz7btest');
  j2 := public.admin_feedback_page('done', 'email', null, 'zz7btest');
  reset role;
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = fb::text and j -> 'rows' -> 0 -> 'member' ->> 'id' = mem::text
     and (j2 ->> 'total')::int = 0 and j ? 'tags' and j ? 'unread' then ok := ok + 1;
  else problems := problems || ('feedback: ' || left(j::text, 300)); end if;

  -- 9. holding pen and claims answer with every tab and status, and refuse a bad one
  perform set_config('request.jwt.claims', c_sup, true); set local role authenticated;
  n := 0;
  for u in select unnest(array['unknown', 'forward', 'failed_check', 'drafts', 'problems', 'ignored']) loop
    j := public.admin_wire_pen_page(u, null, 'sender', 'asc', 5, 0); if j ? 'total' and j ? 'rows' then n := n + 1; end if;
  end loop;
  for u in select unnest(array['needs_admin', 'waiting', 'approved', 'turned_down', 'withdrawn', 'all']) loop
    j := public.admin_wire_claims_page(u, null, 'business', 'asc', 5, 0); if j ? 'counts' and j ? 'rows' then n := n + 1; end if;
  end loop;
  begin perform public.admin_wire_pen_page('everything'); exception when others then n := n + 1; end;
  begin perform public.admin_wire_claims_page('all', null, 'nope'); exception when others then n := n + 1; end;
  reset role;
  if n = 14 then ok := ok + 1; else problems := problems || ('pen or claims: ' || n || ' of 14'); end if;
  -- a staff admin reads the pen and claims; strangers can't
  perform set_config('request.jwt.claims', c_sa, true); set local role authenticated;
  begin perform public.admin_wire_pen_page(); perform public.admin_wire_claims_page(); perform public.admin_feedback_page(); ok := ok + 1;
  exception when others then problems := problems || ('staff admin refused: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  begin perform public.admin_signups_page(); problems := problems || 'stranger read join requests'::text;
  exception when others then ok := ok + 1; end;
  reset role;
