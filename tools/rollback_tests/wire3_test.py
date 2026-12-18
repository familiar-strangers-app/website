#!/usr/bin/env python3
# 04: still uses writes to the tables groups, group_members and wire_promo_groups, and the stored value via = 'group' from private.wire_route.
# Run from the repo root: python3 tools/rollback_tests/<name>.py > /tmp/t.sql, then run that SQL with execute_sql.
# It applies the migration inside a DO block, runs the checks and ends with an exception, so nothing is kept.
# It must end "TEST ok=N problems=none". On a staging branch this can run without the rollback.
from migfile import migration  # finds the file with or without a date in front
mig = migration('wire_3_reading')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; biz uuid; lst uuid; x uuid := gen_random_uuid(); r jsonb; n int; c text; c2 text;
  st timestamptz; po uuid; pl uuid; pu uuid; pd uuid; pdup uuid; pnew uuid; v record;
  blocks jsonb := '[{"type":"text","runs":[{"text":"Get it "},{"text":"here","href":"https://www.dropbox.com/s/a/x.wav"},{"text":" and "},{"text":"there","href":"https://example.com/x"}]},
                    {"type":"track","label":"Listen","provider":"disco","stream":"https://n.disco.ac/p/1/x","download":"https://www.dropbox.com/s/a/x.wav"},
                    {"type":"track","label":"Stems","provider":null,"stream":null,"download":"https://we.tl/t-abc"},
                    {"type":"button","label":"WAV","href":"https://files.test/x.wav"}]';
  links jsonb := '[{"url":"https://www.dropbox.com/s/a/x.wav","kind":"download"},{"url":"https://we.tl/t-abc","kind":"download"},{"url":"https://files.test/x.wav","kind":"download"},{"url":"https://n.disco.ac/p/1/x","kind":"stream","provider":"disco"}]';
