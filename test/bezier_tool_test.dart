import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/models/machine_preset.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
import 'package:open_stitch_studio/studio/bezier_path.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_canvas.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Pure-Dart cubic Bézier geometry', () {
    test('straight cubic segment flattens to exactly two endpoints', () {
      const p0 = Point2D(x: 0, y: 0);
      const p3 = Point2D(x: 20, y: 10);
      final pts = flattenCubicSegment(p0, p0, p3, p3, toleranceMm: 0.08);
      expect(pts.length, 2);
      expect(pts.first, p0);
      expect(pts.last, p3);
    });

    test('curved cubic segment approximates exact midpoint within tolerance', () {
      const p0 = Point2D(x: 0, y: 0);
      const p1 = Point2D(x: 0, y: 20);
      const p2 = Point2D(x: 30, y: 20);
      const p3 = Point2D(x: 30, y: 0);
      final exactMid = evaluateCubicBezier(p0, p1, p2, p3, 0.5);
      final pts = flattenCubicSegment(p0, p1, p2, p3, toleranceMm: 0.08);
      expect(pts.length, greaterThan(4));

      // Verify closest flattened vertex to exact t=0.5 point is within tolerance.
      var minDist = double.infinity;
      for (final p in pts) {
        final dx = p.x - exactMid.x;
        final dy = p.y - exactMid.y;
        final d = dx * dx + dy * dy;
        if (d < minDist) minDist = d;
      }
      expect(minDist, lessThan(0.5 * 0.5));
    });

    test('closed StudioBezierPath flattens with positive area and no duplicate close vertex', () {
      const path = StudioBezierPath(
        closed: true,
        anchors: [
          BezierAnchor(
            position: Point2D(x: 0, y: 0),
            inHandle: Point2D(x: -5, y: 10),
            outHandle: Point2D(x: 10, y: -10),
            mode: BezierNodeMode.corner,
          ),
          BezierAnchor(
            position: Point2D(x: 30, y: 0),
            inHandle: Point2D(x: 20, y: -10),
            outHandle: Point2D(x: 35, y: 10),
            mode: BezierNodeMode.smooth,
          ),
          BezierAnchor(
            position: Point2D(x: 15, y: 25),
            inHandle: Point2D(x: 25, y: 25),
            outHandle: Point2D(x: 5, y: 25),
            mode: BezierNodeMode.symmetric,
          ),
        ],
      );

      final pts = flattenBezierPath(path, toleranceMm: 0.08);
      expect(pts.length, greaterThan(10));
      expect(computeRingAreaMm2(pts), greaterThan(200));
      final dx = pts.first.x - pts.last.x;
      final dy = pts.first.y - pts.last.y;
      expect(dx * dx + dy * dy, greaterThan(1e-6));
    });

    test('handle symmetry updates enforce corner, smooth, and symmetric modes', () {
      const sym = BezierAnchor(
        position: Point2D(x: 10, y: 10),
        inHandle: Point2D(x: 5, y: 10),
        outHandle: Point2D(x: 15, y: 10),
        mode: BezierNodeMode.symmetric,
      );
      final updatedSym = updateAnchorHandle(
        sym,
        isOutHandle: true,
        newHandlePos: const Point2D(x: 10, y: 20),
      );
      expect(updatedSym.inHandle!.x, closeTo(10, 1e-6));
      expect(updatedSym.inHandle!.y, closeTo(0, 1e-6));

      final broken = updateAnchorHandle(
        updatedSym,
        isOutHandle: true,
        newHandlePos: const Point2D(x: 20, y: 20),
        breakSymmetry: true,
      );
      expect(broken.mode, BezierNodeMode.corner);
      expect(broken.inHandle!.y, closeTo(0, 1e-6));

      final smoothed = convertAnchorMode(
        const BezierAnchor(
          position: Point2D(x: 0, y: 0),
          inHandle: Point2D(x: -4, y: 0),
          outHandle: Point2D(x: 8, y: 0),
          mode: BezierNodeMode.corner,
        ),
        BezierNodeMode.smooth,
      );
      expect(smoothed.mode, BezierNodeMode.smooth);
      final smoothMove = updateAnchorHandle(
        smoothed,
        isOutHandle: true,
        newHandlePos: const Point2D(x: 0, y: 12),
      );
      expect(smoothMove.inHandle!.x, closeTo(0, 1e-6));
      expect(smoothMove.inHandle!.y, closeTo(-4, 1e-6));
    });
  });

  group('.ostitch v1 compatibility and v2 Bézier round-trip', () {
    test('loads legacy v1 .ostitch without bezierPath identically', () async {
      final v1Json = jsonEncode({
        'format': ostitchFormatId,
        'version': 1,
        'designLabel': 'LEGACY_V1',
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
            'id': 'legacy_1',
            'brotherIndex': 20,
            'brotherName': 'Black',
            'colorR': 0,
            'colorG': 0,
            'colorB': 0,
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
      await ctrl.loadProjectJson(v1Json, fileName: 'legacy.ostitch');
      expect(ctrl.activeItems.length, 1);
      expect(ctrl.activeItems.first.id, 'legacy_1');
      expect(ctrl.activeItems.first.bezierPath, isNull);
    });

    test('v2 round-trip preserves Bézier handles and node modes', () async {
      final engine = FakeStudioEngine();
      final ctrl1 = StudioController(engine: engine);
      addTearDown(ctrl1.dispose);
      ctrl1.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl1.setActiveTool(StudioTool.drawBezier);
      ctrl1.addBezierDraftAnchor(const Point2D(x: 0, y: 0));
      ctrl1.updateLastBezierDraftHandle(const Point2D(x: 10, y: -12));
      ctrl1.addBezierDraftAnchor(const Point2D(x: 30, y: 0));
      ctrl1.updateLastBezierDraftHandle(const Point2D(x: 35, y: 12));
      ctrl1.addBezierDraftAnchor(const Point2D(x: 15, y: 28));
      expect(ctrl1.commitBezierDraft(closed: true), isTrue);

      final originalPath = ctrl1.activeItems.first.bezierPath;
      expect(originalPath, isNotNull);
      final jsonText = ctrl1.serializeProjectJson();

      final ctrl2 = StudioController(engine: engine);
      addTearDown(ctrl2.dispose);
      await ctrl2.loadProjectJson(jsonText, fileName: 'curves.ostitch');
      expect(ctrl2.activeItems.length, 1);
      expect(ctrl2.activeItems.first.bezierPath, originalPath);
    });

    test('Node Edit moves Bézier handle, changes mode, re-flattens, and Undo/Redo works', () async {
      final ctrl = StudioController(engine: FakeStudioEngine());
      addTearDown(ctrl.dispose);
      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.setActiveTool(StudioTool.drawBezier);
      ctrl.addBezierDraftAnchor(const Point2D(x: 0, y: 0));
      ctrl.updateLastBezierDraftHandle(const Point2D(x: 10, y: -10));
      ctrl.addBezierDraftAnchor(const Point2D(x: 20, y: 0));
      ctrl.addBezierDraftAnchor(const Point2D(x: 10, y: 20));
      expect(ctrl.commitBezierDraft(closed: true), isTrue);

      final itemId = ctrl.activeItems.first.id;
      final beforePath = ctrl.activeItems.first.bezierPath!;
      final beforePts = List<Point2D>.from(
        ctrl.activeItems.first.baseObject.polygons.first.outer,
      );

      ctrl.setActiveTool(StudioTool.nodeEdit);
      const handleRef = NodeHandleRef(
        objectId: 'manual_1',
        target: NodeHandleTarget.bezierOutHandle,
        pointIndex: 0,
      );
      ctrl.selectNodeHandle(handleRef);
      ctrl.beginNodeDrag();
      ctrl.moveNodeVertex(handleRef, const Point2D(x: 15, y: -22));
      ctrl.endNodeDrag();

      expect(ctrl.activeItems.first.id, itemId);
      expect(ctrl.activeItems.first.bezierPath, isNot(beforePath));
      expect(
        ctrl.activeItems.first.baseObject.polygons.first.outer,
        isNot(beforePts),
      );

      await ctrl.undo();
      expect(ctrl.activeItems.first.bezierPath, beforePath);

      await ctrl.redo();
      expect(ctrl.activeItems.first.bezierPath!.anchors.first.outHandle!.y, closeTo(-22, 1e-4));

      ctrl.selectNodeHandle(handleRef);
      expect(ctrl.setSelectedBezierNodeMode(BezierNodeMode.corner), isTrue);
      expect(ctrl.selectedBezierNodeMode, BezierNodeMode.corner);
    });
  });

  testWidgets('draw curved Bézier path in Vector mode then switch to Stitch mode', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = StudioController(engine: FakeStudioEngine());
    final settings = AppSettingsController(initialLanguage: AppLanguage.es);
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

    // Switch to Vector mode and activate Pen / Bézier tool via shortcut B.
    await tester.tap(find.byKey(const ValueKey('mode_toggle_vector')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pumpAndSettle();
    expect(ctrl.activeTool, StudioTool.drawBezier);

    final canvasRect = tester.getRect(find.byType(StudioCanvas));
    final c = canvasRect.center;
    final p1 = c + const Offset(-60, -40);
    final p2 = c + const Offset(60, -40);
    final p3 = c + const Offset(0, 60);

    // Anchor 1 (click-drag for curve handles).
    final g1 = await tester.startGesture(p1);
    await g1.moveBy(const Offset(25, -20));
    await g1.up();
    await tester.pumpAndSettle();

    // Anchor 2 (click-drag for curve handles).
    final g2 = await tester.startGesture(p2);
    await g2.moveBy(const Offset(20, 25));
    await g2.up();
    await tester.pumpAndSettle();

    // Anchor 3.
    await tester.tapAt(p3);
    await tester.pumpAndSettle();
    expect(ctrl.bezierDraftAnchors.length, 3);

    // Click near first anchor to close path.
    await tester.tapAt(p1);
    await tester.pumpAndSettle();

    expect(ctrl.activeItems.length, 1);
    expect(ctrl.activeItems.first.bezierPath, isNotNull);
    expect(ctrl.activeItems.first.bezierPath!.closed, isTrue);

    // Switch to Bordado/Stitch mode and verify stitches generate cleanly.
    await tester.tap(find.byKey(const ValueKey('mode_toggle_stitch')));
    await tester.pumpAndSettle();
    expect(ctrl.workspaceMode, StudioWorkspaceMode.stitch);
    expect(ctrl.stitchPlan, isNotNull);
    expect(ctrl.stitchPlan!.totalStitches, greaterThan(0));
  });
}
