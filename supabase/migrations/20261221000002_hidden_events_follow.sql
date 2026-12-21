-- Hidden events, ticket 02: everything that hangs off an event follows the helper. Database only: nothing on screen
-- changes, and with no hidden event (none can exist until ticket 04) every read and write answers exactly as before.
-- Spec: vault App/Tickets/hidden-events/spec.md. Ticket 01 (20261221000001_hidden_events_helper.sql) made the helper,
-- private.can_see_event(e), for the signed-in member; every read here asks it, none works the rule out for itself.
--
-- What changes
--   1. Read rules: a hidden event's RSVPs ("see own and public rsvps") and organizers ("members read organizers") are
--      read only by those the helper lets in. What already narrowed the RSVPs (anonymous answers, your own, those who
--      run it) stays word for word. "members read series" asks private.can_see_series (2). event_invites_read and
--      "see own regular status" are unchanged: they show only your own rows, or rows to those who run the event.
--   2. private.can_see_series(s): a series has no hidden setting of its own until ticket 05, so until then a series
--      counts as hidden when one of its nights is hidden. Yes when no night of it is hidden, or when the member can see
--      at least one of its nights (by can_see_event). The series read rule, series_regular_count and "become a
--      regular" ask it.
--   3. Write rules that would let someone who isn't a reader, holding the id, make themselves one or put the event on
--      their own record: "rsvp yourself", "change own rsvp" (a with check sees the row as it was, so an uninvited
--      "not going" can't be turned into "going"), "become a regular"; and a member's own met-at (its event_id), notes (their
--      event_id) and a note's links (an 'event' target), by a trigger that asks only when the row is new or its event
--      changes, so a record already on an event that later became hidden stays editable. Rows already there are left
--      as they are.
--   4. Search: find_events, private.sv_events (an empty search lists every event), search_v2 (the events' cities and
--      hosts it offers as filters) and search_all (also every event of a business whose name matches, and so the
--      notes and contacts it finds through those events) return and match nothing of a hidden event the caller can't
--      see. With 3 shut, the *_hay search texts and the contacts functions need no change: they name only events on
--      the caller's own records.
--   5. business_network: a main business's admins no longer get an office's hidden events or their guests (an office's
--      hidden event is its own team's). contact_save: a hidden event the caller can't see is kept as no event, exactly
--      as an id that doesn't exist. private.holiday_notes_due counts only events that aren't hidden: it runs as a job
--      with no one signed in, and the count is a nicety.
--   Each function is its live text with only these lines changed; signatures, settings and grants as they were.
-- Safe to run twice.

-- 2. The series helper (made first: the series rules below ask it) ---------------------------------------------------
create or replace function private.can_see_series(s uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select not exists (select 1 from public.events n where n.series_id = s and n.visibility = 'hidden')
      or exists (select 1 from public.events n where n.series_id = s and private.can_see_event(n.id));
$$;
revoke all on function private.can_see_series(uuid) from public, anon;
grant execute on function private.can_see_series(uuid) to authenticated;   -- the read rule runs as the member

-- 1. Read rules -------------------------------------------------------------------------------------------------------
drop policy if exists "see own and public rsvps" on public.rsvps;
create policy "see own and public rsvps" on public.rsvps for select to authenticated
  using ((select private.is_member()) and private.can_see_event(event_id)
         and (profile_id = (select auth.uid()) or visibility = 'public' or private.is_event_host(event_id)));

drop policy if exists "members read organizers" on public.event_organizers;
create policy "members read organizers" on public.event_organizers for select to authenticated
  using ((select private.is_member()) and private.can_see_event(event_id));

drop policy if exists "members read series" on public.event_series;
create policy "members read series" on public.event_series for select to authenticated
  using ((select private.is_member()) and private.can_see_series(id));

-- 3. Write rules ------------------------------------------------------------------------------------------------------
drop policy if exists "rsvp yourself" on public.rsvps;
create policy "rsvp yourself" on public.rsvps for insert to authenticated
  with check (profile_id = (select auth.uid()) and checked_in_at is null and private.can_see_event(event_id));

drop policy if exists "change own rsvp" on public.rsvps;
create policy "change own rsvp" on public.rsvps for update to authenticated
  using (profile_id = (select auth.uid())) with check (profile_id = (select auth.uid()) and private.can_see_event(event_id));

drop policy if exists "become a regular" on public.series_regulars;
create policy "become a regular" on public.series_regulars for insert to authenticated
  with check (profile_id = (select auth.uid()) and private.can_see_series(series_id));

-- Your own records (met-at, notes, a note's links) are checked by a trigger, not their rules: a rule can't see the old
-- row, and a note or met-at already on an event that later became hidden to you must stay yours to edit and delete.
-- The helper is asked only when a row is new or its event changes to another one; an unchanged event, or taking the
-- event off, always passes. A link sent again unchanged (the app's upsert of a note's links) passes too. Only direct
-- writes by a member are checked, as their rules are: functions the app calls (owner) and the service role are not.
create or replace function private.own_record_event_check() returns trigger
language plpgsql set search_path to '' as $$
declare ev uuid; was uuid;
begin
  if current_user <> 'authenticated' then return new; end if;
  if tg_table_name = 'conversation_links' then
    if new.kind <> 'event' then return new; end if;
    ev := new.target;
    if tg_op = 'UPDATE' and old.kind = 'event' then was := old.target; end if;
    -- the same link sent again: it is already there, so it isn't new
    if tg_op = 'INSERT' and exists (select 1 from public.conversation_links l where l.conversation_id = new.conversation_id
                                    and l.kind = 'event' and l.target = new.target) then return new; end if;
  else
    ev := new.event_id;
    if tg_op = 'UPDATE' then was := old.event_id; end if;
  end if;
  if ev is null or ev is not distinct from was then return new; end if;
  if not private.can_see_event(ev) then
    raise exception 'new row violates row-level security policy for table "%"', tg_table_name using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.own_record_event_check() from public, anon, authenticated;
drop trigger if exists met_at_event_check on public.met_at;
create trigger met_at_event_check before insert or update of event_id on public.met_at
  for each row execute function private.own_record_event_check();
drop trigger if exists conversations_event_check on public.conversations;
create trigger conversations_event_check before insert or update of event_id on public.conversations
  for each row execute function private.own_record_event_check();
drop trigger if exists conversation_links_event_check on public.conversation_links;
create trigger conversation_links_event_check before insert or update of kind, target on public.conversation_links
  for each row execute function private.own_record_event_check();

-- 4. Search -----------------------------------------------------------------------------------------------------------
create or replace function public.find_events(q text, lim int default 30)
returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare uid uuid := auth.uid(); words text[]; lw text; n int := least(greatest(coalesce(lim, 30), 1), 100);
begin
  if uid is null or not exists (select 1 from profiles where id = uid) then return '[]'::jsonb; end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(q, ''))), '\s+') w where w <> '' limit 6);
  if coalesce(array_length(words, 1), 0) = 0 then return '[]'::jsonb; end if;
  lw := (select w from unnest(words) w order by length(w) desc limit 1);
  return coalesce((select jsonb_agg(to_jsonb(x) - 'sortkey' order by x.sortkey, x.at) from (
    select * from (
      select 'event' as kind, e.id, e.title, e.translations, e.starts_at as at, e.timezone, e.venue, e.city, e.cancelled, e.series_id, e.poster_path, e.business_id,
        b.name as business, case when e.starts_at >= now() - interval '12 hours' then extract(epoch from e.starts_at) else 1e12 - extract(epoch from e.starts_at) end as sortkey
      from (select s.key from private.search_text s where s.kind = 'event' and s.txt like lw
            union select e2.id from events e2 join private.search_text sb on sb.kind = 'business' and sb.key = e2.business_id where sb.txt like lw) c
      join events e on e.id = c.key join private.search_text s on s.kind = 'event' and s.key = e.id left join businesses b on b.id = e.business_id
      where concat_ws(' ', s.txt, private.search_norm(b.name)) like all (words)
        -- a cancelled event: only for its guests and the people who run it (ticket 28)
        and (not coalesce(e.cancelled, false) or private.can_manage_event(e.id)
             or exists (select 1 from rsvps r where r.event_id = e.id and r.profile_id = uid and r.status in ('going', 'maybe')))
        -- a hidden event: only for those the helper lets in (hidden events 02)
        and private.can_see_event(e.id)
      union all
      select 'log', g.id, g.name, null, g.happened_on::timestamptz, null, g.place, null, false, null, null, null, null,
        1e12 - extract(epoch from g.happened_on::timestamptz)
      from private.search_text s join my_log_events g on g.id = s.key
      where s.kind = 'log' and s.owner = uid and s.txt like all (words)) y
    order by sortkey limit n) x), '[]'::jsonb);
