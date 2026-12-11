-- Ticket 05: only members read members. Review report, "Fix before the beta" 2 (the database half).
-- Spec: vault App/Tickets/review-fixes/spec.md, "Members only".
--
-- What changes
--   * private.is_member(): the one "is a member" check. A member is someone signed in who has a profile. A profile
--     can only be made by an approved email ("approved create own profile" asks private.is_approved_email()), and
--     nothing else records approval, so having a profile is what "approved" means here. A member who chose "Hide for
--     30 days" still counts: they can still sign in and keep their account. Security definer, so it reads profiles
--     without going through profiles' own read rule (no recursion).
--   * The read rules on profiles, events, rsvps, business_members (teams), businesses, event_organizers and
--     event_series now ask it. Being signed in is no longer enough. Members read exactly what they read before.
--     Your own profile row stays readable without it: the app reads it to tell "no profile yet" and show the form.
--     Strangers (anon) are untouched: their one direct rule ("anyone reads public events") is not changed.
--   * member_work(p_profile) (another member's work faces): members only, where it used to be anyone signed in.
--   * open_card(): counting the open can no longer fail the link. A viewer with no profile is counted like a stranger
--     (no viewer). If the count can't be written at all (a read-only database, a fault), the card still comes back and
--     the reason goes to the database log as a warning with its SQLSTATE. It also returns 'member', so the card page
--     can send a signed-in person with no profile to finish it (keeping the card to connect to) instead of an error.
--   * link_health() also opens a card as someone signed in with no profile (Tim, 12 Dec).
--   * public_event(): returns 'member' (true for a member), so the event page sends only members into the app.
--     A members-only event's description is for members, as it is for strangers; 'signed_in' stays as it was.
--   * No write rules change. No new tables or columns.
-- Safe to run twice.

create or replace function private.is_member()
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.profiles p where p.id = (select auth.uid())) $$;
revoke all on function private.is_member() from public, anon;
grant execute on function private.is_member() to authenticated;   -- read rules run as the member

drop policy if exists "members read profiles" on public.profiles;
create policy "members read profiles" on public.profiles for select to authenticated
  using (id = (select auth.uid()) or ((select private.is_member()) and deleting_at is null));

drop policy if exists "members read events" on public.events;
create policy "members read events" on public.events for select to authenticated
  using ((select private.is_member()));

drop policy if exists "see own and public rsvps" on public.rsvps;
create policy "see own and public rsvps" on public.rsvps for select to authenticated
  using ((select private.is_member())
         and (profile_id = (select auth.uid()) or visibility = 'public' or private.is_event_host(event_id)));

drop policy if exists "members read teams" on public.business_members;
create policy "members read teams" on public.business_members for select to authenticated
  using ((select private.is_member()));

drop policy if exists "members read businesses" on public.businesses;
create policy "members read businesses" on public.businesses for select to authenticated
  using ((select private.is_member()));

drop policy if exists "members read organizers" on public.event_organizers;
create policy "members read organizers" on public.event_organizers for select to authenticated
  using ((select private.is_member()));

drop policy if exists "members read series" on public.event_series;
create policy "members read series" on public.event_series for select to authenticated
  using ((select private.is_member()));

-- Another member's work faces (the work cards on their page). Same body, members only.
create or replace function public.member_work(p_profile uuid)
 returns table(id uuid, business_id uuid, name text, handle text, logo_path text, title text)
 language sql stable security definer set search_path to 'public'
as $function$
  select w.id, b.id, b.name, b.handle, coalesce(b.logo_path, pb.logo_path), w.title
  from work_emails w
  left join businesses b on b.id = w.business_id
  left join businesses pb on pb.id = b.parent_id
  where w.profile_id = p_profile and private.is_member()
  order by w.position, w.created_at;
$function$;
revoke all on function public.member_work(uuid) from public, anon;
grant execute on function public.member_work(uuid) to authenticated;

-- Opening a card someone passed on shows who introduced you. Counting the open never stops the card showing.
create or replace function public.open_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare c public.cards; me uuid := auth.uid(); viewer uuid; sh uuid; t text := case when p_tag ~ '^[a-z0-9]{8,16}$' then p_tag end; via jsonb;
  member boolean := false;
