#!/usr/bin/env python3
# Rolled-back test for 20261206021304_wire_2_promos.sql and wire_list_not_found, which replaces its functions that make
# and publish a wire (needs wire_1_inbound applied). Prints SQL for execute_sql. Without --no-migration it loads only
# wire_list_not_found: the December file names tables that lists_old_names_gone has since renamed, so it can't run
# again on a built database.
from migfile import migration  # finds the file with or without a date in front
mig = migration('wire_list_not_found')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; tim_email text; biz uuid; lst uuid; r jsonb; n int; e text;
  i1 uuid; i2 uuid; i3 uuid; i4 uuid; i5 uuid; i6 uuid; i7 uuid; p1 uuid; p2 uuid; code text;
  checks_pass jsonb := '{"result":"pass","dmarc":"pass"}'; parsed jsonb := '{"title":"Night Bus","summary":"Out Friday","blocks":[{"type":"text","runs":[{"text":"hi"}]}],"links":[],"look":{"colors":["#ff3366"]},"warnings":[]}';
begin
  execute $mig$ MIGRATION $mig$;
  select a2.user_id into tim from private.admins a2 join public.business_members m on m.profile_id = a2.user_id and m.role = 'admin' limit 1;   -- an admin who runs a business (staging also lists a placeholder)
  select email into tim_email from auth.users where id = tim;
  select business_id into biz from public.business_members where profile_id = tim and role = 'admin' limit 1;
  insert into public.lists (business_id, name, created_by) values (biz, 'Test supervisors', tim) returning id into lst;

  select count(*) into n from information_schema.role_table_grants where table_schema = 'public'
    and table_name in ('business_types','wire_business_settings','wire_audience_addresses','wire_promos','wire_promo_lists','wire_download_lists','wire_tag_values','wire_promo_tags','wire_disco_playlists','wire_settings','wire_audit')
    and grantee in ('anon','authenticated');
  if n = 0 then ok := ok + 1; else bad := bad || ('table grants ' || n); end if;
  select count(*) into n from pg_class where relnamespace = 'public'::regnamespace and relrowsecurity
    and relname in ('business_types','wire_business_settings','wire_audience_addresses','wire_promos','wire_promo_lists','wire_download_lists','wire_tag_values','wire_promo_tags','wire_disco_playlists','wire_settings','wire_audit');
  if n = 11 then ok := ok + 1; else bad := bad || ('rls ' || n); end if;
  if (select count(*) from public.wire_tag_values) >= 39 and exists (select 1 from public.wire_settings where id and not auto_publish) then ok := ok + 1; else bad := bad || 'seeds'::text; end if;
  if not has_function_privilege('anon', 'public.admin_wire_decide(uuid, text, uuid)', 'execute') and not has_function_privilege('authenticated', 'private.wire_make_promo(uuid, text, uuid)', 'execute')
     and not has_function_privilege('authenticated', 'public.wire_inbound_parsed(uuid, jsonb)', 'execute') then ok := ok + 1; else bad := bad || 'function grants'::text; end if;

  -- emails in: an unknown label (passes), Tim forwarding the same promo, and a spoof that fails
  i1 := public.wire_inbound_record('t2_1', array['send-it-to@in.familiarstrangers.org'], 'news@northside.test', 'Night Bus', '<a@n>'); perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(i1, jsonb_build_object('from_address', 'news@northside.test', 'from_name', 'Northside', 'checks', checks_pass, 'parsed', parsed, 'text_hash', 'h1', 'images', '[]'::jsonb));
  i2 := public.wire_inbound_record('t2_2', array['send-it-to@in.familiarstrangers.org'], tim_email, 'Fwd: Night Bus', '<b@n>'); perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(i2, jsonb_build_object('from_address', tim_email, 'checks', checks_pass, 'parsed', parsed, 'text_hash', 'h1',
    'forward', jsonb_build_object('from_address', 'news@northside.test', 'from_name', 'Northside', 'subject', 'Night Bus', 'note', '')));
  i3 := public.wire_inbound_record('t2_3', array['send-it-to@in.familiarstrangers.org'], 'spoof@big.test', 'Real', null); perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(i3, jsonb_build_object('from_address', 'spoof@big.test', 'checks', '{"result":"fail"}'::jsonb, 'parsed', parsed, 'text_hash', 'h3'));

  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  -- a forward waits for its sender
  begin perform public.admin_wire_decide(i2, 'approve_once', null); bad := bad || 'forward approved too early'::text; exception when others then if sqlerrm like '%waits%' then ok := ok + 1; else bad := bad || ('forward: ' || sqlerrm); end if; end;
  if (public.admin_wire_item(i2)->'can'->>'approve')::boolean = false then ok := ok + 1; else bad := bad || 'can approve forward'::text; end if;
  -- approve and remember the label, attached to Tim's business
  r := public.admin_wire_decide(i1, 'approve_remember', biz);
  p1 := (r->>'promo')::uuid;
  reset role;
  if r->>'state' = 'published' and (select status from public.wire_senders where address = 'news@northside.test') = 'remembered'
     and (select business_id from public.wire_senders where address = 'news@northside.test') = biz
     and (select approval_email_due_at is not null from public.wire_senders where address = 'news@northside.test')
     and (select pen_state from public.wire_inbound where id = i1) = 'approved' then ok := ok + 1; else bad := bad || ('approve remember ' || r::text); end if;
  if (select count(*) from public.wire_audit where target_id in (i1) and action = 'approve_remember') = 1 and exists (select 1 from public.wire_audit where action = 'attach_business') then ok := ok + 1; else bad := bad || 'audit'::text; end if;
  if (select title from public.wire_promos where id = p1) = 'Night Bus' and (select blocks->0->>'type' from public.wire_promos where id = p1) = 'text' and (select published_by from public.wire_promos where id = p1) = tim then ok := ok + 1; else bad := bad || 'promo copied'::text; end if;
  set local role authenticated;
  -- now the forward can go, and it's grouped with the first as a duplicate
  r := public.admin_wire_decide(i2, 'approve_once', null);
  p2 := (r->>'promo')::uuid;
  reset role;
  if (select dup_group_id from public.wire_promos where id = p2) = (select dup_group_id from public.wire_promos where id = p1) and (select came_in_as from public.wire_promos where id = p2) = 'forward'
     and (select forwarded_by from public.wire_promos where id = p2) = tim then ok := ok + 1; else bad := bad || 'forward promo'::text; end if;
  set local role authenticated;
  -- a failed check: never remembered, once is allowed (no business, so unclaimed)
  begin perform public.admin_wire_decide(i3, 'approve_remember', null); bad := bad || 'remembered a failed check'::text; exception when others then ok := ok + 1; end;
  r := public.admin_wire_decide(i3, 'approve_once', null);
  if r->>'state' = 'unclaimed' then ok := ok + 1; else bad := bad || ('failed once ' || r::text); end if;
  begin perform public.admin_wire_decide(i3, 'reject', null); bad := bad || 'decided twice'::text; exception when others then ok := ok + 1; end;
  -- Tim's business: types, downloads, an audience address
  perform public.business_types_set(biz, array['label', 'publisher']);
  perform public.business_wire_set_downloads(biz, true);
  r := public.business_audience_address_new(biz, lst, true);
  code := r->>'code';
  if r->>'address' like 'send-it-to+%@in.familiarstrangers.org' and code ~ '^[a-z0-9-]+-[a-z0-9]{4}$' then ok := ok + 1; else bad := bad || ('address ' || r::text); end if;
  r := public.business_wire_settings(biz);
  if r->'types' = '["label", "publisher"]'::jsonb and (r->>'downloads_to_network')::boolean and jsonb_array_length(r->'addresses') = 1 and r->'addresses'->0->>'list' = 'Test supervisors' then ok := ok + 1; else bad := bad || ('settings ' || r::text); end if;
  reset role;

  -- the remembered label sends again: straight to a draft, no pen
  i4 := public.wire_inbound_record('t2_4', array['send-it-to@in.familiarstrangers.org'], 'news@northside.test', 'Second', '<c@n>'); perform public.wire_inbound_due(5);
  r := public.wire_inbound_parsed(i4, jsonb_build_object('from_address', 'news@northside.test', 'checks', checks_pass, 'parsed', parsed, 'text_hash', 'h4'));
  if (select pen from public.wire_inbound where id = i4) is null and (select state from public.wire_promos where inbound_id = i4) = 'draft' then ok := ok + 1; else bad := bad || ('draft ' || r::text); end if;
  -- ... but not if it fails the checks
  i5 := public.wire_inbound_record('t2_5', array['send-it-to@in.familiarstrangers.org'], 'news@northside.test', 'Spoofed', null); perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(i5, jsonb_build_object('from_address', 'news@northside.test', 'checks', '{"result":"fail"}'::jsonb, 'parsed', parsed, 'text_hash', 'h5'));
  if (select pen from public.wire_inbound where id = i5) = 'failed_check' and not exists (select 1 from public.wire_promos where inbound_id = i5) then ok := ok + 1; else bad := bad || 'spoof of a remembered sender'::text; end if;
  -- sent to the audience address: limited to that list, downloads for that list
  i6 := public.wire_inbound_record('t2_6', array['send-it-to+' || code || '@in.familiarstrangers.org'], 'news@northside.test', 'For supervisors', null); perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(i6, jsonb_build_object('from_address', 'news@northside.test', 'checks', checks_pass, 'parsed', parsed, 'text_hash', 'h6'));
  select id into p1 from public.wire_promos where inbound_id = i6;
  if (select audience from public.wire_promos where id = p1) = 'limited' and exists (select 1 from public.wire_promo_lists where promo_id = p1 and list_id = lst)
     and exists (select 1 from public.wire_download_lists where promo_id = p1 and list_id = lst) then ok := ok + 1; else bad := bad || 'audience address'::text; end if;
  -- someone else's sender using that code gets nothing from it: held as a draft, with nobody picked (wire_list_not_found)
  i7 := public.wire_inbound_record('t2_7', array['send-it-to+' || code || '@in.familiarstrangers.org'], 'other@else.test', 'Sneaky', null); perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(i7, jsonb_build_object('from_address', 'other@else.test', 'checks', checks_pass, 'parsed', parsed, 'text_hash', 'h7'));
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  r := public.admin_wire_decide(i7, 'approve_once', null);
  reset role;
  if r->>'state' = 'draft' and (select state = 'draft' and audience = 'limited' and not followers and list_missing_at is not null from public.wire_promos where id = (r->>'promo')::uuid) and not exists (select 1 from public.wire_promo_lists where promo_id = (r->>'promo')::uuid) then ok := ok + 1; else bad := bad || 'code used by a stranger'::text; end if;

  select id into p1 from public.wire_promos where inbound_id = i4;  -- read before acting as a member, who can't read the table
  select id into i6 from public.wire_senders where address = 'news@northside.test';
  select left(name, 3) into e from public.businesses where id = biz;
  set local role authenticated;
  r := public.admin_wire_counts();
  if (r->>'drafts')::int >= 2 then ok := ok + 1; else bad := bad || ('counts ' || r::text); end if;
  r := public.admin_wire_pen('drafts', null);
  if exists (select 1 from jsonb_array_elements(r) x where x->>'id' = i4::text) then ok := ok + 1; else bad := bad || 'drafts tab'::text; end if;
  perform public.admin_wire_publish(p1);
  perform public.admin_wire_take_down(p2, 'Asked by the label');
  perform public.admin_wire_set_auto_publish(true);
  if (public.admin_wire_settings()->>'auto_publish')::boolean then ok := ok + 1; else bad := bad || 'auto publish'::text; end if;
  r := public.admin_wire_business_suggest(i6, e);
  if jsonb_array_length(r) >= 1 then ok := ok + 1; else bad := bad || 'suggest'::text; end if;
  -- reject and block
  r := public.admin_wire_decide(i5, 'reject_block', null);
  reset role;
  if (select state from public.wire_promos where inbound_id = i4) = 'published' and (select state from public.wire_promos where id = p2) = 'taken_down'
     and (select status from public.wire_senders where address = 'news@northside.test') = 'blocked' then ok := ok + 1; else bad := bad || 'publish, take down, block'::text; end if;

  -- with auto-publish on, a remembered sender's promo is published straight away
  update public.wire_senders set status = 'remembered' where address = 'news@northside.test';
  i5 := public.wire_inbound_record('t2_8', array['send-it-to@in.familiarstrangers.org'], 'news@northside.test', 'Auto', null); perform public.wire_inbound_due(5);
  perform public.wire_inbound_parsed(i5, jsonb_build_object('from_address', 'news@northside.test', 'checks', checks_pass, 'parsed', parsed, 'text_hash', 'h8'));
  if (select state from public.wire_promos where inbound_id = i5) = 'published' then ok := ok + 1; else bad := bad || 'auto published'::text; end if;

  -- a member who isn't an admin, and a stranger
  perform set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin perform public.admin_wire_decide(i7, 'reject', null); bad := bad || 'member decided'::text; exception when others then ok := ok + 1; end;
  begin perform public.business_types_set(biz, array['label']); bad := bad || 'member set types'::text; exception when others then ok := ok + 1; end;
  begin perform public.business_audience_address_new(biz, lst, true); bad := bad || 'member made an address'::text; exception when others then ok := ok + 1; end;
  begin perform count(*) from public.wire_promos; bad := bad || 'promos readable'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform public.business_wire_settings(biz); bad := bad || 'anon settings'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
import sys  # --no-migration: checks only, against what is live
print("do $wrap$\n" + (tests.replace("  execute $mig$ MIGRATION $mig$;\n", "") if '--no-migration' in sys.argv else tests.replace("MIGRATION", mig)) + "$wrap$;")
