-- A count for each member, each day (new look, ticket 128, part 1): how the app is used, for App admin's Adoption pages.
--
-- What it adds. Nobody but the database reads, writes or calls any of it; no screen shows it yet.
--   * private.app_day(moment) and private.app_day_start(day): the one day all counting uses, Pacific/Auckland. New-look
--     125's counts for a business use the same two.
--   * private.daily_counts: member, day, activity, device, and two numbers. Never which card, event, board, wire, person
--     or business: nothing here says.
--   * private.daily_count_days: the days that have been counted, a day nobody did anything on included.
--   * private.adoption_settings: how many percent of people are super users (10).
--   * private.daily_things(from, to): what members did on those days, one row each, from the rows the doing made.
--   * private.day_rows(from, to): those added up, as private.daily_counts would hold them.
--   * private.count_days(): the job, "daily-counts", 12:33 UTC each day. Auckland's day has ended by then all year (11:00
--     UTC in summer, 12:00 in winter).
--   * private.count_days_again(from, to): counts days that were counted before again, after a mark or the start was set.
--     New-look 133 part 2 calls it.
--   * private.member_counts(member): one person's numbers, for new-look 126's page about one person.
-- and private.activity_rollup leaves sandboxes out, uses the same day, and waits for this job before it deletes.
--
-- THE TWO NUMBERS. times: how many times. counted: the same, without what was done with a person or a business that didn't
-- count as real (private.who_counts) at that moment, as things stood when the day was counted. A row says nothing about
-- its own member: a sandbox's rows are stored like anyone's, both numbers. So whoever reads the rows for a total, a list
-- or an average
--   1. joins private.who_counts() on the member, asked once, and leaves out whoever has no row there;
--   2. takes the days from private.app_day(first_moment) on;
--   3. adds up counted, never times;
--   4. leaves out accounts being deleted (profiles.deleting_at); the office account and former members have no rows. An
--      account being deleted keeps its rows until it is gone, so they are there if its owner stops the deletion.
-- The totals here do all four: the nine in public.activity_monthly, private.activity_rollup, and the others' average in
-- private.member_counts. What a member did with somebody whose account is being deleted still counts for the member.
-- times is for a sandbox's own page.
-- A member's own first moment can fall in the middle of a day: if it is known when that day is counted, counted leaves out
-- what came before it. One picked later, for a day already counted, takes that day whole.
-- Who is in a thing, and who made it, is as in tools/rollback_tests/sandbox_mark_checks.sql, its header and section 8.
-- What was done in a thing that names nobody and no business counts from the start; with no start set, not at all.
-- When a mark or the start is set and somebody turns out to have been real earlier, private.count_days_again() puts counted
-- right, for them and for the people they did things with, on every day still held whose sources are still there. What
-- stays as it was: a thing whose row is gone (a deleted event's RSVPs); the monthly totals of finished months; and counted
-- for what others did with someone who is made a sandbox, since no number here is ever lowered.
--
-- THE NINE, and where each comes from. A row that is gone when its day is counted was never counted; once a day is
-- counted, a row deleted later changes nothing. All go back to the first member unless it says otherwise.
--   card_shared     card_shares, their own card; passing on someone else's isn't one. Rows stay.
--   connection      connections.accepted_at, once for each side. An accepted one with no accepted_at is left out. Ended
--                   and made again on another day: a new row, counted again.
--   contact_added   offline_contacts (typed in) and saved_contacts (a member saved). Not what a team imports or adds for a
--                   business (business_contacts), and not the one a disconnect saves (source 'disconnected'). Saved,
--                   taken out and saved again is the same row, counted on the first day; so one a disconnect saved, taken
--                   out and then saved on purpose isn't counted.
--   event_made      events, by whoever made them, not whoever has them now. A series is one, on the day the series was
--                   made: its nights are made by the app, and made anew when the series is changed.
--   rsvp            rsvps, going or maybe, on the day the row was made. A maybe that becomes going is the same row. A no
--                   that becomes a yes after its first day was counted is left out: the row doesn't say when it changed.
--   check_in        rsvps.checked_in_at, the guest's. The app has one time for each: checked in again on a later day, it
--                   is counted there too. New-look 119 part 1 gives check-ins a record of their own; then this reads that.
--   invite_sent     event_invites and guest_invites, one for each person, for whoever pressed. Since 4 and 7 Dec 2026.
--   board_post      board_posts and board_replies, hidden or not, for the author. Since 5 Dec 2026.
--   wire_reaction   wire_reactions, the newest press on each wire. One changed on a later day is counted there too; one
--                   taken back before its day was counted, not at all. Since 6 Dec 2026.
-- and used_app: visits, on the day each began, by its device. Since 4 Dec 2026, when the log began.
--
-- DEVICE. A visit has its own. The nine are under the device the member did most on that day; with no visit that day (a
-- card of theirs was scanned, someone at the door checked them in) or no device in the log, 'unknown'. So phone, desktop
-- and unknown add up to the whole. A day counted again keeps the device it had.
--
-- COUNTED AGAIN. Each run counts every day after the last one counted, and yesterday whatever happened. Each number is
-- only ever raised, so a day counted twice has the same rows, and one counted before a deletion keeps its number.
-- The nine in public.activity_monthly, for the months of the days just counted, are worked out from the rows. So a finished
-- month stays as it is when an account goes later, or a mark is set. The month still running is worked out again each
-- night: an account that goes, or starts to be deleted, in the same month as something it did takes that out of it.
--
-- 13 MONTHS. Rows and days older than that go, each run, after everything is counted. If the job stops, nothing is lost:
-- the next run starts where the last ended, and private.activity_rollup keeps the visits and activity of the days still
-- to be counted. It would have to be stopped for 13 months before that kept a row longer than usual.
-- Safe to run twice.

-- ---------- 1. the one day ----------
create or replace function private.app_day(p_at timestamptz) returns date
language sql immutable parallel safe set search_path to '' as $$
  select (p_at at time zone 'Pacific/Auckland')::date
$$;
comment on function private.app_day(timestamptz) is 'The day a moment is on, for all counting: Pacific/Auckland.';
create or replace function private.app_day_start(p_day date) returns timestamptz
language sql immutable parallel safe set search_path to '' as $$
  select p_day::timestamp at time zone 'Pacific/Auckland'
$$;
comment on function private.app_day_start(date) is 'The moment a day begins, for all counting: Pacific/Auckland. A day is 23 or 25 hours long when the clocks change, so end one with the start of the next.';

-- ---------- 2. the tables ----------
create table if not exists private.daily_counts (
  member_id uuid not null references public.profiles (id) on delete cascade,
  day date not null,
  activity text not null check (activity in ('used_app', 'card_shared', 'connection', 'contact_added', 'event_made', 'rsvp',
                                             'check_in', 'invite_sent', 'board_post', 'wire_reaction')),
  device text not null check (device in ('phone', 'desktop', 'unknown')),
  times integer not null check (times > 0),
  counted integer not null check (counted between 0 and times),
  primary key (member_id, day, activity, device)   -- also the index on the member, and on the member with the day
);
create index if not exists daily_counts_day_idx on private.daily_counts (day);
comment on table private.daily_counts is 'How often each member did each thing, each day (Pacific/Auckland). For a total add up counted, joined to private.who_counts(): the head of the migration daily_counts says how.';
alter table private.daily_counts enable row level security;
revoke all on private.daily_counts from public, anon, authenticated;

create table if not exists private.daily_count_days (
  day date primary key,
  counted_at timestamptz not null default clock_timestamp()
);
comment on table private.daily_count_days is 'The days private.count_days has counted, whether or not anyone did anything. The newest is how far the counts go; the oldest, how far back.';
alter table private.daily_count_days enable row level security;
revoke all on private.daily_count_days from public, anon, authenticated;

create table if not exists private.adoption_settings (
  id boolean primary key default true check (id),
  super_user_percent integer not null default 10 check (super_user_percent between 1 and 100)
);
comment on table private.adoption_settings is 'super_user_percent: super users are this many percent of the people who used the app in the last 30 days, the ones who did most.';
alter table private.adoption_settings enable row level security;
revoke all on private.adoption_settings from public, anon, authenticated;
insert into private.adoption_settings (id) values (true) on conflict (id) do nothing;

-- fewer than five people did it: the number of people is left empty
alter table public.activity_monthly alter column members drop not null;

insert into private.former_member_rules (tbl, col, action, why) values
  ('private.daily_counts', 'member_id', 'delete', 'their usage, day by day')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 3. what members did ----------
create or replace function private.counted_activities() returns text[]
language sql immutable parallel safe set search_path to '' as $$
  select array['card_shared', 'connection', 'contact_added', 'event_made', 'rsvp', 'check_in', 'invite_sent', 'board_post', 'wire_reaction']
$$;
comment on function private.counted_activities() is 'The nine things a member does that are counted, in the order they are shown. In public.activity_monthly each is called did:<name>; the log''s own kinds can''t hold a colon.';

-- One row for each thing done from p_from to p_to, both days whole. with_ids: the other people and businesses in it, for
-- private.who_counts; it can hold a null, and the member, who is not to be asked about. A maker who is the office account
-- is no maker, so not in it; the office as the other person in a connection, or the one invited or saved, is, and never
-- counts. by_date: the event, board or wire it was done in names nobody and no business, so it goes by the start.
create or replace function private.daily_things(p_from date, p_to date)
returns table (member_id uuid, at timestamptz, activity text, with_ids uuid[], by_date boolean)
language sql stable security definer set search_path to '' as $$
  with span as (
    select private.app_day_start(p_from) as a, private.app_day_start(p_to + 1) as z
  ), series_first as (   -- whoever had a series before it was first handed on made it, and all its nights
    select distinct on (h.series_id) h.series_id, h.from_host from public.event_handovers h
    where h.event_id is null and h.series_id is not null order by h.series_id, h.handed_at, h.id
  ), event_first as (
    select distinct on (h.event_id) h.event_id, h.from_host from public.event_handovers h
    where h.event_id is not null order by h.event_id, h.handed_at, h.id
  ), made as (   -- maker is empty when it is the office account
    select e.id, e.created_at, e.occurs_on, mp.id as maker, e.business_id, mp.id is null and e.business_id is null as by_date
    from public.events e left join series_first sf on sf.series_id = e.series_id left join event_first ef on ef.event_id = e.id
    left join public.profiles mp on mp.id = coalesce(sf.from_host, ef.from_host, e.host_id) and not mp.backoffice
  ), board as (
    select b.id, mp.id as maker, b.business_id, mp.id is null and b.business_id is null as by_date
    from public.boards b left join public.profiles mp on mp.id = b.created_by and not mp.backoffice
  ), reacted as (
    select w.promo_id, w.profile_id, w.at from span join public.wire_reactions w on w.at >= span.a and w.at < span.z
  ), wire as (
    select x.id, x.business_id, x.created_by, x.forwarded_by, s.profile_id as sender, lower(s.address) as sender_address, lower(i.from_address) as from_address
    from public.wire_promos x left join public.wire_senders s on s.id = x.sender_id left join public.wire_inbound i on i.id = x.inbound_id
    where x.id in (select z.promo_id from reacted z)
  ), wire_named as (   -- everyone who built it or sent it in, by who they are or by the address it came from
    select x.id, v.who from wire x cross join lateral (values (x.created_by), (x.forwarded_by), (x.sender)) v (who)
    union
    select x.id, a.who from wire x join (select lower(u.email) as address, u.id as who from auth.users u
                                         union all select lower(we.email), we.profile_id from public.work_emails we) a
      on a.address in (x.sender_address, x.from_address)
  ), wire_makers as (
    select n.id, array_agg(n.who) as makers from wire_named n join public.profiles mp on mp.id = n.who and not mp.backoffice group by n.id
  )
  select s.sharer_id, s.created_at, 'card_shared', '{}'::uuid[], false
  from span join public.card_shares s on s.created_at >= span.a and s.created_at < span.z
  join public.cards c on c.id = s.card_id
  where c.profile_id = s.sharer_id and s.method not like 'pass\_%'
  union all
  select side.member, c.accepted_at, 'connection', array[side.other], false
  from span join public.connections c on c.accepted_at >= span.a and c.accepted_at < span.z
  cross join lateral (values (c.requester, c.addressee), (c.addressee, c.requester)) side (member, other)
  where c.status = 'accepted'
  union all
  select o.owner, o.created_at, 'contact_added', '{}'::uuid[], false
  from span join public.offline_contacts o on o.created_at >= span.a and o.created_at < span.z
  union all
  select s.owner, s.created_at, 'contact_added', array[s.member], false
  from span join public.saved_contacts s on s.created_at >= span.a and s.created_at < span.z
  where s.source <> 'disconnected'
  union all
  select m.maker, m.created_at, 'event_made', array[m.business_id], false
  from span join made m on m.created_at >= span.a and m.created_at < span.z
  where m.occurs_on is null   -- a night of a series has its date here, also after the series is gone
  union all
  select coalesce(sf.from_host, s.host_id), s.created_at, 'event_made', array[s.business_id], false
  from span join public.event_series s on s.created_at >= span.a and s.created_at < span.z
  left join series_first sf on sf.series_id = s.id
  union all
  select r.profile_id, r.created_at, 'rsvp', array[m.maker, m.business_id], m.by_date
  from span join public.rsvps r on r.created_at >= span.a and r.created_at < span.z
  join made m on m.id = r.event_id
  where r.status in ('going', 'maybe')
  union all
  select r.profile_id, r.checked_in_at, 'check_in', array[m.maker, m.business_id], m.by_date
  from span join public.rsvps r on r.checked_in_at >= span.a and r.checked_in_at < span.z
  join made m on m.id = r.event_id
  union all
  select i.invited_by, i.created_at, 'invite_sent', array[i.profile_id, m.maker, m.business_id], m.by_date
  from span join public.event_invites i on i.created_at >= span.a and i.created_at < span.z
  join made m on m.id = i.event_id
  where i.invited_by is not null
  union all
  select i.invited_by, i.created_at, 'invite_sent', array[m.maker, m.business_id], m.by_date
  from span join public.guest_invites i on i.created_at >= span.a and i.created_at < span.z
  join made m on m.id = i.event_id
  where i.invited_by is not null
  union all
  select p.author, p.created_at, 'board_post', array[b.maker, b.business_id], b.by_date
  from span join public.board_posts p on p.created_at >= span.a and p.created_at < span.z
  join board b on b.id = p.board_id
  where p.author is not null
  union all
  select r.author, r.created_at, 'board_post', array[b.maker, b.business_id, pa.id, ra.id], b.by_date
  from span join public.board_replies r on r.created_at >= span.a and r.created_at < span.z
  join public.board_posts p on p.id = r.post_id
  join board b on b.id = p.board_id
  left join public.board_replies above on above.id = r.parent_id
  left join public.profiles pa on pa.id = p.author and not pa.backoffice   -- whoever wrote what is answered made that
  left join public.profiles ra on ra.id = above.author and not ra.backoffice
  where r.author is not null
  union all
  select z.profile_id, z.at, 'wire_reaction', array_append(k.makers, x.business_id), k.makers is null and x.business_id is null
  from reacted z join wire x on x.id = z.promo_id left join wire_makers k on k.id = x.id
$$;
comment on function private.daily_things(date, date) is 'What members did on those days, for private.count_days: one row for each time, with the other people and businesses in it.';

-- ---------- 4. counting ----------
-- Those added up as private.daily_counts holds them, as things stand now: who counts, and what is still there.
create or replace function private.day_rows(p_from date, p_to date)
returns table (member_id uuid, day date, activity text, device text, times integer, counted integer)
language sql stable security definer set search_path to '' as $$
  with who as materialized (
    select coalesce(w.member_id, w.business_id) as id, w.first_moment from private.who_counts() w
  ), begins as (
    select (select b.starts_at from private.real_start b order by b.id desc limit 1) as starts_at
  ), people as materialized (   -- a former member's shares and connections are still there, and are nobody's to count
    select p.id from public.profiles p where p.deleted_at is null and not p.backoffice
  ), things as materialized (
    select row_number() over () as n, t.member_id, t.at, private.app_day(t.at) as day, t.activity, t.with_ids, t.by_date
    from private.daily_things(p_from, p_to) t join people p on p.id = t.member_id
  ), not_real as (   -- done with someone or something that didn't count at that moment
    select t.n from things t cross join lateral unnest(t.with_ids) x (id) left join who o on o.id = x.id
    where x.id <> t.member_id and (o.first_moment is null or o.first_moment > t.at)
    union
    select t.n from things t cross join begins b where t.by_date and (b.starts_at is null or t.at < b.starts_at)   -- no start set: it doesn't count
  ), used as materialized (
    select v.profile_id as member_id, v.started_at as at, private.app_day(v.started_at) as day, coalesce(v.device, 'unknown') as device, v.actions
    from public.visits v join people p on p.id = v.profile_id
    where v.started_at >= private.app_day_start(p_from) and v.started_at < private.app_day_start(p_to + 1)
  ), busiest as (
    select distinct on (u.member_id, u.day) u.member_id, u.day, u.device from used u
    group by u.member_id, u.day, u.device
    order by u.member_id, u.day, u.device = 'unknown', sum(u.actions) desc, count(*) desc, u.device desc
  ), had as (
    select distinct on (c.member_id, c.day) c.member_id, c.day, c.device from private.daily_counts c
    where c.day between p_from and p_to and c.activity <> 'used_app' order by c.member_id, c.day, c.device
  ), done as (
    select t.member_id, t.at, t.day, t.activity, coalesce(h.device, b.device, 'unknown') as device, r.n is null as real_
    from things t
    left join not_real r on r.n = t.n
    left join had h on h.member_id = t.member_id and h.day = t.day
    left join busiest b on b.member_id = t.member_id and b.day = t.day
    union all
    select u.member_id, u.at, u.day, 'used_app', u.device, true from used u
  )
  select d.member_id, d.day, d.activity, d.device, count(*)::integer,
    -- the member's own first moment matters only on the day it falls; for every other day the reader asks
    (count(*) filter (where d.real_ and (m.first_moment is null or m.first_moment <= d.at or private.app_day(m.first_moment) <> d.day)))::integer
  from done d left join who m on m.id = d.member_id
  group by d.member_id, d.day, d.activity, d.device
$$;
comment on function private.day_rows(date, date) is 'The rows private.daily_counts would hold for those days, worked out now. For private.count_days and private.count_days_again.';

-- The job. p_now is for the tests. Gives how many days it counted.
create or replace function private.count_days(p_now timestamptz default now()) returns integer
language plpgsql security definer set search_path to '' as $$
declare
  v_yesterday date := private.app_day(p_now) - 1;
  v_oldest date := (private.app_day(p_now) - interval '13 months')::date;
  v_last date; v_from date;
begin
  lock table private.daily_count_days in share row exclusive mode;   -- one run at a time
  select max(d.day) into v_last from private.daily_count_days d;
  -- the first run: from the first member, and no further back than is kept. greatest() and least() skip a null
  v_from := coalesce(v_last + 1, greatest(v_oldest, (select private.app_day(min(p.created_at)) from public.profiles p)));
  v_from := least(v_from, v_yesterday);

  insert into private.daily_counts as c (member_id, day, activity, device, times, counted)
  select d.member_id, d.day, d.activity, d.device, d.times, d.counted from private.day_rows(v_from, v_yesterday) d
  on conflict (member_id, day, activity, device)
    do update set times = greatest(c.times, excluded.times), counted = greatest(c.counted, excluded.counted);

  insert into private.daily_count_days (day)
  select g.d::date from generate_series(v_from::timestamp, v_yesterday::timestamp, interval '1 day') g (d)
  on conflict (day) do update set counted_at = excluded.counted_at;

  -- the nine for the whole app, for each month just counted in; a line for each, also when it is nothing
  with who as materialized (
    select w.member_id, private.app_day(w.first_moment) as from_day
    from private.who_counts() w join public.profiles p on p.id = w.member_id and p.deleting_at is null
  ), months as (
    select g.m::date as month, (g.m + interval '1 month')::date as next
    from generate_series(date_trunc('month', v_from::timestamp), v_yesterday::timestamp, interval '1 month') g (m)
  ), real_ as (
    select c.member_id, c.day, c.activity, c.counted from private.daily_counts c
    join who w on w.member_id = c.member_id and c.day >= w.from_day
    where c.counted > 0 and c.day >= (select min(s.month) from months s)
  )
  insert into public.activity_monthly (month, kind, events, members)
  select s.month, 'did:' || a.activity, coalesce(sum(c.counted), 0),
    case when count(distinct c.member_id) >= 5 then count(distinct c.member_id) end
  from months s cross join unnest(private.counted_activities()) a (activity)
  left join real_ c on c.activity = a.activity and c.day >= s.month and c.day < s.next
  group by s.month, a.activity
  on conflict (month, kind) do update set events = excluded.events, members = excluded.members;

  delete from private.daily_counts where day < v_oldest;
  delete from private.daily_count_days where day < v_oldest;
  return v_yesterday - v_from + 1;
end $$;
comment on function private.count_days(timestamptz) is 'The job daily-counts: counts every day since the last one counted, and yesterday again.';

-- After a mark or the start is set: the days already counted from p_from to p_to, both included, again. Empty: from the
-- oldest day held, to the newest. Only counted changes, on rows that are there, and only upwards: no row is added, so a
-- "no" that became a "yes" since isn't put on the wrong day, and a day whose event was deleted keeps its numbers. The
-- monthly totals aren't touched; the month still running takes it in on the job's next run. Gives how many rows changed.
create or replace function private.count_days_again(p_from date default null, p_to date default null) returns integer
language plpgsql security definer set search_path to '' as $$
declare v_from date; v_to date; v_rows integer;
begin
  lock table private.daily_count_days in share row exclusive mode;
  select greatest(p_from, min(d.day)), least(p_to, max(d.day)) into v_from, v_to from private.daily_count_days d;
  update private.daily_counts c set counted = least(c.times, d.counted)
  from private.day_rows(v_from, v_to) d
  where d.member_id = c.member_id and d.day = c.day and d.activity = c.activity and d.device = c.device
    and least(c.times, d.counted) > c.counted;
  get diagnostics v_rows = row_count;
  return v_rows;
end $$;
comment on function private.count_days_again(date, date) is 'Counts days already counted again, after a mark or the start is set, and raises counted where more of it is real now. Called by whatever sets them.';

-- ---------- 5. the log's monthly totals, and its delete ----------
-- As in 20261204020039_activity_log.sql, and: only people who count, from their first moment; an open of a card not when
-- the member who opened it is a sandbox; a kind nobody real did is written as zero; months by the one day; and visits and
-- activity stay until private.count_days has counted their day.
create or replace function private.activity_rollup()
returns void language plpgsql security definer set search_path = ''
as $$
declare
  v_month date := date_trunc('month', private.app_day(now())::timestamp - interval '1 month')::date;
  v_since timestamptz := private.app_day_start(v_month);
  v_counted timestamptz := (select private.app_day_start(max(d.day) + 1) from private.daily_count_days d);   -- empty: none yet
begin
  with who as materialized (
    select w.member_id, w.first_moment from private.who_counts() w where w.member_id is not null
  ), entries as (
    -- a member's phone names the kinds; these two are ours
    select a.at, a.kind, a.profile_id from public.activity a where a.at >= v_since and a.kind not in ('visit', 'card_open')
    union all
    select v.started_at, 'visit', v.profile_id from public.visits v where v.started_at >= v_since
    union all
    select o.opened_at, 'card_open', c.profile_id
    from public.card_opens o join public.cards c on c.id = o.card_id left join who v on v.member_id = o.viewer_id
    where o.opened_at >= v_since and (o.viewer_id is null or v.first_moment <= o.opened_at)
  ), fresh as (
    select date_trunc('month', private.app_day(e.at)::timestamp)::date as month, e.kind, count(*) as events, count(distinct e.profile_id) as members
    from entries e join who w on w.member_id = e.profile_id and w.first_moment <= e.at
    join public.profiles p on p.id = e.profile_id and p.deleting_at is null   -- being deleted: in no total
    group by 1, 2
  )
  insert into public.activity_monthly (month, kind, events, members)
  select f.month, f.kind, f.events, f.members from fresh f
  union all
  select m.month, m.kind, 0, 0 from public.activity_monthly m
  where m.month >= v_month and m.kind not like 'did:%' and not exists (select 1 from fresh f where f.month = m.month and f.kind = m.kind)
  on conflict (month, kind) do update set events = excluded.events, members = excluded.members;

  -- a visit takes its activity with it, so it waits for the day it ended
  delete from public.activity where at < now() - interval '13 months' and at < v_counted;
  delete from public.visits where started_at < now() - interval '13 months' and last_at < v_counted;
  delete from public.card_opens where opened_at < now() - interval '13 months';
end $$;

-- ---------- 6. one person ----------
-- For new-look 126 part 17's read, which checks who asks and writes the admin log's line; this checks nothing. Numbers
-- and days only, about nobody else, and nothing of which event, person, wire or board. Null: no such member.
--   first_day, counted_to: the person's first day (for a sandbox, the day they joined), and the last day counted.
--   last_30: the 30 days to counted_to. days_used; things (the nine together); change, in percent against the 30 days
--     before, null when those began before the person or the counting did, or hold nothing; device and device_percent,
--     where most of their visits were and how many of them, null when no visit has a device.
--   first_90: after 7, 15, 30, 60 and 90 days, running totals: activities (each of the nine) and things. They are null
--     until that many days are counted, then don't change. others_average: the same total for others with the same role,
--     who have been here that long too (it moves as more of them get there); null with others_too_few true when they are
--     fewer than five. first_90 is null
--     when the person's first day is before the counts begin, as it is once 13 months have passed.
-- The role is the words in profiles.roles as typed, capitals and outer spaces aside, until new-look 103 part 4a.
create or replace function private.member_counts(p_member uuid, p_now timestamptz default now()) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare
  v_begin date; v_to date; v_first date; v_sandbox boolean; v_role text; v_last jsonb; v_first90 jsonb;
begin
  select min(d.day), least(max(d.day), private.app_day(p_now) - 1) into v_begin, v_to from private.daily_count_days d;
  select private.app_day(coalesce(w.first_moment, p.created_at)), w.first_moment is null, nullif(lower(trim(p.roles)), '')
  into v_first, v_sandbox, v_role
  from public.profiles p left join private.who_counts(array[p_member]) w on w.member_id = p.id
  where p.id = p_member and p.deleted_at is null and not p.backoffice;
  if not found then return null; end if;

  with mine as (
    select c.day, c.activity, c.device, case when v_sandbox then c.times else c.counted end as n
    from private.daily_counts c where c.member_id = p_member and c.day > v_to - 60 and c.day <= v_to and c.day >= v_first
  ), sums as (
    select count(distinct m.day) filter (where m.activity = 'used_app' and m.n > 0 and m.day > v_to - 30) as days_used,
      coalesce(sum(m.n) filter (where m.activity <> 'used_app' and m.day > v_to - 30), 0) as things,
      case when greatest(v_first, v_begin) <= v_to - 59
           then nullif(sum(m.n) filter (where m.activity <> 'used_app' and m.day <= v_to - 30), 0) end as before
    from mine m
  ), devices as (
    select m.device, sum(m.n) as n, sum(sum(m.n)) over () as whole from mine m
    where m.activity = 'used_app' and m.n > 0 and m.day > v_to - 30 and m.device <> 'unknown'
    group by m.device order by sum(m.n) desc, m.device desc limit 1
  )
  select jsonb_build_object('days_used', s.days_used, 'things', s.things, 'change', round(100.0 * (s.things - s.before) / s.before),
    'device', d.device, 'device_percent', round(100.0 * d.n / d.whole))
  into v_last from sums s left join devices d on true;

  if v_first >= v_begin then
    with stages as (
      select k.days, v_first + k.days - 1 <= v_to as reached from unnest(array[7, 15, 30, 60, 90]) k (days)
    ), own as (
      select s.days, jsonb_object_agg(a.activity, case when s.reached then coalesce(t.n, 0) end) as activities,
        case when s.reached then sum(coalesce(t.n, 0)) end as things
      from stages s cross join unnest(private.counted_activities()) a (activity)
      left join lateral (select sum(case when v_sandbox then c.times else c.counted end) as n from private.daily_counts c
        where c.member_id = p_member and c.activity = a.activity and c.day >= v_first and c.day < v_first + s.days) t on true
      group by s.days, s.reached
    ), others as (
      select p.id, private.app_day(w.first_moment) as first_day
      from public.profiles p join private.who_counts() w on w.member_id = p.id
      where p.id <> p_member and p.deleting_at is null and p.deleted_at is null and lower(trim(p.roles)) = v_role
        and private.app_day(w.first_moment) >= v_begin
    ), theirs as (
      select s.days, count(*) as people, avg(coalesce(t.n, 0)) as average
      from stages s join others o on o.first_day + s.days - 1 <= v_to
      left join lateral (select sum(c.counted) as n from private.daily_counts c
        where c.member_id = o.id and c.activity <> 'used_app' and c.day >= o.first_day and c.day < o.first_day + s.days) t on true
      group by s.days
    )
    select jsonb_agg(jsonb_build_object('days', o.days, 'activities', o.activities, 'things', o.things,
      'others_average', case when t.people >= 5 then round(t.average, 1) end, 'others_too_few', coalesce(t.people, 0) < 5) order by o.days)
    into v_first90 from own o left join theirs t on t.days = o.days;
  end if;
  return jsonb_build_object('first_day', v_first, 'counted_to', v_to, 'last_30', v_last, 'first_90', v_first90);
end $$;
comment on function private.member_counts(uuid, timestamptz) is 'One person''s last 30 days and first 90, for the page about one person. Checks nothing about who asks: only a function that does, and logs it, may call it.';

revoke all on function private.app_day(timestamptz), private.app_day_start(date), private.counted_activities(),
  private.daily_things(date, date), private.day_rows(date, date), private.count_days(timestamptz),
  private.count_days_again(date, date), private.activity_rollup(),
  private.member_counts(uuid, timestamptz) from public, anon, authenticated;

-- ---------- 7. fill back, then every day ----------
do $fill$
begin
  perform private.count_days();
end $fill$;
select cron.schedule('daily-counts', '33 12 * * *', 'select private.count_days()');
