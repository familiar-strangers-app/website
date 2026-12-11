-- Per-card codes, share tags and card link opens (December 2026).
--
-- Cards: every member has a personal card, plus one card per work email. Each card has its own code.
-- Old links keep working: until a card gets a new code, it still accepts the member's old shared code
-- (profiles.card_token, plus ?f=<work email id> for a work card). A link to a removed work card falls
-- back to the personal card. Only making a new code for a card stops that card's old links.
--
-- Share tags: every link and QR the share tools make carries a random tag (?t=). A tag is never needed
-- to find a card, only the code is, so a tag can't break a link. Each share is recorded, and so is each
-- card link open (signed in or not). An open with no tag counts for the most recent share of that card.

-- "Contacts can pass my card on": off until the member turns it on (Tim, 4 Dec)
alter table public.profiles add column if not exists pass_on boolean not null default false;
grant select (pass_on), insert (pass_on), update (pass_on) on public.profiles to authenticated;

create table if not exists public.cards (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  work_email_id uuid references public.work_emails(id) on delete set null,
  kind text not null check (kind in ('personal', 'work')),
  code uuid not null unique default gen_random_uuid(),
  legacy_ok boolean not null default true,      -- still accepts the old shared code
  removed_at timestamptz,                       -- a work card whose work email was removed
  code_changed_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists cards_one_personal on public.cards (profile_id) where kind = 'personal';
create unique index if not exists cards_work_email on public.cards (work_email_id) where work_email_id is not null;
create index if not exists cards_profile_id_idx on public.cards (profile_id);
alter table public.cards enable row level security;
drop policy if exists "members read own cards" on public.cards;
create policy "members read own cards" on public.cards for select to authenticated using (profile_id = (select auth.uid()));
grant select (id, profile_id, work_email_id, kind, code, legacy_ok, removed_at, code_changed_at, created_at) on public.cards to authenticated;

-- Cards follow profiles and work emails
create or replace function private.cards_for_profile() returns trigger language plpgsql security definer set search_path = '' as $$
begin insert into public.cards (profile_id, kind) values (NEW.id, 'personal') on conflict do nothing; return null; end $$;
create or replace function private.cards_for_work_email() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if TG_OP = 'INSERT' then
    insert into public.cards (profile_id, work_email_id, kind) values (NEW.profile_id, NEW.id, 'work') on conflict do nothing;
    return null;
  end if;
  update public.cards set removed_at = now() where work_email_id = OLD.id;   -- before delete: mark it, the link falls back to personal
  return OLD;
end $$;
revoke all on function private.cards_for_profile(), private.cards_for_work_email() from public, anon, authenticated;
drop trigger if exists cards_for_profile on public.profiles;
create trigger cards_for_profile after insert on public.profiles for each row execute function private.cards_for_profile();
drop trigger if exists cards_for_work_email on public.work_emails;
create trigger cards_for_work_email after insert on public.work_emails for each row execute function private.cards_for_work_email();
drop trigger if exists cards_for_work_email_gone on public.work_emails;
create trigger cards_for_work_email_gone before delete on public.work_emails for each row execute function private.cards_for_work_email();

insert into public.cards (profile_id, kind) select id, 'personal' from public.profiles on conflict do nothing;
insert into public.cards (profile_id, work_email_id, kind) select profile_id, id, 'work' from public.work_emails on conflict do nothing;

-- Shares and opens
create table if not exists public.card_shares (
  id uuid primary key default gen_random_uuid(),
  tag text not null unique check (tag ~ '^[a-z0-9]{8,16}$'),
  card_id uuid not null references public.cards(id) on delete cascade,
  sharer_id uuid not null references public.profiles(id) on delete cascade,
  method text not null check (method in ('copy', 'send', 'show', 'save_qr', 'print', 'pass_show', 'pass_copy', 'pass_send')),
  created_at timestamptz not null default now()
);
create index if not exists card_shares_card_idx on public.card_shares (card_id, created_at desc);
create index if not exists card_shares_sharer_idx on public.card_shares (sharer_id);
alter table public.card_shares enable row level security;
drop policy if exists "members read own shares" on public.card_shares;
create policy "members read own shares" on public.card_shares for select to authenticated using (sharer_id = (select auth.uid()));
grant select (id, tag, card_id, sharer_id, method, created_at) on public.card_shares to authenticated;

create table if not exists public.card_opens (
  id bigint generated always as identity primary key,
  card_id uuid not null references public.cards(id) on delete cascade,
  tag text,
  share_id uuid references public.card_shares(id) on delete set null,
  viewer_id uuid references public.profiles(id) on delete set null,
  opened_at timestamptz not null default now()
);
create index if not exists card_opens_card_idx on public.card_opens (card_id, opened_at desc);
create index if not exists card_opens_share_idx on public.card_opens (share_id);
create index if not exists card_opens_viewer_idx on public.card_opens (viewer_id);
alter table public.card_opens enable row level security;   -- no policies: read only through functions

alter table public.connections add column if not exists via_share uuid references public.card_shares(id) on delete set null;
create index if not exists connections_via_share_idx on public.connections (via_share);
grant select (via_share) on public.connections to authenticated;

-- Which card a link means. Code first; then the old shared code (+ work email id) if that card still accepts it.
create or replace function private.resolve_card(p_token uuid, p_face uuid)
returns public.cards language plpgsql stable security definer set search_path = ''
as $$
declare c public.cards; pid uuid;
begin
  if p_token is null then return null; end if;
  select * into c from public.cards where code = p_token;
  if found then
    if c.kind = 'work' and (c.removed_at is not null or c.work_email_id is null) then
      select * into c from public.cards where profile_id = c.profile_id and kind = 'personal';
    end if;
  else
    select id into pid from public.profiles where card_token = p_token;
    if pid is null then return null; end if;
    if p_face is not null then
      select * into c from public.cards where profile_id = pid and kind = 'work' and work_email_id = p_face and removed_at is null;
      if found and not c.legacy_ok then return null; end if;      -- that work card has a new code: its old link stops
    end if;
    if c.id is null then
      select * into c from public.cards where profile_id = pid and kind = 'personal' and legacy_ok;
      if not found then return null; end if;
    end if;
  end if;
  if c.id is null then return null; end if;
  return c;
end $$;
revoke all on function private.resolve_card(uuid, uuid) from public, anon, authenticated;

-- What a card link shows (same shape as before)
create or replace function private.card_json(c public.cards)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare r record; f record; shows jsonb;
begin
  if c.id is null then return null; end if;
  select p.*, u.email as login_email, pp.channels, pp.card_shows into r
  from public.profiles p left join public.profile_private pp on pp.id = p.id join auth.users u on u.id = p.id
  where p.id = c.profile_id;
  if not found then return null; end if;
  shows := coalesce(r.card_shows, '{}'::jsonb);
  select w.id, w.email, w.title, b.name, b.handle, b.description, coalesce(b.logo_path, pb.logo_path) as logo_path into f
  from public.work_emails w left join public.businesses b on b.id = w.business_id left join public.businesses pb on pb.id = b.parent_id
  where c.kind = 'work' and w.id = c.work_email_id;
  return jsonb_build_object(
    'handle', r.handle, 'aka', r.aka, 'first_name', r.first_name, 'last_name', r.last_name, 'city', r.city,
    'roles', case when f.id is not null then coalesce(f.title, r.roles) else r.roles end,
    'company', case when f.id is not null then f.name else r.company end,
    'linkedin', r.linkedin,
    'avatar_path', case when r.card_photo then r.avatar_path end,
    'email', case when f.id is null and coalesce((shows->>'email')::boolean, false) then r.login_email end,
    'work_email', case when f.id is not null and coalesce((shows->>'work_email')::boolean, false) then f.email end,
    'channels', case when coalesce((shows->>'channels')::boolean, true) then coalesce(r.channels, '{}'::jsonb) else '{}'::jsonb end,
    'face', case when f.id is not null then jsonb_build_object('id', f.id, 'name', f.name, 'handle', f.handle, 'logo_path', f.logo_path, 'description', left(f.description, 280)) end);
end $$;
revoke all on function private.card_json(public.cards) from public, anon, authenticated;

-- The old call, still used by pages loaded before this update. Same answers, new rules.
create or replace function public.public_card(p_handle text, p_token uuid, p_face uuid default null)
returns jsonb language sql stable security definer set search_path = ''
as $$ select private.card_json(private.resolve_card(p_token, p_face)) $$;
grant execute on function public.public_card(text, uuid, uuid) to anon, authenticated;

-- Opening a card link: shows the card and records the open (not your own, and not twice in 30 seconds).
create or replace function public.open_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare c public.cards; viewer uuid := auth.uid(); sh uuid; t text := case when p_tag ~ '^[a-z0-9]{8,16}$' then p_tag end;
begin
  c := private.resolve_card(p_token, p_face);
  if c.id is null then return null; end if;
  if viewer is distinct from c.profile_id and not exists (
      select 1 from public.card_opens o where o.card_id = c.id and o.viewer_id is not distinct from viewer
        and o.tag is not distinct from t and o.opened_at > now() - interval '30 seconds') then
    if t is not null then
      select s.id into sh from public.card_shares s join public.cards sc on sc.id = s.card_id where s.tag = t and sc.profile_id = c.profile_id;
    end if;
    if sh is null then   -- no tag, or one we don't know: the most recent share of this card, else of this member's cards
      select s.id into sh from public.card_shares s where s.card_id = c.id and s.created_at <= now() order by s.created_at desc limit 1;
      if sh is null then
        select s.id into sh from public.card_shares s join public.cards sc on sc.id = s.card_id
        where sc.profile_id = c.profile_id and s.created_at <= now() order by s.created_at desc limit 1;
      end if;
    end if;
    insert into public.card_opens (card_id, tag, share_id, viewer_id) values (c.id, t, sh, viewer);
  end if;
  return private.card_json(c);
end $$;
grant execute on function public.open_card(text, uuid, uuid, text) to anon, authenticated;

-- Scanning or opening a card and connecting. Same as before, plus the share tag, so we know which share led here.
drop function if exists public.connect_by_card(text, uuid, uuid);
create or replace function public.connect_by_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns uuid language plpgsql security definer set search_path to 'public'
as $function$
declare me uuid := auth.uid(); c public.cards; target uuid; cid uuid; ev uuid; face uuid; sh public.card_shares;
begin
  if me is null then raise exception 'not signed in'; end if;
  c := private.resolve_card(p_token, p_face);
  if c.id is null then raise exception 'card not found'; end if;
  target := c.profile_id;
  if target = me then raise exception 'own card'; end if;
  face := case when c.kind = 'work' then c.work_email_id end;
  if p_tag ~ '^[a-z0-9]{8,16}$' then
    select s.* into sh from public.card_shares s join public.cards sc on sc.id = s.card_id where s.tag = p_tag and sc.profile_id = target;
  end if;
  select e.id into ev from public.events e
    join public.rsvps a on a.event_id = e.id and a.profile_id = me and a.status <> 'not_going'
    join public.rsvps b on b.event_id = e.id and b.profile_id = target and b.status <> 'not_going'
    where now() between e.starts_at - interval '2 hours' and coalesce(e.ends_at, e.starts_at + interval '6 hours') + interval '3 hours'
    order by e.starts_at desc limit 1;
  insert into public.connections (requester, addressee, status, source, accepted_at, event_id, face_id, face_owner, via_share)
    values (me, target, 'accepted', 'scan', now(), ev, face, case when face is not null then target end, sh.id)
  on conflict (least(requester, addressee), greatest(requester, addressee))
    do update set status = 'accepted', accepted_at = coalesce(public.connections.accepted_at, now()),
                  event_id = coalesce(public.connections.event_id, excluded.event_id),
                  face_id = coalesce(excluded.face_id, public.connections.face_id),
                  face_owner = coalesce(excluded.face_owner, public.connections.face_owner),
                  via_share = coalesce(public.connections.via_share, excluded.via_share)
  returning id into cid;
  if ev is not null then
    insert into public.met_at (owner, member_id, event_id, source) values (me, target, ev, 'scan'), (target, me, ev, 'scan')
    on conflict do nothing;
  end if;
  -- a card a contact passed on: they introduced you
  if sh.id is not null and sh.method like 'pass_%' and sh.sharer_id not in (me, target) then
    insert into public.introductions (introducer, person_a, person_b)
    select sh.sharer_id, target, me
    where not exists (select 1 from public.introductions i where i.introducer = sh.sharer_id
                        and ((i.person_a = target and i.person_b = me) or (i.person_a = me and i.person_b = target)));
  end if;
  return cid;
end; $function$;
revoke all on function public.connect_by_card(text, uuid, uuid, text) from public, anon;
grant execute on function public.connect_by_card(text, uuid, uuid, text) to authenticated;

-- Your cards, for the app to build links and QR codes
create or replace function public.my_cards()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'kind', c.kind, 'code', c.code, 'work_email_id', c.work_email_id,
           'title', w.title, 'business', b.name, 'business_handle', b.handle, 'code_changed_at', c.code_changed_at)
         order by c.kind = 'work', w.position, w.created_at), '[]'::jsonb)
  from public.cards c left join public.work_emails w on w.id = c.work_email_id left join public.businesses b on b.id = w.business_id
  where c.profile_id = (select auth.uid()) and c.removed_at is null
