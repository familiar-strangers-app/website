-- News wire, batch W4 (database side): following (6 Dec 2026). Canvas "Magazine view concepts", artboards 8–11;
-- plan: vault `App/News wire build plan.md`, "Following".
--
-- * Promos are a kind in Who you hear from, app only. A member can mute a sender's promos (a business, or a person
--   wherever they send from): hear_from kind 'promos', state 'muted'. Muted senders are left out of My issue and
--   Everything; a promo opened straight from a link still opens. Senders never learn who muted them.
-- * The Promos switch (wire_prefs.issue_on): off empties My issue; Everything stays open.
-- * A business you follow: "Everything they send" or "Through my filters" (business_follows.promos).
-- * A person you follow: "Wherever she sends from" or "Only from <business>" (person_follows.promos_from).
--   Muting one of her businesses is separate and leaves her and her other businesses as they are.
-- * Standing filters (wire_prefs): sender types, genres, territories. Within a group any value matches; across groups
--   all must. A promo with no tag in a group isn't held back by that group (most promos aren't tagged yet).
-- * Every change is logged with where it came from (wire_following_log), as email choices are.
-- * My issue now holds only what reaches the member through who they follow: businesses, groups, people and
--   filters. Newcomers and everything else stay in Everything (design answer, artboard 7).
-- * A business page's "On the News wire": its promos this month and the latest, and a list of its promos.
-- Also: business_follows had table-wide INSERT and UPDATE for members, so new columns were writable directly.
-- Swapped for column lists (the same columns as before); the new column is changed only through wire_follow_set().

alter table public.hear_from drop constraint if exists hear_from_kind_check;
alter table public.hear_from add constraint hear_from_kind_check check (kind in ('all', 'invites', 'news', 'promos'));

alter table public.business_follows add column if not exists promos text not null default 'everything' check (promos in ('everything', 'filters'));
alter table public.person_follows add column if not exists promos_from uuid references public.businesses(id) on delete set null;
create index if not exists person_follows_promos_from_idx on public.person_follows (promos_from);

revoke insert, update on public.business_follows from authenticated;
grant insert (business_id, profile_id, event_invites, news, jobs, creative) on public.business_follows to authenticated;
grant update (event_invites, news, jobs, creative) on public.business_follows to authenticated;
grant select (promos) on public.business_follows to authenticated;     -- table-wide SELECT already covers it; kept explicit
grant select (promos_from) on public.person_follows to authenticated;

create table if not exists public.wire_prefs (
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  issue_on boolean not null default true,
  types text[] not null default '{}',
  genres text[] not null default '{}',
  territories text[] not null default '{}',
  updated_at timestamptz not null default now()
);
create table if not exists public.wire_following_log (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  what text not null check (what in ('issue', 'filters', 'mute', 'business_mode', 'person_scope')),
  sender_kind text check (sender_kind in ('business', 'person')),
  sender_id uuid,
  value jsonb not null,
  source text not null check (source in ('settings', 'sheet', 'promo', 'business_page')),
  at timestamptz not null default now()
);
create index if not exists wire_following_log_profile_idx on public.wire_following_log (profile_id, at desc);
alter table public.wire_prefs enable row level security;
alter table public.wire_following_log enable row level security;
revoke all on public.wire_prefs, public.wire_following_log from anon, authenticated;

-- ---------- helpers ----------
create or replace function private.wire_muted(p_promo uuid, p_viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.wire_promos p left join public.wire_senders s on s.id = p.sender_id
                 join public.hear_from h on h.profile_id = p_viewer and h.kind = 'promos' and h.state = 'muted'
                   and ((h.sender_kind = 'business' and h.sender_id = p.business_id) or (h.sender_kind = 'person' and h.sender_id = s.profile_id))
                 where p.id = p_promo);
$$;

