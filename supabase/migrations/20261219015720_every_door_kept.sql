-- Every door is kept (review fixes, ticket 44; review report NP 5, the record), 19 Dec 2026.
--
-- Before this, a sign-up held one door: the browser kept only the latest card, share or event a visitor came through,
-- and private.signups_source worked out one credit from it (came_via, brought_by). A card link followed by an event
-- link credited only the event's host.
--
-- How it works now
--   * The browser (docs/track.js) keeps every door it sees as a list (localStorage fs_doors, at most 20, the earliest
--     never dropped) and the join form sends it with the sign-up as signups.src_doors. Nothing reaches the database
--     before the form is sent (Tim, 19 Dec). The form still sends the src_* columns as before (the latest door).
--   * signups is unchanged otherwise: signups_source, profiles_joined, came_via, brought_by and admin_signups_page
--     stay as they were, and the single credit stays the summary the Join requests list shows (Tim, 19 Dec).
--   * public.signup_doors: one row per door, written by the database (an AFTER INSERT trigger on signups) from
--     src_doors, or from the src_* columns when the form sent no list (the live main form, old cached pages). Each
--     door is resolved on its own by signups_source's rules: who is credited (a person, and a business where the
--     database knows one), the ids it found, the raw values as sent, and a proof mark:
--       proven       the database found the row the door names and took the credit from it (card code -> owner,
--                    share tag -> sharer, event -> host, guest invite token -> inviter). It proves the row exists,
--                    not that this person opened it.
--       claimed      the credit rests on the form's word (a personal invite handle credits whoever holds it now), or
--                    the named row wasn't found (kept with its raw values and no credit).
--       carried_over written by this migration from a sign-up made before it, from its single credit.
--     Nobody reads or writes it but the database: no grants, no rules. A trigger refuses every change and delete
--     except one: the member's id, filled once (null to a value) when the member's profile is made.
--   * The door record can never refuse a sign-up: its writer catches its own errors, and an oversized or malformed
--     list is trimmed or set aside before the row's check sees it.
--   * Its foreign keys are to profiles only (never deleted, a former member's row stays) with no delete action; the
--     other ids have no foreign key, so the record outlives what it points at.
--
-- Nothing anyone calls changes its arguments or the shape of its answer. Safe to run twice.

-- ---------- 1. the list the join form sends ----------
alter table public.signups add column if not exists src_doors jsonb
  constraint signups_src_doors_bounded check (src_doors is null or (jsonb_typeof(src_doors) = 'array'
    and jsonb_array_length(src_doors) between 1 and 20 and octet_length(src_doors::text) <= 16384));
grant insert (src_doors) on public.signups to anon;
comment on column public.signups.src_doors is 'Every door the browser saw before this sign-up, as it sent them (at most 20). The database reads it into signup_doors.';

-- Runs before the row's check: a list that's too long keeps its first 20 doors; anything else out of bounds is set
-- aside (the sign-up goes ahead, credited from its src_* columns as before).
create or replace function private.signups_doors_bound() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.src_doors is not null then
    if jsonb_typeof(new.src_doors) is distinct from 'array' or jsonb_array_length(new.src_doors) = 0 then
      new.src_doors := null;
    else
      if jsonb_array_length(new.src_doors) > 20 then
        new.src_doors := (select jsonb_agg(x.v order by x.i) from jsonb_array_elements(new.src_doors) with ordinality x(v, i) where x.i <= 20);
      end if;
      if octet_length(new.src_doors::text) > 16384 then new.src_doors := null; end if;
    end if;
  end if;
  return new;
end $$;
create or replace trigger signups_doors_bound before insert on public.signups
  for each row execute function private.signups_doors_bound();

-- ---------- 2. the record ----------
create table if not exists public.signup_doors (
  id uuid primary key default gen_random_uuid(),
  signup_id uuid not null,                                   -- the sign-up (no foreign key: the record outlives it)
  member_id uuid references public.profiles(id),             -- the member, once their profile is made (filled once)
  position int not null check (position between 1 and 20),  -- order in the browser's list, 1 = the earliest
  kind text not null check (kind in ('card', 'share', 'event', 'event_invite', 'invite_link', 'news_wire', 'list', 'board')),
  -- the door as the browser sent it
  src_card_code uuid,
  src_tag text,
  src_event uuid,
  src_invite uuid,                                           -- a guest invite's link token
  invite_code text check (length(invite_code) <= 60),        -- a personal invite's handle
  src_wire_sender uuid,
  src_wire_promo uuid,
  -- what the database found (no foreign keys)
  card_id uuid,
  share_id uuid,
  event_id uuid,
  guest_invite_id uuid,
  list_id uuid,
  wire_sender_id uuid,
  wire_promo_id uuid,
  -- who is credited
  credited_profile uuid references public.profiles(id),
  credited_business uuid,
  proof text not null check (proof in ('proven', 'claimed', 'carried_over')),
  claimed_at timestamptz,                                    -- the browser's time for the door, never trusted
  created_at timestamptz not null default now(),             -- the database's clock
  constraint signup_doors_place unique (signup_id, position)
);
create index if not exists signup_doors_member_idx on public.signup_doors (member_id) where member_id is not null;
create index if not exists signup_doors_credited_profile_idx on public.signup_doors (credited_profile) where credited_profile is not null;
create index if not exists signup_doors_credited_business_idx on public.signup_doors (credited_business) where credited_business is not null;
create index if not exists signup_doors_card_idx on public.signup_doors (card_id) where card_id is not null;
create index if not exists signup_doors_share_idx on public.signup_doors (share_id) where share_id is not null;
create index if not exists signup_doors_event_idx on public.signup_doors (event_id) where event_id is not null;
create index if not exists signup_doors_guest_invite_idx on public.signup_doors (guest_invite_id) where guest_invite_id is not null;
create index if not exists signup_doors_list_idx on public.signup_doors (list_id) where list_id is not null;
create index if not exists signup_doors_wire_sender_idx on public.signup_doors (wire_sender_id) where wire_sender_id is not null;
create index if not exists signup_doors_wire_promo_idx on public.signup_doors (wire_promo_id) where wire_promo_id is not null;
alter table public.signup_doors enable row level security;
revoke all on public.signup_doors from public, anon, authenticated;
comment on table public.signup_doors is 'Every door a new person came through before signing up, one row each: written by the database at sign-up, never changed (but for the member''s id, filled once) or deleted.';

-- a former member's row stays, so the doors keep pointing at it
insert into private.former_member_rules (tbl, col, action, why) values
  ('public.signup_doors', 'member_id', 'keep', 'who brought whom in'),
  ('public.signup_doors', 'credited_profile', 'keep', 'who brought whom in')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- nobody changes or deletes one, but for the one fill of the member's id
create or replace function private.signup_doors_kept() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and old.member_id is null and new.member_id is not null
     and to_jsonb(new) - 'member_id' = to_jsonb(old) - 'member_id' then
    return new;
  end if;
  raise exception 'a door is never changed' using errcode = '42501';
end $$;
create or replace trigger signup_doors_kept before update or delete on public.signup_doors
  for each row execute function private.signup_doors_kept();

-- ---------- 3. reading one door ----------
-- One entry of the browser's list, checked: {k, t, e, g, i, ws, wp, at}, only the fields that were there. Gives the
-- door's fields cleaned, or null when the entry is malformed (a field of the wrong shape, a tag with no card, a promo
-- with no sender) or names no door. A time that doesn't read as one is left out; the door is kept.
create or replace function private.signup_door_clean(e jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare
  u text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  r jsonb := '{}'; f text; v text;
begin
  if jsonb_typeof(e) is distinct from 'object' then return null; end if;
  foreach f in array array['k', 'e', 'g', 'ws', 'wp'] loop
    if coalesce(jsonb_typeof(e -> f), 'null') <> 'null' then
      v := lower(e ->> f);
      if jsonb_typeof(e -> f) <> 'string' or v !~ u then return null; end if;
      r := r || jsonb_build_object(f, v);
    end if;
  end loop;
  if coalesce(jsonb_typeof(e -> 't'), 'null') <> 'null' then
    v := e ->> 't';
    if jsonb_typeof(e -> 't') <> 'string' or v !~ '^[a-z0-9]{8,16}$' or not r ? 'k' then return null; end if;
    r := r || jsonb_build_object('t', v);
  end if;
  if coalesce(jsonb_typeof(e -> 'i'), 'null') <> 'null' then
    v := nullif(regexp_replace(trim(e ->> 'i'), '^@', ''), '');
    if jsonb_typeof(e -> 'i') <> 'string' or v is null or length(v) > 60 then return null; end if;
    r := r || jsonb_build_object('i', v);
  end if;
  if r ? 'wp' and not r ? 'ws' then return null; end if;
  if r = '{}'::jsonb then return null; end if;
  if jsonb_typeof(e -> 'at') = 'string' and length(e ->> 'at') <= 40 then
    begin
      r := r || jsonb_build_object('at', (e ->> 'at')::timestamptz);
    exception when others then null;
    end;
  end if;
  return r;
end $$;

-- One door, resolved by signups_source's rules as if it were the only one, and written. Never credits the sign-up's
-- own person (profiles_joined's rule).
create or replace function private.signup_door_add(p_signup uuid, p_email text, p_position int, d jsonb, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare
  kind text; proof text := 'claimed'; who uuid; biz uuid;
  card uuid; share uuid; ev uuid; gi uuid; lst uuid; ws uuid; wp uuid;
  c record; s record; e record; g record;
begin
  if d ? 'k' then
    select x.id, x.profile_id, w.business_id into c
    from public.cards x left join public.work_emails w on w.id = x.work_email_id
    where x.code = (d ->> 'k')::uuid;
    if c.id is not null then
      card := c.id; who := c.profile_id; biz := c.business_id; kind := 'card'; proof := 'proven';
      if d ? 't' then
        select x.id, x.sharer_id into s from public.card_shares x where x.card_id = c.id and x.tag = d ->> 't' limit 1;
        if s.id is not null then share := s.id; who := coalesce(s.sharer_id, c.profile_id); kind := 'share'; end if;
      end if;
    end if;
  end if;
  if d ? 'e' then
    select x.id, x.host_id, x.business_id into e from public.events x where x.id = (d ->> 'e')::uuid;
    if e.id is not null then
      ev := e.id;
      if kind is null then who := e.host_id; biz := e.business_id; kind := 'event'; proof := 'proven'; end if;
    end if;
  end if;
  -- a personal invite to an event (someone not on the app) says the most
  if d ? 'g' then
    select x.id, x.event_id, x.invited_by, x.business_id, x.list_id into g from public.guest_invites x where x.link_token = (d ->> 'g')::uuid;
    if g.id is not null then
      gi := g.id; ev := g.event_id; lst := g.list_id; kind := 'event_invite'; proof := 'proven';
      biz := coalesce(g.business_id, case when g.invited_by is null then biz end);
      who := coalesce(g.invited_by, who);
    end if;
  end if;
  -- a personal invite handle: whoever holds it now, on the form's word
  if kind is null and d ? 'i' then
    select x.id into who from public.profiles x where lower(x.handle) = lower(d ->> 'i');
    if who is not null then kind := 'invite_link'; end if;
  end if;
  if d ? 'ws' then
    select x.id into ws from public.wire_senders x where x.id = (d ->> 'ws')::uuid;
    if ws is not null then
      if d ? 'wp' then select x.id into wp from public.wire_promos x where x.id = (d ->> 'wp')::uuid and x.sender_id = ws; end if;
      if kind is null then kind := 'news_wire'; proof := 'proven'; end if;
    end if;
  end if;
  -- nothing found: the door as it was named, kept with no credit
  if kind is null then
    kind := case when d ? 'g' then 'event_invite' when d ? 'k' then 'card' when d ? 'e' then 'event'
                 when d ? 'i' then 'invite_link' else 'news_wire' end;
    who := null; biz := null; proof := 'claimed';
  end if;
  if who is not null and exists (select 1 from auth.users au where au.id = who and lower(au.email) = lower(p_email)) then
    who := null;
  end if;
  insert into public.signup_doors (signup_id, position, kind, src_card_code, src_tag, src_event, src_invite, invite_code,
    src_wire_sender, src_wire_promo, card_id, share_id, event_id, guest_invite_id, list_id, wire_sender_id, wire_promo_id,
    credited_profile, credited_business, proof, claimed_at)
  values (p_signup, p_position, kind, (d ->> 'k')::uuid, d ->> 't', (d ->> 'e')::uuid, (d ->> 'g')::uuid, d ->> 'i',
    (d ->> 'ws')::uuid, (d ->> 'wp')::uuid, card, share, ev, gi, lst, ws, wp, who, biz, proof, p_at)
  on conflict (signup_id, position) do nothing;
end $$;

-- ---------- 4. written by the database at sign-up ----------
-- From the list when it holds a door (malformed entries skipped, identical neighbours once); otherwise one door from
-- the src_* columns (the main form, old cached pages). A sign-up with no door gets no rows. Any error here is caught:
-- the sign-up always goes ahead, and its src_doors stays on the row.
create or replace function private.signup_doors_write() returns trigger
language plpgsql security definer set search_path = '' as $$
declare x jsonb; d jsonb; prev jsonb; n int := 0;
begin
  begin
    if jsonb_typeof(new.src_doors) = 'array' then
      for x in select v from jsonb_array_elements(new.src_doors) v loop
        d := private.signup_door_clean(x);
        if d is null or (d - 'at') = prev then continue; end if;
        prev := d - 'at'; n := n + 1;
        exit when n > 20;
        perform private.signup_door_add(new.id, new.email, n, d - 'at', (d ->> 'at')::timestamptz);
      end loop;
    end if;
    if n = 0 then
      d := jsonb_strip_nulls(jsonb_build_object('k', new.src_card_code,
        't', case when new.src_card_code is not null then new.src_tag end,
        'e', new.src_event, 'g', new.src_invite,
        'i', nullif(regexp_replace(trim(new.invite_code), '^@', ''), ''),
        'ws', new.src_wire_sender, 'wp', case when new.src_wire_sender is not null then new.src_wire_promo end));
      d := private.signup_door_clean(d);
      if d is not null then perform private.signup_door_add(new.id, new.email, 1, d, null); end if;
    end if;
  exception when others then
    raise warning 'signup_doors_write: %', sqlerrm;
  end;
  return null;
end $$;
create or replace trigger signup_doors_write after insert on public.signups
  for each row execute function private.signup_doors_write();

-- ---------- 5. the member's id, filled once when their profile is made ----------
-- From the sign-up profiles_joined picked (joined_signup). Never stops the profile being made.
create or replace function private.signup_doors_member() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.joined_signup is not null then
    begin
      update public.signup_doors set member_id = new.id where signup_id = new.joined_signup and member_id is null;
    exception when others then
      raise warning 'signup_doors_member: %', sqlerrm;
    end;
  end if;
  return null;
end $$;
create or replace trigger signup_doors_member after insert on public.profiles
  for each row execute function private.signup_doors_member();

-- ---------- 6. sign-ups from before: their single credit, carried over ----------
insert into public.signup_doors (signup_id, member_id, position, kind, src_card_code, src_tag, src_event, src_invite, invite_code,
  src_wire_sender, src_wire_promo, card_id, share_id, event_id, guest_invite_id, list_id, wire_sender_id, wire_promo_id,
  credited_profile, credited_business, proof, created_at)
select s.id, (select p.id from public.profiles p where p.joined_signup = s.id order by p.joined_at limit 1), 1, s.came_via,
  s.src_card_code, s.src_tag, s.src_event, s.src_invite, left(nullif(trim(s.invite_code), ''), 60), s.src_wire_sender, s.src_wire_promo,
  s.card_id, s.share_id, s.event_id, s.guest_invite_id, gv.list_id, s.wire_sender_id, s.wire_promo_id, s.brought_by,
  case s.came_via when 'event_invite' then gv.business_id when 'event' then ev.business_id
                  when 'card' then we.business_id when 'share' then we.business_id end,
  'carried_over', s.created_at
from public.signups s
left join public.guest_invites gv on gv.id = s.guest_invite_id
left join public.events ev on ev.id = s.event_id
left join public.cards k on k.id = s.card_id
left join public.work_emails we on we.id = k.work_email_id
where s.came_via is not null and s.came_via <> 'website'
  and not exists (select 1 from public.signup_doors d where d.signup_id = s.id)
on conflict (signup_id, position) do nothing;

-- ---------- 7. who can call what ----------
revoke all on function private.signups_doors_bound(), private.signup_doors_kept(), private.signup_door_clean(jsonb),
  private.signup_door_add(uuid, text, int, jsonb, timestamptz), private.signup_doors_write(), private.signup_doors_member()
  from public, anon, authenticated;
