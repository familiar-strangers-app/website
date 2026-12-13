-- Your contacts after someone deletes (ticket 29; Tim's rule of 11 and 12 Dec, adr/0002). Builds on
-- 20261212222308_former_member.sql (ticket 27) and 20261212222409_deletion_works.sql (ticket 28).
--
-- When a member deletes their account, everyone who had them as a contact keeps what they wrote themselves (their
-- notes, how they met, their tags, where they met, the groups they put them in) and the name they knew them by.
-- Everything that came from the deleted member's profile is already gone (ticket 27 empties the profile, deletes the
-- sign-in and their private details, and anonymises their work emails). The contact is marked "no longer on the app".
-- The deleting member is offered no choice; the delete screen says so (ticket 28).
--
-- Per kind of contact, what is kept and where the name comes from:
--   * Connected (card, scan, request, event, directory) or saved: the app never held a name of its own for a member
--     contact, only their profile's. So the profile's name (first and last) is copied, at deletion, into
--     public.former_contacts, one row per person who had them, and that is the name shown from then on. The
--     connection or saved row, contact_notes (how you met, the old note box), contact_tags, met_at, your groups and
--     your notes (conversations, conversation_links) are yours and were already kept by ticket 27's rules.
--   * Typed in before they joined (offline_contacts): never linked to the member, so deleting changes nothing in it.
--     It is exactly what was typed. Nothing stores what was typed apart from the row itself, and no row is matched
--     to a member who joins later (not built).
--   * Someone you met at an event (met_at), noted, tagged or put in one of your groups without being a contact: the
--     name is kept the same way, so those records still read with a name in your groups.
--   * A business's contact (business_contacts, business_notes, its groups): the same, with the row's business_id set
--     instead of owner. The business's notes and its record of how it got them stay (ticket 27's rules).
-- Who gets a kept name: every member (not themselves a former member) who has one of those records of the person,
-- and every business that has them as a live business contact, has notes on them or has them in one of its groups.
-- Nothing else: someone who only RSVPed to the same event, or only followed them, gets no copy.
--
-- What a former contact is, in the app:
--   * my_contacts_table: they stay in your People list, search (by the kept name and your own notes), filters and the
--     web, as kind 'not_on_app' with no_longer_on_app = true, the kept name and your "how we met"; no handle,
--     picture, role, city, business, email or phone. Groups and "met at" as before.
--   * business_contacts_table: the same for a business's list, with the link 'no_longer_on_app' in place of
--     'not_on_app', never invitable and never added to a group.
--   * They can't be messaged, invited or opened as a profile: their profile can't be read (ticket 27), invites and
--     board invites answer 'unavailable', saving, connecting and group adds refuse a former member already, and now
--     an introduction naming one is refused too (introduction_not_former).
--
-- Left as they are (ticket 28 handed them here): private.search_text 'note' rows keyed to the former member (your own
-- "how we met" and note, your words) and conversation_links.target (your own notes): both are yours and stay.
-- Text is never searched or rewritten (Tim, 12 Dec): a note of yours that names them stays word for word.
--
-- Safe to run twice.

-- ---------- 1. the name you knew them by ----------
create table if not exists public.former_contacts (
  id uuid primary key default gen_random_uuid(),
  owner uuid references public.profiles(id) on delete cascade,          -- your contact, or
  business_id uuid references public.businesses(id) on delete cascade,  -- a business's contact
  member uuid not null references public.profiles(id),                  -- the former member
  name text not null check (length(name) between 1 and 200),
  kept_at timestamptz not null default now(),
  check (num_nonnulls(owner, business_id) = 1),
  check (owner is distinct from member)
);
create unique index if not exists former_contacts_owner_member on public.former_contacts (owner, member);
create unique index if not exists former_contacts_business_member on public.former_contacts (business_id, member);
create index if not exists former_contacts_member_idx on public.former_contacts (member);
comment on table public.former_contacts is 'A contact who deleted their account: the name their contact (owner) or a business knew them by, copied when they deleted. Read only; written by private.keep_contact_names.';
alter table public.former_contacts enable row level security;
revoke all on public.former_contacts from public, anon, authenticated;
drop policy if exists "read your kept names" on public.former_contacts;
create policy "read your kept names" on public.former_contacts for select to authenticated
  using (owner = (select auth.uid()) or (business_id is not null and private.is_business_staff(business_id)));
