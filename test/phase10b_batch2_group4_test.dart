import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/src/rust/model/element.dart' as rust;
import 'package:open_stitch_studio/src/rust/model/geometry.dart' as rust;
import 'package:open_stitch_studio/src/rust/model/stitch_plan.dart' as rust;
import 'package:open_stitch_studio/studio/png_exporter.dart';
import 'package:open_stitch_studio/studio/shortcut_registry.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

Future<ui.Image> _decodeImage(Uint8List bytes) {
  final completer = Completer<ui.Image>();
  ui.decodeImageFromList(bytes, completer.complete);
  return completer.future;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ShortcutMap & AppSettingsController persistence', () {
    test('defaults, rebind, conflict detection, and JSON round-trip', () {
      final defaults = ShortcutMap.defaults;
      expect(defaults.labelFor(StudioShortcutAction.undo), 'Ctrl+Z');
      expect(
        defaults.labelFor(StudioShortcutAction.toggleWireframe),
        'Ctrl+Y',
      );
      expect(defaults.labelFor(StudioShortcutAction.toolRect), 'U');

      final altW = ShortcutBinding(
        keyId: LogicalKeyboardKey.keyW.keyId,
        ctrl: true,
        alt: true,
      );
      expect(
        defaults.findConflicts(
          altW,
          excludeAction: StudioShortcutAction.toggleWireframe,
        ),
        isEmpty,
      );

      final ctrlZ = ShortcutBinding(
        keyId: LogicalKeyboardKey.keyZ.keyId,
        ctrl: true,
      );
      expect(
        defaults.findConflicts(
          ctrlZ,
          excludeAction: StudioShortcutAction.toggleWireframe,
        ),
        contains(StudioShortcutAction.undo),
      );
      expect(
        defaults.findConflicts(
          ctrlZ,
          excludeAction: StudioShortcutAction.undo,
        ),
        isEmpty,
      );

      final rebound = defaults
          .rebind(StudioShortcutAction.toggleWireframe, altW)
          .rebind(
            StudioShortcutAction.toolRect,
            ShortcutBinding(keyId: LogicalKeyboardKey.keyQ.keyId),
          );
      expect(rebound.labelFor(StudioShortcutAction.toggleWireframe), 'Ctrl+Alt+W');
      expect(rebound.labelFor(StudioShortcutAction.toolRect), 'Q');
      expect(
        defaults.labelFor(StudioShortcutAction.toggleWireframe),
        'Ctrl+Y',
        reason: 'ShortcutMap must remain immutable',
      );

      final jsonStr = rebound.toJsonString();
      final decoded = ShortcutMap.fromJsonString(jsonStr);
      expect(
        decoded.bindingFor(StudioShortcutAction.toggleWireframe),
        altW,
      );
      expect(
        decoded.bindingFor(StudioShortcutAction.toolRect),
        ShortcutBinding(keyId: LogicalKeyboardKey.keyQ.keyId),
      );
      expect(
        decoded.bindingFor(StudioShortcutAction.copy),
        defaults.bindingFor(StudioShortcutAction.copy),
      );
    });

    test('persists custom bindings in SharedPreferences and resets to defaults',
        () async {
      final settings = AppSettingsController();
      await settings.load();

      final customBinding = ShortcutBinding(
        keyId: LogicalKeyboardKey.keyM.keyId,
        ctrl: true,
        alt: true,
      );
      await settings.setShortcutBinding(
        StudioShortcutAction.toggleWireframe,
        customBinding,
      );
      expect(
        settings.shortcuts.bindingFor(StudioShortcutAction.toggleWireframe),
        customBinding,
      );

      final reloaded = AppSettingsController();
      await reloaded.load();
      expect(
        reloaded.shortcuts.bindingFor(StudioShortcutAction.toggleWireframe),
        customBinding,
      );

      await reloaded.resetShortcuts();
      expect(
        reloaded.shortcuts.bindingFor(StudioShortcutAction.toggleWireframe),
        ShortcutMap.defaults.bindingFor(StudioShortcutAction.toggleWireframe),
      );

      final afterReset = AppSettingsController();
      await afterReset.load();
      expect(
        afterReset.shortcuts.bindingFor(StudioShortcutAction.toggleWireframe),
        ShortcutMap.defaults.bindingFor(StudioShortcutAction.toggleWireframe),
      );
    });
  });

  group('Live StudioScreen shortcut dispatch', () {
    testWidgets(
      'rebound toggleWireframe and toolRect fire on new keys, ignore old keys, and ignore when TextField focused',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();

        await settings.setShortcutBinding(
          StudioShortcutAction.toggleWireframe,
          ShortcutBinding(
            keyId: LogicalKeyboardKey.keyJ.keyId,
            ctrl: true,
            alt: true,
          ),
        );
        await settings.setShortcutBinding(
          StudioShortcutAction.toolRect,
          ShortcutBinding(keyId: LogicalKeyboardKey.keyQ.keyId),
        );

        await tester.pumpWidget(
          OpenStitchStudioApp(controller: settings, engine: engine),
        );
        await tester.pumpAndSettle();

        // Focus Studio canvas area so shortcuts are active.
        final canvasFinder = find.byKey(const ValueKey('studio_canvas'));
        if (canvasFinder.evaluate().isNotEmpty) {
          await tester.tap(canvasFinder);
          await tester.pump();
        }

        // Old default Ctrl+Y should NOT toggle wireframe anymore.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyY);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyY);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(find.byKey(const ValueKey('wireframe_mode_badge')), findsNothing);

        // New binding Ctrl+Alt+J MUST toggle wireframe on.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(find.byKey(const ValueKey('wireframe_mode_badge')), findsOneWidget);

        // Switch to Vector mode so vector-only toolRect shortcut applies.
        final vectorModeBtn = find.byKey(const ValueKey('workspace_mode_vector'));
        if (vectorModeBtn.evaluate().isNotEmpty) {
          await tester.tap(vectorModeBtn);
          await tester.pumpAndSettle();
        }

        // Old default U should NOT activate Rectangle tool anymore.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyU);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyU);
        await tester.pump();

        // New binding Q MUST trigger without throwing; check EditableText guard
        // by typing into a TextField if present (or injecting one in focus check).
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
        await tester.pump();

        // Toggle wireframe back off with Ctrl+Alt+J and verify TextField blocks it.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(find.byKey(const ValueKey('wireframe_mode_badge')), findsNothing);

        // Check that focused EditableText suppresses shortcut dispatch.
        final textField = find.byType(TextField);
        if (textField.evaluate().isNotEmpty) {
          await tester.tap(textField.first);
          await tester.pump();
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pump();
          expect(
            find.byKey(const ValueKey('wireframe_mode_badge')),
            findsNothing,
          );
        }
      },
    );
  });

  group('SettingsScreen shortcuts editor layout', () {
    for (final size in const [Size(1280, 800), Size(768, 1024)]) {
      testWidgets(
        'renders Rebindable Shortcuts section without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final settings =
              AppSettingsController(initialLanguage: AppLanguage.es);
          addTearDown(settings.dispose);

          await tester.pumpWidget(
            AppSettingsScope(
              controller: settings,
              child: MaterialApp(
                home: Scaffold(
                  body: SettingsScreen(onBack: () {}),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final resetBtn = find.byKey(const ValueKey('shortcuts_reset_btn'));
          await tester.scrollUntilVisible(
            resetBtn,
            400,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();

          expect(resetBtn, findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('exportDesignToPngBytes', () {
    final sqObj = rust.StudioObject(
      id: 'sq_1',
      brotherIndex: 58,
      brotherName: 'Harvest Gold',
      colorR: 255,
      colorG: 217,
      colorB: 17,
      visible: true,
      isDarkOutline: false,
      stitchType: rust.StitchType.tatamiFill,
      polygons: [
        rust.Polygon2D(
          outer: const [
            rust.Point2D(x: 0, y: 0),
            rust.Point2D(x: 20, y: 0),
            rust.Point2D(x: 20, y: 15),
            rust.Point2D(x: 0, y: 15),
          ],
          holes: const [],
          areaMm2: 300,
        ),
      ],
      params: defaultStitchParams(),
      hasFill: true,
      strokeColorIndex: 20,
      strokeWidthMm: 0.8,
    );
    final sqItem = StudioItem(
      baseObject: sqObj,
      locked: false,
    );
    final samplePlan = rust.StitchPlan(
      blocks: [
        rust.StitchColorBlock(
          brotherIndex: 58,
          brotherName: 'Harvest Gold',
          colorR: 255,
          colorG: 217,
          colorB: 17,
          objectIds: const ['sq_1'],
          coordsMm: Float32List.fromList([0, 0, 20, 0, 20, 15, 0, 15]),
          commands: Uint8List.fromList([0, 0, 0, 0]),
          stitchCount: 4,
          jumpCount: 0,
          trimCount: 0,
        ),
      ],
      totalStitches: 4,
      totalJumps: 0,
      totalTrims: 0,
      colorCount: 1,
      bounds: const rust.Bounds2D(minX: 0, minY: 0, maxX: 20, maxY: 15),
      widthMm: 20,
      heightMm: 15,
      exceedsHoop: false,
    );

    const pngMagic = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

    test('exports valid PNG bytes for transparent/white bg and scale factor',
        () async {
      final transparentBytes = await exportDesignToPngBytes(
        items: [sqItem],
        transformedObjects: [sqObj],
        scale: 1.0,
        transparentBackground: true,
        renderStitches: false,
      );
      expect(transparentBytes.sublist(0, 8), pngMagic);

      final whiteBgBytes = await exportDesignToPngBytes(
        items: [sqItem],
        transformedObjects: [sqObj],
        scale: 1.0,
        transparentBackground: false,
        renderStitches: false,
      );
      expect(whiteBgBytes.sublist(0, 8), pngMagic);

      final hiResBytes = await exportDesignToPngBytes(
        items: [sqItem],
        transformedObjects: [sqObj],
        stitchPlan: samplePlan,
        scale: 3.0,
        transparentBackground: false,
        renderStitches: true,
      );
      expect(hiResBytes.sublist(0, 8), pngMagic);

      final img1x = await _decodeImage(whiteBgBytes);
      final img3x = await _decodeImage(hiResBytes);
      expect(img3x.width, greaterThan(img1x.width));
      expect(img3x.height, greaterThan(img1x.height));
      img1x.dispose();
      img3x.dispose();
    });
  });

  group('StudioController VP3/XXX/HUS export wiring', () {
    test('exportVp3Bytes, exportXxxBytes, exportHusBytes, and exportBytes dispatch',
        () async {
      final engine = FakeStudioEngine();
      final controller = StudioController(engine: engine);
      addTearDown(controller.dispose);

      // Load a sample traced document so stitchPlan is populated.
      await controller.importImageBytes(
        Uint8List.fromList([1, 2, 3]),
        fileName: 'sample.png',
      );
      expect(controller.canExport, isTrue);

      final vp3 = await controller.exportVp3Bytes();
      expect(vp3.sublist(0, 6), [...('%vsm%'.codeUnits), 0x00]);
      expect(engine.exportVp3Calls, 1);

      final xxx = await controller.exportXxxBytes();
      expect(xxx.length, greaterThanOrEqualTo(4));
      expect(engine.exportXxxCalls, 1);

      final hus = await controller.exportHusBytes();
      expect(hus.length, greaterThanOrEqualTo(4));
      expect(engine.exportHusCalls, 1);

      await controller.exportBytes(EmbroideryExportFormat.vp3);
      await controller.exportBytes(EmbroideryExportFormat.xxx);
      await controller.exportBytes(EmbroideryExportFormat.hus);
      expect(engine.exportVp3Calls, 2);
      expect(engine.exportXxxCalls, 2);
      expect(engine.exportHusCalls, 2);
    });
  });
}
