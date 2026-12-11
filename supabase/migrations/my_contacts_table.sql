-- Step 7c PR 2: Contacts as a table (brief "Your network", section 2; plan App/7c build plan.md).
-- Tim, 7 Dec: following is for businesses only; members are contacts. Instead of following a member you
-- "Save to contacts" (no connection needed). In Contacts, "On the app" = members you've saved, or with a
-- connection request waiting either way. Existing person follows become saved contacts. person_follows stays:
-- the News wire still uses it for people who send promos, and old app versions still read it.
--
--   * saved_contacts: who saved whom, how (source) and when; removing keeps the row with removed_at, so the
--     record of how a relationship started and ended stays. Written only through contact_save / contact_unsave.
--   * member_prefs: column choices per member, kept on the server, read and written only through
--     my_table_prefs / set_table_prefs (not profile_private, whose rows connected contacts can read).
--   * my_contacts_table(): one call for the chips' counts, the total and one page of rows, with search, filters,
--     sort and paging done here. Every row comes from your own relationships only. Email follows each person's
--     own settings: connected members show their email; members you've saved show it only if they show it on
--     their card; your own non-member contacts show the email you saved.
--   my_contacts_page, my_following_page and my_network stay for app versions still open on the old files.

create table if not exists public.saved_contacts (
  owner uuid not null references public.profiles(id) on delete cascade,
  member uuid not null references public.profiles(id) on delete cascade,
  source text not null default 'member_page' check (source in ('member_page', 'search', 'card', 'event', 'contacts', 'follow')),
  event_id uuid references public.events(id) on delete set null,
  created_at timestamptz not null default now(),
  removed_at timestamptz,
  primary key (owner, member),
  check (owner <> member)
);
create index if not exists saved_contacts_member_idx on public.saved_contacts (member);
create index if not exists saved_contacts_event_idx on public.saved_contacts (event_id) where event_id is not null;
alter table public.saved_contacts enable row level security;
drop policy if exists "see own saved contacts" on public.saved_contacts;
create policy "see own saved contacts" on public.saved_contacts for select to authenticated using (owner = (select auth.uid()));
grant select (owner, member, source, event_id, created_at, removed_at) on public.saved_contacts to authenticated;

-- the office account is never saved, and never saves
create or replace function private.saved_contacts_refuse() returns trigger language plpgsql security definer set search_path to '' as $$
begin
  if private.is_backoffice(new.owner) or private.is_backoffice(new.member) then
    raise exception 'not with the Familiar Strangers office account' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.saved_contacts_refuse() from public, anon, authenticated;
drop trigger if exists saved_contacts_refuse on public.saved_contacts;
create trigger saved_contacts_refuse before insert on public.saved_contacts for each row execute function private.saved_contacts_refuse();

-- existing person follows become saved contacts (Tim, 7 Dec), keeping when they started
insert into public.saved_contacts (owner, member, source, created_at)
select f.follower, f.followed, 'follow', f.created_at
from public.person_follows f
join public.profiles pa on pa.id = f.follower and not pa.backoffice
join public.profiles pb on pb.id = f.followed and not pb.backoffice
where f.follower <> f.followed
on conflict do nothing;

create or replace function public.contact_save(p_member uuid, p_source text default 'member_page', p_event uuid default null)
returns boolean language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null or p_member is null or p_member = uid then return false; end if;
  if not exists (select 1 from profiles p where p.id = p_member and p.deleting_at is null and not p.backoffice) then return false; end if;
  insert into saved_contacts (owner, member, source, event_id)
  values (uid, p_member, case when p_source in ('member_page', 'search', 'card', 'event', 'contacts') then p_source else 'member_page' end,
          case when p_event is not null and exists (select 1 from events e where e.id = p_event) then p_event end)
  on conflict (owner, member) do update set removed_at = null where saved_contacts.removed_at is not null;
  return true;
end $$;

create or replace function public.contact_unsave(p_member uuid)
returns boolean language plpgsql security definer set search_path to 'public' as $$
begin
  update saved_contacts set removed_at = now() where owner = auth.uid() and member = p_member and removed_at is null;
  return found;
end $$;

-- column choices, kept per member: { "<table id>": { "hidden": [...], "order": [...], "widths": { key: px } } }.
-- Their own table, not profile_private: that one has table-wide grants and connected contacts can read its rows.
create table if not exists public.member_prefs (
  id uuid primary key references public.profiles(id) on delete cascade,
  table_prefs jsonb not null default '{}'::jsonb check (jsonb_typeof(table_prefs) = 'object' and octet_length(table_prefs::text) <= 8000),
  updated_at timestamptz not null default now()
);
alter table public.member_prefs enable row level security;
-- no policies and no grants: read and written only through my_table_prefs / set_table_prefs

