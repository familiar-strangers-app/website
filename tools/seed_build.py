"""Builds staging's second seed (the alpha: pretend people and things made through the app's own doors) and the reset
that rebuilds staging to "first seed plus alpha seed" (review-fixes 25, 21 Dec 2026).

  python3 tools/seed_build.py --write          write supabase/seed/staging_alpha.sql and supabase/seed/staging_reset.sql
  python3 tools/seed_build.py --alpha          print the alpha seed
  python3 tools/seed_build.py --reset          print the reset
  python3 tools/seed_build.py --test alpha     print a rolled-back run of the alpha seed (for tools/staging_send.py)
  python3 tools/seed_build.py --test reset     print a rolled-back run of the reset, then the first seed, then the alpha

Paths come from this file's own place, so it runs the same from any folder; --write always writes into this checkout's
supabase/seed/. tools/seed_check.py checks both files equal what this prints, and that every table the migrations
make is on exactly one of the reset's two lists.

Where SQL can't do what the app does (Supabase Auth's invite, the first sign-in, the app admin's second factor, the
work email's link, which only the email carries), the seed does what tools/rollback_tests/test_member.sql does: this
builder copies those steps out of that file, word for word, at each build, so the two can't drift. The join form's
two box texts come from docs/join.html the same way.
"""
import os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SEED_DIR = os.path.join(ROOT, 'supabase', 'seed')
ALPHA_PATH = os.path.join(SEED_DIR, 'staging_alpha.sql')
RESET_PATH = os.path.join(SEED_DIR, 'staging_reset.sql')
FIRST_PATH = os.path.join(SEED_DIR, 'staging.sql')
TEST_MEMBER = os.path.join(HERE, 'rollback_tests', 'test_member.sql')
JOIN_HTML = os.path.join(ROOT, 'docs', 'join.html')
WIRE_MIGRATION = os.path.join(ROOT, 'supabase', 'migrations', '20261206021304_wire_2_promos.sql')

# The one place the seed's addresses get their domain. example.test takes no mail; off production the sending
# functions record every email to it as skipped (supabase/functions/_shared/mail/send.ts).
DOMAIN = 'example.test'
# Seed accounts, by id: the first seed's (staging.sql) and the alpha's. The reset counts every other account.
FIRST_PREFIX = '5eed0000-'
ALPHA_PREFIX = 'a1fa0000-'
SEED_ADMIN = '5eed0000-0000-4000-8000-000000000001'

# ---------------------------------------------------------------------------------------------------------------------
# The reset's two lists. Every table the migrations make (in public and private) is on exactly one;
# tools/seed_check.py fails otherwise, and the reset itself refuses a database holding a table on neither.
# Kept: rows the migrations put there (reference data), the help articles tools/help_sync.py loads, and the project's
# own machinery (its jobs' history, which edge functions report, the admin audit log). Emptied: everything members,
# guests, admins or the app made, including the copies and indexes built from it.
KEPT = [
    # filled by the migrations
    'private.admin_kind_can', 'private.admin_kinds', 'private.adoption_settings', 'private.former_member_rules',
    'private.join_form_settings', 'private.kept_hold_settings',
    'private.message_kinds', 'private.plan_limits', 'private.plans', 'public.cities', 'public.industry_roles', 'public.wire_tag_values',
    # filled by tools/help_sync.py, not by members
    'public.help_articles',
    # the project's machinery and its audit log
    'private.admin_audit', 'private.email_reporting', 'private.job_calls', 'private.job_latest', 'private.job_problems',
]
EMPTIED = [
    'private.account_delete_failures', 'private.account_deletes_asked', 'private.account_emails', 'private.admins', 'private.block_attempts', 'private.business_follow_endings', 'private.business_handles',
    'private.connection_endings', 'private.connection_not_nows', 'private.daily_count_days', 'private.daily_counts', 'private.email_lookups', 'private.email_tries',
    'private.account_holds', 'private.health_runs', 'private.kept_hold_reports', 'private.kept_holds', 'private.member_city_adds', 'private.member_other_cities', 'private.member_other_roles', 'private.member_plans', 'private.person_blocks', 'private.person_report_replies', 'private.person_reports', 'private.real_start', 'private.retired_handles', 'private.role_offers_answered',
    'private.sandbox_marks', 'private.search_text',
    'public.activity', 'public.activity_monthly', 'public.board_bells', 'public.board_favs', 'public.board_invites',
    'public.board_members', 'public.board_mentions', 'public.board_posts', 'public.board_replies', 'public.board_reports',
    'public.board_requests', 'public.board_tag_links', 'public.board_tags', 'public.board_useful', 'public.boards',
    'public.business_contacts', 'public.business_follows', 'public.business_imports', 'public.business_inbox',
    'public.business_inbox_notes', 'public.business_members', 'public.business_notes', 'public.business_types',
    'public.businesses', 'public.card_opens', 'public.card_shares', 'public.cards', 'public.connection_requests',
    'public.connections', 'public.contact_notes', 'public.contact_tags', 'public.conversation_links',
    'public.conversations', 'public.email_blocks', 'public.email_confirms', 'public.email_consents', 'public.email_links',
    'public.event_handovers', 'public.event_invites', 'public.event_organizers', 'public.event_series', 'public.events',
    'public.feedback', 'public.feedback_tag_links', 'public.feedback_tags', 'public.first_links', 'public.former_contacts',
    'public.guest_email_links', 'public.guest_email_stops', 'public.guest_invites', 'public.hear_from',
    'public.help_anon_reads', 'public.help_missed_searches', 'public.introductions', 'public.list_members',
    'public.list_optouts', 'public.lists', 'public.member_prefs', 'public.member_roles', 'public.member_roles_log',
    'public.met_at', 'public.my_log_events', 'public.notifications', 'public.offline_contacts', 'public.person_follows',
    'public.profile_private', 'public.profile_story', 'public.profiles', 'public.reminders_sent', 'public.rsvps', 'public.saved_contacts',
    'public.series_regulars', 'public.signup_doors', 'public.signups', 'public.team_invites', 'public.team_places_ended',
    'public.visits', 'public.wire_audience_addresses', 'public.wire_audit', 'public.wire_business_settings',
    'public.wire_claims', 'public.wire_cover_reminders', 'public.wire_covers', 'public.wire_disco_playlists',
    'public.wire_download_lists', 'public.wire_events', 'public.wire_following_log', 'public.wire_images',
    'public.wire_inbound', 'public.wire_issue_items', 'public.wire_notes', 'public.wire_prefs', 'public.wire_promo_lists',
    'public.wire_promo_tags', 'public.wire_promos', 'public.wire_reach', 'public.wire_reactions', 'public.wire_senders',
    # its one row points at a profile (updated_by), so it can't be kept while profiles are emptied: the reset puts
    # back the row its migration makes (REFILL below)
    'public.wire_settings',
    'public.wire_shares', 'public.work_email_links', 'public.work_email_messages', 'public.work_email_requests',
    'public.work_emails',
]
# Tables a migration renames at run time (execute format(...)), which a reading of the files can't follow: the file,
# and the block in it whose first values list holds the (old, new) pairs. tools/seed_check.py reads them from there.
RUNTIME_RENAMES = ('20261218210000_lists_old_names_gone.sql', 'do $rename$')


