## Godot AssetCheck — headless pre-export check.
## Usage (from the root of YOUR Godot project, with this addon installed):
##   godot --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- [options]
## Options:
##   --out=<dir>        output folder, res:// path (default res://asset_check_reports)
##   --format=<list>    comma list: json,md,html (default all three)
##   --max-size-mb=<n>  oversized-asset limit in MB (default 10)
##   --fail-on=<list>   comma list: textures,imports,oversized,refs,errors
##                      exit code 2 if a confirmed problem in a listed
##                      category is found (CI gate)
##   --preset=<name>    export preset to check (default: first Android
##                      preset, else the first preset)
##   --include-heuristic  heuristic findings also block with --fail-on
##   --warn-only        never block: exit 0, reports still written.
##                      Use this mode first on a project such as
##                      FrostVein. Turn the gate on after a clean run.
## Exit codes: 0 clean / no --fail-on match, 2 a --fail-on problem, 3 scan or output failed, 64 invalid options.
extends SceneTree

const Scanner := preload("res://addons/asset_check/core/ac_scanner.gd")
const Report := preload("res://addons/asset_check/core/ac_report.gd")
const FORMATS := ["json", "md", "html"]
const RISKS := ["textures", "imports", "oversized", "refs", "errors"]
const USAGE := "Options: --out=<dir> --format=json,md,html --max-size-mb=<positive number> --fail-on=textures,imports,oversized,refs,errors --preset=<name> --include-heuristic --warn-only"


func _usage_error(message: String) -> void:
	printerr("AC: ", message, "\n", USAGE)
	quit(64)


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := "res://asset_check_reports"
	var formats: Array[String] = ["json", "md", "html"]
	var fail_on: Array[String] = []
	var warn_only := false
	var include_heuristic := false
	var scanner = Scanner.new()

	for arg in args:
		if arg.begins_with("--out="):
			out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--format="):
			formats.assign(arg.trim_prefix("--format=").split(","))
			for format in formats:
				if not FORMATS.has(format):
					_usage_error("unknown export format: " + format)
					return
		elif arg.begins_with("--fail-on="):
			fail_on.assign(arg.trim_prefix("--fail-on=").split(","))
			for risk in fail_on:
				if not RISKS.has(risk):
					_usage_error("unknown risk: " + risk)
					return
		elif arg.begins_with("--preset="):
			var preset := arg.trim_prefix("--preset=")
			if preset.is_empty():
				_usage_error("--preset requires a preset name")
				return
			scanner.preset_name = preset
		elif arg == "--warn-only":
			warn_only = true
		elif arg == "--include-heuristic":
			include_heuristic = true
		elif arg.begins_with("--max-size-mb="):
			var limit := arg.trim_prefix("--max-size-mb=")
			if not limit.is_valid_float() or float(limit) <= 0:
				_usage_error("--max-size-mb requires a positive number")
				return
			scanner.max_size_bytes = int(float(limit) * 1048576.0)
		elif arg == "--help" or arg == "-h":
			print("Godot AssetCheck CLI — see the header of ac_cli.gd for options.")
			quit(0)
			return
		else:
			_usage_error("unknown option: " + arg)
			return

	if out_dir.is_empty():
		_usage_error("--out requires a directory")
		return
	var result: Dictionary = scanner.scan()
	if (result["errors"] as Array).size() > 0 and int(result["summary"]["files"]) == 0:
		printerr("AC: scan produced no files — are you running this inside a Godot project?")
		quit(3)
		return

	var dir_error := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	if dir_error != OK:
		printerr("AC: could not create output directory ", out_dir)
		quit(3)
		return
	var wrote: Array[String] = []
	if formats.has("json"):
		if _write(out_dir.path_join("asset_check.json"), Report.to_json(result)):
			wrote.append("asset_check.json")
	if formats.has("md"):
		if _write(out_dir.path_join("asset_check_report.md"), Report.to_markdown(result)):
			wrote.append("asset_check_report.md")
	if formats.has("html"):
		if _write(out_dir.path_join("asset_check_report.html"), Report.to_html(result)):
			wrote.append("asset_check_report.html")

	for format in FORMATS:
		if formats.has(format):
			if not wrote.any(func(filename): return filename.ends_with("." + format)):
				quit(3)
				return

	var s: Dictionary = result["summary"]
	print("AC check: %s — %d files, %d missing textures, %d bad imports, %d oversized, %d broken refs, %d errors, %d incomplete, preset %s, project %d bytes, estimated export %d bytes" % [
		str(s.get("status", "problems")).to_upper(), s["files"], s["missing_textures"], s["bad_imports"], s["oversized"], s["broken_refs"], s["errors"], int(s.get("incomplete", 0)), str(s.get("export_preset_name", "")), int(s.get("project_bytes", s["total_bytes"])), int(s.get("export_estimate_bytes", 0))])
	for w in wrote:
		print("AC wrote: ", out_dir.path_join(w))

	var failed := false
	if not warn_only:
		if fail_on.has("textures") and _has_blocking(result["missing_textures"], include_heuristic): failed = true
		if fail_on.has("imports") and not (result["bad_imports"] as Array).is_empty(): failed = true
		if fail_on.has("oversized") and not (result["oversized"] as Array).is_empty(): failed = true
		if fail_on.has("refs") and _has_blocking(result["broken_refs"], include_heuristic): failed = true
		if fail_on.has("errors") and not (result["errors"] as Array).is_empty(): failed = true
	quit(2 if failed else 0)


func _has_blocking(items: Array, include_heuristic_flag: bool) -> bool:
	for item in items:
		if include_heuristic_flag:
			return true
		if str(item.get("confidence", "confirmed")) == "confirmed":
			return true
		# Old entries with no confidence field count as confirmed.
		if not item.has("confidence"):
			return true
	return false


func _write(path: String, content: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("AC: could not write ", path)
		return false
	f.store_string(content)
	f.flush()
	var write_error := f.get_error()
	f.close()
	if write_error != OK:
		printerr("AC: could not finish writing ", path)
	return write_error == OK
