-- Who on a business's team reads what (new look, ticket 114 part 1). A business's admins read what they always have. For
-- the rest of its team:
--   1. business_contacts_table: no row says who stopped the business's emails or took themselves out (`left` and
--      `stopped` are null; `can_add` and `invitable` are true for every member, and the database still leaves out who it
--      must). A filter for stopped people finds nobody. counts.stopped is for the whole business, whatever is searched or
--      filtered, less anyone whose only link to it is that the caller added them, so adding someone never moves the
--      caller's count. The email of someone not on the app comes back, and can be searched, only on a row the caller added.
--   2. invite_people_to_event, board_invite_people and business_list_reach: skipped.stopped is 0, and those people are
--      counted in skipped.unavailable.
-- Each function is the live one with only that changed: same arguments, same keys in the answer, and create or replace
-- keeps its grants. No table, column, policy or grant changes. Safe to run twice.

-- 1. The Contacts page's read
CREATE OR REPLACE FUNCTION public.business_contacts_table(p_business uuid, p_q text DEFAULT NULL::text, p_filters jsonb DEFAULT '{}'::jsonb, p_sort text DEFAULT 'name'::text, p_dir text DEFAULT 'asc'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  uid uuid := (select auth.uid());
  words text[];
  v_lim int := least(greatest(coalesce(p_limit, 50), 1), 500);
  v_off int := greatest(coalesce(p_offset, 0), 0);
  f_link text := case when coalesce(p_filters, '{}'::jsonb) ->> 'link' in ('follower', 'guest', 'added', 'not_on_app') then p_filters ->> 'link' end;
  f_city text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'city'), '');
  f_list uuid := case when (p_filters ->> 'list') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'list')::uuid end;
  f_role text := nullif(trim(coalesce(p_filters, '{}'::jsonb) ->> 'role'), '');
  f_stopped boolean := case when jsonb_typeof(coalesce(p_filters, '{}'::jsonb) -> 'stopped') = 'boolean' then (p_filters ->> 'stopped')::boolean end;
  srt text := case when p_sort in ('name', 'city', 'role', 'since', 'notes') then p_sort else 'name' end;
  asc_ boolean := lower(coalesce(p_dir, 'asc')) <> 'desc';
  res jsonb;
  -- An admin reads who stopped, who took themselves out and every address. The rest of the team reads one count of who
  -- stopped, never narrowed and not counting someone linked only because they added them, and an address only on a row
  -- they added themselves.
  adm boolean;