class BuildError(Exception):
    pass


def read(path):
    with open(path, encoding='utf-8', newline='') as f:
        return f.read()


# ---------------------------------------------------------------------------------------------------------------------
# Pieces taken from other files at each build
def between(text, start, end, what):
    """The lines of text from the one starting with `start` up to (not including) the one starting with `end`."""
    lines = text.splitlines(keepends=True)
    a = [i for i, ln in enumerate(lines) if ln.startswith(start)]
    if len(a) != 1:
        raise BuildError(f'{what}: expected one line starting {start!r} in {os.path.relpath(TEST_MEMBER, ROOT)}, found {len(a)}')
    b = [i for i, ln in enumerate(lines) if i > a[0] and ln.startswith(end)]
    if not b:
        raise BuildError(f'{what}: no line starting {end!r} after {start!r}')
    return ''.join(lines[a[0]:b[0]]).rstrip('\n')


def statement(text, start, what):
    """The one statement in text that starts with `start` (after indentation), through its closing ';' line."""
    m = list(re.finditer(r'^[ \t]*' + re.escape(start) + r'.*?;[ \t]*$', text, re.M | re.S))
    if len(m) != 1:
        raise BuildError(f'{what}: expected one statement starting {start!r}, found {len(m)}')
    return m[0].group(0)


def test_member_steps():
    """test_member.sql's steps SQL can't do the app's way, word for word."""
    tm = read(TEST_MEMBER)
    approve = between(tm, '  -- 2. an admin approves it', '  -- 3. the welcome', 'step 2')
    welcome = between(tm, '  -- 3. the welcome', '  -- 4. first sign-in', 'step 3')
    step4 = between(tm, '  -- 4. first sign-in', '  -- 5.', 'step 4')
    work = between(tm, '  -- 6. the work email', "  perform set_config('request.jwt.claims', coalesce(", 'step 6')
    sign_in = statement(step4, "perform set_config('request.jwt.claims', json_build_object('sub', uid,", 'the sign-in claims')
    admin = statement(approve, "perform set_config('request.jwt.claims', json_build_object('sub', adm,", 'the admin claims')
    for name, piece, must in (('step 2', approve, 'admin_signup_decide'), ('step 3', welcome, 'insert into auth.users'),
                              ('sign-in', sign_in, "'otp'"), ('admin', admin, "'totp'"), ('step 6', work, 'work_email_confirm(tok)')):
        if must not in piece:
            raise BuildError(f'test_member.sql {name} no longer holds {must!r}: read it again before building')
    return {'APPROVE': approve, 'WELCOME': welcome, 'SIGN_IN': sign_in, 'ADMIN_CLAIMS': admin, 'WORK_LINK': work}


def join_texts():
    """The join form's two box texts, as the browser sends them (textContent: tags dropped)."""
    html = read(JOIN_HTML)
    out = {}
    for key, ident in (('CONSENT_TEXT', 'consent-text'), ('HEAR_FROM_TEXT', 'hear-from-text')):
        m = re.findall(r'<span id="' + ident + r'">(.*?)</span>', html, re.S)
        if len(m) != 1:
            raise BuildError(f'docs/join.html: expected one <span id="{ident}">, found {len(m)}')
        text = ' '.join(re.sub(r'<[^>]+>', '', m[0]).split())
        if '&' in text:
            raise BuildError(f'docs/join.html {ident}: an HTML entity this builder does not read: {text!r}')
        out[key] = text.replace("'", "''")
    return out


def refill():
    """The statement that gives wire_settings its one row, from its migration."""
    return statement(read(WIRE_MIGRATION), 'insert into public.wire_settings', 'wire_settings row').strip()


def fill(template, values):
    out = template
    for k, v in values.items():
        out = out.replace(f'__{k}__', v)
    left = sorted(set(re.findall(r'__[A-Z][A-Z0-9_]*__', out)))
    if left:
        raise BuildError(f'placeholders left: {left}')
    return out


def sql_list(names):
    return ',\n    '.join(', '.join(f"'{n}'" for n in names[i:i + 4]) for i in range(0, len(names), 4))


