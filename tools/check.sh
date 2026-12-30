#!/bin/sh
# Runs every screen check against a fresh local server. Usage: sh tools/check.sh [quick]
# quick (working-notes 10) runs only the checks that need no browser and no server, then the email and wire checks:
# no server, no test pictures, in seconds. A check needs the browser when its code uses sync_playwright or imports
# chrome.py (where the server's address comes from); tools/opens_browser.py reads that from the file itself, the one
# rule check_quick_check.py reads too, so a new check needs no mark. In quick mode the caller's FS_TEST_PORT is never
# used: the checks get a free port with nothing served on it, so one that reaches the server without chrome.py fails
# on a refused connection instead of passing against some other server. JOBS works in both.
case "$#:$1" in
  0:) MODE=full;;
  1:quick) MODE=quick;;
  *) echo "usage: sh tools/check.sh [quick]" >&2; exit 2;;
esac
# FS_SHARD=2/5 runs the second of five parts, so GitHub can run the parts side by side (pr-check.yml). Every fifth
# line of the list goes to a part, counted from its number, and the email and wire checks to part 1, so the parts
# together are exactly the whole run. Unset or empty: everything. Anything else that isn't a part is refused, since a
# part that ran nothing would look like a pass.
PART=1; PARTS=1
if [ -n "$FS_SHARD" ]; then
  PART=${FS_SHARD%%/*}; PARTS=${FS_SHARD#*/}
  case "$PART/$PARTS" in "$FS_SHARD") ;; *) PART=x;; esac
  case "$PART" in ''|0*|*[!0-9]*) PART=0;; esac
  case "$PARTS" in ''|0*|*[!0-9]*) PARTS=0;; esac
  { [ "$PART" -ge 1 ] && [ "$PART" -le "$PARTS" ]; } || { echo "check.sh: FS_SHARD must be a part, like 2/5, got '$FS_SHARD'" >&2; exit 2; }
fi
cd "$(dirname "$0")/.."
# Test pictures used by media_check.py; made fresh so a new machine has them.
[ "$MODE" = quick ] || { mkdir -p /tmp/k && python3 -c "
from PIL import Image
Image.new('RGB', (1600, 900), (240, 160, 200)).save('/tmp/k/wide.jpg')
Image.new('RGB', (900, 1200), (30, 30, 30)).save('/tmp/k/poster.jpg')
Image.new('RGBA', (400, 200), (0, 0, 0, 255)).save('/tmp/k/logo.png')"; }
# FS_TEST_PORT names the port, so worktrees can run checks side by side; the tests read the same variable
# through tools/chrome.py. A port named that way is used or refused: one something is already listening on is
# refused (as run_checks.sh does), since the tests would load the app from whatever folder that server has,
# another checkout's maybe, and pass without testing this one.
# Left unset, the run takes 8791 or, when that's taken, a port of its own (see below), and says which.
OUT=; RUNNER=; SERVER=
stop() {
  # the checks still running, then the runner, then the server; each by the id this run was given
  [ -n "$RUNNER" ] && { pkill -P "$RUNNER" 2>/dev/null; kill "$RUNNER" 2>/dev/null; }
  [ -n "$SERVER" ] && { kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; }
  [ -n "$OUT" ] && rm -rf "$OUT"
}
# stop runs on every way out (clean end, a failing check, Ctrl-C) and stops only what this run started.
trap stop EXIT
trap 'exit 130' INT TERM HUP
# exec, so $SERVER is the server itself and not a shell around it.
serve() { (cd docs && exec python3 -m http.server "$1" >/dev/null 2>&1) & SERVER=$!; }
# Python's server sets SO_REUSEADDR and listens on every address, so on macOS it can come up beside another
# server that holds the port on 127.0.0.1 only, and localhost then reaches either. So a server that stayed up
# isn't proof: wait (a second at most, usually a fraction) until ours is listening, then it must be the only one.
# Without lsof, all that can be checked is that it stayed up.
owned() {
  command -v lsof >/dev/null 2>&1 || { sleep 1; kill -0 "$SERVER" 2>/dev/null; return; }
  n=0
  while [ $n -lt 20 ]; do
    kill -0 "$SERVER" 2>/dev/null || return 1
    pids=$(lsof -nP -iTCP:"$1" -sTCP:LISTEN -t 2>/dev/null | sort -u | tr '\n' ' ')
    case " $pids" in *" $SERVER "*) [ "$pids" = "$SERVER " ]; return;; esac
    sleep 0.05; n=$((n+1))
  done
  return 1
}
if [ "$MODE" = quick ]; then
  # no server: a port the system hands out, bound and released, so nothing is listening on it
  FS_TEST_PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("", 0)); print(s.getsockname()[1])')
  [ -n "$FS_TEST_PORT" ] || { echo "check.sh: couldn't get a free port for quick mode" >&2; exit 2; }
elif [ -n "$FS_TEST_PORT" ]; then
  case $FS_TEST_PORT in *[!0-9]*) echo "check.sh: FS_TEST_PORT must be a number, got '$FS_TEST_PORT'" >&2; exit 2;; esac
  if lsof -nP -iTCP:"$FS_TEST_PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "check.sh: port $FS_TEST_PORT is already in use; stop that server or set FS_TEST_PORT to a free port" >&2; exit 2
  fi
  serve "$FS_TEST_PORT"
  sleep 1
  kill -0 "$SERVER" 2>/dev/null || { echo "check.sh: the server didn't start on port $FS_TEST_PORT" >&2; exit 2; }
