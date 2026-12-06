-- News wire, batch W5a: for senders (7 Dec 2026). Plan: vault `App/News wire build plan.md`, sections 2 and 5;
-- canvas artboards 12 (claim), 15 (business inbox), 16 and 17 (sender stats). Builds on wire_1 to wire_4.
--
-- * Claims. A member claims an unclaimed sender's promos for a business. A claim goes through once both are true:
--     - the inbox is proven: the link in the approval email (token), or a confirm link we email to the sending address;
--     - the business agrees: the claimant is one of its admins, or one of its admins says "Yes, they're ours" in the
--       business inbox (Tim, 7 Dec: only a business's admins count as "someone who works there").
--   It then still goes to Tim when the sending domain doesn't match one of the business's own links, when it's
--   a free mail address, when no inbox proof is possible (an admin vouched alone), or when the member asked Tim.
--   Approving attaches the sender to the business, remembers it, publishes its unclaimed promos under the business
--   and brings their Say more notes into the inbox. Everything goes in wire_audit.
-- * The approval-email link also lets the real sender say "This isn't us": that takes their promos down and blocks them.
-- * Business inbox: two new kinds, wire_note (each Say more note) and wire_claim. business_inbox() gains a kind filter.
-- * Sender stats, for the business's admins and team: all promos (sortable, paged), one promo (by route, track and
--   link), the people who were into it or wrote notes (names and profile line, never emails; "not for me" is a count
--   only), and CSV rows. Mutes are never counted or shown.
-- * Emails: the claim confirm email and the approval email are queued here; the emails function sends them once the
--   wire's own sending address (WIRE_FROM) is set.
-- New tables: RLS on, no grants, functions only.

-- ---------- tables ----------
create table if not exists public.wire_claims (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.wire_senders(id) on delete cascade,
  business_id uuid not null references public.businesses(id) on delete cascade,
  claimant uuid references public.profiles(id) on delete set null,
  method text not null check (method in ('token', 'email', 'business', 'admin')),
  status text not null default 'waiting' check (status in ('waiting', 'needs_admin', 'approved', 'turned_down', 'withdrawn')),
  inbox_proven_at timestamptz,
  inbox_proven_by text check (inbox_proven_by in ('token', 'email')),
  consent text check (consent in ('yes', 'no')),
  consent_by uuid references public.profiles(id) on delete set null,
  consent_at timestamptz,
  token_hash text unique,
  token_expires_at timestamptz,
  email_due_at timestamptz,
  email_sent_at timestamptz,
  email_id text,
  note text check (length(note) <= 1000),
  terms_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  decided_note text check (length(decided_note) <= 1000)
);
create index if not exists wire_claims_sender_idx on public.wire_claims (sender_id);
create index if not exists wire_claims_business_idx on public.wire_claims (business_id);
create index if not exists wire_claims_claimant_idx on public.wire_claims (claimant, created_at desc);
create index if not exists wire_claims_consent_by_idx on public.wire_claims (consent_by);
create index if not exists wire_claims_decided_by_idx on public.wire_claims (decided_by);
create index if not exists wire_claims_status_idx on public.wire_claims (status, created_at desc);
create index if not exists wire_claims_email_due_idx on public.wire_claims (email_due_at) where email_due_at is not null and email_sent_at is null;
create unique index if not exists wire_claims_one_open on public.wire_claims (sender_id, business_id) where status in ('waiting', 'needs_admin');
alter table public.wire_claims enable row level security;

-- The approval email carries its own claim link, so the sender's own inbox is proven by opening it.
alter table public.wire_senders add column if not exists claim_token_hash text unique;
alter table public.wire_senders add column if not exists claim_token_expires_at timestamptz;

alter table public.wire_promos add column if not exists claim_id uuid references public.wire_claims(id) on delete set null;
alter table public.wire_promos add column if not exists claimed_at timestamptz;
create index if not exists wire_promos_claim_idx on public.wire_promos (claim_id);

alter table public.business_inbox drop constraint if exists business_inbox_kind_check;
alter table public.business_inbox add constraint business_inbox_kind_check check (kind in ('board_mention', 'wire_note', 'wire_claim'));
alter table public.business_inbox add column if not exists promo_id uuid references public.wire_promos(id) on delete cascade;
alter table public.business_inbox add column if not exists note_id uuid references public.wire_notes(id) on delete cascade;
alter table public.business_inbox add column if not exists claim_id uuid references public.wire_claims(id) on delete cascade;
create index if not exists business_inbox_promo_idx on public.business_inbox (promo_id);
create unique index if not exists business_inbox_note_once on public.business_inbox (note_id) where note_id is not null;
create unique index if not exists business_inbox_claim_once on public.business_inbox (business_id, claim_id) where claim_id is not null;
create index if not exists business_inbox_claim_idx on public.business_inbox (claim_id);
create index if not exists business_inbox_kind_idx on public.business_inbox (business_id, kind, created_at desc);

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind = any (array['board_mention', 'board_reply', 'board_answer',
  'board_request', 'board_approved', 'board_invite', 'board_report', 'business_mention', 'business_claim']));

-- ---------- helpers ----------
create or replace function private.wire_token() returns text
language sql volatile set search_path = '' as $$
  select replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
$$;
create or replace function private.wire_hash(p text) returns text
language sql immutable set search_path = '' as $$
  select encode(sha256(convert_to(coalesce(p, ''), 'UTF8')), 'hex');
$$;

