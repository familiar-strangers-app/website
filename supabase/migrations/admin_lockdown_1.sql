-- Step 7b, PR 1: the locked admin area and the back office account.
-- 1. Admin needs two-factor: private.is_admin() (used by every admin function and the media storage rule)
--    is true only for someone on the admin list whose session passed an authenticator code (aal2)
--    within the last 12 hours. Without the code you simply aren't admin; the app asks for it.
-- 2. admin_status(): tells you about yourself only, so the app knows to ask for the code.
-- 3. An audit log of admin reads of member-level detail and of exports (private.admin_audit).
--    The read functions are read-only (stable) and can't write, so each moves into private unchanged
--    and a same-named public wrapper writes the audit row and returns its result.
-- 4. The back office account: profiles.backoffice. Shown to members as "Familiar Strangers"; no card,
--    no faces, not searchable, nobody can connect, follow, group, invite or team up with it.
-- 5. private.make_backoffice_admin(new, old): puts the admin account on the list (with its hidden
--    profile) and takes the old one off. Run by hand with user ids, never an email address.

-- 1. Two-factor for admin ------------------------------------------------------------------------
create or replace function private.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.admins where user_id = (select auth.uid()))
     and coalesce((select auth.jwt()) ->> 'aal', '') = 'aal2'
     and exists (select 1 from jsonb_array_elements(coalesce((select auth.jwt()) -> 'amr', '[]'::jsonb)) a
                 where a ->> 'method' = 'totp'
                   and (a ->> 'timestamp')::bigint > extract(epoch from now())::bigint - 12 * 3600);
$$;

-- 1b. Admin types (Tim, 7 Dec): super admin (the office account) and staff admin (day-to-day, on their own member account).
--     A type is a name plus a list of what it can do, so more types (support, customer success, ...) are rows, not code.
--     Every admin function still needs is_admin() (list + code); super-only actions also ask admin_can('<what>').
create table if not exists private.admin_kinds (
  kind text primary key check (kind ~ '^[a-z_]{2,30}$'),
  label text not null
);
alter table private.admin_kinds enable row level security;
insert into private.admin_kinds (kind, label) values ('super', 'Super admin'), ('staff', 'Staff admin') on conflict do nothing;
create table if not exists private.admin_kind_can (
  kind text not null references private.admin_kinds (kind) on delete cascade,
  can text not null,              -- '*' means everything
  primary key (kind, can)
);
alter table private.admin_kind_can enable row level security;
insert into private.admin_kind_can (kind, can)
select * from (values ('super', '*'),
  ('staff', 'signups'), ('staff', 'wire'), ('staff', 'claims'), ('staff', 'boards'), ('staff', 'roles'), ('staff', 'feedback'),
  ('staff', 'adoption'), ('staff', 'stats'), ('staff', 'block'), ('staff', 'photos'), ('staff', 'export_one')) v (kind, can)
