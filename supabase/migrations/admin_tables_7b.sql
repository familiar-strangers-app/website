-- 7b PR 2: admin lists as tables (7 Dec 2026). Canvas row "Approvals as tables (7 Dec)"; brief section 7.
-- Join requests, Holding pen, Claims, Feedback and Blocked addresses move onto one shared table part in the app.
-- Sorting, filtering, search and paging happen here, so each list gets a *_page function taking status, search,
-- filters, sort, direction, limit and offset, returning { counts, total, rows }. Each one checks admin (and so the
-- two-factor code) through private.is_admin() / admin_can(), and writes the admin audit log, like PR 1's readers.
-- Join requests also gain a Declined state and who decided and when (done rows stay, with Undo where it's safe):
--   * approved = true stays the one thing the sign-up gate and the welcome email read;
--   * declined_at marks a decline (nothing is sent); decided_by / decided_at record the last decision.
--   * Undo puts a row back to Waiting: always for a decline, and for an approval only until they've joined.
-- HELD: a sign-up through a card link that brought 20 or more sign-ups in the 7 days up to it (the spam watch's
-- line). It's shown, not enforced, until the lockout in roadmap step 5.
-- The old readers (admin_signups, admin_email_blocks, admin_wire_pen, admin_wire_claims, admin_feedback) stay, so
-- an app still open on the old files keeps working; nothing new calls them.

-- ---------- 1. join requests: declined, and who decided ----------
alter table public.signups
  add column if not exists declined_at timestamptz,
  add column if not exists decided_by uuid references public.profiles(id) on delete set null,
  add column if not exists decided_at timestamptz;
create index if not exists signups_decided_by_idx on public.signups(decided_by);
create index if not exists signups_created_idx on public.signups(created_at);
-- no grants to anon or authenticated: only admin functions read or write these

-- A search pattern for ilike, with the wildcards in what was typed taken literally.
create or replace function private.admin_like(p_q text) returns text
language sql immutable set search_path = '' as $$
  select case when nullif(trim(coalesce(p_q, '')), '') is null then null
    else '%' || replace(replace(replace(trim(p_q), '\', '\\'), '%', '\%'), '_', '\_') || '%' end;
$$;
-- Sort direction, defaulting to newest/largest first.
create or replace function private.admin_desc(p_dir text) returns boolean
language sql immutable set search_path = '' as $$ select coalesce(lower(p_dir), 'desc') <> 'asc'; $$;
revoke all on function private.admin_like(text), private.admin_desc(text) from public, anon, authenticated;

create or replace function private.signup_status(s public.signups) returns text
language sql stable set search_path = '' as $$
  select case when s.approved then 'approved' when s.declined_at is not null then 'declined' else 'waiting' end;
$$;
revoke all on function private.signup_status(public.signups) from public, anon, authenticated;

-- One page of join requests. p_status: waiting | approved | declined | all. p_via: website | card | share | event |
-- invite_link | news_wire. p_sort: created_at | name | email | city | came_via | status.
create or replace function public.admin_signups_page(p_status text default 'waiting', p_q text default null,
  p_via text default null, p_city text default null, p_sort text default 'created_at', p_dir text default 'desc',
  p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  r jsonb;
begin
  if not private.admin_can('signups') then raise exception 'admins only'; end if;
  if coalesce(p_status, 'waiting') not in ('waiting', 'approved', 'declined', 'all') then raise exception 'bad status'; end if;
  if coalesce(p_sort, 'created_at') not in ('created_at', 'name', 'email', 'city', 'came_via', 'status') then raise exception 'bad sort'; end if;
  with base as (
    select s.*, private.signup_status(s) as st, p.id as pid, p.handle as phandle
    from public.signups s
    left join auth.users u on lower(u.email) = lower(s.email)
    left join public.profiles p on p.id = u.id),
  filt as (
    select b.*,
      case coalesce(p_sort, 'created_at')
        when 'name' then lower(concat_ws(' ', b.first_name, b.last_name))
        when 'email' then lower(b.email)
        when 'city' then lower(coalesce(b.city, ''))
        when 'came_via' then coalesce(b.came_via, 'website')
        when 'status' then b.st
        else to_char(b.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from base b
    where (p_via is null or coalesce(b.came_via, 'website') = p_via)
      and (p_city is null or b.city = p_city)
      and (pat is null or concat_ws(' ', b.first_name, b.last_name, b.email, b.work_email, b.company, b.city, b.roles) ilike pat)),
  pg as (
    select * from (select f.*, row_number() over (order by case when dsc then f.k end desc nulls last, case when not dsc then f.k end asc nulls last,
        f.created_at desc, f.id) as ord
      from filt f where coalesce(p_status, 'waiting') = 'all' or f.st = p_status) n
    where ord > greatest(coalesce(p_offset, 0), 0) and ord <= greatest(coalesce(p_offset, 0), 0) + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('waiting', count(*) filter (where st = 'waiting'), 'approved', count(*) filter (where st = 'approved'),
                 'declined', count(*) filter (where st = 'declined'), 'all', count(*)) from filt),
    'total', (select count(*) from filt where coalesce(p_status, 'waiting') = 'all' or st = p_status),
    'vias', coalesce((select jsonb_agg(distinct coalesce(came_via, 'website')) from base), '[]'::jsonb),
    'cities', coalesce((select jsonb_agg(c order by c) from (select distinct city c from base where nullif(city, '') is not null) x), '[]'::jsonb),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'created_at', x.created_at, 'first_name', x.first_name, 'last_name', x.last_name, 'email', x.email,
        'work_email', x.work_email, 'company', x.company, 'city', x.city, 'roles', x.roles, 'linkedin', x.linkedin,
        'heard_about', coalesce(x.heard_about, x.invited_by), 'host_interest', x.host_interest, 'share_interest', x.share_interest,
        'topics', x.topics, 'status', x.st, 'approved', x.approved, 'declined_at', x.declined_at, 'decided_at', x.decided_at,
        'decided_by', case when x.decided_by is not null then private.person_name(x.decided_by) end,
        'has_card', x.pid is not null, 'handle', x.phandle, 'welcome_sent_at', x.welcome_sent_at,
        'came_via', coalesce(x.came_via, 'website'),
        'brought_by', case when x.brought_by is not null then (select jsonb_build_object('name', private.person_name(p.id), 'handle', p.handle)
                            from public.profiles p where p.id = x.brought_by) end,
        'event', case when x.event_id is not null then (select jsonb_build_object('id', e.id, 'title', e.title) from public.events e where e.id = x.event_id) end,
        'card_week', case when x.card_id is not null then (select count(*) from public.signups o where o.card_id = x.card_id
                            and o.created_at > x.created_at - interval '7 days' and o.created_at <= x.created_at) end,
        'held', x.card_id is not null and (select count(*) from public.signups o where o.card_id = x.card_id
                            and o.created_at > x.created_at - interval '7 days' and o.created_at <= x.created_at) >= 20)
      order by x.ord) from pg x), '[]'::jsonb)) into r;
  perform private.admin_audit_add('admin_signups_page', jsonb_build_object('status', p_status, 'q', p_q is not null, 'offset', p_offset));
  return r;
end $$;

-- Approve, decline or undo one or more join requests. Returns the ids that changed, so the app sends the welcome
-- email for each approval. Undo of an approval is refused once they've joined (has a profile).
create or replace function public.admin_signup_decide(p_ids uuid[], p_decision text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare changed uuid[];
begin
  if not private.admin_can('signups') then raise exception 'admins only'; end if;
  if p_decision not in ('approve', 'decline', 'undo') then raise exception 'bad decision'; end if;
  if coalesce(array_length(p_ids, 1), 0) = 0 then return '[]'::jsonb; end if;
  if coalesce(array_length(p_ids, 1), 0) > 200 then raise exception 'too many at once'; end if;
  if p_decision = 'undo' and exists (select 1 from public.signups s join auth.users u on lower(u.email) = lower(s.email)
       join public.profiles p on p.id = u.id where s.id = any(p_ids) and s.approved) then
    raise exception 'already joined';
  end if;
  with u as (
    update public.signups s set
      approved = (p_decision = 'approve'),
      declined_at = case when p_decision = 'decline' then now() end,
      decided_by = case when p_decision = 'undo' then null else (select auth.uid()) end,
      decided_at = case when p_decision = 'undo' then null else now() end
    where s.id = any(p_ids)
      and private.signup_status(s) <> case p_decision when 'approve' then 'approved' when 'decline' then 'declined' else 'waiting' end
    returning s.id)
  select array_agg(id) into changed from u;
  perform private.admin_audit_add('admin_signup_decide', jsonb_build_object('decision', p_decision, 'ids', to_jsonb(coalesce(changed, '{}'))));
  return to_jsonb(coalesce(changed, '{}'));
end $$;

-- The old single approve/unapprove now records who decided too (an app still open on old files uses it).
create or replace function public.admin_set_approved(p_signup uuid, p_approved boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.admin_can('signups') then raise exception 'not allowed'; end if;
  update public.signups set approved = p_approved, declined_at = null,
    decided_by = case when p_approved then (select auth.uid()) end, decided_at = case when p_approved then now() end
  where id = p_signup;
end $$;

-- ---------- 2. blocked addresses ----------
-- p_status: blocked | cleared | all. p_sort: created_at | reason | cleared_at. Addresses come back partly hidden;
-- search matches the full address, so an admin can find one they were told about.
create or replace function public.admin_email_blocks_page(p_status text default 'blocked', p_q text default null,
  p_sort text default 'created_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  r jsonb;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if coalesce(p_status, 'blocked') not in ('blocked', 'cleared', 'all') then raise exception 'bad status'; end if;
  if coalesce(p_sort, 'created_at') not in ('created_at', 'reason', 'cleared_at') then raise exception 'bad sort'; end if;
  with filt as (
    select b.*, case when b.cleared_at is null then 'blocked' else 'cleared' end as st,
      case coalesce(p_sort, 'created_at') when 'reason' then b.reason
        when 'cleared_at' then to_char(b.cleared_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US')
        else to_char(b.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from public.email_blocks b where pat is null or b.email ilike pat),
  pg as (
    select * from (select filt.*, row_number() over (order by case when dsc then k end desc nulls last, case when not dsc then k end asc nulls last, created_at desc, email) as ord
      from filt where coalesce(p_status, 'blocked') = 'all' or st = p_status) n
    where ord > greatest(coalesce(p_offset, 0), 0) and ord <= greatest(coalesce(p_offset, 0), 0) + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('blocked', count(*) filter (where st = 'blocked'), 'cleared', count(*) filter (where st = 'cleared'), 'all', count(*)) from filt),
    'total', (select count(*) from filt where coalesce(p_status, 'blocked') = 'all' or st = p_status),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('key', md5(b.email), 'email', private.mask_email(b.email), 'reason', b.reason,
        'why', coalesce(b.detail->'bounce'->>'message', b.detail->>'message', b.detail->>'subType'), 'created_at', b.created_at,
        'status', b.st, 'cleared_at', b.cleared_at, 'cleared_by', case when b.cleared_by is not null then private.person_name(b.cleared_by) end,
        'muted', (select string_agg(case when h.sender_kind = 'business' then (select name from public.businesses where id = h.sender_id)
                                       else private.person_name(h.sender_id) end, ', ')
                  from public.hear_from h join auth.users u on u.id = h.profile_id
                  where lower(u.email) = b.email and h.source = 'complaint'))
      order by b.ord) from pg b), '[]'::jsonb)) into r;
  perform private.admin_audit_add('admin_email_blocks_page', jsonb_build_object('status', p_status, 'q', p_q is not null));
  return r;
end $$;

-- ---------- 3. holding pen ----------
-- The tabs become status chips: unknown | forward | failed_check | drafts | problems | ignored (counts come from
-- admin_wire_counts). p_sort: received_at | subject | sender.
create or replace function public.admin_wire_pen_page(p_tab text default 'unknown', p_q text default null,
  p_sort text default 'received_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  r jsonb;
begin
  if not private.admin_can('wire') then raise exception 'admins only'; end if;
  if p_tab not in ('unknown', 'forward', 'failed_check', 'drafts', 'problems', 'ignored') then raise exception 'bad tab'; end if;
  if coalesce(p_sort, 'received_at') not in ('received_at', 'subject', 'sender') then raise exception 'bad sort'; end if;
  with filt as (
    select w.*, s.address as s_address, s.display_name as s_name, s.status as s_status,
      case coalesce(p_sort, 'received_at') when 'subject' then lower(coalesce(w.parsed->>'title', w.subject, ''))
        when 'sender' then lower(coalesce(s.display_name, w.from_name, s.address, w.from_address, ''))
        else to_char(w.received_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from public.wire_inbound w left join public.wire_senders s on s.id = w.sender_id
    where case when p_tab = 'problems' then w.status = 'failed'
               when p_tab = 'ignored' then w.status = 'ignored'
               when p_tab = 'drafts' then exists (select 1 from public.wire_promos p where p.inbound_id = w.id and p.state = 'draft')
               else w.status = 'parsed' and w.pen_state = 'waiting' and w.pen = p_tab end
      and (pat is null or concat_ws(' ', w.subject, w.parsed->>'title', w.from_address, w.from_name, s.address, s.display_name) ilike pat)),
  pg as (
    select * from (select filt.*, row_number() over (order by case when dsc then k end desc nulls last, case when not dsc then k end asc nulls last, received_at desc, id) as ord
      from filt) n
    where ord > greatest(coalesce(p_offset, 0), 0) and ord <= greatest(coalesce(p_offset, 0), 0) + lim)
  select jsonb_build_object('total', (select count(*) from filt),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', w.id, 'received_at', w.received_at, 'subject', w.subject, 'from_address', w.from_address, 'from_name', w.from_name,
        'plus_tag', w.plus_tag, 'status', w.status, 'error', w.error, 'ignored_reason', w.ignored_reason, 'pen', w.pen, 'pen_state', w.pen_state,
        'title', coalesce(w.parsed->>'title', w.subject), 'summary', w.parsed->>'summary',
        'checks', private.wire_pills(w.checks), 'warnings', coalesce(w.parsed->'warnings', '[]'::jsonb),
        'sender_address', w.s_address, 'sender_name', w.s_name, 'sender_status', w.s_status, 'forward', w.forward,
        'forwarded_by', case when w.forwarded_by is not null then jsonb_build_object('id', w.forwarded_by, 'name', private.person_name(w.forwarded_by)) end,
        'images', (select count(*) from public.wire_images i where i.inbound_id = w.id and i.status = 'copied'),
        'duplicates', (select count(*) from public.wire_inbound d where d.id <> w.id and d.status = 'parsed'
           and ((w.text_hash is not null and d.text_hash = w.text_hash) or (w.message_id is not null and d.message_id = w.message_id))),
        'promo', (select jsonb_build_object('id', p.id, 'state', p.state,
                    'business', case when b.id is not null then jsonb_build_object('name', b.name, 'handle', b.handle) end)
                  from public.wire_promos p left join public.businesses b on b.id = p.business_id where p.inbound_id = w.id))
      order by w.ord) from pg w), '[]'::jsonb)) into r;
  perform private.admin_audit_add('admin_wire_pen_page', jsonb_build_object('tab', p_tab, 'q', p_q is not null));
  return r;
