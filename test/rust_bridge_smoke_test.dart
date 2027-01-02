@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:open_stitch_studio/src/rust/api/bridge_api.dart';
import 'package:open_stitch_studio/src/rust/geom/boolean.dart';
import 'package:open_stitch_studio/src/rust/geom/lettering.dart';
import 'package:open_stitch_studio/src/rust/model/element.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
import 'package:open_stitch_studio/src/rust/open_stitch_bridge.dart';
import 'package:open_stitch_studio/src/rust/trace/vtracer_engine.dart';

String? _findCoreLibraryPath() {
  final candidates = <String>[
    if (Platform.isWindows) ...[
      'rust/open_stitch_core/target/debug/open_stitch_core.dll',
      'rust/open_stitch_core/target/release/open_stitch_core.dll',
    ] else if (Platform.isMacOS) ...[
      'rust/open_stitch_core/target/debug/libopen_stitch_core.dylib',
      'rust/open_stitch_core/target/release/libopen_stitch_core.dylib',
    ] else ...[
      'rust/open_stitch_core/target/debug/libopen_stitch_core.so',
      'rust/open_stitch_core/target/release/libopen_stitch_core.so',
    ],
  ];

  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) return file.absolute.path;
  }
  return null;
}

void main() {
  final libPath = _findCoreLibraryPath();

  setUpAll(() async {
    if (libPath != null) {
      await OpenStitchBridge.ensureInitialized(
        externalLibrary: ExternalLibrary.open(libPath),
      );
    }
  });

  test(
    'Rust bridge reports version and matches Brother palette',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () {
      expect(openStitchCoreVersion(), '0.1.0');

      final gold = matchBrotherColor(r: 255, g: 217, b: 17);
      expect(gold.index, 58);
      expect(gold.name, 'Harvest Gold');

      final black = matchBrotherColor(r: 3, g: 3, b: 3);
      expect(black.index, 20);
      expect(black.name, 'Black');
    },
  );

  test(
    'Rust bridge traces PNG in cutout mode',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () async {
      final image = img.Image(width: 120, height: 120, numChannels: 4);
      img.fill(image, color: img.ColorRgba8(255, 255, 255, 255));
      img.fillCircle(
        image,
        x: 60,
        y: 60,
        radius: 40,
        color: img.ColorRgba8(0, 0, 0, 255),
      );
      img.fillCircle(
        image,
        x: 60,
        y: 60,
        radius: 36,
        color: img.ColorRgba8(255, 217, 17, 255),
      );
      final pngBytes = img.encodePng(image);

      final doc = await traceImage(
        imageBytes: pngBytes,
        config: const TraceConfig(
          clustering: TraceClusteringMode.colorCluster,
          targetWidthMm: 80.0,
          colorPrecision: 6,
          layerDifference: 16,
          filterSpeckle: 1,
          cornerThreshold: 60,
          spliceThreshold: 45,
          lengthThreshold: 4.0,
          watershedDetail: 128,
          removeBackground: true,
          snapDarkOutlines: true,
          flattenToleranceMm: 0.06,
        ),
      );

      expect(doc.sourceWidthPx, 120);
      expect(doc.widthMm, closeTo(80.0, 1e-6));
      expect(doc.shapes.any((s) => s.brotherIndex == 58), isTrue);
      expect(doc.shapes.any((s) => s.brotherIndex == 20), isTrue);
    },
  );

  test(
    'Rust bridge imports SVG with holes scaled to mm',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () async {
      const svg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="100" height="100">
  <path id="donut" fill="#FE370F" fill-rule="evenodd"
    d="M 10 10 L 90 10 L 90 90 L 10 90 Z M 30 30 L 70 30 L 70 70 L 30 70 Z" />
</svg>
''';
      final doc = await importSvg(svgText: svg, targetWidthMm: 50.0);
      expect(doc.widthMm, closeTo(50.0, 1e-6));
      expect(doc.shapes.length, 1);
      expect(doc.shapes.first.brotherIndex, 28);
      expect(doc.shapes.first.polygons.first.holes.length, 1);
    },
  );

  test(
    'Rust bridge generates Tatami + Satin stitches and exports valid #PES0001',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () async {
      const defaults = StitchParams(
        angleDeg: 45.0,
        rowSpacingMm: 0.40,
        maxStitchLengthMm: 3.0,
        staggers: 4,
        pullCompMm: 0.20,
        pullCompPercent: 0.0,
        expandMm: 0.0,
        underpath: true,
        gapFillRows: 0,
        edgeRunUnderlay: true,
        tatamiUnderlay: false,
        tatamiUnderlayInsetMm: 0.6,
        tatamiUnderlaySpacingMm: 1.2,
        tatamiUnderlayAngleOffsetDeg: 90.0,
        runningStitchLengthMm: 2.5,
        runningStitchToleranceMm: 0.15,
        satinMethod: SatinMethod.satin,
        satinWidthMm: 1.6,
        satinSpacingMm: 0.40,
        satinPushCompMm: 0.0,
        satinPullCompMm: 0.15,
        satinPullCompPercent: 0.0,
        satinMaxStitchLengthMm: 7.0,
        satinSplitMethod: SatinSplitMethod.default_,
        satinShortStitchDistanceMm: 0.25,
        satinShortStitchInsetPercent: 15.0,
        satinCenterWalkUnderlay: true,
        satinContourUnderlay: false,
        satinZigzagUnderlay: false,
        satinContourInsetMm: 0.4,
        satinZigzagSpacingMm: 1.8,
        lockStitches: true,
        beanRepeats: 1,
      );
      const machine = MachineConfig(
        hoopWidthMm: 100.0,
        hoopHeightMm: 100.0,
        maxStitchLengthMm: 7.0,
      );

      final sq = Polygon2D(
        outer: const [
          Point2D(x: 0.0, y: 0.0),
          Point2D(x: 16.0, y: 0.0),
          Point2D(x: 16.0, y: 16.0),
          Point2D(x: 0.0, y: 16.0),
        ],
        holes: const [],
        areaMm2: 256.0,
      );
      final tatamiObj = StudioObject(
        id: 'fill_1',
        brotherIndex: 58,
        brotherName: 'Harvest Gold',
        colorR: 255,
        colorG: 217,
        colorB: 17,
        visible: true,
        isDarkOutline: false,
        stitchType: StitchType.tatamiFill,
        polygons: [sq],
        params: defaults,
        hasFill: true,
        strokeWidthMm: 0.0,
      );
      final satinObj = StudioObject(
        id: 'satin_1',
        brotherIndex: 20,
        brotherName: 'Black',
        colorR: 0,
        colorG: 0,
        colorB: 0,
        visible: true,
        isDarkOutline: true,
        stitchType: StitchType.satinColumn,
        polygons: const [],
        satinRails: const SatinRails(
          railA: [Point2D(x: 0.0, y: 20.0), Point2D(x: 16.0, y: 20.0)],
          railB: [Point2D(x: 16.0, y: 23.0), Point2D(x: 0.0, y: 23.0)],
          rungs: [
            Ring2D(
              points: [Point2D(x: 8.0, y: 19.0), Point2D(x: 8.0, y: 24.0)],
            ),
          ],
          reverseMode: ReverseRailsMode.automatic,
        ),
        params: defaults,
        hasFill: false,
        strokeColorIndex: 20,
        strokeWidthMm: 1.0,
      );

      final order = autorouteObjectOrder(objects: [tatamiObj, satinObj]);
      expect(order.length, 2);

      final plan = await generateStitches(
        objects: [tatamiObj, satinObj],
        machine: machine,
      );
      expect(plan.colorCount, 2);
      expect(plan.totalStitches, greaterThan(200));
      expect(plan.exceedsHoop, isFalse);

      final pesBytes = await exportPes(
        plan: plan,
        label: 'Rust Test',
        offsetXMm: 0.0,
        offsetYMm: 0.0,
      );
      final bd = ByteData.sublistView(pesBytes);
      expect(ascii.decode(pesBytes.sublist(0, 8)), '#PES0001');
      final pecOffset = bd.getUint32(8, Endian.little);
      expect(pecOffset, 22);
      expect(ascii.decode(pesBytes.sublist(pecOffset, pecOffset + 3)), 'LA:');
      expect(
        ascii.decode(pesBytes.sublist(pecOffset + 3, pecOffset + 19)),
        'RUST TEST       ',
      );
      expect(pesBytes[pecOffset + 48], 1); // 2 colors - 1
      expect(pesBytes[pecOffset + 49], 58); // Harvest Gold
      expect(pesBytes[pecOffset + 50], 20); // Black

      final dstBytes = await exportDst(
        plan: plan,
        label: 'Rust Test',
        offsetXMm: 0.0,
        offsetYMm: 0.0,
      );
      expect(dstBytes.length, greaterThanOrEqualTo(515));
      expect(ascii.decode(dstBytes.sublist(0, 3)), 'LA:');
      expect(
        ascii.decode(dstBytes.sublist(3, 19)),
        'RUST TEST       ',
      );
      expect(dstBytes.sublist(dstBytes.length - 3), [0x00, 0x00, 0xF3]);

      final jefBytes = await exportJef(
        plan: plan,
        label: 'Rust Test',
        offsetXMm: 0.0,
        offsetYMm: 0.0,
      );
      final jefBd = ByteData.sublistView(jefBytes);
      final jefStitchOffset = jefBd.getUint32(0, Endian.little);
      final jefThreadCount = jefBd.getUint32(24, Endian.little);
      expect(jefThreadCount, 2);
      expect(jefStitchOffset, 116 + 8 * 2);
      expect(jefBytes.sublist(jefBytes.length - 2), [0x80, 0x10]);

      final expBytes = await exportExp(
        plan: plan,
        label: 'Rust Test',
        offsetXMm: 0.0,
        offsetYMm: 0.0,
      );
      expect(expBytes.length, greaterThan(6));
      expect(expBytes.length % 2, 0);
      expect(expBytes.sublist(expBytes.length - 2), [0x80, 0x80]);
      // Contains at least one Melco color change marker [0x80, 0x01, 0x00, 0x00].
      var hasColorChange = false;
      for (var i = 0; i + 3 < expBytes.length; i += 2) {
        if (expBytes[i] == 0x80 &&
            expBytes[i + 1] == 0x01 &&
            expBytes[i + 2] == 0x00 &&
            expBytes[i + 3] == 0x00) {
          hasColorChange = true;
          break;
        }
      }
      expect(hasColorChange, isTrue);

      final vp3Bytes = await exportVp3(
        plan: plan,
        label: 'Rust Test',
        offsetXMm: 0.0,
        offsetYMm: 0.0,
      );
      expect(vp3Bytes.length, greaterThan(32));
      expect(ascii.decode(vp3Bytes.sublist(0, 5)), '%vsm%');
      expect(vp3Bytes[5], 0);

      final xxxBytes = await exportXxx(
        plan: plan,
        label: 'Rust Test',
        offsetXMm: 0.0,
        offsetYMm: 0.0,
      );
      expect(xxxBytes.length, greaterThanOrEqualTo(256 + 4 + 84));
      expect(
        xxxBytes.sublist(xxxBytes.length - 88, xxxBytes.length - 84),
        [0x7F, 0x7F, 0x02, 0x14],
      );

      final husBytes = await exportHus(
        plan: plan,
        label: 'Rust Test',
        offsetXMm: 0.0,
        offsetYMm: 0.0,
      );
      expect(husBytes.length, greaterThan(42));
      expect(
        ByteData.sublistView(husBytes).getUint32(0, Endian.little),
        0x00C8AF5B,
      );
    },
  );

  test(
    'Rust bridge runs boolean ops, RDP simplify, and SVG export round-trip',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () async {
      final outer = Polygon2D(
        outer: const [
          Point2D(x: 0.0, y: 0.0),
          Point2D(x: 20.0, y: 0.0),
          Point2D(x: 20.0, y: 20.0),
          Point2D(x: 0.0, y: 20.0),
        ],
        holes: const [],
        areaMm2: 400.0,
      );
      final inner = Polygon2D(
        outer: const [
          Point2D(x: 5.0, y: 5.0),
          Point2D(x: 15.0, y: 5.0),
          Point2D(x: 15.0, y: 15.0),
          Point2D(x: 5.0, y: 15.0),
        ],
        holes: const [],
        areaMm2: 100.0,
      );
      final shifted = Polygon2D(
        outer: const [
          Point2D(x: 10.0, y: 0.0),
          Point2D(x: 30.0, y: 0.0),
          Point2D(x: 30.0, y: 20.0),
          Point2D(x: 10.0, y: 20.0),
        ],
        holes: const [],
        areaMm2: 400.0,
      );
      final disjoint = Polygon2D(
        outer: const [
          Point2D(x: 50.0, y: 50.0),
          Point2D(x: 60.0, y: 50.0),
          Point2D(x: 60.0, y: 60.0),
          Point2D(x: 50.0, y: 60.0),
        ],
        holes: const [],
        areaMm2: 100.0,
      );

      final unionRes = await booleanPolygons(
        subject: [outer],
        clip: [shifted],
        op: BooleanOpKind.union,
      );
      expect(unionRes.length, 1);
      expect(unionRes.first.areaMm2, closeTo(600.0, 0.5));

      final diffRes = await booleanPolygons(
        subject: [outer],
        clip: [inner],
        op: BooleanOpKind.difference,
      );
      expect(diffRes.length, 1);
      expect(diffRes.first.holes.length, 1);
      expect(diffRes.first.areaMm2, closeTo(300.0, 0.5));

      final interRes = await booleanPolygons(
        subject: [outer],
        clip: [shifted],
        op: BooleanOpKind.intersect,
      );
      expect(interRes.length, 1);
      expect(interRes.first.areaMm2, closeTo(200.0, 0.5));

      final emptyRes = await booleanPolygons(
        subject: [outer],
        clip: [disjoint],
        op: BooleanOpKind.intersect,
      );
      expect(emptyRes, isEmpty);

      // RDP simplify on dense 120-vertex circle.
      final denseCircle = Polygon2D(
        outer: List<Point2D>.generate(120, (i) {
          final a = 2.0 * math.pi * i / 120.0;
          return Point2D(x: 20.0 * math.cos(a), y: 20.0 * math.sin(a));
        }),
        holes: const [],
        areaMm2: math.pi * 400.0,
      );
      final simplified = simplifyPolygons(
        polygons: [denseCircle],
        toleranceMm: 0.25,
      );
      expect(simplified.length, 1);
      expect(simplified.first.outer.length, lessThan(40));

      // SVG export + round-trip via importSvg.
      const defaults = StitchParams(
        angleDeg: 45.0,
        rowSpacingMm: 0.40,
        maxStitchLengthMm: 3.0,
        staggers: 4,
        pullCompMm: 0.20,
        pullCompPercent: 0.0,
        expandMm: 0.0,
        underpath: true,
        gapFillRows: 0,
        edgeRunUnderlay: true,
        tatamiUnderlay: false,
        tatamiUnderlayInsetMm: 0.6,
        tatamiUnderlaySpacingMm: 1.2,
        tatamiUnderlayAngleOffsetDeg: 90.0,
        runningStitchLengthMm: 2.5,
        runningStitchToleranceMm: 0.15,
        satinMethod: SatinMethod.satin,
        satinWidthMm: 1.6,
        satinSpacingMm: 0.40,
        satinPushCompMm: 0.0,
        satinPullCompMm: 0.15,
        satinPullCompPercent: 0.0,
        satinMaxStitchLengthMm: 7.0,
        satinSplitMethod: SatinSplitMethod.default_,
        satinShortStitchDistanceMm: 0.25,
        satinShortStitchInsetPercent: 15.0,
        satinCenterWalkUnderlay: true,
        satinContourUnderlay: false,
        satinZigzagUnderlay: false,
        satinContourInsetMm: 0.4,
        satinZigzagSpacingMm: 1.8,
        lockStitches: true,
        beanRepeats: 1,
      );
      final obj = StudioObject(
        id: 'donut_vec',
        brotherIndex: 58,
        brotherName: 'Harvest Gold',
        colorR: 255,
        colorG: 217,
        colorB: 17,
        visible: true,
        isDarkOutline: false,
        stitchType: StitchType.tatamiFill,
        polygons: diffRes,
        params: defaults,
        hasFill: true,
        strokeWidthMm: 0.0,
      );
      final svg = await exportSvg(objects: [obj], label: 'Phase 7 Test');
      expect(svg, contains('<svg'));
      expect(svg, contains('fill-rule="evenodd"'));
      final reimported = await importSvg(svgText: svg, targetWidthMm: 20.0);
      expect(reimported.shapes.length, 1);
      expect(reimported.shapes.first.polygons.first.holes.length, 1);
    },
  );

  test(
    'Rust bridge generates curved lettering polygons and auto-converts Satin columns',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () async {
      final textPolys = await generateTextPolygons(
        text: 'HOLA O',
        fontStyle: TextFontStyle.blockBold,
        fontSizeMm: 12.0,
        letterSpacingMm: 0.8,
        alignment: TextAlignment.center,
        arcAngleDeg: 45.0,
        arcRadiusMm: 40.0,
        originX: 0.0,
        originY: 0.0,
      );
      expect(textPolys.length, greaterThanOrEqualTo(4));
      expect(textPolys.any((p) => p.holes.isNotEmpty), isTrue);

      final ring = Polygon2D(
        outer: const [
          Point2D(x: 0.0, y: 0.0),
          Point2D(x: 20.0, y: 0.0),
          Point2D(x: 20.0, y: 20.0),
          Point2D(x: 0.0, y: 20.0),
        ],
        holes: const [
          Ring2D(
            points: [
              Point2D(x: 3.0, y: 3.0),
              Point2D(x: 3.0, y: 17.0),
              Point2D(x: 17.0, y: 17.0),
              Point2D(x: 17.0, y: 3.0),
            ],
          ),
        ],
        areaMm2: 204.0,
      );
      final rails = autoConvertToSatin(polygons: [ring], satinWidthMm: 2.5);
      expect(rails, isNotNull);
      expect(rails!.railA.length, greaterThanOrEqualTo(5));
      expect(rails.railB.length, greaterThanOrEqualTo(5));
      expect(rails.rungs, isNotEmpty);
    },
  );

  test(
    'Rust bridge offsets polygons outward and inward via cavalier_contours',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () async {
      final sq = Polygon2D(
        outer: const [
          Point2D(x: 0.0, y: 0.0),
          Point2D(x: 10.0, y: 0.0),
          Point2D(x: 10.0, y: 10.0),
          Point2D(x: 0.0, y: 10.0),
        ],
        holes: const [],
        areaMm2: 100.0,
      );

      final expanded = await offsetPolygons(polygons: [sq], deltaMm: 2.0);
      expect(expanded.length, 1);
      expect(expanded.first.areaMm2, closeTo(192.57, 2.5));

      final inset = await offsetPolygons(polygons: [sq], deltaMm: -2.0);
      expect(inset.length, 1);
      expect(inset.first.areaMm2, closeTo(36.0, 0.5));
    },
  );

  test(
    'Rust bridge cuts closed square and open polyline via knifeCutPolygons',
    skip: libPath == null ? 'open_stitch_core native library not built' : false,
    () async {
      final sq = Polygon2D(
        outer: const [
          Point2D(x: 0.0, y: 0.0),
          Point2D(x: 20.0, y: 0.0),
          Point2D(x: 20.0, y: 20.0),
          Point2D(x: 0.0, y: 20.0),
        ],
        holes: const [],
        areaMm2: 400.0,
      );
      final closedCut = await knifeCutPolygons(
        polygons: [sq],
        cutStart: const Point2D(x: -5.0, y: 10.0),
        cutEnd: const Point2D(x: 25.0, y: 10.0),
      );
      expect(closedCut.length, 2);
      expect(closedCut[0].first.areaMm2, closeTo(200.0, 1.0));
      expect(closedCut[1].first.areaMm2, closeTo(200.0, 1.0));

      final line = Polygon2D(
        outer: const [Point2D(x: 0.0, y: 0.0), Point2D(x: 20.0, y: 0.0)],
        holes: const [],
        areaMm2: -1.0,
      );
      final openCut = await knifeCutPolygons(
        polygons: [line],
        cutStart: const Point2D(x: 10.0, y: -5.0),
        cutEnd: const Point2D(x: 10.0, y: 5.0),
      );
      expect(openCut.length, 2);
      expect(openCut[0].first.areaMm2, lessThan(0.0));
      expect(openCut[1].first.areaMm2, lessThan(0.0));
    },
  );
}
