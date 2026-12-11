# Penalty Star

A penalty game for young children. A target sweeps across the goal: tap to shoot where it is. Corners are harder to save.

Built with Babylon.js 9.37.2 (loaded from jsDelivr), no build step. Installable as a PWA; after the first visit it works offline.

## Run locally

    python3 -m http.server 8000

## Make it easier or harder

Change `AIM_SPEED`, `SPEED_UP`, `SAVE_MIDDLE` and `SAVE_CORNER` at the top of `game.js`. Lower is easier.

## Deploy

Pushing to `main` publishes to GitHub Pages. In the repo settings, set Pages > Source to "GitHub Actions".
