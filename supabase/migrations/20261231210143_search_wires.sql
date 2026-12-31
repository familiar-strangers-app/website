-- Search finds wires, and one filter sheet works across every heading (new look, ticket 111 part 1, the database).
--
-- search_v2 keeps its six arguments and every key of its answer. A copy of the app that passes filters with one kind picked,
-- as they all did before this, gets the counts, rows, pages and total it got. What is new in the answer:
--   * a seventh kind, 'wires', in counts and results, and as p_kind.
--   * found: {kind: n}, how many of each kind match the words and the filters. counts stays the words alone. With no filter
--     the two are the same. Under 'all' each kind gives its first three rows, and found is the number behind them.
--   * cities: the cities of the people, businesses and events that match the words, among the kinds shown: the choices
--     for the city filter. They are read off the rows themselves, so a city never comes from something the caller can't find.
--   * near: up to four single words, spelled nearly as one that was typed, nearest first: "Did you mean". Only when the words
--     found nothing of any kind, before any filter; otherwise [], and nothing is worked out. See private.search_near.
--   * under 'all', p_filters works too. It takes the sheet's four parts: p_sort, city, when, linked.
-- Which part touches which kind. One that means nothing for a kind leaves that kind as it is:
--   city     people (their main city), businesses, events
--   when     'month': events in the next 31 days; notes, board posts and wires of the last 31. 'past': events that are over
--   linked   people: 'contact' (connected), 'offline' (not on the app)
--   p_sort   'name': people and businesses, A to Z. 'latest': events, wires and board posts, newest first (notes always are)
-- The filters and sorts of one kind (tag, met_at, talked, host, mine and the rest) answer as they did.
--
-- A wire comes up when private.wire_route gives the caller a way to it and it is open: never a draft, one taken down, or a
-- limited one, not even for the people on its list. A sender the caller muted is left out, and copies of one wire count once,
-- both as in the feed. It is matched on its title, its summary and its sender's name. Finding one records nothing.
--
-- New on the rows: company, roles and city on a person; venue and city on an event (the event page shows both to whoever can
-- open it; the street address isn't here, only on the page). Nothing here holds a member's email address.
-- The caller has to be a member (private.is_member): a sign-in with no profile, or a former member's, gets null.
--
-- The functions below are their live texts with only these changes. private.sv_people stays the one place a person is let
-- into results. No table, no column, no grant to a member. Safe to run twice.
-- Test: tools/rollback_tests/search_wires_checks.sql.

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
      and (p.id <> all (((select private.blocks_of(uid, false))::uuid[])) or private.named_by(p.id, words))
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
      'blocked', k.kind = 'member' and k.id = any (((select private.blocks_of(uid, false))::uuid[])),
      'last_talk', k.last_talk, 'handle', p.handle, 'avatar_path', p.avatar_path,
      'company', coalesce(p.company, o.company), 'roles', coalesce(p.roles, o.roles), 'city', k.city,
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

create or replace function private.sv_businesses(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with cand as (
    select b.id, b.name, b.handle, b.city, coalesce(b.logo_path, pb.logo_path) as logo_path,
      exists (select 1 from public.business_follows x where x.business_id = b.id and x.profile_id = uid) as following,
      exists (select 1 from public.business_members x where x.business_id = b.id and x.profile_id = uid) as team
    from public.businesses b left join public.businesses pb on pb.id = b.parent_id
    left join private.search_text s on s.kind = 'business' and s.key = b.id
    where cardinality(words) = 0 or concat_ws(' ', s.txt, private.search_norm(pb.name)) like all (words)
  )
  select row_number() over (order by
      case when sortby = 'name' then lower(c.name) end,
      case when cardinality(words) > 0 then private.search_norm(c.name) like ltrim(words[1], '%') end desc,
      c.team desc, c.following desc, lower(c.name)),
    jsonb_build_object('id', c.id, 'name', c.name, 'handle', c.handle, 'city', c.city, 'logo_path', c.logo_path, 'following', c.following, 'team', c.team)
  from cand c
  where (f->>'city' is null or lower(c.city) = lower(f->>'city'))
    and (f->>'following' is null or c.following = (f->>'following')::boolean)
    and (f->>'team' is null or c.team = (f->>'team')::boolean)
$$;

create or replace function private.sv_events(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with cut as (select now() - interval '12 hours' as t),
  cand as (
    select 'event'::text as kind, e.id, e.title, e.translations, e.starts_at as at, e.timezone, e.city, e.business_id, b.name as host,
      concat_ws(' · ', b.name, e.venue, e.city) as sub, e.venue,
      (select r.status from public.rsvps r where r.event_id = e.id and r.profile_id = uid) as rsvp,
      (e.host_id = uid or exists (select 1 from public.event_organizers o where o.event_id = e.id and o.profile_id = uid)
        or exists (select 1 from public.business_members m where m.business_id = e.business_id and m.profile_id = uid and m.role = 'admin')) as hosting,
      e.series_id
    from public.events e left join public.businesses b on b.id = e.business_id
    left join private.search_text s on s.kind = 'event' and s.key = e.id
    where not coalesce(e.cancelled, false) and private.can_see_event(e.id)
      and (cardinality(words) = 0 or concat_ws(' ', s.txt, private.search_norm(b.name)) like all (words))
    union all
    select 'log', g.id, g.name, null, g.happened_on::timestamptz, null, null, null, null, g.place, g.place, null, false, null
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
      'sub', k.sub, 'venue', k.venue, 'city', k.city, 'host', k.host, 'business_id', k.business_id, 'rsvp', k.rsvp, 'hosting', k.hosting, 'series_id', k.series_id)
  from kept k
$$;

create or replace function private.sv_boards(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with cand as (
    select p.id, p.title, p.kind, p.body, p.created_at, p.answer_reply, p.author, p.board_id, b.name as board,
      (select count(*) from public.board_replies r where r.post_id = p.id and r.hidden_at is null) as replies,
      (p.author = uid or exists (select 1 from public.board_replies r where r.post_id = p.id and r.author = uid and r.hidden_at is null)) as yours
    from public.board_posts p join public.boards b on b.id = p.board_id
    where p.hidden_at is null and b.archived_at is null
      and exists (select 1 from public.board_members m where m.board_id = p.board_id and m.profile_id = uid)
      and (cardinality(words) = 0 or private.search_norm(p.title, p.body, b.name, (select string_agg(value, ' ') from jsonb_each_text(p.fields)),
             (select string_agg(r.body, ' ') from public.board_replies r where r.post_id = p.id and r.hidden_at is null)) like all (words))
  )
  select row_number() over (order by
      case when sortby = 'latest' then c.created_at end desc,
      case when cardinality(words) > 0 then private.search_norm(c.title) like ltrim(words[1], '%') end desc, c.created_at desc),
    jsonb_build_object('id', c.id, 'title', c.title, 'kind', c.kind, 'board_id', c.board_id, 'board', c.board, 'created_at', c.created_at,
      'replies', c.replies, 'answered', c.answer_reply is not null, 'yours', c.yours,
      'author', (select trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')) from public.profiles a where a.id = c.author),
      'snippet', left(regexp_replace(c.body, '\s+', ' ', 'g'), 240))
  from cand c
  where (f->>'board' is null or c.board_id::text = f->>'board')
    and (f->>'when' is distinct from 'month' or c.created_at >= now() - interval '31 days')
    and (f->>'post_kind' is null or c.kind = f->>'post_kind')
    and (f->>'answered' is null or (c.answer_reply is not null) = (f->>'answered')::boolean)
    and (f->>'yours' is null or c.yours = (f->>'yours')::boolean)
$$;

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
    and (f->>'when' is distinct from 'month' or c.happened_on >= current_date - 31)
    and (f->>'written' is null
         or (f->>'written' = 'month' and c.happened_on >= current_date - 31)
         or (f->>'written' = '3months' and c.happened_on >= current_date - 92)
         or (f->>'written' = 'year' and c.happened_on >= current_date - 366))
$function$;

-- Wires. The words come first, so private.wire_route (one wire at a time) is asked only about the wires that match them.
create or replace function private.sv_wires(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with named as (   -- the sender as the feed names it; a sender whose name is an email address goes by its domain
    select w.id, w.title, w.summary, w.published_at, coalesce(w.dup_group_id, w.id) as copies,
      coalesce(b.name, case when s.display_name not like '%@%' then s.display_name end, split_part(s.address, '@', 2)) as sender
    from public.wire_promos w left join public.businesses b on b.id = w.business_id
    left join public.wire_senders s on s.id = w.sender_id and w.business_id is null
    where w.audience = 'open'
  ),
  hit as materialized (
    select * from named n
    where (cardinality(words) = 0 or private.search_norm(n.title, n.summary, n.sender) like all (words))
      and (f->>'when' is distinct from 'month' or n.published_at >= now() - interval '31 days')
  ),
  kept as (
    select distinct on (h.copies) h.* from hit h cross join lateral private.wire_route(h.id, uid) r
    where r.via is not null and not private.wire_muted(h.id, uid)
    order by h.copies, h.published_at desc, h.id
  )
  select row_number() over (order by
      case when sortby = 'latest' then k.published_at end desc,
      case when cardinality(words) > 0 then private.search_norm(k.title) like ltrim(words[1], '%') end desc,
      k.published_at desc, k.id),
    jsonb_build_object('id', k.id, 'title', k.title, 'sender', k.sender, 'published_at', k.published_at)
  from kept k
$$;
revoke all on function private.sv_wires(uuid, text[], jsonb, text) from public, anon, authenticated;

-- Near spellings, asked only when the words found nothing. The words offered are read off the rows the caller gets with no
-- words typed, from the same helpers as the results, and only from what those helpers match words on: so whatever the caller
-- can't find gives no word, and a word offered finds what it came from. Left out: email addresses with every part of them, web
-- addresses, anything with a digit, and the people and things a note points at (the note's own words are in). A typed word
-- with an @ gets nothing. The drawn pair (wime, wine) has 0.25 by pg_trgm's
-- similarity, so that is the least that counts.
create or replace function private.search_near(uid uuid, qn text) returns jsonb
language sql stable security definer set search_path = '' as $$
  with typed as (
    select distinct w from regexp_split_to_table(trim(qn), '\s+') w where char_length(w) between 3 and 40 and w !~ '@' limit 6
  ),
  txt as (
    select concat_ws(E'\n', item->>'title', item->>'company', item->>'roles', item->>'city') as x from private.sv_people(uid, '{}', '{}', null)
    union all select concat_ws(E'\n', item->>'name', item->>'city') from private.sv_businesses(uid, '{}', '{}', null)
    union all select concat_ws(E'\n', item->>'title', item->>'venue', item->>'city') from private.sv_events(uid, '{}', '{}', null)
    union all select concat_ws(E'\n', item->>'title', item->>'board') from private.sv_boards(uid, '{}', '{}', null)
    -- a note comes cut at 400 letters, so its last word may be half a word
    union all select regexp_replace(regexp_replace(case when char_length(item->>'body') >= 400 then regexp_replace(item->>'body', '\S*$', '') else item->>'body' end,
        '[@#]\[[^]]*\]\([^)]*\)', ' ', 'g'), '[@#]\[[^]]*(\]\([^)]*)?$', ' ') from private.sv_notes(uid, '{}', '{}', null)
    union all select concat_ws(E'\n', item->>'title', item->>'sender') from private.sv_wires(uid, '{}', '{}', null)
    union all select item->>'title' from private.sv_help(uid, '{}', '{}', null)
  ),
  word as (
    select distinct btrim(lower(w), '.,;:!?"“”‘’''()[]{}<>*_~`#…-–—、。「」・') as w
    from txt, regexp_split_to_table(regexp_replace(normalize(txt.x, NFKC), '\S*\s*@\s*\S*', ' ', 'g'), '\s+') w
  ),
  near as (
    select distinct on (private.search_norm(word.w)) word.w, s.sim
    from word cross join lateral (select max(extensions.similarity(private.search_norm(word.w), typed.w)) as sim from typed) s
    where char_length(word.w) between 3 and 40 and word.w !~ '[].,:;/\\(){}<>#*_=&%+|~"0-9[]' and s.sim >= 0.25
    order by private.search_norm(word.w), word.w
  )
  select coalesce(jsonb_agg(n.w order by n.sim desc, n.w), '[]'::jsonb) from (select w, sim from near order by sim desc, w limit 4) n
$$;
revoke all on function private.search_near(uuid, text) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.search_v2(q text DEFAULT ''::text, p_kind text DEFAULT 'all'::text, p_filters jsonb DEFAULT '{}'::jsonb, p_sort text DEFAULT NULL::text, off integer DEFAULT 0, lim integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  uid uuid := (select auth.uid());
  blk uuid[] := private.blocks_of(uid, false);
  qn text := private.search_norm(coalesce(q, ''));
  words text[];
  f jsonb := coalesce(p_filters, '{}'::jsonb);
  kinds text[] := array['people', 'businesses', 'events', 'boards', 'notes', 'wires', 'help'];
  k text; n bigint; items jsonb; counts jsonb := '{}'::jsonb; results jsonb := '{}'::jsonb; total bigint := 0; facets jsonb := null;
  found_ jsonb := '{}'::jsonb; towns text[]; places text[] := '{}'; shown integer;
  o integer := case when p_kind = 'all' then 0 else greatest(coalesce(off, 0), 0) end;
  l integer := least(greatest(coalesce(lim, 20), 1), 50);
begin
  if uid is null or not private.is_member() then return null; end if;
  if p_kind is null or not (p_kind = 'all' or p_kind = any (kinds)) then raise exception 'unknown kind'; end if;
  words := array(select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
                 from regexp_split_to_table(trim(qn), '\s+') w where w <> '' limit 6);
  if p_kind = 'all' and cardinality(words) = 0 then
    return jsonb_build_object('counts', '{}'::jsonb, 'results', '{}'::jsonb, 'total', 0, 'found', '{}'::jsonb, 'cities', '[]'::jsonb, 'near', '[]'::jsonb);
  end if;
  foreach k in array kinds loop
    -- the words alone: the count, the cities to offer and, with no filter, the rows. Then the filters, when there are any
    shown := case when p_kind = 'all' then 3 when p_kind = k then l else 0 end;
    execute format('select count(*), coalesce(jsonb_agg(item order by ord) filter (where ord > $5 and ord <= $5 + $6), ''[]''), array_agg(distinct item->>''city'') filter (where item->>''city'' is not null) from private.sv_%s($1, $2, $3, $4)', k)
      into n, items, towns using uid, words, '{}'::jsonb, p_sort, o, shown;
    counts := counts || jsonb_build_object(k, n);
    if f <> '{}'::jsonb then
      execute format('select count(*), coalesce(jsonb_agg(item order by ord) filter (where ord > $5 and ord <= $5 + $6), ''[]'') from private.sv_%s($1, $2, $3, $4)', k)
        into n, items using uid, words, f, p_sort, o, shown;
    end if;
    found_ := found_ || jsonb_build_object(k, n);
    if shown > 0 then results := results || jsonb_build_object(k, items); places := places || towns; end if;
    if p_kind = k then total := n; end if;
  end loop;

  if p_kind = 'people' then
    facets := jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by c) from (select distinct p.city as c from public.profiles p
          where p.city is not null and p.id <> uid and p.deleting_at is null and p.id <> all ((select private.held_ids())::uuid[]) and (p.id <> all (blk) or private.named_by(p.id, words)) and (p.searchable or exists (select 1 from public.connections x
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

  return jsonb_build_object('counts', counts, 'results', results, 'total', total, 'facets', facets, 'found', found_,
    'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct on (lower(x)) x as c from unnest(places) x order by lower(x), x) s), '[]'),
    'near', case when cardinality(words) > 0 and not exists (select 1 from jsonb_each_text(counts) e where e.value <> '0') then private.search_near(uid, qn) else '[]'::jsonb end);
end $function$;
revoke all on function public.search_v2(text, text, jsonb, text, integer, integer) from public, anon;
grant execute on function public.search_v2(text, text, jsonb, text, integer, integer) to authenticated;
revoke all on function private.sv_people(uuid, text[], jsonb, text), private.sv_businesses(uuid, text[], jsonb, text),
  private.sv_events(uuid, text[], jsonb, text), private.sv_boards(uuid, text[], jsonb, text),
  private.sv_notes(uuid, text[], jsonb, text) from public, anon, authenticated;
