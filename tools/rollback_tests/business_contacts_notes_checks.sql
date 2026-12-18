-- Checks for 20261209021134_business_contacts_notes.sql (batch 2, tickets 12-14): the Business contacts list (followers, guests, people
-- a teammate added, people not on the app; a person who is several shows each link; filters), who may read it (admins
-- and team; never a stranger, a follower or another business's admin), emails only when shown, no phone or anyone's own
-- notes in any output, adding through a business list (who and when, the switch, followers always), staying after
-- being taken out of a list and after the adder leaves the team, admin removal recorded not erased, business notes
-- (team reads them with the writer's name; the subject and outsiders never; a member's own notes untouched; gone when
-- the person leaves or deletes their account), no direct table access, and personal lists, my_lists and
-- my_contacts_table unchanged.
-- Anonymous RSVPs and guest invites: an admin of the business sees them (can_manage_event); a team member who isn't an
-- admin sees public RSVPs only, and can't put an anonymous guest in a list either. Also: a guest known only through an
-- invite gets a 'guest' row with their first note and stays after the inviter deletes their contact; a removed row never
-- shows its copied email; the backfill of people already in business lists; list_add's return value; "left" and
-- "can_add" on each row; no notes about someone who took themselves out.
-- 04: still uses writes to the tables groups and group_members (group_id); business_contacts.via_group and the stored value how = 'group'; group_add_filtered (no list name; 04 drops it); the column profile_private.business_groups; the keys groups, facets.groups and links[].via_group from business_contacts_table, and groups from business_contact_remove; the trigger name group_members_offline_check in labels.
-- declare: u_dee uuid; o_ona uuid; bc_ona uuid; bc_gus uuid; b3 uuid; l3 uuid; l3b uuid; u_adm uuid; u_tm uuid; u_fol uuid; u_fsw uuid; u_con uuid; u_sw uuid; u_an uuid; u_mb uuid; u_cx uuid; u_oth uuid; b1 uuid; b2 uuid; l_b uuid; l_p uuid; ev1 uuid; ev2 uuid; ev_c uuid; ev_o uuid; o_olive uuid; o_gus uuid; o_pia uuid; bc_olive uuid; cl_adm text; cl_tm text; cl_fol text; cl_fsw text; cl_con text; cl_oth text; j jsonb; rw jsonb; nt jsonb; names text[]; cnt int; adm_m1 boolean; adm_m2 boolean; tm_m1 boolean; tm_m2 boolean; note_tm uuid; note_tm2 uuid; note_gus uuid; note_ol uuid; note_self uuid; note_ada uuid; note_ona uuid; bc_ona2 uuid; u_real uuid; u_realb uuid; scan text := '';
  u_adm := gen_random_uuid(); u_tm := gen_random_uuid(); u_fol := gen_random_uuid(); u_fsw := gen_random_uuid(); u_con := gen_random_uuid();
  u_sw := gen_random_uuid(); u_an := gen_random_uuid(); u_mb := gen_random_uuid(); u_cx := gen_random_uuid(); u_oth := gen_random_uuid();
  u_dee := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', v.em, now(), '{}', '{}', now(), now()
  from (values (u_adm, 'zzbc.adm@example.test'), (u_tm, 'zzbc.tm@example.test'), (u_fol, 'zzbc.fol@example.test'), (u_fsw, 'zzbc.fsw@example.test'),
               (u_con, 'zzbc.con@example.test'), (u_sw, 'zzbc.sw@example.test'), (u_an, 'zzbc.an@example.test'), (u_mb, 'zzbc.mb@example.test'),
               (u_cx, 'zzbc.cx@example.test'), (u_oth, 'zzbc.oth@example.test'), (u_dee, 'zzbc.dee@example.test')) v(id, em);
  insert into public.profiles (id, handle, first_name, last_name, city, roles, searchable, locale)
  select v.id, 'zzbc_' || substr(replace(v.id::text, '-', ''), 1, 10), v.fn, 'Zzbcqa', v.city, v.roles, true, 'en'
  from (values (u_adm, 'Ada', 'Lima', 'Label boss'), (u_tm, 'Tom', 'Lima', 'Booker'), (u_fol, 'Fay', 'Oslo', 'A&R, Sync'),
               (u_fsw, 'Finn', 'Oslo', 'DJ'), (u_con, 'Cora', 'Lima', 'Producer'), (u_sw, 'Sol', 'Lima', 'Producer'),
               (u_an, 'Ani', 'Bonn', 'Writer'), (u_mb, 'Max', 'Bonn', 'Writer'), (u_cx, 'Cy', 'Rome', 'Writer'), (u_oth, 'Otto', 'Rome', 'Manager'),
               (u_dee, 'Dee', 'Lima', 'Singer')) v(id, fn, city, roles);
  -- Zzbc Records (b1): Ada admin, Tom team. Zzbc Two (b2): Otto admin, Cora on its team.
  insert into public.businesses (name, handle, created_by) values ('Zzbc Records', 'zzbc' || substr(md5(random()::text), 1, 8), u_adm) returning id into b1;
  insert into public.businesses (name, handle, created_by) values ('Zzbc Two', 'zzbct' || substr(md5(random()::text), 1, 8), u_oth) returning id into b2;
  insert into public.business_members (business_id, profile_id, role) values (b1, u_adm, 'admin'), (b2, u_oth, 'admin') on conflict do nothing;
  insert into public.business_members (business_id, profile_id, role) values (b1, u_tm, 'team'), (b2, u_con, 'team') on conflict do nothing;
  -- Fay and Finn follow b1. Fay shows her email; Finn and Sol have the switch off; Cora's phone is planted.
  insert into public.business_follows (business_id, profile_id) values (b1, u_fol), (b1, u_fsw);
  insert into public.profile_private (id, channels, card_shows, business_groups) values
    (u_fol, '{}', '{"email":true}', true), (u_fsw, '{}', '{"email":false}', false), (u_sw, '{}', '{"email":false}', false),
    (u_mb, '{}', '{"email":false}', false),
    (u_con, '{"whatsapp":"+64 21 555 0199","signal":"+64 21 555 0199"}', '{"email":false}', true)
  on conflict (id) do update set channels = excluded.channels, card_shows = excluded.card_shows, business_groups = excluded.business_groups;
  -- Tom's own contacts: Cora, Sol and Finn connected; Tom's private how-we-met on Cora; three not on the app
  insert into public.connections (requester, addressee, status, source, accepted_at)
  values (u_tm, u_con, 'accepted', 'app', now()), (u_tm, u_sw, 'accepted', 'app', now()), (u_fsw, u_tm, 'accepted', 'app', now()),
         (u_tm, u_dee, 'accepted', 'app', now());
  insert into public.contact_notes (owner, contact, how_met) values (u_tm, u_con, 'ZZPLANTED how we met');
  -- Olive's row is the one the code copies from: a phone number and a private note planted on it
  insert into public.offline_contacts (owner, name, company, roles, email, notes)
  values (u_tm, 'Olive Zzbcqa', 'ZZPLANTED call +64 21 555 0177', 'Host', 'Olive.Zzbc@Example.test', 'ZZPLANTED olive note, mobile +64 21 555 0177') returning id into o_olive;
  insert into public.offline_contacts (owner, name, email, notes) values (u_tm, 'Ona Zzbcqa', 'ona.zzbc@example.test', 'ZZPLANTED ona note') returning id into o_ona;
  insert into public.offline_contacts (owner, name, email, notes) values (u_tm, 'Gus Zzbcqa', 'gus.zzbc@example.test', 'ZZPLANTED gus note') returning id into o_gus;
  insert into public.offline_contacts (owner, name, email) values (u_tm, 'Pia Zzbcqa', 'pia.zzbc@example.test') returning id into o_pia;
  -- b1's events: ev1 past, ev2 to come, ev_c cancelled. ev_o is b2's.
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (u_adm, b1, 'Zzbc night one', now() - interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev1;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (u_adm, b1, 'Zzbc night two', now() + interval '5 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev2;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (u_adm, b1, 'Zzbc called off', now() - interval '3 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev_c;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city) values (u_oth, b2, 'Zzbc elsewhere', now() - interval '2 days', 'Pacific/Auckland', 'Bar', 'Rome') returning id into ev_o;
  -- Fay going to both (public); Ani going anonymously; Max maybe at ev2 and checked in at ev1 though not going;
  -- Cy only at the cancelled one and at b2's. Gus (Tom's contact, not on the app) said going to a guest invite.
  insert into public.rsvps (event_id, profile_id, status, visibility) values
    (ev1, u_fol, 'going', 'public'), (ev2, u_fol, 'going', 'public'), (ev1, u_an, 'going', 'anonymous'), (ev2, u_mb, 'maybe', 'public'),
    (ev_c, u_cx, 'going', 'public'), (ev_o, u_cx, 'going', 'public');
  -- called off after people answered: an RSVP to an event that is already cancelled is refused (20261212222409_deletion_works.sql)
  update public.events set cancelled = true where id = ev_c;
  insert into public.rsvps (event_id, profile_id, status, visibility, checked_in_at) values (ev1, u_mb, 'not_going', 'public', now() - interval '5 days');
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev2, o_gus, u_tm, b1);
  update public.guest_invites set rsvp = 'going', rsvp_at = now() where event_id = ev2 and offline_id = o_gus;
  insert into public.groups (owner, business_id, name, created_by) values (null, b1, 'Zzbc label list', u_adm) returning id into l_b;
  insert into public.groups (owner, name, created_by) values (u_tm, 'Zzbc Tom personal', u_tm) returning id into l_p;
  cl_adm := json_build_object('sub', u_adm, 'role', 'authenticated')::text; cl_tm := json_build_object('sub', u_tm, 'role', 'authenticated')::text;
  cl_fol := json_build_object('sub', u_fol, 'role', 'authenticated')::text; cl_fsw := json_build_object('sub', u_fsw, 'role', 'authenticated')::text;
  cl_con := json_build_object('sub', u_con, 'role', 'authenticated')::text; cl_oth := json_build_object('sub', u_oth, 'role', 'authenticated')::text;
  -- who can manage b1's events (the rule the list follows for anonymous RSVPs and guest invites)
  perform set_config('request.jwt.claims', cl_adm, true);
  adm_m1 := private.can_manage_event(ev1); adm_m2 := private.can_manage_event(ev2);
  if adm_m1 and adm_m2 then ok := ok + 1; else problems := problems || 'premise: the business admin can''t manage its own events (can_manage_event false)'::text; end if;

  -- 1. the tables: no grants for strangers, members or public; RLS on, no policies; every foreign key indexed
  if not exists (select 1 from pg_class t, aclexplode(t.relacl) a
                 where t.oid in ('public.business_contacts'::regclass, 'public.business_notes'::regclass)
                   and a.grantee in (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid))
  then ok := ok + 1; else problems := problems || ('table grants for strangers or members: ' || (
    select string_agg(t.relname || ' ' || a.privilege_type || ' to ' || coalesce(nullif(a.grantee, 0)::regrole::text, 'public'), ', ')
    from pg_class t, aclexplode(t.relacl) a where t.oid in ('public.business_contacts'::regclass, 'public.business_notes'::regclass)
      and a.grantee in (0, 'anon'::regrole::oid, 'authenticated'::regrole::oid))); end if;
  if (select bool_and(relrowsecurity) from pg_class where oid in ('public.business_contacts'::regclass, 'public.business_notes'::regclass))
     and not exists (select 1 from pg_policy where polrelid in ('public.business_contacts'::regclass, 'public.business_notes'::regclass))
  then ok := ok + 1; else problems := problems || 'RLS off, or a policy exists, on business_contacts or business_notes'::text; end if;
  select count(*) into cnt from pg_constraint k
  where k.contype = 'f' and k.conrelid in ('public.business_contacts'::regclass, 'public.business_notes'::regclass)
    and not exists (select 1 from pg_index i where i.indrelid = k.conrelid and i.indkey[0] = k.conkey[1]);
  if cnt = 0 then ok := ok + 1; else problems := problems || format('%s foreign keys without an index', cnt); end if;
  -- functions: members only; helpers closed
  if (select bool_and(has_function_privilege('authenticated', f::regprocedure, 'execute') and not has_function_privilege('anon', f::regprocedure, 'execute'))
      from unnest(array['public.business_contacts_table(uuid, text, jsonb, text, text, int, int)', 'public.business_contact_remove(uuid, uuid)',
                        'public.business_notes_list(uuid, uuid)', 'public.business_note_add(uuid, uuid, text, date)', 'public.business_note_delete(uuid)',
                        'public.list_add(uuid, uuid[])', 'public.leave_business_lists(uuid)']) f)
  then ok := ok + 1; else problems := problems || 'function grants (members should call, strangers not)'::text; end if;
  if not exists (select 1 from pg_proc p where p.pronamespace = 'private'::regnamespace
                 and p.proname in ('business_contact_links', 'business_contacts_record', 'business_note_json', 'business_contact_same')
                 and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')))
  then ok := ok + 1; else problems := problems || 'private helpers callable by members or strangers'::text; end if;

  -- 2. a stranger (signed out): nothing
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform public.business_contacts_table(b1); problems := problems || 'a stranger can read the list'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.business_notes_list(b1, u_fol); problems := problems || 'a stranger can read notes'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform 1 from public.business_contacts limit 1; problems := problems || 'a stranger can read business_contacts'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform 1 from public.business_notes limit 1; problems := problems || 'a stranger can read business_notes'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;

  -- 3. a follower, and another business's admin: refused, never an empty list
  set local role authenticated;
  foreach rw in array array[jsonb_build_object('who', 'a follower', 'cl', cl_fol), jsonb_build_object('who', 'another business''s admin', 'cl', cl_oth)] loop
    perform set_config('request.jwt.claims', rw ->> 'cl', true);
    begin perform public.business_contacts_table(b1); problems := problems || ((rw ->> 'who') || ' can read the list');
    exception when insufficient_privilege then ok := ok + 1; end;
    begin perform public.business_notes_list(b1, u_fol); problems := problems || ((rw ->> 'who') || ' can read notes');
    exception when insufficient_privilege then ok := ok + 1; end;
    begin perform public.business_note_add(b1, u_fol, 'zz'); problems := problems || ((rw ->> 'who') || ' can add a note');
    exception when insufficient_privilege then ok := ok + 1; end;
    begin perform public.business_contact_remove(b1, u_fsw); problems := problems || ((rw ->> 'who') || ' can remove a contact');
    exception when insufficient_privilege then ok := ok + 1; end;
    begin perform 1 from public.business_contacts limit 1; problems := problems || ((rw ->> 'who') || ' can read business_contacts');
    exception when insufficient_privilege then ok := ok + 1; end;
    begin perform 1 from public.business_notes limit 1; problems := problems || ((rw ->> 'who') || ' can read business_notes');
    exception when insufficient_privilege then ok := ok + 1; end;
  end loop;

  -- 4. the admin's list before anyone is added: followers and guests. Fay is both; Ani anonymous (admin runs the event);
  --    Max maybe and checked in; Gus not on the app through a guest invite. Never Cy (cancelled, other business).
  perform set_config('request.jwt.claims', cl_adm, true);
  j := public.business_contacts_table(b1);
  scan := scan || j::text;
  select coalesce(array_agg(v ->> 'name' order by v ->> 'name'), '{}') into names from jsonb_array_elements(j -> 'rows') v;
  if names = (select array_agg(z order by z) from unnest(array['Ani Zzbcqa', 'Fay Zzbcqa', 'Finn Zzbcqa', 'Gus Zzbcqa', 'Max Zzbcqa']) z)
     and (j ->> 'total')::int = 5
  then ok := ok + 1; else problems := problems || ('admin list ' || names::text); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_fol::text;
  if jsonb_path_query_array(rw -> 'links', '$[*].type') = '["follower","guest"]'::jsonb
     and (rw -> 'links' -> 1 ->> 'events')::int = 2 and rw -> 'links' -> 1 -> 'last_event' ->> 'id' = ev2::text
     and rw ->> 'kind' = 'member' and rw ->> 'email' = 'zzbc.fol@example.test' and not (rw ->> 'email_hidden')::boolean
  then ok := ok + 1; else problems := problems || ('follower and guest row ' || coalesce(rw::text, 'missing')); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_mb::text;
  if jsonb_path_query_array(rw -> 'links', '$[*].type') = '["guest"]'::jsonb and (rw -> 'links' -> 0 ->> 'events')::int = 2
     and rw -> 'email' = 'null'::jsonb and (rw ->> 'email_hidden')::boolean
  then ok := ok + 1; else problems := problems || ('maybe and checked-in row ' || coalesce(rw::text, 'missing')); end if;
  -- Max has the switch off and doesn't follow: can't be added; Finn has it off but follows: can; nobody has left
  if rw -> 'can_add' = 'false'::jsonb and rw -> 'left' = 'false'::jsonb
     and (select v -> 'can_add' = 'true'::jsonb and v -> 'left' = 'false'::jsonb from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_fsw::text)
     and (select v -> 'can_add' = 'true'::jsonb from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_fol::text)
     and (select v -> 'can_add' = 'false'::jsonb from jsonb_array_elements(j -> 'rows') v where v ->> 'name' = 'Gus Zzbcqa')
  then ok := ok + 1; else problems := problems || ('can_add / left ' || (j -> 'rows')::text); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'name' = 'Gus Zzbcqa';
  if rw ->> 'id' = o_gus::text and rw ->> 'kind' = 'not_on_app' and jsonb_path_query_array(rw -> 'links', '$[*].type') = '["guest","not_on_app"]'::jsonb
     and rw -> 'email' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('guest not on the app (name only) ' || coalesce(rw::text, 'missing')); end if;
  if j -> 'counts' = '{"all":5,"follower":2,"guest":4,"added":0,"not_on_app":1,"stopped":0}'::jsonb   -- "stopped" since directory_no_spam
  then ok := ok + 1; else problems := problems || ('counts ' || (j -> 'counts')::text); end if;

  -- 5. filters narrow, and combine
  j := public.business_contacts_table(b1, null, '{"link":"follower"}');
  select coalesce(array_agg(v ->> 'name' order by v ->> 'name'), '{}') into names from jsonb_array_elements(j -> 'rows') v;
  if names = (select array_agg(z order by z) from unnest(array['Fay Zzbcqa', 'Finn Zzbcqa']) z) and (j -> 'counts' ->> 'all')::int = 5
  then ok := ok + 1; else problems := problems || ('link follower ' || names::text); end if;
  j := public.business_contacts_table(b1, null, '{"link":"guest"}');
  select coalesce(array_agg(v ->> 'name' order by v ->> 'name'), '{}') into names from jsonb_array_elements(j -> 'rows') v;
  if names = (select array_agg(z order by z) from unnest(array['Ani Zzbcqa', 'Fay Zzbcqa', 'Gus Zzbcqa', 'Max Zzbcqa']) z)
  then ok := ok + 1; else problems := problems || ('link guest ' || names::text); end if;
  j := public.business_contacts_table(b1, null, '{"link":"not_on_app"}');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'name' = 'Gus Zzbcqa' then ok := ok + 1; else problems := problems || ('link not_on_app ' || (j ->> 'total')); end if;
  j := public.business_contacts_table(b1, null, '{"link":"added"}');
  if (j ->> 'total')::int = 0 then ok := ok + 1; else problems := problems || 'link added before anyone was added'::text; end if;
  j := public.business_contacts_table(b1, null, '{"city":"oslo","role":"SYNC"}');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = u_fol::text then ok := ok + 1; else problems := problems || ('city and role ' || (j ->> 'total')); end if;
  j := public.business_contacts_table(b1, 'finn zzbc', '{}');
  if (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = u_fsw::text then ok := ok + 1; else problems := problems || ('search ' || (j ->> 'total')); end if;
  j := public.business_contacts_table(b1, 'gus', '{"link":"guest"}', 'name', 'desc', 1, 0);
  if (j ->> 'total')::int = 1 and jsonb_array_length(j -> 'rows') = 1 then ok := ok + 1; else problems := problems || 'search finds someone not on the app by name'::text; end if;
  j := public.business_contacts_table(b1, null, '{}', 'name', 'desc', 2, 1);
  select coalesce(array_agg(v ->> 'name'), '{}') into names from jsonb_array_elements(j -> 'rows') v;
  if names = array['Gus Zzbcqa', 'Finn Zzbcqa'] then ok := ok + 1; else problems := problems || ('sort and paging ' || names::text); end if;

  -- 6. Tom, team but not an admin: public RSVPs only. Not Ani (anonymous) and not Gus (a guest invite: managers only).
  perform set_config('request.jwt.claims', cl_tm, true);
  j := public.business_contacts_table(b1);
  scan := scan || j::text;
  select coalesce(array_agg(v ->> 'name' order by v ->> 'name'), '{}') into names from jsonb_array_elements(j -> 'rows') v;
  if names = (select array_agg(z order by z) from unnest(array['Fay Zzbcqa', 'Finn Zzbcqa', 'Max Zzbcqa']) z)
  then ok := ok + 1; else problems := problems || ('team list (should be public RSVPs only) ' || names::text); end if;

  -- 7. Tom adds people to the label's list: Cora (his contact), Sol (switch off: refused), Finn (switch off but follows),
  --    and Olive (his contact not on the app: a business contact, not a list member). Members still can't write directly.
  begin insert into public.business_contacts (business_id, member_id) values (b1, u_sw); problems := problems || 'a team member can insert into business_contacts'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin update public.business_contacts set removed_at = now(); problems := problems || 'a team member can update business_contacts'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin delete from public.business_notes; problems := problems || 'a team member can delete business_notes'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin insert into public.business_notes (business_id, member_id, body) values (b1, u_fol, 'zz'); problems := problems || 'a team member can insert into business_notes'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  cnt := public.list_add(l_b, array[u_con, u_sw, u_fsw, o_olive]);
  if cnt = 2 then ok := ok + 1; else problems := problems || format('list_add on a business list returned %s, expected 2 (members put in the list)', cnt); end if;
  reset role;
  if exists (select 1 from public.business_contacts c where c.business_id = b1 and c.member_id = u_con and c.added_by = u_tm and c.via_group = l_b
             and c.how = 'group' and c.added_at > now() - interval '1 minute' and c.removed_at is null)
     and exists (select 1 from public.business_contacts c where c.business_id = b1 and c.member_id = u_fsw and c.added_by = u_tm)
  then ok := ok + 1; else problems := problems || 'adding through a business list didn''t record who and when'::text; end if;
  select id into bc_olive from public.business_contacts c where c.business_id = b1 and c.offline_id = o_olive and c.removed_at is null;
  if bc_olive is not null and (select c.name = 'Olive Zzbcqa' and c.email = 'Olive.Zzbc@Example.test' and c.member_id is null and c.added_by = u_tm
                               from public.business_contacts c where c.id = bc_olive)
     and not exists (select 1 from public.list_members gm where gm.list_id = l_b and gm.offline_id is not null)
  then ok := ok + 1; else problems := problems || 'Olive (not on the app) wasn''t stored with name and email, or went in the list'::text; end if;
  if not exists (select 1 from public.list_members gm where gm.list_id = l_b and gm.profile_id = u_sw)
     and not exists (select 1 from public.business_contacts c where c.business_id = b1 and c.member_id = u_sw)
     and exists (select 1 from public.list_members gm where gm.list_id = l_b and gm.profile_id = u_fsw)
  then ok := ok + 1; else problems := problems || 'the switch: Sol (off) got in, or Finn (off but follows) didn''t'::text; end if;
  -- adding again changes nothing
  perform set_config('request.jwt.claims', cl_tm, true);
  set local role authenticated;
  cnt := public.list_add(l_b, array[u_con, o_olive]);
  reset role;
  if cnt = 0 and (select count(*) from public.business_contacts c where c.business_id = b1 and (c.member_id = u_con or c.offline_id = o_olive)) = 2
  then ok := ok + 1; else problems := problems || format('adding again made more rows (returned %s)', cnt); end if;
  -- the anonymous guest: Tom can't put Ani in a list by either route; Ada (admin) can
  perform set_config('request.jwt.claims', cl_tm, true);
  set local role authenticated;
  cnt := public.list_add(l_b, array[u_an]);
  if cnt = 0 and public.group_add_filtered(l_b, 'ani zzbcqa') = 0 then ok := ok + 1;
  else problems := problems || 'a non-admin teammate put an anonymous guest in a list'::text; end if;
  -- group_add_filtered records the contact (Dee, Tom's contact) and refuses Sol (switch off, doesn't follow)
  cnt := public.group_add_filtered(l_b, 'dee zzbcqa');
  if cnt = 1 and public.group_add_filtered(l_b, 'sol zzbcqa') = 0 then ok := ok + 1;
  else problems := problems || format('group_add_filtered: Dee %s, or Sol got in', cnt); end if;
  perform set_config('request.jwt.claims', cl_adm, true);
  cnt := public.list_add(l_b, array[u_an]);
  if cnt = 1 then ok := ok + 1; else problems := problems || 'the admin couldn''t put an anonymous guest in a list'::text; end if;
  j := public.business_contact_remove(b1, u_an);   -- back as before: Ani only a guest
  scan := scan || j::text;
  reset role;
  if exists (select 1 from public.business_contacts c where c.business_id = b1 and c.member_id = u_dee and c.added_by = u_tm and c.via_group = l_b and c.removed_at is null)
     and not exists (select 1 from public.business_contacts c where c.business_id = b1 and c.member_id = u_sw)
     and not exists (select 1 from public.list_members gm where gm.list_id = l_b and gm.profile_id in (u_sw, u_an))
  then ok := ok + 1; else problems := problems || 'group_add_filtered didn''t record Dee, or Sol or Ani stayed in'::text; end if;

  -- 8. what the admin sees now: Added by Tom, with the list; Cora's email hidden; Olive's name and email
  perform set_config('request.jwt.claims', cl_adm, true);
  set local role authenticated;
  j := public.business_contacts_table(b1);
  scan := scan || j::text;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_con::text;
  if jsonb_path_query_array(rw -> 'links', '$[*].type') = '["added"]'::jsonb and rw -> 'links' -> 0 ->> 'by_name' = 'Tom Zzbcqa'
     and rw -> 'links' -> 0 ->> 'by_id' = u_tm::text and rw -> 'links' -> 0 -> 'via_group' ->> 'id' = l_b::text
     and rw -> 'email' = 'null'::jsonb and (rw ->> 'email_hidden')::boolean
     and rw -> 'groups' = jsonb_build_array(jsonb_build_object('id', l_b, 'name', 'Zzbc label list'))
  then ok := ok + 1; else problems := problems || ('added member row ' || coalesce(rw::text, 'missing')); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = bc_olive::text;
  if rw ->> 'kind' = 'not_on_app' and jsonb_path_query_array(rw -> 'links', '$[*].type') = '["added","not_on_app"]'::jsonb
     and rw ->> 'email' = 'Olive.Zzbc@Example.test' and rw ->> 'name' = 'Olive Zzbcqa'
  then ok := ok + 1; else problems := problems || ('added, not on the app ' || coalesce(rw::text, 'missing')); end if;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_fsw::text;
  if jsonb_path_query_array(rw -> 'links', '$[*].type') = '["follower","added"]'::jsonb then ok := ok + 1;
  else problems := problems || ('follower and added ' || coalesce(rw::text, 'missing')); end if;
  j := public.business_contacts_table(b1, null, '{"link":"added"}');
  select coalesce(array_agg(v ->> 'name' order by v ->> 'name'), '{}') into names from jsonb_array_elements(j -> 'rows') v;
  if names = (select array_agg(z order by z) from unnest(array['Cora Zzbcqa', 'Dee Zzbcqa', 'Finn Zzbcqa', 'Olive Zzbcqa']) z) then ok := ok + 1;
  else problems := problems || ('link added ' || names::text); end if;
  j := public.business_contacts_table(b1, null, jsonb_build_object('list', l_b));
  select coalesce(array_agg(v ->> 'name' order by v ->> 'name'), '{}') into names from jsonb_array_elements(j -> 'rows') v;
  if names = (select array_agg(z order by z) from unnest(array['Cora Zzbcqa', 'Dee Zzbcqa', 'Finn Zzbcqa']) z)
     and j -> 'facets' -> 'groups' = jsonb_build_array(jsonb_build_object('id', l_b, 'name', 'Zzbc label list'))
  then ok := ok + 1; else problems := problems || ('list filter ' || names::text); end if;

  -- 9. taking Cora out of the list leaves her in the business contacts
  perform set_config('request.jwt.claims', cl_tm, true);
  perform public.list_remove(l_b, array[u_con]);
  j := public.business_contacts_table(b1, null, '{"link":"added"}');
  if j -> 'rows' @> jsonb_build_array(jsonb_build_object('id', u_con)) then ok := ok + 1;
  else problems := problems || 'taken out of the list, Cora left the business contacts'::text; end if;
  -- a business contact can go back in a list even for a teammate she isn't connected to (Ada)
  perform set_config('request.jwt.claims', cl_adm, true);
  if public.list_add(l_b, array[u_con]) = 1 and public.list_remove(l_b, array[u_con]) = 1 then ok := ok + 1;
  else problems := problems || 'Ada couldn''t put Cora (a business contact, not her own) in the list'::text; end if;
  perform set_config('request.jwt.claims', cl_tm, true);

  -- 10. personal lists unchanged: no business contacts, contacts not on the app go in, my_lists and Contacts as before
  cnt := public.list_add(l_p, array[u_con, o_pia]);
  if cnt = 2 then ok := ok + 1; else problems := problems || format('personal list_add returned %s, expected 2', cnt); end if;
  if (select (g ->> 'count')::int from jsonb_array_elements(public.my_lists(null)) g where g ->> 'id' = l_p::text) = 2
     and public.my_lists(b1) @> jsonb_build_array(jsonb_build_object('id', l_b))
  then ok := ok + 1; else problems := problems || 'my_lists changed'::text; end if;
  j := public.my_contacts_table('all', 'zzbcqa', '{}', 'name', 'asc', 50, 0);
  if (j ->> 'total')::int = 8 and (select v ->> 'phone' from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_con::text) = '+64 21 555 0199'
  then ok := ok + 1; else problems := problems || ('my_contacts_table for Tom ' || (j ->> 'total')); end if;
  reset role;
  if (select count(*) from public.business_contacts c where c.business_id = b1 and c.member_id = u_con) = 1
     and not exists (select 1 from public.business_contacts c where c.offline_id = o_pia)
  then ok := ok + 1; else problems := problems || 'a personal list made business contacts'::text; end if;
  -- the personal-list check (now only on writes to group_id or offline_id) still refuses a contact in a business list
  begin insert into public.group_members (group_id, offline_id, added_by) values (l_b, o_olive, u_tm);
    problems := problems || 'a contact not on the app went in a business list directly (group_members_offline_check)'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin update public.group_members set group_id = l_b where group_id = l_p and offline_id = o_pia;
    problems := problems || 'a contact not on the app was moved into a business list (group_members_offline_check)'::text;
  exception when insufficient_privilege then ok := ok + 1; end;

  -- 11. business notes: Tom writes, Ada reads with his name; wrong person, empty or too long refused
  perform set_config('request.jwt.claims', cl_tm, true);
  set local role authenticated;
  nt := public.business_note_add(b1, u_con, 'Met at the Lima night', current_date - 10);
  scan := scan || nt::text;
  note_tm := (nt ->> 'id')::uuid;
  if nt ->> 'author_name' = 'Tom Zzbcqa' and nt ->> 'noted_on' = (current_date - 10)::text and (nt ->> 'can_delete')::boolean
  then ok := ok + 1; else problems := problems || ('note added ' || nt::text); end if;
  note_tm2 := (public.business_note_add(b1, u_con, 'Second note') ->> 'id')::uuid;
  note_ol := (public.business_note_add(b1, bc_olive, 'Olive runs the Tuesday night') ->> 'id')::uuid;
  begin perform public.business_note_add(b1, u_sw, 'Not on the list'); problems := problems || 'a note on someone not on the list'::text;
  exception when no_data_found then ok := ok + 1; end;
  begin perform public.business_note_add(b1, u_con, '   '); problems := problems || 'an empty note'::text;
  exception when invalid_parameter_value then ok := ok + 1; end;
  begin perform public.business_note_add(b1, u_con, repeat('x', 2001)); problems := problems || 'a note over 2,000 characters'::text;
  exception when invalid_parameter_value then ok := ok + 1; end;
  begin perform public.business_note_add(b1, u_con, 'From the future', current_date + 1); problems := problems || 'a note dated after today'::text;
  exception when invalid_parameter_value then
    if sqlerrm = 'note date' then ok := ok + 1; else problems := problems || ('a note dated after today: ' || sqlerrm); end if;
  end;
  perform set_config('request.jwt.claims', cl_adm, true);
  nt := public.business_notes_list(b1, u_con);
  scan := scan || nt::text;
  if jsonb_array_length(nt) = 2 and nt -> 1 ->> 'body' = 'Met at the Lima night' and nt -> 1 ->> 'author_name' = 'Tom Zzbcqa'
     and (nt -> 1 ->> 'can_delete')::boolean
  then ok := ok + 1; else problems := problems || ('admin reads notes ' || nt::text); end if;
  -- Gus, known only through Tom's invite: the first note stores him as a 'guest' row (name only), not on Tom's contact
  nt := public.business_note_add(b1, o_gus, 'Gus came with Tom', current_date);
  scan := scan || nt::text;
  note_gus := (nt ->> 'id')::uuid;
  nt := public.business_notes_list(b1, o_gus);
  scan := scan || nt::text;
  if jsonb_array_length(nt) = 1 then ok := ok + 1; else problems := problems || 'note on a guest not on the app'::text; end if;
  j := public.business_contacts_table(b1);
  scan := scan || j::text;
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'name' = 'Gus Zzbcqa';
  bc_gus := (rw ->> 'id')::uuid;
  if bc_gus is distinct from o_gus and jsonb_path_query_array(rw -> 'links', '$[*].type') = '["guest","not_on_app"]'::jsonb
     and rw -> 'email' = 'null'::jsonb and (rw ->> 'notes')::int = 1
     and jsonb_array_length(public.business_notes_list(b1, bc_gus)) = 1
  then ok := ok + 1; else problems := problems || ('Gus after his first note ' || coalesce(rw::text, 'missing')); end if;
  if (select (v ->> 'notes')::int from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_con::text) = 2
     and (select (v ->> 'notes')::int from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = bc_olive::text) = 1
     and (select (v ->> 'notes')::int from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_fol::text) = 0
     and position('Met at the Lima' in j::text) = 0
  then ok := ok + 1; else problems := problems || 'note counts on the list (or note text in it)'::text; end if;
  -- deleting: the author, or an admin; a teammate who didn't write it can't
  perform set_config('request.jwt.claims', cl_tm, true);
  begin perform public.business_note_delete(note_gus); problems := problems || 'a teammate deleted someone else''s note'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  perform set_config('request.jwt.claims', cl_adm, true);
  if public.business_note_delete(note_tm2) then ok := ok + 1; else problems := problems || 'an admin can''t delete a note'::text; end if;
  -- the subject (on another business's team) and outsiders never read them; Tom's own how-we-met is untouched
  perform set_config('request.jwt.claims', cl_con, true);
  begin perform public.business_notes_list(b1, u_con); problems := problems || 'the subject read the notes about them'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.business_contacts_table(b1); problems := problems || 'the subject (on another business''s team) read b1''s list'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  perform set_config('request.jwt.claims', cl_oth, true);
  begin perform public.business_notes_list(b1, u_con); problems := problems || 'another business''s admin read the notes'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  if exists (select 1 from public.business_contacts c where c.id = bc_gus and c.how = 'guest' and c.email is null
             and c.offline_id = o_gus and c.added_by = u_adm and c.name = 'Gus Zzbcqa')
  then ok := ok + 1; else problems := problems || 'Gus''s guest row (name only, the note''s writer)'::text; end if;
  if (select how_met from public.contact_notes where owner = u_tm and contact = u_con) = 'ZZPLANTED how we met'
  then ok := ok + 1; else problems := problems || 'Tom''s own note on Cora changed'::text; end if;

  -- 12. no phone, how-we-met or anyone's own notes in anything the team was given
  if position('555 0199' in scan) = 0 and position('555 0177' in scan) = 0 and position('ZZPLANTED' in scan) = 0
     and position('gus.zzbc' in scan) = 0
  then ok := ok + 1; else problems := problems || 'a phone number, a private note or a teammate''s contact email leaked into the output'::text; end if;

  -- 13. only an admin removes; removal is recorded; a follower and guest stays through those links
  perform set_config('request.jwt.claims', cl_tm, true);
  set local role authenticated;
  begin perform public.business_contact_remove(b1, u_con); problems := problems || 'a team member removed someone'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  perform public.list_add(l_b, array[u_fol]);
  perform set_config('request.jwt.claims', cl_adm, true);
  j := public.business_contact_remove(b1, bc_gus);
  if j = '{"removed":false,"groups":0}'::jsonb then ok := ok + 1; else problems := problems || ('removing a guest row ' || j::text); end if;
  j := public.business_contact_remove(b1, u_con);
  if j = '{"removed":true,"groups":0}'::jsonb then ok := ok + 1; else problems := problems || ('remove Cora ' || j::text); end if;
  j := public.business_contact_remove(b1, u_fol);
  if j = '{"removed":true,"groups":1}'::jsonb then ok := ok + 1; else problems := problems || ('remove Fay ' || j::text); end if;
  j := public.business_contacts_table(b1);
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_fol::text;
  if not (j -> 'rows' @> jsonb_build_array(jsonb_build_object('id', u_con)))
     and jsonb_path_query_array(rw -> 'links', '$[*].type') = '["follower","guest"]'::jsonb and rw -> 'groups' = 'null'::jsonb
  then ok := ok + 1; else problems := problems || ('after removal ' || coalesce(rw::text, 'Fay missing')); end if;
  reset role;
  if exists (select 1 from public.business_contacts c where c.business_id = b1 and c.member_id = u_con and c.removed_by = u_adm and c.removed_at is not null and c.added_by = u_tm)
     and (select count(*) from public.business_notes n where n.business_id = b1 and n.member_id = u_con) = 1
  then ok := ok + 1; else problems := problems || 'removal erased the record or the notes'::text; end if;
  -- a removed row never shows its copied email: Tom adds Ona, she's also a guest through his invite, Ada removes her
  perform set_config('request.jwt.claims', cl_tm, true);
  set local role authenticated;
  cnt := public.list_add(l_b, array[o_ona]);
  reset role;
  select c.id into bc_ona from public.business_contacts c where c.business_id = b1 and c.offline_id = o_ona and c.removed_at is null;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id) values (ev2, o_ona, u_tm, b1);
  update public.guest_invites set rsvp = 'going', rsvp_at = now() where event_id = ev2 and offline_id = o_ona;
  perform set_config('request.jwt.claims', cl_adm, true);
  set local role authenticated;
  j := public.business_contacts_table(b1, 'ona');
  if cnt = 0 and j -> 'rows' -> 0 ->> 'email' = 'ona.zzbc@example.test' then ok := ok + 1;
  else problems := problems || format('Ona added (returned %s, expected 0: not on the app isn''t counted) %s', cnt, j -> 'rows'); end if;
  note_ona := (public.business_note_add(b1, bc_ona, 'Ona note from Ada') ->> 'id')::uuid;
  j := public.business_contact_remove(b1, bc_ona);
  j := public.business_contacts_table(b1);
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'name' = 'Ona Zzbcqa';
  if rw ->> 'id' = bc_ona::text and rw -> 'email' = 'null'::jsonb and jsonb_path_query_array(rw -> 'links', '$[*].type') = '["guest","not_on_app"]'::jsonb
     and position('ona.zzbc' in j::text) = 0
  then ok := ok + 1; else problems := problems || ('removed, still a guest: ' || coalesce(rw::text, 'Ona missing')); end if;
  reset role;

  -- 13c. notes follow someone not on the app across rows: Ada noted Ona, removed her, and Tom adds her again (a new row).
  --      The new row still shows Ada's note; b2 never sees it.
  perform set_config('request.jwt.claims', cl_tm, true);
  set local role authenticated;
  perform public.list_add(l_b, array[o_ona]);
  reset role;
  select c.id into bc_ona2 from public.business_contacts c where c.business_id = b1 and c.offline_id = o_ona and c.removed_at is null;
  perform set_config('request.jwt.claims', cl_adm, true);
  set local role authenticated;
  nt := public.business_notes_list(b1, bc_ona2);
  j := public.business_contacts_table(b1, 'ona');
  if bc_ona2 is not null and bc_ona2 <> bc_ona and jsonb_array_length(nt) = 1 and nt -> 0 ->> 'id' = note_ona::text
     and (j ->> 'total')::int = 1 and j -> 'rows' -> 0 ->> 'id' = bc_ona2::text and (j -> 'rows' -> 0 ->> 'notes')::int = 1
  then ok := ok + 1; else problems := problems || ('Ona''s note lost after she was removed and added again: ' || coalesce(nt::text, 'no list') || ' ' || coalesce((j -> 'rows')::text, '')); end if;
  perform set_config('request.jwt.claims', cl_oth, true);
  if jsonb_array_length(public.business_notes_list(b2, bc_ona2)) = 0 and jsonb_array_length(public.business_notes_list(b2, o_ona)) = 0
     and position('Ona' in public.business_contacts_table(b2)::text) = 0
  then ok := ok + 1; else problems := problems || 'another business sees Ona or the note about her'::text; end if;
  begin perform public.business_notes_list(b1, bc_ona2); problems := problems || 'another business''s admin read Ona''s notes'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  perform set_config('request.jwt.claims', cl_adm, true);
  perform public.business_contact_remove(b1, bc_ona2);   -- back as before: Ona only a guest
  reset role;

  -- 13b. the person a note is about never reads it, even on the business's team; a business's contacts are other people.
  --      Tom (team) and Ada (admin) both follow b1. Ada writes about Tom, Tom about Ada.
  insert into public.business_follows (business_id, profile_id) values (b1, u_tm), (b1, u_adm);
  perform set_config('request.jwt.claims', cl_adm, true);
  set local role authenticated;
  note_self := (public.business_note_add(b1, u_tm, 'ZZSELF about Tom') ->> 'id')::uuid;
  perform set_config('request.jwt.claims', cl_tm, true);
  note_ada := (public.business_note_add(b1, u_adm, 'ZZSELF about Ada') ->> 'id')::uuid;
  -- Tom: no row for himself, and he's nowhere in the counts or facets (only Tom is a Booker)
  j := public.business_contacts_table(b1);
  if not (j -> 'rows' @> jsonb_build_array(jsonb_build_object('id', u_tm)))
     and not (j -> 'facets' -> 'roles' @> '["Booker"]'::jsonb)
     and (j -> 'counts' ->> 'follower')::int = (select count(*) from jsonb_array_elements(j -> 'rows') v where v -> 'links' @> '[{"type":"follower"}]')
     and (j ->> 'total')::int = jsonb_array_length(j -> 'rows')
     and position('ZZSELF' in j::text) = 0
  then ok := ok + 1; else problems := problems || ('a team member is on their own business''s list ' || (j -> 'counts')::text || ' ' || (j -> 'facets' -> 'roles')::text); end if;
  begin perform public.business_notes_list(b1, u_tm); problems := problems || 'a team member read the notes about themselves'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.business_note_add(b1, u_tm, 'zz'); problems := problems || 'a team member wrote a note about themselves'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.business_note_delete(note_self); problems := problems || 'a team member deleted the note about themselves'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  -- Ada, an admin: sees Tom's row and the note about him; can't read, write or delete one about herself
  perform set_config('request.jwt.claims', cl_adm, true);
  j := public.business_contacts_table(b1);
  nt := public.business_notes_list(b1, u_tm);
  if (select (v ->> 'notes')::int from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_tm::text) = 1
     and jsonb_array_length(nt) = 1 and nt -> 0 ->> 'body' = 'ZZSELF about Tom'
     and not (j -> 'rows' @> jsonb_build_array(jsonb_build_object('id', u_adm)))
  then ok := ok + 1; else problems := problems || ('the admin''s view of Tom and his note ' || coalesce(nt::text, '')); end if;
  begin perform public.business_notes_list(b1, u_adm); problems := problems || 'an admin read the notes about herself'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.business_note_add(b1, u_adm, 'zz'); problems := problems || 'an admin wrote a note about herself'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  begin perform public.business_note_delete(note_ada); problems := problems || 'an admin deleted the note about herself'::text;
  exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  if exists (select 1 from public.business_notes n where n.id = note_ada) and exists (select 1 from public.business_notes n where n.id = note_self)
  then ok := ok + 1; else problems := problems || 'a note about the caller was deleted'::text; end if;
  delete from public.business_follows where business_id = b1 and profile_id in (u_tm, u_adm);

  -- 14. Tom leaves the team: what he added stays, still marked as his
  delete from public.business_members where business_id = b1 and profile_id = u_tm;
  perform set_config('request.jwt.claims', cl_adm, true);
  set local role authenticated;
  j := public.business_contacts_table(b1, null, '{"link":"added"}');
  if (select bool_and(v -> 'links' @> '[{"type":"added","by_name":"Tom Zzbcqa"}]') from jsonb_array_elements(j -> 'rows') v)
     and (j ->> 'total')::int = 3
  then ok := ok + 1; else problems := problems || ('after the adder left the team ' || (j -> 'rows')::text); end if;
  perform set_config('request.jwt.claims', cl_tm, true);
  begin perform public.business_contacts_table(b1); problems := problems || 'Tom still reads the list after leaving the team'::text;
  exception when insufficient_privilege then ok := ok + 1; end;

  -- 15. Finn takes himself out: his stored row is marked removed by him, the notes about him go; he still follows
  perform set_config('request.jwt.claims', cl_adm, true);
  perform public.business_note_add(b1, u_fsw, 'Plays Fridays');
  perform set_config('request.jwt.claims', cl_fsw, true);
  perform public.leave_business_lists(b1);
  reset role;
  if exists (select 1 from public.business_contacts c where c.business_id = b1 and c.member_id = u_fsw and c.removed_by = u_fsw and c.removed_at is not null)
     and not exists (select 1 from public.business_notes n where n.business_id = b1 and n.member_id = u_fsw)
     and not exists (select 1 from public.list_members gm where gm.list_id = l_b and gm.profile_id = u_fsw)
  then ok := ok + 1; else problems := problems || 'leaving didn''t mark the row removed, or the notes stayed'::text; end if;
  perform set_config('request.jwt.claims', cl_adm, true);
  set local role authenticated;
  j := public.business_contacts_table(b1);
  select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = u_fsw::text;
  if jsonb_path_query_array(rw -> 'links', '$[*].type') = '["follower"]'::jsonb and (rw ->> 'notes')::int = 0
     and rw -> 'left' = 'true'::jsonb and rw -> 'can_add' = 'false'::jsonb then ok := ok + 1;
  else problems := problems || ('Finn after leaving ' || coalesce(rw::text, 'missing')); end if;
  begin perform public.business_note_add(b1, u_fsw, 'After he left'); problems := problems || 'a note about someone who took themselves out'::text;
  exception when raise_exception then
    if sqlerrm = 'left the business' then ok := ok + 1; else problems := problems || ('note after leaving: ' || sqlerrm); end if;
  end;
  reset role;

  -- 16. accounts deleted (since ticket 27 each leaves a former member): the business keeps its record of Cora and its
  --     notes about her, and she drops out of its contacts table; Tom's (the adder and author) stay without his name
  begin
    delete from auth.users where id = u_con;
    perform set_config('request.jwt.claims', cl_adm, true);
    set local role authenticated;
    j := public.business_contacts_table(b1);
    reset role;
    perform set_config('request.jwt.claims', '{}', true);
    if exists (select 1 from public.business_contacts c where c.member_id = u_con)
       and exists (select 1 from public.business_notes n where n.member_id = u_con)
       and not exists (select 1 from jsonb_array_elements(j -> 'rows') v where v::text like '%' || u_con::text || '%')
    then ok := ok + 1; else problems := problems || 'Cora''s account went and took the business''s record of her, or she is still listed'::text; end if;
  exception when others then problems := problems || ('deleting Cora''s account failed: ' || sqlerrm); end;
  begin
    delete from auth.users where id = u_tm;
    if exists (select 1 from public.business_contacts c where c.id = bc_olive and c.added_by = u_tm and c.name = 'Olive Zzbcqa')
       and exists (select 1 from public.business_notes n where n.id = note_ol and n.author = u_tm)
    then ok := ok + 1; else problems := problems || 'Tom''s account went and took Olive''s record or his notes with it'::text; end if;
    perform set_config('request.jwt.claims', cl_adm, true);
    set local role authenticated;
    j := public.business_contacts_table(b1);
    select v into rw from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = bc_olive::text;
    nt := public.business_notes_list(b1, bc_olive);
    if rw -> 'links' -> 0 ->> 'type' = 'added' and rw -> 'links' -> 0 -> 'by_name' = 'null'::jsonb
       and jsonb_array_length(nt) = 1 and nt -> 0 -> 'author_name' = 'null'::jsonb
       and (select jsonb_path_query_array(v -> 'links', '$[*].type') = '["guest","not_on_app"]'::jsonb and (v ->> 'notes')::int = 1
            from jsonb_array_elements(j -> 'rows') v where v ->> 'id' = bc_gus::text)
       and j -> 'rows' @> jsonb_build_array(jsonb_build_object('name', 'Ona Zzbcqa'))
    then ok := ok + 1; else problems := problems || ('after Tom''s account went (Olive, the noted guest Gus stays, and Ona, in the business''s list: her typed-in contact is kept with only her name and email) ' || coalesce(rw::text, 'Olive missing') || ' ' || coalesce(nt::text, '')); end if;
    reset role;
  exception when others then problems := problems || ('deleting Tom''s account failed: ' || sqlerrm); end;
  reset role;

  -- 16b. the same deletion for members made the way real ones are (test_member.sql: the join form's sign-up with its
  --      consent rows, approval, profile, card; Rob also made a business), by the path account-delete takes. Since
  --      ticket 27 each is left as a former member.
  u_real := pg_temp.test_member('zzbc.real', 'Rae');
  u_realb := pg_temp.test_member('zzbc.realb', 'Rob', p_business => 'Zzbc Rob Ltd');
  insert into public.business_follows (business_id, profile_id) values (b1, u_real), (b1, u_realb);
  begin
    perform public.prepare_account_delete(u_real);
    delete from auth.users where id = u_real;
    if exists (select 1 from public.profiles where id = u_real and deleted_at is not null) and not exists (select 1 from public.business_follows where profile_id = u_real)
    then ok := ok + 1; else problems := problems || 'a member who joined through the form was not left as a former member, or their follow stayed'::text; end if;
  exception when others then problems := problems || ('deleting a member who joined through the form failed: ' || sqlerrm); end;
  begin
    perform public.prepare_account_delete(u_realb);
    delete from auth.users where id = u_realb;
    if exists (select 1 from public.profiles where id = u_realb and deleted_at is not null) then ok := ok + 1;
    else problems := problems || 'a member who made a business was not left as a former member'::text; end if;
  exception when others then problems := problems || ('deleting a member who made a business failed: ' || sqlerrm); end;

  -- 17. the backfill: someone put in business lists directly, before the functions existed, gets one row from
  --     private.business_contacts_backfill() (the function the migration ran once): the earliest list, who and when
  insert into public.businesses (name, handle, created_by) values ('Zzbc Three', 'zzbc3' || substr(md5(random()::text), 1, 8), u_oth) returning id into b3;
  insert into public.groups (owner, business_id, name, created_by) values (null, b3, 'Zzbc three later', u_oth) returning id into l3b;
  insert into public.groups (owner, business_id, name, created_by) values (null, b3, 'Zzbc three first', u_oth) returning id into l3;
  insert into public.group_members (group_id, profile_id, added_by, added_at) values
    (l3, u_mb, u_oth, now() - interval '3 days'), (l3b, u_mb, u_adm, now() - interval '1 day');
  cnt := private.business_contacts_backfill();
  if cnt >= 1 and (select count(*) from public.business_contacts c where c.business_id = b3 and c.member_id = u_mb) = 1
     and exists (select 1 from public.business_contacts c where c.business_id = b3 and c.member_id = u_mb and c.how = 'group'
                 and c.via_group = l3 and c.added_by = u_oth and c.added_at < now() - interval '2 days' and c.removed_at is null)
     and private.business_contacts_backfill() = 0
  then ok := ok + 1; else problems := problems || format('backfill (%s rows): %s', cnt,
    (select jsonb_agg(to_jsonb(c)) from public.business_contacts c where c.business_id = b3)); end if;
  if not has_function_privilege('authenticated', 'private.business_contacts_backfill()', 'execute')
     and not has_function_privilege('anon', 'private.business_contacts_backfill()', 'execute')
  then ok := ok + 1; else problems := problems || 'the backfill is callable by members or strangers'::text; end if;
