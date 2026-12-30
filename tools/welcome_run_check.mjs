// Runs the `welcome` function's decision (supabase/functions/welcome/run.ts) with a fake Auth and a fake stamp: no
// Deno, no network, nothing sent (review-fixes 25). The table's `welcome` column: production invites anyone as today;
// off production only Resend's test addresses and the owner's one mailbox (any +label) reach Auth, and every other
// address is stamped and answered { ok: true, kind: 'not-sent-here' } with no call to Auth at all.
// The owner's real address is never in the repo: a made-up mailbox and its own fingerprint are passed in.
// Run: node --experimental-strip-types --no-warnings tools/welcome_run_check.mjs   (tools/welcome_run_check.py runs it in check.sh)
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import * as run from '../supabase/functions/welcome/run.ts';

const errs = [];
const check = (name, ok, info = '') => { console.log((ok ? 'ok   ' : 'FAIL ') + name + (ok ? '' : '  ' + String(info).slice(0, 600))); if (!ok) errs.push(name); };

const MINE = 'sam.fake@owner.example.test';
const OWN = createHash('md5').update(MINE).digest('hex');
const APP = 'https://familiarstrangers.org/app/';

// A fake Auth: records each call; `inviteFails` / `otpFails` make that call answer an error.
function fakeAuth({ inviteFails = false, otpFails = false } = {}) {
  const calls = [];
  const auth = {
    admin: { inviteUserByEmail: async (email, opts) => { calls.push({ fn: 'invite', email, opts }); return { data: null, error: inviteFails ? { message: 'already registered' } : null }; } },
    signInWithOtp: async (args) => { calls.push({ fn: 'otp', args }); return { data: null, error: otpFails ? { message: 'otp down' } : null }; },
  };
  return { auth, calls };
}
async function go(email, { allowAll = false, owner = OWN, inviteFails, otpFails, noOwner = false } = {}) {
  const { auth, calls } = fakeAuth({ inviteFails, otpFails });
  let stamped = 0;
  const o = { email, firstName: 'Kim', allowAll, auth, stamp: async () => { stamped++; } };
  if (!noOwner) o.owner = owner;
  const out = typeof run.welcomeSend === 'function' ? await run.welcomeSend(o) : { status: 0, body: { missing: true } };
  return { out, calls, stamped };
}
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// Production: any address, as today (invite; else the sign-in mail; else 502)
for (const email of ['kim@example.test', 'ana.ruiz@gmail.com', MINE, 'delivered@resend.dev']) {
  const r = await go(email, { allowAll: true });
  check(`production, ${email}: invited, stamped, { ok, kind: invite }`, r.out.status === 200 && same(r.out.body, { ok: true, kind: 'invite' }) && r.stamped === 1
    && r.calls.length === 1 && r.calls[0].fn === 'invite' && r.calls[0].email === email && same(r.calls[0].opts, { redirectTo: APP, data: { first_name: 'Kim' } }), JSON.stringify(r));
}
{
  const r = await go('ana.ruiz@gmail.com', { allowAll: true, inviteFails: true });
  check('production, an existing account: the sign-in mail instead, { ok, kind: signin }', r.out.status === 200 && same(r.out.body, { ok: true, kind: 'signin' }) && r.stamped === 1
    && r.calls.length === 2 && same(r.calls[1].args, { email: 'ana.ruiz@gmail.com', options: { shouldCreateUser: false, emailRedirectTo: APP } }), JSON.stringify(r));
  const f = await go('ana.ruiz@gmail.com', { allowAll: true, inviteFails: true, otpFails: true });
  check('production, both fail: 502 email failed, not stamped', f.out.status === 502 && f.out.body.error === 'email failed' && f.out.body.detail === 'otp down' && f.stamped === 0, JSON.stringify(f));
}

// Not production, allowed: Resend's test addresses and the owner's mailbox (exact, +label, any case, spaces around)
for (const email of ['delivered@resend.dev', 'bounced+x@resend.dev', 'complained@resend.dev', MINE, 'sam.fake+alpha@owner.example.test', 'SAM.Fake+B@Owner.Example.Test', '  sam.fake@owner.example.test ']) {
  const r = await go(email);
  check(`not production, ${JSON.stringify(email)}: Auth is asked, invited, stamped`, r.out.status === 200 && same(r.out.body, { ok: true, kind: 'invite' }) && r.stamped === 1
    && r.calls.length === 1 && r.calls[0].fn === 'invite' && r.calls[0].email === email, JSON.stringify(r));
}
{
  const r = await go('sam.fake+alpha@owner.example.test', { inviteFails: true });
  check('not production, the owner with an account: the sign-in mail, { ok, kind: signin }', same(r.out.body, { ok: true, kind: 'signin' }) && r.calls.map(c => c.fn).join() === 'invite,otp' && r.stamped === 1, JSON.stringify(r));
  const f = await go(MINE, { inviteFails: true, otpFails: true });
  check('not production, the owner, both fail: 502, not stamped, as production', f.out.status === 502 && f.out.body.error === 'email failed' && f.stamped === 0, JSON.stringify(f));
}