grant select (id, owner, business_id, member, name, kept_at) on public.former_contacts to authenticated;

-- every foreign key to profiles has its rule (ticket 27's standing test checks it)
insert into private.former_member_rules (tbl, col, action, why) values
  ('public.former_contacts', 'owner', 'delete', 'names they kept for their own contacts who deleted before them'),
  ('public.former_contacts', 'member', 'keep', 'the name someone else knew them by (ticket 29)')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 2. kept when they delete ----------
create or replace function private.keep_contact_names(p_uid uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_name text;
begin
  select nullif(trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), '') into v_name
  from public.profiles p where p.id = p_uid;
  if v_name is null then return; end if;
  v_name := left(v_name, 200);
  insert into public.former_contacts (owner, member, name)
  select o.owner, p_uid, v_name from (
    select case when c.requester = p_uid then c.addressee else c.requester end as owner
    from public.connections c where c.status = 'accepted' and p_uid in (c.requester, c.addressee)
    union select s.owner from public.saved_contacts s where s.member = p_uid and s.removed_at is null
    union select n.owner from public.contact_notes n where n.contact = p_uid
    union select t.owner from public.contact_tags t where t.contact = p_uid
    union select m.owner from public.met_at m where m.member_id = p_uid
    union select g.owner from public.group_members gm join public.groups g on g.id = gm.group_id
          where gm.profile_id = p_uid and g.business_id is null and g.owner is not null
    union select l.owner from public.conversation_links l where l.kind = 'member' and l.target = p_uid) o
  join public.profiles op on op.id = o.owner and op.deleted_at is null
  where o.owner <> p_uid
  on conflict (owner, member) do nothing;
  insert into public.former_contacts (business_id, member, name)
  select b.business_id, p_uid, v_name from (
    select c.business_id from public.business_contacts c where c.member_id = p_uid and c.removed_at is null
    union select n.business_id from public.business_notes n where n.member_id = p_uid
    union select g.business_id from public.group_members gm join public.groups g on g.id = gm.group_id
          where gm.profile_id = p_uid and g.business_id is not null) b
  on conflict (business_id, member) do nothing;
end $$;
revoke all on function private.keep_contact_names(uuid) from public, anon, authenticated;

-- make_former_member calls it at the line ticket 27 left for it, before anything of theirs is emptied. Patched in place,
-- as ticket 28 patched it: the comment line "-- ticket 29: other members' contacts of this person ..." must occur
-- once, or this stops.
do $patch$
declare d text := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
  anchor text := '-- ticket 29: other members'' contacts of this person ("no longer on the app") go here';
begin
  if position('private.keep_contact_names' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'make_former_member: the ticket 29 line was not found once'; end if;
    d := replace(d, anchor, anchor || '
  perform private.keep_contact_names(p_uid);');
    execute d;
  end if;
end $patch$;

-- ---------- 3. nobody introduces a former member ----------
create or replace function private.introduction_not_former() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.profiles p where p.id in (new.introducer, new.person_a, new.person_b) and p.deleted_at is not null) then
    raise exception 'no longer on the app' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.introduction_not_former() from public, anon, authenticated;
drop trigger if exists introduction_not_former on public.introductions;
create trigger introduction_not_former before insert on public.introductions
  for each row execute function private.introduction_not_former();

-- ---------- 4. your People list (as in 20261208194035_people_filters_last_invited.sql, plus former contacts) ----------
create or replace function public.my_contacts_table(p_kind text default 'all', p_q text default null, p_filters jsonb default '{}'::jsonb,
  p_sort text default 'name', p_dir text default 'asc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  uid uuid := (select auth.uid());
  words text[];
  n int := least(greatest(coalesce(p_limit, 50), 1), 500);
  o int := greatest(coalesce(p_offset, 0), 0);
  f_city text := nullif(trim(p_filters ->> 'city'), '');
  f_group uuid := case when (p_filters ->> 'group') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'group')::uuid end;
  f_event uuid := case when (p_filters ->> 'event') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'event')::uuid end;
  f_role text := nullif(trim(p_filters ->> 'role'), '');
  f_attended uuid := case when (p_filters ->> 'attended') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'attended')::uuid end;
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
      p.handle, p.first_name, p.last_name, p.aka, p.roles, p.city, p.avatar_path,
      coalesce(wb.name, p.company) as business, wb.handle as business_handle,
      case when m.connected then u.email when coalesce((pp.card_shows ->> 'email')::boolean, false) then u.email end as email,
      not m.connected and not coalesce((pp.card_shows ->> 'email')::boolean, false) as email_hidden,
      case when m.connected then coalesce(nullif(pp.channels ->> 'whatsapp', ''), nullif(pp.channels ->> 'signal', '')) end as phone,
      case when m.connected then cn.how_met end as how_met,
      m.since as added,
      case when m.connected then null when m.pending and m.sent then 'sent' when m.pending then 'received' end as request,
      private.role_terms(variadic array_prepend(p.roles, array(select w.title from work_emails w where w.profile_id = p.id))) as role_terms,
      false as gone
    from members m
    join profiles p on p.id = m.pid and p.deleting_at is null and not p.backoffice
    join auth.users u on u.id = p.id
    left join profile_private pp on pp.id = p.id
    left join contact_notes cn on cn.owner = uid and cn.contact = p.id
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
    select e.id, false from rsvps mine join events e on e.id = mine.event_id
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
    select coalesce(m.member_id, m.offline_id), m.event_id from met_at m join events e on e.id = m.event_id and not coalesce(e.cancelled, false)
    where m.owner = uid and coalesce(m.member_id, m.offline_id) is not null),
  searched as (
    select * from people x
    where coalesce(array_length(words, 1), 0) = 0
       or (case when x.gone then
             concat_ws(' ', private.search_norm(x.name),
                            (select s.txt from private.search_text s where s.kind = 'note' and s.key = x.id and s.owner = uid))
           when x.kind <> 'not_on_app' then
             concat_ws(' ', (select s.txt from private.search_text s where s.kind = 'profile' and s.key = x.id),
                            (select s.txt from private.search_text s where s.kind = 'note' and s.key = x.id and s.owner = uid))
           else (select s.txt from private.search_text s where s.kind = 'offline' and s.key = x.id and s.owner = uid) end) like all (words)),
  filtered as (
    select * from searched x
    where (f_city is null or lower(x.city) = lower(f_city))
      and (f_group is null or exists (select 1 from group_members gm join groups g on g.id = gm.group_id
                                      where gm.group_id = f_group and (gm.profile_id = x.id or gm.offline_id = x.id)
                                        and ((g.owner = uid and g.business_id is null)
                                             or (g.business_id is not null and private.is_business_staff(g.business_id)))))
      and (f_event is null or exists (select 1 from met_at m where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id)
                                      and (m.event_id = f_event or m.log_event_id = f_event)))
      and (f_role is null or exists (select 1 from unnest(x.role_terms) as rt(t) where lower(rt.t) = lower(f_role)))
      and (f_attended is null or exists (select 1 from attended a where a.pid = x.id and a.event_id = f_attended))),
  shown as (
    select * from filtered x where p_kind not in ('connected', 'on_app', 'not_on_app') or x.kind = p_kind),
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
      'all', (select count(*) from filtered),
      'connected', (select count(*) from filtered where kind = 'connected'),
      'on_app', (select count(*) from filtered where kind = 'on_app'),
      'not_on_app', (select count(*) from filtered where kind = 'not_on_app')),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', x.kind, 'id', x.id, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'aka', x.aka, 'roles', x.roles, 'city', x.city, 'avatar_path', x.avatar_path,
        'business', x.business, 'business_handle', x.business_handle,
        'email', x.email, 'email_hidden', x.email_hidden, 'phone', x.phone, 'how_met', x.how_met, 'added', x.added, 'request', x.request,
        'no_longer_on_app', x.gone,
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'business_id', g.business_id) order by g.name, g.id)
                   from group_members gm join groups g on g.id = gm.group_id
                   where (gm.profile_id = x.id or gm.offline_id = x.id)
                     and ((g.owner = uid and g.business_id is null)
                          or (g.business_id is not null and private.is_business_staff(g.business_id)))),
        'met', (select jsonb_agg(jsonb_build_object('kind', case when m.event_id is not null then 'event' else 'log' end,
                  'id', coalesce(m.event_id, m.log_event_id), 'title', coalesce(e.title, l.name), 'translations', e.translations,
                  'on', coalesce(e.starts_at::date, l.happened_on))
                  order by coalesce(e.starts_at, l.happened_on::timestamptz, m.created_at))
                from met_at m left join events e on e.id = m.event_id left join my_log_events l on l.id = m.log_event_id and l.owner = uid
                where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id) and coalesce(e.id, l.id) is not null))
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'business_id', g.business_id) order by g.name, g.id)
                          from groups g where (g.owner = uid and g.business_id is null)
                                           or (g.business_id is not null and private.is_business_staff(g.business_id))), '[]'::jsonb),
      'roles', coalesce((select jsonb_agg(r order by lower(r))
                         from (select min(rt.t) as r from searched x, unnest(x.role_terms) as rt(t) group by lower(rt.t) order by lower(min(rt.t)) limit 300) z), '[]'::jsonb),
      'attended', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations,
                              'starts_at', e.starts_at, 'timezone', e.timezone) order by e.starts_at desc, e.id)
                            from events e where e.id in (select a.event_id from attended a join searched x on x.id = a.pid)), '[]'::jsonb))
  ) into res;
  return res;
