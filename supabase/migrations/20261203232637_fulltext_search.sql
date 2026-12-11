-- Proper search (December 2026).
-- Before: every search read every row and lower-cased it on the spot, so it slowed down as the app grew.
-- Now:
--   * private.search_text keeps a ready-made, normalized copy of everything searchable, updated by
--     triggers whenever a profile, business, event, conversation, non-member, note or log entry changes.
--     It lives in the private schema, so the app can't read it and nothing extra is sent to phones.
--   * A trigram index on it finds any part of a word: works for Japanese (no spaces between words),
--     ignores accents, case and full-width letters (jose finds José, ＤＪ finds DJ).
--   * search_all finds candidates through the index, sorts them cheaply, then checks every word
--     one result at a time, stopping at 25 per group.
--   * A typo still finds people and businesses, as "close matches".
-- Privacy rules are unchanged: opted-out members only show up for people connected to them or who met them.

create extension if not exists pg_trgm with schema extensions;
create extension if not exists unaccent with schema extensions;

create or replace function private.search_norm(variadic parts text[])
returns text language sql immutable parallel safe set search_path = ''
as $$ select lower(extensions.unaccent('extensions.unaccent'::regdictionary, normalize(array_to_string(parts, ' '), NFKC))) $$;
revoke all on function private.search_norm(text[]) from public;

create table if not exists private.search_text (
  kind text not null check (kind in ('profile', 'business', 'event', 'conversation', 'offline', 'note', 'log')),
  key uuid not null,
  owner uuid not null default '00000000-0000-0000-0000-000000000000',  -- the owner for private kinds
  txt text not null,
  primary key (kind, key, owner)
);
create index if not exists search_text_trgm on private.search_text using gin (txt extensions.gin_trgm_ops);
create index if not exists search_text_owner on private.search_text (owner, kind);
revoke all on private.search_text from public, anon, authenticated;

create or replace function private.search_text_sync()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare k text; kk uuid; o uuid := '00000000-0000-0000-0000-000000000000'; t text;
begin
  k := case TG_TABLE_NAME when 'profiles' then 'profile' when 'businesses' then 'business' when 'events' then 'event'
         when 'conversations' then 'conversation' when 'offline_contacts' then 'offline' when 'contact_notes' then 'note'
         when 'my_log_events' then 'log' end;
  if TG_OP = 'DELETE' then
    if k = 'note' then delete from private.search_text where kind = k and key = OLD.contact and owner = OLD.owner;
    else delete from private.search_text where kind = k and key = OLD.id; end if;
    return null;
  end if;
  if k = 'profile' then kk := NEW.id; t := private.search_norm(NEW.first_name, NEW.last_name, NEW.aka, NEW.handle, NEW.company, NEW.roles, NEW.city);
  elsif k = 'business' then kk := NEW.id; t := private.search_norm(NEW.name, NEW.handle, NEW.city, NEW.description);
  elsif k = 'event' then kk := NEW.id; t := private.search_norm(NEW.title, NEW.description, NEW.venue, NEW.address, NEW.city);
  elsif k = 'conversation' then kk := NEW.id; o := NEW.owner; t := private.search_norm(NEW.body);
  elsif k = 'offline' then kk := NEW.id; o := NEW.owner; t := private.search_norm(NEW.name, NEW.company, NEW.roles, NEW.email, NEW.notes);
  elsif k = 'note' then kk := NEW.contact; o := NEW.owner; t := private.search_norm(NEW.how_met, NEW.note);
  elsif k = 'log' then kk := NEW.id; o := NEW.owner; t := private.search_norm(NEW.name, NEW.place, NEW.notes);
  end if;
  if TG_OP = 'UPDATE' and k = 'note' then
    if OLD.contact <> NEW.contact or OLD.owner <> NEW.owner then
      delete from private.search_text where kind = k and key = OLD.contact and owner = OLD.owner;
    end if;
  end if;
  insert into private.search_text (kind, key, owner, txt) values (k, kk, o, coalesce(t, ''))
  on conflict (kind, key, owner) do update set txt = excluded.txt;
  return null;
end $$;
revoke all on function private.search_text_sync() from public, anon, authenticated;

