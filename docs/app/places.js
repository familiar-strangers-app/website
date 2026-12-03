// Find a venue or address. Venues on Familiar Strangers come first, then map results
// from OpenStreetMap (photon.komoot.io, free, no key). Picking one fills the venue,
// address and city boxes, which stay editable.
import { sb, h } from './lib.js?v=20261203215959';
import { t } from './i18n.js?v=20261203215959';

const fmt = p => {
  const street = [p.housenumber, p.street].filter(Boolean).join(' ');
  const line = [street || (p.osm_key === 'place' ? null : null), p.district || p.locality, p.postcode].filter(Boolean).join(', ');
  return { address: line || null, city: p.city || p.town || p.village || p.county || p.state || null, country: p.country || null };
};

export function placePicker({ venue, address, city, initial, withVenues = true }) {
  let state = Object.assign({ venue_business_id: null, lat: null, lng: null }, initial || {});
  const q = h('input', { type: 'search', placeholder: t('place.find'), 'aria-label': t('place.find'), autocomplete: 'off' });
  const list = h('div', { class: 'mentions place-results', hidden: true });
  const picked = h('p', { class: 'hint small place-picked', hidden: !state.lat && !state.venue_business_id });
  const showPicked = (text) => { picked.textContent = text; picked.hidden = !text; };
  if (state.venue_business_id) showPicked(t('place.linked_venue'));
  else if (state.lat) showPicked(t('place.on_map'));
  let timer = null, seq = 0;
  const choose = r => {
    if (r.venueName != null && venue) venue.value = r.venueName;
    if (address) address.value = r.address || '';
    if (city && r.city) city.value = r.city;
    state = { venue_business_id: r.business_id || null, lat: r.lat ?? null, lng: r.lng ?? null };
    [venue, address, city].forEach(i => i && i.dispatchEvent(new Event('change', { bubbles: true })));
    showPicked(r.business_id ? t('place.linked_venue') : t('place.on_map'));
    list.hidden = true; q.value = '';
  };
  // typing over the address by hand means the map point may no longer match
  [venue, address].forEach(i => i && i.addEventListener('input', () => { state = { venue_business_id: null, lat: null, lng: null }; showPicked(''); }));
  const search = async text => {
    const my = ++seq;
    const rows = [];
    if (withVenues) {
      const { data } = await sb.from('businesses').select('id,name,handle,address,city,lat,lng').eq('is_venue', true).ilike('name', '%' + text + '%').limit(4);
      (data || []).forEach(b => rows.push({ label: b.name, sub: [b.address, b.city].filter(Boolean).join(', '), venueName: b.name, address: b.address, city: b.city, lat: b.lat, lng: b.lng, business_id: b.id, fs: true }));
    }
    try {
      const r = await fetch('https://photon.komoot.io/api/?limit=6&q=' + encodeURIComponent(text));
      const j = await r.json();
      for (const f of j.features || []) {
        const p = f.properties || {}, a = fmt(p), [lng, lat] = (f.geometry && f.geometry.coordinates) || [];
        const isPlace = p.name && !['highway', 'place', 'boundary'].includes(p.osm_key);
        rows.push({ label: p.name || a.address || a.city, sub: [a.address, a.city, a.country].filter(Boolean).join(', '),
          venueName: isPlace ? p.name : null, address: a.address || (isPlace ? null : p.name), city: a.city, lat, lng });
      }
    } catch (e) { /* map search unavailable: venues still show */ }
    if (my !== seq) return;
    list.replaceChildren(...(rows.length ? rows.map(r => h('button', { type: 'button', class: 'mention-opt', onmousedown: e => e.preventDefault(), onclick: () => choose(r) },
      h('strong', { text: r.label || '' }), r.fs ? h('span', { class: 'chip', i18n: 'place.fs_venue' }) : null, r.sub ? h('span', { class: 'hint', text: ' ' + r.sub }) : null))
      : [h('p', { class: 'hint', i18n: 'notes.no_match' })]));
    list.hidden = false;
  };
  q.addEventListener('input', () => {
    clearTimeout(timer);
    const text = q.value.trim();
    if (text.length < 3) { list.hidden = true; return; }
    timer = setTimeout(() => search(text), 300);
  });
  q.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); const first = list.querySelector('.mention-opt'); if (first) first.click(); } if (e.key === 'Escape') list.hidden = true; });
  q.addEventListener('blur', () => setTimeout(() => { list.hidden = true; }, 200));
  const el = h('div', { class: 'f place' }, h('span', { i18n: 'place.label' }), h('div', { class: 'notebox' }, q, list), picked);
  el.value = () => state;
  return el;
}
