// Pictures: profile photos, logos, event covers, posters and sponsor logos.
// Everything is resized on the phone before upload, which also drops hidden
// location data. Any shape of picture works: croppers let you zoom out to fit
// the whole thing, and logos and posters keep their own shape.
import { sb, h, hintFor, safeUrl, initials } from './lib.js?v=20270102212123';
import { t } from './i18n.js?v=20270102212123';
import { read, sendSame } from './db.js?v=20270102212123';

const cfg = window.FS_CONFIG || {};
export const mediaUrl = p => p && /^[a-z]\/[0-9a-f-]{36}\/[A-Za-z0-9_.-]+$/.test(p) ? cfg.SUPABASE_URL + '/storage/v1/object/public/media/' + p : null;

// Round photo with initials when there's no photo, or it won't load (removed since this page got its address)
export function avatar(p, size) {
  const name = (p && (p.first_name ? (p.first_name + ' ' + (p.last_name || '')) : (p.title || p.name))) || '';
  const letters = name.trim() ? initials(name) : '';
  const url = mediaUrl(p && p.avatar_path);
  const el = h('span', { class: 'avatar ' + (size || 'sm'), 'aria-hidden': 'true' },
    url ? h('img', { src: url, alt: '', loading: 'lazy', onerror: () => el.replaceChildren(letters) }) : letters);
  return el;
}
// A business's logo, kept in its own shape inside a box; the first letters of its first two words when it has none
export function logoBox(path, name, size) {
  const url = mediaUrl(path);
  return h('span', { class: 'logo ' + (size || 'sm'), 'aria-hidden': 'true' },
    url ? h('img', { src: url, alt: '', loading: 'lazy' }) : initials(name));
}

async function loadImage(file) {
  if (file.size > 25 * 1024 * 1024) throw new Error('too big');
  const img = new Image();
  img.src = URL.createObjectURL(file);
  await img.decode();
  return img;
}
async function toBlob(canvas, keepAlpha) {
  const webp = await new Promise(r => canvas.toBlob(r, 'image/webp', 0.86));
  if (webp && webp.type === 'image/webp') return webp;
  return new Promise(r => canvas.toBlob(r, keepAlpha ? 'image/png' : 'image/jpeg', 0.86));
}

// Keep the shape, just make it smaller
export async function fitImage(file, max, keepAlpha) {
  const img = await loadImage(file);
  const w0 = img.naturalWidth, h0 = img.naturalHeight;
  const s = Math.min(1, max / Math.max(w0, h0));
  const c = document.createElement('canvas');
  c.width = Math.round(w0 * s); c.height = Math.round(h0 * s);
  const x = c.getContext('2d');
  if (!keepAlpha) { x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); }
  x.drawImage(img, 0, 0, c.width, c.height);
  return toBlob(c, keepAlpha);
}

// Drag to move, slide to zoom. Zooming all the way out fits the whole picture.
export function cropper(file, { aspect = 1, round = false, outW = 800 } = {}) {
  return new Promise(async (resolve, reject) => {
    let img; try { img = await loadImage(file); } catch (e) { return reject(e); }
    const W = Math.min(340, window.innerWidth - 84), H = Math.round(W / aspect);
    const iw = img.naturalWidth, ih = img.naturalHeight;
    const coverS = Math.max(W / iw, H / ih), fitS = Math.min(W / iw, H / ih);
    let s = coverS, x = (W - iw * s) / 2, y = (H - ih * s) / 2;
    const pic = h('img', { src: img.src, alt: '', draggable: 'false', class: 'crop-img' });
    const frame = h('div', { class: 'crop-frame' + (round ? ' round' : ''), style: `width:${W}px;height:${H}px` }, pic);
    const clamp = () => {
      const w = iw * s, hh = ih * s;
      x = w >= W ? Math.min(0, Math.max(W - w, x)) : Math.max(0, Math.min(W - w, x));
      y = hh >= H ? Math.min(0, Math.max(H - hh, y)) : Math.max(0, Math.min(H - hh, y));
      pic.style.width = w + 'px'; pic.style.height = hh + 'px'; pic.style.transform = `translate(${x}px,${y}px)`;
    };
    const zoom = h('input', { type: 'range', min: '0', max: '1000', value: String(Math.round(1000 * (coverS - fitS) / (coverS * 3 - fitS))), 'aria-label': t('media.zoom') });
    zoom.addEventListener('input', () => {
      const ns = fitS + (coverS * 3 - fitS) * Number(zoom.value) / 1000;
      const cx = (W / 2 - x) / s, cy = (H / 2 - y) / s;
      s = ns; x = W / 2 - cx * s; y = H / 2 - cy * s; clamp();
    });
    let drag = null;
    frame.addEventListener('pointerdown', e => { drag = { px: e.clientX, py: e.clientY, x, y }; frame.setPointerCapture(e.pointerId); });
    frame.addEventListener('pointermove', e => { if (!drag) return; x = drag.x + e.clientX - drag.px; y = drag.y + e.clientY - drag.py; clamp(); });
    frame.addEventListener('pointerup', () => { drag = null; });
    frame.addEventListener('pointercancel', () => { drag = null; });
    const close = v => { dlg.remove(); document.body.classList.remove('modal-open'); resolve(v); };
    const use = async () => {
      const outH = Math.round(outW / aspect), k = outW / W;
      const c = document.createElement('canvas'); c.width = outW; c.height = outH;
      const g = c.getContext('2d');
      g.fillStyle = '#fff'; g.fillRect(0, 0, outW, outH);
      g.drawImage(img, x * k, y * k, iw * s * k, ih * s * k);
      close(await toBlob(c, false));
    };
    const dlg = h('div', { class: 'modal', role: 'dialog', 'aria-modal': 'true' },
      h('div', { class: 'modal-box' },
        h('p', { class: 'hint', i18n: 'media.crop_help' }), frame,
        h('div', { class: 'zoomrow' }, h('span', { 'aria-hidden': 'true', text: '−' }), zoom, h('span', { 'aria-hidden': 'true', text: '+' })),
        h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn', i18n: 'media.use', onclick: use }),
          h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => close(null) }))));
    document.body.append(dlg); document.body.classList.add('modal-open');
    clamp();
  });
}

