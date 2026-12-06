// A small, forgiving HTML reader for promo emails (News wire, W1). No libraries, so it runs the same in the
// edge functions (Deno) and in the node tests. It never produces HTML: the pipeline turns the tree into plain
// blocks (text, links, image URLs), and the app draws those itself, so nothing from a sender's HTML is ever
// put on a page as HTML.

export type El = { tag: string; attrs: Record<string, string>; kids: Node[]; parent: El | null };
export type Txt = { text: string; parent: El | null };
export type Node = El | Txt;
export const isEl = (n: Node): n is El => (n as El).tag !== undefined;

const VOID = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr']);
const RAW = new Set(['script', 'style', 'textarea', 'title', 'xmp', 'noembed', 'noframes', 'iframe', 'plaintext']);
// a new one of these closes an open one of the same kind (forgiving, like browsers, enough for emails)
const AUTO_CLOSE: Record<string, string[]> = {
  p: ['p'], li: ['li'], tr: ['tr', 'td', 'th'], td: ['td', 'th'], th: ['td', 'th'], option: ['option'], dt: ['dt', 'dd'], dd: ['dt', 'dd'],
};
const BLOCK_CLOSES_P = new Set(['p', 'div', 'table', 'ul', 'ol', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'hr', 'pre', 'section', 'article', 'header', 'footer']);

const NAMED: Record<string, string> = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', zwnj: '', zwj: '', shy: '', ensp: ' ', emsp: ' ', thinsp: ' ',
  hellip: '…', mdash: '—', ndash: '–', lsquo: '‘', rsquo: '’', ldquo: '“', rdquo: '”', sbquo: '‚', bdquo: '„', laquo: '«', raquo: '»',
  bull: '•', middot: '·', copy: '©', reg: '®', trade: '™', deg: '°', euro: '€', pound: '£', yen: '¥', cent: '¢', sect: '§', para: '¶',
  times: '×', divide: '÷', plusmn: '±', frac12: '½', frac14: '¼', frac34: '¾', iexcl: '¡', iquest: '¿', larr: '←', rarr: '→', uarr: '↑',
  darr: '↓', hearts: '♥', star: '☆', check: '✓', aacute: 'á', eacute: 'é', iacute: 'í', oacute: 'ó', uacute: 'ú', ntilde: 'ñ', uuml: 'ü',
  Aacute: 'Á', Eacute: 'É', Iacute: 'Í', Oacute: 'Ó', Uacute: 'Ú', Ntilde: 'Ñ', Uuml: 'Ü', ccedil: 'ç', agrave: 'à', egrave: 'è', ouml: 'ö', auml: 'ä',
  Ouml: 'Ö', Auml: 'Ä', szlig: 'ß', oslash: 'ø', aring: 'å', aelig: 'æ', ecirc: 'ê', ocirc: 'ô', acirc: 'â', icirc: 'î', ucirc: 'û',
};

export function decodeEntities(s: string): string {
  if (s.indexOf('&') < 0) return s;
  return s.replace(/&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|[a-z][a-z0-9]{1,31});?/gi, (m, e: string) => {
    if (e[0] === '#') {
      const n = e[1] === 'x' || e[1] === 'X' ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      if (!n || n > 0x10ffff || (n >= 0xd800 && n <= 0xdfff)) return '�';
      return String.fromCodePoint(n);
    }
    return NAMED[e] ?? NAMED[e.toLowerCase()] ?? m;
  });
}

// Characters that hide or reorder text (zero-width, bidi overrides) and control characters.
const HIDDEN = /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f­͏؜ᅟᅠ឴឵᠎​-‏‪-‮⁠-⁤⁦-⁯ㅤ﻿ﾠ]/g;
export const stripHidden = (s: string) => s.replace(HIDDEN, '');
export const tidy = (s: string) => stripHidden(s).replace(/[\s ]+/g, ' ').trim();

