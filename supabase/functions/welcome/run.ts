// The `welcome` function's decision, with no Deno and no network of its own (review-fixes 25): the caller passes
// Supabase's `auth` and a `stamp` that sets signups.welcome_sent_at, so tools/welcome_run_check.mjs drives it with fakes.
//
// Production (allowAll true): Auth's invite ("You're in"); when they already have an account, Auth's sign-in mail
// instead; both failing answers 502 and stamps nothing. As before review-fixes 25.
// Off production: the same, only for an address send.ts's mayMailOffProduction allows (Resend's test addresses, the
// owner's one mailbox). Any other address: no call to Auth at all, stamped as after a send, and the answer is
// { ok: true, kind: 'not-sent-here' } (the app reads only `ok`).
import { mayMailOffProduction } from '../_shared/mail/send.ts';

export const APP_URL = 'https://familiarstrangers.org/app/';

type AuthAnswer = { error: { message?: string } | null };
export type Auth = {
  admin: { inviteUserByEmail: (email: string, opts: { redirectTo: string; data: Record<string, unknown> }) => PromiseLike<AuthAnswer> };
  signInWithOtp: (args: { email: string; options: { shouldCreateUser: boolean; emailRedirectTo: string } }) => PromiseLike<AuthAnswer>;
};

export async function welcomeSend(o: { email: any; firstName: unknown; allowAll: unknown; owner?: string; auth: Auth; stamp: () => PromiseLike<unknown> }) {
  if (o.allowAll !== true && !mayMailOffProduction(o.email, o.owner)) {
    await o.stamp();
    return { status: 200, body: { ok: true, kind: 'not-sent-here' } };
  }
  let kind = 'invite';
  const inv = await o.auth.admin.inviteUserByEmail(o.email, { redirectTo: APP_URL, data: { first_name: o.firstName } });
  if (inv.error) {
    kind = 'signin';
    const otp = await o.auth.signInWithOtp({ email: o.email, options: { shouldCreateUser: false, emailRedirectTo: APP_URL } });
    if (otp.error) return { status: 502, body: { error: 'email failed', detail: otp.error.message } };
  }
  await o.stamp();
  return { status: 200, body: { ok: true, kind } };
}
