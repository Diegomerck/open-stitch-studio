import 'dart:math' as math;

import 'stitch_point.dart';

/// Stitch generation strategy applied to a closed vector region.
enum StitchFillType {
  /// Traces polygon perimeters with evenly subdivided running stitches.
  runningStitch,

  /// Fills polygon interiors with parallel scanlines clipped to the shape.
  tatamiFill,

  /// Fills polygon interiors with Tatami scanlines followed by a clean
  /// perimeter running-stitch outline.
  fillAndOutline,

  /// Generates a perpendicular zig-zag Satin column along polygon contours.
  satin;

  /// Human-readable label for UI controls.
  String get displayLabel => switch (this) {
        StitchFillType.runningStitch => 'Running',
        StitchFillType.tatamiFill => 'Tatami',
        StitchFillType.fillAndOutline => 'Fill + Outline',
        StitchFillType.satin => 'Satin',
      };

  /// Whether this fill mode uses scanline stitch angle.
  bool get usesAngle =>
      this == StitchFillType.tatamiFill ||
      this == StitchFillType.fillAndOutline;

  /// Whether this fill mode generates Satin zig-zag columns.
  bool get isSatin => this == StitchFillType.satin;
}

/// An immutable 2D point in millimeters.
class Point2D {
  const Point2D(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Point2D && other.x == x && other.y == y);
  }

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() =>
      'Point2D(${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})';
}

/// A closed 2D polygon with an outer ring and zero or more inner hole rings.
class Polygon2D {
  const Polygon2D({
    required this.outer,
    this.holes = const [],
  });

  final List<Point2D> outer;
  final List<List<Point2D>> holes;

  /// Computes the signed shoelace area of a closed ring.
  static double signedAreaOfRing(List<Point2D> ring) {
    if (ring.length < 3) return 0.0;
    var sum = 0.0;
    for (var i = 0; i < ring.length; i++) {
      final a = ring[i];
      final b = ring[(i + 1) % ring.length];
      sum += a.x * b.y - b.x * a.y;
    }
    return sum * 0.5;
  }

  /// Signed shoelace area of the outer boundary ring.
  double get signedArea => signedAreaOfRing(outer);

  /// Net positive area of the polygon (outer area minus hole areas).
  double get area {
    var total = signedArea.abs();
    for (final hole in holes) {
      total -= signedAreaOfRing(hole).abs();
    }
    return total < 0.0 ? 0.0 : total;
  }

  /// Axis-aligned bounding box of the outer ring in millimeters.
  ({double minX, double minY, double maxX, double maxY}) get bounds {
    if (outer.isEmpty) {
      return (minX: 0.0, minY: 0.0, maxX: 0.0, maxY: 0.0);
    }
    var minX = outer.first.x;
    var maxX = outer.first.x;
    var minY = outer.first.y;
    var maxY = outer.first.y;
    for (var i = 1; i < outer.length; i++) {
      final p = outer[i];
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    return (minX: minX, minY: minY, maxX: maxX, maxY: maxY);
  }

  /// Returns `true` when `(x, y)` lies inside [outer] and outside all [holes].
  bool containsPoint(double x, double y) {
    if (outer.length < 3) return false;
    final b = bounds;
    if (x < b.minX || x > b.maxX || y < b.minY || y > b.maxY) return false;
    if (!_pointInRing(x, y, outer)) return false;
    for (final hole in holes) {
      if (hole.length >= 3 && _pointInRing(x, y, hole)) return false;
    }
    return true;
  }

  /// Minimum Euclidean distance in millimeters from `(x, y)` to any edge of
  /// [outer] or [holes].
  double distanceToEdge(double x, double y) {
    var bestSq = double.infinity;

    void checkRing(List<Point2D> ring) {
      final n = ring.length;
      if (n < 2) return;
      for (var i = 0; i < n; i++) {
        final a = ring[i];
        final b = ring[(i + 1) % n];
        final dx = b.x - a.x;
        final dy = b.y - a.y;
        final lenSq = dx * dx + dy * dy;
        final double t = lenSq < 1e-12
            ? 0.0
            : (((x - a.x) * dx + (y - a.y) * dy) / lenSq).clamp(0.0, 1.0);
        final px = a.x + t * dx;
        final py = a.y + t * dy;
        final ex = x - px;
        final ey = y - py;
        final d2 = ex * ex + ey * ey;
        if (d2 < bestSq) bestSq = d2;
      }
    }

    checkRing(outer);
    for (final hole in holes) {
      checkRing(hole);
    }
    return bestSq.isFinite ? math.sqrt(bestSq) : double.infinity;
  }

  static bool _pointInRing(double x, double y, List<Point2D> ring) {
    var inside = false;
    final n = ring.length;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final xi = ring[i].x;
      final yi = ring[i].y;
      final xj = ring[j].x;
      final yj = ring[j].y;
      final intersects = ((yi > y) != (yj > y)) &&
          (x < (xj - xi) * (y - yi) / (yj - yi) + xi);
      if (intersects) inside = !inside;
    }
    return inside;
  }
}

