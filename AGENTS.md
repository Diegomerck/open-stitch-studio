# Agent Guide — Open Stitch Studio

This file provides repository-specific conventions and invariants for AI coding agents working on `open_stitch_studio`.

## Core Invariants

1. **Pure-Dart Core (`lib/models/`, `lib/pipeline/`, `lib/exporters/`)**:
   - Do NOT import `package:flutter`, `dart:ui`, or `dart:io` in these directories.
   - All processing runs 100% offline in pure Dart using `package:image` only.
2. **Modular Layout**:
   - `lib/models/` — immutable data models (`design.dart`, `stitch_object.dart`, `stitch_point.dart`).
   - `lib/pipeline/` — image quantization (`color_quantizer.dart`), boundary tracing (`vectorizer.dart`), and stitch generation (`stitch_generator.dart`).
   - `lib/exporters/` — exporter interface (`exporter_base.dart`), canonical 64-color Brother thread palette (`brother_palette.dart`), and binary `.PES` exporter (`pes_exporter.dart`).
   - `lib/ui/` — Flutter Material 3 UI (`home_screen.dart`, `stitch_canvas.dart`, `properties_panel.dart`).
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
4. **Package APIs**:
   - `file_picker` v13+ uses static `FilePicker.pickFiles(...)` (returns `Future<List<PlatformFile>>`) and `FilePicker.saveFile(fileName:, bytes:, ...)`.
   - Keep `LICENSE` untouched.

## Verification Commands

```bash
flutter analyze
flutter test
flutter build web
```
