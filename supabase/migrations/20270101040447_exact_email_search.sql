-- Finding someone by their exact email address, the words that say why a person came up, and birthdays (new look, ticket 111
-- part 1c, the database).
--
-- 1. public.member_by_email(email), for signed-in members: one whole address in, one of four answers out
--      {"state": "again"}     a new address today: the try is written down. Ask the same again at once for the answer
--      {"state": "found", "person": {"id", "handle", "name", "avatar_path"}}
--      {"state": "nobody"}
--      {"state": "limit"}     the day's 20 different addresses are used up; the same whatever the address
--    A new address takes two calls. The first only counts it, and says the same whatever the address, without looking; the second
--    answers, and counts nothing. An answer never comes in the transaction that counted a try, so nothing that undoes a request
--    after its answer can undo the try that paid for it.
--    Found: the address is someone's sign-in email or a work email they proved is theirs (work_emails.confirmed_how 'link'; one
--    kept from before there was a check, or written by hand, doesn't count), and their "Find me by email" lets it
--    (private.found_by_email). Never someone under 18, on hold, being deleted or gone, the office account, a block between the
--    two either way, or the caller. Each of those is "nobody", as is an address nobody has: every question is asked every
--    time, about the caller when the address is nobody's, and only then is there one answer. It never says which address.
--    Of two people with one address, it is the one who signs in with it; a proved work email has one owner (work_emails_one_owner).
--    One of the caller's own connections answers by the same rule. The caller's own search finds them by any address they see.
--    Something that isn't one whole address is "nobody", and no try.
--    find_member is as it was.
--
--    The day's limit: each different address is one try, found or not. The same one again that day isn't another, and still gets
--    its answer once the 20 are used. A day is Pacific/Auckland's (private.app_day). private.email_lookups holds a row for each
--    member and day, with a hash for each address made with a salt of that row's own, so no address is kept and two members' or
--    two days' rows can't be compared. The row is locked while it is read and added to, so two calls at once count as two.
--    No member reads it. Rows from before today go with the job email-tries-prune.
--
--    private.is_under_18(who) is the one question about age. It knows only a full date of birth: false for whoever saved none.
--
-- 2. found_text, a new key beside found_by on a person's row in search_v2 and my_contacts_table: the words for the line that says
--    why they came up. It is the one entry that matched (the address, the number as written, the list's name, the Ext ID, the
--    title in the reader's language); for a note, how they met or an event, at most about 80 letters around the match, the note's
--    marks taken out. It comes from private.own_hay and from what the row itself is made of, nowhere else. Null whenever
--    found_by is, and when someone who isn't a connection came up by a business that isn't in their row.
--
-- 3. A birthday is searched in both, as their page shows it, in the reader's language (profiles.locale): "12 March", "3月12日",
--    "12 de marzo". Whose, and whether, is public.my_contact_dates()'s answer, the read the page uses. found_by is 'birthday',
--    in the order after city; but when several words are typed and the birthday has them all, it goes first. private.own_hay adds
--    them to private.contact_hay's text, and reads them only for words that can be a birthday.
--
-- Adds only: one table, new functions, one key on two reads. Safe to run twice.
-- Test: tools/rollback_tests/exact_email_search_checks.sql.

-- ---------- 1. a day's tries ----------
create table if not exists private.email_lookups (
  member uuid not null references public.profiles(id) on delete cascade,
  day date not null,                                  -- Pacific/Auckland's
  salt uuid not null default gen_random_uuid(),       -- this row's own
  marks bytea[] not null default '{}',                -- one for each different address asked for that day
  added_in xid8,                                      -- the transaction that added the last one
  primary key (member, day)                           -- also the index on the member
);
revoke all on private.email_lookups from public, anon, authenticated;
comment on table private.email_lookups is 'How many different email addresses a member looked up in a day, for the day''s limit only. A salted hash for each, never an address or who was found. No member reads it. Cleared each day by private.email_tries_prune.';

insert into private.former_member_rules (tbl, col, action, why) values
  ('private.email_lookups', 'member', 'delete', 'how many addresses they looked up that day')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- What a member asking for this address is told before anything is looked up: 'limit'; 'again', when this call, or another in its
-- transaction, wrote a try down; or 'answer', when the try was kept by an earlier one
create or replace function private.email_lookup_try(p_member uuid, p_email text) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare today date := private.app_day(now()); mine record; mark bytea;
begin
  insert into private.email_lookups (member, day) values (p_member, today) on conflict do nothing;
  select l.salt, l.marks, l.added_in into mine from private.email_lookups l where l.member = p_member and l.day = today for update;
  mark := sha256(convert_to(mine.salt::text || ':' || p_email, 'UTF8'));
  if mark = any (mine.marks) then
    if mine.added_in = pg_current_xact_id() then return 'again'; end if;
    return 'answer';
  end if;
  if cardinality(mine.marks) >= 20 then return 'limit'; end if;
  update private.email_lookups l set marks = array_append(l.marks, mark), added_in = pg_current_xact_id() where l.member = p_member and l.day = today;
  return 'again';
end $$;

-- ---------- 2. the look-up ----------
-- Under 18 today, by the day birthday_save counts with (UTC). False when no full date of birth is saved
create or replace function private.is_under_18(p_who uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select make_date(x.birth_year, x.birth_month, x.birth_day) > ((now() at time zone 'utc')::date - interval '18 years')::date
    from public.profile_private x where x.id = p_who and x.birth_year is not null), false);