begin
  if uid is null or p_business is null or not private.is_business_staff(p_business) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  adm := private.is_biz_admin(p_business);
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
      bool_or(l.link = 'guest' and l.event_id is not null) as came,   -- at an event the caller can see them at
      bool_or(l.link = 'added') as added,
      min(l.since) as since
    from l where l.person <> uid   -- a business's contacts are other people: never the caller
    group by l.person),
  people as (
    select x.person as id, 'member'::text as kind, case when v.yes then p.handle end as handle, p.first_name, p.last_name,
      trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, case when v.yes then p.aka end as aka,
      case when v.yes then p.roles end as roles, case when v.yes then p.city end as city, p.avatar_path,
      case when v.yes then coalesce(wb.name, p.company) end as business, case when v.yes then wb.handle end as business_handle,
      case when v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false) then au.email::text end as email,
      not (v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false)) as email_hidden,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      exists (select 1 from public.list_optouts go where go.profile_id = p.id and go.business_id = p_business) as has_left,
      not exists (select 1 from public.list_optouts go where go.profile_id = p.id and go.business_id = p_business)
        and (x.follower or coalesce(pp.business_lists, true)) as can_add,
      private.biz_stopped(p.id, p_business) as stopped,
      case when v.yes then private.role_terms(variadic array_prepend(p.roles, array(select w.title from public.work_emails w where w.profile_id = p.id)))
           else '{}'::text[] end as role_terms,
      case when v.yes then (select s.txt from private.search_text s where s.kind = 'profile' and s.key = p.id)
           else private.search_norm(p.first_name, p.last_name) end as txt,
      false as gone,
      -- a link other than a row the caller added: who a team member's count of who stopped takes in
      x.follower or x.came or c.added_by is distinct from uid as linked
    from per x
    left join public.business_contacts c on c.id = x.contact_id
    join public.profiles p on p.id = x.member_id and p.deleting_at is null and not p.backoffice
    join auth.users au on au.id = p.id
    left join public.profile_private pp on pp.id = p.id
    cross join lateral (select private.sees_in_full(uid, p.id) as yes) v
    left join lateral (
      select b.name, b.handle from public.work_emails w join public.businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true
    union all
    -- name and email from a stored row only while it's live (email only on a row a teammate added or imported);
    -- otherwise the name on the guest invite (the event's guest list) and no email
    select x.person, 'not_on_app', null, null, null, s.nm, null, null, null, null, null, null,
      s.em, s.em is null,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      false, false,
      -- on a team member's own contact, the address on the guest list first: adding the contact copies its address
      private.guest_stopped(case when own.yes and not adm then coalesce(gq.guest_email, oc.email, c.email)
                                 else coalesce(c.email, gq.guest_email, oc.email) end, p_business),
      '{}'::text[], private.search_norm(s.nm, s.em), false, x.follower or x.came or not own.yes
    from per x
    left join public.business_contacts c on c.id = x.contact_id
    left join public.offline_contacts oc on oc.id = x.offline_id
    -- the caller added this row, or would take it over by adding it: a row made for a note about their own contact
    cross join lateral (select coalesce(c.added_by = uid, false) or coalesce(oc.owner = uid, false) as yes) own
    left join lateral (
      select gi.guest_name, gi.guest_email from public.guest_invites gi join public.events ge on ge.id = gi.event_id
      where ge.business_id = p_business
        and (gi.id = x.person or gi.id = c.guest_invite_id or (x.offline_id is not null and gi.offline_id = x.offline_id))
      order by gi.id = x.person desc, gi.created_at desc, gi.id limit 1) gq on true
    cross join lateral (select case when c.id is not null and c.removed_at is null then c.name else gq.guest_name end as nm,
                               case when c.removed_at is null and c.how in ('list', 'import') then c.email end as em) v
    -- what this caller may read of it. A row added with no name holds the address as its name, so that goes with it
    cross join lateral (select adm or (v.em is not null and c.added_by is not distinct from uid) as yes) may
    cross join lateral (select case when may.yes then v.em end as em,
                               case when may.yes or not coalesce(position('@' in v.nm) > 0
                                      and lower(trim(v.nm)) in (left(lower(trim(c.email)), length(trim(v.nm))),
                                                                left(lower(trim(gq.guest_email)), length(trim(v.nm)))), false)
                                    then v.nm end as nm) s
    where x.member_id is null and nullif(trim(v.nm), '') is not null
    union all
    -- someone on its list who deleted their account (ticket 29): the name the business knew them by, nothing of theirs
    select x.person, 'not_on_app', null, null, null, fc.name, null, null, null, null, null, null,
      null, false,
      -- their RSVPs to its events are theirs (counted on the event without a name, ticket 27): not shown here
      x.follower, x.follow_since, false, 0::bigint, x.added, x.contact_id, x.offline_id, x.since,
      false, false, false, '{}'::text[], private.search_norm(fc.name), true, true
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
      and (f_list is null or exists (select 1 from public.list_members gm join public.lists g on g.id = gm.list_id
                                      where gm.list_id = f_list and g.business_id = p_business and gm.profile_id = x.id))),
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
      and (f_stopped is null or case when adm then x.stopped = f_stopped else not f_stopped end)),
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
      'stopped', case when adm then (select count(*) from filtered where stopped) else (select count(*) from people where stopped and linked) end),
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
                    'via_list', case when g.id is not null then jsonb_build_object('id', g.id, 'name', g.name) end,
                    'import', case when bi.id is not null then jsonb_build_object('id', bi.id, 'file_name', bi.file_name) end)
                  from public.business_contacts c
                  left join public.profiles ap on ap.id = c.added_by and ap.deleting_at is null
                  left join public.lists g on g.id = c.via_list
                  left join public.business_imports bi on bi.id = c.import_id
                  where c.id = x.contact_id) end),
            (4, case when x.kind = 'not_on_app' and not x.gone then jsonb_build_object('type', 'not_on_app') end),
            (5, case when x.gone then jsonb_build_object('type', 'no_longer_on_app') end)) z(k, v)
          where z.v is not null),
        'lists', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name, g.id)
                   from public.list_members gm join public.lists g on g.id = gm.list_id
                   where gm.profile_id = x.id and g.business_id = p_business),
        'notes', x.notes, 'left', case when adm then x.has_left end,
        'can_add', case when adm then x.can_add else x.kind = 'member' end,
        'stopped', case when adm then x.stopped end, 'no_longer_on_app', x.gone,
        -- yes for every member when the caller isn't an admin: the invite itself leaves out who it must
        'invitable', case when x.kind = 'member' and not adm then true
                          when x.kind = 'member'
                            then coalesce((select v.verdict = 'ok' from private.invite_check(p_business, array[x.id]) v), false)
                          else exists (select 1 from public.offline_contacts o where o.id = x.offline_id and o.owner = uid
                                       and nullif(trim(o.email), '') is not null and (not adm or not private.guest_stopped(o.email, p_business))) end)
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'roles', coalesce((select jsonb_agg(r order by lower(r))
                         from (select min(rt.t) as r from searched x, unnest(x.role_terms) as rt(t) group by lower(rt.t) order by lower(min(rt.t)) limit 300) z), '[]'::jsonb),
      'lists', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name, g.id)
                          from public.lists g where g.business_id = p_business), '[]'::jsonb))
  ) into res;
  return res;
