-- The emails about an account on hold, and the app owner's reply to a report (new look, ticket 58 part 4, first pull request).
--
-- The words used here: Kit is put on hold, or Kit's account is closed. Ana reported Kit, and the app owner writes back to Ana.
--
-- Five kinds of message, class 'account': account_on_hold, account_off_hold, account_hold_ended (it ended by itself),
-- account_closed, report_reply. private.send_verdict lets them through whatever the person has turned off, snoozed, muted,
-- blocked or stopped, on hold or deleting their account too. By email it answers 'no_address' for no address or one that
-- isn't one, and 'blocked' for one that bounced or complained; in the app, 'gone' when the sign-in is gone.
--
-- Queueing one: these five functions, for the database's own use, each once for one act however often it is called
--   * private.tell_on_hold(hold)       nothing when the hold has no message: the email is the message
--   * private.tell_off_hold(hold)      the app owner took it off; nothing when the email that it started was never tried: that
--                                      one is dropped too, so nobody hears of a hold's end who wasn't told of the hold
--   * private.tell_hold_ended(hold)    it ended by itself; one hold ends once, so it gets one of these two
--   * private.tell_account_closed(member)   call it BEFORE the account goes, in the same transaction: it keeps the address
--   * private.tell_report_reply(reply)
-- The words the app owner typed stay on the hold (private.account_holds.message) or the reply
-- (private.person_report_replies.message), which goes with the account of whoever it was written to: it may name them,
-- and their report stays without their name (Tim, 31 Dec). The queue, private.account_emails, holds ids only. An address, and the
-- first name the email greets, are there only for a closed account, until its email is sent or given up, three days at most:
-- the two go together.
--
-- The first name (private.account_first_name): the profile's, as in the app's other emails, or for someone who has no profile
-- yet the one they joined the list with, as in the thank-you. Null when there is neither: the email greets nobody by name.
--
-- Sending: the `emails` function calls account_emails_due every minute; tries and results are the ledger's (private.email_tries,
-- kind 'account'). Checked again as each is handed out: an account, hold or report that has gone, a hold that has ended
-- before its email went, and someone put on hold again before the email saying it's off, are never sent, and nothing fails.
--
-- What became of an email is kept with what it was about, written as it happens: 'waiting', 'sent' or 'not_sent' (refused,
-- bounced, not mailed off production, or the person left first). On the reply, person_report_replies.email. On the hold,
-- account_holds.told_on (that it started) and told_off (that it ended), null when none was asked for. account_holds may be
-- made after this: its own migration adds the two columns then (the same `alter table` as below).
--
-- Who sees that there is one: the app owner. admin_jobs leaves them out for any other admin, and job_health counts none.
--
-- For the app owner, in App admin (private.admin_can('reports'))
--   * admin_report_reply(id, report, message): {"state": "sent"}. The app makes the id, one for each send: the same one again
--     is one reply, one email and the same answer. 1 to 2,000 characters. One line in the admin log, no words in it.
--     Refused: 'no such report' (P0002), 'no id', 'no message', 'message too long', 'already used' (the id, with other words
--     or another report) and 'no address' (22023: whoever sent it has left, or their address doesn't work).
--   * admin_report_open has two more keys: "can_reply", and "replies": [{"message", "sent_at", "email": 'waiting', 'sent' or 'not_sent'}].
--
-- account_holds needn't be there: only the functions about a hold read it, and nothing calls them before it is.
-- No grant to anon or authenticated but admin_report_reply. Adds only: the list of classes gains one. Safe to run twice.
-- Test: tools/rollback_tests/hold_emails_checks.sql.

-- ---------- 1. the kinds ----------
alter table private.message_kinds drop constraint if exists message_kinds_class_check,
  add constraint message_kinds_class_check check (class in ('sign_in', 'account', 'transactional', 'chosen'));
insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about) values
  ('account_on_hold', 'account', null, true, false, 'The app owner put the account on hold, and why. Nothing they turned off stops it.'),
  ('account_off_hold', 'account', null, true, false, 'The app owner took the account off hold. Nothing they turned off stops it.'),
  ('account_hold_ended', 'account', null, true, false, 'The hold on the account ended by itself. Nothing they turned off stops it.'),
  ('account_closed', 'account', null, true, false, 'The app owner closed the account. Nothing they turned off stops it.'),
  ('report_reply', 'account', null, true, false, 'The app owner''s reply to someone who reported a member. Nothing they turned off stops it.')