create or replace function private.wire_matches(p_promo uuid, p_viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  with f as (select coalesce(w.types, '{}') types, coalesce(w.genres, '{}') genres, coalesce(w.territories, '{}') territories
             from (select 1) one left join public.wire_prefs w on w.profile_id = p_viewer),
       p as (select * from public.wire_promos where id = p_promo)
  select (cardinality(f.types) = 0 or (select business_id from p) is null
            or exists (select 1 from public.business_types bt where bt.business_id = (select business_id from p) and bt.type = any(f.types))
            or not exists (select 1 from public.business_types bt where bt.business_id = (select business_id from p)))
     and (cardinality(f.genres) = 0 or not exists (select 1 from public.wire_promo_tags t where t.promo_id = p_promo and t.facet = 'genre')
            or exists (select 1 from public.wire_promo_tags t where t.promo_id = p_promo and t.facet = 'genre' and t.value = any(f.genres)))
     and (cardinality(f.territories) = 0 or not exists (select 1 from public.wire_promo_tags t where t.promo_id = p_promo and t.facet = 'territory')
            or exists (select 1 from public.wire_promo_tags t where t.promo_id = p_promo and t.facet = 'territory' and t.value = any(f.territories)))
  from f;
$$;

-- How a promo reaches a member (W3), now with the follow's mode and scope. First route wins.
create or replace function private.wire_route(p_promo uuid, p_viewer uuid, out via text, out via_ref uuid)
language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; sp uuid; g uuid; mode text; scope_ok boolean;
begin
  select * into p from public.wire_promos where id = p_promo;
  if p.id is null or p.state not in ('published', 'unclaimed') or p_viewer is null then return; end if;
  select gm.group_id into g from public.wire_promo_groups pg join public.group_members gm on gm.group_id = pg.group_id and gm.profile_id = p_viewer
  where pg.promo_id = p_promo limit 1;
  if p.audience = 'limited' then
    if g is not null then via := 'group'; via_ref := g; end if;
    return;
  end if;
  if p.business_id is not null and p.followers then
    select f.promos into mode from public.business_follows f where f.business_id = p.business_id and f.profile_id = p_viewer;
    if mode = 'everything' then via := 'business_follow'; via_ref := p.business_id; return; end if;
  end if;
  if g is not null then via := 'group'; via_ref := g; return; end if;
  select profile_id into sp from public.wire_senders where id = p.sender_id;
  if sp is not null then
    select pf.promos_from is null or pf.promos_from = p.business_id into scope_ok from public.person_follows pf where pf.follower = p_viewer and pf.followed = sp;
    if scope_ok then via := 'person_follow'; via_ref := sp; return; end if;
  end if;
  if mode = 'filters' and private.wire_matches(p_promo, p_viewer) then via := 'filter'; via_ref := p.business_id; return; end if;
  if p.business_id is not null and (select count(*) from public.wire_promos q where q.business_id = p.business_id and q.state in ('published', 'unclaimed')
        and q.published_at <= p.published_at) <= 5 then
    via := 'newcomer'; return;
  end if;
  via := 'everything';
end $$;

-- ---------- for members ----------
-- Everything: as in W3, without senders the member muted.
create or replace function public.wire_feed(p_before timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); out jsonb := '[]'::jsonb; r record; rt record; seen uuid[] := '{}'; n int := 0;
begin
  if uid is null then raise exception 'not signed in'; end if;
  for r in select id, dup_group_id from public.wire_promos where state in ('published', 'unclaimed') and (p_before is null or published_at < p_before)
           order by published_at desc limit 300 loop
    continue when r.dup_group_id = any(seen);
    select * into rt from private.wire_route(r.id, uid);
    continue when rt.via is null or private.wire_muted(r.id, uid);
    seen := seen || r.dup_group_id;
    perform private.wire_reached(r.id, uid, rt.via, rt.via_ref, 'feed');
    out := out || jsonb_build_array(private.wire_card(r.id, uid));
    n := n + 1;
    exit when n >= 30;
  end loop;
  return out;
end $$;

-- My issue: as in W3, but only what reaches the member through who they follow, nothing muted, and nothing while
-- their Promos switch is off ('off': true tells the screen why it's empty).
create or replace function public.wire_issue(p_week date default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); tz text; cur timestamptz; st timestamptz; wk date;
  r record; k int := 0; seen uuid[] := '{}'; off boolean;
begin
  if uid is null then raise exception 'not signed in'; end if;
  tz := coalesce((select timezone from public.profiles where id = uid), 'Pacific/Auckland');
  off := coalesce((select not issue_on from public.wire_prefs where profile_id = uid), false);
  cur := private.wire_issue_start(uid);
  st := case when p_week is null then cur else ((date_trunc('week', p_week::timestamp) + interval '6 hours') at time zone tz) end;
  wk := (st at time zone tz)::date;
  if st > cur then return jsonb_build_object('week', wk, 'cover', null, 'items', '[]'::jsonb, 'off', off); end if;
  if off and not exists (select 1 from public.wire_issue_items where profile_id = uid and week = wk) then
    return jsonb_build_object('week', wk, 'cover', null, 'items', '[]'::jsonb, 'off', true);
  end if;
  if not exists (select 1 from public.wire_issue_items where profile_id = uid and week = wk) then
    for r in select p.id, p.dup_group_id, x.via, x.via_ref from public.wire_promos p, lateral private.wire_route(p.id, uid) x
             where p.state in ('published', 'unclaimed') and p.published_at >= st - interval '7 days' and p.published_at < st
               and x.via in ('business_follow', 'group', 'person_follow', 'filter') and not private.wire_muted(p.id, uid)
             order by array_position(array['business_follow', 'group', 'person_follow', 'filter'], x.via), p.published_at desc
             limit 200 loop
      continue when r.dup_group_id = any(seen);
      seen := seen || r.dup_group_id;
      k := k + 1;
      insert into public.wire_issue_items (profile_id, week, promo_id, position, via) values (uid, wk, r.id, k, r.via) on conflict do nothing;
      perform private.wire_reached(r.id, uid, r.via, r.via_ref, 'issue');
      exit when k >= 60;
    end loop;
  end if;
  return jsonb_build_object('week', wk, 'off', off,
    'cover', (select i.promo_id from public.wire_issue_items i join public.wire_promos p on p.id = i.promo_id
              where i.profile_id = uid and i.week = wk and p.state in ('published', 'unclaimed') and not private.wire_muted(p.id, uid)
              order by (select count(*) from public.wire_reactions x where x.promo_id = i.promo_id and x.reaction = 'into_it') desc, i.position limit 1),
    'items', coalesce((select jsonb_agg(private.wire_card(i.promo_id, uid) order by i.position)
      from public.wire_issue_items i join public.wire_promos p on p.id = i.promo_id
      where i.profile_id = uid and i.week = wk and p.state in ('published', 'unclaimed') and not private.wire_muted(p.id, uid)), '[]'::jsonb));
end $$;

-- The Promos switch and the standing filters, with the values a member can pick from.
create or replace function public.wire_prefs_get()
returns jsonb language sql stable security definer set search_path = '' as $$
  select case when (select auth.uid()) is null then null else jsonb_build_object(
    'issue_on', coalesce(w.issue_on, true), 'types', coalesce(w.types, '{}'), 'genres', coalesce(w.genres, '{}'), 'territories', coalesce(w.territories, '{}'),
    'choices', jsonb_build_object(
      'types', to_jsonb(array['label', 'publisher', 'distributor', 'management', 'agency', 'promoter', 'studio', 'venue', 'media', 'music_supervisor', 'artist']),
      'genres', (select jsonb_agg(value order by position) from public.wire_tag_values where facet = 'genre'),
      'territories', (select jsonb_agg(value order by position) from public.wire_tag_values where facet = 'territory'))) end
  from (select 1) one left join public.wire_prefs w on w.profile_id = (select auth.uid());
$$;

-- p_issue_on null keeps the switch as it is; a null list keeps that list as it is.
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
  insert into public.wire_prefs as w (profile_id, issue_on, types, genres, territories)
  values (uid, coalesce(p_issue_on, true), coalesce(p_types, '{}'), coalesce(p_genres, '{}'), coalesce(p_territories, '{}'))
  on conflict (profile_id) do update set issue_on = coalesce(p_issue_on, w.issue_on), types = coalesce(p_types, w.types),
    genres = coalesce(p_genres, w.genres), territories = coalesce(p_territories, w.territories), updated_at = now()
  returning * into after;
  if before.profile_id is null or before.issue_on is distinct from after.issue_on then
    insert into public.wire_following_log (profile_id, what, value, source) values (uid, 'issue', jsonb_build_object('on', after.issue_on), p_source);
  end if;
  if before.profile_id is null or before.types is distinct from after.types or before.genres is distinct from after.genres or before.territories is distinct from after.territories then
    insert into public.wire_following_log (profile_id, what, value, source)
    values (uid, 'filters', jsonb_build_object('types', after.types, 'genres', after.genres, 'territories', after.territories), p_source);
  end if;
end $$;

-- One sender's promos. p_setting:
--   a business: 'everything' or 'filters' (only if you follow it), or 'off' (mute; works whether or not you follow it)
--   a person:   'everywhere', or 'only' with p_business (one of the businesses they send from), or 'off' (mute)
-- Anything but 'off' takes a mute away.
create or replace function public.wire_follow_set(p_sender_kind text, p_sender_id uuid, p_setting text, p_business uuid default null, p_source text default 'sheet')
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); was_muted boolean;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_source not in ('settings', 'sheet', 'promo', 'business_page') then raise exception 'bad source'; end if;
  if p_sender_kind = 'business' then
    if p_setting not in ('everything', 'filters', 'off') then raise exception 'bad setting'; end if;
    if not exists (select 1 from public.businesses where id = p_sender_id) then raise exception 'not found'; end if;
  elsif p_sender_kind = 'person' then
    if p_setting not in ('everywhere', 'only', 'off') then raise exception 'bad setting'; end if;
    if not exists (select 1 from public.profiles where id = p_sender_id) or p_sender_id = uid then raise exception 'not found'; end if;
  else raise exception 'bad sender kind'; end if;
  was_muted := exists (select 1 from public.hear_from where profile_id = uid and sender_kind = p_sender_kind and sender_id = p_sender_id and kind = 'promos');
  if p_setting = 'off' then
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source)
    values (uid, p_sender_kind, p_sender_id, 'promos', 'muted', 'settings')
    on conflict (profile_id, sender_kind, sender_id, kind) do update set state = 'muted', until = null, source = 'settings', updated_at = now();
    if not was_muted then
      insert into public.wire_following_log (profile_id, what, sender_kind, sender_id, value, source) values (uid, 'mute', p_sender_kind, p_sender_id, '{"muted": true}', p_source);
    end if;
    return;
  end if;
  if was_muted then
    delete from public.hear_from where profile_id = uid and sender_kind = p_sender_kind and sender_id = p_sender_id and kind = 'promos';
    insert into public.wire_following_log (profile_id, what, sender_kind, sender_id, value, source) values (uid, 'mute', p_sender_kind, p_sender_id, '{"muted": false}', p_source);
  end if;
  if p_sender_kind = 'business' then
    update public.business_follows set promos = p_setting where business_id = p_sender_id and profile_id = uid and promos <> p_setting;
    if found then
      insert into public.wire_following_log (profile_id, what, sender_kind, sender_id, value, source) values (uid, 'business_mode', 'business', p_sender_id, jsonb_build_object('mode', p_setting), p_source);
    end if;
  else
    if p_setting = 'only' and (p_business is null or not exists (select 1 from public.business_members where business_id = p_business and profile_id = p_sender_id)) then
      raise exception 'not one of their businesses';
    end if;
    update public.person_follows set promos_from = case when p_setting = 'only' then p_business end
    where follower = uid and followed = p_sender_id and promos_from is distinct from case when p_setting = 'only' then p_business end;
    if found then
      insert into public.wire_following_log (profile_id, what, sender_kind, sender_id, value, source)
      values (uid, 'person_scope', 'person', p_sender_id, jsonb_build_object('only_from', case when p_setting = 'only' then p_business end), p_source);
    end if;
  end if;
