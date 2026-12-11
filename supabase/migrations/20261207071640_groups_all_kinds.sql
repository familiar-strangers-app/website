-- Step 7c PR 3: groups take all three kinds (brief "Your network", section 4; plan App/7c build plan.md).
-- A group can hold connected members, members on the app (saved, or a connection request waiting) and your own
-- contacts who aren't on the app. Event invites to a group reach members in the app and by email (as before), and
-- people not on the app by email only, with a link to RSVP without an account (Tim, 7 Dec).
--
--   * group_members: a row is a member (profile_id) or one of the group owner's own contacts (offline_id). Only
--     personal groups take contacts, and only the owner's own. The old primary key (group_id, profile_id) becomes
--     two unique indexes, so `on conflict do nothing` still skips repeats.
--   * group_pool (who may go in your personal groups, and get your invites): adds members you've saved and members
--     with a connection request waiting, matching "On the app" in Contacts.
--   * guest_invites: an event invite to someone not on the app. Records who brought them in (the inviter, the group,
--     the event, the business if it's a business event), what happened to the email, and their RSVP. No member or
--     stranger can read the table; the host's invite list shows the name, never the email.
--   * Stop rules for people not on the app (Tim, 7 Dec): "Stop invites from <sender>" (guest_email_stops) and
--     "Stop all emails from Familiar Strangers" (email_blocks, reason 'unsubscribed', which also covers members).
--     email_stop() takes both kinds of token, so the email page and the one-click List-Unsubscribe work for both.
--   * At most 200 invites to people not on the app per member per day.
--   * If they join from the invite link, the sign-up records the invite (signups.guest_invite_id, came_via
--     'event_invite', brought_by the inviter, event_id the event). It still waits for approval (Tim, 7 Dec).
--   * Fixes found on the way: board_invite would fail on a group with a non-member in it (now skips them), and the
--     service key couldn't call email_stop, so the one-click unsubscribe POST failed (granted).

-- 1. group_members: members or your own contacts
alter table public.group_members drop constraint group_members_pkey;
alter table public.group_members alter column profile_id drop not null;
alter table public.group_members add column if not exists id bigint generated always as identity;
alter table public.group_members add constraint group_members_pkey primary key (id);
alter table public.group_members add column if not exists offline_id uuid references public.offline_contacts(id) on delete cascade;
alter table public.group_members drop constraint if exists group_members_one_kind;
alter table public.group_members add constraint group_members_one_kind check (num_nonnulls(profile_id, offline_id) = 1);
create unique index if not exists group_members_member_key on public.group_members (group_id, profile_id) where profile_id is not null;
create unique index if not exists group_members_offline_key on public.group_members (group_id, offline_id) where offline_id is not null;
create index if not exists group_members_group_idx on public.group_members (group_id);
create index if not exists group_members_offline_idx on public.group_members (offline_id) where offline_id is not null;
grant select (id, offline_id) on public.group_members to authenticated;

create or replace function private.group_members_offline_check() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if new.offline_id is not null and not exists (
      select 1 from public.groups g join public.offline_contacts o on o.id = new.offline_id
      where g.id = new.group_id and g.business_id is null and g.owner = o.owner) then
    raise exception 'only your own contacts, in your own groups' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.group_members_offline_check() from public, anon, authenticated;
drop trigger if exists group_members_offline_check on public.group_members;
create trigger group_members_offline_check before insert or update on public.group_members
  for each row execute function private.group_members_offline_check();

-- 2. Who may go in your personal groups: connected, saved, a request waiting either way, and your own guests
create or replace function private.group_pool(b uuid)
 returns table(profile_id uuid) language sql stable security definer set search_path to 'public' as $function$
  with me as (select auth.uid() as uid),
  contacts as (
    select case when c.requester = me.uid then c.addressee else c.requester end as pid
    from public.connections c, me where c.status = 'accepted' and me.uid in (c.requester, c.addressee)),
  on_app as (
    select case when c.requester = me.uid then c.addressee else c.requester end as pid
    from public.connections c, me where b is null and c.status = 'pending' and me.uid in (c.requester, c.addressee)
    union all
    select s.member from public.saved_contacts s, me where b is null and s.owner = me.uid and s.removed_at is null),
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
    union all select pid, false from on_app
    union all select pid, false from my_guests
    union all select pid, false from biz_guests)
  select distinct r.pid
  from raw r join public.profiles p on p.id = r.pid and p.deleting_at is null and not p.backoffice, me
  where r.pid <> me.uid
    and (b is null and me.uid is not null
         or (b is not null and private.is_business_staff(b)
             and not exists (select 1 from public.group_optouts o where o.profile_id = r.pid and o.business_id = b)
             and (r.follows or coalesce((select pp.business_groups from public.profile_private pp where pp.id = r.pid), true))));
