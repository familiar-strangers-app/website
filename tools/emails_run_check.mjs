// Runs the `emails` and `reminders` functions' work (run.ts) with a fake database and a fake Resend: nothing is
// sent and no database is touched. Ticket 16's forced failure: thrown sends, refusals, a bad timezone, failed result
// calls, the idempotency keys, and the fall-back on a database without the migration.
// Run: node --experimental-strip-types --no-warnings tools/emails_run_check.mjs
import { createHash } from 'node:crypto';
import { runEmails } from '../supabase/functions/emails/run.ts';
import { runReminders, reminderEmail } from '../supabase/functions/reminders/run.ts';
import { md5, scrub, classify } from '../supabase/functions/_shared/mail/send.ts';
import * as send from '../supabase/functions/_shared/mail/send.ts';
import { readFileSync } from 'node:fs';
import { accountEmail } from '../supabase/functions/emails/account_template.ts';
import { inviteEmail, confirmEmail, thanksEmail, workConfirmEmail } from '../supabase/functions/emails/template.ts';

const errs = [];
const check = (name, ok, info = '') => { console.log((ok ? 'ok   ' : 'FAIL ') + name + (ok ? '' : '  ' + String(info).slice(0, 600))); if (!ok) errs.push(name); };

const U = n => `${String(n).repeat(8)}-${String(n).repeat(4)}-4${String(n).repeat(3)}-8${String(n).repeat(3)}-${String(n).repeat(12)}`;
const EV = U(1), P1 = U(2), P2 = U(3), P3 = U(4);
const ev = { starts_at: '2026-12-20T06:00:00Z', ends_at: null, timezone: 'Pacific/Auckland', title: 'Listening night', venue: 'The Room', city: 'Auckland' };
const invite = (p, email, extra = {}) => ({ ...ev, event_id: EV, profile_id: p, email, locale: 'en', from_name: 'Ana Ruiz', business: null, sender_name: 'Ana Ruiz', message: null, link_token: U(5), stop_token: U(6), ...extra });
const TOKEN_C = U(7), TOKEN_W = U(8);
const rows = () => ({
  invite_emails_due: [invite(P1, 'one@example.invalid'), invite(P2, 'two@example.invalid'), invite(P3, 'three@example.invalid')],
  guest_invite_emails_due: [{ ...invite(P1, 'guest@example.invalid'), guest_invite_id: U(9), first_name: 'Sam', stop_all_token: U('a') }],
  confirm_emails_due: [{ token: TOKEN_C, email: 'c@example.invalid', locale: 'en', what: 'all', sender: null }],
  work_email_confirms_due: [{ token: TOKEN_W, email: 'w@example.invalid', locale: 'en', stop_all_token: U('b') }],
  signup_thanks_due: [{ signup_id: U('c'), email: 't@example.invalid', first_name: 'Kim' }],
  // ticket 60: the cover reminder queue left the function; a row here would be ignored, never sent
  wire_cover_reminders_due: [{ week: '2026-12-21', kind: 'saturday', profile_id: P1, email: 'admin@example.invalid', first_name: 'Tim', deadline: 'x' }],
  wire_approval_emails_due: [{ sender_id: U('d'), address: 'news@north.invalid', name: 'North', title: 'Promo', token: 'e'.repeat(64) }],
  wire_claim_emails_due: [{ claim_id: U('e'), address: 'claim@north.invalid', business: 'North', claimant: 'Sam', token: 'f'.repeat(64), locale: 'en' }],
  reminder_emails_due: [
    { event_id: EV, profile_id: P1, email: 'r1@example.invalid', first_name: 'Ana', locale: 'en', title: 'Listening night', starts_at: ev.starts_at, timezone: 'Pacific/Auckland', venue: 'The Room', address: '1 Queen St', city: 'Auckland', series_id: null, regular: false, stop_token: U(6) },
    { event_id: EV, profile_id: P2, email: 'r2@example.invalid', first_name: 'Bo', locale: 'en', title: 'Listening night', starts_at: ev.starts_at, timezone: 'Pacific/Auckland', venue: null, address: null, city: 'Auckland', series_id: null, regular: true, stop_token: U(6) },
    { event_id: EV, profile_id: P3, email: 'r3@example.invalid', first_name: 'Cy', locale: 'ja', title: 'Listening night', starts_at: ev.starts_at, timezone: 'Pacific/Auckland', venue: null, address: null, city: null, series_id: null, regular: false, stop_token: U(6) },
  ],
});

// A fake database: answers each _due from `data`, records every call. `fail` names calls that answer an error,
// `throws` calls that throw.
// event_invites.resend_id and guest_invites.resend_id are `text unique`: like them, an id already stored on another row
// of the same table is refused (ticket 61's send-back).
function fakeDb({ data = rows(), fail = {}, throws = {} } = {}) {
  const calls = [];
  const unique = { invite: new Map(), guest_invite: new Map() };
  const uniqueOf = (fn, args) => fn === 'email_sent' ? [args.p_kind, JSON.stringify(args.p_key)]
    : fn === 'invite_email_sent' ? ['invite', JSON.stringify({ p_event: args.p_event, p_profile: args.p_profile })]
    : fn === 'guest_invite_email_sent' ? ['guest_invite', JSON.stringify({ p_id: args.p_id })] : [null, null];
  const rpc = async (fn, args) => {
    calls.push({ fn, args });
    if (throws[fn]) throw new Error(throws[fn]);
    if (fail[fn]) return { data: null, error: { message: fail[fn] } };
    const [table, row] = uniqueOf(fn, args || {});
    if (unique[table] && args.p_resend_id != null) {
      const had = unique[table].get(args.p_resend_id);
      if (had !== undefined && had !== row) return { data: null, error: { message: `duplicate key value violates unique constraint "${table}s_resend_id_key"` } };
      unique[table].set(args.p_resend_id, row);
    }
    if (fn.endsWith('_due')) return { data: data[fn] ?? [], error: null };
    return { data: null, error: null };
  };
  return { rpc, calls };
}
// A fake Resend: `answer(i, req)` gives the i-th request's answer (a Response, or throws). It keeps every key and
// body, and answers a repeated key with the same body as Resend does: the first answer again.
function fakeResend(answer = () => null) {
  const sent = [], byKey = new Map();
  const fetch = async (url, init) => {
    const i = sent.length;
    const req = { url, headers: init.headers, body: JSON.parse(init.body), raw: init.body };
    sent.push(req);
    const k = init.headers['Idempotency-Key'];
    const seen = byKey.get(k);
    if (seen && seen.raw === init.body) return new Response(JSON.stringify({ id: seen.id }), { status: 200 });
    if (seen) return new Response(JSON.stringify({ statusCode: 409, name: 'invalid_idempotent_request', message: 'The key was used with a different body.' }), { status: 409 });
    const a = answer(i, req);
    if (a) return a;
    const id = 're_' + i;
    byKey.set(k, { raw: init.body, id });
    return new Response(JSON.stringify({ id }), { status: 200 });
  };
  return { fetch, sent };
}
const json = (status, body) => new Response(typeof body === 'string' ? body : JSON.stringify(body), { status });
const results = calls => calls.filter(c => c.fn === 'email_sent' || c.fn === 'email_failed');
const noAddress = s => !/@/.test(s) && !/[0-9a-f]{8}-[0-9a-f]{4}-/.test(s);
const EMAIL_KEYS = 'invites,invites_failed,guests,guests_failed,confirms,confirms_failed,work_confirms,work_confirms_failed,thanks,thanks_failed,errors,wire,sending_to'; // ticket 61 added sending_to, on purpose

