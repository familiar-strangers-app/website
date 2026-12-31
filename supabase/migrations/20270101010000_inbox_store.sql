-- The inbox's store, and the one way a message gets into it (new-look 106 part 1), 1 Jan 2027.
--
-- Nothing moves: a member's messages stay in public.notifications, a business's in public.business_inbox.
--   * notifications gains: when Done was pressed, the place (Priority or Everything), the event a message is about, the
--     thing it points at that waits for an answer, and when that thing stopped being available. Empty on old rows, but for
--     what an old one points at. A row with no place counts as Everything.
--   * private.message_kinds gains the place and the filter type of each kind that shows in an inbox. A kind that is email
--     only has neither, and can't be written to an inbox.
--   * notifications.kind points at message_kinds in place of a fixed list, so a new kind is one row there.
--   * private.send_verdict can be asked about a business's inbox: the channel 'business_inbox', with the business in the
--     first argument. Every answer for a person is as it was.
--   * private.message_make is the one writer, for both tables. Every function that makes a message calls it.
-- Replies to one post stay on one line, also after the line was read or marked Done: it is then unread again, out of
-- Done, and counts from one.
-- The live app's reads (my_notifications, my_notification_count, notifications_seen) are not touched.
--
-- Safe to run twice. No row is deleted. One constraint goes: notifications_kind_check.
-- Test: tools/rollback_tests/inbox_store_checks.sql; the guard on writers: in_app_notices_ask_check_checks.sql.

-- ---------- 1. where each kind goes ----------
alter table private.message_kinds add column if not exists place text;
alter table private.message_kinds add column if not exists filter_type text;
do $c$
begin
  if not exists (select 1 from pg_constraint where conrelid = 'private.message_kinds'::regclass and conname = 'message_kinds_place_check') then
    alter table private.message_kinds add constraint message_kinds_place_check
      check ((place is null) = (filter_type is null) and place in ('priority', 'everything')
             and filter_type in ('mentions', 'events', 'boards', 'connections', 'wires', 'other'));
  end if;
end $c$;
comment on column private.message_kinds.place is 'The inbox tab a message of this kind goes in, priority or everything. Empty: the kind never goes in an inbox.';
comment on column private.message_kinds.filter_type is 'The inbox filter it counts under: mentions, events, boards, connections, wires or other (shown as "Everything else"). Set whenever place is.';

insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about) values
  ('wire_note', 'transactional', null, true, false, 'A note someone left on a business''s wire. In that business''s inbox only.'),
  ('inbox_welcome', 'transactional', null, true, false, 'The welcome message, made once, the first time a member opens the inbox. In the app only.')
on conflict (kind) do nothing;

update private.message_kinds m set place = v.place, filter_type = v.filter_type
from (values
  ('team_invite', 'priority', 'other'),
  ('board_request', 'priority', 'boards'),
  ('board_report', 'priority', 'boards'),
  ('board_reply', 'priority', 'boards'),
  ('board_approved', 'priority', 'boards'),
  ('wire_cover_due', 'priority', 'wires'),
  ('business_claim', 'priority', 'wires'),
  ('inbox_welcome', 'priority', 'other'),
  ('board_mention', 'everything', 'mentions'),
  ('business_mention', 'everything', 'mentions'),
  ('board_invite', 'everything', 'boards'),
  ('board_answer', 'everything', 'boards'),
  ('wire_note', 'everything', 'wires'),
  ('holiday_over', 'everything', 'other')) v(kind, place, filter_type)
where m.kind = v.kind and m.place is null;

