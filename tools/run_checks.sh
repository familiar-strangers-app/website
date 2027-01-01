#!/bin/sh
# Runs a few named screen checks against a local server on the given port, and always stops that server.
#
#   sh tools/run_checks.sh <port> <test> [<size> ...] [<test> [<size> ...]] ...
#   sh tools/run_checks.sh 8873 connections 390 1280 lists
#
# A test is named with or without its ending (connections, connections_check, connections_check.py). Each number
# after a test is a screen size and gives one run; a test with no number runs once, as checks.txt lists it.
# Sizes belong to the test just before them: `a b 390 1280` runs a once with no size and b at both. When a call has
# sizes for one test and none for another, each test with none says so in a line on standard error.
# Prints each run's last line, and the tail of any run that isn't clean. Exit 0 only if every run is clean.
# It refuses a port something is already listening on, so it never borrows or stops another session's server.
# For the whole list, use tools/check.sh.
cd "$(dirname "$0")/.."
[ $# -ge 2 ] || { echo "usage: sh tools/run_checks.sh <port> <test> [<size> ...] ..." >&2; exit 2; }
PORT=$1; shift
case $PORT in ''|*[!0-9]*) echo "run_checks: the port must be a number, got '$PORT'" >&2; exit 2;; esac
if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "run_checks: port $PORT is already in use; pick another" >&2; exit 2
fi
# Test pictures used by media_check.py (the same ones check.sh makes).
[ -f /tmp/k/wide.jpg ] && [ -f /tmp/k/poster.jpg ] && [ -f /tmp/k/logo.png ] || { mkdir -p /tmp/k && python3 -c "
from PIL import Image
Image.new('RGB', (1600, 900), (240, 160, 200)).save('/tmp/k/wide.jpg')
Image.new('RGB', (900, 1200), (30, 30, 30)).save('/tmp/k/poster.jpg')
Image.new('RGBA', (400, 200), (0, 0, 0, 255)).save('/tmp/k/logo.png')"; }
FS_TEST_PORT=$PORT; export FS_TEST_PORT
(cd docs && exec python3 -m http.server "$PORT" >/dev/null 2>&1) & SERVER=$!
OUT=$(mktemp -d)
stop() { kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; rm -rf "$OUT"; }
trap stop EXIT
trap 'exit 130' INT TERM HUP
sleep 1
kill -0 "$SERVER" 2>/dev/null || { echo "run_checks: the server didn't start on port $PORT" >&2; exit 2; }

sizes=0   # 1 when any test in this call has a size
for a in "$@"; do case $a in ''|*[!0-9]*) ;; *) sizes=1;; esac; done
fail=0
run() {  # run <file> [<size>]
  if [ ! -f "tools/$1" ]; then echo "$1: no such check in tools/"; fail=1; return; fi
  python3 "tools/$1" ${2:+"$2"} > "$OUT/log" 2>&1
  last=$(tail -1 "$OUT/log")
  echo "$1${2:+ $2}: $last"
  [ "$sizes" = 0 ] || [ -n "$2" ] || echo "run_checks: $1 ran once with no size; to run it at a size, put the size after its name" >&2
  [ "$last" = "errors: []" ] || [ "$last" = "PASS []" ] || { fail=1; tail -15 "$OUT/log"; }
}
name=''; ran=1
for a in "$@"; do
  case $a in
    *[!0-9]*)
      [ -n "$name" ] && [ "$ran" = 0 ] && run "$name"
      a=${a%.py}; a=${a%_check}; name="${a}_check.py"; ran=0;;
    *)
      [ -n "$name" ] || { echo "run_checks: size $a has no test before it" >&2; exit 2; }
      run "$name" "$a"; ran=1;;
  esac
done
[ -n "$name" ] && [ "$ran" = 0 ] && run "$name"
exit $fail
