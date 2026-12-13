-- Details beyond the name stay with connections (review fixes, ticket 53; Tim, 13 Dec 2026: "name and picture only,
-- as the spec says"). Glossary: "Who can find you", "Connection".
--
-- Ticket 32 closed the profiles table: a member reads another member's row only when private.profile_view says 'full'
-- (their own row, a member on "Anyone on the app", or someone they're connected to). The functions didn't follow it:
-- a member holding someone's id (from a board post, a team, an RSVP) could save them, ask to connect, follow them or
-- write a note about them, and then read their handle, role, company and city back from Contacts, Requests,
-- Following, groups and search. Where a person chose to appear (boards, a business's inbox and contacts, introductions)
-- the same details showed to everyone there.
--
-- What changes
--   * private.sees_in_full(viewer, target): profile_view(viewer, target) = 'full', as a yes or no. The one question
--     every function below asks, per person.
--   * Each function keeps its arguments and the shape of its answer. For a person the caller can't see in full, the
--     details come back null (or empty: '' for a mention's sub line, [] for a person's businesses): no handle, aka,
--     role, company, business, city, interests or email. Name and picture stay. What the caller wrote about a contact
--     (notes, how you met, their own tags, groups) is the caller's and stays.
--   * Search (search_all, and search_v2 through private.sv_people) lists a person only if the caller sees them in
--     full, typed words or none. The "mine" set (met, noted, linked to a conversation) no longer widens it: someone you
--     met but can't see in full is in your Contacts, not in search.
--   * Words, filters, sorts and facets on a hidden detail (role, city, company, interests, handle) never match or show
--     such a person: they behave as if the detail were empty. Their name still matches where a name search was offered
--     (Contacts, groups, a board's @ picker, a board's join requests, a business's contacts and inbox).
--   * Notes (search_v2's notes, search_all's conversations): a note is found by a linked member's company only if the
--     caller sees them in full, and shows a linked member's handle only then (their name always). The match is made at
--     search time (private.conversation_hay); the stored search text of a note is its body only, so nothing stored
--     changes. Someone's profile text can't pull your own notes about them into search_all either.
--   * Notes for you, event invites, who a host invited, team invites waiting, a business's network web, who you get
--     email from, and who is into a business's promo (and its export): the person's handle (and, for promos, role,
--     company and city) only for people the caller sees in full. A former member's gone_ handle stays in notes for
--     you, so the screen still says "a former member". Our own admins keep the full promo lists.
--   * Nothing new is stopped: anyone can still be saved, asked, followed or noted by id. Once the answers are closed,
--     attaching yourself to an id gains nothing.
-- Each function's body is its live definition (checked against staging by md5) with only these changes; the in-place
-- patches of 20261204011453_account_settings.sql (deleting_at) are carried. Re-creating keeps every grant.
-- Safe to run twice.

-- ---------- the one question ----------
create or replace function private.sees_in_full(p_viewer uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(private.profile_view(p_viewer, p_target) = 'full', false)
$$;
revoke all on function private.sees_in_full(uuid, uuid) from public, anon, authenticated;
comment on function private.sees_in_full(uuid, uuid) is 'Ticket 53: may this member see that person''s details beyond name and picture (private.profile_view = full).';

-- ---------- private.sv_people ----------
-- Search (search_v2, people): a person appears only if you may see them in full. Before, the "mine" set (anyone you
-- met, wrote a note on or linked to a conversation) widened it, and matched on their profile text.
create or replace function private.sv_people(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with cand as (
    select 'member'::text as kind, p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title, p.city,
      exists (select 1 from public.connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected,
      exists (select 1 from public.person_follows pf where pf.follower = uid and pf.followed = p.id) as following
    from public.profiles p
    where p.id <> uid and p.deleting_at is null and private.sees_in_full(uid, p.id)
      and (cardinality(words) = 0 or private.member_hay(uid, p.id) like all (words))
    union all
    select 'offline', o.id, o.name, null, false, false
    from public.offline_contacts o
    where o.owner = uid and (cardinality(words) = 0 or private.offline_hay(uid, o.id) like all (words))
  ),
  rich as (
    select c.*,
      (select max(cv.happened_on) from public.conversation_links l join public.conversations cv on cv.id = l.conversation_id
        where l.owner = uid and l.kind = c.kind and l.target = c.id and cv.owner = uid) as last_talk,
      exists (select 1 from public.met_at m where m.owner = uid and (m.member_id = c.id or m.offline_id = c.id)) as met
    from cand c
  ),
  kept as (
    select * from rich r
    where (f->>'linked' is null
           or (f->>'linked' = 'contact' and r.connected)
           or (f->>'linked' = 'following' and r.following)
           or (f->>'linked' = 'met' and r.met)
           or (f->>'linked' = 'offline' and r.kind = 'offline'))
      and (f->>'city' is null or lower(r.city) = lower(f->>'city'))
      and (f->>'met_at' is null or exists (select 1 from public.met_at m where m.owner = uid and (m.member_id = r.id or m.offline_id = r.id)
             and (m.event_id::text = f->>'met_at' or m.log_event_id::text = f->>'met_at')))
      and (f->>'tag' is null or exists (select 1 from public.contact_tags t where t.owner = uid and t.contact = r.id and lower(t.tag) = lower(f->>'tag')))
      and (f->>'talked' is null
           or (f->>'talked' = 'never' and r.last_talk is null)
           or (f->>'talked' = 'month' and r.last_talk >= current_date - 31)
           or (f->>'talked' = '3months' and r.last_talk >= current_date - 92)
           or (f->>'talked' = 'year' and r.last_talk >= current_date - 366)
           or (f->>'talked' = 'over_year' and r.last_talk < current_date - 366))
  )
  select row_number() over (order by
      case when sortby = 'name' then lower(k.title) end,
      case when sortby = 'last_talked' then k.last_talk end desc nulls last,
      case when cardinality(words) > 0 then private.search_norm(k.title) like ltrim(words[1], '%') end desc,
      k.last_talk desc nulls last, k.connected desc, lower(k.title)),
    jsonb_build_object('kind', k.kind, 'id', k.id, 'title', k.title, 'connected', k.connected, 'following', k.following,
      'last_talk', k.last_talk, 'handle', p.handle, 'avatar_path', p.avatar_path,
      'sub', case when k.kind = 'member' then concat_ws(' · ', case when p.aka is not null then 'aka ' || p.aka end, p.company, p.roles, p.city)
                  else concat_ws(' · ', o.company, o.roles) end,
      'met', (select coalesce(e.title, g.name) from public.met_at m left join public.events e on e.id = m.event_id
                left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid
              where m.owner = uid and (m.member_id = k.id or m.offline_id = k.id)
              order by coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at) desc limit 1))
  from kept k
  left join public.profiles p on k.kind = 'member' and p.id = k.id
  left join public.offline_contacts o on k.kind = 'offline' and o.id = k.id
$$;

-- ---------- public.search_all ----------
-- Search (the old search box): people only if you may see them in full, in the results and in "close" matches.
create or replace function public.search_all(q text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  uid uuid := auth.uid();
  qn text := private.search_norm(coalesce(q, ''));
  words text[];
  lw text;
  w1 text;
  res jsonb;
begin
  if uid is null or not exists (select 1 from profiles where id = uid) then return '[]'::jsonb; end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(qn), '\s+') w where w <> '' limit 6);
  if coalesce(array_length(words, 1), 0) = 0 then return '[]'::jsonb; end if;
  lw := (select w from unnest(words) w order by length(w) desc limit 1);
  w1 := ltrim(words[1], '%');
  with
  wd as (select unnest(words) as w),
  hit as (
    select distinct x.kind, x.key from wd cross join lateral (
      select s.kind, s.key from private.search_text s
      where s.txt like wd.w and (s.owner = uid or s.kind in ('profile', 'business', 'event'))) x
  ),
  mine as (
    select addressee as id from connections where requester = uid and status = 'accepted'
    union select requester from connections where addressee = uid and status = 'accepted'
    union select member_id from met_at where owner = uid and member_id is not null
    union select target from conversation_links where owner = uid and kind = 'member'
    union select contact from contact_notes where owner = uid
  ),
  bizhit as (select key as id from hit where kind = 'business'),
  evhit as (select key as id from hit where kind = 'event' union select e.id from events e where e.business_id in (select id from bizhit)),
  loghit as (select key as id from hit where kind = 'log'),
  convhit as (select key as id from hit where kind = 'conversation'),
  offhit as (select key as id from hit where kind = 'offline'),
  minehit as (
    select key as id from hit where kind = 'profile' and key in (select id from mine) and private.sees_in_full(uid, key)
    union select key from hit where kind = 'note'
    union select l.target from conversation_links l where l.owner = uid and l.kind = 'member' and l.conversation_id in (select id from convhit)
    union select m.member_id from met_at m where m.owner = uid and m.member_id is not null
      and (m.event_id in (select id from evhit) or m.log_event_id in (select id from loghit))
  ),
  pcand as (
    select s.key as id from private.search_text s where s.kind = 'profile' and s.txt like lw
    union select id from minehit
    union select w.profile_id from work_emails w where w.business_id in (select id from bizhit)
    union select bm.profile_id from business_members bm where bm.business_id in (select id from bizhit)
  ),
  ocand as (
    select id from offhit
    union select l.target from conversation_links l where l.owner = uid and l.kind = 'offline' and l.conversation_id in (select id from convhit)
    union select m.offline_id from met_at m where m.owner = uid and m.offline_id is not null
      and (m.event_id in (select id from evhit) or m.log_event_id in (select id from loghit))
  ),
  ccand as (
    select id from convhit
    union select c.id from conversations c where c.owner = uid and (c.event_id in (select id from evhit) or c.log_event_id in (select id from loghit))
    union select l.conversation_id from conversation_links l where l.owner = uid
      and ((l.kind = 'member' and l.target in (select id from minehit)) or (l.kind = 'offline' and l.target in (select id from offhit)))
  ),
  bcand as (
    select id from bizhit
    union select b.id from businesses b where b.parent_id in (select id from bizhit)
  ),
  psorted as (
    select * from (
      select 'member' as kind, p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title,
        (select max(c.happened_on) from conversation_links l join conversations c on c.id = l.conversation_id
          where l.owner = uid and l.kind = 'member' and l.target = p.id and c.owner = uid) as last_talk,
        exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected
      from pcand join profiles p on p.id = pcand.id
      where p.id <> uid and p.deleting_at is null and private.sees_in_full(uid, p.id)
      union all
      select 'offline', o.id, o.name,
        (select max(c.happened_on) from conversation_links l join conversations c on c.id = l.conversation_id
          where l.owner = uid and l.kind = 'offline' and l.target = o.id and c.owner = uid),
        false
      from ocand join offline_contacts o on o.id = ocand.id where o.owner = uid) s
    order by lower(title) like w1 desc, last_talk desc nulls last, connected desc, title
    offset 0
  ),
  pfound as (
    select * from psorted
    where (case when kind = 'member' then private.member_hay(uid, id) else private.offline_hay(uid, id) end) like all (words)
    limit 25
  ),
  csorted as (select c.id, c.happened_on from ccand join conversations c on c.id = ccand.id where c.owner = uid order by c.happened_on desc offset 0),
  cfound as (select * from csorted where private.conversation_hay(uid, id) like all (words) limit 25),
  esorted as (
    select * from (
      select 'event' as kind, e.id, e.title, e.starts_at as at
      from evhit join events e on e.id = evhit.id where not coalesce(e.cancelled, false)
      union all
      select 'log', g.id, g.name, g.happened_on::timestamptz
      from loghit join my_log_events g on g.id = loghit.id where g.owner = uid) s
    order by lower(title) like w1 desc, at desc offset 0
  ),
  efound as (
    select * from esorted x
    where (case when x.kind = 'event' then
             (select concat_ws(' ', s.txt, private.search_norm(b.name)) from events e join private.search_text s on s.kind = 'event' and s.key = e.id
                left join businesses b on b.id = e.business_id where e.id = x.id)
           else (select s.txt from private.search_text s where s.kind = 'log' and s.key = x.id and s.owner = uid) end) like all (words)
    limit 25
  ),
  bsorted as (select b.id, b.name from bcand join businesses b on b.id = bcand.id order by lower(b.name) like w1 desc, b.name offset 0),
  bfound as (
    select * from bsorted x
    where (select concat_ws(' ', s.txt, private.search_norm(pb.name)) from businesses b join private.search_text s on s.kind = 'business' and s.key = b.id
             left join businesses pb on pb.id = b.parent_id where b.id = x.id) like all (words)
    limit 25
  )
  select jsonb_build_object(
    'people', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', f.kind, 'id', f.id, 'title', f.title, 'last_talk', f.last_talk, 'connected', f.connected,
        'handle', p.handle, 'avatar_path', p.avatar_path,
        'sub', case when f.kind = 'member' then concat_ws(' · ', case when p.aka is not null then 'aka ' || p.aka end, p.company, p.roles, p.city)
                    else concat_ws(' · ', o.company, o.roles) end,
        'met', (select coalesce(e.title, g.name) from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id and g.owner = uid
                where m.owner = uid and (m.member_id = f.id or m.offline_id = f.id)
                order by coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at) desc limit 1))
        order by f.ord)
      from (select pfound.*, row_number() over () as ord from pfound) f
      left join profiles p on f.kind = 'member' and p.id = f.id
      left join offline_contacts o on f.kind = 'offline' and o.id = f.id), '[]'),
    'conversations', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'body', c.body, 'happened_on', c.happened_on,
        'links', (select jsonb_agg(jsonb_build_object('kind', l.kind, 'id', l.target)) from conversation_links l where l.conversation_id = c.id))
        order by c.happened_on desc)
      from cfound join conversations c on c.id = cfound.id), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('kind', f.kind, 'id', f.id, 'title', f.title, 'at', f.at,
        'sub', case when f.kind = 'event' then (select concat_ws(' · ', b.name, e.venue, e.city) from events e left join businesses b on b.id = e.business_id where e.id = f.id)
                    else (select g.place from my_log_events g where g.id = f.id) end) order by f.ord)
      from (select efound.*, row_number() over () as ord from efound) f), '[]'),
    'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle, 'city', b.city, 'logo_path', b.logo_path) order by f.ord)
      from (select bfound.*, row_number() over () as ord from bfound) f join businesses b on b.id = f.id), '[]')
  ) into res;
  if res->'people' = '[]'::jsonb and res->'businesses' = '[]'::jsonb and length(qn) >= 3 then
    res := res || jsonb_build_object('close', jsonb_build_object(
      'people', coalesce((select jsonb_agg(to_jsonb(x) - 'score') from (
        select 'member' as kind, p.id, p.handle, p.avatar_path,
          trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title,
          concat_ws(' · ', case when p.aka is not null then 'aka ' || p.aka end, p.company, p.roles, p.city) as sub,
          exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected,
          extensions.word_similarity(qn, s.txt) as score
        from private.search_text s join profiles p on p.id = s.key
        where s.kind = 'profile' and qn operator(extensions.<%) s.txt
          and p.id <> uid and p.deleting_at is null
          and private.sees_in_full(uid, p.id)
        order by score desc limit 5) x), '[]'),
      'businesses', coalesce((select jsonb_agg(to_jsonb(x) - 'score') from (
        select b.id, b.name, b.handle, b.city, b.logo_path, extensions.word_similarity(qn, s.txt) as score
        from private.search_text s join businesses b on b.id = s.key
        where s.kind = 'business' and qn operator(extensions.<%) s.txt
        order by score desc limit 5) x), '[]')));
  end if;
  return res;
