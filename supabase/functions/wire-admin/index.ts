import { createClient } from 'npm:@supabase/supabase-js@2.121.0';

// News wire (W1), Admin → Holding pen → "See the raw email". The signed-in admin's own token is used to ask the
// database for the file's path (admin_wire_raw_path refuses anyone else), then a link valid for one minute is made
// to the private bucket. The raw email is never public and the link soon stops working.
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
  const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  const auth = req.headers.get('Authorization') || '';
  if (!auth.startsWith('Bearer ')) return json({ error: 'sign in' }, 401);
  let id = '';
  try { id = String((await req.json()).id || ''); } catch { /* */ }
  if (!/^[0-9a-f-]{36}$/i.test(id)) return json({ error: 'bad id' }, 400);
  const asUser = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: auth } } });
  const { data: path, error } = await asUser.rpc('admin_wire_raw_path', { p_id: id });
  if (error) return json({ error: 'admins only' }, 403);
  if (!path) return json({ error: 'deleted' }, 404);
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data, error: e2 } = await admin.storage.from('wire-raw').createSignedUrl(path, 60, { download: `promo-${id.slice(0, 8)}.eml` });
  if (e2 || !data) return json({ error: 'no link' }, 500);
  return json({ url: data.signedUrl });
});
