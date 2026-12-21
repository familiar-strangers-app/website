-- Review fixes, ticket 46: the guest list belongs to the event. A guest not on the app (a row of guest_invites) holds
-- their own name and email, so the inviter tidying their private contacts no longer touches the guest, their answer or
-- their emailed link.
--
-- Why: a guest invite pointed at the inviter's own contact (offline_id, not null, ON DELETE CASCADE) and read the name
-- and email from it. Deleting the contact took the guest, their answer and their link off the event and blanked which
-- invite brought them in if they had joined since (signups.guest_invite_id). Ticket 04's stopgap
-- (20261211233350_contact_delete_guest_guard.sql) refused that delete instead; it goes here.
--
-- What changes
--   1. guest_invites gets guest_name and guest_email (nullable, the contact's length limits; the email is stored
--      trimmed and lower-cased). Every existing row is copied from its contact. A new invite fills them when it is made
--      (invite_people_to_event); a row inserted any other way with neither filled takes them from its contact
--      (trigger guest_invites_fill), so nothing that inserts a guest the old way breaks. Later edits to the contact
--      don't reach the guest: the event keeps what was invited.
--   2. offline_id stays, as the record of which contact the invite came from: now nullable, and its foreign key is ON
--      DELETE SET NULL. Deleting the contact leaves the row (its id, answer, link token and email tracking).
--   3. One address, one place on an event's guest list: a unique index on (event_id, lower(guest_email)). A second
--      invite to an address already on the list (another of your contacts, or a teammate's) is skipped like a repeat
--      invite of the same contact. Contacts with no email are still skipped, as before. If any event already holds an
--      address twice, this file stops with nothing changed.
--   4. Readers take the guest from the row: the guest's invite page (guest_invite_view, and guest_rsvp through it), the
--      host's list (event_invite_people), the invite email queue (guest_invite_emails_due), and the business's contacts
--      (business_contacts_table's name for a guest; its "stopped" flag reads the invite's address). The email is never
--      added to anything a member or stranger reads: the host's list and the business's contacts still show a guest by
--      name only.
--   5. A business still knows a guest once the inviter's contact is gone. business_contacts gets guest_invite_id (the
--      invite a note's guest row was made from; existing rows are matched by their contact). private.business_contact_links
--      finds a guest by the contact while it's there (as before); after that by the stored row made from one of their
--      invites (that invite, or the address on it), else their earliest invite here stands for them. A note made for an
--      invite-only guest records the invite; business_notes_list finds notes by it too.
--   6. Account deletion (private.make_former_member) no longer keeps a deleting member's contact for a guest list (the
--      guest row has its own copy); a business contact or someone else's list still keeps it.
--   7. The stopgap goes: trigger offline_contacts_guest_guard and private.offline_contact_guest_guard().
--
-- What the app sees: deleting a contact who is a guest just works (no FS409). Every function keeps its name,
-- arguments and the keys it returns; invite_people_to_event counts a skipped address under 'already'. No grants:
-- members and strangers still read and write neither table.
-- Safe to run twice.

-- 1. The guest's own name and email --------------------------------------------------------------------------------
alter table public.guest_invites add column if not exists guest_name text
  constraint guest_invites_guest_name_check check (length(guest_name) between 1 and 160);
alter table public.guest_invites add column if not exists guest_email text
  constraint guest_invites_guest_email_check check (length(guest_email) <= 200);

update public.guest_invites gi
set guest_name = left(nullif(trim(o.name), ''), 160), guest_email = left(nullif(lower(trim(o.email)), ''), 200)
from public.offline_contacts o
where o.id = gi.offline_id and gi.guest_name is null and gi.guest_email is null;

-- 3. one address, one place on a list (checked before the index, so a clash stops here with a reason)
do $dupes$
declare n int;
begin
  select count(*) into n from (
    select 1 from public.guest_invites where guest_email is not null group by event_id, lower(guest_email) having count(*) > 1) d;
  if n > 0 then
    raise exception 'guest_list_event_owned: % address(es) are on one event''s guest list twice; nothing was changed', n;
  end if;
end $dupes$;
create unique index if not exists guest_invites_event_email_key on public.guest_invites (event_id, lower(guest_email));

-- 2. the contact is only where the invite came from
alter table public.guest_invites alter column offline_id drop not null;
do $fk$
declare k text;
  col int2 := (select attnum from pg_attribute where attrelid = 'public.guest_invites'::regclass and attname = 'offline_id');
