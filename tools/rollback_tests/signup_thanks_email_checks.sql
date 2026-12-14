-- Checks for 20261206211832_signup_thanks_email.sql. Nothing is sent: the edge function isn't called, and everything rolls back.
-- declare: j jsonb; s1 uuid; s2 uuid; n int;
  -- 1. Older sign-ups are marked done, so nobody gets a late thank-you. (Only those from before the migration, 7 Dec:
  --    later ones may wait for the job, and on staging, which sends nothing, they do.)
  if not exists (select 1 from public.signups where thanks_sent_at is null and created_at < '2026-12-07 00:00+13') then ok := ok + 1;
  else problems := problems || 'older sign-ups still queued'::text; end if;
  -- 2. A stranger joins the way the form does; the job picks it up once.
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
  values ('Rb', 'Thanks', 'rb-thanks@example.com', 'Auckland', '{}', true, 'test', '{}');
  insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
  values ('Rb', 'Blocked', 'rb-blocked@example.com', 'Auckland', '{}', true, 'test', '{}');
  -- a stranger can't call the job's functions or read the new columns
  begin perform public.signup_thanks_due(5); problems := problems || 'anon ran signup_thanks_due'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"authenticated"}', true);
  set local role authenticated;
  begin perform public.signup_thanks_due(5); problems := problems || 'member ran signup_thanks_due'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform thanks_sent_at from public.signups limit 1; problems := problems || 'member read thanks_sent_at'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
  select id into s1 from public.signups where email = 'rb-thanks@example.com';
  select id into s2 from public.signups where email = 'rb-blocked@example.com';
  -- since join_form_flood_brake the thank-you waits a few minutes, so the two sign-ups are made 10 minutes old
  update public.signups set created_at = now() - interval '10 minutes' where id in (s1, s2);
  insert into public.email_blocks (email, reason) values ('rb-blocked@example.com', 'bounced') on conflict (email) do nothing;
  set local role service_role;
  j := public.signup_thanks_due(20);
  if (select count(*) from jsonb_array_elements(j) e where e->>'email' = 'rb-thanks@example.com' and e->>'first_name' = 'Rb' and (e->>'signup_id')::uuid = s1) = 1
  then ok := ok + 1; else problems := problems || ('due list: ' || j::text); end if;
  if not exists (select 1 from jsonb_array_elements(j) e where e->>'email' = 'rb-blocked@example.com') then ok := ok + 1;
  else problems := problems || 'blocked address queued'::text; end if;
  -- 3. Claimed: a second run doesn't send it again.
  j := public.signup_thanks_due(20);
  if not exists (select 1 from jsonb_array_elements(j) e where e->>'email' in ('rb-thanks@example.com', 'rb-blocked@example.com')) then ok := ok + 1;
  else problems := problems || 'sent twice'::text; end if;
  -- 4. A failed send goes back in the queue; a sent one stays done.
  perform public.signup_thanks_retry(s1);
  -- since emails_retried_jobs_kept a failed send waits (1 minute after the first): that wait is over here
  reset role;
  if to_regclass('private.email_tries') is not null then
    execute 'update private.email_tries set next_try_at = now() where kind = $1 and ref = private.email_ref($1, $2)'
      using 'thanks', jsonb_build_object('p_signup', s1);
  end if;
  set local role service_role;
  j := public.signup_thanks_due(20);
  if exists (select 1 from jsonb_array_elements(j) e where e->>'email' = 'rb-thanks@example.com') then ok := ok + 1;
  else problems := problems || 'retry not re-queued'::text; end if;
  perform public.signup_thanks_sent(s1, 're_test');
  perform public.signup_thanks_retry(s1);
  reset role;
  if (select thanks_resend_id = 're_test' and thanks_sent_at is not null from public.signups where id = s1) then ok := ok + 1;
  else problems := problems || 'sent email re-queued'::text; end if;
  if (select thanks_resend_id from public.signups where id = s2) = 'blocked' then ok := ok + 1;
  else problems := problems || 'blocked not marked'::text; end if;