$function$;

-- Your own contacts who aren't on the app, matched by the Groups page filters (personal groups only). The filters
-- that only members have (city, came to, their tags, your private tags) leave them out.
create or replace function private.group_filter_offline(b uuid, q text, p_role text, p_city text, p_event uuid, p_tags text[], p_contact_tags text[])
 returns table(offline_id uuid) language plpgsql stable security definer set search_path to 'public' as $function$
declare uid uuid := auth.uid(); words text[];
begin
  if b is not null or uid is null or nullif(trim(p_city), '') is not null or p_event is not null
     or coalesce(array_length(p_tags, 1), 0) > 0 or coalesce(array_length(p_contact_tags, 1), 0) > 0 then return; end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(q, ''))), '\s+') w where w <> '' limit 6);
  return query
  select o.id from public.offline_contacts o
  where o.owner = uid
    and (coalesce(array_length(words, 1), 0) = 0
         or (select s.txt from private.search_text s where s.kind = 'offline' and s.key = o.id and s.owner = uid) like all (words))
    and (nullif(trim(p_role), '') is null or o.roles ilike '%' || trim(p_role) || '%');
end $function$;
revoke all on function private.group_filter_offline(uuid, text, text, text, uuid, text[], text[]) from public, anon, authenticated;

-- 3. The group functions take both kinds
create or replace function public.group_add(p_group uuid, p_ids uuid[])
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare b uuid; own uuid; n int; m int := 0;
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id, owner into b, own from public.groups where id = p_group;
  insert into public.group_members (group_id, profile_id, added_by)
  select p_group, x, auth.uid() from unnest(p_ids) x where x in (select profile_id from private.group_pool(b))
  on conflict do nothing;
  get diagnostics n = row_count;
  if b is null and own = auth.uid() then
    insert into public.group_members (group_id, offline_id, added_by)
    select p_group, o.id, auth.uid() from public.offline_contacts o where o.id = any(p_ids) and o.owner = auth.uid()
    on conflict do nothing;
    get diagnostics m = row_count;
  end if;
  return n + m;
end $function$;

create or replace function public.group_add_filtered(p_group uuid, q text default null, p_role text default null, p_city text default null,
  p_event uuid default null, p_tags text[] default null, p_contact_tags text[] default null)
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare b uuid; own uuid; n int; m int := 0;
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id, owner into b, own from public.groups where id = p_group;
  insert into public.group_members (group_id, profile_id, added_by)
  select p_group, f.profile_id, auth.uid() from private.group_filter(b, q, p_role, p_city, p_event, p_tags, p_contact_tags) f
  on conflict do nothing;
  get diagnostics n = row_count;
  if b is null and own = auth.uid() then
    insert into public.group_members (group_id, offline_id, added_by)
    select p_group, f.offline_id, auth.uid() from private.group_filter_offline(b, q, p_role, p_city, p_event, p_tags, p_contact_tags) f
    on conflict do nothing;
    get diagnostics m = row_count;
  end if;
  return n + m;
end $function$;

create or replace function public.group_remove(p_group uuid, p_ids uuid[])
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare n int;
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  delete from public.group_members where group_id = p_group and (profile_id = any(p_ids) or offline_id = any(p_ids));
  get diagnostics n = row_count;
  return n;
end $function$;

