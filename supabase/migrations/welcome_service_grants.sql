-- The welcome function ("You're in" email after an admin approves someone) reads the signup and stamps
-- welcome_sent_at with the service key. service_role has no automatic table grants here, so the read
-- failed and the function answered "signup not found" (404) for every approval. Give it just what it uses.
grant select (id, email, first_name, approved) on public.signups to service_role;
grant update (welcome_sent_at) on public.signups to service_role;
