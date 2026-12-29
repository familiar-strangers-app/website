-- Hiding someone in your own Contacts, and who ended a connection or a follow (new look, ticket 58 part 1).
--
--   * public.contact_records: a member's own record of one person, a member or someone they typed in, never both. It
--     holds when the owner hid them (hidden_at; null is not hidden). One row per owner and person. The owner reads their
--     own rows and nobody else reads any; the one writer is contact_hide(). Hidden stays until the owner brings the
--     person back, through a disconnect, a new connection or a save.
--   * contact_hide(p_member, p_offline, p_on): hides someone in the caller's contacts (connected, saved, or typed in by
--     them), or brings them back. Answers { hidden }. Bringing back works whoever the person is to the caller now.
--   * my_contacts_table() leaves hidden people out of its rows, counts and choices. With hidden: true in p_filters its
--     rows and choices are theirs alone; the counts stay those of everyone else. facets.hidden is how many the search finds. my_contact_dates() (the Birthdays view) leaves them
--     out. Nothing else reads who is hidden.
--   * private.connection_endings: one row each time an accepted connection ends, written by a trigger on the delete, so
--     every road is covered: the two people, who ended it, when, how, and how the connection had started.
--   * private.business_follow_endings: the same for a follow of a business. private.business_follow_ended() is the one
--     trigger on the delete of a follow: anything else that has to happen when a follow ends goes in it.
--     Rows in both are only added. No member and no business reads either.
--   * connection_remove() keeps its argument and its answer. When it ends a connection, each of the two is put in the
--     other's saved contacts (source 'disconnected'), or put back if they had taken them out. A request still waiting
--     saves nobody.
--
-- Safe to run twice.

-- ---------- 1. a member's own record of a person ----------
create table if not exists public.contact_records (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references public.profiles(id) on delete cascade,
  member uuid references public.profiles(id) on delete cascade,                -- one of these two, never both
  offline_id uuid references public.offline_contacts(id) on delete cascade,
  hidden_at timestamptz,                                                       -- when the owner hid them; null: not hidden
  created_at timestamptz not null default now(),
  constraint contact_records_one_person check (num_nonnulls(member, offline_id) = 1),
  constraint contact_records_not_self check (owner <> member),
  constraint contact_records_member_key unique (owner, member),
  constraint contact_records_offline_key unique (owner, offline_id)
);
create index if not exists contact_records_member_idx on public.contact_records (member) where member is not null;
create index if not exists contact_records_offline_idx on public.contact_records (offline_id) where offline_id is not null;
alter table public.contact_records enable row level security;
revoke all on public.contact_records from public, anon, authenticated;
drop policy if exists "see own contact records" on public.contact_records;
create policy "see own contact records" on public.contact_records for select to authenticated using (owner = (select auth.uid()));
grant select (id, owner, member, offline_id, hidden_at, created_at) on public.contact_records to authenticated;
comment on table public.contact_records is 'A member''s own record of one person: whether they hid them. Written only through contact_hide().';

create or replace function public.contact_hide(p_member uuid default null, p_offline uuid default null, p_on boolean default true)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null or not private.is_member() then raise exception 'not allowed' using errcode = '42501'; end if;
  if num_nonnulls(p_member, p_offline) <> 1 or p_on is null then
    raise exception 'one person' using errcode = '22023';
  end if;
  if not p_on then
    update public.contact_records set hidden_at = null
    where owner = uid and (member = p_member or offline_id = p_offline) and hidden_at is not null;
    return jsonb_build_object('hidden', false);
  end if;
  if not case when p_offline is not null
         then exists (select 1 from public.offline_contacts o where o.id = p_offline and o.owner = uid)
         else private.are_connected(uid, p_member)
              or exists (select 1 from public.saved_contacts s where s.owner = uid and s.member = p_member and s.removed_at is null) end then
    raise exception 'not in your contacts' using errcode = 'P0002';
  end if;
  if p_offline is not null then
    insert into public.contact_records as r (owner, offline_id, hidden_at) values (uid, p_offline, now())
    on conflict (owner, offline_id) do update set hidden_at = coalesce(r.hidden_at, excluded.hidden_at);
  else
    insert into public.contact_records as r (owner, member, hidden_at) values (uid, p_member, now())
    on conflict (owner, member) do update set hidden_at = coalesce(r.hidden_at, excluded.hidden_at);
  end if;
  return jsonb_build_object('hidden', true);