begin
  execute $mig$ MIGRATION $mig$;
  select a.user_id into tim from private.admins a join public.business_members m on m.profile_id = a.user_id and m.role = 'admin' limit 1;
  select business_id into biz from public.business_members where profile_id = tim and role = 'admin' limit 1;
  insert into public.groups (business_id, name, created_by) values (biz, 'Test list', tim) returning id into lst;
  update public.profiles set timezone = null where id = tim;
  st := private.wire_issue_start(tim);
  -- the issue came out on a Monday at 6 am Auckland time, within the last week
  if extract(isodow from st at time zone 'Pacific/Auckland') = 1 and (st at time zone 'Pacific/Auckland')::time = '06:00' and st <= now() and st > now() - interval '7 days'
     then ok := ok + 1; else bad := bad || ('issue start ' || st); end if;
  update public.profiles set timezone = 'America/Mexico_City' where id = tim;
  if (private.wire_issue_start(tim) at time zone 'America/Mexico_City')::time = '06:00' and private.wire_issue_start(tim) <> st then ok := ok + 1; else bad := bad || 'issue start by time zone'::text; end if;
  update public.profiles set timezone = null where id = tim;

  select count(*) into n from information_schema.role_table_grants where table_schema = 'public' and table_name in ('wire_reach','wire_issue_items','wire_shares','wire_events','wire_reactions','wire_notes') and grantee in ('anon','authenticated');
  if n = 0 then ok := ok + 1; else bad := bad || ('grants ' || n); end if;
  select count(*) into n from pg_class where relnamespace = 'public'::regnamespace and relrowsecurity and relname in ('wire_reach','wire_issue_items','wire_shares','wire_events','wire_reactions','wire_notes');
  if n = 6 then ok := ok + 1; else bad := bad || 'rls'::text; end if;
  if not has_function_privilege('anon', 'public.wire_feed(timestamptz)', 'execute') and not has_function_privilege('authenticated', 'private.wire_view(uuid, uuid)', 'execute')
     and has_function_privilege('authenticated', 'public.wire_promo(uuid, text, text)', 'execute') then ok := ok + 1; else bad := bad || 'function grants'::text; end if;

  insert into public.wire_promos (business_id, state, title, blocks, links, audience, published_at) values (biz, 'published', 'Open one', blocks, links, 'open', st - interval '1 hour') returning id into po;
  update public.wire_promos set dup_group_id = id where id = po;
  insert into public.wire_promos (business_id, state, title, blocks, links, audience, published_at) values (biz, 'published', 'Limited one', blocks, links, 'limited', st - interval '2 hours') returning id into pl;
  insert into public.wire_promo_groups values (pl, lst);
  insert into public.wire_promos (state, title, blocks, links, published_at) values ('unclaimed', 'Unclaimed one', '[]', '[]', st - interval '3 hours') returning id into pu;
  insert into public.wire_promos (business_id, state, title) values (biz, 'draft', 'Draft one') returning id into pd;
  insert into public.wire_promos (state, title, published_at, dup_group_id) values ('unclaimed', 'Same as open', st - interval '30 minutes', po) returning id into pdup;
  update public.wire_promos set dup_group_id = id where dup_group_id is null;

  -- routes for a stranger with no links
  select * into v from private.wire_route(po, x);
  if v.via = 'newcomer' then ok := ok + 1; else bad := bad || ('open route ' || coalesce(v.via, 'null')); end if;
  select * into v from private.wire_route(pl, x);
  if v.via is null then ok := ok + 1; else bad := bad || 'limited seen by a stranger'::text; end if;
  select * into v from private.wire_route(pd, x);
  if v.via is null then ok := ok + 1; else bad := bad || 'draft seen'::text; end if;
  select * into v from private.wire_route(pu, x);
  if v.via = 'everything' then ok := ok + 1; else bad := bad || 'unclaimed route'::text; end if;
  -- what the stranger gets: no download links anywhere
  r := private.wire_view(po, x);
  if not (r->>'downloads')::boolean and jsonb_array_length(r->'blocks') = 2 and r->'blocks'->1->>'download' is null and r->'blocks'->1->>'stream' is not null
     and r->'blocks'->0->'runs'->1->>'href' is null and r->'blocks'->0->'runs'->3->>'href' = 'https://example.com/x'
     and r::text not like '%dropbox%' and r::text not like '%we.tl%' and r::text not like '%files.test%' then ok := ok + 1; else bad := bad || ('stranger view ' || left(r::text, 400)); end if;
  if r->'also_from' = '[]'::jsonb or jsonb_array_length(r->'also_from') = 1 then ok := ok + 1; else bad := bad || 'also from'::text; end if;
  -- the business turns on "Send download links to the network"
  insert into public.wire_business_settings (business_id, downloads_to_network) values (biz, true)
    on conflict (business_id) do update set downloads_to_network = true;
  r := private.wire_view(po, x);
  if (r->>'downloads')::boolean and r::text like '%dropbox%' and jsonb_array_length(r->'blocks') = 4 then ok := ok + 1; else bad := bad || 'network downloads'::text; end if;
  delete from public.wire_business_settings where business_id = biz;
  -- Tim: follows the business, is in the list
  insert into public.business_follows (business_id, profile_id) values (biz, tim) on conflict do nothing;
  insert into public.group_members (group_id, profile_id) values (lst, tim) on conflict do nothing;
  select * into v from private.wire_route(po, tim);
  if v.via = 'business_follow' then ok := ok + 1; else bad := bad || 'follow route'::text; end if;
  select * into v from private.wire_route(pl, tim);
  if v.via = 'group' and v.via_ref = lst then ok := ok + 1; else bad := bad || 'list route'::text; end if;

  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  begin perform public.set_my_timezone('Mars/Olympus'); bad := bad || 'bad time zone accepted'::text; exception when others then ok := ok + 1; end;
  r := public.wire_feed(null);
  -- count only this test's promos: the live database may hold real ones
  if (select count(*) from jsonb_array_elements(r) e where (e->>'id')::uuid in (po, pl, pu, pdup, pd)) = 3 and r::text not like '%Draft one%' then ok := ok + 1; else bad := bad || ('feed ' || left(r::text, 300)); end if;
  if r::text not like '%Draft one%' and not (r::text like '%Open one%' and r::text like '%Same as open%') then ok := ok + 1; else bad := bad || 'feed duplicates or drafts'::text; end if;
  r := public.wire_issue(null);
  n := jsonb_array_length(r->'items');
  reset role;
  insert into public.wire_promos (state, title, published_at) values ('unclaimed', 'Late arrival', now()) returning id into pnew;
  update public.wire_promos set dup_group_id = id where id = pnew;
  set local role authenticated;
  r := public.wire_issue(null);
  if jsonb_array_length(r->'items') = n and n >= 2 and r::text not like '%Late arrival%' then ok := ok + 1; else bad := bad || ('issue kept ' || n || ' ' || left(r::text, 200)); end if;
  if jsonb_array_length(public.wire_issue((current_date + 14))->'items') = 0 then ok := ok + 1; else bad := bad || 'future issue'::text; end if;
  if r->'items'->0->>'title' in ('Open one', 'Limited one', 'Same as open') then ok := ok + 1; else bad := bad || ('issue order ' || left(r::text, 200)); end if;
  r := public.wire_promo(po, 'issue', null);
  if r->>'title' = 'Open one' and (r->>'downloads')::boolean then ok := ok + 1; else bad := bad || 'open promo'::text; end if;
  if public.wire_promo(pd, 'feed', null) is null then ok := ok + 1; else bad := bad || 'draft opened'::text; end if;
  perform public.wire_react(po, 'into_it');
  perform public.wire_react(po, 'not_for_me');
  if (public.wire_promo(po, 'feed', null)->>'my_reaction') = 'not_for_me' then ok := ok + 1; else bad := bad || 'reaction'::text; end if;
  perform public.wire_react(pl, 'into_it');
  if (public.wire_issue(null)->>'cover') = pl::text then ok := ok + 1; else bad := bad || 'cover'::text; end if;
  perform public.wire_react(pl, null);
  perform public.wire_react(po, null);
  perform public.set_my_timezone('Asia/Tokyo');
  perform public.wire_say_more(po, 1, 'Great for a late scene', true);
  perform public.wire_event(po, 'played', '1', 'issue');
  perform public.wire_event(po, 'downloaded', '1', 'issue');
  begin perform public.wire_event(po, 'hacked', null, 'feed'); bad := bad || 'bad kind accepted'::text; exception when others then ok := ok + 1; end;
  begin perform public.wire_share(pl); bad := bad || 'limited shared'::text; exception when others then ok := ok + 1; end;
  c := public.wire_share(po); c2 := public.wire_share(po);
  if c = c2 and c ~ '^[a-z0-9]{10}$' then ok := ok + 1; else bad := bad || 'share code'::text; end if;
  perform public.wire_promo(po, 'feed', c);
  reset role;
  if (select count(*) from public.wire_reach where profile_id = tim) >= 3 and (select via from public.wire_reach where promo_id = po and profile_id = tim) = 'business_follow'
     and not exists (select 1 from public.wire_reach where promo_id = pd) then ok := ok + 1; else bad := bad || 'reach'::text; end if;
  if (select timezone from public.profiles where id = tim) = 'Asia/Tokyo' and not has_column_privilege('authenticated', 'public.profiles', 'timezone', 'select') then ok := ok + 1; else bad := bad || 'time zone saved'::text; end if;
  if (select reaction from public.wire_reactions where promo_id = po and profile_id = tim) = 'into_it' and (select count(*) from public.wire_notes where promo_id = po) = 1 then ok := ok + 1; else bad := bad || 'say more'::text; end if;
  if (select count(*) from public.wire_events where promo_id = po and kind = 'opened') = 3 and exists (select 1 from public.wire_events where promo_id = po and source = 'link' and share_code = c)
     and exists (select 1 from public.wire_events where kind = 'downloaded') and exists (select 1 from public.wire_events where kind = 'shared') then ok := ok + 1; else bad := bad || 'events'::text; end if;

  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  begin perform public.wire_feed(null); bad := bad || 'anon feed'::text; exception when insufficient_privilege then ok := ok + 1; end;
  begin perform count(*) from public.wire_reach; bad := bad || 'anon reach'::text; exception when insufficient_privilege then ok := ok + 1; end;
  reset role;
  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
import sys  # --no-migration: checks only, against what is live
print("do $wrap$\n" + (tests.replace("  execute $mig$ MIGRATION $mig$;\n", "") if '--no-migration' in sys.argv else tests.replace("MIGRATION", mig)) + "$wrap$;")
