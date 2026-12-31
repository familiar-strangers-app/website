-- Checks for the hold_last_answers migration (new-look 58 part 4: the designer's last answers of 31 Dec). It needs hold_answers,
-- account_closing and event_translations_with_description.
-- People: Kit is put on hold. Ana is going to the same private event and invited Kit; Mia wasn't invited. Hst runs it. Own is an app owner.
--   1. a private event Kit is going to, while on hold: title, day and place, no words about it, and no other guest; any other answer: private
--   2. closing: any capitals and extra spaces, and nothing looser
--   3. closing: an address that doesn't work is said, and isn't kept
-- declare: kit uuid; ana uuid; mia uuid; own uuid; hst uuid; bus uuid; hid uuid; j jsonb; b0 jsonb; k text; n int; r record;

  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.la_call(p_who uuid, p_code boolean, p_sql text, out o jsonb) language plpgsql as $f$
  begin
    begin
      if p_who is null then perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
      else
        perform set_config('request.jwt.claims', json_build_object('sub', p_who, 'role', 'authenticated', 'aal', case when p_code then 'aal2' else 'aal1' end,
          'amr', json_build_array(json_build_object('method', case when p_code then 'totp' else 'otp' end, 'timestamp', extract(epoch from now())::bigint)))::text, true);
        set local role authenticated;
      end if;
      execute 'select to_jsonb(' || p_sql || ')' into o;
      o := coalesce(o, 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  kit := pg_temp.test_member('zz58l.kit', 'Zz58lkit'); ana := pg_temp.test_member('zz58l.ana', 'Zz58lana'); mia := pg_temp.test_member('zz58l.mia', 'Zz58lmia');
  own := pg_temp.test_member('zz58l.own', 'Zz58lown'); hst := pg_temp.test_member('zz58l.hst', 'Zz58lhst', p_business => 'Zz58l Records');
  perform set_config('request.jwt.claims', '{}', true);
  insert into private.admins (user_id, kind) values (own, 'super');
  select id into bus from public.businesses where created_by = hst;
  insert into public.events (host_id, business_id, title, starts_at, timezone, visibility, venue, city, address, description, translations)
  values (hst, bus, 'Zz58l private', now() + interval '5 days', 'Pacific/Auckland', 'hidden', 'Zz58l hall', 'Auckland', 'Zz58l street', 'Zz58l about', '{"ja": {"title": "Zz58l ja", "description": "Zz58l about ja"}}') returning id into hid;
  insert into public.event_invites (event_id, profile_id, invited_by) values (hid, kit, ana), (hid, ana, hst);
  insert into public.rsvps (event_id, profile_id, status, visibility) values (hid, kit, 'going', 'public'), (hid, ana, 'going', 'public');

  -- 1. the private event ----------------------------------------------------------------------------------------------
  b0 := pg_temp.la_call(kit, false, format('public.public_event(%L)', hid));
  if b0 ->> 'description' = 'Zz58l about' and not (b0 ? 'private_going') and not (b0 ? 'on_hold') then ok := ok + 1; else problems := problems || ('1 before the hold: ' || b0::text); end if;
  insert into private.account_holds (member, started_by, message, email) values (kit, own, 'Zz58l why', 'zz58l.kit@example.test');
  j := pg_temp.la_call(kit, false, format('public.public_event(%L)', hid));
  if j ->> 'title' = 'Zz58l private' and j -> 'starts_at' = b0 -> 'starts_at' and j ->> 'venue' = 'Zz58l hall' and j ->> 'city' = 'Auckland' and j ->> 'address' = 'Zz58l street'
     and j -> 'on_hold' = 'true' and j -> 'private_going' = 'true' and j ->> 'my_rsvp' = 'going' and j #>> '{host,name}' = 'Zz58l Records' and not (j ? 'private')
  then ok := ok + 1; else problems := problems || ('1 going: ' || j::text); end if;
  if j -> 'description' = 'null' and j -> 'translations' = '{"ja": {"title": "Zz58l ja"}}' and position('Zz58l about' in j::text) = 0 then ok := ok + 1; else problems := problems || ('1 going, the words about it: ' || j::text); end if;
  if j ? 'title' and j::text !~* 'zz58lana|zz58lhst|zz58lkit|zz58l why' and position(ana::text in j::text) = 0 and position(hst::text in j::text) = 0
     and (select count(*) from jsonb_object_keys(j - 'on_hold' - 'private_going') x where not (b0 ? x)) = 0
  then ok := ok + 1; else problems := problems || ('1 going, somebody else is in it: ' || j::text); end if;
  -- a page from before private_going: with members_only it would say to sign in, and leave the calendar out
  if j ? 'title' and j -> 'members_only' = 'false' and j -> 'member' = 'false' and j -> 'signed_in' = 'true' and j -> 'cancelled' = 'false' and j -> 'over' = 'false' and j ->> 'id' = hid::text
  then ok := ok + 1; else problems := problems || ('1 going, for a page opened before: ' || j::text); end if;
  begin   -- a translations column of another shape is no reason to fail
    update public.events set translations = '{"ja": "words", "es-419": {"title": "Zz58l es"}}' where id = hid;
    j := pg_temp.la_call(kit, false, format('public.public_event(%L)', hid));
    raise exception 'la_undo %', j -> 'translations';
  exception when others then if sqlerrm = 'la_undo {"es-419": {"title": "Zz58l es"}}' then ok := ok + 1; else problems := problems || ('1 odd translations: ' || sqlerrm); end if; end;
  foreach k in array array['maybe', 'not_going', 'none', 'not invited'] loop
    begin
      if k in ('none', 'not invited') then delete from public.rsvps where event_id = hid and profile_id = kit; else update public.rsvps set status = k where event_id = hid and profile_id = kit; end if;
      if k = 'not invited' then delete from public.event_invites where event_id = hid and profile_id = kit; end if;
      j := pg_temp.la_call(kit, false, format('public.public_event(%L)', hid));
      raise exception 'la_undo %', case when j = jsonb_build_object('private', true, 'on_hold', true, 'signed_in', true, 'my_rsvp', case when k in ('maybe', 'not_going') then k end,
        'host', b0 -> 'host') then 'as before' else j::text end;
    exception when others then if sqlerrm = 'la_undo as before' then ok := ok + 1; else problems := problems || format('1 %s: %s', k, sqlerrm); end if; end;
  end loop;
  j := pg_temp.la_call(ana, false, format('public.public_event(%L)', hid));
  if j = b0 then ok := ok + 1; else problems := problems || ('1 Ana, going and not on hold: ' || j::text); end if;
  j := pg_temp.la_call(mia, false, format('public.public_event(%L)', hid));
  if j = jsonb_build_object('private', true, 'signed_in', true, 'host', b0 -> 'host') then ok := ok + 1; else problems := problems || ('1 Mia, not invited: ' || j::text); end if;
  j := pg_temp.la_call(null, false, format('public.public_event(%L)', hid));
  if j = jsonb_build_object('private', true, 'signed_in', false, 'host', b0 -> 'host') then ok := ok + 1; else problems := problems || ('1 a stranger: ' || j::text); end if;

  -- 2. the typed name -------------------------------------------------------------------------------------------------
  update public.profiles set first_name = 'Zoë', last_name = 'O''Zz58l' where id = kit;
  for r in select * from (values ('as it is', 'Zoë O''Zz58l', true), ('small letters', 'zoë o''zz58l', true), ('capitals', 'ZOË O''ZZ58L', true),
      ('capitals, spaces, a curly apostrophe and an accent typed apart', E'  ZOE\u0308   O’ZZ58L \n', true),
      ('without its accent', 'ZOE O''ZZ58L', false), ('one letter short', 'ZOË O''ZZ58', false), ('no space', 'ZOËO''ZZ58L', false), ('the first name', 'ZOË', false),
      ('no apostrophe', 'ZOË OZZ58L', false), ('the address', 'ZZ58L.KIT@EXAMPLE.TEST', false), ('nothing', '', false)) v(what, typed, yes) loop
    begin
      j := pg_temp.la_call(own, true, format('public.admin_account_close(%L, %L)', kit, r.typed));
      raise exception 'la_undo %', case when j = '{"state": "closed"}' then 'closed' when j = '{"error": "wrong name", "code": "22023"}' then 'wrong' else j::text end;
    exception when others then if sqlerrm = 'la_undo ' || (case when r.yes then 'closed' else 'wrong' end) then ok := ok + 1; else problems := problems || format('2 %s: %s', r.what, sqlerrm); end if; end;
  end loop;

  -- 3. the address ----------------------------------------------------------------------------------------------------
  for r in select * from (values ('bounced', true), ('complained', true), ('cleared since', false), ('no address', true)) v(what, unsent) loop
    begin
      if r.what = 'no address' then update auth.users set email = null where id = kit;
      else insert into public.email_blocks (email, reason, cleared_at) values ('zz58l.kit@example.test', case when r.what = 'complained' then 'complained' else 'bounced' end, case when r.what = 'cleared since' then now() end); end if;
      j := pg_temp.la_call(own, true, format('public.admin_account_close(%L, %L)', kit, 'zoë o''zz58l'));
      k := case when j = case when r.unsent then '{"state": "closed", "email": "not_sent"}'::jsonb else '{"state": "closed"}'::jsonb end then 'said' else j::text end;
      select count(*) into n from private.account_emails e where e.address = 'zz58l.kit@example.test';
      if n <> (case when r.unsent then 0 else 1 end) then k := k || format(', %s kept with the address', n); end if;
      select count(*) into n from jsonb_array_elements(public.account_emails_due(100)) e where e ->> 'email' = 'zz58l.kit@example.test';
      if n <> (case when r.unsent then 0 else 1 end) then k := k || format(', %s due', n); end if;
      if exists (select 1 from auth.users where id = kit) or not private.account_was_closed(kit) then k := k || ', not closed'; end if;
      if pg_temp.la_call(own, true, format('public.admin_account_close(%L, %L)', kit, 'x')) <> '{"state": "closed", "already": true}' then k := k || ', again is not already'; end if;
      raise exception 'la_undo %', k;
    exception when others then if sqlerrm = 'la_undo said' then ok := ok + 1; else problems := problems || format('3 %s: %s', r.what, sqlerrm); end if; end;
  end loop;

  if has_function_privilege('anon', 'public.public_event(uuid)', 'execute') and has_function_privilege('authenticated', 'public.public_event(uuid)', 'execute')
     and has_function_privilege('authenticated', 'public.admin_account_close(uuid,text)', 'execute') and not has_function_privilege('anon', 'public.admin_account_close(uuid,text)', 'execute')
  then ok := ok + 1; else problems := problems || 'the grants changed'::text; end if;
