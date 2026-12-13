-- The shared test member: made through the same doors a real member comes in by, so a check can't pass on a member
-- unlike any real one. Lives only in the test tooling: suite.py and build.py create it as a temporary function at the
-- top of each rolled-back block, so it never stays in the database.
--
--   m := pg_temp.test_member('zzx.ada');                                   -- a member: sign-up, approval, profile, card
--   m := pg_temp.test_member('zzx.ada', 'Ada', p_business => 'Zzx Records');            -- ... who made a business
--   m := pg_temp.test_member('zzx.ada', 'Ada', p_business => 'Zzx Records', p_work_email => true);  -- ... and a work card
--   m := pg_temp.test_member('zzx.ada', p_hear_from => false);            -- left the join form's box 2 unticked
--   m := pg_temp.test_member('zzx.ada', p_hear_from => null);             -- joined from an old copy of the page (one box)
--
-- The doors, in order (each as the role that really uses it):
--   1. join.html, signed out (anon): one signups row with the form's own columns. Box 1 (consent, consent_text) is
--      ticked; box 2 (hear_from, hear_from_text, ticket 52) is ticked unless p_hear_from says otherwise. The
--      signups_consent trigger writes the two consent rows (invites, news), on or off as box 2 says. Where ticket 52's
--      migration isn't, the old one-box form is used (p_hear_from false then stops: there is no box 2 to leave unticked).
--   2. Admin → Sign-ups (an admin from private.admins, signed in with two-factor): admin_signup_decide(approve).
--   3. The welcome function (service role): the invite makes the sign-in account; welcome_sent_at is stamped.
--   4. First sign-in (authenticated, as the member): the profile insert the app's profile form makes, which the
--      "approved create own profile" rule checks. Triggers link the consent rows and make the personal card.
--      Then profile_private, as the form saves it.
--   5. Optional, as the member: a business (businesses_after_insert makes them its admin), and a work email at it
--      (cards_for_work_email makes the work card). Since ticket 51 (work_email_confirm) the app's insert waits to be
--      confirmed: the member then opens the link in the confirmation message, as they would from that inbox.
-- Call it from the block's owner role (not after "set local role"); it leaves the role reset and the caller's claims
-- as they were. The address is p_key || '@example.test', so p_key must be unique in the block.
--
-- Since ticket 27 (20261212222308_former_member.sql) a member made with p_work_email can be deleted in the same
-- transaction: deleting the sign-in leaves a former member, and the work-card trigger steps aside.
create or replace function pg_temp.test_member(p_key text, p_first text default 'Test', p_last text default 'Zzmember',
  p_city text default 'Lima', p_business text default null, p_work_email boolean default false,
  p_searchable boolean default false, p_admin uuid default null, p_hear_from boolean default true) returns uuid
language plpgsql as $fn$
declare
  em text := lower(p_key) || '@example.test';
  saved text := current_setting('request.jwt.claims', true);
  adm uuid := p_admin;
  sid uuid; uid uuid := gen_random_uuid(); biz uuid; done jsonb; tok uuid;
  hnd text := left(regexp_replace(lower(p_key), '[^a-z0-9_]', '_', 'g'), 22) || '_' || substr(md5(random()::text), 1, 6);
  two_boxes boolean := exists (select 1 from pg_attribute where attrelid = 'public.signups'::regclass and attname = 'hear_from' and not attisdropped);
