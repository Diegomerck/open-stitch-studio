import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/models/machine_preset.dart';
import 'package:open_stitch_studio/src/rust/model/element.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
import 'package:open_stitch_studio/studio/startup_file_loader.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

String _sampleProjectJson({
  String designLabel = 'PATCH_TEST',
  String machinePresetId = MachinePresets.brotherPe800Id,
  int version = ostitchSchemaVersion,
}) {
  final doc = StudioProjectDocument(
    version: version,
    designLabel: designLabel,
    machinePresetId: machinePresetId,
    baseWidthMm: 40,
    baseHeightMm: 40,
    baseCenterX: 20,
    baseCenterY: 20,
    targetWidthMm: 40,
    targetHeightMm: 40,
    offsetXMm: 0,
    offsetYMm: 0,
    rotationDeg: 0,
    items: [
      StudioItem(
        groupId: 'G3',
        baseObject: StudioObject(
          id: 'manual_2',
          brotherIndex: 58,
          brotherName: 'Harvest Gold',
          colorR: 255,
          colorG: 217,
          colorB: 17,
          visible: true,
          isDarkOutline: false,
          stitchType: StitchType.tatamiFill,
          polygons: const [
            Polygon2D(
              outer: [
                Point2D(x: 0, y: 0),
                Point2D(x: 40, y: 0),
                Point2D(x: 40, y: 40),
                Point2D(x: 0, y: 40),
              ],
              holes: [],
              areaMm2: 1600,
            ),
          ],
          params: defaultStitchParams(),
          hasFill: true,
          strokeWidthMm: 0.0,
        ),
      ),
    ],
  );
  return doc.toJsonString();
}

