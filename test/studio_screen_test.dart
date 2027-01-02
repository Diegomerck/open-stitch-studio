import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/src/rust/geom/boolean.dart' as rust_bool;
import 'package:open_stitch_studio/src/rust/model/element.dart' as rust;
import 'package:open_stitch_studio/src/rust/model/geometry.dart' as rust;
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_engine.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_canvas.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

String? _findCoreLibraryPath() {
  final candidates = <String>[
    if (Platform.isWindows) ...[
      'rust/open_stitch_core/target/debug/open_stitch_core.dll',
      'rust/open_stitch_core/target/release/open_stitch_core.dll',
    ] else if (Platform.isMacOS) ...[
      'rust/open_stitch_core/target/debug/libopen_stitch_core.dylib',
      'rust/open_stitch_core/target/release/libopen_stitch_core.dylib',
    ] else ...[
      'rust/open_stitch_core/target/debug/libopen_stitch_core.so',
      'rust/open_stitch_core/target/release/libopen_stitch_core.so',
    ],
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('StudioScreen layout & localization', () {
    for (final size in const [Size(1280, 800), Size(1400, 900)]) {
      for (final lang in const [AppLanguage.es, AppLanguage.en]) {
        testWidgets(
          'renders cleanly at ${size.width.toInt()}x${size.height.toInt()} in ${lang.name.toUpperCase()}',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final settings = AppSettingsController(initialLanguage: lang);
            addTearDown(settings.dispose);
            final engine = FakeStudioEngine();

            await tester.pumpWidget(
              OpenStitchStudioApp(controller: settings, engine: engine),
            );
            await tester.pumpAndSettle();

            final s = AppStrings.forLanguage(lang);
            expect(find.text(s.canvasEmptyTitle), findsOneWidget);
            expect(find.textContaining(s.sequenceHeader), findsOneWidget);
            expect(find.text(s.propertiesHeader), findsOneWidget);
            expect(find.text(s.stitchSummaryHeader), findsOneWidget);
            expect(find.textContaining('Brother SE600'), findsWidgets);

            // Switch to Vector mode to confirm vtracer global controls appear.
            await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
            await tester.pumpAndSettle();
            expect(find.text(s.globalTraceHeader), findsOneWidget);
            expect(find.textContaining(s.vectorLayersHeader), findsOneWidget);

            // Switch back to Stitch mode, load sample, and inspect populated UI.
            await tester.tap(find.byKey(const ValueKey('mode_toggle_stitch')));
            await tester.pumpAndSettle();
            await tester.tap(find.text(s.trySampleEmblem));
            await tester.pumpAndSettle();
            expect(find.text('#58 Harvest Gold'), findsOneWidget);
            expect(find.text('#20 Black'), findsOneWidget);
            expect(find.text(s.statusHoopOk), findsOneWidget);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('StudioScreen interactions', () {
    testWidgets(
      'supports tool switching, sequence reorder, autoroute, undo/redo',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.es);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();

        await tester.pumpWidget(
          OpenStitchStudioApp(controller: settings, engine: engine),
        );
        await tester.pumpAndSettle();

        // Activate interactive Satin Column tool (S) and verify HUD appears.
        await tester.tap(
          find.byTooltip(
            'Columna Satín (S): haz clic para trazar el recorrido de una columna Satín (Enter / doble clic para terminar, Esc para cancelar).',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Clic para agregar puntos'), findsOneWidget);

        // Escape returns to Select tool so the empty state button is shown.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        // Load sample emblem.
        await tester.tap(find.text('Probar emblema de muestra'));
        await tester.pumpAndSettle();
        expect(engine.traceCalls, 1);

        // Trigger autorouteObjectOrder from sequence header.
        await tester.tap(
          find.byTooltip(
            'Auto-ordenar secuencia (autoroute MST): minimiza saltos y cortes (Salto / Corte) entre objetos.',
          ),
        );
        await tester.pumpAndSettle();
        expect(engine.autorouteCalls, 1);

        // Select first object and verify stitch type options in Inspector.
        await tester.tap(find.text('#20 Black'));
        await tester.pumpAndSettle();
        expect(find.text('Tatami / Relleno'), findsOneWidget);
        expect(find.text('Satín / Plumetis'), findsOneWidget);
        expect(find.text('Pespunte / Puntada corrida'), findsOneWidget);

        // Switch to Satin and confirm Satin controls appear.
        await tester.tap(find.text('Satín / Plumetis'));
        await tester.pumpAndSettle();
        expect(find.text('Método Satín / Plumetis'), findsOneWidget);
        expect(find.text('Refuerzo central'), findsOneWidget);

        // Switch to Running Stitch and confirm Running controls appear.
        await tester.tap(find.text('Pespunte / Puntada corrida'));
        await tester.pumpAndSettle();
        expect(find.text('Largo de pespunte'), findsOneWidget);

        // Undo reverts stitch type change cleanly.
        await tester.tap(find.byTooltip('Deshacer (Ctrl+Z)'));
        await tester.pumpAndSettle();
        expect(find.text('Método Satín / Plumetis'), findsOneWidget);

        // Redo re-applies Running Stitch.
        await tester.tap(find.byTooltip('Rehacer (Ctrl+Y / Ctrl+Shift+Z)'));
        await tester.pumpAndSettle();
        expect(find.text('Largo de pespunte'), findsOneWidget);

        // Keyboard tool shortcut (H -> Pan).
        await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
        await tester.pumpAndSettle();

        // Hide object via eye icon and restore visibility.
        await tester.tap(find.byTooltip('Ocultar objeto').first);
        await tester.pumpAndSettle();
        expect(find.byTooltip('Mostrar objeto'), findsOneWidget);

        // Verify hover cursor updates & zoom transform run cleanly with cached ui.Image.
        final canvasCenter = tester.getCenter(find.byType(StudioCanvas));
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        addTearDown(gesture.removePointer);
        await gesture.addPointer(location: canvasCenter);
        await gesture.moveTo(canvasCenter + const Offset(40, -25));
        await tester.pump();
        expect(find.textContaining('X:'), findsOneWidget);
        await tester.tap(find.byTooltip('Acercar').first);
        await tester.pumpAndSettle();
        expect(find.text('125%'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'document sizing respects aspect lock and triggers hoop overflow badge',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.es);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();
        final studioCtrl = StudioController(engine: engine);
        addTearDown(studioCtrl.dispose);

        await tester.pumpWidget(
          AppSettingsScope(
            controller: settings,
            child: MaterialApp(
              theme: buildLightTheme(),
              darkTheme: buildDarkTheme(),
              home: StudioScreenHost(controller: studioCtrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await studioCtrl.loadBuiltInSample();
        await tester.pumpAndSettle();
        expect(studioCtrl.exceedsHoop, isFalse);

        // Resize to exceed Brother SE600 100×100 mm hoop.
        studioCtrl.setPhysicalSize(widthMm: 140.0);
        await tester.pumpAndSettle();
        expect(studioCtrl.exceedsHoop, isTrue);
        expect(studioCtrl.targetHeightMm, closeTo(140.0 * (40.0 / 65.0), 0.2));

        // Unlock aspect ratio and adjust height independently.
        studioCtrl.setLockAspectRatio(false);
        studioCtrl.setPhysicalSize(heightMm: 120.0);
        await tester.pumpAndSettle();
        expect(studioCtrl.targetWidthMm, closeTo(140.0, 0.1));
        expect(studioCtrl.targetHeightMm, closeTo(120.0, 0.1));

        // Rotation & drag offset + Center in Hoop.
        studioCtrl.setRotationDeg(90.0, immediate: true);
        studioCtrl.updateDragOffset(12.0, -8.0);
        await tester.pumpAndSettle();
        expect(studioCtrl.offsetXMm, closeTo(12.0, 0.01));
        studioCtrl.centerInHoop();
        await tester.pumpAndSettle();
        expect(studioCtrl.offsetXMm, 0.0);
        expect(studioCtrl.offsetYMm, 0.0);

        // Export PES via controller.
        final bytes = await studioCtrl.exportPesBytes();
        expect(ascii.decode(bytes.sublist(0, 8)), '#PES0001');
        expect(engine.exportCalls, 1);

        // Switch single object stitch type via controller.
        final firstId = studioCtrl.activeItems.first.id;
        studioCtrl.updateObjectStitchType(firstId, rust.StitchType.satinColumn);
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.stitchType,
          rust.StitchType.satinColumn,
        );
      },
    );

    testWidgets(
      'supports interactive manual drawing (R/S/F) with Enter, double-click, Backspace, Esc, and Undo/Redo',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.es);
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

        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        final origin = canvasRect.center;

        // 1. Running Stitch (R): click 3 points, Backspace pops 1, Enter commits 2-pt open path.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeTool, StudioTool.drawRunning);
        await tester.tapAt(origin + const Offset(-80, -40));
        await tester.pump();
        await tester.tapAt(origin + const Offset(0, -40));
        await tester.pump();
        await tester.tapAt(origin + const Offset(60, 0));
        await tester.pump();
        expect(studioCtrl.draftPoints.length, 3);
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.pump();
        expect(studioCtrl.draftPoints.length, 2);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 1);
        expect(
          studioCtrl.activeItems.first.stitchType,
          rust.StitchType.runningStitch,
        );
        expect(studioCtrl.activeItems.first.baseObject.polygons.first.areaMm2, lessThan(0));

        // 2. Satin Column (S): click 2 points and Esc cancels draft cleanly.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.pumpAndSettle();
        await tester.tapAt(origin + const Offset(-60, 40));
        await tester.pump();
        await tester.tapAt(origin + const Offset(60, 40));
        await tester.pump();
        expect(studioCtrl.draftPoints.length, 2);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(studioCtrl.draftPoints, isEmpty);
        expect(studioCtrl.activeItems.length, 1);

        // Draw Satin Column again and commit with Enter.
        await tester.tapAt(origin + const Offset(-60, 50));
        await tester.pump();
        await tester.tapAt(origin + const Offset(60, 50));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 2);
        expect(
          studioCtrl.activeItems.last.stitchType,
          rust.StitchType.satinColumn,
        );

        // 3. Tatami Fill (F): draw triangle and finish via Enter.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pumpAndSettle();
        await tester.tapAt(origin + const Offset(-40, -10));
        await tester.pump();
        await tester.tapAt(origin + const Offset(40, -10));
        await tester.pump();
        await tester.tapAt(origin + const Offset(0, 30));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 3);
        expect(
          studioCtrl.activeItems.last.stitchType,
          rust.StitchType.tatamiFill,
        );
        expect(
          studioCtrl.activeItems.last.baseObject.polygons.first.areaMm2,
          greaterThan(0),
        );

        // 4. Undo / Redo reverts and restores manual drawing.
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 2);
        await studioCtrl.redo();
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 3);

        // 5. Commit via double-click on canvas.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
        await tester.pumpAndSettle();
        await tester.tapAt(origin + const Offset(-90, 90));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(origin + const Offset(20, 90));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(origin + const Offset(20, 90));
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 4);
      },
    );

    testWidgets(
      'Node Edit (N) drags vertex live, regenerates stitches, and supports Undo',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.es);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();
        final studioCtrl = StudioController(engine: engine);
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

        // Draw a square via Tatami tool so we know exact vertex screen positions.
        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        final origin = canvasRect.center;
        final v0 = origin + const Offset(-60, -60);
        final v1 = origin + const Offset(60, -60);
        final v2 = origin + const Offset(60, 60);
        final v3 = origin + const Offset(-60, 60);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pumpAndSettle();
        await tester.tapAt(v0);
        await tester.pump();
        await tester.tapAt(v1);
        await tester.pump();
        await tester.tapAt(v2);
        await tester.pump();
        await tester.tapAt(v3);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        final origPt =
            studioCtrl.activeItems.first.baseObject.polygons.first.outer.first;
        final genBefore = engine.generateCalls;

        // Switch to Node Edit (N) and drag vertex 0 down-right by (30, 30) px.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeTool, StudioTool.nodeEdit);

        final dragGesture = await tester.startGesture(v0);
        await dragGesture.moveBy(const Offset(30, 30));
        await tester.pump();
        await dragGesture.up();
        await tester.pumpAndSettle();

        final movedPt =
            studioCtrl.activeItems.first.baseObject.polygons.first.outer.first;
        expect((movedPt.x - origPt.x).abs(), greaterThan(1.0));
        expect((movedPt.y - origPt.y).abs(), greaterThan(1.0));
        expect(engine.generateCalls, greaterThan(genBefore));

        // Undo reverts vertex position cleanly.
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        final revertedPt =
            studioCtrl.activeItems.first.baseObject.polygons.first.outer.first;
        expect(revertedPt.x, closeTo(origPt.x, 0.01));
        expect(revertedPt.y, closeTo(origPt.y, 0.01));
      },
    );

    testWidgets(
      'Node Edit (N) deletes selected vertices with min-count guards, Undo, Ctrl+Shift+Z Redo, and right-click context menu',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();
        final studioCtrl = StudioController(engine: engine);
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

        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        final origin = canvasRect.center;
        final v0 = origin + const Offset(-60, -60);
        final v1 = origin + const Offset(60, -60);
        final v2 = origin + const Offset(60, 60);
        final v3 = origin + const Offset(-60, 60);

        // Draw a 4-vertex closed Tatami square.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pumpAndSettle();
        await tester.tapAt(v0);
        await tester.pump();
        await tester.tapAt(v1);
        await tester.pump();
        await tester.tapAt(v2);
        await tester.pump();
        await tester.tapAt(v3);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        final objId = studioCtrl.activeItems.first.id;
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          4,
        );

        // Enter Node Edit (N), click vertex 0 to select it, then press Delete.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.pumpAndSettle();
        await tester.tapAt(v0);
        await tester.pumpAndSettle();
        expect(studioCtrl.selectedNodeHandle, isNotNull);
        expect(studioCtrl.selectedNodeHandle!.objectId, objId);

        final genBefore = engine.generateCalls;
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pumpAndSettle();

        // Only 1 vertex deleted — object remains alive with 3 vertices.
        expect(studioCtrl.activeItems.length, 1);
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          3,
        );
        expect(engine.generateCalls, greaterThan(genBefore));

        // Guard: closed ring at 3 vertices cannot delete another vertex.
        final triRef = NodeHandleRef(
          objectId: objId,
          target: NodeHandleTarget.outer,
          pointIndex: 0,
        );
        expect(studioCtrl.canDeleteNodeVertex(triRef), isFalse);
        studioCtrl.selectNodeHandle(triRef);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 1);
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          3,
        );

        // Ctrl+Z undoes vertex deletion (3 -> 4), Ctrl+Shift+Z redoes (4 -> 3).
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          4,
        );

        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          3,
        );

        // Undo back to 4 vertices, then delete via right-click context menu.
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          4,
        );
        final rcGesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        addTearDown(rcGesture.removePointer);
        await rcGesture.down(v0);
        await rcGesture.up();
        await tester.pumpAndSettle();
        expect(find.text('Delete node (Del)'), findsOneWidget);
        await tester.tap(find.text('Delete node (Del)'));
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          3,
        );

        // Verify hole & satin rail vertex deletion guards via a custom engine doc.
        // Also test open path (Running Stitch, min = 2 vertices).
        await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
        await tester.pumpAndSettle();
        await tester.tapAt(origin + const Offset(-80, 90));
        await tester.pump();
        await tester.tapAt(origin + const Offset(0, 90));
        await tester.pump();
        await tester.tapAt(origin + const Offset(80, 90));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        final openId = studioCtrl.activeItems.last.id;
        expect(
          studioCtrl.activeItems.last.baseObject.polygons.first.outer.length,
          3,
        );
        expect(
          studioCtrl.deleteNodeVertex(
            NodeHandleRef(
              objectId: openId,
              target: NodeHandleTarget.outer,
              pointIndex: 1,
            ),
          ),
          isTrue,
        );
        expect(
          studioCtrl.activeItems.last.baseObject.polygons.first.outer.length,
          2,
        );
        expect(
          studioCtrl.canDeleteNodeVertex(
            NodeHandleRef(
              objectId: openId,
              target: NodeHandleTarget.outer,
              pointIndex: 0,
            ),
          ),
          isFalse,
        );
      },
    );

    testWidgets(
      'Right-click drag pans canvas from any tool without editing selection or draft',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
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

        final origin = tester.getCenter(find.byType(StudioCanvas));
        // Switch to Running Stitch draw tool and verify right-click drag pans without adding points.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
        await tester.pumpAndSettle();

        final panGesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        addTearDown(panGesture.removePointer);
        await panGesture.down(origin);
        await panGesture.moveBy(const Offset(50, 30));
        await panGesture.moveBy(const Offset(25, 10));
        await panGesture.up();
        await tester.pumpAndSettle();

        expect(studioCtrl.draftPoints, isEmpty);
        expect(studioCtrl.activeTool, StudioTool.drawRunning);
        expect(find.byType(StudioCanvas), findsOneWidget);

        // Also ensure Ctrl+Z / Ctrl+Shift+Z / Delete do not fire while a TextField has focus.
        await studioCtrl.loadBuiltInSample();
        await tester.pumpAndSettle();
        final firstId = studioCtrl.activeItems.first.id;
        studioCtrl.updateObjectStitchType(firstId, rust.StitchType.satinColumn);
        await tester.pumpAndSettle();
        expect(studioCtrl.canUndo, isTrue);
        final itemCountBefore = studioCtrl.activeItems.length;
        final inspectorScroll = find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first;
        final labelField = find.widgetWithText(
          TextField,
          'Design Label (LA:)',
        );
        await tester.scrollUntilVisible(
          labelField,
          200,
          scrollable: inspectorScroll,
        );
        await tester.tap(labelField);
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.delete);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, itemCountBefore);
        expect(
          studioCtrl.activeItems.first.stitchType,
          rust.StitchType.satinColumn,
        );
      },
    );

    for (final size in const [Size(1280, 800), Size(1400, 900)]) {
      for (final lang in const [AppLanguage.es, AppLanguage.en]) {
        testWidgets(
          'SimulatorBar renders cleanly at ${size.width.toInt()}x${size.height.toInt()} in ${lang.name.toUpperCase()} and scrubs/plays',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final settings = AppSettingsController(initialLanguage: lang);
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

            final s = AppStrings.forLanguage(lang);
            await studioCtrl.loadBuiltInSample();
            await tester.pumpAndSettle();

            // Open Simulator bar from TopMenuBar.
            await tester.tap(find.text(s.simulator));
            await tester.pumpAndSettle();
            expect(studioCtrl.simulatorVisible, isTrue);

            final total = studioCtrl.simulatorTimeline.totalStitches;
            expect(total, greaterThan(10));
            expect(find.text(s.simulatorStitchCounter(total, total)), findsOneWidget);
            expect(find.byKey(const ValueKey('simulator_timeline_slider')), findsOneWidget);
            expect(find.byKey(const ValueKey('simulator_speed_slider')), findsOneWidget);

            // Scrub timeline to stitch 5 (inside first block).
            studioCtrl.setSimulatorStitchIndex(5, pausePlayback: true);
            await tester.pump();
            expect(find.text(s.simulatorStitchCounter(5, total)), findsOneWidget);
            expect(find.text('#58 Harvest Gold'), findsWidgets);

            // Play forward at high speed across several frames, then pause.
            studioCtrl.setSimulatorSpeed(50.0);
            studioCtrl.setSimulatorPlaying(true);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
            await tester.pump(const Duration(milliseconds: 50));
            expect(studioCtrl.simulatorStitchIndex, greaterThan(5));
            studioCtrl.setSimulatorPlaying(false);
            await tester.pumpAndSettle();

            // Close Simulator bar cleanly.
            await tester.tap(find.byTooltip(s.simulatorCloseTooltip));
            await tester.pumpAndSettle();
            expect(studioCtrl.simulatorVisible, isFalse);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('Real RustStudioEngine end-to-end', () {
    final libPath = _findCoreLibraryPath();

    test(
      'StudioController traces sample PNG, generates stitches, autoroutes, and exports #PES0001 via open_stitch_core',
      skip: libPath == null ? 'open_stitch_core native library not built' : false,
      () async {
        final ctrl = StudioController(engine: const RustStudioEngine());
        addTearDown(ctrl.dispose);

        await ctrl.loadBuiltInSample();
        expect(ctrl.lastError, isNull);
        expect(ctrl.activeItems, isNotEmpty);
        expect(ctrl.stitchPlan, isNotNull);
        expect(ctrl.stitchPlan!.totalStitches, greaterThan(100));
        expect(ctrl.exceedsHoop, isFalse);

        await ctrl.autorouteSequence();
        expect(ctrl.lastError, isNull);

        final pes = await ctrl.exportPesBytes();
        expect(ascii.decode(pes.sublist(0, 8)), '#PES0001');
        final bd = ByteData.sublistView(pes);
        final pecOffset = bd.getUint32(8, Endian.little);
        expect(ascii.decode(pes.sublist(pecOffset, pecOffset + 3)), 'LA:');

        // Manually draw open Running, open Satin, and closed Tatami paths and export.
        ctrl.resetDocument();
        ctrl.setActiveTool(StudioTool.drawRunning);
        ctrl.addDraftPoint(const rust.Point2D(x: -20, y: -10));
        ctrl.addDraftPoint(const rust.Point2D(x: 0, y: -10));
        ctrl.addDraftPoint(const rust.Point2D(x: 20, y: 0));
        expect(ctrl.commitDraft(), isTrue);

        ctrl.setActiveTool(StudioTool.drawSatin);
        ctrl.addDraftPoint(const rust.Point2D(x: -20, y: 10));
        ctrl.addDraftPoint(const rust.Point2D(x: 20, y: 10));
        expect(ctrl.commitDraft(), isTrue);

        ctrl.setActiveTool(StudioTool.drawTatami);
        ctrl.addDraftPoint(const rust.Point2D(x: -10, y: -25));
        ctrl.addDraftPoint(const rust.Point2D(x: 10, y: -25));
        ctrl.addDraftPoint(const rust.Point2D(x: 10, y: -15));
        ctrl.addDraftPoint(const rust.Point2D(x: -10, y: -15));
        expect(ctrl.commitDraft(), isTrue);

        await ctrl.regenerateStitches(immediate: true);
        expect(ctrl.lastError, isNull);
        expect(ctrl.stitchPlan!.totalStitches, greaterThan(100));
        final manualPes = await ctrl.exportPesBytes();
        expect(ascii.decode(manualPes.sublist(0, 8)), '#PES0001');

        // Verify .DST and .JEF exports through the real Rust DLL.
        final manualDst = await ctrl.exportDstBytes();
        expect(manualDst.length, greaterThanOrEqualTo(515));
        expect(ascii.decode(manualDst.sublist(0, 3)), 'LA:');
        final dstHeader = ascii.decode(manualDst.sublist(0, 512), allowInvalid: true);
        expect(dstHeader, contains('ST:'));
        expect(dstHeader, contains('CO:'));
        expect(manualDst.sublist(manualDst.length - 3), [0x00, 0x00, 0xF3]);

        final manualJef = await ctrl.exportJefBytes();
        final jefBd = ByteData.sublistView(manualJef);
        final jefStitchOffset = jefBd.getUint32(0, Endian.little);
        final jefThreadCount = jefBd.getUint32(24, Endian.little);
        expect(jefStitchOffset, 116 + 8 * jefThreadCount);
        expect(jefThreadCount, greaterThanOrEqualTo(1));
        expect(manualJef.sublist(manualJef.length - 2), [0x80, 0x10]);
      },
    );
  });

  group('Phase 5: .ostitch project save/open & multi-format export UI', () {
    test(
      'serializes and restores full .ostitch JSON round-trip and clears undo stack',
      () async {
        final engine1 = FakeStudioEngine();
        final ctrl1 = StudioController(engine: engine1);
        addTearDown(ctrl1.dispose);

        await ctrl1.loadBuiltInSample();
        ctrl1.setDesignLabel('MY_PATCH');
        ctrl1.setPhysicalSize(widthMm: 95.0);
        ctrl1.setRotationDeg(30.0, immediate: true);
        ctrl1.updateDragOffset(4.5, -3.25);

        // Customize a polygon with hole, satin rails, visibility, locked, excluded & params.
        final firstId = ctrl1.activeItems.first.id;
        final secondId = ctrl1.activeItems.last.id;
        final customParams = copyStitchParams(
          defaultStitchParams(),
          angleDeg: 62.5,
          rowSpacingMm: 0.35,
          tatamiUnderlay: true,
          satinMethod: rust.SatinMethod.zigzag,
          satinWidthMm: 2.4,
          satinSplitMethod: rust.SatinSplitMethod.staggered,
          beanRepeats: 3,
        );
        ctrl1.updateObjectParams(firstId, customParams, immediate: true);
        ctrl1.toggleObjectLock(firstId);
        ctrl1.excludeObjects({secondId});

        // Build a satin + hole item directly through a document JSON load seed.
        final seedDoc = StudioProjectDocument(
          version: ostitchSchemaVersion,
          designLabel: 'PATCH_V1',
          machinePresetId: 'brother_pe800',
          baseWidthMm: 60.0,
          baseHeightMm: 40.0,
          baseCenterX: 30.0,
          baseCenterY: 20.0,
          targetWidthMm: 75.0,
          targetHeightMm: 50.0,
          lockAspectRatio: false,
          offsetXMm: 7.5,
          offsetYMm: -4.25,
          rotationDeg: 18.0,
          items: [
            StudioItem(
              baseObject: rust.StudioObject(
                id: 'donut_1',
                brotherIndex: 58,
                brotherName: 'Harvest Gold',
                colorR: 255,
                colorG: 217,
                colorB: 17,
                visible: true,
                isDarkOutline: false,
                stitchType: rust.StitchType.tatamiFill,
                polygons: const [
                  rust.Polygon2D(
                    outer: [
                      rust.Point2D(x: 0, y: 0),
                      rust.Point2D(x: 20, y: 0),
                      rust.Point2D(x: 20, y: 20),
                      rust.Point2D(x: 0, y: 20),
                    ],
                    holes: [
                      rust.Ring2D(
                        points: [
                          rust.Point2D(x: 5, y: 5),
                          rust.Point2D(x: 5, y: 15),
                          rust.Point2D(x: 15, y: 15),
                          rust.Point2D(x: 15, y: 5),
                        ],
                      ),
                    ],
                    areaMm2: 300.0,
                  ),
                ],
                params: customParams,
                hasFill: true,
                strokeWidthMm: 0.0,
              ),
              excluded: false,
              locked: true,
            ),
            StudioItem(
              baseObject: rust.StudioObject(
                id: 'manual_7',
                brotherIndex: 20,
                brotherName: 'Black',
                colorR: 0,
                colorG: 0,
                colorB: 0,
                visible: false,
                isDarkOutline: true,
                stitchType: rust.StitchType.satinColumn,
                polygons: const [],
                satinRails: const rust.SatinRails(
                  railA: [
                    rust.Point2D(x: 0, y: 25),
                    rust.Point2D(x: 30, y: 25),
                  ],
                  railB: [
                    rust.Point2D(x: 0, y: 29),
                    rust.Point2D(x: 30, y: 29),
                  ],
                  rungs: [
                    rust.Ring2D(
                      points: [
                        rust.Point2D(x: 15, y: 24),
                        rust.Point2D(x: 15, y: 30),
                      ],
                    ),
                  ],
                  reverseMode: rust.ReverseRailsMode.second,
                ),
                params: defaultStitchParams(),
                hasFill: false,
                strokeColorIndex: 20,
                strokeWidthMm: 1.0,
              ),
              excluded: true,
              locked: false,
            ),
          ],
        );

        await ctrl1.loadProjectJson(seedDoc.toJsonString(), fileName: 'seed.ostitch');
        final serialized = ctrl1.serializeProjectJson();
        final decoded = jsonDecode(serialized) as Map<String, dynamic>;
        expect(decoded['version'], ostitchSchemaVersion);
        expect(decoded['designLabel'], 'PATCH_V1');
        expect(decoded['machinePresetId'], 'brother_pe800');
        expect(decoded['designRotation'], closeTo(18.0, 1e-6));
        expect(decoded['designOffset'], {'x': 7.5, 'y': -4.25});

        // Push an undo entry on engine2 so we verify open clears undo/redo.
        final engine2 = FakeStudioEngine();
        final ctrl2 = StudioController(engine: engine2);
        addTearDown(ctrl2.dispose);
        await ctrl2.loadBuiltInSample();
        ctrl2.setPhysicalSize(widthMm: 80.0);
        expect(ctrl2.canUndo, isTrue);

        final genBefore = engine2.generateCalls;
        await ctrl2.loadProjectJson(serialized, fileName: 'patch.ostitch');

        expect(ctrl2.designLabel, 'PATCH_V1');
        expect(ctrl2.machinePreset.id, 'brother_pe800');
        expect(ctrl2.targetWidthMm, closeTo(75.0, 1e-6));
        expect(ctrl2.targetHeightMm, closeTo(50.0, 1e-6));
        expect(ctrl2.lockAspectRatio, isFalse);
        expect(ctrl2.offsetXMm, closeTo(7.5, 1e-6));
        expect(ctrl2.offsetYMm, closeTo(-4.25, 1e-6));
        expect(ctrl2.rotationDeg, closeTo(18.0, 1e-6));
        expect(ctrl2.canUndo, isFalse);
        expect(ctrl2.canRedo, isFalse);
        expect(engine2.generateCalls, genBefore + 1);
        expect(ctrl2.allItems.length, 2);

        final loadedDonut = ctrl2.allItems[0];
        expect(loadedDonut.id, 'donut_1');
        expect(loadedDonut.brotherIndex, 58);
        expect(loadedDonut.locked, isTrue);
        expect(loadedDonut.excluded, isFalse);
        expect(loadedDonut.baseObject.polygons.first.holes.length, 1);
        expect(loadedDonut.baseObject.params.angleDeg, closeTo(62.5, 1e-6));
        expect(loadedDonut.baseObject.params.rowSpacingMm, closeTo(0.35, 1e-6));
        expect(loadedDonut.baseObject.params.tatamiUnderlay, isTrue);
        expect(loadedDonut.baseObject.params.satinMethod, rust.SatinMethod.zigzag);
        expect(
          loadedDonut.baseObject.params.satinSplitMethod,
          rust.SatinSplitMethod.staggered,
        );
        expect(loadedDonut.baseObject.params.beanRepeats, 3);

        final loadedSatin = ctrl2.allItems[1];
        expect(loadedSatin.id, 'manual_7');
        expect(loadedSatin.brotherIndex, 20);
        expect(loadedSatin.visible, isFalse);
        expect(loadedSatin.excluded, isTrue);
        expect(loadedSatin.baseObject.satinRails, isNotNull);
        expect(loadedSatin.baseObject.satinRails!.rungs.length, 1);
        expect(
          loadedSatin.baseObject.satinRails!.reverseMode,
          rust.ReverseRailsMode.second,
        );

        // Unsupported future version throws FormatException.
        expect(
          () => StudioProjectDocument.fromJsonString(
            jsonEncode({'version': 99, 'items': []}),
          ),
          throwsA(isA<FormatException>()),
        );
      },
    );

    for (final lang in const [AppLanguage.es, AppLanguage.en]) {
      testWidgets(
        'TopMenuBar shows Save/Open Project and Export format menu in ${lang.name.toUpperCase()}',
        (tester) async {
          tester.view.physicalSize = const Size(1400, 900);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final settings = AppSettingsController(initialLanguage: lang);
          addTearDown(settings.dispose);
          final engine = FakeStudioEngine();

          await tester.pumpWidget(
            OpenStitchStudioApp(controller: settings, engine: engine),
          );
          await tester.pumpAndSettle();

          final s = AppStrings.forLanguage(lang);
          expect(find.byTooltip(s.openProjectTooltip), findsOneWidget);
          expect(find.byTooltip(s.saveProjectTooltip), findsOneWidget);
          expect(find.text(s.exportShort), findsOneWidget);

          // Load sample so Export menu becomes enabled.
          await tester.tap(find.text(s.trySampleEmblem));
          await tester.pumpAndSettle();

          // Open Export dropdown menu and verify all three formats.
          await tester.tap(find.text(s.exportShort));
          await tester.pumpAndSettle();
          expect(find.text(s.exportFormatPesLabel), findsOneWidget);
          expect(find.text(s.exportFormatDstLabel), findsOneWidget);
          expect(find.text(s.exportFormatJefLabel), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Phase 6: Responsive UI, Add Node, Angle Presets & Vector|Stitch Dual Mode', () {
    for (final size in const [Size(1024, 680), Size(900, 650)]) {
      for (final lang in const [AppLanguage.es, AppLanguage.en]) {
        testWidgets(
          'zero overflow at ${size.width.toInt()}x${size.height.toInt()} (${lang.name.toUpperCase()}) across modes and states',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final settings = AppSettingsController(initialLanguage: lang);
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
            expect(tester.takeException(), isNull);

            await studioCtrl.loadBuiltInSample();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // Stitch mode: empty selection, 1 selected, 2+ selected, Simulator open.
            final ids = studioCtrl.activeItems.map((i) => i.id).toList();
            studioCtrl.selectObject(ids.first);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            studioCtrl.selectObjects(ids.toSet());
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            studioCtrl.setSimulatorVisible(true);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // Node Edit mode HUD at narrow width.
            studioCtrl.setActiveTool(StudioTool.nodeEdit);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // Vector mode: empty, 1 selected, 2+ selected.
            studioCtrl.setWorkspaceMode(StudioWorkspaceMode.vector);
            studioCtrl.clearSelection();
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            studioCtrl.selectObject(ids.first);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            studioCtrl.selectObjects(ids.toSet());
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets(
      'Node Edit (N) inserts vertices via double-click and Ctrl+click on edges with Undo/Redo',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();
        final studioCtrl = StudioController(engine: engine);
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

        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        final origin = canvasRect.center;
        final v0 = origin + const Offset(-60, -60);
        final v1 = origin + const Offset(60, -60);
        final v2 = origin + const Offset(60, 60);
        final v3 = origin + const Offset(-60, 60);

        // Draw a 4-vertex closed Tatami square.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pumpAndSettle();
        await tester.tapAt(v0);
        await tester.pump();
        await tester.tapAt(v1);
        await tester.pump();
        await tester.tapAt(v2);
        await tester.pump();
        await tester.tapAt(v3);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          4,
        );

        // Enter Node Edit (N) and double-click midpoint of top edge (v0 -> v1).
        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.pumpAndSettle();
        final topMid = Offset((v0.dx + v1.dx) * 0.5, v0.dy);
        final genBefore = engine.generateCalls;
        await tester.tapAt(topMid);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(topMid);
        await tester.pumpAndSettle();

        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          5,
        );
        expect(engine.generateCalls, greaterThan(genBefore));

        // Ctrl+click midpoint of bottom edge (v2 -> v3) inserts a 6th vertex.
        final bottomMid = Offset((v2.dx + v3.dx) * 0.5, v2.dy);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tapAt(bottomMid);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          6,
        );

        // Undo / Redo reverts and re-applies insertion cleanly.
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          5,
        );
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          4,
        );
        await studioCtrl.redo();
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.outer.length,
          5,
        );
      },
    );

    test(
      'insertNodeVertex supports outer ring, hole ring, and SatinRails with Undo/Redo',
      () async {
        final ctrl = StudioController(engine: FakeStudioEngine());
        addTearDown(ctrl.dispose);

        final seed = StudioProjectDocument(
          designLabel: 'INSERT_TEST',
          machinePresetId: 'brother_se600',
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
              baseObject: rust.StudioObject(
                id: 'poly_hole',
                brotherIndex: 58,
                brotherName: 'Harvest Gold',
                colorR: 255,
                colorG: 217,
                colorB: 17,
                visible: true,
                isDarkOutline: false,
                stitchType: rust.StitchType.tatamiFill,
                polygons: const [
                  rust.Polygon2D(
                    outer: [
                      rust.Point2D(x: 0, y: 0),
                      rust.Point2D(x: 40, y: 0),
                      rust.Point2D(x: 40, y: 40),
                      rust.Point2D(x: 0, y: 40),
                    ],
                    holes: [
                      rust.Ring2D(
                        points: [
                          rust.Point2D(x: 10, y: 10),
                          rust.Point2D(x: 10, y: 30),
                          rust.Point2D(x: 30, y: 30),
                          rust.Point2D(x: 30, y: 10),
                        ],
                      ),
                    ],
                    areaMm2: 1200,
                  ),
                ],
                params: defaultStitchParams(),
                hasFill: true,
                strokeWidthMm: 0.0,
              ),
            ),
            StudioItem(
              baseObject: rust.StudioObject(
                id: 'satin_1',
                brotherIndex: 20,
                brotherName: 'Black',
                colorR: 0,
                colorG: 0,
                colorB: 0,
                visible: true,
                isDarkOutline: true,
                stitchType: rust.StitchType.satinColumn,
                polygons: const [],
                satinRails: const rust.SatinRails(
                  railA: [
                    rust.Point2D(x: 0, y: 0),
                    rust.Point2D(x: 40, y: 0),
                  ],
                  railB: [
                    rust.Point2D(x: 0, y: 4),
                    rust.Point2D(x: 40, y: 4),
                  ],
                  rungs: [],
                  reverseMode: rust.ReverseRailsMode.automatic,
                ),
                params: defaultStitchParams(),
                hasFill: false,
                strokeColorIndex: 20,
                strokeWidthMm: 1.0,
              ),
            ),
          ],
        );

        await ctrl.loadProjectJson(seed.toJsonString());
        final holeHit = hitTestSelectedSegment(
          ctrl.visibleTransformedObjects,
          {'poly_hole'},
          10.0,
          20.0,
          toleranceMm: 1.5,
          endpointExclusionMm: 1.0,
        );
        expect(holeHit, isNotNull);
        expect(holeHit!.target, NodeHandleTarget.hole);
        expect(ctrl.insertNodeVertex(holeHit), isNotNull);
        expect(
          ctrl.activeItems.first.baseObject.polygons.first.holes.first.points.length,
          5,
        );

        final railHit = hitTestSelectedSegment(
          ctrl.visibleTransformedObjects,
          {'satin_1'},
          20.0,
          0.0,
          toleranceMm: 1.5,
          endpointExclusionMm: 1.0,
        );
        expect(railHit, isNotNull);
        expect(railHit!.target, NodeHandleTarget.railA);
        expect(ctrl.insertNodeVertex(railHit), isNotNull);
        expect(ctrl.activeItems.last.baseObject.satinRails!.railA.length, 3);

        await ctrl.undo();
        expect(ctrl.activeItems.last.baseObject.satinRails!.railA.length, 2);
        await ctrl.undo();
        expect(
          ctrl.activeItems.first.baseObject.polygons.first.holes.first.points.length,
          4,
        );
        await ctrl.redo();
        expect(
          ctrl.activeItems.first.baseObject.polygons.first.holes.first.points.length,
          5,
        );
      },
    );

    testWidgets(
      'Quick Stitch Angle Presets (0/45/90/135) work for single and multi-select with Undo',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.es);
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
        await tester.pumpAndSettle();
        final ids = studioCtrl.activeItems.map((i) => i.id).toList();
        expect(ids.length, greaterThanOrEqualTo(2));

        // Single-select angle presets
        studioCtrl.selectObject(ids.first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('angle_preset_90')));
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.params.angleDeg,
          closeTo(90.0, 1e-4),
        );

        await tester.tap(find.byKey(const ValueKey('angle_preset_0')));
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.params.angleDeg,
          closeTo(0.0, 1e-4),
        );

        // Multi-select batch angle presets
        studioCtrl.selectObjects(ids.toSet());
        await tester.pumpAndSettle();
        expect(find.text('Ángulo de puntada'), findsOneWidget);
        expect(find.byKey(const ValueKey('angle_preset_0')), findsOneWidget);
        expect(find.byKey(const ValueKey('angle_preset_45')), findsOneWidget);
        expect(find.byKey(const ValueKey('angle_preset_90')), findsOneWidget);
        expect(find.byKey(const ValueKey('angle_preset_135')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('angle_preset_135')));
        await tester.pumpAndSettle();
        for (final item in studioCtrl.activeItems) {
          expect(item.baseObject.params.angleDeg, closeTo(135.0, 1e-4));
        }

        // Undo reverts batch angle change across all selected items.
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(
          studioCtrl.activeItems.first.baseObject.params.angleDeg,
          closeTo(0.0, 1e-4),
        );
      },
    );

    testWidgets(
      'Vector | Stitch dual-mode switches non-destructively and tailors tools & inspector',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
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

        final s = AppStrings.forLanguage(AppLanguage.en);
        await studioCtrl.loadBuiltInSample();
        await tester.pumpAndSettle();
        final initialCount = studioCtrl.activeItems.length;
        final initialStitches = studioCtrl.stitchPlan!.totalStitches;

        // Stitch mode tools visible, Vector cleanup tools hidden.
        expect(find.byTooltip(s.toolRunningTooltip), findsOneWidget);
        expect(find.byTooltip(s.toolBoxSelectTooltip), findsNothing);
        expect(find.text(s.simulator), findsOneWidget);
        expect(find.text(s.exportShort), findsOneWidget);

        // Switch to Vector mode: same live items & stitches, tailored UI.
        await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
        await tester.pumpAndSettle();
        expect(studioCtrl.workspaceMode, StudioWorkspaceMode.vector);
        expect(studioCtrl.activeItems.length, initialCount);
        expect(studioCtrl.stitchPlan!.totalStitches, initialStitches);
        expect(find.byTooltip(s.toolBoxSelectTooltip), findsOneWidget);
        expect(find.byTooltip(s.toolEraserTooltip), findsOneWidget);
        expect(find.byTooltip(s.toolRunningTooltip), findsNothing);
        expect(find.text(s.globalTraceHeader), findsOneWidget);

        // Persistent TopMenuBar controls stay accessible in Vector mode.
        expect(find.text(s.simulator), findsOneWidget);
        expect(find.text(s.exportShort), findsOneWidget);
        expect(find.byTooltip(s.undoTooltip), findsOneWidget);
        expect(find.byTooltip(s.redoTooltip), findsOneWidget);
        expect(find.byTooltip(s.openProjectTooltip), findsOneWidget);
        expect(find.byTooltip(s.saveProjectTooltip), findsOneWidget);
        expect(find.byTooltip(s.languageToggleTooltip), findsOneWidget);

        // Vector group / ungroup / align / flip with Undo/Redo.
        // Imported sample emblem is auto-grouped as 'G1' by default.
        expect(studioCtrl.activeItems.every((i) => i.groupId == 'G1'), isTrue);
        final ids = studioCtrl.activeItems.map((i) => i.id).toSet();
        studioCtrl.selectObjects(ids);
        await tester.pumpAndSettle();
        expect(studioCtrl.canUngroupSelection, isTrue);

        final inspectorScrollable = find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text(s.ungroupSelectedAction),
          200,
          scrollable: inspectorScrollable,
        );
        await tester.ensureVisible(find.text(s.ungroupSelectedAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.ungroupSelectedAction));
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.every((i) => i.groupId == null), isTrue);

        await tester.ensureVisible(find.text(s.groupSelectedAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.groupSelectedAction));
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.every((i) => i.groupId == 'G2'), isTrue);
        expect(studioCtrl.canUngroupSelection, isTrue);

        await tester.ensureVisible(find.text(s.ungroupSelectedAction));
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.ungroupSelectedAction));
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.every((i) => i.groupId == null), isTrue);

        studioCtrl.flipSelectedObjects(horizontal: true);
        studioCtrl.alignSelectedObjects(VectorAlignment.left);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, initialCount);

        // Switch back to Stitch mode — document remains intact.
        await tester.tap(find.byKey(const ValueKey('mode_toggle_stitch')));
        await tester.pumpAndSettle();
        expect(studioCtrl.workspaceMode, StudioWorkspaceMode.stitch);
        expect(studioCtrl.activeItems.length, initialCount);
        expect(find.byKey(const ValueKey('angle_preset_135')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Phase 7: Vector Editor Mode', () {
    testWidgets(
      'Vector tool rail shows primitives, drags shapes onto hoop, and regenerates stitches',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();
        final studioCtrl = StudioController(engine: engine);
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

        // Stitch mode hides Vector primitive buttons.
        expect(find.byKey(const ValueKey('tool_draw_rect')), findsNothing);
        expect(find.byKey(const ValueKey('tool_draw_ellipse')), findsNothing);
        expect(find.byKey(const ValueKey('tool_draw_polygon')), findsNothing);

        // Switch to Vector mode: primitive buttons appear.
        await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('tool_draw_rect')), findsOneWidget);
        expect(find.byKey(const ValueKey('tool_draw_ellipse')), findsOneWidget);
        expect(find.byKey(const ValueKey('tool_draw_polygon')), findsOneWidget);

        final canvasRect = tester.getRect(find.byType(StudioCanvas));
        final center = canvasRect.center;

        // Drag a Rectangle onto the empty hoop.
        await tester.tap(find.byKey(const ValueKey('tool_draw_rect')));
        await tester.pumpAndSettle();
        await tester.dragFrom(
          center + const Offset(-80, -80),
          const Offset(160, 160),
        );
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 1);
        expect(studioCtrl.activeItems.first.baseObject.polygons.first.outer.length, 4);

        // Drag an Ellipse via keyboard shortcut O.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeTool, StudioTool.drawEllipse);
        await tester.dragFrom(
          center + const Offset(-40, -40),
          const Offset(100, 100),
        );
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 2);
        expect(studioCtrl.activeItems.last.baseObject.polygons.first.outer.length, 48);

        // Switch to Polygon/Star tool (P), select Star mode, and drag.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await tester.pumpAndSettle();
        expect(studioCtrl.activeTool, StudioTool.drawPolygon);
        await tester.tap(find.byKey(const ValueKey('shape_mode_star')));
        await tester.pumpAndSettle();
        await tester.dragFrom(
          center + const Offset(-20, -20),
          const Offset(90, 90),
        );
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 3);
        expect(studioCtrl.activeItems.last.baseObject.polygons.first.outer.length, 10);

        // Switch back to Stitch mode — stitches remain live & regenerated.
        await tester.tap(find.byKey(const ValueKey('mode_toggle_stitch')));
        await tester.pumpAndSettle();
        expect(studioCtrl.workspaceMode, StudioWorkspaceMode.stitch);
        expect(studioCtrl.stitchPlan, isNotNull);
        expect(studioCtrl.stitchPlan!.totalStitches, greaterThan(0));
        expect(find.byKey(const ValueKey('tool_draw_rect')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Vector boolean ops, RDP simplify, undo/redo, and SVG export menu',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final settings = AppSettingsController(initialLanguage: AppLanguage.en);
        addTearDown(settings.dispose);
        final engine = FakeStudioEngine();
        final studioCtrl = StudioController(engine: engine);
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

        final s = AppStrings.forLanguage(AppLanguage.en);

        // Create two overlapping shapes + check Vector mode controls.
        await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
        await tester.pumpAndSettle();
        expect(studioCtrl.commitVectorShape(buildRectangleRing(0, 0, 20, 20)), isTrue);
        expect(studioCtrl.commitVectorShape(buildRectangleRing(10, 0, 30, 20)), isTrue);
        await tester.pumpAndSettle();

        final ids = studioCtrl.activeItems.map((i) => i.id).toSet();
        studioCtrl.selectObjects(ids);
        await tester.pumpAndSettle();
        expect(studioCtrl.canRunBooleanOps, isTrue);

        // Union merges 2 shapes -> 1; Undo restores 2; Redo re-merges.
        await tester.tap(find.byKey(const ValueKey('boolean_union_button')));
        await tester.pumpAndSettle();
        expect(engine.booleanCalls, 1);
        expect(engine.lastBooleanOp, rust_bool.BooleanOpKind.union);
        expect(studioCtrl.activeItems.length, 1);

        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 2);

        await studioCtrl.redo();
        await tester.pumpAndSettle();
        expect(studioCtrl.activeItems.length, 1);

        // Undo back to 2 shapes and test Subtract.
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        studioCtrl.selectObjects(studioCtrl.activeItems.map((i) => i.id).toSet());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('boolean_subtract_button')));
        await tester.pumpAndSettle();
        expect(engine.lastBooleanOp, rust_bool.BooleanOpKind.difference);
        expect(studioCtrl.activeItems.length, 1);
        expect(
          studioCtrl.activeItems.first.baseObject.polygons.first.holes.length,
          1,
        );

        // Disjoint intersection is non-destructive (keeps both items).
        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(studioCtrl.commitVectorShape(buildRectangleRing(60, 60, 70, 70)), isTrue);
        await tester.pumpAndSettle();
        studioCtrl.selectObjects({
          studioCtrl.activeItems.first.id,
          studioCtrl.activeItems.last.id,
        });
        await tester.pumpAndSettle();
        final countBefore = studioCtrl.activeItems.length;
        await tester.tap(find.byKey(const ValueKey('boolean_intersect_button')));
        await tester.pumpAndSettle();
        expect(engine.lastBooleanOp, rust_bool.BooleanOpKind.intersect);
        expect(studioCtrl.activeItems.length, countBefore);
        expect(find.text(s.booleanEmptyResultMessage), findsOneWidget);

        // Path simplification reduces dense ellipse node count and Undo restores.
        expect(studioCtrl.commitVectorShape(buildEllipseRing(0, 0, 30, 30, segments: 64)), isTrue);
        await tester.pumpAndSettle();
        final denseItem = studioCtrl.activeItems.last;
        expect(objectVertexCount(denseItem.baseObject), 64);
        studioCtrl.selectObject(denseItem.id);
        await tester.pumpAndSettle();
        final simplifyBtn = find.byKey(const ValueKey('simplify_path_button'));
        await tester.ensureVisible(simplifyBtn);
        await tester.pumpAndSettle();
        await tester.tap(simplifyBtn);
        await tester.pumpAndSettle();
        expect(engine.simplifyCalls, greaterThanOrEqualTo(1));
        final afterNodes = objectVertexCount(studioCtrl.activeItems.last.baseObject);
        expect(afterNodes, lessThan(64));

        await studioCtrl.undo();
        await tester.pumpAndSettle();
        expect(objectVertexCount(studioCtrl.activeItems.last.baseObject), 64);

        // Export dropdown contains .SVG (Vector) and exportSvgText emits valid XML.
        await tester.tap(find.text(s.exportShort));
        await tester.pumpAndSettle();
        expect(find.text(s.exportFormatSvgLabel), findsOneWidget);
        final svg = await studioCtrl.exportSvgText();
        expect(svg, contains('<svg'));
        expect(engine.exportSvgCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    for (final size in const [Size(1024, 680), Size(900, 650)]) {
      for (final lang in const [AppLanguage.es, AppLanguage.en]) {
        testWidgets(
          'zero overflow in Vector editor at ${size.width.toInt()}x${size.height.toInt()} (${lang.name.toUpperCase()})',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);

            final settings = AppSettingsController(initialLanguage: lang);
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

            await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
            await tester.pumpAndSettle();
            studioCtrl.commitVectorShape(buildRectangleRing(0, 0, 20, 20));
            studioCtrl.commitVectorShape(buildRectangleRing(10, 0, 30, 20));
            studioCtrl.setActiveTool(StudioTool.drawPolygon);
            studioCtrl.setPolygonStarMode(true);
            studioCtrl.selectObjects(
              studioCtrl.activeItems.map((i) => i.id).toSet(),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}

/// Minimal host widget verifying [StudioController] works directly with widgets.
class StudioScreenHost extends StatelessWidget {
  const StudioScreenHost({super.key, required this.controller});
  final StudioController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          return Text(
            controller.exceedsHoop ? 'OVERFLOW' : 'OK',
          );
        },
      ),
    );
  }
}
