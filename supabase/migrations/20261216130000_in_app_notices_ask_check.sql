-- Every in-app notice asks the one send check (review fixes, ticket 58), 16 Dec 2026.
--
-- The rule (CLAUDE.md, rule 4): any kind of message, by email or in the app, is registered in private.message_kinds
-- and asks private.send_verdict / private.may_send before it is made. Four writers of public.notifications asked
-- nothing. Now each asks may_send on the 'app' channel, with no actor (Tim, 16 Dec: nothing silences these but an
-- account being deleted; there is no "block a person" in the app):
--   * private.notify (every board notice: reply, mention, approved, invite, answer, report, request) asks once, before
--     both its fold into an unseen reply notice and its insert, and returns quietly when refused.
--   * private.board_record_mentions asks for each admin of a mentioned business ('business_mention').
--   * private.wire_claim_to_inbox asks for each admin of the business claimed for ('business_claim').
--   * private.holiday_notes_due asks for each member whose holiday ended ('holiday_over'). The check replaces its own
--     read of profiles.deleting_at (the same answer: a member being deleted, or no member, gets none). Its read of
--     whether the business is gone stays (about the business, not consent), and so does private.biz_quiet: the kind is
--     transactional, and the check never reads stops or holidays for a transactional kind, so dropping it would change
--     who gets the note.
-- Each kind is registered under the same name as the notifications.kind it is written under, class transactional:
-- in the app only an account being deleted (or no member) is refused, so no member but one being deleted sees a
-- change. public.team_invite already asks the check (kind team_invite) and private.wire_cover_tick since ticket 56;
-- both are unchanged.
--
-- Each function is patched in place (its live definition, one anchor found exactly once, replaced), so nothing else it
-- does changes, and its grants, security definer and search_path stay. A patch already made is skipped, so the file is
-- safe to run twice. Nothing is dropped; no grant is added.

-- ---------- 1. the kinds (above everything that asks about them: an unregistered kind makes send_verdict raise) ----------
insert into private.message_kinds (kind, class, consent_scope, default_on, follow_switch, about) values
  ('board_reply', 'transactional', null, true, false, 'A new reply on a board post you follow. In the app only (Updates).'),
  ('board_mention', 'transactional', null, true, false, 'Someone mentioned you on a board. In the app only (Updates).'),
  ('board_approved', 'transactional', null, true, false, 'Your request to join a board was approved. In the app only (Updates).'),
  ('board_invite', 'transactional', null, true, false, 'You were added to a board. In the app only (Updates).'),
  ('board_answer', 'transactional', null, true, false, 'Your reply was marked as the answer on a board post. In the app only (Updates).'),
  ('board_report', 'transactional', null, true, false, 'A post or reply on a board you moderate was reported. In the app only (Updates), to moderators.'),
  ('board_request', 'transactional', null, true, false, 'Someone asked to join a board you moderate. In the app only (Updates), to moderators.'),
  ('business_mention', 'transactional', null, true, false, 'A business you run was mentioned on a board. In the app only (Updates), to its admins.'),
  ('business_claim', 'transactional', null, true, false, 'Someone claimed a News wire sender for a business you run. In the app only (Updates), to its admins.'),
  ('holiday_over', 'transactional', null, true, false, 'Your holiday from a business ended and it posted while you were away. In the app only (Updates).')
on conflict (kind) do update set class = excluded.class, consent_scope = excluded.consent_scope,
  default_on = excluded.default_on, follow_switch = excluded.follow_switch, about = excluded.about;

-- ---------- 2. private.notify: asks once, before the fold and the insert ----------
do $patch$
declare d text := pg_get_functiondef('private.notify(uuid,text,uuid,uuid,uuid)'::regprocedure);
  anchor text := 'if p_kind = ''board_reply'' then';
begin
  if position('p_kind, ''app'')' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'notify: the fold was not found once'; end if;
    d := replace(d, anchor, '-- ticket 58: the one check, in the app (only an account being deleted is refused)
  if not private.may_send(p_to, null, null, null, p_kind, ''app'') then return; end if;
  ' || anchor);
    execute d;
  end if;
end $patch$;

-- ---------- 3. private.board_record_mentions: each admin of a mentioned business ----------
do $patch$
declare d text := pg_get_functiondef('private.board_record_mentions(text,uuid,uuid,uuid)'::regprocedure);
  anchor text := 'if a is distinct from auth.uid() then';
begin
  if position('''business_mention'', ''app'')' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'board_record_mentions: the admin loop was not found once'; end if;
    d := replace(d, anchor, 'if a is distinct from auth.uid() and private.may_send(a, null, null, null, ''business_mention'', ''app'') then   -- ticket 58: the one check');
    execute d;
  end if;
end $patch$;

-- ---------- 4. private.wire_claim_to_inbox: each admin of the business ----------
do $patch$
declare d text := pg_get_functiondef('private.wire_claim_to_inbox(uuid)'::regprocedure);
  anchor text := 'if a is distinct from c.claimant then';
begin
  if position('''business_claim'', ''app'')' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'wire_claim_to_inbox: the admin loop was not found once'; end if;
    d := replace(d, anchor, 'if a is distinct from c.claimant and private.may_send(a, null, null, null, ''business_claim'', ''app'') then   -- ticket 58: the one check');
    execute d;
  end if;
end $patch$;

-- ---------- 5. private.holiday_notes_due: the check replaces its own read of an account being deleted ----------
do $patch$
declare d text := pg_get_functiondef('private.holiday_notes_due()'::regprocedure);
  anchor text := 'continue when not exists (select 1 from public.profiles p where p.id = r.profile_id and p.deleting_at is null);';
begin
  if position('''holiday_over'', ''app'')' in d) = 0 then
    if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'holiday_notes_due: the deleted-member read was not found once'; end if;
    d := replace(d, anchor, '-- ticket 58: the one check, in the app (only an account being deleted is refused); biz_quiet below stays
    continue when not private.may_send(r.profile_id, null, null, null, ''holiday_over'', ''app'');');
    execute d;
  end if;
end $patch$;
