-- Boards, part two (same batch as roles_boards; 5 Dec 2026). Tim's additions:
--   * Moderators pin posts to the top of a board.
--   * A bell on any post or reply turns on notes for activity on it. A post's bell says whether you hear about
--     replies to replies too ('all') or only direct replies ('top'). Writing a post or replying turns your bell
--     on for that thread ('all') unless you've already chosen; your own reply gets a bell too.
--   * Favourite: saves a post or reply to your library. No notes.
--   * One more level of replies: a reply to a reply, no deeper.
--   * Your board library: everything you've belled or favourited, searchable and filterable.
--   * Public boards are listed and anyone can ask to join (a moderator approves). Private boards are hidden and
--     invite only.
--   * Subject tags: moderators type them; similar existing tags are offered first so duplicates get reused.
--   * A bell can also be on a person in a thread: you hear only when that person writes in it.
--   * No flood of notes: while a note about replies in a thread is still unseen, more replies there update that one
--     note ("Ana and 4 others replied…") instead of adding new ones.
-- board_follows (empty) is replaced by board_bells.

-- ---------- public or private, and subject tags ----------
alter table public.boards add column if not exists visibility text not null default 'public' check (visibility in ('public', 'private'));

create table if not exists public.board_tags (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 40),
  norm text not null unique,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists board_tags_created_by_idx on public.board_tags(created_by);
create index if not exists board_tags_norm_trgm on public.board_tags using gin (norm extensions.gin_trgm_ops);
create table if not exists public.board_tag_links (
  board_id uuid not null references public.boards(id) on delete cascade,
  tag_id uuid not null references public.board_tags(id) on delete cascade,
  added_by uuid references public.profiles(id) on delete set null,
  added_at timestamptz not null default now(),
  primary key (board_id, tag_id)
);
create index if not exists board_tag_links_tag_idx on public.board_tag_links(tag_id);
create index if not exists board_tag_links_added_by_idx on public.board_tag_links(added_by);
alter table public.board_tags enable row level security;
alter table public.board_tag_links enable row level security;

-- ---------- pins and replies to replies ----------
alter table public.board_posts add column if not exists pinned_at timestamptz;
alter table public.board_posts add column if not exists pinned_by uuid references public.profiles(id) on delete set null;
create index if not exists board_posts_pinned_by_idx on public.board_posts(pinned_by);
alter table public.board_replies add column if not exists parent_id uuid references public.board_replies(id) on delete cascade;
create index if not exists board_replies_parent_idx on public.board_replies(parent_id);

-- ---------- bells and favourites ----------
drop function if exists public.board_follow_post(uuid, boolean);
drop table if exists public.board_follows;

create table if not exists public.board_bells (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.board_posts(id) on delete cascade,
  reply_id uuid references public.board_replies(id) on delete cascade,
  person_id uuid references public.profiles(id) on delete cascade,     -- bell on a person in this thread
  scope text not null default 'all' check (scope in ('top', 'all')),   -- for a post's bell: direct replies only, or replies to replies too
  source text not null default 'manual' check (source in ('manual', 'auto')),
  created_at timestamptz not null default now()
);
create unique index if not exists board_bells_post_uq on public.board_bells(profile_id, post_id) where reply_id is null and person_id is null;
create unique index if not exists board_bells_person_uq on public.board_bells(profile_id, post_id, person_id) where person_id is not null;
create index if not exists board_bells_person_idx on public.board_bells(person_id);
create unique index if not exists board_bells_reply_uq on public.board_bells(profile_id, reply_id) where reply_id is not null;
create index if not exists board_bells_post_idx on public.board_bells(post_id);
create index if not exists board_bells_reply_idx on public.board_bells(reply_id);
alter table public.board_bells drop constraint if exists board_bells_one_target;
alter table public.board_bells add constraint board_bells_one_target check (reply_id is null or person_id is null);

create table if not exists public.board_favs (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  post_id uuid not null references public.board_posts(id) on delete cascade,
  reply_id uuid references public.board_replies(id) on delete cascade,
  created_at timestamptz not null default now()
);
create unique index if not exists board_favs_post_uq on public.board_favs(profile_id, post_id) where reply_id is null;
create unique index if not exists board_favs_reply_uq on public.board_favs(profile_id, reply_id) where reply_id is not null;
create index if not exists board_favs_post_idx on public.board_favs(post_id);
create index if not exists board_favs_reply_idx on public.board_favs(reply_id);
alter table public.board_bells enable row level security;
alter table public.board_favs enable row level security;

