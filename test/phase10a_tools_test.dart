// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/thread_charts.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/src/rust/model/element.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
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

  Future<({StudioController ctrl, AppSettingsController settings, FakeStudioEngine engine})>
      pumpStudio(
    WidgetTester tester, {
    AppLanguage language = AppLanguage.es,
    Size windowSize = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = windowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = FakeStudioEngine();
    final ctrl = StudioController(engine: engine);
    final settings = AppSettingsController(
      initialLanguage: language,
      initialThemeMode: ThemeMode.dark,
    );
    addTearDown(ctrl.dispose);
    addTearDown(settings.dispose);

    await tester.pumpWidget(
      AppSettingsScope(
        controller: settings,
        child: ListenableBuilder(
          listenable: settings,
          builder: (context, _) => MaterialApp(
            theme: buildLightTheme(),
            darkTheme: buildDarkTheme(),
            themeMode: settings.themeMode,
            home: StudioScreen(controller: ctrl),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (ctrl: ctrl, settings: settings, engine: engine);
  }

  group('Eyedropper (I) tool', () {
    testWidgets('samples fill, stroke, and stitch properties onto selection and next shape with Undo/Redo', (tester) async {
      final env = await pumpStudio(tester, language: AppLanguage.en);
      final ctrl = env.ctrl;
      await ctrl.loadBuiltInSample();
      await tester.pumpAndSettle();

      final items = ctrl.activeItems;
      expect(items.length, 2);
      final sourceId = items[0].id;
      final targetId = items[1].id;

      // Customize source object with Madeira color, stroke, and angle.
      final redSwatch = ThreadCharts.findByCode(ThreadBrand.madeiraPolyneon, '1839')!;
      ctrl.updateObjectThreadSwatch(sourceId, redSwatch);
      ctrl.updateObjectStroke(sourceId, strokeColorIndex: 20, strokeWidthMm: 1.5);
      ctrl.updateObjectAngle(sourceId, 110.0, immediate: true);
      await tester.pumpAndSettle();

      // Press 'I' to activate Eyedropper.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.pumpAndSettle();
      expect(ctrl.activeTool, StudioTool.eyedropper);
      expect(find.byKey(const ValueKey('eyedropper_hud')), findsOneWidget);

      // Select target and sample from source.
      ctrl.selectObject(targetId);
      final res = ctrl.sampleFromObject(sourceId);
      await tester.pumpAndSettle();
      expect(res, isNotNull);
      expect(res!.appliedCount, 1);

      final updatedTarget = ctrl.activeItems.firstWhere((i) => i.id == targetId);
      expect(updatedTarget.threadBrand, ThreadBrand.madeiraPolyneon);
      expect(updatedTarget.effectiveThreadCode, '1839');
      expect(updatedTarget.strokeColorIndex, 20);
      expect(updatedTarget.strokeWidthMm, closeTo(1.5, 1e-4));
      expect(updatedTarget.baseObject.params.angleDeg, closeTo(110.0, 1e-4));

      // Undo reverts target color.
      await ctrl.undo();
      await tester.pumpAndSettle();
      final revertedTarget = ctrl.activeItems.firstWhere((i) => i.id == targetId);
      expect(revertedTarget.threadBrand, ThreadBrand.brother);
      expect(revertedTarget.strokeColorIndex, isNull);

      // Redo re-applies sampled style.
      await ctrl.redo();
      await tester.pumpAndSettle();
      final redoneTarget = ctrl.activeItems.firstWhere((i) => i.id == targetId);
      expect(redoneTarget.effectiveThreadCode, '1839');

      // Drawing a new rectangle inherits the sampled style.
      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.setActiveTool(StudioTool.drawRect);
      ctrl.commitVectorShape(buildRectangleRing(10, 10, 25, 25));
      await tester.pumpAndSettle();
      final drawn = ctrl.singleSelectedItem!;
      expect(drawn.threadBrand, ThreadBrand.madeiraPolyneon);
      expect(drawn.effectiveThreadCode, '1839');
      expect(drawn.strokeWidthMm, closeTo(1.5, 1e-4));
    });

    testWidgets('I shortcut does not trigger when a TextField has focus', (tester) async {
      final env = await pumpStudio(tester, language: AppLanguage.en);
      final ctrl = env.ctrl;
      await ctrl.loadBuiltInSample();
      await tester.pumpAndSettle();

      final labelField = find.widgetWithText(TextField, 'Design Label (LA:)');
      final scrollable = find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(labelField, 250, scrollable: scrollable);
      await tester.drag(scrollable, const Offset(0, -120));
      await tester.pumpAndSettle();
      await tester.tap(labelField);
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context?.widget is EditableText ||
            FocusManager.instance.primaryFocus?.context
                    ?.findAncestorWidgetOfExactType<EditableText>() !=
                null,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.pumpAndSettle();

      expect(ctrl.activeTool, StudioTool.select);
    });
  });

  group('Offset Path (Object menu + InspectorPanel)', () {
    testWidgets('expands outward (keep original) and insets inward (replace) with Undo/Redo', (tester) async {
      final env = await pumpStudio(tester, language: AppLanguage.es);
      final ctrl = env.ctrl;
      await ctrl.loadBuiltInSample();
      await tester.pumpAndSettle();

      final origId = ctrl.activeItems.first.id;
      final origArea = ctrl.activeItems.first.baseObject.polygons.first.areaMm2;
      ctrl.selectObject(origId);
      await tester.pumpAndSettle();

      // Open Object -> Offset Path... dialog.
      await tester.tap(find.byKey(const ValueKey('menu_object')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('menu_object_offset_path')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('offset_path_dialog')), findsOneWidget);

      // Default +2.0 mm, keep original = true -> Apply.
      await tester.tap(find.byKey(const ValueKey('offset_dialog_apply')));
      await tester.pumpAndSettle();

      expect(ctrl.activeItems.length, 3);
      expect(env.engine.offsetCalls, 1);
      final offsetItem = ctrl.singleSelectedItem!;
      expect(offsetItem.id, isNot(origId));
      expect(offsetItem.baseObject.polygons.first.areaMm2, greaterThan(origArea));

      // Undo removes the offset duplicate.
      await ctrl.undo();
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 2);

      // Redo brings it back.
      await ctrl.redo();
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 3);

      // Negative inset with replace original.
      final beforeReplaceArea =
          ctrl.singleSelectedItem!.baseObject.polygons.first.areaMm2;
      final replaceCount = await ctrl.offsetSelectedObjects(
        deltaMm: -1.5,
        keepOriginal: false,
      );
      await tester.pumpAndSettle();
      expect(replaceCount, 1);
      expect(ctrl.activeItems.length, 3);
      expect(
        ctrl.singleSelectedItem!.baseObject.polygons.first.areaMm2,
        lessThan(beforeReplaceArea),
      );
    });

    testWidgets('InspectorPanel exposes Offset Path controls in Vector mode', (tester) async {
      final env = await pumpStudio(tester, language: AppLanguage.en);
      final ctrl = env.ctrl;
      await ctrl.loadBuiltInSample();
      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.selectObject(ctrl.activeItems.first.id);
      await tester.pumpAndSettle();

      final applyBtn = find.byKey(const ValueKey('inspector_offset_apply_button'));
      await tester.scrollUntilVisible(
        applyBtn,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(applyBtn);
      await tester.pumpAndSettle();
      expect(applyBtn, findsOneWidget);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 3);
    });
  });

  test('sampleFromObject keeps stitchType compatible for open vs closed paths in Vector mode', () async {
    final engine = FakeStudioEngine();
    final ctrl = StudioController(engine: engine);
    addTearDown(ctrl.dispose);

    ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
    ctrl.setActiveTool(StudioTool.drawRect);
    ctrl.commitVectorShape(buildRectangleRing(0, 0, 20, 20));
    final closedId = ctrl.singleSelectedItem!.id;

    ctrl.setActiveTool(StudioTool.drawRunning);
    ctrl.addDraftPoint(const Point2D(x: 30, y: 0));
    ctrl.addDraftPoint(const Point2D(x: 50, y: 0));
    ctrl.commitDraft();
    final openId = ctrl.singleSelectedItem!.id;

    ctrl.selectObject(openId);
    ctrl.sampleFromObject(closedId);
    final openAfter = ctrl.activeItems.firstWhere((i) => i.id == openId);
    expect(openAfter.stitchType, StitchType.runningStitch);
    expect(AppStrings.es.toolEyedropper, contains('Cuentagotas'));
  });

  group('Knife / Scissors (K) tool', () {
    testWidgets('K shortcut activates Knife HUD and slices closed & open paths with Undo/Redo', (tester) async {
      final env = await pumpStudio(tester, language: AppLanguage.en);
      final ctrl = env.ctrl;
      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      await tester.pumpAndSettle();

      // Press K -> Knife tool active & HUD visible.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pumpAndSettle();
      expect(ctrl.activeTool, StudioTool.knife);
      expect(find.byKey(const ValueKey('knife_hud')), findsOneWidget);

      // Draw a closed 20x20 square and cut it horizontally into 2 objects.
      ctrl.setActiveTool(StudioTool.drawRect);
      ctrl.commitVectorShape(buildRectangleRing(0, 0, 20, 20));
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 1);

      final pieces = await ctrl.applyKnifeCut(
        const Point2D(x: -5, y: 10),
        const Point2D(x: 25, y: 10),
      );
      await tester.pumpAndSettle();
      expect(pieces, 2);
      expect(ctrl.activeItems.length, 2);
      expect(ctrl.selectedObjectIds.length, 2);

      // Undo restores the single original rectangle.
      await ctrl.undo();
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 1);

      // Redo re-applies the cut.
      await ctrl.redo();
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 2);

      // Draw an open running stitch line and cut it into 2 open paths.
      ctrl.clearSelection();
      ctrl.setActiveTool(StudioTool.drawRunning);
      ctrl.addDraftPoint(const Point2D(x: 0, y: 30));
      ctrl.addDraftPoint(const Point2D(x: 20, y: 30));
      ctrl.commitDraft();
      await tester.pumpAndSettle();
      final openId = ctrl.singleSelectedItem!.id;
      expect(ctrl.activeItems.length, 3);

      ctrl.selectObject(openId);
      final openPieces = await ctrl.applyKnifeCut(
        const Point2D(x: 10, y: 25),
        const Point2D(x: 10, y: 35),
      );
      await tester.pumpAndSettle();
      expect(openPieces, 2);
      expect(ctrl.activeItems.length, 4);
      expect(
        ctrl.selectedItems.every((i) => i.baseObject.polygons.first.areaMm2 < 0),
        isTrue,
      );
    });
  });

  group('.EXP export wiring', () {
    testWidgets('File -> Export -> .EXP menu item and exportBytes work end-to-end', (tester) async {
      final env = await pumpStudio(tester, language: AppLanguage.en);
      final ctrl = env.ctrl;
      await ctrl.loadBuiltInSample();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('menu_file')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('menu_file_export')));
      await tester.pumpAndSettle();
      final expItem = tester.widget<MenuItemButton>(
        find.byKey(const ValueKey('menu_export_exp')),
      );
      expect(expItem.onPressed, isNotNull);

      final bytes = await ctrl.exportBytes(EmbroideryExportFormat.exp);
      expect(env.engine.exportExpCalls, 1);
      expect(bytes.length % 2, 0);
      expect(bytes.sublist(bytes.length - 2), [0x80, 0x80]);
    });
  });
}
