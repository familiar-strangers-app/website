import { createClient } from 'npm:@supabase/supabase-js@2.121.0';

// The List-Unsubscribe header in every invite email points here. Mail apps send a one-click POST
// ("List-Unsubscribe=One-Click", RFC 8058); that stops invites from that sender, exactly like the footer's
// "Stop invites from …" link. A GET (someone opening the address) goes to the stop page, which asks the
// same function and says what changed.
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  const t = (new URL(req.url).searchParams.get('t') || '').trim();
  if (!UUID.test(t)) return new Response('Not found', { status: 404 });
  if (req.method === 'GET') return Response.redirect(`https://familiarstrangers.org/app/email.html?stop=${t}`, 303);
  if (req.method !== 'POST') return new Response('Method not allowed', { status: 405 });
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data, error } = await admin.rpc('email_stop', { p_token: t });
  if (error) return new Response('Try again', { status: 500 });
  return new Response(data?.ok ? 'Done' : 'Not found', { status: data?.ok ? 200 : 404 });
});
