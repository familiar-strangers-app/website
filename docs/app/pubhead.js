// What the five pages that open without the app share (card, event, business, email, claim): the header with the logo and
// the language menu, two small icons, a sentence with a link or a name inside it, and short dates and times.
import { h } from './lib.js?v=20270103003608';
import { t, LOCALES, locale } from './i18n.js?v=20270103003608';

// onLang(code): the page loads that language and draws itself again
export function pubHeader(onLang) {
  return h('header', { class: 'top pubtop' }, h('a', { href: '../', class: 'dymo small' }, t('app.title')), h('div', { class: 'tools' },
    h('select', { class: 'lang', 'aria-label': t('lang.label'), onchange: e => onLang(e.target.value) },
      LOCALES.map(l => h('option', { value: l.code, disabled: !l.ready, selected: l.code === locale() }, l.label.replace(/ \(.*\)$/, ''))))));   // "Español", so the header stays one line on a phone
}

// t(key) with a node where {name} goes, in any language: "Run by {name}" with the name in bold
export function withNode(key, name, node, vars) {
  const [a, b] = t(key, { ...vars, [name]: '\u0000' }).split('\u0000');
  return [a, node, b];
}

const PATHS = {
  when: 'M4 6h16v14H4zM4 10h16M9 3v4M15 3v4',
  place: 'M12 21s7-6.2 7-11.5a7 7 0 0 0-14 0C5 14.8 12 21 12 21M12 12a2.5 2.5 0 1 0 0-5a2.5 2.5 0 0 0 0 5',
  lock: 'M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3'
};
export function pubIcon(name, size = 16) {
  const NS = 'http://www.w3.org/2000/svg', svg = document.createElementNS(NS, 'svg'), path = document.createElementNS(NS, 'path');
  for (const [k, v] of Object.entries({ width: size, height: size, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': 2,
    'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true', class: 'icon' })) svg.setAttribute(k, v);
  path.setAttribute('d', PATHS[name]); svg.append(path); return svg;
}

// Short dates and times in the event's own time zone. English reads "Sat 26 Dec" and "8pm"; other languages as they
// write them. These throw on a time zone the browser doesn't know, so callers catch.
const fmt = (iso, tz, o) => new Intl.DateTimeFormat(locale(), { timeZone: tz || undefined, ...o });
const bits = (iso, tz, o) => Object.fromEntries(fmt(iso, tz, o).formatToParts(new Date(iso)).map(p => [p.type, p.value]));
export function shortDay(iso, tz) {
  const o = { weekday: 'short', day: 'numeric', month: 'short' };
  if (locale() !== 'en') return fmt(iso, tz, o).format(new Date(iso));
  const p = bits(iso, tz, o);
  return `${p.weekday} ${p.day} ${p.month}`;
}
// "Sat 18 Mar 2028", for a day that isn't this year
export function longDay(iso, tz) {
  const o = { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' };
  if (locale() !== 'en') return fmt(iso, tz, o).format(new Date(iso));
  const p = bits(iso, tz, o);
  return `${p.weekday} ${p.day} ${p.month} ${p.year}`;
}
export const yearOf = (iso, tz) => bits(iso, tz, { year: 'numeric', calendar: 'gregory' }).year;
const clock = (iso, tz) => { const p = bits(iso, tz, { hour: 'numeric', minute: '2-digit', hour12: true });
  return { time: p.hour + (p.minute === '00' ? '' : ':' + p.minute), half: p.dayPeriod.toLowerCase() }; };
export function shortTime(iso, tz) {
  if (locale() !== 'en') return fmt(iso, tz, { hour: 'numeric', minute: '2-digit' }).format(new Date(iso));
  const c = clock(iso, tz); return c.time + c.half;
}
// "8pm to 1am", and "6 to 10pm" when both are in the same half of one day
export function timeSpan(start, end, tz) {
  let from = shortTime(start, tz);
  if (locale() === 'en') { const a = clock(start, tz), b = clock(end, tz);
    if (a.half === b.half && new Date(end) - new Date(start) < 12 * 3600e3) from = a.time; }
  return t('evpage.from_to', { start: from, end: shortTime(end, tz) });
}
// "28 Dec", with the year when it isn't this one
// "27 January 2027", day first in English, as drawn. deletedOn: the day an account goes, 30 days from when deleting was asked for
export const fullDay = d => new Intl.DateTimeFormat(locale() === 'en' ? 'en-GB' : locale(), { day: 'numeric', month: 'long', year: 'numeric' }).format(new Date(d));
export const deletedOn = from => fullDay(new Date(from).getTime() + 30 * 864e5);
export function dayMonth(iso) {
  const year = new Date(iso).getFullYear() === new Date().getFullYear() ? {} : { year: 'numeric' }, o = { day: 'numeric', month: 'short', ...year };
  if (locale() !== 'en') return fmt(iso, null, o).format(new Date(iso));
  const p = bits(iso, null, o);
  return [p.day, p.month, p.year].filter(Boolean).join(' ');
}
// The month, day and weekday of a date block
export function dayParts(iso, tz) {
  const one = o => fmt(iso, tz, o).format(new Date(iso));
  return { month: one({ month: 'short' }), day: bits(iso, tz, { day: 'numeric' }).day, weekday: one({ weekday: 'short' }) };
}
