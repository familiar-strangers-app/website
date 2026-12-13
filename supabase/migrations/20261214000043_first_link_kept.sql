-- The first link between two members, kept for good (review fixes, ticket 43; review report NP 4), 14 Dec 2026.
--
-- Before this, the only record of how two members linked was their connections row, written straight from the
-- browser: the sender could backdate it and tie it to any event, either side could re-date it or delete it, the
-- Accept button sent the phone's clock, and reconnecting wrote a new "first".
--
-- How it works now
--   * public.first_links: one row per pair of members (member_a < member_b), written once by the database the moment
--     the two first become connected, with the database's clock: who asked (requester), how (source), through what
--     (event_id, face_id, face_owner, via_share, as the connections row had them) and when (created_at). The
--     connections row it came from is noted (connection_id) but not tied to it: removing the connection leaves the
--     first link exactly as it was, and reconnecting writes nothing new. Nobody changes or deletes a row (a trigger
--     refuses it, whoever asks); members read the rows of their own pairs and write nothing. Nothing in the app shows
--     it yet. Its foreign keys are to profiles only, which are never deleted (a former member's row stays, 27), and
--     never cascade or blank; the "through" ids have no foreign key, so the thing they point at can go and the record
--     of it stays.
--   * Written by a trigger on connections (private.first_link_write) when a row becomes accepted, on insert or update,
--     so every door is covered without touching it: connect_by_card (scan and card links), connect_request, the
--     auto-accept trigger, the new functions below, and the old app's direct writes.
--   * Accepted connections that exist today get a first link from their earliest known time (accepted_at, or an
--     earlier accepted request for the pair), marked carried_over: those times were written by browsers and can't be
--     checked.
--   * Accepting, declining and removing go through functions, as requesting already does (connect_request):
--     connection_accept(p_connection), connection_decline(p_connection), connection_remove(p_connection). They do what
--     the app's direct writes did and nothing more; removing is still a plain removal of the connections row.
--   * The direct writes are narrowed now and taken away in the next batch, because the live app (main) still makes
--     them until the merge: insert {requester, addressee, source: 'app'}, update {status, accepted_at}, delete by id.
--     Members' INSERT and UPDATE on connections are now exactly those columns, DELETE stays, and
--     private.connections_member_door (a trigger, as the member) gives a direct write the database's clock and refuses
--     any source but 'app'. Functions and the service pass straight through.
--
-- Nothing members call changes its arguments or the shape of its answer. Safe to run twice.

-- ---------- 1. the record ----------
create table if not exists public.first_links (
  member_a uuid not null references public.profiles(id),   -- the pair, lower id first
  member_b uuid not null references public.profiles(id),
  requester uuid not null references public.profiles(id),  -- who asked (or scanned)
  source text not null,                                    -- how: app, scan, event, directory (as on connections)
  event_id uuid,                                           -- through what: no foreign keys, so the record outlives them
  face_id uuid,
  face_owner uuid references public.profiles(id),
  via_share uuid,
  connection_id uuid,                                      -- the connections row it was written from
  created_at timestamptz not null default now(),           -- when: the database's clock
  carried_over boolean not null default false,             -- written by this migration from a connection that existed
  constraint first_links_pkey primary key (member_a, member_b),
  constraint first_links_order check (member_a < member_b),
  constraint first_links_requester check (requester in (member_a, member_b))
);
create index if not exists first_links_member_b_idx on public.first_links (member_b);
create index if not exists first_links_requester_idx on public.first_links (requester);
create index if not exists first_links_face_owner_idx on public.first_links (face_owner) where face_owner is not null;
alter table public.first_links enable row level security;
revoke all on public.first_links from public, anon, authenticated;
drop policy if exists "see own first links" on public.first_links;
create policy "see own first links" on public.first_links for select to authenticated
  using ((select auth.uid()) in (member_a, member_b));
grant select (member_a, member_b, requester, source, event_id, face_id, face_owner, via_share, connection_id, created_at, carried_over)
  on public.first_links to authenticated;
comment on table public.first_links is 'The first time two members linked in the app: written once by the database, never changed or deleted.';

-- a former member's row stays, so their first links keep pointing at it
insert into private.former_member_rules (tbl, col, action, why) values
  ('public.first_links', 'member_a', 'keep', 'the first link between two members'),
  ('public.first_links', 'member_b', 'keep', 'the first link between two members'),
  ('public.first_links', 'requester', 'keep', 'the first link between two members'),
  ('public.first_links', 'face_owner', 'keep', 'the first link between two members')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- nobody changes or deletes one
create or replace function private.first_link_kept() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  raise exception 'a first link is never changed' using errcode = '42501';
end $$;
drop trigger if exists first_links_kept on public.first_links;
create trigger first_links_kept before update or delete on public.first_links
  for each row execute function private.first_link_kept();

-- ---------- 2. written by the database when two members first connect ----------
create or replace function private.first_link_write() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'accepted' and (tg_op = 'INSERT' or old.status is distinct from 'accepted') then
    insert into public.first_links (member_a, member_b, requester, source, event_id, face_id, face_owner, via_share, connection_id)
    values (least(new.requester, new.addressee), greatest(new.requester, new.addressee), new.requester, new.source,
            new.event_id, new.face_id, new.face_owner, new.via_share, new.id)
    on conflict (member_a, member_b) do nothing;
  end if;
  return null;
end $$;
drop trigger if exists first_link_write on public.connections;
create trigger first_link_write after insert or update of status on public.connections
  for each row execute function private.first_link_write();

-- connections that exist today: from the earliest known time, marked as carried over
insert into public.first_links (member_a, member_b, requester, source, event_id, face_id, face_owner, via_share, connection_id,
  created_at, carried_over)
select least(c.requester, c.addressee), greatest(c.requester, c.addressee), c.requester, c.source, c.event_id, c.face_id,
  c.face_owner, c.via_share, c.id,
  least(coalesce(c.accepted_at, c.created_at),
        (select min(q.outcome_at) from public.connection_requests q where q.outcome = 'accepted'
           and least(q.requester, q.addressee) = least(c.requester, c.addressee)
           and greatest(q.requester, q.addressee) = greatest(c.requester, c.addressee))),
  true
from public.connections c
where c.status = 'accepted'
on conflict (member_a, member_b) do nothing;

-- ---------- 3. the direct writes the live app still makes: narrowed, on the database's clock ----------
-- Table-wide grants (information_schema.role_table_grants, 13 Dec, staging): authenticated SELECT, INSERT, DELETE;
-- UPDATE only on (accepted_at, status); anon none. A table revoke takes the column grants with it.
revoke insert, update on public.connections from anon, authenticated;
grant insert (requester, addressee, source) on public.connections to authenticated;
grant update (status, accepted_at) on public.connections to authenticated;

-- Runs as whoever wrote: a member's own insert or update. Functions (security definer) and the service pass.
-- Named so it runs after aa_connection_request_limit, backoffice_refuse and connections_auto_accept.
create or replace function private.connections_member_door() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if tg_op = 'INSERT' then
    if new.source is distinct from 'app' then
      raise exception 'a request is made from the app' using errcode = '42501';
    end if;
    new.created_at := now();
    new.accepted_at := case when new.status = 'accepted' then now() end;   -- auto-accept
    new.event_id := null; new.face_id := null; new.face_owner := null; new.via_share := null;
  else
    new.accepted_at := case when old.status = 'accepted' then old.accepted_at when new.status = 'accepted' then now() end;
  end if;
  return new;
end $$;
drop trigger if exists connections_member_door on public.connections;
create trigger connections_member_door before insert or update on public.connections
  for each row execute function private.connections_member_door();

-- ---------- 4. accepting, declining and removing, through functions ----------
-- Accept a request sent to you. { state: 'connected', connection_id }; a request that's gone: P0002.
create or replace function public.connection_accept(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select x.id, x.status, x.requester, x.addressee into c from public.connections x
  where x.id = p_connection and uid in (x.requester, x.addressee) for update;
  if c.id is null or (c.status = 'pending' and c.addressee <> uid) then
    raise exception 'no such request' using errcode = 'P0002';
  end if;
  if c.status = 'pending' then
    update public.connections set status = 'accepted', accepted_at = now() where id = c.id;
  end if;
  return jsonb_build_object('state', 'connected', 'connection_id', c.id);
end $$;

-- Decline a request sent to you (no button yet). { state: 'declined' | 'none' }
create or replace function public.connection_decline(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); n int;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  delete from public.connections where id = p_connection and addressee = uid and status = 'pending';
  get diagnostics n = row_count;
  return jsonb_build_object('state', case when n > 0 then 'declined' else 'none' end);
end $$;

-- Remove a connection, or withdraw your own request: the connections row goes, the first link stays.
-- { state: 'removed' | 'none' }
create or replace function public.connection_remove(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); n int;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  delete from public.connections where id = p_connection and uid in (requester, addressee);
  get diagnostics n = row_count;
  return jsonb_build_object('state', case when n > 0 then 'removed' else 'none' end);
end $$;

-- ---------- 5. who can call what ----------
revoke all on function private.first_link_kept(), private.first_link_write(), private.connections_member_door(),
  public.connection_accept(uuid), public.connection_decline(uuid), public.connection_remove(uuid)
  from public, anon, authenticated;
grant execute on function public.connection_accept(uuid), public.connection_decline(uuid), public.connection_remove(uuid)
  to authenticated;
