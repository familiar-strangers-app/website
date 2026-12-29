-- A switch for each way to reach you, read by the card link (new look, ticket 91).
--
-- What it does
--   * profile_private.card_shows, what a member's card link shows, can hold a key for each way: instagram, signal,
--     whatsapp, telegram and linkedin, beside email, work_email and channels. It can also hold work_emails, an object
--     from a work email's id (lower-case text) to true or false. It is jsonb: no new column, no new grant, and no row
--     is updated here.
--   * private.card_json reads them:
--       - a way's own key wins when it is there. Without it, the four channels follow channels, and show when that is
--         missing too; LinkedIn shows.
--       - a work card shows its address when its own entry in work_emails is true. Once there is a work_emails object, a
--         work email with no entry in it is off. Without the object the card follows work_email, and is off when that is
--         missing too. The personal card never carries a work email.
--       - a value that isn't true or false counts as a key that isn't there, and a work_emails that isn't an object
--         counts as no object. Whatever the row holds, the card opens.
--     The answer keeps its shape: channels is an object holding only the ways that show, linkedin and work_email are a
--     string or null.
--   * a member's update to card_shows merges: keys the new value doesn't carry are kept from the old one, so a page that
--     knows only some of the keys keeps the rest. One level deep: work_emails is replaced whole by the one sent. Only
--     an update by a member (authenticated or anon) merges; the owner of the database and functions that run as it write
--     plainly, so a migration can still take a key away. When either value isn't an object, the new one is stored as sent.
--
-- This is only about who opens a card link. What the people you're connected to see (contact_emails) doesn't read it.
-- Safe to run twice.

-- ---------- 1. what a card link shows ----------
create or replace function private.card_json(c public.cards)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare r record; f record; shows jsonb; faces jsonb; chans jsonb; work_on boolean;
begin
  if c.id is null then return null; end if;
  select p.*, u.email as login_email, pp.channels, pp.card_shows into r
  from public.profiles p left join public.profile_private pp on pp.id = p.id join auth.users u on u.id = p.id
  where p.id = c.profile_id;
  if not found then return null; end if;
  select w.id, w.email, w.title, b.name, b.handle, b.description, coalesce(b.logo_path, pb.logo_path) as logo_path into f
  from public.work_emails w left join public.businesses b on b.id = w.business_id left join public.businesses pb on pb.id = b.parent_id
  where c.kind = 'work' and w.id = c.work_email_id;
  -- only the entries that are true or false, so no cast below can fail
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) into shows
  from jsonb_each(case when jsonb_typeof(r.card_shows) = 'object' then r.card_shows else '{}'::jsonb end) e
  where jsonb_typeof(e.value) = 'boolean';
  if f.id is not null then
    faces := case when jsonb_typeof(r.card_shows) = 'object' then r.card_shows -> 'work_emails' end;
    if jsonb_typeof(faces) = 'object' then
      work_on := faces -> f.id::text is not distinct from 'true'::jsonb;   -- no entry, or not true or false: off
    else
      work_on := coalesce((shows ->> 'work_email')::boolean, false);
    end if;
  end if;
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) into chans
  from jsonb_each(case when jsonb_typeof(r.channels) = 'object' then r.channels else '{}'::jsonb end) e
  where e.key in ('instagram', 'signal', 'whatsapp', 'telegram')
    and coalesce((shows ->> e.key)::boolean, (shows ->> 'channels')::boolean, true);
  return jsonb_build_object(
    'handle', r.handle, 'aka', r.aka, 'first_name', r.first_name, 'last_name', r.last_name, 'city', r.city,
    'roles', case when f.id is not null then coalesce(f.title, r.roles) else r.roles end,
    'company', case when f.id is not null then f.name else r.company end,
    'linkedin', case when coalesce((shows ->> 'linkedin')::boolean, true) then r.linkedin end,
    'avatar_path', case when r.card_photo then r.avatar_path end,
    'email', case when f.id is null and coalesce((shows ->> 'email')::boolean, false) then r.login_email end,
    'work_email', case when work_on then f.email end,
    'channels', chans,
    'face', case when f.id is not null then jsonb_build_object('id', f.id, 'name', f.name, 'handle', f.handle, 'logo_path', f.logo_path, 'description', left(f.description, 280)) end);
end $$;
revoke all on function private.card_json(public.cards) from public, anon, authenticated;

-- ---------- 2. a member's update keeps the keys it doesn't carry ----------
-- Runs as whoever wrote: a member's update merges, anyone else's is stored as sent.
create or replace function private.card_shows_keep_keys() returns trigger
language plpgsql security invoker set search_path to '' as $$
begin
  if current_user in ('authenticated', 'anon') and jsonb_typeof(old.card_shows) = 'object' and jsonb_typeof(new.card_shows) = 'object' then
    new.card_shows := old.card_shows || new.card_shows;
  end if;
  return new;
end $$;
revoke all on function private.card_shows_keep_keys() from public, anon, authenticated;
create or replace trigger profile_private_card_shows_keep before update on public.profile_private
  for each row execute function private.card_shows_keep_keys();
