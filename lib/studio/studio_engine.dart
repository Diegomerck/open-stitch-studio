import 'dart:typed_data';

import '../src/rust/api/bridge_api.dart' as rust_api;
import '../src/rust/geom/boolean.dart';
import '../src/rust/geom/lettering.dart';
import '../src/rust/model/element.dart';
import '../src/rust/model/geometry.dart';
import '../src/rust/model/stitch_plan.dart';
import '../src/rust/open_stitch_bridge.dart';
import '../src/rust/trace/vtracer_engine.dart';

/// Abstraction over `open_stitch_core` so the docked studio can call the real
/// Rust FFI/WASM engine in production and accept deterministic fakes in tests.
abstract class StudioEngine {
  Future<void> initialize();

  Future<VectorDocument> traceImage({
    required List<int> imageBytes,
    required TraceConfig config,
  });

  Future<VectorDocument> importSvg({
    required String svgText,
    required double targetWidthMm,
  });

  Future<StitchPlan> generateStitches({
    required List<StudioObject> objects,
    required MachineConfig machine,
  });

  Future<StitchPlan> generateStitchesFromDocument({
    required VectorDocument doc,
    required StitchParams defaults,
    required MachineConfig machine,
  });

  Future<List<String>> autorouteObjectOrder({
    required List<StudioObject> objects,
  });

  Future<Uint8List> exportPes({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  });

  Future<Uint8List> exportDst({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  });

  Future<Uint8List> exportJef({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  });

  Future<Uint8List> exportExp({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  });

  Future<Uint8List> exportVp3({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  });

  Future<Uint8List> exportXxx({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  });

  Future<Uint8List> exportHus({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  });

  Future<List<Polygon2D>> booleanPolygons({
    required List<Polygon2D> subject,
    required List<Polygon2D> clip,
    required BooleanOpKind op,
  });

  Future<List<PathfinderPiece>> pathfinderPolygons({
    required List<PathfinderLayerInput> layers,
    required PathfinderOpKind op,
  });

  Future<List<Polygon2D>> simplifyPolygons({
    required List<Polygon2D> polygons,
    required double toleranceMm,
  });

  Future<List<Polygon2D>> offsetPolygons({
    required List<Polygon2D> polygons,
    required double deltaMm,
  });

  Future<List<Polygon2D>> expandStrokePolygons({
    required List<Polygon2D> polygons,
    required double strokeWidthMm,
  });

  Future<List<List<Polygon2D>>> knifeCutPolygons({
    required List<Polygon2D> polygons,
    required Point2D cutStart,
    required Point2D cutEnd,
  });

  Future<String> exportSvg({
    required List<StudioObject> objects,
    required String label,
  });

  Future<List<Polygon2D>> generateTextPolygons({
    required String text,
    required TextFontStyle fontStyle,
    required double fontSizeMm,
    required double letterSpacingMm,
    required TextAlignment alignment,
    required double arcAngleDeg,
    required double arcRadiusMm,
    required double originX,
    required double originY,
  });

  Future<SatinRails?> autoConvertToSatin({
    required List<Polygon2D> polygons,
    required double satinWidthMm,
  });
}

/// Default production engine backed directly by `open_stitch_core` via
/// `flutter_rust_bridge` v2 (Windows/macOS/Linux native & Web WASM).
class RustStudioEngine implements StudioEngine {
  const RustStudioEngine();

  @override
  Future<void> initialize() => OpenStitchBridge.ensureInitialized();

  @override
  Future<VectorDocument> traceImage({
    required List<int> imageBytes,
    required TraceConfig config,
  }) async {
    await initialize();
    return rust_api.traceImage(imageBytes: imageBytes, config: config);
  }

  @override
  Future<VectorDocument> importSvg({
    required String svgText,
    required double targetWidthMm,
  }) async {
    await initialize();
    return rust_api.importSvg(svgText: svgText, targetWidthMm: targetWidthMm);
  }

  @override
  Future<StitchPlan> generateStitches({
    required List<StudioObject> objects,
    required MachineConfig machine,
  }) async {
    await initialize();
    return rust_api.generateStitches(objects: objects, machine: machine);
  }

  @override
  Future<StitchPlan> generateStitchesFromDocument({
    required VectorDocument doc,
    required StitchParams defaults,
    required MachineConfig machine,
  }) async {
    await initialize();
    return rust_api.generateStitchesFromDocument(
      doc: doc,
      defaults: defaults,
      machine: machine,
    );
  }

