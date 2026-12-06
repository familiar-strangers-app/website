// Turning a promo email into News wire blocks (W1). Input: the email's HTML (or text), subject and From. Output:
// plain blocks (headings, text with links, images, buttons, tracks, videos, dividers, quotes), the links sorted
// into streaming and download, the images to copy, a suggested look, and whether it was a forward.
// Nothing here fetches anything; the edge function does that.

import { parse, walk, isEl, textOf, remove, styleOf, tidy, stripHidden, type El, type Node } from './html.ts';
import { classify, cleanUrl, sameTarget, type LinkInfo } from './links.ts';

export type Run = { text: string; href?: string; b?: true; i?: true };
export type Block =
  | { type: 'heading'; level: 1 | 2 | 3; runs: Run[] }
  | { type: 'text'; runs: Run[]; list?: true }
  | { type: 'quote'; runs: Run[] }
  | { type: 'image'; img: number; alt: string; href?: string }
  | { type: 'button'; label: string; href: string }
  | { type: 'track'; label: string; provider: string | null; stream: string | null; download: string | null }
  | { type: 'video'; provider: string; url: string; img?: number }
  | { type: 'divider' };

export type ImageRef = { src: string; data: boolean; width: number | null; height: number | null; alt: string };
export type Look = { colors: string[]; button_bg: string | null; button_text: string | null; font: string | null; font_kind: 'sans' | 'serif' | 'mono' | 'display' | null; button_shape: 'square' | 'rounded' | 'pill' | null };
export type Forward = { from_name: string; from_address: string; subject: string; note: string };
export type Result = {
  title: string; summary: string; blocks: Block[]; images: ImageRef[]; links: LinkInfo[];
  look: Look; forward: Forward | null; text: string; warnings: string[];
};

const DROP = new Set(['head', 'script', 'style', 'noscript', 'template', 'iframe', 'object', 'embed', 'applet', 'form', 'select', 'textarea', 'svg', 'math',
  'canvas', 'audio', 'video', 'map', 'title', 'meta', 'link', 'base', 'frame', 'frameset', 'button', 'input', 'option', 'datalist', 'dialog', 'portal', 'xml']);
const BLOCKISH = new Set(['p', 'div', 'td', 'th', 'tr', 'table', 'tbody', 'thead', 'tfoot', 'li', 'ul', 'ol', 'center', 'section', 'article', 'header',
  'footer', 'main', 'aside', 'nav', 'figure', 'figcaption', 'dl', 'dt', 'dd', 'pre', 'address', 'body', 'html', 'caption']);
