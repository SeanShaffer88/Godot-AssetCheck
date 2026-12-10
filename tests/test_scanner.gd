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


func _remove_tree(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.include_hidden = true
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if dir.current_is_dir():
			_remove_tree(full)
		else:
			dir.remove(name)
		name = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir_path))


func _entry_for(items: Array, key: String, value: String) -> Dictionary:
	for item in items:
		if str(item.get(key, "")) == value:
			return item
	return {}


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

	# --- New checks: uid, case, gdignore, grouping, confidence, preset,
	# --- fresh import state, orphan imports, export chain, HTML startup.
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://demo/__ac_test2__/ignored"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://demo/__ac_test2__/fake_imported"))
	_write("res://demo/__ac_test2__/uidtarget.gd", "extends Node\n")
	_write("res://demo/__ac_test2__/uidtarget.gd.uid", "uid://btestuid1234")
	_write("res://demo/__ac_test2__/good_uid.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Script\" uid=\"uid://btestuid1234\" id=\"1\"]\n\n[node name=\"X\" type=\"Node\"]\nscript = ExtResource(\"1\")\n")
	_write("res://demo/__ac_test2__/bad_uid.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Script\" uid=\"uid://bnosuchuid99\" id=\"1\"]\n\n[node name=\"X\" type=\"Node\"]\nscript = ExtResource(\"1\")\n")
	_write("res://demo/__ac_test2__/headed.tscn", "[gd_scene load_steps=1 format=3 uid=\"uid://bheadeduid12\"]\n\n[node name=\"H\" type=\"Node\"]\n")
	_write("res://demo/__ac_test2__/headed_ref.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"PackedScene\" uid=\"uid://bheadeduid12\" id=\"1\"]\n\n[node name=\"X\" type=\"Node\"]\n")
	_write("res://demo/__ac_test2__/CaseFile.png", "x")
	_write("res://demo/__ac_test2__/case_ref.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"res://demo/__ac_test2__/casefile.png\" id=\"1\"]\n\n[node name=\"X\" type=\"Node\"]\n")
	_write("res://demo/__ac_test2__/ignored/.gdignore", "")
	_write("res://demo/__ac_test2__/ignored/secret.png", "x")
	_write("res://demo/__ac_test2__/ignored/secret.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"res://demo/__ac_test2__/ignored/gone.png\" id=\"1\"]\n")
	_write("res://demo/__ac_test2__/group.tscn", "[gd_scene load_steps=3 format=3]\n\n[ext_resource type=\"Texture2D\" path=\"res://demo/__ac_test2__/group_target.png\" id=\"1\"]\n[ext_resource type=\"Texture2D\" path=\"res://demo/__ac_test2__/group_target.png\" id=\"2\"]\n\n[node name=\"X\" type=\"Node\"]\n")
	_write("res://demo/__ac_test2__/bare.gd", "extends Node\n\nvar p := \"res://demo/__ac_test2__/bare_missing.png\"\n")
	_write("res://demo/__ac_test2__/orphan_only.png.import", "[deps]\n\nsource_file=\"res://demo/__ac_test2__/missing_orphan.png\"\n")
	_write("res://demo/__ac_test2__/fresh.png", "x")
	_write("res://demo/__ac_test2__/fresh2.png", "x")
	_write("res://demo/__ac_test2__/fresh2.png.import", "[remap]\n\npath=\"res://.godot/imported/fresh2.png-abc.ctex\"\n\n[deps]\n\nsource_file=\"res://demo/__ac_test2__/fresh2.png\"\n")
	_write("res://demo/__ac_test2__/mid.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"Resource\" path=\"res://demo/__ac_test2__/big.bin\" id=\"1\"]\n\n[node name=\"M\" type=\"Node\"]\n")
	_write("res://demo/__ac_test2__/top.tscn", "[gd_scene load_steps=2 format=3]\n\n[ext_resource type=\"PackedScene\" path=\"res://demo/__ac_test2__/mid.tscn\" id=\"1\"]\n\n[node name=\"T\" type=\"Node\"]\n")
	var big2 := ""
	for i in 5000:
		big2 += "y"
	_write("res://demo/__ac_test2__/big.bin", big2)

	var rA: Dictionary = Scanner.new().scan()
	var brokenA: Array = rA["broken_refs"]
	_check("uid: good uid resolves", _entry_for(brokenA, "to", "uid://btestuid1234").is_empty(), str(brokenA))
	_check("uid: scene header uid resolves", _entry_for(brokenA, "to", "uid://bheadeduid12").is_empty(), str(brokenA))
	var bad_uid := _entry_for(brokenA, "to", "uid://bnosuchuid99")
	_check("uid: bad uid is a confirmed broken ref", not bad_uid.is_empty() and str(bad_uid.get("confidence", "")) == "confirmed", str(bad_uid))
	var case_e := _entry_for(brokenA, "to", "res://demo/__ac_test2__/casefile.png")
	_check("case: case mismatch flagged", str(case_e.get("kind", "")) == "case_mismatch" and str(case_e.get("confidence", "")) == "confirmed", str(case_e))
	_check("gdignore: ignored files are not scanned", not (rA["files"] as Array).has("res://demo/__ac_test2__/ignored/secret.png") and not (rA["files"] as Array).has("res://demo/__ac_test2__/ignored/secret.tscn"), str(rA["files"]))
	var ignored_ref := {}
	for m in brokenA:
		if str(m.get("to", "")) == "res://demo/__ac_test2__/ignored/gone.png" and str(m.get("from", "")).begins_with("res://demo/__ac_test2__/ignored/"):
			ignored_ref = m
	_check("gdignore: ignored refs are not reported", ignored_ref.is_empty(), str(ignored_ref))
	var ghost := {}
	for m in brokenA:
		if str(m.get("to", "")) == "res://demo/broken/ghost.png" and str(m.get("from", "")) == "res://demo/broken/broken.tscn":
			ghost = m
	_check("line: ghost ref has line 4", int(ghost.get("line", 0)) == 4, str(ghost))
	_check("evidence: ghost ref shows the source line", str(ghost.get("evidence", "")).contains("ghost.png"), str(ghost))
	_check("confidence: ext_resource is confirmed", str(ghost.get("confidence", "")) == "confirmed", str(ghost))
	var bare := _entry_for(brokenA, "to", "res://demo/__ac_test2__/bare_missing.png")
	_check("confidence: bare script string is heuristic", str(bare.get("confidence", "")) == "heuristic", str(bare))
	var grouped_entry := _entry_for(rA["grouped_broken_refs"], "to", "res://demo/__ac_test2__/group_target.png")
	var group_from_scene := 0
	for ref in grouped_entry.get("referrers", []):
		if str(ref.get("from", "")) == "res://demo/__ac_test2__/group.tscn":
			group_from_scene += 1
	_check("grouping: repeated refs to one target are grouped", int(grouped_entry.get("count", 0)) >= 2 and group_from_scene == 2, str(grouped_entry))
	var orphan := _entry_for(rA["bad_imports"], "path", "res://demo/__ac_test2__/orphan_only.png.import")
	_check("orphan: leftover .import with no source is flagged", str(orphan.get("kind", "")) == "missing_source", str(orphan))
	_check("preset: Android preset is selected", str(rA["summary"].get("export_preset_name", "")) == "Android" and str(rA["summary"].get("export_preset_platform", "")) == "Android", str(rA["summary"]))
	_check("preset: project size and export estimate differ in role", int(rA["summary"].get("project_bytes", 0)) == int(rA["summary"]["total_bytes"]) and int(rA["summary"].get("export_estimate_bytes", 0)) > 0 and int(rA["summary"].get("export_estimate_bytes", 0)) <= int(rA["summary"]["total_bytes"]), str(rA["summary"]))

	var s_named = Scanner.new()
	s_named.preset_name = "NoSuchPreset"
	var r_named: Dictionary = s_named.scan()
	_check("preset: a missing named preset is incomplete, not clean", not _entry_for(r_named["incomplete"], "path", "res://export_presets.cfg").is_empty() and not bool(r_named["summary"]["clean"]), str(r_named["incomplete"]))

	var s_walk = Scanner.new()
	var walk_out: Array[String] = []
	s_walk._walk("res://demo/__no_such_dir__", walk_out)
	_check("incomplete: an unscannable folder is recorded", s_walk._incomplete.size() >= 1, str(s_walk._incomplete))

	var s_fresh = Scanner.new()
	s_fresh.imported_dir_override = "res://demo/__ac_test2__/no_imported_dir"
	var r_fresh: Dictionary = s_fresh.scan()
	_check("fresh: no .import yet is a warning", str(_entry_for(r_fresh["import_warnings"], "path", "res://demo/__ac_test2__/fresh.png").get("kind", "")) == "not_imported_yet", str(r_fresh["import_warnings"]))
	_check("fresh: warning is not a bad import", _entry_for(r_fresh["bad_imports"], "path", "res://demo/__ac_test2__/fresh.png").is_empty())
	_check("fresh: missing dest is a warning", str(_entry_for(r_fresh["import_warnings"], "path", "res://demo/__ac_test2__/fresh2.png.import").get("kind", "")) == "not_imported_yet", str(r_fresh["import_warnings"]))
	var s_done = Scanner.new()
	s_done.imported_dir_override = "res://demo/__ac_test2__/fake_imported"
	var r_done: Dictionary = s_done.scan()
	_check("after import: no .import is a bad import", str(_entry_for(r_done["bad_imports"], "path", "res://demo/__ac_test2__/fresh.png").get("kind", "")) == "unimported", str(r_done["bad_imports"]))
	_check("after import: missing dest is a bad import", str(_entry_for(r_done["bad_imports"], "path", "res://demo/__ac_test2__/fresh2.png.import").get("kind", "")) == "missing_imported_data", str(r_done["bad_imports"]))

	var s_chain = Scanner.new()
	s_chain.max_size_bytes = 100
	s_chain.main_scene_override = "res://demo/__ac_test2__/top.tscn"
	var r_chain: Dictionary = s_chain.scan()
	var big_entry := _entry_for(r_chain["oversized"], "path", "res://demo/__ac_test2__/big.bin")
	_check("export chain: oversized file is in the export", bool(big_entry.get("included_in_export", false)), str(big_entry))
	_check("export chain: brought_in_by names the chain", (big_entry.get("brought_in_by", []) as Array).has("res://demo/__ac_test2__/top.tscn") and (big_entry.get("brought_in_by", []) as Array).has("res://demo/__ac_test2__/mid.tscn"), str(big_entry))

	var htmlA: String = Report.to_html(rA)
	_check("html: startup assigns the data object", not htmlA.contains("JSON.parse(__AC_DATA__)") and htmlA.contains("const DATA ="), htmlA.substr(0, 200))
	var evil := {"summary": {"clean": false, "status": "problems"}, "note": "</script><script>alert(1)</script>"}
	var html_evil: String = Report.to_html(evil)
	_check("html: a script close tag in data does not break the page", html_evil.split("</script>").size() - 1 == 1, str(html_evil.split("</script>").size() - 1))
	_remove_tree("res://demo/__ac_test2__")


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
