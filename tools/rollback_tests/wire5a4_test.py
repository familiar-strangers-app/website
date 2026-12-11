#!/usr/bin/env python3
# Rolled-back test for 20261206202809_wire_5a4_signup_source.sql (needs W5a and wire_5a3). Run from the repo root:
#   python3 tools/rollback_tests/wire5a4_test.py > /tmp/t.sql, then run that SQL with execute_sql.
# It must end "TEST ok=N problems=none". Pass --no-migration to run only the checks (after applying it).
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('wire_5a4_signup_source')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; a uuid; s1 uuid; s2 uuid; u1 uuid; u2 uuid; tk text; j jsonb; r record; ev uuid; uid uuid; pr record; th text;
begin
  MIGRATION
  select a2.user_id into tim from private.admins a2 join public.profiles p on p.id = a2.user_id limit 1;
  tk := private.wire_token();
  insert into public.wire_senders (address, domain, display_name, status, claim_token_hash, claim_token_expires_at)
  values ('news@w5a4.test', 'w5a4.test', 'W5a4 Label', 'remembered', private.wire_hash(tk), now() + interval '30 days') returning id into s1;
  insert into public.wire_senders (address, domain, status) values ('x@w5a4-other.test', 'w5a4-other.test', 'remembered') returning id into s2;
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s1, 'unclaimed', 'Open one', 'open', now()) returning id into u1;
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s2, 'unclaimed', 'Someone else''s', 'open', now()) returning id into u2;
  select id into ev from public.events order by created_at desc limit 1;

  if has_column_privilege('anon', 'public.signups', 'src_wire_sender', 'INSERT') and has_column_privilege('anon', 'public.signups', 'src_wire_promo', 'INSERT')
     and not has_column_privilege('anon', 'public.signups', 'wire_sender_id', 'SELECT')
     and not has_column_privilege('authenticated', 'public.profiles', 'joined_wire_sender', 'SELECT')
     and not has_column_privilege('anon', 'public.profiles', 'joined_wire_sender', 'SELECT')
  then ok := ok + 1; else bad := bad || 'grants'::text; end if;

  -- the preview now gives the promo's id
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.wire_claim_preview(s1, tk);
  if (j->'promos'->0->>'id')::uuid = u1 then ok := ok + 1; else bad := bad || ('preview ' || coalesce(j::text, 'null')); end if;

  -- a stranger signs up from the claim page
  insert into public.signups (first_name, last_name, email, city, roles, consent, consent_text, invited_by, src_wire_sender, src_wire_promo)
  values ('W', 'Test', 'w5a4-one@example.test', 'Auckland', 'label', true, 'ok', 'News wire', s1, u1);
  reset role;
  select * into r from public.signups where email = 'w5a4-one@example.test';
  if r.came_via = 'news_wire' and r.wire_sender_id = s1 and r.wire_promo_id = u1 and r.brought_by is null then ok := ok + 1;
  else bad := bad || ('news wire signup ' || coalesce(r.came_via, 'null')); end if;

  -- a promo from another sender isn't kept; a made-up sender is ignored
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, city, roles, consent, consent_text, invited_by, src_wire_sender, src_wire_promo)
  values ('W', 'Test', 'w5a4-two@example.test', 'Auckland', 'label', true, 'ok', 'News wire', s1, u2);
  insert into public.signups (first_name, last_name, email, city, roles, consent, consent_text, invited_by, src_wire_sender)
  values ('W', 'Test', 'w5a4-three@example.test', 'Auckland', 'label', true, 'ok', 'x', gen_random_uuid());
  reset role;
  select * into r from public.signups where email = 'w5a4-two@example.test';
  if r.came_via = 'news_wire' and r.wire_sender_id = s1 and r.wire_promo_id is null then ok := ok + 1; else bad := bad || 'promo from another sender'::text; end if;
  select * into r from public.signups where email = 'w5a4-three@example.test';
  if r.came_via = 'website' and r.wire_sender_id is null then ok := ok + 1; else bad := bad || 'made-up sender'::text; end if;

  -- an event link is closer, so it wins the "how", and the wire is still kept
  if ev is not null then
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    set local role anon;
    insert into public.signups (first_name, last_name, email, city, roles, consent, consent_text, invited_by, src_event, src_wire_sender)
    values ('W', 'Test', 'w5a4-four@example.test', 'Auckland', 'label', true, 'ok', 'x', ev, s1);
    reset role;
    select * into r from public.signups where email = 'w5a4-four@example.test';
    if r.came_via = 'event' and r.event_id = ev and r.wire_sender_id = s1 then ok := ok + 1; else bad := bad || 'event and wire'::text; end if;
  else ok := ok + 1; end if;

  -- invite links still work as before
  select handle into th from public.profiles where id = tim;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  insert into public.signups (first_name, last_name, email, city, roles, consent, consent_text, invited_by, invite_code)
  values ('W', 'Test', 'w5a4-five@example.test', 'Auckland', 'label', true, 'ok', 'x', th);
  reset role;
  select * into r from public.signups where email = 'w5a4-five@example.test';
  if r.came_via = 'invite_link' and r.brought_by = tim and r.wire_sender_id is null then ok := ok + 1; else bad := bad || 'invite link'::text; end if;

  -- the profile keeps a copy
  uid := gen_random_uuid();
  insert into auth.users (id, email, aud, role, instance_id) values (uid, 'w5a4-one@example.test', 'authenticated', 'authenticated', '00000000-0000-0000-0000-000000000000');
  insert into public.profiles (id, handle, first_name, last_name) values (uid, 'w5a4' || substr(md5(random()::text), 1, 6), 'W', 'Test')
    on conflict (id) do nothing;
  select joined_via, joined_wire_sender, joined_wire_promo into pr from public.profiles where id = uid;
  if pr.joined_via = 'news_wire' and pr.joined_wire_sender = s1 and pr.joined_wire_promo = u1 then ok := ok + 1;
  else bad := bad || ('profile copy ' || coalesce(pr.joined_via, 'null')); end if;
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
body = tests.replace('MIGRATION', '' if '--no-migration' in sys.argv else 'execute $mig$ ' + mig + ' $mig$;')
print('do $wrap$\n' + body + '$wrap$;')
