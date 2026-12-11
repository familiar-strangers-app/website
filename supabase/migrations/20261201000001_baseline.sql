-- Baseline: everything the database had before the migration files that follow, made from production's saved
-- definitions (11 Dec 2026). Until now these existed only in the database: 23 tables and a view, 40 functions,
-- 52 row-level security rules, 11 triggers, 3 scheduled jobs, the media bucket, the private schema and the
-- default privileges. It runs second, after baseline_signups, so an empty project can be built from the files alone.
--
-- Production already has all of this. Nothing here is applied there; its migration history records it as the
-- 36 early migrations that had no file (app_phase1_core through admin_backoffice_swap).
--
-- What it leaves out on purpose: columns, constraints, indexes, rules, triggers and grants that a later file adds
-- (those files make them, in their order), and every row of data. A few functions that later files replace are made
-- here in the form that later file gives them, because something in this file or before that file needs them to
-- exist; each says which file makes the final version.
--
-- Runs only on an empty database. On one that is already built it stops at once with an error and changes nothing,
-- because running it again there would put back older versions of things later files changed (grants on the join
-- list, several functions). Production and staging already have everything here: there it is marked as applied in
-- the migration history instead (supabase/BY_HAND.md). The check only stops the whole file when the file runs as one
-- piece (the CLI, or the SQL editor with the whole file pasted), never statement by statement.
-- tools/baseline_static_check.py checks it against the names production has; tools/baseline_compare.py compares a
-- database built from these files with production, once one is built.

do $empty_only$
begin
  if to_regclass('public.profiles') is not null then
    raise exception 'This database is already built, so the baseline will not run here (it would undo later changes). '
      'Mark it as applied instead: supabase migration repair --status applied 20261201000001 (see supabase/BY_HAND.md).';
  end if;
end $empty_only$;

-- Some functions below read tables that later files make. Their bodies are checked when they first run, not now.
set check_function_bodies = off;

-- ---------- schemas, extensions, default privileges ----------
create schema if not exists private;
grant usage on schema private to authenticated;

create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema public;

-- Tables, sequences and functions the migrations make in public start with no grants to anon, authenticated or the
-- service role; each file grants what it needs. (groups_2a_grants_message_source repeats the table part.)
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke select, insert, update, delete on tables from service_role;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated, service_role;
alter default privileges for role postgres in schema public revoke execute on functions from public, anon, authenticated, service_role;

-- ---------- private tables ----------
create table if not exists private.admins (
  user_id uuid not null,
  added_at timestamptz not null default now(),
  constraint admins_pkey primary key (user_id),
  constraint admins_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade
);

create table if not exists private.health_runs (
  id integer not null default 1,
  at timestamptz,
  result jsonb,
  constraint health_runs_pkey primary key (id),
  constraint health_runs_id_check check (id = 1)
);

-- ---------- members ----------
create table if not exists public.profiles (
  id uuid not null,
  handle text not null,
  first_name text not null,
  last_name text not null default ''::text,
  city text,
  roles text,
  company text,
  linkedin text,
  about jsonb not null default '{}'::jsonb,
  locale text not null default 'en'::text,
  auto_accept boolean not null default false,
  card_token uuid not null default gen_random_uuid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  onboard_started_at timestamptz,
  interests text[] not null default '{}'::text[],
  host_interest text,
  share_interest text,
  searchable boolean not null default false,
  avatar_path text,
  card_photo boolean not null default false,
  aka text,
  constraint profiles_pkey primary key (id),
  constraint profiles_id_fkey foreign key (id) references auth.users(id) on delete cascade,
  constraint profiles_aka_check check (length(aka) <= 80),
  constraint profiles_avatar_path_check check (avatar_path ~ '^u/[0-9a-f-]{36}/[A-Za-z0-9_.-]+$'::text),
  constraint profiles_city_check check (length(city) <= 120),
  constraint profiles_company_check check (length(company) <= 200),
  constraint profiles_first_name_check check (length(first_name) >= 1 and length(first_name) <= 80),
  constraint profiles_handle_check check (handle ~ '^[A-Za-z0-9_]{2,30}$'::text),
  constraint profiles_host_interest_check check (host_interest = any (array['yes'::text, 'no'::text])),
  constraint profiles_interests_size check (cardinality(interests) <= 40),
  constraint profiles_last_name_check check (length(last_name) <= 80),
  constraint profiles_linkedin_check check (length(linkedin) <= 300),
  constraint profiles_locale_check check (locale = any (array['en'::text, 'ja'::text, 'es-419'::text, 'ko'::text])),
  constraint profiles_roles_check check (length(roles) <= 500),
  constraint profiles_share_interest_check check (share_interest = any (array['yes'::text, 'paid'::text, 'busy'::text]))
);
create unique index if not exists profiles_card_token_unique on public.profiles (card_token);
create unique index if not exists profiles_handle_unique on public.profiles (lower(handle));

create table if not exists public.profile_private (
  id uuid not null,
  work_email text,
  channels jsonb not null default '{}'::jsonb,
  card_shows jsonb not null default '{"email": false, "channels": true, "work_email": false}'::jsonb,
  updated_at timestamptz not null default now(),
  birth_day smallint,
  birth_month smallint,
  constraint profile_private_pkey primary key (id),
  constraint profile_private_id_fkey foreign key (id) references public.profiles(id) on delete cascade,
  constraint birthday_valid check (((birth_day is null) = (birth_month is null)) and ((birth_month is null) or (birth_day <= case when birth_month = 2 then 29 when birth_month = any (array[4, 6, 9, 11]) then 30 else 31 end))),
  constraint profile_private_birth_day_check check (birth_day >= 1 and birth_day <= 31),
  constraint profile_private_birth_month_check check (birth_month >= 1 and birth_month <= 12),
  constraint profile_private_work_email_check check (length(work_email) <= 200)
);

-- ---------- businesses ----------
create table if not exists public.businesses (
  id uuid not null default gen_random_uuid(),
  name text not null,
  handle text not null,
  description text,
  city text,
  parent_id uuid,
  links jsonb not null default '[]'::jsonb,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  logo_path text,
  is_venue boolean not null default false,
  address text,
  lat double precision,
  lng double precision,
  constraint businesses_pkey primary key (id),
  constraint businesses_created_by_fkey foreign key (created_by) references public.profiles(id) on delete set null,
  constraint businesses_parent_id_fkey foreign key (parent_id) references public.businesses(id) on delete set null,
  constraint businesses_address_check check (length(address) <= 300),
  constraint businesses_city_check check (length(city) <= 120),
  constraint businesses_description_check check (length(description) <= 2000),
  constraint businesses_handle_check check (handle ~ '^[A-Za-z0-9_]{2,30}$'::text),
  constraint businesses_logo_path_check check (logo_path ~ '^b/[0-9a-f-]{36}/[A-Za-z0-9_.-]+$'::text),
  constraint businesses_name_check check (length(name) >= 1 and length(name) <= 120)
);
create index if not exists businesses_created_by_fkey_idx on public.businesses (created_by);
create unique index if not exists businesses_handle_unique on public.businesses (lower(handle));
create index if not exists businesses_parent_id_fkey_idx on public.businesses (parent_id);

create table if not exists public.business_members (
  business_id uuid not null,
  profile_id uuid not null,
  role text not null default 'team'::text,
  title text,
  added_at timestamptz not null default now(),
  constraint business_members_pkey primary key (business_id, profile_id),
  constraint business_members_business_id_fkey foreign key (business_id) references public.businesses(id) on delete cascade,
  constraint business_members_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade,
  constraint business_members_role_check check (role = any (array['admin'::text, 'team'::text])),
  constraint business_members_title_check check (length(title) <= 120)
);
create index if not exists business_members_profile_id_fkey_idx on public.business_members (profile_id);

create table if not exists public.business_follows (
  business_id uuid not null,
  profile_id uuid not null,
  event_invites boolean not null default true,
  news boolean not null default false,
  jobs boolean not null default false,
  creative boolean not null default false,
  created_at timestamptz not null default now(),
  constraint business_follows_pkey primary key (business_id, profile_id),
  constraint business_follows_business_id_fkey foreign key (business_id) references public.businesses(id) on delete cascade,
  constraint business_follows_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade
);
create index if not exists business_follows_profile_id_fkey_idx on public.business_follows (profile_id);

