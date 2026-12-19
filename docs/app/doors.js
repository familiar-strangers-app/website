// The doors a signed-out visitor came through, noted by the app's public pages (ticket 45). The website's track.js
// keeps the list (localStorage fs_doors) from the links that reach the website; a card, a share, an event, a News wire
// claim page or a business page opened in the app adds its door here, the row its own Join link would add, so a
// visitor who signs up by any route (Sign in to add, then Join; the home page days later) still sends it. Same rules
// as track.js: at most 20, an arrival the same as the last row isn't added twice, nothing leaves the browser until the
// join form is sent. Callers note only when nobody is signed in. Storage blocked: nothing is noted, nothing breaks.
const KEY = 'fs_doors';
const FIELDS = ['k', 't', 'e', 'g', 'i', 'ws', 'wp', 'b'];

export function noteDoor(door) {
  try {
    const d = {};
    for (const f of FIELDS) if (door && door[f]) d[f] = String(door[f]);
    if (d.i) d.i = d.i.replace(/^@/, '').slice(0, 60);
    if (d.b && !/^[A-Za-z0-9_.-]{1,60}$/.test(d.b)) delete d.b;   // the shape the database reads; anything else isn't a door
    if (!Object.keys(d).length) return;
    let list = JSON.parse(localStorage.getItem(KEY) || '[]');
    if (!Array.isArray(list)) list = [];
    const last = list[list.length - 1];
    if (list.length >= 20 || (last && FIELDS.every(f => last[f] === d[f]))) return;
    d.at = new Date().toISOString();
    list.push(d);
    localStorage.setItem(KEY, JSON.stringify(list));
  } catch (e) {}
}
