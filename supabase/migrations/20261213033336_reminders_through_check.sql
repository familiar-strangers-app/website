-- Event reminders go through the one check (review fixes, ticket 35: B 11), 14 Dec 2026.
--
-- Before this, public.reminders_due() (in the baseline; it lived only in the database until 11 Dec) read nothing but
-- the RSVP or series place: members with all emails off, on snooze, being deleted, or whose address bounced or
-- complained still got the reminder, it carried no way to stop it, and nothing claimed a row before sending (a send
-- whose mark failed went again the next hour). Tim, 11 Dec: reminders are their own kind, on by default, respecting
-- all off, snooze and blocks, with an unsubscribe link.
--
-- What changes
--   * private.message_kinds gets 'reminders': chosen, its own consent scope, on by default (no sender: a reminder is
--     about an event the member said they're going to, so a mute or holiday from its host doesn't stop it).
--   * email_consents takes the scope 'reminders' (Settings' new switch writes it through set_email_kind, as the others
--     do); my_email_prefs() returns 'reminders' (on when no choice was made). A new key; nothing else in its answer moves.
--   * The stop link: email_links takes one token per member for reminders (kind 'reminders', sender_kind 'app', no
--     sender), made by private.reminder_link(). email_stop(token) with it turns reminders off (a consent row, source
--     email_link; a second press adds nothing) and answers {ok, kind: 'reminders'}. The email-stop edge function (the
--     List-Unsubscribe one-click POST) and the stop page call the same email_stop, so no second scheme. The signed-out
--     choices page (email_choices, email_choice_set) refuses a reminder token: the reminder email doesn't link there,
--     and turning reminders back on is in Settings.
--   * private.email_turn_off / email_turn_on understand {what: 'reminders'} (a consent row, like 'all').
--   * private.reminders_claim(lim): the rules, in one place. Events 20 to 26 hours away and not cancelled; an RSVP going
--     or maybe, or a series regular who didn't say not going (as before); then the one check (kind 'reminders',
--     email); then the claim: an insert into reminders_sent that only one run can win, so two overlapping runs never
--     hand out the same reminder. A reminder the check refuses isn't claimed: it's asked again next hour while the event
--     is in the window, so turning emails back on in time still brings it.
--   * public.reminder_emails_due(lim): what the new `reminders` edge function calls; each row adds its stop_token.
--     public.reminders_due() keeps its arguments and answer (the deployed function calls it until the deploy) and is
--     now the same claim without a token. public.mark_reminder_sent stays as it was: after the claim it changes nothing.
--
-- Left for other tickets: retries, attempts, give-up and Resend's idempotency key (ticket 16); the in-app "Today" line
-- (ticket 20); pacing big events (CLAUDE.md "send reminder emails in batches").
--
-- The reminder rules in the repo (checked on staging 13 Dec): reminders_sent, reminders_due and mark_reminder_sent are
-- in 20261201000001_baseline.sql; the job `event-reminders` is in 20261206034944_project_url_setting.sql. No reminder
-- trigger exists.
--
-- New column grants: none (email_links and email_consents gain no columns). Safe to run twice.

-- ---------- 1. the kind ----------
insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about) values
  ('reminders', 'chosen', 'reminders', true, false, 'The email the day before an event the member RSVPed going or maybe to, or is a regular of. On by default; all off, snooze, blocks and deletion stop it; no sender, so a mute or holiday from the host doesn''t.')
on conflict (kind) do update set class = excluded.class, consent_scope = excluded.consent_scope,
  default_on = excluded.default_on, follow_switch = excluded.follow_switch, about = excluded.about;

-- ---------- 2. the consent and the stop link ----------
alter table public.email_consents drop constraint if exists email_consents_scope_check;
alter table public.email_consents add constraint email_consents_scope_check check (scope in ('all', 'invites', 'news', 'reminders'));

