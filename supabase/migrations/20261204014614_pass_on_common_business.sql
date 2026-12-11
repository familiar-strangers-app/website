-- Round 2, step 2: show a contact's card (pass-on), connections in common, and the public business page.

-- A contact's personal card, for showing to someone else. Only if you're connected, they allow it, and their account isn't hidden.
create or replace function public.pass_on_card(p_other uuid)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('card_id', c.id, 'code', c.code, 'handle', p.handle)
  from public.cards c join public.profiles p on p.id = c.profile_id
  where c.profile_id = p_other and c.kind = 'personal' and c.removed_at is null
    and p.pass_on and p.deleting_at is null and p_other <> (select auth.uid())
    and exists (select 1 from public.connections x where x.status = 'accepted'
                and ((x.requester = (select auth.uid()) and x.addressee = p_other) or (x.addressee = (select auth.uid()) and x.requester = p_other)))
$$;
revoke all on function public.pass_on_card(uuid) from public, anon;
grant execute on function public.pass_on_card(uuid) to authenticated;

-- People you and a contact are both connected to. Only for your own contacts; hidden accounts left out.
create or replace function public.common_connections(p_other uuid, p_lim int default 5)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare me uuid := (select auth.uid());
begin
  if me is null or p_other = me or not exists (select 1 from public.connections x where x.status = 'accepted'
       and ((x.requester = me and x.addressee = p_other) or (x.addressee = me and x.requester = p_other))) then
    return jsonb_build_object('count', 0, 'people', '[]'::jsonb);
  end if;
  return (
    with mine as (
      select case when requester = me then addressee else requester end as id from public.connections
      where status = 'accepted' and (requester = me or addressee = me)),
    theirs as (
      select case when requester = p_other then addressee else requester end as id from public.connections
      where status = 'accepted' and (requester = p_other or addressee = p_other)),
    both_ as (
      select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.roles, p.city
      from mine join theirs using (id) join public.profiles p on p.id = mine.id
      where p.id not in (me, p_other) and p.deleting_at is null)
    select jsonb_build_object('count', (select count(*) from both_),
      'people', coalesce((select jsonb_agg(to_jsonb(b) order by b.first_name, b.last_name, b.id)
                          from (select * from both_ order by first_name, last_name, id limit greatest(1, least(coalesce(p_lim, 5), 500))) b), '[]'::jsonb)));
end $$;
revoke all on function public.common_connections(uuid, int) from public, anon;
grant execute on function public.common_connections(uuid, int) to authenticated;

-- The public business page: open without signing in.
create or replace function public.public_business(p_handle text)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle, 'city', b.city,
    'logo_path', coalesce(b.logo_path, pb.logo_path), 'description', b.description, 'links', coalesce(b.links, '[]'::jsonb),
    'parent', case when pb.id is not null then jsonb_build_object('name', pb.name, 'handle', pb.handle) end,
    'followers', (select count(*) from public.business_follows f where f.business_id = b.id),
    'next_event', (select jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations, 'starts_at', e.starts_at,
                     'timezone', e.timezone, 'venue', e.venue, 'city', e.city)
                   from public.events e where e.business_id = b.id and e.visibility = 'public' and not coalesce(e.cancelled, false)
                     and coalesce(e.ends_at, e.starts_at + interval '3 hours') > now()
                   order by e.starts_at limit 1))
  from public.businesses b left join public.businesses pb on pb.id = b.parent_id
  where lower(b.handle) = lower(ltrim(p_handle, '@'))
  limit 1
$$;
revoke all on function public.public_business(text) from public;
grant execute on function public.public_business(text) to anon, authenticated;

-- Opening a card someone passed on shows who introduced you.
create or replace function public.open_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare c public.cards; viewer uuid := auth.uid(); sh uuid; t text := case when p_tag ~ '^[a-z0-9]{8,16}$' then p_tag end; via jsonb;
begin
  c := private.resolve_card(p_token, p_face);
  if c.id is null then return null; end if;
  if t is not null then
    select s.id, case when s.method like 'pass_%' then jsonb_build_object('first_name', p.first_name, 'last_name', p.last_name, 'handle', p.handle) end
      into sh, via
    from public.card_shares s join public.cards sc on sc.id = s.card_id left join public.profiles p on p.id = s.sharer_id and p.deleting_at is null
    where s.tag = t and sc.profile_id = c.profile_id;
  end if;
  if viewer is distinct from c.profile_id and not exists (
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
  return private.card_json(c) || case when via is not null then jsonb_build_object('via', via) else '{}'::jsonb end;
end $$;
grant execute on function public.open_card(text, uuid, uuid, text) to anon, authenticated;