begin
  if p_hear_from is not null and not p_hear_from and not two_boxes then
    raise exception 'test_member: the join form has no box 2 here (ticket 52''s join_two_boxes migration isn''t applied)'; end if;
  -- 1. the join form, signed out
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  if p_hear_from is null or not two_boxes then
    -- the one-box form (before ticket 52, or an old copy of the page): no box 2 answer
    insert into public.signups (first_name, last_name, email, city, linkedin, host_interest, share_interest, topics, consent,
      consent_text, invited_by, heard_about, invite_code, src_card_code, src_tag, src_event, src_wire_sender, src_wire_promo,
      first_source, first_landing, referrer, utm, language)
    values (p_first, p_last, em, p_city, null, 'no', 'busy', '{}', true,
      'I’m happy for Familiar Strangers to keep these details to send me invites and news. I can ask to be removed at any time.',
      null, null, null, null, null, null, null, null, null, '/join.html', null, '{}', 'en');
  else
    -- the two-box form (ticket 52), written by name so this file still loads where the columns aren't
    execute 'insert into public.signups (first_name, last_name, email, city, linkedin, host_interest, share_interest, topics, consent,
      consent_text, hear_from, hear_from_text, invited_by, heard_about, invite_code, src_card_code, src_tag, src_event, src_wire_sender,
      src_wire_promo, first_source, first_landing, referrer, utm, language)
    values ($1, $2, $3, $4, null, ''no'', ''busy'', ''{}'', true, $5, $6, $7,
      null, null, null, null, null, null, null, null, null, ''/join.html'', null, ''{}'', ''en'')'
    using p_first, p_last, em, p_city,
      'I agree to the terms and privacy policy, and I’m happy for Familiar Strangers to keep these details. I can ask to be removed at any time.',
      p_hear_from,
      'Send me event invites, news and promotions from Familiar Strangers and the people and businesses I’m linked to. I can change this any time in Settings.';
  end if;
  reset role;
  select id into sid from public.signups where lower(email) = em;

  -- 2. an admin approves it
  if adm is null then
    select a.user_id into adm from private.admins a join public.profiles p on p.id = a.user_id
    join private.admin_kind_can c on c.kind = a.kind and c.can in ('signups', '*') order by a.user_id limit 1;
  end if;
  if adm is null then raise exception 'test_member: no admin with a profile to approve the sign-up'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated', 'aal', 'aal2',
    'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  done := public.admin_signup_decide(array[sid], 'approve');
  reset role;
  if not done @> to_jsonb(array[sid]) then raise exception 'test_member: the approval changed nothing for %', em; end if;

  -- 3. the welcome function's invite makes the sign-in account
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, invited_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em, now(), now(),
          '{"provider":"email","providers":["email"]}', '{}', now(), now());
  update public.signups set welcome_sent_at = now() where id = sid;

  -- 4. first sign-in: the profile form
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'email', em, 'aal', 'aal1',
    'amr', json_build_array(json_build_object('method', 'otp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  insert into public.profiles (id, handle, first_name, last_name, city, roles, company, linkedin, about, locale, interests,
    host_interest, share_interest, searchable, card_photo, auto_accept)
  values (uid, hnd, p_first, p_last, p_city, 'Producer', null, null, '{}', 'en', '{}', 'no', 'busy', p_searchable, false, false);
  insert into public.profile_private (id, channels, card_shows, birth_day, birth_month)
  values (uid, '{}', '{"email":false,"work_email":false,"channels":true}', null, null)
  on conflict (id) do update set channels = excluded.channels, card_shows = excluded.card_shows;

  -- 5. a business, and a work email at it
  if p_business is not null then
    insert into public.businesses (name, handle, created_by)
    values (p_business, 'zzb' || substr(md5(random()::text), 1, 10), uid) returning id into biz;
    if p_work_email then
      insert into public.work_emails (profile_id, email, title, business_id, position)
      values (uid, lower(p_key) || '@work.example.test', 'Owner', biz, 0);
    end if;
  elsif p_work_email then
    insert into public.work_emails (profile_id, email, title, business_id, position)
    values (uid, lower(p_key) || '@work.example.test', 'Freelance', null, 0);
  end if;
  reset role;
  -- 6. the work email's confirmation link, opened by the member (only where ticket 51's migration is)
  if p_work_email and to_regclass('public.work_email_messages') is not null then
    execute 'select m.token from public.work_email_messages m join public.work_email_requests r on r.id = m.request_id
             where r.profile_id = $1 and not m.held order by m.created_at desc limit 1' into tok using uid;
    set local role authenticated;
    if tok is null or (public.work_email_confirm(tok) ->> 'status') is distinct from 'confirmed' then
      raise exception 'test_member: the work email of % was not confirmed', em; end if;
    reset role;
  end if;
  perform set_config('request.jwt.claims', coalesce(nullif(saved, ''), '{}'), true);   -- '' would break auth.uid()
  return uid;
end $fn$;
