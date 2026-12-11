-- Checks for 20261207015310_welcome_service_grants.sql. Nothing is sent, and everything rolls back.
-- declare: s1 uuid; e text; a boolean; w timestamptz;
  insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm, approved)
  values ('Rb', 'Welcome', 'rb-welcome@example.com', 'Auckland', '{}', true, 'test', '{}', true) returning id into s1;
  -- 1. The service key can read what the function selects, and stamp welcome_sent_at (as the function does).
  set local role service_role;
  select email, approved into e, a from public.signups where id = s1;
  if e = 'rb-welcome@example.com' and a then ok := ok + 1; else problems := problems || 'service_role could not read the signup'::text; end if;
  update public.signups set welcome_sent_at = now() where id = s1;
  -- 2. ...but nothing more: no other columns, no other writes.
  begin perform last_name from public.signups limit 1; problems := problems || 'service_role read last_name'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin update public.signups set approved = false where id = s1; problems := problems || 'service_role updated approved'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  select welcome_sent_at into w from public.signups where id = s1;
  if w is not null then ok := ok + 1; else problems := problems || 'welcome_sent_at not stamped'::text; end if;
  -- 3. Members and strangers still can't read the email column.
  perform set_config('request.jwt.claims', '{"role":"authenticated"}', true);
  set local role authenticated;
  begin perform email from public.signups limit 1; problems := problems || 'member read signups.email'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform email from public.signups limit 1; problems := problems || 'anon read signups.email'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
