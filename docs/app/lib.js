import { createClient } from './vendor/supabase-js-2.49.4.js';
import { t, locale } from './i18n.js?v=20270103003608';
import { nextMember, sameMember } from './db.js?v=20270103003608';

const cfg = window.FS_CONFIG || {};
export const sb = createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'implicit' },
  global: { fetch: (...a) => fetch(...a).then(r => { noteTime(r); return r; }) }
});
// The database's clock, from the time on its last answer, so nothing has to trust this phone's. null when the browser can't
// read that.
let ahead = null;
function noteTime(r) { try { const at = Date.parse(r.headers.get('date')); if (at) ahead = at - Date.now(); } catch (e) {} }
export const serverTime = () => ahead === null ? null : Date.now() + ahead;

// Who's signed in here, for a page a link opens, which can't wait: the session, null when nobody is, or undefined when
// that isn't known within ms (a sign-in that has to be renewed, on a connection that can't). Until it's known, every
// call `sb` makes waits for the same renewal, reads a stranger may make included, so those go through asStranger().
export const sessionSoon = ms => Promise.race([sb.auth.getSession().then(r => r.error ? undefined : r.data.session, () => undefined), new Promise(r => setTimeout(r, ms))]);
// A second client with no sign-in at all: it never reads, renews or clears the one kept in this browser. Only for a card
// link and an event link (card.js, event.js) while it isn't known who's signed in.
let stranger = null;
export const asStranger = () => stranger = stranger || createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY, {
  auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: 'fs-stranger' } });

// The QR library, from our own site (vendor/), fetched only when a QR is about to be drawn (review-fixes 18). Every QR
// in the app, the card and business pages and the posters asks this one loader. A load that fails is tried twice more,
// a little apart, before the draw gives up, and a failure isn't kept: the next draw starts again. Each retry asks a new
// address (?try=n), since Chrome keeps a failed module load and answers the same address with the same failure.
let qrLib = null, qrTries = 0;
export function loadQR() {
  if (!qrLib) qrLib = (async () => {
    for (let n = 0; ; n++) {
      const tryNo = qrTries++;
      try { return (await import('./vendor/qrcode-1.5.4.js' + (tryNo ? '?try=' + tryNo : ''))).default; }
      catch (e) { if (n >= 2) { qrLib = null; throw e; } await new Promise(r => setTimeout(r, 700 * (n + 1))); }
    }
  })();
  return qrLib;
}

// A device still holding a deleted member's sign-in gets every call refused with this (the database's request gate,
// ticket 27) until the token runs out. On that answer, forget the sign-in on this device only (no network needed: the
// stored session goes first, then the client's own local sign-out) and carry on as a stranger, so links still open.
export const isGone = e => !!e && e.code === '42501' && /this account was deleted/.test(e.message || '');
// The same refusal, for an account the app owner closed (new-look 58 part 4): the app says so (app.js, closedView)
export const isClosed = e => isGone(e) && e.details === 'closed';
export async function forgetGoneSession() {
  dropSearches();
  try { for (const k of Object.keys(localStorage)) if (/^sb-.+-auth-token/.test(k)) localStorage.removeItem(k); } catch (e) {}
  try { await sb.auth.signOut({ scope: 'local' }); } catch (e) {}
}
// Someone whose account is on hold gets this instead (new-look 58 part 4), for everything but the few calls their one page
// makes. They stay signed in: the app shows that page (app.js, holdView).
export const isOnHold = e => !!e && e.code === 'FS001';
// The app's own screens (admin, business) read a 42501 as "admins only". So that a dead sign-in never shows that,
// every database answer passes this check first: on the gate's refusal, cb runs once, with it. onHold runs on each answer that says
// on hold, unless whoever asked has signed out since. Installed on the client's
// query builder, which both from() and rpc() use; does nothing where there is no such builder (the test stub).
export function onGoneRefusal(cb, onHold) {
  try {
    let o = Object.getPrototypeOf(sb.from('profiles').select('id'));
    while (o && o !== Object.prototype && !Object.prototype.hasOwnProperty.call(o, 'then')) o = Object.getPrototypeOf(o);
    if (!o || o === Object.prototype || o === Promise.prototype || o.__fsGone) return;
    const orig = o.then; let fired = false; o.__fsGone = true;
    o.then = function (ok, bad) {
      const mine = sameMember();
      return orig.call(this, r => {
        if (!fired && r && isGone(r.error)) { fired = true; cb(r.error); }
        if (onHold && r && isOnHold(r.error) && mine()) onHold();
        return r;
      }).then(ok, bad);
    };
  } catch (e) {}
}

