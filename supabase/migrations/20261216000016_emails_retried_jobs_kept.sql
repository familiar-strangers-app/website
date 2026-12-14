-- Emails are tried a set number of times and then listed as stuck; job answers are read and kept (review fixes,
-- tickets 16 and 17: B 12 and B 13), 14 Dec 2026.
--
-- Before this, none of the nine email queues counted its tries. A row claimed by a run that died was never sent
-- (invites, guest invites, confirms, work email confirms, thank-yous) or lost (event reminders); a News wire email
-- that kept failing was offered every 15 minutes for good. And every scheduled job's answer was thrown away: cron
-- records that its `select` ran, not what the edge function said, so "RESEND_API_KEY not set" or a failed deletion
-- every day looked the same as a good run.
--
-- Part 1, the ledger (ticket 16)
--   * private.email_tries: one row per email a queue handed out, by (kind, ref): invite (<event>:<profile>),
--     guest_invite (<id>), confirm and work_confirm (md5 of the token, never the token), thanks (<signup>),
--     cover_reminder (<week>:<kind>:<profile>), wire_approval (<sender>), wire_claim (<claim>), reminder
--     (<event>:<profile>). Columns: tries, last_try_at, next_try_at, last_error, gave_up_at, sent_at, and let_go_at
--     (a row the queue let go after a try: refused by the send check on a later try, a duplicate, a cover reminder no
--     longer needed; never counted as stuck).
--   * A try is counted when a *_due function hands a row out (so a run that dies still costs one). A row a *_due
--     claims and lets go inside itself (refused by the send check, a guest invite skipped as a duplicate, an invite with
--     no address or no sender) is not a try and gets no ledger row.
--   * A failure (the old *_retry, or the new email_failed) schedules the next try 1 minute, 10 minutes, 1 hour and
--     6 hours after the 1st to 4th failed try; the 5th sets gave_up_at. No *_due hands out a row that gave up, was
--     sent, has had 5 tries, or whose next try is still ahead. Each queue's own window still applies.
--   * Announcing: public.email_reporting_on('emails' | 'reminders') records, once, when a deployed function first said
--     it reports every result. Only for tries made after that moment: a handed-out row with no result 10 minutes on
--     comes back (and costs a try), for queues 1 to 5 instead of being claimed for good; and reminder_emails_due also
--     hands out claimed reminders that failed or died, while the event hasn't started. Before it, both behave as today.
--     The three lease queues (cover reminders, wire approvals, wire claims) keep their 10-minute lease.
--   * public.email_sent(kind, key, resend_id) and public.email_failed(kind, key, error): the results from the new
--     functions; the key holds the old function's argument names. The old *_sent and *_retry keep their arguments and go
--     through the same helper (with no error text). A second email_sent is harmless.
--   * Stuck = not sent, not let go, and gave up or last tried more than 12 hours ago (private.emails_stuck). A
--     reminder tried before 'reminders' was announced counts only if it gave up: the old function reports nothing.
--     last_error keeps no address, id or token, and at most 200 characters (private.email_error_clean).
-- Part 3, job answers (ticket 17)
--   * private.call_edge keeps each request id (private.job_calls), and before posting collects the answers that came
--     back for earlier calls (net._http_response, by id) into private.job_latest (one row per job) and
--     private.job_problems (one row per run of the same problem; kept 30 days). private.job_problem_of reads a body.
--     A call 2 minutes old (or older than its own timeout) with no answer is "no answer".
--   * public.job_health(): {ok, problems, jobs, stuck_emails}, counts and job names only. The alarm (owner, 15 Dec): a
--     job counts when it had 3 or more problem answers in the last 10 minutes, whatever their text and whatever its
--     latest answer, or when its latest answer is a problem first seen more than 10 minutes ago; so a single timeout
--     or 520 is a blip. It counts only for the first 2 hours of the job's present trouble (job_latest.trouble_since,
--     kept by job_record; trouble ends once a problem answer follows a fine one with under 3 problems in the 10
--     minutes before), then goes quiet. A stuck email counts for 2 hours after it became stuck. "job answers could
--     not be read" counts at once. Admin → Jobs shows everything. public.link_health() adds its
--     problems on production only (staging has no sending key and says "skipped" every minute).
--   * public.admin_jobs(): admins only (as admin_request_flags): each job's latest answer, problems and stuck emails
--     of the last 30 days, open failed deletions. Nothing about any member in it.
--   * The account-delete job calls with a 60-second timeout, so its daily answer is kept.
--
-- Every existing function keeps its name, arguments, result and grants (create or replace keeps grants). The bodies
-- are the live definitions (staging, 14 Dec) with only these changes. link_health is patched in place, as before.
-- This file runs no destructive statement; private.job_collect's body prunes rows older than 2 days (calls) and 30 days (problems).
-- Safe to run twice.

-- ---------- 1. the ledger ----------
create table if not exists private.email_tries (
  kind text not null,
  ref text not null,
  tries int not null default 0,
  last_try_at timestamptz,
  next_try_at timestamptz,
  last_error text,
  gave_up_at timestamptz,
  sent_at timestamptz,
  let_go_at timestamptz,
  primary key (kind, ref)
);
create index if not exists email_tries_open_idx on private.email_tries (last_try_at) where sent_at is null;
comment on table private.email_tries is 'Tickets 16: each email a *_due handed out, its tries and result. No member reads it.';

create table if not exists private.email_reporting (
  fn text primary key check (fn in ('emails', 'reminders')),
  since timestamptz not null default now()
);
comment on table private.email_reporting is 'Ticket 16: when a deployed edge function first said it reports every result (email_reporting_on).';

-- which deployed function sends a kind; an unknown kind is an error
create or replace function private.email_kind_fn(p_kind text) returns text
language plpgsql immutable set search_path = '' as $$
begin
  if p_kind in ('invite', 'guest_invite', 'confirm', 'work_confirm', 'thanks', 'cover_reminder', 'wire_approval', 'wire_claim') then return 'emails'; end if;
  if p_kind = 'reminder' then return 'reminders'; end if;
  raise exception 'unknown email kind %', p_kind using errcode = '22023';
end $$;

