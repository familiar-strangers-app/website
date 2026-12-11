#!/usr/bin/env python3
# Rolled-back test for 20261206082536_wire_5a_senders.sql (needs W1–W4). Run from the repo root:
#   python3 tools/rollback_tests/wire5a_test.py > /tmp/t.sql, then run that SQL with execute_sql.
# It applies the migration inside a DO block, runs the checks and ends with an exception, so nothing is kept.
# It must end "TEST ok=N problems=none". Pass --no-migration to run only the checks (staging, after applying it).
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('wire_5a_senders')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; v uuid; a uuid; b uuid; s1 uuid; s2 uuid; s3 uuid; s4 uuid; s5 uuid;
  u1 uuid; u5 uuid; cl uuid; tk text; tk5 text; r jsonb; n int; x text;
begin
  MIGRATION
  select a2.user_id into tim from private.admins a2 join public.business_members m on m.profile_id = a2.user_id and m.role = 'admin' limit 1;
  select p.id into v from public.profiles p where p.id <> tim and not exists (select 1 from private.admins where user_id = p.id)
    and not exists (select 1 from public.business_members where profile_id = p.id) limit 1;
  if v is null then   -- production has no other member yet: a throwaway one, gone with the rollback
    v := gen_random_uuid();
    insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values ('00000000-0000-0000-0000-000000000000', v, 'authenticated', 'authenticated', 'w5-test-' || v || '@example.test', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());
    insert into public.profiles (id, handle, first_name, last_name) values (v, 'w5t' || substr(md5(v::text), 1, 8), 'W5', 'Test') on conflict (id) do nothing;
  end if;
  delete from public.wire_prefs where profile_id = v; delete from public.hear_from where profile_id = v;
  -- business A (tim admin, website w5.test); senders with no business yet
  insert into public.businesses (name, handle, created_by, links) values ('W5 Test A', 'w5testa' || substr(md5(random()::text), 1, 6), tim,
    '[{"url": "https://www.w5.test/about", "label": "Website"}]') returning id into a;
  insert into public.business_members (business_id, profile_id, role) values (a, tim, 'admin') on conflict do nothing;
  insert into public.businesses (name, handle, created_by) values ('W5 Test B', 'w5testb' || substr(md5(random()::text), 1, 6), tim) returning id into b;
  insert into public.business_members (business_id, profile_id, role) values (b, tim, 'admin') on conflict do nothing;
  insert into public.wire_senders (address, domain, display_name, status, approval_email_due_at) values ('news@w5.test', 'w5.test', 'W5 Label', 'remembered', now() - interval '1 minute') returning id into s1;
  insert into public.wire_senders (address, domain, status) values ('promo-w5@gmail.com', 'gmail.com', 'remembered') returning id into s2;
  insert into public.wire_senders (address, domain, status) values ('hello@other-w5.test', 'other-w5.test', 'remembered') returning id into s3;
  insert into public.wire_senders (address, domain, status) values ('x@w5.test', 'w5.test', 'remembered') returning id into s4;
  insert into public.wire_senders (address, domain, status, approval_email_due_at) values ('spoof@w5-fake.test', 'w5-fake.test', 'remembered', now() - interval '1 minute') returning id into s5;
  insert into public.wire_promos (sender_id, state, title, audience, published_at, blocks)
  values (s1, 'unclaimed', 'W5 Salt Lines', 'open', now() - interval '2 days',
    '[{"type": "text", "runs": []}, {"type": "track", "label": "Salt Lines", "stream": "https://x.test/1"}, {"type": "track", "label": "Instrumental", "stream": "https://x.test/2"}]') returning id into u1;
  insert into public.wire_promos (sender_id, state, title, audience, published_at) values (s5, 'unclaimed', 'W5 Spoof', 'open', now() - interval '1 day') returning id into u5;
  insert into public.wire_notes (promo_id, profile_id, body, track) values (u1, tim, 'Before the claim', 2);

  -- grants and locks
  if (select relrowsecurity from pg_class where oid = 'public.wire_claims'::regclass)
     and not exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and table_name = 'wire_claims' and grantee in ('anon', 'authenticated'))
     and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name in ('wire_claims', 'business_inbox') and grantee in ('anon', 'authenticated'))
  then ok := ok + 1; else bad := bad || 'claims table locked'::text; end if;
  if has_function_privilege('anon', 'public.wire_claim_confirm(text)', 'execute') and not has_function_privilege('anon', 'public.wire_claim_page(uuid, text)', 'execute')
     and not has_function_privilege('authenticated', 'public.wire_claim_emails_due(integer)', 'execute') and not has_function_privilege('authenticated', 'public.wire_approval_emails_due(integer)', 'execute')
     and has_function_privilege('authenticated', 'public.wire_sender_stats(uuid, timestamptz, timestamptz, text, text, integer, integer, jsonb)', 'execute')
     and not has_function_privilege('authenticated', 'private.wire_claim_apply(uuid, uuid)', 'execute') and not has_function_privilege('anon', 'public.business_inbox(uuid, text, text)', 'execute')
     and (select count(*) from pg_proc where proname = 'business_inbox' and pronamespace = 'public'::regnamespace) = 1
  then ok := ok + 1; else bad := bad || 'function grants'::text; end if;
  if not exists (select 1 from public.business_inbox where note_id is not null and promo_id = u1) then ok := ok + 1; else bad := bad || 'note on an unclaimed promo went to an inbox'::text; end if;

  -- the approval email makes a claim link (service role)
  select max(e.token) filter (where e.sender_id = s1), max(e.token) filter (where e.sender_id = s5) into tk, tk5 from public.wire_approval_emails_due(100) e;
  if tk is not null and length(tk) = 64 and (select claim_token_hash from public.wire_senders where id = s1) = encode(sha256(convert_to(tk, 'UTF8')), 'hex') then ok := ok + 1; else bad := bad || 'approval token'::text; end if;
  perform public.wire_approval_email_sent(s1, 're_test');
  if (select approval_email_at is not null and approval_email_due_at is null from public.wire_senders where id = s1) then ok := ok + 1; else bad := bad || 'approval sent'::text; end if;

  -- v (not on business A) claims with the link from the email: needs A's admins
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.wire_claim_page(s1, tk);
  if (r->>'token_ok')::boolean and r->>'address' = 'news@w5.test' and jsonb_array_length(r->'promos') = 1 and (r->'promos'->0->>'notes')::int = 1 then ok := ok + 1; else bad := bad || ('claim page ' || left(r::text, 200)); end if;
  r := public.wire_claim_page(s1, null);
  if not (r->>'token_ok')::boolean and r->'address' = 'null'::jsonb then ok := ok + 1; else bad := bad || 'claim page without the link shows the address'::text; end if;
  begin perform public.wire_claim_start(s1, a, 'token', false, null, tk); bad := bad || 'claimed without the tick box'::text; exception when others then ok := ok + 1; end;
  begin perform public.wire_claim_start(s1, a, 'token', true, null, 'wrong'); bad := bad || 'claimed with a bad link'::text; exception when others then ok := ok + 1; end;
  r := public.wire_claim_start(s1, a, 'token', true, 'I run their promo', tk);
  cl := (r->>'id')::uuid;
  if r->>'status' = 'waiting' then ok := ok + 1; else bad := bad || ('token claim ' || r::text); end if;
  begin perform public.wire_claim_start(s1, a, 'token', true, null, tk); bad := bad || 'link worked twice'::text; exception when others then ok := ok + 1; end;
  begin perform public.business_inbox(a, 'new', 'all'); bad := bad || 'non-admin read the inbox'::text; exception when others then ok := ok + 1; end;
  begin perform public.wire_claim_answer(cl, true); bad := bad || 'claimant vouched for themself'::text; exception when others then ok := ok + 1; end;
  reset role;
  if exists (select 1 from public.business_inbox where business_id = a and kind = 'wire_claim' and claim_id = cl)
     and exists (select 1 from public.notifications where profile_id = tim and kind = 'business_claim' and business_id = a and actor = v)
  then ok := ok + 1; else bad := bad || 'claim in the inbox and Updates'::text; end if;

  -- tim, an admin of A, says yes: the domain matches A's website, so it goes through
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  r := public.business_inbox(a, 'new', 'wire_claim');
  if jsonb_array_length(r->'items') = 1 and r->'items'->0->'claim'->>'address' = 'news@w5.test' and (r->'items'->0->'claim'->>'inbox_proven')::boolean then ok := ok + 1; else bad := bad || ('inbox claim ' || left(r::text, 300)); end if;
  x := public.wire_claim_answer(cl, true);
  if x = 'approved' then ok := ok + 1; else bad := bad || ('answer ' || x); end if;
  reset role;
  if (select business_id = a and status = 'remembered' and claim_token_hash is null from public.wire_senders where id = s1)
     and (select business_id = a and state = 'published' and claim_id = cl and claimed_at is not null from public.wire_promos where id = u1)
     and exists (select 1 from public.wire_audit where action = 'claim_approved' and target_id = s1)
  then ok := ok + 1; else bad := bad || 'claim applied'::text; end if;
  if exists (select 1 from public.business_inbox i join public.wire_notes w on w.id = i.note_id where i.business_id = a and i.kind = 'wire_note' and w.body = 'Before the claim')
  then ok := ok + 1; else bad := bad || 'earlier notes came with the claim'::text; end if;

  -- a Say more note now goes straight to A's inbox
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.wire_promo(u1, 'feed', null);
  perform public.wire_say_more(u1, 1, 'Is it one-stop?', true);
  perform public.wire_event(u1, 'played', '1', 'feed');
  perform public.wire_event(u1, 'clicked', 'https://x.test/kit', 'feed');
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  r := public.business_inbox(a, 'new', 'wire_note');
  if jsonb_array_length(r->'items') = 2 and (r->'kinds'->>'wire_note')::int = 2
     and exists (select 1 from jsonb_array_elements(r->'items') e where e->'note'->>'body' = 'Is it one-stop?' and (e->'note'->>'also_into_it')::boolean and e->'note'->>'track_label' = 'Salt Lines')
     and exists (select 1 from jsonb_array_elements(r->'items') e where e->'note'->>'track_label' = 'Instrumental')
     and r::text not like '%@example.test%'
  then ok := ok + 1; else bad := bad || ('inbox notes ' || left(r::text, 400)); end if;
  r := public.business_inbox(a, 'all', 'all');
  if jsonb_array_length(r->'items') = 3 then ok := ok + 1; else bad := bad || ('inbox all ' || jsonb_array_length(r->'items')); end if;

  -- stats
  r := public.wire_sender_stats(a, null, null, 'reached', 'asc', 20, 0, '{}');
  if (r->>'total')::int = 1 and (r->'totals'->>'reached')::int = 1 and (r->'totals'->>'opened')::int = 1 and (r->'totals'->>'played')::int = 1
     and (r->'totals'->>'into_it')::int = 1 and (r->'totals'->>'notes')::int = 2 and (r->'rows'->0->>'before_claim')::boolean and (r->'totals'->>'clicked')::int = 1
  then ok := ok + 1; else bad := bad || ('sender stats ' || left(r::text, 400)); end if;
  r := public.wire_sender_stats(a, now(), null, 'nonsense', 'sideways', 500, -3, '{}');
  if (r->>'total')::int = 0 then ok := ok + 1; else bad := bad || 'stats date range'::text; end if;
  r := public.wire_promo_stats(u1);
  if jsonb_array_length(r->'routes') = 1 and (r->'routes'->0->>'reached')::int = 1 and (r->'routes'->0->>'into_it')::int = 1
     and jsonb_array_length(r->'tracks') = 2 and (r->'tracks'->0->>'played')::int = 1 and (r->'tracks'->1->>'notes')::int = 1 and r->'tracks'->1->>'label' = 'Instrumental'
     and r->'links'->0->>'url' = 'https://x.test/kit'
  then ok := ok + 1; else bad := bad || ('promo stats ' || left(r::text, 400)); end if;
  r := public.wire_promo_people(u1, 'into_it', 50, 0);
  if (r->>'total')::int = 1 and (r->'items'->0->>'has_note')::boolean and r::text not like '%@%' then ok := ok + 1; else bad := bad || ('people ' || left(r::text, 200)); end if;
  r := public.wire_promo_people(u1, 'notes', 50, 0);
  if (r->>'total')::int = 2 and r->'items'->0->'item' is not null then ok := ok + 1; else bad := bad || ('note people ' || left(r::text, 200)); end if;
  if jsonb_array_length(public.wire_stats_export(a, 'summary')) = 1 and jsonb_array_length(public.wire_stats_export(a, 'audience')) = 1
     and jsonb_array_length(public.wire_stats_export(a, 'reactions')) = 3 and jsonb_array_length(public.wire_stats_export(a, 'reactions', now(), null, null)) = 0
     and public.wire_stats_export(a, 'reactions')::text not like '%not_for_me%'
  then ok := ok + 1; else bad := bad || 'exports'::text; end if;
  begin perform public.wire_stats_export(a, 'mutes'); bad := bad || 'bad export kind'::text; exception when others then ok := ok + 1; end;

  -- tim claims a sender whose domain isn't A's: the emailed link proves the inbox, then it waits for Familiar Strangers
  r := public.wire_claim_start(s3, a, 'email', true, null, null);
  cl := (r->>'id')::uuid;
  if r->>'status' = 'waiting' then ok := ok + 1; else bad := bad || ('email claim ' || r::text); end if;
  reset role;
  select e.token into tk from public.wire_claim_emails_due(100) e where e.claim_id = cl;
  perform public.wire_claim_email_sent(cl, 're_test2');
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  r := public.wire_claim_confirm(tk);
  if (r->>'ok')::boolean and r->>'status' = 'needs_admin' then ok := ok + 1; else bad := bad || ('confirm ' || coalesce(r::text, 'null')); end if;
  r := public.wire_claim_confirm(tk);
  if not (r->>'ok')::boolean then ok := ok + 1; else bad := bad || 'confirm link worked twice'::text; end if;
  begin perform public.wire_claim_page(s3, null); bad := bad || 'stranger opened a claim page'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  r := public.admin_wire_claims('needs_admin', null);
  if exists (select 1 from jsonb_array_elements(r->'items') e where (e->>'id')::uuid = cl and not (e->>'domain_matches')::boolean and e->>'inbox_proven_by' = 'email') then ok := ok + 1; else bad := bad || 'admin queue'::text; end if;
  x := public.admin_wire_claim_decide(cl, false, 'not theirs');
  reset role;
  if x = 'turned_down' and (select business_id is null from public.wire_senders where id = s3) then ok := ok + 1; else bad := bad || ('turn down ' || x); end if;
  set local role authenticated;
  -- a free mail address always needs Familiar Strangers, even for the business's own admin
  r := public.wire_claim_start(s2, a, 'admin', true, 'our old gmail', null);
  if r->>'status' = 'needs_admin' then ok := ok + 1; else bad := bad || ('gmail claim ' || r::text); end if;
  x := public.admin_wire_claim_decide((r->>'id')::uuid, true, null);
  reset role;
  if x = 'approved' and (select business_id = a from public.wire_senders where id = s2) then ok := ok + 1; else bad := bad || ('gmail approve ' || x); end if;

  -- vouching alone (no inbox proof) always goes to Familiar Strangers
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform public.wire_claim_start(s4, b, 'admin', true, null, null); ok := ok + 1; exception when others then bad := bad || ('ask FS ' || sqlerrm); end;
  r := public.wire_claim_start(s4, a, 'business', true, null, null);
  cl := (r->>'id')::uuid;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  x := public.wire_claim_answer(cl, true);
  if x = 'needs_admin' then ok := ok + 1; else bad := bad || ('vouch only ' || x); end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.wire_claim_withdraw(cl);
  begin perform public.wire_sender_stats(a); bad := bad || 'a non-member read the stats'::text; exception when others then ok := ok + 1; end;
  begin perform public.wire_promo_people(u1, 'into_it', 50, 0); bad := bad || 'a non-member read the people'::text; exception when others then ok := ok + 1; end;
  reset role;
  if (select status from public.wire_claims where id = cl) = 'withdrawn' then ok := ok + 1; else bad := bad || 'withdraw'::text; end if;

  -- the real sender says "This isn't us"
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  perform public.wire_claim_not_us(s5, tk5);
  reset role;
  if (select state from public.wire_promos where id = u5) = 'taken_down' and (select status from public.wire_senders where id = s5) = 'blocked' then ok := ok + 1; else bad := bad || 'not us'::text; end if;
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
body = tests.replace('  MIGRATION\n', '' if '--no-migration' in sys.argv else '  execute $mig$ ' + mig + ' $mig$;\n')
print("do $wrap$" + body + "$wrap$;")
