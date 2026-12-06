-- Checks for project_url_setting.sql. tools/rollback_tests/build.py puts the migration in front of these
-- inside one do-block that always ends in an exception, so nothing is kept (and nothing is sent: pg_net
-- only sends requests that were committed).
  -- 1. No setting yet: nothing is called.
  if private.project_url() is null then ok := ok + 1; else problems := problems || 'project_url set before the test'; end if;
  if private.call_edge('emails') is null then ok := ok + 1; else problems := problems || 'call_edge ran with no address'; end if;
  if not private.is_production() then ok := ok + 1; else problems := problems || 'production with no address'; end if;
  if private.dispatch_workflow('live-check.yml') is null then ok := ok + 1; else problems := problems || 'dispatch with no address'; end if;
  -- 2. Production's address (written loosely) is read cleanly.
  sid := vault.create_secret(' https://wbxeqxogzdcguwahoqnp.supabase.co/ ', 'project_url', 'test');
  if private.project_url() = 'https://wbxeqxogzdcguwahoqnp.supabase.co' then ok := ok + 1; else problems := problems || ('project_url read as ' || coalesce(private.project_url(), 'null')); end if;
  if private.is_production() then ok := ok + 1; else problems := problems || 'not production'; end if;
  -- 3. The call goes to this project's function with the cron secret.
  rid := private.call_edge('emails');
  select url, headers->>'x-cron-secret' is not null, timeout_milliseconds into u, has_secret, tmo from net.http_request_queue where id = rid;
  if u = 'https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/emails' and has_secret and tmo = 5000 then ok := ok + 1; else problems := problems || ('emails call: ' || coalesce(u, 'none')); end if;
  rid := private.call_edge('wire-process', 60000);
  select url, timeout_milliseconds into u, tmo from net.http_request_queue where id = rid;
  if u like '%/functions/v1/wire-process' and tmo = 60000 then ok := ok + 1; else problems := problems || 'wire-process call'; end if;
  begin perform private.call_edge('welcome'); problems := problems || 'unknown function allowed';
  exception when others then ok := ok + 1; end;
  -- 4. Production starts the live check; a branch (another address) doesn't, and calls its own functions.
  if private.dispatch_workflow('live-check.yml') is not null then ok := ok + 1; else problems := problems || 'production dispatch returned null'; end if;
  perform vault.update_secret(sid, 'https://stagingref.supabase.co');
  if not private.is_production() then ok := ok + 1; else problems := problems || 'staging counted as production'; end if;
  if private.dispatch_workflow('live-check.yml') is null then ok := ok + 1; else problems := problems || 'staging started a workflow'; end if;
  rid := private.call_edge('reminders');
  select url into u from net.http_request_queue where id = rid;
  if u = 'https://stagingref.supabase.co/functions/v1/reminders' then ok := ok + 1; else problems := problems || ('staging call: ' || coalesce(u, 'none')); end if;
  -- 5. The jobs: same names and times, no address written in.
  if (select count(*) from cron.job) = 8 then ok := ok + 1; else problems := problems || 'job count changed'; end if;
  if not exists (select 1 from cron.job where command ilike '%supabase.co%') then ok := ok + 1; else problems := problems || 'a job still has an address'; end if;
  if (select count(*) from cron.job where (jobname, schedule, command) in (
        ('invite-emails', '* * * * *', ' select private.call_edge(''emails'') '),
        ('event-reminders', '7 * * * *', ' select private.call_edge(''reminders'') '),
        ('account-delete-due', '43 15 * * *', ' select private.call_edge(''account-delete'') '),
        ('wire-process', '* * * * *', ' select private.call_edge(''wire-process'', 60000) '))) = 4
  then ok := ok + 1; else problems := problems || 'job commands or times'; end if;
  if (select count(*) from cron.job where jobname in ('live-link-check', 'weekly-usage-check', 'activity-rollup', 'fill-series')) = 4 then ok := ok + 1; else problems := problems || 'other jobs touched'; end if;
  -- 6. Nobody outside can run them.
  if not has_function_privilege('anon', 'private.call_edge(text, integer)', 'execute')
     and not has_function_privilege('authenticated', 'private.call_edge(text, integer)', 'execute')
     and not has_function_privilege('authenticated', 'private.project_url()', 'execute')
     and not has_function_privilege('anon', 'private.is_production()', 'execute')
     and not has_function_privilege('authenticated', 'private.dispatch_workflow(text)', 'execute')
  then ok := ok + 1; else problems := problems || 'grants'; end if;