# ---------------------------------------------------------------------------------------------------------------------
ALPHA = r"""-- Staging's second seed, the alpha (review-fixes 25, 21 Dec 2026): about 30 pretend members, 4 businesses, 8 events,
-- RSVPs, invites to members and to email guests, 3 lists, connections, shares, team members and a board, each made
-- the way the app makes it: the same function, or the same insert under the same row rules, as the person who would
-- make it (a stranger on the join form, the member, the business's admin, the app admin). Every member comes in
-- through the join form, an admin's approval and the profile form, so each has consent rows; some tick the join
-- form's second box and some don't. Members who came by someone's card, share, event or invite link carry that door,
-- so "who brought whom in" is filled as it is in real life.
--
-- MADE BY `python3 tools/seed_build.py --write`; never edit this file by hand (tools/seed_check.py fails until it
-- equals the builder's output). Where SQL can't do what the app does (Supabase Auth's invite and sign-in, the app
-- admin's second factor, the work email's link), the builder copies the step from tools/rollback_tests/test_member.sql
-- word for word; each such step says so.
--
-- Run it on staging after supabase/seed/staging.sql (whose seed admin approves every sign-up here). It is too long
-- to type into one call: from the repo root,
--   python3 tools/staging_send.py <name>=supabase/seed/staging_alpha.sql
-- then send the wrapper `python3 tools/sql_send.py apply <name> supabase/seed/staging_alpha.sql` prints, with
-- execute_sql (not apply_migration: a seed is not a migration). The wrapper answers nothing: to see what exists,
-- send this file's last `select` (the counts) on its own afterwards.
-- It refuses on production (private.is_production()), and does nothing on a database that already has it.
-- It leaves the first seed's rows as they are. The join form takes 20 sign-ups a minute: the seed raises that for its
-- own run and puts back the value it found, in the same transaction; its 30 sign-ups still fill the next minute's
-- count, so wait a minute before the smoke test (which signs one up).
-- Addresses are on __DOMAIN__, which takes no mail; off production the sending functions record every email to it as
-- skipped and send nothing, so the invites, thank-yous and reminders it queues go nowhere.
-- Ids are a1fa0000-0000-4000-8000-0000000000NN (NN the member's number), handles alpha_<first name>.
-- To start again from nothing: supabase/seed/staging_reset.sql.

create or replace function pg_temp.alpha_domain() returns text language sql immutable as $fn$ select '__DOMAIN__' $fn$;

create or replace function pg_temp.alpha_id(n int) returns uuid language sql immutable as $fn$
  select ('a1fa0000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid
$fn$;

-- A stranger: the join form and an email guest's page are used signed out.
create or replace function pg_temp.alpha_as_anon() returns void language plpgsql as $fn$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
end $fn$;

-- SQL can't sign in. As tools/rollback_tests/test_member.sql does (step 4, copied by the builder): the claims a
-- member's first sign-in gives, then the signed-in role. The caller resets the role when the member is done.
create or replace function pg_temp.alpha_as(uid uuid) returns void language plpgsql as $fn$
declare em text := (select u.email from auth.users u where u.id = uid);
begin
  if em is null then raise exception 'alpha seed: no account %', uid; end if;
__SIGN_IN__
  set local role authenticated;
end $fn$;

-- SQL can't give the app admin's second factor. As test_member.sql does (step 2's claims, copied by the builder).
create or replace function pg_temp.alpha_as_admin(adm uuid) returns void language plpgsql as $fn$
begin
__ADMIN_CLAIMS__
  set local role authenticated;
end $fn$;

-- Admin → Sign-ups, approve: test_member.sql's step 2, copied by the builder (the second factor forged, as above).
create or replace function pg_temp.alpha_approve(sid uuid, em text, p_admin uuid) returns void language plpgsql as $fn$
declare adm uuid := p_admin; done jsonb;
begin
__APPROVE__
end $fn$;

-- The welcome function's invite (Supabase Auth makes the sign-in account and emails it): SQL can't, so this is
-- test_member.sql's step 3, copied by the builder, with the member's fixed id.
create or replace function pg_temp.alpha_welcome(uid uuid, em text, sid uuid) returns void language plpgsql as $fn$
begin
__WELCOME__
end $fn$;

-- The work email's confirmation link, opened from the inbox: only the email carries its token, so this is
-- test_member.sql's step 6, copied by the builder (the token read from the table), after the member's sign-in claims.
create or replace function pg_temp.alpha_work_link(uid uuid) returns void language plpgsql as $fn$
declare em text := (select u.email from auth.users u where u.id = uid); tok uuid; p_work_email boolean := true;
begin
__SIGN_IN__
__WORK_LINK__
end $fn$;

-- One member, through every door a real one comes in by. p_doors is the browser's list of doors (docs/track.js:
-- k card code, t share tag, e event, g guest invite, i invite handle, each with its time `at`), oldest first.
create or replace function pg_temp.alpha_join(n int, p_first text, p_last text, p_city text, p_roles text,
  p_company text, p_hear_from boolean, p_find text, p_doors jsonb default '[]') returns uuid
language plpgsql as $fn$
declare
  uid uuid := pg_temp.alpha_id(n);
  em text := 'alpha.' || lower(p_first) || '@' || pg_temp.alpha_domain();
  hnd text := 'alpha_' || lower(p_first);
  sid uuid; latest jsonb; first_d jsonb := p_doors -> 0; inv text; q text;
begin
  -- the browser's first touch (docs/track.js): the latest card or event door, the first invite handle, the first page
  select x.d into latest from jsonb_array_elements(p_doors) with ordinality x(d, i) where x.d ? 'k' or x.d ? 'e' order by x.i desc limit 1;
  select x.d ->> 'i' into inv from jsonb_array_elements(p_doors) with ordinality x(d, i) where x.d ? 'i' order by x.i limit 1;
  select string_agg(k || '=' || (first_d ->> k), '&' order by o) into q
  from unnest(array['k', 't', 'e', 'g', 'i']) with ordinality u(k, o) where first_d ? k;

  -- 1. the join form, signed out (docs/join.js): the row it sends, box 1 ticked, box 2 as p_hear_from
  perform pg_temp.alpha_as_anon();
  insert into public.signups (first_name, last_name, email, city, linkedin, host_interest, share_interest, topics, consent,
    consent_text, hear_from, hear_from_text, invited_by, heard_about, invite_code, src_card_code, src_tag, src_event,
    src_wire_sender, src_wire_promo, first_source, first_landing, referrer, utm, language, src_invite, src_doors)
  values (p_first, p_last, em, p_city, null, null, null, '{}', true,
    '__CONSENT_TEXT__',
    p_hear_from,
    '__HEAR_FROM_TEXT__',
    'Invited by @' || inv, 'Invited by @' || inv, inv,
    (latest ->> 'k')::uuid, case when latest ? 'k' then latest ->> 't' end, (latest ->> 'e')::uuid, null, null,
    case when q is null then 'instagram' end, '/join.html' || coalesce('?' || q, ''), null, '{}', 'en-NZ',
    case when latest ? 'e' then (latest ->> 'g')::uuid end,
    case when jsonb_array_length(p_doors) > 0 then p_doors end);
  reset role;
  select s.id into sid from public.signups s where lower(s.email) = em;

  -- 2. an admin approves it; 3. the welcome function makes the sign-in account (both SQL can't do: see above)
  perform pg_temp.alpha_approve(sid, em, '__SEED_ADMIN__');
  perform pg_temp.alpha_welcome(uid, em, sid);

  -- 4. first sign-in, then the profile form's first save (docs/app/app.js): the profile, then the private details
  perform pg_temp.alpha_as(uid);
  insert into public.profiles (id, handle, first_name, last_name, aka, city, roles, company, linkedin, locale,
    avatar_path, find_level, find_by_handle, find_by_email, card_photo, auto_accept, onboard_started_at)
  values (uid, hnd, p_first, p_last, null, p_city, p_roles, p_company, null, 'en',
    null, p_find, true, false, false, false, null);
  insert into public.profile_private (id, channels, card_shows, birth_day, birth_month)
  values (uid, '{}', '{"email":false,"work_email":false,"channels":true}', null, null)
  on conflict (id) do update set channels = excluded.channels, card_shows = excluded.card_shows,
    birth_day = excluded.birth_day, birth_month = excluded.birth_month;
  reset role;
  return uid;
end $fn$;

-- A door the browser noted: its fields and the time it was opened.
create or replace function pg_temp.alpha_door(p jsonb, p_days_ago int) returns jsonb language sql stable as $fn$
  select p || jsonb_build_object('at', to_char((now() - make_interval(days => p_days_ago)) at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
$fn$;

do $alpha$
declare
  sam constant uuid := '__SEED_ADMIN__';
  t0 constant timestamptz := date_trunc('hour', now());
  brake int;
  m uuid[] := array_fill(null::uuid, array[30]);
  harbour uuid; kiln uuid; nightbus uuid; lantern uuid;
  e1 uuid; e2 uuid; e3 uuid; e4 uuid; e5 uuid; e6 uuid; e7 uuid; e8 uuid;
  card1 uuid; code1 uuid; card2w uuid; code2w uuid; code2 uuid; code3 uuid; code4 uuid; code1w uuid;
  passed jsonb; r jsonb; lst1 uuid; lst2 uuid; lst3 uuid; brd uuid; x uuid; i int;
  o_nina uuid; o_omar uuid; o_pita uuid; o_quinn uuid; g_nina uuid; g_omar uuid; g_pita uuid; g_quinn uuid;
begin
  if private.is_production() then
    raise exception 'This is production. The alpha seed only runs on a staging branch.';
  end if;
  if not exists (select 1 from public.profiles p join private.admins a on a.user_id = p.id where p.id = sam) then
    raise exception 'alpha seed: run supabase/seed/staging.sql first; its seed admin approves every sign-up here';
  end if;
  if exists (select 1 from auth.users u where u.id = pg_temp.alpha_id(1)) then
    raise notice 'alpha seed: already on this database, nothing done (supabase/seed/staging_reset.sql starts again)';
    return;
  end if;
  -- the join form's brake (20 a minute) would refuse the 21st sign-up: raised for this run, put back at the end
  select s.per_minute into brake from private.join_form_settings s where s.id;
  update private.join_form_settings set per_minute = 10000 where id;

  -- ---------- the first five: the website, no door ----------
  m[1] := pg_temp.alpha_join(1, 'Mara', 'Okafor', 'Auckland', 'Producer', 'Harbour Sound', true, 'anyone');
  m[2] := pg_temp.alpha_join(2, 'Jonah', 'Reyes', 'Wellington', 'Mix engineer', 'Kiln Studios', true, 'anyone');
  m[3] := pg_temp.alpha_join(3, 'Priya', 'Nair', 'Auckland', 'Label manager', 'Night Bus Records', true, 'exact');
  m[4] := pg_temp.alpha_join(4, 'Lev', 'Andersen', 'Christchurch', 'Venue booker', 'Lantern Hall', false, 'exact');
  m[5] := pg_temp.alpha_join(5, 'Ines', 'Duarte', 'Auckland', 'Songwriter', null, true, 'anyone');

  -- ---------- four businesses (docs/app/app.js, new business; the creator becomes its admin) ----------
  perform pg_temp.alpha_as(m[1]);
  insert into public.businesses (name, handle, created_by) values ('Harbour Sound', 'alpha_harbour_sound', m[1]);
  reset role;
  perform pg_temp.alpha_as(m[2]);
  insert into public.businesses (name, handle, created_by) values ('Kiln Studios', 'alpha_kiln_studios', m[2]);
  reset role;
  perform pg_temp.alpha_as(m[3]);
  insert into public.businesses (name, handle, created_by) values ('Night Bus Records', 'alpha_night_bus', m[3]);
  reset role;
  perform pg_temp.alpha_as(m[4]);
  insert into public.businesses (name, handle, created_by) values ('Lantern Hall', 'alpha_lantern_hall', m[4]);
  reset role;
  select b.id into harbour from public.businesses b where b.handle = 'alpha_harbour_sound';
  select b.id into kiln from public.businesses b where b.handle = 'alpha_kiln_studios';
  select b.id into nightbus from public.businesses b where b.handle = 'alpha_night_bus';
  select b.id into lantern from public.businesses b where b.handle = 'alpha_lantern_hall';
  -- the business's edit form
  perform pg_temp.alpha_as(m[1]);
  update public.businesses set city = 'Auckland', description = 'A small studio by the water.' where id = harbour;
  reset role;
  perform pg_temp.alpha_as(m[4]);
  update public.businesses set city = 'Christchurch', is_venue = true, address = '3 Example Lane',
    description = 'A room for 120, with a good piano.' where id = lantern;
  reset role;

  -- ---------- the owners' work emails, confirmed from the inbox ----------
  perform pg_temp.alpha_as(m[1]);
  r := public.work_email_add('mara@harbour-sound.' || pg_temp.alpha_domain(), harbour, 'Owner', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[1]);
  reset role;
  perform pg_temp.alpha_as(m[2]);
  r := public.work_email_add('jonah@kiln.' || pg_temp.alpha_domain(), kiln, 'Head engineer', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[2]);
  reset role;

  -- ---------- cards and shares: the codes are what each member's own card page shows them ----------
  select c.id, c.code into card1, code1 from public.cards c where c.profile_id = m[1] and c.kind = 'personal';
  select c.code into code1w from public.cards c where c.profile_id = m[1] and c.kind = 'work' and c.removed_at is null;
  select c.id, c.code into card2w, code2w from public.cards c where c.profile_id = m[2] and c.kind = 'work' and c.removed_at is null;
  select c.code into code2 from public.cards c where c.profile_id = m[2] and c.kind = 'personal';
  select c.code into code3 from public.cards c where c.profile_id = m[3] and c.kind = 'personal';
  select c.code into code4 from public.cards c where c.profile_id = m[4] and c.kind = 'personal';
  -- Mara lets contacts pass her card on (Settings), and sends her card; Jonah copies his work card's link
  perform pg_temp.alpha_as(m[1]);
  update public.profiles set pass_on = true where id = m[1];
  perform public.record_share(card1, 'send', 'alphamara01');
  reset role;
  perform pg_temp.alpha_as(m[2]);
  perform public.record_share(card2w, 'copy', 'alphajonah01');
  reset role;

  -- ---------- eight events (a business's admin, docs/app/app.js new event) ----------
  perform pg_temp.alpha_as(m[1]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id)
  values ('Harbour listening night', 'New mixes, played loud, with notes after.', t0 + interval '22 hours',
          t0 + interval '25 hours', 'Pacific/Auckland', 'Harbour Sound', '12 Example Wharf', 'Auckland', 60, 'public', '[]', m[1], harbour),
         ('Songwriters'' circle', 'Bring one song, half finished.', t0 + interval '6 days', t0 + interval '6 days 3 hours',
          'Pacific/Auckland', 'Harbour Sound', '12 Example Wharf', 'Auckland', 20, 'members', '[]', m[1], harbour),
         ('Winter mixer', 'Drinks and records.', t0 - interval '20 days', t0 - interval '20 days' + interval '4 hours',
          'Pacific/Auckland', 'Harbour Sound', '12 Example Wharf', 'Auckland', null, 'public', '[]', m[1], harbour);
  reset role;
  perform pg_temp.alpha_as(m[2]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id)
  values ('Open studio', 'See the room, hear the desk.', t0 + interval '9 days', t0 + interval '9 days 3 hours',
          'Pacific/Auckland', 'Kiln Studios', '40 Example Road', 'Wellington', 40, 'public', '[]', m[2], kiln),
         ('Mix clinic', 'Bring a mix that isn''t working.', t0 - interval '7 days', t0 - interval '7 days' + interval '2 hours',
          'Pacific/Auckland', 'Kiln Studios', '40 Example Road', 'Wellington', 12, 'members', '[]', m[2], kiln);
  reset role;
  perform pg_temp.alpha_as(m[3]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id)
  values ('Label showcase', 'Four acts, twenty minutes each.', t0 + interval '14 days', t0 + interval '14 days 4 hours',
          'Pacific/Auckland', 'The Example Room', '8 Example Street', 'Auckland', 150, 'public', '[]', m[3], nightbus),
         ('Release party', 'The first record, out at last.', t0 - interval '35 days', t0 - interval '35 days' + interval '5 hours',
          'Pacific/Auckland', 'The Example Room', '8 Example Street', 'Auckland', 150, 'public', '[]', m[3], nightbus);
  reset role;
  perform pg_temp.alpha_as(m[4]);
  insert into public.events (title, description, starts_at, ends_at, timezone, venue, address, city, capacity, visibility,
    links, host_id, business_id, venue_business_id)
  values ('Lantern sessions', 'Quiet sets, members only.', t0 + interval '3 days', t0 + interval '3 days 3 hours',
          'Pacific/Auckland', 'Lantern Hall', '3 Example Lane', 'Christchurch', 120, 'members', '[]', m[4], lantern, lantern);
  reset role;
  select e.id into e1 from public.events e where e.business_id = harbour and e.title = 'Harbour listening night';
  select e.id into e2 from public.events e where e.business_id = harbour and e.title = 'Songwriters'' circle';
  select e.id into e3 from public.events e where e.business_id = harbour and e.title = 'Winter mixer';
  select e.id into e4 from public.events e where e.business_id = kiln and e.title = 'Open studio';
  select e.id into e5 from public.events e where e.business_id = kiln and e.title = 'Mix clinic';
  select e.id into e6 from public.events e where e.business_id = nightbus and e.title = 'Label showcase';
  select e.id into e7 from public.events e where e.business_id = nightbus and e.title = 'Release party';
  select e.id into e8 from public.events e where e.business_id = lantern and e.title = 'Lantern sessions';

  -- ---------- people not on the app: Priya's contacts, invited to the showcase by email ----------
  perform pg_temp.alpha_as(m[3]);
  insert into public.offline_contacts (name, company, roles, email, links) values
    ('Nina Kowal', null, 'Singer', 'alpha.nina@' || pg_temp.alpha_domain(), '[]'),
    ('Omar Haddad', 'Haddad Films', 'Director', 'alpha.omar@' || pg_temp.alpha_domain(), '[]'),
    ('Pita Ngata', null, 'Drummer', 'alpha.pita@' || pg_temp.alpha_domain(), '[]'),
    ('Quinn Byrne', null, 'Photographer', 'alpha.quinn@' || pg_temp.alpha_domain(), '[]');
  reset role;
  select o.id into o_nina from public.offline_contacts o where o.owner = m[3] and o.name = 'Nina Kowal';
  select o.id into o_omar from public.offline_contacts o where o.owner = m[3] and o.name = 'Omar Haddad';
  select o.id into o_pita from public.offline_contacts o where o.owner = m[3] and o.name = 'Pita Ngata';
  select o.id into o_quinn from public.offline_contacts o where o.owner = m[3] and o.name = 'Quinn Byrne';
  perform pg_temp.alpha_as(m[3]);
  r := public.invite_people_to_event(p_event => e6, p_list => null, p_ids => array[o_nina, o_omar, o_pita, o_quinn],
    p_message => 'Come and hear what we''ve been working on.');
  reset role;
  if (r ->> 'guests')::int is distinct from 4 then raise exception 'alpha seed: guest invites made %, not 4', r; end if;
  -- the link in each guest's email carries its token; only the email has it, so it is read from the table
  select g.link_token into g_nina from public.guest_invites g where g.offline_id = o_nina and g.event_id = e6;
  select g.link_token into g_omar from public.guest_invites g where g.offline_id = o_omar and g.event_id = e6;
  select g.link_token into g_pita from public.guest_invites g where g.offline_id = o_pita and g.event_id = e6;
  select g.link_token into g_quinn from public.guest_invites g where g.offline_id = o_quinn and g.event_id = e6;
  -- Pita answers from the event page, signed out; Quinn only opens the link
  perform pg_temp.alpha_as_anon();
  perform public.invite_clicked(g_pita);
  perform public.guest_rsvp(g_pita, 'going');
  perform public.invite_clicked(g_quinn);
  reset role;

  -- ---------- members who came in through a door ----------
  -- Mara's card link (passed hand to hand): the sign-up connects them to her (signup_doors_connect)
  m[6] := pg_temp.alpha_join(6, 'Tama', 'Whaanga', 'Auckland', 'Studio assistant', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 12)));
  m[7] := pg_temp.alpha_join(7, 'Aroha', 'Tane', 'Auckland', 'Vocalist', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 11)));
  m[8] := pg_temp.alpha_join(8, 'Ben', 'Carter', 'Auckland', 'Guitarist', null, false, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 11)));
  m[9] := pg_temp.alpha_join(9, 'Chloe', 'Martin', 'Hamilton', 'Manager', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1), 10)));
  -- two doors: Mara's work card, then the listening night's page
  m[10] := pg_temp.alpha_join(10, 'Daniel', 'Kim', 'Auckland', 'Keys', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1w), 9), pg_temp.alpha_door(jsonb_build_object('e', e1), 2)));
  -- the link Mara sent (a share)
  m[11] := pg_temp.alpha_join(11, 'Eva', 'Lindqvist', 'Auckland', 'Composer', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1, 't', 'alphamara01'), 8)));
  m[12] := pg_temp.alpha_join(12, 'Finn', 'Doyle', 'Dunedin', 'Bassist', null, false, 'nobody',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1, 't', 'alphamara01'), 8)));
  -- Jonah's work card link (a share)
  m[13] := pg_temp.alpha_join(13, 'Grace', 'Liu', 'Wellington', 'Assistant engineer', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code2w, 't', 'alphajonah01'), 7)));
  -- Tama passes Mara's card on (member page, "show their card"): Hiro comes in by it, introduced by Tama
  perform pg_temp.alpha_as(m[6]);
  passed := public.pass_on_card(m[1]);
  if passed is null then raise exception 'alpha seed: Tama could not pass on Mara''s card'; end if;
  perform public.record_share((passed ->> 'card_id')::uuid, 'pass_send', 'alphapass01');
  reset role;
  m[14] := pg_temp.alpha_join(14, 'Hiro', 'Tanaka', 'Auckland', 'Cellist', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code1, 't', 'alphapass01'), 6)));
  -- event pages
  m[15] := pg_temp.alpha_join(15, 'Isla', 'Brown', 'Auckland', 'Engineer', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e1), 5)));
  m[16] := pg_temp.alpha_join(16, 'Jack', 'Wilson', 'Wellington', 'Drummer', null, false, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e4), 5)));
  m[17] := pg_temp.alpha_join(17, 'Kiri', 'Parata', 'Auckland', 'DJ', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e6), 4)));
  -- personal invite links (?i=handle)
  m[18] := pg_temp.alpha_join(18, 'Leo', 'Rossi', 'Auckland', 'Trumpet', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('i', 'alpha_mara'), 4)));
  m[19] := pg_temp.alpha_join(19, 'Maya', 'Singh', 'Auckland', 'Publicist', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('i', 'alpha_priya'), 3)));
  -- email guests who then joined, from the link in their invite (event page with g=)
  m[20] := pg_temp.alpha_join(20, 'Nina', 'Kowal', 'Auckland', 'Singer', null, false, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e6, 'g', g_nina), 2)));
  m[21] := pg_temp.alpha_join(21, 'Omar', 'Haddad', 'Auckland', 'Director', 'Haddad Films', true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('e', e6, 'g', g_omar), 2)));
  -- Lev's card, at the venue
  m[22] := pg_temp.alpha_join(22, 'Rua', 'Tipene', 'Christchurch', 'Sound tech', null, true, 'exact',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code4), 2)));
  m[23] := pg_temp.alpha_join(23, 'Sione', 'Fifita', 'Christchurch', 'Vocalist', null, true, 'anyone',
    jsonb_build_array(pg_temp.alpha_door(jsonb_build_object('k', code4), 1)));
  -- the website again, no door
  m[24] := pg_temp.alpha_join(24, 'Tess', 'Moore', 'Auckland', 'Sync agent', null, false, 'exact');
  m[25] := pg_temp.alpha_join(25, 'Uma', 'Patel', 'Wellington', 'Lawyer', null, true, 'exact');
  m[26] := pg_temp.alpha_join(26, 'Vik', 'Sharma', 'Auckland', 'Producer', null, true, 'anyone');
  m[27] := pg_temp.alpha_join(27, 'Wren', 'Hughes', 'Auckland', 'Writer', null, true, 'exact');
  m[28] := pg_temp.alpha_join(28, 'Xavier', 'Ruiz', 'Christchurch', 'Promoter', null, false, 'exact');
  m[29] := pg_temp.alpha_join(29, 'Yara', 'Costa', 'Auckland', 'Designer', null, true, 'anyone');
  m[30] := pg_temp.alpha_join(30, 'Zane', 'Fox', 'Wellington', 'Guitarist', null, true, 'nobody');

  -- ---------- connections ----------
  -- scans (the card's QR code, docs/app/card.js): Ines scans Jonah; Tess scans Priya; Uma scans Mara's work card;
  -- Mara and Priya, and Lev and Mara, met in person. Each scan asks, and the card's owner accepts
  perform pg_temp.alpha_as(m[5]);  r := public.ask_by_card('alpha_jonah', code2, null, null);  reset role;
  perform pg_temp.alpha_as(m[2]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[24]);  r := public.ask_by_card('alpha_priya', code3, null, null);  reset role;
  perform pg_temp.alpha_as(m[3]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[25]);  r := public.ask_by_card('alpha_mara', code1w, null, null);  reset role;
  perform pg_temp.alpha_as(m[1]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[3]);  r := public.ask_by_card('alpha_mara', code1, null, null);  reset role;
  perform pg_temp.alpha_as(m[1]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  perform pg_temp.alpha_as(m[4]);  r := public.ask_by_card('alpha_mara', code1, null, null);  reset role;
  perform pg_temp.alpha_as(m[1]);  r := public.connection_accept((r ->> 'connection_id')::uuid);  reset role;
  -- requests, then the other one accepts (member page, Connect; Requests, Accept)
  foreach i in array array[2, 26, 27] loop
    perform pg_temp.alpha_as(m[i]);
    r := public.connect_request(m[case when i = 27 then 3 else 1 end], 'Good to meet you.', 'app');
    reset role;
    perform pg_temp.alpha_as(m[case when i = 27 then 3 else 1 end]);
    r := public.connection_accept((r ->> 'connection_id')::uuid);
    reset role;
  end loop;
  perform pg_temp.alpha_as(m[3]);
  r := public.connect_request(m[2], null, 'app');
  reset role;
  perform pg_temp.alpha_as(m[2]);
  r := public.connection_accept((r ->> 'connection_id')::uuid);
  reset role;
  -- one still waiting: Xavier asked Jonah, who hasn't answered
  perform pg_temp.alpha_as(m[28]);
  r := public.connect_request(m[2], 'Saw your open studio post.', 'directory');
  reset role;
  -- and a scan still waiting: Jonah shows his code on his phone, and Zane scans it
  select k.id into x from public.cards k where k.code = code2;
  perform pg_temp.alpha_as(m[2]);
  perform public.record_share(x, 'show', 'alphashow01');
  reset role;
  perform pg_temp.alpha_as(m[30]);
  r := public.ask_by_card('alpha_jonah', code2, null, 'alphashow01');
  reset role;
  if r ->> 'state' <> 'sent' then raise exception 'alpha seed: Zane scans Jonah: %', r; end if;

  -- ---------- team members, with confirmed work emails ----------
  -- the business's admin invites (Team, Invite), the member accepts (in-app notice), then adds their work email at the
  -- business and confirms it from the inbox
  perform pg_temp.alpha_as(m[1]);  r := public.team_invite(harbour, m[6], 'Studio assistant');  reset role;
  if r ->> 'status' <> 'invited' then raise exception 'alpha seed: team invite to Tama: %', r; end if;
  perform pg_temp.alpha_as(m[6]);  r := public.team_invite_answer((r ->> 'id')::uuid, true);  reset role;
  perform pg_temp.alpha_as(m[6]);
  r := public.work_email_add('tama@harbour-sound.' || pg_temp.alpha_domain(), harbour, 'Studio assistant', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[6]);
  reset role;
  perform pg_temp.alpha_as(m[2]);  r := public.team_invite(kiln, m[13], 'Assistant engineer');  reset role;
  if r ->> 'status' <> 'invited' then raise exception 'alpha seed: team invite to Grace: %', r; end if;
  perform pg_temp.alpha_as(m[13]);  r := public.team_invite_answer((r ->> 'id')::uuid, true);  reset role;
  perform pg_temp.alpha_as(m[13]);
  r := public.work_email_add('grace@kiln.' || pg_temp.alpha_domain(), kiln, 'Assistant engineer', 0, null);
  reset role;
  perform pg_temp.alpha_work_link(m[13]);
  reset role;
  -- an invite still open: Priya asks Maya to join Night Bus's team
  perform pg_temp.alpha_as(m[3]);  r := public.team_invite(nightbus, m[19], 'Press');  reset role;

  -- ---------- RSVPs (the event page): members going, some maybe, some to past nights ----------
  foreach i in array array[1, 6, 7, 8, 10, 11, 14, 15, 18, 25, 26] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility)
    values (e1, m[i], case when i in (8, 26) then 'maybe' else 'going' end, case when i = 8 then 'anonymous' else 'public' end);
    reset role;
  end loop;
  foreach i in array array[1, 6, 7, 11, 5] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e2, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[1, 3, 6, 9, 12] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e3, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[2, 5, 13, 16, 30] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e4, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[2, 13, 16] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e5, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[3, 17, 19, 20, 21, 24, 29] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility)
    values (e6, m[i], case when i = 29 then 'not_going' else 'going' end, 'public');
    reset role;
  end loop;
  foreach i in array array[3, 1, 19] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e7, m[i], 'going', 'public');
    reset role;
  end loop;
  foreach i in array array[4, 22, 23, 28] loop
    perform pg_temp.alpha_as(m[i]);
    insert into public.rsvps (event_id, profile_id, status, visibility) values (e8, m[i], 'going', 'public');
    reset role;
  end loop;

  -- ---------- three lists ----------
  -- Mara's own list of her connections; the Harbour Sound list of its guests; Priya's own list
  perform pg_temp.alpha_as(m[1]);
  lst1 := public.list_save(null, 'Studio regulars', null);
  perform public.list_add(lst1, array[m[6], m[7], m[8], m[9], m[11], m[14], m[26]]);
  lst2 := public.list_save(null, 'Listening night crowd', harbour);
  perform public.list_add(lst2, array[m[6], m[7], m[10], m[15], m[18], m[25]]);
  reset role;
  perform pg_temp.alpha_as(m[3]);
  lst3 := public.list_save(null, 'Label friends', null);
  perform public.list_add(lst3, array[m[1], m[2], m[24], m[27], o_pita, o_quinn]);
  reset role;

  -- ---------- invites to members ----------
  -- Mara invites her list to the songwriters' circle; Jonah invites his connections to the open studio
  perform pg_temp.alpha_as(m[1]);
  r := public.invite_people_to_event(p_event => e2, p_list => lst1, p_ids => null, p_message => 'A small one this time.');
  reset role;
  perform pg_temp.alpha_as(m[2]);
  r := public.invite_people_to_event(p_event => e4, p_list => null, p_ids => array[m[1], m[3], m[5]], p_message => null);
  reset role;

  -- ---------- a board (the app admin makes it; members ask to join or are invited; posts) ----------
  perform pg_temp.alpha_as_admin(sam);
  brd := public.board_create('Alpha sync briefs', 'Briefs, questions and who has the rights to what.', true, 'public',
    array['sync', 'briefs']);
  reset role;
  foreach i in array array[1, 3, 5, 6] loop
    perform pg_temp.alpha_as(m[i]);
    perform public.board_request_join(brd, 'Keen to see the briefs.');
    reset role;
  end loop;
  -- the moderator's list of requests (read here as the owner), each approved
  for x in select q.id from public.board_requests q where q.board_id = brd and q.decided_at is null order by q.created_at loop
    perform pg_temp.alpha_as_admin(sam);
    perform public.board_decide(x, true);
    reset role;
  end loop;
  -- posts: a brief, a discussion, a job
  perform pg_temp.alpha_as(m[1]);
  x := public.board_post_create(brd, 'brief', 'Warm piano piece for a café ad', 'Thirty seconds, no vocals.',
    jsonb_build_object('deadline', 'Friday', 'budget', 'Small'));
  reset role;
  perform pg_temp.alpha_as(m[3]);
  x := public.board_post_create(brd, 'discussion', 'Who clears samples here?', 'Asking for a friend.', '{}');
  reset role;
  perform pg_temp.alpha_as_admin(sam);
  x := public.board_post_create(brd, 'job', 'Studio runner, two days a week', 'Paid, Auckland.', '{}');
  reset role;

  update private.join_form_settings set per_minute = brake where id;
  perform set_config('request.jwt.claims', '{}', true);
end $alpha$;

select (select count(*) from public.profiles p where p.id::text like '__ALPHA_PREFIX__%') as alpha_members,
       (select count(*) from public.businesses b where b.handle like 'alpha\_%') as alpha_businesses,
       (select count(*) from public.events e join public.businesses b on b.id = e.business_id where b.handle like 'alpha\_%') as alpha_events,
       (select count(*) from public.signup_doors d join public.signups s on s.id = d.signup_id where s.email like 'alpha.%') as alpha_doors;
"""


