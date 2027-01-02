// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/production_worksheet.dart';
import 'package:open_stitch_studio/exporters/thread_charts.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ProductionWorksheet pure-Dart HTML builder', () {
    test('builds standalone printable ES and EN HTML with SVG, stats, escaping, and color table', () {
      for (final s in const [AppStrings.es, AppStrings.en]) {
        final html = buildProductionWorksheetHtml(
          ProductionWorksheetData(
            designLabel: 'TEST<LOGO>&1',
            fileName: 'team_patch.ostitch',
            hoopName: 'Brother SE600',
            hoopWidthMm: 100,
            hoopHeightMm: 100,
            designWidthMm: 82.5,
            designHeightMm: 64.0,
            exceedsHoop: false,
            totalStitches: 3250,
            totalJumps: 4,
            totalTrims: 2,
            stitchesPerMinute: 650,
            colorStops: const [
              WorksheetColorStop(
                stopNumber: 1,
                brandLabel: 'Madeira Polyneon',
                threadCode: '1839',
                threadName: 'Christmas Red',
                hexColor: '#D61A20',
                stitchCount: 2000,
              ),
              WorksheetColorStop(
                stopNumber: 2,
                brandLabel: 'Isacord 40',
                threadCode: '0020',
                threadName: 'Black & Ink',
                hexColor: '#0C0C0E',
                stitchCount: 1250,
              ),
            ],
            previewSvg: '<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"></svg>',
            generatedAtIso: '2026-12-31T18:00:00Z',
            strings: s,
          ),
        );

        expect(html, startsWith('<!DOCTYPE html>'));
        expect(html, contains('<html lang="${s.isEs ? 'es' : 'en'}">'));
        expect(html, contains('@media print'));
        expect(html, contains('window.print()'));
        expect(html, contains('<svg xmlns="http://www.w3.org/2000/svg"'));
        expect(html, isNot(contains('<?xml')));
        expect(html, contains('TEST&lt;LOGO&gt;&amp;1'));
        expect(html, contains('team_patch.ostitch'));
        expect(html, contains('82.5 × 64.0 mm'));
        expect(html, contains('Brother SE600 (100 × 100 mm)'));
        expect(html, contains('3250'));
        expect(html, contains('4 / 2'));
        expect(html, contains('5 min 12 s'));
        expect(html, contains('Madeira Polyneon'));
        expect(html, contains('1839'));
        expect(html, contains('#D61A20'));
        expect(html, contains('Isacord 40'));
        expect(html, contains('0020'));
        expect(html, contains('Black &amp; Ink'));
        expect(html, contains('2000'));
        expect(html, contains('1250'));
      }
    });

    test('estimateRunTimeFormatted handles zero stitches', () {
      expect(estimateRunTimeFormatted(0, isEs: true), '0 min 0 s');
      expect(estimateRunTimeFormatted(650, isEs: false), '1 min 0 s');
    });
  });

  testWidgets('File -> Export -> Production Worksheet menu item tracks state and outputs multi-brand HTML', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = FakeStudioEngine();
    final ctrl = StudioController(engine: engine);
    final settings = AppSettingsController(initialLanguage: AppLanguage.en);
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

    // Load sample and switch first item to Madeira Polyneon 1839.
    await ctrl.loadBuiltInSample();
    final red = ThreadCharts.findByCode(ThreadBrand.madeiraPolyneon, '1839')!;
    ctrl.updateObjectThreadSwatch(ctrl.activeItems.first.id, red);
    await tester.pumpAndSettle();

    // Verify File -> Export -> Production Worksheet exists and is enabled.
    await tester.tap(find.byKey(const ValueKey('menu_file')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_file_export')));
    await tester.pumpAndSettle();
    final wsItem = tester.widget<MenuItemButton>(
      find.byKey(const ValueKey('menu_export_worksheet')),
    );
    expect(wsItem.onPressed, isNotNull);

    // Generate HTML and inspect thread stop details.
    final html = await ctrl.exportProductionWorksheetHtml(
      strings: AppStrings.en,
      now: DateTime.utc(2026, 12, 31, 18, 0),
    );
    expect(html, contains('Madeira Polyneon'));
    expect(html, contains('1839'));
    expect(html, contains('#D61A20'));
    expect(html, contains('Brother SE600'));
    expect(html, contains('<svg'));
  });
}
