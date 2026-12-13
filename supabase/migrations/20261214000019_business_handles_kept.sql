-- A business's handle is kept for good (ticket 19, review report B 19). Its public page and printed QR are found by
-- handle (business.html?h=, #/b/<handle>), so a handle must never change under a poster or pass to another business.
-- Builds on 20261212222433_no_api_delete_events_businesses.sql (ticket 30): nobody deletes a business through the API,
-- so a handle is never freed that way.
--
--   1. Members can't change a business's handle: the column leaves authenticated's UPDATE grant (column grants only;
--      no table-wide UPDATE on businesses since Dec 2026), and a trigger refuses the change for anon and authenticated
--      as a second lock. The app's edit form never sent the handle. Creating a business still picks one.
--   2. Every handle a business has held is kept in private.business_handles (lower case), written by trigger on every
--      insert or handle change; members can't read or write it. A held handle is refused to any other business, in
--      any letter case, as "taken" (23505), which the app already says.
--   3. public_business() (the public page) finds a business by a kept handle too, and answers with its current handle,
--      so an old link or QR opens the same business. The app's #/b/<old> reads the table, finds nothing, asks
--      public_business, and moves to the current handle.
--   4. public.admin_rename_business(business, handle): a rename by staff, super admin with two-factor only, no screen.
--      The old handle stays kept.
--
-- The front end in main before this ships never updates the handle and reads public_business the same way (same
-- argument, same answer for a current handle), so it works the same with this applied. Safe to run twice.

-- ---------- 2. every handle a business has held ----------
create table if not exists private.business_handles (
  handle_lower text primary key,
  business_id uuid references public.businesses (id) on delete set null,   -- null after a delete by hand; still held
  kept_at timestamptz not null default now()
);
create index if not exists business_handles_business on private.business_handles (business_id);
alter table private.business_handles enable row level security;
revoke all on private.business_handles from public, anon, authenticated;
comment on table private.business_handles is 'Every handle a business has held, lower case. Never given to another business.';

insert into private.business_handles (handle_lower, business_id)
select lower(b.handle), b.id from public.businesses b
on conflict (handle_lower) do nothing;

-- Keeps the new handle, and refuses one another business has held. After the row is written, so two businesses taking
-- the same handle at once meet on the primary key.
create or replace function private.business_handle_kept() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.handle is not distinct from old.handle then return null; end if;
  insert into private.business_handles (handle_lower, business_id) values (lower(new.handle), new.id)
  on conflict (handle_lower) do nothing;
  if (select k.business_id from private.business_handles k where k.handle_lower = lower(new.handle)) is distinct from new.id then
    raise exception 'that handle is taken' using errcode = '23505';
  end if;
  return null;
end $$;
revoke all on function private.business_handle_kept() from public, anon, authenticated;
drop trigger if exists business_handle_kept on public.businesses;
create trigger business_handle_kept after insert or update of handle on public.businesses
  for each row execute function private.business_handle_kept();

-- ---------- 1. members can't change it ----------
-- Column grants on businesses (information_schema, 13 Dec): authenticated UPDATE on address, city, description,
-- handle, is_venue, lat, links, lng, logo_path, name, parent_id; no table-wide UPDATE, so the column revoke holds.
revoke update (handle) on public.businesses from anon, authenticated;

-- Second lock. Security invoker on purpose: current_user is the caller's role, and inside a security-definer function
-- (the staff rename below) it is the owner, which may.
create or replace function private.business_handle_fixed() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.handle is distinct from old.handle and current_user in ('anon', 'authenticated') then
    raise exception 'a business''s handle can''t be changed' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.business_handle_fixed() from public, anon, authenticated;   -- a trigger needs no grant to fire
drop trigger if exists business_handle_fixed on public.businesses;
create trigger business_handle_fixed before update of handle on public.businesses
  for each row execute function private.business_handle_fixed();

-- ---------- 3. the public page finds an old handle ----------
-- As in 20261204014614_pass_on_common_business.sql, found by its current handle or else by one it has held.
create or replace function public.public_business(p_handle text)
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle, 'city', b.city,
    'logo_path', coalesce(b.logo_path, pb.logo_path), 'description', b.description, 'links', coalesce(b.links, '[]'::jsonb),
    'parent', case when pb.id is not null then jsonb_build_object('name', pb.name, 'handle', pb.handle) end,
    'followers', (select count(*) from public.business_follows f where f.business_id = b.id),
    'next_event', (select jsonb_build_object('id', e.id, 'title', e.title, 'translations', e.translations, 'starts_at', e.starts_at,
                     'timezone', e.timezone, 'venue', e.venue, 'city', e.city)
                   from public.events e where e.business_id = b.id and e.visibility = 'public' and not coalesce(e.cancelled, false)
                     and coalesce(e.ends_at, e.starts_at + interval '3 hours') > now()
                   order by e.starts_at limit 1))
  from public.businesses b left join public.businesses pb on pb.id = b.parent_id
  where b.id = coalesce(
    (select c.id from public.businesses c where lower(c.handle) = lower(ltrim(p_handle, '@'))),
    (select k.business_id from private.business_handles k where k.handle_lower = lower(ltrim(p_handle, '@'))))
  limit 1
$$;
revoke all on function public.public_business(text) from public;
grant execute on function public.public_business(text) to anon, authenticated;

-- ---------- 4. a rename by staff ----------
-- Super admin with two-factor only; no screen. Returns the new handle. The old one stays kept (the trigger above).
create or replace function public.admin_rename_business(p_business uuid, p_handle text)
returns text language plpgsql security definer set search_path = '' as $$
declare v text := ltrim(trim(p_handle), '@');
begin
  if not private.is_super_admin() then raise exception 'not allowed' using errcode = '42501'; end if;
  if v !~ '^[A-Za-z0-9_]{2,30}$' then raise exception 'not a handle' using errcode = '22023'; end if;
  update public.businesses set handle = v where id = p_business;
  if not found then raise exception 'no such business' using errcode = 'P0002'; end if;
  return v;
end $$;
revoke all on function public.admin_rename_business(uuid, text) from public, anon;
grant execute on function public.admin_rename_business(uuid, text) to authenticated;
