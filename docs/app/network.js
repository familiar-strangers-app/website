// Drawing a web of people, events and businesses, with a small force layout of our own
// (no outside library). Also city-level maps for followers and RSVPs.
import { sb, h, fullName } from './lib.js?v=20261230192614';
import { t } from './i18n.js?v=20261230192614';
import { mediaUrl } from './media.js?v=20261230192614';

const SVG = 'http://www.w3.org/2000/svg';
const s = (tag, attrs, kids) => { const el = document.createElementNS(SVG, tag); for (const [k, v] of Object.entries(attrs || {})) if (v != null) el.setAttribute(k, v); (kids || []).forEach(c => c && el.append(c)); return el; };
const initials = name => (name || '?').trim().split(/\s+/).slice(0, 2).map(w => [...w][0] || '').join('').toUpperCase();

function layout(nodes, links) {
  const n = nodes.length, idx = new Map(nodes.map((d, i) => [d.id, i]));
  nodes.forEach((d, i) => { const a = i * 2.39996, r = 30 * Math.sqrt(i + 1); d.x = d.fixed ? 0 : Math.cos(a) * r; d.y = d.fixed ? 0 : Math.sin(a) * r; d.vx = 0; d.vy = 0; });
  const L = links.map(l => [idx.get(l.source), idx.get(l.target), l.len || 90]).filter(([a, b]) => a != null && b != null);
  for (let it = 0; it < 320; it++) {
    const alpha = 1 - it / 320;
    for (let i = 0; i < n; i++) for (let j = i + 1; j < n; j++) {
      const a = nodes[i], b = nodes[j]; let dx = b.x - a.x, dy = b.y - a.y; let d2 = dx * dx + dy * dy || 0.01;
      if (d2 > 160000) continue;
      const f = 1800 / d2 * alpha, d = Math.sqrt(d2); dx /= d; dy /= d;
      a.vx -= dx * f; a.vy -= dy * f; b.vx += dx * f; b.vy += dy * f;
    }
    for (const [i, j, len] of L) {
      const a = nodes[i], b = nodes[j], dx = b.x - a.x, dy = b.y - a.y, d = Math.sqrt(dx * dx + dy * dy) || 1;
      const f = (d - len) / d * 0.06 * alpha; a.vx += dx * f; a.vy += dy * f; b.vx -= dx * f; b.vy -= dy * f;
    }
    for (const d of nodes) { if (d.fixed) { d.x = 0; d.y = 0; continue; } d.vx -= d.x * 0.004 * alpha; d.vy -= d.y * 0.004 * alpha; d.x += d.vx; d.y += d.vy; d.vx *= 0.6; d.vy *= 0.6; }
  }
}

// The force layout spaces the dots but not their names, so names could sit on top of each other.
// This treats each dot with its name underneath as one box and pushes overlapping boxes apart
// (the "me" dot stays in the middle). Names are 11px monospace: about 6.6px a letter.
export const nodeRadius = d => d.kind === 'me' || d.kind === 'business' ? 22 : d.kind === 'event' ? 9 : d.kind === 'city' ? 11 : 15;
export const shortLabel = l => l.length > 22 ? l.slice(0, 21) + '…' : l;
export function spreadLabels(nodes) {
  const box = d => { const r = nodeRadius(d); return { w: Math.max(2 * r, shortLabel(d.label || '').length * 6.6) + 8, top: -r - 2, bottom: r + 17 }; };
  const b = nodes.map(box);
  for (let it = 0; it < 200; it++) {
    let moved = false;
    for (let i = 0; i < nodes.length; i++) for (let j = i + 1; j < nodes.length; j++) {
      const A = nodes[i], B = nodes[j], ba = b[i], bb = b[j];
      const ox = (ba.w + bb.w) / 2 - Math.abs(A.x - B.x);
      const ay1 = A.y + ba.top, ay2 = A.y + ba.bottom, by1 = B.y + bb.top, by2 = B.y + bb.bottom;
      const oy = Math.min(ay2, by2) - Math.max(ay1, by1);
      if (ox <= 0 || oy <= 0) continue;
      moved = true;
      // move along the smaller overlap, split between the two (all of it on one if the other is fixed)
      const sa = A.fixed ? 0 : B.fixed ? 1 : 0.5, sb = 1 - sa;
      if (ox < oy) { const d = (A.x <= B.x ? -1 : 1) * (ox + 1); A.x += d * sa; B.x -= d * sb; }
      else { const d = ((A.y + (ba.top + ba.bottom) / 2) <= (B.y + (bb.top + bb.bottom) / 2) ? -1 : 1) * (oy + 1); A.y += d * sa; B.y -= d * sb; }
    }
    if (!moved) break;
  }
}

