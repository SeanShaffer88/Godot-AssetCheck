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


static func to_markdown(result: Dictionary) -> String:
	var s: Dictionary = result["summary"]
	var lines: Array[String] = []
	lines.append("# Godot AssetCheck — pre-export report")
	lines.append("")
	lines.append("Main scene: `%s`" % str(result["main_scene"]))
	lines.append("")
	lines.append("**Result: %s**" % ("CLEAN — ready to export" if bool(s["clean"]) else "PROBLEMS FOUND"))
	lines.append("")
	lines.append("## Summary")
	lines.append("")
	lines.append("| Count | What |")
	lines.append("|---|---|")
	lines.append("| %d | files scanned |" % int(s["files"]))
	lines.append("| %s | total project size |" % _fmt_bytes(int(s["total_bytes"])))
	lines.append("| %d | missing textures |" % int(s["missing_textures"]))
	lines.append("| %d | bad imports |" % int(s["bad_imports"]))
	lines.append("| %d | oversized assets (limit %s) |" % [int(s["oversized"]), _fmt_bytes(int(result["settings"]["max_size_bytes"]))])
	lines.append("| %d | broken references |" % int(s["broken_refs"]))
	lines.append("| %d | scan errors |" % int(s["errors"]))
	lines.append("")
	lines.append("## Missing textures (%d)" % (result["missing_textures"] as Array).size())
	lines.append("")
	if (result["missing_textures"] as Array).is_empty():
		lines.append("None — every referenced image exists.")
	else:
		for m in result["missing_textures"]:
			lines.append("- `%s` references missing texture `%s` (%s)" % [m["from"], m["to"], m["kind"]])
	lines.append("")
	lines.append("## Bad imports (%d)" % (result["bad_imports"] as Array).size())
	lines.append("")
	if (result["bad_imports"] as Array).is_empty():
		lines.append("None — every importable asset has a healthy .import file.")
	else:
		for b in result["bad_imports"]:
			lines.append("- `%s` — %s: %s" % [b["path"], b["kind"], b["detail"]])
	lines.append("")
	lines.append("## Oversized assets (%d)" % (result["oversized"] as Array).size())
	lines.append("")
	if (result["oversized"] as Array).is_empty():
		lines.append("None over the limit.")
	else:
		for o in result["oversized"]:
			lines.append("- `%s` — %s (limit %s)" % [o["path"], _fmt_bytes(int(o["bytes"])), _fmt_bytes(int(o["limit"]))])
	lines.append("")
	lines.append("## Largest files")
	lines.append("")
	for l in result["largest"]:
		lines.append("- %s — `%s`" % [_fmt_bytes(int(l["bytes"])), l["path"]])
	lines.append("")
	lines.append("## Broken references (%d)" % (result["broken_refs"] as Array).size())
	lines.append("")
	if (result["broken_refs"] as Array).is_empty():
		lines.append("None — every referenced file exists.")
	else:
		for m in result["broken_refs"]:
			lines.append("- `%s` references missing `%s` (%s)" % [m["from"], m["to"], m["kind"]])
	lines.append("")
	lines.append("## Scan errors (%d)" % (result["errors"] as Array).size())
	lines.append("")
	for e in result["errors"]:
		lines.append("- `%s` — %s" % [e["path"], e["error"]])
	if (result["errors"] as Array).is_empty():
		lines.append("None.")
	lines.append("")
	return "\n".join(lines)


static func to_html(result: Dictionary) -> String:
	var data := to_json(result)
	if FileAccess.file_exists(TEMPLATE_PATH):
		var f := FileAccess.open(TEMPLATE_PATH, FileAccess.READ)
		if f != null:
			var tpl := f.get_as_text()
			f.close()
			return tpl.replace("__AC_DATA__", data).replace("__AC_TITLE__", "Godot AssetCheck")
	return "<!doctype html><meta charset=\"utf-8\"><title>Godot AssetCheck</title><h1>Godot AssetCheck</h1><p>The interactive template file is missing, so here is the raw scan data:</p><pre>" + data.xml_escape() + "</pre>"
