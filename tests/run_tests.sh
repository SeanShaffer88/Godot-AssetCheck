#!/bin/sh
# Full gate for Godot AssetCheck. Usage: sh tests/run_tests.sh [godot-binary]
set -e
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
echo "== import (validates every demo scene/script parses in Godot) =="
"$GODOT" --headless --path . --import --quit-after 5
echo "== scanner test suite =="
"$GODOT" --headless --path . --script res://tests/test_scanner.gd
echo "== CLI scan (all formats) =="
"$GODOT" --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- --out=res://asset_check_reports
test -s asset_check_reports/asset_check.json
test -s asset_check_reports/asset_check_report.md
test -s asset_check_reports/asset_check_report.html
grep -q "ghost.png" asset_check_reports/asset_check_report.md
grep -q "ghost.png" asset_check_reports/asset_check.json
echo "== HTML report script runs (node check, when node is present) =="
if command -v node >/dev/null 2>&1; then
  node tests/check_html.js asset_check_reports/asset_check_report.html
else
  echo "node not found — HTML script check skipped"
fi
CHROME_BIN=""
for cand in "${CHROMIUM:-}" "$(command -v chromium 2>/dev/null)" "$(command -v chromium-browser 2>/dev/null)" "$(command -v google-chrome 2>/dev/null)" "$HOME"/.cache/ms-playwright/chromium-*/chrome-linux64/chrome /opt/meta-chromium/chrome; do
  if [ -n "$cand" ] && [ -x "$cand" ]; then CHROME_BIN="$cand"; break; fi
done
if [ -n "$CHROME_BIN" ]; then
  echo "== HTML report in headless Chromium ($CHROME_BIN) =="
  if "$CHROME_BIN" --headless --disable-gpu --no-sandbox --virtual-time-budget=5000 --dump-dom "file://$(pwd)/asset_check_reports/asset_check_report.html" > /tmp/ac_dom.html 2>/dev/null && [ -s /tmp/ac_dom.html ]; then
    grep -q "PROBLEMS FOUND" /tmp/ac_dom.html || grep -q "CLEAN" /tmp/ac_dom.html || grep -q "INCOMPLETE" /tmp/ac_dom.html
    grep -q "files" /tmp/ac_dom.html
    echo "Chromium rendered the report headline and summary"
  else
    echo "Chromium could not start in this environment — browser render check skipped, node check above still applies"
  fi
fi
echo "== CLI warn-only: --warn-only must exit 0 on the demo fixture =="
"$GODOT" --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- --warn-only --fail-on=textures,refs,imports
echo "== fixture projects: clean passes, broken blocks, warn-only passes =="
sh tests/run_projects.sh "$GODOT"
echo "== CLI CI gate: --fail-on must exit 2 on the demo fixture =="
"$GODOT" --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- --fail-on=textures,refs,imports || code=$?
[ "${code:-0}" -eq 2 ] || { echo "FAIL: expected exit 2, got ${code:-0}"; exit 1; }
echo "== CLI clean gate: --fail-on=oversized with a high limit must exit 0 =="
"$GODOT" --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- --fail-on=oversized --max-size-mb=1000
echo "== CLI rejects invalid options with exit 64 =="
"$GODOT" --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- --format=csv && { echo "FAIL: expected exit 64 for --format=csv"; exit 1; } || code=$?
[ "${code:-0}" -eq 64 ] || { echo "FAIL: expected exit 64, got ${code:-0}"; exit 1; }
"$GODOT" --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- --bogus && { echo "FAIL: expected exit 64 for --bogus"; exit 1; } || code=$?
[ "${code:-0}" -eq 64 ] || { echo "FAIL: expected exit 64, got ${code:-0}"; exit 1; }
echo "ALL GATES PASSED"
