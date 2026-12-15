-- The email ledger forgets a deleted member and is pruned; the News wire's cover reminder is in the app only
-- (review fixes, tickets 55 and 56), 15 Dec 2026.
--
-- Ticket 55, private.email_tries (made by 20261214195534_emails_retried_jobs_kept.sql)
--   * Deleting an account (private.make_former_member, in the same transaction) removes every ledger row of kind
--     invite, reminder or cover_reminder whose ref ends ':<their id>' (private.email_tries_forget). Matched on the end
--     of the ref within those three kinds, never by joining on event_invites, reminders_sent or wire_cover_reminders:
--     a series edit can delete the night a reminder was for, and a key join then misses the row. It reads no text
--     anyone wrote. The other six kinds hold no member id.
--   * Daily (pg_cron `email-tries-prune`, plain SQL, 16:53 UTC), private.email_tries_prune() removes rows sent more
--     than 30 days ago and rows let go more than 30 days ago. Stuck rows stay: pruning one would hand a stuck
--     wire_approval or wire_claim email out again, since only the ledger holds those back. A row still inside its retry
--     window (not sent, not given up, not let go, under 5 tries) has neither date set, so the prune can't match it.
--     No alarm watches the job: job_health() reads only jobs called through call_edge.
-- Ticket 56, the cover reminder (Tim, 15 Dec: "actually just keep it in app - drop the email")
--   * private.message_kinds gets 'wire_cover_due' (transactional, like wire_approval). It is registered before anything
--     below asks about it: an unregistered kind makes send_verdict raise.
--   * private.wire_cover_tick asks the one check (may_send, channel 'app') for each admin before it writes the
--     reminder row and the Updates notice, and writes neither when the answer is no. In the app only an account being
--     deleted is refused (email blocks are about email). The row it writes is never due for email (email_due_at null).
--   * public.wire_cover_reminders_due hands out nothing. Each call lets go every reminder still waiting, the way the
--     queue already let go a reminder no longer needed (email_sent_at and email_id 'not-needed' on the row, let_go_at
--     in the ledger), so nothing is sent and nothing looks stuck. It keeps its argument, its answer (now always []) and
--     its grants, as do wire_cover_reminder_sent and wire_cover_reminder_retry (unchanged here): the live `emails` edge
--     function still calls all three.
--
-- Nothing is dropped; no grant is added for anon or authenticated. make_former_member is patched in place, as tickets
-- 28 and 29 patched it. The function bodies delete ledger rows when they run; the file itself deletes nothing.
-- Safe to run twice.

-- ---------- 1. the kind of message (above everything that asks about it) ----------
insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about) values
  ('wire_cover_due', 'transactional', null, true, false, 'The News wire''s reminder to pick the weekly cover. In the app only (Updates), to admins; the email was dropped on 15 Dec 2026.')
on conflict (kind) do update set class = excluded.class, consent_scope = excluded.consent_scope,
  default_on = excluded.default_on, follow_switch = excluded.follow_switch, about = excluded.about;

-- ---------- 2. the ledger forgets a deleted member ----------
-- Every invite, reminder and cover reminder row whose ref ends in the member's id (the three kinds that hold one).
create or replace function private.email_tries_forget(p_uid uuid) returns void
language sql security definer set search_path = '' as $$
  delete from private.email_tries t
  where p_uid is not null and t.kind in ('invite', 'reminder', 'cover_reminder')
    and right(t.ref, 37) = ':' || p_uid::text;
$$;
revoke all on function private.email_tries_forget(uuid) from public, anon, authenticated;

-- make_former_member calls it before the rules loop. Patched in place: the loop's first line must occur once, or this
-- stops.
do $patch$
declare d text := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
  anchor text := 'for r in select tbl, col from private.former_member_rules';
