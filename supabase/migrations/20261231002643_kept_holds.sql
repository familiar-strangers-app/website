-- A hold that stays with an email for a while after its account is deleted (new look, ticket 58 part 4). SWITCHED OFF.
-- It comes after 20261230213716_hold_emails.sql, 20261230225317_account_holds.sql, 20261230225324_hold_tells.sql,
-- 20261230225344_hold_answers.sql and 20261230233501_account_closing.sql, and what they put in the functions made again here is
-- still in them. private.delete_waits and private.only_admin_names stay as account_closing leaves them.
--
-- The words used here: Kit is on hold and deletes the account. The kept hold is what is written down at that moment. Somebody
-- who joins with Kit's email before it ends starts on hold: the email is all that is matched, so it may not be Kit.
--
--   * private.kept_hold_settings: one row. is_on (off) and months (12). While it is off nothing is kept and no email is
--     matched. Turning it on is Tim's own yes, after the lawyer's answer: no migration, button or call does it.
--   * private.kept_holds: the email, when the hold started, why, when the account was deleted, and when this ends, worked out
--     from the months on the day of deletion, so changing the months moves nobody's date. No grants, and not whose it was.
--   * private.kept_hold_reports: a copy of the reports about them: reason, note, when, and who sent each, by id. No grants.
--   * private.account_holds gets kept and until: the kept hold a joined-again account is on hold through, and when that ends.
--     And first_opened_at and done_at, for that account's row in Reports. All four are null on any other hold.
--
-- Closing an account (admin_account_close) is a deletion too, with the hold still open, so it keeps the same.
-- Kept inside the deletion (private.hold_keep), only for someone on hold at that moment, before the reports go. If it can't
-- be written the deletion fails, and is tried again the next night. A joined-again account's deletion writes nothing.
-- Matched once, when an email is first confirmed (private.kept_hold_joins, on auth.users); a fault there never stops a sign-in.
-- Two people can leave a kept hold on one email. Each ends on its own date, someone joining is on hold until the later, and
-- taking the hold off takes both.
-- Ends by itself at its date: every question asks the time. The nightly job (private.kept_holds_end) then deletes it. With the
-- switch off and nothing kept it does nothing and leaves no line in Jobs and emails.
--
-- Emails: none when an account starts on hold this way. One when that hold is over: account_off_hold when the app owner took
-- it off, account_hold_ended, from the nightly job, when it ended by itself.
--
-- For someone signed in
--   * my_hold(): "until", when a joined-again account's hold ends, else null; and "kept_months", how long a hold is kept after
--     deleting, only for someone on hold it would be kept for, else null (always, while the switch is off).
--
-- For the app owner, in App admin: each asks private.admin_can('reports')
--   * admin_reports_page: each row has "kind": 'report', 'kept' (about is the email, sent_at the day it was deleted, status
--     null; under hold and all) or 'joined' (about is the account's name, sent_at the day it joined; new, open or done like a
--     report). A joined row takes the kept one's place. Both have reason null and from ''.
--   * admin_report_open: "kind", "hold_until" and "kept_months" for every row: kept_months as my_hold says it, for someone on
--     hold who has asked for the account to be deleted, else null. For the two new kinds also "email", "deleted_at", "why" and
--     "reports": [{"reason", "note", "from", "from_id", "sent_at"}]. A kept one has "joined" too: the names of the accounts on hold
--     by that email now, which come off hold with it. An email that was kept is in these two calls only.
--   * admin_report_done and admin_reports_open_count count a joined row as a report. Done leaves the hold on.
--   * admin_hold_end(member), on a joined-again account, deletes what was kept too. admin_kept_hold_end(kept): the same for one
--     nobody has joined with yet: {"state": "off_hold"}, again too.
--     Neither leaves anything kept on that email.
--
-- Adds only. Safe to run twice. Test: tools/rollback_tests/kept_holds_checks.sql.