end $function$;

-- ---------- public.my_contacts_table ----------
-- Contacts: someone saved or asked (on the app, not connected) whom you can't see in full shows name and picture only;
-- search, the city and role filters, sorts and facets treat their details as empty. Your own notes still match.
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
             concat_ws(' ', case when private.sees_in_full(uid, x.id) then (select s.txt from private.search_text s where s.kind = 'profile' and s.key = x.id)
                                 else private.search_norm(x.first_name, x.last_name) end,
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

-- ---------- public.my_requests ----------
-- Requests, sent and received: name and picture only for someone you can't see in full (the message stays).
create or replace function public.my_requests() returns jsonb
language sql stable security definer set search_path to '' as $$
  with me as (select (select auth.uid()) as uid),
  pend as (
    select c.id as cid, case when c.requester = me.uid then 'sent' else 'received' end as dir,
           case when c.requester = me.uid then c.addressee else c.requester end as pid, c.source, c.created_at
    from public.connections c, me
    where c.status = 'pending' and me.uid in (c.requester, c.addressee)),
  rows_ as (
    select x.dir, x.created_at, jsonb_build_object('connection_id', x.cid, 'id', p.id, 'handle', case when v.yes then p.handle end,
      'first_name', p.first_name, 'last_name', p.last_name, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
      'aka', case when v.yes then p.aka end, 'roles', case when v.yes then p.roles end, 'city', case when v.yes then p.city end, 'avatar_path', p.avatar_path,
      'business', case when v.yes then coalesce(wb.name, p.company) end, 'business_handle', case when v.yes then wb.handle end,
      'message', (select r.message from public.connection_requests r where r.connection_id = x.cid order by r.created_at desc limit 1),
      'source', x.source, 'sent_at', x.created_at) as j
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

-- ---------- public.my_following ----------
-- People you follow: name and picture only for someone you can't see in full.
CREATE OR REPLACE FUNCTION public.my_following()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid();
begin
  if uid is null then return '{}'::jsonb; end if;
  return jsonb_build_object(
    'businesses', coalesce((select jsonb_agg(to_jsonb(x) order by x.last_at desc) from (
      select b.id, b.name, b.handle, b.city, b.logo_path, f.event_invites, f.news, f.jobs, f.creative,
             le.at as last_at, le.what as last_what, le.label as last_label, le.ref as last_ref
      from business_follows f join businesses b on b.id = f.business_id
      cross join lateral (
        select * from (
          select e.starts_at as at, 'event' as what, e.title as label, e.id::text as ref
            from rsvps r join events e on e.id = r.event_id
            where r.profile_id = uid and r.status = 'going' and e.starts_at <= now()
              and (e.business_id = b.id or e.business_id in (select id from businesses where parent_id = b.id))
          union all
          select c.happened_on::timestamptz, 'conversation', left(c.body, 80), c.id::text
            from conversation_links l join conversations c on c.id = l.conversation_id
            where l.owner = uid and l.kind = 'business' and l.target = b.id
          union all
          select f.created_at, 'followed', null, null
        ) y order by at::date desc, (what = 'followed'), at desc limit 1) le
      where f.profile_id = uid) x), '[]'),
    'people', coalesce((select jsonb_agg(to_jsonb(x) order by x.last_at desc) from (
      select p.id, case when v.yes then p.handle end as handle, p.avatar_path, p.first_name, p.last_name,
             case when v.yes then p.company end as company, case when v.yes then p.roles end as roles, case when v.yes then p.city end as city,
             exists (select 1 from person_follows pf where pf.follower = p.id and pf.followed = uid) as follows_you,
             le.at as last_at, le.what as last_what, le.label as last_label, le.ref as last_ref
      from person_follows f join profiles p on p.id = f.followed
      cross join lateral (select private.sees_in_full(uid, p.id) as yes) v
      cross join lateral (
        select * from (
          select coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at) as at, 'met' as what,
                 coalesce(e.title, g.name) as label, coalesce(e.id, g.id)::text as ref
            from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id
            where m.owner = uid and m.member_id = p.id
          union all
          select c.happened_on::timestamptz, 'conversation', left(c.body, 80), c.id::text
            from conversation_links l join conversations c on c.id = l.conversation_id
            where l.owner = uid and l.kind = 'member' and l.target = p.id
          union all
          select e.starts_at, 'event', e.title, e.id::text
            from events e
            join rsvps a on a.event_id = e.id and a.profile_id = uid and a.status = 'going'
            join rsvps o on o.event_id = e.id and o.profile_id = p.id and o.status = 'going' and o.visibility = 'public'
            where e.starts_at <= now()
          union all
          select f.created_at, 'followed', null, null
        ) y order by at::date desc, (what = 'followed'), at desc limit 1) le
      where f.follower = uid and p.deleting_at is null) x), '[]'));
end $function$;

-- ---------- public.my_wire_following ----------
-- Who you hear from: for a person you can't see in full, no handle and none of their businesses.
create or replace function public.my_wire_following()
returns jsonb language sql stable security definer set search_path = '' as $$
  with me as (select (select auth.uid()) as id),
  muted as (select h.sender_kind, h.sender_id from public.hear_from h, me where h.profile_id = me.id and h.kind = 'promos' and h.state = 'muted'),
  people as (select pf.followed as id, pf.promos_from from public.person_follows pf, me where pf.follower = me.id
             union select m.sender_id, null from muted m where m.sender_kind = 'person'
               and not exists (select 1 from public.person_follows pf, me where pf.follower = me.id and pf.followed = m.sender_id)),
  biz as (select f.business_id as id, f.promos, true as follows from public.business_follows f, me where f.profile_id = me.id
          union select m.sender_id, null, false from muted m where m.sender_kind = 'business'
            and not exists (select 1 from public.business_follows f, me where f.profile_id = me.id and f.business_id = m.sender_id))
  select case when (select id from me) is null then null else jsonb_build_object(
    'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', bz.name, 'handle', bz.handle, 'picture', bz.logo_path, 'follows', b.follows,
        'mode', b.promos, 'muted', exists (select 1 from muted m where m.sender_kind = 'business' and m.sender_id = b.id)) order by lower(bz.name))
      from biz b join public.businesses bz on bz.id = b.id), '[]'::jsonb),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', pp.id, 'name', private.person_name(pp.id), 'handle', case when v.yes then pr.handle end, 'picture', pr.avatar_path,
        'follows', exists (select 1 from public.person_follows pf, me where pf.follower = me.id and pf.followed = pp.id),
        'only_from', pp.promos_from, 'muted', exists (select 1 from muted m where m.sender_kind = 'person' and m.sender_id = pp.id),
        'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', bz.id, 'name', bz.name, 'handle', bz.handle, 'picture', bz.logo_path,
              'follows', exists (select 1 from public.business_follows f, me where f.profile_id = me.id and f.business_id = bz.id),
              'muted', exists (select 1 from muted m where m.sender_kind = 'business' and m.sender_id = bz.id)) order by lower(bz.name))
            from public.business_members bm join public.businesses bz on bz.id = bm.business_id where bm.profile_id = pp.id and v.yes), '[]'::jsonb))
        order by lower(private.person_name(pp.id)))
      from people pp join public.profiles pr on pr.id = pp.id
      cross join lateral (select private.sees_in_full((select id from me), pp.id) as yes) v), '[]'::jsonb)) end;
