import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.4';
import { t } from './i18n.js?v=20261204013053';

const cfg = window.FS_CONFIG || {};
export const sb = createClient(cfg.SUPABASE_URL, cfg.SUPABASE_ANON_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'implicit' }
});

// Build elements safely: text always goes in as text, never as HTML.
export function h(tag, props, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) {
    if (v == null || v === false) continue;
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

export function field(labelKey, input, hintKey) {
  const inner = input.tagName ? input : null;
  const target = inner && ['INPUT', 'TEXTAREA'].includes(inner.tagName) ? inner : (inner && inner.querySelector('input'));
  return h('label', { class: 'f' }, h('span', { i18n: labelKey }),
    hintKey ? h('span', { class: 'hint', i18n: hintKey }) : null, input, target ? withCounter(target) : null);
}

export const CHANNELS = ['instagram', 'signal', 'whatsapp', 'telegram'];
export const TOPICS = [
  { group: 'events', keys: ['local_events', 'other_cities', 'hosting'] },
  { group: 'pitching', keys: ['sync', 'music_supervision', 'radio', 'playlisting', 'publicity'] },
  { group: 'careers', keys: ['management', 'publishing', 'ar', 'touring', 'composing'] },
  { group: 'working', keys: ['cowriting', 'habits', 'ai'] }
];
export const ABOUT = ['good_at', 'first_break', 'first_record', 'gig', 'help_with', 'curious', 'lived'];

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
export function fullName(p) {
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
  if (p.work_email) lines.push(`EMAIL;TYPE=WORK:${esc(p.work_email)}`);
  if (p.city) lines.push(`ADR;TYPE=HOME:;;;${esc(p.city)};;;`);
  if (p.linkedin) lines.push(`URL:${esc(p.linkedin)}`);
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
// A random share tag: 10 letters and digits
export function newTag() {
  const a = 'abcdefghijklmnopqrstuvwxyz0123456789', b = crypto.getRandomValues(new Uint8Array(10));
  return Array.from(b, x => a[x % 36]).join('');
}
