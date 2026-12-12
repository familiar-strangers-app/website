-- Deletion that works (ticket 28; review report B 1). Builds on 20261212200000_former_member.sql (ticket 27), which made
-- deleting the sign-in leave a former member, in one transaction, from a trigger on auth.users.
--
--   1. All or nothing: public.prepare_account_delete does its work only inside the deletion itself (make_former_member
--      sets fs.former_member first). The account-delete function used to call it on its own before deleting the
--      sign-in, so a deletion that then failed had already handed the member's events on; called that way it now
--      changes nothing (the function deployed before this one still calls it, harmlessly).
--   2. Events on the way out: each business event and series the member hosts goes to another admin of that business,
--      and each move is kept in event_handovers (ticket 15's record), as event_hand_on keeps it. handed_by is empty on
--      these rows: nobody handed it over, the host's account was deleted. A former member never hosts (Tim, 12 Dec):
--      everything upcoming they still host after that (their own events, and a business's when no other admin is left)
--      is cancelled, not deleted, so the people who RSVPed still see it, marked cancelled. Past events stay as they were.
--   3. The sign-up record: the member's row in signups (the one they joined from, and any with their sign-in address)
--      keeps how they came in (came_via, brought_by, card, share, event, invite, invited_by, dates, consent wording) and
--      loses who they are: the email becomes a random former-…@former.invalid address that can't be read or matched,
--      names and city become '-', the rest of what they typed is cleared, and approved is false. Someone who comes back
--      with the same address is a new sign-up, waiting for a new yes. thanks_sent_at is stamped if it was empty, so the
--      join form's thank-you (ticket 13) never goes to the scrambled address. Consent rows are not touched here: they
--      keep the address as the proof of consent (ticket 27).
--   4. No other door to deleting a member: members lose the table-wide DELETE on profile_private (the app never deletes
--      it; the profiles DELETE went in ticket 27).
--   5. A deleted account's token, valid until it runs out, uploads and removes no pictures (storage isn't behind the
--      API gate of ticket 27).
--   6. Failed deletions are kept where an admin sees them: account-delete records each failure in
--      private.account_delete_failures, and link_health() (the live check, every 30 minutes, which emails Tim) reports
--      how many are open, counts only.
--   7. A cancelled event takes nobody new: a former member's series makes no more nights, event search shows a
--      cancelled event only to its guests and the people who run it, and nobody RSVPs going or maybe to it.
--
-- Pointers with no foreign key (report 07, finding 12), by Tim's rule of 12 Dec (structured fields that are the member's
-- own go; other people's records stay): every one that can name a member is someone else's record or the record of an
-- address, so each is kept, pointing at the former member, as a foreign key with a "keep" rule would:
--   hear_from.sender_id, email_links.sender_id (another member's mute of them, links in emails another member got),
--   guest_email_links.sender_id, guest_email_stops.sender_id (a guest's stop link and stop, which must keep working),
--   conversation_links.target (another member's private note: ticket 29), private.search_text.key (another member's
--   own note about them, kind 'note': ticket 29; their own entries are deleted by ticket 27), event_handovers.from_host,
--   to_host, handed_by (who handed what to whom, kept on purpose), private.admin_audit.actor (what an admin did),
--   wire_reach.via_ref, wire_audit.target_id (the News wire's record). The member's own rows in these tables go with
--   ticket 27's delete rules (hear_from, email_links and conversation_links by their owner column).
--
-- Safe to run twice.

-- ---------- 1 and 2. events handed over inside the deletion, and recorded ----------
create or replace function public.prepare_account_delete(p_uid uuid)
returns void language plpgsql security definer set search_path = ''
as $$
declare r record; v_to uuid;
begin
  -- only inside make_former_member: a call on its own changes nothing, so a deletion that fails later leaves all as it was
  if p_uid is null or coalesce(current_setting('fs.former_member', true), '') <> p_uid::text then return; end if;
  -- ticket 30: a business whose only admin this is goes to the office account here
  for r in select s.id, s.business_id from public.event_series s
           where s.host_id = p_uid and s.business_id is not null order by s.id for update loop
    select bm.profile_id into v_to from public.business_members bm
    where bm.business_id = r.business_id and bm.role = 'admin' and bm.profile_id <> p_uid order by bm.profile_id limit 1;
    continue when v_to is null;
    update public.event_series set host_id = v_to where id = r.id;
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_by)
    values (null, r.id, r.business_id, p_uid, v_to, null);
  end loop;
  for r in select e.id, e.series_id, e.business_id from public.events e
           where e.host_id = p_uid and e.business_id is not null order by e.id for update loop
    select bm.profile_id into v_to from public.business_members bm
    where bm.business_id = r.business_id and bm.role = 'admin' and bm.profile_id <> p_uid order by bm.profile_id limit 1;
    continue when v_to is null;
    update public.events set host_id = v_to where id = r.id;
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_by)
    values (r.id, r.series_id, r.business_id, p_uid, v_to, null);
  end loop;
  -- a former member never hosts (Tim, 12 Dec): whatever they still host that hasn't started (their own events, and
  -- events and series nights of a business with no other admin) is cancelled, and kept for the people who RSVPed.
  -- Events that have started or are past stay exactly as they were.
  update public.events e set cancelled = true
  where not coalesce(e.cancelled, false) and e.starts_at > now()
    and (e.host_id = p_uid or e.series_id in (select s.id from public.event_series s where s.host_id = p_uid));
end $$;
revoke all on function public.prepare_account_delete(uuid) from public, anon, authenticated;
grant execute on function public.prepare_account_delete(uuid) to service_role;

-- ---------- 3. the sign-up record ----------
create or replace function private.former_member_signup(p_uid uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.signups s set
    email = 'former-' || substr(md5(gen_random_uuid()::text), 1, 16) || '@former.invalid',
    first_name = '-', last_name = '-', city = '-', roles = null, handle = null, linkedin = null, work_email = null,
    company = null, heard_about = null, referrer = null, utm = '{}'::jsonb, topics = '{}'::text[],
    host_interest = null, share_interest = null, approved = false,
    thanks_sent_at = coalesce(s.thanks_sent_at, now())
  where s.id = (select p.joined_signup from public.profiles p where p.id = p_uid)
     or lower(s.email) = (select lower(u.email) from auth.users u where u.id = p_uid);
  -- stops pressed as a guest at their sign-in address are carried afresh if they join again (ticket 34's carry)
  update public.guest_email_stops g set carried_at = null
  where g.email = (select lower(u.email) from auth.users u where u.id = p_uid);
end $$;
revoke all on function private.former_member_signup(uuid) from public, anon, authenticated;

-- A scrambled sign-up is nobody's: it is never waiting, never counted, and nobody approves or declines it.
-- signup_status (as 20261207043843_admin_tables_7b.sql makes it, plus 'former') drives the admin lists and counts, so
-- the row only shows under "all", as a former member.
create or replace function private.signup_status(s public.signups) returns text
language sql stable set search_path = '' as $$
  select case when s.email like 'former-%@former.invalid' then 'former'
              when s.approved then 'approved' when s.declined_at is not null then 'declined' else 'waiting' end;
$$;
revoke all on function private.signup_status(public.signups) from public, anon, authenticated;
create or replace function private.former_signup_stays() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.email like 'former-%@former.invalid'
     and (new.approved or new.declined_at is distinct from old.declined_at or new.email is distinct from old.email) then
    raise exception 'this sign-up belongs to a deleted account' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.former_signup_stays() from public, anon, authenticated;
drop trigger if exists former_signup_stays on public.signups;
create trigger former_signup_stays before update on public.signups
  for each row execute function private.former_signup_stays();

-- make_former_member calls it at the place ticket 27 left for it. Patched in place, like link_health below, so the rest
-- of the function stays exactly as ticket 27 made it.
-- Hooked in before the statement that retires the handle (matched as text, whatever its indent or comments: it must
-- occur once, or this stops).
do $patch$
declare d text := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
  anchor text := 'insert into private.retired_handles';
begin
  if position('private.former_member_signup' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'make_former_member: the retired_handles insert was not found once'; end if;
    d := replace(d, anchor, '-- ticket 28: the sign-up record keeps how they came in and loses who they are (pointers with no foreign key
  -- are kept: 20261213000128_deletion_works.sql says why, one by one)
  perform private.former_member_signup(p_uid);
  ' || anchor);
    execute d;
  end if;
end $patch$;

-- ---------- 4. no other door ----------
revoke delete on public.profile_private from authenticated, anon;

-- ---------- 5. a deleted account's token can't touch pictures ----------
-- As in 20261213000014_event_rights.sql, plus the former member's refusal.
create or replace function private.can_write_media(p_name text)
 returns boolean language plpgsql stable security definer set search_path to 'public'
as $function$
declare f text[] := storage.foldername(p_name); v_id uuid;
begin
  if coalesce(array_length(f, 1), 0) < 2 then return false; end if;
  begin v_id := f[2]::uuid; exception when others then return false; end;
  if exists (select 1 from public.profiles p where p.id = auth.uid() and p.deleted_at is not null) then return false; end if;
  return case f[1]
    when 'u' then v_id = auth.uid()
    when 'b' then private.is_business_admin(v_id)
    when 'e' then private.can_manage_event(v_id)
    when 's' then exists (select 1 from event_series es where es.id = v_id and private.is_business_admin(es.business_id))
    else false end;
end $function$;

-- ---------- 6. failed deletions, where an admin sees them ----------
-- One row per failure: the database step (the account is untouched) or the pictures (the account is gone, its pictures
-- under media/u/<id> are not). profile_id has no foreign key, so the row outlives whatever becomes of the account.
-- Which rows count as open: see account_delete_failures_open below (supabase/app.md says the same).
create table if not exists private.account_delete_failures (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null,
  via text not null check (via in ('now', 'daily')),
  step text not null check (step in ('database', 'pictures')),
  error text,
  failed_at timestamptz not null default now(),
  cleared_at timestamptz
);
create index if not exists account_delete_failures_profile_idx on private.account_delete_failures (profile_id);
revoke all on private.account_delete_failures from public, anon, authenticated;
comment on table private.account_delete_failures is 'Account deletions that failed (account-delete). Counted by link_health(); cleared by hand.';

create or replace function public.account_delete_failed(p_uid uuid, p_via text, p_step text, p_error text) returns void
language sql security definer set search_path = '' as $$
  insert into private.account_delete_failures (profile_id, via, step, error) values (p_uid, p_via, p_step, left(p_error, 500));
$$;
revoke all on function public.account_delete_failed(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.account_delete_failed(uuid, text, text, text) to service_role;

-- open failures: pictures not yet removed (cleared when account-delete removes them, after the deletion or in the daily
-- sweep), and database failures of the last 2 days for an account still there. A later deletion that works closes a
-- database failure (the account is gone); a member who keeps the account stops failing, so it closes after 2 days; a
-- hidden account the daily job keeps failing on records a new failure each day, so it stays open.
create or replace function private.account_delete_failures_open() returns integer
language sql stable security definer set search_path = '' as $$
  select count(*)::int from private.account_delete_failures f
  where f.cleared_at is null
    and (f.step = 'pictures'
         or (f.failed_at > now() - interval '2 days'
             and exists (select 1 from public.profiles p where p.id = f.profile_id and p.deleted_at is null)))
$$;
revoke all on function private.account_delete_failures_open() from public, anon, authenticated;

-- the pictures of a former member are gone (account-delete, after the deletion or in the daily sweep)
create or replace function public.account_delete_pictures_done(p_uid uuid) returns void
language sql security definer set search_path = '' as $$
  update private.account_delete_failures set cleared_at = now() where profile_id = p_uid and step = 'pictures' and cleared_at is null;
$$;
revoke all on function public.account_delete_pictures_done(uuid) from public, anon, authenticated;
grant execute on function public.account_delete_pictures_done(uuid) to service_role;

-- whose folder the daily run sweeps: former members of the last week, and any whose pictures were left
create or replace function public.accounts_pictures_to_sweep() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.profiles p where p.deleted_at > now() - interval '7 days'
  union
  select f.profile_id from private.account_delete_failures f where f.step = 'pictures' and f.cleared_at is null
$$;
revoke all on function public.accounts_pictures_to_sweep() from public, anon, authenticated;
grant execute on function public.accounts_pictures_to_sweep() to service_role;

-- link_health() says how many are open (counts only, no member named). Patched in place, as ticket 27 patched it.
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
  anchor text := 'res := jsonb_build_object(''ok'', cardinality(problems) = 0';
begin
  if position('account deletions failed' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'link_health: the result line was not found once'; end if;
    d := replace(d, anchor, 'begin
    n := n + 1;
    k := private.account_delete_failures_open();
    if k > 0 then problems := problems || (''account deletions failed: '' || k || '' (private.account_delete_failures)''); end if;
  exception when others then problems := problems || (''account deletion check broke: '' || sqlerrm);
  end;
  ' || anchor);
    execute d;
  end if;
end $patch$;

-- ---------- 7. a cancelled event stays for its guests and takes nobody new ----------
-- Cancelled is the state the app already has (events.cancelled, used for a series night; the event page says "This
-- event has been cancelled", the app "This night is cancelled"). Section 2 sets it for what a deleted member hosted.
-- Reminders (reminders_due), invite emails (invite_emails_due, guest_invite_emails_due), "invites for me", the
-- calendar, map, search_v2 and the public business page already skip cancelled events.

-- 7a. A series whose host is a former member makes no more nights. Patched in place: the rest of fill_series stays.
do $patch$
declare d text := pg_get_functiondef('private.fill_series(uuid)'::regprocedure);
  anchor text := 'if not found then return; end if;';
begin
  if position('former member hosts no more nights' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'fill_series: its first return was not found once'; end if;
    d := replace(d, anchor, anchor || '
  -- a former member hosts no more nights (ticket 28)
  if exists (select 1 from profiles p where p.id = s.host_id and p.deleted_at is not null) then return; end if;');
    execute d;
  end if;
end $patch$;

-- 7b. Event search leaves out a cancelled event, except for someone who RSVPed going or maybe, or who runs it.
do $patch$
declare d text := pg_get_functiondef('public.find_events(text, integer)'::regprocedure);
  anchor text := 'private.search_norm(b.name)) like all (words)';
begin
  if position('a cancelled event: only for' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'find_events: the event filter was not found once'; end if;
    d := replace(d, anchor, anchor || '
        -- a cancelled event: only for its guests and the people who run it (ticket 28)
        and (not coalesce(e.cancelled, false) or private.can_manage_event(e.id)
             or exists (select 1 from rsvps r where r.event_id = e.id and r.profile_id = uid and r.status in (''going'', ''maybe'')))');
    execute d;
  end if;
end $patch$;

-- 7c. Nobody RSVPs going or maybe to a cancelled event; saying "not going" still works.
create or replace function private.rsvp_not_cancelled() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status in ('going', 'maybe') and (tg_op = 'INSERT' or old.status is distinct from new.status)
     and exists (select 1 from public.events e where e.id = new.event_id and e.cancelled) then
    raise exception 'this event is cancelled' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.rsvp_not_cancelled() from public, anon, authenticated;
drop trigger if exists rsvp_not_cancelled on public.rsvps;
create trigger rsvp_not_cancelled before insert or update of status on public.rsvps
  for each row execute function private.rsvp_not_cancelled();