else
  # 8791 first. When it's taken, or another run takes it in the same moment, a port the system hands out:
  # not 8792, 8793..., so two runs backing off together don't walk onto the same next port.
  # _FS_CHECK_FIRST_PORT stands in for 8791 in tools/check_port_check.py only.
  first=${_FS_CHECK_FIRST_PORT:-8791}; port=$first; tries=0
  while :; do
    if ! lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
      serve "$port"
      owned "$port" && break
      kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; SERVER=
    fi
    tries=$((tries+1))
    [ $tries -lt 5 ] || { echo "check.sh: couldn't get a port of its own after $tries tries (the last was $port)" >&2; exit 2; }
    port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("", 0)); print(s.getsockname()[1])')
  done
  [ "$port" = "$first" ] || echo "check.sh: port $first is in use, using $port"
  FS_TEST_PORT=$port
fi
export FS_TEST_PORT
# Runs JOBS checks at once (default 3; JOBS=1 runs them one by one, as before).
# Each check's output goes to its own file, then everything prints in the usual order.
OUT=$(mktemp -d)
i=0
# The list of checks is tools/checks.txt, one per line, so two branches adding a check don't collide.
# quick leaves out a check whose file opens the browser or reads the server's address (tools/opens_browser.py, run
# once for every file).
grep -v '^#' tools/checks.txt | grep . > "$OUT/lines"
: > "$OUT/browser"
[ "$MODE" = quick ] && { cut -d' ' -f1 "$OUT/lines" | sort -u | sed 's#^#tools/#' | tr '\n' '\0' | xargs -0 python3 tools/opens_browser.py > "$OUT/browser" || exit 2; }
while IFS= read -r c; do
  grep -qxF "tools/${c%% *}" "$OUT/browser" && continue
  i=$((i+1)); [ $((i % PARTS)) -eq $((PART % PARTS)) ] || continue
  echo "$i|$c"; done < "$OUT/lines" > "$OUT/list"
# GNU xargs runs its command once on an empty list, so a part with nothing in it stops here
[ -s "$OUT/list" ] || { echo "check.sh: no check to run${FS_SHARD:+ in part $FS_SHARD}" >&2; exit 2; }
[ -z "$FS_SHARD" ] || echo "check.sh: part $PART of $PARTS, $(($(wc -l < "$OUT/list"))) checks"
cut -d'|' -f1,2 "$OUT/list" | tr '|' '\0' | tr '\n' '\0' | xargs -0 -n 2 -P "${JOBS:-3}" sh -c 'exec python3 tools/$1 > "'"$OUT"'/$0.log" 2>&1' & RUNNER=$!
# waited for in the background, so a signal stops the run at once and not after the checks end
wait "$RUNNER"; RUNNER=
# A check's last line is its result. errors: [] or PASS [] passes; errors: [...], PASS [...] or FAIL [...] fails and
# is shown as it is; any other last line is "no result line", shown with the line it ended on (20 Dec:
# sharekept_check.py ended "all ok", and the run failed with every test passing).
# The node checks pass on errors: [] only, as before: verdict <name> <last line> node.
verdict() {
  case $3:$2 in
    node:'PASS []') echo "$1: no result line; it ended: $2"; return 1;;
  esac
  case $2 in
    'errors: []'|'PASS []') echo "$1: $2"; return 0;;
    'errors: ['*']'|'PASS ['*']'|'FAIL ['*']') echo "$1: $2";;
    '') echo "$1: no result line; it printed nothing";;
    *) echo "$1: no result line; it ended: $2";;
  esac
  return 1
}
fail=0
while IFS='|' read -r n c; do
  out=$(cat "$OUT/$n.log"); last=$(echo "$out" | tail -1)
  verdict "$c" "$last" || { fail=1; echo "$out" | tail -15; }
done < "$OUT/list"
[ "$PART" = 1 ] || exit $fail   # the email and wire checks run once, in part 1
# the emails themselves: rendered in every language, nothing sent
out=$(node --experimental-strip-types --no-warnings tools/emails_check.mjs 2>&1); last=$(echo "$out" | tail -1)
verdict emails_check.mjs "$last" node || { fail=1; echo "$out" | tail -15; }
# the emails and reminders runs with a fake database and a fake Resend: failed sends, keys, results, nothing sent
out=$(node --experimental-strip-types --no-warnings tools/emails_run_check.mjs 2>&1); last=$(echo "$out" | tail -1)
verdict emails_run_check.mjs "$last" node || { fail=1; echo "$out" | grep -v '^ok' | tail -15; }
# the News wire pipeline on the hostile test emails: nothing fetched or saved
out=$(node --experimental-strip-types --no-warnings tools/wire_pipeline_check.mjs 2>&1); last=$(echo "$out" | tail -1)
verdict wire_pipeline_check.mjs "$last" node || { fail=1; echo "$out" | grep -v '^ok' | tail -15; }
exit $fail