/// Optional per-object stitch parameter overrides that fall back to the parent
/// [StitchObject] color layer's defaults when `null`.
class StitchRegionOverride {
  const StitchRegionOverride({
    this.fillType,
    this.angleDeg,
    this.satinWidthMm,
    this.satinDensityMm,
    this.rowDensityMm,
    this.visible,
    this.excluded = false,
  });

  final StitchFillType? fillType;
  final double? angleDeg;
  final double? satinWidthMm;
  final double? satinDensityMm;
  final double? rowDensityMm;
  final bool? visible;
  final bool excluded;

  /// Whether this region is excluded/deleted from stitches, stats, and export.
  bool get isExcluded => excluded || visible == false;

  /// Whether this region is active and included in stitches, stats, and export.
  bool get isIncluded => !isExcluded;

  /// Whether at least one field overrides the parent color layer default.
  bool get hasAnyOverride =>
      fillType != null ||
      angleDeg != null ||
      satinWidthMm != null ||
      satinDensityMm != null ||
      rowDensityMm != null ||
      visible != null ||
      excluded;

  StitchRegionOverride copyWith({
    StitchFillType? fillType,
    double? angleDeg,
    double? satinWidthMm,
    double? satinDensityMm,
    double? rowDensityMm,
    bool? visible,
    bool clearVisible = false,
    bool? excluded,
  }) {
    return StitchRegionOverride(
      fillType: fillType ?? this.fillType,
      angleDeg: angleDeg ?? this.angleDeg,
      satinWidthMm: satinWidthMm ?? this.satinWidthMm,
      satinDensityMm: satinDensityMm ?? this.satinDensityMm,
      rowDensityMm: rowDensityMm ?? this.rowDensityMm,
      visible: clearVisible ? null : (visible ?? this.visible),
      excluded: excluded ?? this.excluded,
    );
  }
}

/// A single connected polygon region inside a color layer with a stable [id]
/// and optional per-object [override].
class StitchRegion {
  const StitchRegion({
    required this.id,
    required this.polygon,
    this.override = const StitchRegionOverride(),
  });

  final String id;
  final Polygon2D polygon;
  final StitchRegionOverride override;

  /// Whether this region is currently excluded/deleted from generation and export.
  bool get isExcluded => override.isExcluded;

  StitchRegion copyWith({
    String? id,
    Polygon2D? polygon,
    StitchRegionOverride? override,
  }) {
    return StitchRegion(
      id: id ?? this.id,
      polygon: polygon ?? this.polygon,
      override: override ?? this.override,
    );
  }
}

/// Pure-Dart representation of a Brother embroidery thread color.
class ThreadColor {
  const ThreadColor({
    required this.r,
    required this.g,
    required this.b,
    required this.name,
    required this.brotherIndex,
  });

  final int r;
  final int g;
  final int b;
  final String name;

  /// Standard 1-based Brother PEC palette index (1..64).
  final int brotherIndex;

  /// Packed 0xAARRGGBB integer representation.
  int get argb =>
      0xFF000000 | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);

  /// Hexadecimal color string (e.g. `#ED171F`).
  String get hex {
    final rr = (r & 0xFF).toRadixString(16).padLeft(2, '0');
    final gg = (g & 0xFF).toRadixString(16).padLeft(2, '0');
    final bb = (b & 0xFF).toRadixString(16).padLeft(2, '0');
    return '#$rr$gg$bb'.toUpperCase();
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ThreadColor &&
            other.r == r &&
            other.g == g &&
            other.b == b &&
            other.name == name &&
            other.brotherIndex == brotherIndex);
  }

  @override
  int get hashCode => Object.hash(r, g, b, name, brotherIndex);

  @override
  String toString() => 'ThreadColor(#$brotherIndex $name $hex)';
}

/// A single color layer consisting of vectorized polygons and generated stitches.
class StitchObject {
  const StitchObject({
    required this.id,
    required this.name,
    required this.color,
    required this.sourceColorArgb,
    required this.fillType,
    required this.stitchAngleDeg,
    required this.densityMm,
    required this.stitchLengthMm,
    required this.polygons,
    required this.stitches,
    this.regions = const [],
    this.visible = true,
    this.autoThinStrokes = false,
    this.satinWidthMm = 1.2,
    this.satinDensityMm = 0.35,
    this.centerWalkUnderlay = true,
  });

  final String id;
  final String name;
  final ThreadColor color;

  /// Original quantized ARGB color before mapping to the Brother palette.
  final int sourceColorArgb;

  final StitchFillType fillType;

  /// Scanline fill angle in degrees for Tatami fills.
  final double stitchAngleDeg;

