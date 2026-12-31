-- Checks for the event_translations_with_description migration (new-look 58 part 4). It needs hold_answers.
-- Who is given an event's description, and the same words in the languages it's translated into: six kinds of caller, on a public,
-- a members-only and a private event, each with a translation in Japanese and in Spanish.
-- People: Hst runs the events. Ana is a member, invited to the private one and going. Kit is on hold and still going to all three.
-- Nel is signed in with no profile. Gus was invited by email and has no account.
--   1. each caller and event, as private.event_page_json answers      2. the same, through public_event      3. Gus's links
--   4. a translation of another shape    5. everything else in the answer
-- declare: hst uuid; ana uuid; kit uuid; own uuid; nel uuid; bus uuid; ev uuid; tk uuid; w uuid; v text; k text; tr jsonb; cut jsonb; want jsonb; j jsonb; p jsonb; full_ boolean; n int;

  perform set_config('request.jwt.claims', '{}', true);
  create or replace function pg_temp.et_call(p_who uuid, p_role text, p_sql text, out o jsonb) language plpgsql as $f$
  begin
    begin
      perform set_config('request.jwt.claims', case when p_who is null then '{"role":"anon"}'
        else json_build_object('sub', p_who, 'role', 'authenticated', 'aal', 'aal1')::text end, true);
      if p_role = 'caller' then if p_who is null then set local role anon; else set local role authenticated; end if; end if;
      execute 'select to_jsonb(' || p_sql || ')' into o;
      o := coalesce(o, 'null'::jsonb);
    exception when others then o := jsonb_build_object('error', sqlerrm, 'code', sqlstate); end;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  end $f$;
  hst := pg_temp.test_member('zzet.hst', 'Zzethst', p_business => 'Zzet Records'); ana := pg_temp.test_member('zzet.ana', 'Zzetana');
  kit := pg_temp.test_member('zzet.kit', 'Zzetkit'); own := pg_temp.test_member('zzet.own', 'Zzetown');
  perform set_config('request.jwt.claims', '{}', true);
  nel := gen_random_uuid();
  insert into auth.users (id, email, aud, role) values (nel, 'zzet.nel.' || substr(md5(nel::text), 1, 6) || '@example.test', 'authenticated', 'authenticated');
  select id into bus from public.businesses where created_by = hst;
  tr := '{"ja": {"title": "Zzet ja", "description": "Zzet words ja", "note": "Zzet note"}, "es-419": {"description": "Zzet words es"}}';
  cut := '{"ja": {"title": "Zzet ja", "note": "Zzet note"}, "es-419": {}}';

  foreach v in array array['public', 'members', 'hidden'] loop
    insert into public.events (host_id, business_id, title, starts_at, timezone, visibility, venue, city, address, description, translations)
    values (hst, bus, 'Zzet ' || v, now() + interval '5 days', 'Pacific/Auckland', v, 'Zzet hall', 'Auckland', 'Zzet street', 'Zzet words', tr) returning id into ev;
    if v = 'hidden' then insert into public.event_invites (event_id, profile_id, invited_by) values (ev, ana, hst), (ev, kit, hst); end if;
    insert into public.rsvps (event_id, profile_id, status, visibility) values (ev, ana, 'going', 'public'), (ev, kit, 'going', 'public');
    if not private.on_hold(kit) then insert into private.account_holds (member, started_by, message, email) values (kit, own, 'Zzet why', 'zzet.kit@example.test'); end if;

    foreach k in array array['signed out', 'no profile', 'a member', 'on hold', 'runs it'] loop
      w := case k when 'no profile' then nel when 'a member' then ana when 'on hold' then kit when 'runs it' then hst end;
      full_ := v = 'public' or k in ('a member', 'runs it');
      want := case when full_ then tr else cut end;
      -- 1. the function every page's answer comes from
      j := pg_temp.et_call(w, 'owner', format('private.event_page_json(%L)', ev));
      if j ->> 'title' = 'Zzet ' || v and j -> 'translations' = want and (j ->> 'description' is not distinct from case when full_ then 'Zzet words' end)
         and (position('Zzet words' in j::text) > 0) = full_
      then ok := ok + 1; else problems := problems || format('1 %s, %s: %s', v, k, j); end if;
      -- 5. the rest of it
      if j ->> 'venue' = 'Zzet hall' and j ->> 'city' = 'Auckland' and (j ->> 'address' is not distinct from case when k in ('a member', 'on hold', 'runs it') then 'Zzet street' end)
         and j -> 'members_only' = to_jsonb(v <> 'public') and j -> 'member' = to_jsonb(k in ('a member', 'runs it')) and j -> 'signed_in' = to_jsonb(w is not null)
         and (j ? 'on_hold') = (k = 'on hold') and j #>> '{host,name}' = 'Zzet Records' and (select count(*) from jsonb_object_keys(j - 'on_hold')) = 23
      then ok := ok + 1; else problems := problems || format('5 %s, %s: %s', v, k, j); end if;
      -- 2. as the caller asks for it
      p := pg_temp.et_call(w, 'caller', format('public.public_event(%L)', ev));
      if (case when v = 'hidden' and k in ('signed out', 'no profile') then p -> 'private' = 'true' and not (p ? 'translations') and position('Zzet words' in p::text) = 0
              when v = 'hidden' and k = 'on hold' then position('Zzet words' in p::text) = 0 and (p -> 'private' = 'true' or p -> 'translations' = cut)
              else p = j end)
      then ok := ok + 1; else problems := problems || format('2 %s, %s: %s', v, k, p); end if;
    end loop;

    -- 3. Gus: the description is his invite's own; the event beside it is as a stranger is given it
    insert into public.guest_invites (event_id, guest_name, guest_email, invited_by, business_id) values (ev, 'Gus Zzet', 'zzet.gus@example.test', hst, bus) returning link_token into tk;
    j := pg_temp.et_call(null, 'caller', format('public.guest_invite_view(%L)', tk));
    if j ->> 'description' = 'Zzet words' and (j ? 'event') = (v = 'hidden') and (v <> 'hidden' or (j #> '{event,translations}' = cut and j #> '{event,description}' = 'null' and j #>> '{event,title}' = 'Zzet hidden'))
    then ok := ok + 1; else problems := problems || format('3 %s, an invited guest: %s', v, j); end if;

    -- 4. other shapes: nobody's page fails, and a member is given what is there
    for p in select x from jsonb_array_elements('[{"ja": "Zzet words", "es-419": {"title": "Zzet es"}}, ["Zzet words"], {}]') x loop
      begin
        update public.events set translations = p where id = ev;
        j := pg_temp.et_call(null, 'owner', format('private.event_page_json(%L)', ev));
        want := pg_temp.et_call(ana, 'owner', format('private.event_page_json(%L)', ev));
        raise exception 'et_undo %', case when want -> 'translations' = p and j -> 'translations' = case when v = 'public' then p when p ? 'ja' then '{"es-419": {"title": "Zzet es"}}' when p = '{}' then p else 'null' end
          then 'right' else (j -> 'translations')::text || (want -> 'translations')::text end;
      exception when others then if sqlerrm = 'et_undo right' then ok := ok + 1; else problems := problems || format('4 %s, %s: %s', v, p, sqlerrm); end if; end;
    end loop;
  end loop;

  -- nobody but the database's own functions may call it
  select count(*) into n from unnest(array['anon', 'authenticated']) r where has_function_privilege(r, 'private.event_page_json(uuid)', 'execute');
  if n = 0 then ok := ok + 1; else problems := problems || '5 private.event_page_json: open to members'::text; end if;