end $$;
revoke all on function public.contact_hide(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.contact_hide(uuid, uuid, boolean) to authenticated;

-- ---------- 2. who ended a connection, and who stopped following a business ----------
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
  how text not null check (how in ('removed', 'account_gone', 'other')),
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
  keep_when_account_goes constant boolean := true;   -- false: a deleted account's follows go without a row
begin
  if not exists (select 1 from public.profiles p where p.id = old.profile_id)
     or (private.is_going(old.profile_id) and not keep_when_account_goes) then return null; end if;
  v_how := case when private.is_going(old.profile_id) then 'account_gone'
                -- the follower did it, and the business is still there (a business that goes takes its follows with it)
                when uid = old.profile_id and exists (select 1 from public.businesses b where b.id = old.business_id) then 'removed'
                else 'other' end;
  insert into private.business_follow_endings (business_id, profile_id, ended_by, how, followed_at)
  values (old.business_id, old.profile_id, case when v_how = 'removed' then uid end, v_how, old.created_at);
  return null;
end $$;
drop trigger if exists business_follow_ended on public.business_follows;
create trigger business_follow_ended after delete on public.business_follows
  for each row execute function private.business_follow_ended();

revoke all on function private.ending_kept(), private.connection_ended(), private.business_follow_ended()
  from public, anon, authenticated;

-- a former member's row stays, so these keep pointing at it; their own records of people go with the account
insert into private.former_member_rules (tbl, col, action, why) values
  ('public.contact_records', 'owner', 'delete', 'whom they hid in their own contacts'),
  ('public.contact_records', 'member', 'keep', 'someone else''s own record of them'),
  ('private.connection_endings', 'member_a', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'member_b', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'ended_by', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'requester', 'keep', 'how a connection ended'),
  ('private.connection_endings', 'face_owner', 'keep', 'how a connection ended'),
  ('private.business_follow_endings', 'profile_id', 'keep', 'how a follow ended'),
  ('private.business_follow_endings', 'ended_by', 'keep', 'how a follow ended')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 3. after a disconnect, each stays in the other's contacts ----------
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

-- ---------- 4. Contacts ----------
CREATE OR REPLACE FUNCTION public.my_contacts_table(p_kind text DEFAULT 'all'::text, p_q text DEFAULT NULL::text, p_filters jsonb DEFAULT '{}'::jsonb, p_sort text DEFAULT 'name'::text, p_dir text DEFAULT 'asc'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := (select auth.uid());
  words text[];
  n int := least(greatest(coalesce(p_limit, 50), 1), 500);
  o int := greatest(coalesce(p_offset, 0), 0);
  f_city text := nullif(trim(p_filters ->> 'city'), '');
  f_list uuid := case when (p_filters ->> 'list') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'list')::uuid end;
  f_event uuid := case when (p_filters ->> 'event') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'event')::uuid end;
  f_role text := nullif(trim(p_filters ->> 'role'), '');
  f_attended uuid := case when (p_filters ->> 'attended') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'attended')::uuid end;
  f_hidden boolean := coalesce(p_filters ->> 'hidden', '') = 'true';   -- only the people the caller has hidden; otherwise none of them
  srt text := case when p_sort in ('name', 'kind', 'role', 'business', 'city', 'added') then p_sort else 'name' end;
  asc_ boolean := lower(coalesce(p_dir, 'asc')) <> 'desc';
  res jsonb;