begin
  for k in select conname from pg_constraint
           where conrelid = 'public.guest_invites'::regclass and contype = 'f' and conkey = array[col] and confdeltype <> 'n' loop
    execute format('alter table public.guest_invites drop constraint %I', k);
  end loop;
  if not exists (select 1 from pg_constraint where conrelid = 'public.guest_invites'::regclass and contype = 'f' and conkey = array[col]) then
    alter table public.guest_invites add constraint guest_invites_offline_id_fkey
      foreign key (offline_id) references public.offline_contacts(id) on delete set null;
  end if;
end $fk$;

-- a row inserted with neither name nor email takes them from its contact, once
create or replace function private.guest_invite_fill() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.guest_name is null and new.guest_email is null and new.offline_id is not null then
    select left(nullif(trim(o.name), ''), 160), left(nullif(lower(trim(o.email)), ''), 200)
      into new.guest_name, new.guest_email
    from public.offline_contacts o where o.id = new.offline_id;
  end if;
  return new;
end $$;
revoke all on function private.guest_invite_fill() from public, anon, authenticated;
create or replace trigger guest_invites_fill before insert on public.guest_invites
  for each row execute function private.guest_invite_fill();

-- 5. a business's stored row remembers the invite it was made from
alter table public.business_contacts add column if not exists guest_invite_id uuid
  references public.guest_invites(id) on delete set null;
create unique index if not exists business_contacts_guest_invite_key on public.business_contacts (guest_invite_id)
  where guest_invite_id is not null;
-- existing rows made from a contact who is a guest of one of the business's events: the latest such invite, one row
-- per invite (a live row first)
update public.business_contacts c set guest_invite_id = m.gid
from (
  select distinct on (g.gid) g.cid, g.gid
  from (
    select c2.id as cid, c2.removed_at, c2.added_at,
      (select gi.id from public.guest_invites gi join public.events e on e.id = gi.event_id
       where gi.offline_id = c2.offline_id and e.business_id = c2.business_id
       order by gi.created_at desc, gi.id limit 1) as gid
    from public.business_contacts c2
    where c2.member_id is null and c2.offline_id is not null and c2.guest_invite_id is null) g
  where g.gid is not null
    and not exists (select 1 from public.business_contacts d where d.guest_invite_id = g.gid)
  order by g.gid, (g.removed_at is null) desc, g.added_at desc) m
where c.id = m.cid;

-- 4. Readers ---------------------------------------------------------------------------------------------------------
-- The guest's invite page (as in 20261207071640_groups_all_kinds.sql; the name from the row)
create or replace function public.guest_invite_view(p_token uuid)
 returns jsonb language sql stable security definer set search_path to '' as $function$
  select jsonb_build_object(
    'event_id', gi.event_id,
    'first_name', split_part(trim(gi.guest_name), ' ', 1),
    'from_name', coalesce(private.person_name(gi.invited_by), (select name from public.businesses where id = gi.business_id)),
    'message', gi.message,
    'rsvp', gi.rsvp,
    'can_rsvp', coalesce(e.rsvp_open, true) and not coalesce(e.cancelled, false) and coalesce(e.ends_at, e.starts_at + interval '3 hours') > now(),
    'address', case when gi.rsvp in ('going', 'maybe') and not coalesce(e.cancelled, false) then e.address end,
    'description', e.description)
  from public.guest_invites gi join public.events e on e.id = gi.event_id
  where gi.link_token = p_token;
$function$;

-- The host's list (as in 20261213213819_details_with_connections.sql; a guest by the row's name, never the email)
create or replace function public.event_invite_people(p_event uuid)
 returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select case when private.can_manage_event(p_event) then coalesce(jsonb_agg(x.j order by lower(x.sortname)), '[]'::jsonb) end
  from (
    select coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '') as sortname, jsonb_build_object(
      'profile_id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'handle', case when private.sees_in_full(auth.uid(), p.id) then p.handle end,
      'avatar_path', p.avatar_path, 'invited_at', i.created_at,
      'emailed_at', i.emailed_at, 'delivered_at', i.delivered_at, 'opened_at', i.opened_at, 'open_count', i.open_count,
      'clicked_at', i.clicked_at, 'bounced', i.bounced_at is not null, 'app_opened_at', i.app_opened_at,
      'rsvp', r.status) as j
    from public.event_invites i join public.profiles p on p.id = i.profile_id
    left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
    where i.event_id = p_event
    union all
    select coalesce(gi.guest_name, ''), jsonb_build_object(
      'guest', true, 'guest_id', gi.id, 'name', gi.guest_name, 'invited_at', gi.created_at,
      'emailed_at', coalesce(gi.emailed_at, gi.email_held_at), 'delivered_at', coalesce(gi.delivered_at, gi.email_held_at),
      'opened_at', gi.opened_at, 'open_count', gi.open_count,
      'clicked_at', gi.clicked_at, 'bounced', gi.bounced_at is not null, 'rsvp', gi.rsvp)
    from public.guest_invites gi
    where gi.event_id = p_event) x;