-- ---------- helpers ----------
create or replace function private.board_tags_of(b uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name) order by lower(t.name)), '[]'::jsonb)
  from public.board_tag_links l join public.board_tags t on t.id = l.tag_id where l.board_id = b;
$$;

-- Sets a board's tags from names. A name whose normalized form already exists reuses that tag.
create or replace function private.board_set_tags(p_board uuid, p_names text[]) returns void
language plpgsql security definer set search_path to 'public' as $$
declare nm text; tid uuid; keep uuid[] := '{}';
begin
  foreach nm in array coalesce(p_names, '{}') loop
    nm := regexp_replace(trim(nm), '\s+', ' ', 'g');
    continue when length(nm) < 2 or length(nm) > 40 or array_length(keep, 1) >= 5;
    insert into public.board_tags (name, norm, created_by) values (nm, private.search_norm(nm), auth.uid())
    on conflict (norm) do nothing;
    select id into tid from public.board_tags where norm = private.search_norm(nm);
    insert into public.board_tag_links (board_id, tag_id, added_by) values (p_board, tid, auth.uid()) on conflict do nothing;
    keep := keep || tid;
  end loop;
  delete from public.board_tag_links where board_id = p_board and not (tag_id = any(keep));
end $$;

-- ---------- boards: list, create, edit ----------
create or replace function public.my_boards() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'mine', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'slug', b.slug, 'name', b.name, 'description', b.description,
        'visibility', b.visibility, 'tags', private.board_tags_of(b.id),
        'role', m.role, 'members', (select count(*) from public.board_members x where x.board_id = b.id),
        'new', (select count(*) from public.board_posts p where p.board_id = b.id and p.hidden_at is null and p.author is distinct from auth.uid()
                and p.created_at > coalesce(m.last_seen_at, m.joined_at)),
        'latest', (select jsonb_build_object('id', p.id, 'title', p.title, 'answered', p.answer_reply is not null) from public.board_posts p
                   where p.board_id = b.id and p.hidden_at is null order by p.created_at desc limit 1))
        order by lower(b.name))
      from public.boards b join public.board_members m on m.board_id = b.id and m.profile_id = auth.uid()
      where b.archived_at is null), '[]'::jsonb),
    'others', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'slug', b.slug, 'name', b.name, 'description', b.description,
        'visibility', b.visibility, 'tags', private.board_tags_of(b.id),
        'members', (select count(*) from public.board_members x where x.board_id = b.id),
        'requested', exists (select 1 from public.board_requests r where r.board_id = b.id and r.profile_id = auth.uid() and r.decided_at is null))
        order by lower(b.name))
      from public.boards b
      where b.archived_at is null and (b.visibility = 'public' or private.is_staff())
        and not exists (select 1 from public.board_members m where m.board_id = b.id and m.profile_id = auth.uid())), '[]'::jsonb),
    'invites', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'board_id', b.id, 'board', b.name, 'as_moderator', i.as_moderator,
        'from', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, ''))) order by i.created_at desc)
      from public.board_invites i join public.boards b on b.id = i.board_id left join public.profiles p on p.id = i.invited_by
      where i.profile_id = auth.uid() and i.answered_at is null and b.archived_at is null), '[]'::jsonb),
    'can_create', public.can_create_board(),
    'staff', private.is_staff(),
    'digest', coalesce((select board_digest from public.profile_private where id = auth.uid()), true)) end;
$$;

drop function if exists public.board_create(text, text, boolean);
create or replace function public.board_create(p_name text, p_description text default null, p_rights_note boolean default false,
  p_visibility text default 'public', p_tags text[] default null) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare bid uuid; base text;
begin
  if not public.can_create_board() then raise exception 'not allowed'; end if;
  base := trim(both '-' from regexp_replace(lower(private.search_norm(p_name)), '[^a-z0-9]+', '-', 'g'));
  if length(base) < 2 then base := 'board'; end if;
  insert into public.boards (slug, name, description, rights_note, visibility, created_by)
  values (left(base, 48) || '-' || substr(md5(random()::text), 1, 6), trim(p_name), nullif(trim(p_description), ''), coalesce(p_rights_note, false),
          case when p_visibility = 'private' then 'private' else 'public' end, auth.uid())
  returning id into bid;
  insert into public.board_members (board_id, profile_id, role, joined_via, made_moderator_by, made_moderator_at)
  values (bid, auth.uid(), 'moderator', 'created', auth.uid(), now());
  perform private.board_set_tags(bid, p_tags);
  return bid;