function parseAttrs(src: string): Record<string, string> {
  const out: Record<string, string> = {};
  const re = /([^\s"'<>\/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g;
  let m: RegExpExecArray | null;
  while ((m = re.exec(src))) {
    const k = m[1].toLowerCase();
    if (k in out) continue;
    out[k] = decodeEntities(m[2] ?? m[3] ?? m[4] ?? '');
  }
  return out;
}

export function parse(html: string): El {
  const root: El = { tag: '#root', attrs: {}, kids: [], parent: null };
  let cur = root;
  const add = (n: Node) => { n.parent = cur; cur.kids.push(n); };
  const open = (tag: string) => { for (let e: El | null = cur; e; e = e.parent) if (e.tag === tag) return e; return null; };
  const closeTo = (e: El) => { cur = e.parent || root; };
  let i = 0, depth = 0;
  const n = html.length;
  while (i < n) {
    const lt = html.indexOf('<', i);
    if (lt < 0) { add({ text: decodeEntities(html.slice(i)), parent: null }); break; }
    if (lt > i) add({ text: decodeEntities(html.slice(i, lt)), parent: null });
    i = lt;
    if (html.startsWith('<!--', i)) { const e = html.indexOf('-->', i + 4); i = e < 0 ? n : e + 3; continue; }
    if (html[i + 1] === '!' || html[i + 1] === '?') { const e = html.indexOf('>', i); i = e < 0 ? n : e + 1; continue; }
    const m = /^<(\/?)([a-zA-Z][a-zA-Z0-9:-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>/.exec(html.slice(i, i + 20000));
    if (!m) { add({ text: '<', parent: null }); i++; continue; }
    i += m[0].length;
    const tag = m[2].toLowerCase();
    if (m[1]) {
      const e = open(tag);
      if (e) { closeTo(e); depth = 0; for (let x: El | null = cur; x && x !== root; x = x.parent) depth++; }
      continue;
    }
    if (tag === 'p' || BLOCK_CLOSES_P.has(tag)) { const p = cur.tag === 'p' ? cur : null; if (p) closeTo(p); }
    const ac = AUTO_CLOSE[tag];
    if (ac) {
      // close an open sibling of the same kind, but don't cross a table boundary
      for (let e: El | null = cur; e && e !== root; e = e.parent) {
        if (ac.includes(e.tag)) { closeTo(e); break; }
        if (e.tag === 'table' || (tag === 'li' && (e.tag === 'ul' || e.tag === 'ol'))) break;
      }
    }
    const el: El = { tag, attrs: parseAttrs(m[3]), kids: [], parent: null };
    add(el);
    if (RAW.has(tag)) {
      const end = html.toLowerCase().indexOf('</' + tag, i);
      const body = html.slice(i, end < 0 ? n : end);
      if (tag === 'style' || tag === 'title' || tag === 'textarea') el.kids.push({ text: tag === 'style' ? body : decodeEntities(body), parent: el });
      i = end < 0 ? n : (html.indexOf('>', end) < 0 ? n : html.indexOf('>', end) + 1);
      continue;
    }
    if (!VOID.has(tag) && !m[3].trim().endsWith('/') && depth < 400) { cur = el; depth++; }
  }
  return root;
}

export function* walk(n: Node): Generator<Node> {
  yield n;
  if (isEl(n)) for (const k of n.kids) yield* walk(k);
}

export function textOf(n: Node): string {
  if (!isEl(n)) return n.text;
  if (n.tag === 'br') return '\n';
  let s = '';
  for (const k of n.kids) s += textOf(k);
  return s;
}

export function remove(n: Node) {
  const p = n.parent;
  if (!p) return;
  const i = p.kids.indexOf(n);
  if (i >= 0) p.kids.splice(i, 1);
  n.parent = null;
}

export function styleOf(e: El): Record<string, string> {
  const out: Record<string, string> = {};
  for (const part of (e.attrs.style || '').split(';')) {
    const c = part.indexOf(':');
    if (c < 0) continue;
    out[part.slice(0, c).trim().toLowerCase()] = part.slice(c + 1).trim().toLowerCase();
  }
  return out;
}

export function ancestors(n: Node): El[] {
  const out: El[] = [];
  for (let e = n.parent; e; e = e.parent) out.push(e);
  return out;
}
