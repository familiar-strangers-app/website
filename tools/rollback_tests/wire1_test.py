#!/usr/bin/env python3
# Builds the rolled-back test for 20261206012238_wire_1_inbound.sql: applies the migration inside a DO block, runs the checks,
# then raises an exception so everything is undone. Prints the SQL to run with execute_sql.
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('wire_1_inbound')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')

tests = r"""
declare ok int := 0; bad text[] := '{}'; v uuid; v2 uuid; tim uuid; tim_email text; r jsonb; n int; s text; img uuid;
procedure_ok boolean;
begin
  -- helper
  select a2.user_id into tim from private.admins a2 join public.profiles p on p.id = a2.user_id limit 1;   -- an admin with a profile (staging also lists a placeholder)
  select email into tim_email from auth.users where id = tim;

  -- tables locked down
  select count(*) into n from information_schema.role_table_grants where table_schema = 'public' and table_name in ('wire_senders','wire_inbound','wire_images') and grantee in ('anon','authenticated');
  if n = 0 then ok := ok + 1; else bad := bad || ('table grants: ' || n); end if;
  select count(*) into n from pg_class where relname in ('wire_senders','wire_inbound','wire_images') and relnamespace = 'public'::regnamespace and relrowsecurity;
  if n = 3 then ok := ok + 1; else bad := bad || 'rls'::text; end if;
  -- pipeline functions: service role only
  if not has_function_privilege('anon', 'public.wire_inbound_parsed(uuid, jsonb)', 'execute') and not has_function_privilege('authenticated', 'public.wire_inbound_parsed(uuid, jsonb)', 'execute')
     and not has_function_privilege('authenticated', 'public.wire_inbound_record(text, text[], text, text, text)', 'execute')
     and not has_function_privilege('authenticated', 'public.wire_images_due(integer)', 'execute')
     and not has_function_privilege('anon', 'public.wire_raw_due(integer)', 'execute')
     and has_function_privilege('service_role', 'public.wire_inbound_parsed(uuid, jsonb)', 'execute') then ok := ok + 1; else bad := bad || 'pipeline grants'::text; end if;
  if not has_function_privilege('anon', 'public.admin_wire_pen(text, timestamptz)', 'execute') and has_function_privilege('authenticated', 'public.admin_wire_pen(text, timestamptz)', 'execute')
     and not has_function_privilege('authenticated', 'private.wire_pills(jsonb)', 'execute') then ok := ok + 1; else bad := bad || 'admin grants'::text; end if;
  -- no TRUNCATE/REFERENCES/TRIGGER/MAINTAIN for anon or authenticated
  select count(*) into n from information_schema.table_privileges where table_schema = 'public' and table_name like 'wire_%' and grantee in ('anon','authenticated');
  if n = 0 then ok := ok + 1; else bad := bad || 'privileges'::text; end if;
  -- buckets
  if (select public from storage.buckets where id = 'wire-raw') = false and (select public from storage.buckets where id = 'wire') = true then ok := ok + 1; else bad := bad || 'buckets'::text; end if;
  if exists (select 1 from cron.job where jobname = 'wire-process') then ok := ok + 1; else bad := bad || 'cron'::text; end if;

  -- 1. a promo straight from an unknown label, checks pass
  v := public.wire_inbound_record('re_test_1', array['send-it-to+northside-sync-7f3k@in.familiarstrangers.org'], 'News@Northside.test', 'Night Bus', '<m1@northside.test>');
  v2 := public.wire_inbound_record('re_test_1', array['x@in.familiarstrangers.org'], 'x@y.test', 'again', null);
  if v = v2 and (select count(*) from public.wire_inbound where resend_id = 're_test_1') = 1 then ok := ok + 1; else bad := bad || 'record twice'::text; end if;
  if (select plus_tag from public.wire_inbound where id = v) = 'northside-sync-7f3k' and (select from_address from public.wire_inbound where id = v) = 'news@northside.test' then ok := ok + 1; else bad := bad || 'plus tag'::text; end if;
  r := public.wire_inbound_due(5);
  if jsonb_array_length(r) >= 1 and (select status from public.wire_inbound where id = v) = 'working' then ok := ok + 1; else bad := bad || 'due'::text; end if;
  if jsonb_array_length(public.wire_inbound_due(5)) = 0 then ok := ok + 1; else bad := bad || 'due twice'::text; end if;
  r := public.wire_inbound_parsed(v, jsonb_build_object('from_address', 'news@northside.test', 'from_name', 'Northside Records', 'subject', 'Night Bus',
        'to', jsonb_build_array('send-it-to+northside-sync-7f3k@in.familiarstrangers.org'), 'raw_path', 'raw/2026/12/x.eml', 'raw_bytes', 1234,
        'checks', jsonb_build_object('result', 'pass', 'how', 'dmarc', 'spf', 'pass', 'dkim', 'pass', 'dmarc', 'pass', 'via_forward', false),
        'parsed', jsonb_build_object('title', 'Night Bus', 'summary', 'Out Friday', 'blocks', '[]'::jsonb, 'warnings', '["download_links"]'::jsonb),
        'text_hash', 'h1', 'images', jsonb_build_array('https://cdn.test/a.jpg', 'tmp:raw/tmp/x/1')));
  if r->>'status' = 'parsed' and (select pen from public.wire_inbound where id = v) = 'unknown' then ok := ok + 1; else bad := bad || ('parsed: ' || r::text); end if;
  if (select count(*) from public.wire_images where inbound_id = v) = 2 then ok := ok + 1; else bad := bad || 'images queued'::text; end if;
  if (select brought_in_via from public.wire_senders where address = 'news@northside.test') = 'sent' and (select sends from public.wire_senders where address = 'news@northside.test') = 1 then ok := ok + 1; else bad := bad || 'sender row'::text; end if;
  -- parsed twice does nothing
  if (public.wire_inbound_parsed(v, '{}'::jsonb))->>'skipped' = 'true' then ok := ok + 1; else bad := bad || 'parsed twice'::text; end if;

  -- 2. the same promo forwarded by Tim: credited to him, the original sender is the label
  v := public.wire_inbound_record('re_test_2', array['send-it-to@in.familiarstrangers.org'], tim_email, 'Fwd: Night Bus', '<m2@x>');
  perform public.wire_inbound_due(5);
  r := public.wire_inbound_parsed(v, jsonb_build_object('from_address', tim_email, 'from_name', 'Tim', 'subject', 'Fwd: Night Bus',
        'checks', jsonb_build_object('result', 'pass'), 'forward', jsonb_build_object('from_name', 'Ana', 'from_address', 'ana@newlabel.test', 'subject', 'Night Bus', 'note', ''),
        'parsed', '{}'::jsonb, 'text_hash', 'h1', 'images', '[]'::jsonb));
  if (select pen from public.wire_inbound where id = v) = 'forward' and (select forwarded_by from public.wire_inbound where id = v) = tim then ok := ok + 1; else bad := bad || ('forward: ' || r::text); end if;
  if (select brought_in_by from public.wire_senders where address = 'ana@newlabel.test') = tim and (select brought_in_via from public.wire_senders where address = 'ana@newlabel.test') = 'forward'
     and (select s2.address from public.wire_inbound w join public.wire_senders s2 on s2.id = w.sender_id where w.id = v) = 'ana@newlabel.test' then ok := ok + 1; else bad := bad || 'forward credit'::text; end if;

  -- 3. failed checks
  v := public.wire_inbound_record('re_test_3', array['send-it-to@in.familiarstrangers.org'], 'spoof@biglabel.test', 'Totally real', null);
  perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(v, jsonb_build_object('from_address', 'spoof@biglabel.test', 'checks', jsonb_build_object('result', 'fail', 'dmarc', 'fail'), 'parsed', '{}'::jsonb, 'images', '[]'::jsonb));
  if (select pen from public.wire_inbound where id = v) = 'failed_check' then ok := ok + 1; else bad := bad || 'failed check'::text; end if;

  -- 4. an out-of-office reply is ignored
  v := public.wire_inbound_record('re_test_4', array['send-it-to@in.familiarstrangers.org'], 'someone@x.test', 'Out of office', null);
  perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(v, jsonb_build_object('from_address', 'someone@x.test', 'ignored', 'auto-reply', 'checks', '{}'::jsonb));
  if (select status from public.wire_inbound where id = v) = 'ignored' then ok := ok + 1; else bad := bad || 'ignored'::text; end if;

  -- 5. a blocked sender is ignored
  update public.wire_senders set status = 'blocked' where address = 'spoof@biglabel.test';
  v := public.wire_inbound_record('re_test_5', array['send-it-to@in.familiarstrangers.org'], 'spoof@biglabel.test', 'Again', null);
  perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(v, jsonb_build_object('from_address', 'spoof@biglabel.test', 'checks', jsonb_build_object('result', 'pass'), 'parsed', '{}'::jsonb));
  if (select ignored_reason from public.wire_inbound where id = v) = 'blocked sender' then ok := ok + 1; else bad := bad || 'blocked'::text; end if;

  -- 6. retry, then failing for good
  v := public.wire_inbound_record('re_test_6', array['send-it-to@in.familiarstrangers.org'], 'a@b.test', 's', null);
  perform public.wire_inbound_due(5);
  perform public.wire_inbound_retry(v, 'resend 500');
  if (select status from public.wire_inbound where id = v) = 'queued' then ok := ok + 1; else bad := bad || 'retry'::text; end if;
  perform public.wire_inbound_due(5);
  perform public.wire_inbound_retry(v, 'too big', true);
  if (select status from public.wire_inbound where id = v) = 'failed' then ok := ok + 1; else bad := bad || 'final fail'::text; end if;

  -- 7. pictures
  r := public.wire_images_due(10);
  if jsonb_array_length(r) = 2 then ok := ok + 1; else bad := bad || ('images due ' || r::text); end if;
  select (r->0->>'id')::uuid into img;
  perform public.wire_image_done(img, 'copied', 'img/abc.webp', 600, 400, 40000, 'deadbeef', null);
  if (select status from public.wire_images where id = img) = 'copied' then ok := ok + 1; else bad := bad || 'image done'::text; end if;

  -- 8. raw emails past 90 days
  update public.wire_inbound set delete_raw_after = now() - interval '1 day' where resend_id = 're_test_1';
  r := public.wire_raw_due(50);
  if r @> jsonb_build_array(jsonb_build_object('path', 'raw/2026/12/x.eml')) then ok := ok + 1; else bad := bad || 'raw due'::text; end if;
  perform public.wire_raw_deleted(array[(select id from public.wire_inbound where resend_id = 're_test_1')]);
  if (select raw_path is null and raw_deleted_at is not null from public.wire_inbound where resend_id = 're_test_1') then ok := ok + 1; else bad := bad || 'raw deleted'::text; end if;

  -- 9. the holding pen, as Tim (admin)
  v2 := (select id from public.wire_inbound where resend_id = 're_test_1');
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  r := public.admin_wire_counts();
  if (r->>'unknown')::int >= 1 and (r->>'forward')::int >= 1 and (r->>'failed_check')::int >= 1 and (r->>'ignored')::int >= 2 then ok := ok + 1; else bad := bad || ('counts ' || r::text); end if;
  r := public.admin_wire_pen('unknown', null);
  if r->0->>'subject' = 'Night Bus' and (r->0->>'duplicates')::int = 1 and r->0->'checks'->>'dmarc' = 'pass' and (r->0->>'images')::int = 1 then ok := ok + 1; else bad := bad || ('pen ' || left(r::text, 300)); end if;
  r := public.admin_wire_pen('forward', null);
  if r->0->'forwarded_by'->>'id' = tim::text then ok := ok + 1; else bad := bad || 'pen forward'::text; end if;
  r := public.admin_wire_item(v2);
  if jsonb_array_length(r->'images') = 2 and r->'sender'->>'address' = 'news@northside.test' and jsonb_array_length(r->'duplicates') = 1 then ok := ok + 1; else bad := bad || ('item ' || left(r::text, 300)); end if;
  -- members (and Tim) can't read the tables directly
  begin perform count(*) from public.wire_inbound; bad := bad || 'table readable'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;

  -- 10. a member who isn't an admin, and a stranger
  perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform public.admin_wire_pen('unknown', null); bad := bad || 'non-admin read the pen'::text; exception when others then ok := ok + 1; end;
  begin perform public.admin_wire_raw_path(v2); bad := bad || 'non-admin raw'::text; exception when others then ok := ok + 1; end;
  begin perform public.wire_inbound_due(5); bad := bad || 'member ran the pipeline'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform public.admin_wire_counts(); bad := bad || 'anon counts'::text; exception when insufficient_privilege then ok := ok + 1; end;
  begin perform count(*) from public.wire_senders; bad := bad || 'anon table'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;

  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
if '--no-migration' in sys.argv: print("do $wrap$\n" + tests + "$wrap$;")  # checks only, against what is live
else: print("do $wrap$\n" + tests.replace("begin\n  -- helper", "begin\n  execute $mig$" + mig + "$mig$;\n  -- helper", 1) + "$wrap$;")