drop trigger if exists search_text_sync on public.profiles;
create trigger search_text_sync after insert or delete or update of first_name, last_name, aka, handle, company, roles, city on public.profiles
  for each row execute function private.search_text_sync();
drop trigger if exists search_text_sync on public.businesses;
create trigger search_text_sync after insert or delete or update of name, handle, city, description on public.businesses
  for each row execute function private.search_text_sync();
drop trigger if exists search_text_sync on public.events;
create trigger search_text_sync after insert or delete or update of title, description, venue, address, city on public.events
  for each row execute function private.search_text_sync();
drop trigger if exists search_text_sync on public.conversations;
create trigger search_text_sync after insert or delete or update of body on public.conversations
  for each row execute function private.search_text_sync();
drop trigger if exists search_text_sync on public.offline_contacts;
create trigger search_text_sync after insert or delete or update of name, company, roles, email, notes on public.offline_contacts
  for each row execute function private.search_text_sync();
drop trigger if exists search_text_sync on public.contact_notes;
create trigger search_text_sync after insert or delete or update on public.contact_notes
  for each row execute function private.search_text_sync();
drop trigger if exists search_text_sync on public.my_log_events;
create trigger search_text_sync after insert or delete or update of name, place, notes on public.my_log_events
  for each row execute function private.search_text_sync();

-- fill it from what's already there
insert into private.search_text (kind, key, txt) select 'profile', id, coalesce(private.search_norm(first_name, last_name, aka, handle, company, roles, city), '') from public.profiles on conflict do nothing;
insert into private.search_text (kind, key, txt) select 'business', id, coalesce(private.search_norm(name, handle, city, description), '') from public.businesses on conflict do nothing;
insert into private.search_text (kind, key, txt) select 'event', id, coalesce(private.search_norm(title, description, venue, address, city), '') from public.events on conflict do nothing;
insert into private.search_text (kind, key, owner, txt) select 'conversation', id, owner, coalesce(private.search_norm(body), '') from public.conversations on conflict do nothing;
insert into private.search_text (kind, key, owner, txt) select 'offline', id, owner, coalesce(private.search_norm(name, company, roles, email, notes), '') from public.offline_contacts on conflict do nothing;
insert into private.search_text (kind, key, owner, txt) select 'note', contact, owner, coalesce(private.search_norm(how_met, note), '') from public.contact_notes on conflict do nothing;
insert into private.search_text (kind, key, owner, txt) select 'log', id, owner, coalesce(private.search_norm(name, place, notes), '') from public.my_log_events on conflict do nothing;

-- The full text a result is matched on, put together only for results that might match.
create or replace function private.member_hay(uid uuid, pid uuid)
returns text language sql stable set search_path = '' as $$
  select concat_ws(' ',
    (select s.txt from private.search_text s where s.kind = 'profile' and s.key = pid),
    (select s.txt from private.search_text s where s.kind = 'note' and s.key = pid and s.owner = uid),
    (select string_agg(s.txt, ' ') from public.conversation_links l join private.search_text s on s.kind = 'conversation' and s.key = l.conversation_id and s.owner = uid
      where l.owner = uid and l.kind = 'member' and l.target = pid),
    (select private.search_norm(variadic array_agg(coalesce(e.title, g.name))) from public.met_at m left join public.events e on e.id = m.event_id
      left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid where m.owner = uid and m.member_id = pid),
    (select private.search_norm(variadic array_agg(b.name || ' ' || coalesce(bm.title, ''))) from public.business_members bm join public.businesses b on b.id = bm.business_id where bm.profile_id = pid),
    (select private.search_norm(variadic array_agg(coalesce(b.name, '') || ' ' || coalesce(w.title, ''))) from public.work_emails w left join public.businesses b on b.id = w.business_id where w.profile_id = pid)) $$;
