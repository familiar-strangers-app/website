// Sends the "You're in" email after an admin approves someone.
// Uses Supabase's own invite email (sent through Resend), so no extra keys are needed.
// Off production, only the addresses ../_shared/mail/send.ts allows there are sent to (review-fixes 25); the decision
// is run.ts's, checked by tools/welcome_run_check.mjs.
import "jsr:@supabase/functions-js@2.121.0/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2.121.0";
import { isProduction } from "../_shared/mail/send.ts";
import { welcomeSend } from "./run.ts";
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

  // 1. May the caller answer join requests (an admin whose kind may, with the code entered)? Ask the database as them.
  // Anything but a plain yes, the database not knowing the question included, reads and sends nothing.
  const asCaller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: may, error: mayErr } = await asCaller.rpc("may_answer_signups");
  if (mayErr || may !== true) return json({ error: "not allowed" }, 403);

  let signupId = "";
  try { signupId = (await req.json()).signup_id ?? ""; } catch { /* empty */ }
  if (!/^[0-9a-f-]{36}$/i.test(signupId)) return json({ error: "bad signup id" }, 400);

  // 2. Look up the approved signup with full rights.
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: s, error: sErr } = await admin.from("signups")
    .select("id,email,first_name,approved").eq("id", signupId).single();
  if (sErr || !s) return json({ error: "signup not found" }, 404);
  if (!s.approved) return json({ error: "not approved" }, 400);

  // 3. Send the invite ("You're in") email, or a sign-in email when they already have an account (run.ts).
  const { status, body } = await welcomeSend({
    email: s.email,
    firstName: s.first_name,
    allowAll: isProduction(Deno.env.get("SUPABASE_URL")),
    auth: admin.auth,
    stamp: () => admin.from("signups").update({ welcome_sent_at: new Date().toISOString() }).eq("id", s.id),
  });
  return json(body, status);
});
