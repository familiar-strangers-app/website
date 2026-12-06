// Sends the "You're in" email after an admin approves someone.
// Uses Supabase's own invite email (sent through Resend), so no extra keys are needed.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const APP_URL = "https://familiarstrangers.org/app/";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const authHeader = req.headers.get("Authorization") ?? "";

  // 1. Is the caller an admin? Ask the database as them.
  const asCaller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: isAdmin, error: adminErr } = await asCaller.rpc("am_i_admin");
  if (adminErr || !isAdmin) return json({ error: "not allowed" }, 403);

  let signupId = "";
  try { signupId = (await req.json()).signup_id ?? ""; } catch { /* empty */ }
  if (!/^[0-9a-f-]{36}$/i.test(signupId)) return json({ error: "bad signup id" }, 400);

  // 2. Look up the approved signup with full rights.
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: s, error: sErr } = await admin.from("signups")
    .select("id,email,first_name,approved").eq("id", signupId).single();
  if (sErr || !s) return json({ error: "signup not found" }, 404);
  if (!s.approved) return json({ error: "not approved" }, 400);

  // 3. Send the invite ("You're in") email. If they already have an account,
  //    send a normal sign-in email instead.
  let kind = "invite";
  const inv = await admin.auth.admin.inviteUserByEmail(s.email, {
    redirectTo: APP_URL,
    data: { first_name: s.first_name },
  });
  if (inv.error) {
    kind = "signin";
    const otp = await admin.auth.signInWithOtp({ email: s.email, options: { shouldCreateUser: false, emailRedirectTo: APP_URL } });
    if (otp.error) return json({ error: "email failed", detail: otp.error.message }, 502);
  }

  await admin.from("signups").update({ welcome_sent_at: new Date().toISOString() }).eq("id", s.id);
  return json({ ok: true, kind });
});
