import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/brother_palette.dart';
import 'package:open_stitch_studio/src/rust/geom/boolean.dart' as rust_bool;
import 'package:open_stitch_studio/src/rust/geom/lettering.dart' as rust_text;
import 'package:open_stitch_studio/src/rust/model/element.dart' as rust;
import 'package:open_stitch_studio/src/rust/model/geometry.dart' as rust;
import 'package:open_stitch_studio/src/rust/model/stitch_plan.dart' as rust;
import 'package:open_stitch_studio/src/rust/trace/vtracer_engine.dart' as rust;
import 'package:open_stitch_studio/studio/studio_engine.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/studio/text_lettering.dart';

/// Deterministic in-memory [StudioEngine] for fast, reliable widget tests.
class FakeStudioEngine implements StudioEngine {
  FakeStudioEngine({this.autorouteOrder});

  final List<String>? autorouteOrder;
  int traceCalls = 0;
  int importSvgCalls = 0;
  int generateCalls = 0;
  int autorouteCalls = 0;
  int exportCalls = 0;
  int exportDstCalls = 0;
  int exportJefCalls = 0;
  int exportExpCalls = 0;
  int exportVp3Calls = 0;
  int exportXxxCalls = 0;
  int exportHusCalls = 0;
  int booleanCalls = 0;
  rust_bool.BooleanOpKind? lastBooleanOp;
  int pathfinderCalls = 0;
  rust_bool.PathfinderOpKind? lastPathfinderOp;
  int simplifyCalls = 0;
  double? lastSimplifyToleranceMm;
  int offsetCalls = 0;
  double? lastOffsetDeltaMm;
  int expandStrokeCalls = 0;
  int knifeCalls = 0;
  int exportSvgCalls = 0;
  int generateTextCalls = 0;
  int autoSatinCalls = 0;