// The app's one failure screen: "Couldn't connect" with Try again (app.load_failed; the same as the admin screens' and a
// member page's). Its two words are built into i18n.js, so it shows in the chosen language even when the language file
// couldn't be loaded.
export function loadFailedCard(onRetry) {
  return h('section', { class: 'card pinned', role: 'alert' }, h('h1', { i18n: 'app.load_failed' }),
    h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: onRetry })));
}
// Runs step() (true when it worked) until it works: each time it doesn't, show(card) puts up the failure screen, and
// Try again puts the loading "…" back (show(null)) and runs it again (ticket 38: first reads, the language file).
export async function untilLoaded(step, show) {
  while (!(await step())) {
    await new Promise(again => show(loadFailedCard(again)));
    show(null);
  }
}

// replaceChildren and append skip null and false, like h() does, so a missing optional part never prints "null"
for (const name of ['replaceChildren', 'append', 'prepend']) {
  const orig = Element.prototype[name];
  Element.prototype[name] = function (...kids) { return orig.apply(this, kids.flat(Infinity).filter(k => k != null && k !== false)); };
}

// Where the focus goes once a press is answered: to el, but only while it's still on what was pressed, or on nothing (the
// button went with the answer). Never when the person has moved to another field, button or pop-up meanwhile. Every
// answer to a press about connecting goes through this (new-look 120).
export function land(el, pressed) {
  const at = document.activeElement;
  if (el && (!at || at === document.body || at === pressed)) el.focus({ preventScroll: true });
}

// A web address (http or https) to link to, or null. The one check for any address a member typed.
export const safeUrl = u => /^https?:\/\//i.test(String(u || '').trim()) ? String(u).trim() : null;

// Addresses that would run code when followed or loaded. Browsers drop spaces and control characters around and
// inside the scheme ("java\tscript:"), so those go before the test. A picture may still be a data: image.
const URL_ATTRS = new Set(['href', 'xlink:href', 'src', 'action', 'formaction', 'data']);
function unsafeUrl(tag, v) {
  const s = String(v).replace(/[\u0000- \u007f-\u009f]/g, '').toLowerCase();
  if (tag === 'img' && /^data:image\//.test(s)) return false;
  return /^(javascript|vbscript|data):/.test(s);
}

// Build elements safely: text always goes in as text, never as HTML, and a link never runs code.
export function h(tag, props, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) {
    if (v == null || v === false) continue;
    if (k.toLowerCase() === 'srcdoc' || (URL_ATTRS.has(k.toLowerCase()) && unsafeUrl(tag.toLowerCase(), v))) continue;   // srcdoc is a whole page: never
    if (k === 'class') el.className = v;
    else if (k === 'text') el.textContent = v;
    else if (k === 'i18n') el.textContent = t(v);
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'value') el.value = v;
    else if (k === 'checked') el.checked = !!v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  for (const kid of kids.flat(Infinity)) {
    if (kid == null || kid === false) continue;
    el.append(kid instanceof Node ? kid : document.createTextNode(String(kid)));
  }
  return el;
}

// A running count under any field with a length limit.
// Text boxes always show it; one-line fields show it once you're past 70% of the limit.
export function withCounter(input) {
  const max = Number(input.getAttribute && input.getAttribute('maxlength'));
  if (!max || !['INPUT', 'TEXTAREA'].includes(input.tagName) || ['email', 'url', 'number'].includes(input.type)) return null;
  const always = input.tagName === 'TEXTAREA';
  const out = h('span', { class: 'count', 'aria-live': 'polite' });
  const update = () => {
    const n = [...input.value].length;
    out.textContent = `${n} / ${max}`;
    out.hidden = !always && n < max * 0.7;
    out.classList.toggle('full', n >= max);
  };
  input.addEventListener('input', update);
  update();
  return out;
}

// A hint that sits below its field and is read out with it (aria-describedby).
// Hints always go below, so two fields side by side keep their inputs level.
// Pass the field's label text when the hint sits inside the <label>, so the hint is read
// once as the description and not again as part of the field's name.
let hintSeq = 0;
export function hintFor(control, hintKey, labelText, tag = 'span') {
  const id = 'fh' + (++hintSeq);
  if (control && control.setAttribute) {
    control.setAttribute('aria-describedby', [control.getAttribute('aria-describedby'), id].filter(Boolean).join(' '));
    if (labelText && !control.hasAttribute('aria-labelledby')) {
      if (!labelText.id) labelText.id = id + 'l';
      control.setAttribute('aria-labelledby', labelText.id);
    }
  }
  return h(tag, { class: 'hint', id, i18n: hintKey });
}