end $$;

drop function if exists public.board_update(uuid, text, text, boolean);
create or replace function public.board_update(p_board uuid, p_name text, p_description text, p_rights_note boolean,
  p_visibility text default null, p_tags text[] default null) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  update public.boards set name = trim(p_name), description = nullif(trim(p_description), ''), rights_note = coalesce(p_rights_note, false),
    visibility = case when p_visibility in ('public', 'private') then p_visibility else visibility end
  where id = p_board;
  if p_tags is not null then perform private.board_set_tags(p_board, p_tags); end if;
end $$;

-- Tags like what a moderator is typing, so obvious duplicates get reused
create or replace function public.board_tag_suggest(q text) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when (public.can_create_board() or exists (select 1 from public.board_members where profile_id = auth.uid() and role = 'moderator'))
              and length(trim(coalesce(q, ''))) > 0 then
    coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'uses', uses, 'same', same) order by same desc, sim desc, uses desc) from (
      select t.id, t.name, t.norm = private.search_norm(trim(q)) as same,
             extensions.similarity(t.norm, private.search_norm(trim(q))) as sim,
             (select count(*) from public.board_tag_links l where l.tag_id = t.id) as uses
      from public.board_tags t
      where t.norm like '%' || private.search_norm(trim(q)) || '%' or extensions.similarity(t.norm, private.search_norm(trim(q))) > 0.3
      order by 3 desc, 4 desc limit 8) s), '[]'::jsonb) end;
$$;

-- Only public boards take requests
create or replace function public.board_request_join(p_board uuid, p_note text default null) returns void
language plpgsql security definer set search_path to 'public' as $$
declare rid uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if exists (select 1 from public.board_members where board_id = p_board and profile_id = auth.uid()) then return; end if;
  if not exists (select 1 from public.boards where id = p_board and archived_at is null and visibility = 'public') then raise exception 'no such board'; end if;
  insert into public.board_requests (board_id, profile_id, note) values (p_board, auth.uid(), nullif(trim(p_note), ''))
  on conflict do nothing returning id into rid;
  if rid is not null then
    perform private.notify(m.profile_id, 'board_request', p_board, null, null)
    from public.board_members m where m.board_id = p_board and m.role = 'moderator';
  end if;
end $$;