create table if not exists public.work_emails (
  id uuid not null default gen_random_uuid(),
  profile_id uuid not null default auth.uid(),
  email text not null,
  business_id uuid,
  title text,
  position integer not null default 0,
  created_at timestamptz not null default now(),
  constraint work_emails_pkey primary key (id),
  constraint work_emails_business_id_fkey foreign key (business_id) references public.businesses(id) on delete set null,
  constraint work_emails_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade,
  constraint work_emails_email_check check (length(email) <= 200 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'::text),
  constraint work_emails_title_check check (length(title) <= 120)
);
create index if not exists work_emails_business_id_idx on public.work_emails (business_id);
create unique index if not exists work_emails_one_each on public.work_emails (profile_id, lower(email));

-- ---------- events ----------
create table if not exists public.event_series (
  id uuid not null default gen_random_uuid(),
  business_id uuid not null,
  host_id uuid not null,
  title text not null,
  description text,
  venue text,
  address text,
  city text,
  links jsonb not null default '[]'::jsonb,
  visibility text not null default 'members'::text,
  capacity integer,
  timezone text not null,
  start_time time without time zone not null,
  duration_minutes integer not null default 180,
  every_weeks integer not null default 1,
  starts_on date not null,
  ends_on date,
  created_at timestamptz not null default now(),
  cover_path text,
  poster_path text,
  partners jsonb not null default '[]'::jsonb,
  venue_business_id uuid,
  lat double precision,
  lng double precision,
  constraint event_series_pkey primary key (id),
  constraint event_series_business_id_fkey foreign key (business_id) references public.businesses(id) on delete cascade,
  constraint event_series_host_id_fkey foreign key (host_id) references public.profiles(id) on delete cascade,
  constraint event_series_venue_business_id_fkey foreign key (venue_business_id) references public.businesses(id) on delete set null,
  constraint event_series_capacity_check check (capacity > 0),
  constraint event_series_check check (ends_on is null or ends_on >= starts_on),
  constraint event_series_cover_path_check check (cover_path ~ '^s/[0-9a-f-]{36}/[A-Za-z0-9_.-]+$'::text),
  constraint event_series_description_check check (length(description) <= 5000),
  constraint event_series_duration_minutes_check check (duration_minutes >= 15 and duration_minutes <= 1440),
  constraint event_series_every_weeks_check check (every_weeks >= 1 and every_weeks <= 4),
  constraint event_series_partners_check check (jsonb_typeof(partners) = 'array'::text and jsonb_array_length(partners) <= 24),
  constraint event_series_poster_path_check check (poster_path ~ '^s/[0-9a-f-]{36}/[A-Za-z0-9_.-]+$'::text),
  constraint event_series_title_check check (length(title) >= 1 and length(title) <= 200),
  constraint event_series_visibility_check check (visibility = any (array['members'::text, 'public'::text]))
);
create index if not exists event_series_business_id_fkey_idx on public.event_series (business_id);
create index if not exists event_series_host_id_fkey_idx on public.event_series (host_id);
create index if not exists event_series_venue_business_id_fkey_idx on public.event_series (venue_business_id);

create table if not exists public.events (
  id uuid not null default gen_random_uuid(),
  host_id uuid not null,
  title text not null,
  description text,
  translations jsonb not null default '{}'::jsonb,
  starts_at timestamptz not null,
  ends_at timestamptz,
  timezone text not null default 'UTC'::text,
  city text,
  venue text,
  capacity integer,
  visibility text not null default 'members'::text,
  rsvp_open boolean not null default true,
  created_at timestamptz not null default now(),
  business_id uuid,
  address text,
  links jsonb not null default '[]'::jsonb,
  series_id uuid,
  occurs_on date,
  detached boolean not null default false,
  cancelled boolean not null default false,
  cover_path text,
  poster_path text,
  partners jsonb not null default '[]'::jsonb,
  venue_business_id uuid,
  lat double precision,
  lng double precision,
  constraint events_pkey primary key (id),
  constraint events_business_id_fkey foreign key (business_id) references public.businesses(id) on delete cascade,
  constraint events_host_id_fkey foreign key (host_id) references public.profiles(id) on delete cascade,
  constraint events_series_id_fkey foreign key (series_id) references public.event_series(id) on delete set null,
  constraint events_venue_business_id_fkey foreign key (venue_business_id) references public.businesses(id) on delete set null,
  constraint events_address_check check (length(address) <= 300),
  constraint events_capacity_check check (capacity is null or capacity > 0),
  constraint events_city_check check (length(city) <= 120),
  constraint events_cover_path_check check (cover_path ~ '^[es]/[0-9a-f-]{36}/[A-Za-z0-9_.-]+$'::text),
  constraint events_description_check check (length(description) <= 5000),
  constraint events_partners_check check (jsonb_typeof(partners) = 'array'::text and jsonb_array_length(partners) <= 24),
  constraint events_poster_path_check check (poster_path ~ '^[es]/[0-9a-f-]{36}/[A-Za-z0-9_.-]+$'::text),
  constraint events_title_check check (length(title) >= 1 and length(title) <= 200),
  constraint events_venue_check check (length(venue) <= 300),
  constraint events_visibility_check check (visibility = any (array['members'::text, 'public'::text]))
);
create index if not exists events_business_id_fkey_idx on public.events (business_id);
create index if not exists events_host_id_fkey_idx on public.events (host_id);
create unique index if not exists events_series_night on public.events (series_id, occurs_on) where series_id is not null;
create index if not exists events_venue_business_id_fkey_idx on public.events (venue_business_id);

create table if not exists public.event_organizers (
  event_id uuid not null,
  profile_id uuid not null,
  constraint event_organizers_pkey primary key (event_id, profile_id),
  constraint event_organizers_event_id_fkey foreign key (event_id) references public.events(id) on delete cascade,
  constraint event_organizers_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade
);
create index if not exists event_organizers_profile_id_fkey_idx on public.event_organizers (profile_id);

create table if not exists public.rsvps (
  event_id uuid not null,
  profile_id uuid not null,
  status text not null default 'going'::text,
  visibility text not null default 'public'::text,
  checked_in_at timestamptz,
  created_at timestamptz not null default now(),
  constraint rsvps_pkey primary key (event_id, profile_id),
  constraint rsvps_event_id_fkey foreign key (event_id) references public.events(id) on delete cascade,
  constraint rsvps_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade,
  constraint rsvps_status_check check (status = any (array['going'::text, 'maybe'::text, 'not_going'::text])),
  constraint rsvps_visibility_check check (visibility = any (array['public'::text, 'anonymous'::text]))
);
create index if not exists rsvps_profile_id_fkey_idx on public.rsvps (profile_id);

create table if not exists public.series_regulars (
  series_id uuid not null,
  profile_id uuid not null,
  created_at timestamptz not null default now(),
  constraint series_regulars_pkey primary key (series_id, profile_id),
  constraint series_regulars_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade,
  constraint series_regulars_series_id_fkey foreign key (series_id) references public.event_series(id) on delete cascade
);
create index if not exists series_regulars_profile_id_fkey_idx on public.series_regulars (profile_id);

create table if not exists public.reminders_sent (
  event_id uuid not null,
  profile_id uuid not null,
  sent_at timestamptz not null default now(),
  constraint reminders_sent_pkey primary key (event_id, profile_id),
  constraint reminders_sent_event_id_fkey foreign key (event_id) references public.events(id) on delete cascade,
  constraint reminders_sent_profile_id_fkey foreign key (profile_id) references public.profiles(id) on delete cascade
);
create index if not exists reminders_sent_profile_id_fkey_idx on public.reminders_sent (profile_id);

-- ---------- connections and contacts ----------
create table if not exists public.connections (
  id uuid not null default gen_random_uuid(),
  requester uuid not null,
  addressee uuid not null,
  status text not null default 'pending'::text,
  source text not null default 'app'::text,
  event_id uuid,
  created_at timestamptz not null default now(),
  accepted_at timestamptz,
  face_id uuid,
  face_owner uuid,
  constraint connections_pkey primary key (id),
  constraint connections_addressee_fkey foreign key (addressee) references public.profiles(id) on delete cascade,
  constraint connections_event_fk foreign key (event_id) references public.events(id) on delete set null,
  constraint connections_face_id_fkey foreign key (face_id) references public.work_emails(id) on delete set null,
  constraint connections_face_owner_fkey foreign key (face_owner) references public.profiles(id) on delete set null,
  constraint connections_requester_fkey foreign key (requester) references public.profiles(id) on delete cascade,
  constraint connections_check check (requester <> addressee),
  constraint connections_status_check check (status = any (array['pending'::text, 'accepted'::text]))
  -- connections_source_check is made by directory_no_spam
);
create index if not exists connections_addressee_fkey_idx on public.connections (addressee);
create index if not exists connections_event_fk_idx on public.connections (event_id);
create index if not exists connections_face_id_fkey_idx on public.connections (face_id);
create index if not exists connections_face_owner_fkey_idx on public.connections (face_owner);
create unique index if not exists connections_pair_unique on public.connections (least(requester, addressee), greatest(requester, addressee));
create index if not exists connections_requester_fkey_idx on public.connections (requester);

create table if not exists public.contact_notes (
  owner uuid not null,
  contact uuid not null,
  how_met text,
  note text,
  updated_at timestamptz not null default now(),
  constraint contact_notes_pkey primary key (owner, contact),
  constraint contact_notes_contact_fkey foreign key (contact) references public.profiles(id) on delete cascade,
  constraint contact_notes_owner_fkey foreign key (owner) references public.profiles(id) on delete cascade,
  constraint contact_notes_how_met_check check (length(how_met) <= 300),
  constraint contact_notes_note_check check (length(note) <= 4000)
);
create index if not exists contact_notes_contact_fkey_idx on public.contact_notes (contact);

create table if not exists public.introductions (
  id uuid not null default gen_random_uuid(),
  introducer uuid not null,
  person_a uuid not null,
  person_b uuid not null,
  note text,
  created_at timestamptz not null default now(),
  constraint introductions_pkey primary key (id),
  constraint introductions_introducer_fkey foreign key (introducer) references public.profiles(id) on delete cascade,
  constraint introductions_person_a_fkey foreign key (person_a) references public.profiles(id) on delete cascade,
  constraint introductions_person_b_fkey foreign key (person_b) references public.profiles(id) on delete cascade,
  constraint introductions_check check (person_a <> person_b and introducer <> person_a and introducer <> person_b),
  constraint introductions_note_check check (length(note) <= 1000)
);
create unique index if not exists introductions_once on public.introductions (introducer, least(person_a, person_b), greatest(person_a, person_b));
create index if not exists introductions_person_a_fkey_idx on public.introductions (person_a);
create index if not exists introductions_person_b_fkey_idx on public.introductions (person_b);

create table if not exists public.person_follows (
  follower uuid not null,
  followed uuid not null,
  created_at timestamptz not null default now(),
  constraint person_follows_pkey primary key (follower, followed),
  constraint person_follows_followed_fkey foreign key (followed) references public.profiles(id) on delete cascade,
  constraint person_follows_follower_fkey foreign key (follower) references public.profiles(id) on delete cascade,
  constraint person_follows_check check (follower <> followed)
);
create index if not exists person_follows_followed_fkey_idx on public.person_follows (followed);

create table if not exists public.my_log_events (
  id uuid not null default gen_random_uuid(),
  owner uuid not null default auth.uid(),
  name text not null,
  happened_on date not null,
  place text,
  notes text,
  created_at timestamptz not null default now(),
  constraint my_log_events_pkey primary key (id),
  constraint my_log_events_owner_fkey foreign key (owner) references public.profiles(id) on delete cascade,
  constraint my_log_events_name_check check (length(name) >= 1 and length(name) <= 200),
  constraint my_log_events_notes_check check (length(notes) <= 2000),
  constraint my_log_events_place_check check (length(place) <= 200)
);
create index if not exists my_log_events_owner_fkey_idx on public.my_log_events (owner);

create table if not exists public.offline_contacts (
  id uuid not null default gen_random_uuid(),
  owner uuid not null default auth.uid(),
  name text not null,
  company text,
  roles text,
  email text,
  links jsonb not null default '[]'::jsonb,
  notes text,
  created_at timestamptz not null default now(),
  constraint offline_contacts_pkey primary key (id),
  constraint offline_contacts_owner_fkey foreign key (owner) references public.profiles(id) on delete cascade,
  constraint offline_contacts_company_check check (length(company) <= 200),
  constraint offline_contacts_email_check check (length(email) <= 200),
  constraint offline_contacts_name_check check (length(name) >= 1 and length(name) <= 160),
  constraint offline_contacts_notes_check check (length(notes) <= 4000),
  constraint offline_contacts_roles_check check (length(roles) <= 300)
);
create index if not exists offline_contacts_owner_fkey_idx on public.offline_contacts (owner);

create table if not exists public.met_at (
  id uuid not null default gen_random_uuid(),
  owner uuid not null default auth.uid(),
  member_id uuid,
  offline_id uuid,
  event_id uuid,
  log_event_id uuid,
  source text not null default 'manual'::text,
  created_at timestamptz not null default now(),
  constraint met_at_pkey primary key (id),
  constraint met_at_event_id_fkey foreign key (event_id) references public.events(id) on delete cascade,
  constraint met_at_log_event_id_fkey foreign key (log_event_id) references public.my_log_events(id) on delete cascade,
  constraint met_at_member_id_fkey foreign key (member_id) references public.profiles(id) on delete cascade,
  constraint met_at_offline_id_fkey foreign key (offline_id) references public.offline_contacts(id) on delete cascade,
  constraint met_at_owner_fkey foreign key (owner) references public.profiles(id) on delete cascade,
  constraint met_at_check check ((member_id is null) <> (offline_id is null)),
  constraint met_at_check1 check ((event_id is null) <> (log_event_id is null)),
  constraint met_at_source_check check (source = any (array['manual'::text, 'scan'::text]))
);
create index if not exists met_at_event_id_fkey_idx on public.met_at (event_id);
create index if not exists met_at_log_event_id_fkey_idx on public.met_at (log_event_id);
create index if not exists met_at_member_id_fkey_idx on public.met_at (member_id);
create index if not exists met_at_offline_id_fkey_idx on public.met_at (offline_id);
create unique index if not exists met_at_unique on public.met_at (owner, coalesce(member_id, offline_id), coalesce(event_id, log_event_id));

create table if not exists public.conversations (
  id uuid not null default gen_random_uuid(),
  owner uuid not null default auth.uid(),
  happened_on date not null default current_date,
  event_id uuid,
  log_event_id uuid,
  body text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint conversations_pkey primary key (id),
  constraint conversations_event_id_fkey foreign key (event_id) references public.events(id) on delete set null,
  constraint conversations_log_event_id_fkey foreign key (log_event_id) references public.my_log_events(id) on delete set null,
  constraint conversations_owner_fkey foreign key (owner) references public.profiles(id) on delete cascade,
  constraint conversations_body_check check (length(body) >= 1 and length(body) <= 20000)
);
create index if not exists conversations_event_id_fkey_idx on public.conversations (event_id);
create index if not exists conversations_log_event_id_fkey_idx on public.conversations (log_event_id);
create index if not exists conversations_owner_happened_on_idx on public.conversations (owner, happened_on desc);

create table if not exists public.conversation_links (
  conversation_id uuid not null,
  owner uuid not null default auth.uid(),
  kind text not null,
  target uuid not null,
  constraint conversation_links_pkey primary key (conversation_id, kind, target),
  constraint conversation_links_conversation_id_fkey foreign key (conversation_id) references public.conversations(id) on delete cascade,
  constraint conversation_links_owner_fkey foreign key (owner) references public.profiles(id) on delete cascade,
  constraint conversation_links_kind_check check (kind = any (array['member'::text, 'offline'::text, 'business'::text, 'event'::text, 'log'::text]))
);
create index if not exists conversation_links_owner_kind_target_idx on public.conversation_links (owner, kind, target);

-- ---------- the join list: columns added after baseline_signups ----------
alter table public.signups add column if not exists approved boolean not null default false;
alter table public.signups add column if not exists work_email text;
alter table public.signups add column if not exists company text;
alter table public.signups add column if not exists heard_about text;
alter table public.signups add column if not exists welcome_sent_at timestamptz;
alter table public.signups drop constraint if exists signups_company_len;
alter table public.signups add constraint signups_company_len check (company is null or length(company) <= 200);
alter table public.signups drop constraint if exists signups_heard_len;
alter table public.signups add constraint signups_heard_len check (heard_about is null or length(heard_about) <= 300);
alter table public.signups drop constraint if exists signups_work_email_len;
alter table public.signups add constraint signups_work_email_len check (work_email is null or length(work_email) <= 200);

-- ---------- how long joining takes (for the owner, read in the SQL editor) ----------
create or replace view private.onboarding_times as
 select p.handle,
    s.created_at as joined_list,
    u.created_at as first_sign_in,
    p.onboard_started_at as card_form_opened,
    p.created_at as card_saved,
    round(extract(epoch from p.created_at - p.onboard_started_at) / 60.0, 1) as minutes_filling_in_card,
    round(extract(epoch from p.created_at - u.created_at) / 3600.0, 1) as hours_from_first_sign_in_to_card,
    round(extract(epoch from u.created_at - s.created_at) / 86400.0, 1) as days_from_joining_list_to_first_sign_in
   from public.profiles p
     join auth.users u on u.id = p.id
     left join public.signups s on lower(s.email) = lower(u.email::text)
  order by p.created_at desc;

-- ---------- functions ----------
CREATE OR REPLACE FUNCTION private.is_business_admin(b uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.business_members where business_id = b and profile_id = auth.uid() and role = 'admin');
$function$
;

CREATE OR REPLACE FUNCTION private.are_connected(a uuid, b uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.connections c where c.status = 'accepted'
    and ((c.requester = a and c.addressee = b) or (c.requester = b and c.addressee = a)));
$function$
;

CREATE OR REPLACE FUNCTION private.can_manage_event(e uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.events ev where ev.id = e and (
      ev.host_id = auth.uid()
      or (ev.business_id is not null and private.is_business_admin(ev.business_id))
      or exists (select 1 from public.event_organizers o where o.event_id = e and o.profile_id = auth.uid())));
$function$
;

CREATE OR REPLACE FUNCTION private.can_write_media(p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f text[] := storage.foldername(p_name); v_id uuid;
begin
  if coalesce(array_length(f, 1), 0) < 2 then return false; end if;
  begin v_id := f[2]::uuid; exception when others then return false; end;
  return case f[1]
    when 'u' then v_id = auth.uid()
    when 'b' then private.is_business_admin(v_id)
    when 'e' then private.can_manage_event(v_id)
    when 's' then exists (select 1 from event_series es where es.id = v_id and (es.host_id = auth.uid() or private.is_business_admin(es.business_id)))
    else false end;
end $function$
;

CREATE OR REPLACE FUNCTION private.conversation_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.log_event_id is not null and not exists (select 1 from my_log_events where id = new.log_event_id and owner = new.owner) then
    raise exception 'not your log entry';
  end if;
  new.updated_at := now();
  return new;
end $function$
;

-- private.dispatch_workflow: as project_url_setting.sql makes it, which is the version production has.
create or replace function private.dispatch_workflow(workflow text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare tok text;
begin
  if workflow not in ('live-check.yml', 'usage-check.yml') then raise exception 'unknown workflow %', workflow; end if;
  if not private.is_production() then return null; end if;
  select decrypted_secret into tok from vault.decrypted_secrets where name = 'github_dispatch_token';
  if tok is null then return null; end if;
  return net.http_post(
    url := 'https://api.github.com/repos/familiar-strangers-app/website/actions/workflows/' || workflow || '/dispatches',
    headers := jsonb_build_object('Authorization', 'Bearer ' || tok, 'Accept', 'application/vnd.github+json',
                                  'X-GitHub-Api-Version', '2022-11-28', 'User-Agent', 'familiar-strangers-supabase', 'Content-Type', 'application/json'),
    body := '{"ref":"main"}'::jsonb);
end $$;

CREATE OR REPLACE FUNCTION private.dispatch_live_check()
 RETURNS bigint
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$ select private.dispatch_workflow('live-check.yml') $function$
;

-- private.fill_series and private.series_changed: as event_look_public_page.sql makes them (production's version).
create or replace function private.fill_series(p uuid)
 returns void language plpgsql security definer set search_path to 'public'
as $function$
declare s public.event_series; d date; today date; st timestamptz;
begin
  select * into s from event_series where id = p;
  if not found then return; end if;
  today := (now() at time zone s.timezone)::date;
  d := s.starts_on;
  if d < today then d := d + (ceil((today - d)::numeric / (7 * s.every_weeks)) * 7 * s.every_weeks)::int; end if;
  while d <= today + 56 and (s.ends_on is null or d <= s.ends_on) loop
    st := (d + s.start_time) at time zone s.timezone;
    insert into events (host_id, business_id, series_id, occurs_on, title, description, venue, address, city, links, visibility, capacity, timezone, starts_at, ends_at, cover_path, poster_path, partners, venue_business_id, lat, lng, look, poster_line)
    values (s.host_id, s.business_id, s.id, d, s.title, s.description, s.venue, s.address, s.city, s.links, s.visibility, s.capacity, s.timezone,
            st, st + make_interval(mins => s.duration_minutes), s.cover_path, s.poster_path, s.partners, s.venue_business_id, s.lat, s.lng, s.look, s.poster_line)
    on conflict (series_id, occurs_on) where series_id is not null do nothing;
    d := d + 7 * s.every_weeks;
  end loop;
end $function$;

create or replace function private.series_changed()
 returns trigger language plpgsql security definer set search_path to 'public'
as $function$
begin
  if tg_op = 'UPDATE' then
    delete from events e where e.series_id = new.id and not e.detached and e.starts_at > now()
      and not exists (select 1 from rsvps r where r.event_id = e.id);
    update events e set title = new.title, description = new.description, venue = new.venue, address = new.address,
      city = new.city, links = new.links, visibility = new.visibility, capacity = new.capacity, timezone = new.timezone,
      cover_path = new.cover_path, poster_path = new.poster_path, partners = new.partners, venue_business_id = new.venue_business_id, lat = new.lat, lng = new.lng,
      look = new.look, poster_line = new.poster_line,
      starts_at = (e.occurs_on + new.start_time) at time zone new.timezone,
      ends_at = ((e.occurs_on + new.start_time) at time zone new.timezone) + make_interval(mins => new.duration_minutes)
    where e.series_id = new.id and not e.detached and e.starts_at > now();
    update events e set cancelled = true
    where e.series_id = new.id and new.ends_on is not null and e.occurs_on > new.ends_on and e.starts_at > now();
  end if;
  perform private.fill_series(new.id);
  return new;
end $function$;

CREATE OR REPLACE FUNCTION private.fill_all_series()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  for r in select id from event_series where ends_on is null or ends_on >= current_date - 1 loop
    perform private.fill_series(r.id);
  end loop;
end $function$
;

-- private.is_admin: as admin_lockdown_1.sql makes it (production's version).
create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.admins where user_id = (select auth.uid()))
     and coalesce((select auth.jwt()) ->> 'aal', '') = 'aal2'
     and exists (select 1 from jsonb_array_elements(coalesce((select auth.jwt()) -> 'amr', '[]'::jsonb)) a
                 where a ->> 'method' = 'totp'
                   and (a ->> 'timestamp')::bigint > extract(epoch from now())::bigint - 12 * 3600);
$$;

CREATE OR REPLACE FUNCTION private.is_approved_email()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.signups s
                 where lower(s.email) = lower(auth.jwt() ->> 'email') and s.approved);
$function$
;

CREATE OR REPLACE FUNCTION private.is_event_host(e uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select private.can_manage_event(e); $function$
;

CREATE OR REPLACE FUNCTION private.own_avatar()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.avatar_path is not null and split_part(new.avatar_path, '/', 2) <> new.id::text then raise exception 'not your photo'; end if;
  return new;
end $function$
;

CREATE OR REPLACE FUNCTION private.series_check()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform now() at time zone new.timezone; -- errors on a made-up time zone
  return new;
end $function$
;

-- public.admin_signups(): admin_lockdown_1.sql moves this one to private.admin_signups_inner and puts a wrapper here.
CREATE OR REPLACE FUNCTION public.admin_signups()
 RETURNS TABLE(id uuid, created_at timestamp with time zone, first_name text, last_name text, email text, work_email text, company text, city text, roles text, linkedin text, heard_about text, host_interest text, share_interest text, topics text[], approved boolean, has_card boolean, handle text, welcome_sent_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not private.is_admin() then raise exception 'not allowed'; end if;
  return query
  select s.id, s.created_at, s.first_name, s.last_name, s.email, s.work_email, s.company, s.city, s.roles,
         s.linkedin, coalesce(s.heard_about, s.invited_by), s.host_interest, s.share_interest, s.topics,
         s.approved, p.id is not null, p.handle, s.welcome_sent_at
  from public.signups s
  left join auth.users u on lower(u.email) = lower(s.email)
  left join public.profiles p on p.id = u.id
  order by s.created_at desc;
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_clear_photo(p_profile uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not private.is_admin() then raise exception 'not allowed'; end if;
  update profiles set avatar_path = null where id = p_profile;
end $function$
;

-- public.admin_set_approved: as admin_tables_7b.sql makes it (production's version).
create or replace function public.admin_set_approved(p_signup uuid, p_approved boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.admin_can('signups') then raise exception 'not allowed'; end if;
  update public.signups set approved = p_approved, declined_at = null,
    decided_by = case when p_approved then (select auth.uid()) end, decided_at = case when p_approved then now() end
  where id = p_signup;
end $$;

CREATE OR REPLACE FUNCTION public.am_i_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select private.is_admin(); $function$
;

CREATE OR REPLACE FUNCTION public.am_i_approved()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select private.is_approved_email(); $function$
;

CREATE OR REPLACE FUNCTION public.business_follower_cities(b uuid)
 RETURNS TABLE(city text, n integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not private.is_business_admin(b) then raise exception 'not allowed'; end if;
  return query select initcap(trim(p.city)), count(*)::int from business_follows f join profiles p on p.id = f.profile_id
    where f.business_id = b and nullif(trim(p.city), '') is not null group by 1 order by 2 desc limit 200;
end $function$
;

CREATE OR REPLACE FUNCTION public.business_follower_count(b uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select count(*)::int from public.business_follows where business_id = b; $function$
;

CREATE OR REPLACE FUNCTION public.business_network(b uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare res jsonb;
begin
  if not private.is_business_admin(b) then raise exception 'not allowed'; end if;
  with fam as (select id from businesses where id = b or parent_id = b),
  team as (select distinct bm.profile_id as id from business_members bm where bm.business_id in (select id from fam)),
  evs as (select e.id, e.title, e.starts_at::date as on_date from events e where e.business_id in (select id from fam) and not e.cancelled order by e.starts_at desc limit 40),
  came as (select r.event_id, r.profile_id from rsvps r join evs on evs.id = r.event_id
           where r.status = 'going' and (r.visibility = 'public' or r.checked_in_at is not null)),
  faced as (select c.face_owner as member, case when c.requester = c.face_owner then c.addressee else c.requester end as contact
            from connections c join work_emails w on w.id = c.face_id
            where c.status = 'accepted' and w.business_id in (select id from fam) and c.face_owner in (select id from team)),
  ids as (select id from team union select profile_id from came union select contact from faced)
  select jsonb_build_object(
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'handle', p.handle, 'first_name', p.first_name, 'last_name', p.last_name, 'avatar_path', p.avatar_path, 'team', p.id in (select id from team)))
      from profiles p where p.id in (select id from ids)), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'title', title, 'on', on_date)) from evs), '[]'),
    'came', coalesce((select jsonb_agg(jsonb_build_object('event', event_id, 'person', profile_id)) from came), '[]'),
    'faced', coalesce((select jsonb_agg(jsonb_build_object('member', member, 'contact', contact)) from faced), '[]'),
    'intros', coalesce((select jsonb_agg(jsonb_build_object('by', i.introducer, 'a', i.person_a, 'b', i.person_b))
      from introductions i where i.introducer in (select id from team)), '[]')) into res;
  return res;
end $function$
;

CREATE OR REPLACE FUNCTION public.businesses_after_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.business_members (business_id, profile_id, role) values (new.id, new.created_by, 'admin')
  on conflict do nothing;
  return new;
end; $function$
;

CREATE OR REPLACE FUNCTION public.businesses_before_write()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.parent_id is not null then
    if new.parent_id = new.id then raise exception 'a business cannot be its own office'; end if;
    if exists (select 1 from public.businesses where id = new.parent_id and parent_id is not null) then
      raise exception 'offices can only sit one level under a main page'; end if;
    if (tg_op = 'INSERT' or new.parent_id is distinct from old.parent_id) and not private.is_business_admin(new.parent_id) then
      raise exception 'only admins of the main page can add offices'; end if;
  end if;
  return new;
end; $function$
;

CREATE OR REPLACE FUNCTION public.can_i_manage_event(p_event uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select private.can_manage_event(p_event); $function$
;

CREATE OR REPLACE FUNCTION public.check_in(p_event uuid, p_profile uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not private.is_event_host(p_event) then raise exception 'not the host'; end if;
  update public.rsvps set checked_in_at = now() where event_id = p_event and profile_id = p_profile;
end; $function$
;

CREATE OR REPLACE FUNCTION public.connections_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.status = 'pending' and exists (select 1 from public.profiles where id = new.addressee and auto_accept) then
    new.status := 'accepted'; new.accepted_at := now();
  end if;
  return new;
end; $function$
;

CREATE OR REPLACE FUNCTION public.contact_emails()
 RETURNS TABLE(id uuid, email text, work_email text, channels jsonb, work_emails jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.id, u.email,
    (select w.email from work_emails w where w.profile_id = p.id order by w.position, w.created_at limit 1),
    coalesce(pp.channels, '{}'::jsonb),
    coalesce((select jsonb_agg(jsonb_build_object('id', w.id, 'email', w.email, 'title', w.title, 'business', b.name, 'handle', b.handle) order by w.position, w.created_at)
      from work_emails w left join businesses b on b.id = w.business_id where w.profile_id = p.id), '[]'::jsonb)
  from public.profiles p join auth.users u on u.id = p.id
  left join public.profile_private pp on pp.id = p.id
  where private.are_connected(auth.uid(), p.id);
$function$
;

-- Compares with a vault secret, read by name at run time.
CREATE OR REPLACE FUNCTION public.cron_secret_ok(p text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from vault.decrypted_secrets where name = 'cron_secret' and decrypted_secret = p);
$function$
;

CREATE OR REPLACE FUNCTION public.event_insights(p_event uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not private.can_manage_event(p_event) then raise exception 'not allowed'; end if;
  return jsonb_build_object(
    'rsvps', coalesce((select jsonb_agg(jsonb_build_object('at', r.created_at, 'status', r.status) order by r.created_at) from rsvps r where r.event_id = p_event), '[]'),
    'checked_in', (select count(*) from rsvps r where r.event_id = p_event and r.checked_in_at is not null),
    'cities', coalesce((select jsonb_agg(jsonb_build_object('city', c, 'n', n)) from (
      select initcap(trim(p.city)) c, count(*)::int n from rsvps r join profiles p on p.id = r.profile_id
      where r.event_id = p_event and r.status in ('going', 'maybe') and nullif(trim(p.city), '') is not null group by 1 order by 2 desc) x), '[]'));
end $function$
;

CREATE OR REPLACE FUNCTION public.events_together(p_other uuid)
 RETURNS TABLE(id uuid, title text, starts_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select e.id, e.title, e.starts_at from public.events e
  join public.rsvps a on a.event_id = e.id and a.profile_id = auth.uid() and a.status = 'going'
  join public.rsvps b on b.event_id = e.id and b.profile_id = p_other and b.status = 'going' and b.visibility = 'public'
  where private.are_connected(auth.uid(), p_other) and e.starts_at < now()
  order by e.starts_at desc;
$function$
;

CREATE OR REPLACE FUNCTION public.introduce(p_a uuid, p_b uuid, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); nid uuid;
begin
  if me is null then raise exception 'not signed in'; end if;
  if not (private.are_connected(me, p_a) and private.are_connected(me, p_b)) then raise exception 'you can only introduce your own contacts'; end if;
  insert into introductions (introducer, person_a, person_b, note) values (me, p_a, p_b, nullif(trim(p_note), ''))
  on conflict do nothing returning id into nid;
  return nid;
end $function$
;

CREATE OR REPLACE FUNCTION public.mark_reminder_sent(p_event uuid, p_profile uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into reminders_sent (event_id, profile_id) values (p_event, p_profile) on conflict do nothing;
$function$
;

CREATE OR REPLACE FUNCTION public.member_work(p_profile uuid)
 RETURNS TABLE(id uuid, business_id uuid, name text, handle text, logo_path text, title text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select w.id, b.id, b.name, b.handle, coalesce(b.logo_path, pb.logo_path), w.title
  from work_emails w
  left join businesses b on b.id = w.business_id
  left join businesses pb on pb.id = b.parent_id
  where w.profile_id = p_profile and auth.uid() is not null
  order by w.position, w.created_at;
$function$
;

CREATE OR REPLACE FUNCTION public.my_card_token()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select card_token from public.profiles where id = auth.uid();
$function$
;

CREATE OR REPLACE FUNCTION public.my_contact_dates()
 RETURNS TABLE(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, birth_day smallint, birth_month smallint, connected_on date, first_met_on date, first_met_where text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with mine as (
    select case when c.requester = auth.uid() then c.addressee else c.requester end as other, c.accepted_at, c.created_at
    from connections c where c.status = 'accepted' and auth.uid() in (c.requester, c.addressee)
  ), met as (
    select distinct on (m.member_id) m.member_id, coalesce(e.starts_at::date, g.happened_on) as on_date, coalesce(e.title, g.name) as place
    from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id
    where m.owner = auth.uid() and m.member_id is not null
    order by m.member_id, coalesce(e.starts_at::date, g.happened_on)
  )
  select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, pp.birth_day, pp.birth_month,
         coalesce(mine.accepted_at, mine.created_at)::date, met.on_date, met.place
  from mine join profiles p on p.id = mine.other
  left join profile_private pp on pp.id = p.id
  left join met on met.member_id = p.id;
$function$
;

-- account_settings.sql adds "and p.deleting_at is null" to this one in place, giving production's version.
CREATE OR REPLACE FUNCTION public.my_following()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid();
begin
  if uid is null then return '{}'::jsonb; end if;
  return jsonb_build_object(
    'businesses', coalesce((select jsonb_agg(to_jsonb(x) order by x.last_at desc) from (
      select b.id, b.name, b.handle, b.city, b.logo_path, f.event_invites, f.news, f.jobs, f.creative,
             le.at as last_at, le.what as last_what, le.label as last_label, le.ref as last_ref
      from business_follows f join businesses b on b.id = f.business_id
      cross join lateral (
        select * from (
          select e.starts_at as at, 'event' as what, e.title as label, e.id::text as ref
            from rsvps r join events e on e.id = r.event_id
            where r.profile_id = uid and r.status = 'going' and e.starts_at <= now()
              and (e.business_id = b.id or e.business_id in (select id from businesses where parent_id = b.id))
          union all
          select c.happened_on::timestamptz, 'conversation', left(c.body, 80), c.id::text
            from conversation_links l join conversations c on c.id = l.conversation_id
            where l.owner = uid and l.kind = 'business' and l.target = b.id
          union all
          select f.created_at, 'followed', null, null
        ) y order by at::date desc, (what = 'followed'), at desc limit 1) le
      where f.profile_id = uid) x), '[]'),
    'people', coalesce((select jsonb_agg(to_jsonb(x) order by x.last_at desc) from (
      select p.id, p.handle, p.avatar_path, p.first_name, p.last_name, p.company, p.roles, p.city,
             exists (select 1 from person_follows pf where pf.follower = p.id and pf.followed = uid) as follows_you,
             le.at as last_at, le.what as last_what, le.label as last_label, le.ref as last_ref
      from person_follows f join profiles p on p.id = f.followed
      cross join lateral (
        select * from (
          select coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at) as at, 'met' as what,
                 coalesce(e.title, g.name) as label, coalesce(e.id, g.id)::text as ref
            from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id
            where m.owner = uid and m.member_id = p.id
          union all
          select c.happened_on::timestamptz, 'conversation', left(c.body, 80), c.id::text
            from conversation_links l join conversations c on c.id = l.conversation_id
            where l.owner = uid and l.kind = 'member' and l.target = p.id
          union all
          select e.starts_at, 'event', e.title, e.id::text
            from events e
            join rsvps a on a.event_id = e.id and a.profile_id = uid and a.status = 'going'
            join rsvps o on o.event_id = e.id and o.profile_id = p.id and o.status = 'going' and o.visibility = 'public'
            where e.starts_at <= now()
          union all
          select f.created_at, 'followed', null, null
        ) y order by at::date desc, (what = 'followed'), at desc limit 1) le
      where f.follower = uid) x), '[]'));
end $function$
;

CREATE OR REPLACE FUNCTION public.my_network()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with me as (select auth.uid() as id),
  contacts as (
    select case when c.requester = me.id then c.addressee else c.requester end as id, c.face_id, c.face_owner
    from connections c, me where c.status = 'accepted' and me.id in (c.requester, c.addressee)
  ),
  people as (
    select p.id, p.handle, p.first_name, p.last_name, p.avatar_path from profiles p where p.id in (select id from contacts)
    union
    select p.id, p.handle, p.first_name, p.last_name, p.avatar_path from profiles p, me where p.id = me.id
    union
    select p.id, p.handle, p.first_name, p.last_name, p.avatar_path from introductions i join profiles p on p.id in (i.introducer, i.person_a, i.person_b), me
    where me.id in (i.introducer, i.person_a, i.person_b)
  ),
  met as (
    select m.member_id, coalesce(m.event_id, m.log_event_id) as ev, coalesce(e.title, g.name) as title, coalesce(e.starts_at::date, g.happened_on) as on_date, (m.event_id is null) as is_log
    from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id, me
    where m.owner = me.id and m.member_id is not null
  )
  select jsonb_build_object(
    'me', (select id from me),
    'people', coalesce((select jsonb_agg(to_jsonb(p)) from people p), '[]'),
    'contacts', coalesce((select jsonb_agg(id) from contacts), '[]'),
    'events', coalesce((select jsonb_agg(distinct jsonb_build_object('id', ev, 'title', title, 'on', on_date, 'log', is_log)) from met), '[]'),
    'met', coalesce((select jsonb_agg(jsonb_build_object('person', member_id, 'event', ev)) from met), '[]'),
    'intros', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'by', i.introducer, 'a', i.person_a, 'b', i.person_b, 'on', i.created_at::date, 'note', i.note))
      from introductions i, me where me.id in (i.introducer, i.person_a, i.person_b)), '[]'));
$function$
;

CREATE OR REPLACE FUNCTION public.my_signup()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object('first_name', s.first_name, 'last_name', s.last_name, 'city', s.city,
    'roles', s.roles, 'company', s.company, 'linkedin', s.linkedin, 'work_email', s.work_email,
    'host_interest', s.host_interest, 'share_interest', s.share_interest,
    'interests', coalesce((select jsonb_agg(k) from (select distinct case t
        when 'Local events' then 'local_events' when 'Local gatherings and events' then 'local_events'
        when 'Meeting people in other cities and territories' then 'other_cities'
        when 'Hosting or co-organising an event' then 'hosting' when 'Hosting or co-organising a gathering' then 'hosting'
        when 'Sync pitching and licensing' then 'sync' when 'Music supervision' then 'music_supervision'
        when 'Radio promotion and airplay' then 'radio' when 'Playlisting and DSP pitching' then 'playlisting'
        when 'Publicity and press' then 'publicity' when 'Artist management' then 'management'
        when 'Publishing, admin and royalties' then 'publishing' when 'A&R, for labels and publishers' then 'ar'
        when 'Touring, booking and live' then 'touring' when 'Composing for film, TV and games' then 'composing'
        when 'Co-writing and collaboration' then 'cowriting' when 'Habits, tools and systems that get results' then 'habits'
        when 'New tech and integrating AI' then 'ai' end as k
      from unnest(s.topics) t) x where k is not null), '[]'::jsonb))
  from public.signups s
  where lower(s.email) = lower(auth.jwt() ->> 'email')
  order by s.created_at desc limit 1;
$function$
;

CREATE OR REPLACE FUNCTION public.profiles_clean_onboard()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.onboard_started_at is not null and
     (new.onboard_started_at > now() or new.onboard_started_at < now() - interval '30 days') then
    new.onboard_started_at := null;
  end if;
  return new;
end; $function$
;

CREATE OR REPLACE FUNCTION public.reminders_due()
 RETURNS TABLE(event_id uuid, profile_id uuid, email text, first_name text, locale text, title text, starts_at timestamp with time zone, timezone text, venue text, address text, city text, series_id uuid, regular boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with due as (
    select e.* from events e
    where not e.cancelled and e.starts_at between now() + interval '20 hours' and now() + interval '26 hours'
  ), who as (
    select d.id as event_id, r.profile_id, false as regular from due d join rsvps r on r.event_id = d.id and r.status in ('going','maybe')
    union
    select d.id, sr.profile_id, true from due d join series_regulars sr on sr.series_id = d.series_id
      where not exists (select 1 from rsvps r where r.event_id = d.id and r.profile_id = sr.profile_id and r.status = 'not_going')
  )
  select distinct on (w.event_id, w.profile_id) w.event_id, w.profile_id, u.email::text, p.first_name, p.locale,
         d.title, d.starts_at, d.timezone, d.venue, d.address, d.city, d.series_id, w.regular
  from who w join due d on d.id = w.event_id
  join profiles p on p.id = w.profile_id
  join auth.users u on u.id = w.profile_id
  where not exists (select 1 from reminders_sent s where s.event_id = w.event_id and s.profile_id = w.profile_id)
  order by w.event_id, w.profile_id, w.regular;
$function$
;

CREATE OR REPLACE FUNCTION public.series_regular_count(p uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ select count(*)::int from series_regulars where series_id = p; $function$
;

CREATE OR REPLACE FUNCTION public.touch_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin new.updated_at = now(); return new; end; $function$
;

CREATE OR REPLACE FUNCTION public.usage_report()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  db bigint := pg_database_size(current_database());
  st bigint := coalesce((select sum((metadata->>'size')::bigint) from storage.objects), 0);
  mau bigint := (select count(*) from auth.users where last_sign_in_at > now() - interval '30 days');
  slow jsonb;
begin
  -- only the app's own queries (tables and functions in public), not the API's housekeeping
  begin
    select coalesce(jsonb_agg(x), '[]'::jsonb) into slow from (
      select round(mean_exec_time::numeric, 1) as avg_ms, calls,
             left(regexp_replace(query, '\s+', ' ', 'g'), 160) as query
      from extensions.pg_stat_statements
      where calls >= 5 and query ~* '("public"\.|\mpublic\.)' and query !~* 'pg_basetype|role_setting|pks_fks|usage_report'
      order by mean_exec_time desc limit 5) x;
  exception when others then slow := '[]'::jsonb;
  end;
  return jsonb_build_object(
    'database_bytes', db, 'database_limit_bytes', 8::bigint * 1024 ^ 3,
    'storage_bytes', st, 'storage_limit_bytes', 100::bigint * 1024 ^ 3,
    'photos', (select count(*) from storage.objects where bucket_id = 'media'),
    'members', (select count(*) from public.profiles),
    'monthly_active', mau, 'monthly_active_limit', 100000,
    'slowest_queries', slow);
end $function$
;

-- These next five are made here as their first file makes them, so their grants below are in place before it
-- replaces them: search_all and find_member (fulltext_search.sql), public_card, open_card and new_card_token
-- (card_codes_and_shares.sql).
create or replace function public.search_all(q text)
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  uid uuid := auth.uid();
  qn text := private.search_norm(coalesce(q, ''));
  words text[];
  lw text;     -- the longest word: used to find people whose public details hold every word
  w1 text;     -- results whose title starts with the first word come first
  res jsonb;
begin
  if uid is null or not exists (select 1 from profiles where id = uid) then return '[]'::jsonb; end if;
  words := array(
    select '%' || replace(replace(replace(w, '\', '\\'), '%', '\%'), '_', '\_') || '%'
    from regexp_split_to_table(trim(qn), '\s+') w where w <> '' limit 6);
  if coalesce(array_length(words, 1), 0) = 0 then return '[]'::jsonb; end if;
  lw := (select w from unnest(words) w order by length(w) desc limit 1);
  w1 := ltrim(words[1], '%');

  -- 1. Through the index, find everything that matches at least one word.
  -- 2. Sort those cheaply, then check every word against the full text one by one, stopping at 25.
  with
  wd as (select unnest(words) as w),
  hit as (
    select distinct x.kind, x.key from wd cross join lateral (
      select s.kind, s.key from private.search_text s
      where s.txt like wd.w and (s.owner = uid or s.kind in ('profile', 'business', 'event'))) x
  ),
  mine as (
    select addressee as id from connections where requester = uid and status = 'accepted'
    union select requester from connections where addressee = uid and status = 'accepted'
    union select member_id from met_at where owner = uid and member_id is not null
    union select target from conversation_links where owner = uid and kind = 'member'
    union select contact from contact_notes where owner = uid
  ),
  bizhit as (select key as id from hit where kind = 'business'),
  evhit as (select key as id from hit where kind = 'event' union select e.id from events e where e.business_id in (select id from bizhit)),
  loghit as (select key as id from hit where kind = 'log'),
  convhit as (select key as id from hit where kind = 'conversation'),
  offhit as (select key as id from hit where kind = 'offline'),
  minehit as (
    select key as id from hit where kind = 'profile' and key in (select id from mine)
    union select key from hit where kind = 'note'
    union select l.target from conversation_links l where l.owner = uid and l.kind = 'member' and l.conversation_id in (select id from convhit)
    union select m.member_id from met_at m where m.owner = uid and m.member_id is not null
      and (m.event_id in (select id from evhit) or m.log_event_id in (select id from loghit))
  ),
  pcand as (
    select s.key as id from private.search_text s where s.kind = 'profile' and s.txt like lw
    union select id from minehit
    union select w.profile_id from work_emails w where w.business_id in (select id from bizhit)
    union select bm.profile_id from business_members bm where bm.business_id in (select id from bizhit)
  ),
  ocand as (
    select id from offhit
    union select l.target from conversation_links l where l.owner = uid and l.kind = 'offline' and l.conversation_id in (select id from convhit)
    union select m.offline_id from met_at m where m.owner = uid and m.offline_id is not null
      and (m.event_id in (select id from evhit) or m.log_event_id in (select id from loghit))
  ),
  ccand as (
    select id from convhit
    union select c.id from conversations c where c.owner = uid and (c.event_id in (select id from evhit) or c.log_event_id in (select id from loghit))
    union select l.conversation_id from conversation_links l where l.owner = uid
      and ((l.kind = 'member' and l.target in (select id from minehit)) or (l.kind = 'offline' and l.target in (select id from offhit)))
  ),
  bcand as (
    select id from bizhit
    union select b.id from businesses b where b.parent_id in (select id from bizhit)
  ),
  -- people, sorted (offset 0 keeps the sort ahead of the word check)
  psorted as (
    select * from (
      select 'member' as kind, p.id, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title,
        (select max(c.happened_on) from conversation_links l join conversations c on c.id = l.conversation_id
          where l.owner = uid and l.kind = 'member' and l.target = p.id and c.owner = uid) as last_talk,
        exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected
      from pcand join profiles p on p.id = pcand.id
      where p.id <> uid and (p.searchable or p.id in (select id from mine))
      union all
      select 'offline', o.id, o.name,
        (select max(c.happened_on) from conversation_links l join conversations c on c.id = l.conversation_id
          where l.owner = uid and l.kind = 'offline' and l.target = o.id and c.owner = uid),
        false
      from ocand join offline_contacts o on o.id = ocand.id where o.owner = uid) s
    order by lower(title) like w1 desc, last_talk desc nulls last, connected desc, title
    offset 0
  ),
  pfound as (
    select * from psorted
    where (case when kind = 'member' then private.member_hay(uid, id) else private.offline_hay(uid, id) end) like all (words)
    limit 25
  ),
  csorted as (select c.id, c.happened_on from ccand join conversations c on c.id = ccand.id where c.owner = uid order by c.happened_on desc offset 0),
  cfound as (select * from csorted where private.conversation_hay(uid, id) like all (words) limit 25),
  esorted as (
    select * from (
      select 'event' as kind, e.id, e.title, e.starts_at as at
      from evhit join events e on e.id = evhit.id where not coalesce(e.cancelled, false)
      union all
      select 'log', g.id, g.name, g.happened_on::timestamptz
      from loghit join my_log_events g on g.id = loghit.id where g.owner = uid) s
    order by lower(title) like w1 desc, at desc offset 0
  ),
  efound as (
    select * from esorted x
    where (case when x.kind = 'event' then
             (select concat_ws(' ', s.txt, private.search_norm(b.name)) from events e join private.search_text s on s.kind = 'event' and s.key = e.id
                left join businesses b on b.id = e.business_id where e.id = x.id)
           else (select s.txt from private.search_text s where s.kind = 'log' and s.key = x.id and s.owner = uid) end) like all (words)
    limit 25
  ),
  bsorted as (select b.id, b.name from bcand join businesses b on b.id = bcand.id order by lower(b.name) like w1 desc, b.name offset 0),
  bfound as (
    select * from bsorted x
    where (select concat_ws(' ', s.txt, private.search_norm(pb.name)) from businesses b join private.search_text s on s.kind = 'business' and s.key = b.id
             left join businesses pb on pb.id = b.parent_id where b.id = x.id) like all (words)
    limit 25
  )
  select jsonb_build_object(
    'people', coalesce((select jsonb_agg(jsonb_build_object(
        'kind', f.kind, 'id', f.id, 'title', f.title, 'last_talk', f.last_talk, 'connected', f.connected,
        'handle', p.handle, 'avatar_path', p.avatar_path,
        'sub', case when f.kind = 'member' then concat_ws(' · ', case when p.aka is not null then 'aka ' || p.aka end, p.company, p.roles, p.city)
                    else concat_ws(' · ', o.company, o.roles) end,
        'met', (select coalesce(e.title, g.name) from met_at m left join events e on e.id = m.event_id left join my_log_events g on g.id = m.log_event_id and g.owner = uid
                where m.owner = uid and (m.member_id = f.id or m.offline_id = f.id)
                order by coalesce(e.starts_at, g.happened_on::timestamptz, m.created_at) desc limit 1))
        order by f.ord)
      from (select pfound.*, row_number() over () as ord from pfound) f
      left join profiles p on f.kind = 'member' and p.id = f.id
      left join offline_contacts o on f.kind = 'offline' and o.id = f.id), '[]'),
    'conversations', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'body', c.body, 'happened_on', c.happened_on,
        'links', (select jsonb_agg(jsonb_build_object('kind', l.kind, 'id', l.target)) from conversation_links l where l.conversation_id = c.id))
        order by c.happened_on desc)
      from cfound join conversations c on c.id = cfound.id), '[]'),
    'events', coalesce((select jsonb_agg(jsonb_build_object('kind', f.kind, 'id', f.id, 'title', f.title, 'at', f.at,
        'sub', case when f.kind = 'event' then (select concat_ws(' · ', b.name, e.venue, e.city) from events e left join businesses b on b.id = e.business_id where e.id = f.id)
                    else (select g.place from my_log_events g where g.id = f.id) end) order by f.ord)
      from (select efound.*, row_number() over () as ord from efound) f), '[]'),
    'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle, 'city', b.city, 'logo_path', b.logo_path) order by f.ord)
      from (select bfound.*, row_number() over () as ord from bfound) f join businesses b on b.id = f.id), '[]')
  ) into res;

  -- Nothing for people or businesses: offer close matches (typos), same privacy rules.
  if res->'people' = '[]'::jsonb and res->'businesses' = '[]'::jsonb and length(qn) >= 3 then
    res := res || jsonb_build_object('close', jsonb_build_object(
      'people', coalesce((select jsonb_agg(to_jsonb(x) - 'score') from (
        select 'member' as kind, p.id, p.handle, p.avatar_path,
          trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as title,
          concat_ws(' · ', case when p.aka is not null then 'aka ' || p.aka end, p.company, p.roles, p.city) as sub,
          exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id))) as connected,
          extensions.word_similarity(qn, s.txt) as score
        from private.search_text s join profiles p on p.id = s.key
        where s.kind = 'profile' and qn operator(extensions.<%) s.txt
          and p.id <> uid
          and (p.searchable
            or exists (select 1 from connections c where c.status = 'accepted' and ((c.requester = uid and c.addressee = p.id) or (c.addressee = uid and c.requester = p.id)))
            or exists (select 1 from met_at m where m.owner = uid and m.member_id = p.id)
            or exists (select 1 from conversation_links l where l.owner = uid and l.kind = 'member' and l.target = p.id)
            or exists (select 1 from contact_notes n where n.owner = uid and n.contact = p.id))
        order by score desc limit 5) x), '[]'),
      'businesses', coalesce((select jsonb_agg(to_jsonb(x) - 'score') from (
        select b.id, b.name, b.handle, b.city, b.logo_path, extensions.word_similarity(qn, s.txt) as score
        from private.search_text s join businesses b on b.id = s.key
        where s.kind = 'business' and qn operator(extensions.<%) s.txt
        order by score desc limit 5) x), '[]')));
  end if;
  return res;
end $function$;

create or replace function public.find_member(q text)
 returns table(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, company text, roles text, city text, matched text)
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare uid uuid := auth.uid(); s text := lower(trim(coalesce(q, ''))); pat text;
begin
  if uid is null or not exists (select 1 from profiles where profiles.id = uid) or length(s) < 2 then return; end if;
  if s ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return query
      select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'email'::text
      from profiles p join auth.users u on u.id = p.id
      where p.id <> uid and (lower(u.email) = s or exists (select 1 from work_emails w where w.profile_id = p.id and lower(w.email) = s))
      limit 5;
    return;
  end if;
  pat := '%' || replace(replace(replace(private.search_norm(s), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
    select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'handle'::text
    from profiles p where p.id <> uid and lower(p.handle) = ltrim(s, '@')
    union all
    select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, coalesce(b.name, p.company), coalesce(w.title, p.roles), p.city, 'business'::text
    from (select b.id, b.name from private.search_text st join businesses b on b.id = st.key
          where st.kind = 'business' and st.txt like pat and private.search_norm(b.name) like pat) b
    join (select w.profile_id, w.business_id, w.title from work_emails w
          union select bm.profile_id, bm.business_id, bm.title from business_members bm) w on w.business_id = b.id
    join profiles p on p.id = w.profile_id
    where p.id <> uid and lower(p.handle) <> ltrim(s, '@')
      and (p.searchable or private.are_connected(uid, p.id))
    limit 30;
end $function$;

create or replace function public.public_card(p_handle text, p_token uuid, p_face uuid default null)
returns jsonb language sql stable security definer set search_path = ''
as $$ select private.card_json(private.resolve_card(p_token, p_face)) $$;

create or replace function public.open_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare c public.cards; viewer uuid := auth.uid(); sh uuid; t text := case when p_tag ~ '^[a-z0-9]{8,16}$' then p_tag end;
begin
  c := private.resolve_card(p_token, p_face);
  if c.id is null then return null; end if;
  if viewer is distinct from c.profile_id and not exists (
      select 1 from public.card_opens o where o.card_id = c.id and o.viewer_id is not distinct from viewer
        and o.tag is not distinct from t and o.opened_at > now() - interval '30 seconds') then
    if t is not null then
      select s.id into sh from public.card_shares s join public.cards sc on sc.id = s.card_id where s.tag = t and sc.profile_id = c.profile_id;
    end if;
    if sh is null then   -- no tag, or one we don't know: the most recent share of this card, else of this member's cards
      select s.id into sh from public.card_shares s where s.card_id = c.id and s.created_at <= now() order by s.created_at desc limit 1;
      if sh is null then
        select s.id into sh from public.card_shares s join public.cards sc on sc.id = s.card_id
        where sc.profile_id = c.profile_id and s.created_at <= now() order by s.created_at desc limit 1;
      end if;
    end if;
    insert into public.card_opens (card_id, tag, share_id, viewer_id) values (c.id, t, sh, viewer);
  end if;
  return private.card_json(c);
end $$;

create or replace function public.new_card_token()
returns uuid language plpgsql security definer set search_path = 'public'
as $$
declare t uuid;
begin
  update public.cards set code = gen_random_uuid(), legacy_ok = false, code_changed_at = now() where profile_id = auth.uid();
  update public.profiles set card_token = gen_random_uuid() where id = auth.uid() returning card_token into t;
  return t;
end $$;

-- Who can run each function. Trigger functions and private helpers not listed keep the default.
revoke all on function private.are_connected(uuid, uuid), private.can_manage_event(uuid), private.is_approved_email(),
  private.is_business_admin(uuid), private.is_event_host(uuid), private.is_admin(), private.dispatch_workflow(text),
  private.dispatch_live_check(), public.admin_signups(), public.admin_clear_photo(uuid), public.admin_set_approved(uuid, boolean),
  public.am_i_admin(), public.am_i_approved(), public.business_follower_cities(uuid), public.business_follower_count(uuid),
  public.business_network(uuid), public.businesses_after_insert(), public.businesses_before_write(), public.can_i_manage_event(uuid),
  public.check_in(uuid, uuid), public.connections_before_insert(), public.contact_emails(), public.cron_secret_ok(text),
  public.event_insights(uuid), public.events_together(uuid), public.introduce(uuid, uuid, text), public.mark_reminder_sent(uuid, uuid),
  public.member_work(uuid), public.my_card_token(), public.my_contact_dates(), public.my_following(), public.my_network(),
  public.my_signup(), public.profiles_clean_onboard(), public.reminders_due(), public.series_regular_count(uuid),
  public.touch_updated_at(), public.usage_report(), public.search_all(text), public.find_member(text),
  public.public_card(text, uuid, uuid), public.open_card(text, uuid, uuid, text), public.new_card_token()
  from public, anon, authenticated, service_role;
grant execute on function private.are_connected(uuid, uuid), private.can_manage_event(uuid), private.is_approved_email(),
  private.is_business_admin(uuid), private.is_event_host(uuid), private.is_admin(), public.admin_clear_photo(uuid),
  public.admin_set_approved(uuid, boolean), public.am_i_admin(), public.am_i_approved(), public.business_follower_cities(uuid),
  public.business_follower_count(uuid), public.business_network(uuid), public.can_i_manage_event(uuid), public.check_in(uuid, uuid),
  public.contact_emails(), public.event_insights(uuid), public.events_together(uuid), public.introduce(uuid, uuid, text),
  public.member_work(uuid), public.my_card_token(), public.my_contact_dates(), public.my_following(), public.my_network(),
  public.my_signup(), public.series_regular_count(uuid), public.search_all(text), public.find_member(text),
  public.new_card_token()
  to authenticated;
grant execute on function public.cron_secret_ok(text), public.mark_reminder_sent(uuid, uuid), public.reminders_due(),
  public.usage_report() to service_role;
grant execute on function public.public_card(text, uuid, uuid), public.open_card(text, uuid, uuid, text) to public, anon, authenticated;
revoke all on function private.can_write_media(text) from public, anon, authenticated, service_role;
grant execute on function private.can_write_media(text) to public, authenticated;

-- ---------- triggers ----------
drop trigger if exists businesses_check_parent on public.businesses;
create trigger businesses_check_parent before insert or update on public.businesses
  for each row execute function public.businesses_before_write();
drop trigger if exists businesses_first_admin on public.businesses;
create trigger businesses_first_admin after insert on public.businesses
  for each row execute function public.businesses_after_insert();
drop trigger if exists connections_auto_accept on public.connections;
create trigger connections_auto_accept before insert on public.connections
  for each row execute function public.connections_before_insert();
drop trigger if exists contact_notes_touch on public.contact_notes;
create trigger contact_notes_touch before update on public.contact_notes
  for each row execute function public.touch_updated_at();
drop trigger if exists conversation_check on public.conversations;
create trigger conversation_check before insert or update on public.conversations
  for each row execute function private.conversation_check();
drop trigger if exists series_changed on public.event_series;
create trigger series_changed after insert or update on public.event_series
  for each row execute function private.series_changed();
drop trigger if exists series_check on public.event_series;
create trigger series_check before insert or update on public.event_series
  for each row execute function private.series_check();
drop trigger if exists profile_private_touch on public.profile_private;
create trigger profile_private_touch before update on public.profile_private
  for each row execute function public.touch_updated_at();
drop trigger if exists own_avatar on public.profiles;
create trigger own_avatar before insert or update of avatar_path on public.profiles
  for each row execute function private.own_avatar();
drop trigger if exists profiles_clean_onboard on public.profiles;
create trigger profiles_clean_onboard before insert on public.profiles
  for each row execute function public.profiles_clean_onboard();
drop trigger if exists profiles_touch on public.profiles;
create trigger profiles_touch before update on public.profiles
  for each row execute function public.touch_updated_at();

-- ---------- row-level security ----------
alter table public.profiles enable row level security;
alter table public.profile_private enable row level security;
alter table public.businesses enable row level security;
alter table public.business_members enable row level security;
alter table public.business_follows enable row level security;
alter table public.work_emails enable row level security;
alter table public.event_series enable row level security;
alter table public.events enable row level security;
alter table public.event_organizers enable row level security;
alter table public.rsvps enable row level security;
alter table public.series_regulars enable row level security;
alter table public.reminders_sent enable row level security;
alter table public.connections enable row level security;
alter table public.contact_notes enable row level security;
alter table public.introductions enable row level security;
alter table public.person_follows enable row level security;
alter table public.my_log_events enable row level security;
alter table public.offline_contacts enable row level security;
alter table public.met_at enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_links enable row level security;

drop policy if exists "own follows" on public.business_follows;
create policy "own follows" on public.business_follows for all to authenticated
  using (profile_id = (select auth.uid())) with check (profile_id = (select auth.uid()));

drop policy if exists "admins add team" on public.business_members;
create policy "admins add team" on public.business_members for insert to authenticated
  with check (private.is_business_admin(business_id));
drop policy if exists "admins change team" on public.business_members;
create policy "admins change team" on public.business_members for update to authenticated
  using (private.is_business_admin(business_id)) with check (private.is_business_admin(business_id));
drop policy if exists "admins remove team or leave" on public.business_members;
create policy "admins remove team or leave" on public.business_members for delete to authenticated
  using (private.is_business_admin(business_id) or profile_id = (select auth.uid()));
drop policy if exists "members read teams" on public.business_members;
create policy "members read teams" on public.business_members for select to authenticated using (true);

drop policy if exists "admins delete business" on public.businesses;
create policy "admins delete business" on public.businesses for delete to authenticated
  using (private.is_business_admin(id));
drop policy if exists "admins edit business" on public.businesses;
create policy "admins edit business" on public.businesses for update to authenticated
  using (private.is_business_admin(id)) with check (private.is_business_admin(id));
drop policy if exists "members create businesses" on public.businesses;
create policy "members create businesses" on public.businesses for insert to authenticated
  with check (created_by = (select auth.uid()));
drop policy if exists "members read businesses" on public.businesses;
create policy "members read businesses" on public.businesses for select to authenticated using (true);

drop policy if exists "accept a request" on public.connections;
create policy "accept a request" on public.connections for update to authenticated
  using (addressee = (select auth.uid())) with check (addressee = (select auth.uid()) and status = 'accepted'::text);
drop policy if exists "remove a connection" on public.connections;
create policy "remove a connection" on public.connections for delete to authenticated
  using ((select auth.uid()) = requester or (select auth.uid()) = addressee);
drop policy if exists "see own connections" on public.connections;
create policy "see own connections" on public.connections for select to authenticated
  using ((select auth.uid()) = requester or (select auth.uid()) = addressee);
drop policy if exists "send a request" on public.connections;
create policy "send a request" on public.connections for insert to authenticated
  with check (requester = (select auth.uid()) and status = 'pending'::text and source = any (array['app'::text, 'event'::text]));

drop policy if exists "own notes" on public.contact_notes;
create policy "own notes" on public.contact_notes for all to authenticated
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));

drop policy if exists "own conversation links" on public.conversation_links;
create policy "own conversation links" on public.conversation_links for all to authenticated
  using (owner = (select auth.uid()))
  with check (owner = (select auth.uid()) and exists (select 1 from public.conversations c
    where c.id = conversation_links.conversation_id and c.owner = (select auth.uid())));

drop policy if exists "own conversations" on public.conversations;
create policy "own conversations" on public.conversations for all to authenticated
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));

drop policy if exists "members read organizers" on public.event_organizers;
create policy "members read organizers" on public.event_organizers for select to authenticated using (true);
drop policy if exists "organizers add organizers" on public.event_organizers;
create policy "organizers add organizers" on public.event_organizers for insert to authenticated
  with check (private.can_manage_event(event_id));
drop policy if exists "organizers remove organizers" on public.event_organizers;
create policy "organizers remove organizers" on public.event_organizers for delete to authenticated
  using (private.can_manage_event(event_id));

drop policy if exists "business admins edit series" on public.event_series;
create policy "business admins edit series" on public.event_series for update to authenticated
  using (private.is_business_admin(business_id) or host_id = (select auth.uid()))
  with check (private.is_business_admin(business_id) or host_id = (select auth.uid()));
drop policy if exists "business admins end series" on public.event_series;
create policy "business admins end series" on public.event_series for delete to authenticated
  using (private.is_business_admin(business_id) or host_id = (select auth.uid()));
drop policy if exists "business admins start series" on public.event_series;
create policy "business admins start series" on public.event_series for insert to authenticated
  with check (host_id = (select auth.uid()) and private.is_business_admin(business_id));
drop policy if exists "members read series" on public.event_series;
create policy "members read series" on public.event_series for select to authenticated using (true);

drop policy if exists "anyone reads public events" on public.events;
create policy "anyone reads public events" on public.events for select to anon using (visibility = 'public'::text);
drop policy if exists "business admins post events" on public.events;
create policy "business admins post events" on public.events for insert to authenticated
  with check (host_id = (select auth.uid()) and business_id is not null and private.is_business_admin(business_id));
drop policy if exists "members read events" on public.events;
create policy "members read events" on public.events for select to authenticated using (true);
drop policy if exists "organizers delete event" on public.events;
create policy "organizers delete event" on public.events for delete to authenticated using (private.can_manage_event(id));
drop policy if exists "organizers edit event" on public.events;
create policy "organizers edit event" on public.events for update to authenticated
  using (private.can_manage_event(id)) with check (private.can_manage_event(id));

drop policy if exists "remove your own introductions" on public.introductions;
create policy "remove your own introductions" on public.introductions for delete to authenticated
  using (introducer = (select auth.uid()));
drop policy if exists "see introductions you're part of" on public.introductions;
create policy "see introductions you're part of" on public.introductions for select to authenticated
  using ((select auth.uid()) = introducer or (select auth.uid()) = person_a or (select auth.uid()) = person_b);

drop policy if exists "own met-at" on public.met_at;
create policy "own met-at" on public.met_at for all to authenticated
  using (owner = (select auth.uid()))
  with check (owner = (select auth.uid())
    and (offline_id is null or exists (select 1 from public.offline_contacts c where c.id = met_at.offline_id and c.owner = (select auth.uid())))
    and (log_event_id is null or exists (select 1 from public.my_log_events l where l.id = met_at.log_event_id and l.owner = (select auth.uid()))));

drop policy if exists "own log" on public.my_log_events;
create policy "own log" on public.my_log_events for all to authenticated
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));

