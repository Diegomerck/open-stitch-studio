# Agent Guide — Open Stitch Studio

This file provides repository-specific conventions and architectural invariants for AI coding agents working on `open_stitch_studio`.

> **Architectural Blueprint**: See [STUDIO_BLUEPRINT.md](STUDIO_BLUEPRINT.md) for the complete target architecture, Ink/Stitch porting map, docked UI layout, Keep-vs-Scrap inventory, and 4-phase build order.

## Target Architecture (Wilcom / Inkscape-Style Docked Studio + Rust Core)

`open_stitch_studio` is pivoting from its v0.1 4-step pure-Dart wizard into a **docked embroidery digitizing studio** (Flutter Material 3 UI) powered by an offline **Rust core (`rust/open_stitch_core/`)** exposed via `flutter_rust_bridge` v2 for Desktop (Windows/macOS/Linux) and Web (WASM).

### Core Invariants

1. **Rust Engine Owns Geometry, Tracing, Stitch Math & Export (`rust/open_stitch_core/`)**:
   - **Tracing**: `vtracer` 1.0 (`hierarchical: cutout` seam-free + `watershed` / `color-cluster`) at full resolution with hybrid dark-detail rescue, plus vector SVG import.
   - **Geometry & Offsetting**: Exact polygon buffering/offsetting (`geo` / `i_overlay` or `clipper2`) and Zhao-Saalfeld `even_running_stitch`.
   - **Stitch Generation** (ported from `../inkstitch-ref/lib/`):
     - **Tatami Fill**: Origin-aligned grating, 4-row stagger, directional pull compensation (skipping thin dark ink outlines by default), Eulerian fill stitch graph + Hierholzer traversal, `rstar`-indexed interior underpathing, multi-angle inset Tatami underlay, Edge-Run underlay, and automatic dense/perimeter handling for small details (`< 25 mm²`).
     - **Satin Columns**: Two-rail + cross-rung (`flattened_sections`) ladder model, automatic rail alignment, 2-pass adaptive perpendicular spacing (`plot_points_on_rails`), push/pull compensation, sawtooth short-stitch insetting, long-stitch splitting, and Center-Walk / Contour / Zigzag (German) underlay.
     - **Routing & Lock Stitches**: Shortest-path + DFS underpathing / MST jump minimization across same-color objects, plus automatic tie-in / tie-off lock stitches around trims and color changes.
   - **Export**: `libembroidery` C FFI via `build.rs` (primary `.PES` `#PES0001`, enabling `.DST`, `.JEF`, `.EXP`, `.VP3`), respecting the canonical 64-color Brother PEC thread palette (`1..64`).
   - **FFI Boundary**: Keep `flutter_rust_bridge` calls coarse-grained, async, and immutable (returning packed `Float32List` / `Uint8List` stitch buffers so Flutter paints at 60 fps).

2. **Flutter Docked Studio Layer (`lib/`)**:
   - **UI Shell**: Persistent docked workspace — Top Menu/Mode Bar, Left Vertical Drawing & Digitizing Toolbar, Center Infinite Millimeter Hoop Canvas, Right Split Color-Object Sequence List + Context-Sensitive Properties Inspector, and Bottom Status Bar.
   - **Kept Foundations**:
     - `lib/l10n/app_strings.dart` — pure-Dart localization (**default Español**, full English parity, beginner-friendly embroidery tooltips).
     - `lib/models/machine_preset.dart` — pure-Dart machine profiles (**default Brother SE600 `100 × 100 mm`**), hoop overflow detection, and `maxStitchLengthMm` limits.
     - `lib/main.dart` (`buildLightTheme()` / `buildDarkTheme()`), `lib/ui/app_settings.dart`, `lib/ui/settings_screen.dart`, `lib/ui/machine_preset_selector.dart`.
     - `lib/exporters/brother_palette.dart` — canonical 64-color Brother thread palette (mirrored in Rust).
   - **Transition Rule (Phases 1–2)**: Keep existing pure-Dart `lib/models/`, `lib/pipeline/`, and `lib/exporters/` free of `package:flutter`, `dart:ui`, and `dart:io` imports and keep all existing Flutter tests green until Phase 3–4 switches the UI to `open_stitch_core` and retires `lib/pipeline/` + `web/vtracer/`.

3. **Binary `.PES` (`#PES0001`) Format Invariants**:
   - Bytes `0..7`: ASCII `#PES0001`.
   - Bytes `8..11`: `uint32 LE` offset pointing directly to the 512-byte PEC header starting with `LA:`.
   - PEC Header (`pecOffset .. pecOffset + 511`, exact 512 bytes):
     - `[0..2]`: `LA:`
     - `[3..18]`: 16-byte uppercase ASCII label, space-padded (`0x20`)
     - `[19]`: `0x0D`
     - `[32..35]`: `0xFF, 0x00, 0x06, 0x26`
     - `[48]`: `colorCount - 1`
     - `[49 .. 49 + colorCount - 1]`: 1-based Brother palette indices (`1..64`)
     - Remainder padded with `0x20`.
   - PEC Stitch Header (`pecOffset + 512 .. pecOffset + 531`, 20 bytes):
     - `[2..4]`: `uint24 LE` `graphicOffset = 20 + stitchBytes.length`.
   - Relative stitch moves:
     - 1-byte short form (`v & 0x7F`) for normal stitches where `-64 <= v <= 63`.
     - 2-byte long form (`0x80 | flag | ((v >> 8) & 0x0F)`, `v & 0xFF`) with `flag = 0x00` (long stitch), `0x10` (jump `0x90`), or `0x20` (trim `0xA0`).
     - Deltas exceeding `±2047` are subdivided into intermediate jump moves.
     - Color change markers: `0xFE, 0xB0, <0x02|0x01 alternating>`.
     - End marker: `0xFF`.

4. **Package & Repository Rules**:
   - `file_picker` v13+ uses static `FilePicker.pickFiles(...)` (returns `Future<List<PlatformFile>>`) and `FilePicker.saveFile(fileName:, bytes:, ...)`.
   - Keyboard shortcuts (`Delete` / `Backspace`, single-key tool shortcuts) must NEVER fire when an `EditableText` (`TextField` / `TextFormField`) has focus.
   - Keep `LICENSE` untouched.

## Verification Commands

```powershell
# Rust core (once rust/open_stitch_core exists in Phase 1+)
cargo test --manifest-path rust/open_stitch_core/Cargo.toml

# Flutter workspace
git diff LICENSE
flutter analyze
flutter test
flutter build web --release --base-href "/open-stitch-studio/"
```
