import 'dart:typed_data';

import '../models/design.dart';

/// Base contract for binary embroidery format exporters.
abstract class EmbroideryExporter {
  const EmbroideryExporter();

  /// Human-readable format name (e.g. `Brother PES`).
  String get formatName;

  /// Lowercase file extension without a leading dot (e.g. `pes`).
  String get fileExtension;

  /// Serializes [design] into format-compliant raw bytes.
  Uint8List export(EmbroideryDesign design);
}
