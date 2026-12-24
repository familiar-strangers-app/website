-- Hidden events, ticket 12: the office account opens one hidden event at a time, and each open is written in the admin log.
-- Database only. Two new functions; no table, column, policy or existing function changes, and who may see a hidden event
-- (private.can_see_event) stays as it was. Neither function asks it: they are for one account, which isn't a reader.
--
--   1. public.admin_hidden_events(): the hidden events, nameless: id, date, cancelled and the business. Not logged.
--   2. public.admin_event_open(event): one hidden event, read only, as its own team sees it, with no address and no link.
--      An answer given without a name comes without the name. It writes its own row in private.admin_audit before it returns
--      (private.admin_audit_add writes nothing, and says nothing, when is_admin is false), so no row, no event.
--      A missing event, and one that isn't hidden, get their own answer and no row.
--
-- Both refuse anyone but the office account (profiles.backoffice) with admin unlocked (private.is_admin). Being a super
-- admin is not enough.
-- Safe to run twice.

-- 1. The list --------------------------------------------------------------------------------------------------------------
create or replace function public.admin_hidden_events() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (private.is_admin() and private.is_backoffice((select auth.uid()))) then raise exception 'not allowed'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'starts_at', x.starts_at, 'timezone', x.timezone,
           'cancelled', x.cancelled, 'business', x.business) order by x.starts_at desc, x.id)
    from (select e.id, e.starts_at, e.timezone, e.cancelled, b.name as business
          from public.events e left join public.businesses b on b.id = e.business_id
          where e.visibility = 'hidden' order by e.starts_at desc, e.id limit 200) x), '[]'::jsonb);
end $$;
revoke all on function public.admin_hidden_events() from public, anon;
grant execute on function public.admin_hidden_events() to authenticated;

-- 2. The open --------------------------------------------------------------------------------------------------------------
create or replace function public.admin_event_open(p_event uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare vis text; res jsonb; opened timestamptz;
begin
  if not (private.is_admin() and private.is_backoffice((select auth.uid()))) then raise exception 'not allowed'; end if;
  select e.visibility into vis from public.events e where e.id = p_event;
  if not found then return jsonb_build_object('status', 'not_found'); end if;
  if vis <> 'hidden' then return jsonb_build_object('status', 'not_hidden'); end if;

  select jsonb_build_object(
    'status', 'ok',
    'event', jsonb_build_object('id', e.id, 'title', e.title, 'description', e.description, 'starts_at', e.starts_at,
      'ends_at', e.ends_at, 'timezone', e.timezone, 'city', e.city, 'venue', e.venue, 'address', e.address,
      'cancelled', e.cancelled, 'visibility', e.visibility, 'email_guests', e.email_guests, 'series_id', e.series_id,
      'business', (select jsonb_build_object('id', b.id, 'name', b.name) from public.businesses b where b.id = e.business_id)),
    -- as the event page names them: the member hosting it first, then the rest
    'organizers', coalesce((select jsonb_agg(jsonb_build_object('first_name', p.first_name, 'last_name', p.last_name)
          order by p.id <> e.host_id, lower(concat_ws(' ', p.first_name, p.last_name)), p.id)
        from public.profiles p
        where p.id = e.host_id or exists (select 1 from public.event_organizers o where o.event_id = e.id and o.profile_id = p.id)), '[]'::jsonb),
    -- everyone invited, and everyone who answered. An answer without a name has none here either, and those come last, so
    -- the order says nothing about who they are
    'people', coalesce((select jsonb_agg(case when w.anon
            then jsonb_build_object('first_name', null, 'last_name', null, 'status', w.status, 'anonymous', true)
            else jsonb_build_object('first_name', p.first_name, 'last_name', p.last_name, 'status', w.status) end
          order by w.anon, case when not w.anon then lower(concat_ws(' ', p.first_name, p.last_name)) end, w.status,
            case when not w.anon then p.id end)
        from (select coalesce(i.profile_id, r.profile_id) as pid, coalesce(r.status, 'invited') as status,
                     coalesce(r.visibility = 'anonymous', false) as anon
              from (select i0.profile_id from public.event_invites i0 where i0.event_id = e.id) i
              full join (select r0.profile_id, r0.status, r0.visibility from public.rsvps r0 where r0.event_id = e.id) r
                on r.profile_id = i.profile_id) w
        join public.profiles p on p.id = w.pid), '[]'::jsonb),
    -- people invited by email: the name the host typed, unless what was typed is an address
    'guests', coalesce((select jsonb_agg(jsonb_build_object('name', g.nm, 'status', g.status) order by lower(g.nm) nulls last, g.status)
        from (select case when gi.guest_name !~ '[^@\s]+@[^@\s]+\.[^@\s]+' then gi.guest_name end as nm, coalesce(gi.rsvp, 'invited') as status
              from public.guest_invites gi where gi.event_id = e.id) g), '[]'::jsonb))
  into res from public.events e where e.id = p_event;

  insert into private.admin_audit (actor, action, args)
  values ((select auth.uid()), 'event_open', jsonb_build_object('event', p_event)) returning at into opened;
  return res || jsonb_build_object('opened_at', opened);
end $$;
revoke all on function public.admin_event_open(uuid) from public, anon;
grant execute on function public.admin_event_open(uuid) to authenticated;
