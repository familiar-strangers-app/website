-- News wire W5a, part 2: the "Is this yours? Claim it" link on an unclaimed promo.
-- wire_promo doesn't say which sender a promo came from, so the app asks for it here, only for a promo that's
-- unclaimed, open and live, and only for signed-in members. It returns the sender's id, never its address.
create or replace function public.wire_promo_sender(p_promo uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select p.sender_id from public.wire_promos p join public.wire_senders s on s.id = p.sender_id
  where p.id = p_promo and p.business_id is null and p.state = 'unclaimed' and p.audience = 'open'
    and s.status <> 'blocked' and s.business_id is null and (select auth.uid()) is not null;
$$;
revoke all on function public.wire_promo_sender(uuid) from public, anon, authenticated;
grant execute on function public.wire_promo_sender(uuid) to authenticated;
