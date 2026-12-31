// Our cities (new-look 65c): the list of main cities, how one is shown, and the one picker for them. The main city is
// picked on the cities page (#/profile/cities), on the page for your name and on the first-time form.
//
//   await loadCities()   the main cities, A to Z, each { id, name, country_code }; null when they couldn't be read. Read
//                        with retries, and once: the next call has the same list.
//   cityLine(city)       "Auckland, New Zealand" from any { name, country_code }; the name alone where the country's says it
//   countryName(code)    the browser's own name for a country, in the app's language; '' when it can't say
//   foldPlace(words)     how typed words and places are compared: no capitals, accents or punctuation
//   hasPlace(city, words) does the city's name, its country or any word in them start with these words
//   cityPicker(...)      the box with the list under it, below
import { sb, h, icon, fieldError } from './lib.js?v=20261231191820';
import { read } from './db.js?v=20261231191820';
import { t, locale } from './i18n.js?v=20261231191820';

let known = null;
export async function loadCities() {
  if (known) return known;
  const r = await read(s => sb.from('cities').select('id,name,country_code').eq('main', true).order('name').abortSignal(s));
  if (r.state !== 'answered' || !(r.data || []).length) { if (r.error) console.error(r.error); return null; }   // no main cities at all is no answer
  return known = r.data.slice().sort((a, b) => a.name.localeCompare(b.name, 'en'));
}

export function countryName(code) {
  try { return new Intl.DisplayNames([locale(), 'en'], { type: 'region', fallback: 'none' }).of(code) || ''; } catch (e) { return ''; }
}
export const foldPlace = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f.,'’]/g, '').toLowerCase().replace(/[\s-]+/g, ' ').trim();
// Singapore and Hong Kong are their own country, in any language
export function cityLine({ name, country_code: code }) {
  const country = code ? countryName(code) : '';
  return !country || code === 'SG' || code === 'HK' || foldPlace(country).includes(foldPlace(name)) ? name : name + ', ' + country;
}
export const hasPlace = (city, words) => (' ' + foldPlace(cityLine(city))).includes(' ' + foldPlace(words));

