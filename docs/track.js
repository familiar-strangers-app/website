// First-party attribution. No cookies, no third-party trackers.
// On a visitor's FIRST visit, remember where they came from, in their own
// browser only. The join form sends it along with their signup.
(function () {
  var KEY = 'fs_first_touch';
  try {
    var params = new URLSearchParams(window.location.search);
    var utm = {};
    ['utm_source', 'utm_medium', 'utm_campaign', 'utm_content', 'utm_term'].forEach(function (k) {
      var v = params.get(k);
      if (v) utm[k] = v.slice(0, 200);
    });
    var src = params.get('src');       // set by /go/<name>/ short links
    var invite = params.get('i');      // personal invite code, e.g. ?i=tim
    // The card, share and event a visitor arrived from. The latest one wins, since that's the one that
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
    if (!stored) {
      stored = {
        source: src || utm.utm_source || null,
        landing: (window.location.pathname + window.location.search).slice(0, 500),
        referrer: document.referrer ? document.referrer.slice(0, 500) : null,
        utm: utm,
        invite: invite || null
      };
      localStorage.setItem(KEY, JSON.stringify(stored));
    } else if (invite && !stored.invite) {
      stored.invite = invite;
      localStorage.setItem(KEY, JSON.stringify(stored));
    }
    if (card || ev) {
      stored.card = card; stored.tag = card ? tag : null; stored.event = ev; stored.guest_invite = gi;
      localStorage.setItem(KEY, JSON.stringify(stored));
    }
    if (ws) {
      stored.wire_sender = ws; stored.wire_promo = wp;
      localStorage.setItem(KEY, JSON.stringify(stored));
    }
    window.FS_FIRST_TOUCH = stored;
  } catch (e) {
    window.FS_FIRST_TOUCH = null; // storage blocked: the form still works
  }
})();
