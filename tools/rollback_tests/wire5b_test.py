#!/usr/bin/env python3
# 04: still uses writes to the tables groups and group_members; wire_download_groups and wire_audience_addresses.group_id; the keys groups, download_groups and business.groups in wire_promo_save, wire_promo_edit and wire_audience_count; p_group and p_groups (by position) in business_audience_address_new and wire_audience_count.
# Rolled-back test for 20261206204253_wire_5b_editor.sql (needs W1–W5a). Run from the repo root:
#   python3 tools/rollback_tests/wire5b_test.py > /tmp/t.sql, then run that SQL with execute_sql.
# It applies the migration inside a DO block, runs the checks and ends with an exception, so nothing is kept.
# It must end "TEST ok=N problems=none". Pass --no-migration to run only the checks (after applying it).
from migfile import migration  # finds the file with or without a date in front
import sys
mig = migration('wire_5b_editor')
if '$mig$' in mig: raise SystemExit('the migration uses the tag $mig$, which this test needs for itself')
tests = r"""
declare ok int := 0; bad text[] := '{}'; tim uuid; v uuid; w uuid; a uuid; b uuid; l1 uuid; l2 uuid; p1 uuid; p2 uuid; p3 uuid; s1 uuid;
  ad uuid; ad2 uuid; r jsonb; j jsonb; k text; failed boolean;
  dk text := 'https://northside.disco.ac/p/9f3/salt-lines';
begin
  MIGRATION
  select a2.user_id into tim from private.admins a2 join public.profiles p on p.id = a2.user_id limit 1;
  -- two throwaway members, gone with the rollback: v is in list 1, w is in nothing
  v := gen_random_uuid(); w := gen_random_uuid();
  insert into auth.users (instance_id, id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  values ('00000000-0000-0000-0000-000000000000', v, 'authenticated', 'authenticated', 'w5b-v-' || v || '@example.test', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now()),
         ('00000000-0000-0000-0000-000000000000', w, 'authenticated', 'authenticated', 'w5b-w-' || w || '@example.test', now(), '{"provider":"email","providers":["email"]}', '{}', now(), now());
  insert into public.profiles (id, handle, first_name, last_name) values (v, 'w5bv' || substr(md5(v::text), 1, 8), 'W5b', 'Vee'), (w, 'w5bw' || substr(md5(w::text), 1, 8), 'W5b', 'Dub')
  on conflict (id) do nothing;
  insert into public.businesses (name, handle, created_by) values ('W5b Northside', 'w5ba' || substr(md5(random()::text), 1, 6), tim) returning id into a;
  insert into public.businesses (name, handle, created_by) values ('W5b Other', 'w5bb' || substr(md5(random()::text), 1, 6), tim) returning id into b;
  insert into public.business_members (business_id, profile_id, role) values (a, tim, 'admin'), (b, tim, 'admin') on conflict do nothing;
  insert into public.groups (business_id, name, created_by) values (a, 'W5b supervisors', tim) returning id into l1;
  insert into public.groups (business_id, name, created_by) values (a, 'W5b radio', tim) returning id into l2;
  insert into public.group_members (group_id, profile_id, added_by) values (l1, v, tim);
  insert into public.business_follows (business_id, profile_id) values (a, w) on conflict do nothing;
  delete from public.wire_prefs where profile_id in (v, w); delete from public.hear_from where profile_id in (v, w);
  insert into public.business_types (business_id, type) values (a, 'label'), (a, 'publisher');

  -- grants and locks
  if not has_function_privilege('anon', 'public.wire_promo_save(uuid, jsonb)', 'execute')
     and has_function_privilege('authenticated', 'public.wire_promo_save(uuid, jsonb)', 'execute')
     and has_function_privilege('authenticated', 'public.wire_promo_unavailable(uuid)', 'execute')
     and not has_function_privilege('anon', 'public.wire_promo_unavailable(uuid)', 'execute')
     and has_function_privilege('authenticated', 'public.business_types_set(uuid, text[], text)', 'execute')
     and not has_function_privilege('authenticated', 'private.wire_clean_blocks(jsonb, uuid, integer)', 'execute')
     and not has_function_privilege('authenticated', 'private.wire_apply_disco(uuid)', 'execute')
     and not has_function_privilege('authenticated', 'private.wire_needs(uuid)', 'execute')
     and (select count(*) from pg_proc where proname = 'business_types_set' and pronamespace = 'public'::regnamespace) = 1
  then ok := ok + 1; else bad := bad || 'function grants'::text; end if;
  if not exists (select 1 from information_schema.role_table_grants where table_schema = 'public'
                   and table_name in ('wire_promos', 'business_types', 'wire_business_settings', 'wire_disco_playlists', 'wire_audience_addresses') and grantee in ('anon', 'authenticated'))
     and not exists (select 1 from information_schema.column_privileges where table_schema = 'public'
                   and table_name in ('wire_promos', 'business_types', 'wire_business_settings', 'wire_disco_playlists', 'wire_audience_addresses') and grantee in ('anon', 'authenticated'))
  then ok := ok + 1; else bad := bad || 'tables still closed'::text; end if;

  -- the pipeline's page check is remembered the first time a promo uses a DISCO link
  insert into public.wire_promos (business_id, state, title, links) values (b, 'draft', 'Page check',
    '[{"url": "https://other.disco.ac/p/77/x", "kind": "stream", "provider": "disco", "disco": {"kind": "playlist", "id": "77", "downloads": "no"}}]');
  if (select downloads = 'no' and how = 'page' from public.wire_disco_playlists where url_key = 'other.disco.ac/p/77/x') then ok := ok + 1; else bad := bad || 'page check recorded'::text; end if;

  -- someone outside the business can't make or open its promos
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  failed := false; begin perform public.wire_promo_new(a); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'outsider made a promo'::text; end if;
  reset role;

  -- tim builds one from scratch (his claims only, so the checks can read the tables; grants are checked above)
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  p1 := public.wire_promo_new(a);
  r := public.wire_promo_edit(p1);
  if r->>'state' = 'draft' and r->>'came_in_as' = 'builder' and r->'needs' @> '[{"kind": "title"}, {"kind": "content"}]'
     and jsonb_array_length(r->'business'->'groups') = 2 and (r->'business'->>'is_admin')::boolean and r->'tag_values' ? 'genre'
  then ok := ok + 1; else bad := bad || ('edit payload ' || left(r::text, 300)); end if;

  -- blocks are rebuilt from what's allowed
  failed := false; begin perform public.wire_promo_save(p1, '{"blocks": [{"type": "html", "html": "<script>"}]}'); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'unknown block kept'::text; end if;
  failed := false; begin perform public.wire_promo_save(p1, '{"blocks": [{"type": "button", "label": "x", "href": "javascript:alert(1)"}]}'); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'javascript button kept'::text; end if;
  failed := false; begin perform public.wire_promo_save(p1, jsonb_build_object('blocks', jsonb_build_array(jsonb_build_object('type', 'image', 'path', 'b/' || b || '/' || gen_random_uuid() || '.webp')))); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'another business''s picture kept'::text; end if;
  failed := false; begin perform public.wire_promo_save(p1, '{"blocks": [{"type": "image", "img": 0}]}'); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'picture number with no email'::text; end if;
  r := public.wire_promo_save(p1, jsonb_build_object('title', '  Salt Lines  ', 'blocks', jsonb_build_array(
    jsonb_build_object('type', 'image', 'path', 'b/' || a || '/' || '11111111-2222-3333-4444-555555555555.webp', 'alt', 'Cover', 'onclick', 'x'),
    jsonb_build_object('type', 'text', 'runs', jsonb_build_array(jsonb_build_object('text', 'Hi ', 'b', true), jsonb_build_object('text', 'there', 'href', 'javascript:alert(1)'), jsonb_build_object('text', ' mail', 'href', 'mailto:a@b.test'))),
    jsonb_build_object('type', 'track', 'label', 'Salt Lines', 'stream', dk, 'provider', 'evil'),
    jsonb_build_object('type', 'track', 'label', 'Low Tide', 'stream', 'https://open.spotify.com/track/1', 'download', 'https://www.dropbox.com/s/x/a.wav', 'provider', 'spotify'))));
  select blocks into j from public.wire_promos where id = p1;
  if (select title from public.wire_promos where id = p1) = 'Salt Lines' and jsonb_array_length(j) = 4 and not (j->0 ? 'onclick')
     and not (j->1->'runs'->1 ? 'href') and j->1->'runs'->2->>'href' = 'mailto:a@b.test' and j->1->'runs'->0->>'b' = 'true'
     and j->2->>'provider' = 'disco' and j->3->>'provider' = 'spotify'
  then ok := ok + 1; else bad := bad || ('cleaned blocks ' || left(j::text, 400)); end if;
  -- needs: the unchecked DISCO playlist, and the downloads question (open, a Dropbox download, no download lists)
  if r->'needs' @> jsonb_build_array(jsonb_build_object('kind', 'disco', 'key', 'northside.disco.ac/p/9f3/salt-lines'), jsonb_build_object('kind', 'downloads_question'))
     and jsonb_array_length(r->'needs') = 2 then ok := ok + 1;
  else bad := bad || ('needs disco ' || (r->'needs')::text); end if;
  r := public.wire_promo_publish(p1);
  if not (r->>'published')::boolean and (select state from public.wire_promos where id = p1) = 'draft' then ok := ok + 1; else bad := bad || 'published with an open question'::text; end if;

  -- another business can't answer for a playlist that isn't in its promos
  failed := false; begin perform public.wire_disco_answer(b, 'northside.disco.ac/p/9f3/salt-lines', false, null); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'answered for someone else''s playlist'::text; end if;
  -- "Yes": the link moves to the download slot; now the downloads question (open, download links, no download lists)
  perform public.wire_disco_answer(a, 'northside.disco.ac/p/9f3/salt-lines', true, p1);
  select blocks into j from public.wire_promos where id = p1;
  if j->2->>'stream' is null and j->2->>'download' = dk and (select how = 'sender' and business_id = a and label = 'Salt Lines' from public.wire_disco_playlists where url_key = 'northside.disco.ac/p/9f3/salt-lines')
  then ok := ok + 1; else bad := bad || ('disco yes ' || (j->2)::text); end if;
  r := public.wire_promo_publish(p1);
  if not (r->>'published')::boolean and r->'needs' = '[{"kind": "downloads_question", "can_answer": true}]'::jsonb then ok := ok + 1; else bad := bad || ('downloads question ' || r::text); end if;
  -- "No" moves it back, and the answer sticks for the playlist
  perform public.wire_disco_answer(a, 'northside.disco.ac/p/9f3/salt-lines', false, p1);
  if (select blocks->2->>'stream' from public.wire_promos where id = p1) = dk then ok := ok + 1; else bad := bad || 'disco no moves it back'::text; end if;
  perform public.wire_disco_answer(a, 'northside.disco.ac/p/9f3/salt-lines', true, p1);
  -- "Keep it off" answers the question for good; then it goes on the wire
  perform public.business_wire_set_downloads(a, false);
  r := public.wire_promo_publish(p1);
  if (r->>'published')::boolean and (select state = 'published' and published_by = tim from public.wire_promos where id = p1)
     and exists (select 1 from public.wire_audit where action = 'publish' and target_id = p1)
  then ok := ok + 1; else bad := bad || ('publish ' || r::text); end if;

  -- types, main type, sent as, tags
  failed := false; begin perform public.business_types_set(a, array['label', 'publisher'], 'venue'); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'main type outside the types'::text; end if;
  perform public.business_types_set(a, array['label', 'publisher'], 'label');
  perform public.business_types_set(a, array['label', 'publisher'], 'publisher');
  perform public.business_types_set(a, array['label', 'publisher', 'management'], null);
  if (select count(*) from public.business_types where business_id = a and main) = 1 and (select type from public.business_types where business_id = a and main) = 'publisher'
  then ok := ok + 1; else bad := bad || 'one main type'::text; end if;
  failed := false; begin perform public.wire_promo_save(p1, '{"sent_as": ["venue"]}'); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'sent as a type the business doesn''t have'::text; end if;
  failed := false; begin perform public.wire_promo_save(p1, '{"tags": {"genre": ["polka-core"]}}'); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'unknown tag'::text; end if;
  perform public.wire_promo_save(p1, '{"sent_as": ["label"], "tags": {"genre": ["folk"], "territory": ["nz"]}}');
  if (select sent_as = array['label'] from public.wire_promos where id = p1)
     and (select count(*) from public.wire_promo_tags where promo_id = p1 and confirmed_by = tim and not suggested) = 2
     and exists (select 1 from public.wire_audit where action = 'edit' and target_id = p1)
  then ok := ok + 1; else bad := bad || 'sent as and tags saved, edit audited'::text; end if;

  -- limited: followers off, downloads only to lists that get it; a list of another business is refused
  failed := false; begin perform public.wire_promo_save(p1, jsonb_build_object('groups', jsonb_build_array(gen_random_uuid()))); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'unknown list'::text; end if;
  perform public.wire_promo_save(p1, jsonb_build_object('audience', 'limited', 'followers', true, 'groups', jsonb_build_array(l1), 'download_groups', jsonb_build_array(l2)));
  if (select audience = 'limited' and not followers from public.wire_promos where id = p1)
     and not exists (select 1 from public.wire_download_groups where promo_id = p1)
  then ok := ok + 1; else bad := bad || 'limited: followers off, downloads trimmed'::text; end if;
  r := public.wire_audience_count(a, true, array[l1, l2]);
  if (r->>'followers')::int = 1 and (r->>'total')::int = 2 and (r->'groups'->>l1::text)::int = 1 then ok := ok + 1; else bad := bad || ('audience count ' || r::text); end if;

  -- the look: kept once per business, cleaned, used by every promo
  r := public.business_wire_set_look(a, '{"colors": ["#112233", "red", "<x>"], "button_shape": "pill", "font": "Playfair Display", "evil": 1}');
  if r = '{"colors": ["#112233"], "button_bg": null, "button_text": null, "font": "Playfair Display", "font_kind": null, "button_shape": "pill"}'::jsonb
  then ok := ok + 1; else bad := bad || ('look ' || r::text); end if;

  -- audience addresses: Limited switch and a new code
  ad := (public.business_audience_address_new(a, l1, true)->>'id')::uuid;
  perform public.business_audience_address_set(ad, false);
  ad2 := (public.business_audience_address_new_code(ad)->>'id')::uuid;
  if (select off_at is not null from public.wire_audience_addresses where id = ad)
     and (select replaces = ad and not limited and group_id = l1 and off_at is null from public.wire_audience_addresses where id = ad2)
  then ok := ok + 1; else bad := bad || 'address limited switch and new code'::text; end if;
  r := public.business_wire_settings(a);
  if r->>'main_type' = 'publisher' and r->'look'->>'button_shape' = 'pill' and r->'disco'->0->>'downloads' = 'yes' and r ? 'addresses' and r ? 'types'
  then ok := ok + 1; else bad := bad || ('settings ' || left(r::text, 300)); end if;

  -- a second promo stays open; the drafts list
  p2 := public.wire_promo_new(a);
  perform public.wire_promo_save(p2, '{"title": "Open one", "blocks": [{"type": "text", "runs": [{"text": "Hello"}]}]}');
  if (select jsonb_array_length(public.wire_my_promos(a, 'draft', 20, 0))) = 1 and (select jsonb_array_length(public.wire_my_promos(a, 'published', 20, 0))) = 1
  then ok := ok + 1; else bad := bad || 'my promos'::text; end if;
  perform public.wire_promo_publish(p2);
  reset role;

  -- v (in list 1) sees the limited promo, stream only; w (follows A) doesn't, and gets the sender's name only
  perform set_config('request.jwt.claims', json_build_object('sub', v, 'role', 'authenticated')::text, true);
  set local role authenticated;
  r := public.wire_promo(p1, 'feed', null);
  if r is not null and not (r->>'can_share')::boolean and not (r->>'downloads')::boolean and r->'look'->>'button_shape' = 'pill'
     and jsonb_array_length(r->'blocks') = 3 and r->'blocks'->2->>'download' is null and r->'blocks'->2->>'stream' like 'https://open.spotify.com%'
  then ok := ok + 1; else bad := bad || ('limited view ' || left(coalesce(r::text, 'null'), 300)); end if;
  if public.wire_promo_unavailable(p1) is null then ok := ok + 1; else bad := bad || 'unavailable for someone who can see it'::text; end if;
  reset role;
  perform set_config('request.jwt.claims', json_build_object('sub', w, 'role', 'authenticated')::text, true);
  set local role authenticated;
  if public.wire_promo(p1, 'link', null) is null then ok := ok + 1; else bad := bad || 'outsider opened a limited promo'::text; end if;
  r := public.wire_promo_unavailable(p1);
  if (r->>'limited')::boolean and r->'business'->>'name' = 'W5b Northside' and not (r::text like '%' || l1::text || '%') and not (r ? 'title')
  then ok := ok + 1; else bad := bad || ('unavailable ' || coalesce(r::text, 'null')); end if;
  if public.wire_promo_unavailable(p2) is null then ok := ok + 1; else bad := bad || 'unavailable for an open promo'::text; end if;
  r := public.wire_business_promos(a, null);
  if jsonb_array_length(r) = 1 and r->0->>'id' = p2::text then ok := ok + 1; else bad := bad || ('business page list ' || left(r::text, 200)); end if;
  failed := false; begin perform public.wire_promo_edit(p1); exception when others then failed := true; end;
  if failed then ok := ok + 1; else bad := bad || 'a follower opened the editor'::text; end if;
  reset role;

  -- the cover of a builder promo is its uploaded picture
  select private.wire_card(p1, tim) into r;
  if r->'cover'->>'media' like 'b/' || a || '/%' then ok := ok + 1; else bad := bad || ('builder cover ' || coalesce((r->'cover')::text, 'null')); end if;

  -- the business takes it down; then it can't be edited
  perform set_config('request.jwt.claims', json_build_object('sub', tim, 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true);
  set local role authenticated;
  perform public.wire_promo_withdraw(p2, null);
  failed := false; begin perform public.wire_promo_save(p2, '{"title": "back"}'); exception when others then failed := true; end;
  reset role;
  if failed and (select state = 'taken_down' and taken_down_by = tim from public.wire_promos where id = p2) then ok := ok + 1; else bad := bad || 'withdraw'::text; end if;

  -- a stranger can't call any of it
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  set local role anon;
  failed := false; begin perform public.wire_promo_edit(p1); exception when others then failed := true; end;
  reset role;
  if failed then ok := ok + 1; else bad := bad || 'anon opened the editor'::text; end if;

  raise exception 'TEST ok=% problems=%', ok, case when cardinality(bad) = 0 then 'none' else array_to_string(bad, ' | ') end;
end
"""
body = tests.replace('MIGRATION', '' if '--no-migration' in sys.argv else 'execute $mig$ ' + mig + ' $mig$;')
print('do $wrap$\n' + body + '$wrap$;')