// ---------- a hold, a closed account and a reply to a report (new-look 58 part 4) ----------
{
  const SAID = 'Zzwords <b>you</b> & me', row = (n, kind, extra = {}) => ({ id: U(n), kind, email: `a${n}@example.invalid`, locale: 'en', message: null, first_name: 'Zzname', ...extra });
  const due = () => ({ account_emails_due: [row(1, 'account_on_hold', { message: SAID }), row(2, 'report_reply', { message: SAID, locale: 'ja' }), row(3, 'account_off_hold'), row(4, 'account_hold_ended', { locale: 'es-419' }), row(5, 'account_closed', { locale: 'xx' })] });
  const quiet = (out, db) => !/Zzwords|Zzname/.test(JSON.stringify(out) + JSON.stringify(db.calls));
  const run = (rs, o = {}) => { const db = fakeDb({ data: due(), ...o }); return runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, wireFrom: null }).then(out => ({ out, db })); };
  let rs = fakeResend(), { out, db } = await run(rs);
  const none = JSON.stringify((await run(fakeResend(), { data: {} })).out);   // the answer when there are none
  check('account: all five go, once each', rs.sent.length === 5 && results(db.calls).length === 5 && results(db.calls).every(c => c.fn === 'email_sent'), JSON.stringify(out));
  check('account: the answer doesn’t say there were any', JSON.stringify(out) === none, JSON.stringify(out));
  check('account: each greets by name, and the name is nowhere else', rs.sent.every(s => s.body.html.includes('Zzname') && !s.body.subject.includes('Zzname')) && quiet(out, db));
  { const old = due(); old.account_emails_due.forEach(r => { delete r.first_name; }); const o = fakeResend(), x = await run(o, { data: old });   // a database that doesn't give the name
    check('account: rows with no name: all five go', o.sent.length === 5 && results(x.db.calls).every(c => c.fn === 'email_sent') && o.sent[0].body.text.startsWith('Hi,\n') && o.sent.every(s => !/undefined|null/.test(s.raw))); }
  check('account: the key is the row', rs.sent[0].headers['Idempotency-Key'] === `fs/account/${U(1)}` && JSON.stringify(results(db.calls)[0].args) === JSON.stringify({ p_kind: 'account', p_key: { p_id: U(1) }, p_resend_id: 're_0' }), JSON.stringify(results(db.calls)[0]));
  check('account: the payload is the template, replies to support', due().account_emails_due.every((r, i) => rs.sent[i].raw === JSON.stringify(accountEmail(r))) && rs.sent.every(s => s.body.reply_to === 'support@familiarstrangers.org'));
  // what was typed is never in what's reported, whatever Resend or the network says
  for (const [how, answer, want] of [['a refusal that quotes it', () => json(422, { statusCode: 422, name: 'validation_error', message: SAID + ' Zzname' }), '422 validation_error'], ['a refusal that isn’t JSON', () => json(500, SAID), '500'],
      ['a name that quotes it', () => json(422, { name: SAID }), '422'], ['a thrown error that quotes it', () => { throw new TypeError(SAID); }, 'TypeError']]) {
    rs = fakeResend(answer); ({ out, db } = await run(rs));
    check(`account: ${how}: failed, without the words`, JSON.stringify(out) === none && results(db.calls).length === 5 && results(db.calls).every(c => c.fn === 'email_failed' && c.args.p_error === want) && quiet(out, db), JSON.stringify(out.errors));
  }
  rs = fakeResend(); ({ out } = await run(rs, { fail: { account_emails_due: 'Could not find the function public.account_emails_due' } }));
  check('account: a database without the queue: nothing sent, and it says so', rs.sent.length === 0 && out.errors.length === 1, JSON.stringify(out));
  rs = fakeResend(); db = fakeDb({ data: due() }); out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', wireFrom: null });
  check('account: off production none is handed over, each done with its own skip id', rs.sent.length === 0 && out.not_sent_here === 0 && new Set(results(db.calls).map(c => c.args.p_resend_id)).size === 5 && results(db.calls).every(c => c.args.p_resend_id.startsWith('skipped:not-production:')), JSON.stringify(out));
}

// ---------- the pieces ----------
for (const s of ['', 'a', 'abc', U(7), 'x'.repeat(55), 'x'.repeat(56), 'x'.repeat(64), 'ünïcødé ✓ 日本'])
  check(`md5 matches node's for ${JSON.stringify(s.slice(0, 12))} (${s.length})`, md5(s) === createHash('md5').update(s).digest('hex'), md5(s));
check('scrub cuts addresses, ids and tokens', scrub(`422 {"message":"Invalid \`to\` field: ana.ruiz+x@mail.example.com, <bo@x.io> for ${U(2)} token ${'a'.repeat(64)}"}`) === '422 {"message":"Invalid `to` field: [address], <[address]> for [id] token [token]"}',
  scrub(`422 {"message":"Invalid \`to\` field: ana.ruiz+x@mail.example.com, <bo@x.io> for ${U(2)} token ${'a'.repeat(64)}"}`));
check('scrub keeps 200 characters at most', scrub('y '.repeat(300)).length === 200);
{
  const a = await classify(json(200, { id: 're_1' }));
  const b = await classify(json(409, { statusCode: 409, name: 'invalid_idempotent_request', message: 'used with a different body' }));
  const c = await classify(json(409, { statusCode: 409, name: 'concurrent_idempotent_requests', message: 'in progress' }));
  const d = await classify(json(429, { statusCode: 429, name: 'rate_limit_exceeded', message: 'Too many requests' }));
  const e = await classify(json(500, 'oops'));
  const f = await classify(new Response('not json', { status: 200 }));
  check('200: sent, with its id', a.ok && a.id === 're_1');
  check('409 key already used with another body: failed, never counted as sent', !b.ok && b.error === '409 the key was already used with a different email; an earlier try may have gone out', JSON.stringify(b));
  check('409 same key still in flight: failed, tried later', !c.ok && c.error.startsWith('409 '));
  check('429: failed with the status and reason', !d.ok && d.error.startsWith('429 ') && d.error.includes('rate_limit_exceeded'));
  check('500: failed with the status', !e.ok && e.error === '500 oops');
  check('200 with an unreadable answer: failed, so the same key fetches the id next time', !f.ok && f.error === '200 unreadable answer');
}

