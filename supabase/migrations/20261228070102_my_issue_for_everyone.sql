-- My issue is on for everyone (new look, ticket 88). Nobody can turn it off, and anyone who had it off gets it back.
-- Three functions change and nothing else: no row is updated. public.wire_prefs.issue_on stays as it is, but nothing
-- reads or writes it any more. The column and p_issue_on go in a later migration, once no copy of the app sends it.
-- Create or replace keeps each function's grants.
-- Each body is the live one: wire_issue's says 'list' since lists_old_names_gone rewrote it, unlike wire_4_following's file.

-- My issue: what reaches the member through who they follow, nothing muted. 'off' is always false: older copies of the
-- app still read it. A past week left empty because the switch was off is built when it's opened, like any other.
create or replace function public.wire_issue(p_week date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); tz text; cur timestamptz; st timestamptz; wk date;
  r record; k int := 0; seen uuid[] := '{}';
begin
  if uid is null then raise exception 'not signed in'; end if;
  tz := coalesce((select timezone from public.profiles where id = uid), 'Pacific/Auckland');
  cur := private.wire_issue_start(uid);
  st := case when p_week is null then cur else ((date_trunc('week', p_week::timestamp) + interval '6 hours') at time zone tz) end;
  wk := (st at time zone tz)::date;
  if st > cur then return jsonb_build_object('week', wk, 'cover', null, 'items', '[]'::jsonb, 'off', false); end if;
  if not exists (select 1 from public.wire_issue_items where profile_id = uid and week = wk) then
    for r in select p.id, p.dup_group_id, x.via, x.via_ref from public.wire_promos p, lateral private.wire_route(p.id, uid) x
             where p.state in ('published', 'unclaimed') and p.published_at >= st - interval '7 days' and p.published_at < st
               and x.via in ('business_follow', 'list', 'person_follow', 'filter') and not private.wire_muted(p.id, uid)
             order by array_position(array['business_follow', 'list', 'person_follow', 'filter'], x.via), p.published_at desc
             limit 200 loop
      continue when r.dup_group_id = any(seen);
      seen := seen || r.dup_group_id;
      k := k + 1;
      insert into public.wire_issue_items (profile_id, week, promo_id, position, via) values (uid, wk, r.id, k, r.via) on conflict do nothing;
      perform private.wire_reached(r.id, uid, r.via, r.via_ref, 'issue');
      exit when k >= 60;
    end loop;
  end if;
  return jsonb_build_object('week', wk, 'off', false,
    'cover', (select i.promo_id from public.wire_issue_items i join public.wire_promos p on p.id = i.promo_id
              where i.profile_id = uid and i.week = wk and p.state in ('published', 'unclaimed') and not private.wire_muted(p.id, uid)
              order by (select count(*) from public.wire_reactions x where x.promo_id = i.promo_id and x.reaction = 'into_it') desc, i.position limit 1),
    'items', coalesce((select jsonb_agg(private.wire_card(i.promo_id, uid) order by i.position)
      from public.wire_issue_items i join public.wire_promos p on p.id = i.promo_id
      where i.profile_id = uid and i.week = wk and p.state in ('published', 'unclaimed') and not private.wire_muted(p.id, uid)), '[]'::jsonb));
end $$;

-- The standing filters, with the values a member can pick from. 'issue_on' is always true, for older copies of the app.
create or replace function public.wire_prefs_get()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when (select auth.uid()) is null then null else jsonb_build_object(
    'issue_on', true, 'types', coalesce(w.types, '{}'), 'genres', coalesce(w.genres, '{}'), 'territories', coalesce(w.territories, '{}'),
    'choices', jsonb_build_object(
      'types', to_jsonb(array['label', 'publisher', 'distributor', 'management', 'agency', 'promoter', 'studio', 'venue', 'media', 'music_supervisor', 'artist']),
      'genres', (select jsonb_agg(value order by position) from public.wire_tag_values where facet = 'genre'),
      'territories', (select jsonb_agg(value order by position) from public.wire_tag_values where facet = 'territory'))) end
  from (select 1) one left join public.wire_prefs w on w.profile_id = (select auth.uid());
$$;

-- A null list keeps that list as it is. p_issue_on is ignored; it stays because the app still names it in the call.
create or replace function public.wire_prefs_set(p_issue_on boolean, p_types text[], p_genres text[], p_territories text[], p_source text default 'settings')
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); before public.wire_prefs; after public.wire_prefs;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_source not in ('settings', 'sheet', 'promo', 'business_page') then raise exception 'bad source'; end if;
  if exists (select 1 from unnest(coalesce(p_types, '{}')) v where v not in ('label', 'publisher', 'distributor', 'management', 'agency', 'promoter', 'studio', 'venue', 'media', 'music_supervisor', 'artist'))
     or exists (select 1 from unnest(coalesce(p_genres, '{}')) v where not exists (select 1 from public.wire_tag_values where facet = 'genre' and value = v))
     or exists (select 1 from unnest(coalesce(p_territories, '{}')) v where not exists (select 1 from public.wire_tag_values where facet = 'territory' and value = v))
  then raise exception 'bad filter value'; end if;
  select * into before from public.wire_prefs where profile_id = uid;
  insert into public.wire_prefs as w (profile_id, types, genres, territories)
  values (uid, coalesce(p_types, '{}'), coalesce(p_genres, '{}'), coalesce(p_territories, '{}'))
  on conflict (profile_id) do update set types = coalesce(p_types, w.types),
    genres = coalesce(p_genres, w.genres), territories = coalesce(p_territories, w.territories), updated_at = now()
  returning * into after;
  if before.profile_id is null or before.types is distinct from after.types or before.genres is distinct from after.genres or before.territories is distinct from after.territories then
    insert into public.wire_following_log (profile_id, what, value, source)
    values (uid, 'filters', jsonb_build_object('types', after.types, 'genres', after.genres, 'territories', after.territories), p_source);
  end if;
end $$;