// nodes: {id, label, kind: 'me'|'person'|'team'|'event'|'business'|'connected'|'on_app'|'not_on_app'|'city', href, avatar_path}
// links: {source, target, kind: 'contact'|'met'|'intro'|'came'|'face'|'team'|'event', title}
export function graph(nodes, links) {
  layout(nodes, links);
  spreadLabels(nodes);
  const by = new Map(nodes.map(d => [d.id, d]));
  const xs = nodes.map(d => d.x), ys = nodes.map(d => d.y);
  const pad = 60, minX = Math.min(...xs) - pad, minY = Math.min(...ys) - pad, w = Math.max(...xs) - minX + pad, hh = Math.max(...ys) - minY + pad;
  let view = { x: minX, y: minY, w: Math.max(w, 300), h: Math.max(hh, 300) };
  const svg = s('svg', { class: 'web', viewBox: `${view.x} ${view.y} ${view.w} ${view.h}`, role: 'img', 'aria-label': t('net.web_label') });
  const defs = s('defs');
  svg.append(defs);
  const lines = s('g', { class: 'links' }), dots = s('g', { class: 'nodes' });
  for (const l of links) {
    const a = by.get(l.source), b = by.get(l.target); if (!a || !b) continue;
    const line = s('line', { x1: a.x, y1: a.y, x2: b.x, y2: b.y, class: 'ln ' + l.kind });
    if (l.title) line.append(s('title', {}, [document.createTextNode(l.title)]));
    lines.append(line);
  }
  nodes.forEach((d, i) => {
    const r = nodeRadius(d);
    const g = s('a', { href: d.href || null, class: 'nd ' + d.kind, transform: `translate(${d.x},${d.y})` });
    g.append(s('title', {}, [document.createTextNode(d.label)]));
    if (d.kind === 'event' || d.kind === 'city') g.append(s('rect', { x: -r, y: -r, width: r * 2, height: r * 2, rx: 2 }));
    else {
      g.append(s('circle', { r }));
      const url = mediaUrl(d.avatar_path);
      const ini = () => s('text', { 'text-anchor': 'middle', dy: '0.35em', class: 'ini' }, [document.createTextNode(initials(d.label))]);
      if (url) { const id = 'av' + i; defs.append(s('clipPath', { id }, [s('circle', { r: r - 2 })])); const pic = s('image', { href: url, x: -(r - 2), y: -(r - 2), width: (r - 2) * 2, height: (r - 2) * 2, 'clip-path': `url(#${id})`, preserveAspectRatio: 'xMidYMid slice' });
        pic.addEventListener('error', () => pic.replaceWith(ini())); g.append(pic); }   // a picture that won't load: the initials, as for none
      else g.append(ini());
    }
    g.append(s('text', { 'text-anchor': 'middle', y: r + 13, class: 'lbl' }, [document.createTextNode(shortLabel(d.label))]));
    dots.append(g);
  });
  svg.append(lines, dots);
  // zoom with buttons, drag to move around
  const set = () => svg.setAttribute('viewBox', `${view.x} ${view.y} ${view.w} ${view.h}`);
  const zoom = f => { const cx = view.x + view.w / 2, cy = view.y + view.h / 2; view.w *= f; view.h *= f; view.x = cx - view.w / 2; view.y = cy - view.h / 2; set(); };
  let drag = null;
  svg.addEventListener('pointerdown', e => { if (e.target.closest('a')) return; drag = { x: e.clientX, y: e.clientY, vx: view.x, vy: view.y }; svg.setPointerCapture(e.pointerId); });
  svg.addEventListener('pointermove', e => { if (!drag) return; const k = view.w / svg.clientWidth; view.x = drag.vx - (e.clientX - drag.x) * k; view.y = drag.vy - (e.clientY - drag.y) * k; set(); });
  svg.addEventListener('pointerup', () => { drag = null; });
  return h('div', { class: 'webwrap' }, svg,
    h('div', { class: 'webzoom' }, h('button', { type: 'button', class: 'btn small ghost', 'aria-label': t('net.zoom_in'), onclick: () => zoom(0.75), text: '+' }),
      h('button', { type: 'button', class: 'btn small ghost', 'aria-label': t('net.zoom_out'), onclick: () => zoom(1.33), text: '−' })));
}

