-- Checks for 20261211233350_contact_delete_guest_guard.sql (review fixes, ticket 04). Ada runs a business with a past and a coming
-- event. Her contact Gus is a guest of both (going to the past one, not going to the coming one); her contact Pia is
-- nobody's guest. Bea, on Ada's team, has her own contact Bo, a guest of the coming event. Covered: Ada can't delete
-- Gus (FS409, both events named, newest first) and Gus, both invites and both answers are still there; Pia deletes as
-- before; editing Gus still works; a stranger can't call the guard; Bea's whole account goes (the cascade isn't
-- blocked) and takes Bo with it, as before.
-- declare: a uuid; bb uuid; bz uuid; ev_past uuid; ev_next uuid; gus uuid; pia uuid; bo uuid; cl_a text; st text; dt text; msg text; j jsonb;
  a := gen_random_uuid(); bb := gen_random_uuid();
  perform set_config('request.jwt.claims', '{}', true);
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  select '00000000-0000-0000-0000-000000000000', v.id, 'authenticated', 'authenticated', 'zzgg.' || v.k || '@example.test', now(), '{}', '{}', now(), now()
  from (values (a, 'a'), (bb, 'b')) v(id, k);
  insert into public.profiles (id, handle, first_name, last_name, city, locale)
  select v.id, 'zzgg_' || substr(replace(v.id::text, '-', ''), 1, 10), v.fn, 'Zzggqa', 'Lima', 'en'
  from (values (a, 'Ada'), (bb, 'Bea')) v(id, fn);
  insert into public.businesses (name, handle, created_by) values ('Zzgg Records', 'zzgg' || substr(md5(random()::text), 1, 8), a) returning id into bz;
  insert into public.business_members (business_id, profile_id, role) values (bz, a, 'admin'), (bz, bb, 'team') on conflict do nothing;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (a, bz, 'Zzgg past night', now() - interval '3 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev_past;
  insert into public.events (host_id, business_id, title, starts_at, timezone, venue, city)
  values (a, bz, 'Zzgg listening session', now() + interval '4 days', 'Pacific/Auckland', 'Bar', 'Lima') returning id into ev_next;
  insert into public.offline_contacts (owner, name, email) values (a, 'Gus Zzggqa', 'gus.zzgg@example.test') returning id into gus;
  insert into public.offline_contacts (owner, name, email) values (a, 'Pia Zzggqa', 'pia.zzgg@example.test') returning id into pia;
  insert into public.offline_contacts (owner, name, email) values (bb, 'Bo Zzggqa', 'bo.zzgg@example.test') returning id into bo;
  insert into public.guest_invites (event_id, offline_id, invited_by, business_id, rsvp, rsvp_at) values
    (ev_past, gus, a, bz, 'going', now() - interval '5 days'),
    (ev_next, gus, a, bz, 'not_going', now() - interval '1 day'),
    (ev_next, bo, bb, bz, 'maybe', now());
  cl_a := json_build_object('sub', a, 'role', 'authenticated')::text;

  -- 1. the guard exists, runs before delete, and nobody can call it
  if exists (select 1 from pg_trigger where tgrelid = 'public.offline_contacts'::regclass and tgname = 'offline_contacts_guest_guard' and not tgisinternal)
  then ok := ok + 1; else problems := problems || 'no guest guard on offline_contacts'::text; end if;
  if to_regprocedure('private.offline_contact_guest_guard()') is not null
     and not has_function_privilege('anon', to_regprocedure('private.offline_contact_guest_guard()'), 'execute')
     and not has_function_privilege('authenticated', to_regprocedure('private.offline_contact_guest_guard()'), 'execute')
  then ok := ok + 1; else problems := problems || 'members or strangers can call the guard'::text; end if;

  -- 2. Ada deletes Gus the way the app does: refused, with both events named, newest first
  perform set_config('request.jwt.claims', cl_a, true);
  set local role authenticated;
  st := null;
  begin
    delete from public.offline_contacts where id = gus;
    st := 'deleted';
  exception when others then
    get stacked diagnostics st = returned_sqlstate, msg = message_text, dt = pg_exception_detail;
  end;
  reset role;
  if st = 'FS409' and msg = 'contact is on a guest list' then ok := ok + 1;
  else problems := problems || ('deleting a contact who is a guest: ' || coalesce(st, 'null') || ' ' || coalesce(msg, '')); end if;
  begin j := dt::jsonb; exception when others then j := null; end;
  if j is not null and jsonb_array_length(j) = 2 and j -> 0 ->> 'id' = ev_next::text and j -> 1 ->> 'id' = ev_past::text
     and j -> 0 ->> 'title' = 'Zzgg listening session' and j -> 0 ? 'starts_at' and j -> 0 ? 'translations'
  then ok := ok + 1; else problems := problems || ('the refusal''s events: ' || coalesce(dt, 'none')); end if;

  -- 3. Gus, his two invites and his two answers are all still there
  if exists (select 1 from public.offline_contacts where id = gus) then ok := ok + 1;
  else problems := problems || 'the guest''s contact went'::text; end if;
  if (select count(*) from public.guest_invites where offline_id = gus) = 2
     and exists (select 1 from public.guest_invites where offline_id = gus and event_id = ev_past and rsvp = 'going')
     and exists (select 1 from public.guest_invites where offline_id = gus and event_id = ev_next and rsvp = 'not_going')
  then ok := ok + 1; else problems := problems || 'the guest invites or their answers went'::text; end if;

  -- 4. editing Gus still works; Pia (nobody's guest) deletes as before
  perform set_config('request.jwt.claims', cl_a, true);
  set local role authenticated;
  begin
    update public.offline_contacts set company = 'Zzgg Radio' where id = gus;
    delete from public.offline_contacts where id = pia;
  exception when others then problems := problems || ('editing or a plain delete failed: ' || sqlerrm); end;
  reset role;
  if (select company from public.offline_contacts where id = gus) = 'Zzgg Radio' then ok := ok + 1;
  else problems := problems || 'editing a guest contact didn''t save'::text; end if;
  if not exists (select 1 from public.offline_contacts where id = pia) then ok := ok + 1;
  else problems := problems || 'a contact with no guest invites didn''t delete'::text; end if;

  -- 5. a whole account going is never blocked. Since ticket 27 (former member) Bea is left as a former member, and
  --    Bo stays with his invite: the guest list is the event's history, not only Bea's
  perform set_config('request.jwt.claims', '{}', true);
  begin
    delete from auth.users where id = bb;
    if exists (select 1 from public.profiles where id = bb and deleted_at is not null) and exists (select 1 from public.offline_contacts where id = bo)
       and exists (select 1 from public.guest_invites where offline_id = bo)
    then ok := ok + 1; else problems := problems || 'Bea is not a former member, or her guest Bo went'::text; end if;
  exception when others then problems := problems || ('deleting an account whose contact is a guest failed: ' || sqlerrm);
  end;
  -- and Ada's guest, on the same event, is untouched by Bea going
  if (select count(*) from public.guest_invites where offline_id = gus) = 2 then ok := ok + 1;
  else problems := problems || 'another member''s account going touched Ada''s guest'::text; end if;
