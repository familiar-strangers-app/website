-- New-look 126 part 1: every App admin function asks for its own ability.
-- What each kind of admin may do is rows in private.admin_kind_can. A function asks for the one ability its page is for,
-- private.admin_can('<ability>'), which includes having entered the code; private.is_admin() alone says only that the
-- caller is some kind of admin. Super admins and staff admins get the same answers as before from every function.
-- 1. Two abilities, for staff admins too: directory (Directory requests) and jobs (Jobs and emails).
-- 2. Three small functions: whether a person's kind has an ability; and two that answer about the caller only, for the
--    storage rule and for the `welcome` edge function (deployed after this; am_i_admin() stays).
-- 3. Each function's gate, changed in its live text (pg_get_functiondef), so nothing else in it moves and its grants stay.
--    A function that has neither the old gate nor the new one stops the migration.
-- 4. The two that read the list of admins, and the rule on removing pictures.
-- Which function asks what: supabase/app.md, "App admin: who may do what". tools/admin_ability_check.py holds new ones to it.
-- Safe to run twice: the rows are "on conflict do nothing", and a gate already changed is left as it is.

-- 1. Abilities ----------------------------------------------------------------------------------------------------
insert into private.admin_kind_can (kind, can) values ('staff', 'directory'), ('staff', 'jobs') on conflict do nothing;

-- 2. Helpers ------------------------------------------------------------------------------------------------------
-- Whether this person is on the list of admins with a kind that has the ability.
create or replace function private.admin_kind_has(p_who uuid, p_what text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.admins a join private.admin_kind_can c on c.kind = a.kind
                 where a.user_id = p_who and c.can in (p_what, '*'));
$$;
revoke all on function private.admin_kind_has(uuid, text) from public, anon, authenticated;

-- May the caller remove other people's pictures? A storage rule runs as the member, who may not run admin_can.
create or replace function private.may_remove_photos() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.admin_can('photos');
$$;
revoke all on function private.may_remove_photos() from public, anon, authenticated;
grant execute on function private.may_remove_photos() to authenticated;

-- May the caller answer join requests? Asked by the `welcome` edge function, as the caller.
create or replace function public.may_answer_signups() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.admin_can('signups');
$$;
revoke all on function public.may_answer_signups() from public, anon, authenticated;
grant execute on function public.may_answer_signups() to authenticated;

-- 3. Each function's gate -----------------------------------------------------------------------------------------
-- The News wire's pages, and a business's wire pages for an admin who isn't on its team (the team's own way in is as it was;
-- in the people list and the download, the handle, roles, business and city follow the same question).
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'public.admin_wire_counts()',
    'public.admin_wire_decide(uuid, text, uuid)',
    'public.admin_wire_publish(uuid)',
    'public.admin_wire_take_down(uuid, text)',
    'public.admin_wire_business_suggest(uuid, text)',
    'public.admin_wire_cover(text, text)',
    'public.admin_wire_cover_set(date, uuid, text)',
    'public.admin_wire_covers_past(date)',
    'public.admin_wire_settings()',
    'private.admin_wire_pen_inner(text, timestamptz)',
    'private.admin_wire_item_inner(uuid)',
    'private.admin_wire_raw_path_inner(uuid)',
    'private.admin_taste_makers_inner(integer, text, text, text, integer, integer)',
    'public.wire_sender_stats(uuid, timestamptz, timestamptz, text, text, integer, integer, jsonb)',
    'public.wire_promo_stats(uuid)',
    'private.wire_promo_people_inner(uuid, text, integer, integer)',
    'private.wire_stats_export_inner(uuid, text, timestamptz, timestamptz, uuid)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''wire'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''wire'')');
  end loop;
end $gate$;

-- Claims on the News wire.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'private.admin_wire_claims_inner(text, timestamptz)',
    'private.admin_wire_claim_decide_inner(uuid, boolean, text)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''claims'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''claims'')');
  end loop;
end $gate$;