end $function$;

-- 2. What an invite, and a list's reach, say back
CREATE OR REPLACE FUNCTION public.invite_people_to_event(p_event uuid, p_list uuid DEFAULT NULL::uuid, p_ids uuid[] DEFAULT NULL::uuid[], p_message text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid()); eb uuid; cand uuid[]; msg text := nullif(left(trim(p_message), 1000), '');
  n int; v_already int; v_nl int; v_st int; v_un int;
  m int; g_already int; g_lim int; app_only boolean; g_app int; g_left jsonb;
  room int; c_ids uuid[]; c_from uuid[]; c_members uuid[]; c_by uuid[]; c_late uuid[]; c_new int; c_over int;
begin
  if uid is null or p_event is null or not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  if p_list is not null and not private.can_edit_list(p_list) then raise exception 'not allowed'; end if;
  select business_id, visibility = 'hidden' and email_guests is not distinct from false into eb, app_only
  from public.events where id = p_event;
  cand := case when p_list is not null
               then array(select gm.profile_id from public.list_members gm where gm.list_id = p_list and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  -- 200 addresses a day: today's guest invites, and today's member invites that only an address let through
  room := greatest(200 - (select count(*) from public.guest_invites where invited_by = uid and created_at > now() - interval '1 day')
                       - (select count(*) from public.event_invites where invited_by = uid and by_address and created_at > now() - interval '1 day'), 0);
  -- your contacts whose address is a member's (their sign-in address, or a work address they have confirmed), when that
  -- member can be found by email, are invited as that member: knowing the address counts as being linked, and every other
  -- rule of a member invite holds. Any other address is a guest's, below, and the host is told nothing about it. An
  -- address already on this event's guest list stays a guest. c_ids: every such contact, so none of them is a guest
  -- below. c_from and c_members go in step, one contact per member. One who isn't linked to you takes a place in the
  -- day's limit (c_by), also when picked as a member in the same call; past it they are left out (c_late) and counted in
  -- daily_limit, as a guest is. You yourself, anyone linked to you, and anyone invited or answered already are outside it.
  with k as (
    select o.id, o.created_at, private.address_member(o.email) as pid
    from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null
      and case when p_list is not null then exists (select 1 from public.list_members gm where gm.list_id = p_list and gm.offline_id = o.id)
               else o.id = any(coalesce(p_ids, '{}')) end
      and not exists (select 1 from public.guest_invites gi where gi.event_id = p_event
                      and (gi.offline_id = o.id or lower(gi.guest_email) = left(lower(trim(o.email)), 200)))),
  mine as (select k.* from k where k.pid = uid or private.found_by_email(k.pid)),
  plain as (select v.profile_id from private.invite_check(eb, array(select mine.pid from mine)) v where v.verdict = 'not_linked'),
  one as (
    select distinct on (mine.pid) mine.pid, mine.id, mine.created_at,
      exists (select 1 from plain where plain.profile_id = mine.pid)
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = mine.pid)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = mine.pid) as fresh
    from mine order by mine.pid, mine.created_at, mine.id),
  put as (select one.*, not one.fresh or row_number() over (partition by one.fresh order by one.created_at, one.id) <= room as fits from one)
  select coalesce((select array_agg(mine.id) from mine), '{}'), coalesce(array_agg(put.id order by put.id) filter (where put.fits), '{}'),
         coalesce(array_agg(put.pid order by put.id) filter (where put.fits), '{}'),
         coalesce(array_agg(put.pid) filter (where put.fits and put.fresh), '{}'), coalesce(array_agg(put.pid) filter (where not put.fits), '{}')
  into c_ids, c_from, c_members, c_by, c_late from put;
  c_new := cardinality(c_by); c_over := cardinality(c_late);
  cand := array(select x from unnest(cand) x where x <> all(c_late));   -- counted once, in daily_limit
  with chk as (select * from private.invite_check_known(eb, cand || c_members, c_members)),
  fresh as (
    select c.profile_id from chk c
    where c.verdict = 'ok'
      and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = c.profile_id)
      and not exists (select 1 from public.event_invites i where i.event_id = p_event and i.profile_id = c.profile_id)),
  ins as (
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, list_id, message, offline_id, by_address)
    select p_event, f.profile_id, uid, eb, p_list, msg,
      case when f.profile_id = any(cand) and f.profile_id <> all(c_by) then null else c_from[array_position(c_members, f.profile_id)] end,
      case when f.profile_id = any(c_by) then true end from fresh f
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from chk where verdict = 'ok') - (select count(*) from ins),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into n, v_already, v_nl, v_st, v_un;
  -- someone who isn't an admin of the event's business is told how many, with nothing apart for a stop (with no business
  -- there is no stop to tell)
  if not private.is_biz_admin(eb) then v_un := v_un + v_st; v_st := 0; end if;
  -- people not on the app: only your own contacts, with an email, within the day's limit. Every address is invited; whether
  -- it's emailed is decided by the check when the email job runs, and the host is told nothing about any address. The
  -- guest's name and email are copied onto the event's list; an address already on it (from any contact) is skipped.
  -- On a hidden event that is in the app only nobody new goes on it: those left out are counted and named (your own
  -- contacts, the first 50 by name). Whoever is on it already keeps their link.
  with cands as (
    select o.id, left(nullif(trim(o.name), ''), 160) as nm, left(lower(trim(o.email)), 200) as em, o.created_at
    from public.offline_contacts o
    where o.owner = uid and nullif(trim(o.email), '') is not null and o.id <> all(c_ids)
      and case when p_list is not null then exists (select 1 from public.list_members gm where gm.list_id = p_list and gm.offline_id = o.id)
               else o.id = any(coalesce(p_ids, '{}')) end),
  judged as (
    select c.*, exists (select 1 from public.guest_invites gi where gi.event_id = p_event
                        and (gi.offline_id = c.id or lower(gi.guest_email) = c.em)) as already
    from cands c),
  ok_ as (select * from judged where not already and not app_only order by created_at limit greatest(room - c_new, 0)),
  ins as (
    insert into public.guest_invites (event_id, offline_id, guest_name, guest_email, invited_by, business_id, list_id, message)
    select p_event, k.id, k.nm, k.em, uid, eb, p_list, msg from ok_ k
    on conflict do nothing returning 1)
  select (select count(*) from ins), (select count(*) from judged where already) + (select count(*) from ok_) - (select count(*) from ins),
         case when app_only then 0 else (select count(*) from judged where not already) - (select count(*) from ok_) end,
         case when app_only then (select count(*) from judged where not already) else 0 end,
         coalesce((select jsonb_agg(l.who order by lower(l.who), l.id)
                   from (select coalesce(j.nm, j.em) as who, j.id from judged j where app_only and not j.already
                         order by lower(coalesce(j.nm, j.em)), j.id limit 50) l), '[]'::jsonb)
  into m, g_already, g_lim, g_app, g_left;
  return jsonb_build_object('invited', n, 'guests', m, 'total', n + m, 'already', v_already + g_already,
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st, 'unavailable', v_un, 'daily_limit', g_lim + c_over,
      'app_only', g_app), 'left_out', g_left);
