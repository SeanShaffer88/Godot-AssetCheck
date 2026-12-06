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

var _files: Array[String] = []
var _refs: Array[Dictionary] = []
var _ref_keys: Dictionary = {}
var _missing_textures: Array[Dictionary] = []
var _bad_imports: Array[Dictionary] = []
var _oversized: Array[Dictionary] = []
var _broken_refs: Array[Dictionary] = []
var _largest: Array[Dictionary] = []
var _errors: Array[Dictionary] = []
var _total_bytes: int = 0
var _main_scene: String = ""
var _sizes: Dictionary = {}


func scan() -> Dictionary:
	_files.clear()
	_refs.clear()
	_ref_keys.clear()
	_missing_textures.clear()
	_bad_imports.clear()
	_oversized.clear()
	_broken_refs.clear()
	_largest.clear()
	_errors.clear()
	_sizes.clear()
	_total_bytes = 0
	_main_scene = ""

	_walk("res://", _files)
	_files.sort()

	for path in _files:
		var ext := path.get_extension().to_lower()
		if ext == "tscn" or ext == "tres":
			_parse_text_resource(path)
		elif ext == "gd":
			_parse_script(path)
		elif ext == "import":
			_parse_import_file(path)

	_parse_project_settings()
	_resolve_refs()
	_check_imports()
	_check_sizes()

	var counts := {"scene": 0, "script": 0, "asset": 0, "resource": 0, "other": 0}
	for path in _files:
		counts[_classify(path)] += 1

	var clean := _missing_textures.is_empty() and _bad_imports.is_empty() and _oversized.is_empty() and _broken_refs.is_empty() and _errors.is_empty()
	return {
		"summary": {
			"files": _files.size(),
			"scenes": counts["scene"],
			"scripts": counts["script"],
			"assets": counts["asset"],
			"resources": counts["resource"],
			"total_bytes": _total_bytes,
			"missing_textures": _missing_textures.size(),
			"bad_imports": _bad_imports.size(),
			"oversized": _oversized.size(),
			"broken_refs": _broken_refs.size(),
			"errors": _errors.size(),
			"clean": clean,
		},
		"main_scene": _main_scene,
		"missing_textures": _missing_textures,
		"bad_imports": _bad_imports,
		"oversized": _oversized,
		"largest": _largest,
		"broken_refs": _broken_refs,
		"errors": _errors,
		"settings": {"max_size_bytes": max_size_bytes},
	}


func _walk(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var full := dir_path.path_join(name)
		if dir.current_is_dir():
			if not SKIP_DIRS.has(name):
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


func _add_ref(from_path: String, to_path: String, kind: String, detail: String = "") -> void:
	if from_path == "" or to_path == "":
		return
	if not to_path.begins_with("res://"):
		return
	var key := from_path + "\n" + to_path + "\n" + kind
	if _ref_keys.has(key):
		return
	_ref_keys[key] = true
	_refs.append({"from": from_path, "to": to_path, "kind": kind, "detail": detail})


func _parse_text_resource(path: String) -> void:
	var text := _read_text(path)
	if text == "":
		return
	for line in text.split("\n"):
		if line.begins_with("[ext_resource"):
			var target := _extract_quoted(line, "path")
			if target != "":
				_add_ref(path, target, "ext_resource", _extract_quoted(line, "type"))
	var re := _regex("\"(res://[^\"]+)\"")
	for m in re.search_all(text):
		if _looks_like_file(m.get_string(1)):
			_add_ref(path, m.get_string(1), "resource_ref", "string literal")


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
	var re_load := _regex("(preload|load)\\s*\\(\\s*\"([^\"]+)\"")
	for m in re_load.search_all(text):
		_add_ref(path, _resolve_script_ref(path, m.get_string(2)), m.get_string(1), "code reference")
	var re_extends := _regex("(?m)^\\s*extends\\s+\"([^\"]+)\"")
	var mp := re_extends.search(text)
	if mp != null:
		_add_ref(path, _resolve_script_ref(path, mp.get_string(1)), "extends", "base script")
	var re_literal := _regex("\"(res://[^\"]+)\"")
	for m in re_literal.search_all(text):
		if _looks_like_file(m.get_string(1)):
			_add_ref(path, m.get_string(1), "string_ref", "string literal — check for dynamic load()")


func _parse_import_file(path: String) -> void:
	_read_text(path)


func _parse_project_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("res://project.godot") != OK:
		_errors.append({"path": "res://project.godot", "error": "Could not parse project.godot"})
		return
	if cfg.has_section("application"):
		var main = cfg.get_value("application", "run/main_scene", "")
		if typeof(main) == TYPE_STRING and main != "":
			_main_scene = main
			_add_ref("res://project.godot", main, "main_scene", "application/run/main_scene")
		var icon = cfg.get_value("application", "config/icon", "")
		if typeof(icon) == TYPE_STRING and icon != "":
			_add_ref("res://project.godot", icon, "project_ref", "application/config/icon")


func _resolve_refs() -> void:
	for r in _refs:
		var to_path: String = r["to"]
		if FileAccess.file_exists(to_path):
			continue
		var entry := {"from": r["from"], "to": to_path, "kind": r["kind"], "detail": r["detail"]}
		_broken_refs.append(entry)
		if IMAGE_EXTS.has(to_path.get_extension().to_lower()):
			_missing_textures.append(entry)


func _check_imports() -> void:
	for path in _files:
		var ext := path.get_extension().to_lower()
		if not IMPORT_EXTS.has(ext):
			continue
		var import_file := path + ".import"
		if not FileAccess.file_exists(import_file):
			_bad_imports.append({"path": path, "kind": "unimported", "detail": "No .import file beside this asset — it will not be exported"})
			continue
		var text := _read_text(import_file)
		if text == "":
			continue
		var source := ""
		var dest := ""
		for line in text.split("\n"):
			if source == "" and line.begins_with("source_file="):
				source = _extract_quoted(line, "source_file")
			if dest == "" and line.begins_with("path="):
				dest = _extract_quoted(line, "path")
		if source != "" and not FileAccess.file_exists(source):
			_bad_imports.append({"path": import_file, "kind": "missing_source", "detail": "Source asset %s does not exist" % source})
			continue
		if source != "" and FileAccess.get_modified_time(source) > FileAccess.get_modified_time(import_file):
			_bad_imports.append({"path": import_file, "kind": "stale", "detail": "Source asset %s is newer than this .import file — reimport required" % source})
		if dest != "" and dest.begins_with("res://.godot/") and DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://.godot/imported")) and not FileAccess.file_exists(dest):
			_bad_imports.append({"path": import_file, "kind": "missing_imported_data", "detail": "Imported data %s is missing — run an editor import" % dest})


func _check_sizes() -> void:
	var sized: Array[Dictionary] = []
	for path in _files:
		var n := _file_size(path)
		if n < 0:
			continue
		_total_bytes += n
		sized.append({"path": path, "bytes": n})
		if n > max_size_bytes:
			_oversized.append({"path": path, "bytes": n, "limit": max_size_bytes})
	sized.sort_custom(func(a, b): return int(a["bytes"]) > int(b["bytes"]))
	_largest = sized.slice(0, min(10, sized.size()))
