-- Groups, part three: email consent and "who you hear from" (roadmap step 2, 5 Dec 2026)
-- Tim's decisions (5 Dec): no invite email goes out until consent and a way to stop are in; stopping is a change in
-- who you hear from, not an unsubscribe list; hosts see invite opens per person.
-- Nothing here sends email. The sending job comes after the design chat's footer and "Choose who you hear from" row,
-- and after Tim turns on Resend open tracking and the webhook.
--
-- 1. email_consents: append-only record of yes and no, per kind (all, invites, news), with when, where from and the
--    words shown. The newest row for a kind wins. Sign-ups write one automatically; the one existing sign-up is copied in.
-- 2. hear_from: mutes and snoozes for a sender (a business or a person) and a kind. For a business you follow, stopping
--    its invites flips the follow's existing "Event invites" switch instead, so it stays one list.
--    profile_private.emails_snoozed_until: a snooze for everything.
-- 3. email_links: one random link per person, sender and kind, used for the one-click stop in every email footer and
--    the List-Unsubscribe header. Works without signing in.
-- 4. email_blocks: addresses that bounced or complained. Nothing more goes to them until Tim clears it.
--    A complaint also mutes the sender it came from.
-- 5. Per-invite tracking: delivered, opened (with count), clicked (our own link), bounced, opened in the app.
--    Hosts see it per person (event_invite_people) and in totals (event_invite_stats).
-- 6. private.can_email(): the one check every email job must pass.

-- ---------- 1. consent ----------
create table if not exists public.email_consents (
  id bigint generated always as identity primary key,
  profile_id uuid references public.profiles(id) on delete cascade,
  email text not null check (length(email) <= 320),
  scope text not null check (scope in ('all', 'invites', 'news')),
  granted boolean not null,
  source text not null check (source in ('signup', 'settings', 'email_link', 'website', 'admin')),
  wording text check (length(wording) <= 2000),
  created_at timestamptz not null default now()
);
create index if not exists email_consents_profile_idx on public.email_consents(profile_id, scope, created_at desc);
create index if not exists email_consents_email_idx on public.email_consents(lower(email), scope, created_at desc);
alter table public.email_consents enable row level security;
drop policy if exists email_consents_read on public.email_consents;
create policy email_consents_read on public.email_consents for select to authenticated
  using (profile_id = (select auth.uid()));
grant select (id, scope, granted, source, wording, created_at) on public.email_consents to authenticated;

create or replace function private.email_consents_append_only() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' and new.profile_id is not null and old.profile_id is null
     and (new.email, new.scope, new.granted, new.source, new.wording, new.created_at)
         is not distinct from (old.email, old.scope, old.granted, old.source, old.wording, old.created_at) then
    return new;   -- the only change allowed: linking a sign-up's rows to the profile it became
  end if;
  raise exception 'email_consents is append-only';
end $$;
drop trigger if exists email_consents_append_only on public.email_consents;
create trigger email_consents_append_only before update or delete on public.email_consents
  for each row execute function private.email_consents_append_only();

-- A sign-up with the consent box ticked agrees to invites and news, in the words it was shown.
create or replace function private.signups_consent() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.consent then
    insert into public.email_consents (email, scope, granted, source, wording, created_at)
    select lower(new.email), s, true, 'signup', new.consent_text, new.created_at from unnest(array['invites', 'news']) s;
  end if;
  return new;
end $$;
drop trigger if exists signups_consent on public.signups;
create trigger signups_consent after insert on public.signups for each row execute function private.signups_consent();

-- When a profile is made, its sign-up's consent rows are linked to it.
create or replace function private.profiles_link_consent() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  update public.email_consents c set profile_id = new.id
  from auth.users u where u.id = new.id and c.profile_id is null and lower(c.email) = lower(u.email);
  return new;
end $$;
drop trigger if exists profiles_link_consent on public.profiles;
create trigger profiles_link_consent after insert on public.profiles for each row execute function private.profiles_link_consent();

-- Copy in what existing sign-ups already agreed to.
insert into public.email_consents (profile_id, email, scope, granted, source, wording, created_at)
select (select u.id from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = lower(si.email) limit 1),
       lower(si.email), s, true, 'signup', si.consent_text, si.created_at
from public.signups si cross join unnest(array['invites', 'news']) s
where si.consent
  and not exists (select 1 from public.email_consents c where lower(c.email) = lower(si.email) and c.source = 'signup' and c.scope = s);

