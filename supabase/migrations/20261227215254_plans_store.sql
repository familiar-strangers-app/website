-- Plans, part 1 (new look, ticket 81): the plans and their limits as rows, the plan a person was given by hand, and the
-- one question asked before something new is started. Nothing is limited, nothing is charged and there is no trial.
--
-- What it adds
--   * private.plans: five plans, each with a plain key that is neither its name nor its price. tier1 is the default.
--   * private.plan_limits: one row per plan and limit. A count is in n (empty means no limit, 0 means none), with a
--     period when it is so many a month or a week. A yes or no is in yes. series_repeat is a yes or no with a period:
--     no means a series can't repeat, yes with a period means at most that often, yes with none means no limit.
--   * private.member_plans: every change FS app owners make to a person's plan, one row each and never changed after.
--     One exception: when a person deletes their account, their own rows go with them (section 3's rules, run by
--     private.make_former_member). The admin log keeps that a change was made, by id.
--     The newest row is how things stand. A row with no plan means "no plan set by hand any more". A person with no row
--     counts as on the default plan, so nobody who exists today needs one.
--   * my_plan(): your own plan, only when it was set by hand and hasn't ended.
--   * may_start(what, business): may the signed-in member start this? Always yes for now; ticket 47 changes only
--     private.may_start. private.may_make_business asks it, and nothing else does. Never ask it where a card, a scan,
--     an event link, an RSVP or following is handled: those always work.
--   * admin_plans, admin_plan_set, admin_plan_extra_set (super and staff admins) and admin_plan_limit_set (super only),
--     each with the authenticator code and written in the admin log.
--
-- Nobody but the database reads or writes the three tables: no grants and no policies. Safe to run twice, and a limit
-- changed since the first run keeps its value.

-- ---------- 1. the plans ----------
create table if not exists private.plans (
  key text primary key constraint plans_key_check check (key ~ '^[a-z0-9_]{2,30}$'),
  sort int not null,
  is_default boolean not null default false,
  created_at timestamptz not null default now()
);
create unique index if not exists plans_one_default on private.plans (is_default) where is_default;
comment on table private.plans is 'The plans. Keys are not names (the app''s language files have those) and hold no price.';
alter table private.plans enable row level security;
revoke all on private.plans from public, anon, authenticated;

insert into private.plans (key, sort, is_default) values
  ('free', 1, false), ('tier1', 2, true), ('tier2', 3, false), ('tier3', 4, false), ('team', 5, false)
on conflict do nothing;

-- ---------- 2. what each plan allows ----------
create table if not exists private.plan_limits (
  plan_key text not null references private.plans (key),
  limit_key text not null constraint plan_limits_key_check check (limit_key ~ '^[a-z0-9_]{2,40}$'),
  n int constraint plan_limits_n_check check (n >= 0),
  yes boolean,
  period text constraint plan_limits_period_check check (period in ('month', 'week')),
  updated_at timestamptz not null default now(),
  primary key (plan_key, limit_key),
  -- a count (a period needs a number), or a yes or no (a period needs a yes)
  constraint plan_limits_shape check (case when yes is null then period is null or n is not null
                                           else n is null and (period is null or yes) end)
);
comment on table private.plan_limits is 'One row per plan and limit. n: a count, empty means no limit. yes: a yes or no. period: so many a month or week, or how often a series may repeat at most.';
alter table private.plan_limits enable row level security;
revoke all on private.plan_limits from public, anon, authenticated;

