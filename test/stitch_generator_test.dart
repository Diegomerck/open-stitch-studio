import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:open_stitch_studio/exporters/brother_palette.dart';
import 'package:open_stitch_studio/exporters/pes_exporter.dart';
import 'package:open_stitch_studio/models/design.dart';
import 'package:open_stitch_studio/models/stitch_object.dart';
import 'package:open_stitch_studio/models/stitch_point.dart';
import 'package:open_stitch_studio/pipeline/color_quantizer.dart';
import 'package:open_stitch_studio/pipeline/stitch_generator.dart';
import 'package:open_stitch_studio/pipeline/vectorizer.dart';

void main() {
  const generator = StitchGenerator();

  final square = Polygon2D(
    outer: const [
      Point2D(0, 0),
      Point2D(20, 0),
      Point2D(20, 20),
      Point2D(0, 20),
    ],
  );

  group('Running Stitch', () {
    test('covers polygon perimeter with step length <= stitchLengthMm', () {
      const maxLen = 3.0;
      final stitches = generator.generate(
        polygons: [square],
        fillType: StitchFillType.runningStitch,
        stitchLengthMm: maxLen,
      );

      expect(stitches, isNotEmpty);
      expect(stitches.first.type, StitchType.jump);

      final needleDrops =
          stitches.where((s) => s.type == StitchType.stitch).toList();
      expect(needleDrops.length, greaterThan(4));

      // Verify first and last needle drop close back to origin.
      expect(needleDrops.first.x, closeTo(0, 1e-6));
      expect(needleDrops.first.y, closeTo(0, 1e-6));
      expect(needleDrops.last.x, closeTo(0, 1e-6));
      expect(needleDrops.last.y, closeTo(0, 1e-6));

      // Every consecutive normal stitch respects maxLen.
      for (var i = 1; i < needleDrops.length; i++) {
        final d = needleDrops[i - 1].distanceTo(needleDrops[i]);
        expect(d, lessThanOrEqualTo(maxLen + 1e-6));
      }
    });
  });

  group('Tatami Fill', () {
    test('generates bounded stitches at 0, 45, and 90 degrees', () {
      for (final angle in [0.0, 45.0, 90.0]) {
        final stitches = generator.generate(
          polygons: [square],
          fillType: StitchFillType.tatamiFill,
          stitchAngleDeg: angle,
          densityMm: 1.0,
          stitchLengthMm: 4.0,
        );

        final needleDrops =
            stitches.where((s) => s.type == StitchType.stitch).toList();
        expect(
          needleDrops.length,
          greaterThan(40),
          reason: 'Expected substantial fill at $angle degrees',
        );

        for (final pt in needleDrops) {
          expect(pt.x, greaterThanOrEqualTo(-0.01));
          expect(pt.x, lessThanOrEqualTo(20.01));
          expect(pt.y, greaterThanOrEqualTo(-0.01));
          expect(pt.y, lessThanOrEqualTo(20.01));
        }
      }
    });

    test('finer density produces more stitches than coarser density', () {
      final dense = generator.generate(
        polygons: [square],
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 0.0,
        densityMm: 0.5,
        stitchLengthMm: 3.0,
      );
      final sparse = generator.generate(
        polygons: [square],
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 0.0,
        densityMm: 2.0,
        stitchLengthMm: 3.0,
      );

      final denseCount =
          dense.where((s) => s.type == StitchType.stitch).length;
      final sparseCount =
          sparse.where((s) => s.type == StitchType.stitch).length;
      expect(denseCount, greaterThan(sparseCount * 2));
    });

    test('excludes interior holes from fill stitches', () {
      final donut = Polygon2D(
        outer: const [
          Point2D(0, 0),
          Point2D(30, 0),
          Point2D(30, 30),
          Point2D(0, 30),
        ],
        holes: const [
          [
            Point2D(10, 10),
            Point2D(10, 20),
            Point2D(20, 20),
            Point2D(20, 10),
          ],
        ],
      );

      final stitches = generator.generate(
        polygons: [donut],
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 0.0,
        densityMm: 1.0,
        stitchLengthMm: 2.5,
      );

      final needleDrops =
          stitches.where((s) => s.type == StitchType.stitch).toList();
      expect(needleDrops, isNotEmpty);

      // No needle drop should land strictly inside the hole (10..20, 10..20).
      for (final pt in needleDrops) {
        final insideHole =
            pt.x > 10.05 && pt.x < 19.95 && pt.y > 10.05 && pt.y < 19.95;
        expect(
          insideHole,
          isFalse,
          reason: 'Found needle drop inside hole at $pt',
        );
      }
    });
  });

  group('Fill + Outline & Smart Defaults', () {
    test('cycles auto-offset default angles across layers', () {
      expect(StitchGenerator.defaultAngleForLayer(0), 45.0);
      expect(StitchGenerator.defaultAngleForLayer(1), 135.0);
      expect(StitchGenerator.defaultAngleForLayer(2), 0.0);
      expect(StitchGenerator.defaultAngleForLayer(3), 90.0);
      expect(
        StitchGenerator.defaultAngleForLayer(8),
        StitchGenerator.defaultAngleForLayer(0),
      );
    });

    test('fillAndOutline produces Tatami fill plus perimeter outline stitches',
        () {
      final fillOnly = generator.generate(
        polygons: [square],
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 45.0,
        densityMm: 0.40,
        stitchLengthMm: 3.0,
      );
      final both = generator.generate(
        polygons: [square],
        fillType: StitchFillType.fillAndOutline,
        stitchAngleDeg: 45.0,
        densityMm: 0.40,
        stitchLengthMm: 3.0,
      );
      final viaFlag = generator.generate(
        polygons: [square],
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 45.0,
        densityMm: 0.40,
        stitchLengthMm: 3.0,
        addBorderOutline: true,
      );

      final fillOnlyCount =
          fillOnly.where((s) => s.type == StitchType.stitch).length;
      final bothCount = both.where((s) => s.type == StitchType.stitch).length;
      final flagCount =
          viaFlag.where((s) => s.type == StitchType.stitch).length;

      expect(bothCount, greaterThan(fillOnlyCount));
      expect(flagCount, bothCount);

      final needleDrops =
          both.where((s) => s.type == StitchType.stitch).toList();
      for (final corner in square.outer) {
        final hasCorner = needleDrops.any(
          (pt) =>
              (pt.x - corner.x).abs() < 0.05 && (pt.y - corner.y).abs() < 0.05,
        );
        expect(
          hasCorner,
          isTrue,
          reason: 'Expected perimeter stitch at corner $corner',
        );
      }
    });

    test('fillAndOutline traces outer and hole perimeters without filling hole',
        () {
      final donut = Polygon2D(
        outer: const [
          Point2D(0, 0),
          Point2D(30, 0),
          Point2D(30, 30),
          Point2D(0, 30),
        ],
        holes: const [
          [
            Point2D(10, 10),
            Point2D(10, 20),
            Point2D(20, 20),
            Point2D(20, 10),
          ],
        ],
      );

      final stitches = generator.generate(
        polygons: [donut],
        fillType: StitchFillType.fillAndOutline,
        stitchAngleDeg: 0.0,
        densityMm: 0.8,
        stitchLengthMm: 3.0,
      );
      final needleDrops =
          stitches.where((s) => s.type == StitchType.stitch).toList();

      for (final pt in needleDrops) {
        final insideHole =
            pt.x > 10.05 && pt.x < 19.95 && pt.y > 10.05 && pt.y < 19.95;
        expect(
          insideHole,
          isFalse,
          reason: 'Found needle drop inside hole at $pt',
        );
      }

      // Hole outline corner should be present.
      expect(
        needleDrops.any(
          (pt) => (pt.x - 10).abs() < 0.05 && (pt.y - 10).abs() < 0.05,
        ),
        isTrue,
      );
    });

    test('detects thin dark linework layers accurately', () {
      final thinStroke = [
        const Polygon2D(
          outer: [
            Point2D(0, 0),
            Point2D(40, 0),
            Point2D(40, 1.5),
            Point2D(0, 1.5),
          ],
        ),
      ];
      final thickSquare = [square];

      expect(
        StitchGenerator.isThinDarkLayer(
          polygons: thinStroke,
          colorArgb: 0xFF101010,
        ),
        isTrue,
      );
      expect(
        StitchGenerator.isThinDarkLayer(
          polygons: thickSquare,
          colorArgb: 0xFF101010,
        ),
        isFalse,
      );
      expect(
        StitchGenerator.isThinDarkLayer(
          polygons: thinStroke,
          colorArgb: 0xFFFFFF00,
        ),
        isFalse,
      );
    });
  });

  group('Vectorizer speck cleanup & small features', () {
    test('default 0.05% threshold keeps small features and drops tiny noise',
        () {
      // 100x100 = 10,000 px => default 0.05% threshold is 5 px.
      final image = img.Image(width: 100, height: 100, numChannels: 4);
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 100; x++) {
          if (x >= 10 && x < 70 && y >= 10 && y < 70) {
            // Large navy block with a tiny 2x2 (4 px = 0.04%) red speck inside.
            if (x >= 30 && x < 32 && y >= 30 && y < 32) {
              image.setPixelRgba(x, y, 237, 23, 31, 255);
            } else {
              image.setPixelRgba(x, y, 14, 31, 124, 255);
            }
          } else if (x >= 80 && x < 82 && y >= 80 && y < 82) {
            // Disconnected 2x2 (4 px = 0.04%) red noise speck outside.
            image.setPixelRgba(x, y, 237, 23, 31, 255);
          } else if (x >= 80 && x < 84 && y >= 20 && y < 24) {
            // Important 4x4 (16 px = 0.16%) red feature outside.
            image.setPixelRgba(x, y, 237, 23, 31, 255);
          } else {
            image.setPixelRgba(x, y, 0, 0, 0, 0);
          }
        }
      }

      final quantized = const ColorQuantizer().quantizeBytes(
        Uint8List.fromList(img.encodePng(image)),
        colorCount: 2,
        despeckle: false,
      );
      expect(quantized.paletteArgb.length, 2);

      final layers = const Vectorizer().vectorize(
        quantized,
        targetWidthMm: 100.0,
        preserveAllColors: false,
      );
      // Both colors survive; tiny 4 px noise specks are removed, 16 px feature stays.
      expect(layers.length, 2);
      final navyLayer = layers[0];
      final redLayer = layers[1];
      expect(navyLayer.polygons.length, 1);
      expect(navyLayer.polygons.first.holes, isEmpty);
      expect(redLayer.polygons.length, 1);
    });

    test('preserves all quantized colors even when a color has tiny highlights',
        () {
      final image = img.Image(width: 100, height: 100, numChannels: 4);
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 100; x++) {
          if (x >= 10 && x < 90 && y >= 10 && y < 90) {
            if (x >= 48 && x < 51 && y >= 48 && y < 51) {
              // Tiny 3x3 (9 px) white eye highlight.
              image.setPixelRgba(x, y, 255, 255, 255, 255);
            } else if (x >= 40 && x < 60 && y >= 40 && y < 60) {
              // Black pupil.
              image.setPixelRgba(x, y, 10, 10, 10, 255);
            } else if (x >= 20 && x < 35 && y >= 60 && y < 75) {
              // Red cheek.
              image.setPixelRgba(x, y, 237, 23, 31, 255);
            } else {
              // Yellow body.
              image.setPixelRgba(x, y, 255, 230, 20, 255);
            }
          } else {
            image.setPixelRgba(x, y, 0, 0, 0, 0);
          }
        }
      }

      final quantized = const ColorQuantizer().quantizeBytes(
        Uint8List.fromList(img.encodePng(image)),
        colorCount: 4,
      );
      expect(quantized.paletteArgb.length, 4);

      final layers = const Vectorizer().vectorize(
        quantized,
        targetWidthMm: 90.0,
        minAreaFraction: 0.005, // Even at aggressive threshold, preserveAllColors keeps all 4.
        preserveAllColors: true,
      );
      expect(layers.length, 4);

      final objects = <StitchObject>[
        for (var i = 0; i < layers.length; i++)
          () {
            final layer = layers[i];
            final brother = BrotherPalette.findNearestArgb(layer.colorArgb);
            final autoThin = StitchGenerator.isDarkColor(layer.colorArgb);
            final stitches = generator.generate(
              polygons: layer.polygons,
              fillType: StitchFillType.fillAndOutline,
              stitchAngleDeg: StitchGenerator.defaultAngleForLayer(i),
              autoThinStrokesAsRunning: autoThin,
            );
            return StitchObject(
              id: 'layer_$i',
              name: brother.name,
              color: brother.toThreadColor(),
              sourceColorArgb: layer.colorArgb,
              fillType: StitchFillType.fillAndOutline,
              stitchAngleDeg: StitchGenerator.defaultAngleForLayer(i),
              densityMm: 0.40,
              stitchLengthMm: 3.0,
              polygons: layer.polygons,
              stitches: stitches,
              autoThinStrokes: autoThin,
            );
          }(),
      ];

      final design = EmbroideryDesign(
        name: 'KEEP_COLORS',
        targetWidthMm: 90.0,
        targetHeightMm: 90.0,
        objects: objects,
      );
      expect(design.activeColorCount, 4);
      for (final obj in design.objects) {
        expect(obj.stitchCount, greaterThan(0));
      }
    });
  });

  group('Dark linework & per-component auto outlines', () {
    test('ColorQuantizer preserves 1-px black lines during despeckle', () {
      final image = img.Image(width: 60, height: 60, numChannels: 4);
      for (var y = 0; y < 60; y++) {
        for (var x = 0; x < 60; x++) {
          if (y == 30 && x >= 10 && x < 50) {
            // 1-pixel thick black stroke across bright yellow field.
            image.setPixelRgba(x, y, 10, 10, 10, 255);
          } else {
            image.setPixelRgba(x, y, 255, 225, 30, 255);
          }
        }
      }

      final quantized = const ColorQuantizer().quantizeBytes(
        Uint8List.fromList(img.encodePng(image)),
        colorCount: 2,
        despeckle: true,
      );
      expect(quantized.paletteArgb.length, 2);

      // Find the dark cluster.
      var darkCluster = -1;
      for (var i = 0; i < quantized.paletteArgb.length; i++) {
        if (StitchGenerator.isDarkColor(quantized.paletteArgb[i])) {
          darkCluster = i;
        }
      }
      expect(darkCluster, isNot(-1));

      // Every pixel along the 1-px black stroke must survive despeckling.
      for (var x = 10; x < 50; x++) {
        expect(quantized.labelMap[30 * 60 + x], darkCluster);
      }
    });

    test('snaps dark outline and adjacent anti-aliased edge to #20 Black', () {
      final image = img.Image(width: 60, height: 60, numChannels: 4);
      for (var y = 0; y < 60; y++) {
        for (var x = 0; x < 60; x++) {
          if (y == 30 && x >= 10 && x < 50) {
            // Slightly brownish dark linework (luma ~31).
            image.setPixelRgba(x, y, 45, 30, 10, 255);
          } else if (y == 29 && x >= 10 && x < 50) {
            // Anti-aliased dark brown edge adjacent to linework (luma ~72).
            image.setPixelRgba(x, y, 95, 70, 20, 255);
          } else {
            image.setPixelRgba(x, y, 255, 225, 30, 255);
          }
        }
      }

      final quantized = const ColorQuantizer().quantizeBytes(
        Uint8List.fromList(img.encodePng(image)),
        colorCount: 2,
        despeckle: true,
        snapDarkestToBlack: true,
      );
      expect(quantized.paletteArgb.length, 2);

      // Dark cluster must be pinned to pure black -> Brother #20 Black.
      expect(quantized.paletteArgb.contains(0xFF000000), isTrue);
      final blackCluster = quantized.paletteArgb.indexOf(0xFF000000);
      expect(
        BrotherPalette.findNearestArgb(quantized.paletteArgb[blackCluster]).index,
        20,
      );

      // Both the stroke (y=30) and adjacent anti-aliased edge (y=29) snap to black.
      for (var x = 10; x < 50; x++) {
        expect(quantized.labelMap[30 * 60 + x], blackCluster);
        expect(quantized.labelMap[29 * 60 + x], blackCluster);
      }
    });

    test('dark layer with wide and thin regions gets continuous fill plus perimeter outline',
        () {
      const wideSquare = Polygon2D(
        outer: [
          Point2D(0, 0),
          Point2D(20, 0),
          Point2D(20, 20),
          Point2D(0, 20),
        ],
      );
      const thinBar = Polygon2D(
        outer: [
          Point2D(30, 0),
          Point2D(60, 0),
          Point2D(60, 1.2),
          Point2D(30, 1.2),
        ],
      );

      final stitches = generator.generate(
        polygons: const [wideSquare, thinBar],
        fillType: StitchFillType.fillAndOutline,
        stitchAngleDeg: 45.0,
        densityMm: 0.40,
        stitchLengthMm: 3.0,
        autoThinStrokesAsRunning: true,
      );

      final needleDrops =
          stitches.where((s) => s.type == StitchType.stitch).toList();

      // Wide square receives dense interior Tatami fill stitches.
      final wideInterior = needleDrops
          .where((p) => p.x > 3 && p.x < 17 && p.y > 3 && p.y < 17)
          .length;
      expect(wideInterior, greaterThan(50));

      // Thin bar receives continuous fill + perimeter outline vertices.
      final thinDrops =
          needleDrops.where((p) => p.x >= 29.9 && p.x <= 60.1).toList();
      expect(thinDrops.length, greaterThan(10));
      for (final corner in thinBar.outer) {
        final hasCorner = thinDrops.any(
          (p) => (p.x - corner.x).abs() < 0.05 && (p.y - corner.y).abs() < 0.05,
        );
        expect(hasCorner, isTrue, reason: 'Missing thin stroke corner $corner');
      }
    });

    test('Outline Boost closes 1-2 px gaps and bridges diagonal steps while keeping white highlights',
        () {
      final image = img.Image(width: 80, height: 80, numChannels: 4);
      for (var y = 0; y < 80; y++) {
        for (var x = 0; x < 80; x++) {
          image.setPixelRgba(x, y, 255, 225, 30, 255); // Yellow background
        }
      }

      // Draw a dashed 1-px black line with a 1-px gap, a 2-px gap, and a diagonal step.
      for (var x = 10; x < 20; x++) {
        image.setPixelRgba(x, 20, 10, 10, 10, 255);
      }
      // 1-px gap at x=20
      for (var x = 21; x < 30; x++) {
        image.setPixelRgba(x, 20, 10, 10, 10, 255);
      }
      // 2-px gap at x=30, 31
      for (var x = 32; x < 42; x++) {
        image.setPixelRgba(x, 20, 10, 10, 10, 255);
      }
      // Diagonal step down-right at (42, 21) .. (50, 21)
      for (var x = 42; x < 50; x++) {
        image.setPixelRgba(x, 21, 10, 10, 10, 255);
      }

      // Also draw a black pupil with a bright 3x3 white eye highlight inside.
      for (var y = 45; y < 65; y++) {
        for (var x = 45; x < 65; x++) {
          if (x >= 53 && x < 56 && y >= 53 && y < 56) {
            image.setPixelRgba(x, y, 255, 255, 255, 255);
          } else {
            image.setPixelRgba(x, y, 10, 10, 10, 255);
          }
        }
      }

      final pngBytes = Uint8List.fromList(img.encodePng(image));
      final boosted = const ColorQuantizer().quantizeBytes(
        pngBytes,
        colorCount: 3,
        despeckle: true,
        snapDarkestToBlack: true,
        outlineBoost: true,
      );

      final blackIdx = boosted.paletteArgb.indexOf(0xFF000000);
      expect(blackIdx, isNot(-1));
      // 1-px gap (x=20) and 2-px gap (x=30, 31) must be bridged into black.
      expect(boosted.labelMap[20 * 80 + 20], blackIdx);
      expect(boosted.labelMap[20 * 80 + 30], blackIdx);
      expect(boosted.labelMap[20 * 80 + 31], blackIdx);

      // Vectorized black layer should have exactly 2 components:
      // 1 continuous bridged stroke + 1 pupil (not 4 fragmented dashes).
      final layers = const Vectorizer().vectorize(
        boosted,
        targetWidthMm: 80.0,
      );
      final blackLayer = layers.firstWhere((l) => l.colorArgb == 0xFF000000);
      expect(blackLayer.polygons.length, 2);

      // White eye highlight must still exist as its own layer.
      final whiteLayer = layers.where((l) => !StitchGenerator.isDarkColor(l.colorArgb) && ((l.colorArgb & 0xFF) > 200));
      expect(whiteLayer, isNotEmpty);
    });

    test('Outline Boost preserves thin black outline during downscaling', () {
      // 400x400 image with a thin 2-px black horizontal stroke downscaled to 100px.
      final image = img.Image(width: 400, height: 400, numChannels: 4);
      for (var y = 0; y < 400; y++) {
        for (var x = 0; x < 400; x++) {
          if (y >= 200 && y <= 201 && x >= 60 && x < 340) {
            image.setPixelRgba(x, y, 5, 5, 5, 255);
          } else {
            image.setPixelRgba(x, y, 255, 225, 30, 255);
          }
        }
      }

      final quantized = const ColorQuantizer().quantizeBytes(
        Uint8List.fromList(img.encodePng(image)),
        colorCount: 2,
        maxDimension: 100,
        despeckle: true,
        snapDarkestToBlack: true,
        outlineBoost: true,
      );

      final blackIdx = quantized.paletteArgb.indexOf(0xFF000000);
      expect(blackIdx, isNot(-1));
      // Downscaled line at y=50 should remain continuous from x=16..84.
      for (var x = 16; x < 84; x++) {
        expect(quantized.labelMap[50 * 100 + x], blackIdx);
      }
    });

    test('greedy nearest-neighbor ordering reduces jump travel distance', () {
      Polygon2D boxAt(double x) => Polygon2D(
            outer: [
              Point2D(x, 0),
              Point2D(x + 4, 0),
              Point2D(x + 4, 4),
              Point2D(x, 4),
            ],
          );

      // Scrambled zig-zag order: 0 -> 80 -> 6 -> 86
      final scrambled = [boxAt(0), boxAt(80), boxAt(6), boxAt(86)];
      final ordered = StitchGenerator.orderPolygonsNearestNeighbor(scrambled);
      expect(ordered.map((p) => p.outer.first.x).toList(), [0.0, 6.0, 80.0, 86.0]);

      final stitches = generator.generate(
        polygons: scrambled,
        fillType: StitchFillType.runningStitch,
        stitchLengthMm: 2.0,
      );

      // Measure total jump/trim travel distance between transitions.
      var jumpDistance = 0.0;
      for (var i = 1; i < stitches.length; i++) {
        if (stitches[i].type != StitchType.stitch) {
          jumpDistance += stitches[i - 1].distanceTo(stitches[i]);
        }
      }
      // Optimal chain jump distance is ~74 mm (from x=6..10 to x=80, plus small
      // 2 mm gaps), far below zig-zag (~230+ mm).
      expect(jumpDistance, lessThan(90.0));
    });

    test('fills small compact dark shapes (nose) with Tatami instead of hollow box',
        () {
      // 2.5 x 2.5 mm compact square (like Pikachu's nose).
      const smallNose = Polygon2D(
        outer: [
          Point2D(10, 10),
          Point2D(12.5, 10),
          Point2D(12.5, 12.5),
          Point2D(10, 12.5),
        ],
      );

      expect(StitchGenerator.isCompactShape(smallNose), isTrue);
      expect(StitchGenerator.isThinPolygon(smallNose), isFalse);

      final stitches = generator.generate(
        polygons: const [smallNose],
        fillType: StitchFillType.fillAndOutline,
        stitchAngleDeg: 0.0,
        densityMm: 0.40,
        stitchLengthMm: 2.5,
        autoThinStrokesAsRunning: true,
      );
      final needleDrops =
          stitches.where((s) => s.type == StitchType.stitch).toList();

      // Interior scanlines at y in (10.15 .. 12.35) must exist (solid fill, not hollow).
      final interiorRows = needleDrops
          .where((p) => p.y > 10.15 && p.y < 12.35 && p.x >= 9.95 && p.x <= 12.55)
          .length;
      expect(interiorRows, greaterThanOrEqualTo(8));
    });

    test('Outline Boost morphological closing does not bloat 1-px line thickness',
        () {
      final image = img.Image(width: 60, height: 60, numChannels: 4);
      for (var y = 0; y < 60; y++) {
        for (var x = 0; x < 60; x++) {
          if (y == 30 && x >= 10 && x < 50) {
            image.setPixelRgba(x, y, 5, 5, 5, 255);
          } else {
            image.setPixelRgba(x, y, 255, 225, 30, 255);
          }
        }
      }

      final quantized = const ColorQuantizer().quantizeBytes(
        Uint8List.fromList(img.encodePng(image)),
        colorCount: 2,
        despeckle: true,
        snapDarkestToBlack: true,
        outlineBoost: true,
      );

      final blackIdx = quantized.paletteArgb.indexOf(0xFF000000);
      expect(blackIdx, isNot(-1));
      // Line remains 1-px thick at y=30 (rows 29 and 31 stay yellow).
      for (var x = 15; x < 45; x++) {
        expect(quantized.labelMap[30 * 60 + x], blackIdx);
        expect(quantized.labelMap[29 * 60 + x], isNot(blackIdx));
        expect(quantized.labelMap[31 * 60 + x], isNot(blackIdx));
      }
    });

    test('fills ear tip fused to thin outline solidly with no empty bands', () {
      // Single connected polygon: 8x8 mm wide ear tip at x=0..8, y=0..8 fused
      // to a long 1.0 mm thick outline arm at x=8..70, y=0..1.
      const fusedEarAndOutline = Polygon2D(
        outer: [
          Point2D(0, 0),
          Point2D(70, 0),
          Point2D(70, 1.0),
          Point2D(8, 1.0),
          Point2D(8, 8),
          Point2D(0, 8),
        ],
      );

      final stitches = generator.generate(
        polygons: const [fusedEarAndOutline],
        fillType: StitchFillType.fillAndOutline,
        stitchAngleDeg: 0.0,
        densityMm: 0.40,
        stitchLengthMm: 2.5,
        autoThinStrokesAsRunning: true,
      );
      final needleDrops =
          stitches.where((s) => s.type == StitchType.stitch).toList();

      // Wide ear tip interior (x in 0.5..7.5, y in 0.5..7.5) must be solidly
      // filled with continuous Tatami rows (~18 rows at 0.40 mm density).
      final earTipInterior = needleDrops
          .where((p) => p.x > 0.5 && p.x < 7.5 && p.y > 0.5 && p.y < 7.5)
          .length;
      expect(earTipInterior, greaterThan(40));

      // Verify there is no empty vertical band > 0.8 mm inside the ear tip.
      final earRows = needleDrops
          .where((p) => p.x >= 0.0 && p.x <= 8.0 && p.y > 0.1 && p.y < 7.9)
          .map((p) => p.y)
          .toList()
        ..sort();
      expect(earRows, isNotEmpty);
      for (var i = 1; i < earRows.length; i++) {
        expect(earRows[i] - earRows[i - 1], lessThanOrEqualTo(0.85));
      }
    });

    test('Pull Compensation expands outer boundary outward by 0.25 mm and shrinks holes',
        () {
      const donut = Polygon2D(
        outer: [
          Point2D(0, 0),
          Point2D(20, 0),
          Point2D(20, 20),
          Point2D(0, 20),
        ],
        holes: [
          [
            Point2D(6, 6),
            Point2D(6, 14),
            Point2D(14, 14),
            Point2D(14, 6),
          ],
        ],
      );

      final compensated = StitchGenerator.applyPullCompensation(donut, 0.25);
      expect(compensated.outer[0].x, closeTo(-0.25, 1e-4));
      expect(compensated.outer[0].y, closeTo(-0.25, 1e-4));
      expect(compensated.outer[2].x, closeTo(20.25, 1e-4));
      expect(compensated.outer[2].y, closeTo(20.25, 1e-4));

      // Hole shrinks inward by 0.25 mm so filled material expands into it.
      expect(compensated.holes.length, 1);
      expect(compensated.holes.first[0].x, closeTo(6.25, 1e-4));
      expect(compensated.holes.first[0].y, closeTo(6.25, 1e-4));
      expect(compensated.holes.first[2].x, closeTo(13.75, 1e-4));
      expect(compensated.holes.first[2].y, closeTo(13.75, 1e-4));
    });

    test('travel-stitches gaps < 2 mm, jumps 2-3 mm, trims > 3 mm, and minimizes jumps on rings',
        () {
      Polygon2D box(double x0, double x1) => Polygon2D(
            outer: [
              Point2D(x0, 0),
              Point2D(x1, 0),
              Point2D(x1, 4),
              Point2D(x0, 4),
            ],
          );

      // Closed rings return to their start vertex:
      // (0,0) -> (1.5,0) = 1.5 mm (< 2.0 mm -> travel stitch, no jump/trim)
      // (1.5,0) -> (4.0,0) = 2.5 mm (2.0..3.0 mm -> jump only)
      // (4.0,0) -> (10.0,0) = 6.0 mm (> 3.0 mm -> trim)
      final stitches = generator.generate(
        polygons: [
          box(0.0, 0.5),
          box(1.5, 2.0),
          box(4.0, 4.5),
          box(10.0, 10.5),
        ],
        fillType: StitchFillType.runningStitch,
        stitchLengthMm: 2.0,
      );

      final trims = stitches.where((s) => s.type == StitchType.trim).length;
      final jumps = stitches.where((s) => s.type == StitchType.jump).length;
      // 1 initial jump + 1 medium jump (2.5 mm) = 2 jumps; only 1 trim (6.0 mm).
      expect(trims, 1);
      expect(jumps, 2);

      // Hollow ring polygon (like a body outline): ribbon grouping should avoid
      // jumping across the hole on every scanline (far fewer than 20 jumps).
      const hollowRing = Polygon2D(
        outer: [
          Point2D(0, 0),
          Point2D(40, 0),
          Point2D(40, 40),
          Point2D(0, 40),
        ],
        holes: [
          [
            Point2D(2, 2),
            Point2D(2, 38),
            Point2D(38, 38),
            Point2D(38, 2),
          ],
        ],
      );
      final ringStitches = generator.generate(
        polygons: const [hollowRing],
        fillType: StitchFillType.fillAndOutline,
        stitchAngleDeg: 0.0,
        densityMm: 0.40,
        stitchLengthMm: 3.0,
      );
      final ringNonStitches =
          ringStitches.where((s) => s.type != StitchType.stitch).length;
      expect(ringNonStitches, lessThan(8));
    });

    test('Edge-Run Underlay emits an inset perimeter before Tatami fill', () {
      const box = Polygon2D(
        outer: [
          Point2D(0, 0),
          Point2D(20, 0),
          Point2D(20, 20),
          Point2D(0, 20),
        ],
      );

      final inset = StitchGenerator.insetPolygon(box, 0.4);
      expect(inset, isNotNull);
      expect(inset!.outer[0].x, closeTo(0.4, 1e-4));
      expect(inset.outer[0].y, closeTo(0.4, 1e-4));
      expect(inset.outer[2].x, closeTo(19.6, 1e-4));
      expect(inset.outer[2].y, closeTo(19.6, 1e-4));

      final withoutUnderlay = generator.generate(
        polygons: const [box],
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 0.0,
        densityMm: 1.0,
        stitchLengthMm: 3.0,
        edgeRunUnderlay: false,
      );
      final withUnderlay = generator.generate(
        polygons: const [box],
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 0.0,
        densityMm: 1.0,
        stitchLengthMm: 3.0,
        edgeRunUnderlay: true,
      );

      expect(withUnderlay.length, greaterThan(withoutUnderlay.length));
      // First needle drop must be on the 0.4 mm inset perimeter before Tatami rows.
      final firstDrop =
          withUnderlay.firstWhere((s) => s.type == StitchType.stitch);
      expect(firstDrop.x, closeTo(0.4, 1e-4));
      expect(firstDrop.y, closeTo(0.4, 1e-4));
    });
  });

  group('True Satin Column', () {
    test('alternates perpendicular to a horizontal path at ±widthMm/2 with no extra jumps',
        () {
      const path = [Point2D(0, 10), Point2D(20, 10)];
      final stitches = generator.generateSatinAlongPath(
        path,
        widthMm: 2.0,
        densityMm: 0.40,
        closed: false,
        centerWalkUnderlay: false,
      );

      expect(stitches, isNotEmpty);
      expect(stitches.first.type, StitchType.jump);
      // Zero jumps or trims after the initial positioning move.
      expect(
        stitches.skip(1).where((s) => s.type != StitchType.stitch),
        isEmpty,
      );

      final drops = stitches.where((s) => s.type == StitchType.stitch).toList();
      // 20 mm / 0.40 mm = 50 steps => 51 stitch points.
      expect(drops.length, 51);

      for (var i = 0; i < drops.length; i++) {
        expect(drops[i].x, closeTo(i * 0.40, 1e-4));
        // Alternates strictly between y = 11.0 (+1.0) and y = 9.0 (-1.0).
        final expectedY = i.isEven ? 11.0 : 9.0;
        expect(drops[i].y, closeTo(expectedY, 1e-4));
      }
    });

    test('alternates perpendicular to a diagonal path tangent', () {
      const path = [Point2D(0, 0), Point2D(10, 10)];
      const width = 3.0;
      final stitches = generator.generateSatinAlongPath(
        path,
        widthMm: width,
        densityMm: 0.50,
        closed: false,
        centerWalkUnderlay: false,
      );

      final drops = stitches.where((s) => s.type == StitchType.stitch).toList();
      expect(drops.length, greaterThan(20));

      double? prevSign;
      for (final p in drops) {
        // Signed perpendicular distance from line y = x.
        final signedDist = (p.y - p.x) / 1.4142135623730951;
        expect(signedDist.abs(), closeTo(width * 0.5, 1e-3));
        final sign = signedDist >= 0 ? 1.0 : -1.0;
        if (prevSign != null) {
          expect(sign, -prevSign);
        }
        prevSign = sign;
      }
    });

    test('finer densityMm produces more Satin zig-zag stitches', () {
      const path = [Point2D(0, 0), Point2D(15, 0)];
      final dense = generator.generateSatinAlongPath(
        path,
        widthMm: 2.0,
        densityMm: 0.30,
        closed: false,
      );
      final sparse = generator.generateSatinAlongPath(
        path,
        widthMm: 2.0,
        densityMm: 0.80,
        closed: false,
      );
      expect(dense.length, greaterThan(sparse.length * 2));
    });

    test('Center-Walk Underlay runs along centerline before Satin with zero extra jumps',
        () {
      const openPath = [Point2D(0, 5), Point2D(12, 5)];
      final stitches = generator.generateSatinAlongPath(
        openPath,
        widthMm: 2.0,
        densityMm: 0.40,
        closed: false,
        centerWalkUnderlay: true,
        underlayStepMm: 3.0,
      );

      // Only the initial positioning move should be a jump.
      expect(
        stitches.where((s) => s.type != StitchType.stitch).length,
        1,
      );

      final drops = stitches.where((s) => s.type == StitchType.stitch).toList();
      // First 5 drops run down y = 5.0 from x = 0 to x = 12 (3 mm steps).
      for (var i = 0; i < 5; i++) {
        expect(drops[i].y, closeTo(5.0, 1e-4));
        expect(drops[i].x, closeTo(i * 3.0, 1e-4));
      }
      // Immediately after underlay ends at x=12, Satin zig-zag returns along x.
      expect(drops[5].x, closeTo(12.0, 1e-4));
      expect((drops[5].y - 5.0).abs(), closeTo(1.0, 1e-4));
      expect((drops[6].y - 5.0).abs(), closeTo(1.0, 1e-4));
    });

    test('generate() supports StitchFillType.satin on closed Polygon2D', () {
      final stitches = generator.generate(
        polygons: [square],
        fillType: StitchFillType.satin,
        satinWidthMm: 2.4,
        satinDensityMm: 0.50,
        centerWalkUnderlay: true,
      );

      // Single closed contour => only the initial positioning jump.
      expect(
        stitches.where((s) => s.type != StitchType.stitch).length,
        1,
      );
      final drops = stitches.where((s) => s.type == StitchType.stitch).toList();
      // Smoothed square perimeter / 0.50 mm + underlay.
      expect(drops.length, greaterThan(140));
    });

    test('smooths sharp 90-degree bends and clamps miter swing without spikes',
        () {
      // Sharp hairpin L-bend: (0,0) -> (10,0) -> (10,10).
      const sharpBend = [Point2D(0, 0), Point2D(10, 0), Point2D(10, 10)];
      const width = 2.0;
      final stitches = generator.generateSatinAlongPath(
        sharpBend,
        widthMm: width,
        densityMm: 0.35,
        closed: false,
        centerWalkUnderlay: false,
      );

      final drops = stitches.where((s) => s.type == StitchType.stitch).toList();
      expect(drops.length, greaterThan(40));

      // No Satin stitch should shoot out past width/2 + small margin from the
      // bounding box of the path (no miter spike at the corner (10, 0)).
      for (final p in drops) {
        expect(p.x, lessThanOrEqualTo(10.0 + width * 0.5 + 0.05));
        expect(p.y, greaterThanOrEqualTo(-width * 0.5 - 0.05));
      }
    });
  });

  group('Per-Object Overrides & Hit Testing', () {
    test('Polygon2D.containsPoint handles outer, hole, and outside accurately',
        () {
      const donut = Polygon2D(
        outer: [
          Point2D(0, 0),
          Point2D(20, 0),
          Point2D(20, 20),
          Point2D(0, 20),
        ],
        holes: [
          [
            Point2D(6, 6),
            Point2D(6, 14),
            Point2D(14, 14),
            Point2D(14, 6),
          ],
        ],
      );

      expect(donut.containsPoint(3, 3), isTrue);
      expect(donut.containsPoint(10, 10), isFalse); // inside hole
      expect(donut.containsPoint(25, 10), isFalse); // outside
      expect(donut.distanceToEdge(10, 0.5), closeTo(0.5, 1e-6));
      expect(donut.distanceToEdge(6, 10), closeTo(0.0, 1e-6)); // on hole edge
    });

    test('per-object overrides affect only the targeted region without mutating siblings',
        () {
      const regionA = StitchRegion(
        id: 'layer_0_obj_0',
        polygon: Polygon2D(
          outer: [
            Point2D(0, 0),
            Point2D(10, 0),
            Point2D(10, 10),
            Point2D(0, 10),
          ],
        ),
      );
      const regionB = StitchRegion(
        id: 'layer_0_obj_1',
        polygon: Polygon2D(
          outer: [
            Point2D(30, 0),
            Point2D(40, 0),
            Point2D(40, 10),
            Point2D(30, 10),
          ],
        ),
      );

      final red = BrotherPalette.byIndex(5).toThreadColor();
      final baseLayer = StitchObject(
        id: 'layer_0',
        name: 'Red',
        color: red,
        sourceColorArgb: red.argb,
        fillType: StitchFillType.tatamiFill,
        stitchAngleDeg: 0.0,
        densityMm: 0.50,
        stitchLengthMm: 3.0,
        polygons: [regionA.polygon, regionB.polygon],
        regions: const [regionA, regionB],
        stitches: const [],
      );

      // Override only regionA to Satin (width 2.4 mm).
      final overridden = baseLayer.withRegionOverride(
        'layer_0_obj_0',
        const StitchRegionOverride(
          fillType: StitchFillType.satin,
          satinWidthMm: 2.4,
          satinDensityMm: 0.40,
        ),
      );

      // Original layer is immutable; sibling regionB has zero overrides.
      expect(baseLayer.regions[0].override.hasAnyOverride, isFalse);
      expect(overridden.regions[0].override.hasAnyOverride, isTrue);
      expect(overridden.regions[1].override.hasAnyOverride, isFalse);

      final stitchesMixed = generator.generateForRegions(
        regions: overridden.regions,
        defaultFillType: StitchFillType.tatamiFill,
        defaultAngleDeg: 0.0,
        defaultDensityMm: 0.50,
      );
      final dropsMixed =
          stitchesMixed.where((s) => s.type == StitchType.stitch).toList();

      // Region A (Satin, width 2.4 mm) extends past x = 0 outward to x ~ -1.2 mm.
      expect(dropsMixed.any((p) => p.x < -0.5), isTrue);
      // Region B (default Tatami) stays strictly inside x in [30, 40].
      final dropsB =
          dropsMixed.where((p) => p.x >= 25.0).toList();
      expect(dropsB, isNotEmpty);
      expect(dropsB.every((p) => p.x >= 29.9 && p.x <= 40.1), isTrue);

      // Hiding regionA omits A's stitches while keeping regionB intact.
      final hiddenA = baseLayer.withRegionOverride(
        'layer_0_obj_0',
        const StitchRegionOverride(visible: false),
      );
      final stitchesHidden = generator.generateForRegions(
        regions: hiddenA.regions,
        defaultFillType: StitchFillType.tatamiFill,
        defaultAngleDeg: 0.0,
        defaultDensityMm: 0.50,
      );
      final dropsHidden =
          stitchesHidden.where((s) => s.type == StitchType.stitch).toList();
      expect(dropsHidden.any((p) => p.x < 15.0), isFalse);
      expect(dropsHidden.every((p) => p.x >= 29.9 && p.x <= 40.1), isTrue);

      // Resetting regionA restores exact default layer output.
      final resetA = overridden.withRegionOverride(
        'layer_0_obj_0',
        const StitchRegionOverride(),
      );
      final defaultStitches = generator.generateForRegions(
        regions: baseLayer.regions,
        defaultFillType: StitchFillType.tatamiFill,
        defaultAngleDeg: 0.0,
        defaultDensityMm: 0.50,
      );
      final resetStitches = generator.generateForRegions(
        regions: resetA.regions,
        defaultFillType: StitchFillType.tatamiFill,
        defaultAngleDeg: 0.0,
        defaultDensityMm: 0.50,
      );
      expect(resetStitches, defaultStitches);
    });

    test('corner-preserving Chaikin keeps sharp tips pointy while smoothing gentle arcs',
        () {
      // Sharp 90-degree square: all corners have dot = 0 <= 0.5 and must stay exact.
      const sharpSquare = [
        Point2D(0, 0),
        Point2D(20, 0),
        Point2D(20, 20),
        Point2D(0, 20),
      ];
      final smoothedSquare = Vectorizer.smoothClosedRingPreservingCorners(
        sharpSquare,
        passes: 2,
      );
      expect(smoothedSquare, sharpSquare);

      // Gentle 8-sided octagon (45-degree turns, dot ~ 0.707 > 0.5): gets smoothed.
      const octagon = [
        Point2D(4, 0),
        Point2D(10, 0),
        Point2D(14, 4),
        Point2D(14, 10),
        Point2D(10, 14),
        Point2D(4, 14),
        Point2D(0, 10),
        Point2D(0, 4),
      ];
      final smoothedOctagon = Vectorizer.smoothClosedRingPreservingCorners(
        octagon,
        passes: 2,
      );
      expect(smoothedOctagon.length, greaterThan(octagon.length));
    });
  });

  group('End-to-end pure-Dart pipeline', () {
    test('quantize -> vectorize -> generate -> export produces valid #PES0001', () {
      // Build a clean 3-color synthetic PNG in memory.
      final image = img.Image(width: 60, height: 60, numChannels: 4);
      for (var y = 0; y < 60; y++) {
        for (var x = 0; x < 60; x++) {
          if (x >= 5 && x < 55 && y >= 5 && y < 55) {
            if (x >= 20 && x < 40 && y >= 20 && y < 40) {
              image.setPixelRgba(x, y, 255, 217, 17, 255); // Gold inner
            } else if (x < 30) {
              image.setPixelRgba(x, y, 14, 31, 124, 255); // Navy left
            } else {
              image.setPixelRgba(x, y, 237, 23, 31, 255); // Red right
            }
          } else {
            image.setPixelRgba(x, y, 0, 0, 0, 0);
          }
        }
      }
      final pngBytes = Uint8List.fromList(img.encodePng(image));

      final quantized = const ColorQuantizer().quantizeBytes(
        pngBytes,
        colorCount: 3,
      );
      expect(quantized.paletteArgb.length, 3);

      final layers = const Vectorizer().vectorize(
        quantized,
        targetWidthMm: 60.0,
      );
      expect(layers.length, 3);

      final objects = <StitchObject>[];
      for (var i = 0; i < layers.length; i++) {
        final layer = layers[i];
        final brother = BrotherPalette.findNearestArgb(layer.colorArgb);
        final stitches = generator.generate(
          polygons: layer.polygons,
          fillType: StitchFillType.tatamiFill,
          stitchAngleDeg: 45.0,
          densityMm: 1.0,
          stitchLengthMm: 3.5,
        );
        objects.add(
          StitchObject(
            id: 'obj_$i',
            name: brother.name,
            color: brother.toThreadColor(),
            sourceColorArgb: layer.colorArgb,
            fillType: StitchFillType.tatamiFill,
            stitchAngleDeg: 45.0,
            densityMm: 1.0,
            stitchLengthMm: 3.5,
            polygons: layer.polygons,
            stitches: stitches,
          ),
        );
      }

      final design = EmbroideryDesign(
        name: 'PIPELINE_TEST',
        targetWidthMm: 60.0,
        targetHeightMm: 60.0,
        objects: objects,
      );
      expect(design.totalStitchCount, greaterThan(500));

      final pesBytes = const PesExporter().export(design);
      expect(ascii.decode(pesBytes.sublist(0, 8)), '#PES0001');
      final pecOffset =
          ByteData.sublistView(pesBytes).getUint32(8, Endian.little);
      expect(ascii.decode(pesBytes.sublist(pecOffset, pecOffset + 3)), 'LA:');
      expect(pesBytes[pecOffset + 48], 2); // 3 colors - 1
    });
  });
}