create or replace function private.offline_hay(uid uuid, oid uuid)
returns text language sql stable set search_path = '' as $$
  select concat_ws(' ',
    (select s.txt from private.search_text s where s.kind = 'offline' and s.key = oid and s.owner = uid),
    (select string_agg(s.txt, ' ') from public.conversation_links l join private.search_text s on s.kind = 'conversation' and s.key = l.conversation_id and s.owner = uid
      where l.owner = uid and l.kind = 'offline' and l.target = oid),
    (select private.search_norm(variadic array_agg(coalesce(e.title, g.name))) from public.met_at m left join public.events e on e.id = m.event_id
      left join public.my_log_events g on g.id = m.log_event_id and g.owner = uid where m.owner = uid and m.offline_id = oid)) $$;
create or replace function private.conversation_hay(uid uuid, cid uuid)
returns text language sql stable set search_path = '' as $$
  select concat_ws(' ',
    (select s.txt from private.search_text s where s.kind = 'conversation' and s.key = cid and s.owner = uid),
    (select private.search_norm(e.title, g.name) from public.conversations c left join public.events e on e.id = c.event_id
      left join public.my_log_events g on g.id = c.log_event_id where c.id = cid and c.owner = uid),
    (select private.search_norm(variadic array_agg(concat_ws(' ', p.first_name, p.last_name, p.company))) from public.conversation_links l join public.profiles p on p.id = l.target where l.conversation_id = cid and l.kind = 'member'),
    (select private.search_norm(variadic array_agg(concat_ws(' ', o.name, o.company))) from public.conversation_links l join public.offline_contacts o on o.id = l.target and o.owner = uid where l.conversation_id = cid and l.kind = 'offline')) $$;
revoke all on function private.member_hay(uuid, uuid), private.offline_hay(uuid, uuid), private.conversation_hay(uuid, uuid) from public, anon, authenticated;