-- A private board is invisible to anyone who isn't in it, unless they have an invite waiting
create or replace function public.board_view(p_board uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare b record; inv boolean;
begin
  select * into b from public.boards where id = p_board;
  if b.id is null then return null; end if;
  if not private.in_board(p_board) then
    inv := exists (select 1 from public.board_invites i where i.board_id = b.id and i.profile_id = auth.uid() and i.answered_at is null);
    if b.visibility = 'private' and not inv then return null; end if;
    return jsonb_build_object('id', b.id, 'name', b.name, 'description', b.description, 'member', false, 'visibility', b.visibility,
      'tags', private.board_tags_of(b.id), 'invited', inv,
      'requested', exists (select 1 from public.board_requests r where r.board_id = b.id and r.profile_id = auth.uid() and r.decided_at is null));
  end if;
  update public.board_members set last_seen_at = now() where board_id = p_board and profile_id = auth.uid();
  return jsonb_build_object('id', b.id, 'name', b.name, 'description', b.description, 'rights_note', b.rights_note, 'member', true,
    'visibility', b.visibility, 'tags', private.board_tags_of(b.id),
    'moderator', private.can_moderate(p_board),
    'members', (select count(*) from public.board_members where board_id = p_board),
    'requests', case when private.can_moderate(p_board) then (select count(*) from public.board_requests where board_id = p_board and decided_at is null) end,
    'reports', case when private.can_moderate(p_board) then (select count(*) from public.board_reports r join public.board_posts p on p.id = r.post_id
                                                              where p.board_id = p_board and r.resolved_at is null) end);
end $$;

-- ---------- posts ----------
create or replace function private.post_card(p public.board_posts) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select jsonb_build_object('id', p.id, 'kind', p.kind, 'title', p.title, 'fields', p.fields, 'created_at', p.created_at,
    'hidden', p.hidden_at is not null, 'answered', p.answer_reply is not null, 'pinned', p.pinned_at is not null,
    'replies', (select count(*) from public.board_replies r where r.post_id = p.id and r.hidden_at is null),
    'bell', (select scope from public.board_bells x where x.post_id = p.id and x.reply_id is null and x.person_id is null and x.profile_id = auth.uid()),
    'fav', exists (select 1 from public.board_favs x where x.post_id = p.id and x.reply_id is null and x.profile_id = auth.uid()),
    'author', (select jsonb_build_object('id', a.id, 'handle', a.handle, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
                                         'roles', a.roles, 'company', a.company, 'avatar_path', a.avatar_path) from public.profiles a where a.id = p.author));
$$;

-- Pinned posts come back on the first page, in their own list; the rest page by date
create or replace function public.board_posts_page(p_board uuid, p_kind text default null, after_at timestamptz default null, after_id uuid default null, lim int default 30)
returns jsonb
language sql stable security definer set search_path to 'public' as $$
  with ok as (select private.in_board(p_board) as yes, private.can_moderate(p_board) as mod),
  page as (
    select p.* from public.board_posts p, ok
    where ok.yes and p.board_id = p_board and (p.hidden_at is null or ok.mod) and p.pinned_at is null
      and (p_kind is null or p.kind = p_kind)
      and (after_at is null or (p.created_at, p.id) < (after_at, after_id))
    order by p.created_at desc, p.id desc limit least(greatest(coalesce(lim, 30), 1), 100) + 1)
  select jsonb_build_object(
    'pinned', case when after_at is null then coalesce((select jsonb_agg(private.post_card(p) order by p.pinned_at desc) from public.board_posts p, ok
        where ok.yes and p.board_id = p_board and p.pinned_at is not null and (p.hidden_at is null or ok.mod) and (p_kind is null or p.kind = p_kind)), '[]'::jsonb)
      else '[]'::jsonb end,
    'items', coalesce((select jsonb_agg(private.post_card(p) order by p.created_at desc, p.id desc)
      from public.board_posts p where p.id in (select z.id from page z order by z.created_at desc, z.id desc limit least(greatest(coalesce(lim, 30), 1), 100))), '[]'::jsonb),
    'more', (select count(*) from page) > least(greatest(coalesce(lim, 30), 1), 100));
$$;

create or replace function public.board_post(p_post uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare p record; mod boolean;
begin
  select * into p from public.board_posts where id = p_post;
  if p.id is null or not private.in_board(p.board_id) then return null; end if;
  mod := private.can_moderate(p.board_id);
  if p.hidden_at is not null and not mod and p.author is distinct from auth.uid() then return jsonb_build_object('hidden', true); end if;
  update public.notifications set seen_at = now() where profile_id = auth.uid() and post_id = p_post and seen_at is null;
  return jsonb_build_object('id', p.id, 'board_id', p.board_id, 'board', (select name from public.boards where id = p.board_id),
    'rights_note', (select rights_note from public.boards where id = p.board_id),
    'kind', p.kind, 'title', p.title, 'body', p.body, 'fields', p.fields, 'created_at', p.created_at,
    'hidden', p.hidden_at is not null, 'answer_reply', p.answer_reply, 'pinned', p.pinned_at is not null,
    'mine', p.author = auth.uid(), 'moderator', mod,
    'bell', (select scope from public.board_bells x where x.post_id = p.id and x.reply_id is null and x.person_id is null and x.profile_id = auth.uid()),
    'fav', exists (select 1 from public.board_favs x where x.post_id = p.id and x.reply_id is null and x.profile_id = auth.uid()),
    'bell_people', coalesce((select jsonb_agg(x.person_id) from public.board_bells x where x.post_id = p.id and x.person_id is not null and x.profile_id = auth.uid()), '[]'::jsonb),
    'author', (select jsonb_build_object('id', a.id, 'handle', a.handle, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
               'roles', a.roles, 'company', a.company, 'avatar_path', a.avatar_path) from public.profiles a where a.id = p.author),
    'replies', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'parent_id', r.parent_id, 'body', case when r.hidden_at is null or mod then r.body end,
        'hidden', r.hidden_at is not null, 'created_at', r.created_at, 'mine', r.author = auth.uid(),
        'useful', (select count(*) from public.board_useful u where u.reply_id = r.id),
        'i_found_useful', exists (select 1 from public.board_useful u where u.reply_id = r.id and u.profile_id = auth.uid()),
        'bell', exists (select 1 from public.board_bells x where x.reply_id = r.id and x.profile_id = auth.uid()),
        'fav', exists (select 1 from public.board_favs x where x.reply_id = r.id and x.profile_id = auth.uid()),
        'author', (select jsonb_build_object('id', a.id, 'handle', a.handle, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
                   'roles', a.roles, 'company', a.company, 'avatar_path', a.avatar_path) from public.profiles a where a.id = r.author))
        order by (r.id = p.answer_reply) desc, r.created_at)
      from public.board_replies r where r.post_id = p.id), '[]'::jsonb));
