-- Sandbox members and businesses, part 1 (new look, ticket 133): who counts as real, and from when.
--
-- A sandbox is a member or business that is made up or for testing, so nothing of theirs counts as real use. Everyone
-- else is real. The start is the one moment real people start; it is empty until it is set. Someone's first moment is
-- when they start to count; a sandbox has none.
--
-- What it adds, all in private. Nobody but the database reads, writes or calls any of it, and nothing calls it yet:
--   * private.real_start: the start. The newest row is the one that holds.
--   * private.sandbox_marks: one row for each member or business set by hand, a sandbox or real, and when real the
--     first moment. The newest row for each is the one that holds. No row: the rules below decide.
--   * private.who_counts(members, businesses): who counts, with the first moment of each. Asked with nothing it gives
--     everyone, for a total: ask it once and join to it, never once for each row. All the rules are in it.
--   * private.counts_from(member, business): one member's or one business's first moment, or null for never.
--
-- A member: the newest row by hand wins. With none, someone who joined at the start or after counts from when they
-- joined; with no start, or before it, never. The office account never counts, whatever rows there are.
-- A business: every one of these holds, and its first moment is the latest of them.
--   * Whoever made it (created_by) counts. All a sandbox makes is a sandbox, whatever row the business has.
--   * It has been made, whether before the start or after.
--   * Its own newest row, if there is one, doesn't say sandbox. When that row says real, its moment has come too.
--   * With no maker, or the office account's: its own newest row decides, and with none its date against the start.
--   * An office (a business under a main page): its main page counts too. One with no maker, or the office account's,
--     and no row of its own needs only that, and counts from the later of its main page's moment and its own making.
--
-- Rows are only added. No role but the owner holds a grant; and a trigger refuses any update, and any delete but the
-- one that follows a business being removed. Which row is newest goes by id, counted up as rows go in, never by a
-- time, so two rows in one transaction still have an order.
-- When an account is deleted its profiles row stays, emptied, and so do these rows: the mark on the person, the marks
-- they set for others, and the start if they set it (private.former_member_rules, section 3). So a sandbox stays one,
-- with every business it made.
-- Nothing here runs when someone joins or is approved. Safe to run twice.

-- ---------- 1. the start ----------
create table if not exists private.real_start (
  id bigint generated always as identity primary key,
  starts_at timestamptz not null,
  set_by uuid references public.profiles (id),
  set_at timestamptz not null default clock_timestamp(),
  constraint real_start_not_ahead check (starts_at <= set_at)
);
create index if not exists real_start_set_by_idx on private.real_start (set_by);
comment on table private.real_start is 'The moment real people start. Rows are only ever added; the newest (highest id) holds. Empty: nobody counts unless a row in private.sandbox_marks says so.';
alter table private.real_start enable row level security;
revoke all on private.real_start from public, anon, authenticated;

-- ---------- 2. the marks set by hand ----------
create table if not exists private.sandbox_marks (
  id bigint generated always as identity primary key,
  profile_id uuid references public.profiles (id),
  business_id uuid references public.businesses (id) on delete cascade,
  sandbox boolean not null,
  first_moment timestamptz,
  set_by uuid references public.profiles (id),
  set_at timestamptz not null default clock_timestamp(),
  constraint sandbox_marks_one_subject check (num_nonnulls(profile_id, business_id) = 1),
  constraint sandbox_marks_moment_when_real check (sandbox = (first_moment is null)),
  constraint sandbox_marks_not_ahead check (first_moment <= set_at)
);
create index if not exists sandbox_marks_profile_idx on private.sandbox_marks (profile_id, id desc);
create index if not exists sandbox_marks_business_idx on private.sandbox_marks (business_id, id desc);
create index if not exists sandbox_marks_set_by_idx on private.sandbox_marks (set_by);
comment on table private.sandbox_marks is 'A member or a business set by hand: a sandbox, or real from first_moment. Rows are only ever added; the newest (highest id) for each holds. A business a sandbox made is a sandbox whatever its row says: ask private.who_counts, never this table.';
alter table private.sandbox_marks enable row level security;
revoke all on private.sandbox_marks from public, anon, authenticated;

-- For both tables. set_at is always the clock as the row goes in, so the two "not ahead" checks compare with now.
create or replace function private.sandbox_rows_stay() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if tg_op = 'INSERT' then
    new.set_at := clock_timestamp();
    return new;
  end if;
  -- a removed business takes its marks with it (on delete cascade): by then its own row is gone
  if tg_op = 'DELETE' and tg_table_name = 'sandbox_marks' then
    if old.business_id is not null and not exists (select 1 from public.businesses b where b.id = old.business_id) then
      return old;
    end if;
  end if;
  raise exception '% rows are only ever added', tg_table_name using errcode = '42501';
