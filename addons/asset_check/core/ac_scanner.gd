## Godot AssetCheck — core pre-export scanner.
## Pure operation: scans the current Godot project (res://) and checks
## export readiness — missing textures, bad imports, oversized assets
## and broken scene/script references. No editor-only APIs are used, so
## the editor dock and the headless CLI run exactly the same check.
extends RefCounted

const SKIP_DIRS: Array[String] = [".godot", ".git", ".svn", "asset_check_reports"]
const IMAGE_EXTS: Array[String] = ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "exr", "hdr", "ktx2"]
const IMPORT_EXTS: Array[String] = ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "exr", "hdr", "ktx2", "wav", "ogg", "mp3", "opus", "ttf", "otf", "woff", "woff2", "glb", "gltf", "obj", "fbx", "mp4", "webm"]
const ASSET_EXTS: Array[String] = ["png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "exr", "hdr", "ktx2", "wav", "ogg", "mp3", "opus", "ttf", "otf", "woff", "woff2", "mp4", "webm", "glb", "gltf", "obj", "fbx"]
const RESOURCE_EXTS: Array[String] = ["tres", "res", "theme", "material", "mesh", "curve", "gradient", "environment", "anim", "physicsmaterial", "tileset", "fontdata", "translation", "shader", "gdshader", "cs", "cfg", "json", "txt", "md", "csv", "import"]

var max_size_bytes: int = 10 * 1024 * 1024
## Empty = first Android preset if one exists, else the first preset.
var preset_name: String = ""
## Test/config seam: when set, this path replaces the folder that is
## checked for "Godot has imported at least once".
var imported_dir_override: String = ""
## Test/config seam: when set, this path is used as the main scene.
var main_scene_override: String = ""

var _files: Array[String] = []
var _file_set: Dictionary = {}
var _file_lower: Dictionary = {}
var _refs: Array[Dictionary] = []
var _ref_keys: Dictionary = {}
var _missing_textures: Array[Dictionary] = []
var _bad_imports: Array[Dictionary] = []
var _import_warnings: Array[Dictionary] = []
var _oversized: Array[Dictionary] = []
var _broken_refs: Array[Dictionary] = []
var _grouped_broken_refs: Array[Dictionary] = []
var _largest: Array[Dictionary] = []
var _errors: Array[Dictionary] = []
var _incomplete: Array[Dictionary] = []
var _total_bytes: int = 0
var _main_scene: String = ""
var _sizes: Dictionary = {}
var _uid_map: Dictionary = {}
var _import_files: Array[Dictionary] = []
var _preset: Dictionary = {}
var _export_files: Array[String] = []
var _export_bytes: int = 0


func scan() -> Dictionary:
	_files.clear()
	_file_set.clear()
	_file_lower.clear()
	_refs.clear()
	_ref_keys.clear()
	_missing_textures.clear()
	_bad_imports.clear()
	_import_warnings.clear()
	_oversized.clear()
	_broken_refs.clear()
	_grouped_broken_refs.clear()
	_largest.clear()
	_errors.clear()
	_incomplete.clear()
	_sizes.clear()
	_uid_map.clear()
	_import_files.clear()
	_preset.clear()
	_export_files.clear()
	_total_bytes = 0
	_export_bytes = 0
	_main_scene = ""

	_walk("res://", _files)
	_files.sort()
	for path in _files:
		_file_set[path] = true
		var low := path.to_lower()
		if not _file_lower.has(low):
			_file_lower[low] = path

	# First pass: import files and uid sidecars fill the uid map.
	for path in _files:
		var ext := path.get_extension().to_lower()
		if ext == "import":
			_parse_import_file(path)
		elif ext == "uid":
			_parse_uid_sidecar(path)

	for path in _files:
		var ext := path.get_extension().to_lower()
		if ext == "tscn" or ext == "tres":
			_parse_text_resource(path)
		elif ext == "gd":
			_parse_script(path)

	_parse_project_settings()
	_parse_export_presets()
	_resolve_refs()
	_check_imports()
	_check_sizes()
	_build_grouped()
	_compute_export()

	var counts := {"scene": 0, "script": 0, "asset": 0, "resource": 0, "other": 0}
	for path in _files:
		counts[_classify(path)] += 1

	var has_problems := not _missing_textures.is_empty() or not _bad_imports.is_empty() \
		or not _oversized.is_empty() or not _broken_refs.is_empty() or not _errors.is_empty()
	var clean := not has_problems and _incomplete.is_empty()
	var status := "clean"
	if has_problems:
		status = "problems"
	elif not _incomplete.is_empty():
		status = "incomplete"
	return {
		"summary": {
			"files": _files.size(),
			"scenes": counts["scene"],
			"scripts": counts["script"],
			"assets": counts["asset"],
			"resources": counts["resource"],
			"total_bytes": _total_bytes,
			"project_bytes": _total_bytes,
			"export_estimate_bytes": _export_bytes,
			"export_estimate_files": _export_files.size(),
			"export_preset_name": str(_preset.get("name", "")),
			"export_preset_platform": str(_preset.get("platform", "")),
			"missing_textures": _missing_textures.size(),
			"bad_imports": _bad_imports.size(),
			"import_warnings": _import_warnings.size(),
			"oversized": _oversized.size(),
			"broken_refs": _broken_refs.size(),
			"errors": _errors.size(),
			"incomplete": _incomplete.size(),
			"clean": clean,
			"status": status,
		},
		"main_scene": _main_scene,
		"files": _files.duplicate(),
		"missing_textures": _missing_textures,
		"bad_imports": _bad_imports,
		"import_warnings": _import_warnings,
		"oversized": _oversized,
		"largest": _largest,
		"broken_refs": _broken_refs,
		"grouped_broken_refs": _grouped_broken_refs,
		"errors": _errors,
		"incomplete": _incomplete,
		"export": {
			"preset_name": str(_preset.get("name", "")),
			"preset_platform": str(_preset.get("platform", "")),
			"preset_found": bool(_preset.get("found", false)),
			"project_bytes": _total_bytes,
			"estimate_bytes": _export_bytes,
			"estimate_files": _export_files.size(),
			"included_files": _export_files.duplicate(),
			"note": "Estimate only. The estimate counts files the preset includes. It is not an APK size. An APK also has the engine binary. Compression changes the final size.",
		},
		"settings": {"max_size_bytes": max_size_bytes, "preset_name": preset_name},
	}


func _walk(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		_incomplete.append({"path": dir_path, "error": "Could not open folder — the scan of this folder is incomplete"})
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := dir_path.path_join(name)
		if dir.current_is_dir():
			if SKIP_DIRS.has(name):
				name = dir.get_next()
				continue
			# Godot rule: a folder with a .gdignore file is not imported
			# or scanned. Its files do not count.
			if FileAccess.file_exists(full.path_join(".gdignore")):
				name = dir.get_next()
				continue
			_walk(full, out)
		else:
			out.append(full)
		name = dir.get_next()
	dir.list_dir_end()


func _classify(path: String) -> String:
	var ext := path.get_extension().to_lower()
	if ext == "tscn" or ext == "scn":
		return "scene"
	if ext == "gd" or ext == "cs":
		return "script"
	if ASSET_EXTS.has(ext):
		return "asset"
	if RESOURCE_EXTS.has(ext):
		return "resource"
	return "other"


func _read_text(path: String) -> String:
	if not FileAccess.file_exists(path):
		_errors.append({"path": path, "error": "File vanished during scan"})
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_errors.append({"path": path, "error": "Could not open file (error %d)" % FileAccess.get_open_error()})
		return ""
	var text := f.get_as_text()
	f.close()
	if text.find(char(0)) != -1:
		_errors.append({"path": path, "error": "Binary format — contents are not parsed in v1"})
		return ""
	return text


func _read_text_quiet(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _file_size(path: String) -> int:
	if _sizes.has(path):
		return _sizes[path]
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n := f.get_length()
	f.close()
	_sizes[path] = n
	return n


func _regex(pattern: String) -> RegEx:
	var re := RegEx.new()
	re.compile(pattern)
	return re


func _extract_quoted(line: String, key: String) -> String:
	var marker := key + "=\""
	var start := line.find(marker)
	if start == -1:
		return ""
	start += marker.length()
	var end := line.find("\"", start)
	if end == -1:
		return ""
	return line.substr(start, end - start)


func _looks_like_file(path: String) -> bool:
	return path.get_file().contains(".")


func _confidence_for(kind: String) -> String:
	if kind in ["ext_resource", "preload", "load", "extends", "main_scene", "project_ref", "uid_ref", "case_mismatch"]:
		return "confirmed"
	return "heuristic"


func _add_ref(from_path: String, to_path: String, kind: String, detail: String = "", line_no: int = 0, evidence: String = "") -> void:
	if from_path == "" or to_path == "":
		return
	if not to_path.begins_with("res://") and not to_path.begins_with("uid://"):
		return
	if to_path.begins_with("uid://"):
		# A real uid uses only lower case letters and digits.
		# Text such as a regex pattern is not a uid reference.
		var uid_re := _regex("^uid://[a-z0-9]{5,}$")
		if uid_re.search(to_path) == null:
			return
	var key := from_path + "\n" + to_path + "\n" + kind + "\n" + str(line_no)
	if _ref_keys.has(key):
		return
	_ref_keys[key] = true
	_refs.append({"from": from_path, "to": to_path, "kind": kind, "detail": detail,
		"line": line_no, "evidence": evidence.strip_edges(),
		"confidence": _confidence_for(kind)})


func _lines_of(text: String) -> PackedStringArray:
	return text.split("\n")


func _parse_text_resource(path: String) -> void:
	var text := _read_text(path)
	if text == "":
		return
	var lines := _lines_of(text)
	for i in lines.size():
		var line := lines[i]
		var line_no := i + 1
		if line.begins_with("[gd_scene") or line.begins_with("[gd_resource"):
			var own_uid := _extract_quoted(line, "uid")
			if own_uid != "":
				_uid_map[own_uid] = path
		if line.begins_with("[ext_resource"):
			var target := _extract_quoted(line, "path")
			var uid := _extract_quoted(line, "uid")
			if uid != "" and target != "":
				_uid_map[uid] = target
			if target != "":
				_add_ref(path, target, "ext_resource", _extract_quoted(line, "type"), line_no, line)
			elif uid != "":
				_add_ref(path, uid, "ext_resource", _extract_quoted(line, "type"), line_no, line)
		# Other quoted paths and uids on this line are text guesses
		# unless they are the ext_resource line handled above.
		if not line.begins_with("[ext_resource"):
			var re := _regex("\"((?:res|uid)://[^\"]+)\"")
			for m in re.search_all(line):
				var v := m.get_string(1)
				if v == path:
					continue
				if v.begins_with("uid://") or _looks_like_file(v):
					_add_ref(path, v, "resource_ref", "string literal", line_no, line)


func _resolve_script_ref(from_path: String, ref: String) -> String:
	if ref.begins_with("res://") or ref.begins_with("uid://"):
		return ref
	if ref.begins_with("user://"):
		return ""
	return from_path.get_base_dir().path_join(ref).simplify_path()


func _parse_script(path: String) -> void:
	var text := _read_text(path)
	if text == "":
		return
	var lines := _lines_of(text)
	var re_load := _regex("(preload|load)\\s*\\(\\s*\"([^\"]+)\"")
	var re_extends := _regex("^\\s*extends\\s+\"([^\"]+)\"")
	var re_literal := _regex("\"((?:res|uid)://[^\"]+)\"")
	var re_uid_comment := _regex("uid://[A-Za-z0-9]+")
	for i in lines.size():
		var line := lines[i]
		var line_no := i + 1
		var trimmed := line.strip_edges()
		if trimmed.begins_with("#") and trimmed.contains("uid://"):
			var um := re_uid_comment.search(trimmed)
			if um != null:
				_uid_map[um.get_string(0)] = path
		for m in re_load.search_all(line):
			_add_ref(path, _resolve_script_ref(path, m.get_string(2)), m.get_string(1), "code reference", line_no, line)
		var mp := re_extends.search(line)
		if mp != null:
			_add_ref(path, _resolve_script_ref(path, mp.get_string(1)), "extends", "base script", line_no, line)
		for m in re_literal.search_all(line):
			var v := m.get_string(1)
			# preload/load/extends literals on this line were added
			# above with a stronger kind. Do not add them twice.
			if re_load.search(line) != null or re_extends.search(line) != null:
				continue
			if v.begins_with("uid://") or _looks_like_file(v):
				_add_ref(path, v, "string_ref", "string literal — check for dynamic load()", line_no, line)


func _parse_uid_sidecar(path: String) -> void:
	# path is res://.../name.gd.uid ; its content is one uid.
	var target := path.trim_suffix(".uid")
	if not _file_set.is_empty() and not _file_set.has(target):
		return
	var content := _read_text_quiet(path).strip_edges()
	if content.begins_with("uid://"):
		_uid_map[content] = target


func _parse_import_file(path: String) -> void:
	var text := _read_text_quiet(path)
	if text == "":
		return
	var info := {"path": path, "source_file": "", "dest": "", "uid": "", "importer": ""}
	for line in text.split("\n"):
		var t := line.strip_edges()
		if t.begins_with("source_file="):
			info["source_file"] = _extract_quoted(t, "source_file")
		elif t.begins_with("path=") and info["dest"] == "":
			info["dest"] = _extract_quoted(t, "path")
		elif t.begins_with("uid="):
			info["uid"] = _extract_quoted(t, "uid")
		elif t.begins_with("importer="):
			info["importer"] = _extract_quoted(t, "importer")
	_import_files.append(info)
	if str(info["uid"]) != "" and str(info["source_file"]) != "":
		_uid_map[str(info["uid"])] = str(info["source_file"])


func _parse_project_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("res://project.godot") != OK:
		_errors.append({"path": "res://project.godot", "error": "Could not parse project.godot"})
		return
	var lines := _lines_of(_read_text_quiet("res://project.godot"))
	if cfg.has_section("application"):
		var main = cfg.get_value("application", "run/main_scene", "")
		if typeof(main) == TYPE_STRING and main != "":
			_main_scene = main_scene_override if main_scene_override != "" else main
			var ln := _find_line(lines, "run/main_scene")
			_add_ref("res://project.godot", _main_scene, "main_scene", "application/run/main_scene", ln, lines[ln - 1] if ln > 0 and ln <= lines.size() else "")
		var icon = cfg.get_value("application", "config/icon", "")
		if typeof(icon) == TYPE_STRING and icon != "":
			var ln2 := _find_line(lines, "config/icon")
			_add_ref("res://project.godot", icon, "project_ref", "application/config/icon", ln2, lines[ln2 - 1] if ln2 > 0 and ln2 <= lines.size() else "")


func _find_line(lines: PackedStringArray, needle: String) -> int:
	for i in lines.size():
		if lines[i].contains(needle):
			return i + 1
	return 0


func _parse_export_presets() -> void:
	_preset = {"name": "", "platform": "", "found": false, "export_filter": "all_resources",
		"exclude_filter": "", "include_filter": "", "export_files": []}
	var preset_path := "res://export_presets.cfg"
	if not FileAccess.file_exists(preset_path):
		_incomplete.append({"path": preset_path, "error": "Export preset file is missing — the export size is not known"})
		return
	var text := _read_text_quiet(preset_path)
	var presets: Array[Dictionary] = []
	var current: Dictionary = {}
	var in_options := false
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("[preset.") and line.ends_with("]"):
			if not current.is_empty():
				presets.append(current)
			current = {"name": "", "platform": "", "export_filter": "all_resources", "exclude_filter": "", "include_filter": "", "export_files": []}
			in_options = false
		elif line.begins_with("["):
			in_options = true
		elif not in_options and current.size() > 0 or (not in_options and not current.is_empty()):
			pass
		if in_options or current.is_empty():
			continue
		if line.begins_with("name="):
			current["name"] = _extract_quoted(line, "name")
		elif line.begins_with("platform="):
			current["platform"] = _extract_quoted(line, "platform")
		elif line.begins_with("export_filter="):
			current["export_filter"] = _extract_quoted(line, "export_filter")
		elif line.begins_with("exclude_filter="):
			current["exclude_filter"] = _extract_quoted(line, "exclude_filter")
		elif line.begins_with("include_filter="):
			current["include_filter"] = _extract_quoted(line, "include_filter")
		elif line.begins_with("export_files="):
			var arr: Array = []
			var re := _regex("\"(res://[^\"]+)\"")
			for m in re.search_all(line):
				arr.append(m.get_string(1))
			current["export_files"] = arr
	if not current.is_empty():
		presets.append(current)
	if presets.is_empty():
		_incomplete.append({"path": preset_path, "error": "Export preset file has no preset — the export size is not known"})
		return
	var chosen: Dictionary = {}
	if preset_name != "":
		for p in presets:
			if str(p["name"]) == preset_name:
				chosen = p
				break
		if chosen.is_empty():
			_incomplete.append({"path": preset_path, "error": "Export preset '%s' was not found — the export size is not known" % preset_name})
			# Fall back to the first preset for the estimate.
			chosen = presets[0]
	else:
		for p in presets:
			if str(p["platform"]) == "Android":
				chosen = p
				break
		if chosen.is_empty():
			chosen = presets[0]
	chosen["found"] = preset_name == "" or str(chosen.get("name", "")) == preset_name or presets.size() > 0 and preset_name == ""
	if preset_name != "" and str(chosen.get("name", "")) != preset_name:
		chosen["found"] = false
	else:
		chosen["found"] = true
	_preset = chosen


func _glob_match(pattern: String, path: String) -> bool:
	var pat := pattern.strip_edges()
	if pat == "":
		return false
	var rel := path.trim_prefix("res://")
	var p := pat.trim_prefix("res://")
	# Convert a simple glob to a regex.
	var rx := "^"
	var i := 0
	while i < p.length():
		var c := p[i]
		if c == "*":
			if i + 1 < p.length() and p[i + 1] == "*":
				rx += ".*"
				i += 2
			else:
				rx += "[^/]*"
				i += 1
		elif c == "?":
			rx += "."
			i += 1
		elif ".+()|[]{}^$\\".contains(c):
			rx += "\\" + c
			i += 1
		else:
			rx += c
			i += 1
	rx += "$"
	var re := RegEx.new()
	if re.compile(rx) != OK:
		return false
	return re.search(rel) != null or re.search(path) != null


func _compute_export() -> void:
	_export_files.clear()
	_export_bytes = 0
	if _preset.is_empty():
		return
	var mode := str(_preset.get("export_filter", "all_resources"))
	var selected: Array = _preset.get("export_files", [])
	var excludes: Array[String] = []
	for pat in str(_preset.get("exclude_filter", "")).split(","):
		if pat.strip_edges() != "":
			excludes.append(pat.strip_edges())
	for path in _files:
		var included := false
		if mode == "all_resources":
			included = true
		elif mode == "selected_scenes" or mode == "selected_resources":
			included = selected.has(path)
		elif mode == "exclude_selected_resources" or mode == "exclude_selected_scenes":
			included = not selected.has(path)
		else:
			included = true
		if included:
			for pat in excludes:
				if _glob_match(pat, path):
					included = false
					break
		# The preset file itself and report output do not ship.
		if path == "res://export_presets.cfg":
			included = false
		if included:
			_export_files.append(path)
			var n := _file_size(path)
			if n > 0:
				_export_bytes += n
	# Attach export data to oversized entries.
	var adjacency := _build_adjacency()
	for o in _oversized:
		var p := str(o["path"])
		o["included_in_export"] = _export_files.has(p)
		o["brought_in_by"] = _brought_in_by(p, adjacency) if _export_files.has(p) else []


func _build_adjacency() -> Dictionary:
	var adj: Dictionary = {}
	for r in _refs:
		var target := str(r.get("resolved_to", r["to"]))
		if not target.begins_with("res://"):
			target = str(r["to"])
		if not _file_set.has(target):
			continue
		if not adj.has(r["from"]):
			adj[r["from"]] = []
		if not (adj[r["from"]] as Array).has(target):
			(adj[r["from"]] as Array).append(target)
	return adj


func _brought_in_by(target: String, adj: Dictionary) -> Array:
	# Shortest path from the main scene to the target.
	if _main_scene != "" and _file_set.has(_main_scene):
		var prev: Dictionary = {_main_scene: ""}
		var queue: Array[String] = [_main_scene]
		var found := _main_scene == target
		while not queue.is_empty() and not found:
			var cur := queue.pop_front()
			for nxt in adj.get(cur, []):
				if not prev.has(nxt):
					prev[nxt] = cur
					if nxt == target:
						found = true
						break
					queue.append(nxt)
		if found and target != _main_scene:
			var chain: Array = []
			var cur := target
			while cur != _main_scene and cur != "":
				cur = str(prev.get(cur, ""))
				if cur != "" and cur != target:
					chain.push_front(cur)
			return chain
		if found:
			return []
	# No chain from the main scene: name the direct referrers.
	var referrers: Array = []
	for r in _refs:
		var t := str(r.get("resolved_to", r["to"]))
		if t == target and not referrers.has(r["from"]):
			referrers.append(r["from"])
	referrers.sort()
	return referrers


func _resolve_refs() -> void:
	for r in _refs:
		var to_path: String = r["to"]
		var resolved := to_path
		var is_uid := to_path.begins_with("uid://")
		if is_uid:
			if _uid_map.has(to_path):
				resolved = str(_uid_map[to_path])
			else:
				var e := {"from": r["from"], "to": to_path, "resolved_to": to_path,
					"kind": r["kind"], "detail": str(r["detail"]) + " — uid does not resolve to any file",
					"line": int(r.get("line", 0)), "evidence": str(r.get("evidence", "")),
					"confidence": "confirmed"}
				_broken_refs.append(e)
				continue
		r["resolved_to"] = resolved
		if _file_set.has(resolved):
			continue
		var low := resolved.to_lower()
		if _file_lower.has(low) and str(_file_lower[low]) != resolved:
			var actual := str(_file_lower[low])
			var e2 := {"from": r["from"], "to": resolved, "resolved_to": actual,
				"kind": "case_mismatch",
				"detail": "Name case differs from the real file %s — this breaks on case-sensitive systems" % actual,
				"line": int(r.get("line", 0)), "evidence": str(r.get("evidence", "")),
				"confidence": "confirmed"}
			_broken_refs.append(e2)
			if IMAGE_EXTS.has(resolved.get_extension().to_lower()):
				_missing_textures.append(e2)
			continue
		var entry := {"from": r["from"], "to": to_path, "resolved_to": resolved, "kind": r["kind"],
			"detail": r["detail"], "line": int(r.get("line", 0)),
			"evidence": str(r.get("evidence", "")), "confidence": str(r.get("confidence", _confidence_for(str(r["kind"]))))}
		if is_uid:
			entry["confidence"] = "confirmed"
		_broken_refs.append(entry)
		if IMAGE_EXTS.has(resolved.get_extension().to_lower()):
			_missing_textures.append(entry)


func _build_grouped() -> void:
	_grouped_broken_refs.clear()
	var by_target: Dictionary = {}
	var order: Array[String] = []
	for b in _broken_refs:
		var target := str(b["to"])
		if not by_target.has(target):
			by_target[target] = []
			order.append(target)
		(by_target[target] as Array).append({"from": b["from"], "line": int(b.get("line", 0)),
			"evidence": str(b.get("evidence", "")), "kind": str(b["kind"]),
			"confidence": str(b.get("confidence", ""))})
	order.sort()
	for target in order:
		var refs: Array = by_target[target]
		_grouped_broken_refs.append({"to": target, "count": refs.size(), "referrers": refs})


func _imported_dir_exists() -> bool:
	if imported_dir_override != "":
		return DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(imported_dir_override))
	return DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://.godot/imported"))


func _check_imports() -> void:
	var imported := _imported_dir_exists()
	var sources_with_import: Dictionary = {}
	# Inspect every .import file directly. A leftover .import file
	# with no source is found here, not only from its source.
	for info in _import_files:
		var import_path := str(info["path"])
		var source := str(info["source_file"])
		var dest := str(info["dest"])
		if source != "":
			sources_with_import[source] = import_path
		if source == "" or not _file_set.has(source):
			# Also accept a source that exists with different case as
			# missing for import purposes: Godot needs the exact file.
			if source != "" and FileAccess.file_exists(source) and _file_set.has(source):
				pass
			else:
				_bad_imports.append({"path": import_path, "kind": "missing_source",
					"detail": "Source asset %s does not exist — delete this .import file or restore the source" % (source if source != "" else "(none named)"),
					"source_file": source, "dest": dest, "uid": str(info["uid"]), "importer": str(info["importer"])})
				continue
		if dest != "" and dest.begins_with("res://.godot/"):
			if not imported:
				_import_warnings.append({"path": import_path, "kind": "not_imported_yet",
					"detail": "Godot has not imported this project yet — open the project in the editor once, then check again",
					"source_file": source, "dest": dest})
			elif not FileAccess.file_exists(dest):
				_bad_imports.append({"path": import_path, "kind": "missing_imported_data",
					"detail": "Imported data %s is missing — run an editor import" % dest,
					"source_file": source, "dest": dest})
		if imported and FileAccess.get_modified_time(source) > FileAccess.get_modified_time(import_path):
			# A stale note only counts once an import has run, and
			# not when the imported data is already reported missing.
			var already := false
			for b in _bad_imports:
				if str(b["path"]) == import_path:
					already = true
			if not already:
				_bad_imports.append({"path": import_path, "kind": "stale",
					"detail": "Source asset %s is newer than this .import file — reimport required" % source,
					"source_file": source, "dest": dest})
	for path in _files:
		var ext := path.get_extension().to_lower()
		if not IMPORT_EXTS.has(ext):
			continue
		if sources_with_import.has(path):
			continue
		if FileAccess.file_exists(path + ".import"):
			continue
		if not imported:
			_import_warnings.append({"path": path, "kind": "not_imported_yet",
				"detail": "Godot has not imported this project yet — open the project in the editor once, then check again"})
		else:
			_bad_imports.append({"path": path, "kind": "unimported",
				"detail": "No .import file beside this asset — it will not be exported"})


func _check_sizes() -> void:
	var sized: Array[Dictionary] = []
	for path in _files:
		var n := _file_size(path)
		if n < 0:
			continue
		_total_bytes += n
		sized.append({"path": path, "bytes": n})
		if n > max_size_bytes:
			_oversized.append({"path": path, "bytes": n, "limit": max_size_bytes,
				"included_in_export": false, "brought_in_by": []})
	sized.sort_custom(func(a, b): return int(a["bytes"]) > int(b["bytes"]))
	_largest = sized.slice(0, min(10, sized.size()))
