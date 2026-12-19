-- Three foreign keys get a full index (working notes, ticket 03), 19 Dec 2026.
--
-- board_bells.profile_id, board_favs.profile_id and board_invites.board_id each led only partial indexes, whose
-- conditions a lookup by the key alone doesn't imply. So deleting a member (or a board) read the whole table to find
-- the rows its cascade removes. Each gets one plain btree index on the key. The partial indexes stay as they are: they
-- keep the one-bell, one-favourite and one-open-invite rules.
--
-- Plain create index, not concurrently: a migration runs in a transaction, and the tables are small.
-- Safe to run twice (if not exists).
-- PHASE 2: confirm on staging (pg_indexes) that the three names below are free and no plain full index exists on these columns; then delete this line.

create index if not exists board_bells_profile_idx on public.board_bells (profile_id);
create index if not exists board_favs_profile_idx on public.board_favs (profile_id);
create index if not exists board_invites_board_idx on public.board_invites (board_id);