end $$;
revoke all on function public.my_contacts_table(text, text, jsonb, text, text, int, int) from public, anon;
grant execute on function public.my_contacts_table(text, text, jsonb, text, text, int, int) to authenticated;

-- ---------- 5. a business's contacts (as in 20261209153442_directory_no_spam.sql, plus former contacts) ----------
create or replace function public.business_contacts_table(p_business uuid, p_q text default null, p_filters jsonb default '{}'::jsonb,
  p_sort text default 'name', p_dir text default 'asc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare
  uid uuid := (select auth.uid());
  words text[];
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 500);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  f_link text := case when coalesce(p_filters, '{}'::jsonb) ->> 'link' in ('follower', 'guest', 'added', 'not_on_app') then p_filters ->> 'link' end;
  f_city text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'city'), '');
  f_group uuid := case when (coalesce(p_filters, '{}'::jsonb) ->> 'group') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'group')::uuid end;
  f_role text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'role'), '');
  f_stopped boolean := case when jsonb_typeof(coalesce(p_filters, '{}'::jsonb) -> 'stopped') = 'boolean' then (p_filters ->> 'stopped')::boolean end;
  srt text := case when p_sort in ('name', 'city', 'role', 'since', 'notes') then p_sort else 'name' end;
  asc_ boolean := lower(coalesce(p_dir, 'asc')) <> 'desc';
  res jsonb;
