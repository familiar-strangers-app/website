import { createClient } from 'npm:@supabase/supabase-js@2';
import { inviteEmail, guestInviteEmail, confirmEmail, thanksEmail, coverReminderEmail, workConfirmEmail } from './template.ts';
import { approvalEmail, claimEmail } from './wire_template.ts';

// Runs every minute from pg_cron (job `invite-emails`). Sends invite emails (members, and contacts not on the app), confirm emails and the thank-you
// to new sign-ups (signup_thanks_due) through Resend.
// The database decides who may be emailed (private.can_email); this only sends what invite_emails_due() hands it.
// News wire (W5a): the approval email and claim confirm emails, only once WIRE_FROM is set (the wire's own subdomain).
// News wire (W5c): reminders to admins to pick Monday's cover (wire_cover_reminders_due), from hello@.
// Each one is claimed before sending, so two runs never send the same email. A failed send goes back in the queue.
async function send(key: string, payload: Record<string, unknown>) {
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  if (!res.ok) return { ok: false, error: `${res.status} ${(await res.text()).slice(0, 200)}` };
  const j = await res.json();
  return { ok: true, id: j.id as string };
}

Deno.serve(async (req) => {
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: allowed } = await admin.rpc('cron_secret_ok', { p: req.headers.get('x-cron-secret') || '' });
  if (!allowed) return new Response('no', { status: 401 });
  const key = Deno.env.get('RESEND_API_KEY');
  if (!key) return Response.json({ skipped: 'RESEND_API_KEY not set' });

  const out = { invites: 0, invites_failed: 0, guests: 0, guests_failed: 0, confirms: 0, confirms_failed: 0, work_confirms: 0, work_confirms_failed: 0, thanks: 0, thanks_failed: 0, covers: 0, covers_failed: 0, errors: [] as string[] };

  const { data: invites, error: e1 } = await admin.rpc('invite_emails_due', { lim: 40 });
  if (e1) out.errors.push('invites: ' + e1.message);
  for (const r of invites || []) {
    const sent = await send(key, inviteEmail(r));
    if (sent.ok) { await admin.rpc('invite_email_sent', { p_event: r.event_id, p_profile: r.profile_id, p_resend_id: sent.id }); out.invites++; }
    else { await admin.rpc('invite_email_retry', { p_event: r.event_id, p_profile: r.profile_id }); out.invites_failed++; out.errors.push(sent.error!); }
  }

  // 7c PR 3: invites to a member's own contacts who aren't on the app (RSVP without an account)
  const { data: guests, error: e7 } = await admin.rpc('guest_invite_emails_due', { lim: 40 });
  if (e7) out.errors.push('guest invites: ' + e7.message);
  for (const r of guests || []) {
    const sent = await send(key, guestInviteEmail(r));
    if (sent.ok) { await admin.rpc('guest_invite_email_sent', { p_id: r.guest_invite_id, p_resend_id: sent.id }); out.guests++; }
    else { await admin.rpc('guest_invite_email_retry', { p_id: r.guest_invite_id }); out.guests_failed++; out.errors.push(sent.error!); }
  }

  const { data: confirms, error: e2 } = await admin.rpc('confirm_emails_due', { lim: 40 });
  if (e2) out.errors.push('confirms: ' + e2.message);
  for (const r of confirms || []) {
    const sent = await send(key, confirmEmail(r));
    if (sent.ok) { await admin.rpc('confirm_email_sent', { p_token: r.token, p_resend_id: sent.id }); out.confirms++; }
    else { await admin.rpc('confirm_email_retry', { p_token: r.token }); out.confirms_failed++; out.errors.push(sent.error!); }
  }

  // ticket 51: the link that confirms a work email, to that address. A database without the function (before the
  // migration) answers an error, which is noted and nothing else changes.
  const { data: works, error: e8 } = await admin.rpc('work_email_confirms_due', { lim: 20 });
  if (e8) out.errors.push('work email confirms: ' + e8.message);
  for (const r of works || []) {
    const sent = await send(key, workConfirmEmail(r));
    if (sent.ok) { await admin.rpc('work_email_confirm_sent', { p_token: r.token, p_resend_id: sent.id }); out.work_confirms++; }
    else { await admin.rpc('work_email_confirm_retry', { p_token: r.token }); out.work_confirms_failed++; out.errors.push(sent.error!); }
  }

  // the thank-you to people who just joined the list
  const { data: thanks, error: e5 } = await admin.rpc('signup_thanks_due', { lim: 20 });
  if (e5) out.errors.push('thanks: ' + e5.message);
  for (const r of thanks || []) {
    const sent = await send(key, thanksEmail(r));
    if (sent.ok) { await admin.rpc('signup_thanks_sent', { p_signup: r.signup_id, p_resend_id: sent.id }); out.thanks++; }
    else { await admin.rpc('signup_thanks_retry', { p_signup: r.signup_id }); out.thanks_failed++; out.errors.push(sent.error!); }
  }

  // News wire W5c: reminders to pick Monday's cover, to admins (skipped once it's picked)
  const { data: covers, error: e6 } = await admin.rpc('wire_cover_reminders_due', { lim: 20 });
  if (e6) out.errors.push('cover reminders: ' + e6.message);
  for (const r of covers || []) {
    const sent = await send(key, coverReminderEmail(r));
    if (sent.ok) { await admin.rpc('wire_cover_reminder_sent', { p_week: r.week, p_kind: r.kind, p_profile: r.profile_id, p_resend_id: sent.id }); out.covers++; }
    else { await admin.rpc('wire_cover_reminder_retry', { p_week: r.week, p_kind: r.kind, p_profile: r.profile_id }); out.covers_failed++; out.errors.push(sent.error!); }
  }

  const wireFrom = Deno.env.get('WIRE_FROM');
  if (!wireFrom) { (out as Record<string, unknown>).wire = 'WIRE_FROM not set'; return Response.json(out); }
  const w = { approvals: 0, approvals_failed: 0, claims: 0, claims_failed: 0 };
  const { data: approvals, error: e3 } = await admin.rpc('wire_approval_emails_due', { lim: 20 });
  if (e3) out.errors.push('wire approvals: ' + e3.message);
  for (const r of approvals || []) {
    const sent = await send(key, approvalEmail(r, wireFrom));
    if (sent.ok) { await admin.rpc('wire_approval_email_sent', { p_sender: r.sender_id, p_resend_id: sent.id }); w.approvals++; }
    else { await admin.rpc('wire_approval_email_retry', { p_sender: r.sender_id }); w.approvals_failed++; out.errors.push(sent.error!); }
  }
  const { data: claims, error: e4 } = await admin.rpc('wire_claim_emails_due', { lim: 20 });
  if (e4) out.errors.push('wire claims: ' + e4.message);
  for (const r of claims || []) {
    const sent = await send(key, claimEmail(r, wireFrom));
    if (sent.ok) { await admin.rpc('wire_claim_email_sent', { p_claim: r.claim_id, p_resend_id: sent.id }); w.claims++; }
    else { await admin.rpc('wire_claim_email_retry', { p_claim: r.claim_id }); w.claims_failed++; out.errors.push(sent.error!); }
  }
  return Response.json({ ...out, wire: w });
});
