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
--   * private.person_blocked(by, who) is the one read of a block between two people. What lists many people reads the
--     caller's blocks once, as a set (private.blocks_of), and compares each with that.
--
-- Calls for the app, for signed-in members only
--   * member_block(member): {"state": "blocked", "shared": [{"kind": "board" | "team", "name"}]}. The connection ends as
--     connection_remove ends it. Ben's waiting ask stays as it is for Ben and is put off for Lee; Lee's own waiting ask
--     is taken back by connection_take_back itself, so after an unblock the ordinary wait from that ask holds. Again on
--     someone blocked already: the same answer, and nothing changes.
--     A third kind of place joins the two when it is built (new-look 115), in private.shared_places.
--   * block_question(member): {"shared": [...], "businesses": [{"id", "name", "handle"}]}, the same places and where the
--     other works, as far as the caller sees them, for the question asked before a block. It changes nothing and says nothing of a block, so it answers the one who is blocked as it answers anyone.
--   * member_unblock(member): {"state": "unblocked"}. Nothing that ended comes back, and an ask that was put off stays so.
--   * my_blocks(): [{"id", "first_name", "last_name", "name", "avatar_path", "blocked_at"}], the caller's own, newest first.
--
-- What the doors answer across a block. Always an answer, never an error, so the attempt's record is kept
--   * connect_request, ask_by_card: {"state": "blocked"} to the one who blocked, before anything else about the two;
--     {"state": "unavailable"} to the one who is blocked. While an ask of theirs from before still waits, they answer
--     what they answer for any ask that is out. A scan in person then renews it for the asker, and it stays put off.
--   * connect_by_card: null for both. connection_accept: 'no such request' (P0002), detail 'gone'.
--   * card_state: {"state": "blocked", "in_person", "member"} to the one who blocked, member being whom they blocked. The
--     other's answer doesn't change.
--   * wait, in connect_request, ask_by_card and card_state, has "because": "block" when the caller's own block took back
--     their last ask. Nobody else learns it.
--   * directory_table, search_v2, search_all and find_member leave out whom the caller blocks (rows, counts, total,
--     filters), unless every word typed is in what they are called: the name, what they are also known as, the @handle.
--     Then "blocked" is true on the row, but for find_member, whose columns are as they were (an exact @handle or email
--     finds them there, a business alone does not). In the directory such a row is neither saved nor linked.
--   * my_contacts_table: whoever the caller blocks is in none of it (rows, counts, filters); they are in my_blocks().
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
  took_back uuid references public.connection_requests(id) on delete set null,   -- the blocker's own waiting ask, which it took back
  constraint person_blocks_two check (blocker <> blocked)
);
create unique index if not exists person_blocks_open_idx on private.person_blocks (blocker, blocked) where ended_at is null;
create index if not exists person_blocks_blocker_idx on private.person_blocks (blocker);
create index if not exists person_blocks_blocked_idx on private.person_blocks (blocked);
create index if not exists person_blocks_took_back_idx on private.person_blocks (took_back);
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

-- ---------- 3. block, unblock, and your own list ----------
-- why an ask has to wait: {"because": "block"} when it was the asker's own block that took their last ask back, else {}.
-- Asked only for whoever is asking, about their own block
create or replace function private.ask_wait_why(p_asker uuid, p_other uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when exists (
    select 1 from private.person_blocks b join public.connection_requests r on r.id = b.took_back
    where b.blocker = p_asker and b.blocked = p_other and r.created_at + private.ask_wait() = private.ask_wait_until(p_asker, p_other))
    then jsonb_build_object('because', 'block') else '{}'::jsonb end;
$$;

-- what someone is called, as search reads it: the name, what they are also known as, and the @handle
create or replace function private.name_words(p_who uuid) returns text
language sql stable security definer set search_path = '' as $$
  select private.search_norm(p.first_name, p.last_name, p.aka, p.handle) from public.profiles p where p.id = p_who;
$$;

-- The one rule for finding members: whom you block is left out, unless every word you typed is in what they are called.
-- Asked as: id <> all (your blocks) or private.named_by(id, words), so the words are read only for whom you block
create or replace function private.named_by(p_who uuid, p_words text[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select cardinality(p_words) > 0 and private.name_words(p_who) like all (p_words);
$$;

-- whom someone blocks (p_ever: or has blocked), and who blocks someone: each read once a call, never once a person listed
create or replace function private.blocks_of(p_by uuid, p_ever boolean) returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct b.blocked), '{}') from private.person_blocks b where b.blocker = p_by and (p_ever or b.ended_at is null);
$$;
create or replace function private.blockers_of(p_who uuid) returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct b.blocker), '{}') from private.person_blocks b where b.blocked = p_who and b.ended_at is null;
$$;

