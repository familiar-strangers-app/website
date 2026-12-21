import { createClient } from 'npm:@supabase/supabase-js@2.121.0';
import { ImageMagick, initializeImageMagick, MagickFormat } from 'npm:@imagemagick/magick-wasm@0.0.30';
import { sniff, outSize, MAX_BYTES } from '../_shared/wire/image.ts';
import { cleanUrl } from '../_shared/wire/links.ts';

// News wire (W1): copies one picture from a promo per call, so each gets its own CPU budget. Called by wire-process.
// The picture is downloaded (10 MB at most), checked by its first bytes and its size before decoding (JPEG, PNG,
// GIF or WebP only; nothing bigger than 40 megapixels), decoded, resized to at most 1600 px wide, stripped of
// everything but the pixels and saved as a fresh WebP under a random name in the public bucket `wire`.
// Pictures are never loaded from the sender's server in the app, so they can't tell who opened what.
// GET ?selftest (with the cron secret) encodes a small built-in picture, to check ImageMagick runs here.
const FORMATS = { jpeg: MagickFormat.Jpeg, png: MagickFormat.Png, gif: MagickFormat.Gif, webp: MagickFormat.WebP } as const;
const UA = 'FamiliarStranger-NewsWire/1.0 (+https://familiarstrangers.org)';
let ready: Promise<void> | null = null;
const init = () => ready ??= (async () => {
  const wasm = await Deno.readFile(new URL('magick.wasm', import.meta.resolve('npm:@imagemagick/magick-wasm@0.0.30')));
  await initializeImageMagick(wasm);
})();

async function sha256hex(d: Uint8Array): Promise<string> {
  const h = new Uint8Array(await crypto.subtle.digest('SHA-256', d));
  return [...h].map(b => b.toString(16).padStart(2, '0')).join('');
}

async function reencode(bytes: Uint8Array, kind: keyof typeof FORMATS, w: number, h: number): Promise<Uint8Array> {
  await init();
  const [ow, oh] = outSize(w, h);
  let out: Uint8Array | null = null;
  // reading with the format named means ImageMagick never guesses (no SVG, no scripts, no other formats)
  ImageMagick.read(bytes, FORMATS[kind], (img) => {
    if (ow !== w) img.resize(ow, oh);
    img.strip();
    img.quality = 82;
    img.write(MagickFormat.WebP, (data: Uint8Array) => { out = new Uint8Array(data); });
  });
  if (!out) throw new Error('no output');
  return out;
}

async function load(admin: ReturnType<typeof createClient>, source: string): Promise<Uint8Array | string> {
  if (source.startsWith('tmp:')) {
    const { data, error } = await admin.storage.from('wire-raw').download(source.slice(4));
    if (error || !data) return 'missing';
    return new Uint8Array(await data.arrayBuffer());
  }
  const url = cleanUrl(source);
  if (!url || url.startsWith('mailto:')) return 'bad address';
  const res = await fetch(url, { signal: AbortSignal.timeout(15000), headers: { 'User-Agent': UA, Accept: 'image/*' } });
  if (!res.ok) return `http ${res.status}`;
  if (Number(res.headers.get('content-length') || 0) > MAX_BYTES) { try { await res.body?.cancel(); } catch { /* */ } return 'too big'; }
  const buf = new Uint8Array(await res.arrayBuffer());
  return buf.length > MAX_BYTES ? 'too big' : buf;
}

const PNG = 'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAGCAIAAABxZ0isAAAAFUlEQVR42mP8b5zGgA0wMeAA9JAAAPCTAaRHz0XJAAAAAElFTkSuQmCC';

Deno.serve(async (req) => {
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: allowed } = await admin.rpc('cron_secret_ok', { p: req.headers.get('x-cron-secret') || '' });
  if (!allowed) return new Response('no', { status: 401 });

  if (new URL(req.url).searchParams.has('selftest')) {
    try {
      const bin = Uint8Array.from(atob(PNG), c => c.charCodeAt(0));
      const s = sniff(bin);
      if (!s.ok) return Response.json({ ok: false, step: 'sniff', s });
      const t = performance.now();
      const out = await reencode(bin, s.kind, s.width, s.height);
      const back = sniff(out);
      return Response.json({ ok: back.ok && back.kind === 'webp', bytes: out.length, size: back.ok ? [back.width, back.height] : null, ms: Math.round(performance.now() - t) });
    } catch (e) { return Response.json({ ok: false, error: String(e).slice(0, 300) }); }
  }

  const { data: due } = await admin.rpc('wire_images_due', { lim: 1 });
  const it = (due || [])[0] as { id: string; inbound_id: string; source: string } | undefined;
  if (!it) return Response.json({ nothing: true });
  const done = (status: string, extra: Record<string, unknown> = {}) => admin.rpc('wire_image_done', {
    p_id: it.id, p_status: status, p_path: null, p_width: null, p_height: null, p_bytes: null, p_sha256: null, p_error: null, ...extra });
  try {
    const got = await load(admin, it.source);
    if (typeof got === 'string') { await done(got.startsWith('http 5') ? 'queued' : 'failed', { p_error: got }); return Response.json({ id: it.id, failed: got }); }
    const s = sniff(got);
    if (!s.ok) { await done(s.reason === 'pixel' ? 'pixel' : 'failed', { p_error: s.reason }); return Response.json({ id: it.id, failed: s.reason }); }
    const out = await reencode(got, s.kind, s.width, s.height);
    const back = sniff(out);
    if (!back.ok || back.kind !== 'webp') { await done('failed', { p_error: 'bad output' }); return Response.json({ id: it.id, failed: 'output' }); }
    const path = `img/${crypto.randomUUID()}.webp`;
    const up = await admin.storage.from('wire').upload(path, out, { contentType: 'image/webp', cacheControl: '31536000', upsert: false });
    if (up.error) { await done('queued', { p_error: 'upload: ' + up.error.message }); return Response.json({ id: it.id, retry: true }); }
    await done('copied', { p_path: path, p_width: back.width, p_height: back.height, p_bytes: out.length, p_sha256: await sha256hex(out) });
    if (it.source.startsWith('tmp:')) await admin.storage.from('wire-raw').remove([it.source.slice(4)]);
    return Response.json({ id: it.id, copied: path });
  } catch (e) {
    await done('queued', { p_error: String(e).slice(0, 300) });
    return Response.json({ id: it.id, error: String(e).slice(0, 300) });
  }
});
