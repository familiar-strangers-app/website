// The doors a signed-out visitor came through, noted by the app's public pages (ticket 45). The website's track.js
// keeps them in the browser from the links that reach the website: the list of every door (localStorage fs_doors) and
// the first touch with the latest card, share, event or News wire (fs_first_touch, which fills the join form's src_*
// columns, the sign-up's single credit). A card, share, event or News wire claim page opened in the app does here what
// track.js would do had the visitor arrived at the join form through that page's own Join link (noteJoinLink), so a
// visitor who joins by any route (Sign in to connect, then Join; the home page days later) is credited the same. A business
// page has no single credit: it adds its door to the list only (noteDoor). Nothing leaves the browser until the join
// form is sent. Callers note only when nobody is signed in. Storage blocked: nothing is noted, nothing breaks.
// Both records are forgotten 60 days after they were last noted, as in track.js (review-fixes 63; new-look 121 part 4).
// Keep in step with docs/track.js: tools/doors_check.py compares what the form sends both ways.
const KEY = 'fs_doors';
const MAX_AGE = 60 * 864e5;
const FIELDS = ['k', 't', 'e', 'g', 'i', 'ws', 'wp', 'b'];
const ID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// One door on the list (track.js's rules): one 60 days old is dropped first; at most 20, the
// oldest going to make room; an arrival the same as the last row isn't added twice but starts its 60 days again
export function noteDoor(door) {
  try {
    const d = {};
    for (const f of FIELDS) if (door && door[f]) d[f] = String(door[f]);
    if (d.i) d.i = d.i.replace(/^@/, '').slice(0, 60);
    if (d.b && !/^[A-Za-z0-9_.-]{1,60}$/.test(d.b)) delete d.b;   // the shape the database reads; anything else isn't a door
    if (!Object.keys(d).length) return;
    let list = JSON.parse(localStorage.getItem(KEY) || '[]');
    if (!Array.isArray(list)) list = [];
    const now = Date.now(), nowIso = new Date(now).toISOString();
    let changed = false;
    list = list.filter(x => {
      if (!x || typeof x !== 'object') return true;   // not a door: left for the database to skip, as before
      const t = typeof x.at === 'string' ? Date.parse(x.at) : NaN;
      if (isNaN(t) || t > now) { x.at = nowIso; changed = true; return true; }
      if (now - t >= MAX_AGE) { changed = true; return false; }
      return true;
    });
    const last = list[list.length - 1];
    if (last && typeof last === 'object' && FIELDS.every(f => last[f] === d[f])) {
      last.at = nowIso; changed = true;
    } else {
      d.at = nowIso;
      list.push(d);
      list = list.slice(-20);
      changed = true;
    }
    if (changed) localStorage.setItem(KEY, JSON.stringify(list));
  } catch (e) {}
}

// What track.js does on join.html reached through this Join link (href, relative to this page): the first touch,
// then the door. The landing is the join form's address, as the link would have made it; the referrer this page.
export function noteJoinLink(href) {
  let q;
  try { const u = new URL(href, location.href); q = u.searchParams; firstTouch(q, (u.pathname + u.search).slice(0, 500)); } catch (e) { return; }
  const door = {};
  if (ID.test(q.get('k') || '')) {
    door.k = q.get('k');
    if (/^[a-z0-9]{8,16}$/.test(q.get('t') || '')) door.t = q.get('t');
  }
  if (ID.test(q.get('e') || '')) {
    door.e = q.get('e');
    if (ID.test(q.get('g') || '')) door.g = q.get('g');
  }
  const inv = (q.get('i') || '').replace(/^@/, '').slice(0, 60);
  if (inv) door.i = inv;
  if (ID.test(q.get('ws') || '')) {
    door.ws = q.get('ws');
    if (ID.test(q.get('wp') || '')) door.wp = q.get('wp');
  }
  noteDoor(door);
}

// track.js's first touch, line for line: made once (first wins), the latest card, event or invite wins, and
// the latest News wire; 60 days on, who brought them in is forgotten and the first visit kept
function firstTouch(params, landing) {
  try {
    const KEY1 = 'fs_first_touch';
    const utm = {};
    ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'utm_term'].forEach(k => { const v = params.get(k); if (v) utm[k] = v.slice(0, 200); });
    const src = params.get('src'), invite = (params.get('i') || '').trim().replace(/^@/, '').trim().slice(0, 60);
    const nav = performance.getEntriesByType ? performance.getEntriesByType('navigation')[0] : null;
    // an old page reloaded, or gone back to: its invite is on the list of doors already
    let again = !!nav && (nav.type === 'reload' || nav.type === 'back_forward');
    try { again = again && JSON.parse(localStorage.getItem(KEY) || '[]').some(d => !!d && d.i === invite); } catch (e) { again = false; }
    const card = ID.test(params.get('k') || '') ? params.get('k') : null;
    const tag = /^[a-z0-9]{8,16}$/.test(params.get('t') || '') ? params.get('t') : null;
    const ev = ID.test(params.get('e') || '') ? params.get('e') : null;
    const gi = ev && ID.test(params.get('g') || '') ? params.get('g') : null;
    const ws = ID.test(params.get('ws') || '') ? params.get('ws') : null;
    const wp = ws && ID.test(params.get('wp') || '') ? params.get('wp') : null;
    const now = Date.now(), nowIso = new Date(now).toISOString();
    let stored = JSON.parse(localStorage.getItem(KEY1) || 'null');
    let save = false;
    if (!stored) {
      stored = { source: src || utm.utm_source || null, landing, referrer: location.href.slice(0, 500), utm, invite: invite || null, at: nowIso };
      save = true;
    } else {
      const t = typeof stored.at === 'string' ? Date.parse(stored.at) : NaN;
      if (isNaN(t) || t > now) {
        stored.at = nowIso; save = true;
      } else if (now - t >= MAX_AGE) {
        for (const f of ['card', 'tag', 'event', 'guest_invite', 'invite', 'wire_sender', 'wire_promo']) stored[f] = null;
        stored.at = nowIso; save = true;
      }
    }
    // The last link used gets the credit: an invite on its own takes the place of a card or event before it. An old page
    // opened again isn't a link used.
    if (invite && (card || ev || !again)) {
      stored.invite = invite;
      if (!card && !ev) stored.card = stored.tag = stored.event = stored.guest_invite = null;
      save = true;
    }
    if (card || ev) {
      stored.card = card; stored.tag = card ? tag : null; stored.event = ev; stored.guest_invite = gi;
      save = true;
    }
    if (ws) {
      stored.wire_sender = ws; stored.wire_promo = wp;
      save = true;
    }
    if (card || ev || ws || invite) { stored.at = nowIso; save = true; }   // the link reopened starts a fresh 60 days
    if (save) localStorage.setItem(KEY1, JSON.stringify(stored));
  } catch (e) {}
}
