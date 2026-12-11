-- Batch 2 (My businesses), tickets 12, 13 and 14, database side: business contacts and business notes.
-- Spec: vault App/Tickets/contacts-groups-businesses/spec.md, "Rules that change in the database".
--
-- What changes
--   * business_contacts (new): the stored record of a person a teammate added to a business: the business, the person
--     (a member, or for someone not on the app a copy of their name and email, plus a pointer to the adder's own contact
--     that goes null if that contact is deleted), how (`how`), who added them, when, through which group, and when and
--     by whom they were removed. At most one live row per business and person. Removal is recorded, never erased. If the
--     adder's account goes, the row stays (added_by null); if the person's account goes, their rows go.
--     how = 'group': put in a business group by a teammate (gives the "added" link).
--     how = 'guest': someone not on the app known only through a guest invite to one of its events, stored when the first
--       business note is written about them (name copied, never the email; added_by the note's writer). It gives no
--       "added" link, admins don't remove it, and it keeps the person's name and notes on the list if the inviter later
--       deletes their own contact. If a teammate later adds the same contact through a group, the row becomes 'group'.
--   * Backfill: everyone already in a business group gets a 'group' row (who put them in, when, which group: the earliest
--     per business and person), through private.business_contacts_backfill(), kept so the rolled-back test can run it.
--   * business_notes (new): a business's dated notes on one of its contacts (a member, or a business_contacts row for
--     someone not on the app), with the author. Up to 2,000 characters. The author's account going leaves the note with
--     no name; the person's account going, or the person removing themselves from the business, deletes the notes about
--     them. While someone has taken themselves out (group_optouts), no new notes about them.
--   * Neither table has any grant for members or strangers, and RLS is on with no policies: everything goes through the
--     functions below.
--   * group_add / group_add_filtered: putting people in a BUSINESS group makes each a business contact (added_by the
--     caller, via_group the group) unless they already have a live stored row. Your own contacts who aren't on the app
--     become business contacts (name and email only) but don't go in the group: business groups hold members only, as
--     before. The return value is unchanged: how many members went in the group (contacts not on the app are recorded,
--     not counted). Who is refused is silently skipped, as today: people who took themselves out, and people whose switch
--     "Let businesses I'm linked to add me" is off unless they follow the business. Personal groups: unchanged.
--   * group_pool: for a business, also takes its live business contacts and guests who RSVPed maybe, so the team can put
--     anyone on the Business contacts list in a group or invite them. The switch and "took themselves out" still apply.
--     TIGHTENED on purpose: a business's guests now count only from events not cancelled, and an anonymous RSVP only for
--     someone who can manage that event (private.can_manage_event: the host, the business's admins, organizers), exactly
--     as the list reads them. Before, any teammate could put an anonymous guest in a group. Personal groups: unchanged.
--   * leave_business_groups (the member removing themselves): also marks their stored row removed by themselves and
--     deletes the business's notes about them.
--   * group_remove / group_drop: unchanged. Taking someone out of a group (or deleting it) leaves them a business contact.
--   * Fix found on the way (account deletion): group_members_offline_check (groups_all_kinds.sql) fired on every update,
--     so deleting an account whose personal group held one of their own contacts not on the app failed: the cascade sets
--     group_members.added_by to null after the group or the contact is already gone, and the check then raised 'only your
--     own contacts, in your own groups'. The trigger now fires only when group_id or offline_id is written. The rule it
--     enforces is unchanged.
--
-- Who counts as a guest: a member who RSVPed going or maybe, or was checked in, at one of the business's events that
-- wasn't cancelled. RSVPs are read the way the event page already reads them: a public RSVP always, an anonymous one
-- only if the caller can manage that event (private.can_manage_event). Someone not on the app counts as a guest if they
-- answered going or maybe to a guest invite (guest_invites) to one of its events, and only for a caller who can manage
-- that event (the same rule as event_invite_people); the team sees their name only, never the inviter's copy of their
-- email, since the inviter never shared it with the business. Once a note is written about them they have a 'guest' row,
-- which the whole team sees (name only), so the team can read the notes. Today can_manage_event means the host, an
-- admin of the business or an organizer: non-admin team see public RSVPs only.
--
-- ---------------------------------------------------------------------------------------------------------------------
-- CONTRACT for the screens (each function needs a signed-in member; strangers can't call any of them)
--
-- business_contacts_table(p_business uuid, p_q text = null, p_filters jsonb = '{}', p_sort text = 'name',
--                         p_dir text = 'asc', p_limit int = 50, p_offset int = 0) returns jsonb
--   Admins and team of the business only. Anyone else: an error, SQLSTATE 42501, message 'not allowed' (never an empty
--   list), so the screen can tell "no access" from "no contacts". A business's contacts are other people: the caller is
--   never in the rows, counts, total or facets, even if they follow the business or came to its events.
--   p_filters: {"link": "follower"|"guest"|"added"|"not_on_app", "city": text, "role": text, "group": uuid}, all optional,
--   all combined. "group" is one of this business's groups. p_q: every word must match (names, handle, company, roles,
--   city for members; name and the shown email for people not on the app).
--   p_sort: 'name' | 'city' | 'role' | 'since' | 'notes'; p_dir: 'asc' | 'desc'. p_limit at most 500.
--   {
--     "counts": {"all": 12, "follower": 5, "guest": 7, "added": 3, "not_on_app": 2},   -- after q/city/role/group, before link
--     "total": 5,                                                                      -- after the link filter too
--     "rows": [{
--       "id": uuid,                  -- member: their profile id. Not on the app: the business_contacts id, or for a guest
--                                    --   known only through an event invite (no note yet), the inviter's contact id.
--                                    --   Pass it as p_person. It can change from the second to the first after a note.
--       "kind": "member" | "not_on_app",
--       "handle": text|null, "first_name": text|null, "last_name": text|null, "name": text, "aka": text|null,
--       "roles": text|null, "city": text|null, "avatar_path": text|null,
--       "business": text|null, "business_handle": text|null,      -- where a member works (first business link)
--       "email": text|null,          -- member: only if they show it on their card. Not on the app: the copy on a live
--                                    --   row a teammate added; null for a guest-only or removed row
--       "email_hidden": boolean,     -- true when there's an email we won't show (or none to show)
--       "since": timestamptz,        -- earliest link: follow, event start, or added
--       "links": [                   -- in this order, each present only if it applies
--         {"type": "follower", "since": timestamptz},
--         {"type": "guest", "events": 2, "last_event": {"id": uuid, "title": text, "translations": jsonb|null,
--                                                      "starts_at": timestamptz, "timezone": text}|null},
--                                    -- events 0 and last_event null: a noted guest whose invite has since gone
--         {"type": "added", "by_id": uuid|null, "by_name": text|null, "at": timestamptz,
--          "via_group": {"id": uuid, "name": text}|null},             -- by_name null once the adder's account is gone
--         {"type": "not_on_app"}],
--       "groups": [{"id": uuid, "name": text}] | null,               -- this business's groups they're in
--       "notes": 0,                  -- how many business notes; never their text. For someone not on the app this
--                                    --   counts notes on every row this business has had for them (see below)
--       "left": boolean,             -- they took themselves out of this business (no new notes, can't be added)
--       "can_add": boolean           -- can go in this business's groups: false if left, if their switch is off and they
--                                    --   don't follow, or if they're not on the app
--     }],
--     "facets": {"cities": [text], "roles": [text], "groups": [{"id": uuid, "name": text}]}
--   }
--   Never in the output: phone numbers, how-we-met, anyone's own notes, a teammate's private contact details.
--
-- business_contact_remove(p_business uuid, p_person uuid) returns jsonb   -- admins of the business only, else 42501
--   Marks their live stored row removed (removed_at, removed_by) and takes a member out of the business's groups. Their
--   business notes stay. A follower or guest still shows through that link. A 'guest' row (made for a note) is never
--   removed this way ("removed": false).  -> {"removed": boolean, "groups": int}
--
-- business_notes_list(p_business uuid, p_person uuid) returns jsonb       -- admins and team only, else 42501
--   The person a note is about never reads it, even on the business's team: p_person = the caller is 42501 'not allowed'.
--   [{"id": uuid, "noted_on": date, "body": text, "author_id": uuid|null, "author_name": text|null,
--     "created_at": timestamptz, "can_delete": boolean}]   newest noted_on first
--   For someone not on the app, the notes on every business_contacts row THIS business has had for the same person (the
--   same offline_id, or the same email, lowercased, where there is one), so notes written before an admin took them off
--   the list still show after a teammate adds them again. Never across businesses.
--
-- business_note_add(p_business uuid, p_person uuid, p_body text, p_noted_on date = null) returns jsonb
--   Admins and team only (42501); never about yourself (p_person = the caller: 42501 'not allowed'). p_person must be on
--   the business's list as the caller sees it (else 'not a business contact', SQLSTATE P0002); not someone who took
--   themselves out (else 'left the business', P0001). Body 1 to 2,000 characters after trimming (else 'note length',
--   22023). p_noted_on defaults to today; a date later than today is refused ('note date', 22023). Returns the new note
--   in the list shape above. A guest known only through an invite gets a 'guest' row first, so their row id changes.
--
-- business_note_delete(p_note uuid) returns boolean   -- its author, or an admin of the business; else 42501
--   Never a note about the caller, even for an admin (42501 'not allowed', the same as a note that doesn't exist).
-- ---------------------------------------------------------------------------------------------------------------------

-- 1. Tables
create table if not exists public.business_contacts (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  member_id uuid references public.profiles(id) on delete cascade,
  offline_id uuid references public.offline_contacts(id) on delete set null,
  name text check (length(name) <= 200),
  email text check (length(email) <= 320),
  how text not null default 'group' check (how in ('group', 'guest')),
  added_by uuid references public.profiles(id) on delete set null,
  added_at timestamptz not null default now(),
  via_group uuid references public.groups(id) on delete set null,
  removed_at timestamptz,
  removed_by uuid references public.profiles(id) on delete set null,
  -- a member, or someone not on the app with at least a name; a member row never carries a copy of anything; a guest
  -- row is someone not on the app and never holds an email
  check (case when member_id is not null then name is null and email is null and offline_id is null and how = 'group'
              else nullif(trim(name), '') is not null end),
  check (how <> 'guest' or email is null),
  check ((removed_at is null) or (removed_at >= added_at))
);
create unique index if not exists business_contacts_live_member on public.business_contacts (business_id, member_id)
  where member_id is not null and removed_at is null;
create unique index if not exists business_contacts_live_offline on public.business_contacts (business_id, offline_id)
  where offline_id is not null and removed_at is null;
create unique index if not exists business_contacts_live_email on public.business_contacts (business_id, lower(email))
  where member_id is null and email is not null and removed_at is null;
create index if not exists business_contacts_business_idx on public.business_contacts (business_id);
create index if not exists business_contacts_member_idx on public.business_contacts (member_id) where member_id is not null;
create index if not exists business_contacts_offline_idx on public.business_contacts (offline_id) where offline_id is not null;
create index if not exists business_contacts_added_by_idx on public.business_contacts (added_by);
create index if not exists business_contacts_removed_by_idx on public.business_contacts (removed_by) where removed_by is not null;
create index if not exists business_contacts_via_group_idx on public.business_contacts (via_group) where via_group is not null;

create table if not exists public.business_notes (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  member_id uuid references public.profiles(id) on delete cascade,
  contact_id uuid references public.business_contacts(id) on delete cascade,
  author uuid references public.profiles(id) on delete set null,
  body text not null check (length(trim(body)) between 1 and 2000),
  noted_on date not null default current_date,
  created_at timestamptz not null default now(),
  check (num_nonnulls(member_id, contact_id) = 1)
);
create index if not exists business_notes_business_member_idx on public.business_notes (business_id, member_id);
create index if not exists business_notes_member_idx on public.business_notes (member_id) where member_id is not null;
create index if not exists business_notes_contact_idx on public.business_notes (contact_id) where contact_id is not null;
create index if not exists business_notes_author_idx on public.business_notes (author);

alter table public.business_contacts enable row level security;
alter table public.business_notes enable row level security;
-- no policies and no grants: members and strangers can't read or write either table
revoke all on table public.business_contacts, public.business_notes from public, anon, authenticated;

-- 1b. Every row this business has had for the same person not on the app as row p_contact (itself included): the same
--     offline_id, or the same email (lowercased) where there is one, so the adder deleting their own contact (offline_id
--     going null) doesn't split them. Strictly inside the one business.
create or replace function private.business_contact_same(p_business uuid, p_contact uuid) returns setof uuid
language sql stable security definer set search_path to '' as $$
  select d.id
  from public.business_contacts c
  join public.business_contacts d
    on d.business_id = c.business_id and d.member_id is null
   and (d.id = c.id
        or (c.offline_id is not null and d.offline_id = c.offline_id)
        or (c.email is not null and d.email is not null and lower(d.email) = lower(c.email)))
  where c.id = p_contact and c.business_id = p_business and c.member_id is null;
$$;
revoke all on function private.business_contact_same(uuid, uuid) from public, anon, authenticated;

-- 2. Everyone on a business's list, one line per link, as the signed-in caller may see it. Callers check staff first.
--    person: the member's id; for someone not on the app, their stored row (live, else the latest removed one), else the
--    inviter's contact id from the guest invite. Links: follower, guest (RSVPs and guest invites as the caller may see
--    them, plus live 'guest' rows), added (live 'group' rows).
create or replace function private.business_contact_links(p_business uuid)
returns table (person uuid, member_id uuid, contact_id uuid, offline_id uuid, link text, since timestamptz,
               event_id uuid)
language sql stable security definer set search_path to '' as $$
  with managed as (
    select e.id from public.events e
    where e.business_id = p_business and not coalesce(e.cancelled, false) and private.can_manage_event(e.id)),
  stored_off as (
    select distinct on (c.offline_id) c.id, c.offline_id from public.business_contacts c
    where c.business_id = p_business and c.member_id is null and c.offline_id is not null
    order by c.offline_id, (c.removed_at is null) desc, c.added_at desc)
  select f.profile_id, f.profile_id, null::uuid, null::uuid, 'follower'::text, f.created_at, null::uuid
  from public.business_follows f where f.business_id = p_business
  union all
  select r.profile_id, r.profile_id, null, null, 'guest', e.starts_at, e.id
  from public.rsvps r join public.events e on e.id = r.event_id
  where e.business_id = p_business and not coalesce(e.cancelled, false)
    and (r.status in ('going', 'maybe') or r.checked_in_at is not null)
    and (r.visibility = 'public' or e.id in (select m.id from managed m))
  union all
  select coalesce(c.member_id, c.id), c.member_id, c.id, c.offline_id, 'added', c.added_at, null
  from public.business_contacts c where c.business_id = p_business and c.removed_at is null and c.how = 'group'
  union all
  select c.id, null, c.id, c.offline_id, 'guest', c.added_at, null
  from public.business_contacts c where c.business_id = p_business and c.removed_at is null and c.how = 'guest'
  union all
  select coalesce(so.id, gi.offline_id), null, so.id, gi.offline_id, 'guest', e.starts_at, e.id
  from public.guest_invites gi join public.events e on e.id = gi.event_id
  left join stored_off so on so.offline_id = gi.offline_id
  where e.id in (select m.id from managed m) and gi.rsvp in ('going', 'maybe');
$$;
revoke all on function private.business_contact_links(uuid) from public, anon, authenticated;

-- 3. The Business contacts table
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
      case when coalesce((pp.card_shows ->> 'email')::boolean, false) then u.email::text end as email,
      not coalesce((pp.card_shows ->> 'email')::boolean, false) as email_hidden,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business) as has_left,
      not exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business)
        and (x.follower or coalesce(pp.business_groups, true)) as can_add,
      private.role_terms(variadic array_prepend(p.roles, array(select w.title from public.work_emails w where w.profile_id = p.id))) as role_terms,
      (select s.txt from private.search_text s where s.kind = 'profile' and s.key = p.id) as txt
    from per x
    join public.profiles p on p.id = x.member_id and p.deleting_at is null and not p.backoffice
    join auth.users u on u.id = p.id
    left join public.profile_private pp on pp.id = p.id
    left join lateral (
      select b.name, b.handle from public.work_emails w join public.businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true
    union all
    -- name and email from a stored row only while it's live (email only on a row a teammate added); otherwise the name
    -- from the guest invite's contact and no email
    select x.person, 'not_on_app', null, null, null, v.nm, null, null, null, null, null, null,
      v.em, v.em is null,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      false, false,
      '{}'::text[], private.search_norm(v.nm, v.em)
    from per x
    left join public.business_contacts c on c.id = x.contact_id
    left join public.offline_contacts oc on oc.id = x.offline_id
    cross join lateral (select case when c.id is not null and c.removed_at is null then c.name else oc.name end as nm,
                               case when c.removed_at is null and c.how = 'group' then c.email end as em) v
    where x.member_id is null and nullif(trim(v.nm), '') is not null),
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
    where f_link is null
       or (f_link = 'follower' and x.follower) or (f_link = 'guest' and x.guest)
       or (f_link = 'added' and x.added) or (f_link = 'not_on_app' and x.kind = 'not_on_app')),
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
      'not_on_app', (select count(*) from filtered where kind = 'not_on_app')),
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
                    'at', c.added_at,
                    'via_group', case when g.id is not null then jsonb_build_object('id', g.id, 'name', g.name) end)
                  from public.business_contacts c
                  left join public.profiles ap on ap.id = c.added_by and ap.deleting_at is null
                  left join public.groups g on g.id = c.via_group
                  where c.id = x.contact_id) end),
            (4, case when x.kind = 'not_on_app' then jsonb_build_object('type', 'not_on_app') end)) z(k, v)
          where z.v is not null),
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name, g.id)
                   from public.group_members gm join public.groups g on g.id = gm.group_id
                   where gm.profile_id = x.id and g.business_id = p_business),
        'notes', x.notes, 'left', x.has_left, 'can_add', x.can_add)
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