// ---------- emails: a thrown send on the 2nd of 3 invites ----------
{
  const db = fakeDb();
  const rs = fakeResend((i, req) => { if (req.body.to === 'two@example.invalid') throw new TypeError('error sending request for url (https://api.resend.com/emails): connection reset, two@example.invalid'); });
  const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, wireFrom: 'Wire <wire@wire.example.invalid>' });
  check('emails: announces itself first', db.calls[0].fn === 'email_reporting_on' && db.calls[0].args.p_fn === 'emails');
  check('emails: the 3rd invite is sent after the 2nd threw', rs.sent.some(s => s.body.to === 'three@example.invalid') && out.invites === 2 && out.invites_failed === 1, JSON.stringify(out));
  check('emails: the later queues still run', out.guests === 1 && out.confirms === 1 && out.work_confirms === 1 && out.thanks === 1 && out.wire.approvals === 1 && out.wire.claims === 1, JSON.stringify(out));
  check('emails: the cover reminder queue is never asked (ticket 60)', !db.calls.some(c => c.fn.startsWith('wire_cover_reminder')) && !rs.sent.some(s => s.body.to === 'admin@example.invalid'), db.calls.map(c => c.fn).join());
  check('emails: exactly one result call per row (9 rows)', results(db.calls).length === 9, JSON.stringify(results(db.calls).map(c => c.fn)));
  const byRow = new Map();
  for (const c of results(db.calls)) { const k = c.args.p_kind + JSON.stringify(c.args.p_key); byRow.set(k, (byRow.get(k) || 0) + 1); }
  check('emails: no row reported twice', [...byRow.values()].every(n => n === 1) && byRow.size === 9);
  const f = results(db.calls).filter(c => c.fn === 'email_failed');
  check('emails: the thrown send is reported failed, with no address', f.length === 1 && f[0].args.p_kind === 'invite' && f[0].args.p_key.p_profile === P2 && f[0].args.p_error.startsWith('TypeError: ') && noAddress(f[0].args.p_error), JSON.stringify(f));
  check('emails: no old _sent or _retry calls once reporting is on', !db.calls.some(c => /_(sent|retry)$/.test(c.fn) && c.fn !== 'email_sent'));
  check('emails: the answer keeps its shape', Object.keys(out).join() === EMAIL_KEYS && Object.keys(out.wire).join() === 'approvals,approvals_failed,claims,claims_failed' && out.sending_to === 'everyone', Object.keys(out).join());
  check('emails: errors hold no address', out.errors.length === 1 && out.errors.every(noAddress), JSON.stringify(out.errors));
  const s = results(db.calls).find(c => c.fn === 'email_sent' && c.args.p_kind === 'invite');
  check('emails: email_sent carries kind, key and Resend id', s && s.args.p_key.p_event === EV && /^re_\d+$/.test(s.args.p_resend_id), JSON.stringify(s));

  // the idempotency key for each kind, as design Part 1's table
  const keyOf = to => rs.sent.find(x => x.body.to === to)?.headers['Idempotency-Key'];
  const want = {
    'one@example.invalid': `fs/invite/${EV}:${P1}`, 'guest@example.invalid': `fs/guest_invite/${U(9)}`,
    'c@example.invalid': `fs/confirm/${createHash('md5').update(TOKEN_C).digest('hex')}`, 'w@example.invalid': `fs/work_confirm/${createHash('md5').update(TOKEN_W).digest('hex')}`,
    't@example.invalid': `fs/thanks/${U('c')}`,
    'news@north.invalid': `fs/wire_approval/${U('d')}`, 'claim@north.invalid': `fs/wire_claim/${U('e')}`,
  };
  for (const [to, k] of Object.entries(want)) check(`key: ${k.split('/')[1]} is ${k.slice(0, 40)}…`, keyOf(to) === k, keyOf(to));
  check('key: the two confirm keys hold no token', !rs.sent.some(x => x.headers['Idempotency-Key'].includes(TOKEN_C) || x.headers['Idempotency-Key'].includes(TOKEN_W)));
  check('key: every key is at most 256 characters', rs.sent.every(x => x.headers['Idempotency-Key'].length <= 256));
  check('emails: the payload is the template, unchanged', rs.sent.find(x => x.body.to === 'one@example.invalid').raw === JSON.stringify(inviteEmail(rows().invite_emails_due[0]))
    && rs.sent.find(x => x.body.to === 'c@example.invalid').raw === JSON.stringify(confirmEmail(rows().confirm_emails_due[0]))
    && rs.sent.find(x => x.body.to === 'w@example.invalid').raw === JSON.stringify(workConfirmEmail(rows().work_email_confirms_due[0]))
    && rs.sent.find(x => x.body.to === 't@example.invalid').raw === JSON.stringify(thanksEmail(rows().signup_thanks_due[0])));
  // ticket 72: the three in the new look, as handed to Resend
  for (const to of ['c@example.invalid', 'w@example.invalid', 't@example.invalid'])
    check(`emails: ${to} goes out in the new look`, rs.sent.find(x => x.body.to === to).body.html.startsWith("<div style=\"font-family:'IBM Plex Mono',"));
  check('emails: the key and auth headers', rs.sent.every(x => x.headers.Authorization === 'Bearer k' && x.headers['Content-Type'] === 'application/json' && x.url === 'https://api.resend.com/emails'));
}

// ---------- emails: 500, 429 and a 409 for a reused key, and a bad timezone ----------
{
  const data = rows();
  data.invite_emails_due[1].timezone = 'Mars/Olympus_Mons';
  const db = fakeDb({ data });
  const rs = fakeResend((i, req) => {
    if (req.body.to === 'one@example.invalid') return json(500, { statusCode: 500, name: 'application_error', message: 'Something went wrong for one@example.invalid' });
    if (req.body.to === 'guest@example.invalid') return json(429, { statusCode: 429, name: 'rate_limit_exceeded', message: 'Too many requests.' });
    if (req.body.to === 'c@example.invalid') return json(409, { statusCode: 409, name: 'invalid_idempotent_request', message: 'Same key, different body.' });
    if (req.body.to === 't@example.invalid') return json(409, { statusCode: 409, name: 'concurrent_idempotent_requests', message: 'In progress.' });
  });
  const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, wireFrom: null });
  const res = results(db.calls);
  const of = kind => res.filter(c => c.args.p_kind === kind);
  check('bad timezone: that invite is failed without a send, and the run goes on', !rs.sent.some(x => x.body.to === 'two@example.invalid') && rs.sent.some(x => x.body.to === 'three@example.invalid')
    && of('invite').filter(c => c.fn === 'email_failed').some(c => c.args.p_key.p_profile === P2 && /RangeError/.test(c.args.p_error)), JSON.stringify(of('invite')));
  check('500: email_failed with the status, address cut', of('invite').some(c => c.fn === 'email_failed' && c.args.p_error.startsWith('500 ') && c.args.p_error.includes('[address]') && noAddress(c.args.p_error)), JSON.stringify(of('invite')));
  check('429: email_failed', of('guest_invite').length === 1 && of('guest_invite')[0].fn === 'email_failed' && of('guest_invite')[0].args.p_error.startsWith('429 '));
  check('409 reused key: email_failed with its reason, never email_sent', of('confirm').length === 1 && of('confirm')[0].fn === 'email_failed' && of('confirm')[0].args.p_error === '409 the key was already used with a different email; an earlier try may have gone out', JSON.stringify(of('confirm')));
  check('409 in flight: email_failed', of('thanks').length === 1 && of('thanks')[0].fn === 'email_failed');
  check('counts: invites 1 sent 2 failed, guests 0/1, confirms 0/1, thanks 0/1', out.invites === 1 && out.invites_failed === 2 && out.guests_failed === 1 && out.confirms === 0 && out.confirms_failed === 1 && out.thanks_failed === 1, JSON.stringify(out));
  check('email_sent is never called without a Resend id', res.filter(c => c.fn === 'email_sent').every(c => typeof c.args.p_resend_id === 'string' && c.args.p_resend_id));
  check('WIRE_FROM unset: wire is the old string and the wire queues are not asked', out.wire === 'WIRE_FROM not set' && !db.calls.some(c => c.fn.startsWith('wire_approval') || c.fn.startsWith('wire_claim')) && Object.keys(out).join() === EMAIL_KEYS);
  check('every failed row reported once, every reason without an address', res.length === 7 && res.every(c => c.fn === 'email_sent' || noAddress(c.args.p_error)) && out.errors.every(noAddress), JSON.stringify(out.errors));
}

