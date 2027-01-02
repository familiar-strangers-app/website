// An event's Look, drawn the same way everywhere: the public event page, the in-app event page,
// the show-and-share card, Save image (600px wide) and Print poster.
// With a poster: the whole poster, never cropped, beside the details, on a black band, or full width underneath.
// With no poster: our template. Pink or black for our own events (businesses with is_house);
// other hosts pick a background, a highlight and whether their logo shows. Text turns black or white to stay readable.
// Designs: canvas "Profile and card redesign", boards ImgSide, ImgBand, ImgTall, PosterPink, PosterBlack, PosterHostBW, PosterHostColour.
import { h, loadQR } from './lib.js?v=20270102182902';
import { t, locale } from './i18n.js?v=20270102182902';
import { mediaUrl } from './media.js?v=20270102182902';

export const PINK = '#f9a8d4';
const INK = '#111111', WHITE = '#ffffff', FACE = '#f3f3f3';   // FACE: behind the letters of a logo there isn't, as on the page
const HEX = /^#[0-9a-f]{6}$/i;
const NAMED = { black: INK, white: WHITE, pink: PINK };
const MONO = '"IBM Plex Mono", "Hiragino Sans", "Noto Sans JP", monospace', RUBIK = 'Rubik, "Hiragino Sans", "Noto Sans JP", sans-serif';


export const titleOf = ev => (ev.translations?.[locale()]?.title) || ev.title;
export const descOf = ev => (ev.translations?.[locale()]?.description) || ev.description;

// The default layout comes from the poster's shape:
// wide → full width underneath, square to 4:5 → beside the details, very tall (phone story) → black band
export const LAYOUTS = ['beside', 'band', 'full'];
export function layoutFor(w, hgt) { const r = w / hgt; return r >= 1.2 ? 'full' : r >= 0.7 ? 'beside' : 'band'; }

export function colourOf(v, fallback) { return NAMED[v] || (HEX.test(v || '') ? v.toLowerCase() : fallback); }
// Black or white text on any background (the same test as the PosterHostColour board)
export function inkOn(c) {
  const n = parseInt(colourOf(c, WHITE).slice(1), 16), lin = v => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); };
  const L = 0.2126 * lin(n >> 16) + 0.7152 * lin((n >> 8) & 255) + 0.0722 * lin(n & 255);
  return L > 0.18 ? INK : WHITE;
}

// look: {"layout": "beside"|"band"|"full", "bg": "pink"|"black"|"white"|"#rrggbb", "hi": "black"|"white"|"#rrggbb", "logo": true|false}
// house: our own events. Pink (white highlight) or black (pink highlight), our logo top right.
// Everyone else: white with a black highlight unless they choose otherwise, their logo top left.
export function lookOf(ev, house) {
  const l = ev && ev.look && typeof ev.look === 'object' ? ev.look : {};
  const layout = LAYOUTS.includes(l.layout) ? l.layout : null;
  if (house) {
    const black = l.bg === 'black';
    return { house: true, layout, bg: black ? INK : PINK, ink: black ? WHITE : INK, hi: black ? PINK : WHITE, hiInk: INK, logo: true };
  }
  const bg = colourOf(l.bg, WHITE), hi = colourOf(l.hi, INK);
  return { house: false, layout, bg, ink: inkOn(bg), hi, hiInk: inkOn(hi), logo: l.logo !== false };
}

// "Thu 17 Dec · 8pm", in the reader's language and the event's time zone
export function shortWhen(iso, tz, long) {
  const d = new Date(iso), o = { timeZone: tz || undefined };
  try {
    const day = new Intl.DateTimeFormat(locale(), { ...o, weekday: long ? 'long' : 'short', day: 'numeric', month: long ? 'long' : 'short' }).format(d).replace(/,/g, '');
    const mins = Number(new Intl.DateTimeFormat('en', { ...o, minute: 'numeric' }).format(d));
    const time = new Intl.DateTimeFormat(locale(), { ...o, hour: 'numeric', ...(mins ? { minute: '2-digit' } : {}) }).format(d).replace(/\s?([AP])\.?M\.?$/i, (m, a) => a.toLowerCase() + 'm');
    return day + ' · ' + time;
  } catch (e) { return d.toLocaleString(); }
}
const area = ev => [ev.venue, ev.city].filter(Boolean);