$$;
revoke all on function public.my_cards() from public, anon;
grant execute on function public.my_cards() to authenticated;

-- Make new codes for some of your cards. Their old links, QR codes and printouts stop; the others keep working.
create or replace function public.new_card_codes(p_cards uuid[])
returns jsonb language plpgsql security definer set search_path = ''
as $$
begin
  update public.cards set code = gen_random_uuid(), legacy_ok = false, code_changed_at = now()
  where profile_id = (select auth.uid()) and id = any (coalesce(p_cards, '{}')) and removed_at is null;
  return public.my_cards();
end $$;
revoke all on function public.new_card_codes(uuid[]) from public, anon;
grant execute on function public.new_card_codes(uuid[]) to authenticated;

-- The old button (pages loaded before this update): a new code for every card, as it always meant.
create or replace function public.new_card_token()
returns uuid language plpgsql security definer set search_path = 'public'
as $$
declare t uuid;
begin
  update public.cards set code = gen_random_uuid(), legacy_ok = false, code_changed_at = now() where profile_id = auth.uid();
  update public.profiles set card_token = gen_random_uuid() where id = auth.uid() returning card_token into t;
  return t;
end $$;

-- Record a share. Tags are made in the app; method says which button.
create or replace function public.record_share(p_card uuid, p_method text, p_tag text)
returns void language plpgsql security definer set search_path = ''
as $$
declare me uuid := auth.uid(); c public.cards;
begin
  if me is null then raise exception 'not signed in'; end if;
  select * into c from public.cards where id = p_card and removed_at is null;
  if c.id is null then raise exception 'card not found'; end if;
  if p_method like 'pass_%' then
    -- passing on a contact's card: you're connected, it's their personal card, and they allow it
    if c.kind <> 'personal' or not exists (select 1 from public.profiles p where p.id = c.profile_id and p.pass_on)
       or not exists (select 1 from public.connections x where x.status = 'accepted'
                        and ((x.requester = me and x.addressee = c.profile_id) or (x.addressee = me and x.requester = c.profile_id))) then
      raise exception 'not allowed';
    end if;
  elsif c.profile_id <> me then
    raise exception 'not your card';
  end if;
  insert into public.card_shares (tag, card_id, sharer_id, method) values (p_tag, c.id, me, p_method);
