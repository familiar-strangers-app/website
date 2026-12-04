-- Round 2, step 4a: feedback. Members send it from Settings (and help articles, later); Tim reads, tags and replies by email.
-- A member only learns it was read once Tim marks it read. There's no chat in the app.
create table if not exists public.feedback (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid references public.profiles(id) on delete cascade,
  source text not null default 'app' check (source in ('app', 'email')),
  from_email text check (length(from_email) <= 320),        -- for support@ emails, later
  page text check (length(page) <= 60),
  locale text check (length(locale) <= 10),
  body text not null check (length(btrim(body)) between 1 and 4000),
  status text not null default 'open' check (status in ('open', 'planned', 'done')),
  read_at timestamptz,
  notice_seen_at timestamptz,
  replied_at timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists feedback_profile on public.feedback (profile_id, created_at desc);
create index if not exists feedback_status_created on public.feedback (status, created_at desc);
alter table public.feedback enable row level security;
revoke all on public.feedback from anon, authenticated;

create table if not exists public.feedback_tags (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 60),
  kind text not null default 'subject' check (kind in ('feature', 'subject')),
  created_at timestamptz not null default now()
);
create unique index if not exists feedback_tags_name on public.feedback_tags (lower(name));
alter table public.feedback_tags enable row level security;
revoke all on public.feedback_tags from anon, authenticated;

create table if not exists public.feedback_tag_links (
  feedback_id uuid not null references public.feedback(id) on delete cascade,
  tag_id uuid not null references public.feedback_tags(id) on delete cascade,
  primary key (feedback_id, tag_id)
);
create index if not exists feedback_tag_links_tag on public.feedback_tag_links (tag_id);
alter table public.feedback_tag_links enable row level security;
revoke all on public.feedback_tag_links from anon, authenticated;

-- Members ---------------------------------------------------------------
create or replace function public.send_feedback(p_body text, p_page text default null, p_locale text default null)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare me uuid := (select auth.uid()); fid uuid;
begin
  if me is null or not exists (select 1 from public.profiles where id = me) then raise exception 'not signed in'; end if;
  if coalesce(length(btrim(p_body)), 0) = 0 then raise exception 'empty'; end if;
  if (select count(*) from public.feedback where profile_id = me and created_at > now() - interval '1 day') >= 20 then
    raise exception 'too many today';
  end if;
  insert into public.feedback (profile_id, source, page, locale, body)
  values (me, 'app', left(p_page, 60), left(p_locale, 10), left(btrim(p_body), 4000))
  returning id into fid;
  return fid;
end $$;
revoke all on function public.send_feedback(text, text, text) from public, anon;
grant execute on function public.send_feedback(text, text, text) to authenticated;

-- What a member sees of their own feedback. Nothing about it being read until Tim marks it read.
create or replace function public.my_feedback()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(x order by x.created_at desc), '[]'::jsonb) from (
    select f.id, f.body, f.created_at, f.read_at,
      case when f.read_at is not null then f.replied_at end as replied_at,
      case when f.read_at is not null then (select t.name from public.feedback_tag_links l join public.feedback_tags t on t.id = l.tag_id
                                            where l.feedback_id = f.id and t.kind = 'feature' order by t.name limit 1) end as about,
      case when f.read_at is not null then (
        select count(distinct o.profile_id) from public.feedback o join public.feedback_tag_links lo on lo.feedback_id = o.id
        where o.profile_id <> f.profile_id and lo.tag_id in (select l.tag_id from public.feedback_tag_links l join public.feedback_tags t on t.id = l.tag_id
                                                             where l.feedback_id = f.id and t.kind = 'feature')) end as others
    from public.feedback f where f.profile_id = (select auth.uid())
    order by f.created_at desc limit 100) x
$$;
revoke all on function public.my_feedback() from public, anon;
grant execute on function public.my_feedback() to authenticated;

-- One-time notices: feedback Tim has read that the member hasn't been told about yet
create or replace function public.feedback_notices()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'about',
           coalesce((select t.name from public.feedback_tag_links l join public.feedback_tags t on t.id = l.tag_id
                     where l.feedback_id = f.id and t.kind = 'feature' order by t.name limit 1), left(f.body, 60)))
         order by f.read_at), '[]'::jsonb)
  from public.feedback f where f.profile_id = (select auth.uid()) and f.read_at is not null and f.notice_seen_at is null
$$;
revoke all on function public.feedback_notices() from public, anon;
grant execute on function public.feedback_notices() to authenticated;