export async function uploadMedia(prefix, id, blob) {
  const ext = { 'image/webp': 'webp', 'image/png': 'png', 'image/jpeg': 'jpg' }[blob.type] || 'jpg';
  const path = `${prefix}/${id}/${crypto.randomUUID()}.${ext}`;
  const { error } = await sb.storage.from('media').upload(path, blob, { contentType: blob.type, cacheControl: '31536000', upsert: false });
  if (error) throw error;
  return path;
}

// Is there no file at this address any more? The public address is asked with something new on the end, so no kept copy
// answers. Only Storage's own "not found" is a yes, and only the file itself is a no (false): no connection, or a server
// in trouble, says nothing either way (null, or it throws).
async function fileGone(path, signal) {
  const r = await fetch(mediaUrl(path) + '?check=' + crypto.randomUUID(), { cache: 'no-store', signal });
  if (r.ok) { if (r.body) r.body.cancel().catch(() => {}); return false; }
  if (r.status === 404) return true;
  const said = await r.json().catch(() => null);
  return said && String(said.statusCode) === '404' ? true : null;
}
// Takes files out of storage; true only when every one of them is gone. Storage answers with the files it took, and with
// an empty list and no error when it took none: not allowed to, or already gone (a try whose answer was lost). So a file
// missing from the answer is looked up before it counts. Three tries with db.js's time limits; sending it twice is harmless.
export async function removePictures(paths) {
  let left = paths.slice();
  const r = await sendSame(async signal => {
    const { data, error } = await sb.storage.from('media').remove(left);
    if (error) return { error };
    const took = new Set((data || []).map(f => f.name)), still = [];
    for (const p of left) if (!took.has(p) && !(await fileGone(p, signal))) still.push(p);
    left = still;
    return left.length ? { error: { message: 'storage left ' + left.length + ' file(s)', status: 0 } } : { data: true };
  });
  if (r.state !== 'answered') console.error(r.error);
  return r.state === 'answered';
}
// Which of these files are still there, after a removal that failed or never answered: { path, seen }. One short look at
// each; only Storage's own "not found" takes one off the list, so a file that can't be asked about stays on it, not `seen`.
export async function picturesStanding(paths) {
  const looks = await Promise.all(paths.map(p => read(async signal => ({ data: await fileGone(p, signal) }), { tries: 1, limitMs: 3000 })));
  return paths.map((path, i) => ({ path, seen: looks[i].state === 'answered' && looks[i].data === false, gone: looks[i].state === 'answered' && looks[i].data === true }))
    .filter(f => !f.gone).map(({ path, seen }) => ({ path, seen }));
}

