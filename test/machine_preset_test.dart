// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/models/design.dart';
import 'package:open_stitch_studio/models/machine_preset.dart';
import 'package:open_stitch_studio/models/stitch_object.dart';
import 'package:open_stitch_studio/models/stitch_point.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

EmbroideryDesign _rectDesign(double widthMm, double heightMm) {
  return EmbroideryDesign(
    name: 'TEST',
    targetWidthMm: widthMm,
    targetHeightMm: heightMm,
    objects: [
      StitchObject(
        id: 'layer_0',
        name: 'Black',
        color: const ThreadColor(
          r: 0,
          g: 0,
          b: 0,
          name: 'Black',
          brotherIndex: 20,
        ),
        sourceColorArgb: 0xFF000000,
        fillType: StitchFillType.runningStitch,
        stitchAngleDeg: 0,
        densityMm: 0.4,
        stitchLengthMm: 3.0,
        polygons: const [],
        stitches: [
          const StitchPoint(0, 0, type: StitchType.jump),
          StitchPoint(widthMm, 0, type: StitchType.stitch),
          StitchPoint(widthMm, heightMm, type: StitchType.stitch),
          StitchPoint(0, heightMm, type: StitchType.stitch),
          const StitchPoint(0, 0, type: StitchType.stitch),
        ],
      ),
    ],
  );
}

