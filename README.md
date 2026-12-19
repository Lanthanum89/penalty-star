# Penalty Star

A penalty game for young children, made with Godot 4.7. A target sweeps across the goal: tap to shoot where it is. Corners are harder to save.

<p align="center">
  <img src="docs/screenshots/aim.png" width="240" alt="Aiming: the target sweeps across the goal while the lion keeper waits">
  <img src="docs/screenshots/goal.png" width="240" alt="A goal: the lion dives the wrong way and confetti flies">
  <img src="docs/screenshots/end.png" width="240" alt="End screen: score out of five stars, with Easy, Medium and Hard buttons">
</p>

<p align="center">
  <img src="docs/screenshots/landscape.png" width="736" alt="The game in a landscape window">
</p>

## Play

- Android: download the latest APK from [Releases](https://github.com/Lanthanum89/penalty-star/releases/latest). New APKs are only built on request (see Build).
- Web: the GitHub Pages site (installable as a PWA).

## Develop

Open the folder in Godot 4.7. Test with:

    godot --headless -s tests/selftest.gd

To refresh the README screenshots, run the same test without `--headless` and copy the ones you want from the output folder into `docs/screenshots`:

    godot -s tests/selftest.gd -- --shots=/tmp/shots

## Make it easier or harder

Hold Easy, Medium or Hard on the end screen for a second and a half to change level (or use the left and right arrow keys). A short tap on one plays again, like a tap anywhere else, so a child can't change it by accident. The choice is saved for next time, and new players start on Medium.

The speaker in the top corner of the end screen turns sound off and on. It also needs a hold, and is saved with the level.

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
