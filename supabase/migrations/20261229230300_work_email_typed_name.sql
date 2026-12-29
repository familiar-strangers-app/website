-- A work email keeps its business name as typed (new look, ticket 93).
--
-- What it does
--   * public.work_emails and public.work_email_requests hold a business name in plain words, business_typed: 1 to 120
--     characters with nothing blank at either end, or null. Blank is what the browser's trim() takes off: spaces of every
--     width (the non-breaking one too), tabs and line breaks. No business page is made from it. It is kept when a page is linked
--     too, so the row has words if the page later goes; while a page is linked, the page's name is what shows.
--   * public.work_email_name_set(p_request, p_name) sets or clears the name on the caller's own waiting request.
--     public.work_email_confirm copies it into the row it makes. A changed address (replaces) and an address that is
--     already there copy nothing. On a confirmed work email the name is the member's own update, as the role is.
--   * public.work_emails.said_no_to holds the ids of the pages the member has said no to for that work email, 50 at most.
--   * private.card_json: a work card whose work email has no page sends the typed name as company, and face is null.
--     Everything else is as 20261229230200_card_way_switches.sql has it.
--   * public.member_work sends the typed name as name when there is no page. The columns it returns are the same.
--   * public.work_email_links: each time a work email and a business page are linked or unlinked, written by a trigger.
--     It holds ids, what happened, how and when; never the name or the address. Nobody changes or deletes a row.
--   * private.make_former_member empties both new columns on the work emails it keeps.
--
-- Links made before this get no history. Safe to run twice.

-- ---------- 1. the columns ----------
alter table public.work_emails add column if not exists business_typed text;
alter table public.work_emails add column if not exists said_no_to uuid[];
alter table public.work_email_requests add column if not exists business_typed text;

-- the same blank characters in both checks and in work_email_name_set, so a name that was saved can always be copied
alter table public.work_emails drop constraint if exists work_emails_business_typed_check;
alter table public.work_emails add constraint work_emails_business_typed_check
  check (business_typed is null or (length(business_typed) between 1 and 120 and business_typed = btrim(business_typed,
    E'\t\n\u000b\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff')));
alter table public.work_email_requests drop constraint if exists work_email_requests_business_typed_check;
alter table public.work_email_requests add constraint work_email_requests_business_typed_check
  check (business_typed is null or (length(business_typed) between 1 and 120 and business_typed = btrim(business_typed,
    E'\t\n\u000b\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff')));
alter table public.work_emails drop constraint if exists work_emails_said_no_to_check;
alter table public.work_emails add constraint work_emails_said_no_to_check
  check (said_no_to is null or cardinality(said_no_to) <= 50);

grant select (business_typed, said_no_to) on public.work_emails to authenticated;
grant update (business_typed, said_no_to) on public.work_emails to authenticated;
grant select (business_typed) on public.work_email_requests to authenticated;

comment on column public.work_emails.business_typed is 'The business''s name as the member typed it. Shows only while no page is linked.';
comment on column public.work_emails.said_no_to is 'Business pages the member said this work email is not at.';
comment on column public.work_email_requests.business_typed is 'The business''s name as typed, copied to the work email when it is confirmed.';

-- ---------- 2. the name on a waiting address ----------
-- { status: 'saved' }, or { status: 'gone' } when the request was confirmed or withdrawn meanwhile
create or replace function public.work_email_name_set(p_request uuid, p_name text) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); nm text; q record;
  blank constant text := E'\t\n\u000b\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff';
begin
  if uid is null or not exists (select 1 from public.profiles p where p.id = uid and p.deleting_at is null and not coalesce(p.backoffice, false)) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  select r.id, r.confirmed_at, r.withdrawn_at into q from public.work_email_requests r
  where r.id = p_request and r.profile_id = uid for update;
  if q.id is null then raise exception 'not allowed' using errcode = '42501'; end if;
  if q.confirmed_at is not null or q.withdrawn_at is not null then return jsonb_build_object('status', 'gone'); end if;
  nm := nullif(btrim(coalesce(p_name, ''), blank), '');
  if length(nm) > 120 then raise exception 'name too long' using errcode = '22001'; end if;
  update public.work_email_requests set business_typed = nm where id = q.id;
  return jsonb_build_object('status', 'saved');
end $$;
revoke all on function public.work_email_name_set(uuid, text) from public, anon, authenticated;
grant execute on function public.work_email_name_set(uuid, text) to authenticated;

-- The link in the message, opened signed in: as 20261213033346_work_email_confirm.sql makes it, and the row it makes
-- takes the typed name.
create or replace function public.work_email_confirm(p_token uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); m record; q record; wid uuid; owner uuid;
  dead constant jsonb := '{"status": "dead"}';