end $function$;
revoke all on function public.find_events(text, int) from public, anon;
grant execute on function public.find_events(text, int) to authenticated;

create or replace function private.sv_events(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with cut as (select now() - interval '12 hours' as t),
  cand as (
    select 'event'::text as kind, e.id, e.title, e.translations, e.starts_at as at, e.timezone, e.city, e.business_id, b.name as host,
      concat_ws(' · ', b.name, e.venue, e.city) as sub,
      (select r.status from public.rsvps r where r.event_id = e.id and r.profile_id = uid) as rsvp,
      (e.host_id = uid or exists (select 1 from public.event_organizers o where o.event_id = e.id and o.profile_id = uid)
        or exists (select 1 from public.business_members m where m.business_id = e.business_id and m.profile_id = uid and m.role = 'admin')) as hosting,
      e.series_id
    from public.events e left join public.businesses b on b.id = e.business_id
    left join private.search_text s on s.kind = 'event' and s.key = e.id
    where not coalesce(e.cancelled, false) and private.can_see_event(e.id)
      and (cardinality(words) = 0 or concat_ws(' ', s.txt, private.search_norm(b.name)) like all (words))
    union all
    select 'log', g.id, g.name, null, g.happened_on::timestamptz, null, null, null, null, g.place, null, false, null
    from public.my_log_events g left join private.search_text s on s.kind = 'log' and s.key = g.id and s.owner = uid
    where g.owner = uid and (cardinality(words) = 0 or s.txt like all (words))
  ),
  kept as (
    select c.* from cand c, cut
    where (f->>'when' is null
           or (f->>'when' = 'coming' and c.at >= cut.t)
           or (f->>'when' = 'past' and c.at < cut.t)
           or (f->>'when' = 'week' and c.at >= cut.t and c.at < now() + interval '7 days')
           or (f->>'when' = 'month' and c.at >= cut.t and c.at < now() + interval '31 days'))
      and (f->>'city' is null or lower(c.city) = lower(f->>'city'))
      and (f->>'host' is null or c.business_id::text = f->>'host')
      and (f->>'mine' is null
           or (f->>'mine' = 'going' and c.rsvp in ('going', 'maybe'))
           or (f->>'mine' = 'hosting' and c.hosting))
  )
  select row_number() over (order by
      case when sortby = 'latest' then k.at end desc,
      case when cardinality(words) > 0 then private.search_norm(k.title) like ltrim(words[1], '%') end desc,
      (k.at >= (select t from cut)) desc,
      case when k.at >= (select t from cut) then k.at end asc,
      k.at desc),
    jsonb_build_object('kind', k.kind, 'id', k.id, 'title', k.title, 'translations', k.translations, 'at', k.at, 'timezone', k.timezone,
      'sub', k.sub, 'host', k.host, 'business_id', k.business_id, 'rsvp', k.rsvp, 'hosting', k.hosting, 'series_id', k.series_id)
  from kept k
$$;
revoke all on function private.sv_events(uuid, text[], jsonb, text) from public, anon, authenticated;

create or replace function public.search_v2(q text default '', p_kind text default 'all', p_filters jsonb default '{}'::jsonb,
  p_sort text default null, off integer default 0, lim integer default 20)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
          from public.met_at m left join public.events e on e.id = m.event_id left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid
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
          when 'event' then (select e.title from public.events e where e.id = l.target)
          when 'log' then (select g.name from public.my_log_events g where g.id = l.target and g.owner = uid) end) as x
      from public.conversation_links l where l.owner = uid) s where x->>'name' is not null), '[]'));
  end if;

  return jsonb_build_object('counts', counts, 'results', results, 'total', total, 'facets', facets);
