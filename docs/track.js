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
    window.FS_FIRST_TOUCH = stored;
  } catch (e) {
    window.FS_FIRST_TOUCH = null; // storage blocked: the form still works
  }
})();
