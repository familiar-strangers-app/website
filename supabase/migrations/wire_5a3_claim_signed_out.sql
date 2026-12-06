-- News wire W5a, part 3: claiming from the approval email without signing in first (Tim, 6 Dec 2026).
-- The approval email now links to /app/claim.html?s=<sender>&k=<code>. Signed out, that page shows which promos
-- the code is for and lets the sender say "This isn't us" straight away; claiming still needs an account, so
-- the page asks them to sign in or join and brings them back to the claim page in the app.
-- wire_claim_preview answers only for a code that matches and hasn't expired, and only with what the email
-- already said: the name, the domain, the sending address and the promo titles. No counts, no notes.
create or replace function public.wire_claim_preview(p_sender uuid, p_token text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'name', coalesce(s.display_name, s.domain), 'domain', s.domain, 'address', s.address,
    'claimed', s.business_id is not null,
    'promos', coalesce((select jsonb_agg(jsonb_build_object('title', p.title, 'published_at', p.published_at) order by p.published_at desc)
      from public.wire_promos p where p.sender_id = s.id and p.state = 'unclaimed' and p.audience = 'open'), '[]'::jsonb))
  from public.wire_senders s
  where s.id = p_sender and s.status <> 'blocked' and p_token is not null and length(p_token) = 64
    and s.claim_token_hash = private.wire_hash(p_token) and s.claim_token_expires_at > now();
$$;
revoke all on function public.wire_claim_preview(uuid, text) from public, anon, authenticated;
grant execute on function public.wire_claim_preview(uuid, text) to anon, authenticated;

-- "This isn't us" works signed out too: holding the code is the proof, as with wire_claim_confirm.
grant execute on function public.wire_claim_not_us(uuid, text) to anon;