-- 4. Who may go in a group (as in groups_all_kinds.sql). Personal groups: unchanged. A business also takes its live
--    stored contacts and guests who RSVPed maybe; the switch and "took themselves out" still apply to everyone.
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
    where b is not null and e.business_id = b and not coalesce(e.cancelled, false)
      and (r.status in ('going', 'maybe') or r.checked_in_at is not null)
      and (r.visibility = 'public' or private.can_manage_event(e.id))),
  biz_contacts as (
    select c.member_id as pid from public.business_contacts c
    where b is not null and c.business_id = b and c.member_id is not null and c.removed_at is null),
  followers as (select f.profile_id as pid from public.business_follows f where b is not null and f.business_id = b),
  raw as (
    select pid, true as follows from followers
    union all select pid, false from contacts
    union all select pid, false from on_app
    union all select pid, false from my_guests
    union all select pid, false from biz_guests
    union all select pid, false from biz_contacts)
  select distinct r.pid
  from raw r join public.profiles p on p.id = r.pid and p.deleting_at is null and not p.backoffice, me
  where r.pid <> me.uid
    and (b is null and me.uid is not null
         or (b is not null and private.is_business_staff(b)
             and not exists (select 1 from public.group_optouts o where o.profile_id = r.pid and o.business_id = b)
             and (r.follows or coalesce((select pp.business_groups from public.profile_private pp where pp.id = r.pid), true))));
