// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/src/rust/model/geometry.dart';
import 'package:open_stitch_studio/studio/snap_engine.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/studio/workspace_layout.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

void main() {
  group('Group 2 — Nested Layers & Isolation Mode', () {
    test('creates nested sublayers, prevents reparent cycles, toggles visibility & isolates', () async {
      final ctrl = StudioController(engine: FakeStudioEngine());
      await ctrl.importSvgText('<svg/>', fileName: 'layers.svg');
      final itemId = ctrl.activeItems.first.id;

      final root = ctrl.createLayer(name: 'Base', colorTagArgb: 0xFFEF4444);
      final child = ctrl.createLayer(name: 'Details', parentLayerId: root.id);
      ctrl.assignItemsToLayer({itemId}, child.id);

      // Cycle guard: root cannot be reparented under its own child
      expect(ctrl.reparentLayer(root.id, child.id), isFalse);
      expect(ctrl.reparentLayer(child.id, null), isTrue);
      expect(ctrl.reparentLayer(child.id, root.id), isTrue);

      // Hiding ancestor hides child item effectively
      ctrl.toggleLayerVisibility(root.id);
      expect(ctrl.isItemEffectivelyVisible(ctrl.activeItems.first), isFalse);
      ctrl.toggleLayerVisibility(root.id);
      expect(ctrl.isItemEffectivelyVisible(ctrl.activeItems.first), isTrue);

      // Isolation Mode restricts to layer subtree
      ctrl.enterIsolationMode(layerId: root.id);
      expect(ctrl.isInIsolationMode, isTrue);
      expect(ctrl.isItemInIsolation(ctrl.activeItems.first), isTrue);
      expect(ctrl.isItemInIsolation(ctrl.activeItems.last), isFalse);
      ctrl.exitIsolationMode();
      expect(ctrl.isInIsolationMode, isFalse);

      // Delete layer re-parents children cleanly
      ctrl.deleteLayer(root.id);
      expect(ctrl.layers.length, 1);
      expect(ctrl.layers.first.parentLayerId, isNull);
      ctrl.dispose();
    });
  });

  group('Group 2 — Multiple Artboards, Numeric X/Y/W/H & Ruler Guides', () {
    test('artboards CRUD, SVG export, numeric bounds & .ostitch v4 persistence', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      await ctrl.importSvgText('<svg/>', fileName: 'multi.svg');

      final ab2 = ctrl.addArtboard(name: 'Sleeve', widthMm: 80, heightMm: 60);
      expect(ctrl.artboards.length, 2);
      expect(ctrl.activeArtboardId, ab2.id);
      ctrl.renameArtboard(ab2.id, 'Back Patch');
      ctrl.resizeArtboard(ab2.id, widthMm: 120, heightMm: 90);
      final svg = ctrl.exportArtboardSvgText(ab2.id);
      expect(svg, contains('width="120.000mm"'));
      expect(svg, contains('height="90.000mm"'));

      // Numeric bounds update
      final firstId = ctrl.activeItems.first.id;
      ctrl.selectObject(firstId);
      await ctrl.setSelectedObjectBounds(xMm: 30.0, yMm: 25.0, widthMm: 50.0, heightMm: 20.0);
      final b = objectBounds(ctrl.activeItems.first.baseObject);
      expect((b.minX + b.maxX) * 0.5, closeTo(30.0, 0.2));
      expect((b.minY + b.maxY) * 0.5, closeTo(25.0, 0.2));
      expect(b.maxX - b.minX, closeTo(50.0, 0.2));
      expect(b.maxY - b.minY, closeTo(20.0, 0.2));

      // Guides CRUD & lock
      final g = ctrl.addRulerGuide(isHorizontal: true, coordHoopMm: 10.0);
      ctrl.moveRulerGuide(g.id, 15.0);
      expect(ctrl.guides.first.coordHoopMm, closeTo(15.0, 1e-4));
      ctrl.toggleGuidesLocked();
      ctrl.moveRulerGuide(g.id, 30.0);
      expect(ctrl.guides.first.coordHoopMm, closeTo(15.0, 1e-4));

      // Round-trip persistence
      final json = ctrl.serializeProjectJson();
      final ctrl2 = StudioController(engine: engine);
      await ctrl2.loadProjectJson(json);
      expect(ctrl2.artboards.length, 2);
      expect(ctrl2.artboards[1].name, 'Back Patch');
      expect(ctrl2.guides.length, 1);
      expect(ctrl2.guides.first.coordHoopMm, closeTo(15.0, 1e-4));
      ctrl2.dispose();
      ctrl.dispose();
    });
  });

  group('Group 2 — Snap-to-Segment / Intersection & Workspace Presets', () {
    test('snaps to intersection, segment midpoint, and ruler guides', () {
      const s1 = Segment2D(Point2D(x: 0, y: 0), Point2D(x: 20, y: 20));
      const s2 = Segment2D(Point2D(x: 0, y: 20), Point2D(x: 20, y: 0));
      final inter = segmentIntersection(s1, s2);
      expect(inter, isNotNull);
      expect(inter!.x, closeTo(10.0, 1e-4));
      expect(inter.y, closeTo(10.0, 1e-4));

      final snapInter = snapDesignPoint(
        rawDesignMm: const Point2D(x: 10.4, y: 9.8),
        pxPerMm: 4.0,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        snapToPoints: false,
        snapToSegments: true,
        segmentCandidatesDesignMm: const [s1, s2],
      );
      expect(snapInter.kind, SnapKind.intersection);
      expect(snapInter.point.x, closeTo(10.0, 1e-4));
      expect(snapInter.point.y, closeTo(10.0, 1e-4));

      final snapMid = snapDesignPoint(
        rawDesignMm: const Point2D(x: 10.2, y: 0.3),
        pxPerMm: 4.0,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        snapToPoints: false,
        snapToSegments: true,
        segmentCandidatesDesignMm: const [
          Segment2D(Point2D(x: 0, y: 0), Point2D(x: 20, y: 0)),
        ],
      );
      expect(snapMid.kind, SnapKind.segmentMidpoint);
      expect(snapMid.point.x, closeTo(10.0, 1e-4));

      final snapGuide = snapDesignPoint(
        rawDesignMm: const Point2D(x: 3.0, y: 12.4),
        pxPerMm: 4.0,
        snapToGrid: false,
        gridSpacingMm: 5.0,
        snapToPoints: false,
        guideLinesHoopMm: const [(isHorizontal: true, coordHoopMm: 12.0)],
      );
      expect(snapGuide.kind, SnapKind.guide);
      expect(snapGuide.point.y, closeTo(12.0, 1e-4));
    });

    test('workspace layout presets serialize & persist cleanly', () {
      const custom = WorkspaceLayoutPreset(
        id: 'ws_test',
        name: 'My Float',
        floatingSequence: true,
        showNavigatorMinimap: true,
        workspaceMode: StudioWorkspaceMode.vector,
      );
      final encoded = encodeWorkspacePresetsJson(const [custom]);
      final decoded = decodeWorkspacePresetsJson(encoded);
      expect(decoded.length, 1);
      expect(decoded.first.floatingSequence, isTrue);
      expect(decoded.first.showNavigatorMinimap, isTrue);
      expect(decoded.first.workspaceMode, StudioWorkspaceMode.vector);
    });
  });

  group('Group 2 — Ctrl+Y Wireframe & Minimap Widget Smoke', () {
    testWidgets('Ctrl+Y toggles wireframe badge and Navigator Minimap renders', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final settings = AppSettingsController(initialLanguage: AppLanguage.en);
      final ctrl = StudioController(engine: FakeStudioEngine());
      await ctrl.importSvgText('<svg/>', fileName: 'wf.svg');

      await tester.pumpWidget(
        AppSettingsScope(
          controller: settings,
          child: MaterialApp(
            home: StudioScreen(controller: ctrl),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('wireframe_mode_badge')), findsNothing);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyY);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyY);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(ctrl.wireframeMode, isTrue);
      expect(find.byKey(const ValueKey('wireframe_mode_badge')), findsOneWidget);

      ctrl.toggleNavigatorMinimap();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('navigator_minimap_card')), findsOneWidget);
      ctrl.dispose();
    });
  });
}