const BOILER = /(unsubscribe|opt[- ]?out|view (this )?(e-?mail|message|newsletter|it)? ?(in|on) (your |a |the )?(web )?browser|view (it )?online|view as (a )?web ?page|update (your )?(email )?preferences|manage (your )?(e-?mail |subscription|preferences|notification)|you('re| are) receiving this|you received this (e-?mail|message|because)|why did i get this|this (e-?mail|message) was sent to|add us to your (address book|safe sender)|our mailing address is|powered by (mailchimp|klaviyo|substack|beehiiv|mailerlite|convertkit|sendinblue|brevo)|forward (this )?to a friend|all rights reserved|darse de baja|cancelar (la )?suscripci|配信停止|購読解除)/i;
const MAX_BLOCKS = 200, MAX_IMAGES = 30, MAX_TEXT = 50000;

// ---------- colours and the look ----------
function hexOf(v: string): string | null {
  const s = v.trim().toLowerCase();
  let m = /^#([0-9a-f]{3})$/.exec(s);
  if (m) return '#' + m[1].split('').map(c => c + c).join('');
  m = /^#([0-9a-f]{6})(?:[0-9a-f]{2})?$/.exec(s);
  if (m) return '#' + m[1];
  m = /^rgba?\(\s*(\d+)[\s,]+(\d+)[\s,]+(\d+)(?:[\s,/]+([\d.]+%?))?\s*\)$/.exec(s);
  if (m) {
    if (m[4] !== undefined && parseFloat(m[4]) < (m[4].endsWith('%') ? 50 : 0.5)) return null;
    return '#' + [m[1], m[2], m[3]].map(x => Math.min(255, +x).toString(16).padStart(2, '0')).join('');
  }
  const named: Record<string, string> = { black: '#000000', white: '#ffffff', red: '#ff0000', blue: '#0000ff', green: '#008000', yellow: '#ffff00', orange: '#ffa500', purple: '#800080', pink: '#ffc0cb', gray: '#808080', grey: '#808080', navy: '#000080', teal: '#008080', maroon: '#800000' };
  return named[s] || null;
}
function neutral(hex: string): boolean {
  const r = parseInt(hex.slice(1, 3), 16), g = parseInt(hex.slice(3, 5), 16), b = parseInt(hex.slice(5, 7), 16);
  const max = Math.max(r, g, b), min = Math.min(r, g, b);
  return max - min < 28 || max < 24 || min > 236;
}
const FONT_KIND: [RegExp, Look['font_kind']][] = [
  [/mono|courier|consolas|menlo/i, 'mono'], [/georgia|times|garamond|serif(?!.*sans)|playfair|merriweather|lora|baskerville|didot|bodoni|caslon/i, 'serif'],
  [/impact|bebas|anton|oswald|league gothic|druk|cooper|lobster|pacifico|abril/i, 'display'], [/./, 'sans'],
];
function firstFont(v: string): string | null {
  for (const f of v.split(',')) {
    const n = f.trim().replace(/^['"]|['"]$/g, '').trim();
    if (n && !/^(-apple-system|blinkmacsystemfont|system-ui|inherit|initial|sans-serif|serif|monospace|arial|helvetica|helvetica neue|segoe ui|roboto|verdana|tahoma)$/i.test(n)) return n.slice(0, 60);
  }
  return null;
}

// ---------- forwards ----------
const FWD_MARK = /(-{3,}\s*forwarded message\s*-{3,}|begin forwarded message:|-{3,}\s*original message\s*-{3,}|_{10,}|-{3,}\s*mensaje reenviado\s*-{3,}|-{3,}\s*転送されたメッセージ\s*-{3,})/i;
function addrIn(s: string): { name: string; address: string } | null {
  const m = /^\s*(?:"?([^"<\n]*?)"?\s*)?(?:<|\[mailto:)?([a-z0-9._%+'-]+@[a-z0-9.-]+\.[a-z]{2,})(?:>|\])?/i.exec(s.replace(/\*/g, ''));
  return m ? { name: tidy(m[1] || ''), address: m[2].toLowerCase() } : null;
}
export function findForward(text: string, subject: string): Forward | null {
  const fwdSubject = /^\s*(fwd?|fw|tr|rv|wg|転送)\s*:/i.test(subject);
  const mk = FWD_MARK.exec(text);
  const start = mk ? mk.index + mk[0].length : fwdSubject ? 0 : -1;
  if (start < 0) return null;
  const tail = text.slice(start, start + 1500);
  const fm = /(?:^|\n)\s*\*?(?:from|de|von|差出人|送信者)\s*:\*?\s*([^\n]+)/i.exec(tail);
  if (!fm) return null;
  const who = addrIn(fm[1]);
  if (!who) return null;
  const sm = /(?:^|\n)\s*\*?(?:subject|asunto|betreff|件名)\s*:\*?\s*([^\n]+)/i.exec(tail);
  return { from_name: who.name, from_address: who.address, subject: tidy(sm?.[1] || subject.replace(/^\s*((fwd?|fw|tr|rv|wg|転送)\s*:\s*)+/i, '')), note: mk ? tidy(text.slice(0, mk.index)).slice(0, 500) : '' };
}
const FWD_HEADER_LINE = /^\s*\*?(from|de|von|date|fecha|datum|sent|enviado|gesendet|to|para|an|cc|subject|asunto|betreff|reply-to|差出人|送信者|日付|宛先|件名)\s*:/i;

// ---------- the walk ----------
type Ctx = { href?: string; b?: boolean; i?: boolean; big?: boolean; quote?: boolean; list?: boolean };

export function extract(input: { html?: string | null; text?: string | null; subject?: string; from?: string }): Result {
  const warnings: string[] = [];
  const subject = tidy(input.subject || '');
  let html = input.html || '';
  if (html.length > 3_000_000) { html = html.slice(0, 3_000_000); warnings.push('truncated'); }
  if (!html.trim() && input.text) {
    // a text-only email: paragraphs on blank lines, addresses turned into links
    html = input.text.slice(0, 500_000).split(/\r?\n\s*\r?\n/).map(p => '<p>' + p.replace(/&/g, '&amp;').replace(/</g, '&lt;')
      .replace(/(https?:\/\/[^\s<>"]+)/g, '<a href="$1">$1</a>').replace(/\r?\n/g, '<br>') + '</p>').join('');
  }
  const root = parse(html);

  // the look comes from the styles before they're dropped
  const colorCount = new Map<string, number>();
  const bump = (c: string | null, w: number) => { if (c) colorCount.set(c, (colorCount.get(c) || 0) + w); };
  const fontCount = new Map<string, number>();
  const btnBg = new Map<string, number>(), btnFg = new Map<string, number>(), radii: number[] = [];
  for (const n of walk(root)) {
    if (!isEl(n)) continue;
    if (n.tag === 'style') {
      const css = n.kids.map(k => isEl(k) ? '' : k.text).join('');
      for (const m of css.matchAll(/font-family\s*:\s*([^;}]+)/gi)) { const f = firstFont(m[1]); if (f) fontCount.set(f, (fontCount.get(f) || 0) + 1); }
      continue;
    }
    const st = styleOf(n);
    const bg = hexOf(n.attrs.bgcolor || st['background-color'] || (st.background || '').split(/\s+/).find(x => hexOf(x)) || '');
    const len = Math.min(textOf(n).length, 2000);
    if (bg && !neutral(bg)) bump(bg, 1 + len / 200);
    const fg = hexOf(st.color || n.attrs.color || '');
    if (fg && !neutral(fg)) bump(fg, 0.5);
    if (st['font-family'] || n.attrs.face) { const f = firstFont(st['font-family'] || n.attrs.face); if (f) fontCount.set(f, (fontCount.get(f) || 0) + 1 + len / 500); }
  }

  // drop everything that isn't content
  const drops: Node[] = [];
  for (const n of walk(root)) {
    if (!isEl(n) || n === root) continue;
    const st = styleOf(n);
    const cls = (n.attrs.class || '') + ' ' + (n.attrs.id || '');
    const hidden = 'hidden' in n.attrs || st.display === 'none' || st.visibility === 'hidden' || st['mso-hide'] === 'all'
      || (st.opacity !== undefined && parseFloat(st.opacity) === 0) || /^0(px)?$/.test(st['max-height'] || '-') && (st.overflow || '').includes('hidden')
      || /^[01](px)?$/.test(st['font-size'] || '-') || /\b(preheader|preview-?text|hidden-?preheader|mcnpreviewtext)\b/i.test(cls);
    if (DROP.has(n.tag) || hidden) drops.push(n);
  }
  for (const n of drops) remove(n);

  // walk the tree into blocks
  const blocks: Block[] = [];
  const images: ImageRef[] = [];
  let runs: Run[] = [];
  let runCtx: Ctx = {};
  const flush = () => {
    const merged: Run[] = [];
    for (const r of runs) {
      const last = merged[merged.length - 1];
      if (last && last.href === r.href && last.b === r.b && last.i === r.i) last.text += r.text; else merged.push({ ...r });
    }
    runs = [];
    // tidy spaces, keep line breaks
    for (const r of merged) r.text = stripHidden(r.text).replace(/[ \t \r]+/g, ' ').replace(/ ?\n ?/g, '\n');
    while (merged.length && !merged[0].text.trim()) merged.shift();
    while (merged.length && !merged[merged.length - 1].text.trim()) merged.pop();
    if (!merged.length) return;
    merged[0].text = merged[0].text.replace(/^[\s\n]+/, '');
    merged[merged.length - 1].text = merged[merged.length - 1].text.replace(/[\s\n]+$/, '');
    for (const r of merged) r.text = r.text.replace(/\n{3,}/g, '\n\n');
    const plain = merged.map(r => r.text).join('');
    if (!plain.trim()) return;
    const allBold = merged.every(r => r.b || !r.text.trim());
    if (runCtx.quote) blocks.push({ type: 'quote', runs: merged });
    else if ((runCtx.big || allBold) && plain.length <= 120 && !plain.includes('\n') && !merged.some(r => r.href)) blocks.push({ type: 'heading', level: 2, runs: merged.map(r => ({ text: r.text })) });
    else blocks.push(runCtx.list ? { type: 'text', runs: merged, list: true } : { type: 'text', runs: merged });
  };
  const isButton = (a: El, label: string): boolean => {
    if (!label || label.length > 48) return false;
    const st = styleOf(a);
    const bg = hexOf(st['background-color'] || (st.background || '').split(/\s+/).find(x => hexOf(x)) || '');
    const p = a.parent;
    const pst = p ? styleOf(p) : {};
    const pbg = p && (p.tag === 'td' || p.tag === 'th') ? hexOf(p.attrs.bgcolor || pst['background-color'] || '') : null;
    const onlyChild = p ? tidy(textOf(p)) === label : false;
    const shaped = !!(st.padding || st['border-radius'] || (st.border && st.border !== 'none') || st.display === 'inline-block' || st.display === 'block');
    if (bg || (pbg && onlyChild) || /\b(btn|button|cta)\b/i.test(a.attrs.class || '') || (shaped && (st['text-decoration'] || '').includes('none'))) {
      const b = bg || pbg;
      if (b) btnBg.set(b, (btnBg.get(b) || 0) + 1);
      const f = hexOf(st.color || '');
      if (f) btnFg.set(f, (btnFg.get(f) || 0) + 1);
      const r = /(\d+)px/.exec(st['border-radius'] || pst['border-radius'] || '');
      radii.push(r ? +r[1] : 0);
      return true;
    }
    return false;
  };
  const visit = (n: Node, ctx: Ctx) => {
    if (blocks.length >= MAX_BLOCKS) return;
    if (!isEl(n)) {
      if (n.text) { runs.push({ text: n.text, ...(ctx.href ? { href: ctx.href } : {}), ...(ctx.b ? { b: true as const } : {}), ...(ctx.i ? { i: true as const } : {}) }); runCtx = ctx; }
      return;
    }
    const t = n.tag;
    if (t === 'br') { runs.push({ text: '\n' }); return; }
    if (t === 'hr') { flush(); if (blocks.length && blocks[blocks.length - 1].type !== 'divider') blocks.push({ type: 'divider' }); return; }
    if (t === 'img') {
      const src = (n.attrs.src || '').trim();
      const w = parseInt(n.attrs.width || styleOf(n).width || '', 10), h = parseInt(n.attrs.height || styleOf(n).height || '', 10);
      const isData = /^data:image\/(png|jpe?g|gif|webp);base64,/i.test(src);
      const url = isData ? src : cleanUrl(src);
      if (!url || url.startsWith('mailto:')) return;
      if ((w && w <= 3) || (h && h <= 3)) return; // tracking pixel
      if (!isData && /\/(open|o|track\/open|wf\/open|trk|pixel|beacon|e\/o)(\.php|\.gif|\.png|\/|\?|$)/i.test(new URL(url).pathname)) return;
      flush();
      if (images.length >= MAX_IMAGES) { if (!warnings.includes('too_many_images')) warnings.push('too_many_images'); return; }
      images.push({ src: url, data: isData, width: w || null, height: h || null, alt: tidy(n.attrs.alt || '').slice(0, 300) });
      blocks.push({ type: 'image', img: images.length - 1, alt: tidy(n.attrs.alt || '').slice(0, 300), ...(ctx.href ? { href: ctx.href } : {}) });
      return;
    }
    const st = styleOf(n);
    const next: Ctx = { ...ctx };
    if (t === 'b' || t === 'strong' || /^(bold|[6-9]00)$/.test(st['font-weight'] || '')) next.b = true;
    if (t === 'i' || t === 'em' || st['font-style'] === 'italic') next.i = true;
    const fs = parseFloat(st['font-size'] || '');
    if ((fs >= 20 && /px|pt/.test(st['font-size'] || '')) || (t === 'font' && parseInt(n.attrs.size || '0', 10) >= 5)) next.big = true;
    if (/^h[1-6]$/.test(t)) {
      flush();
      const label = tidy(textOf(n));
      if (label) blocks.push({ type: 'heading', level: (t === 'h1' ? 1 : t === 'h2' ? 2 : 3) as 1 | 2 | 3, runs: [{ text: label.slice(0, 300) }] });
      // pictures inside a heading still count
      for (const k of walk(n)) if (isEl(k) && k.tag === 'img') visit(k, ctx);
      return;
    }
    if (t === 'a') {
      const href = cleanUrl(n.attrs.href || '') || undefined;
      const label = tidy(textOf(n));
      const hasImg = [...walk(n)].some(k => isEl(k) && k.tag === 'img');
      if (href && !hasImg && isButton(n, label)) { flush(); blocks.push({ type: 'button', label: label.slice(0, 80), href }); return; }
      next.href = href;
    }
    if (t === 'blockquote') { flush(); next.quote = true; }
    if (t === 'li') { flush(); next.list = true; runs.push({ text: '• ' }); }
    const block = BLOCKISH.has(t);
    if (block) flush();
    for (const k of n.kids) visit(k, next);
    if (block || t === 'blockquote' || t === 'li') { runCtx = next; flush(); }
  };
  visit(root, {});
  flush();

  // ---------- forwards: find the original sender, drop the forward header and the forwarder's note ----------
  const allText = blocks.map(b => 'runs' in b ? b.runs.map(r => r.text).join('') : '').join('\n');
  const forward = findForward(allText, subject);
  if (forward) {
    let cut = -1;
    for (let k = 0; k < blocks.length && k < 60; k++) {
      const b = blocks[k];
      const s = 'runs' in b ? b.runs.map(r => r.text).join('') : '';
      if (FWD_MARK.test(s) || FWD_HEADER_LINE.test(s)) cut = k;
      else if (cut >= 0 && s.trim()) break;
    }
    if (cut >= 0) blocks.splice(0, cut + 1);
    // a text block that holds the marker and the header lines in one go: trim it to what follows
    for (const b of blocks) if ('runs' in b) for (const r of b.runs) r.text = r.text.replace(new RegExp(FWD_MARK.source + '[\\s\\S]*?(?:subject|asunto|betreff|件名)\\s*:[^\\n]*\\n?', 'i'), '');
  }

  // ---------- boilerplate: footers, "view in browser", unsubscribe ----------
  const kept: Block[] = [];
  for (const b of blocks) {
    if ('runs' in b) {
      const s = b.runs.map(r => r.text).join('');
      if (s.length < 400 && BOILER.test(s)) continue;
      b.runs = b.runs.filter(r => !(r.href && BOILER.test(r.text)));
      if (!b.runs.some(r => r.text.trim())) continue;
    }
    if (b.type === 'button' && BOILER.test(b.label)) continue;
    kept.push(b);
  }

  // ---------- links: sort into streaming and download, music buttons become tracks ----------
  const links: LinkInfo[] = [];
  const note = (href: string, label: string) => {
    const c = classify(href, label);
    if (c && !links.some(l => sameTarget(l.url, c.url))) links.push(c);
    return c;
  };
  const final: Block[] = [];
  for (const b of kept) {
    if (b.type === 'button' || (b.type === 'text' && b.runs.length === 1 && b.runs[0].href && b.runs[0].text.trim().length <= 60)) {
      const href = b.type === 'button' ? b.href : b.runs[0].href!;
      const label = b.type === 'button' ? b.label : tidy(b.runs[0].text);
      const c = note(href, label);
      if (c && (c.kind === 'stream' || c.kind === 'download') && (c.provider || c.kind === 'download')) {
        const prev = final[final.length - 1];
        // a "Listen" button next to a "Download" button is one track with both slots filled
        if (prev && prev.type === 'track' && ((c.kind === 'download' && !prev.download) || (c.kind === 'stream' && !prev.stream))) {
          if (c.kind === 'download') prev.download = c.url; else prev.stream = c.url;
          if (!prev.provider && c.provider) prev.provider = c.provider;
          continue;
        }
        final.push({ type: 'track', label: label.slice(0, 120), provider: c.provider, stream: c.kind === 'stream' ? c.url : null, download: c.kind === 'download' ? c.url : null });
        continue;
      }
      if (b.type === 'button') { if (c) final.push({ ...b, href: c.url }); continue; }
    }
    if (b.type === 'image' && b.href) {
      const c = note(b.href, b.alt);
      if (c && c.kind === 'stream' && (c.provider === 'youtube' || c.provider === 'vimeo')) { final.push({ type: 'video', provider: c.provider, url: c.url, img: b.img }); continue; }
      if (c) b.href = c.url; else delete b.href;
    }
    if ('runs' in b) for (const r of b.runs) if (r.href) { const c = note(r.href, r.text); if (c) r.href = c.url; else delete r.href; }
    final.push(b);
  }
  // drop dividers at the ends and doubled up
  while (final.length && final[0].type === 'divider') final.shift();
  while (final.length && final[final.length - 1].type === 'divider') final.pop();

  // images no block points at any more (dropped with a footer) are left out
  const used = new Set<number>();
  for (const b of final) if ((b.type === 'image' || b.type === 'video') && b.img !== undefined) used.add(b.img);
  const remap = new Map<number, number>();
  const outImages: ImageRef[] = [];
  images.forEach((im, k) => { if (used.has(k)) { remap.set(k, outImages.length); outImages.push(im); } });
  for (const b of final) if ((b.type === 'image' || b.type === 'video') && b.img !== undefined) b.img = remap.get(b.img)!;

  let text = final.map(b => 'runs' in b ? b.runs.map(r => r.text).join('') : b.type === 'button' || b.type === 'track' ? b.label : '').filter(Boolean).join('\n');
  if (text.length > MAX_TEXT) { text = text.slice(0, MAX_TEXT); warnings.push('truncated'); }
  if (!final.some(b => b.type !== 'divider')) warnings.push('no_content');
  if (links.some(l => l.kind === 'download')) warnings.push('download_links');
  if (links.some(l => l.provider === 'disco' && l.disco?.downloads === 'unknown')) warnings.push('disco_check');
  if (links.some(l => l.tracker)) warnings.push('tracked_links');

  const top = (m: Map<string, number>) => [...m.entries()].sort((a, b) => b[1] - a[1]).map(e => e[0]);
  const colors = top(colorCount).slice(0, 2);
  const font = top(fontCount)[0] || null;
  const r = radii.length ? radii.sort((a, b) => a - b)[Math.floor(radii.length / 2)] : null;
  const look: Look = {
    colors, button_bg: top(btnBg)[0] || null, button_text: top(btnFg)[0] || null, font,
    font_kind: font ? FONT_KIND.find(([re]) => re.test(font))![1] : null,
    button_shape: r === null ? null : r <= 1 ? 'square' : r >= 16 ? 'pill' : 'rounded',
  };

  const title = (forward?.subject || subject.replace(/^\s*((fwd?|fw|tr|rv|wg)\s*:\s*)+/i, '')).slice(0, 200) || (final.find(b => b.type === 'heading') as { runs: Run[] } | undefined)?.runs.map(r => r.text).join('').slice(0, 200) || '';
  const firstText = final.find(b => b.type === 'text') as { runs: Run[] } | undefined;
  const summary = firstText ? tidy(firstText.runs.map(r => r.text).join('')).slice(0, 240) : '';
  return { title, summary, blocks: final, images: outImages, links, look, forward, text, warnings };
}

// For spotting the same promo twice: lower case, no links, no numbers that change per send.
export function normText(text: string): string {
  return text.toLowerCase().replace(/https?:\/\/\S+/g, '').replace(/[^\p{L}\p{N}]+/gu, ' ').replace(/\s+/g, ' ').trim().slice(0, 20000);
}
