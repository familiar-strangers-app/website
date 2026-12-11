-- Batch C, part 2 (6 Dec 2026): boards that belong to a business, and the business inbox.
--
-- Tim's decisions (6 Dec):
-- * A board can belong to a business. Only a moderator of the board who is also an admin of that
--   business can set it. A business page lists only its public boards.
-- * @mentioning a business on a board alerts the business's admins: each gets a note in Updates, and
--   the mention lands in the business inbox (admins only). Admins can mark an item handled and add a
--   note for the other admins; whatever one admin does shows for all, with their name and when.
--   Later the inbox takes other things sent to a business (a licence request, say).
-- * A mention on a private board the admins aren't in shows who, which board and a short excerpt only.
-- * When none of a business's admins are on the board, the writer is warned before posting.

-- 1. Boards that belong to a business
alter table public.boards add column if not exists business_id uuid references public.businesses(id) on delete set null;
create index if not exists boards_business_id_idx on public.boards (business_id);

create or replace function private.is_biz_admin(biz uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.business_members where business_id = biz and profile_id = (select auth.uid()) and role = 'admin');
$$;

create or replace function public.board_set_business(p_board uuid, p_business uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare cur uuid;
begin
  if not private.can_moderate(p_board) then raise exception 'not a moderator of this board'; end if;
  select business_id into cur from public.boards where id = p_board;
  if p_business is not null and not private.is_biz_admin(p_business) then raise exception 'not an admin of that business'; end if;
  -- taking a board off a business: an admin of that business, or staff
  if p_business is null and cur is not null and not (private.is_biz_admin(cur) or private.is_staff()) then
    raise exception 'not an admin of that business';
  end if;
  update public.boards set business_id = p_business where id = p_board;
end $$;

-- Businesses you admin, for the board form's "Belongs to" choice
create or replace function public.my_admin_businesses()
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle) order by b.name), '[]'::jsonb)
  from public.business_members m join public.businesses b on b.id = m.business_id
  where m.profile_id = (select auth.uid()) and m.role = 'admin';
$$;

-- A business's public boards, for its page
create or replace function public.business_boards(p_business uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'description', b.description,
      'members', (select count(*) from public.board_members m where m.board_id = b.id),
      'member', exists (select 1 from public.board_members m where m.board_id = b.id and m.profile_id = (select auth.uid())),
      'tags', private.board_tags_of(b.id)) order by b.name), '[]'::jsonb)
  from public.boards b
  where b.business_id = p_business and b.visibility = 'public' and b.archived_at is null
    and exists (select 1 from public.profiles where id = (select auth.uid()));
$$;

