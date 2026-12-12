# Godot AssetCheck Roadmap

[Version 1.1.0](CHANGELOG.md) checks resource IDs and exact file names. It also estimates what an export preset will include. The estimate is not a finished APK size.

## Next

- Test the add-on inside the Godot editor with a real project. Check that opening a result takes you to the correct file and line, and that a rescan clears fixed results.
- Run the existing [test suite](README.md#tests) on Godot 4.2 before claiming support for it.
- Compare the report with actual Android exports that include or exclude selected folders. Explain any meaningful differences without treating the estimate as exact.
- Keep proven missing files separate from guesses. Show what the scan cannot read.
