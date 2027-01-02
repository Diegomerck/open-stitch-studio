import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/src/rust/geom/boolean.dart';
import 'package:open_stitch_studio/src/rust/geom/lettering.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
import 'package:open_stitch_studio/studio/bezier_path.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/studio/text_lettering.dart';
import 'package:open_stitch_studio/studio/ttf_outline_parser.dart';

import 'fake_studio_engine.dart';

/// Builds a minimal valid TrueType SFNT buffer with a single square glyph `'A'`
/// (Unicode 0x41) to exercise `TtfFontParser` completely offline.
Uint8List buildSyntheticSquareTtf() {
  // Build tables: head, hhea, maxp, hmtx, cmap, loca, glyf
  final head = ByteData(54)
    ..setUint16(18, 1000, Endian.big) // unitsPerEm
    ..setInt16(50, 0, Endian.big); // short loca

  final hhea = ByteData(36)..setUint16(34, 1, Endian.big); // numHMetrics = 1
  final maxp = ByteData(6)..setUint16(4, 2, Endian.big); // numGlyphs = 2 (.notdef + 'A')
  final hmtx = ByteData(8)
    ..setUint16(0, 600, Endian.big)
    ..setUint16(4, 700, Endian.big);

  // cmap format 4 mapping 0x41 ('A') -> glyph 1, plus sentinel 0xFFFF
  final cmap = ByteData(4 + 8 + 32)
    ..setUint16(0, 0, Endian.big)
    ..setUint16(2, 1, Endian.big)
    ..setUint16(4, 3, Endian.big) // Windows
    ..setUint16(6, 1, Endian.big) // Unicode BMP
    ..setUint32(8, 12, Endian.big) // subtable offset
    ..setUint16(12, 4, Endian.big) // format 4
    ..setUint16(14, 32, Endian.big) // length
    ..setUint16(18, 4, Endian.big) // segCountX2 = 2 * 2
    ..setUint16(26, 0x0041, Endian.big) // endCode[0]
    ..setUint16(28, 0xFFFF, Endian.big) // endCode[1]
    ..setUint16(32, 0x0041, Endian.big) // startCode[0]
    ..setUint16(34, 0xFFFF, Endian.big) // startCode[1]
    ..setInt16(36, 1 - 0x0041, Endian.big) // idDelta[0] -> gid 1
    ..setInt16(38, 1, Endian.big); // idDelta[1]

  // Simple glyph 1: 4-point square (0,0)-(500,0)-(500,700)-(0,700)
  final glyfList = <int>[
    0x00, 0x01, // numContours = 1
    0x00, 0x00, 0x00, 0x00, 0x01, 0xF4, 0x02, 0xBC, // bbox
    0x00, 0x03, // endPtsOfContours[0] = 3
    0x00, 0x00, // instructionLength = 0
    // flags: all on-curve (0x01), non-short signed delta
    0x01, 0x01, 0x01, 0x01,
    // x deltas: 0, +500, 0, -500
    0x00, 0x00, 0x01, 0xF4, 0x00, 0x00, 0xFE, 0x0C,
    // y deltas: 0, 0, +700, 0
    0x00, 0x00, 0x00, 0x00, 0x02, 0xBC, 0x00, 0x00,
  ];
  // Pad glyf to even length
  if (glyfList.length % 2 != 0) glyfList.add(0);
  final glyf = Uint8List.fromList(glyfList);

  final loca = ByteData(6)
    ..setUint16(0, 0, Endian.big)
    ..setUint16(2, 0, Endian.big) // glyph 0 empty
    ..setUint16(4, glyf.length ~/ 2, Endian.big);

  final entries = <(String, Uint8List)>[
    ('cmap', cmap.buffer.asUint8List()),
    ('glyf', glyf),
    ('head', head.buffer.asUint8List()),
    ('hhea', hhea.buffer.asUint8List()),
    ('hmtx', hmtx.buffer.asUint8List()),
    ('loca', loca.buffer.asUint8List()),
    ('maxp', maxp.buffer.asUint8List()),
  ];

  final headerSize = 12 + entries.length * 16;
  var total = headerSize;
  for (final (_, b) in entries) {
    total += b.length;
  }
  final out = Uint8List(total);
  final dir = ByteData.sublistView(out);
  dir.setUint32(0, 0x00010000, Endian.big);
  dir.setUint16(4, entries.length, Endian.big);

  var cursor = headerSize;
  for (var i = 0; i < entries.length; i++) {
    final (tag, body) = entries[i];
    final rec = 12 + i * 16;
    for (var c = 0; c < 4; c++) {
      out[rec + c] = tag.codeUnitAt(c);
    }
    dir.setUint32(rec + 8, cursor, Endian.big);
    dir.setUint32(rec + 12, body.length, Endian.big);
    out.setRange(cursor, cursor + body.length, body);
    cursor += body.length;
  }
  return out;
}

