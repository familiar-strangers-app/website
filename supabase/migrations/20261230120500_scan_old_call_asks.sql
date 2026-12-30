-- The old scan call asks too (new look, ticket 120 part 4, the database).
--
-- public.connect_by_card is what a page opened before ask_by_card, or a card kept by such a page, still calls. It hands
-- its four arguments to ask_by_card (20261230120000_scan_asks.sql), so a scan asks and both people say yes whichever
-- call carries it, by the same rules: in person, the wait, the day's 20, and an ask each way.
--
-- What it answers
--   * the id of the pair's row in public.connections, asked or connected, when there is one
--   * nothing (null) when there is none: the wait or the day's limit holds the ask, or the caller can't ask
--   * three errors and no others of its own: 'not signed in', 'card not found', 'own card'
-- Those pages try any other error again at every open for a week, so an error met while asking is tried once more here,
-- then written to the database's log and answered like the rest. A call the database cuts short (a timeout, a lost
-- connection) still fails, and is tried again.
--
-- The arguments, the return type, the grants and the search path are as they stand. Safe to run twice.

create or replace function public.connect_by_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns uuid language plpgsql security definer set search_path to 'public'
as $function$
declare me uuid := auth.uid(); c public.cards; ans jsonb; cid uuid;
begin
  if me is null then raise exception 'not signed in'; end if;
  c := private.resolve_card(p_token, p_face);
  if c.id is null then raise exception 'card not found'; end if;
  if c.profile_id = me then raise exception 'own card'; end if;
  for attempt in 1..2 loop
    begin
      ans := public.ask_by_card(p_handle, p_token, p_face, p_tag);
      exit;
    exception when others then
      raise warning 'connect_by_card: try % did not ask: % (%)', attempt, sqlerrm, sqlstate;
      exit when sqlstate = '42501';   -- the caller can't ask: no second try
    end;
  end loop;
  if ans ->> 'state' = 'no_card' then raise exception 'card not found'; end if;   -- the owner's account is gone or going
  select x.id into cid from public.connections x
  where least(x.requester, x.addressee) = least(me, c.profile_id) and greatest(x.requester, x.addressee) = greatest(me, c.profile_id);
  return cid;
end; $function$;

-- link_health(): its first scan through this call leaves an ask, not a connection. Patched in place: one text, which must
-- be there once, or this stops; every other line stays as it is. The two scans after it still get an id
do $patch$
declare d text := pg_get_functiondef('public.link_health()'::regprocedure);
  was text := 'where id = cid and status = ''accepted'' and face_id = fa and via_share is not null) then problems := problems || text ''scanning a work card did not connect''; end if;';
  now_is text := 'where id = cid and status = ''pending'' and requester = b and addressee = a and face_id = fa and via_share is not null) then problems := problems || text ''scanning a work card did not ask''; end if;';
begin
  if position(now_is in d) = 0 then
    if (length(d) - length(replace(d, was, ''))) / length(was) <> 1 then
      raise exception 'link_health: its first scan was not found once';
    end if;
    execute replace(d, was, now_is);
  end if;
end $patch$;
