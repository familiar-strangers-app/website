-- What the Contacts page reads (new look, ticket 105 part 1): more than one pick under a heading, and a count beside every
-- choice. One function, public.my_contacts_table, with the arguments and grants it has.
--
--   p_filters, each key optional:
--     kind      'connected', 'on_app', 'not_on_app'
--     city      a city's name, whatever the capitals
--     role      one role, whatever the capitals
--     list      a list's id
--     attended  the id of an event the person went to
--       Each of these five takes one value, or an array of them. An empty array is nothing picked.
--     event     the id of an event you recorded meeting them at: one value
--     choices   true: the answer has the key choices too
--   Picks under one heading widen (either city); headings narrow each other. p_kind narrows as a pick under kind does.
--
--   The answer has counts, total, rows and facets, as before. With choices it has also
--     choices: { all, kind: [..], city: [..], role: [..], list: [..], attended: [..] }
--       all        everyone the search words find, whatever is picked: the chip All, and "2 of 214"
--       each choice { value, count, whole }
--         value    what to send back in p_filters
--         count    who would show with only this choice under its heading, and the other headings' picks as they stand
--         whole    who has it whatever is picked (kind's whole for 'connected' is the chip Connected)
--       a list has name and business_id as well; an event has title, translations, starts_at and timezone
--       kind has its three always, in that order; cities and roles are A to Z; lists by name; events newest first
--   Someone with no profile gets no choices.
--
-- A call without choices, with one value a key, answers with the same keys and values as before. Who is in the list, and
-- what each row gives of them, is as before: whom you block is in no row and no count; someone on hold keeps their name,
-- and gives no city or role to count; someone you don't see in full gives neither.
--
-- Nothing is dropped and no table changes. Safe to run twice. Test: tools/rollback_tests/contacts_filter_checks.sql.

-- the text this starts from: stop if the function here is another one
do $guard$
declare src text := (select p.prosrc from pg_proc p where p.oid = 'public.my_contacts_table(text,text,jsonb,text,text,integer,integer)'::regprocedure);
begin
  if md5(regexp_replace(src, '\s+', '', 'g')) <> 'e8d057ac09574a9302d90a86c6480e2c' and position('left_out_by' in src) = 0 then
    raise exception 'my_contacts_table is not the text this migration was written from';
  end if;
end $guard$;

-- what is picked under one heading: one value, or an array of them; null for nothing
create or replace function private.filter_picks(p jsonb) returns text[]
language sql immutable set search_path to '' as $$
  select case when jsonb_typeof(p) = 'array' then (select array_agg(v) from jsonb_array_elements_text(p) v where trim(v) <> '')
              when trim(p #>> '{}') <> '' then array[trim(p #>> '{}')] end;
$$;
revoke all on function private.filter_picks(jsonb) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.my_contacts_table(p_kind text DEFAULT 'all'::text, p_q text DEFAULT NULL::text, p_filters jsonb DEFAULT '{}'::jsonb, p_sort text DEFAULT 'name'::text, p_dir text DEFAULT 'asc'::text, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  uid uuid := (select auth.uid());
  blk uuid[] := private.blocks_of(uid, false);
  hld uuid[] := private.held_ids();
  words text[];
  n int := least(greatest(coalesce(p_limit, 50), 1), 500);
  o int := greatest(coalesce(p_offset, 0), 0);
  -- what is picked under each heading: null for nothing
  f_kind text[] := (select array_agg(v) from unnest(private.filter_picks(p_filters -> 'kind')) v where v in ('connected', 'on_app', 'not_on_app'));
  f_city text[] := (select array_agg(lower(v)) from unnest(private.filter_picks(p_filters -> 'city')) v);
  f_list uuid[] := (select array_agg(v::uuid) from unnest(private.filter_picks(p_filters -> 'list')) v where v ~* '^[0-9a-f-]{36}$');
  f_event uuid := case when (p_filters ->> 'event') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'event')::uuid end;
  f_role text[] := (select array_agg(lower(v)) from unnest(private.filter_picks(p_filters -> 'role')) v);
  f_attended uuid[] := (select array_agg(v::uuid) from unnest(private.filter_picks(p_filters -> 'attended')) v where v ~* '^[0-9a-f-]{36}$');
  with_choices boolean := coalesce(p_filters -> 'choices' = 'true'::jsonb, false);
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
    from connections c where uid in (c.requester, c.addressee) and c.status in ('accepted', 'pending')
      and not (c.status = 'pending' and c.addressee = uid and (private.ask_put_off(c.id) or c.requester = any (hld)))),
  members as (
    select x.pid, bool_or(x.connected) as connected, bool_or(x.pending) as pending, bool_or(x.sent) as sent, min(x.since) as since
    from (select pid, status = 'accepted' as connected, status = 'pending' as pending, status = 'pending' and sent as sent, since from conn
          union all
          select s.member, false, false, false, s.created_at from saved_contacts s where s.owner = uid and s.removed_at is null) x
    where x.pid <> all (blk)   -- whom you block is in your list of blocks only
    group by x.pid),
  people as (
    select case when m.connected then 'connected' else 'on_app' end as kind, p.id,
      trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name,
      case when v.yes then p.handle end as handle, p.first_name, p.last_name, case when v.yes then p.aka end as aka,
      case when v.yes then p.roles end as roles, case when v.yes then p.city end as city, case when p.id <> all (hld) then p.avatar_path end as avatar_path,
      case when v.yes then coalesce(wb.name, p.company) end as business, case when v.yes then wb.handle end as business_handle,
      case when p.id = any (hld) then null when m.connected then u.email when v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false) then u.email end as email,
      p.id = any (hld) or not m.connected and not (v.yes and coalesce((pp.card_shows ->> 'email')::boolean, false)) as email_hidden,
      case when m.connected and p.id <> all (hld) then coalesce(nullif(pp.channels ->> 'whatsapp', ''), nullif(pp.channels ->> 'signal', '')) end as phone,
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
  -- Each person with the headings whose picks leave them out. Picks under one heading widen, headings narrow each other:
  -- none, and they show; one heading alone, and they still count beside the choices under that heading.
  sifted as (
    select x.*, array_remove(array[
      case when (p_kind not in ('connected', 'on_app', 'not_on_app') or x.kind = p_kind) and (f_kind is null or x.kind = any (f_kind)) then null else 'kind' end,
      case when f_city is null or lower(x.city) = any (f_city) then null else 'city' end,
      case when f_role is null or exists (select 1 from unnest(x.role_terms) as rt(t) where lower(rt.t) = any (f_role)) then null else 'role' end,
      case when f_list is null or exists (select 1 from list_members gm join lists g on g.id = gm.list_id
                                          where gm.list_id = any (f_list) and (gm.profile_id = x.id or gm.offline_id = x.id)
                                            and ((g.owner = uid and g.business_id is null)
                                                 or (g.business_id is not null and private.is_business_staff(g.business_id)))) then null else 'list' end,
      case when f_attended is null or exists (select 1 from attended a where a.pid = x.id and a.event_id = any (f_attended)) then null else 'attended' end,
      case when f_event is null or exists (select 1 from met_at m where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id)
                                           and (m.event_id = f_event or m.log_event_id = f_event)) then null else 'event' end], null) as left_out_by
    from searched x),
  filtered as (select * from sifted x where x.left_out_by <@ array['kind']),
  shown as (select * from sifted x where x.left_out_by = '{}'),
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
  ) || case when not with_choices then '{}'::jsonb else jsonb_build_object('choices', jsonb_build_object(
      'all', (select count(*) from sifted),
      'kind', (select jsonb_agg(jsonb_build_object('value', k.v, 'count', k.n, 'whole', k.w) order by k.o)
               from (select c.v, c.o, count(x.id) filter (where x.left_out_by <@ array['kind']) as n, count(x.id) as w
                     from (values ('connected', 1), ('on_app', 2), ('not_on_app', 3)) c(v, o) left join sifted x on x.kind = c.v group by c.v, c.o) k),
      'city', coalesce((select jsonb_agg(jsonb_build_object('value', k.v, 'count', k.n, 'whole', k.w) order by lower(k.v) collate "und-x-icu", k.v)
               from (select min(x.city) as v, count(*) filter (where x.left_out_by <@ array['city']) as n, count(*) as w
                     from sifted x where trim(x.city) <> '' group by lower(x.city)) k), '[]'::jsonb),
      'role', coalesce((select jsonb_agg(jsonb_build_object('value', k.v, 'count', k.n, 'whole', k.w) order by lower(k.v) collate "und-x-icu", k.v)
               from (select min(rt.t) as v, count(distinct x.id) filter (where x.left_out_by <@ array['role']) as n, count(distinct x.id) as w
                     from sifted x, unnest(x.role_terms) as rt(t) group by lower(rt.t) order by lower(min(rt.t)) limit 300) k), '[]'::jsonb),
      'list', coalesce((select jsonb_agg(jsonb_build_object('value', k.id, 'name', k.name, 'business_id', k.business_id, 'count', k.n, 'whole', k.w) order by k.name, k.id)
               from (select g.id, g.name, g.business_id, count(distinct x.id) filter (where x.left_out_by <@ array['list']) as n, count(distinct x.id) as w
                     from lists g left join list_members gm on gm.list_id = g.id left join sifted x on x.id in (gm.profile_id, gm.offline_id)
                     where (g.owner = uid and g.business_id is null) or (g.business_id is not null and private.is_business_staff(g.business_id))
                     group by g.id) k), '[]'::jsonb),
      'attended', coalesce((select jsonb_agg(jsonb_build_object('value', e.id, 'title', e.title, 'translations', e.translations,
                              'starts_at', e.starts_at, 'timezone', e.timezone, 'count', k.n, 'whole', k.w) order by e.starts_at desc, e.id)
               from (select a.event_id, count(distinct x.id) filter (where x.left_out_by <@ array['attended']) as n, count(distinct x.id) as w
                     from attended a join sifted x on x.id = a.pid group by a.event_id) k join events e on e.id = k.event_id), '[]'::jsonb))) end
  into res;
  return res;
end $function$;

revoke all on function public.my_contacts_table(text, text, jsonb, text, text, integer, integer) from public, anon;
grant execute on function public.my_contacts_table(text, text, jsonb, text, text, integer, integer) to authenticated;