end $$;

create or replace function public.board_post_create(p_board uuid, p_kind text, p_title text, p_body text, p_fields jsonb default '{}'::jsonb)
returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare pid uuid; f jsonb;
begin
  if not exists (select 1 from public.board_members where board_id = p_board and profile_id = auth.uid()) then raise exception 'not a member of this board'; end if;
  select coalesce(jsonb_object_agg(k, left(trim(v), 200)) filter (where nullif(trim(v), '') is not null), '{}'::jsonb) into f
  from jsonb_each_text(coalesce(p_fields, '{}'::jsonb)) e(k, v)
  where (p_kind = 'rights' and k in ('song', 'artist', 'writers', 'territory', 'use'))
     or (p_kind = 'brief' and k in ('deadline', 'budget'));
  insert into public.board_posts (board_id, author, kind, title, body, fields) values (p_board, auth.uid(), p_kind, trim(p_title), coalesce(p_body, ''), f)
  returning id into pid;
  insert into public.board_bells (profile_id, post_id, scope, source) values (auth.uid(), pid, 'all', 'auto');
  perform private.board_record_mentions(p_body, p_board, pid, null);
  return pid;
end $$;

drop function if exists public.board_reply_create(uuid, text);
create or replace function public.board_reply_create(p_post uuid, p_body text, p_parent uuid default null) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare rid uuid; b uuid;
begin
  b := private.board_of_post(p_post);
  if b is null or not exists (select 1 from public.board_members where board_id = b and profile_id = auth.uid()) then raise exception 'not a member of this board'; end if;
  if exists (select 1 from public.board_posts where id = p_post and hidden_at is not null) then raise exception 'this post is hidden'; end if;
  if p_parent is not null and not exists (select 1 from public.board_replies where id = p_parent and post_id = p_post and parent_id is null and hidden_at is null) then
    raise exception 'you can reply to a reply, but not to a reply of a reply'; end if;
  insert into public.board_replies (post_id, author, body, parent_id) values (p_post, auth.uid(), p_body, p_parent) returning id into rid;
  perform private.board_record_mentions(p_body, b, p_post, rid);
  -- Who hears about it: a bell on the post (direct replies for 'top', everything for 'all'), or a bell on the reply
  -- being answered. Anyone mentioned in it already got a mention note instead. Only people still on the board.
  perform private.notify(w.profile_id, 'board_reply', b, p_post, rid)
  from (select x.profile_id from public.board_bells x where x.post_id = p_post and x.reply_id is null and x.person_id is null and (x.scope = 'all' or p_parent is null)
        union
        select x.profile_id from public.board_bells x where p_parent is not null and x.reply_id = p_parent
        union
        select x.profile_id from public.board_bells x where x.post_id = p_post and x.person_id = auth.uid()) w
  where exists (select 1 from public.board_members m where m.board_id = b and m.profile_id = w.profile_id)
    and not exists (select 1 from public.board_mentions bm where bm.reply_id = rid and bm.profile_id = w.profile_id);
  -- Replying turns your bell on for the thread, unless you've already chosen; your own reply gets one too
  insert into public.board_bells (profile_id, post_id, scope, source) values (auth.uid(), p_post, 'all', 'auto')
  on conflict (profile_id, post_id) where reply_id is null and person_id is null do nothing;
  insert into public.board_bells (profile_id, post_id, reply_id, source) values (auth.uid(), p_post, rid, 'auto')
  on conflict (profile_id, reply_id) where reply_id is not null do nothing;
  return rid;
end $$;

