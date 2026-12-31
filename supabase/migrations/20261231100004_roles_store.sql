-- What people do: the list of roles, and each member's own (new look, ticket 103 part 4a, the store).
--
-- The words used here: Kit's main role is on the profile and the personal card. Other roles are under it on the profile.
-- Kit also has one role at each business Kit is on the team of or has a work email at. Each is a role from the list, or words
-- Kit typed. Only Kit sets them.
--
--   * public.industry_roles: the list, each role with its name in English, Japanese and Spanish. Signed-in people read it,
--     nobody writes it through the API. A pick is kept by id, so a name can be corrected later: the English name shown for
--     whoever picked it follows, and nobody's pick changes.
--   * The main role is profiles.roles, as it was: search, the card and every page read the words there. profiles.role_id says
--     which role of the list it is, or null for words typed. It holds only while the words are that role's English name, so
--     a save of the words alone makes them a typed main role, and the two can't disagree.
--   * private.member_other_roles: a member's other roles. Never one that is their main role: when one becomes that, it goes.
--   * The role at a business is work_emails.title and business_members.title, as they were, each with a role_id kept
--     the same way. "A business" is a business's page: a work email with a typed name only keeps its role to itself.
--       - Saving the role on a work email sets it on every work email the member has there, and on their place on the team.
--       - A work email that arrives at a business (confirmed, or moved there) takes the role the member has set there. If they
--         have set none, the one it came with becomes it.
--       - Someone joining a team with a work email there already brings its role with them.
--       - business_members.title_own: the member set it. False for words that came with an invite, or from before this, which
--         count only until the member sets a role.
--     private.role_at(member, business) is the one read of it: the words on a work email there first, then the team's.
--     private.card_json and public.member_work ask it when the work email has no role of its own.
--   * private.role_offers_answered: that a member was asked whether what they typed is a role on the list, once for each match.
--   * private.role_listed(words): the role on the list those words are, or null. Today, one of its three names, whatever the
--     capitals and spaces. Matching other words to a role (new-look 126 part 11) belongs in it.
--
-- Calls for the app, for signed-in members, about themselves only. Each answers with my_roles() as it is after it.
--   my_roles(), role_main_set(role, words), role_other_add(role, words), role_other_remove(id), role_other_to_main(id),
--   role_business_set(business, role, words), role_offer_answer(role, use)
--   role and words: one of the two. Neither or both: 22023. Words over 120 characters: 22001. No such role: 22023.
--   A press sent twice (its answer was lost) changes nothing the second time.
--
-- Nothing stored is rewritten: no row of profiles, work_emails or business_members changes here. Safe to run twice.
-- Test: tools/rollback_tests/roles_store_checks.sql.

-- ---------- 1. the list ----------
-- words with the blanks at either end taken off (the ones the browser's trim() takes off), null when nothing is left
create or replace function private.role_words(p text) returns text
language sql immutable set search_path to '' as $$
  select nullif(btrim(p, E'\t\n\u000b\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff'), '');
$$;
-- the same words, whatever the capitals, spaces and widths of the letters
create or replace function private.role_key(p text) returns text
language sql immutable set search_path to '' as $$
  select lower(regexp_replace(normalize(private.role_words(p), NFKC), '\s+', ' ', 'g'));
$$;
revoke all on function private.role_words(text), private.role_key(text) from public, anon, authenticated;

create table if not exists public.industry_roles (
  id uuid primary key default gen_random_uuid(),
  name_en text not null,
  name_ja text not null,
  name_es text not null,
  added_at timestamptz not null default now(),
  constraint industry_roles_names_check check (length(btrim(name_en)) between 1 and 120 and length(btrim(name_ja)) between 1 and 120
    and length(btrim(name_es)) between 1 and 120)   -- 120: a role at a business holds no more
);
create unique index if not exists industry_roles_en_idx on public.industry_roles (private.role_key(name_en));
create unique index if not exists industry_roles_ja_idx on public.industry_roles (private.role_key(name_ja));
create unique index if not exists industry_roles_es_idx on public.industry_roles (private.role_key(name_es));
comment on table public.industry_roles is 'What people do for work: the list members pick from, in three languages. Not member_roles, which is what someone may do in the app.';
comment on column public.industry_roles.name_en is 'The words kept on a profile, a card and a team for whoever picked it.';
comment on column public.industry_roles.name_es is 'Latin American Spanish.';
alter table public.industry_roles enable row level security;
revoke all on public.industry_roles from public, anon, authenticated;
grant select on public.industry_roles to authenticated;
do $policy$
begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'industry_roles' and policyname = 'signed in read roles') then
    create policy "signed in read roles" on public.industry_roles for select to authenticated using (true);
  end if;
