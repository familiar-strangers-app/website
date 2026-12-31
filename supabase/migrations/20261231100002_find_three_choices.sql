-- Who can find you is three plain choices, and "Find me by email" is a switch of its own (new look, ticket 104 part 2).
--
-- profiles.find_level, as the member picks it
--   'anyone'   "Anyone on the app": in search and the directory, and by the exact @handle.
--   'exact'    "Only people with my handle": by the exact @handle, always. Null reads as this.
--   'nobody'   "Nobody": not in search, not by @handle, not by email.
-- profiles.find_by_email, the switch: on, the member's exact email (the sign-in one, or a confirmed work one) counts as
--   theirs, on 'anyone' and 'exact' alike. Off, or on 'nobody', no email does. The switch keeps what the member set while
--   'nobody' is picked. Nobody's switch is changed here. It never shows a member to someone who doesn't see them in full:
--   typing an address tells a stranger nothing, the same as for an address nobody has.
--
-- What asks it
--   * private.found_by_handle_off_hold: the @handle rule. private.found_by_handle is that and "not on hold", as it was.
--   * private.found_by_email: the email rule. Inviting a contact whose address is a member's asks it, and find_member now
--     does too.
--   * public.find_member(q): the same argument and answer. An exact email finds only someone the caller sees in full (as
--     before), and now only with their switch on and not on hold. Everything else in it is as it was.
--
-- profiles.find_by_handle is no longer read by any rule, and the column stays. It reads true for every member. A copy of the
--   app from before this still sends it: false with 'exact' means the third choice, so the row is saved as 'nobody'
--   (private.profiles_find_level, the trigger). With any other choice it changes nothing.
-- Rows: a member on 'exact' with that tick off moves to 'nobody', once.
--
-- The app's copy of the email rule is foundByEmail in tools/stub-supabase.js.
-- Adds only. Safe to run twice. Test: tools/rollback_tests/find_three_choices_checks.sql.

-- ---------- 1. the two rules ----------
create or replace function private.found_by_handle_off_hold(p_viewer uuid, p_target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select case private.profile_view_off_hold(p_viewer, p_target)
                            when 'full' then true
                            when 'name' then coalesce(t.find_level, 'exact') = 'exact'
                            else false end
                   from public.profiles t where t.id = p_target), false)
$$;
create or replace function private.found_by_email(p_target uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select coalesce(t.find_level, 'exact') <> 'nobody' and coalesce(t.find_by_email, false)
                   from public.profiles t where t.id = p_target), false)
$$;
revoke all on function private.found_by_handle_off_hold(uuid, uuid), private.found_by_email(uuid) from public, anon, authenticated;
comment on column public.profiles.find_level is 'Who can find you: anyone (directory and search), exact (only by an exact handle), nobody. Null reads as exact.';
comment on column public.profiles.find_by_handle is 'No longer read: the choice exact always means the handle. True for every member.';
comment on column public.profiles.find_by_email is 'The switch "Find me by email": on, an exact email finds this member for someone who sees them in full, and an event invite to that address is theirs; never while find_level is nobody. Null reads as off.';

-- ---------- 2. looking someone up ----------
create or replace function public.find_member(q text)
 returns table(id uuid, handle text, first_name text, last_name text, aka text, avatar_path text, company text, roles text, city text, matched text)
 language plpgsql stable security definer set search_path to 'public'
as $function$
declare uid uuid := auth.uid(); blk uuid[] := private.blocks_of(uid, false); s text := lower(trim(coalesce(q, ''))); pat text;
begin
  if uid is null or not private.is_member() or length(s) < 2 then return; end if;   -- not a former member's token
  if s ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    -- exact email: only people you can already see in full, and only with their "Find me by email" on. To anyone else the
    -- answer is the one for an address nobody has
    return query
      select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.company, p.roles, p.city, 'email'::text
      from profiles p join auth.users u on u.id = p.id
      where p.id <> uid and p.deleting_at is null and not p.backoffice
        and (lower(u.email) = s or exists (select 1 from work_emails w where w.profile_id = p.id and lower(w.email) = s))
        and private.profile_view(uid, p.id) = 'full' and private.found_by_email(p.id) and not private.on_hold(p.id)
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
      and private.found_by_handle(uid, p.id) and not private.on_hold(p.id)
    union all
    select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, coalesce(b.name, p.company), coalesce(w.title, p.roles), p.city, 'business'::text
    from (select b.id, b.name from private.search_text st join businesses b on b.id = st.key
          where st.kind = 'business' and st.txt like pat and private.search_norm(b.name) like pat) b
    join (select w.profile_id, w.business_id, w.title from work_emails w
          union select bm.profile_id, bm.business_id, bm.title from business_members bm) w on w.business_id = b.id
    join profiles p on p.id = w.profile_id
    where p.id <> uid and p.deleting_at is null and not p.backoffice and lower(p.handle) <> ltrim(s, '@')
      and (p.searchable or private.are_connected(uid, p.id)) and p.id <> all (blk) and not private.on_hold(p.id)   -- found by the business alone
    limit 30;
end $function$;
revoke all on function public.find_member(text) from public, anon;
grant execute on function public.find_member(text) to authenticated;

-- ---------- 3. a save from a copy of the app that still has the tick ----------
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
  if new.find_level = 'exact' and new.find_by_handle is false then new.find_level := 'nobody'; end if;   -- not by handle: the third choice
  new.find_by_handle := true;
  new.find_by_email := coalesce(new.find_by_email, false);
  if new.backoffice or new.deleted_at is not null then new.find_level := 'nobody'; end if;
  new.searchable := new.find_level = 'anyone';
  return new;
end $$;
revoke all on function private.profiles_find_level() from public, anon, authenticated;

-- ---------- 4. the rows that move ----------
-- A former member's row can't be changed, and is on 'nobody' already.
update public.profiles
set find_level = case when coalesce(find_level, 'exact') = 'exact' then 'nobody' else find_level end, find_by_handle = true
where find_by_handle is false and deleted_at is null;
