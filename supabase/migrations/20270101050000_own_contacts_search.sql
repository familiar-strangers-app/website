-- Your own contacts come up by anything on their contact card (new look, ticket 111 part 1b, the database).
--
-- Two reads find the same contact from the same words: search_v2 (people, through private.sv_people) and my_contacts_table.
-- Their arguments, their grants and the keys of their answers are as they were. No row, near spelling or choice gains an
-- email address or a phone number.
--
-- What finds someone, beside what did, all of it in private.contact_hay:
--   * what the caller wrote about them: how they met, notes (the dated ones too), the Ext ID, tags, the events recorded as
--     where they met, and the names of the caller's own lists they are on. A business's list, for whoever is on its team,
--     finds the caller's own contacts on it (the Contacts table names those lists too).
--   * for someone the caller is connected to: every email, handle and number their page gives a connection, their LinkedIn,
--     their work emails with the business and the title, the teams they are on, and their other roles. What of it may be seen
--     is decided by the page's own reads: public.contact_emails() says who and which addresses, public.other_roles_of()
--     which roles. Whoever is not in contact_emails() (not connected, on hold, gone) gives nothing here.
--   * for a contact the caller typed in: their links too.
-- Contacts also matches what the row itself holds: whatever a column shows as typed (not the words the app makes: a kind's
-- label, a date).
-- Who can be found at all is as it was: private.sees_in_full in search, the member's own contacts in Contacts. A birthday
-- is not searched. Someone who isn't a connection is found by no address and no number that isn't in their row in Contacts.
--
-- Words: each one has to be found, in any of these. Part of one is enough. A phone number matches on its digits, however
-- either side is spaced: the words made of digits and + ( ) . - / are read as one number, without the zeros in front, from
-- three digits up.
--
-- Nothing is stored: all of it is worked out when asked, and only when there are words. Adds only. Safe to run twice.
-- Test: tools/rollback_tests/own_contacts_search_checks.sql.

-- the words read as a phone number: its digits as a pattern (null when there are too few), and the words that aren't part of it
create or replace function private.search_number(p_words text[], out num text, out rest text[])
language sql immutable set search_path = '' as $$
  select case when char_length(d.v) >= 3 then '%' || d.v || '%' end, d.others
  from (select ltrim(regexp_replace(coalesce(string_agg(w, '' order by o) filter (where w ~ '^%[-+().0-9/]+%$'), ''), '[^0-9]', '', 'g'), '0') as v,
               coalesce(array_agg(w order by o) filter (where w !~ '^%[-+().0-9/]+%$'), '{}') as others
        from unnest(p_words) with ordinality t(w, o)) d
$$;

-- every word is in the text; or the number is in the digits, and every other word in the text
create or replace function private.search_hit(p_txt text, p_digits text, p_words text[], p_num text, p_rest text[]) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(p_txt like all (p_words) or (p_digits like p_num and p_txt like all (p_rest)), false)
$$;