$function$;

-- 5. Recording business contacts when a teammate adds people to a business group
create or replace function private.business_contacts_record(p_business uuid, p_group uuid, p_members uuid[], p_offline uuid[])
returns int language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); m int := 0;
begin
  insert into public.business_contacts (business_id, member_id, how, added_by, via_group)
  select distinct p_business, x, 'group', uid, p_group from unnest(coalesce(p_members, '{}')) x
  where not exists (select 1 from public.business_contacts c where c.business_id = p_business and c.member_id = x and c.removed_at is null)
  on conflict do nothing;
  -- the adder's own contacts not on the app: a copy of the name and email, never phone, notes or anything else.
  -- A 'guest' row for the same contact (made for a note) becomes the 'group' row.
  update public.business_contacts c
  set how = 'group', email = left(nullif(trim(oc.email), ''), 320), added_by = uid, added_at = now(), via_group = p_group
  from public.offline_contacts oc
  where oc.id = c.offline_id and oc.owner = uid and oc.id = any(coalesce(p_offline, '{}'))
    and c.business_id = p_business and c.how = 'guest' and c.removed_at is null
    and not exists (select 1 from public.business_contacts d
                    where d.business_id = p_business and d.id <> c.id and d.member_id is null and d.removed_at is null
                      and d.email is not null and lower(d.email) = lower(nullif(trim(oc.email), '')));
  get diagnostics m = row_count;
  insert into public.business_contacts (business_id, offline_id, name, email, how, added_by, via_group)
  select p_business, oc.id, left(coalesce(nullif(trim(oc.name), ''), trim(oc.email)), 200), left(nullif(trim(oc.email), ''), 320),
         'group', uid, p_group
  from public.offline_contacts oc
  where oc.id = any(coalesce(p_offline, '{}')) and oc.owner = uid
    and coalesce(nullif(trim(oc.name), ''), nullif(trim(oc.email), '')) is not null
    and not exists (select 1 from public.business_contacts c
                    where c.business_id = p_business and c.member_id is null and c.removed_at is null
                      and (c.offline_id = oc.id or (c.email is not null and lower(c.email) = lower(nullif(trim(oc.email), '')))))
  order by oc.created_at
  on conflict do nothing;
  return m;