const loadImg = src => new Promise(res => {
  if (!src) return res(null);
  const i = new Image(); i.crossOrigin = 'anonymous';
  i.onload = () => res(i); i.onerror = () => res(null); i.src = src;
});
const logoFile = name => new URL('../assets/' + name, import.meta.url).href;
async function fontsReady() {
  try {
    await Promise.race([Promise.all(['900 72px Rubik', '700 17px Rubik', `700 15px "IBM Plex Mono"`, `400 15px "IBM Plex Mono"`].map(f => document.fonts.load(f))),
      new Promise(r => setTimeout(r, 2500))]);
  } catch (e) {}
}
// The QR library loads only when a QR is drawn (lib.js loadQR), so the page itself never waits for it; a poster does,
// through the loader's retries, so one made while it's still on its way has its QR
async function qrImage(url, px) {
  if (!url) return null;
  try { const QR = await loadQR(); const c = document.createElement('canvas'); await QR.toCanvas(c, url, { width: Math.round(px), margin: 0, color: { dark: INK, light: WHITE } }); return c; }
  catch (e) { return null; }
}

// ---- drawing helpers, all in design units (the canvas is scaled underneath) ----
function spacing(x, px) { try { x.letterSpacing = px + 'px'; } catch (e) {} }
// Wrap to a width. Words where there are spaces, single characters where there aren't (Japanese).
function wrap(x, text, max) {
  const out = []; let line = '';
  const push = w => { const tryL = line + w; if (x.measureText(tryL.trim()).width > max && line.trim()) { out.push(line.trim()); line = w.trimStart(); } else line = tryL; };
  for (const tok of String(text || '').split(/(\s+)/)) {
    if (!tok) continue;
    if (x.measureText(tok).width > max) [...tok].forEach(push); else push(tok);
  }
  if (line.trim()) out.push(line.trim());
  return out;
}
// Biggest size, from `big` down to `small`, that fits in `lines` lines; cut with … if even the smallest doesn't
function fitText(x, text, weight, family, big, small, max, lines) {
  for (let s = big; s >= small; s -= 2) { x.font = `${weight} ${s}px ${family}`; const l = wrap(x, text, max); if (l.length <= lines) return { size: s, lines: l }; }
  x.font = `${weight} ${small}px ${family}`; const l = wrap(x, text, max).slice(0, lines);
  while (l.length && x.measureText(l[l.length - 1] + '…').width > max) l[l.length - 1] = [...l[l.length - 1]].slice(0, -1).join('');
  if (l.length) l[l.length - 1] += '…';
  return { size: small, lines: l };
}
function box(x, X, Y, w, hgt, fill, line) { x.fillStyle = fill; x.fillRect(X, Y, w, hgt); if (line) { x.lineWidth = line; x.strokeStyle = INK; x.strokeRect(X + line / 2, Y + line / 2, w - line, hgt - line); } }
function contain(x, img, X, Y, w, hgt) { const s = Math.min(w / img.width, hgt / img.height), pw = img.width * s, ph = img.height * s; x.drawImage(img, X + (w - pw) / 2, Y + (hgt - ph) / 2, pw, ph); }
// A label maker strip ("dymo"), optionally tipped a little
function dymo(x, text, X, Y, { size, fill, ink, line, padX, padY, track, angle = 0, maxW }) {
  let s = size; x.font = `700 ${s}px ${RUBIK}`; spacing(x, s * track);
  while (maxW && x.measureText(text).width + padX * 2 + line * 2 > maxW && s > 9) { s -= 1; x.font = `700 ${s}px ${RUBIK}`; spacing(x, s * track); }
  const w = x.measureText(text).width + padX * 2 + line * 2, hgt = s * 1.2 + padY * 2 + line * 2;
  x.save(); x.translate(X + w / 2, Y + hgt / 2); x.rotate(angle * Math.PI / 180);
  box(x, -w / 2, -hgt / 2, w, hgt, fill, line);
  x.fillStyle = ink; x.textBaseline = 'middle'; x.fillText(text, -w / 2 + line + padX, 1);
  x.restore(); spacing(x, 0); x.textBaseline = 'top';
  return { w, h: hgt };
}