-- ---------- 2. who you hear from ----------
create table if not exists public.hear_from (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  sender_kind text not null check (sender_kind in ('business', 'person')),
  sender_id uuid not null,
  kind text not null check (kind in ('all', 'invites', 'news')),
  state text not null check (state in ('muted', 'snoozed')),
  until timestamptz,
  source text not null check (source in ('settings', 'email_link', 'complaint', 'admin')),
  updated_at timestamptz not null default now(),
  primary key (profile_id, sender_kind, sender_id, kind),
  check ((state = 'snoozed') = (until is not null))
);
create index if not exists hear_from_sender_idx on public.hear_from(sender_kind, sender_id);
alter table public.hear_from enable row level security;
drop policy if exists hear_from_read on public.hear_from;
create policy hear_from_read on public.hear_from for select to authenticated using (profile_id = (select auth.uid()));
grant select (sender_kind, sender_id, kind, state, until, source, updated_at) on public.hear_from to authenticated;

alter table public.profile_private add column if not exists emails_snoozed_until timestamptz;
grant select (emails_snoozed_until), insert (emails_snoozed_until), update (emails_snoozed_until) on public.profile_private to authenticated;

-- ---------- 3. one-click links ----------
create table if not exists public.email_links (
  token uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  sender_kind text not null check (sender_kind in ('business', 'person')),
  sender_id uuid not null,
  kind text not null check (kind in ('invites', 'news')),
  created_at timestamptz not null default now(),
  used_at timestamptz,
  unique (profile_id, sender_kind, sender_id, kind)
);
alter table public.email_links enable row level security;   -- no grants: read only through functions

-- ---------- 4. bounces and complaints ----------
create table if not exists public.email_blocks (
  email text primary key check (email = lower(email)),
  reason text not null check (reason in ('bounced', 'complained')),
  detail jsonb,
  created_at timestamptz not null default now(),
  cleared_at timestamptz,
  cleared_by uuid references public.profiles(id) on delete set null
);
create index if not exists email_blocks_cleared_by_idx on public.email_blocks(cleared_by);
alter table public.email_blocks enable row level security;   -- no grants: Tim reads through admin functions

-- ---------- 5. per-invite tracking ----------
alter table public.event_invites
  add column if not exists resend_id text unique,
  add column if not exists link_token uuid not null default gen_random_uuid(),
  add column if not exists delivered_at timestamptz,
  add column if not exists opened_at timestamptz,
  add column if not exists open_count int not null default 0,
  add column if not exists clicked_at timestamptz,
  add column if not exists bounced_at timestamptz,
  add column if not exists app_opened_at timestamptz;
create unique index if not exists event_invites_link_token_idx on public.event_invites(link_token);

-- ---------- 6. the one check ----------
-- Who sends an invite: a business event's business, otherwise the person who sent it.
create or replace function private.newest_consent(p_profile uuid, p_scope text) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select c.granted from public.email_consents c
  where c.scope = p_scope
    and (c.profile_id = p_profile
         or (c.profile_id is null and lower(c.email) = (select lower(u.email) from auth.users u where u.id = p_profile)))
  order by c.created_at desc, c.id desc limit 1;
$$;

