-- Invite emails (roadmap step 2, the last part), 6 Dec 2026.
-- Built on groups_2b_consent_hear_from (consent, who you hear from, one-click links, blocks, per-invite tracking)
-- and the design chat's email row ("Profile and card redesign" canvas): invite email with its footer, stop page,
-- signed-out choices, confirm email, Settings → Who you hear from, sender sheet, host invite numbers, Admin → Blocked.
--
-- 1. The sending job (edge function `emails`, every minute from pg_cron) asks invite_emails_due() for invites to
--    send, sends each through Resend and reports back with invite_email_sent() or invite_email_retry().
--    private.can_email() is checked for every one; an invite it refuses is never emailed (the guest still sees it
--    in the app). Only invites made in the last 2 days, for events that haven't started, are sent.
-- 2. Turning something back on from outside the app (the stop page, the signed-out choices) sends a confirm email
--    first: email_confirms holds the request; email_confirm(token) applies it. Turning things off applies at once.
-- 3. Signed-out choices from an email link: email_choices(token), email_choice_set(token, what, on).
-- 4. In the app: my_email_prefs() now returns one list of senders (followed businesses plus anyone muted or
--    snoozed, with how you're linked); set_sender_email() turns a kind on or off for one sender.
-- 5. Admin → Blocked addresses: admin_email_blocks(), admin_email_block_clear(key). Addresses come back partly
--    hidden; the key is a hash, so the full address never reaches the screen.

-- ---------- 1. the sending job ----------
alter table public.event_invites add column if not exists email_checked_at timestamptz;
create index if not exists event_invites_unsent_idx on public.event_invites (created_at) where emailed_at is null and email_checked_at is null;

create or replace function private.person_name(p uuid) returns text
language sql stable security definer set search_path = '' as $$
  select nullif(trim(coalesce(first_name, '') || ' ' || coalesce(last_name, '')), '') from public.profiles where id = p;
$$;

-- Claims up to lim invites (so two runs never send the same one) and returns what the email needs.
create or replace function public.invite_emails_due(lim integer default 40) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb; sk text; sid uuid;
begin
  for r in
    select i.event_id, i.profile_id, i.invited_by, i.business_id, i.message, i.link_token,
           e.title, e.translations, e.starts_at, e.ends_at, e.timezone, e.venue, e.city,
           u.email, p.first_name, coalesce(p.locale, 'en') as locale
    from public.event_invites i
    join public.events e on e.id = i.event_id
    join public.profiles p on p.id = i.profile_id
    join auth.users u on u.id = i.profile_id
    where i.emailed_at is null and i.email_checked_at is null
      and i.created_at > now() - interval '2 days'
      and e.starts_at > now() and not coalesce(e.cancelled, false)
    order by i.created_at
    limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of i skip locked
  loop
    update public.event_invites set email_checked_at = now() where event_id = r.event_id and profile_id = r.profile_id;
    sk := case when r.business_id is not null then 'business' else 'person' end;
    sid := coalesce(r.business_id, r.invited_by);
    if sid is null or r.email is null or not private.can_email(r.profile_id, 'invites', sk, sid) then continue; end if;
    out := out || jsonb_build_object(
      'event_id', r.event_id, 'profile_id', r.profile_id, 'email', r.email, 'first_name', r.first_name, 'locale', r.locale,
      'from_name', coalesce(private.person_name(r.invited_by), (select name from public.businesses where id = r.business_id)),
      'business', (select name from public.businesses where id = r.business_id),
      'sender_name', case when sk = 'business' then (select name from public.businesses where id = sid) else private.person_name(sid) end,
      'message', r.message, 'link_token', r.link_token,
      'stop_token', private.email_link(r.profile_id, sk, sid, 'invites'),
      'title', coalesce(r.translations -> r.locale ->> 'title', r.title),
      'starts_at', r.starts_at, 'ends_at', r.ends_at, 'timezone', r.timezone, 'venue', r.venue, 'city', r.city);
  end loop;
  return out;
end $$;

create or replace function public.invite_email_sent(p_event uuid, p_profile uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  update public.event_invites set emailed_at = now(), resend_id = p_resend_id where event_id = p_event and profile_id = p_profile;
$$;

-- Resend refused or the network failed: let the next run try again (within the 2-day window).
create or replace function public.invite_email_retry(p_event uuid, p_profile uuid) returns void
language sql security definer set search_path = '' as $$
  update public.event_invites set email_checked_at = null where event_id = p_event and profile_id = p_profile and emailed_at is null;
$$;

-- ---------- 2. confirm before turning something back on from outside the app ----------
create table if not exists public.email_confirms (
  token uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  action jsonb not null,          -- {"what":"invites"|"news"|"all", "sender_kind", "sender_id"} (no sender for "all")
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  resend_id text,
  used_at timestamptz,
  expires_at timestamptz not null default now() + interval '7 days'
);
create index if not exists email_confirms_profile_idx on public.email_confirms (profile_id, created_at desc);
create index if not exists email_confirms_unsent_idx on public.email_confirms (created_at) where sent_at is null;
alter table public.email_confirms enable row level security;   -- no grants: functions only

-- Turn one kind back on for one sender (or everything), wherever the request came from.
create or replace function private.email_turn_on(p_profile uuid, p_action jsonb, p_source text) returns void
language plpgsql security definer set search_path = '' as $$
declare w text := p_action->>'what'; sk text := p_action->>'sender_kind'; sid uuid := (p_action->>'sender_id')::uuid;
begin
  if w = 'all' then
    insert into public.email_consents (profile_id, email, scope, granted, source, wording)
    select p_profile, lower(u.email), 'all', true, p_source, null from auth.users u where u.id = p_profile;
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
  if w = 'all' then
    insert into public.email_consents (profile_id, email, scope, granted, source, wording)
    select p_profile, lower(u.email), 'all', false, p_source, null from auth.users u where u.id = p_profile;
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

-- Is this kind on for this sender? (Same rules as can_email, for one sender only.)
create or replace function private.sender_on(p_profile uuid, sk text, sid uuid, w text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.hear_from h where h.profile_id = p_profile and h.sender_kind = sk and h.sender_id = sid
                       and h.kind in ('all', w) and (h.state = 'muted' or h.until > now()))
     and not (sk = 'business' and exists (select 1 from public.business_follows f where f.profile_id = p_profile and f.business_id = sid
                and ((w = 'invites' and not f.event_invites) or (w = 'news' and not f.news))));
$$;

-- Queue a confirm email. At most one waiting per person and request an hour, so a forwarded link can't flood an inbox.
create or replace function private.email_confirm_request(p_profile uuid, p_action jsonb) returns text
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.email_confirms where profile_id = p_profile and action = p_action and used_at is null
             and created_at > now() - interval '1 hour') then
    return 'already_sent';
  end if;
  if (select count(*) from public.email_confirms where profile_id = p_profile and created_at > now() - interval '1 day') >= 5 then
    return 'too_many';
  end if;
  insert into public.email_confirms (profile_id, action) values (p_profile, p_action);
  return 'sent';
end $$;

create or replace function public.confirm_emails_due(lim integer default 40) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; out jsonb := '[]'::jsonb;
begin
  for r in
    select c.token, c.profile_id, c.action, u.email, coalesce(p.locale, 'en') as locale
    from public.email_confirms c join auth.users u on u.id = c.profile_id join public.profiles p on p.id = c.profile_id
    where c.sent_at is null and c.used_at is null and c.expires_at > now() and c.created_at > now() - interval '1 day'
    order by c.created_at limit least(greatest(coalesce(lim, 40), 1), 100)
    for update of c skip locked
  loop
    update public.email_confirms set sent_at = now() where token = r.token;
    -- a bounced or spam-marked address gets nothing, confirm emails included
    if exists (select 1 from public.email_blocks b where b.email = lower(r.email) and b.cleared_at is null) then continue; end if;
    out := out || jsonb_build_object('token', r.token, 'email', r.email, 'locale', r.locale, 'what', r.action->>'what',
      'sender', case r.action->>'sender_kind' when 'business' then (select name from public.businesses where id = (r.action->>'sender_id')::uuid)
                                             when 'person' then private.person_name((r.action->>'sender_id')::uuid) end);
  end loop;
  return out;
end $$;

create or replace function public.confirm_email_sent(p_token uuid, p_resend_id text) returns void
language sql security definer set search_path = '' as $$
  update public.email_confirms set resend_id = p_resend_id where token = p_token;
$$;

create or replace function public.confirm_email_retry(p_token uuid) returns void
language sql security definer set search_path = '' as $$
  update public.email_confirms set sent_at = null where token = p_token and used_at is null;
$$;

-- The link in the confirm email (no sign-in).
create or replace function public.email_confirm(p_token uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c record;
begin
  select * into c from public.email_confirms where token = p_token;
  if c.token is null or c.expires_at < now() then return jsonb_build_object('ok', false); end if;
  if c.used_at is null then
    perform private.email_turn_on(c.profile_id, c.action, 'email_link');
    update public.email_confirms set used_at = now() where token = p_token;
  end if;
  return jsonb_build_object('ok', true, 'what', c.action->>'what',
    'sender', case c.action->>'sender_kind' when 'business' then (select name from public.businesses where id = (c.action->>'sender_id')::uuid)
                                          when 'person' then private.person_name((c.action->>'sender_id')::uuid) end);
end $$;

-- ---------- 3. signed-out choices from an email link ----------
create or replace function private.mask_email(e text) returns text
language sql immutable set search_path = '' as $$
  select case when e is null or position('@' in e) = 0 then null
              else left(e, 1) || '••' || substr(e, position('@' in e)) end;
$$;

create or replace function public.email_choices(p_token uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare l record; follows boolean;
begin
  select * into l from public.email_links where token = p_token;
  if l.token is null then return jsonb_build_object('ok', false); end if;
  follows := l.sender_kind = 'business' and exists (select 1 from public.business_follows where profile_id = l.profile_id and business_id = l.sender_id);
  return jsonb_build_object('ok', true, 'sender_kind', l.sender_kind, 'follows', follows,
    'sender', case when l.sender_kind = 'business' then (select name from public.businesses where id = l.sender_id) else private.person_name(l.sender_id) end,
    'email', private.mask_email((select email from auth.users where id = l.profile_id)),
    'invites', private.sender_on(l.profile_id, l.sender_kind, l.sender_id, 'invites'),
    'news', case when follows then private.sender_on(l.profile_id, l.sender_kind, l.sender_id, 'news') end,
    'all', coalesce(private.newest_consent(l.profile_id, 'all'), true));
end $$;

-- Off: at once. On: a confirm email first (returns 'sent', 'already_sent' or 'too_many').
create or replace function public.email_choice_set(p_token uuid, p_what text, p_on boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l record; act jsonb; st text;
begin
  select * into l from public.email_links where token = p_token;
  if l.token is null or p_what not in ('invites', 'news', 'all') then return jsonb_build_object('ok', false); end if;
  act := case when p_what = 'all' then jsonb_build_object('what', 'all')
              else jsonb_build_object('what', p_what, 'sender_kind', l.sender_kind, 'sender_id', l.sender_id) end;
  if not p_on then
    perform private.email_turn_off(l.profile_id, act, 'email_link');
    return jsonb_build_object('ok', true, 'status', 'off');
  end if;
  st := private.email_confirm_request(l.profile_id, act);
  return jsonb_build_object('ok', true, 'status', st);
end $$;

-- ---------- 4. in the app ----------
-- One list of senders: businesses you follow, plus anyone you've muted or snoozed, with how you're linked.
create or replace function public.my_email_prefs() returns jsonb
language sql stable security definer set search_path = '' as $$
  with me as (select (select auth.uid()) as id),
  senders as (
    select 'business'::text as sk, f.business_id as sid from public.business_follows f, me where f.profile_id = me.id
    union select h.sender_kind, h.sender_id from public.hear_from h, me where h.profile_id = me.id
  )
  select case when (select id from me) is null then null else jsonb_build_object(
    'all', coalesce(private.newest_consent((select id from me), 'all'), true),
    'invites', coalesce(private.newest_consent((select id from me), 'invites'), false),
    'news', coalesce(private.newest_consent((select id from me), 'news'), false),
    'snoozed_until', (select emails_snoozed_until from public.profile_private where id = (select id from me)),
    'senders', coalesce((select jsonb_agg(x order by lower(x->>'name')) from (
      select jsonb_build_object('sender_kind', s.sk, 'sender_id', s.sid,
        'name', case when s.sk = 'business' then b.name else private.person_name(s.sid) end,
        'handle', case when s.sk = 'business' then b.handle else p.handle end,
        'picture', case when s.sk = 'business' then b.logo_path else p.avatar_path end,
        'follows', f.business_id is not null, 'since', f.created_at,
        'invites', private.sender_on((select id from me), s.sk, s.sid, 'invites'),
        'news', case when f.business_id is not null then private.sender_on((select id from me), s.sk, s.sid, 'news') end,
        'muted', exists (select 1 from public.hear_from h where h.profile_id = (select id from me) and h.sender_kind = s.sk and h.sender_id = s.sid and h.state = 'muted'),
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

-- Turn one kind on or off for one sender. In the app this needs no confirm email: you're signed in.
create or replace function public.set_sender_email(p_sender_kind text, p_sender_id uuid, p_kind text, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); act jsonb;
begin
  if uid is null then raise exception 'not signed in'; end if;
  if p_sender_kind not in ('business', 'person') or p_kind not in ('invites', 'news') then raise exception 'bad kind'; end if;
  act := jsonb_build_object('what', p_kind, 'sender_kind', p_sender_kind, 'sender_id', p_sender_id);
  if p_on then perform private.email_turn_on(uid, act, 'settings'); else perform private.email_turn_off(uid, act, 'settings'); end if;
end $$;

-- ---------- 5. admin: blocked addresses ----------
create or replace function public.admin_email_blocks() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('key', md5(b.email), 'email', private.mask_email(b.email), 'reason', b.reason,
      'why', coalesce(b.detail->'bounce'->>'message', b.detail->>'message', b.detail->>'subType'), 'created_at', b.created_at,
      'muted', (select string_agg(case when h.sender_kind = 'business' then (select name from public.businesses where id = h.sender_id)
                                       else private.person_name(h.sender_id) end, ', ')
                from public.hear_from h join auth.users u on u.id = h.profile_id
                where lower(u.email) = b.email and h.source = 'complaint'))
    order by b.created_at desc) from public.email_blocks b where b.cleared_at is null), '[]'::jsonb);
end $$;

create or replace function public.admin_email_block_clear(p_key text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_admin() then raise exception 'admins only'; end if;
  update public.email_blocks set cleared_at = now(), cleared_by = (select auth.uid()) where md5(email) = p_key and cleared_at is null;
end $$;

-- ---------- who can call what ----------
revoke all on function private.person_name(uuid), private.email_turn_on(uuid, jsonb, text), private.email_turn_off(uuid, jsonb, text),
  private.sender_on(uuid, text, uuid, text), private.email_confirm_request(uuid, jsonb), private.mask_email(text) from public, anon, authenticated;
revoke all on function public.invite_emails_due(integer), public.invite_email_sent(uuid, uuid, text), public.invite_email_retry(uuid, uuid),
  public.confirm_emails_due(integer), public.confirm_email_sent(uuid, text), public.confirm_email_retry(uuid),
  public.email_confirm(uuid), public.email_choices(uuid), public.email_choice_set(uuid, text, boolean),
  public.my_email_prefs(), public.set_sender_email(text, uuid, text, boolean),
  public.admin_email_blocks(), public.admin_email_block_clear(text) from public, anon, authenticated;
-- the email job (service role) only
grant execute on function public.invite_emails_due(integer), public.invite_email_sent(uuid, uuid, text), public.invite_email_retry(uuid, uuid),
  public.confirm_emails_due(integer), public.confirm_email_sent(uuid, text), public.confirm_email_retry(uuid) to service_role;
-- links in emails work without signing in
grant execute on function public.email_confirm(uuid), public.email_choices(uuid), public.email_choice_set(uuid, text, boolean) to anon, authenticated;
grant execute on function public.my_email_prefs(), public.set_sender_email(text, uuid, text, boolean),
  public.admin_email_blocks(), public.admin_email_block_clear(text) to authenticated;

-- ---------- the job runs every minute ----------
select cron.unschedule('invite-emails') where exists (select 1 from cron.job where jobname = 'invite-emails');
select cron.schedule('invite-emails', '* * * * *', $cron$
  select net.http_post(
    url := 'https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/emails',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body := '{}'::jsonb)
$cron$);
