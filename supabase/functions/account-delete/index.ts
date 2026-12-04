import { createClient } from 'npm:@supabase/supabase-js@2';

// Deletes a member's account.
//  - From the app (Settings > Delete my account > Delete now): called with the member's own sign-in token.
//  - From pg_cron once a day: called with x-cron-secret, deletes accounts hidden for more than 30 days.
// Removes the member's pictures (media/u/<id>/...), hands business events to another admin,
// then deletes the sign-in user. Everything else in the database goes with it (foreign keys cascade).
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-cron-secret',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (b: unknown, status = 200) => Response.json(b, { status, headers: cors });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'POST only' }, 405);
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });

  async function files(prefix: string): Promise<string[]> {
    const out: string[] = [];
    for (let offset = 0; ; offset += 1000) {
      const { data, error } = await admin.storage.from('media').list(prefix, { limit: 1000, offset });
      if (error) throw error;
      for (const f of data || []) {
        if (f.id) out.push(`${prefix}/${f.name}`);
        else out.push(...await files(`${prefix}/${f.name}`));
      }
      if (!data || data.length < 1000) break;
    }
    return out;
  }

  async function remove(uid: string) {
    const paths = await files(`u/${uid}`);
    for (let i = 0; i < paths.length; i += 100) {
      const { error } = await admin.storage.from('media').remove(paths.slice(i, i + 100));
      if (error) throw error;
    }
    const { error: e1 } = await admin.rpc('prepare_account_delete', { p_uid: uid });
    if (e1) throw e1;
    const { error: e2 } = await admin.auth.admin.deleteUser(uid);
    if (e2) throw e2;
    return paths.length;
  }

  try {
    const secret = req.headers.get('x-cron-secret');
    if (secret) {
      const { data: ok } = await admin.rpc('cron_secret_ok', { p: secret });
      if (!ok) return json({ error: 'no' }, 401);
      const { data: due, error } = await admin.rpc('accounts_due_for_delete');
      if (error) throw error;
      let deleted = 0; const failed: string[] = [];
      for (const uid of (due || []) as string[]) {
        try { await remove(uid); deleted++; } catch (e) { failed.push(`${uid}: ${(e as Error).message}`); }
      }
      return json({ due: (due || []).length, deleted, failed });
    }
    const token = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
    if (!token) return json({ error: 'not signed in' }, 401);
    const { data: u, error } = await admin.auth.getUser(token);
    if (error || !u?.user) return json({ error: 'not signed in' }, 401);
    const body = await req.json().catch(() => ({}));
    if (body?.confirm !== 'delete') return json({ error: 'confirm missing' }, 400);
    const pictures = await remove(u.user.id);
    return json({ deleted: true, pictures });
  } catch (e) {
    return json({ error: (e as Error).message }, 500);
  }
});
