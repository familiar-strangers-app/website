-- Groups (roadmap step 1, Dec 2026)
-- Plan: vault App/Boards and groups plan.md, "Groups (decided 4 Dec)" and "Also decided".
-- Tim's calls (5 Dec):
--   * Business groups can be made and edited by any member of the business (admin or team).
--   * A member sees which businesses have them in a group, never the group names. Personal groups stay private to the maker.
--   * Followers of a business can always be added. Contacts and past guests who don't follow it can be added only while
--     their setting "Let businesses I'm linked to add me to their groups" is on (on by default).
--   * Invites sent to a group look personal: the guest never sees that a group was used.
-- Defaults picked here (listed in the changelog's "Decided"):
--   * Only members go in groups (not offline contacts), since invites need someone who can RSVP.
--   * "Take me out" on a business stops that business adding you again (group_optouts), even if you follow it.
--   * "Came to" an event means an RSVP of going, or a check-in.
--   * Private contact tags are for member contacts only, up to 40 characters, matched without case.

-- ---------- setting ----------
alter table public.profile_private add column if not exists business_groups boolean not null default true;
grant select (business_groups), insert (business_groups), update (business_groups) on public.profile_private to authenticated;

-- ---------- tables ----------
create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  owner uuid references public.profiles(id) on delete cascade,
  business_id uuid references public.businesses(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((owner is null) <> (business_id is null))
);
create index if not exists groups_owner_idx on public.groups(owner);
create index if not exists groups_business_idx on public.groups(business_id);
create index if not exists groups_created_by_idx on public.groups(created_by);

create table if not exists public.group_members (
  group_id uuid not null references public.groups(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  added_by uuid references public.profiles(id) on delete set null,
  added_at timestamptz not null default now(),
  primary key (group_id, profile_id)
);
create index if not exists group_members_profile_idx on public.group_members(profile_id);
create index if not exists group_members_added_by_idx on public.group_members(added_by);

create table if not exists public.group_optouts (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  business_id uuid not null references public.businesses(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (profile_id, business_id)
);
create index if not exists group_optouts_business_idx on public.group_optouts(business_id);

create table if not exists public.contact_tags (
  owner uuid not null references public.profiles(id) on delete cascade,
  contact uuid not null references public.profiles(id) on delete cascade,
  tag text not null check (length(trim(tag)) between 1 and 40),
  created_at timestamptz not null default now()
);
create unique index if not exists contact_tags_unique on public.contact_tags(owner, contact, lower(tag));
create index if not exists contact_tags_contact_idx on public.contact_tags(contact);

create table if not exists public.event_invites (
  event_id uuid not null references public.events(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  invited_by uuid references public.profiles(id) on delete set null,
  business_id uuid references public.businesses(id) on delete set null,
  group_id uuid references public.groups(id) on delete set null,   -- never shown to the guest
  created_at timestamptz not null default now(),
  seen_at timestamptz,
  emailed_at timestamptz,
  primary key (event_id, profile_id)
);
create index if not exists event_invites_profile_idx on public.event_invites(profile_id);
create index if not exists event_invites_invited_by_idx on public.event_invites(invited_by);
create index if not exists event_invites_business_idx on public.event_invites(business_id);
create index if not exists event_invites_group_idx on public.event_invites(group_id);

alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.group_optouts enable row level security;
alter table public.contact_tags enable row level security;
alter table public.event_invites enable row level security;

-- ---------- helpers ----------
create or replace function private.is_business_staff(b uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.business_members where business_id = b and profile_id = auth.uid());
$$;

create or replace function private.can_edit_group(g uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.groups x where x.id = g
    and (x.owner = auth.uid() or (x.business_id is not null and private.is_business_staff(x.business_id))));
$$;

-- Everyone the signed-in member may put in a group: personal (b null) or for business b.
-- Personal: your contacts, and guests at events you host yourself.
-- Business: its followers, plus your contacts and its past guests while their setting allows; never anyone who took themselves out.
create or replace function private.group_pool(b uuid) returns table (profile_id uuid)
language sql stable security definer set search_path to 'public' as $$
  with me as (select auth.uid() as uid),
  contacts as (
    select case when c.requester = me.uid then c.addressee else c.requester end as pid
    from public.connections c, me where c.status = 'accepted' and me.uid in (c.requester, c.addressee)),
  my_guests as (
    select r.profile_id as pid from public.rsvps r join public.events e on e.id = r.event_id, me
    where b is null and e.business_id is null and e.host_id = me.uid and (r.status = 'going' or r.checked_in_at is not null)),
  biz_guests as (
    select r.profile_id as pid from public.rsvps r join public.events e on e.id = r.event_id
    where b is not null and e.business_id = b and (r.status = 'going' or r.checked_in_at is not null)),
  followers as (select f.profile_id as pid from public.business_follows f where b is not null and f.business_id = b),
  raw as (
    select pid, true as follows from followers
    union all select pid, false from contacts
    union all select pid, false from my_guests
    union all select pid, false from biz_guests)
  select distinct r.pid
  from raw r join public.profiles p on p.id = r.pid and p.deleting_at is null, me
  where r.pid <> me.uid
    and (b is null and me.uid is not null
         or (b is not null and private.is_business_staff(b)
             and not exists (select 1 from public.group_optouts o where o.profile_id = r.pid and o.business_id = b)
             and (r.follows or coalesce((select pp.business_groups from public.profile_private pp where pp.id = r.pid), true))));
$$;

-- The filtered pool: search text, role, city, event they came to, profile tags (interests), private contact tags.
create or replace function private.group_filter(b uuid, q text, p_role text, p_city text, p_event uuid,
                                                p_tags text[], p_contact_tags text[]) returns table (profile_id uuid)
language plpgsql stable security definer set search_path to 'public' as $$
declare
  uid uuid := auth.uid();
  words text[];
begin
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(q, ''))), '\s+') w where w <> '' limit 6);
  return query
  select pool.profile_id from private.group_pool(b) pool join public.profiles p on p.id = pool.profile_id
  where (coalesce(array_length(words, 1), 0) = 0
         or concat_ws(' ', (select s.txt from private.search_text s where s.kind = 'profile' and s.key = p.id),
                           (select s.txt from private.search_text s where s.kind = 'note' and s.key = p.id and s.owner = uid)) like all (words))
    and (nullif(trim(p_role), '') is null or p.roles ilike '%' || trim(p_role) || '%')
    and (nullif(trim(p_city), '') is null or lower(p.city) = lower(trim(p_city)))
    and (p_event is null or exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = p.id
                                    and (r.status = 'going' or r.checked_in_at is not null)))
    and (coalesce(array_length(p_tags, 1), 0) = 0
         or (select bool_and(exists (select 1 from unnest(coalesce(p.interests, '{}')) i where lower(i) = lower(t))) from unnest(p_tags) t))
    and (coalesce(array_length(p_contact_tags, 1), 0) = 0
         or (select bool_and(exists (select 1 from public.contact_tags ct where ct.owner = uid and ct.contact = p.id and lower(ct.tag) = lower(t)))
             from unnest(p_contact_tags) t));
