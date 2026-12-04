-- Round 2, step 4c: Tim's stats. One call works out every panel for a period and, optionally, a city.
-- Admins only. Totals only: nothing here names a member.
-- What "did it" means after reading each help article: the kinds of activity that article is about
create or replace function private.help_did(p_slug text)
returns text[] language sql immutable set search_path = ''
as $$ select case p_slug
  when 'your-card' then array['share_%']
  when 'getting-started' then array['share_%', 'profile_create']
  when 'connecting-following-and-introductions' then array['connect_%', 'introduce', 'follow_%']
  when 'contacts-members-and-non-members' then array['contact_add', 'connect_%']
  when 'notes-and-how-you-met' then array['conversation_add', 'note_save']
  when 'your-network-and-search' then array['introduce']
  when 'events-and-your-event-log' then array['rsvp_%', 'log_event_add']
  when 'rsvps-series-and-regulars' then array['rsvp_%']
  when 'running-events' then array['event_create', 'check_in']
  when 'settings-and-your-account' then array['setting_%', 'new_codes', 'feedback_send']
  when 'businesses-and-offices' then array['follow_business']
  when 'privacy-who-sees-what' then array['setting_%']
  else array['zz_never'] end $$;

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
  did as (   -- which kinds of thing each active member did, grouped the way the stats page shows them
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
        from evs e left join public.businesses b on b.id = e.business_id order by e.starts_at desc limit 100) x), '[]'::jsonb),
    'members_by_month', coalesce((select jsonb_agg(jsonb_build_object('month', m, 'total', (select count(*) from mem where created_at < m + interval '1 month')) order by m)
        from generate_series(date_trunc('month', now()) - interval '11 months', date_trunc('month', now()), interval '1 month') m), '[]'::jsonb),
    'help', coalesce((select jsonb_agg(x order by x.reads desc) from (
        select r.target as slug, max(h.title) as title,
          count(distinct r.profile_id) as readers,
          (select coalesce(sum(n), 0) from public.help_anon_reads ar where ar.slug = r.target and ar.day >= p_from and ar.day <= p_to) as anon_reads,
          count(*) as reads,
          (select count(*) from act n where n.kind = 'help_not_helpful' and n.target = r.target) as not_helpful,
          (select count(*) from act n where n.kind = 'help_helpful' and n.target = r.target) as helpful,
          (select count(distinct d.profile_id) from act d where d.kind like any (private.help_did(r.target))
             and exists (select 1 from act rr where rr.profile_id = d.profile_id and rr.kind = 'help_read' and rr.target = r.target and d.at > rr.at and d.at < rr.at + interval '7 days')) as did_after,
          (select count(distinct d.profile_id) from act d where d.kind like any (private.help_did(r.target))
             and not exists (select 1 from act rr where rr.profile_id = d.profile_id and rr.kind = 'help_read' and rr.target = r.target)) as did_without,
          (select count(*) from active a where not exists (select 1 from act rr where rr.profile_id = a.profile_id and rr.kind = 'help_read' and rr.target = r.target)) as not_readers
        from act r left join public.help_articles h on h.slug = r.target and h.locale = 'en'
        where r.kind = 'help_read' group by r.target) x), '[]'::jsonb),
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