-- ---------- 1. the switch, the length and the store ----------
create table if not exists private.kept_hold_settings (
  id boolean primary key default true check (id),
  is_on boolean not null default false,
  months integer not null default 12 check (months between 1 and 120)
);
revoke all on private.kept_hold_settings from public, anon, authenticated;
insert into private.kept_hold_settings (id) values (true) on conflict (id) do nothing;
comment on table private.kept_hold_settings is 'Whether a hold is kept after its account is deleted, and for how many months. Turned on by Tim''s own yes only. The months count for deletions from then on: nobody''s date moves. docs/privacy.html says the number too, by hand.';

create table if not exists private.kept_holds (
  id uuid primary key default gen_random_uuid(),
  email text not null check (email = lower(email) and email <> ''),   -- the sign-in address when the hold started
  started_at timestamptz not null,                                     -- when the hold started
  why text,                                                            -- what the app owner wrote to them
  deleted_at timestamptz not null,
  ends_at timestamptz not null
);
create index if not exists kept_holds_email_idx on private.kept_holds (email);
revoke all on private.kept_holds from public, anon, authenticated;
comment on table private.kept_holds is 'Holds kept after the account was deleted, by email, until ends_at. For the app owner only, through the admin_report functions. Never whose account it was, and never in a log line or an error.';

create table if not exists private.kept_hold_reports (
  id uuid primary key default gen_random_uuid(),
  kept uuid not null references private.kept_holds(id) on delete cascade,
  reporter uuid references public.profiles(id) on delete set null,
  reason text not null,
  note text,
  sent_at timestamptz not null
);
create index if not exists kept_hold_reports_kept_idx on private.kept_hold_reports (kept);
create index if not exists kept_hold_reports_reporter_idx on private.kept_hold_reports (reporter);
revoke all on private.kept_hold_reports from public, anon, authenticated;
comment on table private.kept_hold_reports is 'The reports behind a kept hold, copied when the account was deleted. Who sent each is an id, never a name.';

alter table private.account_holds add column if not exists kept uuid references private.kept_holds(id) on delete set null;
alter table private.account_holds add column if not exists until timestamptz;
alter table private.account_holds add column if not exists first_opened_at timestamptz;
alter table private.account_holds add column if not exists done_at timestamptz;
create index if not exists account_holds_kept_idx on private.account_holds (kept);
comment on column private.account_holds.until is 'When this hold ends by itself: only for an account that joined with the email of a kept hold. Null: it lasts until it is taken off.';

insert into private.former_member_rules (tbl, col, action, why) values
  ('private.kept_hold_reports', 'reporter', 'keep', 'that someone was reported, why and when; the name is gone from the profile')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 2. on hold, now with an end ----------
create or replace function private.on_hold(p_uid uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  return exists (select 1 from private.account_holds h where h.member = p_uid and h.ended_at is null and (h.until is null or h.until > now()));
end $$;
create or replace function private.held_ids() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(h.member), '{}') from private.account_holds h where h.ended_at is null and (h.until is null or h.until > now());
$$;

-- how long this hold would be kept if the account were deleted: null while the switch is off, and for one that wouldn't be kept
create or replace function private.hold_kept_months(p_until timestamptz, p_email text) returns integer
language sql stable security definer set search_path = '' as $$
  select s.months from private.kept_hold_settings s where s.id and s.is_on and p_until is null and p_email <> '';
$$;
create or replace function public.my_hold() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from private.account_holds h where h.member = (select auth.uid()) and h.ended_at is null and h.told_on = 'not_sent')
    then '{"email_failed": true}'::jsonb else '{}'::jsonb end || jsonb_build_object('on_hold', private.on_hold(me.uid), 'deleting_at', private.delete_asked_at(me.uid), 'until', h.until,
    'kept_months', private.hold_kept_months(h.until, h.email))
  from (select (select auth.uid()) as uid) me
  left join private.account_holds h on h.member = me.uid and h.ended_at is null and (h.until is null or h.until > now());