end $$;
revoke all on function public.record_share(uuid, text, text) from public, anon;
grant execute on function public.record_share(uuid, text, text) to authenticated;

-- The database's own link check, now covering per-card codes, old links, renewed codes and removed work cards.
create or replace function public.link_health()
returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare problems text[] := '{}'; n int := 0; r record; c jsonb; last private.health_runs; big boolean;
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); ha text; ta uuid; fa uuid; cid uuid; ev uuid; k int; res jsonb;
  pc uuid; wc uuid; pcode uuid; wcode uuid; oldw uuid; tg text;
begin
  select * into last from private.health_runs where id = 1;
  if last.at is not null and last.at > now() - interval '60 seconds' then return last.result || jsonb_build_object('cached', true); end if;
  big := (select count(*) from profiles) > 300;
  -- every card's own link (or, with many members, 100 at random plus every card touched in the last 2 days)
  for r in select c.*, p.handle, p.card_token from cards c join profiles p on p.id = c.profile_id
           where c.removed_at is null and (not big or p.updated_at > now() - interval '2 days' or c.created_at > now() - interval '2 days'
                 or c.code_changed_at > now() - interval '2 days' or c.id in (select id from cards order by random() limit 100)) loop
    c := public_card(r.handle, r.code, null); n := n + 1;
    if c is null or (r.kind = 'personal' and c->'face' <> 'null'::jsonb) or (r.kind = 'work' and c->'face'->>'id' is distinct from r.work_email_id::text) then
      problems := problems || ('a ' || r.kind || ' card link fails'); end if;
    c := public_card('not-the-handle', r.code, null); n := n + 1;
    if c is null then problems := problems || 'a card link with an old handle fails'; end if;
    -- the old shared link for this card works exactly while the card still accepts it
    c := public_card(r.handle, r.card_token, case when r.kind = 'work' then r.work_email_id end); n := n + 1;
    if r.legacy_ok and (c is null or (r.kind = 'work' and c->'face'->>'id' is distinct from r.work_email_id::text)) then problems := problems || ('an old ' || r.kind || ' card link stopped working'); end if;
    if not r.legacy_ok and r.kind = 'work' and c is not null then problems := problems || 'an old work card link still works after a new code'; end if;
    if not r.legacy_ok and r.kind = 'personal' and c is not null and c->'face' = 'null'::jsonb then problems := problems || 'an old personal card link still works after a new code'; end if;
  end loop;
  n := n + 1; if public_card('x', gen_random_uuid(), null) is not null then problems := problems || 'a made-up card code was accepted'; end if;
  n := n + 5;
  if not has_function_privilege('anon', 'public.public_card(text,uuid,uuid)', 'EXECUTE') then problems := problems || 'strangers cannot open card links (old pages)'; end if;
  if not has_function_privilege('anon', 'public.open_card(text,uuid,uuid,text)', 'EXECUTE') then problems := problems || 'strangers cannot open card links'; end if;
  if not has_function_privilege('authenticated', 'public.connect_by_card(text,uuid,uuid,text)', 'EXECUTE') then problems := problems || 'members cannot connect by scan'; end if;
  if not has_function_privilege('authenticated', 'public.my_cards()', 'EXECUTE') then problems := problems || 'members cannot see their own card codes'; end if;
  if not (has_column_privilege('authenticated', 'public.rsvps', 'status', 'INSERT') and has_column_privilege('authenticated', 'public.rsvps', 'status', 'UPDATE')
          and has_column_privilege('authenticated', 'public.rsvps', 'visibility', 'UPDATE') and has_column_privilege('authenticated', 'public.rsvps', 'event_id', 'INSERT')
          and has_column_privilege('authenticated', 'public.rsvps', 'profile_id', 'INSERT')) then problems := problems || 'members cannot RSVP'; end if;
  n := n + 2;
  if not exists (select 1 from pg_policy where polrelid = 'public.rsvps'::regclass and polcmd in ('a', '*')) then problems := problems || 'no RSVP insert rule'; end if;
  if not exists (select 1 from pg_policy where polrelid = 'public.events'::regclass and polcmd in ('r', '*')) then problems := problems || 'no rule letting members open events'; end if;
  begin
    -- two throwaway members, rolled back at the end
    ha := 'zzhealth' || substr(replace(a::text, '-', ''), 1, 8);
    insert into auth.users (id, email, aud, role) values (a, ha || '@invalid.test', 'authenticated', 'authenticated'),
      (b, 'zzhealthb' || substr(replace(b::text, '-', ''), 1, 8) || '@invalid.test', 'authenticated', 'authenticated');
    insert into profiles (id, handle, first_name) values (a, ha, 'Health'), (b, 'zzhealthb' || substr(replace(b::text, '-', ''), 1, 8), 'Check');
    select card_token into ta from profiles where id = a;
    insert into work_emails (profile_id, email) values (a, ha || '@work.invalid') returning id into fa;
    select id, code into pc, pcode from cards where profile_id = a and kind = 'personal';
    select id, code into wc, wcode from cards where work_email_id = fa;
    n := n + 1; if pc is null or wc is null then problems := problems || 'a new member or work email got no card'; end if;
    -- a share, then an open: the open counts for that share
    perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
    tg := 'zz' || substr(md5(a::text), 1, 10);
    perform record_share(wc, 'copy', tg);
    perform set_config('request.jwt.claims', json_build_object('sub', b, 'role', 'authenticated')::text, true);
    c := open_card(ha, wcode, null, tg); n := n + 1;
    if c is null or not exists (select 1 from card_opens o join card_shares s on s.id = o.share_id where o.card_id = wc and s.tag = tg) then problems := problems || 'a card link open was not recorded with its share'; end if;
    cid := connect_by_card(ha, wcode, null, tg); n := n + 1;
    if not exists (select 1 from connections where id = cid and status = 'accepted' and face_id = fa and via_share is not null) then problems := problems || 'scanning a work card did not connect'; end if;
    cid := connect_by_card(ha, ta, fa); n := n + 1;
    if cid is null then problems := problems || 'scanning an old work card link failed'; end if;
    cid := connect_by_card(ha, pcode, null); n := n + 1;
    if cid is null then problems := problems || 'scanning a card twice failed'; end if;
    update profiles set handle = ha || 'new' where id = a;
    n := n + 1; if public_card(ha, pcode, null) is null or public_card(ha, ta, null) is null then problems := problems || 'changing your handle broke your card link'; end if;
    -- a new code for the work card only: its old links stop, the personal card keeps working
    perform set_config('request.jwt.claims', json_build_object('sub', a, 'role', 'authenticated')::text, true);
    perform new_card_codes(array[wc]);
    n := n + 4;
    if public_card(ha, wcode, null) is not null then problems := problems || 'an old work card code still works after a new one'; end if;
    if public_card(ha, ta, fa) is not null then problems := problems || 'an old shared work link still works after a new code'; end if;
    if public_card(ha, pcode, null) is null or public_card(ha, ta, null) is null then problems := problems || 'a new work code broke the personal card'; end if;
    select code into wcode from cards where id = wc;
    if (public_card(ha, wcode, null)->'face'->>'id') is distinct from fa::text then problems := problems || 'a new work card code does not work'; end if;
    -- removing the work email: its links fall back to the personal card
    delete from work_emails where id = fa;
    n := n + 2;
    c := public_card(ha, wcode, null);
    if c is null or c->'face' <> 'null'::jsonb then problems := problems || 'a link to a removed work card does not fall back to the personal card'; end if;
    c := public_card(ha, ta, fa);
    if c is null or c->'face' <> 'null'::jsonb then problems := problems || 'an old link to a removed work card does not fall back to the personal card'; end if;
    -- RSVPs
    insert into events (host_id, title, starts_at, timezone) values (a, 'Health check', now() + interval '1 day', 'UTC') returning id into ev;
    insert into rsvps (event_id, profile_id, status, visibility) values (ev, b, 'going', 'public');
    update rsvps set status = 'maybe' where event_id = ev and profile_id = b;
    update events set title = 'Health check edited', starts_at = now() + interval '2 days' where id = ev;
    select count(*) into k from rsvps where event_id = ev and profile_id = b and status = 'maybe'; n := n + 1;
    if k <> 1 then problems := problems || 'an RSVP was not kept'; end if;
    raise exception using errcode = 'P0099', message = 'rollback';
  exception
    when sqlstate 'P0099' then null;
    when others then problems := problems || ('connect/RSVP test broke: ' || sqlerrm);
  end;
  res := jsonb_build_object('ok', cardinality(problems) = 0, 'checks', n, 'problems', to_jsonb(problems), 'at', now(), 'sampled', big);
  insert into private.health_runs (id, at, result) values (1, now(), res) on conflict (id) do update set at = excluded.at, result = excluded.result;
  return res;
end $function$;