on conflict (kind) do update set class = excluded.class, consent_scope = excluded.consent_scope,
  default_on = excluded.default_on, follow_switch = excluded.follow_switch, about = excluded.about;

-- ---------- 2. the reply, and the queue ----------
create table if not exists private.person_report_replies (
  id uuid primary key default gen_random_uuid(),
  send_id uuid not null unique,                                     -- made by the app, one for each send
  report uuid not null references private.person_reports(id) on delete cascade,
  member uuid not null references auth.users(id) on delete cascade,  -- who it was written to: it goes when they do
  message text not null check (char_length(message) between 1 and 2000),
  email text not null default 'waiting' check (email in ('waiting', 'sent', 'not_sent')),   -- what became of the email
  sent_by uuid references public.profiles(id) on delete set null,
  sent_at timestamptz not null default clock_timestamp()
);
create index if not exists person_report_replies_report_idx on private.person_report_replies (report);
create index if not exists person_report_replies_member_idx on private.person_report_replies (member);
create index if not exists person_report_replies_sent_by_idx on private.person_report_replies (sent_by);
revoke all on private.person_report_replies from public, anon, authenticated;
comment on table private.person_report_replies is 'What the app owner wrote back to whoever sent a report. For the app owner only, through admin_report_open. It goes with the report, and with the account of whoever it was written to.';

create table if not exists private.account_emails (
  id uuid primary key default gen_random_uuid(),
  kind text not null references private.message_kinds(kind),
  member uuid references auth.users(id) on delete cascade,          -- the sign-in: there may be no profile. Null: a closed account
  hold uuid,                                                        -- private.account_holds; no foreign key, that table may come later
  reply uuid unique references private.person_report_replies(id) on delete cascade,
  address text unique,                                              -- a closed account's only, until it is sent or given up
  locale text,                                                      -- a closed account's only
  first_name text,                                                  -- the same, and never without the address
  made_at timestamptz not null default clock_timestamp(),
  claimed_at timestamptz,
  sent_at timestamptz,
  resend_id text,
  bounced_at timestamptz,
  stopped text check (stopped in ('blocked', 'no_address', 'gone', 'not_needed', 'refused')),   -- why it won't be sent
  constraint account_emails_about check (case kind when 'report_reply' then num_nonnulls(member, reply) = 2 and hold is null
    when 'account_closed' then num_nonnulls(member, hold, reply) = 0 else num_nonnulls(member, hold) = 2 and reply is null end),
  constraint account_emails_address check (address is null or kind = 'account_closed'),
  constraint account_emails_first_name check (first_name is null or address is not null)
);
-- one hold: one email that it started, one that it ended
create unique index if not exists account_emails_hold_idx on private.account_emails (hold, (kind = 'account_on_hold'));
create index if not exists account_emails_member_idx on private.account_emails (member);
create index if not exists account_emails_kind_idx on private.account_emails (kind);
create index if not exists account_emails_resend_idx on private.account_emails (resend_id);
revoke all on private.account_emails from public, anon, authenticated;
comment on table private.account_emails is 'The emails about a hold, a closed account and a reply to a report: which, about what, and what became of it. Never what was written.';