-- The wire's app-wide switch (super only, as the function in front of it asks).
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'private.admin_wire_set_auto_publish_inner(boolean)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''settings'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''settings'')');
  end loop;
end $gate$;

-- Join requests.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'private.admin_signups_inner()'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''signups'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''signups'')');
  end loop;
end $gate$;

-- Stats.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'public.admin_stats(date, date, text)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''stats'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''stats'')');
  end loop;
end $gate$;

-- Blocked addresses.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'public.admin_email_blocks_page(text, text, text, text, integer, integer)',
    'private.admin_email_blocks_inner()'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''block'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''block'')');
  end loop;
end $gate$;

-- Clearing a blocked address (super only, as the function in front of it asks).
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'private.admin_email_block_clear_inner(text)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''unblock'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''unblock'')');
  end loop;
end $gate$;

-- Directory requests.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'public.admin_request_flags()'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''directory'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''directory'')');
  end loop;
end $gate$;

-- Jobs and emails.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'public.admin_jobs()'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''jobs'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''jobs'')');
  end loop;
end $gate$;

-- Support messages.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'public.admin_feedback_set(uuid, text, boolean, boolean)',
    'public.admin_feedback_tag(uuid, text, text, boolean)',
    'public.admin_feedback_tag_edit(uuid, uuid, text)',
    'private.admin_feedback_inner(text, text, uuid)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''feedback'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''feedback'')');
  end loop;
end $gate$;

-- Member roles.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'private.admin_member_roles_inner(text)',
    'private.admin_set_role_inner(uuid, text, boolean)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''roles'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''roles'')');
  end loop;
end $gate$;

-- Removing a member's photo.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'public.admin_clear_photo(uuid)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''photos'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''photos'')');
  end loop;
end $gate$;

-- Opening and making boards. The member roles `staff` and `moderator` count as they did.
do $gate$
declare f text; d text;
begin
  foreach f in array array[
    'private.is_staff()',
    'public.can_create_board()'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.is_admin()' in d) = 0 and position('private.admin_can(''boards'')' in d) = 0 then
      raise exception 'admin_own_ability: % asks neither the old question nor the new one', f;
    end if;
    execute replace(d, 'private.is_admin()', 'private.admin_can(''boards'')');
  end loop;
end $gate$;

-- 4. The list of admins, and the rule on pictures ----------------------------------------------------------------
-- A wire's download links: whether the person's kind has the wire.
do $gate$
declare d text := pg_get_functiondef('private.wire_downloads_ok(uuid, uuid)'::regprocedure);
begin
  if position('private.admin_kind_has(p_viewer, ''wire'')' in d) > 0 then null;   -- changed already
  elsif position('exists (select 1 from private.admins where user_id = p_viewer)' in d) = 0 then raise exception 'admin_own_ability: private.wire_downloads_ok is not as expected';
  else execute replace(d, 'exists (select 1 from private.admins where user_id = p_viewer)', 'private.admin_kind_has(p_viewer, ''wire'')');
  end if;
end $gate$;

-- The reminder to pick the cover goes to the admins whose kind has the wire.
do $gate$
declare d text := pg_get_functiondef('private.wire_cover_tick(timestamptz)'::regprocedure);
begin
  if position('where pr.deleting_at is null and private.admin_kind_has(a.user_id, ''wire'')' in d) > 0 then null;   -- changed already
  elsif position('where pr.deleting_at is null' in d) = 0 then raise exception 'admin_own_ability: private.wire_cover_tick is not as expected';
  else execute replace(d, 'where pr.deleting_at is null', 'where pr.deleting_at is null and private.admin_kind_has(a.user_id, ''wire'')');
  end if;
end $gate$;

-- Members remove their own pictures as before; for anyone else's, the caller's kind needs `photos`, and the code.
alter policy "members remove their pictures" on storage.objects
  using (bucket_id = 'media'::text and (private.can_write_media(name) or private.may_remove_photos()));