create or replace function private.can_email(p_profile uuid, p_kind text, p_sender_kind text, p_sender_id uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select coalesce(private.newest_consent(p_profile, 'all'), true)
     and coalesce(private.newest_consent(p_profile, p_kind), false)
     and not exists (select 1 from public.profile_private pp where pp.id = p_profile and pp.emails_snoozed_until > now())
     and not exists (select 1 from public.email_blocks b join auth.users u on lower(u.email) = b.email
                     where u.id = p_profile and b.cleared_at is null)
     and not exists (select 1 from public.hear_from h
                     where h.profile_id = p_profile and h.sender_kind = p_sender_kind and h.sender_id = p_sender_id
                       and h.kind in ('all', p_kind) and (h.state = 'muted' or h.until > now()))
     and not (p_kind = 'invites' and p_sender_kind = 'business' and exists (
               select 1 from public.business_follows f
               where f.profile_id = p_profile and f.business_id = p_sender_id and not f.event_invites))
     and exists (select 1 from public.profiles p where p.id = p_profile and p.deleting_at is null);
$$;

create or replace function private.email_link(p_profile uuid, p_sender_kind text, p_sender_id uuid, p_kind text) returns uuid
language plpgsql security definer set search_path to 'public' as $$
declare tk uuid;
begin
  insert into public.email_links (profile_id, sender_kind, sender_id, kind) values (p_profile, p_sender_kind, p_sender_id, p_kind)
  on conflict (profile_id, sender_kind, sender_id, kind) do nothing;
  select token into tk from public.email_links
  where profile_id = p_profile and sender_kind = p_sender_kind and sender_id = p_sender_id and kind = p_kind;
  return tk;
end $$;

-- ---------- functions for the stop link (no sign-in) ----------
-- "Stop invites from [sender]": for a business you follow it turns that follow's "Event invites" off;
-- otherwise it mutes the sender for that kind. Returns the sender's name for the page that confirms it.
create or replace function public.email_stop(p_token uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare l record; nm text;
begin
  select * into l from public.email_links where token = p_token;
  if l.token is null then return jsonb_build_object('ok', false); end if;
  if l.sender_kind = 'business' and l.kind = 'invites'
     and exists (select 1 from public.business_follows f where f.profile_id = l.profile_id and f.business_id = l.sender_id) then
    update public.business_follows set event_invites = false where profile_id = l.profile_id and business_id = l.sender_id;
  else
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    values (l.profile_id, l.sender_kind, l.sender_id, l.kind, 'muted', null, 'email_link')
    on conflict (profile_id, sender_kind, sender_id, kind)
    do update set state = 'muted', until = null, source = 'email_link', updated_at = now();
  end if;
  update public.email_links set used_at = now() where token = p_token;
  nm := case when l.sender_kind = 'business' then (select name from public.businesses where id = l.sender_id)
             else (select trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')) from public.profiles where id = l.sender_id) end;
  return jsonb_build_object('ok', true, 'sender', nm, 'kind', l.kind);
end $$;

-- Our own tracked link in the email: marks the click, returns the event to open.
create or replace function public.invite_clicked(p_token uuid) returns uuid
language sql security definer set search_path to 'public' as $$
  update public.event_invites set clicked_at = coalesce(clicked_at, now())
  where link_token = p_token returning event_id;
$$;

-- ---------- signed-in member: their own settings ----------
create or replace function public.my_email_prefs() returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when auth.uid() is null then null else jsonb_build_object(
    'all', coalesce(private.newest_consent(auth.uid(), 'all'), true),
    'invites', coalesce(private.newest_consent(auth.uid(), 'invites'), false),
    'news', coalesce(private.newest_consent(auth.uid(), 'news'), false),
    'snoozed_until', (select emails_snoozed_until from public.profile_private where id = auth.uid()),
    'follows', coalesce((select jsonb_agg(jsonb_build_object('business_id', b.id, 'name', b.name, 'handle', b.handle,
                  'event_invites', f.event_invites, 'news', f.news) order by lower(b.name))
                from public.business_follows f join public.businesses b on b.id = f.business_id
                where f.profile_id = auth.uid()), '[]'::jsonb),
    'muted', coalesce((select jsonb_agg(jsonb_build_object('sender_kind', h.sender_kind, 'sender_id', h.sender_id, 'kind', h.kind,
                  'state', h.state, 'until', h.until,
                  'name', case when h.sender_kind = 'business' then b.name
                               else trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) end)
                  order by h.updated_at desc)
                from public.hear_from h
                left join public.businesses b on h.sender_kind = 'business' and b.id = h.sender_id
                left join public.profiles p on h.sender_kind = 'person' and p.id = h.sender_id
                where h.profile_id = auth.uid()), '[]'::jsonb)) end;
$$;

-- A kind (all, invites, news) on or off. Every change is a new consent row.
create or replace function public.set_email_kind(p_scope text, p_on boolean) returns void
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  insert into public.email_consents (profile_id, email, scope, granted, source, wording)
  select uid, lower(u.email), p_scope, p_on, 'settings', null from auth.users u where u.id = uid;
end $$;

create or replace function public.set_email_snooze(p_until timestamptz) returns void
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  insert into public.profile_private (id, emails_snoozed_until) values (uid, p_until)
  on conflict (id) do update set emails_snoozed_until = excluded.emails_snoozed_until;
end $$;

-- Mute, snooze or hear again from one sender. p_state null means hear from them again.
create or replace function public.set_hear_from(p_sender_kind text, p_sender_id uuid, p_kind text, p_state text, p_until timestamptz default null)
returns void
language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid();
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_state is null then
    delete from public.hear_from where profile_id = uid and sender_kind = p_sender_kind and sender_id = p_sender_id and kind = p_kind;
  else
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    values (uid, p_sender_kind, p_sender_id, p_kind, p_state, case when p_state = 'snoozed' then p_until end, 'settings')
    on conflict (profile_id, sender_kind, sender_id, kind)
    do update set state = excluded.state, until = excluded.until, source = 'settings', updated_at = now();
  end if;
end $$;

-- The guest opened the invite in the app.
create or replace function public.invite_opened_in_app(p_event uuid) returns void
language sql security definer set search_path to 'public' as $$
  update public.event_invites set app_opened_at = coalesce(app_opened_at, now()), seen_at = coalesce(seen_at, now())
  where event_id = p_event and profile_id = auth.uid();
$$;

-- ---------- hosts ----------
-- Per person (Tim, 5 Dec). Email opens are rough: some mail apps open every email by themselves.
create or replace function public.event_invite_people(p_event uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.can_manage_event(p_event) then coalesce(jsonb_agg(jsonb_build_object(
      'profile_id', p.id, 'name', trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), 'handle', p.handle,
      'avatar_path', p.avatar_path, 'invited_at', i.created_at,
      'emailed_at', i.emailed_at, 'delivered_at', i.delivered_at, 'opened_at', i.opened_at, 'open_count', i.open_count,
      'clicked_at', i.clicked_at, 'bounced', i.bounced_at is not null, 'app_opened_at', i.app_opened_at,
      'rsvp', r.status) order by lower(p.first_name), lower(p.last_name)), '[]'::jsonb) end
  from public.event_invites i join public.profiles p on p.id = i.profile_id
  left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
  where i.event_id = p_event;
$$;

create or replace function public.event_invite_stats(p_event uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $$
  select case when private.can_manage_event(p_event) then jsonb_build_object(
    'invited', count(*),
    'emailed', count(i.emailed_at),
    'delivered', count(i.delivered_at),
    'opened', count(i.opened_at),
    'clicked', count(i.clicked_at),
    'opened_in_app', count(i.app_opened_at),
    'bounced', count(i.bounced_at),
    'going', count(*) filter (where r.status = 'going'),
    'maybe', count(*) filter (where r.status = 'maybe'),
    'not_going', count(*) filter (where r.status = 'not_going')) end
  from public.event_invites i
  left join public.rsvps r on r.event_id = i.event_id and r.profile_id = i.profile_id
  where i.event_id = p_event;
$$;

-- ---------- for the email job and the Resend webhook (service only) ----------
create or replace function public.record_email_event(p_resend_id text, p_type text, p_email text, p_detail jsonb default null)
returns void
language plpgsql security definer set search_path to 'public' as $$
declare inv record;
begin
  select * into inv from public.event_invites where resend_id = p_resend_id;
  if p_type = 'email.delivered' then
    update public.event_invites set delivered_at = coalesce(delivered_at, now()) where resend_id = p_resend_id;
  elsif p_type = 'email.opened' then
    update public.event_invites set opened_at = coalesce(opened_at, now()), open_count = open_count + 1 where resend_id = p_resend_id;
  elsif p_type = 'email.bounced' then
    update public.event_invites set bounced_at = coalesce(bounced_at, now()) where resend_id = p_resend_id;
    insert into public.email_blocks (email, reason, detail) values (lower(p_email), 'bounced', p_detail)
    on conflict (email) do update set reason = 'bounced', detail = excluded.detail, created_at = now(), cleared_at = null, cleared_by = null;
  elsif p_type = 'email.complained' then
    insert into public.email_blocks (email, reason, detail) values (lower(p_email), 'complained', p_detail)
    on conflict (email) do update set reason = 'complained', detail = excluded.detail, created_at = now(), cleared_at = null, cleared_by = null;
    if inv.event_id is not null then
      insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
      values (inv.profile_id, case when inv.business_id is not null then 'business' else 'person' end,
              coalesce(inv.business_id, inv.invited_by), 'invites', 'muted', null, 'complaint')
      on conflict (profile_id, sender_kind, sender_id, kind)
      do update set state = 'muted', until = null, source = 'complaint', updated_at = now();
    end if;
  end if;
end $$;

-- ---------- grants ----------
revoke all on function private.newest_consent(uuid, text), private.can_email(uuid, text, text, uuid),
  private.email_link(uuid, text, uuid, text), private.email_consents_append_only(), private.signups_consent(),
  private.profiles_link_consent() from public, anon, authenticated;
revoke all on function public.email_stop(uuid), public.invite_clicked(uuid), public.my_email_prefs(),
  public.set_email_kind(text, boolean), public.set_email_snooze(timestamptz),
  public.set_hear_from(text, uuid, text, text, timestamptz), public.invite_opened_in_app(uuid),
  public.event_invite_people(uuid), public.event_invite_stats(uuid),
  public.record_email_event(text, text, text, jsonb) from public, anon, authenticated;
-- the stop link and our tracked link work without signing in
grant execute on function public.email_stop(uuid), public.invite_clicked(uuid) to anon, authenticated;
grant execute on function public.my_email_prefs(), public.set_email_kind(text, boolean), public.set_email_snooze(timestamptz),
  public.set_hear_from(text, uuid, text, text, timestamptz), public.invite_opened_in_app(uuid),
  public.event_invite_people(uuid), public.event_invite_stats(uuid) to authenticated;
grant execute on function public.record_email_event(text, text, text, jsonb), private.can_email(uuid, text, text, uuid),
  private.email_link(uuid, text, uuid, text) to service_role;