begin
  if uid is null or p_business is null or not private.is_business_staff(p_business) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(p_q, ''))), '\s+') w where w <> '' limit 6);
  with
  l as (select * from private.business_contact_links(p_business)),
  per as (
    select l.person,
      (array_agg(l.member_id) filter (where l.member_id is not null))[1] as member_id,
      (array_agg(l.contact_id) filter (where l.contact_id is not null))[1] as contact_id,
      (array_agg(l.offline_id) filter (where l.offline_id is not null))[1] as offline_id,
      bool_or(l.link = 'follower') as follower,
      min(l.since) filter (where l.link = 'follower') as follow_since,
      bool_or(l.link = 'guest') as guest,
      count(distinct l.event_id) as guest_events,
      bool_or(l.link = 'added') as added,
      min(l.since) as since
    from l where l.person <> uid   -- a business's contacts are other people: never the caller
    group by l.person),
  people as (
    select x.person as id, 'member'::text as kind, p.handle, p.first_name, p.last_name,
      trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, p.aka, p.roles, p.city, p.avatar_path,
      coalesce(wb.name, p.company) as business, wb.handle as business_handle,
      case when coalesce((pp.card_shows ->> 'email')::boolean, false) then au.email::text end as email,
      not coalesce((pp.card_shows ->> 'email')::boolean, false) as email_hidden,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business) as has_left,
      not exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business)
        and (x.follower or coalesce(pp.business_groups, true)) as can_add,
      private.biz_stopped(p.id, p_business) as stopped,
      private.role_terms(variadic array_prepend(p.roles, array(select w.title from public.work_emails w where w.profile_id = p.id))) as role_terms,
      (select s.txt from private.search_text s where s.kind = 'profile' and s.key = p.id) as txt,
      false as gone
    from per x
    join public.profiles p on p.id = x.member_id and p.deleting_at is null and not p.backoffice
    join auth.users au on au.id = p.id
    left join public.profile_private pp on pp.id = p.id
    left join lateral (
      select b.name, b.handle from public.work_emails w join public.businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true
    union all
    -- name and email from a stored row only while it's live (email only on a row a teammate added or imported);
    -- otherwise the name from the guest invite's contact and no email
    select x.person, 'not_on_app', null, null, null, v.nm, null, null, null, null, null, null,
      v.em, v.em is null,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      false, false,
      private.guest_stopped(coalesce(c.email, oc.email), p_business),
      '{}'::text[], private.search_norm(v.nm, v.em), false
    from per x
    left join public.business_contacts c on c.id = x.contact_id
    left join public.offline_contacts oc on oc.id = x.offline_id
    cross join lateral (select case when c.id is not null and c.removed_at is null then c.name else oc.name end as nm,
                               case when c.removed_at is null and c.how in ('group', 'import') then c.email end as em) v
    where x.member_id is null and nullif(trim(v.nm), '') is not null
    union all
    -- someone on its list who deleted their account (ticket 29): the name the business knew them by, nothing of theirs
    select x.person, 'not_on_app', null, null, null, fc.name, null, null, null, null, null, null,
      null, false,
      -- their RSVPs to its events are theirs (counted on the event without a name, ticket 27): not shown here
      x.follower, x.follow_since, false, 0::bigint, x.added, x.contact_id, x.offline_id, x.since,
      false, false, false, '{}'::text[], private.search_norm(fc.name), true
    from per x
    join public.profiles p on p.id = x.member_id and p.deleted_at is not null
    join public.former_contacts fc on fc.business_id = p_business and fc.member = p.id),
  searched as (
    select * from people x
    where coalesce(array_length(words, 1), 0) = 0 or coalesce(x.txt, '') like all (words)),
  filtered as (
    select * from searched x
    where (f_city is null or lower(x.city) = lower(f_city))
      and (f_role is null or exists (select 1 from unnest(x.role_terms) as rt(t) where lower(rt.t) = lower(f_role)))
      and (f_group is null or exists (select 1 from public.group_members gm join public.groups g on g.id = gm.group_id
                                      where gm.group_id = f_group and g.business_id = p_business and gm.profile_id = x.id))),
  shown as (
    select x.*,
      (select count(*) from public.business_notes bn
       where bn.business_id = p_business
         and (bn.member_id = x.id or bn.contact_id = x.id
              or (x.kind = 'not_on_app' and x.contact_id is not null
                  and bn.contact_id in (select private.business_contact_same(p_business, x.contact_id))))) as notes
    from filtered x
    where (f_link is null
       or (f_link = 'follower' and x.follower) or (f_link = 'guest' and x.guest)
       or (f_link = 'added' and x.added) or (f_link = 'not_on_app' and x.kind = 'not_on_app'))
      and (f_stopped is null or x.stopped = f_stopped)),
  ranked as (
    select x.*, row_number() over (order by
      case when asc_ then case srt when 'city' then lower(x.city) when 'role' then lower(x.roles) end end asc nulls last,
      case when not asc_ then case srt when 'city' then lower(x.city) when 'role' then lower(x.roles) end end desc nulls last,
      case when srt = 'since' and asc_ then x.since end asc,
      case when srt = 'since' and not asc_ then x.since end desc,
      case when srt = 'notes' and asc_ then x.notes end asc,
      case when srt = 'notes' and not asc_ then x.notes end desc,
      case when srt = 'name' and not asc_ then x.name end collate "und-x-icu" desc,
      x.name collate "und-x-icu", x.id) as rn
    from shown x),
  page as (select * from ranked where rn > v_off and rn <= v_off + v_lim)
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'all', (select count(*) from filtered),
      'follower', (select count(*) from filtered where follower),
      'guest', (select count(*) from filtered where guest),
      'added', (select count(*) from filtered where added),
      'not_on_app', (select count(*) from filtered where kind = 'not_on_app'),
      'stopped', (select count(*) from filtered where stopped)),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'kind', x.kind, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'aka', x.aka, 'roles', x.roles, 'city', x.city, 'avatar_path', x.avatar_path,
        'business', x.business, 'business_handle', x.business_handle,
        'email', x.email, 'email_hidden', x.email_hidden, 'since', x.since,
        'links', (select coalesce(jsonb_agg(z.v order by z.k), '[]'::jsonb) from (values
            (1, case when x.follower then jsonb_build_object('type', 'follower', 'since', x.follow_since) end),
            (2, case when x.guest then jsonb_build_object('type', 'guest', 'events', x.guest_events,
                  'last_event', (select jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations,
                                                           'starts_at', e.starts_at, 'timezone', e.timezone)
                                 from l join public.events e on e.id = l.event_id
                                 where l.person = x.id and l.link = 'guest' order by e.starts_at desc, e.id limit 1)) end),
            (3, case when x.added then (
                  select jsonb_build_object('type', 'added', 'by_id', c.added_by,
                    'by_name', nullif(trim(coalesce(ap.first_name, '') || ' ' || coalesce(ap.last_name, '')), ''),
                    'at', c.added_at, 'how', c.how,
                    'via_group', case when g.id is not null then jsonb_build_object('id', g.id, 'name', g.name) end,
                    'import', case when bi.id is not null then jsonb_build_object('id', bi.id, 'file_name', bi.file_name) end)
                  from public.business_contacts c
                  left join public.profiles ap on ap.id = c.added_by and ap.deleting_at is null
                  left join public.groups g on g.id = c.via_group
                  left join public.business_imports bi on bi.id = c.import_id
                  where c.id = x.contact_id) end),
            (4, case when x.kind = 'not_on_app' and not x.gone then jsonb_build_object('type', 'not_on_app') end),
            (5, case when x.gone then jsonb_build_object('type', 'no_longer_on_app') end)) z(k, v)
          where z.v is not null),
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name, g.id)
                   from public.group_members gm join public.groups g on g.id = gm.group_id
                   where gm.profile_id = x.id and g.business_id = p_business),
        'notes', x.notes, 'left', x.has_left, 'can_add', x.can_add, 'stopped', x.stopped, 'no_longer_on_app', x.gone,
        'invitable', case when x.kind = 'member'
                            then coalesce((select v.verdict = 'ok' from private.invite_check(p_business, array[x.id]) v), false)
                          else exists (select 1 from public.offline_contacts o where o.id = x.offline_id and o.owner = uid
                                       and nullif(trim(o.email), '') is not null and not private.guest_stopped(o.email, p_business)) end)
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'roles', coalesce((select jsonb_agg(r order by lower(r))
                         from (select min(rt.t) as r from searched x, unnest(x.role_terms) as rt(t) group by lower(rt.t) order by lower(min(rt.t)) limit 300) z), '[]'::jsonb),
      'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name, g.id)
                          from public.groups g where g.business_id = p_business), '[]'::jsonb))
  ) into res;
  return res;
end $$;
revoke all on function public.business_contacts_table(uuid, text, jsonb, text, text, int, int) from public, anon;
grant execute on function public.business_contacts_table(uuid, text, jsonb, text, text, int, int) to authenticated;