$$;

-- whose address this is, for member_by_email: the member who signs in with it, else who proved it as a work email, else p_else.
-- The same look-ups every time, whether or not one finds someone
create or replace function private.proved_address_member(p_email text, p_else uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare signs_in uuid; proved uuid; has_profile boolean;
begin
  signs_in := (select u.id from auth.users u where lower(u.email) = p_email order by u.created_at, u.id limit 1);
  proved := (select w.profile_id from public.work_emails w where lower(w.email) = p_email and w.confirmed_how = 'link');   -- one owner: work_emails_one_owner
  has_profile := exists (select 1 from public.profiles p where p.id = coalesce(signs_in, p_else));
  return coalesce(case when has_profile then signs_in end, proved, p_else);
end $$;

create or replace function public.member_by_email(p_email text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); s text := lower(btrim(normalize(coalesce(p_email, ''), NFKC))); told text; who uuid; answers boolean[]; person jsonb;
begin
  if uid is null or not private.is_member() then raise exception 'not allowed' using errcode = '42501'; end if;
  if length(s) > 254 or s !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return jsonb_build_object('state', 'nobody'); end if;   -- about what was typed, not about anyone
  told := private.email_lookup_try(uid, s);
  if told <> 'answer' then return jsonb_build_object('state', told); end if;
  -- one path for every address, and the same rows to read: nobody's is asked about as the caller, who is never an answer
  who := private.proved_address_member(s, uid);
  select jsonb_build_object('id', p.id, 'handle', p.handle, 'name', btrim(concat_ws(' ', p.first_name, p.last_name)), 'avatar_path', p.avatar_path)
    into person from public.profiles p where p.id = who;
  -- an array, so that each one is asked whatever the others say
  answers := array[
    exists (select 1 from public.profiles p where p.id = who and p.deleting_at is null and p.deleted_at is null and not coalesce(p.backoffice, false)),
    private.found_by_email(who),
    not private.is_under_18(who),
    not private.on_hold(who),
    not private.person_blocked(uid, who),
    not private.person_blocked(who, uid),
    who <> uid];
  return case when true = all (answers) then jsonb_build_object('state', 'found', 'person', person) else jsonb_build_object('state', 'nobody') end;
end $$;
revoke all on function private.email_lookup_try(uuid, text), private.proved_address_member(text, uuid), private.is_under_18(uuid) from public, anon, authenticated;
revoke all on function public.member_by_email(text) from public, anon;
grant execute on function public.member_by_email(text) to authenticated;

-- ---------- 3. the words ----------
-- a month's name; none in Japanese, where a month is a number. This and the next are plpgsql, which is quicker asked many times
create or replace function private.month_name(p_month int, p_lang text) returns text
language plpgsql immutable set search_path = '' as $$
begin
  return (case p_lang when 'ja' then null
    when 'es-419' then array['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
    else array['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'] end)[p_month];
end $$;

-- a birthday as the app writes it (birthWords in docs/app/app.js); null when there is none
create or replace function private.birthday_words(p_day int, p_month int, p_lang text) returns text
language plpgsql immutable set search_path = '' as $$
begin
  return case p_lang when 'ja' then p_month || '月' || p_day || '日' when 'es-419' then p_day || ' de ' || private.month_name(p_month, p_lang)
    else p_day || ' ' || private.month_name(p_month, p_lang) end;
end $$;

-- a note without its marks, as plainNote in docs/app/notes.js reads them: list marks, mentions, links, bold and italic
create or replace function private.note_plain(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(p,
    '^\s*([-•*]|\d+\.)\s+', '', 'gn'),
    '[@#]\[~\]\(m:[0-9a-f-]{36}\)', '…', 'g'),
    '([@#])\[([^]\n]{1,120})\]\([mobel]:[0-9a-f-]{36}\)', '\1\2', 'g'),
    '\[([^]\n]{1,200})\]\(https?://[^\s)]+\)', '\1', 'g'),
    '\*\*([^*\n]+)\*\*', '\1', 'g'),
    '\*([^*\n]+)\*', '\1', 'g')
