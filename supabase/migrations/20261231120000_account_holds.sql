-- The app owner can put an account on hold, and take it off again (new look, ticket 58 part 4, the database).
--
-- The words used here: Kit is on hold. Ana is connected to Kit. While the hold lasts Kit can sign in and sees only that
-- the account is on hold; everyone else sees Kit's name and nothing more. Nothing of Kit's is ended or changed: the
-- connections, posts, RSVPs, events and businesses, and what others wrote about Kit, are there during it and after it.
--
--   * private.account_holds: a row for each hold, by sign-in id (someone may have no profile). One open hold at most each.
--     A row stays when the hold ends, and goes when the account is deleted. No grants.
--   * private.account_deletes_asked: when someone with no profile asked for their account to be deleted, one row each. It is
--     by person, not by hold, so a hold that ends or starts again never touches the date. For everyone else the date is
--     profiles.deleting_at, which no hold touches either. A profile made later takes the date with it. No grants.
--   * private.on_hold(id) is the one question. private.held_ids() is the same as a set, for lists.
--
-- For someone signed in
--   * my_hold(): {"on_hold": true | false, "deleting_at": a time or null}, and nothing more.
--   * member_unavailable(member, handle): true or false, for one of the two; both or neither is false. True only for someone on
--     hold whom the caller isn't connected to, hasn't saved, and has no block with either way. By handle, only one the caller
--     would find (private.found_by_handle's rule, as it is off hold), so it confirms no other. Never says why.
--
-- For the app owner, in App admin: both ask private.admin_can('reports') and write one line in the admin log
--   * admin_hold_put(member, report, message): {"state": "on_hold"}. The report and the message may be null. Again on
--     someone on hold: the same answer, and the first hold stays as it was, its message too. Refused: 'no such member' and
--     'no such report' (P0002; the report must be about that member), 'message too long' (22023, over 2,000 characters),
--     and 'not this account' (22023) for an app owner's account and the office account.
--   * admin_hold_end(member): {"state": "off_hold"}, on someone not on hold too. 'no such member' (P0002).
--   Neither sends anything.
--   * admin_reports_page: status takes 'hold' too (reports about someone on hold now); a row has "on_hold", counts has "hold".
--   * admin_report_open: "hold_since", null for someone not on hold, and "deleting_at", when they asked for the account to be
--     deleted: null when they didn't, or they aren't on hold.
--
-- What someone on hold can call: whatever a signed-out visitor may run, my_hold, set_account_deleting, my_delete_check and
-- am_i_approved. The gate every API call passes (public.api_request_gate) refuses the rest with FS001, 'account on hold'.
-- A fault in that look-up lets the call through, and never touches the part that refuses a deleted account.
--
-- Their card is shut everywhere (private.resolve_card). open_card says so with FS002, 'card on hold'; every other call
-- answers as it does when there is no card.
--
-- Deleting while on hold: the 30-day way only. Pressed again, the first date stays. A hold that ends leaves the date as it
-- is: the deletion carries on as an ordinary one, they can keep the account, and a new hold finds the same date. Before the 30 days are up the
-- account can't be deleted from anywhere (FS001, in the trigger on auth.users), and that is not counted as a failure.
--
-- private.send_verdict answers 'on_hold' for every kind but sign-in. TWO THINGS TO COME have to be let through there, each
-- by its own kind: the emails about the hold itself, and a message to everyone, by email (new-look 131).
--
-- Waiting for the designer, and left as they are: what an event or card link shows to someone on hold themselves
-- (event_page_json, open_card); Connect, Save and waiting requests on someone on hold (connect_request, contact_save,
-- connection_accept, asks_for_me, open_card's via); a business whose only admin is on hold (admin_hold_put).
--
-- Adds only. Safe to run twice. Test: tools/rollback_tests/account_holds_checks.sql.

-- ---------- 1. the store ----------
create table if not exists private.account_holds (
  id uuid primary key default gen_random_uuid(),
  member uuid not null references auth.users(id) on delete cascade,        -- the sign-in: there may be no profile
  started_at timestamptz not null default clock_timestamp(),
  started_by uuid references public.profiles(id) on delete set null,
  message text check (char_length(message) between 1 and 2000),            -- what the app owner wrote to them
  report uuid references private.person_reports(id) on delete set null,
  email text,                                                              -- their sign-in address when it started
  ended_at timestamptz,                                                    -- null while it lasts
  ended_by uuid references public.profiles(id) on delete set null
);
create unique index if not exists account_holds_open_idx on private.account_holds (member) where ended_at is null;
create index if not exists account_holds_member_idx on private.account_holds (member);
create index if not exists account_holds_started_by_idx on private.account_holds (started_by);
create index if not exists account_holds_ended_by_idx on private.account_holds (ended_by);
create index if not exists account_holds_report_idx on private.account_holds (report);
revoke all on private.account_holds from public, anon, authenticated;
comment on table private.account_holds is 'Accounts the app owner put on hold: who, when, by whom, what was written to them, about which report, and when it ended. Whether someone is on hold is asked through private.on_hold, or as a set through private.held_ids. Every signed-in API call reads it, so keep it small and never lock it in busy hours.';

create table if not exists private.account_deletes_asked (
  member uuid primary key references auth.users(id) on delete cascade,     -- the sign-in: they have no profile
  asked_at timestamptz not null
);
revoke all on private.account_deletes_asked from public, anon, authenticated;
comment on table private.account_deletes_asked is 'When someone with no profile, who is or was on hold, asked for their account to be deleted. Anyone with a profile has the date in profiles.deleting_at, and a profile made later takes it from here. Read it through private.delete_asked_at.';

-- When an account is deleted. These rows are the one place that says it.
insert into private.former_member_rules (tbl, col, action, why) values
  ('private.account_holds', 'member', 'delete', 'the holds on them, with what was written to them and their address'),
  ('private.account_deletes_asked', 'member', 'delete', 'when they asked for the account to be deleted, with no profile to keep it on'),
  ('private.account_holds', 'started_by', 'keep', 'that an app owner started it; the name is gone from the profile'),
  ('private.account_holds', 'ended_by', 'keep', 'that an app owner ended it; the name is gone from the profile')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 2. the questions ----------
-- (plpgsql, not sql: it is asked inside other functions, a row at a time, and keeps its plan from one call to the next)
create or replace function private.on_hold(p_uid uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
begin
  return exists (select 1 from private.account_holds h where h.member = p_uid and h.ended_at is null);
end $$;
-- everyone on hold, read once a call by what lists many people
create or replace function private.held_ids() returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(h.member), '{}') from private.account_holds h where h.ended_at is null;
$$;
-- when they asked for the account to be deleted: on their profile, or in account_deletes_asked when they have none
create or replace function private.delete_asked_at(p_uid uuid) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from public.profiles p where p.id = p_uid)
    then (select p.deleting_at from public.profiles p where p.id = p_uid)
    else (select a.asked_at from private.account_deletes_asked a where a.member = p_uid) end;
$$;
-- someone on hold whose 30 days aren't up: the account can't be deleted yet
create or replace function private.delete_waits(p_uid uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.on_hold(p_uid) and coalesce(private.delete_asked_at(p_uid) >= now() - interval '30 days', true);
$$;
-- may someone on hold make this call? The whole path has to match, so nothing passes by how it ends
create or replace function private.hold_lets_through(p_path text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select m[1] in ('my_hold', 'set_account_deleting', 'my_delete_check', 'am_i_approved')
        or (select bool_and(has_function_privilege('anon', f.oid, 'execute')) from pg_catalog.pg_proc f
            where f.pronamespace = 'public'::regnamespace and f.proname = m[1])
    from regexp_match(p_path, '^/rpc/([a-z0-9_]+)$') m), false);
$$;
revoke all on function private.on_hold(uuid), private.held_ids(), private.delete_asked_at(uuid), private.delete_waits(uuid),
  private.hold_lets_through(text) from public, anon, authenticated;

-- ---------- 3. the calls ----------
create or replace function public.my_hold() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on_hold', private.on_hold((select auth.uid())), 'deleting_at', private.delete_asked_at((select auth.uid())));
$$;

create or replace function public.admin_hold_put(p_member uuid, p_report uuid, p_message text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare words text := nullif(btrim(p_message, E' \t\r\n'), ''); added boolean;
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
  insert into private.account_holds (member, started_by, message, report, email)
  values (p_member, (select auth.uid()), words, p_report, (select u.email from auth.users u where u.id = p_member))
  on conflict (member) where ended_at is null do nothing;
  added := found;
  perform private.admin_log('admin_hold_put', 'changed', 'reports', 'member', p_member::text,
    jsonb_build_object('report', p_report, 'already', not added));
  return jsonb_build_object('state', 'on_hold');
end $$;

create or replace function public.admin_hold_end(p_member uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare changed boolean;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  update private.account_holds set ended_at = clock_timestamp(), ended_by = (select auth.uid()) where member = p_member and ended_at is null;
  changed := found;
  if not changed and not exists (select 1 from auth.users u where u.id = p_member) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  perform private.admin_log('admin_hold_end', 'changed', 'reports', 'member', p_member::text, jsonb_build_object('already', not changed));
  return jsonb_build_object('state', 'off_hold');
end $$;

revoke all on function public.my_hold(), public.admin_hold_put(uuid, uuid, text), public.admin_hold_end(uuid) from public, anon;
grant execute on function public.my_hold(), public.admin_hold_put(uuid, uuid, text), public.admin_hold_end(uuid) to authenticated;

-- ---------- 4. deleting while on hold ----------
create or replace function public.set_account_deleting(p_on boolean) returns timestamptz
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); at_ timestamptz;
begin
  -- on hold, the first date stays however often it is pressed; otherwise the 30 days start from the last time
  update public.profiles p set deleting_at = case when p_on then case when private.on_hold(uid) then coalesce(p.deleting_at, now()) else now() end end
  where p.id = uid returning p.deleting_at into at_;
  if found then return at_; end if;
  -- no profile: only someone who is or was on hold has a page to press it on
  if p_on then
    insert into private.account_deletes_asked as a (member, asked_at)
    select uid, now() where exists (select 1 from private.account_holds h where h.member = uid)
    on conflict (member) do update set asked_at = case when private.on_hold(uid) then a.asked_at else excluded.asked_at end
    returning a.asked_at into at_;
  else
    delete from private.account_deletes_asked a where a.member = uid;
  end if;
  return at_;
end $$;

create or replace function public.accounts_due_for_delete() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select id from public.profiles where deleting_at < now() - interval '30 days' and deleted_at is null
  union
  select a.member from private.account_deletes_asked a
  where a.asked_at < now() - interval '30 days' and not exists (select 1 from public.profiles p where p.id = a.member);
$$;

-- a profile made after a hold ended takes the date with it, so the app's own page for it, with Keep, is what they see
create or replace function private.profile_takes_delete_date() returns trigger
language plpgsql security definer set search_path = '' as $$
declare at_ timestamptz;
begin
  -- on the way everyone joins, so a fault here never stops a new profile
  begin
    delete from private.account_deletes_asked a where a.member = new.id returning a.asked_at into at_;
    if found then new.deleting_at := at_; end if;
  exception when others then raise warning 'profile_takes_delete_date: %', sqlerrm;
  end;
  return new;
end $$;
revoke all on function private.profile_takes_delete_date() from public, anon, authenticated;
create or replace trigger profile_takes_delete_date before insert on public.profiles
  for each row execute function private.profile_takes_delete_date();

-- a refusal because the 30 days aren't up is no failure
create or replace function public.account_delete_failed(p_uid uuid, p_via text, p_step text, p_error text) returns void
language sql volatile security definer set search_path = '' as $$
  insert into private.account_delete_failures (profile_id, via, step, error)
  select p_uid, p_via, p_step, left(p_error, 500) where not (p_step is not distinct from 'database' and private.delete_waits(p_uid));
$$;

create or replace function private.auth_user_deleting() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.delete_waits(old.id) then raise exception 'account on hold' using errcode = 'FS001'; end if;
  -- with no profile there is nothing for make_former_member to do, so the sign-up of someone who was on hold is emptied here
  if exists (select 1 from private.account_holds h where h.member = old.id) and not exists (select 1 from public.profiles p where p.id = old.id) then
    perform private.former_member_signup(old.id);
  end if;
  perform private.make_former_member(old.id);
  return old;
end $$;

-- ---------- 5. cards ----------
-- whose card a link is, on hold or not: the look-up of private.resolve_card as it stands, without its last question.
-- And what a person may see of another, hold or no hold: private.profile_view as it stands.
do $copy$
declare d text; gone text := 'if exists (select 1 from public.profiles p where p.id = c.profile_id and p.deleting_at is not null) then return null; end if;';
begin
  d := pg_get_functiondef('private.resolve_card(uuid,uuid)'::regprocedure);
  if position('private.card_by_link' in d) = 0 then
    if (length(d) - length(replace(d, gone, ''))) / length(gone) <> 1 or position('FUNCTION private.resolve_card(' in d) = 0 then
      raise exception 'resolve_card: the text expected was not found once';
    end if;
    execute replace(replace(d, gone, ''), 'FUNCTION private.resolve_card(', 'FUNCTION private.card_by_link(');
  end if;
  d := pg_get_functiondef('private.profile_view(uuid,uuid)'::regprocedure);
  if position('private.profile_view_off_hold' in d) = 0 then
    if position('FUNCTION private.profile_view(' in d) = 0 then raise exception 'profile_view: the text expected was not found'; end if;
    execute replace(d, 'FUNCTION private.profile_view(', 'FUNCTION private.profile_view_off_hold(');
  end if;
end $copy$;
revoke all on function private.card_by_link(uuid, uuid), private.profile_view_off_hold(uuid, uuid) from public, anon, authenticated;

-- the card a link opens: nobody's when its owner is leaving or on hold
create or replace function private.resolve_card(p_token uuid, p_face uuid) returns public.cards
language plpgsql stable security definer set search_path = '' as $$
declare c public.cards;
begin
  c := private.card_by_link(p_token, p_face);
  if c.id is null then return null; end if;
  if exists (select 1 from public.profiles p where p.id = c.profile_id and p.deleting_at is not null) or private.on_hold(c.profile_id) then return null; end if;
  return c;
end $$;

-- 'full', 'name' or nothing, as before; someone on hold is a name to everyone but themselves
create or replace function private.profile_view(p_viewer uuid, p_target uuid) returns text
language plpgsql stable security definer set search_path = '' as $$   -- plpgsql as on_hold is: the profiles policy asks it for every row
declare sees text := private.profile_view_off_hold(p_viewer, p_target);
begin
  if sees = 'full' and p_viewer <> p_target and private.on_hold(p_target) then return 'name'; end if;
  return sees;
end $$;

-- whom an exact @handle finds, hold or no hold: private.found_by_handle's rule as it stands, now kept in the one place
do $copy$
declare d text := pg_get_functiondef('private.found_by_handle(uuid,uuid)'::regprocedure); asks text := 'private.profile_view(p_viewer, p_target)';
begin
  if position('private.found_by_handle_off_hold' in d) = 0 then
    if (length(d) - length(replace(d, asks, ''))) / length(asks) <> 1 or position('FUNCTION private.found_by_handle(' in d) = 0 then
      raise exception 'found_by_handle: the text expected was not found once';
    end if;
    execute replace(replace(d, asks, 'private.profile_view_off_hold(p_viewer, p_target)'), 'FUNCTION private.found_by_handle(', 'FUNCTION private.found_by_handle_off_hold(');
  end if;
end $copy$;
revoke all on function private.found_by_handle_off_hold(uuid, uuid) from public, anon, authenticated;
create or replace function private.found_by_handle(p_viewer uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.found_by_handle_off_hold(p_viewer, p_target) and not private.on_hold(p_target);
$$;

create or replace function public.member_unavailable(p_member uuid, p_handle text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_member() and num_nonnulls(p_member, p_handle) = 1 and exists (
    select 1 from public.profiles p, (select (select auth.uid()) as uid) me
    where (p.id = p_member or (lower(p.handle) = ltrim(lower(trim(p_handle)), '@') and private.found_by_handle_off_hold(me.uid, p.id)))
      and p.id <> me.uid and p.deleting_at is null and p.deleted_at is null and private.on_hold(p.id)
      and not private.are_connected(me.uid, p.id)
      and not exists (select 1 from public.saved_contacts s where s.owner = me.uid and s.member = p.id and s.removed_at is null)
      and not private.person_blocked(me.uid, p.id) and not private.person_blocked(p.id, me.uid));
$$;
revoke all on function public.member_unavailable(uuid, text) from public, anon;
grant execute on function public.member_unavailable(uuid, text) to authenticated;

-- ---------- 6. one line each in what is there ----------
-- Each text is on one line and starts at its first word, so a function's indentation doesn't matter. It must be there
-- once, or this stops; every other line of each function stays as it is.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    -- the gate: a former member first, then a hold, each in its own block
    array['public.api_request_gate()',
      'declare gone boolean := false;',
      'declare gone boolean := false; held boolean := false; may boolean := false;'],
    array['public.api_request_gate()',
      'if gone then',
      '-- Someone on hold: whatever a signed-out visitor may run, and the calls of the page that says so. In its own block, so
  -- a fault here never lets a former member in. A look-up that errs lets the call through; a path that can''t be read
  -- refuses, for someone on hold only.
  if not gone then
    begin
      held := private.on_hold((nullif(current_setting(''request.jwt.claims'', true), '''')::jsonb ->> ''sub'')::uuid);
    exception when others then held := false;
    end;
    if held then
      begin
        may := coalesce(private.hold_lets_through(current_setting(''request.path'', true)), false);
      exception when others then may := false;
      end;
      if not may then raise exception ''account on hold'' using errcode = ''FS001''; end if;
    end if;
  end if;
  if gone then'],
    array['private.can_write_media(text)',
      'if exists (select 1 from public.profiles p where p.id = auth.uid() and p.deleted_at is not null) then return false; end if;',
      'if exists (select 1 from public.profiles p where p.id = auth.uid() and p.deleted_at is not null) then return false; end if;
  if private.on_hold(auth.uid()) then return false; end if;'],
    array['public.open_card(text,uuid,uuid,text)',
      'if c.id is null then return null; end if;',
      '-- a card shut by a hold says so, and never reads as a dead link
  if c.id is null and private.on_hold((private.card_by_link(p_token, p_face)).profile_id) then raise exception ''card on hold'' using errcode = ''FS002''; end if;
  if c.id is null then return null; end if;'],
    -- a business's own contacts show as they did
    array['public.business_contacts_table(uuid,text,jsonb,text,text,integer,integer)',
      'cross join lateral (select private.sees_in_full(uid, p.id) as yes) v',
      'cross join lateral (select coalesce(private.profile_view_off_hold(uid, p.id) = ''full'', false) as yes) v   -- a hold changes nothing here'],
    -- your contacts: the row, the name and what you wrote stay
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)',
      'blk uuid[] := private.blocks_of(uid, false);',
      'blk uuid[] := private.blocks_of(uid, false);
  hld uuid[] := private.held_ids();'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)',
      'case when m.connected then u.email when v.yes and',
      'case when p.id = any (hld) then null when m.connected then u.email when v.yes and'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)',
      'not m.connected and not (v.yes and',
      'p.id = any (hld) or not m.connected and not (v.yes and'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)',
      'case when m.connected then coalesce(nullif(pp.channels',
      'case when m.connected and p.id <> all (hld) then coalesce(nullif(pp.channels'],
    array['public.my_contacts_page(text,text,uuid,integer)',
      'words text[];',
      'words text[]; hld uuid[] := private.held_ids();'],
    array['public.my_contacts_page(text,text,uuid,integer)',
      'p.handle, p.first_name, p.last_name, p.aka, p.roles, p.city, p.company, p.avatar_path',
      'case when v.yes then p.handle end as handle, p.first_name, p.last_name, case when v.yes then p.aka end as aka,
      case when v.yes then p.roles end as roles, case when v.yes then p.city end as city, case when v.yes then p.company end as company, p.avatar_path'],
    array['public.my_contacts_page(text,text,uuid,integer)',
      'from connections c join profiles p on p.id = case when c.requester = uid then c.addressee else c.requester end',
      'from connections c join profiles p on p.id = case when c.requester = uid then c.addressee else c.requester end
    cross join lateral (select p.id <> all (hld) as yes) v'],
    array['public.my_contacts_page(text,text,uuid,integer)',
      'where s.kind = ''profile'' and s.key = x.id),',
      'where s.kind = ''profile'' and s.key = x.id and x.id <> all (hld)),
                            case when x.id = any (hld) then private.search_norm(x.first_name, x.last_name) end,'],
    array['public.my_contact_dates()',
      'from mine join profiles p on p.id = mine.other',
      'from mine join profiles p on p.id = mine.other
  cross join lateral (select p.id <> all ((select private.held_ids())::uuid[]) as yes) v'],
    array['public.my_contact_dates()',
      'select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path,',
      'select p.id, case when v.yes then p.handle end, p.first_name, p.last_name, case when v.yes then p.aka end, p.avatar_path,'],
    array['public.my_contact_dates()',
      'case when pp.birthday_shown then pp.birth_day end, case when pp.birthday_shown then pp.birth_month end,',
      'case when v.yes and pp.birthday_shown then pp.birth_day end, case when v.yes and pp.birthday_shown then pp.birth_month end,'],
    array['public.contact_emails()',
      'where private.are_connected(auth.uid(), p.id);',
      'where private.are_connected(auth.uid(), p.id) and p.id <> all ((select private.held_ids())::uuid[]);'],
    array['public.member_work(uuid)',
      'where w.profile_id = p_profile and private.is_member()',
      'where w.profile_id = p_profile and private.is_member() and not private.on_hold(p_profile)'],
    array['public.pass_on_card(uuid)',
      'and p.pass_on and p.deleting_at is null and p_other <> (select auth.uid())',
      'and p.pass_on and p.deleting_at is null and p_other <> (select auth.uid()) and not private.on_hold(p_other)'],
    array['public.common_connections(uuid,integer)',
      'where p.id not in (me, p_other) and p.deleting_at is null)',
      'where p.id not in (me, p_other) and p.deleting_at is null and not private.on_hold(p.id))'],
    array['public.intro_stories(uuid,uuid)',
      'and (p.deleting_at is not null or p.deleted_at is not null))',
      'and (p.deleting_at is not null or p.deleted_at is not null or private.on_hold(p.id)))'],
    array['public.directory_table(text,jsonb,text,text,integer,integer)',
      'where p.searchable and p.deleting_at is null and not p.backoffice and p.id <> uid',
      'where p.searchable and p.deleting_at is null and not p.backoffice and p.id <> uid and p.id <> all ((select private.held_ids())::uuid[])'],
    array['public.search_v2(text,text,jsonb,text,integer,integer)',
      'where p.city is not null and p.id <> uid and p.deleting_at is null and (p.id <> all (blk)',
      'where p.city is not null and p.id <> uid and p.deleting_at is null and p.id <> all ((select private.held_ids())::uuid[]) and (p.id <> all (blk)'],
    array['public.find_member(text)',
      'and private.found_by_handle(uid, p.id)',
      'and private.found_by_handle(uid, p.id) and not private.on_hold(p.id)'],
    array['public.find_member(text)',
      'and p.id <> all (blk)   -- found by the business alone',
      'and p.id <> all (blk) and not private.on_hold(p.id)   -- found by the business alone'],
    array['public.board_mention_search(uuid,text)',
      'where m.board_id = p_board and p.id <> auth.uid() and p.deleting_at is null',
      'where m.board_id = p_board and p.id <> auth.uid() and p.deleting_at is null and not private.on_hold(p.id)'],
    array['private.list_pool(uuid)',
      'from raw r join public.profiles p on p.id = r.pid and p.deleting_at is null and not p.backoffice, me',
      'from raw r join public.profiles p on p.id = r.pid and p.deleting_at is null and not p.backoffice and p.id <> all ((select private.held_ids())::uuid[]), me'],
    -- nothing goes to someone on hold but sign-in emails
    array['private.send_verdict(uuid,text,text,uuid,text,text)',
      'where p.id = pid and p.deleting_at is null) then return ''gone''; end if;',
      'where p.id = pid and p.deleting_at is null) then return ''gone''; end if;
  -- someone on hold: nothing. The emails about the hold, and a message to everyone, each get a kind that passes before this
  -- (an address whose sign-in has no profile yet is found by the sign-in)
  if private.on_hold(coalesce(pid, (select u.id from auth.users u where lower(u.email) = em limit 1))) then return ''on_hold''; end if;'],
    -- mail they send waits for a yes, whatever their address's standing
    array['public.wire_inbound_parsed(uuid,jsonb)',
      'when v_sender.status = ''remembered'' then null',
      'when v_sender.status = ''remembered'' and not private.on_hold(v_member) and not private.on_hold(v_sender.profile_id) then null'],
    -- the live link check: a card shut by a hold is meant to be, and has to be
    array['public.link_health()',
      'where c.removed_at is null and p.deleting_at is null and (not big or',
      'where c.removed_at is null and p.deleting_at is null and p.id <> all ((select private.held_ids())::uuid[]) and (not big or'],
    array['public.link_health()',
      'n := n + 1; if public_card(''x'', gen_random_uuid(), null) is not null then',
      'n := n + 1; if exists (select 1 from cards ch where ch.profile_id = any ((select private.held_ids())::uuid[]) and ch.removed_at is null and public_card(''x'', ch.code, null) is not null) then problems := problems || text ''the card of someone on hold opens''; end if;
  n := n + 1; if public_card(''x'', gen_random_uuid(), null) is not null then'],
    array['public.link_health()',
      'if public_card(ha, pcode, null) is null then problems := problems || text ''keeping a hidden account did not bring its card back''; end if;',
      'if public_card(ha, pcode, null) is null then problems := problems || text ''keeping a hidden account did not bring its card back''; end if;
    insert into private.account_holds (member) values (a);
    n := n + 2; if public_card(ha, pcode, null) is not null then problems := problems || text ''a hold left a card open''; end if;
    update private.account_holds set ended_at = clock_timestamp() where member = a;
    if public_card(ha, pcode, null) is null then problems := problems || text ''ending a hold did not bring the card back''; end if;'],
    -- the reports
    array['public.admin_reports_page(text,text,text,integer,integer)',
      'off_ int := greatest(coalesce(p_offset, 0), 0); r jsonb;',
      'off_ int := greatest(coalesce(p_offset, 0), 0); r jsonb; hld uuid[] := private.held_ids();'],
    array['public.admin_reports_page(text,text,text,integer,integer)',
      'if st not in (''open'', ''done'', ''all'') then',
      'if st not in (''open'', ''done'', ''all'', ''hold'') then'],
    array['public.admin_reports_page(text,text,text,integer,integer)',
      'x.first_opened_at is null and x.done_at is null as is_new,',
      'x.first_opened_at is null and x.done_at is null as is_new, x.about = any (hld) as held,'],
    array['public.admin_reports_page(text,text,text,integer,integer)',
      'where st = ''all'' or (x.done_at is null) = (st = ''open'')),',
      'where case when st = ''hold'' then x.about = any (hld) else st = ''all'' or (x.done_at is null) = (st = ''open'') end),'],
    array['public.admin_reports_page(text,text,text,integer,integer)',
      '''new'', is_new) order by ord)',
      '''new'', is_new, ''on_hold'', held) order by ord)'],
    array['public.admin_reports_page(text,text,text,integer,integer)',
      '''all'', count(*)) from private.person_reports)',
      '''all'', count(*), ''hold'', count(*) filter (where about = any (hld))) from private.person_reports)'],
    array['public.admin_report_open(uuid)',
      '''from_first'', f.first_name, ''about_first'', a.first_name,',
      '''from_first'', f.first_name, ''about_first'', a.first_name,
      ''hold_since'', (select h.started_at from private.account_holds h where h.member = x.about and h.ended_at is null),'],
    array['public.admin_report_open(uuid)',
      '''hold_since'', (select h.started_at from private.account_holds h where h.member = x.about and h.ended_at is null),',
      '''hold_since'', (select h.started_at from private.account_holds h where h.member = x.about and h.ended_at is null),
      ''deleting_at'', case when private.on_hold(x.about) then private.delete_asked_at(x.about) end,']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;

-- an admin on hold is no admin, pictures included (storage doesn't pass the gate). Made again whole, its text as it was
-- with the last line added: tools/admin_ability_check.py reads no patch of this one
create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.admins where user_id = (select auth.uid()))
     and coalesce((select auth.jwt()) ->> 'aal', '') = 'aal2'
     and exists (select 1 from jsonb_array_elements(coalesce((select auth.jwt()) -> 'amr', '[]'::jsonb)) a
                 where a ->> 'method' = 'totp'
                   and (a ->> 'timestamp')::bigint > extract(epoch from now())::bigint - 12 * 3600)
     and not private.on_hold((select auth.uid()));
$$;
