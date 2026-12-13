-- A work email is confirmed from its inbox (review fixes, ticket 51), 14 Dec 2026.
--
-- Before this, a work email was whatever a member typed: it made a work card face, linked them to a business, made
-- them findable by that address and by the business, matched them to mail sent from it (the News wire), and, until
-- ticket 34, changed what reached the address. Nobody proved the inbox was theirs.
--
-- How it works now
--   * public.work_emails holds only confirmed addresses. Every reader of a work email (card faces, member_work,
--     contact_emails, search, find_member, the business import, the News wire's sender match and domain suggestion,
--     business_network, the people filters) reads that table, so an address waiting to be confirmed does nothing
--     anywhere, without changing any of them.
--   * public.work_email_requests: an address waiting to be confirmed, with who added it (profile_id) and when
--     (created_at), the business, role and place it should take, the confirmed work email it would replace (an address
--     changed on an existing face), and when it was confirmed or withdrawn. Members read their own; nobody writes it
--     but the functions below.
--   * public.work_email_messages: each confirmation message (its link's token): when it was made and sent, when the
--     link was used, its 7-day expiry. Functions only.
--   * public.work_email_add(email, business, title, position, replaces): the one way an address is added. Every direct
--     write by a member goes through it too: private.work_email_door (a trigger, as the member) turns an insert into
--     work_emails into a request (nothing lands in the table), and a changed address on an existing face into a request
--     that replaces it once confirmed (the face keeps its old address meanwhile). So the old app keeps working while
--     the new one ships, and there is no way round. Trusted writers (functions, the service) pass straight through.
--   * private.work_email_send_one: makes one confirmation message, within the limits (private.work_email_limits: 3 an
--     address and 10 a member a day). Over the member's own limit the answer is 'limit' ("try again tomorrow").
--     An address someone else already holds (their sign-in email or a confirmed work email), or that has had its 3
--     messages today from others, gets a message that is made but never sent ('held'): the member's screen, answers
--     and counts are exactly as for any other address, so nobody learns anything about anyone.
--   * public.work_email_confirm(token): the link, opened signed in. Only the member who added the address, only once,
--     only within 7 days, and only while no other member holds the address (first to click wins; the other stays
--     waiting). Anything else answers 'dead', the same for every reason. Confirming carries the stops pressed on that
--     address to the member, as for a sign-in address.
--   * The email job: public.work_email_confirms_due() hands out what to send, asking the one check (kind
--     'work_email_confirm', transactional: nothing to a bounced, complained or stopped address, or for an account being
--     deleted); work_email_confirm_sent / _retry report back. The message carries the existing "stop all emails to
--     this address" link (email-stop), so a person can stop them.
--   * private.address_member (ticket 34) now finds a member by a confirmed work email too, after sign-in emails, so the
--     member's own settings, stops and holidays cover that address; carry_guest_stops and guest_stop_to_member use it
--     (the same answers as before for sign-in addresses).
--   * Work emails that exist today are kept as confirmed, recorded as confirmed_how = 'migration'. Making them all
--     confirm is one statement (in the report of ticket 51, not run here).
--
-- Nothing members call changes its arguments or the shape of its answer. Safe to run twice.

-- ---------- 1. the record on a confirmed work email ----------
alter table public.work_emails add column if not exists confirmed_at timestamptz not null default now();
alter table public.work_emails add column if not exists confirmed_how text not null default 'migration';
alter table public.work_emails alter column confirmed_how set default 'by_hand';   -- written by a trusted function
alter table public.work_emails drop constraint if exists work_emails_confirmed_how_check;
alter table public.work_emails add constraint work_emails_confirmed_how_check check (confirmed_how in ('link', 'migration', 'by_hand'));
-- members read these on their own rows; nobody but the functions writes them (no insert or update grant)
grant select (confirmed_at, confirmed_how) on public.work_emails to authenticated;

-- ---------- 2. waiting addresses and their messages ----------
create table if not exists public.work_email_requests (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,   -- who added it
  email text not null check (email = lower(email) and length(email) <= 200 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  business_id uuid references public.businesses(id) on delete set null,
  title text check (length(title) <= 120),
  position integer not null default 0,
  replaces uuid references public.work_emails(id) on delete set null,
  created_at timestamptz not null default now(),                                 -- when it was added
  confirmed_at timestamptz,
  withdrawn_at timestamptz,
  work_email_id uuid references public.work_emails(id) on delete set null
);
create index if not exists work_email_requests_profile_idx on public.work_email_requests (profile_id, created_at);
create index if not exists work_email_requests_business_idx on public.work_email_requests (business_id) where business_id is not null;
create index if not exists work_email_requests_replaces_idx on public.work_email_requests (replaces) where replaces is not null;
create index if not exists work_email_requests_work_email_idx on public.work_email_requests (work_email_id) where work_email_id is not null;
create unique index if not exists work_email_requests_one_waiting on public.work_email_requests (profile_id, email)
  where confirmed_at is null and withdrawn_at is null;
alter table public.work_email_requests enable row level security;
revoke all on public.work_email_requests from public, anon, authenticated;
drop policy if exists "own waiting work emails" on public.work_email_requests;
create policy "own waiting work emails" on public.work_email_requests for select to authenticated
  using (profile_id = (select auth.uid()));
grant select (id, email, business_id, title, position, replaces, created_at, confirmed_at, withdrawn_at)
  on public.work_email_requests to authenticated;

create table if not exists public.work_email_messages (
  token uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.work_email_requests(id) on delete cascade,
  email text not null,                     -- the address it goes to (the request's)
  held boolean not null default false,     -- made but never sent: the address is someone else's, or had its day's messages
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  resend_id text,
  used_at timestamptz,
  expires_at timestamptz not null default now() + interval '7 days'
);
create index if not exists work_email_messages_request_idx on public.work_email_messages (request_id);
create index if not exists work_email_messages_email_idx on public.work_email_messages (email, created_at);
create index if not exists work_email_messages_unsent_idx on public.work_email_messages (created_at) where sent_at is null and not held;
alter table public.work_email_messages enable row level security;   -- functions only
revoke all on public.work_email_messages from public, anon, authenticated;

-- one address, one member: an address confirmed by link is nobody else's (rows kept by this migration are left as
-- they were; the confirm step checks every row and sign-in email anyway)
create unique index if not exists work_emails_one_owner on public.work_emails (lower(email)) where confirmed_how = 'link';

-- a former member's waiting addresses and messages go with them
insert into private.former_member_rules (tbl, col, action, why) values
  ('public.work_email_requests', 'profile_id', 'delete', 'work emails they added that were never confirmed, and their messages')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 3. the kind of message ----------
insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about) values
  ('work_email_confirm', 'transactional', null, true, false, 'The link that confirms a work email, sent to that address. Blocks and deletion apply; it carries the stop-all link for the address.')
on conflict (kind) do update set class = excluded.class, consent_scope = excluded.consent_scope,
  default_on = excluded.default_on, follow_switch = excluded.follow_switch, about = excluded.about;

-- the limits, in one place
create or replace function private.work_email_limits(out per_address integer, out per_member integer)
language sql immutable set search_path = '' as $$ select 3, 10 $$;

-- ---------- 4. who an address belongs to (ticket 34's lookup, now with confirmed work emails) ----------
-- Sign-in emails first, then work emails (all confirmed: waiting ones live in work_email_requests).
create or replace function private.address_member(p_email text) returns uuid
language sql stable security definer set search_path to '' as $$
  select x.id from (
    select p.id, 1 as o from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = lower(trim(p_email))
    union all
    select p.id, 2 from public.work_emails w join public.profiles p on p.id = w.profile_id where lower(w.email) = lower(trim(p_email))
  ) x order by x.o limit 1;
$$;

-- carry the stops not yet carried, for one member (p_profile) or all of them; a member's address is now any address
-- address_member finds (body otherwise as in 20261212060651_may_send_check.sql)
create or replace function private.carry_guest_stops(p_profile uuid default null) returns integer
language plpgsql security definer set search_path to '' as $$
declare n integer;
begin
  with todo as (
    select s.email, s.sender_kind, s.sender_id, s.source, m.pid
    from public.guest_email_stops s
    cross join lateral (select private.address_member(s.email) as pid) m
    where s.carried_at is null and m.pid is not null and (p_profile is null or m.pid = p_profile)
    for update of s),
  ins as (
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    select t.pid, t.sender_kind, t.sender_id, 'invites', 'muted', null, case when t.source = 'complaint' then 'complaint' else 'email_link' end
    from todo t
    on conflict (profile_id, sender_kind, sender_id, kind) do nothing   -- a choice the member already made stands
    returning 1)
  update public.guest_email_stops s set carried_at = now()
  from todo t where s.email = t.email and s.sender_kind = t.sender_kind and s.sender_id = t.sender_id;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function private.guest_stop_to_member() returns trigger
language plpgsql security definer set search_path to '' as $$
declare pid uuid;
begin
  pid := private.address_member(new.email);
  if pid is not null then
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    values (pid, new.sender_kind, new.sender_id, 'invites', 'muted', null, case when new.source = 'complaint' then 'complaint' else 'email_link' end)
    on conflict (profile_id, sender_kind, sender_id, kind)
    do update set state = 'muted', until = null, source = excluded.source, updated_at = now();
    new.carried_at := now();
  end if;
  return new;
end $$;

-- ---------- 5. making a confirmation message ----------
create or replace function private.work_email_send_one(p_request uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare q record; lim record; mine int; mine_addr int; sent_addr int; owner uuid;
begin
  select * into q from public.work_email_requests where id = p_request;
  if q.id is null or q.confirmed_at is not null or q.withdrawn_at is not null then return jsonb_build_object('status', 'gone'); end if;
  select * into lim from private.work_email_limits();
  -- one at a time per address, so the counts hold
  perform pg_advisory_xact_lock(hashtextextended('work_email_addr:' || q.email, 0));
  select count(*), count(*) filter (where m.email = q.email) into mine, mine_addr
  from public.work_email_messages m join public.work_email_requests r on r.id = m.request_id
  where r.profile_id = q.profile_id and m.created_at > now() - interval '1 day';
  if mine >= lim.per_member or mine_addr >= lim.per_address then return jsonb_build_object('status', 'limit'); end if;
  select count(*) into sent_addr from public.work_email_messages m
  where m.email = q.email and not m.held and m.created_at > now() - interval '1 day';
  owner := private.address_member(q.email);
  insert into public.work_email_messages (request_id, email, held)
  values (q.id, q.email, (owner is not null and owner <> q.profile_id) or sent_addr >= lim.per_address);
  return jsonb_build_object('status', 'sent');
end $$;

-- ---------- 6. what members call ----------
-- Add an address (or change a face's address, with p_replaces): it waits, and one message goes to it.
-- Answers { id, status: 'sent' | 'limit' }, or { status: 'confirmed' } when it's already one of yours.
create or replace function public.work_email_add(p_email text, p_business uuid default null, p_title text default null,
  p_position integer default 0, p_replaces uuid default null) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); em text := lower(trim(coalesce(p_email, ''))); t text := nullif(trim(coalesce(p_title, '')), '');
  rid uuid;
begin
  if uid is null or not exists (select 1 from public.profiles p where p.id = uid and p.deleting_at is null and not coalesce(p.backoffice, false)) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  if length(em) > 200 or em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'not an email address' using errcode = '22023'; end if;
  if length(t) > 120 then raise exception 'role too long' using errcode = '22001'; end if;
  if p_replaces is not null and not exists (select 1 from public.work_emails w where w.id = p_replaces and w.profile_id = uid) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('work_email:' || uid::text, 0));
  if exists (select 1 from public.work_emails w where w.profile_id = uid and lower(w.email) = em) then
    return jsonb_build_object('status', 'confirmed'); end if;
  select r.id into rid from public.work_email_requests r
  where r.profile_id = uid and r.email = em and r.confirmed_at is null and r.withdrawn_at is null;
  if rid is null then
    insert into public.work_email_requests (profile_id, email, business_id, title, position, replaces)
    values (uid, em, p_business, t, coalesce(p_position, 0), p_replaces) returning id into rid;
  else
    update public.work_email_requests set business_id = p_business, title = t, position = coalesce(p_position, 0),
      replaces = coalesce(p_replaces, replaces) where id = rid;
  end if;
  return jsonb_build_object('id', rid) || private.work_email_send_one(rid);
end $$;

-- "Send it again": { status: 'sent' | 'limit' | 'gone' }
create or replace function public.work_email_send(p_request uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null or not exists (select 1 from public.work_email_requests r where r.id = p_request and r.profile_id = uid) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('work_email:' || uid::text, 0));
  return private.work_email_send_one(p_request);
end $$;

-- Remove a waiting address: its links stop working
create or replace function public.work_email_withdraw(p_request uuid) returns void
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  update public.work_email_requests set withdrawn_at = now()
  where id = p_request and profile_id = uid and confirmed_at is null and withdrawn_at is null;
end $$;

-- The link in the message, opened signed in. { status: 'confirmed', email, id } or { status: 'dead' } (the same for
-- a wrong, used, expired or withdrawn link, another member's link, or an address someone else holds).
create or replace function public.work_email_confirm(p_token uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); m record; q record; wid uuid; owner uuid;
  dead constant jsonb := '{"status": "dead"}';
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into m from public.work_email_messages where token = p_token for update;
  if m.token is null or m.held or m.used_at is not null or m.expires_at <= now() then return dead; end if;
  select * into q from public.work_email_requests where id = m.request_id for update;
  if q.profile_id is distinct from uid then return dead; end if;   -- someone else's link: left for its owner
  if q.confirmed_at is not null or q.withdrawn_at is not null
     or not exists (select 1 from public.profiles p where p.id = uid and p.deleting_at is null) then return dead; end if;
  perform pg_advisory_xact_lock(hashtextextended('work_email_addr:' || q.email, 0));
  owner := private.address_member(q.email);
  if owner is not null and owner <> uid then
    update public.work_email_messages set used_at = now() where token = p_token;   -- the request stays waiting
    return dead;
  end if;
  select w.id into wid from public.work_emails w where w.profile_id = uid and lower(w.email) = q.email;
  if wid is null and q.replaces is not null then
    update public.work_emails set email = q.email, confirmed_at = now(), confirmed_how = 'link'
    where id = q.replaces and profile_id = uid returning id into wid;
  end if;
  if wid is null then
    insert into public.work_emails (profile_id, email, business_id, title, position, confirmed_at, confirmed_how)
    values (uid, q.email, q.business_id, q.title, q.position, now(), 'link') returning id into wid;
  end if;
  update public.work_email_requests set confirmed_at = now(), work_email_id = wid where id = q.id;
  update public.work_email_messages set used_at = now() where request_id = q.id and used_at is null;
  -- the stops pressed on this address are now the member's own, as for a sign-in address
  update public.guest_email_stops set carried_at = null where email = q.email;
  perform private.carry_guest_stops(uid);
  return jsonb_build_object('status', 'confirmed', 'email', q.email, 'id', wid);
end $$;

-- ---------- 7. a member's own writes to work_emails go through work_email_add ----------
-- Runs as whoever wrote: a member (authenticated) is sent through the one function; functions and the service pass.
create or replace function private.work_email_door() returns trigger
language plpgsql security invoker set search_path to '' as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if tg_op = 'INSERT' then
    perform public.work_email_add(new.email, new.business_id, new.title, new.position, null);
    return null;   -- nothing lands until the inbox confirms
  end if;
  if lower(new.email) is distinct from lower(old.email) then
    perform public.work_email_add(new.email, new.business_id, new.title, new.position, old.id);
    new.email := old.email;   -- the face keeps its address until the new one is confirmed
  end if;
  return new;
end $$;
drop trigger if exists work_email_door on public.work_emails;
create trigger work_email_door before insert or update on public.work_emails
  for each row execute function private.work_email_door();

-- ---------- 8. the email job ----------
create or replace function public.work_email_confirms_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare r record; out jsonb := '[]'::jsonb;
begin
  for r in
    select m.token, m.email, q.profile_id, coalesce(p.locale, 'en') as locale
    from public.work_email_messages m
    join public.work_email_requests q on q.id = m.request_id
    join public.profiles p on p.id = q.profile_id
    where m.sent_at is null and not m.held and m.used_at is null and m.expires_at > now()
      and m.created_at > now() - interval '1 day' and q.confirmed_at is null and q.withdrawn_at is null
      and p.deleting_at is null   -- nothing goes out for an account being deleted
    order by m.created_at limit least(greatest(coalesce(lim, 20), 1), 50)
    for update of m skip locked
  loop
    update public.work_email_messages set sent_at = now() where token = r.token;
    -- the one check: nothing to a bounced, complained or stopped address, or for an account being deleted
    if not private.may_send(null, r.email, 'person', r.profile_id, 'work_email_confirm', 'email') then continue; end if;
    out := out || jsonb_build_object('token', r.token, 'email', r.email, 'locale', r.locale,
      'stop_all_token', private.guest_email_link(r.email, 'all', null));
  end loop;
  return out;
end $$;

create or replace function public.work_email_confirm_sent(p_token uuid, p_resend_id text) returns void
language sql security definer set search_path to '' as $$
  update public.work_email_messages set resend_id = p_resend_id where token = p_token;
$$;

create or replace function public.work_email_confirm_retry(p_token uuid) returns void
language sql security definer set search_path to '' as $$
  update public.work_email_messages set sent_at = null where token = p_token and used_at is null;
$$;

-- ---------- 9. who can call what ----------
revoke all on function private.work_email_limits(), private.address_member(text), private.carry_guest_stops(uuid),
  private.guest_stop_to_member(), private.work_email_send_one(uuid), private.work_email_door(),
  public.work_email_add(text, uuid, text, integer, uuid), public.work_email_send(uuid), public.work_email_withdraw(uuid),
  public.work_email_confirm(uuid), public.work_email_confirms_due(integer), public.work_email_confirm_sent(uuid, text),
  public.work_email_confirm_retry(uuid) from public, anon, authenticated;
grant execute on function public.work_email_add(text, uuid, text, integer, uuid), public.work_email_send(uuid),
  public.work_email_withdraw(uuid), public.work_email_confirm(uuid) to authenticated;
grant execute on function public.work_email_confirms_due(integer), public.work_email_confirm_sent(uuid, text),
  public.work_email_confirm_retry(uuid) to service_role;
