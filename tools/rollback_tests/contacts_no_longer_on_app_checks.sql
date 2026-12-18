-- Checks for 20261212222421_contacts_no_longer_on_app.sql (ticket 29): your contacts after someone deletes. Runs on top
-- of 20261212222308_former_member.sql (ticket 27) and 20261212222409_deletion_works.sql (ticket 28).
-- People, all made by pg_temp.test_member:
--   Ann: deleted, the way account-delete does it. Every personal field filled in (marked "Zq").
--   Bo:  connected to Ann by card scan. His own records of her: how they met and a note (contact_notes), a tag, "met at"
--        an event, his list, a dated note that names her and her email, and a contact he typed in for her before she
--        joined (offline_contacts, never linked to her). Also connected to Cy, and hosts an upcoming event.
--   Cy:  saved Ann without connecting.
--   Dee: only recorded meeting Ann at the event.
--   Fay: only went to the same event: no record of Ann, so no kept name.
--   Eli: admin of a business that has Ann as a contact (added through its list), with a business note on her.
-- Each kind of contact is compared before and after: the name you knew them by stays, your own records stay exactly
-- as they were, nothing of hers is left, and she can't be connected to, introduced, invited, saved, put in a list or
-- read as a profile. Every check catches its own error, so run without the migration it lists what fails.
-- 04: still uses writes to the tables groups and group_members (group_id); business_contacts.via_group and the stored value how = 'group'; the row key groups from my_contacts_table and business_contacts_table.
-- declare: ann uuid; bo uuid; cy uuid; dee uuid; fay uuid; eli uuid; biz_e uuid; lst_b uuid; lst_b2 uuid; lst_e uuid; ev uuid; ev_up uuid; ev_b uuid; ev_c uuid; cy_ev_before boolean; eli_guest_before boolean; conv_b uuid; oc_b uuid; cl_bo text; cl_cy text; cl_eli text; j jsonb; r jsonb; row_before jsonb; before_b jsonb; after_b jsonb; n int; deleted_ok boolean := false; msg text; refused boolean;

  -- ---------- set up ----------
  ann := pg_temp.test_member('zz29.ann', 'Annzq', 'Zzgone', 'Zqcity');
  bo := pg_temp.test_member('zz29.bo', 'Bo');
  cy := pg_temp.test_member('zz29.cy', 'Cy');
  dee := pg_temp.test_member('zz29.dee', 'Dee');
  fay := pg_temp.test_member('zz29.fay', 'Fay');
  eli := pg_temp.test_member('zz29.eli', 'Eli', p_business => 'Zz29 Eli Records');
  biz_e := (select id from public.businesses where created_by = eli);
  cl_bo := json_build_object('sub', bo, 'role', 'authenticated')::text;
  cl_cy := json_build_object('sub', cy, 'role', 'authenticated')::text;
  cl_eli := json_build_object('sub', eli, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', '{}', true);   -- setup rows are written by nobody signed in
  begin
    update public.profiles set aka = 'Zqaka', roles = 'Zqroles', company = 'Zqco', linkedin = 'https://zq.example.test/ann',
      avatar_path = 'u/' || ann || '/zqpic.jpg', card_photo = true where id = ann;
    update public.profile_private set channels = '{"whatsapp": "zqchan"}' where id = ann;
    insert into public.events (host_id, title, starts_at, visibility) values (bo, 'Zz29 night', now() - interval '3 days', 'members') returning id into ev;
    insert into public.events (host_id, title, starts_at, visibility) values (bo, 'Zz29 next night', now() + interval '5 days', 'members') returning id into ev_up;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, ann, 'going', 'public'), (ev, bo, 'going', 'public'), (ev, fay, 'going', 'public'), (ev, cy, 'going', 'public');
    insert into public.connections (requester, addressee, status, source, accepted_at) values (ann, bo, 'accepted', 'scan', now()), (bo, cy, 'accepted', 'app', now());
    insert into public.contact_notes (owner, contact, how_met, note) values (bo, ann, 'Zz29 at the night', 'Zz29 Bo note about zz29.ann@example.test');
    insert into public.contact_tags (owner, contact, tag) values (bo, ann, 'zz29tag');
    insert into public.met_at (owner, member_id, event_id, source) values (bo, ann, ev, 'scan'), (dee, ann, ev, 'manual');
    insert into public.groups (owner, name, created_by) values (bo, 'Zz29 Bo friends', bo) returning id into lst_b;
    insert into public.groups (owner, name, created_by) values (bo, 'Zz29 Bo other', bo) returning id into lst_b2;
    insert into public.group_members (group_id, profile_id, added_by) values (lst_b, ann, bo);
    insert into public.conversations (owner, body, event_id) values (bo, 'Talked with Annzq Zzgone (zz29.ann@example.test) about records', ev) returning id into conv_b;
    insert into public.conversation_links (conversation_id, owner, kind, target) values (conv_b, bo, 'member', ann);
    -- typed in before she joined: never linked to her
    insert into public.offline_contacts (owner, name, email, company, roles, notes)
      values (bo, 'Ann typed', 'zz29.ann@example.test', 'Typedco', 'Typedroles', 'Typed note') returning id into oc_b;
    insert into public.saved_contacts (owner, member, source) values (cy, ann, 'contacts');
    insert into public.groups (business_id, name, created_by) values (biz_e, 'Zz29 Eli list', eli) returning id into lst_e;
    insert into public.group_members (group_id, profile_id, added_by) values (lst_e, ann, eli);
    insert into public.business_contacts (business_id, member_id, how, added_by, via_group) values (biz_e, ann, 'group', eli, lst_e);
    insert into public.business_notes (business_id, member_id, author, body) values (biz_e, ann, eli, 'Met Ann at the night');
    -- a past night of Eli's business Ann went to: her RSVP is hers
    insert into public.events (host_id, business_id, title, starts_at, visibility) values (eli, biz_e, 'Zz29 Eli night', now() - interval '2 days', 'members') returning id into ev_b;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_b, ann, 'going', 'public');
    -- a night only Ann and Cy went to, of the people Cy knows
    insert into public.events (host_id, title, starts_at, visibility) values (fay, 'Zz29 small night', now() - interval '4 days', 'members') returning id into ev_c;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev_c, ann, 'going', 'public'), (ev_c, cy, 'going', 'public');
  exception when others then problems := problems || ('setup: ' || sqlerrm); end;
  -- a name Ann herself kept for someone (her own row: it goes with her)
  begin insert into public.former_contacts (owner, member, name) values (ann, cy, 'Zz29 Ann kept');
  exception when others then problems := problems || ('setup former_contacts: ' || sqlerrm); end;

