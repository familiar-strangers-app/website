-- A hold and its emails, joined (new look, ticket 58 part 4). It comes after 20261230213716_hold_emails.sql and
-- 20261231120000_account_holds.sql, whichever of the two a database got first, and leaves the same behind either way.
--
-- The words used here: Kit is put on hold, or taken off it.
--
--   * private.account_holds.told_on and told_off: what became of the email that the hold started, and that it ended:
--     'waiting', 'sent' or 'not_sent', null when none was asked for. hold_emails adds them where the table is already there.
--   * admin_hold_put queues the email that Kit is on hold, admin_hold_end the one that the hold is over: in the same
--     transaction, only when that press changed something, so once however often it's pressed. A hold with no message
--     has no email when it starts (private.tell_on_hold), and one that ends before its email was tried has none at all
--     (private.tell_off_hold).
--   * admin_hold_put's answer has one more key, "already": true, when Kit was on hold before with another message, or none:
--     what was written now is not kept and not sent. The same message again (a try whose answer was lost) has no such key.
--   * admin_reports_page: a row has "hold_message", what was written to them for the hold they are on now; null when nothing was, or
--     they aren't on hold. The page tells its own press, whose answer was lost, from somebody else's hold by it.
--   * admin_report_open: "hold_email", told_on of the hold Kit is on now; null for someone not on hold.
--
-- No new grant. Adds only. Runs once: again after 20261231122000_hold_answers.sql it would undo part of it. Test: tools/rollback_tests/hold_tells_checks.sql.

alter table private.account_holds add column if not exists told_on text check (told_on in ('waiting', 'sent', 'not_sent')),
  add column if not exists told_off text check (told_off in ('waiting', 'sent', 'not_sent'));

create or replace function public.admin_hold_put(p_member uuid, p_report uuid, p_message text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare words text := nullif(btrim(p_message, E' \t\r\n'), ''); added uuid; other boolean := false;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  if not exists (select 1 from auth.users u where u.id = p_member)
     or exists (select 1 from public.profiles p where p.id = p_member and p.deleted_at is not null) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  if p_member = (select auth.uid()) or private.is_backoffice(p_member)
     or private.admin_kind_has(p_member, 'reports') then   -- an app owner: who may do this to others
    raise exception 'not this account' using errcode = '22023';
  end if;
  if char_length(words) > 2000 then raise exception 'message too long' using errcode = '22023'; end if;
  if p_report is not null and not exists (select 1 from private.person_reports x where x.id = p_report and x.about = p_member) then
    raise exception 'no such report' using errcode = 'P0002';
  end if;
  insert into private.account_holds (member, started_by, message, report, email)
  values (p_member, (select auth.uid()), words, p_report, (select u.email from auth.users u where u.id = p_member))
  on conflict (member) where ended_at is null do nothing returning id into added;
  if added is not null then
    perform private.tell_on_hold(added);
  else
    other := words is not null and not exists (select 1 from private.account_holds h where h.member = p_member and h.ended_at is null and h.message = words);
  end if;
  perform private.admin_log('admin_hold_put', 'changed', 'reports', 'member', p_member::text,
    jsonb_build_object('report', p_report, 'already', added is null));
  return jsonb_build_object('state', 'on_hold') || case when other then jsonb_build_object('already', true) else '{}'::jsonb end;
end $$;

create or replace function public.admin_hold_end(p_member uuid) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare ended uuid;
begin
  if not private.admin_can('reports') then raise exception 'admins only'; end if;
  update private.account_holds set ended_at = clock_timestamp(), ended_by = (select auth.uid()) where member = p_member and ended_at is null
  returning id into ended;
  if ended is not null then
    perform private.tell_off_hold(ended);
  elsif not exists (select 1 from auth.users u where u.id = p_member) then
    raise exception 'no such member' using errcode = 'P0002';
  end if;
  perform private.admin_log('admin_hold_end', 'changed', 'reports', 'member', p_member::text, jsonb_build_object('already', ended is null));
  return jsonb_build_object('state', 'off_hold');
end $$;
revoke all on function public.admin_hold_put(uuid, uuid, text), public.admin_hold_end(uuid) from public, anon;
grant execute on function public.admin_hold_put(uuid, uuid, text), public.admin_hold_end(uuid) to authenticated;

do $patch$
declare d text := pg_get_functiondef('public.admin_report_open(uuid)'::regprocedure);
  anchor text := '''deleting_at'', case when private.on_hold(x.about) then private.delete_asked_at(x.about) end,';
begin
  if position('''hold_email''' in d) > 0 then return; end if;
  if (length(d) - length(replace(d, anchor, ''))) / length(anchor) <> 1 then raise exception 'admin_report_open: the day an account goes was not found once'; end if;
  execute replace(d, anchor, anchor || '
      ''hold_email'', (select h.told_on from private.account_holds h where h.member = x.about and h.ended_at is null),');
end $patch$;

-- admin_reports_page: the text account_holds put in stays as it is, so that file can run again
do $patch$
declare d text := pg_get_functiondef('public.admin_reports_page(text,text,text,integer,integer)'::regprocedure); p text[];
begin
  if position('''hold_message''' in d) > 0 then return; end if;
  foreach p slice 1 in array array[
    array['x.about = any (hld) as held,',
      'x.about = any (hld) as held, (select h.message from private.account_holds h where h.member = x.about and h.ended_at is null) as held_words,'],
    array['''new'', is_new, ''on_hold'', held) order by ord)',
      '''hold_message'', held_words, ''new'', is_new, ''on_hold'', held) order by ord)']
  ] loop
    if (length(d) - length(replace(d, p[1], ''))) / length(p[1]) <> 1 then raise exception 'admin_reports_page: this text was not found once: %', p[1]; end if;
    d := replace(d, p[1], p[2]);
  end loop;
  execute d;
end $patch$;
