-- News wire W4, follow-up (7 Dec 2026). The app follows a business with an upsert (insert ... on conflict do update),
-- which needs UPDATE on every column it sends, the key included. wire_4_following's column list left business_id and
-- profile_id out, so following a business was refused. Rows stay limited to your own by the "own follows" policy;
-- promos stays writable only through wire_follow_set().
grant update (business_id, profile_id) on public.business_follows to authenticated;