RESET = r"""-- Rebuilds staging from whatever state it is in (review-fixes 25, 21 Dec 2026). Staging only: it refuses on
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
    __EMPTIED__];
  kept text[] := array[
    __KEPT__];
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
  select count(*), count(*) filter (where not (u.id::text like '__FIRST_PREFIX__%' or u.id::text like '__ALPHA_PREFIX__%'))
  into accounts, not_seed_accounts from auth.users u;
  raise notice 'staging reset: removing % accounts, % of them not seed accounts', accounts, not_seed_accounts;
  execute 'truncate table ' || array_to_string(emptied, ', ') || ' restart identity';
  __REFILL__
  delete from auth.users;
  return next;
end $fn$;

select accounts, not_seed_accounts from pg_temp.zz_staging_reset();
"""

# The count line the rolled-back runs end with (and the checks they make), as one SQL expression.
COUNTS = r"""format('members=%s businesses=%s events=%s rsvps=%s lists=%s list_members=%s boards=%s board_members=%s board_posts=%s consent_rows=%s doors=%s connections=%s pending=%s shares=%s introductions=%s team=%s work_emails=%s event_invites=%s guest_invites=%s accounts=%s queued: signups=%s event_invites=%s guest_invites=%s work_email_messages=%s',
    (select count(*) from public.profiles where deleted_at is null), (select count(*) from public.businesses),
    (select count(*) from public.events), (select count(*) from public.rsvps), (select count(*) from public.lists),
    (select count(*) from public.list_members), (select count(*) from public.boards), (select count(*) from public.board_members),
    (select count(*) from public.board_posts), (select count(*) from public.email_consents), (select count(*) from public.signup_doors),
    (select count(*) from public.connections where status = 'accepted'), (select count(*) from public.connections where status = 'pending'),
    (select count(*) from public.card_shares), (select count(*) from public.introductions),
    (select count(*) from public.business_members where role = 'team'), (select count(*) from public.work_emails),
    (select count(*) from public.event_invites), (select count(*) from public.guest_invites), (select count(*) from auth.users),
    (select count(*) from public.signups where thanks_sent_at is null),
    (select count(*) from public.event_invites where emailed_at is null),
    (select count(*) from public.guest_invites where emailed_at is null),
    (select count(*) from public.work_email_messages where sent_at is null and used_at is null))"""

