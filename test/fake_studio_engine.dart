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
  int booleanCalls = 0;
  rust_bool.BooleanOpKind? lastBooleanOp;
  int simplifyCalls = 0;
  double? lastSimplifyToleranceMm;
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