create or replace function private.wire_free_mail(p_domain text) returns boolean
language sql immutable set search_path = '' as $$
  select lower(coalesce(p_domain, '')) ~ '^(gmail\.com|googlemail\.com|yahoo\.[a-z.]+|ymail\.com|hotmail\.[a-z.]+|outlook\.[a-z.]+|live\.[a-z.]+|msn\.com|icloud\.com|me\.com|mac\.com|aol\.com|proton\.me|protonmail\.com|pm\.me|gmx\.[a-z.]+|mail\.com|yandex\.[a-z.]+|zoho\.com|fastmail\.[a-z.]+|hey\.com|qq\.com|163\.com|naver\.com|docomo\.ne\.jp|ezweb\.ne\.jp|softbank\.ne\.jp|xtra\.co\.nz)$';
$$;

-- Does the sending domain belong to one of the business's own links (its website, say)?
create or replace function private.wire_domain_matches(p_domain text, p_business uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select not private.wire_free_mail(p_domain) and exists (
    select 1 from public.businesses b, jsonb_array_elements(case when jsonb_typeof(b.links) = 'array' then b.links else '[]'::jsonb end) l(v),
      lateral (select lower(regexp_replace(substring(l.v->>'url' from '^[a-zA-Z]+://([^/:?#]+)'), '^www\.', '')) as host) x
    where b.id = p_business and x.host is not null and x.host <> ''
      and (x.host = lower(p_domain) or x.host like '%.' || lower(p_domain) or lower(p_domain) like '%.' || x.host));
$$;

create or replace function private.wire_biz_member(p_business uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.business_members where business_id = p_business and profile_id = (select auth.uid()));
$$;

-- An inbox item for a Say more note, when the promo has a business. Notes on unclaimed promos wait for the claim.
create or replace function private.wire_note_to_inbox(p_note uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.business_inbox (business_id, kind, promo_id, note_id, from_profile, excerpt, created_at)
  select p.business_id, 'wire_note', p.id, n.id, n.profile_id, left(n.body, 280), n.at
  from public.wire_notes n join public.wire_promos p on p.id = n.promo_id
  where n.id = p_note and p.business_id is not null and n.hidden_at is null
  on conflict do nothing;
$$;

create or replace function private.wire_note_inbox_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.wire_note_to_inbox(new.id);
  return new;
end $$;
drop trigger if exists wire_notes_to_inbox on public.wire_notes;
create trigger wire_notes_to_inbox after insert on public.wire_notes for each row execute function private.wire_note_inbox_trg();

-- Puts a claim in front of the business's admins and tells them in Updates.
create or replace function private.wire_claim_to_inbox(p_claim uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.wire_claims; a uuid; s public.wire_senders;
begin
  select * into c from public.wire_claims where id = p_claim;
  select * into s from public.wire_senders where id = c.sender_id;
  insert into public.business_inbox (business_id, kind, claim_id, from_profile, excerpt)
  values (c.business_id, 'wire_claim', c.id, c.claimant, s.address) on conflict do nothing;
  if not found then return; end if;
  for a in select profile_id from public.business_members where business_id = c.business_id and role = 'admin' loop
    if a is distinct from c.claimant then
      insert into public.notifications (profile_id, kind, actor, business_id) values (a, 'business_claim', c.claimant, c.business_id);
    end if;
  end loop;
end $$;

-- Attaches the sender to the business and publishes its unclaimed promos there.
create or replace function private.wire_claim_apply(p_claim uuid, p_by uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.wire_claims; n uuid;
begin
  select * into c from public.wire_claims where id = p_claim for update;
  if c.status = 'approved' then return; end if;
  update public.wire_claims set status = 'approved', decided_by = coalesce(decided_by, p_by), decided_at = coalesce(decided_at, now()) where id = p_claim;
  update public.wire_senders set business_id = c.business_id, status = case when status = 'blocked' then status else 'remembered' end,
    decided_by = coalesce(p_by, decided_by), decided_at = now(), claim_token_hash = null, claim_token_expires_at = null
  where id = c.sender_id;
  update public.wire_promos set business_id = c.business_id, claim_id = c.id, claimed_at = now(),
    state = case when state = 'unclaimed' then 'published' else state end, updated_at = now()
  where sender_id = c.sender_id and business_id is null;
  for n in select w.id from public.wire_notes w join public.wire_promos p on p.id = w.promo_id where p.claim_id = c.id loop
    perform private.wire_note_to_inbox(n);
  end loop;
  -- other open claims on the same sender lose
  update public.wire_claims set status = 'turned_down', decided_at = now(), decided_note = 'claimed by another business'
  where sender_id = c.sender_id and id <> c.id and status in ('waiting', 'needs_admin');
  insert into public.wire_audit (actor, action, target_kind, target_id, detail)
  values (p_by, 'claim_approved', 'sender', c.sender_id, jsonb_build_object('claim', c.id, 'business', c.business_id, 'claimant', c.claimant));
end $$;

-- Works out where a claim stands after anything changes.
create or replace function private.wire_claim_check(p_claim uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare c public.wire_claims; s public.wire_senders;
begin
  select * into c from public.wire_claims where id = p_claim;
  if c.status not in ('waiting', 'needs_admin') then return c.status; end if;
  select * into s from public.wire_senders where id = c.sender_id;
  if s.business_id is not null and s.business_id <> c.business_id then
    update public.wire_claims set status = 'turned_down', decided_at = now(), decided_note = 'already claimed' where id = p_claim;
    return 'turned_down';
  end if;
  if c.consent is null and exists (select 1 from public.business_members where business_id = c.business_id and profile_id = c.claimant and role = 'admin') then
    update public.wire_claims set consent = 'yes', consent_by = c.claimant, consent_at = now() where id = p_claim returning * into c;
  end if;
  if c.consent = 'no' then
    update public.wire_claims set status = 'turned_down', decided_by = c.consent_by, decided_at = now() where id = p_claim;
    return 'turned_down';
  end if;
  if c.method = 'admin' or (c.consent = 'yes' and c.inbox_proven_at is null and c.method = 'business') then
    update public.wire_claims set status = 'needs_admin' where id = p_claim;
    return 'needs_admin';
  end if;
  if c.consent = 'yes' and c.inbox_proven_at is not null then
    if private.wire_domain_matches(s.domain, c.business_id) then
      perform private.wire_claim_apply(p_claim, null);
      return 'approved';
    end if;
    update public.wire_claims set status = 'needs_admin' where id = p_claim;
    return 'needs_admin';
  end if;
  return 'waiting';
end $$;

-- ---------- claiming, for members ----------
-- The claim page for an unclaimed sender. p_token: the code from the approval email, if they came from it.
create or replace function public.wire_claim_page(p_sender uuid, p_token text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); s public.wire_senders;
begin
  if uid is null then raise exception 'not signed in'; end if;
  select * into s from public.wire_senders where id = p_sender;
  if s.id is null or s.status = 'blocked' then return null; end if;
  return jsonb_build_object(
    'id', s.id, 'name', coalesce(s.display_name, s.domain), 'domain', s.domain,
    'address', case when p_token is not null and s.claim_token_hash = private.wire_hash(p_token) and s.claim_token_expires_at > now() then s.address end,
    'token_ok', p_token is not null and s.claim_token_hash = private.wire_hash(p_token) and s.claim_token_expires_at > now(),
    'free_mail', private.wire_free_mail(s.domain),
    'claimed', s.business_id is not null,
    'business', (select jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle) from public.businesses b where b.id = s.business_id),
    'promos', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'title', p.title, 'published_at', p.published_at,
        'into_it', (select count(*) from public.wire_reactions r where r.promo_id = p.id and r.reaction = 'into_it'),
        'notes', (select count(*) from public.wire_notes n where n.promo_id = p.id and n.hidden_at is null)) order by p.published_at desc)
      from public.wire_promos p where p.sender_id = s.id and p.state = 'unclaimed' and p.audience = 'open'), '[]'::jsonb),
    'mine', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'status', c.status, 'method', c.method, 'created_at', c.created_at,
        'inbox_proven', c.inbox_proven_at is not null, 'consent', c.consent, 'email_sent', c.email_sent_at is not null,
        'business', (select jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle) from public.businesses b where b.id = c.business_id))
        order by c.created_at desc)
      from public.wire_claims c where c.sender_id = s.id and c.claimant = uid), '[]'::jsonb));
