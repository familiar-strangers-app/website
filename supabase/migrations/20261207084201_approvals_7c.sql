-- 7c PR 4: the business inbox and a board's join requests as tables (canvas row "Approvals as tables (7 Dec)",
-- brief section 7). Two paged readers in the same shape as admin_signups_page: { counts, total, rows }, with paging,
-- sorting and search in the database. Nothing new is stored, and no member can read more than before:
--   * business_inbox_page: admins of the business only (as business_inbox). Chips Open / Done / All, a kind filter.
--     Each row is the same item business_inbox gives, built once by private.biz_inbox_item.
--   * board_requests_page: the board's moderators only (as board_requests). Chips Waiting / Approved / Turned down / All,
--     with who decided and when. board_requests only ever returned waiting requests.
-- business_inbox(p_business, p_status, p_kind) and board_requests(p_board) stay for app versions still open on old files.

-- board_requests had an index on (board_id, profile_id) for waiting requests only; decided ones are read too now.
create index if not exists board_requests_board_idx on public.board_requests (board_id, created_at desc);

-- One inbox item, as business_inbox returns it. Callers check the business admin first.
create or replace function private.biz_inbox_item(p_id uuid) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object(
    'id', i.id, 'kind', i.kind, 'created_at', i.created_at, 'excerpt', case when i.kind = 'wire_claim' then null else i.excerpt end,
    'board_id', i.board_id, 'board', bd.name, 'post_id', i.post_id, 'reply_id', i.reply_id, 'post', p.title,
    'can_open', exists (select 1 from public.board_members m where m.board_id = i.board_id and m.profile_id = (select auth.uid())),
    'from', jsonb_build_object('name', trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, '')), 'handle', f.handle,
              'roles', f.roles, 'company', f.company, 'city', f.city, 'avatar_path', f.avatar_path),
    'promo', case when i.promo_id is not null then jsonb_build_object('id', wp.id, 'title', wp.title) end,
    'note', case when i.note_id is not null then jsonb_build_object('body', wn.body, 'also_into_it', wn.also_into_it, 'track', wn.track,
              'track_label', (select x->>'label' from jsonb_array_elements(wp.blocks) with ordinality t(x, k)
                              where x->>'type' = 'track' order by k offset greatest(coalesce(wn.track, 0) - 1, 0) limit 1),
              'hidden', wn.hidden_at is not null) end,
    'claim', case when i.claim_id is not null then jsonb_build_object('id', wc.id, 'status', wc.status, 'address', ws.address,
              'inbox_proven', wc.inbox_proven_at is not null, 'consent', wc.consent,
              'promos', (select count(*) from public.wire_promos q where q.sender_id = wc.sender_id and q.business_id is null and q.state <> 'taken_down')) end,
    'handled_at', i.handled_at,
    'handled_by', case when i.handled_by is not null then jsonb_build_object('name', trim(coalesce(h.first_name, '') || ' ' || coalesce(h.last_name, '')), 'handle', h.handle) end,
    'notes', coalesce((select jsonb_agg(jsonb_build_object('body', n.body, 'created_at', n.created_at,
                'by', trim(coalesce(na.first_name, '') || ' ' || coalesce(na.last_name, '')), 'handle', na.handle) order by n.created_at)
              from public.business_inbox_notes n left join public.profiles na on na.id = n.author where n.item_id = i.id), '[]'::jsonb))
  from public.business_inbox i
  left join public.boards bd on bd.id = i.board_id
  left join public.board_posts p on p.id = i.post_id
  left join public.profiles f on f.id = i.from_profile
  left join public.profiles h on h.id = i.handled_by
  left join public.wire_promos wp on wp.id = i.promo_id
  left join public.wire_notes wn on wn.id = i.note_id
  left join public.wire_claims wc on wc.id = i.claim_id
  left join public.wire_senders ws on ws.id = wc.sender_id
  where i.id = p_id;
$$;
revoke all on function private.biz_inbox_item(uuid) from public, anon, authenticated;