do $holds$ begin
  if to_regclass('private.account_holds') is not null then
    execute format('alter table %I.%I add column if not exists told_on text check (told_on in (''waiting'', ''sent'', ''not_sent'')),
      add column if not exists told_off text check (told_off in (''waiting'', ''sent'', ''not_sent''))', 'private', 'account_holds');
  end if;
end $holds$;
-- Every change to a row of the queue, its going included, writes what became of the email to the reply or the hold
create or replace function private.account_email_told() returns trigger
language plpgsql security definer set search_path = '' as $$
declare e private.account_emails; told text;
begin
  if tg_op = 'DELETE' then
    if old.sent_at is not null or old.stopped is not null then return null; end if;   -- written already
    e := old; told := 'not_sent';
  else
    e := new;
    told := case when new.stopped is not null or new.bounced_at is not null or new.resend_id like 'skipped:not-production:%' then 'not_sent'
      when new.sent_at is not null then 'sent' else 'waiting' end;
  end if;
  if e.kind = 'report_reply' then update private.person_report_replies set email = told where id = e.reply;
  elsif e.kind = 'account_on_hold' then update private.account_holds set told_on = told where id = e.hold;
  elsif e.kind in ('account_off_hold', 'account_hold_ended') then update private.account_holds set told_off = told where id = e.hold;
  end if;
  return null;
end $$;
revoke all on function private.account_email_told() from public, anon, authenticated;
create or replace trigger account_email_told after insert or update or delete on private.account_emails
  for each row execute function private.account_email_told();

insert into private.former_member_rules (tbl, col, action, why) values
  ('private.account_emails', 'member', 'delete', 'the emails to them about a hold or a report'),
  ('private.person_report_replies', 'member', 'delete', 'what the app owner wrote to them, which may name them'),
  ('private.person_report_replies', 'sent_by', 'keep', 'that an app owner wrote it; the name is gone from the profile')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 3. the one check ----------
-- Above the line for an account being deleted, so above anything put after that line too.
do $patch$
declare d text := pg_get_functiondef('private.send_verdict(uuid,text,text,uuid,text,text)'::regprocedure);
  anchor text := 'if pid is not null and not exists (select 1 from public.profiles p where p.id = pid and p.deleting_at is null)';
begin
  if position('k.class = ''account''' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'send_verdict: the line for an account being deleted was not found once'; end if;
  execute replace(d, anchor, 'if k.class = ''account'' then   -- about their own account: only an address that doesn''t work stops it
    if p_channel = ''email'' and exists (select 1 from public.email_blocks b where b.email = em and b.cleared_at is null and b.reason in (''bounced'', ''complained'')) then return ''blocked''; end if;
    if pid is not null and not exists (select 1 from auth.users u where u.id = pid) then return ''gone''; end if;
    return ''ok'';
  end if;
  ' || anchor);
end $patch$;

-- ---------- 4. asking for one ----------
create or replace function private.account_first_name(p_member uuid) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select nullif(btrim(p.first_name), '') from public.profiles p where p.id = p_member),
    (select nullif(btrim(s.first_name), '') from public.signups s join auth.users u on lower(u.email) = lower(s.email)
     where u.id = p_member order by s.created_at desc limit 1));
$$;
revoke all on function private.account_first_name(uuid) from public, anon, authenticated;
create or replace function private.tell_on_hold(p_hold uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into private.account_emails (kind, member, hold)
  select 'account_on_hold', h.member, h.id from private.account_holds h where h.id = p_hold and h.message is not null
  on conflict do nothing;
end $$;
create or replace function private.tell_off_hold(p_hold uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not exists (select 1 from private.account_holds h where h.id = p_hold and h.ended_at is not null) then return; end if;
  -- the email that it started, still waiting and never handed out: dropped. One being handed out now is waited for, then counts as tried
  update private.account_emails e set stopped = 'not_needed'
  where e.hold = p_hold and e.kind = 'account_on_hold' and e.sent_at is null and e.stopped is null and e.claimed_at is null
    and not exists (select 1 from private.email_tries t where t.kind = 'account' and t.ref = e.id::text);
  if exists (select 1 from private.account_emails e where e.hold = p_hold and e.kind = 'account_on_hold' and e.stopped = 'not_needed'
    and not exists (select 1 from private.email_tries t where t.kind = 'account' and t.ref = e.id::text)) then return; end if;
  insert into private.account_emails (kind, member, hold)
  select 'account_off_hold', h.member, h.id from private.account_holds h where h.id = p_hold
  on conflict do nothing;
end $$;
create or replace function private.tell_hold_ended(p_hold uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into private.account_emails (kind, member, hold)
  select 'account_hold_ended', h.member, h.id from private.account_holds h where h.id = p_hold and h.ended_at is not null
  on conflict do nothing;
end $$;
create or replace function private.tell_account_closed(p_member uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into private.account_emails (kind, address, locale, first_name)
  select 'account_closed', lower(u.email), coalesce(p.locale, 'en'), private.account_first_name(u.id) from auth.users u left join public.profiles p on p.id = u.id
  where u.id = p_member and u.email is not null
  on conflict do nothing;
end $$;
create or replace function private.tell_report_reply(p_reply uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into private.account_emails (kind, member, reply)
  select 'report_reply', u.id, a.id from private.person_report_replies a join private.person_reports x on x.id = a.report
    join auth.users u on u.id = x.reporter where a.id = p_reply
  on conflict do nothing;
end $$;

revoke all on function private.tell_on_hold(uuid), private.tell_off_hold(uuid), private.tell_hold_ended(uuid), private.tell_account_closed(uuid),
  private.tell_report_reply(uuid) from public, anon, authenticated;

-- ---------- 5. the queue: the ledger learns the kind, and the emails function takes what is due ----------
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    array['private.email_kind_fn(text)', '''wire_claim'') then return ''emails'';', '''wire_claim'', ''account'') then return ''emails'';'],
    array['private.email_ref(text,jsonb)', 'when ''reminder'' then', 'when ''account'' then (p_key ->> ''p_id'')::uuid::text
    when ''reminder'' then'],
    array['private.email_mark(text,jsonb,boolean,text,text)', 'when ''reminder'' then', 'when ''account'' then
    if p_ok then update private.account_emails set sent_at = coalesce(sent_at, now()), resend_id = left(p_resend_id, 100), stopped = null, address = null, first_name = null where id = (p_key ->> ''p_id'')::uuid;
    elsif nxt is null then update private.account_emails set stopped = ''refused'', address = null, first_name = null where id = (p_key ->> ''p_id'')::uuid and sent_at is null;   -- the last try
    else update private.account_emails set claimed_at = null where id = (p_key ->> ''p_id'')::uuid and sent_at is null; end if;
  when ''reminder'' then'],
    array['public.record_email_event(text,text,text,jsonb)', 'update public.guest_invites set bounced_at = coalesce(bounced_at, now()) where resend_id = p_resend_id;',
      'update public.guest_invites set bounced_at = coalesce(bounced_at, now()) where resend_id = p_resend_id;
    update private.account_emails set bounced_at = coalesce(bounced_at, now()) where resend_id = p_resend_id;'],
    -- that there is one is the app owner's to know, and the live check's count is read by others too
    array['public.admin_jobs()', 'from (select * from private.emails_stuck(interval ''30 days'') limit 200) s',
      'from (select * from private.emails_stuck(interval ''30 days'') e where e.kind <> ''account'' or private.admin_can(''reports'') limit 200) s'],
    array['public.job_health()', 'from private.emails_stuck(private.email_alarm_window());', 'from private.emails_stuck(private.email_alarm_window()) e where e.kind <> ''account'';']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then raise exception '%: this text was not found once: %', p[1], p[2]; end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;

create or replace function public.account_emails_due(lim integer default 20) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; words text; why text; em text; loc text; hi text;
begin
  -- after three days: a closed account's address and name go, and one that was tried and never answered for is given up
  update private.account_emails e set address = null, first_name = null, stopped = 'refused'
  where e.sent_at is null and e.stopped is null and e.made_at < now() - interval '3 days' and (e.address is not null or e.claimed_at is not null);
  for r in
    select e.* from private.account_emails e
    where e.sent_at is null and e.stopped is null and (e.claimed_at is null or private.email_back('account', e.id::text))
      and private.email_due_ok('account', e.id::text)
    order by e.made_at limit least(greatest(coalesce(lim, 20), 1), 100)
    for update of e skip locked
  loop
    words := null; why := null; em := r.address; loc := r.locale; hi := r.first_name;
    if r.kind = 'report_reply' then
      select a.message into words from private.person_report_replies a where a.id = r.reply;
    elsif r.kind = 'account_on_hold' then
      select h.message into words from private.account_holds h where h.id = r.hold and h.ended_at is null;
      if words is null then why := 'not_needed'; end if;
    elsif r.kind in ('account_off_hold', 'account_hold_ended') then
      if exists (select 1 from private.account_holds h where h.member = r.member and h.ended_at is null) then why := 'not_needed'; end if;
    end if;
    why := coalesce(why, nullif(private.send_verdict(r.member, em, null, null, r.kind, 'email'), 'ok'));
    if why is not null then
      update private.account_emails set stopped = why, address = null, first_name = null where id = r.id;
      perform private.email_let_go('account', r.id::text);
      continue;
    end if;
    if r.member is not null then
      select u.email, coalesce(p.locale, 'en') into em, loc from auth.users u left join public.profiles p on p.id = u.id where u.id = r.member;
      hi := private.account_first_name(r.member);
    end if;
    update private.account_emails set claimed_at = now() where id = r.id;
    perform private.email_try('account', r.id::text);
    out := out || jsonb_build_object('id', r.id, 'kind', r.kind, 'email', em, 'locale', loc, 'first_name', hi, 'message', words);
  end loop;
  return out;
end $$;
revoke all on function public.account_emails_due(integer) from public, anon, authenticated;
grant execute on function public.account_emails_due(integer) to service_role;

-- ---------- 6. Reports: the reply ----------
create or replace function public.admin_report_reply(p_id uuid, p_report uuid, p_message text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare words text := nullif(btrim(p_message, E' \t\r\n'), ''); mine uuid; ana uuid; was private.person_report_replies;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  if p_id is null then raise exception 'no id' using errcode = '22023'; end if;
  if words is null then raise exception 'no message' using errcode = '22023'; end if;
  if char_length(words) > 2000 then raise exception 'message too long' using errcode = '22023'; end if;
  select x.reporter into ana from private.person_reports x where x.id = p_report;
  if ana is null then raise exception 'no such report' using errcode = 'P0002'; end if;
  -- the same send tried again is answered as before, whatever has happened to the address since
  if not exists (select 1 from private.person_report_replies a where a.send_id = p_id) then
    if not private.may_send(ana, null, null, null, 'report_reply', 'email') then raise exception 'no address' using errcode = '22023'; end if;
    insert into private.person_report_replies (send_id, report, member, message, sent_by) values (p_id, p_report, ana, words, (select auth.uid()))
    on conflict (send_id) do nothing returning id into mine;
  end if;
  if mine is null then
    select * into was from private.person_report_replies a where a.send_id = p_id;
    if was.report is distinct from p_report or was.message is distinct from words then raise exception 'already used' using errcode = '22023'; end if;
  else
    perform private.tell_report_reply(mine);
  end if;
  perform private.admin_log('admin_report_reply', 'changed', 'reports', 'report', p_report::text, jsonb_build_object('already', mine is null));
  return jsonb_build_object('state', 'sent');
end $$;
revoke all on function public.admin_report_reply(uuid, uuid, text) from public, anon;
grant execute on function public.admin_report_reply(uuid, uuid, text) to authenticated;

do $patch$
declare d text := pg_get_functiondef('public.admin_report_open(uuid)'::regprocedure);
  anchor text := '''reported'', (select count(*) from private.person_reports y where y.about = x.about),';
begin
  if position('''can_reply''' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'admin_report_open: the count of reports was not found once'; end if;
  execute replace(d, anchor, '''can_reply'', private.may_send(x.reporter, null, null, null, ''report_reply'', ''email''),
      ''replies'', (select coalesce(jsonb_agg(jsonb_build_object(''message'', q.message, ''sent_at'', q.sent_at, ''email'', q.email) order by q.sent_at), ''[]''::jsonb)
        from private.person_report_replies q where q.report = x.id),
      ' || anchor);
end $patch$;