create or replace function public.search_all(q text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  uid uuid := auth.uid();
  qn text := private.search_norm(coalesce(q, ''));
  words text[];
  lw text;     -- the longest word: used to find people whose public details hold every word
  w1 text;     -- results whose title starts with the first word come first
  res jsonb;
begin
  if uid is null or not exists (select 1 from profiles where id = uid) then return '[]'::jsonb; end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(qn), '\s+') w where w <> '' limit 6);
  if coalesce(array_length(words, 1), 0) = 0 then return '[]'::jsonb; end if;
  lw := (select w from unnest(words) w order by length(w) desc limit 1);
  w1 := ltrim(words[1], '%');

  -- 1. Through the index, find everything that matches at least one word.
  -- 2. Sort those cheaply, then check every word against the full text one by one, stopping at 25.
  with
  wd as (select unnest(words) as w),
  hit as (
    select distinct x.kind, x.key from wd cross join lateral (
      select s.kind, s.key from private.search_text s
      where s.txt like wd.w and (s.owner = uid or s.kind in ('profile', 'business', 'event'))) x
  ),
  mine as (
    select addressee as id from connections where requester = uid and status = 'accepted'
    union select requester from connections where addressee = uid and status = 'accepted'
    union select member_id from met_at where owner = uid and member_id is not null
    union select target from conversation_links where owner = uid and kind = 'member'
    union select contact from contact_notes where owner = uid
  ),
  bizhit as (select key as id from hit where kind = 'business'),
  evhit as (select key as id from hit where kind = 'event' union select e.id from events e where e.business_id in (select id from bizhit)),
  loghit as (select key as id from hit where kind = 'log'),
  convhit as (select key as id from hit where kind = 'conversation'),
  offhit as (select key as id from hit where kind = 'offline'),
  minehit as (
    select key as id from hit where kind = 'profile' and key in (select id from mine)
    union select key from hit where kind = 'note'
    union select l.target from conversation_links l where l.owner = uid and l.kind = 'member' and l.conversation_id in (select id from convhit)
    union select m.member_id from met_at m where m.owner = uid and m.member_id is not null
      and (m.event_id in (select id from evhit) or m.log_event_id in (select id from loghit))
  ),
  pcand as (
    select s.key as id from private.search_text s where s.kind = 'profile' and s.txt like lw
    union select id from minehit
    union select w.profile_id from work_emails w where w.business_id in (select id from bizhit)
    union select bm.profile_id from business_members bm where bm.business_id in (select id from bizhit)
  ),
  ocand as (
    select id from offhit
    union select l.target from conversation_links l where l.owner = uid and l.kind = 'offline' and l.conversation_id in (select id from convhit)
    union select m.offline_id from met_at m where m.owner = uid and m.offline_id is not null
      and (m.event_id in (select id from evhit) or m.log_event_id in (select id from loghit))
  ),
  ccand as (
    select id from convhit
    union select c.id from conversations c where c.owner = uid and (c.event_id in (select id from evhit) or c.log_event_id in (select id from loghit))
    union select l.conversation_id from conversation_links l where l.owner = uid
      and ((l.kind = 'member' and l.target in (select id from minehit)) or (l.kind = 'offline' and l.target in (select id from offhit)))
  ),
  bcand as (
    select id from bizhit
    union select b.id from businesses b where b.parent_id in (select id from bizhit)
  ),
  -- people, sorted (offset 0 keeps the sort ahead of the word check)
  psorted as (
    select * from (
      select 'member' as kind, p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title,
        (select max(c.happened_on) from conversation_links l join conversations c on c.id = l.conversation_id
          where l.owner = uid and l.kind = 'member' and l.target = p.id and c.owner = uid) as last_talk,
        exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected
      from pcand join profiles p on p.id = pcand.id
      where p.id <> uid and (p.searchable or p.id in (select id from mine))
      union all
      select 'offline', o.id, o.name,
        (select max(c.happened_on) from conversation_links l join conversations c on c.id = l.conversation_id
          where l.owner = uid and l.kind = 'offline' and l.target = o.id and c.owner = uid),
        false
      from ocand join offline_contacts o on o.id = ocand.id where o.owner = uid) s
    order by lower(title) like w1 desc, last_talk desc nulls last, connected desc, title
    offset 0
  ),
  pfound as (
    select * from psorted
    where (case when kind = 'member' then private.member_hay(uid, id) else private.offline_hay(uid, id) end) like all (words)
    limit 25
  ),
  csorted as (select c.id, c.happened_on from ccand join conversations c on c.id = ccand.id where c.owner = uid order by c.happened_on desc offset 0),
  cfound as (select * from csorted where private.conversation_hay(uid, id) like all (words) limit 25),
  esorted as (
    select * from (
      select 'event' as kind, e.id, e.title, e.starts_at as at
      from evhit join events e on e.id = evhit.id where not coalesce(e.cancelled, false)
      union all
      select 'log', g.id, g.name, g.happened_on::timestamptz
      from loghit join my_log_events g on g.id = loghit.id where g.owner = uid) s
    order by lower(title) like w1 desc, at desc offset 0
  ),
  efound as (
    select * from esorted x
    where (case when x.kind = 'event' then
             (select concat_ws(' ', s.txt, private.search_norm(b.name)) from events e join private.search_text s on s.kind = 'event' and s.key = e.id
                left join businesses b on b.id = e.business_id where e.id = x.id)
           else (select s.txt from private.search_text s where s.kind = 'log' and s.key = x.id and s.owner = uid) end) like all (words)
    limit 25
  ),
  bsorted as (select b.id, b.name from bcand join businesses b on b.id = bcand.id order by lower(b.name) like w1 desc, b.name offset 0),
  bfound as (
    select * from bsorted x
    where (select concat_ws(' ', s.txt, private.search_norm(pb.name)) from businesses b join private.search_text s on s.kind = 'business' and s.key = b.id
             left join businesses pb on pb.id = b.parent_id where b.id = x.id) like all (words)
    limit 25
  )
  select jsonb_build_object(
    'people', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', f.kind, 'id', f.id, 'title', f.title, 'last_talk', f.last_talk, 'connected', f.connected,
        'handle', p.handle, 'avatar_path', p.avatar_path,
        'sub', case when f.kind = 'member' then concat_ws(' · ', case when p.aka is not null then 'aka ' || p.aka end, p.company, p.roles, p.city)
                    else concat_ws(' · ', o.company, o.roles) end,
        'met', (select coalesce(e.title, g.name) from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id and g.owner = uid
                where m.owner = uid and (m.member_id = f.id or m.offline_id = f.id)
                order by coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at) desc limit 1))
        order by f.ord)
      from (select pfound.*, row_number() over () as ord from pfound) f
      left join profiles p on f.kind = 'member' and p.id = f.id
      left join offline_contacts o on f.kind = 'offline' and o.id = f.id), '[]'),
    'conversations', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'body', c.body, 'happened_on', c.happened_on,
        'links', (select jsonb_agg(jsonb_build_object('kind', l.kind, 'id', l.target)) from conversation_links l where l.conversation_id = c.id))
        order by c.happened_on desc)
      from cfound join conversations c on c.id = cfound.id), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('kind', f.kind, 'id', f.id, 'title', f.title, 'at', f.at,
        'sub', case when f.kind = 'event' then (select concat_ws(' · ', b.name, e.venue, e.city) from events e left join businesses b on b.id = e.business_id where e.id = f.id)
                    else (select g.place from my_log_events g where g.id = f.id) end) order by f.ord)
      from (select efound.*, row_number() over () as ord from efound) f), '[]'),
    'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle, 'city', b.city, 'logo_path', b.logo_path) order by f.ord)
      from (select bfound.*, row_number() over () as ord from bfound) f join businesses b on b.id = f.id), '[]')
  ) into res;

  -- Nothing for people or businesses: offer close matches (typos), same privacy rules.
  if res->'people' = '[]'::jsonb and res->'businesses' = '[]'::jsonb and length(qn) >= 3 then
    res := res || jsonb_build_object('close', jsonb_build_object(
      'people', coalesce((select jsonb_agg(to_jsonb(x) - 'score') from (
        select 'member' as kind, p.id, p.handle, p.avatar_path,
          trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title,
          concat_ws(' · ', case when p.aka is not null then 'aka ' || p.aka end, p.company, p.roles, p.city) as sub,
          exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected,
          extensions.word_similarity(qn, s.txt) as score
        from private.search_text s join profiles p on p.id = s.key
        where s.kind = 'profile' and qn operator(extensions.<%) s.txt
          and p.id <> uid
          and (p.searchable
            or exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id)))
            or exists (select 1 from met_at m where m.owner = uid and m.member_id = p.id)
            or exists (select 1 from conversation_links l where l.owner = uid and l.kind = 'member' and l.target = p.id)
            or exists (select 1 from contact_notes n where n.owner = uid and n.contact = p.id))
        order by score desc limit 5) x), '[]'),
      'businesses', coalesce((select jsonb_agg(to_jsonb(x) - 'score') from (
        select b.id, b.name, b.handle, b.city, b.logo_path, extensions.word_similarity(qn, s.txt) as score
        from private.search_text s join businesses b on b.id = s.key
        where s.kind = 'business' and qn operator(extensions.<%) s.txt
        order by score desc limit 5) x), '[]')));
  end if;
  return res;