-- the ledger's ref for a kind, from the old function's argument names; a missing key is an error
create or replace function private.email_ref(p_kind text, p_key jsonb) returns text
language plpgsql stable set search_path = '' as $$
declare r text;
begin
  perform private.email_kind_fn(p_kind);
  r := case p_kind
    when 'invite' then (p_key ->> 'p_event')::uuid::text || ':' || (p_key ->> 'p_profile')::uuid::text
    when 'guest_invite' then (p_key ->> 'p_id')::uuid::text
    when 'confirm' then md5((p_key ->> 'p_token')::uuid::text)
    when 'work_confirm' then md5((p_key ->> 'p_token')::uuid::text)
    when 'thanks' then (p_key ->> 'p_signup')::uuid::text
    when 'cover_reminder' then to_char((p_key ->> 'p_week')::date, 'YYYY-MM-DD') || ':' || (p_key ->> 'p_kind') || ':' || (p_key ->> 'p_profile')::uuid::text
    when 'wire_approval' then (p_key ->> 'p_sender')::uuid::text
    when 'wire_claim' then (p_key ->> 'p_claim')::uuid::text
    when 'reminder' then (p_key ->> 'p_event')::uuid::text || ':' || (p_key ->> 'p_profile')::uuid::text
  end;
  if r is null then raise exception 'email %: a key is missing', p_kind using errcode = '22023'; end if;
  return r;
end $$;

-- an error as it may be kept: no address, id or token, at most 200 characters
create or replace function private.email_error_clean(p text) returns text
language sql immutable set search_path = '' as $$
  select case when p is null then null else left(
    regexp_replace(regexp_replace(regexp_replace(p,
      '[^\s@<>"''(),;:]+@[^\s@<>"''(),;:]+', '[address]', 'g'),
      '[0-9a-fA-F]{8}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{4}-?[0-9a-fA-F]{12}', '[id]', 'g'),
      '[A-Za-z0-9_-]{24,}', '[token]', 'g'), 200) end
$$;

-- may the queue hand this row out (nothing in the ledger stops it)
create or replace function private.email_due_ok(p_kind text, p_ref text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from private.email_tries t where t.kind = p_kind and t.ref = p_ref
    and (t.sent_at is not null or t.gave_up_at is not null or t.tries >= 5 or t.next_try_at > now()))
$$;

-- a row the queue already claimed comes back: tried after its function announced itself, no result, its time is up
create or replace function private.email_back(p_kind text, p_ref text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.email_tries t join private.email_reporting r on r.fn = private.email_kind_fn(p_kind)
    where t.kind = p_kind and t.ref = p_ref and t.last_try_at >= r.since and t.sent_at is null and t.gave_up_at is null
      and t.tries < 5 and t.next_try_at <= now())
$$;

-- a row handed out: one more try; no result in 10 minutes and it may come back
create or replace function private.email_try(p_kind text, p_ref text) returns void
language sql security definer set search_path = '' as $$
  insert into private.email_tries as t (kind, ref, tries, last_try_at, next_try_at)
  values (p_kind, p_ref, 1, now(), now() + interval '10 minutes')
  on conflict (kind, ref) do update set tries = t.tries + 1, last_try_at = now(), next_try_at = now() + interval '10 minutes', let_go_at = null;
$$;

-- a row tried before that the queue let go this time (refused, a duplicate, not needed): not stuck
create or replace function private.email_let_go(p_kind text, p_ref text) returns void
language sql security definer set search_path = '' as $$
  update private.email_tries set let_go_at = now() where kind = p_kind and ref = p_ref and sent_at is null;
$$;

-- a result: sent, or failed (the next try, or given up after the 5th). Returns when the row is next due (null: never).
create or replace function private.email_result(p_kind text, p_ref text, p_ok boolean, p_error text) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare nxt timestamptz;
begin
  if p_ok then
    insert into private.email_tries as t (kind, ref, tries, last_try_at, sent_at) values (p_kind, p_ref, 1, now(), now())
    on conflict (kind, ref) do update set sent_at = coalesce(t.sent_at, now()), next_try_at = null;
    return null;
  end if;
  insert into private.email_tries (kind, ref, tries, last_try_at) values (p_kind, p_ref, 1, now()) on conflict (kind, ref) do nothing;
  update private.email_tries t set
    last_error = coalesce(private.email_error_clean(p_error), t.last_error),
    next_try_at = case t.tries when 1 then now() + interval '1 minute' when 2 then now() + interval '10 minutes'
                               when 3 then now() + interval '1 hour' when 4 then now() + interval '6 hours' end,
    gave_up_at = case when t.tries >= 5 then now() end
  where t.kind = p_kind and t.ref = p_ref and t.sent_at is null and t.gave_up_at is null
  returning t.next_try_at into nxt;
  return nxt;
end $$;

-- a result for one row of a queue: the ledger, then the queue's own columns (as the old *_sent and *_retry wrote them;
-- a lease queue's failure is due again when the ledger says, or never once it gave up)
create or replace function private.email_mark(p_kind text, p_key jsonb, p_ok boolean, p_resend_id text, p_error text) returns void
language plpgsql security definer set search_path = '' as $$
declare ref text := private.email_ref(p_kind, p_key); nxt timestamptz;
begin
  nxt := private.email_result(p_kind, ref, p_ok, p_error);
  case p_kind
  when 'invite' then
    if p_ok then
      update public.event_invites set emailed_at = now(), resend_id = p_resend_id
      where event_id = (p_key ->> 'p_event')::uuid and profile_id = (p_key ->> 'p_profile')::uuid;
    else
      update public.event_invites set email_checked_at = null
      where event_id = (p_key ->> 'p_event')::uuid and profile_id = (p_key ->> 'p_profile')::uuid and emailed_at is null;
    end if;
  when 'guest_invite' then
    if p_ok then update public.guest_invites set emailed_at = now(), resend_id = p_resend_id where id = (p_key ->> 'p_id')::uuid;
    else update public.guest_invites set email_checked_at = null where id = (p_key ->> 'p_id')::uuid and emailed_at is null; end if;
  when 'confirm' then
    if p_ok then update public.email_confirms set resend_id = p_resend_id where token = (p_key ->> 'p_token')::uuid;
    else update public.email_confirms set sent_at = null where token = (p_key ->> 'p_token')::uuid and used_at is null; end if;
  when 'work_confirm' then
    if p_ok then update public.work_email_messages set resend_id = p_resend_id where token = (p_key ->> 'p_token')::uuid;
    else update public.work_email_messages set sent_at = null where token = (p_key ->> 'p_token')::uuid and used_at is null; end if;
  when 'thanks' then
    if p_ok then update public.signups set thanks_resend_id = p_resend_id where id = (p_key ->> 'p_signup')::uuid;
    else update public.signups set thanks_sent_at = null where id = (p_key ->> 'p_signup')::uuid and thanks_resend_id is null; end if;
  when 'cover_reminder' then
    if p_ok then
      update public.wire_cover_reminders set email_sent_at = now(), email_id = left(p_resend_id, 100)
      where week = (p_key ->> 'p_week')::date and kind = p_key ->> 'p_kind' and profile_id = (p_key ->> 'p_profile')::uuid;
    else
      update public.wire_cover_reminders set email_due_at = nxt
      where week = (p_key ->> 'p_week')::date and kind = p_key ->> 'p_kind' and profile_id = (p_key ->> 'p_profile')::uuid and email_sent_at is null;
    end if;
  when 'wire_approval' then
    if p_ok then
      update public.wire_senders set approval_email_at = now(), approval_email_id = left(p_resend_id, 100), approval_email_due_at = null
      where id = (p_key ->> 'p_sender')::uuid;
    else
      update public.wire_senders set approval_email_due_at = nxt where id = (p_key ->> 'p_sender')::uuid and approval_email_at is null;
    end if;
  when 'wire_claim' then
    if p_ok then
      update public.wire_claims set email_sent_at = now(), email_id = left(p_resend_id, 100), email_due_at = null where id = (p_key ->> 'p_claim')::uuid;
    else
      update public.wire_claims set email_due_at = nxt where id = (p_key ->> 'p_claim')::uuid and email_sent_at is null;
    end if;
  when 'reminder' then
    null;   -- reminders_sent holds the claim; the ledger holds the rest
  end case;