$$;

-- ---------- private.group_filter ----------
-- Groups, picking people: words, role, city and interests match only people you may see in full; anyone else
-- matches by name (and your own notes) only.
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
  cross join lateral (select private.sees_in_full(uid, p.id) as yes) v
  where (coalesce(array_length(words, 1), 0) = 0
         or concat_ws(' ', case when v.yes then (select s.txt from private.search_text s where s.kind = 'profile' and s.key = p.id)
                                else private.search_norm(p.first_name, p.last_name) end,
                           (select s.txt from private.search_text s where s.kind = 'note' and s.key = p.id and s.owner = uid)) like all (words))
    and (nullif(trim(p_role), '') is null or (v.yes and p.roles ilike '%' || trim(p_role) || '%'))
    and (nullif(trim(p_city), '') is null or (v.yes and lower(p.city) = lower(trim(p_city))))
    and (p_event is null or exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = p.id
                                    and (r.status = 'going' or r.checked_in_at is not null)))
    and (coalesce(array_length(p_tags, 1), 0) = 0
         or (v.yes and (select bool_and(exists (select 1 from unnest(coalesce(p.interests, '{}')) i where lower(i) = lower(t))) from unnest(p_tags) t)))
    and (coalesce(array_length(p_contact_tags, 1), 0) = 0
         or (select bool_and(exists (select 1 from public.contact_tags ct where ct.owner = uid and ct.contact = p.id and lower(ct.tag) = lower(t)))
             from unnest(p_contact_tags) t));
end $$;

-- ---------- public.group_candidates ----------
-- Groups, the people to pick from: name and picture only for someone you can't see in full.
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
    select p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, case when v.yes then p.handle end as handle, p.first_name, p.last_name,
           case when v.yes then p.roles end as roles, case when v.yes then p.city end as city, case when v.yes then p.company end as company,
           p.avatar_path, case when v.yes then p.interests end as interests,
           case when exists (select 1 from public.connections c where c.status = 'accepted'
                             and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id)))
                then 'connected' else 'on_app' end as kind,
           true as has_email
    from private.group_filter(p_business, q, p_role, p_city, p_event, p_tags, p_contact_tags) f join public.profiles p on p.id = f.profile_id
    cross join lateral (select private.sees_in_full(uid, p.id) as yes) v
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