end $$;

-- What reaches the member on the wire, per sender, for Who you hear from and the sender sheets: businesses and people
-- they follow, and anyone they muted. A person comes with the businesses they're part of.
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
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', pp.id, 'name', private.person_name(pp.id), 'handle', pr.handle, 'picture', pr.avatar_path,
        'follows', exists (select 1 from public.person_follows pf, me where pf.follower = me.id and pf.followed = pp.id),
        'only_from', pp.promos_from, 'muted', exists (select 1 from muted m where m.sender_kind = 'person' and m.sender_id = pp.id),
        'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', bz.id, 'name', bz.name, 'handle', bz.handle, 'picture', bz.logo_path,
              'follows', exists (select 1 from public.business_follows f, me where f.profile_id = me.id and f.business_id = bz.id),
              'muted', exists (select 1 from muted m where m.sender_kind = 'business' and m.sender_id = bz.id)) order by lower(bz.name))
            from public.business_members bm join public.businesses bz on bz.id = bm.business_id where bm.profile_id = pp.id), '[]'::jsonb))
        order by lower(private.person_name(pp.id)))
      from people pp join public.profiles pr on pr.id = pp.id), '[]'::jsonb)) end;
$$;

-- A business page's "On the News wire": its promos that reach this member, from the last 30 days, and the latest.
create or replace function public.business_wire_summary(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); n int := 0; latest jsonb; r record; rt record;
begin
  if uid is null then raise exception 'not signed in'; end if;
  for r in select id, title, published_at from public.wire_promos where business_id = p_business and state = 'published' and published_at > now() - interval '30 days'
           order by published_at desc limit 200 loop
    select * into rt from private.wire_route(r.id, uid);
    continue when rt.via is null;
    n := n + 1;
    if latest is null then latest := jsonb_build_object('id', r.id, 'title', r.title, 'published_at', r.published_at); end if;
  end loop;
  return jsonb_build_object('count', n, 'latest', latest);
