// Sounds (new-look 104 part 3): a short flourish when Done or Save has worked, for a member who switched sound on. Off to
// start with. The switch is the speaker at the top of the menu and the one in Settings, which also has the three kinds.
// The sounds are made here, in code (the drawings' stand-ins, until there are recordings). A browser with no audio, or
// one that refuses, is silent, and nothing here can stop or hold up a save.
//
// Which buttons play: any button whose words are one of FINISH, unless it's a switch or a tab (the bookmark's Save). A new
// Save or Done button gets it by its words; one with words of its own adds their key to FINISH.
// When: once its save has gone through, which the app says in one of two ways. It shows "Saved" (flash, which hands every
// message to said() below), or the form or pop-up the button is in fires 'saved' (appDialog does when its OK worked, so a
// Done that only closes a pop-up plays as it closes). A form that makes something and goes to it says nothing, so it has to
// fire 'saved' for the Save pinned at the top (editBar). With the detail 'then says' a message follows, which may be bad, and
// only that counts. A save that fails does neither, and stays silent.
import { t } from './i18n.js?v=20270102212123';

const FINISH = ['common.save', 'common.done', 'log.create', 'wirebiz.save_types', 'wedit.save_changes', 'wedit.save_draft', 'bizn.save', 'biz.inbox_mark_handled', 'reports.mark_done'];
const FINISH_N = ['biz.inbox_done_n'];   // the same, with how many in it: one flourish for the lot
const SAVED = ['common.saved'];
export const SOUND_KINDS = ['80s', 'jazzy', 'funky'];

// ---------- the member's setting ----------
// The database's answer, for the member it was read for: `who` is checked at every use, since the browser can change hands.
// Nothing is kept once the page closes. Until it's read, or when it can't be, sound is off.
// ctx: member() the signed-in member's id, or null when there's no app to play in; read() and save(p_on, p_kind), the two
// calls; changed() draws the controls again.
let ctx = null, mine = { who: null }, saving = 0, saves = 0;
const START = { on: false, kind: 'jazzy' };
export function sounds() {
  const who = ctx && ctx.member();
  return who && mine.who === who ? { on: mine.on, kind: mine.kind } : { ...START };
}
function keep(who, d) {
  const was = mine.who === who ? mine : START, now = { ...was, ...d };
  mine = { who, on: now.on === true, kind: SOUND_KINDS.includes(now.kind) ? now.kind : START.kind };
  ctx.changed();
}
export async function readSounds() {
  const who = ctx.member(), at = saves;
  if (!who || saving) return;
  const r = await ctx.read();
  if (r.state === 'answered' && r.data && saves === at && ctx.member() === who) keep(who, r.data);   // a press since then wins
}
// change: { on } or { kind }. Answers null once it's saved, else the error. Turning sound on plays one flourish.
export async function saveSounds(change) {
  const who = ctx.member();
  if (change.on) wake();   // inside the press, or a phone won't let it play after the save
  saves++; saving++;
  let r; try { r = await ctx.save(change.on ?? null, change.kind ?? null); } catch (error) { r = { error }; }
  saving--;
  if (r.error || !r.data) return r.error || new Error('no answer');
  if (!who || ctx.member() !== who) return null;
  keep(who, Object.fromEntries(Object.keys(change).map(k => [k, r.data[k]])));
  if (change.on) byItself(); else if (change.on === false) hush();
  return null;
}

// ---------- the Done and Save buttons ----------
function byItself() { const s = sounds(); if (s.on) hear(s.kind); }
let pressed = null, by = null;   // the Done or Save pressed last, until its save has worked or something else is pressed; and who pressed
const finishes = b => {
  if (!b.matches('button:not([aria-pressed]):not([role=tab]):not([aria-selected])')) return false;
  const words = b.textContent.trim(), n = words.match(/\d+/);
  return FINISH.some(k => t(k) === words) || !!n && FINISH_N.some(k => t(k, { count: n[0] }) === words);
};
const worked = () => { if (pressed) { pressed = null; if (by === ctx.member()) byItself(); } };
// Every message the app shows comes by here (flash)
export function said(msg, kind) {
  if (/\bbad\b/.test(kind || '')) pressed = null; else if (SAVED.some(k => t(k) === msg)) worked();
}
function onPress(e) {
  const b = e.target.closest && e.target.closest('button,a,summary,label,select,input[type=checkbox],input[type=radio]');
  if (!b) return;
  if (e.type === 'click' && finishes(b)) { pressed = b; by = ctx.member(); if (sounds().on) wake(); return; }
  const box = pressed && b.closest('dialog');
  if (!(box && !box.contains(pressed))) pressed = null;   // but not in a pop-up that a save asks something in
}
export function initSounds(c) {
  ctx = c;
  document.addEventListener('click', onPress, true);
  document.addEventListener('change', e => { if (e.target.matches('select')) onPress(e); }, true);
  // these two don't bubble; the form or pop-up they're fired on is the one the button is in
  document.addEventListener('saved', e => { if (pressed && e.target.contains(pressed) && e.detail !== 'then says') worked(); }, true);
  document.addEventListener('notsaved', e => { if (pressed && e.target.contains(pressed)) pressed = null; }, true);
}