end $$;

revoke all on function private.email_kind_fn(text), private.email_ref(text, jsonb), private.email_error_clean(text),
  private.email_due_ok(text, text), private.email_back(text, text), private.email_try(text, text), private.email_let_go(text, text),
  private.email_result(text, text, boolean, text), private.email_mark(text, jsonb, boolean, text, text)
  from public, anon, authenticated;

-- ---------- 2. the results, from the new edge functions ----------
create or replace function public.email_sent(p_kind text, p_key jsonb, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark(p_kind, p_key, true, p_resend_id, null);
$$;
create or replace function public.email_failed(p_kind text, p_key jsonb, p_error text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark(p_kind, p_key, false, null, p_error);
$$;
create or replace function public.email_reporting_on(p_fn text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if p_fn is null or p_fn not in ('emails', 'reminders') then raise exception 'unknown function %', p_fn using errcode = '22023'; end if;
  insert into private.email_reporting (fn, since) values (p_fn, now()) on conflict (fn) do nothing;
end $$;
revoke all on function public.email_sent(text, jsonb, text), public.email_failed(text, jsonb, text), public.email_reporting_on(text)
  from public, anon, authenticated;
grant execute on function public.email_sent(text, jsonb, text), public.email_failed(text, jsonb, text), public.email_reporting_on(text)
  to service_role;

-- ---------- 3. the old results go through the same helper ----------
create or replace function public.invite_email_sent(p_event uuid, p_profile uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('invite', jsonb_build_object('p_event', p_event, 'p_profile', p_profile), true, p_resend_id, null);
$$;
create or replace function public.invite_email_retry(p_event uuid, p_profile uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('invite', jsonb_build_object('p_event', p_event, 'p_profile', p_profile), false, null, null);
$$;
create or replace function public.guest_invite_email_sent(p_id uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('guest_invite', jsonb_build_object('p_id', p_id), true, p_resend_id, null);
$$;
create or replace function public.guest_invite_email_retry(p_id uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('guest_invite', jsonb_build_object('p_id', p_id), false, null, null);
$$;
create or replace function public.confirm_email_sent(p_token uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('confirm', jsonb_build_object('p_token', p_token), true, p_resend_id, null);
$$;
create or replace function public.confirm_email_retry(p_token uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('confirm', jsonb_build_object('p_token', p_token), false, null, null);
$$;
create or replace function public.work_email_confirm_sent(p_token uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('work_confirm', jsonb_build_object('p_token', p_token), true, p_resend_id, null);
$$;
create or replace function public.work_email_confirm_retry(p_token uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('work_confirm', jsonb_build_object('p_token', p_token), false, null, null);
$$;
create or replace function public.signup_thanks_sent(p_signup uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('thanks', jsonb_build_object('p_signup', p_signup), true, p_resend_id, null);
$$;
create or replace function public.signup_thanks_retry(p_signup uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('thanks', jsonb_build_object('p_signup', p_signup), false, null, null);
$$;
create or replace function public.wire_cover_reminder_sent(p_week date, p_kind text, p_profile uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('cover_reminder', jsonb_build_object('p_week', p_week, 'p_kind', p_kind, 'p_profile', p_profile), true, p_resend_id, null);
$$;
create or replace function public.wire_cover_reminder_retry(p_week date, p_kind text, p_profile uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('cover_reminder', jsonb_build_object('p_week', p_week, 'p_kind', p_kind, 'p_profile', p_profile), false, null, null);
$$;
create or replace function public.wire_approval_email_sent(p_sender uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('wire_approval', jsonb_build_object('p_sender', p_sender), true, p_resend_id, null);
$$;
create or replace function public.wire_approval_email_retry(p_sender uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('wire_approval', jsonb_build_object('p_sender', p_sender), false, null, null);
$$;
create or replace function public.wire_claim_email_sent(p_claim uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('wire_claim', jsonb_build_object('p_claim', p_claim), true, p_resend_id, null);
$$;
create or replace function public.wire_claim_email_retry(p_claim uuid) returns void
language sql security definer set search_path = '' as $$
  select private.email_mark('wire_claim', jsonb_build_object('p_claim', p_claim), false, null, null);
$$;

-- ---------- 4. the queues: each row handed out is a try; the ledger can hold a row back or bring it back ----------
create or replace function public.invite_emails_due(lim integer default 40) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; sk text; sid uuid; ref text;
begin
  for r in
    select i.event_id, i.profile_id, i.invited_by, i.business_id, i.message, i.link_token,
           e.title, e.translations, e.starts_at, e.ends_at, e.timezone, e.venue, e.city,
           u.email, p.first_name, coalesce(p.locale, 'en') as locale
    from public.event_invites i
    join public.events e on e.id = i.event_id
    join public.profiles p on p.id = i.profile_id
    join auth.users u on u.id = i.profile_id
    where i.emailed_at is null
      and (i.email_checked_at is null or private.email_back('invite', i.event_id::text || ':' || i.profile_id::text))
      and private.email_due_ok('invite', i.event_id::text || ':' || i.profile_id::text)
      and i.created_at > now() - interval '2 days'
      and e.starts_at > now() and not coalesce(e.cancelled, false)
    order by i.created_at
    limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of i skip locked
  loop
    ref := r.event_id::text || ':' || r.profile_id::text;
    update public.event_invites set email_checked_at = now() where event_id = r.event_id and profile_id = r.profile_id;
    sk := case when r.business_id is not null then 'business' else 'person' end;
    sid := coalesce(r.business_id, r.invited_by);
    if sid is null or r.email is null or not private.can_email(r.profile_id, 'invites', sk, sid) then
      perform private.email_let_go('invite', ref);
      continue;
    end if;
    perform private.email_try('invite', ref);
    out := out || jsonb_build_object(
      'event_id', r.event_id, 'profile_id', r.profile_id, 'email', r.email, 'first_name', r.first_name, 'locale', r.locale,
      'from_name', coalesce(private.person_name(r.invited_by), (select name from public.businesses where id = r.business_id)),
      'business', (select name from public.businesses where id = r.business_id),
      'sender_name', case when sk = 'business' then (select name from public.businesses where id = sid) else private.person_name(sid) end,
      'message', r.message, 'link_token', r.link_token,
      'stop_token', private.email_link(r.profile_id, sk, sid, 'invites'),
      'title', coalesce(r.translations -> r.locale ->> 'title', r.title),
      'starts_at', r.starts_at, 'ends_at', r.ends_at, 'timezone', r.timezone, 'venue', r.venue, 'city', r.city);
  end loop;
  return out;
end $$;

create or replace function public.guest_invite_emails_due(lim integer default 40) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; sk text; sid uuid; em text; loc text; handed text[] := '{}';
begin
  for r in
    select gi.id, gi.event_id, gi.invited_by, gi.business_id, gi.message, gi.link_token,
           e.title, e.translations, e.starts_at, e.ends_at, e.timezone, e.venue, e.city, o.email, o.name
    from public.guest_invites gi
    join public.events e on e.id = gi.event_id
    join public.offline_contacts o on o.id = gi.offline_id
    where gi.emailed_at is null
      and (gi.email_checked_at is null or private.email_back('guest_invite', gi.id::text))
      and private.email_due_ok('guest_invite', gi.id::text)
      and gi.created_at > now() - interval '2 days'
      and e.starts_at > now() and not coalesce(e.cancelled, false)
    order by gi.created_at
    limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of gi skip locked
  loop
    update public.guest_invites set email_checked_at = now() where id = r.id;
    sk := case when r.business_id is not null then 'business' else 'person' end;
    sid := coalesce(r.business_id, r.invited_by);
    em := lower(trim(coalesce(r.email, '')));
    if sid is null then perform private.email_let_go('guest_invite', r.id::text); continue; end if;
    -- the one check: a member's address gets that member's own rules
    if not private.may_send(null, em, sk, sid, 'invites', 'email') then
      update public.guest_invites set email_held_at = now() where id = r.id;
      perform private.email_let_go('guest_invite', r.id::text);
      continue;
    end if;
    -- one email per address per event: skip if one went out already, or is going out in this run
    if (r.event_id::text || ' ' || em) = any(handed)
       or exists (select 1 from public.guest_invites x join public.offline_contacts xo on xo.id = x.offline_id
                  where x.event_id = r.event_id and x.id <> r.id and x.emailed_at is not null and lower(trim(xo.email)) = em) then
      perform private.email_let_go('guest_invite', r.id::text);
      continue;
    end if;
    handed := handed || (r.event_id::text || ' ' || em);
    loc := coalesce((select p.locale from public.profiles p where p.id = r.invited_by), 'en');
    perform private.email_try('guest_invite', r.id::text);
    out := out || jsonb_build_object(
      'guest_invite_id', r.id, 'event_id', r.event_id, 'email', em, 'first_name', split_part(trim(r.name), ' ', 1), 'locale', loc,
      'from_name', coalesce(private.person_name(r.invited_by), (select name from public.businesses where id = r.business_id)),
      'business', (select name from public.businesses where id = r.business_id),
      'sender_name', case when sk = 'business' then (select name from public.businesses where id = sid) else private.person_name(sid) end,
      'message', r.message, 'link_token', r.link_token,
      'stop_token', private.guest_email_link(em, sk, sid),
      'stop_all_token', private.guest_email_link(em, 'all', null),
      'title', coalesce(r.translations -> loc ->> 'title', r.title),
      'starts_at', r.starts_at, 'ends_at', r.ends_at, 'timezone', r.timezone, 'venue', r.venue, 'city', r.city);
  end loop;
  return out;
end $$;

create or replace function public.confirm_emails_due(lim integer default 40) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb;
begin
  for r in
    select c.token, c.profile_id, c.action, u.email, coalesce(p.locale, 'en') as locale
    from public.email_confirms c join auth.users u on u.id = c.profile_id join public.profiles p on p.id = c.profile_id
    where (c.sent_at is null or private.email_back('confirm', md5(c.token::text)))
      and c.resend_id is null and private.email_due_ok('confirm', md5(c.token::text))
      and c.used_at is null and c.expires_at > now() and c.created_at > now() - interval '1 day'
    order by c.created_at limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of c skip locked
  loop
    update public.email_confirms set sent_at = now() where token = r.token;
    -- the one check: nothing to a bounced or spam-marked address, or to an account being deleted
    if not private.may_send(r.profile_id, null, null, null, 'email_confirm', 'email') then
      perform private.email_let_go('confirm', md5(r.token::text));
      continue;
    end if;
    perform private.email_try('confirm', md5(r.token::text));
    out := out || jsonb_build_object('token', r.token, 'email', r.email, 'locale', r.locale, 'what', r.action->>'what',
      'sender', case r.action->>'sender_kind' when 'business' then (select name from public.businesses where id = (r.action->>'sender_id')::uuid)
                                             when 'person' then private.person_name((r.action->>'sender_id')::uuid) end);
  end loop;
  return out;
end $$;

create or replace function public.work_email_confirms_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb;
begin
  for r in
    select m.token, m.email, q.profile_id, coalesce(p.locale, 'en') as locale
    from public.work_email_messages m
    join public.work_email_requests q on q.id = m.request_id
    join public.profiles p on p.id = q.profile_id
    where (m.sent_at is null or private.email_back('work_confirm', md5(m.token::text)))
      and m.resend_id is null and private.email_due_ok('work_confirm', md5(m.token::text))
      and not m.held and m.used_at is null and m.expires_at > now()
      and m.created_at > now() - interval '1 day' and q.confirmed_at is null and q.withdrawn_at is null
      and p.deleting_at is null   -- nothing goes out for an account being deleted
    order by m.created_at limit least(greatest(coalesce(lim, 20), 1), 50)
    for update of m skip locked
  loop
    update public.work_email_messages set sent_at = now() where token = r.token;
    -- the one check: nothing to a bounced, complained or stopped address, or for an account being deleted
    if not private.may_send(null, r.email, 'person', r.profile_id, 'work_email_confirm', 'email') then
      perform private.email_let_go('work_confirm', md5(r.token::text));
      continue;
    end if;
    perform private.email_try('work_confirm', md5(r.token::text));
    out := out || jsonb_build_object('token', r.token, 'email', r.email, 'locale', r.locale,
      'stop_all_token', private.guest_email_link(r.email, 'all', null));
  end loop;
  return out;
end $$;

create or replace function public.signup_thanks_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; wait interval;
begin
  -- the delay from join_form_flood_brake (ticket 13): a sign-up is due once it is thanks_delay old
  select s.thanks_delay into wait from private.join_form_settings s where s.id;
  wait := coalesce(wait, interval '5 minutes');
  for r in
    select s.id, s.email, s.first_name from public.signups s
    where (s.thanks_sent_at is null or private.email_back('thanks', s.id::text))
      and s.thanks_resend_id is null and private.email_due_ok('thanks', s.id::text)
      and s.created_at > now() - interval '2 days' and s.created_at <= now() - wait
    order by s.created_at limit least(greatest(coalesce(lim, 20), 1), 50)
    for update of s skip locked
  loop
    update public.signups set thanks_sent_at = now() where id = r.id;
    if not private.may_send(null, r.email, null, null, 'signup_thanks', 'email') then
      update public.signups set thanks_resend_id = 'blocked' where id = r.id;
      perform private.email_let_go('thanks', r.id::text);
      continue;
    end if;
    perform private.email_try('thanks', r.id::text);
    out := out || jsonb_build_object('signup_id', r.id, 'email', r.email, 'first_name', r.first_name);
  end loop;
  return out;
end $$;

create or replace function public.wire_cover_reminders_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare out jsonb := '[]'::jsonb; r record; ref text;
begin
  with m as (
    update public.wire_cover_reminders m set email_sent_at = now(), email_id = 'not-needed'
    where m.email_sent_at is null
      and (exists (select 1 from public.wire_covers c where c.week = m.week) or not private.wire_weekly_active(m.week))
    returning m.week, m.kind, m.profile_id)
  update private.email_tries t set let_go_at = now() from m
  where t.kind = 'cover_reminder' and t.ref = to_char(m.week, 'YYYY-MM-DD') || ':' || m.kind || ':' || m.profile_id::text and t.sent_at is null;
  for r in select m.week, m.kind, m.profile_id, u.email, p.first_name from public.wire_cover_reminders m
           join public.profiles p on p.id = m.profile_id join auth.users u on u.id = m.profile_id
           where m.email_sent_at is null and m.email_due_at <= now() and m.created_at > now() - interval '2 days'
             and private.email_due_ok('cover_reminder', to_char(m.week, 'YYYY-MM-DD') || ':' || m.kind || ':' || m.profile_id::text)
           order by m.created_at limit least(greatest(coalesce(lim, 20), 1), 50) for update of m skip locked loop
    update public.wire_cover_reminders set email_due_at = now() + interval '10 minutes'
    where week = r.week and kind = r.kind and profile_id = r.profile_id;
    perform private.email_try('cover_reminder', to_char(r.week, 'YYYY-MM-DD') || ':' || r.kind || ':' || r.profile_id::text);
    out := out || jsonb_build_array(jsonb_build_object('week', r.week, 'kind', r.kind, 'profile_id', r.profile_id,
      'email', r.email, 'first_name', r.first_name, 'deadline', private.wire_akl(r.week)));
  end loop;
  return out;
end $$;

create or replace function public.wire_approval_emails_due(lim integer default 20)
returns table (sender_id uuid, address text, name text, title text, token text)
language plpgsql security definer set search_path = '' as $$
declare r record; tk text;
begin
  for r in select s.id, s.address, coalesce(s.display_name, s.domain) as nm,
             (select p.title from public.wire_promos p where p.sender_id = s.id and p.state in ('published', 'unclaimed') order by p.published_at desc limit 1) as ttl,
             s.approval_email_held_at as held
           from public.wire_senders s
           where s.approval_email_due_at <= now() and s.approval_email_at is null and s.status = 'remembered'
             and private.email_due_ok('wire_approval', s.id::text)
           order by s.approval_email_due_at limit lim for update of s skip locked loop
    if not private.may_send(null, r.address, null, null, 'wire_approval', 'email') then
      update public.wire_senders set approval_email_held_at = coalesce(r.held, now()),
        approval_email_due_at = case when r.held < now() - interval '3 days' then null else now() + interval '10 minutes' end
      where id = r.id;
      perform private.email_let_go('wire_approval', r.id::text);
      continue;
    end if;
    tk := private.wire_token();
    update public.wire_senders set approval_email_held_at = null, claim_token_hash = case when business_id is null then private.wire_hash(tk) end,
      claim_token_expires_at = case when business_id is null then now() + interval '30 days' end,
      approval_email_due_at = now() + interval '10 minutes' where id = r.id;
    perform private.email_try('wire_approval', r.id::text);
    sender_id := r.id; address := r.address; name := r.nm; title := r.ttl; token := tk;
    return next;
  end loop;
end $$;

create or replace function public.wire_claim_emails_due(lim integer default 20)
returns table (claim_id uuid, address text, business text, claimant text, token text, locale text)
language plpgsql security definer set search_path = '' as $$
declare r record; tk text;
begin
  for r in select c.id, s.address, b.name as bname, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as cname, p.locale as loc,
             c.email_held_at as held
           from public.wire_claims c join public.wire_senders s on s.id = c.sender_id join public.businesses b on b.id = c.business_id
           left join public.profiles p on p.id = c.claimant
           where c.email_due_at <= now() and c.email_sent_at is null and c.status = 'waiting'
             and private.email_due_ok('wire_claim', c.id::text)
           order by c.email_due_at limit lim for update of c skip locked loop
    if not private.may_send(null, r.address, null, null, 'wire_claim', 'email') then
      update public.wire_claims set email_held_at = coalesce(r.held, now()),
        email_due_at = case when r.held < now() - interval '3 days' then null else now() + interval '10 minutes' end
      where id = r.id;
      perform private.email_let_go('wire_claim', r.id::text);
      continue;
    end if;
    tk := private.wire_token();
    update public.wire_claims set email_held_at = null, token_hash = private.wire_hash(tk), token_expires_at = now() + interval '7 days', email_due_at = now() + interval '10 minutes' where id = r.id;
    perform private.email_try('wire_claim', r.id::text);
    claim_id := r.id; address := r.address; business := r.bname; claimant := r.cname; token := tk; locale := r.loc;
    return next;
  end loop;
end $$;

-- Event reminders: new ones are claimed once each by private.reminders_claim (unchanged, the send check inside it).
-- Once 'reminders' is announced, a claimed reminder that failed, or whose run died, is handed out again by the
-- ledger's rules while its event hasn't started, if the member is still going and the check still says yes.
create or replace function public.reminder_emails_due(lim integer default 200) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n int := least(greatest(coalesce(lim, 200), 1), 500); out jsonb; since timestamptz; r record;
begin
  select coalesce(jsonb_agg(jsonb_build_object(
      'event_id', c.event_id, 'profile_id', c.profile_id, 'email', c.email, 'first_name', c.first_name,
      'locale', coalesce(c.locale, 'en'), 'title', c.title, 'starts_at', c.starts_at, 'timezone', c.timezone,
      'venue', c.venue, 'address', c.address, 'city', c.city, 'series_id', c.series_id, 'regular', c.regular,
      'stop_token', private.reminder_link(c.profile_id))), '[]'::jsonb)
  into out
  from private.reminders_claim(n) c;
  perform private.email_try('reminder', (x ->> 'event_id') || ':' || (x ->> 'profile_id')) from jsonb_array_elements(out) x;
  select e.since into since from private.email_reporting e where e.fn = 'reminders';
  if since is not null and jsonb_array_length(out) < n then
    for r in
      select t.ref, s.event_id, s.profile_id, u.email::text as email, p.first_name, p.locale, ev.title, ev.starts_at, ev.timezone,
             ev.venue, ev.address, ev.city, ev.series_id, coalesce(ev.cancelled, false) as cancelled,
             exists (select 1 from public.rsvps x where x.event_id = s.event_id and x.profile_id = s.profile_id and x.status in ('going', 'maybe')) as going,
             exists (select 1 from public.series_regulars sr where sr.series_id = ev.series_id and sr.profile_id = s.profile_id)
               and not exists (select 1 from public.rsvps x where x.event_id = s.event_id and x.profile_id = s.profile_id and x.status = 'not_going') as regular
      from private.email_tries t
      join public.reminders_sent s on t.ref = s.event_id::text || ':' || s.profile_id::text
      join public.events ev on ev.id = s.event_id
      join public.profiles p on p.id = s.profile_id
      join auth.users u on u.id = s.profile_id
      where t.kind = 'reminder' and t.last_try_at >= since and t.sent_at is null and t.gave_up_at is null and t.tries < 5
        and t.next_try_at <= now() and ev.starts_at > now()
      order by ev.starts_at, s.event_id, s.profile_id
      limit n - jsonb_array_length(out)
      for update of t skip locked
    loop
      if r.cancelled or not (r.going or r.regular) or not private.may_send(r.profile_id, null, null, null, 'reminders', 'email') then
        perform private.email_let_go('reminder', r.ref);
        continue;
      end if;
      perform private.email_try('reminder', r.ref);
      out := out || jsonb_build_object(
        'event_id', r.event_id, 'profile_id', r.profile_id, 'email', r.email, 'first_name', r.first_name,
        'locale', coalesce(r.locale, 'en'), 'title', r.title, 'starts_at', r.starts_at, 'timezone', r.timezone,
        'venue', r.venue, 'address', r.address, 'city', r.city, 'series_id', r.series_id, 'regular', not r.going,
        'stop_token', private.reminder_link(r.profile_id));
    end loop;
  end if;
  return out;
end $$;

-- ---------- 5. stuck emails ----------
-- How long a stuck email keeps the alarm (the 30-minute live check) going: 2 hours after it became stuck, about 4
-- checks (owner, 15 Dec). Admin → Jobs keeps 30 days.
create or replace function private.email_alarm_window() returns interval
language sql immutable set search_path = '' as $$ select interval '2 hours' $$;

-- Stuck: not sent, not let go, and gave up or last tried more than 12 hours ago. A reminder tried before the reminders
-- function announced itself counts only if it gave up (the old function reports no result). Newest first.
create or replace function private.emails_stuck(p_within interval)
returns table (kind text, tries int, last_try_at timestamptz, stuck_at timestamptz, reason text)
language sql stable security definer set search_path = '' as $$
  select t.kind, t.tries, t.last_try_at, coalesce(t.gave_up_at, t.last_try_at + interval '12 hours') as stuck_at,
         coalesce(t.last_error, case when t.gave_up_at is not null then 'gave up' else 'no answer' end) as reason
  from private.email_tries t
  where t.sent_at is null and t.let_go_at is null
    and (t.gave_up_at is not null or t.last_try_at < now() - interval '12 hours')
    and coalesce(t.gave_up_at, t.last_try_at + interval '12 hours') > now() - p_within
    and (t.kind <> 'reminder' or t.gave_up_at is not null
         or exists (select 1 from private.email_reporting r where r.fn = 'reminders' and r.since <= t.last_try_at))
  order by 4 desc
$$;
revoke all on function private.email_alarm_window(), private.emails_stuck(interval) from public, anon, authenticated;

-- ---------- 6. job answers ----------
create table if not exists private.job_calls (
  id bigint primary key,                  -- the pg_net request id
  job text not null,
  called_at timestamptz not null default now(),
  timeout_ms int not null default 5000,
  collected_at timestamptz
);
create index if not exists job_calls_open_idx on private.job_calls (called_at) where collected_at is null;
create index if not exists job_calls_called_idx on private.job_calls (called_at);
comment on table private.job_calls is 'Ticket 17: each call_edge request, until its answer is read (job_collect).';

create table if not exists private.job_latest (
  job text primary key,
  called_at timestamptz,
  answered_at timestamptz,
  status int,
  timed_out boolean,
  problem text,
  body jsonb
);
comment on table private.job_latest is 'Ticket 17: each job''s latest answer. The body may name members (account-delete); never shown.';
-- when the job's present trouble began (job_record): set by a problem answer that starts it, kept while it lasts, and
-- read by job_health for the alarm's 2 hours. A fine answer leaves it as it is.
alter table private.job_latest add column if not exists trouble_since timestamptz;
-- a job already showing a problem where this column is new: its trouble began when its current run did
update private.job_latest l set trouble_since = (select p.first_at from private.job_problems p where p.job = l.job and p.problem = l.problem
                                                  order by p.last_at desc, p.id desc limit 1)
where l.problem is not null and l.trouble_since is null;

create table if not exists private.job_problems (
  id bigint generated always as identity primary key,
  job text not null,
  problem text not null,
  first_at timestamptz not null,
  last_at timestamptz not null,
  times int not null default 1
);
create index if not exists job_problems_job_idx on private.job_problems (job, last_at desc);
create index if not exists job_problems_last_idx on private.job_problems (last_at);
comment on table private.job_problems is 'Ticket 17: one row per run of the same problem for a job. Kept 30 days.';

-- What's wrong with an answer, in a few words with no address, token or member id; null when it's fine.
-- The shapes are each function's own (supabase/functions/<job>/index.ts).
create or replace function private.job_problem_of(p_job text, p_status int, p_timed_out boolean, p_body jsonb) returns text
language plpgsql immutable set search_path = '' as $$
declare out text[] := '{}'; k text; w jsonb;
begin
  if coalesce(p_timed_out, false) then return 'timed out'; end if;
  if p_status is null then return 'call failed'; end if;
  if p_status <> 200 then return 'status ' || p_status; end if;
  if p_body is null or jsonb_typeof(p_body) <> 'object' then return 'answer not understood'; end if;
  if p_body ? 'error' then out := out || 'error'::text; end if;
  if jsonb_typeof(p_body -> 'errors') = 'array' and jsonb_array_length(p_body -> 'errors') > 0 then out := out || 'errors'::text; end if;
  for k in select e.key from jsonb_each(p_body) e
           where e.key like '%\_failed' and jsonb_typeof(e.value) = 'number' and (e.value #>> '{}')::numeric > 0 order by e.key loop
    out := out || k;
  end loop;
  w := p_body -> 'wire';
  if jsonb_typeof(w) = 'object' then
    for k in select e.key from jsonb_each(w) e
             where e.key like '%\_failed' and jsonb_typeof(e.value) = 'number' and (e.value #>> '{}')::numeric > 0 order by e.key loop
      out := out || ('wire ' || k);
    end loop;
  elsif jsonb_typeof(w) = 'string' then
    out := out || ('wire: ' || left(private.email_error_clean(w #>> '{}'), 80));
  end if;
  if p_body ? 'skipped' then out := out || ('skipped: ' || left(coalesce(private.email_error_clean(p_body ->> 'skipped'), ''), 80)); end if;
  if p_job = 'reminders' and jsonb_typeof(p_body -> 'sent') = 'number' and jsonb_typeof(p_body -> 'due') = 'number'
     and (p_body ->> 'sent')::numeric < (p_body ->> 'due')::numeric then out := out || 'sent fewer than due'::text; end if;
  if p_job = 'account-delete' then
    if jsonb_typeof(p_body -> 'failed') = 'array' and jsonb_array_length(p_body -> 'failed') > 0 then out := out || 'deletions failed'::text; end if;
    if jsonb_typeof(p_body -> 'pictures_left') = 'array' and jsonb_array_length(p_body -> 'pictures_left') > 0 then out := out || 'pictures left'::text; end if;
  end if;
  if p_job = 'wire-process' and exists (select 1 from jsonb_each(p_body) e where e.value = '"error"'::jsonb) then
    out := out || 'a wire message failed'::text;
  end if;
  return case when cardinality(out) = 0 then null else left(array_to_string(out, '; '), 200) end;
end $$;

-- How many problem answers a job had from p_since on. A run that began earlier counts its share, as if its answers
-- were evenly spread (job_problems keeps runs, not single answers); a run touching the window counts at least one.
create or replace function private.job_answers_since(p_job text, p_since timestamptz) returns int
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(case when p.first_at >= p_since or p.last_at <= p.first_at then p.times
                           else greatest(1, round(p.times * extract(epoch from p.last_at - p_since)
                                                  / extract(epoch from p.last_at - p.first_at)))::int end), 0)::int
  from private.job_problems p where p.job = p_job and p.last_at >= p_since
$$;

-- One answer (or "no answer") for a call: the job's latest, unless a newer call already answered; a problem the same
-- as the job's last one adds to that run, a new one starts a run.
create or replace function private.job_record(p_job text, p_called_at timestamptz, p_answered_at timestamptz, p_status int,
  p_timed_out boolean, p_problem text, p_body jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare prev private.job_latest; t_at timestamptz := coalesce(p_answered_at, now()); pid bigint; since timestamptz;
begin
  select * into prev from private.job_latest where job = p_job for update;
  if prev.job is not null and prev.called_at > p_called_at then return; end if;
  -- the present trouble goes on while the answer before was a problem too, or while the job has had 3 or more problem
  -- answers in the 10 minutes before this one; otherwise a problem answer starts new trouble
  since := case when p_problem is null then prev.trouble_since
                when prev.trouble_since is not null
                     and (prev.problem is not null or private.job_answers_since(p_job, t_at - interval '10 minutes') >= 3)
                then prev.trouble_since
                else t_at end;
  insert into private.job_latest (job, called_at, answered_at, status, timed_out, problem, body, trouble_since)
  values (p_job, p_called_at, p_answered_at, p_status, p_timed_out, p_problem, p_body, since)
  on conflict (job) do update set called_at = excluded.called_at, answered_at = excluded.answered_at, status = excluded.status,
    timed_out = excluded.timed_out, problem = excluded.problem, body = excluded.body, trouble_since = excluded.trouble_since;
  if p_problem is null then return; end if;
  if prev.job is not null and prev.problem is not distinct from p_problem then
    select id into pid from private.job_problems where job = p_job and problem = p_problem order by last_at desc limit 1;
  end if;
  if pid is not null then
    update private.job_problems set last_at = greatest(last_at, t_at), times = times + 1 where id = pid;
  else
    insert into private.job_problems (job, problem, first_at, last_at) values (p_job, p_problem, t_at, t_at);
  end if;
end $$;

-- Reads the answers that came back for earlier calls (and calls that never got one), then prunes old rows.
create or replace function private.job_collect() returns void
language plpgsql security definer set search_path = '' as $$
declare c record; a record; b jsonb;
begin
  for c in select * from private.job_calls where collected_at is null order by called_at, id for update skip locked loop
    select r.status_code, r.timed_out, r.content, r.created into a from net._http_response r where r.id = c.id;
    if found then
      b := null;
      if a.content is not null then
        begin b := a.content::jsonb; exception when others then b := to_jsonb(left(a.content, 500)); end;
      end if;
      perform private.job_record(c.job, c.called_at, a.created, a.status_code, a.timed_out,
        private.job_problem_of(c.job, a.status_code, a.timed_out, b), b);
      update private.job_calls set collected_at = now() where id = c.id;
    elsif c.called_at < now() - greatest(interval '2 minutes', make_interval(secs => c.timeout_ms / 1000.0)) then
      perform private.job_record(c.job, c.called_at, null, null, null, 'no answer', null);
      update private.job_calls set collected_at = now() where id = c.id;
    end if;
  end loop;
  delete from private.job_calls where called_at < now() - interval '2 days';
  delete from private.job_problems where last_at < now() - interval '30 days';
end $$;

revoke all on function private.job_answers_since(text, timestamptz) from public, anon, authenticated;
revoke all on function private.job_problem_of(text, integer, boolean, jsonb),
  private.job_record(text, timestamptz, timestamptz, integer, boolean, text, jsonb), private.job_collect()
  from public, anon, authenticated;

-- Calls one of this project's edge functions with the cron secret and keeps the request id. Returns the id, or null
-- when this project has no address or cron secret set. Reading earlier answers never stops a call.
create or replace function private.call_edge(fn text, timeout_ms integer default 5000) returns bigint
language plpgsql security definer set search_path = '' as $$
declare base text := private.project_url(); sec text; rid bigint;
begin
  if fn not in ('emails', 'reminders', 'account-delete', 'wire-process') then
    raise exception 'unknown edge function %', fn;
  end if;
  begin perform private.job_collect(); exception when others then null; end;
  select decrypted_secret into sec from vault.decrypted_secrets where name = 'cron_secret' limit 1;
  if base is null or sec is null then return null; end if;
  rid := net.http_post(
    url := base || '/functions/v1/' || fn,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', sec),
    body := '{}'::jsonb,
    timeout_milliseconds := timeout_ms);
  insert into private.job_calls (id, job, called_at, timeout_ms) values (rid, fn, now(), timeout_ms)
  on conflict (id) do update set job = excluded.job, called_at = excluded.called_at, timeout_ms = excluded.timeout_ms, collected_at = null;
  return rid;
end $$;
revoke all on function private.call_edge(text, integer) from public, anon, authenticated;

-- ---------- 7. readings: the live check and Admin ----------
create or replace function public.job_health() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare problems text[] := '{}'; stuck int;
begin
  begin perform private.job_collect();
  exception when others then problems := problems || 'job answers could not be read'::text; end;
  -- the alarm (owner, 15 Dec): a job counts while its present trouble is under 2 hours old, and either it had 3 or
  -- more problem answers in the last 10 minutes (any text, whatever its latest answer), or its latest answer is a
  -- problem whose run was first seen more than 10 minutes ago. Named by its latest problem, or its newest one.
  problems := problems || array(
    select l.job || ': ' || coalesce(l.problem, (select p.problem from private.job_problems p where p.job = l.job
                                                 order by p.last_at desc, p.id desc limit 1), 'problem')
    from private.job_latest l
    left join lateral (select p.first_at from private.job_problems p
                       where p.job = l.job and p.problem = l.problem order by p.last_at desc, p.id desc limit 1) r on true
    where l.trouble_since > now() - interval '2 hours'
      and (private.job_answers_since(l.job, now() - interval '10 minutes') >= 3
           or (l.problem is not null and coalesce(r.first_at, l.trouble_since) < now() - interval '10 minutes'))
    order by l.job);
  select count(*)::int into stuck from private.emails_stuck(private.email_alarm_window());
  if stuck > 0 then problems := problems || ('stuck emails: ' || stuck); end if;
  return jsonb_build_object('ok', cardinality(problems) = 0, 'problems', to_jsonb(problems),
    'jobs', (select count(*) from private.job_latest), 'stuck_emails', stuck);
end $$;
revoke all on function public.job_health() from public, anon, authenticated;
grant execute on function public.job_health() to service_role;

create or replace function public.admin_jobs() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'not allowed' using errcode = '42501'; end if;
  begin perform private.job_collect(); exception when others then null; end;
  return jsonb_build_object(
    'jobs', coalesce((select jsonb_agg(jsonb_build_object('job', l.job, 'called_at', l.called_at, 'answered_at', l.answered_at,
                        'ok', l.problem is null, 'problem', l.problem) order by l.job) from private.job_latest l), '[]'::jsonb),
    'problems', coalesce((select jsonb_agg(jsonb_build_object('job', x.job, 'problem', x.problem, 'first_at', x.first_at,
                            'last_at', x.last_at, 'times', x.times) order by x.last_at desc)
                          from (select * from private.job_problems p where p.last_at > now() - interval '30 days'
                                order by p.last_at desc limit 200) x), '[]'::jsonb),
    'stuck', coalesce((select jsonb_agg(jsonb_build_object('kind', s.kind, 'tries', s.tries, 'last_try_at', s.last_try_at,
                         'reason', s.reason) order by s.stuck_at desc)
                       from (select * from private.emails_stuck(interval '30 days') limit 200) s), '[]'::jsonb),
    'deletions', coalesce((select jsonb_agg(jsonb_build_object('step', f.step, 'failed_at', f.failed_at,
                             'error', private.email_error_clean(f.error)) order by f.failed_at desc)
                           from (select * from private.account_delete_failures d where d.cleared_at is null
                                 order by d.failed_at desc limit 200) f), '[]'::jsonb));
end $$;
revoke all on function public.admin_jobs() from public, anon;
grant execute on function public.admin_jobs() to authenticated;

-- link_health() carries the jobs' problems on production only. Patched in place, as earlier files patched it.
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
  anchor text := 'res := jsonb_build_object(''ok'', cardinality(problems) = 0';
begin
  if position('public.job_health()' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'link_health: the result line was not found once'; end if;
    d := replace(d, anchor, 'if private.is_production() then
    begin
      n := n + 1;
      problems := problems || array(select jsonb_array_elements_text(public.job_health() -> ''problems''));
    exception when others then problems := problems || (''job check broke: '' || sqlerrm);
    end;
  end if;
  ' || anchor);
    execute d;
  end if;
end $patch$;

-- ---------- 8. the daily deletion job keeps its answer ----------
-- cron.schedule with the same name replaces the command (as 20261206034944_project_url_setting.sql did).
select cron.schedule('account-delete-due', '43 15 * * *', $cron$ select private.call_edge('account-delete', 60000) $cron$);