// A plan set by hand (new-look 81), in words: "Connector · No cost", and "It's free until 5 Jan 2027." when it ends. p is what
// my_plan() answers, or a person's line from admin_plans().
const PLAN_NAMES = { free: 'plan.name.free', tier1: 'plan.name.tier1', tier2: 'plan.name.tier2', tier3: 'plan.name.tier3', team: 'plan.name.team' };
export const planName = key => PLAN_NAMES[key] ? t(PLAN_NAMES[key]) : null;
export const planLine = p => [planName(p.plan), p.how === 'comp' ? t('plan.no_cost') : null].filter(Boolean).join(' · ');
// "30 June" (day first in English too, as drawn), with the year only when it isn't this one
export const planUntil = p => {
  if (!p.until || p.how !== 'comp') return null;
  const d = new Date(p.until), year = d.getFullYear() === new Date().getFullYear() ? undefined : 'numeric';
  return t('plan.free_until', { date: new Intl.DateTimeFormat(locale() === 'en' ? 'en-GB' : locale(), { day: 'numeric', month: 'long', year }).format(d) });
};

// One labelled field: label, then the control, then its counter and hint.
export function field(labelKey, input, hintKey) {
  const inner = input.tagName ? input : null;
  const control = inner && (['INPUT', 'TEXTAREA', 'SELECT'].includes(inner.tagName) ? inner : inner.querySelector('input, textarea, select'));
  const counted = inner && (['INPUT', 'TEXTAREA'].includes(inner.tagName) ? inner : inner.querySelector('input'));
  const label = h('span', { i18n: labelKey });
  return h('label', { class: 'f' }, label,
    input, counted ? withCounter(counted) : null, hintKey ? hintFor(control, hintKey, label) : null);
}

// A form that needs fixing (new-look 03a), the one way for every form: fieldError(control, words) puts what's wrong in
// red under that box, outlines the box and has a screen reader say it; fieldError(control) takes it away again. What
// was typed is never touched. control is the input, select or textarea itself, once it sits in its form: made with
// field() or not. Clear it as the form is sent, then show what came back, so the same words twice are read out twice.
const fieldErrors = new WeakMap();
export function fieldError(control, words, under) {
  let out = fieldErrors.get(control);
  if (!out && !words) return;
  if (!out) fieldErrors.set(control, out = h('span', { class: 'fielderr', id: 'fe' + (++hintSeq), role: 'alert' }));
  const label = control.closest('.f');
  let box = under || control;   // or what wraps it inside its label (the @ of a handle); `under` when there's more in there than the box
  while (!under && label && box.parentNode !== label) box = box.parentNode;
  if (box.nextSibling !== out) box.after(out);
  // the words sit inside the <label>, so the box keeps its own name and has them as its description
  const name = label && label.querySelector(':scope > span');
  if (name && !control.hasAttribute('aria-labelledby')) {
    if (!name.id) name.id = out.id + 'l';
    control.setAttribute('aria-labelledby', name.id);
  }
  const others = (control.getAttribute('aria-describedby') || '').split(' ').filter(id => id && id !== out.id);
  const ids = words ? [out.id, ...others] : others;
  if (ids.length) control.setAttribute('aria-describedby', ids.join(' ')); else control.removeAttribute('aria-describedby');
  if (words) control.setAttribute('aria-invalid', 'true'); else control.removeAttribute('aria-invalid');
  out.textContent = words || '';
}

export const CHANNELS = ['instagram', 'signal', 'whatsapp', 'telegram'];

// Usernames only: anything that looks like a phone number is refused
export function looksLikePhone(v) {
  const digits = (v || '').replace(/[^0-9]/g, '');
  return digits.length >= 7 && /^[+\d\s().-]+$/.test(v.trim());
}
export function cleanHandle(v) { return (v || '').trim().replace(/^@/, ''); }

export function channelLink(kind, name) {
  const u = encodeURIComponent(cleanHandle(name));
  if (!u) return null;
  if (kind === 'instagram') return `https://instagram.com/${u}`;
  if (kind === 'telegram') return `https://t.me/${u}`;
  return null; // Signal and WhatsApp usernames are shown, not linked
}

// Family name first for readers of Japanese, Korean and Chinese
// A former member: what's left when someone deletes their account (no name, nothing personal). Only a former member
// can have an empty first name; the app marks the ones it looked up with former_members() as { former: true }.
// A former member's handle is gone_ and 20 hex characters; no one else can have one (the database refuses it).
export const goneHandle = s => /^gone_[0-9a-f]{20}$/.test(s || '');
export const isFormer = p => !!p && (p.former === true || (p.first_name === '' && !p.last_name) || p.name === '' || goneHandle(p.handle));
// Text that mentioned a former member: the database keeps the mention as @[~](m:<id>), and its plain copy (a business
// inbox's excerpt) as @~. Says "a former member" in their place.
export const formerText = s => String(s || '').replace(/@\[~\]\(m:[0-9a-f-]{36}\)|@~(?![\w~])/g, () => '@' + t('net.former_member'));