begin
  if position('private.email_tries_forget' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'make_former_member: the rules loop was not found once'; end if;
    d := replace(d, anchor, '-- ticket 55: the email ledger forgets them (every invite, reminder and cover reminder row ending in their id)
  perform private.email_tries_forget(p_uid);

  ' || anchor);
    execute d;
  end if;
end $patch$;

-- ---------- 3. the ledger is pruned ----------
-- Sent or let go more than 30 days ago. Never a stuck row, never one inside its retry window. Returns how many went.
create or replace function private.email_tries_prune() returns integer
language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  delete from private.email_tries t
  where (t.sent_at is not null and t.sent_at < now() - interval '30 days')
     or (t.let_go_at is not null and t.let_go_at < now() - interval '30 days');
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function private.email_tries_prune() from public, anon, authenticated;

-- ---------- 4. the cover reminder: in the app only, after the check ----------
-- As 20261207032415_wire_weekly_switch.sql made it, with two changes: each admin is asked of the one check (channel
-- 'app') before the row and the notice are written, and the row is never due for email.
create or replace function private.wire_cover_tick(p_at timestamptz default now()) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare cur date := private.wire_cover_week(p_at); nxt date := cur + 7; auto uuid; rk text; n int := 0; picked boolean := false;
begin
  if private.wire_weekly_active(cur) and not exists (select 1 from public.wire_covers where week = cur) then
    auto := private.wire_cover_auto(cur);
    if auto is not null then
      insert into public.wire_covers (week, promo_id, automatic, picked_at) values (cur, auto, true, p_at) on conflict do nothing;
      insert into public.wire_audit (actor, action, target_kind, target_id, detail) values (null, 'cover_auto', 'promo', auto, jsonb_build_object('week', cur));
      picked := true;
    end if;
  end if;
  if private.wire_weekly_active(nxt) and not exists (select 1 from public.wire_covers where week = nxt) then
    rk := case when p_at >= private.wire_akl(nxt - 1) + interval '18 hours' then 'sunday'
                 when p_at >= private.wire_akl(nxt - 2) + interval '10 hours' then 'saturday' end;
    -- Saturday's is skipped once Sunday's is due, so a late start never sends both at once
    if rk is not null and not exists (select 1 from public.wire_cover_reminders r where r.week = nxt and r.kind = 'sunday') then
      with sent as (
        insert into public.wire_cover_reminders (week, kind, profile_id, created_at, email_due_at)
        select nxt, rk, a.user_id, p_at, null from private.admins a join public.profiles pr on pr.id = a.user_id
        where pr.deleting_at is null
          and not exists (select 1 from public.wire_cover_reminders r where r.week = nxt and r.kind = rk and r.profile_id = a.user_id)
          -- the one check: in the app, to an admin (ticket 56)
          and private.may_send(a.user_id, null, null, null, 'wire_cover_due', 'app')
        on conflict do nothing returning profile_id)
      insert into public.notifications (profile_id, kind, created_at) select profile_id, 'wire_cover_due', p_at from sent;
      get diagnostics n = row_count;
    end if;
  end if;
  return jsonb_build_object('week', cur, 'weekly', private.wire_weekly_active(cur) or private.wire_weekly_active(nxt), 'auto', picked, 'reminded', n);
end $$;

-- Retired: hands out nothing. Whatever is still waiting is let go as a reminder no longer needed always was.
create or replace function public.wire_cover_reminders_due(lim integer default 20) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  with m as (
    update public.wire_cover_reminders m set email_sent_at = now(), email_id = 'not-needed'
    where m.email_sent_at is null
    returning m.week, m.kind, m.profile_id)
  update private.email_tries t set let_go_at = now() from m
  where t.kind = 'cover_reminder' and t.ref = to_char(m.week, 'YYYY-MM-DD') || ':' || m.kind || ':' || m.profile_id::text and t.sent_at is null;
  return '[]'::jsonb;
end $$;

-- ---------- 5. the daily prune ----------
-- cron.schedule with the same name replaces the command, so a second run changes nothing.
select cron.schedule('email-tries-prune', '53 16 * * *', $cron$ select private.email_tries_prune() $cron$);