end $$;
revoke all on function private.business_contacts_record(uuid, uuid, uuid[], uuid[]) from public, anon, authenticated;

create or replace function public.group_add(p_group uuid, p_ids uuid[])
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare b uuid; own uuid; n int; m int := 0; added uuid[];
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id, owner into b, own from public.groups where id = p_group;
  with ins as (
    insert into public.group_members (group_id, profile_id, added_by)
    select p_group, x, auth.uid() from unnest(p_ids) x where x in (select profile_id from private.group_pool(b))
    on conflict do nothing
    returning profile_id)
  select count(*), coalesce(array_agg(profile_id), '{}') into n, added from ins;
  if b is null and own = auth.uid() then
    insert into public.group_members (group_id, offline_id, added_by)
    select p_group, o.id, auth.uid() from public.offline_contacts o where o.id = any(p_ids) and o.owner = auth.uid()
    on conflict do nothing;
    get diagnostics m = row_count;
  elsif b is not null then
    -- everyone just put in the group becomes a business contact; your own contacts not on the app too (recorded, but
    -- not in the group and not counted: the return value stays "members put in the group")
    perform private.business_contacts_record(b, p_group, added, p_ids);
  end if;
  return n + m;
end $function$;

create or replace function public.group_add_filtered(p_group uuid, q text default null, p_role text default null, p_city text default null,
  p_event uuid default null, p_tags text[] default null, p_contact_tags text[] default null)
 returns integer language plpgsql security definer set search_path to 'public' as $function$
