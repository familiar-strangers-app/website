-- Ticket 09 (Contacts area, batch 1): People filters by role and by events attended, and Last invited on the Groups
-- table. Functions only: no new table or column.
--
--   * my_contacts_table: two more filters, `role` and `attended`, that combine with city, group and search (and the
--     older `event` filter, which stays). Same arguments, so nothing that calls it changes.
--       - Role: the main role on the profile and the role on each business link (work_emails.title) for members; the
--         role you typed for your own contacts not on the app. A field like "A&R, sync" counts as two roles. The
--         `roles` facet lists every role among your contacts (matching ignores case).
--       - Events attended: only what you could already see. Someone counts for an event that has started and wasn't
--         cancelled if they RSVPed going or were checked in, and either you went too (going or checked in) and their
--         RSVP is public, or you run the event (a host already sees every RSVP). Where you recorded meeting someone at
--         an event (met_at) counts too: that record is yours. Anonymous RSVPs stay hidden from other guests. The
--         `attended` facet lists those events.
--     Business groups you're on the team of now show in People too (the Groups column, the group filter and its
--     facet), each with its `business_id` (null for your own). Rows are still only your own contacts.
--   * my_groups: each group gains `last_invited`, the latest time it was used to invite people to an event (members
--     or people not on the app) or to a board. Null if never. Who may see a group is unchanged: your own, and a
--     business's groups only for its team.
--   * private.role_terms: splits role text into separate roles. A helper; nobody outside the database can call it.

-- 1. Role text into separate roles: split on , ; | ·, trimmed, empty ones dropped
create or replace function private.role_terms(variadic p text[])
 returns text[] language sql immutable set search_path to '' as $function$
  select coalesce(array_agg(distinct t), '{}')
  from (select trim(x.part) as t from unnest(p) as s(v), regexp_split_to_table(coalesce(s.v, ''), '[,;|·]') as x(part)) z
  where t <> '';
$function$;
revoke all on function private.role_terms(text[]) from public, anon, authenticated;

-- 2. The People table (as in groups_all_kinds.sql), with the role and events-attended filters and their facets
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
      p.handle, p.first_name, p.last_name, p.aka, p.roles, p.city, p.avatar_path,
      coalesce(wb.name, p.company) as business, wb.handle as business_handle,
      case when m.connected then u.email when coalesce((pp.card_shows ->> 'email')::boolean, false) then u.email end as email,
      not m.connected and not coalesce((pp.card_shows ->> 'email')::boolean, false) as email_hidden,
      case when m.connected then coalesce(nullif(pp.channels ->> 'whatsapp', ''), nullif(pp.channels ->> 'signal', '')) end as phone,
      case when m.connected then cn.how_met end as how_met,
      m.since as added,
      case when m.connected then null when m.pending and m.sent then 'sent' when m.pending then 'received' end as request,
      private.role_terms(variadic array_prepend(p.roles, array(select w.title from work_emails w where w.profile_id = p.id))) as role_terms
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
      o.company, null, o.email, false, null, null, o.created_at, null, private.role_terms(o.roles)
    from offline_contacts o where o.owner = uid),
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
    union
    select coalesce(m.member_id, m.offline_id), m.event_id from met_at m join events e on e.id = m.event_id and not coalesce(e.cancelled, false)
    where m.owner = uid and coalesce(m.member_id, m.offline_id) is not null),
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

-- 3. Groups: when each was last used to invite people to anything
create or replace function public.my_groups(p_business uuid default null) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name, 'business_id', g.business_id,
      'count', (select count(*) from public.group_members gm where gm.group_id = g.id),
      'last_invited', greatest(
        (select max(i.created_at) from public.event_invites i where i.group_id = g.id),
        (select max(i.created_at) from public.guest_invites i where i.group_id = g.id),
        (select max(i.created_at) from public.board_invites i where i.via_group = g.id)))
      order by lower(g.name)), '[]'::jsonb)
  from public.groups g
  where (select auth.uid()) is not null
    and (case when p_business is null then g.owner = (select auth.uid())
              else g.business_id = p_business and private.is_business_staff(p_business) end);
$$;

-- 4. Grants: members only, as before
revoke all on function public.my_contacts_table(text, text, jsonb, text, text, int, int) from public, anon;
grant execute on function public.my_contacts_table(text, text, jsonb, text, text, int, int) to authenticated;
revoke all on function public.my_groups(uuid) from public, anon;
grant execute on function public.my_groups(uuid) to authenticated;
