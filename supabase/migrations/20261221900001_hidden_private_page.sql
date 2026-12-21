-- Hidden events, ticket 03: the link to a hidden event opens a short "private event" answer for anyone who isn't one of
-- its readers. Database half: the page itself is in docs/app (event.js, app.js).
-- Spec: vault App/Tickets/hidden-events/spec.md, "Opening the link without an invite" and "Implementation decisions".
--
-- What changes
--   1. private.event_page_json(p_id): the event page's answer, exactly as public.public_event gave it before this file
--      (20261211233427_members_only_reads.sql), moved into a helper so two functions can share it. No grants.
--   2. public.public_event(p_id), same signature and grants. Three different answers, so a link never fails by mistake:
--        no such event: null, as before;
--        a hidden event the caller can't see (private.can_see_event says no, and nothing else is asked): only
--          {"private": true, "host": {name, handle, logo_path, business: true}, "signed_in": <bool>}, the business
--          that runs it and whether the caller is signed in. No id, title, dates, place, description, pictures or look;
--        anything else (an event that isn't hidden; a hidden one for a reader): the answer it gave before, key for key.
--   3. public.guest_invite_view(p_token), same signature and grants: for a hidden event only, one more key, 'event',
--      the event as public_event gives it to a reader (the caller's own signed_in, member and my_rsvp), with its
--      address null (the guest's address stays the top-level 'address', by their answer, as before). The token alone
--      lets the guest through, whatever events.email_guests says: links already given keep working (Tim, 20 Dec).
--      For an event that isn't hidden the answer is unchanged, with no 'event' key. guest_rsvp is not replaced: it
--      returns guest_invite_view(token) || {ok: true}, so it carries the new key too.
--
-- With today's front end nothing on screen changes: no hidden event can exist on production until ticket 04 (the
-- trigger events_hidden_shut), and every other event's answers are the same as before.
-- Safe to run twice.

-- 1. The event page's answer, shared -----------------------------------------------------------------------------------
-- Strangers get the area only (venue and city). The street address comes back only for someone who has RSVPed going or
-- maybe, or who manages the event. Members-only events give anyone who isn't a member a short version: no description.
-- Asks nothing about hidden: the callers below decide who reaches it.
-- Not security definer: only the two security-definer functions below call it, so it runs as their owner.
create or replace function private.event_page_json(p_id uuid)
 returns jsonb language plpgsql stable set search_path to ''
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
revoke all on function private.event_page_json(uuid) from public, anon, authenticated;

-- 2. The public event page ----------------------------------------------------------------------------------------------
create or replace function public.public_event(p_id uuid)
 returns jsonb language plpgsql stable security definer set search_path to ''
as $function$
declare e public.events; b public.businesses; pb public.businesses;
begin
  select * into e from public.events where id = p_id;
  if not found then return null; end if;
  -- a hidden event the caller can't see: that it's private, the business that runs it, and whether they're signed in
  if e.visibility = 'hidden' and not private.can_see_event(e.id) then
    select * into b from public.businesses where id = e.business_id;
    select * into pb from public.businesses where id = b.parent_id;
    return jsonb_build_object(
      'private', true,
      'host', jsonb_build_object('name', b.name, 'handle', b.handle, 'logo_path', coalesce(b.logo_path, pb.logo_path), 'business', true),
      'signed_in', (select auth.uid()) is not null);
  end if;
  return private.event_page_json(e.id);
end $function$;
revoke all on function public.public_event(uuid) from public;
grant execute on function public.public_event(uuid) to anon, authenticated;

-- 3. The guest's invite page (as in 20261220213032_guest_list_event_owned.sql; a hidden event adds 'event') -----------
create or replace function public.guest_invite_view(p_token uuid)
 returns jsonb language sql stable security definer set search_path to '' as $function$
  select jsonb_build_object(
    'event_id', gi.event_id,
    'first_name', split_part(trim(gi.guest_name), ' ', 1),
    'from_name', coalesce(private.person_name(gi.invited_by), (select name from public.businesses where id = gi.business_id)),
    'message', gi.message,
    'rsvp', gi.rsvp,
    'can_rsvp', coalesce(e.rsvp_open, true) and not coalesce(e.cancelled, false) and coalesce(e.ends_at, e.starts_at + interval '3 hours') > now(),
    'address', case when gi.rsvp in ('going', 'maybe') and not coalesce(e.cancelled, false) then e.address end,
    'description', e.description)
    -- a hidden event: the page can't read it with public_event, so the event comes with the guest's own answer
    || case when e.visibility = 'hidden'
            then jsonb_build_object('event', private.event_page_json(e.id) || jsonb_build_object('address', null))
            else '{}'::jsonb end
  from public.guest_invites gi join public.events e on e.id = gi.event_id
  where gi.link_token = p_token;
$function$;
revoke all on function public.guest_invite_view(uuid) from public;
grant execute on function public.guest_invite_view(uuid) to anon, authenticated;