export function fullName(p) {
  if (isFormer(p)) return t('net.former_member');
  const familyFirst = /^(ja|ko|zh)/.test(document.documentElement.lang || '');
  return (familyFirst ? [p.last_name, p.first_name] : [p.first_name, p.last_name]).filter(Boolean).join(' ');
}

// A standard contact card file that phones open in Contacts
export function vcard(p) {
  const esc = s => String(s || '').replace(/\\/g, '\\\\').replace(/\n/g, '\\n').replace(/([,;])/g, '\\$1');
  const lines = ['BEGIN:VCARD', 'VERSION:3.0',
    `N:${esc(p.last_name)};${esc(p.first_name)};;;`, `FN:${esc(fullName(p))}`];
  if (p.aka) lines.push(`NICKNAME:${esc(p.aka)}`);
  if (p.company) lines.push(`ORG:${esc(p.company)}`);
  if (p.roles) lines.push(`TITLE:${esc(p.roles)}`);
  if (p.email) lines.push(`EMAIL;TYPE=HOME:${esc(p.email)}`);
  for (const v of new Set([p.work_email, ...(p.work_emails || []).map(w => w.email)].filter(Boolean))) lines.push(`EMAIL;TYPE=WORK:${esc(v)}`);
  if (p.city) lines.push(`ADR;TYPE=HOME:;;;${esc(p.city)};;;`);
  if (safeUrl(p.linkedin)) lines.push(`URL:${esc(safeUrl(p.linkedin))}`);
  for (const k of CHANNELS) {
    const v = p.channels && p.channels[k];
    if (v) lines.push(`X-SOCIALPROFILE;TYPE=${k}:${esc(channelLink(k, v) || cleanHandle(v))}`);
  }
  lines.push(`NOTE:${esc('Familiar Strangers @' + p.handle)}`, 'END:VCARD');
  return lines.join('\r\n');
}

export function downloadVcard(p) {
  const blob = new Blob([vcard(p)], { type: 'text/vcard' });
  const a = h('a', { href: URL.createObjectURL(blob), download: `${p.handle || 'contact'}.vcf` });
  document.body.append(a); a.click(); a.remove();
}

// A card link: the card's own code finds it; the handle is only for show. `tag` says which share it came from.
export function cardUrl(handle, code, face, tag) {
  const u = new URL('card.html', location.href);
  const q = { h: handle, k: code }; if (face) q.f = face; if (tag) q.t = tag;
  u.search = new URLSearchParams(q).toString();
  u.hash = '';
  return u.toString();
}
// A card someone chose to add before they could (signed out, or signed in before saving a profile), kept in this browser
// until the app can connect them with its code and share tag. Kept while signed out (scan-to-connect): for whoever signs
// in next, for a day. Kept while signed in with no profile yet: only for that person, for a week, so a slow first-time
// setup doesn't lose who brought them in. The member's own Sign out drops either kind.
const PENDING = 'fs_pending_card', DAY = 864e5, AGE_SIGNED_OUT = DAY, AGE_OWN = 7 * DAY;
const readPending = () => { try { return JSON.parse(localStorage.getItem(PENDING) || 'null'); } catch (e) { return null; } };
const writePending = p => { try { localStorage.setItem(PENDING, JSON.stringify(p)); } catch (e) {} };
export function dropPendingCard() { try { localStorage.removeItem(PENDING); } catch (e) {} }
// For a sign-out the member didn't ask for (the library's SIGNED_OUT event): only a card kept by a signed-in person goes;
// one kept signed out is the scan flow and stays for whoever signs in next.
export function dropSignedInPendingCard() { const p = readPending(); if (p && typeof p === 'object' && p.by) dropPendingCard(); }
export function savePendingCard(handle, code, face, tag, by) {
  writePending({ h: handle, k: code, f: face || null, t: tag || null, at: Date.now(), by: by || null });
}
// The kept card if `uid` (the signed-in member) may use it now; anything else is dropped, silently. Left in place,
// so a connection blip can try again next time.
export function pendingCard(uid) {
  const p = readPending();
  if (!p || typeof p !== 'object' || !p.k || (p.at != null && typeof p.at !== 'number')) { dropPendingCard(); return null; }
  if (p.by && p.by !== uid) { dropPendingCard(); return null; }
  // No time: kept by the card page from before 12 Dec 2026, counted from when the app first sees it (this allowance can
  // go after 19 Dec 2026). A time in the future: the clock was wrong, so counted from now. Either way stamped, so the
  // limit runs from here and never resets.
  if (p.at == null || p.at > Date.now()) { p.at = Date.now(); writePending(p); }
  if (!(Date.now() - p.at < (p.by ? AGE_OWN : AGE_SIGNED_OUT))) { dropPendingCard(); return null; }
  return p;
}

