# Changelog

## 1.1.0

- Fix the HTML report.
- The report script now uses the scan data as data.
- The script does not parse the data as text.
- A script close tag in the data does not break the page.
- The test gate runs the report script.
- The gate can also load the report in a headless browser.
- Find a leftover .import file with no source file.
- The scan reads each .import file on its own.
- A fresh project gives a warning, not a bad import.
- The warning kind is `not_imported_yet`.
- Resolve `uid://` links.
- A `uid://` link with no target is a broken link.
- Check the exact case of each file name.
- A name with the wrong case is a broken link.
- Skip a folder that has a `.gdignore` file.
- Mark a folder that the scan cannot open as incomplete.
- A scan with an incomplete area is not clean.
- Read the export preset file.
- Use `--preset=<name>` to pick a preset.
- The report shows the project size.
- The report shows an export size estimate.
- The estimate is not an APK size.
- An oversized file shows the chain that brings it into the export.
- Each link report shows the source file and the line.
- Each link report shows the source line text.
- Reports group links by the missing target.
- Each link report shows a confidence value.
- A proven link has the value `confirmed`.
- A text guess has the value `heuristic`.
- Only proven reports block the gate.
- Use `--include-heuristic` to let text guesses block the gate.
- Use `--warn-only` to write reports and exit with code 0.
- Add clean and broken fixture projects.
- Add a script that tests both fixture projects.

## 1.0.0

- Initial release: one-click pre-export check in the editor (AssetCheck dock + Project → Tools menu) and headless CLI with `--fail-on` CI gate (exit codes 0/2/3/64).
- Checks: missing textures, bad imports (unimported / missing source / stale / missing imported data), oversized assets with configurable limit, broken scene/script/project references.
- Exports: interactive standalone HTML report, JSON data, Markdown report.
- Demo fixture project and full test gate (`tests/run_tests.sh`).