end $policy$;

-- The 31 to start with. The id comes from the first English name, so running this again leaves a corrected name alone.
insert into public.industry_roles (id, name_en, name_ja, name_es)
select md5('industry_role:' || v.en)::uuid, v.en, v.ja, v.es from (values
  ('A&R', 'A&R', 'A&R'),
  ('Artist manager', 'アーティストマネージャー', 'Management de artistas'),
  ('Booking agent', 'ブッキングエージェント', 'Agente de booking'),
  ('Developer', 'デベロッパー', 'Desarrollo de software'),
  ('DSP pitcher', 'DSPピッチング担当', 'Pitching a DSP'),
  ('Film / TV composer', '映画・テレビ作曲家', 'Composición para cine y TV'),
  ('Graphic designer', 'グラフィックデザイナー', 'Diseño gráfico'),
  ('Label A&R', 'レーベルA&R', 'A&R de sello'),
  ('Label project manager', 'レーベルプロジェクトマネージャー', 'Gestión de proyectos de sello'),
  ('Mix engineer', 'ミキシングエンジニア', 'Ingeniería de mezcla'),
  ('Music artist', 'アーティスト', 'Artista musical'),
  ('Music producer', '音楽プロデューサー', 'Producción musical'),
  ('Music supervisor', 'ミュージックスーパーバイザー', 'Supervisión musical'),
  ('Photographer', 'フォトグラファー', 'Fotografía'),
  ('Playlister', 'プレイリスター', 'Curaduría de playlists'),
  ('Publicist', 'パブリシスト', 'Prensa y relaciones públicas'),
  ('Publishing A&R', 'パブリッシングA&R', 'A&R editorial'),
  ('Publishing administrator', 'パブリッシング管理担当', 'Administración editorial'),
  ('Radio DJ', 'ラジオDJ', 'DJ de radio'),
  ('Radio programmer', 'ラジオ編成担当', 'Programación de radio'),
  ('Radio promoter', 'ラジオプロモーター', 'Promoción en radio'),
  ('Session musician', 'セッションミュージシャン', 'Música de sesión'),
  ('Songwriter', 'ソングライター', 'Composición de canciones'),
  ('Sync agent / creative', 'シンクエージェント／クリエイティブ', 'Agente o creative de sync'),
  ('Talent agent', 'タレントエージェント', 'Agente de talento'),
  ('Topliner', 'トップライナー', 'Topliner'),
  ('Venue promoter', '会場プロモーター', 'Promoción de venue'),
  ('Video director', '映像ディレクター', 'Dirección de video'),
  ('Video editor', '映像編集者', 'Edición de video'),
  ('Video producer', '映像プロデューサー', 'Producción de video'),
  ('Web designer', 'ウェブデザイナー', 'Diseño web')
) v (en, ja, es)
on conflict do nothing;

-- the role on the list these words are, or null
create or replace function private.role_listed(p_words text) returns uuid
language sql stable security definer set search_path to '' as $$
  select i.id from public.industry_roles i
  where private.role_key(p_words) in (private.role_key(i.name_en), private.role_key(i.name_ja), private.role_key(i.name_es))
  order by private.role_key(p_words) = private.role_key(i.name_en) desc, i.id limit 1;
$$;
revoke all on function private.role_listed(text) from public, anon, authenticated;

-- ---------- 2. which role of the list the words are ----------
alter table public.profiles add column if not exists role_id uuid references public.industry_roles(id);
alter table public.work_emails add column if not exists role_id uuid references public.industry_roles(id);
alter table public.business_members add column if not exists role_id uuid references public.industry_roles(id);
alter table public.business_members add column if not exists title_own boolean not null default false;
create index if not exists profiles_role_id_idx on public.profiles (role_id);
create index if not exists work_emails_role_id_idx on public.work_emails (role_id);
create index if not exists business_members_role_id_idx on public.business_members (role_id);
-- read wherever the words are read; written only by the functions here
grant select (role_id) on public.profiles to authenticated;
grant select (role_id) on public.work_emails to authenticated;
grant select (role_id, title_own) on public.business_members to authenticated;
comment on column public.profiles.role_id is 'The role on the list that roles holds the English name of. Null: words the member typed.';
comment on column public.work_emails.role_id is 'The role on the list that title holds the English name of. Null: words the member typed.';
comment on column public.business_members.role_id is 'The role on the list that title holds the English name of. Null: typed words.';
comment on column public.business_members.title_own is 'The member set title. False: it came with an invite, or is from before the roles store.';

