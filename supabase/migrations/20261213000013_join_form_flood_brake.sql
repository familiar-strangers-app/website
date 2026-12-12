-- Ticket 13 (review fixes, B 5): the join form refuses a flood.
-- Spec: vault App/Tickets/review-fixes/spec.md, "Join form and email plan (B 5, B 6)".
--
-- What changes
--   * private.join_form_settings (new, one row): the two numbers, changed by hand without a migration:
--       per_minute    how many sign-ups the database takes in any one minute, all addresses together (default 20)
--       thanks_delay  how long a sign-up waits before its thank-you email is due (default 5 minutes)
--     e.g. update private.join_form_settings set per_minute = 30;   Nobody but the database owner reads or writes it.
--   * signups_brake (new BEFORE INSERT trigger on public.signups, runs before signups_source): counts the sign-ups
--     made in the last minute and refuses the row once there are per_minute of them. It counts every address alike,
--     since plus-tagged addresses beat the one-row-per-address brake. A quick count refuses at once when the limit is
--     already reached; below it, the deciding count happens under a transaction-wide lock, so many inserts in the same
--     instant are counted one after another: no overshoot. A refused row is never written,
--     so it writes no consent rows and queues no email. The refusal is SQLSTATE PT429, which PostgREST answers as
--     HTTP 429 with code 'PT429' and message 'signups_busy', and nothing else: a stranger learns only "try again".
--     An array of rows in one request counts each row (each row's count sees the rows before it in the same
--     statement), so a batch that starts below the limit and crosses it is refused whole: none of it is written.
--   * signup_thanks_due(): picks a sign-up only once it is thanks_delay old, so the thank-you goes a few minutes
--     after the sign-up instead of within the minute. Same job (`emails`, pg_cron `invite-emails`, every minute),
--     same claim and retry; no new job.
-- Only the join form inserts into signups; the admin's approval and the welcome email only update rows, so they
-- aren't counted or refused. Safe to run twice.

create table if not exists private.join_form_settings (
  id boolean primary key default true check (id),
  per_minute integer not null default 20 check (per_minute between 1 and 10000),
  thanks_delay interval not null default interval '5 minutes'
    check (thanks_delay >= interval '0' and thanks_delay <= interval '1 day')
);
alter table private.join_form_settings enable row level security;
insert into private.join_form_settings (id) values (true) on conflict (id) do nothing;

create or replace function private.signups_brake() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim integer; n integer;
begin
  select s.per_minute into lim from private.join_form_settings s where s.id;
  lim := coalesce(lim, 20);
  -- First a count without the lock: during a flood most inserts are refused here at once, so they don't queue behind
  -- each other (anon has a 3-second statement timeout). This count can only be too low (sign-ups not yet committed
  -- are invisible), never too high, so it never refuses a sign-up the locked count would take.
  select count(*) into n from public.signups s where s.created_at > clock_timestamp() - interval '1 minute';
  if n >= lim then
    raise exception using errcode = 'PT429', message = 'signups_busy';
  end if;
  -- Below the limit: count again under the lock, so parallel inserts can't all see the same count. Each waits for
  -- the one before it to commit (or fail), and the recount, a new statement, sees it. This count decides: no overshoot.
  perform pg_advisory_xact_lock(hashtext('public.signups brake'));
  select count(*) into n from public.signups s where s.created_at > clock_timestamp() - interval '1 minute';
  if n >= lim then
    raise exception using errcode = 'PT429', message = 'signups_busy';
  end if;
  return new;
end $$;
revoke all on function private.signups_brake() from public, anon, authenticated;

create or replace trigger signups_brake before insert on public.signups
  for each row execute function private.signups_brake();

create or replace function public.signup_thanks_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; wait interval;
begin
  select s.thanks_delay into wait from private.join_form_settings s where s.id;
  wait := coalesce(wait, interval '5 minutes');
  for r in
    select s.id, s.email, s.first_name from public.signups s
    where s.thanks_sent_at is null and s.created_at > now() - interval '2 days' and s.created_at <= now() - wait
    order by s.created_at limit least(greatest(coalesce(lim, 20), 1), 50)
    for update of s skip locked
  loop
    update public.signups set thanks_sent_at = now() where id = r.id;
    if exists (select 1 from public.email_blocks b where b.email = lower(r.email) and b.cleared_at is null) then
      update public.signups set thanks_resend_id = 'blocked' where id = r.id;
      continue;
    end if;
    out := out || jsonb_build_object('signup_id', r.id, 'email', r.email, 'first_name', r.first_name);
  end loop;
  return out;
end $$;
revoke all on function public.signup_thanks_due(integer) from public, anon, authenticated;
grant execute on function public.signup_thanks_due(integer) to service_role;