$function$;

-- The invite email queue (as in 20261214195534_emails_retried_jobs_kept.sql; the address and name from the row)
create or replace function public.guest_invite_emails_due(lim integer default 40) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; sk text; sid uuid; em text; loc text; handed text[] := '{}';
begin
  for r in
    select gi.id, gi.event_id, gi.invited_by, gi.business_id, gi.message, gi.link_token,
           e.title, e.translations, e.starts_at, e.ends_at, e.timezone, e.venue, e.city, gi.guest_email as email, gi.guest_name as name
    from public.guest_invites gi
    join public.events e on e.id = gi.event_id
    where gi.emailed_at is null
      and (gi.email_checked_at is null or private.email_back('guest_invite', gi.id::text))
      and private.email_due_ok('guest_invite', gi.id::text)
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
    if sid is null then perform private.email_let_go('guest_invite', r.id::text); continue; end if;
    -- the one check: a member's address gets that member's own rules
    if not private.may_send(null, em, sk, sid, 'invites', 'email') then
      update public.guest_invites set email_held_at = now() where id = r.id;
      perform private.email_let_go('guest_invite', r.id::text);
      continue;
    end if;
    -- one email per address per event: skip if one went out already, or is going out in this run
    if (r.event_id::text || ' ' || em) = any(handed)
       or exists (select 1 from public.guest_invites x
                  where x.event_id = r.event_id and x.id <> r.id and x.emailed_at is not null and lower(trim(x.guest_email)) = em) then
      perform private.email_let_go('guest_invite', r.id::text);
      continue;
    end if;
    handed := handed || (r.event_id::text || ' ' || em);
    loc := coalesce((select p.locale from public.profiles p where p.id = r.invited_by), 'en');
    perform private.email_try('guest_invite', r.id::text);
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
end $$;

-- Inviting (as in 20261212060651_may_send_check.sql, with the list names of 20261218210000_lists_old_names_gone.sql):
-- the guest's name and email are written on the row, and an address already on this event's guest list is skipped
create or replace function public.invite_people_to_event(p_event uuid, p_list uuid default null, p_ids uuid[] default null,
  p_message text default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); eb uuid; cand uuid[]; msg text := nullif(left(trim(p_message), 1000), '');
  n int; v_already int; v_nl int; v_st int; v_un int; today int;
  m int; g_already int; g_lim int;
begin
  if uid is null or p_event is null or not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  if p_list is not null and not private.can_edit_list(p_list) then raise exception 'not allowed'; end if;
  select business_id into eb from public.events where id = p_event;
  cand := case when p_list is not null
               then array(select gm.profile_id from public.list_members gm where gm.list_id = p_list and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  with chk as (select * from private.invite_check(eb, cand)),
  fresh as (
    select c.profile_id from chk c
    where c.verdict = 'ok'
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = c.profile_id)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = c.profile_id)),
  ins as (
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, list_id, message)
    select p_event, f.profile_id, uid, eb, p_list, msg from fresh f
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from chk where verdict = 'ok') - (select count(*) from ins),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into n, v_already, v_nl, v_st, v_un;
  -- people not on the app: only your own contacts, with an email, at most 200 a day. Every address is invited; whether
  -- it's emailed is decided by the check when the email job runs, and the host is told nothing about any address. The
  -- guest's name and email are copied onto the event's list; an address already on it (from any contact) is skipped.
  select count(*) into today from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day';
  with cands as (
    select o.id, left(nullif(trim(o.name), ''), 160) as nm, left(lower(trim(o.email)), 200) as em, o.created_at
    from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null
      and case when p_list is not null then exists (select 1 from public.list_members gm where gm.list_id = p_list and gm.offline_id = o.id)
               else o.id = any(coalesce(p_ids, '{}')) end),
  judged as (
    select c.*, exists (select 1 from public.guest_invites gi where gi.event_id = p_event
                        and (gi.offline_id = c.id or lower(gi.guest_email) = c.em)) as already
    from cands c),
  ok_ as (select * from judged where not already order by created_at limit greatest(200 - today, 0)),
  ins as (
    insert into public.guest_invites (event_id, offline_id, guest_name, guest_email, invited_by, business_id, list_id, message)
    select p_event, k.id, k.nm, k.em, uid, eb, p_list, msg from ok_ k
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from judged where already) + (select count(*) from ok_) - (select count(*) from ins),
         (select count(*) from judged where not already) - (select count(*) from ok_)
  into m, g_already, g_lim;
  return jsonb_build_object('invited', n, 'guests', m, 'total', n + m, 'already', v_already + g_already,
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st, 'unavailable', v_un, 'daily_limit', g_lim));
end $$;

