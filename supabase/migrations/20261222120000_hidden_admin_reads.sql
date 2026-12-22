-- Hidden events, ticket 07: Tim's admin screens count a hidden event without showing it, and link_health() watches a
-- hidden event's link. Database only: nothing on screen changes, and no key of any answer changes name or type.
-- Spec: vault App/Tickets/hidden-events/spec.md, user story 14 and "Implementation decisions" (app admins get no special
-- reading: Tim and staff see a hidden event only as its readers do, and in the admin stats' totals).
--
-- What changes
--   1. public.admin_stats: its list of events leaves out a hidden event unless private.can_see_event says yes for the
--      admin asking. Every total stays as it was: hidden events, their RSVPs and check-ins are still counted. Made from
--      its latest file (20261219111546_admin_stats_help_once.sql); one condition is new, the rest is the same text.
--   2. public.admin_signups_page: a sign-up's 'event' (id and title) is null when the event is hidden and the admin asking
--      isn't one of its readers. The sign-up itself, how it came in and who brought them stay. The stored row isn't
--      touched. Made from 20261207043843_admin_tables_7b.sql; one condition is new, the rest is the same text.
--   3. public.link_health(): one more check. Inside its rolled-back part it makes a business and a hidden event and opens
--      the event's link with public_event as a stranger. The private answer is healthy. A problem each: no answer (as if
--      the event were missing), the event itself coming back, strangers not allowed to ask, and an error. Patched in
--      place, as earlier files patched it, so everything else in it stays as it is.
-- Safe to run twice.

