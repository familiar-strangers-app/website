// First-party attribution. No cookies, no third-party trackers.
// On a visitor's FIRST visit, remember where they came from, in their own
// browser only. The join form sends it along with their signup.
(function () {
  var KEY = 'fs_first_touch';
  // A noted door is forgotten 60 days after it was last noted, so a browser that changes hands doesn't credit the next
  // person to join to a card they never opened (review-fixes 63). Both records lapse: with no door on the list the
  // database rebuilds one from the first touch's card, event, invite and News wire. A record with no time, or a time in
  // the future, is stamped with now and counted from there.
  var MAX_AGE = 60 * 864e5;
  var now = Date.now(), nowIso = new Date(now).toISOString();
  try {
    var params = new URLSearchParams(window.location.search);
    var utm = {};
    ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'utm_term'].forEach(function (k) {
      var v = params.get(k);
      if (v) utm[k] = v.slice(0, 200);
    });
    var src = params.get('src');       // set by /go/<name>/ short links
    // personal invite code, e.g. ?i=tim: no @, and no longer than the database takes
    var invite = (params.get('i') || '').trim().replace(/^@/, '').trim().slice(0, 60);
    var nav = performance.getEntriesByType ? performance.getEntriesByType('navigation')[0] : null;
    // an old page reloaded, or gone back to: its invite is on the list of doors already
    var again = !!nav && (nav.type === 'reload' || nav.type === 'back_forward');
    try { again = again && JSON.parse(localStorage.getItem('fs_doors') || '[]').some(function (d) { return !!d && d.i === invite; }); } catch (e) { again = false; }
    // The card, share, event or invite a visitor arrived from. The latest one wins, since that's the one that
    // led to the sign-up. The database checks them and works out who brought the person in.
    var uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    var card = uuid.test(params.get('k') || '') ? params.get('k') : null;
    var tag = /^[a-z0-9]{8,16}$/.test(params.get('t') || '') ? params.get('t') : null;
    var ev = uuid.test(params.get('e') || '') ? params.get('e') : null;
    // An email invite to someone not on the app (event.html?g=): the database turns it into who invited them.
    var gi = ev && uuid.test(params.get('g') || '') ? params.get('g') : null;
    // The News wire: the sender and promo a visitor came from (the claim page's "Create your profile" link).
    var ws = uuid.test(params.get('ws') || '') ? params.get('ws') : null;
    var wp = ws && uuid.test(params.get('wp') || '') ? params.get('wp') : null;

    var stored = JSON.parse(localStorage.getItem(KEY) || 'null');
    var save = false;
    if (!stored) {
      stored = {
        source: src || utm.utm_source || null,
        landing: (window.location.pathname + window.location.search).slice(0, 500),
        referrer: document.referrer ? document.referrer.slice(0, 500) : null,
        utm: utm,
        invite: invite || null,
        at: nowIso
      };
      save = true;
    } else {
      // 60 days on, who brought them in is forgotten; where the first visit came from (source, landing, referrer,
      // utm) is kept, since it names no one
      var t = typeof stored.at === 'string' ? Date.parse(stored.at) : NaN;
      if (isNaN(t) || t > now) {
        stored.at = nowIso; save = true;
      } else if (now - t >= MAX_AGE) {
        ['card', 'tag', 'event', 'guest_invite', 'invite', 'wire_sender', 'wire_promo'].forEach(function (f) { stored[f] = null; });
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
    // the link reopened starts a fresh 60 days
    if (card || ev || ws || invite) { stored.at = nowIso; save = true; }
    if (save) localStorage.setItem(KEY, JSON.stringify(stored));
    window.FS_FIRST_TOUCH = stored;
  } catch (e) {
    window.FS_FIRST_TOUCH = null; // storage blocked: the form still works
  }
  // Every door, in the order they came: a card or share, an event (and its guest invite), a personal invite, the
  // News wire. An earlier door is never overwritten; one 60 days old is dropped; at most 20 are kept, the oldest going
  // to make room, and an arrival the same as the last one isn't added twice but starts its 60 days again. The join
  // form sends the list; the database works out who each one credits.
  try {
    var DOORS = 'fs_doors';
    var q = new URLSearchParams(window.location.search);
    var id = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
    var door = {};
    if (id.test(q.get('k') || '')) {
      door.k = q.get('k');
      if (/^[a-z0-9]{8,16}$/.test(q.get('t') || '')) door.t = q.get('t');
    }
    if (id.test(q.get('e') || '')) {
      door.e = q.get('e');
      if (id.test(q.get('g') || '')) door.g = q.get('g');
    }
    var inv = (q.get('i') || '').replace(/^@/, '').slice(0, 60);
    if (inv) door.i = inv;
    if (id.test(q.get('ws') || '')) {
      door.ws = q.get('ws');
      if (id.test(q.get('wp') || '')) door.wp = q.get('wp');
    }
    var doors = JSON.parse(localStorage.getItem(DOORS) || '[]');
    if (!Array.isArray(doors)) doors = [];
    var same = function (a, b) {
      return !!a && !!b && ['k', 't', 'e', 'g', 'i', 'ws', 'wp', 'b'].every(function (f) { return a[f] === b[f]; });
    };
    var changed = false;
    doors = doors.filter(function (d) {
      if (!d || typeof d !== 'object') return true;   // not a door: left for the database to skip, as before
      var t = typeof d.at === 'string' ? Date.parse(d.at) : NaN;
      if (isNaN(t) || t > now) { d.at = nowIso; changed = true; return true; }
      if (now - t >= MAX_AGE) { changed = true; return false; }
      return true;
    });
    var last = doors[doors.length - 1];
    if (Object.keys(door).length) {
      if (same(last, door)) {
        last.at = nowIso; changed = true;
      } else {
        door.at = nowIso;
        doors.push(door);
        doors = doors.slice(-20);
        changed = true;
      }
    }
    if (changed) localStorage.setItem(DOORS, JSON.stringify(doors));
    window.FS_DOORS = doors;
  } catch (e) {
    window.FS_DOORS = []; // storage blocked: the form sends what it always did
  }
})();
