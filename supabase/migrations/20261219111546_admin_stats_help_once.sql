-- Admin Stats stays fast as the activity log grows (review fixes, ticket 22; code review 12, finding 1), 19 Dec 2026.
--
-- public.admin_stats is made again with only its help panel (the 'help' key) rewritten. Before, the panel ran five
-- sub-queries per article, three of which (did_after, did_without, not_readers) read the whole period's activity again
-- for every article, two of them with a nested search of it inside. On staging, 56,000 activity rows with 133 help
-- reads took 90 s; the same rows without help reads took 0.15 s. Now the help reads are read out of the period once,
-- the "did it" activity once, and each figure is worked out by joins and grouping.
--
-- Made from the live body (staging's, read 19 Dec), which is the file 20261204063945_admin_stats.sql less one comment
-- on the line "did as (". Nothing else changes: every other panel is character for character as it is live,
-- private.help_did is untouched, and the name, arguments, answer, security definer, search_path and grants are the
-- same. Every number is the same for the same data, the null-article case included. The only change in the answer:
-- articles with the same number of reads now come back in a fixed order (by slug) instead of any order.
-- Safe to run twice.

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
        from evs e left join public.businesses b on b.id = e.business_id order by e.starts_at desc limit 100) x), '[]'::jsonb),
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