-- The Groups page list: members and (in personal groups) your own contacts, each with its kind and whether an
-- invite can reach them (has_email). Keyset paging by name, as before.
create or replace function public.group_candidates(p_business uuid default null, q text default null, p_role text default null,
  p_city text default null, p_event uuid default null, p_tags text[] default null, p_contact_tags text[] default null,
  p_group uuid default null, after_name text default null, after_id uuid default null, lim integer default 50)
 returns jsonb language plpgsql stable security definer set search_path to 'public' as $function$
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
           p.roles, p.city, p.company, p.avatar_path, p.interests,
           case when exists (select 1 from public.connections c where c.status = 'accepted'
                             and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id)))
                then 'connected' else 'on_app' end as kind,
           true as has_email
    from private.group_filter(p_business, q, p_role, p_city, p_event, p_tags, p_contact_tags) f join public.profiles p on p.id = f.profile_id
    where p_group is null or exists (select 1 from public.group_members gm where gm.group_id = p_group and gm.profile_id = p.id)
    union all
    select o.id, o.name, null, null, null, o.roles, null, o.company, null, null, 'not_on_app', nullif(trim(o.email), '') is not null
    from private.group_filter_offline(p_business, q, p_role, p_city, p_event, p_tags, p_contact_tags) f
    join public.offline_contacts o on o.id = f.offline_id
    where p_group is null or exists (select 1 from public.group_members gm where gm.group_id = p_group and gm.offline_id = o.id)),
  page as (
    select * from matched where after_name is null or (name collate "und-x-icu", id) > (after_name collate "und-x-icu", after_id)
    order by name collate "und-x-icu", id limit n + 1),
  shown as (select * from page order by name collate "und-x-icu", id limit n)
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', s.id, 'kind', s.kind, 'has_email', s.has_email, 'handle', s.handle, 'first_name', s.first_name, 'last_name', s.last_name, 'name', s.name,
        'roles', s.roles, 'city', s.city, 'company', s.company, 'avatar_path', s.avatar_path, 'interests', s.interests,
        'contact_tags', case when s.kind <> 'not_on_app' then
          (select jsonb_agg(ct.tag order by lower(ct.tag)) from public.contact_tags ct where ct.owner = uid and ct.contact = s.id) end,
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
                   from public.group_members gm join public.groups g on g.id = gm.group_id
                   where (gm.profile_id = s.id or gm.offline_id = s.id)
                     and (case when p_business is null then g.owner = uid else g.business_id = p_business end)))
        order by s.name collate "und-x-icu", s.id) from shown s), '[]'::jsonb),
    'more', (select count(*) from page) > n,
    'next_name', (select name from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'next_id', (select id from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'total', case when after_name is null then (select count(*) from matched) end
  ) into res;
  return res;
end $function$;

-- A board takes members only: skip anyone in the group who isn't on the app
create or replace function public.board_invite(p_board uuid, p_ids uuid[] default null, p_group uuid default null, p_as_moderator boolean default false)
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare ids uuid[];
begin
  if not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  if p_group is not null and not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  with who as (
    select gm.profile_id as pid from public.group_members gm where p_group is not null and gm.group_id = p_group and gm.profile_id is not null
    union
    select x from unnest(coalesce(p_ids, '{}')) x where p_group is null and x in (select profile_id from private.group_pool(null))),
  added as (
    insert into public.board_invites (board_id, profile_id, invited_by, via_group, as_moderator)
    select p_board, w.pid, auth.uid(), p_group, coalesce(p_as_moderator, false) from who w
    where not exists (select 1 from public.board_members m where m.board_id = p_board and m.profile_id = w.pid)
    on conflict do nothing returning profile_id)
  select array_agg(profile_id) into ids from added;
  perform private.notify(x, 'board_invite', p_board, null, null) from unnest(coalesce(ids, '{}')) x;
  return coalesce(array_length(ids, 1), 0);
end $function$;

-- 4. Invites to people not on the app
create table if not exists public.guest_invites (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  offline_id uuid not null references public.offline_contacts(id) on delete cascade,
  invited_by uuid references public.profiles(id) on delete set null,
  business_id uuid references public.businesses(id) on delete set null,
  group_id uuid references public.groups(id) on delete set null,
  message text check (length(message) <= 1000),
  link_token uuid not null default gen_random_uuid() unique,
  created_at timestamptz not null default now(),
  email_checked_at timestamptz,
  emailed_at timestamptz,
  resend_id text unique,
  delivered_at timestamptz,
  opened_at timestamptz,
  open_count int not null default 0,
  clicked_at timestamptz,
  bounced_at timestamptz,
  rsvp text check (rsvp in ('going', 'maybe', 'not_going')),
  rsvp_at timestamptz,
  unique (event_id, offline_id)
);
create index if not exists guest_invites_offline_idx on public.guest_invites (offline_id);
create index if not exists guest_invites_invited_by_idx on public.guest_invites (invited_by, created_at);
create index if not exists guest_invites_business_idx on public.guest_invites (business_id) where business_id is not null;
create index if not exists guest_invites_group_idx on public.guest_invites (group_id) where group_id is not null;
alter table public.guest_invites enable row level security;

-- The stop links in their emails: one per address and sender, plus one per address for "all"
create table if not exists public.guest_email_links (
  token uuid primary key default gen_random_uuid(),
  email text not null check (email = lower(email)),
  sender_kind text not null check (sender_kind in ('person', 'business', 'all')),
  sender_id uuid,
  created_at timestamptz not null default now(),
  used_at timestamptz,
  check ((sender_kind = 'all') = (sender_id is null))
);
create unique index if not exists guest_email_links_key on public.guest_email_links (email, sender_kind, coalesce(sender_id, '00000000-0000-0000-0000-000000000000'::uuid));
alter table public.guest_email_links enable row level security;

create table if not exists public.guest_email_stops (
  email text not null check (email = lower(email)),
  sender_kind text not null check (sender_kind in ('person', 'business')),
  sender_id uuid not null,
  source text not null default 'email_link' check (source in ('email_link', 'complaint')),
  created_at timestamptz not null default now(),
  primary key (email, sender_kind, sender_id)
);
alter table public.guest_email_stops enable row level security;

alter table public.email_blocks drop constraint email_blocks_reason_check;
alter table public.email_blocks add constraint email_blocks_reason_check check (reason in ('bounced', 'complained', 'unsubscribed'));

create or replace function private.guest_email_link(p_email text, p_sender_kind text, p_sender_id uuid)
 returns uuid language plpgsql security definer set search_path to '' as $function$
declare tk uuid; e text := lower(trim(p_email)); sid uuid := case when p_sender_kind = 'all' then null else p_sender_id end;
begin
  insert into public.guest_email_links (email, sender_kind, sender_id) values (e, p_sender_kind, sid) on conflict do nothing;
  select token into tk from public.guest_email_links
  where email = e and sender_kind = p_sender_kind and coalesce(sender_id, '00000000-0000-0000-0000-000000000000'::uuid) = coalesce(sid, '00000000-0000-0000-0000-000000000000'::uuid);
  return tk;
end $function$;
revoke all on function private.guest_email_link(text, text, uuid) from public, anon, authenticated;

create or replace function private.can_email_guest(p_email text, p_sender_kind text, p_sender_id uuid)
 returns boolean language sql stable security definer set search_path to '' as $function$
  select lower(trim(coalesce(p_email, ''))) ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'
     and not exists (select 1 from public.email_blocks b where b.email = lower(trim(p_email)) and b.cleared_at is null)
     and not exists (select 1 from public.guest_email_stops s where s.email = lower(trim(p_email)) and s.sender_kind = p_sender_kind and s.sender_id = p_sender_id);
$function$;
revoke all on function private.can_email_guest(text, text, uuid) from public, anon, authenticated;

-- Inviting: members as before; your own contacts not on the app (with an email) as guest invites
create or replace function public.invite_to_event(p_event uuid, p_group uuid default null, p_ids uuid[] default null, p_message text default null)
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare uid uuid := auth.uid(); eb uuid; gb uuid; n int; m int := 0; today int; msg text := nullif(left(trim(p_message), 1000), '');
begin
  if not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  select business_id into eb from public.events where id = p_event;
  if p_group is not null then
    if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
    select business_id into gb from public.groups where id = p_group;
  else
    gb := eb;
  end if;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id, group_id, message)
  select p_event, x.pid, uid, eb, p_group, msg
  from (select gm.profile_id as pid from public.group_members gm where p_group is not null and gm.group_id = p_group and gm.profile_id is not null
        union select y from unnest(coalesce(p_ids, '{}')) y where p_group is null) x
  where x.pid in (select profile_id from private.group_pool(gb))
    and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = x.pid)
  on conflict do nothing;
  get diagnostics n = row_count;
  -- people not on the app: only your own contacts, with an email, at most 200 a day
  select count(*) into today from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day';
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, group_id, message)
  select p_event, o.id, uid, eb, p_group, msg
  from public.offline_contacts o
  where o.owner = uid and nullif(trim(o.email), '') is not null
    and case when p_group is not null then exists (select 1 from public.group_members gm where gm.group_id = p_group and gm.offline_id = o.id)
             else o.id = any(coalesce(p_ids, '{}')) end
    and not exists (select 1 from public.guest_invites gi where gi.event_id = p_event and gi.offline_id = o.id)
  order by o.created_at
  limit greatest(200 - today, 0)
  on conflict do nothing;
  get diagnostics m = row_count;
  return n + m;