-- one reminder link per member: kind 'reminders', sender_kind 'app', no sender
alter table public.email_links alter column sender_id drop not null;
alter table public.email_links drop constraint if exists email_links_kind_check;
alter table public.email_links add constraint email_links_kind_check check (kind in ('invites', 'news', 'reminders'));
alter table public.email_links drop constraint if exists email_links_sender_kind_check;
alter table public.email_links add constraint email_links_sender_kind_check check (sender_kind in ('business', 'person', 'app'));
alter table public.email_links drop constraint if exists email_links_app_shape;
alter table public.email_links add constraint email_links_app_shape
  check ((kind = 'reminders') = (sender_kind = 'app') and (sender_kind = 'app') = (sender_id is null));
create unique index if not exists email_links_reminders_key on public.email_links (profile_id) where kind = 'reminders';

create or replace function private.reminder_link(p_profile uuid) returns uuid
language plpgsql security definer set search_path to '' as $$
declare tk uuid;
begin
  insert into public.email_links (profile_id, sender_kind, sender_id, kind) values (p_profile, 'app', null, 'reminders')
  on conflict (profile_id) where kind = 'reminders' do nothing;
  select l.token into tk from public.email_links l where l.profile_id = p_profile and l.kind = 'reminders';
  return tk;
end $$;

-- Off and back on: 'all' and 'reminders' are consent rows; the rest are about one sender (unchanged).
create or replace function private.email_turn_on(p_profile uuid, p_action jsonb, p_source text) returns void
language plpgsql security definer set search_path = '' as $$
declare w text := p_action->>'what'; sk text := p_action->>'sender_kind'; sid uuid := (p_action->>'sender_id')::uuid;
begin
  if w in ('all', 'reminders') then
    insert into public.email_consents (profile_id, email, scope, granted, source, wording)
    select p_profile, lower(u.email), w, true, p_source, null from auth.users u where u.id = p_profile;
    return;
  end if;
  if sk = 'business' and exists (select 1 from public.business_follows where profile_id = p_profile and business_id = sid) then
    if w = 'invites' then update public.business_follows set event_invites = true where profile_id = p_profile and business_id = sid;
    elsif w = 'news' then update public.business_follows set news = true where profile_id = p_profile and business_id = sid; end if;
  end if;
  delete from public.hear_from where profile_id = p_profile and sender_kind = sk and sender_id = sid and kind in (w, 'all');
end $$;

create or replace function private.email_turn_off(p_profile uuid, p_action jsonb, p_source text) returns void
language plpgsql security definer set search_path = '' as $$
declare w text := p_action->>'what'; sk text := p_action->>'sender_kind'; sid uuid := (p_action->>'sender_id')::uuid;
begin
  if w in ('all', 'reminders') then
    insert into public.email_consents (profile_id, email, scope, granted, source, wording)
    select p_profile, lower(u.email), w, false, p_source, null from auth.users u where u.id = p_profile;
    return;
  end if;
  if sk = 'business' and exists (select 1 from public.business_follows where profile_id = p_profile and business_id = sid) then
    if w = 'invites' then update public.business_follows set event_invites = false where profile_id = p_profile and business_id = sid;
    elsif w = 'news' then update public.business_follows set news = false where profile_id = p_profile and business_id = sid; end if;
    return;
  end if;
  insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
  values (p_profile, sk, sid, w, 'muted', null, p_source)
  on conflict (profile_id, sender_kind, sender_id, kind) do update set state = 'muted', until = null, source = excluded.source, updated_at = now();
end $$;

-- The stop links: a member's reminder link (new), then guests' and members' sender links as before (groups_all_kinds).
create or replace function public.email_stop(p_token uuid)
 returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare l record; g record; nm text;