$$;

-- a short piece of a text around the word (as search_v2 makes it: '%word%') that was found in it. All of it up to 80 letters;
-- its beginning when the word isn't in it as it is shown (it was in a mark)
create or replace function private.search_piece(p_text text, p_word text) returns text
language plpgsql immutable set search_path = '' as $$
declare t text := btrim(regexp_replace(p_text, '\s+', ' ', 'g')); long_ int := char_length(t); n text; w text; a int; b int; lo int; hi int; mid int; cut int;
begin
  if t is null or long_ <= 80 then return t; end if;
  w := regexp_replace(substr(p_word, 2, char_length(p_word) - 2), '\\(.)', '\1', 'g');
  n := private.search_norm(t); a := position(w in n);
  if a = 0 then a := 1; w := ''; end if;
  if w <> '' and char_length(n) <> long_ then   -- search reads some letters as more or fewer: the shortest beginning that has the word ends with it
    lo := 1; hi := long_;
    while lo < hi loop
      mid := (lo + hi) / 2;
      if position(w in private.search_norm(left(t, mid))) > 0 then hi := mid; else lo := mid + 1; end if;
    end loop;
    a := greatest(lo - char_length(w) + 1, 1);
  end if;
  lo := greatest(a - 30, 1); hi := least(greatest(lo + 79, a + char_length(w) - 1), long_);
  lo := greatest(least(lo, hi - 79), 1); b := a + char_length(w);
  -- whole words, where there are spaces
  if lo > 1 then
    cut := position(' ' in substr(t, lo - 1, a - lo + 1));
    if cut > 0 then lo := lo - 1 + cut; end if;
  end if;
  if hi < long_ and substr(t, hi + 1, 1) <> ' ' then
    cut := position(' ' in reverse(substr(t, b, hi - b + 1)));
    if cut > 0 then hi := hi - cut; end if;
  end if;
  return case when lo > 1 then '…' else '' end || btrim(substr(t, lo, hi - lo + 1)) || case when hi < long_ then '…' else '' end;
end $$;

-- fields as private.own_hay gives them, from name, text, name, text ...
create or replace function private.search_fields(variadic p text[]) returns jsonb
language sql immutable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_array(p[i], private.search_norm(p[i + 1]), p[i + 1]) order by i), '[]'::jsonb) from generate_series(1, cardinality(p), 2) i where p[i + 1] is not null
$$;