// ---------- playing ----------
let ac = null, bus = null, asked = 0, rest = null;
const turn = {};
function restIn(ms) { clearTimeout(rest); rest = setTimeout(() => { try { ac.suspend().catch(() => {}); } catch (e) {} }, ms); }   // so an idle page leaves the speaker alone
// Only ever called from a press. Answers a promise of true once the browser lets it play
function wake() {
  try {
    const AC = window.AudioContext || window.webkitAudioContext;
    if (!AC) return Promise.resolve(false);
    ac = ac || new AC(); restIn(60000);
    return Promise.resolve(ac.resume()).then(() => ac.state === 'running', () => false);
  } catch (e) { return Promise.resolve(false); }
}
function hush() { asked++; try { if (bus) bus.gain.setTargetAtTime(0, ac.currentTime, 0.02); } catch (e) {} bus = null; }
export function hear(kind) {
  hush();
  const mineNow = asked, at = Date.now();
  wake().then(ok => {
    if (!ok || mineNow !== asked || Date.now() - at > 1000) return;   // too late to belong to the press
    const out = bus = ac.createGain(); out.connect(ac.destination);
    play(ac, out, ac.currentTime + 0.05, kind); restIn(4000);
  }).catch(() => {});
}
// Each kind has a few, and plays the next one each time
function play(ac, to, t0, kind) {
  const list = SOUNDS[kind] || SOUNDS.jazzy, n = turn[kind] = ((turn[kind] ?? -1) + 1) % list.length;
  list[n](ac, to, t0);
}
const gainTo = (ac, to, v) => { const g = ac.createGain(); g.gain.value = v; g.connect(to); return g; };