end $$;
revoke all on function public.search_v2(text, text, jsonb, text, integer, integer) from public, anon;
grant execute on function public.search_v2(text, text, jsonb, text, integer, integer) to authenticated;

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
revoke all on function public.search_all(text) from public, anon;
grant execute on function public.search_all(text) to authenticated;

-- 5. The business's network, saving a contact, the holiday note -------------------------------------------------------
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
  evs as (select e.id, e.title, e.starts_at::date as on_date from events e where e.business_id in (select id from fam) and not e.cancelled and private.can_see_event(e.id) order by e.starts_at desc limit 40),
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
revoke all on function public.business_network(uuid) from public, anon;
grant execute on function public.business_network(uuid) to authenticated;

create or replace function public.contact_save(p_member uuid, p_source text default 'member_page', p_event uuid default null)
returns boolean language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null or p_member is null or p_member = uid then return false; end if;
  if not exists (select 1 from profiles p where p.id = p_member and p.deleting_at is null and not p.backoffice) then return false; end if;
  insert into saved_contacts (owner, member, source, event_id)
  values (uid, p_member, case when p_source in ('member_page', 'search', 'card', 'event', 'contacts', 'directory') then p_source else 'member_page' end,
          case when p_event is not null and exists (select 1 from events e where e.id = p_event and private.can_see_event(e.id)) then p_event end)
  on conflict (owner, member) do update set removed_at = null where saved_contacts.removed_at is not null;
  return true;
