#!/bin/sh
# Fixture project proof. Usage: sh tests/run_projects.sh [godot-binary]
# Copies the addon into a clean fixture and a broken fixture.
# The clean fixture must pass. The broken fixture must block with
# --fail-on. The broken fixture must not block with --warn-only.
set -e
GODOT="${1:-godot}"
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for name in clean broken; do
  mkdir -p "$TMP/$name/addons"
  cp -r "tests/fixtures/$name/." "$TMP/$name/"
  cp -r addons/asset_check "$TMP/$name/addons/"
done
echo "== fixture: clean project =="
"$GODOT" --headless --path "$TMP/clean" --script res://addons/asset_check/cli/ac_cli.gd -- --fail-on=textures,imports,oversized,refs,errors
python3 - "$TMP/clean/asset_check_reports/asset_check.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["summary"]["clean"] is True, d["summary"]
assert d["summary"]["status"] == "clean", d["summary"]
print("clean fixture: clean")
PY
echo "== fixture: broken project blocks with --fail-on =="
code=0
"$GODOT" --headless --path "$TMP/broken" --script res://addons/asset_check/cli/ac_cli.gd -- --max-size-mb=0.001 --fail-on=textures,imports,oversized,refs,errors || code=$?
[ "$code" -eq 2 ] || { echo "FAIL: expected exit 2, got $code"; exit 1; }
python3 - "$TMP/broken/asset_check_reports/asset_check.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["summary"]["clean"] is False, d["summary"]
big = [o for o in d["oversized"] if o["path"].endswith("big.bin")]
assert big, d["oversized"]
assert big[0]["included_in_export"] is True, big
assert any("main.tscn" in x for x in big[0]["brought_in_by"]), big
assert any("mid.tscn" in x for x in big[0]["brought_in_by"]), big
assert d["grouped_broken_refs"], "no grouped refs"
print("broken fixture: blocked, export chain shown")
PY
echo "== fixture: broken project passes with --warn-only =="
"$GODOT" --headless --path "$TMP/broken" --script res://addons/asset_check/cli/ac_cli.gd -- --max-size-mb=0.001 --warn-only --fail-on=textures,imports,oversized,refs,errors
echo "== fixture: heuristic findings do not block unless asked =="
mkdir -p "$TMP/heuristic/addons"
cp -r addons/asset_check "$TMP/heuristic/addons/"
cp -r "tests/fixtures/clean/." "$TMP/heuristic/"
printf 'extends Node\n\nvar p := "res://not_there.png"\n' > "$TMP/heuristic/guess.gd"
"$GODOT" --headless --path "$TMP/heuristic" --script res://addons/asset_check/cli/ac_cli.gd -- --fail-on=refs
code=0
"$GODOT" --headless --path "$TMP/heuristic" --script res://addons/asset_check/cli/ac_cli.gd -- --include-heuristic --fail-on=refs || code=$?
[ "$code" -eq 2 ] || { echo "FAIL: expected exit 2 with --include-heuristic, got $code"; exit 1; }
echo "FIXTURE PROJECTS PASSED"
