import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import 'bridge_loader_stub.dart' if (dart.library.io) 'bridge_loader_io.dart';
import 'frb_generated.dart';

/// Convenience initializer for the `open_stitch_core` Rust bridge.
///
/// Safe to call multiple times; subsequent calls are no-ops unless
/// [forceReinit] is set. Pass [externalLibrary] when loading a custom path
/// (for example in desktop VM tests).
class OpenStitchBridge {
  OpenStitchBridge._();

  static bool _initialized = false;

  /// Whether [RustLib] has already been initialized in this isolate.
  static bool get isInitialized => _initialized;

  /// Initializes the `flutter_rust_bridge` runtime for `open_stitch_core`.
  static Future<void> ensureInitialized({
    ExternalLibrary? externalLibrary,
    bool forceReinit = false,
  }) async {
    if (_initialized && !forceReinit) return;
    final lib = externalLibrary ?? findDefaultExternalLibrary();
    await RustLib.init(externalLibrary: lib);
    _initialized = true;
  }
}
