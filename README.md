# Penalty Star

A tap-to-shoot penalty game for young children. Five shots, a friendly keeper, lots of confetti.

Built with Babylon.js 9.37.2 (loaded from jsDelivr), no build step. Installable as a PWA; after the first visit it works offline.

## Run locally

    python3 -m http.server 8000

## Make it easier or harder

Change `SAVE_CHANCE` at the top of `game.js` (0 = always scores).

## Deploy

Pushing to `main` publishes to GitHub Pages. In the repo settings, set Pages > Source to "GitHub Actions".
