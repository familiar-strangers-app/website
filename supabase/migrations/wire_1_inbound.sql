-- News wire, batch W1: getting email in (6 Dec 2026). The plan Tim approved: vault `App/News wire build plan.md`.
--
-- Promos sent to send-it-to@familiarstrangers.org (forwarded by Workspace) or straight to send-it-to@in.familiarstrangers.org
-- arrive at Resend, which calls the edge function `wire-inbound`. That only records the email's id here. Every minute
-- pg_cron calls `wire-process`, which takes waiting emails (wire_inbound_due), fetches each from Resend, keeps the
-- raw email in the private bucket `wire-raw`, checks the sender, turns the HTML into blocks and hands the result
-- back (wire_inbound_parsed). Pictures are copied one per call by `wire-images` into the public bucket `wire`,
-- re-encoded. Everything lands in the holding pen; in W1 nothing is published and nobody is emailed.
--
-- Tables: wire_senders (one row per sending address), wire_inbound (one row per email), wire_images (one row per
-- picture to copy). RLS on, no grants: only these functions reach them. The pipeline's functions are for the service
-- role; the holding pen's are admin only. Raw emails are deleted after 90 days (the row stays, without the file).

-- ---------- tables ----------
create table if not exists public.wire_senders (
  id uuid primary key default gen_random_uuid(),
  address text not null unique check (address = lower(address) and address like '%@%'),
  domain text not null,
  display_name text,
  business_id uuid references public.businesses(id) on delete set null,
  profile_id uuid references public.profiles(id) on delete set null,     -- a member sending as themselves
  status text not null default 'unknown' check (status in ('unknown', 'approved_once', 'remembered', 'blocked')),
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  sends integer not null default 0,
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  -- who brought this sender in: a member who forwarded their first promo, or Tim approving them
  brought_in_by uuid references public.profiles(id) on delete set null,
  brought_in_via text check (brought_in_via in ('sent', 'forward', 'admin', 'claim')),
  brought_in_at timestamptz,
  approval_email_at timestamptz,
  approval_email_id text
);
create index if not exists wire_senders_business_idx on public.wire_senders (business_id);
create index if not exists wire_senders_profile_idx on public.wire_senders (profile_id);
create index if not exists wire_senders_decided_by_idx on public.wire_senders (decided_by);
create index if not exists wire_senders_brought_in_by_idx on public.wire_senders (brought_in_by);
create index if not exists wire_senders_domain_idx on public.wire_senders (domain);

create table if not exists public.wire_inbound (
  id uuid primary key default gen_random_uuid(),
  resend_id text not null unique,
  received_at timestamptz not null default now(),
  to_addresses text[] not null default '{}',
  plus_tag text,                      -- send-it-to+<tag>@…: picks an audience from W2 on
  from_address text,
  from_name text,
  subject text,
  message_id text,
  -- processing
  status text not null default 'queued' check (status in ('queued', 'working', 'parsed', 'failed', 'ignored')),
  tries integer not null default 0,
  claimed_at timestamptz,
  error text,
  ignored_reason text,
  -- what the pipeline found
  checks jsonb,                       -- {result, how, spf, dkim, dmarc, via_forward}
  check_result text check (check_result in ('pass', 'fail', 'unknown')),
  forwarded_by uuid references public.profiles(id) on delete set null,   -- the member who forwarded it
  forward jsonb,                      -- {from_name, from_address, subject, note}
  sender_id uuid references public.wire_senders(id) on delete set null,  -- the promo's real sender (the original one, for a forward)
  parsed jsonb,                       -- {title, summary, blocks, links, look, warnings}
  text_hash text,
  raw_path text,
  raw_bytes integer,
  delete_raw_after timestamptz not null default now() + interval '90 days',
  raw_deleted_at timestamptz,
  -- the holding pen
  pen text check (pen in ('unknown', 'forward', 'failed_check')),
  pen_state text not null default 'waiting' check (pen_state in ('waiting', 'approved', 'rejected')),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz
);
create index if not exists wire_inbound_due_idx on public.wire_inbound (received_at) where status in ('queued', 'working');
create index if not exists wire_inbound_pen_idx on public.wire_inbound (pen, received_at desc) where status = 'parsed' and pen_state = 'waiting';
create index if not exists wire_inbound_raw_idx on public.wire_inbound (delete_raw_after) where raw_path is not null;
create index if not exists wire_inbound_sender_idx on public.wire_inbound (sender_id, received_at desc);
create index if not exists wire_inbound_forwarded_by_idx on public.wire_inbound (forwarded_by);
create index if not exists wire_inbound_decided_by_idx on public.wire_inbound (decided_by);
create index if not exists wire_inbound_hash_idx on public.wire_inbound (text_hash);
create index if not exists wire_inbound_message_idx on public.wire_inbound (message_id);