-- {"found_by", "found_text"} for someone the words found; null when their name has every word. The field is
-- private.search_field's choice, with birthday beside it, and the text is that of the one entry that was found
create or replace function private.search_found(p_words text[], p_num text, p_name text, p_digits text, p_fields jsonb) returns jsonb
language sql immutable set search_path = '' as $$
  with missing as (select array_agg(t.w order by t.o) as ws from unnest(p_words) with ordinality t(w, o) where private.search_norm(p_name) not like t.w),
  one as (select m.ws, m.ws[1] as w, m.ws[1] ~ '^%[-+().0-9/]+%$' and private.number_hit(p_digits, p_num) as by_number,
      cardinality(m.ws) > 1 and exists (select 1 from unnest(m.ws) v where v !~ '^%[-+().0-9/]+%$') as several from missing m),
  hit as (
    select f.v ->> 0 as field, f.v ->> 2 as shown
    from one, jsonb_array_elements(p_fields) with ordinality f(v, o)
    where case when one.by_number then private.number_hit(f.v ->> 3, p_num) else (f.v ->> 1) like one.w end
    order by (one.several and (f.v ->> 0) = 'birthday' and (f.v ->> 1) like all (one.ws)) desc,
      array_position(array['handle', 'aka', 'email', 'phone', 'instagram', 'telegram', 'signal', 'linkedin', 'link', 'role', 'business', 'city', 'birthday', 'ext_id', 'list', 'tag', 'met', 'note'], f.v ->> 0), f.o
    limit 1)
  select case when one.w is not null then jsonb_build_object(
    -- what is left over when none has it is the company or team of someone the caller isn't connected to
    'found_by', case when one.by_number then 'phone' else coalesce(hit.field, 'business') end,
    'found_text', case hit.field when 'note' then private.search_piece(private.note_plain(hit.shown), one.w) when 'met' then private.search_piece(hit.shown, one.w) else hit.shown end) end
  from one left join hit on true
$$;

-- for whoever is signed in: each person they have something on, the text that finds them, the digits of their numbers, and
-- the same by field: [name, text as search reads it, text as their page shows it, digits when it is a phone number]
create or replace function private.contact_hay() returns table (id uuid, txt text, digits text, fields jsonb)
language sql stable security definer set search_path = '' as $$
  with me as materialized (select u.uid, p.locale as lang from (select (select auth.uid()) as uid) u left join public.profiles p on p.id = u.uid),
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
    select e.id, coalesce(nullif(e.translations -> me.lang ->> 'title', ''), e.title) as shown, private.search_norm(e.title, (select string_agg(t.value ->> 'title', ' ')
        from jsonb_each(case when jsonb_typeof(e.translations) = 'object' then e.translations else '{}'::jsonb end) t where jsonb_typeof(t.value) = 'object')) as txt
    from me, public.events e where e.id in (select m.event_id from public.met_at m, me mm where m.owner = mm.uid) and private.can_see_event(e.id)),
  bits (id, field, txt, shown, digits) as (
    -- what the caller wrote
    select n.contact, v.field, private.search_norm(v.t), v.t, null::text from me join public.contact_notes n on n.owner = me.uid,
      lateral (values ('met', n.how_met), ('note', n.note), ('ext_id', n.ext_id)) v(field, t) where v.t is not null
    union all select o.id, v.field, private.search_norm(v.t), v.t, null from me join public.offline_contacts o on o.owner = me.uid,
      lateral (values ('business', o.company), ('role', o.roles), ('email', o.email), ('note', o.notes), ('ext_id', o.ext_id)) v(field, t) where v.t is not null
    union all select o.id, 'link', private.search_norm(v.t), v.t, null from me join public.offline_contacts o on o.owner = me.uid,
      jsonb_array_elements(case when jsonb_typeof(o.links) = 'array' then o.links else '[]'::jsonb end) l, lateral (values (l.value ->> 'label'), (l.value ->> 'url')) v(t) where v.t is not null
    union all select l.target, 'note', s.txt, cv.body, null from me join public.conversation_links l on l.owner = me.uid and l.kind in ('member', 'offline')
      join private.search_text s on s.kind = 'conversation' and s.key = l.conversation_id and s.owner = l.owner
      join public.conversations cv on cv.id = l.conversation_id and cv.owner = l.owner
    union all select t.contact, 'tag', private.search_norm(t.tag), t.tag, null from me join public.contact_tags t on t.owner = me.uid
    union all select coalesce(m.member_id, m.offline_id), 'met', coalesce(met.txt, private.search_norm(g.name)), coalesce(met.shown, g.name), null from me join public.met_at m on m.owner = me.uid
      left join met on met.id = m.event_id left join public.my_log_events g on g.id = m.log_event_id and g.owner = me.uid
    union all select coalesce(gm.profile_id, gm.offline_id), 'list', private.search_norm(g.name), g.name, null from me
      join public.lists g on g.owner = me.uid and g.business_id is null join public.list_members gm on gm.list_id = g.id
    union all select coalesce(gm.profile_id, gm.offline_id), 'list', private.search_norm(g.name), g.name, null from me join public.business_members bm on bm.profile_id = me.uid
      join public.lists g on g.business_id = bm.business_id and private.is_business_staff(g.business_id) join public.list_members gm on gm.list_id = g.id
      where coalesce(gm.profile_id, gm.offline_id) in (select mine.id from mine)
    -- what a connection's page shows
    union all select c.id, v.field, private.search_norm(v.t), v.t, null from card c join public.profiles p on p.id = c.id,
      lateral (values ('email', c.email), ('handle', '@' || p.handle), ('linkedin', p.linkedin)) v(field, t) where v.t is not null
    union all select way.id, way.field, private.search_norm('@' || ltrim(way.v, '@')), way.v,
      case when way.num then regexp_replace(normalize(way.v, NFKC), '[^0-9]', '', 'g') end from way where way.v is not null
    union all select work.id, v.field, private.search_norm(v.t), v.t, null from work, lateral (values ('email', work.email), ('business', work.name), ('role', work.title)) v(field, t) where v.t is not null
    -- a team; the database keeps what they do there the same as on a work email with that business
    union all select c.id, v.field, private.search_norm(v.t), v.t, null from card c join public.business_members bm on bm.profile_id = c.id join public.businesses b on b.id = bm.business_id,
      lateral (values ('business', b.name), ('role', bm.title)) v(field, t) where v.t is not null
    union all select c.id, 'role', private.search_norm(r.value ->> 'name', (select string_agg(n.value, ' ')
        from jsonb_each_text(case when jsonb_typeof(r.value -> 'names') = 'object' then r.value -> 'names' else '{}'::jsonb end) n)),
      coalesce(nullif(r.value -> 'names' ->> me.lang, ''), r.value ->> 'name'), null from me, card c, jsonb_array_elements(public.other_roles_of(c.id)) r
      where exists (select 1 from private.member_other_roles o where o.profile_id = c.id))
  select b.id, string_agg(b.txt, ' '), (select string_agg(regexp_replace(normalize(way.v, NFKC), '[^0-9]', '', 'g'), ' ') from way where way.id = b.id and way.num),
    jsonb_agg(jsonb_build_array(b.field, b.txt, b.shown, b.digits))
  from bits b where b.id is not null group by b.id
