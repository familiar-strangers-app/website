// A scanned card always opens (CLAUDE.md rule 1), whatever happens to the app's own files. At a card's address
// (#/scan/<handle>/<code>/<face or ->/<tag or ->), if a script fails to load, or no card is on screen after 8 seconds,
// the card page takes over and draws it itself; stay=1 keeps it there, so the two pages never send it back and forth.
// A plain script, before app.js in index.html: it uses nothing of the app's, and must stay that way.
(function () {
  var timer;
  function go() {
    var a = location.hash.replace(/^#\/?/, '').split('/'), given = function (x) { return x && x !== '-'; };
    if (a[0] !== 'scan' || !a[2] || document.querySelector('.scancard')) return;
    location.replace('card.html?h=' + a[1] + '&k=' + a[2] + (given(a[3]) ? '&f=' + a[3] : '') + (given(a[4]) ? '&t=' + a[4] : '') + '&stay=1');
  }
  function watch() { clearTimeout(timer); timer = setTimeout(go, 8000); }
  addEventListener('hashchange', watch);
  addEventListener('error', function (e) { if (e.target && e.target.tagName === 'SCRIPT') go(); }, true);
  watch();
})();