-- Moderators pin and unpin
create or replace function public.board_pin(p_post uuid, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.can_moderate(private.board_of_post(p_post)) then raise exception 'not allowed'; end if;
  update public.board_posts set pinned_at = case when p_on then now() end, pinned_by = case when p_on then auth.uid() end where id = p_post;
end $$;

-- Bell on a person in a thread: you hear only when they write in it
create or replace function public.board_bell_person(p_post uuid, p_person uuid, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.in_board(private.board_of_post(p_post)) or p_person = auth.uid() then raise exception 'not allowed'; end if;
  if p_on then
    insert into public.board_bells (profile_id, post_id, person_id) values (auth.uid(), p_post, p_person)
    on conflict (profile_id, post_id, person_id) where person_id is not null do nothing;
  else
    delete from public.board_bells where profile_id = auth.uid() and post_id = p_post and person_id = p_person;
  end if;
end $$;

-- Bell on or off for a post (with its scope) or a reply. p_scope null means off.
create or replace function public.board_bell(p_post uuid, p_reply uuid, p_scope text) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.in_board(private.board_of_post(p_post)) then raise exception 'not allowed'; end if;
  if p_reply is not null and not exists (select 1 from public.board_replies where id = p_reply and post_id = p_post) then raise exception 'not a reply to this post'; end if;
  if p_scope is null then
    delete from public.board_bells where profile_id = auth.uid() and post_id = p_post and reply_id is not distinct from p_reply and person_id is null;
  elsif p_reply is null then
    insert into public.board_bells (profile_id, post_id, scope) values (auth.uid(), p_post, case when p_scope = 'top' then 'top' else 'all' end)
    on conflict (profile_id, post_id) where reply_id is null and person_id is null do update set scope = excluded.scope, source = 'manual';
  else
    insert into public.board_bells (profile_id, post_id, reply_id) values (auth.uid(), p_post, p_reply)
    on conflict (profile_id, reply_id) where reply_id is not null do update set source = 'manual';
  end if;
end $$;

create or replace function public.board_fav(p_post uuid, p_reply uuid, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.in_board(private.board_of_post(p_post)) then raise exception 'not allowed'; end if;
  if p_reply is not null and not exists (select 1 from public.board_replies where id = p_reply and post_id = p_post) then raise exception 'not a reply to this post'; end if;
  if p_on then
    if p_reply is null then insert into public.board_favs (profile_id, post_id) values (auth.uid(), p_post) on conflict (profile_id, post_id) where reply_id is null do nothing;
    else insert into public.board_favs (profile_id, post_id, reply_id) values (auth.uid(), p_post, p_reply) on conflict (profile_id, reply_id) where reply_id is not null do nothing; end if;
  else
    delete from public.board_favs where profile_id = auth.uid() and post_id = p_post and reply_id is not distinct from p_reply;
  end if;
end $$;

-- Your library: everything you've belled or favourited, on boards you're still in. p_what: 'bell', 'fav' or null for both.
create or replace function public.board_library(q text default null, p_board uuid default null, p_what text default null, off int default 0, lim int default 50)
returns jsonb
language sql stable security definer set search_path to 'public' as $$
  with saved as (
    select post_id, reply_id, max(at) as at, bool_or(bell) as bell, max(scope) as scope, bool_or(fav) as fav from (
      select post_id, reply_id, created_at as at, true as bell, scope, false as fav from public.board_bells where profile_id = auth.uid() and person_id is null
      union all
      select post_id, reply_id, created_at, false, null, true from public.board_favs where profile_id = auth.uid()) s
    group by post_id, reply_id),
  rows as (
    select s.*, p.board_id, b.name as board, p.title, p.kind, p.answer_reply,
           coalesce(r.body, p.body) as body, coalesce(r.author, p.author) as author_id, coalesce(r.created_at, p.created_at) as written_at
    from saved s join public.board_posts p on p.id = s.post_id join public.boards b on b.id = p.board_id
    left join public.board_replies r on r.id = s.reply_id
    where private.in_board(p.board_id) and p.hidden_at is null and (s.reply_id is null or r.hidden_at is null)
      and (p_board is null or p.board_id = p_board)
      and (p_what is null or (p_what = 'bell' and s.bell) or (p_what = 'fav' and s.fav))
      and (nullif(trim(q), '') is null or (p.title || ' ' || coalesce(r.body, p.body)) ilike '%' || trim(q) || '%'))
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object('post_id', x.post_id, 'reply_id', x.reply_id, 'board_id', x.board_id, 'board', x.board,
        'title', x.title, 'kind', x.kind, 'text', left(x.body, 240), 'written_at', x.written_at, 'saved_at', x.at,
        'bell', x.bell, 'scope', case when x.reply_id is null then x.scope end, 'fav', x.fav, 'is_answer', x.reply_id = x.answer_reply,
        'author', (select trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')) from public.profiles a where a.id = x.author_id))
        order by x.at desc)
      from (select * from rows order by at desc offset greatest(coalesce(off, 0), 0) limit least(greatest(coalesce(lim, 50), 1), 100)) x), '[]'::jsonb),
    'total', (select count(*) from rows),
    'boards', coalesce((select jsonb_agg(distinct jsonb_build_object('id', b.id, 'name', b.name)) from saved s join public.board_posts p on p.id = s.post_id
                        join public.boards b on b.id = p.board_id where private.in_board(b.id)), '[]'::jsonb));
$$;

-- ---------- fewer notes when a thread is busy ----------
alter table public.notifications add column if not exists count int not null default 1;
alter table public.notifications add column if not exists others uuid[] not null default '{}';   -- everyone else folded into this note
create index if not exists notifications_fold_idx on public.notifications(profile_id, post_id, kind) where seen_at is null;

create or replace function private.notify(p_to uuid, p_kind text, p_board uuid, p_post uuid, p_reply uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare nid bigint;
begin
  if p_to is null or p_to is not distinct from auth.uid() then return; end if;
  if p_kind = 'board_reply' then
    select id into nid from public.notifications where profile_id = p_to and post_id = p_post and kind = 'board_reply' and seen_at is null
    order by created_at desc limit 1 for update;
    if nid is not null then
      update public.notifications set count = count + 1, reply_id = p_reply, created_at = now(),
        others = case when actor is not null and actor is distinct from auth.uid() and not (actor = any(others)) then others || actor else others end,
        actor = auth.uid()
      where id = nid;
      return;
    end if;
  end if;
  insert into public.notifications (profile_id, kind, board_id, post_id, reply_id, actor) values (p_to, p_kind, p_board, p_post, p_reply, auth.uid());
end $$;

create or replace function public.my_notifications(lim int default 40) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'created_at', n.created_at, 'seen', n.seen_at is not null,
      'board_id', n.board_id, 'board', b.name, 'post_id', n.post_id, 'post', p.title, 'reply_id', n.reply_id, 'count', n.count,
      'others', coalesce(array_length(array_remove(n.others, n.actor), 1), 0),
      'actor', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')), 'actor_handle', a.handle)
      order by n.created_at desc), '[]'::jsonb)
  from (select * from public.notifications where profile_id = auth.uid() order by created_at desc limit least(greatest(coalesce(lim, 40), 1), 100)) n
  left join public.boards b on b.id = n.board_id left join public.board_posts p on p.id = n.post_id
  left join public.profiles a on a.id = n.actor;
