-- A member can block another (new look, ticket 58 part 2, the database: the store, block and unblock, and the doors
-- that connect, save and list).
--
-- The words used here: Lee blocks Ben. A block runs one way, and each of the two can have their own.
-- It is between two members, never between a business and a member: a business's lists are not changed by one.
--
--   * private.person_blocks: one row each time someone blocks someone, with when it began and when it ended.
--   * private.block_attempts: each time a blocked person asked to connect, by a request or a card. Never in
--     public.connection_requests, which the day's 20 are counted from.
--     No member and no business reads either table. Both are for the people who run the app.
--   * private.person_blocked(by, who) is the one read of a block. Every door asks it; nothing else reads the table.
--
-- Calls for the app, for signed-in members only
--   * member_block(member): {"state": "blocked", "shared": [{"kind": "board" | "team", "name"}]}. The connection ends as
--     connection_remove ends it. Ben's waiting ask stays as it is for Ben and is put off for Lee; Lee's own waiting ask
--     ends as one that ran out, whatever Ben did with it. If Ben had put it off (a Not now, or a block of his own), Lee's
--     next ask inside that ask's six weeks says sent like any other and is put off again, unseen. A scan in person of
--     Ben's own screen still asks afresh. Again on someone blocked already: the same answer, and nothing changes.
--     A third kind of place joins the two when it is built (new-look 115).
--   * member_unblock(member): {"state": "unblocked"}. Nothing that ended comes back, and an ask that was put off stays so.
--   * my_blocks(): [{"id", "first_name", "last_name", "name", "avatar_path", "blocked_at"}], the caller's own, newest first.
--
-- What the doors answer across a block. Always an answer, never an error, so the attempt's record is kept
--   * connect_request, ask_by_card: {"state": "blocked"} to the one who blocked, before anything else about the two;
--     {"state": "unavailable"} to the one who is blocked. While an ask of theirs from before still waits, they answer
--     what they answer for any ask that is out. A scan in person then renews it for the asker, and it stays put off.
--   * connect_by_card: null for both. connection_accept: 'no such request' (P0002), detail 'gone'.
--   * card_state: {"state": "blocked", "in_person"} to the one who blocked. The other's answer doesn't change.
--   * contact_save: false to the one who is blocked. list_add leaves out whoever has blocked the caller,
--     in the caller's own lists.
--   * Who introduced whom is recorded and shown as ever: a card passed on is not touched by a block.
--
-- Members can no longer insert into public.person_follows; no screen does. Safe to run twice.

-- ---------- 1. the store ----------
create table if not exists private.person_blocks (
  id uuid primary key default gen_random_uuid(),
  blocker uuid not null references public.profiles(id) on delete cascade,
  blocked uuid not null references public.profiles(id) on delete cascade,
  blocked_at timestamptz not null default clock_timestamp(),
  ended_at timestamptz,                                    -- null while it holds
  constraint person_blocks_two check (blocker <> blocked)
);
create unique index if not exists person_blocks_open_idx on private.person_blocks (blocker, blocked) where ended_at is null;
create index if not exists person_blocks_blocker_idx on private.person_blocks (blocker);
create index if not exists person_blocks_blocked_idx on private.person_blocks (blocked);
revoke all on private.person_blocks from public, anon, authenticated;
comment on table private.person_blocks is 'Who blocked whom, when, and when it ended: a new row for each block. For the people who run the app. Asked only through private.person_blocked, and for the blocker''s own list.';

create table if not exists private.block_attempts (
  id uuid primary key default gen_random_uuid(),
  member uuid not null references public.profiles(id) on delete cascade,   -- who asked
  to_member uuid not null references public.profiles(id) on delete cascade,   -- the one who had blocked them
  at timestamptz not null default clock_timestamp(),
  through text not null check (through in ('request', 'card'))
);
create index if not exists block_attempts_pair_idx on private.block_attempts (member, to_member, at);
create index if not exists block_attempts_to_member_idx on private.block_attempts (to_member);
revoke all on private.block_attempts from public, anon, authenticated;
comment on table private.block_attempts is 'Each time a blocked person asked to connect: who, to whom, when and through what. For the people who run the app. No member reads it.';

comment on table private.connection_not_nows is 'Who pressed Not now on which ask to connect, or blocked the one who asked, and when. Read only by functions, and only for that member.';

-- When an account is deleted. These four rows are the one place that says it:
--   the blocker's goes: the block and its dates stay, against a profile that no longer has a name
--   the blocked person's goes: the blocks on them and their own attempts go with it
insert into private.former_member_rules (tbl, col, action, why) values
  ('private.person_blocks', 'blocker', 'keep', 'that someone was blocked, and when; the name is gone from the profile'),
  ('private.person_blocks', 'blocked', 'delete', 'the blocks on them'),
  ('private.block_attempts', 'member', 'delete', 'their own attempts to connect'),
  ('private.block_attempts', 'to_member', 'keep', 'that someone else tried, and when')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 2. the one read, and the record of an attempt ----------