-- ---------- private.post_card ----------
-- A post on a board (board_posts_page): the author's name and picture only unless you may see them in full.
create or replace function private.post_card(p public.board_posts) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('id', p.id, 'kind', p.kind, 'title', p.title, 'fields', p.fields, 'created_at', p.created_at,
    'hidden', p.hidden_at is not null, 'answered', p.answer_reply is not null, 'pinned', p.pinned_at is not null,
    'replies', (select count(*) from public.board_replies r where r.post_id = p.id and r.hidden_at is null),
    'bell', (select scope from public.board_bells x where x.post_id = p.id and x.reply_id is null and x.person_id is null and x.profile_id = auth.uid()),
    'fav', exists (select 1 from public.board_favs x where x.post_id = p.id and x.reply_id is null and x.profile_id = auth.uid()),
    'author', (select jsonb_build_object('id', a.id, 'handle', case when v.yes then a.handle end, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
                                         'roles', case when v.yes then a.roles end, 'company', case when v.yes then a.company end, 'avatar_path', a.avatar_path)
               from public.profiles a cross join lateral (select private.sees_in_full(auth.uid(), a.id) as yes) v where a.id = p.author));
$$;

-- ---------- public.board_post ----------
-- A thread: the same for the post's author and each reply's.
create or replace function public.board_post(p_post uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare p record; mod boolean;
begin
  select * into p from public.board_posts where id = p_post;
  if p.id is null or not private.in_board(p.board_id) then return null; end if;
  mod := private.can_moderate(p.board_id);
  if p.hidden_at is not null and not mod and p.author is distinct from auth.uid() then return jsonb_build_object('hidden', true); end if;
  update public.notifications set seen_at = now() where profile_id = auth.uid() and post_id = p_post and seen_at is null;
  return jsonb_build_object('id', p.id, 'board_id', p.board_id, 'board', (select name from public.boards where id = p.board_id),
    'rights_note', (select rights_note from public.boards where id = p.board_id),
    'kind', p.kind, 'title', p.title, 'body', p.body, 'fields', p.fields, 'created_at', p.created_at,
    'hidden', p.hidden_at is not null, 'answer_reply', p.answer_reply, 'pinned', p.pinned_at is not null,
    'mine', p.author = auth.uid(), 'moderator', mod,
    'bell', (select scope from public.board_bells x where x.post_id = p.id and x.reply_id is null and x.person_id is null and x.profile_id = auth.uid()),
    'fav', exists (select 1 from public.board_favs x where x.post_id = p.id and x.reply_id is null and x.profile_id = auth.uid()),
    'bell_people', coalesce((select jsonb_agg(x.person_id) from public.board_bells x where x.post_id = p.id and x.person_id is not null and x.profile_id = auth.uid()), '[]'::jsonb),
    'author', (select jsonb_build_object('id', a.id, 'handle', case when v.yes then a.handle end, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
               'roles', case when v.yes then a.roles end, 'company', case when v.yes then a.company end, 'avatar_path', a.avatar_path)
               from public.profiles a cross join lateral (select private.sees_in_full(auth.uid(), a.id) as yes) v where a.id = p.author),
    'replies', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'parent_id', r.parent_id, 'body', case when r.hidden_at is null or mod then r.body end,
        'hidden', r.hidden_at is not null, 'created_at', r.created_at, 'mine', r.author = auth.uid(),
        'useful', (select count(*) from public.board_useful u where u.reply_id = r.id),
        'i_found_useful', exists (select 1 from public.board_useful u where u.reply_id = r.id and u.profile_id = auth.uid()),
        'bell', exists (select 1 from public.board_bells x where x.reply_id = r.id and x.profile_id = auth.uid()),
        'fav', exists (select 1 from public.board_favs x where x.reply_id = r.id and x.profile_id = auth.uid()),
        'author', (select jsonb_build_object('id', a.id, 'handle', case when v.yes then a.handle end, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
                   'roles', case when v.yes then a.roles end, 'company', case when v.yes then a.company end, 'avatar_path', a.avatar_path)
               from public.profiles a cross join lateral (select private.sees_in_full(auth.uid(), a.id) as yes) v where a.id = r.author))
        order by (r.id = p.answer_reply) desc, r.created_at)
      from public.board_replies r where r.post_id = p.id), '[]'::jsonb));
end $$;

-- ---------- public.board_members_list ----------
-- A board's members: name and picture only for someone you can't see in full.
create or replace function public.board_members_list(p_board uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.in_board(p_board) then coalesce(jsonb_agg(jsonb_build_object('profile_id', p.id, 'handle', case when v.yes then p.handle end,
      'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'roles', case when v.yes then p.roles end, 'company', case when v.yes then p.company end,
      'avatar_path', p.avatar_path, 'moderator', m.role = 'moderator') order by m.role desc, lower(p.first_name)), '[]'::jsonb) end
  from public.board_members m join public.profiles p on p.id = m.profile_id
  cross join lateral (select private.sees_in_full(auth.uid(), p.id) as yes) v
  where m.board_id = p_board and p.deleting_at is null;
$$;

-- ---------- public.board_mention_search ----------
-- The @ picker: someone you can't see in full matches by name only and comes back with no role or company.
create or replace function public.board_mention_search(p_board uuid, q text) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.in_board(p_board) and length(trim(coalesce(q, ''))) > 0 then jsonb_build_object(
    'people', coalesce((select jsonb_agg(x) from (select jsonb_build_object('id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
        'sub', case when v.yes then concat_ws(' · ', nullif(p.roles, ''), nullif(p.company, '')) else '' end) x
      from public.board_members m join public.profiles p on p.id = m.profile_id
      cross join lateral (select private.sees_in_full(auth.uid(), p.id) as yes) v
      where m.board_id = p_board and p.id <> auth.uid() and p.deleting_at is null
        and (trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) || case when v.yes then ' ' || p.handle || ' ' || coalesce(p.aka, '') else '' end) ilike '%' || trim(q) || '%'
      order by lower(p.first_name) limit 6) s), '[]'::jsonb),
    'businesses', coalesce((select jsonb_agg(x) from (select jsonb_build_object('id', b.id, 'name', b.name) x
      from public.businesses b where b.name ilike '%' || trim(q) || '%' order by length(b.name), lower(b.name) limit 4) s), '[]'::jsonb)) end;
$$;

-- ---------- public.board_requests ----------
-- People asking to join a board, for its moderators: name and picture only for someone they can't see in full.
create or replace function public.board_requests(p_board uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.can_moderate(p_board) then coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'note', r.note, 'created_at', r.created_at,
      'profile_id', p.id, 'handle', case when v.yes then p.handle end, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
      'roles', case when v.yes then p.roles end, 'company', case when v.yes then p.company end, 'city', case when v.yes then p.city end, 'avatar_path', p.avatar_path) order by r.created_at), '[]'::jsonb) end
  from public.board_requests r join public.profiles p on p.id = r.profile_id
  cross join lateral (select private.sees_in_full(auth.uid(), p.id) as yes) v
  where r.board_id = p_board and r.decided_at is null;
$$;

-- ---------- public.board_requests_page ----------
-- The same, paged: the search box and the city sort see only what is shown.
create or replace function public.board_requests_page(p_board uuid, p_status text default 'waiting', p_q text default null,
  p_sort text default 'created_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  off int := greatest(coalesce(p_offset, 0), 0); st text := coalesce(p_status, 'waiting'); srt text := coalesce(p_sort, 'created_at'); r jsonb;
begin
  if not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  if st not in ('waiting', 'approved', 'turned_down', 'all') then raise exception 'bad status'; end if;
  if srt not in ('created_at', 'name', 'city', 'status', 'decided_at') then raise exception 'bad sort'; end if;
  with base as (
    select r.id, r.note, r.created_at, r.decided_at, r.decided_by, r.profile_id,
      case when r.decided_at is null then 'waiting' when r.approved then 'approved' else 'turned_down' end as status,
      case when v.yes then p.handle end as handle, p.first_name, p.last_name, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name,
      case when v.yes then p.roles end as roles, case when v.yes then p.company end as company, case when v.yes then p.city end as city, p.avatar_path
    from public.board_requests r join public.profiles p on p.id = r.profile_id and p.deleting_at is null
    cross join lateral (select private.sees_in_full((select auth.uid()), p.id) as yes) v
    where r.board_id = p_board
      and (pat is null or concat_ws(' ', p.first_name, p.last_name, case when v.yes then concat_ws(' ', p.handle, p.roles, p.company, p.city) end, r.note) ilike pat)),
  shown as (
    select b.*, case srt when 'name' then lower(b.name) when 'city' then lower(coalesce(b.city, '')) when 'status' then b.status
                         when 'decided_at' then to_char(b.decided_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US')
                         else to_char(b.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from base b where st = 'all' or b.status = st),
  pg as (
    select * from (select s.*, row_number() over (order by case when dsc then s.k end desc nulls last, case when not dsc then s.k end asc nulls last,
        s.created_at desc, s.id) as ord from shown s) n
    where ord > off and ord <= off + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('waiting', count(*) filter (where status = 'waiting'), 'approved', count(*) filter (where status = 'approved'),
                 'turned_down', count(*) filter (where status = 'turned_down'), 'all', count(*)) from base),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'note', x.note, 'created_at', x.created_at, 'status', x.status, 'decided_at', x.decided_at,
        'decided_by', case when x.decided_by is not null then (select jsonb_build_object('name', trim(coalesce(d.first_name, '') || ' ' || coalesce(d.last_name, '')), 'handle', case when private.sees_in_full((select auth.uid()), d.id) then d.handle end)
                                                               from public.profiles d where d.id = x.decided_by) end,
        'profile_id', x.profile_id, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'roles', x.roles, 'company', x.company, 'city', x.city, 'avatar_path', x.avatar_path,
        'member', exists (select 1 from public.board_members m where m.board_id = p_board and m.profile_id = x.profile_id))
      order by x.ord) from pg x), '[]'::jsonb)) into r;
  return r;
