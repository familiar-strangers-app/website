-- Security baseline, step 1 (applied 6 Dec 2026). Lets ops-check (which runs as the service role) call the two
-- check functions. Adds access only; strangers and members keep theirs until security_baseline_1.sql is applied
-- after PR #1 merges, which takes it away from them.
grant execute on function public.usage_report(), public.link_health() to service_role;