end $$;

-- ---------- read ----------
create or replace function public.group_candidates(p_business uuid default null, q text default null, p_role text default null,
    p_city text default null, p_event uuid default null, p_tags text[] default null, p_contact_tags text[] default null,
    p_group uuid default null, after_name text default null, after_id uuid default null, lim int default 50) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
declare
  uid uuid := auth.uid();
  n int := least(greatest(coalesce(lim, 50), 1), 200);
  res jsonb;
begin
  if uid is null or (p_business is not null and not private.is_business_staff(p_business)) then
    return jsonb_build_object('items', '[]'::jsonb, 'total', 0);
  end if;
  with matched as (
    select p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, p.handle, p.first_name, p.last_name,
           p.roles, p.city, p.company, p.avatar_path, p.interests
    from private.group_filter(p_business, q, p_role, p_city, p_event, p_tags, p_contact_tags) f join public.profiles p on p.id = f.profile_id
    where p_group is null or exists (select 1 from public.group_members gm where gm.group_id = p_group and gm.profile_id = p.id)),
  page as (
    select * from matched where after_name is null or (name collate "und-x-icu", id) > (after_name collate "und-x-icu", after_id)
    order by name collate "und-x-icu", id limit n + 1),
  shown as (select * from page order by name collate "und-x-icu", id limit n)
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', s.id, 'handle', s.handle, 'first_name', s.first_name, 'last_name', s.last_name, 'name', s.name,
        'roles', s.roles, 'city', s.city, 'company', s.company, 'avatar_path', s.avatar_path, 'interests', s.interests,
        'contact_tags', (select jsonb_agg(ct.tag order by lower(ct.tag)) from public.contact_tags ct where ct.owner = uid and ct.contact = s.id),
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
                   from public.group_members gm join public.groups g on g.id = gm.group_id
                   where gm.profile_id = s.id and (case when p_business is null then g.owner = uid else g.business_id = p_business end)))
        order by s.name collate "und-x-icu", s.id) from shown s), '[]'::jsonb),
    'more', (select count(*) from page) > n,
    'next_name', (select name from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'next_id', (select id from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'total', case when after_name is null then (select count(*) from matched) end
  ) into res;
  return res;
end $$;

-- Groups the member can edit: personal ones, and those of each business they belong to.
create or replace function public.my_groups(p_business uuid default null) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'business_id', g.business_id,
      'count', (select count(*) from public.group_members gm where gm.group_id = g.id)) order by lower(g.name)), '[]'::jsonb)
  from public.groups g
  where auth.uid() is not null
    and (case when p_business is null then g.owner = auth.uid()
              else g.business_id = p_business and private.is_business_staff(p_business) end);
