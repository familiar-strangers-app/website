-- Checks for the person_page migration (new look, ticket 105 part 2): the Ext ID, boards both are on, other roles, people
-- both know, and events both were checked in at.
-- People (all through pg_temp.test_member): Ann, who reads, with a business Ben is an admin of too; Ben, connected to her; Jo,
-- who isn't, and is on the middle choice for being found; Fra and Kit, connected to Ann, Ben and Jo; Gil, connected to Jo
-- and Ben and not to Ann; Pam, connected to Jo, with an ask of Ann's waiting; Xan, connected to nobody; Lou, connected to
-- nobody and on the first choice.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- What is done to try a block, a hold or a leaving is undone again each time (pp_after).
-- declare: ann uuid; ben uuid; jo uuid; fra uuid; kit uuid; gil uuid; pam uuid; xan uuid; lou uuid; biz uuid; oc uuid; oc2 uuid; lst uuid; got text; want text; r record; q text; n int; e_both uuid; e_hid uuid; none text := '{"count": 0, "people": []}';

  perform set_config('request.jwt.claims', '{}', true);

  -- one value of one query as a member (null: a stranger), or 'ERR <sqlstate>' when it is refused
  execute $f$
  create function pg_temp.pp_run(who uuid, q text, out res text) language plpgsql as $q$
  begin
    if who is null then perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    else perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated')::text, true); set local role authenticated; end if;
    execute q into res;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  -- one write, and the rows it changed
  execute $f$
  create function pg_temp.pp_write(who uuid, q text, out res text) language plpgsql as $q$
  declare k int;
  begin
    if who is null then perform set_config('request.jwt.claims', '{"role":"anon"}', true); set local role anon;
    else perform set_config('request.jwt.claims', json_build_object('sub', who, 'role', 'authenticated')::text, true); set local role authenticated; end if;
    execute q; get diagnostics k = row_count; res := k::text;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  -- the same query after something the database's owner does, undone again
  execute $f$
  create function pg_temp.pp_after(act text, who uuid, q text, out res text) language plpgsql as $q$
  begin
    begin
      execute act;
      res := pg_temp.pp_run(who, q);
      raise exception 'pp_undo';
    exception when others then if sqlerrm <> 'pp_undo' then res := 'the act: ' || sqlerrm; end if; end;
    perform set_config('request.jwt.claims', '{}', true);
  end $q$ $f$;

  ann := pg_temp.test_member('zz1052.ann', 'Ann', p_business => 'Zz1052 Ann Works');
  ben := pg_temp.test_member('zz1052.ben', 'Ben');
  jo := pg_temp.test_member('zz1052.jo', 'Jo');
  fra := pg_temp.test_member('zz1052.fra', 'Fra', p_business => 'Zz1052 Fra Works');
  kit := pg_temp.test_member('zz1052.kit', 'Kit');
  gil := pg_temp.test_member('zz1052.gil', 'Gil');
  pam := pg_temp.test_member('zz1052.pam', 'Pam');
  xan := pg_temp.test_member('zz1052.xan', 'Xan');
  lou := pg_temp.test_member('zz1052.lou', 'Lou', p_searchable => true);
  biz := (select id from public.businesses where created_by = ann);
  insert into public.business_members (business_id, profile_id, role) values (biz, ben, 'admin');
  insert into public.connections (requester, addressee, status, source, accepted_at)
    select a, b, 'accepted', 'app', now() from (values (ann, ben), (ann, fra), (kit, ann), (fra, ben), (ben, kit), (jo, fra), (kit, jo), (jo, gil), (gil, ben), (pam, jo)) v (a, b);
  insert into public.connections (requester, addressee, status, source) values (ann, pam, 'pending', 'app');

  -- 1. the Ext ID: written, read back, changed and emptied by its owner, on the three kinds of record
  begin
    insert into public.contact_notes (owner, contact, how_met) values (ann, ben, 'Zz1052 at the bar');
    q := 'insert into public.contact_notes (owner, contact, ext_id) values (%L, %L, %L) on conflict (owner, contact) do update set owner = excluded.owner, contact = excluded.contact, ext_id = excluded.ext_id';
    got := concat_ws(' ', pg_temp.pp_write(ann, format(q, ann, ben, 'Zz1052extben')), pg_temp.pp_write(ann, format(q, ann, jo, 'Zz1052extjo')),
      pg_temp.pp_write(ann, 'insert into public.offline_contacts (name, company, ext_id) values (''Zz1052 Dana'', ''Zz1052 Co'', ''Zz1052extdana'')'));
    oc := (select id from public.offline_contacts where owner = ann and name = 'Zz1052 Dana');
    if got = '1 1 1' and pg_temp.pp_run(ann, 'select string_agg(concat_ws(''/'', ext_id, how_met), '' '' order by ext_id) from public.contact_notes where ext_id is not null') = 'Zz1052extben/Zz1052 at the bar Zz1052extjo'
       and pg_temp.pp_run(ann, 'select string_agg(ext_id, '' '') from public.offline_contacts') = 'Zz1052extdana'
    then ok := ok + 1; else problems := problems || ('1 written and read back: ' || got); end if;
    -- an Ext ID is no note: with nothing else on the row, none is made and the line for how they met stays empty
    if pg_temp.pp_run(ann, format('select (select count(*) from public.conversations) + (select count(*) from public.conversation_links) + (select count(*) from public.contact_notes where contact = %L and (note is not null or how_met is not null))', jo)) = '0'
       and pg_temp.pp_run(ann, 'select public.search_all(''zz1052extjo'') -> ''conversations''') = '[]'
       and pg_temp.pp_after(format('insert into public.saved_contacts (owner, member) values (%L, %L)', ann, jo), ann,
             'select (x ->> ''total'') || coalesce(x -> ''rows'' -> 0 ->> ''how_met'', '' none'') from public.my_contacts_table(p_q => ''zz1052extjo'') x') = '1 none'
    then ok := ok + 1; else problems := problems || '1 an Ext ID shows as a note'::text; end if;
    got := concat_ws(' ', pg_temp.pp_write(ann, format('update public.offline_contacts set ext_id = null where id = %L', oc)),
      pg_temp.pp_run(ann, format('select coalesce(ext_id, ''none'') from public.offline_contacts where id = %L', oc)),
      pg_temp.pp_write(ann, format('update public.offline_contacts set ext_id = ''Zz1052extdana'' where id = %L', oc)));
    if got = '1 none 1' then ok := ok + 1; else problems := problems || ('1 emptied and set again: ' || got); end if;
    got := concat_ws(' ', pg_temp.pp_write(ann, format(q, ann, ben, '')), pg_temp.pp_write(ann, format(q, ann, ben, ' 1')), pg_temp.pp_write(ann, format(q, ann, ben, repeat('1', 101))),
      pg_temp.pp_write(ann, format('update public.offline_contacts set ext_id = ''1 '' where id = %L', oc)));
    if got = 'ERR 23514 ERR 23514 ERR 23514 ERR 23514' then ok := ok + 1; else problems := problems || ('1 empty, blank ends, too long: ' || got); end if;
  exception when others then reset role; problems := problems || ('1 stopped: ' || sqlerrm); end;

  -- 2. nobody else reads or writes it: Ben, whom one is about and who shares a business, a list and a business's contact with
  -- Ann; Jo; Xan; a stranger. Every call that answers about people is read for it
  begin
    insert into public.business_contacts (business_id, offline_id, name, added_by) values (biz, oc, 'Zz1052 Dana', ann);
    insert into public.lists (owner, business_id, name, created_by) values (null, biz, 'Zz1052 team list', ann) returning id into lst;
    insert into public.list_members (list_id, profile_id, added_by) values (lst, jo, ann);
    n := 0;
    for r in select w.who, w.nm, c.q from (values (ben, 'Ben'), (jo, 'Jo'), (xan, 'Xan'), (null, 'a stranger')) w (who, nm) cross join (values
        ('(select jsonb_agg(to_jsonb(t)) from public.contact_notes t)'), ('(select jsonb_agg(to_jsonb(t)) from public.offline_contacts t)'),
        ('(select jsonb_agg(t.ext_id) from public.contact_notes t)'),
        ('public.my_contacts_table(p_limit => 500)'), ('public.my_contacts_table(p_q => ''zz1052ext'')'), ('(select jsonb_agg(to_jsonb(t)) from public.my_contacts_page(lim => 200) t)'),
        ('public.search_all(''zz1052ext'')'), ('public.search_v2(''zz1052ext'')'), ('public.search_v2(''zz1052'')'), ('public.directory_table(''zz1052ext'')'),
        ('(select jsonb_agg(to_jsonb(t)) from public.find_member(''zz1052extben'') t)'), (format('public.business_contacts_table(%L)', biz)),
        (format('public.business_contacts_table(%L, ''zz1052ext'')', biz)), (format('public.business_network(%L)', biz)),
        ('(select jsonb_agg(to_jsonb(t)) from public.my_network() t)'), (format('public.block_question(%L)', ann)), (format('public.common_connections(%L)', ann)),
        (format('(select jsonb_agg(to_jsonb(t)) from public.boards_together(%L) t)', ann)), (format('(select jsonb_agg(to_jsonb(t)) from public.events_together(%L) t)', ann)),
        (format('public.other_roles_of(%L)', ann)), ('(select jsonb_agg(to_jsonb(t)) from public.contact_emails() t)'), ('public.my_requests()'),
        ('(select jsonb_agg(to_jsonb(t)) from public.list_members t)'),
        ('(select jsonb_agg(to_jsonb(t)) from private.search_text t)')) c (q) loop
      got := pg_temp.pp_run(r.who, 'select (' || r.q || ')::text');
      if r.who = ben and got like 'ERR%' and r.q not like '%search_text%' then problems := problems || ('2 Ben''s call was refused, so it shows nothing: ' || r.q || ' ' || got); end if;
      -- the words searched for may come back; the ID itself, whole, may not
      if got ~* 'zz1052ext(jo|dana)' or (got ~* 'zz1052extben' and r.q not like '%zz1052extben%') then problems := problems || ('2 read by ' || r.nm || ': ' || r.q); else n := n + 1; end if;
    end loop;
    if n = 96 then ok := ok + 1; else problems := problems || ('2 calls read: ' || n); end if;
    -- a search for it finds nobody: as many as for a word that's nowhere
    if pg_temp.pp_run(ben, format('select public.business_contacts_table(%L, ''zz1052ext'') ->> ''total''', biz)) = '0'
       and pg_temp.pp_run(ben, 'select public.my_contacts_table(p_q => ''zz1052ext'') ->> ''total''') = '0' then ok := ok + 1; else problems := problems || '2 found by it'::text; end if;
    n := 0;
    for r in select * from (values (ben), (jo), (xan), (null::uuid)) v (who) loop
      got := concat_ws(' ', pg_temp.pp_write(r.who, format('update public.contact_notes set ext_id = ''Zz1'' where owner = %L', ann)),
        pg_temp.pp_write(r.who, format('update public.offline_contacts set ext_id = ''Zz1'' where id = %L', oc)),
        pg_temp.pp_write(r.who, format('insert into public.contact_notes (owner, contact, ext_id) values (%L, %L, ''Zz1'')', ann, lou)));
      if got in ('0 0 ERR 42501', 'ERR 42501 ERR 42501 ERR 42501') then n := n + 1; end if;
    end loop;
    if n = 4 and (select count(*) from public.contact_notes where owner = ann and ext_id like 'Zz1052ext%') = 2 then ok := ok + 1; else problems := problems || ('2 written by someone else: ' || n || ', ' || got); end if;
    delete from public.lists where id = lst;
  exception when others then reset role; problems := problems || ('2 stopped: ' || sqlerrm); end;

  -- 3. Ann's own search finds each by it, and no more once it's gone
  begin
    got := concat_ws(' ', pg_temp.pp_run(ann, 'select public.my_contacts_table(p_q => ''zz1052extben'') -> ''rows'' -> 0 ->> ''id''') = ben::text,
      pg_temp.pp_run(ann, 'select public.my_contacts_table(p_q => ''zz1052extdana'') -> ''rows'' -> 0 ->> ''id''') = oc::text,
      pg_temp.pp_after(format('update public.contact_notes set ext_id = null where owner = %L; update public.offline_contacts set ext_id = null where owner = %L', ann, ann),
        ann, 'select public.my_contacts_table(p_q => ''zz1052ext'') ->> ''total'''),
      pg_temp.pp_run(ann, 'select public.my_contacts_table(p_q => ''zz1052 co'') -> ''rows'' -> 0 ->> ''id''') = oc::text,
      pg_temp.pp_run(ann, 'select public.my_contacts_table(p_q => ''at the bar zz1052'') -> ''rows'' -> 0 ->> ''id''') = ben::text);
    if got = 't t 0 t t' then ok := ok + 1; else problems := problems || ('3 her own search: ' || got); end if;
  exception when others then reset role; problems := problems || ('3 stopped: ' || sqlerrm); end;

  -- 4. boards both are on
  begin
    insert into public.boards (slug, name, visibility, created_by) values ('zz1052-sync', 'Zz1052 Sync', 'public', fra), ('zz1052-priv', 'zz1052 private both', 'private', fra),
      ('zz1052-bens', 'Zz1052 Ben''s private', 'private', fra), ('zz1052-anns', 'Zz1052 Ann''s', 'public', fra), ('zz1052-old', 'Zz1052 old', 'public', fra);
    update public.boards set archived_at = now() where slug = 'zz1052-old';
    insert into public.board_members (board_id, profile_id, role, joined_via)
      select b.id, w, 'member', 'admin' from public.boards b, unnest(array[ann, ben, jo]) w
      where b.slug in ('zz1052-sync', 'zz1052-old') or (b.slug = 'zz1052-priv' and w in (ann, ben)) or (b.slug = 'zz1052-bens' and w in (ben, jo)) or (b.slug = 'zz1052-anns' and w = ann)
      on conflict do nothing;
    q := 'select string_agg(slug || '':'' || name, '' '' order by n) from public.boards_together(%L) with ordinality t (id, slug, name, n)';
    got := concat_ws(' | ', pg_temp.pp_run(ann, format(q, ben)), pg_temp.pp_run(ann, format(q, jo)), pg_temp.pp_run(ben, format(q, ann)));
    want := 'zz1052-priv:zz1052 private both zz1052-sync:Zz1052 Sync | zz1052-sync:Zz1052 Sync | zz1052-priv:zz1052 private both zz1052-sync:Zz1052 Sync';
    if got = want then ok := ok + 1; else problems := problems || ('4 the boards: ' || got); end if;
    if coalesce(pg_temp.pp_run(xan, format(q, ben)), pg_temp.pp_run(xan, format(q, jo)), pg_temp.pp_run(ann, format(q, xan)), pg_temp.pp_run(ann, format(q, ann)), 'none') = 'none'
    then ok := ok + 1; else problems := problems || '4 a board named to someone not on it, or about someone not on it'::text; end if;
    -- each board named is one whose own list of people has the other on it
    if pg_temp.pp_run(ann, format('select bool_and(public.board_members_list(t.id)::text like %L) and count(*) = 2 from public.boards_together(%L) t', '%' || ben || '%', ben)) = 'true'
    then ok := ok + 1; else problems := problems || '4 not on the board''s own list'::text; end if;
    want := pg_temp.pp_run(ann, format(q, jo));
    got := concat_ws(' | ', pg_temp.pp_after(format('insert into private.person_blocks (blocker, blocked) values (%L, %L)', jo, ann), ann, format(q, jo)),
      pg_temp.pp_after(format('insert into private.account_holds (member, email) values (%L, ''zz1052.jo@example.test'')', jo), ann, format(q, jo)));
    if got = want || ' | ' || want then ok := ok + 1; else problems := problems || ('4 a block or a hold shows: ' || coalesce(got, 'none')); end if;
    if pg_temp.pp_after(format('update public.profiles set deleting_at = now() where id = %L', jo), ann, format(q, jo)) is null then ok := ok + 1; else problems := problems || '4 someone leaving'::text; end if;
  exception when others then reset role; problems := problems || ('4 stopped: ' || sqlerrm); end;

  -- 5. people both know, for a connection and for someone who isn't one
  begin
    q := 'select (j ->> ''count'') || '': '' || coalesce((select string_agg(x ->> ''first_name'', '' '' order by n) from jsonb_array_elements(j -> ''people'') with ordinality t (x, n)), ''nobody'') from public.common_connections(%L, %s) j';
    got := concat_ws(' | ', pg_temp.pp_run(ann, format(q, jo, 5)), pg_temp.pp_run(ann, format(q, ben, 5)), pg_temp.pp_run(ann, format(q, jo, 1)));
    if got = '2: Fra Kit | 2: Fra Kit | 2: Fra' then ok := ok + 1; else problems := problems || ('5 the people: ' || got); end if;
    -- never anyone who isn't the reader's own connection, whoever reads and whoever it is about
    n := 0;
    for r in select a.id as me, b.id as other from unnest(array[ann, ben, jo, fra, kit, gil, pam, xan, lou]) a (id), unnest(array[ann, ben, jo, fra, kit, gil, pam, xan, lou]) b (id) loop
      if pg_temp.pp_run(r.me, format('select coalesce(bool_and(exists (select 1 from public.connections c where c.status = ''accepted'' and auth.uid() in (c.requester, c.addressee) and (x ->> ''id'')::uuid in (c.requester, c.addressee) and (x ->> ''id'')::uuid <> auth.uid())), true)
          from jsonb_array_elements(public.common_connections(%L, 500) -> ''people'') x', r.other)) = 'true' then n := n + 1; end if;
    end loop;
    if n = 81 then ok := ok + 1; else problems := problems || ('5 someone who is not the reader''s own connection: ' || n); end if;
    if pg_temp.pp_run(xan, format('select public.common_connections(%L)', jo)) = none and pg_temp.pp_run(ann, format('select public.common_connections(%L)', xan)) = none
       and pg_temp.pp_run(ann, format('select public.common_connections(%L)', ann)) = none and pg_temp.pp_run(ann, 'select public.common_connections(null)') = none
       and pg_temp.pp_run(ann, 'select public.common_connections(gen_random_uuid())') = none
    then ok := ok + 1; else problems := problems || '5 nobody in common, yourself, or no such person'::text; end if;
    got := concat_ws(' | ',
      pg_temp.pp_after(format('insert into private.account_holds (member, email) values (%L, ''zz1052.kit@example.test'')', kit), ann, format(q, jo, 5)),
      pg_temp.pp_after(format('insert into private.person_blocks (blocker, blocked) values (%L, %L)', kit, ann), ann, format(q, jo, 5)),
      pg_temp.pp_after(format('insert into private.person_blocks (blocker, blocked) values (%L, %L)', ann, kit), ann, format(q, jo, 5)),
      pg_temp.pp_after(format('insert into private.person_blocks (blocker, blocked, ended_at) values (%L, %L, now())', kit, ann), ann, format(q, jo, 5)),
      pg_temp.pp_after(format('update public.profiles set deleting_at = now() where id = %L', kit), ann, format(q, jo, 5)));
    if got = '1: Fra | 1: Fra | 1: Fra | 2: Fra Kit | 1: Fra' then ok := ok + 1; else problems := problems || ('5 on hold, blocked, leaving: ' || got); end if;
    -- about someone who blocked the reader, or is on hold: the same answer
    got := concat_ws(' | ', pg_temp.pp_after(format('insert into private.person_blocks (blocker, blocked) values (%L, %L)', jo, ann), ann, format(q, jo, 5)),
      pg_temp.pp_after(format('insert into private.account_holds (member, email) values (%L, ''zz1052.jo@example.test'')', jo), ann, format(q, jo, 5)),
      pg_temp.pp_after(format('insert into private.account_holds (member, email) values (%L, ''zz1052.ben@example.test'')', ben), ann, format(q, ben, 5)));
    if got = '2: Fra Kit | 2: Fra Kit | 2: Fra Kit' then ok := ok + 1; else problems := problems || ('5 a block or a hold shows: ' || got); end if;
    if pg_temp.pp_after(format('update public.profiles set deleting_at = now() where id = %L', jo), ann, format(q, jo, 5)) = '0: nobody' then ok := ok + 1; else problems := problems || '5 about someone leaving'::text; end if;
  exception when others then reset role; problems := problems || ('5 stopped: ' || sqlerrm); end;

  -- 6. other roles: a connection reads them, and whoever sees the person in full; a name only, none
  begin
    foreach got in array array['Zz1052 Tour manager', 'Zz1052 Promoter'] loop
      perform pg_temp.pp_run(ben, format('select public.role_other_add(p_words => %L)', got)); perform pg_temp.pp_run(lou, format('select public.role_other_add(p_words => %L)', got));
    end loop;
    perform pg_temp.pp_run(ben, 'select public.role_other_add(p_role => md5(''industry_role:Music producer'')::uuid)');
    q := 'select coalesce(string_agg(x ->> ''name'', '', '' order by n), ''none'') from jsonb_array_elements(public.other_roles_of(%L)) with ordinality t (x, n)';
    got := concat_ws(' | ', pg_temp.pp_run(ann, format(q, ben)), pg_temp.pp_run(xan, format(q, lou)), pg_temp.pp_run(xan, format(q, ben)), pg_temp.pp_run(jo, format(q, ben)), pg_temp.pp_run(ann, format(q, fra)));
    want := 'Zz1052 Tour manager, Zz1052 Promoter, Music producer | Zz1052 Tour manager, Zz1052 Promoter | none | none | none';
    if got = want then ok := ok + 1; else problems := problems || ('6 other roles: ' || got); end if;
    if pg_temp.pp_run(ann, format('select (x -> 2 -> ''names'') ?& array[''en'', ''ja'', ''es-419''] and x -> 0 -> ''names'' = ''null'' and not x -> 0 ? ''id'' from public.other_roles_of(%L) x', ben)) = 'true'
    then ok := ok + 1; else problems := problems || '6 the three names of a listed one, or an id'::text; end if;
    got := concat_ws(' | ', pg_temp.pp_after(format('insert into private.account_holds (member, email) values (%L, ''zz1052.ben@example.test'')', ben), ann, format(q, ben)),
      pg_temp.pp_after(format('update public.profiles set deleting_at = now() where id = %L', ben), ann, format(q, ben)));
    if got = 'none | none' then ok := ok + 1; else problems := problems || ('6 on hold or leaving: ' || got); end if;
  exception when others then reset role; problems := problems || ('6 stopped: ' || sqlerrm); end;

  -- 7. events both were checked in at
  begin
    insert into public.events (host_id, business_id, title, starts_at, timezone, visibility)
      select fra, (select id from public.businesses where created_by = fra), 'Zz1052 ' || t, now() + d, 'Pacific/Auckland', v from (values ('both', interval '-9 days', 'members'), ('names off', interval '-8 days', 'members'), ('one stayed home', interval '-7 days', 'members'),
        ('maybe', interval '-6 days', 'members'), ('still to come', interval '5 days', 'members'), ('hidden', interval '-5 days', 'hidden')) x (t, d, v);
    e_both := (select id from public.events where title = 'Zz1052 both' and host_id = fra);
    e_hid := (select id from public.events where title = 'Zz1052 hidden' and host_id = fra);
    insert into public.rsvps (event_id, profile_id, status, visibility, checked_in_at)
      select e.id, w, case when e.title = 'Zz1052 maybe' and w = ben then 'maybe' else 'going' end,
        case when e.title = 'Zz1052 names off' then 'anonymous' else 'public' end,
        case when not (e.title = 'Zz1052 one stayed home' and w = ben) then now() end
      from public.events e, unnest(array[ann, ben, jo]) w where e.host_id = fra and e.title like 'Zz1052 %';
    q := 'select coalesce(string_agg(title, '', '' order by n), ''none'') from public.events_together(%L) with ordinality t (id, title, starts_at, n)';
    -- one name off, the other's, both: the same
    got := concat_ws(' | ', pg_temp.pp_run(ann, format(q, ben)), pg_temp.pp_run(ben, format(q, ann)),
      pg_temp.pp_after(format('update public.rsvps set visibility = ''public'' where profile_id = %L', ann), ann, format(q, ben)),
      pg_temp.pp_after(format('update public.rsvps set visibility = ''public'' where profile_id = %L', ben), ann, format(q, ben)));
    want := 'Zz1052 hidden, Zz1052 maybe, Zz1052 names off, Zz1052 both';
    if got = concat_ws(' | ', want, want, want, want) then ok := ok + 1; else problems := problems || ('7 both checked in: ' || got); end if;
    -- both said Going, and one or neither was checked in
    got := concat_ws(' | ', pg_temp.pp_after(format('update public.rsvps set checked_in_at = null where event_id = %L and profile_id = %L', e_both, ann), ann, format(q, ben)),
      pg_temp.pp_after(format('update public.rsvps set checked_in_at = null where event_id = %L', e_both), ann, format(q, ben)));
    want := 'Zz1052 hidden, Zz1052 maybe, Zz1052 names off';
    if got = want || ' | ' || want then ok := ok + 1; else problems := problems || ('7 said Going only: ' || got); end if;
    if pg_temp.pp_run(ann, format(q, jo)) = 'none' and pg_temp.pp_run(xan, format(q, ben)) = 'none'
       and pg_temp.pp_after(format('delete from public.connections where %L in (requester, addressee) and %L in (requester, addressee)', ann, ben), ann, format(q, ben)) = 'none'
    then ok := ok + 1; else problems := problems || '7 not connected'::text; end if;
    -- a hidden event the reader can no longer see isn't named; one the reader can see is
    got := pg_temp.pp_after(format('update public.rsvps set status = ''not_going'' where event_id = %L and profile_id = %L', e_hid, ann), ann, format(q, ben));
    if got = 'Zz1052 maybe, Zz1052 names off, Zz1052 both' then ok := ok + 1; else problems := problems || ('7 a hidden event: ' || got); end if;
    -- a hold changes nothing, and a block ends the connection
    want := pg_temp.pp_run(ann, format(q, ben));
    if pg_temp.pp_after(format('insert into private.account_holds (member, email) values (%L, ''zz1052.ben@example.test'')', ben), ann, format(q, ben)) = want
       and pg_temp.pp_after(format('select pg_temp.pp_run(%L, ''select public.member_block(''''%s'''')'')', ben, ann), ann, format(q, ben)) = 'none'
    then ok := ok + 1; else problems := problems || '7 a hold or a block'::text; end if;
  exception when others then reset role; problems := problems || ('7 stopped: ' || sqlerrm); end;

  -- 8. a stranger calls none of them
  begin
    got := '';
    foreach q in array array['boards_together', 'other_roles_of', 'common_connections', 'events_together'] loop
      got := got || pg_temp.pp_run(null, format('select count(*) from public.%s(%L)', q, ben)) || ' ' || has_function_privilege('authenticated', 'public.' || q || case when q = 'common_connections' then '(uuid,int)' else '(uuid)' end, 'execute') || ' ';
    end loop;
    if got = 'ERR 42501 true ERR 42501 true ERR 42501 true ERR 42501 true ' then ok := ok + 1; else problems := problems || ('8 who may call: ' || got); end if;
  exception when others then reset role; problems := problems || ('8 stopped: ' || sqlerrm); end;

-- migration again

  -- 9. what goes and what stays. A typed-in contact deleted takes its Ext ID, search text too. Ben's account goes: Ann
  -- keeps hers for him. Then Ann's: all of hers go, and the contact her business still has keeps the name and no Ext ID
  begin
    insert into public.offline_contacts (owner, name, ext_id) values (ann, 'Zz1052 Eli', 'Zz1052exteli') returning id into oc2;
    n := (select count(*) from private.search_text where txt like '%zz1052exteli%');
    got := pg_temp.pp_write(ann, format('delete from public.offline_contacts where id = %L', oc2));
    if n = 1 and got = '1' and not exists (select 1 from private.search_text where txt like '%zz1052exteli%') then ok := ok + 1; else problems := problems || ('9 a typed-in contact deleted: ' || got); end if;
    delete from auth.users where id = ben;
    if pg_temp.pp_run(ann, format('select ext_id from public.contact_notes where contact = %L', ben)) = 'Zz1052extben' and (select deleted_at is not null from public.profiles where id = ben)
       and pg_temp.pp_run(ann, format('select public.common_connections(%L)', ben)) = none and pg_temp.pp_run(ann, format('select count(*) from public.boards_together(%L)', ben)) = '0'
       and pg_temp.pp_run(ann, format('select public.other_roles_of(%L)', ben)) = '[]'
    then ok := ok + 1; else problems := problems || '9 the other''s account goes'::text; end if;
    delete from auth.users where id = ann;
    if not exists (select 1 from public.contact_notes where owner = ann) and not exists (select 1 from private.search_text where txt like '%zz1052ext%')
       and exists (select 1 from public.offline_contacts where id = oc and name = 'Zz1052 Dana' and ext_id is null and company is null)
       and (select count(*) from private.former_member_rules where (tbl, col, action) in (('public.contact_notes', 'owner', 'delete'), ('public.contact_notes', 'contact', 'keep'), ('public.offline_contacts', 'owner', 'special')) and why like '%Ext ID%') = 3
    then ok := ok + 1; else problems := problems || '9 her own account goes'::text; end if;
  exception when others then reset role; problems := problems || ('9 stopped: ' || sqlerrm); end;
