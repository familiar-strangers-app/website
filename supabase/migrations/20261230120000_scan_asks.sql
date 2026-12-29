-- A scan asks, and both people say yes (new look, ticket 120 part 1, the database).
--
-- Two members are connected when the second one says yes: by pressing Accept, or because each has asked the other.
--
-- The words used here
--   * An ask is a request to connect that waits for the other person: a pending row in public.connections, with its
--     record in public.connection_requests (which members can't read).
--   * In person: the ask came from a link whose tag is of a share made by showing that same card's code on its owner's
--     own screen (card_shares.method 'show', the sharer the owner) since the card last got a new code. It lasts until
--     "Make a new code"; with an older tag the ask is an ordinary one. private.shown_on_screen() decides, when the ask is
--     made, and connection_requests.in_person keeps it.
--   * Not now: the person asked says no for now. Kept in private.connection_not_nows, by ask. The connections row isn't
--     touched. The person who pressed it no longer gets that ask; if they ask the other person later, by any call, the
--     two are connected.
--   * The wait: six weeks from the day an ask was made. private.ask_wait() is the one place that holds the length.
--
-- Calls for the app, all for signed-in members only
--   * ask_by_card(handle, code, face, tag): asks the owner of a card. The same arguments as connect_by_card, which stays
--     as it is. Answers a state, never an error for something a person can do:
--       {"state": "sent", "connection_id", "sent_at"}            the ask is waiting (a second press answers the same)
--       {"state": "connected_now", "connection_id"}              they had already asked you
--       {"state": "already_connected", "connection_id"}
--       {"state": "own_card"} | {"state": "no_card"}
--       {"state": "wait", "until"}                               you took your last ask back; you can ask again then
--       {"state": "limit", "resets_at", "requests"}              the day's 20 are used
--     An in-person ask isn't counted in the 20 and isn't held by the wait. One made while an ask waits makes that ask
--     a fresh one: its six weeks start again and it is put to the other person again.
--   * card_state(handle, code, face, tag): where the reader stands with a card, for the card's page.
--   * asks_for_me(connection): the asks waiting for the reader, with how each started; with an id, that one or none.
--   * connection_take_back(connection): the asker takes an ask back. Says so when the other person had already said yes.
--   * connect_request, connection_accept, connection_decline, connection_remove, my_requests: the same arguments and
--     answers, with these added: connect_request may answer {"state": "wait", "until"}; connection_decline answers
--     "gone": true beside "none"; my_requests gives "ask_again_from" on the asks you sent.
--
-- What an accepted ask leaves, whichever call accepted it: first_links from the ask (source, event, card, share), met_at
-- for both when the two were at the same event, and an introduction when a contact had passed the card on.
--
-- A nightly job, asks-run-out, ends the asks past six weeks and keeps that they ran out.
--
-- One check is made again, wider, in one statement (connection_requests.outcome). Nothing else goes. Safe to run twice.

-- ---------- 1. the record of an ask ----------
alter table public.connection_requests
  add column if not exists in_person boolean,   -- null: made before this file
  add column if not exists face_id uuid,        -- the card, the share and the event it came through; no foreign keys, so
  add column if not exists via_share uuid,      -- the record outlives them
  add column if not exists event_id uuid;
-- 'ran_out': nobody answered within the wait. 'asked_again': a scan in person made it a fresh ask, with a row of its own
alter table public.connection_requests
  drop constraint if exists connection_requests_outcome_check,
  add constraint connection_requests_outcome_check
    check (outcome in ('accepted', 'declined', 'withdrawn', 'ran_out', 'asked_again'));
-- the asks waiting now go by the new rules; those that ended before hold nobody
update public.connection_requests set in_person = false where outcome is null and in_person is null;

create table if not exists private.connection_not_nows (
  request_id uuid primary key references public.connection_requests(id) on delete cascade,   -- which ask
  member uuid not null references public.profiles(id) on delete cascade,                     -- who pressed it
  at timestamptz not null default now()
);
create index if not exists connection_not_nows_member_idx on private.connection_not_nows (member);
revoke all on private.connection_not_nows from public, anon, authenticated;
comment on table private.connection_not_nows is 'Who pressed Not now on which ask to connect, and when. Read only by functions, and only for the member who pressed it.';

insert into private.former_member_rules (tbl, col, action, why) values
  ('private.connection_not_nows', 'member', 'keep', 'who pressed Not now on an ask')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 2. the rules, each in one place ----------
create or replace function private.ask_wait() returns interval
language sql immutable set search_path = '' as $$ select interval '42 days' $$;

create or replace function private.ask_live(p_asked timestamptz) returns boolean
language sql stable set search_path = '' as $$ select p_asked + private.ask_wait() > now() $$;

-- One at a time for a pair: every call here that makes, accepts, puts off or takes back an ask holds this first, then
-- reads the row again, so whichever lands first counts
create or replace function private.pair_lock(a uuid, b uuid) returns void
language sql volatile set search_path = '' as $$
  select pg_advisory_xact_lock(hashtextextended('connection:' || least(a, b) || ':' || greatest(a, b), 0));
$$;

-- Is this share the code of the owner's card shown on their own screen? p_face says which card, as on a connections row:
-- a work card's email, or null for the personal card. A share from before the card's latest new code doesn't count
create or replace function private.shown_on_screen(p_share uuid, p_owner uuid, p_face uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.card_shares s join public.cards k on k.id = s.card_id
                 where s.id = p_share and s.method = 'show' and s.sharer_id = p_owner and k.profile_id = p_owner
                   and case when p_face is null then k.kind = 'personal' else k.kind = 'work' and k.work_email_id = p_face end
                   and (k.code_changed_at is null or s.created_at > k.code_changed_at));
$$;

-- the event on now that both are going to, or may be
create or replace function private.event_on_now(a uuid, b uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select e.id from public.events e
  join public.rsvps x on x.event_id = e.id and x.profile_id = a and x.status <> 'not_going'
  join public.rsvps y on y.event_id = e.id and y.profile_id = b and y.status <> 'not_going'
  where now() between e.starts_at - interval '2 hours' and coalesce(e.ends_at, e.starts_at + interval '6 hours') + interval '3 hours'
  order by e.starts_at desc limit 1;
$$;

-- the open record of a waiting ask, made from the connections row when it has none
create or replace function private.ask_open(p_connection uuid) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare rid uuid;
begin
  select r.id into rid from public.connection_requests r
  where r.connection_id = p_connection and r.outcome is null order by r.created_at desc limit 1;
  if rid is null then
    insert into public.connection_requests (connection_id, requester, addressee, source, created_at, in_person, face_id, via_share, event_id)
    select c.id, c.requester, c.addressee, coalesce(c.source, 'app'), c.created_at, false, c.face_id, c.via_share, c.event_id
    from public.connections c where c.id = p_connection and c.status = 'pending'
    returning id into rid;
  end if;
  return rid;
end $$;

-- was Not now pressed on the ask that is waiting? For the reads of the member who pressed it
create or replace function private.ask_put_off(p_connection uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.connection_requests r join private.connection_not_nows n on n.request_id = r.id
                 where r.connection_id = p_connection and r.outcome is null);
$$;

-- keeps that an ask ran out, and ends it for both
create or replace function private.ask_run_out(p_connection uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform private.ask_open(p_connection);
  update public.connection_requests set outcome = 'ran_out', outcome_at = now() where connection_id = p_connection and outcome is null;
  delete from public.connections where id = p_connection and status = 'pending';
end $$;

-- until when the wait holds asker's next ask to the other member: only after asker took one back, and not once the two
-- have been connected since. Null: nothing holds it
create or replace function private.ask_wait_until(p_asker uuid, p_other uuid) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select max(r.created_at) + private.ask_wait() from public.connection_requests r
  where r.requester = p_asker and r.addressee = p_other and r.outcome = 'withdrawn' and r.in_person is not null
    and private.ask_live(r.created_at)
    and not exists (select 1 from private.connection_endings e
                    where e.member_a = least(p_asker, p_other) and e.member_b = greatest(p_asker, p_other)
                      and e.connected_at > r.outcome_at);
$$;

-- two members met at an event: noted for both, once
create or replace function private.met_by_scan(a uuid, b uuid, p_event uuid) returns void
language sql volatile security definer set search_path = '' as $$
  insert into public.met_at (owner, member_id, event_id, source)
  select x.owner, x.member, p_event, 'scan' from (values (a, b), (b, a)) x(owner, member) where p_event is not null
  on conflict do nothing;
$$;

-- a card a contact passed on: they introduced the two. Not when that contact's account is gone or going; and whatever
-- stops the introduction, the two are still connected
create or replace function private.introduced_by_share(p_share uuid, p_owner uuid, p_other uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  insert into public.introductions (introducer, person_a, person_b)
  select s.sharer_id, p_owner, p_other from public.card_shares s join public.cards k on k.id = s.card_id
  join public.profiles p on p.id = s.sharer_id and p.deleted_at is null and p.deleting_at is null
  where s.id = p_share and s.method like 'pass_%' and k.profile_id = p_owner and s.sharer_id not in (p_owner, p_other)
  on conflict do nothing;
exception when others then
  raise warning 'introduced_by_share: introduction not made: %', sqlerrm;
end $$;

-- ---------- 3. the triggers on connections ----------
-- the 20 a day: every ask but one in person, whichever call makes it
create or replace function private.request_quota(p uuid) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('limit', 20, 'used', count(*), 'left', greatest(20 - count(*), 0),
    'resets_at', case when count(*) >= 20 then
      (select r.created_at + interval '24 hours' from public.connection_requests r
       where r.requester = p and r.in_person is not true and r.created_at > now() - interval '24 hours'
       order by r.created_at desc offset 19 limit 1) end)
  from public.connection_requests q where q.requester = p and q.in_person is not true and q.created_at > now() - interval '24 hours';
$$;

create or replace function private.connection_request_limit() returns trigger
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); q jsonb;
begin
  -- only a member asking for themselves; a card scan that connects at once is no request, and one in person isn't counted
  if uid is null or new.requester is distinct from uid then return new; end if;
  if new.source = 'scan' and (new.status = 'accepted' or private.shown_on_screen(new.via_share, new.addressee, new.face_id)) then return new; end if;
  q := private.request_quota(uid);
  if (q ->> 'left')::int <= 0 then
    raise exception 'daily request limit' using errcode = 'FS429', detail = coalesce(q ->> 'resets_at', '');
  end if;
  return new;
end $$;

-- accepting by itself (profiles.auto_accept): never for an ask made from a card
create or replace function public.connections_before_insert() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.status = 'pending' and new.source is distinct from 'scan'
     and exists (select 1 from public.profiles where id = new.addressee and auto_accept) then
    new.status := 'accepted'; new.accepted_at := now();
  end if;
  return new;
end $$;

-- every request is recorded, and how it ended
create or replace function private.connection_request_log() returns trigger
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if tg_op = 'INSERT' then
    if uid is null or new.requester is distinct from uid or (new.source = 'scan' and new.status = 'accepted') then return null; end if;
    insert into public.connection_requests (connection_id, requester, addressee, source, outcome, outcome_at, in_person, face_id, via_share, event_id)
    values (new.id, new.requester, new.addressee, coalesce(new.source, 'app'),
            case when new.status = 'accepted' then 'accepted' end, case when new.status = 'accepted' then now() end,
            coalesce(new.source = 'scan' and private.shown_on_screen(new.via_share, new.addressee, new.face_id), false),
            new.face_id, new.via_share, new.event_id);
  elsif tg_op = 'UPDATE' then
    if old.status = 'pending' and new.status is distinct from 'pending' then
      update public.connection_requests set outcome = case when new.status = 'accepted' then 'accepted' else 'declined' end, outcome_at = now()
      where connection_id = new.id and outcome is null;
    end if;
  elsif tg_op = 'DELETE' then
    if old.status = 'pending' and uid is not null and uid in (old.requester, old.addressee) then
      update public.connection_requests set outcome = case when uid = old.requester then 'withdrawn' else 'declined' end, outcome_at = now()
      where connection_id = old.id and outcome is null;
    end if;
  end if;
  return null;
end $$;

-- an ask becomes a connection, by whichever call: the event kept with the ask goes on the row before the first link is
-- written from it ...
create or replace function private.ask_accepted_event() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'pending' and new.status = 'accepted' and new.source = 'scan' and new.event_id is null then
    select e.id into new.event_id from public.connection_requests r join public.events e on e.id = r.event_id
    where r.connection_id = new.id and r.outcome is null order by r.created_at desc limit 1;
  end if;
  return new;
end $$;
drop trigger if exists ask_accepted_event on public.connections;
create trigger ask_accepted_event before update of status on public.connections
  for each row execute function private.ask_accepted_event();

-- ... and after it: they met there, and whoever passed the card on introduced them
create or replace function private.ask_accepted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'pending' and new.status = 'accepted' and new.source = 'scan' then
    perform private.met_by_scan(new.requester, new.addressee, new.event_id);
    perform private.introduced_by_share(x.share, new.addressee, new.requester)
    from (select new.via_share as share
          union select r.via_share from public.connection_requests r where r.connection_id = new.id) x
    where x.share is not null;
  end if;
  return null;
end $$;
drop trigger if exists ask_accepted on public.connections;
create trigger ask_accepted after update of status on public.connections
  for each row execute function private.ask_accepted();

-- ---------- 4. asking ----------
create or replace function public.ask_by_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); k public.cards; owner_ uuid; face uuid; sh uuid; here boolean; ev uuid; ev_open uuid;
  c record; cid uuid; rid uuid; held timestamptz; q jsonb; msg text; old_ev uuid;
begin
  if uid is null or not exists (select 1 from public.profiles p where p.id = uid and p.deleting_at is null and p.deleted_at is null
                                  and not p.backoffice) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  k := private.resolve_card(p_token, p_face);
  if k.id is null or private.is_going(k.profile_id) or private.is_backoffice(k.profile_id) then
    return jsonb_build_object('state', 'no_card');
  end if;
  owner_ := k.profile_id;
  if owner_ = uid then return jsonb_build_object('state', 'own_card'); end if;
  face := case when k.kind = 'work' then k.work_email_id end;
  if p_tag ~ '^[a-z0-9]{8,16}$' then
    select s.id into sh from public.card_shares s join public.cards x on x.id = s.card_id where s.tag = p_tag and x.profile_id = owner_;
  end if;
  here := private.shown_on_screen(sh, owner_, face);
  ev := private.event_on_now(uid, owner_);
  -- a waiting ask's row is read by both people, so it names the event only when both are down for it by name. The record
  -- of the ask has it either way, and the connection gets it from there
  select ev into ev_open where not exists (select 1 from public.rsvps r where r.event_id = ev and r.profile_id in (uid, owner_)
                                             and r.visibility is distinct from 'public');

  perform private.pair_lock(uid, owner_);
  for attempt in 1..3 loop
    select x.id, x.status, x.requester, x.created_at, x.source, x.event_id, x.face_id, x.via_share into c from public.connections x
    where least(x.requester, x.addressee) = least(uid, owner_) and greatest(x.requester, x.addressee) = greatest(uid, owner_) for update;

    if c.id is not null and c.status = 'pending' and not private.ask_live(c.created_at) then
      perform private.ask_run_out(c.id);
      c.id := null;
    end if;

    if c.id is not null and c.status = 'accepted' then
      perform private.met_by_scan(uid, owner_, ev);
      return jsonb_build_object('state', 'already_connected', 'connection_id', c.id);
    end if;

    if c.id is not null and c.requester = owner_ then      -- they asked you: that's both of you
      -- how it started is their ask's to say: its card, share and event stay. An ask that was no scan and has none of the
      -- three takes this scan's
      if c.source is distinct from 'scan' and c.face_id is null and c.via_share is null and c.event_id is null then
        update public.connections x set status = 'accepted', accepted_at = now(), event_id = ev, face_id = face,
          face_owner = case when face is not null then owner_ end, via_share = sh
        where x.id = c.id;
      else
        update public.connections x set status = 'accepted', accepted_at = now() where x.id = c.id;
      end if;
      perform private.met_by_scan(uid, owner_, ev);
      perform private.introduced_by_share(sh, owner_, uid);
      return jsonb_build_object('state', 'connected_now', 'connection_id', c.id);
    end if;

    if c.id is not null then                               -- your own ask is still waiting
      if here then                                         -- in person now: a fresh ask in the same row
        rid := private.ask_open(c.id);
        -- the same scan sent again within a minute (its answer was lost) is the same ask
        if exists (select 1 from public.connection_requests r where r.id = rid and r.in_person and r.via_share = sh
                     and r.created_at > now() - interval '1 minute') then
          return jsonb_build_object('state', 'sent', 'connection_id', c.id, 'sent_at', c.created_at);
        end if;
        update public.connection_requests set outcome = 'asked_again', outcome_at = now() where id = rid returning message, event_id into msg, old_ev;
        update public.connections x set created_at = now(), source = 'scan', face_id = face,
          face_owner = case when face is not null then owner_ end, via_share = sh,
          -- at an event now, that one, or none on the row when it can't be named there; the record below has it
          event_id = case when ev is null then x.event_id else ev_open end
        where x.id = c.id;
        insert into public.connection_requests (connection_id, requester, addressee, source, message, in_person, face_id, via_share, event_id)
        values (c.id, uid, owner_, 'scan', msg, true, face, sh, coalesce(ev, old_ev));
        c.created_at := now();
      end if;
      return jsonb_build_object('state', 'sent', 'connection_id', c.id, 'sent_at', c.created_at);
    end if;

    if not here then
      held := private.ask_wait_until(uid, owner_);
      if held is not null then return jsonb_build_object('state', 'wait', 'until', held); end if;
    end if;
    begin
      insert into public.connections (requester, addressee, status, source, event_id, face_id, face_owner, via_share)
      values (uid, owner_, 'pending', 'scan', ev_open, face, case when face is not null then owner_ end, sh)
      on conflict do nothing returning id into cid;
    exception when sqlstate 'FS429' then
      q := private.request_quota(uid);
      return jsonb_build_object('state', 'limit', 'resets_at', q -> 'resets_at', 'requests', q);
    end;
    if cid is not null then
      update public.connection_requests set event_id = ev where connection_id = cid and ev is not null;
      return jsonb_build_object('state', 'sent', 'connection_id', cid, 'sent_at', now());
    end if;
    -- a row for the two went in from elsewhere in the same moment: read it and answer from it
  end loop;
  raise exception 'try again' using errcode = '40001';
end $$;

-- asks a member by id. One at a time for a pair; an ask past its six weeks is over; the wait after taking one back holds
create or replace function public.connect_request(p_member uuid, p_message text default null, p_source text default 'app')
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); msg text := nullif(trim(coalesce(p_message, '')), ''); c record; cid uuid; st text; src text;
  held timestamptz;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  if length(msg) > 200 then raise exception 'message length' using errcode = '22023'; end if;
  if p_member is null or p_member = uid
     or not exists (select 1 from public.profiles p where p.id = p_member and p.deleting_at is null and not p.backoffice) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  perform private.pair_lock(uid, p_member);
  select x.id, x.status, x.requester, x.created_at into c from public.connections x
  where (x.requester = uid and x.addressee = p_member) or (x.requester = p_member and x.addressee = uid)
  order by x.status = 'accepted' desc limit 1 for update;
  if c.id is not null and c.status = 'pending' and not private.ask_live(c.created_at) then
    perform private.ask_run_out(c.id);
    c.id := null;
  end if;
  if c.id is not null then
    if c.status = 'pending' and c.requester = p_member then
      update public.connections set status = 'accepted', accepted_at = now() where id = c.id;   -- they asked you: accept
      st := 'connected';
    else
      st := case when c.status = 'accepted' then 'connected' else 'request_sent' end;
    end if;
    return jsonb_build_object('state', st, 'connection_id', c.id, 'new', false, 'requests', private.request_quota(uid));
  end if;
  held := private.ask_wait_until(uid, p_member);
  if held is not null then
    return jsonb_build_object('state', 'wait', 'connection_id', null, 'new', false, 'until', held, 'requests', private.request_quota(uid));
  end if;
  src := case when p_source = 'directory' and exists (select 1 from public.profiles p where p.id = p_member and p.searchable)
              then 'directory' when p_source = 'event_invite' then 'event_invite' else 'app' end;
  insert into public.connections (requester, addressee, status, source) values (uid, p_member, 'pending', src)
  returning id, status into cid, st;
  update public.connection_requests set message = msg where connection_id = cid and requester = uid;
  return jsonb_build_object('state', case when st = 'accepted' then 'connected' else 'request_sent' end, 'connection_id', cid,
    'new', true, 'requests', private.request_quota(uid));
end $$;

-- ---------- 5. answering, and taking back ----------
-- An ask that is gone, or past its six weeks, can't be accepted: 'no such request' (P0002), detail 'gone'
create or replace function public.connection_accept(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select x.requester, x.addressee into c from public.connections x where x.id = p_connection and uid in (x.requester, x.addressee);
  if found then perform private.pair_lock(c.requester, c.addressee); end if;
  select x.id, x.status, x.requester, x.addressee, x.created_at into c from public.connections x
  where x.id = p_connection and uid in (x.requester, x.addressee) for update;
  if c.id is null or (c.status = 'pending' and (c.addressee <> uid or not private.ask_live(c.created_at))) then
    raise exception 'no such request' using errcode = 'P0002', detail = 'gone';
  end if;
  if c.status = 'pending' then
    update public.connections set status = 'accepted', accepted_at = now() where id = c.id;
  end if;
  return jsonb_build_object('state', 'connected', 'connection_id', c.id);
end $$;

-- Not now, for the two calls below: true when the ask was there to put off. Takes no lock on the connections row and
-- writes nothing to it
create or replace function private.ask_not_now(p_connection uuid, p_member uuid) returns boolean
language plpgsql volatile security definer set search_path = '' as $$
declare c record;
begin
  select x.requester, x.addressee into c from public.connections x where x.id = p_connection and x.addressee = p_member and x.status = 'pending';
  if not found then return false; end if;
  perform private.pair_lock(c.requester, c.addressee);
  if not exists (select 1 from public.connections x where x.id = p_connection and x.addressee = p_member and x.status = 'pending'
                   and private.ask_live(x.created_at)) then return false; end if;
  insert into private.connection_not_nows (request_id, member) values (private.ask_open(p_connection), p_member) on conflict (request_id) do nothing;
  return true;
end $$;

create or replace function public.connection_decline(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  if private.ask_not_now(p_connection, uid) then return jsonb_build_object('state', 'declined'); end if;
  return jsonb_build_object('state', 'none', 'gone', true);
end $$;

-- ends a connection, or takes back your own waiting ask. From the person asked, on a waiting ask, it is a Not now
create or replace function public.connection_remove(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select x.requester, x.addressee into c from public.connections x where x.id = p_connection and uid in (x.requester, x.addressee);
  if not found then return jsonb_build_object('state', 'none'); end if;
  perform private.pair_lock(c.requester, c.addressee);
  if private.ask_not_now(p_connection, uid) then return jsonb_build_object('state', 'removed'); end if;
  delete from public.connections x where x.id = p_connection and (x.requester = uid or (x.addressee = uid and x.status = 'accepted'))
  returning requester, addressee, status into c;
  if not found then return jsonb_build_object('state', 'none'); end if;
  -- not for a request still waiting, a deleted account, or the office account (which saves nobody)
  if c.status = 'accepted' and not private.is_going(c.requester) and not private.is_going(c.addressee)
     and not private.is_backoffice(c.requester) and not private.is_backoffice(c.addressee) then
    insert into public.saved_contacts (owner, member, source)
    values (c.requester, c.addressee, 'disconnected'), (c.addressee, c.requester, 'disconnected')
    on conflict (owner, member) do update set removed_at = null where saved_contacts.removed_at is not null;
  end if;
  return jsonb_build_object('state', 'removed');
end $$;

-- The asker takes an ask back. Unlike connection_remove it never ends a connection:
--   {"state": "taken_back", "until"}                until: when they can ask that person again (null: now)
--   {"state": "they_said_yes", "connection_id"}     the other person got there first
--   {"state": "gone"}                               no ask of yours is waiting there
create or replace function public.connection_take_back(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record; until_ timestamptz;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select x.requester, x.addressee into c from public.connections x where x.id = p_connection and x.requester = uid;
  if not found then return jsonb_build_object('state', 'gone'); end if;
  perform private.pair_lock(c.requester, c.addressee);
  select x.id, x.status, x.addressee, x.created_at into c from public.connections x where x.id = p_connection and x.requester = uid for update;
  if c.id is null then return jsonb_build_object('state', 'gone'); end if;
  if c.status = 'accepted' then return jsonb_build_object('state', 'they_said_yes', 'connection_id', c.id); end if;
  if not private.ask_live(c.created_at) then
    perform private.ask_run_out(c.id);
    return jsonb_build_object('state', 'taken_back', 'until', null);
  end if;
  perform private.ask_open(c.id);
  delete from public.connections where id = c.id;
  return jsonb_build_object('state', 'taken_back', 'until', private.ask_wait_until(uid, c.addressee));
end $$;

-- ---------- 6. the reads ----------
-- the asks waiting, sent and received, but for one past its six weeks or one the reader pressed Not now on. On those sent:
-- ask_again_from, when they could ask again if they took it back
create or replace function public.my_requests() returns jsonb
language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid),
  pend as (
    select c.id as cid, case when c.requester = me.uid then 'sent' else 'received' end as dir,
           case when c.requester = me.uid then c.addressee else c.requester end as pid, c.source, c.created_at
    from public.connections c, me
    where c.status = 'pending' and private.ask_live(c.created_at)
      and (c.requester = me.uid or (c.addressee = me.uid and not private.ask_put_off(c.id)))),
  rows_ as (
    select x.dir, x.created_at, jsonb_build_object('connection_id', x.cid, 'id', p.id, 'handle', case when v.yes then p.handle end,
      'first_name', p.first_name, 'last_name', p.last_name, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
      'aka', case when v.yes then p.aka end, 'roles', case when v.yes then p.roles end, 'city', case when v.yes then p.city end, 'avatar_path', p.avatar_path,
      'business', case when v.yes then coalesce(wb.name, p.company) end, 'business_handle', case when v.yes then wb.handle end,
      'message', (select r.message from public.connection_requests r where r.connection_id = x.cid order by r.outcome is null desc, r.created_at desc limit 1),
      'source', x.source, 'sent_at', x.created_at)
      || case when x.dir = 'sent' then jsonb_build_object('ask_again_from', x.created_at + private.ask_wait()) else '{}'::jsonb end as j
    from pend x
    join public.profiles p on p.id = x.pid and p.deleting_at is null and not p.backoffice
    cross join lateral (select private.sees_in_full((select auth.uid()), p.id) as yes) v
    left join lateral (
      select b.name, b.handle from public.work_emails w join public.businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true)
  select case when (select uid from me) is null then null else jsonb_build_object(
    'received', coalesce((select jsonb_agg(j order by created_at desc) from rows_ where dir = 'received'), '[]'::jsonb),
    'sent', coalesce((select jsonb_agg(j order by created_at desc) from rows_ where dir = 'sent'), '[]'::jsonb),
    'requests', private.request_quota((select uid from me))) end;
$$;

-- a card in a few words: {"kind": "personal"} or {"kind": "work", "business": its name}
create or replace function private.card_words(p_face uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce((select jsonb_build_object('kind', 'work', 'business', coalesce(b.name, w.business_typed))
                   from public.work_emails w left join public.businesses b on b.id = w.business_id where w.id = p_face),
                  jsonb_build_object('kind', 'personal'));
$$;

-- an event by name, to a reader who may see it
create or replace function private.event_words(p_event uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', e.id, 'title', e.title) from public.events e where e.id = p_event and private.can_see_event(e.id);
$$;

-- The asks waiting for the reader, oldest first: [{"connection_id", "person", "source", "in_person", "card", "event",
-- "message", "sent_at"}]. With an id, that one, or [] once it is gone (taken back, answered, put off or run out).
-- person holds what the asker's profile shows the reader today; card is the reader's own, only when it was a scan
create or replace function public.asks_for_me(p_connection uuid default null) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when (select auth.uid()) is null then null else coalesce((
    select jsonb_agg(jsonb_build_object('connection_id', c.id,
        'person', jsonb_build_object('id', p.id, 'handle', case when v.yes then p.handle end, 'first_name', p.first_name, 'last_name', p.last_name,
          'aka', case when v.yes then p.aka end, 'roles', case when v.yes then p.roles end, 'city', case when v.yes then p.city end,
          'avatar_path', p.avatar_path),
        'source', c.source, 'in_person', coalesce(r.in_person, false),
        'card', case when c.source = 'scan' then private.card_words(c.face_id) end,
        'event', private.event_words(c.event_id), 'message', r.message, 'sent_at', c.created_at) order by c.created_at, c.id)
    from public.connections c
    join public.profiles p on p.id = c.requester and p.deleting_at is null and p.deleted_at is null and not p.backoffice
    cross join lateral (select private.sees_in_full((select auth.uid()), p.id) as yes) v
    left join lateral (select x.in_person, x.message from public.connection_requests x where x.connection_id = c.id and x.outcome is null
                       order by x.created_at desc limit 1) r on true
    where c.addressee = (select auth.uid()) and c.status = 'pending' and (p_connection is null or c.id = p_connection)
      and private.ask_live(c.created_at) and not private.ask_put_off(c.id)), '[]'::jsonb) end;
$$;

-- Where the signed-in reader stands with a card. in_person: this link was opened from the owner's own screen
--   {"state": "none", "in_person", "asked_you"}     Connect asks them (asked_you: they asked first, so it connects the two)
--   {"state": "asked", "in_person", "connection_id", "sent_at", "ask_again_from"}
--   {"state": "wait", "in_person": false, "until"}
--   {"state": "connected", "in_person", "connection_id", "since", "asked_at", "source", "you_asked", "card", "event",
--    "person": {"id", "handle", "first_name", "last_name", "aka", "email"}, "work_email": {"email", "business"} | null}
--   {"state": "own_card"} | {"state": "no_card"}
-- Null for someone not signed in, or with no profile
create or replace function public.card_state(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); k public.cards; owner_ uuid; sh uuid; here boolean; c record; held timestamptz;
begin
  if uid is null or not exists (select 1 from public.profiles p where p.id = uid) then return null; end if;
  k := private.resolve_card(p_token, p_face);
  if k.id is null or private.is_going(k.profile_id) or private.is_backoffice(k.profile_id) then return jsonb_build_object('state', 'no_card'); end if;
  owner_ := k.profile_id;
  if owner_ = uid then return jsonb_build_object('state', 'own_card'); end if;
  if p_tag ~ '^[a-z0-9]{8,16}$' then
    select s.id into sh from public.card_shares s join public.cards x on x.id = s.card_id where s.tag = p_tag and x.profile_id = owner_;
  end if;
  here := private.shown_on_screen(sh, owner_, case when k.kind = 'work' then k.work_email_id end);
  select x.* into c from public.connections x
  where least(x.requester, x.addressee) = least(uid, owner_) and greatest(x.requester, x.addressee) = greatest(uid, owner_);
  if c.id is not null and c.status = 'accepted' then
    return (select jsonb_build_object('state', 'connected', 'in_person', here, 'connection_id', c.id, 'since', c.accepted_at,
        'asked_at', c.created_at, 'source', c.source, 'you_asked', c.requester = uid,
        'card', case when c.source = 'scan' then private.card_words(c.face_id) end, 'event', private.event_words(c.event_id),
        'person', jsonb_build_object('id', p.id, 'handle', p.handle, 'first_name', p.first_name, 'last_name', p.last_name, 'aka', p.aka, 'email', u.email),
        'work_email', (select jsonb_build_object('email', w.email, 'business', coalesce(b.name, w.business_typed))
                       from public.work_emails w left join public.businesses b on b.id = w.business_id
                       where w.id = c.face_id and w.profile_id = owner_))
      from public.profiles p join auth.users u on u.id = p.id where p.id = owner_);
  end if;
  if c.id is not null and private.ask_live(c.created_at) then
    if c.requester = uid then
      return jsonb_build_object('state', 'asked', 'in_person', here, 'connection_id', c.id, 'sent_at', c.created_at,
        'ask_again_from', c.created_at + private.ask_wait());
    end if;
    return jsonb_build_object('state', 'none', 'in_person', here, 'asked_you', not private.ask_put_off(c.id));
  end if;
  if not here then held := private.ask_wait_until(uid, owner_); end if;
  if held is not null then return jsonb_build_object('state', 'wait', 'in_person', false, 'until', held); end if;
  return jsonb_build_object('state', 'none', 'in_person', here, 'asked_you', false);
end $$;

-- ---------- 7. the nightly job ----------
-- Ends the asks past their six weeks. An ask someone is answering at that moment is left for the next night
create or replace function private.asks_run_out() returns int
language plpgsql volatile security definer set search_path = '' as $$
declare r record; n int := 0;
begin
  for r in select c.id from public.connections c where c.status = 'pending' and not private.ask_live(c.created_at)
           order by c.created_at for update skip locked loop
    perform private.ask_run_out(r.id);
    n := n + 1;
  end loop;
  return n;
end $$;
select cron.schedule('asks-run-out', '13 15 * * *', 'select private.asks_run_out()');

-- ---------- 8. who may call what ----------
revoke all on function private.ask_wait(), private.ask_live(timestamptz), private.pair_lock(uuid, uuid), private.shown_on_screen(uuid, uuid, uuid),
  private.event_on_now(uuid, uuid), private.ask_open(uuid), private.ask_put_off(uuid), private.ask_run_out(uuid),
  private.ask_wait_until(uuid, uuid), private.met_by_scan(uuid, uuid, uuid), private.introduced_by_share(uuid, uuid, uuid),
  private.request_quota(uuid), private.connection_request_limit(), private.connection_request_log(), private.ask_accepted_event(),
  private.ask_accepted(), private.ask_not_now(uuid, uuid), private.card_words(uuid), private.event_words(uuid), private.asks_run_out()
  from public, anon, authenticated;
revoke all on function public.ask_by_card(text, uuid, uuid, text), public.card_state(text, uuid, uuid, text), public.asks_for_me(uuid),
  public.connection_take_back(uuid), public.connect_request(uuid, text, text), public.connection_accept(uuid),
  public.connection_decline(uuid), public.connection_remove(uuid), public.my_requests() from public, anon;
grant execute on function public.ask_by_card(text, uuid, uuid, text), public.card_state(text, uuid, uuid, text), public.asks_for_me(uuid),
  public.connection_take_back(uuid), public.connect_request(uuid, text, text), public.connection_accept(uuid),
  public.connection_decline(uuid), public.connection_remove(uuid), public.my_requests() to authenticated;

-- ---------- 9. the other reads, patched in place ----------
-- Each text below must be there once, or this stops. To the member who pressed Not now the ask is gone, in their contacts,
-- the directory, their lists, the introductions shown to them and the guest link's Connect; nobody else's answer changes.
-- The admin's numbers count a waiting ask as no connection, and an ask in person as no request.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)',
      'from connections c where uid in (c.requester, c.addressee) and c.status in (''accepted'', ''pending'')),',
      'from connections c where uid in (c.requester, c.addressee) and c.status in (''accepted'', ''pending'')
      and not (c.status = ''pending'' and c.addressee = uid and private.ask_put_off(c.id))),'],
    array['public.directory_table(text,jsonb,text,text,integer,integer)',
      'c.status = ''pending'' and c.requester = l.id and c.addressee = uid) as received',
      'c.status = ''pending'' and c.requester = l.id and c.addressee = uid and not private.ask_put_off(c.id)) as received'],
    array['private.list_pool(uuid)',
      'where b is null and c.status = ''pending'' and me.uid in (c.requester, c.addressee)',
      'where b is null and c.status = ''pending'' and me.uid in (c.requester, c.addressee) and not (c.addressee = me.uid and private.ask_put_off(c.id))'],
    array['public.intros_for_me()',
      '(c.addressee = (select auth.uid()) and c.requester = o.id)',
      '(c.addressee = (select auth.uid()) and c.requester = o.id and not private.ask_put_off(c.id))'],
    array['private.guest_connect_to(uuid,uuid)',
      '(c.addressee = (select auth.uid()) and c.requester = p.id)',
      '(c.addressee = (select auth.uid()) and c.requester = p.id and not private.ask_put_off(c.id))'],
    array['public.admin_stats(date,date,text)',
      'from public.connections c where c.via_share in (select id from shares s2 where s2.method = s.method)',
      'from public.connections c where c.status = ''accepted'' and c.via_share in (select id from shares s2 where s2.method = s.method)'],
    array['public.admin_stats(date,date,text)',
      'where s2.method = s.method and p.created_at > s2.created_at)',
      'where s2.method = s.method and c.status = ''accepted'' and p.created_at > s2.created_at)'],
    array['public.admin_request_flags()',
      'from public.connection_requests r where r.created_at > now() - interval ''8 days'')',
      'from public.connection_requests r where r.in_person is not true and r.created_at > now() - interval ''8 days'')'],
    array['public.admin_request_flags()',
      'select r.requester, r.outcome, row_number()',
      'select r.requester, case when exists (select 1 from private.connection_not_nows n where n.request_id = r.id) and r.outcome is null then ''declined''
        when r.outcome <> ''ran_out'' then r.outcome end as outcome, row_number()'],
    array['public.admin_request_flags()',
      'where r.outcome in (''accepted'', ''declined'') or (r.outcome is null and r.created_at < now() - interval ''7 days'')',
      'where r.in_person is not true and (r.outcome in (''accepted'', ''declined'', ''ran_out'') or (r.outcome is null
      and (r.created_at < now() - interval ''7 days'' or exists (select 1 from private.connection_not_nows n where n.request_id = r.id))))']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;

-- ---------- 10. link_health() asks by card, and is accepted ----------
-- Its own two members are connected by then, so a third asks. All of it is rolled back with the rest of its try
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
  was text := '    if cid is null then problems := problems || text ''scanning a card twice failed''; end if;';
  now_is text := '    if cid is null then problems := problems || text ''scanning a card twice failed''; end if;
    -- a scan of the code on its owner''s screen asks; the owner accepts, and the first link says it was a scan
    declare z uuid := gen_random_uuid(); zc uuid; ans jsonb;
    begin
      insert into auth.users (id, email, aud, role) values (z, ''zzhealthc'' || substr(replace(z::text, ''-'', ''''), 1, 8) || ''@invalid.test'', ''authenticated'', ''authenticated'');
      insert into profiles (id, handle, first_name) values (z, ''zzhealthc'' || substr(replace(z::text, ''-'', ''''), 1, 8), ''Asker'');
      perform set_config(''request.jwt.claims'', json_build_object(''sub'', a, ''role'', ''authenticated'')::text, true);
      perform record_share(pc, ''show'', ''zy'' || substr(md5(a::text), 1, 10));
      perform set_config(''request.jwt.claims'', json_build_object(''sub'', z, ''role'', ''authenticated'')::text, true);
      ans := ask_by_card(ha, pcode, null, ''zy'' || substr(md5(a::text), 1, 10)); zc := (ans ->> ''connection_id'')::uuid; n := n + 1;
      if ans ->> ''state'' is distinct from ''sent'' or not exists (select 1 from connections where id = zc and status = ''pending'' and requester = z and addressee = a) then problems := problems || text ''scanning a card did not ask''; end if;
      perform set_config(''request.jwt.claims'', json_build_object(''sub'', a, ''role'', ''authenticated'')::text, true);
      perform connection_accept(zc); n := n + 1;
      if not exists (select 1 from connections where id = zc and status = ''accepted'') then problems := problems || text ''accepting a scan did not connect''; end if;
      n := n + 1;
      if not exists (select 1 from first_links where connection_id = zc and requester = z and source = ''scan'' and via_share is not null) then problems := problems || text ''an accepted scan left no first link''; end if;
      perform set_config(''request.jwt.claims'', json_build_object(''sub'', b, ''role'', ''authenticated'')::text, true);
    end;
    n := n + 1; if not has_function_privilege(''authenticated'', ''public.ask_by_card(text,uuid,uuid,text)'', ''EXECUTE'') then problems := problems || text ''members cannot ask by scan''; end if;';
begin
  if position('scanning a card did not ask' in d) = 0 then
    if (length(d) - length(replace(d, was, ''))) / length(was) <> 1 then
      raise exception 'link_health: its second scan was not found once';
    end if;
    execute replace(d, was, now_is);
  end if;
end $patch$;