// A picture field. Nothing uploads until the form is saved: call el.commit(prefix, id). add: what the button says while
// there's no picture, and then Remove is a button beside it.
export function imageField({ label, path, mode = 'crop', aspect = 1, round = false, max = 1600, keepAlpha = false, hint, shape, choose: chooseKey = 'media.choose', add, tooBig = 'media.cant_read', cantRead = 'media.cant_read' }) {
  let blob = null, removed = false;
  const preview = h('div', { class: 'imgprev ' + (shape || (round ? 'round' : mode === 'fit' ? 'fit' : 'wide')) });
  const none = () => preview.replaceChildren(h('span', { class: 'hint', i18n: 'media.none' }));
  const show = url => url ? preview.replaceChildren(h('img', { src: url, alt: '', onerror: round ? none : null })) : none();   // a profile photo that won't load: as for none
  show(mediaUrl(path));
  const err = h('p', { class: 'error' });
  const input = h('input', { type: 'file', accept: 'image/*', hidden: true, onchange: async e => {
    const f = e.target.files[0]; e.target.value = ''; err.textContent = '';
    if (!f) return;
    let b = null;
    try { b = mode === 'crop' ? await cropper(f, { aspect, round, outW: round ? 600 : 1600 }) : await fitImage(f, max, keepAlpha); }
    catch (x) { err.textContent = t(x && x.message === 'too big' ? tooBig : cantRead); return; }   // the 25 MB in media.too_big is loadImage's
    if (!b) return;
    blob = b; removed = false; show(URL.createObjectURL(b)); there(true);
    el.dispatchEvent(new CustomEvent('imgchange', { detail: { blob } }));
  } });
  const there = on => { if (add && !on && document.activeElement === rm) choose.focus(); rm.hidden = !on; if (add) choose.textContent = t(on ? chooseKey : add); };
  const rm = h('button', { type: 'button', class: add ? 'btn small ghost' : 'link', i18n: 'common.remove', hidden: !path, onclick: () => { blob = null; removed = true; show(null); there(false); el.dispatchEvent(new CustomEvent('imgchange', { detail: { blob: null } })); } });
  const choose = h('button', { type: 'button', class: 'btn small ghost', i18n: add && !path ? add : chooseKey, onclick: () => input.click() });
  const el = h('div', { class: 'f imgfield' }, label ? h('span', { i18n: label }) : null, preview,
    h('div', { class: 'btns' }, choose, rm, input),
    hint ? hintFor(choose, hint, null, 'p') : null, err);
  el.commit = async (prefix, id) => blob ? uploadMedia(prefix, id, blob) : removed ? null : (path || null);
  el.changed = () => !!blob || removed;
  // what the field holds right now: a new picture, the saved one, or nothing
  el.has = () => !!blob || (!removed && !!path);
  el.currentUrl = () => blob ? URL.createObjectURL(blob) : removed ? null : mediaUrl(path);
  return el;
}

// Sponsors and collaborators: a business already in the app, or a name, link and logo
export function partnersEditor(initial, findBusiness) {
  const rows = h('div', { class: 'partners-edit' });
  const addRow = p => {
    p = p || { kind: 'sponsor' };
    const kind = h('select', {}, ['sponsor', 'collaborator'].map(k => h('option', { value: k, selected: p.kind === k, i18n: 'partners.' + k })));
    const handle = h('input', { maxlength: 31, placeholder: '@business', value: p.handle ? '@' + p.handle : '' });
    const name = h('input', { maxlength: 120, value: p.name || '', placeholder: t('partners.name') });
    const url = h('input', { type: 'url', maxlength: 300, value: p.url || '', placeholder: 'https://' });
    const logo = imageField({ path: p.logo_path, mode: 'fit', max: 600, keepAlpha: true, shape: 'logo' });
    const row = h('div', { class: 'partner-row' },
      h('div', { class: 'row' }, h('label', { class: 'f' }, h('span', { i18n: 'partners.type' }), kind), h('label', { class: 'f' }, h('span', { i18n: 'partners.on_fs' }), handle)),
      h('div', { class: 'row' }, h('label', { class: 'f' }, h('span', { i18n: 'partners.name' }), name), h('label', { class: 'f' }, h('span', { i18n: 'partners.link' }), url)),
      h('div', { class: 'f' }, h('span', { i18n: 'partners.logo' }), logo),
      h('button', { type: 'button', class: 'link', i18n: 'common.remove', onclick: () => row.remove() }));
    row.read = async (prefix, id) => {
      let biz = null;
      if (handle.value.trim()) biz = await findBusiness(handle.value);
      const n = name.value.trim() || (biz && biz.name) || '';
      if (!n) return null;
      let lp = await logo.commit(prefix, id);
      if (!lp && biz && biz.logo_path) lp = biz.logo_path;
      return { kind: kind.value, name: n, url: safeUrl(url.value), logo_path: lp || null, business_id: biz ? biz.id : null, handle: biz ? biz.handle : null };
    };
    rows.append(row);
  };
  (initial || []).forEach(addRow);
  const add = h('button', { type: 'button', class: 'btn small ghost', i18n: 'partners.add', onclick: () => addRow() });
  const el = h('div', { class: 'f' }, h('span', { i18n: 'partners.heading' }), rows, add, hintFor(add, 'partners.hint', null, 'p'));
  el.commit = async (prefix, id) => (await Promise.all([...rows.children].map(r => r.read(prefix, id)))).filter(Boolean).slice(0, 24);
  return el;
}

// Sponsor and collaborator logos on an event page
export function partnersStrip(partners) {
  const list = (partners || []).filter(p => p && p.name);
  if (!list.length) return null;
  const group = kind => {
    const ps = list.filter(p => p.kind === kind);
    if (!ps.length) return null;
    return h('div', { class: 'partners' }, h('p', { class: 'hint', i18n: 'partners.' + kind + 's' }),
      h('div', { class: 'partner-logos' }, ps.map(p => {
        const href = p.handle ? '#/b/' + p.handle : safeUrl(p.url);
        const inner = mediaUrl(p.logo_path) ? h('img', { src: mediaUrl(p.logo_path), alt: p.name, title: p.name, loading: 'lazy' }) : h('span', { class: 'partner-name', text: p.name });
        return href ? h('a', { href, target: p.handle ? null : '_blank', rel: p.handle ? null : 'noopener', class: 'partner' }, inner) : h('span', { class: 'partner' }, inner);
      })));
  };
  return h('div', {}, group('sponsor'), group('collaborator'));
}