// City name to a map point, remembered on this device. City level only.
export async function cityPoint(name) {
  const key = 'fs_geo:' + name.toLowerCase();
  try { const c = localStorage.getItem(key); if (c) return JSON.parse(c); } catch (e) {}
  try {
    const r = await fetch('https://photon.komoot.io/api/?limit=1&osm_tag=place&q=' + encodeURIComponent(name));
    const f = ((await r.json()).features || [])[0]; if (!f) return null;
    const pt = [f.geometry.coordinates[1], f.geometry.coordinates[0]];
    try { localStorage.setItem(key, JSON.stringify(pt)); } catch (e) {}
    return pt;
  } catch (e) { return null; }
}

// Circles sized by how many people are in each city
export async function cityHeat(el, cities, loadLeaflet, baseMap) {
  try {
    const L = await loadLeaflet(); const map = baseMap(el);
    const max = Math.max(1, ...cities.map(c => c.n)); const pts = [];
    for (const c of cities.slice(0, 60)) {
      const pt = await cityPoint(c.city); if (!pt) continue; pts.push(pt);
      L.circleMarker(pt, { radius: 6 + 22 * Math.sqrt(c.n / max), color: '#111', weight: 1, fillColor: '#e0418f', fillOpacity: 0.45 })
        .addTo(map).bindTooltip(c.city + ' · ' + c.n);
    }
    if (pts.length) map.fitBounds(pts, { padding: [30, 30], maxZoom: 6 });
  } catch (e) { el.replaceChildren(h('p', { class: 'hint', i18n: 'map.unavailable' })); }
}

// RSVPs over time: a running total of "going" and "maybe"
export function rsvpChart(rsvps, eventStart) {
  if (!rsvps.length) return h('p', { class: 'hint', i18n: 'ins.no_rsvps' });
  const W = 640, H = 200, P = 30;
  const t0 = new Date(rsvps[0].at).getTime(), t1 = Math.max(new Date(eventStart).getTime(), new Date(rsvps[rsvps.length - 1].at).getTime(), t0 + 864e5);
  const series = st => { let n = 0; return rsvps.filter(r => st.includes(r.status)).map(r => [new Date(r.at).getTime(), ++n]); };
  const going = series(['going']), maybe = series(['going', 'maybe']);
  const max = Math.max(1, ...maybe.map(p => p[1]));
  const X = v => P + (v - t0) / (t1 - t0) * (W - 2 * P), Y = v => H - P - v / max * (H - 2 * P);
  const path = pts => pts.length ? 'M' + X(t0) + ',' + Y(0) + pts.map(([x, y]) => ' L' + X(x) + ',' + Y(y - 1) + ' L' + X(x) + ',' + Y(y)).join('') + ' L' + X(t1) + ',' + Y(pts[pts.length - 1][1]) : '';
  const fmt = v => new Intl.DateTimeFormat(undefined, { day: 'numeric', month: 'short' }).format(new Date(v));
  const svg = s('svg', { viewBox: `0 0 ${W} ${H}`, class: 'rsvpchart', role: 'img', 'aria-label': t('ins.chart_label', { going: going.length, maybe: maybe.length - going.length }) }, [
    s('line', { x1: P, y1: H - P, x2: W - P, y2: H - P, class: 'axis' }),
    s('path', { d: path(maybe), class: 'maybe' }), s('path', { d: path(going), class: 'going' }),
    s('line', { x1: X(new Date(eventStart).getTime()), y1: P - 10, x2: X(new Date(eventStart).getTime()), y2: H - P, class: 'eventline' }),
    s('text', { x: P, y: H - 8, class: 'tick' }, [document.createTextNode(fmt(t0))]),
    s('text', { x: W - P, y: H - 8, 'text-anchor': 'end', class: 'tick' }, [document.createTextNode(fmt(t1))]),
    s('text', { x: P, y: P - 12, class: 'tick' }, [document.createTextNode(String(max))])]);
  return h('figure', { class: 'chartbox' }, svg,
    h('figcaption', { class: 'hint' }, h('span', { class: 'key going' }), t('ins.going', { n: going.length }), '  ', h('span', { class: 'key maybe' }), t('ins.maybe', { n: maybe.length - going.length })));
}