end $$;

-- ---------- 4. claims ----------
-- p_status: needs_admin | waiting | approved | turned_down | withdrawn | all. p_sort: created_at | business | status.
create or replace function public.admin_wire_claims_page(p_status text default 'needs_admin', p_q text default null,
  p_sort text default 'created_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  r jsonb;
begin
  if not private.admin_can('claims') then raise exception 'admins only'; end if;
  if coalesce(p_status, 'needs_admin') not in ('needs_admin', 'waiting', 'approved', 'turned_down', 'withdrawn', 'all') then raise exception 'bad status'; end if;
  if coalesce(p_sort, 'created_at') not in ('created_at', 'business', 'status') then raise exception 'bad sort'; end if;
  with filt as (
    select c.*, s.address s_address, s.display_name s_name, s.domain s_domain, b.name b_name, b.handle b_handle, b.links b_links, b.created_at b_created,
      case coalesce(p_sort, 'created_at') when 'business' then lower(b.name) when 'status' then c.status
        else to_char(c.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from public.wire_claims c join public.wire_senders s on s.id = c.sender_id join public.businesses b on b.id = c.business_id
    where pat is null or concat_ws(' ', b.name, b.handle, s.address, s.display_name, private.person_name(c.claimant)) ilike pat),
  pg as (
    select * from (select filt.*, row_number() over (order by case when dsc then k end desc nulls last, case when not dsc then k end asc nulls last, created_at desc, id) as ord
      from filt where coalesce(p_status, 'needs_admin') = 'all' or status = p_status) n
    where ord > greatest(coalesce(p_offset, 0), 0) and ord <= greatest(coalesce(p_offset, 0), 0) + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('needs_admin', count(*) filter (where status = 'needs_admin'), 'waiting', count(*) filter (where status = 'waiting'),
       'approved', count(*) filter (where status = 'approved'), 'turned_down', count(*) filter (where status = 'turned_down'),
       'withdrawn', count(*) filter (where status = 'withdrawn'), 'all', count(*)) from filt),
    'total', (select count(*) from filt where coalesce(p_status, 'needs_admin') = 'all' or status = p_status),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'status', c.status, 'method', c.method, 'created_at', c.created_at, 'note', c.note,
        'inbox_proven_by', c.inbox_proven_by, 'consent', c.consent,
        'consent_by', case when c.consent_by is not null then private.person_name(c.consent_by) end,
        'sender', jsonb_build_object('id', c.sender_id, 'address', c.s_address, 'name', c.s_name, 'domain', c.s_domain, 'free_mail', private.wire_free_mail(c.s_domain)),
        'domain_matches', private.wire_domain_matches(c.s_domain, c.business_id),
        'business', jsonb_build_object('id', c.business_id, 'name', c.b_name, 'handle', c.b_handle, 'links', c.b_links, 'created_at', c.b_created),
        'claimant', (select jsonb_build_object('id', p.id, 'name', private.person_name(p.id), 'handle', p.handle) from public.profiles p where p.id = c.claimant),
        'promos', (select count(*) from public.wire_promos q where q.sender_id = c.sender_id and q.business_id is null and q.state <> 'taken_down'),
        'decided_note', c.decided_note, 'decided_at', c.decided_at,
        'decided_by', case when c.decided_by is not null then private.person_name(c.decided_by) end)
      order by c.ord) from pg c), '[]'::jsonb)) into r;
  perform private.admin_audit_add('admin_wire_claims_page', jsonb_build_object('status', p_status, 'q', p_q is not null));
  return r;