end $$;

-- ---------- private.biz_inbox_item ----------
-- A business's inbox item (business_inbox_page): the sender, and teammates' handles, name and picture only unless
-- the admin may see them in full.
create or replace function private.biz_inbox_item(p_id uuid) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object(
    'id', i.id, 'kind', i.kind, 'created_at', i.created_at, 'excerpt', case when i.kind = 'wire_claim' then null else i.excerpt end,
    'board_id', i.board_id, 'board', bd.name, 'post_id', i.post_id, 'reply_id', i.reply_id, 'post', p.title,
    'can_open', exists (select 1 from public.board_members m where m.board_id = i.board_id and m.profile_id = (select auth.uid())),
    'from', jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', case when v.yes then f.handle end,
              'roles', case when v.yes then f.roles end, 'company', case when v.yes then f.company end, 'city', case when v.yes then f.city end,
              'avatar_path', f.avatar_path),
    'promo', case when i.promo_id is not null then jsonb_build_object('id', wp.id, 'title', wp.title) end,
    'note', case when i.note_id is not null then jsonb_build_object('body', wn.body, 'also_into_it', wn.also_into_it, 'track', wn.track,
              'track_label', (select x->>'label' from jsonb_array_elements(wp.blocks) with ordinality t(x, k)
                              where x->>'type' = 'track' order by k offset greatest(coalesce(wn.track, 0) - 1, 0) limit 1),
              'hidden', wn.hidden_at is not null) end,
    'claim', case when i.claim_id is not null then jsonb_build_object('id', wc.id, 'status', wc.status, 'address', ws.address,
              'inbox_proven', wc.inbox_proven_at is not null, 'consent', wc.consent,
              'promos', (select count(*) from public.wire_promos q where q.sender_id = wc.sender_id and q.business_id is null and q.state <> 'taken_down')) end,
    'handled_at', i.handled_at,
    'handled_by', case when i.handled_by is not null then jsonb_build_object('name', trim(coalesce(h.first_name, '') || ' ' || coalesce(h.last_name, '')), 'handle', case when private.sees_in_full((select auth.uid()), h.id) then h.handle end) end,
    'notes', coalesce((select jsonb_agg(jsonb_build_object('body', n.body, 'created_at', n.created_at,
                'by', trim(coalesce(na.first_name, '') || ' ' || coalesce(na.last_name, '')), 'handle', case when private.sees_in_full((select auth.uid()), na.id) then na.handle end) order by n.created_at)
              from public.business_inbox_notes n left join public.profiles na on na.id = n.author where n.item_id = i.id), '[]'::jsonb))
  from public.business_inbox i
  left join public.boards bd on bd.id = i.board_id
  left join public.board_posts p on p.id = i.post_id
  left join public.profiles f on f.id = i.from_profile
  left join public.profiles h on h.id = i.handled_by
  left join public.wire_promos wp on wp.id = i.promo_id
  left join public.wire_notes wn on wn.id = i.note_id
  left join public.wire_claims wc on wc.id = i.claim_id
  left join public.wire_senders ws on ws.id = wc.sender_id
  cross join lateral (select private.sees_in_full((select auth.uid()), f.id) as yes) v
  where i.id = p_id;
$$;

-- ---------- public.business_inbox ----------
-- The same, in the older unpaged inbox.
create or replace function public.business_inbox(p_business uuid, p_status text default 'new', p_kind text default 'all')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if not private.is_biz_admin(p_business) then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'new', (select count(*) from public.business_inbox where business_id = p_business and handled_at is null),
    'handled', (select count(*) from public.business_inbox where business_id = p_business and handled_at is not null),
    'kinds', (select jsonb_build_object(
        'wire_note', count(*) filter (where kind = 'wire_note'), 'wire_claim', count(*) filter (where kind = 'wire_claim'),
        'board_mention', count(*) filter (where kind = 'board_mention'))
      from public.business_inbox where business_id = p_business and handled_at is null),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'kind', i.kind, 'created_at', i.created_at, 'excerpt', case when i.kind = 'wire_claim' then null else i.excerpt end,
        'board_id', i.board_id, 'board', bd.name, 'post_id', i.post_id, 'reply_id', i.reply_id, 'post', p.title,
        'can_open', exists (select 1 from public.board_members m where m.board_id = i.board_id and m.profile_id = uid),
        'from', jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', case when v.yes then f.handle end,
                  'roles', case when v.yes then f.roles end, 'company', case when v.yes then f.company end, 'city', case when v.yes then f.city end,
                  'avatar_path', f.avatar_path),
        'promo', case when i.promo_id is not null then jsonb_build_object('id', wp.id, 'title', wp.title) end,
        'note', case when i.note_id is not null then jsonb_build_object('body', wn.body, 'also_into_it', wn.also_into_it, 'track', wn.track,
                  'track_label', (select x->>'label' from jsonb_array_elements(wp.blocks) with ordinality t(x, k)
                                  where x->>'type' = 'track' order by k offset greatest(coalesce(wn.track, 0) - 1, 0) limit 1),
                  'hidden', wn.hidden_at is not null) end,
        'claim', case when i.claim_id is not null then jsonb_build_object('id', wc.id, 'status', wc.status, 'address', ws.address,
                  'inbox_proven', wc.inbox_proven_at is not null, 'consent', wc.consent,
                  'promos', (select count(*) from public.wire_promos q where q.sender_id = wc.sender_id and q.business_id is null and q.state <> 'taken_down')) end,
        'handled_at', i.handled_at,
        'handled_by', case when i.handled_by is not null then jsonb_build_object('name', trim(coalesce(h.first_name, '') || ' ' || coalesce(h.last_name, '')), 'handle', case when private.sees_in_full(uid, h.id) then h.handle end) end,
        'notes', coalesce((select jsonb_agg(jsonb_build_object('body', n.body, 'created_at', n.created_at,
                    'by', trim(coalesce(na.first_name, '') || ' ' || coalesce(na.last_name, '')), 'handle', case when private.sees_in_full(uid, na.id) then na.handle end) order by n.created_at)
                  from public.business_inbox_notes n left join public.profiles na on na.id = n.author where n.item_id = i.id), '[]'::jsonb))
        order by i.created_at desc)
      from public.business_inbox i
      left join public.boards bd on bd.id = i.board_id
      left join public.board_posts p on p.id = i.post_id
      left join public.profiles f on f.id = i.from_profile
      left join public.profiles h on h.id = i.handled_by
      left join public.wire_promos wp on wp.id = i.promo_id
      left join public.wire_notes wn on wn.id = i.note_id
      left join public.wire_claims wc on wc.id = i.claim_id
      left join public.wire_senders ws on ws.id = wc.sender_id
      cross join lateral (select private.sees_in_full(uid, f.id) as yes) v
      where i.business_id = p_business
        and (p_kind = 'all' or i.kind = p_kind)
        and (p_status = 'all' or (p_status = 'handled') = (i.handled_at is not null))), '[]'::jsonb));
end $$;