// A member's last searches (new-look 111), newest first, in this browser only and only for whoever made them: { by, list }.
// Another member's are thrown away, never shown, and so is a list from before they had a name on it. Signing out clears them, and so
// does an account that's deleted. Words with an email address in them, or half of one, aren't kept, and
// nor is a phone number: they're somebody else's details. A whole @handle is, and so is a year.
const SEARCHES = 'fs_recent_searches', SEARCHES_MAX = 8;
export const isHandle = w => /^@[a-z0-9_]{2,30}$/i.test(w.normalize('NFKC'));
// One whole email address, as the database reads one (find_member, member_by_email)
export const isAddress = w => w.length <= 254 && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(w);
// Seven digits or more with no word between them, whatever else is: +64 (21) 555-0100, 090ー1234ー5678, tel:, or a name in front.
// Some dates go the same way (31/12/2026), which costs nothing.
const isPhone = q => /\p{Nd}(?:[^\p{L}\p{Nd}]*\p{Nd}){6}/u.test(q.replace(/ー/g, '-'));
export function dropSearches() { try { localStorage.removeItem(SEARCHES); } catch (e) {} }
export function lastSearches(uid) {
  let kept = null; try { kept = JSON.parse(localStorage.getItem(SEARCHES) || 'null'); } catch (e) {}
  if (kept && kept.by === uid && Array.isArray(kept.list)) return kept.list.filter(q => q && typeof q === 'string');
  if (kept) dropSearches();
  return [];
}
const writeSearches = (uid, list) => { try { localStorage.setItem(SEARCHES, JSON.stringify({ by: uid, list })); } catch (e) {} };
export function keepSearch(uid, q) {
  const plain = q.normalize('NFKC');   // full-width letters and digits are the same ones
  if ([...q].length < 2 || isPhone(plain) || plain.split(/\s+/).some(w => w.includes('@') && !isHandle(w))) return;
  writeSearches(uid, [q, ...lastSearches(uid).filter(x => x !== q)].slice(0, SEARCHES_MAX));
}
export function dropSearch(uid, q) { writeSearches(uid, lastSearches(uid).filter(x => x !== q)); }

// What stands in for a missing picture: the first letters of the first two words, or the one letter of a one-word name
export const initials = name => (name || '?').trim().split(/\s+/).slice(0, 2).map(w => [...w][0] || '').join('').toUpperCase();

// A random share tag: 10 letters and digits
export function newTag() {
  const a = 'abcdefghijklmnopqrstuvwxyz0123456789', b = crypto.getRandomValues(new Uint8Array(10));
  return Array.from(b, x => a[x % 36]).join('');
}

