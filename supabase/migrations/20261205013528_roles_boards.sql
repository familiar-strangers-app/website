-- Member roles and boards v1 (roadmap steps 3 and 4, one batch; 5 Dec 2026)
-- Plans: "Member roles" in claude/promo-wire-brief.md; vault App/Boards and groups plan.md; canvas rows "Message boards".
--
-- Tim's decisions (5 Dec):
--   * Roles are internal: only Tim (admin) and the system see them. Never on profiles, cards or search.
--     collective_member, super_connector, trusted_source, moderator, taste_maker, plus staff.
--   * moderator: a permission Tim gives (later it may come with a plan). A moderator can create boards and moderates
--     only the boards they created or were made a moderator of. Moderators of a board can invite people and groups to it
--     and make other members of it moderators.
--   * staff: an internal level Tim gives employees. Staff moderate every board.
--   * New boards: Tim and moderators.
--   * @mentions on a board: people only if they're in that board; any business, as a link (no note to the business).
--   * Boards are private to their members. Any member can ask to join; a moderator approves. Group invites must be accepted.
-- Following "what the app is for": every board membership records how it started (created, request, invite, group
-- invite, admin), who brought the person in and when; mentions record who mentioned whom.
-- Defaults picked here (in the changelog's "Decided"):
--   * Everything goes through functions; members have no direct table grants on boards.
--   * A moderator can invite people they're linked to (as in groups), or one of their groups.
--   * Editing posts and replies waits for v2. Authors can't delete; moderators hide (nothing is deleted).
--   * One weekly digest switch for all your boards (profile_private.board_digest, on to start). The email itself is step 5.

-- ---------- roles ----------
create table if not exists public.member_roles (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  role text not null check (role in ('collective_member', 'super_connector', 'trusted_source', 'moderator', 'taste_maker', 'staff')),
  granted_by uuid references public.profiles(id) on delete set null,
  granted_at timestamptz not null default now(),
  source text not null default 'admin' check (source in ('admin', 'plan')),
  primary key (profile_id, role)
);
create index if not exists member_roles_granted_by_idx on public.member_roles(granted_by);
create table if not exists public.member_roles_log (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  role text not null,
  action text not null check (action in ('grant', 'revoke')),
  by uuid references public.profiles(id) on delete set null,
  at timestamptz not null default now()
);
create index if not exists member_roles_log_profile_idx on public.member_roles_log(profile_id);
create index if not exists member_roles_log_by_idx on public.member_roles_log(by);
alter table public.member_roles enable row level security;       -- no grants: internal only
alter table public.member_roles_log enable row level security;

create or replace function private.has_role(p uuid, r text) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.member_roles where profile_id = p and role = r);
$$;
create or replace function private.is_staff() returns boolean
language sql stable security definer set search_path to 'public' as $$
  select private.is_admin() or private.has_role(auth.uid(), 'staff');
$$;

-- Admin: members and their roles (search by name or handle)
create or replace function public.admin_member_roles(q text default null) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return coalesce((select jsonb_agg(x order by x->>'name') from (
    select jsonb_build_object('id', p.id, 'handle', p.handle, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
      'roles', p.roles, 'city', p.city, 'avatar_path', p.avatar_path,
      'member_roles', coalesce((select jsonb_agg(r.role order by r.role) from public.member_roles r where r.profile_id = p.id), '[]'::jsonb)) x
    from public.profiles p
    where p.deleting_at is null
      and (nullif(trim(q), '') is null
           or (trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) || ' ' || p.handle) ilike '%' || trim(q) || '%')
    order by (select count(*) from public.member_roles r where r.profile_id = p.id) desc, p.first_name
    limit 60) s), '[]'::jsonb);
end $$;

create or replace function public.admin_set_role(p_profile uuid, p_role text, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  if p_on then
    insert into public.member_roles (profile_id, role, granted_by) values (p_profile, p_role, auth.uid()) on conflict do nothing;
    if found then insert into public.member_roles_log (profile_id, role, action, by) values (p_profile, p_role, 'grant', auth.uid()); end if;
  else
    delete from public.member_roles where profile_id = p_profile and role = p_role;
    if found then insert into public.member_roles_log (profile_id, role, action, by) values (p_profile, p_role, 'revoke', auth.uid()); end if;
  end if;
end $$;

-- ---------- boards ----------
create table if not exists public.boards (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,60}$'),
  name text not null check (length(trim(name)) between 1 and 80),
  description text check (length(description) <= 500),
  rights_note boolean not null default false,   -- shows "answers are people's best knowledge…"
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  archived_at timestamptz
);
create index if not exists boards_created_by_idx on public.boards(created_by);