  /// Row spacing in millimeters for Tatami fills.
  final double densityMm;

  /// Maximum segment length in millimeters between needle drops.
  final double stitchLengthMm;

  final List<Polygon2D> polygons;
  final List<StitchRegion> regions;
  final List<StitchPoint> stitches;
  final bool visible;

  /// Returns [regions] when populated, or synthesizes stable regions from [polygons].
  List<StitchRegion> get effectiveRegions {
    if (regions.isNotEmpty) return regions;
    return [
      for (var i = 0; i < polygons.length; i++)
        StitchRegion(id: '${id}_obj_$i', polygon: polygons[i]),
    ];
  }

  /// Number of individual regions excluded/deleted inside this color layer.
  int get excludedRegionCount =>
      effectiveRegions.where((r) => r.isExcluded).length;

  /// Returns a copy of this layer with only the region matching [regionId]
  /// updated to [override], leaving all sibling regions untouched.
  StitchObject withRegionOverride(
    String regionId,
    StitchRegionOverride override,
  ) {
    final current = effectiveRegions;
    return copyWith(
      regions: [
        for (final region in current)
          region.id == regionId ? region.copyWith(override: override) : region,
      ],
    );
  }

  /// Marks only the region matching [regionId] as excluded or restored while
  /// preserving its other overrides (such as Satin width or stitch angle).
  StitchObject withRegionExcluded(String regionId, bool excluded) =>
      withRegionsExcluded({regionId}, excluded);

  /// Marks every region whose ID is in [regionIds] as excluded or restored in
  /// one pass while preserving other per-region overrides.
  StitchObject withRegionsExcluded(Set<String> regionIds, bool excluded) {
    if (regionIds.isEmpty) return this;
    final current = effectiveRegions;
    return copyWith(
      regions: [
        for (final region in current)
          if (regionIds.contains(region.id))
            region.copyWith(
              override: region.override.copyWith(
                excluded: excluded,
                clearVisible: !excluded && region.override.visible == false,
              ),
            )
          else
            region,
      ],
    );
  }

  /// Restores every excluded (or hidden) region in this color layer while
  /// preserving other per-region overrides.
  StitchObject withAllRegionsRestored() {
    final current = effectiveRegions;
    return copyWith(
      regions: [
        for (final region in current)
          if (region.isExcluded)
            region.copyWith(
              override: region.override.copyWith(
                excluded: false,
                clearVisible: region.override.visible == false,
              ),
            )
          else
            region,
      ],
    );
  }

  /// When `true`, thin/elongated polygons in this layer are stitched as clean
  /// Running Stitch strokes while wide polygons keep [fillType].
  final bool autoThinStrokes;

  /// Satin zig-zag column width in millimeters (`0.8..6.0` mm).
  final double satinWidthMm;

  /// Spacing in millimeters between consecutive Satin zig-zag rows.
  final double satinDensityMm;

  /// Whether to run a Center-Walk Underlay down the path centerline before the
  /// Satin zig-zag column.
  final bool centerWalkUnderlay;

  /// Number of needle penetration stitches in this object.
  int get stitchCount =>
      stitches.where((p) => p.type == StitchType.stitch).length;

  /// Number of jump or trim commands in this object.
  int get jumpCount =>
      stitches.where((p) => p.type != StitchType.stitch).length;

  StitchObject copyWith({
    String? id,
    String? name,
    ThreadColor? color,
    int? sourceColorArgb,
    StitchFillType? fillType,
    double? stitchAngleDeg,
    double? densityMm,
    double? stitchLengthMm,
    List<Polygon2D>? polygons,
    List<StitchRegion>? regions,
    List<StitchPoint>? stitches,
    bool? visible,
    bool? autoThinStrokes,
    double? satinWidthMm,
    double? satinDensityMm,
    bool? centerWalkUnderlay,
  }) {
    return StitchObject(
      id: id ?? this.id,
      name: name ?? this.name,
      color: color ?? this.color,
      sourceColorArgb: sourceColorArgb ?? this.sourceColorArgb,
      fillType: fillType ?? this.fillType,
      stitchAngleDeg: stitchAngleDeg ?? this.stitchAngleDeg,
      densityMm: densityMm ?? this.densityMm,
      stitchLengthMm: stitchLengthMm ?? this.stitchLengthMm,
      polygons: polygons ?? this.polygons,
      regions: regions ?? this.regions,
      stitches: stitches ?? this.stitches,
      visible: visible ?? this.visible,
      autoThinStrokes: autoThinStrokes ?? this.autoThinStrokes,
      satinWidthMm: satinWidthMm ?? this.satinWidthMm,
      satinDensityMm: satinDensityMm ?? this.satinDensityMm,
      centerWalkUnderlay: centerWalkUnderlay ?? this.centerWalkUnderlay,
    );
  }
}
