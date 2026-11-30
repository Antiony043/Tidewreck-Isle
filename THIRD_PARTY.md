# Third-Party Notices and Licenses

Original Tidewreck Isle / 潮痕孤岛 code and art are licensed under [AGPL-3.0-only](LICENSE). Third-party components remain under their own licenses.

| Component | Use | Source and license |
|---|---|---|
| Godot Engine 4.7.2 Standard | Runtime and editor | MIT; verbatim text in `licenses/Godot.txt`; https://godotengine.org/ |
| GUT 9.7.1 | Development tests | MIT; verbatim text in `addons/gut/LICENSE.md`; https://github.com/bitwes/Gut |
| Noto Sans SC Regular | Game UI font | SIL Open Font License 1.1; verbatim text in `assets/fonts/OFL-NotoSansSC.txt`; source and checksum in `assets/fonts/SOURCE.md` |
| gdtoolkit 4.5.0 | Formatting and linting | Development-only dependency; version pinned in `requirements-dev.txt` and `tools/toolchain.lock.json` |
| Python 3.11+ / Pillow | Rebuilding deterministic art | Development-only dependencies; exact Python package versions are pinned in `requirements-dev.txt`; not bundled as runtime code |

## Original assets

Asset drawing scripts, generated SVG/raster files, synthesized audio and source notes are recorded in the `SOURCE.md` file beside each asset category. No external paid asset packs or third-party audio samples are claimed as bundled unless explicitly recorded there.

## Content scope

The exported game does not include GUT, Python or the Godot editor. Those components appear here only for source review, testing and reproducible asset generation.