// The template poster, 540 × 675 design units (4:5), drawn `width` CSS px wide at `scale`. info.noScan: no scan code on it.
async function drawTemplate(info, { width = 540, scale = 2, images = true } = {}) {
  const { ev, host, url } = info, L = lookOf(ev, info.house);
  await fontsReady();
  const W = 540, H = 675, k = width / W;
  const c = document.createElement('canvas'); c.width = Math.round(width * scale); c.height = Math.round(width * 1.25 * scale);
  const x = c.getContext('2d'); x.scale(k * scale, k * scale); x.textBaseline = 'top';
  box(x, 0, 0, W, H, L.bg, 3);
  const P = 36, T = 34, hostName = (host && host.name) || '';
  let top;
  if (L.house) {
    // our logo top right, "<host> presents" top left
    const logo = images ? await loadImg(logoFile(L.bg === INK ? 'fs-logo-on-dark.svg' : 'fs-logo.svg')) : null;
    if (logo) { const lw = 110, lh = lw * logo.height / logo.width; x.drawImage(logo, W - P - lw, T, lw, lh); top = Math.max(lh, 40); }
    else top = 40;
    if (hostName) { x.fillStyle = L.ink; const f = fitText(x, t('poster.presents', { name: hostName }), 700, MONO, 15, 11, W - P * 2 - 126, 2); f.lines.forEach((l, i) => x.fillText(l, P, T + i * f.size * 1.35)); }
    top = T + top + 26;
  } else {
    // their logo top left (or none), "<host> presents" top right
    if (L.logo && host) {
      const img = images && host.logo_path ? await loadImg(mediaUrl(host.logo_path)) : null;
      box(x, P, T, 78, 78, img ? WHITE : FACE, 3);
      if (img) contain(x, img, P + 8, T + 8, 62, 62);
      else { x.fillStyle = INK; x.font = `900 22px ${RUBIK}`; x.textAlign = 'center'; x.textBaseline = 'middle';
        x.fillText(hostName.split(/\s+/).slice(0, 2).map(w => [...w][0] || '').join('').toUpperCase(), P + 39, T + 40); x.textAlign = 'left'; x.textBaseline = 'top'; }
    }
    if (hostName) { x.fillStyle = L.ink; x.textAlign = 'right'; const f = fitText(x, t('poster.presents', { name: hostName }), 700, MONO, 14, 11, W - P * 2 - (L.logo ? 100 : 0), 3);
      f.lines.forEach((l, i) => x.fillText(l, W - P, T + i * f.size * 1.4)); x.textAlign = 'left'; }
    top = T + 78 + 22;
  }
  // the bottom row first, so the title knows how much room it has
  const qrSide = 104, boxW = qrSide + 22, boxH = qrSide + 22 + 17, boxX = W - P - boxW, boxY = H - T - boxH;
  const qr = info.noScan ? null : await qrImage(url, qrSide * k * scale);
  if (qr) {
    box(x, boxX, boxY, boxW, boxH, WHITE, 3);
    x.drawImage(qr, boxX + 11, boxY + 11, qrSide, qrSide);
    x.fillStyle = INK; x.font = `700 11px ${RUBIK}`; spacing(x, 1.3); x.textAlign = 'center';
    x.fillText(t('poster.scan_rsvp').toUpperCase(), boxX + boxW / 2, boxY + 11 + qrSide + 4); x.textAlign = 'left'; spacing(x, 0);
  }
  let bottomTop = boxY, leftBottom = H - T;
  if (!L.house) {   // the small Familiar Strangers tag on hosts' posters
    x.font = `700 10px ${RUBIK}`; spacing(x, 1.4); const tw = x.measureText('FAMILIAR STRANGERS').width + 20, th = 24;
    box(x, P, leftBottom - th, tw, th, WHITE, 2); x.fillStyle = INK; x.fillText('FAMILIAR STRANGERS', P + 10, leftBottom - th + 7); spacing(x, 0);
    leftBottom -= th + 12;
  }
  if (ev.poster_line) {
    x.fillStyle = L.ink; x.font = `700 14px ${MONO}`;
    const maxW = qr ? boxX - P - 20 : W - P * 2, lines = wrap(x, ev.poster_line, Math.min(maxW, 260)).slice(0, 5);
    const y0 = leftBottom - lines.length * 19.6; lines.forEach((l, i) => x.fillText(l, P, y0 + i * 19.6));
    bottomTop = Math.min(bottomTop, y0);
  }
  // the date and place strips need about 100 units under the title
  const tags = [shortWhen(ev.starts_at, ev.timezone).toUpperCase(), area(ev).join(' · ').toUpperCase()].filter(Boolean);
  const tagsH = tags.length * 40 + (tags.length - 1) * 10 + 28;
  const titleRoom = bottomTop - 20 - tagsH - top;
  const big = L.house ? 72 : 68, f = fitText(x, titleOf(ev), 900, RUBIK, big, 30, W - P * 2, Math.max(1, Math.floor(titleRoom / (big * 0.92))) || 1);
  x.fillStyle = L.ink; spacing(x, -f.size * 0.02);
  f.lines.forEach((l, i) => x.fillText(l, P, top + i * f.size * 0.92)); spacing(x, 0);
  let y = top + f.lines.length * f.size * 0.92 + 28;
  tags.forEach((tag, i) => {
    const d = dymo(x, tag, P + (i ? 22 : 0), y, { size: 17, fill: L.hi, ink: L.hiInk, line: 3, padX: 14, padY: 7, track: 0.14, angle: i ? 1.5 : -2, maxW: W - P * 2 - 22 });
    y += d.h + 10;
  });
  return c;
}

