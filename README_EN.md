<div align="center">
  <img src="assets/ui/title_island.svg" alt="Tidewreck Isle" width="360" />
  <h1>Tidewreck Isle</h1>
  <p><a href="README.md">简体中文</a> | English</p>
  <p>Author: <a href="https://github.com/Antiony043">Antiony043</a></p>
  <p>
    <img src="https://img.shields.io/badge/version-0.1.0-blue" alt="version" />
    <img src="https://img.shields.io/badge/license-AGPL--3.0--only-green" alt="license" />
    <img src="https://img.shields.io/badge/engine-Godot%204.7.2-478cbf" alt="engine" />
    <img src="https://img.shields.io/badge/platform-Windows%20%7C%20Web-2f6f62" alt="platform" />
  </p>
</div>

A top-down hard-pixel single-player island survival adventure. Wash ashore on Cape Lantern Island, recover what the tide leaves behind, secure water and shelter, explore eight regions, restore an abandoned relay, and decide whether to board the rescue boat or stay and make the island a home.

> This repository is the **2026-11-30 contest source snapshot**. Official Windows/Web playtest builds, the ModelScope Space entry, and presentation materials are maintained through the submission page. See the source setup below.
>
> Compatibility note: the internal project id in `project.godot` keeps an earlier identifier so existing local save directories remain stable. The public title is **Tidewreck Isle / 潮痕孤岛**.

## Playtest & Access

- Read [PLAYTEST.md](PLAYTEST.md) for the opening route, controls, facility states, saves, and known boundaries.
- This repository contains the runnable Godot project, deterministic asset sources, tests, and engineering tools, but not the Windows/Web binaries.
- To run from source, use the quick start below. The first bootstrap creates a Git-ignored `.local/` tool directory.

## Core Experience

- **Survival first**: water, food, warmth, rest, injury, and recovery, with containers exposing their actual contents.
- **Crafting and camps**: crafting, building, repair, farming, fishing, trapping, cooking, firing facilities, and readable facility states.
- **Eight-region exploration**: coast, woodland, old fishing village, wetlands, ridge, relay station, quarry, and Blacktide estuary, revealed through the map and journal.
- **Optional escape**: restore the relay, book a weather window, signal from the rescue bay, hold the bay, then leave by boat or stay.
- **Unified presentation**: hard-pixel characters, buildings, map, inventory, workstations, and ending art share one visual language.
- **Dual-platform project**: one Godot project exports a standalone Windows build and a single-threaded Web build with no external gameplay backend.

## Controls

| Action | Key |
| --- | --- |
| Move | `WASD` / arrow keys |
| Sprint / sneak | `Shift` / `Ctrl` |
| Interact | `F` |
| Inventory | `E` |
| Use one item / rotate build | `R` |
| Craft | `C` |
| Build camp facility | `B` |
| Map / journal | `M` / `J` |
| Lighting | `L` |
| Quick save / open quick slot | `F5` / `F9` |
| Pause / settings | `Esc` |

Left click or double click never auto-eats or auto-drinks. Select an item, bind it to the six-slot quickbar, then press `R` to use it explicitly.

## Quick Start

Requirements: Windows x86_64, PowerShell 5.1+, Python 3.11+, and Git. `tools/bootstrap.ps1` installs pinned Godot 4.7.2 Standard, GUT 9.7.1, Python dependencies, and export templates into `.local/`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/bootstrap.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 run
```

Open the editor:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 editor
```

## Build & Verification

```powershell
# Documentation/resource navigation, tooling tests, formatting, lint, and engine type checks
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 check

# Daily directed GUT run; use the full unfiltered suite only for cross-system issues or final candidates
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 test -TestPath res://tests/integration/test_departure.gd

# Export production Windows / single-threaded Web builds
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 export -Platform Windows
powershell -NoProfile -ExecutionPolicy Bypass -File tools/project.ps1 export -Platform Web
```

Exports refresh `BUILD` and `SHA256SUMS.txt` with the source commit, content version, payload sizes, and SHA256 values. `smoke` only proves standalone startup and exit; it does not replace input, visual, save, audio, or performance validation.

## Repository Layout

```text
src/       gameplay, session, rules, UI, world, and saves
scenes/    Godot scenes
data/      item, recipe, building, and ecology definitions
assets/    hard-pixel art, deterministic drawing sources, audio, fonts, and source notes
tests/     GUT unit/integration tests and engineering-tool tests
tools/     pinned toolchain, checks, exports, and public snapshot export
```

- <a href="ARCHITECTURE.md">ARCHITECTURE.md</a>: technical ownership, state boundaries, and recovery
- <a href="GAME_DESIGN.md">GAME_DESIGN.md</a>: full gameplay, regions, facilities, and acceptance scope
- [PLAYTEST.md](PLAYTEST.md): playtest route and feedback details
- [THIRD_PARTY.md](THIRD_PARTY.md): third-party components, fonts, and licenses

## Technology

- Godot 4.7.2 Standard, statically typed GDScript, Compatibility renderer
- 1280x720 world viewport, nearest-neighbor hard-pixel sampling, deterministic SVG/drawing sources
- GUT 9.7.1, gdtoolkit 4.5.0, Python 3.11+
- Standalone Windows x86_64 and single-threaded Web exports

## Current Scope

This snapshot covers the playable opening survival loop, exploration, workstations, inventory/quickbar, map/journal, facility production and repair, relay restoration, rescue booking, bay signaling, and ending systems. Long-term balance, deep per-region island coverage, full natural two-ending regression, target-platform performance, and accessibility validation are still in progress. Submission materials will state the verified scope precisely.

## License

Copyright (C) 2026 [Antiony043](https://github.com/Antiony043).

Original project code and original art are licensed under the [GNU Affero General Public License v3.0 only](LICENSE) (`AGPL-3.0-only`). You may use, modify, and distribute the project under that license; if you make a modified version available over a network, AGPL requires you to offer its corresponding source to users.

Third-party engines, test frameworks, and fonts remain under their own licenses; see [THIRD_PARTY.md](THIRD_PARTY.md) and the `SOURCE.md` files beside assets.

## AI Collaboration Disclosure

The project was built through human-directed Codex/AI coding sessions. AI assisted with code, tests, documentation, deterministic pixel-art generation, and debugging. Product decisions, runtime evidence, file selection, and final submission remain human-controlled. This repository contains no credentials, player saves, or private development history.