-- 1. Admin stats: the list of events ------------------------------------------------------------------------------------
create or replace function public.admin_stats(p_from date, p_to date, p_city text default null)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare
  t0 timestamptz := p_from::timestamptz; t1 timestamptz := (p_to + 1)::timestamptz;
  vcity text := nullif(btrim(coalesce(p_city, '')), '');
  res jsonb;
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  with
  mem as (select id, created_at from public.profiles where deleting_at is null and (vcity is null or public.profiles.city ilike vcity)),
  vis as (select v.* from public.visits v join mem on mem.id = v.profile_id where v.started_at >= t0 and v.started_at < t1),
  act as (select a.* from public.activity a join mem on mem.id = a.profile_id where a.at >= t0 and a.at < t1),
  active as (select distinct profile_id from vis),
  conns as (select c.* from public.connections c where c.status = 'accepted' and c.accepted_at >= t0 and c.accepted_at < t1
              and (vcity is null or exists (select 1 from mem where mem.id in (c.requester, c.addressee)))),
  evs as (select e.* from public.events e where e.starts_at >= t0 and e.starts_at < t1 and not coalesce(e.cancelled, false)
              and (vcity is null or e.city ilike vcity)),
  shares as (select s.* from public.card_shares s join public.cards c on c.id = s.card_id join mem on mem.id = c.profile_id
              where s.created_at >= t0 and s.created_at < t1),
  did as (
    select profile_id, case
      when kind like 'share_%' then 'share' when kind like 'rsvp_%' then 'rsvp'
      when kind in ('contact_add', 'connect_request', 'connect_accept', 'connect_scan') then 'contact'
      when kind in ('conversation_add', 'note_save') then 'conversation'
      when kind = 'follow_business' then 'follow' when kind = 'help_read' then 'help' end as grp
    from act)
  select jsonb_build_object(
    'tiles', jsonb_build_object(
      'members', (select count(*) from mem where created_at < t1),
      'active', (select count(*) from active),
      'new_members', (select count(*) from mem where created_at >= t0 and created_at < t1),
      'new_invited', (select count(*) from mem join auth.users u on u.id = mem.id join public.signups s on lower(s.email) = lower(u.email)
                      where mem.created_at >= t0 and mem.created_at < t1 and coalesce(s.invited_by, s.invite_code) is not null),
      'connections', (select count(*) from conns),
      'by_scan', (select count(*) from conns where source = 'scan'),
      'events', (select count(*) from evs),
      'event_businesses', (select count(distinct business_id) from evs),
      'rsvps', (select count(*) from public.rsvps r join evs on evs.id = r.event_id where r.status in ('going', 'maybe')),
      'checked_in', (select count(*) from public.rsvps r join evs on evs.id = r.event_id where r.checked_in_at is not null)),
    'after', (select jsonb_build_object('active', count(distinct a.profile_id),
        'share', count(distinct d.profile_id) filter (where d.grp = 'share'),
        'rsvp', count(distinct d.profile_id) filter (where d.grp = 'rsvp'),
        'contact', count(distinct d.profile_id) filter (where d.grp = 'contact'),
        'conversation', count(distinct d.profile_id) filter (where d.grp = 'conversation'),
        'follow', count(distinct d.profile_id) filter (where d.grp = 'follow'),
        'help', count(distinct d.profile_id) filter (where d.grp = 'help'),
        'nothing', (select count(*) from active x where not exists (select 1 from did where did.profile_id = x.profile_id and did.grp is not null)))
      from active a left join did d on d.profile_id = a.profile_id),
    'weeks', coalesce((select jsonb_agg(jsonb_build_object('week', w, 'scan', s, 'request', r, 'intro', i) order by w) from (
        select date_trunc('week', d)::date as w,
          (select count(*) from conns where date_trunc('week', accepted_at) = date_trunc('week', d) and source = 'scan') as s,
          (select count(*) from conns where date_trunc('week', accepted_at) = date_trunc('week', d) and source is distinct from 'scan') as r,
          (select count(*) from public.introductions i where date_trunc('week', i.created_at) = date_trunc('week', d)
             and (vcity is null or exists (select 1 from mem where mem.id in (i.person_a, i.person_b)))) as i
        from generate_series(date_trunc('week', t0), least(t1, now()) - interval '1 second', interval '1 week') d
        limit 60) x), '[]'::jsonb),
    'shares', coalesce((select jsonb_agg(jsonb_build_object('method', method, 'shares', n, 'opened', o, 'connected', c, 'joined', j) order by n desc) from (
        select s.method, count(*) as n,
          count(*) filter (where exists (select 1 from public.card_opens co where co.share_id = s.id)) as o,
          (select count(*) from public.connections c where c.via_share in (select id from shares s2 where s2.method = s.method)) as c,
          (select count(*) from public.connections c join shares s2 on s2.id = c.via_share
             join public.profiles p on p.id in (c.requester, c.addressee) and p.id <> s2.sharer_id
             where s2.method = s.method and p.created_at > s2.created_at) as j
        from shares s group by s.method) x), '[]'::jsonb),
    'opens', (select count(*) from public.card_opens o join shares s on s.id = o.share_id),
    'events', coalesce((select jsonb_agg(x order by x.starts_at desc) from (
        select e.id, e.title, e.starts_at, e.timezone, b.name as business,
          (select count(*) from public.rsvps r where r.event_id = e.id and r.status in ('going', 'maybe')) as rsvps,
          (select count(*) from public.rsvps r where r.event_id = e.id and r.checked_in_at is not null) as checked_in,
          (select count(*) from public.connections c where c.event_id = e.id and c.status = 'accepted') as connections
        from evs e left join public.businesses b on b.id = e.business_id
        where e.visibility is distinct from 'hidden' or private.can_see_event(e.id)   -- a hidden event is named only to its readers; the tiles count it
        order by e.starts_at desc limit 100) x), '[]'::jsonb),
    'members_by_month', coalesce((select jsonb_agg(jsonb_build_object('month', m, 'total', (select count(*) from mem where created_at < m + interval '1 month')) order by m)
        from generate_series(date_trunc('month', now()) - interval '11 months', date_trunc('month', now()), interval '1 month') m), '[]'::jsonb),
    'help', coalesce((   -- the help reads are read out of act once; each figure is worked out by joins, not a re-read per article
        with hr as materialized (select profile_id, target, at from act where kind = 'help_read'),
        -- which kinds of activity count as "did it" for each article read (help_did), matched once per kind
        did_kinds as materialized (select s.slug, k.kind from (select distinct target as slug from hr) s
                                     join (select distinct kind from act) k on k.kind like any (private.help_did(s.slug))),
        dids as materialized (select k.slug, d.profile_id, d.at from did_kinds k join act d on d.kind = k.kind),
        read_by as materialized (select distinct target as slug, profile_id from hr where target is not null),
        after_n as materialized (select dd.slug, count(distinct dd.profile_id) as n from dids dd
                                   join hr rr on rr.profile_id = dd.profile_id and rr.target = dd.slug and dd.at > rr.at and dd.at < rr.at + interval '7 days'
                                   group by dd.slug),
        without_n as materialized (select dd.slug, count(distinct dd.profile_id) as n from dids dd
                                     where not exists (select 1 from read_by rb where rb.profile_id = dd.profile_id and rb.slug = dd.slug)
                                     group by dd.slug),
        readers_active as materialized (select rb.slug, count(*) as n from read_by rb join active a on a.profile_id = rb.profile_id group by rb.slug),
        votes as materialized (select target as slug, count(*) filter (where kind = 'help_not_helpful') as not_helpful,
                                 count(*) filter (where kind = 'help_helpful') as helpful
                               from act where kind in ('help_not_helpful', 'help_helpful') and target is not null group by target)
        select jsonb_agg(x order by x.reads desc, x.slug) from (
        select r.target as slug, max(h.title) as title,
          count(distinct r.profile_id) as readers,
          (select coalesce(sum(n), 0) from public.help_anon_reads ar where ar.slug = r.target and ar.day >= p_from and ar.day <= p_to) as anon_reads,
          count(*) as reads,
          coalesce((select v.not_helpful from votes v where v.slug = r.target), 0) as not_helpful,
          coalesce((select v.helpful from votes v where v.slug = r.target), 0) as helpful,
          coalesce((select an.n from after_n an where an.slug = r.target), 0) as did_after,
          -- "is not distinct from": a read with no article name counts every "did it" as done without reading, as before
          coalesce((select wn.n from without_n wn where wn.slug is not distinct from r.target), 0) as did_without,
          (select count(*) from active) - coalesce((select ra.n from readers_active ra where ra.slug = r.target), 0) as not_readers
        from hr r left join public.help_articles h on h.slug = r.target and h.locale = 'en'
        group by r.target) x), '[]'::jsonb),
    'missed', coalesce((select jsonb_agg(jsonb_build_object('q', q, 'n', n) order by n desc) from (
        select q, sum(n) as n from public.help_missed_searches where day >= p_from and day <= p_to group by q order by sum(n) desc limit 10) x), '[]'::jsonb),
    'feedback', jsonb_build_object(
      'unread', (select count(*) from public.feedback where read_at is null),
      'bugs', (select count(distinct f.id) from public.feedback f join public.feedback_tag_links l on l.feedback_id = f.id join public.feedback_tags t on t.id = l.tag_id
               where lower(t.name) like 'bug%' and f.created_at >= t0 and f.created_at < t1),
      'top', coalesce((select jsonb_agg(x order by x.members desc) from (
          select t.id, t.name, count(distinct coalesce(f.profile_id::text, f.from_email)) as members
          from public.feedback_tags t join public.feedback_tag_links l on l.tag_id = t.id join public.feedback f on f.id = l.feedback_id
          where t.kind = 'feature' and f.status <> 'done' group by t.id, t.name order by members desc limit 5) x), '[]'::jsonb)),
    'cities', coalesce((select jsonb_agg(c order by n desc) from (select city as c, count(*) as n from public.profiles where city is not null and deleting_at is null group by city order by count(*) desc limit 30) x), '[]'::jsonb)
  ) into res;
  return res;
