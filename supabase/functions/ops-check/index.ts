import { createClient } from 'npm:@supabase/supabase-js@2.121.0';

// The live check and the weekly usage check call this instead of calling usage_report() and link_health()
// directly, so neither function has to be open to strangers (security baseline, 6 Dec 2026). It answers only
// with the right x-ops-secret header (OPS_CHECK_SECRET, kept in Supabase secrets and GitHub's repo secrets).
// ?check=links runs link_health(); ?check=usage runs usage_report(). Both run as the service role.
const enc = new TextEncoder();
function same(a: string, b: string) {
  const x = enc.encode(a), y = enc.encode(b);
  if (x.length !== y.length) return false;
  let d = 0;
  for (let i = 0; i < x.length; i++) d |= x[i] ^ y[i];
  return d === 0;
}

Deno.serve(async (req) => {
  const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json' } });
  const secret = (Deno.env.get('OPS_CHECK_SECRET') || '').trim();
  if (secret.length < 24) return json({ error: 'not set up' }, 503);
  if (!same((req.headers.get('x-ops-secret') || '').trim(), secret)) return json({ error: 'no' }, 401);
  const check = new URL(req.url).searchParams.get('check');
  const fn = check === 'links' ? 'link_health' : check === 'usage' ? 'usage_report' : null;
  if (!fn) return json({ error: 'which check?' }, 400);
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data, error } = await admin.rpc(fn);
  if (error) return json({ error: error.message }, 500);
  return json(data);
});
