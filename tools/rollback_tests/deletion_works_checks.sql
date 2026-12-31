-- Checks for 20261212222409_deletion_works.sql (ticket 28, review report B 1): deletion that works. Runs on top of
-- 20261212222308_former_member.sql (ticket 27); the standing deletion test is former_member_checks.sql, this one adds
-- what ticket 28 changes.
-- People, all made by pg_temp.test_member (sign-up and consent rows, approval, profile, card):
--   Ann: deleted, the way "Delete now" and the daily job do it (account-delete deletes the sign-in; the earlier
--        function also called prepare_account_delete first, so that's done too). She made a business, with a work
--        email (the case CLAUDE.md said failed falsely until ticket 28), hosts one of its events and a weekly series,
--        and has consent rows. Her first attempt fails at the last step (a planted fault): nothing may have changed.
--   Bo:  a second admin of Ann's business, who gets her events; he muted her, and an older hand-over names her.
--   Hid: chooses "Hide for 30 days": on day 29 he's not due and signing in brings everything back; on day 31 the job
--        deletes him.
--   Eve: tries the other doors to deleting a member.
--   Cy:  hosts events of his own and a series of a business he runs alone; deleting cancels what's upcoming (Tim, 12 Dec).
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping. (sid, the
-- block's own variable, holds Ann's sign-up.)
-- declare: ann uuid; bo uuid; hid uuid; eve uuid; biz uuid; ev uuid; ser uuid; ho_old uuid; sid_h uuid; s0 jsonb; s1 jsonb; n int; n0 int; cl_ann text; cl_bo text; cl_hid text; cl_eve text; code_h uuid; failed boolean := false; deleted_ok boolean := false; miss text; q text; cy uuid; bizc uuid; ev_up uuid; ev_past uuid; ser_c uuid; p_past jsonb; pre_rem boolean := false; j jsonb; n1 int; adm uuid;

  -- ---------- set up ----------
  ann := pg_temp.test_member('zz28.ann', 'Annzq', 'Zzdel', 'Zqcity', p_business => 'Zz28 Ann Business', p_work_email => true);
  bo := pg_temp.test_member('zz28.bo', 'Bo');
  hid := pg_temp.test_member('zz28.hid', 'Hid', p_searchable => true);   -- listed, so Bo reads his row once he's back (ticket 32)
  eve := pg_temp.test_member('zz28.eve', 'Eve');
  biz := (select id from public.businesses where created_by = ann);
  cl_ann := json_build_object('sub', ann, 'role', 'authenticated')::text;
  cl_bo := json_build_object('sub', bo, 'role', 'authenticated')::text;
  cl_hid := json_build_object('sub', hid, 'role', 'authenticated')::text;
  cl_eve := json_build_object('sub', eve, 'role', 'authenticated')::text;
  sid := (select id from public.signups where lower(email) = 'zz28.ann@example.test');
  sid_h := (select id from public.signups where lower(email) = 'zz28.hid@example.test');
  perform set_config('request.jwt.claims', '{}', true);
  begin
    update public.signups set linkedin = 'https://zq.example.test/annzq', company = 'Zqco', heard_about = 'Zq friend', work_email = 'zz28.ann@work.example.test',
      referrer = 'https://zq.example.test/ref', utm = '{"source": "zq"}', topics = '{zqtopic}', roles = 'Zqroles', invited_by = 'Tim', handle = 'zz28annzq'
    where id = sid;
    insert into public.business_members (business_id, profile_id, role) values (biz, bo, 'admin');
    insert into public.events (host_id, business_id, title, starts_at, visibility) values (ann, biz, 'Zz28 Ann night', now() + interval '3 days', 'members') returning id into ev;
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on)
      values (biz, ann, 'Zz28 Ann weekly', 'UTC', '19:00', current_date + 7) returning id into ser;
    insert into public.event_handovers (event_id, business_id, from_host, to_host, handed_by) values (ev, biz, bo, ann, bo) returning id into ho_old;
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, source) values (bo, 'person', ann, 'all', 'muted', 'settings');
    insert into public.connections (requester, addressee, status, source, accepted_at) values (hid, bo, 'accepted', 'app', now());
    insert into public.contact_notes (owner, contact, how_met, note) values (hid, bo, 'At the night', 'Hid wrote this');
    insert into public.guest_email_stops (email, sender_kind, sender_id) values ('zz28.ann@example.test', 'person', bo);   -- carried to her at once
  exception when others then problems := problems || ('setup: ' || sqlerrm); end;
  if exists (select 1 from public.email_consents where profile_id = ann) and exists (select 1 from public.work_emails where profile_id = ann)
     and (select count(*) from public.events where host_id = ann and business_id = biz) >= 2
  then ok := ok + 1; else problems := problems || 'setup: Ann has no consent rows, work email or business events'::text; end if;
  s0 := (select to_jsonb(s) from public.signups s where id = sid);

  -- ---------- 1. a deletion that fails part way leaves her exactly as she was ----------
  -- A planted fault on the very last write (her row emptied): the earlier function's first step, then the sign-in delete.
  create or replace function private.zz28_fault() returns trigger language plpgsql as $zzf$
  begin
    if current_setting('zz28.fault', true) = 'on' and new.first_name = '' then raise exception 'zz28 planned fault'; end if;
    return new;
  end $zzf$;
  create trigger zz28_fault before update on public.profiles for each row execute function private.zz28_fault();
  perform set_config('zz28.fault', 'on', true);
  -- each in its own step, as the function made them (two calls, two transactions)
  begin perform public.prepare_account_delete(ann);
  exception when others then problems := problems || ('prepare_account_delete on its own: ' || sqlerrm); end;
  begin delete from auth.users where id = ann;
  exception when others then failed := sqlerrm = 'zz28 planned fault'; end;
  perform set_config('zz28.fault', 'off', true);
  if failed and exists (select 1 from auth.users where id = ann)
     and exists (select 1 from public.profiles where id = ann and deleted_at is null and first_name = 'Annzq')
     and not exists (select 1 from public.events where business_id = biz and host_id = bo)
     and not exists (select 1 from public.event_series where id = ser and host_id = bo)
     and not exists (select 1 from public.event_handovers where from_host = ann)
     and exists (select 1 from public.business_members where business_id = biz and profile_id = ann)
     and exists (select 1 from public.email_consents where profile_id = ann)
     and (select to_jsonb(s) from public.signups s where id = sid) = s0
  then ok := ok + 1; else problems := problems || ('a deletion that failed changed something (events handed over, rows gone or the sign-up emptied), or didn''t fail: ' || failed::text); end if;

  -- ---------- 2. the deletion, the way account-delete makes it ----------
  begin
    perform public.prepare_account_delete(ann);
    delete from auth.users where id = ann;
    deleted_ok := exists (select 1 from public.profiles where id = ann and deleted_at is not null);
    if deleted_ok then ok := ok + 1; else problems := problems || 'Ann is not a former member after the delete'::text; end if;
  exception when others then problems := problems || ('deleting Ann (consent rows, a business, a work email) failed: ' || sqlerrm); end;

  if deleted_ok then
    -- 3. her business's events and series went to Bo, each move recorded as event_hand_on records it, with no hander
    select count(*) into n from public.events where business_id = biz and host_id = bo;
    if n >= 2 and not exists (select 1 from public.events where business_id = biz and host_id = ann)
       and exists (select 1 from public.event_series where id = ser and host_id = bo)
       and (select count(*) from public.event_handovers h where h.from_host = ann and h.to_host = bo and h.business_id = biz
              and h.handed_by is null and h.event_id is not null and h.handed_at = now()) = n
       and exists (select 1 from public.event_handovers h where h.series_id = ser and h.event_id is null and h.from_host = ann and h.to_host = bo and h.handed_by is null)
    then ok := ok + 1; else problems := problems || ('her events were handed over without event_handovers rows (or not at all): moved ' || n); end if;
    -- 4. pointers with no foreign key that are other people's records stay as they were: the older hand-over that
    --    names her, Bo's mute of her
    if exists (select 1 from public.event_handovers where id = ho_old and from_host = bo and to_host = ann and handed_by = bo)
       and exists (select 1 from public.hear_from where profile_id = bo and sender_kind = 'person' and sender_id = ann and state = 'muted')
    then ok := ok + 1; else problems := problems || 'another person''s record that names her (a hand-over, a mute) changed'::text; end if;

    -- 5. her sign-up keeps how she came in and loses who she is
    s1 := (select to_jsonb(s) from public.signups s where id = sid);
    if s1 ->> 'email' ~ '^former-[0-9a-f]{16}@former\.invalid$' and s1::text !~* 'zz28\.ann|annzq|zzdel|zq'
       and s1 ->> 'first_name' = '-' and s1 ->> 'last_name' = '-' and s1 ->> 'city' = '-' and not (s1 ->> 'approved')::boolean
       and s1 ->> 'thanks_sent_at' is not null
       and (s1 - '{email,first_name,last_name,city,roles,handle,linkedin,work_email,company,heard_about,referrer,utm,topics,host_interest,share_interest,approved,thanks_sent_at}'::text[])
         = (s0 - '{email,first_name,last_name,city,roles,handle,linkedin,work_email,company,heard_about,referrer,utm,topics,host_interest,share_interest,approved,thanks_sent_at}'::text[])
       and s1 ->> 'invited_by' = 'Tim' and s1 ->> 'came_via' is not distinct from s0 ->> 'came_via'
    then ok := ok + 1; else problems := problems || ('her sign-up still holds who she is, or lost how she came in: ' || coalesce(s1::text, 'gone')); end if;
    -- 5b. the address leaves nothing readable behind beyond her consent rows (ticket 27: kept with the address, unlinked)
    if not exists (select 1 from public.email_consents where email like '%@former.invalid')
       and (select count(*) from public.email_consents where lower(email) = 'zz28.ann@example.test' and profile_id is null) >= 2
       and not exists (select 1 from public.signups where lower(email) = 'zz28.ann@example.test')
    then ok := ok + 1; else problems := problems || 'consent rows for the scrambled address, or her address still on a sign-up'::text; end if;
    -- 5c. the scrambled sign-up is nobody's: not waiting, not in an admin's waiting list, and approving it is refused;
    --     the stop she pressed as a guest will be carried again if she rejoins
    select a.user_id into adm from private.admins a join public.profiles p on p.id = a.user_id and p.deleted_at is null
      join private.admin_kind_can c on c.kind = a.kind and c.can in ('signups', '*') order by a.user_id limit 1;
    miss := null;
    perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
      'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
    set local role authenticated;
    begin
      j := public.admin_signups_page('waiting', null, null, null, null, null, 500, 0);
      if j::text like '%' || sid::text || '%' then miss := 'her scrambled sign-up is in the waiting list'; end if;
    exception when others then miss := 'admin_signups_page: ' || sqlerrm; end;
    begin
      perform public.admin_signup_decide(array[sid], 'approve');
      miss := coalesce(miss || '; ', '') || 'an admin approved her scrambled sign-up';
    exception when others then null; end;
    begin
      perform public.admin_signup_decide(array[sid], 'decline');
      miss := coalesce(miss || '; ', '') || 'an admin declined her scrambled sign-up';
    exception when others then null; end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if miss is null and (select private.signup_status(s) from public.signups s where id = sid) = 'former'
       and not (select approved from public.signups where id = sid)
       and exists (select 1 from public.guest_email_stops where email = 'zz28.ann@example.test' and sender_id = bo and carried_at is null)
    then ok := ok + 1; else problems := problems || coalesce(miss, 'her scrambled sign-up isn''t marked former, or her guest stop is still marked carried'); end if;
    -- 6. she comes back with the same address: a new sign-up through the join form, waiting for a new yes
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    begin
      insert into public.signups (first_name, last_name, email, city, host_interest, share_interest, topics, consent, consent_text, first_landing, utm, language)
      values ('Ann', 'Again', 'zz28.ann@example.test', 'Lima', 'no', 'busy', '{}', true, 'zz28 consent', '/join.html', '{}', 'en');
    exception when others then problems := problems || ('joining again with the same address: ' || sqlerrm); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
    if (select count(*) from public.signups where lower(email) = 'zz28.ann@example.test' and not approved and id <> sid) = 1
    then ok := ok + 1; else problems := problems || 'she can''t join again, or her new sign-up is already approved'::text; end if;

    -- 7. her token, still unexpired, can't upload or remove pictures; a living member still can, in his own folder
    perform set_config('request.jwt.claims', cl_ann, true);
    begin
      if not private.can_write_media('u/' || ann || '/zz.jpg') then ok := ok + 1;
      else problems := problems || 'a deleted member''s token can still write pictures'::text; end if;
    exception when others then problems := problems || ('can_write_media: ' || sqlerrm); end;
    perform set_config('request.jwt.claims', cl_bo, true);
    if private.can_write_media('u/' || bo || '/zz.jpg') and not private.can_write_media('u/' || ann || '/zz.jpg') then ok := ok + 1;
    else problems := problems || 'a living member can''t write his own pictures, or can write someone else''s'::text; end if;
    perform set_config('request.jwt.claims', '{}', true);
  end if;

  -- ---------- 7b. a former member never hosts: Cy's upcoming events are cancelled, the past one stays ----------
  -- Cy hosts an event of his own tomorrow (Bo going, Eve maybe), one last week, and a weekly series of a business he
  -- runs alone. He deletes now. Hid, a member who didn't RSVP, and a stranger stand in for everyone else.
  cy := pg_temp.test_member('zz28.cy', 'Cyzq', p_business => 'Zz28 Cy Business');
  bizc := (select id from public.businesses where created_by = cy);
  begin
    insert into public.events (host_id, title, starts_at, visibility, city) values (cy, 'Zz28 Cy party', now() + interval '22 hours', 'public', 'Zqcity') returning id into ev_up;
    insert into public.events (host_id, title, starts_at, visibility) values (cy, 'Zz28 Cy last week', now() - interval '7 days', 'public') returning id into ev_past;
    insert into public.rsvps (event_id, profile_id, status) values (ev_up, bo, 'going'), (ev_up, eve, 'maybe'), (ev_past, bo, 'going');
    insert into public.event_series (business_id, host_id, title, timezone, start_time, starts_on)
      values (bizc, cy, 'Zz28 Cy weekly', 'UTC', '19:00', current_date + 2) returning id into ser_c;
  exception when others then problems := problems || ('setup for Cy: ' || sqlerrm); end;
  pre_rem := exists (select 1 from public.reminders_due() r where r.event_id = ev_up and r.profile_id = bo);
  p_past := (select to_jsonb(e) from public.events e where id = ev_past);
  n1 := (select count(*) from public.events where series_id = ser_c and starts_at > now());
  begin
    perform public.prepare_account_delete(cy);
    delete from auth.users where id = cy;
  exception when others then problems := problems || ('deleting Cy failed: ' || sqlerrm); end;
  -- the upcoming one is cancelled, kept with its title and date and its host shown as the former member; the past one
  -- is exactly as it was; every future night of his series is cancelled and the series makes no more
  -- (the last night taken away by hand, as if its date were still to come: the series must not make it again)
  delete from public.events where id = (select id from public.events where series_id = ser_c order by starts_at desc limit 1);
  perform private.fill_series(ser_c);
  if exists (select 1 from public.events where id = ev_up and cancelled and host_id = cy and title = 'Zz28 Cy party')
     and (select to_jsonb(e) from public.events e where id = ev_past) = p_past
     and n1 > 0 and (select count(*) from public.events where series_id = ser_c and starts_at > now()) = n1 - 1
     and not exists (select 1 from public.events where series_id = ser_c and starts_at > now() and not cancelled)
     and (select count(*) from public.rsvps where event_id = ev_up) = 2
  then ok := ok + 1; else problems := problems || 'a former member''s upcoming event or series night isn''t cancelled, his series still makes nights, or his past event changed'::text; end if;
  -- Bo, who RSVPed, still finds it in his events and on its page, marked cancelled; Hid, who didn't, doesn't find it
  -- in search; a stranger opening its link sees it cancelled, never removed
  perform set_config('request.jwt.claims', cl_bo, true); set local role authenticated;
  n := (select count(*) from public.events e join public.rsvps r on r.event_id = e.id and r.profile_id = bo where e.id = ev_up and e.cancelled);
  j := public.public_event(ev_up);
  n0 := (select count(*) from jsonb_array_elements(public.find_events('Zz28 Cy party', 30)) x where x ->> 'id' = ev_up::text);
  reset role;
  if n = 1 and (j ->> 'cancelled')::boolean and j ->> 'title' = 'Zz28 Cy party' and j ->> 'my_rsvp' = 'going' and n0 = 1
  then ok := ok + 1; else problems := problems || ('the guest who RSVPed doesn''t see the cancelled event (rows ' || n || ', search ' || n0 || ')'); end if;
  perform set_config('request.jwt.claims', cl_hid, true); set local role authenticated;
  n0 := (select count(*) from jsonb_array_elements(public.find_events('Zz28 Cy party', 30)) x where x ->> 'id' = ev_up::text);
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
  j := public.public_event(ev_up);
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if n0 = 0 and j is not null and (j ->> 'cancelled')::boolean and j -> 'host' ->> 'name' is null
  then ok := ok + 1; else problems := problems || ('a member who didn''t RSVP still finds the cancelled event in search (' || n0 || '), or a stranger''s link to it fails: ' || coalesce(j::text, 'null')); end if;
  -- nobody new can RSVP; a guest can still say he isn't going
  miss := null;
  perform set_config('request.jwt.claims', cl_hid, true); set local role authenticated;
  begin
    insert into public.rsvps (event_id, profile_id, status) values (ev_up, hid, 'going');
    miss := 'a new RSVP to a cancelled event went in';
  exception when others then null; end;
  reset role;
  perform set_config('request.jwt.claims', cl_eve, true); set local role authenticated;
  begin
    update public.rsvps set status = 'going' where event_id = ev_up and profile_id = eve;
    if found then miss := coalesce(miss || '; ', '') || 'a maybe turned into going on a cancelled event'; end if;
  exception when others then null; end;
  begin
    update public.rsvps set status = 'not_going' where event_id = ev_up and profile_id = eve;
  exception when others then miss := coalesce(miss || '; ', '') || 'a guest can''t say he isn''t going: ' || sqlerrm; end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if miss is null then ok := ok + 1; else problems := problems || miss; end if;
  -- no reminder goes for it (reminders_due skips cancelled events)
  if not pre_rem then skipped := skipped || 'reminders_due had no row for Bo before the deletion'::text;
  elsif not exists (select 1 from public.reminders_due() r where r.event_id = ev_up) then ok := ok + 1;
  else problems := problems || 'a reminder is still due for a cancelled event'::text; end if;

  -- ---------- 8. hide for 30 days: day 29, signing in brings everything back; day 31, the job deletes ----------
  code_h := (select code from public.cards where profile_id = hid and kind = 'personal');
  perform set_config('request.jwt.claims', cl_hid, true); set local role authenticated;
  begin perform public.set_account_deleting(true);
  exception when others then problems := problems || ('hiding: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  update public.profiles set deleting_at = now() - interval '29 days' where id = hid;   -- the clock, moved
  perform set_config('request.jwt.claims', cl_bo, true); set local role authenticated;
  n := (select count(*) from public.profiles where id = hid);
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if n = 0 and not exists (select 1 from public.accounts_due_for_delete() i where i = hid) and (private.resolve_card(code_h, null)).id is null
  then ok := ok + 1; else problems := problems || 'hidden for 29 days: still seen, or already due'::text; end if;
  perform set_config('request.jwt.claims', cl_hid, true); set local role authenticated;
  begin perform public.set_account_deleting(false);
  exception when others then problems := problems || ('keeping: ' || sqlerrm); end;
  reset role;
  perform set_config('request.jwt.claims', cl_bo, true); set local role authenticated;
  n := (select count(*) from public.profiles where id = hid);
  reset role; perform set_config('request.jwt.claims', '{}', true);
  if n = 1 and (select deleting_at from public.profiles where id = hid) is null and (private.resolve_card(code_h, null)).id is not null
     and exists (select 1 from public.connections where requester = hid and addressee = bo and status = 'accepted')
     and exists (select 1 from public.contact_notes where owner = hid and contact = bo and note = 'Hid wrote this')
     and (select approved from public.signups where id = sid_h)
  then ok := ok + 1; else problems := problems || 'signing in before day 30 didn''t bring everything back'::text; end if;
  perform set_config('request.jwt.claims', cl_hid, true); set local role authenticated;
  begin perform public.set_account_deleting(true);
  exception when others then problems := problems || ('hiding again: ' || sqlerrm); end;
  reset role; perform set_config('request.jwt.claims', '{}', true);
  update public.profiles set deleting_at = now() - interval '31 days' where id = hid;
  if exists (select 1 from public.accounts_due_for_delete() i where i = hid) then
    begin
      delete from auth.users where id = hid;   -- the daily job's database step
      if exists (select 1 from public.profiles where id = hid and deleted_at is not null and first_name = '')
         and not exists (select 1 from public.accounts_due_for_delete() i where i = hid)
         and (select email from public.signups where id = sid_h) like 'former-%@former.invalid'
         and not (select approved from public.signups where id = sid_h)
      then ok := ok + 1; else problems := problems || 'on day 31 the job''s delete didn''t leave a former member with an emptied sign-up'::text; end if;
    exception when others then problems := problems || ('the daily job''s delete failed: ' || sqlerrm); end;
  else problems := problems || 'hidden for 31 days but not due'::text; end if;

  -- ---------- 9. no other door to deleting a member ----------
  miss := null;
  foreach q in array array['delete from public.profiles where id = $1', 'delete from public.profile_private where id = $1'] loop
    perform set_config('request.jwt.claims', cl_eve, true); set local role authenticated;
    begin
      execute q using eve;
      miss := coalesce(miss || '; ', '') || 'member: ' || q;
    exception when insufficient_privilege then null;
              when others then miss := coalesce(miss || '; ', '') || 'member: ' || q || ' (' || sqlerrm || ')'; end;
    reset role;
    perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    begin
      execute q using eve;
      miss := coalesce(miss || '; ', '') || 'stranger: ' || q;
    exception when insufficient_privilege then null;
              when others then miss := coalesce(miss || '; ', '') || 'stranger: ' || q || ' (' || sqlerrm || ')'; end;
    reset role;
  end loop;
  perform set_config('request.jwt.claims', '{}', true);
  if miss is null and exists (select 1 from public.profiles where id = eve and deleted_at is null) and exists (select 1 from public.profile_private where id = eve)
     and not has_table_privilege('authenticated', 'auth.users', 'DELETE') and not has_table_privilege('anon', 'auth.users', 'DELETE')
     and not has_table_privilege('authenticated', 'public.profile_private', 'DELETE') and not has_table_privilege('anon', 'public.profile_private', 'DELETE')
  then ok := ok + 1; else problems := problems || ('a direct delete wasn''t refused: ' || coalesce(miss, 'a DELETE grant on auth.users or profile_private')); end if;
  -- 9b. no function a member or a stranger can run deletes a sign-in, a profile or its private row. One does, for the app
  -- owner alone: closing an account on hold (new-look 58 part 4), and it asks who is calling before anything else
  select string_agg(p.oid::regprocedure::text, ', ') into miss from pg_proc p
  where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
    and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))
    and p.prosrc ~* 'delete\s+from\s+(only\s+)?(auth\.users|(public\.)?profiles\M|(public\.)?profile_private\M)'
    and not (p.oid::regprocedure::text in ('admin_account_close(uuid,text)', 'public.admin_account_close(uuid,text)')
      and p.prosrc ~ '\mbegin\s+if not private\.admin_can\(''reports''\) then raise exception ''admins only''; end if;'
      and not has_function_privilege('anon', p.oid, 'execute'));
  if miss is null then ok := ok + 1; else problems := problems || ('functions members can run that delete a member: ' || miss); end if;

  -- ---------- 10. failed deletions are kept where an admin sees them ----------
  begin
    n0 := private.account_delete_failures_open();
    perform public.account_delete_failed(bo, 'now', 'database', 'zz28 test: Database error deleting user');   -- Bo is still here: open
    perform public.account_delete_failed(ann, 'daily', 'database', 'zz28 test');                              -- Ann has gone since: closed
    perform public.account_delete_failed(ann, 'now', 'pictures', 'zz28 test');                               -- pictures left: open
    n := private.account_delete_failures_open();
    -- an old failure for someone still here (he kept his account) is closed; a pictures failure closes once swept
    insert into private.account_delete_failures (profile_id, via, step, error, failed_at) values (eve, 'now', 'database', 'zz28 test', now() - interval '3 days');
    if private.account_delete_failures_open() <> n then problems := problems || 'a failure for a member who kept the account stays open'::text; end if;
    if not exists (select 1 from public.accounts_pictures_to_sweep() x where x = ann) or not exists (select 1 from public.accounts_pictures_to_sweep() x where x = cy) then
      problems := problems || 'the daily sweep doesn''t pick up the latest former members'::text; end if;
    perform public.account_delete_pictures_done(ann);
    if private.account_delete_failures_open() <> n - 1 then problems := problems || 'removing her pictures didn''t close the pictures failure'::text; end if;
    if n = n0 + 2 and position('account deletions failed' in pg_get_functiondef('public.link_health()'::regprocedure)) > 0
       and has_function_privilege('service_role', 'public.account_delete_failed(uuid, text, text, text)', 'execute')
       and not has_function_privilege('authenticated', 'public.account_delete_failed(uuid, text, text, text)', 'execute')
       and not has_function_privilege('anon', 'public.account_delete_failed(uuid, text, text, text)', 'execute')
       and not has_table_privilege('authenticated', 'private.account_delete_failures', 'SELECT')
       and not has_function_privilege('authenticated', 'public.accounts_pictures_to_sweep()', 'execute')
       and not has_function_privilege('authenticated', 'public.account_delete_pictures_done(uuid)', 'execute')
    then ok := ok + 1; else problems := problems || ('failed deletions: open ' || n0 || ' then ' || n || ', expected +2; or link_health doesn''t count them, or the wrong roles can record them'); end if;
  exception when others then problems := problems || ('failed deletions: ' || sqlerrm); end;
