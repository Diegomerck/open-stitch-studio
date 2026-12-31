import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/brother_palette.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/models/machine_preset.dart';
import 'package:open_stitch_studio/src/rust/model/element.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Appearance persistence & Undo/Redo', () {
    test('round-trips fill-only, stroke-only, and fill+stroke in .ostitch JSON', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);
      await ctrl.loadBuiltInSample();

      final items = ctrl.activeItems;
      expect(items.length, 2);

      // Item 0: stroke-only (Black #20, 1.2 mm)
      ctrl.updateObjectFillEnabled(items[0].id, false);
      ctrl.updateObjectStroke(
        items[0].id,
        strokeColorIndex: 20,
        strokeWidthMm: 1.2,
      );

      // Item 1: fill + stroke (Red #5, 0.8 mm)
      ctrl.updateObjectStroke(
        items[1].id,
        strokeColorIndex: 5,
        strokeWidthMm: 0.8,
      );

      final svg = await ctrl.exportSvgText();
      expect(svg, contains('fill="none" stroke="#000000" stroke-width="1.20"'));
      expect(svg, contains('stroke="#ED171F" stroke-width="0.80"'));

      final jsonText = ctrl.serializeProjectJson();
      final ctrl2 = StudioController(engine: engine);
      addTearDown(ctrl2.dispose);
      await ctrl2.loadProjectJson(jsonText, fileName: 'appearance.ostitch');

      final loaded = ctrl2.activeItems;
      expect(loaded[0].hasFill, isFalse);
      expect(loaded[0].strokeColorIndex, 20);
      expect(loaded[0].strokeWidthMm, closeTo(1.2, 1e-6));

      expect(loaded[1].hasFill, isTrue);
      expect(loaded[1].strokeColorIndex, 5);
      expect(loaded[1].strokeWidthMm, closeTo(0.8, 1e-6));
    });

    test('v1 .ostitch without appearance fields defaults to fill-only', () async {
      final v1Json = jsonEncode({
        'format': ostitchFormatId,
        'version': 1,
        'designLabel': 'V1_APP',
        'machinePresetId': MachinePresets.brotherSe600Id,
        'baseWidthMm': 20,
        'baseHeightMm': 20,
        'baseCenterX': 10,
        'baseCenterY': 10,
        'targetWidthMm': 20,
        'targetHeightMm': 20,
        'designOffset': {'x': 0, 'y': 0},
        'designRotation': 0,
        'items': [
          {
            'id': 'v1_obj',
            'brotherIndex': 58,
            'brotherName': 'Harvest Gold',
            'colorR': 255,
            'colorG': 217,
            'colorB': 17,
            'visible': true,
            'excluded': false,
            'locked': false,
            'isDarkOutline': false,
            'stitchType': 'tatamiFill',
            'polygons': [
              {
                'outer': [
                  [0, 0],
                  [20, 0],
                  [20, 20],
                  [0, 20],
                ],
                'holes': [],
                'areaMm2': 400,
              }
            ],
            'satinRails': null,
          }
        ],
      });

      final ctrl = StudioController(engine: FakeStudioEngine());
      addTearDown(ctrl.dispose);
      await ctrl.loadProjectJson(v1Json, fileName: 'v1.ostitch');
      expect(ctrl.activeItems.first.hasFill, isTrue);
      expect(ctrl.activeItems.first.strokeColorIndex, isNull);
      expect(ctrl.activeItems.first.strokeWidthMm, 0.0);
    });

    test('Undo/Redo restores fill, stroke, and stroke width non-destructively', () async {
      final ctrl = StudioController(engine: FakeStudioEngine());
      addTearDown(ctrl.dispose);
      await ctrl.loadBuiltInSample();

      final initialStitches = ctrl.stitchPlan!.totalStitches;
      final id = ctrl.activeItems.first.id;
      final initialType = ctrl.activeItems.first.stitchType;

      ctrl.updateObjectFillEnabled(id, false);
      expect(ctrl.activeItems.first.hasFill, isFalse);

      ctrl.updateObjectStroke(id, strokeColorIndex: 5, strokeWidthMm: 1.5);
      expect(ctrl.activeItems.first.strokeColorIndex, 5);
      expect(ctrl.activeItems.first.strokeWidthMm, closeTo(1.5, 1e-6));

      ctrl.updateObjectColor(id, BrotherPalette.byIndex(28));
      expect(ctrl.activeItems.first.brotherIndex, 28);

      // Stitch mode remains completely non-destructive.
      ctrl.setWorkspaceMode(StudioWorkspaceMode.stitch);
      expect(ctrl.activeItems.first.stitchType, initialType);
      expect(ctrl.stitchPlan!.totalStitches, initialStitches);

      await ctrl.undo(); // color
      expect(ctrl.activeItems.first.brotherIndex, 58);
      await ctrl.undo(); // stroke
      expect(ctrl.activeItems.first.strokeColorIndex, isNull);
      expect(ctrl.activeItems.first.strokeWidthMm, 0.0);
      await ctrl.undo(); // fill
      expect(ctrl.activeItems.first.hasFill, isTrue);

      await ctrl.redo(); // fill false
      expect(ctrl.activeItems.first.hasFill, isFalse);
      await ctrl.redo(); // stroke red 1.5
      expect(ctrl.activeItems.first.strokeColorIndex, 5);
      expect(ctrl.activeItems.first.strokeWidthMm, closeTo(1.5, 1e-6));
    });
  });

  for (final lang in AppLanguage.values) {
    testWidgets(
      'Vector Inspector renders Appearance controls cleanly in ${lang.name.toUpperCase()}',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ctrl = StudioController(engine: FakeStudioEngine());
        final settings = AppSettingsController(initialLanguage: lang);
        addTearDown(ctrl.dispose);
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          AppSettingsScope(
            controller: settings,
            child: MaterialApp(
              theme: buildLightTheme(),
              darkTheme: buildDarkTheme(),
              home: StudioScreen(controller: ctrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final s = AppStrings.forLanguage(lang);
        await ctrl.loadBuiltInSample();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
        await tester.pumpAndSettle();
        ctrl.selectObject(ctrl.activeItems.first.id);
        await tester.pumpAndSettle();

        expect(find.text(s.appearanceHeader), findsOneWidget);
        expect(find.text(s.appearanceFillLabel), findsOneWidget);
        expect(find.text(s.appearanceStrokeLabel), findsOneWidget);
        expect(find.byKey(const ValueKey('appearance_fill_toggle')), findsOneWidget);
        expect(find.byKey(const ValueKey('appearance_stroke_toggle')), findsOneWidget);
        expect(find.byKey(const ValueKey('appearance_stroke_width_slider')), findsNothing);

        // Toggle Stroke ON -> defaults to #20 Black / 0.6 mm and reveals width slider.
        final strokeToggle = find.byKey(const ValueKey('appearance_stroke_toggle'));
        await tester.ensureVisible(strokeToggle);
        await tester.pumpAndSettle();
        await tester.tap(strokeToggle);
        await tester.pumpAndSettle();
        expect(ctrl.activeItems.first.strokeColorIndex, 20);
        expect(ctrl.activeItems.first.strokeWidthMm, closeTo(0.6, 1e-6));
        expect(find.byKey(const ValueKey('appearance_stroke_width_slider')), findsOneWidget);

        // Toggle Fill OFF -> fill-none, stroke-only!
        final fillToggle = find.byKey(const ValueKey('appearance_fill_toggle'));
        await tester.ensureVisible(fillToggle);
        await tester.pumpAndSettle();
        await tester.tap(fillToggle);
        await tester.pumpAndSettle();
        expect(ctrl.activeItems.first.hasFill, isFalse);
        expect(find.text(s.appearanceNoneLabel), findsOneWidget);

        // Switch to Stitch mode -> non-destructive!
        await tester.tap(find.byKey(const ValueKey('mode_toggle_stitch')));
        await tester.pumpAndSettle();
        expect(ctrl.activeItems.first.stitchType, StitchType.tatamiFill);
        expect(ctrl.stitchPlan!.totalStitches, greaterThan(0));
      },
    );
  }
}
