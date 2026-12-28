-- Checks for the my_issue_for_everyone migration (new look, ticket 88): My issue is on for everyone, whatever the stored
-- switch says, and an old copy of the app that still sends the switch changes nothing.
-- The cast: Una, a member who follows a business with a published wire, is on one of its lists, and whose stored switch
-- is off; Vic, a member
-- with no saved choices at all.
-- Holds on a database that already has the migration. Nothing here is kept.
-- declare: una uuid; vic uuid; own uuid; biz uuid; snd uuid; pa uuid; pold uuid; pl uuid; li uuid; cl_una text; cl_vic text; st timestamptz; wk date; r jsonb; n int; w public.wire_prefs;

-- migration again
  perform set_config('request.jwt.claims', '{}', true);

  una := pg_temp.test_member('zz88.una', 'Una', 'Zzissue');
  vic := pg_temp.test_member('zz88.vic', 'Vic', 'Zzissue');
  own := pg_temp.test_member('zz88.own', 'Olu', 'Zzissue', p_business => 'Zz88 Records');
  cl_una := json_build_object('sub', una, 'role', 'authenticated')::text;
  cl_vic := json_build_object('sub', vic, 'role', 'authenticated')::text;
  select id into biz from public.businesses where created_by = own;
  insert into public.wire_senders (address, domain, profile_id, business_id, status) values ('zz88@w88.test', 'w88.test', own, biz, 'remembered') returning id into snd;
  st := private.wire_issue_start(una);
  -- one promo in this week's issue, one in the week before
  insert into public.wire_promos (business_id, sender_id, state, title, audience, published_at) values (biz, snd, 'published', 'Zz88 this week', 'open', st - interval '1 hour') returning id into pa;
  insert into public.wire_promos (business_id, sender_id, state, title, audience, published_at) values (biz, snd, 'published', 'Zz88 week before', 'open', st - interval '8 days') returning id into pold;
  -- and one in this week's sent only to a list Una is on
  insert into public.wire_promos (business_id, sender_id, state, title, audience, published_at) values (biz, snd, 'published', 'Zz88 to a list', 'limited', st - interval '2 hours') returning id into pl;
  insert into public.lists (name, business_id, created_by) values ('Zz88 list', biz, own) returning id into li;
  insert into public.list_members (list_id, profile_id, added_by) values (li, una, own);
  insert into public.wire_promo_lists (promo_id, list_id) values (pl, li);
  update public.wire_promos set dup_group_id = id where id in (pa, pold, pl);
  insert into public.business_follows (business_id, profile_id) values (biz, una) on conflict do nothing;
  -- the switch, off, as a member who used it before this left it
  insert into public.wire_prefs (profile_id) values (una) on conflict do nothing;
  update public.wire_prefs set issue_on = false where profile_id = una;

  -- 1. the stored switch is off: this week's issue is there all the same
  begin
    perform set_config('request.jwt.claims', cl_una, true); set local role authenticated;
    r := public.wire_issue(null);
    reset role;
    wk := (r ->> 'week')::date;
    if exists (select 1 from jsonb_array_elements(r -> 'items') e where (e ->> 'id')::uuid = pa) and r ->> 'cover' is not null then ok := ok + 1;
    else problems := problems || ('this week''s issue with the stored switch off: ' || left(r::text, 200)); end if;
    if r -> 'off' = 'false'::jsonb then ok := ok + 1; else problems := problems || ('off is ' || coalesce((r -> 'off')::text, 'missing')); end if;
    if exists (select 1 from public.wire_issue_items where profile_id = una and week = wk and promo_id = pa) then ok := ok + 1; else problems := problems || 'this week''s issue was not kept'::text; end if;
    if exists (select 1 from jsonb_array_elements(r -> 'items') e where (e ->> 'id')::uuid = pl)
       and exists (select 1 from public.wire_issue_items where profile_id = una and promo_id = pl and via = 'list')
    then ok := ok + 1; else problems := problems || 'a promo sent to a list Una is on is not in this week''s issue'::text; end if;
    -- an earlier week, empty until now because the switch was off, is built when it's opened
    set local role authenticated;
    r := public.wire_issue(wk - 7);
    reset role;
    if (r ->> 'week')::date = wk - 7 and r -> 'off' = 'false'::jsonb and exists (select 1 from jsonb_array_elements(r -> 'items') e where (e ->> 'id')::uuid = pold)
    then ok := ok + 1; else problems := problems || ('the week before: ' || left(r::text, 200)); end if;
    -- a week that hasn't come says off false too
    set local role authenticated;
    r := public.wire_issue(wk + 14);
    reset role;
    if r -> 'off' = 'false'::jsonb and r -> 'items' = '[]'::jsonb then ok := ok + 1; else problems := problems || ('a week to come: ' || left(r::text, 200)); end if;
  exception when others then reset role; problems := problems || ('reading My issue: ' || sqlerrm); end;

  -- 2. what an old copy of the app reads for its switch: on
  begin
    perform set_config('request.jwt.claims', cl_una, true); set local role authenticated;
    r := public.wire_prefs_get();
    reset role;
    if r -> 'issue_on' = 'true'::jsonb then ok := ok + 1; else problems := problems || ('issue_on reads ' || coalesce((r -> 'issue_on')::text, 'missing')); end if;
  exception when others then reset role; problems := problems || ('wire_prefs_get: ' || sqlerrm); end;

  -- 3. an old copy of the app sends the switch, off and then on: nothing stored, nothing logged, the issue still there
  begin
    perform set_config('request.jwt.claims', cl_una, true); set local role authenticated;
    perform public.wire_prefs_set(true, null, null, null, 'settings');
    reset role;
    select * into w from public.wire_prefs where profile_id = una;
    if not w.issue_on then ok := ok + 1; else problems := problems || 'sending on changed the stored switch'::text; end if;
    update public.wire_prefs set issue_on = true where profile_id = una;
    set local role authenticated;
    perform public.wire_prefs_set(false, null, null, null, 'settings');
    reset role;
    select * into w from public.wire_prefs where profile_id = una;
    if w.issue_on then ok := ok + 1; else problems := problems || 'sending off changed the stored switch'::text; end if;
    update public.wire_prefs set issue_on = false where profile_id = una;
    select count(*) into n from public.wire_following_log where profile_id = una;
    if n = 0 then ok := ok + 1; else problems := problems || format('sending the switch logged %s rows', n); end if;
    set local role authenticated;
    r := public.wire_issue(null);
    reset role;
    if exists (select 1 from jsonb_array_elements(r -> 'items') e where (e ->> 'id')::uuid = pa) and r -> 'off' = 'false'::jsonb then ok := ok + 1;
    else problems := problems || ('My issue after sending off: ' || left(r::text, 200)); end if;
  exception when others then reset role; problems := problems || ('sending the switch: ' || sqlerrm); end;

  -- 4. a filters save, as the app sends it, still saves and logs, and leaves the stored switch alone
  begin
    perform set_config('request.jwt.claims', cl_una, true); set local role authenticated;
    perform public.wire_prefs_set(null, array['label'], null, null, 'settings');
    reset role;
    select * into w from public.wire_prefs where profile_id = una;
    if w.types = array['label'] and w.genres = '{}' and w.territories = '{}' and not w.issue_on then ok := ok + 1; else problems := problems || ('a filters save kept ' || to_jsonb(w)::text); end if;
    if (select array_agg(l.what || '/' || l.source || '/' || (l.value -> 'types')::text) from public.wire_following_log l where l.profile_id = una) = array['filters/settings/["label"]']
    then ok := ok + 1; else problems := problems || 'a filters save is not logged once, as filters'::text; end if;
  exception when others then reset role; problems := problems || ('a filters save: ' || sqlerrm); end;

  -- 5. the first filters save of a member with nothing saved: the new row's switch is on
  begin
    if not exists (select 1 from public.wire_prefs where profile_id = vic) then ok := ok + 1; else problems := problems || 'Vic starts with saved choices'::text; end if;
    perform set_config('request.jwt.claims', cl_vic, true); set local role authenticated;
    perform public.wire_prefs_set(null, array['label'], null, null, 'settings');
    reset role;
    select * into w from public.wire_prefs where profile_id = vic;
    if w.issue_on and w.types = array['label'] then ok := ok + 1; else problems := problems || ('a first filters save kept ' || coalesce(to_jsonb(w)::text, 'nothing')); end if;
    if (select array_agg(l.what) from public.wire_following_log l where l.profile_id = vic) = array['filters'] then ok := ok + 1; else problems := problems || 'a first filters save logged something else'::text; end if;
  exception when others then reset role; problems := problems || ('a first filters save: ' || sqlerrm); end;

  -- 6. who may call the three is as it was
  begin
    if (select bool_and(has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute'))
        from unnest(array['public.wire_issue(date)', 'public.wire_prefs_get()', 'public.wire_prefs_set(boolean, text[], text[], text[], text)']) f)
    then ok := ok + 1; else problems := problems || 'who may call the three functions changed'::text; end if;
  exception when others then problems := problems || ('grants: ' || sqlerrm); end;
  perform set_config('request.jwt.claims', '{}', true);
