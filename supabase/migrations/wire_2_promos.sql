-- News wire, batch W2: promos, approving in the holding pen, business types, audiences and downloads (6 Dec 2026).
-- Plan: vault `App/News wire build plan.md`. Builds on wire_1_inbound.
--
-- * An approved email becomes a promo (wire_promos), with its blocks, links and look copied from what the
--   pipeline read. States: draft, published, unclaimed (published, no business on the app yet), taken_down.
--   Nothing here shows promos to members yet; reading the wire is W3.
-- * Holding pen actions (admins): approve once, approve and remember, reject, reject and block, with an optional
--   business to attach the sender to. Forwards wait until their original sender has been approved (Tim, 6 Dec).
--   A failed check can be approved once but never remembered. Every action goes in wire_audit.
-- * A remembered sender that passes the checks skips the pen: its promo becomes a draft (or is published straight
--   away while the auto-publish switch, off by default, is on). Drafts get their own tab.
-- * "Approve and remember" queues the one approval email to the sender (Tim, 6 Dec); it's sent once the wire's
--   own sending address is set up.
-- * Business types (Tim's list, 6 Dec), the "Send download links to the network" switch, and audience addresses
--   (send-it-to+<code>@in.familiarstrangers.org → one of the business's groups, limited by default).
-- * Duplicates: promos with the same cleaned text or Message-ID within 21 days share a dup_group_id.
-- * Tag values for kind, genre and territory (the editor that sets them is W5).
-- All tables: RLS on, no grants, functions only.

-- ---------- tables ----------
create table if not exists public.business_types (
  business_id uuid not null references public.businesses(id) on delete cascade,
  type text not null check (type in ('label', 'publisher', 'distributor', 'management', 'agency', 'promoter', 'studio', 'venue', 'media', 'music_supervisor', 'artist')),
  primary key (business_id, type)
);

create table if not exists public.wire_business_settings (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  downloads_to_network boolean not null default false,
  downloads_asked_at timestamptz,
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);
create index if not exists wire_business_settings_updated_by_idx on public.wire_business_settings (updated_by);

create table if not exists public.wire_audience_addresses (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  code text not null unique check (code ~ '^[a-z0-9][a-z0-9-]{3,60}$'),
  group_id uuid not null references public.groups(id) on delete cascade,
  limited boolean not null default true,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  off_at timestamptz,
  off_by uuid references public.profiles(id) on delete set null
);
create index if not exists wire_audience_addresses_business_idx on public.wire_audience_addresses (business_id);
create index if not exists wire_audience_addresses_group_idx on public.wire_audience_addresses (group_id);
create index if not exists wire_audience_addresses_created_by_idx on public.wire_audience_addresses (created_by);
create index if not exists wire_audience_addresses_off_by_idx on public.wire_audience_addresses (off_by);

create table if not exists public.wire_promos (
  id uuid primary key default gen_random_uuid(),
  business_id uuid references public.businesses(id) on delete set null,
  sender_id uuid references public.wire_senders(id) on delete set null,
  inbound_id uuid unique references public.wire_inbound(id) on delete set null,
  came_in_as text not null default 'email' check (came_in_as in ('email', 'forward', 'builder')),
  forwarded_by uuid references public.profiles(id) on delete set null,
  state text not null default 'draft' check (state in ('draft', 'published', 'unclaimed', 'taken_down')),
  title text not null default '',
  summary text,
  blocks jsonb not null default '[]'::jsonb,
  links jsonb not null default '[]'::jsonb,
  look jsonb,
  text_hash text,
  audience text not null default 'open' check (audience in ('open', 'limited')),
  followers boolean not null default true,
  audience_address_id uuid references public.wire_audience_addresses(id) on delete set null,
  dup_group_id uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  published_at timestamptz,
  published_by uuid references public.profiles(id) on delete set null,
  taken_down_at timestamptz,
  taken_down_by uuid references public.profiles(id) on delete set null,
  taken_down_reason text
);
create index if not exists wire_promos_business_idx on public.wire_promos (business_id, published_at desc);
create index if not exists wire_promos_sender_idx on public.wire_promos (sender_id);
create index if not exists wire_promos_forwarded_by_idx on public.wire_promos (forwarded_by);
create index if not exists wire_promos_audience_address_idx on public.wire_promos (audience_address_id);
create index if not exists wire_promos_published_by_idx on public.wire_promos (published_by);
create index if not exists wire_promos_taken_down_by_idx on public.wire_promos (taken_down_by);
create index if not exists wire_promos_dup_idx on public.wire_promos (dup_group_id);
create index if not exists wire_promos_hash_idx on public.wire_promos (text_hash);
create index if not exists wire_promos_state_idx on public.wire_promos (state, published_at desc);

create table if not exists public.wire_promo_groups (
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  group_id uuid not null references public.groups(id) on delete cascade,
  primary key (promo_id, group_id)
);
create index if not exists wire_promo_groups_group_idx on public.wire_promo_groups (group_id);
create table if not exists public.wire_download_groups (
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  group_id uuid not null references public.groups(id) on delete cascade,
  primary key (promo_id, group_id)
);
create index if not exists wire_download_groups_group_idx on public.wire_download_groups (group_id);

create table if not exists public.wire_tag_values (
  facet text not null check (facet in ('kind', 'genre', 'territory')),
  value text not null check (value ~ '^[a-z0-9_]{2,40}$'),
  position integer not null default 0,
  primary key (facet, value)
);
create table if not exists public.wire_promo_tags (
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  facet text not null,
  value text not null,
  suggested boolean not null default false,
  confirmed_by uuid references public.profiles(id) on delete set null,
  primary key (promo_id, facet, value),
  foreign key (facet, value) references public.wire_tag_values(facet, value) on delete cascade
);
create index if not exists wire_promo_tags_value_idx on public.wire_promo_tags (facet, value);
create index if not exists wire_promo_tags_confirmed_by_idx on public.wire_promo_tags (confirmed_by);

create table if not exists public.wire_disco_playlists (
  url_key text primary key,
  downloads text not null check (downloads in ('yes', 'no')),
  how text not null check (how in ('page', 'sender', 'admin')),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz not null default now()
);
create index if not exists wire_disco_playlists_decided_by_idx on public.wire_disco_playlists (decided_by);

create table if not exists public.wire_settings (
  id boolean primary key default true check (id),
  auto_publish boolean not null default false,
  updated_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now()
);
create index if not exists wire_settings_updated_by_idx on public.wire_settings (updated_by);
insert into public.wire_settings (id) values (true) on conflict do nothing;

create table if not exists public.wire_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid references public.profiles(id) on delete set null,
  action text not null,
  target_kind text not null,
  target_id uuid,
  detail jsonb
);
create index if not exists wire_audit_actor_idx on public.wire_audit (actor);
create index if not exists wire_audit_target_idx on public.wire_audit (target_kind, target_id, at desc);

alter table public.wire_senders add column if not exists approval_email_due_at timestamptz;

alter table public.business_types enable row level security;
alter table public.wire_business_settings enable row level security;
alter table public.wire_audience_addresses enable row level security;
alter table public.wire_promos enable row level security;
alter table public.wire_promo_groups enable row level security;
alter table public.wire_download_groups enable row level security;
alter table public.wire_tag_values enable row level security;
alter table public.wire_promo_tags enable row level security;
alter table public.wire_disco_playlists enable row level security;
alter table public.wire_settings enable row level security;
alter table public.wire_audit enable row level security;
revoke all on public.business_types, public.wire_business_settings, public.wire_audience_addresses, public.wire_promos, public.wire_promo_groups,
  public.wire_download_groups, public.wire_tag_values, public.wire_promo_tags, public.wire_disco_playlists, public.wire_settings, public.wire_audit from anon, authenticated;

-- starting tag values (words for each go in the i18n files as wire.tag_<facet>_<value>)
insert into public.wire_tag_values (facet, value, position) values
  ('kind', 'single', 1), ('kind', 'album', 2), ('kind', 'ep', 3), ('kind', 'music_video', 4), ('kind', 'tour', 5), ('kind', 'event', 6),
  ('kind', 'sync_brief', 7), ('kind', 'catalogue', 8), ('kind', 'playlist', 9), ('kind', 'signing', 10), ('kind', 'news', 11),
  ('genre', 'pop', 1), ('genre', 'rock', 2), ('genre', 'indie', 3), ('genre', 'electronic', 4), ('genre', 'hip_hop', 5), ('genre', 'rnb_soul', 6),
  ('genre', 'jazz', 7), ('genre', 'classical', 8), ('genre', 'country', 9), ('genre', 'folk', 10), ('genre', 'metal', 11), ('genre', 'punk', 12),
  ('genre', 'reggae', 13), ('genre', 'latin', 14), ('genre', 'world', 15), ('genre', 'ambient', 16), ('genre', 'soundtrack', 17), ('genre', 'experimental', 18),
  ('genre', 'blues', 19), ('genre', 'gospel', 20),
  ('territory', 'nz', 1), ('territory', 'au', 2), ('territory', 'us', 3), ('territory', 'uk', 4), ('territory', 'europe', 5), ('territory', 'japan', 6),
  ('territory', 'latin_america', 7), ('territory', 'worldwide', 8)
on conflict do nothing;

-- ---------- helpers ----------
create or replace function private.wire_audit(p_action text, p_kind text, p_id uuid, p_detail jsonb default null) returns void
language sql security definer set search_path = '' as $$
  insert into public.wire_audit (actor, action, target_kind, target_id, detail) values ((select auth.uid()), p_action, p_kind, p_id, p_detail);
$$;

-- Turns one processed email into a promo. The audience comes from its audience address, if it was sent to one of
-- the sender's business's codes; otherwise it's open, to the business's followers and Everything.
create or replace function private.wire_make_promo(p_inbound uuid, p_state text, p_by uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare w public.wire_inbound; s public.wire_senders; a public.wire_audience_addresses; v_id uuid; v_dup uuid;
begin
  select * into w from public.wire_inbound where id = p_inbound;
  select * into s from public.wire_senders where id = w.sender_id;
  select id into v_id from public.wire_promos where inbound_id = p_inbound;
  if v_id is not null then return v_id; end if;
  if w.plus_tag is not null and s.business_id is not null then
    select * into a from public.wire_audience_addresses where code = w.plus_tag and business_id = s.business_id and off_at is null;
  end if;
  select coalesce(p.dup_group_id, p.id) into v_dup from public.wire_promos p left join public.wire_inbound i on i.id = p.inbound_id
  where p.created_at > now() - interval '21 days'
    and ((w.text_hash is not null and p.text_hash = w.text_hash) or (w.message_id is not null and i.message_id = w.message_id))
  order by p.created_at limit 1;
  insert into public.wire_promos (business_id, sender_id, inbound_id, came_in_as, forwarded_by, state, title, summary, blocks, links, look, text_hash,
      audience, audience_address_id, dup_group_id, published_at, published_by)
  values (s.business_id, s.id, w.id, case when w.forward is not null then 'forward' else 'email' end, w.forwarded_by, p_state,
      left(coalesce(w.parsed->>'title', w.subject, ''), 200), left(w.parsed->>'summary', 300),
      coalesce(w.parsed->'blocks', '[]'::jsonb), coalesce(w.parsed->'links', '[]'::jsonb), w.parsed->'look', w.text_hash,
      case when a.id is not null and a.limited then 'limited' else 'open' end, a.id, v_dup,
      case when p_state in ('published', 'unclaimed') then now() end, case when p_state in ('published', 'unclaimed') then p_by end)
  returning id into v_id;
  if v_dup is null then update public.wire_promos set dup_group_id = v_id where id = v_id; end if;
  if a.id is not null then
    insert into public.wire_promo_groups (promo_id, group_id) values (v_id, a.group_id) on conflict do nothing;
    insert into public.wire_download_groups (promo_id, group_id) values (v_id, a.group_id) on conflict do nothing;
  end if;
  return v_id;
end $$;

-- ---------- the pipeline: remembered senders skip the pen ----------
create or replace function public.wire_inbound_parsed(p_id uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  w public.wire_inbound;
  v_from text := lower(trim(p->>'from_address'));
  v_real text; v_real_name text; v_member uuid; v_sender public.wire_senders; v_pen text; v_recent integer;
  v_fwd jsonb := nullif(p->'forward', 'null'::jsonb);
  v_check text := coalesce(p->'checks'->>'result', 'unknown');
  img text; k integer := 0; v_promo uuid; v_state text;
begin
  select * into w from public.wire_inbound where id = p_id for update;
  if w.id is null or w.status <> 'working' then return jsonb_build_object('skipped', true); end if;

  update public.wire_inbound set
    from_address = v_from, from_name = left(p->>'from_name', 200), subject = left(p->>'subject', 500), message_id = left(p->>'message_id', 500),
    to_addresses = coalesce((select array_agg(left(lower(x), 320)) from jsonb_array_elements_text(p->'to') x), to_addresses),
    raw_path = p->>'raw_path', raw_bytes = (p->>'raw_bytes')::integer, checks = p->'checks', check_result = v_check
  where id = p_id;

  if coalesce(p->>'ignored', '') <> '' then
    update public.wire_inbound set status = 'ignored', ignored_reason = left(p->>'ignored', 100), claimed_at = null where id = p_id;
    return jsonb_build_object('status', 'ignored');
  end if;

  select u.id into v_member from auth.users u where lower(u.email) = v_from limit 1;
  if v_member is null then select we.profile_id into v_member from public.work_emails we where lower(we.email) = v_from limit 1; end if;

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

  v_pen := case when v_fwd is not null then 'forward'
                when v_check <> 'pass' then 'failed_check'
                when v_sender.status = 'remembered' then null
                else 'unknown' end;

  update public.wire_inbound set
    status = 'parsed', claimed_at = null, error = null, sender_id = v_sender.id,
    forwarded_by = case when v_fwd is not null then v_member end, forward = v_fwd,
    parsed = p->'parsed', text_hash = left(p->>'text_hash', 128), pen = v_pen,
    pen_state = case when v_pen is null then 'approved' else 'waiting' end
  where id = p_id;

  for img in select x from jsonb_array_elements_text(coalesce(p->'images', '[]'::jsonb)) x loop
    insert into public.wire_images (inbound_id, position, source) values (p_id, k, left(img, 4000)) on conflict do nothing;
    k := k + 1;
    exit when k >= 30;
  end loop;

  -- a remembered sender that passed the checks: straight to a draft, or published while auto-publish is on
  if v_pen is null then
    v_state := case when (select auto_publish from public.wire_settings where id) then case when v_sender.business_id is not null then 'published' else 'unclaimed' end else 'draft' end;
    v_promo := private.wire_make_promo(p_id, v_state, null);
    perform private.wire_audit('auto_' || v_state, 'promo', v_promo, jsonb_build_object('inbound', p_id));
  end if;
  return jsonb_build_object('status', 'parsed', 'pen', v_pen, 'sender', v_sender.id, 'images', k, 'promo', v_promo);
end $$;

-- ---------- the holding pen (admins) ----------
create or replace function public.admin_wire_decide(p_id uuid, p_action text, p_business uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare w public.wire_inbound; s public.wire_senders; v_promo uuid; v_biz uuid; uid uuid := (select auth.uid());
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_action not in ('approve_once', 'approve_remember', 'reject', 'reject_block') then raise exception 'bad action'; end if;
  select * into w from public.wire_inbound where id = p_id for update;
  if w.id is null or w.status <> 'parsed' then raise exception 'not in the holding pen'; end if;
  select * into s from public.wire_senders where id = w.sender_id for update;
  if p_action like 'approve%' then
    -- the pen decides once; a draft is published with admin_wire_publish
    if w.pen_state <> 'waiting' then raise exception 'already decided'; end if;
    -- a forward waits for its original sender to be approved on their own send (Tim, 6 Dec)
    if w.pen = 'forward' and s.status not in ('approved_once', 'remembered') then raise exception 'forward waits for the sender'; end if;
    if w.pen = 'failed_check' and p_action = 'approve_remember' then raise exception 'a failed check can only be approved once'; end if;
    if p_business is not null then
      if not exists (select 1 from public.businesses where id = p_business) then raise exception 'no such business'; end if;
      update public.wire_senders set business_id = p_business where id = s.id;
      perform private.wire_audit('attach_business', 'sender', s.id, jsonb_build_object('business', p_business, 'was', s.business_id));
    end if;
    v_biz := coalesce(p_business, s.business_id);
    update public.wire_senders set
      status = case when p_action = 'approve_remember' then 'remembered' when status = 'unknown' then 'approved_once' else status end,
      decided_by = uid, decided_at = now(),
      approval_email_due_at = case when p_action = 'approve_remember' and approval_email_at is null and approval_email_due_at is null and w.pen <> 'forward' then now() else approval_email_due_at end
    where id = s.id;
    update public.wire_inbound set pen_state = 'approved', decided_by = uid, decided_at = now() where id = p_id;
    v_promo := private.wire_make_promo(p_id, case when v_biz is not null then 'published' else 'unclaimed' end, uid);
    perform private.wire_audit(p_action, 'inbound', p_id, jsonb_build_object('promo', v_promo, 'sender', s.id));
    return jsonb_build_object('promo', v_promo, 'state', case when v_biz is not null then 'published' else 'unclaimed' end);
  end if;
  if w.pen_state <> 'waiting' then raise exception 'already decided'; end if;
  update public.wire_inbound set pen_state = 'rejected', decided_by = uid, decided_at = now() where id = p_id;
  if p_action = 'reject_block' then
    update public.wire_senders set status = 'blocked', decided_by = uid, decided_at = now() where id = s.id;
  end if;
  perform private.wire_audit(p_action, 'inbound', p_id, jsonb_build_object('sender', s.id));
  return jsonb_build_object('rejected', true);
end $$;

-- Publish a draft, or take any promo down (kept, never deleted).
create or replace function public.admin_wire_publish(p_promo uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare p public.wire_promos;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  select * into p from public.wire_promos where id = p_promo for update;
  if p.id is null or p.state not in ('draft', 'taken_down') then raise exception 'not a draft'; end if;
  update public.wire_promos set state = case when business_id is not null then 'published' else 'unclaimed' end,
    published_at = coalesce(published_at, now()), published_by = coalesce(published_by, (select auth.uid())), taken_down_at = null, taken_down_by = null, taken_down_reason = null, updated_at = now()
  where id = p_promo;
  perform private.wire_audit('publish', 'promo', p_promo, null);
end $$;

create or replace function public.admin_wire_take_down(p_promo uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  update public.wire_promos set state = 'taken_down', taken_down_at = now(), taken_down_by = (select auth.uid()), taken_down_reason = left(p_reason, 500), updated_at = now()
  where id = p_promo and state <> 'taken_down';
  if not found then raise exception 'no such promo'; end if;
  perform private.wire_audit('take_down', 'promo', p_promo, jsonb_build_object('reason', left(p_reason, 500)));
end $$;

create or replace function public.admin_wire_settings()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return (select jsonb_build_object('auto_publish', auto_publish, 'updated_at', updated_at, 'updated_by', private.person_name(updated_by)) from public.wire_settings where id);
end $$;

create or replace function public.admin_wire_set_auto_publish(p_on boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  update public.wire_settings set auto_publish = coalesce(p_on, false), updated_by = (select auth.uid()), updated_at = now() where id;
  perform private.wire_audit(case when p_on then 'auto_publish_on' else 'auto_publish_off' end, 'settings', null, null);
end $$;

-- Businesses to attach a sender to: ones whose team's work emails or links use the sender's domain first, then by name.
create or replace function public.admin_wire_business_suggest(p_sender uuid, p_q text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare d text; q text := nullif(trim(coalesce(p_q, '')), '');
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  select domain into d from public.wire_senders where id = p_sender;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'handle', x.handle, 'matched', x.matched) order by x.matched desc, x.name)
    from (select b.id, b.name, b.handle,
            (d is not null and (exists (select 1 from public.work_emails we where we.business_id = b.id and lower(split_part(we.email, '@', 2)) = d)
               or b.links::text ilike '%' || d || '%')) as matched
          from public.businesses b
          where (q is not null and (b.name ilike '%' || q || '%' or b.handle ilike '%' || q || '%'))
             or (q is null and d is not null and (exists (select 1 from public.work_emails we where we.business_id = b.id and lower(split_part(we.email, '@', 2)) = d) or b.links::text ilike '%' || d || '%'))
          order by 4 desc, b.name limit 8) x), '[]'::jsonb);
end $$;

-- The pen's counts and tabs gain Drafts (promos from remembered senders, waiting to be published).
create or replace function public.admin_wire_counts()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'unknown', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'unknown'),
    'forward', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'forward'),
    'failed_check', (select count(*) from public.wire_inbound where status = 'parsed' and pen_state = 'waiting' and pen = 'failed_check'),
    'drafts', (select count(*) from public.wire_promos where state = 'draft'),
    'problems', (select count(*) from public.wire_inbound where status = 'failed' and received_at > now() - interval '30 days'),
    'ignored', (select count(*) from public.wire_inbound where status = 'ignored' and received_at > now() - interval '30 days'),
    'working', (select count(*) from public.wire_inbound where status in ('queued', 'working')),
    'auto_publish', (select auto_publish from public.wire_settings where id));
end $$;

drop function if exists public.admin_wire_pen(text, timestamptz);
create or replace function public.admin_wire_pen(p_tab text, p_before timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_tab not in ('unknown', 'forward', 'failed_check', 'drafts', 'problems', 'ignored') then raise exception 'bad tab'; end if;
  return coalesce((select jsonb_agg(row_to_json(x)::jsonb order by x.received_at desc) from (
    select w.id, w.received_at, w.subject, w.from_address, w.from_name, w.plus_tag, w.status, w.error, w.ignored_reason, w.pen, w.pen_state,
      coalesce(w.parsed->>'title', w.subject) as title, w.parsed->>'summary' as summary,
      private.wire_pills(w.checks) as checks, coalesce(w.parsed->'warnings', '[]'::jsonb) as warnings,
      s.address as sender_address, s.display_name as sender_name, s.status as sender_status, s.sends as sender_sends,
      w.forward, case when w.forwarded_by is not null then jsonb_build_object('id', w.forwarded_by, 'name', private.person_name(w.forwarded_by)) end as forwarded_by,
      (select count(*) from public.wire_images i where i.inbound_id = w.id and i.status = 'copied') as images,
      (select count(*) from public.wire_inbound d where d.id <> w.id and d.status = 'parsed'
         and ((w.text_hash is not null and d.text_hash = w.text_hash) or (w.message_id is not null and d.message_id = w.message_id))) as duplicates,
      w.raw_path is not null as has_raw,
      (select jsonb_build_object('id', p.id, 'state', p.state) from public.wire_promos p where p.inbound_id = w.id) as promo
    from public.wire_inbound w left join public.wire_senders s on s.id = w.sender_id
    where (p_before is null or w.received_at < p_before)
      and case when p_tab = 'problems' then w.status = 'failed'
               when p_tab = 'ignored' then w.status = 'ignored'
               when p_tab = 'drafts' then exists (select 1 from public.wire_promos p where p.inbound_id = w.id and p.state = 'draft')
               else w.status = 'parsed' and w.pen_state = 'waiting' and w.pen = p_tab end
    order by w.received_at desc limit 30) x), '[]'::jsonb);
end $$;

-- One email: adds its promo (if any), the business suggestions for its sender, and whether approving is allowed.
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
          'business', (select jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle) from public.businesses b where b.id = s.business_id),
          'brought_in_by', case when s.brought_in_by is not null then jsonb_build_object('id', s.brought_in_by, 'name', private.person_name(s.brought_in_by)) end) end,
      'images', (select coalesce(jsonb_agg(jsonb_build_object('position', i.position, 'status', i.status, 'path', i.path, 'width', i.width, 'height', i.height, 'error', i.error) order by i.position), '[]'::jsonb)
                 from public.wire_images i where i.inbound_id = w.id),
      'duplicates', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'received_at', d.received_at, 'from_address', d.from_address, 'subject', d.subject) order by d.received_at desc), '[]'::jsonb)
                 from (select * from public.wire_inbound d where d.id <> w.id and d.status = 'parsed'
                         and ((w.text_hash is not null and d.text_hash = w.text_hash) or (w.message_id is not null and d.message_id = w.message_id)) limit 10) d),
      'promo', (select jsonb_build_object('id', p.id, 'state', p.state, 'audience', p.audience, 'published_at', p.published_at, 'taken_down_reason', p.taken_down_reason)
                from public.wire_promos p where p.inbound_id = w.id),
      'can', jsonb_build_object(
        'approve', w.status = 'parsed' and w.pen_state = 'waiting' and (w.pen <> 'forward' or s.status in ('approved_once', 'remembered')),
        'remember', w.status = 'parsed' and w.pen_state = 'waiting' and w.pen = 'unknown',
        'reject', w.status = 'parsed' and w.pen_state = 'waiting'),
      'has_raw', w.raw_path is not null)
  into r
  from public.wire_inbound w left join public.wire_senders s on s.id = w.sender_id
  where w.id = p_id;
  return r;
