"""A pretend audio player for the screen tests (new-look 104 part 3): sounds_check.py, and the tests of the screens whose
Done or Save it has to hear. In the page before the first press; for sound to be on, give the mock sounds=ON."""
# What it plays goes in __played: one entry a sound, its notes as "type:pitch". __audio is how the browser behaves.
FAKE = """(() => { window.__played = []; window.__made = 0; const mode = window.__audio || 'ok';
  if (mode === 'none') { delete window.AudioContext; delete window.webkitAudioContext; return; }
  const param = () => { const p = { value: 0, first: null }; for (const k of ['setValueAtTime', 'linearRampToValueAtTime', 'exponentialRampToValueAtTime', 'setTargetAtTime']) p[k] = v => { p.first = p.first ?? v; return p; }; return p; };
  const node = o => ({ connect() {}, ...o });
  window.AudioContext = window.webkitAudioContext = class {
    constructor() { window.__made++; window.__presses = window.__pressed; if (mode === 'throws') throw new Error('no audio'); this.state = 'suspended'; this.sampleRate = 8000; this.currentTime = 0; this.destination = { out: true }; }
    resume() { if (mode === 'refuses') return Promise.reject(new Error('refused')); if (mode === 'stalls') return new Promise(() => {}); if (mode === 'stays') return Promise.resolve(); this.state = 'running'; return Promise.resolve(); }
    suspend() { this.state = 'suspended'; return Promise.resolve(); }
    createGain() { return node({ gain: param(), connect(to) { if (to && to.out) window.__played.push([]); } }); }
    createOscillator() { const f = param(), n = node({ type: 'sine', frequency: f, start() { window.__played.at(-1).push(n.type + ':' + (f.first ?? f.value)); }, stop() {} }); return n; }
    createBiquadFilter() { return node({ frequency: param(), Q: param(), gain: param() }); }
    createDelay() { return node({ delayTime: param() }); }
    createBuffer(c, n) { return { getChannelData: () => new Float32Array(n) }; }
    createBufferSource() { return node({ start() { window.__played.at(-1).push('noise'); } }); }
  }; })();
  addEventListener('click', () => { window.__pressed = (window.__pressed || 0) + 1; }, true);"""
ON = {'on': True, 'kind': 'jazzy'}   # mock['sounds'] = {member id: ON}
PLAYED = '(window.__played || []).length'