end $$;

-- ---------- 5. feedback ----------
-- p_status: open | planned | done | all. p_source: app | email. p_sort: created_at | from | status | read.
create or replace function public.admin_feedback_page(p_status text default 'open', p_source text default null, p_tag uuid default null,
  p_q text default null, p_sort text default 'created_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  r jsonb;
begin
  if not private.admin_can('feedback') then raise exception 'admins only'; end if;
  if coalesce(p_status, 'open') not in ('open', 'planned', 'done', 'all') then raise exception 'bad status'; end if;
  if coalesce(p_sort, 'created_at') not in ('created_at', 'from', 'status', 'read') then raise exception 'bad sort'; end if;
  with filt as (
    select f.*, coalesce(u.email, f.from_email) as em, p.id pid, p.handle, p.first_name, p.last_name, p.roles, p.company, p.city, p.avatar_path,
      case coalesce(p_sort, 'created_at') when 'from' then lower(coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), f.from_email, ''))
        when 'status' then f.status when 'read' then case when f.read_at is null then '0' else '1' end
        else to_char(f.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from public.feedback f left join public.profiles p on p.id = f.profile_id left join auth.users u on u.id = f.profile_id
    where (p_source is null or f.source = p_source)
      and (p_tag is null or exists (select 1 from public.feedback_tag_links l where l.feedback_id = f.id and l.tag_id = p_tag))
      and (pat is null or concat_ws(' ', f.body, f.page, p.first_name, p.last_name, f.from_email) ilike pat)),
  pg as (
    select * from (select filt.*, row_number() over (order by case when dsc then k end desc nulls last, case when not dsc then k end asc nulls last, created_at desc, id) as ord
      from filt where coalesce(p_status, 'open') = 'all' or status = p_status) n
    where ord > greatest(coalesce(p_offset, 0), 0) and ord <= greatest(coalesce(p_offset, 0), 0) + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('open', count(*) filter (where status = 'open'), 'planned', count(*) filter (where status = 'planned'),
       'done', count(*) filter (where status = 'done'), 'all', count(*)) from filt),
    'total', (select count(*) from filt where coalesce(p_status, 'open') = 'all' or status = p_status),
    'unread', (select count(*) from public.feedback where read_at is null),
    'tags', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'kind', t.kind,
               'members', (select count(distinct coalesce(f.profile_id::text, f.from_email)) from public.feedback_tag_links l join public.feedback f on f.id = l.feedback_id where l.tag_id = t.id))
             order by t.kind, t.name) from public.feedback_tags t), '[]'::jsonb),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'body', f.body, 'page', f.page, 'locale', f.locale, 'source', f.source,
        'status', f.status, 'read_at', f.read_at, 'replied_at', f.replied_at, 'created_at', f.created_at, 'email', f.em,
        'member', case when f.pid is not null then jsonb_build_object('id', f.pid, 'handle', f.handle, 'first_name', f.first_name, 'last_name', f.last_name,
          'roles', f.roles, 'company', f.company, 'city', f.city, 'avatar_path', f.avatar_path) end,
        'tags', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'kind', t.kind) order by t.kind, t.name)
                  from public.feedback_tag_links l join public.feedback_tags t on t.id = l.tag_id where l.feedback_id = f.id), '[]'::jsonb))
      order by f.ord) from pg f), '[]'::jsonb)) into r;
  perform private.admin_audit_add('admin_feedback_page', jsonb_build_object('status', p_status, 'source', p_source, 'tag', p_tag, 'q', p_q is not null));
  return r;
end $$;

-- ---------- grants ----------
revoke all on function public.admin_signups_page(text, text, text, text, text, text, int, int), public.admin_signup_decide(uuid[], text),
  public.admin_email_blocks_page(text, text, text, text, int, int), public.admin_wire_pen_page(text, text, text, text, int, int),
  public.admin_wire_claims_page(text, text, text, text, int, int), public.admin_feedback_page(text, text, uuid, text, text, text, int, int)
  from public, anon;
grant execute on function public.admin_signups_page(text, text, text, text, text, text, int, int), public.admin_signup_decide(uuid[], text),
  public.admin_email_blocks_page(text, text, text, text, int, int), public.admin_wire_pen_page(text, text, text, text, int, int),
  public.admin_wire_claims_page(text, text, text, text, int, int), public.admin_feedback_page(text, text, uuid, text, text, text, int, int)
  to authenticated;
revoke all on function private.signup_status(public.signups) from public, anon, authenticated;