drop policy if exists "own offline contacts" on public.offline_contacts;
create policy "own offline contacts" on public.offline_contacts for all to authenticated
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));

drop policy if exists "follow someone" on public.person_follows;
create policy "follow someone" on public.person_follows for insert to authenticated
  with check (follower = (select auth.uid()));
drop policy if exists "see own follows" on public.person_follows;
create policy "see own follows" on public.person_follows for select to authenticated
  using (follower = (select auth.uid()) or followed = (select auth.uid()));
drop policy if exists "unfollow" on public.person_follows;
create policy "unfollow" on public.person_follows for delete to authenticated using (follower = (select auth.uid()));

drop policy if exists "contacts read private details" on public.profile_private;
create policy "contacts read private details" on public.profile_private for select to authenticated
  using (private.are_connected((select auth.uid()), id));
drop policy if exists "own private details" on public.profile_private;
create policy "own private details" on public.profile_private for all to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- profiles' read rule, "members read profiles", is made by account_settings.sql.
drop policy if exists "approved create own profile" on public.profiles;
create policy "approved create own profile" on public.profiles for insert to authenticated
  with check (id = (select auth.uid()) and private.is_approved_email());
drop policy if exists "delete own profile" on public.profiles;
create policy "delete own profile" on public.profiles for delete to authenticated using (id = (select auth.uid()));
drop policy if exists "update own profile" on public.profiles;
create policy "update own profile" on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

