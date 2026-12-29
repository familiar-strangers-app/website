-- The four old answers on profiles stay in the database only (new look, ticket 78b): about, interests, host_interest and
-- share_interest. Members and strangers hold no SELECT, INSERT or UPDATE on them. New-look 82 keeps a member's answers in
-- public.profile_story, and no app file names these four.
--
-- Not add-only: it takes column grants away. No column, value, rule or function changes. What runs as the database's
-- owner goes on as before: private.make_former_member empties the four when an account is deleted.
-- A later migration must not grant them again; dropping the columns is a later batch.
-- Safe to run twice.

revoke select (about, interests, host_interest, share_interest), insert (about, interests, host_interest, share_interest),
  update (about, interests, host_interest, share_interest) on public.profiles from authenticated, anon;