  rust.VectorDocument buildSampleDoc({double widthMm = 80.0}) {
    final shapeGold = rust.VectorShape(
      id: 'shape_gold',
      colorR: 255,
      colorG: 217,
      colorB: 17,
      colorA: 255,
      brotherIndex: 58,
      brotherName: 'Harvest Gold',
      brotherR: 255,
      brotherG: 217,
      brotherB: 17,
      isDarkOutline: false,
      subpaths: const [],
      polygons: [
        rust.Polygon2D(
          outer: const [
            rust.Point2D(x: 0, y: 0),
            rust.Point2D(x: 40, y: 0),
            rust.Point2D(x: 40, y: 40),
            rust.Point2D(x: 0, y: 40),
          ],
          holes: const [],
          areaMm2: 1600,
        ),
      ],
      bounds: const rust.Bounds2D(minX: 0, minY: 0, maxX: 40, maxY: 40),
      totalAreaMm2: 1600,
    );

    final shapeBlack = rust.VectorShape(
      id: 'shape_black',
      colorR: 0,
      colorG: 0,
      colorB: 0,
      colorA: 255,
      brotherIndex: 20,
      brotherName: 'Black',
      brotherR: 0,
      brotherG: 0,
      brotherB: 0,
      isDarkOutline: true,
      subpaths: const [],
      polygons: [
        rust.Polygon2D(
          outer: const [
            rust.Point2D(x: 45, y: 0),
            rust.Point2D(x: 65, y: 0),
            rust.Point2D(x: 65, y: 40),
            rust.Point2D(x: 45, y: 40),
          ],
          holes: const [],
          areaMm2: 800,
        ),
      ],
      bounds: const rust.Bounds2D(minX: 45, minY: 0, maxX: 65, maxY: 40),
      totalAreaMm2: 800,
    );

    return rust.VectorDocument(
      sourceWidthPx: 200,
      sourceHeightPx: 200,
      widthMm: widthMm,
      heightMm: widthMm * (40.0 / 65.0),
      shapes: [shapeGold, shapeBlack],
    );
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<rust.VectorDocument> traceImage({
    required List<int> imageBytes,
    required rust.TraceConfig config,
  }) async {
    traceCalls++;
    return buildSampleDoc(widthMm: config.targetWidthMm);
  }

  @override
  Future<rust.VectorDocument> importSvg({
    required String svgText,
    required double targetWidthMm,
  }) async {
    importSvgCalls++;
    return buildSampleDoc(widthMm: targetWidthMm);
  }

  @override
  Future<rust.StitchPlan> generateStitches({
    required List<rust.StudioObject> objects,
    required rust.MachineConfig machine,
  }) async {
    generateCalls++;
    final visible = objects.where((o) => o.visible).toList();
    if (visible.isEmpty) {
      return const rust.StitchPlan(
        blocks: [],
        totalStitches: 0,
        totalJumps: 0,
        totalTrims: 0,
        colorCount: 0,
        bounds: rust.Bounds2D(minX: 0, minY: 0, maxX: 0, maxY: 0),
        widthMm: 0,
        heightMm: 0,
        exceedsHoop: false,
      );
    }

    final bounds = computeObjectsBounds(visible);
    final blocks = <rust.StitchColorBlock>[];
    var totalStitches = 0;

    for (final obj in visible) {
      final rawPts = <rust.Point2D>[];
      if (obj.satinRails != null && obj.satinRails!.railA.isNotEmpty) {
        final sr = obj.satinRails!;
        final n = sr.railA.length < sr.railB.length
            ? sr.railA.length
            : sr.railB.length;
        for (var i = 0; i < n; i++) {
          rawPts.add(sr.railA[i]);
          rawPts.add(sr.railB[i]);
        }
      } else if (obj.polygons.isNotEmpty &&
          obj.polygons.first.outer.isNotEmpty) {
        rawPts.addAll(obj.polygons.first.outer);
      } else {
        rawPts.addAll(const [
          rust.Point2D(x: 0, y: 0),
          rust.Point2D(x: 10, y: 0),
          rust.Point2D(x: 10, y: 10),
        ]);
      }

      // Interpolate along path segments so Simulator tests exercise
      // multi-stitch, multi-color scrubbing and playback smoothly.
      final interpPts = <rust.Point2D>[];
      final closed =
          obj.polygons.isNotEmpty && obj.polygons.first.areaMm2 >= 0;
      final segCount = closed ? rawPts.length : rawPts.length - 1;
      if (segCount <= 0) {
        interpPts.add(rawPts.first);
      } else {
        const stepsPerSeg = 6;
        for (var si = 0; si < segCount; si++) {
          final a = rawPts[si];
          final b = rawPts[(si + 1) % rawPts.length];
          for (var k = 0; k < stepsPerSeg; k++) {
            final t = k / stepsPerSeg;
            interpPts.add(
              rust.Point2D(
                x: a.x + (b.x - a.x) * t,
                y: a.y + (b.y - a.y) * t,
              ),
            );
          }
        }
        interpPts.add(closed ? rawPts.first : rawPts.last);
      }

      final coords = Float32List(interpPts.length * 2);
      final cmds = Uint8List(interpPts.length);
      for (var i = 0; i < interpPts.length; i++) {
        coords[2 * i] = interpPts[i].x;
        coords[2 * i + 1] = interpPts[i].y;
        cmds[i] = 0;
      }
      final count = interpPts.length;
      totalStitches += count;
      blocks.add(
        rust.StitchColorBlock(
          brotherIndex: obj.brotherIndex,
          brotherName: obj.brotherName,
          colorR: obj.colorR,
          colorG: obj.colorG,
          colorB: obj.colorB,
          objectIds: [obj.id],
          coordsMm: coords,
          commands: cmds,
          stitchCount: count,
          jumpCount: 1,
          trimCount: 1,
        ),
      );
    }

    final w = bounds.maxX - bounds.minX;
    final h = bounds.maxY - bounds.minY;
    final exceeds =
        w > machine.hoopWidthMm + 0.01 || h > machine.hoopHeightMm + 0.01;

    return rust.StitchPlan(
      blocks: blocks,
      totalStitches: totalStitches,
      totalJumps: blocks.length,
      totalTrims: blocks.length,
      colorCount: blocks.length,
      bounds: bounds,
      widthMm: w,
      heightMm: h,
      exceedsHoop: exceeds,
    );
  }

  @override
  Future<rust.StitchPlan> generateStitchesFromDocument({
    required rust.VectorDocument doc,
    required rust.StitchParams defaults,
    required rust.MachineConfig machine,
  }) {
    final objs = studioObjectsFromVectorDocument(doc, defaults);
    return generateStitches(objects: objs, machine: machine);
  }

  @override
  Future<List<String>> autorouteObjectOrder({
    required List<rust.StudioObject> objects,
  }) async {
    autorouteCalls++;
    if (autorouteOrder != null) return autorouteOrder!;
    return objects.reversed.map((o) => o.id).toList();
  }

  @override
  Future<Uint8List> exportPes({
    required rust.StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    exportCalls++;
    return Uint8List.fromList('#PES0001'.codeUnits);
  }

  @override
  Future<Uint8List> exportDst({
    required rust.StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    exportCalls++;
    exportDstCalls++;
    return Uint8List.fromList('LA:TEST'.codeUnits);
  }

  @override
  Future<Uint8List> exportJef({
    required rust.StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    exportCalls++;
    exportJefCalls++;
    final header = Uint8List(124);
    ByteData.sublistView(header).setUint32(0, 124, Endian.little);
    return header;
  }

  @override
  Future<Uint8List> exportExp({
    required rust.StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    exportCalls++;
    exportExpCalls++;
    return Uint8List.fromList([0x05, 0x05, 0x80, 0x01, 0x00, 0x00, 0x80, 0x80]);
  }

  @override
  Future<Uint8List> exportVp3({
    required rust.StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    exportCalls++;
    exportVp3Calls++;
    return Uint8List.fromList([...('%vsm%'.codeUnits), 0x00]);
  }

  @override
  Future<Uint8List> exportXxx({
    required rust.StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    exportCalls++;
    exportXxxCalls++;
    return Uint8List.fromList([0x7F, 0x7F, 0x02, 0x14]);
  }

  @override
  Future<Uint8List> exportHus({
    required rust.StitchPlan plan,
    required String label,
    required double offsetXMm,
    required double offsetYMm,
  }) async {
    exportCalls++;
    exportHusCalls++;
    return Uint8List.fromList([0x5B, 0xAF, 0xC8, 0x00]);
  }

  @override
  Future<List<rust.Polygon2D>> booleanPolygons({
    required List<rust.Polygon2D> subject,
    required List<rust.Polygon2D> clip,
    required rust_bool.BooleanOpKind op,
  }) async {
    booleanCalls++;
    lastBooleanOp = op;
    if (subject.isEmpty) {
      return op == rust_bool.BooleanOpKind.union ? clip : const [];
    }
    if (clip.isEmpty) {
      return op == rust_bool.BooleanOpKind.intersect ? const [] : subject;
    }

    double minXOf(List<rust.Polygon2D> polys) => polys
        .expand((p) => p.outer)
        .map((pt) => pt.x)
        .reduce(math.min);
    double maxXOf(List<rust.Polygon2D> polys) => polys
        .expand((p) => p.outer)
        .map((pt) => pt.x)
        .reduce(math.max);
    double minYOf(List<rust.Polygon2D> polys) => polys
        .expand((p) => p.outer)
        .map((pt) => pt.y)
        .reduce(math.min);
    double maxYOf(List<rust.Polygon2D> polys) => polys
        .expand((p) => p.outer)
        .map((pt) => pt.y)
        .reduce(math.max);

    final aMinX = minXOf(subject);
    final aMaxX = maxXOf(subject);
    final aMinY = minYOf(subject);
    final aMaxY = maxYOf(subject);
    final bMinX = minXOf(clip);
    final bMaxX = maxXOf(clip);
    final bMinY = minYOf(clip);
    final bMaxY = maxYOf(clip);

    switch (op) {
      case rust_bool.BooleanOpKind.union:
        final x0 = math.min(aMinX, bMinX);
        final y0 = math.min(aMinY, bMinY);
        final x1 = math.max(aMaxX, bMaxX);
        final y1 = math.max(aMaxY, bMaxY);
        final outer = buildRectangleRing(x0, y0, x1, y1);
        return [
          rust.Polygon2D(
            outer: outer,
            holes: const [],
            areaMm2: computeRingAreaMm2(outer),
          ),
        ];
      case rust_bool.BooleanOpKind.difference:
        final first = subject.first;
        final holePts = clip.first.outer;
        return [
          rust.Polygon2D(
            outer: first.outer,
            holes: [...first.holes, rust.Ring2D(points: holePts)],
            areaMm2: math.max(
              0.0,
              computeRingAreaMm2(first.outer) - computeRingAreaMm2(holePts),
            ),
          ),
        ];
      case rust_bool.BooleanOpKind.intersect:
        final ix0 = math.max(aMinX, bMinX);
        final iy0 = math.max(aMinY, bMinY);
        final ix1 = math.min(aMaxX, bMaxX);
        final iy1 = math.min(aMaxY, bMaxY);
        if (ix1 <= ix0 + 1e-4 || iy1 <= iy0 + 1e-4) {
          return const [];
        }
        final outer = buildRectangleRing(ix0, iy0, ix1, iy1);
        return [
          rust.Polygon2D(
            outer: outer,
            holes: const [],
            areaMm2: computeRingAreaMm2(outer),
          ),
        ];
      case rust_bool.BooleanOpKind.exclude:
        final first = subject.first;
        final holePts = clip.first.outer;
        return [
          rust.Polygon2D(
            outer: first.outer,
            holes: [...first.holes, rust.Ring2D(points: holePts)],
            areaMm2: math.max(
              0.0,
              computeRingAreaMm2(first.outer) - computeRingAreaMm2(holePts),
            ),
          ),
          clip.first,
        ];
    }
  }

  @override
  Future<List<rust_bool.PathfinderPiece>> pathfinderPolygons({
    required List<rust_bool.PathfinderLayerInput> layers,
    required rust_bool.PathfinderOpKind op,
  }) async {
    pathfinderCalls++;
    lastPathfinderOp = op;
    if (layers.isEmpty) return const [];
    switch (op) {
      case rust_bool.PathfinderOpKind.divide:
        return [
          for (var i = 0; i < layers.length; i++)
            rust_bool.PathfinderPiece(
              sourceIndex: i,
              polygons: layers[i].polygons,
            ),
          if (layers.length >= 2)
            rust_bool.PathfinderPiece(
              sourceIndex: layers.length - 1,
              polygons: layers.last.polygons,
            ),
        ];
      case rust_bool.PathfinderOpKind.trim:
        return [
          for (var i = 0; i < layers.length; i++)
            rust_bool.PathfinderPiece(
              sourceIndex: i,
              polygons: layers[i].polygons,
            ),
        ];
      case rust_bool.PathfinderOpKind.merge:
        final seen = <int, int>{};
        final merged = <rust_bool.PathfinderPiece>[];
        for (var i = 0; i < layers.length; i++) {
          final ck = layers[i].colorKey;
          final existingIdx = seen[ck];
          if (existingIdx != null) {
            final prev = merged[existingIdx];
            merged[existingIdx] = rust_bool.PathfinderPiece(
              sourceIndex: i,
              polygons: [...prev.polygons, ...layers[i].polygons],
            );
          } else {
            seen[ck] = merged.length;
            merged.add(
              rust_bool.PathfinderPiece(
                sourceIndex: i,
                polygons: layers[i].polygons,
              ),
            );
          }
        }
        return merged;
      case rust_bool.PathfinderOpKind.crop:
        if (layers.length < 2) return const [];
        return [
          rust_bool.PathfinderPiece(
            sourceIndex: 0,
            polygons: layers.first.polygons,
          ),
        ];
      case rust_bool.PathfinderOpKind.outline:
        return [
          for (var i = 0; i < layers.length; i++)
            rust_bool.PathfinderPiece(
              sourceIndex: i,
              polygons: layers[i]
                  .polygons
                  .map(
                    (p) => rust.Polygon2D(
                      outer: p.outer.length >= 3 ? [...p.outer, p.outer.first] : p.outer,
                      holes: const [],
                      areaMm2: -1.0,
                    ),
                  )
                  .toList(growable: false),
            ),
        ];
    }
  }

  @override
  Future<List<rust.Polygon2D>> simplifyPolygons({
    required List<rust.Polygon2D> polygons,
    required double toleranceMm,
  }) async {
    simplifyCalls++;
    lastSimplifyToleranceMm = toleranceMm;
    return polygons
        .map((poly) {
          if (poly.areaMm2 < 0) {
            return rust.Polygon2D(
              outer: _fakeRdpOpen(poly.outer, toleranceMm),
              holes: const [],
              areaMm2: -1.0,
            );
          }
          final nextOuter = _fakeRdpClosed(poly.outer, toleranceMm);
          return rust.Polygon2D(
            outer: nextOuter,
            holes: poly.holes
                .map((h) =>
                    rust.Ring2D(points: _fakeRdpClosed(h.points, toleranceMm)))
                .toList(growable: false),
            areaMm2: computeRingAreaMm2(nextOuter),
          );
        })
        .toList(growable: false);
  }

  @override
  Future<List<rust.Polygon2D>> offsetPolygons({
    required List<rust.Polygon2D> polygons,
    required double deltaMm,
  }) async {
    offsetCalls++;
    lastOffsetDeltaMm = deltaMm;
    if (polygons.isEmpty) return const [];
    if (deltaMm.abs() <= 1e-6) return polygons;

    final out = <rust.Polygon2D>[];
    for (final poly in polygons) {
      final isOpen = poly.areaMm2 < 0 || poly.outer.length < 3;
      if (isOpen) {
        if (deltaMm > 0 && poly.outer.length >= 2) {
          var minX = double.infinity;
          var minY = double.infinity;
          var maxX = double.negativeInfinity;
          var maxY = double.negativeInfinity;
          for (final p in poly.outer) {
            if (p.x < minX) minX = p.x;
            if (p.y < minY) minY = p.y;
            if (p.x > maxX) maxX = p.x;
            if (p.y > maxY) maxY = p.y;
          }
          final outer = buildRectangleRing(
            minX - deltaMm,
            minY - deltaMm,
            maxX + deltaMm,
            maxY + deltaMm,
          );
          out.add(
            rust.Polygon2D(
              outer: outer,
              holes: const [],
              areaMm2: computeRingAreaMm2(outer),
            ),
          );
        }
        continue;
      }

      var minX = double.infinity;
      var minY = double.infinity;
      var maxX = double.negativeInfinity;
      var maxY = double.negativeInfinity;
      for (final p in poly.outer) {
        if (p.x < minX) minX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.x > maxX) maxX = p.x;
        if (p.y > maxY) maxY = p.y;
      }
      final w = maxX - minX;
      final h = maxY - minY;
      final nextW = w + 2 * deltaMm;
      final nextH = h + 2 * deltaMm;
      if (nextW <= 0.1 || nextH <= 0.1) continue;
      final cx = (minX + maxX) * 0.5;
      final cy = (minY + maxY) * 0.5;
      final sx = w > 1e-6 ? nextW / w : 1.0;
      final sy = h > 1e-6 ? nextH / h : 1.0;
      final nextOuter = poly.outer
          .map(
            (p) => rust.Point2D(
              x: cx + (p.x - cx) * sx,
              y: cy + (p.y - cy) * sy,
            ),
          )
          .toList(growable: false);
      final nextHoles = poly.holes
          .map((hole) {
            final hs = hole.points;
            var hMinX = double.infinity;
            var hMinY = double.infinity;
            var hMaxX = double.negativeInfinity;
            var hMaxY = double.negativeInfinity;
            for (final p in hs) {
              if (p.x < hMinX) hMinX = p.x;
              if (p.y < hMinY) hMinY = p.y;
              if (p.x > hMaxX) hMaxX = p.x;
              if (p.y > hMaxY) hMaxY = p.y;
            }
            final hw = hMaxX - hMinX;
            final hh = hMaxY - hMinY;
            final nhw = hw - 2 * deltaMm;
            final nhh = hh - 2 * deltaMm;
            if (nhw <= 0.1 || nhh <= 0.1) return null;
            final hcx = (hMinX + hMaxX) * 0.5;
            final hcy = (hMinY + hMaxY) * 0.5;
            final hsx = hw > 1e-6 ? nhw / hw : 1.0;
            final hsy = hh > 1e-6 ? nhh / hh : 1.0;
            return rust.Ring2D(
              points: hs
                  .map(
                    (p) => rust.Point2D(
                      x: hcx + (p.x - hcx) * hsx,
                      y: hcy + (p.y - hcy) * hsy,
                    ),
                  )
                  .toList(growable: false),
            );
          })
          .whereType<rust.Ring2D>()
          .toList(growable: false);
      final outerArea = computeRingAreaMm2(nextOuter);
      final holeArea = nextHoles.fold<double>(
        0.0,
        (sum, r) => sum + computeRingAreaMm2(r.points),
      );
      out.add(
        rust.Polygon2D(
          outer: nextOuter,
          holes: nextHoles,
          areaMm2: math.max(0.0, outerArea - holeArea),
        ),
      );
    }
    return out;
  }

  @override
  Future<List<rust.Polygon2D>> expandStrokePolygons({
    required List<rust.Polygon2D> polygons,
    required double strokeWidthMm,
  }) async {
    expandStrokeCalls++;
    final hw = strokeWidthMm * 0.5;
    if (polygons.isEmpty || hw <= 1e-4) return const [];
    final out = <rust.Polygon2D>[];
    for (final poly in polygons) {
      if (poly.outer.length < 2) continue;
      final isOpen = poly.areaMm2 < 0 || poly.outer.length < 3;
      if (isOpen) {
        var minX = double.infinity;
        var minY = double.infinity;
        var maxX = double.negativeInfinity;
        var maxY = double.negativeInfinity;
        for (final p in poly.outer) {
          if (p.x < minX) minX = p.x;
          if (p.y < minY) minY = p.y;
          if (p.x > maxX) maxX = p.x;
          if (p.y > maxY) maxY = p.y;
        }
        final outer = buildRectangleRing(minX - hw, minY - hw, maxX + hw, maxY + hw);
        out.add(rust.Polygon2D(
          outer: outer,
          holes: const [],
          areaMm2: computeRingAreaMm2(outer),
        ));
      } else {
        var minX = double.infinity;
        var minY = double.infinity;
        var maxX = double.negativeInfinity;
        var maxY = double.negativeInfinity;
        for (final p in poly.outer) {
          if (p.x < minX) minX = p.x;
          if (p.y < minY) minY = p.y;
          if (p.x > maxX) maxX = p.x;
          if (p.y > maxY) maxY = p.y;
        }
        final outer = buildRectangleRing(minX - hw, minY - hw, maxX + hw, maxY + hw);
        final hasHole = (maxX - minX) > strokeWidthMm && (maxY - minY) > strokeWidthMm;
        final holes = hasHole
            ? [
                rust.Ring2D(
                  points: buildRectangleRing(
                    minX + hw,
                    minY + hw,
                    maxX - hw,
                    maxY - hw,
                  ).reversed.toList(growable: false),
                ),
              ]
            : const <rust.Ring2D>[];
        final holeArea = holes.fold<double>(
          0.0,
          (sum, h) => sum + computeRingAreaMm2(h.points),
        );
        out.add(rust.Polygon2D(
          outer: outer,
          holes: holes,
          areaMm2: math.max(0.0, computeRingAreaMm2(outer) - holeArea),
        ));
      }
    }
    return out;
  }

  @override
  Future<List<List<rust.Polygon2D>>> knifeCutPolygons({
    required List<rust.Polygon2D> polygons,
    required rust.Point2D cutStart,
    required rust.Point2D cutEnd,
  }) async {
    knifeCalls++;
    final dx = cutEnd.x - cutStart.x;
    final dy = cutEnd.y - cutStart.y;
    final cutLen = math.sqrt(dx * dx + dy * dy);
    if (polygons.isEmpty || cutLen < 0.05) return const [];

    final groups = <List<rust.Polygon2D>>[];
    final untouched = <rust.Polygon2D>[];
    var anyCut = false;

    for (final poly in polygons) {
      final isOpen = poly.areaMm2 < 0 || poly.outer.length < 3;
      if (isOpen) {
        final pieces = _fakeSplitOpen(poly.outer, cutStart, cutEnd);
        if (pieces != null) {
          anyCut = true;
          for (final piece in pieces) {
            groups.add([
              rust.Polygon2D(
                outer: piece,
                holes: const [],
                areaMm2: -1.0,
              ),
            ]);
          }
        } else {
          untouched.add(poly);
        }
      } else {
        // Clip convex/rectangular polygon against the two half-planes of cutStart -> cutEnd.
        final pos = _clipHalfPlane(poly.outer, cutStart, cutEnd, keepPositive: true);
        final neg = _clipHalfPlane(poly.outer, cutStart, cutEnd, keepPositive: false);
        final posArea = pos.length >= 3 ? computeRingAreaMm2(pos) : 0.0;
        final negArea = neg.length >= 3 ? computeRingAreaMm2(neg) : 0.0;
        if (posArea > 0.05 && negArea > 0.05) {
          anyCut = true;
          groups.add([
            rust.Polygon2D(outer: pos, holes: const [], areaMm2: posArea),
          ]);
          groups.add([
            rust.Polygon2D(outer: neg, holes: const [], areaMm2: negArea),
          ]);
        } else {
          untouched.add(poly);
        }
      }
    }

    if (!anyCut) return const [];
    if (untouched.isNotEmpty) groups.add(untouched);
    return groups;
  }

  @override
  Future<String> exportSvg({
    required List<rust.StudioObject> objects,
    required String label,
  }) async {
    exportSvgCalls++;
    if (objects.isEmpty) {
      throw StateError('No visible vector objects to export as SVG');
    }
    final buf = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<svg xmlns="http://www.w3.org/2000/svg" width="80.000mm" height="80.000mm" viewBox="0 0 80.000 80.000">',
      )
      ..writeln('  <title>$label</title>');
    for (final o in objects) {
      final fillHex =
          '#${o.colorR.toRadixString(16).padLeft(2, '0')}${o.colorG.toRadixString(16).padLeft(2, '0')}${o.colorB.toRadixString(16).padLeft(2, '0')}'
              .toUpperCase();
      final fillAttr = o.hasFill ? fillHex : 'none';
      final hasStroke = o.strokeColorIndex != null && o.strokeWidthMm > 0;
      String strokeAttrs = 'stroke="none"';
      if (hasStroke) {
        final sc = BrotherPalette.byIndex(o.strokeColorIndex!);
        final strokeHex =
            '#${sc.r.toRadixString(16).padLeft(2, '0')}${sc.g.toRadixString(16).padLeft(2, '0')}${sc.b.toRadixString(16).padLeft(2, '0')}'
                .toUpperCase();
        strokeAttrs =
            'stroke="$strokeHex" stroke-width="${o.strokeWidthMm.toStringAsFixed(2)}"';
      }
      buf.writeln(
        '  <path id="${o.id}" d="M 0 0 L 10 0 L 10 10 Z" fill="$fillAttr" $strokeAttrs/>',
      );
    }
    buf.writeln('</svg>');
    return buf.toString();
  }

  @override
  Future<List<rust.Polygon2D>> generateTextPolygons({
    required String text,
    required rust_text.TextFontStyle fontStyle,
    required double fontSizeMm,
    required double letterSpacingMm,
    required rust_text.TextAlignment alignment,
    required double arcAngleDeg,
    required double arcRadiusMm,
    required double originX,
    required double originY,
  }) async {
    generateTextCalls++;
    return generateFallbackTextPolygons(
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
  Future<rust.SatinRails?> autoConvertToSatin({
    required List<rust.Polygon2D> polygons,
    required double satinWidthMm,
  }) async {
    autoSatinCalls++;
    final poly = polygons.where((p) => p.outer.length >= 2).firstOrNull;
    if (poly == null) return null;
    final hw = (satinWidthMm * 0.5).clamp(0.3, 6.0);
    final railA = poly.outer
        .map((p) => rust.Point2D(x: p.x - hw, y: p.y - hw))
        .toList(growable: true);
    final railB = poly.outer
        .map((p) => rust.Point2D(x: p.x + hw, y: p.y + hw))
        .toList(growable: true);
    if (poly.areaMm2 >= 0 && poly.outer.length >= 3) {
      railA.add(railA.first);
      railB.add(railB.first);
    }
    final rungs = <rust.Ring2D>[
      if (railA.length >= 2 && railB.length >= 2)
        rust.Ring2D(points: [railA[1], railB[1]]),
    ];
    return rust.SatinRails(
      railA: railA,
      railB: railB,
      rungs: rungs,
      reverseMode: rust.ReverseRailsMode.automatic,
    );
  }
}

double _perpDist(rust.Point2D p, rust.Point2D a, rust.Point2D b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final lenSq = dx * dx + dy * dy;
  if (lenSq <= 1e-12) {
    return math.sqrt((p.x - a.x) * (p.x - a.x) + (p.y - a.y) * (p.y - a.y));
  }
  return ((p.x - a.x) * dy - (p.y - a.y) * dx).abs() / math.sqrt(lenSq);
}

void _rdpMark(
  List<rust.Point2D> pts,
  int start,
  int end,
  double tol,
  List<bool> keep,
) {
  if (end <= start + 1) return;
  var maxD = -1.0;
  var split = start;
  for (var i = start + 1; i < end; i++) {
    final d = _perpDist(pts[i], pts[start], pts[end]);
    if (d > maxD) {
      maxD = d;
      split = i;
    }
  }
  if (maxD > tol && split > start && split < end) {
    keep[split] = true;
    _rdpMark(pts, start, split, tol, keep);
    _rdpMark(pts, split, end, tol, keep);
  }
}

List<rust.Point2D> _fakeRdpOpen(List<rust.Point2D> pts, double tol) {
  if (pts.length <= 2 || tol <= 0) return pts;
  final keep = List<bool>.filled(pts.length, false);
  keep[0] = true;
  keep[pts.length - 1] = true;
  _rdpMark(pts, 0, pts.length - 1, tol, keep);
  return [for (var i = 0; i < pts.length; i++) if (keep[i]) pts[i]];
}

List<rust.Point2D> _fakeRdpClosed(List<rust.Point2D> pts, double tol) {
  if (pts.length <= 3 || tol <= 0) return pts;
  final half = pts.length ~/ 2;
  final arc1 = pts.sublist(0, half + 1);
  final arc2 = [...pts.sublist(half), pts.first];
  final s1 = _fakeRdpOpen(arc1, tol);
  final s2 = _fakeRdpOpen(arc2, tol);
  final combined = [
    ...s1.sublist(0, s1.length - 1),
    ...s2.sublist(0, s2.length - 1),
  ];
  return combined.length >= 3 ? combined : pts.sublist(0, 3);
}

/// Convenience helper for sending Delete/Backspace key events in tests.
Future<void> pressKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

List<List<rust.Point2D>>? _fakeSplitOpen(
  List<rust.Point2D> pts,
  rust.Point2D a,
  rust.Point2D b,
) {
  if (pts.length < 2) return null;
  final pieces = <List<rust.Point2D>>[];
  var current = <rust.Point2D>[pts.first];
  var cuts = 0;

  double dist(rust.Point2D p, rust.Point2D q) =>
      math.sqrt((p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y));

  for (var i = 0; i < pts.length - 1; i++) {
    final p0 = pts[i];
    final p1 = pts[i + 1];
    final rx = p1.x - p0.x;
    final ry = p1.y - p0.y;
    final sx = b.x - a.x;
    final sy = b.y - a.y;
    final denom = rx * sy - ry * sx;
    if (denom.abs() > 1e-10) {
      final qpx = a.x - p0.x;
      final qpy = a.y - p0.y;
      final t = (qpx * sy - qpy * sx) / denom;
      final u = (qpx * ry - qpy * rx) / denom;
      if (t >= -1e-6 && t <= 1.0 + 1e-6 && u >= -1e-6 && u <= 1.0 + 1e-6) {
        final tc = t.clamp(0.0, 1.0);
        final hit = rust.Point2D(x: p0.x + rx * tc, y: p0.y + ry * tc);
        if (dist(hit, pts.first) > 1e-4 && dist(hit, pts.last) > 1e-4) {
          if (dist(current.last, hit) > 1e-4) current.add(hit);
          if (current.length >= 2) {
            pieces.add(current);
            cuts++;
          }
          current = [hit];
        }
      }
    }
    if (dist(current.last, p1) > 1e-4) current.add(p1);
  }
  if (current.length >= 2) pieces.add(current);
  return (cuts >= 1 && pieces.length >= 2) ? pieces : null;
}

List<rust.Point2D> _clipHalfPlane(
  List<rust.Point2D> ring,
  rust.Point2D a,
  rust.Point2D b, {
  required bool keepPositive,
}) {
  if (ring.length < 3) return const [];
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  double side(rust.Point2D p) {
    final s = dx * (p.y - a.y) - dy * (p.x - a.x);
    return keepPositive ? s : -s;
  }

  final output = <rust.Point2D>[];
  for (var i = 0; i < ring.length; i++) {
    final curr = ring[i];
    final prev = ring[(i + ring.length - 1) % ring.length];
    final currS = side(curr);
    final prevS = side(prev);
    final currIn = currS >= 0;
    final prevIn = prevS >= 0;

    if (currIn) {
      if (!prevIn) {
        final denom = prevS - currS;
        if (denom.abs() > 1e-10) {
          final t = prevS / denom;
          output.add(
            rust.Point2D(
              x: prev.x + (curr.x - prev.x) * t,
              y: prev.y + (curr.y - prev.y) * t,
            ),
          );
        }
      }
      output.add(curr);
    } else if (prevIn) {
      final denom = prevS - currS;
      if (denom.abs() > 1e-10) {
        final t = prevS / denom;
        output.add(
          rust.Point2D(
            x: prev.x + (curr.x - prev.x) * t,
            y: prev.y + (curr.y - prev.y) * t,
          ),
        );
      }
    }
  }
  return output;
}