$$;

-- ---------- grants ----------
revoke all on function private.notify(uuid, text, uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function private.board_tags_of(uuid), private.board_set_tags(uuid, text[]), private.post_card(public.board_posts) from public, anon, authenticated;
revoke all on function public.my_boards(), public.board_create(text, text, boolean, text, text[]), public.board_update(uuid, text, text, boolean, text, text[]),
  public.board_tag_suggest(text), public.board_request_join(uuid, text), public.board_view(uuid),
  public.board_posts_page(uuid, text, timestamptz, uuid, int), public.board_post(uuid), public.board_post_create(uuid, text, text, text, jsonb),
  public.board_reply_create(uuid, text, uuid), public.board_pin(uuid, boolean), public.board_bell(uuid, uuid, text), public.board_bell_person(uuid, uuid, boolean), public.board_fav(uuid, uuid, boolean),
  public.board_library(text, uuid, text, int, int) from public, anon;
grant execute on function public.my_boards(), public.board_create(text, text, boolean, text, text[]), public.board_update(uuid, text, text, boolean, text, text[]),
  public.board_tag_suggest(text), public.board_request_join(uuid, text), public.board_view(uuid),
  public.board_posts_page(uuid, text, timestamptz, uuid, int), public.board_post(uuid), public.board_post_create(uuid, text, text, text, jsonb),
  public.board_reply_create(uuid, text, uuid), public.board_pin(uuid, boolean), public.board_bell(uuid, uuid, text), public.board_bell_person(uuid, uuid, boolean), public.board_fav(uuid, uuid, boolean),
  public.board_library(text, uuid, text, int, int) to authenticated;