end $function$;

-- The emails function (service key only): guest invites due, the same way as invite_emails_due. One email per
-- address per event, whoever invited them.
create or replace function public.guest_invite_emails_due(lim integer default 40)
 returns jsonb language plpgsql security definer set search_path to '' as $function$
declare r record; out jsonb := '[]'::jsonb; sk text; sid uuid; em text; loc text; handed text[] := '{}';
begin
  for r in
    select gi.id, gi.event_id, gi.invited_by, gi.business_id, gi.message, gi.link_token,
           e.title, e.translations, e.starts_at, e.ends_at, e.timezone, e.venue, e.city, o.email, o.name
    from public.guest_invites gi
    join public.events e on e.id = gi.event_id
    join public.offline_contacts o on o.id = gi.offline_id
    where gi.emailed_at is null and gi.email_checked_at is null
      and gi.created_at > now() - interval '2 days'
      and e.starts_at > now() and not coalesce(e.cancelled, false)
    order by gi.created_at
    limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of gi skip locked
  loop
    update public.guest_invites set email_checked_at = now() where id = r.id;
    sk := case when r.business_id is not null then 'business' else 'person' end;
    sid := coalesce(r.business_id, r.invited_by);
    em := lower(trim(coalesce(r.email, '')));
    if sid is null or not private.can_email_guest(em, sk, sid) then continue; end if;
    -- one email per address per event: skip if one went out already, or is going out in this run
    if (r.event_id::text || ' ' || em) = any(handed)
       or exists (select 1 from public.guest_invites x join public.offline_contacts xo on xo.id = x.offline_id
                  where x.event_id = r.event_id and x.id <> r.id and x.emailed_at is not null and lower(trim(xo.email)) = em) then continue; end if;
    handed := handed || (r.event_id::text || ' ' || em);
    loc := coalesce((select p.locale from public.profiles p where p.id = r.invited_by), 'en');
    out := out || jsonb_build_object(
      'guest_invite_id', r.id, 'event_id', r.event_id, 'email', em, 'first_name', split_part(trim(r.name), ' ', 1), 'locale', loc,
      'from_name', coalesce(private.person_name(r.invited_by), (select name from public.businesses where id = r.business_id)),
      'business', (select name from public.businesses where id = r.business_id),
      'sender_name', case when sk = 'business' then (select name from public.businesses where id = sid) else private.person_name(sid) end,
      'message', r.message, 'link_token', r.link_token,
      'stop_token', private.guest_email_link(em, sk, sid),
      'stop_all_token', private.guest_email_link(em, 'all', null),
      'title', coalesce(r.translations -> loc ->> 'title', r.title),
      'starts_at', r.starts_at, 'ends_at', r.ends_at, 'timezone', r.timezone, 'venue', r.venue, 'city', r.city);
  end loop;
  return out;