create table if not exists public.board_members (
  board_id uuid not null references public.boards(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('member', 'moderator')),
  joined_at timestamptz not null default now(),
  joined_via text not null check (joined_via in ('created', 'request', 'invite', 'group_invite', 'admin')),
  brought_by uuid references public.profiles(id) on delete set null,   -- who approved the request or sent the invite
  via_group uuid references public.groups(id) on delete set null,
  made_moderator_by uuid references public.profiles(id) on delete set null,
  made_moderator_at timestamptz,
  last_seen_at timestamptz,
  primary key (board_id, profile_id)
);
create index if not exists board_members_profile_idx on public.board_members(profile_id);
create index if not exists board_members_brought_by_idx on public.board_members(brought_by);
create index if not exists board_members_via_group_idx on public.board_members(via_group);
create index if not exists board_members_made_mod_idx on public.board_members(made_moderator_by);

create table if not exists public.board_requests (
  id uuid primary key default gen_random_uuid(),
  board_id uuid not null references public.boards(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  note text check (length(note) <= 500),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid references public.profiles(id) on delete set null,
  approved boolean
);
create unique index if not exists board_requests_open_idx on public.board_requests(board_id, profile_id) where decided_at is null;
create index if not exists board_requests_profile_idx on public.board_requests(profile_id);
create index if not exists board_requests_decided_by_idx on public.board_requests(decided_by);

create table if not exists public.board_invites (
  id uuid primary key default gen_random_uuid(),
  board_id uuid not null references public.boards(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  invited_by uuid references public.profiles(id) on delete set null,
  via_group uuid references public.groups(id) on delete set null,
  as_moderator boolean not null default false,
  created_at timestamptz not null default now(),
  answered_at timestamptz,
  accepted boolean
);
create unique index if not exists board_invites_open_idx on public.board_invites(board_id, profile_id) where answered_at is null;
create index if not exists board_invites_profile_idx on public.board_invites(profile_id);
create index if not exists board_invites_invited_by_idx on public.board_invites(invited_by);
create index if not exists board_invites_group_idx on public.board_invites(via_group);

create table if not exists public.board_posts (
  id uuid primary key default gen_random_uuid(),
  board_id uuid not null references public.boards(id) on delete cascade,
  author uuid references public.profiles(id) on delete set null,
  kind text not null check (kind in ('rights', 'brief', 'job', 'discussion')),
  title text not null check (length(trim(title)) between 1 and 200),
  body text not null default '' check (length(body) <= 10000),
  fields jsonb not null default '{}'::jsonb,   -- rights: song, artist, writers, territory, use; brief: deadline, budget
  answer_reply uuid,
  created_at timestamptz not null default now(),
  hidden_at timestamptz,
  hidden_by uuid references public.profiles(id) on delete set null,
  hidden_reason text check (length(hidden_reason) <= 300)
);
create index if not exists board_posts_board_idx on public.board_posts(board_id, created_at desc, id desc);
create index if not exists board_posts_author_idx on public.board_posts(author);
create index if not exists board_posts_hidden_by_idx on public.board_posts(hidden_by);

create table if not exists public.board_replies (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.board_posts(id) on delete cascade,
  author uuid references public.profiles(id) on delete set null,
  body text not null check (length(trim(body)) between 1 and 5000),
  created_at timestamptz not null default now(),
  hidden_at timestamptz,
  hidden_by uuid references public.profiles(id) on delete set null
);
create index if not exists board_replies_post_idx on public.board_replies(post_id, created_at);
create index if not exists board_replies_author_idx on public.board_replies(author);
create index if not exists board_replies_hidden_by_idx on public.board_replies(hidden_by);
alter table public.board_posts drop constraint if exists board_posts_answer_fk;
alter table public.board_posts add constraint board_posts_answer_fk foreign key (answer_reply) references public.board_replies(id) on delete set null;
create index if not exists board_posts_answer_idx on public.board_posts(answer_reply);

create table if not exists public.board_useful (
  reply_id uuid not null references public.board_replies(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (reply_id, profile_id)
);
create index if not exists board_useful_profile_idx on public.board_useful(profile_id);

create table if not exists public.board_follows (
  post_id uuid not null references public.board_posts(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, profile_id)
);
create index if not exists board_follows_profile_idx on public.board_follows(profile_id);

create table if not exists public.board_mentions (
  id bigint generated always as identity primary key,
  post_id uuid not null references public.board_posts(id) on delete cascade,
  reply_id uuid references public.board_replies(id) on delete cascade,
  by uuid references public.profiles(id) on delete set null,
  profile_id uuid references public.profiles(id) on delete cascade,
  business_id uuid references public.businesses(id) on delete cascade,
  created_at timestamptz not null default now(),
  check ((profile_id is null) <> (business_id is null))
);
create index if not exists board_mentions_post_idx on public.board_mentions(post_id);
create index if not exists board_mentions_reply_idx on public.board_mentions(reply_id);
create index if not exists board_mentions_by_idx on public.board_mentions(by);
create index if not exists board_mentions_profile_idx on public.board_mentions(profile_id);
create index if not exists board_mentions_business_idx on public.board_mentions(business_id);

create table if not exists public.board_reports (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.board_posts(id) on delete cascade,
  reply_id uuid references public.board_replies(id) on delete cascade,
  reporter uuid references public.profiles(id) on delete set null,
  reason text check (length(reason) <= 500),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by uuid references public.profiles(id) on delete set null,
  outcome text check (outcome in ('hidden', 'kept'))
);
create index if not exists board_reports_post_idx on public.board_reports(post_id);
create index if not exists board_reports_reply_idx on public.board_reports(reply_id);
create index if not exists board_reports_reporter_idx on public.board_reports(reporter);
create index if not exists board_reports_resolved_by_idx on public.board_reports(resolved_by);

-- In-app notes: mentions, replies, answers, join requests, approvals, invites, reports. Boards first; other parts of the
-- app can use the same table later.
create table if not exists public.notifications (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('board_mention', 'board_reply', 'board_answer', 'board_request', 'board_approved', 'board_invite', 'board_report')),
  board_id uuid references public.boards(id) on delete cascade,
  post_id uuid references public.board_posts(id) on delete cascade,
  reply_id uuid references public.board_replies(id) on delete cascade,
  actor uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  seen_at timestamptz
);
create index if not exists notifications_profile_idx on public.notifications(profile_id, created_at desc);
create index if not exists notifications_board_idx on public.notifications(board_id);
create index if not exists notifications_post_idx on public.notifications(post_id);
create index if not exists notifications_reply_idx on public.notifications(reply_id);
create index if not exists notifications_actor_idx on public.notifications(actor);

alter table public.profile_private add column if not exists board_digest boolean not null default true;
grant select (board_digest), insert (board_digest), update (board_digest) on public.profile_private to authenticated;

alter table public.boards enable row level security;
alter table public.board_members enable row level security;
alter table public.board_requests enable row level security;
alter table public.board_invites enable row level security;
alter table public.board_posts enable row level security;
alter table public.board_replies enable row level security;
alter table public.board_useful enable row level security;
alter table public.board_follows enable row level security;
alter table public.board_mentions enable row level security;
alter table public.board_reports enable row level security;
alter table public.notifications enable row level security;

-- ---------- helpers ----------
create or replace function private.in_board(b uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select private.is_staff() or exists (select 1 from public.board_members where board_id = b and profile_id = auth.uid());
$$;
create or replace function private.can_moderate(b uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select private.is_staff() or exists (select 1 from public.board_members where board_id = b and profile_id = auth.uid() and role = 'moderator');
$$;
create or replace function private.board_of_post(p uuid) returns uuid
language sql stable security definer set search_path to 'public' as $$ select board_id from public.board_posts where id = p; $$;

create or replace function private.notify(p_to uuid, p_kind text, p_board uuid, p_post uuid, p_reply uuid) returns void
language sql security definer set search_path to 'public' as $$
  insert into public.notifications (profile_id, kind, board_id, post_id, reply_id, actor)
  select p_to, p_kind, p_board, p_post, p_reply, auth.uid() where p_to is not null and p_to is distinct from auth.uid();
$$;

-- Records @[Name](m:<id>) and @[Name](b:<id>) in a post or reply. People only count if they're in the board (Tim, 5 Dec);
-- they get a note. Businesses are recorded as links, with no note.
create or replace function private.board_record_mentions(p_body text, p_board uuid, p_post uuid, p_reply uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare m text[];
begin
  for m in select regexp_matches(coalesce(p_body, ''), '@\[[^\]\n]{1,120}\]\(([mb]):([0-9a-f-]{36})\)', 'g') loop
    if m[1] = 'm' and exists (select 1 from public.board_members where board_id = p_board and profile_id = m[2]::uuid)
       and not exists (select 1 from public.board_mentions where post_id = p_post and reply_id is not distinct from p_reply and profile_id = m[2]::uuid) then
      insert into public.board_mentions (post_id, reply_id, by, profile_id) values (p_post, p_reply, auth.uid(), m[2]::uuid);
      perform private.notify(m[2]::uuid, 'board_mention', p_board, p_post, p_reply);
    elsif m[1] = 'b' and exists (select 1 from public.businesses where id = m[2]::uuid)
       and not exists (select 1 from public.board_mentions where post_id = p_post and reply_id is not distinct from p_reply and business_id = m[2]::uuid) then
      insert into public.board_mentions (post_id, reply_id, by, business_id) values (p_post, p_reply, auth.uid(), m[2]::uuid);
    end if;
  end loop;
end $$;

-- ---------- boards: list, create, join ----------
create or replace function public.can_create_board() returns boolean
language sql stable security definer set search_path to 'public' as $$
  select private.is_admin() or private.has_role(auth.uid(), 'moderator') or private.has_role(auth.uid(), 'staff');
$$;

create or replace function public.my_boards() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'mine', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'slug', b.slug, 'name', b.name, 'description', b.description,
        'role', m.role, 'members', (select count(*) from public.board_members x where x.board_id = b.id),
        'new', (select count(*) from public.board_posts p where p.board_id = b.id and p.hidden_at is null and p.author is distinct from auth.uid()
                and p.created_at > coalesce(m.last_seen_at, m.joined_at)),
        'latest', (select jsonb_build_object('id', p.id, 'title', p.title, 'answered', p.answer_reply is not null) from public.board_posts p
                   where p.board_id = b.id and p.hidden_at is null order by p.created_at desc limit 1))
        order by lower(b.name))
      from public.boards b join public.board_members m on m.board_id = b.id and m.profile_id = auth.uid()
      where b.archived_at is null), '[]'::jsonb),
    'others', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'slug', b.slug, 'name', b.name, 'description', b.description,
        'members', (select count(*) from public.board_members x where x.board_id = b.id),
        'requested', exists (select 1 from public.board_requests r where r.board_id = b.id and r.profile_id = auth.uid() and r.decided_at is null))
        order by lower(b.name))
      from public.boards b
      where b.archived_at is null and not exists (select 1 from public.board_members m where m.board_id = b.id and m.profile_id = auth.uid())), '[]'::jsonb),
    'invites', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'board_id', b.id, 'board', b.name, 'as_moderator', i.as_moderator,
        'from', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, ''))) order by i.created_at desc)
      from public.board_invites i join public.boards b on b.id = i.board_id left join public.profiles p on p.id = i.invited_by
      where i.profile_id = auth.uid() and i.answered_at is null and b.archived_at is null), '[]'::jsonb),
    'can_create', public.can_create_board(),
    'staff', private.is_staff(),
    'digest', coalesce((select board_digest from public.profile_private where id = auth.uid()), true)) end;
