-- New-look 126 part 2: the admin log's store and its one writer.
-- The log is private.admin_audit: one row each time someone who runs the app opens, changes or downloads something in
-- App admin. Nobody has a grant on it. How it works, and what each action writes: supabase/app.md, "The admin log".
-- 1. Four columns, all nullable: did (opened, changed, downloaded), page, thing (the kind of thing) and thing_id.
-- 2. private.admin_log: the one function that puts a row there. It refuses, and so stops the function that called it, when
--    the caller isn't an admin with the code entered, when a fact isn't plain, and when the row can't be written.
--    private.admin_audit_add, the name it had, is a call to it.
-- 3. What each action name says in the new columns (private.admin_log_names), and the rows from before given the same.
--    Their own words stay. An action it doesn't know keeps its row, with the new columns empty.
-- 4. Every App admin function that hands over people, businesses or a file, or changes something, writes its line in the
--    same call: each changed in its live text (pg_get_functiondef), its line and nothing else. One that wrote nothing
--    before and was `stable` is `volatile` now. What is decided on the News wire keeps its own record, public.wire_audit.
-- 5. private.admin_log_prune: deletes lines once they are 13 months old, from the log and, for what an FS app owner did,
--    from public.wire_audit. NOT SCHEDULED HERE. Turning it on is Tim's own yes, asked alone, by this one line:
--      select cron.schedule('admin-log-prune', '33 15 * * *', $$select private.admin_log_prune()$$);
-- Safe to run twice.

-- 1. The columns --------------------------------------------------------------------------------------------------
alter table private.admin_audit add column if not exists did text check (did in ('opened', 'changed', 'downloaded'));
alter table private.admin_audit add column if not exists page text;
alter table private.admin_audit add column if not exists thing text;
alter table private.admin_audit add column if not exists thing_id text;
comment on table private.admin_audit is 'The admin log: who opened, changed or downloaded what in App admin. Rows come from private.admin_log only, and go at 13 months by private.admin_log_prune only. Ids and plain facts, never a name, an address, a title or words somebody typed.';

