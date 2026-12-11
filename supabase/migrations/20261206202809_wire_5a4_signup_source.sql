-- News wire W5a, part 4: a sign-up that came from the News wire records it (7 Dec 2026; design board, artboard 29).
-- The claim page's "Create your profile" link carries the sender and the promo (join.html?ws=<sender>&wp=<promo>).
-- As with card codes and events, the form sends only those raw ids and the database works out the rest:
-- came_via 'news_wire' when nothing closer (a card, a share, an event, an invite link) brought them in, and the
-- sender and promo are kept either way. The profile keeps a copy. Members never write these.
alter table public.signups
  add column if not exists src_wire_sender uuid,
  add column if not exists src_wire_promo uuid,
  add column if not exists wire_sender_id uuid references public.wire_senders(id) on delete set null,
  add column if not exists wire_promo_id uuid references public.wire_promos(id) on delete set null;
create index if not exists signups_wire_sender_idx on public.signups(wire_sender_id);
create index if not exists signups_wire_promo_idx on public.signups(wire_promo_id);
alter table public.signups drop constraint if exists signups_came_via_check;
alter table public.signups add constraint signups_came_via_check
  check (came_via in ('share', 'card', 'event', 'invite_link', 'news_wire', 'website'));
grant insert (src_wire_sender, src_wire_promo) on public.signups to anon;

alter table public.profiles
  add column if not exists joined_wire_sender uuid references public.wire_senders(id) on delete set null,
  add column if not exists joined_wire_promo uuid references public.wire_promos(id) on delete set null;
create index if not exists profiles_joined_wire_sender_idx on public.profiles(joined_wire_sender);
create index if not exists profiles_joined_wire_promo_idx on public.profiles(joined_wire_promo);
-- no grants to anon or authenticated: only admin functions read these

create or replace function private.signups_source() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare c record; s record; e record; inviter uuid; ws uuid; wp uuid;
begin
  new.card_id := null; new.share_id := null; new.event_id := null; new.brought_by := null; new.came_via := 'website';
  new.wire_sender_id := null; new.wire_promo_id := null;
  if new.src_card_code is not null then
    select id, profile_id into c from public.cards where code = new.src_card_code;
    if c.id is not null then
      new.card_id := c.id; new.brought_by := c.profile_id; new.came_via := 'card';
      if new.src_tag is not null then
        select id, sharer_id into s from public.card_shares where card_id = c.id and tag = new.src_tag limit 1;
        if s.id is not null then new.share_id := s.id; new.brought_by := coalesce(s.sharer_id, c.profile_id); new.came_via := 'share'; end if;
      end if;
    end if;
  end if;
  if new.src_event is not null then
    select id, host_id into e from public.events where id = new.src_event;
    if e.id is not null then
      new.event_id := e.id;
      if new.came_via = 'website' then new.brought_by := e.host_id; new.came_via := 'event'; end if;
    end if;
  end if;
  if new.came_via = 'website' and nullif(trim(new.invite_code), '') is not null then
    select id into inviter from public.profiles where lower(handle) = lower(regexp_replace(trim(new.invite_code), '^@', ''));
    if inviter is not null then new.brought_by := inviter; new.came_via := 'invite_link'; end if;
  end if;
  -- the News wire: a sender, and one of that sender's promos
  if new.src_wire_sender is not null then
    select id into ws from public.wire_senders where id = new.src_wire_sender;
    if ws is not null then
      new.wire_sender_id := ws;
      if new.src_wire_promo is not null then
        select id into wp from public.wire_promos where id = new.src_wire_promo and sender_id = ws;
        new.wire_promo_id := wp;
      end if;
      if new.came_via = 'website' then new.came_via := 'news_wire'; end if;
    end if;
  end if;
  return new;
end $$;

create or replace function private.profiles_joined() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare s record;
begin
  select si.* into s from public.signups si join auth.users u on lower(u.email) = lower(si.email)
  where u.id = new.id order by si.created_at desc limit 1;
  new.joined_at := now();
  new.joined_signup := s.id; new.joined_via := coalesce(s.came_via, 'website');
  new.joined_card := s.card_id; new.joined_share := s.share_id; new.joined_event := s.event_id;
  new.joined_wire_sender := s.wire_sender_id; new.joined_wire_promo := s.wire_promo_id;
  new.brought_in_by := case when s.brought_by is distinct from new.id then s.brought_by end;
  return new;
end $$;
revoke all on function private.signups_source(), private.profiles_joined() from public, anon, authenticated;

-- The claim page needs the promo's id to pass it on, so the preview now includes it (still only for a matching,
-- unexpired code).
create or replace function public.wire_claim_preview(p_sender uuid, p_token text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'name', coalesce(s.display_name, s.domain), 'domain', s.domain, 'address', s.address,
    'claimed', s.business_id is not null,
    'promos', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'title', p.title, 'published_at', p.published_at) order by p.published_at desc)
      from public.wire_promos p where p.sender_id = s.id and p.state = 'unclaimed' and p.audience = 'open'), '[]'::jsonb))
  from public.wire_senders s
  where s.id = p_sender and s.status <> 'blocked' and p_token is not null and length(p_token) = 64
    and s.claim_token_hash = private.wire_hash(p_token) and s.claim_token_expires_at > now();
$$;