$$;

create or replace function public.board_create(p_name text, p_description text default null, p_rights_note boolean default false) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare bid uuid; base text;
begin
  if not public.can_create_board() then raise exception 'not allowed'; end if;
  base := trim(both '-' from regexp_replace(lower(private.search_norm(p_name)), '[^a-z0-9]+', '-', 'g'));
  if length(base) < 2 then base := 'board'; end if;
  insert into public.boards (slug, name, description, rights_note, created_by)
  values (left(base, 48) || '-' || substr(md5(random()::text), 1, 6), trim(p_name), nullif(trim(p_description), ''), coalesce(p_rights_note, false), auth.uid())
  returning id into bid;
  insert into public.board_members (board_id, profile_id, role, joined_via, made_moderator_by, made_moderator_at)
  values (bid, auth.uid(), 'moderator', 'created', auth.uid(), now());
  return bid;
end $$;

create or replace function public.board_update(p_board uuid, p_name text, p_description text, p_rights_note boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  update public.boards set name = trim(p_name), description = nullif(trim(p_description), ''), rights_note = coalesce(p_rights_note, false)
  where id = p_board;
end $$;

create or replace function public.board_request_join(p_board uuid, p_note text default null) returns void
language plpgsql security definer set search_path to 'public' as $$
declare rid uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if exists (select 1 from public.board_members where board_id = p_board and profile_id = auth.uid()) then return; end if;
  if not exists (select 1 from public.boards where id = p_board and archived_at is null) then raise exception 'no such board'; end if;
  insert into public.board_requests (board_id, profile_id, note) values (p_board, auth.uid(), nullif(trim(p_note), ''))
  on conflict do nothing returning id into rid;
  if rid is not null then
    perform private.notify(m.profile_id, 'board_request', p_board, null, null)
    from public.board_members m where m.board_id = p_board and m.role = 'moderator';
  end if;
end $$;

create or replace function public.board_requests(p_board uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.can_moderate(p_board) then coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'note', r.note, 'created_at', r.created_at,
      'profile_id', p.id, 'handle', p.handle, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
      'roles', p.roles, 'company', p.company, 'city', p.city, 'avatar_path', p.avatar_path) order by r.created_at), '[]'::jsonb) end
  from public.board_requests r join public.profiles p on p.id = r.profile_id
  where r.board_id = p_board and r.decided_at is null;
