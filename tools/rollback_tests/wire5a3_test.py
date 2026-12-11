#!/usr/bin/env python3
# Rolled-back test for 20261206093833_wire_5a3_claim_signed_out.sql (needs W5a). Run from the repo root:
#   python3 tools/rollback_tests/wire5a3_test.py > /tmp/t.sql, then run that SQL with execute_sql.
# It must end "TEST ok=N problems=none". Pass --no-migration to run only the checks (after applying it).
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('wire_5a3_claim_signed_out')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; a uuid; s1 uuid; s2 uuid; u1 uuid; tk text; j jsonb; failed boolean;
begin
  MIGRATION
  select a2.user_id into tim from private.admins a2 join public.profiles p on p.id = a2.user_id limit 1;
  insert into public.businesses (name, handle, created_by) values ('W5a3 Test', 'w5at' || substr(md5(random()::text), 1, 6), tim) returning id into a;
  tk := private.wire_token();
  insert into public.wire_senders (address, domain, display_name, status, claim_token_hash, claim_token_expires_at)
  values ('news@w5a3.test', 'w5a3.test', 'W5a3 Label', 'remembered', private.wire_hash(tk), now() + interval '30 days') returning id into s1;
  insert into public.wire_senders (address, domain, status, claim_token_hash, claim_token_expires_at)
  values ('old@w5a3-old.test', 'w5a3-old.test', 'remembered', private.wire_hash(tk || 'x'), now() - interval '1 day') returning id into s2;
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s1, 'unclaimed', 'Open one', 'open', now()) returning id into u1;
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s1, 'unclaimed', 'Limited one', 'limited', now());

  if has_function_privilege('anon', 'public.wire_claim_preview(uuid, text)', 'execute')
     and has_function_privilege('anon', 'public.wire_claim_not_us(uuid, text)', 'execute')
     and not has_function_privilege('anon', 'public.wire_claim_page(uuid, text)', 'execute')
     and not has_function_privilege('anon', 'public.wire_claim_start(uuid, uuid, text, boolean, text, text)', 'execute')
  then ok := ok + 1; else bad := bad || 'grants'::text; end if;

  -- a stranger with the right code sees the sender and the open promo only
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  j := public.wire_claim_preview(s1, tk);
  if j->>'name' = 'W5a3 Label' and j->>'address' = 'news@w5a3.test' and jsonb_array_length(j->'promos') = 1
     and j->'promos'->0->>'title' = 'Open one' and not (j->'promos'->0 ? 'into_it') then ok := ok + 1; else bad := bad || ('preview ' || coalesce(j::text, 'null')); end if;
  if public.wire_claim_preview(s1, repeat('0', 64)) is null then ok := ok + 1; else bad := bad || 'wrong code'::text; end if;
  if public.wire_claim_preview(s1, null) is null then ok := ok + 1; else bad := bad || 'no code'::text; end if;
  if public.wire_claim_preview(s2, tk || 'x') is null then ok := ok + 1; else bad := bad || 'expired code'::text; end if;
  if public.wire_claim_preview(s2, tk) is null then ok := ok + 1; else bad := bad || 'code for another sender'::text; end if;

  -- a stranger can't read the tables
  failed := false;
  begin perform 1 from public.wire_senders limit 1; exception when insufficient_privilege then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'anon read wire_senders'::text; end if;

  -- wrong code: "not us" refuses
  failed := false;
  begin perform public.wire_claim_not_us(s1, repeat('0', 64)); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'not us with wrong code'::text; end if;

  -- right code, signed out: takes the promos down and blocks the sender
  if public.wire_claim_not_us(s1, tk) then ok := ok + 1; else bad := bad || 'not us'::text; end if;
  reset role;
  if (select status from public.wire_senders where id = s1) = 'blocked' and (select state from public.wire_promos where id = u1) = 'taken_down'
     and (select claim_token_hash from public.wire_senders where id = s1) is null
  then ok := ok + 1; else bad := bad || 'not us did not stick'::text; end if;
  if exists (select 1 from public.wire_audit where action = 'sender_not_us' and target_id = s1 and actor is null) then ok := ok + 1; else bad := bad || 'audit'::text; end if;

  -- the code is used up: the page shows nothing now
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  if public.wire_claim_preview(s1, tk) is null then ok := ok + 1; else bad := bad || 'preview after not us'::text; end if;
  reset role;
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
body = tests.replace('MIGRATION', '' if '--no-migration' in sys.argv else 'execute $mig$ ' + mig + ' $mig$;')
print('do $wrap$\n' + body + '$wrap$;')
