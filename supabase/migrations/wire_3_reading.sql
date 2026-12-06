-- News wire, batch W3 (database side): reading the wire (6 Dec 2026). The screens come from the design chat's
-- canvas; these functions are what they'll call. Plan: vault `App/News wire build plan.md`, sections 2 and 4.
--
-- * Who sees a promo, and how it reached them (private.wire_route). Each member counts once per promo, under the
--   first route in this order (build plan, posted to the design chat): follows the business, in one of the
--   promo's groups, follows the person who sent it, newcomer (a business's first 5 promos), Everything.
--   A limited promo reaches only its groups. Members never see the route.
-- * "Reached" means shown (in the issue, the feed, the business page or a shared link): wire_reach, one row per
--   promo and member, written the first time it's shown.
-- * The weekly issue comes out Monday at 6 am in the member's own time zone (design answer, 6 Dec) and holds what
--   was published in the 7 days before. It's worked out the first time the member opens it, then kept
--   (wire_issue_items), so it doesn't reshuffle. The time zone is profiles.timezone, set by the app through
--   set_my_timezone(); with none set, Pacific/Auckland. My issue's cover is the promo in it the most people were
--   into (ties: the earlier one). Everything's cover is Tim's weekly pick, in W5.
-- * Download links leave the database only for members allowed them (private.wire_view): the business's
--   "Send download links to the network" switch, the promo's download groups, the business's own team, admins.
--   Everyone else gets the streaming link; download-only buttons and links are left out.
-- * Reactions (into it / not for me), Say more notes, and events (opened, played, downloaded, clicked, see
--   original, shared), each with the time and where it happened. Names and counts are kept apart, so whatever
--   Tim decides about senders seeing names is a switch later.
-- * Share links for open promos (wire_shares); a share code records who shared it.
-- Hear-from mutes and standing filters for promos come in W4; the business inbox's Say more items and sender
-- stats in W5. All tables: RLS on, no grants, functions only.

create table if not exists public.wire_reach (
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  via text not null check (via in ('business_follow', 'group', 'person_follow', 'filter', 'newcomer', 'everything')),
  via_ref uuid,
  shown_in text not null check (shown_in in ('issue', 'feed', 'business', 'search', 'link')),
  first_shown_at timestamptz not null default now(),
  primary key (promo_id, profile_id)
);
create index if not exists wire_reach_profile_idx on public.wire_reach (profile_id, first_shown_at desc);

create table if not exists public.wire_issue_items (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  week date not null,
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  position integer not null,
  via text not null,
  primary key (profile_id, week, promo_id)
);
create index if not exists wire_issue_items_promo_idx on public.wire_issue_items (promo_id);

create table if not exists public.wire_shares (
  code text primary key check (code ~ '^[a-z0-9]{10}$'),
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now()
);
create index if not exists wire_shares_promo_idx on public.wire_shares (promo_id);
create index if not exists wire_shares_profile_idx on public.wire_shares (profile_id);

create table if not exists public.wire_events (
  id bigint generated always as identity primary key,
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('opened', 'played', 'downloaded', 'clicked', 'see_original', 'shared')),
  ref text,                 -- the track (its position) or the link
  source text not null default 'feed' check (source in ('issue', 'feed', 'business', 'search', 'link')),
  share_code text references public.wire_shares(code) on delete set null,
  at timestamptz not null default now()
);
create index if not exists wire_events_promo_idx on public.wire_events (promo_id, kind, at);
create index if not exists wire_events_profile_idx on public.wire_events (profile_id, at desc);
create index if not exists wire_events_share_idx on public.wire_events (share_code);

create table if not exists public.wire_reactions (
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  reaction text not null check (reaction in ('into_it', 'not_for_me')),
  at timestamptz not null default now(),
  primary key (promo_id, profile_id)
);
create index if not exists wire_reactions_profile_idx on public.wire_reactions (profile_id);