end $$;

-- A business's promos that reach this member, newest first, 30 at a time. Shown cards count as reached (from the business page).
create or replace function public.wire_business_promos(p_business uuid, p_before timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); out jsonb := '[]'::jsonb; r record; rt record; n int := 0;
begin
  if uid is null then raise exception 'not signed in'; end if;
  for r in select id from public.wire_promos where business_id = p_business and state = 'published' and (p_before is null or published_at < p_before)
           order by published_at desc limit 300 loop
    select * into rt from private.wire_route(r.id, uid);
    continue when rt.via is null;
    perform private.wire_reached(r.id, uid, rt.via, rt.via_ref, 'business');
    out := out || jsonb_build_array(private.wire_card(r.id, uid));
    n := n + 1;
    exit when n >= 30;
  end loop;
  return out;
end $$;

revoke all on function private.wire_muted(uuid, uuid), private.wire_matches(uuid, uuid) from public, anon, authenticated;
revoke all on function public.wire_prefs_get(), public.wire_prefs_set(boolean, text[], text[], text[], text), public.wire_follow_set(text, uuid, text, uuid, text),
  public.my_wire_following(), public.business_wire_summary(uuid), public.wire_business_promos(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.wire_prefs_get(), public.wire_prefs_set(boolean, text[], text[], text[], text), public.wire_follow_set(text, uuid, text, uuid, text),
  public.my_wire_following(), public.business_wire_summary(uuid), public.wire_business_promos(uuid, timestamptz) to authenticated;

-- Who you hear from's email list (groups_2b), unchanged except that promos mutes stay out of it: muting a sender on
-- the wire isn't an email choice. The wire's own state comes from my_wire_following().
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
    'snoozed_until', (select emails_snoozed_until from public.profile_private where id = (select id from me)),
    'senders', coalesce((select jsonb_agg(x order by lower(x->>'name')) from (
      select jsonb_build_object('sender_kind', s.sk, 'sender_id', s.sid,
        'name', case when s.sk = 'business' then b.name else private.person_name(s.sid) end,
        'handle', case when s.sk = 'business' then b.handle else p.handle end,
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
