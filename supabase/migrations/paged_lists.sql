-- Lists in pages (December 2026): Contacts, Following and events search load a page at a time,
-- with search done by the database. New functions, so the app already live keeps working until it updates.

-- Contacts: members you're connected with and your non-members, one A–Z list, 50 at a time.
-- Paging uses the last name and id seen (not an offset), so adding a contact mid-scroll can't skip anyone.
create or replace function public.my_contacts_page(q text default null, after_name text default null, after_id uuid default null, lim int default 50)
returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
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
    where c.status = 'accepted' and (c.requester = uid or c.addressee = uid)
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
                from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id and g.owner = uid
                where m.owner = uid and (m.member_id = s.id or m.offline_id = s.id) and coalesce(e.id, g.id) is not null))
        order by s.name collate "und-x-icu", s.id) from shown s), '[]'::jsonb),
    'more', (select count(*) from page) > n,
    'next_name', (select name from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'next_id', (select id from shown order by name collate "und-x-icu" desc, id desc limit 1),
    'total', case when after_name is null then (select count(*) from matched) end
  ) into res;
  return res;
end $function$;
revoke all on function public.my_contacts_page(text, text, uuid, int) from public, anon;
grant execute on function public.my_contacts_page(text, text, uuid, int) to authenticated;

-- Introductions waiting for you: someone introduced you to a person you aren't connected with yet.
create or replace function public.intros_for_me()
returns jsonb language sql stable security definer set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'note', i.note,
      'by', jsonb_build_object('id', b.id, 'handle', b.handle, 'first_name', b.first_name, 'last_name', b.last_name),
      'other', jsonb_build_object('id', o.id, 'handle', o.handle, 'first_name', o.first_name, 'last_name', o.last_name, 'avatar_path', o.avatar_path))
      order by i.created_at desc), '[]'::jsonb)
  from introductions i
  join profiles o on o.id = case when i.person_a = (select auth.uid()) then i.person_b else i.person_a end
  left join profiles b on b.id = i.introducer
  where (select auth.uid()) in (i.person_a, i.person_b)
    and not exists (select 1 from connections c where (c.requester = (select auth.uid()) and c.addressee = o.id) or (c.addressee = (select auth.uid()) and c.requester = o.id));
$function$;
revoke all on function public.intros_for_me() from public, anon;
grant execute on function public.intros_for_me() to authenticated;

-- Following: one section at a time ('businesses' or 'people'), most recent activity first, 50 at a time.
create or replace function public.my_following_page(section text, lim int default 50, off int default 0)
returns jsonb language plpgsql stable security definer set search_path to 'public'
as $function$
declare uid uuid := auth.uid(); n int := least(greatest(coalesce(lim, 50), 1), 200); o int := greatest(coalesce(off, 0), 0); all_rows jsonb;
begin
  if uid is null then return jsonb_build_object('items', '[]'::jsonb); end if;
  all_rows := public.my_following() -> (case when section = 'people' then 'people' else 'businesses' end);
  return jsonb_build_object(
    'items', coalesce((select jsonb_agg(x.v order by x.i) from jsonb_array_elements(all_rows) with ordinality x(v, i) where x.i > o and x.i <= o + n), '[]'::jsonb),
    'more', jsonb_array_length(all_rows) > o + n,
    'total', jsonb_array_length(all_rows));
end $function$;
revoke all on function public.my_following_page(text, int, int) from public, anon;
grant execute on function public.my_following_page(text, int, int) to authenticated;

-- Find an event: posted events and your own log, through the search index. Coming up first, then the most recent past.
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
      union all
      select 'log', g.id, g.name, null, g.happened_on::timestamptz, null, g.place, null, false, null, null, null, null,
        1e12 - extract(epoch from g.happened_on::timestamptz)
      from private.search_text s join my_log_events g on g.id = s.key
      where s.kind = 'log' and s.owner = uid and s.txt like all (words)) y
    order by sortkey limit n) x), '[]'::jsonb);
end $function$;
revoke all on function public.find_events(text, int) from public, anon;
grant execute on function public.find_events(text, int) to authenticated;
