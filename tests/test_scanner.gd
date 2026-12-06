## Godot AssetCheck — test suite. Run:
##   godot --headless --path . --script res://tests/test_scanner.gd
## Scans this repo's own demo project (the fixture in demo/) plus temp
## files it creates for import/size cases, and checks every flag the
## tool promises. Exit 0 = all pass, 1 = a check failed.
extends SceneTree

const Scanner := preload("res://addons/asset_check/core/ac_scanner.gd")
const Report := preload("res://addons/asset_check/core/ac_report.gd")

var _failures: Array[String] = []
var _passes: int = 0


func _check(label: String, ok: bool, evidence: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS  ", label)
	else:
		_failures.append(label)
		print("FAIL  ", label, "  ", evidence)


func _write(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(content)
	f.close()


func _cleanup(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir():
			dir.remove(name)
		name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_path))


func _init() -> void:
	var scanner = Scanner.new()
	var r: Dictionary = scanner.scan()

	_check("finds files", int(r["summary"]["files"]) >= 10, str(r["summary"]))
	_check("main scene detected", r["main_scene"] == "res://demo/main/main.tscn", str(r["main_scene"]))
	_check("demo not clean (fixture has problems)", not bool(r["summary"]["clean"]))

	var broken_tos: Array = []
	for m in r["broken_refs"]:
		broken_tos.append(m["to"])
	_check("broken ref: ghost.png flagged", broken_tos.has("res://demo/broken/ghost.png"), str(broken_tos))
	_check("broken ref: missing_script.gd flagged", broken_tos.has("res://demo/broken/missing_script.gd"))

	var texture_tos: Array = []
	for m in r["missing_textures"]:
		texture_tos.append(m["to"])
	_check("missing texture: ghost.png flagged", texture_tos.has("res://demo/broken/ghost.png"), str(texture_tos))
	_check("missing texture: missing_script.gd NOT a texture", not texture_tos.has("res://demo/broken/missing_script.gd"))
	_check("existing texture player.svg NOT flagged", not texture_tos.has("res://demo/shared/player.svg") and not broken_tos.has("res://demo/shared/player.svg"))

	var import_kinds: Array = []
	for b in r["bad_imports"]:
		if str(b["path"]).begins_with("res://demo/shared/"):
			import_kinds.append(str(b["kind"]))
	_check("committed assets are not unimported", not import_kinds.has("unimported"), str(import_kinds))

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://demo/__ac_test__"))
	_write("res://demo/__ac_test__/loose.png", "not really a png, just bytes")
	_write("res://demo/__ac_test__/gone.png.import", "[deps]\n\nsource_file=\"res://demo/__ac_test__/gone.png\"\n")
	_write("res://demo/__ac_test__/stale.png.import", "[deps]\n\nsource_file=\"res://demo/__ac_test__/stale.png\"\n")
	OS.delay_usec(1100000)
	_write("res://demo/__ac_test__/stale.png", "newer than its import file")
	var big := ""
	for i in 5000:
		big += "x"
	_write("res://demo/__ac_test__/padding.bin", big)

	var scanner2 = Scanner.new()
	scanner2.max_size_bytes = 1024
	var r2: Dictionary = scanner2.scan()

	var kinds2: Dictionary = {}
	for b in r2["bad_imports"]:
		kinds2[str(b["path"])] = str(b["kind"])
	_check("bad import: unimported asset flagged", kinds2.get("res://demo/__ac_test__/loose.png") == "unimported", str(kinds2))
	_check("bad import: missing source flagged", kinds2.get("res://demo/__ac_test__/gone.png.import") == "missing_source", str(kinds2))
	_check("bad import: stale import flagged", kinds2.get("res://demo/__ac_test__/stale.png.import") == "stale", str(kinds2))

	var oversized_paths: Array = []
	for o in r2["oversized"]:
		oversized_paths.append(o["path"])
	_check("oversized: 5 KB file flagged at 1 KB limit", oversized_paths.has("res://demo/__ac_test__/padding.bin"), str(oversized_paths))
	_check("oversized: small demo svg not flagged at 1 KB limit", not oversized_paths.has("res://demo/shared/icon.svg"), str(oversized_paths))
	_check("largest list is non-empty and sorted", not (r2["largest"] as Array).is_empty()
		and int(r2["largest"][0]["bytes"]) >= int(r2["largest"][(r2["largest"] as Array).size() - 1]["bytes"]), str(r2["largest"]))

	var r3: Dictionary = Scanner.new().scan()
	_check("default 10 MB limit: nothing oversized in demo", (r3["oversized"] as Array).is_empty(), str(r3["oversized"]))

	_cleanup("res://demo/__ac_test__")
	var r4: Dictionary = Scanner.new().scan()
	_check("temp fixtures cleaned up", int(r4["summary"]["files"]) == int(r["summary"]["files"]), "%d vs %d" % [int(r4["summary"]["files"]), int(r["summary"]["files"])])

	var md: String = Report.to_markdown(r)
	_check("markdown report names the missing texture", md.contains("ghost.png"))
	_check("markdown report says PROBLEMS FOUND", md.contains("PROBLEMS FOUND"))
	var js: String = Report.to_json(r)
	_check("JSON parses back", JSON.parse_string(js) != null)
	_check("JSON carries summary", js.contains("\"missing_textures\""))
	var html: String = Report.to_html(r)
	_check("HTML embeds the scan data", html.contains("ghost.png") and html.contains("__AC_DATA__") == false)

	print("----")
	print("AC TESTS: %d passed, %d failed" % [_passes, _failures.size()])
	quit(1 if not _failures.is_empty() else 0)
