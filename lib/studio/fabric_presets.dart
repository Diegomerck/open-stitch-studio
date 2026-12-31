import '../src/rust/model/element.dart';
import 'studio_models.dart';

/// Standard embroidery fabric stabilization profiles that apply sensible
/// underlay, pull compensation, and stitch density defaults without locking
/// manual slider overrides.
enum FabricPresetId {
  cotton,
  pique,
  fleece,
  cap,
  knit;

  static FabricPresetId? fromId(String? raw) {
    if (raw == null) return null;
    for (final id in FabricPresetId.values) {
      if (id.name == raw) return id;
    }
    return null;
  }
}

class FabricPreset {
  const FabricPreset({
    required this.id,
    required this.tatamiEdgeRunUnderlay,
    required this.tatamiUnderlay,
    required this.tatamiUnderlayInsetMm,
    required this.tatamiUnderlaySpacingMm,
    required this.tatamiPullCompMm,
    required this.tatamiRowSpacingMm,
    required this.satinCenterWalkUnderlay,
    required this.satinContourUnderlay,
    required this.satinZigzagUnderlay,
    required this.satinContourInsetMm,
    required this.satinZigzagSpacingMm,
    required this.satinPullCompMm,
    required this.satinSpacingMm,
  });

  final FabricPresetId id;
  final bool tatamiEdgeRunUnderlay;
  final bool tatamiUnderlay;
  final double tatamiUnderlayInsetMm;
  final double tatamiUnderlaySpacingMm;
  final double tatamiPullCompMm;
  final double tatamiRowSpacingMm;
  final bool satinCenterWalkUnderlay;
  final bool satinContourUnderlay;
  final bool satinZigzagUnderlay;
  final double satinContourInsetMm;
  final double satinZigzagSpacingMm;
  final double satinPullCompMm;
  final double satinSpacingMm;

  /// Applies this fabric profile's underlay, pull compensation, and row density
  /// defaults onto [current] while preserving user angle, satin width, method,
  /// max stitch length, lock stitches, and bean repeats.
  StitchParams applyToParams(StitchParams current) => copyStitchParams(
        current,
        edgeRunUnderlay: tatamiEdgeRunUnderlay,
        tatamiUnderlay: tatamiUnderlay,
        tatamiUnderlayInsetMm: tatamiUnderlayInsetMm,
        tatamiUnderlaySpacingMm: tatamiUnderlaySpacingMm,
        pullCompMm: tatamiPullCompMm,
        rowSpacingMm: tatamiRowSpacingMm,
        satinCenterWalkUnderlay: satinCenterWalkUnderlay,
        satinContourUnderlay: satinContourUnderlay,
        satinZigzagUnderlay: satinZigzagUnderlay,
        satinContourInsetMm: satinContourInsetMm,
        satinZigzagSpacingMm: satinZigzagSpacingMm,
        satinPullCompMm: satinPullCompMm,
        satinSpacingMm: satinSpacingMm,
      );
}

class FabricPresets {
  const FabricPresets._();

  static const FabricPreset cotton = FabricPreset(
    id: FabricPresetId.cotton,
    tatamiEdgeRunUnderlay: true,
    tatamiUnderlay: false,
    tatamiUnderlayInsetMm: 0.6,
    tatamiUnderlaySpacingMm: 1.4,
    tatamiPullCompMm: 0.20,
    tatamiRowSpacingMm: 0.42,
    satinCenterWalkUnderlay: true,
    satinContourUnderlay: false,
    satinZigzagUnderlay: false,
    satinContourInsetMm: 0.4,
    satinZigzagSpacingMm: 2.0,
    satinPullCompMm: 0.15,
    satinSpacingMm: 0.40,
  );

  static const FabricPreset pique = FabricPreset(
    id: FabricPresetId.pique,
    tatamiEdgeRunUnderlay: true,
    tatamiUnderlay: true,
    tatamiUnderlayInsetMm: 0.6,
    tatamiUnderlaySpacingMm: 1.2,
    tatamiPullCompMm: 0.35,
    tatamiRowSpacingMm: 0.38,
    satinCenterWalkUnderlay: true,
    satinContourUnderlay: false,
    satinZigzagUnderlay: true,
    satinContourInsetMm: 0.4,
    satinZigzagSpacingMm: 1.8,
    satinPullCompMm: 0.30,
    satinSpacingMm: 0.38,
  );

  static const FabricPreset fleece = FabricPreset(
    id: FabricPresetId.fleece,
    tatamiEdgeRunUnderlay: true,
    tatamiUnderlay: true,
    tatamiUnderlayInsetMm: 0.5,
    tatamiUnderlaySpacingMm: 1.0,
    tatamiPullCompMm: 0.45,
    tatamiRowSpacingMm: 0.36,
    satinCenterWalkUnderlay: true,
    satinContourUnderlay: true,
    satinZigzagUnderlay: true,
    satinContourInsetMm: 0.35,
    satinZigzagSpacingMm: 1.6,
    satinPullCompMm: 0.40,
    satinSpacingMm: 0.36,
  );

  static const FabricPreset cap = FabricPreset(
    id: FabricPresetId.cap,
    tatamiEdgeRunUnderlay: true,
    tatamiUnderlay: true,
    tatamiUnderlayInsetMm: 0.5,
    tatamiUnderlaySpacingMm: 1.1,
    tatamiPullCompMm: 0.40,
    tatamiRowSpacingMm: 0.38,
    satinCenterWalkUnderlay: true,
    satinContourUnderlay: true,
    satinZigzagUnderlay: true,
    satinContourInsetMm: 0.4,
    satinZigzagSpacingMm: 1.7,
    satinPullCompMm: 0.35,
    satinSpacingMm: 0.38,
  );

  static const FabricPreset knit = FabricPreset(
    id: FabricPresetId.knit,
    tatamiEdgeRunUnderlay: true,
    tatamiUnderlay: true,
    tatamiUnderlayInsetMm: 0.7,
    tatamiUnderlaySpacingMm: 1.4,
    tatamiPullCompMm: 0.40,
    tatamiRowSpacingMm: 0.44,
    satinCenterWalkUnderlay: true,
    satinContourUnderlay: true,
    satinZigzagUnderlay: false,
    satinContourInsetMm: 0.4,
    satinZigzagSpacingMm: 1.9,
    satinPullCompMm: 0.35,
    satinSpacingMm: 0.42,
  );

  static const List<FabricPreset> all = [
    cotton,
    pique,
    fleece,
    cap,
    knit,
  ];

  static FabricPreset byId(FabricPresetId id) => switch (id) {
        FabricPresetId.cotton => cotton,
        FabricPresetId.pique => pique,
        FabricPresetId.fleece => fleece,
        FabricPresetId.cap => cap,
        FabricPresetId.knit => knit,
      };
}