end $$;

-- Start a claim. p_method: token (came from the approval email), email (send a link to the sending address),
-- business (ask the business's admins to vouch) or admin (ask Familiar Strangers). p_terms: the tick box.
create or replace function public.wire_claim_start(p_sender uuid, p_business uuid, p_method text, p_terms boolean,
  p_note text default null, p_token text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); s public.wire_senders; v uuid; st text; is_adm boolean;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if not coalesce(p_terms, false) then raise exception 'terms'; end if;
  if p_method not in ('token', 'email', 'business', 'admin') then raise exception 'bad method'; end if;
  select * into s from public.wire_senders where id = p_sender for update;
  if s.id is null or s.status = 'blocked' then raise exception 'not available'; end if;
  if s.business_id is not null then raise exception 'already claimed'; end if;
  if not exists (select 1 from public.businesses where id = p_business) then raise exception 'no business'; end if;
  is_adm := exists (select 1 from public.business_members where business_id = p_business and profile_id = uid and role = 'admin');
  if p_method = 'business' and is_adm then raise exception 'you are an admin'; end if;
  if p_method = 'token' and not (p_token is not null and s.claim_token_hash = private.wire_hash(p_token) and s.claim_token_expires_at > now()) then
    raise exception 'link expired';
  end if;
  if (select count(*) from public.wire_claims where claimant = uid and created_at > now() - interval '1 day') >= 5 then raise exception 'slow down'; end if;
  if exists (select 1 from public.wire_claims where sender_id = p_sender and business_id = p_business and status in ('waiting', 'needs_admin')) then
    raise exception 'already waiting';
  end if;
  insert into public.wire_claims (sender_id, business_id, claimant, method, note, terms_at, inbox_proven_at, inbox_proven_by, email_due_at)
  values (p_sender, p_business, uid, p_method, nullif(left(trim(coalesce(p_note, '')), 1000), ''), now(),
    case when p_method = 'token' then now() end, case when p_method = 'token' then 'token' end,
    case when p_method = 'email' then now() end)
  returning id into v;
  if p_method = 'token' then
    update public.wire_senders set claim_token_hash = null, claim_token_expires_at = null where id = p_sender;
  end if;
  insert into public.wire_audit (actor, action, target_kind, target_id, detail)
  values (uid, 'claim_start', 'sender', p_sender, jsonb_build_object('claim', v, 'business', p_business, 'method', p_method));
  if not is_adm and p_method <> 'admin' then perform private.wire_claim_to_inbox(v); end if;
  st := private.wire_claim_check(v);
  return jsonb_build_object('id', v, 'status', st);
end $$;

-- The confirm link we email to the sending address. Anyone holding the link proves they read that inbox,
-- so it works signed out too. Each link works once and lasts 7 days.
create or replace function public.wire_claim_confirm(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c public.wire_claims; st text;
begin
  select * into c from public.wire_claims where token_hash = private.wire_hash(p_token) for update;
  if c.id is null or c.token_expires_at < now() then return jsonb_build_object('ok', false); end if;
  update public.wire_claims set inbox_proven_at = now(), inbox_proven_by = 'email', token_hash = null, token_expires_at = null where id = c.id;
  insert into public.wire_audit (actor, action, target_kind, target_id, detail)
  values ((select auth.uid()), 'claim_confirmed', 'sender', c.sender_id, jsonb_build_object('claim', c.id));
  st := private.wire_claim_check(c.id);
  return jsonb_build_object('ok', true, 'status', st, 'business', (select name from public.businesses where id = c.business_id));
end $$;

-- "This isn't us, take these down", from the approval email's link: takes the sender's promos down and blocks them.
create or replace function public.wire_claim_not_us(p_sender uuid, p_token text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare s public.wire_senders;
begin
  select * into s from public.wire_senders where id = p_sender for update;
  if s.id is null or p_token is null or s.claim_token_hash is distinct from private.wire_hash(p_token) or s.claim_token_expires_at < now() then
    raise exception 'link expired';
  end if;
  update public.wire_promos set state = 'taken_down', taken_down_at = now(), taken_down_reason = 'sender: not us', updated_at = now()
  where sender_id = s.id and business_id is null and state in ('unclaimed', 'draft');
  update public.wire_senders set status = 'blocked', decided_at = now(), claim_token_hash = null, claim_token_expires_at = null where id = s.id;
  update public.wire_claims set status = 'turned_down', decided_at = now(), decided_note = 'sender said not us' where sender_id = s.id and status in ('waiting', 'needs_admin');
  insert into public.wire_audit (actor, action, target_kind, target_id, detail) values ((select auth.uid()), 'sender_not_us', 'sender', s.id, null);
  return true;
end $$;

create or replace function public.wire_claim_withdraw(p_claim uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.wire_claims set status = 'withdrawn', decided_at = now(), token_hash = null
  where id = p_claim and claimant = (select auth.uid()) and status in ('waiting', 'needs_admin');
  if not found then raise exception 'not yours'; end if;
end $$;

-- A business's admins answer a claim in their inbox: "Yes, they're ours" or "Not ours".
create or replace function public.wire_claim_answer(p_claim uuid, p_yes boolean)
returns text language plpgsql security definer set search_path = '' as $$
declare c public.wire_claims; uid uuid := (select auth.uid());
begin
  select * into c from public.wire_claims where id = p_claim;
  if c.id is null or not private.is_biz_admin(c.business_id) then raise exception 'admins only'; end if;
  if c.status not in ('waiting', 'needs_admin') then return c.status; end if;
  update public.wire_claims set consent = case when p_yes then 'yes' else 'no' end, consent_by = uid, consent_at = now() where id = p_claim;
  update public.business_inbox set handled_at = now(), handled_by = uid where claim_id = p_claim and business_id = c.business_id and handled_at is null;
  insert into public.wire_audit (actor, action, target_kind, target_id, detail)
  values (uid, case when p_yes then 'claim_vouched' else 'claim_refused' end, 'sender', c.sender_id, jsonb_build_object('claim', c.id));
  return private.wire_claim_check(p_claim);
end $$;

-- ---------- claims, for Tim ----------
create or replace function public.admin_wire_claims(p_status text default 'needs_admin', p_before timestamptz default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'needs_admin', (select count(*) from public.wire_claims where status = 'needs_admin'),
    'waiting', (select count(*) from public.wire_claims where status = 'waiting'),
    'items', coalesce((select jsonb_agg(x order by (x->>'created_at')::timestamptz desc) from (
      select jsonb_build_object('id', c.id, 'status', c.status, 'method', c.method, 'created_at', c.created_at, 'note', c.note,
        'inbox_proven_by', c.inbox_proven_by, 'consent', c.consent,
        'consent_by', (select trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) from public.profiles p where p.id = c.consent_by),
        'sender', jsonb_build_object('id', s.id, 'address', s.address, 'name', s.display_name, 'domain', s.domain, 'free_mail', private.wire_free_mail(s.domain)),
        'domain_matches', private.wire_domain_matches(s.domain, c.business_id),
        'business', jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle, 'links', b.links, 'created_at', b.created_at),
        'claimant', (select jsonb_build_object('id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'handle', p.handle)
                     from public.profiles p where p.id = c.claimant),
        'promos', (select count(*) from public.wire_promos q where q.sender_id = s.id and q.business_id is null and q.state <> 'taken_down'),
        'decided_note', c.decided_note) x
      from public.wire_claims c join public.wire_senders s on s.id = c.sender_id join public.businesses b on b.id = c.business_id
      where (p_status = 'all' or c.status = p_status) and (p_before is null or c.created_at < p_before)
      order by c.created_at desc limit 50) q), '[]'::jsonb));
end $$;

create or replace function public.admin_wire_claim_decide(p_claim uuid, p_yes boolean, p_note text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare c public.wire_claims; uid uuid := (select auth.uid());
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  select * into c from public.wire_claims where id = p_claim for update;
  if c.id is null then raise exception 'no claim'; end if;
  if c.status not in ('waiting', 'needs_admin') then return c.status; end if;
  update public.wire_claims set decided_by = uid, decided_at = now(), decided_note = nullif(left(trim(coalesce(p_note, '')), 1000), '') where id = p_claim;
  if p_yes then
    if exists (select 1 from public.wire_senders where id = c.sender_id and business_id is not null and business_id <> c.business_id) then raise exception 'already claimed'; end if;
    perform private.wire_claim_apply(p_claim, uid);
    return 'approved';
  end if;
  update public.wire_claims set status = 'turned_down' where id = p_claim;
  insert into public.wire_audit (actor, action, target_kind, target_id, detail)
  values (uid, 'claim_turned_down', 'sender', c.sender_id, jsonb_build_object('claim', c.id, 'note', p_note));
  return 'turned_down';
end $$;

-- ---------- emails (service role only) ----------
-- Claim confirm emails to send. Makes a fresh link each time, so a retry sends a link that works.
create or replace function public.wire_claim_emails_due(lim integer default 20)
returns table (claim_id uuid, address text, business text, claimant text, token text, locale text)
language plpgsql security definer set search_path = '' as $$
declare r record; tk text;
begin
  for r in select c.id, s.address, b.name as bname, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as cname, p.locale as loc
           from public.wire_claims c join public.wire_senders s on s.id = c.sender_id join public.businesses b on b.id = c.business_id
           left join public.profiles p on p.id = c.claimant
           where c.email_due_at <= now() and c.email_sent_at is null and c.status = 'waiting'
           order by c.email_due_at limit lim for update of c skip locked loop
    tk := private.wire_token();
    update public.wire_claims set token_hash = private.wire_hash(tk), token_expires_at = now() + interval '7 days', email_due_at = now() + interval '10 minutes' where id = r.id;
    claim_id := r.id; address := r.address; business := r.bname; claimant := r.cname; token := tk; locale := r.loc;
    return next;
  end loop;
end $$;
create or replace function public.wire_claim_email_sent(p_claim uuid, p_resend_id text)
returns void language sql security definer set search_path = '' as $$
  update public.wire_claims set email_sent_at = now(), email_id = left(p_resend_id, 100), email_due_at = null where id = p_claim;
$$;
create or replace function public.wire_claim_email_retry(p_claim uuid)
returns void language sql security definer set search_path = '' as $$
  update public.wire_claims set email_due_at = now() + interval '15 minutes' where id = p_claim and email_sent_at is null;
$$;

-- The one approval email per remembered sender (Tim, 6 Dec), with its claim link. The link lasts 30 days.
create or replace function public.wire_approval_emails_due(lim integer default 20)
returns table (sender_id uuid, address text, name text, title text, token text)
language plpgsql security definer set search_path = '' as $$
declare r record; tk text;
begin
  for r in select s.id, s.address, coalesce(s.display_name, s.domain) as nm,
             (select p.title from public.wire_promos p where p.sender_id = s.id and p.state in ('published', 'unclaimed') order by p.published_at desc limit 1) as ttl
           from public.wire_senders s
           where s.approval_email_due_at <= now() and s.approval_email_at is null and s.status = 'remembered'
           order by s.approval_email_due_at limit lim for update of s skip locked loop
    tk := private.wire_token();
    update public.wire_senders set claim_token_hash = case when business_id is null then private.wire_hash(tk) end,
      claim_token_expires_at = case when business_id is null then now() + interval '30 days' end,
      approval_email_due_at = now() + interval '10 minutes' where id = r.id;
    sender_id := r.id; address := r.address; name := r.nm; title := r.ttl; token := tk;
    return next;
  end loop;
end $$;
create or replace function public.wire_approval_email_sent(p_sender uuid, p_resend_id text)
returns void language sql security definer set search_path = '' as $$
  update public.wire_senders set approval_email_at = now(), approval_email_id = left(p_resend_id, 100), approval_email_due_at = null where id = p_sender;
$$;
create or replace function public.wire_approval_email_retry(p_sender uuid)
returns void language sql security definer set search_path = '' as $$
  update public.wire_senders set approval_email_due_at = now() + interval '15 minutes' where id = p_sender and approval_email_at is null;
$$;

-- ---------- business inbox ----------
drop function if exists public.business_inbox(uuid, text);
create or replace function public.business_inbox(p_business uuid, p_status text default 'new', p_kind text default 'all')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if not private.is_biz_admin(p_business) then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'new', (select count(*) from public.business_inbox where business_id = p_business and handled_at is null),
    'handled', (select count(*) from public.business_inbox where business_id = p_business and handled_at is not null),
    'kinds', (select jsonb_build_object(
        'wire_note', count(*) filter (where kind = 'wire_note'), 'wire_claim', count(*) filter (where kind = 'wire_claim'),
        'board_mention', count(*) filter (where kind = 'board_mention'))
      from public.business_inbox where business_id = p_business and handled_at is null),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'kind', i.kind, 'created_at', i.created_at, 'excerpt', case when i.kind = 'wire_claim' then null else i.excerpt end,
        'board_id', i.board_id, 'board', bd.name, 'post_id', i.post_id, 'reply_id', i.reply_id, 'post', p.title,
        'can_open', exists (select 1 from public.board_members m where m.board_id = i.board_id and m.profile_id = uid),
        'from', jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', f.handle,
                  'roles', f.roles, 'company', f.company, 'city', f.city, 'avatar_path', f.avatar_path),
        'promo', case when i.promo_id is not null then jsonb_build_object('id', wp.id, 'title', wp.title) end,
        'note', case when i.note_id is not null then jsonb_build_object('body', wn.body, 'also_into_it', wn.also_into_it, 'track', wn.track,
                  'track_label', (select x->>'label' from jsonb_array_elements(wp.blocks) with ordinality t(x, k)
                                  where x->>'type' = 'track' order by k offset greatest(coalesce(wn.track, 0) - 1, 0) limit 1),
                  'hidden', wn.hidden_at is not null) end,
        'claim', case when i.claim_id is not null then jsonb_build_object('id', wc.id, 'status', wc.status, 'address', ws.address,
                  'inbox_proven', wc.inbox_proven_at is not null, 'consent', wc.consent,
                  'promos', (select count(*) from public.wire_promos q where q.sender_id = wc.sender_id and q.business_id is null and q.state <> 'taken_down')) end,
        'handled_at', i.handled_at,
        'handled_by', case when i.handled_by is not null then jsonb_build_object('name', trim(coalesce(h.first_name, '') || ' ' || coalesce(h.last_name, '')), 'handle', h.handle) end,
        'notes', coalesce((select jsonb_agg(jsonb_build_object('body', n.body, 'created_at', n.created_at,
                    'by', trim(coalesce(na.first_name, '') || ' ' || coalesce(na.last_name, '')), 'handle', na.handle) order by n.created_at)
                  from public.business_inbox_notes n left join public.profiles na on na.id = n.author where n.item_id = i.id), '[]'::jsonb))
        order by i.created_at desc)
      from public.business_inbox i
      left join public.boards bd on bd.id = i.board_id
      left join public.board_posts p on p.id = i.post_id
      left join public.profiles f on f.id = i.from_profile
      left join public.profiles h on h.id = i.handled_by
      left join public.wire_promos wp on wp.id = i.promo_id
      left join public.wire_notes wn on wn.id = i.note_id
      left join public.wire_claims wc on wc.id = i.claim_id
      left join public.wire_senders ws on ws.id = wc.sender_id
      where i.business_id = p_business
        and (p_kind = 'all' or i.kind = p_kind)
        and (p_status = 'all' or (p_status = 'handled') = (i.handled_at is not null))), '[]'::jsonb));
