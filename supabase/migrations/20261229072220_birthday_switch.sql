-- The birthday switch (new look, ticket 104, part 1).
--
-- What it does
--   * public.profile_private.birthday_shown: the member's own switch, "Show it to people I'm connected to". Empty means
--     off, so it starts off for everyone and no row is updated here. Only the member reads or sets it.
--   * a profile_private row is read by its owner and nobody else. What other people see of it comes through functions.
--   * my_contact_dates() gives a connection's birthday (day and month) only while that person's switch is on. The rest
--     of its line (who they are, when you connected, when and where you first met) doesn't depend on the switch.
--
-- A birthday already saved stays saved, whatever the switch says. When an account is deleted the whole row goes
-- (private.former_member_rules), this column with it.
-- Safe to run twice.

-- ---------- 1. the switch ----------
alter table public.profile_private add column if not exists birthday_shown boolean;
grant select (birthday_shown), insert (birthday_shown), update (birthday_shown) on public.profile_private to authenticated;

-- ---------- 2. who reads a private row: its owner ----------
alter policy "contacts read private details" on public.profile_private using (id = (select auth.uid()));

-- ---------- 3. the Birthdays view in Contacts ----------
CREATE OR REPLACE FUNCTION public.my_contact_dates()
 RETURNS TABLE(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, birth_day smallint, birth_month smallint, connected_on date, first_met_on date, first_met_where text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with mine as (
    select case when c.requester = auth.uid() then c.addressee else c.requester end as other, c.accepted_at, c.created_at
    from connections c where c.status = 'accepted' and auth.uid() in (c.requester, c.addressee)
  ), met as (
    select distinct on (m.member_id) m.member_id, coalesce(e.starts_at::date, g.happened_on) as on_date, coalesce(e.title, g.name) as place
    from met_at m left join events e on e.id = m.event_id and private.can_see_event(e.id) left join my_log_events g on g.id = m.log_event_id
    where m.owner = auth.uid() and m.member_id is not null
    order by m.member_id, coalesce(e.starts_at::date, g.happened_on)
  )
  select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path,
         case when pp.birthday_shown then pp.birth_day end, case when pp.birthday_shown then pp.birth_month end,
         coalesce(mine.accepted_at, mine.created_at)::date, met.on_date, met.place
  from mine join profiles p on p.id = mine.other
  left join profile_private pp on pp.id = p.id
  left join met on met.member_id = p.id;
$function$;
