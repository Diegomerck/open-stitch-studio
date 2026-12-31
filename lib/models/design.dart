import 'dart:math' as math;

import 'stitch_object.dart';
import 'stitch_point.dart';

/// Axis-aligned bounding box of a design in millimeters.
class DesignBounds {
  const DesignBounds({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  static const empty = DesignBounds(minX: 0, minY: 0, maxX: 0, maxY: 0);

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  double get width => maxX - minX;
  double get height => maxY - minY;
  double get centerX => (minX + maxX) * 0.5;
  double get centerY => (minY + maxY) * 0.5;
  bool get isEmpty => width <= 0 && height <= 0;
}

/// Top-level immutable embroidery design model containing ordered color layers.
class EmbroideryDesign {
  const EmbroideryDesign({
    this.name = 'OPEN_STITCH',
    this.targetWidthMm = 100.0,
    required this.targetHeightMm,
    required this.objects,
    this.offsetXMm = 0.0,
    this.offsetYMm = 0.0,
    this.rotationDeg = 0.0,
  });

  final String name;
  final double targetWidthMm;
  final double targetHeightMm;
  final List<StitchObject> objects;

  /// Horizontal placement offset (mm) relative to the hoop center `(0, 0)`.
  final double offsetXMm;

  /// Vertical placement offset (mm) relative to the hoop center `(0, 0)`.
  final double offsetYMm;

  /// Clockwise rotation angle (degrees) applied around the design center.
  final double rotationDeg;

  /// Layers currently enabled for preview and export.
  List<StitchObject> get visibleObjects =>
      objects.where((obj) => obj.visible).toList(growable: false);

  /// Total needle penetration stitches across visible layers.
  int get totalStitchCount =>
      visibleObjects.fold<int>(0, (sum, obj) => sum + obj.stitchCount);

  /// Total jump and trim moves across visible layers.
  int get totalJumpCount =>
      visibleObjects.fold<int>(0, (sum, obj) => sum + obj.jumpCount);

  /// Number of visible layers containing at least one stitch point.
  int get activeColorCount =>
      visibleObjects.where((obj) => obj.stitches.isNotEmpty).length;

  /// Total number of individual regions excluded/deleted across all layers.
  int get excludedRegionCount =>
      objects.fold<int>(0, (sum, obj) => sum + obj.excludedRegionCount);

  /// Whether at least one individual region is currently excluded/deleted.
  bool get hasExcludedRegions => excludedRegionCount > 0;

  /// Returns IDs of all non-excluded regions in visible layers whose bounding
  /// box center or full bounding box lies inside the axis-aligned millimeter
  /// rectangle `[minX..maxX] × [minY..maxY]`.
  Set<String> findRegionIdsInBox({
    required double minX,
    required double minY,
    required double maxX,
    required double maxY,
  }) {
    final x0 = math.min(minX, maxX);
    final x1 = math.max(minX, maxX);
    final y0 = math.min(minY, maxY);
    final y1 = math.max(minY, maxY);

    final matched = <String>{};
    for (final layer in visibleObjects) {
      for (final region in layer.effectiveRegions) {
        if (region.isExcluded) continue;
        final b = region.polygon.bounds;
        final cx = (b.minX + b.maxX) * 0.5;
        final cy = (b.minY + b.maxY) * 0.5;
        final centerInside = cx >= x0 && cx <= x1 && cy >= y0 && cy <= y1;
        final boundsInside =
            b.minX >= x0 && b.maxX <= x1 && b.minY >= y0 && b.maxY <= y1;
        if (centerInside || boundsInside) {
          matched.add(region.id);
        }
      }
    }
    return matched;
  }

  /// Returns IDs of all non-excluded regions in visible layers touched by a
  /// circular brush centered at `(x, y)` with radius [radiusMm] (millimeters).
  Set<String> findRegionIdsTouchedByBrush({
    required double x,
    required double y,
    required double radiusMm,
  }) {
    final r = radiusMm < 0.0 ? 0.0 : radiusMm;
    final matched = <String>{};
    for (final layer in visibleObjects) {
      for (final region in layer.effectiveRegions) {
        if (region.isExcluded) continue;
        final b = region.polygon.bounds;
        if (x + r < b.minX ||
            x - r > b.maxX ||
            y + r < b.minY ||
            y - r > b.maxY) {
          continue;
        }
        if (region.polygon.containsPoint(x, y) ||
            region.polygon.distanceToEdge(x, y) <= r) {
          matched.add(region.id);
        }
      }
    }
    return matched;
  }

  /// Computes the bounding box of all stitches in visible layers.
  DesignBounds get bounds {
    var hasPoint = false;
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;

    for (final obj in visibleObjects) {
      for (final StitchPoint pt in obj.stitches) {
        if (!hasPoint) {
          hasPoint = true;
          minX = maxX = pt.x;
          minY = maxY = pt.y;
        } else {
          if (pt.x < minX) minX = pt.x;
          if (pt.y < minY) minY = pt.y;
          if (pt.x > maxX) maxX = pt.x;
          if (pt.y > maxY) maxY = pt.y;
        }
      }
    }

    if (!hasPoint) return DesignBounds.empty;
    return DesignBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY);
  }

  /// Returns a new [EmbroideryDesign] transformed with optional rotation
  /// (around the current stitch center) and hoop center offsets.
  EmbroideryDesign withTransform({
    double? rotationDeg,
    double? offsetXMm,
    double? offsetYMm,
  }) {
    final targetRot = (rotationDeg ?? this.rotationDeg) % 360.0;
    final targetOffX = offsetXMm ?? this.offsetXMm;
    final targetOffY = offsetYMm ?? this.offsetYMm;
    final deltaDeg = targetRot - this.rotationDeg;

    if (deltaDeg.abs() <= 1e-6) {
      return copyWith(
        rotationDeg: targetRot,
        offsetXMm: targetOffX,
        offsetYMm: targetOffY,
      );
    }

    final b = bounds;
    final cx = b.centerX;
    final cy = b.centerY;
    final rad = deltaDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);

    Point2D rotPt(Point2D p) {
      final dx = p.x - cx;
      final dy = p.y - cy;
      return Point2D(
        cx + dx * cosA - dy * sinA,
        cy + dx * sinA + dy * cosA,
      );
    }

    Polygon2D rotPoly(Polygon2D poly) => Polygon2D(
          outer: [for (final p in poly.outer) rotPt(p)],
          holes: [
            for (final hole in poly.holes)
              [for (final p in hole) rotPt(p)],
          ],
        );

    final rotatedObjects = [
      for (final obj in objects)
        obj.copyWith(
          polygons: [for (final poly in obj.polygons) rotPoly(poly)],
          regions: [
            for (final region in obj.regions)
              region.copyWith(polygon: rotPoly(region.polygon)),
          ],
          stitches: [
            for (final st in obj.stitches)
              StitchPoint(
                cx + (st.x - cx) * cosA - (st.y - cy) * sinA,
                cy + (st.x - cx) * sinA + (st.y - cy) * cosA,
                type: st.type,
              ),
          ],
        ),
    ];

    return EmbroideryDesign(
      name: name,
      targetWidthMm: targetWidthMm,
      targetHeightMm: targetHeightMm,
      objects: rotatedObjects,
      offsetXMm: targetOffX,
      offsetYMm: targetOffY,
      rotationDeg: targetRot,
    );
  }

  EmbroideryDesign copyWith({
    String? name,
    double? targetWidthMm,
    double? targetHeightMm,
    List<StitchObject>? objects,
    double? offsetXMm,
    double? offsetYMm,
    double? rotationDeg,
  }) {
    return EmbroideryDesign(
      name: name ?? this.name,
      targetWidthMm: targetWidthMm ?? this.targetWidthMm,
      targetHeightMm: targetHeightMm ?? this.targetHeightMm,
      objects: objects ?? this.objects,
      offsetXMm: offsetXMm ?? this.offsetXMm,
      offsetYMm: offsetYMm ?? this.offsetYMm,
      rotationDeg: rotationDeg ?? this.rotationDeg,
    );
  }
}
