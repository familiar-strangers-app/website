-- Join links carry their door (review fixes, ticket 45; review report NP 5, the lost doors), 20 Dec 2026.
--
-- Ticket 44 (every_door_kept) keeps every door the browser saw as a row of public.signup_doors. This adds:
--   1. A business page is a door of its own: kind 'business', the handle as the link gave it in src_business. It is
--      resolved through private.business_handles (every handle a business has held): found, it is proven and credits
--      the business (credited_business), no person; not found, it is kept as claimed with no credit. The browser sends
--      it as {"b": "<handle>"} in the list; signups' own columns and its single credit don't change.
--   2. A second sign-up from an email already on the list is still refused by the form's insert (the unique email),
--      but the join form then calls public.signup_repeat_doors(email, doors). Its doors are kept as rows of
--      signup_doors against the first sign-up, marked repeat_of = that sign-up. Each call is one attempt: its rows
--      share an attempt id in signup_id (no sign-up row has that id), so signup_doors' unique (signup_id, position) and
--      its 1 to 20 positions hold unchanged. Same table rather than a table of its own: one resolver writes one record,
--      and the record's grants, row level security, kept trigger and former-member rules already cover it.
--      A repeat never changes came_via, brought_by, brought_in_by or any door already kept, and never connects anyone.
--      The function answers the same (nothing) whether or not the email is on the list.
--   3. A new member is connected to who brought them in: when the profile is made, each proven card or share door of
--      the first sign-up, in order, gives an accepted connection to the card's owner, the row a scan makes through
--      connect_by_card (source 'scan', via_share for a share, the introduction for a pass-on share). Tim, 20 Dec: "same
--      as a scan". connect_by_card itself is not changed. A failure here never stops the profile being made.
--
-- Nothing anyone calls changes its arguments or the shape of its answer. Safe to run twice.

-- ---------- 1. the record: a business door, and repeats ----------
alter table public.signup_doors add column if not exists src_business text
  constraint signup_doors_src_business_short check (length(src_business) <= 60);
alter table public.signup_doors add column if not exists repeat_of uuid;   -- the first sign-up (no foreign key: the record outlives it)
comment on column public.signup_doors.src_business is 'A business page door: the business handle as the link gave it.';
comment on column public.signup_doors.repeat_of is 'Set on doors sent by a second sign-up from an email already on the list: the first sign-up. signup_id is then that attempt''s own id, which no sign-up row has.';
create index if not exists signup_doors_repeat_of_idx on public.signup_doors (repeat_of, created_at) where repeat_of is not null;

-- the kinds, now with 'business' (the column's inline check, replaced so the file can run twice)
do $kinds$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.signup_doors'::regclass and conname = 'signup_doors_kind_check'
                 and pg_get_constraintdef(oid) like '%business%') then
    alter table public.signup_doors drop constraint if exists signup_doors_kind_check;
    alter table public.signup_doors add constraint signup_doors_kind_check
      check (kind in ('card', 'share', 'event', 'event_invite', 'invite_link', 'news_wire', 'list', 'board', 'business'));
  end if;
end $kinds$;

-- ---------- 2. reading one door: the business handle ----------
-- As ticket 44's, plus 'b': a business handle as the link gave it (a leading @ dropped), letters, digits, _ . - only,
-- at most 60. Any other shape makes the entry malformed.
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
  if coalesce(jsonb_typeof(e -> 'b'), 'null') <> 'null' then
    v := regexp_replace(trim(e ->> 'b'), '^@', '');
    if jsonb_typeof(e -> 'b') <> 'string' or v !~ '^[A-Za-z0-9_.-]{1,60}$' then return null; end if;
    r := r || jsonb_build_object('b', v);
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

