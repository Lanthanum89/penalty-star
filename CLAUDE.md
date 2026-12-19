# Penalty Star

A penalty shoot-out game for children aged about four to seven. Godot 4.7, one script (`main.gd`), sound made in code.

## Test

Godot on the main dev machine is the Flatpak, not on PATH:

    flatpak run org.godotengine.Godot --headless --path . --import
    flatpak run org.godotengine.Godot --headless --path . -s tests/selftest.gd

Expect `FAILURES: 0` and no `SCRIPT ERROR` lines. An "ObjectDB instances were leaked" warning at exit is sound effects still playing at quit, and is harmless.

Importing rewrites `project.godot`. Undo it with `git checkout -- project.godot` and never commit that change.

Screenshots: run the tests without `--headless` and add `-- --shots=DIR`. The Flatpak has its own private `/tmp`, so DIR must be under `$HOME`.

## Deploy and build

- Pushing to `main` deploys the live site (GitHub Pages). Work on a branch and open a pull request.
- The APK build is manual only: run the workflow by hand and tick "Also build and release the Android APK". Only do this when asked.
- `debug.keystore` is intentional. It is a debug-only key with the standard password (`android`), kept in the repo so new APKs install over old ones. Leave it alone.
- Leave `version/code=1` and `version/name="1.0"` in `export_presets.cfg`: the workflow rewrites them.