void main() {
  group('Group 3 — Direct Bézier Segment Drag', () {
    test('drags straight and curved segments directly using Bernstein weights', () {
      const straight = StudioBezierPath(
        closed: false,
        anchors: [
          BezierAnchor(position: Point2D(x: 0, y: 0)),
          BezierAnchor(position: Point2D(x: 40, y: 0)),
        ],
      );
      final hit = hitTestBezierSegment(straight, 20, 0.2, toleranceMm: 2.0);
      expect(hit, isNotNull);
      expect(hit!.segmentIndex, 0);

      final bent = dragBezierCurveSegment(
        straight,
        segmentIndex: 0,
        t: 0.5,
        dx: 0.0,
        dy: -10.0,
      );
      final mid = evaluateCubicBezier(
        bent.anchors[0].position,
        bent.anchors[0].outHandle!,
        bent.anchors[1].inHandle!,
        bent.anchors[1].position,
        0.5,
      );
      expect(mid.y, closeTo(-10.0, 0.1));
    });
  });

  group('Group 3 — Arc & Spiral Primitives', () {
    test('builds arc, closed pie, and spiral polylines and commits to controller', () async {
      final arc = buildArcPolyline(0, 0, 40, 40, sweepAngleDeg: 180);
      expect(arc.length, greaterThan(10));
      final pie = buildArcPolyline(0, 0, 40, 40, sweepAngleDeg: 90, closedPie: true);
      expect(pie.first.x, closeTo(20.0, 1e-4));
      final spiral = buildSpiralPolyline(0, 0, 40, 40, turns: 3.0);
      expect(spiral.length, greaterThan(60));

      final ctrl = StudioController(engine: FakeStudioEngine());
      await ctrl.importSvgText('<svg/>', fileName: 'prim.svg');
      final before = ctrl.activeItems.length;
      ctrl.setArcSweepDeg(220);
      ctrl.setArcClosedPie(false);
      await ctrl.commitArcPrimitive(0, 0, 30, 30);
      expect(ctrl.activeItems.length, before + 1);
      expect(isOpenPolygon(ctrl.activeItems.last.baseObject.polygons.first), isTrue);

      ctrl.setSpiralTurns(4.0);
      await ctrl.commitSpiralPrimitive(10, 10, 50, 50);
      expect(ctrl.activeItems.length, before + 2);
      expect(isOpenPolygon(ctrl.activeItems.last.baseObject.polygons.first), isTrue);
      ctrl.dispose();
    });
  });

  group('Group 3 — Text on Arbitrary Path & Pure-Dart TTF Parser', () {
    test('warps glyph polygons onto arbitrary polyline path preserving holes', () {
      final straight = [
        Polygon2D(
          outer: const [
            Point2D(x: 0, y: -10),
            Point2D(x: 10, y: -10),
            Point2D(x: 10, y: 0),
            Point2D(x: 0, y: 0),
          ],
          holes: const [
            Ring2D(points: [
              Point2D(x: 2, y: -8),
              Point2D(x: 8, y: -8),
              Point2D(x: 8, y: -2),
              Point2D(x: 2, y: -2),
            ]),
          ],
          areaMm2: 64,
        ),
      ];
      final path = [
        const Point2D(x: 0, y: 0),
        const Point2D(x: 50, y: 0),
        const Point2D(x: 50, y: 50),
      ];
      final warped = warpPolygonsOntoPath(straight, path, startOffsetMm: 10.0);
      expect(warped.length, 1);
      expect(warped.first.holes.length, 1);
      expect(warped.first.outer.first.x, closeTo(10.0, 0.2));
    });

    test('parses synthetic TrueType SFNT buffer and lays out glyph polygons', () {
      final bytes = buildSyntheticSquareTtf();
      final parser = TtfFontParser.parse(bytes);
      expect(parser, isNotNull);
      expect(parser!.glyphIdForChar(0x41), 1);
      final polys = parser.layoutTextPolygons(
        text: 'AA',
        fontSizeMm: 20.0,
        letterSpacingMm: 1.0,
        alignment: TextAlignment.left,
      );
      expect(polys.length, 2);
      expect(polys.first.outer.length, 4);
    });
  });

  group('Group 3 — Pathfinder Crop/Outline & Compound Paths', () {
    test('controller runs crop, outline, make and release compound path with Undo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      await ctrl.importSvgText('<svg/>', fileName: 'cp.svg');
      expect(ctrl.activeItems.length, 2);

      // Make compound path
      ctrl.selectAllActiveObjects();
      expect(ctrl.canMakeCompoundPath, isTrue);
      final made = await ctrl.makeCompoundPath();
      expect(made, isTrue);
      expect(ctrl.activeItems.length, 1);
      expect(ctrl.activeItems.first.baseObject.polygons.length, 2);

      // Release compound path
      expect(ctrl.canReleaseCompoundPath, isTrue);
      final released = await ctrl.releaseCompoundPath();
      expect(released, 2);
      expect(ctrl.activeItems.length, 2);

      // Pathfinder Crop & Outline
      ctrl.selectAllActiveObjects();
      final cropped = await ctrl.applyPathfinderOp(PathfinderOpKind.crop);
      expect(cropped, isTrue);
      await ctrl.undo();
      final outlined = await ctrl.applyPathfinderOp(PathfinderOpKind.outline);
      expect(outlined, isTrue);
      expect(ctrl.activeItems.first.baseObject.polygons.first.areaMm2, lessThan(0.0));
      ctrl.dispose();
    });
  });
}