// "Napier" from "Napier, New Zealand": a line that ends in a country's name is never a city's name
const ENDS = {};
function countryEnds() {
  const at = locale();
  if (ENDS[at]) return ENDS[at];
  const all = new Set(), AZ = [...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'];
  try {
    for (const lang of [at, 'en']) for (const style of ['long', 'short']) {
      const names = new Intl.DisplayNames([lang], { type: 'region', fallback: 'none', style });
      for (const a of AZ) for (const b of AZ) { const name = names.of(a + b); if (name) all.add(foldPlace(name)); }
    }
  } catch (e) { /* a browser with no country names: we show none either */ }
  return ENDS[at] = all;
}
function bareName(words) {
  const [, name, end] = /^(.*\S)\s*[,，、]\s*([^,，、]+)$/.exec(words) || [];
  return name && countryEnds().has(foldPlace(end)) ? name : words;
}

// The picker: a box, and our main cities under it. Typing narrows them; words that fit none say so, over the whole list.
//   value    the city to start from, as a row has it: { city, city_id, country_code }. One with a link is in the box. One
//            that was only ever typed is shown beside an empty box, and stays unless another is picked or it's taken away.
//   onPick   for a page of its own, where a pick saves at once: called with the city, and the list stays open. onClose is
//            its X. Without onPick it's a box in a form: the list floats under it, and value() is what to save.
// Answers an element for the page (or for field()), with:
//   .input     the box
//   .set(v)    starts from another value, unless something is typed, picked or taken away here already
//   .value()   { city, city_id } to save together; both null for none. Until the list has been read, and when it can't
//              be, the city they had (its name or its line) is still that city with its link; other words go with no link and
//              without a country, and the database links them when they're a main city's name (city_link).
//   .settled() a promise: at once when the box says a city or nothing, else when the list has come or failed. For a form
//              that can wait before check() and value(); the first-time form never does
//   .check()   true, or false once it has said under the box that letters left in it aren't a pick
let seq = 0;
export function cityPicker({ value: start, onPick, onClose }) {
  const id = 'cities-' + (++seq), page = !!onPick;
  let list, picked = null, kept = null, had = null, typing = false, touched = false, quiet = false, lines = [], active = null;   // list: undefined while it's read, null when it can't be
  const input = h('input', { type: 'text', name: 'city', role: 'combobox', autocomplete: 'off', spellcheck: 'false', maxlength: 120, placeholder: t('cities.find'),
    'aria-autocomplete': 'list', 'aria-controls': id, 'aria-expanded': 'false', 'aria-label': page ? t('cities.main_label') : null });
  const x = h('button', { type: 'button', class: 'cityx', 'aria-label': t(page ? 'cities.close_list' : 'common.clear') }, icon('x', 16));
  const note = h('div', { class: 'citynote', role: 'status' });
  const rows = h('div', { id, role: 'listbox', 'aria-label': t('cities.list_label') });
  const panel = h('div', { class: 'citypanel', hidden: !page }, note, rows);
  const was = h('div', { class: 'citywas' });
  const el = h('div', { class: 'citypick' + (page ? ' open' : '') }, h('div', { class: 'citybox' }, icon('search', 16), input, x), panel, was);

  const wrong = words => fieldError(input, words, panel);   // straight under the box: the list floats, and the typed city comes after
  const drawWas = () => {
    was.hidden = !kept || !!picked;
    if (was.hidden) return was.replaceChildren();
    was.replaceChildren(h('span', { class: 'citytag' }, h('span', { text: kept }), page ? null : h('button', { type: 'button', class: 'cityx', 'aria-label': t('cities.remove', { city: kept }), onclick: e => {
      e.preventDefault(); kept = null; changed(); drawWas(); quietly(); } }, icon('x', 16))),
      list === null ? '' : h('p', { class: 'hint', i18n: 'cities.not_ours_pick' }));
  };
  // the form this is in hears of a pick as it hears of any other change; the list stays shut while the box is given the focus
  const changed = () => { touched = true; wrong(); input.dispatchEvent(new Event('change', { bubbles: true })); };
  const quietly = () => { quiet = true; input.focus(); quiet = false; };
  // a sign-up has the city and its link but no country: the list has it. Typing or another pick leaves nothing to fill in
  const country = () => {
    const c = !page && had && !had.country_code && (list || []).find(k => k.id === had.id);
    if (c && picked === had) { picked = c; input.value = cityLine(c); }
    if (c) had = c;
  };
  const linked = v => v && v.city && v.city_id ? { id: v.city_id, name: v.city, country_code: v.country_code } : null;
  const from = v => {
    picked = had = linked(v);   // had: the city they came with, which stays theirs with its link until they pick, type or clear something else
    kept = v && v.city && !v.city_id ? v.city : null;
    input.value = picked && !page ? cityLine(picked) : '';
    if (page) picked = null;
    country();
    drawWas();
  };
  const highlight = line => {
    if (active) active.setAttribute('aria-selected', 'false');
    active = line || null;
    if (!active) return input.removeAttribute('aria-activedescendant');
    active.setAttribute('aria-selected', 'true'); input.setAttribute('aria-activedescendant', active.id); active.scrollIntoView({ block: 'nearest' });
  };
  const draw = () => {
    const words = typing ? foldPlace(input.value) : '';
    const fits = (list || []).filter(c => !words || hasPlace(c, words)), none = !!list && !fits.length;
    note.hidden = !!list && !none;
    note.replaceChildren(...none ? [page ? h('strong', { i18n: 'cities.not_ours' }) : h('strong', { i18n: 'cities.not_ours_pick' })]
      : list ? [] : [h('span', { class: 'hint', i18n: 'common.loading' })]);
    lines = (none ? list : fits).map((c, i) => {
      const line = cityLine(c), more = line === c.name ? null : line.slice(c.name.length + 2);
      return h('div', { role: 'option', class: 'cityopt', id: id + '-' + i, 'aria-selected': 'false', onclick: () => pick(c) }, h('strong', { text: c.name }), more ? h('span', { class: 'hint', text: more }) : null);
    });
    highlight(null); rows.replaceChildren(...lines); panel.scrollTop = 0;
  };
  const shown = () => !panel.hidden;
  const open = () => { if (list === null) return; panel.hidden = false; input.setAttribute('aria-expanded', 'true'); draw(); };
  const shut = () => { highlight(null); if (!page) { panel.hidden = true; input.setAttribute('aria-expanded', 'false'); } };
  const pick = c => {
    if (page) return onPick(c);
    picked = c; typing = false; input.value = cityLine(c); shut(); drawWas(); changed();
  };
  // The city the box names when it was typed and not pressed: its whole name, or the whole line. The one they had needs no list
  const named = () => {
    const words = foldPlace(input.value), hits = words && list ? list.filter(c => foldPlace(c.name) === words || foldPlace(cityLine(c)) === words) : [];
    if (hits.length === 1) return hits[0];
    if (!words || !had) return null;
    const line = had.country_code ? foldPlace(cityLine(had)) : foldPlace(had.name);   // from a sign-up there's no country to compare
    return words === foldPlace(had.name) || words === line || (!had.country_code && foldPlace(bareName(input.value.trim())) === line) ? had : null;
  };

  input.addEventListener('input', () => { typing = touched = true; picked = null; wrong(); drawWas(); open(); });
  input.addEventListener('focus', () => { if (!page && !quiet && !input.value && !shown()) open(); });
  input.addEventListener('click', () => { if (page || shown()) return; if (picked) { typing = false; input.select(); } open(); });
  input.addEventListener('blur', shut);
  input.addEventListener('keydown', e => {
    if (e.isComposing) return;   // Enter and the arrows belong to the keyboard's own word list (Japanese)
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      if (!shown()) open();
      if (!shown() || !lines.length) return;
      const step = e.key === 'ArrowDown' ? 1 : -1, at = active ? lines.indexOf(active) + step : step === 1 ? 0 : -1;
      highlight(lines[(at + lines.length) % lines.length]);
    } else if (e.key === 'Enter') {
      if (active) { e.preventDefault(); active.click(); }
      else if (page) { e.preventDefault(); const c = named(); if (c) pick(c); } else shut();
    } else if (e.key === 'Escape') { if (page) onClose(); else shut(); }
  });
  // In a form it all stands inside the box's <label>: a press on the list must not press the box again, or take the focus from it
  panel.addEventListener('mousedown', e => e.preventDefault());
  el.addEventListener('click', e => { if (e.target !== input) e.preventDefault(); });
  x.addEventListener('mousedown', e => e.preventDefault());
  x.addEventListener('click', () => {
    if (page) return onClose();
    input.value = ''; picked = null; typing = false; drawWas(); changed(); quietly(); open();
  });

  el.input = input;
  el.set = v => { if (touched) had = linked(v); else from(v && v.city && !v.city_id ? { ...v, city: bareName(v.city) } : v); };
  el.value = () => {
    const text = input.value.trim(), c = text && (picked || named());
    return c ? { city: c.name, city_id: c.id } : { city: text ? bareName(text) : kept, city_id: null };
  };
  el.settled = async () => { if (list === undefined && input.value.trim() && !picked && !named()) await came; };
  el.check = () => {
    wrong();
    if (!input.value.trim() || picked || named() || !list) return true;
    wrong(t('cities.pick_one')); shut(); quietly();
    return false;
  };
  from(start);
  if (page) { input.setAttribute('aria-expanded', 'true'); draw(); }
  const came = loadCities().catch(() => null).then(got => { list = got; country(); drawWas(); if (!list) shut(); if (!list && !page) panel.hidden = true; else if (shown()) draw(); });
  return el;
}