create table if not exists public.wire_notes (
  id uuid primary key default gen_random_uuid(),
  promo_id uuid not null references public.wire_promos(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  track integer,
  body text not null check (length(trim(body)) between 1 and 2000),
  also_into_it boolean not null default false,
  at timestamptz not null default now(),
  hidden_at timestamptz,
  hidden_by uuid references public.profiles(id) on delete set null
);
create index if not exists wire_notes_promo_idx on public.wire_notes (promo_id, at desc);
create index if not exists wire_notes_profile_idx on public.wire_notes (profile_id);
create index if not exists wire_notes_hidden_by_idx on public.wire_notes (hidden_by);

alter table public.wire_reach enable row level security;
alter table public.wire_issue_items enable row level security;
alter table public.wire_shares enable row level security;
alter table public.wire_events enable row level security;
alter table public.wire_reactions enable row level security;
alter table public.wire_notes enable row level security;
revoke all on public.wire_reach, public.wire_issue_items, public.wire_shares, public.wire_events, public.wire_reactions, public.wire_notes from anon, authenticated;

-- The member's time zone, for the Monday issue. Not readable by other members; set only through set_my_timezone().
alter table public.profiles add column if not exists timezone text;

create or replace function public.set_my_timezone(p_tz text) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_tz is null or not exists (select 1 from pg_catalog.pg_timezone_names where name = p_tz) then raise exception 'unknown time zone'; end if;
  update public.profiles set timezone = p_tz where id = uid and timezone is distinct from p_tz;
end $$;

-- When the issue showing at p_at came out for this member: the last Monday 6 am in their time zone.
create or replace function private.wire_issue_start(p_viewer uuid, p_at timestamptz default now()) returns timestamptz
language sql stable security definer set search_path = '' as $$
  with z as (select coalesce((select timezone from public.profiles where id = p_viewer), 'Pacific/Auckland') as tz)
  select ((date_trunc('week', (p_at at time zone z.tz) - interval '6 hours') + interval '6 hours') at time zone z.tz) from z;
$$;

-- ---------- who sees what ----------
-- How a promo reaches a member, or nothing if it doesn't. First route wins.
create or replace function private.wire_route(p_promo uuid, p_viewer uuid, out via text, out via_ref uuid)
language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; sp uuid; g uuid;
begin
  select * into p from public.wire_promos where id = p_promo;
  if p.id is null or p.state not in ('published', 'unclaimed') or p_viewer is null then return; end if;
  select gm.group_id into g from public.wire_promo_groups pg join public.group_members gm on gm.group_id = pg.group_id and gm.profile_id = p_viewer
  where pg.promo_id = p_promo limit 1;
  if p.audience = 'limited' then
    if g is not null then via := 'group'; via_ref := g; end if;
    return;
  end if;
  if p.business_id is not null and p.followers and exists (select 1 from public.business_follows where business_id = p.business_id and profile_id = p_viewer) then
    via := 'business_follow'; via_ref := p.business_id; return;
  end if;
  if g is not null then via := 'group'; via_ref := g; return; end if;
  select profile_id into sp from public.wire_senders where id = p.sender_id;
  if sp is not null and exists (select 1 from public.person_follows where follower = p_viewer and followed = sp) then
    via := 'person_follow'; via_ref := sp; return;
  end if;
  if p.business_id is not null and (select count(*) from public.wire_promos q where q.business_id = p.business_id and q.state in ('published', 'unclaimed')
        and q.published_at <= p.published_at) <= 5 then
    via := 'newcomer'; return;
  end if;
  via := 'everything';
end $$;

-- Is this member allowed the promo's download links?
create or replace function private.wire_downloads_ok(p_promo uuid, p_viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.wire_promos p left join public.wire_business_settings s on s.business_id = p.business_id
                 where p.id = p_promo and (coalesce(s.downloads_to_network, false)
                   or (p.business_id is not null and exists (select 1 from public.business_members m where m.business_id = p.business_id and m.profile_id = p_viewer))))
      or exists (select 1 from public.wire_download_groups dg join public.group_members gm on gm.group_id = dg.group_id and gm.profile_id = p_viewer where dg.promo_id = p_promo)
      or exists (select 1 from private.admins where user_id = p_viewer);
$$;

-- The promo as this member may see it: download links taken out unless they're allowed them.
create or replace function private.wire_view(p_promo uuid, p_viewer uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare p public.wire_promos; dl boolean; dls text[]; b jsonb; out_blocks jsonb := '[]'::jsonb; runs jsonb; r jsonb; nb jsonb;
begin
  select * into p from public.wire_promos where id = p_promo;
  dl := private.wire_downloads_ok(p_promo, p_viewer);
  select coalesce(array_agg(x->>'url'), '{}') into dls from jsonb_array_elements(p.links) x where x->>'kind' = 'download';
  select dls || coalesce(array_agg(x->>'download'), '{}') into dls from jsonb_array_elements(p.blocks) x where x->>'type' = 'track' and x->>'download' is not null;
  for b in select * from jsonb_array_elements(p.blocks) loop
    if not dl then
      if b->>'type' = 'track' then
        if b->>'stream' is null then continue; end if;
        b := b || '{"download": null}'::jsonb;
      elsif b->>'type' = 'button' and b->>'href' = any(dls) then continue;
      elsif b->>'type' = 'image' and b->>'href' = any(dls) then b := b - 'href';
      elsif b ? 'runs' then
        runs := '[]'::jsonb;
        for r in select * from jsonb_array_elements(b->'runs') loop
          runs := runs || jsonb_build_array(case when r->>'href' = any(dls) then r - 'href' else r end);
        end loop;
        b := jsonb_set(b, '{runs}', runs);
      end if;
    end if;
    out_blocks := out_blocks || jsonb_build_array(b);
  end loop;
  select jsonb_build_object(
    'id', p.id, 'title', p.title, 'summary', p.summary, 'blocks', out_blocks, 'look', p.look, 'audience', p.audience, 'published_at', p.published_at,
    'downloads', dl, 'can_share', p.audience = 'open',
    'business', (select jsonb_build_object('id', bz.id, 'name', bz.name, 'handle', bz.handle, 'logo_path', bz.logo_path) from public.businesses bz where bz.id = p.business_id),
    'sender_name', case when p.business_id is null then (select coalesce(s.display_name, split_part(s.address, '@', 2)) from public.wire_senders s where s.id = p.sender_id) end,
    'images', (select coalesce(jsonb_agg(jsonb_build_object('position', i.position, 'path', i.path, 'width', i.width, 'height', i.height) order by i.position), '[]'::jsonb)
               from public.wire_images i where i.inbound_id = p.inbound_id and i.status = 'copied'),
    'also_from', (select coalesce(jsonb_agg(distinct coalesce(bz.name, s.display_name, split_part(s.address, '@', 2))), '[]'::jsonb)
                  from public.wire_promos q left join public.businesses bz on bz.id = q.business_id left join public.wire_senders s on s.id = q.sender_id
                  where q.dup_group_id = p.dup_group_id and q.id <> p.id and q.state in ('published', 'unclaimed')),
    'my_reaction', (select reaction from public.wire_reactions where promo_id = p.id and profile_id = p_viewer),
    'newcomer', p.business_id is not null and (select count(*) from public.wire_promos q where q.business_id = p.business_id and q.state in ('published', 'unclaimed') and q.published_at <= p.published_at) <= 5)
  into nb;
  return nb;
end $$;

-- A short card for lists (issue, feed): no blocks, just enough to show and open it.
create or replace function private.wire_card(p_promo uuid, p_viewer uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', p.id, 'title', p.title, 'summary', p.summary, 'published_at', p.published_at, 'audience', p.audience,
    'business', (select jsonb_build_object('id', bz.id, 'name', bz.name, 'handle', bz.handle, 'logo_path', bz.logo_path) from public.businesses bz where bz.id = p.business_id),
    'sender_name', case when p.business_id is null then (select coalesce(s.display_name, split_part(s.address, '@', 2)) from public.wire_senders s where s.id = p.sender_id) end,
    'cover', (select jsonb_build_object('path', i.path, 'width', i.width, 'height', i.height) from public.wire_images i where i.inbound_id = p.inbound_id and i.status = 'copied' order by i.position limit 1),
    'my_reaction', (select reaction from public.wire_reactions where promo_id = p.id and profile_id = p_viewer),
    'newcomer', p.business_id is not null and (select count(*) from public.wire_promos q where q.business_id = p.business_id and q.state in ('published', 'unclaimed') and q.published_at <= p.published_at) <= 5)
  from public.wire_promos p where p.id = p_promo;
$$;

create or replace function private.wire_reached(p_promo uuid, p_viewer uuid, p_via text, p_ref uuid, p_where text) returns void
language sql security definer set search_path = '' as $$
  insert into public.wire_reach (promo_id, profile_id, via, via_ref, shown_in) values (p_promo, p_viewer, p_via, p_ref, p_where) on conflict do nothing;
$$;

-- ---------- for members ----------
-- One promo. p_source: where it was opened; p_share: the share code it came through, if any.
-- Returns null when the member can't see it (the screen says "This promo isn't available").
create or replace function public.wire_promo(p_id uuid, p_source text default 'feed', p_share text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); rt record; src text := case when p_source in ('issue', 'feed', 'business', 'search', 'link') then p_source else 'feed' end;
  sc text;
begin
  if uid is null then raise exception 'not signed in'; end if;
  select * into rt from private.wire_route(p_id, uid);
  if rt.via is null then return null; end if;
  select code into sc from public.wire_shares where code = p_share and promo_id = p_id;
  perform private.wire_reached(p_id, uid, rt.via, rt.via_ref, case when sc is not null then 'link' else src end);
  insert into public.wire_events (promo_id, profile_id, kind, source, share_code) values (p_id, uid, 'opened', case when sc is not null then 'link' else src end, sc);
  return private.wire_view(p_id, uid);
end $$;

-- Everything: newest first, 30 at a time, one per duplicate group. Shown cards count as reached.
create or replace function public.wire_feed(p_before timestamptz default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); out jsonb := '[]'::jsonb; r record; rt record; seen uuid[] := '{}'; n int := 0;
begin
  if uid is null then raise exception 'not signed in'; end if;
  for r in select id, dup_group_id from public.wire_promos where state in ('published', 'unclaimed') and (p_before is null or published_at < p_before)
           order by published_at desc limit 300 loop
    continue when r.dup_group_id = any(seen);
    select * into rt from private.wire_route(r.id, uid);
    continue when rt.via is null;
    seen := seen || r.dup_group_id;
    perform private.wire_reached(r.id, uid, rt.via, rt.via_ref, 'feed');
    out := out || jsonb_build_array(private.wire_card(r.id, uid));
    n := n + 1;
    exit when n >= 30;
  end loop;
  return out;
end $$;

-- The weekly issue: worked out the first time this member opens it, then kept. What reached them in the 7 days
-- before it came out: followed businesses and groups first, then people, newcomers, Everything; newest first within
-- each. p_week (a Monday) opens an earlier issue; a later one isn't out yet, so it comes back empty.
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
  if st > cur then return jsonb_build_object('week', wk, 'cover', null, 'items', '[]'::jsonb); end if;
  if not exists (select 1 from public.wire_issue_items where profile_id = uid and week = wk) then
    for r in select p.id, p.dup_group_id, x.via, x.via_ref from public.wire_promos p, lateral private.wire_route(p.id, uid) x
             where p.state in ('published', 'unclaimed') and p.published_at >= st - interval '7 days' and p.published_at < st and x.via is not null
             order by array_position(array['business_follow', 'group', 'person_follow', 'filter', 'newcomer', 'everything'], x.via), p.published_at desc
             limit 200 loop
      continue when r.dup_group_id = any(seen);
      seen := seen || r.dup_group_id;
      k := k + 1;
      insert into public.wire_issue_items (profile_id, week, promo_id, position, via) values (uid, wk, r.id, k, r.via) on conflict do nothing;
      perform private.wire_reached(r.id, uid, r.via, r.via_ref, 'issue');
      exit when k >= 60;
    end loop;
  end if;
  return jsonb_build_object('week', wk,
    'cover', (select i.promo_id from public.wire_issue_items i join public.wire_promos p on p.id = i.promo_id
              where i.profile_id = uid and i.week = wk and p.state in ('published', 'unclaimed')
              order by (select count(*) from public.wire_reactions x where x.promo_id = i.promo_id and x.reaction = 'into_it') desc, i.position limit 1),
    'items', coalesce((select jsonb_agg(private.wire_card(i.promo_id, uid) order by i.position)
      from public.wire_issue_items i join public.wire_promos p on p.id = i.promo_id
      where i.profile_id = uid and i.week = wk and p.state in ('published', 'unclaimed')), '[]'::jsonb));
end $$;

create or replace function public.wire_react(p_promo uuid, p_reaction text)
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); rt record;
begin
  select * into rt from private.wire_route(p_promo, uid);
  if rt.via is null then raise exception 'not available'; end if;
  if p_reaction is null then delete from public.wire_reactions where promo_id = p_promo and profile_id = uid; return; end if;
  if p_reaction not in ('into_it', 'not_for_me') then raise exception 'bad reaction'; end if;
  insert into public.wire_reactions (promo_id, profile_id, reaction) values (p_promo, uid, p_reaction)
  on conflict (promo_id, profile_id) do update set reaction = excluded.reaction, at = now();
end $$;

create or replace function public.wire_say_more(p_promo uuid, p_track integer, p_body text, p_also_into_it boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); rt record; v uuid;
begin
  select * into rt from private.wire_route(p_promo, uid);
  if rt.via is null then raise exception 'not available'; end if;
  if (select count(*) from public.wire_notes where profile_id = uid and at > now() - interval '1 hour') >= 20 then raise exception 'slow down'; end if;
  insert into public.wire_notes (promo_id, profile_id, track, body, also_into_it) values (p_promo, uid, p_track, trim(p_body), coalesce(p_also_into_it, false)) returning id into v;
  if p_also_into_it then perform public.wire_react(p_promo, 'into_it'); end if;
  return v;
end $$;

-- played, downloaded, clicked, see_original, shared. Downloads only count for members allowed them.
create or replace function public.wire_event(p_promo uuid, p_kind text, p_ref text default null, p_source text default 'feed')
returns void language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); rt record;
begin
  if p_kind not in ('played', 'downloaded', 'clicked', 'see_original', 'shared') then raise exception 'bad kind'; end if;
  select * into rt from private.wire_route(p_promo, uid);
  if rt.via is null then raise exception 'not available'; end if;
  if p_kind = 'downloaded' and not private.wire_downloads_ok(p_promo, uid) then raise exception 'not allowed'; end if;
  insert into public.wire_events (promo_id, profile_id, kind, ref, source)
  values (p_promo, uid, p_kind, left(p_ref, 500), case when p_source in ('issue', 'feed', 'business', 'search', 'link') then p_source else 'feed' end);
