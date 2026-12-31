// Our cities (new-look 65c): the list of main cities, how one is shown, and the one picker for them. The main city is
// picked on the cities page (#/profile/cities), on the page for your name and on the first-time form. Then a member's other
// cities (new-look 103): the search for any city or town, and the list kept in step with the database.
//
//   await loadCities()   the main cities, A to Z, each { id, name, region, country_code }; null when they couldn't be read.
//                        Read with retries, and once: the next call has the same list.
//   cityLine(city)       "Auckland, New Zealand" from any { name, country_code }; the name alone where the country's says it.
//                        With true after it, the region goes between them: "Portland, Maine, United States"
//   countryName(code)    the browser's own name for a country, in the app's language; '' when it can't say
//   foldPlace(words)     how typed words and places are compared: no capitals, accents or punctuation
//   hasPlace(city, words) does the city's name, its country or any word in them start with these words
//   cityPicker(...)      the box with the list under it, below
//   cityFinder(...)      the box that finds any city or town, below
//   otherCities()        the other cities of whoever is signed in, below
import { sb, h, icon, fieldError } from './lib.js?v=20261231215245';
import { read, sameMember } from './db.js?v=20261231215245';
import { t, locale } from './i18n.js?v=20261231215245';

let known = null;
export async function loadCities() {
  if (known) return known;
  const r = await read(s => sb.from('cities').select('id,name,region,country_code').eq('main', true).order('name').abortSignal(s));
  if (r.state !== 'answered' || !(r.data || []).length) { if (r.error) console.error(r.error); return null; }   // no main cities at all is no answer
  return known = r.data.slice().sort((a, b) => a.name.localeCompare(b.name, 'en'));
}

