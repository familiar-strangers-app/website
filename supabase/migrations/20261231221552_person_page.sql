-- What a person's page reads and stores (new look, ticket 105 part 2, the database).
--
-- The words used here: Ann reads a page. Ben is the person it is about.
--
-- Stored
--   * The Ext ID: Ann's own number or code for Ben, from her other system. 1 to 100 characters, no spaces at either end,
--     null for none. It sits on Ann's own record of Ben: public.contact_notes.ext_id for a member, connected or not, and
--     public.offline_contacts.ext_id for someone who isn't on the app. Ann writes both straight, and those tables' own
--     rules say who reads and writes a row: only its owner. The app:
--       contact_notes: upsert {owner, contact, ext_id}, on conflict owner, contact (the rest of the row stays as it is)
--       offline_contacts: update {ext_id} by id
--     Her own search finds Ben by it, as it does by her notes. It goes where her notes go: with a typed-in contact, and
--     with her account; when Ben's account goes it stays, as what she wrote.
--
-- Calls, for signed-in members only
--   * boards_together(other): a row for each board both are on: id, slug, name, by name. Someone whose account is being
--     deleted is on none, as in each board's own list of people (board_members_list), and an archived board is left out.
--   * other_roles_of(other): Ben's roles besides the main one, in Ben's order: [{"role", "name", "names"}] as in my_roles().
--     [] when there are none, and for a reader who sees Ben's name only (private.sees_in_full).
--   * common_connections(other, how many): {"count", "people"}, the people connected to both, for a connection and for
--     anyone else on the app. Each one is Ann's own connection. Left out: whoever is on hold or leaving, and anyone with
--     a block between them and Ann. Nobody, for someone whose own account is being deleted.
--   * events_together(other): past events both were checked in at, newest first, whether or not either shows their name
--     on the guest list. Only for a connection, and only events Ann can see (private.can_see_event).
-- None of them says anything of a block or a hold: the answer about Ben is the same with one as without, but
-- for other_roles_of, which follows the profile, and events_together, which needs the connection.
--
-- Adds only. Safe to run twice. Test: tools/rollback_tests/person_page_checks.sql.

-- ---------- 1. the Ext ID ----------
alter table public.contact_notes add column if not exists ext_id text
  constraint contact_notes_ext_id_check check (length(ext_id) between 1 and 100 and ext_id = btrim(ext_id));
alter table public.offline_contacts add column if not exists ext_id text
  constraint offline_contacts_ext_id_check check (length(ext_id) between 1 and 100 and ext_id = btrim(ext_id));
grant select (ext_id), insert (ext_id), update (ext_id) on public.contact_notes to authenticated;
grant select (ext_id), insert (ext_id), update (ext_id) on public.offline_contacts to authenticated;
comment on column public.contact_notes.ext_id is 'The owner''s own number or code for this person, from another system. Only the owner reads or writes it.';
comment on column public.offline_contacts.ext_id is 'The owner''s own number or code for this person, from another system. Only the owner reads or writes it.';

insert into private.former_member_rules (tbl, col, action, why) values
  ('public.contact_notes', 'owner', 'delete', 'notes they wrote about others, and their own Ext IDs for them'),
  ('public.contact_notes', 'contact', 'keep', 'what someone else wrote about them, an Ext ID included (ticket 29)'),
  ('public.offline_contacts', 'owner', 'special', 'their typed-in contacts go, except one another person''s record points at (a guest list, a business contact, someone else''s list): kept with the name and email only, no Ext ID')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- Each text is on one line and starts at its first word, so a function's indentation doesn't matter. It must be there
-- once, or this stops; every other line of each function stays as it is.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    -- a typed-in contact that stays for someone else's record keeps the name and email only
    array['private.make_former_member(uuid)',
      'set company = null, roles = null, links = ''[]''::jsonb, notes = null',
      'set company = null, roles = null, links = ''[]''::jsonb, ext_id = null, notes = null'],
    -- found by it, in the owner's own search
    array['private.search_text_sync()',
      'private.search_norm(NEW.name, NEW.company, NEW.roles, NEW.email, NEW.notes)',
      'private.search_norm(NEW.name, NEW.company, NEW.roles, NEW.email, NEW.notes, NEW.ext_id)'],
    array['private.search_text_sync()',
      'private.search_norm(NEW.how_met, NEW.note)',
      'private.search_norm(NEW.how_met, NEW.note, NEW.ext_id)']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;
