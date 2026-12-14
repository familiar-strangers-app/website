-- Members hold no direct write on connections (review fixes, ticket 43, second half; review report NP 4), 16 Dec 2026.
--
-- first_link_kept (13 Dec) moved the app's connect, accept, decline and remove onto functions, and narrowed members'
-- direct writes to what the app on main still sent then, behind a trigger (private.connections_member_door). The app
-- on main has made no direct write on connections since 7d0c443 (it reads only), so the writes go now:
--   * members and strangers hold no INSERT, UPDATE or DELETE on connections, table-wide or by column. What staging
--     held on 14 Dec: authenticated DELETE (table-wide), INSERT (requester, addressee, source) and UPDATE (status,
--     accepted_at) by column; anon nothing. A table-wide revoke takes the column grants of the same kind with it; the
--     column revokes below say so in words, and do nothing more.
--   * the three write rules go with them; "see own connections" (SELECT) stays as it is, and so does SELECT.
--   * the door trigger and its function go: with no direct write left there's nothing for it to guard, and every
--     writer left is a security-definer function (connect_request, connect_by_card, connection_accept,
--     connection_decline, connection_remove, make_former_member, link_health), which the door let straight through.
--     Both were made on 13 Dec, after the baseline's snapshot, so they need no "baseline: drops" line.
-- The first link (public.first_links, its write trigger and its keep trigger) is not touched.
-- Nothing members call changes its arguments or the shape of its answer. Safe to run twice.
-- baseline: drops policy public.connections.send a request
-- baseline: drops policy public.connections.accept a request
-- baseline: drops policy public.connections.remove a connection

revoke insert, update, delete, truncate, references, trigger on public.connections from public, anon, authenticated;
revoke insert (requester, addressee, source), update (status, accepted_at) on public.connections from anon, authenticated;

drop policy if exists "send a request" on public.connections;
drop policy if exists "accept a request" on public.connections;
drop policy if exists "remove a connection" on public.connections;

drop trigger if exists connections_member_door on public.connections;
drop function if exists private.connections_member_door();
