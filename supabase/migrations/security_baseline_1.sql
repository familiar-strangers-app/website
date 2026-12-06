-- Security baseline, first fixes (6 Dec 2026). Reviewed and approved by Tim; detail in the vault.
-- Apply only after the ops-check edge function is live and the live and usage checks call it.
alter function private.own_avatar() set search_path = '';
alter function private.email_consents_append_only() set search_path = '';
revoke execute on function public.usage_report() from public, anon, authenticated;
revoke execute on function public.link_health() from public, anon, authenticated;
grant execute on function public.usage_report(), public.link_health() to service_role;