$$;

-- The businesses that have the signed-in member in one of their groups. Group names stay private.
create or replace function public.businesses_grouping_me() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle,
      'follows', exists (select 1 from public.business_follows f where f.business_id = b.id and f.profile_id = auth.uid()))
      order by lower(b.name)), '[]'::jsonb)
  from public.businesses b
  where exists (select 1 from public.group_members gm join public.groups g on g.id = gm.group_id
                where g.business_id = b.id and gm.profile_id = auth.uid());
$$;

-- Tag names the member has used, for the filter chips.
create or replace function public.my_contact_tag_names() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(t order by lower(t)), '[]'::jsonb)
  from (select min(tag) as t from public.contact_tags where owner = auth.uid() group by lower(tag)) x;
$$;

-- ---------- write ----------
create or replace function public.group_save(p_id uuid, p_name text, p_business uuid default null) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid(); gid uuid;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_id is null then
    if p_business is not null and not private.is_business_staff(p_business) then raise exception 'not allowed'; end if;
    insert into public.groups (owner, business_id, name, created_by)
    values (case when p_business is null then uid end, p_business, trim(p_name), uid) returning id into gid;
  else
    if not private.can_edit_group(p_id) then raise exception 'not allowed'; end if;
    update public.groups set name = trim(p_name), updated_at = now() where id = p_id returning id into gid;
  end if;
  return gid;
end $$;

