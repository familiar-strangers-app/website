-- An event's description and its translations go to the same people (new look, ticket 58 part 4).
--
-- private.event_page_json: "reads" says who is given the description, in every language: anyone, for a public event; a member
-- who isn't on hold, for any other. Everybody else is given each language with its other words, the title among them. A
-- language that holds nothing else stays, as {}. One that isn't an object isn't given to them.
--
-- public_event and guest_invite_view give what this function gives, so the rule is here and nowhere else.
--
-- Adds only: no new grant. Safe to run twice, and before or after 20261231100001_hold_last_answers.sql.
-- Test: tools/rollback_tests/event_translations_with_description_checks.sql.

create or replace function private.event_page_json(p_id uuid)
 returns jsonb language plpgsql stable set search_path to ''
as $function$
declare e public.events; me uuid := (select auth.uid()); b public.businesses; pb public.businesses;
  host_name text; host_handle text; host_logo text; house boolean := false; can_see boolean := false; my_status text;
  member boolean := false; held boolean := false; reads boolean;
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
    -- someone on hold: what a signed-out visitor sees, and the street address of an event this member is still going to
    if private.on_hold(me) then held := true; member := false; can_see := coalesce(my_status = 'going', false); end if;
  end if;
  reads := e.visibility = 'public' or member;   -- the description, in every language it's written in
  return jsonb_build_object(
    'id', e.id, 'title', e.title,
    'translations', case when reads then e.translations when jsonb_typeof(e.translations) = 'object' then
      (select coalesce(jsonb_object_agg(l.key, l.value - 'description'), '{}'::jsonb) from jsonb_each(e.translations) l where jsonb_typeof(l.value) = 'object') end,
    'starts_at', e.starts_at, 'ends_at', e.ends_at, 'timezone', e.timezone,
    'venue', e.venue, 'city', e.city,
    'address', case when can_see then e.address end,
    'description', case when reads then e.description end,
    'members_only', e.visibility <> 'public',
    'cancelled', coalesce(e.cancelled, false), 'rsvp_open', coalesce(e.rsvp_open, true),
    'over', coalesce(e.ends_at, e.starts_at + interval '3 hours') < now(),
    'poster_path', e.poster_path, 'cover_path', e.cover_path,
    'look', coalesce(e.look, '{}'::jsonb), 'poster_line', e.poster_line,
    'host', jsonb_build_object('name', host_name, 'handle', host_handle, 'logo_path', host_logo, 'business', e.business_id is not null),
    'house', house,
    'signed_in', me is not null, 'member', member, 'my_rsvp', my_status) || case when held then '{"on_hold": true}'::jsonb else '{}'::jsonb end;
end $function$;
revoke all on function private.event_page_json(uuid) from public, anon, authenticated;
