#!/usr/bin/env python3
# Rolled-back test for 20261206090222_wire_5a2_claim_link.sql (needs W5a). Run from the repo root:
#   python3 tools/rollback_tests/wire5a2_test.py > /tmp/t.sql, then run that SQL with execute_sql.
# It must end "TEST ok=N problems=none". Pass --no-migration to run only the checks (staging, after applying it).
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('wire_5a2_claim_link')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; a uuid; s1 uuid; s2 uuid; u1 uuid; u2 uuid; u3 uuid; x uuid;
begin
  MIGRATION
  select a2.user_id into tim from private.admins a2 join public.profiles p on p.id = a2.user_id limit 1;
  insert into public.businesses (name, handle, created_by) values ('W5b Test', 'w5bt' || substr(md5(random()::text), 1, 6), tim) returning id into a;
  insert into public.wire_senders (address, domain, display_name, status) values ('news@w5b.test', 'w5b.test', 'W5b Label', 'remembered') returning id into s1;
  insert into public.wire_senders (address, domain, status, business_id) values ('x@w5b-claimed.test', 'w5b-claimed.test', 'remembered', a) returning id into s2;
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s1, 'unclaimed', 'Open one', 'open', now()) returning id into u1;
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s1, 'unclaimed', 'Limited one', 'limited', now()) returning id into u2;
  insert into public.wire_promos (sender_id, business_id, state, title, audience, published_at) values (s2, a, 'published', 'Claimed one', 'open', now()) returning id into u3;

  if has_function_privilege('authenticated', 'public.wire_promo_sender(uuid)', 'execute') and not has_function_privilege('anon', 'public.wire_promo_sender(uuid)', 'execute')
  then ok := ok + 1; else bad := bad || 'grants'::text; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  x := public.wire_promo_sender(u1);
  if x = s1 then ok := ok + 1; else bad := bad || 'open unclaimed promo'::text; end if;
  x := public.wire_promo_sender(u2);
  if x is null then ok := ok + 1; else bad := bad || 'limited promo showed its sender'::text; end if;
  x := public.wire_promo_sender(u3);
  if x is null then ok := ok + 1; else bad := bad || 'claimed promo showed its sender'::text; end if;
  reset role;

  update public.wire_senders set status = 'blocked' where id = s1;
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  x := public.wire_promo_sender(u1);
  if x is null then ok := ok + 1; else bad := bad || 'blocked sender'::text; end if;
  reset role;

  -- a stranger: no claims, no answer
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  update public.wire_senders set status = 'remembered' where id = s1;
  if public.wire_promo_sender(u1) is null then ok := ok + 1; else bad := bad || 'signed out'::text; end if;
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
body = tests.replace('  MIGRATION\n', '' if '--no-migration' in sys.argv else '  execute $mig$ ' + mig + ' $mig$;\n')
print("do $wrap$" + body + "$wrap$;")