create or replace function public.group_drop(p_id uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.can_edit_group(p_id) then raise exception 'not allowed'; end if;
  delete from public.groups where id = p_id;
end $$;

-- Add chosen people. Anyone outside the pool is skipped. Returns how many were added.
create or replace function public.group_add(p_group uuid, p_ids uuid[]) returns int
language plpgsql security definer set search_path to 'public' as $$
declare b uuid; n int;
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id into b from public.groups where id = p_group;
  insert into public.group_members (group_id, profile_id, added_by)
  select p_group, x, auth.uid() from unnest(p_ids) x where x in (select profile_id from private.group_pool(b))
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- "Select all results": add everyone the filters match, without sending the list of ids.
create or replace function public.group_add_filtered(p_group uuid, q text default null, p_role text default null, p_city text default null,
    p_event uuid default null, p_tags text[] default null, p_contact_tags text[] default null) returns int
language plpgsql security definer set search_path to 'public' as $$
declare b uuid; n int;
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id into b from public.groups where id = p_group;
  insert into public.group_members (group_id, profile_id, added_by)
  select p_group, f.profile_id, auth.uid() from private.group_filter(b, q, p_role, p_city, p_event, p_tags, p_contact_tags) f
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.group_remove(p_group uuid, p_ids uuid[]) returns int
language plpgsql security definer set search_path to 'public' as $$
declare n int;
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  delete from public.group_members where group_id = p_group and profile_id = any(p_ids);
  get diagnostics n = row_count;
  return n;
end $$;

-- A member takes themselves out of every group a business has, and stops it adding them again.
create or replace function public.leave_business_groups(p_business uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  insert into public.group_optouts (profile_id, business_id) values (uid, p_business) on conflict do nothing;
  delete from public.group_members gm using public.groups g
  where g.id = gm.group_id and g.business_id = p_business and gm.profile_id = uid;
end $$;

-- Lets a business add you again after "take me out".
create or replace function public.allow_business_groups(p_business uuid) returns void
language sql security definer set search_path to 'public' as $$
  delete from public.group_optouts where profile_id = auth.uid() and business_id = p_business;
$$;

-- Private tags on your own contacts.
create or replace function public.contact_tag_set(p_contacts uuid[], p_tag text, p_on boolean default true) returns int
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid(); n int;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_on then
    insert into public.contact_tags (owner, contact, tag)
    select uid, x, trim(p_tag) from unnest(p_contacts) x
    where exists (select 1 from public.connections c where c.status = 'accepted'
                  and ((c.requester = uid and c.addressee = x) or (c.addressee = uid and c.requester = x)))
    on conflict do nothing;
  else
    delete from public.contact_tags where owner = uid and contact = any(p_contacts) and lower(tag) = lower(trim(p_tag));
  end if;
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------- invites ----------
-- Invite a group, or chosen people, to an event you can manage. Skips anyone already invited or outside your pool.
-- The invite records who sent it and, for a business event, the business; the group is kept for stats only.
create or replace function public.invite_to_event(p_event uuid, p_group uuid default null, p_ids uuid[] default null) returns int
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid(); eb uuid; gb uuid; n int;
begin
  if not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  select business_id into eb from public.events where id = p_event;
  if p_group is not null then
    if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
    select business_id into gb from public.groups where id = p_group;
  else
    gb := eb;
  end if;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id, group_id)
  select p_event, x.pid, uid, eb, p_group
  from (select gm.profile_id as pid from public.group_members gm where p_group is not null and gm.group_id = p_group
        union select y from unnest(coalesce(p_ids, '{}')) y where p_group is null) x
  where x.pid in (select profile_id from private.group_pool(gb))
    and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = x.pid)
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

-- A guest's invites: who invited them and to what. Never the group.
create or replace function public.my_invites() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('event_id', i.event_id, 'created_at', i.created_at, 'seen', i.seen_at is not null,
      'from_id', p.id, 'from_name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'from_handle', p.handle,
      'business_id', b.id, 'business_name', b.name, 'business_handle', b.handle,
      'title', e.title, 'translations', e.translations, 'starts_at', e.starts_at, 'timezone', e.timezone, 'city', e.city)
      order by e.starts_at), '[]'::jsonb)
  from public.event_invites i join public.events e on e.id = i.event_id
  left join public.profiles p on p.id = i.invited_by left join public.businesses b on b.id = i.business_id
  where i.profile_id = auth.uid() and not coalesce(e.cancelled, false) and coalesce(e.ends_at, e.starts_at) > now()
    and not exists (select 1 from public.rsvps r where r.event_id = i.event_id and r.profile_id = i.profile_id);
$$;

create or replace function public.invites_seen() returns void
language sql security definer set search_path to 'public' as $$
  update public.event_invites set seen_at = now() where profile_id = auth.uid() and seen_at is null;
