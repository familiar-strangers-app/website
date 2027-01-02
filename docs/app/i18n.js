// Every word the app shows comes from i18n/<locale>.json.
// Add a language by adding its file and listing it in LOCALES.
import { read } from './db.js?v=20270102170754';
export const LOCALES = [
  { code: 'en', label: 'English', ready: true },
  { code: 'ja', label: '日本語', ready: true },
  { code: 'es-419', label: 'Español (Latinoamérica)', ready: true },
  { code: 'ko', label: '한국어', ready: false }
];

let strings = {};
let fallback = {};
let current = 'en';
let missing = null;   // the language whose file couldn't be loaded, if the last try failed

// The words of the "Couldn't connect" screen, for when a language file can't be loaded (ticket 38): with no file there
// are no words, so these two are kept here, copied exactly from each file, and used only then. words_check.py fails if
// a copy ever differs from its file. (Written as JSON, so the check can read it.)
const BUILT_IN = {
  "en": { "app.load_failed": "Couldn't connect", "common.try_again": "Try again" },
  "ja": { "app.load_failed": "接続できませんでした", "common.try_again": "もう一度" },
  "es-419": { "app.load_failed": "No se pudo conectar", "common.try_again": "Intentar de nuevo" }
};

export function pickLocale(saved) {
  const ready = LOCALES.filter(l => l.ready).map(l => l.code);
  if (saved && ready.includes(saved)) return saved;
  try {
    const stored = localStorage.getItem('fs_locale');
    if (stored && ready.includes(stored)) return stored;
  } catch (e) {}
  for (const lang of navigator.languages || [navigator.language || 'en']) {
    const l = lang.toLowerCase();
    if (l.startsWith('ja')) return 'ja';
    if (l.startsWith('es')) return 'es-419';
    if (l.startsWith('ko') && ready.includes('ko')) return 'ko';
    if (l.startsWith('en')) return 'en';
  }
  return 'en';
}

// One language file, through db.js (tried again, with a time limit): the words, or null if it couldn't be loaded.
// A status that isn't 200, or a body that isn't JSON, comes back as an error with its status.
async function loadFile(code) {
  const url = new URL(`./i18n/${code}.json?v=20270102170754`, import.meta.url);
  const r = await read(async signal => {
    const res = await fetch(url, { signal });
    if (!res.ok) return { data: null, error: { message: 'language file ' + code + ': ' + res.status, status: res.status }, status: res.status };
    try { return { data: await res.json(), error: null, status: res.status }; }
    catch (e) { return { data: null, error: { message: 'language file ' + code + ' is not JSON', status: 0 }, status: 0 }; }
  });
  return r.state === 'answered' && r.data && typeof r.data === 'object' ? r.data : null;
}

// Loads a language (and English, the fallback for any missing word). True when both are loaded. False if either
// couldn't be: the words already loaded stay as they were, and t() says app.load_failed and common.try_again in the
// language asked for, so the page can show "Couldn't connect" with Try again (the app, the card and event pages).
export async function loadLocale(code) {
  const en = Object.keys(fallback).length ? fallback : await loadFile('en');
  if (en) fallback = en;
  const words = !en ? null : code === 'en' ? en : await loadFile(code);
  if (!words) { missing = code; document.documentElement.lang = code; return false; }
  strings = words; current = code; missing = null;
  document.documentElement.lang = code;
  try { localStorage.setItem('fs_locale', code); } catch (e) {}
  applyStatic(document);
  return true;
}

// The other pages (business, claim, email) as before: English if the language can't be loaded, an error if English can't.
export async function setLocale(code) {
  if (await loadLocale(code)) return;
  if (!Object.keys(fallback).length) throw new Error('missing en');
  missing = null; strings = fallback; current = code;
  document.documentElement.lang = code;
  try { localStorage.setItem('fs_locale', code); } catch (e) {}
  applyStatic(document);
}

export function locale() { return current; }
// Between two sentences side by side: Japanese has no space there
export const sentenceGap = () => current === 'ja' ? '' : ' ';

// t('events.going_count', { count: 3 })
export function t(key, vars) {
  // Plurals: a "_one" form is used when count is 1, if the language has one
  if (vars && vars.count === 1 && (strings[key + '_one'] ?? fallback[key + '_one']) != null) key = key + '_one';
  if (missing && (BUILT_IN[missing] || BUILT_IN.en)[key] != null) return (BUILT_IN[missing] || BUILT_IN.en)[key];   // a file couldn't be loaded
  let s = strings[key] ?? fallback[key] ?? key;
  if (vars) for (const [k, v] of Object.entries(vars)) s = s.split(`{${k}}`).join(String(v));
  return s;
}

// <span data-i18n="nav.card"></span>, <input data-i18n-placeholder="...">
export function applyStatic(root) {
  root.querySelectorAll('[data-i18n]').forEach(el => { el.textContent = t(el.dataset.i18n); });
  root.querySelectorAll('[data-i18n-placeholder]').forEach(el => { el.placeholder = t(el.dataset.i18nPlaceholder); });
  root.querySelectorAll('[data-i18n-aria]').forEach(el => { el.setAttribute('aria-label', t(el.dataset.i18nAria)); });
}

// Dates and numbers follow the reader's language
export function formatDate(iso, timeZone) {
  try {
    return new Intl.DateTimeFormat(current, {
      weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit',
      timeZone: timeZone || undefined
    }).format(new Date(iso));
  } catch (e) { return new Date(iso).toLocaleString(); }
}