-- board_view also says which business a board belongs to
create or replace function public.board_view(p_board uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare b record; inv boolean; biz jsonb;
begin
  select * into b from public.boards where id = p_board;
  if b.id is null then return null; end if;
  biz := (select jsonb_build_object('id', x.id, 'name', x.name, 'handle', x.handle, 'admin', private.is_biz_admin(x.id))
          from public.businesses x where x.id = b.business_id);
  if not private.in_board(p_board) then
    inv := exists (select 1 from public.board_invites i where i.board_id = b.id and i.profile_id = auth.uid() and i.answered_at is null);
    if b.visibility = 'private' and not inv then return null; end if;
    return jsonb_build_object('id', b.id, 'name', b.name, 'description', b.description, 'member', false, 'visibility', b.visibility,
      'tags', private.board_tags_of(b.id), 'invited', inv, 'business', biz,
      'requested', exists (select 1 from public.board_requests r where r.board_id = b.id and r.profile_id = auth.uid() and r.decided_at is null));
  end if;
  update public.board_members set last_seen_at = now() where board_id = p_board and profile_id = auth.uid();
  return jsonb_build_object('id', b.id, 'name', b.name, 'description', b.description, 'rights_note', b.rights_note, 'member', true,
    'visibility', b.visibility, 'tags', private.board_tags_of(b.id), 'business', biz,
    'moderator', private.can_moderate(p_board),
    'members', (select count(*) from public.board_members where board_id = p_board),
    'requests', case when private.can_moderate(p_board) then (select count(*) from public.board_requests where board_id = p_board and decided_at is null) end,
    'reports', case when private.can_moderate(p_board) then (select count(*) from public.board_reports r join public.board_posts p on p.id = r.post_id
                                                              where p.board_id = p_board and r.resolved_at is null) end);
end $function$;

-- 2. The business inbox (functions only: no table grants)
create table if not exists public.business_inbox (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  kind text not null default 'board_mention' check (kind in ('board_mention')),
  board_id uuid references public.boards(id) on delete set null,
  post_id uuid references public.board_posts(id) on delete cascade,
  reply_id uuid references public.board_replies(id) on delete cascade,
  mention_id bigint references public.board_mentions(id) on delete set null,
  from_profile uuid references public.profiles(id) on delete set null,
  excerpt text,
  created_at timestamptz not null default now(),
  handled_at timestamptz,
  handled_by uuid references public.profiles(id) on delete set null
);
create index if not exists business_inbox_business_idx on public.business_inbox (business_id, created_at desc);
create index if not exists business_inbox_board_id_idx on public.business_inbox (board_id);
create index if not exists business_inbox_post_id_idx on public.business_inbox (post_id);
create index if not exists business_inbox_reply_id_idx on public.business_inbox (reply_id);
create index if not exists business_inbox_mention_id_idx on public.business_inbox (mention_id);
create index if not exists business_inbox_from_profile_idx on public.business_inbox (from_profile);
create index if not exists business_inbox_handled_by_idx on public.business_inbox (handled_by);
alter table public.business_inbox enable row level security;

create table if not exists public.business_inbox_notes (
  id bigint generated always as identity primary key,
  item_id uuid not null references public.business_inbox(id) on delete cascade,
  author uuid references public.profiles(id) on delete set null,
  body text not null check (length(trim(body)) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index if not exists business_inbox_notes_item_idx on public.business_inbox_notes (item_id, created_at);
create index if not exists business_inbox_notes_author_idx on public.business_inbox_notes (author);
alter table public.business_inbox_notes enable row level security;

-- Notes in Updates can point at a business (a mention of a business you admin)
alter table public.notifications add column if not exists business_id uuid references public.businesses(id) on delete cascade;
create index if not exists notifications_business_id_idx on public.notifications (business_id);
alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check check (kind = any (array['board_mention', 'board_reply', 'board_answer',
  'board_request', 'board_approved', 'board_invite', 'board_report', 'business_mention']));

-- Plain text for the excerpt: mentions become @Name, marks and extra spaces go
create or replace function private.plain_excerpt(t text, n integer default 240) returns text
language sql immutable set search_path = '' as $$
  select left(trim(regexp_replace(regexp_replace(regexp_replace(coalesce(t, ''),
    '@\[([^\]\n]{1,120})\]\([a-z]:[0-9a-f-]{36}\)', '@\1', 'g'), '[*_`>#]|^\s*-\s+', '', 'gn'), '\s+', ' ', 'g')), n);
$$;

-- Mentions: people as before; a business now also goes to its inbox, and each of its admins gets a note
create or replace function private.board_record_mentions(p_body text, p_board uuid, p_post uuid, p_reply uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare m text[]; mid bigint; a uuid;
begin
  for m in select regexp_matches(coalesce(p_body, ''), '@\[[^\]\n]{1,120}\]\(([mb]):([0-9a-f-]{36})\)', 'g') loop
    if m[1] = 'm' and exists (select 1 from public.board_members where board_id = p_board and profile_id = m[2]::uuid)
       and not exists (select 1 from public.board_mentions where post_id = p_post and reply_id is not distinct from p_reply and profile_id = m[2]::uuid) then
      insert into public.board_mentions (post_id, reply_id, by, profile_id) values (p_post, p_reply, auth.uid(), m[2]::uuid);
      perform private.notify(m[2]::uuid, 'board_mention', p_board, p_post, p_reply);
    elsif m[1] = 'b' and exists (select 1 from public.businesses where id = m[2]::uuid)
       and not exists (select 1 from public.board_mentions where post_id = p_post and reply_id is not distinct from p_reply and business_id = m[2]::uuid) then
      insert into public.board_mentions (post_id, reply_id, by, business_id) values (p_post, p_reply, auth.uid(), m[2]::uuid) returning id into mid;
      insert into public.business_inbox (business_id, kind, board_id, post_id, reply_id, mention_id, from_profile, excerpt)
      values (m[2]::uuid, 'board_mention', p_board, p_post, p_reply, mid, auth.uid(), private.plain_excerpt(p_body));
      for a in select profile_id from public.business_members where business_id = m[2]::uuid and role = 'admin' loop
        if a is distinct from auth.uid() then
          insert into public.notifications (profile_id, kind, board_id, post_id, reply_id, actor, business_id)
          values (a, 'business_mention', p_board, p_post, p_reply, auth.uid(), m[2]::uuid);
        end if;
      end loop;
    end if;
  end loop;
end $function$;

-- Before posting: which of these businesses have none of their admins on this board?
create or replace function public.board_mention_check(p_board uuid, p_businesses uuid[])
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name) order by b.name), '[]'::jsonb)
  from public.businesses b
  where b.id = any (coalesce(p_businesses, '{}'))
    and exists (select 1 from public.board_members m where m.board_id = p_board and m.profile_id = (select auth.uid()))
    and not exists (select 1 from public.business_members a join public.board_members m on m.profile_id = a.profile_id and m.board_id = p_board
                    where a.business_id = b.id and a.role = 'admin');
$$;

-- The inbox, for a business's admins
create or replace function public.business_inbox(p_business uuid, p_status text default 'new')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare uid uuid := (select auth.uid());
begin
  if not private.is_biz_admin(p_business) then raise exception 'admins only'; end if;
  return jsonb_build_object(
    'new', (select count(*) from public.business_inbox where business_id = p_business and handled_at is null),
    'handled', (select count(*) from public.business_inbox where business_id = p_business and handled_at is not null),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'kind', i.kind, 'created_at', i.created_at, 'excerpt', i.excerpt,
        'board_id', i.board_id, 'board', bd.name, 'post_id', i.post_id, 'reply_id', i.reply_id, 'post', p.title,
        'can_open', exists (select 1 from public.board_members m where m.board_id = i.board_id and m.profile_id = uid),
        'from', jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', f.handle),
        'handled_at', i.handled_at,
        'handled_by', case when i.handled_by is not null then jsonb_build_object('name', trim(coalesce(h.first_name, '') || ' ' || coalesce(h.last_name, '')), 'handle', h.handle) end,
        'notes', coalesce((select jsonb_agg(jsonb_build_object('body', n.body, 'created_at', n.created_at,
                    'by', trim(coalesce(na.first_name, '') || ' ' || coalesce(na.last_name, '')), 'handle', na.handle) order by n.created_at)
                  from public.business_inbox_notes n left join public.profiles na on na.id = n.author where n.item_id = i.id), '[]'::jsonb))
        order by i.created_at desc)
      from public.business_inbox i
      left join public.boards bd on bd.id = i.board_id
      left join public.board_posts p on p.id = i.post_id
      left join public.profiles f on f.id = i.from_profile
      left join public.profiles h on h.id = i.handled_by
      where i.business_id = p_business
        and (p_status = 'all' or (p_status = 'handled') = (i.handled_at is not null))), '[]'::jsonb));
