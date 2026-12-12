"""Where the screen tests find Chromium. On the Linux test machines that's the system
Chrome at /usr/bin/google-chrome; anywhere else (Tim's Mac) Playwright's own Chromium,
from `python3 -m playwright install chromium`. Usage: p.chromium.launch(**CHROME)

Importing this also makes every `page.wait_for_timeout(ms)` in the screen tests wait for
the page itself, not just the clock (ticket 24): after the old fixed wait it carries on
waiting while the page is still busy, so a slow or shared machine (GitHub's runners, or
the Mac running two checks at once) gets the time it needs. See settle() below."""
import os
# The local test server's port: FS_TEST_PORT if set (so parallel worktrees each test
# their own files), else 8791. check.sh starts the server on the same port.
PORT = os.environ.get('FS_TEST_PORT') or '8791'
BASE = 'http://localhost:' + PORT
CHROME = {'executable_path': '/usr/bin/google-chrome'} if os.path.exists('/usr/bin/google-chrome') else {}

# --- Waiting for the page, not the clock ---------------------------------------------------
# A page is busy while any of these is true:
#  - a request it made (a file, the words, a picture) hasn't answered, counting both the browser's
#    own requests and the app's fetch() calls
#  - a short timer is pending: a search box's pause before it searches (150 to 300 ms), a list
#    closing on blur, a focus moved on the next tick. Only timers of SHORT_TIMER ms or less
#    count, so a toast's 3.5 s, a retry's back-off, a "Saved" flash or the stub's window.__slow
#    never hold a test up (tests look at those states on purpose)
#  - the page changed (any DOM change) in the last QUIET ms, so a render still under way finishes
# settle() waits the test's own milliseconds first, as before (so nothing a test means to see
# mid-way is skipped), then up to CAP_MIN or the same milliseconds again, whichever is longer,
# for the page to go quiet. A page that never goes quiet just ends the wait, as before.
# Loading the app itself gets longer, up to LOAD_CAP: while the page is still being read, or a
# script or the page itself is still downloading (a reload, Try again, a screen's file loaded
# late), there's nothing mid-way for a test to look at yet. A reload during the wait is followed
# into the new page. On a slow machine every routed file of a reload adds up (ticket 24: GitHub).
# While a test holds the fake database's answer back on purpose (window.__rpcSlow or window.__slow
# in tools/stub-supabase.js) it is watching the page mid-way, so the wait is the clock only, as before;
# waiting on would let the held answer arrive and close the window the test is looking through.
# FS_WAIT_LOG=1 prints each wait that ran out of time, to find a test that needs a better wait.
QUIET, SHORT_TIMER, CAP_MIN, LOAD_CAP = 100, 300, 1000, 15000
_TRACK = r"""(() => {
  if (window.__fsQuiet) return;
  const t = window.__fsQuiet = { last: performance.now(), fetches: 0, timers: new Set() };
  const touch = () => { t.last = performance.now(); };
  const watch = () => { try { new MutationObserver(touch).observe(document,
    { subtree: true, childList: true, attributes: true, characterData: true }); } catch (e) {} };
  if (document.documentElement) watch(); else document.addEventListener('readystatechange', watch, { once: true });
  const st = window.setTimeout, ct = window.clearTimeout, f = window.fetch;
  window.setTimeout = function (fn, ms, ...args) {
    if (!((+ms || 0) <= %d) || typeof fn !== 'function') return st.call(this, fn, ms, ...args);
    const id = st.call(this, function () { t.timers.delete(id); touch(); return fn.apply(this, args); }, ms);
    t.timers.add(id); return id;
  };
  window.clearTimeout = function (id) { t.timers.delete(id); return ct.call(this, id); };
  if (f) window.fetch = function () {
    t.fetches++; touch();
    const p = f.apply(this, arguments), done = () => { t.fetches--; touch(); };
    p.then(done, done); return p;
  };
})()""" % SHORT_TIMER
_STATE = """q => { const t = window.__fsQuiet;
  const held = o => !!o && Object.values(o).some(ms => +ms > 0);
  if (held(window.__rpcSlow) || held(window.__slow)) return 'held';   // the test is watching a slowed reply: clock only
  if (document.readyState === 'loading') return 'loading';
  return t && t.fetches <= 0 && t.timers.size === 0 && performance.now() - t.last >= q ? 'quiet' : 'busy'; }"""

try:
    from playwright.sync_api import Page, Browser, BrowserContext, Error as _PWError
    _sleep = Page.wait_for_timeout

    import time as _time
    _APP_FILES = ('document', 'script')

    def _watch(page):
        """Keeps page._fs_net: the requests the page has made that haven't finished or failed."""
        if getattr(page, '_fs_net', None) is not None: return
        net = page._fs_net = set()
        page.on('request', lambda r: net.add(r))
        page.on('requestfinished', lambda r: net.discard(r))
        page.on('requestfailed', lambda r: net.discard(r))

    def settle(page, timeout):
        """page.wait_for_timeout(timeout), then wait for the page to be quiet (see above)."""
        _watch(page)
        try: page.evaluate(_TRACK)        # normally already there, from the init script below
        except _PWError: pass             # mid-navigation: the new page gets it from the init script
        _sleep(page, timeout)
        start, cap = _time.monotonic(), max(CAP_MIN, float(timeout)) / 1000
        while True:
            if page.is_closed(): return
            try: state = page.evaluate(_STATE, QUIET)
            except _PWError: state = 'loading'          # between one page and the next (a reload)
            if state == 'held': return
            net = list(page._fs_net)
            if state == 'quiet' and not net: return
            loading = state == 'loading' or any(r.resource_type in _APP_FILES for r in net)
            took = _time.monotonic() - start
            if took >= (LOAD_CAP / 1000 if loading else cap):
                if os.environ.get('FS_WAIT_LOG'):
                    print('[wait] page still %s after %d+%d ms on %s (%d requests open)' % (state, timeout, took * 1000, page.url, len(net)))
                return
            _sleep(page, 50)

    def _new_context(self, *a, **k):
        ctx = _orig_context(self, *a, **k); ctx.add_init_script(_TRACK); ctx.on('page', _watch); return ctx

    def _new_page(self, *a, **k):
        pg = _orig_page(self, *a, **k); pg.add_init_script(_TRACK); _watch(pg); return pg

    # Closing a page or context while one of the test's own route handlers is still fetching (say a file
    # the app imports late, on a slow machine) makes that handler fail, and Playwright raises the failure
    # at the test's next call, often the next new_context. Dropping the routes first lets the requests
    # still in flight end quietly; nothing the test checks is lost, since the page is going anyway.
    def _closing(orig):
        def close(self, *a, **k):
            try: self.unroute_all(behavior='ignoreErrors')
            except _PWError: pass
            return orig(self, *a, **k)
        return close

    _orig_context, _orig_page = Browser.new_context, Browser.new_page
    if not getattr(Page.wait_for_timeout, '_fs', False):
        Page.wait_for_timeout = settle; settle._fs = True
        Browser.new_context, Browser.new_page = _new_context, _new_page
        BrowserContext.close, Page.close = _closing(BrowserContext.close), _closing(Page.close)
except ImportError:          # tools that import BASE without Playwright installed
    pass
