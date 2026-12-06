# Changelog

## 1.0.0

- Initial release: one-click pre-export check in the editor (AssetCheck dock + Project → Tools menu) and headless CLI with `--fail-on` CI gate (exit codes 0/2/3/64).
- Checks: missing textures, bad imports (unimported / missing source / stale / missing imported data), oversized assets with configurable limit, broken scene/script/project references.
- Exports: interactive standalone HTML report, JSON data, Markdown report.
- Demo fixture project and full test gate (`tests/run_tests.sh`).