$$;

create or replace function public.board_decide(p_request uuid, p_approve boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
declare r record;
begin
  select * into r from public.board_requests where id = p_request and decided_at is null;
  if r.id is null then return; end if;
  if not private.can_moderate(r.board_id) then raise exception 'not allowed'; end if;
  update public.board_requests set decided_at = now(), decided_by = auth.uid(), approved = p_approve where id = p_request;
  if p_approve then
    insert into public.board_members (board_id, profile_id, joined_via, brought_by) values (r.board_id, r.profile_id, 'request', auth.uid())
    on conflict do nothing;
    perform private.notify(r.profile_id, 'board_approved', r.board_id, null, null);
  end if;
end $$;

-- Moderators invite people they're linked to, or one of their groups. Everyone invited has to accept.
create or replace function public.board_invite(p_board uuid, p_ids uuid[] default null, p_group uuid default null, p_as_moderator boolean default false)
returns int
language plpgsql security definer set search_path to 'public' as $$
declare ids uuid[];
begin
  if not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  if p_group is not null and not private.can_edit_group(p_group) then raise exception 'not allowed'; end if;
  with who as (
    select gm.profile_id as pid from public.group_members gm where p_group is not null and gm.group_id = p_group
    union
    select x from unnest(coalesce(p_ids, '{}')) x where p_group is null and x in (select profile_id from private.group_pool(null))),
  added as (
    insert into public.board_invites (board_id, profile_id, invited_by, via_group, as_moderator)
    select p_board, w.pid, auth.uid(), p_group, coalesce(p_as_moderator, false) from who w
    where not exists (select 1 from public.board_members m where m.board_id = p_board and m.profile_id = w.pid)
    on conflict do nothing returning profile_id)
  select array_agg(profile_id) into ids from added;
  perform private.notify(x, 'board_invite', p_board, null, null) from unnest(coalesce(ids, '{}')) x;
  return coalesce(array_length(ids, 1), 0);
end $$;

create or replace function public.board_invite_answer(p_invite uuid, p_accept boolean) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare i record;
begin
  select * into i from public.board_invites where id = p_invite and profile_id = auth.uid() and answered_at is null;
  if i.id is null then return null; end if;
  update public.board_invites set answered_at = now(), accepted = p_accept where id = p_invite;
  if p_accept then
    insert into public.board_members (board_id, profile_id, role, joined_via, brought_by, via_group, made_moderator_by, made_moderator_at)
    values (i.board_id, auth.uid(), case when i.as_moderator then 'moderator' else 'member' end,
            case when i.via_group is not null then 'group_invite' else 'invite' end, i.invited_by, i.via_group,
            case when i.as_moderator then i.invited_by end, case when i.as_moderator then now() end)
    on conflict do nothing;
  end if;
  return i.board_id;
end $$;

-- Moderators of a board can make another member of it a moderator (Tim, 5 Dec), or take that away.
create or replace function public.board_set_moderator(p_board uuid, p_profile uuid, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  update public.board_members set role = case when p_on then 'moderator' else 'member' end,
    made_moderator_by = case when p_on then auth.uid() else made_moderator_by end,
    made_moderator_at = case when p_on then now() else made_moderator_at end
  where board_id = p_board and profile_id = p_profile;
  if not found then raise exception 'not a member of this board'; end if;
end $$;

create or replace function public.board_leave(p_board uuid) returns void
language sql security definer set search_path to 'public' as $$
  delete from public.board_members where board_id = p_board and profile_id = auth.uid();
$$;

create or replace function public.board_members_list(p_board uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.in_board(p_board) then coalesce(jsonb_agg(jsonb_build_object('profile_id', p.id, 'handle', p.handle,
      'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'roles', p.roles, 'company', p.company,
      'avatar_path', p.avatar_path, 'moderator', m.role = 'moderator') order by m.role desc, lower(p.first_name)), '[]'::jsonb) end
  from public.board_members m join public.profiles p on p.id = m.profile_id
  where m.board_id = p_board and p.deleting_at is null;
$$;

-- ---------- posts and replies ----------
create or replace function public.board_view(p_board uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare b record;
begin
  select * into b from public.boards where id = p_board;
  if b.id is null then return null; end if;
  if not private.in_board(p_board) then
    return jsonb_build_object('id', b.id, 'name', b.name, 'description', b.description, 'member', false,
      'requested', exists (select 1 from public.board_requests r where r.board_id = b.id and r.profile_id = auth.uid() and r.decided_at is null));
  end if;
  update public.board_members set last_seen_at = now() where board_id = p_board and profile_id = auth.uid();
  return jsonb_build_object('id', b.id, 'name', b.name, 'description', b.description, 'rights_note', b.rights_note, 'member', true,
    'moderator', private.can_moderate(p_board),
    'members', (select count(*) from public.board_members where board_id = p_board),
    'requests', case when private.can_moderate(p_board) then (select count(*) from public.board_requests where board_id = p_board and decided_at is null) end,
    'reports', case when private.can_moderate(p_board) then (select count(*) from public.board_reports r join public.board_posts p on p.id = r.post_id
                                                              where p.board_id = p_board and r.resolved_at is null) end);
end $$;

create or replace function public.board_posts_page(p_board uuid, p_kind text default null, after_at timestamptz default null, after_id uuid default null, lim int default 30)
returns jsonb
language sql stable security definer set search_path to 'public' as $$
  with page as (
    select p.* from public.board_posts p
    where private.in_board(p_board) and p.board_id = p_board and (p.hidden_at is null or private.can_moderate(p_board))
      and (p_kind is null or p.kind = p_kind)
      and (after_at is null or (p.created_at, p.id) < (after_at, after_id))
    order by p.created_at desc, p.id desc limit least(greatest(coalesce(lim, 30), 1), 100) + 1)
  select jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'title', p.title, 'fields', p.fields, 'created_at', p.created_at,
        'hidden', p.hidden_at is not null, 'answered', p.answer_reply is not null,
        'replies', (select count(*) from public.board_replies r where r.post_id = p.id and r.hidden_at is null),
        'author', jsonb_build_object('id', a.id, 'handle', a.handle, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
                                     'roles', a.roles, 'company', a.company, 'avatar_path', a.avatar_path))
        order by p.created_at desc, p.id desc)
      from (select * from page order by created_at desc, id desc limit least(greatest(coalesce(lim, 30), 1), 100)) p
      left join public.profiles a on a.id = p.author), '[]'::jsonb),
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
    'hidden', p.hidden_at is not null, 'answer_reply', p.answer_reply,
    'mine', p.author = auth.uid(), 'moderator', mod,
    'following', exists (select 1 from public.board_follows f where f.post_id = p.id and f.profile_id = auth.uid()),
    'author', (select jsonb_build_object('id', a.id, 'handle', a.handle, 'name', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')),
               'roles', a.roles, 'company', a.company, 'avatar_path', a.avatar_path) from public.profiles a where a.id = p.author),
    'replies', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'body', case when r.hidden_at is null or mod then r.body end,
        'hidden', r.hidden_at is not null, 'created_at', r.created_at, 'mine', r.author = auth.uid(),
        'useful', (select count(*) from public.board_useful u where u.reply_id = r.id),
        'i_found_useful', exists (select 1 from public.board_useful u where u.reply_id = r.id and u.profile_id = auth.uid()),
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
  -- keep only the boxes each kind has, as short text
  select coalesce(jsonb_object_agg(k, left(trim(v), 200)) filter (where nullif(trim(v), '') is not null), '{}'::jsonb) into f
  from jsonb_each_text(coalesce(p_fields, '{}'::jsonb)) e(k, v)
  where (p_kind = 'rights' and k in ('song', 'artist', 'writers', 'territory', 'use'))
     or (p_kind = 'brief' and k in ('deadline', 'budget'));
  insert into public.board_posts (board_id, author, kind, title, body, fields) values (p_board, auth.uid(), p_kind, trim(p_title), coalesce(p_body, ''), f)
  returning id into pid;
  insert into public.board_follows (post_id, profile_id) values (pid, auth.uid()) on conflict do nothing;
  perform private.board_record_mentions(p_body, p_board, pid, null);
  return pid;
