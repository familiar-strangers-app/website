-- Checks for the card_way_switches migration (new look, ticket 91): a switch for each way to reach you, and for each work
-- email on its own card, read by the card link; and a member's update to card_shows keeping the keys it doesn't carry.
-- People (all through pg_temp.test_member): Ann, with every way filled in, a business and two work emails, ONE and TWO
-- (the second put in as the block's owner); Bob, another member, who opens her cards; Cal, who has no private row until
-- check 5.
-- Every expected answer is written out by hand. The block's owner writes card_shows plainly, so a row can lose a key here.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ann uuid; bob uuid; cal uuid; cl_ann text; cl_bob text; cl_cal text; w1 uuid; w2 uuid; hn text; tok uuid; bz public.businesses; codes uuid[]; faces uuid[]; r record; got text; js jsonb; base jsonb;

  perform set_config('request.jwt.claims', '{}', true);

  -- cs_read runs one query as a member (or, with null claims, as a stranger) and gives its one value as text, or
  -- 'ERR <sqlstate>'; cs_write runs one write the same way and gives the rows it changed, or 'ERR <sqlstate>'.
  execute $f$
  create function pg_temp.cs_read(cl text, q text, out res text) language plpgsql as $q$
  begin
    perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
    if cl is null then set local role anon; else set local role authenticated; end if;
    execute q into res;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  execute $f$
  create function pg_temp.cs_write(cl text, q text, out res text) language plpgsql as $q$
  declare k int;
  begin
    perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
    if cl is null then set local role anon; else set local role authenticated; end if;
    execute q; get diagnostics k = row_count; res := k::text;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  -- cs_save is the app's own save of the card's switches: an upsert of id and card_shows
  execute $f$
  create function pg_temp.cs_save(cl text, who uuid, v text) returns text language sql as $q$
    select pg_temp.cs_write(cl, format('insert into public.profile_private (id, card_shows) values (%L, %L) on conflict (id) do update set id = excluded.id, card_shows = excluded.card_shows', who, v))
  $q$ $f$;
  -- cs_look opens three cards (the personal one, then the two work cards) as a stranger and as a member, by each card's
  -- own code (open_card) and by the old shared code with the work email's id (public_card). It gives the one answer all
  -- four got, or 'DIFFER' and each of them.
  --   'ways'       the ways the cards show, in order; one answer when the three cards show the same
  --   'addresses'  for each card: which it is, its email, its work email ('login', 'one', 'two', '-' for none)
  execute $f$
  create function pg_temp.cs_look(part text, cl text, hn text, tok uuid, codes uuid[], faces uuid[], out res text) language plpgsql as $q$
  declare v record; i int; a text; j jsonb; line text; lines text[]; answers text[] := '{}';
  begin
    for v in select * from (values (null::text, 'own'), (null, 'old'), (cl, 'own'), (cl, 'old')) x(viewer, door) loop
      lines := '{}';
      for i in 1..3 loop
        a := pg_temp.cs_read(v.viewer, case v.door when 'own' then format('select public.open_card(%L, %L, null, null)::text', hn, codes[i])
          else format('select public.public_card(%L, %L, %L)::text', hn, tok, faces[i]) end);
        if a is null or a like 'ERR%' then line := coalesce(a, 'no card');
        else
          j := a::jsonb;
          if jsonb_typeof(j -> 'channels') is distinct from 'object' or not j ? 'linkedin' or not j ? 'work_email' then line := 'another shape';
          elsif part = 'ways' then
            select coalesce(string_agg(k, ' ' order by o), 'none') into line from (
              select k, o from unnest(array['instagram', 'signal', 'whatsapp', 'telegram']) with ordinality u(k, o) where (j -> 'channels') ->> k = 'zzcs-' || k
              union all select 'linkedin', 5 where j ->> 'linkedin' = 'https://example.test/zzcs') s;
          else
            line := concat_ws(' ', case   -- ONE's card has a face, its page's; TWO has no page, so none (ticket 93)
                when j ->> 'roles' = 'Owner' and jsonb_typeof(j -> 'face') = 'object' or j ->> 'roles' = 'Adviser' and j -> 'face' = 'null'::jsonb then 'work'
                when j ->> 'roles' = 'Producer' and j -> 'face' = 'null'::jsonb then 'personal' else 'another face' end,
              case j ->> 'email' when 'zzcs.ann@example.test' then 'login' else coalesce(j ->> 'email', '-') end,
              case j ->> 'work_email' when 'zzcs.ann@work.example.test' then 'one' when 'zzcs.two@work.example.test' then 'two' else coalesce(j ->> 'work_email', '-') end);
          end if;
        end if;
        if part <> 'ways' or not line = any (lines) then lines := lines || line; end if;
      end loop;
      line := array_to_string(lines, ', ');
      if not line = any (answers) then answers := answers || line; end if;
    end loop;
    res := case when cardinality(answers) = 1 then answers[1] else 'DIFFER: ' || array_to_string(answers, ' | ') end;
  end $q$ $f$;

  ann := pg_temp.test_member('zzcs.ann', 'Ann', p_business => 'Zzcs Records', p_work_email => true);
  bob := pg_temp.test_member('zzcs.bob', 'Bob');
  cal := pg_temp.test_member('zzcs.cal', 'Cal');
  cl_ann := json_build_object('sub', ann, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_cal := json_build_object('sub', cal, 'role', 'authenticated')::text;
  update public.profiles set linkedin = 'https://example.test/zzcs' where id = ann;
  update public.profile_private set channels = '{"instagram":"zzcs-instagram","signal":"zzcs-signal","whatsapp":"zzcs-whatsapp","telegram":"zzcs-telegram"}' where id = ann;
  select id into w1 from public.work_emails where profile_id = ann;
  insert into public.work_emails (profile_id, email, title, position) values (ann, 'zzcs.two@work.example.test', 'Adviser', 1) returning id into w2;
  select handle, card_token into hn, tok from public.profiles where id = ann;
  select b.* into bz from public.businesses b join public.work_emails w on w.business_id = b.id where w.id = w1;
  faces := array[null, w1, w2]::uuid[];
  codes := array[(select code from public.cards where profile_id = ann and kind = 'personal'),
    (select code from public.cards where work_email_id = w1), (select code from public.cards where work_email_id = w2)];
  if array_position(codes, null) is null and w1 is not null and bz.id is not null then ok := ok + 1;
  else problems := problems || 'premise: Ann hasn''t her three cards'::text; end if;

  -- 1. the three old keys only: the whole answer, as it has always been
  for r in select * from (values
    ('channels on', '{"email":true,"work_email":true,"channels":true}', true),
    ('channels off', '{"email":true,"work_email":true,"channels":false}', false)) v(label, shows, chans) loop
    begin
      update public.profile_private set card_shows = r.shows::jsonb where id = ann;
      base := jsonb_build_object('handle', hn, 'channels', case when r.chans
        then '{"instagram":"zzcs-instagram","signal":"zzcs-signal","whatsapp":"zzcs-whatsapp","telegram":"zzcs-telegram"}'::jsonb else '{}'::jsonb end)
        || '{"aka":null,"first_name":"Ann","last_name":"Zzmember","city":"Lima","linkedin":"https://example.test/zzcs","avatar_path":null}'::jsonb;
      js := base || '{"roles":"Producer","company":null,"email":"zzcs.ann@example.test","work_email":null,"face":null}'::jsonb;
      got := pg_temp.cs_read(null, format('select public.open_card(%L, %L, null, null)::text', hn, codes[1]));
      if got::jsonb = js || '{"member":false}'::jsonb then ok := ok + 1; else problems := problems || ('1 ' || r.label || ': the personal card is ' || coalesce(got, 'nothing')); end if;
      got := pg_temp.cs_read(cl_bob, format('select public.public_card(%L, %L, null)::text', hn, tok));
      if got::jsonb = js then ok := ok + 1; else problems := problems || ('1 ' || r.label || ': the personal card by the old link is ' || coalesce(got, 'nothing')); end if;
      js := base || '{"roles":"Owner","company":"Zzcs Records","email":null,"work_email":"zzcs.ann@work.example.test"}'::jsonb
        || jsonb_build_object('face', jsonb_build_object('id', w1, 'name', 'Zzcs Records', 'handle', bz.handle, 'logo_path', null, 'description', null));
      got := pg_temp.cs_read(cl_bob, format('select public.open_card(%L, %L, null, null)::text', hn, codes[2]));
      if got::jsonb = js || '{"member":true}'::jsonb then ok := ok + 1; else problems := problems || ('1 ' || r.label || ': the work card is ' || coalesce(got, 'nothing')); end if;
      got := pg_temp.cs_read(null, format('select public.public_card(%L, %L, %L)::text', hn, tok, w1));
      if got::jsonb = js then ok := ok + 1; else problems := problems || ('1 ' || r.label || ': the work card by the old link is ' || coalesce(got, 'nothing')); end if;
    exception when others then problems := problems || ('1 ' || r.label || ': ' || sqlerrm); end;
  end loop;

  -- 2. the ways, the same on all three cards, for a stranger and a member, by the new and the old link
  for r in select * from (values
    ('the default',                    '{"email":false,"work_email":false,"channels":true}',  'instagram signal whatsapp telegram linkedin'),
    ('channels off',                   '{"email":false,"work_email":false,"channels":false}', 'linkedin'),
    ('no keys',                        '{}',                                                  'instagram signal whatsapp telegram linkedin'),
    ('email only',                     '{"email":true}',                                      'instagram signal whatsapp telegram linkedin'),
    ('whatsapp off, channels on',      '{"channels":true,"whatsapp":false}',                  'instagram signal telegram linkedin'),
    ('whatsapp on, channels off',      '{"channels":false,"whatsapp":true}',                  'whatsapp linkedin'),
    ('whatsapp off, no channels key',  '{"whatsapp":false}',                                  'instagram signal telegram linkedin'),
    ('whatsapp on, no channels key',   '{"whatsapp":true}',                                   'instagram signal whatsapp telegram linkedin'),
    ('instagram off',                  '{"channels":true,"instagram":false}',                 'signal whatsapp telegram linkedin'),
    ('signal off',                     '{"channels":true,"signal":false}',                    'instagram whatsapp telegram linkedin'),
    ('telegram off',                   '{"channels":true,"telegram":false}',                  'instagram signal whatsapp linkedin'),
    ('instagram on, channels off',     '{"channels":false,"instagram":true}',                 'instagram linkedin'),
    ('signal on, channels off',        '{"channels":false,"signal":true}',                    'signal linkedin'),
    ('telegram on, channels off',      '{"channels":false,"telegram":true}',                  'telegram linkedin'),
    ('linkedin off',                   '{"channels":true,"linkedin":false}',                  'instagram signal whatsapp telegram'),
    ('linkedin off, channels off',     '{"channels":false,"linkedin":false}',                 'none'),
    ('linkedin on, channels off',      '{"channels":false,"linkedin":true}',                  'linkedin'),
    ('whatsapp words, channels off',   '{"channels":false,"whatsapp":"yes please"}',          'linkedin'),
    ('whatsapp words, channels on',    '{"channels":true,"whatsapp":"yes please"}',           'instagram signal whatsapp telegram linkedin'),
    ('whatsapp a number',              '{"channels":true,"whatsapp":3}',                      'instagram signal whatsapp telegram linkedin'),
    ('whatsapp null, channels off',    '{"channels":false,"whatsapp":null}',                  'linkedin'),
    ('whatsapp an object',             '{"channels":false,"whatsapp":{"on":true}}',           'linkedin'),
    ('linkedin words',                 '{"channels":false,"linkedin":"yes please"}',          'linkedin'),
    ('linkedin a number',              '{"channels":false,"linkedin":3}',                     'linkedin'),
    ('channels words',                 '{"channels":"yes please"}',                           'instagram signal whatsapp telegram linkedin'),
    ('channels a number, signal off',  '{"channels":3,"signal":false}',                       'instagram whatsapp telegram linkedin'),
    ('email and work_email not yes or no', '{"channels":false,"email":"yes please","work_email":3}', 'linkedin'),
    ('a key nobody knows',             '{"channels":false,"pigeon":true}',                    'linkedin'),
    ('an array',                       '["whatsapp"]',                                        'instagram signal whatsapp telegram linkedin'),
    ('a number',                       '3',                                                   'instagram signal whatsapp telegram linkedin'),
    ('a string',                       '"yes please"',                                        'instagram signal whatsapp telegram linkedin'),
    ('null',                           'null',                                                'instagram signal whatsapp telegram linkedin')) v(label, shows, want) loop
    begin
      update public.profile_private set card_shows = r.shows::jsonb where id = ann;
      got := pg_temp.cs_look('ways', cl_bob, hn, tok, codes, faces);
      if got = r.want then ok := ok + 1; else problems := problems || ('2 ' || r.label || ': ' || coalesce(got, 'nothing')); end if;
    exception when others then problems := problems || ('2 ' || r.label || ': ' || sqlerrm); end;
  end loop;

  -- 3. the addresses, card by card: personal, work card ONE, work card TWO. ONE and TWO stand for the work emails' ids.
  --    Bob's own row says yes to both of them throughout, and changes nothing on Ann's cards.
  begin
    update public.profile_private set card_shows = jsonb_build_object('work_email', true, 'work_emails', jsonb_build_object(w1, true, w2, true)) where id = bob;
  exception when others then problems := problems || ('3 Bob''s row: ' || sqlerrm); end;
  for r in select * from (values
    ('the default',                        '{"email":false,"work_email":false,"channels":true}',             'personal - -, work - -, work - -'),
    ('the old key on',                     '{"work_email":true}',                                            'personal - -, work - one, work - two'),
    ('the old key off',                    '{"work_email":false}',                                           'personal - -, work - -, work - -'),
    ('no keys',                            '{}',                                                             'personal - -, work - -, work - -'),
    ('email only',                         '{"email":true}',                                                 'personal login -, work - -, work - -'),
    ('one off, the old key on',            '{"work_email":true,"work_emails":{"ONE":false,"TWO":true}}',     'personal - -, work - -, work - two'),
    ('two off, the old key on',            '{"work_email":true,"work_emails":{"ONE":true,"TWO":false}}',     'personal - -, work - one, work - -'),
    ('one on, the old key off',            '{"work_email":false,"work_emails":{"ONE":true}}',                'personal - -, work - one, work - -'),
    ('one on, no old key',                 '{"work_emails":{"ONE":true}}',                                   'personal - -, work - one, work - -'),
    ('one off, no old key',                '{"work_emails":{"ONE":false}}',                                  'personal - -, work - -, work - -'),
    ('no entry for one, the old key on',   '{"work_email":true,"work_emails":{"TWO":true}}',                 'personal - -, work - -, work - two'),
    ('no entry for one, the old key off',  '{"work_email":false,"work_emails":{"TWO":true}}',                'personal - -, work - -, work - two'),
    ('no entries, the old key on',         '{"work_email":true,"work_emails":{}}',                           'personal - -, work - -, work - -'),
    ('no entries, the old key off',        '{"work_email":false,"work_emails":{}}',                          'personal - -, work - -, work - -'),
    ('one words, the old key on',          '{"work_email":true,"work_emails":{"ONE":"yes please","TWO":true}}', 'personal - -, work - -, work - two'),
    ('a number and a null',                '{"work_email":true,"work_emails":{"ONE":3,"TWO":null}}',         'personal - -, work - -, work - -'),
    ('an id in capitals is no entry',      '{"work_email":true,"work_emails":{"CAPITALS":true}}',            'personal - -, work - -, work - -'),
    ('work_emails words, the old key on',  '{"work_email":true,"work_emails":"yes please"}',                 'personal - -, work - one, work - two'),
    ('work_emails words, the old key off', '{"work_email":false,"work_emails":"yes please"}',                'personal - -, work - -, work - -'),
    ('work_emails true, no old key',       '{"work_emails":true}',                                           'personal - -, work - -, work - -'),
    ('work_emails an array',               '{"work_email":true,"work_emails":["ONE"]}',                      'personal - -, work - one, work - two'),
    ('work_emails null',                   '{"work_email":true,"work_emails":null}',                         'personal - -, work - one, work - two'),
    ('the old key words',                  '{"email":true,"work_email":"yes please"}',                       'personal login -, work - -, work - -'),
    ('email a number',                     '{"email":3,"work_email":true}',                                  'personal - -, work - one, work - two'),
    ('everything on',                      '{"email":true,"work_email":true,"work_emails":{"ONE":true,"TWO":true}}', 'personal login -, work - one, work - two'),
    ('an array',                           '["work_email"]',                                                 'personal - -, work - -, work - -'),
    ('a number',                           '3',                                                              'personal - -, work - -, work - -'),
    ('a string',                           '"yes please"',                                                   'personal - -, work - -, work - -'),
    ('null',                               'null',                                                           'personal - -, work - -, work - -')) v(label, shows, want) loop
    begin
      update public.profile_private set card_shows = replace(replace(replace(r.shows, 'ONE', w1::text), 'TWO', w2::text), 'CAPITALS', upper(w1::text))::jsonb where id = ann;
      got := pg_temp.cs_look('addresses', cl_bob, hn, tok, codes, faces);
      if got = r.want then ok := ok + 1; else problems := problems || ('3 ' || r.label || ': ' || coalesce(got, 'nothing')); end if;
    exception when others then problems := problems || ('3 ' || r.label || ': ' || sqlerrm); end;
  end loop;

  -- 4. a member's saves. Each starts from the row the block's owner writes, plainly: what's sent, what the row then
  --    holds, and what the cards show.
  for r in select * from (values
    ('an old page', '{"email":false,"work_email":false,"channels":false,"whatsapp":false,"work_emails":{"ONE":false}}',
      '{"email":true,"work_email":true,"channels":true}',
      '{"email":true,"work_email":true,"channels":true,"whatsapp":false,"work_emails":{"ONE":false}}',
      'instagram signal telegram linkedin', 'personal login -, work - -, work - -'),
    ('new values', '{"email":true,"channels":false,"whatsapp":false,"linkedin":true,"work_emails":{"ONE":false,"TWO":true}}',
      '{"email":false,"whatsapp":true,"linkedin":false,"work_emails":{"ONE":true,"TWO":false}}',
      '{"email":false,"channels":false,"whatsapp":true,"linkedin":false,"work_emails":{"ONE":true,"TWO":false}}',
      'whatsapp', 'personal - -, work - one, work - -'),
    ('one id fewer', '{"work_email":true,"channels":true,"work_emails":{"ONE":true,"TWO":true}}',
      '{"work_emails":{"TWO":true}}',
      '{"work_email":true,"channels":true,"work_emails":{"TWO":true}}',
      'instagram signal whatsapp telegram linkedin', 'personal - -, work - -, work - two'),
    ('an empty object', '{"channels":false,"signal":true}', '{}', '{"channels":false,"signal":true}', 'signal linkedin', 'personal - -, work - -, work - -'),
    ('an array over an object', '{"channels":false,"whatsapp":false}', '["whatsapp"]', '["whatsapp"]',
      'instagram signal whatsapp telegram linkedin', 'personal - -, work - -, work - -'),
    ('a string over an object', '{"channels":false}', '"yes please"', '"yes please"',
      'instagram signal whatsapp telegram linkedin', 'personal - -, work - -, work - -'),
    ('null over an object', '{"channels":false}', 'null', 'null', 'instagram signal whatsapp telegram linkedin', 'personal - -, work - -, work - -'),
    ('an object over a number', '3', '{"email":true,"whatsapp":false}', '{"email":true,"whatsapp":false}',
      'instagram signal telegram linkedin', 'personal login -, work - -, work - -'),
    ('an object over an array', '["whatsapp"]', '{"channels":false}', '{"channels":false}', 'linkedin', 'personal - -, work - -, work - -')) v(label, before, sent, after, ways, addresses) loop
    begin
      update public.profile_private set card_shows = replace(replace(r.before, 'ONE', w1::text), 'TWO', w2::text)::jsonb where id = ann;
      got := pg_temp.cs_save(cl_ann, ann, replace(replace(r.sent, 'ONE', w1::text), 'TWO', w2::text));
      select card_shows into js from public.profile_private where id = ann;
      if got = '1' and js = replace(replace(r.after, 'ONE', w1::text), 'TWO', w2::text)::jsonb then ok := ok + 1;
      else problems := problems || ('4 ' || r.label || ': saving gave ' || coalesce(got, 'null') || ', the row holds ' || replace(replace(js::text, w1::text, 'ONE'), w2::text, 'TWO')); end if;
      got := pg_temp.cs_look('ways', cl_bob, hn, tok, codes, faces);
      if got = r.ways then ok := ok + 1; else problems := problems || ('4 ' || r.label || ': the cards show ' || coalesce(got, 'nothing')); end if;
      got := pg_temp.cs_look('addresses', cl_bob, hn, tok, codes, faces);
      if got = r.addresses then ok := ok + 1; else problems := problems || ('4 ' || r.label || ': the addresses are ' || coalesce(got, 'nothing')); end if;
    exception when others then problems := problems || ('4 ' || r.label || ': ' || sqlerrm); end;
  end loop;
  -- the profile form's save (its five columns) and a plain update keep the other keys too
  begin
    update public.profile_private set card_shows = '{"channels":true,"signal":false,"work_emails":{}}' where id = ann;
    got := pg_temp.cs_write(cl_ann, format('insert into public.profile_private (id, channels, card_shows, birth_day, birth_month) values (%L, %L, %L, 3, 4)
      on conflict (id) do update set id = excluded.id, channels = excluded.channels, card_shows = excluded.card_shows, birth_day = excluded.birth_day, birth_month = excluded.birth_month',
      ann, '{"signal":"zzcs-signal","whatsapp":"zzcs-whatsapp"}', '{"email":false,"work_email":true,"channels":true}'));
    select to_jsonb(x) into js from public.profile_private x where x.id = ann;
    if got = '1' and js -> 'card_shows' = '{"email":false,"work_email":true,"channels":true,"signal":false,"work_emails":{}}'::jsonb and js -> 'birth_day' = '3'::jsonb
       and js -> 'channels' = '{"signal":"zzcs-signal","whatsapp":"zzcs-whatsapp"}'::jsonb then ok := ok + 1;
    else problems := problems || ('4 the profile form: saving gave ' || coalesce(got, 'null') || ', card_shows is ' || (js ->> 'card_shows')); end if;
    got := pg_temp.cs_write(cl_ann, format('update public.profile_private set card_shows = %L where id = %L', '{"signal":true}', ann));
    select card_shows into js from public.profile_private where id = ann;
    if got = '1' and js = '{"email":false,"work_email":true,"channels":true,"signal":true,"work_emails":{}}'::jsonb then ok := ok + 1;
    else problems := problems || ('4 a plain update: ' || coalesce(got, 'null') || ', the row holds ' || js::text); end if;
  exception when others then problems := problems || ('4 the other two saves: ' || sqlerrm); end;
  -- another column saved leaves card_shows as it was, an object or not
  for r in select * from (values ('{"channels":false,"whatsapp":true}'), ('["whatsapp"]')) v(shows) loop
    begin
      update public.profile_private set card_shows = r.shows::jsonb, board_digest = true, emails_snoozed_until = null where id = ann;
      got := concat_ws(' ', pg_temp.cs_write(cl_ann, format('update public.profile_private set board_digest = false where id = %L', ann)),
        pg_temp.cs_read(cl_ann, 'select ''snoozed'' from (select public.set_email_snooze(now() + interval ''2 days'')) x'));
      select to_jsonb(x) into js from public.profile_private x where x.id = ann;
      if got = '1 snoozed' and js -> 'card_shows' = r.shows::jsonb and js -> 'board_digest' = 'false'::jsonb and js ->> 'emails_snoozed_until' is not null then ok := ok + 1;
      else problems := problems || ('4 other columns: ' || coalesce(got, 'null') || ', card_shows is ' || (js ->> 'card_shows')); end if;
    exception when others then problems := problems || ('4 other columns: ' || sqlerrm); end;
  end loop;
  -- the block's owner writes plainly: a key can be taken away
  begin
    update public.profile_private set card_shows = '{"channels":false,"whatsapp":true}' where id = ann;
    update public.profile_private set card_shows = '{}' where id = ann;
    select card_shows into js from public.profile_private where id = ann;
    if js = '{}'::jsonb then ok := ok + 1; else problems := problems || ('4 the owner wrote {} and the row holds ' || js::text); end if;
  exception when others then problems := problems || ('4 the owner''s write: ' || sqlerrm); end;

  -- 5. no private row at all, or ways that aren't an object: the card opens. A first save is stored as sent.
  begin
    delete from public.profile_private where id = cal;
    for r in select * from (values ('a stranger', null::text), ('a member', cl_bob)) v(who, cl) loop
      got := pg_temp.cs_read(r.cl, format('select concat_ws('' '', x ->> ''first_name'', coalesce(x ->> ''email'', ''-''), x ->> ''channels'') from public.open_card(%L, %L, null, null) x',
        (select handle from public.profiles where id = cal), (select code from public.cards where profile_id = cal and kind = 'personal')));
      if got = 'Cal - {}' then ok := ok + 1; else problems := problems || ('5 no private row, ' || r.who || ': ' || coalesce(got, 'nothing')); end if;
    end loop;
    got := pg_temp.cs_save(cl_cal, cal, '{"email":true,"whatsapp":false,"work_emails":{}}');
    select card_shows into js from public.profile_private where id = cal;
    if got = '1' and js = '{"email":true,"whatsapp":false,"work_emails":{}}'::jsonb then ok := ok + 1;
    else problems := problems || ('5 a first save gave ' || coalesce(got, 'null') || ', the row holds ' || coalesce(js::text, 'nothing')); end if;
  exception when others then problems := problems || ('5 no private row: ' || sqlerrm); end;
  for r in select * from (values ('["whatsapp"]'), ('3'), ('"whatsapp"'), ('null')) v(chans) loop
    begin
      update public.profile_private set channels = r.chans::jsonb, card_shows = '{"channels":true,"whatsapp":true}' where id = ann;
      got := pg_temp.cs_look('ways', cl_bob, hn, tok, codes, faces);
      if got = 'linkedin' then ok := ok + 1; else problems := problems || ('5 the ways are ' || r.chans || ': ' || coalesce(got, 'nothing')); end if;
    exception when others then problems := problems || ('5 the ways are ' || r.chans || ': ' || sqlerrm); end;
  end loop;

  -- 6. the two functions and the trigger: who can run them, and how they run
  begin
    if (select prosecdef and proconfig = array['search_path=""'] from pg_proc where oid = 'private.card_json(public.cards)'::regprocedure)
       and not has_function_privilege('anon', 'private.card_json(public.cards)', 'execute') and not has_function_privilege('authenticated', 'private.card_json(public.cards)', 'execute') then ok := ok + 1;
    else problems := problems || '6 card_json: how it runs, or who can run it'::text; end if;
    if (select not prosecdef and proconfig = array['search_path=""'] from pg_proc where oid = 'private.card_shows_keep_keys()'::regprocedure)
       and not has_function_privilege('anon', 'private.card_shows_keep_keys()', 'execute') and not has_function_privilege('authenticated', 'private.card_shows_keep_keys()', 'execute') then ok := ok + 1;
    else problems := problems || '6 card_shows_keep_keys: how it runs, or who can run it'::text; end if;
    select pg_get_triggerdef(t.oid) into got from pg_trigger t where t.tgrelid = 'public.profile_private'::regclass and t.tgname = 'profile_private_card_shows_keep' and t.tgenabled = 'O';
    if got = 'CREATE TRIGGER profile_private_card_shows_keep BEFORE UPDATE ON public.profile_private FOR EACH ROW EXECUTE FUNCTION private.card_shows_keep_keys()' then ok := ok + 1;
    else problems := problems || ('6 the trigger: ' || coalesce(got, 'not there')); end if;
  exception when others then problems := problems || ('6 the functions: ' || sqlerrm); end;

  -- 7. the migration again changes nothing: a row with every kind of key is as it was, and so are the cards
  begin
    update public.profile_private set channels = '{"instagram":"zzcs-instagram","whatsapp":"zzcs-whatsapp"}',
      card_shows = jsonb_build_object('email', true, 'work_email', false, 'channels', false, 'whatsapp', true, 'work_emails', jsonb_build_object(w1, true, w2, true)) where id = ann;
    select to_jsonb(x) into base from public.profile_private x where x.id = ann;
-- migration again
    select to_jsonb(x) into js from public.profile_private x where x.id = ann;
    got := pg_temp.cs_look('ways', cl_bob, hn, tok, codes, faces) || ' / ' || pg_temp.cs_look('addresses', cl_bob, hn, tok, codes, faces);
    if js = base and got = 'whatsapp linkedin / personal login -, work - one, work - two' then ok := ok + 1; else problems := problems || ('7 after the migration again: ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('7 the migration again: ' || sqlerrm); end;

  -- 8. a work email removed with its entry still true: its links open the personal card, with no work email; the other
  --    work card is as it was
  begin
    update public.profile_private set card_shows = jsonb_build_object('work_email', true, 'work_emails', jsonb_build_object(w1, true, w2, true)) where id = ann;
    delete from public.work_emails where id = w1;
    got := pg_temp.cs_look('addresses', cl_bob, hn, tok, codes, faces);
    if got = 'personal - -, personal - -, work - two' then ok := ok + 1; else problems := problems || ('8 a work email removed: ' || coalesce(got, 'nothing')); end if;
  exception when others then problems := problems || ('8 a work email removed: ' || sqlerrm); end;