where not exists (select 1 from private.admin_kind_can);   -- filled once; a second run leaves later changes alone
-- Super only, by leaving them off staff: admins, staff_level, export_all, settings, unblock, accounts, claims_failed, money, audit.
-- (the setting notes whether the column is new, so a second run doesn't promote anyone)
select set_config('fs.admins_kind_new', (to_regclass('private.admins') is not null and not exists (select 1 from pg_attribute
  where attrelid = 'private.admins'::regclass and attname = 'kind' and not attisdropped))::text, true);
alter table private.admins add column if not exists kind text not null default 'staff' references private.admin_kinds (kind);
create index if not exists admins_kind on private.admins (kind);
update private.admins set kind = 'super'   -- whoever is admin today keeps everything until the office account takes over
where current_setting('fs.admins_kind_new') = 'true';

create or replace function private.admin_can(p_what text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_admin() and exists (
    select 1 from private.admins a join private.admin_kind_can c on c.kind = a.kind
    where a.user_id = (select auth.uid()) and c.can in (p_what, '*'));
$$;
create or replace function private.is_super_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_admin() and exists (select 1 from private.admins where user_id = (select auth.uid()) and kind = 'super');
$$;
revoke all on function private.admin_can(text), private.is_super_admin() from public, anon, authenticated;

-- 2. What the app needs to know about you ---------------------------------------------------------
alter table public.profiles add column if not exists backoffice boolean not null default false;

create or replace function public.admin_status() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'listed', exists (select 1 from private.admins where user_id = (select auth.uid())),
    'unlocked', private.is_admin(),
    'staff', private.is_staff(),
    'kind', (select kind from private.admins where user_id = (select auth.uid())),
    'backoffice', coalesce((select p.backoffice from public.profiles p where p.id = (select auth.uid())), false));
$$;
revoke all on function public.admin_status() from public, anon;
grant execute on function public.admin_status() to authenticated;

-- 3. The audit log --------------------------------------------------------------------------------
create table if not exists private.admin_audit (
  id bigint generated always as identity primary key,
  actor uuid not null,            -- no foreign key: the record outlives the account
  action text not null,
  args jsonb not null default '{}'::jsonb,
  at timestamptz not null default now()
);
alter table private.admin_audit enable row level security;
create index if not exists admin_audit_at on private.admin_audit (at desc);
create index if not exists admin_audit_actor on private.admin_audit (actor, at desc);

create or replace function private.admin_audit_add(p_action text, p_args jsonb) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if private.is_admin() then
    insert into private.admin_audit (actor, action, args) values ((select auth.uid()), p_action, coalesce(p_args, '{}'::jsonb));
  end if;
end $$;
revoke all on function private.admin_audit_add(text, jsonb) from public, anon, authenticated;

-- Reading the log (admin with the code only). Newest first, 100 at a time.
create or replace function public.admin_audit(p_before timestamptz default null, p_limit int default 100) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.admin_can('audit') then raise exception 'not allowed'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', a.at, 'action', a.action, 'args', a.args,
           'actor', jsonb_build_object('id', a.actor, 'first_name', p.first_name, 'last_name', p.last_name)) order by a.at desc)
    from (select * from private.admin_audit where p_before is null or at < p_before
          order by at desc limit least(greatest(coalesce(p_limit, 100), 1), 500)) a
    left join public.profiles p on p.id = a.actor), '[]'::jsonb);
end $$;
revoke all on function public.admin_audit(timestamptz, int) from public, anon;
grant execute on function public.admin_audit(timestamptz, int) to authenticated;

-- The wrappers. Each original moves to private as <name>_inner, unchanged, and is closed to members.
do $rename$ begin   -- skipped for any function already moved, so a second run changes nothing
  if to_regprocedure('private.admin_signups_inner()') is null then
    alter function public.admin_signups() rename to admin_signups_inner;
    alter function public.admin_signups_inner() set schema private;
  end if;
  if to_regprocedure('private.admin_feedback_inner(text, text, uuid)') is null then
    alter function public.admin_feedback(text, text, uuid) rename to admin_feedback_inner;
    alter function public.admin_feedback_inner(text, text, uuid) set schema private;
  end if;
  if to_regprocedure('private.admin_wire_item_inner(uuid)') is null then
    alter function public.admin_wire_item(uuid) rename to admin_wire_item_inner;
    alter function public.admin_wire_item_inner(uuid) set schema private;
  end if;
  if to_regprocedure('private.admin_wire_pen_inner(text, timestamptz)') is null then
    alter function public.admin_wire_pen(text, timestamptz) rename to admin_wire_pen_inner;
    alter function public.admin_wire_pen_inner(text, timestamptz) set schema private;
  end if;
  if to_regprocedure('private.admin_wire_raw_path_inner(uuid)') is null then
    alter function public.admin_wire_raw_path(uuid) rename to admin_wire_raw_path_inner;
    alter function public.admin_wire_raw_path_inner(uuid) set schema private;
  end if;
  if to_regprocedure('private.admin_wire_claims_inner(text, timestamptz)') is null then
    alter function public.admin_wire_claims(text, timestamptz) rename to admin_wire_claims_inner;
    alter function public.admin_wire_claims_inner(text, timestamptz) set schema private;
  end if;
  if to_regprocedure('private.admin_taste_makers_inner(int, text, text, text, int, int)') is null then
    alter function public.admin_taste_makers(int, text, text, text, int, int) rename to admin_taste_makers_inner;
    alter function public.admin_taste_makers_inner(int, text, text, text, int, int) set schema private;
  end if;
  if to_regprocedure('private.admin_member_roles_inner(text)') is null then
    alter function public.admin_member_roles(text) rename to admin_member_roles_inner;
    alter function public.admin_member_roles_inner(text) set schema private;
  end if;
  if to_regprocedure('private.admin_email_blocks_inner()') is null then
    alter function public.admin_email_blocks() rename to admin_email_blocks_inner;
    alter function public.admin_email_blocks_inner() set schema private;
  end if;
  if to_regprocedure('private.wire_promo_people_inner(uuid, text, int, int)') is null then
    alter function public.wire_promo_people(uuid, text, int, int) rename to wire_promo_people_inner;
    alter function public.wire_promo_people_inner(uuid, text, int, int) set schema private;
  end if;
  if to_regprocedure('private.wire_stats_export_inner(uuid, text, timestamptz, timestamptz, uuid)') is null then
    alter function public.wire_stats_export(uuid, text, timestamptz, timestamptz, uuid) rename to wire_stats_export_inner;
    alter function public.wire_stats_export_inner(uuid, text, timestamptz, timestamptz, uuid) set schema private;
  end if;