void main() {
  group('MachinePreset model & defaults', () {
    test('default preset is Brother SE600 with 100 x 100 mm bounds', () {
      const preset = MachinePresets.defaultPreset;
      expect(preset.id, MachinePresets.brotherSe600Id);
      expect(preset.name, 'Brother SE600');
      expect(preset.brand, 'Brother');
      expect(preset.hoopWidthMm, 100.0);
      expect(preset.hoopHeightMm, 100.0);
      expect(preset.exportFormat, '.pes');
      expect(preset.exportFormatVersion, '#PES0001');
      expect(preset.paletteName, 'Brother 64');
      expect(preset.maxStitchLengthMm, 12.0);
      expect(preset.maxColors, 64);
      expect(preset.safeDefaultTargetWidthMm, 90.0);
    });

    test('PE800 and SE1900 presets expose 130 x 180 mm bounds', () {
      expect(MachinePresets.brotherPe800.hoopWidthMm, 130.0);
      expect(MachinePresets.brotherPe800.hoopHeightMm, 180.0);
      expect(MachinePresets.brotherSe1900.hoopWidthMm, 130.0);
      expect(MachinePresets.brotherSe1900.hoopHeightMm, 180.0);
    });

    test('resolve returns custom preset with clamped hoop dimensions', () {
      final resolved = MachinePresets.resolve(
        MachinePresets.customId,
        customWidthMm: 500.0,
        customHeightMm: 10.0,
      );
      expect(resolved.isCustom, isTrue);
      expect(resolved.hoopWidthMm, 360.0);
      expect(resolved.hoopHeightMm, 40.0);

      final fallback = MachinePresets.resolve('unknown_machine');
      expect(fallback, MachinePresets.brotherSe600);
    });

    test('safeTargetWidthForAspect respects both hoop width and height', () {
      const se600 = MachinePresets.brotherSe600;
      expect(se600.safeTargetWidthForAspect(1.0), 90.0);
      expect(se600.safeTargetWidthForAspect(2.0), 45.0);

      const pe800 = MachinePresets.brotherPe800;
      expect(pe800.safeTargetWidthForAspect(1.0), 115.0);
      expect(pe800.safeTargetWidthForAspect(2.0), 85.0);
    });

    test('overflow detection triggers when design exceeds hoop bounds', () {
      const se600 = MachinePresets.brotherSe600;
      const pe800 = MachinePresets.brotherPe800;

      final fitsBoth = _rectDesign(90, 90);
      expect(se600.exceedsHoop(fitsBoth), isFalse);
      expect(pe800.exceedsHoop(fitsBoth), isFalse);

      final tooWide = _rectDesign(105, 80);
      expect(se600.exceedsHoop(tooWide), isTrue);
      expect(pe800.exceedsHoop(tooWide), isFalse);

      final tooTall = _rectDesign(80, 110);
      expect(se600.exceedsHoop(tooTall), isTrue);
      expect(pe800.exceedsHoop(tooTall), isFalse);

      // Small 60x60 design fits centered, but overflows when dragged 25 mm off-center.
      final small = _rectDesign(60, 60);
      expect(se600.exceedsHoop(small), isFalse);
      final draggedOut = small.withTransform(offsetXMm: 25.0);
      expect(se600.exceedsHoop(draggedOut), isTrue);
      final recentered = draggedOut.withTransform(offsetXMm: 0.0, offsetYMm: 0.0);
      expect(se600.exceedsHoop(recentered), isFalse);
    });

    test('EmbroideryDesign.withTransform rotates stitch points around center',
        () {
      final base = _rectDesign(40, 20);
      final rotated = base.withTransform(rotationDeg: 90.0);
      expect(rotated.rotationDeg, 90.0);
      expect(rotated.bounds.width, closeTo(20.0, 0.05));
      expect(rotated.bounds.height, closeTo(40.0, 0.05));
    });
  });

  group('AppSettingsController machine preset persistence', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('defaults to Brother SE600 and persists preset and custom hoop',
        () async {
      final first = AppSettingsController();
      await first.load();
      expect(first.machinePreset, MachinePresets.brotherSe600);

      await first.setMachinePresetId(MachinePresets.brotherPe800Id);
      final second = AppSettingsController();
      await second.load();
      expect(second.machinePreset, MachinePresets.brotherPe800);

      await second.setCustomHoopSize(widthMm: 150.0, heightMm: 210.0);
      final third = AppSettingsController();
      await third.load();
      expect(third.machinePreset.isCustom, isTrue);
      expect(third.machinePreset.hoopWidthMm, 150.0);
      expect(third.machinePreset.hoopHeightMm, 210.0);

      first.dispose();
      second.dispose();
      third.dispose();
    });
  });

  group('Machine preset UI integration', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets('shows Brother SE600 in Studio and updates via Settings',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = AppSettingsController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(OpenStitchStudioApp(controller: controller));
      await tester.pumpAndSettle();

      // Default preset shown in docked Studio top bar & status bar.
      expect(find.textContaining('Brother SE600'), findsWidgets);
      expect(find.textContaining('100×100 mm'), findsWidgets);

      // Open Settings modal and switch to Brother PE800 / PE900.
      await tester.tap(find.byTooltip('Configuración'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Brother PE800 / PE900').last);
      await tester.pumpAndSettle();

      expect(controller.machinePreset, MachinePresets.brotherPe800);
      expect(find.text('130 × 180 mm'), findsWidgets);
    });

    testWidgets('displays overflow warning badge in Studio for oversized design',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final settings = AppSettingsController();
      addTearDown(settings.dispose);
      final studioCtrl = StudioController(engine: FakeStudioEngine());
      addTearDown(studioCtrl.dispose);

      await tester.pumpWidget(
        AppSettingsScope(
          controller: settings,
          child: MaterialApp(
            theme: buildLightTheme(),
            darkTheme: buildDarkTheme(),
            home: StudioScreen(controller: studioCtrl),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await studioCtrl.loadBuiltInSample();
      studioCtrl.setPhysicalSize(widthMm: 120.0);
      await tester.pumpAndSettle();

      expect(find.text('Excede el bastidor'), findsOneWidget);
      expect(find.textContaining('Brother SE600'), findsWidgets);
    });

    testWidgets('top-bar theme button toggles Light/Dark mode and syncs settings',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = AppSettingsController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(OpenStitchStudioApp(controller: controller));
      await tester.pumpAndSettle();

      expect(controller.themeMode, ThemeMode.dark);
      await tester.tap(find.byTooltip('Cambiar a modo claro'));
      await tester.pumpAndSettle();
      expect(controller.themeMode, ThemeMode.light);

      // Verify Settings modal reflects the synced Light Mode selection.
      await tester.tap(find.byTooltip('Configuración'));
      await tester.pumpAndSettle();
      final themeSegmented =
          tester.widget<SegmentedButton<ThemeMode>>(
        find.byType(SegmentedButton<ThemeMode>),
      );
      expect(themeSegmented.selected, {ThemeMode.light});

      // Close modal and toggle back to Dark Mode via top bar.
      await tester.tap(find.text('Volver al editor'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cambiar a modo oscuro'));
      await tester.pumpAndSettle();
      expect(controller.themeMode, ThemeMode.dark);
    });
  });
}