end $$;

-- ---------- sender stats (the business's admins and team) ----------
-- Per promo numbers. Each member counts once per promo for each number.
create or replace function private.wire_promo_numbers(p_promo uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'reached', (select count(*) from public.wire_reach where promo_id = p_promo),
    'opened', (select count(distinct profile_id) from public.wire_events where promo_id = p_promo and kind = 'opened'),
    'played', (select count(distinct profile_id) from public.wire_events where promo_id = p_promo and kind = 'played'),
    'downloaded', (select count(distinct profile_id) from public.wire_events where promo_id = p_promo and kind = 'downloaded'),
    'clicked', (select count(distinct profile_id) from public.wire_events where promo_id = p_promo and kind = 'clicked'),
    'shared', (select count(distinct profile_id) from public.wire_events where promo_id = p_promo and kind = 'shared'),
    'into_it', (select count(*) from public.wire_reactions where promo_id = p_promo and reaction = 'into_it'),
    'not_for_me', (select count(*) from public.wire_reactions where promo_id = p_promo and reaction = 'not_for_me'),
    'notes', (select count(*) from public.wire_notes where promo_id = p_promo and hidden_at is null));
$$;

-- All promos. p_sort: published_at, title, reached, opened, played, clicked, into_it, notes; p_dir: asc or desc.
-- p_filters is there for the later analytics round (Tim, 6 Dec); today it reads 'audience' (open or limited).
create or replace function public.wire_sender_stats(p_business uuid, p_from timestamptz default null, p_to timestamptz default null,
  p_sort text default 'published_at', p_dir text default 'desc', p_limit integer default 20, p_offset integer default 0, p_filters jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare srt text := case when p_sort in ('published_at', 'title', 'reached', 'opened', 'played', 'clicked', 'into_it', 'notes') then p_sort else 'published_at' end;
  asc_ boolean := lower(coalesce(p_dir, 'desc')) = 'asc'; out jsonb;
begin
  if not (private.wire_biz_member(p_business) or private.is_admin()) then raise exception 'team only'; end if;
  with ws as materialized (
    select p.id, p.title, p.published_at, p.state, p.audience, p.followers,
      p.claimed_at is not null and p.published_at < p.claimed_at as before_claim,
      coalesce((select jsonb_agg(g.name order by g.name) from public.wire_promo_groups pg join public.groups g on g.id = pg.group_id where pg.promo_id = p.id), '[]'::jsonb) as groups,
      private.wire_promo_numbers(p.id) as nums
    from public.wire_promos p
    where p.business_id = p_business and p.published_at is not null and p.state in ('published', 'unclaimed', 'taken_down')
      and (p_from is null or p.published_at >= p_from) and (p_to is null or p.published_at < p_to)
      and (p_filters->>'audience' is null or p.audience = p_filters->>'audience'))
  select jsonb_build_object(
    'total', (select count(*) from ws),
    'totals', (select jsonb_build_object('promos', count(*),
        'reached', coalesce(sum((nums->>'reached')::int), 0), 'opened', coalesce(sum((nums->>'opened')::int), 0),
        'played', coalesce(sum((nums->>'played')::int), 0), 'downloaded', coalesce(sum((nums->>'downloaded')::int), 0),
        'clicked', coalesce(sum((nums->>'clicked')::int), 0), 'into_it', coalesce(sum((nums->>'into_it')::int), 0),
        'not_for_me', coalesce(sum((nums->>'not_for_me')::int), 0), 'notes', coalesce(sum((nums->>'notes')::int), 0)) from ws),
    'rows', coalesce((select jsonb_agg(r order by k) from (
        select jsonb_build_object('id', id, 'title', title, 'published_at', published_at, 'state', state, 'audience', audience,
          'followers', followers, 'before_claim', before_claim, 'groups', groups) || nums as r,
          row_number() over (order by
            case when not asc_ and srt = 'published_at' then published_at end desc nulls last,
            case when asc_ and srt = 'published_at' then published_at end asc nulls last,
            case when not asc_ and srt = 'title' then lower(title) end desc,
            case when asc_ and srt = 'title' then lower(title) end asc,
            case when not asc_ and srt not in ('published_at', 'title') then (nums->>srt)::int end desc,
            case when asc_ and srt not in ('published_at', 'title') then (nums->>srt)::int end asc,
            published_at desc, id) as k
        from ws order by k
        limit least(greatest(coalesce(p_limit, 20), 1), 100) offset greatest(coalesce(p_offset, 0), 0)) q), '[]'::jsonb),
    'followers', (select count(*) from public.business_follows where business_id = p_business)) into out;
  return out;
end $$;

-- One promo: totals, where it went (by route), tracks and links.
create or replace function public.wire_promo_stats(p_promo uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos;
begin
  select * into p from public.wire_promos where id = p_promo;
  if p.id is null or p.business_id is null or not (private.wire_biz_member(p.business_id) or private.is_admin()) then raise exception 'team only'; end if;
  return jsonb_build_object('id', p.id, 'title', p.title, 'published_at', p.published_at, 'state', p.state, 'audience', p.audience,
    'business_id', p.business_id, 'before_claim', p.claimed_at is not null and p.published_at < p.claimed_at,
    'numbers', private.wire_promo_numbers(p.id),
    'followers', (select count(*) from public.business_follows where business_id = p.business_id),
    'routes', coalesce((select jsonb_agg(jsonb_build_object('via', r.via, 'ref', r.via_ref,
        'label', case r.via when 'group' then (select name from public.groups where id = r.via_ref)
                            when 'person_follow' then (select trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')) from public.profiles where id = r.via_ref) end,
        'reached', r.n,
        'opened', (select count(distinct e.profile_id) from public.wire_events e join public.wire_reach x on x.promo_id = e.promo_id and x.profile_id = e.profile_id
                   where e.promo_id = p.id and e.kind = 'opened' and x.via = r.via and x.via_ref is not distinct from r.via_ref),
        'played', (select count(distinct e.profile_id) from public.wire_events e join public.wire_reach x on x.promo_id = e.promo_id and x.profile_id = e.profile_id
                   where e.promo_id = p.id and e.kind = 'played' and x.via = r.via and x.via_ref is not distinct from r.via_ref),
        'clicked', (select count(distinct e.profile_id) from public.wire_events e join public.wire_reach x on x.promo_id = e.promo_id and x.profile_id = e.profile_id
                   where e.promo_id = p.id and e.kind = 'clicked' and x.via = r.via and x.via_ref is not distinct from r.via_ref),
        'into_it', (select count(*) from public.wire_reactions w join public.wire_reach x on x.promo_id = w.promo_id and x.profile_id = w.profile_id
                   where w.promo_id = p.id and w.reaction = 'into_it' and x.via = r.via and x.via_ref is not distinct from r.via_ref))
        order by r.n desc)
      from (select via, via_ref, count(*) as n from public.wire_reach where promo_id = p.id group by via, via_ref) r), '[]'::jsonb),
    'tracks', coalesce((select jsonb_agg(jsonb_build_object('n', t.k, 'label', t.x->>'label',
        'played', (select count(distinct e.profile_id) from public.wire_events e where e.promo_id = p.id and e.kind = 'played' and e.ref = t.k::text),
        'downloaded', (select count(distinct e.profile_id) from public.wire_events e where e.promo_id = p.id and e.kind = 'downloaded' and e.ref = t.k::text),
        'notes', (select count(*) from public.wire_notes w where w.promo_id = p.id and w.track = t.k and w.hidden_at is null)) order by t.k)
      from (select row_number() over (order by k) as k, x from jsonb_array_elements(p.blocks) with ordinality a(x, k) where x->>'type' = 'track') t), '[]'::jsonb),
    'links', coalesce((select jsonb_agg(jsonb_build_object('url', l.ref, 'clicked', l.n) order by l.n desc)
      from (select ref, count(distinct profile_id) as n from public.wire_events where promo_id = p.id and kind = 'clicked' and ref is not null group by ref limit 50) l), '[]'::jsonb));
end $$;

-- The people who were into it, or who wrote a Say more note (names and profile line; never emails).
-- "Not for me" is never listed: it's a count only.
create or replace function public.wire_promo_people(p_promo uuid, p_kind text default 'into_it', p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; lim int := least(greatest(coalesce(p_limit, 50), 1), 500); off int := greatest(coalesce(p_offset, 0), 0);
begin
  select * into p from public.wire_promos where id = p_promo;
  if p.id is null or p.business_id is null or not (private.wire_biz_member(p.business_id) or private.is_admin()) then raise exception 'team only'; end if;
  if p_kind = 'notes' then
    return jsonb_build_object('total', (select count(*) from public.wire_notes where promo_id = p.id and hidden_at is null),
      'items', coalesce((select jsonb_agg(x order by (x->>'at')::timestamptz desc) from (
        select jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', f.handle,
          'roles', f.roles, 'company', f.company, 'city', f.city, 'avatar_path', f.avatar_path,
          'body', n.body, 'track', n.track, 'also_into_it', n.also_into_it, 'at', n.at,
          'item', (select jsonb_build_object('id', i.id, 'handled', i.handled_at is not null) from public.business_inbox i where i.note_id = n.id)) x
        from public.wire_notes n join public.profiles f on f.id = n.profile_id
        where n.promo_id = p.id and n.hidden_at is null order by n.at desc limit lim offset off) q), '[]'::jsonb));
  end if;
  return jsonb_build_object('total', (select count(*) from public.wire_reactions where promo_id = p.id and reaction = 'into_it'),
    'items', coalesce((select jsonb_agg(x order by (x->>'at')::timestamptz desc) from (
      select jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', f.handle,
        'roles', f.roles, 'company', f.company, 'city', f.city, 'avatar_path', f.avatar_path, 'at', r.at,
        'has_note', exists (select 1 from public.wire_notes n where n.promo_id = p.id and n.profile_id = r.profile_id and n.hidden_at is null)) x
      from public.wire_reactions r join public.profiles f on f.id = r.profile_id
      where r.promo_id = p.id and r.reaction = 'into_it' order by r.at desc limit lim offset off) q), '[]'::jsonb));
end $$;

-- Rows for the CSV exports, built into files in the browser. p_kind: summary, audience or reactions.
-- One promo (p_promo) or every promo in the date range. Up to 10,000 rows.
create or replace function public.wire_stats_export(p_business uuid, p_kind text, p_from timestamptz default null, p_to timestamptz default null, p_promo uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare ids uuid[];
begin
  if not (private.wire_biz_member(p_business) or private.is_admin()) then raise exception 'team only'; end if;
  select coalesce(array_agg(id order by published_at), '{}') into ids from public.wire_promos
  where business_id = p_business and published_at is not null and state in ('published', 'unclaimed', 'taken_down')
    and (p_promo is null or id = p_promo) and (p_from is null or published_at >= p_from) and (p_to is null or published_at < p_to);
  if p_kind = 'summary' then
    return coalesce((select jsonb_agg(jsonb_build_object('promo', p.title, 'sent', p.published_at, 'audience', p.audience, 'state', p.state) || private.wire_promo_numbers(p.id) order by p.published_at)
      from public.wire_promos p where p.id = any(ids)), '[]'::jsonb);
  elsif p_kind = 'audience' then
    return coalesce((select jsonb_agg(jsonb_build_object('promo', p.title, 'sent', p.published_at, 'route', r.via,
        'group', case when r.via = 'group' then (select name from public.groups where id = r.via_ref) end,
        'person', case when r.via = 'person_follow' then (select trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')) from public.profiles where id = r.via_ref) end,
        'reached', r.n,
        'opened', (select count(distinct e.profile_id) from public.wire_events e join public.wire_reach x on x.promo_id = e.promo_id and x.profile_id = e.profile_id
                   where e.promo_id = p.id and e.kind = 'opened' and x.via = r.via and x.via_ref is not distinct from r.via_ref),
        'into_it', (select count(*) from public.wire_reactions w join public.wire_reach x on x.promo_id = w.promo_id and x.profile_id = w.profile_id
                   where w.promo_id = p.id and w.reaction = 'into_it' and x.via = r.via and x.via_ref is not distinct from r.via_ref))
        order by p.published_at, r.n desc)
      from public.wire_promos p join (select promo_id, via, via_ref, count(*) as n from public.wire_reach where promo_id = any(ids) group by 1, 2, 3) r on r.promo_id = p.id), '[]'::jsonb);
  elsif p_kind = 'reactions' then
    return coalesce((select jsonb_agg(x order by x->>'at') from (
      select jsonb_build_object('promo', p.title, 'name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', f.handle,
        'roles', f.roles, 'company', f.company, 'city', f.city, 'reaction', 'into_it', 'track', null, 'note', null, 'at', r.at) x
      from public.wire_reactions r join public.wire_promos p on p.id = r.promo_id join public.profiles f on f.id = r.profile_id
      where r.promo_id = any(ids) and r.reaction = 'into_it'
      union all
      select jsonb_build_object('promo', p.title, 'name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', f.handle,
        'roles', f.roles, 'company', f.company, 'city', f.city, 'reaction', 'note', 'track', n.track, 'note', n.body, 'at', n.at)
      from public.wire_notes n join public.wire_promos p on p.id = n.promo_id join public.profiles f on f.id = n.profile_id
      where n.promo_id = any(ids) and n.hidden_at is null
      limit 10000) q), '[]'::jsonb);
  end if;
  raise exception 'bad kind';
end $$;

-- ---------- grants ----------
revoke all on function private.wire_token(), private.wire_hash(text), private.wire_free_mail(text), private.wire_domain_matches(text, uuid),
  private.wire_biz_member(uuid), private.wire_note_to_inbox(uuid), private.wire_note_inbox_trg(), private.wire_claim_to_inbox(uuid),
  private.wire_claim_apply(uuid, uuid), private.wire_claim_check(uuid), private.wire_promo_numbers(uuid) from public, anon, authenticated;

revoke all on function public.wire_claim_page(uuid, text), public.wire_claim_start(uuid, uuid, text, boolean, text, text),
  public.wire_claim_confirm(text), public.wire_claim_not_us(uuid, text), public.wire_claim_withdraw(uuid), public.wire_claim_answer(uuid, boolean),
  public.admin_wire_claims(text, timestamptz), public.admin_wire_claim_decide(uuid, boolean, text),
  public.wire_claim_emails_due(integer), public.wire_claim_email_sent(uuid, text), public.wire_claim_email_retry(uuid),
  public.wire_approval_emails_due(integer), public.wire_approval_email_sent(uuid, text), public.wire_approval_email_retry(uuid),
  public.business_inbox(uuid, text, text), public.wire_sender_stats(uuid, timestamptz, timestamptz, text, text, integer, integer, jsonb),
  public.wire_promo_stats(uuid), public.wire_promo_people(uuid, text, integer, integer),
  public.wire_stats_export(uuid, text, timestamptz, timestamptz, uuid) from public, anon, authenticated;

grant execute on function public.wire_claim_page(uuid, text), public.wire_claim_start(uuid, uuid, text, boolean, text, text),
  public.wire_claim_not_us(uuid, text), public.wire_claim_withdraw(uuid), public.wire_claim_answer(uuid, boolean),
  public.admin_wire_claims(text, timestamptz), public.admin_wire_claim_decide(uuid, boolean, text),
  public.business_inbox(uuid, text, text), public.wire_sender_stats(uuid, timestamptz, timestamptz, text, text, integer, integer, jsonb),
  public.wire_promo_stats(uuid), public.wire_promo_people(uuid, text, integer, integer),
  public.wire_stats_export(uuid, text, timestamptz, timestamptz, uuid) to authenticated;
-- The confirm link is opened by whoever reads the sending inbox, signed in or not.
grant execute on function public.wire_claim_confirm(text) to anon, authenticated;
grant execute on function public.wire_claim_emails_due(integer), public.wire_claim_email_sent(uuid, text), public.wire_claim_email_retry(uuid),
  public.wire_approval_emails_due(integer), public.wire_approval_email_sent(uuid, text), public.wire_approval_email_retry(uuid) to service_role;