$$;

-- For the host: how many were invited and how many of them RSVPed.
create or replace function public.event_invite_stats(p_event uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.can_manage_event(p_event) then jsonb_build_object(
    'invited', (select count(*) from public.event_invites where event_id = p_event),
    'going', (select count(*) from public.event_invites i join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
              where i.event_id = p_event and r.status = 'going'),
    'maybe', (select count(*) from public.event_invites i join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
              where i.event_id = p_event and r.status = 'maybe'),
    'not_going', (select count(*) from public.event_invites i join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
              where i.event_id = p_event and r.status = 'not_going')) end;
$$;

-- ---------- direct reads (writes only through the functions above) ----------
drop policy if exists groups_read on public.groups;
create policy groups_read on public.groups for select to authenticated
  using (owner = (select auth.uid()) or (business_id is not null and (select private.is_business_staff(business_id))));
drop policy if exists group_members_read on public.group_members;
create policy group_members_read on public.group_members for select to authenticated
  using ((select private.can_edit_group(group_id)));
drop policy if exists group_optouts_read on public.group_optouts;
create policy group_optouts_read on public.group_optouts for select to authenticated
  using (profile_id = (select auth.uid()));
drop policy if exists contact_tags_read on public.contact_tags;
create policy contact_tags_read on public.contact_tags for select to authenticated
  using (owner = (select auth.uid()));
drop policy if exists event_invites_read on public.event_invites;
create policy event_invites_read on public.event_invites for select to authenticated
  using (profile_id = (select auth.uid()) or (select private.can_manage_event(event_id)));

grant select (id, owner, business_id, name, created_by, created_at, updated_at) on public.groups to authenticated;
grant select (group_id, profile_id, added_by, added_at) on public.group_members to authenticated;
grant select (profile_id, business_id, created_at) on public.group_optouts to authenticated;
grant select (owner, contact, tag, created_at) on public.contact_tags to authenticated;
-- the guest never needs group_id; hosts read stats through event_invite_stats
grant select (event_id, profile_id, invited_by, business_id, created_at, seen_at) on public.event_invites to authenticated;

revoke all on function private.is_business_staff(uuid), private.can_edit_group(uuid), private.group_pool(uuid),
  private.group_filter(uuid, text, text, text, uuid, text[], text[]) from public, anon;
grant execute on function private.is_business_staff(uuid), private.can_edit_group(uuid), private.group_pool(uuid),
  private.group_filter(uuid, text, text, text, uuid, text[], text[]) to authenticated;

revoke all on function public.group_candidates(uuid, text, text, text, uuid, text[], text[], uuid, text, uuid, int),
  public.my_groups(uuid), public.businesses_grouping_me(), public.my_contact_tag_names(), public.group_save(uuid, text, uuid),
  public.group_drop(uuid), public.group_add(uuid, uuid[]), public.group_add_filtered(uuid, text, text, text, uuid, text[], text[]),
  public.group_remove(uuid, uuid[]), public.leave_business_groups(uuid), public.allow_business_groups(uuid),
  public.contact_tag_set(uuid[], text, boolean), public.invite_to_event(uuid, uuid, uuid[]), public.my_invites(),
  public.invites_seen(), public.event_invite_stats(uuid) from public, anon;
grant execute on function public.group_candidates(uuid, text, text, text, uuid, text[], text[], uuid, text, uuid, int),
  public.my_groups(uuid), public.businesses_grouping_me(), public.my_contact_tag_names(), public.group_save(uuid, text, uuid),
  public.group_drop(uuid), public.group_add(uuid, uuid[]), public.group_add_filtered(uuid, text, text, text, uuid, text[], text[]),
  public.group_remove(uuid, uuid[]), public.leave_business_groups(uuid), public.allow_business_groups(uuid),
  public.contact_tag_set(uuid[], text, boolean), public.invite_to_event(uuid, uuid, uuid[]), public.my_invites(),
  public.invites_seen(), public.event_invite_stats(uuid) to authenticated;
