-- Checks for the first_days_write_grants migration (ticket 47): on the first days' tables members write only the
-- columns the app sends.
-- People (all through pg_temp.test_member): Ann runs Zz47 Ann Records and has an event there; Ben is a member she's
-- connected to; Cat is a member who hasn't saved her private details yet.
-- Covered: the grants themselves (column lists, no table-wide write, nothing for strangers, none of TRUNCATE,
-- REFERENCES, TRIGGER or MAINTAIN); every write the app makes on these tables, for real, as the member; a write the
-- app never makes refused on each of the eight tables; the migration run a second time.
-- Connections: members' direct writes went in connections_no_direct_writes (ticket 43's second half). Where that
-- migration is there (the door function is gone), the connections lines expect no write and the main writes are
-- refused (check 4); on a database from before it, they expect the narrowed grants and check 4 adds to skipped.
-- Later columns: the birthday switch (birthday_switch, new-look 104) is one more column the app writes; expected only where
-- it is. The Ext ID (person_page, new-look 105 part 2) is one more on contact_notes and on offline_contacts, the same way.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: gone boolean; bday boolean; ext boolean; ann uuid; ben uuid; cat uuid; bz uuid; ev uuid; le uuid; oc uuid; mt uuid; cn uuid; n int; r record; got text; want text; cl_ann text; cl_ben text; cl_cat text;

  perform set_config('request.jwt.claims', '{}', true);
  ann := pg_temp.test_member('zz47.ann', 'Ann', p_business => 'Zz47 Ann Records');
  ben := pg_temp.test_member('zz47.ben', 'Ben');
  cat := pg_temp.test_member('zz47.cat', 'Cat');
  cl_ann := json_build_object('sub', ann, 'role', 'authenticated')::text;
  cl_ben := json_build_object('sub', ben, 'role', 'authenticated')::text;
  cl_cat := json_build_object('sub', cat, 'role', 'authenticated')::text;
  gone := to_regprocedure('private.connections_member_door()') is null;   -- connections_no_direct_writes is there
  bday := exists (select 1 from pg_attribute where attrelid = 'public.profile_private'::regclass and attname = 'birthday_shown' and not attisdropped);
  ext := exists (select 1 from pg_attribute where attrelid = 'public.contact_notes'::regclass and attname = 'ext_id' and not attisdropped);
  select business_id into bz from public.business_members where profile_id = ann;
  insert into public.events (host_id, business_id, title, starts_at, timezone) values (ann, bz, 'Zz47 night', now() + interval '5 days', 'UTC') returning id into ev;
  insert into public.connections (requester, addressee, status, source, accepted_at) values (ann, ben, 'accepted', 'app', now());
  insert into public.business_members (business_id, profile_id, role) values (bz, ben, 'team');   -- as after an accepted request
  delete from public.profile_private where id = cat;   -- Cat as before the Settings switch saves her first row

  -- 1. the grants: by column, exactly the app's lists; no table-wide write for members; nothing for strangers
  begin
    for r in select * from (values
        ('contact_notes', 'INSERT', 'contact,how_met,note,owner'), ('contact_notes', 'UPDATE', 'contact,how_met,note,owner'),
        ('event_organizers', 'INSERT', 'event_id,profile_id'), ('event_organizers', 'UPDATE', ''),
        ('met_at', 'INSERT', 'event_id,log_event_id,member_id,offline_id,owner'), ('met_at', 'UPDATE', ''),
        ('my_log_events', 'INSERT', 'happened_on,name,place'), ('my_log_events', 'UPDATE', 'happened_on,name,notes,place'),
        ('offline_contacts', 'INSERT', 'company,email,links,name,notes,roles'), ('offline_contacts', 'UPDATE', 'company,email,links,name,notes,roles'),
        ('profile_private', 'INSERT', 'birth_day,birth_month,business_lists,card_shows,channels,id'),
        ('profile_private', 'UPDATE', 'birth_day,birth_month,board_digest,business_lists,card_shows,channels,id'),
        ('business_members', 'INSERT', ''), ('business_members', 'UPDATE', 'role'),
        ('connections', 'INSERT', 'addressee,requester,source'), ('connections', 'UPDATE', 'accepted_at,status')) v(t, op, cols) loop
      select coalesce(string_agg(column_name, ',' order by column_name), '') into got from information_schema.column_privileges
      where table_schema = 'public' and table_name = r.t and grantee = 'authenticated' and privilege_type = r.op;
      want := case when r.t = 'connections' and gone then ''
        when r.t = 'profile_private' and bday then replace(r.cols, 'birth_month,', 'birth_month,birthday_shown,')
        when r.t = 'contact_notes' and ext then replace(r.cols, 'contact,', 'contact,ext_id,')
        when r.t = 'offline_contacts' and ext then replace(r.cols, 'email,', 'email,ext_id,') else r.cols end;
      if got = want then ok := ok + 1; else problems := problems || (r.t || ' ' || r.op || ' is (' || got || '), not (' || want || ')'); end if;
    end loop;
    select string_agg(table_name || ' ' || grantee || ' ' || privilege_type, ', ') into got from information_schema.role_table_grants
    where table_schema = 'public' and grantee in ('anon', 'authenticated', 'PUBLIC')
      and table_name in ('contact_notes', 'event_organizers', 'met_at', 'my_log_events', 'offline_contacts', 'profile_private', 'business_members', 'connections')
      and (privilege_type in ('INSERT', 'UPDATE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN') or grantee <> 'authenticated'
           or (privilege_type = 'DELETE' and table_name not in ('met_at', 'my_log_events', 'offline_contacts', 'connections'))
           or (privilege_type = 'DELETE' and table_name = 'connections' and gone));
    if got is null then ok := ok + 1; else problems := problems || ('table-wide or strangers'' grants left: ' || got); end if;
    select string_agg(distinct table_name || ' ' || grantee || ' ' || privilege_type, ', ') into got from information_schema.column_privileges
    where table_schema = 'public' and grantee in ('anon', 'PUBLIC')
      and table_name in ('contact_notes', 'event_organizers', 'met_at', 'my_log_events', 'offline_contacts', 'profile_private', 'business_members', 'connections');
    if got is null then ok := ok + 1; else problems := problems || ('strangers hold column grants: ' || got); end if;
  exception when others then problems := problems || ('the grants: ' || sqlerrm); end;
  reset role;

  -- 2. every write the app makes on these tables (main and this branch), with the columns it sends, as the member
  begin
    for r in select * from (values
      ('upsert contact_notes (first)', cl_ann, format('insert into public.contact_notes (owner, contact, how_met) values (%L, %L, %L) on conflict (owner, contact) do update set owner = excluded.owner, contact = excluded.contact, how_met = excluded.how_met', ann, ben, 'At Zz47')),
      ('upsert contact_notes (again)', cl_ann, format('insert into public.contact_notes (owner, contact, how_met) values (%L, %L, %L) on conflict (owner, contact) do update set owner = excluded.owner, contact = excluded.contact, how_met = excluded.how_met', ann, ben, 'At Zz47, again')),
      ('insert event_organizers', cl_ann, format('insert into public.event_organizers (event_id, profile_id) values (%L, %L)', ev, ben)),
      ('insert my_log_events', cl_ann, format('insert into public.my_log_events (name, happened_on, place) values (%L, current_date, null)', 'Zz47 dinner')),
      ('update my_log_events', cl_ann, format('update public.my_log_events set name = %L, happened_on = current_date, place = %L, notes = null where owner = %L', 'Zz47 dinner out', 'Lima', ann)),
      ('insert offline_contacts (met-at picker)', cl_ann, format('insert into public.offline_contacts (name, company) values (%L, null)', 'Zz47 Quick')),
      ('insert offline_contacts (form)', cl_ann, format('insert into public.offline_contacts (name, company, roles, email, links) values (%L, null, null, null, %L)', 'Zz47 Guest', '[]')),
      ('update offline_contacts', cl_ann, format('update public.offline_contacts set name = name, company = %L, roles = null, email = null, links = %L where owner = %L', 'Zz47 Co', '[]', ann)),
      ('insert met_at (event, member)', cl_ann, format('insert into public.met_at (owner, event_id, member_id) values (%L, %L, %L)', ann, ev, ben)),
      ('insert met_at (log, contact)', cl_ann, format('insert into public.met_at (owner, log_event_id, offline_id) select %L, l.id, o.id from public.my_log_events l, public.offline_contacts o where l.owner = %L and o.owner = %L limit 1', ann, ann, ann)),
      ('delete met_at', cl_ann, format('delete from public.met_at where owner = %L and event_id is not null', ann)),
      ('upsert profile_private (card shows)', cl_ann, format('insert into public.profile_private (id, card_shows) values (%L, %L) on conflict (id) do update set id = excluded.id, card_shows = excluded.card_shows', ann, '{"email":false,"work_email":false,"channels":true}')),
      ('upsert profile_private (profile form)', cl_ann, format('insert into public.profile_private (id, channels, card_shows, birth_day, birth_month) values (%L, %L, %L, 3, 4) on conflict (id) do update set id = excluded.id, channels = excluded.channels, card_shows = excluded.card_shows, birth_day = excluded.birth_day, birth_month = excluded.birth_month', ann, '{}', '{"email":false,"work_email":false,"channels":true}')),
      ('update profile_private (business lists switch)', cl_ann, format('update public.profile_private set business_lists = false where id = %L', ann)),
      ('update profile_private (board digest)', cl_ann, format('update public.profile_private set board_digest = false where id = %L', ann)),
      ('insert profile_private (business lists switch, first row)', cl_cat, format('insert into public.profile_private (id, business_lists) values (%L, false)', cat)),
      ('update business_members (role)', cl_ann, format('update public.business_members set role = %L where business_id = %L and profile_id = %L', 'admin', bz, ben)),
      ('insert connections (main)', cl_ann, format('insert into public.connections (requester, addressee, source) values (%L, %L, %L)', ann, cat, 'app')),
      ('update connections (main)', cl_cat, format('update public.connections set status = %L, accepted_at = now() where requester = %L and addressee = %L', 'accepted', ann, cat)),
      ('delete connections (main)', cl_ann, format('delete from public.connections where requester = %L and addressee = %L', ann, cat)),
      ('delete my_log_events', cl_ann, format('delete from public.my_log_events where owner = %L', ann)),
      ('delete offline_contacts', cl_ann, format('delete from public.offline_contacts where owner = %L and name = %L', ann, 'Zz47 Quick'))) v(nm, cl, q)
      where not (gone and v.nm like '% connections (main)') loop   -- refused once connections_no_direct_writes is there: check 4
      begin
        perform set_config('request.jwt.claims', r.cl, true); set local role authenticated;
        execute r.q; get diagnostics n = row_count;
        reset role;
        if n >= 1 then ok := ok + 1; else problems := problems || (r.nm || ': no row'); end if;
      exception when others then problems := problems || (r.nm || ': ' || sqlerrm); end;
      reset role;
    end loop;
  exception when others then problems := problems || ('the app''s writes: ' || sqlerrm); end;
  reset role;

  -- 3. "can't": a write the app never makes, one or more per table, is refused (insufficient privilege)
  begin
    perform set_config('request.jwt.claims', '{}', true);
    insert into public.my_log_events (owner, name, happened_on) values (ann, 'Zz47 kept', current_date) returning id into le;
    insert into public.offline_contacts (owner, name) values (ann, 'Zz47 Kept') returning id into oc;
    insert into public.met_at (owner, member_id, log_event_id) values (ann, ben, le) returning id into mt;
    for r in select * from (values
      ('backdate a note', cl_ann, format('update public.contact_notes set updated_at = %L where owner = %L', '2015-01-01', ann)),
      ('delete a note row', cl_ann, format('delete from public.contact_notes where owner = %L', ann)),
      ('add an organizer in someone else''s name', cl_ann, format('insert into public.event_organizers (event_id, profile_id, added_by, added_at) values (%L, %L, %L, %L)', ev, cat, ben, '2015-01-01')),
      ('remove an organizer', cl_ann, format('delete from public.event_organizers where event_id = %L', ev)),
      ('mark a met-at as scanned', cl_ann, format('insert into public.met_at (owner, member_id, log_event_id, source) values (%L, %L, %L, %L)', ann, cat, le, 'scan')),
      ('change a met-at', cl_ann, format('update public.met_at set source = %L where id = %L', 'scan', mt)),
      ('backdate a log event', cl_ann, format('insert into public.my_log_events (name, happened_on, created_at) values (%L, current_date, %L)', 'Zz47 old', '2015-01-01')),
      ('backdate a log event you have', cl_ann, format('update public.my_log_events set created_at = %L where id = %L', '2015-01-01', le)),
      ('backdate a contact', cl_ann, format('insert into public.offline_contacts (name, created_at) values (%L, %L)', 'Zz47 Old', '2015-01-01')),
      ('backdate a contact you have', cl_ann, format('update public.offline_contacts set created_at = %L where id = %L', '2015-01-01', oc)),
      ('set your own work email straight', cl_ann, format('update public.profile_private set work_email = %L where id = %L', 'zz47@example.test', ann)),
      ('set your own snooze or time straight', cl_ann, format('update public.profile_private set emails_snoozed_until = now() + interval %L, updated_at = %L where id = %L', '1 day', '2015-01-01', ann)),
      ('put someone on a team', cl_ann, format('insert into public.business_members (business_id, profile_id, role) values (%L, %L, %L)', bz, cat, 'team')),
      ('backdate a team place', cl_ann, format('update public.business_members set added_at = %L where business_id = %L', '2015-01-01', bz)),
      ('write a connection''s event or time', cl_ann, format('insert into public.connections (requester, addressee, source, event_id, created_at) values (%L, %L, %L, %L, %L)', ann, cat, 'event', ev, '2015-01-01'))) v(nm, cl, q) loop
      begin
        n := null;
        perform set_config('request.jwt.claims', r.cl, true); set local role authenticated;
        begin execute r.q; get diagnostics n = row_count;
        exception when insufficient_privilege then n := -1; end;
        reset role;
        if n = -1 then ok := ok + 1; else problems := problems || ('can''t ' || r.nm || ': went through (' || n || ' rows)'); end if;
      exception when others then problems := problems || ('can''t ' || r.nm || ': the check broke: ' || sqlerrm); end;
      reset role;
    end loop;
  exception when others then problems := problems || ('the can''t list: ' || sqlerrm); end;
  reset role;

  -- 4. connections: no direct write for members once connections_no_direct_writes is there (ticket 43's second half):
  --    the three writes the app on main used to make are each refused
  begin
    if not gone then
      skipped := skipped || 'connections: members still hold direct writes (connections_no_direct_writes isn''t here)'::text;
    else
      perform set_config('request.jwt.claims', '{}', true);
      insert into public.connections (requester, addressee, source) values (ann, cat, 'app');
      for r in select * from (values
        ('insert', cl_ann, format('insert into public.connections (requester, addressee, source) values (%L, %L, %L)', cat, ben, 'app')),
        ('update', cl_cat, format('update public.connections set status = %L, accepted_at = now() where requester = %L and addressee = %L', 'accepted', ann, cat)),
        ('delete', cl_ann, format('delete from public.connections where requester = %L and addressee = %L', ann, cat))) v(nm, cl, q) loop
        begin
          n := null;
          perform set_config('request.jwt.claims', r.cl, true); set local role authenticated;
          begin execute r.q; get diagnostics n = row_count;
          exception when insufficient_privilege then n := -1; end;
          reset role;
          if n = -1 then ok := ok + 1; else problems := problems || ('can''t ' || r.nm || ' connections directly: went through (' || n || ' rows)'); end if;
        exception when others then problems := problems || ('can''t ' || r.nm || ' connections directly: the check broke: ' || sqlerrm); end;
        reset role;
      end loop;
    end if;
  exception when others then problems := problems || ('connections, no direct write: ' || sqlerrm); end;
  reset role;

  -- 5. the migration again lands in the same place
  perform set_config('request.jwt.claims', '{}', true);
-- migration again
  begin
    select coalesce(string_agg(table_name || ':' || privilege_type || ':' || column_name, ',' order by table_name, privilege_type, column_name), '') into got
    from information_schema.column_privileges where table_schema = 'public' and grantee = 'authenticated' and privilege_type in ('INSERT', 'UPDATE')
      and table_name in ('contact_notes', 'event_organizers', 'met_at', 'my_log_events', 'offline_contacts', 'profile_private');
    if md5(got) = md5('contact_notes:INSERT:contact,' || case when ext then 'contact_notes:INSERT:ext_id,' else '' end || 'contact_notes:INSERT:how_met,contact_notes:INSERT:note,contact_notes:INSERT:owner,'
        || 'contact_notes:UPDATE:contact,' || case when ext then 'contact_notes:UPDATE:ext_id,' else '' end || 'contact_notes:UPDATE:how_met,contact_notes:UPDATE:note,contact_notes:UPDATE:owner,'
        || 'event_organizers:INSERT:event_id,event_organizers:INSERT:profile_id,'
        || 'met_at:INSERT:event_id,met_at:INSERT:log_event_id,met_at:INSERT:member_id,met_at:INSERT:offline_id,met_at:INSERT:owner,'
        || 'my_log_events:INSERT:happened_on,my_log_events:INSERT:name,my_log_events:INSERT:place,'
        || 'my_log_events:UPDATE:happened_on,my_log_events:UPDATE:name,my_log_events:UPDATE:notes,my_log_events:UPDATE:place,'
        || 'offline_contacts:INSERT:company,offline_contacts:INSERT:email,' || case when ext then 'offline_contacts:INSERT:ext_id,' else '' end || 'offline_contacts:INSERT:links,offline_contacts:INSERT:name,offline_contacts:INSERT:notes,offline_contacts:INSERT:roles,'
        || 'offline_contacts:UPDATE:company,offline_contacts:UPDATE:email,' || case when ext then 'offline_contacts:UPDATE:ext_id,' else '' end || 'offline_contacts:UPDATE:links,offline_contacts:UPDATE:name,offline_contacts:UPDATE:notes,offline_contacts:UPDATE:roles,'
        || 'profile_private:INSERT:birth_day,profile_private:INSERT:birth_month,' || case when bday then 'profile_private:INSERT:birthday_shown,' else '' end || 'profile_private:INSERT:business_lists,profile_private:INSERT:card_shows,profile_private:INSERT:channels,profile_private:INSERT:id,'
        || 'profile_private:UPDATE:birth_day,profile_private:UPDATE:birth_month,' || case when bday then 'profile_private:UPDATE:birthday_shown,' else '' end || 'profile_private:UPDATE:board_digest,profile_private:UPDATE:business_lists,profile_private:UPDATE:card_shows,profile_private:UPDATE:channels,profile_private:UPDATE:id')
    then ok := ok + 1; else problems := problems || ('after the migration again the grants differ: ' || got); end if;
  exception when others then problems := problems || ('the migration again: ' || sqlerrm); end;