-- ---------- 3. other roles, and what has been asked ----------
create table if not exists private.member_other_roles (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  role_id uuid references public.industry_roles(id),
  words text,                                         -- what was typed, when it isn't from the list
  place integer not null,                             -- the order they show in
  added_at timestamptz not null default now(),
  constraint member_other_roles_one check ((role_id is null) <> (words is null)),
  constraint member_other_roles_words_check check (length(words) between 1 and 500)   -- a main role may be that long
);
create index if not exists member_other_roles_profile_idx on private.member_other_roles (profile_id, place);
create index if not exists member_other_roles_role_idx on private.member_other_roles (role_id);
revoke all on private.member_other_roles from public, anon, authenticated;
comment on table private.member_other_roles is 'A member''s roles besides the main one. Read by the member through my_roles().';

create table if not exists private.role_offers_answered (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  words_key text not null,                            -- private.role_key of what the member had typed
  role_id uuid not null references public.industry_roles(id),
  used boolean not null,                              -- true: took the list's role; false: kept their own words
  answered_at timestamptz not null default now(),
  primary key (profile_id, words_key, role_id)
);
create index if not exists role_offers_answered_role_idx on private.role_offers_answered (role_id);
revoke all on private.role_offers_answered from public, anon, authenticated;
comment on table private.role_offers_answered is 'Who was asked whether what they typed is a role on the list, and what they said. Nobody is asked twice about the same match.';

insert into private.former_member_rules (tbl, col, action, why) values
  ('private.member_other_roles', 'profile_id', 'delete', 'their other roles'),
  ('private.role_offers_answered', 'profile_id', 'delete', 'what they said when offered a role on the list')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 4. the words and the pick stay together ----------
-- the main role
create or replace function private.profile_role_kept() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  if new.role_id is not null and not exists (select 1 from public.industry_roles i where i.id = new.role_id and i.name_en = new.roles) then
    new.role_id := null;
  end if;
  return new;
end $$;
revoke all on function private.profile_role_kept() from public, anon, authenticated;
create or replace trigger profile_role_kept before insert or update of roles, role_id on public.profiles
  for each row execute function private.profile_role_kept();

-- a role that became the main one is no longer one of the others
create or replace function private.profile_role_once() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  delete from private.member_other_roles o
  where o.profile_id = new.id and private.role_key(new.roles) =
    private.role_key(coalesce(o.words, (select i.name_en from public.industry_roles i where i.id = o.role_id)));
  return null;
end $$;
revoke all on function private.profile_role_once() from public, anon, authenticated;
create or replace trigger profile_role_once after update of roles, role_id on public.profiles
  for each row when (new.roles is distinct from old.roles) execute function private.profile_role_once();

-- A member's role at a business: the words on a work email there first, then the team's. p_but leaves one work email out.
-- own: the member set it. All null when there is none.
create or replace function private.role_at(p_profile uuid, p_business uuid, p_but uuid default null, out role_id uuid, out words text, out own boolean)
language sql stable security definer set search_path to '' as $$
  select x.role_id, x.words, x.own from (
    select w.role_id, w.title as words, true as own, 1 as home, w.position as pos, w.created_at as since
    from public.work_emails w where w.profile_id = p_profile and w.business_id = p_business and w.id is distinct from p_but
    union all
    select m.role_id, m.title, m.title_own, 2, 0, m.added_at
    from public.business_members m where m.profile_id = p_profile and m.business_id = p_business) x
  where private.role_words(x.words) is not null
  order by x.home, x.pos, x.since limit 1;
$$;
revoke all on function private.role_at(uuid, uuid, uuid) from public, anon, authenticated;

-- a work email: the role it takes when it arrives at a business, and its pick
create or replace function private.work_email_role() returns trigger
language plpgsql security definer set search_path to '' as $$
declare r record; same boolean := true;
begin
  if tg_op = 'UPDATE' then same := new.title is not distinct from old.title; end if;
  if new.business_id is not null and (tg_op = 'INSERT' or new.business_id is distinct from old.business_id) then
    select * into r from private.role_at(new.profile_id, new.business_id, new.id);
    -- words typed for the new business in the same save are a role the member sets there, so they stand
    if r.own and (same or private.role_words(new.title) is null) then
      new.title := r.words; new.role_id := r.role_id;
    end if;
  end if;
  if new.role_id is not null and not exists (select 1 from public.industry_roles i where i.id = new.role_id and i.name_en = new.title) then
    new.role_id := null;
  end if;
  return new;