// The details beside or under a poster: invited, title, date, place, host, then the RSVP QR
async function drawDetails(x, info, X, Y, w, s) {
  const { ev, host, url } = info;
  x.fillStyle = INK; x.textBaseline = 'top';
  let y = Y;
  x.font = `400 ${s.small}px ${MONO}`; x.fillText(t('events.invited'), X, y); y += s.small * 1.5 + 2;
  const f = fitText(x, titleOf(ev), 900, RUBIK, s.title, Math.round(s.title * 0.65), w, 3);
  f.lines.forEach(l => { x.fillText(l, X, y); y += f.size * 1.05; });
  y += 6; x.font = `700 ${s.date}px ${MONO}`;
  for (const l of wrap(x, shortWhen(ev.starts_at, ev.timezone, s.long), w)) { x.fillText(l, X, y); y += s.date * 1.5; }
  x.font = `400 ${s.small}px ${MONO}`;
  const place = area(ev).join(', ');
  if (place) for (const l of wrap(x, place, w).slice(0, 2)) { x.fillText(l, X, y); y += s.small * 1.5; }
  if (host && host.name) for (const l of wrap(x, t('events.hosted_by', { name: host.name }), w).slice(0, 2)) { x.fillText(l, X, y); y += s.small * 1.5; }
  return y;
}
async function drawQrRow(x, info, X, Y, side, k, scale) {
  const qr = await qrImage(info.url, side * k * scale);
  let tx = X;
  if (qr) { box(x, X, Y, side + 10, side + 10, WHITE, 2); x.drawImage(qr, X + 5, Y + 5, side, side); tx = X + side + 26; }
  x.fillStyle = INK; x.font = `700 ${Math.round(side / 7)}px ${MONO}`; x.fillText(t('events.scan_rsvp'), tx, Y + side / 2 - 22);
  x.font = `700 10px ${RUBIK}`; spacing(x, 1.4); const tw = x.measureText('FAMILIAR STRANGERS').width + 20;
  box(x, tx, Y + side / 2 + 4, tw, 24, WHITE, 2); x.fillStyle = INK; x.fillText('FAMILIAR STRANGERS', tx + 10, Y + side / 2 + 11); spacing(x, 0);
  return side + 10;
}