create table if not exists public.wire_images (
  id uuid primary key default gen_random_uuid(),
  inbound_id uuid not null references public.wire_inbound(id) on delete cascade,
  position integer not null,
  source text not null,               -- the picture's address, or tmp:<path in wire-raw> for one sent inside the email
  status text not null default 'queued' check (status in ('queued', 'working', 'copied', 'pixel', 'failed')),
  tries integer not null default 0,
  claimed_at timestamptz,
  path text,                          -- in the public bucket `wire`, under a random name
  width integer, height integer, bytes integer, sha256 text,
  error text,
  unique (inbound_id, position)
);
create index if not exists wire_images_due_idx on public.wire_images (inbound_id) where status in ('queued', 'working');

alter table public.wire_senders enable row level security;
alter table public.wire_inbound enable row level security;
alter table public.wire_images enable row level security;
revoke all on public.wire_senders, public.wire_inbound, public.wire_images from anon, authenticated;

-- ---------- buckets ----------
-- wire-raw: private, no policies, so only the service role (the pipeline) can read or write it.
-- wire: public pictures under random names; written only by the pipeline.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('wire-raw', 'wire-raw', false, 31457280, null),
       ('wire', 'wire', true, 10485760, array['image/webp'])
on conflict (id) do nothing;

-- ---------- the pipeline (service role only) ----------
-- From the webhook: remember the email's id; the rest comes when it's processed. Safe to call twice.
create or replace function public.wire_inbound_record(p_resend_id text, p_to text[], p_from text, p_subject text, p_message_id text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; tag text;
begin
  if coalesce(p_resend_id, '') = '' then raise exception 'no id'; end if;
  select substring(lower(t) from '^[^+@]+\+([^@]+)@') into tag from unnest(coalesce(p_to, '{}')) t where t like '%+%@%' limit 1;
  insert into public.wire_inbound (resend_id, to_addresses, plus_tag, from_address, subject, message_id)
  values (p_resend_id, coalesce(p_to, '{}'), left(tag, 80), lower(left(p_from, 320)), left(p_subject, 500), left(p_message_id, 500))
  on conflict (resend_id) do nothing
  returning id into v_id;
  return coalesce(v_id, (select id from public.wire_inbound where resend_id = p_resend_id));
end $$;

-- Takes up to lim waiting emails (or ones stuck for 10 minutes) so two runs never work on the same one.
create or replace function public.wire_inbound_due(lim integer default 5)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare out jsonb;
begin
  with picked as (
    select id from public.wire_inbound
    where (status = 'queued' or (status = 'working' and claimed_at < now() - interval '10 minutes')) and tries < 5
    order by received_at
    limit least(greatest(coalesce(lim, 5), 1), 20)
    for update skip locked
  ), upd as (
    update public.wire_inbound w set status = 'working', claimed_at = now(), tries = tries + 1
    from picked where w.id = picked.id
    returning w.id, w.resend_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'resend_id', resend_id)), '[]'::jsonb) into out from upd;
  -- after 5 tries it stops
  update public.wire_inbound set status = 'failed', error = coalesce(error, 'gave up after 5 tries')
  where status in ('queued', 'working') and tries >= 5 and claimed_at < now() - interval '10 minutes';
  return out;
end $$;

-- An email couldn't be processed this time: back in the queue (or failed for good).
create or replace function public.wire_inbound_retry(p_id uuid, p_error text, p_final boolean default false)
returns void language sql security definer set search_path = '' as $$
  update public.wire_inbound set status = case when p_final or tries >= 5 then 'failed' else 'queued' end, error = left(p_error, 1000), claimed_at = null
  where id = p_id and status = 'working';
$$;

