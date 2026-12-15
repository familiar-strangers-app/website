#!/bin/sh
# Runs every screen check against a fresh local server. Usage: sh tools/check.sh
cd "$(dirname "$0")/.."
# Test pictures used by media_check.py; made fresh so a new machine has them.
mkdir -p /tmp/k && python3 -c "
from PIL import Image
Image.new('RGB', (1600, 900), (240, 160, 200)).save('/tmp/k/wide.jpg')
Image.new('RGB', (900, 1200), (30, 30, 30)).save('/tmp/k/poster.jpg')
Image.new('RGBA', (400, 200), (0, 0, 0, 255)).save('/tmp/k/logo.png')"
# FS_TEST_PORT picks the port (default 8791), so worktrees can run checks side by side;
# the tests read the same variable through tools/chrome.py.
FS_TEST_PORT=${FS_TEST_PORT:-8791}; export FS_TEST_PORT
# exec, so $SERVER is the server itself and not a shell around it; stop runs on every way out
# (clean end, a failing check, Ctrl-C) and stops only the server this run started.
(cd docs && exec python3 -m http.server "$FS_TEST_PORT" >/dev/null 2>&1) & SERVER=$!
OUT=; RUNNER=
stop() {
  # the checks still running, then the runner, then the server; each by the id this run was given
  [ -n "$RUNNER" ] && { pkill -P "$RUNNER" 2>/dev/null; kill "$RUNNER" 2>/dev/null; }
  kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; [ -n "$OUT" ] && rm -rf "$OUT"
}
trap stop EXIT
trap 'exit 130' INT TERM HUP
sleep 1
# Runs JOBS checks at once (default 3; JOBS=1 runs them one by one, as before).
# Each check's output goes to its own file, then everything prints in the usual order.
OUT=$(mktemp -d)
i=0
# The list of checks is tools/checks.txt, one per line, so two branches adding a check don't collide.
grep -v '^#' tools/checks.txt | grep . | while IFS= read -r c; do i=$((i+1)); echo "$i|$c"; done > "$OUT/list"
cut -d'|' -f1,2 "$OUT/list" | tr '|' '\0' | tr '\n' '\0' | xargs -0 -n 2 -P "${JOBS:-3}" sh -c 'exec python3 tools/$1 > "'"$OUT"'/$0.log" 2>&1' & RUNNER=$!
# waited for in the background, so a signal stops the run at once and not after the checks end
wait "$RUNNER"; RUNNER=
fail=0
while IFS='|' read -r n c; do
  out=$(cat "$OUT/$n.log"); last=$(echo "$out" | tail -1)
  echo "$c: $last"
  [ "$last" = "errors: []" ] || [ "$last" = "PASS []" ] || { fail=1; echo "$out" | tail -15; }
done < "$OUT/list"
# the emails themselves: rendered in every language, nothing sent
out=$(node --experimental-strip-types --no-warnings tools/emails_check.mjs 2>&1); last=$(echo "$out" | tail -1)
echo "emails_check.mjs: $last"
[ "$last" = "errors: []" ] || { fail=1; echo "$out" | tail -15; }
# the emails and reminders runs with a fake database and a fake Resend: failed sends, keys, results, nothing sent
out=$(node --experimental-strip-types --no-warnings tools/emails_run_check.mjs 2>&1); last=$(echo "$out" | tail -1)
echo "emails_run_check.mjs: $last"
[ "$last" = "errors: []" ] || { fail=1; echo "$out" | grep -v '^ok' | tail -15; }
# the News wire pipeline on the hostile test emails: nothing fetched or saved
out=$(node --experimental-strip-types --no-warnings tools/wire_pipeline_check.mjs 2>&1); last=$(echo "$out" | tail -1)
echo "wire_pipeline_check.mjs: $last"
[ "$last" = "errors: []" ] || { fail=1; echo "$out" | grep -v '^ok' | tail -15; }
exit $fail
