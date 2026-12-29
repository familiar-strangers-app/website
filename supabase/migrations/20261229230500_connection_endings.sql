-- Who ended a connection or a follow, and what a disconnect leaves behind (new look, ticket 58 part 1).
--
--   * private.connection_endings: one row each time an accepted connection ends, written by a trigger on the delete, so
--     every road is covered: the two people, who ended it, when, how, and how the connection had started.
--   * private.business_follow_endings: the same for a follow of a business, but not for the follows that go with a deleted
--     account: those leave no row. private.business_follow_ended() is the one trigger on the delete of a follow: anything
--     else that has to happen when a follow ends goes in it.
--     Rows in both are only added. No member and no business reads either.
--   * connection_remove() keeps its argument and its answer. When it ends a connection, each of the two is put in the
--     other's saved contacts (source 'disconnected'), or put back if they had taken them out. A request still waiting
--     saves nobody.
--
-- Safe to run twice.

-- ---------- 1. who ended a connection, and who stopped following a business ----------
create table if not exists private.connection_endings (
  id uuid primary key default gen_random_uuid(),
  member_a uuid not null references public.profiles(id),   -- the pair, lower id first
  member_b uuid not null references public.profiles(id),
  ended_by uuid references public.profiles(id),            -- null when it wasn't one of the two
  ended_at timestamptz not null default now(),             -- the database's clock
  how text not null check (how in ('removed', 'account_gone', 'other')),
  -- how it had started, as the connections row said. The "through" ids have no foreign key, so the record outlives them
  connection_id uuid not null,
  requester uuid not null references public.profiles(id),
  source text,
  event_id uuid,
  face_id uuid,
  face_owner uuid references public.profiles(id),
  via_share uuid,
  asked_at timestamptz,
  connected_at timestamptz,
  constraint connection_endings_order check (member_a < member_b),
  constraint connection_endings_by check (ended_by in (member_a, member_b))
);
create index if not exists connection_endings_pair_idx on private.connection_endings (member_a, member_b);
create index if not exists connection_endings_member_b_idx on private.connection_endings (member_b);
create index if not exists connection_endings_ended_by_idx on private.connection_endings (ended_by) where ended_by is not null;
create index if not exists connection_endings_requester_idx on private.connection_endings (requester);
create index if not exists connection_endings_face_owner_idx on private.connection_endings (face_owner) where face_owner is not null;
revoke all on private.connection_endings from public, anon, authenticated;
comment on table private.connection_endings is 'Each time an accepted connection ended: who, when, how, and how it had started. For the people who run the app. Rows are only added.';

create table if not exists private.business_follow_endings (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,                               -- no foreign key: the record outlives the business
  profile_id uuid not null references public.profiles(id),
  ended_by uuid references public.profiles(id),            -- null when it wasn't the follower
  ended_at timestamptz not null default now(),
  how text not null check (how in ('removed', 'other')),
  followed_at timestamptz,
  constraint business_follow_endings_by check (ended_by = profile_id)
);
create index if not exists business_follow_endings_business_idx on private.business_follow_endings (business_id);
create index if not exists business_follow_endings_profile_idx on private.business_follow_endings (profile_id);
create index if not exists business_follow_endings_ended_by_idx on private.business_follow_endings (ended_by) where ended_by is not null;
revoke all on private.business_follow_endings from public, anon, authenticated;
comment on table private.business_follow_endings is 'Each time a follow of a business ended: who, when and how. For the people who run the app. Rows are only added.';

-- nobody changes or deletes one
create or replace function private.ending_kept() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  raise exception 'a record of an ending is never changed' using errcode = '42501';
end $$;
drop trigger if exists connection_endings_kept on private.connection_endings;
create trigger connection_endings_kept before update or delete on private.connection_endings
  for each row execute function private.ending_kept();
drop trigger if exists business_follow_endings_kept on private.business_follow_endings;
create trigger business_follow_endings_kept before update or delete on private.business_follow_endings
  for each row execute function private.ending_kept();

-- 'removed': one of the two did it. 'account_gone': an account was being deleted, or had been. 'other': anything else.
-- A profile row that is itself being taken out of the database leaves nobody to point at, so nothing is written.
create or replace function private.connection_ended() returns trigger
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); v_how text;
begin
  if old.status is distinct from 'accepted'
     or (select count(*) from public.profiles p where p.id in (old.requester, old.addressee)) < 2 then return null; end if;
  v_how := case when uid in (old.requester, old.addressee) and not private.is_going(uid) then 'removed'
                when private.is_going(old.requester) or private.is_going(old.addressee) then 'account_gone'
                else 'other' end;
  insert into private.connection_endings (member_a, member_b, ended_by, how, connection_id, requester, source, event_id, face_id,
    face_owner, via_share, asked_at, connected_at)
  values (least(old.requester, old.addressee), greatest(old.requester, old.addressee), case when v_how = 'removed' then uid end,
    v_how, old.id, old.requester, old.source, old.event_id, old.face_id, old.face_owner, old.via_share, old.created_at, old.accepted_at);
  return null;
end $$;
drop trigger if exists connection_ended on public.connections;
create trigger connection_ended after delete on public.connections
  for each row execute function private.connection_ended();

-- The one trigger on the delete of a follow
create or replace function private.business_follow_ended() returns trigger
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); v_how text;
begin
  -- the follows of an account being deleted, or already gone, go without a record (Tim, 29 Dec)
  if private.is_going(old.profile_id) then return null; end if;
  -- 'removed': the follower did it, and the business is still there (a business that goes takes its follows with it)
  v_how := case when uid = old.profile_id and exists (select 1 from public.businesses b where b.id = old.business_id)
                then 'removed' else 'other' end;
  insert into private.business_follow_endings (business_id, profile_id, ended_by, how, followed_at)
  values (old.business_id, old.profile_id, case when v_how = 'removed' then uid end, v_how, old.created_at);
  return null;
end $$;
drop trigger if exists business_follow_ended on public.business_follows;
create trigger business_follow_ended after delete on public.business_follows
  for each row execute function private.business_follow_ended();

revoke all on function private.ending_kept(), private.connection_ended(), private.business_follow_ended()
  from public, anon, authenticated;

-- a former member's row stays, so these keep pointing at it
insert into private.former_member_rules (tbl, col, action, why) values
  ('private.connection_endings', 'member_a', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'member_b', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'ended_by', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'requester', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'face_owner', 'keep', 'how a connection ended'),
  ('private.business_follow_endings', 'profile_id', 'keep', 'how a follow ended'),
  ('private.business_follow_endings', 'ended_by', 'keep', 'how a follow ended')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 2. after a disconnect, each stays in the other's contacts ----------
-- One statement, so no save is refused in between
alter table public.saved_contacts
  drop constraint if exists saved_contacts_source_check,
  add constraint saved_contacts_source_check
    check (source in ('member_page', 'search', 'card', 'event', 'contacts', 'follow', 'directory', 'disconnected'));

create or replace function public.connection_remove(p_connection uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); c record;
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  delete from public.connections where id = p_connection and uid in (requester, addressee)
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
revoke all on function public.connection_remove(uuid) from public, anon, authenticated;
grant execute on function public.connection_remove(uuid) to authenticated;