$$;

-- ---------- 3. keeping it ----------
-- Called by both ways an account is deleted, with a profile and without. It raises when it can't write, with no word of what
create or replace function private.hold_keep(p_uid uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare h private.account_holds; m integer; k uuid;
begin
  -- a hold with an end came from a kept one: its date stays, and nothing new is kept
  select x.* into h from private.account_holds x where x.member = p_uid and x.ended_at is null and x.until is null and x.email <> '';
  if not found then return; end if;
  select s.months into m from private.kept_hold_settings s where s.id and s.is_on;
  if not found then return; end if;
  insert into private.kept_holds (email, started_at, why, deleted_at, ends_at)
  values (lower(h.email), h.started_at, h.message, now(), now() + make_interval(months => m)) returning id into k;
  insert into private.kept_hold_reports (kept, reporter, reason, note, sent_at)
  select k, r.reporter, r.reason, r.note, r.sent_at from private.person_reports r where r.about = p_uid;
exception when others then
  raise exception 'the hold could not be kept (%)', sqlstate using errcode = 'FS003';
end $$;

create or replace function private.auth_user_deleting() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.delete_waits(old.id) then raise exception 'account on hold' using errcode = 'FS001'; end if;
  -- with no profile there is nothing for make_former_member to do, so the hold is kept and the sign-up of someone who was
  -- on hold is emptied here
  if exists (select 1 from private.account_holds h where h.member = old.id) and not exists (select 1 from public.profiles p where p.id = old.id) then
    perform private.hold_keep(old.id);
    perform private.former_member_signup(old.id);
  end if;
  perform private.make_former_member(old.id);
  return old;
end $$;

do $patch$
declare d text := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure); was text := 'perform private.block_before_account_goes(p_uid);';
begin
  if position('private.hold_keep' in d) = 0 then
    if (length(d) - length(replace(d, was, ''))) / length(was) <> 1 then raise exception 'make_former_member: the text expected was not found once'; end if;
    execute replace(d, was, 'perform private.hold_keep(p_uid);   -- on hold: kept before the reports about them go
  ' || was);
  end if;
end $patch$;

-- ---------- 4. joining again ----------
create or replace function private.kept_hold_joins() returns trigger
language plpgsql security definer set search_path = '' set lock_timeout = '2s' as $$
declare k record;
begin
  -- on the way everyone signs in, so no fault here, a wait included, ever stops one
  begin
    if exists (select 1 from private.kept_hold_settings s where s.id and s.is_on) and not exists (select 1 from public.profiles p where p.id = new.id) then
      select x.id, x.ends_at into k from private.kept_holds x where x.email = lower(new.email) and x.ends_at > now() order by x.ends_at desc, x.id limit 1;
      if found then
        insert into private.account_holds (member, email, kept, until) values (new.id, new.email, k.id, k.ends_at)
        on conflict (member) where ended_at is null do nothing;
      end if;
    end if;
  exception when query_canceled or others then raise warning 'kept_hold_joins: %', sqlstate;
  end;
  return null;
end $$;
-- the first confirmation: made confirmed, or confirmed later. A change of address on a confirmed account is neither
create or replace trigger kept_hold_joins_made after insert on auth.users
  for each row when (new.email_confirmed_at is not null) execute function private.kept_hold_joins();
create or replace trigger kept_hold_joins after update on auth.users
  for each row when (old.email_confirmed_at is null and new.email_confirmed_at is not null) execute function private.kept_hold_joins();

-- ---------- 5. ending ----------
-- taken off: everything kept on that email goes, and every account on hold through it is off hold, and told
create or replace function private.kept_hold_off(p_kept uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare ids uuid[] := array(select y.id from private.kept_holds x join private.kept_holds y on y.email = x.email where x.id = p_kept); h uuid;
begin
  for h in update private.account_holds set ended_at = least(until, clock_timestamp()), ended_by = (select auth.uid()) where kept = any (ids) and ended_at is null returning id loop
    perform private.tell_off_hold(h);
  end loop;
  delete from private.kept_holds where id = any (ids);
end $$;

create or replace function private.kept_holds_end() returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare began timestamptz := clock_timestamp(); n integer; h uuid;
begin
  begin
    -- switched off, and nothing left from when it was on: not even a line in Jobs and emails
    if not exists (select 1 from private.kept_hold_settings s where s.id and s.is_on) and not exists (select 1 from private.kept_holds)
      and not exists (select 1 from private.account_holds x where x.ended_at is null and x.until is not null) then return 0; end if;
    for h in update private.account_holds set ended_at = until where ended_at is null and until <= now() returning id loop
      perform private.tell_hold_ended(h);
    end loop;
    delete from private.kept_holds where ends_at <= now();
    get diagnostics n = row_count;
  exception when others then
    perform private.job_record('kept-holds-end', began, clock_timestamp(), 500, false, 'kept holds past their date not deleted: ' || sqlstate, null);
    return 0;
  end;
  perform private.job_record('kept-holds-end', began, clock_timestamp(), 200, false, null, jsonb_build_object('kept_holds', n));
  return n;
end $$;
select cron.schedule('kept-holds-end', '23 15 * * *', 'select private.kept_holds_end()');

create or replace function public.admin_hold_put(p_member uuid, p_report uuid, p_message text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare words text := nullif(btrim(p_message, E' \t\r\n'), ''); added uuid; other boolean := false;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  if not exists (select 1 from auth.users u where u.id = p_member)
     or exists (select 1 from public.profiles p where p.id = p_member and p.deleted_at is not null) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  if p_member = (select auth.uid()) or private.is_backoffice(p_member)
     or private.admin_kind_has(p_member, 'reports') then   -- an app owner: who may do this to others
    raise exception 'not this account' using errcode = '22023';
  end if;
  if char_length(words) > 2000 then raise exception 'message too long' using errcode = '22023'; end if;
  if p_report is not null and not exists (select 1 from private.person_reports x where x.id = p_report and x.about = p_member) then
    raise exception 'no such report' using errcode = 'P0002';
  end if;
  -- one that ended by itself and the nightly job hasn't closed yet doesn't stand in the way
  update private.account_holds set ended_at = until where member = p_member and ended_at is null and until <= now();
  insert into private.account_holds (member, started_by, message, report, email)
  values (p_member, (select auth.uid()), words, p_report, (select u.email from auth.users u where u.id = p_member))
  on conflict (member) where ended_at is null do nothing returning id into added;
  if added is not null then
    perform private.tell_on_hold(added);
    -- an address known not to work is said now, not when the email is tried
    update private.account_emails e set stopped = v.why from (select private.send_verdict(p_member, null, null, null, 'account_on_hold', 'email') as why) v
    where e.hold = added and e.kind = 'account_on_hold' and e.stopped is null and v.why in ('blocked', 'no_address', 'gone');
  else
    other := words is not null and not exists (select 1 from private.account_holds h where h.member = p_member and h.ended_at is null and h.message = words);
  end if;
  perform private.admin_log('admin_hold_put', 'changed', 'reports', 'member', p_member::text,
    jsonb_build_object('report', p_report, 'already', added is null));
  return case when not other and exists (select 1 from private.account_holds h where h.member = p_member and h.ended_at is null and h.told_on = 'not_sent')
    then '{"email": "not_sent"}'::jsonb else '{}'::jsonb end || jsonb_build_object('state', 'on_hold') || case when other then jsonb_build_object('already', true) else '{}'::jsonb end;
end $$;

create or replace function public.admin_hold_end(p_member uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare ended uuid; k uuid;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  update private.account_holds set ended_at = clock_timestamp(), ended_by = (select auth.uid())
  where member = p_member and ended_at is null and (until is null or until > now()) returning id, kept into ended, k;
  if ended is not null then
    perform private.tell_off_hold(ended);
  elsif not exists (select 1 from auth.users u where u.id = p_member) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  if k is not null then perform private.kept_hold_off(k); end if;
  perform private.admin_log('admin_hold_end', 'changed', 'reports', 'member', p_member::text,
    jsonb_build_object('already', ended is null) || case when k is null then '{}'::jsonb else jsonb_build_object('kept', k) end);
  return jsonb_build_object('state', 'off_hold');
end $$;

create or replace function public.admin_kept_hold_end(p_kept uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare there boolean := exists (select 1 from private.kept_holds x where x.id = p_kept);
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  if p_kept is null then raise exception 'no such hold' using errcode = 'P0002'; end if;
  perform private.kept_hold_off(p_kept);
  perform private.admin_log('admin_kept_hold_end', 'changed', 'reports', 'report', p_kept::text, jsonb_build_object('already', not there));
  return jsonb_build_object('state', 'off_hold');
end $$;

-- ---------- 6. in Reports ----------
-- what a joined-again account is called: its profile's name, or its sign-up's when it has no profile yet
create or replace function private.joined_name(p_member uuid, out first_name text, out full_name text)
language sql stable security definer set search_path = '' as $$
  select n.f, nullif(trim(concat_ws(' ', n.f, n.l)), '') from (
    select 1 as o, p.first_name as f, p.last_name as l, null::timestamptz as at_ from public.profiles p where p.id = p_member
    union all
    select 2, s.first_name, s.last_name, s.created_at from public.signups s join auth.users u on lower(u.email) = lower(s.email) where u.id = p_member) n
  where btrim(concat_ws(' ', n.f, n.l)) <> '' order by n.o, n.at_ desc limit 1;   -- as admin_account_close names them
$$;
create or replace function private.kept_reports(p_kept uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('reason', x.reason, 'note', x.note, 'from', trim(concat_ws(' ', f.first_name, f.last_name)),
    'from_id', x.reporter, 'sent_at', x.sent_at) order by x.sent_at desc, x.id), '[]'::jsonb)
  from private.kept_hold_reports x left join public.profiles f on f.id = x.reporter where x.kept = p_kept;
$$;

-- who joined with a kept email and is on hold by it now: the name of each. Taking any hold on that email off takes them off too
create or replace function private.kept_joined(p_email text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(coalesce(n.full_name, p_email) order by h.started_at, h.id), '[]'::jsonb)
  from private.account_holds h join private.kept_holds k on k.id = h.kept left join lateral private.joined_name(h.member) n on true
  where k.email = p_email and h.ended_at is null and h.until > now();
$$;

create or replace function public.admin_reports_page(p_status text default 'open', p_sort text default 'sent_at', p_dir text default 'desc',
  p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare st text := coalesce(p_status, 'open'); srt text := coalesce(p_sort, 'sent_at'); dsc boolean := private.admin_desc(p_dir);
  lim int := least(greatest(coalesce(p_limit, 50), 1), 200); off_ int := greatest(coalesce(p_offset, 0), 0); r jsonb; hld uuid[] := private.held_ids();
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  if st not in ('open', 'done', 'all', 'hold') then raise exception 'bad status'; end if;
  if srt not in ('about', 'reason', 'from', 'sent_at', 'status') then raise exception 'bad sort'; end if;
  with every as (   -- is_open is null for a kept hold: neither open nor done
    select 'report' as kind, x.id, x.reason, x.sent_at, x.done_at is null as is_open, x.first_opened_at is null and x.done_at is null as is_new, x.about = any (hld) as held,
      (select h.message from private.account_holds h where h.member = x.about and h.ended_at is null) as held_words,
      trim(concat_ws(' ', a.first_name, a.last_name)) as about, trim(concat_ws(' ', f.first_name, f.last_name)) as sender
    from private.person_reports x join public.profiles a on a.id = x.about join public.profiles f on f.id = x.reporter
    union all
    select 'kept', k.id, null, k.deleted_at, null, false, true, null, k.email, '' from private.kept_holds k
    where k.ends_at > now() and not exists (select 1 from private.account_holds h where h.kept = k.id and h.ended_at is null)
    union all
    select 'joined', h.id, null, h.started_at, h.done_at is null, h.first_opened_at is null and h.done_at is null, true, null, coalesce(n.full_name, k.email), ''
    from private.account_holds h join private.kept_holds k on k.id = h.kept left join lateral private.joined_name(h.member) n on true
    where h.ended_at is null and h.until > now()),
  filt as (select * from every where case st when 'hold' then held when 'all' then true else is_open = (st = 'open') end),
  keyed as (
    select filt.*, case srt when 'about' then lower(about) when 'from' then lower(sender)
        when 'reason' then coalesce(array_position(array['unwanted', 'unsafe', 'pretending', 'other'], reason), case kind when 'kept' then 5 else 6 end)::text
        when 'status' then case when is_new then '2' when is_open then '1' when is_open is null then '05' else '0' end
        else to_char(sent_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k from filt),
  pg as (
    select * from (select keyed.*, row_number() over (order by case when dsc then k end desc, case when not dsc then k end, sent_at desc, id) as ord from keyed) n
    where ord > off_ and ord <= off_::bigint + lim)
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('kind', kind, 'id', id, 'about', about, 'reason', reason, 'from', sender, 'sent_at', sent_at,
        'status', case when is_open then 'open' when not is_open then 'done' end, 'hold_message', held_words, 'new', is_new, 'on_hold', held) order by ord) from pg), '[]'::jsonb),
    'total', (select count(*) from filt),
    'counts', (select jsonb_build_object('open', count(*) filter (where is_open), 'done', count(*) filter (where not is_open), 'all', count(*),
        'hold', count(*) filter (where held)) from every)) into r;
  perform private.admin_log('admin_reports_page', 'opened', 'reports', 'report', null, jsonb_build_object('status', st));
  return r;
end $$;

create or replace function public.admin_report_open(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  update private.person_reports set first_opened_at = clock_timestamp() where id = p_id and first_opened_at is null;
  select jsonb_build_object('kind', 'report', 'id', x.id, 'about', trim(concat_ws(' ', a.first_name, a.last_name)), 'reason', x.reason,
      'from', trim(concat_ws(' ', f.first_name, f.last_name)), 'sent_at', x.sent_at,
      'status', case when x.done_at is null then 'open' else 'done' end, 'new', false, 'note', x.note, 'about_id', x.about,
      'about_line', concat_ws(' · ', nullif(trim(a.roles), ''), nullif(trim(a.city), '')), 'avatar_path', a.avatar_path,
      'from_first', f.first_name, 'about_first', a.first_name, 'hold_since', h.started_at, 'hold_until', h.until, 'hold_email', h.told_on,
      'deleting_at', case when h.id is not null then private.delete_asked_at(x.about) end,
      'kept_months', case when private.delete_asked_at(x.about) is not null then private.hold_kept_months(h.until, h.email) end,
      'can_reply', private.may_send(x.reporter, null, null, null, 'report_reply', 'email'),
      'replies', (select coalesce(jsonb_agg(jsonb_build_object('message', q.message, 'sent_at', q.sent_at, 'email', q.email) order by q.sent_at), '[]'::jsonb)
        from private.person_report_replies q where q.report = x.id),
      'reported', (select count(*) from private.person_reports y where y.about = x.about),
      'reporters', (select count(distinct y.reporter) from private.person_reports y where y.about = x.about),
      'only_admin', private.only_admin_names(x.about),
      'blocked_by', (select count(distinct b.blocker) from private.person_blocks b where b.blocked = x.about)) into r
  from private.person_reports x join public.profiles a on a.id = x.about join public.profiles f on f.id = x.reporter
  left join private.account_holds h on h.member = x.about and h.ended_at is null and (h.until is null or h.until > now())
  where x.id = p_id;
  if r is null then   -- an account that joined with the email of a kept hold
    update private.account_holds set first_opened_at = clock_timestamp()
    where id = p_id and kept is not null and ended_at is null and until > now() and first_opened_at is null;
    select jsonb_build_object('kind', 'joined', 'id', h.id, 'about', coalesce(n.full_name, k.email), 'about_first', n.first_name, 'about_id', h.member,
        'avatar_path', p.avatar_path, 'email', k.email, 'reason', null, 'from', '', 'sent_at', h.started_at, 'status', case when h.done_at is null then 'open' else 'done' end,
        'new', false, 'hold_since', h.started_at, 'hold_until', h.until, 'kept_months', null, 'deleting_at', private.delete_asked_at(h.member), 'deleted_at', k.deleted_at, 'why', k.why, 'reports', private.kept_reports(k.id)) into r
    from private.account_holds h join private.kept_holds k on k.id = h.kept left join public.profiles p on p.id = h.member
    left join lateral private.joined_name(h.member) n on true
    where h.id = p_id and h.ended_at is null and h.until > now();
  end if;
  if r is null then   -- a kept hold nobody has joined with
    select jsonb_build_object('kind', 'kept', 'id', k.id, 'about', k.email, 'about_first', null, 'about_id', null, 'avatar_path', null, 'email', k.email,
        'reason', null, 'from', '', 'sent_at', k.deleted_at, 'status', null, 'new', false, 'hold_since', k.started_at, 'hold_until', k.ends_at, 'kept_months', null, 'deleting_at', null,
        'deleted_at', k.deleted_at, 'why', k.why, 'reports', private.kept_reports(k.id), 'joined', private.kept_joined(k.email)) into r
    from private.kept_holds k where k.id = p_id and k.ends_at > now();
  end if;
  if r is null then raise exception 'no such report' using errcode = 'P0002'; end if;
  perform private.admin_log('admin_report_open', 'opened', 'reports', 'report', p_id::text, '{}'::jsonb);
  return r;
end $$;

create or replace function public.admin_report_done(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare changed boolean;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  update private.person_reports set done_at = clock_timestamp() where id = p_id and done_at is null;
  changed := found;
  if not changed then
    update private.account_holds set done_at = clock_timestamp() where id = p_id and kept is not null and ended_at is null and until > now() and done_at is null;
    changed := found;
  end if;
  if not changed and not exists (select 1 from private.person_reports where id = p_id)
     and not exists (select 1 from private.account_holds where id = p_id and kept is not null and ended_at is null and until > now()) then
    raise exception 'no such report' using errcode = 'P0002';
  end if;
  perform private.admin_log('admin_report_done', 'changed', 'reports', 'report', p_id::text, jsonb_build_object('already', not changed));
  return jsonb_build_object('state', 'done');
end $$;

-- a number and nobody's name, so it writes no line
create or replace function public.admin_reports_open_count() returns integer
language sql stable security definer set search_path = '' as $$
  select case when private.admin_can('reports') then (select count(*)::integer from private.person_reports where done_at is null)
    + (select count(*)::integer from private.account_holds where kept is not null and ended_at is null and until > now() and done_at is null) end;
$$;

-- ---------- 7. who may call what ----------
revoke all on function private.hold_kept_months(timestamptz, text), private.hold_keep(uuid), private.kept_hold_joins(), private.kept_hold_off(uuid), private.kept_holds_end(),
  private.joined_name(uuid), private.kept_reports(uuid), private.kept_joined(text) from public, anon, authenticated;
revoke all on function public.admin_kept_hold_end(uuid) from public, anon;
grant execute on function public.admin_kept_hold_end(uuid) to authenticated;