-- migration again

  -- Bo's row for Ann before, as the People list gives it
  perform set_config('request.jwt.claims', cl_bo, true); set local role authenticated;
  begin
    j := public.my_contacts_table('all', null, '{}'::jsonb, 'name', 'asc', 500, 0);
    row_before := (select x from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = ann::text);
  exception when others then problems := problems || ('before: my_contacts_table: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if row_before ->> 'name' = 'Annzq Zzgone' and row_before ->> 'kind' = 'connected' and row_before ->> 'handle' is not null
     and row_before ->> 'avatar_path' is not null and row_before ->> 'email' is not null
  then ok := ok + 1; else problems := problems || ('before: Bo''s row for Ann is not the full contact: ' || coalesce(row_before::text, 'missing')); end if;

  -- before: Cy (who only saved Ann, and went to the night) sees Ann went to it; Eli's business sees her as its guest
  perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
  begin
    cy_ev_before := exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', null, jsonb_build_object('attended', ev), 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text)
      and exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', null, '{}'::jsonb, 'name', 'asc', 500, 0) -> 'facets' -> 'attended') e where e ->> 'id' = ev_c::text);
  exception when others then problems := problems || ('before: Cy''s attended: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', cl_eli, true); set local role authenticated;
  begin
    eli_guest_before := (select (x -> 'links') @> '[{"type": "guest"}]'::jsonb from jsonb_array_elements(public.business_contacts_table(biz_e, null, '{}'::jsonb, 'name', 'asc', 500, 0) -> 'rows') x where x ->> 'id' = ann::text);
  exception when others then problems := problems || ('before: Eli''s guest link: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if cy_ev_before and eli_guest_before then ok := ok + 1;
  else problems := problems || ('setup: Ann''s RSVPs not seen before (Cy ' || coalesce(cy_ev_before::text, 'null') || ', Eli ' || coalesce(eli_guest_before::text, 'null') || ')'); end if;

  -- every record that is Bo's (or Cy's, or the business's) about Ann, before
  before_b := jsonb_build_object(
    'note', (select to_jsonb(t) from public.contact_notes t where t.owner = bo and t.contact = ann),
    'tags', (select jsonb_agg(to_jsonb(t) order by t.tag) from public.contact_tags t where t.owner = bo and t.contact = ann),
    'met', (select jsonb_agg(to_jsonb(t) order by t.id) from public.met_at t where t.member_id = ann),
    'list', (select jsonb_agg(to_jsonb(t) order by t.id) from public.list_members t where t.list_id in (lst_b, lst_e)),
    'conv', (select to_jsonb(t) from public.conversations t where t.id = conv_b),
    'links', (select jsonb_agg(to_jsonb(t) order by t.kind, t.target) from public.conversation_links t where t.conversation_id = conv_b),
    'typed', (select to_jsonb(t) from public.offline_contacts t where t.id = oc_b),
    'conn', (select to_jsonb(t) from public.connections t where t.requester = ann and t.addressee = bo),
    'saved', (select to_jsonb(t) from public.saved_contacts t where t.owner = cy and t.member = ann),
    'bcontact', (select jsonb_agg(to_jsonb(t)) from public.business_contacts t where t.business_id = biz_e and t.member_id = ann),
    'bnote', (select jsonb_agg(to_jsonb(t)) from public.business_notes t where t.business_id = biz_e and t.member_id = ann),
    'search_note', (select s.txt from private.search_text s where s.kind = 'note' and s.key = ann and s.owner = bo));
  if (select bool_and(v <> 'null'::jsonb) from jsonb_each(before_b) e(k, v)) then ok := ok + 1;
  else problems := problems || ('setup: some of Bo''s records were not made ' || before_b::text); end if;

  -- ---------- Ann deletes her account, the way account-delete does ----------
  begin
    perform public.prepare_account_delete(ann);
    delete from auth.users where id = ann;
    deleted_ok := exists (select 1 from public.profiles where id = ann and deleted_at is not null);
  exception when others then problems := problems || ('deleting Ann failed: ' || sqlerrm); end;
  if deleted_ok then ok := ok + 1; else problems := problems || 'Ann is not a former member after the delete'::text; end if;

  -- 1. the name each person knew her by is kept: Bo (connected), Cy (saved), Dee (met her), her business contact; not
  --    Fay, who only went to the same event; and nothing she kept herself
  begin
    if (select count(*) from public.former_contacts where member = ann and name = 'Annzq Zzgone' and owner in (bo, cy, dee)) = 3
       and exists (select 1 from public.former_contacts where member = ann and business_id = biz_e and owner is null and name = 'Annzq Zzgone')
       and (select count(*) from public.former_contacts where member = ann) = 4
       and not exists (select 1 from public.former_contacts where owner = ann)
    then ok := ok + 1; else problems := problems || ('kept names: ' || coalesce((select jsonb_agg(jsonb_build_object('owner', owner, 'business', business_id, 'name', name))::text
                                                       from public.former_contacts where member = ann or owner = ann), 'none')); end if;
  exception when others then problems := problems || ('kept names: ' || sqlerrm); end;

  -- 2. Bo's People list: Ann stays, by the name he knew her, marked no longer on the app, with his "how we met", his
  --    list and where they met; nothing that came from her profile (handle, picture, role, city, business, email, phone)
  perform set_config('request.jwt.claims', cl_bo, true); set local role authenticated;
  begin
    j := public.my_contacts_table('all', null, '{}'::jsonb, 'name', 'asc', 500, 0);
    r := (select x from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = ann::text);
    if r ->> 'name' = 'Annzq Zzgone' and (r ->> 'no_longer_on_app')::boolean and r ->> 'kind' = 'not_on_app'
       and r ->> 'how_met' = 'Zz29 at the night'
       and coalesce(r ->> 'handle', r ->> 'first_name', r ->> 'last_name', r ->> 'aka', r ->> 'roles', r ->> 'city', r ->> 'avatar_path',
                    r ->> 'business', r ->> 'business_handle', r ->> 'email', r ->> 'phone') is null
       and r -> 'groups' @> jsonb_build_array(jsonb_build_object('id', lst_b))
       and r -> 'met' @> jsonb_build_array(jsonb_build_object('id', ev))
    then ok := ok + 1; else problems := problems || ('Bo''s row for Ann after: ' || coalesce(r::text, 'missing')); end if;
    -- searched by the name he knew her by, by his own note, and filtered by his list
    n := 0;
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', 'annzq', '{}'::jsonb, 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text) then n := n + 1; end if;
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', 'zz29 bo note', '{}'::jsonb, 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text) then n := n + 1; end if;
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table('not_on_app', null, jsonb_build_object('list', lst_b), 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text) then n := n + 1; end if;
    if not exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', 'zqroles', '{}'::jsonb, 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text) then n := n + 1; end if;
    if n = 4 then ok := ok + 1; else problems := problems || ('Bo''s search and filters for Ann: ' || n || ' of 4'); end if;
    -- 3. nothing of hers can be read: not her profile, not her emails or channels
    if not exists (select 1 from public.profiles where id = ann)
       and not exists (select 1 from public.contact_emails() ce where ce.id = ann)
       and not exists (select 1 from public.profile_private where id = ann)
    then ok := ok + 1; else problems := problems || 'Bo can still read something of Ann''s (profile, emails or channels)'::text; end if;
    -- the name he knew her by is his to read; nobody else's
    if (select count(*) from public.former_contacts where member = ann) = 1
       and (select name from public.former_contacts where member = ann) = 'Annzq Zzgone'
    then ok := ok + 1; else problems := problems || ('Bo reads kept names that aren''t his: ' || (select count(*) from public.former_contacts where member = ann)); end if;
  exception when others then problems := problems || ('Bo''s list after: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 4. Bo's own records of her are exactly as they were (his notes and his note's search entry word for word, his tag,
  --    "met at", his list, the connection, the contact he typed in before she joined); so are Cy's save and the business's
  after_b := jsonb_build_object(
    'note', (select to_jsonb(t) from public.contact_notes t where t.owner = bo and t.contact = ann),
    'tags', (select jsonb_agg(to_jsonb(t) order by t.tag) from public.contact_tags t where t.owner = bo and t.contact = ann),
    'met', (select jsonb_agg(to_jsonb(t) order by t.id) from public.met_at t where t.member_id = ann),
    'list', (select jsonb_agg(to_jsonb(t) order by t.id) from public.list_members t where t.list_id in (lst_b, lst_e)),
    'conv', (select to_jsonb(t) from public.conversations t where t.id = conv_b),
    'links', (select jsonb_agg(to_jsonb(t) order by t.kind, t.target) from public.conversation_links t where t.conversation_id = conv_b),
    'typed', (select to_jsonb(t) from public.offline_contacts t where t.id = oc_b),
    'conn', (select to_jsonb(t) from public.connections t where t.requester = ann and t.addressee = bo),
    'saved', (select to_jsonb(t) from public.saved_contacts t where t.owner = cy and t.member = ann),
    'bcontact', (select jsonb_agg(to_jsonb(t)) from public.business_contacts t where t.business_id = biz_e and t.member_id = ann),
    'bnote', (select jsonb_agg(to_jsonb(t)) from public.business_notes t where t.business_id = biz_e and t.member_id = ann),
    'search_note', (select s.txt from private.search_text s where s.kind = 'note' and s.key = ann and s.owner = bo));
  if after_b = before_b then ok := ok + 1;
  else problems := problems || ('records that were Bo''s, Cy''s or the business''s changed: '
         || (select string_agg(k, ', ') from jsonb_each(before_b) e(k, v) where v is distinct from after_b -> k)); end if;

  -- 5. Cy's list: Ann, saved, stays the same way (no "how we met": he wrote none)
  perform set_config('request.jwt.claims', cl_cy, true); set local role authenticated;
  begin
    r := (select x from jsonb_array_elements(public.my_contacts_table('all', null, '{}'::jsonb, 'name', 'asc', 500, 0) -> 'rows') x where x ->> 'id' = ann::text);
    if r ->> 'name' = 'Annzq Zzgone' and (r ->> 'no_longer_on_app')::boolean and r ->> 'how_met' is null and r ->> 'handle' is null
    then ok := ok + 1; else problems := problems || ('Cy''s row for Ann after: ' || coalesce(r::text, 'missing')); end if;
  exception when others then problems := problems || ('Cy''s list after: ' || sqlerrm); end;
  -- 5b. her RSVPs are hers: Cy's "Events attended" no longer finds her at a night, nor offers one only she went to
  begin
    -- (the facet still offers the night: Bo, who Cy is connected to, went too; the small night only Ann went to goes)
    if not exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', null, jsonb_build_object('attended', ev), 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text)
       and not exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', null, '{}'::jsonb, 'name', 'asc', 500, 0) -> 'facets' -> 'attended') e where e ->> 'id' = ev_c::text)
    then ok := ok + 1; else problems := problems || 'Cy still sees which event Ann RSVPed to'::text; end if;
  exception when others then problems := problems || ('Cy''s attended after: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  -- ... while Bo's own "met at" still counts
  perform set_config('request.jwt.claims', cl_bo, true); set local role authenticated;
  begin
    if exists (select 1 from jsonb_array_elements(public.my_contacts_table('all', null, jsonb_build_object('attended', ev), 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text)
    then ok := ok + 1; else problems := problems || 'Bo''s own met_at no longer finds Ann at the night'::text; end if;
  exception when others then problems := problems || ('Bo''s attended after: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 6. she can't be connected to, introduced, invited, saved or put in a list (as Bo)
  perform set_config('request.jwt.claims', cl_bo, true); set local role authenticated;
  n := 0; msg := '';
  begin perform public.connect_request(ann); exception when others then null; end;
  if not exists (select 1 from public.connections where status = 'pending' and ann in (requester, addressee)) then n := n + 1; else msg := msg || ' connect'; end if;
  refused := false;
  begin perform public.introduce(ann, cy, 'Meet'); exception when others then refused := true; end;
  if refused and not exists (select 1 from public.introductions where ann in (person_a, person_b) and introducer = bo) then n := n + 1; else msg := msg || ' introduce'; end if;
  begin perform public.invite_people_to_event(ev_up, null, array[ann], null); exception when others then null; end;
  if not exists (select 1 from public.event_invites where event_id = ev_up and profile_id = ann) then n := n + 1; else msg := msg || ' invite'; end if;
  begin perform public.list_add(lst_b2, array[ann]); exception when others then null; end;
  if not exists (select 1 from public.list_members where list_id = lst_b2 and profile_id = ann) then n := n + 1; else msg := msg || ' list'; end if;
  begin
    if coalesce(public.contact_save(ann, 'contacts', null), false) is false then n := n + 1; else msg := msg || ' save'; end if;
  exception when others then n := n + 1; end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if n = 5 then ok := ok + 1; else problems := problems || ('Ann could still be:' || msg); end if;

  -- 7. Eli's business: Ann stays on its list by the name it knew her, marked no longer on the app, its note still hers to
  --    read; nothing of her profile, not invitable, not addable to a list
  perform set_config('request.jwt.claims', cl_eli, true); set local role authenticated;
  begin
    j := public.business_contacts_table(biz_e, null, '{}'::jsonb, 'name', 'asc', 500, 0);
    r := (select x from jsonb_array_elements(j -> 'rows') x where x ->> 'id' = ann::text);
    if r ->> 'name' = 'Annzq Zzgone' and (r ->> 'no_longer_on_app')::boolean
       and (r -> 'links') @> '[{"type": "added"}, {"type": "no_longer_on_app"}]'::jsonb
       and not (r -> 'links') @> '[{"type": "not_on_app"}]'::jsonb
       and not (r -> 'links') @> '[{"type": "guest"}]'::jsonb
       and (r ->> 'notes')::int = 1 and not (r ->> 'invitable')::boolean and not (r ->> 'can_add')::boolean
       and coalesce(r ->> 'handle', r ->> 'avatar_path', r ->> 'email', r ->> 'city', r ->> 'roles', r ->> 'business') is null
       and r -> 'groups' @> jsonb_build_array(jsonb_build_object('id', lst_e))
    then ok := ok + 1; else problems := problems || ('the business''s row for Ann after: ' || coalesce(r::text, 'missing')); end if;
    if exists (select 1 from jsonb_array_elements(public.business_contacts_table(biz_e, 'annzq', '{}'::jsonb, 'name', 'asc', 50, 0) -> 'rows') x where x ->> 'id' = ann::text)
       and (select x ->> 'body' from jsonb_array_elements(public.business_notes_list(biz_e, ann)) x limit 1) = 'Met Ann at the night'
    then ok := ok + 1; else problems := problems || 'the business can''t find Ann by its name for her, or lost its note'::text; end if;
  exception when others then problems := problems || ('the business''s list after: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 8. nobody can introduce her by writing the row straight in either (a pair never introduced before, so only the
  --    trigger can refuse it)
  refused := false;
  begin insert into public.introductions (introducer, person_a, person_b) values (dee, ann, fay);
  exception when others then refused := true; end;
  if refused then ok := ok + 1; else problems := problems || 'an introduction naming a former member was written'::text; end if;
