# Godot AssetCheck

**One-click pre-export check for Godot 4 projects** — missing textures, bad imports, oversized assets, broken scene references — in the editor with one click, or headless in CI with an exit code.

Think of it as the last checkpoint before you export: the tool scans every file in your project and tells you exactly what would break or bloat the exported game.

## Key features

- **One-click check in the editor** — an **AssetCheck** dock (right side) plus **Project → Tools → AssetCheck: Pre-export Check**. The scan runs automatically when the dock opens and can be re-run any time.
- **Missing textures** — every image referenced by a scene, resource or script (`ext_resource`, string literals, `preload`/`load`) that does not exist on disk. These are the classic "works on my machine, black boxes on the teammate's" failures.
- **Bad imports** — assets with no `.import` file (they will not be exported), `.import` files whose source asset is gone, stale imports (source newer than the `.import` file — reimport required), and `.import` files whose cached data under `.godot/imported/` is missing.
- **Oversized assets** — files over a configurable size limit (default 10 MB), plus a largest-files list so you can see what dominates your package.
- **Broken scene references** — every `res://` reference from scenes, resources, scripts and `project.godot` (main scene, icon) that points at a file that does not exist.
- **Headless CLI with a CI gate** — the exact same scan from the command line, with `--fail-on=textures,imports,oversized,refs,errors` exit codes so a broken project fails your build.
- **Three exports** — an interactive standalone HTML report (search, category filter, problems-only, works offline in any browser), a JSON data file, and a plain-words Markdown report.
- **Built-in plain-words results** — the dock lists every problem grouped by category; double-click a problem to open the file.

## Requirements

- Godot **4.3** (verified). Godot 4.2 is expected to work — the APIs used (`ConfigFile`, `RegEx`, `DirAccess`, `FileAccess`) are all present in 4.2 — but this is to be confirmed by a test run.
- No third-party dependencies. No network access is used at any point.

## Install

1. Copy the `addons/asset_check` folder into your project's `addons/` folder.
2. In Godot: **Project → Project Settings → Plugins**, enable **Godot AssetCheck**.
3. The **AssetCheck** dock appears on the right and runs the check automatically. You can also run it from **Project → Tools → AssetCheck: Pre-export Check**.

## How to use

### In the editor

1. Open the **AssetCheck** dock. The check runs on its own.
2. Read the top line: CLEAN or PROBLEMS FOUND, with counts per category.
3. Work the problem list from the top: missing textures and broken references first (they break the export), then bad imports, then oversized assets.
4. Double-click any problem to open the file. Change the **Size limit** and re-run to tune the oversized check.
5. **Export** saves HTML / JSON / Markdown into `res://asset_check_reports/`.

### From the command line (CI, scripts, pre-commit)

From your project root, with the addon installed:

```sh
godot --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- [options]
```

| Option | Meaning |
|---|---|
| `--out=<dir>` | Output folder as a `res://` path (default `res://asset_check_reports`) |
| `--format=json,md,html` | Which exports to write (default: all three) |
| `--max-size-mb=<n>` | Oversized-asset limit in MB (default 10) |
| `--fail-on=textures,imports,oversized,refs,errors` | Exit with code 2 if any listed problem is found |
| `--help` | Print the option list |

Exit codes: 0 = clean / no `--fail-on` match; 2 = a requested check found a problem; 3 = scanning or writing a report failed; 64 = invalid option.

For local AI, pass `--format=json` and read `asset_check.json` from the output folder. Review the process exit code before using the file; a failed scan can leave reports from a previous run in that folder.

Example CI gate that fails the build on any pre-export problem:

```sh
godot --headless --path . --script res://addons/asset_check/cli/ac_cli.gd -- --fail-on=textures,imports,oversized,refs,errors
```

## What counts as a problem