-- 5. A business's contacts ---------------------------------------------------------------------------------------------
-- (as in 20261209153442_directory_no_spam.sql, with the stored value 'list' of 20261218210000_lists_old_names_gone.sql;
-- only the last part, guests known through an invite, changes)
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
    order by c.offline_id, (c.removed_at is null) desc, c.added_at desc),
  -- stored rows made from a guest invite (a note's guest row), with the address on that invite
  stored_inv as (
    select c.id, c.guest_invite_id, lower(sg.guest_email) as em, c.removed_at, c.added_at
    from public.business_contacts c join public.guest_invites sg on sg.id = c.guest_invite_id
    where c.business_id = p_business and c.member_id is null),
  -- guests not on the app who said going or maybe to an event the caller runs. While the inviter's contact is there
  -- the guest is that contact, as before. Once it's gone: the stored row made from one of their invites (that invite,
  -- or the same address), else their earliest invite here, so one address is one person
  gx as (
    select gi.id, gi.offline_id, lower(gi.guest_email) as em, e.id as event_id, e.starts_at,
      first_value(gi.id) over (partition by gi.offline_id is null, coalesce(lower(gi.guest_email), gi.id::text)
                               order by gi.created_at, gi.id) as first_id
    from public.guest_invites gi join public.events e on e.id = gi.event_id
    where e.id in (select m.id from managed m) and gi.rsvp in ('going', 'maybe')),
  gk as (
    select gx.*, so.id as so_id,
      (select si.id from stored_inv si where si.guest_invite_id = gx.id or (gx.em is not null and si.em = gx.em)
       order by (si.removed_at is null) desc, si.added_at desc, si.id limit 1) as si_id
    from gx left join stored_off so on so.offline_id = gx.offline_id)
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
  from public.business_contacts c where c.business_id = p_business and c.removed_at is null and c.how in ('list', 'import')
  union all
  select c.id, null, c.id, c.offline_id, 'guest', c.added_at, null
  from public.business_contacts c where c.business_id = p_business and c.removed_at is null and c.how = 'guest'
  union all
  select case when gk.offline_id is not null then coalesce(gk.so_id, gk.offline_id) else coalesce(gk.si_id, gk.first_id) end,
         null, case when gk.offline_id is not null then gk.so_id else gk.si_id end, gk.offline_id, 'guest', gk.starts_at, gk.event_id
  from gk;
$$;

-- A note on a guest known only through an invite (as in 20261209021134_business_contacts_notes.sql, with the list names
-- of 20261218210000_lists_old_names_gone.sql): the stored row takes the name from the invite and remembers the invite
create or replace function public.business_note_add(p_business uuid, p_person uuid, p_body text, p_noted_on date default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); b text := trim(coalesce(p_body, '')); l record; cid uuid; gv record; row_ public.business_notes;
begin
  if uid is null or p_business is null or not private.is_business_staff(p_business) or p_person = uid then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if length(b) not between 1 and 2000 then raise exception 'note length' using errcode = '22023'; end if;
  if p_noted_on > current_date then raise exception 'note date' using errcode = '22023'; end if;
  select x.person, x.member_id, x.contact_id, x.offline_id into l
  from private.business_contact_links(p_business) x
  where x.person = p_person or x.offline_id = p_person
  order by x.contact_id is null, x.member_id is null limit 1;
  if not found then raise exception 'not a business contact' using errcode = 'P0002'; end if;
  if l.member_id is not null
     and exists (select 1 from public.list_optouts o where o.profile_id = l.member_id and o.business_id = p_business) then
    raise exception 'left the business' using errcode = 'P0001';
  end if;
  cid := case when l.member_id is null then l.contact_id end;
  if l.member_id is null and cid is null then
    -- a guest known only through an invite: store them first (name only, from the invite), so the note never hangs off
    -- the inviter's own contact, and remember the invite, so the row still finds the guest once that contact is gone
    select gi.id, gi.guest_name into gv
    from public.guest_invites gi join public.events e on e.id = gi.event_id
    where e.business_id = p_business
      and (gi.id = l.person or (l.offline_id is not null and gi.offline_id = l.offline_id))
    order by gi.id = l.person desc, gi.created_at desc, gi.id
    limit 1;
    insert into public.business_contacts (business_id, offline_id, guest_invite_id, name, how, added_by)
    select p_business, l.offline_id, gv.id, left(trim(gv.guest_name), 200), 'guest', uid
    where gv.id is not null and nullif(trim(gv.guest_name), '') is not null
    on conflict do nothing
    returning id into cid;
    if cid is null then
      select c.id into cid from public.business_contacts c
      where c.business_id = p_business and c.removed_at is null and c.member_id is null
        and ((l.offline_id is not null and c.offline_id = l.offline_id) or (gv.id is not null and c.guest_invite_id = gv.id))
      order by c.added_at desc limit 1;
    end if;
    if cid is null then raise exception 'not a business contact' using errcode = 'P0002'; end if;
  end if;
  insert into public.business_notes (business_id, member_id, contact_id, author, body, noted_on)
  values (p_business, l.member_id, cid, uid, b, coalesce(p_noted_on, current_date))
  returning * into row_;
  return private.business_note_json(row_);