end $$;

create or replace function public.business_inbox_handle(p_item uuid, p_on boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare biz uuid;
begin
  select business_id into biz from public.business_inbox where id = p_item;
  if biz is null or not private.is_biz_admin(biz) then raise exception 'admins only'; end if;
  update public.business_inbox set handled_at = case when p_on then now() end, handled_by = case when p_on then (select auth.uid()) end where id = p_item;
end $$;

create or replace function public.business_inbox_note(p_item uuid, p_body text)
returns void language plpgsql security definer set search_path = '' as $$
declare biz uuid;
begin
  select business_id into biz from public.business_inbox where id = p_item;
  if biz is null or not private.is_biz_admin(biz) then raise exception 'admins only'; end if;
  insert into public.business_inbox_notes (item_id, author, body) values (p_item, (select auth.uid()), trim(p_body));
end $$;

-- Updates: notes about a business say which one
create or replace function public.my_notifications(lim integer default 40)
returns jsonb language sql stable security definer set search_path to 'public' as $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'kind', n.kind, 'created_at', n.created_at, 'seen', n.seen_at is not null,
      'board_id', n.board_id, 'board', b.name, 'post_id', n.post_id, 'post', p.title, 'reply_id', n.reply_id, 'count', n.count,
      'others', coalesce(array_length(array_remove(n.others, n.actor), 1), 0),
      'actor', trim(coalesce(a.first_name, '') || ' ' || coalesce(a.last_name, '')), 'actor_handle', a.handle,
      'business_id', n.business_id, 'business', z.name, 'business_handle', z.handle)
      order by n.created_at desc), '[]'::jsonb)
  from (select * from public.notifications where profile_id = auth.uid() order by created_at desc limit least(greatest(coalesce(lim, 40), 1), 100)) n
  left join public.boards b on b.id = n.board_id left join public.board_posts p on p.id = n.post_id
  left join public.profiles a on a.id = n.actor left join public.businesses z on z.id = n.business_id;
$function$;

-- Who can call what
revoke all on function public.board_set_business(uuid, uuid), public.my_admin_businesses(), public.business_boards(uuid),
  public.board_mention_check(uuid, uuid[]), public.business_inbox(uuid, text), public.business_inbox_handle(uuid, boolean),
  public.business_inbox_note(uuid, text) from public, anon;
grant execute on function public.board_set_business(uuid, uuid), public.my_admin_businesses(), public.business_boards(uuid),
  public.board_mention_check(uuid, uuid[]), public.business_inbox(uuid, text), public.business_inbox_handle(uuid, boolean),
  public.business_inbox_note(uuid, text) to authenticated;
revoke all on function private.is_biz_admin(uuid), private.plain_excerpt(text, integer) from public, anon, authenticated;