  @override
  Future<List<String>> autorouteObjectOrder({
    required List<StudioObject> objects,
  }) async {
    await initialize();
    return rust_api.autorouteObjectOrder(objects: objects);
  }

  @override
  Future<Uint8List> exportPes({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    await initialize();
    return rust_api.exportPes(
      plan: plan,
      label: label,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  @override
  Future<Uint8List> exportDst({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    await initialize();
    return rust_api.exportDst(
      plan: plan,
      label: label,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  @override
  Future<Uint8List> exportJef({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    await initialize();
    return rust_api.exportJef(
      plan: plan,
      label: label,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  @override
  Future<Uint8List> exportExp({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    await initialize();
    return rust_api.exportExp(
      plan: plan,
      label: label,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  @override
  Future<Uint8List> exportVp3({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    await initialize();
    return rust_api.exportVp3(
      plan: plan,
      label: label,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  @override
  Future<Uint8List> exportXxx({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    await initialize();
    return rust_api.exportXxx(
      plan: plan,
      label: label,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  @override
  Future<Uint8List> exportHus({
    required StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    await initialize();
    return rust_api.exportHus(
      plan: plan,
      label: label,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  @override
  Future<List<Polygon2D>> booleanPolygons({
    required List<Polygon2D> subject,
    required List<Polygon2D> clip,
    required BooleanOpKind op,
  }) async {
    await initialize();
    return rust_api.booleanPolygons(subject: subject, clip: clip, op: op);
  }

  @override
  Future<List<PathfinderPiece>> pathfinderPolygons({
    required List<PathfinderLayerInput> layers,
    required PathfinderOpKind op,
  }) async {
    await initialize();
    return rust_api.pathfinderPolygons(layers: layers, op: op);
  }

  @override
  Future<List<Polygon2D>> simplifyPolygons({
    required List<Polygon2D> polygons,
    required double toleranceMm,
  }) async {
    await initialize();
    return rust_api.simplifyPolygons(
      polygons: polygons,
      toleranceMm: toleranceMm,
    );
  }

  @override
  Future<List<Polygon2D>> offsetPolygons({
    required List<Polygon2D> polygons,
    required double deltaMm,
  }) async {
    await initialize();
    return rust_api.offsetPolygons(
      polygons: polygons,
      deltaMm: deltaMm,
    );
  }

  @override
  Future<List<Polygon2D>> expandStrokePolygons({
    required List<Polygon2D> polygons,
    required double strokeWidthMm,
  }) async {
    await initialize();
    return rust_api.expandStrokePolygons(
      polygons: polygons,
      strokeWidthMm: strokeWidthMm,
    );
  }

  @override
  Future<List<List<Polygon2D>>> knifeCutPolygons({
    required List<Polygon2D> polygons,
    required Point2D cutStart,
    required Point2D cutEnd,
  }) async {
    await initialize();
    return rust_api.knifeCutPolygons(
      polygons: polygons,
      cutStart: cutStart,
      cutEnd: cutEnd,
    );
  }

  @override
  Future<String> exportSvg({
    required List<StudioObject> objects,
    required String label,
  }) async {
    await initialize();
    return rust_api.exportSvg(objects: objects, label: label);
  }

  @override
  Future<List<Polygon2D>> generateTextPolygons({
    required String text,
    required TextFontStyle fontStyle,
    required double fontSizeMm,
    required double letterSpacingMm,
    required TextAlignment alignment,
    required double arcAngleDeg,
    required double arcRadiusMm,
    required double originX,
    required double originY,
  }) async {
    await initialize();
    return rust_api.generateTextPolygons(
      text: text,
      fontStyle: fontStyle,
      fontSizeMm: fontSizeMm,
      letterSpacingMm: letterSpacingMm,
      alignment: alignment,
      arcAngleDeg: arcAngleDeg,
      arcRadiusMm: arcRadiusMm,
      originX: originX,
      originY: originY,
    );
  }

  @override
  Future<SatinRails?> autoConvertToSatin({
    required List<Polygon2D> polygons,
    required double satinWidthMm,
  }) async {
    await initialize();
    return rust_api.autoConvertToSatin(
      polygons: polygons,
      satinWidthMm: satinWidthMm,
    );
  }
}