end $function$;

-- Finding a member by business name: same normalizing, through the index.
create or replace function public.find_member(q text)
 returns table(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, company text, roles text, city text, matched text)
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare uid uuid := auth.uid(); s text := lower(trim(coalesce(q, ''))); pat text;
begin
  if uid is null or not exists (select 1 from profiles where profiles.id = uid) or length(s) < 2 then return; end if;
  if s ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return query
      select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'email'::text
      from profiles p join auth.users u on u.id = p.id
      where p.id <> uid and (lower(u.email) = s or exists (select 1 from work_emails w where w.profile_id = p.id and lower(w.email) = s))
      limit 5;
    return;
  end if;
  pat := '%' || replace(replace(replace(private.search_norm(s), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
    select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'handle'::text
    from profiles p where p.id <> uid and lower(p.handle) = ltrim(s, '@')
    union all
    select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, coalesce(b.name, p.company), coalesce(w.title, p.roles), p.city, 'business'::text
    from (select b.id, b.name from private.search_text st join businesses b on b.id = st.key
          where st.kind = 'business' and st.txt like pat and private.search_norm(b.name) like pat) b
    join (select w.profile_id, w.business_id, w.title from work_emails w
          union select bm.profile_id, bm.business_id, bm.title from business_members bm) w on w.business_id = b.id
    join profiles p on p.id = w.profile_id
    where p.id <> uid and lower(p.handle) <> ltrim(s, '@')
      and (p.searchable or private.are_connected(uid, p.id))
    limit 30;
end $function$;
