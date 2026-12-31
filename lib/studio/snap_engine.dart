import 'dart:math' as math;

import '../src/rust/model/geometry.dart';

/// Sentinel value representing Grid Spacing `Off / Free` (`snapToGrid = false`).
const double gridSpacingOffValue = 0.0;

/// Supported millimeter grid spacings persisted in `AppSettingsController`.
const List<double> supportedGridSpacingsMm = <double>[1.0, 2.0, 5.0, 10.0];

/// Normalizes an arbitrary grid spacing value to the closest supported preset
/// (`1`, `2`, `5`, or `10` mm).
double normalizeGridSpacingMm(double value) {
  if (!value.isFinite) return 5.0;
  var best = supportedGridSpacingsMm.first;
  var bestDiff = (value - best).abs();
  for (final candidate in supportedGridSpacingsMm.skip(1)) {
    final diff = (value - candidate).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = candidate;
    }
  }
  return best;
}

/// Computes a zoom-scaled millimeter snap tolerance so snapping feels crisp at
/// both 100% and 600% zoom.
double snapToleranceMm(double pxPerMm, {double thresholdPx = 7.0}) =>
    (thresholdPx / math.max(0.5, pxPerMm)).clamp(0.15, 4.0);

/// Kind of snap applied to a coordinate or translation.
enum SnapKind {
  none,
  grid,
  point,
  smartGuide,
}

/// Alignment guide line expressed in hoop-millimeter coordinates.
class SmartGuideLine {
  const SmartGuideLine({
    required this.isVertical,
    required this.coordHoopMm,
    required this.startCrossHoopMm,
    required this.endCrossHoopMm,
    this.isHoopCenter = false,
    this.isOrigin = false,
  });

  final bool isVertical;
  final double coordHoopMm;
  final double startCrossHoopMm;
  final double endCrossHoopMm;
  final bool isHoopCenter;
  final bool isOrigin;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SmartGuideLine &&
          other.isVertical == isVertical &&
          (other.coordHoopMm - coordHoopMm).abs() < 1e-6 &&
          (other.startCrossHoopMm - startCrossHoopMm).abs() < 1e-6 &&
          (other.endCrossHoopMm - endCrossHoopMm).abs() < 1e-6 &&
          other.isHoopCenter == isHoopCenter &&
          other.isOrigin == isOrigin);

  @override
  int get hashCode => Object.hash(
        isVertical,
        (coordHoopMm * 1000).round(),
        (startCrossHoopMm * 1000).round(),
        (endCrossHoopMm * 1000).round(),
        isHoopCenter,
        isOrigin,
      );
}

/// Result of snapping a design-millimeter point against point candidates and
/// the hoop-centered millimeter grid.
class SnapResult {
  const SnapResult({
    required this.point,
    required this.snappedX,
    required this.snappedY,
    required this.kind,
    this.guides = const [],
  });

  final Point2D point;
  final bool snappedX;
  final bool snappedY;
  final SnapKind kind;
  final List<SmartGuideLine> guides;

  bool get didSnap => snappedX || snappedY;
}