end $$;

-- (as in 20261209021134_business_contacts_notes.sql) a guest's notes found by the invite their row was made from too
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
         -- guest from before their first note) by the invite's contact id, or the invite itself once that contact is gone
         or n.contact_id in (select private.business_contact_same(p_business, c.id) from public.business_contacts c
                             where c.business_id = p_business and c.member_id is null
                               and (c.id = p_person or c.offline_id = p_person or c.guest_invite_id = p_person)));
  return res;
end $$;

-- business_contacts_table: a guest's name from the invite, not the inviter's contact; their "stopped" flag from the
-- address on the invite. Patched in place (the function as 20261218210000_lists_old_names_gone.sql left it): the three
-- lines below must each occur once, or this stops.
do $patch$
declare d text := pg_get_functiondef('public.business_contacts_table(uuid, text, jsonb, text, text, integer, integer)'::regprocedure);
  a1 text := '-- otherwise the name from the guest invite''s contact and no email';
  a2 text := 'private.guest_stopped(coalesce(c.email, oc.email), p_business),';
  a3 text := '    cross join lateral (select case when c.id is not null and c.removed_at is null then c.name else oc.name end as nm,';
  x text;
begin
  if position('gq.guest_name' in d) = 0 then
    foreach x in array array[a1, a2, a3] loop
      if (length(d) - length(replace(d, x, ''))) / length(x) <> 1 then
        raise exception 'business_contacts_table: a line to change was not found once: %', x;
      end if;
    end loop;
    d := replace(d, a1, '-- otherwise the name on the guest invite (the event''s guest list) and no email');
    d := replace(d, a2, 'private.guest_stopped(coalesce(c.email, gq.guest_email, oc.email), p_business),');
    d := replace(d, a3, '    left join lateral (
      select gi.guest_name, gi.guest_email from public.guest_invites gi join public.events ge on ge.id = gi.event_id
      where ge.business_id = p_business
        and (gi.id = x.person or gi.id = c.guest_invite_id or (x.offline_id is not null and gi.offline_id = x.offline_id))
      order by gi.id = x.person desc, gi.created_at desc, gi.id limit 1) gq on true
    cross join lateral (select case when c.id is not null and c.removed_at is null then c.name else gq.guest_name end as nm,');
    execute d;
  end if;
end $patch$;

-- 6. Account deletion: a guest list no longer keeps the deleting member's contact (the guest row has its own copy).
-- Patched in place: each guest_invites test in the contacts step must occur once, or this stops.
do $patch$
declare d text := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
  p1 text := 'exists \(select 1 from public\.guest_invites g where g\.offline_id = o\.id\)\s+or ';
  p2 text := 'and not exists \(select 1 from public\.guest_invites g where g\.offline_id = o\.id\)\s+';
  x text;
begin
  if position('public.guest_invites g where g.offline_id = o.id' in d) > 0 then
    foreach x in array array[p1, p2] loop
      if (select count(*) from regexp_matches(d, x, 'g')) <> 1 then
        raise exception 'make_former_member: a guest list test was not found once: %', x;
      end if;
    end loop;
    d := regexp_replace(d, p1, '');
    d := regexp_replace(d, p2, '');
    d := replace(d, '(an event''s guest list, a business contact, someone', '(a business contact, someone');
    execute d;
  end if;
end $patch$;

-- 7. The stopgap goes (the one drop here: a trigger and the private function only it called)
drop trigger if exists offline_contacts_guest_guard on public.offline_contacts;
drop function if exists private.offline_contact_guest_guard();