# Checks made on the alpha's rows after it runs, in both rolled-back runs: (what, SQL that is true when right).
ALPHA_CHECKS = [
    ('30 alpha members', "(select count(*) from public.profiles where id::text like '__ALPHA_PREFIX__%' and deleted_at is null) = 30"),
    ('each alpha member has both consent rows, linked to the profile',
     "not exists (select 1 from public.profiles p where p.id::text like '__ALPHA_PREFIX__%' and "
     "(select count(*) from public.email_consents c where c.profile_id = p.id) < 2)"),
    ('some ticked box 2 and some did not',
     "(select count(distinct s.hear_from) from public.signups s where s.email like 'alpha.%') = 2"),
    ('each alpha member came through the join form and an approval',
     "not exists (select 1 from public.profiles p where p.id::text like '__ALPHA_PREFIX__%' and (p.joined_signup is null or "
     "not exists (select 1 from public.signups s where s.id = p.joined_signup and s.approved and s.welcome_sent_at is not null)))"),
    ('the members who came by a door carry it and who brought them in',
     "(select count(*) from public.profiles p where p.id::text like '__ALPHA_PREFIX__%' and p.brought_in_by is not null) = 18"),
    ('every door of an alpha sign-up is proven or claimed, none dropped',
     "(select count(*) from public.signup_doors d join public.signups s on s.id = d.signup_id where s.email like 'alpha.%') >= 19"),
    ('card and share doors connected the new member to the card owner',
     "exists (select 1 from public.connections c where c.requester = pg_temp.alpha_id(6) and c.addressee = pg_temp.alpha_id(1) and c.status = 'accepted')"),
    ('a passed-on card made an introduction',
     "exists (select 1 from public.introductions i where i.introducer = pg_temp.alpha_id(6))"),
    ('4 businesses, 8 events', "(select count(*) from public.businesses where handle like 'alpha\\_%') = 4 and "
     "(select count(*) from public.events e join public.businesses b on b.id = e.business_id where b.handle like 'alpha\\_%') = 8"),
    ('an event within the next day', "exists (select 1 from public.events e join public.businesses b on b.id = e.business_id "
     "where b.handle like 'alpha\\_%' and e.starts_at between now() + interval '20 hours' and now() + interval '26 hours')"),
    ('3 lists with members', "(select count(*) from public.lists l where exists (select 1 from public.list_members x where x.list_id = l.id) "
     "and (l.owner::text like '__ALPHA_PREFIX__%' or l.business_id in (select id from public.businesses where handle like 'alpha\\_%'))) = 3"),
    ('one connection still waiting', "(select count(*) from public.connections where status = 'pending' and requester = pg_temp.alpha_id(28)) = 1"),
    ('a scan in person still waiting', "(select count(*) from public.connections c join public.connection_requests r on r.connection_id = c.id "
     "where c.status = 'pending' and c.source = 'scan' and c.requester = pg_temp.alpha_id(30) and r.in_person and r.outcome is null) = 1"),
    ('2 team members with confirmed work emails', "(select count(*) from public.business_members m join public.work_emails w "
     "on w.profile_id = m.profile_id and w.business_id = m.business_id where m.role = 'team' and m.profile_id::text like '__ALPHA_PREFIX__%') = 2"),
    ('invites to members and to email guests', "(select count(*) from public.event_invites i where i.invited_by::text like '__ALPHA_PREFIX__%') > 0 "
     "and (select count(*) from public.guest_invites g where g.invited_by = pg_temp.alpha_id(3)) = 4"),
    ('an email guest answered', "exists (select 1 from public.guest_invites g where g.invited_by = pg_temp.alpha_id(3) and g.rsvp = 'going')"),
    ('a board with members and posts', "exists (select 1 from public.boards b where b.name = 'Alpha sync briefs' "
     "and (select count(*) from public.board_members m where m.board_id = b.id) = 5 and (select count(*) from public.board_posts p where p.board_id = b.id) = 3)"),
    ('the join form brake is put back', "(select per_minute from private.join_form_settings where id) = __BRAKE_BEFORE__"),
    ('the first seed is untouched', "exists (select 1 from public.profiles where id = '__SEED_ADMIN__' and handle = 'seed_admin') "
     "and exists (select 1 from public.profiles where id = '5eed0000-0000-4000-8000-000000000002' and handle = 'seed_member')"),
]