export function countryName(code) {
  try { return new Intl.DisplayNames([locale(), 'en'], { type: 'region', fallback: 'none' }).of(code) || ''; } catch (e) { return ''; }
}
export const foldPlace = s => String(s || '').normalize('NFD').replace(/[\u0300-\u036f.,'’]/g, '').toLowerCase().replace(/[\s-]+/g, ' ').trim();
// Singapore and Hong Kong are their own country, in any language
export function cityLine({ name, region, country_code: code }, withRegion) {
  const country = code ? countryName(code) : '';
  const said = !country || code === 'SG' || code === 'HK' || foldPlace(country) === foldPlace(name);
  return [name, withRegion && region, !said && country].filter(Boolean).join(', ');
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
    note.replaceChildren(...none ? page ? [h('strong', { i18n: 'cities.not_ours' }), h('p', { i18n: 'cities.not_ours_add' })] : [h('strong', { i18n: 'cities.not_ours_pick' })]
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

// ---------- finding any city or town (new-look 103) ----------
// Our main cities come from our own list. Any other place comes from Photon, a map service, asked straight from the browser
// with the words typed: no name, email or sign-in, no cookies, no address of the page. The privacy page says so.
// The numbers, in one place: how long a pause in typing is, and how long an answer may take. A screen test shortens them.
const LOOK = Object.assign({ typingMs: 350, tries: 2, limitMs: 4000, pauseMs: 500 }, globalThis.__lookTiming || {});
const same = (a, b) => foldPlace(a) === foldPlace(b);
const samePlace = (a, b) => same(a.name, b.name) && same(a.region, b.region) && a.country_code === b.country_code;
// Everything Photon found for these words, or null when it couldn't be asked. `osm`: what it says about the place, as the
// database takes it. A row with something missing or out of shape is left out.
async function lookUp(words, still) {
  const r = await read(async signal => {
    const a = await fetch('https://photon.komoot.io/api/?lang=en&layer=city&q=' + encodeURIComponent(words), { signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
    return a.ok ? { data: await a.json() } : { error: { message: 'the place search answered ' + a.status }, status: a.status };
  }, LOOK, still);
  if (r.state !== 'answered' || !r.data || !Array.isArray(r.data.features)) return null;
  const short = s => typeof s === 'string' && !!s.trim() && s.length <= 120;
  return r.data.features.map(f => (f && f.properties) || {})
    .filter(p => p.osm_key === 'place' && short(p.name) && (p.state == null || short(p.state)) && /^[A-Z]{2}$/.test(p.countrycode) && /^[NWR]$/.test(p.osm_type) && Number.isSafeInteger(p.osm_id) && p.osm_id > 0)
    .map(p => ({ name: p.name, region: p.state ?? null, country_code: p.countrycode, osm: { type: p.osm_type, id: p.osm_id, kind: p.osm_value } }));
}
// Is this found place one of our main cities? The map files Hong Kong under CN and San Juan under US, and may leave off the
// last word of New York City or Washington DC (only when the regions agree). A region missing on one side says nothing.
const FILED = { HK: 'CN', PR: 'US' }, stem = s => foldPlace(s).replace(/ (city|dc)$/, '');
const isMain = (main, p) => [main.country_code, FILED[main.country_code]].includes(p.country_code) && (main.region && p.region
  ? same(main.region, p.region) && stem(main.name) === stem(p.name) : same(main.name, p.name));

// The box, open, with what fits under it: main cities at once, then other cities and towns as they're found, each place once.
//   onPick   called with the city: a main one as loadCities() has it, or one that was found, with its `osm`
//   onClose  the box's X, and Escape
// Nothing shows or is asked for one letter. An answer for words no longer in the box is dropped.
export function cityFinder({ onPick, onClose }) {
  const id = 'cities-' + (++seq), asker = sameMember();
  let mains = [], words = '', found = [], state = 'looking', turn = 0, timer = null, lines = [], active = null;   // state: 'looking', 'done' or 'down'
  const input = h('input', { type: 'text', role: 'combobox', autocomplete: 'off', spellcheck: 'false', maxlength: 120, placeholder: t('cities.other_find'),
    'aria-autocomplete': 'list', 'aria-controls': id, 'aria-expanded': 'false', 'aria-label': t('cities.other_add') });
  const rows = h('div', { id, role: 'listbox', 'aria-label': t('cities.other_list') });
  const note = h('div', { role: 'status' });
  const panel = h('div', { class: 'citypanel', hidden: true }, rows, note);
  const el = h('div', { class: 'citypick open' }, h('div', { class: 'citybox' }, icon('search', 16), input,
    h('button', { type: 'button', class: 'cityx', 'aria-label': t('cities.close_list'), onclick: () => onClose() }, icon('x', 16))), panel);

  const enough = () => [...foldPlace(words).normalize('NFC')].length > 1;
  const highlight = line => {
    if (active) active.setAttribute('aria-selected', 'false');
    active = line || null;
    if (!active) return input.removeAttribute('aria-activedescendant');
    active.setAttribute('aria-selected', 'true'); input.setAttribute('aria-activedescendant', active.id); active.scrollIntoView({ block: 'nearest' });
  };
  const fits = () => {
    const ours = mains.filter(c => hasPlace(c, words)), others = [];
    for (const p of found) {
      const main = mains.find(c => isMain(c, p));   // ours, whatever kind of place the map calls it (Tokyo is a province there)
      if (main) { if (!ours.includes(main)) ours.push(main); }
      else if (['city', 'town'].includes(p.osm.kind) && !others.some(o => samePlace(o, p))) others.push(p);
    }
    return [...ours, ...others];
  };
  const where = (c, all) => {   // a main city's region shows only beside another of its name in that country
    const line = cityLine(c, c.osm || all.some(o => o !== c && same(o.name, c.name) && o.country_code === c.country_code));
    return line.slice(c.name.length + 2);
  };
  const say = key => {   // what stands under the rows; said once, however often the rows are drawn
    if (note.dataset.key === key) return;
    note.dataset.key = key; note.hidden = !key; note.className = 'citynote under' + (key === 'down' ? '' : ' plain');
    note.replaceChildren(...key === 'looking' ? [h('span', { class: 'hint', i18n: 'cities.looking' })]
      : key ? [h('strong', { i18n: 'cities.' + key }), h('p', { i18n: `cities.${key}_text` })] : []);
  };
  const draw = () => {
    const show = enough(), all = show ? fits() : [], at = lines.indexOf(active);
    panel.hidden = !show; input.setAttribute('aria-expanded', String(show));
    lines = all.map((c, i) => {
      const more = where(c, all);
      return h('div', { role: 'option', class: 'cityopt', id: id + '-' + i, 'aria-selected': 'false', onclick: () => onPick(c) }, h('strong', { text: c.name }), more ? h('span', { class: 'hint', text: more }) : null);
    });
    active = null; rows.replaceChildren(...lines); highlight(lines[at]);
    say(!show ? '' : state !== 'done' ? state : all.length ? '' : 'nothing');
  };
  const look = async () => {
    const my = turn, still = () => my === turn && el.isConnected && asker();
    if (!still()) return;
    const got = await lookUp(words, still);
    if (!still()) return;
    found = got || []; state = got ? 'done' : 'down'; draw();
  };
  input.addEventListener('input', () => {
    const now = input.value.trim().replace(/\s+/g, ' ');
    if (now === words) return;
    words = now; turn++; found = []; state = 'looking'; clearTimeout(timer);
    highlight(null); draw(); panel.scrollTop = 0;
    if (enough()) timer = setTimeout(look, LOOK.typingMs);
  });
  input.addEventListener('keydown', e => {
    if (e.isComposing) return;   // Enter and the arrows belong to the keyboard's own word list (Japanese)
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      if (panel.hidden || !lines.length) return;
      const step = e.key === 'ArrowDown' ? 1 : -1, at = active ? lines.indexOf(active) + step : step === 1 ? 0 : -1;
      highlight(lines[(at + lines.length) % lines.length]);
    } else if (e.key === 'Enter') { e.preventDefault(); if (active) active.click(); }
    else if (e.key === 'Escape') onClose();
  });
  panel.addEventListener('mousedown', e => e.preventDefault());   // the box keeps the focus
  loadCities().catch(() => null).then(got => { mains = got || []; draw(); });
  el.input = input;
  return el;
}

// ---------- a member's other cities (new-look 103; the calls are new-look 104 part 4) ----------
// otherCities() answers the list of whoever is signed in, one for as long as they are:
//   .list          the cities as last read, less any being removed; null until they have been
//   .failed        they couldn't be read
//   .tag(city)     its words, with the region when that country has another city of the name
//   .load()        reads the list again
//   .add(city)     a city from cityFinder
//   .remove(city)  gone from .list at once, and back if it didn't save
//   .drawn         a function to call when any of that changes: the page showing it now
// add and remove answer { state }: 'ok', 'limit' or 'full' as the database has it; 'failed', with { error }, when it isn't
// saved; 'gone' when the member who asked has left, and nothing is to be said.
// Reads and changes go one at a time, in the order they were pressed, whichever page they were pressed on. So a change is
// only tried again before the next one has been sent, and the list ends as the member last asked: an add sent again after a
// remove would put the city back. Every answer is the whole list. After a change that got no answer, the list is read, and
// what's there says whether it was saved.
let mine = null;
export const otherCities = () => mine && mine.still() ? mine : mine = keep(sameMember());
function keep(still) {
  let all = null, last = Promise.resolve();
  const going = new Set(), named = new Map();   // named: a name, and the cities of that name on the shared list
  const me = { still, failed: false, drawn: () => {} };
  Object.defineProperty(me, 'list', { get: () => all && all.filter(c => !going.has(c.id)) });
  const next = job => { const p = last.then(job); last = p.catch(() => {}); return p; };
  const call = (fn, args, own) => still() ? read(s => sb.rpc(fn, args).abortSignal(s), own, still) : { state: 'failed' };
  const whole = r => r.state === 'answered' && !!r.data && Array.isArray(r.data.cities);
  const nameless = cs => [...new Set(cs.filter(c => c.region && !named.has(c.name)).map(c => c.name))];
  // Only the names on this list are asked about, and each once until the list is loaded again
  const askNames = async names => {
    const some = names.slice(0, 50);
    if (!some.length) return;
    const r = await read(s => sb.from('cities').select('id,name,country_code').in('name', some).abortSignal(s), { tries: 1, limitMs: 3000 }, still);
    if (r.state !== 'answered') return;   // the tags say what they can without it
    some.forEach(n => named.set(n, (r.data || []).filter(c => c.name === n)));
    return askNames(names.slice(50));
  };
  const take = async r => {
    await askNames(nameless(r.data.cities));
    if (still()) { all = r.data.cities; me.failed = false; me.drawn(); }
  };
  const change = (fn, args, saved) => next(async () => {
    const before = all, r = await call(fn, args);
    if (!still()) return { state: 'gone' };
    if (whole(r)) { await take(r); return { state: still() ? r.data.state : 'gone' }; }
    if (r.state === 'failed') {
      const now = await call('my_other_cities', {}, { tries: 1 });
      if (whole(now)) await take(now);
      if (!still()) return { state: 'gone' };
      if (whole(now) && saved(now.data.cities, before)) return { state: 'ok' };
    }
    return { state: 'failed', error: r.error || new Error('the other cities were not saved') };
  });
  // One that isn't known to have a twin shows its region all the same, unless it's a main city
  me.tag = c => cityLine(c, named.has(c.name) || c.main ? [...(named.get(c.name) || []), ...(all || [])].some(o => o.id !== c.id && same(o.name, c.name) && o.country_code === c.country_code) : true);
  me.load = () => {
    all = null; me.failed = false; me.drawn();
    return next(async () => {
      named.clear();
      const r = await call('my_other_cities', {});
      if (!still()) return;
      if (whole(r)) return take(r);
      console.error(r.error); me.failed = !all; me.drawn();
    });
  };
  me.add = c => c.osm
    ? change('other_city_add_searched', { p_name: c.name, p_region: c.region, p_country: c.country_code, p_osm_type: c.osm.type, p_osm_id: c.osm.id, p_kind: c.osm.kind },
      (now, before) => now.some(x => samePlace(x, c) || (before && !before.some(b => b.id === x.id))))   // the row there can have other words than were sent
    : change('other_city_add', { p_city: c.id }, now => now.some(x => x.id === c.id));
  me.remove = async c => {
    going.add(c.id); me.drawn();
    const r = await change('other_city_remove', { p_city: c.id }, now => !now.some(x => x.id === c.id));
    going.delete(c.id);
    if (r.state !== 'gone') me.drawn();
    return r;
  };
  return me;
}
