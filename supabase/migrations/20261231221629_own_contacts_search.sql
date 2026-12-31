-- Your own contacts come up by anything on their contact card (new look, ticket 111 part 1b, the database).
--
-- Two reads find the same contact from the same words: search_v2 (people, through private.sv_people) and my_contacts_table.
-- Their arguments and grants are as they were. No row, near spelling or choice gains an email address or a phone number.
-- One key is new, on each person's row in both: found_by, the name of the field the words were found in, never what is in it.
--   null        nothing was typed, or the person's name has every word
--   otherwise   the field that holds the first word the name doesn't have. In two fields, the first in this order:
--               handle, aka, email, phone, instagram, telegram, signal, linkedin, link, role, business, city, ext_id, list,
--               tag, met (how they met, or the event), note. role takes in a title at a business.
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
-- three digits up. One stored without its country's code is found with it, from seven digits up.
--
-- contact_emails() starts from the caller's own connections; its answer is as it was.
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

-- a typed number against someone's stored ones (digits, a space between two): it is in one of them; or it ends with one, its
-- zeros in front left out, that has seven digits or more, so 021 555 1234 is found by +64 21 555 1234
create or replace function private.number_hit(p_digits text, p_num text) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce((select bool_or(d like p_num or (char_length(ltrim(d, '0')) >= 7 and right(btrim(p_num, '%'), char_length(ltrim(d, '0'))) = ltrim(d, '0')))
    from unnest(string_to_array(p_digits, ' ')) d), false)
$$;

-- every word is in the text; or the number is one of theirs, and every other word in the text
create or replace function private.search_hit(p_txt text, p_digits text, p_words text[], p_num text, p_rest text[]) returns boolean
language sql immutable set search_path = '' as $$
  select coalesce(p_txt like all (p_words) or (p_num is not null and p_txt like all (p_rest) and private.number_hit(p_digits, p_num)), false)
$$;

-- fields as search_field reads them, [[name, text], ...], from name, text, name, text ...
create or replace function private.search_fields(variadic p text[]) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_array(p[i], private.search_norm(p[i + 1])) order by i), '[]'::jsonb) from generate_series(1, cardinality(p), 2) i where p[i + 1] is not null
$$;

-- which field found someone the words found: see found_by at the top
create or replace function private.search_field(p_words text[], p_num text, p_name text, p_digits text, p_fields jsonb) returns text
language sql immutable set search_path = '' as $$
  select case when x.w is null then null
    when x.w ~ '^%[-+().0-9/]+%$' and private.number_hit(p_digits, p_num) then 'phone'
    -- what is left over when none has it is the company or team of someone the caller isn't connected to
    else coalesce((select f.value ->> 0 from jsonb_array_elements(p_fields) f where f.value ->> 1 like x.w
      order by array_position(array['handle', 'aka', 'email', 'phone', 'instagram', 'telegram', 'signal', 'linkedin', 'link', 'role', 'business', 'city', 'ext_id', 'list', 'tag', 'met', 'note'], f.value ->> 0) limit 1), 'business') end
  from (select (select t.w from unnest(p_words) with ordinality t(w, o) where private.search_norm(p_name) not like t.w order by t.o limit 1) as w) x
$$;