end $$;

-- ---------- businesses: types, downloads, audience addresses (admins of the business) ----------
create or replace function public.business_wire_settings(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_biz_admin(p_business) then raise exception 'not an admin of that business'; end if;
  return jsonb_build_object(
    'types', coalesce((select jsonb_agg(type order by type) from public.business_types where business_id = p_business), '[]'::jsonb),
    'downloads_to_network', coalesce((select downloads_to_network from public.wire_business_settings where business_id = p_business), false),
    'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name) from public.groups g where g.business_id = p_business), '[]'::jsonb),
    'addresses', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'code', a.code, 'address', 'send-it-to+' || a.code || '@in.familiarstrangers.org',
        'group_id', a.group_id, 'group', g.name, 'limited', a.limited, 'off', a.off_at is not null, 'created_at', a.created_at) order by a.off_at nulls first, a.created_at desc)
      from public.wire_audience_addresses a left join public.groups g on g.id = a.group_id where a.business_id = p_business), '[]'::jsonb));
end $$;

create or replace function public.business_types_set(p_business uuid, p_types text[])
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_biz_admin(p_business) then raise exception 'not an admin of that business'; end if;
  delete from public.business_types where business_id = p_business and not (type = any(coalesce(p_types, '{}')));
  insert into public.business_types (business_id, type) select p_business, t from unnest(coalesce(p_types, '{}')) t on conflict do nothing;
  perform private.wire_audit('types', 'business', p_business, to_jsonb(p_types));
