# Penalty Star

A penalty game for young children, made with Godot 4.7. A target sweeps across the goal: tap to shoot where it is. Corners are harder to save.

## Play

- Android: no APK is built by default (see Build).
- Web: the GitHub Pages site (installable as a PWA).

## Develop

Open the folder in Godot 4.7. Test with:

    godot --headless -s tests/selftest.gd

## Make it easier or harder

Pick Easy, Medium or Hard on the end screen (or use the left and right arrow keys). The choice is saved for next time, and new players start on Medium.

- **Easy**: slow target that never leaves the goal, and the lion rarely saves.
- **Medium**: a little faster, the target can just clip the posts, and the lion saves more often.
- **Hard**: the original game.

To tune a level, change its numbers in `LEVELS` at the top of `main.gd`. Lower is easier.

## Build

Pushing to `main` runs the tests and deploys the web version. An APK is only built when you run the workflow by hand (Actions > Build and deploy > Run workflow) and tick "Also build and release the Android APK".

`debug.keystore` is a debug-only signing key (standard password `android`), kept in the repo so new APKs install over old ones. Use a separate, private key before publishing to any app store.

## Artwork

The player and lion are from my T1D Football Academy project.

## Licence

MIT, see `LICENSE`.