-- ---------- 2. what a member's message can say ----------
alter table public.notifications add column if not exists done_at timestamptz;
alter table public.notifications add column if not exists place text;
alter table public.notifications add column if not exists event_id uuid references public.events(id) on delete cascade;
alter table public.notifications add column if not exists points_kind text;
alter table public.notifications add column if not exists points_id uuid;
alter table public.notifications add column if not exists gone_at timestamptz;
comment on column public.notifications.done_at is 'When the member marked it Done. Empty: not Done.';
comment on column public.notifications.place is 'priority or everything, given when it is made. Empty on a message from before the inbox: it counts as everything.';
comment on column public.notifications.event_id is 'The event it is about.';
comment on column public.notifications.points_kind is 'With points_id: the thing that waits for an answer, e.g. team_invite and the invite''s id.';
comment on column public.notifications.gone_at is 'When what it points at stopped being available. The message stays; its action is off. It never says why.';
create index if not exists notifications_event_id_idx on public.notifications (event_id);
create index if not exists notifications_points_idx on public.notifications (points_kind, points_id) where points_id is not null;
-- for the key on kind, and to find the line a message folds into
create index if not exists notifications_kind_idx on public.notifications (kind, profile_id, post_id);

do $c$
declare left_out text;
begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.notifications'::regclass and conname = 'notifications_place_check') then
    alter table public.notifications add constraint notifications_place_check check (place in ('priority', 'everything'));
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.notifications'::regclass and conname = 'notifications_points_check') then
    alter table public.notifications add constraint notifications_points_check check ((points_kind is null) = (points_id is null));
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.notifications'::regclass and conname = 'notifications_kind_fkey') then
    alter table public.notifications add constraint notifications_kind_fkey foreign key (kind) references private.message_kinds(kind);
  end if;
  -- every kind the fixed list allows, or a message already has, has its place; if not, stop here
  select string_agg(distinct k, ', ') into left_out from (
    select n.kind as k from public.notifications n
    union all
    select m[1] from pg_constraint c, regexp_matches(pg_get_constraintdef(c.oid), '''([a-z_]+)''::text', 'g') m
    where c.conrelid = 'public.notifications'::regclass and c.conname = 'notifications_kind_check') t
  where not exists (select 1 from private.message_kinds mk where mk.kind = t.k and mk.place is not null);
  if left_out is not null then raise exception 'inbox_store: kinds with no place in the inbox: %', left_out; end if;
end $c$;
alter table public.notifications drop constraint if exists notifications_kind_check;
-- baseline: drops constraint public.notifications.notifications_kind_check

-- what the messages already there point at
update public.notifications n set points_kind = 'team_invite', points_id = i.id
from public.team_invites i
where n.kind = 'team_invite' and n.points_id is null and n.detail ->> 'invite' = i.id::text;
update public.notifications n set points_kind = 'board_request', points_id = r.id
from public.board_requests r   -- a request and its messages are made in one go, so at one time
where n.kind = 'board_request' and n.points_id is null and r.board_id = n.board_id and r.profile_id = n.actor and r.created_at = n.created_at;
update public.notifications n set points_kind = 'board_report', points_id = r.id
from public.board_reports r
where n.kind = 'board_report' and n.points_id is null and r.post_id = n.post_id and r.reply_id is not distinct from n.reply_id
  and r.reporter = n.actor and r.created_at = n.created_at;

-- ---------- 3. the one check, asked about a business's inbox ----------
-- Two lines of the live text change; every other line stays as it is. Each must be there once, or this stops.
do $patch$
declare d text := pg_get_functiondef('private.send_verdict(uuid,text,text,uuid,text,text)'::regprocedure); p text[];
begin
  if position('business_inbox' in d) = 0 then
    foreach p slice 1 in array array[
      array['if p_channel is null or p_channel not in (''email'', ''app'') then',
        'if p_channel is null or p_channel not in (''email'', ''app'', ''business_inbox'') then'],
      array['if k.class = ''sign_in'' then return ''ok''; end if;',
        '-- a business''s inbox: p_profile is the business. Nobody''s own switches, stops or blocks are read, since no one person gets it
  if p_channel = ''business_inbox'' then
    return case when exists (select 1 from public.businesses b where b.id = p_profile) then ''ok'' else ''gone'' end;
  end if;
  if k.class = ''sign_in'' then return ''ok''; end if;']
    ] loop
      if (length(d) - length(replace(d, p[1], ''))) / length(p[1]) <> 1 then raise exception 'send_verdict: this text was not found once: %', p[1]; end if;
      d := replace(d, p[1], p[2]);
    end loop;
    execute d;
  end if;
end $patch$;

-- ---------- 4. the one writer ----------
-- One message, for a member (p_to) or for a business's inbox (p_to_business). True when it was made, or folded into a
-- line that was there; false when the check said no, or when the business already has that note or claim. Whoever sent it is
-- never told why. An error for a kind that isn't registered, or that has no place in an inbox.
--   p_sender_kind, p_sender   who sends it, for the check: 'person' or 'business', and which. Nobody: a message from
--                             Familiar Strangers, or a reminder the app makes.
--   p_actor                   the person the row shows it as from, or about.
--   p_business, p_event, p_board, p_post, p_reply    what it is about.
--   p_points_kind, p_points_id    the thing that waits for an answer, if one does.
--   p_place                   only where a rule puts this one message somewhere else than its kind goes.
--   p_fold                    more of the same (kind, and what it is about) go on one line.
--   p_excerpt, p_mention, p_promo, p_note, p_claim    a business's inbox only.
create or replace function private.message_make(
  p_kind text, p_to uuid default null, p_to_business uuid default null,
  p_sender_kind text default null, p_sender uuid default null, p_actor uuid default null,
  p_business uuid default null, p_event uuid default null, p_board uuid default null, p_post uuid default null, p_reply uuid default null,
  p_points_kind text default null, p_points_id uuid default null, p_detail jsonb default null,
  p_place text default null, p_fold boolean default false, p_at timestamptz default null,
  p_excerpt text default null, p_mention bigint default null, p_promo uuid default null, p_note uuid default null, p_claim uuid default null)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare k private.message_kinds; line public.notifications; fresh boolean;
begin
  select * into k from private.message_kinds where kind = p_kind;
  if k.kind is null then raise exception 'message_make: no kind of message called %', p_kind; end if;
  if k.place is null then raise exception 'message_make: % has no place in the inbox', p_kind; end if;
  if (p_to is null) = (p_to_business is null) then raise exception 'message_make: a message is for one member or one business'; end if;

  if p_to_business is not null then
    if p_business is not null or p_event is not null or p_points_id is not null or p_points_kind is not null or p_detail is not null
       or p_place is not null or p_fold then
      raise exception 'message_make: a business''s inbox has nowhere to keep that'; end if;
    if not private.may_send(p_to_business, null, p_sender_kind, p_sender, p_kind, 'business_inbox') then return false; end if;
    insert into public.business_inbox (business_id, kind, board_id, post_id, reply_id, mention_id, promo_id, note_id, claim_id, from_profile, excerpt, created_at)
    values (p_to_business, case p_kind when 'business_mention' then 'board_mention' when 'business_claim' then 'wire_claim' else p_kind end,   -- the names that page reads
            p_board, p_post, p_reply, p_mention, p_promo, p_note, p_claim, p_actor, p_excerpt, coalesce(p_at, now()))
    on conflict do nothing;
    return found;
  end if;

  if p_excerpt is not null or p_mention is not null or p_promo is not null or p_note is not null or p_claim is not null then
    raise exception 'message_make: a member''s message has nowhere to keep that'; end if;
  -- a holiday from the business doesn't hold a place on its team (Tim, 12 Dec); nothing else gets past a no
  if private.send_verdict(p_to, null, p_sender_kind, p_sender, p_kind, 'app') <> all (case when p_kind = 'team_invite' then array['ok', 'holiday'] else array['ok'] end) then
    return false; end if;

  if p_fold then
    -- two at once: the second waits, then finds the first one's line
    perform pg_advisory_xact_lock(hashtextextended(concat_ws(':', 'message_fold', p_kind, p_post, p_event, p_board, p_business), 0));
    select * into line from public.notifications n
    where n.kind = p_kind and n.profile_id = p_to and n.post_id is not distinct from p_post and n.event_id is not distinct from p_event
      and n.board_id is not distinct from p_board and n.business_id is not distinct from p_business
    order by n.created_at desc, n.id desc limit 1 for update;
    if found then
      fresh := line.seen_at is not null or line.done_at is not null;   -- read, or Done: it starts again, unread
      update public.notifications n set count = case when fresh then 1 else n.count + 1 end,
        others = case when fresh then '{}' when n.actor is not null and n.actor is distinct from p_actor and not (n.actor = any (n.others)) then n.others || n.actor else n.others end,
        actor = p_actor, reply_id = p_reply, points_kind = p_points_kind, points_id = p_points_id, detail = p_detail,
        place = coalesce(p_place, k.place), created_at = coalesce(p_at, now()), seen_at = null, done_at = null, gone_at = null
      where n.id = line.id;
      return true;
    end if;
  end if;
  insert into public.notifications (profile_id, kind, actor, business_id, event_id, board_id, post_id, reply_id, points_kind, points_id, detail, place, created_at)
  values (p_to, p_kind, p_actor, p_business, p_event, p_board, p_post, p_reply, p_points_kind, p_points_id, p_detail, coalesce(p_place, k.place), coalesce(p_at, now()));
  return true;
end $$;
revoke all on function private.message_make(text, uuid, uuid, text, uuid, uuid, uuid, uuid, uuid, uuid, uuid, text, uuid, jsonb, text, boolean, timestamptz,
  text, bigint, uuid, uuid, uuid) from public, anon, authenticated;

-- ---------- 5. everything that makes a message calls it ----------
-- Who gets each kind is as it was.
create or replace function private.notify(p_to uuid, p_kind text, p_board uuid, p_post uuid, p_reply uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := (select auth.uid()); waits uuid;
begin
  if p_to is null or p_to is not distinct from uid then return; end if;   -- nobody is told of what they did
  -- what a moderator is asked to answer
  if p_kind = 'board_request' then
    select r.id into waits from public.board_requests r where r.board_id = p_board and r.profile_id = uid and r.decided_at is null;
  elsif p_kind = 'board_report' then
    select r.id into waits from public.board_reports r
    where r.post_id = p_post and r.reply_id is not distinct from p_reply and r.reporter = uid and r.resolved_at is null
    order by r.created_at desc limit 1;
  end if;
  -- what is the board's business (a request to join, the yes to one, a report) names nobody: it reaches whoever it is for
  perform private.message_make(p_kind, p_to => p_to,
    p_sender_kind => 'person', p_sender => case when p_kind not in ('board_request', 'board_approved', 'board_report') then uid end, p_actor => uid,
    p_board => p_board, p_post => p_post, p_reply => p_reply,
    p_points_kind => case when waits is not null then p_kind end, p_points_id => waits, p_fold => p_kind = 'board_reply');
end $$;

create or replace function private.board_record_mentions(p_body text, p_board uuid, p_post uuid, p_reply uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m text[]; mid bigint; a uuid; uid uuid := (select auth.uid());
begin
  for m in select regexp_matches(coalesce(p_body, ''), '@\[[^\]\n]{1,120}\]\(([mb]):([0-9a-f-]{36})\)', 'g') loop
    if m[1] = 'm' and exists (select 1 from public.board_members where board_id = p_board and profile_id = m[2]::uuid)
       and not exists (select 1 from public.board_mentions where post_id = p_post and reply_id is not distinct from p_reply and profile_id = m[2]::uuid) then
      insert into public.board_mentions (post_id, reply_id, by, profile_id) values (p_post, p_reply, uid, m[2]::uuid);
      perform private.notify(m[2]::uuid, 'board_mention', p_board, p_post, p_reply);
    elsif m[1] = 'b' and exists (select 1 from public.businesses where id = m[2]::uuid)
       and not exists (select 1 from public.board_mentions where post_id = p_post and reply_id is not distinct from p_reply and business_id = m[2]::uuid) then
      insert into public.board_mentions (post_id, reply_id, by, business_id) values (p_post, p_reply, uid, m[2]::uuid) returning id into mid;
      perform private.message_make('business_mention', p_to_business => m[2]::uuid, p_sender_kind => 'person', p_sender => uid, p_actor => uid,
        p_board => p_board, p_post => p_post, p_reply => p_reply, p_mention => mid, p_excerpt => private.plain_excerpt(p_body));
      -- each admin's own copy names nobody as the sender: it is the business that was mentioned
      for a in select profile_id from public.business_members where business_id = m[2]::uuid and role = 'admin' loop
        if a is distinct from uid then
          perform private.message_make('business_mention', p_to => a, p_actor => uid, p_business => m[2]::uuid,
            p_board => p_board, p_post => p_post, p_reply => p_reply);
        end if;
      end loop;
    end if;
  end loop;
end $$;

create or replace function private.wire_claim_to_inbox(p_claim uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.wire_claims; a uuid; s public.wire_senders;
begin
  select * into c from public.wire_claims where id = p_claim;
  select * into s from public.wire_senders where id = c.sender_id;
  if not private.message_make('business_claim', p_to_business => c.business_id, p_sender_kind => 'person', p_sender => c.claimant, p_actor => c.claimant,
       p_claim => c.id, p_excerpt => s.address) then return; end if;
  for a in select profile_id from public.business_members where business_id = c.business_id and role = 'admin' loop
    if a is distinct from c.claimant then
      perform private.message_make('business_claim', p_to => a, p_actor => c.claimant, p_business => c.business_id,
        p_points_kind => 'wire_claim', p_points_id => c.id);
    end if;
  end loop;
end $$;

create or replace function private.wire_note_to_inbox(p_note uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.message_make('wire_note', p_to_business => p.business_id, p_sender_kind => 'person', p_sender => n.profile_id, p_actor => n.profile_id,
    p_promo => p.id, p_note => n.id, p_excerpt => left(n.body, 280), p_at => n.at)
  from public.wire_notes n join public.wire_promos p on p.id = n.promo_id
  where n.id = p_note and p.business_id is not null and n.hidden_at is null;
end $$;

-- Three long functions: only the lines that made the row. Each text is on one line, starts at its first word, and must be
-- there once, or this stops.
do $patch$
declare p text[]; d text; f text;
begin
  foreach f in array array['private.holiday_notes_due()', 'public.team_invite(uuid,uuid,text)', 'private.wire_cover_tick(timestamptz)'] loop
    d := pg_get_functiondef(f::regprocedure);
    if position('private.message_make(' in d) > 0 then continue; end if;
    foreach p slice 1 in array array[
      array['private.holiday_notes_due()', 'insert into public.notifications (profile_id, kind, business_id, detail)',
        'continue when not private.message_make(''holiday_over'', p_to => r.profile_id, p_business => r.business_id, p_detail =>'],
      array['private.holiday_notes_due()', 'values (r.profile_id, ''holiday_over'', r.business_id,', ''],
      array['public.team_invite(uuid,uuid,text)', 'insert into public.notifications (profile_id, kind, actor, business_id, detail)',
        'perform private.message_make(''team_invite'', p_to => p_profile, p_sender_kind => ''business'', p_sender => p_business, p_actor => uid,'],
      array['public.team_invite(uuid,uuid,text)', 'values (p_profile, ''team_invite'', uid, p_business, jsonb_build_object(''invite'', iid, ''title'', t));',
        'p_business => p_business, p_points_kind => ''team_invite'', p_points_id => iid, p_detail => jsonb_build_object(''invite'', iid, ''title'', t));'],
      array['private.wire_cover_tick(timestamptz)', 'insert into public.notifications (profile_id, kind, created_at) select profile_id, ''wire_cover_due'', p_at from sent;',
        'select count(*) into n from sent where private.message_make(''wire_cover_due'', p_to => sent.profile_id, p_at => p_at);'],
      array['private.wire_cover_tick(timestamptz)', 'get diagnostics n = row_count;', '']
    ] loop
      if p[1] <> f then continue; end if;
      if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then raise exception '%: this text was not found once: %', f, p[2]; end if;
      d := replace(d, p[2], p[3]);
    end loop;
    execute d;
  end loop;
end $patch$;