begin
  c := private.resolve_card(p_token, p_face);
  if c.id is null then return null; end if;
  if t is not null then
    select s.id, case when s.method like 'pass_%' then jsonb_build_object('first_name', p.first_name, 'last_name', p.last_name, 'handle', p.handle) end
      into sh, via
    from public.card_shares s join public.cards sc on sc.id = s.card_id left join public.profiles p on p.id = s.sharer_id and p.deleting_at is null
    where s.tag = t and sc.profile_id = c.profile_id;
  end if;
  member := me is not null and exists (select 1 from public.profiles p where p.id = me);
  begin   -- the count: a sign-in with no profile is counted as a stranger. If it can't be saved the card still shows (rule 1)
    if member then viewer := me; end if;
    if (me is null or me is distinct from c.profile_id) and not exists (
        select 1 from public.card_opens o where o.card_id = c.id and o.viewer_id is not distinct from viewer
          and o.tag is not distinct from t and o.opened_at > now() - interval '30 seconds') then
      if sh is null then   -- no tag, or one we don't know: the most recent share of this card, else of this member's cards
        select s.id into sh from public.card_shares s where s.card_id = c.id and s.created_at <= now() order by s.created_at desc limit 1;
        if sh is null then
          select s.id into sh from public.card_shares s join public.cards sc on sc.id = s.card_id
          where sc.profile_id = c.profile_id and s.created_at <= now() order by s.created_at desc limit 1;
        end if;
      end if;
      insert into public.card_opens (card_id, tag, share_id, viewer_id) values (c.id, t, sh, viewer);
    end if;
  exception when others then
    -- never silent: the reason goes to the database log, so a fault in the who-brought-whom record is seen and fixed
    raise warning 'open_card: the open of card % was not recorded: % (SQLSTATE %)', c.id, sqlerrm, sqlstate;
  end;
  return private.card_json(c) || case when via is not null then jsonb_build_object('via', via) else '{}'::jsonb end
         || jsonb_build_object('member', member);   -- the card page: a signed-in person with no profile finishes it first
end $$;
grant execute on function public.open_card(text, uuid, uuid, text) to anon, authenticated;

-- The public event page. Anyone can call it. Strangers get the area only (venue and city).
-- The street address comes back only for someone who has RSVPed going or maybe, or who manages the event.
-- Members-only events give anyone who isn't a member a short version: no description.
create or replace function public.public_event(p_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare e public.events; me uuid := (select auth.uid()); b public.businesses; pb public.businesses;
  host_name text; host_handle text; host_logo text; house boolean := false; can_see boolean := false; my_status text;
  member boolean := false;
begin
  select * into e from public.events where id = p_id;
  if not found then return null; end if;
  if e.business_id is not null then
    select * into b from public.businesses where id = e.business_id;
    select * into pb from public.businesses where id = b.parent_id;
    host_name := b.name; host_handle := b.handle; host_logo := coalesce(b.logo_path, pb.logo_path); house := coalesce(b.is_house, false);
  else
    select coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), p.handle), p.handle into host_name, host_handle
    from public.profiles p where p.id = e.host_id and p.deleting_at is null;
  end if;
  if me is not null then
    member := private.is_member();
    select r.status into my_status from public.rsvps r where r.event_id = e.id and r.profile_id = me;
    can_see := my_status in ('going', 'maybe') or private.can_manage_event(e.id);
  end if;
  return jsonb_build_object(
    'id', e.id, 'title', e.title, 'translations', e.translations,
    'starts_at', e.starts_at, 'ends_at', e.ends_at, 'timezone', e.timezone,
    'venue', e.venue, 'city', e.city,
    'address', case when can_see then e.address end,
    'description', case when e.visibility = 'public' or member then e.description end,
    'members_only', e.visibility <> 'public',
    'cancelled', coalesce(e.cancelled, false), 'rsvp_open', coalesce(e.rsvp_open, true),
    'over', coalesce(e.ends_at, e.starts_at + interval '3 hours') < now(),
    'poster_path', e.poster_path, 'cover_path', e.cover_path,
    'look', coalesce(e.look, '{}'::jsonb), 'poster_line', e.poster_line,
    'host', jsonb_build_object('name', host_name, 'handle', host_handle, 'logo_path', host_logo, 'business', e.business_id is not null),
    'house', house,
    'signed_in', me is not null, 'member', member, 'my_rsvp', my_status);
end $function$;
revoke all on function public.public_event(uuid) from public;
grant execute on function public.public_event(uuid) to anon, authenticated;

-- link_health(): a card opened by someone signed in with no profile yet still opens, and counts as a stranger's open.
-- Patched in place, like link_health_hidden.sql, so the rest of the function stays exactly as it is.
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
begin
  if position('signed in without a profile' in d) = 0 then
    if position('    cid := connect_by_card(ha, wcode, null, tg); n := n + 1;' in d) = 0 then raise exception 'link_health: connect pattern not found'; end if;
    d := replace(d, '    cid := connect_by_card(ha, wcode, null, tg); n := n + 1;',
'    declare np uuid := gen_random_uuid(); begin
      insert into auth.users (id, email, aud, role) values (np, ''zzhealthn'' || substr(replace(np::text, ''-'', ''''), 1, 8) || ''@invalid.test'', ''authenticated'', ''authenticated'');
      perform set_config(''request.jwt.claims'', json_build_object(''sub'', np, ''role'', ''authenticated'')::text, true);
      c := open_card(ha, pcode, null, null); n := n + 2;
      if c is null then problems := problems || text ''a card link fails for someone signed in without a profile''; end if;
      if not exists (select 1 from card_opens o where o.card_id = pc and o.viewer_id is null and o.opened_at = now()) then
        problems := problems || text ''a card opened by someone signed in without a profile was not counted''; end if;
    end;
    perform set_config(''request.jwt.claims'', json_build_object(''sub'', b, ''role'', ''authenticated'')::text, true);
    cid := connect_by_card(ha, wcode, null, tg); n := n + 1;');
    execute d;
  end if;
end $patch$;