end $function$;

create or replace function public.guest_invite_email_sent(p_id uuid, p_resend_id text)
 returns void language sql security definer set search_path to '' as $function$
  update public.guest_invites set emailed_at = now(), resend_id = p_resend_id where id = p_id;
$function$;
create or replace function public.guest_invite_email_retry(p_id uuid)
 returns void language sql security definer set search_path to '' as $function$
  update public.guest_invites set email_checked_at = null where id = p_id and emailed_at is null;
$function$;

-- Delivery, opens, bounces and complaints from Resend, for both kinds of invite
create or replace function public.record_email_event(p_resend_id text, p_type text, p_email text, p_detail jsonb default null)
 returns void language plpgsql security definer set search_path to 'public' as $function$
declare inv record; gi record;
begin
  select * into inv from public.event_invites where resend_id = p_resend_id;
  select * into gi from public.guest_invites where resend_id = p_resend_id;
  if p_type = 'email.delivered' then
    update public.event_invites set delivered_at = coalesce(delivered_at, now()) where resend_id = p_resend_id;
    update public.guest_invites set delivered_at = coalesce(delivered_at, now()) where resend_id = p_resend_id;
  elsif p_type = 'email.opened' then
    update public.event_invites set opened_at = coalesce(opened_at, now()), open_count = open_count + 1 where resend_id = p_resend_id;
    update public.guest_invites set opened_at = coalesce(opened_at, now()), open_count = open_count + 1 where resend_id = p_resend_id;
  elsif p_type = 'email.bounced' then
    update public.event_invites set bounced_at = coalesce(bounced_at, now()) where resend_id = p_resend_id;
    update public.guest_invites set bounced_at = coalesce(bounced_at, now()) where resend_id = p_resend_id;
    insert into public.email_blocks (email, reason, detail) values (lower(p_email), 'bounced', p_detail)
    on conflict (email) do update set reason = 'bounced', detail = excluded.detail, created_at = now(), cleared_at = null, cleared_by = null;
  elsif p_type = 'email.complained' then
    insert into public.email_blocks (email, reason, detail) values (lower(p_email), 'complained', p_detail)
    on conflict (email) do update set reason = 'complained', detail = excluded.detail, created_at = now(), cleared_at = null, cleared_by = null;
    if inv.event_id is not null then
      insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
      values (inv.profile_id, case when inv.business_id is not null then 'business' else 'person' end,
              coalesce(inv.business_id, inv.invited_by), 'invites', 'muted', null, 'complaint')
      on conflict (profile_id, sender_kind, sender_id, kind)
      do update set state = 'muted', until = null, source = 'complaint', updated_at = now();
    end if;
    if gi.id is not null and coalesce(gi.business_id, gi.invited_by) is not null and nullif(p_email, '') is not null then
      insert into public.guest_email_stops (email, sender_kind, sender_id, source)
      values (lower(p_email), case when gi.business_id is not null then 'business' else 'person' end, coalesce(gi.business_id, gi.invited_by), 'complaint')
      on conflict do nothing;
    end if;
  end if;
end $function$;

-- The stop links: members' (email_links) as before, and now the guest ones
create or replace function public.email_stop(p_token uuid)
 returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare l record; g record; nm text;