-- The pipeline's result for one email. Decides the real sender, who brought them in, and which tab of the
-- holding pen it waits in. p carries: from_address, from_name, subject, message_id, to, raw_path, raw_bytes,
-- checks, ignored (reason or null), forward (or null), parsed, text_hash, images (list of sources).
create or replace function public.wire_inbound_parsed(p_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  w public.wire_inbound;
  v_from text := lower(trim(p->>'from_address'));
  v_real text; v_real_name text; v_member uuid; v_sender public.wire_senders; v_pen text; v_recent integer;
  v_fwd jsonb := nullif(p->'forward', 'null'::jsonb);
  v_check text := coalesce(p->'checks'->>'result', 'unknown');
  img text; k integer := 0;
begin
  select * into w from public.wire_inbound where id = p_id for update;
  if w.id is null or w.status <> 'working' then return jsonb_build_object('skipped', true); end if;

  update public.wire_inbound set
    from_address = v_from, from_name = left(p->>'from_name', 200), subject = left(p->>'subject', 500), message_id = left(p->>'message_id', 500),
    to_addresses = coalesce((select array_agg(left(lower(x), 320)) from jsonb_array_elements_text(p->'to') x), to_addresses),
    raw_path = p->>'raw_path', raw_bytes = (p->>'raw_bytes')::integer, checks = p->'checks', check_result = v_check
  where id = p_id;

  -- robots (out-of-office, bounces) are kept for the record but never shown
  if coalesce(p->>'ignored', '') <> '' then
    update public.wire_inbound set status = 'ignored', ignored_reason = left(p->>'ignored', 100), claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'ignored');
  end if;

  -- Is the From address a member's (their sign-in or a work email)? Then a forward is theirs to be credited for.
  select u.id into v_member from auth.users u where lower(u.email) = v_from limit 1;
  if v_member is null then select we.profile_id into v_member from public.work_emails we where lower(we.email) = v_from limit 1; end if;

  -- The real sender: for a forward, the original sender named in the forward; otherwise the From address.
  if v_fwd is not null and coalesce(v_fwd->>'from_address', '') like '%@%' then
    v_real := lower(v_fwd->>'from_address'); v_real_name := v_fwd->>'from_name';
  else
    v_fwd := null; v_real := v_from; v_real_name := p->>'from_name';
  end if;
  if coalesce(v_real, '') not like '%@%' then
    update public.wire_inbound set status = 'failed', error = 'no sender address', claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'failed');
  end if;

  insert into public.wire_senders as s (address, domain, display_name, sends, brought_in_by, brought_in_via, brought_in_at, profile_id)
  values (v_real, split_part(v_real, '@', 2), nullif(left(v_real_name, 200), ''), 0,
          case when v_fwd is not null then v_member end, case when v_fwd is not null then 'forward' else 'sent' end, now(),
          case when v_fwd is null then v_member end)
  on conflict (address) do update set last_seen_at = now(), display_name = coalesce(s.display_name, excluded.display_name)
  returning * into v_sender;

  -- blocked senders, and floods (more than 50 from one sender in a day), go no further
  if v_sender.status = 'blocked' then
    update public.wire_inbound set status = 'ignored', ignored_reason = 'blocked sender', sender_id = v_sender.id, claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'ignored');
  end if;
  select count(*) into v_recent from public.wire_inbound where sender_id = v_sender.id and received_at > now() - interval '1 day' and status <> 'ignored';
  if v_recent >= 50 then
    update public.wire_inbound set status = 'ignored', ignored_reason = 'too many in a day', sender_id = v_sender.id, claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'ignored');
  end if;
  update public.wire_senders set sends = sends + 1, last_seen_at = now() where id = v_sender.id;

  -- Which tab of the holding pen. In W1 everything waits there; from W2 a remembered sender that passes the
  -- checks skips it and becomes a draft for its business.
  v_pen := case when v_fwd is not null then 'forward'
                when v_check <> 'pass' then 'failed_check'
                when v_sender.status = 'remembered' then null
                else 'unknown' end;

  update public.wire_inbound set
    status = 'parsed', claimed_at = null, error = null, sender_id = v_sender.id,
    forwarded_by = case when v_fwd is not null then v_member end, forward = v_fwd,
    parsed = p->'parsed', text_hash = left(p->>'text_hash', 128), pen = coalesce(v_pen, 'unknown')
  where id = p_id;

  for img in select x from jsonb_array_elements_text(coalesce(p->'images', '[]'::jsonb)) x loop
    insert into public.wire_images (inbound_id, position, source) values (p_id, k, left(img, 4000)) on conflict do nothing;
    k := k + 1;
    exit when k >= 30;
  end loop;
  return jsonb_build_object('status', 'parsed', 'pen', v_pen, 'sender', v_sender.id, 'images', k);
end $$;