def alpha_sql():
    vals = dict(test_member_steps(), **join_texts(), DOMAIN=DOMAIN, SEED_ADMIN=SEED_ADMIN, ALPHA_PREFIX=ALPHA_PREFIX)
    return fill(ALPHA, vals)


def reset_sql():
    return fill(RESET, {'EMPTIED': sql_list(EMPTIED), 'KEPT': sql_list(KEPT), 'REFILL': refill(),
                        'FIRST_PREFIX': FIRST_PREFIX, 'ALPHA_PREFIX': ALPHA_PREFIX})


def checks_sql(brake_var):
    out = []
    for what, cond in ALPHA_CHECKS:
        cond = fill(cond, {'ALPHA_PREFIX': ALPHA_PREFIX, 'SEED_ADMIN': SEED_ADMIN, 'BRAKE_BEFORE': brake_var})
        out.append(f"    if coalesce(({cond}), false) then ok := ok + 1; else problems := array_append(problems, {sq(what)}); end if;")
    return '\n'.join(out)


def sq(s):
    return "'" + s.replace("'", "''") + "'"


def quoted(tag, text):
    if f'${tag}$' in text:
        raise BuildError(f'the text holds ${tag}$, which the test block needs for itself')
    return f'${tag}$\n{text}\n${tag}$'