end $$;

create or replace function public.business_wire_set_downloads(p_business uuid, p_on boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_biz_admin(p_business) then raise exception 'not an admin of that business'; end if;
  insert into public.wire_business_settings (business_id, downloads_to_network, downloads_asked_at, updated_by, updated_at)
  values (p_business, coalesce(p_on, false), now(), (select auth.uid()), now())
  on conflict (business_id) do update set downloads_to_network = excluded.downloads_to_network, downloads_asked_at = coalesce(public.wire_business_settings.downloads_asked_at, now()),
    updated_by = excluded.updated_by, updated_at = now();
  perform private.wire_audit(case when p_on then 'downloads_on' else 'downloads_off' end, 'business', p_business, null);
end $$;

-- A new audience address for one of the business's groups. The code is the handle plus four random letters, so
-- it can't be guessed; switching one off stops it at once, and a new one has a new code.
create or replace function public.business_audience_address_new(p_business uuid, p_group uuid, p_limited boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare h text; c text; v_id uuid; n int := 0;
begin
  if not private.is_biz_admin(p_business) then raise exception 'not an admin of that business'; end if;
  if not exists (select 1 from public.groups where id = p_group and business_id = p_business) then raise exception 'not one of this business''s groups'; end if;
  select left(regexp_replace(lower(coalesce(handle, 'biz')), '[^a-z0-9]+', '-', 'g'), 40) into h from public.businesses where id = p_business;
  h := trim(both '-' from h);
  loop
    c := h || '-' || (select string_agg(substr('abcdefghjkmnpqrstuvwxyz23456789', 1 + floor(random() * 31)::int, 1), '') from generate_series(1, 4));
    exit when not exists (select 1 from public.wire_audience_addresses where code = c);
    n := n + 1; if n > 20 then raise exception 'try again'; end if;
  end loop;
  insert into public.wire_audience_addresses (business_id, code, group_id, limited, created_by) values (p_business, c, p_group, coalesce(p_limited, true), (select auth.uid()))
  returning id into v_id;
  perform private.wire_audit('address_new', 'business', p_business, jsonb_build_object('address', v_id, 'group', p_group, 'limited', coalesce(p_limited, true)));
  return jsonb_build_object('id', v_id, 'code', c, 'address', 'send-it-to+' || c || '@in.familiarstrangers.org');
end $$;

create or replace function public.business_audience_address_off(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare b uuid;
begin
  select business_id into b from public.wire_audience_addresses where id = p_id;
  if b is null or not private.is_biz_admin(b) then raise exception 'not an admin of that business'; end if;
  update public.wire_audience_addresses set off_at = now(), off_by = (select auth.uid()) where id = p_id and off_at is null;
  perform private.wire_audit('address_off', 'business', b, jsonb_build_object('address', p_id));
end $$;

-- ---------- who can call what ----------
revoke all on function private.wire_audit(text, text, uuid, jsonb), private.wire_make_promo(uuid, text, uuid) from public, anon, authenticated;
revoke all on function public.wire_inbound_parsed(uuid, jsonb), public.admin_wire_decide(uuid, text, uuid), public.admin_wire_publish(uuid), public.admin_wire_take_down(uuid, text),
  public.admin_wire_settings(), public.admin_wire_set_auto_publish(boolean), public.admin_wire_business_suggest(uuid, text), public.admin_wire_counts(),
  public.admin_wire_pen(text, timestamptz), public.admin_wire_item(uuid),
  public.business_wire_settings(uuid), public.business_types_set(uuid, text[]), public.business_wire_set_downloads(uuid, boolean),
  public.business_audience_address_new(uuid, uuid, boolean), public.business_audience_address_off(uuid) from public, anon, authenticated;
grant execute on function public.wire_inbound_parsed(uuid, jsonb) to service_role;
grant execute on function public.admin_wire_decide(uuid, text, uuid), public.admin_wire_publish(uuid), public.admin_wire_take_down(uuid, text),
  public.admin_wire_settings(), public.admin_wire_set_auto_publish(boolean), public.admin_wire_business_suggest(uuid, text), public.admin_wire_counts(),
  public.admin_wire_pen(text, timestamptz), public.admin_wire_item(uuid),
  public.business_wire_settings(uuid), public.business_types_set(uuid, text[]), public.business_wire_set_downloads(uuid, boolean),
  public.business_audience_address_new(uuid, uuid, boolean), public.business_audience_address_off(uuid) to authenticated;