| Category | Raised when |
|---|---|
| Missing texture | A referenced `res://` path with an image extension (png, jpg, webp, svg, …) does not exist |
| Bad import — `unimported` | An importable asset (image, audio, font, model, video) has no `.import` file beside it |
| Bad import — `missing_source` | A `.import` file's `source_file` does not exist |
| Bad import — `stale` | The source asset is newer than its `.import` file |
| Bad import — `missing_imported_data` | The cached file under `.godot/imported/` named by the `.import` remap does not exist (after an import has run) |
| Oversized asset | A file is larger than the size limit (default 10 MB) |
| Broken reference | Any `ext_resource` path, `preload`/`load`/`extends` string, complete `res://` literal, the main scene or the project icon points at a missing file |

References are collected from `.tscn`/`.tres` (`[ext_resource]` lines plus complete `res://` string literals), `.gd` (`preload()`/`load()`, quoted `extends`, `res://` literals) and `project.godot` (main scene, icon). Relative script paths are resolved against the referencing file. `uid://` references are not resolved in v1.

## This repo's layout

```
addons/asset_check/            the plugin (copy this into your project)
  plugin.cfg, plugin.gd        editor entry point
  core/ac_scanner.gd           the pre-export scan (no editor APIs)
  core/ac_report.gd            JSON / Markdown / HTML exporters
  ui/ac_dock.gd                the editor dock
  cli/ac_cli.gd                headless command-line check
  templates/report_template.html  standalone interactive HTML report
demo/                          a fixture project with deliberate problems
tests/test_scanner.gd          the test suite (scans the fixture)
tests/run_tests.sh             the full gate
project.godot                  the demo project (plugin enabled)
```

The root of this repo is itself a Godot project: open it and the dock scans the `demo/` fixture, which deliberately contains a scene referencing a missing texture (`ghost.png`) and a missing script (`missing_script.gd`).

## Tests

```sh
sh tests/run_tests.sh /path/to/godot
```

The gate imports the project (Godot itself then reports the fixture's missing files as engine errors — expected), runs the scanner suite over the fixture plus temporary import/size cases, runs the CLI in all three formats, and verifies the `--fail-on` CI gate exits with code 2 on the fixture and 0 when nothing matches, and that invalid options exit 64.

## Troubleshooting

- **A file I load at run time is flagged broken.** Its path is probably built from pieces at run time. Either reference it once through a literal `preload()` or `res://` string, or treat the flag as a prompt to check, not proof.
- **Everything is flagged unimported after a fresh clone.** Run the editor once (or `godot --headless --path . --import`) so Godot generates the `.import` files, then re-run the check.
- **The dock is empty.** Project → Project Settings → Plugins: make sure the plugin is enabled, then press **▶ Pre-export check**.
- **Binary `.scn` / `.res` files.** Their contents are not parsed in v1; the scan lists them under scan errors instead of guessing.

## Privacy and network behaviour

Everything runs locally, in the editor or headless Godot process. The tool reads your project files and writes only the reports you ask for, into your project. Nothing is uploaded, tracked, or sent anywhere. There are no accounts and no update checks.

## Limitations and known issues

- Text-format scenes, resources, scripts and `.import` files only; binary `.scn`/`.res` contents are reported as unparsed, never guessed.
- C# (`.cs`) files are counted, but their contents are not parsed for references in v1.
- Run-time-built path strings cannot be followed (see Troubleshooting).
- `uid://` references are not resolved in v1.
- The stale-import check compares file modification times; copying a project without preserving mtimes can produce false stale flags (reimport to clear them).
- Editor behaviour (dock interaction, double-click to open) is verified by code inspection and a headless editor import; a hands-on editor session is still owed.

## License

MIT — see `LICENSE`.

## Credits

Built for Godot 4. Uses only the Godot engine's own APIs; no third-party code. Sibling tools: [SceneFit](https://github.com/SeanShaffer88/SceneFit) and [SceneDependencyMap](https://github.com/SeanShaffer88/SceneDependencyMap).