def test_sql(which):
    """A block that runs the seed (or the reset, then both seeds), checks it, ends with the count line, and raises so
    nothing stays. Store it with tools/staging_send.py and run it with `sql_send.py run`."""
    alpha = alpha_sql()
    if which == 'alpha':
        steps = f"""    before := {COUNTS};
    execute {quoted('w25alpha', alpha)};"""
        head = "'TEST ok=% problems=% | before: % | after: %', ok, p, before, after"
    elif which == 'reset':
        steps = f"""    select count(*), count(*) filter (where not (u.id::text like '{FIRST_PREFIX}%' or u.id::text like '{ALPHA_PREFIX}%'))
      into n_acc, n_other from auth.users u;
    before := {COUNTS};
    execute {quoted('w25reset', reset_sql())};
    mid := {COUNTS};
    if mid like 'members=0 businesses=0 events=0 rsvps=0 lists=0 list_members=0 boards=0 board_members=0 board_posts=0 consent_rows=0 doors=0 %' and mid like '% accounts=0 %' then ok := ok + 1;
    else problems := array_append(problems, 'the reset left rows'); end if;
    if exists (select 1 from zz_scratch.blocks) then ok := ok + 1; else problems := array_append(problems, 'the scratch blocks went'); end if;
    if exists (select 1 from private.message_kinds) and exists (select 1 from public.wire_settings where id) then ok := ok + 1;
    else problems := array_append(problems, 'reference rows went'); end if;
    execute {quoted('w25first', read(FIRST_PATH))};
    execute {quoted('w25alpha', alpha)};"""
        head = ("'TEST ok=% problems=% | accounts before reset: % (not seed: %) | before: % | after reset: % | after both seeds: %', "
                "ok, p, n_acc, n_other, before, mid, after")
    else:
        raise BuildError(f'--test takes alpha or reset, not {which!r}')
    return f"""-- Built by `python3 tools/seed_build.py --test {which}`: rolled back, nothing stays.
do $w25$
declare res text; ctx text; ok int := 0; problems text[] := '{{}}'; before text; mid text; after text; p text;
  lh jsonb; brake int; n_acc bigint; n_other bigint;
begin
  begin
    select s.per_minute into brake from private.join_form_settings s where s.id;
{steps}
    after := {COUNTS};
{checks_sql('brake')}
    -- the link check over the whole database, read fresh (it answers from a 60-second cache), as the owner
    perform set_config('request.jwt.claims', '{{}}', true);
    update private.health_runs set at = null where id = 1;
    lh := public.link_health();
    if (lh ->> 'ok')::boolean and not lh ? 'cached' then ok := ok + 1;
    else problems := array_append(problems, 'link_health: ' || left(coalesce((lh -> 'problems')::text, lh::text), 600)); end if;
    p := case when cardinality(problems) = 0 then 'none' else array_to_string(problems, '; ') end;
    raise exception {head};
  exception when others then
    get stacked diagnostics ctx = pg_exception_context;
    res := case when sqlerrm like 'TEST ok=%' then sqlerrm else 'TEST ok=0 problems=stopped: ' || sqlerrm || ' (where: ' || left(ctx, 800) || ')' end;
  end;
  raise exception '%', res;
end $w25$;
"""


def main(argv):
    try:
        if argv == ['--alpha']:
            sys.stdout.write(alpha_sql())
        elif argv == ['--reset']:
            sys.stdout.write(reset_sql())
        elif len(argv) == 2 and argv[0] == '--test':
            sys.stdout.write(test_sql(argv[1]))
        elif argv == ['--write']:
            for path, text in ((ALPHA_PATH, alpha_sql()), (RESET_PATH, reset_sql())):
                with open(path, 'w', encoding='utf-8', newline='') as f:
                    f.write(text)
                print(f'wrote {os.path.relpath(path, ROOT)} ({len(text)} characters)')
        else:
            print(__doc__.split('\n\n')[1])
            return 2
    except BuildError as e:
        print(f'seed_build.py: {e}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