-- ---------- public.business_inbox_page ----------
-- The inbox search matches a sender's handle only if the admin may see them in full.
create or replace function public.business_inbox_page(p_business uuid, p_status text default 'open', p_kind text default null,
  p_q text default null, p_sort text default 'created_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  off int := greatest(coalesce(p_offset, 0), 0); st text := coalesce(p_status, 'open'); srt text := coalesce(p_sort, 'created_at'); r jsonb;
begin
  if not private.is_biz_admin(p_business) then raise exception 'admins only'; end if;
  if st not in ('open', 'done', 'all') then raise exception 'bad status'; end if;
  if p_kind is not null and p_kind not in ('board_mention', 'wire_note', 'wire_claim') then raise exception 'bad kind'; end if;
  if srt not in ('created_at', 'from', 'kind', 'status') then raise exception 'bad sort'; end if;
  with base as (
    select i.id, i.kind, i.created_at, i.handled_at, lower(trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, ''))) as from_name
    from public.business_inbox i
    left join public.profiles f on f.id = i.from_profile
    left join public.boards bd on bd.id = i.board_id
    left join public.wire_promos wp on wp.id = i.promo_id
    left join public.wire_notes wn on wn.id = i.note_id
    left join public.wire_claims wc on wc.id = i.claim_id
    left join public.wire_senders ws on ws.id = wc.sender_id
    where i.business_id = p_business
      and (pat is null or concat_ws(' ', f.first_name, f.last_name, case when private.sees_in_full((select auth.uid()), f.id) then f.handle end, case when i.kind <> 'wire_claim' then i.excerpt end,
             bd.name, wp.title, case when wn.hidden_at is null then wn.body end, ws.address) ilike pat)),
  filt as (select b.* from base b where p_kind is null or b.kind = p_kind),
  shown as (
    select f.*, case srt when 'from' then f.from_name when 'kind' then f.kind
                         when 'status' then case when f.handled_at is null then '0' else '1' end
                         else to_char(f.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from filt f where st = 'all' or (st = 'done') = (f.handled_at is not null)),
  pg as (
    select * from (select s.*, row_number() over (order by case when dsc then s.k end desc nulls last, case when not dsc then s.k end asc nulls last,
        s.created_at desc, s.id) as ord from shown s) n
    where ord > off and ord <= off + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('open', count(*) filter (where handled_at is null), 'done', count(*) filter (where handled_at is not null), 'all', count(*)) from filt),
    'total', (select count(*) from shown),
    'kinds', (select coalesce(jsonb_object_agg(z.kind, z.n), '{}'::jsonb)
              from (select b.kind, count(*) as n from base b where st = 'all' or (st = 'done') = (b.handled_at is not null) group by b.kind) z),
    'rows', coalesce((select jsonb_agg(private.biz_inbox_item(x.id) order by x.ord) from pg x), '[]'::jsonb)) into r;
  return r;
end $$;

-- ---------- public.business_contacts_table ----------
-- A business's contacts: followers, guests and people it added show name and picture only unless the teammate
-- asking may see them in full; search, filters, sorts and facets treat their details as empty.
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
    select x.person as id, 'member'::text as kind, case when v.yes then p.handle end as handle, p.first_name, p.last_name,
      trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, case when v.yes then p.aka end as aka,
      case when v.yes then p.roles end as roles, case when v.yes then p.city end as city, p.avatar_path,
      case when v.yes then coalesce(wb.name, p.company) end as business, case when v.yes then wb.handle end as business_handle,
      case when v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false) then au.email::text end as email,
      not (v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false)) as email_hidden,
      x.follower, x.follow_since, x.guest, x.guest_events, x.added, x.contact_id, x.offline_id, x.since,
      exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business) as has_left,
      not exists (select 1 from public.group_optouts go where go.profile_id = p.id and go.business_id = p_business)
        and (x.follower or coalesce(pp.business_groups, true)) as can_add,
      private.biz_stopped(p.id, p_business) as stopped,
      case when v.yes then private.role_terms(variadic array_prepend(p.roles, array(select w.title from public.work_emails w where w.profile_id = p.id)))
           else '{}'::text[] end as role_terms,
      case when v.yes then (select s.txt from private.search_text s where s.kind = 'profile' and s.key = p.id)
           else private.search_norm(p.first_name, p.last_name) end as txt,
      false as gone
    from per x
    join public.profiles p on p.id = x.member_id and p.deleting_at is null and not p.backoffice
    join auth.users au on au.id = p.id
    left join public.profile_private pp on pp.id = p.id
    cross join lateral (select private.sees_in_full(uid, p.id) as yes) v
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

-- ---------- public.my_network ----------
-- Your network web: no handle for someone you can't see in full (an introduction can show a stranger).
CREATE OR REPLACE FUNCTION public.my_network()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with me as (select auth.uid() as id),
  contacts as (
    select case when c.requester = me.id then c.addressee else c.requester end as id, c.face_id, c.face_owner
    from connections c, me where c.status = 'accepted' and me.id in (c.requester, c.addressee)
  ),
  people as (
    select p.id, case when private.sees_in_full((select auth.uid()), p.id) then p.handle end as handle, p.first_name, p.last_name, p.avatar_path from profiles p where p.id in (select id from contacts)
    union
    select p.id, case when private.sees_in_full((select auth.uid()), p.id) then p.handle end as handle, p.first_name, p.last_name, p.avatar_path from profiles p, me where p.id = me.id
    union
    select p.id, case when private.sees_in_full((select auth.uid()), p.id) then p.handle end as handle, p.first_name, p.last_name, p.avatar_path from introductions i join profiles p on p.id in (i.introducer, i.person_a, i.person_b), me
    where me.id in (i.introducer, i.person_a, i.person_b)
  ),
  met as (
    select m.member_id, coalesce(m.event_id, m.log_event_id) as ev, coalesce(e.title, g.name) as title, coalesce(e.starts_at::date, g.happened_on) as on_date, (m.event_id is null) as is_log
    from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id, me
    where m.owner = me.id and m.member_id is not null
  )
  select jsonb_build_object(
    'me', (select id from me),
    'people', coalesce((select jsonb_agg(to_jsonb(p)) from people p), '[]'),
    'contacts', coalesce((select jsonb_agg(id) from contacts), '[]'),
    'events', coalesce((select jsonb_agg(distinct jsonb_build_object('id', ev, 'title', title, 'on', on_date, 'log', is_log)) from met), '[]'),
    'met', coalesce((select jsonb_agg(jsonb_build_object('person', member_id, 'event', ev)) from met), '[]'),
    'intros', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'by', i.introducer, 'a', i.person_a, 'b', i.person_b, 'on', i.created_at::date, 'note', i.note))
      from introductions i, me where me.id in (i.introducer, i.person_a, i.person_b)), '[]'));
$function$;

-- ---------- public.intros_for_me ----------
-- Introductions to you: no handle for the introducer or the other person unless you may see them in full.
create or replace function public.intros_for_me()
returns jsonb language sql stable security definer set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'note', i.note,
      'by', jsonb_build_object('id', b.id, 'handle', case when private.sees_in_full((select auth.uid()), b.id) then b.handle end, 'first_name', b.first_name, 'last_name', b.last_name),
      'other', jsonb_build_object('id', o.id, 'handle', case when private.sees_in_full((select auth.uid()), o.id) then o.handle end, 'first_name', o.first_name, 'last_name', o.last_name, 'avatar_path', o.avatar_path))
      order by i.created_at desc), '[]'::jsonb)
  from introductions i
  join profiles o on o.id = case when i.person_a = (select auth.uid()) then i.person_b else i.person_a end
  left join profiles b on b.id = i.introducer
  where (select auth.uid()) in (i.person_a, i.person_b) and o.deleting_at is null
    and not exists (select 1 from connections c where (c.requester = (select auth.uid()) and c.addressee = o.id) or (c.addressee = (select auth.uid()) and c.requester = o.id));
$function$;

-- ===== Second pass (review): notes in search, and the rest of the functions that named a person =====

