-- Who can find you: the three levels (review fixes, ticket 32; Tim, 11 Dec 2026). Glossary: "Who can find you".
--
-- Before this, any member read every member's profile row (ticket 05's rule), so the "findable" switch hid nobody
-- from a member who listed public.profiles straight through the API.
--
-- What changes
--   * profiles.find_level: 'anyone' ("Anyone on the app"), 'exact' ("Only people who know my handle or email") or
--     'nobody' ("Nobody. I'll reach out myself"). profiles.find_by_handle and find_by_email: the two ticks under the
--     middle level. All three nullable; a null level is read as 'exact' with the handle tick on.
--     Filled for every row: search on today -> 'anyone'; off -> 'exact', handle on, email off; the back-office
--     account and former members -> 'nobody'. A new member starts on 'exact', handle on, email off, unless the
--     profile form sends a choice.
--   * profiles.searchable stays for now and always equals (find_level = 'anyone') (private.profiles_find_level, a
--     trigger). The live app still writes searchable: a write that changes searchable and not find_level moves the
--     level (on -> 'anyone', off -> 'exact', ticks left as they are). So every function that reads p.searchable (the
--     directory, search_v2, search_all, find_member's business match, connect_request's source) keeps to the levels
--     without being re-created. searchable goes in a later batch, once the app no longer writes it.
--   * private.profile_view(viewer, target): the one answer to "how much of that profile may this member see":
--     'full' for your own row, a member on 'anyone', or someone you're connected to; 'name' for any other living
--     member; null for a sign-in with no profile, a hidden (30 days) account or a former member.
--   * The profiles read rule lets a row through only on 'full'. A member can no longer list or filter their way to
--     anyone who isn't listed and isn't connected to them, asking by id, handle or anything else.
--   * public.member_names(p_ids): members only. Id, first name, last name and picture for the ids given (200 at most),
--     nothing else. A member's id is only handed out where they chose to appear (a board post, a team, an RSVP they
--     chose to show, a guest list for its host), so this is how their name still shows there.
--   * public.find_member (Contacts search): the exact @handle match answers only for members on 'anyone', on 'exact'
--     with the handle tick on, or people you can see in full; for anyone else it answers as for a handle that doesn't
--     exist. Someone you can't see in full comes back with name, handle and picture only. The exact email match
--     answers only for people you can see in full (the email tick's invitation is ticket 33).
-- Safe to run twice.

-- ---------- 1. the columns ----------
alter table public.profiles add column if not exists find_level text;
alter table public.profiles add column if not exists find_by_handle boolean;
alter table public.profiles add column if not exists find_by_email boolean;
alter table public.profiles drop constraint if exists profiles_find_level_check;
alter table public.profiles add constraint profiles_find_level_check check (find_level in ('anyone', 'exact', 'nobody'));
comment on column public.profiles.find_level is 'Who can find you: anyone (directory and search), exact (only by an exact handle or email, as ticked), nobody. Null reads as exact.';
comment on column public.profiles.find_by_handle is 'On find_level exact: someone who types this member''s exact @handle finds them. Null reads as on.';
comment on column public.profiles.find_by_email is 'On find_level exact: someone who types this member''s exact email can invite them (ticket 33). Null reads as off.';
grant select (find_level, find_by_handle, find_by_email) on public.profiles to authenticated;
grant insert (find_level, find_by_handle, find_by_email) on public.profiles to authenticated;   -- the first-time profile form
grant update (find_level, find_by_handle, find_by_email) on public.profiles to authenticated;   -- Settings

-- ---------- 2. searchable and the level kept in step ----------
create or replace function private.profiles_find_level() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.find_level is null then new.find_level := case when new.searchable then 'anyone' else 'exact' end; end if;
  elsif new.find_level is distinct from old.find_level then
    new.find_level := coalesce(new.find_level, 'exact');
  elsif new.searchable is distinct from old.searchable then   -- the old app's switch
    new.find_level := case when new.searchable then 'anyone' else 'exact' end;
  end if;
  new.find_level := coalesce(new.find_level, 'exact');
  new.find_by_handle := coalesce(new.find_by_handle, true);
  new.find_by_email := coalesce(new.find_by_email, false);
  if new.backoffice or new.deleted_at is not null then new.find_level := 'nobody'; end if;
  new.searchable := new.find_level = 'anyone';
  return new;
end $$;
revoke all on function private.profiles_find_level() from public, anon, authenticated;
drop trigger if exists profiles_find_level on public.profiles;
create trigger profiles_find_level before insert or update on public.profiles
  for each row execute function private.profiles_find_level();

-- Fill every row. A former member's row can be changed only with fs.former_member set to its id (former_member_stays),
-- so those go one at a time.
update public.profiles set find_level = case when backoffice then 'nobody' when searchable then 'anyone' else 'exact' end,
  find_by_handle = true, find_by_email = false
where find_level is null and deleted_at is null;
do $fill$
declare r record;
begin
  for r in select id from public.profiles where find_level is null and deleted_at is not null loop
    perform set_config('fs.former_member', r.id::text, true);
    update public.profiles set find_level = 'nobody', find_by_handle = true, find_by_email = false where id = r.id;
  end loop;
  perform set_config('fs.former_member', '', true);
end $fill$;

-- ---------- 3. the one helper ----------
create or replace function private.profile_view(p_viewer uuid, p_target uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when p_viewer is null or p_target is null then null
    when p_viewer = p_target then 'full'
    when not exists (select 1 from public.profiles v where v.id = p_viewer and v.deleted_at is null) then null   -- a member, as private.is_member()
    else (select case when t.deleting_at is not null or t.deleted_at is not null then null
                      when coalesce(t.find_level, 'exact') = 'anyone' or private.are_connected(p_viewer, p_target) then 'full'
                      else 'name' end
          from public.profiles t where t.id = p_target)
  end
$$;
revoke all on function private.profile_view(uuid, uuid) from public, anon;
grant execute on function private.profile_view(uuid, uuid) to authenticated;   -- the read rule runs as the member

-- An exact @handle finds this member (the handle tick, or they're listed, or you see them in full anyway)
create or replace function private.found_by_handle(p_viewer uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case private.profile_view(p_viewer, p_target)
                            when 'full' then true
                            when 'name' then coalesce(t.find_level, 'exact') = 'exact' and coalesce(t.find_by_handle, true)
                            else false end
                   from public.profiles t where t.id = p_target), false)
$$;
revoke all on function private.found_by_handle(uuid, uuid) from public, anon, authenticated;

-- ---------- 4. the read rule ----------
-- Ticket 05's rule was: your own row, or any row while you're a member (private.is_member: a profile that isn't a
-- former member's) and it isn't hidden. This keeps both halves and narrows the second to the people you may see in full.
drop policy if exists "members read profiles" on public.profiles;
create policy "members read profiles" on public.profiles for select to authenticated
  using (id = (select auth.uid()) or ((select private.is_member()) and private.profile_view((select auth.uid()), id) = 'full'));

-- ---------- 5. names where people chose to appear ----------
create or replace function public.member_names(p_ids uuid[])
returns table (id uuid, first_name text, last_name text, avatar_path text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.first_name, p.last_name, p.avatar_path
  from public.profiles p
  where private.is_member() and cardinality(p_ids) <= 200 and p.id = any(p_ids)
    and p.deleting_at is null and p.deleted_at is null
$$;
revoke all on function public.member_names(uuid[]) from public, anon;
grant execute on function public.member_names(uuid[]) to authenticated;

-- ---------- 6. find_member: the exact matches keep to the levels ----------
-- Same arguments and answer as before (the live app calls it from Contacts search); body from the live definition.
create or replace function public.find_member(q text)
 returns table(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, company text, roles text, city text, matched text)
 language plpgsql stable security definer set search_path to 'public'
as $function$
declare uid uuid := auth.uid(); s text := lower(trim(coalesce(q, ''))); pat text;
begin
  if uid is null or not private.is_member() or length(s) < 2 then return; end if;   -- not a former member's token
  if s ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    -- exact email: only people you can already see in full (the email tick's invitation is ticket 33)
    return query
      select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'email'::text
      from profiles p join auth.users u on u.id = p.id
      where p.id <> uid and p.deleting_at is null and not p.backoffice
        and (lower(u.email) = s or exists (select 1 from work_emails w where w.profile_id = p.id and lower(w.email) = s))
        and private.profile_view(uid, p.id) = 'full'
      limit 5;
    return;
  end if;
  pat := '%' || replace(replace(replace(private.search_norm(s), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
    -- exact @handle: as for a handle that doesn't exist unless they're findable by it; name and picture only unless
    -- you can see them in full
    select p.id, p.handle, p.first_name, p.last_name,
      case when v.seen then p.aka end, p.avatar_path, case when v.seen then p.company end, case when v.seen then p.roles end,
      case when v.seen then p.city end, 'handle'::text
    from profiles p cross join lateral (select private.profile_view(uid, p.id) = 'full' as seen) v
    where p.id <> uid and p.deleting_at is null and not p.backoffice and lower(p.handle) = ltrim(s, '@')
      and private.found_by_handle(uid, p.id)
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
revoke all on function public.find_member(text) from public, anon;
grant execute on function public.find_member(text) to authenticated;