// A poster with details: 600 design units wide, height to fit
async function drawLayout(info, poster, layout, { width = 600, scale = 2 } = {}) {
  await fontsReady();
  const W = 600, k = width / W;
  // measure first on a scratch canvas, then draw for real
  const plan = async x => {
    if (layout === 'beside') {
      const col = 256, X = col + 22, end = await drawDetails(x, info, X, 18, W - X - 22, { small: 13, title: 28, date: 15 });
      return { H: Math.max(320, end + 14 + 106 + 18), col };
    }
    const top = layout === 'band' ? 420 : Math.round((W - 4) * poster.height / poster.width) + 2;
    const end = await drawDetails(x, info, 32, top + 22, W - 64, { small: 14, title: 34, date: 16, long: true });
    return { H: end + 16 + 2 + 16 + 120 + 22, top };
  };
  const scratch = document.createElement('canvas').getContext('2d');
  const p = await plan(scratch);
  const c = document.createElement('canvas'); c.width = Math.round(width * scale); c.height = Math.round(p.H * k * scale);
  const x = c.getContext('2d'); x.scale(k * scale, k * scale);
  box(x, 0, 0, W, p.H, WHITE, 0);
  if (layout === 'beside') {
    box(x, 0, 0, p.col, p.H, INK, 0); contain(x, poster, 0, 0, p.col, p.H);
    x.fillStyle = INK; x.fillRect(p.col - 2, 0, 2, p.H);
    await drawDetails(x, info, p.col + 22, 18, W - p.col - 44, { small: 13, title: 28, date: 15 });
    await drawQrRow(x, info, p.col + 22, p.H - 18 - 106, 96, k, scale);
  } else {
    if (layout === 'band') { box(x, 0, 0, W, 420, INK, 0); contain(x, poster, 20, 20, W - 40, 380); }
    else x.drawImage(poster, 2, 2, W - 4, p.top - 2);
    x.fillStyle = INK; x.fillRect(0, p.top, W, 2);
    const end = await drawDetails(x, info, 32, p.top + 22, W - 64, { small: 14, title: 34, date: 16, long: true });
    x.setLineDash([8, 6]); x.lineWidth = 2; x.strokeStyle = INK; x.beginPath(); x.moveTo(32, end + 17); x.lineTo(W - 32, end + 17); x.stroke(); x.setLineDash([]);
    await drawQrRow(x, info, 32, end + 34, 110, k, scale);
  }
  x.lineWidth = 2; x.strokeStyle = INK; x.strokeRect(1, 1, W - 2, p.H - 2);
  return c;
}

// The event as one picture: the template when there's no poster, otherwise the poster in its layout.
// info: { ev, host: { name, logo_path }, house, url }
export async function drawEvent(info, opts = {}) {
  const images = opts.images !== false;
  const poster = images && info.ev.poster_path ? await loadImg(mediaUrl(info.ev.poster_path)) : null;
  if (!poster) return drawTemplate(info, { width: opts.width || 600, scale: opts.scale || 2, images });
  const L = lookOf(info.ev, info.house);
  return drawLayout(info, poster, L.layout || layoutFor(poster.width, poster.height), opts);
}
const toBlob = c => new Promise((res, rej) => { try { c.toBlob(b => b ? res(b) : rej(new Error('image')), 'image/png'); } catch (e) { rej(e); } });
// Save image and Print poster. If a picture from storage can't be drawn, make it without pictures rather than fail.
export async function eventImageBlob(info, opts = {}) {
  try { return await toBlob(await drawEvent(info, opts)); }
  catch (e) { return toBlob(await drawEvent(info, { ...opts, images: false })); }
}

// For screens: the template, or the poster in its layout, as page elements.
// Returns { el, layout }: layout is 'template', 'beside', 'band' or 'full' ('beside' means put el next to the details).
// With a poster and no layout chosen, the shape decides once the picture loads; onLayout(layout) says which.
export function posterBlock(info, { onLayout, cssWidth = 540 } = {}) {
  const { ev } = info, L = lookOf(ev, info.house), src = mediaUrl(ev.poster_path);
  if (!src) {
    const el = h('div', { class: 'evlook template', style: `background:${L.bg}`, role: 'img', 'aria-label': titleOf(ev) });
    const ratio = Math.min(3, Math.max(1, window.devicePixelRatio || 1));
    drawTemplate(info, { width: cssWidth, scale: ratio }).then(c => { c.className = 'evtemplate'; el.replaceChildren(c); })
      .catch(() => drawTemplate(info, { width: cssWidth, scale: ratio, images: false }).then(c => { c.className = 'evtemplate'; el.replaceChildren(c); }).catch(() => {}));
    return { el, layout: 'template' };
  }
  const img = h('img', { src, alt: t('events.poster') });
  const el = h('a', { class: 'evlook withposter', href: src, target: '_blank', rel: 'noopener' }, img);
  const set = lay => { el.dataset.layout = lay; if (onLayout) onLayout(lay); };
  if (L.layout) set(L.layout);
  else { set('band'); img.addEventListener('load', () => set(layoutFor(img.naturalWidth, img.naturalHeight)), { once: true }); }
  return { el, layout: L.layout || 'band' };
}