declare b uuid; own uuid; n int; m int := 0; added uuid[];
begin
  if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  select business_id, owner into b, own from public.groups where id = p_group;
  with ins as (
    insert into public.group_members (group_id, profile_id, added_by)
    select p_group, f.profile_id, auth.uid() from private.group_filter(b, q, p_role, p_city, p_event, p_tags, p_contact_tags) f
    on conflict do nothing
    returning profile_id)
  select count(*), coalesce(array_agg(profile_id), '{}') into n, added from ins;
  if b is null and own = auth.uid() then
    insert into public.group_members (group_id, offline_id, added_by)
    select p_group, f.offline_id, auth.uid() from private.group_filter_offline(b, q, p_role, p_city, p_event, p_tags, p_contact_tags) f
    on conflict do nothing;
    get diagnostics m = row_count;
  elsif b is not null then
    perform private.business_contacts_record(b, p_group, added, null);
  end if;
  return n + m;
end $function$;

-- 6. A member takes themselves out of a business (as in groups.sql), now also off its list, and its notes about them go
create or replace function public.leave_business_groups(p_business uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not signed in'; end if;
  insert into public.group_optouts (profile_id, business_id) values (uid, p_business) on conflict do nothing;
  delete from public.group_members gm using public.groups g
  where g.id = gm.group_id and g.business_id = p_business and gm.profile_id = uid;
  update public.business_contacts set removed_at = now(), removed_by = uid
  where business_id = p_business and member_id = uid and removed_at is null;
  delete from public.business_notes where business_id = p_business and member_id = uid;
end $$;

-- 7. An admin takes someone off the business's list
create or replace function public.business_contact_remove(p_business uuid, p_person uuid) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); n int; m int;
begin
  if uid is null or p_business is null or not private.is_biz_admin(p_business) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  update public.business_contacts set removed_at = now(), removed_by = uid
  where business_id = p_business and removed_at is null and how = 'group'
    and (member_id = p_person or (member_id is null and (id = p_person or offline_id = p_person)));
  get diagnostics n = row_count;
  delete from public.group_members gm using public.groups g
  where g.id = gm.group_id and g.business_id = p_business and gm.profile_id = p_person;
  get diagnostics m = row_count;
  return jsonb_build_object('removed', n > 0, 'groups', m);
