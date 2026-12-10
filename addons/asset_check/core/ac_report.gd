## Godot AssetCheck — report exporters (JSON, Markdown, HTML).
## Same operation as the editor dock and CLI: takes a scanner result
## Dictionary and renders it. No editor-only APIs.
extends RefCounted

const TEMPLATE_PATH := "res://addons/asset_check/templates/report_template.html"


static func to_json(result: Dictionary) -> String:
	return JSON.stringify(result, "\t")


static func _fmt_bytes(n: int) -> String:
	if n >= 1048576:
		return "%.1f MB" % (n / 1048576.0)
	if n >= 1024:
		return "%.1f KB" % (n / 1024.0)
	return "%d B" % n


static func _status_text(result: Dictionary) -> String:
	var s: Dictionary = result.get("summary", {})
	var status := str(s.get("status", ""))
	if status == "clean" or (status == "" and bool(s.get("clean", false))):
		return "CLEAN — ready to export"
	if status == "incomplete":
		return "INCOMPLETE — the scan could not check everything"
	return "PROBLEMS FOUND"


static func _arr(result: Dictionary, key: String) -> Array:
	var v = result.get(key, [])
	return v if v is Array else []


static func to_markdown(result: Dictionary) -> String:
	var s: Dictionary = result["summary"]
	var lines: Array[String] = []
	lines.append("# Godot AssetCheck — pre-export report")
	lines.append("")
	lines.append("Main scene: `%s`" % str(result.get("main_scene", "")))
	lines.append("")
	lines.append("**Result: %s**" % _status_text(result))
	lines.append("")
	lines.append("## Summary")
	lines.append("")
	var exp: Dictionary = result.get("export", {})
	lines.append("- Export preset: `%s` (%s)" % [str(s.get("export_preset_name", exp.get("preset_name", ""))), str(s.get("export_preset_platform", exp.get("preset_platform", "")))])
	lines.append("- Project folder size: %s" % _fmt_bytes(int(s.get("project_bytes", s.get("total_bytes", 0)))))
	lines.append("- Estimated export size: %s" % _fmt_bytes(int(s.get("export_estimate_bytes", exp.get("estimate_bytes", 0)))))
	lines.append("- The estimate is not an APK size.")
	lines.append("- An APK also has the engine binary.")
	lines.append("- Compression changes the final size.")
	lines.append("")
	lines.append("| Count | What |")
	lines.append("|---|---|")
	lines.append("| %d | files scanned |" % int(s.get("files", 0)))
	lines.append("| %s | total project size |" % _fmt_bytes(int(s.get("total_bytes", 0))))
	lines.append("| %s | estimated export size |" % _fmt_bytes(int(s.get("export_estimate_bytes", 0))))
	lines.append("| %d | missing textures |" % int(s.get("missing_textures", 0)))
	lines.append("| %d | bad imports |" % int(s.get("bad_imports", 0)))
	lines.append("| %d | import warnings |" % int(s.get("import_warnings", 0)))
	lines.append("| %d | oversized assets (limit %s) |" % [int(s.get("oversized", 0)), _fmt_bytes(int(result["settings"]["max_size_bytes"]))])
	lines.append("| %d | broken references |" % int(s.get("broken_refs", 0)))
	lines.append("| %d | scan errors |" % int(s.get("errors", 0)))
	lines.append("| %d | incomplete areas |" % int(s.get("incomplete", 0)))
	lines.append("")
	lines.append("## Missing textures (%d)" % _arr(result, "missing_textures").size())
	lines.append("")
	if _arr(result, "missing_textures").is_empty():
		lines.append("None — every referenced image exists.")
	else:
		for m in result["missing_textures"]:
			lines.append("- `%s` line %d references missing texture `%s` (%s, %s)" % [m["from"], int(m.get("line", 0)), m["to"], m["kind"], str(m.get("confidence", ""))])
			if str(m.get("evidence", "")) != "":
				lines.append("  - Source: `%s`" % str(m["evidence"]))
	lines.append("")
	lines.append("## Bad imports (%d)" % _arr(result, "bad_imports").size())
	lines.append("")
	if _arr(result, "bad_imports").is_empty():
		lines.append("None — every importable asset has a healthy .import file.")
	else:
		for b in result["bad_imports"]:
			lines.append("- `%s` — %s: %s" % [b["path"], b["kind"], b["detail"]])
	lines.append("")
	lines.append("## Import warnings (%d)" % _arr(result, "import_warnings").size())
	lines.append("")
	if _arr(result, "import_warnings").is_empty():
		lines.append("None.")
	else:
		for b in result["import_warnings"]:
			lines.append("- `%s` — %s: %s" % [b["path"], b["kind"], b["detail"]])
	lines.append("")
	lines.append("## Oversized assets (%d)" % _arr(result, "oversized").size())
	lines.append("")
	if _arr(result, "oversized").is_empty():
		lines.append("None over the limit.")
	else:
		for o in result["oversized"]:
			var inc := bool(o.get("included_in_export", false))
			lines.append("- `%s` — %s (limit %s) — in export: %s" % [o["path"], _fmt_bytes(int(o["bytes"])), _fmt_bytes(int(o["limit"])), "yes" if inc else "no"])
			var brought: Array = o.get("brought_in_by", [])
			if inc and not brought.is_empty():
				var names: Array[String] = []
				for x in brought:
					names.append(str(x))
				lines.append("  - Brought in by: %s" % ", ".join(PackedStringArray(names)))
	lines.append("")
	lines.append("## Largest files")
	lines.append("")
	for l in _arr(result, "largest"):
		lines.append("- %s — `%s`" % [_fmt_bytes(int(l["bytes"])), l["path"]])
	lines.append("")
	lines.append("## Broken references, grouped by missing target (%d)" % _arr(result, "broken_refs").size())
	lines.append("")
	var grouped: Array = _arr(result, "grouped_broken_refs")
	if grouped.is_empty():
		lines.append("None — every referenced file exists.")
	else:
		for g in grouped:
			lines.append("### Missing: `%s` (%d report(s))" % [g["to"], int(g["count"])])
			lines.append("")
			for ref in g["referrers"]:
				lines.append("- `%s` line %d (%s, %s)" % [ref["from"], int(ref.get("line", 0)), ref["kind"], str(ref.get("confidence", ""))])
				if str(ref.get("evidence", "")) != "":
					lines.append("  - Source: `%s`" % str(ref["evidence"]))
			lines.append("")
	lines.append("## Incomplete (%d)" % _arr(result, "incomplete").size())
	lines.append("")
	if _arr(result, "incomplete").is_empty():
		lines.append("None — the scan checked every folder.")
	else:
		for e in result["incomplete"]:
			lines.append("- `%s` — %s" % [e["path"], e["error"]])
	lines.append("")
	lines.append("## Scan errors (%d)" % _arr(result, "errors").size())
	lines.append("")
	for e in _arr(result, "errors"):
		lines.append("- `%s` — %s" % [e["path"], e["error"]])
	if _arr(result, "errors").is_empty():
		lines.append("None.")
	lines.append("")
	return "\n".join(lines)


static func to_html(result: Dictionary) -> String:
	var data := to_json(result)
	var safe_data := data.replace("</", "<\\/")
	if FileAccess.file_exists(TEMPLATE_PATH):
		var f := FileAccess.open(TEMPLATE_PATH, FileAccess.READ)
		if f != null:
			var tpl := f.get_as_text()
			f.close()
			return tpl.replace("__AC_DATA__", safe_data).replace("__AC_TITLE__", "Godot AssetCheck")
	return "<!doctype html><meta charset=\"utf-8\"><title>Godot AssetCheck</title><h1>Godot AssetCheck</h1><p>The interactive template file is missing, so here is the raw scan data:</p><pre>" + data.xml_escape() + "</pre>"