drop policy if exists "cancel own rsvp" on public.rsvps;
create policy "cancel own rsvp" on public.rsvps for delete to authenticated using (profile_id = (select auth.uid()));
drop policy if exists "change own rsvp" on public.rsvps;
create policy "change own rsvp" on public.rsvps for update to authenticated
  using (profile_id = (select auth.uid())) with check (profile_id = (select auth.uid()));
drop policy if exists "rsvp yourself" on public.rsvps;
create policy "rsvp yourself" on public.rsvps for insert to authenticated
  with check (profile_id = (select auth.uid()) and checked_in_at is null);
drop policy if exists "see own and public rsvps" on public.rsvps;
create policy "see own and public rsvps" on public.rsvps for select to authenticated
  using (profile_id = (select auth.uid()) or visibility = 'public'::text or private.is_event_host(event_id));

drop policy if exists "become a regular" on public.series_regulars;
create policy "become a regular" on public.series_regulars for insert to authenticated
  with check (profile_id = (select auth.uid()));
drop policy if exists "see own regular status" on public.series_regulars;
create policy "see own regular status" on public.series_regulars for select to authenticated
  using (profile_id = (select auth.uid()));
drop policy if exists "stop being a regular" on public.series_regulars;
create policy "stop being a regular" on public.series_regulars for delete to authenticated
  using (profile_id = (select auth.uid()));