-- Pictures to copy, one per call of wire-images.
create or replace function public.wire_images_due(lim integer default 10)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare out jsonb;
begin
  with picked as (
    select id from public.wire_images
    where (status = 'queued' or (status = 'working' and claimed_at < now() - interval '5 minutes')) and tries < 3
    order by inbound_id, position
    limit least(greatest(coalesce(lim, 10), 1), 40)
    for update skip locked
  ), upd as (
    update public.wire_images i set status = 'working', claimed_at = now(), tries = tries + 1
    from picked where i.id = picked.id
    returning i.id, i.inbound_id, i.source
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'inbound_id', inbound_id, 'source', source)), '[]'::jsonb) into out from upd;
  update public.wire_images set status = 'failed', error = coalesce(error, 'gave up after 3 tries')
  where status in ('queued', 'working') and tries >= 3 and claimed_at < now() - interval '5 minutes';
  return out;
end $$;

create or replace function public.wire_image_done(p_id uuid, p_status text, p_path text, p_width integer, p_height integer, p_bytes integer, p_sha256 text, p_error text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_status not in ('copied', 'pixel', 'failed', 'queued') then raise exception 'bad status'; end if;
  update public.wire_images set
    status = case when p_status = 'queued' and tries >= 3 then 'failed' else p_status end,
    path = p_path, width = p_width, height = p_height, bytes = p_bytes, sha256 = left(p_sha256, 64), error = left(p_error, 500), claimed_at = null
  where id = p_id;
end $$;

-- How much is waiting, so wire-process knows whether to start itself again and how many picture calls to make.
create or replace function public.wire_queue_counts()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('inbound', (select count(*) from public.wire_inbound where status = 'queued'),
                            'images', (select count(*) from public.wire_images where status = 'queued'));
$$;

-- Raw emails past 90 days, for wire-process to delete from the bucket.
create or replace function public.wire_raw_due(lim integer default 50)
returns jsonb language sql security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'path', raw_path)), '[]'::jsonb)
  from (select id, raw_path from public.wire_inbound where raw_path is not null and delete_raw_after < now() order by delete_raw_after limit least(greatest(coalesce(lim, 50), 1), 200)) x;
$$;
create or replace function public.wire_raw_deleted(p_ids uuid[])
returns void language sql security definer set search_path = '' as $$
  update public.wire_inbound set raw_path = null, raw_deleted_at = now() where id = any(p_ids);
$$;

-- ---------- the holding pen (admins only) ----------
create or replace function private.wire_pills(c jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('result', coalesce(c->>'result', 'unknown'), 'how', c->>'how', 'spf', coalesce(c->>'spf', 'none'),
    'dkim', coalesce(c->>'dkim', 'none'), 'dmarc', coalesce(c->>'dmarc', 'none'), 'via_forward', coalesce((c->>'via_forward')::boolean, false));
$$;

-- How many wait in each tab.
create or replace function public.admin_wire_counts()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'unknown', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'unknown'),
    'forward', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'forward'),
    'failed_check', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'failed_check'),
    'problems', (select count(*) from public.wire_inbound where status = 'failed' and received_at > now() - interval '30 days'),
    'ignored', (select count(*) from public.wire_inbound where status = 'ignored' and received_at > now() - interval '30 days'),
    'working', (select count(*) from public.wire_inbound where status in ('queued', 'working')));
end $$;

