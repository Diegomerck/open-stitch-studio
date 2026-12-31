import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/brother_palette.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/src/rust/model/element.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
import 'package:open_stitch_studio/studio/autosave_recovery.dart';
import 'package:open_stitch_studio/studio/autosave_recovery_io.dart';
import 'package:open_stitch_studio/studio/recent_projects.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/settings_screen.dart';
import 'package:open_stitch_studio/ui/studio_canvas.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

String _buildSampleProjectJson({String label = 'RECOVERED_PATCH'}) {
  return StudioProjectDocument(
    designLabel: label,
    machinePresetId: 'brother_se600',
    baseWidthMm: 30,
    baseHeightMm: 30,
    baseCenterX: 15,
    baseCenterY: 15,
    targetWidthMm: 30,
    targetHeightMm: 30,
    offsetXMm: 0,
    offsetYMm: 0,
    rotationDeg: 0,
    items: [
      StudioItem(
        baseObject: StudioObject(
          id: 'manual_1',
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
                Point2D(x: 30, y: 0),
                Point2D(x: 30, y: 30),
                Point2D(x: 0, y: 30),
              ],
              holes: [],
              areaMm2: 900,
            ),
          ],
          params: defaultStitchParams(),
          hasFill: true,
          strokeWidthMm: 0.0,
        ),
      ),
    ],
  ).toJsonString();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<
      ({
        StudioController ctrl,
        AppSettingsController settings,
        FakeStudioEngine engine,
        InMemoryRecoveryStore recovery,
      })> pumpStudio(
    WidgetTester tester, {
    AppLanguage language = AppLanguage.es,
    Size windowSize = const Size(1280, 720),
    InMemoryRecoveryStore? recoveryStore,
    Duration? autoSaveIntervalOverride,
    VoidCallback? onExit,
    bool autoSaveEnabled = true,
    Key? studioKey,
  }) async {
    tester.view.physicalSize = windowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = FakeStudioEngine();
    final ctrl = StudioController(engine: engine);
    final recovery = recoveryStore ?? InMemoryRecoveryStore();
    final settings = AppSettingsController(
      initialLanguage: language,
      initialThemeMode: ThemeMode.dark,
      initialAutoSaveEnabled: autoSaveEnabled,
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
            home: StudioScreen(
              key: studioKey,
              engine: engine,
              controller: ctrl,
              recoveryStore: recovery,
              autoSaveIntervalOverride: autoSaveIntervalOverride,
              onExit: onExit,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (
      ctrl: ctrl,
      settings: settings,
      engine: engine,
      recovery: recovery,
    );
  }

  group('Phase 8.5 — Responsive multi-row toolbar & tablet layout', () {
    for (final size in const [
      Size(1024, 680),
      Size(900, 650),
      Size(768, 1024),
    ]) {
      for (final lang in AppLanguage.values) {
        testWidgets(
          'zero overflow and multi-row Wrap visible at ${size.width.toInt()}x${size.height.toInt()} (${lang.name.toUpperCase()})',
          (tester) async {
            final env = await pumpStudio(
              tester,
              language: lang,
              windowSize: size,
            );
            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const ValueKey('top_menu_bar_wrap')),
              findsOneWidget,
            );

            // Key toggles remain visible (not clipped off behind horizontal scroll).
            final s = AppStrings.forLanguage(lang);
            expect(find.byTooltip(s.trueViewTooltip), findsOneWidget);
            expect(find.byTooltip(s.menuToggleGridTooltip), findsOneWidget);
            expect(find.byTooltip(s.menuToggleJumpsTooltip), findsOneWidget);
            expect(find.byTooltip(s.snapGridTooltip), findsOneWidget);
            expect(find.byTooltip(s.snapPointsTooltip), findsOneWidget);
            expect(find.byTooltip(s.settingsTab), findsOneWidget);

            // Populate design and test both Stitch and Vector modes + selection states.
            await env.ctrl.loadBuiltInSample();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            env.ctrl.selectObject(env.ctrl.activeItems.first.id);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            env.ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            env.ctrl.setSimulatorVisible(true);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('Phase 8.5 — Hover tooltips across DesktopMenuBar', () {
    for (final lang in AppLanguage.values) {
      testWidgets(
        'View menu toggles expose descriptive tooltips in ${lang.name.toUpperCase()}',
        (tester) async {
          final s = AppStrings.forLanguage(lang);
          await pumpStudio(tester, language: lang);

          await tester.tap(find.byKey(const ValueKey('menu_view')));
          await tester.pumpAndSettle();

          final expectedTooltips = <(String, String)>[
            ('menu_view_grid', s.menuToggleGridTooltip),
            ('menu_view_rulers', s.menuToggleRulersTooltip),
            ('menu_view_true_view', s.trueViewTooltip),
            ('menu_view_needle_drops', s.menuToggleNeedleDropsTooltip),
            ('menu_view_jumps', s.menuToggleJumpsTooltip),
            ('menu_view_vectors', s.vectorsTooltip),
            ('menu_view_snap_grid', s.snapGridTooltip),
            ('menu_view_snap_points', s.snapPointsTooltip),
            ('menu_view_smart_guides', s.menuSmartGuidesTooltip),
          ];
          for (final (keyName, msg) in expectedTooltips) {
            final tooltipFinder = find.ancestor(
              of: find.byKey(ValueKey(keyName)),
              matching: find.byType(Tooltip),
            );
            expect(tooltipFinder, findsOneWidget);
            expect(tester.widget<Tooltip>(tooltipFinder).message, msg);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Phase 8.5 — Duplicate offset, drag-to-move filled body & Undo', () {
    testWidgets(
      'duplicates yellow circle with +3 mm offset, drags inside filled body, and Ctrl+Z undoes cleanly',
      (tester) async {
        final env = await pumpStudio(tester, language: AppLanguage.en);
        final ctrl = env.ctrl;

        // Switch to Vector mode and draw a filled yellow circle near center.
        ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
        ctrl.setCustomDrawColor(BrotherPalette.byIndex(58)); // Harvest Gold
        final circlePts = buildEllipseRing(-15, -15, 15, 15, segments: 32);
        expect(ctrl.commitVectorShape(circlePts), isTrue);
        await tester.pumpAndSettle();

        expect(ctrl.activeItems.length, 1);
        final origId = ctrl.activeItems.first.id;
        final origBoundsBefore = objectBounds(
          ctrl.visibleTransformedObjects.firstWhere((o) => o.id == origId),
        );

        // Switch to Select (V) and duplicate via Ctrl+D.
        ctrl.setActiveTool(StudioTool.select);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(ctrl.activeItems.length, 2);
        expect(ctrl.selectedObjectIds.length, 1);
        final dupId = ctrl.selectedObjectIds.first;
        expect(dupId, isNot(origId));

        Bounds2D boundsOf(String id) => objectBounds(
              ctrl.visibleTransformedObjects.firstWhere((o) => o.id == id),
            );
        Offset centerOf(Bounds2D b) =>
            Offset((b.minX + b.maxX) * 0.5, (b.minY + b.maxY) * 0.5);

        final origCenterAfterDup = centerOf(boundsOf(origId));
        final dupCenterAfterDup = centerOf(boundsOf(dupId));
        expect(
          dupCenterAfterDup.dx - origCenterAfterDup.dx,
          closeTo(3.0, 0.05),
        );
        expect(
          dupCenterAfterDup.dy - origCenterAfterDup.dy,
          closeTo(3.0, 0.05),
        );

        // Compute the duplicate's exact screen center inside its filled body.
        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        const topRulerH = 22.0;
        const leftRulerW = 26.0;
        final plotOrigin = Offset(
          canvasRect.left + leftRulerW + (canvasRect.width - leftRulerW) * 0.5,
          canvasRect.top + topRulerH + (canvasRect.height - topRulerH) * 0.5,
        );
        // Drag inside the filled body toward bottom-right (+70, +45 px).
        final gesture = await tester.startGesture(plotOrigin + const Offset(6, 6));
        await gesture.moveBy(const Offset(35, 22));
        await tester.pump();
        await gesture.moveBy(const Offset(35, 23));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        final origCenterAfterDrag = centerOf(boundsOf(origId));
        final dupCenterAfterDrag = centerOf(boundsOf(dupId));
        // Duplicate moved significantly right & down relative to original.
        expect(
          dupCenterAfterDrag.dx - origCenterAfterDrag.dx,
          greaterThan(10.0),
        );
        expect(
          dupCenterAfterDrag.dy - origCenterAfterDrag.dy,
          greaterThan(8.0),
        );
        // Original stayed untouched relative to its pre-drag coordinates.
        expect(
          origCenterAfterDrag.dx - origBoundsBefore.minX,
          closeTo(origCenterAfterDup.dx - origBoundsBefore.minX, 0.2),
        );

        // Press Ctrl+Z -> undo reverts the drag cleanly back to +3, +3 mm offset.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        final dupDeltaAfterUndo =
            centerOf(boundsOf(dupId)) - centerOf(boundsOf(origId));
        expect(dupDeltaAfterUndo.dx, closeTo(3.0, 0.1));
        expect(dupDeltaAfterUndo.dy, closeTo(3.0, 0.1));
      },
    );

    test('duplicate clamps offset inward when shape sits near hoop edge', () {
      final ctrl = StudioController(engine: FakeStudioEngine());
      addTearDown(ctrl.dispose);
      // SE600 hoop is 100×100 mm (-50..+50). Place shape touching right/bottom edge.
      final pts = buildRectangleRing(35, 35, 50, 50);
      expect(ctrl.commitVectorShape(pts), isTrue);
      ctrl.duplicateSelectedObjects();
      expect(ctrl.activeItems.length, 2);

      final orig = objectBounds(ctrl.transformedActiveObjects.first);
      final dup = objectBounds(ctrl.transformedActiveObjects.last);
      // Clamped/flipped inward so duplicate stays separated inside hoop edge.
      expect(dup.minX, lessThan(orig.minX));
      expect(dup.minY, lessThan(orig.minY));
    });
  });

  group('Phase 8.5 — Project Tabs, Dirty * & Close/Exit Confirmation', () {
    testWidgets(
      'New Project opens a fresh tab, tracks dirty *, and intercepts closing dirty tab',
      (tester) async {
        var exited = false;
        final env = await pumpStudio(
          tester,
          language: AppLanguage.en,
          onExit: () => exited = true,
        );
        final ctrl1 = env.ctrl;

        // First tab is initially clean (no `*`).
        expect(ctrl1.isDirty, isFalse);
        expect(find.text('Untitled 1 *'), findsNothing);
        expect(find.text('Untitled 1'), findsOneWidget);

        // Draw a shape -> first tab becomes dirty (`*`).
        ctrl1.commitVectorShape(buildRectangleRing(-10, -10, 10, 10));
        await tester.pumpAndSettle();
        expect(ctrl1.isDirty, isTrue);
        expect(find.text('OPEN_STITCH *'), findsOneWidget);

        // Clicking File -> New Project opens a new tab instead of overwriting tab 1.
        await tester.tap(find.byKey(const ValueKey('menu_file')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('menu_file_new')));
        await tester.pumpAndSettle();

        expect(find.text('OPEN_STITCH *'), findsOneWidget);
        expect(find.text('Untitled 2'), findsOneWidget);
        // Tab 1 kept its object intact.
        expect(ctrl1.activeItems.length, 1);

        // Try closing dirty tab 1 -> confirmation dialog appears; Cancel keeps it open.
        await tester.tap(find.byKey(const ValueKey('close_tab_tab_1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('confirm_unsaved_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('confirm_unsaved_cancel')));
        await tester.pumpAndSettle();
        expect(find.text('OPEN_STITCH *'), findsOneWidget);

        // File -> Exit intercepts dirty tab, Cancel aborts exit.
        await tester.tap(find.byKey(const ValueKey('menu_file')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('menu_file_exit')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('confirm_unsaved_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('confirm_unsaved_cancel')));
        await tester.pumpAndSettle();
        expect(exited, isFalse);

        // Closing dirty tab 1 with Don't Save removes it cleanly.
        await tester.tap(find.byKey(const ValueKey('close_tab_tab_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirm_unsaved_dont_save')));
        await tester.pumpAndSettle();
        expect(find.text('OPEN_STITCH *'), findsNothing);
        expect(find.text('Untitled 2'), findsOneWidget);
      },
    );
  });

  group('Phase 8.5 — Auto-Save settings & Crash Recovery', () {
    test('AppSettingsController defaults auto-save ON at 2 min and persists', () async {
      final s1 = AppSettingsController();
      await s1.load();
      expect(s1.autoSaveEnabled, isTrue);
      expect(s1.autoSaveIntervalMin, 2);

      await s1.setAutoSaveIntervalMin(5);
      await s1.setAutoSaveEnabled(false);
      s1.dispose();

      final s2 = AppSettingsController();
      await s2.load();
      expect(s2.autoSaveEnabled, isFalse);
      expect(s2.autoSaveIntervalMin, 5);
      s2.dispose();
    });

    test('FileSystemRecoveryStore saves, loads, and clears atomically', () async {
      final tempDir = Directory.systemTemp.createTempSync('oss_recovery_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final store = FileSystemRecoveryStore(directory: tempDir);
      expect(await store.load(), isNull);

      await store.save(
        RecoveryBundle(
          savedAtIso: '2026-12-31T12:00:00Z',
          tabs: [
            RecoveryTabSnapshot(
              title: 'PATCH',
              fileName: 'patch.ostitch',
              projectJson: _buildSampleProjectJson(label: 'PATCH'),
            ),
          ],
        ),
      );
      final loaded = await store.load();
      expect(loaded, isNotNull);
      expect(loaded!.tabs.length, 1);
      expect(loaded.tabs.first.fileName, 'patch.ostitch');

      await store.clear();
      expect(await store.load(), isNull);
    });

    testWidgets('SettingsScreen toggles auto-save and interval', (tester) async {
      final settings = AppSettingsController(initialLanguage: AppLanguage.en);
      addTearDown(settings.dispose);

      await tester.pumpWidget(
        AppSettingsScope(
          controller: settings,
          child: MaterialApp(
            theme: buildLightTheme(),
            darkTheme: buildDarkTheme(),
            home: Scaffold(body: SettingsScreen(onBack: () {})),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switchFinder = find.byKey(const ValueKey('settings_autosave_switch'));
      expect(switchFinder, findsOneWidget);
      await tester.ensureVisible(switchFinder);
      await tester.pumpAndSettle();

      await tester.tap(find.text('10 min'));
      await tester.pumpAndSettle();
      expect(settings.autoSaveIntervalMin, 10);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();
      expect(settings.autoSaveEnabled, isFalse);
    });

    testWidgets(
      'background auto-save writes dirty tabs and startup Recovery dialog restores or discards',
      (tester) async {
        final store = InMemoryRecoveryStore();
        final env = await pumpStudio(
          tester,
          language: AppLanguage.en,
          recoveryStore: store,
          autoSaveIntervalOverride: const Duration(milliseconds: 50),
        );

        env.ctrl.commitVectorShape(buildRectangleRing(-12, -12, 12, 12));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();

        expect(store.saveCalls, greaterThanOrEqualTo(1));
        final savedBundle = await store.load();
        expect(savedBundle, isNotNull);
        expect(savedBundle!.tabs.length, 1);

        // Simulate restart with pending recovery bundle -> Restore.
        final restoreStore = InMemoryRecoveryStore();
        await restoreStore.save(
          RecoveryBundle(
            savedAtIso: '2026-12-31T12:00:00Z',
            tabs: [
              RecoveryTabSnapshot(
                title: 'RECOVERED_PATCH',
                fileName: 'recovered.ostitch',
                projectJson: _buildSampleProjectJson(label: 'RECOVERED_PATCH'),
              ),
            ],
          ),
        );
        final env2 = await pumpStudio(
          tester,
          studioKey: const ValueKey('studio_restart_restore'),
          language: AppLanguage.en,
          recoveryStore: restoreStore,
        );
        expect(find.byKey(const ValueKey('recovery_dialog')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('recovery_restore_btn')));
        await tester.pumpAndSettle();

        expect(env2.ctrl.activeItems.length, 1);
        expect(env2.ctrl.designLabel, 'RECOVERED_PATCH');
        expect(env2.ctrl.isDirty, isTrue);
        expect(await restoreStore.load(), isNull);

        // Simulate restart with pending recovery bundle -> Discard.
        final discardStore = InMemoryRecoveryStore();
        await discardStore.save(
          RecoveryBundle(
            savedAtIso: '2026-12-31T12:00:00Z',
            tabs: [
              RecoveryTabSnapshot(
                title: 'OLD_PATCH',
                projectJson: _buildSampleProjectJson(label: 'OLD_PATCH'),
              ),
            ],
          ),
        );
        final env3 = await pumpStudio(
          tester,
          studioKey: const ValueKey('studio_restart_discard'),
          language: AppLanguage.en,
          recoveryStore: discardStore,
        );
        expect(find.byKey(const ValueKey('recovery_dialog')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('recovery_discard_btn')));
        await tester.pumpAndSettle();

        expect(env3.ctrl.activeItems, isEmpty);
        expect(await discardStore.load(), isNull);
      },
    );
  });

  group('Phase 8.5 finalization — Auto-Group on Import & Sample', () {
    test('importImageBytes, importSvgText, and loadBuiltInSample share groupId G1', () async {
      final ctrl = StudioController(engine: FakeStudioEngine());
      addTearDown(ctrl.dispose);

      await ctrl.importImageBytes(Uint8List.fromList([1, 2, 3]), fileName: 'logo.png');
      expect(ctrl.activeItems.length, 2);
      expect(ctrl.activeItems.every((i) => i.groupId == 'G1'), isTrue);

      await ctrl.importSvgText('<svg/>', fileName: 'badge.svg');
      expect(ctrl.activeItems.length, 2);
      expect(ctrl.activeItems.every((i) => i.groupId == 'G1'), isTrue);

      await ctrl.loadBuiltInSample();
      expect(ctrl.activeItems.length, 2);
      expect(ctrl.activeItems.every((i) => i.groupId == 'G1'), isTrue);
    });

    testWidgets(
      'dragging any piece of auto-grouped sample moves the entire design together; Ctrl+Shift+G ungroups',
      (tester) async {
        final env = await pumpStudio(tester, language: AppLanguage.en);
        final ctrl = env.ctrl;
        await ctrl.loadBuiltInSample();
        await tester.pumpAndSettle();

        Bounds2D boundsOf(String id) => objectBounds(
              ctrl.visibleTransformedObjects.firstWhere((o) => o.id == id),
            );
        Offset centerOf(Bounds2D b) =>
            Offset((b.minX + b.maxX) * 0.5, (b.minY + b.maxY) * 0.5);

        final id0 = ctrl.activeItems[0].id;
        final id1 = ctrl.activeItems[1].id;
        final c0Start = centerOf(boundsOf(id0));
        final c1Start = centerOf(boundsOf(id1));
        final relStart = c1Start - c0Start;

        // Drag inside shape 0 (left side of sample emblem).
        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        const topRulerH = 22.0;
        const leftRulerW = 26.0;
        final plotOrigin = Offset(
          canvasRect.left + leftRulerW + (canvasRect.width - leftRulerW) * 0.5,
          canvasRect.top + topRulerH + (canvasRect.height - topRulerH) * 0.5,
        );
        final g1 = await tester.startGesture(plotOrigin + const Offset(-70, 0));
        await g1.moveBy(const Offset(40, 20));
        await tester.pump();
        await g1.moveBy(const Offset(40, 20));
        await tester.pump();
        await g1.up();
        await tester.pumpAndSettle();

        // Both pieces moved together, preserving their relative offset.
        expect(ctrl.selectedObjectIds, {id0, id1});
        final relAfterGroupDrag =
            centerOf(boundsOf(id1)) - centerOf(boundsOf(id0));
        expect(relAfterGroupDrag.dx, closeTo(relStart.dx, 0.2));
        expect(relAfterGroupDrag.dy, closeTo(relStart.dy, 0.2));

        // Ungroup via Ctrl+Shift+G.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(ctrl.activeItems.every((i) => i.groupId == null), isTrue);

        // Selecting just shape 0 and translating moves only shape 0.
        ctrl.selectObject(id0);
        final c0BeforeUngroupMove = centerOf(boundsOf(id0));
        final c1BeforeUngroupMove = centerOf(boundsOf(id1));
        ctrl.beginObjectTranslate();
        ctrl.updateObjectTranslate(10.0, 0.0);
        ctrl.endObjectTranslate();
        await tester.pumpAndSettle();

        final delta0 = centerOf(boundsOf(id0)) - c0BeforeUngroupMove;
        final delta1 = centerOf(boundsOf(id1)) - c1BeforeUngroupMove;
        expect((delta0.dx - delta1.dx).abs(), greaterThan(8.0));
      },
    );
  });

  group('Phase 8.5 finalization — Grid Spacing Off / Libre', () {
    for (final lang in AppLanguage.values) {
      testWidgets(
        'TopMenuBar pill and DesktopMenuBar View -> Grid Spacing toggle Off/Libre in ${lang.name.toUpperCase()}',
        (tester) async {
          final s = AppStrings.forLanguage(lang);
          final env = await pumpStudio(tester, language: lang);
          env.settings.setSnapToGrid(true);
          env.settings.setGridSpacingMm(5.0);
          await tester.pumpAndSettle();

          expect(find.text('5mm'), findsOneWidget);
          expect(env.ctrl.snapToGrid, isTrue);

          // Select Off / Libre from TopMenuBar pill.
          await tester.tap(find.byKey(const ValueKey('top_grid_spacing_button')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('top_grid_spacing_off')));
          await tester.pumpAndSettle();

          expect(env.settings.snapToGrid, isFalse);
          expect(env.ctrl.snapToGrid, isFalse);
          expect(find.text(s.gridSpacingOffShort), findsOneWidget);

          // Re-enable to 2 mm from TopMenuBar pill.
          await tester.tap(find.byKey(const ValueKey('top_grid_spacing_button')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('top_grid_spacing_2')));
          await tester.pumpAndSettle();

          expect(env.settings.snapToGrid, isTrue);
          expect(env.settings.gridSpacingMm, 2.0);
          expect(env.ctrl.snapToGrid, isTrue);
          expect(env.ctrl.gridSpacingMm, 2.0);
          expect(find.text('2mm'), findsOneWidget);

          // Select Off / Libre from DesktopMenuBar -> View -> Grid Spacing.
          await tester.tap(find.byKey(const ValueKey('menu_view')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('menu_view_grid_spacing')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('menu_grid_spacing_off')));
          await tester.pumpAndSettle();

          expect(env.settings.snapToGrid, isFalse);
          expect(env.ctrl.snapToGrid, isFalse);
          expect(find.text(s.gridSpacingOffShort), findsOneWidget);
        },
      );
    }
  });

  group('Phase 8.5 finalization — Exact Drag-Start Origin Snap on Canvas', () {
    testWidgets(
      'nudging a shape away and dragging back within tolerance snaps to exact origin',
      (tester) async {
        final env = await pumpStudio(tester, language: AppLanguage.en);
        final ctrl = env.ctrl;
        ctrl.setSmartGuidesEnabled(true);
        ctrl.setSnapToGrid(false);

        // Place an off-center rectangle so hoop center (0,0) does not interfere.
        ctrl.commitVectorShape(buildRectangleRing(10, 10, 30, 30));
        // Add a second anchor shape so the design center stays away from origin.
        ctrl.commitVectorShape(buildRectangleRing(-35, -35, -20, -20));
        await tester.pumpAndSettle();

        final shapeId = ctrl.activeItems.first.id;
        ctrl.selectObject(shapeId);
        await tester.pumpAndSettle();

        Bounds2D boundsOf(String id) => objectBounds(
              ctrl.visibleTransformedObjects.firstWhere((o) => o.id == id),
            );
        final origBounds = boundsOf(shapeId);
        final origCx = (origBounds.minX + origBounds.maxX) * 0.5;
        final origCy = (origBounds.minY + origBounds.maxY) * 0.5;

        // Compute screen position of shapeId center using activeBounds offset.
        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        const topRulerH = 22.0;
        const leftRulerW = 26.0;
        final plotW = canvasRect.width - leftRulerW;
        final plotH = canvasRect.height - topRulerH;
        final plotCenter = Offset(
          canvasRect.left + leftRulerW + plotW * 0.5,
          canvasRect.top + topRulerH + plotH * 0.5,
        );
        final pxPerMm = (plotW / 120.0).clamp(0.5, 40.0) <
                (plotH / 120.0).clamp(0.5, 40.0)
            ? (plotW / 120.0).clamp(0.5, 40.0)
            : (plotH / 120.0).clamp(0.5, 40.0);
        final designCx = (ctrl.activeBounds.minX + ctrl.activeBounds.maxX) * 0.5;
        final designCy = (ctrl.activeBounds.minY + ctrl.activeBounds.maxY) * 0.5;
        final startScreen = plotCenter +
            Offset(
              (origCx - designCx + ctrl.offsetXMm) * pxPerMm,
              (origCy - designCy + ctrl.offsetYMm) * pxPerMm,
            );

        // Nudge away by +60 px, then drag back to within +3 px (< 7 px snap tolerance).
        final g = await tester.startGesture(startScreen);
        await g.moveBy(const Offset(60, 0));
        await tester.pump();
        await g.moveBy(const Offset(-57, 2));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();

        final afterBounds = boundsOf(shapeId);
        final otherBounds = boundsOf(ctrl.activeItems.last.id);
        final afterCx = (afterBounds.minX + afterBounds.maxX) * 0.5;
        final afterCy = (afterBounds.minY + afterBounds.maxY) * 0.5;
        final origOther =
            Offset((otherBounds.minX + otherBounds.maxX) * 0.5, (otherBounds.minY + otherBounds.maxY) * 0.5);
        // Verify shapeId snapped right back to its exact original coordinates relative to sibling!
        expect(afterCx - origOther.dx, closeTo(origCx - origOther.dx, 0.05));
        expect(afterCy - origOther.dy, closeTo(origCy - origOther.dy, 0.05));
      },
    );
  });

  group('Phase 8.5 finalization — Open Recent deduplication (1 per project)', () {
    test('deduplicates strictly to 1 entry per project across 5 projects auto-saving multiple rounds', () async {
      final s1 = AppSettingsController();
      await s1.load();

      // Simulate 5 open projects auto-saving 3 rounds each (15 total calls).
      for (var round = 1; round <= 3; round++) {
        for (var p = 1; p <= 5; p++) {
          await s1.recordRecentProject(
            RecentProjectEntry(
              projectKey: 'proj_$p',
              title: 'Design $p',
              fileName: 'design_$p.ostitch',
              autoSaveSnapshotId: 'snap_r${round}_p$p',
              updatedAtIso: '2026-12-31T12:0$round:0$p.000Z',
              isAutoSave: true,
            ),
          );
        }
      }
      expect(s1.recentProjects.length, 5);
      // Most recent entry is Design 5 from round 3.
      expect(s1.recentProjects.first.projectKey, 'proj_5');
      expect(s1.recentProjects.first.autoSaveSnapshotId, 'snap_r3_p5');

      // Saving project 3 replaces its auto-save entry with 1 saved entry.
      await s1.recordRecentProject(
        const RecentProjectEntry(
          projectKey: 'path:c:/designs/design_3.ostitch',
          title: 'design_3.ostitch',
          fileName: 'design_3.ostitch',
          filePath: 'C:\\Designs\\design_3.ostitch',
          updatedAtIso: '2026-12-31T12:10:00.000Z',
          isAutoSave: false,
        ),
        replaceProjectKey: 'proj_3',
      );
      expect(s1.recentProjects.length, 5);
      expect(s1.recentProjects.first.isAutoSave, isFalse);
      expect(s1.recentProjects.first.title, 'design_3.ostitch');
      s1.dispose();

      // Persistence check after simulated restart.
      final s2 = AppSettingsController();
      await s2.load();
      expect(s2.recentProjects.length, 5);
      expect(s2.recentProjects.first.title, 'design_3.ostitch');

      await s2.clearRecentProjects();
      expect(s2.recentProjects, isEmpty);
      s2.dispose();

      final s3 = AppSettingsController();
      await s3.load();
      expect(s3.recentProjects, isEmpty);
      s3.dispose();
    });

    testWidgets(
      'File -> Open Recent shows Auto-Save badge, opens in new tab or focuses existing tab, and clears',
      (tester) async {
        final store = InMemoryRecoveryStore();
        final created = await store.saveHistorySnapshots(
          [
            RecoveryTabSnapshot(
              projectKey: 'proj_hist_1',
              title: 'SavedPatch',
              fileName: 'saved_patch.ostitch',
              projectJson: _buildSampleProjectJson(label: 'SAVED_PATCH'),
            ),
          ],
          savedAtIso: '2026-12-31T12:00:00.000Z',
          maxPerProject: 3,
        );
        final snapEntry = created.first;

        final env = await pumpStudio(
          tester,
          language: AppLanguage.en,
          recoveryStore: store,
        );
        await env.settings.recordRecentProject(
          RecentProjectEntry(
            projectKey: snapEntry.projectKey,
            title: snapEntry.title,
            fileName: snapEntry.fileName,
            autoSaveSnapshotId: snapEntry.id,
            autoSaveFilePath: snapEntry.storagePath,
            updatedAtIso: snapEntry.savedAtIso,
            isAutoSave: true,
          ),
        );
        await tester.pumpAndSettle();

        // Put an item in tab 1 so opening recent creates a NEW tab.
        env.ctrl.commitVectorShape(buildRectangleRing(-10, -10, 10, 10));
        await tester.pumpAndSettle();

        // Open File -> Open Recent.
        await tester.tap(find.byKey(const ValueKey('menu_file')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('menu_file_open_recent')));
        await tester.pumpAndSettle();

        expect(find.textContaining('Auto-Save'), findsWidgets);
        await tester.tap(find.byKey(const ValueKey('menu_recent_0')));
        await tester.pumpAndSettle();

        expect(find.textContaining('saved_patch.ostitch'), findsOneWidget);

        // Open File -> Open Recent -> Clear Recent.
        await tester.tap(find.byKey(const ValueKey('menu_file')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('menu_file_open_recent')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('menu_recent_clear')));
        await tester.pumpAndSettle();
        expect(env.settings.recentProjects, isEmpty);
      },
    );
  });

  group('Phase 8.5 finalization — Expanded Auto-Save Settings, Pruning & Custom Folder', () {
    test('AppSettingsController persists maxAutoSavesPerProject (default 3) and customAutoSaveDir', () async {
      final s1 = AppSettingsController();
      await s1.load();
      expect(s1.maxAutoSavesPerProject, 3);
      expect(s1.customAutoSaveDir, isNull);

      await s1.setMaxAutoSavesPerProject(5);
      await s1.setCustomAutoSaveDir('D:\\Backups\\OpenStitch');
      s1.dispose();

      final s2 = AppSettingsController();
      await s2.load();
      expect(s2.maxAutoSavesPerProject, 5);
      expect(s2.customAutoSaveDir, 'D:\\Backups\\OpenStitch');

      await s2.setCustomAutoSaveDir(null);
      s2.dispose();

      final s3 = AppSettingsController();
      await s3.load();
      expect(s3.customAutoSaveDir, isNull);
      s3.dispose();
    });

    test('FileSystemRecoveryStore prunes older snapshots per project and falls back when custom dir invalid', () async {
      final tempDir = Directory.systemTemp.createTempSync('oss_hist_prune_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final store = FileSystemRecoveryStore(directory: tempDir);
      // Save 5 snapshots for proj_A and 2 for proj_B with maxPerProject = 3.
      for (var i = 1; i <= 5; i++) {
        await store.saveHistorySnapshots(
          [
            RecoveryTabSnapshot(
              projectKey: 'proj_A',
              title: 'Alpha',
              projectJson: _buildSampleProjectJson(label: 'ALPHA_$i'),
            ),
          ],
          savedAtIso: '2026-12-31T12:0$i:00.000Z',
          maxPerProject: 3,
        );
      }
      for (var i = 1; i <= 2; i++) {
        await store.saveHistorySnapshots(
          [
            RecoveryTabSnapshot(
              projectKey: 'proj_B',
              title: 'Beta',
              projectJson: _buildSampleProjectJson(label: 'BETA_$i'),
            ),
          ],
          savedAtIso: '2026-12-31T12:1$i:00.000Z',
          maxPerProject: 3,
        );
      }

      final after = await store.listHistory();
      final projA = after.where((e) => e.projectKey == 'proj_A').toList();
      final projB = after.where((e) => e.projectKey == 'proj_B').toList();
      expect(projA.length, 3);
      expect(projB.length, 2);
      // Oldest 2 files for proj_A were deleted on disk.
      expect(
        tempDir.listSync().whereType<File>().where((f) => f.path.endsWith('.ostitch')).length,
        5,
      );

      // Lowering maxPerProject to 1 prunes immediately.
      await store.pruneHistory(maxPerProject: 1);
      final pruned = await store.listHistory();
      expect(pruned.length, 2);
      expect(pruned.where((e) => e.projectKey == 'proj_A').length, 1);
      expect(pruned.where((e) => e.projectKey == 'proj_B').length, 1);

      // Invalid custom path without override falls back cleanly to default.
      final defaultStore = FileSystemRecoveryStore();
      defaultStore.setCustomDirectoryPath('Z:\\__nonexistent_invalid__\\/\x00bad');
      final resolved = await defaultStore.resolveStorageDirectoryPath();
      expect(resolved, defaultStore.defaultStorageDirectoryPath());
    });

    testWidgets(
      'SettingsScreen displays Auto-Save History, Max per Project, Custom Folder & Reset with zero overflow',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final store = InMemoryRecoveryStore(
          supportsFileSystemFolder: true,
          defaultDir: 'C:\\Default\\Recovery',
        );
        final created = await store.saveHistorySnapshots(
          [
            RecoveryTabSnapshot(
              projectKey: 'proj_ui_1',
              title: 'FloralCrest',
              fileName: 'floral.ostitch',
              projectJson: _buildSampleProjectJson(label: 'FLORAL'),
            ),
          ],
          savedAtIso: '2026-12-31T12:00:00.000Z',
          maxPerProject: 3,
        );
        AutoSaveHistoryEntry? restored;

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
        addTearDown(settings.dispose);

        await tester.pumpWidget(
          AppSettingsScope(
            controller: settings,
            child: ListenableBuilder(
              listenable: settings,
              builder: (_, _) => MaterialApp(
                theme: buildLightTheme(),
                darkTheme: buildDarkTheme(),
                home: Scaffold(
                  body: SettingsScreen(
                    onBack: () {},
                    recoveryStore: store,
                    onPickAutoSaveDirectory: () async => 'D:\\MyAutoSaves',
                    onRestoreAutoSave: (entry) async {
                      restored = entry;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Max per project selector -> switch from 3 to 5.
        final maxBtn = find.descendant(
          of: find.byKey(const ValueKey('settings_autosave_max_per_project')),
          matching: find.text('5'),
        );
        await tester.ensureVisible(maxBtn);
        await tester.tap(maxBtn);
        await tester.pumpAndSettle();
        expect(settings.maxAutoSavesPerProject, 5);

        // Change folder -> updates path and badge.
        final changeBtn =
            find.byKey(const ValueKey('settings_autosave_change_folder'));
        await tester.ensureVisible(changeBtn);
        await tester.tap(changeBtn);
        await tester.pumpAndSettle();
        expect(settings.customAutoSaveDir, 'D:\\MyAutoSaves');
        expect(find.text('D:\\MyAutoSaves'), findsOneWidget);

        // Open folder button works.
        final openBtn =
            find.byKey(const ValueKey('settings_autosave_open_folder'));
        await tester.ensureVisible(openBtn);
        await tester.tap(openBtn);
        await tester.pumpAndSettle();
        expect(store.openFolderCalls, 1);

        // History list displays snapshot & restores.
        expect(find.text('FloralCrest'), findsOneWidget);
        final restoreBtn =
            find.byKey(ValueKey('autosave_restore_${created.first.id}'));
        await tester.ensureVisible(restoreBtn);
        await tester.tap(restoreBtn);
        await tester.pumpAndSettle();
        expect(restored?.id, created.first.id);

        // Delete snapshot removes it from history.
        final deleteBtn =
            find.byKey(ValueKey('autosave_delete_${created.first.id}'));
        await tester.ensureVisible(deleteBtn);
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expect(find.text('FloralCrest'), findsNothing);

        // Reset to Default clears custom folder.
        final resetBtn =
            find.byKey(const ValueKey('settings_autosave_reset_folder'));
        await tester.ensureVisible(resetBtn);
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();
        expect(settings.customAutoSaveDir, isNull);
        expect(find.text('C:\\Default\\Recovery'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
