-- Checks for the guest_list_event_owned migration (review fixes, ticket 46): a guest not on the app is a row of the
-- event's guest list with their own name and email, so the inviter deleting their contact leaves the guest, their
-- answer and their link.
-- People (pg_temp.test_member): Ada (admin of Zzgl Records, hosts its events), Tom (on its team, runs no event), Sy (an
-- ordinary member), Bo (hosts a night of his own, then deletes his account).
-- Old-shape rows, made before the migration (the before section): Ada's contacts Gus (emailed, opened twice, no answer;
-- his contact's address in mixed case with spaces), Ola (going), Sam (maybe, then joined through his invite link) and
-- Nia (going to two of the business's nights, with a business note on the guest row Ada's first note made); Bo's
-- contact Kit, going to Bo's night.
-- Covered: the shape (columns, the foreign key, the index, the stopgap gone, the fill trigger, nothing granted); the
-- copy of every old row; the note's guest row finds its invite; Ada deletes all four contacts the app's way and every
-- guest stays (id, answer, token, email tracking, name); the guest's page and RSVP by token; Sam's sign-up still names
-- his invite; the host's list and numbers; the business's contacts (each guest once, by name only, Nia's note kept, a
-- new note on a contact-less guest); Tom sees no more than before; Sy and strangers see nothing; a second invite to an
-- address on the list is skipped (also two at once), a fresh one is written with the name and email; a row inserted
-- the old way is filled; the email queue reads the row; Bo's account going takes his contact and leaves Kit; the
-- migration a second time changes nothing.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ada uuid; tom uuid; sy uuid; bo uuid; biz uuid; ev0 uuid; ev1 uuid; evb uuid; o_gus uuid; o_ola uuid; o_sam uuid; o_nia uuid; o_kit uuid; o_gus2 uuid; o_lu uuid; o_mo uuid; o_mo2 uuid; o_pat uuid; g_gus uuid; g_ola uuid; g_sam uuid; g_nia uuid; g_nia0 uuid; g_kit uuid; g_pat uuid; t_gus uuid; t_ola uuid; t_sam uuid; t_kit uuid; bc_nia uuid; bc_ola uuid; cl_ada text; cl_tom text; cl_sy text; j jsonb; j2 jsonb; n int; st text; p_ola uuid; p_nia uuid; names text[]; nia_inv uuid;