end $$;
revoke all on function public.contact_save(uuid, text, uuid) from public, anon;
grant execute on function public.contact_save(uuid, text, uuid) to authenticated;

create or replace function private.holiday_notes_due() returns int
language plpgsql security definer set search_path to '' as $$
declare r record; n int := 0; ev int; pr int; due_ jsonb;
begin
  with due as (
    update public.hear_from h set missed_note_for = h.until
    where h.sender_kind = 'business' and h.state = 'snoozed' and h.kind in ('all', 'invites')
      and h.until <= now() and h.until > now() - interval '3 days'
      and h.until > h.updated_at + interval '1 minute'   -- ran out, not ended early by the member
      and h.missed_note_for is distinct from h.until
    returning h.profile_id, h.sender_id, h.until, h.updated_at)
  select coalesce(jsonb_agg(jsonb_build_object('profile_id', z.profile_id, 'business_id', z.business_id, 'until_at', z.until_at,
                                               'from_at', z.from_at)), '[]'::jsonb)
  into due_
  from (select d.profile_id, d.sender_id as business_id, max(d.until) as until_at, min(d.updated_at) as from_at
        from due d group by d.profile_id, d.sender_id) z;
  for r in select * from jsonb_to_recordset(due_) as x(profile_id uuid, business_id uuid, until_at timestamptz, from_at timestamptz)
  loop
    -- ticket 58: the one check, in the app (only an account being deleted is refused); biz_quiet below stays
    continue when not private.may_send(r.profile_id, null, null, null, 'holiday_over', 'app');
    continue when not exists (select 1 from public.businesses b where b.id = r.business_id);
    continue when private.biz_quiet(r.profile_id, r.business_id);
    select count(*) into ev from public.events e
    where e.business_id = r.business_id and not coalesce(e.cancelled, false) and e.visibility <> 'hidden' and e.starts_at >= r.from_at and e.starts_at < r.until_at;
    select count(*) into pr from public.wire_promos w
    where w.business_id = r.business_id and w.state = 'published' and w.published_at >= r.from_at and w.published_at < r.until_at
      and (w.audience = 'open' or exists (select 1 from public.wire_promo_lists pg join public.list_members gm on gm.list_id = pg.list_id
                                          where pg.promo_id = w.id and gm.profile_id = r.profile_id));
    continue when ev + pr = 0;
    insert into public.notifications (profile_id, kind, business_id, detail)
    values (r.profile_id, 'holiday_over', r.business_id,
            jsonb_build_object('events', ev, 'promos', pr, 'from', r.from_at, 'until', r.until_at));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function private.holiday_notes_due() from public, anon, authenticated;

-- series_regular_count: only for a series the member can see (2)
create or replace function public.series_regular_count(p uuid)
 returns integer
 language sql
 stable security definer
 set search_path to 'public'
as $function$ select count(*)::int from series_regulars where series_id = p and private.can_see_series(p); $function$;
revoke all on function public.series_regular_count(uuid) from public, anon;
grant execute on function public.series_regular_count(uuid) to authenticated;
