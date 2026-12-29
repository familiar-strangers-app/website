-- Checks for the sandbox_mark migration (new look, ticket 133, part 1): who counts as real, and from when.
--
-- HOW A LATER COUNT COPIES THIS. Section 8 has a check for each kind of thing. Copy the one nearest to yours, query and
-- rows both, into your own checks.
--   1. Ask private.who_counts() once, in "with w as materialized (select * from private.who_counts())", and join to
--      it. Never call it, or private.counts_from, once for each row.
--   2. A plain join for every person and business the thing always has: a sandbox has no row in w, so the thing drops out.
--      Whoever made it is one of them, always, even when the business it is for is real, unless that is the office account.
--   3. For one it may not have, a left join and a line of its own: (e.business_id is null or b.business_id is not null).
--      greatest() skips a null, so without that line a sandbox business would vanish from it and the thing would count.
--   4. The date the number already uses is at or after greatest(…) of the first moments. When nobody is named and no
--      business either, at or after the start: coalesce(greatest(…), the newest row of private.real_start).
--      With no start set that is null: such a thing has no moment and doesn't count. Compared by itself, a null is never
--      at or before a date. But when it goes into another greatest(), as an event's or a board's does for an RSVP or an
--      invite to it, it would be skipped: require it to be not null first (from_at is not null).
--   5. Who is in each kind of thing. Where more than one person is named, every one of them must count.
--      * A connection or a request: requester and addressee (face_owner is always one of them). The event, the share and
--        the introduction it came through say how it came about, like who brought whom in: not compared.
--      * An introduction: introducer, person_a and person_b.
--      * An event: whoever made it, and its business. host_id is who runs it now, so it is only the last place to look:
--          a night of a series: the first from_host of the series in event_handovers (event_id empty, the same series_id).
--          The series makes its nights in the name of whoever hosts it that day, with no row of their own, so a
--          night's own rows, where there are any, can start with a later host;
--          then the first from_host of the event's own rows; then host_id.
--      * A series: the first from_host of its own rows, then host_id; and its business.
--      * An event's venue and the partners named on it are NOT compared: neither made it, and it isn't theirs.
--      * A board: created_by, and its business if it has one. Moderators come and go: not compared.
--      * A list of people: created_by, its owner or its business.
--      * A wire: created_by when it was built here. One that came by email has none: forwarded_by, the sender row's
--        profile_id, and any member whose sign-in or work address is the one it came from (the sender row's address, or
--        from_address on the email itself). The last matters because profile_id and forwarded_by are filled only when
--        the email was read and the member was known by then. And its business if it has one. Who published, edited,
--        approved or claimed it, and who brought the sender in, didn't make it: not compared. One known only by its
--        address loses its sandbox when that account is deleted, since the address goes with it: from then on the wire
--        goes by its business, or by its date.
--      * An RSVP: who gave it, and the event's maker and business.
--      * An invite: invited_by, who it is to (nobody, for a guest who isn't on the app), and everyone in what it is to: the
--        event's maker and business, the board's, or the business whose team it is.
--      * Joining: the person who joined, never who brought them. A follow: the follower and the business.
--      * Not here, so work them out when a count needs them: following a person, and an event's organizers.
--   6. The office account. A thing it made, sent or forwarded has no maker, as a business it made hasn't: it goes by
--      whatever else is named on it, or by its date against the start when nothing is. So a real member's RSVP to an event
--      the office hosts counts, and a newsletter it forwards for a real business is that business's. Hence the two joins
--      for a maker: to profiles, "and not backoffice", then to w, with (mp.id is null or m.member_id is not null). That
--      takes in a thing with no maker on its row too. The office is never counted as a person: where someone is one of
--      the people in a thing, not its maker (a connection, all three in an introduction, whoever an invite is to, whoever
--      an RSVP or a follow is by), the join to w stays plain.
--   7. In your own checks, empty the two stores first and set the start and the marks yourself, as sections 1 and 2 do.
--
-- The cast. Ann joined at nine in the morning in Auckland on the day of the start, an hour after it; Cat joined at the
-- start exactly; Ben a minute before it; Eve weeks before it; Dana after it, brought in by Ben; Max after it, marked a
-- sandbox, and deletes his account; Sue a super admin; Stan a staff admin; the office account.
-- Holds on a database that already has the migration, whatever rows its stores have. Nothing here is kept.
-- declare: ann uuid; ben uuid; cat uuid; eve uuid; dana uuid; max_ uuid; sue uuid; stan uuid; bo uuid; s0 timestamptz := timestamptz '2026-03-02 08:00 Pacific/Auckland'; t1 timestamptz := timestamptz '2026-03-10 12:00 Pacific/Auckland'; t2 timestamptz := timestamptz '2026-04-10 12:00 Pacific/Auckland'; t3 timestamptz := timestamptz '2026-05-10 12:00 Pacific/Auckland'; t0 timestamptz := timestamptz '2026-01-10 12:00 Pacific/Auckland'; b1 uuid; b2 uuid; b3 uuid; b4 uuid; b5 uuid; b6 uuid; b7 uuid; m1 uuid; m2 uuid; o1 uuid; o2 uuid; o3 uuid; o4 uuid; o5 uuid; o6 uuid; o7 uuid; r record; n int; n2 int; txt text; q text; sg uuid; sh uuid; si uuid;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);
  truncate private.real_start, private.sandbox_marks;   -- both stores empty, as the day they are made; rolled back

  -- what was asked, the answer, the answer it should be: compared at the end of each section
  create temp table zz133 (what text, got text, want text);
  -- a business: who made it, when, and its main page. Made with somebody signed up as its first admin, then given its
  -- maker, so no maker and the office account can be tried too
  create or replace function pg_temp.zz133_biz(p_admin uuid, p_maker uuid, p_made timestamptz, p_main uuid default null) returns uuid language plpgsql as $zz$
  declare b uuid;
  begin
    insert into public.businesses (name, handle, created_by, created_at)
    values ('Zz133 business', 'zzb' || substr(md5(random()::text), 1, 12), p_admin, p_made) returning id into b;
    update public.businesses set created_by = p_maker, parent_id = p_main where id = b;
    return b;
  end $zz$;
  -- a row by hand: with a moment, real from it; without, a sandbox
  create or replace function pg_temp.zz133_mark(p_member uuid, p_business uuid, p_moment timestamptz, p_by uuid default null) returns void language sql as $zz$
    insert into private.sandbox_marks (profile_id, business_id, sandbox, first_moment, set_by) values (p_member, p_business, p_moment is null, p_moment, p_by) $zz$;
  create or replace function pg_temp.zz133_claims(who uuid) returns text language sql as $zz$
    select json_build_object('sub', who, 'role', 'authenticated', 'aal', 'aal2',
      'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text $zz$;
  -- an office can only be put under a main page by its admins, one level down; these checks need shapes the app refuses
  alter table public.businesses disable trigger businesses_check_parent;
  -- nobody can connect with the office account or be introduced to it; section 8 shows such a row wouldn't count
  alter table public.connections disable trigger backoffice_refuse;
  alter table public.introductions disable trigger backoffice_refuse;

  -- ---------- 1. nothing set: letting someone in works, and everyone is a sandbox ----------
  ann := pg_temp.test_member('zz133.ann', 'Ann', 'Zzsandbox');
  ben := pg_temp.test_member('zz133.ben', 'Ben', 'Zzsandbox', p_work_email => true);
  cat := pg_temp.test_member('zz133.cat', 'Cat', 'Zzsandbox');
  eve := pg_temp.test_member('zz133.eve', 'Eve', 'Zzsandbox');
  dana := pg_temp.test_member('zz133.dana', 'Dana', 'Zzsandbox');
  max_ := pg_temp.test_member('zz133.max', 'Max', 'Zzsandbox', p_business => 'Zz133 Max business');
  sue := pg_temp.test_member('zz133.sue', 'Sue', 'Zzsandbox');
  stan := pg_temp.test_member('zz133.stan', 'Stan', 'Zzsandbox');
  insert into private.admins (user_id, kind) values (sue, 'super'), (stan, 'staff');
  bo := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', bo, 'authenticated', 'authenticated', 'zz133.office@example.test', now(), '{}', '{}', now(), now());
  perform private.make_backoffice_admin(bo);
  begin
    insert into zz133 values
      ('approved and in, with both stores empty', (select count(*)::text from public.signups s join public.profiles p on p.joined_signup = s.id where p.id = ann and s.approved), '1'),
      ('rows written to the stores by people joining', ((select count(*) from private.real_start) + (select count(*) from private.sandbox_marks))::text, '0'),
      -- no trigger on a sign-up, a sign-in or a profile, and not the approval itself, asks who counts
      ('steps of joining that ask who counts', (select string_agg(p.proname, ', ') from pg_proc p
        where p.prosrc ~ 'who_counts|counts_from|real_start|sandbox_marks'
          and (p.oid in (select t.tgfoid from pg_trigger t where t.tgrelid in ('public.signups'::regclass, 'public.profiles'::regclass, 'auth.users'::regclass))
               or p.proname like 'admin_signup_decide%')), null),
      ('no start: everyone who counts', (select count(*)::text from private.who_counts()), '0'),
      ('no start: a member', private.counts_from(ann)::text, null),
      ('no start: a business', private.counts_from(p_business => (select id from public.businesses where created_by = max_))::text, null);
  exception when others then problems := problems || ('1, nothing set: ' || sqlerrm); end;

  -- ---------- 2. the start ----------
  update public.profiles set created_at = s0 + interval '1 hour' where id = ann;
  update public.profiles set created_at = s0 - interval '1 minute' where id = ben;
  update public.profiles set created_at = s0 where id = cat;
  update public.profiles set created_at = t0 where id = eve;
  update public.profiles set created_at = s0 + interval '2 days' where id in (dana, max_);
  begin
    insert into private.real_start (starts_at, set_by) values (t3, sue);
    insert into zz133 values ('a later start: Ann', private.counts_from(ann)::text, null);
    insert into private.real_start (starts_at, set_by) values (s0, sue);   -- the row added last holds, though its moment is earlier
    insert into zz133 values
      ('Ann joins at nine in Auckland, the day before by the database''s date', private.counts_from(ann)::text, (s0 + interval '1 hour')::text),
      ('... and it is the day before in UTC', ((s0 + interval '1 hour') at time zone 'UTC')::date::text, '2026-03-01'),
      ('Cat joins at the start', private.counts_from(cat)::text, s0::text),
      ('Ben joins a minute before', private.counts_from(ben)::text, null),
      ('the office account, made after the start', private.counts_from(bo)::text, null),
      ('nobody asked about', private.counts_from()::text, null);
    begin insert into private.real_start (starts_at, set_by) values (clock_timestamp() + interval '1 minute', sue);
      problems := problems || 'a start still to come was taken'::text;
    exception when check_violation then ok := ok + 1; end;
    begin insert into private.real_start (starts_at, set_by, set_at) values (clock_timestamp() + interval '1 day', sue, clock_timestamp() + interval '2 days');
      problems := problems || 'a start still to come was taken with a set_at of its own'::text;
    exception when check_violation then ok := ok + 1; end;
  exception when others then problems := problems || ('2, the start: ' || sqlerrm); end;

  -- ---------- 3. a member set by hand ----------
  begin
    perform pg_temp.zz133_mark(ann, null, null, sue);
    insert into zz133 values ('Ann, joined after, marked a sandbox (what Ann did before is out too: no first moment)', private.counts_from(ann)::text, null);
    perform pg_temp.zz133_mark(ann, null, s0 + interval '1 hour', sue);
    insert into zz133 values ('the mark on Ann taken off: the moment Ann had', private.counts_from(ann)::text, (s0 + interval '1 hour')::text);
    perform pg_temp.zz133_mark(eve, null, t2, sue);
    insert into zz133 values ('Eve, joined before, made real', private.counts_from(eve)::text, t2::text);
    perform pg_temp.zz133_mark(eve, null, t1, sue);
    insert into zz133 values ('Eve, an earlier moment picked', private.counts_from(eve)::text, t1::text);
    -- two rows with the same time on them, in one transaction and one statement: the second is the newest
    insert into private.sandbox_marks (profile_id, sandbox, first_moment, set_by) values (dana, false, t2, sue), (dana, true, null, sue);
    insert into zz133 values ('Dana, real then a sandbox in one statement', private.counts_from(dana)::text, null);
    insert into private.sandbox_marks (profile_id, sandbox, first_moment, set_by) values (dana, true, null, sue), (dana, false, t1, sue);
    insert into zz133 values ('Dana, a sandbox then real in one statement', private.counts_from(dana)::text, t1::text);
    perform pg_temp.zz133_mark(bo, null, t1, sue);
    insert into zz133 values ('the office account with a row that says real', private.counts_from(bo)::text, null);
  exception when others then problems := problems || ('3, a member by hand: ' || sqlerrm); end;

  -- ---------- 4. a business ----------
  -- Ann counts from an hour after the start, Dana and Eve from t1, Ben never
  begin
    b1 := pg_temp.zz133_biz(ann, ann, t2);      -- Ann's
    b2 := pg_temp.zz133_biz(ann, eve, t0);     -- Eve's, made before the start
    b3 := pg_temp.zz133_biz(ann, ben, t2);      -- Ben's, with a real admin
    b4 := pg_temp.zz133_biz(ann, null, t2);     -- no maker
    b5 := pg_temp.zz133_biz(ann, null, t0);
    b6 := pg_temp.zz133_biz(ann, bo, t2);       -- the office account's
    b7 := pg_temp.zz133_biz(ann, bo, t0);
    insert into zz133 values
      ('made by someone real: from its making', private.counts_from(p_business => b1)::text, t2::text),
      ('made before the start by someone made real: from the maker''s moment', private.counts_from(p_business => b2)::text, t1::text),
      ('made by a sandbox after the start, a real admin', private.counts_from(p_business => b3)::text, null),
      ('no maker, made after the start', private.counts_from(p_business => b4)::text, t2::text),
      ('no maker, made before', private.counts_from(p_business => b5)::text, null),
      ('the office account''s, made after', private.counts_from(p_business => b6)::text, t2::text),
      ('the office account''s, made before', private.counts_from(p_business => b7)::text, null);
    perform pg_temp.zz133_mark(null, b3, t3, sue);
    insert into zz133 values
      ('made by a sandbox, with a row that says real', private.counts_from(p_business => b3)::text, null),
      ('greatest() skips a null, so it would have said the row''s moment', greatest(private.counts_from(ben), t3)::text, t3::text);
    -- another owner and another admin: nothing changes
    insert into public.business_members (business_id, profile_id, role) values (b3, dana, 'admin'), (b1, ben, 'admin');
    delete from public.business_members where business_id in (b1, b3) and profile_id = ann;
    insert into zz133 values
      ('Ben''s, run by Dana now', private.counts_from(p_business => b3)::text, null),
      ('Ann''s, run by Ben now', private.counts_from(p_business => b1)::text, t2::text);
    -- its own row, when its maker counts
    perform pg_temp.zz133_mark(null, b1, null, sue);
    insert into zz133 values ('someone real''s, marked a sandbox', private.counts_from(p_business => b1)::text, null);
    perform pg_temp.zz133_mark(null, b1, t3, sue);
    insert into zz133 values ('... and made real again, from later', private.counts_from(p_business => b1)::text, t3::text);
    perform pg_temp.zz133_mark(null, b2, s0, sue);
    insert into zz133 values ('a real row from before its maker''s moment', private.counts_from(p_business => b2)::text, t1::text);
    -- with no maker its own row decides
    perform pg_temp.zz133_mark(null, b4, null, sue); perform pg_temp.zz133_mark(null, b5, t1, sue);
    perform pg_temp.zz133_mark(null, b6, null, sue); perform pg_temp.zz133_mark(null, b7, t1, sue);
    insert into zz133 values
      ('no maker, marked a sandbox', private.counts_from(p_business => b4)::text, null),
      ('no maker, made real', private.counts_from(p_business => b5)::text, t1::text),
      ('the office account''s, marked a sandbox', private.counts_from(p_business => b6)::text, null),
      ('the office account''s, made real', private.counts_from(p_business => b7)::text, t1::text);
    -- a real row dated before the business was made: from its making
    o7 := pg_temp.zz133_biz(ann, null, t2); perform pg_temp.zz133_mark(null, o7, t1, sue);
    insert into zz133 values ('no maker, a real row from before it was made', private.counts_from(p_business => o7)::text, t2::text);
    o7 := pg_temp.zz133_biz(ann, bo, t2); perform pg_temp.zz133_mark(null, o7, t1, sue);
    insert into zz133 values ('the office account''s, a real row from before it was made', private.counts_from(p_business => o7)::text, t2::text);
    o7 := pg_temp.zz133_biz(ann, dana, t2); perform pg_temp.zz133_mark(null, o7, t1, sue);
    insert into zz133 values ('someone real''s, a real row from before it was made', private.counts_from(p_business => o7)::text, t2::text);
    -- the maker made real: the business too, from the same moment (one with no row of its own, made before it)
    o7 := pg_temp.zz133_biz(ann, ben, t0);
    insert into zz133 values ('Ben''s other one, while Ben is a sandbox', private.counts_from(p_business => o7)::text, null);
    perform pg_temp.zz133_mark(ben, null, t2, sue);
    insert into zz133 values
      ('Ben made real: Ben', private.counts_from(ben)::text, t2::text),
      ('Ben made real: the business, from the same moment', private.counts_from(p_business => o7)::text, t2::text),
      ('Ben made real: the one with a later row of its own', private.counts_from(p_business => b3)::text, t3::text);
    perform pg_temp.zz133_mark(ben, null, null, sue);
    insert into zz133 values ('Ben a sandbox again: the business', private.counts_from(p_business => o7)::text, null);
  exception when others then problems := problems || ('4, a business: ' || sqlerrm); end;

  -- ---------- 5. offices ----------
  begin
    m1 := pg_temp.zz133_biz(ann, ann, t2);           -- a real main page, from t2
    m2 := pg_temp.zz133_biz(ann, ben, t2);           -- a sandbox's
    o1 := pg_temp.zz133_biz(ann, dana, t1, m1);      -- Dana counts from t1, made at t1: the main page is the latest
    o2 := pg_temp.zz133_biz(ann, ben, t2, m1);       -- a sandbox's office of a real main page
    o3 := pg_temp.zz133_biz(ann, null, t0, m1);     -- no maker
    o4 := pg_temp.zz133_biz(ann, bo, t0, m1);       -- the office account's
    o5 := pg_temp.zz133_biz(ann, dana, t3, m2);      -- a real person's office of a sandbox's main page
    o6 := pg_temp.zz133_biz(ann, null, t3, m2);
    insert into zz133 values
      ('an office waits for its main page', private.counts_from(p_business => o1)::text, t2::text),
      ('a sandbox''s office of a real main page', private.counts_from(p_business => o2)::text, null),
      ('no maker, made before: from its main page''s moment', private.counts_from(p_business => o3)::text, t2::text),
      ('the office account''s, made before: from its main page''s moment', private.counts_from(p_business => o4)::text, t2::text),
      ('someone real''s office of a sandbox main page', private.counts_from(p_business => o5)::text, null),
      ('no maker, a sandbox main page', private.counts_from(p_business => o6)::text, null);
    -- made after its main page's moment: from its own making
    o7 := pg_temp.zz133_biz(ann, null, t3, m1);
    insert into zz133 values ('no maker, made after its main page counted', private.counts_from(p_business => o7)::text, t3::text);
    perform pg_temp.zz133_mark(null, o7, t2, sue);
    insert into zz133 values ('... with a real row from before it was made', private.counts_from(p_business => o7)::text, t3::text);
    o7 := pg_temp.zz133_biz(ann, bo, t3, m1);
    insert into zz133 values ('the office account''s, made after its main page counted', private.counts_from(p_business => o7)::text, t3::text);
    perform pg_temp.zz133_mark(null, o3, null, sue); perform pg_temp.zz133_mark(null, o4, t3, sue);
    perform pg_temp.zz133_mark(null, o5, t3, sue); perform pg_temp.zz133_mark(null, o6, t3, sue);
    perform pg_temp.zz133_mark(null, o2, t3, sue);
    insert into zz133 values
      ('no maker, marked a sandbox', private.counts_from(p_business => o3)::text, null),
      ('the office account''s, made real from later', private.counts_from(p_business => o4)::text, t3::text),
      ('someone real''s, made real, a sandbox main page', private.counts_from(p_business => o5)::text, null),
      ('no maker, made real, a sandbox main page', private.counts_from(p_business => o6)::text, null),
      ('a sandbox''s, made real, a real main page', private.counts_from(p_business => o2)::text, null);
    perform pg_temp.zz133_mark(null, m1, null, sue);
    insert into zz133 values ('the main page marked a sandbox: its office', private.counts_from(p_business => o1)::text, null);
    perform pg_temp.zz133_mark(null, m1, t2, sue);
    -- an office of an office, a page that points at itself, and pages in a circle: each has an answer
    o7 := pg_temp.zz133_biz(ann, ann, s0, o1);
    insert into zz133 values ('an office of an office', private.counts_from(p_business => o7)::text, t2::text);
    update public.businesses set parent_id = o7 where id = o7;
    insert into zz133 values ('a page that points at itself', private.counts_from(p_business => o7)::text, private.counts_from(ann)::text);
    update public.businesses set parent_id = o1 where id = m1;   -- m1 is o1's main page, and o1 is m1's
    insert into zz133 values
      ('in a circle, one side', private.counts_from(p_business => m1)::text, t2::text),
      ('in a circle, the other', private.counts_from(p_business => o1)::text, t2::text);
    o7 := pg_temp.zz133_biz(ann, null, t2);
    update public.businesses set parent_id = o7 where id = o7;
    insert into zz133 values ('its own main page, no maker: nothing says it is real', private.counts_from(p_business => o7)::text, null);
    update public.businesses set parent_id = null where id in (m1, o7);
  exception when others then problems := problems || ('5, offices: ' || sqlerrm); end;

  -- ---------- 6. the two forms say the same, for everyone on this database ----------
  begin
    select count(*), count(*) filter (where a.first_moment is distinct from w1.first_moment) into n, n2
    from (select p.id, null::uuid as bid, private.counts_from(p.id) as first_moment from public.profiles p
          union all select null, b.id, private.counts_from(p_business => b.id) from public.businesses b) a
    left join private.who_counts() w1 on w1.member_id = a.id or w1.business_id = a.bid;
    if n2 = 0 and n = (select count(*) from public.profiles) + (select count(*) from public.businesses) then ok := ok + 1;
    else problems := problems || format('one at a time and all at once differ on %s of %s', n2, n); end if;
    insert into zz133 values
      ('asked for Ann, Ben and one business', (select string_agg(coalesce(case w2.member_id when ann then 'Ann' when ben then 'Ben' end, case when w2.business_id = b1 then 'b1' end, '?'), ' ' order by w2.member_id is null)
        from private.who_counts(array[ann, ben], array[b1]) w2), 'Ann b1'),
      ('asked for no one', (select count(*)::text from private.who_counts('{}', '{}')), '0');
    begin
      perform private.counts_from(ann, b1);
      problems := problems || 'counts_from took a member and a business at once'::text;
    exception when invalid_parameter_value then ok := ok + 1; end;
  exception when others then problems := problems || ('6, the two forms: ' || sqlerrm); end;

  -- ---------- 7. the rows stay as they were put ----------
  begin
    n := 0;
    foreach q in array array['update private.real_start set starts_at = starts_at', 'delete from private.real_start',
                             'update private.sandbox_marks set sandbox = sandbox', 'delete from private.sandbox_marks'] loop
      begin execute q; problems := problems || ('ran: ' || q); exception when insufficient_privilege then n := n + 1; end;
    end loop;
    if n = 4 then ok := ok + 1; end if;
    n := 0;
    -- both, neither, real with no moment, a sandbox with one, a moment still to come
    foreach q in array array[format('(%L, %L, true, null)', ann, b1), '(null, null, true, null)', format('(%L, null, false, null)', ann),
                             format('(%L, null, true, now())', ann), format('(%L, null, false, clock_timestamp() + interval ''1 minute'')', ann)] loop
      begin execute 'insert into private.sandbox_marks (profile_id, business_id, sandbox, first_moment) values ' || q;
        problems := problems || ('a misshapen mark was taken: ' || q);
      exception when check_violation then n := n + 1; end;
    end loop;
    if n = 5 then ok := ok + 1; end if;
    -- a business that is removed takes its marks, and only its own
    n := (select count(*) from private.sandbox_marks where business_id is distinct from b7);
    delete from public.businesses where id = b7;
    if not exists (select 1 from private.sandbox_marks where business_id = b7) and n = (select count(*) from private.sandbox_marks) then ok := ok + 1;
    else problems := problems || 'a removed business and its marks'::text; end if;
  exception when others then problems := problems || ('7, the rows: ' || sqlerrm); end;
  -- a deleted account keeps its mark, and so do the business it made and the people it marked
  begin
    select id into o7 from public.businesses where created_by = max_;
    insert into zz133 values ('Max before the mark', private.counts_from(max_)::text, (s0 + interval '2 days')::text);
    perform pg_temp.zz133_mark(max_, null, null, sue); perform pg_temp.zz133_mark(cat, null, null, max_);
    insert into private.real_start (starts_at, set_by) values (s0, max_);
    delete from auth.users where id = max_;
    insert into zz133 values
      ('Max is a former member', (select (deleted_at is not null)::text from public.profiles where id = max_), 'true'),
      ('Max, account deleted, is still a sandbox', private.counts_from(max_)::text, null),
      ('... with the row there', (select count(*)::text from private.sandbox_marks where profile_id = max_ and sandbox), '1'),
      ('the business Max made is still one', private.counts_from(p_business => o7)::text, null),
      ('... and Max is still its maker', (select (created_by = max_)::text from public.businesses where id = o7), 'true'),
      ('someone Max marked keeps the mark', private.counts_from(cat)::text, null),
      ('the start Max set still holds', private.counts_from(ann)::text, (s0 + interval '1 hour')::text),
      ('who set each is still on the row', ((select count(*) from private.sandbox_marks where set_by = max_) + (select count(*) from private.real_start where set_by = max_))::text, '2'),
      ('the deletion rules for the two stores', (select string_agg(tbl || '.' || col || ' ' || action, ', ' order by tbl, col) from private.former_member_rules where tbl in ('private.real_start', 'private.sandbox_marks')),
        'private.real_start.set_by keep, private.sandbox_marks.profile_id keep, private.sandbox_marks.set_by keep');
  exception when others then problems := problems || ('7, a deleted account: ' || sqlerrm); end;

  -- ---------- 8. what counts, one thing at a time ----------
  -- Ann counts from an hour after the start, Dana and Eve from t1; Ben is a sandbox. b1 is Ann's; b2 is Eve's, from t1.
  -- bo is the office account. Each query is a view only so that the last check here can ask them all again, with no start.
  begin
    perform pg_temp.zz133_mark(null, b1, null, sue);   -- b1 is a demo: a real person's business, a sandbox by itself
    -- a connection: both people, and the day it was accepted
    insert into public.connections (requester, addressee, status, source, created_at, accepted_at) values
      (ann, dana, 'accepted', 'app', t2, t2), (ann, eve, 'accepted', 'app', s0 + interval '3 days', s0 + interval '3 days'), (ben, dana, 'accepted', 'app', t2, t2), (bo, dana, 'accepted', 'app', t2, t2);
    create temp view zz133_connections as
    with w as materialized (select * from private.who_counts())
    select string_agg(p.first_name || ' and ' || p2.first_name, ', ') as got
    from public.connections c join w a on a.member_id = c.requester join w d on d.member_id = c.addressee
    join public.profiles p on p.id = c.requester join public.profiles p2 on p2.id = c.addressee
    where c.status = 'accepted' and c.accepted_at >= greatest(a.first_moment, d.first_moment) and p2.last_name = 'Zzsandbox';
    insert into zz133 values ('connections: not with a sandbox, for Dana either, nor with the office, and not from before Eve was real', (select got from zz133_connections), 'Ann and Dana');

    -- an introduction: all three
    insert into public.introductions (introducer, person_a, person_b, note, created_at) values
      (ann, dana, eve, 'Zz133 a', t2), (ben, dana, ann, 'Zz133 b', t2), (ann, ben, dana, 'Zz133 c', t2), (ann, eve, ben, 'Zz133 d', t2), (bo, ann, dana, 'Zz133 e', t2), (ann, bo, dana, 'Zz133 f', t2);
    create temp view zz133_introductions as
    with w as materialized (select * from private.who_counts())
    select string_agg(substr(i.note, 7, 1), ' ' order by i.note) as got
    from public.introductions i join w m on m.member_id = i.introducer join w pa on pa.member_id = i.person_a join w pb on pb.member_id = i.person_b
    where i.created_at >= greatest(m.first_moment, pa.first_moment, pb.first_moment) and i.note like 'Zz133 _';
    insert into zz133 values ('introductions: not by or to a sandbox or the office', (select got from zz133_introductions), 'a');

    -- an event: whoever made it, its business if it has one, and the day it is on. One was handed on by the sandbox who
    -- made it
    insert into public.events (host_id, business_id, title, starts_at, visibility) values
      (ann, null, 'Zz133 a: Ann''s own', t2, 'members'), (ann, b2, 'Zz133 b: Ann''s, a real business', t2, 'members'),
      (ben, b2, 'Zz133 c: a sandbox''s, a real business', t2, 'members'), (ann, b1, 'Zz133 d: Ann''s, a demo', t2, 'members'),
      (eve, b2, 'Zz133 e: before Eve was real', s0 + interval '3 days', 'members'), (ann, b2, 'Zz133 f: handed on to Ann', t2, 'members'),
      (bo, null, 'Zz133 j: the office''s own', t2, 'members'), (bo, b2, 'Zz133 k: the office''s, a real business', t2, 'members'),
      (bo, b1, 'Zz133 l: the office''s, a demo', t2, 'members'), (bo, null, 'Zz133 m: the office''s own, before the start', t0, 'members');
    insert into public.event_handovers (event_id, business_id, from_host, to_host)
      select e.id, b2, ben, ann from public.events e where e.title = 'Zz133 f: handed on to Ann';
    -- three series, whose nights the app makes (private.fill_series). g: Ben's, handed on to Ann, and its nights made after
    -- that. h: Ben's, handed on to Ann, its nights made then, and handed on again, nights and all, to Eve. i: Ann's own.
    insert into public.event_series (host_id, business_id, title, timezone, start_time, starts_on)
      values (ben, b2, 'Zz133 g: a sandbox''s series', 'Pacific/Auckland', '19:00', current_date + 3) returning id into sg;
    insert into public.event_series (host_id, business_id, title, timezone, start_time, starts_on)
      values (ben, b2, 'Zz133 h: a sandbox''s series, twice on', 'Pacific/Auckland', '19:00', current_date + 3) returning id into sh;
    insert into public.event_series (host_id, business_id, title, timezone, start_time, starts_on)
      values (ann, b2, 'Zz133 i: Ann''s series', 'Pacific/Auckland', '19:00', current_date + 3) returning id into si;
    insert into public.event_series (host_id, business_id, title, timezone, start_time, starts_on) values
      (bo, b2, 'Zz133 n: the office''s series', 'Pacific/Auckland', '19:00', current_date + 3), (bo, b1, 'Zz133 o: the office''s, a demo', 'Pacific/Auckland', '19:00', current_date + 3);
    delete from public.events where series_id in (sg, sh);
    update public.event_series set host_id = ann where id in (sg, sh);
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_at)
      values (null, sg, b2, ben, ann, t1), (null, sh, b2, ben, ann, t1), (null, sh, b2, ann, eve, t2);
    perform private.fill_series(sg); perform private.fill_series(sh);
    insert into public.event_handovers (event_id, series_id, business_id, from_host, to_host, handed_at)
      select e.id, sh, b2, ann, eve, t2 from public.events e where e.series_id = sh;
    update public.events set host_id = eve where series_id = sh;
    update public.event_series set host_id = eve where id = sh;
    insert into zz133 values
      ('nights of g: in Ann''s name, with no hand-over of their own', (select (count(*) > 0 and bool_and(e.host_id = ann) and not exists (select 1 from public.event_handovers h join public.events e2 on e2.id = h.event_id where e2.series_id = sg))::text
        from public.events e where e.series_id = sg), 'true'),
      ('nights of h: their own first hand-over is from Ann', (select (count(*) > 0 and bool_and(e.host_id = eve))::text from public.events e where e.series_id = sh), 'true');
    create temp view zz133_events as
    with w as materialized (select * from private.who_counts())
    select string_agg(distinct substr(e.title, 7, 1), ' ') as got
    from public.events e
    left join lateral (select h.from_host from public.event_handovers h where h.event_id is null and h.series_id = e.series_id order by h.handed_at, h.id limit 1) ser on true
    left join lateral (select h.from_host from public.event_handovers h where h.event_id = e.id order by h.handed_at, h.id limit 1) own on true
    left join public.profiles mp on mp.id = coalesce(ser.from_host, own.from_host, e.host_id) and not mp.backoffice   -- the office: no maker
    left join w m on m.member_id = mp.id
    left join w b on b.business_id = e.business_id
    where (mp.id is null or m.member_id is not null) and (e.business_id is null or b.business_id is not null)
      and e.starts_at >= coalesce(greatest(m.first_moment, b.first_moment), (select s.starts_at from private.real_start s order by s.id desc limit 1))
      and e.title like 'Zz133 %';
    insert into zz133 values ('events: not one a sandbox made for a real business, handed on or not, nor a night of a series a sandbox made, nor a demo''s; the office''s go by the business or the start', (select got from zz133_events), 'a b i j k n');

    -- a series: whoever made it, its business, and the day it was made
    create temp view zz133_series as
    with w as materialized (select * from private.who_counts())
    select string_agg(substr(s.title, 7, 1), ' ' order by s.title) as got
    from public.event_series s
    left join lateral (select h.from_host from public.event_handovers h where h.event_id is null and h.series_id = s.id order by h.handed_at, h.id limit 1) ser on true
    left join public.profiles mp on mp.id = coalesce(ser.from_host, s.host_id) and not mp.backoffice
    left join w m on m.member_id = mp.id join w b on b.business_id = s.business_id
    where (mp.id is null or m.member_id is not null) and s.created_at >= greatest(m.first_moment, b.first_moment) and s.title like 'Zz133 %';
    insert into zz133 values ('series: not one a sandbox made and handed on; the office''s by its business', (select got from zz133_series), 'i n');

    -- a board: whoever made it, its business if it has one, and the day it was made
    insert into public.boards (slug, name, created_by, business_id, created_at)
      select 'zz133-' || k || '-' || substr(md5(random()::text), 1, 8), 'Zz133 ' || k, maker, biz, made
      from (values ('a', ann, null::uuid, t2), ('b', ann, b2, t2), ('c', ben, b2, t2), ('d', ann, b1, t2), ('e', eve, b2, t0),
                   ('f', bo, null, t2), ('g', bo, b2, t2), ('h', bo, b1, t2), ('i', bo, null, t0)) v (k, maker, biz, made);
    create temp view zz133_boards as
    with w as materialized (select * from private.who_counts())
    select string_agg(substr(d.name, 7, 1), ' ' order by d.name) as got
    from public.boards d left join public.profiles mp on mp.id = d.created_by and not mp.backoffice left join w m on m.member_id = mp.id
    left join w b on b.business_id = d.business_id
    where (mp.id is null or m.member_id is not null) and (d.business_id is null or b.business_id is not null)
      and d.created_at >= coalesce(greatest(m.first_moment, b.first_moment), (select s.starts_at from private.real_start s order by s.id desc limit 1))
      and d.name like 'Zz133 _';
    insert into zz133 values ('boards', (select got from zz133_boards), 'a b f g');

    -- a list of people: whoever made it, its owner or its business, and the day it was made
    insert into public.lists (owner, business_id, name, created_by, created_at) values
      (ann, null, 'Zz133 a', ann, t2), (null, b2, 'Zz133 b', ann, t2), (null, b2, 'Zz133 c', ben, t2), (null, b1, 'Zz133 d', ann, t2), (null, b2, 'Zz133 e', eve, t0), (ben, null, 'Zz133 f', ann, t2),
      (bo, null, 'Zz133 g', bo, t2), (null, b2, 'Zz133 h', bo, t2), (null, b1, 'Zz133 i', bo, t2), (bo, null, 'Zz133 j', bo, t0);
    create temp view zz133_lists as
    with w as materialized (select * from private.who_counts())
    select string_agg(substr(l.name, 7, 1), ' ' order by l.name) as got
    from public.lists l left join public.profiles mp on mp.id = l.created_by and not mp.backoffice left join w m on m.member_id = mp.id
    left join public.profiles op on op.id = l.owner and not op.backoffice left join w o on o.member_id = op.id left join w b on b.business_id = l.business_id
    where (mp.id is null or m.member_id is not null) and (op.id is null or o.member_id is not null) and (l.business_id is null or b.business_id is not null)
      and l.created_at >= coalesce(greatest(m.first_moment, o.first_moment, b.first_moment), (select s.starts_at from private.real_start s order by s.id desc limit 1))
      and l.name like 'Zz133 _';
    insert into zz133 values ('lists', (select got from zz133_lists), 'a b g h');

    -- a wire: the day it was published. It may have a business, people who made or sent it, both or neither; with neither,
    -- its date against the start
    insert into public.wire_promos (business_id, created_by, state, title, published_at) values
      (b2, ann, 'published', 'Zz133 a', t2), (b2, null, 'published', 'Zz133 b', t2), (b2, ben, 'published', 'Zz133 c', t2), (b1, ann, 'published', 'Zz133 d', t2),
      (null, null, 'published', 'Zz133 e', t2), (null, null, 'published', 'Zz133 f', t0), (null, ben, 'published', 'Zz133 g', t2), (b2, null, 'published', 'Zz133 h', s0 + interval '3 days'),
      (b2, bo, 'published', 'Zz133 n', t2);
    -- ... and by email, for a real business. i: forwarded by Ben. j: from an address the sender row says is Ben's. k: from
    -- Ben's sign-in address, and l: forwarded from Ben's work address, both before either was known to be Ben's. m:
    -- forwarded by Ann, from a venue that is nobody's. o to s: forwarded by the office, for a real business, for nobody, for
    -- a demo, from Ben's address for a real business, and for nobody before the start
    insert into public.wire_senders (address, domain, profile_id) values ('zz133.venue@example.test', 'example.test', null),
      ('zz133.band@example.test', 'example.test', ben), ('zz133.ben@example.test', 'example.test', null);
    insert into public.wire_inbound (resend_id, from_address, sender_id, forwarded_by)
      select 'zz133-' || v.k, v.sent_from, s.id, v.fwd
      from (values ('i', 'zz133.someone@example.test', 'zz133.venue@example.test', ben), ('j', 'zz133.band@example.test', 'zz133.band@example.test', null),
                   ('k', 'zz133.ben@example.test', 'zz133.ben@example.test', null), ('l', 'zz133.ben@work.example.test', 'zz133.venue@example.test', null),
                   ('m', 'zz133.ann@example.test', 'zz133.venue@example.test', ann),
                   ('o', 'zz133.office@example.test', 'zz133.venue@example.test', bo), ('p', 'zz133.office@example.test', 'zz133.venue@example.test', bo),
                   ('q', 'zz133.office@example.test', 'zz133.venue@example.test', bo), ('r', 'zz133.office@example.test', 'zz133.band@example.test', bo),
                   ('s', 'zz133.office@example.test', 'zz133.venue@example.test', bo)) v (k, sent_from, sender, fwd)
      join public.wire_senders s on s.address = v.sender;
    insert into public.wire_promos (business_id, sender_id, inbound_id, came_in_as, forwarded_by, state, title, published_at)
      select case right(i.resend_id, 1) when 'q' then b1 when 'p' then null when 's' then null else b2 end, i.sender_id, i.id, 'email', i.forwarded_by, 'published',
        'Zz133 ' || right(i.resend_id, 1), case right(i.resend_id, 1) when 's' then t0 else t2 end from public.wire_inbound i where i.resend_id like 'zz133-_';
    create temp view zz133_wires as
    with w as materialized (select * from private.who_counts()),
    addresses (address, who) as (
      select lower(u.email), u.id from auth.users u join public.profiles p on p.id = u.id
      union select lower(we.email), we.profile_id from public.work_emails we),
    named (wire, who) as (   -- everyone who made it or sent it in; the office is left out in the next step
      select x.id, v.who from public.wire_promos x left join public.wire_senders s on s.id = x.sender_id
        cross join lateral (values (x.created_by), (x.forwarded_by), (s.profile_id)) v (who) where v.who is not null
      union
      select x.id, a.who from public.wire_promos x left join public.wire_senders s on s.id = x.sender_id left join public.wire_inbound i on i.id = x.inbound_id
        cross join lateral (values (lower(s.address)), (lower(i.from_address))) v (address) join addresses a on a.address = v.address),
    makers as (
      select d.wire, bool_and(m.member_id is not null) as all_count, max(m.first_moment) as from_at
      from named d join public.profiles mp on mp.id = d.who and not mp.backoffice left join w m on m.member_id = mp.id group by d.wire)
    select string_agg(substr(x.title, 7, 1), ' ' order by x.title) as got
    from public.wire_promos x left join makers k on k.wire = x.id left join w b on b.business_id = x.business_id
    where (k.wire is null or k.all_count) and (x.business_id is null or b.business_id is not null)
      and x.published_at >= coalesce(greatest(k.from_at, b.first_moment), (select s.starts_at from private.real_start s order by s.id desc limit 1))
      and x.title like 'Zz133 _';
    insert into zz133 values ('wires: not one a sandbox built, forwarded or sent from an address of theirs; the office''s by what else is named', (select got from zz133_wires), 'a b e m n o p');

    -- an invite to an event: who sent it, who it is to, and the event's own people. The letters are in the message.
    -- l, n, o and p are from the office, o and p to its own event. a and g are to an event of Ann's; d to one Ben made and handed on; e to a demo's; f and h are from or to Ben
    insert into public.event_invites (event_id, profile_id, invited_by, business_id, message, created_at)
      select e.id, v.invitee, v.inviter, e.business_id, 'Zz133 ' || v.k, t2
      from (values ('a', 'b', ann, dana), ('d', 'f', ann, dana), ('e', 'd', ann, dana), ('f', 'b', ben, eve), ('h', 'b', ann, ben), ('l', 'k', bo, dana), ('n', 'k', bo, ben), ('p', 'j', bo, dana)) v (k, event, inviter, invitee)
      join public.events e on e.title like 'Zz133 ' || v.event || ':%';
    insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id, message, created_at)
      select e.id, 'Zz133 guest', 'zz133.guest.' || v.k || '@example.test', v.inviter, e.business_id, 'Zz133 ' || v.k, t2
      from (values ('g', 'b', ann), ('j', 'b', ben), ('k', 'f', ann), ('o', 'j', bo)) v (k, event, inviter) join public.events e on e.title like 'Zz133 ' || v.event || ':%';
    create temp view zz133_event_invites as
    with w as materialized (select * from private.who_counts()),
    real_events as (   -- the event's own people, as above, without its date
      select e.id, coalesce(greatest(m.first_moment, b.first_moment), (select s.starts_at from private.real_start s order by s.id desc limit 1)) as from_at
      from public.events e
      left join lateral (select h.from_host from public.event_handovers h where h.event_id is null and h.series_id = e.series_id order by h.handed_at, h.id limit 1) ser on true
      left join lateral (select h.from_host from public.event_handovers h where h.event_id = e.id order by h.handed_at, h.id limit 1) own on true
      left join public.profiles mp on mp.id = coalesce(ser.from_host, own.from_host, e.host_id) and not mp.backoffice   -- the office: no maker
      left join w m on m.member_id = mp.id
      left join w b on b.business_id = e.business_id
      where (mp.id is null or m.member_id is not null) and (e.business_id is null or b.business_id is not null)),
    invites as (
      select i.event_id, i.invited_by, i.profile_id, i.message, i.created_at from public.event_invites i
      union all select g.event_id, g.invited_by, null, g.message, g.created_at from public.guest_invites g)
    select string_agg(substr(i.message, 7, 1), ' ' order by i.message) as got
    from invites i join real_events e on e.id = i.event_id and e.from_at is not null
    left join public.profiles mp on mp.id = i.invited_by and not mp.backoffice left join w m on m.member_id = mp.id left join w g on g.member_id = i.profile_id
    where (mp.id is null or m.member_id is not null) and (i.profile_id is null or g.member_id is not null) and i.created_at >= greatest(m.first_moment, g.first_moment, e.from_at)
      and i.message like 'Zz133 _';
    insert into zz133 values ('invites to an event, guests'' too', (select got from zz133_event_invites), 'a g l o p');

    -- an RSVP: who gave it, and the event's own people. To the office's own event (j), its event for a real business (k) and
    -- for a demo (l), and to a sandbox's (c)
    insert into public.rsvps (event_id, profile_id, status, visibility, created_at)
      select e.id, v.who, 'going', 'public', t2 from (values ('j', dana), ('j', ben), ('k', dana), ('l', dana), ('c', dana)) v (event, who)
      join public.events e on e.title like 'Zz133 ' || v.event || ':%';
    create temp view zz133_rsvps as
    with w as materialized (select * from private.who_counts()),
    real_events as (   -- the event's own people, as above, without its date
      select e.id, coalesce(greatest(m.first_moment, b.first_moment), (select s.starts_at from private.real_start s order by s.id desc limit 1)) as from_at
      from public.events e
      left join lateral (select h.from_host from public.event_handovers h where h.event_id is null and h.series_id = e.series_id order by h.handed_at, h.id limit 1) ser on true
      left join lateral (select h.from_host from public.event_handovers h where h.event_id = e.id order by h.handed_at, h.id limit 1) own on true
      left join public.profiles mp on mp.id = coalesce(ser.from_host, own.from_host, e.host_id) and not mp.backoffice   -- the office: no maker
      left join w m on m.member_id = mp.id
      left join w b on b.business_id = e.business_id
      where (mp.id is null or m.member_id is not null) and (e.business_id is null or b.business_id is not null))
    select string_agg(substr(e2.title, 7, 1) || ' ' || p.first_name, ', ' order by e2.title) as got
    from public.rsvps r2 join real_events e on e.id = r2.event_id and e.from_at is not null join w g on g.member_id = r2.profile_id
    join public.events e2 on e2.id = r2.event_id join public.profiles p on p.id = r2.profile_id
    where r2.created_at >= greatest(g.first_moment, e.from_at) and e2.title like 'Zz133 %';
    insert into zz133 values ('RSVPs: a real member''s to the office''s events, not to a demo''s or a sandbox''s', (select got from zz133_rsvps), 'j Dana, k Dana');

    -- an invite to a board, or to a team: the same, with the board's own people or the business
    insert into public.board_invites (board_id, profile_id, invited_by, created_at)
      select d.id, v.invitee, v.inviter, t2 from (values ('b', ann, dana), ('b', ben, eve), ('b', dana, ben), ('c', ann, dana), ('d', ann, dana), ('f', bo, dana), ('f', bo, ben)) v (board, inviter, invitee)
      join public.boards d on d.name = 'Zz133 ' || v.board;
    create temp view zz133_board_invites as
    with w as materialized (select * from private.who_counts())
    select string_agg(substr(d.name, 7, 1) || ' ' || p.first_name, ', ' order by d.name) as got
    from public.board_invites i join public.boards d on d.id = i.board_id join public.profiles p on p.id = i.profile_id
    left join public.profiles mp on mp.id = i.invited_by and not mp.backoffice left join w m on m.member_id = mp.id join w g on g.member_id = i.profile_id
    left join public.profiles cp on cp.id = d.created_by and not cp.backoffice left join w c on c.member_id = cp.id left join w b on b.business_id = d.business_id
    cross join lateral (select coalesce(greatest(c.first_moment, b.first_moment), (select s.starts_at from private.real_start s order by s.id desc limit 1)) as from_at) of_board   -- the board's own people
    where of_board.from_at is not null and (mp.id is null or m.member_id is not null) and (cp.id is null or c.member_id is not null) and (d.business_id is null or b.business_id is not null)
      and i.created_at >= greatest(m.first_moment, g.first_moment, of_board.from_at)
      and d.name like 'Zz133 _';
    insert into zz133 values ('invites to a board', (select got from zz133_board_invites), 'b Dana, f Dana');
    insert into public.team_invites (business_id, profile_id, invited_by, title, created_at) values
      (b2, dana, ann, 'Zz133 a', t2), (b2, cat, ben, 'Zz133 b', t2), (b2, ben, ann, 'Zz133 c', t2), (b1, dana, ann, 'Zz133 d', t2), (b2, eve, bo, 'Zz133 e', t2);
    create temp view zz133_team_invites as
    with w as materialized (select * from private.who_counts())
    select string_agg(substr(i.title, 7, 1), ' ' order by i.title) as got
    from public.team_invites i left join public.profiles mp on mp.id = i.invited_by and not mp.backoffice left join w m on m.member_id = mp.id
    join w g on g.member_id = i.profile_id join w b on b.business_id = i.business_id
    where (mp.id is null or m.member_id is not null) and i.created_at >= greatest(m.first_moment, g.first_moment, b.first_moment) and i.title like 'Zz133 _';
    insert into zz133 values ('invites to a team', (select got from zz133_team_invites), 'a e');

    -- joining goes by the person who joined, never by who brought them
    update public.profiles set brought_in_by = ben where id = dana;
    create temp view zz133_joining as
    with w as materialized (select * from private.who_counts())
    select string_agg(p.first_name || coalesce(', brought in by ' || br.first_name, ''), ' ') as got
    from public.profiles p join w m on m.member_id = p.id left join public.profiles br on br.id = p.brought_in_by
    where p.last_name = 'Zzsandbox' and p.first_name in ('Dana', 'Ben');
    insert into zz133 values ('Dana, brought in by a sandbox, counts, and who brought Dana is still there', (select got from zz133_joining), 'Dana, brought in by Ben');

    -- what still stands counts from when both count: Eve, a follower since January, is one from t1 on
    insert into public.business_follows (business_id, profile_id, created_at) values (b2, eve, t0), (b2, ben, t0), (b2, ann, t2);
    create temp view zz133_followers as
    with w as materialized (select * from private.who_counts())
    select string_agg(p.first_name || ' ' || to_char(greatest(f.created_at, m.first_moment, b.first_moment) at time zone 'Pacific/Auckland', 'DD Mon'), ', ' order by p.first_name) as got
    from public.business_follows f join w m on m.member_id = f.profile_id join w b on b.business_id = f.business_id
    join public.profiles p on p.id = f.profile_id where p.last_name = 'Zzsandbox';
    insert into zz133 values ('followers, and the day each counts from', (select got from zz133_followers), 'Ann 10 Apr, Eve 10 Mar');
    insert into zz133 values
      ('nothing was taken away: the follows', (select count(*)::text from public.business_follows where business_id = b2), '3'),
      ('... and the connections', (select count(*)::text from public.connections where source = 'app' and requester in (ann, ben) and addressee in (dana, eve)), '3');

    -- all of them again with no start, when Ann, Dana, Eve and b2 still count, made real by hand. A thing with nobody
    -- named has no moment, so it doesn't count and nor does an RSVP or an invite to it: event j, the RSVP to it and
    -- invites o and p; board f and the invite to it; list g; wires e and p. The rest is as above
    truncate private.real_start;   -- rolled back
    select string_agg(v.kind || ': ' || coalesce(v.got, 'none'), '; ' order by v.n) into txt
    from (values
        (1, 'connections', (select got from zz133_connections)),
        (2, 'introductions', (select got from zz133_introductions)),
        (3, 'events', (select got from zz133_events)),
        (4, 'series', (select got from zz133_series)),
        (5, 'boards', (select got from zz133_boards)),
        (6, 'lists', (select got from zz133_lists)),
        (7, 'wires', (select got from zz133_wires)),
        (8, 'event invites', (select got from zz133_event_invites)),
        (9, 'rsvps', (select got from zz133_rsvps)),
        (10, 'board invites', (select got from zz133_board_invites)),
        (11, 'team invites', (select got from zz133_team_invites)),
        (12, 'joining', (select got from zz133_joining)),
        (13, 'followers', (select got from zz133_followers))) v (n, kind, got);
    insert into zz133 values ('with no start', txt, 'connections: Ann and Dana; introductions: a; events: a b i k n; series: i n; boards: a b g; lists: a b h; wires: a b m n o; '
      || 'event invites: a g l; rsvps: k Dana; board invites: b Dana; team invites: a e; joining: Dana, brought in by Ben; followers: Ann 10 Apr, Eve 10 Mar');
  exception when others then problems := problems || ('8, what counts: ' || sqlerrm); end;

  -- ---------- 9. nobody reads the stores or asks who counts ----------
  begin
    n := 0;
    for r in select * from (values ('signed out', '{"role":"anon"}', 'anon'), ('a member', pg_temp.zz133_claims(ann), 'authenticated'),
                                   ('a staff admin', pg_temp.zz133_claims(stan), 'authenticated'), ('the super admin', pg_temp.zz133_claims(sue), 'authenticated')) v (whom, claims, as_role) loop
      foreach q in array array['select 1 from private.real_start', 'select 1 from private.sandbox_marks', 'select 1 from private.who_counts()',
                               format('select private.counts_from(%L)', ann), 'select private.sandbox_rows_stay()',
                               'insert into private.real_start (starts_at) values (now())', format('insert into private.sandbox_marks (profile_id, sandbox) values (%L, true)', ann)] loop
        begin
          perform set_config('request.jwt.claims', r.claims, true);
          perform set_config('role', r.as_role, true);
          execute q;
          reset role;
          problems := problems || (r.whom || ' ran: ' || q);
        exception when insufficient_privilege then n := n + 1; end;
        reset role;
      end loop;
    end loop;
    perform set_config('request.jwt.claims', '{}', true);
    if n = 28 then ok := ok + 1; else problems := problems || format('%s of 28 tries refused', n); end if;
    select string_agg(who || ' ' || p || ' ' || t, ', ') into txt from unnest(array['anon', 'authenticated']) who,
      unnest(array['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN']) p,
      unnest(array['private.real_start', 'private.sandbox_marks']) t
    where has_table_privilege(who, t, p) or (p in ('SELECT', 'INSERT', 'UPDATE', 'REFERENCES') and has_any_column_privilege(who, t, p));
    if txt is null then ok := ok + 1; else problems := problems || ('table grants: ' || txt); end if;
    select string_agg(who || ' ' || f, ', ') into txt from unnest(array['anon', 'authenticated']) who,
      unnest(array['private.who_counts(uuid[], uuid[])', 'private.counts_from(uuid, uuid)', 'private.sandbox_rows_stay()']) f where has_function_privilege(who, f, 'execute');
    if txt is null then ok := ok + 1; else problems := problems || ('functions open: ' || txt); end if;
    select count(*) into n from pg_class c where c.oid in ('private.real_start'::regclass, 'private.sandbox_marks'::regclass)
      and c.relrowsecurity and not exists (select 1 from pg_policy p where p.polrelid = c.oid);
    if n = 2 then ok := ok + 1; else problems := problems || format('row security with no policy on %s of 2 tables', n); end if;
  exception when others then reset role; problems := problems || ('9, who may ask: ' || sqlerrm); end;

  -- every answer against the one it should be
  for r in select * from zz133 loop
    if r.got is not distinct from r.want then ok := ok + 1;
    else problems := problems || format('%s: %s, not %s', r.what, coalesce(r.got, 'nothing'), coalesce(r.want, 'nothing')); end if;
  end loop;