// One set of line icons, drawn in code (design review, 5 Dec). Star = following, bookmark = save, bell = updates.
export const ICONS = {
  pen: 'M4 20h4L19 9l-4-4L4 16zM14 6l4 4', trash: 'M5 7h14M10 7V4h4v3M7 7l1 13h8l1-13', share: 'M12 3v12M7 8l5-5 5 5M5 13v7h14v-7', x: 'M6 6l12 12M18 6L6 18', filter: 'M4 6h16M7 12h10M10 18h4',
  copy: 'M8 8h12v12H8zM16 8V4H4v12h4', download: 'M12 4v11M7 10l5 5 5-5M5 20h14', print: 'M7 9V3h10v6M7 17H4v-8h16v8h-3M7 14h10v7H7z',
  reset: 'M4 12a8 8 0 0 1 14-5.3M18 3v4h-4M20 12a8 8 0 0 1-14 5.3M6 21v-4h4', check: 'M4 12l5 5L20 6', search: 'M16 16l4 4M11 17a6 6 0 1 1 0-12a6 6 0 0 1 0 12', image: 'M3 5h18v14H3zM3 16l5-5 4 4 3-3 6 6',
  network: 'M14 5a2 2 0 1 1-4 0a2 2 0 1 1 4 0M7 19a2 2 0 1 1-4 0a2 2 0 1 1 4 0M21 19a2 2 0 1 1-4 0a2 2 0 1 1 4 0M11 7l-5 10M13 7l5 10M7 19h10',
  profile: 'M3 5h18v14H3zM9 12.5a2.2 2.2 0 1 0 0-4.4a2.2 2.2 0 0 0 0 4.4M5.5 16.5c.7-1.6 2-2.3 3.5-2.3s2.8.7 3.5 2.3M15 9h3M15 13h3',
  contacts: 'M9 11a3 3 0 1 0 0-6a3 3 0 0 0 0 6M3 20c.6-3.4 3-5 6-5s5.4 1.6 6 5M16 5.2a3 3 0 0 1 0 5.6M18 15.3c1.7.7 2.7 2.2 3 4.7',
  lists: 'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z', star: 'M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z',
  boards: 'M4 4h16v12H9l-5 4z', bell: 'M6 16v-5a6 6 0 0 1 12 0v5l2 2H4zM10 21h4', events: 'M4 6h16v14H4zM4 10h16M8 3v5M16 3v5',
  business: 'M4 21V5l8-2v18M12 9h8v12M3 21h18M7 8h2M7 12h2M7 16h2M15 13h2M15 17h2', admin: 'M12 3l8 3v6c0 4.5-3.4 8-8 9-4.6-1-8-4.5-8-9V6z',
  settings: 'M4 7h10M18 7h2M4 17h4M12 17h8M16 5v4M10 15v4', menu: 'M4 7h16M4 12h16M4 17h16', save: 'M6 3h12v18l-6-4-6 4z',
  belloff: 'M6 16v-5a6 6 0 0 1 9-5.2M18 11v5l2 2H4M10 21h4M3 3l18 18', back: 'M15 5l-7 7 7 7', more: 'M5 12h.01M12 12h.01M19 12h.01',
  help: 'M12 21a9 9 0 1 1 0-18a9 9 0 0 1 0 18M9.5 9.5a2.5 2.5 0 1 1 3.5 2.3c-.7.3-1 1-1 1.7M12 17h.01', plus: 'M12 5v14M5 12h14',
  feedback: 'M4 5h16v11H8l-4 4zM8 9h8M8 12h5', info: 'M12 21a9 9 0 1 1 0-18a9 9 0 0 1 0 18M12 11v6M12 7.5h.01', down: 'M6 9l6 6 6-6',
  filter: 'M4 6h16M7 12h10M10 18h4',
  sax: 'M17.2 4.4L19 5.7L12.6 18Q9.6 22.6 6 19.2Q4.9 14.6 1.2 13L8 10.4Q7.6 13.4 9.2 15.4ZM18 5.2L19.8 3L22.4 5.4L19.8 3M18.5 12.2a.5 .5 0 1 0-1 0a.5 .5 0 1 0 1 0M16.6 15.8a.5 .5 0 1 0-1 0a.5 .5 0 1 0 1 0',
  mail: 'M3 6h18v12H3zM3 7l9 7 9-7',
  link: 'M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1', list: 'M9 6h11M9 12h11M9 18h11M4 6h.01M4 12h.01M4 18h.01',
  place: 'M12 21s-6-5.5-6-10a6 6 0 0 1 12 0c0 4.5-6 10-6 10zM12 13a2 2 0 1 0 0-4a2 2 0 0 0 0 4',
  onapp: 'M9 7H7a5 5 0 0 0 0 10h2M15 7h2a5 5 0 0 1 0 10h-2', filter: 'M4 6h16M7 12h10M10 18h4',
  unlink: 'M9 8H7a4 4 0 0 0 0 8h2M15 8h2a4 4 0 0 1 0 8h-2',
  pin: 'M9 4h6l-1 6 3 3H7l3-3zM12 13v8', play: 'M7 4l13 8-13 8z', wire: 'M4 5h13v14H6a2 2 0 0 1-2-2zM17 9h3v8a2 2 0 0 1-2 2M8 9h5M8 13h5M8 16h3', calendar: 'M4 6h16v14H4zM4 10h16M8 3v5M16 3v5M9 15l2 2 4-4', reply: 'M9 7L4 12l5 5M4 12h11a5 5 0 0 1 5 5v1', columns: 'M4 5h16v14H4zM9 5v14M15 5v14'
};
export function icon(name, size) {
  const NS = 'http://www.w3.org/2000/svg', svg = document.createElementNS(NS, 'svg'), path = document.createElementNS(NS, 'path');
  for (const [k, v] of Object.entries({ width: size || 18, height: size || 18, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': 2, 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true', class: 'icon' })) svg.setAttribute(k, v);
  path.setAttribute('d', ICONS[name] || ICONS.more); svg.append(path); return svg;
}

