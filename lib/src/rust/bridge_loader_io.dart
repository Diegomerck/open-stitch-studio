import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

String _platformLibraryFileName() {
  if (Platform.isWindows) return 'open_stitch_core.dll';
  if (Platform.isMacOS) return 'libopen_stitch_core.dylib';
  return 'libopen_stitch_core.so';
}

/// Resolves the `open_stitch_core` native dynamic library on desktop platforms.
///
/// Probes next to [Platform.resolvedExecutable] first (for packaged builds),
/// then `rust/open_stitch_core/target/release/` and `target/debug/` (for local
/// development and VM tests).
ExternalLibrary? findDefaultExternalLibrary() {
  final fileName = _platformLibraryFileName();
  final exeDir = File(Platform.resolvedExecutable).parent.path;

  final candidates = <String>[
    '$exeDir${Platform.pathSeparator}$fileName',
    'rust/open_stitch_core/target/release/$fileName',
    'rust/open_stitch_core/target/debug/$fileName',
  ];

  for (final candidate in candidates) {
    final file = File(candidate);
    if (file.existsSync()) {
      return ExternalLibrary.open(file.absolute.path);
    }
  }
  return null;
}