end $$;

-- 8. Business notes
create or replace function private.business_note_json(n public.business_notes) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('id', n.id, 'noted_on', n.noted_on, 'body', n.body, 'author_id', n.author,
    'author_name', (select nullif(trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), '')
                    from public.profiles p where p.id = n.author and p.deleting_at is null),
    'created_at', n.created_at,
    'can_delete', coalesce(n.author = (select auth.uid()), false) or private.is_biz_admin(n.business_id));
$$;
revoke all on function private.business_note_json(public.business_notes) from public, anon, authenticated;

create or replace function public.business_notes_list(p_business uuid, p_person uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare res jsonb;
begin
  -- the person the notes are about never reads them, even on the team
  if (select auth.uid()) is null or p_business is null or not private.is_business_staff(p_business)
     or p_person = (select auth.uid()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(private.business_note_json(n) order by n.noted_on desc, n.created_at desc, n.id), '[]'::jsonb) into res
  from public.business_notes n
  where n.business_id = p_business
    and (n.member_id = p_person
         -- someone not on the app: notes on every row this business has had for them, asked for by a row's id or (a
         -- guest from before their first note) by the invite's contact id
         or n.contact_id in (select private.business_contact_same(p_business, c.id) from public.business_contacts c
                             where c.business_id = p_business and c.member_id is null
                               and (c.id = p_person or c.offline_id = p_person)));
  return res;
