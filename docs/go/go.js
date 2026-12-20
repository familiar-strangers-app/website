// A short campaign link, go/<name>/index.html: <script src="../go.js" data-source="<name>"></script> records the
// source and sends the visitor on to the join page, keeping any query string. Moved here from each page's inline script
// as it was (review-fixes 37), since the page's policy runs no inline script.
(function () {
  var me = document.currentScript, SOURCE = me && me.getAttribute('data-source');
  if (!SOURCE) return;
  window.location.replace('../../join.html?src=' + encodeURIComponent(SOURCE) + window.location.search.replace(/^\?/, '&'));
})();
