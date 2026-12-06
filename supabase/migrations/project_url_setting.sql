-- Scheduled jobs read this project's own address from a setting (6 Dec 2026, security baseline).
-- Before this, the pg_cron jobs posted to production's address, written into the migrations, so a
-- staging branch replaying them would have called production's edge functions.
--
-- The setting is the vault secret 'project_url' (e.g. https://<ref>.supabase.co, no trailing slash).
-- It is set once per project, by hand, and never in a migration (a migration replays on every branch):
--   select vault.create_secret('https://<ref>.supabase.co', 'project_url', 'This project''s API address, for pg_cron jobs');
-- With no 'project_url' (or no 'cron_secret'), the jobs do nothing. That's a fresh branch's state.
-- GitHub workflows are started only from production, whatever secrets a branch holds.

create or replace function private.project_url() returns text
language sql stable security definer set search_path = '' as $$
  select nullif(rtrim(trim(decrypted_secret), '/'), '') from vault.decrypted_secrets where name = 'project_url' limit 1
$$;

create or replace function private.is_production() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.project_url() = 'https://wbxeqxogzdcguwahoqnp.supabase.co', false)
$$;

-- Calls one of this project's edge functions with the cron secret. Returns the pg_net request id, or null
-- when this project has no address or cron secret set.
create or replace function private.call_edge(fn text, timeout_ms integer default 5000) returns bigint
language plpgsql security definer set search_path = '' as $$
declare base text := private.project_url(); sec text;
begin
  if fn not in ('emails', 'reminders', 'account-delete', 'wire-process') then
    raise exception 'unknown edge function %', fn;
  end if;
  select decrypted_secret into sec from vault.decrypted_secrets where name = 'cron_secret' limit 1;
  if base is null or sec is null then return null; end if;
  return net.http_post(
    url := base || '/functions/v1/' || fn,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', sec),
    body := '{}'::jsonb,
    timeout_milliseconds := timeout_ms);
end $$;

-- Same as before, plus: only production starts GitHub workflows.
create or replace function private.dispatch_workflow(workflow text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare tok text;
begin
  if workflow not in ('live-check.yml', 'usage-check.yml') then raise exception 'unknown workflow %', workflow; end if;
  if not private.is_production() then return null; end if;
  select decrypted_secret into tok from vault.decrypted_secrets where name = 'github_dispatch_token';
  if tok is null then return null; end if;
  return net.http_post(
    url := 'https://api.github.com/repos/familiar-strangers-app/website/actions/workflows/' || workflow || '/dispatches',
    headers := jsonb_build_object('Authorization', 'Bearer ' || tok, 'Accept', 'application/vnd.github+json',
                                  'X-GitHub-Api-Version', '2022-11-28', 'User-Agent', 'familiar-strangers-supabase', 'Content-Type', 'application/json'),
    body := '{"ref":"main"}'::jsonb);
end $$;

revoke all on function private.project_url(), private.is_production(), private.call_edge(text, integer)
  from public, anon, authenticated;

-- The four jobs that called an edge function by production's address. Same names and times as before;
-- cron.schedule with an existing name replaces that job's command.
select cron.schedule('invite-emails', '* * * * *', $cron$ select private.call_edge('emails') $cron$);
select cron.schedule('event-reminders', '7 * * * *', $cron$ select private.call_edge('reminders') $cron$);
select cron.schedule('account-delete-due', '43 15 * * *', $cron$ select private.call_edge('account-delete') $cron$);
select cron.schedule('wire-process', '* * * * *', $cron$ select private.call_edge('wire-process', 60000) $cron$);