begin
  select * into l from public.email_links where token = p_token;
  if l.token is null then
    select * into g from public.guest_email_links where token = p_token;
    if g.token is null then return jsonb_build_object('ok', false); end if;
    if g.sender_kind = 'all' then
      insert into public.email_blocks (email, reason) values (g.email, 'unsubscribed')
      on conflict (email) do update set reason = 'unsubscribed', detail = null, created_at = now(), cleared_at = null, cleared_by = null
        where email_blocks.cleared_at is not null;
    else
      insert into public.guest_email_stops (email, sender_kind, sender_id) values (g.email, g.sender_kind, g.sender_id) on conflict do nothing;
    end if;
    update public.guest_email_links set used_at = now() where token = p_token;
    nm := case g.sender_kind when 'business' then (select name from public.businesses where id = g.sender_id)
                             when 'person' then private.person_name(g.sender_id) end;
    return jsonb_build_object('ok', true, 'guest', true, 'all', g.sender_kind = 'all', 'sender', nm, 'kind', 'invites');
  end if;
  if l.sender_kind = 'business' and l.kind = 'invites'
     and exists (select 1 from public.business_follows f where f.profile_id = l.profile_id and f.business_id = l.sender_id) then
    update public.business_follows set event_invites = false where profile_id = l.profile_id and business_id = l.sender_id;
  else
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    values (l.profile_id, l.sender_kind, l.sender_id, l.kind, 'muted', null, 'email_link')
    on conflict (profile_id, sender_kind, sender_id, kind)
    do update set state = 'muted', until = null, source = 'email_link', updated_at = now();
  end if;
  update public.email_links set used_at = now() where token = p_token;
  nm := case when l.sender_kind = 'business' then (select name from public.businesses where id = l.sender_id)
             else (select trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')) from public.profiles where id = l.sender_id) end;
  return jsonb_build_object('ok', true, 'sender', nm, 'kind', l.kind);
end $function$;

-- The event page, opened from a guest invite: who invited them, their answer, and the address once they've said
-- going or maybe. Anyone holding the link can see this, as with any emailed link.
create or replace function public.guest_invite_view(p_token uuid)
 returns jsonb language sql stable security definer set search_path to '' as $function$
  select jsonb_build_object(
    'event_id', gi.event_id,
    'first_name', split_part(trim(o.name), ' ', 1),
    'from_name', coalesce(private.person_name(gi.invited_by), (select name from public.businesses where id = gi.business_id)),
    'message', gi.message,
    'rsvp', gi.rsvp,
    'can_rsvp', coalesce(e.rsvp_open, true) and not coalesce(e.cancelled, false) and coalesce(e.ends_at, e.starts_at + interval '3 hours') > now(),
    'address', case when gi.rsvp in ('going', 'maybe') and not coalesce(e.cancelled, false) then e.address end,
    'description', e.description)
  from public.guest_invites gi join public.events e on e.id = gi.event_id join public.offline_contacts o on o.id = gi.offline_id
  where gi.link_token = p_token;
$function$;

create or replace function public.guest_rsvp(p_token uuid, p_status text)
 returns jsonb language plpgsql security definer set search_path to '' as $function$
declare gi record;
begin
  if p_status not in ('going', 'maybe', 'not_going') then return jsonb_build_object('ok', false, 'why', 'status'); end if;
  select g.id, e.rsvp_open, e.cancelled, e.starts_at, e.ends_at into gi
  from public.guest_invites g join public.events e on e.id = g.event_id where g.link_token = p_token;
  if gi.id is null then return jsonb_build_object('ok', false, 'why', 'not_found'); end if;
  if not coalesce(gi.rsvp_open, true) or coalesce(gi.cancelled, false) or coalesce(gi.ends_at, gi.starts_at + interval '3 hours') < now() then
    return jsonb_build_object('ok', false, 'why', 'closed');
  end if;
  update public.guest_invites set rsvp = p_status, rsvp_at = now(), clicked_at = coalesce(clicked_at, now()) where id = gi.id;
  return public.guest_invite_view(p_token) || jsonb_build_object('ok', true);
end $function$;

-- A click on either kind of invite link
create or replace function public.invite_clicked(p_token uuid)
 returns uuid language plpgsql security definer set search_path to 'public' as $function$
declare ev uuid;
begin
  update public.event_invites set clicked_at = coalesce(clicked_at, now()) where link_token = p_token returning event_id into ev;
  if ev is null then
    update public.guest_invites set clicked_at = coalesce(clicked_at, now()) where link_token = p_token returning event_id into ev;
  end if;
  return ev;
end $function$;

-- The host's invite list and numbers: guests included, by name only
create or replace function public.event_invite_people(p_event uuid)
 returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select case when private.can_manage_event(p_event) then coalesce(jsonb_agg(x.j order by lower(x.sortname)), '[]'::jsonb) end
  from (
    select coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '') as sortname, jsonb_build_object(
      'profile_id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'handle', p.handle,
      'avatar_path', p.avatar_path, 'invited_at', i.created_at,
      'emailed_at', i.emailed_at, 'delivered_at', i.delivered_at, 'opened_at', i.opened_at, 'open_count', i.open_count,
      'clicked_at', i.clicked_at, 'bounced', i.bounced_at is not null, 'app_opened_at', i.app_opened_at,
      'rsvp', r.status) as j
    from public.event_invites i join public.profiles p on p.id = i.profile_id
    left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
    where i.event_id = p_event
    union all
    select o.name, jsonb_build_object(
      'guest', true, 'guest_id', gi.id, 'name', o.name, 'invited_at', gi.created_at,
      'emailed_at', gi.emailed_at, 'delivered_at', gi.delivered_at, 'opened_at', gi.opened_at, 'open_count', gi.open_count,
      'clicked_at', gi.clicked_at, 'bounced', gi.bounced_at is not null, 'rsvp', gi.rsvp)
    from public.guest_invites gi join public.offline_contacts o on o.id = gi.offline_id
    where gi.event_id = p_event) x;