begin
  if uid is null or not exists (select 1 from profiles where id = uid) then
    return jsonb_build_object('counts', jsonb_build_object('all', 0, 'connected', 0, 'on_app', 0, 'not_on_app', 0), 'total', 0, 'rows', '[]'::jsonb, 'facets', '{}'::jsonb);
  end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(p_q, ''))), '\s+') w where w <> '' limit 6);
  with
  conn as (
    select case when c.requester = uid then c.addressee else c.requester end as pid, c.status, c.requester = uid as sent,
           coalesce(c.accepted_at, c.created_at) as since
    from connections c where uid in (c.requester, c.addressee) and c.status in ('accepted', 'pending')),
  members as (
    select x.pid, bool_or(x.connected) as connected, bool_or(x.pending) as pending, bool_or(x.sent) as sent, min(x.since) as since
    from (select pid, status = 'accepted' as connected, status = 'pending' as pending, status = 'pending' and sent as sent, since from conn
          union all
          select s.member, false, false, false, s.created_at from saved_contacts s where s.owner = uid and s.removed_at is null) x
    group by x.pid),
  people as (
    select case when m.connected then 'connected' else 'on_app' end as kind, p.id,
      trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name,
      case when v.yes then p.handle end as handle, p.first_name, p.last_name, case when v.yes then p.aka end as aka,
      case when v.yes then p.roles end as roles, case when v.yes then p.city end as city, p.avatar_path,
      case when v.yes then coalesce(wb.name, p.company) end as business, case when v.yes then wb.handle end as business_handle,
      case when m.connected then u.email when v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false) then u.email end as email,
      not m.connected and not (v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false)) as email_hidden,
      case when m.connected then coalesce(nullif(pp.channels ->> 'whatsapp', ''), nullif(pp.channels ->> 'signal', '')) end as phone,
      case when m.connected then cn.how_met end as how_met,
      m.since as added,
      case when m.connected then null when m.pending and m.sent then 'sent' when m.pending then 'received' end as request,
      case when v.yes then private.role_terms(variadic array_prepend(p.roles, array(select w.title from work_emails w where w.profile_id = p.id)))
           else '{}'::text[] end as role_terms,
      false as gone
    from members m
    join profiles p on p.id = m.pid and p.deleting_at is null and not p.backoffice
    join auth.users u on u.id = p.id
    left join profile_private pp on pp.id = p.id
    left join contact_notes cn on cn.owner = uid and cn.contact = p.id
    cross join lateral (select private.sees_in_full(uid, p.id) as yes) v
    left join lateral (
      select b.name, b.handle from work_emails w join businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true
    union all
    select 'not_on_app', o.id, o.name, null, null, null, null, o.roles, null, null,
      o.company, null, o.email, false, null, null, o.created_at, null, private.role_terms(o.roles), false
    from offline_contacts o where o.owner = uid
    union all
    -- a contact who deleted their account (ticket 29): the name you knew them by and what you wrote, nothing of theirs
    select 'not_on_app', p.id, coalesce(fc.name, ''), null, null, null, null, null, null, null,
      null, null, null, false, null, cn.how_met, m.since, null, '{}'::text[], true
    from members m
    join profiles p on p.id = m.pid and p.deleted_at is not null
    left join former_contacts fc on fc.owner = uid and fc.member = p.id
    left join contact_notes cn on cn.owner = uid and cn.contact = p.id),
  -- Events whose guest list you can already see, built first so contacts' RSVPs are only read for these: events that
  -- have started and weren't cancelled, that you went to (going or checked in) or run. "Run" is decided by
  -- private.can_manage_event, asked only of events you host, co-host or belong to the business of.
  my_events as (
    select e.id, true as runs from events e
    where e.starts_at <= now() and not coalesce(e.cancelled, false)
      and (e.host_id = uid
           or e.id in (select eo.event_id from event_organizers eo where eo.profile_id = uid)
           or e.business_id in (select bm.business_id from business_members bm where bm.profile_id = uid))
      and private.can_manage_event(e.id)
    union all
    select e.id, false from rsvps mine join events e on e.id = mine.event_id and private.can_see_event(e.id)
    where mine.profile_id = uid and (mine.status = 'going' or mine.checked_in_at is not null)
      and e.starts_at <= now() and not coalesce(e.cancelled, false)),
  seen_events as (select id, bool_or(runs) as runs from my_events group by id),
  -- Who went to what, as far as you can already see it: they RSVPed going or were checked in, and their RSVP is public
  -- or you run the event (a host already sees every RSVP). Plus your own met_at records at events not cancelled.
  attended as (
    select r.profile_id as pid, r.event_id
    from seen_events se join rsvps r on r.event_id = se.id
    where r.profile_id in (select pid from members)
      and (r.status = 'going' or r.checked_in_at is not null)
      and (se.runs or r.visibility = 'public')
      -- a contact who deleted their account: their RSVPs are theirs, so only your own met_at below (ticket 29)
      and not exists (select 1 from profiles gp where gp.id = r.profile_id and gp.deleted_at is not null)
    union
    select coalesce(m.member_id, m.offline_id), m.event_id from met_at m join events e on e.id = m.event_id and private.can_see_event(e.id) and not coalesce(e.cancelled, false)
    where m.owner = uid and coalesce(m.member_id, m.offline_id) is not null),
  -- who the search finds, each with whether the caller has hidden them; the rows and the choices are of one side or the
  -- other; the counts are always of the people who aren't hidden
  found as (
    select x.*, exists (select 1 from contact_records cr where cr.owner = uid and cr.hidden_at is not null and (cr.member = x.id or cr.offline_id = x.id)) as hidden
    from people x
    where coalesce(array_length(words, 1), 0) = 0
       or (case when x.gone then
             concat_ws(' ', private.search_norm(x.name),
                            (select s.txt from private.search_text s where s.kind = 'note' and s.key = x.id and s.owner = uid))
           when x.kind <> 'not_on_app' then
             concat_ws(' ', case when private.sees_in_full(uid, x.id) then (select s.txt from private.search_text s where s.kind = 'profile' and s.key = x.id)
                                 else private.search_norm(x.first_name, x.last_name) end,
                            (select s.txt from private.search_text s where s.kind = 'note' and s.key = x.id and s.owner = uid))
           else (select s.txt from private.search_text s where s.kind = 'offline' and s.key = x.id and s.owner = uid) end) like all (words)),
  searched as (select * from found where hidden = f_hidden),
  filtered as (
    select * from found x
    where (f_city is null or lower(x.city) = lower(f_city))
      and (f_list is null or exists (select 1 from list_members gm join lists g on g.id = gm.list_id
                                      where gm.list_id = f_list and (gm.profile_id = x.id or gm.offline_id = x.id)
                                        and ((g.owner = uid and g.business_id is null)
                                             or (g.business_id is not null and private.is_business_staff(g.business_id)))))
      and (f_event is null or exists (select 1 from met_at m where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id)
                                      and (m.event_id = f_event or m.log_event_id = f_event)))
      and (f_role is null or exists (select 1 from unnest(x.role_terms) as rt(t) where lower(rt.t) = lower(f_role)))
      and (f_attended is null or exists (select 1 from attended a where a.pid = x.id and a.event_id = f_attended))),
  shown as (
    select * from filtered x where x.hidden = f_hidden and (p_kind not in ('connected', 'on_app', 'not_on_app') or x.kind = p_kind)),
  ranked as (
    select x.*, row_number() over (order by
      case when asc_ then case srt when 'kind' then case x.kind when 'connected' then '1' when 'on_app' then '2' else '3' end
        when 'role' then lower(x.roles) when 'business' then lower(x.business) when 'city' then lower(x.city) end end asc nulls last,
      case when not asc_ then case srt when 'kind' then case x.kind when 'connected' then '1' when 'on_app' then '2' else '3' end
        when 'role' then lower(x.roles) when 'business' then lower(x.business) when 'city' then lower(x.city) end end desc nulls last,
      case when srt = 'added' and asc_ then x.added end asc,
      case when srt = 'added' and not asc_ then x.added end desc,
      case when srt = 'name' and not asc_ then x.name end collate "und-x-icu" desc,
      x.name collate "und-x-icu", x.id) as rn
    from shown x),
  page as (select * from ranked where rn > o and rn <= o + n)
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'all', (select count(*) from filtered where not hidden),
      'connected', (select count(*) from filtered where not hidden and kind = 'connected'),
      'on_app', (select count(*) from filtered where not hidden and kind = 'on_app'),
      'not_on_app', (select count(*) from filtered where not hidden and kind = 'not_on_app')),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', x.kind, 'id', x.id, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'aka', x.aka, 'roles', x.roles, 'city', x.city, 'avatar_path', x.avatar_path,
        'business', x.business, 'business_handle', x.business_handle,
        'email', x.email, 'email_hidden', x.email_hidden, 'phone', x.phone, 'how_met', x.how_met, 'added', x.added, 'request', x.request,
        'no_longer_on_app', x.gone,
        'lists', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'business_id', g.business_id) order by g.name, g.id)
                   from list_members gm join lists g on g.id = gm.list_id
                   where (gm.profile_id = x.id or gm.offline_id = x.id)
                     and ((g.owner = uid and g.business_id is null)
                          or (g.business_id is not null and private.is_business_staff(g.business_id)))),
        'met', (select jsonb_agg(jsonb_build_object('kind', case when m.event_id is not null then 'event' else 'log' end,
                  'id', coalesce(m.event_id, m.log_event_id), 'title', coalesce(e.title, l.name), 'translations', e.translations,
                  'on', coalesce(e.starts_at::date, l.happened_on))
                  order by coalesce(e.starts_at, l.happened_on::timestamptz, m.created_at))
                from met_at m left join events e on e.id = m.event_id and private.can_see_event(e.id) left join my_log_events l on l.id = m.log_event_id and l.owner = uid
                where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id) and coalesce(m.event_id, l.id) is not null))
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'hidden', (select count(*) from found where hidden),
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'lists', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'business_id', g.business_id) order by g.name, g.id)
                          from lists g where (g.owner = uid and g.business_id is null)
                                           or (g.business_id is not null and private.is_business_staff(g.business_id))), '[]'::jsonb),
      'roles', coalesce((select jsonb_agg(r order by lower(r))
                         from (select min(rt.t) as r from searched x, unnest(x.role_terms) as rt(t) group by lower(rt.t) order by lower(min(rt.t)) limit 300) z), '[]'::jsonb),
      'attended', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations,
                              'starts_at', e.starts_at, 'timezone', e.timezone) order by e.starts_at desc, e.id)
                            from events e where e.id in (select a.event_id from attended a join searched x on x.id = a.pid)), '[]'::jsonb))
  ) into res;
  return res;
