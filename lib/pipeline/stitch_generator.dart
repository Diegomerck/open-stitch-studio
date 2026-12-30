import 'dart:math' as math;

import '../models/stitch_object.dart';
import '../models/stitch_point.dart';

/// Pure-Dart generator converting closed polygons into Running Stitch outlines,
/// angled Tatami Fill scanlines with brick stagger, or combined Fill + Outline.
class StitchGenerator {
  const StitchGenerator();

  /// Maximum intra-layer gap (mm) stitched continuously via travel stitches
  /// instead of emitting a JUMP or TRIM command.
  static const double travelStitchMaxGapMm = 2.0;

  /// Minimum intra-layer jump distance (mm) that emits a TRIM command.
  /// Gaps in `[travelStitchMaxGapMm, trimMinGapMm]` emit a JUMP without TRIM.
  static const double trimMinGapMm = 3.0;

  /// Default inset distance (mm) for Edge-Run Underlay beneath Tatami fills.
  static const double defaultUnderlayInsetMm = 0.4;

  /// Auto-offset default stitch angles (degrees) cycled across layers.
  static const List<double> defaultLayerAngles = [
    45.0,
    135.0,
    0.0,
    90.0,
    30.0,
    120.0,
    60.0,
    150.0,
  ];

  /// Returns the auto-offset default Tatami stitch angle for [layerIndex].
  static double defaultAngleForLayer(int layerIndex) =>
      defaultLayerAngles[layerIndex % defaultLayerAngles.length];

  /// Returns `true` when [colorArgb] has dark relative luminance (`<= maxLuminance`).
  static bool isDarkColor(
    int colorArgb, {
    double maxLuminance = 0.35,
  }) {
    final r = (colorArgb >> 16) & 0xFF;
    final g = (colorArgb >> 8) & 0xFF;
    final b = colorArgb & 0xFF;
    final luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
    return luminance <= maxLuminance;
  }

  /// Estimates the average stroke/region thickness of a single [polygon] in mm
  /// using `2 * area / totalPerimeter`.
  static double estimatePolygonThicknessMm(Polygon2D polygon) {
    var perimeter = _ringPerimeter(polygon.outer);
    for (final hole in polygon.holes) {
      perimeter += _ringPerimeter(hole);
    }
    if (perimeter <= 1e-6) return 0.0;
    return (2.0 * polygon.area) / perimeter;
  }

  /// Returns `true` when [polygon] is a compact closed shape without holes
  /// (such as a small nose, dot, or pupil) that should be filled rather than
  /// stitched as a hollow running-stitch box.
  static bool isCompactShape(Polygon2D polygon) {
    if (polygon.holes.isNotEmpty || polygon.outer.length < 3) return false;
    final perimeter = _ringPerimeter(polygon.outer);
    if (perimeter <= 1e-6) return false;
    final compactness =
        (4.0 * math.pi * polygon.area) / (perimeter * perimeter);
    return compactness >= 0.45;
  }

  /// Returns `true` when a single [polygon] is thin and elongated enough to
  /// stitch cleanly as Running Stitch instead of Tatami scanlines.
  ///
  /// Compact closed shapes (squares, circles, small noses) return `false` so
  /// they receive solid Tatami fill instead of a hollow perimeter box.
  static bool isThinPolygon(
    Polygon2D polygon, {
    double maxThicknessMm = 2.2,
  }) {
    if (isCompactShape(polygon)) return false;
    return estimatePolygonThicknessMm(polygon) <= maxThicknessMm;
  }

  /// Estimates the average stroke/region thickness of [polygons] in millimeters
  /// using `2 * totalArea / totalPerimeter`.
  static double estimateAverageThicknessMm(List<Polygon2D> polygons) {
    var totalArea = 0.0;
    var totalPerimeter = 0.0;

    for (final polygon in polygons) {
      totalArea += polygon.area;
      totalPerimeter += _ringPerimeter(polygon.outer);
      for (final hole in polygon.holes) {
        totalPerimeter += _ringPerimeter(hole);
      }
    }

    if (totalPerimeter <= 1e-6) return 0.0;
    return (2.0 * totalArea) / totalPerimeter;
  }

  /// Returns `true` when [colorArgb] is dark and [polygons] are thin enough
  /// that cartoon linework or outlines are better stitched as Running Stitch.
  static bool isThinDarkLayer({
    required List<Polygon2D> polygons,
    required int colorArgb,
    double maxThicknessMm = 2.2,
    double maxLuminance = 0.35,
  }) {
    if (polygons.isEmpty) return false;
    if (!isDarkColor(colorArgb, maxLuminance: maxLuminance)) return false;
    return estimateAverageThicknessMm(polygons) <= maxThicknessMm;
  }

  /// Orders [polygons] within a single color layer using a greedy
  /// nearest-neighbor walk starting from the first polygon so consecutive
  /// components minimize jump/trim travel distance.
  static List<Polygon2D> orderPolygonsNearestNeighbor(
    List<Polygon2D> polygons,
  ) {
    if (polygons.length <= 1) return List<Polygon2D>.from(polygons);

    final visited = List<bool>.filled(polygons.length, false);
    final ordered = <Polygon2D>[];

    var currentIdx = 0;
    visited[0] = true;
    ordered.add(polygons[0]);
    var anchor = _polygonAnchor(polygons[0]);

    for (var step = 1; step < polygons.length; step++) {
      var bestIdx = -1;
      var bestDistSq = double.infinity;
      Point2D? bestEntry;

      for (var i = 0; i < polygons.length; i++) {
        if (visited[i]) continue;
        final ring = polygons[i].outer;
        if (ring.isEmpty) {
          if (bestIdx < 0) {
            bestIdx = i;
            bestEntry = anchor;
          }
          continue;
        }
        for (final v in ring) {
          final dx = v.x - anchor.x;
          final dy = v.y - anchor.y;
          final d2 = dx * dx + dy * dy;
          if (d2 < bestDistSq) {
            bestDistSq = d2;
            bestIdx = i;
            bestEntry = v;
          }
        }
      }

      if (bestIdx < 0) break;
      visited[bestIdx] = true;
      ordered.add(polygons[bestIdx]);
      currentIdx = bestIdx;
      anchor = bestEntry ?? _polygonAnchor(polygons[currentIdx]);
    }

    return ordered;
  }