begin
  if uid is null then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into m from public.work_email_messages where token = p_token for update;
  if m.token is null or m.held or m.used_at is not null or m.expires_at <= now() then return dead; end if;
  select * into q from public.work_email_requests where id = m.request_id for update;
  if q.profile_id is distinct from uid then return dead; end if;   -- someone else's link: left for its owner
  if q.confirmed_at is not null or q.withdrawn_at is not null
     or not exists (select 1 from public.profiles p where p.id = uid and p.deleting_at is null) then return dead; end if;
  perform pg_advisory_xact_lock(hashtextextended('work_email_addr:' || q.email, 0));
  owner := private.address_member(q.email);
  if owner is not null and owner <> uid then
    update public.work_email_messages set used_at = now() where token = p_token;   -- the request stays waiting
    return dead;
  end if;
  select w.id into wid from public.work_emails w where w.profile_id = uid and lower(w.email) = q.email;
  if wid is null and q.replaces is not null then
    update public.work_emails set email = q.email, confirmed_at = now(), confirmed_how = 'link'
    where id = q.replaces and profile_id = uid returning id into wid;
  end if;
  if wid is null then
    insert into public.work_emails (profile_id, email, business_id, business_typed, title, position, confirmed_at, confirmed_how)
    values (uid, q.email, q.business_id, q.business_typed, q.title, q.position, now(), 'link') returning id into wid;
  end if;
  update public.work_email_requests set confirmed_at = now(), work_email_id = wid where id = q.id;
  update public.work_email_messages set used_at = now() where request_id = q.id and used_at is null;
  -- the stops pressed on this address are now the member's own, as for a sign-in address
  update public.guest_email_stops set carried_at = null where email = q.email;
  perform private.carry_guest_stops(uid);
  return jsonb_build_object('status', 'confirmed', 'email', q.email, 'id', wid);
end $$;
revoke all on function public.work_email_confirm(uuid) from public, anon, authenticated;
grant execute on function public.work_email_confirm(uuid) to authenticated;

-- ---------- 3. the record of a link ----------
create table if not exists public.work_email_links (
  id bigint generated always as identity primary key,          -- the order things happened in; two rows can share a time
  profile_id uuid not null references public.profiles(id),     -- whose work email
  work_email_id uuid not null,                                 -- no foreign keys on these two: the record outlives them
  business_id uuid not null,
  action text not null,
  how text not null,
  typed_first boolean,                                         -- linked: it had a typed name and no page just before
  created_at timestamptz not null default now(),
  constraint work_email_links_action_check check (action in ('linked', 'unlinked')),
  constraint work_email_links_how_check check (how in ('confirm', 'update', 'email_removed', 'page_removed', 'other'))
);
create index if not exists work_email_links_profile_idx on public.work_email_links (profile_id);
alter table public.work_email_links enable row level security;
revoke all on public.work_email_links from public, anon, authenticated;
drop policy if exists "see own work email links" on public.work_email_links;
create policy "see own work email links" on public.work_email_links for select to authenticated
  using (profile_id = (select auth.uid()));
grant select (id, profile_id, work_email_id, business_id, action, how, typed_first, created_at)
  on public.work_email_links to authenticated;
comment on table public.work_email_links is 'Each time a work email and a business page were linked or unlinked: written once by the database, never changed or deleted.';

insert into private.former_member_rules (tbl, col, action, why) values
  ('public.work_email_links', 'profile_id', 'keep', 'when a work email and a business page were linked or unlinked: ids only')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- nobody changes or deletes one
create or replace function private.work_email_link_kept() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  raise exception 'the record of a link is never changed' using errcode = '42501';
end $$;
revoke all on function private.work_email_link_kept() from public, anon, authenticated;
drop trigger if exists work_email_links_kept on public.work_email_links;
create trigger work_email_links_kept before update or delete on public.work_email_links
  for each row execute function private.work_email_link_kept();

-- How it knows how: a linked page can only be missing when it was just deleted (the foreign key empties business_id), so
-- that is asked first. Otherwise a change with the owner signed in is the owner's, and one without is made by hand.
create or replace function private.work_email_link_write() returns trigger
language plpgsql security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); mine boolean;
begin
  if tg_op = 'INSERT' then
    if new.business_id is not null then
      insert into public.work_email_links (profile_id, work_email_id, business_id, action, how)
      values (new.profile_id, new.id, new.business_id, 'linked',
              case when new.confirmed_how = 'link' and uid is not distinct from new.profile_id then 'confirm' else 'other' end);
    end if;
    return null;
  end if;
  mine := uid is not distinct from old.profile_id;
  if tg_op = 'DELETE' then
    if old.business_id is not null then
      insert into public.work_email_links (profile_id, work_email_id, business_id, action, how)
      values (old.profile_id, old.id, old.business_id, 'unlinked', case when mine then 'email_removed' else 'other' end);
    end if;
    return null;
  end if;
  if new.business_id is not distinct from old.business_id then return null; end if;   -- the app sends it on every save
  if old.business_id is not null then
    insert into public.work_email_links (profile_id, work_email_id, business_id, action, how)
    values (old.profile_id, old.id, old.business_id, 'unlinked',
            case when new.business_id is null and not exists (select 1 from public.businesses b where b.id = old.business_id) then 'page_removed'
                 when mine then 'update' else 'other' end);
  end if;
  if new.business_id is not null then
    insert into public.work_email_links (profile_id, work_email_id, business_id, action, how, typed_first)
    values (new.profile_id, new.id, new.business_id, 'linked', case when mine then 'update' else 'other' end,
            case when old.business_id is null and old.business_typed is not null then true end);
  end if;
  return null;
