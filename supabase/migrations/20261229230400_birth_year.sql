-- The birth year (new look, ticket 121, part 1a): where it is kept, the one call that saves it, and the lock.
--
-- What it does
--   * public.profile_private.birth_year: the year of a member's date of birth, empty until they save it. Only the
--     member reads it (the row's own rule). Members have no write grant on it: birthday_save() is the one way in.
--   * birthday_save(day, month, year) saves the three together, once. It says nothing about age.
--   * the lock: once a year is stored, a member's own write to the row keeps the stored day, month and year, and saves
--     the rest of what was sent. It doesn't raise, because the profile form sends day and month with every save. A
--     function that runs as the table's owner can still change a date (new-look 126's tool for a wrong one).
--
-- A day and month saved without a year stay as they are, and change as before. Nothing else reads the year: not
-- my_contact_dates(), not a card. When an account is deleted the whole row goes (private.former_member_rules).
-- Safe to run twice.

-- ---------- 1. the year ----------
alter table public.profile_private add column if not exists birth_year smallint;
grant select (birth_year) on public.profile_private to authenticated;
comment on column public.profile_private.birth_year is 'The year of the member''s date of birth. Read by the member alone, written only by birthday_save(). While it is set, the member can''t change birth_day, birth_month or birth_year.';

-- A date with a year is a real one. birthday_valid holds the rest: day and month come together, and no month has more
-- days than it can have. That one takes 29 February, so here the year must have one.
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.profile_private'::regclass and conname = 'birth_date_real') then
    alter table public.profile_private add constraint birth_date_real check (
      birth_year is null
      or (birth_year >= 1900 and birth_day is not null and birth_month is not null
          and (birth_month <> 2 or birth_day <= 28
               or (birth_year % 4 = 0 and (birth_year % 100 <> 0 or birth_year % 400 = 0)))));
  end if;
end $$;

-- ---------- 2. the lock ----------
-- Runs as whoever wrote: it holds a member to the stored date; functions that run as the owner pass.
create or replace function private.birth_date_lock() returns trigger
language plpgsql security invoker set search_path to '' as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.birth_day := old.birth_day;
    new.birth_month := old.birth_month;
    new.birth_year := old.birth_year;
  end if;
  return new;
end $$;
revoke all on function private.birth_date_lock() from public, anon, authenticated;
create or replace trigger birth_date_lock before update on public.profile_private
  for each row when (old.birth_year is not null) execute function private.birth_date_lock();

-- ---------- 3. the one save ----------
-- Answers {state}: 'saved', or why nothing was stored: 'not_member' (signed out, no profile, or a former member),
-- 'office' (the office account), 'leaving' (the account is being deleted), 'locked' (a year is stored already),
-- 'missing' (one of the three is empty), 'not_a_date' (31 February), 'out_of_range' (before 1900, or in the future).
create or replace function public.birthday_save(p_day int, p_month int, p_year int) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); me record; today date := (now() at time zone 'utc')::date;
begin
  -- holds the member's profile row, so two saves, or a save and a deletion, land one after the other
  select p.backoffice, p.deleting_at, p.deleted_at into me from public.profiles p where p.id = uid for no key update;
  if not found or me.deleted_at is not null then return jsonb_build_object('state', 'not_member'); end if;
  if me.backoffice then return jsonb_build_object('state', 'office'); end if;
  if me.deleting_at is not null then return jsonb_build_object('state', 'leaving'); end if;
  if exists (select 1 from public.profile_private x where x.id = uid and x.birth_year is not null) then
    return jsonb_build_object('state', 'locked'); end if;
  if p_day is null or p_month is null or p_year is null then return jsonb_build_object('state', 'missing'); end if;
  if p_year < 1900 or p_year > extract(year from today) then return jsonb_build_object('state', 'out_of_range'); end if;
  if p_month not between 1 and 12 or p_day < 1 then return jsonb_build_object('state', 'not_a_date'); end if;
  if p_day > extract(day from make_date(p_year, p_month, 1) + interval '1 month' - interval '1 day') then
    return jsonb_build_object('state', 'not_a_date'); end if;
  if make_date(p_year, p_month, p_day) > today then return jsonb_build_object('state', 'out_of_range'); end if;

  insert into public.profile_private as x (id, birth_day, birth_month, birth_year) values (uid, p_day, p_month, p_year)
  on conflict (id) do update set birth_day = excluded.birth_day, birth_month = excluded.birth_month, birth_year = excluded.birth_year
  where x.birth_year is null;
  if not found then return jsonb_build_object('state', 'locked'); end if;
  return jsonb_build_object('state', 'saved');
end $$;
revoke all on function public.birthday_save(int, int, int) from public, anon;
grant execute on function public.birthday_save(int, int, int) to authenticated;