end $$;

create or replace function public.business_note_add(p_business uuid, p_person uuid, p_body text, p_noted_on date default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); b text := trim(coalesce(p_body, '')); l record; cid uuid; row_ public.business_notes;
begin
  if uid is null or p_business is null or not private.is_business_staff(p_business) or p_person = uid then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if length(b) not between 1 and 2000 then raise exception 'note length' using errcode = '22023'; end if;
  if p_noted_on > current_date then raise exception 'note date' using errcode = '22023'; end if;
  select x.member_id, x.contact_id, x.offline_id into l
  from private.business_contact_links(p_business) x
  where x.person = p_person or x.offline_id = p_person
  order by x.contact_id is null, x.member_id is null limit 1;
  if not found then raise exception 'not a business contact' using errcode = 'P0002'; end if;
  if l.member_id is not null
     and exists (select 1 from public.group_optouts o where o.profile_id = l.member_id and o.business_id = p_business) then
    raise exception 'left the business' using errcode = 'P0001';
  end if;
  cid := case when l.member_id is null then l.contact_id end;
  if l.member_id is null and cid is null then
    -- a guest known only through an invite: store them first (name only), so the note never hangs off the inviter's
    -- own contact
    insert into public.business_contacts (business_id, offline_id, name, how, added_by)
    select p_business, oc.id, left(trim(oc.name), 200), 'guest', uid
    from public.offline_contacts oc where oc.id = l.offline_id and nullif(trim(oc.name), '') is not null
    on conflict do nothing
    returning id into cid;
    if cid is null then
      select c.id into cid from public.business_contacts c
      where c.business_id = p_business and c.offline_id = l.offline_id and c.removed_at is null;
    end if;
    if cid is null then raise exception 'not a business contact' using errcode = 'P0002'; end if;
  end if;
  insert into public.business_notes (business_id, member_id, contact_id, author, body, noted_on)
  values (p_business, l.member_id, cid, uid, b, coalesce(p_noted_on, current_date))
  returning * into row_;
  return private.business_note_json(row_);