// Not production, not allowed: no call to Auth at all, stamped, { ok: true, kind: 'not-sent-here' }
for (const email of ['kim@example.test', 'ana.ruiz@gmail.com', 'other@owner.example.test', 'x+sam.fake@owner.example.test', 'other+sam.fake@owner.example.test',
  'sam.fake@mail.owner.example.test', 'sam.fake@xowner.example.test', 'other@resend.dev', 'Sam <sam.fake@owner.example.test>', '', null, undefined]) {
  for (const opt of [{}, { inviteFails: true }]) {
    const r = await go(email, opt);
    check(`not production, ${JSON.stringify(email)}${opt.inviteFails ? ' (has an account)' : ''}: Auth not asked, stamped, not-sent-here`, r.out.status === 200
      && same(r.out.body, { ok: true, kind: 'not-sent-here' }) && r.calls.length === 0 && r.stamped === 1, JSON.stringify(r));
  }
}
{
  // no fingerprint passed: the real one decides, so the made-up mailbox is not allowed; the test addresses still are
  const r = await go(MINE, { noOwner: true });
  check('not production, no owner given: the made-up mailbox is not the real one, so not sent', r.calls.length === 0 && r.out.body.kind === 'not-sent-here', JSON.stringify(r));
  const t = await go('delivered@resend.dev', { noOwner: true });
  check('not production, no owner given: a test address still reaches Auth', t.calls.length === 1 && t.out.body.kind === 'invite', JSON.stringify(t));
  // allowAll anything but true is not production
  for (const v of [undefined, null, 1, 'true']) {
    const { auth, calls } = fakeAuth();
    const out = await run.welcomeSend({ email: 'kim@example.test', firstName: 'Kim', allowAll: v, auth, owner: OWN, stamp: async () => {} });
    check(`allowAll ${JSON.stringify(v)}: not production`, calls.length === 0 && out.body.kind === 'not-sent-here', JSON.stringify(out));
  }
}

// index.ts: the flag is isProduction(SUPABASE_URL); the decision is run.ts's; no second copy of the rule
{
  const src = readFileSync(new URL('../supabase/functions/welcome/index.ts', import.meta.url), 'utf8');
  const r = readFileSync(new URL('../supabase/functions/welcome/run.ts', import.meta.url), 'utf8');
  check('welcome/index.ts: allowAll is isProduction(SUPABASE_URL), and it calls welcomeSend', /allowAll: isProduction\(Deno\.env\.get\(["']SUPABASE_URL["']\)\)/.test(src) && /welcomeSend\(/.test(src)
    && /import \{[^}]*\bisProduction\b[^}]*\} from ["']\.\.\/_shared\/mail\/send\.ts["']/.test(src));
  // who may ask for it (new-look 126 part 1): the caller's own answer from the database, before anything is read or sent
  const asks = src.indexOf('asCaller.rpc("may_answer_signups")'), stops = src.search(/if \(mayErr \|\| may !== true\) return json\(\{ error: "not allowed" \}, 403\)/);
  check('welcome/index.ts: asks may_answer_signups as the caller, and stops on anything but true', asks > 0 && stops > asks
    && /const asCaller = createClient\(url, Deno\.env\.get\("SUPABASE_ANON_KEY"\)!, \{\s*global: \{ headers: \{ Authorization: authHeader \} \}/.test(src));
  check('welcome/index.ts: that comes before the full-rights client, any read and the send', stops > 0 && stops < src.indexOf('SUPABASE_SERVICE_ROLE_KEY')
    && stops < src.indexOf('.from(') && stops < src.indexOf('await welcomeSend('));
  check('welcome/index.ts: asks nothing else about who the caller is', (src.match(/\.rpc\(/g) || []).length === 1);
  check('welcome/index.ts: never calls Auth\'s invite or sign-in mail itself', !/inviteUserByEmail|signInWithOtp/.test(src));
  check('welcome/run.ts: asks mayMailOffProduction from send.ts, no fingerprint or test-address rule of its own',
    /import \{[^}]*\bmayMailOffProduction\b[^}]*\} from ["']\.\.\/_shared\/mail\/send\.ts["']/.test(r) && !/[0-9a-f]{32}/.test(r) && !/resend\.dev/.test(r));
}

console.log('errors:', JSON.stringify(errs));
process.exit(errs.length ? 1 : 0);