create or replace trigger search_text_sync after insert or delete or update of name, company, roles, email, notes, ext_id on public.offline_contacts
  for each row execute function private.search_text_sync();

-- ---------- 2. boards both are on ----------
create or replace function public.boards_together(p_other uuid) returns table (id uuid, slug text, name text)
language sql stable security definer set search_path = '' as $$
  select b.id, b.slug, b.name from public.boards b
  join public.board_members x on x.board_id = b.id and x.profile_id = (select auth.uid())
  join public.board_members y on y.board_id = b.id and y.profile_id = p_other
  join public.profiles p on p.id = y.profile_id and p.deleting_at is null
  where b.archived_at is null and p_other <> (select auth.uid()) and (select private.is_member())
  order by lower(b.name), b.id;
$$;

-- ---------- 3. other roles ----------
create or replace function public.other_roles_of(p_other uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(private.role_json(o.role_id, coalesce(o.words, i.name_en)) order by o.place, o.added_at, o.id), '[]'::jsonb)
  from private.member_other_roles o left join public.industry_roles i on i.id = o.role_id
  where o.profile_id = p_other and (select private.sees_in_full((select auth.uid()), p_other));
$$;

-- ---------- 4. people both know ----------
create or replace function public.common_connections(p_other uuid, p_lim int default 5)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare me uuid := (select auth.uid()); apart uuid[];
begin
  if me is null or p_other is null or p_other = me or not private.is_member()
     or not exists (select 1 from public.profiles p where p.id = p_other and p.deleting_at is null and p.deleted_at is null) then
    return jsonb_build_object('count', 0, 'people', '[]'::jsonb);
  end if;
  apart := private.blocks_of(me, false) || private.blockers_of(me);
  return (
    with mine as (
      select case when requester = me then addressee else requester end as id from public.connections
      where status = 'accepted' and (requester = me or addressee = me)),
    theirs as (
      select case when requester = p_other then addressee else requester end as id from public.connections
      where status = 'accepted' and (requester = p_other or addressee = p_other)),
    both_ as (
      select p.id, p.handle, p.first_name, p.last_name, p.aka, p.avatar_path, p.roles, p.city
      from mine join theirs using (id) join public.profiles p on p.id = mine.id and mine.id <> all (apart)
      where p.id not in (me, p_other) and p.deleting_at is null and not private.on_hold(p.id))
    select jsonb_build_object('count', (select count(*) from both_),
      'people', coalesce((select jsonb_agg(to_jsonb(b) order by b.first_name, b.last_name, b.id)
                          from (select * from both_ order by first_name, last_name, id limit greatest(1, least(coalesce(p_lim, 5), 500))) b), '[]'::jsonb)));
end $$;

-- ---------- 5. events both were checked in at ----------
create or replace function public.events_together(p_other uuid)
returns table (id uuid, title text, starts_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select e.id, e.title, e.starts_at from public.events e
  join public.rsvps a on a.event_id = e.id and a.profile_id = (select auth.uid()) and a.checked_in_at is not null
  join public.rsvps b on b.event_id = e.id and b.profile_id = p_other and b.checked_in_at is not null
  where private.are_connected((select auth.uid()), p_other) and e.starts_at < now() and private.can_see_event(e.id)
  order by e.starts_at desc;
$$;

-- ---------- 6. who may call them ----------
revoke all on function public.boards_together(uuid), public.other_roles_of(uuid), public.common_connections(uuid, int),
  public.events_together(uuid) from public, anon;
grant execute on function public.boards_together(uuid), public.other_roles_of(uuid), public.common_connections(uuid, int),
  public.events_together(uuid) to authenticated;