-- Search covers who it's from, the words shown (never a hidden note), the board, the promo and a claim's address.
-- Sort: received (created_at), from, kind or status.
create or replace function public.business_inbox_page(p_business uuid, p_status text default 'open', p_kind text default null,
  p_q text default null, p_sort text default 'created_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  off int := greatest(coalesce(p_offset, 0), 0); st text := coalesce(p_status, 'open'); srt text := coalesce(p_sort, 'created_at'); r jsonb;
begin
  if not private.is_biz_admin(p_business) then raise exception 'admins only'; end if;
  if st not in ('open', 'done', 'all') then raise exception 'bad status'; end if;
  if p_kind is not null and p_kind not in ('board_mention', 'wire_note', 'wire_claim') then raise exception 'bad kind'; end if;
  if srt not in ('created_at', 'from', 'kind', 'status') then raise exception 'bad sort'; end if;
  with base as (
    select i.id, i.kind, i.created_at, i.handled_at, lower(trim(coalesce(f.first_name, '') || ' ' || coalesce(f.last_name, ''))) as from_name
    from public.business_inbox i
    left join public.profiles f on f.id = i.from_profile
    left join public.boards bd on bd.id = i.board_id
    left join public.wire_promos wp on wp.id = i.promo_id
    left join public.wire_notes wn on wn.id = i.note_id
    left join public.wire_claims wc on wc.id = i.claim_id
    left join public.wire_senders ws on ws.id = wc.sender_id
    where i.business_id = p_business
      and (pat is null or concat_ws(' ', f.first_name, f.last_name, f.handle, case when i.kind <> 'wire_claim' then i.excerpt end,
             bd.name, wp.title, case when wn.hidden_at is null then wn.body end, ws.address) ilike pat)),
  filt as (select b.* from base b where p_kind is null or b.kind = p_kind),
  shown as (
    select f.*, case srt when 'from' then f.from_name when 'kind' then f.kind
                         when 'status' then case when f.handled_at is null then '0' else '1' end
                         else to_char(f.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from filt f where st = 'all' or (st = 'done') = (f.handled_at is not null)),
  pg as (
    select * from (select s.*, row_number() over (order by case when dsc then s.k end desc nulls last, case when not dsc then s.k end asc nulls last,
        s.created_at desc, s.id) as ord from shown s) n
    where ord > off and ord <= off + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('open', count(*) filter (where handled_at is null), 'done', count(*) filter (where handled_at is not null), 'all', count(*)) from filt),
    'total', (select count(*) from shown),
    'kinds', (select coalesce(jsonb_object_agg(z.kind, z.n), '{}'::jsonb)
              from (select b.kind, count(*) as n from base b where st = 'all' or (st = 'done') = (b.handled_at is not null) group by b.kind) z),
    'rows', coalesce((select jsonb_agg(private.biz_inbox_item(x.id) order by x.ord) from pg x), '[]'::jsonb)) into r;
  return r;
end $$;

-- A board's join requests, with who decided and when. Search covers the person and their note.
-- Sort: asked (created_at), name, city, status or decided (decided_at).
create or replace function public.board_requests_page(p_board uuid, p_status text default 'waiting', p_q text default null,
  p_sort text default 'created_at', p_dir text default 'desc', p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer set search_path to '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  off int := greatest(coalesce(p_offset, 0), 0); st text := coalesce(p_status, 'waiting'); srt text := coalesce(p_sort, 'created_at'); r jsonb;
begin
  if not private.can_moderate(p_board) then raise exception 'not allowed'; end if;
  if st not in ('waiting', 'approved', 'turned_down', 'all') then raise exception 'bad status'; end if;
  if srt not in ('created_at', 'name', 'city', 'status', 'decided_at') then raise exception 'bad sort'; end if;
  with base as (
    select r.id, r.note, r.created_at, r.decided_at, r.decided_by, r.profile_id,
      case when r.decided_at is null then 'waiting' when r.approved then 'approved' else 'turned_down' end as status,
      p.handle, p.first_name, p.last_name, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name,
      p.roles, p.company, p.city, p.avatar_path
    from public.board_requests r join public.profiles p on p.id = r.profile_id and p.deleting_at is null
    where r.board_id = p_board
      and (pat is null or concat_ws(' ', p.first_name, p.last_name, p.handle, p.roles, p.company, p.city, r.note) ilike pat)),
  shown as (
    select b.*, case srt when 'name' then lower(b.name) when 'city' then lower(coalesce(b.city, '')) when 'status' then b.status
                         when 'decided_at' then to_char(b.decided_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US')
                         else to_char(b.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from base b where st = 'all' or b.status = st),
  pg as (
    select * from (select s.*, row_number() over (order by case when dsc then s.k end desc nulls last, case when not dsc then s.k end asc nulls last,
        s.created_at desc, s.id) as ord from shown s) n
    where ord > off and ord <= off + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('waiting', count(*) filter (where status = 'waiting'), 'approved', count(*) filter (where status = 'approved'),
                 'turned_down', count(*) filter (where status = 'turned_down'), 'all', count(*)) from base),
    'total', (select count(*) from shown),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'note', x.note, 'created_at', x.created_at, 'status', x.status, 'decided_at', x.decided_at,
        'decided_by', case when x.decided_by is not null then (select jsonb_build_object('name', trim(coalesce(d.first_name, '') || ' ' || coalesce(d.last_name, '')), 'handle', d.handle)
                                                               from public.profiles d where d.id = x.decided_by) end,
        'profile_id', x.profile_id, 'handle', x.handle, 'first_name', x.first_name, 'last_name', x.last_name, 'name', x.name,
        'roles', x.roles, 'company', x.company, 'city', x.city, 'avatar_path', x.avatar_path,
        'member', exists (select 1 from public.board_members m where m.board_id = p_board and m.profile_id = x.profile_id))
      order by x.ord) from pg x), '[]'::jsonb)) into r;
  return r;
end $$;

revoke all on function public.business_inbox_page(uuid, text, text, text, text, text, int, int),
  public.board_requests_page(uuid, text, text, text, text, int, int) from public, anon;
grant execute on function public.business_inbox_page(uuid, text, text, text, text, text, int, int),
  public.board_requests_page(uuid, text, text, text, text, int, int) to authenticated;
