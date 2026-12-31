-- Checks for the roles_store migration (new look, ticket 103 part 4a): the list of roles, a member's main role, other roles
-- and role at each business, and that the store and the columns today's app writes say the same.
-- People (all through pg_temp.test_member): Ann, who sets roles, on nobody's team at first; Bob, another member; Cal, who
-- made Zzrs One and has a work email there; Dee, who deletes her account. From before the migration: Eve, with a role of
-- every shape on her work emails and teams, at businesses Fay made; Gil and Hal, for the profile's own words.
-- The migration is run again inside the suite, on a database that has it: it adds only what isn't there, and the old rows
-- are written with the tables' triggers off, so they are the same rows either way.
-- Every check catches its own error, so run without the migration it lists what fails instead of stopping.
-- declare: ann uuid; bob uuid; cal uuid; dee uuid; cl_ann text; cl_bob text; cl_cal text; cl_dee text; one uuid; two uuid; three uuid; w1 uuid; w2 uuid; w3 uuid; wc uuid; a_r uuid; prod uuid; sup uuid; o1 uuid; o2 uuid; j jsonb; j2 jsonb; got text; n int; r record; eve uuid; fay uuid; gil uuid; hal uuid;

-- before:
  perform set_config('request.jwt.claims', '{}', true);
  eve := pg_temp.test_member('zzrs.eve', 'Eve');
  fay := pg_temp.test_member('zzrs.fay', 'Fay');
  gil := pg_temp.test_member('zzrs.gil', 'Gil');
  hal := pg_temp.test_member('zzrs.hal', 'Hal');
  -- one line a work email or a team place: biz names the business, none for no page. on_mail and on_team: which it is;
  -- title is the work email's role, team the team's words
  create temp table zzrs_shape (label text primary key, biz text, typed text, on_mail boolean, title text, on_team boolean, team text);
  insert into zzrs_shape values
    ('same 1',            'A', null, true, 'Booker', true, 'Booker'),          -- two work emails that agree, and the team
    ('same 2',            'A', null, true, 'Booker', false, null),
    ('differ 1',          'B', null, true, 'Agent', true, 'From the invite'),  -- two that don't, and words from an invite
    ('differ 2',          'B', null, true, 'Manager', false, null),
    ('empty, team words', 'C', null, true, null, true, 'Team words'),          -- the one that shows something else after
    ('one of two empty 1', 'D', null, true, 'Curator', true, null),
    ('one of two empty 2', 'D', null, true, null, false, null),                -- its card takes the other's role: Eve's own there
    ('listed',            'E', null, true, 'Music producer', true, 'Music producer'),
    ('other capitals',    'F', null, true, 'music PRODUCER', true, 'MUSIC producer'),
    ('all empty',         'G', null, true, null, true, null),
    ('blank ends',        'H', null, true, '  Scout ', true, ' Scout'),
    ('team only',         'I', null, false, null, true, 'Only on the team'),
    ('not on the team',   'J', null, true, 'Adviser', false, null),
    ('empty, no team',    'K', null, true, null, false, null),
    ('typed business',    null, 'Zzrs Typed', true, 'Freelance', false, null),
    ('typed, empty',      null, 'Zzrs Typed too', true, null, false, null),
    ('no business',       null, null, true, 'Loose', false, null);
  create temp table zzrs_biz as select b.biz, gen_random_uuid() as id from (select distinct s.biz from zzrs_shape s where s.biz is not null) b;
  insert into public.businesses (id, name, handle, created_by) select b.id, 'Zzrs Old ' || b.biz, 'zzrsold' || lower(b.biz) || substr(md5(random()::text), 1, 8), fay from zzrs_biz b;
  create temp table zzrs_mail as select s.label, gen_random_uuid() as id, row_number() over (order by s.label)::int as pos from zzrs_shape s where s.on_mail;
  insert into public.work_emails (id, profile_id, email, business_id, business_typed, position, confirmed_at, confirmed_how)
    select m.id, eve, 'zzrs.old' || m.pos || '@work.example.test', b.id, s.typed, m.pos, now(), 'link'
    from zzrs_mail m join zzrs_shape s on s.label = m.label left join zzrs_biz b on b.biz = s.biz;
  insert into public.business_members (business_id, profile_id, role) select b.id, eve, 'team' from zzrs_shape s join zzrs_biz b on b.biz = s.biz where s.on_team;
  alter table public.work_emails disable trigger user;
  alter table public.business_members disable trigger user;
  alter table public.profiles disable trigger user;
  update public.work_emails w set title = s.title from zzrs_mail m join zzrs_shape s on s.label = m.label where w.id = m.id;
  update public.business_members t set title = s.team from zzrs_shape s join zzrs_biz b on b.biz = s.biz where s.on_team and t.business_id = b.id and t.profile_id = eve;
  update public.profiles p set roles = case p.id when eve then 'Music producer' when gil then 'tour MANAGER, Music artist ' end where p.id in (eve, gil, hal);
  alter table public.work_emails enable trigger user;
  alter table public.business_members enable trigger user;
  alter table public.profiles enable trigger user;
  -- every row that holds a role, everyone's, without the two columns the migration adds; and all that Eve's, Gil's and Hal's
  -- cards and pages show, read as Fay
  execute $f$
  create function pg_temp.rs_rows() returns table (k text, v jsonb) language sql volatile as $q$
    select 'profile ' || p.id, to_jsonb(p) - 'role_id' from public.profiles p
    union all select 'work email ' || w.id, to_jsonb(w) - 'role_id' from public.work_emails w
    union all select 'team place ' || m.business_id || ' ' || m.profile_id, to_jsonb(m) - 'role_id' - 'title_own' from public.business_members m $q$ $f$;
  execute $f$
  create function pg_temp.rs_shown(who uuid[]) returns table (k text, v jsonb) language sql volatile as $q$
    select 'card: ' || coalesce((select m.label from zzrs_mail m where m.id = c.work_email_id), 'personal ' || c.profile_id), private.card_json(c)
    from public.cards c where c.profile_id = any (who)
    union all select 'page: ' || (select m.label from zzrs_mail m where m.id = x.id), to_jsonb(x) from unnest(who) w(id), public.member_work(w.id) x $q$ $f$;
  perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true);
  create temp table zzrs_rows as select * from pg_temp.rs_rows();
  create temp table zzrs_shown as select * from pg_temp.rs_shown(array[eve, gil, hal]);
  perform set_config('request.jwt.claims', '{}', true);