create or replace function private.person_blocked(p_by uuid, p_who uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.person_blocks b where b.blocker = p_by and b.blocked = p_who and b.ended_at is null);
$$;

-- the same press sent again within a minute (its answer was lost) is the same attempt
create or replace function private.block_attempt(p_member uuid, p_to uuid, p_through text) returns void
language sql volatile security definer set search_path = '' as $$
  insert into private.block_attempts (member, to_member, through)
  select p_member, p_to, p_through
  where not exists (select 1 from private.block_attempts a where a.member = p_member and a.to_member = p_to and a.through = p_through
                      and a.at > clock_timestamp() - interval '1 minute');
$$;

-- A new ask to someone who had put the last one off: put off as well, while the ask they pressed Not now on would still
-- be waiting. The last one ended early, by a block (one that ran its six weeks is past them). The first press keeps its
-- date, so asking again never makes the six weeks longer: only a press made on an ask itself is later than that ask.
create or replace function private.ask_put_off_again(p_connection uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare c record; l record;
begin
  select x.requester, x.addressee into c from public.connections x where x.id = p_connection and x.status = 'pending';
  if not found then return; end if;
  select r.outcome, n.at into l from public.connection_requests r left join private.connection_not_nows n on n.request_id = r.id and n.member = c.addressee
  where r.requester = c.requester and r.addressee = c.addressee and r.outcome is not null order by r.created_at desc, r.outcome_at desc limit 1;
  if l.outcome is distinct from 'ran_out' or l.at is null then return; end if;
  if not exists (select 1 from public.connection_requests r join private.connection_not_nows n on n.request_id = r.id and n.member = c.addressee
                 where r.requester = c.requester and r.addressee = c.addressee and n.at = l.at and n.at >= r.created_at and private.ask_live(r.created_at)) then return; end if;
  insert into private.connection_not_nows (request_id, member, at) values (private.ask_open(p_connection), c.addressee, l.at) on conflict (request_id) do nothing;
end $$;

-- ---------- 3. block, unblock, and your own list ----------
create or replace function public.member_block(p_member uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record;
begin
  if uid is null or private.is_going(uid) or private.is_backoffice(uid) then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_member is null or p_member = uid or private.is_going(p_member) or private.is_backoffice(p_member) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  perform private.pair_lock(uid, p_member);
  if not private.person_blocked(uid, p_member) then
    insert into private.person_blocks (blocker, blocked) values (uid, p_member);
    -- read without locking the row: a waiting ask of theirs is not touched
    select x.id, x.status, x.requester into c from public.connections x
    where least(x.requester, x.addressee) = least(uid, p_member) and greatest(x.requester, x.addressee) = greatest(uid, p_member);
    if c.id is not null and c.status = 'accepted' then
      perform public.connection_remove(c.id);
    elsif c.id is not null and c.requester = uid then
      perform private.ask_run_out(c.id);          -- not 'withdrawn', which would hold the next ask for six weeks
    elsif c.id is not null then
      perform private.ask_not_now(c.id, uid);
    end if;
  end if;
  return jsonb_build_object('state', 'blocked', 'shared', coalesce((
    select jsonb_agg(jsonb_build_object('kind', s.kind, 'name', s.name) order by s.kind, lower(s.name), s.id) from (
      select 'board' as kind, b.name, b.id from public.boards b
      join public.board_members x on x.board_id = b.id and x.profile_id = uid
      join public.board_members y on y.board_id = b.id and y.profile_id = p_member
      where b.archived_at is null
      union all
      select 'team', b.name, b.id from public.businesses b
      join public.business_members x on x.business_id = b.id and x.profile_id = uid
      join public.business_members y on y.business_id = b.id and y.profile_id = p_member) s), '[]'::jsonb));
end $$;

create or replace function public.member_unblock(p_member uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_member is not null then
    perform private.pair_lock(uid, p_member);
    update private.person_blocks set ended_at = clock_timestamp() where blocker = uid and blocked = p_member and ended_at is null;
  end if;
  return jsonb_build_object('state', 'unblocked');
end $$;

-- the caller's own blocks, and nobody else's. Someone whose account is going is left out, as everywhere
create or replace function public.my_blocks() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when (select auth.uid()) is null then null else coalesce((
    select jsonb_agg(jsonb_build_object('id', p.id, 'first_name', p.first_name, 'last_name', p.last_name,
        'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'avatar_path', p.avatar_path,
        'blocked_at', b.blocked_at) order by b.blocked_at desc, b.id)
    from private.person_blocks b join public.profiles p on p.id = b.blocked and p.deleting_at is null and p.deleted_at is null
    where b.blocker = (select auth.uid()) and b.ended_at is null), '[]'::jsonb) end;
$$;

-- ---------- 4. who may call what ----------
revoke all on function private.person_blocked(uuid, uuid), private.block_attempt(uuid, uuid, text), private.ask_put_off_again(uuid) from public, anon, authenticated;
revoke all on function public.member_block(uuid), public.member_unblock(uuid), public.my_blocks() from public, anon;
grant execute on function public.member_block(uuid), public.member_unblock(uuid), public.my_blocks() to authenticated;
revoke insert on public.person_follows from authenticated;   -- the grants on its columns go with it

-- ---------- 5. the doors, patched in place ----------
-- Each text below must be there once, or this stops; every other line of each function stays as it is. The calls that
-- connect hold private.pair_lock first, as member_block does, so whichever lands first counts.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    array['public.connect_request(uuid,text,text)',
      '  perform private.pair_lock(uid, p_member);
',
      '  perform private.pair_lock(uid, p_member);
  if private.person_blocked(uid, p_member) then return jsonb_build_object(''state'', ''blocked''); end if;
'],
    array['public.connect_request(uuid,text,text)',
      '  if c.id is not null then
    if c.status = ''pending'' and c.requester = p_member then
',
      '  -- they have blocked you: an ask of yours that is out answers below as it does for anyone, and nothing new is made
  if private.person_blocked(p_member, uid) then
    perform private.block_attempt(uid, p_member, ''request'');
    if c.id is null or c.status <> ''pending'' or c.requester <> uid then return jsonb_build_object(''state'', ''unavailable''); end if;
  end if;
  if c.id is not null then
    if c.status = ''pending'' and c.requester = p_member then
'],
    array['public.connect_request(uuid,text,text)',
      '  update public.connection_requests set message = msg where connection_id = cid and requester = uid;
',
      '  update public.connection_requests set message = msg where connection_id = cid and requester = uid;
  perform private.ask_put_off_again(cid);
'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      '      return jsonb_build_object(''state'', ''sent'', ''connection_id'', cid, ''sent_at'', now());
',
      '      if not here then perform private.ask_put_off_again(cid); end if;
      return jsonb_build_object(''state'', ''sent'', ''connection_id'', cid, ''sent_at'', now());
'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      '  perform private.pair_lock(uid, owner_);
',
      '  perform private.pair_lock(uid, owner_);
  if private.person_blocked(uid, owner_) then return jsonb_build_object(''state'', ''blocked''); end if;
'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      '    if c.id is not null and c.status = ''accepted'' then
',
      '    -- they have blocked you: an ask of yours that is out answers below as it does for anyone, and nothing new is made
    if private.person_blocked(owner_, uid) then
      perform private.block_attempt(uid, owner_, ''card'');
      if c.id is null or c.status <> ''pending'' or c.requester <> uid then return jsonb_build_object(''state'', ''unavailable''); end if;
    end if;

    if c.id is not null and c.status = ''accepted'' then
'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      '        values (c.id, uid, owner_, ''scan'', msg, true, face, sh, coalesce(ev, old_ev));
',
      '        values (c.id, uid, owner_, ''scan'', msg, true, face, sh, coalesce(ev, old_ev));
        if private.person_blocked(owner_, uid) then perform private.ask_not_now(c.id, owner_); end if;   -- put off again, unseen
'],
    array['public.connect_by_card(text,uuid,uuid,text)',
      'when ''wait'', ''limit'' then return null;',
      'when ''wait'', ''limit'', ''unavailable'', ''blocked'' then return null;'],
    array['public.connection_accept(uuid)',
      '(c.addressee <> uid or not private.ask_live(c.created_at))',
      '(c.addressee <> uid or not private.ask_live(c.created_at)
      or private.person_blocked(c.requester, c.addressee) or private.person_blocked(c.addressee, c.requester))'],
    array['public.card_state(text,uuid,uuid,text)',
      '  select x.* into c from public.connections x
',
      '  if private.person_blocked(uid, owner_) then return jsonb_build_object(''state'', ''blocked'', ''in_person'', here); end if;
  select x.* into c from public.connections x
'],
    array['public.contact_save(uuid,text,uuid)',
      'p.deleting_at is null and not p.backoffice) then return false; end if;
',
      'p.deleting_at is null and not p.backoffice) then return false; end if;
  if private.person_blocked(p_member, uid) then return false; end if;
'],
    array['private.list_pool(uuid)',
      'where r.pid <> me.uid
',
      'where r.pid <> me.uid and not (b is null and private.person_blocked(r.pid, me.uid))   -- member to member: a business''s list is as it was
']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;