// Back sits top left and names where it goes ("← Contacts").
export function backLink(href, label) {
  return h('a', { class: 'backlink', href }, icon('back', 18), h('span', { text: label }));
}
// An app dialog, never a browser pop-up: a title, what goes inside, OK and Cancel. `submit` runs on OK and returns
// true to close, or an i18n key (or { text }, the words themselves) to show in the dialog and stay open. A second OK while one is running does nothing,
// and it can't be closed half way. Cancel and Escape close it. Focus goes back to whatever had it before; after OK, or
// if that's gone, to `returnTo` when given. Resolves true if it closed through OK.
// For a dialog in steps: `buttons` go between OK and Cancel (a Back), and `opened({ ok, say, busy })` runs once it's
// showing, with the OK button (to relabel it), say(key) (show a line, or hide it with no key) and busy() (true while
// OK is running). `okLast` puts OK after the others. `cancel`: other words for Cancel; false leaves it out, for a dialog that only tells you something (Escape still closes it).
let dlgSeq = 0;
// The database doesn't have this function, or not with these arguments (PostgREST's PGRST202, a 404): a screen
// deployed before its migration asks the old way instead, or says it isn't ready yet (batch 3). The one test for it.
export const noSuchFn = e => !!e && (e.code === 'PGRST202' || e.status === 404 || e.code === '404' || /could not find the function/i.test(e.message || ''));
export function appDialog({ title, body, ok, danger, submit, cls, returnTo, buttons, opened, okLast, cancel = true, leave = false, quiet = false }) {
  const opener = document.activeElement, id = 'appdlg' + (++dlgSeq);
  return new Promise(done => {
    let okd = false, busy = false;
    // quiet: its Done plays nothing (sound.js), as after blocking someone
    const held = () => busy && !leave;   // leave: it can be closed while OK is still running; the caller says what became of it
    const msg = h('p', { class: 'hint warn', role: 'alert', hidden: true });
    const say = said => { msg.textContent = !said ? '' : said.text || t(said); msg.hidden = !said; };
    const okBtn = h('button', { type: 'submit', class: 'btn small ' + (danger ? 'danger' : 'pink'), text: ok });
    const form = h('form', { novalidate: true, onsubmit: async e => {
      e.preventDefault();
      if (busy) return;
      busy = true; okBtn.setAttribute('aria-busy', 'true'); msg.hidden = true;
      let r;
      try { r = submit ? await submit() : true; } catch (err) { console.error(err); r = 'common.error'; }
      busy = false; okBtn.removeAttribute('aria-busy');
      if (!dlg.isConnected) return;   // left while it ran
      if (r === true) { okd = true; dlg.dispatchEvent(new Event(quiet ? 'notsaved' : 'saved')); dlg.close(); } else if (r) say(r);
    } }, h('h2', { id, text: title }), body, msg,
      h('div', { class: 'btns' }, okLast ? null : okBtn, ...(buttons || []), cancel ? h('button', { type: 'button', class: 'btn small ghost', text: cancel === true ? t('common.cancel') : cancel, onclick: () => { if (!held()) dlg.close(); } }) : null, okLast ? okBtn : null));
    const dlg = h('dialog', { class: 'chooser appdialog' + (cls ? ' ' + cls : ''), 'aria-labelledby': id }, form);
    // Escape while OK is running does nothing: stop the key itself too, since a browser may close the dialog on a
    // second Escape even when the first was refused
    dlg.addEventListener('keydown', e => { if (held() && e.key === 'Escape') e.preventDefault(); });
    dlg.addEventListener('cancel', e => { if (held()) e.preventDefault(); });
    dlg.addEventListener('close', () => {
      dlg.remove();
      const to = typeof returnTo === 'function' ? returnTo() : returnTo;   // after OK, returnTo (the opener may be redrawn away)
      const back = okd && to ? to : opener && opener.isConnected && !opener.disabled ? opener : to;
      if (back && back.focus) back.focus();
      land(to);   // the opener was in a menu that has closed
      done(okd);
    });
    document.body.append(dlg);
    if (dlg.showModal) dlg.showModal(); else dlg.setAttribute('open', '');
    if (dlg.matches(PERSON_POP)) skipDoubleTap(dlg);
    ([...dlg.querySelectorAll('input:not([type=hidden]),select,textarea')].find(el => el.getClientRects().length) || okBtn).focus();
    if (opened) opened({ ok: okBtn, say, busy: held });
  });
}
// The pop-ups about a person: block, unblock, disconnect, report, and a request's
const PERSON_POP = 'dialog.persondlg';
// They open under the finger, so the second half of a double tap would press a button nobody has read. For as long as a
// double tap lasts, a press where the last one was does nothing. A press anywhere else, a key and a screen reader's
// press (detail 0) work at once. The same goes for a box redrawn by a press.
const DOUBLE_TAP = 500, SAME_PLACE = 48;   // ms, px
let tapped = null;
addEventListener('pointerdown', e => { tapped = e; }, true);
export function skipDoubleTap(dlg) {
  const at = performance.now(), first = tapped;
  if (first) dlg.addEventListener('click', e => {
    if (e.detail && e.timeStamp - at < DOUBLE_TAP && Math.hypot(e.clientX - first.clientX, e.clientY - first.clientY) < SAME_PLACE) { e.preventDefault(); e.stopPropagation(); }
  }, true);
}
// The member signed in here has gone, or another has taken their place: those pop-ups close and what was typed in them
// goes. What was on its way isn't tried again (db.js's sendSame), and whoever sent it says nothing (sameMember).
export function memberLeft() { nextMember(); document.querySelectorAll(PERSON_POP).forEach(d => d.close()); }
// Every menu and dropdown closes on a tap or click outside it, and with Escape (7c rules). The listeners go
// when the menu leaves the page. close() is called with no arguments.
export function closeOutside(el, isOpen, close) {
  const onClick = e => { if (isOpen() && !el.contains(e.target)) close(); };
  const onKey = e => { if (e.key === 'Escape' && isOpen()) { close(); const s = el.querySelector('summary,[aria-haspopup]'); if (s) s.focus(); } };
  document.addEventListener('click', onClick, true);
  document.addEventListener('keydown', onKey);
  const gone = new MutationObserver(() => { if (!el.isConnected) { document.removeEventListener('click', onClick, true); document.removeEventListener('keydown', onKey); gone.disconnect(); } });
  setTimeout(() => { if (el.isConnected) gone.observe(document.body, { childList: true, subtree: true }); }, 0);
}
// A "…" menu for the side actions. items: [{ label, icon, onclick | href, danger }]
// With a `title` it's the menu of a person's page: along the bottom of a phone under that title, a box under its button
// on a computer. Its items can carry a `hint`, a small line under the label.
export function moreMenu(items, label, title) {
  const d = h('details', { class: 'moremenu' + (title ? ' sheetmenu' : '') });
  const close = () => d.removeAttribute('open');
  if (title) return sheetMenu(d, items.filter(Boolean), label, title, close);
  d.append(h('summary', { class: 'iconbtn sq', 'aria-label': label || t('common.more'), title: label || t('common.more') }, icon('more', 20)),
    h('div', { class: 'menu-pop', role: 'menu' }, items.filter(Boolean).map(it => it.href
      ? h('a', { href: it.href, role: 'menuitem', class: it.danger ? 'danger' : '', onclick: close }, it.icon ? icon(it.icon, 16) : null, h('span', { text: it.label }))
      : h('button', { type: 'button', role: 'menuitem', class: it.danger ? 'danger' : '', onclick: e => { close(); it.onclick(e); } }, it.icon ? icon(it.icon, 16) : null, h('span', { text: it.label })))));
  closeOutside(d, () => d.open, close);
  return d;
}
function sheetMenu(d, items, label, title, close) {
  const summary = h('summary', { class: 'iconbtn sq', 'aria-label': label || t('common.more'), title: label || t('common.more') }, icon('more', 20));
  d.append(summary, h('div', { class: 'menu-pop' },
    h('div', { class: 'sheettop' }, h('h2', { text: title }), h('button', { type: 'button', class: 'iconbtn sq', 'aria-label': t('common.close'), onclick: () => { close(); summary.focus(); } }, icon('x', 18))),
    h('div', { role: 'menu', 'aria-label': title }, items.map(it => h('button', { type: 'button', role: 'menuitem', onclick: () => { close(); it.onclick(); } },
      icon(it.icon, 18), h('span', {}, h('span', { class: 'what', text: it.label }), it.hint ? h('span', { class: 'hint', text: it.hint }) : null))))));
  d.addEventListener('click', e => { if (e.target === d) close(); });   // the dark part over the page, on a phone
  closeOutside(d, () => d.open, close);
  return d;
}
// A button that opens a menu under it: closes outside and with Escape. Returns the wrapper; wrap.close() shuts it.
export function dropdown(btn, menu, onOpen) {
  const wrap = h('div', { class: 'menu-wrap' }, btn, menu);
  menu.hidden = true; btn.setAttribute('aria-haspopup', 'true'); btn.setAttribute('aria-expanded', 'false');
  const close = () => { menu.hidden = true; btn.setAttribute('aria-expanded', 'false'); };
  btn.addEventListener('click', () => { const open = menu.hidden; menu.hidden = !open; btn.setAttribute('aria-expanded', String(open)); if (open && onOpen) onOpen(); });
  closeOutside(wrap, () => !menu.hidden, close);
  wrap.close = close;
  return wrap;
}
// A star that is filled deep pink when on (following); the button around it stays outlined.
export function star(on, size) { const s = icon('star', size || 16); if (on) s.classList.add('onmark'); return s; }
// The one search field for lists: icon inside, filters as you type, × to clear.
export function searchField(placeholder, onInput, value) {
  const input = h('input', { type: 'search', value: value || '', placeholder, 'aria-label': placeholder, autocomplete: 'off' });
  const clear = h('button', { type: 'button', class: 'clear', 'aria-label': t('common.clear'), hidden: !value }, icon('x', 16));
  let timer = null;
  input.addEventListener('input', () => { clear.hidden = !input.value; clearTimeout(timer); timer = setTimeout(() => onInput(input.value.trim()), 250); });
  clear.onclick = () => { input.value = ''; clear.hidden = true; onInput(''); input.focus(); };
  const el = h('div', { class: 'searchfield' }, icon('search', 16), input, clear);
  el.input = input;
  el.set = v => { clearTimeout(timer); input.value = v; clear.hidden = !v; };   // words put in for the person: nothing is asked by it
  return el;
}