end $$;

create or replace function public.board_reply_create(p_post uuid, p_body text) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare rid uuid; b uuid;
begin
  b := private.board_of_post(p_post);
  if b is null or not exists (select 1 from public.board_members where board_id = b and profile_id = auth.uid()) then raise exception 'not a member of this board'; end if;
  if exists (select 1 from public.board_posts where id = p_post and hidden_at is not null) then raise exception 'this post is hidden'; end if;
  insert into public.board_replies (post_id, author, body) values (p_post, auth.uid(), p_body) returning id into rid;
  perform private.board_record_mentions(p_body, b, p_post, rid);
  -- everyone following the post hears about the reply; anyone mentioned in it already got a mention note instead
  perform private.notify(f.profile_id, 'board_reply', b, p_post, rid)
  from public.board_follows f where f.post_id = p_post
    and not exists (select 1 from public.board_mentions bm where bm.reply_id = rid and bm.profile_id = f.profile_id);
  insert into public.board_follows (post_id, profile_id) values (p_post, auth.uid()) on conflict do nothing;
  return rid;
end $$;

-- The person who asked marks one reply as the answer (moderators can too). p_reply null clears it.
create or replace function public.board_mark_answer(p_post uuid, p_reply uuid) returns void
language plpgsql security definer set search_path to 'public' as $$
declare p record; who uuid;
begin
  select * into p from public.board_posts where id = p_post;
  if p.id is null or not (p.author = auth.uid() or private.can_moderate(p.board_id)) then raise exception 'not allowed'; end if;
  if p_reply is not null and not exists (select 1 from public.board_replies where id = p_reply and post_id = p_post and hidden_at is null) then
    raise exception 'not a reply to this post'; end if;
  update public.board_posts set answer_reply = p_reply where id = p_post;
  if p_reply is not null then
    select author into who from public.board_replies where id = p_reply;
    perform private.notify(who, 'board_answer', p.board_id, p_post, p_reply);
  end if;
