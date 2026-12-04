-- link_health: skip cards of hidden accounts (they're meant to be closed), check hiding and keeping,
-- and type the problem strings so a failure is reported instead of crashing the check.
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
begin
  if position('p.deleting_at is null and (not big' in d) = 0 then
    if position('where c.removed_at is null and (not big' in d) = 0 then raise exception 'link_health: loop pattern not found'; end if;
    d := replace(d, 'where c.removed_at is null and (not big', 'where c.removed_at is null and p.deleting_at is null and (not big');
  end if;
  d := replace(d, 'problems := problems || ''', 'problems := problems || text ''');
  if position('hiding an account' in d) = 0 then
    if position('    insert into events (host_id, title, starts_at, timezone)' in d) = 0 then raise exception 'link_health: events pattern not found'; end if;
    d := replace(d, '    insert into events (host_id, title, starts_at, timezone)',
'    update profiles set deleting_at = now() where id = a;
    n := n + 2; if public_card(ha, pcode, null) is not null then problems := problems || text ''hiding an account left its card open''; end if;
    update profiles set deleting_at = null where id = a;
    if public_card(ha, pcode, null) is null then problems := problems || text ''keeping a hidden account did not bring its card back''; end if;
    insert into events (host_id, title, starts_at, timezone)');
  end if;
  execute d;
end $patch$;