-- the boards and teams two members are both on. Someone whose account is being deleted is on none, as in each one's own list
create or replace function private.shared_places(p_a uuid, p_b uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('kind', s.kind, 'name', s.name) order by s.kind, lower(s.name), s.id), '[]'::jsonb) from (
    select 'board' as kind, b.name, b.id from public.boards b
    join public.board_members x on x.board_id = b.id and x.profile_id = p_a
    join public.board_members y on y.board_id = b.id and y.profile_id = p_b
    where b.archived_at is null
    union all
    select 'team', b.name, b.id from public.businesses b
    join public.business_members x on x.business_id = b.id and x.profile_id = p_a
    join public.business_members y on y.business_id = b.id and y.profile_id = p_b) s
  where p_a <> p_b and exists (select 1 from public.profiles p where p.id = p_b and p.deleting_at is null);
$$;

-- what the question before a block names: the places the caller is on too, and the businesses on the app the other works
-- at or is on the team of, each once, when the caller sees them in full (with a name only, no business is named)
create or replace function public.block_question(p_member uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shared', private.shared_places((select auth.uid()), p_member),
    'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle) order by w.o, w.position, w.created_at, lower(b.name), b.id)
      from (select distinct on (x.business_id) x.* from (
              select f.business_id, 1 as o, f.position, f.created_at from public.work_emails f where f.profile_id = p_member and f.business_id is not null
              union all
              select m.business_id, 2, null, null from public.business_members m where m.profile_id = p_member) x
            order by x.business_id, x.o, x.position, x.created_at) w
      join public.businesses b on b.id = w.business_id
      where p_member <> (select auth.uid()) and private.sees_in_full((select auth.uid()), p_member)), '[]'::jsonb));
$$;

