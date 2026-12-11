-- Thank-you email when someone joins the list (7 Dec 2026, Tim asked): "Hi <name>, thanks for joining…",
-- sent within a minute of the join form, before Tim approves them. The approval ("You're in") email is unchanged.
-- Sent by the `emails` edge function (pg_cron `invite-emails`, every minute), the same way as the confirm emails:
-- claimed before sending so two runs never send it twice, put back in the queue if Resend refuses it.
-- Bounces and complaints already block the address (record_email_event), so a bad address isn't tried again.

alter table public.signups add column if not exists thanks_sent_at timestamptz;
alter table public.signups add column if not exists thanks_resend_id text;
-- No member grants: only the email job reads these, through the functions below.

-- Everyone who joined before this email existed is marked as done, so nobody gets a late thank-you.
update public.signups set thanks_sent_at = created_at, thanks_resend_id = 'before-thanks-email' where thanks_sent_at is null;

create index if not exists signups_thanks_due_idx on public.signups (created_at) where thanks_sent_at is null;

create or replace function public.signup_thanks_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb;
begin
  for r in
    select s.id, s.email, s.first_name from public.signups s
    where s.thanks_sent_at is null and s.created_at > now() - interval '2 days'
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

create or replace function public.signup_thanks_sent(p_signup uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  update public.signups set thanks_resend_id = p_resend_id where id = p_signup;
$$;

create or replace function public.signup_thanks_retry(p_signup uuid) returns void
language sql security definer set search_path = '' as $$
  update public.signups set thanks_sent_at = null where id = p_signup and thanks_resend_id is null;
$$;

revoke all on function public.signup_thanks_due(integer), public.signup_thanks_sent(uuid, text), public.signup_thanks_retry(uuid)
  from public, anon, authenticated;
grant execute on function public.signup_thanks_due(integer), public.signup_thanks_sent(uuid, text), public.signup_thanks_retry(uuid)
  to service_role;