-- for whoever is signed in: each person they have something on, the text that finds them, and the digits of their numbers
create or replace function private.contact_hay() returns table (id uuid, txt text, digits text)
language sql stable security definer set search_path = '' as $$
  with me as materialized (select (select auth.uid()) as uid),
  card as materialized (select * from public.contact_emails()),
  way as materialized (   -- an email address is a text only; the rest of the ways to reach them are read as numbers too
    select c.id, e.value as v from card c, jsonb_each_text(case when jsonb_typeof(c.channels) = 'object' then c.channels else '{}'::jsonb end) e),
  mine as (   -- the caller's contacts, as Contacts lists them
    select case when c.requester = me.uid then c.addressee else c.requester end as id from public.connections c, me where me.uid in (c.requester, c.addressee)
    union select s.member from public.saved_contacts s, me where s.owner = me.uid and s.removed_at is null
    union select o.id from public.offline_contacts o, me where o.owner = me.uid),
  met as materialized (   -- the events the caller met people at, less any the caller can't see
    select e.id, private.search_norm(e.title, (select string_agg(t.value ->> 'title', ' ')
        from jsonb_each(case when jsonb_typeof(e.translations) = 'object' then e.translations else '{}'::jsonb end) t where jsonb_typeof(t.value) = 'object')) as txt
    from public.events e where e.id in (select m.event_id from public.met_at m, me where m.owner = me.uid) and private.can_see_event(e.id)),
  bit (id, txt) as (
    -- what the caller wrote
    select n.contact, s.txt from me join public.contact_notes n on n.owner = me.uid
      join private.search_text s on s.kind = 'note' and s.key = n.contact and s.owner = n.owner
    union all select o.id, s.txt from me join public.offline_contacts o on o.owner = me.uid
      join private.search_text s on s.kind = 'offline' and s.key = o.id and s.owner = o.owner
    union all select o.id, private.search_norm(l.value ->> 'label', l.value ->> 'url') from me join public.offline_contacts o on o.owner = me.uid,
      jsonb_array_elements(case when jsonb_typeof(o.links) = 'array' then o.links else '[]'::jsonb end) l
    union all select l.target, s.txt from me join public.conversation_links l on l.owner = me.uid and l.kind in ('member', 'offline')
      join private.search_text s on s.kind = 'conversation' and s.key = l.conversation_id and s.owner = l.owner
    union all select t.contact, private.search_norm(t.tag) from me join public.contact_tags t on t.owner = me.uid
    union all select coalesce(m.member_id, m.offline_id), coalesce(met.txt, private.search_norm(g.name)) from me join public.met_at m on m.owner = me.uid
      left join met on met.id = m.event_id left join public.my_log_events g on g.id = m.log_event_id and g.owner = me.uid
    union all select coalesce(gm.profile_id, gm.offline_id), private.search_norm(g.name) from me
      join public.lists g on (g.owner = me.uid and g.business_id is null) or (g.business_id is not null and private.is_business_staff(g.business_id))
      join public.list_members gm on gm.list_id = g.id
      where g.business_id is null or coalesce(gm.profile_id, gm.offline_id) in (select mine.id from mine)
    -- what a connection's page shows
    union all select c.id, private.search_norm(c.email, '@' || p.handle, p.linkedin) from card c join public.profiles p on p.id = c.id
    union all select way.id, private.search_norm('@' || ltrim(way.v, '@')) from way
    union all select c.id, private.search_norm(w.value ->> 'email', w.value ->> 'title', w.value ->> 'business', w.value ->> 'handle', x.business_typed)
      from card c, jsonb_array_elements(c.work_emails) w left join public.work_emails x on x.id = (w.value ->> 'id')::uuid
    union all select c.id, private.search_norm(b.name, bm.title) from card c join public.business_members bm on bm.profile_id = c.id join public.businesses b on b.id = bm.business_id
    union all select c.id, private.search_norm(r.value ->> 'name', (select string_agg(n.value, ' ')
        from jsonb_each_text(case when jsonb_typeof(r.value -> 'names') = 'object' then r.value -> 'names' else '{}'::jsonb end) n)) from card c, jsonb_array_elements(public.other_roles_of(c.id)) r
      where exists (select 1 from private.member_other_roles o where o.profile_id = c.id))
  select b.id, string_agg(b.txt, ' '), (select string_agg(regexp_replace(normalize(way.v, NFKC), '[^0-9]', '', 'g'), ' ') from way where way.id = b.id)
  from bit b where b.id is not null group by b.id
$$;
revoke all on function private.search_number(text[]), private.search_hit(text, text, text[], text, text[]), private.contact_hay() from public, anon, authenticated;

-- Each text is on one line and starts at its first word, so a function's indentation doesn't matter. It must be there
-- once, or this stops; every other line of each function stays as it is.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    array['private.sv_people(uuid,text[],jsonb,text)', 'with cand as (',
      'with nr as (select * from private.search_number(words)),
  hay as materialized (select h.* from private.contact_hay() h where cardinality(words) > 0),   -- the caller''s own contacts, by anything on their card
  cand as ('],
    array['private.sv_people(uuid,text[],jsonb,text)', 'from public.profiles p',
      'from public.profiles p cross join nr left join hay h on h.id = p.id'],
    array['private.sv_people(uuid,text[],jsonb,text)', 'private.member_hay(uid, p.id) like all (words)',
      'private.search_hit(concat_ws('' '', private.member_hay(uid, p.id), h.txt), h.digits, words, nr.num, nr.rest)'],
    array['private.sv_people(uuid,text[],jsonb,text)', 'from public.offline_contacts o',
      'from public.offline_contacts o cross join nr left join hay h on h.id = o.id'],
    array['private.sv_people(uuid,text[],jsonb,text)', 'private.offline_hay(uid, o.id) like all (words)',
      'private.search_hit(concat_ws('' '', private.offline_hay(uid, o.id), h.txt), h.digits, words, nr.num, nr.rest)'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'searched as (',
      'nr as (select * from private.search_number(words)),
  hay as materialized (select h.* from private.contact_hay() h where cardinality(words) > 0),   -- anything on their card, or written about them
  searched as ('],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'select * from people x',
      'select x.* from people x cross join nr left join hay h on h.id = x.id'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'or (case when x.gone then',
      'or private.search_hit(concat_ws('' '', h.txt, private.search_norm(x.email, x.phone, x.business, x.roles, x.city, x.how_met), case when x.gone then'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 's.key = x.id and s.owner = uid) end) like all (words)),',
      's.key = x.id and s.owner = uid) end), concat_ws('' '', h.digits, regexp_replace(x.phone, ''[^0-9]'', '''', ''g'')), words, nr.num, nr.rest)),']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;