-- One tab of the holding pen, newest first, 30 at a time (p_before: the received_at of the last one shown).
-- 'problems' lists emails that failed to process; 'ignored' the robots and blocked senders.
create or replace function public.admin_wire_pen(p_tab text, p_before timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_tab not in ('unknown', 'forward', 'failed_check', 'problems', 'ignored') then raise exception 'bad tab'; end if;
  return coalesce((select jsonb_agg(row_to_json(x)::jsonb order by x.received_at desc) from (
    select w.id, w.received_at, w.subject, w.from_address, w.from_name, w.plus_tag, w.status, w.error, w.ignored_reason,
      coalesce(w.parsed->>'title', w.subject) as title, w.parsed->>'summary' as summary,
      private.wire_pills(w.checks) as checks, coalesce(w.parsed->'warnings', '[]'::jsonb) as warnings,
      s.address as sender_address, s.display_name as sender_name, s.status as sender_status, s.sends as sender_sends,
      w.forward, case when w.forwarded_by is not null then jsonb_build_object('id', w.forwarded_by, 'name', private.person_name(w.forwarded_by)) end as forwarded_by,
      (select count(*) from public.wire_images i where i.inbound_id = w.id and i.status = 'copied') as images,
      (select count(*) from public.wire_inbound d where d.id <> w.id and d.status = 'parsed'
         and ((w.text_hash is not null and d.text_hash = w.text_hash) or (w.message_id is not null and d.message_id = w.message_id))) as duplicates,
      w.raw_path is not null as has_raw
    from public.wire_inbound w left join public.wire_senders s on s.id = w.sender_id
    where (p_before is null or w.received_at < p_before)
      and case when p_tab = 'problems' then w.status = 'failed'
               when p_tab = 'ignored' then w.status = 'ignored'
               else w.status = 'parsed' and w.pen_state = 'waiting' and w.pen = p_tab end
    order by w.received_at desc limit 30) x), '[]'::jsonb);
end $$;

-- One email from the holding pen: the cleaned promo with its copied pictures, the checks, the sender, the links.
create or replace function public.admin_wire_item(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  select jsonb_build_object('id', w.id, 'received_at', w.received_at, 'subject', w.subject, 'from_address', w.from_address, 'from_name', w.from_name,
      'to', w.to_addresses, 'plus_tag', w.plus_tag, 'status', w.status, 'error', w.error, 'ignored_reason', w.ignored_reason, 'pen', w.pen, 'pen_state', w.pen_state,
      'checks', private.wire_pills(w.checks), 'parsed', w.parsed, 'forward', w.forward,
      'forwarded_by', case when w.forwarded_by is not null then jsonb_build_object('id', w.forwarded_by, 'name', private.person_name(w.forwarded_by)) end,
      'sender', case when s.id is not null then jsonb_build_object('id', s.id, 'address', s.address, 'name', s.display_name, 'status', s.status, 'sends', s.sends,
          'first_seen_at', s.first_seen_at, 'brought_in_via', s.brought_in_via,
          'brought_in_by', case when s.brought_in_by is not null then jsonb_build_object('id', s.brought_in_by, 'name', private.person_name(s.brought_in_by)) end) end,
      'images', (select coalesce(jsonb_agg(jsonb_build_object('position', i.position, 'status', i.status, 'path', i.path, 'width', i.width, 'height', i.height, 'error', i.error) order by i.position), '[]'::jsonb)
                 from public.wire_images i where i.inbound_id = w.id),
      'duplicates', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'received_at', d.received_at, 'from_address', d.from_address, 'subject', d.subject) order by d.received_at desc), '[]'::jsonb)
                 from (select * from public.wire_inbound d where d.id <> w.id and d.status = 'parsed'
                         and ((w.text_hash is not null and d.text_hash = w.text_hash) or (w.message_id is not null and d.message_id = w.message_id)) limit 10) d),
      'has_raw', w.raw_path is not null)
  into r
  from public.wire_inbound w left join public.wire_senders s on s.id = w.sender_id
  where w.id = p_id;
  return r;
end $$;

-- For the "See the raw email" link: the edge function `wire-admin` calls this as the signed-in admin, then makes a
-- one-minute link to the file. The path never reaches a member.
create or replace function public.admin_wire_raw_path(p_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return (select raw_path from public.wire_inbound where id = p_id);
end $$;

-- ---------- who can call what ----------
revoke all on function public.wire_inbound_record(text, text[], text, text, text), public.wire_inbound_due(integer), public.wire_inbound_retry(uuid, text, boolean),
  public.wire_inbound_parsed(uuid, jsonb), public.wire_images_due(integer), public.wire_image_done(uuid, text, text, integer, integer, integer, text, text),
  public.wire_raw_due(integer), public.wire_raw_deleted(uuid[]), public.wire_queue_counts(),
  public.admin_wire_counts(), public.admin_wire_pen(text, timestamptz), public.admin_wire_item(uuid), public.admin_wire_raw_path(uuid) from public, anon, authenticated;
revoke all on function private.wire_pills(jsonb) from public, anon, authenticated;
grant execute on function public.wire_inbound_record(text, text[], text, text, text), public.wire_inbound_due(integer), public.wire_inbound_retry(uuid, text, boolean),
  public.wire_inbound_parsed(uuid, jsonb), public.wire_images_due(integer), public.wire_image_done(uuid, text, text, integer, integer, integer, text, text),
  public.wire_raw_due(integer), public.wire_raw_deleted(uuid[]), public.wire_queue_counts() to service_role;
grant execute on function public.admin_wire_counts(), public.admin_wire_pen(text, timestamptz), public.admin_wire_item(uuid), public.admin_wire_raw_path(uuid) to authenticated;

-- ---------- every minute ----------
select cron.unschedule('wire-process') where exists (select 1 from cron.job where jobname = 'wire-process');
select cron.schedule('wire-process', '* * * * *', $cron$
  select net.http_post(
    url := 'https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/wire-process',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000)
$cron$);