void main() {
  group('extractStartupProjectPath', () {
    test('extracts quoted paths, spaces, Unicode, and uppercase extension', () {
      expect(
        extractStartupProjectPath([r'"C:\Proyectos\mi diseño.ostitch"']),
        r'C:\Proyectos\mi diseño.ostitch',
      );
      expect(
        extractStartupProjectPath([r"'C:\Diseño\bordado ñ 日本語.OSTITCH'"]),
        r'C:\Diseño\bordado ñ 日本語.OSTITCH',
      );
      expect(
        extractStartupProjectPath([
          '--flag',
          r'""C:\A B\patch.ostitch""',
          'extra.png',
        ]),
        r'C:\A B\patch.ostitch',
      );
    });

    test('ignores flags, empty args, and non-.ostitch files', () {
      expect(extractStartupProjectPath([]), isNull);
      expect(extractStartupProjectPath(['', '   ']), isNull);
      expect(extractStartupProjectPath(['-v', '--debug']), isNull);
      expect(extractStartupProjectPath(['logo.png', 'vector.svg']), isNull);
      expect(extractStartupProjectPath(['-weird.ostitch']), isNull);
      expect(
        extractStartupProjectPath([r'C:\dir\-weird.ostitch']),
        r'C:\dir\-weird.ostitch',
      );
    });

    test('startupFileBasename handles Windows and POSIX separators', () {
      expect(
        startupFileBasename(r'C:\Diseño\Emblema ñ.ostitch'),
        'Emblema ñ.ostitch',
      );
      expect(startupFileBasename('/home/user/patch.ostitch'), 'patch.ostitch');
      expect(startupFileBasename('simple.ostitch'), 'simple.ostitch');
    });
  });

  group('readStartupProjectFileText (real filesystem)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('oss_startup_io_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('reads UTF-8 BOM file with spaces and Unicode path', () async {
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}mi diseño ñ 日本語.ostitch',
      );
      final jsonText = _sampleProjectJson(designLabel: 'UNICODE_OK');
      await file.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(jsonText)]);

      final loaded = await readStartupProjectFileText(file.path);
      expect(loaded.startsWith('{'), isTrue);
      expect(loaded, jsonText);
    });

    test('throws StartupFileNotFoundException for missing path', () async {
      final missing =
          '${tempDir.path}${Platform.pathSeparator}does_not_exist.ostitch';
      await expectLater(
        () => readStartupProjectFileText(missing),
        throwsA(isA<StartupFileNotFoundException>()),
      );
    });
  });

  group('Startup .ostitch launch integration', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    Future<void> pumpStudio(
      WidgetTester tester, {
      required AppLanguage language,
      required String? initialPath,
      required Future<String> Function(String path) fileReader,
      StudioController? studioController,
      FakeStudioEngine? engine,
      AppSettingsController? settings,
    }) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final appSettings = settings ??
          AppSettingsController(
            initialLanguage: language,
            initialThemeMode: ThemeMode.dark,
          );
      final fake = engine ?? FakeStudioEngine();

      if (studioController != null) {
        await tester.pumpWidget(
          AppSettingsScope(
            controller: appSettings,
            child: ListenableBuilder(
              listenable: appSettings,
              builder: (context, _) => MaterialApp(
                theme: buildLightTheme(),
                darkTheme: buildDarkTheme(),
                themeMode: appSettings.themeMode,
                home: StudioScreen(
                  controller: studioController,
                  initialProjectPath: initialPath,
                  startupFileReader: fileReader,
                ),
              ),
            ),
          ),
        );
      } else {
        await tester.pumpWidget(
          OpenStitchStudioApp(
            controller: appSettings,
            engine: fake,
            initialProjectPath: initialPath,
            startupFileReader: fileReader,
          ),
        );
      }
      await tester.pumpAndSettle();
    }

    testWidgets(
      'loads valid .ostitch with quotes, spaces, and Unicode on startup',
      (tester) async {
        const rawPath = r'"C:\Diseños\mi diseño ñ 日本語.ostitch"';
        final jsonText = _sampleProjectJson(designLabel: 'UNICODE_OK');

        final fake = FakeStudioEngine();
        final settings = AppSettingsController(initialLanguage: AppLanguage.es);
        final ctrl = StudioController(engine: fake);
        addTearDown(ctrl.dispose);
        addTearDown(settings.dispose);

        await pumpStudio(
          tester,
          language: AppLanguage.es,
          initialPath: rawPath,
          fileReader: (path) async {
            expect(path, r'C:\Diseños\mi diseño ñ 日本語.ostitch');
            return jsonText;
          },
          studioController: ctrl,
          engine: fake,
          settings: settings,
        );

        final s = AppStrings.es;
        expect(ctrl.activeItems.length, 1);
        expect(ctrl.designLabel, 'UNICODE_OK');
        expect(ctrl.stitchPlan, isNotNull);
        expect(ctrl.stitchPlan!.totalStitches, greaterThan(0));
        expect(ctrl.activeItems.first.groupId, 'G3');
        expect(settings.machinePresetId, MachinePresets.brotherPe800Id);
        expect(
          find.text(s.openedProjectMessage('mi diseño ñ 日本語.ostitch')),
          findsOneWidget,
        );
      },
    );

    for (final lang in AppLanguage.values) {
      testWidgets(
        'missing file shows ${lang.name.toUpperCase()} error and keeps clean canvas',
        (tester) async {
          const missingPath = r'C:\temp\does_not_exist.ostitch';
          final fake = FakeStudioEngine();
          final ctrl = StudioController(engine: fake);
          addTearDown(ctrl.dispose);

          await pumpStudio(
            tester,
            language: lang,
            initialPath: missingPath,
            fileReader: (path) async {
              throw StartupFileNotFoundException(path);
            },
            studioController: ctrl,
            engine: fake,
          );

          final s = AppStrings.forLanguage(lang);
          expect(ctrl.activeItems, isEmpty);
          expect(ctrl.isBusy, isFalse);
          expect(
            find.text(s.startupFileNotFound('does_not_exist.ostitch')),
            findsOneWidget,
          );
          expect(find.text(s.canvasEmptyTitle), findsOneWidget);
        },
      );

      testWidgets(
        'corrupt JSON shows ${lang.name.toUpperCase()} error and keeps clean canvas',
        (tester) async {
          const path = r'C:\temp\broken.ostitch';
          final fake = FakeStudioEngine();
          final ctrl = StudioController(engine: fake);
          addTearDown(ctrl.dispose);

          await pumpStudio(
            tester,
            language: lang,
            initialPath: path,
            fileReader: (_) async => '{ not valid json !!!',
            studioController: ctrl,
            engine: fake,
          );

          final s = AppStrings.forLanguage(lang);
          expect(ctrl.activeItems, isEmpty);
          expect(ctrl.isBusy, isFalse);
          expect(
            find.text(s.startupProjectCorrupt('broken.ostitch')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'future schema version shows ${lang.name.toUpperCase()} error and keeps clean canvas',
        (tester) async {
          const path = r'C:\temp\future.ostitch';
          final fake = FakeStudioEngine();
          final ctrl = StudioController(engine: fake);
          addTearDown(ctrl.dispose);

          await pumpStudio(
            tester,
            language: lang,
            initialPath: path,
            fileReader: (_) async => _sampleProjectJson(version: 99),
            studioController: ctrl,
            engine: fake,
          );

          final s = AppStrings.forLanguage(lang);
          expect(ctrl.activeItems, isEmpty);
          expect(ctrl.isBusy, isFalse);
          expect(
            find.text(
              s.startupProjectUnsupportedVersion(99, ostitchSchemaVersion),
            ),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('non-.ostitch CLI argument is ignored cleanly', (tester) async {
      final fake = FakeStudioEngine();
      final ctrl = StudioController(engine: fake);
      addTearDown(ctrl.dispose);
      var readerCalled = false;

      await pumpStudio(
        tester,
        language: AppLanguage.es,
        initialPath: r'C:\temp\photo.png',
        fileReader: (_) async {
          readerCalled = true;
          return '';
        },
        studioController: ctrl,
        engine: fake,
      );

      expect(readerCalled, isFalse);
      expect(ctrl.activeItems, isEmpty);
      expect(ctrl.isBusy, isFalse);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
