-- Checks for 20261213000013_join_form_flood_brake.sql (ticket 13, review fixes B 5): the join form refuses a flood.
-- Sign-ups are made as a stranger (anon), the way the join form posts. The limit is set, inside this rolled-back
-- block only, to a few above the sign-ups already made this minute, so the test doesn't depend on the live number.
-- Nothing is sent: no edge function is called, and the test shows no request was queued for one.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: base int; n int; lim int; st text; j jsonb; s1 uuid; net0 bigint; cons0 bigint;
  -- the migration is safe to run twice
-- migration again
  -- 0. The settings row: one number for the limit, one for the delay.
  begin
    execute 'select per_minute from private.join_form_settings where id' into lim;
    if lim between 1 and 10000 then ok := ok + 1; else problems := problems || ('limit: ' || coalesce(lim::text, 'none')); end if;
  exception when others then problems := problems || ('no settings row: ' || sqlerrm); end;
  if to_regclass('net.http_request_queue') is not null then
    execute 'select count(*) from net.http_request_queue' into net0;
  end if;
  select count(*) into cons0 from public.email_consents;
  -- 3 more sign-ups this minute are allowed, the 4th is refused
  select count(*) into base from public.signups where created_at > clock_timestamp() - interval '1 minute';
  begin execute format('update private.join_form_settings set per_minute = %s where id', base + 3);
  exception when others then null; end;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  -- 1. A stranger can't read or change the settings.
  begin perform 1 from private.join_form_settings; problems := problems || 'anon read the settings'::text;
  exception when insufficient_privilege or undefined_table then ok := ok + 1; end;
  -- 1b. One array insert that starts below the limit (room for 3) and crosses it (5 rows): refused whole.
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
    select 'Rb', 'Flood', 'rb-flood+x' || g || '@example.com', 'Auckland', '{}', true, 'test', '{}' from generate_series(1, 5) g;
    problems := problems || 'batch crossing the limit accepted'::text;
  exception when others then
    get stacked diagnostics st = returned_sqlstate;
    if st = 'PT429' then ok := ok + 1; else problems := problems || ('crossing batch refusal: ' || st || ' ' || sqlerrm); end if;
  end;
  -- (that none of it was written is checked in 7, as the owner)
  -- 2. Below the limit: three plus-tagged sign-ups go in (different addresses, same mailbox).
  for i in 1..3 loop
    begin
      insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
      values ('Rb', 'Flood', 'rb-flood+' || i || '@example.com', 'Auckland', '{}', true, 'test', '{}');
      ok := ok + 1;
    exception when others then problems := problems || ('sign-up ' || i || ' below the limit refused: ' || sqlerrm); end;
  end loop;
  -- 3. Past the limit: refused, with the answer the form tells apart (PT429, 'signups_busy', nothing more).
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
    values ('Rb', 'Flood', 'rb-flood+4@example.com', 'Auckland', '{}', true, 'test', '{}');
    problems := problems || 'sign-up past the limit accepted'::text;
  exception when others then
    get stacked diagnostics st = returned_sqlstate;
    if st = 'PT429' and sqlerrm = 'signups_busy' then ok := ok + 1;
    else problems := problems || ('refusal: ' || st || ' ' || sqlerrm); end if;
  end;
  -- 4. Many rows in one request (as an array post does) past the limit: refused whole.
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
    select 'Rb', 'Flood', 'rb-flood+b' || g || '@example.com', 'Auckland', '{}', true, 'test', '{}' from generate_series(1, 5) g;
    problems := problems || 'batch past the limit accepted'::text;
  exception when others then
    get stacked diagnostics st = returned_sqlstate;
    if st = 'PT429' then ok := ok + 1; else problems := problems || ('batch refusal: ' || st || ' ' || sqlerrm); end if;
  end;
  -- 5. The same address twice is still refused by its own brake (once there's room again).
  reset role;
  perform set_config('request.jwt.claims', null, true);
  begin execute format('update private.join_form_settings set per_minute = %s where id', base + 100);
  exception when others then null; end;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
    values ('Rb', 'Flood', 'RB-flood+1@example.com', 'Auckland', '{}', true, 'test', '{}');
    problems := problems || 'same address twice accepted'::text;
  exception when unique_violation then ok := ok + 1; end;
  -- 6. Below the limit again, a normal sign-up works.
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text, utm)
    values ('Rb', 'Normal', 'rb-normal@example.com', 'Auckland', '{}', true, 'test', '{}');
    ok := ok + 1;
  exception when others then problems := problems || ('normal sign-up refused: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
  -- 7. Refused rows were never written, so they left no consent rows either.
  if not exists (select 1 from public.signups where email like 'rb-flood+b%@example.com' or email = 'rb-flood+4@example.com')
  then ok := ok + 1; else problems := problems || 'refused rows were written'::text; end if;
  if not exists (select 1 from public.signups where email like 'rb-flood+x%@example.com') then ok := ok + 1;
  else problems := problems || 'part of the crossing batch was written'::text; end if;
  select count(*) into n from public.signups where email like 'rb-flood+_@example.com' or email = 'rb-normal@example.com';
  if n = 4 then ok := ok + 1; else problems := problems || ('rows written: ' || n); end if;
  if (select count(*) from public.email_consents) - cons0 = 2 * n then ok := ok + 1;
  else problems := problems || ('consent rows: ' || ((select count(*) from public.email_consents) - cons0)); end if;
  -- 8. The thank-you waits: not due within the minute, due once the sign-up is 6 minutes old.
  select id into s1 from public.signups where email = 'rb-normal@example.com';
  set local role service_role;
  j := public.signup_thanks_due(50);
  reset role;
  if not exists (select 1 from jsonb_array_elements(j) e where e->>'email' like 'rb-%@example.com') then ok := ok + 1;
  else problems := problems || 'thank-you due within the minute'::text; end if;
  if (select thanks_sent_at is null from public.signups where id = s1) then ok := ok + 1;
  else problems := problems || 'new sign-up claimed early'::text; end if;
  update public.signups set created_at = now() - interval '6 minutes' where id = s1;
  set local role service_role;
  j := public.signup_thanks_due(50);
  reset role;
  if exists (select 1 from jsonb_array_elements(j) e where e->>'email' = 'rb-normal@example.com') then ok := ok + 1;
  else problems := problems || 'thank-you not due after 6 minutes'::text; end if;
  -- 9. Nothing was sent: no web request queued for an edge function in this block.
  if to_regclass('net.http_request_queue') is null then skipped := skipped || 'no pg_net queue'::text;
  else
    execute 'select count(*) from net.http_request_queue' into n;
    if n = net0 then ok := ok + 1; else problems := problems || 'a web request was queued'::text; end if;
  end if;
