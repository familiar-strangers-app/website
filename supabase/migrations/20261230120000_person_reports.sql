-- A member can report another, and the app owner reads the reports (new look, ticket 58 part 3, the database).
--
-- The words used here: Ana reports Kit. Kit isn't told, and nothing changes for Kit.
--
--   * private.person_reports: one row for each report. No member, business or staff admin reads it: only the calls below do.
--
-- For signed-in members
--   * member_report(id, member, reason, note): {"state": "sent"}. The app makes the id, one for each send, so a send tried
--     again is one report and the same answer. The same id with another person, reason or note is refused, and what was
--     stored stays. An id counts for the member who sent it alone: the same one from somebody else is their own report. Reasons: unwanted, unsafe, pretending, other. The note may be empty, and is refused when
--     it is longer than 2,000 characters. Whom you can report is whom you can block (member_block).
--     Refused: 'not allowed' (42501), 'no such member' (P0002), 'no id', 'bad reason', 'note too long' and
--     'already used' (22023).
--
-- For the app owner, in App admin: each asks private.admin_can('reports'), which no kind has by name (super has '*')
--   * admin_reports_page(status, sort, dir, limit, offset): {"rows": [{"id", "about", "reason", "from", "sent_at",
--     "status": "open" | "done", "new"}], "total", "counts": {"open", "done", "all"}}. status: open, done, all.
--     sort: about, reason, from, sent_at, status. A former member's name is '', which the app shows as "a former member".
--   * admin_report_open(id): that row, with note, about_id, about_line ("DJ · Auckland"), avatar_path, about_first,
--     from_first, reported (how many reports about them, this one too) and blocked_by (how many different people have
--     blocked them, ended blocks counted). A report is new until it is first opened; one marked done unopened isn't new either. 'no such report' (P0002).
--   * admin_report_done(id): {"state": "done"}. Again on one that is done: the same answer, and its time stays.
--   * admin_reports_open_count(): the number beside Reports in the menu; null for anyone else.
-- The first three write one line each in the admin log (page reports, thing report), with ids and plain facts only.
--
-- Adds only. Safe to run twice.

-- ---------- 1. the store ----------
create table if not exists private.person_reports (
  id uuid primary key default gen_random_uuid(),
  send_id uuid not null,                                   -- made by the app, one for each send
  reporter uuid not null references public.profiles(id) on delete cascade,
  about uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (reason in ('unwanted', 'unsafe', 'pretending', 'other')),
  note text check (char_length(note) between 1 and 2000),
  sent_at timestamptz not null default clock_timestamp(),
  first_opened_at timestamptz,                             -- null while it is new
  done_at timestamptz,                                     -- null while it is open
  constraint person_reports_two check (reporter <> about)
);
create unique index if not exists person_reports_send_idx on private.person_reports (reporter, send_id);
create index if not exists person_reports_about_idx on private.person_reports (about);
revoke all on private.person_reports from public, anon, authenticated;
comment on table private.person_reports is 'Reports one member makes about another: who, about whom, why, their note, and when it was sent, first opened and done. For the app owner only, through the admin_report functions.';

comment on table private.person_blocks is 'Who blocked whom, when, and when it ended: a new row for each block. For the people who run the app. Whether a block holds is asked through private.person_blocked, or as a set through private.blocks_of and private.blockers_of; also read for the blocker''s own list, and counted for the app owner in public.admin_report_open.';

-- When an account is deleted. These two rows are the one place that says it.
insert into private.former_member_rules (tbl, col, action, why) values
  ('private.person_reports', 'about', 'delete', 'the reports about them'),
  ('private.person_reports', 'reporter', 'keep', 'that someone was reported, why and when; the name is gone from the profile')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 2. a member sends one ----------
create or replace function public.member_report(p_id uuid, p_member uuid, p_reason text, p_note text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); words text := nullif(btrim(p_note, E' \t\r\n'), '');
begin
  if uid is null or private.is_going(uid) or private.is_backoffice(uid) then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_member is null or p_member = uid or private.is_going(p_member) or private.is_backoffice(p_member) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  if p_id is null then raise exception 'no id' using errcode = '22023'; end if;
  if p_reason is null or p_reason not in ('unwanted', 'unsafe', 'pretending', 'other') then raise exception 'bad reason' using errcode = '22023'; end if;
  if char_length(words) > 2000 then raise exception 'note too long' using errcode = '22023'; end if;
  insert into private.person_reports (send_id, reporter, about, reason, note) values (p_id, uid, p_member, p_reason, words)
  on conflict (reporter, send_id) do nothing;
  -- an id used before: sent only when it is the same send tried again
  if not found and not exists (select 1 from private.person_reports x where x.reporter = uid and x.send_id = p_id
      and x.about = p_member and x.reason = p_reason and x.note is not distinct from words) then
    raise exception 'already used' using errcode = '22023';
  end if;
  return jsonb_build_object('state', 'sent');