-- before:
  ada := pg_temp.test_member('zzgl.ada', 'Ada', p_business => 'Zzgl Records');
  tom := pg_temp.test_member('zzgl.tom', 'Tom');
  sy := pg_temp.test_member('zzgl.sy', 'Sy');
  bo := pg_temp.test_member('zzgl.bo', 'Bo');
  biz := (select id from public.businesses where created_by = ada);
  cl_ada := json_build_object('sub', ada, 'role', 'authenticated')::text;
  cl_tom := json_build_object('sub', tom, 'role', 'authenticated')::text;
  cl_sy := json_build_object('sub', sy, 'role', 'authenticated')::text;
  perform set_config('request.jwt.claims', '{}', true);
  insert into public.business_members (business_id, profile_id, role) values (biz, tom, 'team') on conflict do nothing;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
    values (ada, biz, 'Zzgl night', now() + interval '5 days', 'America/Lima', 'Bar', 'Lima') returning id into ev1;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
    values (ada, biz, 'Zzgl last month', now() - interval '20 days', 'America/Lima', 'Bar', 'Lima') returning id into ev0;
  insert into public.events (host_id, title, starts_at, timezone, venue, city)
    values (bo, 'Zzgl Bo at home', now() + interval '6 days', 'America/Lima', 'Home', 'Lima') returning id into evb;
  insert into public.offline_contacts (owner, name, email) values (ada, 'Gus Zzgl', ' Gus.Zzgl@Example.test ') returning id into o_gus;
  insert into public.offline_contacts (owner, name, email) values (ada, 'Ola Zzgl', 'ola.zzgl@example.test') returning id into o_ola;
  insert into public.offline_contacts (owner, name, email) values (ada, 'Sam Zzgl', 'sam.zzgl@example.test') returning id into o_sam;
  insert into public.offline_contacts (owner, name, email) values (ada, 'Nia Zzgl', 'nia.zzgl@example.test') returning id into o_nia;
  insert into public.offline_contacts (owner, name, email) values (bo, 'Kit Zzgl', 'kit.zzgl@example.test') returning id into o_kit;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, emailed_at, resend_id, delivered_at, opened_at, open_count)
    values (ev1, o_gus, ada, biz, now() - interval '1 hour', 're_zzgl_gus', now() - interval '50 minutes', now() - interval '40 minutes', 2)
    returning id, link_token into g_gus, t_gus;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, rsvp, rsvp_at)
    values (ev1, o_ola, ada, biz, 'going', now() - interval '2 hours') returning id, link_token into g_ola, t_ola;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, rsvp, rsvp_at)
    values (ev1, o_sam, ada, biz, 'maybe', now() - interval '3 hours') returning id, link_token into g_sam, t_sam;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, rsvp, rsvp_at)
    values (ev1, o_nia, ada, biz, 'going', now()) returning id into g_nia;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, rsvp, rsvp_at)
    values (ev0, o_nia, ada, biz, 'going', now() - interval '21 days') returning id into g_nia0;
  insert into public.guest_invites (event_id, offline_id, invited_by, rsvp, rsvp_at)
    values (evb, o_kit, bo, 'going', now()) returning id, link_token into g_kit, t_kit;
  -- Sam joins from his invite link, signed out
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (email, first_name, last_name, city, consent, consent_text, src_invite)
    values ('zzgl.sam@example.test', 'Sam', 'Zzgl', 'Lima', true, 'Yes', t_sam);
  reset role;
  perform set_config('request.jwt.claims', '{}', true);
  -- Nia's guest row, as Ada's first note made it (name only, her contact's id), and the note on it
  insert into public.business_contacts (business_id, offline_id, name, how, added_by) values (biz, o_nia, 'Nia Zzgl', 'guest', ada)
    returning id into bc_nia;
  insert into public.business_notes (business_id, contact_id, author, body) values (biz, bc_nia, ada, 'Zzgl met at the bar');
-- end before

  -- 1. the shape
  begin
    if exists (select 1 from pg_attribute where attrelid = 'public.guest_invites'::regclass and attname = 'guest_name' and not attisdropped and not attnotnull)
       and exists (select 1 from pg_attribute where attrelid = 'public.guest_invites'::regclass and attname = 'guest_email' and not attisdropped and not attnotnull)
       and not (select attnotnull from pg_attribute where attrelid = 'public.guest_invites'::regclass and attname = 'offline_id')
       and (select count(*) from pg_constraint where conrelid = 'public.guest_invites'::regclass and contype = 'f'
              and confrelid = 'public.offline_contacts'::regclass) = 1
       and exists (select 1 from pg_constraint where conrelid = 'public.guest_invites'::regclass and contype = 'f'
                     and confrelid = 'public.offline_contacts'::regclass and confdeltype = 'n')
    then ok := ok + 1; else problems := problems || 'guest_invites: no name and email of its own, or the contact still required or cascading'::text; end if;
  exception when others then problems := problems || ('guest_invites shape: ' || sqlerrm); end;
  begin
    if exists (select 1 from pg_indexes where schemaname = 'public' and tablename = 'guest_invites'
                 and indexdef ~* '^create unique index .* \(event_id, lower\(guest_email\)\)$')
    then ok := ok + 1; else problems := problems || 'no unique index on the event and the lower-cased address'::text; end if;
    if not exists (select 1 from pg_trigger where tgrelid = 'public.offline_contacts'::regclass and tgname = 'offline_contacts_guest_guard')
       and to_regprocedure('private.offline_contact_guest_guard()') is null
    then ok := ok + 1; else problems := problems || 'the stopgap guard is still there'::text; end if;
    if exists (select 1 from pg_trigger where tgrelid = 'public.guest_invites'::regclass and tgname = 'guest_invites_fill' and not tgisinternal)
       and not has_function_privilege('authenticated', 'private.guest_invite_fill()', 'execute')
       and not has_function_privilege('anon', 'private.guest_invite_fill()', 'execute')
    then ok := ok + 1; else problems := problems || 'no fill trigger, or members can call it'::text; end if;
    if exists (select 1 from pg_constraint where conrelid = 'public.business_contacts'::regclass and contype = 'f'
                 and confrelid = 'public.guest_invites'::regclass and confdeltype = 'n')
       and exists (select 1 from pg_indexes where schemaname = 'public' and tablename = 'business_contacts' and indexdef ~ '\(guest_invite_id\)')
    then ok := ok + 1; else problems := problems || 'business_contacts.guest_invite_id missing, not set null, or not indexed'::text; end if;
    -- nothing granted: members and strangers read neither table
    if not exists (select 1 from (values ('anon'), ('authenticated')) r(rl), (values ('public.guest_invites', 'guest_name'),
                     ('public.guest_invites', 'guest_email'), ('public.business_contacts', 'guest_invite_id')) c(tb, col)
                   where has_column_privilege(r.rl, c.tb, c.col, 'SELECT') or has_column_privilege(r.rl, c.tb, c.col, 'INSERT')
                      or has_column_privilege(r.rl, c.tb, c.col, 'UPDATE'))
    then ok := ok + 1; else problems := problems || 'a new column is open to members or strangers'::text; end if;
  exception when others then problems := problems || ('shape: ' || sqlerrm); end;

  -- 2. the copy: every old row has its contact's name and address (trimmed, lower-cased); the note's row knows its invite
  begin
    if (select guest_name = 'Gus Zzgl' and guest_email = 'gus.zzgl@example.test' from public.guest_invites where id = g_gus)
       and (select guest_name = 'Ola Zzgl' and guest_email = 'ola.zzgl@example.test' from public.guest_invites where id = g_ola)
       and (select guest_name = 'Sam Zzgl' and guest_email = 'sam.zzgl@example.test' from public.guest_invites where id = g_sam)
       and (select count(*) from public.guest_invites where id in (g_nia, g_nia0) and guest_name = 'Nia Zzgl' and guest_email = 'nia.zzgl@example.test') = 2
       and (select guest_name = 'Kit Zzgl' and guest_email = 'kit.zzgl@example.test' from public.guest_invites where id = g_kit)
    then ok := ok + 1; else problems := problems || 'old guest rows not copied from their contacts'::text; end if;
    select guest_invite_id into nia_inv from public.business_contacts where id = bc_nia;
    if nia_inv in (g_nia, g_nia0) then ok := ok + 1; else problems := problems || 'the note''s guest row doesn''t know its invite'::text; end if;
  exception when others then problems := problems || ('the copy: ' || sqlerrm); end;

  -- 3. Ada deletes all four contacts the way the app does: no refusal
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    delete from public.offline_contacts where id in (o_gus, o_ola, o_sam, o_nia);
    get diagnostics n = row_count;
    reset role;
    if n = 4 then ok := ok + 1; else problems := problems || ('deleting contacts who are guests: ' || n || ' deleted'); end if;
  exception when others then problems := problems || ('deleting contacts who are guests: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 4. every guest stays: id, answer, token, email tracking and name; only the contact is forgotten
  begin
    if (select count(*) from public.guest_invites where id in (g_gus, g_ola, g_sam, g_nia, g_nia0) and offline_id is null) = 5
       and not exists (select 1 from public.offline_contacts where id in (o_gus, o_ola, o_sam, o_nia))
    then ok := ok + 1; else problems := problems || 'a guest went with the contact, or the contact stayed'::text; end if;
    if (select rsvp = 'going' and rsvp_at is not null and link_token = t_ola and guest_name = 'Ola Zzgl' from public.guest_invites where id = g_ola)
       and (select rsvp = 'maybe' and link_token = t_sam from public.guest_invites where id = g_sam)
       and (select emailed_at is not null and resend_id = 're_zzgl_gus' and delivered_at is not null and opened_at is not null
                   and open_count = 2 and link_token = t_gus and guest_email = 'gus.zzgl@example.test' from public.guest_invites where id = g_gus)
    then ok := ok + 1; else problems := problems || 'a guest''s answer, link, tracking or name changed'::text; end if;
    -- Sam's sign-up still names the invite that brought him in
    if (select guest_invite_id from public.signups where email = 'zzgl.sam@example.test') = g_sam then ok := ok + 1;
    else problems := problems || 'the sign-up lost its guest invite'::text; end if;
    -- Nia's note is still on her row, and the row is still there
    if exists (select 1 from public.business_notes where contact_id = bc_nia)
       and (select removed_at is null and offline_id is null from public.business_contacts where id = bc_nia)
    then ok := ok + 1; else problems := problems || 'the business note or its row went'::text; end if;
  exception when others then problems := problems || ('after the delete: ' || sqlerrm); end;

  -- 5. the guest's page and RSVP by the emailed link, signed out
  begin
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    j := public.guest_invite_view(t_ola);
    j2 := public.guest_rsvp(t_gus, 'maybe');
    reset role;
    if j ->> 'first_name' = 'Ola' and j ->> 'rsvp' = 'going' and j ->> 'event_id' = ev1::text and (j ->> 'can_rsvp')::boolean
       and position('example.test' in j::text) = 0
    then ok := ok + 1; else problems := problems || ('the guest''s page: ' || coalesce(j::text, 'null')); end if;
    if (j2 ->> 'ok')::boolean and j2 ->> 'rsvp' = 'maybe' and j2 ->> 'first_name' = 'Gus' and position('example.test' in j2::text) = 0
       and (select rsvp = 'maybe' and rsvp_at is not null from public.guest_invites where id = g_gus)
    then ok := ok + 1; else problems := problems || ('the guest''s RSVP: ' || coalesce(j2::text, 'null')); end if;
  exception when others then problems := problems || ('guest page or RSVP: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 6. the host's list and numbers, as Ada: four guests by name, never an address
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.event_invite_people(ev1);
    j2 := public.event_invite_stats(ev1);
    reset role;
    select array_agg(r ->> 'name' order by r ->> 'name') into names from jsonb_array_elements(j) r where (r ->> 'guest')::boolean;
    if names = array['Gus Zzgl', 'Nia Zzgl', 'Ola Zzgl', 'Sam Zzgl'] and position('example.test' in j::text) = 0
       and (select count(*) from jsonb_array_elements(j) r where r ->> 'guest_id' = g_ola::text and r ->> 'rsvp' = 'going') = 1
    then ok := ok + 1; else problems := problems || ('the host''s list: ' || coalesce(left(j::text, 300), 'null')); end if;
    if (j2 ->> 'invited')::int = 4 and (j2 ->> 'going')::int = 2 and (j2 ->> 'maybe')::int = 2 and (j2 ->> 'emailed')::int = 1
    then ok := ok + 1; else problems := problems || ('the host''s numbers: ' || coalesce(j2::text, 'null')); end if;
  exception when others then problems := problems || ('host''s list: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 7. Tom (on the team, runs no event) sees what he saw before: the guest row a note made (Nia), no guest known only
  --    through an invite, no host's list, no address
  begin
    perform set_config('request.jwt.claims', cl_tom, true); set local role authenticated;
    j := public.business_contacts_table(biz, 'zzgl', '{}'::jsonb, 'name', 'asc', 100, 0);
    j2 := public.event_invite_people(ev1);
    reset role;
    select array_agg(r ->> 'name' order by r ->> 'name') into names from jsonb_array_elements(j -> 'rows') r;
    if names = array['Nia Zzgl'] and position('example.test' in j::text) = 0 and j2 is null
    then ok := ok + 1; else problems := problems || ('a teammate who runs no event: ' || coalesce(array_to_string(names, ', '), 'none')); end if;
  exception when others then problems := problems || ('teammate: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 8. the business's contacts, as Ada: each guest once, by name only; Nia's two nights and her note on one row
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.business_contacts_table(biz, 'zzgl', '{}'::jsonb, 'name', 'asc', 100, 0);
    reset role;
    select array_agg(r ->> 'name' order by r ->> 'name') into names from jsonb_array_elements(j -> 'rows') r;
    if names = array['Gus Zzgl', 'Nia Zzgl', 'Ola Zzgl', 'Sam Zzgl'] and position('example.test' in j::text) = 0
       and not exists (select 1 from jsonb_array_elements(j -> 'rows') r where r ->> 'email' is not null or not (r ->> 'email_hidden')::boolean)
    then ok := ok + 1; else problems := problems || ('the business''s contacts: ' || coalesce(array_to_string(names, ', '), 'none')); end if;
    select (r ->> 'id')::uuid into p_nia from jsonb_array_elements(j -> 'rows') r where r ->> 'name' = 'Nia Zzgl';
    select (r ->> 'id')::uuid into p_ola from jsonb_array_elements(j -> 'rows') r where r ->> 'name' = 'Ola Zzgl';
    if p_nia = bc_nia
       and (select (r ->> 'notes')::int = 1 and (r -> 'links') @> '[{"type": "guest", "events": 2}]'::jsonb
            from jsonb_array_elements(j -> 'rows') r where r ->> 'name' = 'Nia Zzgl')
    then ok := ok + 1; else problems := problems || 'Nia isn''t one row with her two nights and her note'::text; end if;
  exception when others then problems := problems || ('business contacts: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 9. notes: Nia's note reads back; a first note on Ola (her contact gone) makes her guest row from the invite
  begin
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.business_notes_list(biz, p_nia);
    j2 := public.business_note_add(biz, p_ola, 'Zzgl said hello at the door', null);
    reset role;
    if jsonb_array_length(j) = 1 and j -> 0 ->> 'body' = 'Zzgl met at the bar' then ok := ok + 1;
    else problems := problems || ('Nia''s notes: ' || coalesce(j::text, 'null')); end if;
    select id into bc_ola from public.business_contacts where business_id = biz and guest_invite_id = g_ola;
    if (select how = 'guest' and name = 'Ola Zzgl' and email is null and offline_id is null and removed_at is null
        from public.business_contacts where id = bc_ola)
    then ok := ok + 1; else problems := problems || 'Ola''s note made no guest row from her invite'::text; end if;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.business_notes_list(biz, p_ola);
    j2 := public.business_contacts_table(biz, 'zzgl', '{}'::jsonb, 'name', 'asc', 100, 0);
    reset role;
    if jsonb_array_length(j) = 1 and j -> 0 ->> 'body' = 'Zzgl said hello at the door'
       and (select count(*) from jsonb_array_elements(j2 -> 'rows') r where r ->> 'name' = 'Ola Zzgl' and (r ->> 'notes')::int = 1) = 1
       and jsonb_array_length(j2 -> 'rows') = 4
    then ok := ok + 1; else problems := problems || ('Ola''s note doesn''t read back, or she shows twice: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('notes: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 10. Sy (another member) and a stranger: nothing
  begin
    perform set_config('request.jwt.claims', cl_sy, true); set local role authenticated;
    j := public.event_invite_people(ev1);
    st := null;
    begin
      perform public.business_contacts_table(biz, null, '{}'::jsonb, 'name', 'asc', 100, 0);
      st := 'read';
    exception when others then get stacked diagnostics st = returned_sqlstate; end;
    reset role;
    if j is null and st = '42501' then ok := ok + 1; else problems := problems || ('another member: ' || coalesce(st, 'null')); end if;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    j := public.guest_invite_view(t_sam);
    st := null;
    begin
      perform 1 from public.guest_invites limit 1;
      st := 'read';
    exception when insufficient_privilege then st := 'refused'; end;
    reset role;
    if position('example.test' in coalesce(j::text, '')) = 0 and j ->> 'first_name' = 'Sam' and st = 'refused' then ok := ok + 1;
    else problems := problems || ('a stranger: ' || coalesce(st, 'null')); end if;
  exception when others then problems := problems || ('others: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 11. one address, one place on the list: another contact with Gus's address is skipped; two new contacts with one
  --     address make one row; a fresh address is written with its name and email
  begin
    insert into public.offline_contacts (owner, name, email) values (ada, 'Gus Again', 'GUS.zzgl@example.test') returning id into o_gus2;
    insert into public.offline_contacts (owner, name, email) values (ada, 'Lu Zzgl', 'Lu.Zzgl@example.test') returning id into o_lu;
    insert into public.offline_contacts (owner, name, email) values (ada, 'Mo Zzgl', 'mo.zzgl@example.test') returning id into o_mo;
    insert into public.offline_contacts (owner, name, email) values (ada, 'Mo Again', 'MO.Zzgl@example.test') returning id into o_mo2;
    perform set_config('request.jwt.claims', cl_ada, true); set local role authenticated;
    j := public.invite_people_to_event(ev1, null, array[o_gus2]);
    j2 := public.invite_people_to_event(ev1, null, array[o_lu, o_mo, o_mo2]);
    reset role;
    if (j ->> 'guests')::int = 0 and (j ->> 'already')::int = 1
       and (select count(*) from public.guest_invites where event_id = ev1 and lower(guest_email) = 'gus.zzgl@example.test') = 1
    then ok := ok + 1; else problems := problems || ('a second invite to an address on the list: ' || coalesce(j::text, 'null')); end if;
    if (j2 ->> 'guests')::int = 2 and (j2 ->> 'already')::int = 1
       and (select count(*) from public.guest_invites where event_id = ev1 and lower(guest_email) = 'mo.zzgl@example.test') = 1
       and (select guest_name = 'Lu Zzgl' and guest_email = 'lu.zzgl@example.test' and offline_id = o_lu and invited_by = ada
            from public.guest_invites where event_id = ev1 and offline_id = o_lu)
    then ok := ok + 1; else problems := problems || ('new invites: ' || coalesce(j2::text, 'null')); end if;
    -- and the index holds even for a row written straight in
    st := null;
    begin
      insert into public.guest_invites (event_id, guest_name, guest_email, invited_by) values (ev1, 'Ola Twice', 'ola.zzgl@example.test', ada);
      st := 'inserted';
    exception when unique_violation then st := 'refused'; end;
    if st = 'refused' then ok := ok + 1; else problems := problems || 'an address went on the list twice'::text; end if;
  exception when others then problems := problems || ('one address, one place: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 12. a row inserted the old way (contact only) takes the contact's name and address
  begin
    insert into public.offline_contacts (owner, name, email) values (ada, 'Pat Zzgl', ' Pat@Zzgl.example.test') returning id into o_pat;
    insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev0, o_pat, ada, biz) returning id into g_pat;
    if (select guest_name = 'Pat Zzgl' and guest_email = 'pat@zzgl.example.test' from public.guest_invites where id = g_pat)
    then ok := ok + 1; else problems := problems || 'a row inserted with its contact only wasn''t filled'::text; end if;
  exception when others then problems := problems || ('fill: ' || sqlerrm); end;

  -- 13. the email queue reads the row: it takes up Ola's invite (her contact gone), and whatever it hands out for the
  --     night carries the row's own address and name
  begin
    j := public.guest_invite_emails_due(100);
    if (select email_checked_at is not null from public.guest_invites where id = g_ola)
       and not exists (select 1 from jsonb_array_elements(j) r join public.guest_invites gi on gi.id = (r ->> 'guest_invite_id')::uuid
                       where gi.event_id = ev1 and (r ->> 'email' is distinct from gi.guest_email
                                                    or r ->> 'first_name' is distinct from split_part(gi.guest_name, ' ', 1)))
    then ok := ok + 1; else problems := problems || 'the email queue doesn''t read the guest row'::text; end if;
  exception when others then problems := problems || ('email queue: ' || sqlerrm); end;

  -- 14. Bo's account goes: his contact Kit goes (only a guest list held it), Kit stays on his night's list
  begin
    perform set_config('request.jwt.claims', '{}', true);
    delete from auth.users where id = bo;
    if not exists (select 1 from public.offline_contacts where id = o_kit)
       and (select offline_id is null and guest_name = 'Kit Zzgl' and guest_email = 'kit.zzgl@example.test' and rsvp = 'going'
                   and link_token = t_kit and invited_by = bo from public.guest_invites where id = g_kit)
    then ok := ok + 1; else problems := problems || 'Bo''s account going kept his contact, or took his guest'::text; end if;
    set local role anon;
    j := public.guest_invite_view(t_kit);
    reset role;
    if j ->> 'first_name' = 'Kit' then ok := ok + 1; else problems := problems || ('Kit''s page after Bo went: ' || coalesce(j::text, 'null')); end if;
  exception when others then problems := problems || ('account going: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);

  -- 15. the migration a second time changes nothing
  begin
    select count(*) into n from public.guest_invites where event_id in (ev0, ev1, evb);
-- migration again
    if (select count(*) from public.guest_invites where event_id in (ev0, ev1, evb)) = n
       and (select guest_invite_id from public.business_contacts where id = bc_nia) = nia_inv
       and (select guest_name from public.guest_invites where id = g_ola) = 'Ola Zzgl'
       and position('guest_invites g where g.offline_id' in pg_get_functiondef('private.make_former_member(uuid)'::regprocedure)) = 0
       and (select count(*) from pg_indexes where schemaname = 'public' and tablename = 'guest_invites' and indexdef ~ 'lower\(guest_email\)') = 1
    then ok := ok + 1; else problems := problems || 'the migration a second time changed something'::text; end if;
  exception when others then problems := problems || ('second run: ' || sqlerrm); end;