end $$;
revoke all on function private.work_email_role() from public, anon, authenticated;
-- after work_email_door, by name: what a member adds doesn't land there
create or replace trigger work_email_role before insert or update of title, role_id, business_id on public.work_emails
  for each row execute function private.work_email_role();

-- and the rest of that business follows. Only what differs is written, so it stops after one round
create or replace function private.work_email_role_spread() returns trigger
language plpgsql security definer set search_path to '' as $$
declare r record;
begin
  if new.business_id is null then return null; end if;
  if tg_op = 'INSERT' or new.business_id is distinct from old.business_id then
    if private.role_words(new.title) is null then return null; end if;
    select * into r from private.role_at(new.profile_id, new.business_id, new.id);
    if r.own and r.words = new.title then return null; end if;   -- it took the role that is there
  elsif new.title is not distinct from old.title and new.role_id is not distinct from old.role_id then
    return null;   -- the app sends the role on every save
  end if;
  update public.work_emails w set title = new.title, role_id = new.role_id
  where w.profile_id = new.profile_id and w.business_id = new.business_id and w.id <> new.id
    and (w.title is distinct from new.title or w.role_id is distinct from new.role_id);
  update public.business_members m set title = new.title, role_id = new.role_id, title_own = true
  where m.profile_id = new.profile_id and m.business_id = new.business_id
    and (m.title is distinct from new.title or m.role_id is distinct from new.role_id or not m.title_own);
  return null;
end $$;
revoke all on function private.work_email_role_spread() from public, anon, authenticated;
create or replace trigger work_email_role_spread after insert or update of title, role_id, business_id on public.work_emails
  for each row execute function private.work_email_role_spread();

-- a place on a team: the role from the member's work email there, before any words that came with the invite
create or replace function private.team_place_role() returns trigger
language plpgsql security definer set search_path to '' as $$
declare r record;
begin
  if tg_op = 'INSERT' then
    select * into r from private.role_at(new.profile_id, new.business_id);
    if r.words is not null then new.title := r.words; new.role_id := r.role_id; new.title_own := true; end if;
  end if;
  if new.role_id is not null and not exists (select 1 from public.industry_roles i where i.id = new.role_id and i.name_en = new.title) then
    new.role_id := null;
  end if;
  return new;
end $$;
revoke all on function private.team_place_role() from public, anon, authenticated;
create or replace trigger team_place_role before insert or update of title, role_id on public.business_members
  for each row execute function private.team_place_role();

-- a corrected English name: the words follow for whoever picked that role, and only for them
create or replace function private.industry_role_renamed() returns trigger
language plpgsql security definer set search_path to '' as $$
begin
  update public.profiles p set roles = new.name_en, role_id = new.id where p.role_id = new.id;
  update public.work_emails w set title = new.name_en, role_id = new.id where w.role_id = new.id;
  update public.business_members m set title = new.name_en, role_id = new.id where m.role_id = new.id;
  return null;
end $$;
revoke all on function private.industry_role_renamed() from public, anon, authenticated;
create or replace trigger industry_role_renamed after update of name_en on public.industry_roles
  for each row when (new.name_en is distinct from old.name_en) execute function private.industry_role_renamed();

-- ---------- 5. what the app calls ----------
-- one role as the app gets it: {"role": id or null, "name": words, "names": {"en", "ja", "es-419"} or null}; null for none
create or replace function private.role_json(p_role uuid, p_words text) returns jsonb
language sql stable security definer set search_path to '' as $$
  select case when private.role_words(p_words) is not null then jsonb_build_object('role', p_role, 'name', p_words, 'names',
    (select jsonb_build_object('en', i.name_en, 'ja', i.name_ja, 'es-419', i.name_es) from public.industry_roles i where i.id = p_role)) end;
$$;

