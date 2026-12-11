-- Groups, part two (roadmap step 2, 5 Dec 2026)
-- 1. Security: the default privileges for tables made by `postgres` gave anon and authenticated
--    TRUNCATE, REFERENCES, TRIGGER and MAINTAIN on every new table (24 tables had them). TRUNCATE skips
--    row-level security. PostgREST can't run it, but nothing should rely on that. Take them away and stop
--    new tables getting them.
-- 2. No invite emails yet (Tim, 5 Dec): nothing here sends any. Consent, "who you hear from" and the email job
--    come in the next migration.
-- 4. Every sign-up records how it came in and who brought it in; the profile keeps a copy (Tim, 5 Dec).
-- 3. The sender writes the message (decided 5 Dec). Each email starts "Hi <first name>," on its own, then the
--    sender's message (the app fills in "I'd like to invite you to:" to start with), then the event. One message
--    goes to everyone invited in the same send, so a group invite still reads as personal.

-- ---------- 1. grants ----------
do $g$
declare t record;
begin
  for t in select c.relname from pg_class c
           where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') loop
    execute format('revoke truncate, references, trigger, maintain on public.%I from anon, authenticated', t.relname);
  end loop;
end $g$;
alter default privileges for role postgres in schema public
  revoke truncate, references, trigger, maintain on tables from anon, authenticated;

-- ---------- 3. the sender's message ----------
alter table public.event_invites add column if not exists message text check (length(message) <= 1000);
grant select (message) on public.event_invites to authenticated;

drop function if exists public.invite_to_event(uuid, uuid, uuid[]);
create or replace function public.invite_to_event(p_event uuid, p_group uuid default null, p_ids uuid[] default null,
                                                  p_message text default null) returns int
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid(); eb uuid; gb uuid; n int;
begin
  if not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  select business_id into eb from public.events where id = p_event;
  if p_group is not null then
    if not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
    select business_id into gb from public.groups where id = p_group;
  else
    gb := eb;
  end if;
  insert into public.event_invites (event_id, profile_id, invited_by, business_id, group_id, message)
  select p_event, x.pid, uid, eb, p_group, nullif(left(trim(p_message), 1000), '')
  from (select gm.profile_id as pid from public.group_members gm where p_group is not null and gm.group_id = p_group
        union select y from unnest(coalesce(p_ids, '{}')) y where p_group is null) x
  where x.pid in (select profile_id from private.group_pool(gb))
    and not exists (select 1 from public.rsvps r where r.event_id = p_event and r.profile_id = x.pid)
  on conflict do nothing;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.invite_to_event(uuid, uuid, uuid[], text) from public, anon;
grant execute on function public.invite_to_event(uuid, uuid, uuid[], text) to authenticated;

create or replace function public.my_invites() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('event_id', i.event_id, 'created_at', i.created_at, 'seen', i.seen_at is not null,
      'message', i.message,
      'from_id', p.id, 'from_name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'from_handle', p.handle,
      'business_id', b.id, 'business_name', b.name, 'business_handle', b.handle,
      'title', e.title, 'translations', e.translations, 'starts_at', e.starts_at, 'timezone', e.timezone, 'city', e.city)
      order by e.starts_at), '[]'::jsonb)
  from public.event_invites i join public.events e on e.id = i.event_id
  left join public.profiles p on p.id = i.invited_by left join public.businesses b on b.id = i.business_id
  where i.profile_id = auth.uid() and not coalesce(e.cancelled, false) and coalesce(e.ends_at, e.starts_at) > now()
    and not exists (select 1 from public.rsvps r where r.event_id = i.event_id and r.profile_id = i.profile_id);
$$;

-- ---------- 4. where each new member came from (Tim, 5 Dec) ----------
-- The point of the app is tracking how relationships start, so every sign-up records how it came in and who
-- brought it in, and the profile keeps a copy. Feeds the spam watch (20 a week per card link) and the network
-- lockout (roadmap step 5). Members never write these: the sign-up form sends only the raw card code, share tag
-- and event it arrived from, and the database works out the rest.
alter table public.signups
  add column if not exists src_card_code uuid,
  add column if not exists src_tag text check (src_tag ~ '^[a-z0-9]{8,16}$'),
  add column if not exists src_event uuid,
  add column if not exists came_via text check (came_via in ('share', 'card', 'event', 'invite_link', 'website')),
  add column if not exists card_id uuid references public.cards(id) on delete set null,
  add column if not exists share_id uuid references public.card_shares(id) on delete set null,
  add column if not exists event_id uuid references public.events(id) on delete set null,
  add column if not exists brought_by uuid references public.profiles(id) on delete set null;
create index if not exists signups_card_idx on public.signups(card_id);
create index if not exists signups_share_idx on public.signups(share_id);
create index if not exists signups_event_idx on public.signups(event_id);
create index if not exists signups_brought_by_idx on public.signups(brought_by);
create index if not exists signups_card_week_idx on public.signups(card_id, created_at);
grant insert (src_card_code, src_tag, src_event) on public.signups to anon;

create or replace function private.signups_source() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare c record; s record; e record; inviter uuid;
begin
  new.card_id := null; new.share_id := null; new.event_id := null; new.brought_by := null; new.came_via := 'website';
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
  return new;
end $$;
drop trigger if exists signups_source on public.signups;
create trigger signups_source before insert on public.signups for each row execute function private.signups_source();

alter table public.profiles
  add column if not exists joined_via text,
  add column if not exists joined_signup uuid references public.signups(id) on delete set null,
  add column if not exists joined_card uuid references public.cards(id) on delete set null,
  add column if not exists joined_share uuid references public.card_shares(id) on delete set null,
  add column if not exists joined_event uuid references public.events(id) on delete set null,
  add column if not exists brought_in_by uuid references public.profiles(id) on delete set null,
  add column if not exists joined_at timestamptz;
create index if not exists profiles_joined_signup_idx on public.profiles(joined_signup);
create index if not exists profiles_joined_card_idx on public.profiles(joined_card);
create index if not exists profiles_joined_share_idx on public.profiles(joined_share);
create index if not exists profiles_joined_event_idx on public.profiles(joined_event);
create index if not exists profiles_brought_in_by_idx on public.profiles(brought_in_by);
-- no grants to anon or authenticated: only admin functions read these

create or replace function private.profiles_joined() returns trigger
language plpgsql security definer set search_path to 'public' as $$
declare s record;
begin
  select si.* into s from public.signups si join auth.users u on lower(u.email) = lower(si.email)
  where u.id = new.id order by si.created_at desc limit 1;
  new.joined_at := now();
  new.joined_signup := s.id; new.joined_via := coalesce(s.came_via, 'website');
  new.joined_card := s.card_id; new.joined_share := s.share_id; new.joined_event := s.event_id;
  new.brought_in_by := case when s.brought_by is distinct from new.id then s.brought_by end;
  return new;
end $$;
drop trigger if exists profiles_joined on public.profiles;
create trigger profiles_joined before insert on public.profiles for each row execute function private.profiles_joined();

revoke all on function private.signups_source(), private.profiles_joined() from public, anon, authenticated;