end $$;
revoke all on function private.work_email_link_write() from public, anon, authenticated;
drop trigger if exists work_email_link_write on public.work_emails;
create trigger work_email_link_write after insert or update of business_id or delete on public.work_emails
  for each row execute function private.work_email_link_write();

-- ---------- 4. what a card link shows ----------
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
  select w.id, w.email, w.title, w.business_typed, b.id as page, b.name, b.handle, b.description, coalesce(b.logo_path, pb.logo_path) as logo_path into f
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
    'company', case when f.id is null then r.company when f.page is null then f.business_typed else f.name end,
    'linkedin', case when coalesce((shows ->> 'linkedin')::boolean, true) then r.linkedin end,
    'avatar_path', case when r.card_photo then r.avatar_path end,
    'email', case when f.id is null and coalesce((shows ->> 'email')::boolean, false) then r.login_email end,
    'work_email', case when work_on then f.email end,
    'channels', chans,
    'face', case when f.page is not null then jsonb_build_object('id', f.id, 'name', f.name, 'handle', f.handle, 'logo_path', f.logo_path, 'description', left(f.description, 280)) end);
end $$;
revoke all on function private.card_json(public.cards) from public, anon, authenticated;

-- ---------- 5. another member's work emails, on their page in the app ----------
create or replace function public.member_work(p_profile uuid)
 returns table(id uuid, business_id uuid, name text, handle text, logo_path text, title text)
 language sql stable security definer set search_path to 'public'
as $function$
  select w.id, b.id, case when b.id is null then w.business_typed else b.name end, b.handle, coalesce(b.logo_path, pb.logo_path), w.title
  from work_emails w
  left join businesses b on b.id = w.business_id
  left join businesses pb on pb.id = b.parent_id
  where w.profile_id = p_profile and private.is_member()
  order by w.position, w.created_at;
$function$;
revoke all on function public.member_work(uuid) from public, anon;
grant execute on function public.member_work(uuid) to authenticated;

-- ---------- 6. a former member's work emails keep neither ----------
-- make_former_member has been patched in place since it was made, so it is patched in place again. The line that empties
-- the address and the role must occur once, or this stops.
do $patch$
declare d text := pg_get_functiondef('private.make_former_member(uuid)'::regprocedure);
  anchor text := '''@former.invalid'', title = null';
begin
  if position('business_typed = null' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'make_former_member: its work emails were not found once'; end if;
    execute replace(d, anchor, anchor || ', business_typed = null, said_no_to = null');
  end if;
end $patch$;

-- ---------- 7. link_health() knows a work card with no page ----------
-- Such a card has no face, so its three tests of a work card now ask three things: the link opens, the card it finds is
-- that work email's, and the answer's face is that work email's when it has a page and null when it hasn't. Patched in
-- place, as earlier files patched it: each test must occur once, or this stops. The counts and the cache are as they were.
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
  page text := '(select w.id::text from work_emails w where w.id = r.work_email_id and w.business_id is not null)';
  was text[] := array[
    '(r.kind = ''work'' and c->''face''->>''id'' is distinct from r.work_email_id::text) then',
    'if r.legacy_ok and (c is null or (r.kind = ''work'' and c->''face''->>''id'' is distinct from r.work_email_id::text)) then',
    'if (public_card(ha, wcode, null)->''face''->>''id'') is distinct from fa::text then'];
  now_is text[] := array[
    '(r.kind = ''work'' and ((private.resolve_card(r.code, null)).work_email_id is distinct from r.work_email_id or c->''face''->>''id'' is distinct from ' || page || ')) then',
    'if r.legacy_ok and (c is null or (r.kind = ''work'' and ((private.resolve_card(r.card_token, r.work_email_id)).work_email_id is distinct from r.work_email_id or c->''face''->>''id'' is distinct from ' || page || '))) then',
    'c := public_card(ha, wcode, null);
    if c is null or c->''face'' <> ''null''::jsonb or (private.resolve_card(wcode, null)).work_email_id is distinct from fa then'];
begin
  if position('(private.resolve_card(wcode, null)).work_email_id' in d) = 0 then
    for i in 1..3 loop
      if (length(d) - length(replace(d, was[i], ''))) / length(was[i]) <> 1 then raise exception 'link_health: its test % of a work card was not found once', i; end if;
      d := replace(d, was[i], now_is[i]);
    end loop;
    execute d;
  end if;
end $patch$;