end $function$;

-- The Birthdays view
CREATE OR REPLACE FUNCTION public.my_contact_dates()
 RETURNS TABLE(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, birth_day smallint, birth_month smallint, connected_on date, first_met_on date, first_met_where text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with mine as (
    select case when c.requester = auth.uid() then c.addressee else c.requester end as other, c.accepted_at, c.created_at
    from connections c where c.status = 'accepted' and auth.uid() in (c.requester, c.addressee)
  ), met as (
    select distinct on (m.member_id) m.member_id, coalesce(e.starts_at::date, g.happened_on) as on_date, coalesce(e.title, g.name) as place
    from met_at m left join events e on e.id = m.event_id and private.can_see_event(e.id) left join my_log_events g on g.id = m.log_event_id
    where m.owner = auth.uid() and m.member_id is not null
    order by m.member_id, coalesce(e.starts_at::date, g.happened_on)
  )
  select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path,
         case when pp.birthday_shown then pp.birth_day end, case when pp.birthday_shown then pp.birth_month end,
         coalesce(mine.accepted_at, mine.created_at)::date, met.on_date, met.place
  from mine join profiles p on p.id = mine.other
  left join profile_private pp on pp.id = p.id
  left join met on met.member_id = p.id
  where not exists (select 1 from contact_records cr where cr.owner = auth.uid() and cr.member = p.id and cr.hidden_at is not null);
$function$;