// ---------- emails: a _due that fails, a result call that fails, then the row comes back ----------
{
  const db = fakeDb({ fail: { guest_invite_emails_due: `permission denied for ${U(2)} guest@example.invalid` }, throws: { email_sent: 'fetch failed' } });
  const rs = fakeResend();
  const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, wireFrom: 'W <w@w.invalid>' });
  check('a failed _due is noted, without an address, and the rest run', out.errors.some(e => e.startsWith('guest invites: ')) && out.confirms === 1 && out.errors.every(noAddress), JSON.stringify(out.errors));
  check('a thrown email_sent is noted per row and the run goes on', out.errors.filter(e => e.includes('result not saved')).length === 8 && out.invites === 3 && out.wire.claims === 1, JSON.stringify(out.errors.slice(0, 3)));
  // 10 minutes later the database hands the same rows out again: the same key, the same body, so Resend answers as before
  const db2 = fakeDb();
  const before = rs.sent.length;
  const out2 = await runEmails({ rpc: db2.rpc, fetch: rs.fetch, key: 'k', allowAll: true, wireFrom: 'W <w@w.invalid>' });
  const again = rs.sent.slice(before);
  check('the row that comes back carries the same key as before', again.filter(x => x.body.to === 'one@example.invalid')[0].headers['Idempotency-Key'] === rs.sent.find(x => x.body.to === 'one@example.invalid').headers['Idempotency-Key']);
  const inv = results(db2.calls).find(c => c.args.p_kind === 'invite' && c.args.p_key.p_profile === P1);
  check('…and is marked sent with the first id', inv.fn === 'email_sent' && inv.args.p_resend_id === 're_0', JSON.stringify(inv));
  check('…with nothing failed', out2.invites === 3 && out2.errors.length === 0, JSON.stringify(out2));
}

// ---------- emails: the fall-back on a database without the migration ----------
for (const how of ['answers an error', 'throws']) {
  const db = how === 'throws' ? fakeDb({ throws: { email_reporting_on: 'fetch failed' } }) : fakeDb({ fail: { email_reporting_on: 'Could not find the function public.email_reporting_on(p_fn)' } });
  const rs = fakeResend((i, req) => { if (req.body.to === 'two@example.invalid') throw new TypeError('network'); if (req.body.to === 'w@example.invalid') return json(500, 'down'); });
  const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, wireFrom: 'W <w@w.invalid>' });
  const names = db.calls.map(c => c.fn);
  check(`fall-back (email_reporting_on ${how}): no email_sent or email_failed`, !names.includes('email_sent') && !names.includes('email_failed'));
  check(`fall-back (${how}): the old calls, as before`, names.filter(n => n === 'invite_email_sent').length === 2 && names.filter(n => n === 'invite_email_retry').length === 1
    && names.includes('guest_invite_email_sent') && names.includes('confirm_email_sent') && names.includes('work_email_confirm_retry') && names.includes('signup_thanks_sent')
    && !names.some(n => n.startsWith('wire_cover_reminder')) && names.includes('wire_approval_email_sent') && names.includes('wire_claim_email_sent'), names.join());
  const s = db.calls.find(c => c.fn === 'signup_thanks_sent'), r = db.calls.find(c => c.fn === 'invite_email_retry');
  check(`fall-back (${how}): the old arguments, by their names`, JSON.stringify(s.args) === JSON.stringify({ p_signup: U('c'), p_resend_id: s.args.p_resend_id }) && /^re_/.test(s.args.p_resend_id)
    && JSON.stringify(r.args) === JSON.stringify({ p_event: EV, p_profile: P2 }), JSON.stringify([s.args, r.args]));
  check(`fall-back (${how}): the answer keeps its shape, and the 3rd invite went`, Object.keys(out).join() === EMAIL_KEYS && out.invites === 2 && out.work_confirms_failed === 1 && out.errors.length === 2, JSON.stringify(out));
  check(`fall-back (${how}): the old answer's errors are not added to`, !out.errors.some(e => e.includes('email_reporting_on')));
}

// ---------- reminders ----------
{
  const db = fakeDb();
  const rs = fakeResend((i, req) => { if (req.body.to === 'r2@example.invalid') throw new TypeError('connection reset to r2@example.invalid'); });
  const { status, body } = await runReminders({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, functions: 'https://proj.example.invalid/functions/v1' });
  check('reminders: announces itself first', db.calls[0].fn === 'email_reporting_on' && db.calls[0].args.p_fn === 'reminders');
  check('reminders: the 3rd is sent after the 2nd threw', status === 200 && body.due === 3 && body.sent === 2 && body.failed === 1 && rs.sent.some(x => x.body.to === 'r3@example.invalid'), JSON.stringify(body));
  check('reminders: the answer is {due, sent, failed, errors, sending_to} (ticket 61 added sending_to, on purpose)', Object.keys(body).join() === 'due,sent,failed,errors,sending_to' && body.sending_to === 'everyone', Object.keys(body).join());
  check('reminders: errors hold no address', body.errors.length === 1 && body.errors.every(noAddress), JSON.stringify(body.errors));
  const res = results(db.calls);
  check('reminders: one result call per row', res.length === 3 && res.filter(c => c.fn === 'email_failed').length === 1 && res.every(c => c.args.p_kind === 'reminder')
    && res.find(c => c.fn === 'email_failed').args.p_key.p_profile === P2 && noAddress(res.find(c => c.fn === 'email_failed').args.p_error), JSON.stringify(res));
  check('reminders: key fs/reminder/<event>:<profile>', rs.sent[0].headers['Idempotency-Key'] === `fs/reminder/${EV}:${P1}`);
  const m = rs.sent[0].body;
  check('reminders: stop link and List-Unsubscribe headers as before', m.html.includes(`https://familiarstrangers.org/app/email.html?stop=${U(6)}`) && m.headers['List-Unsubscribe'] === `<https://proj.example.invalid/functions/v1/email-stop?t=${U(6)}>`
    && m.headers['List-Unsubscribe-Post'] === 'List-Unsubscribe=One-Click' && m.from === 'Familiar Strangers <hello@familiarstrangers.org>' && m.subject === 'Tomorrow: Listening night', JSON.stringify(m.headers));
  check('reminders: words as before', m.html.includes('Hi Ana,') && m.html.includes('A reminder that this is on tomorrow.') && m.html.includes('Stop event reminders') && m.html.includes('The Room, 1 Queen St, Auckland')
    && rs.sent[2].body.subject === '明日：Listening night' && rs.sent[2].body.html.includes('イベントのリマインダーを止める'));
}
{
  const data = rows();
  data.reminder_emails_due[0].timezone = 'Not/AZone';
  const db = fakeDb({ data, fail: { email_sent: 'statement timeout' } });
  const rs = fakeResend((i, req) => req.body.to === 'r3@example.invalid' ? json(422, { statusCode: 422, name: 'validation_error', message: 'Invalid `to` field: r3@example.invalid' }) : null);
  const { body } = await runReminders({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, functions: 'https://p.invalid/functions/v1' });
  check('reminders: a bad timezone fails that row only, with no send', !rs.sent.some(x => x.body.to === 'r1@example.invalid') && body.due === 3 && body.sent === 1 && body.failed === 2, JSON.stringify(body));
  check('reminders: a failed email_sent is noted and the run goes on', body.errors.some(e => e === 'reminders: result not saved: statement timeout'), JSON.stringify(body.errors));
  check('reminders: a refusal is reported with its status and no address', results(db.calls).some(c => c.fn === 'email_failed' && c.args.p_error.startsWith('422 ') && noAddress(c.args.p_error)) && body.errors.every(noAddress), JSON.stringify(body.errors));
}
for (const how of ['answers an error', 'throws']) {
  const db = how === 'throws' ? fakeDb({ throws: { email_reporting_on: 'fetch failed' } }) : fakeDb({ fail: { email_reporting_on: 'Could not find the function' } });
  const rs = fakeResend((i, req) => req.body.to === 'r2@example.invalid' ? json(500, 'down') : null);
  const { status, body } = await runReminders({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, functions: 'https://p.invalid/functions/v1' });
  check(`reminders fall-back (email_reporting_on ${how}): no result calls at all, as before`, db.calls.map(c => c.fn).join() === 'email_reporting_on,reminder_emails_due', db.calls.map(c => c.fn).join());
  check(`reminders fall-back (${how}): the answer`, status === 200 && JSON.stringify(body) === JSON.stringify({ due: 3, sent: 2, failed: 1, errors: ['500 down'], sending_to: 'everyone' }), JSON.stringify(body));
}
{
  const db = fakeDb({ fail: { reminder_emails_due: `boom for r1@example.invalid` } });
  const rs = fakeResend();
  const { status, body } = await runReminders({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, functions: 'https://p.invalid/functions/v1' });
  check('reminders: a failed queue answers 500 {error} as before, without an address', status === 500 && body.error === 'boom for [address]' && rs.sent.length === 0 && body.sending_to === 'everyone' && Object.keys(body).join() === 'error,sending_to', JSON.stringify(body));
}
check('reminderEmail: no address part when there is none', !reminderEmail({ ...rows().reminder_emails_due[2] }, 'x').html.includes('<br>,'));