create or replace function public.my_table_prefs(p_table text)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  select coalesce((select mp.table_prefs -> p_table from member_prefs mp where mp.id = auth.uid()), '{}'::jsonb);
$$;

create or replace function public.set_table_prefs(p_table text, p_prefs jsonb)
returns boolean language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null or p_table !~ '^[a-z_]{1,40}$' or jsonb_typeof(coalesce(p_prefs, 'null'::jsonb)) <> 'object' then return false; end if;
  if not exists (select 1 from profiles where id = uid) then return false; end if;
  insert into member_prefs (id, table_prefs) values (uid, jsonb_build_object(p_table, p_prefs))
  on conflict (id) do update set table_prefs = member_prefs.table_prefs || jsonb_build_object(p_table, p_prefs), updated_at = now();
  return true;
end $$;

-- Contacts as a table. p_kind: all | connected | on_app | not_on_app. p_filters: { city, group, event }.
-- p_sort: name | kind | role | business | city | added. Returns { counts, total, rows, facets }.
create or replace function public.my_contacts_table(p_kind text default 'all', p_q text default null, p_filters jsonb default '{}'::jsonb,
  p_sort text default 'name', p_dir text default 'asc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  uid uuid := auth.uid();
  words text[];
  n int := least(greatest(coalesce(p_limit, 50), 1), 500);
  o int := greatest(coalesce(p_offset, 0), 0);
  f_city text := nullif(trim(p_filters ->> 'city'), '');
  f_group uuid := case when (p_filters ->> 'group') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'group')::uuid end;
  f_event uuid := case when (p_filters ->> 'event') ~* '^[0-9a-f-]{36}$' then (p_filters ->> 'event')::uuid end;
  srt text := case when p_sort in ('name', 'kind', 'role', 'business', 'city', 'added') then p_sort else 'name' end;
  asc_ boolean := lower(coalesce(p_dir, 'asc')) <> 'desc';
  res jsonb;