-- {"main": role or null, "others": [role + {"id"}],
--  "businesses": [{"id", "name", "handle", "logo_path", "on_team", "at": role or null}], by name,
--  "offer": role or null}: a role on the list that what they typed as their main role is matched to, not yet answered
create or replace function public.my_roles() returns jsonb
language plpgsql stable security definer set search_path to '' as $$
declare uid uuid := (select auth.uid()); p record; k text; offered record;
begin
  select x.roles, x.role_id into p from public.profiles x where x.id = uid and x.deleted_at is null;
  if not found then raise exception 'not allowed' using errcode = '42501'; end if;
  k := private.role_key(p.roles);
  if p.role_id is null and k is not null then
    select i.id, i.name_en into offered from public.industry_roles i
    where i.id = private.role_listed(p.roles)
      and k not in (private.role_key(i.name_en), private.role_key(i.name_ja), private.role_key(i.name_es))   -- the same words: nothing to ask
      and not exists (select 1 from private.role_offers_answered a where a.profile_id = uid and a.words_key = k and a.role_id = i.id);
  else
    select null::uuid as id, null::text as name_en into offered;
  end if;
  return jsonb_build_object(
    'main', private.role_json(p.role_id, p.roles),
    'others', coalesce((select jsonb_agg(jsonb_build_object('id', o.id) || private.role_json(o.role_id, coalesce(o.words, i.name_en)) order by o.place, o.added_at, o.id)
      from private.member_other_roles o left join public.industry_roles i on i.id = o.role_id where o.profile_id = uid), '[]'::jsonb),
    'businesses', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'handle', b.handle,
        'logo_path', coalesce(b.logo_path, pb.logo_path), 'on_team', y.on_team, 'at', private.role_json(r.role_id, r.words)) order by lower(b.name), b.id)
      from (select z.business_id, bool_or(z.team) as on_team from (
              select m.business_id, true as team from public.business_members m where m.profile_id = uid
              union all select w.business_id, false from public.work_emails w where w.profile_id = uid and w.business_id is not null) z
            group by z.business_id) y
      join public.businesses b on b.id = y.business_id left join public.businesses pb on pb.id = b.parent_id
      cross join lateral private.role_at(uid, b.id) r), '[]'::jsonb),
    'offer', private.role_json(offered.id, offered.name_en));
end $$;

-- who is asking, one change at a time for each member
create or replace function private.roles_caller() returns uuid
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null or not exists (select 1 from public.profiles p where p.id = uid and p.deleting_at is null and p.deleted_at is null
                                  and not coalesce(p.backoffice, false)) then
    raise exception 'not allowed' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('member_roles:' || uid::text, 0));
  return uid;
end $$;

-- what was picked or typed: the list's id with its English name, or the words alone
create or replace function private.role_given(p_role uuid, p_words text, out role_id uuid, out words text)
language plpgsql stable security definer set search_path to '' as $$
begin
  words := private.role_words(p_words);
  if (p_role is null) = (words is null) then raise exception 'a role from the list, or words' using errcode = '22023'; end if;
  if p_role is null then
    if length(words) > 120 then raise exception 'role too long' using errcode = '22001'; end if;
    return;
  end if;
  select i.id, i.name_en into role_id, words from public.industry_roles i where i.id = p_role;
  if role_id is null then raise exception 'no such role' using errcode = '22023'; end if;
end $$;

create or replace function public.role_main_set(p_role uuid default null, p_words text default null) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.roles_caller(); g record;
begin
  select * into g from private.role_given(p_role, p_words);
  update public.profiles p set roles = g.words, role_id = g.role_id
  where p.id = uid and (p.roles is distinct from g.words or p.role_id is distinct from g.role_id);
  return public.my_roles();
end $$;

-- one they have already, as the main role or another, isn't added again
create or replace function public.role_other_add(p_role uuid default null, p_words text default null) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.roles_caller(); g record;
begin
  select * into g from private.role_given(p_role, p_words);
  if not exists (select 1 from public.profiles p where p.id = uid and private.role_key(p.roles) = private.role_key(g.words))
     and not exists (select 1 from private.member_other_roles o left join public.industry_roles i on i.id = o.role_id
                     where o.profile_id = uid and private.role_key(coalesce(o.words, i.name_en)) = private.role_key(g.words)) then
    insert into private.member_other_roles (profile_id, role_id, words, place)
    values (uid, g.role_id, case when g.role_id is null then g.words end,
            coalesce((select max(o.place) from private.member_other_roles o where o.profile_id = uid), 0) + 1);
  end if;
  return public.my_roles();
end $$;