-- 2. The writer ---------------------------------------------------------------------------------------------------
-- p_action: the function's own name for it. p_facts: ids, numbers, dates, yes or no, and single lower-case words. A word or
-- a number the caller sent goes through one of the two below first, unless the function has refused all but its own choices
-- by then. Gives back when the row was written.
create or replace function private.admin_log(p_action text, p_did text, p_page text, p_thing text, p_id text default null, p_facts jsonb default '{}'::jsonb)
returns timestamptz language plpgsql volatile security definer set search_path = '' as $$
declare f jsonb := coalesce(p_facts, '{}'::jsonb); written timestamptz;
begin
  if not private.is_admin() then raise exception 'not allowed'; end if;
  if jsonb_typeof(f) <> 'object' or p_id !~ '^([0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|[0-9a-f]{32})$'
     or exists (select 1 from jsonb_path_query(f, 'strict $.** ? (@.type() == "string")') v
                where v #>> '{}' !~ '^([a-z0-9_]{1,40}|[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|-infinity|\d{4,7}-\d\d-\d\d(T[0-9:.+Z-]{1,25})?( BC)?)$') then
    raise exception 'the admin log takes ids and plain facts only' using errcode = '22023';
  end if;
  insert into private.admin_audit (actor, action, args, did, page, thing, thing_id)
  values ((select auth.uid()), p_action, f, p_did, p_page, p_thing, p_id) returning at into written;
  return written;
end $$;
revoke all on function private.admin_log(text, text, text, text, text, jsonb) from public, anon, authenticated, service_role;

-- A choice the caller sent, for a line: itself when it is one of the function's own, 'other' when it isn't.
create or replace function private.admin_log_one_of(p_sent text, variadic p_choices text[]) returns text
language sql immutable security definer set search_path = '' as $$
  select case when p_sent is null or p_sent = any (p_choices) then p_sent else 'other' end $$;
revoke all on function private.admin_log_one_of(text, text[]) from public, anon, authenticated, service_role;
-- A number the caller sent, the same way: itself from 0 to p_most.
create or replace function private.admin_log_count(p_sent integer, p_most integer) returns jsonb
language sql immutable security definer set search_path = '' as $$
  select case when p_sent is null then 'null'::jsonb when p_sent between 0 and p_most then to_jsonb(p_sent) else '"other"'::jsonb end $$;
revoke all on function private.admin_log_count(integer, integer) from public, anon, authenticated, service_role;

-- 3. What each action name says -----------------------------------------------------------------------------------
-- id_in: where the thing's id is among the facts (a list with one id in it counts; with more, the facts keep them).
create or replace function private.admin_log_names(p_action text, p_facts jsonb, out did text, out page text, out thing text, out thing_id text)
language sql immutable security definer set search_path = '' as $$
  select m.did, m.page, m.thing, case jsonb_typeof(p_facts -> m.id_in)
      when 'string' then p_facts ->> m.id_in
      when 'array' then case when jsonb_array_length(p_facts -> m.id_in) = 1 then p_facts -> m.id_in ->> 0 end end
  from (values
    ('admin_signups', 'opened', 'join_requests', 'signup', null),
    ('admin_signups_page', 'opened', 'join_requests', 'signup', null),
    ('admin_signup_decide', 'changed', 'join_requests', 'signup', 'ids'),
    ('admin_request_flags', 'opened', 'directory_requests', 'member', null),
    ('admin_email_blocks', 'opened', 'blocked_addresses', 'address', null),
    ('admin_email_blocks_page', 'opened', 'blocked_addresses', 'address', null),
    ('event_open', 'opened', 'private_events', 'event', 'event'),
    ('admin_member_roles', 'opened', 'member_roles', 'member', null),
    ('admin_plans', 'opened', 'member_roles', 'member', null),
    ('admin_plan_set', 'changed', 'member_roles', 'member', 'profile'),
    ('admin_plan_extra_set', 'changed', 'member_roles', 'member', 'profile'),
    ('admin_plan_limit_set', 'changed', 'plan_limits', 'plan_limit', null),
    ('admin_feedback', 'opened', 'support', 'message', null),
    ('admin_feedback_page', 'opened', 'support', 'message', null),
    ('admin_wire_pen', 'opened', 'wires_in', 'wire_email', null),
    ('admin_wire_pen_page', 'opened', 'wires_in', 'wire_email', null),
    ('admin_wire_item', 'opened', 'wires_in', 'wire_email', 'id'),
    ('admin_wire_raw_path', 'opened', 'wires_in', 'wire_email', 'id'),
    ('admin_wire_claims', 'opened', 'claims', 'claim', null),
    ('admin_wire_claims_page', 'opened', 'claims', 'claim', null),
    ('admin_taste_makers', 'opened', 'taste_makers', 'member', null),
    ('wire_promo_people', 'opened', 'business_wires', 'wire', 'promo'),
    ('wire_stats_export', 'downloaded', 'business_wires', 'business', 'business'),
    ('stats_download', 'downloaded', 'stats', 'stats', null)) m(action, did, page, thing, id_in)
  where m.action = p_action;
$$;
revoke all on function private.admin_log_names(text, jsonb) from public, anon, authenticated, service_role;

create or replace function private.admin_audit_add(p_action text, p_args jsonb) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare n record;
begin
  select * into n from private.admin_log_names(p_action, p_args);
  perform private.admin_log(p_action, n.did, n.page, n.thing, n.thing_id, p_args);
end $$;
revoke all on function private.admin_audit_add(text, jsonb) from public, anon, authenticated, service_role;

update private.admin_audit a set did = n.did, page = n.page, thing = n.thing, thing_id = n.thing_id
from (select b.id, x.* from private.admin_audit b cross join lateral private.admin_log_names(b.action, b.args) x where b.did is null) n
where a.id = n.id and n.did is not null;

-- 4. Each function's line -----------------------------------------------------------------------------------------
-- Join requests.

do $log$
declare d text := pg_get_functiondef('public.admin_signups()'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_signups'', ''{}''::jsonb);' in d) = 0 then
    raise exception 'admin_log_store: public.admin_signups is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_signups'', ''{}''::jsonb);',
      'perform private.admin_log(''admin_signups'', ''opened'', ''join_requests'', ''signup'', null, ''{}''::jsonb);');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_signups_page(text, text, text, text, text, text, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_signups_page'', jsonb_build_object(''status'', p_status, ''q'', p_q is not null, ''offset'', p_offset));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_signups_page is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_signups_page'', jsonb_build_object(''status'', p_status, ''q'', p_q is not null, ''offset'', p_offset));',
      'perform private.admin_log(''admin_signups_page'', ''opened'', ''join_requests'', ''signup'', null, jsonb_build_object(''status'', p_status, ''q'', p_q is not null, ''offset'', private.admin_log_count(p_offset, (r ->> ''total'')::int)));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_signup_decide(uuid[], text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_signup_decide'', jsonb_build_object(''decision'', p_decision, ''ids'', to_jsonb(coalesce(changed, ''{}''))));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_signup_decide is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_signup_decide'', jsonb_build_object(''decision'', p_decision, ''ids'', to_jsonb(coalesce(changed, ''{}''))));',
      'perform private.admin_log(''admin_signup_decide'', ''changed'', ''join_requests'', ''signup'', case when cardinality(changed) = 1 then changed[1]::text end, jsonb_build_object(''decision'', p_decision, ''ids'', to_jsonb(coalesce(changed, ''{}''))));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_set_approved(uuid, boolean)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('where id = p_signup;
