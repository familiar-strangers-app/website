-- Checks for 20261211233350_contact_delete_guest_guard.sql (review fixes, ticket 04), as ticket 46 left it
-- (20261220090000_guest_list_event_owned.sql): the stopgap that refused the delete is gone, and the guest list belongs
-- to the event, so deleting a contact who is a guest now works and the guest stays. Ada runs a business with a past
-- and a coming event. Her contact Gus is a guest of both (going to the past one, not going to the coming one); her
-- contact Pia is nobody's guest. Bea, on Ada's team, has her own contact Bo, a guest of the coming event. Covered: the
-- guard is gone; editing Gus still works; Ada deletes Gus and both his invites and both answers stay, with his name;
-- Pia deletes as before; Bea's whole account goes and Bo's invite stays (his contact goes with her account).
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

  -- 1. the guard is gone (ticket 46)
  if not exists (select 1 from pg_trigger where tgrelid = 'public.offline_contacts'::regclass and tgname = 'offline_contacts_guest_guard' and not tgisinternal)
     and to_regprocedure('private.offline_contact_guest_guard()') is null
  then ok := ok + 1; else problems := problems || 'the guest guard on offline_contacts is still there'::text; end if;

  -- 2. editing Gus works; then Ada deletes Gus and Pia the way the app does: no refusal
  perform set_config('request.jwt.claims', cl_a, true);
  set local role authenticated;
  st := null;
  begin
    update public.offline_contacts set company = 'Zzgg Radio' where id = gus;
    if (select company from public.offline_contacts where id = gus) = 'Zzgg Radio' then ok := ok + 1;
    else problems := problems || 'editing a guest contact didn''t save'::text; end if;
    delete from public.offline_contacts where id in (gus, pia);
    st := 'deleted';
  exception when others then
    get stacked diagnostics st = returned_sqlstate, msg = message_text;
  end;
  reset role;
  if st = 'deleted' and not exists (select 1 from public.offline_contacts where id in (gus, pia)) then ok := ok + 1;
  else problems := problems || ('deleting a contact who is a guest: ' || coalesce(st, 'null') || ' ' || coalesce(msg, '')); end if;

  -- 3. Gus's two invites and his two answers are still there, with his name, the contact forgotten
  if (select count(*) from public.guest_invites where event_id in (ev_past, ev_next) and guest_name = 'Gus Zzggqa' and offline_id is null) = 2
     and exists (select 1 from public.guest_invites where guest_name = 'Gus Zzggqa' and event_id = ev_past and rsvp = 'going')
     and exists (select 1 from public.guest_invites where guest_name = 'Gus Zzggqa' and event_id = ev_next and rsvp = 'not_going')
  then ok := ok + 1; else problems := problems || 'the guest invites or their answers went with the contact'::text; end if;

  -- 4. a whole account going: Bea is left as a former member, and Bo stays on the event's list with his invite
  perform set_config('request.jwt.claims', '{}', true);
  begin
    delete from auth.users where id = bb;
    if exists (select 1 from public.profiles where id = bb and deleted_at is not null)
       and exists (select 1 from public.guest_invites where event_id = ev_next and guest_name = 'Bo Zzggqa' and rsvp = 'maybe')
    then ok := ok + 1; else problems := problems || 'Bea is not a former member, or her guest Bo went'::text; end if;
  exception when others then problems := problems || ('deleting an account whose contact is a guest failed: ' || sqlerrm);
  end;
  -- and Ada's guest, on the same event, is untouched by Bea going
  if (select count(*) from public.guest_invites where guest_name = 'Gus Zzggqa') = 2 then ok := ok + 1;
  else problems := problems || 'another member''s account going touched Ada''s guest'::text; end if;
