// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/thread_charts.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/src/rust/geom/boolean.dart';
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
    StudioClipboard.instance.clear();
  });

  tearDown(() {
    StudioClipboard.instance.clear();
  });

  Future<({StudioController ctrl, AppSettingsController settings, FakeStudioEngine engine})>
      pumpStudio(
    WidgetTester tester, {
    AppLanguage language = AppLanguage.en,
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

  group('2.1 Clipboard & Select Same', () {
    test('copy, paste (+3 mm cumulative), paste in place, cut & Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      await ctrl.loadBuiltInSample();
      expect(ctrl.activeItems.length, 2);
      final orig = ctrl.activeItems.first;

      ctrl.selectObject(orig.id);
      expect(ctrl.copySelectedObjects(), 1);
      expect(ctrl.canPaste, isTrue);

      // Paste #1 (+3 mm in design-mm space)
      final origDesignBounds = objectBounds(
        ctrl.transformedActiveObjects.firstWhere((o) => o.id == orig.id),
      );
      expect(ctrl.pasteFromClipboard(), 1);
      expect(ctrl.activeItems.length, 3);
      final p1 = ctrl.singleSelectedItem!;
      expect(p1.id, isNot(orig.id));
      final p1DesignBounds = objectBounds(
        ctrl.transformedActiveObjects.firstWhere((o) => o.id == p1.id),
      );
      expect(p1DesignBounds.minX - origDesignBounds.minX, closeTo(3.0, 0.2));
      expect(p1DesignBounds.minY - origDesignBounds.minY, closeTo(3.0, 0.2));

      // Paste in Place (0 mm offset in design-mm space)
      expect(ctrl.pasteFromClipboard(inPlace: true), 1);
      expect(ctrl.activeItems.length, 4);
      final pip = ctrl.singleSelectedItem!;
      final pipDesignBounds = objectBounds(
        ctrl.transformedActiveObjects.firstWhere((o) => o.id == pip.id),
      );
      expect(pipDesignBounds.minX, closeTo(origDesignBounds.minX, 0.2));
      expect(pipDesignBounds.minY, closeTo(origDesignBounds.minY, 0.2));

      // Undo removes Paste in Place
      await ctrl.undo();
      expect(ctrl.activeItems.length, 3);

      // Cut removes selected item and puts it on clipboard
      final cutId = ctrl.singleSelectedItem!.id;
      expect(ctrl.cutSelectedObjects(), 1);
      expect(ctrl.activeItems.length, 2);
      expect(ctrl.activeItems.any((i) => i.id == cutId), isFalse);

      // Undo restores cut item
      await ctrl.undo();
      expect(ctrl.activeItems.length, 3);
    });

    test('cross-tab paste between two StudioControllers', () async {
      final engine = FakeStudioEngine();
      final tabA = StudioController(engine: engine);
      final tabB = StudioController(engine: engine);
      addTearDown(tabA.dispose);
      addTearDown(tabB.dispose);

      await tabA.loadBuiltInSample();
      tabA.selectObject(tabA.activeItems.first.id);
      expect(tabA.copySelectedObjects(), 1);

      expect(tabB.canPaste, isTrue);
      expect(tabB.activeItems, isEmpty);
      expect(tabB.pasteFromClipboard(inPlace: true), 1);
      expect(tabB.activeItems.length, 1);
      expect(tabB.activeItems.first.brotherIndex, tabA.activeItems.first.brotherIndex);
    });

    test('selectSameColor and selectSameStitchType', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.commitVectorShape(buildRectangleRing(0, 0, 10, 10));
      final aId = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(20, 0, 30, 10));
      final bId = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(40, 0, 50, 10));
      final cId = ctrl.singleSelectedItem!.id;

      final red = ThreadCharts.madeiraPolyneon[14]; // 1839 Christmas Red
      final blue = ThreadCharts.madeiraPolyneon[5]; // 1803 Cream
      ctrl.updateObjectThreadSwatch(aId, red);
      ctrl.updateObjectThreadSwatch(bId, red);
      ctrl.updateObjectThreadSwatch(cId, blue);
      ctrl.updateObjectStitchType(aId, StitchType.tatamiFill);
      ctrl.updateObjectStitchType(bId, StitchType.satinColumn);
      ctrl.updateObjectStitchType(cId, StitchType.tatamiFill);

      ctrl.selectObject(aId);
      expect(ctrl.selectSameColor(), 2);
      expect(ctrl.selectedObjectIds, {aId, bId});

      ctrl.selectObject(aId);
      expect(ctrl.selectSameStitchType(), 2);
      expect(ctrl.selectedObjectIds, {aId, cId});
    });

    testWidgets('Edit menu items and Ctrl+C/V/X keyboard shortcuts respect text focus', (tester) async {
      final env = await pumpStudio(tester);
      final ctrl = env.ctrl;
      await ctrl.loadBuiltInSample();
      ctrl.selectObject(ctrl.activeItems.first.id);
      await tester.pumpAndSettle();

      // Open Edit menu -> Copy
      await tester.tap(find.byKey(const ValueKey('menu_edit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('menu_edit_copy')));
      await tester.pumpAndSettle();
      expect(ctrl.canPaste, isTrue);

      // Ctrl+V pastes via keyboard
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 3);

      // Focus a TextField while objects are selected and confirm Ctrl+X does not cut objects
      await tester.tap(find.byKey(const ValueKey('menu_object')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('menu_object_offset_path')));
      await tester.pumpAndSettle();
      final distField = find.byKey(const ValueKey('offset_dialog_distance_field'));
      await tester.tap(distField);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(ctrl.activeItems.length, 3);
    });
  });

  group('2.2 Arrange, Distribute, Shear, Scale/Rotate & Transform Again', () {
    test('arrangeSelectedObjects covers all 4 Z-order actions with Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.commitVectorShape(buildRectangleRing(0, 0, 10, 10));
      final a = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(15, 0, 25, 10));
      final b = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(30, 0, 40, 10));
      final c = ctrl.singleSelectedItem!.id;

      List<String> order() => ctrl.activeItems.map((i) => i.id).toList();
      expect(order(), [a, b, c]);

      ctrl.selectObject(a);
      expect(ctrl.arrangeSelectedObjects(ZOrderAction.bringForward), isTrue);
      expect(order(), [b, a, c]);

      expect(ctrl.arrangeSelectedObjects(ZOrderAction.bringToFront), isTrue);
      expect(order(), [b, c, a]);

      expect(ctrl.arrangeSelectedObjects(ZOrderAction.sendBackward), isTrue);
      expect(order(), [b, a, c]);

      expect(ctrl.arrangeSelectedObjects(ZOrderAction.sendToBack), isTrue);
      expect(order(), [a, b, c]);

      await ctrl.undo();
      expect(order(), [b, a, c]);
      await ctrl.redo();
      expect(order(), [a, b, c]);
    });

    test('distributeSelectedObjects evens centers and spacing along X and Y', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.commitVectorShape(buildRectangleRing(0, 0, 10, 10));
      final a = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(12, 2, 22, 12));
      final b = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(40, 40, 60, 60));
      final c = ctrl.singleSelectedItem!.id;

      ctrl.selectObjects({a, b, c});
      expect(ctrl.canDistributeSelection, isTrue);

      // Horizontal Centers: a.cx=5, c.cx=50 => b.cx should become 27.5
      expect(
        ctrl.distributeSelectedObjects(VectorDistribution.horizontalCenters),
        isTrue,
      );
      final bAfterHC = objectBounds(
        ctrl.activeItems.firstWhere((i) => i.id == b).baseObject,
      );
      expect((bAfterHC.minX + bAfterHC.maxX) * 0.5, closeTo(27.5, 0.05));

      // Horizontal Spacing: a=[0..10], b=[w=10], c=[40..60], totalSpan=60, sumW=40 => gap=10
      expect(
        ctrl.distributeSelectedObjects(VectorDistribution.horizontalSpacing),
        isTrue,
      );
      final bAfterHS = objectBounds(
        ctrl.activeItems.firstWhere((i) => i.id == b).baseObject,
      );
      expect(bAfterHS.minX, closeTo(20.0, 0.05));

      // Vertical Centers: a.cy=5, c.cy=50 => b.cy should become 27.5
      expect(
        ctrl.distributeSelectedObjects(VectorDistribution.verticalCenters),
        isTrue,
      );
      final bAfterVC = objectBounds(
        ctrl.activeItems.firstWhere((i) => i.id == b).baseObject,
      );
      expect((bAfterVC.minY + bAfterVC.maxY) * 0.5, closeTo(27.5, 0.05));

      // Vertical Spacing: totalSpan=60, sumH=40 => gap=10, b.minY=20
      expect(
        ctrl.distributeSelectedObjects(VectorDistribution.verticalSpacing),
        isTrue,
      );
      final bAfterVS = objectBounds(
        ctrl.activeItems.firstWhere((i) => i.id == b).baseObject,
      );
      expect(bAfterVS.minY, closeTo(20.0, 0.05));

      await ctrl.undo();
      final bUndo = objectBounds(
        ctrl.activeItems.firstWhere((i) => i.id == b).baseObject,
      );
      expect((bUndo.minY + bUndo.maxY) * 0.5, closeTo(27.5, 0.05));
    });

    test('scale, rotate, shear & transformAgain repeat cleanly with Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.commitVectorShape(buildRectangleRing(0, 0, 20, 10));
      final id = ctrl.singleSelectedItem!.id;

      // Scale 2x horizontally
      ctrl.scaleSelectedObjects(scaleX: 2.0, scaleY: 1.0);
      var b = objectBounds(ctrl.activeItems.first.baseObject);
      expect(b.maxX - b.minX, closeTo(40.0, 0.05));

      // Transform Again repeats 2x -> 80 mm
      expect(ctrl.canTransformAgain, isTrue);
      expect(ctrl.transformAgain(), isTrue);
      b = objectBounds(ctrl.activeItems.first.baseObject);
      expect(b.maxX - b.minX, closeTo(80.0, 0.05));

      // Shear X deforms top vs bottom X coordinates
      ctrl.shearSelectedObjects(shearXDeg: 20.0);
      final pts = ctrl.activeItems.first.baseObject.polygons.first.outer;
      expect((pts[0].x - pts[3].x).abs(), greaterThan(1.0));

      // Undo restores pre-shear rectangle
      await ctrl.undo();
      final undonePts = ctrl.activeItems.first.baseObject.polygons.first.outer;
      expect((undonePts[0].x - undonePts[3].x).abs(), lessThan(0.05));

      // Rotate 90 degrees swaps width & height
      ctrl.rotateSelectedObjects(90.0);
      b = objectBounds(ctrl.activeItems.first.baseObject);
      expect(b.maxY - b.minY, closeTo(80.0, 0.1));
      expect(ctrl.transformAgain(), isTrue);
      b = objectBounds(ctrl.activeItems.first.baseObject);
      expect(b.maxX - b.minX, closeTo(80.0, 0.1));

      // Duplicate + Transform Again
      ctrl.selectObject(id);
      ctrl.duplicateSelectedObjects(offsetMm: 4.0);
      expect(ctrl.activeItems.length, 2);
      expect(ctrl.transformAgain(), isTrue);
      expect(ctrl.activeItems.length, 3);
    });
  });

  group('2.3 Pencil, Path Eraser & Expand Stroke', () {
    test('commitFreehandPath simplifies open and closed strokes with Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.setPencilSmoothMm(0.35);

      final collinear = [
        for (var i = 0; i <= 10; i++) Point2D(x: i * 2.0, y: 0.0),
      ];
      expect(await ctrl.commitFreehandPath(collinear, closed: false), isTrue);
      expect(engine.simplifyCalls, 1);
      final openItem = ctrl.singleSelectedItem!;
      expect(isOpenPolygon(openItem.baseObject.polygons.first), isTrue);
      expect(openItem.baseObject.polygons.first.outer.length, 2);
      expect(openItem.stitchType, StitchType.runningStitch);

      final loop = buildRectangleRing(10, 10, 30, 30);
      expect(await ctrl.commitFreehandPath(loop, closed: true), isTrue);
      final closedItem = ctrl.singleSelectedItem!;
      expect(isOpenPolygon(closedItem.baseObject.polygons.first), isFalse);
      expect(closedItem.stitchType, StitchType.tatamiFill);

      await ctrl.undo();
      expect(ctrl.activeItems.length, 1);
      await ctrl.redo();
      expect(ctrl.activeItems.length, 2);
    });

    test('applyPathEraserStroke splits open polyline and carves closed shape with Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      // Open horizontal line from x=0..40 at y=0
      expect(
        await ctrl.commitFreehandPath(
          const [Point2D(x: 0, y: 0), Point2D(x: 40, y: 0)],
          closed: false,
        ),
        isTrue,
      );
      final lineId = ctrl.singleSelectedItem!.id;
      ctrl.selectObject(lineId);
      final splitCount = await ctrl.applyPathEraserStroke(
        const [Point2D(x: 20, y: -5), Point2D(x: 20, y: 5)],
        radiusMm: 2.0,
      );
      expect(splitCount, 1);
      expect(ctrl.activeItems.length, 2);

      // Undo restores single line
      await ctrl.undo();
      expect(ctrl.activeItems.length, 1);

      // Closed rectangle carved by brush creates a hole
      ctrl.commitVectorShape(buildRectangleRing(0, 10, 30, 40));
      final rectId = ctrl.singleSelectedItem!.id;
      ctrl.selectObject(rectId);
      final carvedCount = await ctrl.applyPathEraserStroke(
        const [Point2D(x: 15, y: 25)],
        radiusMm: 3.0,
      );
      expect(carvedCount, 1);
      final carved = ctrl.activeItems.firstWhere((i) => i.id == rectId);
      expect(carved.baseObject.polygons.first.holes, isNotEmpty);
    });

    test('expandSelectedStrokes handles open, stroke-only, and fill+stroke shapes with Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      // 1) Open polyline -> replaced with closed filled capsule
      expect(
        await ctrl.commitFreehandPath(
          const [Point2D(x: 0, y: 0), Point2D(x: 20, y: 0)],
          closed: false,
        ),
        isTrue,
      );
      final openId = ctrl.singleSelectedItem!.id;
      ctrl.selectObject(openId);
      expect(ctrl.canExpandStrokeSelection, isTrue);
      expect(await ctrl.expandSelectedStrokes(), 1);
      final expOpen = ctrl.activeItems.firstWhere((i) => i.id == openId);
      expect(expOpen.hasFill, isTrue);
      expect(expOpen.hasStroke, isFalse);
      expect(isOpenPolygon(expOpen.baseObject.polygons.first), isFalse);

      // 2) Fill + Stroke closed shape -> keeps fill-only original + adds expanded stroke above
      ctrl.commitVectorShape(buildRectangleRing(0, 15, 25, 40));
      final bothId = ctrl.singleSelectedItem!.id;
      ctrl.updateObjectStroke(bothId, strokeColorIndex: 20, strokeWidthMm: 2.0);
      ctrl.selectObject(bothId);
      expect(await ctrl.expandSelectedStrokes(), 1);
      expect(ctrl.activeItems.length, 3);
      final origAfter = ctrl.activeItems.firstWhere((i) => i.id == bothId);
      expect(origAfter.hasFill, isTrue);
      expect(origAfter.hasStroke, isFalse);
      final added = ctrl.singleSelectedItem!;
      expect(added.id, isNot(bothId));
      expect(added.hasFill, isTrue);
      expect(added.baseObject.polygons.first.holes.length, 1);

      // Undo collapses back to 2 items
      await ctrl.undo();
      expect(ctrl.activeItems.length, 2);

      // 3) Stroke-only closed shape -> replaced with hollow filled frame
      ctrl.selectObject(bothId);
      ctrl.updateObjectFillEnabled(bothId, false);
      expect(await ctrl.expandSelectedStrokes(), 1);
      expect(ctrl.activeItems.length, 2);
      final strokeOnlyAfter = ctrl.activeItems.firstWhere((i) => i.id == bothId);
      expect(strokeOnlyAfter.hasFill, isTrue);
      expect(strokeOnlyAfter.hasStroke, isFalse);
    });
  });

  group('2.4 Extended Booleans & Pathfinder (Exclude, Divide, Trim, Merge)', () {
    test('Exclude, Divide, Trim, Merge execute cleanly with Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.commitVectorShape(buildRectangleRing(0, 0, 20, 20));
      final a = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(10, 0, 30, 20));
      final b = ctrl.singleSelectedItem!.id;
      ctrl.commitVectorShape(buildRectangleRing(25, 0, 40, 20));
      final c = ctrl.singleSelectedItem!.id;

      final red = ThreadCharts.madeiraPolyneon[14];
      final cream = ThreadCharts.madeiraPolyneon[5];
      ctrl.updateObjectThreadSwatch(a, red);
      ctrl.updateObjectThreadSwatch(b, red);
      ctrl.updateObjectThreadSwatch(c, cream);

      // Exclude
      ctrl.selectObjects({a, b});
      expect(await ctrl.applyBooleanOp(BooleanOpKind.exclude), isTrue);
      expect(engine.lastBooleanOp, BooleanOpKind.exclude);
      await ctrl.undo();
      expect(ctrl.activeItems.length, 3);

      // Divide
      ctrl.selectObjects({a, b});
      expect(await ctrl.applyPathfinderOp(PathfinderOpKind.divide), isTrue);
      expect(engine.lastPathfinderOp, PathfinderOpKind.divide);
      expect(ctrl.activeItems.length, 4);
      await ctrl.undo();
      expect(ctrl.activeItems.length, 3);

      // Trim
      ctrl.selectObjects({a, b});
      expect(await ctrl.applyPathfinderOp(PathfinderOpKind.trim), isTrue);
      expect(engine.lastPathfinderOp, PathfinderOpKind.trim);
      await ctrl.undo();
      expect(ctrl.activeItems.length, 3);

      // Merge (a & b share color red => merged into 1, c is cream => 2 total pieces)
      ctrl.selectObjects({a, b, c});
      expect(await ctrl.applyPathfinderOp(PathfinderOpKind.merge), isTrue);
      expect(engine.lastPathfinderOp, PathfinderOpKind.merge);
      expect(ctrl.activeItems.length, 2);
      await ctrl.undo();
      expect(ctrl.activeItems.length, 3);
    });
  });

  group('2.5 Node Edit Join/Break, Corner Radius & Line Primitive', () {
    test('break closed path opens it; break open interior node splits into 2; join closes & merges', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      ctrl.commitRectangleShape(0, 0, 20, 20);
      final rectId = ctrl.singleSelectedItem!.id;

      // Break closed rectangle at vertex 0 -> open polyline
      ctrl.selectNodeHandle(NodeHandleRef(
        objectId: rectId,
        target: NodeHandleTarget.outer,
        pointIndex: 0,
      ));
      expect(ctrl.canBreakSelectedNode(), isTrue);
      expect(ctrl.breakPathAtSelectedNode(), isTrue);
      final broken = ctrl.singleSelectedItem!;
      expect(isOpenPolygon(broken.baseObject.polygons.first), isTrue);
      expect(broken.hasFill, isFalse);

      // Join single open path closes it back into a filled polygon
      expect(ctrl.canJoinNodes, isTrue);
      expect(ctrl.joinSelectedPathsOrEndpoints(), isTrue);
      expect(isOpenPolygon(ctrl.singleSelectedItem!.baseObject.polygons.first), isFalse);
      expect(ctrl.singleSelectedItem!.hasFill, isTrue);

      // Undo -> back to open, then create open 3-point polyline and break interior node
      await ctrl.undo();
      expect(isOpenPolygon(ctrl.singleSelectedItem!.baseObject.polygons.first), isTrue);

      ctrl.selectNodeHandle(NodeHandleRef(
        objectId: ctrl.singleSelectedItem!.id,
        target: NodeHandleTarget.outer,
        pointIndex: 2,
      ));
      expect(ctrl.breakPathAtSelectedNode(), isTrue);
      expect(ctrl.activeItems.length, 2);

      // Select both open halves and Join into 1 open path
      ctrl.selectObjects(ctrl.activeItems.map((i) => i.id).toSet());
      expect(ctrl.canJoinNodes, isTrue);
      expect(ctrl.joinSelectedPathsOrEndpoints(), isTrue);
      expect(ctrl.activeItems.length, 1);
      expect(isOpenPolygon(ctrl.singleSelectedItem!.baseObject.polygons.first), isTrue);
    });

    test('rectangle corner radius live edits and round-trips through .ostitch JSON', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      expect(ctrl.commitRectangleShape(0, 0, 30, 20, cornerRadiusMm: 4.0), isTrue);
      final item = ctrl.singleSelectedItem!;
      expect(item.rectMeta, isNotNull);
      expect(item.rectMeta!.cornerRadiusMm, closeTo(4.0, 1e-4));
      expect(item.baseObject.polygons.first.outer.length, greaterThan(4));

      // Live edit corner radius -> 0 restores crisp 4-vertex rect
      expect(ctrl.updateSelectedRectCornerRadius(0.0), isTrue);
      expect(ctrl.singleSelectedItem!.baseObject.polygons.first.outer.length, 4);

      // Undo restores rounded rect (4 mm)
      await ctrl.undo();
      expect(ctrl.singleSelectedItem!.rectMeta!.cornerRadiusMm, closeTo(4.0, 1e-4));

      // .ostitch JSON round-trip preserves rectMeta
      final jsonText = ctrl.serializeProjectJson();
      final ctrl2 = StudioController(engine: engine);
      addTearDown(ctrl2.dispose);
      await ctrl2.loadProjectJson(jsonText);
      expect(ctrl2.activeItems.first.rectMeta, isNotNull);
      expect(ctrl2.activeItems.first.rectMeta!.cornerRadiusMm, closeTo(4.0, 1e-4));
    });

    test('commitLineShape creates a 2-point open running-stitch stroke with Undo/Redo', () async {
      final engine = FakeStudioEngine();
      final ctrl = StudioController(engine: engine);
      addTearDown(ctrl.dispose);

      ctrl.setWorkspaceMode(StudioWorkspaceMode.vector);
      expect(
        ctrl.commitLineShape(const Point2D(x: 0, y: 0), const Point2D(x: 25, y: 10)),
        isTrue,
      );
      final line = ctrl.singleSelectedItem!;
      expect(line.stitchType, StitchType.runningStitch);
      expect(line.hasFill, isFalse);
      expect(line.hasStroke, isTrue);
      expect(isOpenPolygon(line.baseObject.polygons.first), isTrue);
      expect(line.baseObject.polygons.first.outer.length, 2);

      await ctrl.undo();
      expect(ctrl.activeItems, isEmpty);
      await ctrl.redo();
      expect(ctrl.activeItems.length, 1);
    });
  });
}
