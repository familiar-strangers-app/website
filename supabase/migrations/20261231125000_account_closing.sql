-- The app owner can close an account that is on hold, for good (new look, ticket 58 part 4). It comes after
-- 20261230213716_hold_emails.sql, 20261231120000_account_holds.sql, 20261231121000_hold_tells.sql and
-- 20261231122000_hold_answers.sql.
--
-- The words used here: Kit is on hold, and Kit's account is closed.
--
--   * admin_account_close(member, name), for the app owner (private.admin_can('reports')). The name is what was typed to
--     confirm: Kit's name as Reports shows it (with no profile, the one they signed up with; with neither, their address).
--     Capital letters count; spaces around it, or doubled, and which apostrophe, don't. Its answers:
--       {"state": "closed"}                   and {"state": "closed", "already": true} for an account closed before: nothing
--                                             more is done, whatever name is sent
--       {"state": "only_admin", "count": 2, "businesses": ["Box Brats", "Koze Music"]}   Kit is the only admin of these, by
--                                             name (an admin who is on hold doesn't count): nothing is changed. Said before the typed name is looked at
--     Refused, and nothing changed: 'not this account' (22023) for an app owner's account and the office account, 'no such
--     member' (P0002), 'not on hold' and 'wrong name' (22023).
--       private.only_admin_names (hold_answers) says which, here and in admin_report_open, so the two always agree: it is made
--       again here to leave out an admin who is on hold.
--   * It does what deleting an account does, by the same trigger on auth.users, in one transaction, the hold still open: first
--     the email is queued (private.tell_account_closed), then the line in the admin log, then the account goes. If any of it
--     fails, none of it happened.
--   * Someone on hold can't be deleted before their 30 days (private.delete_waits). The closing marks the open hold with its own
--     transaction (account_holds.closing), and only that transaction is let past: the mark is never seen outside it, and
--     goes with the hold.
--   * Their pictures go as after any deletion: the account-delete function is asked for its run once this is saved, and its
--     nightly run finds any that are left. That is the run it makes every night, so accounts already past their 30 days go then too.
--   * What says an account was closed is the line in the admin log, kept 13 months like every line: an id, nothing else.
--     private.account_was_closed reads it.
--   * api_request_gate, which refuses a sign-in left on a phone after its account is deleted, adds the detail 'closed' for one
--     that was closed: the same code and message as before. It refuses one with no profile too, when it was closed.
--
-- With the 12-month hold (kept_holds) nothing here changes: its own step runs inside the deletion, and the hold is open then.
--
-- Adds only. Safe to run twice. Test: tools/rollback_tests/account_closing_checks.sql.

-- ---------- 1. the way past the 30 days ----------
alter table private.account_holds add column if not exists closing xid8;
comment on column private.account_holds.closing is 'The transaction that is closing this account, set by admin_account_close and by nothing else. It never outlives that transaction.';

create or replace function private.delete_waits(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.on_hold(p_uid) and coalesce(private.delete_asked_at(p_uid) >= now() - interval '30 days', true)
    and not exists (select 1 from private.account_holds h where h.member = p_uid and h.ended_at is null
      and h.closing = pg_catalog.pg_current_xact_id_if_assigned());
$$;

-- ---------- 2. was it closed ----------
create index if not exists admin_audit_closed_idx on private.admin_audit (thing_id) where action = 'admin_account_close';
-- asked by the gate, so it never fails: a fault is a no
create or replace function private.account_was_closed(p_uid uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_uid is null then return false; end if;
  return exists (select 1 from private.admin_audit a where a.action = 'admin_account_close' and a.did = 'changed' and a.thing_id = p_uid::text);
exception when others then return false;
end $$;
revoke all on function private.delete_waits(uuid), private.account_was_closed(uuid) from public, anon, authenticated;

-- ---------- 3. closing ----------
-- an admin who is on hold can't run the business either
create or replace function private.only_admin_names(p_member uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(b.name order by lower(b.name), b.id), '[]'::jsonb)
  from public.business_members m join public.businesses b on b.id = m.business_id
  where m.profile_id = p_member and m.role = 'admin'
    and not exists (select 1 from public.business_members o where o.business_id = m.business_id and o.role = 'admin' and o.profile_id <> m.profile_id
      and not private.on_hold(o.profile_id));
$$;
revoke all on function private.only_admin_names(uuid) from public, anon, authenticated;

create or replace function public.admin_account_close(p_member uuid, p_name text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare hid uuid; bid uuid; called text; names jsonb; bare boolean;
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
  -- phones type a curly apostrophe
  if normalize(btrim(regexp_replace(translate(p_name, '’‘', ''''''), '\s+', ' ', 'g')), nfc) is distinct from normalize(btrim(regexp_replace(translate(called, '’‘', ''''''), '\s+', ' ', 'g')), nfc) then
    raise exception 'wrong name' using errcode = '22023';
  end if;

  perform private.tell_account_closed(p_member);   -- while the address is still there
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
  return jsonb_build_object('state', 'closed');
end $$;
revoke all on function public.admin_account_close(uuid, text) from public, anon;
grant execute on function public.admin_account_close(uuid, text) to authenticated;

-- ---------- 4. the gate ----------
do $patch$
declare d text := pg_get_functiondef('public.api_request_gate()'::regprocedure); p text[];
begin
  if position('private.account_was_closed' in d) > 0 then return; end if;
  foreach p slice 1 in array array[
    array['exception when others then gone := false;',
      '-- one with no profile left nothing on profiles: only closing it says so
    if not gone and not exists (select 1 from public.profiles p where p.id = (nullif(current_setting(''request.jwt.claims'', true), '''')::jsonb ->> ''sub'')::uuid) then
      gone := private.account_was_closed((nullif(current_setting(''request.jwt.claims'', true), '''')::jsonb ->> ''sub'')::uuid);
    end if;
  exception when others then gone := false;'],
    array['raise exception ''this account was deleted'' using errcode = ''42501'';',
      'if private.account_was_closed((nullif(current_setting(''request.jwt.claims'', true), '''')::jsonb ->> ''sub'')::uuid) then
      raise exception ''this account was deleted'' using errcode = ''42501'', detail = ''closed'';
    end if;
    raise exception ''this account was deleted'' using errcode = ''42501'';']
  ] loop
    if (length(d) - length(replace(d, p[1], ''))) / length(p[1]) <> 1 then raise exception 'api_request_gate: this text was not found once: %', p[1]; end if;
    d := replace(d, p[1], p[2]);
  end loop;
  execute d;
end $patch$;
