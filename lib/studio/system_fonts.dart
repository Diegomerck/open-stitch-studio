import 'dart:typed_data';

import 'system_fonts_stub.dart' if (dart.library.io) 'system_fonts_io.dart'
    as impl;

/// Discovered local system font file entry (`.ttf` / `.otf`).
class SystemFontEntry {
  const SystemFontEntry({
    required this.name,
    required this.path,
  });

  final String name;
  final String path;
}

/// Lists available `.ttf`/`.otf` fonts on desktop platforms (returns empty on Web).
Future<List<SystemFontEntry>> discoverSystemFonts() => impl.discoverSystemFonts();

/// Reads bytes for a discovered system font path (returns `null` on Web/missing).
Future<Uint8List?> readSystemFontBytes(String path) => impl.readSystemFontBytes(path);
