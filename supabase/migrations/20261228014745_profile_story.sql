-- Two answers for introductions (new look, ticket 82, first half): "What are you really good at?" and "How did you get
-- good at it?", each optional, at most 300 characters, each with a tick, "Show this on my profile later".
--
-- What it adds
--   * public.profile_story: at most one row per member, keyed by their profile. A table of its own, not columns on
--     profiles, because a connection (and anyone, for a listed member) can read those. Only the member reads and writes
--     their row; no connection, stranger or admin reads it. The app upserts it as it does profile_private.
--   * a trigger that trims both answers, stores an empty one as null, and keeps the time each tick was set by the
--     database's clock. Nothing shows or reads the ticks yet.
--   * intro_stories(a, b): the one other way to read the answers, for someone who could introduce those two people. It
--     never gives the ticks. Nothing calls it yet (new-look 83 will).
--
-- profiles.about, interests, host_interest and share_interest are not touched, moved or copied here.
-- Safe to run twice.

-- ---------- 1. the table ----------
create table if not exists public.profile_story (
  id uuid not null,
  good_at text,
  how_got_good text,
  good_at_show boolean not null default false,
  how_got_good_show boolean not null default false,
  good_at_show_at timestamptz,
  how_got_good_show_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint profile_story_pkey primary key (id),
  constraint profile_story_id_fkey foreign key (id) references public.profiles (id) on delete cascade,
  constraint profile_story_good_at_check check (char_length(good_at) between 1 and 300),
  constraint profile_story_how_got_good_check check (char_length(how_got_good) between 1 and 300)
);
comment on table public.profile_story is 'A member''s two answers for introductions. Read by the member, and through intro_stories() by someone who could introduce them. Never on profiles, whose read rule is wider.';
comment on column public.profile_story.good_at_show_at is 'When good_at_show was ticked, by the database''s clock (the trigger); null while it is off. Nothing reads it yet.';
comment on column public.profile_story.how_got_good_show_at is 'When how_got_good_show was ticked, by the database''s clock (the trigger); null while it is off. Nothing reads it yet.';

-- ---------- 2. what the database sets, whatever is sent ----------
-- Runs before the length checks, so 300 characters are counted after trimming. Trims spaces, tabs, line ends, the
-- no-break space and the full-width space a Japanese keyboard types.
create or replace function private.profile_story_set() returns trigger
language plpgsql set search_path to '' as $$
declare blank constant text := E' \t\n\r\f\u000b\u00a0\u3000';
begin
  new.good_at := nullif(btrim(new.good_at, blank), '');
  new.how_got_good := nullif(btrim(new.how_got_good, blank), '');
  new.good_at_show_at := case when new.good_at_show then now() end;
  new.how_got_good_show_at := case when new.how_got_good_show then now() end;
  if tg_op = 'UPDATE' then   -- a tick that stays on keeps its time
    if new.good_at_show and old.good_at_show then new.good_at_show_at := old.good_at_show_at; end if;
    if new.how_got_good_show and old.how_got_good_show then new.how_got_good_show_at := old.how_got_good_show_at; end if;
  end if;
  new.updated_at := now();
  return new;
end $$;
revoke all on function private.profile_story_set() from public, anon, authenticated;
drop trigger if exists profile_story_set on public.profile_story;
create trigger profile_story_set before insert or update on public.profile_story
  for each row execute function private.profile_story_set();

-- ---------- 3. only the member ----------
alter table public.profile_story enable row level security;
drop policy if exists "read own story" on public.profile_story;
create policy "read own story" on public.profile_story for select to authenticated
  using (id = (select auth.uid()));
drop policy if exists "add own story" on public.profile_story;
create policy "add own story" on public.profile_story for insert to authenticated
  with check (id = (select auth.uid()));
drop policy if exists "change own story" on public.profile_story;
create policy "change own story" on public.profile_story for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- No delete: an answer is emptied by saving it empty. id is updatable because the app's upsert sets every column it
-- sends (as on profile_private); the rule above keeps it the member's own.
revoke all on public.profile_story from public, anon, authenticated;
grant select (id, good_at, how_got_good, good_at_show, how_got_good_show, updated_at) on public.profile_story to authenticated;
grant insert (id, good_at, how_got_good, good_at_show, how_got_good_show) on public.profile_story to authenticated;
grant update (id, good_at, how_got_good, good_at_show, how_got_good_show) on public.profile_story to authenticated;

-- when an account is deleted (the profiles row stays, so the foreign key's own rule never runs)
insert into private.former_member_rules (tbl, col, action, why) values
  ('public.profile_story', 'id', 'delete', 'their two answers for introductions: theirs, they go with them')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 4. for someone introducing two people ----------
-- One row for each of the two, always both, with nulls where that person has written nothing. No rows, never an error,
-- unless the caller is connected to both, as introduce() asks. introduce() is kept from naming one person twice, or the
-- caller, by its table's check; a read has no such check, so it is asked here: without it, someone connected to one
-- person could name them twice and read their answers. Nobody going or gone, the caller included.
create or replace function public.intro_stories(p_a uuid, p_b uuid)
returns table (profile_id uuid, good_at text, how_got_good text)
language sql stable security definer set search_path = '' as $$
  select x.id, s.good_at, s.how_got_good
  from unnest(array[p_a, p_b]) with ordinality x (id, n)
  left join public.profile_story s on s.id = x.id
  where p_a <> p_b and p_a <> (select auth.uid()) and p_b <> (select auth.uid())
    and private.are_connected((select auth.uid()), p_a) and private.are_connected((select auth.uid()), p_b)
    and not exists (select 1 from public.profiles p where p.id in (p_a, p_b, (select auth.uid()))
                    and (p.deleting_at is not null or p.deleted_at is not null))
  order by x.n;
$$;
revoke all on function public.intro_stories(uuid, uuid) from public, anon;
grant execute on function public.intro_stories(uuid, uuid) to authenticated;