  static Point2D _polygonAnchor(Polygon2D polygon) {
    if (polygon.outer.isEmpty) return const Point2D(0, 0);
    return polygon.outer.first;
  }

  static double _ringPerimeter(List<Point2D> ring) {
    if (ring.length < 2) return 0.0;
    var length = 0.0;
    for (var i = 0; i < ring.length; i++) {
      final a = ring[i];
      final b = ring[(i + 1) % ring.length];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      length += math.sqrt(dx * dx + dy * dy);
    }
    return length;
  }

  /// Insets a filled [polygon] inward by [insetMm] for Edge-Run Underlay
  /// stabilization. Returns `null` if the polygon is too narrow or small to
  /// inset cleanly without inverting or collapsing.
  static Polygon2D? insetPolygon(Polygon2D polygon, double insetMm) {
    if (insetMm <= 1e-6 || polygon.outer.length < 3) return null;
    if (estimatePolygonThicknessMm(polygon) <= insetMm * 2.5) return null;

    final origOuterArea = Polygon2D.signedAreaOfRing(polygon.outer);
    if (origOuterArea.abs() < 4.0) return null;

    // Opposite of outward sign moves the outer boundary inward.
    final inwardSign = origOuterArea >= 0 ? -1.0 : 1.0;
    final insetOuter = _offsetClosedRing(
      polygon.outer,
      insetMm,
      outwardSign: inwardSign,
    );
    final newOuterArea = Polygon2D.signedAreaOfRing(insetOuter);
    if (origOuterArea * newOuterArea <= 0 ||
        newOuterArea.abs() >= origOuterArea.abs() ||
        newOuterArea.abs() < 1.0) {
      return null;
    }

    final insetHoles = <List<Point2D>>[];
    for (final hole in polygon.holes) {
      if (hole.length < 3) continue;
      final origHoleArea = Polygon2D.signedAreaOfRing(hole);
      // Expanding the hole outward keeps underlay inset away from hole edges.
      final holeOutwardSign = origHoleArea <= 0 ? -1.0 : 1.0;
      final expandedHole = _offsetClosedRing(
        hole,
        insetMm,
        outwardSign: holeOutwardSign,
      );
      final newHoleArea = Polygon2D.signedAreaOfRing(expandedHole);
      if (origHoleArea * newHoleArea > 0 &&
          newHoleArea.abs() < newOuterArea.abs() * 0.9) {
        insetHoles.add(expandedHole);
      }
    }

    return Polygon2D(outer: insetOuter, holes: insetHoles);
  }

  /// Expands a filled [polygon] outward by [offsetMm] (pull compensation) so
  /// adjacent fills meet cleanly without gaps under thread tension.
  ///
  /// Outer boundaries expand outward and interior holes shrink inward using
  /// miter-clamped vertex normals so sharp corners never spike.
  static Polygon2D applyPullCompensation(Polygon2D polygon, double offsetMm) {
    if (offsetMm <= 1e-6 || polygon.outer.length < 3) return polygon;

    final outerSign = Polygon2D.signedAreaOfRing(polygon.outer) >= 0 ? 1.0 : -1.0;
    final expandedOuter = _offsetClosedRing(
      polygon.outer,
      offsetMm,
      outwardSign: outerSign,
    );

    final expandedHoles = <List<Point2D>>[];
    for (final hole in polygon.holes) {
      if (hole.length < 3) continue;
      final origArea = Polygon2D.signedAreaOfRing(hole);
      // Expand solid material into the hole (shrinking the hole inward).
      final holeInwardSign = origArea <= 0 ? 1.0 : -1.0;
      final shrunk = _offsetClosedRing(
        hole,
        offsetMm,
        outwardSign: holeInwardSign,
      );
      final newArea = Polygon2D.signedAreaOfRing(shrunk);
      // Keep shrunk hole only if it did not invert or collapse.
      if (origArea * newArea > 0 && newArea.abs() > 0.05) {
        expandedHoles.add(shrunk);
      }
    }

    return Polygon2D(outer: expandedOuter, holes: expandedHoles);
  }

  static List<Point2D> _offsetClosedRing(
    List<Point2D> ring,
    double offsetMm, {
    required double outwardSign,
  }) {
    final n = ring.length;
    if (n < 3) return ring;

    final edgeNx = List<double>.filled(n, 0.0);
    final edgeNy = List<double>.filled(n, 0.0);
    for (var i = 0; i < n; i++) {
      final a = ring[i];
      final b = ring[(i + 1) % n];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len > 1e-9) {
        edgeNx[i] = outwardSign * (dy / len);
        edgeNy[i] = outwardSign * (-dx / len);
      }
    }

    final result = <Point2D>[];
    for (var i = 0; i < n; i++) {
      final prev = (i - 1 + n) % n;
      final bx = edgeNx[prev] + edgeNx[i];
      final by = edgeNy[prev] + edgeNy[i];
      final bLen = math.sqrt(bx * bx + by * by);

      double nx;
      double ny;
      double scale;
      if (bLen < 1e-6) {
        nx = edgeNx[i];
        ny = edgeNy[i];
        scale = offsetMm;
      } else {
        nx = bx / bLen;
        ny = by / bLen;
        final dot = nx * edgeNx[i] + ny * edgeNy[i];
        // Clamp miter factor to at most 2.0x to prevent spikes at acute tips.
        final denom = dot < 0.5 ? 0.5 : dot;
        scale = offsetMm / denom;
      }
      result.add(Point2D(ring[i].x + nx * scale, ring[i].y + ny * scale));
    }

