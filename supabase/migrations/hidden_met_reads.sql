-- Hidden events, ticket 08: a member's own "met at" records and notes follow the helper. Database only.
-- Spec: vault App/Tickets/hidden-events/spec.md, story 13. Tim, 22 Dec: "Yes, hide the name" (the record is kept).
--
-- What changes
--   A member's record that they met someone at an event, or a note about one, stays theirs after they can no longer see
--   the event: the record comes back with its event id, and the event's title, translations and date come back empty.
--   Every place below that joins events from met_at, or from a note's event, now asks private.can_see_event (ticket 01,
--   20261221044334_hidden_events_helper.sql) on the join, so the row survives with no event beside it. Nothing stored
--   is changed: if the member becomes a reader again, the name is back.
--   1. The texts a search is matched on (member_hay, offline_hay, conversation_hay): the event's title is left out, so
--      its words no longer find the contact or the note. They take the member's id while the helper answers for the
--      signed-in member: their only callers are sv_people, sv_notes and search_all, which pass auth.uid(), and what
--      they return is never stored (the kept texts in private.search_text hold no event title but the event's own).
--   2. Search: sv_people and search_all (the "met at" beside a person), sv_notes (a note's link to the event keeps its
--      id and has no name), search_v2 (the event is no longer offered under "Where you met" or a note's "About").
--   3. Contacts: my_contact_dates (falls to the next met record with a date, else none), my_network, my_contacts_table
--      and my_contacts_page (the met entry keeps its kind and id: it is kept by m.event_id, no longer by e.id),
--      my_following (its ref stays the record's event id). my_contacts_table's "events attended" (the filter's list,
--      and who it matches) counts neither your own RSVP nor your own met-at at an event you can't see. Its other
--      source, events you run, needs no change: whoever runs a hidden event is one of its readers.
--   With no hidden event (none can exist until ticket 04) every one of them answers exactly as before.
--
-- Left as they are, on purpose
--   sv_people's met_at filter and my_contacts_table's event filter match the caller's own records by id only and return
--   nothing of the event, so an id the member already holds still finds the people they met there.
--
-- Where these texts come from
--   Each function is its live text, read from the database (staging, 22 Dec 2026), with only the lines above changed;
--   signatures, settings and grants as they were. Not from the migration files: 20261218055719_lists_names_added.sql
--   and 20261218210000_lists_old_names_gone.sql rewrote functions inside the database, so no file holds the current
--   text of my_contacts_table, and copying one would undo them.
-- Only replaces functions. Safe to run twice.

-- 1. The search texts -------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.member_hay(uid uuid, pid uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select concat_ws(' ',
    (select s.txt from private.search_text s where s.kind = 'profile' and s.key = pid),
    (select s.txt from private.search_text s where s.kind = 'note' and s.key = pid and s.owner = uid),
    (select string_agg(s.txt, ' ') from public.conversation_links l join private.search_text s on s.kind = 'conversation' and s.key = l.conversation_id and s.owner = uid
      where l.owner = uid and l.kind = 'member' and l.target = pid),
    (select private.search_norm(variadic array_agg(coalesce(e.title, g.name))) from public.met_at m left join public.events e on e.id = m.event_id and private.can_see_event(e.id)
      left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid where m.owner = uid and m.member_id = pid),
    (select private.search_norm(variadic array_agg(b.name || ' ' || coalesce(bm.title, ''))) from public.business_members bm join public.businesses b on b.id = bm.business_id where bm.profile_id = pid),
    (select private.search_norm(variadic array_agg(coalesce(b.name, '') || ' ' || coalesce(w.title, ''))) from public.work_emails w left join public.businesses b on b.id = w.business_id where w.profile_id = pid)) $function$;

CREATE OR REPLACE FUNCTION private.offline_hay(uid uuid, oid uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select concat_ws(' ',
    (select s.txt from private.search_text s where s.kind = 'offline' and s.key = oid and s.owner = uid),
    (select string_agg(s.txt, ' ') from public.conversation_links l join private.search_text s on s.kind = 'conversation' and s.key = l.conversation_id and s.owner = uid
      where l.owner = uid and l.kind = 'offline' and l.target = oid),
    (select private.search_norm(variadic array_agg(coalesce(e.title, g.name))) from public.met_at m left join public.events e on e.id = m.event_id and private.can_see_event(e.id)
      left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid where m.owner = uid and m.offline_id = oid)) $function$;

CREATE OR REPLACE FUNCTION private.conversation_hay(uid uuid, cid uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select concat_ws(' ',
    (select s.txt from private.search_text s where s.kind = 'conversation' and s.key = cid and s.owner = uid),
    (select private.search_norm(e.title, g.name) from public.conversations c left join public.events e on e.id = c.event_id and private.can_see_event(e.id)
      left join public.my_log_events g on g.id = c.log_event_id where c.id = cid and c.owner = uid),
    (select private.search_norm(variadic array_agg(concat_ws(' ', p.first_name, p.last_name, case when private.sees_in_full(uid, p.id) then p.company end))) from public.conversation_links l join public.profiles p on p.id = l.target where l.conversation_id = cid and l.kind = 'member'),
    (select private.search_norm(variadic array_agg(concat_ws(' ', o.name, o.company))) from public.conversation_links l join public.offline_contacts o on o.id = l.target and o.owner = uid where l.conversation_id = cid and l.kind = 'offline')) $function$;

-- 2. Search -----------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION private.sv_people(uid uuid, words text[], f jsonb, sortby text)
 RETURNS TABLE(ord bigint, item jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
      'met', (select coalesce(e.title, g.name) from public.met_at m left join public.events e on e.id = m.event_id and private.can_see_event(e.id)
                left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid
              where m.owner = uid and (m.member_id = k.id or m.offline_id = k.id)
              order by coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at) desc limit 1))
  from kept k
  left join public.profiles p on k.kind = 'member' and p.id = k.id
  left join public.offline_contacts o on k.kind = 'offline' and o.id = k.id
$function$;

CREATE OR REPLACE FUNCTION private.sv_notes(uid uuid, words text[], f jsonb, sortby text)
 RETURNS TABLE(ord bigint, item jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select row_number() over (order by c.happened_on desc, c.created_at desc),
    jsonb_build_object('id', c.id, 'body', left(c.body, 400), 'happened_on', c.happened_on,
      'links', (select jsonb_agg(jsonb_build_object('kind', l.kind, 'id', l.target, 'pinned', l.pinned_at is not null,
                  'name', case l.kind
                    when 'member' then (select trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) from public.profiles p where p.id = l.target)
                    when 'offline' then (select o.name from public.offline_contacts o where o.id = l.target and o.owner = uid)
                    when 'business' then (select b.name from public.businesses b where b.id = l.target)
                    when 'event' then (select e.title from public.events e where e.id = l.target and private.can_see_event(e.id))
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
$function$;

CREATE OR REPLACE FUNCTION public.search_v2(q text DEFAULT ''::text, p_kind text DEFAULT 'all'::text, p_filters jsonb DEFAULT '{}'::jsonb, p_sort text DEFAULT NULL::text, off integer DEFAULT 0, lim integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  uid uuid := (select auth.uid());
  qn text := private.search_norm(coalesce(q, ''));
  words text[];
  f jsonb := coalesce(p_filters, '{}'::jsonb);
  kinds text[] := array['people', 'businesses', 'events', 'boards', 'notes', 'help'];
  k text; n bigint; items jsonb; counts jsonb := '{}'::jsonb; results jsonb := '{}'::jsonb; total bigint := 0; facets jsonb := null;
  o integer := greatest(coalesce(off, 0), 0);
  l integer := least(greatest(coalesce(lim, 20), 1), 50);
begin
  if uid is null or not exists (select 1 from public.profiles where id = uid) then return null; end if;
  if p_kind is null or not (p_kind = 'all' or p_kind = any (kinds)) then raise exception 'unknown kind'; end if;
  words := array(select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
                 from regexp_split_to_table(trim(qn), '\s+') w where w <> '' limit 6);
  if p_kind = 'all' and cardinality(words) = 0 then
    return jsonb_build_object('counts', '{}'::jsonb, 'results', '{}'::jsonb, 'total', 0);
  end if;
  foreach k in array kinds loop
    execute format('select count(*) from private.sv_%s($1, $2, $3, $4)', k) into n using uid, words, '{}'::jsonb, p_sort;
    counts := counts || jsonb_build_object(k, n);
    if p_kind = 'all' or p_kind = k then
      execute format('select count(*), coalesce(jsonb_agg(item order by ord) filter (where ord > $5 and ord <= $5 + $6), ''[]'') from private.sv_%s($1, $2, $3, $4)', k)
        into n, items using uid, words, case when p_kind = k then f else '{}'::jsonb end, p_sort,
          case when p_kind = 'all' then 0 else o end, case when p_kind = 'all' then 3 else l end;
      results := results || jsonb_build_object(k, items);
      if p_kind = k then total := n; end if;
    end if;
  end loop;

  if p_kind = 'people' then
    facets := jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by c) from (select distinct p.city as c from public.profiles p
          where p.city is not null and p.id <> uid and p.deleting_at is null and (p.searchable or exists (select 1 from public.connections x
            where x.status = 'accepted' and ((x.requester = uid and x.addressee = p.id) or (x.addressee = uid and x.requester = p.id))))) s), '[]'),
      'tags', coalesce((select jsonb_agg(t order by t) from (select distinct tag as t from public.contact_tags where owner = uid) s), '[]'),
      'met_at', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'title', title) order by at desc) from (
          select distinct coalesce(e.id, g.id) as id, coalesce(e.title, g.name) as title, coalesce(e.starts_at, g.happened_on::timestamptz) as at
          from public.met_at m left join public.events e on e.id = m.event_id and private.can_see_event(e.id) left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid
          where m.owner = uid and coalesce(e.id, g.id) is not null) s), '[]'));
  elsif p_kind = 'businesses' then
    facets := jsonb_build_object('cities', coalesce((select jsonb_agg(c order by c) from (select distinct city as c from public.businesses where city is not null) s), '[]'));
  elsif p_kind = 'events' then
    facets := jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by c) from (select distinct city as c from public.events where city is not null and not coalesce(cancelled, false)
          and private.can_see_event(id)) s), '[]'),
      'hosts', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name) from public.businesses b
          where exists (select 1 from public.events e where e.business_id = b.id and private.can_see_event(e.id))), '[]'));
  elsif p_kind = 'boards' then
    facets := jsonb_build_object('boards', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name)
      from public.boards b join public.board_members m on m.board_id = b.id and m.profile_id = uid where b.archived_at is null), '[]'));
  elsif p_kind = 'notes' then
    facets := jsonb_build_object('about', coalesce((select jsonb_agg(x order by x->>'name') from (
      select distinct on (l.target) jsonb_build_object('id', l.target, 'kind', l.kind, 'name', case l.kind
          when 'member' then (select trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) from public.profiles p where p.id = l.target)
          when 'offline' then (select o.name from public.offline_contacts o where o.id = l.target and o.owner = uid)
          when 'business' then (select b.name from public.businesses b where b.id = l.target)
          when 'event' then (select e.title from public.events e where e.id = l.target and private.can_see_event(e.id))
          when 'log' then (select g.name from public.my_log_events g where g.id = l.target and g.owner = uid) end) as x
      from public.conversation_links l where l.owner = uid) s where x->>'name' is not null), '[]'));
  end if;

  return jsonb_build_object('counts', counts, 'results', results, 'total', total, 'facets', facets);
