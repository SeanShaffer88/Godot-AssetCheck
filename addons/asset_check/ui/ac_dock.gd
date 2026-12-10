## Godot AssetCheck — editor dock.
## Built in code (no .tscn to break). Every control has a tooltip.
## The check itself is the shared core operation (ac_scanner.gd);
## this file is only presentation.
@tool
extends Control

signal open_file_requested(path: String)

const Scanner := preload("res://addons/asset_check/core/ac_scanner.gd")
const Report := preload("res://addons/asset_check/core/ac_report.gd")

var _result: Dictionary = {}
var _summary: Label
var _issues: ItemList
var _details: Label
var _size_box: SpinBox
var _issue_paths: Array[String] = []


func _ready() -> void:
	name = "AssetCheck"
	custom_minimum_size = Vector2(420, 300)
	_build_ui()
	call_deferred("rescan")


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 6)
	add_child(root)

	var bar := HBoxContainer.new()
	root.add_child(bar)
	var run_btn := Button.new()
	run_btn.text = "▶ Pre-export check"
	run_btn.tooltip_text = "Scan the whole project for missing textures, bad imports, oversized assets and broken references"
	run_btn.pressed.connect(rescan)
	bar.add_child(run_btn)

	var size_label := Label.new()
	size_label.text = "Size limit (MB):"
	size_label.tooltip_text = "Assets larger than this are flagged as oversized"
	bar.add_child(size_label)
	_size_box = SpinBox.new()
	_size_box.min_value = 0.1
	_size_box.max_value = 10240.0
	_size_box.step = 0.1
	_size_box.value = 10.0
	_size_box.tooltip_text = "Assets larger than this are flagged as oversized"
	bar.add_child(_size_box)

	var exp := MenuButton.new()
	exp.text = "Export"
	exp.tooltip_text = "Save the report into res://asset_check_reports/"
	exp.get_popup().add_item("HTML", 0)
	exp.get_popup().add_item("JSON", 1)
	exp.get_popup().add_item("Markdown", 2)
	exp.get_popup().id_pressed.connect(func(id: int) -> void: _export(["html", "json", "md"][id]))
	bar.add_child(exp)

	_summary = Label.new()
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_summary)

	_issues = ItemList.new()
	_issues.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_issues.item_activated.connect(func(index: int) -> void:
		if index >= 0 and index < _issue_paths.size():
			open_file_requested.emit(_issue_paths[index]))
	root.add_child(_issues)

	_details = Label.new()
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.text = "Run the check to see details. Double-click a problem to open the file."
	root.add_child(_details)


func rescan() -> void:
	var scanner := Scanner.new()
	scanner.max_size_bytes = int(_size_box.value * 1048576.0)
	_result = scanner.scan()
	var s: Dictionary = _result["summary"]
	var status_text := "PROBLEMS FOUND"
	if str(s.get("status", "")) == "clean":
		status_text = "CLEAN — ready to export"
	elif str(s.get("status", "")) == "incomplete":
		status_text = "INCOMPLETE — the scan could not check everything"
	_summary.text = "%s — %d files, %d missing textures, %d bad imports, %d oversized, %d broken refs, %d errors, %d incomplete, preset %s, project %d bytes, estimated export %d bytes" % [
		status_text,
		s["files"], s["missing_textures"], s["bad_imports"], s["oversized"], s["broken_refs"], s["errors"], int(s.get("incomplete", 0)), str(s.get("export_preset_name", "")), int(s.get("project_bytes", s["total_bytes"])), int(s.get("export_estimate_bytes", 0))]
	_issues.clear()
	_issue_paths.clear()
	_add_group("Missing textures", _result["missing_textures"], func(m): return "%s → %s (%s)" % [m["from"], m["to"], m["kind"]])
	_add_group("Bad imports", _result["bad_imports"], func(b): return "%s — %s: %s" % [b["path"], b["kind"], b["detail"]])
	_add_group("Oversized assets", _result["oversized"], func(o): return "%s — %d bytes (limit %d, in export %s, brought in by %s)" % [o["path"], o["bytes"], o["limit"], str(bool(o.get("included_in_export", false))), ", ".join(PackedStringArray(o.get("brought_in_by", [])))])
	_add_group("Broken references", _result["broken_refs"], func(m): return "%s line %d → %s (%s, %s)" % [m["from"], int(m.get("line", 0)), m["to"], m["kind"], str(m.get("confidence", ""))])
	_add_group("Import warnings", _result.get("import_warnings", []), func(b): return "%s — %s: %s" % [b["path"], b["kind"], b["detail"]])
	_add_group("Incomplete", _result.get("incomplete", []), func(e): return "%s — %s" % [e["path"], e["error"]])
	_add_group("Scan errors", _result["errors"], func(e): return "%s — %s" % [e["path"], e["error"]])
	if _issues.item_count == 0:
		_issues.add_item("No problems found.")
		_issue_paths.append("")


func _add_group(title: String, items: Array, format: Callable) -> void:
	if items.is_empty():
		return
	_issues.add_item("— %s (%d) —" % [title, items.size()])
	_issue_paths.append("")
	for item in items:
		_issues.add_item("   " + format.call(item))
		var path: String = item.get("path", item.get("from", ""))
		_issue_paths.append(path)


func _export(format: String) -> void:
	if _result.is_empty():
		rescan()
	var out_dir := "res://asset_check_reports"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	var name: String = {"html": "asset_check_report.html", "json": "asset_check.json", "md": "asset_check_report.md"}[format]
	var content: String = {"html": Report.to_html(_result), "json": Report.to_json(_result), "md": Report.to_markdown(_result)}[format]
	var f := FileAccess.open(out_dir.path_join(name), FileAccess.WRITE)
	if f == null:
		_details.text = "Could not write " + out_dir.path_join(name)
		return
	f.store_string(content)
	f.close()
	_details.text = "Wrote " + out_dir.path_join(name)