// ---------- ticket 61: outside production, only Resend's three test addresses are handed to Resend ----------
const SKIP = 'skipped:not-production:';
// review-fixes 25: off production the answer says who may be mailed there, now the owner's mailbox too
const OFF = "test addresses and the owner's mailbox only";
const isSkip = id => typeof id === 'string' && id.startsWith(SKIP) && /^[0-9a-f]{32}$/.test(id.slice(SKIP.length));
{
  const PROD = 'https://wbxeqxogzdcguwahoqnp.supabase.co';
  const isProd = v => (typeof send.isProduction === 'function' ? send.isProduction(v) : 'missing');
  check('production: one exported address, the same as private.is_production()', send.PRODUCTION_URL === PROD, String(send.PRODUCTION_URL));
  check('production: the exact address', isProd(PROD) === true, String(isProd(PROD)));
  check('production: with a trailing slash', isProd(PROD + '/') === true, String(isProd(PROD + '/')));
  for (const [what, v] of [['http://', 'http://wbxeqxogzdcguwahoqnp.supabase.co'], ['another ref (staging)', 'https://qdybanmddwohqfnthvzb.supabase.co'],
    ['the ref with a character added', 'https://wbxeqxogzdcguwahoqnpx.supabase.co'], ['a character before the ref', 'https://xwbxeqxogzdcguwahoqnp.supabase.co'],
    ['the ref one character short', 'https://wbxeqxogzdcguwahoqn.supabase.co'], ['another domain after it', PROD + '.example.test'], ['a path after it', PROD + '/functions/v1'],
    ['a space before it', ' ' + PROD], ['empty', ''], ['missing', undefined], ['null', null]])
    check(`not production: ${what}`, isProd(v) === false, String(isProd(v)));
}
{
  const isTest = v => (typeof send.isResendTestAddress === 'function' ? send.isResendTestAddress(v) : 'missing');
  for (const a of ['delivered@resend.dev', 'bounced@resend.dev', 'complained@resend.dev', 'delivered+anything@resend.dev', 'bounced+a.b-c_d9@resend.dev',
    'complained+x@resend.dev', 'DELIVERED@Resend.Dev', 'Complained+X@RESEND.DEV', '  delivered@resend.dev  '])
    check(`test address: ${JSON.stringify(a)}`, isTest(a) === true, String(isTest(a)));
  for (const a of ['', ' ', 'delivered@resend.dev.example.test', 'delivered@xresend.dev', 'delivered@sub.resend.dev', 'delivered2@resend.dev', 'xdelivered@resend.dev',
    'delivered+@resend.dev', 'delivered+a b@resend.dev', 'delivered+x@y@resend.dev', 'other@resend.dev', 'sam@example.test', 'ana.ruiz@gmail.com',
    'Sam <delivered@resend.dev>', 'delivered@resend.dev, ana.ruiz@gmail.com', 'delivered@resend.devx', null, undefined, ['delivered@resend.dev'], 42])
    check(`not a test address: ${JSON.stringify(a)}`, isTest(a) === false, String(isTest(a)));
}
// A data set with every kind of address: test ones (sent), made-up, real-looking and other @resend.dev ones (skipped).
const mixed = () => {
  const d = rows();
  d.invite_emails_due[0].email = 'delivered@resend.dev';
  d.invite_emails_due[1].email = 'ana.ruiz@gmail.com';
  d.invite_emails_due[2].email = 'other@resend.dev';
  d.guest_invite_emails_due[0].email = 'delivered+guest@resend.dev';
  d.confirm_emails_due[0].email = 'bounced@resend.dev';
  d.work_email_confirms_due[0].email = 'complained+w@resend.dev';
  d.signup_thanks_due[0].email = 'kim@example.test';
  d.wire_approval_emails_due[0].address = 'news@north.example.test';
  d.wire_claim_emails_due[0].address = 'bounced+claim@resend.dev';
  d.reminder_emails_due[0].email = 'delivered+r1@resend.dev';
  d.reminder_emails_due[1].email = 'bo@example.test';
  d.reminder_emails_due[2].email = 'cy.lee@gmail.com';
  return d;
};
const SENT_TO = ['delivered@resend.dev', 'delivered+guest@resend.dev', 'bounced@resend.dev', 'complained+w@resend.dev', 'bounced+claim@resend.dev'];
for (const allowAll of [false, undefined]) {
  const how = allowAll === false ? 'not production' : 'address unknown (allowAll missing)';
  const db = fakeDb({ data: mixed() });
  const rs = fakeResend();
  const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', ...(allowAll === false ? { allowAll } : {}), wireFrom: 'W <w@w.invalid>' });
  const res = results(db.calls);
  const sentTo = rs.sent.map(x => x.body.to);
  check(`emails, ${how}: only the test addresses reach Resend`, JSON.stringify(sentTo) === JSON.stringify(SENT_TO), JSON.stringify(sentTo));
  check(`emails, ${how}: delivered and delivered+label are sent with Resend's id`, ['invite', 'guest_invite'].every(k => res.some(c => c.fn === 'email_sent' && c.args.p_kind === k && /^re_\d+$/.test(c.args.p_resend_id))), JSON.stringify(res));
  check(`emails, ${how}: bounced and complained (and +label) are sent with Resend's id`, ['confirm', 'work_confirm', 'wire_claim'].every(k => res.some(c => c.fn === 'email_sent' && c.args.p_kind === k && /^re_\d+$/.test(c.args.p_resend_id))), JSON.stringify(res));
  const sk = res.filter(c => isSkip(c.args.p_resend_id));
  check(`emails, ${how}: made-up, real-looking and other @resend.dev rows are done with an id ${SKIP}<md5>`, sk.length === 4 && sk.every(c => c.fn === 'email_sent')
    && sk.some(c => c.args.p_kind === 'invite' && c.args.p_key.p_profile === P2) && sk.some(c => c.args.p_kind === 'invite' && c.args.p_key.p_profile === P3)
    && sk.some(c => c.args.p_kind === 'thanks' && c.args.p_key.p_signup === U('c')) && sk.some(c => c.args.p_kind === 'wire_approval' && c.args.p_key.p_sender === U('d')), JSON.stringify(sk));
  check(`emails, ${how}: no row failed, none retried, none reported twice`, res.length === 9 && !res.some(c => c.fn === 'email_failed') && new Set(res.map(c => c.args.p_kind + JSON.stringify(c.args.p_key))).size === 9);
  check(`emails, ${how}: sent counts leave the skipped out, nothing failed`, out.invites === 1 && out.invites_failed === 0 && out.guests === 1 && out.confirms === 1 && out.work_confirms === 1
    && out.thanks === 0 && out.thanks_failed === 0 && out.wire.approvals === 0 && out.wire.approvals_failed === 0 && out.wire.claims === 1, JSON.stringify(out));
  check(`emails, ${how}: skipped rows counted under not_sent_here, never a key named skipped`, out.not_sent_here === 4 && !('skipped' in out) && !('skipped' in out.wire), JSON.stringify(out));
  check(`emails, ${how}: errors empty, so job_problem_of reads it as healthy`, out.errors.length === 0 && Object.entries(out).every(([k, v]) => !k.endsWith('_failed') || v === 0), JSON.stringify(out));
}
{
  // production: every address goes to Resend, the answer as before
  const db = fakeDb({ data: mixed() });
  const rs = fakeResend();
  const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: true, wireFrom: 'W <w@w.invalid>' });
  check('emails, production: every address is handed to Resend, made-up and real-looking ones too', rs.sent.length === 9 && rs.sent.some(x => x.body.to === 'ana.ruiz@gmail.com') && rs.sent.some(x => x.body.to === 'kim@example.test'), rs.sent.length);
  check(`emails, production: no ${SKIP} and the answer keeps its shape`, !results(db.calls).some(c => String(c.args.p_resend_id).startsWith('skipped')) && Object.keys(out).join() === EMAIL_KEYS && out.invites === 3, JSON.stringify(out));
}
{
  // the old path (a database without ticket 16's migration): the skip goes through the queue's old _sent call
  const db = fakeDb({ data: mixed(), fail: { email_reporting_on: 'Could not find the function' } });
  const rs = fakeResend();
  const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: false, wireFrom: 'W <w@w.invalid>' });
  const olds = db.calls.filter(c => c.fn === 'invite_email_sent');
  check('emails, not production, old path: skipped rows go through the old _sent with the skip id', olds.length === 3 && olds.filter(c => isSkip(c.args.p_resend_id)).length === 2 && new Set(olds.map(c => c.args.p_resend_id)).size === 3
    && db.calls.some(c => c.fn === 'signup_thanks_sent' && isSkip(c.args.p_resend_id)) && db.calls.some(c => c.fn === 'wire_approval_email_sent' && isSkip(c.args.p_resend_id)), JSON.stringify(olds));
  check('emails, not production, old path: nothing retried, Resend called for the test addresses only', !db.calls.some(c => c.fn.endsWith('_retry')) && rs.sent.length === 5 && out.not_sent_here === 4, JSON.stringify(out));
}
{
  // reminders
  const db = fakeDb({ data: mixed() });
  const rs = fakeResend();
  const { status, body } = await runReminders({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: false, functions: 'https://p.invalid/functions/v1' });
  const res = results(db.calls);
  check('reminders, not production: only delivered+label reaches Resend', rs.sent.length === 1 && rs.sent[0].body.to === 'delivered+r1@resend.dev', JSON.stringify(rs.sent.map(x => x.body.to)));
  check(`reminders, not production: the made-up and real-looking ones are done with an id ${SKIP}<md5>`, res.length === 3 && res.every(c => c.fn === 'email_sent')
    && res.filter(c => isSkip(c.args.p_resend_id)).map(c => c.args.p_key.p_profile).join() === [P2, P3].join() && /^re_\d+$/.test(res.find(c => c.args.p_key.p_profile === P1).args.p_resend_id), JSON.stringify(res));
  check('reminders, not production: sent leaves them out, and sent is not fewer than due (job_problem_of healthy)', status === 200 && body.sent === 1 && body.failed === 0 && body.due === 1 && body.not_sent_here === 2
    && body.errors.length === 0 && !('skipped' in body), JSON.stringify(body));
  const db2 = fakeDb({ data: mixed() });
  const rs2 = fakeResend();
  const r2 = await runReminders({ rpc: db2.rpc, fetch: rs2.fetch, key: 'k', functions: 'https://p.invalid/functions/v1' });
  check('reminders, address unknown (allowAll missing): as not production', rs2.sent.length === 1 && r2.body.not_sent_here === 2, JSON.stringify(r2.body));
  const db3 = fakeDb({ data: mixed() });
  const rs3 = fakeResend();
  const r3 = await runReminders({ rpc: db3.rpc, fetch: rs3.fetch, key: 'k', allowAll: true, functions: 'https://p.invalid/functions/v1' });
  check('reminders, production: every address handed to Resend, the answer as before', rs3.sent.length === 3 && JSON.stringify(r3.body) === JSON.stringify({ due: 3, sent: 3, failed: 0, errors: [], sending_to: 'everyone' }), JSON.stringify(r3.body));
}
{
  // the payload rule: one string `to`, no cc or bcc, outside production
  const row = (payload, i) => ({ kind: 'invite', ref: 'r' + i, key: { p_id: i }, build: () => payload, label: 'test' });
  const cases = [
    ['an array `to`', { from: 'a', to: ['delivered@resend.dev'], subject: 's', html: 'h' }],
    ['no `to`', { from: 'a', subject: 's', html: 'h' }],
    ['a cc', { from: 'a', to: 'delivered@resend.dev', cc: 'x@gmail.com', subject: 's', html: 'h' }],
    ['a bcc', { from: 'a', to: 'delivered@resend.dev', bcc: ['delivered@resend.dev'], subject: 's', html: 'h' }],
  ];
  for (const [i, [what, payload]] of cases.entries()) {
    const db = fakeDb(); const rs = fakeResend();
    const ctx = { rpc: db.rpc, fetch: rs.fetch, key: 'k', reporting: true, allowAll: false, errors: [] };
    const out = await send.sendRow(ctx, row(payload, i));
    check(`sendRow, not production, ${what}: skipped, Resend never called`, rs.sent.length === 0 && out.ok && out.skipped === true && out.id === SKIP + createHash('md5').update(`fs/invite/r${i}`).digest('hex')
      && db.calls.length === 1 && db.calls[0].fn === 'email_sent' && db.calls[0].args.p_resend_id === out.id, JSON.stringify([out, db.calls]));
  }
  const db = fakeDb(); const rs = fakeResend();
  const out = await send.sendRow({ rpc: db.rpc, fetch: rs.fetch, key: 'k', reporting: true, allowAll: true, errors: [] }, row(cases[2][1], 9));
  check('sendRow, production: a cc goes to Resend as today', rs.sent.length === 1 && out.ok && !out.skipped, JSON.stringify(out));
  const db2 = fakeDb(); const rs2 = fakeResend();
  const out2 = await send.sendRow({ rpc: db2.rpc, fetch: rs2.fetch, key: 'k', reporting: true, allowAll: false, errors: [] }, row({ from: 'a', to: ' Delivered+X@Resend.dev ', subject: 's', html: 'h' }, 10));
  check('sendRow, not production: a test address is sent, unchanged, and not marked skipped', rs2.sent.length === 1 && rs2.sent[0].body.to === ' Delivered+X@Resend.dev ' && out2.ok && !out2.skipped && out2.id === 're_0', JSON.stringify(out2));
  const db3 = fakeDb(); const rs3 = fakeResend(() => { throw new Error('should not be called'); });
  const out3 = await send.sendRow({ rpc: db3.rpc, fetch: rs3.fetch, key: 'k', reporting: true, allowAll: false, errors: [] }, { ...row({}, 11), build: () => { throw new RangeError('bad timezone'); } });
  check('sendRow, not production: a row that can\'t be built still fails, as today', !out3.ok && db3.calls[0].fn === 'email_failed', JSON.stringify(out3));
}
// sending_to: always there, the mode the run went in, also when nothing was due (send-back on ticket 61)
for (const [allowAll, want] of [[true, 'everyone'], [false, OFF], [undefined, OFF]]) {
  const o = allowAll === undefined ? {} : { allowAll };
  for (const [what, data] of [['rows due', mixed()], ['nothing due', {}]]) {
    const e1 = await runEmails({ rpc: fakeDb({ data }).rpc, fetch: fakeResend().fetch, key: 'k', ...o, wireFrom: 'W <w@w.invalid>' });
    const e2 = await runEmails({ rpc: fakeDb({ data }).rpc, fetch: fakeResend().fetch, key: 'k', ...o, wireFrom: null });
    check(`emails sending_to (allowAll ${allowAll}, ${what}): ${want}`, e1.sending_to === want && e2.sending_to === want, JSON.stringify([e1.sending_to, e2.sending_to]));
    const r = await runReminders({ rpc: fakeDb({ data }).rpc, fetch: fakeResend().fetch, key: 'k', ...o, functions: 'https://p.invalid/functions/v1' });
    check(`reminders sending_to (allowAll ${allowAll}, ${what}): ${want}`, r.body.sending_to === want, JSON.stringify(r.body));
  }
  const rf = await runReminders({ rpc: fakeDb({ fail: { reminder_emails_due: 'boom' } }).rpc, fetch: fakeResend().fetch, key: 'k', ...o, functions: 'x' });
  check(`reminders sending_to on a failed queue (allowAll ${allowAll}): ${want}`, rf.status === 500 && rf.body.sending_to === want, JSON.stringify(rf.body));
}
{
  // the reminders `due` outside production: due + not_sent_here = rows handed out; a skipped row never puts sent below due
  const cases = [['all test addresses', ['delivered@resend.dev', 'bounced@resend.dev', 'complained+x@resend.dev']], ['none', ['a@example.test', 'b@gmail.com', 'c@resend.dev']],
    ['one of three', ['delivered@resend.dev', 'b@example.test', 'c@gmail.com']]];
  for (const [what, emails] of cases) {
    const data = rows(); emails.forEach((e, i) => { data.reminder_emails_due[i].email = e; });
    const { body } = await runReminders({ rpc: fakeDb({ data }).rpc, fetch: fakeResend().fetch, key: 'k', allowAll: false, functions: 'x' });
    check(`reminders due, not production (${what}): due + not_sent_here = 3, sent not below due`, body.due + body.not_sent_here === 3 && body.sent >= body.due && body.failed === 0, JSON.stringify(body));
    const p = await runReminders({ rpc: fakeDb({ data }).rpc, fetch: fakeResend().fetch, key: 'k', allowAll: true, functions: 'x' });
    check(`reminders due, production (${what}): due is the rows handed out, as before, no not_sent_here`, p.body.due === 3 && p.body.sent === 3 && !('not_sent_here' in p.body), JSON.stringify(p.body));
  }
  // a real failure outside production still shows as sent below due
  const data = rows(); data.reminder_emails_due[0].email = 'delivered@resend.dev'; data.reminder_emails_due[1].email = 'x@example.test'; data.reminder_emails_due[2].email = 'bounced@resend.dev';
  const { body } = await runReminders({ rpc: fakeDb({ data }).rpc, fetch: fakeResend((i, req) => req.body.to === 'bounced@resend.dev' ? json(500, 'down') : null).fetch, key: 'k', allowAll: false, functions: 'x' });
  check('reminders due, not production: a real failure still leaves sent below due', body.due === 2 && body.sent === 1 && body.failed === 1 && body.not_sent_here === 1, JSON.stringify(body));
}
{
  // the unique columns: two skipped invites and two skipped guest invites in one run, each saved with its own id
  const data = rows();
  data.invite_emails_due[0].email = 'a@example.test'; data.invite_emails_due[1].email = 'b@gmail.com'; data.invite_emails_due[2].email = 'delivered@resend.dev';
  data.guest_invite_emails_due = [{ ...data.guest_invite_emails_due[0], email: 'g1@example.test' }, { ...data.guest_invite_emails_due[0], guest_invite_id: U('f'), email: 'g2@example.test' }];
  for (const reporting of [true, false]) {
    const how = reporting ? 'email_sent' : 'old path';
    const db = fakeDb({ data, ...(reporting ? {} : { fail: { email_reporting_on: 'Could not find the function' } }) });
    const rs = fakeResend();
    const out = await runEmails({ rpc: db.rpc, fetch: rs.fetch, key: 'k', allowAll: false, wireFrom: null });
    const ids = db.calls.filter(c => ['email_sent', 'invite_email_sent', 'guest_invite_email_sent'].includes(c.fn) && (c.fn !== 'email_sent' || ['invite', 'guest_invite'].includes(c.args.p_kind)))
      .map(c => c.args.p_resend_id).filter(isSkip);
    check(`unique ids (${how}): two skipped invites and two skipped guest invites all saved`, ids.length === 4 && !out.errors.some(e => e.includes('result not saved')) && out.errors.length === 0, JSON.stringify(out.errors));
    check(`unique ids (${how}): four different ids, each the prefix and an md5`, new Set(ids).size === 4 && ids.every(isSkip), JSON.stringify(ids));
    check(`unique ids (${how}): each is md5 of the row's idempotency key`, ids.includes(SKIP + createHash('md5').update(`fs/invite/${EV}:${P1}`).digest('hex'))
      && ids.includes(SKIP + createHash('md5').update(`fs/guest_invite/${U('f')}`).digest('hex')), JSON.stringify(ids));
  }
  // the same row tried twice gets the same id (and a database that already holds it takes it again)
  const db = fakeDb({ data });
  await runEmails({ rpc: db.rpc, fetch: fakeResend().fetch, key: 'k', allowAll: false, wireFrom: null });
  const first = results(db.calls).filter(c => isSkip(c.args.p_resend_id)).map(c => c.args.p_resend_id);
  const before = db.calls.length;
  const again = await runEmails({ rpc: db.rpc, fetch: fakeResend().fetch, key: 'k', allowAll: false, wireFrom: null });
  const second = results(db.calls.slice(before)).filter(c => isSkip(c.args.p_resend_id)).map(c => c.args.p_resend_id);
  check('unique ids: the same rows tried again get the same ids, and are saved', first.length === 7 && new Set(first).size === 7 && JSON.stringify(first) === JSON.stringify(second) && again.errors.length === 0, JSON.stringify([first, second, again.errors]));
}
// ---------- review-fixes 25: off production, the owner's one mailbox (with or without a +label) may be mailed too ----------
// The real address is never in the repo; these cases use a made-up mailbox and its own fingerprint, passed in.
{
  const may = (v, own) => (typeof send.mayMailOffProduction === 'function' ? send.mayMailOffProduction(v, own) : 'missing');
  const MINE = 'sam.fake@owner.example.test';
  const OWN = createHash('md5').update(MINE).digest('hex');
  check('owner fingerprint: the real one is a 32-hex md5', typeof send.OWNER_MAILBOX_MD5 === 'string' && /^[0-9a-f]{32}$/.test(send.OWNER_MAILBOX_MD5), String(send.OWNER_MAILBOX_MD5));
  check('owner fingerprint: the made-up mailbox is not the real one', may(MINE) === false && may('sam.fake+x@owner.example.test') === false, String(may(MINE)));
  for (const a of ['delivered@resend.dev', 'bounced+x@resend.dev', ' Complained@Resend.dev '])
    check(`may mail off production, the real fingerprint: Resend's ${JSON.stringify(a)}`, may(a) === true, String(may(a)));
  for (const a of [MINE, 'sam.fake+alpha@owner.example.test', 'sam.fake+a.b_c-9@owner.example.test', 'Sam.Fake@Owner.Example.Test',
    'SAM.FAKE+Beta@OWNER.EXAMPLE.TEST', '  sam.fake+x@owner.example.test  ', '\tsam.fake@owner.example.test\n', 'delivered@resend.dev'])
    check(`may mail off production: ${JSON.stringify(a)}`, may(a, OWN) === true, String(may(a, OWN)));
  for (const a of ['other@owner.example.test', 'sam.fake2@owner.example.test', 'sam@owner.example.test', 'x+sam.fake@owner.example.test', 'other+sam.fake@owner.example.test',
    '+sam.fake@owner.example.test', 'sam.fake@xowner.example.test', 'sam.fake@mail.owner.example.test', 'sam.fake@owner.example.test.evil', 'sam.fake@owner.example',
    'sam.fake@example.test', 'kim@example.test', 'sam.fake@owner.example.test@owner.example.test', 'sam.fake@@owner.example.test', 'sam.fake', '@owner.example.test', 'sam.fake@',
    'Sam <sam.fake@owner.example.test>', 'sam.fake@owner.example.test, other@x.test', 's am.fake@owner.example.test', '', '   ', 'other@resend.dev',
    // a label is letters, digits, dot, underscore and hyphen only, as for Resend's test addresses: nothing a mail server could read as a second address
    'sam.fake+,kim@owner.example.test', 'sam.fake+;kim@owner.example.test', 'sam.fake+x>,kim@owner.example.test', 'sam.fake+"<kim@owner.example.test', 'sam.fake+x kim@owner.example.test',
    'sam.fake+(c)@owner.example.test', 'sam.fake+@owner.example.test', 'sam.fake+a+b@owner.example.test', 'sam.fake+x@owner.example.test,kim@owner.example.test', 'sam.fake@owner.example.test;kim',
    null, undefined, 42, [MINE], { to: MINE }])
    check(`may not mail off production: ${JSON.stringify(a)}`, may(a, OWN) === false, String(may(a, OWN)));
  // sendRow with the made-up fingerprint (ctx.owner stands in for the real one): the owner's mailbox is sent, unchanged
  const row = (payload, i) => ({ kind: 'invite', ref: 'o' + i, key: { p_id: i }, build: () => payload, label: 'test' });
  const go = async (payload, i, extra = {}) => { const db = fakeDb(); const rs = fakeResend(); const out = await send.sendRow({ rpc: db.rpc, fetch: rs.fetch, key: 'k', reporting: true, allowAll: false, errors: [], owner: OWN, ...extra }, row(payload, i)); return { db, rs, out }; };
  {
    const { db, rs, out } = await go({ from: 'a', to: ' Sam.Fake+Alpha@owner.example.test ', subject: 's', html: 'h' }, 1);
    check('sendRow, not production: the owner\'s mailbox with a +label is sent, the address unchanged', rs.sent.length === 1 && rs.sent[0].body.to === ' Sam.Fake+Alpha@owner.example.test ' && out.ok && !out.skipped && db.calls[0].args.p_resend_id === 're_0', JSON.stringify(out));
  }
  for (const [i, [what, payload]] of [['another name at the owner\'s domain', { to: 'other@owner.example.test' }], ['a look-alike label', { to: 'x+sam.fake@owner.example.test' }],
    ['the owner with a cc', { to: MINE, cc: 'other@x.test' }], ['the owner with a bcc', { to: MINE, bcc: [MINE] }], ['the owner in an array', { to: [MINE] }]].entries()) {
    const { db, rs, out } = await go({ from: 'a', subject: 's', html: 'h', ...payload }, 10 + i);
    check(`sendRow, not production, ${what}: skipped, Resend never called`, rs.sent.length === 0 && out.ok && out.skipped === true && out.id === SKIP + createHash('md5').update(`fs/invite/o${10 + i}`).digest('hex')
      && db.calls.length === 1 && db.calls[0].fn === 'email_sent', JSON.stringify(out));
  }
  {
    const { rs, out } = await go({ from: 'a', to: MINE, subject: 's', html: 'h' }, 20, { owner: undefined });
    check('sendRow, not production, no owner given: the real fingerprint decides, so the made-up mailbox is skipped', rs.sent.length === 0 && out.skipped === true, JSON.stringify(out));
    const p = await go({ from: 'a', to: 'other@owner.example.test', subject: 's', html: 'h' }, 21, { allowAll: true });
    check('sendRow, production: any address is sent, as today', p.rs.sent.length === 1 && p.out.ok && !p.out.skipped, JSON.stringify(p.out));
  }
  // the reminders and emails runs count the owner's mailbox as sent, the rest under not_sent_here (ctx.owner passed through)
  {
    const data = mixed(); data.reminder_emails_due[1].email = 'sam.fake+r@owner.example.test';
    const { body } = await runReminders({ rpc: fakeDb({ data }).rpc, fetch: fakeResend().fetch, key: 'k', allowAll: false, owner: OWN, functions: 'x' });
    check('reminders, not production: the owner\'s mailbox is sent, the other address not', body.sent === 2 && body.not_sent_here === 1 && body.due === 2 && body.sending_to === OFF, JSON.stringify(body));
    const d2 = mixed(); d2.signup_thanks_due[0].email = 'SAM.FAKE@owner.example.test';
    const out = await runEmails({ rpc: fakeDb({ data: d2 }).rpc, fetch: fakeResend().fetch, key: 'k', allowAll: false, owner: OWN, wireFrom: 'W <w@w.invalid>' });
    check('emails, not production: the owner\'s mailbox is sent, the rest as before', out.thanks === 1 && out.not_sent_here === 3 && out.sending_to === OFF, JSON.stringify(out));
  }
}
// the two index.ts files: the flag comes from SUPABASE_URL through isProduction, after the key check (no key: the run stops first)
for (const f of ['emails', 'reminders']) {
  const src = readFileSync(new URL(`../supabase/functions/${f}/index.ts`, import.meta.url), 'utf8');
  const keyAt = src.indexOf("if (!key) return Response.json({ skipped: 'RESEND_API_KEY not set' });"), flagAt = src.indexOf("allowAll: isProduction(Deno.env.get('SUPABASE_URL')),");
  check(`${f}/index.ts: allowAll is isProduction(SUPABASE_URL), set after the no-key stop`, keyAt > 0 && flagAt > keyAt && /import \{[^}]*\bisProduction\b[^}]*\} from '..\/_shared\/mail\/send.ts'/.test(src));
}

console.log('errors:', JSON.stringify(errs));
process.exit(errs.length ? 1 : 0);
