-- Rebuilds staging from whatever state it is in (review-fixes 25, 21 Dec 2026). Staging only: it refuses on
-- production (private.is_production(), asked inside the function that removes anything), and this file is never
-- under supabase/migrations/, which reach production.
--
-- MADE BY `python3 tools/seed_build.py --write`; never edit this file by hand. The two lists below are in that
-- builder; tools/seed_check.py fails when a table the migrations make is on neither or on both, and this file refuses
-- a database that holds a table (in public or private) on neither, before it removes anything.
--
-- What it removes:
--   * every row of the emptied tables: everything members, guests, admins and the app made, and the copies built from
--     it (search text, retired and kept handles, the link check's cache). It uses truncate, which fires no row
--     trigger, so the rules that keep profiles, consent rows, first links and doors from being deleted (they hold for
--     members, and still do) don't stop it; the tables' counters start again.
--   * every account in auth.users (the sign-in probe and Tim's own staging account included): their sign-ins,
--     sessions and factors go with them. Before removing, it counts them and how many are not seed accounts (ids
--     starting 5eed0000- or a1fa0000-), and answers with those two counts, never an address.
--   * wire_settings' one row goes (it points at a profile) and is put back as its migration makes it.
-- What it leaves: the kept tables (the migrations' reference rows, the help articles, the jobs' history and the admin
-- audit log), every table outside public and private (the scratch blocks in zz_scratch.blocks, which other sessions
-- use, the cron history, the vault), the functions, and storage: files members uploaded (avatars, posters) stay in
-- their buckets with nothing pointing at them (the seeds upload none); remove them in the dashboard's Storage page if
-- they matter.
--
-- How to run it, from the repo root, staging only:
--   1. Send this file with execute_sql on staging, as itself (it holds truncate and delete, so Supabase's prompt
--      shows at Tim's Mac: "Confirmation needed at the Mac"). It answers accounts and not_seed_accounts.
--   2. Run supabase/seed/staging.sql (the first seed: the seed admin, the smoke test's member, the scratch helper).
--   3. Run supabase/seed/staging_alpha.sql (its header says how: it is too long for one call).
-- A rolled-back run of all three: python3 tools/seed_build.py --test reset > <scratch>/reset.sql, stored with
-- tools/staging_send.py and run with `sql_send.py run`.

create or replace function pg_temp.zz_staging_reset() returns table (accounts bigint, not_seed_accounts bigint)
language plpgsql as $fn$
declare
  emptied text[] := array[
    'private.account_delete_failures', 'private.account_deletes_asked', 'private.account_emails', 'private.admins',
    'private.block_attempts', 'private.business_follow_endings', 'private.business_handles', 'private.connection_endings',
    'private.connection_not_nows', 'private.daily_count_days', 'private.daily_counts', 'private.email_lookups',
    'private.email_tries', 'private.account_holds', 'private.health_runs', 'private.kept_hold_reports',
    'private.kept_holds', 'private.member_city_adds', 'private.member_other_cities', 'private.member_other_roles',
    'private.member_plans', 'private.person_blocks', 'private.person_report_replies', 'private.person_reports',
    'private.real_start', 'private.retired_handles', 'private.role_offers_answered', 'private.sandbox_marks',
    'private.search_text', 'public.activity', 'public.activity_monthly', 'public.board_bells',
    'public.board_favs', 'public.board_invites', 'public.board_members', 'public.board_mentions',
    'public.board_posts', 'public.board_replies', 'public.board_reports', 'public.board_requests',
    'public.board_tag_links', 'public.board_tags', 'public.board_useful', 'public.boards',
    'public.business_contacts', 'public.business_follows', 'public.business_imports', 'public.business_inbox',
    'public.business_inbox_notes', 'public.business_members', 'public.business_notes', 'public.business_types',
    'public.businesses', 'public.card_opens', 'public.card_shares', 'public.cards',
    'public.connection_requests', 'public.connections', 'public.contact_notes', 'public.contact_tags',
    'public.conversation_links', 'public.conversations', 'public.email_blocks', 'public.email_confirms',
    'public.email_consents', 'public.email_links', 'public.event_handovers', 'public.event_invites',
    'public.event_organizers', 'public.event_series', 'public.events', 'public.feedback',
    'public.feedback_tag_links', 'public.feedback_tags', 'public.first_links', 'public.former_contacts',
    'public.guest_email_links', 'public.guest_email_stops', 'public.guest_invites', 'public.hear_from',
    'public.help_anon_reads', 'public.help_missed_searches', 'public.introductions', 'public.list_members',
    'public.list_optouts', 'public.lists', 'public.member_prefs', 'public.member_roles',
    'public.member_roles_log', 'public.met_at', 'public.my_log_events', 'public.notifications',
    'public.offline_contacts', 'public.person_follows', 'public.profile_private', 'public.profile_story',
    'public.profiles', 'public.reminders_sent', 'public.rsvps', 'public.saved_contacts',
    'public.series_regulars', 'public.signup_doors', 'public.signups', 'public.team_invites',
    'public.team_places_ended', 'public.visits', 'public.wire_audience_addresses', 'public.wire_audit',
    'public.wire_business_settings', 'public.wire_claims', 'public.wire_cover_reminders', 'public.wire_covers',
    'public.wire_disco_playlists', 'public.wire_download_lists', 'public.wire_events', 'public.wire_following_log',
    'public.wire_images', 'public.wire_inbound', 'public.wire_issue_items', 'public.wire_notes',
    'public.wire_prefs', 'public.wire_promo_lists', 'public.wire_promo_tags', 'public.wire_promos',
    'public.wire_reach', 'public.wire_reactions', 'public.wire_senders', 'public.wire_settings',
    'public.wire_shares', 'public.work_email_links', 'public.work_email_messages', 'public.work_email_requests',
    'public.work_emails'];
  kept text[] := array[
    'private.admin_kind_can', 'private.admin_kinds', 'private.adoption_settings', 'private.former_member_rules',
    'private.join_form_settings', 'private.kept_hold_settings', 'private.message_kinds', 'private.plan_limits',
    'private.plans', 'public.cities', 'public.industry_roles', 'public.wire_tag_values',
    'public.help_articles', 'private.admin_audit', 'private.email_reporting', 'private.job_calls',
    'private.job_latest', 'private.job_problems'];
  stray text; missing text;
begin
  if private.is_production() then
    raise exception 'This is production. The staging reset only runs on a staging branch.';
  end if;
  select string_agg(n.nspname || '.' || c.relname, ', ' order by n.nspname, c.relname) into stray
  from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public', 'private') and c.relkind in ('r', 'p') and not c.relispartition
    and not (n.nspname || '.' || c.relname = any(emptied || kept));
  if stray is not null then
    raise exception 'staging reset: % on neither list in tools/seed_build.py; nothing removed', stray;
  end if;
  select string_agg(t, ', ') into missing from unnest(emptied || kept) t where to_regclass(t) is null;
  if missing is not null then
    raise exception 'staging reset: % listed in tools/seed_build.py but not on this database; nothing removed', missing;
  end if;
  select count(*), count(*) filter (where not (u.id::text like '5eed0000-%' or u.id::text like 'a1fa0000-%'))
  into accounts, not_seed_accounts from auth.users u;
  raise notice 'staging reset: removing % accounts, % of them not seed accounts', accounts, not_seed_accounts;
  execute 'truncate table ' || array_to_string(emptied, ', ') || ' restart identity';
  insert into public.wire_settings (id) values (true) on conflict do nothing;
  delete from auth.users;
  return next;
end $fn$;

select accounts, not_seed_accounts from pg_temp.zz_staging_reset();