end $function$;

CREATE OR REPLACE FUNCTION public.search_all(q text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- events found by their words or their business's name, only those the helper lets in (hidden events 02)
  evhit as (select x.id from (select key as id from hit where kind = 'event' union select e.id from events e where e.business_id in (select id from bizhit)) x
            where private.can_see_event(x.id)),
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
        'met', (select coalesce(e.title, g.name) from met_at m left join events e on e.id = m.event_id and private.can_see_event(e.id) left join my_log_events g on g.id = m.log_event_id and g.owner = uid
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

-- 3. Contacts ---------------------------------------------------------------------------------------------------------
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
  select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, pp.birth_day, pp.birth_month,
         coalesce(mine.accepted_at, mine.created_at)::date, met.on_date, met.place
  from mine join profiles p on p.id = mine.other
  left join profile_private pp on pp.id = p.id
  left join met on met.member_id = p.id;
$function$;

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
    from met_at m left join events e on e.id = m.event_id and private.can_see_event(e.id) left join my_log_events g on g.id = m.log_event_id, me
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

CREATE OR REPLACE FUNCTION public.my_contacts_page(q text DEFAULT NULL::text, after_name text DEFAULT NULL::text, after_id uuid DEFAULT NULL::uuid, lim integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := auth.uid();
  words text[];
  n int := least(greatest(coalesce(lim, 50), 1), 200);
  res jsonb;
begin
  if uid is null or not exists (select 1 from profiles where id = uid) then return jsonb_build_object('items', '[]'::jsonb); end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(q, ''))), '\s+') w where w <> '' limit 6);
  with
  people as (
    select 'member'::text as kind, p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name,
      p.handle, p.first_name, p.last_name, p.aka, p.roles, p.city, p.company, p.avatar_path
    from connections c join profiles p on p.id = case when c.requester = uid then c.addressee else c.requester end
    where c.status = 'accepted' and (c.requester = uid or c.addressee = uid) and p.deleting_at is null
    union all
    select 'offline', o.id, o.name, null, null, null, null, o.roles, null, o.company, null
    from offline_contacts o where o.owner = uid
  ),
  matched as (
    select * from people x
    where coalesce(array_length(words, 1), 0) = 0
       or (case when x.kind = 'member' then
             concat_ws(' ', (select s.txt from private.search_text s where s.kind = 'profile' and s.key = x.id),
                            (select s.txt from private.search_text s where s.kind = 'note' and s.key = x.id and s.owner = uid))
           else (select s.txt from private.search_text s where s.kind = 'offline' and s.key = x.id and s.owner = uid) end) like all (words)
  ),
  page as (
    select * from matched
    where after_name is null or (name collate "und-x-icu", id) > (after_name collate "und-x-icu", after_id)
    order by name collate "und-x-icu", id
    limit n + 1
  ),
  shown as (select * from page order by name collate "und-x-icu", id limit n)
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', s.kind, 'id', s.id, 'handle', s.handle, 'first_name', s.first_name, 'last_name', s.last_name, 'name', s.name,
        'aka', s.aka, 'roles', s.roles, 'city', s.city, 'company', s.company, 'avatar_path', s.avatar_path,
        'met', (select jsonb_agg(jsonb_build_object('kind', case when m.event_id is not null then 'event' else 'log' end,
                  'id', coalesce(m.event_id, m.log_event_id), 'title', coalesce(e.title, g.name), 'translations', e.translations)
                  order by coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at))
                from met_at m left join events e on e.id = m.event_id and private.can_see_event(e.id) left join my_log_events g on g.id = m.log_event_id and g.owner = uid
                where m.owner = uid and (m.member_id = s.id or m.offline_id = s.id) and coalesce(m.event_id, g.id) is not null))
        order by s.name collate "und-x-icu", s.id) from shown s), '[]'::jsonb),
    'more', (select count(*) from page) > n,
    'next_name', (select name from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'next_id', (select id from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'total', case when after_name is null then (select count(*) from matched) end
  ) into res;
  return res;
end $function$;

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
      and (f_list is null or exists (select 1 from list_members gm join lists g on g.id = gm.list_id
                                      where gm.list_id = f_list and (gm.profile_id = x.id or gm.offline_id = x.id)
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
                 coalesce(e.title, g.name) as label, coalesce(m.event_id, g.id)::text as ref
            from met_at m left join events e on e.id = m.event_id and private.can_see_event(e.id) left join my_log_events g on g.id = m.log_event_id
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