-- for whoever is signed in: each person they have something on, the text that finds them, the digits of their numbers, and
-- the same text by field
create or replace function private.contact_hay() returns table (id uuid, txt text, digits text, fields jsonb)
language sql stable security definer set search_path = '' as $$
  with me as materialized (select (select auth.uid()) as uid),
  card as materialized (select * from public.contact_emails()),
  -- the ways to reach them. WhatsApp and Signal hold a number or a username: a number is one with a digit and no letter, @ or _
  way as materialized (
    select v.id, case when v.key in ('instagram', 'telegram', 'signal') then v.key when v.key = 'whatsapp' and v.num then 'phone' else 'link' end as field, v.v, v.num
    from (select c.id, e.key, e.value as v, e.key in ('whatsapp', 'signal') and normalize(e.value, NFKC) ~ '[0-9]' and normalize(e.value, NFKC) !~ '[[:alpha:]@_]' as num
          from card c, jsonb_each_text(case when jsonb_typeof(c.channels) = 'object' then c.channels else '{}'::jsonb end) e) v),
  -- where they work, as member_work gives it to their page (asked for each contact it is too slow): the page's name, and the
  -- typed one only while no page is linked
  work as materialized (
    select c.id, w.value ->> 'email' as email, w.value ->> 'title' as title, case when x.business_id is null then x.business_typed else w.value ->> 'business' end as name
    from card c cross join lateral jsonb_array_elements(c.work_emails) w left join public.work_emails x on x.id = (w.value ->> 'id')::uuid),
  mine as (   -- the caller's contacts, as Contacts lists them
    select case when c.requester = me.uid then c.addressee else c.requester end as id from public.connections c, me where me.uid in (c.requester, c.addressee)
    union select s.member from public.saved_contacts s, me where s.owner = me.uid and s.removed_at is null
    union select o.id from public.offline_contacts o, me where o.owner = me.uid),
  met as materialized (   -- the events the caller met people at, less any the caller can't see
    select e.id, private.search_norm(e.title, (select string_agg(t.value ->> 'title', ' ')
        from jsonb_each(case when jsonb_typeof(e.translations) = 'object' then e.translations else '{}'::jsonb end) t where jsonb_typeof(t.value) = 'object')) as txt
    from public.events e where e.id in (select m.event_id from public.met_at m, me where m.owner = me.uid) and private.can_see_event(e.id)),
  bits (id, field, txt) as (
    -- what the caller wrote
    select n.contact, v.field, private.search_norm(v.t) from me join public.contact_notes n on n.owner = me.uid,
      lateral (values ('met', n.how_met), ('note', n.note), ('ext_id', n.ext_id)) v(field, t) where v.t is not null
    union all select o.id, v.field, private.search_norm(v.t) from me join public.offline_contacts o on o.owner = me.uid,
      lateral (values ('business', o.company), ('role', o.roles), ('email', o.email), ('note', o.notes), ('ext_id', o.ext_id)) v(field, t) where v.t is not null
    union all select o.id, 'link', private.search_norm(l.value ->> 'label', l.value ->> 'url') from me join public.offline_contacts o on o.owner = me.uid,
      jsonb_array_elements(case when jsonb_typeof(o.links) = 'array' then o.links else '[]'::jsonb end) l
    union all select l.target, 'note', s.txt from me join public.conversation_links l on l.owner = me.uid and l.kind in ('member', 'offline')
      join private.search_text s on s.kind = 'conversation' and s.key = l.conversation_id and s.owner = l.owner
    union all select t.contact, 'tag', private.search_norm(t.tag) from me join public.contact_tags t on t.owner = me.uid
    union all select coalesce(m.member_id, m.offline_id), 'met', coalesce(met.txt, private.search_norm(g.name)) from me join public.met_at m on m.owner = me.uid
      left join met on met.id = m.event_id left join public.my_log_events g on g.id = m.log_event_id and g.owner = me.uid
    union all select coalesce(gm.profile_id, gm.offline_id), 'list', private.search_norm(g.name) from me
      join public.lists g on g.owner = me.uid and g.business_id is null join public.list_members gm on gm.list_id = g.id
    union all select coalesce(gm.profile_id, gm.offline_id), 'list', private.search_norm(g.name) from me join public.business_members bm on bm.profile_id = me.uid
      join public.lists g on g.business_id = bm.business_id and private.is_business_staff(g.business_id) join public.list_members gm on gm.list_id = g.id
      where coalesce(gm.profile_id, gm.offline_id) in (select mine.id from mine)
    -- what a connection's page shows
    union all select c.id, v.field, private.search_norm(v.t) from card c join public.profiles p on p.id = c.id,
      lateral (values ('email', c.email), ('handle', '@' || p.handle), ('linkedin', p.linkedin)) v(field, t) where v.t is not null
    union all select way.id, way.field, private.search_norm('@' || ltrim(way.v, '@')) from way where way.v is not null
    union all select work.id, v.field, private.search_norm(v.t) from work, lateral (values ('email', work.email), ('business', work.name), ('role', work.title)) v(field, t) where v.t is not null
    -- a team; the database keeps what they do there the same as on a work email with that business
    union all select c.id, v.field, private.search_norm(v.t) from card c join public.business_members bm on bm.profile_id = c.id join public.businesses b on b.id = bm.business_id,
      lateral (values ('business', b.name), ('role', bm.title)) v(field, t) where v.t is not null
    union all select c.id, 'role', private.search_norm(r.value ->> 'name', (select string_agg(n.value, ' ')
        from jsonb_each_text(case when jsonb_typeof(r.value -> 'names') = 'object' then r.value -> 'names' else '{}'::jsonb end) n)) from card c, jsonb_array_elements(public.other_roles_of(c.id)) r
      where exists (select 1 from private.member_other_roles o where o.profile_id = c.id))
  select b.id, string_agg(b.txt, ' '), (select string_agg(regexp_replace(normalize(way.v, NFKC), '[^0-9]', '', 'g'), ' ') from way where way.id = b.id and way.num),
    jsonb_agg(jsonb_build_array(b.field, b.txt))
  from bits b where b.id is not null group by b.id
