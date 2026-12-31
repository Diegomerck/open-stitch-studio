// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
import 'package:open_stitch_studio/studio/snap_engine.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_canvas.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Pure-Dart Snap Engine', () {
    test('grid snapping respects 1, 2, 5, and 10 mm spacings', () {
      for (final spacing in supportedGridSpacingsMm) {
        final raw = Point2D(x: spacing * 2.35, y: -spacing * 1.4);
        final res = snapDesignPoint(
          rawDesignMm: raw,
          pxPerMm: 5.0,
          snapToGrid: true,
          gridSpacingMm: spacing,
          snapToPoints: false,
        );
        expect(res.kind, SnapKind.grid);
        expect((res.point.x / spacing).roundToDouble() * spacing,
            closeTo(res.point.x, 1e-6));
        expect((res.point.y / spacing).roundToDouble() * spacing,
            closeTo(res.point.y, 1e-6));
        expect(res.point.x, closeTo(spacing * 2.0, 1e-6));
        expect(res.point.y, closeTo(-spacing * 1.0, 1e-6));
      }
    });

    test('point snapping prefers nearby node candidate and ignores distant ones', () {
      final near = snapDesignPoint(
        rawDesignMm: const Point2D(x: 10.6, y: 20.5),
        pxPerMm: 5.0, // tol = 7/5 = 1.4 mm
        snapToGrid: true,
        gridSpacingMm: 5.0,
        snapToPoints: true,
        pointCandidatesDesignMm: const [Point2D(x: 10.0, y: 20.0)],
      );
      expect(near.kind, SnapKind.point);
      expect(near.point.x, closeTo(10.0, 1e-6));
      expect(near.point.y, closeTo(20.0, 1e-6));

      final far = snapDesignPoint(
        rawDesignMm: const Point2D(x: 12.2, y: 22.1),
        pxPerMm: 5.0, // tol = 1.4 mm; distance = ~3.0 mm
        snapToGrid: false,
        gridSpacingMm: 5.0,
        snapToPoints: true,
        pointCandidatesDesignMm: const [Point2D(x: 10.0, y: 20.0)],
      );
      expect(far.kind, SnapKind.none);
      expect(far.point.x, closeTo(12.2, 1e-6));
    });

    test('snap tolerance scales tightly from 100% to 600% zoom', () {
      final tol100 = snapToleranceMm(5.0); // 100% zoom ~5 px/mm -> 1.4 mm
      final tol600 = snapToleranceMm(30.0); // 600% zoom ~30 px/mm -> 0.233 mm
      expect(tol100, closeTo(1.4, 1e-6));
      expect(tol600, closeTo(7.0 / 30.0, 1e-4));
      expect(tol600, lessThan(tol100));

      // At 0.6 mm away: snaps at 100%, does NOT snap at 600%.
      final s100 = snapDesignPoint(
        rawDesignMm: const Point2D(x: 0.6, y: 0.0),
        pxPerMm: 5.0,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        snapToPoints: true,
        pointCandidatesDesignMm: const [Point2D(x: 0.0, y: 0.0)],
      );
      final s600 = snapDesignPoint(
        rawDesignMm: const Point2D(x: 0.6, y: 0.0),
        pxPerMm: 30.0,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        snapToPoints: true,
        pointCandidatesDesignMm: const [Point2D(x: 0.0, y: 0.0)],
      );
      expect(s100.kind, SnapKind.point);
      expect(s600.kind, SnapKind.none);
    });

    test('bypassSnap (Alt override) disables point, grid, and smart guides', () {
      final pt = snapDesignPoint(
        rawDesignMm: const Point2D(x: 10.3, y: 10.4),
        pxPerMm: 5.0,
        snapToGrid: true,
        gridSpacingMm: 5.0,
        snapToPoints: true,
        bypassSnap: true,
        pointCandidatesDesignMm: const [Point2D(x: 10.0, y: 10.0)],
      );
      expect(pt.didSnap, isFalse);
      expect(pt.point.x, closeTo(10.3, 1e-6));

      final tr = computeObjectTranslationSnap(
        movingBoundsHoopMm: const Bounds2D(minX: -9.5, minY: -9.5, maxX: 10.5, maxY: 10.5),
        otherObjectBoundsHoopMm: const [],
        hoopWidthMm: 100,
        hoopHeightMm: 100,
        pxPerMm: 5.0,
        smartGuidesEnabled: true,
        snapToGrid: true,
        gridSpacingMm: 5.0,
        bypassSnap: true,
      );
      expect(tr.dxMm, 0.0);
      expect(tr.dyMm, 0.0);
      expect(tr.guides, isEmpty);
    });

    test('Smart Guides snap to hoop center (0,0) and sibling object edges', () {
      // Moving box center is (0.8, -0.7) -> snaps to hoop center (0, 0).
      final centerSnap = computeObjectTranslationSnap(
        movingBoundsHoopMm: const Bounds2D(minX: -9.2, minY: -10.7, maxX: 10.8, maxY: 9.3),
        otherObjectBoundsHoopMm: const [],
        hoopWidthMm: 100,
        hoopHeightMm: 100,
        pxPerMm: 5.0,
        smartGuidesEnabled: true,
        snapToGrid: false,
        gridSpacingMm: 5.0,
      );
      expect(centerSnap.dxMm, closeTo(-0.8, 1e-6));
      expect(centerSnap.dyMm, closeTo(0.7, 1e-6));
      expect(centerSnap.guides.length, 2);
      expect(centerSnap.guides.every((g) => g.isHoopCenter), isTrue);

      // Moving box left edge (20.6) near sibling right edge (20.0),
      // top edge (5.5) near sibling top edge (5.0).
      final edgeSnap = computeObjectTranslationSnap(
        movingBoundsHoopMm: const Bounds2D(minX: 20.6, minY: 5.5, maxX: 35.6, maxY: 20.5),
        otherObjectBoundsHoopMm: const [
          Bounds2D(minX: 10.0, minY: 5.0, maxX: 20.0, maxY: 15.0),
        ],
        hoopWidthMm: 100,
        hoopHeightMm: 100,
        pxPerMm: 5.0,
        smartGuidesEnabled: true,
        snapToGrid: false,
        gridSpacingMm: 5.0,
      );
      expect(edgeSnap.dxMm, closeTo(-0.6, 1e-6));
      expect(edgeSnap.dyMm, closeTo(-0.5, 1e-6));
      expect(edgeSnap.guides.length, 2);
      expect(edgeSnap.guides.any((g) => g.isVertical && (g.coordHoopMm - 20.0).abs() < 1e-6), isTrue);
      expect(edgeSnap.guides.any((g) => !g.isVertical && (g.coordHoopMm - 5.0).abs() < 1e-6), isTrue);
    });

    test('drag-start origin center snaps back within zoom-scaled tolerance and emits isOrigin guides', () {
      // Object started centered at (15.0, -12.0). Dragged slightly to (15.8, -11.4).
      final snapped = computeObjectTranslationSnap(
        movingBoundsHoopMm: const Bounds2D(
          minX: 5.8,
          minY: -21.4,
          maxX: 25.8,
          maxY: -1.4,
        ),
        otherObjectBoundsHoopMm: const [],
        hoopWidthMm: 100,
        hoopHeightMm: 100,
        pxPerMm: 5.0, // tol = 1.4 mm
        smartGuidesEnabled: true,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        dragOriginCenterHoopMm: const Point2D(x: 15.0, y: -12.0),
      );
      expect(snapped.dxMm, closeTo(-0.8, 1e-6));
      expect(snapped.dyMm, closeTo(-0.6, 1e-6));
      expect(snapped.guides.length, 2);
      expect(snapped.guides.every((g) => g.isOrigin), isTrue);

      // Zoomed in tightly (30 px/mm -> tol = 0.233 mm): does not pull from 0.8 mm away.
      final zoomed = computeObjectTranslationSnap(
        movingBoundsHoopMm: const Bounds2D(
          minX: 5.8,
          minY: -21.4,
          maxX: 25.8,
          maxY: -1.4,
        ),
        otherObjectBoundsHoopMm: const [],
        hoopWidthMm: 100,
        hoopHeightMm: 100,
        pxPerMm: 30.0,
        smartGuidesEnabled: true,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        dragOriginCenterHoopMm: const Point2D(x: 15.0, y: -12.0),
      );
      expect(zoomed.dxMm, 0.0);
      expect(zoomed.dyMm, 0.0);
      expect(zoomed.guides, isEmpty);

      // Bypass (Alt) skips origin snap too.
      final bypassed = computeObjectTranslationSnap(
        movingBoundsHoopMm: const Bounds2D(
          minX: 5.8,
          minY: -21.4,
          maxX: 25.8,
          maxY: -1.4,
        ),
        otherObjectBoundsHoopMm: const [],
        hoopWidthMm: 100,
        hoopHeightMm: 100,
        pxPerMm: 5.0,
        smartGuidesEnabled: true,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        dragOriginCenterHoopMm: const Point2D(x: 15.0, y: -12.0),
        bypassSnap: true,
      );
      expect(bypassed.dxMm, 0.0);
      expect(bypassed.dyMm, 0.0);
      expect(bypassed.guides, isEmpty);
    });
  });

  test('AppSettingsController persists snap toggles and grid spacing', () async {
    final s1 = AppSettingsController();
    await s1.setSnapToGrid(true);
    await s1.setSnapToPoints(true);
    await s1.setGridSpacingMm(2.0);
    s1.dispose();

    final s2 = AppSettingsController();
    await s2.load();
    expect(s2.snapToGrid, isTrue);
    expect(s2.snapToPoints, isTrue);
    expect(s2.gridSpacingMm, 2.0);
    s2.dispose();
  });

  testWidgets('Snap to Grid (5 mm) snaps drawn rectangle coordinates accurately', (tester) async {
    tester.view.physicalSize = const Size(1024, 680);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = StudioController(engine: FakeStudioEngine());
    final settings = AppSettingsController(
      initialLanguage: AppLanguage.es,
      initialSnapToGrid: true,
      initialGridSpacingMm: 5.0,
    );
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
    expect(tester.takeException(), isNull);
    expect(ctrl.snapToGrid, isTrue);
    expect(ctrl.gridSpacingMm, 5.0);

    // Switch to Vector mode and activate Rectangle tool (U).
    await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyU);
    await tester.pumpAndSettle();

    // Drag a slightly off-grid rectangle; verify committed vertices land on exact 5 mm grid.
    final canvasRect = tester.getRect(find.byType(StudioCanvas));
    final g = await tester.startGesture(canvasRect.center + const Offset(-73, -52));
    await g.moveTo(canvasRect.center + const Offset(68, 47));
    await g.up();
    await tester.pumpAndSettle();

    expect(ctrl.activeItems.length, 1);
    final ring = ctrl.activeItems.first.baseObject.polygons.first.outer;
    for (final pt in ring) {
      expect((pt.x / 5.0).roundToDouble() * 5.0, closeTo(pt.x, 1e-4));
      expect((pt.y / 5.0).roundToDouble() * 5.0, closeTo(pt.y, 1e-4));
    }
  });
}