end $$;
revoke all on function private.sandbox_rows_stay() from public, anon, authenticated;
create or replace trigger sandbox_rows_stay before insert or update or delete on private.real_start
  for each row execute function private.sandbox_rows_stay();
create or replace trigger sandbox_rows_stay before insert or update or delete on private.sandbox_marks
  for each row execute function private.sandbox_rows_stay();

-- ---------- 3. when an account is deleted ----------
insert into private.former_member_rules (tbl, col, action, why) values
  ('private.sandbox_marks', 'profile_id', 'keep', 'sandbox or real: a test account must not turn real by being deleted'),
  ('private.sandbox_marks', 'set_by', 'keep', 'who marked someone else: that mark stays'),
  ('private.real_start', 'set_by', 'keep', 'who set the start: the start stays')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 4. who counts, and from when ----------
-- One row for each member and business that counts, with one of the two ids and its first moment; a sandbox has no row.
-- With no lists given: everyone. With either list: only those named. Plpgsql, so each call is planned for the lists it
-- was given.
-- greatest() and max() skip a null, so a missing moment never decides anything here: whether a rule holds is a column of
-- its own (holds) beside the moment it holds from (from_at), and one rule that doesn't hold ends it.
-- A business never counts from before it was made, whichever rule decides.
create or replace function private.who_counts(p_members uuid[] default null, p_businesses uuid[] default null)
returns table (member_id uuid, business_id uuid, first_moment timestamptz)
language plpgsql stable security definer set search_path to '' as $$
declare v_all boolean := p_members is null and p_businesses is null;
begin
  return query
  with recursive begins as (
    select s.starts_at from private.real_start s order by s.id desc limit 1
  ), member_mark as (
    select distinct on (k.profile_id) k.profile_id, k.first_moment
    from private.sandbox_marks k where k.profile_id is not null order by k.profile_id, k.id desc
  ), business_mark as (
    select distinct on (k.business_id) k.business_id, k.sandbox, k.first_moment
    from private.sandbox_marks k where k.business_id is not null order by k.business_id, k.id desc
  ), pages (asked, page) as (
    -- each business asked about, then its main page, and that one's if it has one. "union" keeps a pair once, so a page
    -- that points at itself, or pages in a circle, add nothing new the second time and the walk ends.
    select b.id, b.id from public.businesses b where v_all or b.id = any (p_businesses)
    union
    select g.asked, b.parent_id from pages g join public.businesses b on b.id = g.page where b.parent_id is not null
  ), people as (
    select p.id, p.backoffice,
      case when p.backoffice then null
           when k.profile_id is not null then k.first_moment   -- empty on a sandbox's row
           when p.created_at >= (select s.starts_at from begins s) then p.created_at end as from_at
    from (select a.id from public.profiles a where v_all
          union select unnest(p_members)
          union select b.created_by from pages g join public.businesses b on b.id = g.page) w
    join public.profiles p on p.id = w.id
    left join member_mark k on k.profile_id = p.id
  ), rules as (
    select g.asked,
      case when m.id is not null then m.from_at is not null and k.sandbox is not true
           when k.business_id is not null then not k.sandbox
           when b.parent_id is not null then true              -- waits for its main page, which has a line of its own
           else coalesce(b.created_at >= (select s.starts_at from begins s), false) end as holds,
      -- does this page say anything itself, or only wait for its main page? Pages in a circle that all wait never count
      m.id is not null or k.business_id is not null or b.parent_id is null as decides,
      greatest(b.created_at, m.from_at, k.first_moment) as from_at   -- never before it was made; no maker or no row: skipped
    from pages g
    join public.businesses b on b.id = g.page
    left join people m on m.id = b.created_by and not m.backoffice
    left join business_mark k on k.business_id = b.id
  )
  select p.id, null::uuid, p.from_at from people p
  where p.from_at is not null and (v_all or p.id = any (p_members))
  union all
  select null::uuid, r.asked, max(r.from_at) from rules r
  group by r.asked having bool_and(r.holds) and bool_or(r.decides);
end $$;
comment on function private.who_counts(uuid[], uuid[]) is 'Everyone who counts as real, with their first moment. Ask it once for a total and join to it. How a count uses it: tools/rollback_tests/sandbox_mark_checks.sql.';

-- One member or one business: counts_from(p_member => …) or counts_from(p_business => …). Null means never. Don't give
-- its answer to greatest() without checking it for null first.
create or replace function private.counts_from(p_member uuid default null, p_business uuid default null) returns timestamptz
language plpgsql stable security definer set search_path to '' as $$
begin
  if p_member is not null and p_business is not null then
    raise exception 'counts_from: ask about one member or one business' using errcode = '22023';
  end if;
  return (select w.first_moment from private.who_counts(array[p_member], array[p_business]) w);
end $$;

revoke all on function private.who_counts(uuid[], uuid[]), private.counts_from(uuid, uuid) from public, anon, authenticated;
