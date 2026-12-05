// Every word the app shows comes from i18n/<locale>.json.
// Add a language by adding its file and listing it in LOCALES.
export const LOCALES = [
  { code: 'en', label: 'English', ready: true },
  { code: 'ja', label: '日本語', ready: true },
  { code: 'es-419', label: 'Español (Latinoamérica)', ready: true },
  { code: 'ko', label: '한국어', ready: false }
];

let strings = {};
let fallback = {};
let current = 'en';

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

async function loadFile(code) {
  const res = await fetch(new URL(`./i18n/${code}.json?v=20261205204945`, import.meta.url));
  if (!res.ok) throw new Error('missing ' + code);
  return res.json();
}

export async function setLocale(code) {
  if (!Object.keys(fallback).length) fallback = await loadFile('en');
  strings = code === 'en' ? fallback : await loadFile(code).catch(() => fallback);
  current = code;
  document.documentElement.lang = code;
  try { localStorage.setItem('fs_locale', code); } catch (e) {}
  applyStatic(document);
}

export function locale() { return current; }

// t('events.going_count', { count: 3 })
export function t(key, vars) {
  // Plurals: a "_one" form is used when count is 1, if the language has one
  if (vars && vars.count === 1 && (strings[key + '_one'] ?? fallback[key + '_one']) != null) key = key + '_one';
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
