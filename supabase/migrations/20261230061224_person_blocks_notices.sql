-- New-look 58 part 2, after person_blocks: what one member does as themselves makes no notice for someone who has
-- blocked them.
--
-- A block is member to member (Tim, 30 Dec 2026). So the one check answers 'stopped' when the sender is a person whom
-- the receiver blocks, for every kind but team_invite: a role offer is the business's, whoever pressed the button. It
-- comes after "gone" and "blocked" (the address) and before the line that lets a transactional kind through.
--
-- Who names a person as the sender, so what this reaches (every caller on staging, 30 Dec):
--   - private.notify, which names the actor from here on: board_reply, board_mention, board_answer and
--     board_invite. Not board_request, board_approved and board_report: those are the board's business, and name nobody.
--   - private.invite_check_known for an invite with no business behind it: a board's. After a block the two are not
--     linked, and that answer comes first, so the one who invites is told what they are told after a disconnect.
--   - public.invite_emails_due and public.guest_invite_emails_due only for an event with no business. There are none:
--     only a business posts events.
--   - public.work_email_confirms_due names the member who asked for the confirm email. One to an address another member
--     has is held before this (private.work_email_send_one), so the answer is the same.
--   - public.team_invite: kept out by its kind.
-- Everything sent by a business, and everything sent by nobody, is answered as before: event invites, mentions of a
-- business (its inbox and its admins' notices), claims, reminders, holidays, the cover.
--
-- Naming the actor brings no mute or holiday with it: every kind private.notify passes is transactional, and a
-- transactional kind is let through before the check reads who a member hears from. The rolled-back test holds that.
-- private.board_record_mentions is not made again: its person half goes through private.notify, its business half stays.
--
-- Adds nothing to a table and drops nothing. Safe to run twice.
-- Test: tools/rollback_tests/person_blocks_notices_checks.sql.

-- The note on an invite is one member talking to another, so it is the one part of a business's invite a block touches
-- (Tim, 30 Dec). For the one who blocks its sender it reads as if none was written: in my_invites, in the emails, and on
-- a guest's page when the guest's address is that member's. The invite and the sender's name stay. Held back while the
-- block holds, and for good on an invite sent while it did. Each email reads it as it is made. The note is read
-- through these four only: members have no read of the column.
create or replace function private.note_held_back(p_to uuid, p_from uuid, p_sent timestamptz) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.person_blocks b where b.blocker = p_to and b.blocked = p_from
                   and (b.ended_at is null or (b.blocked_at <= p_sent and b.ended_at > p_sent)));
$$;
-- the same for an invite sent to an address: whose it is, is looked up only when someone has blocked the sender
create or replace function private.note_held_back_at(p_email text, p_from uuid, p_sent timestamptz) returns boolean
language sql stable security definer set search_path = '' as $$
  with held as materialized (select b.blocker from private.person_blocks b where b.blocked = p_from
                               and (b.ended_at is null or (b.blocked_at <= p_sent and b.ended_at > p_sent)))
  select exists (select 1 from held where held.blocker = private.address_member(p_email));
$$;

-- When an account is deleted: the blocked person's blocks go with it, and the blocker's address stops being theirs. What a
-- block kept from its blocker is let go first, so it stays away: the note on each invite it was held back from. The
-- blocker's saved contact of the one leaving is theirs and stays, as anyone's does (20261212222308_former_member.sql).
create or replace function private.block_before_account_goes(p_uid uuid) returns void
language sql volatile security definer set search_path = '' as $$
  update public.event_invites i set message = null
  where i.message is not null and p_uid in (i.profile_id, i.invited_by) and private.note_held_back(i.profile_id, i.invited_by, i.created_at);
  update public.guest_invites gi set message = null
  -- the few addresses it could be are matched first (case keeps the order): whose each address is, is a slow lookup a row
  where gi.message is not null and case when lower(trim(gi.guest_email)) in (
      with who as (select p_uid as id union select b.blocker from private.person_blocks b where b.blocked = p_uid)
      select lower(u.email) from auth.users u join who on who.id = u.id union all select lower(w.email) from public.work_emails w join who on who.id = w.profile_id)
    then (gi.invited_by = p_uid or private.address_member(gi.guest_email) = p_uid) and private.note_held_back_at(gi.guest_email, gi.invited_by, gi.created_at) else false end;
$$;
revoke all on function private.note_held_back(uuid, uuid, timestamptz), private.note_held_back_at(text, uuid, timestamptz),
  private.block_before_account_goes(uuid) from public, anon, authenticated;
revoke select (message) on public.event_invites from anon, authenticated;

-- Each text is on one line and starts at its first word, so a function's indentation doesn't matter. It must be there
-- once, or this stops; every other line of each function stays as it is.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    array['public.my_invites()',
      '''message'', i.message,',
      '''message'', case when i.invited_by <> all ((select private.blocks_of((select auth.uid()), true))::uuid[])
                       or not private.note_held_back(i.profile_id, i.invited_by, i.created_at) then i.message end,'],
    array['public.invite_emails_due(integer)',
      'i.business_id, i.message, i.link_token,',
      'i.business_id, i.link_token,
           case when not private.note_held_back(i.profile_id, i.invited_by, i.created_at) then i.message end as message,'],
    array['public.guest_invite_emails_due(integer)',
      'gi.business_id, gi.message, gi.link_token,',
      'gi.business_id, gi.link_token,
           case when not private.note_held_back_at(gi.guest_email, gi.invited_by, gi.created_at) then gi.message end as message,'],
    array['public.guest_invite_view(uuid)',
      '''message'', gi.message,',
      '''message'', case when (select auth.uid()) <> private.address_member(gi.guest_email)
                      or not private.note_held_back_at(gi.guest_email, gi.invited_by, gi.created_at) then gi.message end,'],
    array['private.make_former_member(uuid)',
      'perform public.prepare_account_delete(p_uid);',
      'perform private.block_before_account_goes(p_uid);   -- while the blocks and the addresses are still theirs
  perform public.prepare_account_delete(p_uid);'],
    array['private.send_verdict(uuid,text,text,uuid,text,text)',
      'if k.class = ''transactional'' then return ''ok''; end if;',
      '-- member to member: someone the receiver blocks. A role offer is the business''s, so not that
  if p_sender_kind = ''person'' and p_kind <> ''team_invite'' and private.person_blocked(pid, p_sender_id) then return ''stopped''; end if;
  if k.class = ''transactional'' then return ''ok''; end if;'],
    array['private.notify(uuid,text,uuid,uuid,uuid)',
      '(only an account being deleted is refused)',
      '(an account being deleted is refused, and someone p_to blocks)'],
    array['private.notify(uuid,text,uuid,uuid,uuid)',
      'if not private.may_send(p_to, null, null, null, p_kind, ''app'') then return; end if;',
      '-- what is the board''s business (a request to join, the yes to one, a report) names nobody: it reaches whoever it is for
  if not private.may_send(p_to, null, ''person'', case when p_kind not in (''board_request'', ''board_approved'', ''board_report'') then auth.uid() end, p_kind, ''app'') then return; end if;']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;