    return result;
  }

  /// Default Satin column width in millimeters.
  static const double defaultSatinWidthMm = 1.2;

  /// Default spacing in millimeters between consecutive Satin zig-zag rows.
  static const double defaultSatinDensityMm = 0.35;

  /// Generates a smooth, continuous Satin zig-zag column along an open or
  /// closed contour [path] (coordinates in millimeters).
  ///
  /// Walks along [path] in steps of [densityMm] (clamped `>= 0.2` mm), computes
  /// the local perpendicular unit normal at each step, and emits alternating
  /// left/right stitch points at `±widthMm / 2` ([widthMm] clamped to
  /// `0.8..6.0` mm).
  ///
  /// When [centerWalkUnderlay] is `true`, a lightweight running stitch is
  /// stitched along the path centerline first to stabilize fabric against
  /// puckering.
  List<StitchPoint> generateSatinAlongPath(
    List<Point2D> path, {
    double widthMm = defaultSatinWidthMm,
    double densityMm = defaultSatinDensityMm,
    bool closed = true,
    bool centerWalkUnderlay = false,
    double underlayStepMm = 3.0,
  }) {
    final result = <StitchPoint>[];
    _appendSatinAlongPath(
      result,
      path,
      widthMm: widthMm,
      densityMm: densityMm,
      closed: closed,
      centerWalkUnderlay: centerWalkUnderlay,
      underlayStepMm: underlayStepMm,
      isFirstPoint: true,
    );
    return result;
  }

  /// Generates stitches for [regions], honoring each region's optional
  /// [StitchRegionOverride] and falling back to the layer defaults when unset.
  List<StitchPoint> generateForRegions({
    required List<StitchRegion> regions,
    required StitchFillType defaultFillType,
    double defaultAngleDeg = 45.0,
    double defaultDensityMm = 0.40,
    double stitchLengthMm = 3.0,
    bool autoThinStrokesAsRunning = false,
    double pullCompensationMm = 0.0,
    bool edgeRunUnderlay = false,
    double underlayInsetMm = defaultUnderlayInsetMm,
    double defaultSatinWidthMm = defaultSatinWidthMm,
    double defaultSatinDensityMm = defaultSatinDensityMm,
    bool centerWalkUnderlay = true,
  }) {
    final visibleRegions = [
      for (final region in regions)
        if (region.override.visible ?? true) region,
    ];
    if (visibleRegions.isEmpty) return const [];

    final polygons = [
      for (final region in visibleRegions) region.polygon,
    ];
    final safeLength = stitchLengthMm < 0.5 ? 0.5 : stitchLengthMm;
    final safePull = pullCompensationMm < 0.0 ? 0.0 : pullCompensationMm;

    final result = <StitchPoint>[];
    final visited = List<bool>.filled(visibleRegions.length, false);
    var isFirstPoint = true;

    while (true) {
      final next = _pickNearestUnvisitedPolygon(
        polygons,
        visited,
        result.isEmpty ? null : result.last,
        minVertices: 2,
      );
      if (next == null) break;

      final region = visibleRegions[next.polyIndex];
      visited[next.polyIndex] = true;
      final ov = region.override;
      final effFill = ov.fillType ?? defaultFillType;
      final effAngle = ov.angleDeg ?? defaultAngleDeg;
      final effRowDensity =
          (ov.rowDensityMm ?? defaultDensityMm) < 0.2 ? 0.2 : (ov.rowDensityMm ?? defaultDensityMm);
      final effSatinWidth = ov.satinWidthMm ?? defaultSatinWidthMm;
      final effSatinDensity = ov.satinDensityMm ?? defaultSatinDensityMm;

      switch (effFill) {
        case StitchFillType.runningStitch:
          _appendRingOutline(
            result,
            region.polygon.outer,
            stitchLengthMm: safeLength,
            startIndex: next.vertexIndex,
            isFirstPoint: isFirstPoint,
          );
          isFirstPoint = false;
          for (final hole in region.polygon.holes) {
            if (hole.length < 2) continue;
            final holeStartIdx = result.isNotEmpty
                ? _closestVertexIndex(hole, result.last)
                : 0;
            _appendRingOutline(
              result,
              hole,
              stitchLengthMm: safeLength,
              startIndex: holeStartIdx,
              isFirstPoint: false,
            );
          }
        case StitchFillType.satin:
          final rotatedOuter = _rotateRing(region.polygon.outer, next.vertexIndex);
          if (_appendSatinAlongPath(
            result,
            rotatedOuter,
            widthMm: effSatinWidth,
            densityMm: effSatinDensity,
            closed: true,
            centerWalkUnderlay: centerWalkUnderlay,
            underlayStepMm: safeLength,
            isFirstPoint: isFirstPoint,
          )) {
            isFirstPoint = false;
          }
          for (final hole in region.polygon.holes) {
            if (hole.length < 2) continue;
            final holeStart = result.isNotEmpty
                ? _closestVertexIndex(hole, result.last)
                : 0;
            final rotatedHole = _rotateRing(hole, holeStart);
            if (_appendSatinAlongPath(
              result,
              rotatedHole,
              widthMm: effSatinWidth,
              densityMm: effSatinDensity,
              closed: true,
              centerWalkUnderlay: centerWalkUnderlay,
              underlayStepMm: safeLength,
              isFirstPoint: isFirstPoint,
            )) {
              isFirstPoint = false;
            }
          }
        case StitchFillType.tatamiFill:
        case StitchFillType.fillAndOutline:
          if (region.polygon.outer.length < 3) continue;
          final poly = safePull > 0
              ? applyPullCompensation(region.polygon, safePull)
              : region.polygon;

          if (edgeRunUnderlay) {
            final inset = insetPolygon(poly, underlayInsetMm);
            if (inset != null) {
              final underlayStep = math.max(safeLength, 3.5);
              final startIdx = result.isNotEmpty
                  ? _closestVertexIndex(inset.outer, result.last)
                  : 0;
              _appendRingOutline(
                result,
                inset.outer,
                stitchLengthMm: underlayStep,
                startIndex: startIdx,
                isFirstPoint: isFirstPoint,
              );
              isFirstPoint = false;
              for (final hole in inset.holes) {
                if (hole.length < 2) continue;
                final holeStart = result.isNotEmpty
                    ? _closestVertexIndex(hole, result.last)
                    : 0;
                _appendRingOutline(
                  result,
                  hole,
                  stitchLengthMm: underlayStep,
                  startIndex: holeStart,
                  isFirstPoint: false,
                );
              }
            }
          }

          final angleRad = effAngle * math.pi / 180.0;
          final emittedFill = _appendTatamiForPolygon(
            result,
            poly,
            cosA: math.cos(angleRad),
            sinA: math.sin(angleRad),
            densityMm: effRowDensity,
            stitchLengthMm: safeLength,
            isFirstPoint: isFirstPoint,
          );
          if (emittedFill) {
            isFirstPoint = false;
          }

          final includeOutline = effFill == StitchFillType.fillAndOutline ||
              (autoThinStrokesAsRunning && ov.fillType == null);
          if (includeOutline || !emittedFill) {
            final outerStartIdx = (emittedFill && result.isNotEmpty)
                ? _closestVertexIndex(poly.outer, result.last)
                : next.vertexIndex;
            _appendRingOutline(
              result,
              poly.outer,
              stitchLengthMm:
                  emittedFill ? safeLength : math.min(safeLength, 2.0),
              startIndex: outerStartIdx,
              isFirstPoint: isFirstPoint,
            );
            isFirstPoint = false;

            for (final hole in poly.holes) {
              if (hole.length < 2) continue;
              final holeStartIdx = result.isNotEmpty
                  ? _closestVertexIndex(hole, result.last)
                  : 0;
              _appendRingOutline(
                result,
                hole,
                stitchLengthMm: safeLength,
                startIndex: holeStartIdx,
                isFirstPoint: false,
              );
            }
          }
      }
    }

    return result;
  }

  /// Generates a sequence of [StitchPoint] coordinates in millimeters for [polygons].
  ///
  /// When [autoThinStrokesAsRunning] is `true`, closed dark outline components
  /// receive continuous Tatami Fill at [densityMm] plus their crisp perimeter
  /// Running Stitch so wide parts (like ear tips) fill solidly while thin lines
  /// remain sharp and continuous.
  ///
  /// Set [pullCompensationMm] (e.g. `0.25`) to expand filled region boundaries
  /// outward so adjacent color fills meet cleanly with no gaps.
  ///
  /// When [edgeRunUnderlay] is `true`, a lightweight perimeter running stitch
  /// inset by [underlayInsetMm] (`0.4 mm`) is stitched before each Tatami fill
  /// to stabilize the fabric.
  List<StitchPoint> generate({
    required List<Polygon2D> polygons,
    required StitchFillType fillType,
    double stitchAngleDeg = 45.0,
    double densityMm = 0.40,
    double stitchLengthMm = 3.0,
    bool addBorderOutline = false,
    bool autoThinStrokesAsRunning = false,
    double thinThresholdMm = 2.2,
    double pullCompensationMm = 0.0,
    bool edgeRunUnderlay = false,
    double underlayInsetMm = defaultUnderlayInsetMm,
    double satinWidthMm = defaultSatinWidthMm,
    double satinDensityMm = defaultSatinDensityMm,
    bool centerWalkUnderlay = true,
  }) {
    final safeDensity = densityMm < 0.2 ? 0.2 : densityMm;
    final safeLength = stitchLengthMm < 0.5 ? 0.5 : stitchLengthMm;
    final safePull = pullCompensationMm < 0.0 ? 0.0 : pullCompensationMm;

    switch (fillType) {
      case StitchFillType.runningStitch:
        return _generateRunningStitch(polygons, safeLength);
      case StitchFillType.tatamiFill:
        final workingPolygons = safePull > 0
            ? [for (final p in polygons) applyPullCompensation(p, safePull)]
            : polygons;
        return _generateTatamiFill(
          workingPolygons,
          stitchAngleDeg: stitchAngleDeg,
          densityMm: safeDensity,
          stitchLengthMm: safeLength,
          includeOutline: addBorderOutline || autoThinStrokesAsRunning,
          edgeRunUnderlay: edgeRunUnderlay,
          underlayInsetMm: underlayInsetMm,
        );
      case StitchFillType.fillAndOutline:
        final workingPolygons = safePull > 0
            ? [for (final p in polygons) applyPullCompensation(p, safePull)]
            : polygons;
        return _generateTatamiFill(
          workingPolygons,
          stitchAngleDeg: stitchAngleDeg,
          densityMm: safeDensity,
          stitchLengthMm: safeLength,
          includeOutline: true,
          edgeRunUnderlay: edgeRunUnderlay,
          underlayInsetMm: underlayInsetMm,
        );
      case StitchFillType.satin:
        return _generateSatinForPolygons(
          polygons,
          widthMm: satinWidthMm,
          densityMm: satinDensityMm,
          centerWalkUnderlay: centerWalkUnderlay,
          underlayStepMm: safeLength,
        );
    }
  }

  List<StitchPoint> _generateSatinForPolygons(
    List<Polygon2D> polygons, {
    required double widthMm,
    required double densityMm,
    required bool centerWalkUnderlay,
    required double underlayStepMm,
  }) {
    final result = <StitchPoint>[];
    final visited = List<bool>.filled(polygons.length, false);
    var isFirstPoint = true;

    while (true) {
      final next = _pickNearestUnvisitedPolygon(
        polygons,
        visited,
        result.isEmpty ? null : result.last,
        minVertices: 2,
      );
      if (next == null) break;

      final polygon = polygons[next.polyIndex];
      visited[next.polyIndex] = true;

      final rotatedOuter = _rotateRing(polygon.outer, next.vertexIndex);
      if (_appendSatinAlongPath(
        result,
        rotatedOuter,
        widthMm: widthMm,
        densityMm: densityMm,
        closed: true,
        centerWalkUnderlay: centerWalkUnderlay,
        underlayStepMm: underlayStepMm,
        isFirstPoint: isFirstPoint,
      )) {
        isFirstPoint = false;
      }

      for (final hole in polygon.holes) {
        if (hole.length < 2) continue;
        final holeStart = result.isNotEmpty
            ? _closestVertexIndex(hole, result.last)
            : 0;
        final rotatedHole = _rotateRing(hole, holeStart);
        if (_appendSatinAlongPath(
          result,
          rotatedHole,
          widthMm: widthMm,
          densityMm: densityMm,
          closed: true,
          centerWalkUnderlay: centerWalkUnderlay,
          underlayStepMm: underlayStepMm,
          isFirstPoint: isFirstPoint,
        )) {
          isFirstPoint = false;
        }
      }
    }

    return result;
  }

  List<Point2D> _rotateRing(List<Point2D> ring, int startIndex) {
    if (ring.isEmpty || startIndex % ring.length == 0) return ring;
    final k = startIndex % ring.length;
    return <Point2D>[...ring.sublist(k), ...ring.sublist(0, k)];
  }

  List<Point2D> _smoothSatinPath(
    List<Point2D> path, {
    required bool closed,
    int passes = 2,
  }) {
    if (path.length < 3 || passes <= 0) return path;
    var current = path;
    for (var pass = 0; pass < passes; pass++) {
      final n = current.length;
      if (n < 3) break;
      final next = <Point2D>[];
      if (closed) {
        for (var i = 0; i < n; i++) {
          final a = current[i];
          final b = current[(i + 1) % n];
          next.add(Point2D(0.75 * a.x + 0.25 * b.x, 0.75 * a.y + 0.25 * b.y));
          next.add(Point2D(0.25 * a.x + 0.75 * b.x, 0.25 * a.y + 0.75 * b.y));
        }
      } else {
        // Endpoint-preserving Chaikin smoothing for open contours.
        next.add(current.first);
        for (var i = 0; i < n - 1; i++) {
          final a = current[i];
          final b = current[i + 1];
          next.add(Point2D(0.75 * a.x + 0.25 * b.x, 0.75 * a.y + 0.25 * b.y));
          next.add(Point2D(0.25 * a.x + 0.75 * b.x, 0.25 * a.y + 0.75 * b.y));
        }
        next.add(current.last);
      }
      current = next;
    }
    return current;
  }

  bool _appendSatinAlongPath(
    List<StitchPoint> result,
    List<Point2D> path, {
    required double widthMm,
    required double densityMm,
    required bool closed,
    required bool centerWalkUnderlay,
    required double underlayStepMm,
    required bool isFirstPoint,
  }) {
    if (path.length < 2) return false;

    final safeWidth = widthMm.clamp(0.8, 6.0);
    final halfW = safeWidth * 0.5;
    final safeDensity = densityMm < 0.2 ? 0.2 : densityMm;
    final safeUnderlayStep = underlayStepMm < 0.5 ? 0.5 : underlayStepMm;

    // Apply 2 passes of Chaikin corner-smoothing so micro pixel corners round
    // smoothly instead of flipping normals into jagged spikes.
    final smoothedPath = _smoothSatinPath(path, closed: closed, passes: 2);

    // Build non-degenerate segments along the smoothed path.
    final segA = <Point2D>[];
    final segB = <Point2D>[];
    final segLen = <double>[];
    final cumLen = <double>[0.0];

    void addSeg(Point2D a, Point2D b) {
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < 1e-6) return;
      segA.add(a);
      segB.add(b);
      segLen.add(len);
      cumLen.add(cumLen.last + len);
    }

    for (var i = 0; i < smoothedPath.length - 1; i++) {
      addSeg(smoothedPath[i], smoothedPath[i + 1]);
    }
    if (closed) {
      addSeg(smoothedPath.last, smoothedPath.first);
    }

    final totalLen = cumLen.last;
    if (segA.isEmpty || totalLen < 1e-6) return false;

    // Sample position and segment tangent at arc distance `s` in [0, totalLen].
    ({Point2D pt, double tx, double ty}) sampleAt(double rawS) {
      var s = rawS;
      if (closed) {
        s = s % totalLen;
        if (s < 0) s += totalLen;
      } else {
        s = s.clamp(0.0, totalLen);
      }

      var lo = 0;
      var hi = segLen.length - 1;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (cumLen[mid + 1] < s) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }

      final len = segLen[lo];
      final localS = (s - cumLen[lo]).clamp(0.0, len);
      final t = len > 1e-9 ? localS / len : 0.0;
      final a = segA[lo];
      final b = segB[lo];
      return (
        pt: Point2D(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t),
        tx: (b.x - a.x) / len,
        ty: (b.y - a.y) / len,
      );
    }

    var localFirst = isFirstPoint;

    // 1. Optional Center-Walk Underlay running down the centerline first.
    if (centerWalkUnderlay) {
      final underlaySteps = math.max(1, (totalLen / safeUnderlayStep).ceil());
      final uStep = totalLen / underlaySteps;
      final startPt = sampleAt(0.0).pt;
      _appendTransition(
        result,
        startPt,
        isFirstPoint: localFirst,
        stitchLengthMm: safeUnderlayStep,
      );
      localFirst = false;

      for (var i = 1; i <= underlaySteps; i++) {
        final pt = sampleAt(i * uStep).pt;
        result.add(StitchPoint(pt.x, pt.y, type: StitchType.stitch));
      }
    }

    // 2. Pre-sample uniform centerline points, smoothed tangents over a ±2
    // sample window, and smoothed perpendicular normals.
    final reverseZigZag = !closed && centerWalkUnderlay;
    final steps = math.max(1, (totalLen / safeDensity).ceil());
    final stepSize = totalLen / steps;
    final count = steps + 1;

    final centers = List<Point2D>.generate(count, (i) {
      final s = reverseZigZag ? (totalLen - i * stepSize) : (i * stepSize);
      return sampleAt(s).pt;
    }, growable: false);

    final tanX = List<double>.filled(count, 0.0);
    final tanY = List<double>.filled(count, 0.0);
    final normX = List<double>.filled(count, 0.0);
    final normY = List<double>.filled(count, 0.0);

    int wrapIdx(int idx) {
      if (closed) {
        final m = idx % steps;
        return m < 0 ? m + steps : m;
      }
      return idx.clamp(0, count - 1);
    }

    // Compute tangents over a ±2 sample window so micro-jags are averaged out.
    const window = 2;
    for (var i = 0; i < count; i++) {
      final a = centers[wrapIdx(i - window)];
      final b = centers[wrapIdx(i + window)];
      var dx = b.x - a.x;
      var dy = b.y - a.y;
      var len = math.sqrt(dx * dx + dy * dy);
      if (len < 1e-6) {
        final s = reverseZigZag ? (totalLen - i * stepSize) : (i * stepSize);
        final exact = sampleAt(s);
        dx = reverseZigZag ? -exact.tx : exact.tx;
        dy = reverseZigZag ? -exact.ty : exact.ty;
        len = math.sqrt(dx * dx + dy * dy);
      }
      if (len > 1e-6) {
        tanX[i] = dx / len;
        tanY[i] = dy / len;
      } else {
        tanX[i] = 1.0;
        tanY[i] = 0.0;
      }
      // Keep normal orientation consistent with path direction.
      final dirSign = reverseZigZag ? -1.0 : 1.0;
      normX[i] = -tanY[i] * dirSign;
      normY[i] = tanX[i] * dirSign;
    }

    // Two-pass [0.25, 0.5, 0.25] normal smoothing for silky corner fanning.
    for (var pass = 0; pass < 2; pass++) {
      final nextNx = List<double>.filled(count, 0.0);
      final nextNy = List<double>.filled(count, 0.0);
      for (var i = 0; i < count; i++) {
        final prev = wrapIdx(i - 1);
        final next = wrapIdx(i + 1);
        final sx = 0.25 * normX[prev] + 0.5 * normX[i] + 0.25 * normX[next];
        final sy = 0.25 * normY[prev] + 0.5 * normY[i] + 0.25 * normY[next];
        final len = math.sqrt(sx * sx + sy * sy);
        if (len > 1e-6) {
          nextNx[i] = sx / len;
          nextNy[i] = sy / len;
        } else {
          nextNx[i] = normX[i];
          nextNy[i] = normY[i];
        }
      }
      for (var i = 0; i < count; i++) {
        normX[i] = nextNx[i];
        normY[i] = nextNy[i];
      }
    }

    // 3. Emit continuous Satin zig-zag with miter/bend clamping at tight turns.
    for (var i = 0; i < count; i++) {
      final center = centers[i];
      final prevT = wrapIdx(i - 2);
      final nextT = wrapIdx(i + 2);
      final turnDot = (tanX[prevT] * tanX[nextT] + tanY[prevT] * tanY[nextT])
          .clamp(-1.0, 1.0);
      // On straight runs (turnDot == 1.0), full halfW is used. On tight bends
      // (turnDot < 0.7), taper swing cleanly (down to 0.6x) to prevent spikes.
      final bendFactor = turnDot >= 0.7
          ? 1.0
          : (0.60 + 0.40 * ((turnDot + 1.0) / 1.7)).clamp(0.60, 1.0);
      final localHalfW = halfW * bendFactor;

      final side = i.isEven ? 1.0 : -1.0;
      final target = Point2D(
        center.x + normX[i] * localHalfW * side,
        center.y + normY[i] * localHalfW * side,
      );

      if (i == 0) {
        if (localFirst) {
          _appendTransition(
            result,
            target,
            isFirstPoint: true,
            stitchLengthMm: safeWidth,
          );
          localFirst = false;
        } else {
          result.add(StitchPoint(target.x, target.y, type: StitchType.stitch));
        }
      } else {
        result.add(StitchPoint(target.x, target.y, type: StitchType.stitch));
      }
    }

    return true;
  }

  List<StitchPoint> _generateRunningStitch(
    List<Polygon2D> polygons,
    double stitchLengthMm,
  ) {
    final result = <StitchPoint>[];
    final visited = List<bool>.filled(polygons.length, false);
    var isFirstPoint = true;

    while (true) {
      final next = _pickNearestUnvisitedPolygon(
        polygons,
        visited,
        result.isEmpty ? null : result.last,
        minVertices: 2,
      );
      if (next == null) break;

      final polygon = polygons[next.polyIndex];
      visited[next.polyIndex] = true;

      _appendRingOutline(
        result,
        polygon.outer,
        stitchLengthMm: stitchLengthMm,
        startIndex: next.vertexIndex,
        isFirstPoint: isFirstPoint,
      );
      isFirstPoint = false;

      for (final hole in polygon.holes) {
        if (hole.length < 2) continue;
        final holeStartIdx = result.isNotEmpty
            ? _closestVertexIndex(hole, result.last)
            : 0;
        _appendRingOutline(
          result,
          hole,
          stitchLengthMm: stitchLengthMm,
          startIndex: holeStartIdx,
          isFirstPoint: false,
        );
      }
    }

    return result;
  }

  List<StitchPoint> _generateTatamiFill(
    List<Polygon2D> polygons, {
    required double stitchAngleDeg,
    required double densityMm,
    required double stitchLengthMm,
    required bool includeOutline,
    required bool edgeRunUnderlay,
    required double underlayInsetMm,
  }) {
    final result = <StitchPoint>[];
    final angleRad = stitchAngleDeg * math.pi / 180.0;
    final cosA = math.cos(angleRad);
    final sinA = math.sin(angleRad);

    final visited = List<bool>.filled(polygons.length, false);
    var isFirstPoint = true;

    while (true) {
      final next = _pickNearestUnvisitedPolygon(
        polygons,
        visited,
        result.isEmpty ? null : result.last,
        minVertices: 3,
      );
      if (next == null) break;

      final polygon = polygons[next.polyIndex];
      visited[next.polyIndex] = true;

      // Optional Edge-Run Underlay: lightweight inset perimeter running stitch
      // before the main Tatami fill to stabilize fabric.
      if (edgeRunUnderlay) {
        final inset = insetPolygon(polygon, underlayInsetMm);
        if (inset != null) {
          final underlayStep = math.max(stitchLengthMm, 3.5);
          final startIdx = result.isNotEmpty
              ? _closestVertexIndex(inset.outer, result.last)
              : 0;
          _appendRingOutline(
            result,
            inset.outer,
            stitchLengthMm: underlayStep,
            startIndex: startIdx,
            isFirstPoint: isFirstPoint,
          );
          isFirstPoint = false;

          for (final hole in inset.holes) {
            if (hole.length < 2) continue;
            final holeStart = result.isNotEmpty
                ? _closestVertexIndex(hole, result.last)
                : 0;
            _appendRingOutline(
              result,
              hole,
              stitchLengthMm: underlayStep,
              startIndex: holeStart,
              isFirstPoint: false,
            );
          }
        }
      }

      final emittedFill = _appendTatamiForPolygon(
        result,
        polygon,
        cosA: cosA,
        sinA: sinA,
        densityMm: densityMm,
        stitchLengthMm: stitchLengthMm,
        isFirstPoint: isFirstPoint,
      );
      if (emittedFill) {
        isFirstPoint = false;
      }

      // Outline when requested OR as a safety fallback if a small region was
      // too narrow to intersect any Tatami scanline.
      if (includeOutline || !emittedFill) {
        final outerStartIdx = (emittedFill && result.isNotEmpty)
            ? _closestVertexIndex(polygon.outer, result.last)
            : next.vertexIndex;
        _appendRingOutline(
          result,
          polygon.outer,
          stitchLengthMm:
              emittedFill ? stitchLengthMm : math.min(stitchLengthMm, 2.0),
          startIndex: outerStartIdx,
          isFirstPoint: isFirstPoint,
        );
        isFirstPoint = false;

        for (final hole in polygon.holes) {
          if (hole.length < 2) continue;
          final holeStartIdx = result.isNotEmpty
              ? _closestVertexIndex(hole, result.last)
              : 0;
          _appendRingOutline(
            result,
            hole,
            stitchLengthMm: stitchLengthMm,
            startIndex: holeStartIdx,
            isFirstPoint: false,
          );
        }
      }
    }

    return result;
  }

  ({int polyIndex, int vertexIndex})? _pickNearestUnvisitedPolygon(
    List<Polygon2D> polygons,
    List<bool> visited,
    StitchPoint? anchor, {
    required int minVertices,
  }) {
    if (anchor == null) {
      for (var i = 0; i < polygons.length; i++) {
        if (!visited[i] && polygons[i].outer.length >= minVertices) {
          return (polyIndex: i, vertexIndex: 0);
        }
      }
      return null;
    }

    var bestPoly = -1;
    var bestVertex = 0;
    var bestDistSq = double.infinity;

    for (var i = 0; i < polygons.length; i++) {
      if (visited[i]) continue;
      final ring = polygons[i].outer;
      if (ring.length < minVertices) continue;
      for (var v = 0; v < ring.length; v++) {
        final dx = ring[v].x - anchor.x;
        final dy = ring[v].y - anchor.y;
        final d2 = dx * dx + dy * dy;
        if (d2 < bestDistSq) {
          bestDistSq = d2;
          bestPoly = i;
          bestVertex = v;
        }
      }
    }

    if (bestPoly < 0) return null;
    return (polyIndex: bestPoly, vertexIndex: bestVertex);
  }

  bool _appendTatamiForPolygon(
    List<StitchPoint> result,
    Polygon2D polygon, {
    required double cosA,
    required double sinA,
    required double densityMm,
    required double stitchLengthMm,
    required bool isFirstPoint,
  }) {
    Point2D toScanline(Point2D p) => Point2D(
          p.x * cosA + p.y * sinA,
          -p.x * sinA + p.y * cosA,
        );

    Point2D fromScanline(double u, double v) => Point2D(
          u * cosA - v * sinA,
          u * sinA + v * cosA,
        );

    final rotatedRings = <List<Point2D>>[
      polygon.outer.map(toScanline).toList(growable: false),
      for (final hole in polygon.holes)
        if (hole.length >= 3) hole.map(toScanline).toList(growable: false),
    ];

    var minV = double.infinity;
    var maxV = double.negativeInfinity;
    for (final p in rotatedRings.first) {
      if (p.y < minV) minV = p.y;
      if (p.y > maxV) maxV = p.y;
    }

    if (!minV.isFinite || !maxV.isFinite || (maxV - minV) <= 0.1) return false;

    // 1. Collect all horizontal scanline spans per row.
    final rows = <({double v, List<(double, double)> spans})>[];
    for (var v = minV + densityMm * 0.5; v < maxV; v += densityMm) {
      final intersections = <double>[];

      for (final ring in rotatedRings) {
        final n = ring.length;
        for (var i = 0; i < n; i++) {
          final a = ring[i];
          final b = ring[(i + 1) % n];
          final y0 = a.y;
          final y1 = b.y;
          if ((y0 <= v && y1 > v) || (y1 <= v && y0 > v)) {
            final t = (v - y0) / (y1 - y0);
            intersections.add(a.x + t * (b.x - a.x));
          }
        }
      }

      if (intersections.length < 2) {
        rows.add((v: v, spans: const []));
        continue;
      }

      intersections.sort();
      final spans = <(double, double)>[];
      for (var i = 0; i + 1 < intersections.length; i += 2) {
        final uStart = intersections[i];
        final uEnd = intersections[i + 1];
        if ((uEnd - uStart) >= 0.2) {
          spans.add((uStart, uEnd));
        }
      }
      rows.add((v: v, spans: spans));
    }

    final visited = <List<bool>>[
      for (final row in rows) List<bool>.filled(row.spans.length, false),
    ];

    var emittedAny = false;
    var localFirst = isFirstPoint;

    // 2. Stitch contiguous vertical ribbons (so hollow rings or concave shapes
    // stitch one side completely before jumping across a gap to the other side).
    while (true) {
      var seedRow = -1;
      var seedSpan = -1;
      var seedReverse = false;

      if (result.isEmpty || localFirst) {
        for (var r = 0; r < rows.length && seedRow < 0; r++) {
          for (var s = 0; s < rows[r].spans.length; s++) {
            if (!visited[r][s]) {
              seedRow = r;
              seedSpan = s;
              seedReverse = r.isOdd;
              break;
            }
          }
        }
      } else {
        final anchor = result.last;
        var bestDistSq = double.infinity;
        for (var r = 0; r < rows.length; r++) {
          final v = rows[r].v;
          final rowSpans = rows[r].spans;
          for (var s = 0; s < rowSpans.length; s++) {
            if (visited[r][s]) continue;
            final sp = rowSpans[s];
            final pLeft = fromScanline(sp.$1, v);
            final dLeft = (pLeft.x - anchor.x) * (pLeft.x - anchor.x) +
                (pLeft.y - anchor.y) * (pLeft.y - anchor.y);
            if (dLeft < bestDistSq) {
              bestDistSq = dLeft;
              seedRow = r;
              seedSpan = s;
              seedReverse = false;
            }
            final pRight = fromScanline(sp.$2, v);
            final dRight = (pRight.x - anchor.x) * (pRight.x - anchor.x) +
                (pRight.y - anchor.y) * (pRight.y - anchor.y);
            if (dRight < bestDistSq) {
              bestDistSq = dRight;
              seedRow = r;
              seedSpan = s;
              seedReverse = true;
            }
          }
        }
      }

      if (seedRow < 0) break;

      var curRow = seedRow;
      var curSpanIdx = seedSpan;
      var reverseDir = seedReverse;

      while (true) {
        visited[curRow][curSpanIdx] = true;
        final v = rows[curRow].v;
        final span = rows[curRow].spans[curSpanIdx];
        final staggerOffset = ((curRow % 3) / 3.0) * stitchLengthMm;

        final u0 = reverseDir ? span.$2 : span.$1;
        final u1 = reverseDir ? span.$1 : span.$2;
        final spanLen = (u1 - u0).abs();
        final dir = u1 >= u0 ? 1.0 : -1.0;

        final uPoints = <double>[u0];
        if (spanLen > stitchLengthMm) {
          final firstStep = staggerOffset > 0.25 && staggerOffset < spanLen
              ? staggerOffset
              : stitchLengthMm;
          var dist = firstStep;
          while (dist < spanLen - 0.15) {
            uPoints.add(u0 + dir * dist);
            dist += stitchLengthMm;
          }
        }
        uPoints.add(u1);

        final startDesign = fromScanline(uPoints.first, v);
        _appendTransition(
          result,
          startDesign,
          isFirstPoint: localFirst,
          stitchLengthMm: stitchLengthMm,
        );
        localFirst = false;

        for (var i = 1; i < uPoints.length; i++) {
          final pt = fromScanline(uPoints[i], v);
          result.add(StitchPoint(pt.x, pt.y, type: StitchType.stitch));
        }
        emittedAny = true;

        // Follow an overlapping or close unvisited span on row + 1 (or row - 1)
        // to keep the ribbon continuous.
        final endU = u1;
        var nextRow = -1;
        var nextSpan = -1;
        var nextReverse = !reverseDir;
        var bestEndDist = double.infinity;

        for (final candidateRow in [curRow + 1, curRow - 1]) {
          if (candidateRow < 0 || candidateRow >= rows.length) continue;
          final candSpans = rows[candidateRow].spans;
          for (var s = 0; s < candSpans.length; s++) {
            if (visited[candidateRow][s]) continue;
            final csp = candSpans[s];
            final overlaps = csp.$1 <= span.$2 + travelStitchMaxGapMm &&
                csp.$2 >= span.$1 - travelStitchMaxGapMm;
            if (!overlaps) continue;
            final distLeft = (csp.$1 - endU).abs();
            final distRight = (csp.$2 - endU).abs();
            final bestHere = math.min(distLeft, distRight);
            if (bestHere < bestEndDist) {
              bestEndDist = bestHere;
              nextRow = candidateRow;
              nextSpan = s;
              nextReverse = distRight < distLeft;
            }
          }
          if (nextRow >= 0) break;
        }

        if (nextRow < 0) break;
        curRow = nextRow;
        curSpanIdx = nextSpan;
        reverseDir = nextReverse;
      }
    }

    return emittedAny;
  }

  /// Appends a transition from the previous stitch to [target]:
  /// - Initial move: `JUMP` + `STITCH`.
  /// - Short gap (`< 2.0 mm`): continuous travel `STITCH` (no jump/trim).
  /// - Medium gap (`2.0..3.0 mm`): `JUMP` + `STITCH` (no trim).
  /// - Long gap (`> 3.0 mm`): `TRIM` + `STITCH`.
  void _appendTransition(
    List<StitchPoint> result,
    Point2D target, {
    required bool isFirstPoint,
    required double stitchLengthMm,
  }) {
    if (isFirstPoint || result.isEmpty) {
      result.add(StitchPoint(target.x, target.y, type: StitchType.jump));
      result.add(StitchPoint(target.x, target.y, type: StitchType.stitch));
      return;
    }

    final prev = result.last;
    final dx = target.x - prev.x;
    final dy = target.y - prev.y;
    final gap = math.sqrt(dx * dx + dy * dy);

    if (gap < travelStitchMaxGapMm) {
      if (gap > 1e-4) {
        final steps = math.max(1, (gap / stitchLengthMm).ceil());
        for (var s = 1; s <= steps; s++) {
          final t = s / steps;
          result.add(
            StitchPoint(
              prev.x + dx * t,
              prev.y + dy * t,
              type: StitchType.stitch,
            ),
          );
        }
      }
      return;
    }

    final moveType = gap > trimMinGapMm ? StitchType.trim : StitchType.jump;
    result.add(StitchPoint(target.x, target.y, type: moveType));
    result.add(StitchPoint(target.x, target.y, type: StitchType.stitch));
  }

  int _closestVertexIndex(List<Point2D> ring, StitchPoint target) {
    var bestIdx = 0;
    var bestDistSq = double.infinity;
    for (var i = 0; i < ring.length; i++) {
      final dx = ring[i].x - target.x;
      final dy = ring[i].y - target.y;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestDistSq) {
        bestDistSq = d2;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  void _appendRingOutline(
    List<StitchPoint> result,
    List<Point2D> ring, {
    required double stitchLengthMm,
    int startIndex = 0,
    required bool isFirstPoint,
  }) {
    final n = ring.length;
    if (n < 2) return;

    final start = ring[startIndex % n];
    _appendTransition(
      result,
      start,
      isFirstPoint: isFirstPoint,
      stitchLengthMm: stitchLengthMm,
    );

    for (var offset = 0; offset < n; offset++) {
      final a = ring[(startIndex + offset) % n];
      final b = ring[(startIndex + offset + 1) % n];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist < 1e-6) continue;

      final steps = math.max(1, (dist / stitchLengthMm).ceil());
      for (var s = 1; s <= steps; s++) {
        final t = s / steps;
        result.add(
          StitchPoint(
            a.x + dx * t,
            a.y + dy * t,
            type: StitchType.stitch,
          ),
        );
      }
    }
  }
}