-- ---------- 3. the one resolver: one door, resolved and written ----------
-- Ticket 44's signup_door_add, with the business door, and two more things to write: repeat_of (a repeat's first
-- sign-up) and member_id (a repeat whose member already has a profile). The five-argument form below calls this one,
-- so there is one copy of the rules. Never credits the sign-up's own person (profiles_joined's rule).
create or replace function private.signup_door_add(p_signup uuid, p_email text, p_position int, d jsonb, p_at timestamptz,
  p_repeat_of uuid, p_member uuid)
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
  -- a business page: the business that holds the handle, or held it once (as public_business finds it); no person
  if kind is null and d ? 'b' then
    biz := coalesce((select x.id from public.businesses x where lower(x.handle) = lower(d ->> 'b') limit 1),
                    (select k.business_id from private.business_handles k where k.handle_lower = lower(d ->> 'b')));
    if biz is not null then who := null; kind := 'business'; proof := 'proven'; end if;
  end if;
  -- nothing found: the door as it was named, kept with no credit
  if kind is null then
    kind := case when d ? 'g' then 'event_invite' when d ? 'k' then 'card' when d ? 'e' then 'event'
                 when d ? 'i' then 'invite_link' when d ? 'ws' then 'news_wire' when d ? 'b' then 'business' else 'news_wire' end;
    who := null; biz := null; proof := 'claimed';
  end if;
  if who is not null and exists (select 1 from auth.users au where au.id = who and lower(au.email) = lower(p_email)) then
    who := null;
  end if;
  insert into public.signup_doors (signup_id, position, kind, src_card_code, src_tag, src_event, src_invite, invite_code,
    src_wire_sender, src_wire_promo, src_business, card_id, share_id, event_id, guest_invite_id, list_id, wire_sender_id, wire_promo_id,
    credited_profile, credited_business, proof, claimed_at, repeat_of, member_id)
  values (p_signup, p_position, kind, (d ->> 'k')::uuid, d ->> 't', (d ->> 'e')::uuid, (d ->> 'g')::uuid, d ->> 'i',
    (d ->> 'ws')::uuid, (d ->> 'wp')::uuid, d ->> 'b', card, share, ev, gi, lst, ws, wp, who, biz, proof, p_at, p_repeat_of, p_member)
  on conflict (signup_id, position) do nothing;
end $$;

