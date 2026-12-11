-- Batch C, part 1 (6 Dec 2026): one search for everything, with a kind, filters and no words needed.
--
-- search_v2(q, kind, filters, sort, off, lim) returns
--   { counts: {people, businesses, events, boards, notes, help},   -- for the kind chips (words only, no filters)
--     total: n,                                                      -- for the picked kind, with its filters
--     results: {people: [...], ...},                                 -- kind 'all': top 3 of each; otherwise one page
--     facets: {...} }                                                -- the choices for the picked kind's filters
-- Words match the same normalized text as search_all (accents and case folded). With no words it browses.
-- Privacy is as before: people only if they opted into search or are linked to you; notes and
-- non-member contacts only your own; board posts only on boards you're in; never anyone's email.

-- People: members you can see, and your own non-member contacts.
create or replace function private.sv_people(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with mine as (
    select addressee as id from public.connections where requester = uid and status = 'accepted'
    union select requester from public.connections where addressee = uid and status = 'accepted'
    union select member_id from public.met_at where owner = uid and member_id is not null
    union select target from public.conversation_links where owner = uid and kind = 'member'
    union select contact from public.contact_notes where owner = uid
  ),
  cand as (
    select 'member'::text as kind, p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title, p.city,
      exists (select 1 from public.connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected,
      exists (select 1 from public.person_follows pf where pf.follower = uid and pf.followed = p.id) as following
    from public.profiles p
    where p.id <> uid and p.deleting_at is null and (p.searchable or p.id in (select id from mine))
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

-- Businesses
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
      case when cardinality(words) > 0 then private.search_norm(c.name) like ltrim(words[1], '%') end desc,
      c.team desc, c.following desc, lower(c.name)),
    jsonb_build_object('id', c.id, 'name', c.name, 'handle', c.handle, 'city', c.city, 'logo_path', c.logo_path, 'following', c.following, 'team', c.team)
  from cand c
  where (f->>'city' is null or lower(c.city) = lower(f->>'city'))
    and (f->>'following' is null or c.following = (f->>'following')::boolean)
    and (f->>'team' is null or c.team = (f->>'team')::boolean)
$$;

-- Events, plus the things you logged yourself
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
    where not coalesce(e.cancelled, false)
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

-- Board posts on boards you're in (a post also matches on its board's name and its replies)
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
      case when cardinality(words) > 0 then private.search_norm(c.title) like ltrim(words[1], '%') end desc, c.created_at desc),
    jsonb_build_object('id', c.id, 'title', c.title, 'kind', c.kind, 'board_id', c.board_id, 'board', c.board, 'created_at', c.created_at,
      'replies', c.replies, 'answered', c.answer_reply is not null, 'yours', c.yours,
      'author', (select trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')) from public.profiles a where a.id = c.author),
      'snippet', left(regexp_replace(c.body, '\s+', ' ', 'g'), 240))
  from cand c
  where (f->>'board' is null or c.board_id::text = f->>'board')
    and (f->>'post_kind' is null or c.kind = f->>'post_kind')
    and (f->>'answered' is null or (c.answer_reply is not null) = (f->>'answered')::boolean)
    and (f->>'yours' is null or c.yours = (f->>'yours')::boolean)
$$;

-- Your own notes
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
                  'handle', case l.kind when 'member' then (select p.handle from public.profiles p where p.id = l.target)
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

-- Help articles in your language (falls back to English when an article isn't translated)
create or replace function private.sv_help(uid uuid, words text[], f jsonb, sortby text)
returns table (ord bigint, item jsonb) language sql stable security definer set search_path = '' as $$
  with loc as (select coalesce(nullif(f->>'locale', ''), (select p.locale from public.profiles p where p.id = uid), 'en') as l),
  arts as (
    select distinct on (a.slug) a.* from public.help_articles a, loc
    where not a.draft and a.locale in (loc.l, 'en')
    order by a.slug, (a.locale = loc.l) desc
  )
  select row_number() over (order by
      case when cardinality(words) > 0 then private.search_norm(a.title) like all (words) end desc, a.section, a.position),
    jsonb_build_object('slug', a.slug, 'title', a.title, 'section', a.section, 'locale', a.locale)
  from arts a
  where cardinality(words) = 0 or private.search_norm(a.title, a.body_md) like all (words)
$$;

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
  -- "All" with no words has nothing to show
  if p_kind = 'all' and cardinality(words) = 0 then
    return jsonb_build_object('counts', '{}'::jsonb, 'results', '{}'::jsonb, 'total', 0);
  end if;
  foreach k in array kinds loop
    -- counts for the chips use the words only; the picked kind also gets its filters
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

  -- the choices for the picked kind's filters (only what this member can already see)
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
      'cities', coalesce((select jsonb_agg(c order by c) from (select distinct city as c from public.events where city is not null and not coalesce(cancelled, false)) s), '[]'),
      'hosts', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name) from public.businesses b
          where exists (select 1 from public.events e where e.business_id = b.id)), '[]'));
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
-- the private helpers are only for search_v2
revoke all on function private.sv_people(uuid, text[], jsonb, text), private.sv_businesses(uuid, text[], jsonb, text),
  private.sv_events(uuid, text[], jsonb, text), private.sv_boards(uuid, text[], jsonb, text),
  private.sv_notes(uuid, text[], jsonb, text), private.sv_help(uuid, text[], jsonb, text) from public, anon, authenticated;