end $$;

-- ---------- 3. the app owner reads them ----------
create or replace function public.admin_reports_page(p_status text default 'open', p_sort text default 'sent_at', p_dir text default 'desc',
  p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare st text := coalesce(p_status, 'open'); srt text := coalesce(p_sort, 'sent_at'); dsc boolean := private.admin_desc(p_dir);
  lim int := least(greatest(coalesce(p_limit, 50), 1), 200); off_ int := greatest(coalesce(p_offset, 0), 0); r jsonb;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  if st not in ('open', 'done', 'all') then raise exception 'bad status'; end if;
  if srt not in ('about', 'reason', 'from', 'sent_at', 'status') then raise exception 'bad sort'; end if;
  with filt as (
    select x.id, x.reason, x.sent_at, x.done_at is null as is_open, x.first_opened_at is null and x.done_at is null as is_new,
      trim(concat_ws(' ', a.first_name, a.last_name)) as about, trim(concat_ws(' ', f.first_name, f.last_name)) as sender
    from private.person_reports x join public.profiles a on a.id = x.about join public.profiles f on f.id = x.reporter
    where st = 'all' or (x.done_at is null) = (st = 'open')),
  keyed as (
    select filt.*, case srt when 'about' then lower(about) when 'from' then lower(sender)
        when 'reason' then array_position(array['unwanted', 'unsafe', 'pretending', 'other'], reason)::text
        when 'status' then case when is_new then '2' when is_open then '1' else '0' end
        else to_char(sent_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k from filt),
  pg as (
    select * from (select keyed.*, row_number() over (order by case when dsc then k end desc, case when not dsc then k end, sent_at desc, id) as ord from keyed) n
    where ord > off_ and ord <= off_::bigint + lim)
  select jsonb_build_object(
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'about', about, 'reason', reason, 'from', sender, 'sent_at', sent_at,
        'status', case when is_open then 'open' else 'done' end, 'new', is_new) order by ord) from pg), '[]'::jsonb),
    'total', (select count(*) from filt),
    'counts', (select jsonb_build_object('open', count(*) filter (where done_at is null), 'done', count(done_at), 'all', count(*)) from private.person_reports)) into r;
  perform private.admin_log('admin_reports_page', 'opened', 'reports', 'report', null, jsonb_build_object('status', st));
  return r;
end $$;

create or replace function public.admin_report_open(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  update private.person_reports set first_opened_at = clock_timestamp() where id = p_id and first_opened_at is null;
  select jsonb_build_object('id', x.id, 'about', trim(concat_ws(' ', a.first_name, a.last_name)), 'reason', x.reason,
      'from', trim(concat_ws(' ', f.first_name, f.last_name)), 'sent_at', x.sent_at,
      'status', case when x.done_at is null then 'open' else 'done' end, 'new', false, 'note', x.note, 'about_id', x.about,
      'about_line', concat_ws(' · ', nullif(trim(a.roles), ''), nullif(trim(a.city), '')), 'avatar_path', a.avatar_path,
      'from_first', f.first_name, 'about_first', a.first_name,
      'reported', (select count(*) from private.person_reports y where y.about = x.about),
      'blocked_by', (select count(distinct b.blocker) from private.person_blocks b where b.blocked = x.about)) into r
  from private.person_reports x join public.profiles a on a.id = x.about join public.profiles f on f.id = x.reporter
  where x.id = p_id;
  if r is null then raise exception 'no such report' using errcode = 'P0002'; end if;
  perform private.admin_log('admin_report_open', 'opened', 'reports', 'report', p_id::text, '{}'::jsonb);
  return r;
end $$;

create or replace function public.admin_report_done(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare changed boolean;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  update private.person_reports set done_at = clock_timestamp() where id = p_id and done_at is null;
  changed := found;
  if not changed and not exists (select 1 from private.person_reports where id = p_id) then
    raise exception 'no such report' using errcode = 'P0002';
  end if;
  perform private.admin_log('admin_report_done', 'changed', 'reports', 'report', p_id::text, jsonb_build_object('already', not changed));
  return jsonb_build_object('state', 'done');
end $$;

-- a number and nobody's name, so it writes no line
create or replace function public.admin_reports_open_count() returns integer
language sql stable security definer set search_path = '' as $$
  select case when private.admin_can('reports') then (select count(*)::integer from private.person_reports where done_at is null) end;
$$;

-- ---------- 4. who may call what ----------
revoke all on function public.member_report(uuid, uuid, text, text), public.admin_reports_page(text, text, text, integer, integer),
  public.admin_report_open(uuid), public.admin_report_done(uuid), public.admin_reports_open_count() from public, anon;
grant execute on function public.member_report(uuid, uuid, text, text), public.admin_reports_page(text, text, text, integer, integer),
  public.admin_report_open(uuid), public.admin_report_done(uuid), public.admin_reports_open_count() to authenticated;