end $$;

create or replace function public.board_mark_useful(p_reply uuid, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
declare b uuid;
begin
  select private.board_of_post(post_id) into b from public.board_replies where id = p_reply and author is distinct from auth.uid();
  if b is null or not exists (select 1 from public.board_members where board_id = b and profile_id = auth.uid()) then raise exception 'not allowed'; end if;
  if p_on then insert into public.board_useful (reply_id, profile_id) values (p_reply, auth.uid()) on conflict do nothing;
  else delete from public.board_useful where reply_id = p_reply and profile_id = auth.uid(); end if;
end $$;

create or replace function public.board_follow_post(p_post uuid, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.in_board(private.board_of_post(p_post)) then raise exception 'not allowed'; end if;
  if p_on then insert into public.board_follows (post_id, profile_id) values (p_post, auth.uid()) on conflict do nothing;
  else delete from public.board_follows where post_id = p_post and profile_id = auth.uid(); end if;
end $$;

-- People who can be @mentioned in a board: its members, and any business (Tim, 5 Dec)
create or replace function public.board_mention_search(p_board uuid, q text) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.in_board(p_board) and length(trim(coalesce(q, ''))) > 0 then jsonb_build_object(
    'people', coalesce((select jsonb_agg(x) from (select jsonb_build_object('id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')),
        'sub', concat_ws(' · ', nullif(p.roles, ''), nullif(p.company, ''))) x
      from public.board_members m join public.profiles p on p.id = m.profile_id
      where m.board_id = p_board and p.id <> auth.uid() and p.deleting_at is null
        and (trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) || ' ' || p.handle || ' ' || coalesce(p.aka, '')) ilike '%' || trim(q) || '%'
      order by lower(p.first_name) limit 6) s), '[]'::jsonb),
    'businesses', coalesce((select jsonb_agg(x) from (select jsonb_build_object('id', b.id, 'name', b.name) x
      from public.businesses b where b.name ilike '%' || trim(q) || '%' order by length(b.name), lower(b.name) limit 4) s), '[]'::jsonb)) end;