end $function$;

CREATE OR REPLACE FUNCTION public.board_invite_people(p_board uuid, p_ids uuid[] DEFAULT NULL::uuid[], p_list uuid DEFAULT NULL::uuid, p_as_moderator boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare uid uuid := (select auth.uid()); bb uuid; cand uuid[]; ids uuid[]; v_ok int; v_nl int; v_st int; v_un int;
begin
  if uid is null or p_board is null or not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  if p_list is not null and not private.can_edit_list(p_list) then raise exception 'not allowed'; end if;
  select business_id into bb from public.boards where id = p_board;
  cand := case when p_list is not null
               then array(select gm.profile_id from public.list_members gm where gm.list_id = p_list and gm.profile_id is not null)
               else coalesce(p_ids, '{}') end;
  with chk as (select * from private.invite_check(bb, cand)),
  added as (
    insert into public.board_invites (board_id, profile_id, invited_by, via_list, as_moderator)
    select p_board, c.profile_id, uid, p_list, coalesce(p_as_moderator, false) from chk c
    where c.verdict = 'ok' and not exists (select 1 from public.board_members m where m.board_id = p_board and m.profile_id = c.profile_id)
    on conflict do nothing returning profile_id)
  select (select array_agg(a.profile_id) from added a), (select count(*) from chk where verdict = 'ok'),
         (select count(*) from chk where verdict = 'not_linked'), (select count(*) from chk where verdict = 'stopped'),
         (select count(*) from chk where verdict = 'unavailable')
  into ids, v_ok, v_nl, v_st, v_un;
  -- someone who isn't an admin of the board's business is told how many, with nothing apart for a stop (with no business
  -- there is no stop to tell)
  if not private.is_biz_admin(bb) then v_un := v_un + v_st; v_st := 0; end if;
  perform private.notify(x, 'board_invite', p_board, null, null) from unnest(coalesce(ids, '{}')) x;
  return jsonb_build_object('invited', coalesce(cardinality(ids), 0), 'already', v_ok - coalesce(cardinality(ids), 0),
    'skipped', jsonb_build_object('not_linked', v_nl, 'stopped', v_st, 'unavailable', v_un));
end $function$;

CREATE OR REPLACE FUNCTION public.business_list_reach(p_list uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare b uuid; adm boolean; res jsonb;
begin
  select g.business_id into b from public.lists g where g.id = p_list;
  if (select auth.uid()) is null or b is null or not private.is_business_staff(b) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  adm := private.is_biz_admin(b);   -- anyone else on the team gets one number, with nothing apart for a stop
  select jsonb_build_object('members', count(*),
    'reachable', count(*) filter (where alive and not stopped and not holiday),
    'skipped', jsonb_build_object('stopped', count(*) filter (where alive and stopped and adm),
                                  'unavailable', count(*) filter (where not alive or (stopped and not adm) or (holiday and not stopped))))
  into res
  from (select p.deleting_at is null and not p.backoffice as alive, private.biz_stopped(gm.profile_id, b) as stopped,
               private.biz_holiday(gm.profile_id, b) as holiday
        from public.list_members gm join public.profiles p on p.id = gm.profile_id
        where gm.list_id = p_list) x;
  return res;
end $function$;
