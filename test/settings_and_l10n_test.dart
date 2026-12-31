// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/models/stitch_object.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_canvas.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

void main() {
  group('AppStrings localization', () {
    test('provides Spanish embroidery terminology by default', () {
      const es = AppStrings.es;
      expect(es.isEs, isTrue);
      expect(es.fillTypeLabel(StitchFillType.tatamiFill), 'Puntada Tatami');
      expect(es.fillTypeLabel(StitchFillType.satin), 'Satín');
      expect(es.fillTypeLabel(StitchFillType.runningStitch), 'Pespunte');
      expect(es.pullCompensation, 'Compensación de encogimiento');
      expect(es.jumpsTrims, 'Puntadas de salto / cortes');
      expect(es.settingsTab, 'Configuración');
      expect(es.quantizedImageTitle(6), 'Cuantizada (6 colores)');
      expect(es.hoopDimensionsLabel(100, 100), 'Bastidor 100×100 mm');
      expect(es.deleteExcludeObject, 'Eliminar / Excluir');
      expect(es.restoreDeleted, 'Restaurar eliminados');
      expect(es.excludedObjectsSummary(1), '1 elemento excluido');
      expect(es.excludedObjectsSummary(3), '3 elementos excluidos');
      expect(es.boxSelectChip, 'Selección por área');
      expect(es.eraserChip, 'Borrador');
      expect(es.selectedObjectsTitle, 'Objetos seleccionados');
      expect(es.selectedObjectsCount(2), '2 elementos seleccionados');
      expect(es.deleteSelectedBatch(2), 'Eliminar 2 seleccionados');
    });

    test('provides English counterparts for all key controls', () {
      const en = AppStrings.en;
      expect(en.isEs, isFalse);
      expect(en.fillTypeLabel(StitchFillType.tatamiFill), 'Tatami');
      expect(en.fillTypeLabel(StitchFillType.satin), 'Satin');
      expect(en.fillTypeLabel(StitchFillType.runningStitch), 'Running');
      expect(en.pullCompensation, 'Pull Compensation');
      expect(en.jumpsTrims, 'Jumps / Trims');
      expect(en.settingsTab, 'Settings');
      expect(en.quantizedImageTitle(6), 'Quantized (6 colors)');
      expect(en.hoopDimensionsLabel(100, 100), '100×100 mm hoop');
      expect(en.deleteExcludeObject, 'Delete / Exclude');
      expect(en.restoreDeleted, 'Restore Deleted');
      expect(en.excludedObjectsSummary(1), '1 excluded element');
      expect(en.excludedObjectsSummary(3), '3 excluded elements');
      expect(en.boxSelectChip, 'Box Select');
      expect(en.eraserChip, 'Eraser');
      expect(en.selectedObjectsTitle, 'Selected Objects');
      expect(en.selectedObjectsCount(2), '2 selected elements');
      expect(en.deleteSelectedBatch(2), 'Delete 2 Selected');
    });
  });

  group('AppSettingsController persistence', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('defaults to Spanish and Dark Mode and persists updates', () async {
      final first = AppSettingsController();
      await first.load();
      expect(first.language, AppLanguage.es);
      expect(first.themeMode, ThemeMode.dark);

      await first.setLanguage(AppLanguage.en);
      await first.setThemeMode(ThemeMode.light);
      expect(first.language, AppLanguage.en);
      expect(first.themeMode, ThemeMode.light);

      // Simulate app restart with a fresh controller reading persisted prefs.
      final second = AppSettingsController();
      await second.load();
      expect(second.language, AppLanguage.en);
      expect(second.themeMode, ThemeMode.light);

      first.dispose();
      second.dispose();
    });
  });

  group('Settings UI integration', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
      'launches in Spanish dark mode and switches to English light mode',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final controller = AppSettingsController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(OpenStitchStudioApp(controller: controller));
        await tester.pumpAndSettle();

        // Default Spanish & Dark Mode in docked Studio.
        expect(find.text('Importar PNG/SVG'), findsWidgets);
        expect(find.byTooltip('Configuración'), findsOneWidget);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.dark,
        );

        // Open Settings modal.
        await tester.tap(find.byTooltip('Configuración'));
        await tester.pumpAndSettle();
        expect(find.text('Idioma'), findsOneWidget);
        expect(find.text('Apariencia'), findsOneWidget);

        // Switch Language to English.
        await tester.tap(find.text('English'));
        await tester.pumpAndSettle();
        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('Language'), findsOneWidget);
        expect(find.text('Appearance'), findsOneWidget);

        // Switch Appearance to Light Mode.
        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        expect(controller.themeMode, ThemeMode.light);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.light,
        );

        // Return to editor and confirm localized UI persists.
        await tester.tap(find.text('Back to Editor'));
        await tester.pumpAndSettle();
        expect(find.text('Hoop ready to digitize'), findsOneWidget);
      },
    );

    testWidgets(
      'Selected Object inspector shows Delete/Exclude button and Restore Deleted banner',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final controller = AppSettingsController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          OpenStitchStudioApp(controller: controller, engine: FakeStudioEngine()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Probar emblema de muestra'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('#58 Harvest Gold'));
        await tester.pumpAndSettle();

        final deleteBtn = find.text('Eliminar / Excluir');
        expect(deleteBtn, findsOneWidget);
        expect(find.text('Restaurar eliminados'), findsNothing);

        await tester.ensureVisible(deleteBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        expect(find.text('1 elemento excluido'), findsOneWidget);
        expect(find.text('Restaurar eliminados'), findsOneWidget);

        await tester.tap(find.text('Restaurar eliminados'));
        await tester.pumpAndSettle();

        expect(find.text('Restaurar eliminados'), findsNothing);
      },
    );

    testWidgets(
      'Delete key removes selected shape on StudioScreen while Backspace inside TextField does not',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final controller = AppSettingsController();
        addTearDown(controller.dispose);
        final fakeEngine = FakeStudioEngine();

        await tester.pumpWidget(
          OpenStitchStudioApp(controller: controller, engine: fakeEngine),
        );
        await tester.pumpAndSettle();

        // Load built-in sample emblem via FakeStudioEngine.
        await tester.tap(find.text('Probar emblema de muestra'));
        await tester.pumpAndSettle();

        // Select the first object row from the Sequence Panel.
        await tester.tap(find.text('#58 Harvest Gold'));
        await tester.pumpAndSettle();

        // Verify Selected Object card appeared with Delete / Exclude button.
        expect(find.text('Eliminar / Excluir'), findsOneWidget);

        // Press Delete while canvas/studio is focused: excludes the selected object.
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pumpAndSettle();

        expect(find.text('Eliminar / Excluir'), findsNothing);
        expect(find.text('1 elemento excluido'), findsOneWidget);
        expect(find.text('Restaurar eliminados'), findsOneWidget);

        // Restore deleted element.
        await tester.tap(find.text('Restaurar eliminados'));
        await tester.pumpAndSettle();
        expect(find.text('1 elemento excluido'), findsNothing);

        // Scroll InspectorPanel to the Document label TextField and press Backspace:
        // must NOT delete the object even when focused inside a TextField!
        final inspectorScroll = find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first;
        final labelField = find.widgetWithText(
          TextField,
          'Etiqueta del diseño (LA:)',
        );
        await tester.scrollUntilVisible(
          labelField,
          200,
          scrollable: inspectorScroll,
        );
        await tester.tap(labelField);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.pumpAndSettle();
        expect(find.text('1 elemento excluido'), findsNothing);
      },
    );

    testWidgets(
      'Multi-select batch-deletes selected objects via Box Select & Eraser on StudioScreen',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final controller = AppSettingsController();
        addTearDown(controller.dispose);
        final fakeEngine = FakeStudioEngine();
        await tester.pumpWidget(
          OpenStitchStudioApp(controller: controller, engine: fakeEngine),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Probar emblema de muestra'));
        await tester.pumpAndSettle();

        // Switch to Vector mode where Box Select & Eraser live in ToolRail.
        await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
        await tester.pumpAndSettle();

        expect(
          find.byTooltip(
            'Selección por área (M): arrastra un rectángulo para seleccionar múltiples objetos.',
          ),
          findsOneWidget,
        );
        expect(
          find.byTooltip(
            'Borrador (E): haz clic o desliza sobre objetos no deseados para excluirlos.',
          ),
          findsOneWidget,
        );

        // Activate Box Select tool (M) and drag across the hoop.
        await tester.tap(
          find.byTooltip(
            'Selección por área (M): arrastra un rectángulo para seleccionar múltiples objetos.',
          ),
        );
        await tester.pumpAndSettle();

        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        await tester.dragFrom(
          Offset(canvasRect.left + 80, canvasRect.top + 80),
          Offset(canvasRect.width - 160, canvasRect.height - 160),
        );
        await tester.pumpAndSettle();

        expect(find.text('OBJETOS SELECCIONADOS'), findsOneWidget);
        expect(find.text('2 elementos seleccionados'), findsOneWidget);
        final deleteBatchBtn = find.text('Eliminar 2 seleccionados');
        expect(deleteBatchBtn, findsOneWidget);

        await tester.ensureVisible(deleteBatchBtn);
        await tester.pumpAndSettle();
        await tester.tap(deleteBatchBtn);
        await tester.pumpAndSettle();
        expect(find.text('2 elementos excluidos'), findsOneWidget);

        await tester.tap(find.text('Restaurar eliminados'));
        await tester.pumpAndSettle();
        expect(find.text('2 elementos excluidos'), findsNothing);
      },
    );
  });
}