-- ticket 44's form, as the sign-up's own trigger calls it: the same rules, nothing more
create or replace function private.signup_door_add(p_signup uuid, p_email text, p_position int, d jsonb, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.signup_door_add(p_signup, p_email, p_position, d, p_at, null::uuid, null::uuid);
end $$;

-- ---------- 4. a second sign-up: its doors, kept against the first ----------
-- Called by the join form after its insert is refused for an email already on the list, with the browser's list.
-- Always answers nothing, the same whether the email is on the list or not, and never raises. Stores nothing when:
-- the email has no sign-up (or only a former member's scrambled one); the list holds no usable door; the join form's brake is full this minute (sign-ups and
-- repeat attempts together, counted as signups_brake counts); or the first sign-up already has 100 repeat doors (the
-- last call stores only what fits). At most 20 doors a call, malformed entries skipped, identical neighbours once.
create or replace function public.signup_repeat_doors(p_email text, p_doors jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  sid uuid; em text; mem uuid; attempt uuid := gen_random_uuid(); lim int; busy int; room int;
  x jsonb; d jsonb; prev jsonb; n int := 0;
begin
  begin
    if p_email is null or length(p_email) > 320 or jsonb_typeof(p_doors) is distinct from 'array' then return; end if;
    -- a former member's scrambled sign-up is nobody's (deletion_works): never found here, even by its scrambled address
    select s.id, s.email into sid, em from public.signups s
    where lower(s.email) = lower(trim(p_email)) and s.email not like 'former-%@former.invalid'
    order by s.created_at limit 1;
    if sid is null then return; end if;
    select s.per_minute into lim from private.join_form_settings s where s.id;
    lim := coalesce(lim, 20);
    busy := (select count(*) from public.signups s where s.created_at > clock_timestamp() - interval '1 minute')
          + (select count(distinct r.signup_id) from public.signup_doors r
             where r.repeat_of is not null and r.created_at > clock_timestamp() - interval '1 minute');
    if busy >= lim then return; end if;
    room := least(20, 100 - (select count(*) from public.signup_doors r where r.repeat_of = sid));
    if room <= 0 then return; end if;
    select p.id into mem from public.profiles p where p.joined_signup = sid order by p.joined_at limit 1;
    for x in select v from jsonb_array_elements(p_doors) v limit 100 loop
      d := private.signup_door_clean(x);
      if d is null or (d - 'at') = prev then continue; end if;
      prev := d - 'at'; n := n + 1;
      exit when n > room;
      perform private.signup_door_add(attempt, em, n, d - 'at', (d ->> 'at')::timestamptz, sid, mem);
    end loop;
  exception when others then
    raise warning 'signup_repeat_doors: %', sqlerrm;
  end;
end $$;

-- ---------- 4b. the member's id, filled once when their profile is made: repeats too ----------
-- Ticket 44's step, now also on the repeat doors kept against that sign-up (made while it was waiting). Never stops
-- the profile being made.
create or replace function private.signup_doors_member() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.joined_signup is not null then
    begin
      update public.signup_doors set member_id = new.id
      where (signup_id = new.joined_signup or repeat_of = new.joined_signup) and member_id is null;
    exception when others then
      raise warning 'signup_doors_member: %', sqlerrm;
    end;
  end if;
  return null;
end $$;
revoke all on function private.signup_doors_member() from public, anon, authenticated;

-- ---------- 5. a new member, connected to who brought them in ----------
-- When the profile is made: each proven card or share door of the sign-up profiles_joined picked (its first attempt,
-- never a repeat), in order, connects the new member to the card's owner with the row a scan makes (connect_by_card:
-- requester the new member, accepted, source 'scan', face for a work card, via_share for a share, the introduction for
-- a pass-on share). Skipped: a card resolve_card no longer gives, an owner who is former or going, the office account,
-- the member's own card, and a pair already connected (left exactly as it is). Each door is tried on its own and any
-- error is caught, so this never stops the profile being made; an introduction that can't be made (a former sharer)
-- leaves its connection made. No message is made or sent.
create or replace function private.signup_doors_connect() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r record; c public.cards; sh public.card_shares; face uuid; cid uuid;
begin
  if new.joined_signup is null then return null; end if;
  for r in select d.position, d.src_card_code, d.share_id from public.signup_doors d
           where d.signup_id = new.joined_signup and d.repeat_of is null and d.proof = 'proven' and d.kind in ('card', 'share')
           order by d.position loop
    begin
      c := private.resolve_card(r.src_card_code, null);
      continue when c.id is null or c.profile_id = new.id;
      continue when exists (select 1 from public.profiles p where p.id = c.profile_id
                              and (p.deleted_at is not null or p.deleting_at is not null or coalesce(p.backoffice, false)));
      continue when coalesce(new.backoffice, false);
      continue when exists (select 1 from public.connections x where least(x.requester, x.addressee) = least(new.id, c.profile_id)
                              and greatest(x.requester, x.addressee) = greatest(new.id, c.profile_id));
      sh := null;
      if r.share_id is not null then
        select s.* into sh from public.card_shares s join public.cards sc on sc.id = s.card_id
        where s.id = r.share_id and sc.profile_id = c.profile_id;
      end if;
      face := case when c.kind = 'work' then c.work_email_id end;
      insert into public.connections (requester, addressee, status, source, accepted_at, event_id, face_id, face_owner, via_share)
      values (new.id, c.profile_id, 'accepted', 'scan', now(), null, face, case when face is not null then c.profile_id end, sh.id)
      on conflict do nothing
      returning id into cid;
      if cid is not null and sh.id is not null and sh.method like 'pass_%' and sh.sharer_id not in (new.id, c.profile_id) then
        begin
          insert into public.introductions (introducer, person_a, person_b)
          select sh.sharer_id, c.profile_id, new.id
          where not exists (select 1 from public.introductions i where i.introducer = sh.sharer_id
                              and ((i.person_a = c.profile_id and i.person_b = new.id) or (i.person_a = new.id and i.person_b = c.profile_id)));
        exception when others then
          raise warning 'signup_doors_connect: introduction for door % not made: %', r.position, sqlerrm;
        end;
      end if;
    exception when others then
      raise warning 'signup_doors_connect: door % not connected: %', r.position, sqlerrm;
    end;
  end loop;
  return null;
exception when others then
  raise warning 'signup_doors_connect: %', sqlerrm;
  return null;
end $$;
create or replace trigger signup_doors_connect after insert on public.profiles
  for each row execute function private.signup_doors_connect();

-- ---------- 6. who can call what ----------
revoke all on function private.signup_door_clean(jsonb), private.signup_door_add(uuid, text, int, jsonb, timestamptz),
  private.signup_door_add(uuid, text, int, jsonb, timestamptz, uuid, uuid), private.signup_doors_connect()
  from public, anon, authenticated;
revoke all on function public.signup_repeat_doors(text, jsonb) from public, anon, authenticated;
grant execute on function public.signup_repeat_doors(text, jsonb) to anon;