$$;
revoke all on function private.search_number(text[]), private.number_hit(text, text),
  private.search_hit(text, text, text[], text, text[]), private.contact_hay(), private.search_fields(text[]),
  private.search_field(text[], text, text, text, jsonb) from public, anon, authenticated;

-- Each text is on one line and starts at its first word, so a function's indentation doesn't matter. It must be there
-- once, or this stops; every other line of each function stays as it is.
do $patch$
declare f text; p text[]; d text;
begin
  foreach f in array array['public.contact_emails()', 'private.sv_people(uuid,text[],jsonb,text)', 'public.my_contacts_table(text,text,jsonb,text,text,integer,integer)'] loop
  d := pg_get_functiondef(f::regprocedure);
  foreach p slice 1 in array array[
    -- the same answer, read from the caller's own connections instead of asking about every profile
    array['public.contact_emails()', 'from public.profiles p join auth.users u on u.id = p.id',
      'from (select case when c.requester = (select auth.uid()) then c.addressee else c.requester end as id from public.connections c
        where c.status = ''accepted'' and (c.requester = (select auth.uid()) or c.addressee = (select auth.uid()))) mine
  join public.profiles p on p.id = mine.id join auth.users u on u.id = p.id'],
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
    array['private.sv_people(uuid,text[],jsonb,text)', 'from kept k', 'from kept k cross join nr left join hay h on h.id = k.id'],
    array['private.sv_people(uuid,text[],jsonb,text)', '''last_talk'', k.last_talk, ''handle'', p.handle, ''avatar_path'', p.avatar_path,',
      '''found_by'', case when cardinality(words) > 0 then private.search_field(words, nr.num, k.title, h.digits,
        private.search_fields(''handle'', ''@'' || p.handle, ''aka'', p.aka, ''role'', p.roles, ''business'', p.company, ''city'', p.city,
          ''role'', (select string_agg(w.title, '' '') from (select we.title from public.work_emails we where we.profile_id = p.id union all select bm.title from public.business_members bm where bm.profile_id = p.id) w))
        || coalesce(h.fields, ''[]''::jsonb)) end,
      ''last_talk'', k.last_talk, ''handle'', p.handle, ''avatar_path'', p.avatar_path,'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', '''no_longer_on_app'', x.gone,',
      '''no_longer_on_app'', x.gone,
        ''found_by'', case when cardinality(words) > 0 then (select private.search_field(words, nr.num, x.name, h.digits,
            private.search_fields(''handle'', ''@'' || x.handle, ''aka'', x.aka, ''email'', x.email, ''role'', x.roles, ''business'', x.business, ''city'', x.city, ''met'', x.how_met)
            || coalesce(h.fields, ''[]''::jsonb)) from nr left join hay h on h.id = x.id) end,'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'searched as (',
      'nr as (select * from private.search_number(words)),
  hay as materialized (select h.* from private.contact_hay() h where cardinality(words) > 0),   -- anything on their card, or written about them
  searched as ('],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'select * from people x',
      'select x.* from people x cross join nr left join hay h on h.id = x.id'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'or (case when x.gone then',
      'or private.search_hit(concat_ws('' '', h.txt, private.search_norm(x.email, x.phone, x.business, x.roles, x.city, x.how_met), case when x.gone then'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 's.key = x.id and s.owner = uid) end) like all (words)),',
      's.key = x.id and s.owner = uid) end), h.digits, words, nr.num, nr.rest)),']
  ] loop
    if p[1] <> f or position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    d := replace(d, p[2], p[3]);
  end loop;
  execute d;   -- all of a function's changes at once
  end loop;
end $patch$;