insert into private.plan_limits (plan_key, limit_key, n, yes, period) values
  ('free',  'businesses', 0, null, null),            ('tier1', 'businesses', 2, null, null),
  ('tier2', 'businesses', 5, null, null),            ('tier3', 'businesses', null, null, null),
  ('team',  'businesses', null, null, null),
  ('free',  'team_places', 0, null, null),           ('tier1', 'team_places', 2, null, null),
  ('tier2', 'team_places', 3, null, null),           ('tier3', 'team_places', 5, null, null),
  ('team',  'team_places', 5, null, null),
  ('free',  'groups', 0, null, null),                ('tier1', 'groups', 1, null, null),
  ('tier2', 'groups', 3, null, null),                ('tier3', 'groups', 5, null, null),
  ('team',  'groups', null, null, null),
  -- running at once
  ('free',  'events', 0, null, null),                ('tier1', 'events', 2, null, null),
  ('tier2', 'events', 5, null, null),                ('tier3', 'events', null, null, null),
  ('team',  'events', null, null, null),
  ('free',  'boards', 0, null, null),                ('tier1', 'boards', 2, null, null),
  ('tier2', 'boards', 5, null, null),                ('tier3', 'boards', null, null, null),
  ('team',  'boards', null, null, null),
  ('free',  'wires', 0, null, null),                 ('tier1', 'wires', 1, null, 'month'),
  ('tier2', 'wires', 1, null, 'week'),               ('tier3', 'wires', null, null, null),
  ('team',  'wires', null, null, null),
  ('free',  'series_repeat', null, false, null),     ('tier1', 'series_repeat', null, true, 'month'),
  ('tier2', 'series_repeat', null, true, null),      ('tier3', 'series_repeat', null, true, null),
  ('team',  'series_repeat', null, true, null),
  ('free',  'named_invites_out', 10, null, null),    ('tier1', 'named_invites_out', null, null, null),
  ('tier2', 'named_invites_out', null, null, null),  ('tier3', 'named_invites_out', null, null, null),
  ('team',  'named_invites_out', null, null, null)
on conflict do nothing;
-- the plain yes or no limits: every plan but free has them
insert into private.plan_limits (plan_key, limit_key, yes)
select p.key, l.key, p.key <> 'free'
from (values ('free'), ('tier1'), ('tier2'), ('tier3'), ('team')) p (key),
     (values ('contacts_off_app'), ('lists'), ('connect_any'), ('read_all_wires'), ('sell_tickets')) l (key)
on conflict do nothing;

