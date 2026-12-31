// Step 7b: the lock in front of Admin, and the switch between your member profile and the office account.
// The database decides who is admin (on the list, and an authenticator code entered in the last 12 hours);
// this screen asks for the code, sets the authenticator up the first time, and asks again after 30 minutes idle.
import { sb, h, field } from './lib.js?v=20261231152829';
import { read } from './db.js?v=20261231152829';
import { t } from './i18n.js?v=20261231152829';

const IDLE = 30 * 60 * 1000;
const SEEN = 'fs_admin_seen';          // last time Admin was used in this tab
const OTHER = 'fs_other_session';      // the other account's session, kept on this device

// What the database says about me. Never fails loudly: if it can't answer, I'm simply not admin.
export async function adminStatus() {
  const { data } = await read(s => sb.rpc('admin_status').abortSignal(s));   // with a time limit: the first screen waits for it
  return data || { listed: false, unlocked: false, staff: false, backoffice: false };
}

export function adminTouched() { try { sessionStorage.setItem(SEEN, String(Date.now())); } catch (e) {} }

// Idle means no Admin use, and no code entered, in the last 30 minutes.
export async function adminIdle() {
  let seen = 0; try { seen = +sessionStorage.getItem(SEEN) || 0; } catch (e) {}
  let coded = 0;
  try {
    const { data } = await sb.auth.mfa.getAuthenticatorAssuranceLevel();
    coded = Math.max(0, ...((data && data.currentAuthenticationMethods) || []).filter(m => m.method === 'totp').map(m => m.timestamp * 1000));
  } catch (e) {}
  return Date.now() - Math.max(seen, coded) > IDLE;
}

// Admin's calls to the database, each behind the idle check (review-fixes 67). admin.js and wire_admin.js are handed
// calls wrapped by this and have no other way to the database, so an open Admin screen can't act without the code after
// 30 minutes. awake() answers true, or shows the lock and answers false: then nothing is sent, and the call never
// answers, so the screen the lock replaced says no error and carries on with nothing.
export const askFirst = (awake, call) => async (...args) => await awake() ? call(...args) : new Promise(() => {});

function codeInput() {
  return h('input', { id: 'lock-code', name: 'code', inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: 6, pattern: '[0-9]{6}', required: true });
}

// Asks for the code (or sets the authenticator up), then calls onOpen.
export async function lockView(page, onOpen) {
  const { data, error } = await sb.auth.mfa.listFactors();
  if (error) throw error;
  const factor = ((data && data.totp) || []).find(f => f.status === 'verified');
  if (!factor) return setupView(page, onOpen);
  const input = codeInput(), msg = h('p', { class: 'hint bad', hidden: true, role: 'alert' });
  const btn = h('button', { class: 'btn', type: 'submit', i18n: 'lock.open' });
  page(h('section', { class: 'card pinned' },
    h('h1', { i18n: 'lock.heading' }),
    h('p', { class: 'typed', i18n: 'lock.intro' }),
    h('form', { id: 'lock-form', onsubmit: async e => {
      e.preventDefault(); btn.disabled = true;
      const { error } = await sb.auth.mfa.challengeAndVerify({ factorId: factor.id, code: input.value.trim() });
      btn.disabled = false;
      if (error) { msg.textContent = t('lock.wrong'); msg.hidden = false; input.select(); return; }
      adminTouched(); onOpen();
    } }, field('lock.code', input), msg, h('p', { class: 'btns' }, btn))));
  input.focus();
}

// First time: show the QR and the secret to print, then confirm with a code from the app.
async function setupView(page, onOpen) {
  const { data: list } = await sb.auth.mfa.listFactors();
  for (const f of ((list && list.all) || []).filter(f => f.status !== 'verified')) await sb.auth.mfa.unenroll({ factorId: f.id });   // an unfinished set-up never blocks a new one
  const { data, error } = await sb.auth.mfa.enroll({ factorType: 'totp', friendlyName: 'Familiar Strangers admin' });
  if (error) throw error;
  const input = codeInput(), msg = h('p', { class: 'hint bad', hidden: true, role: 'alert' });
  const btn = h('button', { class: 'btn', type: 'submit', i18n: 'lock.setup_done' });
  page(h('section', { class: 'card pinned lock-setup' },
    h('h1', { i18n: 'lock.setup_heading' }),
    h('p', { class: 'typed', i18n: 'lock.setup_intro' }),
    h('img', { class: 'lock-qr', src: data.totp.qr_code, alt: t('lock.qr_alt'), width: 200, height: 200 }),
    h('p', { class: 'hint', i18n: 'lock.secret' }),
    h('p', { class: 'lock-secret', text: data.totp.secret }),
    h('p', { class: 'typed', i18n: 'lock.print_note' }),
    h('p', { class: 'btns noprint' }, h('button', { class: 'btn small ghost', type: 'button', i18n: 'lock.print', onclick: () => window.print() })),
    h('form', { id: 'lock-form', class: 'noprint', onsubmit: async e => {
      e.preventDefault(); btn.disabled = true;
      const { error } = await sb.auth.mfa.challengeAndVerify({ factorId: data.id, code: input.value.trim() });
      btn.disabled = false;
      if (error) { msg.textContent = t('lock.wrong'); msg.hidden = false; input.select(); return; }
      adminTouched(); onOpen();
    } }, field('lock.code', input), msg, h('p', { class: 'btns' }, btn))));
}

// ---------- switching accounts ----------
// Both sessions stay on this device: the one not in use waits in localStorage and is never signed out.
export function otherAccount() { try { return JSON.parse(localStorage.getItem(OTHER) || 'null'); } catch (e) { return null; } }

export async function switchAccount(kind) {   // kind: what this account is ('office' or 'member')
  const { data } = await sb.auth.getSession();
  const now = data && data.session, other = otherAccount();
  if (now) localStorage.setItem(OTHER, JSON.stringify({ kind, access_token: now.access_token, refresh_token: now.refresh_token }));
  if (other && other.kind !== kind) {
    const { error } = await sb.auth.setSession({ access_token: other.access_token, refresh_token: other.refresh_token });
    if (!error) { location.hash = '#/'; location.reload(); return; }
  }
  // No other account yet, or it has expired: put this one aside without signing it out, and show sign-in.
  Object.keys(localStorage).filter(k => /^sb-.*-auth-token$/.test(k)).forEach(k => localStorage.removeItem(k));
  location.hash = '#/'; location.reload();
}

// The menu line: "Switch to App admin" or "Switch to my profile".
export function switchItem(status, onclick) {
  // The office account can always go back to a profile. Anyone else sees the switch only on a device where the
  // office account has already signed in, so no member's menu hints that it exists.
  const office = !!status.backoffice, other = otherAccount();
  if (!office && !(other && other.kind === 'office')) return null;
  return h('button', { class: 'link', id: 'switch-account', onclick: () => (onclick || switchAccount)(office ? 'office' : 'member'),
    i18n: office ? 'lock.switch_member' : 'lock.switch_office' });
}
