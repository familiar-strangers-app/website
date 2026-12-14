-- Checks for 20261206034944_project_url_setting.sql. tools/rollback_tests/build.py puts the migration in front of these
-- inside one do-block that always ends in an exception, so nothing is kept (and nothing is sent: pg_net
-- only sends requests that were committed).
  -- 0. Run again on a project that has its address: set it aside inside the rolled-back block, so the checks start
  --    from no setting, as the migration did.
  begin perform vault.update_secret(v.id, v.decrypted_secret, 'project_url_set_aside_by_test') from vault.decrypted_secrets v where v.name = 'project_url';
  exception when others then problems := problems || ('couldn''t set the project''s address aside: ' || sqlerrm); end;
  -- 1. No setting yet: nothing is called.
  if private.project_url() is null then ok := ok + 1; else problems := problems || 'project_url set before the test'::text; end if;
  if private.call_edge('emails') is null then ok := ok + 1; else problems := problems || 'call_edge ran with no address'::text; end if;
  if not private.is_production() then ok := ok + 1; else problems := problems || 'production with no address'::text; end if;
  if private.dispatch_workflow('live-check.yml') is null then ok := ok + 1; else problems := problems || 'dispatch with no address'::text; end if;
  -- 2. Production's address (written loosely) is read cleanly.
  sid := vault.create_secret(' https://wbxeqxogzdcguwahoqnp.supabase.co/ ', 'project_url', 'test');
  if private.project_url() = 'https://wbxeqxogzdcguwahoqnp.supabase.co' then ok := ok + 1; else problems := problems || ('project_url read as ' || coalesce(private.project_url(), 'null')); end if;
  if private.is_production() then ok := ok + 1; else problems := problems || 'not production'::text; end if;
  -- 3. The call goes to this project's function with the cron secret.
  rid := private.call_edge('emails');
  select url, headers->>'x-cron-secret' is not null, timeout_milliseconds into u, has_secret, tmo from net.http_request_queue where id = rid;
  if u = 'https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/emails' and has_secret and tmo = 5000 then ok := ok + 1; else problems := problems || ('emails call: ' || coalesce(u, 'none')); end if;
  rid := private.call_edge('wire-process', 60000);
  select url, timeout_milliseconds into u, tmo from net.http_request_queue where id = rid;
  if u like '%/functions/v1/wire-process' and tmo = 60000 then ok := ok + 1; else problems := problems || 'wire-process call'::text; end if;
  begin perform private.call_edge('welcome'); problems := problems || 'unknown function allowed'::text;
  exception when others then ok := ok + 1; end;
  -- 4. Production starts the live check; a branch (another address) doesn't, and calls its own functions.
  --    (only where the GitHub token is in the vault: production has it, staging doesn't; elsewhere it's skipped, not ok)
  if not exists (select 1 from vault.decrypted_secrets where name = 'github_dispatch_token') then skipped := skipped || 'production dispatch (no GitHub token here)'::text;
  elsif private.dispatch_workflow('live-check.yml') is not null then ok := ok + 1; else problems := problems || 'production dispatch returned null'::text; end if;
  perform vault.update_secret(sid, 'https://stagingref.supabase.co');
  if not private.is_production() then ok := ok + 1; else problems := problems || 'staging counted as production'::text; end if;
  if private.dispatch_workflow('live-check.yml') is null then ok := ok + 1; else problems := problems || 'staging started a workflow'::text; end if;
  rid := private.call_edge('reminders');
  select url into u from net.http_request_queue where id = rid;
  if u = 'https://stagingref.supabase.co/functions/v1/reminders' then ok := ok + 1; else problems := problems || ('staging call: ' || coalesce(u, 'none')); end if;
  -- 5. The jobs: same names and times, no address written in.
  --    (later migrations add their own jobs, so this counts the four this one rewrote, not every job)
  if (select count(*) from cron.job where jobname in ('invite-emails', 'event-reminders', 'account-delete-due', 'wire-process')) = 4 then ok := ok + 1; else problems := problems || 'job count changed'::text; end if;
  if not exists (select 1 from cron.job where command ilike '%supabase.co%') then ok := ok + 1; else problems := problems || 'a job still has an address'::text; end if;
  --    (emails_retried_jobs_kept gives account-delete a 60-second timeout: either command is this one's)
  if (select count(*) from cron.job where (jobname, schedule, command) in (
        ('invite-emails', '* * * * *', ' select private.call_edge(''emails'') '),
        ('event-reminders', '7 * * * *', ' select private.call_edge(''reminders'') '),
        ('account-delete-due', '43 15 * * *', ' select private.call_edge(''account-delete'') '),
        ('account-delete-due', '43 15 * * *', ' select private.call_edge(''account-delete'', 60000) '),
        ('wire-process', '* * * * *', ' select private.call_edge(''wire-process'', 60000) '))) = 4
  then ok := ok + 1; else problems := problems || 'job commands or times'::text; end if;
  if (select count(*) from cron.job where jobname in ('live-link-check', 'weekly-usage-check', 'activity-rollup', 'fill-series')) = 4 then ok := ok + 1; else problems := problems || 'other jobs touched'::text; end if;
  -- 6. Nobody outside can run them.
  if not has_function_privilege('anon', 'private.call_edge(text, integer)', 'execute')
     and not has_function_privilege('authenticated', 'private.call_edge(text, integer)', 'execute')
     and not has_function_privilege('authenticated', 'private.project_url()', 'execute')
     and not has_function_privilege('anon', 'private.is_production()', 'execute')
     and not has_function_privilege('authenticated', 'private.dispatch_workflow(text)', 'execute')
  then ok := ok + 1; else problems := problems || 'grants'::text; end if;