-- ---------- private.sv_notes ----------
-- Search, your notes: a member linked to a note shows no handle unless you may see them in full.
create or replace function private.sv_notes(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  select row_number() over (order by c.happened_on desc, c.created_at desc),
    jsonb_build_object('id', c.id, 'body', left(c.body, 400), 'happened_on', c.happened_on,
      'links', (select jsonb_agg(jsonb_build_object('kind', l.kind, 'id', l.target, 'pinned', l.pinned_at is not null,
                  'name', case l.kind
                    when 'member' then (select trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) from public.profiles p where p.id = l.target)
                    when 'offline' then (select o.name from public.offline_contacts o where o.id = l.target and o.owner = uid)
                    when 'business' then (select b.name from public.businesses b where b.id = l.target)
                    when 'event' then (select e.title from public.events e where e.id = l.target)
                    when 'log' then (select g.name from public.my_log_events g where g.id = l.target and g.owner = uid) end,
                  'handle', case l.kind when 'member' then (select case when private.sees_in_full(uid, p.id) then p.handle end from public.profiles p where p.id = l.target)
                    when 'business' then (select b.handle from public.businesses b where b.id = l.target) end))
                from public.conversation_links l where l.conversation_id = c.id and l.owner = uid))
  from public.conversations c
  where c.owner = uid
    and (cardinality(words) = 0 or private.conversation_hay(uid, c.id) like all (words))
    and (f->>'about' is null or exists (select 1 from public.conversation_links l where l.conversation_id = c.id and l.owner = uid and l.target::text = f->>'about'))
    and (f->>'written' is null
         or (f->>'written' = 'month' and c.happened_on >= current_date - 31)
         or (f->>'written' = '3months' and c.happened_on >= current_date - 92)
         or (f->>'written' = 'year' and c.happened_on >= current_date - 366))
$$;

-- ---------- private.conversation_hay ----------
-- What a note is searched by: a linked member's company counts only if you may see them in full (their name always does).
create or replace function private.conversation_hay(uid uuid, cid uuid)
returns text language sql stable set search_path = '' as $$
  select concat_ws(' ',
    (select s.txt from private.search_text s where s.kind = 'conversation' and s.key = cid and s.owner = uid),
    (select private.search_norm(e.title, g.name) from public.conversations c left join public.events e on e.id = c.event_id
      left join public.my_log_events g on g.id = c.log_event_id where c.id = cid and c.owner = uid),
    (select private.search_norm(variadic array_agg(concat_ws(' ', p.first_name, p.last_name, case when private.sees_in_full(uid, p.id) then p.company end))) from public.conversation_links l join public.profiles p on p.id = l.target where l.conversation_id = cid and l.kind = 'member'),
    (select private.search_norm(variadic array_agg(concat_ws(' ', o.name, o.company))) from public.conversation_links l join public.offline_contacts o on o.id = l.target and o.owner = uid where l.conversation_id = cid and l.kind = 'offline')) $$;

-- ---------- public.my_notifications ----------
-- Notes for you: the actor's handle only if you may see them in full (a former member's gone_ handle stays, so the
-- screen can say "a former member").
create or replace function public.my_notifications(lim integer default 40, p_all boolean default false)
returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'created_at', n.created_at, 'seen', n.seen_at is not null,
      'board_id', n.board_id, 'board', b.name, 'post_id', n.post_id, 'post', p.title, 'reply_id', n.reply_id, 'count', n.count,
      'others', coalesce(array_length(array_remove(n.others, n.actor), 1), 0),
      'actor', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')), 'actor_handle', case when private.sees_in_full(auth.uid(), a.id) or a.handle ~ '^gone_[0-9a-f]{20}$' then a.handle end,
      'business_id', n.business_id, 'business', z.name, 'business_handle', z.handle, 'detail', n.detail)
      order by n.created_at desc), '[]'::jsonb)
  from (select * from public.notifications where profile_id = auth.uid() and (coalesce(p_all, false) or kind <> 'holiday_over')
        order by created_at desc limit least(greatest(coalesce(lim, 40), 1), 100)) n
  left join public.boards b on b.id = n.board_id left join public.board_posts p on p.id = n.post_id
  left join public.profiles a on a.id = n.actor left join public.businesses z on z.id = n.business_id;
$function$;

-- ---------- public.my_invites ----------
-- Event invites to you: the inviter's handle only if you may see them in full.
create or replace function public.my_invites() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('event_id', i.event_id, 'created_at', i.created_at, 'seen', i.seen_at is not null,
      'message', i.message,
      'from_id', p.id, 'from_name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'from_handle', case when private.sees_in_full(auth.uid(), p.id) then p.handle end,
      'business_id', b.id, 'business_name', b.name, 'business_handle', b.handle,
      'title', e.title, 'translations', e.translations, 'starts_at', e.starts_at, 'timezone', e.timezone, 'city', e.city)
      order by e.starts_at), '[]'::jsonb)
  from public.event_invites i join public.events e on e.id = i.event_id
  left join public.profiles p on p.id = i.invited_by left join public.businesses b on b.id = i.business_id
  where i.profile_id = auth.uid() and not coalesce(e.cancelled, false) and coalesce(e.ends_at, e.starts_at) > now()
    and not exists (select 1 from public.rsvps r where r.event_id = i.event_id and r.profile_id = i.profile_id);
$$;

-- ---------- public.event_invite_people ----------
-- Who an event's host invited: handle only for people the host may see in full.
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
    select o.name, jsonb_build_object(
      'guest', true, 'guest_id', gi.id, 'name', o.name, 'invited_at', gi.created_at,
      'emailed_at', coalesce(gi.emailed_at, gi.email_held_at), 'delivered_at', coalesce(gi.delivered_at, gi.email_held_at),
      'opened_at', gi.opened_at, 'open_count', gi.open_count,
      'clicked_at', gi.clicked_at, 'bounced', gi.bounced_at is not null, 'rsvp', gi.rsvp)
    from public.guest_invites gi join public.offline_contacts o on o.id = gi.offline_id
    where gi.event_id = p_event) x;
$function$;

-- ---------- public.team_invites_waiting ----------
-- Team invites waiting: handle only for people the admin may see in full.
create or replace function public.team_invites_waiting(p_business uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
begin
  if (select auth.uid()) is null or not private.is_business_admin(p_business) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.team_invites_expire(p_business, null);
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'profile_id', p.id, 'handle', case when private.sees_in_full((select auth.uid()), p.id) then p.handle end, 'first_name', p.first_name,
      'last_name', p.last_name, 'avatar_path', p.avatar_path, 'title', i.title, 'created_at', i.created_at) order by i.created_at desc)
    from public.team_invites i join public.profiles p on p.id = i.profile_id
    where i.business_id = p_business and i.answer is null), '[]'::jsonb);
end $$;

-- ---------- public.business_network ----------
-- A business's network web: handle only for people the admin may see in full.
create or replace function public.business_network(b uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare res jsonb;
begin
  if not private.is_business_admin(b) then raise exception 'not allowed'; end if;
  with fam as (select id from businesses where id = b or parent_id = b),
  team as (select distinct bm.profile_id as id from business_members bm where bm.business_id in (select id from fam)),
  evs as (select e.id, e.title, e.starts_at::date as on_date from events e where e.business_id in (select id from fam) and not e.cancelled order by e.starts_at desc limit 40),
  came as (select r.event_id, r.profile_id from rsvps r join evs on evs.id = r.event_id
           where r.status = 'going' and (r.visibility = 'public' or r.checked_in_at is not null)),
  faced as (select c.face_owner as member, case when c.requester = c.face_owner then c.addressee else c.requester end as contact
            from connections c join work_emails w on w.id = c.face_id
            where c.status = 'accepted' and w.business_id in (select id from fam) and c.face_owner in (select id from team)),
  ids as (select id from team union select profile_id from came union select contact from faced)
  select jsonb_build_object(
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'handle', case when private.sees_in_full((select auth.uid()), p.id) then p.handle end, 'first_name', p.first_name, 'last_name', p.last_name, 'avatar_path', p.avatar_path, 'team', p.id in (select id from team)))
      from profiles p where p.id in (select id from ids)), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'title', title, 'on', on_date)) from evs), '[]'),
    'came', coalesce((select jsonb_agg(jsonb_build_object('event', event_id, 'person', profile_id)) from came), '[]'),
    'faced', coalesce((select jsonb_agg(jsonb_build_object('member', member, 'contact', contact)) from faced), '[]'),
    -- made through the business: a team member introducing two people they know through its work faces
    'intros', coalesce((select jsonb_agg(jsonb_build_object('by', i.introducer, 'a', i.person_a, 'b', i.person_b))
      from introductions i
      where exists (select 1 from faced f where f.member = i.introducer and f.contact = i.person_a)
        and exists (select 1 from faced f where f.member = i.introducer and f.contact = i.person_b)), '[]')) into res;
  return res;
end $function$;