/// Snaps [rawDesignMm] to the nearest point/node candidate (within zoom-scaled
/// tolerance) or, if none matched, to the hoop-space millimeter grid.
///
/// When [bypassSnap] is `true` (e.g., holding `Alt`), [rawDesignMm] is returned
/// unchanged.
SnapResult snapDesignPoint({
  required Point2D rawDesignMm,
  required double pxPerMm,
  required bool snapToGrid,
  required double gridSpacingMm,
  required bool snapToPoints,
  bool bypassSnap = false,
  List<Point2D> pointCandidatesDesignMm = const [],
  double designCenterX = 0.0,
  double designCenterY = 0.0,
  double offsetXMm = 0.0,
  double offsetYMm = 0.0,
}) {
  if (bypassSnap || (!snapToGrid && !snapToPoints)) {
    return SnapResult(
      point: rawDesignMm,
      snappedX: false,
      snappedY: false,
      kind: SnapKind.none,
    );
  }

  final tolMm = snapToleranceMm(pxPerMm);

  if (snapToPoints && pointCandidatesDesignMm.isNotEmpty) {
    final tolSq = tolMm * tolMm;
    Point2D? best;
    var bestDistSq = tolSq;
    for (final c in pointCandidatesDesignMm) {
      final dx = c.x - rawDesignMm.x;
      final dy = c.y - rawDesignMm.y;
      final dSq = dx * dx + dy * dy;
      if (dSq <= bestDistSq) {
        bestDistSq = dSq;
        best = c;
      }
    }
    if (best != null) {
      return SnapResult(
        point: best,
        snappedX: true,
        snappedY: true,
        kind: SnapKind.point,
      );
    }
  }

  if (snapToGrid && gridSpacingMm > 0) {
    final step = normalizeGridSpacingMm(gridSpacingMm);
    final hoopX = rawDesignMm.x - designCenterX + offsetXMm;
    final hoopY = rawDesignMm.y - designCenterY + offsetYMm;
    final snappedHoopX = (hoopX / step).roundToDouble() * step;
    final snappedHoopY = (hoopY / step).roundToDouble() * step;
    final nextX = snappedHoopX - offsetXMm + designCenterX;
    final nextY = snappedHoopY - offsetYMm + designCenterY;
    return SnapResult(
      point: Point2D(x: nextX, y: nextY),
      snappedX: true,
      snappedY: true,
      kind: SnapKind.grid,
    );
  }

  return SnapResult(
    point: rawDesignMm,
    snappedX: false,
    snappedY: false,
    kind: SnapKind.none,
  );
}

