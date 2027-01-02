import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/thread_charts.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/src/rust/geom/lettering.dart';
import 'package:open_stitch_studio/src/rust/model/element.dart';
import 'package:open_stitch_studio/studio/fabric_presets.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/studio/text_lettering.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/sequence_panel.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

Future<AppSettingsController> _initSettings({
  AppLanguage lang = AppLanguage.es,
}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = AppSettingsController();
  await settings.load();
  await settings.setLanguage(lang);
  return settings;
}

Widget _wrapApp({
  required AppSettingsController settings,
  required Widget child,
}) {
  return AppSettingsScope(
    controller: settings,
    child: MaterialApp(home: child),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 9 — Milestone B: Text / Lettering & .ostitch v3', () {
    test('creates straight & curved text, edits, converts to paths, undo/redo, persists v3', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);

      final created = await ctrl.createTextObject(
        const StudioTextMeta(
          text: 'HOLA O',
          fontStyle: TextFontStyle.blockBold,
          fontSizeMm: 14.0,
          letterSpacingMm: 1.0,
          alignment: TextAlignment.center,
          arcAngleDeg: 0.0,
          arcRadiusMm: 40.0,
          originX: 0.0,
          originY: 0.0,
        ),
      );
      expect(created, isTrue);
      expect(engine.generateTextCalls, 1);
      expect(ctrl.activeItems.length, 1);
      final id = ctrl.activeItems.first.id;
      expect(ctrl.activeItems.first.textMeta?.text, 'HOLA O');
      expect(ctrl.activeItems.first.baseObject.polygons.any((p) => p.holes.isNotEmpty), isTrue);

      // Update to curved arc + right alignment
      final updated = await ctrl.updateObjectTextMeta(
        id,
        ctrl.activeItems.first.textMeta!.copyWith(
          text: 'SOL',
          arcAngleDeg: 90.0,
          arcRadiusMm: 32.0,
          alignment: TextAlignment.right,
        ),
      );
      expect(updated, isTrue);
      expect(ctrl.activeItems.first.textMeta?.text, 'SOL');
      expect(ctrl.activeItems.first.textMeta?.arcAngleDeg, 90.0);

      // Round-trip through .ostitch v3 JSON
      final jsonStr = ctrl.serializeProjectJson();
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      expect(decoded['version'], ostitchSchemaVersion);
      expect(decoded['version'], 4);

      final reloaded = StudioController(engine: engine);
      await reloaded.loadProjectJson(jsonStr, fileName: 'text_v3.ostitch');
      expect(reloaded.activeItems.first.textMeta?.text, 'SOL');
      expect(reloaded.activeItems.first.textMeta?.arcAngleDeg, 90.0);
      expect(reloaded.activeItems.first.textMeta?.alignment, TextAlignment.right);

      // Convert to editable paths (clears textMeta, keeps polygons)
      final polyCountBefore = ctrl.activeItems.first.baseObject.polygons.length;
      ctrl.convertTextToPaths(id);
      expect(ctrl.activeItems.first.textMeta, isNull);
      expect(ctrl.activeItems.first.baseObject.polygons.length, polyCountBefore);

      // Undo restores textMeta, Redo detaches again
      await ctrl.undo();
      expect(ctrl.activeItems.first.textMeta?.text, 'SOL');
      await ctrl.redo();
      expect(ctrl.activeItems.first.textMeta, isNull);
    });

    test('loads legacy v1 and v2 .ostitch JSON backwards-compatibly', () {
      for (final version in [1, 2]) {
        final legacyJson = jsonEncode({
          'format': ostitchFormatId,
          'version': version,
          'designLabel': 'LEGACY_$version',
          'machinePresetId': 'brother_se600',
          'baseWidthMm': 20.0,
          'baseHeightMm': 20.0,
          'baseCenterX': 10.0,
          'baseCenterY': 10.0,
          'targetWidthMm': 20.0,
          'targetHeightMm': 20.0,
          'designOffset': {'x': 0.0, 'y': 0.0},
          'designRotation': 0.0,
          'items': [
            {
              'id': 'legacy_1',
              'brotherIndex': 20,
              'brotherName': 'Black',
              'colorR': 0,
              'colorG': 0,
              'colorB': 0,
              'visible': true,
              'isDarkOutline': false,
              'stitchType': 'tatamiFill',
              'polygons': [
                {
                  'outer': [
                    [0.0, 0.0],
                    [20.0, 0.0],
                    [20.0, 20.0],
                    [0.0, 20.0],
                  ],
                  'holes': [],
                  'areaMm2': 400.0,
                }
              ],
            }
          ],
        });
        final doc = StudioProjectDocument.fromJsonString(legacyJson);
        expect(doc.version, version);
        expect(doc.activeThreadBrand, ThreadBrand.brother);
        expect(doc.activeFabricPresetId, isNull);
        expect(doc.colorways, isEmpty);
        expect(doc.items.first.textMeta, isNull);
        expect(doc.items.first.threadBrand, ThreadBrand.brother);
      }
    });
  });

  group('Phase 9 — Milestone C: Auto-Satin & Variable Stitch Angles', () {
    test('auto-converts selected object to Satin Column with rails & rungs and supports Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      await ctrl.loadBuiltInSample();
      final id = ctrl.activeItems.first.id;
      ctrl.selectObject(id);

      final ok = await ctrl.convertSelectedToSatinColumn();
      expect(ok, isTrue);
      expect(engine.autoSatinCalls, 1);
      final converted = ctrl.activeItems.first;
      expect(converted.stitchType, StitchType.satinColumn);
      expect(converted.baseObject.satinRails, isNotNull);
      expect(converted.baseObject.satinRails!.rungs, isNotEmpty);

      // Add an extra angle rung
      final rungsBefore = converted.baseObject.satinRails!.rungs.length;
      expect(ctrl.addSatinAngleRung(id), isTrue);
      expect(
        ctrl.activeItems.first.baseObject.satinRails!.rungs.length,
        rungsBefore + 1,
      );

      // Undo removes added rung, second Undo reverts to TatamiFill
      await ctrl.undo();
      expect(
        ctrl.activeItems.first.baseObject.satinRails!.rungs.length,
        rungsBefore,
      );
      await ctrl.undo();
      expect(ctrl.activeItems.first.stitchType, StitchType.tatamiFill);
      expect(ctrl.activeItems.first.baseObject.satinRails, isNull);
    });

    test('smooth 1-degree angle updates and multi-object spread angles', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      await ctrl.loadBuiltInSample();
      final firstId = ctrl.activeItems[0].id;
      final secondId = ctrl.activeItems[1].id;

      ctrl.updateObjectAngle(firstId, 73.0, immediate: true);
      expect(ctrl.activeItems[0].baseObject.params.angleDeg, 73.0);

      ctrl.selectObjects({firstId, secondId});
      ctrl.spreadSelectedAngles();
      expect(ctrl.activeItems[0].baseObject.params.angleDeg, 45.0);
      expect(ctrl.activeItems[1].baseObject.params.angleDeg, 135.0);

      await ctrl.undo();
      expect(ctrl.activeItems[0].baseObject.params.angleDeg, 73.0);
    });
  });

  group('Phase 9 — Milestone D: Fabric Auto-Underlay Presets', () {
    test('all 5 fabric presets apply underlay, pull comp & density while allowing manual override', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      await ctrl.loadBuiltInSample();

      for (final preset in FabricPresets.all) {
        ctrl.applyFabricPreset(preset.id);
        expect(ctrl.activeFabricPresetId, preset.id);
        final p = ctrl.activeItems.first.baseObject.params;
        expect(p.edgeRunUnderlay, preset.tatamiEdgeRunUnderlay);
        expect(p.tatamiUnderlay, preset.tatamiUnderlay);
        expect(p.pullCompMm, closeTo(preset.tatamiPullCompMm, 1e-4));
        expect(p.rowSpacingMm, closeTo(preset.tatamiRowSpacingMm, 1e-4));
        expect(p.satinZigzagUnderlay, preset.satinZigzagUnderlay);
        expect(p.satinContourUnderlay, preset.satinContourUnderlay);
        expect(p.satinPullCompMm, closeTo(preset.satinPullCompMm, 1e-4));
      }

      // Manual override on Fleece
      final firstId = ctrl.activeItems.first.id;
      ctrl.applyFabricPreset(FabricPresetId.fleece);
      final cur = ctrl.activeItems.first.baseObject.params;
      ctrl.updateObjectParams(
        firstId,
        copyStitchParams(cur, rowSpacingMm: 0.55, pullCompMm: 0.25),
        immediate: true,
      );
      expect(ctrl.activeItems.first.baseObject.params.rowSpacingMm, closeTo(0.55, 1e-4));
      expect(ctrl.activeItems.first.baseObject.params.pullCompMm, closeTo(0.25, 1e-4));

      await ctrl.undo();
      expect(ctrl.activeItems.first.baseObject.params.rowSpacingMm, closeTo(0.36, 1e-4));
    });
  });

  group('Phase 9 — Milestone E: Multi-Brand Thread Charts & Colorways', () {
    test('Brother, Madeira Polyneon, and Isacord 40 charts support lookup & nearest match', () {
      expect(ThreadCharts.brother.length, 64);
      expect(ThreadCharts.madeiraPolyneon.length, greaterThanOrEqualTo(40));
      expect(ThreadCharts.isacord40.length, greaterThanOrEqualTo(40));

      final madeiraRed = ThreadCharts.findByCode(ThreadBrand.madeiraPolyneon, '1839');
      expect(madeiraRed, isNotNull);
      expect(madeiraRed!.name, 'Christmas Red');
      expect(madeiraRed.brotherFallbackIndex, inInclusiveRange(1, 64));

      final isacordRoyal = ThreadCharts.findByCode(ThreadBrand.isacord40, '3622');
      expect(isacordRoyal, isNotNull);
      expect(isacordRoyal!.name, 'Royal');
      expect(isacordRoyal.brotherFallbackIndex, inInclusiveRange(1, 64));

      final converted = ThreadCharts.convertBrand(madeiraRed, ThreadBrand.isacord40);
      expect(converted.brand, ThreadBrand.isacord40);
      expect(converted.hex, startsWith('#'));
    });

    test('switches brand, saves & applies named Colorways, persists in .ostitch v3, supports Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      await ctrl.loadBuiltInSample();

      final madeiraRed = ThreadCharts.findByCode(ThreadBrand.madeiraPolyneon, '1839')!;
      ctrl.updateObjectThreadSwatch(ctrl.activeItems.first.id, madeiraRed);
      expect(ctrl.activeItems.first.threadBrand, ThreadBrand.madeiraPolyneon);
      expect(ctrl.activeItems.first.threadCode, '1839');

      // Create Dark Garment colorway (captures Original automatically)
      ctrl.createGarmentColorway(darkGarment: true, name: 'Prenda oscura');
      expect(ctrl.colorways.length, 2);
      expect(ctrl.lightFabric, isFalse);
      final originalId = ctrl.colorways.first.id;
      final darkId = ctrl.colorways.last.id;

      // Dark outline (#20 Black) should lighten on dark garment
      final blackItem = ctrl.activeItems.firstWhere((i) => i.id == 'shape_black');
      final darkLum = 0.2126 * blackItem.colorR + 0.7152 * blackItem.colorG + 0.0722 * blackItem.colorB;
      expect(darkLum, greaterThan(180));

      // Switch back to Original restores dark color
      ctrl.applyColorway(originalId);
      expect(ctrl.lightFabric, isTrue);
      final restoredBlack = ctrl.activeItems.firstWhere((i) => i.id == 'shape_black');
      expect(restoredBlack.colorR, 0);

      // Persist & reload v3 project
      final jsonStr = ctrl.serializeProjectJson();
      final reloaded = StudioController(engine: engine);
      await reloaded.loadProjectJson(jsonStr, fileName: 'colorways.ostitch');
      expect(reloaded.colorways.length, 2);
      expect(reloaded.activeColorwayId, originalId);

      // Convert entire palette to Isacord 40
      ctrl.setActiveThreadBrand(ThreadBrand.isacord40, convertExisting: true);
      expect(ctrl.activeThreadBrand, ThreadBrand.isacord40);
      expect(ctrl.activeItems.every((i) => i.threadBrand == ThreadBrand.isacord40), isTrue);

      // Undo reverts palette conversion
      await ctrl.undo();
      expect(ctrl.activeThreadBrand, ThreadBrand.brother);

      // Delete Dark colorway & Undo
      ctrl.deleteColorway(darkId);
      expect(ctrl.colorways.length, 1);
      await ctrl.undo();
      expect(ctrl.colorways.length, 2);
    });
  });

  group('Phase 9 — Widget & Localization Smoke Tests', () {
    testWidgets('T shortcut activates Text tool, HUD opens composer, and creates text', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settings = await _initSettings(lang: AppLanguage.es);
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);

      await tester.pumpWidget(
        _wrapApp(
          settings: settings,
          child: StudioScreen(engine: engine, controller: ctrl),
        ),
      );
      await tester.pumpAndSettle();

      // Press T shortcut -> activates Text tool
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.pumpAndSettle();
      expect(ctrl.activeTool, StudioTool.drawText);

      // Tap Insert Text button on HUD -> opens composer dialog
      await tester.tap(find.byKey(const ValueKey('canvas_insert_text_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('text_composer_dialog')), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('text_composer_input')), 'ARTE');
      await tester.tap(find.byKey(const ValueKey('text_composer_submit')));
      await tester.pumpAndSettle();

      expect(ctrl.activeItems.length, 1);
      expect(ctrl.activeItems.first.textMeta?.text, 'ARTE');
      expect(find.byKey(const ValueKey('inspector_text_input')), findsOneWidget);
    });

    testWidgets('Thread picker switches to Madeira Polyneon and filters by code', (tester) async {
      final settings = await _initSettings(lang: AppLanguage.en);
      ThreadSwatch? picked;

      await tester.pumpWidget(
        _wrapApp(
          settings: settings,
          child: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  picked = await showThreadColorPickerDialog(
                    context,
                    initialBrand: ThreadBrand.brother,
                    currentBrotherIndex: 20,
                  );
                },
                child: const Text('Open Picker'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Picker'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('thread_brand_madeiraPolyneon')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('thread_picker_search')), '1839');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('thread_swatch_madeiraPolyneon_1839')));
      await tester.pumpAndSettle();

      expect(picked, isNotNull);
      expect(picked!.brand, ThreadBrand.madeiraPolyneon);
      expect(picked!.code, '1839');
      expect(picked!.name, 'Christmas Red');
    });

    test('ES and EN strings cover all Phase 9 labels without empty strings', () {
      for (final s in [AppStrings.es, AppStrings.en]) {
        expect(s.aboutVersionLabel, 'v0.9.0');
        expect(s.toolText, isNotEmpty);
        expect(s.convertToSatinButton, isNotEmpty);
        expect(s.spreadAnglesButton, isNotEmpty);
        expect(s.addSatinRungButton, isNotEmpty);
        expect(s.threadBrandMadeira, isNotEmpty);
        expect(s.threadBrandIsacord, isNotEmpty);
        expect(s.saveColorwayButton, isNotEmpty);
        for (final preset in FabricPresets.all) {
          expect(s.fabricPresetLabel(preset.id.name), isNotEmpty);
          expect(s.fabricPresetTooltip(preset.id.name), isNotEmpty);
        }
      }
    });
  });
}
