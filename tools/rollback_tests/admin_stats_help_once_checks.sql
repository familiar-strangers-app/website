-- Checks for the admin_stats_help_once migration (review fixes, ticket 22): Admin Stats' help panel reads the period
-- once, so the call stays fast as the activity log grows, and every number it gives is what it gave before.
-- Which check is which:
--   1. Same numbers, on a small fixed set. Seven test members (pg_temp.test_member) in two test cities, with
--      hand-built visits, activity and anonymous help reads in Jan to Mar 2021, a range nothing else on staging uses
--      (checked empty first: if it isn't, the check is skipped, never passed). admin_stats is called as an admin with
--      two-factor claims, over that range, for both test cities ('zz22 %') and for one ('Zz22 Town'), and the whole
--      answer is compared with the values written below, which are what the old body gives on this set. Left out of
--      the comparison, because they count the whole database whatever the period or city: 'cities', and
--      'feedback' -> 'unread' and 'top' (checked for shape only). Filled in when the check runs, because they move with
--      the calendar or the help content: 'members_by_month' (relative to today: the test members, made today, count in
--      this month only) and each article's title (read from public.help_articles, as the function does).
--      The set covers: a read followed by a matching action inside 7 days (A, E, G for your-card; B for
--      getting-started); an action at exactly the read's time and one at exactly 7 days after it (B, your-card: both
--      edges are strict); a matching action before the read (A for events, C's second getting-started read); one more
--      than 7 days after (C); a matching action by someone who never read that article (D; A, E and G for
--      getting-started); two reads of one article by one member (A your-card, C getting-started); one member reading
--      two articles (A, B, E); a reader who isn't in "active" (E: their visit started before the period); an active
--      member who read nothing (F, and D); an article help_did doesn't know (G, zz22-unknown-article); reads with no
--      article name (G, four); helpful and not-helpful votes; anonymous reads inside and outside the period, both
--      edges; and a city filter that leaves G out. Read counts differ between articles, so the order is the same
--      whether or not equal counts are tie-broken.
--   2. Fast with help reads in the data. 50 more members (one insert each for sign-in rows and profiles) in a third
--      test city, and a generated set in 2018 with the mix the code review measured: each visit 1 'open', 11 'view'
--      (one of them a help read in 1 visit in 30) and 2 actions. admin_stats is called over 2018 for that city and
--      timed with clock_timestamp() (statement_timeout can't cut off one statement inside a block). The size is chosen
--      so the old body takes several times the limit yet still answers, and the new one is far under it.
-- Run without the migration (the old body) check 1 passes and check 2 fails on its time. Nothing here is kept.
-- declare: adm uuid; cl_adm text; ma uuid; mb uuid; mc uuid; md uuid; me uuid; mf uuid; mg uuid; va uuid; vb uuid; vc uuid; vd uuid; ve uuid; vf uuid; vg uuid; ans jsonb; want jsonb; got jsonb; mbm jsonb; miss text; pm uuid[]; n_vis int; lim_ms int; t_start timestamptz; ms int; n_rows bigint; n_help bigint; slugs text[];

  perform set_config('request.jwt.claims', '{}', true);
  select a.user_id into adm from private.admins a join public.profiles p on p.id = a.user_id order by a.user_id limit 1;
  cl_adm := json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text;
  -- the parts of one answer that the fixed set decides: all but the counts of the whole database; titles checked apart
  create or replace function pg_temp.zz22_fixed(a jsonb) returns jsonb language sql as $fn$
    select jsonb_set(a - 'cities', '{feedback}', jsonb_build_object('bugs', a -> 'feedback' -> 'bugs')) $fn$;
  -- the expected help array with each title read the way admin_stats reads it
  create or replace function pg_temp.zz22_titled(h jsonb) returns jsonb language sql as $fn$
    select coalesce(jsonb_agg(e || jsonb_build_object('title', (select max(t.title) from public.help_articles t
                                                                 where t.slug = e ->> 'slug' and t.locale = 'en')) order by i), '[]'::jsonb)
    from jsonb_array_elements(h) with ordinality x(e, i) $fn$;
  -- which top-level keys differ, with what came back (for the problem line)
  create or replace function pg_temp.zz22_diff(got jsonb, want jsonb) returns text language sql as $fn$
    select string_agg(k || '=' || coalesce(got -> k, 'null'::jsonb)::text, ' | ' order by k)
    from (select jsonb_object_keys(got) k union select jsonb_object_keys(want)) ks
    where got -> k is distinct from want -> k $fn$;

  if adm is null then problems := problems || 'no admin with a profile to call admin_stats as'::text; end if;

  -- run twice: both checks below run against the migration applied a second time
-- migration again

  -- 1. Same numbers, on a small fixed set ------------------------------------------------------------------------------
  begin
    if exists (select 1 from public.activity where at >= '2020-12-01' and at < '2021-05-01')
       or exists (select 1 from public.visits where started_at >= '2020-12-01' and started_at < '2021-05-01')
       or exists (select 1 from public.help_anon_reads where day >= '2020-12-01' and day < '2021-05-01')
       or exists (select 1 from public.help_missed_searches where day >= '2020-12-01' and day < '2021-05-01')
       or exists (select 1 from public.feedback where created_at >= '2020-12-01' and created_at < '2021-05-01') then
      skipped := skipped || 'same numbers (Dec 2020 to Apr 2021 holds rows already)'::text;
    else
      ma := pg_temp.test_member('zz22.a', 'Ada', p_city => 'Zz22 Town');
      mb := pg_temp.test_member('zz22.b', 'Bo', p_city => 'Zz22 Town');
      mc := pg_temp.test_member('zz22.c', 'Cy', p_city => 'Zz22 Town');
      md := pg_temp.test_member('zz22.d', 'Di', p_city => 'Zz22 Town');
      me := pg_temp.test_member('zz22.e', 'Ed', p_city => 'Zz22 Town');
      mf := pg_temp.test_member('zz22.f', 'Fa', p_city => 'Zz22 Town');
      mg := pg_temp.test_member('zz22.g', 'Gu', p_city => 'Zz22 Other');
      va := gen_random_uuid(); vb := gen_random_uuid(); vc := gen_random_uuid(); vd := gen_random_uuid();
      ve := gen_random_uuid(); vf := gen_random_uuid(); vg := gen_random_uuid();
      insert into public.visits (id, profile_id, started_at, last_at, actions) values
        (va, ma, '2021-01-15 09:00+00', '2021-01-15 09:00+00', 0), (vb, mb, '2021-01-15 09:00+00', '2021-01-15 09:00+00', 0),
        (vc, mc, '2021-01-15 09:00+00', '2021-01-15 09:00+00', 0), (vd, md, '2021-01-15 09:00+00', '2021-01-15 09:00+00', 0),
        (ve, me, '2020-12-31 00:00+00', '2020-12-31 00:00+00', 0),   -- E's visit starts before the period: E isn't active
        (vf, mf, '2021-01-15 09:00+00', '2021-01-15 09:00+00', 0), (vg, mg, '2021-01-15 09:00+00', '2021-01-15 09:00+00', 0);
      insert into public.activity (visit_id, profile_id, kind, target, at) values
        (va, ma, 'open', null, '2021-01-15 09:00+00'),
        (va, ma, 'rsvp_going', null, '2021-01-20 10:00+00'),                          -- before A's events read
        (va, ma, 'help_read', 'your-card', '2021-02-01 10:00+00'),
        (va, ma, 'share_copy', null, '2021-02-02 10:00+00'),                          -- a day after: did after
        (va, ma, 'help_read', 'events-and-your-event-log', '2021-02-03 10:00+00'),
        (va, ma, 'help_read', 'your-card', '2021-02-10 10:00+00'),                    -- the same article again
        (va, ma, 'help_helpful', 'your-card', '2021-02-10 10:05+00'),
        (vb, mb, 'help_read', 'your-card', '2021-02-01 12:00+00'),
        (vb, mb, 'share_show', null, '2021-02-01 12:00+00'),                          -- at the read's own time: not after
        (vb, mb, 'help_not_helpful', 'your-card', '2021-02-01 12:05+00'),
        (vb, mb, 'help_read', 'getting-started', '2021-02-02 09:00+00'),
        (vb, mb, 'share_copy', null, '2021-02-08 12:00+00'),                          -- your-card + exactly 7 days: not after;
                                                                                      -- getting-started + 6 days: after
        (vc, mc, 'help_read', 'getting-started', '2021-02-05 10:00+00'),
        (vc, mc, 'share_copy', null, '2021-02-20 10:00+00'),                          -- 15 days after: too late
        (vc, mc, 'help_read', 'getting-started', '2021-02-25 10:00+00'),              -- the share is before this one
        (vc, mc, 'help_not_helpful', 'getting-started', '2021-02-25 10:05+00'),
        (vd, md, 'open', null, '2021-01-15 09:00+00'),
        (vd, md, 'share_copy', null, '2021-02-15 10:00+00'),                          -- never read anything
        (vd, md, 'connect_request', null, '2021-02-16 10:00+00'),
        (ve, me, 'help_read', 'your-card', '2021-01-02 12:00+00'),
        (ve, me, 'help_read', 'events-and-your-event-log', '2021-01-02 12:10+00'),
        (ve, me, 'share_copy', null, '2021-01-03 12:00+00'),
        (vf, mf, 'open', null, '2021-01-15 09:00+00'),
        (vf, mf, 'view', 'profile', '2021-01-15 09:01+00'),
        (vg, mg, 'help_read', 'your-card', '2021-03-01 10:00+00'),
        (vg, mg, 'share_copy', null, '2021-03-02 10:00+00'),
        (vg, mg, 'help_helpful', 'your-card', '2021-03-01 10:10+00'),
        (vg, mg, 'help_read', 'zz22-unknown-article', '2021-03-01 11:00+00'),
        (vg, mg, 'help_read', null, '2021-03-03 10:00+00'), (vg, mg, 'help_read', null, '2021-03-03 10:01+00'),
        (vg, mg, 'help_read', null, '2021-03-03 10:02+00'), (vg, mg, 'help_read', null, '2021-03-03 10:03+00');
      insert into public.help_anon_reads (slug, day, n) values
        ('your-card', '2021-02-01', 3), ('your-card', '2021-04-01', 9),               -- the day after the period: left out
        ('getting-started', '2021-03-31', 2),                                          -- the period's last day: counted
        ('events-and-your-event-log', '2020-12-31', 4);                               -- the day before: left out

      miss := null;
      -- both test cities
      perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
      ans := public.admin_stats('2021-01-01', '2021-03-31', 'zz22 %');
      reset role; perform set_config('request.jwt.claims', '{}', true);
      select coalesce(jsonb_agg(jsonb_build_object('month', m, 'total', case when m = date_trunc('month', now()) then 7 else 0 end) order by m), '[]'::jsonb)
        into mbm from generate_series(date_trunc('month', now()) - interval '11 months', date_trunc('month', now()), interval '1 month') m;
      -- what the old body gives on this set (staging, 19 Dec: the checks-only run without the migration passed this check)
      want := '{
        "tiles": {"members": 0, "active": 6, "new_members": 0, "new_invited": 0, "connections": 0, "by_scan": 0, "events": 0,
                  "event_businesses": 0, "rsvps": 0, "checked_in": 0},
        "after": {"active": 6, "share": 5, "rsvp": 1, "contact": 1, "conversation": 0, "follow": 0, "help": 4, "nothing": 1},
        "weeks": [{"week": "2020-12-28", "scan": 0, "request": 0, "intro": 0}, {"week": "2021-01-04", "scan": 0, "request": 0, "intro": 0},
                  {"week": "2021-01-11", "scan": 0, "request": 0, "intro": 0}, {"week": "2021-01-18", "scan": 0, "request": 0, "intro": 0},
                  {"week": "2021-01-25", "scan": 0, "request": 0, "intro": 0}, {"week": "2021-02-01", "scan": 0, "request": 0, "intro": 0},
                  {"week": "2021-02-08", "scan": 0, "request": 0, "intro": 0}, {"week": "2021-02-15", "scan": 0, "request": 0, "intro": 0},
                  {"week": "2021-02-22", "scan": 0, "request": 0, "intro": 0}, {"week": "2021-03-01", "scan": 0, "request": 0, "intro": 0},
                  {"week": "2021-03-08", "scan": 0, "request": 0, "intro": 0}, {"week": "2021-03-15", "scan": 0, "request": 0, "intro": 0},
                  {"week": "2021-03-22", "scan": 0, "request": 0, "intro": 0}, {"week": "2021-03-29", "scan": 0, "request": 0, "intro": 0}],
        "shares": [], "opens": 0, "events": [], "missed": [], "feedback": {"bugs": 0},
        "help": [
          {"slug": "your-card", "readers": 4, "anon_reads": 3, "reads": 5, "not_helpful": 1, "helpful": 2,
           "did_after": 3, "did_without": 2, "not_readers": 3},
          {"slug": null, "readers": 1, "anon_reads": 0, "reads": 4, "not_helpful": 0, "helpful": 0,
           "did_after": 0, "did_without": 0, "not_readers": 6},
          {"slug": "getting-started", "readers": 2, "anon_reads": 2, "reads": 3, "not_helpful": 1, "helpful": 0,
           "did_after": 1, "did_without": 4, "not_readers": 4},
          {"slug": "events-and-your-event-log", "readers": 2, "anon_reads": 0, "reads": 2, "not_helpful": 0, "helpful": 0,
           "did_after": 0, "did_without": 0, "not_readers": 5},
          {"slug": "zz22-unknown-article", "readers": 1, "anon_reads": 0, "reads": 1, "not_helpful": 0, "helpful": 0,
           "did_after": 0, "did_without": 0, "not_readers": 5}]}'::jsonb;
      want := want || jsonb_build_object('members_by_month', mbm, 'help', pg_temp.zz22_titled(want -> 'help'));
      got := pg_temp.zz22_fixed(ans);
      if got is distinct from want then miss := concat_ws('; ', miss, 'both cities: ' || pg_temp.zz22_diff(got, want)); end if;
      if jsonb_typeof(ans -> 'cities') is distinct from 'array' or jsonb_typeof(ans -> 'feedback' -> 'unread') is distinct from 'number'
         or jsonb_typeof(ans -> 'feedback' -> 'top') is distinct from 'array' then
        miss := concat_ws('; ', miss, 'both cities: cities or feedback missing'); end if;

      -- one city: G (Zz22 Other) is left out
      perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
      ans := public.admin_stats('2021-01-01', '2021-03-31', 'Zz22 Town');
      reset role; perform set_config('request.jwt.claims', '{}', true);
      select coalesce(jsonb_agg(jsonb_build_object('month', m, 'total', case when m = date_trunc('month', now()) then 6 else 0 end) order by m), '[]'::jsonb)
        into mbm from generate_series(date_trunc('month', now()) - interval '11 months', date_trunc('month', now()), interval '1 month') m;
      -- what the old body gives on this set (staging, 19 Dec: the checks-only run without the migration passed this check)
      want := want || '{
        "tiles": {"members": 0, "active": 5, "new_members": 0, "new_invited": 0, "connections": 0, "by_scan": 0, "events": 0,
                  "event_businesses": 0, "rsvps": 0, "checked_in": 0},
        "after": {"active": 5, "share": 4, "rsvp": 1, "contact": 1, "conversation": 0, "follow": 0, "help": 3, "nothing": 1},
        "help": [
          {"slug": "your-card", "readers": 3, "anon_reads": 3, "reads": 4, "not_helpful": 1, "helpful": 1,
           "did_after": 2, "did_without": 2, "not_readers": 3},
          {"slug": "getting-started", "readers": 2, "anon_reads": 2, "reads": 3, "not_helpful": 1, "helpful": 0,
           "did_after": 1, "did_without": 3, "not_readers": 3},
          {"slug": "events-and-your-event-log", "readers": 2, "anon_reads": 0, "reads": 2, "not_helpful": 0, "helpful": 0,
           "did_after": 0, "did_without": 0, "not_readers": 4}]}'::jsonb;
      want := want || jsonb_build_object('members_by_month', mbm, 'help', pg_temp.zz22_titled(want -> 'help'));
      got := pg_temp.zz22_fixed(ans);
      if got is distinct from want then miss := concat_ws('; ', miss, 'one city: ' || pg_temp.zz22_diff(got, want)); end if;

      if miss is null then ok := ok + 1; else problems := problems || ('same numbers: ' || miss); end if;
    end if;
  exception when others then problems := problems || ('same numbers: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 2. Fast with help reads in the data ---------------------------------------------------------------------------------
  begin
    n_vis := 1900;    -- visits in the set, 14 activity rows each: 26,600 rows with 64 help reads
    lim_ms := 3000;   -- the limit. Staging, 19 Dec, at this size: old body 26,515 ms, new body 415 ms. (Old body at
                      -- 32,200 rows: 37,889 ms; at 40,600: 58,474 ms; so the size keeps the failing run under 30 s.)
    slugs := array['your-card', 'getting-started', 'connecting-following-and-introductions', 'contacts-members-and-non-members',
                   'notes-and-how-you-met', 'your-network-and-search', 'events-and-your-event-log', 'rsvps-series-and-regulars',
                   'running-events', 'settings-and-your-account', 'businesses-and-offices', 'privacy-who-sees-what'];
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    select '00000000-0000-0000-0000-000000000000', gen_random_uuid(), 'authenticated', 'authenticated', 'zz22.perf' || g || '@example.test',
           now(), '{}', '{}', now(), now()
    from generate_series(1, 50) g;
    insert into public.profiles (id, handle, first_name, last_name, city, searchable, locale)
    select au.id, 'zz22_perf_' || substr(replace(au.id::text, '-', ''), 1, 10), 'Perf', 'Zz22', 'Zz22perf', false, 'en'
    from auth.users au where au.email like 'zz22.perf%@example.test';
    select array_agg(p.id order by p.id) into pm from public.profiles p where p.city = 'Zz22perf';
    insert into public.visits (id, profile_id, started_at, last_at, actions)
    select md5('zz22.visit.' || g)::uuid, pm[1 + g % 50], '2018-01-02 00:00+00'::timestamptz + g * (interval '300 days' / n_vis),
           '2018-01-02 00:00+00'::timestamptz + g * (interval '300 days' / n_vis), 2
    from generate_series(0, n_vis - 1) g;
    insert into public.activity (visit_id, profile_id, kind, target, at)
    select md5('zz22.visit.' || g)::uuid, pm[1 + g % 50],
           case when k = 1 then 'open'
                when k = 12 and g % 30 = 0 then 'help_read'
                when k <= 12 then 'view'
                else (array['share_copy', 'rsvp_going', 'connect_request', 'note_save', 'setting_language', 'follow_business',
                            'contact_add', 'event_create'])[1 + (g + k) % 8] end,
           case when k = 12 and g % 30 = 0 then slugs[1 + (g / 30) % 12] when k between 2 and 12 then 'profile' end,
           '2018-01-02 00:00+00'::timestamptz + g * (interval '300 days' / n_vis) + k * interval '1 minute'
    from generate_series(0, n_vis - 1) g, generate_series(1, 14) k;
    select count(*), count(*) filter (where a.kind = 'help_read') into n_rows, n_help
    from public.activity a join public.profiles p on p.id = a.profile_id
    where p.city = 'Zz22perf' and a.at >= '2018-01-01' and a.at < '2019-01-01';

    perform set_config('request.jwt.claims', cl_adm, true); set local role authenticated;
    t_start := clock_timestamp();
    ans := public.admin_stats('2018-01-01', '2018-12-31', 'Zz22perf');
    ms := (extract(epoch from clock_timestamp() - t_start) * 1000)::int;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if ms > lim_ms then
      problems := problems || format('fast: %s ms for %s activity rows with %s help reads (limit %s ms)', ms, n_rows, n_help, lim_ms);
    elsif jsonb_array_length(ans -> 'help') <> 12 or (select sum((e ->> 'reads')::int) from jsonb_array_elements(ans -> 'help') e) <> n_help
          or n_rows <> n_vis * 14 then
      problems := problems || format('fast: the generated set isn''t what the help panel counted (%s rows, %s help reads, %s articles)',
                                     n_rows, n_help, jsonb_array_length(ans -> 'help'));
    else ok := ok + 1; end if;
  exception when others then problems := problems || ('fast: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
