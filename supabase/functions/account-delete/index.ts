import { createClient } from 'npm:@supabase/supabase-js@2.121.0';

// Deletes a member's account.
//  - From the app (Settings > Delete my account > Delete now): called with the member's own sign-in token.
//  - From pg_cron once a day: called with x-cron-secret, deletes accounts hidden for more than 30 days
//    (accounts_due_for_delete skips former members, so nobody is picked up twice).
// Two steps, in this order:
//  1. The database step, all or nothing: deleting the sign-in user. A trigger on auth.users makes the former member
//     in the same transaction (private.make_former_member: events handed to another admin and recorded, personal
//     rows gone, the sign-up emptied, the profile emptied). If it fails, the account, its rows and its pictures are
//     exactly as they were. Nothing is called before it (prepare_account_delete now runs inside it).
//  2. Only then the member's pictures (media/u/<id>/...): two tries; if they can't be removed the account is still
//     gone, and that is recorded, not thrown. The daily run also sweeps the folders of the last week's former members
//     and of any whose pictures were left, so a run that stopped between the two steps leaves nothing for good.
// Every failure is recorded with account_delete_failed (private.account_delete_failures); link_health(), and so the
// live check, reports how many are open. In the daily run one member's failure never stops the others.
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

  // Never throws: a failure to record must not change what the member is told.
  async function record(uid: string, via: 'now' | 'daily', step: 'database' | 'pictures', message: string) {
    const { error } = await admin.rpc('account_delete_failed', { p_uid: uid, p_via: via, p_step: step, p_error: message });
    if (error) console.error(`account-delete: could not record a ${step} failure for ${uid}: ${error.message}`);
  }

  async function remove(uid: string, via: 'now' | 'daily') {
    // 1. the database step: the whole deletion, in one transaction
    const { error } = await admin.auth.admin.deleteUser(uid);
    if (error) {
      console.error(`account-delete: account ${uid} was not deleted, nothing changed: ${error.message}`);
      await record(uid, via, 'database', error.message);
      throw error;
    }
    // 2. the account is gone from here on. A failure must not look like a failed delete.
    return await pictures(uid, via);
  }

  // A former member's pictures (media/u/<id>/...), two tries. Removed: any recorded pictures failure for them is
  // cleared. Not removed: recorded, and the daily sweep tries again.
  async function pictures(uid: string, via: 'now' | 'daily') {
    for (let attempt = 1; ; attempt++) {
      try {
        const paths = await files(`u/${uid}`);
        for (let i = 0; i < paths.length; i += 100) {
          const { error } = await admin.storage.from('media').remove(paths.slice(i, i + 100));
          if (error) throw error;
        }
        const { error } = await admin.rpc('account_delete_pictures_done', { p_uid: uid });
        if (error) console.error(`account-delete: could not clear the pictures failure for ${uid}: ${error.message}`);
        return { pictures: paths.length, pictures_left: false };
      } catch (e) {
        if (attempt < 2) continue;
        const message = (e as Error).message;
        console.error(`account-delete: account ${uid} is deleted but its pictures under media/u/${uid} are not: ${message}`);
        await record(uid, via, 'pictures', message);
        return { pictures: 0, pictures_left: true };
      }
    }
  }

  try {
    const secret = req.headers.get('x-cron-secret');
    if (secret) {
      const { data: ok } = await admin.rpc('cron_secret_ok', { p: secret });
      if (!ok) return json({ error: 'no' }, 401);
      const { data: due, error } = await admin.rpc('accounts_due_for_delete');
      if (error) throw error;
      let deleted = 0; const failed: string[] = []; const picturesLeft: string[] = [];
      for (const uid of (due || []) as string[]) {
        try { const r = await remove(uid, 'daily'); deleted++; if (r.pictures_left) picturesLeft.push(uid); }
        catch (e) { failed.push(`${uid}: ${(e as Error).message}`); }
      }
      // the sweep: former members of the last week, and any whose pictures were left, in case a run stopped between
      // the two steps (the database step done, the pictures not)
      const { data: sweep, error: sweepError } = await admin.rpc('accounts_pictures_to_sweep');
      if (sweepError) console.error(`account-delete: no sweep: ${sweepError.message}`);
      for (const uid of (sweep || []) as string[]) {
        const r = await pictures(uid, 'daily');
        if (r.pictures_left && !picturesLeft.includes(uid)) picturesLeft.push(uid);
      }
      return json({ due: (due || []).length, deleted, failed, pictures_left: picturesLeft });
    }
    const token = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
    if (!token) return json({ error: 'not signed in' }, 401);
    const { data: u, error } = await admin.auth.getUser(token);
    if (error || !u?.user) return json({ error: 'not signed in' }, 401);
    const body = await req.json().catch(() => ({}));
    if (body?.confirm !== 'delete') return json({ error: 'confirm missing' }, 400);
    const r = await remove(u.user.id, 'now');
    return json({ deleted: true, ...r });
  } catch (e) {
    return json({ error: (e as Error).message }, 500);
  }
});
