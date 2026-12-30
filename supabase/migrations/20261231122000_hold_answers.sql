-- On hold, as the designer answered (new look, ticket 58 part 4). It comes after 20261231121000_hold_tells.sql.
--
-- The words used here: Kit is on hold. Ana is connected to Kit, Leo saved Kit. The app owner is the only one told of a hold but Kit.
--
-- Kit, signed in, opening a link: the page a signed-out visitor sees, and one more key that only Kit's own answer has
--   * open_card, public_business and public_event: "on_hold": true. An event has "my_rsvp" too, as it had: an RSVP Kit made
--     before stays, and check_in takes it at the door. The street address shows only while they're going (the designer, 31 Dec);
--     what only members read is left out.
--   * open_card, for anyone else: FS002, 'card not available'. The words don't say why.
--   * guest_rsvp is refused with FS001, 'account on hold', and a guest invite offers Kit nobody to connect with.
--   * my_hold: "email_failed": true, only when the email that told Kit why couldn't be sent.
--
-- Kit, for everyone else
--   * member_away(member, handle), members only, one of the two: null for anyone not on hold, and with a block either way.
--     For someone on hold, {"state"}: 'details' (connected or saved), 'request' (they asked the caller, and it's waiting),
--     'asked' (the caller asked them), each with "id", "first_name" and "last_name"; else 'card', and nothing more. By handle,
--     only one the caller would find, as member_unavailable. It never says why.
--   * private.photo_of(member, path): the path of a member's photo, null while they're on hold. Every function that gives other members
--     a photo beside a name asks it, a business's own contacts and network with them (the contacts table reads the same set once, as my_contacts_table does).
--     What only App admin reads shows it as it did.
--   * a request Kit sent waits out of sight: not in my_requests, asks_for_me, my_contacts_table or their counts, and there again when the hold ends, if its
--     six weeks aren't up. connection_accept on it: 'not available', P0002, detail 'away'. A request to Kit stays as it is.
--   * an introduction with Kit as one of the two isn't in intros_for_me meanwhile. One that Kit made is.
--   * connect_request answers 'unavailable', and contact_save false, as for someone who has blocked the caller. Nothing is made.
--
-- For the app owner
--   * admin_report_open: "reporters", how many people the reports are from, and
--     "only_admin", the names of the businesses with no other admin.
--   * admin_hold_put: "email": "not_sent" when the address is known not to work. The hold is on all the same.
--
-- No grant but member_away's, to authenticated. Adds only. Safe to run twice. Test: tools/rollback_tests/hold_answers_checks.sql.

-- ---------- 1. the questions ----------
create or replace function private.photo_of(p_member uuid, p_path text) returns text
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_path is null or private.on_hold(p_member) then return null; end if;
  return p_path;
end $$;
-- the businesses whose only admin this is: my_delete_check's rule
create or replace function private.only_admin_names(p_member uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(b.name order by lower(b.name), b.id), '[]'::jsonb)
  from public.business_members m join public.businesses b on b.id = m.business_id
  where m.profile_id = p_member and m.role = 'admin'
    and not exists (select 1 from public.business_members o where o.business_id = m.business_id and o.role = 'admin' and o.profile_id <> m.profile_id);
$$;
revoke all on function private.photo_of(uuid, text), private.only_admin_names(uuid) from public, anon, authenticated;

create or replace function public.member_away(p_member uuid, p_handle text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare me uuid := (select auth.uid()); k record; st text := 'card';
begin
  if not private.is_member() or num_nonnulls(p_member, p_handle) <> 1 then return null; end if;
  select p.id, p.first_name, p.last_name into k from public.profiles p
  where (p.id = p_member or (lower(p.handle) = ltrim(lower(trim(p_handle)), '@') and private.found_by_handle_off_hold(me, p.id)))
    and p.id <> me and p.deleting_at is null and p.deleted_at is null and private.on_hold(p.id);
  if not found or private.person_blocked(me, k.id) or private.person_blocked(k.id, me) then return null; end if;
  if private.are_connected(me, k.id) or exists (select 1 from public.saved_contacts s where s.owner = me and s.member = k.id and s.removed_at is null) then
    st := 'details';
  else
    select case when c.requester = me then 'asked' else 'request' end into st from public.connections c
    where c.status = 'pending' and private.ask_live(c.created_at)
      and ((c.requester = me and c.addressee = k.id) or (c.requester = k.id and c.addressee = me and not private.ask_put_off(c.id)))
    limit 1;
    if st is null then return jsonb_build_object('state', 'card'); end if;
  end if;
  return jsonb_build_object('state', st, 'id', k.id, 'first_name', k.first_name, 'last_name', k.last_name);
end $$;
revoke all on function public.member_away(uuid, text) from public, anon;
grant execute on function public.member_away(uuid, text) to authenticated;

-- ---------- 2. one line each in what is there ----------
-- Each text is on one line and starts at its first word, so a function's indentation doesn't matter. It must be there as
-- many times as said, or this stops; every other line of each function stays as it is.
-- Two blocks, so tools/event_reads_check.py sees which ones name an event.
do $patch$
declare p text[]; d text; held text := 'private.on_hold((select auth.uid()))';
begin
  foreach p slice 1 in array array[
    -- an event, for Kit
    array['public.public_event(uuid)', '1', 'if e.visibility = ''hidden'' and not private.can_see_event(e.id) then',
      'if e.visibility = ''hidden'' and (' || held || ' or not private.can_see_event(e.id)) then'],
    array['public.public_event(uuid)', '1', '''signed_in'', (select auth.uid()) is not null);',
      '''signed_in'', (select auth.uid()) is not null) || case when ' || held || ' then jsonb_build_object(''on_hold'', true,
        ''my_rsvp'', (select r.status from public.rsvps r where r.event_id = e.id and r.profile_id = (select auth.uid()))) else ''{}''::jsonb end;'],
    array['private.event_page_json(uuid)', '1', 'member boolean := false;', 'member boolean := false; held boolean := false;'],
    array['private.event_page_json(uuid)', '1', 'can_see := my_status in (''going'', ''maybe'') or private.can_manage_event(e.id);',
      'can_see := my_status in (''going'', ''maybe'') or private.can_manage_event(e.id);
    -- someone on hold: what a signed-out visitor sees, and the street address of an event this member is still going to
    if private.on_hold(me) then held := true; member := false; can_see := coalesce(my_status = ''going'', false); end if;'],
    array['private.event_page_json(uuid)', '1', '''member'', member, ''my_rsvp'', my_status);',
      '''member'', member, ''my_rsvp'', my_status) || case when held then ''{"on_hold": true}''::jsonb else ''{}''::jsonb end;']
  ] loop
    d := pg_get_functiondef(case when position('(' in p[1]) > 0 then p[1]::regprocedure else p[1]::regproc::regprocedure end);
    if position(p[4] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[3], ''))) / length(p[3]) <> p[2]::int then
      raise exception '%: this text was not found % time(s): %', p[1], p[2], p[3];
    end if;
    execute replace(d, p[3], p[4]);
  end loop;
end $patch$;
do $patch$
declare p text[]; d text; held text := 'private.on_hold((select auth.uid()))';
begin
  foreach p slice 1 in array array[
    -- Kit's own answers
    array['public.my_hold()', '1', 'select jsonb_build_object(''on_hold'',',
      'select case when exists (select 1 from private.account_holds h where h.member = (select auth.uid()) and h.ended_at is null and h.told_on = ''not_sent'')
    then ''{"email_failed": true}''::jsonb else ''{}''::jsonb end || jsonb_build_object(''on_hold'','],
    array['public.open_card(text,uuid,uuid,text)', '1', '|| jsonb_build_object(''member'', member);',
      '|| jsonb_build_object(''member'', member) || case when private.on_hold(me) then ''{"on_hold": true}''::jsonb else ''{}''::jsonb end;'],
    -- a stranger reads this answer too: it says the card isn't there to see, never why
    array['public.open_card(text,uuid,uuid,text)', '1', 'raise exception ''card on hold'' using', 'raise exception ''card not available'' using'],
    array['public.public_business(text)', '1', 'select jsonb_build_object(''id'', b.id, ''name'', b.name, ''handle'', b.handle, ''city'', b.city,',
      'select case when ' || held || ' then ''{"on_hold": true}''::jsonb else ''{}''::jsonb end || jsonb_build_object(''id'', b.id, ''name'', b.name, ''handle'', b.handle, ''city'', b.city,'],
    array['public.guest_rsvp(uuid,text)', '1', 'select g.id, e.rsvp_open, e.cancelled, e.starts_at, e.ends_at into gi',
      'if ' || held || ' then raise exception ''account on hold'' using errcode = ''FS001''; end if;
  select g.id, e.rsvp_open, e.cancelled, e.starts_at, e.ends_at into gi'],
    array['private.guest_connect_to(uuid,uuid)', '1', 'and private.is_member() and private.guest_invite_own(',
      'and not ' || held || ' and private.is_member() and private.guest_invite_own('],
    -- requests, introductions, Connect and Save
    array['public.asks_for_me(uuid)', '1', 'on p.id = c.requester and p.deleting_at is null and p.deleted_at is null and not p.backoffice',
      'on p.id = c.requester and p.deleting_at is null and p.deleted_at is null and not p.backoffice and not private.on_hold(p.id)'],
    array['public.my_requests()', '1', 'on p.id = x.pid and p.deleting_at is null and not p.backoffice',
      'on p.id = x.pid and p.deleting_at is null and not p.backoffice and (x.dir = ''sent'' or not private.on_hold(p.id))'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', '1', 'and not (c.status = ''pending'' and c.addressee = uid and private.ask_put_off(c.id))),',
      'and not (c.status = ''pending'' and c.addressee = uid and (private.ask_put_off(c.id) or c.requester = any (hld)))),'],
    array['public.intros_for_me()', '1', 'in (i.person_a, i.person_b) and o.deleting_at is null',
      'in (i.person_a, i.person_b) and o.deleting_at is null and not private.on_hold(o.id)'],
    array['public.connection_accept(uuid)', '1', 'if c.id is null or (c.status = ''pending'' and (c.addressee <> uid or not private.ask_live(c.created_at)',
      'if c.status = ''pending'' and c.addressee = uid and private.ask_live(c.created_at) and private.on_hold(c.requester)
     and not private.person_blocked(c.requester, c.addressee) and not private.person_blocked(c.addressee, c.requester) then
    raise exception ''not available'' using errcode = ''P0002'', detail = ''away'';   -- it''s there again when the hold ends
  end if;
  if c.id is null or (c.status = ''pending'' and (c.addressee <> uid or not private.ask_live(c.created_at)'],
    array['public.connect_request(uuid,text,text)', '1', 'if private.person_blocked(p_member, uid) then',
      'if private.on_hold(p_member) and not private.person_blocked(p_member, uid) and (c.id is null or (c.status = ''pending'' and c.requester <> uid)) then
    return jsonb_build_object(''state'', ''unavailable'');   -- on hold: the same answer, and nothing new is made
  end if;
  if private.person_blocked(p_member, uid) then'],
    array['public.contact_save(uuid,text,uuid)', '1', 'if private.person_blocked(p_member, uid) then return false; end if;',
      'if private.person_blocked(p_member, uid) or private.on_hold(p_member) then return false; end if;'],
    -- the app owner's
    array['public.admin_report_open(uuid)', '1', '''reported'', (select count(*) from private.person_reports y where y.about = x.about),',
      '''reported'', (select count(*) from private.person_reports y where y.about = x.about),
      ''reporters'', (select count(distinct y.reporter) from private.person_reports y where y.about = x.about),
      ''only_admin'', private.only_admin_names(x.about),'],
    array['public.admin_hold_put(uuid,uuid,text)', '1', 'perform private.tell_on_hold(added);',
      'perform private.tell_on_hold(added);
    -- an address known not to work is said now, not when the email is tried
    update private.account_emails e set stopped = v.why from (select private.send_verdict(p_member, null, null, null, ''account_on_hold'', ''email'') as why) v
    where e.hold = added and e.kind = ''account_on_hold'' and e.stopped is null and v.why in (''blocked'', ''no_address'', ''gone'');'],
    array['public.admin_hold_put(uuid,uuid,text)', '1', 'return jsonb_build_object(''state'', ''on_hold'')',
      'return case when not other and exists (select 1 from private.account_holds h where h.member = p_member and h.ended_at is null and h.told_on = ''not_sent'')
    then ''{"email": "not_sent"}''::jsonb else ''{}''::jsonb end || jsonb_build_object(''state'', ''on_hold'')'],
    -- photos beside a name
    array['private.biz_inbox_item(uuid)', '1', '''avatar_path'', f.avatar_path)', '''avatar_path'', private.photo_of(f.id, f.avatar_path))'],
    array['public.business_inbox(uuid,text,text)', '1', '''avatar_path'', f.avatar_path)', '''avatar_path'', private.photo_of(f.id, f.avatar_path))'],
    array['private.post_card(public.board_posts)', '1', '''avatar_path'', a.avatar_path)', '''avatar_path'', private.photo_of(a.id, a.avatar_path))'],
    array['public.board_post(uuid)', '2', '''avatar_path'', a.avatar_path)', '''avatar_path'', private.photo_of(a.id, a.avatar_path))'],
    array['public.board_members_list(uuid)', '1', '''avatar_path'', p.avatar_path,', '''avatar_path'', private.photo_of(p.id, p.avatar_path),'],
    array['public.board_requests(uuid)', '1', '''avatar_path'', p.avatar_path)', '''avatar_path'', private.photo_of(p.id, p.avatar_path))'],
    array['public.board_requests_page', '1', 'end as city, p.avatar_path', 'end as city, private.photo_of(p.id, p.avatar_path) as avatar_path'],
    array['public.event_invite_people(uuid)', '1', '''avatar_path'', p.avatar_path,', '''avatar_path'', private.photo_of(p.id, p.avatar_path),'],
    array['public.member_names(uuid[])', '1', 'p.last_name, p.avatar_path', 'p.last_name, private.photo_of(p.id, p.avatar_path)'],
    array['public.my_blocks()', '1', '''avatar_path'', p.avatar_path,', '''avatar_path'', private.photo_of(p.id, p.avatar_path),'],
    array['public.my_contact_dates()', '1', 'p.aka end, p.avatar_path,', 'p.aka end, private.photo_of(p.id, p.avatar_path),'],
    array['public.my_contacts_page(text,text,uuid,integer)', '1', 'end as company, p.avatar_path', 'end as company, case when v.yes then p.avatar_path end as avatar_path'],
    array['public.my_contacts_table(text,text,jsonb,text,text,integer,integer)', '1', 'end as city, p.avatar_path,', 'end as city, case when p.id <> all (hld) then p.avatar_path end as avatar_path,'],
    array['public.my_email_prefs()', '1', 'else p.avatar_path end', 'else private.photo_of(p.id, p.avatar_path) end'],
    array['public.my_following()', '1', 'end as handle, p.avatar_path,', 'end as handle, private.photo_of(p.id, p.avatar_path) as avatar_path,'],
    array['public.my_network()', '3', 'p.last_name, p.avatar_path from', 'p.last_name, private.photo_of(p.id, p.avatar_path) as avatar_path from'],
    array['public.my_requests()', '1', '''avatar_path'', p.avatar_path,', '''avatar_path'', private.photo_of(p.id, p.avatar_path),'],
    array['public.my_wire_following()', '1', '''picture'', pr.avatar_path,', '''picture'', private.photo_of(pr.id, pr.avatar_path),'],
    array['public.team_invites_waiting(uuid)', '1', '''avatar_path'', p.avatar_path,', '''avatar_path'', private.photo_of(p.id, p.avatar_path),'],
    array['public.business_contacts_table(uuid,text,jsonb,text,text,integer,integer)', '1', 'end as city, p.avatar_path,',
      'end as city, case when p.id <> all ((select private.held_ids())::uuid[]) then p.avatar_path end as avatar_path,'],
    array['public.business_network(uuid)', '1', '''avatar_path'', p.avatar_path,', '''avatar_path'', private.photo_of(p.id, p.avatar_path),'],
    array['private.wire_promo_people_inner', '2', '''avatar_path'', f.avatar_path,', '''avatar_path'', private.photo_of(f.id, f.avatar_path),']
  ] loop
    d := pg_get_functiondef(case when position('(' in p[1]) > 0 then p[1]::regprocedure else p[1]::regproc::regprocedure end);
    if position(p[4] in d) > 0 then continue; end if;
    if (length(d) - length(replace(d, p[3], ''))) / length(p[3]) <> p[2]::int then
      raise exception '%: this text was not found % time(s): %', p[1], p[2], p[3];
    end if;
    execute replace(d, p[3], p[4]);
  end loop;
end $patch$;