$$;

-- the same for a search, with birthdays, by the read their page takes them from: only a connection's, and only while they show it.
-- They are read only for words that can be one: a digit in them, or part of a month's name in the caller's language
create or replace function private.own_hay(p_words text[]) returns table (id uuid, txt text, digits text, fields jsonb)
language sql stable security definer set search_path = '' as $$
  with me as materialized (select p.locale as lang from public.profiles p where p.id = (select auth.uid())),
  can as materialized (select exists (select 1 from unnest(p_words) w where w ~ '[0-9]'
    or exists (select 1 from me, generate_series(1, 12) m where private.search_norm(private.month_name(m, me.lang)) like w)) as be),
  born as materialized (   -- lower() is all private.search_norm does to these words, for a fraction of its time
    select w.id, lower(w.t) as txt, w.t from (select d.id, private.birthday_words(d.birth_day, d.birth_month, me.lang) as t
      from me, public.my_contact_dates() d where (select can.be from can) offset 0) w where w.t is not null)
  select h.id, case when b.t is null then h.txt else h.txt || ' ' || b.txt end, h.digits,
    case when b.t is null then h.fields else h.fields || jsonb_build_array(jsonb_build_array('birthday', b.txt, b.t)) end
  from private.contact_hay() h left join born b on b.id = h.id
$$;
revoke all on function private.birthday_words(int, int, text), private.note_plain(text), private.search_piece(text, text),
  private.search_fields(text[]), private.search_found(text[], text, text, text, jsonb), private.contact_hay(), private.own_hay(text[]),
  private.month_name(int, text) from public, anon, authenticated;

