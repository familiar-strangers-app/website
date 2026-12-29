-- Checks for the daily_counts migration (new look, ticket 128, part 1): a count for each member, each day.
--
-- All of it happens in 2026 before the app had members, so no other row on this database can be in a number here, and the
-- job is told what time it is. The cast joined on 1 February. Ann, Ben, Cat, Dan, Eve, Fay and Gus are real from 1 March;
-- Kim from noon on 10 March; Sam is a sandbox; Joe joins on 5 March, with no mark. Ann makes everything there is to do
-- things with, except Sam's own event and wire, and Gus's board. Gus helps at the door.
-- Holds on a database that already has the migration. Nothing here is kept.
-- declare: ann uuid; ben uuid; cat uuid; dan uuid; eve uuid; fay uuid; gus uuid; kim uuid; joe uuid; sam uuid; who_ uuid; zb uuid; e1 uuid; e2 uuid; es uuid; bd uuid; po uuid; rp uuid; w1 uuid; w2 uuid; m0 timestamptz := timestamptz '2026-03-01 00:00 Pacific/Auckland'; d1 timestamptz := timestamptz '2026-03-10 00:00 Pacific/Auckland'; old_ timestamptz := now() - interval '14 months'; r record; bo uuid; zs uuid; sg uuid; sh uuid; x1 uuid; x2 uuid; x3 uuid; n int; n2 int; txt text; txt2 text; q text; j jsonb;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  create temp table zz128 (what text, got text, want text);
  create or replace function pg_temp.zz128_mark(p_member uuid, p_moment timestamptz) returns void language sql as $zz$
    insert into private.sandbox_marks (profile_id, sandbox, first_moment) values (p_member, p_moment is null, p_moment) $zz$;
  -- a time in Auckland, without asking the functions being tested
  create or replace function pg_temp.zz128_at(p text) returns timestamptz language sql as $zz$ select p::timestamp at time zone 'Pacific/Auckland' $zz$;
  -- one member's rows for one day: "activity device times/counted"
  create or replace function pg_temp.zz128_day(p_member uuid, p_day date) returns text language plpgsql as $zz$
  begin
    return (select string_agg(format('%s %s %s/%s', c.activity, c.device, c.times, c.counted), ', ' order by c.activity collate "C", c.device collate "C")
            from private.daily_counts c where c.member_id = p_member and c.day = p_day);
  end $zz$;
  -- the nine in a month: "name times/people"
  create or replace function pg_temp.zz128_month(p_month date) returns text language plpgsql as $zz$
  begin
    return (select string_agg(format('%s %s/%s', substr(m.kind, 5), m.events, coalesce(m.members::text, '-')), ', ' order by m.kind collate "C")
            from public.activity_monthly m where m.month = p_month and m.kind like 'did:%');
  end $zz$;
  create or replace function pg_temp.zz128_all() returns text language plpgsql as $zz$
  begin
    return (select count(*) || ' ' || coalesce(md5(string_agg(c::text, '|' order by c.member_id, c.day, c.activity, c.device)), '-') from private.daily_counts c);
  end $zz$;

  begin
    truncate private.real_start, private.sandbox_marks;
    truncate private.daily_counts, private.daily_count_days;
  exception when others then problems := problems || ('the stores: ' || sqlerrm); end;

  ann := pg_temp.test_member('zz128.ann', 'Ann', 'Zzcount'); ben := pg_temp.test_member('zz128.ben', 'Ben', 'Zzcount');
  cat := pg_temp.test_member('zz128.cat', 'Cat', 'Zzcount'); dan := pg_temp.test_member('zz128.dan', 'Dan', 'Zzcount');
  eve := pg_temp.test_member('zz128.eve', 'Eve', 'Zzcount'); fay := pg_temp.test_member('zz128.fay', 'Fay', 'Zzcount');
  gus := pg_temp.test_member('zz128.gus', 'Gus', 'Zzcount'); kim := pg_temp.test_member('zz128.kim', 'Kim', 'Zzcount');
  joe := pg_temp.test_member('zz128.joe', 'Joe', 'Zzcount'); sam := pg_temp.test_member('zz128.sam', 'Sam', 'Zzcount', p_business => 'Zz128 Sam''s first', p_work_email => true);
  update public.profiles set created_at = pg_temp.zz128_at('2026-02-01 09:00') where id in (ann, ben, cat, dan, eve, fay, gus, kim, sam);
  update public.profiles set created_at = pg_temp.zz128_at('2026-03-05 09:00') where id = joe;

  -- ---------- set up: 10 March, each of the nine ----------
  begin
    alter table public.saved_contacts drop constraint if exists saved_contacts_source_check;   -- the word for a disconnect's may not be there yet
    insert into public.businesses (name, handle, created_by, created_at) values ('Zz128 business', 'zzc' || substr(md5(random()::text), 1, 12), ann, m0 + interval '10 hours') returning id into zb;
    -- shares: Ann's own card twice, and Ben's passed on by Ann; Joe's own; Kim's before and after Kim's first moment
    insert into public.card_shares (tag, card_id, sharer_id, method, created_at)
      select substr(md5(random()::text), 1, 12), c.id, v.by_, v.how, d1 + v.at_
      from (values (ann, ann, 'copy', interval '9 hours'), (ann, ann, 'show', interval '10 hours'), (ben, ann, 'pass_copy', interval '11 hours'),
                   (joe, joe, 'copy', interval '9 hours'), (kim, kim, 'copy', interval '9 hours'), (kim, kim, 'copy', interval '15 hours')) v (whose, by_, how, at_)
      join public.cards c on c.profile_id = v.whose and c.kind = 'personal';
    insert into public.connections (requester, addressee, status, source, created_at, accepted_at) values
      (ann, ben, 'accepted', 'app', d1 - interval '3 days', d1 + interval '11 hours'), (sam, ann, 'accepted', 'app', d1, d1 + interval '11 hours'),
      (ann, cat, 'pending', 'app', d1, null);
    -- contacts: one typed in, Cat and Sam saved; not the one a disconnect left, nor one added for the business
    insert into public.offline_contacts (owner, name, created_at) values (ann, 'Zz128 typed in', d1 + interval '12 hours');
    insert into public.saved_contacts (owner, member, source, created_at) values
      (ann, cat, 'card', d1 + interval '12 hours'), (ann, sam, 'card', d1 + interval '12 hours'), (ann, dan, 'disconnected', d1 + interval '12 hours');
    insert into public.business_contacts (business_id, member_id, added_by, added_at) values (zb, fay, ann, d1 + interval '12 hours');
    -- events: Ann's own; one Ann made for the business and handed to Ben; a series, one for all its nights; Sam's
    insert into public.events (host_id, title, starts_at, visibility, created_at) values (ann, 'Zz128 one', d1 + interval '20 hours', 'members', d1 + interval '9 hours') returning id into e1;
    insert into public.events (host_id, business_id, title, starts_at, visibility, created_at) values (ben, zb, 'Zz128 two', d1 + interval '9 days', 'members', d1 + interval '9 hours') returning id into e2;
    insert into public.event_handovers (event_id, business_id, from_host, to_host, handed_at) values (e2, zb, ann, ben, d1 + interval '10 hours');
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on, created_at) values (zb, ann, 'Zz128 series', 'Pacific/Auckland', '20:00', '2026-03-12', d1 + interval '9 hours');
    insert into public.events (host_id, title, starts_at, visibility, created_at) values (sam, 'Zz128 Sam''s', d1 + interval '20 hours', 'members', d1 + interval '9 hours') returning id into es;
    -- RSVPs; Gus checks Ben in
    insert into public.rsvps (event_id, profile_id, status, created_at, checked_in_at) values
      (e1, ben, 'going', d1 + interval '10 hours', d1 + interval '20 hours'), (e1, cat, 'maybe', d1 + interval '10 hours', null),
      (e1, dan, 'not_going', d1 + interval '10 hours', null), (es, ann, 'going', d1 + interval '10 hours', null);
    -- invites: two people, a guest, and Sam
    insert into public.event_invites (event_id, profile_id, invited_by, created_at) values
      (e1, cat, ann, d1 + interval '10 hours'), (e1, dan, ann, d1 + interval '10 hours'), (e1, sam, ann, d1 + interval '10 hours');
    insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, created_at) values (e1, 'Zz128 guest', 'zz128.guest@example.test', ann, d1 + interval '10 hours');
    -- a post of Ann's on Gus's board, Ann's own hidden reply to it, Sam's reply, and Ann's to Sam
    insert into public.boards (slug, name, created_by, created_at) values ('zz128-' || substr(md5(random()::text), 1, 8), 'Zz128 board', gus, m0 + interval '1 day') returning id into bd;
    insert into public.board_posts (board_id, author, kind, title, created_at) values (bd, ann, 'discussion', 'Zz128 post', d1 + interval '13 hours') returning id into po;
    insert into public.board_replies (post_id, author, body, created_at, hidden_at) values (po, ann, 'Zz128 hidden', d1 + interval '13 hours', d1 + interval '14 hours');
    insert into public.board_replies (post_id, author, body, created_at) values (po, sam, 'Zz128 Sam', d1 + interval '13 hours') returning id into rp;
    insert into public.board_replies (post_id, author, body, created_at, parent_id) values (po, ann, 'Zz128 to Sam', d1 + interval '14 hours', rp);
    insert into public.wire_promos (business_id, created_by, state, title, published_at) values (zb, ann, 'published', 'Zz128 wire', d1) returning id into w1;
    insert into public.wire_promos (created_by, state, title, published_at) values (sam, 'published', 'Zz128 Sam''s wire', d1) returning id into w2;
    insert into public.wire_reactions (promo_id, profile_id, reaction, at) values (w1, ann, 'into_it', d1 + interval '15 hours'), (w2, ann, 'not_for_me', d1 + interval '15 hours');
    -- Ann opened the app twice on the phone, and did most on the computer; Ben's visit has no device
    insert into public.visits (id, profile_id, started_at, last_at, actions, device) values
      (gen_random_uuid(), ann, d1 + interval '8 hours', d1 + interval '8 hours', 1, 'phone'), (gen_random_uuid(), ann, d1 + interval '19 hours', d1 + interval '19 hours', 1, 'phone'),
      (gen_random_uuid(), ann, d1 + interval '9 hours', d1 + interval '9 hours', 9, 'desktop'), (gen_random_uuid(), ben, d1 + interval '9 hours', d1 + interval '9 hours', 3, null);
  exception when others then problems := problems || ('setup, 10 March: ' || sqlerrm); end;

  -- ---------- 1. nothing set: the rows are there and everything counted is zero ----------
  begin
    n := private.count_days(pg_temp.zz128_at('2026-03-11 01:00'));
    insert into zz128 values
      ('the first run goes back to the day the first member joined', n::text, '38'),
      ('... and the days with nobody on them are down as counted', (select count(*) || ' ' || min(d.day) || ' ' || max(d.day) from private.daily_count_days d), '38 2026-02-01 2026-03-10'),
      ('nobody real yet: Sam''s row is there', pg_temp.zz128_day(sam, '2026-03-10'), 'board_post unknown 1/0, connection unknown 1/0, event_made unknown 1/1'),
      ('nobody real yet: Cat''s', pg_temp.zz128_day(cat, '2026-03-10'), 'rsvp unknown 1/0'),
      ('nobody real yet: the month', pg_temp.zz128_month('2026-03-01'),
        'board_post 0/-, card_shared 0/-, check_in 0/-, connection 0/-, contact_added 0/-, event_made 0/-, invite_sent 0/-, rsvp 0/-, wire_reaction 0/-');
  exception when others then problems := problems || ('1, nothing set: ' || sqlerrm); end;

  -- ---------- 2. each of the nine, once ----------
  begin
    truncate private.daily_counts, private.daily_count_days;
    foreach who_ in array array[ann, ben, cat, dan, eve, fay, gus] loop perform pg_temp.zz128_mark(who_, m0); end loop;
    perform pg_temp.zz128_mark(kim, d1 + interval '12 hours');
    perform private.count_days(pg_temp.zz128_at('2026-03-11 01:00'));
    insert into zz128 values
      ('Ann''s day: what was done with Sam is in the first number only; the nine are under the computer', pg_temp.zz128_day(ann, '2026-03-10'),
        'board_post desktop 3/2, card_shared desktop 2/2, connection desktop 2/1, contact_added desktop 3/2, event_made desktop 3/3, invite_sent desktop 4/3, rsvp desktop 1/0, used_app desktop 1/1, used_app phone 2/2, wire_reaction desktop 2/1'),
      ('Ben''s: the guest is checked in, the connection counts for both sides, no event', pg_temp.zz128_day(ben, '2026-03-10'), 'check_in unknown 1/1, connection unknown 1/1, rsvp unknown 1/1, used_app unknown 1/1'),
      ('Cat''s maybe', pg_temp.zz128_day(cat, '2026-03-10'), 'rsvp unknown 1/1'),
      ('Dan''s no', pg_temp.zz128_day(dan, '2026-03-10'), null),
      ('Gus, at the door', pg_temp.zz128_day(gus, '2026-03-10'), null),
      ('Kim, real from noon that day', pg_temp.zz128_day(kim, '2026-03-10'), 'card_shared unknown 2/1'),
      ('Sam''s rows are stored', pg_temp.zz128_day(sam, '2026-03-10'), 'board_post unknown 1/1, connection unknown 1/1, event_made unknown 1/1'),
      ('the month: Sam is in none of it, Joe not yet, and no number of people under five', pg_temp.zz128_month('2026-03-01'),
        'board_post 2/-, card_shared 3/-, check_in 1/-, connection 2/-, contact_added 2/-, event_made 3/-, invite_sent 3/-, rsvp 2/-, wire_reaction 1/-');
    txt := pg_temp.zz128_all(); txt2 := pg_temp.zz128_month('2026-03-01');
    n := private.count_days(pg_temp.zz128_at('2026-03-11 01:00'));
    insert into zz128 values ('run twice: yesterday again', n::text, '1'), ('... the same rows', pg_temp.zz128_all(), txt), ('... and the same month', pg_temp.zz128_month('2026-03-01'), txt2);
    -- things go, and Ann does more on the phone after all: the day stays as it was
    delete from public.events where id = e1;
    delete from public.board_posts where id = po;
    delete from public.connections where requester = ann and addressee = ben;
    update public.visits set actions = 50 where profile_id = ann and device = 'phone';
    perform private.count_days(pg_temp.zz128_at('2026-03-11 02:00'));
    insert into zz128 values ('an event, a post and a connection deleted: the same rows', pg_temp.zz128_all(), txt), ('... and the same month', pg_temp.zz128_month('2026-03-01'), txt2);
  exception when others then problems := problems || ('2, the nine: ' || sqlerrm); end;

  -- ---------- 3. a missed night, and an RSVP that changes ----------
  begin
    insert into public.rsvps (event_id, profile_id, status, created_at) values
      (e2, cat, 'maybe', d1 + interval '33 hours'), (e2, dan, 'not_going', d1 + interval '33 hours'),
      (e2, eve, 'going', d1 + interval '3 days 9 hours'), (e2, fay, 'going', d1 + interval '3 days 9 hours');
    n := private.count_days(pg_temp.zz128_at('2026-03-14 01:00'));
    insert into zz128 values
      ('three days in one run', n::text, '3'), ('Cat, the first of them', pg_temp.zz128_day(cat, '2026-03-11'), 'rsvp unknown 1/1'),
      ('the day in the middle, with nobody on it, is down as counted', (select count(*)::text from private.daily_count_days d where d.day = '2026-03-12'), '1'),
      ('Eve, the last', pg_temp.zz128_day(eve, '2026-03-13'), 'rsvp unknown 1/1'),
      ('four people: no number of people', (select m.events || '/' || coalesce(m.members::text, '-') from public.activity_monthly m where m.month = '2026-03-01' and m.kind = 'did:rsvp'), '5/-');
    update public.rsvps set status = 'going' where event_id = e2 and profile_id in (cat, dan);
    insert into public.rsvps (event_id, profile_id, status, created_at) values (e2, gus, 'going', d1 + interval '4 days 9 hours');
    perform private.count_days(pg_temp.zz128_at('2026-03-15 01:00'));
    insert into zz128 values
      ('Cat''s maybe became a yes: once, on the first day', (select string_agg(c.day::text, ' ' order by c.day) from private.daily_counts c where c.member_id = cat and c.activity = 'rsvp'), '2026-03-10 2026-03-11'),
      ('Dan''s no became a yes later: the row doesn''t say when', (select count(*)::text from private.daily_counts c where c.member_id = dan), '0'),
      ('five people: the number of people too', (select m.events || '/' || coalesce(m.members::text, '-') from public.activity_monthly m where m.month = '2026-03-01' and m.kind = 'did:rsvp'), '6/5');
  exception when others then problems := problems || ('3, a missed night: ' || sqlerrm); end;

  -- ---------- 4. the start, and a mark that is set and taken off ----------
  begin
    insert into private.real_start (starts_at) values (pg_temp.zz128_at('2026-03-04 00:00'));
    perform private.count_days(pg_temp.zz128_at('2026-03-15 01:00'));
    insert into zz128 values ('after the start is set, Joe, who joined later, counts', (select m.events::text from public.activity_monthly m where m.month = '2026-03-01' and m.kind = 'did:card_shared'), '4');
    txt := pg_temp.zz128_all(); txt2 := pg_temp.zz128_month('2026-03-01');
    perform pg_temp.zz128_mark(ann, null);
    perform private.count_days(pg_temp.zz128_at('2026-03-15 01:00'));
    insert into zz128 values
      ('Ann marked a sandbox: Ann''s rows are all still there', pg_temp.zz128_all(), txt),
      ('... and none of them is in the month; a kind nobody real did is written as zero', pg_temp.zz128_month('2026-03-01'),
        'board_post 0/-, card_shared 2/-, check_in 1/-, connection 1/-, contact_added 0/-, event_made 0/-, invite_sent 0/-, rsvp 6/5, wire_reaction 0/-');
    perform pg_temp.zz128_mark(ann, m0);
    perform private.count_days(pg_temp.zz128_at('2026-03-15 01:00'));
    insert into zz128 values ('the mark taken off: all as it was', pg_temp.zz128_month('2026-03-01'), txt2);
    update public.profiles set deleting_at = now() where id = ann;
    perform private.count_days(pg_temp.zz128_at('2026-03-15 01:00'));
    insert into zz128 values
      ('Ann''s account being deleted: none of Ann''s is in the month', pg_temp.zz128_month('2026-03-01'),
        'board_post 0/-, card_shared 2/-, check_in 1/-, connection 1/-, contact_added 0/-, event_made 0/-, invite_sent 0/-, rsvp 6/5, wire_reaction 0/-'),
      ('... and Ann''s rows are still there', pg_temp.zz128_all(), txt);
    update public.profiles set deleting_at = null where id = ann;
    perform private.count_days(pg_temp.zz128_at('2026-03-15 01:00'));
    insert into zz128 values ('the deletion stopped: all as it was', pg_temp.zz128_month('2026-03-01'), txt2);
  exception when others then problems := problems || ('4, the start and a mark: ' || sqlerrm); end;

  -- ---------- 5. an account that goes ----------
  begin
    perform private.count_days(pg_temp.zz128_at('2026-04-02 01:00'));
    insert into public.card_shares (tag, card_id, sharer_id, method, created_at)
      select substr(md5(random()::text), 1, 12), c.id, fay, 'copy', pg_temp.zz128_at('2026-04-02 10:00') from public.cards c where c.profile_id = fay and c.kind = 'personal';
    select md5(string_agg(m::text, '|' order by m.month, m.kind)) into txt from public.activity_monthly m;
    n := (select count(*) from private.daily_counts c where c.member_id = fay);
    delete from auth.users where id = fay;
    insert into zz128 values
      ('Fay had a row', n::text, '1'), ('the account deleted: none', (select count(*)::text from private.daily_counts c where c.member_id = fay), '0'),
      ('... and the monthly totals are as they were', (select md5(string_agg(m::text, '|' order by m.month, m.kind)) from public.activity_monthly m), txt);
    txt2 := pg_temp.zz128_month('2026-03-01');
    perform private.count_days(pg_temp.zz128_at('2026-04-03 01:00'));
    insert into zz128 values
      ('the next run: Fay''s last share, still in card_shares, makes no row', (select count(*) || ' ' || (select count(*) from public.card_shares s where s.sharer_id = fay) from private.daily_counts c where c.member_id = fay), '0 1'),
      ('... and March, with Fay in it, stays', pg_temp.zz128_month('2026-03-01'), txt2),
      ('no row links to a former member', (select count(*)::text from private.daily_counts c join public.profiles p on p.id = c.member_id where p.deleted_at is not null), '0'),
      ('the deletion rule', (select fr.action from private.former_member_rules fr where fr.tbl = 'private.daily_counts' and fr.col = 'member_id'), 'delete');
  exception when others then problems := problems || ('5, an account that goes: ' || sqlerrm); end;

  -- ---------- 6. the day the clocks change, and 13 months ----------
  begin
    insert into public.card_shares (tag, card_id, sharer_id, method, created_at)
      select substr(md5(random()::text), 1, 12), c.id, ann, 'copy', pg_temp.zz128_at(v.t)
      from (values ('2026-04-04 23:59'), ('2026-04-05 00:01'), ('2026-04-05 23:59'), ('2026-04-06 00:00')) v (t) join public.cards c on c.profile_id = ann and c.kind = 'personal';
    perform private.count_days(pg_temp.zz128_at('2026-04-07 01:00'));
    insert into zz128 values
      ('summer time ends on 5 April: each share on its own day', (select string_agg(c.day || ' ' || c.times, ', ' order by c.day) from private.daily_counts c where c.member_id = ann and c.day >= '2026-04-04'), '2026-04-04 1, 2026-04-05 2, 2026-04-06 1'),
      ('that day has 25 hours', (extract(epoch from private.app_day_start('2026-04-06') - private.app_day_start('2026-04-05')) / 3600)::int::text, '25'),
      ('and the day it begins, 23', (extract(epoch from private.app_day_start('2026-09-28') - private.app_day_start('2026-09-27')) / 3600)::int::text, '23'),
      ('nine in the morning in Auckland is that day, and the day before in UTC', private.app_day(timestamptz '2026-03-09 20:00 UTC')::text, '2026-03-10');
    -- the job's time: after Auckland's day has ended, in summer and in winter, on a minute of its own
    select x.schedule into txt from cron.job x where x.jobname = 'daily-counts';
    insert into zz128 values
      ('the job runs each day', (txt ~ '^\d+ \d+ \* \* \*$')::text, 'true'),
      ('... in the first two hours of Auckland''s day, all year', (select string_agg(distinct (extract(hour from (v.d::date + make_time(split_part(txt, ' ', 2)::int, split_part(txt, ' ', 1)::int, 0)) at time zone 'UTC' at time zone 'Pacific/Auckland') < 2)::text, ' ')
        from generate_series(timestamp '2026-01-01', timestamp '2026-12-31', interval '1 day') v (d)), 'true'),
      ('... on a minute no other job or check has', ((select count(*) from cron.job x where x.jobname <> 'daily-counts' and split_part(txt, ' ', 1) = any (string_to_array(split_part(x.schedule, ' ', 1), ',')))
        + (split_part(txt, ' ', 1)::int in (0, 7, 13, 15, 30, 37, 43, 45))::int)::text, '0');
    txt2 := pg_temp.zz128_month('2026-03-01');
    perform private.count_days(pg_temp.zz128_at('2027-04-20 01:00'));
    insert into zz128 values
      ('13 months on: the older days are gone, the rows too', (select min(d.day)::text from private.daily_count_days d) || ' ' || (select min(c.day)::text from private.daily_counts c where c.member_id = ann), '2026-03-20 2026-04-04'),
      ('... and the month they were in stays', pg_temp.zz128_month('2026-03-01'), txt2);
  exception when others then problems := problems || ('6, the clocks and 13 months: ' || sqlerrm); end;

  -- ---------- 7. the log: what it adds up, and what it keeps ----------
  begin
    truncate private.real_start, private.sandbox_marks;
    truncate private.daily_counts, private.daily_count_days;
    perform pg_temp.zz128_mark(ann, m0); perform pg_temp.zz128_mark(ben, m0);
    insert into public.visits (id, profile_id, device) values (gen_random_uuid(), ann, 'phone'), (gen_random_uuid(), sam, 'phone');
    insert into public.activity (visit_id, profile_id, kind) select v.id, v.profile_id, k.kind from public.visits v
      join (values (ann, 'zz_ann'), (ann, 'zz_ann'), (ann, 'zz_both'), (sam, 'zz_both'), (sam, 'zz_sam'), (ann, 'visit')) k (whose, kind) on k.whose = v.profile_id
      where v.started_at = now();
    insert into public.card_opens (card_id, viewer_id) select c.id, v.viewer from (values (ann, ben), (ann, sam), (ann, null), (sam, ann)) v (whose, viewer)
      join public.cards c on c.profile_id = v.whose and c.kind = 'personal';
    insert into public.activity_monthly (month, kind, events, members) values (date_trunc('month', now() at time zone 'Pacific/Auckland')::date, 'zz_left', 7, 3), ('1999-01-01', 'zz_left', 7, 3);
    -- a visit from 14 months ago, before anything has been counted
    insert into public.visits (id, profile_id, started_at, last_at, device) values (gen_random_uuid(), ann, old_, old_, 'phone') returning id into who_;
    insert into public.activity (visit_id, profile_id, kind, at) values (who_, ann, 'zz_old', old_);
    perform private.activity_rollup();
    insert into zz128 values
      ('the log''s own kinds without Sam, and one with nobody left is zero', (select string_agg(format('%s %s/%s', m.kind, m.events, m.members), ', ' order by m.kind collate "C") from public.activity_monthly m
        where m.month = date_trunc('month', now() at time zone 'Pacific/Auckland')::date and (m.kind like 'zz%' or m.kind in ('visit', 'card_open'))), 'card_open 2/1, visit 1/1, zz_ann 2/1, zz_both 1/1, zz_left 0/0'),
      ('a month long past stays', (select m.events || '/' || m.members from public.activity_monthly m where m.month = '1999-01-01' and m.kind = 'zz_left'), '7/3'),
      ('nothing counted: the old visit and its entry stay', (select count(*) || ' ' || (select count(*) from public.visits v where v.id = who_) from public.activity a where a.visit_id = who_), '1 1');
    update public.profiles set deleting_at = now() where id = ann;
    perform private.activity_rollup();
    insert into zz128 values ('Ann''s account being deleted: nothing of Ann''s in the log''s totals', (select string_agg(format('%s %s/%s', m.kind, m.events, m.members), ', ' order by m.kind collate "C") from public.activity_monthly m
        where m.month = date_trunc('month', now() at time zone 'Pacific/Auckland')::date and (m.kind like 'zz%' or m.kind in ('visit', 'card_open'))), 'card_open 0/0, visit 0/0, zz_ann 0/0, zz_both 0/0, zz_left 0/0');
    update public.profiles set deleting_at = case when id = ben then now() end where id in (ann, ben);
    perform private.activity_rollup();
    insert into zz128 values ('Ben''s instead: Ben''s look at Ann''s card still counts for Ann', (select m.events || '/' || m.members from public.activity_monthly m
        where m.month = date_trunc('month', now() at time zone 'Pacific/Auckland')::date and m.kind = 'card_open'), '2/1');
    update public.profiles set deleting_at = null where id = ben;
    insert into private.daily_count_days (day) values ((old_ at time zone 'Pacific/Auckland')::date - 1);
    perform private.activity_rollup();
    insert into zz128 values ('counted to the day before: they stay', (select count(*) || ' ' || (select count(*) from public.visits v where v.id = who_) from public.activity a where a.visit_id = who_), '1 1');
    insert into private.daily_count_days (day) values ((old_ at time zone 'Pacific/Auckland')::date);
    perform private.activity_rollup();
    insert into zz128 values
      ('their day counted: they go', (select count(*) || ' ' || (select count(*) from public.visits v where v.id = who_) from public.activity a where a.visit_id = who_), '0 0'),
      ('... and nothing newer does', (select count(*)::text from public.visits v where v.profile_id = ann and v.started_at = now()), '1');
    -- either job first: the same totals
    truncate private.daily_counts, private.daily_count_days;
    begin
      perform private.activity_rollup(); perform private.count_days();
      select md5(string_agg(m::text, '|' order by m.month, m.kind)) into txt from public.activity_monthly m;
      raise exception 'zz128 undo';
    exception when raise_exception then if sqlerrm <> 'zz128 undo' then raise; end if; end;
    perform private.count_days(); perform private.activity_rollup();
    insert into zz128 values ('either job first: the same totals', (select md5(string_agg(m::text, '|' order by m.month, m.kind)) from public.activity_monthly m), txt);
  exception when others then problems := problems || ('7, the log: ' || sqlerrm); end;

  -- ---------- 8. one person ----------
  -- Ann, a curator with five others: Ben, Cat, Dan, Eve and Gus. Sam is one too, and a sandbox. Kim does something else.
  begin
    truncate private.real_start, private.sandbox_marks;
    truncate private.daily_counts, private.daily_count_days;
    insert into private.daily_count_days (day) select g::date from generate_series(timestamp '2026-02-01', timestamp '2026-06-30', interval '1 day') g;
    foreach who_ in array array[ann, ben, cat, dan, eve, gus] loop perform pg_temp.zz128_mark(who_, m0); end loop;
    perform pg_temp.zz128_mark(kim, pg_temp.zz128_at('2026-06-01 00:00'));
    update public.profiles set roles = 'Zz Curator' where id in (ann, sam); update public.profiles set roles = ' zz curator ' where id in (ben, cat, dan, eve, gus);
    update public.profiles set roles = 'Zz Drummer' where id = kim;
    insert into private.daily_counts (member_id, day, activity, device, times, counted) values
      (ann, '2026-02-20', 'card_shared', 'phone', 9, 9),    -- before Ann's first day
      (ann, '2026-03-01', 'card_shared', 'phone', 2, 2), (ann, '2026-03-07', 'connection', 'phone', 3, 3), (ann, '2026-03-08', 'rsvp', 'phone', 4, 3),
      (ann, '2026-05-10', 'rsvp', 'phone', 10, 10), (ann, '2026-06-10', 'rsvp', 'phone', 12, 12),
      (ann, '2026-06-10', 'used_app', 'phone', 4, 4), (ann, '2026-06-10', 'used_app', 'desktop', 1, 1), (ann, '2026-06-12', 'used_app', 'phone', 2, 2),
      (ben, '2026-03-01', 'rsvp', 'phone', 10, 10), (cat, '2026-03-01', 'rsvp', 'phone', 10, 10), (dan, '2026-03-01', 'rsvp', 'phone', 10, 10), (eve, '2026-03-01', 'rsvp', 'phone', 25, 20),
      (sam, '2026-03-01', 'rsvp', 'phone', 1000, 0), (kim, '2026-06-20', 'rsvp', 'phone', 5, 5);
    j := private.member_counts(ann, pg_temp.zz128_at('2026-07-01 09:00'));
    insert into zz128 values
      ('Ann''s first day, and how far it is counted', (j ->> 'first_day') || ' ' || (j ->> 'counted_to'), '2026-03-01 2026-06-30'),
      ('Ann''s last 30 days: a day on both devices is one day', j ->> 'last_30', jsonb_build_object('days_used', 2, 'things', 12, 'change', 20, 'device', 'phone', 'device_percent', 86)::text),
      ('Ann''s first 90, running totals', (select string_agg((x ->> 'days') || ':' || (x ->> 'things'), ' ' order by (x ->> 'days')::int) from jsonb_array_elements(j -> 'first_90') x), '7:5 15:8 30:8 60:8 90:18'),
      ('... each of the nine, after 15 days', j -> 'first_90' -> 1 ->> 'activities', jsonb_build_object('card_shared', 2, 'connection', 3, 'contact_added', 0, 'event_made', 0, 'rsvp', 3, 'check_in', 0, 'invite_sent', 0, 'board_post', 0, 'wire_reaction', 0)::text),
      ('... beside the average of the five others, Sam and Kim not in it', (select string_agg(distinct (x ->> 'others_average') || ' ' || (x ->> 'others_too_few'), ', ') from jsonb_array_elements(j -> 'first_90') x), '10.0 false'),
      ('no name and no id in it', (j::text ~* '[0-9a-f]{8}-[0-9a-f]{4}-|ann|ben|curator')::text, 'false');
    j := private.member_counts(ann, pg_temp.zz128_at('2026-03-10 09:00'));
    insert into zz128 values
      ('nine days in: only the first column', (select string_agg(coalesce(x ->> 'things', '-'), ' ' order by (x ->> 'days')::int) from jsonb_array_elements(j -> 'first_90') x), '5 - - - -'),
      ('... too new to compare', coalesce(j -> 'last_30' ->> 'change', 'null'), 'null');
    j := private.member_counts(kim, pg_temp.zz128_at('2026-07-01 09:00'));
    insert into zz128 values ('Kim, alone in a role: no average, and it says so', (j -> 'last_30' ->> 'things') || ' ' || (select string_agg(distinct coalesce(x ->> 'others_average', 'null') || ' ' || (x ->> 'others_too_few'), ', ') from jsonb_array_elements(j -> 'first_90') x), '5 null true');
    j := private.member_counts(sam, pg_temp.zz128_at('2026-07-01 09:00'));
    insert into zz128 values ('Sam, a sandbox: Sam''s own numbers, from the day Sam joined', (j ->> 'first_day') || ' ' || (select string_agg(coalesce(x ->> 'things', '-'), ' ' order by (x ->> 'days')::int) from jsonb_array_elements(j -> 'first_90') x), '2026-02-01 0 0 1000 1000 1000');
    update public.profiles set deleting_at = now() where id = gus;
    j := private.member_counts(ann, pg_temp.zz128_at('2026-07-01 09:00'));
    insert into zz128 values ('Gus''s account being deleted: four others, so no average', (select string_agg(distinct coalesce(x ->> 'others_average', 'null') || ' ' || (x ->> 'others_too_few'), ', ') from jsonb_array_elements(j -> 'first_90') x), 'null true');
    update public.profiles set deleting_at = null where id = gus;
    perform pg_temp.zz128_mark(gus, null);
    j := private.member_counts(ann, pg_temp.zz128_at('2026-07-01 09:00'));
    insert into zz128 values ('Gus marked a sandbox: four others, so no average', (select string_agg(distinct coalesce(x ->> 'others_average', 'null') || ' ' || (x ->> 'others_too_few'), ', ') from jsonb_array_elements(j -> 'first_90') x), 'null true');
    delete from private.daily_count_days d where d.day < '2026-03-15';
    insert into zz128 values
      ('Ann''s first days are past 13 months: no first 90', coalesce(private.member_counts(ann, pg_temp.zz128_at('2026-07-01 09:00')) ->> 'first_90', 'null'), 'null'),
      ('a former member', private.member_counts(fay)::text, null), ('nobody', private.member_counts(gen_random_uuid())::text, null),
      ('super users are 10 in a hundred', (select s.super_user_percent::text from private.adoption_settings s), '10');
  exception when others then problems := problems || ('8, one person: ' || sqlerrm); end;

  -- ---------- 9. who made it: as in sandbox_mark_checks.sql, section 8 ----------
  -- One thing a day, all by Cat, who is real: "times/counted". Ann and Dan are real, Sam a sandbox, and bo is the office
  -- account. The start is 3 May. zb is Ann's business, zs is Sam's.
  begin
    truncate private.real_start, private.sandbox_marks;
    truncate private.daily_counts, private.daily_count_days;
    insert into private.daily_count_days (day) values ('2026-04-29');
    bo := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', bo, 'authenticated', 'authenticated', 'zz128.office@example.test', now(), '{}', '{}', now(), now());
    perform private.make_backoffice_admin(bo);
    alter table public.connections disable trigger backoffice_refuse;
    perform pg_temp.zz128_mark(ann, m0); perform pg_temp.zz128_mark(cat, m0); perform pg_temp.zz128_mark(dan, m0); perform pg_temp.zz128_mark(sam, null);
    insert into private.real_start (starts_at) values (pg_temp.zz128_at('2026-05-03 00:00'));
    insert into public.businesses (name, handle, created_by, created_at) values ('Zz128 Sam''s', 'zzd' || substr(md5(random()::text), 1, 12), sam, m0) returning id into zs;
    -- two series Sam made and handed to Ann, their nights made after that; the nights of the second handed on again, to Ben
    insert into public.event_series (host_id, business_id, title, timezone, start_time, starts_on) values (sam, zb, 'Zz128 g', 'Pacific/Auckland', '19:00', current_date + 3) returning id into sg;
    insert into public.event_series (host_id, business_id, title, timezone, start_time, starts_on) values (sam, zb, 'Zz128 h', 'Pacific/Auckland', '19:00', current_date + 3) returning id into sh;
    update public.event_series set created_at = pg_temp.zz128_at('2026-05-20 10:00') where id = sg;
    delete from public.events where series_id in (sg, sh);
    update public.event_series set host_id = ann where id in (sg, sh);
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_at) values (null, sg, zb, sam, ann, m0), (null, sh, zb, sam, ann, m0);
    perform private.fill_series(sg); perform private.fill_series(sh);
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host) select e.id, sh, zb, ann, ben from public.events e where e.series_id = sh;
    insert into public.events (host_id, business_id, title, starts_at, visibility, created_at) values
      (bo, null, 'Zz128 o1', now(), 'members', m0), (bo, null, 'Zz128 o2', now(), 'members', m0), (bo, zs, 'Zz128 o3', now(), 'members', m0), (bo, zb, 'Zz128 o4', now(), 'members', m0),
      (ann, zb, 'Zz128 o5', now(), 'members', m0);
    insert into public.event_handovers (event_id, business_id, from_host, to_host) select e.id, zb, bo, ann from public.events e where e.title = 'Zz128 o5';
    insert into public.rsvps (event_id, profile_id, status, created_at)
      select e.id, cat, 'going', pg_temp.zz128_at(v.day || ' 10:00')
      from (values ('2026-04-30', 'Zz128 o1'), ('2026-05-01', 'Zz128 g'), ('2026-05-02', 'Zz128 h'), ('2026-05-03', 'Zz128 o2'), ('2026-05-04', 'Zz128 o3'), ('2026-05-05', 'Zz128 o4'), ('2026-05-06', 'Zz128 o5')) v (day, title)
      join lateral (select x.id from public.events x where x.title = v.title order by x.starts_at limit 1) e on true;
    -- wires, for Ann's business: built by the office; and by email, forwarded by Sam, from Sam's sender, from Sam's sign-in
    -- address, from Sam's work address, forwarded by the office, and by Ann
    insert into public.wire_senders (address, domain, profile_id) values ('zz128.venue@example.test', 'example.test', null), ('zz128.band@example.test', 'example.test', sam), ('zz128.sam@example.test', 'example.test', null);
    insert into public.wire_inbound (resend_id, from_address, sender_id, forwarded_by)
      select 'zz128-' || v.k, v.sent_from, s.id, v.fwd
      from (values ('08', 'zz128.someone@example.test', 'zz128.venue@example.test', sam), ('09', 'zz128.band@example.test', 'zz128.band@example.test', null), ('10', 'zz128.someone@example.test', 'zz128.sam@example.test', null),
                   ('11', (select we.email from public.work_emails we where we.profile_id = sam), 'zz128.venue@example.test', null), ('12', 'zz128.office@example.test', 'zz128.venue@example.test', bo),
                   ('13', 'zz128.ann@example.test', 'zz128.venue@example.test', ann)) v (k, sent_from, sender, fwd) join public.wire_senders s on s.address = v.sender;
    insert into public.wire_promos (business_id, sender_id, inbound_id, came_in_as, forwarded_by, state, title, published_at)
      select zb, i.sender_id, i.id, 'email', i.forwarded_by, 'published', 'Zz128 w' || right(i.resend_id, 2), m0 from public.wire_inbound i where i.resend_id like 'zz128-%';
    insert into public.wire_promos (business_id, created_by, state, title, published_at) values (zb, bo, 'published', 'Zz128 w07', m0);
    insert into public.wire_reactions (promo_id, profile_id, reaction, at) select w.id, cat, 'into_it', pg_temp.zz128_at('2026-05-' || right(w.title, 2) || ' 10:00') from public.wire_promos w where w.title like 'Zz128 w__';
    -- the office on the other side; the office's board; its post on a board of Ann's; an invite to its event
    insert into public.connections (requester, addressee, status, source, accepted_at) values (bo, cat, 'accepted', 'app', pg_temp.zz128_at('2026-05-14 10:00'));
    insert into public.boards (slug, name, created_by, created_at) values ('zz128-' || substr(md5(random()::text), 1, 8), 'Zz128 office', bo, m0) returning id into x1;
    insert into public.board_posts (board_id, author, kind, title, created_at) values (x1, cat, 'discussion', 'Zz128 there', pg_temp.zz128_at('2026-05-15 10:00'));
    insert into public.boards (slug, name, created_by, created_at) values ('zz128-' || substr(md5(random()::text), 1, 8), 'Zz128 Ann''s', ann, m0) returning id into x1;
    insert into public.board_posts (board_id, author, kind, title, created_at) values (x1, bo, 'discussion', 'Zz128 office post', pg_temp.zz128_at('2026-05-16 09:00')) returning id into x2;
    insert into public.board_replies (post_id, author, body, created_at) values (x2, cat, 'Zz128 answer', pg_temp.zz128_at('2026-05-16 10:00'));
    insert into public.event_invites (event_id, profile_id, invited_by, created_at) select e.id, dan, cat, pg_temp.zz128_at('2026-05-17 10:00') from public.events e where e.title = 'Zz128 o2';
    -- 18 May: each kind that can be done in a thing that names nobody and no business, all in one day
    insert into public.events (host_id, title, starts_at, visibility, created_at) values (bo, 'Zz128 o6', now(), 'members', m0) returning id into x3;
    insert into public.rsvps (event_id, profile_id, status, created_at, checked_in_at) values (x3, cat, 'going', pg_temp.zz128_at('2026-05-18 10:00'), pg_temp.zz128_at('2026-05-18 11:00'));
    insert into public.event_invites (event_id, profile_id, invited_by, created_at) values (x3, dan, cat, pg_temp.zz128_at('2026-05-18 10:00'));
    insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, created_at) values (x3, 'Zz128 guest', 'zz128.guest.o6@example.test', cat, pg_temp.zz128_at('2026-05-18 10:00'));
    select b.id into x1 from public.boards b where b.name = 'Zz128 office';
    insert into public.board_posts (board_id, author, kind, title, created_at) values (x1, cat, 'discussion', 'Zz128 there too', pg_temp.zz128_at('2026-05-18 10:00'));
    insert into public.board_posts (board_id, author, kind, title, created_at) values (x1, bo, 'discussion', 'Zz128 the office''s own', pg_temp.zz128_at('2026-05-18 09:00')) returning id into x2;
    insert into public.board_replies (post_id, author, body, created_at) values (x2, cat, 'Zz128 answer there', pg_temp.zz128_at('2026-05-18 10:00'));
    insert into public.wire_promos (state, title, published_at) values ('published', 'Zz128 nobody''s wire', m0) returning id into x2;
    insert into public.wire_reactions (promo_id, profile_id, reaction, at) values (x2, cat, 'into_it', pg_temp.zz128_at('2026-05-18 10:00'));
    perform private.count_days(pg_temp.zz128_at('2026-05-21 01:00'));
    insert into zz128 select v.what, (select string_agg(c.times || '/' || c.counted, ' ') from private.daily_counts c where c.member_id = cat and c.day = v.day::date), v.want
    from (values ('2026-04-30', 'an RSVP to the office''s own event, before the start', '1/0'), ('2026-05-01', 'to a night of a series a sandbox made, now Ann''s', '1/0'),
      ('2026-05-02', 'to one whose own first hand-over is from Ann', '1/0'), ('2026-05-03', 'to the office''s own event, after the start', '1/1'), ('2026-05-04', 'to the office''s, for a sandbox''s business', '1/0'),
      ('2026-05-05', 'to the office''s, for a real business', '1/1'), ('2026-05-06', 'to one the office made and handed on', '1/1'), ('2026-05-07', 'a wire the office built for a real business', '1/1'),
      ('2026-05-08', 'one a sandbox forwarded', '1/0'), ('2026-05-09', 'one from a sandbox''s sender', '1/0'), ('2026-05-10', 'one from a sandbox''s sign-in address', '1/0'), ('2026-05-11', 'one from a sandbox''s work address', '1/0'),
      ('2026-05-12', 'one the office forwarded', '1/1'), ('2026-05-13', 'one Ann forwarded', '1/1'), ('2026-05-14', 'a connection with the office', '1/0'), ('2026-05-15', 'a post on the office''s board', '1/1'),
      ('2026-05-16', 'an answer to the office''s post', '1/1'), ('2026-05-17', 'an invite to the office''s event', '1/1')) v (day, what, want);
    insert into zz128 values
      ('a series is made by whoever had it first', pg_temp.zz128_day(sam, '2026-05-20') || ', and Ann: ' || coalesce(pg_temp.zz128_day(ann, '2026-05-20'), 'none'), 'event_made unknown 1/1, and Ann: none'),
      ('done in what names nobody, after the start', pg_temp.zz128_day(cat, '2026-05-18'),
        'board_post unknown 2/2, check_in unknown 1/1, invite_sent unknown 2/2, rsvp unknown 1/1, wire_reaction unknown 1/1'),
      ('the office has no rows', (select count(*)::text from private.daily_counts c where c.member_id = bo), '0');
    -- the same days with no start set: a thing that names nobody has no moment, so nothing done in it counts
    truncate private.real_start;
    insert into zz128 values
      ('no start set: done in what names nobody', (select string_agg(d.activity || ' ' || d.times || '/' || d.counted, ', ' order by d.activity collate "C") from private.day_rows('2026-05-18', '2026-05-18') d where d.member_id = cat),
        'board_post 2/0, check_in 1/0, invite_sent 2/0, rsvp 1/0, wire_reaction 1/0'),
      ('... an RSVP to the office''s event for a business marked real through its maker still counts', (select string_agg(d.activity || ' ' || d.times || '/' || d.counted, ', ') from private.day_rows('2026-05-05', '2026-05-05') d where d.member_id = cat), 'rsvp 1/1');
    insert into private.real_start (starts_at) values (pg_temp.zz128_at('2026-05-03 00:00'));
  exception when others then problems := problems || ('9, who made it: ' || sqlerrm); end;

  -- ---------- 10. made real from an earlier moment, and the days counted again ----------
  begin
    -- Sam makes two events for the business Sam made, Cat goes to one, and Ann makes one of Ann's own; Dan says no
    insert into public.events (host_id, business_id, title, starts_at, visibility, created_at) values (sam, zs, 'Zz128 s1', now(), 'members', pg_temp.zz128_at('2026-05-21 09:00')) returning id into x1;
    insert into public.events (host_id, business_id, title, starts_at, visibility, created_at) values (sam, zs, 'Zz128 s2', now(), 'members', pg_temp.zz128_at('2026-05-22 09:00')) returning id into x2;
    insert into public.events (host_id, title, starts_at, visibility, created_at) values (ann, 'Zz128 s3', now(), 'members', pg_temp.zz128_at('2026-05-22 09:00')) returning id into x3;
    insert into public.rsvps (event_id, profile_id, status, created_at) values (x1, cat, 'going', pg_temp.zz128_at('2026-05-21 10:00')), (x1, dan, 'not_going', pg_temp.zz128_at('2026-05-21 10:00'));
    perform private.count_days(pg_temp.zz128_at('2026-05-23 01:00'));
    insert into zz128 values
      ('Sam a sandbox: what Sam did with Sam''s own business', pg_temp.zz128_day(sam, '2026-05-21') || ', ' || pg_temp.zz128_day(sam, '2026-05-22'), 'event_made unknown 1/0, event_made unknown 1/0'),
      ('... and Cat, who went', pg_temp.zz128_day(cat, '2026-05-21'), 'rsvp unknown 1/0');
    delete from public.events where id in (x2, x3);
    update public.rsvps set status = 'going' where event_id = x1 and profile_id = dan;
    select md5(string_agg(m::text, '|' order by m.month, m.kind)) into txt from public.activity_monthly m;
    select count(*) || ' ' || sum(c.times) into txt2 from private.daily_counts c;
    n := private.count_days_again();
    insert into zz128 values ('nothing set since: counting again changes nothing', n::text, '0');
    perform pg_temp.zz128_mark(sam, pg_temp.zz128_at('2026-05-04 00:00'));
    n := private.count_days_again('2026-06-01', '2026-06-30');
    insert into zz128 values ('only the days asked for: one that isn''t there', n::text, '0');
    n := private.count_days_again('2026-05-21', '2026-05-22');
    insert into zz128 values
      ('two days again: Sam''s and Cat''s rows', n::text, '2'),
      ('Sam, and the business with Sam, real from 4 May: Sam''s own count is right', pg_temp.zz128_day(sam, '2026-05-21'), 'event_made unknown 1/1'), ('... and Cat''s', pg_temp.zz128_day(cat, '2026-05-21'), 'rsvp unknown 1/1'),
      ('the day whose event was deleted keeps its numbers: Sam''s', pg_temp.zz128_day(sam, '2026-05-22'), 'event_made unknown 1/0'), ('... and Ann''s', pg_temp.zz128_day(ann, '2026-05-22'), 'event_made unknown 1/1'),
      ('Dan''s no that became a yes: still no row', pg_temp.zz128_day(dan, '2026-05-21'), null), ('a day not asked for', pg_temp.zz128_day(cat, '2026-05-08'), 'wire_reaction unknown 1/0');
    perform private.count_days_again();
    insert into zz128 values
      ('every day again: the wire Sam forwarded', pg_temp.zz128_day(cat, '2026-05-08'), 'wire_reaction unknown 1/1'), ('... not what came before Sam was real', pg_temp.zz128_day(cat, '2026-05-01'), 'rsvp unknown 1/0'),
      ('no row added, and the first numbers as they were', (select count(*) || ' ' || sum(c.times) from private.daily_counts c), txt2),
      ('the monthly totals too', (select md5(string_agg(m::text, '|' order by m.month, m.kind)) from public.activity_monthly m), txt);
    n := private.count_days_again();
    insert into zz128 values ('counting again twice changes nothing', n::text, '0');
    perform pg_temp.zz128_mark(sam, null);
    n := private.count_days_again();   -- on its own: a statement that calls it and reads the rows could see them as they were
    insert into zz128 values ('Sam a sandbox again: nothing is lowered', n::text || ' ' || pg_temp.zz128_day(cat, '2026-05-21'), '0 rsvp unknown 1/1');
  exception when others then problems := problems || ('10, counted again: ' || sqlerrm); end;

  -- ---------- 11. what is stored, and who may read or call any of it ----------
  begin
    insert into zz128 values
      ('the columns: nothing says which card, event, board, wire or person', (select string_agg(a.attname, ' ' order by a.attnum) from pg_attribute a where a.attrelid = to_regclass('private.daily_counts') and a.attnum > 0 and not a.attisdropped), 'member_id day activity device times counted'),
      ('an index on the day', (select count(*)::text from pg_index i where i.indrelid = to_regclass('private.daily_counts') and pg_get_indexdef(i.indexrelid) like '%(day)'), '1'),
      ('row security, and no policy', (select count(*)::text from pg_class c where c.oid in (to_regclass('private.daily_counts'), to_regclass('private.daily_count_days'), to_regclass('private.adoption_settings'))
        and c.relrowsecurity and not exists (select 1 from pg_policy p where p.polrelid = c.oid)), '3');
    insert into private.admins (user_id, kind) values (gus, 'super'), (eve, 'staff');
    n := 0; n2 := 0;
    for r in select * from (values ('signed out', '{"role":"anon"}', 'anon'), ('a member', json_build_object('sub', ann, 'role', 'authenticated')::text, 'authenticated'),
        ('a staff admin', json_build_object('sub', eve, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, 'authenticated'),
        ('the super admin', json_build_object('sub', gus, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, 'authenticated')) v (whom, claims, as_role) loop
      foreach q in array array['select 1 from private.daily_counts', 'select 1 from private.daily_count_days', 'select 1 from private.adoption_settings', 'select 1 from public.activity_monthly',
                               'insert into private.daily_count_days (day) values (now()::date)', 'select private.count_days()', 'select private.count_days_again()', 'select 1 from private.day_rows(now()::date, now()::date)', 'select private.activity_rollup()',
                               'select 1 from private.daily_things(now()::date, now()::date)', format('select private.member_counts(%L)', ann),
                               'select private.app_day(now())', 'select private.app_day_start(now()::date)', 'select private.counted_activities()'] loop
        n2 := n2 + 1;
        begin
          perform set_config('request.jwt.claims', r.claims, true);
          perform set_config('role', r.as_role, true);
          execute q;
          reset role;
          problems := problems || (r.whom || ' ran: ' || q);
        exception when insufficient_privilege then n := n + 1; when others then reset role; problems := problems || (r.whom || ', ' || q || ': ' || sqlerrm); end;
        reset role;
      end loop;
    end loop;
    perform set_config('request.jwt.claims', '{}', true);
    insert into zz128 values ('tries refused', n::text, n2::text);
    select string_agg(x.whom || ' ' || p.priv || ' ' || t.tbl, ', ') into txt from unnest(array['anon', 'authenticated']) x (whom),
      unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) p (priv),
      unnest(array['private.daily_counts', 'private.daily_count_days', 'private.adoption_settings', 'public.activity_monthly']) t (tbl)
    where has_table_privilege(x.whom, t.tbl, p.priv) or (p.priv in ('SELECT', 'INSERT', 'UPDATE', 'REFERENCES') and has_any_column_privilege(x.whom, t.tbl, p.priv));
    insert into zz128 values ('table grants', txt, null);
    select string_agg(x.whom || ' ' || f.fn, ', ') into txt from unnest(array['anon', 'authenticated']) x (whom),
      unnest(array['private.app_day(timestamptz)', 'private.app_day_start(date)', 'private.counted_activities()', 'private.daily_things(date, date)', 'private.day_rows(date, date)', 'private.count_days(timestamptz)', 'private.count_days_again(date, date)',
                   'private.activity_rollup()', 'private.member_counts(uuid, timestamptz)']) f (fn) where has_function_privilege(x.whom, f.fn, 'execute');
    insert into zz128 values ('functions open', txt, null);
  exception when others then reset role; problems := problems || ('11, who may read: ' || sqlerrm); end;

  -- every answer against the one it should be
  for r in select * from zz128 loop
    if r.got is not distinct from r.want then ok := ok + 1;
    else problems := problems || format('%s: %s, not %s', r.what, coalesce(r.got, 'nothing'), coalesce(r.want, 'nothing')); end if;
  end loop;