-- ---------- public.my_email_prefs ----------
-- Who you get email from: a person's handle only if you may see them in full.
create or replace function public.my_email_prefs() returns jsonb
language sql stable security definer set search_path = '' as $$
  with me as (select (select auth.uid()) as id),
  senders as (
    select 'business'::text as sk, f.business_id as sid from public.business_follows f, me where f.profile_id = me.id
    union select h.sender_kind, h.sender_id from public.hear_from h, me where h.profile_id = me.id and h.kind <> 'promos'
  )
  select case when (select id from me) is null then null else jsonb_build_object(
    'all', coalesce(private.newest_consent((select id from me), 'all'), true),
    'invites', coalesce(private.newest_consent((select id from me), 'invites'), false),
    'news', coalesce(private.newest_consent((select id from me), 'news'), false),
    'reminders', coalesce(private.newest_consent((select id from me), 'reminders'),
                          (select k.default_on from private.message_kinds k where k.kind = 'reminders'), true),
    'snoozed_until', (select emails_snoozed_until from public.profile_private where id = (select id from me)),
    'senders', coalesce((select jsonb_agg(x order by lower(x->>'name')) from (
      select jsonb_build_object('sender_kind', s.sk, 'sender_id', s.sid,
        'name', case when s.sk = 'business' then b.name else private.person_name(s.sid) end,
        'handle', case when s.sk = 'business' then b.handle else case when private.sees_in_full((select id from me), p.id) then p.handle end end,
        'picture', case when s.sk = 'business' then b.logo_path else p.avatar_path end,
        'follows', f.business_id is not null, 'since', f.created_at,
        'invites', private.sender_on((select id from me), s.sk, s.sid, 'invites'),
        'news', case when f.business_id is not null then private.sender_on((select id from me), s.sk, s.sid, 'news') end,
        'muted', exists (select 1 from public.hear_from h where h.profile_id = (select id from me) and h.sender_kind = s.sk and h.sender_id = s.sid and h.state = 'muted' and h.kind <> 'promos'),
        'snoozed_until', (select max(h.until) from public.hear_from h where h.profile_id = (select id from me) and h.sender_kind = s.sk
                            and h.sender_id = s.sid and h.state = 'snoozed' and h.until > now()),
        'how', case
          when f.business_id is not null then 'follow'
          when s.sk = 'business' and exists (select 1 from public.business_members m where m.business_id = s.sid and m.profile_id = (select id from me)) then 'team'
          when s.sk = 'person' and exists (select 1 from public.connections c where c.status = 'accepted'
                 and ((c.requester = (select id from me) and c.addressee = s.sid) or (c.addressee = (select id from me) and c.requester = s.sid))) then 'contact'
          when s.sk = 'business' and exists (select 1 from public.rsvps r join public.events e on e.id = r.event_id
                 where r.profile_id = (select id from me) and e.business_id = s.sid) then 'event'
          else null end) as x
      from senders s
      left join public.businesses b on s.sk = 'business' and b.id = s.sid
      left join public.profiles p on s.sk = 'person' and p.id = s.sid
      left join public.business_follows f on s.sk = 'business' and f.business_id = s.sid and f.profile_id = (select id from me)
      where (s.sk = 'business' and b.id is not null) or (s.sk = 'person' and p.id is not null)) y), '[]'::jsonb)) end;
$$;

-- ---------- private.wire_promo_people_inner ----------
-- Who is into a promo, for its business's team: name and picture only unless they may see the person in full
-- (our own admins see all, as before).
create or replace function private.wire_promo_people_inner(p_promo uuid, p_kind text default 'into_it', p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; lim int := least(greatest(coalesce(p_limit, 50), 1), 500); off int := greatest(coalesce(p_offset, 0), 0);
begin
  select * into p from public.wire_promos where id = p_promo;
  if p.id is null or p.business_id is null or not (private.wire_biz_member(p.business_id) or private.is_admin()) then raise exception 'team only'; end if;
  if p_kind = 'notes' then
    return jsonb_build_object('total', (select count(*) from public.wire_notes where promo_id = p.id and hidden_at is null),
      'items', coalesce((select jsonb_agg(x order by (x->>'at')::timestamptz desc) from (
        select jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.handle end,
          'roles', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.roles end, 'company', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.company end, 'city', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.city end, 'avatar_path', f.avatar_path,
          'body', n.body, 'track', n.track, 'also_into_it', n.also_into_it, 'at', n.at,
          'item', (select jsonb_build_object('id', i.id, 'handled', i.handled_at is not null) from public.business_inbox i where i.note_id = n.id)) x
        from public.wire_notes n join public.profiles f on f.id = n.profile_id
        where n.promo_id = p.id and n.hidden_at is null order by n.at desc limit lim offset off) q), '[]'::jsonb));
  end if;
  return jsonb_build_object('total', (select count(*) from public.wire_reactions where promo_id = p.id and reaction = 'into_it'),
    'items', coalesce((select jsonb_agg(x order by (x->>'at')::timestamptz desc) from (
      select jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.handle end,
        'roles', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.roles end, 'company', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.company end, 'city', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.city end, 'avatar_path', f.avatar_path, 'at', r.at,
        'has_note', exists (select 1 from public.wire_notes n where n.promo_id = p.id and n.profile_id = r.profile_id and n.hidden_at is null)) x
      from public.wire_reactions r join public.profiles f on f.id = r.profile_id
      where r.promo_id = p.id and r.reaction = 'into_it' order by r.at desc limit lim offset off) q), '[]'::jsonb));
end $$;

-- ---------- private.wire_stats_export_inner ----------
-- The same in the promo export.
create or replace function private.wire_stats_export_inner(p_business uuid, p_kind text, p_from timestamptz default null, p_to timestamptz default null, p_promo uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare ids uuid[];
begin
  if not (private.wire_biz_member(p_business) or private.is_admin()) then raise exception 'team only'; end if;
  select coalesce(array_agg(id order by published_at), '{}') into ids from public.wire_promos
  where business_id = p_business and published_at is not null and state in ('published', 'unclaimed', 'taken_down')
    and (p_promo is null or id = p_promo) and (p_from is null or published_at >= p_from) and (p_to is null or published_at < p_to);
  if p_kind = 'summary' then
    return coalesce((select jsonb_agg(jsonb_build_object('promo', p.title, 'sent', p.published_at, 'audience', p.audience, 'state', p.state) || private.wire_promo_numbers(p.id) order by p.published_at)
      from public.wire_promos p where p.id = any(ids)), '[]'::jsonb);
  elsif p_kind = 'audience' then
    return coalesce((select jsonb_agg(jsonb_build_object('promo', p.title, 'sent', p.published_at, 'route', r.via,
        'group', case when r.via = 'group' then (select name from public.groups where id = r.via_ref) end,
        'person', case when r.via = 'person_follow' then (select trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')) from public.profiles where id = r.via_ref) end,
        'reached', r.n,
        'opened', (select count(distinct e.profile_id) from public.wire_events e join public.wire_reach x on x.promo_id = e.promo_id and x.profile_id = e.profile_id
                   where e.promo_id = p.id and e.kind = 'opened' and x.via = r.via and x.via_ref is not distinct from r.via_ref),
        'into_it', (select count(*) from public.wire_reactions w join public.wire_reach x on x.promo_id = w.promo_id and x.profile_id = w.profile_id
                   where w.promo_id = p.id and w.reaction = 'into_it' and x.via = r.via and x.via_ref is not distinct from r.via_ref))
        order by p.published_at, r.n desc)
      from public.wire_promos p join (select promo_id, via, via_ref, count(*) as n from public.wire_reach where promo_id = any(ids) group by 1, 2, 3) r on r.promo_id = p.id), '[]'::jsonb);
  elsif p_kind = 'reactions' then
    return coalesce((select jsonb_agg(x order by x->>'at') from (
      select jsonb_build_object('promo', p.title, 'name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.handle end,
        'roles', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.roles end, 'company', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.company end, 'city', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.city end, 'reaction', 'into_it', 'track', null, 'note', null, 'at', r.at) x
      from public.wire_reactions r join public.wire_promos p on p.id = r.promo_id join public.profiles f on f.id = r.profile_id
      where r.promo_id = any(ids) and r.reaction = 'into_it'
      union all
      select jsonb_build_object('promo', p.title, 'name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.handle end,
        'roles', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.roles end, 'company', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.company end, 'city', case when private.is_admin() or private.sees_in_full((select auth.uid()), f.id) then f.city end, 'reaction', 'note', 'track', n.track, 'note', n.body, 'at', n.at)
      from public.wire_notes n join public.wire_promos p on p.id = n.promo_id join public.profiles f on f.id = n.profile_id
      where n.promo_id = any(ids) and n.hidden_at is null
      limit 10000) q), '[]'::jsonb);
  end if;
  raise exception 'bad kind';
end $$;