$$;

-- ---------- moderation ----------
create or replace function public.board_hide(p_post uuid, p_reply uuid, p_hide boolean, p_reason text default null) returns void
language plpgsql security definer set search_path to 'public' as $$
begin
  if not private.can_moderate(private.board_of_post(p_post)) then raise exception 'not allowed'; end if;
  if p_reply is null then
    update public.board_posts set hidden_at = case when p_hide then now() end, hidden_by = case when p_hide then auth.uid() end,
      hidden_reason = case when p_hide then nullif(trim(p_reason), '') end where id = p_post;
  else
    update public.board_replies set hidden_at = case when p_hide then now() end, hidden_by = case when p_hide then auth.uid() end
    where id = p_reply and post_id = p_post;
    if p_hide then update public.board_posts set answer_reply = null where id = p_post and answer_reply = p_reply; end if;
  end if;
  update public.board_reports set resolved_at = now(), resolved_by = auth.uid(), outcome = case when p_hide then 'hidden' else 'kept' end
  where post_id = p_post and reply_id is not distinct from p_reply and resolved_at is null;
end $$;

create or replace function public.board_report(p_post uuid, p_reply uuid, p_reason text) returns void
language plpgsql security definer set search_path to 'public' as $$
declare b uuid := private.board_of_post(p_post);
begin
  if b is null or not exists (select 1 from public.board_members where board_id = b and profile_id = auth.uid()) then raise exception 'not allowed'; end if;
  insert into public.board_reports (post_id, reply_id, reporter, reason) values (p_post, p_reply, auth.uid(), nullif(trim(p_reason), ''));
  perform private.notify(m.profile_id, 'board_report', b, p_post, p_reply)
  from public.board_members m where m.board_id = b and m.role = 'moderator';
end $$;

