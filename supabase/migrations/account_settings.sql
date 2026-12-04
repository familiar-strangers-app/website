-- Settings: hiding an account for 30 days, deleting it, and keeping hidden accounts out of sight (December 2026).
-- "Delete my account" offers two choices (Tim, 4 Dec):
--   * Delete now: the account-delete edge function removes it straight away.
--   * Hide for 30 days, then delete: profiles.deleting_at is set. Card links stop, and the member drops out of
--     search, other people's contacts, following lists and member pages. Signing back in and choosing
--     "Keep my account" clears it. A daily job deletes accounts hidden for more than 30 days.

alter table public.profiles add column if not exists deleting_at timestamptz;
grant select (deleting_at) on public.profiles to authenticated;   -- set only through set_account_deleting()

drop policy if exists "members read profiles" on public.profiles;
create policy "members read profiles" on public.profiles for select to authenticated
  using (deleting_at is null or id = (select auth.uid()));

create or replace function public.set_account_deleting(p_on boolean)
returns timestamptz language sql security definer set search_path = ''
as $$ update public.profiles set deleting_at = case when p_on then now() end where id = (select auth.uid()) returning deleting_at $$;
revoke all on function public.set_account_deleting(boolean) from public, anon;
grant execute on function public.set_account_deleting(boolean) to authenticated;

-- Before an account goes: events and series it hosts for a business move to another admin of that business,
-- so other people's RSVPs aren't lost. Events with no other admin go with the account.
create or replace function public.prepare_account_delete(p_uid uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  update public.events e set host_id = x.other
  from (select e2.id, (select bm.profile_id from public.business_members bm
                       where bm.business_id = e2.business_id and bm.role = 'admin' and bm.profile_id <> p_uid order by bm.profile_id limit 1) as other
        from public.events e2 where e2.host_id = p_uid and e2.business_id is not null) x
  where e.id = x.id and x.other is not null;
  update public.event_series s set host_id = x.other
  from (select s2.id, (select bm.profile_id from public.business_members bm
                       where bm.business_id = s2.business_id and bm.role = 'admin' and bm.profile_id <> p_uid order by bm.profile_id limit 1) as other
        from public.event_series s2 where s2.host_id = p_uid and s2.business_id is not null) x
  where s.id = x.id and x.other is not null;
end $$;
revoke all on function public.prepare_account_delete(uuid) from public, anon, authenticated;
grant execute on function public.prepare_account_delete(uuid) to service_role;

create or replace function public.accounts_due_for_delete()
returns setof uuid language sql stable security definer set search_path = ''
as $$ select id from public.profiles where deleting_at < now() - interval '30 days' $$;
revoke all on function public.accounts_due_for_delete() from public, anon, authenticated;
grant execute on function public.accounts_due_for_delete() to service_role;

-- What I'd be asked before deleting: businesses where I'm the only admin, and upcoming events that would go with me.
create or replace function public.my_delete_check()
returns jsonb language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'only_admin', coalesce((select jsonb_agg(jsonb_build_object('name', b.name, 'handle', b.handle)) from public.business_members m join public.businesses b on b.id = m.business_id
                   where m.profile_id = (select auth.uid()) and m.role = 'admin'
                     and not exists (select 1 from public.business_members o where o.business_id = m.business_id and o.role = 'admin' and o.profile_id <> m.profile_id)), '[]'::jsonb),
    'events_lost', (select count(*) from public.events e where e.host_id = (select auth.uid()) and e.starts_at > now()
                     and not exists (select 1 from public.business_members o where o.business_id = e.business_id and o.role = 'admin' and o.profile_id <> e.host_id)))
$$;
revoke all on function public.my_delete_check() from public, anon;
grant execute on function public.my_delete_check() to authenticated;

-- Hidden accounts: card links stop
create or replace function private.resolve_card(p_token uuid, p_face uuid)
returns public.cards language plpgsql stable security definer set search_path = ''
as $$
declare c public.cards; pid uuid;
begin
  if p_token is null then return null; end if;
  select * into c from public.cards where code = p_token;
  if found then
    if c.kind = 'work' and (c.removed_at is not null or c.work_email_id is null) then
      select * into c from public.cards where profile_id = c.profile_id and kind = 'personal';
    end if;
  else
    select id into pid from public.profiles where card_token = p_token;
    if pid is null then return null; end if;
    if p_face is not null then
      select * into c from public.cards where profile_id = pid and kind = 'work' and work_email_id = p_face and removed_at is null;
      if found and not c.legacy_ok then return null; end if;
    end if;
    if c.id is null then
      select * into c from public.cards where profile_id = pid and kind = 'personal' and legacy_ok;
      if not found then return null; end if;
    end if;
  end if;
  if c.id is null then return null; end if;
  if exists (select 1 from public.profiles p where p.id = c.profile_id and p.deleting_at is not null) then return null; end if;
  return c;
end $$;
revoke all on function private.resolve_card(uuid, uuid) from public, anon, authenticated;

-- Hidden accounts: out of search, contacts, introductions and following. These functions read profiles with
-- full rights, so each gets the same filter. Patched in place, and the migration stops if a pattern isn't found.
do $patch$
declare f text; d text; pairs text[][] := array[
  ['public.search_all(text)', 'where p.id <> uid and (p.searchable or p.id in (select id from mine))', 'where p.id <> uid and p.deleting_at is null and (p.searchable or p.id in (select id from mine))'],
  ['public.search_all(text)', 'and p.id <> uid
          and (p.searchable', 'and p.id <> uid and p.deleting_at is null
          and (p.searchable'],
  ['public.my_contacts_page(text,text,uuid,integer)', 'where c.status = ''accepted'' and (c.requester = uid or c.addressee = uid)', 'where c.status = ''accepted'' and (c.requester = uid or c.addressee = uid) and p.deleting_at is null'],
  ['public.find_member(text)', 'where p.id <> uid and (lower(u.email) = s', 'where p.id <> uid and p.deleting_at is null and (lower(u.email) = s'],
  ['public.find_member(text)', 'from profiles p where p.id <> uid and lower(p.handle) = ltrim(s, ''@'')', 'from profiles p where p.id <> uid and p.deleting_at is null and lower(p.handle) = ltrim(s, ''@'')'],
  ['public.find_member(text)', 'where p.id <> uid and lower(p.handle) <> ltrim(s, ''@'')', 'where p.id <> uid and p.deleting_at is null and lower(p.handle) <> ltrim(s, ''@'')'],
  ['public.intros_for_me()', 'where (select auth.uid()) in (i.person_a, i.person_b)', 'where (select auth.uid()) in (i.person_a, i.person_b) and o.deleting_at is null'],
  ['public.my_following()', 'where f.follower = uid) x', 'where f.follower = uid and p.deleting_at is null) x']];
  i int;
begin
  for i in 1 .. array_length(pairs, 1) loop
    d := pg_get_functiondef(pairs[i][1]::regprocedure);
    if position(pairs[i][3] in d) > 0 then continue; end if;          -- already patched
    if position(pairs[i][2] in d) = 0 then raise exception 'pattern not found in %: %', pairs[i][1], pairs[i][2]; end if;
    execute replace(d, pairs[i][2], pairs[i][3]);
  end loop;
end $patch$;