/// Computes snapped translation deltas and Smart Guide alignment lines for a
/// moving bounding box expressed in hoop-millimeter coordinates.
///
/// Independently checks the moving box's `(min, center, max)` on X and Y
/// against the hoop center `(0, 0)` and every other visible object's bounding
/// box edges/centers within [snapToleranceMm]. If an axis has no Smart Guide
/// match and [snapToGrid] is enabled, snaps the moving center to
/// [gridSpacingMm].
({double dxMm, double dyMm, List<SmartGuideLine> guides})
    computeObjectTranslationSnap({
  required Bounds2D movingBoundsHoopMm,
  required List<Bounds2D> otherObjectBoundsHoopMm,
  required double hoopWidthMm,
  required double hoopHeightMm,
  required double pxPerMm,
  required bool smartGuidesEnabled,
  required bool snapToGrid,
  required double gridSpacingMm,
  Point2D? dragOriginCenterHoopMm,
  bool bypassSnap = false,
}) {
  if (bypassSnap) {
    return (dxMm: 0.0, dyMm: 0.0, guides: const <SmartGuideLine>[]);
  }

  final tolMm = snapToleranceMm(pxPerMm);
  final halfHoopW = math.max(10.0, hoopWidthMm * 0.5);
  final halfHoopH = math.max(10.0, hoopHeightMm * 0.5);

  final movingCx = (movingBoundsHoopMm.minX + movingBoundsHoopMm.maxX) * 0.5;
  final movingCy = (movingBoundsHoopMm.minY + movingBoundsHoopMm.maxY) * 0.5;

  final movingXs = <double>[
    movingBoundsHoopMm.minX,
    movingCx,
    movingBoundsHoopMm.maxX,
  ];
  final movingYs = <double>[
    movingBoundsHoopMm.minY,
    movingCy,
    movingBoundsHoopMm.maxY,
  ];

  var bestDx = 0.0;
  var bestAbsDx = tolMm + 1e-9;
  var matchedX = false;
  SmartGuideLine? guideX;

  var bestDy = 0.0;
  var bestAbsDy = tolMm + 1e-9;
  var matchedY = false;
  SmartGuideLine? guideY;

  void testX(
    double targetX, {
    required double startY,
    required double endY,
    required bool isHoopCenter,
  }) {
    for (final mx in movingXs) {
      final dx = targetX - mx;
      final adx = dx.abs();
      if (adx <= tolMm && adx < bestAbsDx) {
        bestAbsDx = adx;
        bestDx = dx;
        matchedX = true;
        guideX = SmartGuideLine(
          isVertical: true,
          coordHoopMm: targetX,
          startCrossHoopMm: math.min(startY, movingBoundsHoopMm.minY),
          endCrossHoopMm: math.max(endY, movingBoundsHoopMm.maxY),
          isHoopCenter: isHoopCenter,
        );
      }
    }
  }

  void testY(
    double targetY, {
    required double startX,
    required double endX,
    required bool isHoopCenter,
  }) {
    for (final my in movingYs) {
      final dy = targetY - my;
      final ady = dy.abs();
      if (ady <= tolMm && ady < bestAbsDy) {
        bestAbsDy = ady;
        bestDy = dy;
        matchedY = true;
        guideY = SmartGuideLine(
          isVertical: false,
          coordHoopMm: targetY,
          startCrossHoopMm: math.min(startX, movingBoundsHoopMm.minX),
          endCrossHoopMm: math.max(endX, movingBoundsHoopMm.maxX),
          isHoopCenter: isHoopCenter,
        );
      }
    }
  }

  if (smartGuidesEnabled) {
    // Drag-start origin center target so users can snap right back to where
    // the object started before nudging.
    if (dragOriginCenterHoopMm != null) {
      final ox = dragOriginCenterHoopMm.x;
      final oy = dragOriginCenterHoopMm.y;
      final dx = ox - movingCx;
      final adx = dx.abs();
      if (adx <= tolMm && adx < bestAbsDx) {
        bestAbsDx = adx;
        bestDx = dx;
        matchedX = true;
        guideX = SmartGuideLine(
          isVertical: true,
          coordHoopMm: ox,
          startCrossHoopMm: math.min(oy, movingBoundsHoopMm.minY),
          endCrossHoopMm: math.max(oy, movingBoundsHoopMm.maxY),
          isHoopCenter: false,
          isOrigin: true,
        );
      }
      final dy = oy - movingCy;
      final ady = dy.abs();
      if (ady <= tolMm && ady < bestAbsDy) {
        bestAbsDy = ady;
        bestDy = dy;
        matchedY = true;
        guideY = SmartGuideLine(
          isVertical: false,
          coordHoopMm: oy,
          startCrossHoopMm: math.min(ox, movingBoundsHoopMm.minX),
          endCrossHoopMm: math.max(ox, movingBoundsHoopMm.maxX),
          isHoopCenter: false,
          isOrigin: true,
        );
      }
    }

    // Hoop center axes (X = 0, Y = 0).
    testX(0.0, startY: -halfHoopH, endY: halfHoopH, isHoopCenter: true);
    testY(0.0, startX: -halfHoopW, endX: halfHoopW, isHoopCenter: true);

    // Other visible object bounding-box edges & centers.
    for (final other in otherObjectBoundsHoopMm) {
      final ocx = (other.minX + other.maxX) * 0.5;
      final ocy = (other.minY + other.maxY) * 0.5;
      for (final tx in <double>[other.minX, ocx, other.maxX]) {
        testX(tx, startY: other.minY, endY: other.maxY, isHoopCenter: false);
      }
      for (final ty in <double>[other.minY, ocy, other.maxY]) {
        testY(ty, startX: other.minX, endX: other.maxX, isHoopCenter: false);
      }
    }
  }

  final step = normalizeGridSpacingMm(gridSpacingMm);
  if (!matchedX && snapToGrid && step > 0) {
    final snappedCx = (movingCx / step).roundToDouble() * step;
    bestDx = snappedCx - movingCx;
  }
  if (!matchedY && snapToGrid && step > 0) {
    final snappedCy = (movingCy / step).roundToDouble() * step;
    bestDy = snappedCy - movingCy;
  }

  final guides = <SmartGuideLine>[
    if (guideX != null) guideX!,
    if (guideY != null) guideY!,
  ];

  return (dxMm: bestDx, dyMm: bestDy, guides: guides);
}