end $$;

-- A share link for an open promo: the same member gets the same code each time.
create or replace function public.wire_share(p_promo uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); rt record; c text;
begin
  select * into rt from private.wire_route(p_promo, uid);
  if rt.via is null then raise exception 'not available'; end if;
  if (select audience from public.wire_promos where id = p_promo) <> 'open' then raise exception 'limited promos can''t be shared'; end if;
  select code into c from public.wire_shares where promo_id = p_promo and profile_id = uid;
  if c is null then
    loop
      c := (select string_agg(substr('abcdefghjkmnpqrstuvwxyz23456789', 1 + floor(random() * 31)::int, 1), '') from generate_series(1, 10));
      exit when not exists (select 1 from public.wire_shares where code = c);
    end loop;
    insert into public.wire_shares (code, promo_id, profile_id) values (c, p_promo, uid);
  end if;
  insert into public.wire_events (promo_id, profile_id, kind, ref) values (p_promo, uid, 'shared', c);
  return c;
end $$;

revoke all on function private.wire_issue_start(uuid, timestamptz), public.set_my_timezone(text) from public, anon, authenticated;
grant execute on function public.set_my_timezone(text) to authenticated;
revoke all on function private.wire_route(uuid, uuid), private.wire_downloads_ok(uuid, uuid), private.wire_view(uuid, uuid), private.wire_card(uuid, uuid),
  private.wire_reached(uuid, uuid, text, uuid, text) from public, anon, authenticated;
revoke all on function public.wire_promo(uuid, text, text), public.wire_feed(timestamptz), public.wire_issue(date), public.wire_react(uuid, text),
  public.wire_say_more(uuid, integer, text, boolean), public.wire_event(uuid, text, text, text), public.wire_share(uuid) from public, anon, authenticated;
grant execute on function public.wire_promo(uuid, text, text), public.wire_feed(timestamptz), public.wire_issue(date), public.wire_react(uuid, text),
  public.wire_say_more(uuid, integer, text, boolean), public.wire_event(uuid, text, text, text), public.wire_share(uuid) to authenticated;