-- end before

  perform set_config('request.jwt.claims', '{}', true);

  -- 0. the migration changes no stored role, and only what an empty work email shows
  begin
    -- there is something to compare: 16 cards of Eve's work emails and 3 personal ones, 16 lines on her page
    if (select count(*) from zzrs_mail) = 16 and (select count(*) from zzrs_shown where k like 'card: %') = 19 and (select count(*) from zzrs_shown where k like 'page: %') = 16
       and (select count(*) from zzrs_rows where k like 'team place %' || eve) = 9
    then ok := ok + 1; else problems := problems || '0 the old rows are not all there'::text; end if;
    -- (how many, and of which table: these are everyone's rows, so no words and no ids)
    select string_agg(x.what || ' ' || x.n, ', ' order by x.what) into got from (
    select regexp_replace(coalesce(a.k, b.k), ' [0-9a-f-]{36}.*$', '') as what, count(*) as n
    from pg_temp.rs_rows() a full join zzrs_rows b on b.k = a.k where a.v is distinct from b.v group by 1) x;
    if got is null then ok := ok + 1; else problems := problems || ('0 stored rows changed: ' || got); end if;
    -- what shows: the same, but for an empty work email at a business where Eve has a role: the team's words, or the role on
    -- her other work email there, where her main role (card) or nothing (page) showed
    perform set_config('request.jwt.claims', json_build_object('sub', fay, 'role', 'authenticated')::text, true);
    with want as (
      select b.k, case when e.words is null then b.v else b.v || jsonb_build_object(case when b.k like 'card: %' then 'roles' else 'title' end, e.words) end as v
      from zzrs_shown b left join (values ('empty, team words', 'Team words'), ('one of two empty 2', 'Curator')) e(label, words) on b.k in ('card: ' || e.label, 'page: ' || e.label))
    select string_agg(coalesce(a.k, w.k) || ' wanted ' || coalesce(w.v::text, 'none') || ', is ' || coalesce(a.v::text, 'none'), '; ' order by coalesce(a.k, w.k)) into got
    from pg_temp.rs_shown(array[eve, gil, hal]) a full join want w on w.k = a.k where a.v is distinct from w.v;
    perform set_config('request.jwt.claims', '{}', true);
    if got is null then ok := ok + 1; else problems := problems || ('0 what shows: ' || left(got, 1200)); end if;
    -- nothing is guessed about old words: a listed name typed before is still typed, and team words aren't marked Eve's
    if not exists (select 1 from public.profiles where id in (eve, gil, hal) and role_id is not null)
       and not exists (select 1 from public.work_emails where profile_id = eve and role_id is not null)
       and not exists (select 1 from public.business_members where profile_id = eve and (role_id is not null or title_own))
    then ok := ok + 1; else problems := problems || '0 old words were given a pick or an owner'::text; end if;
  exception when others then perform set_config('request.jwt.claims', '{}', true); problems := problems || ('0 stopped: ' || sqlerrm); end;

  -- rs_run runs one query as a member (or, with null claims, as a stranger) and gives its one value as text; rs_write one
  -- write, and gives the rows it changed. Either gives 'ERR <sqlstate>' when it is refused.
  execute $f$
  create function pg_temp.rs_run(cl text, q text, out res text) language plpgsql as $q$
  begin
    perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
    if cl is null then set local role anon; else set local role authenticated; end if;
    execute q into res;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  execute $f$
  create function pg_temp.rs_write(cl text, q text, out res text) language plpgsql as $q$
  declare k int;
  begin
    perform set_config('request.jwt.claims', coalesce(cl, '{"role":"anon"}'), true);
    if cl is null then set local role anon; else set local role authenticated; end if;
    execute q; get diagnostics k = row_count; res := k::text;
    reset role; perform set_config('request.jwt.claims', '{}', true);
  exception when others then
    reset role; perform set_config('request.jwt.claims', '{}', true);
    res := 'ERR ' || sqlstate;
  end $q$ $f$;
  -- a call's answer as jsonb, null when it was refused
  execute $f$
  create function pg_temp.rs_json(cl text, call text) returns jsonb language plpgsql as $q$
  declare x text := pg_temp.rs_run(cl, 'select (' || call || ')::text');
  begin if x like 'ERR%' then return null; end if; return x::jsonb; end $q$ $f$;
  -- the names of someone's other roles, in order
  execute $f$
  create function pg_temp.rs_others(j jsonb) returns text language sql as $q$
    select coalesce(string_agg(e ->> 'name', ', ' order by n), 'none') from jsonb_array_elements(j -> 'others') with ordinality x(e, n) $q$ $f$;
  -- the role at one business, from an answer
  execute $f$
  create function pg_temp.rs_at(j jsonb, biz uuid) returns text language sql as $q$
    select coalesce((select coalesce(e -> 'at' ->> 'name', 'no role') || case when (e ->> 'on_team')::boolean then ', team' else '' end
      from jsonb_array_elements(j -> 'businesses') e where e ->> 'id' = biz::text), 'not there') $q$ $f$;
  -- a work email added and confirmed through the app's calls: its id
  execute $f$
  create function pg_temp.rs_email(cl text, em text, biz uuid, role_ text) returns uuid language plpgsql as $q$
  declare rq uuid; tk uuid;
  begin
    rq := (pg_temp.rs_json(cl, format('public.work_email_add(%L, %L, %L)', em, biz, role_)) ->> 'id')::uuid;
    select m.token into tk from public.work_email_messages m where m.request_id = rq order by m.created_at desc limit 1;
    return (pg_temp.rs_json(cl, format('public.work_email_confirm(%L)', tk)) ->> 'id')::uuid;
  end $q$ $f$;
  -- what a work card says, opened by a stranger
  execute $f$
  create function pg_temp.rs_card(w uuid) returns text language plpgsql as $q$
  declare c record;
  begin
    select k.code, p.handle into c from public.cards k join public.profiles p on p.id = k.profile_id where k.work_email_id = w;
    return pg_temp.rs_json(null, format('public.open_card(%L, %L, null, null)', c.handle, c.code)) ->> 'roles';
  end $q$ $f$;

  ann := pg_temp.test_member('zzrs.ann', 'Ann', p_searchable => true);
  bob := pg_temp.test_member('zzrs.bob', 'Bob');
  cal := pg_temp.test_member('zzrs.cal', 'Cal', p_business => 'Zzrs One', p_work_email => true);
  dee := pg_temp.test_member('zzrs.dee', 'Dee', p_business => 'Zzrs Dee', p_work_email => true);
  cl_ann := json_build_object('sub', ann, 'role', 'authenticated')::text;
  cl_bob := json_build_object('sub', bob, 'role', 'authenticated')::text;
  cl_cal := json_build_object('sub', cal, 'role', 'authenticated')::text;
  cl_dee := json_build_object('sub', dee, 'role', 'authenticated')::text;
  select id into one from public.businesses where created_by = cal;
  insert into public.businesses (name, handle, created_by) values ('Zzrs Two', 'zzrstwo' || substr(md5(random()::text), 1, 8), cal) returning id into two;
  insert into public.businesses (name, handle, created_by) values ('Zzrs Three', 'zzrsthree' || substr(md5(random()::text), 1, 8), cal) returning id into three;
  select id into wc from public.work_emails where profile_id = cal;
  a_r := md5('industry_role:A&R')::uuid; prod := md5('industry_role:Music producer')::uuid; sup := md5('industry_role:Music supervisor')::uuid;

  -- 1. the list, and who may touch what
  begin
    if (select count(*) from public.industry_roles i where i.id = any (select md5('industry_role:' || x)::uuid from unnest(array['A&R', 'Artist manager',
          'Booking agent', 'Developer', 'DSP pitcher', 'Film / TV composer', 'Graphic designer', 'Label A&R', 'Label project manager', 'Mix engineer',
          'Music artist', 'Music producer', 'Music supervisor', 'Photographer', 'Playlister', 'Publicist', 'Publishing A&R', 'Publishing administrator',
          'Radio DJ', 'Radio programmer', 'Radio promoter', 'Session musician', 'Songwriter', 'Sync agent / creative', 'Talent agent', 'Topliner',
          'Venue promoter', 'Video director', 'Video editor', 'Video producer', 'Web designer']) x)) = 31
    then ok := ok + 1; else problems := problems || '1 the 31 roles'::text; end if;
    if pg_temp.rs_run(cl_bob, 'select name_en from public.industry_roles where name_ja = ''音楽プロデューサー''') is not distinct from (select name_en from public.industry_roles where id = prod)
       and pg_temp.rs_run(null, 'select count(*) from public.industry_roles') = 'ERR 42501'
       and pg_temp.rs_write(cl_bob, 'insert into public.industry_roles (name_en, name_ja, name_es) values (''Zz'', ''Zz'', ''Zz'')') = 'ERR 42501'
       and pg_temp.rs_write(cl_bob, 'update public.industry_roles set name_en = ''Zz'' where name_en = ''A&R''') = 'ERR 42501'
       and pg_temp.rs_write(cl_bob, 'delete from public.industry_roles where name_en = ''A&R''') = 'ERR 42501'
    then ok := ok + 1; else problems := problems || '1 who reads or writes the list'::text; end if;
    got := null;
    begin
      insert into public.industry_roles (name_en, name_ja, name_es) values ('  MUSIC   producer', 'Zz ja', 'Zz es');
      got := 'taken';
    exception when unique_violation then got := 'refused'; end;
    if got = 'refused' then ok := ok + 1; else problems := problems || '1 the same role twice on the list'::text; end if;
    if not exists (select 1 from (values ('private.member_other_roles'), ('private.role_offers_answered')) t(t), (values ('anon'), ('authenticated')) a(a),
          (values ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE'), ('TRUNCATE'), ('REFERENCES'), ('TRIGGER')) p(p) where has_table_privilege(a, t, p))
       and not exists (select 1 from (values ('INSERT'), ('UPDATE')) p(p), (values ('public.profiles', 'role_id'), ('public.work_emails', 'role_id'),
          ('public.business_members', 'role_id'), ('public.business_members', 'title_own'), ('public.business_members', 'title')) c(t, c), (values ('anon'), ('authenticated')) a(a)
          where has_column_privilege(a, c.t, c.c, p))
       and has_column_privilege('authenticated', 'public.profiles', 'role_id', 'SELECT') and has_column_privilege('authenticated', 'public.work_emails', 'role_id', 'SELECT')
       and has_column_privilege('authenticated', 'public.business_members', 'role_id', 'SELECT') and not has_column_privilege('anon', 'public.profiles', 'role_id', 'SELECT')
    then ok := ok + 1; else problems := problems || '1 who reads or writes the store'::text; end if;
    select string_agg(p.oid::regprocedure::text, ', ') into got from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where (s.nspname = 'public' and p.proname in ('my_roles', 'role_main_set', 'role_other_add', 'role_other_remove', 'role_other_to_main', 'role_business_set', 'role_offer_answer')
           and (has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('authenticated', p.oid, 'execute') or not p.prosecdef))
       or (s.nspname = 'private' and p.proname in ('role_at', 'role_given', 'roles_caller', 'role_json', 'role_listed', 'role_key', 'role_words', 'profile_role_kept', 'profile_role_once',
             'work_email_role', 'work_email_role_spread', 'team_place_role', 'industry_role_renamed')
           and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute')));
    if got is null and to_regprocedure('public.my_roles()') is not null then ok := ok + 1; else problems := problems || ('1 who can run: ' || coalesce(got, 'nothing is there')); end if;
    if (select count(*) from private.former_member_rules where tbl in ('private.member_other_roles', 'private.role_offers_answered') and col = 'profile_id' and action = 'delete') = 2
    then ok := ok + 1; else problems := problems || '1 the deletion rules'::text; end if;
  exception when others then reset role; problems := problems || ('1 stopped: ' || sqlerrm); end;

  -- 2. the main role
  begin
    -- what was typed before is the main role, as typed
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if j -> 'main' = '{"role": null, "name": "Producer", "names": null}'::jsonb and j -> 'others' = '[]'::jsonb and j -> 'businesses' = '[]'::jsonb and j -> 'offer' = 'null'::jsonb
    then ok := ok + 1; else problems := problems || ('2 a typed role from before: ' || coalesce(j::text, 'nothing')); end if;
    -- from the list
    j := pg_temp.rs_json(cl_ann, format('public.role_main_set(p_role => %L)', sup));
    if j -> 'main' ->> 'role' = sup::text and j -> 'main' -> 'names' ->> 'ja' = 'ミュージックスーパーバイザー' and j -> 'main' -> 'names' ? 'es-419'
       and (select p.roles = i.name_en and p.role_id = sup from public.profiles p, public.industry_roles i where p.id = ann and i.id = sup)
    then ok := ok + 1; else problems := problems || ('2 a main role from the list: ' || coalesce(j::text, 'nothing')); end if;
    -- search and the card go by its words
    if pg_temp.rs_run(cl_bob, 'select public.directory_table(p_q => ''supervisor zzrs_ann'') -> ''rows''') like '%' || ann::text || '%'
       and pg_temp.rs_json(null, (select format('public.open_card(%L, %L, null, null)', p.handle, k.code) from public.profiles p join public.cards k on k.profile_id = p.id and k.kind = 'personal' where p.id = ann)) ->> 'roles'
           = (select name_en from public.industry_roles where id = sup)
    then ok := ok + 1; else problems := problems || '2 search or the card by the main role'::text; end if;
    -- today's forms: the same words again keep the pick, other words are a typed main role
    got := pg_temp.rs_write(cl_ann, format('update public.profiles set roles = roles, city = ''Quito'' where id = %L', ann));
    if got = '1' and pg_temp.rs_json(cl_ann, 'public.my_roles()') -> 'main' ->> 'role' = sup::text then ok := ok + 1; else problems := problems || ('2 a save that changes nothing lost the pick: ' || got); end if;
    got := pg_temp.rs_write(cl_ann, format('update public.profiles set roles = ''Tour manager'' where id = %L', ann));
    if got = '1' and pg_temp.rs_json(cl_ann, 'public.my_roles()') -> 'main' = '{"role": null, "name": "Tour manager", "names": null}'::jsonb
    then ok := ok + 1; else problems := problems || ('2 a save of the column: ' || got); end if;
    got := pg_temp.rs_write(cl_ann, format('update public.profiles set roles = null where id = %L', ann));
    if got = '1' and pg_temp.rs_json(cl_ann, 'public.my_roles()') -> 'main' = 'null'::jsonb then ok := ok + 1; else problems := problems || ('2 a column emptied: ' || got); end if;
    -- typed, with the ends taken off, and what is refused
    j := pg_temp.rs_json(cl_ann, 'public.role_main_set(p_words => ''  Biz builder '')');
    if j -> 'main' ->> 'name' = 'Biz builder' and (select roles = 'Biz builder' and role_id is null from public.profiles where id = ann)
    then ok := ok + 1; else problems := problems || ('2 a typed main role: ' || coalesce(j::text, 'nothing')); end if;
    if pg_temp.rs_run(cl_ann, 'select public.role_main_set()') = 'ERR 22023' and pg_temp.rs_run(cl_ann, 'select public.role_main_set(p_words => ''  '')') = 'ERR 22023'
       and pg_temp.rs_run(cl_ann, format('select public.role_main_set(%L, ''Both'')', sup)) = 'ERR 22023'
       and pg_temp.rs_run(cl_ann, format('select public.role_main_set(p_role => %L)', gen_random_uuid())) = 'ERR 22023'
       and pg_temp.rs_run(cl_ann, 'select public.role_main_set(p_words => repeat(''z'', 121))') = 'ERR 22001'
       and pg_temp.rs_run(null, 'select public.my_roles()') = 'ERR 42501' and pg_temp.rs_run(null, 'select public.role_main_set(p_words => ''Zz'')') = 'ERR 42501'
       and (select roles from public.profiles where id = ann) = 'Biz builder'
    then ok := ok + 1; else problems := problems || '2 what is refused'::text; end if;
  exception when others then reset role; problems := problems || ('2 stopped: ' || sqlerrm); end;

  -- 3. other roles
  begin
    j := pg_temp.rs_json(cl_ann, format('public.role_other_add(p_role => %L)', sup));
    j := pg_temp.rs_json(cl_ann, 'public.role_other_add(p_words => ''Tour manager'')');
    if pg_temp.rs_others(j) = 'Music supervisor, Tour manager' and j -> 'others' -> 0 ->> 'role' = sup::text and j -> 'others' -> 1 -> 'role' = 'null'::jsonb
    then ok := ok + 1; else problems := problems || ('3 adding: ' || coalesce(j::text, 'nothing')); end if;
    -- the same again, in other capitals, or the main role: nothing is added
    perform pg_temp.rs_json(cl_ann, 'public.role_other_add(p_words => ''tour  MANAGER'')');
    perform pg_temp.rs_json(cl_ann, 'public.role_other_add(p_words => ''biz builder'')');
    j := pg_temp.rs_json(cl_ann, format('public.role_other_add(p_role => %L)', sup));
    if pg_temp.rs_others(j) = 'Music supervisor, Tour manager' then ok := ok + 1; else problems := problems || ('3 the same one twice: ' || pg_temp.rs_others(j)); end if;
    -- make main: the two change places, the old main first; the same press again changes nothing
    o1 := (j -> 'others' -> 1 ->> 'id')::uuid; o2 := (j -> 'others' -> 0 ->> 'id')::uuid;
    j := pg_temp.rs_json(cl_ann, format('public.role_other_to_main(%L)', o1));
    j2 := pg_temp.rs_json(cl_ann, format('public.role_other_to_main(%L)', o1));
    if j -> 'main' ->> 'name' = 'Tour manager' and pg_temp.rs_others(j) = 'Biz builder, Music supervisor' and j = j2
       and (select roles from public.profiles where id = ann) = 'Tour manager'
    then ok := ok + 1; else problems := problems || ('3 make main: ' || coalesce(j::text, 'nothing')); end if;
    j := pg_temp.rs_json(cl_ann, format('public.role_other_to_main(%L)', o2));
    if j -> 'main' ->> 'role' = sup::text and pg_temp.rs_others(j) = 'Tour manager, Biz builder' and (select role_id from public.profiles where id = ann) = sup
    then ok := ok + 1; else problems := problems || ('3 make a listed one main: ' || coalesce(j::text, 'nothing')); end if;
    -- a column saved to one of the others: it is the main role, and no longer one of them
    perform pg_temp.rs_write(cl_ann, format('update public.profiles set roles = ''Biz builder'' where id = %L', ann));
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if j -> 'main' ->> 'name' = 'Biz builder' and pg_temp.rs_others(j) = 'Tour manager' then ok := ok + 1; else problems := problems || ('3 the main role among the others: ' || coalesce(j::text, 'nothing')); end if;
    -- nobody else's: Bob can't remove or use Ann's, and reads none
    o1 := (j -> 'others' -> 0 ->> 'id')::uuid;
    perform pg_temp.rs_json(cl_bob, format('public.role_other_remove(%L)', o1)); perform pg_temp.rs_json(cl_bob, format('public.role_other_to_main(%L)', o1));
    if pg_temp.rs_others(pg_temp.rs_json(cl_ann, 'public.my_roles()')) = 'Tour manager' and (select roles from public.profiles where id = bob) = 'Producer'
       and pg_temp.rs_run(cl_bob, 'select count(*) from private.member_other_roles') = 'ERR 42501' and pg_temp.rs_run(null, 'select count(*) from private.member_other_roles') = 'ERR 42501'
       and pg_temp.rs_run(null, format('select public.role_other_remove(%L)', o1)) = 'ERR 42501'
    then ok := ok + 1; else problems := problems || '3 someone else''s other roles'::text; end if;
    j := pg_temp.rs_json(cl_ann, format('public.role_other_remove(%L)', o1));
    if pg_temp.rs_others(j) = 'none' and j -> 'main' ->> 'name' = 'Biz builder' then ok := ok + 1; else problems := problems || ('3 removing: ' || coalesce(j::text, 'nothing')); end if;
  exception when others then reset role; problems := problems || ('3 stopped: ' || sqlerrm); end;

  -- 4. one role at each business
  begin
    -- Ann's first work email at Zzrs One brings its role
    w1 := pg_temp.rs_email(cl_ann, 'zzrs.ann1@work.example.test', one, 'Biz builder');
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if pg_temp.rs_at(j, one) = 'Biz builder' then ok := ok + 1; else problems := problems || ('4 the role a work email came with: ' || pg_temp.rs_at(j, one)); end if;
    -- an older request, asked for with Director, is confirmed: both say Biz builder
    w2 := pg_temp.rs_email(cl_ann, 'zzrs.ann2@work.example.test', one, 'Director');
    if (select title from public.work_emails where id = w2) = 'Biz builder' and pg_temp.rs_card(w1) = 'Biz builder' and pg_temp.rs_card(w2) = 'Biz builder'
    then ok := ok + 1; else problems := problems || ('4 a second address there: ' || coalesce((select title from public.work_emails where id = w2), 'none')); end if;
    -- changed on either, straight on the column, both change
    got := pg_temp.rs_write(cl_ann, format('update public.work_emails set title = ''Booker'', business_id = %L, position = 1 where id = %L', one, w2));
    if got = '1' and pg_temp.rs_card(w1) = 'Booker' and pg_temp.rs_card(w2) = 'Booker' then ok := ok + 1; else problems := problems || ('4 a change on one work email: ' || got); end if;
    -- joining the team brings it, whatever the invite said
    insert into public.business_members (business_id, profile_id, role, title) values (one, ann, 'team', 'Proposed');
    if (select title = 'Booker' and title_own from public.business_members where business_id = one and profile_id = ann) then ok := ok + 1; else problems := problems || '4 joining with a work email there'::text; end if;
    -- set on the roles page: every place says it, with its pick
    j := pg_temp.rs_json(cl_ann, format('public.role_business_set(%L, p_role => %L)', one, a_r));
    if pg_temp.rs_at(j, one) = 'A&R, team' and pg_temp.rs_card(w1) = 'A&R' and pg_temp.rs_card(w2) = 'A&R'
       and (select title = 'A&R' and role_id = a_r from public.business_members where business_id = one and profile_id = ann)
       and pg_temp.rs_run(cl_bob, format('select string_agg(distinct m.title, '','') from public.member_work(%L) m', ann)) = 'A&R'
       and (select count(*) from public.work_emails where profile_id = ann and role_id = a_r) = 2
    then ok := ok + 1; else problems := problems || ('4 set on the roles page: ' || pg_temp.rs_at(j, one)); end if;
    -- a form that sends the role unchanged keeps the pick; emptied there, it is empty everywhere
    perform pg_temp.rs_write(cl_ann, format('update public.work_emails set title = ''A&R'', business_id = %L, position = 0 where id = %L', one, w1));
    if (select count(*) from public.work_emails where profile_id = ann and role_id = a_r) = 2 then ok := ok + 1; else problems := problems || '4 a save that changes nothing lost the pick'::text; end if;
    perform pg_temp.rs_write(cl_ann, format('update public.work_emails set title = null where id = %L', w1));
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if pg_temp.rs_at(j, one) = 'no role, team' and pg_temp.rs_card(w2) = 'Biz builder' and (select title is null and role_id is null from public.business_members where business_id = one and profile_id = ann)
    then ok := ok + 1; else problems := problems || ('4 emptied on one: ' || pg_temp.rs_at(j, one)); end if;
    -- Cal, an admin there, and Bob can't write it
    if pg_temp.rs_write(cl_cal, format('update public.business_members set title = ''Zz'' where business_id = %L and profile_id = %L', one, ann)) = 'ERR 42501'
       and pg_temp.rs_write(cl_cal, format('update public.work_emails set title = ''Zz'' where id = %L', w1)) = '0'
       and pg_temp.rs_run(cl_bob, format('select public.role_business_set(%L, p_words => ''Zz'')', one)) = 'ERR 42501'
       and pg_temp.rs_run(null, format('select public.role_business_set(%L, p_words => ''Zz'')', one)) = 'ERR 42501'
    then ok := ok + 1; else problems := problems || '4 someone else writes it'::text; end if;
    perform pg_temp.rs_json(cl_cal, format('public.role_business_set(%L, p_words => ''Founder'')', one));
    if (select title from public.work_emails where id = wc) = 'Founder' and (select title is null from public.business_members where business_id = one and profile_id = ann)
    then ok := ok + 1; else problems := problems || '4 Cal''s own role touched Ann''s'::text; end if;
  exception when others then reset role; problems := problems || ('4 stopped: ' || sqlerrm); end;

  -- 5. words from an invite, moving, and no page
  begin
    -- the team's words count until Ann says something; the work email that comes takes her own words over them
    insert into public.business_members (business_id, profile_id, role, title) values (two, ann, 'team', 'Proposed');
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if pg_temp.rs_at(j, two) = 'Proposed, team' and (select not title_own from public.business_members where business_id = two and profile_id = ann) then ok := ok + 1; else problems := problems || ('5 words from an invite: ' || pg_temp.rs_at(j, two)); end if;
    -- a work email that comes with no role leaves them the team's words, and its card shows them
    insert into public.work_emails (profile_id, email, business_id, position, confirmed_at, confirmed_how) values (ann, 'zzrs.ann4@work.example.test', two, 5, now(), 'link') returning id into o1;
    if (select title is null from public.work_emails where id = o1) and pg_temp.rs_card(o1) = 'Proposed' and (select title = 'Proposed' and not title_own from public.business_members where business_id = two and profile_id = ann)
    then ok := ok + 1; else problems := problems || '5 a work email with no role'::text; end if;
    delete from public.work_emails where id = o1;
    -- a typed name with no page: its role is its own
    w3 := pg_temp.rs_email(cl_ann, 'zzrs.ann3@work.example.test', null, 'Director');
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if jsonb_array_length(j -> 'businesses') = 2 and pg_temp.rs_card(w3) = 'Director' and pg_temp.rs_card(w1) = 'Biz builder' then ok := ok + 1; else problems := problems || '5 a work email with no page'::text; end if;
    -- linked to Zzrs Two, where Ann has set none: hers is the role there now
    perform pg_temp.rs_write(cl_ann, format('update public.work_emails set title = ''Director'', business_id = %L where id = %L', two, w3));
    if (select title = 'Director' and title_own from public.business_members where business_id = two and profile_id = ann) then ok := ok + 1; else problems := problems || '5 linked where there was no role of hers'::text; end if;
    -- moved to Zzrs One, where she has one: it takes that one. Zzrs Two keeps its own
    perform pg_temp.rs_json(cl_ann, format('public.role_business_set(%L, p_role => %L)', one, prod));
    perform pg_temp.rs_write(cl_ann, format('update public.work_emails set title = ''Director'', business_id = %L where id = %L', one, w3));
    if (select w.title = i.name_en and w.role_id = prod from public.work_emails w, public.industry_roles i where w.id = w3 and i.id = prod)
       and (select title from public.business_members where business_id = two and profile_id = ann) = 'Director' and (select role_id from public.work_emails where id = w1) = prod
    then ok := ok + 1; else problems := problems || '5 moved to a business with a role'::text; end if;
    -- business and role changed in one save: the words are for the new business, everywhere there
    perform pg_temp.rs_write(cl_ann, format('update public.work_emails set title = ''Curator'', business_id = %L where id = %L', two, w3));
    if (select title from public.business_members where business_id = two and profile_id = ann) = 'Curator' and (select role_id from public.work_emails where id = w1) = prod
    then ok := ok + 1; else problems := problems || '5 both changed at once'::text; end if;
    -- rows from before that differ: read, never rewritten, until Ann sets one. The card of an empty one shows it
    alter table public.work_emails disable trigger user;
    alter table public.business_members disable trigger user;
    update public.work_emails set title = null, role_id = null where id = w3;
    update public.business_members set title = 'Old words', role_id = null, title_own = false where business_id = two and profile_id = ann;
    alter table public.work_emails enable trigger user;
    alter table public.business_members enable trigger user;
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if pg_temp.rs_at(j, two) = 'Old words, team' and pg_temp.rs_card(w3) = 'Old words' and (select title is null from public.work_emails where id = w3)
       and pg_temp.rs_run(cl_bob, format('select m.title from public.member_work(%L) m where m.id = %L', ann, w3)) = 'Old words'
    then ok := ok + 1; else problems := problems || ('5 rows from before: ' || pg_temp.rs_at(j, two) || ' / ' || coalesce(pg_temp.rs_card(w3), 'none')); end if;
    perform pg_temp.rs_json(cl_ann, format('public.role_business_set(%L, p_words => ''New words'')', two));
    if (select title from public.work_emails where id = w3) = 'New words' and (select title = 'New words' and title_own from public.business_members where business_id = two and profile_id = ann)
    then ok := ok + 1; else problems := problems || '5 set over rows from before'::text; end if;
    -- off the team with a work email still there: still listed, not on the team. A business she isn't at is refused
    delete from public.business_members where business_id = two and profile_id = ann;
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if pg_temp.rs_at(j, two) = 'New words' and pg_temp.rs_at(j, three) = 'not there' and pg_temp.rs_run(cl_ann, format('select public.role_business_set(%L, p_words => ''Zz'')', three)) = 'ERR 42501'
    then ok := ok + 1; else problems := problems || ('5 off the team: ' || pg_temp.rs_at(j, two)); end if;
  exception when others then reset role; problems := problems || ('5 stopped: ' || sqlerrm); end;

  -- 6. a corrected name: the pick stays, its words follow, and typed words stand
  begin
    perform pg_temp.rs_json(cl_ann, format('public.role_main_set(p_role => %L)', prod));
    perform pg_temp.rs_json(cl_ann, format('public.role_other_add(p_role => %L)', sup));
    select name_en into got from public.industry_roles where id = prod;
    perform pg_temp.rs_json(cl_bob, format('public.role_main_set(p_words => %L)', got));
    update public.industry_roles set name_en = 'Zzrs corrected producer', name_ja = 'Zzrs 訂正' where id = prod;
    update public.industry_roles set name_en = 'Zzrs corrected supervisor' where id = sup;
    j := pg_temp.rs_json(cl_ann, 'public.my_roles()');
    if j -> 'main' ->> 'role' = prod::text and j -> 'main' ->> 'name' = 'Zzrs corrected producer' and pg_temp.rs_others(j) = 'Zzrs corrected supervisor'
       and pg_temp.rs_at(j, one) = 'Zzrs corrected producer, team' and (select count(*) from public.work_emails where profile_id = ann and role_id = prod and title = 'Zzrs corrected producer') = 2
    then ok := ok + 1; else problems := problems || ('6 whoever picked it: ' || coalesce(j::text, 'nothing')); end if;
    if (select roles = got and role_id is null from public.profiles where id = bob) then ok := ok + 1; else problems := problems || '6 typed words were changed'::text; end if;
  exception when others then reset role; problems := problems || ('6 stopped: ' || sqlerrm); end;

  -- 7. the offer, asked once for each match. The matches are made by a stand-in here, as App admin will make them
  begin
    if pg_temp.rs_json(cl_bob, 'public.my_roles()') -> 'offer' = 'null'::jsonb then ok := ok + 1; else problems := problems || '7 an offer with no match'::text; end if;
    execute format($f$create or replace function private.role_listed(p_words text) returns uuid language sql stable security definer set search_path to '' as
      $b$select case private.role_key(p_words) when 'zzrs dealer' then %L::uuid when 'zzrs seller' then %L::uuid end$b$ $f$, a_r, a_r);
    perform pg_temp.rs_json(cl_bob, 'public.role_main_set(p_words => ''Zzrs Dealer'')');
    j := pg_temp.rs_json(cl_bob, 'public.my_roles()');
    -- an answer about another role changes nothing
    perform pg_temp.rs_json(cl_bob, format('public.role_offer_answer(%L, true)', sup));
    j2 := pg_temp.rs_json(cl_bob, format('public.role_offer_answer(%L, false)', a_r));
    if j -> 'offer' ->> 'role' = a_r::text and j -> 'offer' ->> 'name' = 'A&R' and j2 -> 'offer' = 'null'::jsonb and j2 -> 'main' ->> 'name' = 'Zzrs Dealer'
    then ok := ok + 1; else problems := problems || ('7 kept: ' || coalesce(j::text, 'nothing') || ' then ' || coalesce(j2::text, 'nothing')); end if;
    -- another match to the same role is asked about, and taken
    j := pg_temp.rs_json(cl_bob, 'public.role_main_set(p_words => ''Zzrs Seller'')');
    j2 := pg_temp.rs_json(cl_bob, format('public.role_offer_answer(%L, true)', a_r));
    if j -> 'offer' ->> 'role' = a_r::text and j2 -> 'main' ->> 'role' = a_r::text and (select roles from public.profiles where id = bob) = 'A&R'
    then ok := ok + 1; else problems := problems || ('7 taken: ' || coalesce(j2::text, 'nothing')); end if;
    -- the first words typed again: asked already
    j := pg_temp.rs_json(cl_bob, 'public.role_main_set(p_words => ''zzrs dealer'')');
    if j -> 'offer' = 'null'::jsonb and (select count(*) from private.role_offers_answered where profile_id = bob) = 2 then ok := ok + 1; else problems := problems || '7 asked twice'::text; end if;
  exception when others then reset role; problems := problems || ('7 stopped: ' || sqlerrm); end;

  -- 8. an account deleted: none of it stays
  begin
    perform pg_temp.rs_json(cl_dee, format('public.role_main_set(p_role => %L)', a_r));
    perform pg_temp.rs_json(cl_dee, format('public.role_other_add(p_role => %L)', sup));
    perform pg_temp.rs_json(cl_dee, format('public.role_business_set(%L, p_role => %L)', (select id from public.businesses where created_by = dee), a_r));
    insert into private.role_offers_answered (profile_id, words_key, role_id, used) values (dee, 'zz', a_r, false);
    n := (select count(*) from public.work_emails where profile_id = dee and role_id = a_r);
    delete from auth.users where id = dee;
    if n = 1 and (select roles is null and role_id is null and deleted_at is not null from public.profiles where id = dee)
       and not exists (select 1 from public.work_emails where profile_id = dee and (title is not null or role_id is not null))
       and not exists (select 1 from private.member_other_roles where profile_id = dee) and not exists (select 1 from private.role_offers_answered where profile_id = dee)
       and pg_temp.rs_run(cl_dee, 'select public.my_roles()') = 'ERR 42501'
    then ok := ok + 1; else problems := problems || '8 a deleted account'::text; end if;
    -- someone whose account waits to go can't set one
    perform pg_temp.rs_run(cl_bob, 'select public.set_account_deleting(true)');
    if pg_temp.rs_run(cl_bob, 'select public.role_main_set(p_words => ''Zz'')') = 'ERR 42501' then ok := ok + 1; else problems := problems || '8 an account waiting to go'::text; end if;
  exception when others then reset role; problems := problems || ('8 stopped: ' || sqlerrm); end;
