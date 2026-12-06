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
