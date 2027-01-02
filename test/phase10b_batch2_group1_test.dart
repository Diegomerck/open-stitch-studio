import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/thread_charts.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/studio/swatch_library.dart';

import 'fake_studio_engine.dart';

void main() {
  group('Group 1 — Extended Thread Charts & CIELAB ΔE00', () {
    test('supports all 6 commercial brands with non-empty unique charts', () {
      expect(ThreadBrand.values.length, 6);
      for (final brand in ThreadBrand.values) {
        final list = ThreadCharts.swatchesFor(brand);
        expect(list.length, greaterThanOrEqualTo(40), reason: brand.name);
        expect(ThreadBrand.fromId(brand.id), brand);
        final first = list.first;
        expect(ThreadCharts.findByCode(brand, first.code), first);
      }
      expect(ThreadCharts.robisonAnton.isNotEmpty, isTrue);
      expect(ThreadCharts.sulkyRayon40.isNotEmpty, isTrue);
      expect(ThreadCharts.dmcEmbroidery.isNotEmpty, isTrue);
    });

    test('CIELAB ΔE00 is zero for identical colors and monotonic for separation', () {
      expect(ThreadCharts.deltaE(200, 40, 60, 200, 40, 60), closeTo(0.0, 1e-6));
      final near = ThreadCharts.deltaE(200, 40, 60, 205, 42, 62);
      final far = ThreadCharts.deltaE(200, 40, 60, 20, 220, 40);
      expect(near, greaterThan(0.0));
      expect(far, greaterThan(near * 5));

      final match = ThreadCharts.findNearest(ThreadBrand.dmcEmbroidery, 255, 255, 255);
      expect(match.code, 'B5200');
      final converted = ThreadCharts.convertBrand(match, ThreadBrand.robisonAnton);
      expect(converted.brand, ThreadBrand.robisonAnton);
      expect(converted.code, '2297');
    });
  });

  group('Group 1 — Stroke Cap/Join/Align/Dash, Opacity, Blend, Stack, Gradients', () {
    late StudioController ctrl;
    late FakeStudioEngine engine;

    setUp(() async {
      engine = FakeStudioEngine();
      ctrl = StudioController(engine: engine);
      await ctrl.importSvgText('<svg/>', fileName: 'test.svg');
      ctrl.selectObject(ctrl.activeItems.first.id);
    });

    tearDown(() => ctrl.dispose());

    test('stroke cap, join, align, and dash persist with Undo/Redo and SVG', () async {
      final id = ctrl.activeItems.first.id;
      ctrl.updateObjectStroke(id, strokeColorIndex: 20, strokeWidthMm: 1.5);
      ctrl.updateObjectStrokeStyle(
        id,
        strokeCap: VectorStrokeCap.butt,
        strokeJoin: VectorStrokeJoin.bevel,
        strokeAlign: VectorStrokeAlign.inside,
        strokeDashPattern: StrokeDashPreset.dashed.patternMm,
      );

      final item = ctrl.singleSelectedItem!;
      expect(item.strokeCap, VectorStrokeCap.butt);
      expect(item.strokeJoin, VectorStrokeJoin.bevel);
      expect(item.strokeAlign, VectorStrokeAlign.inside);
      expect(item.strokeDashPattern, [3.0, 2.0]);

      final svg = await ctrl.exportSvgText();
      expect(svg, contains('stroke-linecap="butt"'));
      expect(svg, contains('stroke-linejoin="bevel"'));
      expect(svg, contains('stroke-dasharray="3.00 2.00"'));

      // .ostitch v4 round-trip
      final json = ctrl.serializeProjectJson();
      final decoded = jsonDecode(json) as Map<String, dynamic>;
      expect(decoded['version'], ostitchSchemaVersion);
      final ctrl2 = StudioController(engine: engine);
      await ctrl2.loadProjectJson(json);
      final loaded = ctrl2.activeItems.first;
      expect(loaded.strokeCap, VectorStrokeCap.butt);
      expect(loaded.strokeJoin, VectorStrokeJoin.bevel);
      expect(loaded.strokeAlign, VectorStrokeAlign.inside);
      expect(loaded.strokeDashPattern, [3.0, 2.0]);
      ctrl2.dispose();

      // Undo reverts style change
      await ctrl.undo();
      expect(ctrl.activeItems.first.strokeCap, VectorStrokeCap.round);
    });

    test('multi-fill/stroke appearance stack add, toggle, reorder, remove & SVG', () async {
      final id = ctrl.activeItems.first.id;
      ctrl.addAppearanceEntry(id, AppearanceEntryKind.stroke, brotherIndex: 20, strokeWidthMm: 1.2);
      var stack = ctrl.singleSelectedItem!.appearanceStack;
      expect(stack.length, 2); // seeded fill + new stroke
      final secondId = stack.last.id;

      ctrl.reorderAppearanceEntry(id, 1, 0);
      expect(ctrl.singleSelectedItem!.appearanceStack.first.id, secondId);

      ctrl.toggleAppearanceEntryVisibility(id, secondId);
      expect(ctrl.singleSelectedItem!.appearanceStack.first.visible, isFalse);

      ctrl.toggleAppearanceEntryVisibility(id, secondId);
      final svg = await ctrl.exportSvgText();
      expect(svg, contains('data-appearance-id="$secondId"'));

      ctrl.removeAppearanceEntry(id, secondId);
      expect(ctrl.singleSelectedItem!.appearanceStack.length, 1);

      await ctrl.undo();
      expect(ctrl.singleSelectedItem!.appearanceStack.length, 2);
    });

    test('linear and radial gradients, stop editor, quantization & SVG <defs>', () async {
      final id = ctrl.activeItems.first.id;
      ctrl.setObjectGradient(
        id,
        const VectorGradient(
          type: VectorGradientType.linear,
          angleDeg: 45,
          stops: [
            GradientStop(offset: 0.0, argb: 0xFFFF0000, brotherIndex: 5),
            GradientStop(offset: 1.0, argb: 0xFF0000FF, brotherIndex: 18),
          ],
        ),
      );
      ctrl.addGradientStop(id, offset: 0.5);
      expect(ctrl.singleSelectedItem!.fillGradient!.stops.length, 3);

      final svgLin = await ctrl.exportSvgText();
      expect(svgLin, contains('<linearGradient'));
      expect(svgLin, contains('url(#grad_1)'));

      ctrl.setObjectGradient(
        id,
        ctrl.singleSelectedItem!.fillGradient!.copyWith(
          type: VectorGradientType.radial,
          radius: 0.75,
        ),
      );
      final svgRad = await ctrl.exportSvgText();
      expect(svgRad, contains('<radialGradient'));

      ctrl.quantizeGradientToStitchBands(id, bands: 4);
      expect(ctrl.singleSelectedItem!.fillGradient!.stops.length, 4);

      ctrl.removeGradientStop(id, 1);
      expect(ctrl.singleSelectedItem!.fillGradient!.stops.length, 3);
    });

    test('opacity and blend modes persist in SVG and .ostitch v4', () async {
      final id = ctrl.activeItems.first.id;
      ctrl.updateObjectOpacity(id, 0.6);
      ctrl.updateObjectBlendMode(id, VectorBlendMode.multiply);

      final svg = await ctrl.exportSvgText();
      expect(svg, contains('opacity="0.600"'));
      expect(svg, contains('mix-blend-mode:multiply'));

      final json = ctrl.serializeProjectJson();
      final ctrl2 = StudioController(engine: engine);
      await ctrl2.loadProjectJson(json);
      expect(ctrl2.activeItems.first.opacity, closeTo(0.6, 1e-4));
      expect(ctrl2.activeItems.first.blendMode, VectorBlendMode.multiply);
      ctrl2.dispose();
    });
  });

  group('Group 1 — Global Linked Swatches & .GPL / .ASE Round-Trip', () {
    test('editing a global swatch updates linked objects and round-trips .GPL/.ASE', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      await ctrl.importSvgText('<svg/>', fileName: 'sw.svg');
      final id = ctrl.activeItems.first.id;
      ctrl.selectObject(id);

      final sw = ctrl.addDocumentSwatch(
        name: 'Brand Red',
        r: 220,
        g: 20,
        b: 40,
        isGlobal: true,
      );
      await ctrl.applyDocumentSwatchToSelection(sw.id);
      expect(ctrl.activeItems.first.linkedSwatchId, sw.id);
      expect(ctrl.activeItems.first.colorR, 220);

      // Update global swatch -> object updates live
      await ctrl.updateDocumentSwatch(sw.id, r: 20, g: 120, b: 220);
      expect(ctrl.activeItems.first.colorR, 20);
      expect(ctrl.activeItems.first.colorG, 120);
      expect(ctrl.activeItems.first.colorB, 220);

      // .GPL export & import
      final gplText = ctrl.exportPaletteGpl();
      expect(gplText, contains('GIMP Palette'));
      expect(gplText, contains('Brand Red'));
      final parsedGpl = parseGplPalette(gplText);
      expect(parsedGpl.length, 1);
      expect(parsedGpl.first.r, 20);
      expect(parsedGpl.first.g, 120);
      expect(parsedGpl.first.b, 220);

      // .ASE export & import
      final aseBytes = ctrl.exportPaletteAse();
      expect(ascii.decode(aseBytes.sublist(0, 4)), 'ASEF');
      final parsedAse = parseAsePalette(aseBytes);
      expect(parsedAse.length, 1);
      expect(parsedAse.first.name, 'Brand Red');
      expect(parsedAse.first.isGlobal, isTrue);
      expect(parsedAse.first.r, 20);
      expect(parsedAse.first.g, 120);
      expect(parsedAse.first.b, 220);

      // Import via controller
      final importedCount = ctrl.importPaletteBytes(
        Uint8List.fromList(utf8.encode(gplText)),
        fileName: 'brand.gpl',
      );
      expect(importedCount, 1);
      expect(ctrl.documentSwatches.length, 2);

      // .ostitch v4 persistence
      final json = ctrl.serializeProjectJson();
      final ctrl2 = StudioController(engine: engine);
      await ctrl2.loadProjectJson(json);
      expect(ctrl2.documentSwatches.length, 2);
      expect(ctrl2.activeItems.first.linkedSwatchId, sw.id);
      ctrl2.dispose();
      ctrl.dispose();
    });
  });
}