' in d) = 0 then   -- from "where" on: the line is indented on staging and not on production
    raise exception 'admin_log_store: public.admin_set_approved is not as expected';
  else execute replace(d,
      'where id = p_signup;
',
      'where id = p_signup;
  if found then perform private.admin_log(''admin_set_approved'', ''changed'', ''join_requests'', ''signup'', p_signup::text, jsonb_build_object(''decision'', case when p_approved then ''approve'' else ''undo'' end)); end if;
');
  end if;
end $log$;

-- Directory requests, blocked addresses, private events.

do $log$
declare d text := pg_get_functiondef('public.admin_request_flags()'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_request_flags'', ''{}''::jsonb);' in d) = 0 then
    raise exception 'admin_log_store: public.admin_request_flags is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_request_flags'', ''{}''::jsonb);',
      'perform private.admin_log(''admin_request_flags'', ''opened'', ''directory_requests'', ''member'', null, ''{}''::jsonb);');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_email_blocks()'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_email_blocks'', ''{}''::jsonb);' in d) = 0 then
    raise exception 'admin_log_store: public.admin_email_blocks is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_email_blocks'', ''{}''::jsonb);',
      'perform private.admin_log(''admin_email_blocks'', ''opened'', ''blocked_addresses'', ''address'', null, ''{}''::jsonb);');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_email_blocks_page(text, text, text, text, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_email_blocks_page'', jsonb_build_object(''status'', p_status, ''q'', p_q is not null));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_email_blocks_page is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_email_blocks_page'', jsonb_build_object(''status'', p_status, ''q'', p_q is not null));',
      'perform private.admin_log(''admin_email_blocks_page'', ''opened'', ''blocked_addresses'', ''address'', null, jsonb_build_object(''status'', p_status, ''q'', p_q is not null));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('private.admin_email_block_clear_inner(text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('where md5(email) = p_key and cleared_at is null;
' in d) = 0 then
    raise exception 'admin_log_store: private.admin_email_block_clear_inner is not as expected';
  else execute replace(d,
      'where md5(email) = p_key and cleared_at is null;
',
      'where md5(email) = p_key and cleared_at is null;
  if found then perform private.admin_log(''admin_email_block_clear'', ''changed'', ''blocked_addresses'', ''address'', p_key, ''{}''::jsonb); end if;
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_hidden_events()'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position(' STABLE SECURITY DEFINER' in d) = 0
    or position('if not (private.is_admin() and private.is_backoffice((select auth.uid()))) then raise exception ''not allowed''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_hidden_events is not as expected';
  else execute replace(replace(d,
      ' STABLE SECURITY DEFINER',
      ' SECURITY DEFINER'),
      'if not (private.is_admin() and private.is_backoffice((select auth.uid()))) then raise exception ''not allowed''; end if;
',
      'if not (private.is_admin() and private.is_backoffice((select auth.uid()))) then raise exception ''not allowed''; end if;
  perform private.admin_log(''admin_hidden_events'', ''opened'', ''private_events'', ''event'', null, ''{}''::jsonb);
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_event_open(uuid)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('  insert into private.admin_audit (actor, action, args)
  values ((select auth.uid()), ''event_open'', jsonb_build_object(''event'', p_event)) returning at into opened;' in d) = 0 then
    raise exception 'admin_log_store: public.admin_event_open is not as expected';
  else execute replace(d,
      '  insert into private.admin_audit (actor, action, args)
  values ((select auth.uid()), ''event_open'', jsonb_build_object(''event'', p_event)) returning at into opened;',
      '  opened := private.admin_log(''event_open'', ''opened'', ''private_events'', ''event'', p_event::text, jsonb_build_object(''event'', p_event));');
  end if;
end $log$;

-- Member roles, plans, a member's photo, a business's handle.

do $log$
declare d text := pg_get_functiondef('public.admin_member_roles(text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_member_roles'', ''{}''::jsonb);' in d) = 0 then
    raise exception 'admin_log_store: public.admin_member_roles is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_member_roles'', ''{}''::jsonb);',
      'perform private.admin_log(''admin_member_roles'', ''opened'', ''member_roles'', ''member'', null, ''{}''::jsonb);');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('private.admin_set_role_inner(uuid, text, boolean)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('''grant'', auth.uid()); end if;' in d) = 0
    or position('''revoke'', auth.uid()); end if;' in d) = 0 then
    raise exception 'admin_log_store: private.admin_set_role_inner is not as expected';
  else execute replace(replace(d,
      '''grant'', auth.uid()); end if;',
      '''grant'', auth.uid()); perform private.admin_log(''admin_set_role'', ''changed'', ''member_roles'', ''member'', p_profile::text, jsonb_build_object(''role'', p_role, ''on'', true)); end if;'),
      '''revoke'', auth.uid()); end if;',
      '''revoke'', auth.uid()); perform private.admin_log(''admin_set_role'', ''changed'', ''member_roles'', ''member'', p_profile::text, jsonb_build_object(''role'', p_role, ''on'', false)); end if;');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_plans(uuid[])'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_plans'', ''{}''::jsonb);' in d) = 0 then
    raise exception 'admin_log_store: public.admin_plans is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_plans'', ''{}''::jsonb);',
      'perform private.admin_log(''admin_plans'', ''opened'', ''member_roles'', ''member'', case when cardinality(p_profiles) = 1 then p_profiles[1]::text end, ''{}''::jsonb);');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_plan_set(uuid, text, timestamptz)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_plan_set'',' in d) = 0 then
    raise exception 'admin_log_store: public.admin_plan_set is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_plan_set'',',
      'perform private.admin_log(''admin_plan_set'', ''changed'', ''member_roles'', ''member'', p_profile::text,');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_plan_extra_set(uuid, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_plan_extra_set'',' in d) = 0 then
    raise exception 'admin_log_store: public.admin_plan_extra_set is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_plan_extra_set'',',
      'perform private.admin_log(''admin_plan_extra_set'', ''changed'', ''member_roles'', ''member'', p_profile::text,');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_plan_limit_set(text, text, integer, boolean, text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_plan_limit_set'',' in d) = 0
    or position('jsonb_build_object(''n'', old.n, ''yes''' in d) = 0
    or position('''to'', new_values));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_plan_limit_set is not as expected';
  else execute replace(replace(replace(d,
      'perform private.admin_audit_add(''admin_plan_limit_set'',',
      'perform private.admin_log(''admin_plan_limit_set'', ''changed'', ''plan_limits'', ''plan_limit'', null,'),
      'jsonb_build_object(''n'', old.n, ''yes''',
      'jsonb_build_object(''n'', private.admin_log_count(old.n, 9999), ''yes'''),
      '''to'', new_values));',
      '''to'', new_values || jsonb_build_object(''n'', private.admin_log_count(p_n, 9999))));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_clear_photo(uuid)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('where id = p_profile;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_clear_photo is not as expected';
  else execute replace(d,
      'where id = p_profile;
',
      'where id = p_profile;
  if found then perform private.admin_log(''admin_clear_photo'', ''changed'', ''member'', ''member'', p_profile::text, ''{}''::jsonb); end if;
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_rename_business(uuid, text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('using errcode = ''P0002''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_rename_business is not as expected';
  else execute replace(d,
      'using errcode = ''P0002''; end if;
',
      'using errcode = ''P0002''; end if;
  perform private.admin_log(''admin_rename_business'', ''changed'', ''business'', ''business'', p_business::text, ''{}''::jsonb);
');
  end if;
end $log$;

-- Support.

do $log$
declare d text := pg_get_functiondef('public.admin_feedback(text, text, uuid)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_feedback'', jsonb_build_object(''status'', p_status, ''source'', p_source, ''tag'', p_tag));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_feedback is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_feedback'', jsonb_build_object(''status'', p_status, ''source'', p_source, ''tag'', p_tag));',
      'perform private.admin_log(''admin_feedback'', ''opened'', ''support'', ''message'', null, jsonb_build_object(''status'', private.admin_log_one_of(p_status, ''open'', ''planned'', ''done'', ''all''), ''source'', private.admin_log_one_of(p_source, ''app'', ''email''), ''tag'', p_tag));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_feedback_page(text, text, uuid, text, text, text, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_feedback_page'', jsonb_build_object(''status'', p_status, ''source'', p_source, ''tag'', p_tag, ''q'', p_q is not null));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_feedback_page is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_feedback_page'', jsonb_build_object(''status'', p_status, ''source'', p_source, ''tag'', p_tag, ''q'', p_q is not null));',
      'perform private.admin_log(''admin_feedback_page'', ''opened'', ''support'', ''message'', null, jsonb_build_object(''status'', p_status, ''source'', private.admin_log_one_of(p_source, ''app'', ''email''), ''tag'', p_tag, ''q'', p_q is not null));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_feedback_set(uuid, text, boolean, boolean)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('  where id = p_id;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_feedback_set is not as expected';
  else execute replace(d,
      '  where id = p_id;
',
      '  where id = p_id;
  if found then perform private.admin_log(''admin_feedback_set'', ''changed'', ''support'', ''message'', p_id::text, jsonb_build_object(''status'', p_status, ''read'', p_read, ''replied'', p_replied)); end if;
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_feedback_tag(uuid, text, text, boolean)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('tag_id = tid; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_feedback_tag is not as expected';
  else execute replace(d,
      'tag_id = tid; end if;
',
      'tag_id = tid; end if;
  if found then perform private.admin_log(''admin_feedback_tag'', ''changed'', ''support'', ''message'', p_id::text, jsonb_build_object(''tag'', tid, ''on'', coalesce(p_on, false))); end if;
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_feedback_tag_edit(uuid, uuid, text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('set kind = p_kind where id = p_tag;
  end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_feedback_tag_edit is not as expected';
  else execute replace(d,
      'set kind = p_kind where id = p_tag;
  end if;
',
      'set kind = p_kind where id = p_tag;
  end if;
  if found then perform private.admin_log(''admin_feedback_tag_edit'', ''changed'', ''support'', ''tag'', p_tag::text, jsonb_build_object(''into'', p_merge_into, ''kind'', private.admin_log_one_of(p_kind, ''feature'', ''subject''))); end if;
');
  end if;
end $log$;

-- News wire: what is read. What is decided there stays in public.wire_audit, written in the same call as before.

do $log$
declare d text := pg_get_functiondef('public.admin_wire_pen(text, timestamptz)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_wire_pen'', jsonb_build_object(''tab'', p_tab));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_pen is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_wire_pen'', jsonb_build_object(''tab'', p_tab));',
      'perform private.admin_log(''admin_wire_pen'', ''opened'', ''wires_in'', ''wire_email'', null, jsonb_build_object(''tab'', p_tab));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_pen_page(text, text, text, text, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_wire_pen_page'', jsonb_build_object(''tab'', p_tab, ''q'', p_q is not null));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_pen_page is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_wire_pen_page'', jsonb_build_object(''tab'', p_tab, ''q'', p_q is not null));',
      'perform private.admin_log(''admin_wire_pen_page'', ''opened'', ''wires_in'', ''wire_email'', null, jsonb_build_object(''tab'', p_tab, ''q'', p_q is not null));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_item(uuid)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_wire_item'', jsonb_build_object(''id'', p_id));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_item is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_wire_item'', jsonb_build_object(''id'', p_id));',
      'perform private.admin_log(''admin_wire_item'', ''opened'', ''wires_in'', ''wire_email'', p_id::text, jsonb_build_object(''id'', p_id));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_raw_path(uuid)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_wire_raw_path'', jsonb_build_object(''id'', p_id));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_raw_path is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_wire_raw_path'', jsonb_build_object(''id'', p_id));',
      'perform private.admin_log(''admin_wire_raw_path'', ''opened'', ''wires_in'', ''wire_email'', p_id::text, jsonb_build_object(''id'', p_id));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_business_suggest(uuid, text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position(' STABLE SECURITY DEFINER' in d) = 0
    or position('if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_business_suggest is not as expected';
  else execute replace(replace(d,
      ' STABLE SECURITY DEFINER',
      ' SECURITY DEFINER'),
      'if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
',
      'if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
  perform private.admin_log(''admin_wire_business_suggest'', ''opened'', ''wires_in'', ''business'', null, jsonb_build_object(''sender'', p_sender, ''q'', q is not null));
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_claims(text, timestamptz)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_wire_claims'', jsonb_build_object(''status'', p_status));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_claims is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_wire_claims'', jsonb_build_object(''status'', p_status));',
      'perform private.admin_log(''admin_wire_claims'', ''opened'', ''claims'', ''claim'', null, jsonb_build_object(''status'', private.admin_log_one_of(p_status, ''needs_admin'', ''waiting'', ''approved'', ''turned_down'', ''withdrawn'', ''all'')));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_claims_page(text, text, text, text, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_wire_claims_page'', jsonb_build_object(''status'', p_status, ''q'', p_q is not null));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_claims_page is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_wire_claims_page'', jsonb_build_object(''status'', p_status, ''q'', p_q is not null));',
      'perform private.admin_log(''admin_wire_claims_page'', ''opened'', ''claims'', ''claim'', null, jsonb_build_object(''status'', p_status, ''q'', p_q is not null));');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_cover(text, text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position(' STABLE SECURITY DEFINER' in d) = 0
    or position('if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_cover is not as expected';
  else execute replace(replace(d,
      ' STABLE SECURITY DEFINER',
      ' SECURITY DEFINER'),
      'if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
',
      'if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
  perform private.admin_log(''admin_wire_cover'', ''opened'', ''cover'', ''wire'', null, jsonb_build_object(''q'', q is not null));
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_wire_covers_past(date)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position(' STABLE SECURITY DEFINER' in d) = 0
    or position('if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_wire_covers_past is not as expected';
  else execute replace(replace(d,
      ' STABLE SECURITY DEFINER',
      ' SECURITY DEFINER'),
      'if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
',
      'if not private.admin_can(''wire'') then raise exception ''admins only''; end if;
  perform private.admin_log(''admin_wire_covers_past'', ''opened'', ''cover'', ''wire'', null, jsonb_build_object(''before'', p_before));
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_taste_makers(integer, text, text, text, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''admin_taste_makers'', jsonb_build_object(''days'', p_days, ''filter'', p_filter));' in d) = 0 then
    raise exception 'admin_log_store: public.admin_taste_makers is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''admin_taste_makers'', jsonb_build_object(''days'', p_days, ''filter'', p_filter));',
      'perform private.admin_log(''admin_taste_makers'', ''opened'', ''taste_makers'', ''member'', null, jsonb_build_object(''days'', private.admin_log_count(p_days, 365), ''filter'', private.admin_log_one_of(p_filter, ''untagged'', ''taste_makers'', ''all'')));');
  end if;
end $log$;

-- A business's wire pages: a line when the caller isn't on its team, none for the team.

do $log$
declare d text := pg_get_functiondef('public.wire_sender_stats(uuid, timestamptz, timestamptz, text, text, integer, integer, jsonb)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position(' STABLE SECURITY DEFINER' in d) = 0
    or position('if not (private.wire_biz_member(p_business) or private.admin_can(''wire'')) then raise exception ''team only''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.wire_sender_stats is not as expected';
  else execute replace(replace(d,
      ' STABLE SECURITY DEFINER',
      ' SECURITY DEFINER'),
      'if not (private.wire_biz_member(p_business) or private.admin_can(''wire'')) then raise exception ''team only''; end if;
',
      'if not (private.wire_biz_member(p_business) or private.admin_can(''wire'')) then raise exception ''team only''; end if;
  if not private.wire_biz_member(p_business) then perform private.admin_log(''wire_sender_stats'', ''opened'', ''business_wires'', ''business'', p_business::text, ''{}''::jsonb); end if;
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.wire_promo_stats(uuid)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position(' STABLE SECURITY DEFINER' in d) = 0
    or position('if p.id is null or p.business_id is null or not (private.wire_biz_member(p.business_id) or private.admin_can(''wire'')) then raise exception ''team only''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.wire_promo_stats is not as expected';
  else execute replace(replace(d,
      ' STABLE SECURITY DEFINER',
      ' SECURITY DEFINER'),
      'if p.id is null or p.business_id is null or not (private.wire_biz_member(p.business_id) or private.admin_can(''wire'')) then raise exception ''team only''; end if;
',
      'if p.id is null or p.business_id is null or not (private.wire_biz_member(p.business_id) or private.admin_can(''wire'')) then raise exception ''team only''; end if;
  if not private.wire_biz_member(p.business_id) then perform private.admin_log(''wire_promo_stats'', ''opened'', ''business_wires'', ''wire'', p_promo::text, jsonb_build_object(''business'', p.business_id)); end if;
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.wire_promo_people(uuid, text, integer, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''wire_promo_people'', jsonb_build_object(''promo'', p_promo, ''kind'', p_kind));' in d) = 0 then
    raise exception 'admin_log_store: public.wire_promo_people is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''wire_promo_people'', jsonb_build_object(''promo'', p_promo, ''kind'', p_kind));',
      'if not private.wire_biz_member((select w.business_id from public.wire_promos w where w.id = p_promo)) then
    perform private.admin_log(''wire_promo_people'', ''opened'', ''business_wires'', ''wire'', p_promo::text, jsonb_build_object(''promo'', p_promo, ''kind'', private.admin_log_one_of(p_kind, ''into_it'', ''notes''))); end if;');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.wire_stats_export(uuid, text, timestamptz, timestamptz, uuid)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('perform private.admin_audit_add(''wire_stats_export'', jsonb_build_object(''business'', p_business, ''kind'', p_kind, ''promo'', p_promo));' in d) = 0 then
    raise exception 'admin_log_store: public.wire_stats_export is not as expected';
  else execute replace(d,
      'perform private.admin_audit_add(''wire_stats_export'', jsonb_build_object(''business'', p_business, ''kind'', p_kind, ''promo'', p_promo));',
      'if not private.wire_biz_member(p_business) then
    perform private.admin_log(''wire_stats_export'', ''downloaded'', ''business_wires'', ''business'', p_business::text, jsonb_build_object(''business'', p_business, ''kind'', p_kind, ''promo'', p_promo)); end if;');
  end if;
end $log$;

-- The log itself, and the Stats file (which reads the totals without a second line).

do $log$
declare d text := pg_get_functiondef('public.admin_audit(timestamptz, integer)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position(' STABLE SECURITY DEFINER' in d) = 0
    or position('if not private.admin_can(''audit'') then raise exception ''not allowed''; end if;
' in d) = 0 then
    raise exception 'admin_log_store: public.admin_audit is not as expected';
  else execute replace(replace(d,
      ' STABLE SECURITY DEFINER',
      ' SECURITY DEFINER'),
      'if not private.admin_can(''audit'') then raise exception ''not allowed''; end if;
',
      'if not private.admin_can(''audit'') then raise exception ''not allowed''; end if;
  perform private.admin_log(''admin_audit'', ''opened'', ''admin_log'', ''log_line'', null, ''{}''::jsonb);
');
  end if;
end $log$;

do $log$
declare d text := pg_get_functiondef('public.admin_stats_file(date, date, text)'::regprocedure);
begin
  if position('private.admin_log(' in d) > 0 then null;   -- changed already
  elsif position('s := public.admin_stats(p_from, p_to, p_city);' in d) = 0
    or position('insert into private.admin_audit (actor, action, args)
  values ((select auth.uid()), ''stats_download'',
' in d) = 0
    or position('''city'', nullif(btrim(coalesce(p_city, '''')), '''')' in d) = 0 then
    raise exception 'admin_log_store: public.admin_stats_file is not as expected';
  else execute replace(replace(replace(d,
      's := public.admin_stats(p_from, p_to, p_city);',
      's := private.admin_stats_inner(p_from, p_to, p_city);'),
      'insert into private.admin_audit (actor, action, args)
  values ((select auth.uid()), ''stats_download'',
',
      'perform private.admin_log(''stats_download'', ''downloaded'', ''stats'', ''stats'', null,
'),
      '''city'', nullif(btrim(coalesce(p_city, '''')), '''')',
      '''city'', case when btrim(coalesce(p_city, '''')) <> '''' then true end');
  end if;
end $log$;

-- Stats. What reads the totals moves behind, text and all, so the page writes one line and the file writes its own.
do $log$
begin
  if to_regprocedure('private.admin_stats_inner(date, date, text)') is null then
    alter function public.admin_stats(date, date, text) set schema private;
    alter function private.admin_stats(date, date, text) rename to admin_stats_inner;
  end if;
end $log$;
revoke all on function private.admin_stats_inner(date, date, text) from public, anon, authenticated, service_role;

create or replace function public.admin_stats(p_from date, p_to date, p_city text default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.admin_can('stats') then raise exception 'admins only'; end if;
  perform private.admin_log('admin_stats', 'opened', 'stats', 'stats', null,
    jsonb_build_object('from', p_from, 'to', p_to, 'city', case when btrim(coalesce(p_city, '')) <> '' then true end));
  return private.admin_stats_inner(p_from, p_to, p_city);
end $$;
revoke all on function public.admin_stats(date, date, text) from public, anon, service_role;
grant execute on function public.admin_stats(date, date, text) to authenticated;

-- 5. Thirteen months ----------------------------------------------------------------------------------------------
-- Whether a line in the wire's own record is an FS app owner's. By what was done, not by who is on the list of admins
-- today: an owner may be on a business's team too, and one who left is still who did it. A business's own publish and take
-- down say {"by": "business"}. A claim that passed its checks is approved by the app, with nobody named.
create or replace function private.wire_line_by_owner(p_action text, p_actor uuid, p_detail jsonb) returns boolean
language sql immutable security definer set search_path = '' as $$
  select coalesce(case
    when p_action in ('approve_once', 'approve_remember', 'reject', 'reject_block', 'attach_business', 'cover_set', 'claim_turned_down',
                      'auto_publish_on', 'auto_publish_off', 'weekly_on', 'weekly_off') then true
    when p_action in ('publish', 'take_down') then p_detail ->> 'by' is distinct from 'business'
    when p_action = 'claim_approved' then p_actor is not null end, false);
$$;
revoke all on function private.wire_line_by_owner(text, uuid, jsonb) from public, anon, authenticated, service_role;

-- The nightly job, once it is scheduled (the top of this file). Each run is on Jobs and emails, a failed one too.
create or replace function private.admin_log_prune() returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare began timestamptz := clock_timestamp(); lines int; wire int;
begin
  begin
    delete from private.admin_audit a where a.at < now() - interval '13 months';
    get diagnostics lines = row_count;
    delete from public.wire_audit w where w.at < now() - interval '13 months' and private.wire_line_by_owner(w.action, w.actor, w.detail);
    get diagnostics wire = row_count;
  exception when others then
    perform private.job_record('admin-log-prune', began, clock_timestamp(), 500, false, 'old lines not deleted: ' || private.email_error_clean(sqlerrm), null);
    return 0;
  end;
  perform private.job_record('admin-log-prune', began, clock_timestamp(), 200, false, null, jsonb_build_object('lines', lines, 'wire_lines', wire));
  return lines + wire;
end $$;
revoke all on function private.admin_log_prune() from public, anon, authenticated, service_role;
