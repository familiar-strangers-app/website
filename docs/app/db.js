// One way to read from the database (ticket 09): retries, and a time limit on each try, so a blip or a stalled
// request never shows as "not found" and never leaves a spinner up for minutes. Reads only: a write that ran out of
// time may still have landed, so writes don't come through here.
//
//   const r = await read(signal => request.abortSignal(signal))   // request: an sb.rpc(…) or sb.from(…) call;
//   r.state: 'answered' (r.data, which may be null or empty: "no such row" is an answer)
//            'refused'  (the database answered with an error trying again won't change: not allowed, no such
//                        function, a raised message; r.error, returned at once)
//            'failed'   (no answer after every try: dropped connection, time limit, a temporary server error; r.error)
//
// `ask(signal)` makes the request and returns a promise of { data, error, status } (what supabase-js answers). It
// knows nothing of supabase: a plain fetch works too, if it passes the signal on and answers in that shape.
// A thrown error counts as no answer.

// The numbers, in one place. A screen test shortens them from the page (window.__dbTiming, set before the app loads)
// so it doesn't wait 24 seconds.
export const timing = Object.assign({ tries: 3, limitMs: 8000, pauseMs: 700 }, globalThis.__dbTiming || {});

const wait = ms => new Promise(r => setTimeout(r, ms));

// Is this error worth another try? Network failures and our own time limit (status 0, or no code at all), and the
// server's temporary answers (5xx, 408, 429). Anything else the database said, with its code, is its answer.
// "No such function" (PostgREST's PGRST202, a 404) is always an answer, as lib.js's noSuchFn reads it.
// Exported for app.js's kept shares (review-fixes 21), which read a write's answer the same way.
export function temporary(e, status) {
  if (/could not find the function/i.test((e && e.message) || '')) return false;
  const s = typeof status === 'number' ? status : e && typeof e.status === 'number' ? e.status : null;
  if (s === 0) return true;
  if (s != null) return s >= 500 || s === 408 || s === 429;
  return !(e && e.code);
}

// One try: given up after limitMs, and the request aborted so the next try takes over.
async function once(ask, limitMs) {
  const ctl = new AbortController();
  let timer;
  const late = new Promise(r => { timer = setTimeout(() => { ctl.abort(); r({ late: true }); }, limitMs); });
  try {
    return await Promise.race([Promise.resolve().then(() => ask(ctl.signal)), late]);
  } catch (e) {
    return { thrown: e };
  } finally {
    clearTimeout(timer);
  }
}

// The same, for a write that only says how something stands (end a connection): sent twice it leaves
// what sending it once does, so a try that ran out of time can be made again. No other write comes through here.
// It's sent as whoever is signed in, so once the member who pressed has gone it isn't tried again.
export const sendSame = ask => read(ask, null, sameMember());

// A write that can be sent twice, when another of the member's own saves is at the same rows: the database gives one of the two
// up whole (40P01, 40001), and it goes through once the other is done. So it's sent once more, on those two answers only.
export async function sendTurn(ask, still) {
  const r = await read(ask, null, still);
  if (!r.error || !['40P01', '40001'].includes(r.error.code)) return r;
  await wait(timing.pauseMs);
  return still() ? read(ask, null, still) : r;
}

// Has the member signed in here gone since? const mine = sameMember(); …later, mine(). lib.js's memberLeft() says when.
let turn = 0;
export const nextMember = () => { turn++; };
export const sameMember = () => { const at = turn; return () => at === turn; };

// `own`: this read's own numbers in place of the ones above, for one that must not hold a screen up ({ tries: 1, limitMs: 3000 }).
// `still`: before another try, is there still anyone to ask for?
export async function read(ask, own, still) {
  const { tries, limitMs, pauseMs } = Object.assign({}, timing, own);
  let error = null;
  for (let i = 0; i < tries; i++) {
    if (i) await wait(pauseMs * i);
    if (i && still && !still()) break;
    const r = (await once(ask, limitMs)) || {};
    if (r.late) { error = { message: 'time limit', status: 0 }; continue; }
    if (r.thrown) { error = { message: String(r.thrown && r.thrown.message || r.thrown), status: 0 }; continue; }
    if (r.error) {
      if (!temporary(r.error, r.status)) return { state: 'refused', data: null, error: r.error };
      error = r.error; continue;
    }
    return { state: 'answered', data: r.data ?? null, count: r.count ?? null, error: null };
  }
  return { state: 'failed', data: null, error };
}
