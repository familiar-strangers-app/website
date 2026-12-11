-- Baseline (recorded 6 Dec 2026 as version 20261201000000): the signups table as it was made by hand
-- from supabase/schema.sql on 1 Dec, before migrations were kept. Production already has it; this row in
-- the migration history lets a new branch (staging) replay from an empty database. Never applied as such.

-- Familiar Strangers: signups table
-- Run this once in Supabase: Dashboard > SQL Editor > New query > paste > Run.
-- The website can ADD signups but can never READ them. Only you, logged in
-- to Supabase, can see the list.

create table if not exists public.signups (
  id              uuid primary key default gen_random_uuid(),
  created_at      timestamptz not null default now(),

  -- who they are
  first_name      text not null check (length(first_name) between 1 and 80),
  last_name       text not null check (length(last_name) between 1 and 80),
  email           text not null check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  handle          text check (handle ~ '^[A-Za-z0-9_]{2,30}$'),
  city            text not null check (length(city) between 1 and 120),
  roles           text not null check (length(roles) between 1 and 1000),
  linkedin        text check (linkedin is null or length(linkedin) <= 300),

  -- how they want to take part
  host_interest   text check (host_interest in ('yes', 'no')),
  share_interest  text check (share_interest in ('yes', 'paid', 'busy')),
  topics          text[] not null default '{}',

  -- consent (required)
  consent         boolean not null check (consent = true),
  consent_text    text not null,

  -- attribution: who invited them and where they came from
  invited_by      text not null check (length(invited_by) between 1 and 200),
  invite_code     text check (invite_code is null or length(invite_code) <= 60),
  first_source    text check (first_source is null or length(first_source) <= 200),
  first_landing   text check (first_landing is null or length(first_landing) <= 500),
  referrer        text check (referrer is null or length(referrer) <= 500),
  utm             jsonb not null default '{}'::jsonb,
  language        text check (language is null or length(language) <= 20)
);

-- One signup per email, and handles are unique (case doesn't matter).
create unique index if not exists signups_email_unique  on public.signups (lower(email));
create unique index if not exists signups_handle_unique on public.signups (lower(handle)) where handle is not null;

-- Lock it down: the public website key can insert, nothing else.
alter table public.signups enable row level security;

drop policy if exists "website can add signups" on public.signups;
create policy "website can add signups"
  on public.signups
  for insert
  to anon
  with check (true);

-- No select, update or delete policies for anon: the public can't read,
-- change or remove anything.
revoke select, update, delete on public.signups from anon;
grant insert on public.signups to anon;