$function$;

create or replace function public.event_invite_stats(p_event uuid)
 returns jsonb language sql stable security definer set search_path to 'public' as $function$
  with a as (
    select i.emailed_at, i.delivered_at, i.opened_at, i.clicked_at, i.app_opened_at, i.bounced_at, r.status as rsvp
    from public.event_invites i left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
    where i.event_id = p_event
    union all
    select gi.emailed_at, gi.delivered_at, gi.opened_at, gi.clicked_at, null, gi.bounced_at, gi.rsvp
    from public.guest_invites gi where gi.event_id = p_event)
  select case when private.can_manage_event(p_event) then jsonb_build_object(
    'invited', count(*),
    'emailed', count(a.emailed_at),
    'delivered', count(a.delivered_at),
    'opened', count(a.opened_at),
    'clicked', count(a.clicked_at),
    'opened_in_app', count(a.app_opened_at),
    'bounced', count(a.bounced_at),
    'going', count(*) filter (where a.rsvp = 'going'),
    'maybe', count(*) filter (where a.rsvp = 'maybe'),
    'not_going', count(*) filter (where a.rsvp = 'not_going')) end
  from a;
$function$;

-- 5. Who brought them in, if they join from the invite
alter table public.signups add column if not exists src_invite uuid;
alter table public.signups add column if not exists guest_invite_id uuid references public.guest_invites(id) on delete set null;
create index if not exists signups_guest_invite_idx on public.signups (guest_invite_id) where guest_invite_id is not null;
grant insert (src_invite) on public.signups to anon;
alter table public.signups drop constraint signups_came_via_check;
alter table public.signups add constraint signups_came_via_check
  check (came_via in ('share', 'card', 'event', 'event_invite', 'invite_link', 'news_wire', 'website'));

create or replace function private.signups_source()
 returns trigger language plpgsql security definer set search_path to 'public' as $function$
declare c record; s record; e record; gv record; inviter uuid; ws uuid; wp uuid;
begin
  new.card_id := null; new.share_id := null; new.event_id := null; new.brought_by := null; new.came_via := 'website';
  new.wire_sender_id := null; new.wire_promo_id := null; new.guest_invite_id := null;
  if new.src_card_code is not null then
    select id, profile_id into c from public.cards where code = new.src_card_code;
    if c.id is not null then
      new.card_id := c.id; new.brought_by := c.profile_id; new.came_via := 'card';
      if new.src_tag is not null then
        select id, sharer_id into s from public.card_shares where card_id = c.id and tag = new.src_tag limit 1;
        if s.id is not null then new.share_id := s.id; new.brought_by := coalesce(s.sharer_id, c.profile_id); new.came_via := 'share'; end if;
      end if;
    end if;
  end if;
  if new.src_event is not null then
    select id, host_id into e from public.events where id = new.src_event;
    if e.id is not null then
      new.event_id := e.id;
      if new.came_via = 'website' then new.brought_by := e.host_id; new.came_via := 'event'; end if;
    end if;
  end if;
  -- a personal invite to an event (someone not on the app, invited from a group or Contacts) says the most
  if new.src_invite is not null then
    select gi.id, gi.event_id, gi.invited_by into gv from public.guest_invites gi where gi.link_token = new.src_invite;
    if gv.id is not null then
      new.guest_invite_id := gv.id; new.event_id := gv.event_id; new.came_via := 'event_invite';
      new.brought_by := coalesce(gv.invited_by, new.brought_by);
    end if;
  end if;
  if new.came_via = 'website' and nullif(trim(new.invite_code), '') is not null then
    select id into inviter from public.profiles where lower(handle) = lower(regexp_replace(trim(new.invite_code), '^@', ''));
    if inviter is not null then new.brought_by := inviter; new.came_via := 'invite_link'; end if;
  end if;
  -- the News wire: a sender, and one of that sender's promos
  if new.src_wire_sender is not null then
    select id into ws from public.wire_senders where id = new.src_wire_sender;
    if ws is not null then
      new.wire_sender_id := ws;
      if new.src_wire_promo is not null then
        select id into wp from public.wire_promos where id = new.src_wire_promo and sender_id = ws;
        new.wire_promo_id := wp;
      end if;
      if new.came_via = 'website' then new.came_via := 'news_wire'; end if;
    end if;
  end if;
  return new;
