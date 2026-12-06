// Runs the hostile test emails (tools/wire-fixtures/cases.mjs) through the News wire pipeline code, plus the
// picture checks, without fetching or saving anything.
// Run: node --experimental-strip-types --no-warnings tools/wire_pipeline_check.mjs
import { prepare, applyResolved, applyDisco, discoPageSays } from '../supabase/functions/_shared/wire/run.ts';
import { sniff, outSize, dataUriBytes } from '../supabase/functions/_shared/wire/image.ts';
import { classify } from '../supabase/functions/_shared/wire/links.ts';
import { orgDomain } from '../supabase/functions/_shared/wire/auth.ts';
import { cases } from './wire-fixtures/cases.mjs';

const errs = [];
const check = (name, ok, info = '') => { console.log((ok ? 'ok   ' : 'FAIL ') + name + (ok ? '' : '  ' + info)); if (!ok) errs.push(name); };

for (const c of cases) {
  let r, ok = false, info = '';
  const t = performance.now();
  try { r = prepare(c.email); ok = !!c.expect(r); } catch (e) { info = String(e.stack || e).slice(0, 400); }
  const ms = performance.now() - t;
  if (!ok && r) info = JSON.stringify({ ignored: r.ignored, check: r.check, result: r.result && { title: r.result.title, text: r.result.text.slice(0, 200), blocks: r.result.blocks.slice(0, 6), links: r.result.links, look: r.result.look, forward: r.result.forward, warnings: r.result.warnings, images: r.result.images.length } }).slice(0, 1200);
  check(c.name, ok, info);
  // each email has to fit easily inside an edge function's 2 seconds of CPU
  if (ms > 600) check(c.name + ' is quick enough', false, Math.round(ms) + ' ms');
}

// after trackers are opened, the real addresses are sorted again
{
  const r = prepare({ from: 'news@northside.co.nz', subject: 'x', authentication: { dmarc: 'pass' }, html: '<a href="https://n.list-manage.com/track/click?u=1" style="background-color:#000;color:#fff;padding:9px">Listen</a>' }).result;
  applyResolved(r, new Map([['https://n.list-manage.com/track/click?u=1', 'https://northside.disco.ac/p/42/x']]));
  check('a resolved tracker becomes a DISCO track', r.blocks.length === 1 && r.blocks[0].type === 'track' && r.blocks[0].stream === 'https://northside.disco.ac/p/42/x' && r.warnings.includes('disco_check') && !r.warnings.includes('tracked_links'), JSON.stringify(r.blocks));
  applyDisco(r, 'https://northside.disco.ac/p/42/x', 'yes');
  check('a DISCO playlist that allows downloads moves to the download slot', r.blocks[0].download === 'https://northside.disco.ac/p/42/x' && !r.blocks[0].stream && r.warnings.includes('download_links') && !r.warnings.includes('disco_check'));
}
check('DISCO page check: says yes', discoPageSays('<script>window.x={"allow_downloads":true}</script>') === 'yes');
check('DISCO page check: says no', discoPageSays('{"downloadable": false}') === 'no');
check('DISCO page check: can\'t tell', discoPageSays('<html><div id=app></div></html>') === 'unknown');
check('classify: Bandcamp "Download" button is a download', classify('https://ana.bandcamp.com/album/x', 'Free download').kind === 'download');
check('classify: smart link is streaming', classify('https://ffm.to/nightbus').kind === 'stream');
check('orgDomain', orgDomain('mail.northside.co.nz') === 'northside.co.nz' && orgDomain('a.b.example.com') === 'example.com');

// ---------- pictures: checked before anything decodes them ----------
const png = (w, h) => { const b = new Uint8Array(33); b.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]); new DataView(b.buffer).setUint32(16, w); new DataView(b.buffer).setUint32(20, h); return b; };
const jpeg = (w, h, tail = []) => new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0, 16, 0x4a, 0x46, 0x49, 0x46, 0, 1, 1, 0, 0, 1, 0, 1, 0, 0, 0xff, 0xc0, 0, 17, 8, h >> 8, h & 255, w >> 8, w & 255, 3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1, ...tail]);
const s1 = sniff(png(800, 600));
check('picture: a normal PNG passes with its size', s1.ok && s1.kind === 'png' && s1.width === 800 && s1.height === 600, JSON.stringify(s1));
const s2 = sniff(jpeg(1200, 900));
check('picture: a normal JPEG passes with its size', s2.ok && s2.kind === 'jpeg' && s2.width === 1200 && s2.height === 900, JSON.stringify(s2));
check('picture: a decompression bomb (30,000 × 30,000) is turned away', !sniff(png(30000, 30000)).ok);
check('picture: 8,000 × 8,000 (64 megapixels) is turned away', !sniff(png(8000, 8000)).ok);
check('picture: a 1 × 1 pixel is a pixel', sniff(png(1, 1)).ok === false && sniff(png(1, 1)).reason === 'pixel');
check('picture: SVG is not taken', !sniff(new TextEncoder().encode('<svg xmlns="http://www.w3.org/2000/svg" onload="alert(1)"/>')).ok);
check('picture: HTML pretending to be a picture is not taken', !sniff(new TextEncoder().encode('<html><script>alert(1)</script>')).ok);
check('picture: a JPEG with a zip on the end still only passes as a JPEG (re-encoding drops the zip)', sniff(jpeg(400, 300, [0x50, 0x4b, 0x03, 0x04, 1, 2, 3])).kind === 'jpeg');
check('picture: empty file', !sniff(new Uint8Array()).ok);
check('picture: over 10 MB', !sniff(new Uint8Array(11 * 1024 * 1024).fill(0xff)).ok);
check('picture: GIF and WebP are recognised', sniff(new Uint8Array([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 100, 0, 50, 0])).ok
  && sniff(new Uint8Array([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x58, 10, 0, 0, 0, 0, 0, 0, 0, 0x8f, 1, 0, 0x2b, 1, 0])).ok);
check('picture: resized to 1600 wide at most, never enlarged', outSize(3200, 1800).join() === '1600,900' && outSize(800, 600).join() === '800,600');
check('picture: data URI decodes', dataUriBytes('data:image/png;base64,iVBORw0KGgo=')?.length === 8 && dataUriBytes('data:image/svg+xml;base64,PHN2Zz4=') === null);

console.log(`errors: ${JSON.stringify(errs)}`);
