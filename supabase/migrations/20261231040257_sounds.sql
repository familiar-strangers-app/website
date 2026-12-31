-- Sounds (new look, ticket 104 part 3): whether the app plays a short sound when Done or Save is pressed, and which kind.
--
-- public.member_prefs, one row a member, holds both beside their column choices:
--   * sound_on: the switch. Empty means off, so it starts off for everyone and no row is touched here.
--   * sound_kind: '80s', 'jazzy' or 'funky'. Empty means jazzy, the one picked to start with.
-- The table has no grants and no policies: both are read and written only through the two functions, each of which knows
-- no member but the one signed in.
--   * my_sounds(): {"on", "kind"}, never empty.
--   * my_sounds_save(p_on, p_kind): saves what it's given and leaves the other as it was; answers as my_sounds() does.
--
-- When an account is deleted the whole row goes (private.former_member_rules), these with it. For an account on hold the
-- gate every API call passes refuses both.
-- Adds only. Safe to run twice. Test: tools/rollback_tests/sounds_checks.sql.

alter table public.member_prefs add column if not exists sound_on boolean;
alter table public.member_prefs add column if not exists sound_kind text
  constraint member_prefs_sound_kind_check check (sound_kind in ('80s', 'jazzy', 'funky'));
comment on column public.member_prefs.sound_on is 'Play sounds: a flourish on Done and Save. Null reads as off.';
comment on column public.member_prefs.sound_kind is 'Which kind of sound: 80s, jazzy or funky. Null reads as jazzy.';

create or replace function public.my_sounds() returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('on', coalesce(mp.sound_on, false), 'kind', coalesce(mp.sound_kind, 'jazzy'))
  from (select auth.uid() as id) u left join public.member_prefs mp on mp.id = u.id;
$$;

create or replace function public.my_sounds_save(p_on boolean default null, p_kind text default null) returns jsonb
language plpgsql security definer set search_path to '' as $$
declare uid uuid := auth.uid();
begin
  if uid is null or not private.is_member() then raise exception 'members only' using errcode = '42501'; end if;
  if p_kind is not null and p_kind not in ('80s', 'jazzy', 'funky') then raise exception 'no such kind of sound' using errcode = '22023'; end if;
  if p_on is not null or p_kind is not null then
    insert into public.member_prefs as mp (id, sound_on, sound_kind) values (uid, p_on, p_kind)
    on conflict (id) do update set sound_on = coalesce(excluded.sound_on, mp.sound_on),
      sound_kind = coalesce(excluded.sound_kind, mp.sound_kind), updated_at = now();
  end if;
  return public.my_sounds();
end $$;

revoke all on function public.my_sounds(), public.my_sounds_save(boolean, text) from public, anon;
grant execute on function public.my_sounds(), public.my_sounds_save(boolean, text) to authenticated;
