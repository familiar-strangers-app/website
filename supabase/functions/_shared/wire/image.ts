// Checking a downloaded picture before it's decoded (News wire, W1). Only JPEG, PNG, GIF and WebP are accepted,
// told apart by their first bytes rather than by what the sender's server claims. Their size is read from the
// header, so a "decompression bomb" (a small file that unpacks to a huge picture) is turned away before anything
// decodes it. Whatever passes is decoded and saved again as a fresh WebP, which drops anything hidden in the file.

export type Kind = 'jpeg' | 'png' | 'gif' | 'webp';
export type Sniff = { ok: true; kind: Kind; width: number; height: number } | { ok: false; reason: string };

export const MAX_BYTES = 10 * 1024 * 1024;
export const MAX_SIDE = 12000;
export const MAX_PIXELS = 40_000_000;
export const OUT_WIDTH = 1600;

const u16be = (b: Uint8Array, i: number) => (b[i] << 8) | b[i + 1];
const u16le = (b: Uint8Array, i: number) => b[i] | (b[i + 1] << 8);
const u24le = (b: Uint8Array, i: number) => b[i] | (b[i + 1] << 8) | (b[i + 2] << 16);
const u32be = (b: Uint8Array, i: number) => ((b[i] << 24) >>> 0) + ((b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]);

export function kindOf(b: Uint8Array): Kind | null {
  if (b.length >= 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'jpeg';
  if (b.length >= 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47 && b[4] === 0x0d && b[5] === 0x0a && b[6] === 0x1a && b[7] === 0x0a) return 'png';
  if (b.length >= 6 && b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x38 && (b[4] === 0x37 || b[4] === 0x39) && b[5] === 0x61) return 'gif';
  if (b.length >= 12 && b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 && b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50) return 'webp';
  return null;
}

function sizeOf(b: Uint8Array, k: Kind): [number, number] | null {
  if (k === 'png') return b.length >= 24 ? [u32be(b, 16), u32be(b, 20)] : null;
  if (k === 'gif') return b.length >= 10 ? [u16le(b, 6), u16le(b, 8)] : null;
  if (k === 'webp') {
    if (b.length < 30) return null;
    const chunk = String.fromCharCode(b[12], b[13], b[14], b[15]);
    if (chunk === 'VP8 ') return [u16le(b, 26) & 0x3fff, u16le(b, 28) & 0x3fff];
    if (chunk === 'VP8L') { const x = b[21] | (b[22] << 8) | (b[23] << 16) | (b[24] << 24); return [(x & 0x3fff) + 1, ((x >> 14) & 0x3fff) + 1]; }
    if (chunk === 'VP8X') return [u24le(b, 24) + 1, u24le(b, 27) + 1];
    return null;
  }
  // JPEG: walk the markers to the frame header
  let i = 2;
  while (i + 9 < b.length) {
    if (b[i] !== 0xff) return null;
    const m = b[i + 1];
    if (m === 0xff) { i++; continue; }
    if (m === 0xd8 || (m >= 0xd0 && m <= 0xd7) || m === 0x01) { i += 2; continue; }
    const len = u16be(b, i + 2);
    if (len < 2) return null;
    if (m >= 0xc0 && m <= 0xcf && m !== 0xc4 && m !== 0xc8 && m !== 0xcc) return [u16be(b, i + 7), u16be(b, i + 5)];
    i += 2 + len;
  }
  return null;
}

export function sniff(b: Uint8Array): Sniff {
  if (!b.length) return { ok: false, reason: 'empty' };
  if (b.length > MAX_BYTES) return { ok: false, reason: 'too big' };
  const kind = kindOf(b);
  if (!kind) return { ok: false, reason: 'not a picture we take' };
  const s = sizeOf(b, kind);
  if (!s || !s[0] || !s[1]) return { ok: false, reason: 'no size' };
  const [width, height] = s;
  if (width <= 3 || height <= 3) return { ok: false, reason: 'pixel' };
  if (width > MAX_SIDE || height > MAX_SIDE || width * height > MAX_PIXELS) return { ok: false, reason: 'too many pixels' };
  return { ok: true, kind, width, height };
}

// The size to save at: never wider than OUT_WIDTH, never made bigger.
export function outSize(w: number, h: number): [number, number] {
  if (w <= OUT_WIDTH) return [w, h];
  return [OUT_WIDTH, Math.max(1, Math.round(h * OUT_WIDTH / w))];
}

export function dataUriBytes(uri: string): Uint8Array | null {
  const m = /^data:image\/(png|jpe?g|gif|webp);base64,([a-z0-9+/=\s]+)$/i.exec(uri);
  if (!m || m[2].length > MAX_BYTES * 1.4) return null;
  try {
    const bin = atob(m[2].replace(/\s+/g, ''));
    const out = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
    return out;
  } catch { return null; }
}
