// The work of the `emails` function, with the database (`rpc`) and the network (`fetch`) passed in, so
// tools/emails_run_check.mjs can run it with fakes. index.ts keeps only the Deno wiring.
import { inviteEmail, guestInviteEmail, confirmEmail, thanksEmail, workConfirmEmail } from './template.ts';
import { approvalEmail, claimEmail } from './wire_template.ts';
import { accountEmail } from './account_template.ts';
import { call, md5, reportingOn, scrub, sendRow, sendingTo, type Ctx, type Fetch, type Rpc } from '../_shared/mail/send.ts';

type Queue = {
  due: string; lim: number; label: string; count: string; kind: string;
  ref: (r: any) => string; key: (r: any) => Record<string, unknown>; build: (r: any, wireFrom: string) => Record<string, unknown>;
  sent?: string; retry?: string;   // the queue's old calls; a queue made since has none
  // The email holds words somebody typed, and only the app owner may know there is one. What went wrong is kept without the
  // answer's own text, and the run's answer, which other admins see problems from, counts none and lists no failure: the
  // database's own list of what's stuck has them
  quiet?: boolean;
};

// The kinds and refs are design Part 1's table; the key names are the old _sent / _retry arguments.
const QUEUES: Queue[] = [
  { due: 'invite_emails_due', lim: 40, label: 'invites', count: 'invites', kind: 'invite',
    ref: r => `${r.event_id}:${r.profile_id}`, key: r => ({ p_event: r.event_id, p_profile: r.profile_id }), build: r => inviteEmail(r),
    sent: 'invite_email_sent', retry: 'invite_email_retry' },
  // 7c PR 3: invites to a member's own contacts who aren't on the app (RSVP without an account)
  { due: 'guest_invite_emails_due', lim: 40, label: 'guest invites', count: 'guests', kind: 'guest_invite',
    ref: r => `${r.guest_invite_id}`, key: r => ({ p_id: r.guest_invite_id }), build: r => guestInviteEmail(r),
    sent: 'guest_invite_email_sent', retry: 'guest_invite_email_retry' },
  { due: 'confirm_emails_due', lim: 40, label: 'confirms', count: 'confirms', kind: 'confirm',
    ref: r => md5(String(r.token)), key: r => ({ p_token: r.token }), build: r => confirmEmail(r),
    sent: 'confirm_email_sent', retry: 'confirm_email_retry' },
  // ticket 51: the link that confirms a work email, to that address
  { due: 'work_email_confirms_due', lim: 20, label: 'work email confirms', count: 'work_confirms', kind: 'work_confirm',
    ref: r => md5(String(r.token)), key: r => ({ p_token: r.token }), build: r => workConfirmEmail(r),
    sent: 'work_email_confirm_sent', retry: 'work_email_confirm_retry' },
  // the thank-you to people who just joined the list
  { due: 'signup_thanks_due', lim: 20, label: 'thanks', count: 'thanks', kind: 'thanks',
    ref: r => `${r.signup_id}`, key: r => ({ p_signup: r.signup_id }), build: r => thanksEmail(r),
    sent: 'signup_thanks_sent', retry: 'signup_thanks_retry' },
  // new-look 58 part 4: a hold, a closed account, and the app owner's reply to a report
  { due: 'account_emails_due', lim: 20, label: 'emails', count: '', kind: 'account',
    ref: r => `${r.id}`, key: r => ({ p_id: r.id }), build: r => accountEmail(r), quiet: true },
];
// News wire W5a: only once WIRE_FROM is set (the wire's own subdomain). A row is handed out with a new token each time,
// so a second try differs in body: if an earlier try reached Resend, Resend answers 409, which is a failure, so a row
// that keeps answering 409 ends up stuck where the owner sees it rather than marked sent.
const WIRE: Queue[] = [
  { due: 'wire_approval_emails_due', lim: 20, label: 'wire approvals', count: 'approvals', kind: 'wire_approval',
    ref: r => `${r.sender_id}`, key: r => ({ p_sender: r.sender_id }), build: (r, from) => approvalEmail(r, from),
    sent: 'wire_approval_email_sent', retry: 'wire_approval_email_retry' },
  { due: 'wire_claim_emails_due', lim: 20, label: 'wire claims', count: 'claims', kind: 'wire_claim',
    ref: r => `${r.claim_id}`, key: r => ({ p_claim: r.claim_id }), build: (r, from) => claimEmail(r, from),
    sent: 'wire_claim_email_sent', retry: 'wire_claim_email_retry' },
];