-- ---------- 4. the reads that use them, and the daily clearing ----------
-- Each text is on one line and starts at its first word, so a function's indentation doesn't matter. It must be there once, or
-- this stops; every other line of each function stays as it is. A function that has its change already is left alone.
do $patch$
declare f text[]; p text[]; d text;
begin
  foreach f slice 1 in array array[
    array['private.sv_people(uuid,text[],jsonb,text)', '''found_text'''],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', '''found_text'''],
    array['private.email_tries_prune()', 'private.email_lookups']] loop
  d := pg_get_functiondef(f[1]::regprocedure);
  if position(f[2] in d) > 0 then continue; end if;
  foreach p slice 1 in array array[
    array['private.sv_people(uuid,text[],jsonb,text)', 'private.contact_hay() h where cardinality(words) > 0),', 'private.own_hay(words) h where cardinality(words) > 0),'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'private.contact_hay() h where cardinality(words) > 0),', 'private.own_hay(words) h where cardinality(words) > 0),'],
    -- the field and its words are worked out once for each row, beside it
    array['private.sv_people(uuid,text[],jsonb,text)', '''found_by'', case when cardinality(words) > 0 then private.search_field(words, nr.num, k.title, h.digits,',
      '''found_by'', why.j ->> ''found_by'', ''found_text'', why.j ->> ''found_text'','],
    array['private.sv_people(uuid,text[],jsonb,text)', 'private.search_fields(''handle'', ''@'' || p.handle, ''aka'', p.aka, ''role'', p.roles, ''business'', p.company, ''city'', p.city,', ''],
    array['private.sv_people(uuid,text[],jsonb,text)', '''role'', (select string_agg(w.title, '' '') from (select we.title from public.work_emails we where we.profile_id = p.id union all select bm.title from public.business_members bm where bm.profile_id = p.id) w))', ''],
    array['private.sv_people(uuid,text[],jsonb,text)', '|| coalesce(h.fields, ''[]''::jsonb)) end,', ''],
    array['private.sv_people(uuid,text[],jsonb,text)', 'left join public.offline_contacts o on k.kind = ''offline'' and o.id = k.id',
      'left join public.offline_contacts o on k.kind = ''offline'' and o.id = k.id
  cross join lateral (select case when cardinality(words) > 0 then private.search_found(words, nr.num, k.title, h.digits,
      private.search_fields(''handle'', ''@'' || p.handle, ''aka'', p.aka, ''role'', p.roles, ''business'', p.company, ''city'', p.city)
      || coalesce((select jsonb_agg(jsonb_build_array(''role'', private.search_norm(w.title), w.title)) from (select we.title from public.work_emails we where we.profile_id = p.id
          union all select bm.title from public.business_members bm where bm.profile_id = p.id) w where w.title is not null), ''[]''::jsonb)
      || coalesce(h.fields, ''[]''::jsonb)) end as j offset 0) why'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', '''found_by'', case when cardinality(words) > 0 then (select private.search_field(words, nr.num, x.name, h.digits,',
      '''found_by'', x.why ->> ''found_by'', ''found_text'', x.why ->> ''found_text'','],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'private.search_fields(''handle'', ''@'' || x.handle, ''aka'', x.aka, ''email'', x.email, ''role'', x.roles, ''business'', x.business, ''city'', x.city, ''met'', x.how_met)', ''],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', '|| coalesce(h.fields, ''[]''::jsonb)) from nr left join hay h on h.id = x.id) end,', ''],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', 'page as (select * from ranked where rn > o and rn <= o + n)',
      'page as materialized (
    select x.*, case when cardinality(words) > 0 then (select private.search_found(words, nr.num, x.name, h.digits,
        private.search_fields(''handle'', ''@'' || x.handle, ''aka'', x.aka, ''email'', x.email, ''role'', x.roles, ''business'', x.business, ''city'', x.city, ''met'', x.how_met)
        || coalesce(h.fields, ''[]''::jsonb)) from nr left join hay h on h.id = x.id) end as why
    from ranked x where x.rn > o and x.rn <= o + n)'],
    array['private.email_tries_prune()', 'delete from private.email_tries t', 'delete from private.email_lookups l where l.day < private.app_day(now());   -- a day''s limit is over with the day
  delete from private.email_tries t']
  ] loop
    if p[1] <> f[1] then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    d := replace(d, p[2], p[3]);
  end loop;
  execute d;   -- all of a function's changes at once
  end loop;
end $patch$;