end $$;
revoke all on function public.admin_stats(date, date, text) from public, anon;
grant execute on function public.admin_stats(date, date, text) to authenticated;

-- 2. Join requests: the event a sign-up came through ----------------------------------------------------------------------
create or replace function public.admin_signups_page(p_status text default 'waiting', p_q text default null,
  p_via text default null, p_city text default null, p_sort text default 'created_at', p_dir text default 'desc',
  p_limit int default 50, p_offset int default 0) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare pat text := private.admin_like(p_q); dsc boolean := private.admin_desc(p_dir); lim int := least(greatest(coalesce(p_limit, 50), 1), 200);
  r jsonb;
begin
  if not private.admin_can('signups') then raise exception 'admins only'; end if;
  if coalesce(p_status, 'waiting') not in ('waiting', 'approved', 'declined', 'all') then raise exception 'bad status'; end if;
  if coalesce(p_sort, 'created_at') not in ('created_at', 'name', 'email', 'city', 'came_via', 'status') then raise exception 'bad sort'; end if;
  with base as (
    select s.*, private.signup_status(s) as st, p.id as pid, p.handle as phandle
    from public.signups s
    left join auth.users u on lower(u.email) = lower(s.email)
    left join public.profiles p on p.id = u.id),
  filt as (
    select b.*,
      case coalesce(p_sort, 'created_at')
        when 'name' then lower(concat_ws(' ', b.first_name, b.last_name))
        when 'email' then lower(b.email)
        when 'city' then lower(coalesce(b.city, ''))
        when 'came_via' then coalesce(b.came_via, 'website')
        when 'status' then b.st
        else to_char(b.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US') end as k
    from base b
    where (p_via is null or coalesce(b.came_via, 'website') = p_via)
      and (p_city is null or b.city = p_city)
      and (pat is null or concat_ws(' ', b.first_name, b.last_name, b.email, b.work_email, b.company, b.city, b.roles) ilike pat)),
  pg as (
    select * from (select f.*, row_number() over (order by case when dsc then f.k end desc nulls last, case when not dsc then f.k end asc nulls last,
        f.created_at desc, f.id) as ord
      from filt f where coalesce(p_status, 'waiting') = 'all' or f.st = p_status) n
    where ord > greatest(coalesce(p_offset, 0), 0) and ord <= greatest(coalesce(p_offset, 0), 0) + lim)
  select jsonb_build_object(
    'counts', (select jsonb_build_object('waiting', count(*) filter (where st = 'waiting'), 'approved', count(*) filter (where st = 'approved'),
                 'declined', count(*) filter (where st = 'declined'), 'all', count(*)) from filt),
    'total', (select count(*) from filt where coalesce(p_status, 'waiting') = 'all' or st = p_status),
    'vias', coalesce((select jsonb_agg(distinct coalesce(came_via, 'website')) from base), '[]'::jsonb),
    'cities', coalesce((select jsonb_agg(c order by c) from (select distinct city c from base where nullif(city, '') is not null) x), '[]'::jsonb),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'id', x.id, 'created_at', x.created_at, 'first_name', x.first_name, 'last_name', x.last_name, 'email', x.email,
        'work_email', x.work_email, 'company', x.company, 'city', x.city, 'roles', x.roles, 'linkedin', x.linkedin,
        'heard_about', coalesce(x.heard_about, x.invited_by), 'host_interest', x.host_interest, 'share_interest', x.share_interest,
        'topics', x.topics, 'status', x.st, 'approved', x.approved, 'declined_at', x.declined_at, 'decided_at', x.decided_at,
        'decided_by', case when x.decided_by is not null then private.person_name(x.decided_by) end,
        'has_card', x.pid is not null, 'handle', x.phandle, 'welcome_sent_at', x.welcome_sent_at,
        'came_via', coalesce(x.came_via, 'website'),
        'brought_by', case when x.brought_by is not null then (select jsonb_build_object('name', private.person_name(p.id), 'handle', p.handle)
                            from public.profiles p where p.id = x.brought_by) end,
        'event', case when x.event_id is not null then (select jsonb_build_object('id', e.id, 'title', e.title) from public.events e where e.id = x.event_id
                            and (e.visibility is distinct from 'hidden' or private.can_see_event(e.id))) end,   -- a hidden event: only to its readers
        'card_week', case when x.card_id is not null then (select count(*) from public.signups o where o.card_id = x.card_id
                            and o.created_at > x.created_at - interval '7 days' and o.created_at <= x.created_at) end,
        'held', x.card_id is not null and (select count(*) from public.signups o where o.card_id = x.card_id
                            and o.created_at > x.created_at - interval '7 days' and o.created_at <= x.created_at) >= 20)
      order by x.ord) from pg x), '[]'::jsonb)) into r;
  perform private.admin_audit_add('admin_signups_page', jsonb_build_object('status', p_status, 'q', p_q is not null, 'offset', p_offset));
  return r;