end $function$;

-- 6. Contacts shows the groups your own contacts are in, and the group filter finds them
-- (my_contacts_table, as in my_contacts_table.sql, with group_members matched on either kind)
create or replace function public.my_contacts_table(p_kind text default 'all', p_q text default null, p_filters jsonb default '{}'::jsonb,
  p_sort text default 'name', p_dir text default 'asc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  uid uuid := auth.uid();
  words text[];
  n int := least(greatest(coalesce(p_limit, 50), 1), 500);
  o int := greatest(coalesce(p_offset, 0), 0);
  f_city text := nullif(trim(p_filters ->> 'city'), '');
  f_group uuid := case when (p_filters ->> 'group') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'group')::uuid end;
  f_event uuid := case when (p_filters ->> 'event') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'event')::uuid end;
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
      case when m.connected then null when m.pending and m.sent then 'sent' when m.pending then 'received' end as request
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
      o.company, null, o.email, false, null, null, o.created_at, null
    from offline_contacts o where o.owner = uid),
  searched as (
    select * from people x
    where coalesce(array_length(words, 1), 0) = 0
       or (case when x.kind <> 'not_on_app' then
             concat_ws(' ', (select s.txt from private.search_text s where s.kind = 'profile' and s.key = x.id),
                            (select s.txt from private.search_text s where s.kind = 'note' and s.key = x.id and s.owner = uid))
           else (select s.txt from private.search_text s where s.kind = 'offline' and s.key = x.id and s.owner = uid) end) like all (words)),
  filtered as (
    select * from searched x
    where (f_city is null or lower(x.city) = lower(f_city))
      and (f_group is null or exists (select 1 from group_members gm join groups g on g.id = gm.group_id
                                      where gm.group_id = f_group and g.owner = uid and (gm.profile_id = x.id or gm.offline_id = x.id)))
      and (f_event is null or exists (select 1 from met_at m where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id)
                                      and (m.event_id = f_event or m.log_event_id = f_event)))),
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
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
                   from group_members gm join groups g on g.id = gm.group_id
                   where (gm.profile_id = x.id or gm.offline_id = x.id) and g.owner = uid and g.business_id is null),
        'met', (select jsonb_agg(jsonb_build_object('kind', case when m.event_id is not null then 'event' else 'log' end,
                  'id', coalesce(m.event_id, m.log_event_id), 'title', coalesce(e.title, l.name), 'translations', e.translations,
                  'on', coalesce(e.starts_at::date, l.happened_on))
                  order by coalesce(e.starts_at, l.happened_on::timestamptz, m.created_at))
                from met_at m left join events e on e.id = m.event_id left join my_log_events l on l.id = m.log_event_id and l.owner = uid
                where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id) and coalesce(e.id, l.id) is not null))
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
                          from groups g where g.owner = uid and g.business_id is null), '[]'::jsonb))
  ) into res;
  return res;
end $$;

-- 7. Grants: the new tables have none for members or strangers; functions as below
revoke all on function public.guest_invite_emails_due(integer) from public, anon, authenticated;
revoke all on function public.guest_invite_email_sent(uuid, text) from public, anon, authenticated;
revoke all on function public.guest_invite_email_retry(uuid) from public, anon, authenticated;
grant execute on function public.guest_invite_emails_due(integer) to service_role;
grant execute on function public.guest_invite_email_sent(uuid, text) to service_role;
grant execute on function public.guest_invite_email_retry(uuid) to service_role;
revoke all on function public.guest_invite_view(uuid) from public;
revoke all on function public.guest_rsvp(uuid, text) from public;
grant execute on function public.guest_invite_view(uuid) to anon, authenticated;
grant execute on function public.guest_rsvp(uuid, text) to anon, authenticated;
grant execute on function public.email_stop(uuid) to service_role;