create or replace function public.feedback_notices_seen()
returns void language sql security definer set search_path = ''
as $$ update public.feedback set notice_seen_at = now() where profile_id = (select auth.uid()) and read_at is not null and notice_seen_at is null $$;
revoke all on function public.feedback_notices_seen() from public, anon;
grant execute on function public.feedback_notices_seen() to authenticated;

-- Tim -------------------------------------------------------------------
create or replace function public.admin_feedback(p_status text default 'open', p_source text default null, p_tag uuid default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'items', coalesce((select jsonb_agg(x order by x.created_at desc) from (
      select f.id, f.body, f.page, f.locale, f.source, f.status, f.read_at, f.replied_at, f.created_at,
        coalesce(u.email, f.from_email) as email,
        case when p.id is not null then jsonb_build_object('id', p.id, 'handle', p.handle, 'first_name', p.first_name, 'last_name', p.last_name,
          'roles', p.roles, 'company', p.company, 'city', p.city, 'avatar_path', p.avatar_path) end as member,
        coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'kind', t.kind) order by t.kind, t.name)
                  from public.feedback_tag_links l join public.feedback_tags t on t.id = l.tag_id where l.feedback_id = f.id), '[]'::jsonb) as tags
      from public.feedback f left join public.profiles p on p.id = f.profile_id left join auth.users u on u.id = f.profile_id
      where (p_status is null or p_status = 'all' or f.status = p_status)
        and (p_source is null or f.source = p_source)
        and (p_tag is null or exists (select 1 from public.feedback_tag_links l where l.feedback_id = f.id and l.tag_id = p_tag))
      order by f.created_at desc limit 300) x), '[]'::jsonb),
    'tags', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'kind', t.kind,
                 'members', (select count(distinct coalesce(f.profile_id::text, f.from_email)) from public.feedback_tag_links l join public.feedback f on f.id = l.feedback_id where l.tag_id = t.id))
               order by t.kind, t.name) from public.feedback_tags t), '[]'::jsonb),
    'unread', (select count(*) from public.feedback where read_at is null));
end $$;
revoke all on function public.admin_feedback(text, text, uuid) from public, anon;
grant execute on function public.admin_feedback(text, text, uuid) to authenticated;

-- Status, read and replied. Marking read is what tells the member.
create or replace function public.admin_feedback_set(p_id uuid, p_status text default null, p_read boolean default null, p_replied boolean default null)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  update public.feedback set
    status = coalesce(p_status, status),
    read_at = case when p_read is true then coalesce(read_at, now()) when p_read is false then null else read_at end,
    notice_seen_at = case when p_read is false then null else notice_seen_at end,
    replied_at = case when p_replied is true then now() else replied_at end
  where id = p_id;
end $$;
revoke all on function public.admin_feedback_set(uuid, text, boolean, boolean) from public, anon;
grant execute on function public.admin_feedback_set(uuid, text, boolean, boolean) to authenticated;

-- Add or remove a tag on a message, making the tag if it's new
create or replace function public.admin_feedback_tag(p_id uuid, p_name text, p_kind text default 'subject', p_on boolean default true)
returns uuid language plpgsql security definer set search_path = ''
as $$
declare tid uuid;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  select id into tid from public.feedback_tags where lower(name) = lower(btrim(p_name));
  if tid is null then
    if not p_on then return null; end if;
    insert into public.feedback_tags (name, kind) values (btrim(p_name), case when p_kind = 'feature' then 'feature' else 'subject' end) returning id into tid;
  end if;
  if p_on then insert into public.feedback_tag_links (feedback_id, tag_id) values (p_id, tid) on conflict do nothing;
  else delete from public.feedback_tag_links where feedback_id = p_id and tag_id = tid; end if;
  return tid;
end $$;
revoke all on function public.admin_feedback_tag(uuid, text, text, boolean) from public, anon;
grant execute on function public.admin_feedback_tag(uuid, text, text, boolean) to authenticated;

-- Merge a duplicate tag into another, or switch a tag between feature and subject
create or replace function public.admin_feedback_tag_edit(p_tag uuid, p_merge_into uuid default null, p_kind text default null)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_merge_into is not null and p_merge_into <> p_tag then
    insert into public.feedback_tag_links (feedback_id, tag_id) select feedback_id, p_merge_into from public.feedback_tag_links where tag_id = p_tag on conflict do nothing;
    delete from public.feedback_tags where id = p_tag;
  elsif p_kind in ('feature', 'subject') then
    update public.feedback_tags set kind = p_kind where id = p_tag;
  end if;
end $$;
revoke all on function public.admin_feedback_tag_edit(uuid, uuid, text) from public, anon;
grant execute on function public.admin_feedback_tag_edit(uuid, uuid, text) to authenticated;