begin
  if uid is null or not exists (select 1 from profiles where id = uid) then
    return jsonb_build_object('counts', jsonb_build_object('all', 0, 'connected', 0, 'on_app', 0, 'not_on_app', 0), 'total', 0, 'rows', '[]'::jsonb, 'facets', '{}'::jsonb);
  end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(private.search_norm(coalesce(p_q, ''))), '\s+') w where w <> '' limit 6);
  with
  conn as (
    select case when c.requester = uid then c.addressee else c.requester end as pid, c.status, c.requester = uid as sent,
           coalesce(c.accepted_at, c.created_at) as since
    from connections c where uid in (c.requester, c.addressee) and c.status in ('accepted', 'pending')),
  members as (
    select x.pid, bool_or(x.connected) as connected, bool_or(x.pending) as pending, bool_or(x.sent) as sent, min(x.since) as since
    from (select pid, status = 'accepted' as connected, status = 'pending' as pending, status = 'pending' and sent as sent, since from conn
          union all
          select s.member, false, false, false, s.created_at from saved_contacts s where s.owner = uid and s.removed_at is null) x
    group by x.pid),
  people as (
    select case when m.connected then 'connected' else 'on_app' end as kind, p.id,
      trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name,
      p.handle, p.first_name, p.last_name, p.aka, p.roles, p.city, p.avatar_path,
      coalesce(wb.name, p.company) as business, wb.handle as business_handle,
      case when m.connected then u.email when coalesce((pp.card_shows ->> 'email')::boolean, false) then u.email end as email,
      not m.connected and not coalesce((pp.card_shows ->> 'email')::boolean, false) as email_hidden,
      case when m.connected then coalesce(nullif(pp.channels ->> 'whatsapp', ''), nullif(pp.channels ->> 'signal', '')) end as phone,
      case when m.connected then cn.how_met end as how_met,
      m.since as added,
      case when m.connected then null when m.pending and m.sent then 'sent' when m.pending then 'received' end as request
    from members m
    join profiles p on p.id = m.pid and p.deleting_at is null and not p.backoffice
    join auth.users u on u.id = p.id
    left join profile_private pp on pp.id = p.id
    left join contact_notes cn on cn.owner = uid and cn.contact = p.id
    left join lateral (
      select b.name, b.handle from work_emails w join businesses b on b.id = w.business_id
      where w.profile_id = p.id order by w.position, w.created_at limit 1) wb on true
    union all
    select 'not_on_app', o.id, o.name, null, null, null, null, o.roles, null, null,
      o.company, null, o.email, false, null, null, o.created_at, null
    from offline_contacts o where o.owner = uid),
  searched as (
    select * from people x
    where coalesce(array_length(words, 1), 0) = 0
       or (case when x.kind <> 'not_on_app' then
             concat_ws(' ', (select s.txt from private.search_text s where s.kind = 'profile' and s.key = x.id),
                            (select s.txt from private.search_text s where s.kind = 'note' and s.key = x.id and s.owner = uid))
           else (select s.txt from private.search_text s where s.kind = 'offline' and s.key = x.id and s.owner = uid) end) like all (words)),
  filtered as (
    select * from searched x
    where (f_city is null or lower(x.city) = lower(f_city))
      and (f_group is null or exists (select 1 from group_members gm join groups g on g.id = gm.group_id
                                      where gm.group_id = f_group and g.owner = uid and gm.profile_id = x.id))
      and (f_event is null or exists (select 1 from met_at m where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id)
                                      and (m.event_id = f_event or m.log_event_id = f_event)))),
  shown as (
    select * from filtered x where p_kind not in ('connected', 'on_app', 'not_on_app') or x.kind = p_kind),
  ranked as (
    select x.*, row_number() over (order by
      case when asc_ then case srt when 'kind' then case x.kind when 'connected' then '1' when 'on_app' then '2' else '3' end
        when 'role' then lower(x.roles) when 'business' then lower(x.business) when 'city' then lower(x.city) end end asc nulls last,
      case when not asc_ then case srt when 'kind' then case x.kind when 'connected' then '1' when 'on_app' then '2' else '3' end
        when 'role' then lower(x.roles) when 'business' then lower(x.business) when 'city' then lower(x.city) end end desc nulls last,
      case when srt = 'added' and asc_ then x.added end asc,
      case when srt = 'added' and not asc_ then x.added end desc,
      case when srt = 'name' and not asc_ then x.name end collate "und-x-icu" desc,
      x.name collate "und-x-icu", x.id) as rn
    from shown x),
  page as (select * from ranked where rn > o and rn <= o + n)
  select jsonb_build_object(
    'counts', jsonb_build_object(
      'all', (select count(*) from filtered),
      'connected', (select count(*) from filtered where kind = 'connected'),
      'on_app', (select count(*) from filtered where kind = 'on_app'),
      'not_on_app', (select count(*) from filtered where kind = 'not_on_app')),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', x.kind, 'id', x.id, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'aka', x.aka, 'roles', x.roles, 'city', x.city, 'avatar_path', x.avatar_path,
        'business', x.business, 'business_handle', x.business_handle,
        'email', x.email, 'email_hidden', x.email_hidden, 'phone', x.phone, 'how_met', x.how_met, 'added', x.added, 'request', x.request,
        'groups', (select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
                   from group_members gm join groups g on g.id = gm.group_id
                   where gm.profile_id = x.id and g.owner = uid and g.business_id is null),
        'met', (select jsonb_agg(jsonb_build_object('kind', case when m.event_id is not null then 'event' else 'log' end,
                  'id', coalesce(m.event_id, m.log_event_id), 'title', coalesce(e.title, l.name), 'translations', e.translations,
                  'on', coalesce(e.starts_at::date, l.happened_on))
                  order by coalesce(e.starts_at, l.happened_on::timestamptz, m.created_at))
                from met_at m left join events e on e.id = m.event_id left join my_log_events l on l.id = m.log_event_id and l.owner = uid
                where m.owner = uid and (m.member_id = x.id or m.offline_id = x.id) and coalesce(e.id, l.id) is not null))
      order by x.rn) from page x), '[]'::jsonb),
    'facets', jsonb_build_object(
      'cities', coalesce((select jsonb_agg(c order by lower(c)) from (select distinct city as c from searched where city is not null and city <> '') z), '[]'::jsonb),
      'groups', coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'name', g.name) order by g.name)
                          from groups g where g.owner = uid and g.business_id is null), '[]'::jsonb))
  ) into res;
  return res;
end $$;

revoke all on function public.contact_save(uuid, text, uuid) from public, anon;
revoke all on function public.contact_unsave(uuid) from public, anon;
revoke all on function public.my_table_prefs(text) from public, anon;
revoke all on function public.set_table_prefs(text, jsonb) from public, anon;
revoke all on function public.my_contacts_table(text, text, jsonb, text, text, int, int) from public, anon;
grant execute on function public.contact_save(uuid, text, uuid) to authenticated;
grant execute on function public.contact_unsave(uuid) to authenticated;
grant execute on function public.my_table_prefs(text) to authenticated;
grant execute on function public.set_table_prefs(text, jsonb) to authenticated;
grant execute on function public.my_contacts_table(text, text, jsonb, text, text, int, int) to authenticated;