async function runQueue(ctx: Ctx, q: Queue, counts: Record<string, number>, wireFrom: string, skipped: { n: number }) {
  const { data, error } = await call(ctx.rpc, q.due, { lim: q.lim });
  if (error) ctx.errors.push(`${q.label}: ${scrub(error)}`);
  for (const r of (Array.isArray(data) ? data : [])) {
    // a row whose ref or key can't be read is a failure of that row, never of the run
    let row;
    try { row = { kind: q.kind, ref: q.ref(r), key: q.key(r), build: () => q.build(r, wireFrom), label: q.label, oldSent: q.sent, oldRetry: q.retry, quiet: q.quiet }; }
    catch (e) { if (q.quiet) ctx.errors.push(`${q.label}: a row that can't be read`); else { counts[q.count + '_failed']++; ctx.errors.push(`${q.label}: ${scrub((e as Error)?.message ?? e)}`); } continue; }
    const out = await sendRow(ctx, row);
    if (q.quiet) continue;
    if (out.ok && out.skipped) skipped.n++;
    else if (out.ok) counts[q.count]++;
    else { counts[q.count + '_failed']++; ctx.errors.push(out.error); }
  }
}

// The answer: the 10 counters, errors and wire (ticket 60 took out the cover reminder's two). There is no `gave_up`: email_failed answers
// nothing, so this function can't tell a last try from the others (the database's stuck list has them).
// Ticket 61: outside production (allowAll not true) the answer also has `not_sent_here`, the rows done without a send
// because their address may not be mailed off production (send.ts, mayMailOffProduction) (all queues, wire included). Not `skipped`: a top-level
// `skipped` means the whole run was skipped, and private.job_problem_of reports it as a problem. Every answer also has
// `sending_to`: 'everyone' (production) or "test addresses and the owner's mailbox only"; `owner` is for the checks only.
export async function runEmails(o: { rpc: Rpc; fetch: Fetch; key: string; allowAll?: boolean; owner?: string; wireFrom: string | null | undefined }) {
  const out = { invites: 0, invites_failed: 0, guests: 0, guests_failed: 0, confirms: 0, confirms_failed: 0, work_confirms: 0, work_confirms_failed: 0, thanks: 0, thanks_failed: 0, errors: [] as string[] };
  const allowAll = o.allowAll === true;
  const ctx: Ctx = { rpc: o.rpc, fetch: o.fetch, key: o.key, reporting: await reportingOn(o.rpc, 'emails'), allowAll, owner: o.owner, errors: out.errors };
  const counts = out as unknown as Record<string, number>;
  const skipped = { n: 0 };
  const extra = () => (allowAll ? { sending_to: sendingTo(allowAll) } : { sending_to: sendingTo(allowAll), not_sent_here: skipped.n });
  for (const q of QUEUES) await runQueue(ctx, q, counts, '', skipped);
  if (!o.wireFrom) return { ...out, wire: 'WIRE_FROM not set', ...extra() };
  const w = { approvals: 0, approvals_failed: 0, claims: 0, claims_failed: 0 };
  for (const q of WIRE) await runQueue(ctx, q, w as unknown as Record<string, number>, o.wireFrom, skipped);
  return { ...out, wire: w, ...extra() };
}
