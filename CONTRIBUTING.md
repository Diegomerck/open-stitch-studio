# Contributing to Open Stitch Studio

Thank you for contributing to Open Stitch Studio!

## Architecture Boundaries

- **Keep the core 100% pure Dart**: Files inside `lib/models/`, `lib/pipeline/`, and `lib/exporters/` must **never** import `package:flutter`, `dart:ui`, or `dart:io`. This guarantees offline compatibility on Web (WASM/JS) and Desktop and fast headless unit testing.
- **No external backends**: Do not introduce Python services, native binaries, or remote API calls for core digitizing or exporting.
- **Immutable models**: Prefer `const` constructors and `copyWith` helpers in `lib/models/`.

## Adding a New Embroidery Exporter

1. Create a new file in `lib/exporters/` extending `EmbroideryExporter` (`lib/exporters/exporter_base.dart`).
2. Implement `formatName`, `fileExtension`, and `Uint8List export(EmbroideryDesign design)`.
3. Export only `design.visibleObjects` so UI layer toggles stay consistent between preview and output.
4. Add unit tests verifying binary headers, offsets, and stitch encoding in `test/`.

## Code Quality & Pull Request Checklist

Before opening a pull request, run:

```bash
dart format lib test
flutter analyze
flutter test
flutter build web
```

Ensure all checks pass with zero errors and zero warnings, and preserve the MIT `LICENSE` header.
