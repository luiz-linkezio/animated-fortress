# Animated Fortress

A Dwarf Fortress (Steam) mod that animates every creature on the map, and the weather and liquids
around them. Humanoids walk, fight and work
with moving arms, legs and tools; beasts step, flap, slither or squash according to the body the game
gives them, so modded and generated creatures are covered too; vermin flutter when they move. A
creature that is standing still and doing nothing stays still.

Water ripples along its current, magma bubbles, rain and snow fall, smoke, miasma, mist and dust
churn, and a cave-in drops rubble. (The game already animates flames; the mod churns the smoke over them.)

Visual only: it changes no raws and nothing in your save.

**Status:** first test version. Tested on Linux only (DF 53.18, DFHack 53.18-r1).

## Requirements

[DFHack](https://store.steampowered.com/app/2346660/DFHack/).

## Install from a release

Unzip the release into the `mods` folder of your Dwarf Fortress data folder, so that
`mods/animated_fortress/info.txt` exists.

In the DFHack console: `animated-fortress [status|on|off|demo]`. `demo` makes every creature in view
perform an animation.

## Development

- Design and limits: [docs/design.md](docs/design.md) (Portuguese).
- Offline checks: `lua mod/tests/run.lua`.
- In-game testbed (Docker, isolated copy of the game): scripts in `testbed/`.

### Branches

`main` → `dev` → `feature/*`. Start a feature branch from `dev`; merge back the other way:
`feature/*` → `dev` (pull request) → `main` (release pull request).

### Releases

Every merge of `dev` into `main` is tagged `vX.Y.Z` and published as a GitHub release, with the
version also set in `mod/info.txt`. The release asset is built with:

```sh
git archive --prefix=animated_fortress/ -o animated_fortress-vX.Y.Z.zip vX.Y.Z:mod info.txt scripts_modinstalled
```