// The drawings' sounds (Settings_phone and Speaker), note for note. A horn: notes are [pitch, when, how long]
function horn(K) {
  return (ac, to, t0) => {
    const out = gainTo(ac, to, K.vol);
    if (K.echo) { const d = ac.createDelay(1), fb = ac.createGain(); d.delayTime.value = K.echo; fb.gain.value = 0.32; out.connect(d); d.connect(fb); fb.connect(d); fb.connect(to); }
    K.notes.forEach(([f, at, len]) => {
      const o = ac.createOscillator(), lp = ac.createBiquadFilter(), body = ac.createBiquadFilter(), g = ac.createGain(), v = ac.createOscillator(), vg = ac.createGain();
      const s = t0 + at, end = s + len;
      o.type = 'sawtooth'; o.frequency.setValueAtTime(f * K.scoop, s); o.frequency.exponentialRampToValueAtTime(f, s + K.slide);
      v.frequency.value = 5.5; vg.gain.setValueAtTime(0, s); vg.gain.linearRampToValueAtTime(len > 0.3 ? f * K.vib : 0, end); v.connect(vg); vg.connect(o.frequency);
      lp.type = 'lowpass'; lp.Q.value = 1; lp.frequency.setValueAtTime(K.dark, s); lp.frequency.linearRampToValueAtTime(K.bright, s + K.open);
      body.type = 'peaking'; body.frequency.value = 1100; body.gain.value = 8; body.Q.value = 1.2;
      g.gain.setValueAtTime(0.0001, s); g.gain.linearRampToValueAtTime(1, s + K.attack); g.gain.setValueAtTime(1, s + len * K.hold); g.gain.linearRampToValueAtTime(0.0001, end + K.tail);
      o.connect(lp); lp.connect(body); body.connect(g); g.connect(out);
      o.start(s); v.start(s); o.stop(end + K.tail + 0.02); v.stop(end + K.tail + 0.02);
    });
  };
}
const HORN = { dark: 800, open: 0.04, attack: 0.015, hold: 0.75, tail: 0.04, echo: 0 };
// Plucked and struck: a chord stab, chimes, a bass line
function tones(vol, score) {
  return (ac, to, t0) => {
    const out = gainTo(ac, to, vol);
    score((type, f, at, len, loud, from, dark, slide) => {
      const o = ac.createOscillator(), lp = ac.createBiquadFilter(), g = ac.createGain(), s = t0 + at;
      o.type = type; o.frequency.setValueAtTime(f * (slide || 1), s); o.frequency.exponentialRampToValueAtTime(f, s + 0.03);
      lp.type = 'lowpass'; lp.Q.value = 3; lp.frequency.setValueAtTime(from, s); lp.frequency.exponentialRampToValueAtTime(dark, s + len);
      g.gain.setValueAtTime(0.0001, s); g.gain.linearRampToValueAtTime(loud, s + 0.006); g.gain.exponentialRampToValueAtTime(0.001, s + len);
      o.connect(lp); lp.connect(g); g.connect(out); o.start(s); o.stop(s + len + 0.02);
    });
  };
}
// A guitar through a wah pedal
function wah(ac, to, t0) {
  const out = gainTo(ac, to, 1.3);
  const len = ac.sampleRate * 0.05 | 0, buf = ac.createBuffer(1, len, ac.sampleRate), d = buf.getChannelData(0);
  for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * (1 - i / len);
  const strum = (at, dur, from, dark) => {
    const bp = ac.createBiquadFilter(), g = ac.createGain(), s = t0 + at;
    bp.type = 'bandpass'; bp.Q.value = 4; bp.frequency.setValueAtTime(from, s); bp.frequency.exponentialRampToValueAtTime(dark, s + dur);
    g.gain.setValueAtTime(0.0001, s); g.gain.linearRampToValueAtTime(0.5, s + 0.005); g.gain.exponentialRampToValueAtTime(0.001, s + dur);
    bp.connect(g); g.connect(out);
    [293.66, 369.99, 440, 523.25].forEach((f, i) => { const o = ac.createOscillator(); o.type = 'sawtooth'; o.frequency.value = f; o.connect(bp); o.start(s + i * 0.004); o.stop(s + dur + 0.02); });
  };
  const scratch = (at, freq) => {
    const n = ac.createBufferSource(), bp = ac.createBiquadFilter(), g = ac.createGain();
    n.buffer = buf; bp.type = 'bandpass'; bp.Q.value = 2; bp.frequency.value = freq; g.gain.value = 0.7;
    n.connect(bp); bp.connect(g); g.connect(out); n.start(t0 + at);
  };
  scratch(0, 2200); scratch(0.11, 1400); strum(0.22, 0.2, 500, 2200); scratch(0.44, 1400);
  scratch(0.55, 2200); scratch(0.66, 1400); strum(0.77, 0.32, 2200, 500);
}
const SOUNDS = {
  '80s': [
    horn({ ...HORN, notes: [[440, 0, 0.16], [523.25, 0.16, 0.16], [659.25, 0.32, 0.85]], bright: 3600, scoop: 0.89, slide: 0.09, vib: 0.018, echo: 0.26, vol: 0.15 }),
    tones(0.42, tone => [[[261.63, 329.63, 392], 0, 0.16], [[261.63, 329.63, 392], 0.22, 0.12], [[293.66, 349.23, 440], 0.4, 0.16], [[349.23, 440, 523.25], 0.62, 0.8]]
      .forEach(([c, at, len]) => c.forEach(f => { tone('sawtooth', f, at, len, 0.2, 5200, 900); tone('sawtooth', f * 1.007, at, len, 0.2, 5200, 900); })))],
  jazzy: [
    horn({ ...HORN, notes: [[293.66, 0, 0.13], [349.23, 0.15, 0.08], [440, 0.24, 0.13], [523.25, 0.39, 0.08], [493.88, 0.48, 0.13], [415.3, 0.63, 0.08], [440, 0.72, 0.4]], bright: 2300, scoop: 0.97, slide: 0.03, vib: 0.01, vol: 0.17 }),
    tones(0.55, tone => [[587.33, 0], [698.46, 0.15], [880, 0.24], [1046.5, 0.39], [987.77, 0.48], [830.61, 0.63], [880, 0.72]]
      .forEach(([f, at], i) => { const len = i === 6 ? 1 : 0.4; tone('sine', f, at, len, 0.45, 6000, 6000); tone('sine', f * 4, at, len / 4, 0.12, 9000, 9000); })),
    horn({ notes: [[293.66, 0, 0.1], [349.23, 0.1, 0.1], [392, 0.2, 0.1], [440, 0.3, 0.1], [523.25, 0.4, 0.42]], dark: 900, bright: 2600, open: 0.05, attack: 0.02, hold: 0.7, tail: 0.06, scoop: 0.96, slide: 0.04, vib: 0.012, echo: 0, vol: 0.16 })],
  funky: [
    wah,
    tones(0.5, tone => [[73.42, 0, 0.16], [146.83, 0.17, 0.07], [73.42, 0.33, 0.1], [87.31, 0.44, 0.12], [98, 0.6, 0.1], [146.83, 0.72, 0.07], [73.42, 0.83, 0.3]]
      .forEach(([f, at, len]) => { tone('sawtooth', f, at, len, 0.6, 3200, 250, 1.04); tone('square', f * 2, at, len / 2, 0.16, 4000, 600); }))],
};