drop policy if exists "own work emails" on public.work_emails;
create policy "own work emails" on public.work_emails for all to authenticated
  using (profile_id = (select auth.uid())) with check (profile_id = (select auth.uid()));

-- ---------- grants on these tables (later files add their own columns' grants) ----------
grant select, insert, update, delete on public.business_members, public.contact_notes, public.met_at,
  public.my_log_events, public.offline_contacts, public.profile_private to authenticated;
grant select, insert, delete on public.connections, public.event_organizers, public.events to authenticated;
grant select, delete on public.business_follows, public.businesses, public.conversation_links, public.conversations,
  public.event_series, public.introductions, public.person_follows, public.rsvps, public.series_regulars,
  public.work_emails to authenticated;
grant delete on public.profiles to authenticated;

grant select (about, aka, auto_accept, avatar_path, card_photo, city, company, created_at, first_name, handle,
  host_interest, id, interests, last_name, linkedin, locale, roles, searchable, share_interest, updated_at)
  on public.profiles to authenticated;
grant insert (about, aka, auto_accept, avatar_path, card_photo, city, company, first_name, handle, host_interest, id,
  interests, last_name, linkedin, locale, onboard_started_at, roles, searchable, share_interest)
  on public.profiles to authenticated;
grant update (about, aka, auto_accept, avatar_path, card_photo, city, company, first_name, handle, host_interest,
  interests, last_name, linkedin, locale, roles, searchable, share_interest)
  on public.profiles to authenticated;
grant update (accepted_at, status) on public.connections to authenticated;
grant insert (conversation_id, kind, owner, target) on public.conversation_links to authenticated;
grant insert (body, event_id, happened_on, log_event_id, owner) on public.conversations to authenticated;
grant update (body, event_id, happened_on, log_event_id, updated_at) on public.conversations to authenticated;
grant insert (address, business_id, capacity, city, cover_path, description, duration_minutes, ends_on, every_weeks,
  host_id, lat, links, lng, partners, poster_path, start_time, starts_on, timezone, title, venue, venue_business_id,
  visibility) on public.event_series to authenticated;
grant update (address, capacity, city, cover_path, description, duration_minutes, ends_on, every_weeks, lat, links, lng,
  partners, poster_path, start_time, starts_on, timezone, title, venue, venue_business_id, visibility)
  on public.event_series to authenticated;
grant update (address, cancelled, capacity, city, cover_path, description, detached, ends_at, lat, links, lng, partners,
  poster_path, rsvp_open, starts_at, timezone, title, translations, venue, venue_business_id, visibility)
  on public.events to authenticated;
-- Strangers read public events without the street address or map point (public_event() gives those out).
grant select (business_id, cancelled, capacity, city, cover_path, created_at, description, detached, ends_at, host_id, id,
  links, occurs_on, partners, poster_path, rsvp_open, series_id, starts_at, timezone, title, translations, venue,
  venue_business_id, visibility) on public.events to anon;
grant insert (followed, follower) on public.person_follows to authenticated;
grant insert (event_id, profile_id, status, visibility) on public.rsvps to authenticated;
grant update (status, visibility) on public.rsvps to authenticated;
grant insert (profile_id, series_id) on public.series_regulars to authenticated;
grant insert (business_id, email, position, profile_id, title) on public.work_emails to authenticated;
grant update (business_id, email, position, title) on public.work_emails to authenticated;

-- The join list: the website adds rows with these columns and reads nothing. Nobody else gets anything.
revoke all on public.signups from anon, authenticated;
revoke select, insert, update, delete on public.signups from service_role;
grant insert (city, company, consent, consent_text, email, first_landing, first_name, first_source, handle, heard_about,
  host_interest, invite_code, invited_by, language, last_name, linkedin, referrer, roles, share_interest, topics, utm,
  work_email) on public.signups to anon;

-- ---------- pictures ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('media', 'media', true, 4194304, array['image/webp', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;

drop policy if exists "members remove their pictures" on storage.objects;
create policy "members remove their pictures" on storage.objects for delete to authenticated
  using (bucket_id = 'media'::text and (private.can_write_media(name) or private.is_admin()));
drop policy if exists "members replace their pictures" on storage.objects;
create policy "members replace their pictures" on storage.objects for update to authenticated
  using (bucket_id = 'media'::text and private.can_write_media(name))
  with check (bucket_id = 'media'::text and private.can_write_media(name));
drop policy if exists "members upload their pictures" on storage.objects;
create policy "members upload their pictures" on storage.objects for insert to authenticated
  with check (bucket_id = 'media'::text and private.can_write_media(name));

-- ---------- scheduled jobs ----------
-- The two that start GitHub workflows do nothing outside production (dispatch_workflow checks is_production()).
select cron.schedule('fill-series', '17 3 * * *', 'select private.fill_all_series()');
select cron.schedule('live-link-check', '7,37 * * * *', 'select private.dispatch_live_check()');
select cron.schedule('weekly-usage-check', '27 20 * * 0', 'select private.dispatch_workflow(''usage-check.yml'')');

reset check_function_bodies;