-- ---------- 3. the plan a person was given ----------
create table if not exists private.member_plans (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles (id) on delete cascade,
  plan_key text references private.plans (key),
  how text constraint member_plans_how_check check (how in ('comp', 'trial', 'paid')),
  starts_at timestamptz not null default now(),
  until timestamptz,
  extra_businesses int not null default 0 constraint member_plans_businesses_check check (extra_businesses between 0 and 100),
  extra_team_places int not null default 0 constraint member_plans_team_places_check check (extra_team_places between 0 and 100),
  set_by uuid references public.profiles (id) on delete set null,
  set_at timestamptz not null default now(),
  constraint member_plans_how_with_plan check ((plan_key is null) = (how is null))
);
create index if not exists member_plans_profile_idx on private.member_plans (profile_id, set_at desc, id desc);
create index if not exists member_plans_plan_idx on private.member_plans (plan_key);
create index if not exists member_plans_set_by_idx on private.member_plans (set_by);
comment on table private.member_plans is 'Each change to a person''s plan, a full snapshot. Rows are only ever added; the newest is how things stand. No plan: none set by hand any more. One exception: a person''s own rows go when they delete their account.';
comment on column private.member_plans.how is 'comp: given by hand at no cost. trial and paid are room for later; nothing writes them yet.';
alter table private.member_plans enable row level security;
revoke all on private.member_plans from public, anon, authenticated;
-- when an account is deleted (the profiles row stays, so the foreign keys' own rules never run)
insert into private.former_member_rules (tbl, col, action, why) values
  ('private.member_plans', 'profile_id', 'delete', 'the plan they were given: theirs, it goes with them'),
  ('private.member_plans', 'set_by', 'keep', 'who set someone else''s plan: that person''s row stays')
on conflict (tbl, col) do update set action = excluded.action, why = excluded.why;

-- ---------- 4. reading it ----------
-- a person's newest row, whatever it says; no row when there is none
create or replace function private.member_plan_newest(p_profile uuid) returns setof private.member_plans
language sql stable security definer set search_path to '' as $$
  select * from private.member_plans where profile_id = p_profile order by set_at desc, id desc limit 1;
$$;

-- the plan a person counts as on
create or replace function private.plan_of(p_profile uuid) returns text
language sql stable security definer set search_path to '' as $$
  select coalesce(
    (select m.plan_key from private.member_plan_newest(p_profile) m where m.until is null or m.until > now()),
    (select p.key from private.plans p where p.is_default));
$$;

-- the signed-in member's own, only when set by hand and not ended. Never who set it.
create or replace function public.my_plan() returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('plan', m.plan_key, 'how', m.how, 'from', m.starts_at, 'until', m.until)
  from private.member_plan_newest((select auth.uid())) m
  where m.plan_key is not null and (m.until is null or m.until > now());
$$;

-- ---------- 5. may this person start this? ----------
create or replace function private.may_start(p_profile uuid, p_what text, p_business uuid) returns jsonb
language plpgsql stable security definer set search_path to '' as $$
begin
  if p_what is null or p_what not in ('business', 'office', 'event', 'series', 'board', 'group', 'team_invite', 'event_invite',
                                      'list', 'contact', 'wire', 'organizer') then
    raise exception 'may_start: unknown thing to start: %', coalesce(p_what, 'nothing') using errcode = '22023';
  end if;
  -- Always yes for now. A no will be {"ok": false, "reason": <a key the app translates>}.
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.may_start(p_what text, p_business uuid default null) returns jsonb
language sql stable security definer set search_path to '' as $$
  select private.may_start((select auth.uid()), p_what, p_business);
$$;

-- As 20261211233538_team_invites.sql makes it, and the question above. The businesses insert policy calls it.
create or replace function private.may_make_business(p_profile uuid) returns boolean
language sql stable security definer set search_path to '' as $$
  select p_profile is not null and exists (select 1 from public.profiles p where p.id = p_profile)
    and coalesce((private.may_start(p_profile, 'business', null) ->> 'ok')::boolean, true);
$$;
revoke all on function private.may_make_business(uuid) from public, anon;
grant execute on function private.may_make_business(uuid) to authenticated;

-- ---------- 6. FS app owners ----------
insert into private.admin_kind_can (kind, can) values ('staff', 'plans') on conflict do nothing;   -- super has '*'

-- a person's newest row as the admin screen reads it; null when there is none
create or replace function private.member_plan_line(p_profile uuid) returns jsonb
language sql stable security definer set search_path to '' as $$
  select jsonb_build_object('profile_id', m.profile_id, 'plan', m.plan_key, 'how', m.how, 'from', m.starts_at, 'until', m.until,
    'extra_businesses', m.extra_businesses, 'extra_team_places', m.extra_team_places, 'set_at', m.set_at,
    'set_by', (select jsonb_build_object('first_name', p.first_name, 'last_name', p.last_name) from public.profiles p where p.id = m.set_by))
  from private.member_plan_newest(p_profile) m;
$$;

-- Refuses a person who can't be given a plan, and holds their row so two admins' changes land one after the other.
create or replace function private.member_plan_hold(p_profile uuid) returns void
language plpgsql volatile security definer set search_path to '' as $$
begin
  perform 1 from public.profiles p where p.id = p_profile and p.deleted_at is null and not p.backoffice for no key update;
  if not found then raise exception 'this account can''t have a plan' using errcode = '22023'; end if;
end $$;

revoke all on function private.member_plan_newest(uuid), private.plan_of(uuid), private.may_start(uuid, text, uuid),
  private.member_plan_line(uuid), private.member_plan_hold(uuid) from public, anon, authenticated;

-- {plans: the keys in order, people: the newest row of each person asked for who has one, none: those asked for who
-- can't be given a plan (former members and the office account)}. Logged as admin_member_roles is: that it was read.
create or replace function public.admin_plans(p_profiles uuid[]) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
begin
  if not private.admin_can('plans') then raise exception 'admins only'; end if;
  perform private.admin_audit_add('admin_plans', '{}'::jsonb);
  return jsonb_build_object(
    'plans', (select jsonb_agg(p.key order by p.sort) from private.plans p),
    'people', coalesce((select jsonb_agg(x.line) from (select private.member_plan_line(u.id) as line
                        from (select distinct unnest(p_profiles) as id) u) x where x.line is not null), '[]'::jsonb),
    'none', coalesce((select jsonb_agg(p.id) from public.profiles p
                      where p.id = any (p_profiles) and (p.deleted_at is not null or p.backoffice)), '[]'::jsonb));
end $$;

-- p_plan null: no plan set by hand any more. The extras carry over. set_at is the clock after the hold, not the start
-- of the transaction, so the row added last is always the newest.
create or replace function public.admin_plan_set(p_profile uuid, p_plan text, p_until timestamptz default null) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare old private.member_plans;
begin
  if not private.admin_can('plans') then raise exception 'admins only'; end if;
  if p_plan is not null and not exists (select 1 from private.plans where key = p_plan) then
    raise exception 'unknown plan' using errcode = '22023'; end if;
  if p_plan is null and p_until is not null then raise exception 'an end date needs a plan' using errcode = '22023'; end if;
  if p_until <= now() then raise exception 'the end date is in the past' using errcode = '22023'; end if;
  perform private.member_plan_hold(p_profile);
  select * into old from private.member_plan_newest(p_profile);
  insert into private.member_plans (profile_id, plan_key, how, starts_at, until, extra_businesses, extra_team_places, set_by, set_at)
  values (p_profile, p_plan, case when p_plan is not null then 'comp' end, now(), p_until,
          coalesce(old.extra_businesses, 0), coalesce(old.extra_team_places, 0), (select auth.uid()), clock_timestamp());
  perform private.admin_audit_add('admin_plan_set',
    jsonb_build_object('profile', p_profile, 'from', old.plan_key, 'to', p_plan, 'until', p_until));
  return private.member_plan_line(p_profile);
end $$;

create or replace function public.admin_plan_extra_set(p_profile uuid, p_businesses int, p_team_places int) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare old private.member_plans;
begin
  if not private.admin_can('plans') then raise exception 'admins only'; end if;
  if p_businesses is null or p_team_places is null or p_businesses not between 0 and 100 or p_team_places not between 0 and 100 then
    raise exception 'extras are from 0 to 100' using errcode = '22023'; end if;
  perform private.member_plan_hold(p_profile);
  select * into old from private.member_plan_newest(p_profile);
  insert into private.member_plans (profile_id, plan_key, how, starts_at, until, extra_businesses, extra_team_places, set_by, set_at)
  values (p_profile, old.plan_key, old.how, coalesce(old.starts_at, now()), old.until, p_businesses, p_team_places,
          (select auth.uid()), clock_timestamp());
  perform private.admin_audit_add('admin_plan_extra_set', jsonb_build_object('profile', p_profile,
    'from', jsonb_build_object('businesses', coalesce(old.extra_businesses, 0), 'team_places', coalesce(old.extra_team_places, 0)),
    'to', jsonb_build_object('businesses', p_businesses, 'team_places', p_team_places)));
  return private.member_plan_line(p_profile);
end $$;

-- One limit of one plan, by hand: no screen yet. A count stays a count and a yes or no stays one.
create or replace function public.admin_plan_limit_set(p_plan text, p_limit text, p_n int, p_yes boolean, p_period text) returns jsonb
language plpgsql volatile security definer set search_path to '' as $$
declare old private.plan_limits; new_values jsonb;
begin
  if not private.is_super_admin() then raise exception 'super admin only'; end if;
  select * into old from private.plan_limits where plan_key = p_plan and limit_key = p_limit for update;
  if not found then raise exception 'unknown plan or limit' using errcode = '22023'; end if;
  if (old.yes is null) <> (p_yes is null) then
    raise exception 'this limit is %', case when old.yes is null then 'a count' else 'a yes or no' end using errcode = '22023'; end if;
  update private.plan_limits set n = p_n, yes = p_yes, period = p_period, updated_at = clock_timestamp()
  where plan_key = p_plan and limit_key = p_limit;
  new_values := jsonb_build_object('n', p_n, 'yes', p_yes, 'period', p_period);
  perform private.admin_audit_add('admin_plan_limit_set', jsonb_build_object('plan', p_plan, 'limit', p_limit,
    'from', jsonb_build_object('n', old.n, 'yes', old.yes, 'period', old.period), 'to', new_values));
  return jsonb_build_object('plan', p_plan, 'limit', p_limit) || new_values;
end $$;

revoke all on function public.my_plan(), public.may_start(text, uuid), public.admin_plans(uuid[]),
  public.admin_plan_set(uuid, text, timestamptz), public.admin_plan_extra_set(uuid, int, int),
  public.admin_plan_limit_set(text, text, int, boolean, text) from public, anon;
grant execute on function public.my_plan(), public.may_start(text, uuid), public.admin_plans(uuid[]),
  public.admin_plan_set(uuid, text, timestamptz), public.admin_plan_extra_set(uuid, int, int),
  public.admin_plan_limit_set(text, text, int, boolean, text) to authenticated;
