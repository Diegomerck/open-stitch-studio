# Open Stitch Studio

An offline-first, open-source embroidery digitizing studio built with Flutter targeting **Web (PWA)** and **Desktop (Windows / macOS / Linux)**.

All image quantization, vector tracing, stitch generation, and binary `.PES` encoding run in **100% pure Dart** with no Python backend or network calls required.

## v0.1 4-Step Workflow

1. **Import**: Load a PNG or JPG image from disk (or try the built-in multi-color sample emblem).
2. **Clean Colors**: Quantize the image into `N` solid colors (`2–8` slider) using deterministic K-Means++ with dark linework protection (**Snap Darkest → #20 Black** and **Outline Boost** 1-px morphological closing to bridge 1–2 px gaps in thin black strokes), mapped to the canonical 64-color Brother thread palette.
3. **Generate Stitches**: Trace closed color regions (including holes) into simplified polygons using directed boundary tracing and closed-ring Ramer–Douglas–Peucker simplification (configurable **Min Region Size**, default `0.05%`, while preserving all quantized color layers), then generate stitches ordered by **greedy nearest-neighbor** traversal within each layer (rendering dark outline layers last on top of fills):
   - **Running Stitch** outlines (even step subdivision)
   - **Tatami Fill** scanlines (parallel clipped rows, default `0.40 mm` density, adjustable `0.25–1.00 mm`, per-layer angles auto-offset `45°, 135°, 0°, 90°`, boustrophedon ordering, 3-row brick stagger, and **Edge-Run Underlay**)
   - **Both (Fill + Outline)** mode combining Tatami fill with a clean perimeter running-stitch outline
   - **Satin Column** zig-zag borders (adjustable width `0.8–6.0 mm`, density `0.25–1.00 mm`, perpendicular normals, and optional **Center-Walk Underlay**)
   - **Per-component thin dark outline detection** so wide dark shapes (ear tips, pupils) get fill while thin dark strokes (mouth, linework, toes) automatically stitch as clean Running Stitch strokes
4. **Preview & Export**: Inspect the result in a zoomable/pannable `CustomPainter` canvas with grid, hoop bounds, jump connectors, polygon outlines, needle drops, and per-layer visibility toggles. Export a binary Brother **`.PES` (`#PES0001` with embedded 512-byte PEC block & 48×38 thumbnails)**.

## Project Structure

```text
lib/
  main.dart
  models/
    design.dart             # EmbroideryDesign & DesignBounds
    stitch_object.dart      # Point2D, Polygon2D, ThreadColor, StitchObject
    stitch_point.dart       # StitchPoint & StitchType (stitch/jump/trim)
  pipeline/
    color_quantizer.dart    # Pure-Dart K-Means++ quantizer (package:image)
    vectorizer.dart         # Directed-edge tracer & closed-ring RDP simplifier
    stitch_generator.dart   # Running Stitch & Tatami Fill generators
  exporters/
    exporter_base.dart      # EmbroideryExporter interface
    brother_palette.dart    # 64-color Brother thread RGB palette & matcher
    pes_exporter.dart       # Binary #PES0001 + embedded PEC exporter
  ui/
    home_screen.dart        # 4-step studio orchestrator & file picker I/O
    stitch_canvas.dart      # Zoom/pan CustomPainter stitch preview
    properties_panel.dart   # Context-aware step inspector & layer toggles
test/
  pes_exporter_test.dart    # Header, PEC offset, palette & encoding tests
  stitch_generator_test.dart # Running/Tatami & end-to-end pipeline tests
```

## Getting Started

```bash
# Install dependencies
flutter pub get

# Run static analysis
flutter analyze

# Run unit tests
flutter test

# Run on Web (Chrome) or Desktop
flutter run -d chrome
flutter run -d windows   # or macos / linux

# Build Web PWA
flutter build web

# Build offline-first PWA for GitHub Pages deployment
flutter build web --release --base-href "/open-stitch-studio/" --pwa-strategy offline-first
```

### Deploying to GitHub Pages

Run the `--base-href "/open-stitch-studio/" --pwa-strategy offline-first` build command above and publish the contents of `build/web/` to your `gh-pages` branch (or GitHub Actions Pages artifact). All digitizing and `.PES` export runs 100% client-side offline in the browser.

## Dependencies

- [`image`](https://pub.dev/packages/image) — pure-Dart PNG/JPG decoding, resizing, and preview encoding.
- [`file_picker`](https://pub.dev/packages/file_picker) — cross-platform image import and binary `.pes` save/download across Web and Desktop.

## License

MIT — see [LICENSE](LICENSE).