create or replace function public.board_reports_list(p_board uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.can_moderate(p_board) then coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'post_id', r.post_id, 'reply_id', r.reply_id,
      'reason', r.reason, 'created_at', r.created_at, 'title', p.title,
      'text', coalesce((select left(x.body, 300) from public.board_replies x where x.id = r.reply_id), left(p.body, 300)),
      'reporter', (select trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')) from public.profiles a where a.id = r.reporter))
      order by r.created_at), '[]'::jsonb) end
  from public.board_reports r join public.board_posts p on p.id = r.post_id
  where p.board_id = p_board and r.resolved_at is null;
$$;

-- ---------- notifications ----------
create or replace function public.my_notifications(lim int default 40) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'created_at', n.created_at, 'seen', n.seen_at is not null,
      'board_id', n.board_id, 'board', b.name, 'post_id', n.post_id, 'post', p.title, 'reply_id', n.reply_id,
      'actor', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')), 'actor_handle', a.handle)
      order by n.created_at desc), '[]'::jsonb)
  from (select * from public.notifications where profile_id = auth.uid() order by created_at desc limit least(greatest(coalesce(lim, 40), 1), 100)) n
  left join public.boards b on b.id = n.board_id left join public.board_posts p on p.id = n.post_id
  left join public.profiles a on a.id = n.actor;
$$;
create or replace function public.my_notification_count() returns int
language sql stable security definer set search_path to 'public' as $$
  select count(*)::int from public.notifications where profile_id = auth.uid() and seen_at is null;
$$;
create or replace function public.notifications_seen() returns void
language sql security definer set search_path to 'public' as $$
  update public.notifications set seen_at = now() where profile_id = auth.uid() and seen_at is null;
$$;

-- ---------- grants ----------
revoke all on function private.has_role(uuid, text), private.is_staff(), private.in_board(uuid), private.can_moderate(uuid),
  private.board_of_post(uuid), private.notify(uuid, text, uuid, uuid, uuid), private.board_record_mentions(text, uuid, uuid, uuid)
  from public, anon;
grant execute on function private.has_role(uuid, text), private.is_staff(), private.in_board(uuid), private.can_moderate(uuid),
  private.board_of_post(uuid) to authenticated;
revoke all on function private.notify(uuid, text, uuid, uuid, uuid), private.board_record_mentions(text, uuid, uuid, uuid) from authenticated;

revoke all on function public.admin_member_roles(text), public.admin_set_role(uuid, text, boolean), public.can_create_board(), public.my_boards(),
  public.board_create(text, text, boolean), public.board_update(uuid, text, text, boolean), public.board_request_join(uuid, text),
  public.board_requests(uuid), public.board_decide(uuid, boolean), public.board_invite(uuid, uuid[], uuid, boolean),
  public.board_invite_answer(uuid, boolean), public.board_set_moderator(uuid, uuid, boolean), public.board_leave(uuid),
  public.board_members_list(uuid), public.board_view(uuid), public.board_posts_page(uuid, text, timestamptz, uuid, int), public.board_post(uuid),
  public.board_post_create(uuid, text, text, text, jsonb), public.board_reply_create(uuid, text), public.board_mark_answer(uuid, uuid),
  public.board_mark_useful(uuid, boolean), public.board_follow_post(uuid, boolean), public.board_mention_search(uuid, text),
  public.board_hide(uuid, uuid, boolean, text), public.board_report(uuid, uuid, text), public.board_reports_list(uuid),
  public.my_notifications(int), public.my_notification_count(), public.notifications_seen() from public, anon;
grant execute on function public.admin_member_roles(text), public.admin_set_role(uuid, text, boolean), public.can_create_board(), public.my_boards(),
  public.board_create(text, text, boolean), public.board_update(uuid, text, text, boolean), public.board_request_join(uuid, text),
  public.board_requests(uuid), public.board_decide(uuid, boolean), public.board_invite(uuid, uuid[], uuid, boolean),
  public.board_invite_answer(uuid, boolean), public.board_set_moderator(uuid, uuid, boolean), public.board_leave(uuid),
  public.board_members_list(uuid), public.board_view(uuid), public.board_posts_page(uuid, text, timestamptz, uuid, int), public.board_post(uuid),
  public.board_post_create(uuid, text, text, text, jsonb), public.board_reply_create(uuid, text), public.board_mark_answer(uuid, uuid),
  public.board_mark_useful(uuid, boolean), public.board_follow_post(uuid, boolean), public.board_mention_search(uuid, text),
  public.board_hide(uuid, uuid, boolean, text), public.board_report(uuid, uuid, text), public.board_reports_list(uuid),
  public.my_notifications(int), public.my_notification_count(), public.notifications_seen() to authenticated;
