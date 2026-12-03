#!/bin/sh
# Runs every screen check against a fresh local server. Usage: sh tools/check.sh
cd "$(dirname "$0")/.."
(cd docs && python3 -m http.server 8791 >/dev/null 2>&1) & SERVER=$!
sleep 1
fail=0
for c in "ui_check.py 390" "ui_check.py 1280" "media_check.py 390" "lists_check.py" "edit_check.py" "typing_check.py" "faces_check.py" "places_check.py" "views_check.py" "network_check.py" "critical_check.py"; do
  out=$(python3 tools/$c 2>&1); last=$(echo "$out" | tail -1)
  echo "$c: $last"
  [ "$last" = "errors: []" ] || { fail=1; echo "$out" | tail -15; }
done
kill $SERVER 2>/dev/null
exit $fail
