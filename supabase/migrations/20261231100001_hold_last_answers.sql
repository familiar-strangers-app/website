-- On hold, and closing an account: the designer's last answers of 31 Dec (new look, ticket 58 part 4). It comes after
-- 20261230225344_hold_answers.sql, 20261230233501_account_closing.sql and 20261231002643_kept_holds.sql.
--
-- The words used here: Kit is on hold. Two functions are made again, with the same arguments, answers and grants but for what is said here.
--
--   * public_event, for a private event (visibility 'hidden') that Kit is still going to: the event, for Kit alone. Its answer is
--     private.event_page_json's for someone on hold (title, day, place, the street address while they're going, the business that
--     runs it, "on_hold" and "my_rsvp") with no description in any language, and one more key, "private_going": true. "members_only" is
--     false in it: that key asks for the short page, which tells a reader to sign in and has no calendar, and a page opened before
--     "private_going" existed goes by it. It names no guest. Any other answer of Kit's, or none, gives the private answer it gave before, and so does an event Kit has no right to see.
--     Who is given the description, in any language, is private.event_page_json's to say (20261231100005_event_translations_with_description.sql).
--     Either file can be applied first; apply them together. guest_invite_view stays as it is.
--   * admin_account_close:
--     - the name typed to confirm may be in any capitals. As before, spaces around it or doubled, and which apostrophe, don't
--       count either; anything else does.
--     - {"state": "closed", "email": "not_sent"} when the address is known not to work, by the check every email asks
--       (private.send_verdict), or when there is none. The account is closed all the same. The email is given up there and then,
--       as admin_hold_put does, so its address and first name aren't kept waiting. An account closed before ("already") doesn't say.
--
-- No new grant. Adds only. Safe to run twice. Test: tools/rollback_tests/hold_last_answers_checks.sql.

-- ---------- 1. a private event, for someone on hold who is still going ----------
create or replace function public.public_event(p_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare e public.events; b public.businesses; pb public.businesses; held boolean := private.on_hold((select auth.uid())); my_status text;
begin
  select * into e from public.events where id = p_id;
  if not found then return null; end if;
  if e.visibility = 'hidden' then
    if held then select r.status into my_status from public.rsvps r where r.event_id = e.id and r.profile_id = (select auth.uid()); end if;
    -- a private event the caller can't see, or is on hold and not going to: that it's private, the business that runs it, and whether they're signed in
    if not private.can_see_event(e.id) or (held and my_status is distinct from 'going') then
      select * into b from public.businesses where id = e.business_id;
      select * into pb from public.businesses where id = b.parent_id;
      return jsonb_build_object(
        'private', true,
        'host', jsonb_build_object('name', b.name, 'handle', b.handle, 'logo_path', coalesce(b.logo_path, pb.logo_path), 'business', true),
        'signed_in', (select auth.uid()) is not null) || case when held then jsonb_build_object('on_hold', true, 'my_rsvp', my_status) else '{}'::jsonb end;
    end if;
    if held then   -- going: the page as event_page_json gives it to someone on hold, with no words about it, open rather than short
      return private.event_page_json(e.id) || '{"private_going": true, "members_only": false}'::jsonb;
    end if;
  end if;
  return private.event_page_json(e.id);
end $function$;
revoke all on function public.public_event(uuid) from public;
grant execute on function public.public_event(uuid) to anon, authenticated;

-- ---------- 2. closing an account ----------
create or replace function public.admin_account_close(p_member uuid, p_name text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare hid uuid; bid uuid; called text; names jsonb; bare boolean; em text; unsent boolean;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  if p_member = (select auth.uid()) or private.is_backoffice(p_member) or private.admin_kind_has(p_member, 'reports') then
    raise exception 'not this account' using errcode = '22023';
  end if;
  -- a second press waits here for the first, and then finds it closed
  select h.id into hid from private.account_holds h where h.member = p_member and h.ended_at is null for update;
  if private.account_was_closed(p_member) then return jsonb_build_object('state', 'closed', 'already', true); end if;
  if not exists (select 1 from auth.users u where u.id = p_member) then raise exception 'no such member' using errcode = 'P0002'; end if;
  if hid is null or not private.on_hold(p_member) then raise exception 'not on hold' using errcode = '22023'; end if;

  -- each business's team is held still first, so an admin who is leaving now is waited for
  for bid in select m.business_id from public.business_members m where m.profile_id = p_member and m.role = 'admin' order by m.business_id loop
    perform private.team_lock(bid);
  end loop;
  names := private.only_admin_names(p_member);
  if names <> '[]'::jsonb then
    perform private.admin_log('admin_account_close', 'opened', 'reports', 'member', p_member::text, jsonb_build_object('only_admin', jsonb_array_length(names)));
    return jsonb_build_object('state', 'only_admin', 'count', jsonb_array_length(names), 'businesses', names);
  end if;

  select n.name into called from (
    select 1 as o, concat_ws(' ', p.first_name, p.last_name) as name, null::timestamptz as at_ from public.profiles p where p.id = p_member
    union all
    select 2, concat_ws(' ', s.first_name, s.last_name), s.created_at from public.signups s join auth.users u on lower(u.email) = lower(s.email) where u.id = p_member
    union all
    select 3, u.email, null from auth.users u where u.id = p_member) n
  where btrim(n.name) <> '' order by n.o, n.at_ desc limit 1;
  -- any capitals; and phones type a curly apostrophe
  if lower(normalize(btrim(regexp_replace(translate(p_name, '’‘', ''''''), '\s+', ' ', 'g')), nfc)) is distinct from lower(normalize(btrim(regexp_replace(translate(called, '’‘', ''''''), '\s+', ' ', 'g')), nfc)) then
    raise exception 'wrong name' using errcode = '22023';
  end if;

  perform private.tell_account_closed(p_member);   -- while the address is still there
  -- an address known not to work is said now, not when the email is tried, and it isn't kept
  select lower(u.email) into em from auth.users u where u.id = p_member;
  update private.account_emails e set stopped = v.why, address = null, first_name = null
  from (select private.send_verdict(p_member, null, null, null, 'account_closed', 'email') as why) v
  where e.kind = 'account_closed' and e.address = em and e.sent_at is null and e.stopped is null and v.why in ('blocked', 'no_address', 'gone');
  unsent := em is null or found;
  perform private.admin_log('admin_account_close', 'changed', 'reports', 'member', p_member::text);
  bare := not exists (select 1 from public.profiles p where p.id = p_member);
  update private.account_holds set closing = pg_catalog.pg_current_xact_id() where id = hid;
  delete from auth.users where id = p_member;
  if exists (select 1 from auth.users u where u.id = p_member) then raise exception 'the account is still there'; end if;

  -- the nightly run looks in a former member's folder by itself; with no profile it is told to
  if bare and exists (select 1 from storage.objects o where o.bucket_id = 'media' and o.name like 'u/' || p_member::text || '/%') then
    perform public.account_delete_failed(p_member, 'now', 'pictures', 'closed: its pictures go in the next run');
  end if;
  begin
    perform private.call_edge('account-delete');   -- sent when this is saved
  exception when others then raise warning 'admin_account_close: the pictures wait for the nightly run (%)', sqlstate;
  end;
  return jsonb_build_object('state', 'closed') || case when unsent then '{"email": "not_sent"}'::jsonb else '{}'::jsonb end;
end $$;
revoke all on function public.admin_account_close(uuid, text) from public, anon;
grant execute on function public.admin_account_close(uuid, text) to authenticated;