end $rename$;
revoke all on function private.admin_signups_inner(), private.admin_feedback_inner(text, text, uuid),
  private.admin_wire_item_inner(uuid), private.admin_wire_pen_inner(text, timestamptz), private.admin_wire_raw_path_inner(uuid),
  private.admin_wire_claims_inner(text, timestamptz), private.admin_taste_makers_inner(int, text, text, text, int, int),
  private.admin_member_roles_inner(text), private.admin_email_blocks_inner(), private.wire_promo_people_inner(uuid, text, int, int),
  private.wire_stats_export_inner(uuid, text, timestamptz, timestamptz, uuid) from public, anon, authenticated;

create or replace function public.admin_signups()
returns table(id uuid, created_at timestamptz, first_name text, last_name text, email text, work_email text, company text,
  city text, roles text, linkedin text, heard_about text, host_interest text, share_interest text, topics text[],
  approved boolean, has_card boolean, handle text, welcome_sent_at timestamptz)
language plpgsql volatile security definer set search_path = '' as $$
begin
  return query select * from private.admin_signups_inner();
  perform private.admin_audit_add('admin_signups', '{}'::jsonb);
end $$;

create or replace function public.admin_feedback(p_status text default 'open', p_source text default null, p_tag uuid default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.admin_feedback_inner(p_status, p_source, p_tag);
  perform private.admin_audit_add('admin_feedback', jsonb_build_object('status', p_status, 'source', p_source, 'tag', p_tag));
  return r;
end $$;

create or replace function public.admin_wire_item(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.admin_wire_item_inner(p_id);
  perform private.admin_audit_add('admin_wire_item', jsonb_build_object('id', p_id));
  return r;
end $$;

create or replace function public.admin_wire_pen(p_tab text, p_before timestamptz default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.admin_wire_pen_inner(p_tab, p_before);
  perform private.admin_audit_add('admin_wire_pen', jsonb_build_object('tab', p_tab));
  return r;
end $$;

create or replace function public.admin_wire_raw_path(p_id uuid) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare r text;
begin
  r := private.admin_wire_raw_path_inner(p_id);
  perform private.admin_audit_add('admin_wire_raw_path', jsonb_build_object('id', p_id));
  return r;
end $$;

create or replace function public.admin_wire_claims(p_status text default 'needs_admin', p_before timestamptz default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.admin_wire_claims_inner(p_status, p_before);
  perform private.admin_audit_add('admin_wire_claims', jsonb_build_object('status', p_status));
  return r;
end $$;

create or replace function public.admin_taste_makers(p_days int default 90, p_filter text default 'untagged', p_sort text default 'reach',
  p_dir text default 'desc', p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.admin_taste_makers_inner(p_days, p_filter, p_sort, p_dir, p_limit, p_offset);
  perform private.admin_audit_add('admin_taste_makers', jsonb_build_object('days', p_days, 'filter', p_filter));
  return r;
end $$;

create or replace function public.admin_member_roles(q text default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.admin_member_roles_inner(q);
  perform private.admin_audit_add('admin_member_roles', '{}'::jsonb);   -- never the search words
  return r;
end $$;

create or replace function public.admin_email_blocks() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.admin_email_blocks_inner();
  perform private.admin_audit_add('admin_email_blocks', '{}'::jsonb);
  return r;
end $$;

-- These two are also for business admins; only a site admin's use is logged.
create or replace function public.wire_promo_people(p_promo uuid, p_kind text default 'into_it', p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.wire_promo_people_inner(p_promo, p_kind, p_limit, p_offset);
  perform private.admin_audit_add('wire_promo_people', jsonb_build_object('promo', p_promo, 'kind', p_kind));
  return r;
end $$;

create or replace function public.wire_stats_export(p_business uuid, p_kind text, p_from timestamptz default null, p_to timestamptz default null,
  p_promo uuid default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare r jsonb;
begin
  r := private.wire_stats_export_inner(p_business, p_kind, p_from, p_to, p_promo);
  perform private.admin_audit_add('wire_stats_export', jsonb_build_object('business', p_business, 'kind', p_kind, 'promo', p_promo));
  return r;
end $$;

revoke all on function public.admin_signups(), public.admin_feedback(text, text, uuid), public.admin_wire_item(uuid),
  public.admin_wire_pen(text, timestamptz), public.admin_wire_raw_path(uuid), public.admin_wire_claims(text, timestamptz),
  public.admin_taste_makers(int, text, text, text, int, int), public.admin_member_roles(text), public.admin_email_blocks(),
  public.wire_promo_people(uuid, text, int, int), public.wire_stats_export(uuid, text, timestamptz, timestamptz, uuid) from public, anon;
grant execute on function public.admin_signups(), public.admin_feedback(text, text, uuid), public.admin_wire_item(uuid),
  public.admin_wire_pen(text, timestamptz), public.admin_wire_raw_path(uuid), public.admin_wire_claims(text, timestamptz),
  public.admin_taste_makers(int, text, text, text, int, int), public.admin_member_roles(text), public.admin_email_blocks(),
  public.wire_promo_people(uuid, text, int, int), public.wire_stats_export(uuid, text, timestamptz, timestamptz, uuid) to authenticated;

-- 4. The back office account ----------------------------------------------------------------------
create or replace function private.is_backoffice(p uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select backoffice from public.profiles where id = p), false);
$$;
revoke all on function private.is_backoffice(uuid) from public, anon, authenticated;

-- Its profile is never searchable or passed on.
create or replace function private.backoffice_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.backoffice then new.searchable := false; new.pass_on := false; new.auto_accept := false; end if;
  return new;
end $$;
drop trigger if exists backoffice_profile on public.profiles;
create trigger backoffice_profile before insert or update on public.profiles
  for each row execute function private.backoffice_profile();

-- No card and no business faces: skipped quietly, so making its profile never fails.
create or replace function private.backoffice_skip() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_backoffice(new.profile_id) then return null; end if;
  return new;
end $$;
drop trigger if exists backoffice_skip on public.cards;
create trigger backoffice_skip before insert on public.cards for each row execute function private.backoffice_skip();
drop trigger if exists backoffice_skip on public.work_emails;
create trigger backoffice_skip before insert on public.work_emails for each row execute function private.backoffice_skip();

-- Nobody connects, follows, groups, invites, introduces or teams up with it (nor it with them).
create or replace function private.backoffice_refuse() returns trigger
language plpgsql security definer set search_path = '' as $$
declare a uuid; b uuid;
begin
  case tg_table_name
    when 'connections' then a := new.requester; b := new.addressee;
    when 'person_follows' then a := new.follower; b := new.followed;
    when 'introductions' then a := new.person_a; b := new.person_b;
    else a := new.profile_id;   -- business_members, group_members, board_members, event_invites
  end case;
  if private.is_backoffice(a) or private.is_backoffice(b) then
    raise exception 'not with the Familiar Strangers office account' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists backoffice_refuse on public.connections;
create trigger backoffice_refuse before insert on public.connections for each row execute function private.backoffice_refuse();
drop trigger if exists backoffice_refuse on public.person_follows;
create trigger backoffice_refuse before insert on public.person_follows for each row execute function private.backoffice_refuse();
drop trigger if exists backoffice_refuse on public.introductions;
create trigger backoffice_refuse before insert on public.introductions for each row execute function private.backoffice_refuse();
drop trigger if exists backoffice_refuse on public.business_members;
create trigger backoffice_refuse before insert on public.business_members for each row execute function private.backoffice_refuse();
drop trigger if exists backoffice_refuse on public.group_members;
create trigger backoffice_refuse before insert on public.group_members for each row execute function private.backoffice_refuse();
drop trigger if exists backoffice_refuse on public.board_members;
create trigger backoffice_refuse before insert on public.board_members for each row execute function private.backoffice_refuse();
drop trigger if exists backoffice_refuse on public.event_invites;
create trigger backoffice_refuse before insert on public.event_invites for each row execute function private.backoffice_refuse();
revoke all on function private.backoffice_profile(), private.backoffice_skip(), private.backoffice_refuse() from public, anon, authenticated;

-- Looking someone up by handle or email never finds it.
create or replace function public.find_member(q text)
 returns table(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, company text, roles text, city text, matched text)
 language plpgsql stable security definer set search_path to 'public' as $function$
declare uid uuid := auth.uid(); s text := lower(trim(coalesce(q, ''))); pat text;
begin
  if uid is null or not exists (select 1 from profiles where profiles.id = uid) or length(s) < 2 then return; end if;
  if s ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return query
      select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'email'::text
      from profiles p join auth.users u on u.id = p.id
      where p.id <> uid and p.deleting_at is null and not p.backoffice
        and (lower(u.email) = s or exists (select 1 from work_emails w where w.profile_id = p.id and lower(w.email) = s))
      limit 5;
    return;
  end if;
  pat := '%' || replace(replace(replace(private.search_norm(s), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
    select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'handle'::text
    from profiles p where p.id <> uid and p.deleting_at is null and not p.backoffice and lower(p.handle) = ltrim(s, '@')
    union all
    select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, coalesce(b.name, p.company), coalesce(w.title, p.roles), p.city, 'business'::text
    from (select b.id, b.name from private.search_text st join businesses b on b.id = st.key
          where st.kind = 'business' and st.txt like pat and private.search_norm(b.name) like pat) b
    join (select w.profile_id, w.business_id, w.title from work_emails w
          union select bm.profile_id, bm.business_id, bm.title from business_members bm) w on w.business_id = b.id
    join profiles p on p.id = w.profile_id
    where p.id <> uid and p.deleting_at is null and not p.backoffice and lower(p.handle) <> ltrim(s, '@')
      and (p.searchable or private.are_connected(uid, p.id))
    limit 30;
end $function$;

-- 5. The swap, run by hand: select private.make_backoffice_admin('<admin account id>', '<old admin id>');
create or replace function private.make_backoffice_admin(p_new uuid, p_old uuid default null) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not exists (select 1 from auth.users where id = p_new) then raise exception 'no such user'; end if;
  if exists (select 1 from public.profiles where id = p_new and not backoffice) then
    raise exception 'that account already has a member profile';
  end if;
  insert into public.profiles (id, handle, first_name, last_name, backoffice, searchable, locale)
  values (p_new, 'fs_office_' || substr(replace(p_new::text, '-', ''), 1, 8), 'Familiar', 'Strangers', true, false, 'en')
  on conflict (id) do nothing;
  insert into private.admins (user_id, kind) values (p_new, 'super') on conflict (user_id) do update set kind = 'super';
  if p_old is not null and p_old <> p_new then delete from private.admins where user_id = p_old; end if;
end $$;
revoke all on function private.make_backoffice_admin(uuid, uuid) from public, anon, authenticated;

-- 6. Super admin only, gated in front of the existing functions (moved to private unchanged, as above).
do $rename$ begin   -- skipped for any function already moved, so a second run changes nothing
  if to_regprocedure('private.admin_wire_set_auto_publish_inner(boolean)') is null then
    alter function public.admin_wire_set_auto_publish(boolean) rename to admin_wire_set_auto_publish_inner;
    alter function public.admin_wire_set_auto_publish_inner(boolean) set schema private;
  end if;
  if to_regprocedure('private.admin_email_block_clear_inner(text)') is null then
    alter function public.admin_email_block_clear(text) rename to admin_email_block_clear_inner;
    alter function public.admin_email_block_clear_inner(text) set schema private;
  end if;
  if to_regprocedure('private.admin_set_role_inner(uuid, text, boolean)') is null then
    alter function public.admin_set_role(uuid, text, boolean) rename to admin_set_role_inner;
    alter function public.admin_set_role_inner(uuid, text, boolean) set schema private;
  end if;
  if to_regprocedure('private.admin_wire_claim_decide_inner(uuid, boolean, text)') is null then
    alter function public.admin_wire_claim_decide(uuid, boolean, text) rename to admin_wire_claim_decide_inner;
    alter function public.admin_wire_claim_decide_inner(uuid, boolean, text) set schema private;
  end if;
end $rename$;
revoke all on function private.admin_wire_set_auto_publish_inner(boolean), private.admin_email_block_clear_inner(text),
  private.admin_set_role_inner(uuid, text, boolean), private.admin_wire_claim_decide_inner(uuid, boolean, text) from public, anon, authenticated;

create or replace function public.admin_wire_set_auto_publish(p_on boolean) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.admin_can('settings') then raise exception 'super admin only'; end if;
  perform private.admin_wire_set_auto_publish_inner(p_on);
end $$;

-- Unblocking reverses someone's stop or a spam complaint.
create or replace function public.admin_email_block_clear(p_key text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.admin_can('unblock') then raise exception 'super admin only'; end if;
  perform private.admin_email_block_clear_inner(p_key);
end $$;

-- Staff admins give out moderator, taste maker and the like; only a super admin gives or takes the staff level.
create or replace function public.admin_set_role(p_profile uuid, p_role text, p_on boolean) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.admin_can('roles') then raise exception 'admins only'; end if;
  if p_role = 'staff' and not private.admin_can('staff_level') then raise exception 'super admin only'; end if;
  perform private.admin_set_role_inner(p_profile, p_role, p_on);
end $$;

-- Any admin can turn a claim down. Approving one whose checks failed (inbox not proven, or the domain
-- doesn't match the business) is super admin only.
create or replace function public.admin_wire_claim_decide(p_claim uuid, p_yes boolean, p_note text default null) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare c public.wire_claims; dom text;
begin
  if not private.admin_can('claims') then raise exception 'admins only'; end if;
  if p_yes and not private.admin_can('claims_failed') then
    select * into c from public.wire_claims where id = p_claim;
    select domain into dom from public.wire_senders where id = c.sender_id;
    if c.inbox_proven_at is null or not private.wire_domain_matches(dom, c.business_id) then
      raise exception 'super admin only: this claim failed the checks';
    end if;
  end if;
  return private.admin_wire_claim_decide_inner(p_claim, p_yes, p_note);
end $$;

revoke all on function public.admin_wire_set_auto_publish(boolean), public.admin_email_block_clear(text),
  public.admin_set_role(uuid, text, boolean), public.admin_wire_claim_decide(uuid, boolean, text) from public, anon;
grant execute on function public.admin_wire_set_auto_publish(boolean), public.admin_email_block_clear(text),
  public.admin_set_role(uuid, text, boolean), public.admin_wire_claim_decide(uuid, boolean, text) to authenticated;
