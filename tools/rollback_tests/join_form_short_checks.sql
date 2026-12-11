-- Checks for 20261206204641_join_form_short.sql, run as a stranger (anon) the way the join form posts.
-- declare: h text; r record;
  select handle into h from public.profiles where handle is not null order by created_at limit 1;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  -- 1. The short form: no roles, no invited_by, no heard_about, no company.
  begin
    insert into public.signups (first_name, last_name, email, city, linkedin, topics, consent, consent_text, utm)
    values ('Test', 'Short', 'rb-short@example.com', 'Auckland', 'https://example.com/me', '{}', true, 'test', '{}');
    ok := ok + 1;
  exception when others then problems := problems || ('short sign-up refused: ' || sqlerrm); end;
  -- 2. From an invite link, with UTMs: invited_by and heard_about filled, and the source still worked out.
  begin
    insert into public.signups (first_name, last_name, email, city, topics, consent, consent_text,
      invited_by, heard_about, invite_code, utm, first_source)
    values ('Test', 'Invited', 'rb-invited@example.com', 'Tokyo', '{}', true, 'test',
      'Invited by @' || h, 'Invited by @' || h, h, '{"utm_source":"disco","utm_medium":"email","utm_campaign":"leaving"}', 'disco');
    ok := ok + 1;
  exception when others then problems := problems || ('invite sign-up refused: ' || sqlerrm); end;
  -- 3. The length checks still hold when the columns are filled.
  begin
    insert into public.signups (first_name, last_name, email, city, roles, topics, consent, consent_text, utm)
    values ('Test', 'Empty', 'rb-empty@example.com', 'Auckland', '', '{}', true, 'test', '{}');
    problems := problems || 'empty roles allowed'::text;
  exception when check_violation then ok := ok + 1; end;
  begin
    insert into public.signups (first_name, last_name, email, city, invited_by, topics, consent, consent_text, utm)
    values ('Test', 'Long', 'rb-long@example.com', 'Auckland', repeat('x', 201), '{}', true, 'test', '{}');
    problems := problems || '201-character invited_by allowed'::text;
  exception when check_violation then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', null, true);
  -- 4. What was stored, and what the admin list and source trigger make of it.
  select roles, invited_by, heard_about, came_via into r from public.signups where email = 'rb-short@example.com';
  if r.roles is null and r.invited_by is null and r.heard_about is null and r.came_via = 'website' then ok := ok + 1;
  else problems := problems || ('short row: ' || r::text); end if;
  select came_via, brought_by is not null as b, utm->>'utm_campaign' as c into r from public.signups where email = 'rb-invited@example.com';
  if r.came_via = 'invite_link' and r.b and r.c = 'leaving' then ok := ok + 1;
  else problems := problems || ('invite row: ' || r::text); end if;
  -- the not-null flags really are gone
  if (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'signups'
      and column_name in ('roles', 'invited_by') and is_nullable = 'YES') = 2 then ok := ok + 1;
  else problems := problems || 'columns still not null'::text; end if;
