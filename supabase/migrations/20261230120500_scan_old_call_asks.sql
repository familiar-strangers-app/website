-- The old scan call asks too (new look, ticket 120 part 4, the database).
--
-- public.connect_by_card is what a page opened before ask_by_card, or a card kept by such a page, still calls. It hands
-- its four arguments to ask_by_card (20261230120000_scan_asks.sql), so a scan asks and both people say yes whichever
-- call carries it, by the same rules: in person, the wait, the day's 20, and an ask each way.
--
-- What it answers, for each answer of ask_by_card
--   * sent, connected_now, already_connected: the id of the pair's row in public.connections
--   * wait, limit: nothing (null). No ask was made, and trying again would change nothing
--   * no_card, own_card: the errors 'card not found' and 'own card'. With nobody signed in: 'not signed in'
-- Every other error goes up as it is, so a page never takes a fault for an answer and can try again: one the database
-- raises, an answer this file doesn't name, and ask_by_card's 'not allowed' (42501) for a caller with no profile or whose
-- account is going or gone. 40001 ('try again') gets one more try first, as the app gives it.
--
-- The arguments, the return type, the grants and the search path are as they stand. Safe to run twice.

create or replace function public.connect_by_card(p_handle text, p_token uuid, p_face uuid default null, p_tag text default null)
returns uuid language plpgsql security definer set search_path to 'public'
as $function$
declare me uuid := auth.uid(); c public.cards; ans jsonb;
begin
  if me is null then raise exception 'not signed in'; end if;
  c := private.resolve_card(p_token, p_face);
  if c.id is null then raise exception 'card not found'; end if;
  if c.profile_id = me then raise exception 'own card'; end if;
  begin
    ans := public.ask_by_card(p_handle, p_token, p_face, p_tag);
  exception when serialization_failure then
    ans := public.ask_by_card(p_handle, p_token, p_face, p_tag);
  end;
  case ans ->> 'state'
    when 'sent', 'connected_now', 'already_connected' then return (ans ->> 'connection_id')::uuid;
    when 'wait', 'limit' then return null;
    when 'no_card' then raise exception 'card not found';   -- the owner's account is gone or going, or the office account's
    when 'own_card' then raise exception 'own card';
    else raise exception 'connect_by_card: no such answer: %', ans ->> 'state';
  end case;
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