create or replace function public.member_block(p_member uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record; bid uuid;
begin
  if uid is null or private.is_going(uid) or private.is_backoffice(uid) then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_member is null or p_member = uid or private.is_going(p_member) or private.is_backoffice(p_member) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  perform private.pair_lock(uid, p_member);
  if not private.person_blocked(uid, p_member) then
    insert into private.person_blocks (blocker, blocked) values (uid, p_member) returning id into bid;
    -- read without locking the row: a waiting ask of theirs is not touched
    select x.id, x.status, x.requester into c from public.connections x
    where least(x.requester, x.addressee) = least(uid, p_member) and greatest(x.requester, x.addressee) = greatest(uid, p_member);
    if c.id is not null and c.status = 'accepted' then
      perform public.connection_remove(c.id);
    elsif c.id is not null and c.requester = uid then
      update private.person_blocks set took_back = private.ask_open(c.id) where id = bid;
      perform public.connection_take_back(c.id);  -- the same whatever they had done with it
    elsif c.id is not null then
      perform private.ask_not_now(c.id, uid);
    end if;
  end if;
  return jsonb_build_object('state', 'blocked', 'shared', private.shared_places(uid, p_member));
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
revoke all on function private.person_blocked(uuid, uuid), private.block_attempt(uuid, uuid, text),
  private.shared_places(uuid, uuid), private.ask_wait_why(uuid, uuid), private.name_words(uuid),
  private.named_by(uuid, text[]), private.blocks_of(uuid, boolean), private.blockers_of(uuid) from public, anon, authenticated;
revoke all on function public.block_question(uuid), public.member_block(uuid), public.member_unblock(uuid), public.my_blocks() from public, anon;
grant execute on function public.block_question(uuid), public.member_block(uuid), public.member_unblock(uuid), public.my_blocks() to authenticated;
revoke insert on public.person_follows from authenticated;   -- the grants on its columns go with it

-- ---------- 5. the doors, patched in place ----------
-- Each text below is on one line and starts at its first word, so a function's indentation doesn't matter. It must be
-- there once, or this stops; every other line of each function stays as it is. The calls that
-- connect hold private.pair_lock first, as member_block does, so whichever lands first counts.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    array['public.connect_request(uuid,text,text)',
      'perform private.pair_lock(uid, p_member);',
      'perform private.pair_lock(uid, p_member);
  if private.person_blocked(uid, p_member) then return jsonb_build_object(''state'', ''blocked''); end if;'],
    array['public.connect_request(uuid,text,text)',
      'if c.id is not null then',
      '-- they have blocked you: an ask of yours that is out answers below as it does for anyone, and nothing new is made
  if private.person_blocked(p_member, uid) then
    perform private.block_attempt(uid, p_member, ''request'');
    if c.id is null or c.status <> ''pending'' or c.requester <> uid then return jsonb_build_object(''state'', ''unavailable''); end if;
  end if;
  if c.id is not null then'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      'perform private.pair_lock(uid, owner_);',
      'perform private.pair_lock(uid, owner_);
  if private.person_blocked(uid, owner_) then return jsonb_build_object(''state'', ''blocked''); end if;'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      'if c.id is not null and c.status = ''accepted'' then',
      '-- they have blocked you: an ask of yours that is out answers below as it does for anyone, and nothing new is made
    if private.person_blocked(owner_, uid) then
      perform private.block_attempt(uid, owner_, ''card'');
      if c.id is null or c.status <> ''pending'' or c.requester <> uid then return jsonb_build_object(''state'', ''unavailable''); end if;
    end if;

    if c.id is not null and c.status = ''accepted'' then'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      'values (c.id, uid, owner_, ''scan'', msg, true, face, sh, coalesce(ev, old_ev));',
      'values (c.id, uid, owner_, ''scan'', msg, true, face, sh, coalesce(ev, old_ev));
        if private.person_blocked(owner_, uid) then perform private.ask_not_now(c.id, owner_); end if;   -- put off again, unseen'],
    array['public.connect_by_card(text,uuid,uuid,text)',
      'when ''wait'', ''limit'' then return null;',
      'when ''wait'', ''limit'', ''unavailable'', ''blocked'' then return null;'],
    array['public.connection_accept(uuid)',
      '(c.addressee <> uid or not private.ask_live(c.created_at))',
      '(c.addressee <> uid or not private.ask_live(c.created_at)
      or private.person_blocked(c.requester, c.addressee) or private.person_blocked(c.addressee, c.requester))'],
    array['public.card_state(text,uuid,uuid,text)',
      'select x.* into c from public.connections x',
      'if private.person_blocked(uid, owner_) then return jsonb_build_object(''state'', ''blocked'', ''in_person'', here, ''member'', owner_); end if;
  select x.* into c from public.connections x'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)',
      'group by x.pid),',
      'where x.pid <> all (blk)   -- whom you block is in your list of blocks only
    group by x.pid),'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)',
      'uid uuid := (select auth.uid());',
      'uid uuid := (select auth.uid());
  blk uuid[] := private.blocks_of(uid, false);'],
    array['public.directory_table(text,jsonb,text,text,integer,integer)',
      'uid uuid := (select auth.uid());',
      'uid uuid := (select auth.uid());
  blk uuid[] := private.blocks_of(uid, false);'],
    array['public.search_v2(text,text,jsonb,text,integer,integer)',
      'uid uuid := (select auth.uid());',
      'uid uuid := (select auth.uid());
  blk uuid[] := private.blocks_of(uid, false);'],
    array['public.search_all(text)',
      'uid uuid := auth.uid();',
      'uid uuid := auth.uid();
  blk uuid[] := private.blocks_of(uid, false);'],
    array['public.find_member(text)',
      'declare uid uuid := auth.uid(); s text',
      'declare uid uuid := auth.uid(); blk uuid[] := private.blocks_of(uid, false); s text'],
    array['public.connect_request(uuid,text,text)',
      '''until'', held, ''requests'', private.request_quota(uid));',
      '''until'', held, ''requests'', private.request_quota(uid)) || private.ask_wait_why(uid, p_member);'],
    array['public.ask_by_card(text,uuid,uuid,text)',
      'return jsonb_build_object(''state'', ''wait'', ''until'', held);',
      'return jsonb_build_object(''state'', ''wait'', ''until'', held) || private.ask_wait_why(uid, owner_);'],
    array['public.card_state(text,uuid,uuid,text)',
      'return jsonb_build_object(''state'', ''wait'', ''in_person'', false, ''until'', held);',
      'return jsonb_build_object(''state'', ''wait'', ''in_person'', false, ''until'', held) || private.ask_wait_why(uid, owner_);'],
    array['public.directory_table(text,jsonb,text,text,integer,integer)',
      'and (au.banned_until is null or au.banned_until <= now())),',
      'and (au.banned_until is null or au.banned_until <= now())
      and (p.id <> all (blk) or private.named_by(p.id, words))),'],
    array['public.directory_table(text,jsonb,text,text,integer,integer)',
      'rel.connected, rel.sent, rel.received, rel.saved,',
      'rel.connected, rel.sent, rel.received, rel.saved, rel.blocked,'],
    array['public.directory_table(text,jsonb,text,text,integer,integer)',
      's.member = l.id and s.removed_at is null) as saved) rel',
      's.member = l.id and s.removed_at is null) and l.id <> all (blk) as saved,
      l.id = any (blk) as blocked) rel'],
    array['public.directory_table(text,jsonb,text,text,integer,integer)',
      '''saved'', x.saved,',
      '''saved'', x.saved, ''blocked'', x.blocked,'],
    array['private.sv_people(uuid,text[],jsonb,text)',
      'and (cardinality(words) = 0 or private.member_hay(uid, p.id) like all (words))',
      'and (cardinality(words) = 0 or private.member_hay(uid, p.id) like all (words))
      and (p.id <> all (((select private.blocks_of(uid, false))::uuid[])) or private.named_by(p.id, words))'],
    array['private.sv_people(uuid,text[],jsonb,text)',
      '''connected'', k.connected, ''following'', k.following,',
      '''connected'', k.connected, ''following'', k.following,
      ''blocked'', k.kind = ''member'' and k.id = any (((select private.blocks_of(uid, false))::uuid[])),'],
    array['public.search_v2(text,text,jsonb,text,integer,integer)',
      'where p.city is not null and p.id <> uid and p.deleting_at is null and (p.searchable',
      'where p.city is not null and p.id <> uid and p.deleting_at is null and (p.id <> all (blk) or private.named_by(p.id, words)) and (p.searchable'],
    array['public.search_all(text)',
      'where p.id <> uid and p.deleting_at is null and private.sees_in_full(uid, p.id)',
      'where p.id <> uid and p.deleting_at is null and private.sees_in_full(uid, p.id) and (p.id <> all (blk) or private.named_by(p.id, words))'],
    array['public.search_all(text)',
      '''last_talk'', f.last_talk, ''connected'', f.connected,',
      '''last_talk'', f.last_talk, ''connected'', f.connected,
        ''blocked'', f.kind = ''member'' and f.id = any (blk),'],
    array['public.search_all(text)',
      'select ''member'' as kind, p.id, p.handle, p.avatar_path,',
      'select ''member'' as kind, p.id, p.handle, p.avatar_path, p.id = any (blk) as blocked,'],
    array['public.search_all(text)',
      'where s.kind = ''profile'' and qn operator(extensions.<%) s.txt',
      'where s.kind = ''profile'' and qn operator(extensions.<%) s.txt
          and (p.id <> all (blk) or qn operator(extensions.<%) private.name_words(p.id))'],
    array['public.find_member(text)',
      'and (p.searchable or private.are_connected(uid, p.id))',
      'and (p.searchable or private.are_connected(uid, p.id)) and p.id <> all (blk)   -- found by the business alone'],
    array['public.contact_save(uuid,text,uuid)',
      'p.deleting_at is null and not p.backoffice) then return false; end if;',
      'p.deleting_at is null and not p.backoffice) then return false; end if;
  if private.person_blocked(p_member, uid) then return false; end if;'],
    array['private.list_pool(uuid)',
      'where r.pid <> me.uid',
      'where r.pid <> me.uid and not (b is null and r.pid = any ((select private.blockers_of((select auth.uid())))::uuid[]))   -- member to member: a business''s list is as it was']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;