end $$;
revoke all on function public.admin_signups_page(text, text, text, text, text, text, int, int) from public, anon;
grant execute on function public.admin_signups_page(text, text, text, text, text, text, int, int) to authenticated;

-- 3. link_health(): a hidden event's link ---------------------------------------------------------------------------------
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
  anchor text := '    raise exception using errcode = ''P0099'', message = ''rollback'';';
begin
  if position('a hidden event''''s link' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'link_health: its rollback line was not found once'; end if;
    d := replace(d, anchor, '    -- a hidden event, opened by a stranger: the private answer, never "no such event" and never the event
    declare hb uuid; hc jsonb; begin
      n := n + 1;
      insert into businesses (name, handle, created_by) values (''Health check'', ''zzhealthh'' || substr(replace(b::text, ''-'', ''''), 1, 8), a) returning id into hb;
      insert into events (host_id, business_id, title, starts_at, timezone, visibility) values (a, hb, ''Health check hidden'', now() + interval ''1 day'', ''UTC'', ''hidden'') returning id into ev;
      perform set_config(''request.jwt.claims'', ''{"role":"anon"}'', true);
      hc := public_event(ev);
      if not has_function_privilege(''anon'', ''public.public_event(uuid)'', ''EXECUTE'') then problems := problems || text ''strangers cannot open event links'';
      elsif hc is null then problems := problems || text ''a hidden event''''s link says there is no such event'';
      elsif hc -> ''private'' is distinct from ''true''::jsonb or hc ?| array[''id'', ''title'', ''starts_at'', ''venue'', ''city'', ''address'', ''description''] then
        problems := problems || text ''a hidden event''''s link shows the event to a stranger''; end if;
    exception when others then problems := problems || (''a hidden event''''s link check broke: '' || sqlerrm);
    end;
' || anchor);
    execute d;
  end if;
end $patch$;