end $$;

create or replace function public.business_note_delete(p_note uuid) returns boolean
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); nb uuid; na uuid; nm uuid;
begin
  select business_id, author, member_id into nb, na, nm from public.business_notes where id = p_note;
  -- never a note about the caller, even for an admin: refused exactly like a note that isn't there
  if uid is null or nb is null or nm is not distinct from uid
     or not (private.is_business_staff(nb) and (na = uid or private.is_biz_admin(nb))) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  delete from public.business_notes where id = p_note;
  return true;
end $$;

-- 8b. Account deletion: the personal-group check runs only when the group or the contact is written, so the cascade's
--     "added_by set null" on a row whose group or contact is already being deleted no longer fails the deletion
drop trigger group_members_offline_check on public.group_members;
create trigger group_members_offline_check before insert or update of group_id, offline_id on public.group_members
  for each row execute function private.group_members_offline_check();

-- 9. Grants: members only for the functions they call; the helpers closed
revoke all on function public.business_contacts_table(uuid, text, jsonb, text, text, int, int) from public, anon;
grant execute on function public.business_contacts_table(uuid, text, jsonb, text, text, int, int) to authenticated;
revoke all on function public.business_contact_remove(uuid, uuid) from public, anon;
grant execute on function public.business_contact_remove(uuid, uuid) to authenticated;
revoke all on function public.business_notes_list(uuid, uuid) from public, anon;
grant execute on function public.business_notes_list(uuid, uuid) to authenticated;
revoke all on function public.business_note_add(uuid, uuid, text, date) from public, anon;
grant execute on function public.business_note_add(uuid, uuid, text, date) to authenticated;
revoke all on function public.business_note_delete(uuid) from public, anon;
grant execute on function public.business_note_delete(uuid) to authenticated;
-- replaced in place, so these keep their grants; said again so the file stands on its own
revoke all on function public.group_add(uuid, uuid[]), public.group_add_filtered(uuid, text, text, text, uuid, text[], text[]),
  public.leave_business_groups(uuid) from public, anon;
grant execute on function public.group_add(uuid, uuid[]), public.group_add_filtered(uuid, text, text, text, uuid, text[], text[]),
  public.leave_business_groups(uuid) to authenticated;

-- 10. Backfill: everyone already in a business group becomes a business contact, as if group_add had recorded them:
--     who put them in, when and which group (the earliest per business and person). Anyone with a live row is skipped.
--     Kept (closed to members) so the rolled-back test can run it again; running it twice changes nothing.
create or replace function private.business_contacts_backfill() returns int
language plpgsql security definer set search_path to '' as $$
declare n int;
begin
  insert into public.business_contacts (business_id, member_id, how, added_by, added_at, via_group)
  select distinct on (g.business_id, gm.profile_id) g.business_id, gm.profile_id, 'group', gm.added_by, gm.added_at, g.id
  from public.group_members gm join public.groups g on g.id = gm.group_id
  where g.business_id is not null and gm.profile_id is not null
    and not exists (select 1 from public.business_contacts c
                    where c.business_id = g.business_id and c.member_id = gm.profile_id and c.removed_at is null)
  order by g.business_id, gm.profile_id, gm.added_at, g.id
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function private.business_contacts_backfill() from public, anon, authenticated;
do $bf$ begin perform private.business_contacts_backfill(); end $bf$;