create or replace function public.role_other_remove(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.roles_caller();
begin
  delete from private.member_other_roles o where o.id = p_id and o.profile_id = uid;
  return public.my_roles();
end $$;

-- "Make main": the two change places, and the old main role comes first among the others
create or replace function public.role_other_to_main(p_id uuid) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.roles_caller(); o record; was record;
begin
  select x.role_id, coalesce(x.words, i.name_en) as words into o
  from private.member_other_roles x left join public.industry_roles i on i.id = x.role_id where x.id = p_id and x.profile_id = uid;
  if not found then return public.my_roles(); end if;
  select p.roles, p.role_id into was from public.profiles p where p.id = uid;
  delete from private.member_other_roles x where x.id = p_id;
  update public.profiles p set roles = o.words, role_id = o.role_id where p.id = uid;
  if private.role_words(was.roles) is not null and private.role_key(was.roles) <> private.role_key(o.words) then
    insert into private.member_other_roles (profile_id, role_id, words, place)
    values (uid, was.role_id, case when was.role_id is null then was.roles end,
            coalesce((select min(x.place) from private.member_other_roles x where x.profile_id = uid), 1) - 1);
  end if;
  return public.my_roles();
end $$;

-- a business the member is on the team of, or has a confirmed work email at
create or replace function public.role_business_set(p_business uuid, p_role uuid default null, p_words text default null) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.roles_caller(); g record;
begin
  if not exists (select 1 from public.business_members m where m.profile_id = uid and m.business_id = p_business)
     and not exists (select 1 from public.work_emails w where w.profile_id = uid and w.business_id = p_business) then
    raise exception 'not at that business' using errcode = '42501'; end if;
  select * into g from private.role_given(p_role, p_words);
  update public.work_emails w set title = g.words, role_id = g.role_id
  where w.profile_id = uid and w.business_id = p_business and (w.title is distinct from g.words or w.role_id is distinct from g.role_id);
  update public.business_members m set title = g.words, role_id = g.role_id, title_own = true
  where m.profile_id = uid and m.business_id = p_business
    and (m.title is distinct from g.words or m.role_id is distinct from g.role_id or not m.title_own);
  return public.my_roles();
end $$;

-- The offer in my_roles(), answered. One that no longer stands changes nothing.
create or replace function public.role_offer_answer(p_role uuid, p_use boolean) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare uid uuid := private.roles_caller(); typed text;
begin
  if p_role is null or p_use is null then raise exception 'which role, and yes or no' using errcode = '22023'; end if;
  if (public.my_roles() -> 'offer' ->> 'role') is distinct from p_role::text then return public.my_roles(); end if;
  select p.roles into typed from public.profiles p where p.id = uid;
  insert into private.role_offers_answered (profile_id, words_key, role_id, used) values (uid, private.role_key(typed), p_role, p_use)
  on conflict do nothing;
  if p_use then return public.role_main_set(p_role => p_role); end if;
  return public.my_roles();
end $$;

revoke all on function private.role_json(uuid, text), private.roles_caller(), private.role_given(uuid, text),
  public.my_roles(), public.role_main_set(uuid, text), public.role_other_add(uuid, text), public.role_other_remove(uuid),
  public.role_other_to_main(uuid), public.role_business_set(uuid, uuid, text), public.role_offer_answer(uuid, boolean)
  from public, anon, authenticated;
grant execute on function public.my_roles(), public.role_main_set(uuid, text), public.role_other_add(uuid, text), public.role_other_remove(uuid),
  public.role_other_to_main(uuid), public.role_business_set(uuid, uuid, text), public.role_offer_answer(uuid, boolean) to authenticated;

-- ---------- 6. the work card, and a member's page ----------
-- A work email with no role of its own shows the member's role at that business. Both functions are patched in place, as
-- earlier files patched them: the text must occur once, or this stops.
do $patch$
declare f record; d text;
begin
  for f in select * from (values
    ('private.card_json(public.cards)', 'coalesce(f.title, r.roles)', 'coalesce(f.title, (private.role_at(c.profile_id, f.page)).words, r.roles)'),
    ('public.member_work(uuid)', 'coalesce(b.logo_path, pb.logo_path), w.title', 'coalesce(b.logo_path, pb.logo_path), coalesce(w.title, (private.role_at(w.profile_id, w.business_id)).words)')
  ) v (fn, was, now_is) loop
    d := pg_get_functiondef(f.fn::regprocedure);
    if position('private.role_at(' in d) = 0 then
      if (length(d) - length(replace(d, f.was, ''))) / length(f.was) <> 1 then raise exception '%: its role was not found once', f.fn; end if;
      execute replace(d, f.was, f.now_is);
    end if;
  end loop;
end $patch$;
