-- New-look 58 part 2, after person_blocks: what one member does as themselves makes no notice for someone who has
-- blocked them.
--
-- A block is member to member (Tim, 30 Dec 2026). So the one check answers 'stopped' when the sender is a person whom
-- the receiver blocks, for every kind but team_invite: a role offer is the business's, whoever pressed the button. It
-- comes after "gone" and "blocked" (the address) and before the line that lets a transactional kind through.
--
-- Who names a person as the sender, so what this reaches (every caller on staging, 30 Dec):
--   - private.notify, which names the actor from here on: board_reply, board_mention, board_answer, board_invite and
--     board_request. Not board_approved (a moderator's decision) and not board_report, which name nobody as before.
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
-- private.signup_doors_connect: someone who joins through a card is connected to its owner as before; no introduction
-- is made by a sharer whom either of the two blocks, as in private.introduced_by_share.
--
-- Adds nothing to a table and drops nothing. Safe to run twice.
-- Test: tools/rollback_tests/person_blocks_notices_checks.sql.

-- Each text must be there once, or this stops; every other line of each function stays as it is.
do $patch$
declare p text[]; d text;
begin
  foreach p slice 1 in array array[
    array['private.send_verdict(uuid,text,text,uuid,text,text)',
      '  if k.class = ''transactional'' then return ''ok''; end if;
',
      '  -- member to member: someone the receiver blocks. A role offer is the business''s, so not that
  if p_sender_kind = ''person'' and p_kind <> ''team_invite'' and private.person_blocked(pid, p_sender_id) then return ''stopped''; end if;
  if k.class = ''transactional'' then return ''ok''; end if;
'],
    array['private.notify(uuid,text,uuid,uuid,uuid)',
      '  -- ticket 58: the one check, in the app (only an account being deleted is refused)
  if not private.may_send(p_to, null, null, null, p_kind, ''app'') then return; end if;
',
      '  -- ticket 58: the one check, in the app (an account being deleted is refused, and someone p_to blocks). A moderator''s
  -- decision and a report name nobody: they reach whoever they are for
  if not private.may_send(p_to, null, ''person'', case when p_kind not in (''board_approved'', ''board_report'') then auth.uid() end, p_kind, ''app'') then return; end if;
'],
    array['private.signup_doors_connect()',
      'sh.sharer_id not in (new.id, c.profile_id) then
',
      'sh.sharer_id not in (new.id, c.profile_id)
         and not private.person_blocked(c.profile_id, sh.sharer_id) and not private.person_blocked(new.id, sh.sharer_id) then
']
  ] loop
    d := pg_get_functiondef(p[1]::regprocedure);
    if position(p[3] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[2], ''))) / length(p[2]) <> 1 then
      raise exception '%: this text was not found once: %', p[1], p[2];
    end if;
    execute replace(d, p[2], p[3]);
  end loop;
end $patch$;