begin
  select * into l from public.email_links where token = p_token;
  if l.token is not null and l.kind = 'reminders' then
    -- one press is enough: a second (a mail app's one-click, then the link) adds no row
    if coalesce(private.newest_consent(l.profile_id, 'reminders'), true) then
      perform private.email_turn_off(l.profile_id, jsonb_build_object('what', 'reminders'), 'email_link');
    end if;
    update public.email_links set used_at = now() where token = p_token;
    return jsonb_build_object('ok', true, 'kind', 'reminders');
  end if;
  if l.token is null then
    select * into g from public.guest_email_links where token = p_token;
    if g.token is null then return jsonb_build_object('ok', false); end if;
    if g.sender_kind = 'all' then
      insert into public.email_blocks (email, reason) values (g.email, 'unsubscribed')
      on conflict (email) do update set reason = 'unsubscribed', detail = null, created_at = now(), cleared_at = null, cleared_by = null
        where email_blocks.cleared_at is not null;
    else
      insert into public.guest_email_stops (email, sender_kind, sender_id) values (g.email, g.sender_kind, g.sender_id) on conflict do nothing;
    end if;
    update public.guest_email_links set used_at = now() where token = p_token;
    nm := case g.sender_kind when 'business' then (select name from public.businesses where id = g.sender_id)
                             when 'person' then private.person_name(g.sender_id) end;
    return jsonb_build_object('ok', true, 'guest', true, 'all', g.sender_kind = 'all', 'sender', nm, 'kind', 'invites');
  end if;
  if l.sender_kind = 'business' and l.kind = 'invites'
     and exists (select 1 from public.business_follows f where f.profile_id = l.profile_id and f.business_id = l.sender_id) then
    update public.business_follows set event_invites = false where profile_id = l.profile_id and business_id = l.sender_id;
  else
    insert into public.hear_from (profile_id, sender_kind, sender_id, kind, state, until, source)
    values (l.profile_id, l.sender_kind, l.sender_id, l.kind, 'muted', null, 'email_link')
    on conflict (profile_id, sender_kind, sender_id, kind)
    do update set state = 'muted', until = null, source = 'email_link', updated_at = now();
  end if;
  update public.email_links set used_at = now() where token = p_token;
  nm := case when l.sender_kind = 'business' then (select name from public.businesses where id = l.sender_id)
             else (select trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')) from public.profiles where id = l.sender_id) end;
  return jsonb_build_object('ok', true, 'sender', nm, 'kind', l.kind);
end $function$;

-- The signed-out choices page is about one sender: a reminder token opens nothing there (otherwise unchanged).
create or replace function public.email_choices(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare l record; follows boolean;
begin
  select * into l from public.email_links where token = p_token;
  if l.token is null or l.kind = 'reminders' then return jsonb_build_object('ok', false); end if;
  follows := l.sender_kind = 'business' and exists (select 1 from public.business_follows where profile_id = l.profile_id and business_id = l.sender_id);
  return jsonb_build_object('ok', true, 'sender_kind', l.sender_kind, 'follows', follows,
    'sender', case when l.sender_kind = 'business' then (select name from public.businesses where id = l.sender_id) else private.person_name(l.sender_id) end,
    'email', private.mask_email((select email from auth.users where id = l.profile_id)),
    'invites', private.sender_on(l.profile_id, l.sender_kind, l.sender_id, 'invites'),
    'news', case when follows then private.sender_on(l.profile_id, l.sender_kind, l.sender_id, 'news') end,
    'all', coalesce(private.newest_consent(l.profile_id, 'all'), true));
end $$;

create or replace function public.email_choice_set(p_token uuid, p_what text, p_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l record; act jsonb; st text;
begin
  select * into l from public.email_links where token = p_token;
  if l.token is null or l.kind = 'reminders' or p_what not in ('invites', 'news', 'all') then return jsonb_build_object('ok', false); end if;
  act := case when p_what = 'all' then jsonb_build_object('what', 'all')
              else jsonb_build_object('what', p_what, 'sender_kind', l.sender_kind, 'sender_id', l.sender_id) end;
  if not p_on then
    perform private.email_turn_off(l.profile_id, act, 'email_link');
    return jsonb_build_object('ok', true, 'status', 'off');
  end if;
  st := private.email_confirm_request(l.profile_id, act);
  return jsonb_build_object('ok', true, 'status', st);
end $$;

-- ---------- 3. Settings ----------
-- my_email_prefs as in wire_4_following, with 'reminders' (on when no choice was made: the kind's own default).
create or replace function public.my_email_prefs() returns jsonb
language sql stable security definer set search_path = '' as $$
  with me as (select (select auth.uid()) as id),
  senders as (
    select 'business'::text as sk, f.business_id as sid from public.business_follows f, me where f.profile_id = me.id
    union select h.sender_kind, h.sender_id from public.hear_from h, me where h.profile_id = me.id and h.kind <> 'promos'
  )
  select case when (select id from me) is null then null else jsonb_build_object(
    'all', coalesce(private.newest_consent((select id from me), 'all'), true),
    'invites', coalesce(private.newest_consent((select id from me), 'invites'), false),
    'news', coalesce(private.newest_consent((select id from me), 'news'), false),
    'reminders', coalesce(private.newest_consent((select id from me), 'reminders'),
                          (select k.default_on from private.message_kinds k where k.kind = 'reminders'), true),
    'snoozed_until', (select emails_snoozed_until from public.profile_private where id = (select id from me)),
    'senders', coalesce((select jsonb_agg(x order by lower(x->>'name')) from (
      select jsonb_build_object('sender_kind', s.sk, 'sender_id', s.sid,
        'name', case when s.sk = 'business' then b.name else private.person_name(s.sid) end,
        'handle', case when s.sk = 'business' then b.handle else p.handle end,
        'picture', case when s.sk = 'business' then b.logo_path else p.avatar_path end,
        'follows', f.business_id is not null, 'since', f.created_at,
        'invites', private.sender_on((select id from me), s.sk, s.sid, 'invites'),
        'news', case when f.business_id is not null then private.sender_on((select id from me), s.sk, s.sid, 'news') end,
        'muted', exists (select 1 from public.hear_from h where h.profile_id = (select id from me) and h.sender_kind = s.sk and h.sender_id = s.sid and h.state = 'muted' and h.kind <> 'promos'),
        'snoozed_until', (select max(h.until) from public.hear_from h where h.profile_id = (select id from me) and h.sender_kind = s.sk
                            and h.sender_id = s.sid and h.state = 'snoozed' and h.until > now()),
        'how', case
          when f.business_id is not null then 'follow'
          when s.sk = 'business' and exists (select 1 from public.business_members m where m.business_id = s.sid and m.profile_id = (select id from me)) then 'team'
          when s.sk = 'person' and exists (select 1 from public.connections c where c.status = 'accepted'
                 and ((c.requester = (select id from me) and c.addressee = s.sid) or (c.addressee = (select id from me) and c.requester = s.sid))) then 'contact'
          when s.sk = 'business' and exists (select 1 from public.rsvps r join public.events e on e.id = r.event_id
                 where r.profile_id = (select id from me) and e.business_id = s.sid) then 'event'
          else null end) as x
      from senders s
      left join public.businesses b on s.sk = 'business' and b.id = s.sid
      left join public.profiles p on s.sk = 'person' and p.id = s.sid
      left join public.business_follows f on s.sk = 'business' and f.business_id = s.sid and f.profile_id = (select id from me)
      where (s.sk = 'business' and b.id is not null) or (s.sk = 'person' and p.id is not null)) y), '[]'::jsonb)) end;
$$;

-- ---------- 4. the reminders: the check, then the claim ----------
-- Who gets a reminder (as reminders_due always had it), asked of the one check, then claimed by an insert only one run
-- can win. lim null: no limit (what reminders_due() always did).
create or replace function private.reminders_claim(lim integer)
returns table (event_id uuid, profile_id uuid, email text, first_name text, locale text, title text, starts_at timestamptz,
  timezone text, venue text, address text, city text, series_id uuid, regular boolean)
language sql volatile security definer set search_path to '' as $$
  with due as (
    select e.* from public.events e
    where not coalesce(e.cancelled, false) and e.starts_at between now() + interval '20 hours' and now() + interval '26 hours'
  ), who as (
    select d.id as event_id, r.profile_id, false as regular from due d join public.rsvps r on r.event_id = d.id and r.status in ('going', 'maybe')
    union
    select d.id, sr.profile_id, true from due d join public.series_regulars sr on sr.series_id = d.series_id
      where not exists (select 1 from public.rsvps r where r.event_id = d.id and r.profile_id = sr.profile_id and r.status = 'not_going')
  ), one as (
    select distinct on (w.event_id, w.profile_id) w.event_id, w.profile_id, u.email::text as email, p.first_name, p.locale,
           d.title, d.starts_at, d.timezone, d.venue, d.address, d.city, d.series_id, w.regular
    from who w join due d on d.id = w.event_id
    join public.profiles p on p.id = w.profile_id
    join auth.users u on u.id = w.profile_id
    where not exists (select 1 from public.reminders_sent s where s.event_id = w.event_id and s.profile_id = w.profile_id)
    order by w.event_id, w.profile_id, w.regular
  ), cand as (
    -- the one check: all off, the reminders switch, snooze, a bounce or complaint, an account being deleted
    select o.* from one o
    where private.may_send(o.profile_id, null, null, null, 'reminders', 'email')
    order by o.starts_at, o.event_id, o.profile_id
    limit lim
  ), claimed as (
    insert into public.reminders_sent (event_id, profile_id)
    select c.event_id, c.profile_id from cand c
    on conflict (event_id, profile_id) do nothing
    returning reminders_sent.event_id, reminders_sent.profile_id
  )
  select c.event_id, c.profile_id, c.email, c.first_name, c.locale, c.title, c.starts_at, c.timezone, c.venue, c.address,
         c.city, c.series_id, c.regular
  from cand c join claimed k on k.event_id = c.event_id and k.profile_id = c.profile_id;
$$;

-- What the deployed `reminders` function calls until the new one is deployed: same arguments and answer, now checked
-- and claimed (its mark_reminder_sent afterwards changes nothing).
create or replace function public.reminders_due()
 returns table (event_id uuid, profile_id uuid, email text, first_name text, locale text, title text, starts_at timestamptz,
   timezone text, venue text, address text, city text, series_id uuid, regular boolean)
 language sql volatile security definer set search_path to '' as $function$
  select * from private.reminders_claim(null);
$function$;

-- What the new `reminders` function calls: up to lim claimed reminders, each with its stop link's token.
create or replace function public.reminder_emails_due(lim integer default 200) returns jsonb
language sql volatile security definer set search_path to '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'event_id', c.event_id, 'profile_id', c.profile_id, 'email', c.email, 'first_name', c.first_name,
      'locale', coalesce(c.locale, 'en'), 'title', c.title, 'starts_at', c.starts_at, 'timezone', c.timezone,
      'venue', c.venue, 'address', c.address, 'city', c.city, 'series_id', c.series_id, 'regular', c.regular,
      'stop_token', private.reminder_link(c.profile_id))), '[]'::jsonb)
  from private.reminders_claim(least(greatest(coalesce(lim, 200), 1), 500)) c;
$$;

-- ---------- 5. who can call what ----------
revoke all on function private.reminder_link(uuid), private.reminders_claim(integer) from public, anon, authenticated;
revoke all on function public.reminder_emails_due(integer), public.reminders_due() from public, anon, authenticated;
grant execute on function public.reminder_emails_due(integer), public.reminders_due() to service_role;
